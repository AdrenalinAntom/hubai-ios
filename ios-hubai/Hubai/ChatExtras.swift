// Seitenleiste mit allen Chats (Entwurf H3) und Sprachmodus (Entwurf H4) für den nativen Hubai-Chat.
// Antonius 03.12.: „direkt in den neuen Chat … und die ganzen anderen Chats da hat, so wie hier bei Claude“
// und „das Vorlesen … wenn ich jetzt hier bei Claude ein Audio mache, finde ich super“.
import UIKit
import SwiftUI
import Combine

// MARK: - Seitenleiste (H3)

struct ChatEintrag: Identifiable, Equatable {
    let id: String
    let titel: String
    let zeit: Date
    let projekt: String?
    let angeheftet: Bool
    let treffer: String?
    var ki: String? = nil
    var marken = Marken()
    var zeichen: Zeichen? = nil

    /// Die Jobliste sperrt auch pausierte Chats gegen Löschen. Sichtbare
    /// Aktivität stammt ausschließlich aus der Marke am jeweiligen Eintrag.
    static func sichtbareMarken(_ g: [String: Any]) -> Marken {
        var m = Marken(g["marken"])
        if g["abrufWartet"] as? Bool == true || g["ja"] as? Bool == true { m.laeuft = false }
        return m
    }
}

/// Ein Thread in der Liste seines Projekts
struct ThreadEintrag: Identifiable, Equatable {
    let id: String
    let titel: String
    let marken: Marken
    let zeichen: Zeichen?
    var meldung: ProjektStand.Meldung? = nil

    var hinweis: String? {
        if marken.laeuft { return "Thread aktiv" }
        if let m = meldung {
            return m.phase + " · " + m.ort + " · " + m.zeit.formatted(date: .omitted, time: .shortened)
        }
        if marken.fehler > 0 { return "Fehler" }
        if marken.frage > 0 { return "Antwort offen" }
        return nil
    }
}

/// Checklisten gehören zum Thread, nicht zum gesamten Projekt oder zum Werkzeugprotokoll.
enum LaufStand: Equatable {
    case aktiv, abruf, freigabe
    case checkliste(Int, Int)

    var wartend: Bool { self == .abruf || self == .freigabe }

    init(_ x: [String: Any], ziel: [String: Any]) {
        func flag(_ wert: Any?) -> Bool? {
            guard let n = wert as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        func zahl(_ wert: Any?) -> Int? {
            guard let n = wert as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let i = n as? Int, i <= 9_007_199_254_740_991 else { return nil }
            return i
        }
        let abruf = flag(x["abrufWartet"])
        let freigabe = flag(x["wartet"])
        if abruf == true { self = .abruf; return }
        if freigabe == true { self = .freigabe; return }
        guard x["art"] as? String == "projekt", ziel["b"] as? String == "projekte",
              abruf == false, freigabe == false, x["privat"] == nil || flag(x["privat"]) == false,
              let pid = ziel["pid"] as? String, !pid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let tid = ziel["tid"] as? String, !tid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              x["pid"] == nil || x["pid"] as? String == pid,
              x["tid"] == nil || x["tid"] as? String == tid,
              x["projektInfo"] == nil || (x["projektInfo"] as? [String: Any])?["id"] as? String == pid,
              let stand = x["checkstand"] as? [String: Any],
              let fertig = zahl(stand["fertig"]), let alle = zahl(stand["alle"]),
              alle > 0, fertig >= 0, fertig <= alle else { self = .aktiv; return }
        self = .checkliste(fertig, alle)
    }
}

/// Ein laufender Lauf aus dem gemeinsamen Strom (/z/live): Chat, Projekt oder Zeitplan (Entwurf U2 „Läuft gerade“)
struct LaufKurz: Identifiable, Equatable {
    let id: String
    let titel: String
    let ki: String
    let schritt: String
    let stand: LaufStand
    let chat: String?

    /// Was darunter steht: was zu tun ist, wie weit es ist, sonst woran gearbeitet wird
    var kurz: String {
        switch stand {
        case .freigabe: return "Braucht dein Ja"
        case .abruf: return "Ausgabe steht aus"
        case .checkliste(let fertig, let alle): return "\(fertig) von \(alle)"
        case .aktiv: return schritt
        }
    }
}

enum KiFarbe {
    static func farbe(_ ki: String?) -> Color {
        switch ki ?? "" {
        case "claude": return Color(red: 0.91, green: 0.55, blue: 0.38)
        case "chatgpt": return Color(red: 0.13, green: 0.77, blue: 0.56)
        case "gemini": return Color(red: 0.36, green: 0.58, blue: 1)
        default: return Color(red: 0.55, green: 0.58, blue: 0.65)
        }
    }
    static func name(_ ki: String?) -> String {
        switch ki ?? "" {
        case "claude": return "Claude"
        case "chatgpt": return "ChatGPT"
        case "gemini": return "Gemini"
        default: return ""
        }
    }
    /// „14:12“ für heute und gestern, sonst „8. Dez.“
    static func wann(_ d: Date) -> String {
        let k = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = (k.isDateInToday(d) || k.isDateInYesterday(d)) ? "HH:mm" : "d. MMM"
        return f.string(from: d)
    }
}

extension ProjektGruppe {
    /// Der Server zählt je Projekt. Prozentwerte gehören immer zum einzelnen Ziel.
    func summe(_ marken: [String: Marken]) -> Marken {
        func plus(_ a: Int, _ b: Int) -> Int { a + min(Int.max - a, b) }
        var summe = marken[haupt.id] ?? Marken()
        summe.prozent = nil
        for p in bereiche {
            guard let m = marken[p.id] else { continue }
            summe.frage = plus(summe.frage, m.frage)
            summe.neu = plus(summe.neu, m.neu)
            summe.fehler = plus(summe.fehler, m.fehler)
            summe.laeuft = summe.laeuft || m.laeuft
        }
        return summe
    }
}

/// Nur die offene Seitenleiste merkt sich, welche Gruppen aufgeklappt sind.
/// Seiten zählen ganze Gruppen. Die Zeilen bleiben flach, damit auch ein
/// noch nicht sichtbares Ziel eine eigene Scroll-ID hat.
struct ProjektAuswahl {
    enum Stufe { case einzeln, bereich }
    enum Zeile: Identifiable {
        case kopf(ProjektGruppe)
        case ziel(ProjektInfo, Stufe)

        var id: String {
            switch self {
            case .kopf(let g): return g.haupt.id
            case .ziel(let p, _): return p.id
            }
        }
    }

    private(set) var offen = Set<String>()

    mutating func klappen(_ id: String) {
        if !offen.insert(id).inserted { offen.remove(id) }
    }

    mutating func zeigen(_ id: String, in gruppen: [ProjektGruppe]) -> Int? {
        guard let i = gruppen.firstIndex(where: { g in
            g.haupt.id == id || g.bereiche.contains { $0.id == id }
        }) else { return nil }
        if !gruppen[i].bereiche.isEmpty { offen.insert(gruppen[i].haupt.id) }
        return i
    }

    /// Genau eine sichtbare Zeile je aktiver Gruppe trägt die Kennung für den
    /// Wechsel. Weitere laufende Projekte behalten ihre eigenen Kugeln.
    func kugelZiele(_ gruppen: [ProjektGruppe], bis: Int, marken: [String: Marken]) -> [String: String] {
        var ziele: [String: String] = [:]
        for g in gruppen.prefix(bis) where !g.bereiche.isEmpty {
            let aktiv = marken[g.haupt.id]?.laeuft == true ? g.haupt :
                g.bereiche.first { marken[$0.id]?.laeuft == true }
            if let aktiv {
                let zeile = offen.contains(g.haupt.id) ? aktiv.id : Zeile.kopf(g).id
                ziele[zeile] = aktiv.id
            }
        }
        return ziele
    }

    func zeilen(_ gruppen: [ProjektGruppe], bis: Int) -> [Zeile] {
        var ausgabe: [Zeile] = []
        for g in gruppen.prefix(bis) {
            if g.bereiche.isEmpty {
                ausgabe.append(.ziel(g.haupt, .einzeln))
            } else {
                ausgabe.append(.kopf(g))
                if offen.contains(g.haupt.id) {
                    ausgabe += g.bereiche.map { .ziel($0, .bereich) }
                }
            }
        }
        return ausgabe
    }
}

@MainActor
final class ChatListe: ObservableObject {
    @Published var chats: [ChatEintrag] = []
    @Published var laeuft: Set<String> = []
    @Published var projekte: [ProjektInfo] = []

    /// Die Zahlen an den beiden Umschaltern und je Projekt, gezählt von hubai
    @Published private(set) var chatsMarken = Marken()
    @Published private(set) var projekteMarken = Marken()
    @Published private(set) var projektMarken: [String: Marken] = [:]
    @Published private(set) var projektZeichen: [String: Zeichen] = [:]
    /// hubai lässt ihn Symbole selbst aussuchen
    @Published private(set) var zeichenAendern = false
    private func zeichenStand(_ j: [String: Any]) {
        let an = j["zeichen_aendern"] as? Bool == true
        if an != zeichenAendern { zeichenAendern = an }
    }
    /// Threads des Projekts, dessen Liste offen ist. nil, solange noch nichts da ist.
    private(set) var threadPosition: [String: Int] = [:]
    private(set) var hatZeichen = false
    @Published private(set) var threads: [ThreadEintrag]?
    @Published private(set) var bereichsListe: BereichsListe?
    private var threadAbruf = 0
    private var threadsStand = 0.0   // von wann dieser Stand ist, nach hubais Uhr
    @Published private(set) var koordinator = Marken()
    @Published private(set) var projektName = ""

    var projektGruppen: [ProjektGruppe] { ProjektGruppe.aus(projekte) }
    var hauptprojekte: [ProjektInfo] { projektGruppen.map(\.haupt) }

    /// Für „Schicken an“ und die Hinweissprünge zählen auch geschlossene Gruppen.
    var projektListe: [ProjektInfo] {
        projektGruppen.flatMap { [$0.haupt] + $0.bereiche }
    }

    /// Angeheftetes zuerst, danach was zuletzt benutzt wurde
    var geordnet: [ChatEintrag] { chats.filter(\.angeheftet) + chats.filter { !$0.angeheftet } }

    func projekt(_ id: String?) -> ProjektInfo? {
        projekte.first { $0.id == id }
    }

    enum Suchstand {
        case wartet
        case fertig([ChatEintrag])
        case fehler
    }
    @Published private(set) var suchtext = ""
    @Published private(set) var suchlauf = UUID()
    @Published private(set) var suchstand: Suchstand = .wartet
    private var chatAusfall = 0

    private var begriff: String { suchtext.trimmingCharacters(in: .whitespacesAndNewlines) }
    var sucht: Bool { begriff.count >= 2 }

    var treffer: [ChatEintrag]? {
        guard sucht else { return nil }
        if case .fertig(let liste) = suchstand { return liste }
        // Bis zur Antwort und bei Ausfall bleiben passende geladene Titel erreichbar.
        let s = begriff
        return chats.filter { $0.titel.localizedCaseInsensitiveContains(s) }
    }

    /// Projekte, deren Name zur Suche passt
    var passendeProjekte: [ProjektInfo] {
        guard sucht else { return [] }
        let s = begriff
        return projekte.filter { $0.name.localizedCaseInsensitiveContains(s) }
    }

    @Published private(set) var laeufe: [LaufKurz] = []
    @Published private(set) var liveFehler = false

