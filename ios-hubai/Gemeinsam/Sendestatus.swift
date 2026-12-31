import Foundation

// Idempotenter Versand im nativen Einzelchat (b1b734f4e7). Reine Logik ohne iOS, damit sie ohne Gerät getestet wird
// (Tests/SendestatusTests.swift mit Attrappe). Gegenstück zum Web-Verhalten aus #292 und zur Server-Schnittstelle
// chat-senden (mit kennung) und chat-senden-status.
//
// Regeln:
// - Jedes logische Senden bekommt EINE Kennung; jede Wiederholung derselben Nachricht nutzt dieselbe.
// - Nie automatisch neu senden. Nach Antwortverlust wird nur der Status gelesen.
// - Nichts davon wird auf dem Gerät gespeichert: Auftrag und Text liegen nur im Arbeitsspeicher.
// - Der Server (sendestatus.mjs) kennt eine Kennung nur 7 Tage; danach nähme er sie wie neu an. Darum nie erneut senden,
//   wenn die ursprüngliche Sendung (fast) so alt oder das Alter unsicher ist.
// - „unbekannt“ ist nie ein Beweis für „nicht angekommen“ (eine verspätete Anfrage kann noch eintreffen): immer „Status unklar“.
// - „Zurück ins Feld“ gibt es nur, wenn der Server auf „verwerfen“ ausdrücklich „verworfen“ sagt. Ein Konflikt ist keine Sperre.

/// Wo ein Chat liegt (Antonius 25.12.: eine Ansicht für jeden Chat). Ein normaler Chat hat nur seine Kennung, Koordinator
/// und Threads eines Projekts haben einen Ort: projekt:<pid>, projekt:<pid>/<tid> und projekt:<pid>/neu für einen neuen Thread.
struct ChatOrt: Equatable {
    let id: String
    private(set) var pid: String?
    private(set) var tid: String?      // nil beim Koordinator und beim neuen Thread
    private(set) var istNeu: Bool

    init(_ id: String) {
        self.id = id
        istNeu = id == "neu"
        guard id.hasPrefix("projekt:") else { return }
        let teile = id.dropFirst(8).split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard (1...2).contains(teile.count), teile.allSatisfy(Self.kennung) else { return }
        pid = teile[0]
        istNeu = teile.last == "neu" && teile.count == 2
        tid = teile.count == 2 && !istNeu ? teile[1] : nil
    }

    /// Verweis in einer Antwort: hubai:chat/<id>, hubai:projekt/<pid> oder hubai:projekt/<pid>/<tid>
    init?(verweis: String) {
        let teile = verweis.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard (2...3).contains(teile.count) else { return nil }
        let ort: ChatOrt
        switch (teile[0], teile.count) {
        case ("hubai:chat", 2): ort = ChatOrt(teile[1])
        case ("hubai:projekt", _): ort = ChatOrt("projekt:" + teile.dropFirst().joined(separator: "/"))
        default: return nil
        }
        guard ort.gueltig, !ort.istNeu else { return nil }
        self = ort
    }

    var koordinator: Bool { pid != nil && tid == nil && !istNeu }
    /// Nur bekannte Formen dürfen geöffnet werden.
    var gueltig: Bool { pid != nil || Self.kennung(id) }

    /// Bestätigt hubai damit diesen Chat? Ein neuer bekommt seine Kennung erst beim Senden, im Projekt bleibt er dort.
    func bestaetigt(_ antwort: String) -> Bool {
        let da = ChatOrt(antwort)
        return istNeu ? !antwort.isEmpty && !da.istNeu && da.pid == pid && (pid == nil || da.tid != nil) : antwort == id
    }

    private static func kennung(_ t: String) -> Bool {
        (1...128).contains(t.utf8.count) && t.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45 }
    }
}

/// Zustand einer Sendung, wie er in der Blase steht.
enum SendeZustand: String, Equatable {
    case mitschrift, sendet, arbeit, unklar, wiederholbar, konflikt, verworfen, gesendet

    var text: String {
        switch self {
        case .mitschrift: return "Wird mitgeschrieben …" // Sprachnachricht, von der hubai noch nichts als Sendung kennt
        case .sendet: return "Wird gesendet …"
        case .arbeit: return "Wird noch verarbeitet"
        case .unklar: return "Status unklar. Bitte Status prüfen."
        case .wiederholbar: return "Nicht gesendet"
        case .konflikt: return "Ungeklärt: Der Server hat die Sendung nicht angenommen. Ob sie angekommen ist, ist offen."
        case .verworfen: return "Zurückgenommen. Der Server nimmt sie nicht mehr an."
        case .gesendet: return "Gesendet"
        }
    }

    var kannPruefen: Bool { self == .arbeit || self == .unklar || self == .konflikt || self == .verworfen }
    var kannErneut: Bool { self == .unklar || self == .wiederholbar }
    var kannZurueck: Bool { self != .mitschrift && self != .sendet && self != .arbeit && self != .gesendet }
}

/// Alles, was zum (wiederholten) Senden einer Nachricht gehört. Nur im Arbeitsspeicher.
struct SendeAuftrag: Equatable {
    let kennung: String
    let ziel: String          // Chat-ID, Ort im Projekt oder "neu"
    let text: String
    let anhaenge: [String]
    let sprache: Bool
    let gespraech: Bool
    let ki: String?           // nur für einen neuen Chat
    var gesehen: Double? = nil // Antwort aus einer Fragekarte: Zeit der letzten Nachricht, die dabei dastand
    var bezug: String? = nil   // im Projekt: die Nachricht, in der diese Karte steht
    var kontext: String? = nil // erste Nachricht eines neuen Chats: welche Seite dahinter offen ist
    var geteiltes: [String] = [] // Kennungen von Geteiltem darin. hubai hebt es auf, bis diese Nachricht angenommen ist
    var erstellt = Date()     // Zeitpunkt der ursprünglichen Sendung (für die 7-Tage-Frist des Servers)

    /// Nur vor dem ersten Senden: Der Text einer Sprachnachricht steht erst nach dem Mitschreiben fest.
    func mitText(_ neu: String) -> SendeAuftrag {
        SendeAuftrag(kennung: kennung, ziel: ziel, text: neu, anhaenge: anhaenge, sprache: sprache, gespraech: gespraech, ki: ki, kontext: kontext, geteiltes: geteiltes)
    }

    func daten() -> [String: Any] {
        var d: [String: Any] = ["id": ziel, "text": text, "anhaenge": anhaenge, "kennung": kennung]
        if sprache { d["sprache"] = true }
        if gespraech { d["sprachmodus"] = true }
        if let k = ki { d["ki"] = k }
        if let g = gesehen { d["gesehen"] = g }
        if let b = bezug { d["bezug"] = b; d["reaktionen"] = 1 } // dieselben Kennungen wie beim Laden
        if let k = kontext { d["kontext"] = k }
        if !geteiltes.isEmpty { d["geteiltes"] = geteiltes }
        return d
    }
}

struct SendeErgebnis: Equatable {
    var zustand: SendeZustand
    var chatID: String? = nil     // bei gesendet: bestätigter Chat
    var meldung: String? = nil
    var ueberholt = false         // auf einem anderen Gerät schon beantwortet, hier ausdrücklich nichts gesendet
    var zurueck = false           // Server lehnt die Anfrage eindeutig vor jeder Verarbeitung ab (z. B. 400): Inhalt zurück ins Feld
}

/// Was der Server auf chat-senden-status ausdrücklich sagt.
enum ServerStatus: Equatable {
    case erfolg(String)
    case arbeit, wiederholbar, unbekannt, verworfen
}

protocol SendeTransport {
    func post(_ teil: String, _ daten: [String: Any]) async throws -> [String: Any]
}

enum SendeFehler {
    static let domain = "Hubai"
    static let artSchluessel = "art"
    static let satzSchluessel = "satz"      // true = der Text kommt von hubai selbst, nicht vom Vorbau
}

enum SendeKennung {
    /// 32 Hexzeichen, passt zur Server-Prüfung ^[A-Za-z0-9_-]{16,64}$
    static func neu() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }

    static func gueltig(_ k: String) -> Bool {
        (16...64).contains(k.count) && k.unicodeScalars.allSatisfy { s in
            (s.value >= 48 && s.value <= 57) || (s.value >= 65 && s.value <= 90) || (s.value >= 97 && s.value <= 122) || s == "_" || s == "-"
        }
    }
}

enum SendeAblauf {
    /// Der Server vergisst eine Kennung nach 7 Tagen (FRIST in sendestatus.mjs) und nähme sie dann wie neu an.
    static let serverFrist: TimeInterval = 7 * 86400
    /// Sicherheitsabstand: ab 6 Tagen wird nicht mehr mit dieser Kennung gesendet oder verworfen.
    static let sendeFrist: TimeInterval = 6 * 86400