    /// hubai schickt die Reihenfolge des Anlegens. Oben steht, was zuletzt benutzt wurde, auch in der Suche.
    static func eintraege(_ j: [String: Any]) -> [ChatEintrag] {
        let wege = Zeichen.wege(j["zeichen_pfade"])
        let alle = (j["gespraeche"] as? [[String: Any]] ?? []).compactMap { g -> ChatEintrag? in
            guard let id = g["id"] as? String else { return nil }
            return ChatEintrag(id: id, titel: g["titel"] as? String ?? "Chat", zeit: Date(timeIntervalSince1970: (g["zeit"] as? Double ?? 0) / 1000), projekt: g["projekt"] as? String, angeheftet: g["angeheftet"] != nil && !(g["angeheftet"] is NSNull), treffer: g["treffer"] as? String, ki: g["ki"] as? String, marken: ChatEintrag.sichtbareMarken(g), zeichen: Zeichen(g["zeichen"], wege: wege))
        }
        return alle.sorted { $0.zeit > $1.zeit }
    }

    /// Noch keine Liste da und der Abruf ging schief: Dann steht das da, statt einer leeren Seite.
    @Published private(set) var ladeFehler = false
    @Published private(set) var projekteFehler = false
    @Published private(set) var geladen = false      // mindestens ein Versuch ist durch
    var chatsDa: Bool { geladen && !ladeFehler }
    var projekteDa: Bool { geladen && !projekteFehler }
    private var listenAbruf = 0

    /// Die Suche behält ihre eigenen Titel, Treffertexte und ihre Reihenfolge.
    /// Nur die Aktivität folgt dem Listenabruf, auch nach einer Unterbrechung.
    private func trefferAktivitaet() {
        guard case .fertig(let bisher) = suchstand else { return }
        let aktiv = Set(chats.lazy.filter { $0.marken.laeuft }.map(\.id))
        var neu = bisher
        for (i, eintrag) in bisher.enumerated() { neu[i].marken.laeuft = aktiv.contains(eintrag.id) }
        if neu != bisher { suchstand = .fertig(neu) }
    }

    func laden(nachAenderung: Bool = false) async {
        guard !Task.isCancelled else { return }
        listenAbruf &+= 1
        let nr = listenAbruf
        if nachAenderung && sucht { sucheAktualisieren() }
        let chatAntwort = try? await HubaiAPI.post("chats", [:])
        guard !Task.isCancelled, nr == listenAbruf else { return }
        if let j = chatAntwort, let zeilen = j["gespraeche"] as? [[String: Any]],
           zeilen.allSatisfy({ ($0["id"] as? String)?.isEmpty == false }), let laufend = j["laeuft"] as? [String] {
            zeichenStand(j)
            chats = Self.eintraege(j)
            laeuft = Set(laufend)
            let summe = j["marken_summe"] as? [String: Any]
            chatsMarken = Marken(summe?["chats"])
            if ladeFehler { ladeFehler = false }
        } else {
            // Titel, Zahlen und die unabhängige Löschsperre bleiben erhalten.
            chatAusfall &+= 1
            if chatsMarken.laeuft { chatsMarken.laeuft = false }
            if chats.contains(where: { $0.marken.laeuft }) {
                chats = chats.map { var c = $0; c.marken.laeuft = false; return c }
            }
            if chats.isEmpty, !ladeFehler { ladeFehler = true }
        }
        trefferAktivitaet()
        let projektAntwort = try? await HubaiAPI.post("projekte", ["mitAutomationen": true])
        guard !Task.isCancelled, nr == listenAbruf else { return }
        if let j = projektAntwort, let roh = j["projekte"] as? [[String: Any]],
           roh.allSatisfy({ ProjektInfo($0) != nil }) {
            // Zeitpläne und Daueraufgaben stehen unter „Automationen“, wie im Web. Dann zählen sie hier auch nicht mit.
            let automationen = roh.filter { $0["automationsverlauf"] as? Bool == true }
            projekte = roh.filter { $0["automationsverlauf"] as? Bool != true }.compactMap { ProjektInfo($0) }
            let wege = Zeichen.wege(j["zeichen_pfade"])
            var m: [String: Marken] = [:], z: [String: Zeichen] = [:]
            for p in roh { if let id = p["id"] as? String { m[id] = Marken(p["marken"]); z[id] = Zeichen(p["zeichen"], wege: wege) } }
            projektMarken = m; projektZeichen = z
            let summe = j["marken_summe"] as? [String: Any]
            projekteMarken = Marken.ohne(automationen.map { $0["marken"] }, in: summe?["projekte"])
            if projekteFehler { projekteFehler = false }
        } else {
            if projekteMarken.laeuft { projekteMarken.laeuft = false }
            if projektMarken.values.contains(where: \.laeuft) {
                projektMarken = projektMarken.mapValues { var m = $0; m.laeuft = false; return m }
            }
            if projekte.isEmpty, !projekteFehler { projekteFehler = true }
        }
        if !geladen { geladen = true }
    }

    func threadStandLeeren() {
        threadAbruf &+= 1
        bereichsListe = nil
        koordinator.laeuft = false
        koordinator.prozent = nil
        threadsStand = 0
        threads = threads?.map { t in
            var m = t.marken
            m.laeuft = false
            m.prozent = nil
            return ThreadEintrag(id: t.id, titel: t.titel, marken: m, zeichen: t.zeichen)
        }
    }

    // Den Fehler sofort verbrauchen, noch bevor SwiftUI den neuen Task startet.
    // Auch ein zweiter Tipp auf die bisherige Schaltfläche bleibt so wirkungslos.
    func threadWiederholungAnfordern() -> Bool {
        guard ladeFehler else { return false }
        ladeFehler = false
        return true
    }

    func threadsLaden(_ pid: String, verbund: Bool = true) async {
        guard !Task.isCancelled else { return }
        if ladeFehler { ladeFehler = false }
        threadAbruf &+= 1
        let nr = threadAbruf
        let j = try? await HubaiAPI.post("projekt", ["pid": pid, "nurAufgaben": true, "mitBaustand": true, "mitBereichen": true,
                                                   "mitVerbund": verbund, "mitBereichsThreads": verbund], frist: 8)
        guard nr == threadAbruf, !Task.isCancelled else { return }
        if !geladen { geladen = true }
        guard let j, j["id"] as? String == pid else {
            threadStandLeeren()
            threadsStand = 0
            ladeFehler = true
            return
        }
        // Bei einer Teilantwort zählt ausschließlich ihr aktueller Inhalt.
        // Ein fehlendes Threadfeld darf keine früheren Ziele wiederherstellen.
        let roh = j["threads"] as? [Any] ?? []
        let zeilen = roh.compactMap { $0 as? [String: Any] }
        // Ältere Antworten können gültige direkte Threads ohne Bereiche
        // enthalten. Fehler und veraltete Antworten passieren den Guard nicht.
        var ueberblick = j
        if !(j["bereiche"] is [Any]) {
            // Der direkte Teil ist gültig. Nur das optionale Zusatzfeld
            // auslassen und, falls beschädigt, erneutes Laden anbieten.
            if j["bereiche"] != nil { ladeFehler = true }
            ueberblick["bereiche"] = [[String: Any]]()
        }
        let gesamt: BereichsListe?
        if verbund, j["bereiche"] is [Any], let oben = j["hauptprojekt"] as? [String:Any], let id = oben["id"] as? String,
           let daten = j["verbund"] as? [String:Any] {
            gesamt = BereichsListe(daten, pid: id, nurQuelle: true)
        } else { gesamt = nil }
        let lokal = bereichsListe
        guard let blick = BereichsListe(ueberblick, pid: pid, vorher: lokal, teilantwort: ladeFehler, gesamt: gesamt) else {
            threadStandLeeren()
            threadsStand = 0
            ladeFehler = true
            return
        }
        let lokalerFehler = ladeFehler || blick.lokalDefekt
        if blick.unvollstaendig || (verbund && blick.haupt != nil && !blick.hauptBekannt) { ladeFehler = true }
        projektName = j["name"] as? String ?? projektName
        koordinator = Marken((j["koord"] as? [String: Any])?["marken"])
        // Nur die zuletzt gültig gemeldeten Ziele verwenden. Keine
        // zwischenzeitlich entfernten oder privaten Bereiche ergänzen.
        // Ohne Bereichsdaten kann es auch ein privates Projekt oder ein
        // Bereich sein. Keine Hauptzuordnung aus einer leeren Ersatzliste ableiten.
        bereichsListe = j["bereiche"] is [Any] ? blick : nil
        let wege = Zeichen.wege(j["zeichen_pfade"])
        zeichenStand(j)
        threadsStand = lokalerFehler ? 0 : (j["standZeit"] as? Double ?? 0)
        var gesehen = [String: Int]()
        var symbole = false
        threads = zeilen.compactMap { t in
            guard let id = t["id"] as? String, id != "neu",
                  ChatOrt("projekt:" + pid + "/" + id).tid == id,
                  gesehen[id] == nil else { return nil }
            gesehen[id] = gesehen.count
            let symbol = Zeichen(t["zeichen"], wege: wege)
            if symbol != nil { symbole = true }
            let meldung = t["bauStand"].flatMap { ProjektStand(["bauStand": $0]).bauStand.first }
            return ThreadEintrag(id: id, titel: t["titel"] as? String ?? "Thread", marken: Marken(t["marken"]),
                                 zeichen: symbol, meldung: meldung)
        }
        threadPosition = gesehen
        hatZeichen = symbole
    }

    /// Beim Schließen der Threadliste: Was dort blau oder rot war, hat er gesehen. Kommt es nicht an, bleibt die Zahl bis zum nächsten Mal.
    func threadsGesehen(_ pid: String) {
        guard threads != nil, threadsStand > 0 else { return }
        let bis = threadsStand // Was erst danach fertig wurde, stand hier noch nicht.
        Task { _ = try? await HubaiAPI.post("projekt", ["pid": pid, "nurAufgaben": true, "threadsGesehen": bis]) }
    }

    /// Hält Zahlen und Kugeln frisch, solange die Liste offen ist. Läuft irgendwo etwas, öfter. Zurück in der App lädt sie sofort.
    func auffrischen(_ pid: String?) async {
        // Der erste Threadabruf gehört zur aktiven Phase. Auch nach einer
        // Unterbrechung vor der ersten Antwort sofort wieder laden.
        var gewartet: UInt64 = pid != nil || geladen ? 20 : 0
        while !Task.isCancelled {
            let laeuft = inArbeit(pid)
            if gewartet >= (ladeFehler || projekteFehler ? 6 : laeuft ? 8 : 20) {
                gewartet = 0
                if let pid { await threadsLaden(pid) } else { await laden() }
            }
            do { try await Task.sleep(nanoseconds: 2_000_000_000) } catch { return }
            gewartet += 2
        }
    }

    /// Laufende Ziele bestimmen, wie oft die Liste ihre Kugeln und Zahlen aktualisiert.
    func inArbeit(_ pid: String?) -> Bool {
        if pid == nil { return chatsMarken.laeuft || projekteMarken.laeuft }
        return koordinator.laeuft || bereichsListe?.hauptMarken.laeuft == true ||
            bereichsListe?.aktiv == true || threads?.contains { $0.marken.laeuft } == true
    }