    /// true = zu alt oder Alter unsicher (Uhr zurückgestellt): kein Erneut-Senden, kein Verwerfen mit dieser Kennung.
    static func zuAlt(_ a: SendeAuftrag, jetzt: Date = Date()) -> Bool {
        let alter = jetzt.timeIntervalSince(a.erstellt)
        return alter < 0 || alter >= sendeFrist
    }

    /// Antwort von chat-senden nur dann als Erfolg, wenn der Server den richtigen Chat ausdrücklich bestätigt.
    static func bestaetigteID(_ j: [String: Any], ziel: String) -> String? {
        guard j["fehler"] == nil, let id = j["id"] as? String, ChatOrt(ziel).bestaetigt(id) else { return nil }
        return id
    }

    /// Fehler von chat-senden einordnen (Server: server.mjs „chat-senden“). Nie „nicht gesendet“ ohne ausdrückliche Aussage.
    static func fehler(_ error: Error) -> SendeErgebnis {
        let e = error as NSError
        guard e.domain == SendeFehler.domain else { return SendeErgebnis(zustand: .unklar, meldung: "Keine klare Antwort") } // Netz, Abbruch, Zeitüberschreitung
        let art = e.userInfo[SendeFehler.artSchluessel] as? String ?? ""
        let meldung = e.localizedDescription
        if art == "in_arbeit" { return SendeErgebnis(zustand: .arbeit, meldung: meldung) }
        if art == "wiederholbar" { return SendeErgebnis(zustand: .wiederholbar, meldung: meldung) } // Server hat die Kennung ausdrücklich freigegeben
        if art == "konflikt" { return SendeErgebnis(zustand: .konflikt, meldung: meldung) }          // keine gesicherte Ablehnung
        // Server: „Nichts gesendet“, die Kennung ist wieder frei (z. B. Chat gelöscht, Anhang geändert).
        if art == "abgelehnt" { return SendeErgebnis(zustand: .unklar, meldung: meldung, zurueck: true) }
        if e.code == 409 { return SendeErgebnis(zustand: .konflikt, meldung: meldung) }              // 409 ohne art: ebenfalls ungeklärt
        if e.code >= 500 { return SendeErgebnis(zustand: .unklar, meldung: meldung) }               // 5xx ohne Server-Aussage: unklar
        // Nur eindeutige Ablehnungen vor jeder Verarbeitung gelten als „nichts gesendet“; 408/429/Proxy-Codes bleiben unklar.
        if [400, 401, 403, 413, 422].contains(e.code) { return SendeErgebnis(zustand: .unklar, meldung: meldung, zurueck: true) }
        return SendeErgebnis(zustand: .unklar, meldung: meldung)
    }

    /// Ein Sendeversuch ohne Statusprüfung.
    static func einmal(_ a: SendeAuftrag, api: SendeTransport) async -> SendeErgebnis {
        do {
            let j = try await api.post("chat-senden", a.daten())
            if let id = bestaetigteID(j, ziel: a.ziel) { return SendeErgebnis(zustand: .gesendet, chatID: id) }
            return SendeErgebnis(zustand: .unklar, meldung: "Antwort unvollständig")
        } catch {
            var e = fehler(error)
            // Mit „gesehen“ lehnt hubai eine zweite Antwort auf dieselbe Frage ab. Nur diese ausdrückliche Aussage zählt.
            let f = error as NSError
            if a.gesehen != nil || a.bezug != nil, f.domain == SendeFehler.domain, f.code == 409, (f.userInfo[SendeFehler.artSchluessel] as? String ?? "").isEmpty,
               f.localizedDescription.contains("schon geantwortet"), f.localizedDescription.contains("Nichts gesendet") {
                e = SendeErgebnis(zustand: .unklar, meldung: f.localizedDescription, ueberholt: true, zurueck: true)
            }
            return e
        }
    }

    /// Senden; bei unklarem Ausgang wird danach (nur lesend) der Status geprüft. Kein zweiter Sendeversuch.
    static func versuchen(_ a: SendeAuftrag, api: SendeTransport) async -> SendeErgebnis {
        let e = await einmal(a, api: api)
        guard e.zustand == .unklar, !e.zurueck, let s = await abfragen(a, api: api), let z = anzeige(s, vorher: .unklar) else { return e }
        return z
    }

    /// Status vom Server lesen. nil = keine klare Antwort (Zustand bleibt, wie er ist).
    static func abfragen(_ a: SendeAuftrag, api: SendeTransport) async -> ServerStatus? {
        guard let j = try? await api.post("chat-senden-status", ["id": a.ziel, "kennung": a.kennung]) else { return nil }
        return serverStatus(j, ziel: a.ziel)
    }