    // Nur solange die Seitenleiste sichtbar ist. Keine erneute Suche oder Verlaufsabfrage.
    func laeufeBeobachten(sichtbar: Bool) async {
        guard !Task.isCancelled else { return }
        if !laeufe.isEmpty { laeufe = [] }
        if liveFehler { liveFehler = false }
        guard sichtbar else { return }
        while !Task.isCancelled {
            let antwort = (try? await HubaiAPI.post("live", [:])) ?? [:]
            guard !Task.isCancelled else { return }
            let daten = antwort["laeufe"] as? [[String: Any]]
            let roh = daten ?? []
            var gesehen = Set<String>()
            var l: [LaufKurz] = []
            for x in roh {
                guard let id = x["id"] as? String, !id.isEmpty, gesehen.insert(id).inserted else { continue }
                let schritte = ChatSchritt.liste(x["schritte"])
                let ziel = x["ziel"] as? [String: Any] ?? [:]
                let chat: String? = (ziel["b"] as? String) == "hubai" ? (ziel["id"] as? String) : nil
                l.append(LaufKurz(id: id, titel: x["titel"] as? String ?? "Hubai überlegt", ki: x["ki"] as? String ?? "", schritt: schritte.aktuell?.text ?? "", stand: LaufStand(x, ziel: ziel), chat: chat))
            }
            if laeufe != l { laeufe = l }
            let fehler = daten == nil
            if liveFehler != fehler { liveFehler = fehler }
            let pause: UInt64 = l.isEmpty ? 30 : 10
            do { try await Task.sleep(nanoseconds: pause * 1_000_000_000) } catch { return }
        }
    }

    // Die Eingabe entwertet den alten Abruf synchron, auch bei A → B → A.
    func suchen(_ text: String) {
        guard !text.utf8.elementsEqual(suchtext.utf8) else { return }
        suchtext = text
        sucheAktualisieren()
    }

    func sucheAktualisieren() {
        suchstand = .wartet
        suchlauf = UUID()
    }

    /// Projektnamen werden ausschließlich in der geladenen Liste gesucht.
    func trefferLaden(_ id: UUID, chats: Bool) async {
        guard chats, sucht, id == suchlauf else { return }
        let s = begriff
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled, id == suchlauf else { return }
        let ausfall = chatAusfall
        let antwort = try? await HubaiAPI.post("chats", ["suche": s])
        guard !Task.isCancelled, id == suchlauf else { return }
        guard ausfall == chatAusfall, let j = antwort, let zeilen = j["gespraeche"] as? [[String: Any]],
              zeilen.allSatisfy({ $0["id"] is String }) else {
            suchstand = .fehler
            return
        }
        suchstand = .fertig(Self.eintraege(j))
    }

}

private extension View {
    /// Gibt im neuen Aussehen beim Drücken weich nach. Bisher waren Zeilen schlicht, andere Knöpfe im Standardstil.
    @ViewBuilder func nachgeben(_ neu: Bool, ruhig: Bool, zeile: Bool = false) -> some View {
        if neu { buttonStyle(DruckStil(ruhig: ruhig, skala: zeile ? 0.98 : 0.95)) }
        else if zeile { buttonStyle(.plain) }
        else { self }
    }
}

// Die App hat ein UIKit-Fenster mit AppDelegate. Die SwiftUI-Szenenphase
// allein belegt hier nicht, ob die sichtbare Leiste laden darf.
struct ThreadLadeziel: Equatable {
    let pid: String?
    let aktiv: Bool
    let versuch: Int
    var ziel: String? { aktiv ? pid : nil }
}

struct ChatSeitenleiste: View {
    let stil: ChatStil
    let neu: Bool
    let aktuell: String
    let laeuftHier: Bool
    let arbeitetHier: Bool
    /// Statt Chats und Projekten die Threads dieses Projekts
    var threads: String? = nil
    let aendern: @MainActor (ChatAktion, String) async -> Bool
    let waehlen: (String, String) -> Void
    let sprachmodus: () -> Void
    let gehe: ([String: Any]) -> Void
    let schliessen: () -> Void
    @StateObject private var liste = ChatListe()
    @Environment(\.scenePhase) private var phase
    @State private var appAktiv = false
    @State private var ladeversuch = 0
    @State private var umbenennen: ChatEintrag?
    @State private var neuerName = ""
    @State private var loeschen: ChatEintrag?
    @FocusState private var suchFokus: Bool
    @Environment(\.dynamicTypeSize) fileprivate var schriftgrad
    // Nur beim Öffnen gleiten die ersten Zeilen herein
    @State private var aufgetreten = false
    @State private var projekteAuf: Bool?       // nil: noch nicht umgeschaltet, dann passend zum offenen Chat
    @State private var chatAnzahl = 50
    @State private var projektAnzahl = 50
    @State private var auswahl = ProjektAuswahl()
    @Namespace private var gruppenRaum
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    private var gruppenRuhig: Bool { stil.wenigBewegung || systemRuhe }
    @State private var threadAnzahl = 50
    @State private var gesamtverlauf = false
    @State private var offeneBereiche: [String: Int] = [:]
    @State private var neuesProjekt = false
    @State private var symbolFuer: SymbolZiel?
    @State private var projektFehler: String?
    /// Zuletzt angesprungen. `nr` zählt, damit auch derselbe Eintrag noch einmal in die Mitte kommt.
    private struct Sprung: Equatable { var nr = 0; var ziel: String? }
    @State private var sprung = Sprung()
    @State private var gemeint: String?         // so lange eingefärbt
    private var zeigtProjekte: Bool { projekteAuf ?? (ChatOrt(aktuell).pid != nil) }

    private var gruppen: [(String, [ChatEintrag])] {
        let k = Calendar.current
        let l = liste.chats
        var g: [(String, [ChatEintrag])] = []
        let an = l.filter { $0.angeheftet }
        if !an.isEmpty { g.append(("Angeheftet", an)) }
        let rest = l.filter { !$0.angeheftet }
        let heute = rest.filter { k.isDateInToday($0.zeit) }
        let gestern = rest.filter { k.isDateInYesterday($0.zeit) }
        let woche = rest.filter { !k.isDateInToday($0.zeit) && !k.isDateInYesterday($0.zeit) && $0.zeit > Date().addingTimeInterval(-7 * 86400) }
        let frueher = rest.filter { $0.zeit <= Date().addingTimeInterval(-7 * 86400) && !k.isDateInYesterday($0.zeit) }
        if !heute.isEmpty { g.append(("Heute", heute)) }
        if !gestern.isEmpty { g.append(("Gestern", gestern)) }
        if !woche.isEmpty { g.append(("Letzte 7 Tage", woche)) }
        if !frueher.isEmpty { g.append(("Früher", frueher)) }
        return g
    }

    /// Beim Öffnen gestaffelt herein, ab der achten Zeile gemeinsam. Danach steht alles sofort.
    private func gleitend<Zeile: View>(_ zeile: Zeile, _ nr: Int) -> some View {
        zeile.auftritt(min(nr, 7), aktiv: !aufgetreten, ruhig: stil.wenigBewegung)
    }