    /// Nur ausdrückliche Aussagen des Servers zählen.
    static func serverStatus(_ j: [String: Any], ziel: String) -> ServerStatus? {
        switch j["status"] as? String {
        case "erfolg":
            guard let id = (j["ergebnis"] as? [String: Any])?["id"] as? String, ChatOrt(ziel).bestaetigt(id) else { return nil } // fremder Chat zählt nicht
            return .erfolg(id)
        case "arbeit": return .arbeit
        case "wiederholbar": return .wiederholbar
        case "unbekannt": return .unbekannt
        case "verworfen": return .verworfen
        default: return nil
        }
    }

    /// Was die Blase zeigt. „unbekannt“ ist nie „nicht angekommen“. Nach einem Konflikt zählt weder Erfolg noch Arbeit
    /// (der Server kann dabei eine ANDERE Sendung mit dieser Kennung meinen); nur „verworfen“ klärt ihn. nil = Zustand bleibt.
    static func anzeige(_ s: ServerStatus, vorher: SendeZustand) -> SendeErgebnis? {
        if vorher == .konflikt {
            return s == .verworfen ? SendeErgebnis(zustand: .verworfen) : nil
        }
        switch s {
        case .erfolg(let id): return SendeErgebnis(zustand: .gesendet, chatID: id)
        case .arbeit: return SendeErgebnis(zustand: .arbeit)
        case .wiederholbar: return SendeErgebnis(zustand: .wiederholbar)
        case .unbekannt: return SendeErgebnis(zustand: .unklar, meldung: "Der Server hat dazu keine Aussage. Eine verspätete Anfrage kann noch eintreffen.")
        case .verworfen: return SendeErgebnis(zustand: .verworfen)
        }
    }

    /// „Status prüfen“ (nur lesend). nil = keine klare Antwort.
    static func pruefen(_ a: SendeAuftrag, zustand: SendeZustand, api: SendeTransport) async -> SendeErgebnis? {
        guard let s = await abfragen(a, api: api) else { return nil }
        return anzeige(s, vorher: zustand)
    }

    /// „Erneut senden“ (nur auf Tippen): nur bei unklar/wiederholbar und jungem Auftrag, immer mit DERSELBEN Kennung.
    /// Bei unklar wird vorher der Status gelesen; angekommen, in Arbeit oder zurückgenommen wird nicht noch einmal gesendet.
    static func erneut(_ a: SendeAuftrag, zustand: SendeZustand, api: SendeTransport, jetzt: Date = Date()) async -> SendeErgebnis {
        guard zustand.kannErneut else { return SendeErgebnis(zustand: zustand) }
        if zuAlt(a, jetzt: jetzt) {
            return SendeErgebnis(zustand: zustand, meldung: "Die Sendung ist zu alt, um sicher erneut gesendet zu werden. Bitte als Entwurf übernehmen und im Chat prüfen.")
        }
        if zustand == .unklar {
            guard let s = await abfragen(a, api: api) else {
                return SendeErgebnis(zustand: zustand, meldung: "Keine klare Antwort. Bitte später noch einmal prüfen.")
            }
            if s != .unbekannt && s != .wiederholbar { return anzeige(s, vorher: zustand) ?? SendeErgebnis(zustand: zustand) }
        }
        return await versuchen(a, api: api)
    }

    /// „Zurück ins Feld“: Der Server sperrt die Kennung, damit eine verspätete Erstanfrage nicht nachträglich ankommt.
    /// Nur .verworfen erlaubt die Rückgabe. gesendet/arbeit = doch angekommen bzw. in Arbeit.
    /// nil = nicht entscheidbar (nichts verwerfen, nichts zurückgeben), auch bei zu altem Auftrag oder nach einem Konflikt ohne „verworfen“.
    static func verwerfen(_ a: SendeAuftrag, zustand: SendeZustand, api: SendeTransport, jetzt: Date = Date()) async -> SendeErgebnis? {
        guard !zuAlt(a, jetzt: jetzt) else { return nil }
        guard let j = try? await api.post("chat-senden-status", ["id": a.ziel, "kennung": a.kennung, "verwerfen": true]),
              let s = serverStatus(j, ziel: a.ziel) else { return nil }
        switch s {
        case .verworfen: return SendeErgebnis(zustand: .verworfen)
        case .erfolg, .arbeit: return anzeige(s, vorher: zustand) // nach einem Konflikt: nil (andere Sendung möglich)
        case .unbekannt, .wiederholbar: return nil               // keine Sperre bestätigt
        }
    }
}