    var body: some View {
        let breite = min(330, UIScreen.main.bounds.width * 0.84)
        let suchlauf = liste.suchlauf
        let chatsSuchen = !neu || (threads == nil && !zeigtProjekte)
        let laufSichtbar = phase == .active && !liste.sucht
        VStack(alignment: .leading, spacing: 0) {
            if neu { kopf }
            if !neu || threads == nil { suchfeld }
            zeilen(laufSichtbar)
            if !neu { fusszeile }
        }
        .frame(width: breite)
        .frame(maxHeight: .infinity)
        .background(stil.bg.ignoresSafeArea())
        .overlay(Rectangle().fill(stil.rand).frame(width: 0.5).ignoresSafeArea(), alignment: threads == nil ? .trailing : .leading)
        .task {
            if threads == nil { await liste.laden() }
            // Stehen die ersten Zeilen, gleitet beim Scrollen und Aktualisieren nichts mehr herein.
            try? await Task.sleep(nanoseconds: 700_000_000)
            aufgetreten = true
        }
        .task(id: phase == .active) { if neu, threads == nil, phase == .active { await liste.auffrischen(nil) } }
        .onAppear { appAktiv = UIApplication.shared.applicationState == .active }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            appAktiv = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            appAktiv = false
            if threads != nil { liste.threadStandLeeren() }
        }
        .task(id: ladeziel) { [ladeziel] in
            guard let pid = ladeziel.ziel, !Task.isCancelled else { return }
            if neu { await liste.auffrischen(pid) }
            else { await liste.threadsLaden(pid, verbund: false) }
        }
        .onDisappear {
            // Der Server kann nur die gesamte Liste quittieren. Solange
            // noch direkte Threads hinter „Mehr anzeigen“ liegen, bleiben
            // deren Hinweise beim nächsten Öffnen erhalten.
            if appAktiv, let threads, !neu || liste.bereichsListe?.ansicht(gesamt: gesamtverlauf).vollstaendig(threads, bis: threadAnzahl, aktuell: aktuell) != false {
                liste.threadsGesehen(threads)
            }
        }
        .onChange(of: suchlauf) { _ in aufgetreten = true }
        .task(id: laufSichtbar) { if !neu { await liste.laeufeBeobachten(sichtbar: laufSichtbar) } }
        .task(id: suchlauf) { await liste.trefferLaden(suchlauf, chats: chatsSuchen) }
        .sheet(item: $symbolFuer) { z in
            SymbolBlatt(ziel: z, stil: stil) {
                Task {
                    if let threads {
                        guard appAktiv else { return }
                        await liste.threadsLaden(threads, verbund: neu)
                    } else { await liste.laden(nachAenderung: true) }
                }
            }
        }
        .alert("Umbenennen", isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennen = nil } }), presenting: umbenennen) { c in
            TextField("Name", text: $neuerName)
            Button("Sichern") {
                let t = neuerName
                Task {
                    if await aendern(.umbenennen(t), c.id) { await liste.laden(nachAenderung: true) }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .alert("Neues Projekt", isPresented: $neuesProjekt) {
            TextField("Name", text: $neuerName)
            Button("Anlegen") { projektAnlegen(neuerName.trimmingCharacters(in: .whitespacesAndNewlines)) }
            Button("Abbrechen", role: .cancel) {}
        }
        .alert(projektFehler ?? "", isPresented: Binding(get: { projektFehler != nil }, set: { if !$0 { projektFehler = nil } })) { Button("OK") {} }
        .confirmationDialog("Chat löschen?", isPresented: Binding(get: { loeschen != nil }, set: { if !$0 { loeschen = nil } }), titleVisibility: .visible, presenting: loeschen) { c in
            Button("Löschen", role: .destructive) {
                Task {
                    guard !loeschschutz(c) else { return }
                    if await aendern(.loeschen, c.id), c.id != aktuell { await liste.laden(nachAenderung: true) }
                }
            }
        }
    }

    private var ladeziel: ThreadLadeziel {
        ThreadLadeziel(pid: threads, aktiv: appAktiv, versuch: ladeversuch)
    }

    private func zeilen(_ laufSichtbar: Bool) -> some View {
        ScrollViewReader { leser in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if neu {
                        neueListe
                    } else if let t = liste.treffer {
                        trefferListe(t)
                    } else {
                        alteListe(laufSichtbar)
                    }
                }
                .padding(.bottom, 12)
                .id("listenanfang")
            }
            .onChange(of: sprung) { s in
                // Erst stehen auch die Zeilen hinter „Mehr anzeigen“ da.
                DispatchQueue.main.async {
                    withAnimation(stil.wenigBewegung ? nil : Animation.easeInOut(duration: 0.35)) {
                        leser.scrollTo(s.ziel ?? "listenanfang", anchor: s.ziel == nil ? .top : .center)
                    }
                }
            }
            .task(id: sprung) {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if !Task.isCancelled, gemeint != nil { gemeint = nil }
            }
        }
    }

    /// Nochmal auf den offenen Reiter tippen: der Reihe nach zu allem mit einer Zahl, sonst nach oben (Antonius 25.12.).
    private func weiterSpringen() {
        let projekte = zeigtProjekte
        aufgetreten = true
        suchFokus = false
        if !liste.suchtext.isEmpty { liste.suchen("") }   // die Suche zeigt nur ihre Treffer
        let alle: [(id: String, titel: String, marken: Marken)] = projekte
            ? liste.projektListe.map { ($0.id, $0.name, liste.projektMarken[$0.id] ?? Marken()) }
            : liste.geordnet.map { ($0.id, $0.titel, marken($0)) }
        let ziel = Marken.naechstes(alle.map { ($0.id, $0.marken) }, nach: sprung.ziel)
        if let i = alle.firstIndex(where: { $0.id == ziel }) {
            let platz = projekte ? auswahl.zeigen(alle[i].id, in: liste.projektGruppen) ?? i : i
            let bis = (platz / 50 + 1) * 50
            if projekte { projektAnzahl = max(projektAnzahl, bis) } else { chatAnzahl = max(chatAnzahl, bis) }
            Ansage.sagen(alle[i].titel + ", " + alle[i].marken.gesprochen)
        }
        UISelectionFeedbackGenerator().selectionChanged()
        gemeint = ziel
        sprung = Sprung(nr: sprung.nr + 1, ziel: ziel)
    }

    private func projektAnlegen(_ name: String) {
        guard !name.isEmpty else { return }
        Task {
            do {
                let j = try await HubaiAPI.post("projekt-neu", ["name": name])
                if let pid = j["pid"] as? String { waehlen("projekt:" + pid, name) }
            } catch {
                // Kam nur die Antwort nicht an, steht das Projekt schon in der Liste.
                await liste.laden()
                projektFehler = liste.projekte.contains { $0.name == name } ? "Das Projekt „\(name)“ steht in der Liste." : error.localizedDescription
            }
        }
    }

    @ViewBuilder private func suchhinweis(leer: Bool) -> some View {
        switch liste.suchstand {
        case .wartet:
            Text("Suche läuft …").font(.subheadline).foregroundColor(stil.leise).padding(.horizontal, 18)
        case .fehler:
            VStack(alignment: .leading, spacing: 4) {
                Text(leer ? "Suche gerade nicht verfügbar." : "Nur geladene Titel durchsucht.")
                    .foregroundColor(stil.leise).fixedSize(horizontal: false, vertical: true)
                Button { liste.sucheAktualisieren() } label: {
                    Text(neu ? "Nochmal" : "Erneut versuchen").frame(minHeight: 44).contentShape(Rectangle())
                }
            }
            .font(.subheadline).padding(.horizontal, 18)
        case .fertig:
            if leer { Text("Nichts gefunden").font(.subheadline).foregroundColor(stil.leise).padding(.horizontal, 18) }
        }
    }

    private var suchfeld: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(stil.leise)
            TextField(neu ? "Suchen" : "Chats durchsuchen", text: Binding(get: { liste.suchtext }, set: { liste.suchen($0) }))
                .focused($suchFokus).foregroundColor(stil.text).submitLabel(.search)
                .frame(minHeight: neu ? 44 : nil)
            if !liste.suchtext.isEmpty {
                Button { liste.suchen("") } label: {
                    Image(systemName: "xmark.circle.fill").foregroundColor(stil.leise)
                        .frame(width: neu ? 44 : nil, height: neu ? 44 : nil).contentShape(Rectangle())
                }
                .accessibilityLabel("Suche löschen")
                .nachgeben(neu, ruhig: stil.wenigBewegung)
            }
        }
        .padding(.leading, 12).padding(.trailing, neu && !liste.suchtext.isEmpty ? 0 : 12)
        .padding(.vertical, neu ? 0 : 10)
        .background(RoundedRectangle(cornerRadius: neu ? 14 : 12, style: .continuous).fill(stil.fl2))
        .padding(.horizontal, 14).padding(.top, neu ? 4 : 14).padding(.bottom, 8)
    }

    @ViewBuilder private func trefferListe(_ t: [ChatEintrag]) -> some View {
        abschnitt("Treffer")
        suchhinweis(leer: t.isEmpty)
        ForEach(t) { c in chatZeile(c) }
    }

    private func abschnitt(_ t: String) -> some View {
        Text(t.uppercased(with: Locale(identifier: "de_DE")))
            .font(.caption.weight(.semibold))
            .foregroundColor(stil.leise.opacity(0.8))
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: Neues Aussehen (Antonius 25.12.): bei Chats nur Chats, bei Projekten nur Projekte. Eine Zeile ist ein Titel, rechts höchstens Kugel und Zahl.
extension ChatSeitenleiste {
    private var zielListe: BereichsListe? {
        guard appAktiv, let blick = liste.bereichsListe, blick.pid == threads, blick.hauptBekannt else { return nil }
        return blick
    }

    private func zielOeffnen(_ ziel: BereichsListe.Ziel, imBereich id: String? = nil) {
        guard appAktiv, let blick = liste.bereichsListe, blick.pid == threads else { return }
        if ChatOrt(ziel.id).pid != blick.pid && !blick.hauptBekannt { return }
        if let frisch = blick.ziel(ziel, imBereich: id) { waehlen(frisch.id, frisch.titel) }
    }

    private var kopf: some View {
        HStack(spacing: 10) {
            if let threads {
                Hauptziel(liste: zielListe, pid: threads, name: liste.projektName,
                          aktuell: aktuell, stil: stil, waehlen: { id, _ in
                    guard let blick = zielListe, id == "projekt:" + (blick.haupt?.id ?? threads) else { return }
                    waehlen(id, blick.haupt?.name ?? liste.projektName)
                }, schliessen: schliessen)
            } else {
                ListenUmschalter(projekte: Binding(get: { zeigtProjekte }, set: { projekteAuf = $0; aufgetreten = true; suchFokus = false; liste.suchen("") }),
                                 chatsMarken: liste.chatsMarken, projekteMarken: liste.projekteMarken, stil: stil) { weiterSpringen() }
            }
            if let threads, (liste.ladeFehler || liste.threads != nil) && zielListe == nil {
                Menu {
                    Button("Chat des aktuellen Projekts") {
                        guard appAktiv, zielListe == nil, liste.ladeFehler || liste.threads != nil else { return }
                        let id = "projekt:" + threads
                        if aktuell == id { schliessen() } else { waehlen(id, liste.projektName) }
                    }
                    Button {
                        guard appAktiv, zielListe == nil, liste.ladeFehler || liste.threads != nil else { return }
                        waehlen("projekt:" + threads + "/neu", "")
                    } label: { Text("Neuer Thread im aktuell geöffneten Projekt") }
                } label: {
                    Image(systemName: "plus").foregroundColor(stil.text).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Aktueller Projektchat und neuer Thread")
            } else if let threads, let haupt = zielListe?.haupt {
                Menu {
                    Section("Neuer Thread") {
                        Button { if appAktiv && zielListe?.haupt?.id == haupt.id { waehlen("projekt:" + haupt.id + "/neu", "") } } label: {
                            Text(verbatim: "Projekt · " + haupt.name)
                        }
                        Button { if appAktiv && zielListe?.haupt?.id == haupt.id { waehlen("projekt:" + threads + "/neu", "") } } label: {
                            Text(verbatim: "Bereich · " + liste.projektName)
                        }
                    }
                } label: {
                    Image(systemName: "plus").foregroundColor(stil.text).frame(width: 44, height: 44)
                        .background(stil.fl2, in: Circle())
                }
                .accessibilityLabel("Neuer Thread")
                .accessibilityHint("Projekt oder Bereich auswählen")
            } else {
                GlasKnopf(symbol: "plus", name: threads != nil ? "Neuer Thread" : zeigtProjekte ? "Neues Projekt" : "Neuer Chat", stil: stil) {
                    if let threads {
                        guard appAktiv, let blick = zielListe, blick.haupt == nil else { return }
                        waehlen("projekt:" + threads + "/neu", "")
                    }
                    else if zeigtProjekte { neuerName = ""; neuesProjekt = true }
                    else { waehlen("neu", "") }
                }
                .disabled(threads != nil && (!appAktiv || zielListe == nil))
            }
        }
        .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)
    }

    /// Die direkten Projektchats bleiben getrennt von den Arbeitsthreads.
    /// Für fremde Ziele gilt hier dieselbe geprüfte Zuordnung wie im Verlauf.
    @ViewBuilder private func projektChats(_ quelle: BereichsListe, _ threads: String) -> some View {
        let blick = quelle.ansicht(gesamt: gesamtverlauf)
        if let haupt = blick.haupt {
            let id = "projekt:" + threads
            ListenZeile(titel: "Bereich · " + liste.projektName, marken: liste.koordinator, stil: stil, hier: aktuell == id) {
                guard appAktiv, liste.bereichsListe?.pid == threads, liste.bereichsListe?.haupt?.id == haupt.id else { return }
                if aktuell == id { schliessen() } else { waehlen(id, liste.projektName) }
            }
            .padding(.horizontal, 8)
            .accessibilityHint(aktuell == id ? "Seitenleiste schließen" : "Projektchat öffnen")
        }
        if blick.hatGesamtverlauf {
            Toggle("Gesamtverlauf", isOn: $gesamtverlauf)
                .frame(minHeight: 44).padding(.horizontal, 22)
                .accessibilityHint("Threads aller Bereiche gemeinsam anzeigen")
        }
        if blick.haupt == nil && !blick.bereiche.isEmpty && !(blick.hatGesamtverlauf && gesamtverlauf) {
            ForEach(blick.bereiche) { b in
                bereich(b)
            }
            gruppenLinie
            Text("Eigene Threads").font(.caption.weight(.semibold))
                .padding(.horizontal, 22).accessibilityAddTraits(.isHeader)
        } else if !blick.bereiche.isEmpty {
            let hinweis = blick.bereiche.contains { !$0.koordinator.marken.gesprochen.isEmpty || !$0.marken.gesprochen.isEmpty }
            DisclosureGroup {
                ForEach(blick.bereiche) { b in
                    let z = b.koordinator
                    let direkt = z.marken.gesprochen
                    let zusammen = b.marken.gesprochen
                    let wert = zusammen.isEmpty || direkt == zusammen ? direkt :
                        [direkt, "Bereich · " + zusammen].filter { !$0.isEmpty }.joined(separator: " · ")
                    verweis(z, [z.titel, z.wann, wert])
                        .disabled(!blick.hauptBekannt)
                }
            } label: {
                Label("Projekte", systemImage: hinweis ? "bell.badge" : "folder")
                    .accessibilityValue(hinweis ? "Hinweise vorhanden" : "")
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 22)
        }
        let verdeckt = blick.verdeckt(ab: blick.anzahl(threadAnzahl), aktuell: aktuell)
        if !verdeckt.isEmpty {
            DisclosureGroup {
                ForEach(verdeckt.prefix(5)) { z in
                    verweis(z, [z.titel, z.herkunft, z.marken.gesprochen])
                        .disabled(!blick.hauptBekannt && ChatOrt(z.id).pid != threads)
                }
                if verdeckt.count > 5 {
                    Button("Alle Threads anzeigen") { threadAnzahl = max(threadAnzahl, blick.verlauf.count) }
                        .frame(minHeight: 44)
                }
            } label: {
                Label("Hinweise in weiteren Threads", systemImage: "bell.badge")
                    .fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
            }
            .padding(.horizontal, 22)
        }
    }

    @ViewBuilder private func bereich(_ b: BereichsListe.Bereich) -> some View {
        let umfang = offeneBereiche[b.id]
        Bereichskopf(bereich: b, offen: umfang != nil, stil: stil, oeffnen: {
            zielOeffnen(b.koordinator, imBereich: b.id)
        }, klappen: {
            guard let blick = zielListe, blick.ziel(b.koordinator, imBereich: b.id) != nil else { return }
            offeneBereiche[b.id] = offeneBereiche[b.id] == nil ? 10 : nil
        })
        .padding(.horizontal, 8)
        if let umfang {
            if b.zweig.isEmpty {
                leer("Hier sind keine Threads sichtbar. Tippe auf den Namen, um den Bereich zu öffnen.")
            }
            ForEach(b.zweig.prefix(umfang)) { z in
                BereichsThread(ziel: z, stil: stil) { zielOeffnen(z, imBereich: b.id) }
                    .padding(.horizontal, 8)
            }
            if b.zweig.count > umfang {
                let weitere = b.weitere(ab: umfang)
                ListenZeile(titel: "Mehr anzeigen", marken: weitere, stil: stil) {
                    guard offeneBereiche[b.id] == umfang else { return }
                    offeneBereiche[b.id] = umfang + 50
                }
                .padding(.horizontal, 8)
                .accessibilityHint(Text(verbatim: "Mehr Threads in " + b.name + " anzeigen"))
            }
        }
    }

    private func verweis(_ ziel: BereichsListe.Ziel, _ teile: [String]) -> some View {
        Button { zielOeffnen(ziel) } label: {
            Text(verbatim: teile.filter { !$0.isEmpty }.joined(separator: " · "))
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .foregroundColor(stil.text).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
    }

    @ViewBuilder private var neueListe: some View {
        if let threads, let blick = liste.bereichsListe {
            projektChats(blick, threads)
                .font(.subheadline.weight(.medium)).foregroundColor(stil.leise).tint(stil.akzent)
        }
        if zeigtProjekte && threads == nil ? liste.projekteFehler : liste.ladeFehler {
            Text(liste.bereichsListe?.hauptBekannt == false ? "Bereichszuordnung unklar. Die Liste lädt erneut." : "Gerade keine Verbindung. Die Liste lädt von selbst weiter.").font(.subheadline).foregroundColor(stil.leise)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 22).padding(.vertical, 8)
        }
        Group {
            if let threads { threadZeilen(threads) }
            else if zeigtProjekte { projektZeilen }
            else { chatZeilen }
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder private func threadZeilen(_ pid: String) -> some View {
        let alle = liste.threads ?? [], symbole = liste.hatZeichen
        if liste.threads == nil && !liste.ladeFehler && appAktiv {
            ProgressView("Threads werden geladen …")
                .frame(maxWidth: .infinity, minHeight: 60)
                .tint(stil.akzent).foregroundColor(stil.leise)
        }
        if liste.ladeFehler && appAktiv {
            Button {
                guard appAktiv, liste.threadWiederholungAnfordern() else { return }
                ladeversuch &+= 1
            } label: {
                Label("Threads neu laden", systemImage: "arrow.clockwise")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        if let blick = liste.bereichsListe?.ansicht(gesamt: gesamtverlauf) {
            let bis = blick.anzahl(threadAnzahl)
            let seite = blick.seite(bis: bis, aktuell: aktuell)
            ForEach(Array(seite.enumerated()), id: \.element.id) { nr, z in
                let trennen = nr + 1 < seite.count
                let ort = ChatOrt(z.id)
                if ort.pid == pid, let tid = ort.tid, let i = liste.threadPosition[tid], alle.indices.contains(i), alle[i].id == tid {
                    let t = alle[i]
                    direkteZeile(t, pid: pid, nr: nr, symbole: symbole, trenner: trennen)
                } else {
                    gleitend(ListenZeile(titel: z.titel, marken: z.marken, stil: stil, hier: z.id == aktuell,
                                         fund: z.herkunft, ganzeHerkunft: true, mitZeichen: symbole, trenner: trennen) {
                        zielOeffnen(z)
                    }, nr).disabled(!blick.hauptBekannt)
                }
            }
            mehr(blick.verlauf.count > seite.count) { threadAnzahl = bis + 50 }
            if !liste.ladeFehler && !blick.unvollstaendig && blick.verlauf.isEmpty { leer("Noch keine Threads") }
        } else {
            // Ohne gültigen Menüindex direkt über die gespeicherten
            // Einträge iterieren. Der LazyVStack baut nur sichtbare Zeilen.
            ForEach(alle) { t in
                let i = liste.threadPosition[t.id] ?? 0
                direkteZeile(t, pid: pid, nr: i, symbole: symbole, trenner: i + 1 < alle.count)
            }
            if liste.threads?.isEmpty == true && !liste.ladeFehler && appAktiv { leer("Keine direkten Threads") }
        }
    }

    private func direkteZeile(_ t: ThreadEintrag, pid: String, nr: Int, symbole: Bool, trenner: Bool) -> some View {
        let hier = ChatOrt(aktuell)
        return gleitend(ListenZeile(titel: t.titel, marken: t.marken, stil: stil, hier: hier.pid == pid && hier.tid == t.id, fund: t.hinweis, zeichen: t.zeichen, mitZeichen: symbole, trenner: trenner) {
                    guard appAktiv, threads == pid, let i = liste.threadPosition[t.id],
                          let zeilen = liste.threads, zeilen.indices.contains(i), zeilen[i].id == t.id else { return }
                    let t = zeilen[i]
                    waehlen("projekt:" + pid + "/" + t.id, t.titel)
                }
                .modifier(SymbolMenue(titel: t.titel, da: liste.zeichenAendern) { symbolFuer = SymbolZiel(art: .thread, id: "projekt:" + pid + "/" + t.id, titel: t.titel, zeichen: t.zeichen) }), nr)
    }

    @ViewBuilder private var projektZeilen: some View {
        let sucht = liste.sucht
        let alle = sucht ? liste.passendeProjekte.map { ProjektGruppe(haupt: $0) } : liste.projektGruppen
        let sichtbar = auswahl.zeilen(alle, bis: projektAnzahl)
        let kugeln = gruppenRuhig || sucht ? [:] : auswahl.kugelZiele(alle, bis: projektAnzahl, marken: liste.projektMarken)
        ForEach(Array(sichtbar.enumerated()), id: \.element.id) { i, zeile in
            let kugel = kugeln[zeile.id].map { GruppenKugel(ziel: $0, raum: gruppenRaum, wenigBewegung: gruppenRuhig) }
            gleitend(projektZeile(zeile, kugel: kugel, trenner: i + 1 < sichtbar.count), i)
        }
        mehr(alle.count > projektAnzahl) { projektAnzahl += 50 }
        if alle.isEmpty, liste.projekteDa { leer(sucht ? "Nichts gefunden" : "Noch keine Projekte") }
    }

    @ViewBuilder private var chatZeilen: some View {
        let treffer = liste.treffer, alle = treffer ?? liste.geordnet
        let sichtbar = Array(alle.prefix(chatAnzahl)), symbole = alle.contains { $0.zeichen != nil }
        // Angeheftetes steht oben für sich, darunter eine deutliche Linie.
        let grenze = treffer == nil ? sichtbar.lastIndex(where: \.angeheftet) : nil
        if let treffer { suchhinweis(leer: treffer.isEmpty) }
        ForEach(Array(sichtbar.enumerated()), id: \.element.id) { i, c in
            gleitend(chatZeileNeu(c, symbole, trenner: i + 1 < sichtbar.count && i != grenze), i)
            if i == grenze, i + 1 < sichtbar.count { gruppenLinie }
        }
        mehr(alle.count > chatAnzahl) { chatAnzahl += 50 }
        if treffer == nil, alle.isEmpty, liste.chatsDa { leer("Noch keine Chats") }
    }

    private var gruppenLinie: some View {
        Rectangle().fill(stil.rand).frame(height: 1).padding(.horizontal, 14).padding(.vertical, 8).accessibilityHidden(true)
    }

    @ViewBuilder private func projektZeile(_ zeile: ProjektAuswahl.Zeile, kugel: GruppenKugel?, trenner: Bool) -> some View {
        let pid = ChatOrt(aktuell).pid
        switch zeile {
        case .kopf(let g):
            let p = g.haupt
            let offen = auswahl.offen.contains(p.id)
            let hier = p.id == pid || (!offen && g.bereiche.contains { $0.id == pid })
            ProjektGruppenKopf(projekt: p, zeichen: liste.projektZeichen[p.id], stil: stil, offen: offen, hier: hier,
                               gemeint: gemeint == p.id, marken: offen ? liste.projektMarken[p.id] ?? Marken() : g.summe(liste.projektMarken),
                               gruppenKugel: kugel, oeffnen: { waehlen("projekt:" + p.id, p.name) }) {
                aufgetreten = true
                withAnimation(gruppenRuhig ? nil : .easeInOut(duration: 0.34)) { auswahl.klappen(p.id) }
            }
            .modifier(projektSymbol(p))
        case .ziel(let p, let stufe):
            ListenZeile(titel: p.name, marken: liste.projektMarken[p.id] ?? Marken(), stil: stil, hier: pid == p.id,
                        zeichen: liste.projektZeichen[p.id], mitZeichen: !liste.projektZeichen.isEmpty,
                        gruppenKugel: kugel, trenner: trenner, gemeint: gemeint == p.id) { waehlen("projekt:" + p.id, p.name) }
                .modifier(projektSymbol(p))
                .padding(.leading, stufe == .einzeln ? 0 : 20)
        }
    }

    private func projektSymbol(_ p: ProjektInfo) -> SymbolMenue {
        SymbolMenue(titel: p.name, da: liste.zeichenAendern) {
            symbolFuer = SymbolZiel(art: .projekt, id: p.id, titel: p.name, zeichen: liste.projektZeichen[p.id])
        }
    }

    private func loeschschutz(_ c: ChatEintrag) -> Bool { liste.laeuft.contains(c.id) || (c.id == aktuell && laeuftHier) }
    private func laeuft(_ c: ChatEintrag) -> Bool { c.marken.laeuft && (c.id != aktuell || arbeitetHier) }

    private func marken(_ c: ChatEintrag) -> Marken {
        // Was er gerade ansieht, ist gesehen.
        var marken = c.id == aktuell ? Marken(frage: c.marken.frage) : c.marken
        marken.laeuft = laeuft(c) && marken.frage == 0
        return marken
    }

    private func chatZeileNeu(_ c: ChatEintrag, _ symbole: Bool, trenner: Bool) -> some View {
        ListenZeile(titel: c.titel, marken: marken(c), stil: stil, hier: c.id == aktuell, fund: c.treffer, zeichen: c.zeichen, mitZeichen: symbole, trenner: trenner, gemeint: gemeint == c.id) { waehlen(c.id, c.titel) }
            .contextMenu {
                // Der ganze Titel, falls er in der Zeile abgeschnitten ist
                Section { chatMenue(c, laeuft: loeschschutz(c), loesen: "Lösen") } header: { Text(verbatim: c.titel) }
            }
    }

    @ViewBuilder private func mehr(_ da: Bool, _ tun: @escaping () -> Void) -> some View {
        if da {
            Button(action: tun) {
                Text("Mehr anzeigen").font(.subheadline.weight(.medium)).foregroundColor(stil.leise)
                    .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
            }
            .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        }
    }
    private func leer(_ t: String) -> some View {
        Text(t).font(.subheadline).foregroundColor(stil.leise).padding(.horizontal, 14).padding(.vertical, 10)
    }

    @ViewBuilder fileprivate func chatMenue(_ c: ChatEintrag, laeuft: Bool, loesen: String) -> some View {
        Button { neuerName = c.titel; umbenennen = c } label: { Label("Umbenennen", systemImage: "pencil") }
        Button {
            Task {
                if await aendern(.anheften(!c.angeheftet), c.id) { await liste.laden(nachAenderung: true) }
            }
        } label: { Label(c.angeheftet ? loesen : "Anheften", systemImage: c.angeheftet ? "pin.slash" : "pin") }
        if neu, liste.zeichenAendern {
            Button { symbolFuer = SymbolZiel(art: .chat, id: c.id, titel: c.titel, zeichen: c.zeichen) } label: { Label("Symbol ändern", systemImage: "paintpalette") }
        }
        Button(role: .destructive) { loeschen = c } label: { Label("Löschen", systemImage: "trash") }
            .disabled(laeuft)
    }
}

// MARK: Altes Aussehen (Entwurf H3, U2)
extension ChatSeitenleiste {
    @ViewBuilder private func alteListe(_ laufSichtbar: Bool) -> some View {
        aktion("square.and.pencil", "Neuer Chat", Color(red: 0.3, green: 0.55, blue: 1)) { waehlen("neu", "") }
        aktion("waveform", "Sprachmodus", Color(red: 0.96, green: 0.65, blue: 0.14)) { sprachmodus() }
        aktion("bolt.fill", "Live & Verlauf", Color(red: 0.24, green: 0.84, blue: 0.55)) { gehe(["b": "live", "hb": 1]) }
        if laufSichtbar && liste.liveFehler {
            Text("Aktivität nicht verfügbar").font(.caption).foregroundColor(stil.leise)
                .padding(.horizontal, 18).padding(.vertical, 8)
        }
        if laufSichtbar && !liste.laeufe.isEmpty {
            abschnitt("Aktivität")
            ForEach(liste.laeufe) { l in laufZeile(l) }
        }
        if !liste.projekte.isEmpty {
            abschnitt("Projekte")
            ForEach(Array(liste.hauptprojekte.enumerated()), id: \.element.id) { i, p in
                aktion("folder.fill", p.name, BalkenAnsicht.farben[(i + 1) % BalkenAnsicht.farben.count]) { gehe(["b": "projekte", "pid": p.id]) }
            }
        }
        ForEach(gruppen, id: \.0) { g in
            abschnitt(g.0)
            ForEach(g.1) { c in chatZeile(c) }
        }
    }

    private var fusszeile: some View {
        VStack(spacing: 0) {
            Divider().overlay(stil.rand)
            HStack(spacing: 18) {
                Button { gehe(["b": "start"]) } label: { Label("Zur App", systemImage: "house").font(.subheadline.weight(.medium)).foregroundColor(stil.text) }
                Spacer()
                Button { gehe(["b": "aussehen"]) } label: { Image(systemName: "paintbrush").foregroundColor(stil.leise) }.accessibilityLabel("Aussehen")
                Button { gehe(["b": "hubai"]) } label: { Image(systemName: "square.grid.2x2").foregroundColor(stil.leise) }.accessibilityLabel("Hubai: Chats, Projekte, Live")
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
    }

    private func aktion(_ s: String, _ t: String, _ farbe: Color, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            HStack(spacing: 11) {
                Image(systemName: s).font(.system(size: 14, weight: .semibold)).foregroundColor(farbe)
                    .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(farbe.opacity(0.16)))
                Text(t).font(.body).foregroundColor(stil.text).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chatZeile(_ c: ChatEintrag) -> some View {
        let laeuft = marken(c).laeuft
        return Button { waehlen(c.id, c.titel) } label: {
            HStack(spacing: 10) {
                if laeuft { Circle().fill(Color.green).frame(width: 7, height: 7).shadow(color: .green, radius: 4) }
                else { Circle().fill(KiFarbe.farbe(c.ki)).frame(width: 7, height: 7) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.titel).font(.body).foregroundColor(stil.text).lineLimit(1)
                    if let t = c.treffer, !t.isEmpty { Text(t).font(.caption).foregroundColor(stil.leise).lineLimit(2) }
                    else { Text(laeuft ? "Hubai überlegt" : unterzeile(c)).font(.caption).foregroundColor(stil.leise).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if c.angeheftet { Image(systemName: "pin.fill").font(.caption2).foregroundColor(stil.leise) }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c.id == aktuell ? stil.fl2 : Color.clear))
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(c.id == aktuell ? .isSelected : [])
        .contextMenu { chatMenue(c, laeuft: loeschschutz(c), loesen: "Nicht mehr anheften") }
    }

    /// „Claude · 14:12“ (Entwurf U2)
    private func unterzeile(_ c: ChatEintrag) -> String {
        let n = KiFarbe.name(c.ki)
        let w = KiFarbe.wann(c.zeit)
        return n.isEmpty ? w : n + " · " + w
    }

    /// Ein laufender Lauf: Tipp öffnet den Chat dazu, sonst die Live-Seite
    private func laufZeile(_ l: LaufKurz) -> some View {
        let unten: String = [KiFarbe.name(l.ki), l.stand.wartend ? "" : l.schritt].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button {
            if let c = l.chat { waehlen(c, l.titel) } else { gehe(["b": "live", "hb": 1]) }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(KiFarbe.farbe(l.ki)).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.titel).font(.body).foregroundColor(stil.text).lineLimit(1)
                    if !unten.isEmpty { Text(unten).font(.caption).foregroundColor(stil.leise).lineLimit(1) }
                    if case .checkliste(let fertig, let alle) = l.stand {
                        Text("Checkliste · \(fertig) von \(alle)").font(.caption.monospacedDigit()).foregroundColor(stil.text)
                        ProgressView(value: Double(fertig), total: Double(alle)).progressViewStyle(.linear).tint(KiFarbe.farbe(l.ki)).accessibilityHidden(true)
                    } else if l.stand.wartend { Text(l.kurz).font(.caption).foregroundColor(stil.text) }
                }
                Spacer(minLength: 0)
                Circle().fill(l.stand.wartend ? Color.orange : Color.green).frame(width: 7, height: 7)
            }
            .padding(.horizontal, 18).padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sprachmodus (H4)

@MainActor
final class SprachSteuerung: ObservableObject {
    @Published var zustand: KugelZustand = .stumm {
        didSet { if zustand != oldValue { Wach.halten("sprachmodus", aktiv && zustand != .stumm, hoechstens: 600) } }
    }
    @Published private(set) var mikroBereit = false
    @Published var pegel: Double = 0
    @Published var duText = ""
    @Published var hubaiText = ""
    weak var m: ChatModell?
    private var aktiv = true
    // Beim Dazwischenreden wechselt die Gesprächsrunde, das Mikrofon läuft weiter.
    private var mikroID: UUID?
    // Ein Start in einer anderen Ansicht entzieht uns den Zugriff auf das gemeinsame Mikrofon.
    private var letzterStart: Int?
    private var hatMikro: Bool { mikroID != nil && letzterStart == Sprache.shared.startNr }

    private func aufnahmeVerwerfen() {
        let meine = hatMikro
        mikroID = nil
        mikroBereit = false
        if meine {
            Sprache.shared.abbrechen()
            letzterStart = Sprache.shared.startNr
        }
        prueft = false
        pegel = 0
    }

    private var prueft = false   // Mikrofon ist aus, hubai prüft den Text noch (genaue Erkennung)
    // Antonius 10.12.: „genau so gut wie bei Claude und Hubai am Auto“. Die Antwort wird schon vorgelesen, während Hubai
    // schreibt, und er kann dazwischenreden: Dafür läuft das Mikrofon mit, solange Hubai spricht.
    private var runde = 0            // zählt Frage und Antwort: Was zu einer alten Runde gehört, meldet sich nicht mehr
    private var mikroMit = false     // Mikrofon läuft, während Hubai spricht
    private var mikroStartet = false // … und geht gerade erst an: Der Text wartet so lange
    private var wartet: (text: String, id: String, ende: Bool)?
    private var nachUnterbrechen = false   // die laufende Aufnahme begann damit, dass er dazwischengeredet hat

    /// Dazwischenreden: an, solange er es nicht abschaltet. Über Bluetooth nicht (das offene Mikrofon drückt den Ton dort auf Telefon-Qualität).
    private var perStimme: Bool { (UserDefaults.standard.object(forKey: "sprachUnterbrechen") as? Bool ?? true) && !Sprache.tonUeberBluetooth }

    func start(_ m: ChatModell) { self.m = m; aktiv = true; hoeren() }

    func hoeren() {
        guard aktiv else { return }
        runde += 1
        Vorleser.shared.stopp()
        Vorleser.shared.fremdeSitzung = false
        mikroMit = false; mikroStartet = false; wartet = nil; nachUnterbrechen = false
        mikroBereit = false
        prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let idMikro = UUID()
        mikroID = idMikro
        Sprache.shared.start(melden: { [weak self] d in
            Task { @MainActor in self?.empfang(d, id: idMikro) }
        }, bereit: { [weak self] in
            guard let self, self.mikroID == idMikro, self.hatMikro else { return }
            self.mikroBereit = true
        }, pauseBeendet: true, echo: perStimme)
        letzterStart = Sprache.shared.startNr
    }

    private func empfang(_ d: [String: Any], id: UUID) {
        guard aktiv, mikroID == id, hatMikro else { return }
        if d["art"] as? String == "unterbrochen" { unterbrochen(); return }
        guard zustand == .hoert || prueft else { return }
        if d["art"] as? String == "pegel" { pegel = (d["wert"] as? Float).map(Double.init) ?? (d["wert"] as? Double) ?? 0; return }
        duText = d["text"] as? String ?? duText
        // Er ist fertig mit Reden, hubai prüft den Text noch: Die Kugel zeigt schon „denkt“
        if d["prueft"] as? Bool == true { prueft = true; pegel = 0; zustand = .denkt }
        guard d["fertig"] as? Bool == true else { return }
        mikroBereit = false
        if prueft { prueft = false; zustand = .hoert }
        let t = duText
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let f = d["fehler"] as? String { hubaiText = f; zustand = .stumm; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.aktiv, self.mikroID == id, self.hatMikro, self.zustand == .hoert else { return }
                self.hoeren()
            }
            return
        }
        // Nur „Stopp“ oder „Warte“ dazwischengerufen: Hubai schweigt und hört einfach wieder zu, ohne darauf zu antworten
        let nurStopp = nachUnterbrechen && Self.nurStopp(t)
        nachUnterbrechen = false
        if nurStopp { hoeren(); return }
        senden(t)
    }
    static func nurStopp(_ t: String) -> Bool {
        let w = Sprache.woerter(t)
        let dazu: Set<String> = ["bitte", "mal", "kurz", "ok", "okay", "danke", "jetzt", "sei", "still"]
        return !w.isEmpty && w.count <= 4 && w.allSatisfy { Sprache.stoppWoerter.contains($0) || dazu.contains($0) } && w.contains { Sprache.stoppWoerter.contains($0) }
    }

    private func senden(_ t: String) {
        guard let m = m else { return }
        runde += 1
        let r = runde
        zustand = .denkt
        hubaiText = ""
        Task {
            // Hat er Hubai gerade unterbrochen, läuft die abgebrochene Antwort auf hubai noch kurz aus: so lange warten (höchstens 5 s)
            var warte = 0
            while m.laeuft, warte < 12, aktiv, runde == r {
                try? await Task.sleep(nanoseconds: 400_000_000)
                await m.laden()
                warte += 1
            }
            guard aktiv, runde == r else { return }
            let wartet = m.offeneSendung
            let ok = await m.senden(t, sprache: true, gespraech: true)
            // Solange eine Nachricht offen ist, geht nichts Neues raus: Das Gesagte kommt als Entwurf in den Chat.
            if !ok, wartet { m.rueckgabe = SendeRueckgabe(text: t, anhaenge: []) }
            guard aktiv, runde == r else { return }
            guard ok else {
                hubaiText = m.offeneSendung ? "Eine Nachricht ist noch nicht bestätigt. Bitte im Chat prüfen." : m.fehler ?? m.rueckgabe?.grund ?? "Das hat nicht geklappt."
                zustand = .stumm
                return
            }
            // Während Hubai schreibt: fertige Sätze schon vorlesen
            let id = "sprache-\(r)-\(Int(Date().timeIntervalSince1970))"
            var letzter = ""
            var n = 0
            while aktiv && runde == r && (m.laeuft || m.sendet) && n < 1500 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                n += 1
                await m.laden()
                guard aktiv, runde == r else { return }
                if m.laeuft, m.entwurf != letzter { letzter = m.entwurf; mitlesen(letzter, id: id, ende: false, runde: r) }
            }
            guard aktiv, runde == r else { return }
            guard let a = m.nachrichten.last(where: { !$0.geteilt && $0.wer != "threads" && !(m.imProjekt && $0.wer == "system") }), a.wer != "du" else {
                if zustand == .spricht { mitlesen("", id: id, ende: true, runde: r) } else { zustand = .stumm }
                return
            }
            mitlesen(a.text, id: id, ende: true, runde: r)
        }
    }

    /// Antwort vorlesen, auch schon während Hubai schreibt (immer der ganze bisherige Text). Mit dem ersten fertigen Satz
    /// geht zuerst das Mikrofon zum Mithören an (mit Echo-Unterdrückung), dann spricht die Stimme.
    private func mitlesen(_ text: String, id: String, ende: Bool, runde r: Int) {
        guard aktiv, runde == r else { return }
        let k = ChatParser.klartext(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if zustand == .denkt {
            guard hatMikro else { zustand = .stumm; return }
            if k.isEmpty { if ende { hoeren() }; return }
            guard ende || Vorleser.satzende(Array(k + " "), ab: 0) != nil || k.contains("\n") else { return }   // noch kein ganzer Satz da
            zustand = .spricht
            if perStimme {
                mikroMit = true; mikroStartet = true
                Vorleser.shared.stopp()
                Vorleser.shared.fremdeSitzung = true
                let idMikro = UUID()
                mikroID = idMikro
                Sprache.shared.start(
                    melden: { [weak self] d in Task { @MainActor in self?.empfang(d, id: idMikro) } },
                    bereit: { [weak self] in Task { @MainActor in self?.mikroDa(true, runde: r) } },
                    scheitern: { [weak self] _ in Task { @MainActor in self?.mikroDa(false, runde: r) } },
                    pauseBeendet: true, echo: true, mithoeren: { Vorleser.shared.gesagt })
                letzterStart = Sprache.shared.startNr
                // Geht das Mikrofon nicht gleich an, spricht Hubai trotzdem (dann wird nur per Tippen unterbrochen)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let s = self, s.mikroStartet, s.runde == r, s.mikroID == idMikro else { return }
                    if s.hatMikro { s.aufnahmeVerwerfen() }
                    s.mikroDa(false, runde: r)
                }
            } else {
                mikroMit = false; mikroStartet = false
                Vorleser.shared.fremdeSitzung = false
            }
        }
        guard zustand == .spricht else { return }
        if !k.isEmpty { hubaiText = k.count > 260 ? String(k.prefix(260)) + " …" : k }
        if mikroStartet { wartet = (text, id, ende); return }
        vorlesen(text, id: id, ende: ende, runde: r)
    }

    private func vorlesen(_ text: String, id: String, ende: Bool, runde r: Int) {
        Vorleser.shared.mitlesen(text, id: id, ende: ende) { [weak self] in
            Task { @MainActor in self?.ausgeredet(runde: r) }
        }
    }

    /// Das Mikrofon zum Mithören läuft (oder ging nicht an, dann wird nur per Tippen unterbrochen): jetzt spricht die Stimme
    private func mikroDa(_ ok: Bool, runde r: Int) {
        guard aktiv, runde == r, mikroStartet else { return }
        mikroStartet = false
        guard letzterStart == Sprache.shared.startNr else {
            mikroMit = false; wartet = nil; zustand = .stumm
            Vorleser.shared.fremdeSitzung = false
            return
        }
        if !ok { mikroMit = false; Vorleser.shared.fremdeSitzung = false }
        if let w = wartet { wartet = nil; vorlesen(w.text, id: w.id, ende: w.ende, runde: r) }
    }

    /// Hubai hat alles gesagt: wieder zuhören. Läuft das Mikrofon schon mit, geht es ohne Pause weiter.
    private func ausgeredet(runde r: Int) {
        guard aktiv, runde == r, zustand == .spricht else { return }
        Vorleser.shared.fremdeSitzung = false
        guard letzterStart == Sprache.shared.startNr else { zustand = .stumm; return }
        guard mikroMit, Sprache.shared.jetztZuhoeren() else { hoeren(); return }
        runde += 1
        mikroMit = false; nachUnterbrechen = false
        mikroBereit = true
        prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Er redet dazwischen: Hubai schweigt sofort, was er sagt, läuft schon als neue Aufnahme
    private func unterbrochen() {
        guard zustand == .spricht, mikroMit else { return }
        runde += 1
        mikroMit = false; mikroStartet = false; wartet = nil; nachUnterbrechen = true
        Vorleser.shared.stopp()
        Vorleser.shared.fremdeSitzung = false
        mikroBereit = true
        prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        antwortStoppen()
    }

    /// Schreibt Hubai noch an der Antwort, die er gerade nicht mehr hören will: abbrechen, damit die neue Frage gleich losgehen kann
    private func antwortStoppen() {
        // Ein Projekt arbeitet weiter, dort reiht sich die neue Frage ein
        guard let m = m, m.laeuft, !m.imProjekt else { return }
        Task { await m.stoppen() }
    }

    /// Kugel antippen: beim Sprechen unterbrechen, beim Zuhören sofort abschicken, sonst wieder zuhören
    func kugelTippen() {
        switch zustand {
        case .spricht:
            guard letzterStart == Sprache.shared.startNr else { return }
            antwortStoppen(); hoeren()
        case .hoert:
            if hatMikro && mikroBereit { Sprache.shared.stop() }
            else { aufnahmeVerwerfen(); zustand = .stumm }
        case .stumm, .ruhe: hoeren()
        case .denkt: break
        }
    }

    func stummSchalten() {
        if zustand == .hoert || prueft { aufnahmeVerwerfen(); zustand = .stumm }
        else if zustand == .stumm { hoeren() }
    }

    func ende() {
        aktiv = false
        Wach.halten("sprachmodus", false)
        runde += 1
        if zustand == .hoert || prueft || mikroMit || mikroStartet { aufnahmeVerwerfen() }
        mikroMit = false; mikroStartet = false; wartet = nil
        Vorleser.shared.stopp()
        Vorleser.shared.fremdeSitzung = false
    }
}

// Beim Lesen bleibt die Stelle erhalten, auch wenn Hubai schon weiterspricht.
private struct LiveMitschrift: View {
    @ObservedObject var live: LiveSteuerung
    let hoehe: CGFloat
    let neuesAussehen: Bool
    let wenigBewegung: Bool
    private struct Lesestand {
        let frage: String
        let antwort: String
        let nummer: Int
    }
    @State private var stand: Lesestand?

    private func lesen() {
        stand = Lesestand(frage: live.frage.original, antwort: live.antwort.original, nummer: live.textStand)
    }

    var body: some View {
        let frage = stand?.frage ?? live.frage.vorschau
        let antwort = stand?.antwort ?? live.antwort.vorschau
        VStack(spacing: 0) {
            if let stand {
                HStack {
                    Button { self.stand = nil } label: {
                        Text("Zurück zu Live").frame(minHeight: 44).contentShape(Rectangle())
                    }
                    Spacer(minLength: 4)
                    if stand.nummer != live.textStand {
                        Button(action: lesen) {
                            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Neue Mitschrift anzeigen")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
            } else if live.frage.nurEnde || live.antwort.nurEnde {
                Button(action: lesen) {
                    Label("Volltext", systemImage: "text.alignleft")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Aktuelle Mitschrift vollständig lesen")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !frage.isEmpty {
                        Text(verbatim: frage).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !antwort.isEmpty {
                        Text(verbatim: antwort).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                    }
                    if !live.auftraege.isEmpty {
                        HStack(spacing: 8) {
                            if neuesAussehen {
                                Arbeitspunkte(farbe: .primary, wenigBewegung: wenigBewegung)
                            } else {
                                ProgressView().tint(.white)
                            }
                            Text("Hubai überlegt im Hintergrund").font(.caption)
                        }
                        if neuesAussehen {
                            // Der Zustandstext zeigt nur zwei Zeilen, hier steht der Auftrag ganz.
                            ForEach(live.auftraege.sorted { $0.key < $1.key }, id: \.key) { auftrag in
                                Text(verbatim: auftrag.value).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(stand?.nummer)
        }
        .buttonStyle(.plain)
        .frame(maxHeight: stand == nil ? min(174, hoehe * 0.24) : hoehe * 0.46)
    }
}

private extension View {
    /// Das Symbol wechselt weich, etwa beim Stummschalten.
    @ViewBuilder func symbolWechsel(_ symbol: String, ruhig: Bool) -> some View {
        if ruhig {
            self
        } else if #available(iOS 17.0, *) {
            contentTransition(.symbolEffect(.replace)).animation(Bewegung.blende, value: symbol)
        } else {
            contentTransition(.opacity).animation(Bewegung.blende, value: symbol)
        }
    }
}

/// Zustand in Worten: blendet weich über. Die Zeilenzahl steht fest, damit darunter nichts rutscht.
private struct Zustandstext: View {
    let text: String
    let ruhig: Bool
    @Environment(\.dynamicTypeSize) private var schriftgrad

    var body: some View {
        ZStack(alignment: .top) {
            Text(verbatim: text)
                .lineLimit(schriftgrad.isAccessibilitySize ? 4 : 2, reservesSpace: true)
                .multilineTextAlignment(.center)
                .id(text)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .animation(ruhig ? nil : Bewegung.blende, value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Farben des Kugelbilds: #32B4FF, #535DF9, #8448FF
private enum SprachFarbe {
    static let blau = Color(red: 50.0 / 255, green: 180.0 / 255, blue: 1)
    static let indigo = Color(red: 83.0 / 255, green: 93.0 / 255, blue: 249.0 / 255)
    static let violett = Color(red: 132.0 / 255, green: 72.0 / 255, blue: 1)
}

/// Wellen hinter der Kugel: beim Zuhören so stark wie der echte Pegel, beim Sprechen gleichmäßig.
/// Reine Verzierung ohne eigenen Platz. Bei Stille klingen sie aus, danach gibt es keinen Taktgeber mehr.
private struct Wellenringe: View {
    let groesse: CGFloat
    let zustand: KugelZustand
    let pegel: Double
    let still: Bool        // reduzierte Bewegung oder App im Hintergrund
    @State private var staerke: Double = 0
    @State private var takt = false
    private static let weite: CGFloat = 1.6
    private static let dauer: Double = 2.8
    private static let farben: [Color] = [SprachFarbe.blau, SprachFarbe.indigo, SprachFarbe.violett]

    // In Stufen, damit nicht jedes Rauschen eine neue Bewegung auslöst
    private var ziel: Double {
        if still { return 0 }
        switch zustand {
        case .spricht: return 0.65
        case .hoert: return pegel < 0.08 ? 0 : 0.3 + 0.7 * min(1, (pegel * 5).rounded(.up) / 5)
        default: return 0
        }
    }

    var body: some View {
        ZStack {
            if takt && !still {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { zeit in
                    ringe(zeit.date.timeIntervalSinceReferenceDate / Self.dauer)
                }
                .transaction { $0.animation = nil }
                .transition(.identity)
            }
        }
        .frame(width: groesse * Self.weite, height: groesse * Self.weite)
        .scaleEffect(0.9 + 0.1 * CGFloat(staerke))
        .opacity(staerke)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { anpassen(ziel) }
        .onChange(of: ziel) { neu in anpassen(neu) }
        .task(id: ziel > 0) {
            guard ziel == 0, takt else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            takt = false
        }
    }

    /// Schnell lauter, langsam leiser: Kurze Sprechpausen flackern nicht.
    private func anpassen(_ neu: Double) {
        if neu > 0 { takt = true }
        let art = Animation.spring(response: neu > staerke ? 0.3 : 1, dampingFraction: 1)
        withAnimation(still ? nil : art) { staerke = neu }
    }

    private func ringe(_ runde: Double) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in ring(i, weg: (runde + Double(i) / 3).truncatingRemainder(dividingBy: 1)) }
        }
    }

    /// `weg` läuft von 0 (Rand der Kugel) bis 1 (ganz außen, unsichtbar)
    private func ring(_ i: Int, weg: Double) -> some View {
        let innen: CGFloat = 1 / Self.weite
        return Circle()
            .stroke(Self.farben[i].opacity(0.6), lineWidth: 2)
            .scaleEffect(innen + (1 - innen) * CGFloat(weg))
            .opacity((1 - weg) * min(1, weg * 5))
    }
}

struct SprachModus: View {
    @ObservedObject var m: ChatModell
    let stil: ChatStil
    let schliessen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var wenigerBewegung
    @Environment(\.scenePhase) private var phase
    @StateObject private var s = SprachSteuerung()
    // Live über hubai (Antonius 13.12.), sonst der bisherige Weg (Erkennen → Hubai-Chat → Vorlesen)
    @StateObject private var live = LiveSteuerung()
    @State private var mitLive = true
    @State private var schirmGross = false
    @State private var quer = false          // iPhone im Querformat: Da passt nur das Bild
    @Environment(\.dynamicTypeSize) private var schrift

    private var zustand: KugelZustand { mitLive ? live.zustand : s.zustand }
    private var pegel: Double { mitLive ? live.pegel : s.pegel }
    private var ruhe: Bool { wenigerBewegung || stil.wenigBewegung }
    // Der bisherige Weg meldet Dezibel: Raumrauschen liegt dort bei etwa einem Drittel, Live meldet dann fast 0
    private var lautstaerke: Double { mitLive ? live.pegel : max(0, (s.pegel - 0.35) / 0.65) }
    private var zustandText: String {
        if mitLive {
            if live.meldung != nil { return "Live-Gespräch gestoppt" }
            if !live.bereit { return "Verbinde mit Hubai Live …" }
            if !live.mikroLiefert && !live.stumm { return "Mikrofon wird geprüft …" }
            switch live.zustand {
            case .hoert: return "Ich höre zu … rede einfach"
            case .denkt: return live.auftraege.values.first.map { "Hubai erledigt: \($0)" } ?? "Hubai überlegt …"
            case .spricht: return "Hubai spricht · einfach dazwischenreden"
            case .stumm: return "Mikro aus · tippe auf das Mikro"
            case .ruhe: return ""
            }
        }
        switch s.zustand {
        case .hoert: return s.mikroBereit ? "Ich höre zu …" : "Mikrofon startet …"
        case .denkt:
            let jetzt = m.arbeitsPause ?? m.schritte.aktuell?.jetzt ?? ""
            return jetzt.isEmpty ? "Hubai überlegt …" : jetzt
        case .spricht: return "Hubai spricht · tippen zum Unterbrechen"
        case .stumm: return "Mikro aus · tippe auf die Kugel"
        case .ruhe: return ""
        }
    }

    /// Was Hubai gerade am PC oder Home-Server zeigt und tut (Entwurf G3)
    private func schirmKarte(_ schirm: LiveSchirm, hoehe: CGFloat) -> some View {
        // Der Chat dahinter kann hell sein, das Vollbild ist immer dunkel.
        var farben = stil
        farben.akzent = .accentColor
        farben.fl = Grund.karte.farbe(hell: false)
        farben.rand = Grund.rand.farbe(hell: false)
        farben.text = Grund.text.farbe(hell: false)
        farben.leise = Grund.leise.farbe(hell: false)
        return GespraechsSchirm(schirm: schirm, stil: farben, schritte: schrift.isAccessibilitySize ? 0 : hoehe < 700 ? 1 : 3,
                                gross: { schirmGross = true }, schliessen: { live.schirmZu() },
                                sieht: { live.schirmDa(schirm.nr, $0) }, geraet: LiveGeraet.von(schirm.id))
            .frame(maxWidth: 560)
            .auftritt(ruhig: stil.wenigBewegung, anker: .top)
            .id(schirm.nr)
    }

    private var vollbild: some View {
        GeometryReader { platz in
            vollbildInhalt(hoehe: platz.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.dark)
    }

    private func vollbildInhalt(hoehe: CGFloat) -> some View {
        let zeigtLive = mitLive && live.meldung == nil
        let eng = zeigtLive && hoehe < 680
        // Mit Live-Karte gehört der Platz dem Bild: Kugel und Mitschrift werden kleiner
        let schirm = zeigtLive ? live.schirm : nil
        let kugel: CGFloat = schirm != nil ? (eng ? 52 : 72) : eng ? 96 : 190
        let luft: CGFloat = schirm != nil ? 12 : eng ? 22 : m.neuesAussehen ? 30 : 44
        return ZStack {
            if m.neuesAussehen {
                Grund.bg.farbe(hell: false).ignoresSafeArea()
            } else {
                RadialGradient(colors: [Color(red: 0.08, green: 0.1, blue: 0.18), Color(red: 0.02, green: 0.03, blue: 0.05)],
                               center: UnitPoint(x: 0.5, y: 0.38), startRadius: 10, endRadius: 520).ignoresSafeArea()
            }
            VStack(spacing: 0) {
                HStack {
                    Text(m.istNeu ? "Hubai" : m.titel).font(.subheadline.weight(.semibold)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 24).padding(.top, 14)
                if let schirm {
                    schirmKarte(schirm, hoehe: hoehe).padding(.horizontal, 16).padding(.top, 12).layoutPriority(1)
                }
                Spacer()
                HubaiKugel(groesse: kugel, zustand: zustand, pegel: pegel, ruhig: m.neuesAussehen, wenigBewegung: stil.wenigBewegung)
                    .onTapGesture { if mitLive { live.kugelTippen() } else { s.kugelTippen() } }
                    .accessibilityLabel("Hubai-Kugel")
                    .accessibilityAddTraits(.isButton)
                    .background {
                        if m.neuesAussehen {
                            Wellenringe(groesse: kugel, zustand: zustand, pegel: lautstaerke, still: ruhe || phase != .active)
                        }
                    }
                if m.neuesAussehen {
                    Zustandstext(text: zustandText, ruhig: ruhe)
                        .font(.footnote.weight(.medium)).foregroundColor(.white.opacity(0.86))
                        .padding(.horizontal, 16).padding(.top, luft)
                } else {
                    Text(zustandText).font(.footnote.weight(.medium)).foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center).padding(.horizontal, 16)
                        .padding(.top, luft).animation(.easeOut, value: zustand)
                }
                if zeigtLive {
                    LiveMitschrift(live: live, hoehe: schirm != nil ? hoehe * 0.6 : hoehe, neuesAussehen: m.neuesAussehen, wenigBewegung: stil.wenigBewegung)
                        .padding(.horizontal, 24).padding(.vertical, 12)
                } else {
                    weitereSprache
                }
                Spacer()
                HStack(spacing: 28) {
                    knopf(zustand == .stumm ? "mic.slash.fill" : "mic.fill", hinter: Color.white.opacity(zustand == .stumm ? 0.28 : 0.12), name: zustand == .stumm ? "Mikrofon einschalten" : "Stummschalten") { if mitLive { live.stummSchalten() } else { s.stummSchalten() } }
                        .disabled(mitLive && !live.bereit)
                    knopf("xmark", hinter: Color(red: 1, green: 0.27, blue: 0.23), name: "Beenden") { beenden() }
                }
                .padding(.bottom, eng || schirm != nil ? 16 : 40)
            }
        }
    }

    private var weitereSprache: some View {
        let hubaiText = mitLive ? (live.meldung ?? "") : s.hubaiText
        return VStack(spacing: 14) {
            if !mitLive && !s.duText.isEmpty { Text("„\(s.duText)“").font(.body).foregroundColor(.white.opacity(0.85)).multilineTextAlignment(.center).lineLimit(4) }
            if !hubaiText.isEmpty { Text(hubaiText).font(.body.weight(.semibold)).foregroundColor(.white).multilineTextAlignment(.center).lineLimit(6) }
            if mitLive && live.meldung != nil {
                Button("Nochmal") { live.start() }
                    .buttonStyle(.borderedProminent)
                if live.zugriffFehlt {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("iPhone-Einstellungen öffnen", destination: url).foregroundColor(.white)
                    }
                } else {
                    Button("Bisherigen Sprachmodus nutzen") {
                        mitLive = false
                        s.start(m)
                    }.foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 32).padding(.top, 18)
        .frame(minHeight: 150, alignment: .top)
    }

    var body: some View {
        ZStack {
            vollbild
            if schirmGross || quer, mitLive, let schirm = live.schirm {
                GespraechsSchirmGross(schirm: schirm, ruhig: stil.wenigBewegung, zurueck: quer ? nil : { schirmGross = false },
                                      schliessen: { live.schirmZu() }, geraet: LiveGeraet.von(schirm.id))
                    .id(schirm.nr)
            }
        }
        .background(GeometryReader { platz in
            Color.clear
                .onAppear { gedreht(platz.size) }
                .onChange(of: platz.size) { neu in gedreht(neu) }
        })
        .onChange(of: live.schirm == nil) { zu in if zu { schirmGross = false; LiveGeraet.gespraechVorbei() } }
        .onAppear {
            Weckwort.shared.pause()
            Vorleser.shared.stopp()
            mitLive = true
            live.start()
        }
        .onDisappear { live.ende(); s.ende(); LiveGeraet.gespraechVorbei(); Weckwort.shared.weiter() }
    }

    /// Quer zeigt gleich „Groß“, zurückgedreht steht wieder das Gespräch da. Ein iPad hat auch quer Platz für beides.
    private func gedreht(_ g: CGSize) {
        quer = g.width > g.height && g.height < 500
        if quer { schirmGross = false }
    }

    /// Nach einem Live-Gespräch steht die Mitschrift als Chat „Live-Gespräch …“ da: den zeigen
    private func beenden() {
        let id = mitLive ? live.chatID : nil
        live.ende(); s.ende()
        if let id = id { m.hinein(id, titel: "Live-Gespräch") }
        schliessen()
    }

    private func knopf(_ sym: String, hinter: Color, name: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: sym).font(.system(size: 24, weight: .semibold)).foregroundColor(.white).frame(width: 64, height: 64).background(Circle().fill(hinter))
                .symbolWechsel(sym, ruhig: ruhe || !m.neuesAussehen)
        }
        .accessibilityLabel(name)
        .nachgeben(m.neuesAussehen, ruhig: stil.wenigBewegung)
    }
}
