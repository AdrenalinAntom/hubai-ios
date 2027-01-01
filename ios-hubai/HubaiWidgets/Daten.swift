// Daten für alle Widgets: ein Abruf POST /z/widget (homeserver/hausmeister/server.mjs widgetDaten), Schalten über /z/widget-tun.
// Die Widgets sind ein eigenes Gerät „iPhone · Widgets“: einmal über Tailscale gekoppelt, danach geht es überall
// (Antonius 24.12.2026). Ohne bestätigten Zugang bleiben Inhalte verborgen.
import Foundation
import SwiftUI
import WidgetKit

struct WTermin: Codable, Hashable {
    var titel: String
    var start: String
    var ende: String?
    var ganztag: Bool?
    var farbe: String?
    var ort: String?
    var kalender: String?
    var aufgabe: Bool?

    var beginn: Date { Zeit.datum(start) ?? .distantPast }
    var schluss: Date {
        if let e = ende, let d = Zeit.datum(e) { return d }
        return beginn.addingTimeInterval(ganztag == true ? 86400 : 3600)
    }
    var istGanztag: Bool { ganztag == true }
    var uhrzeit: String { istGanztag ? "ganztägig" : Zeit.uhr.string(from: beginn) }
    var spanne: String { istGanztag ? "ganztägig" : Zeit.uhr.string(from: beginn) + "–" + Zeit.uhr.string(from: schluss) }
    var tint: Color { Color(hex: farbe ?? "#4C8DFF") }
    func amTag(_ tag: Date) -> Bool {
        let k = Calendar.current
        let a = k.startOfDay(for: tag), b = k.date(byAdding: .day, value: 1, to: a) ?? a
        return beginn < b && schluss > a
    }
}
struct WAufgabe: Codable, Hashable {
    var id: String
    var titel: String
    var kategorie: String?
    var faellig: String?
    var uhr: String?
}
struct WAufgaben: Codable {
    var heute: [WAufgabe]?
    var offen: Int?
    var ueberfaellig: Int?
    var naechste: [WAufgabe]?
    var heute_anzahl: Int?
}
struct WEinkauf: Codable, Hashable {
    var id: String
    var titel: String
    var menge: String?
}
struct WGeraet: Codable, Hashable {
    var geraet: String
    var art: String
    var name: String
    var zustand: String
    var temperatur: Double?
    var soll: Double?
    var akku: Double?
    var helligkeit: Double?

    var an: Bool { ["on", "playing", "cleaning", "heat", "auto", "cool", "heat_cool", "open"].contains(zustand) }
    var symbol: String {
        switch art {
        case "light": return an ? "lightbulb.fill" : "lightbulb"
        case "climate": return "thermometer.medium"
        case "vacuum": return "circle.dashed.inset.filled"
        case "fan": return "fan.fill"
        case "scene": return "sparkles"
        case "script": return "play.circle.fill"
        case "media_player": return an ? "speaker.wave.2.fill" : "speaker.fill"
        case "cover": return "blinds.horizontal.closed"
        default: return an ? "power.circle.fill" : "power.circle"
        }
    }
    var zustandText: String {
        switch art {
        case "climate":
            if let t = temperatur { return Zeit.grad(t) + (an ? "" : " · aus") }
            return an ? "an" : "aus"
        case "vacuum": return zustand == "cleaning" ? "saugt" : (zustand == "docked" ? "in der Station" : zustand == "returning" ? "fährt heim" : "bereit")
        case "scene", "script": return "starten"
        case "light":
            if an, let h = helligkeit { return "\(Int(h)) %" }
            return an ? "an" : "aus"
        default: return an ? "an" : "aus"
        }
    }
}
struct WKonto: Codable {
    var stand: Double?
    var monat_raus: Double?
    var monat_rein: Double?
}
struct WProjekte: Codable {
    var warten: Int?
    var frage: String?
    var laufen: Int?
    var liste: [ProjektInfo]?
    var frageProjekt: ProjektInfo?
    // /widget bündelt Bereiche vor dem Kürzen. Nur filtern, die Gesamtzahl steht in laufen.
    var aktiv: [ProjektInfo] { (liste ?? []).filter { ($0.arbeiten ?? 0) > 0 } }
    // Eine Frage nie nur anhand der Reihenfolge einem Projekt zuordnen.
    var anzeige: ProjektInfo? {
        if frage?.isEmpty == false || (warten ?? 0) > 0 { return frageProjekt }
        return aktiv.first
    }
}
struct WMitteilung: Codable, Hashable {
    var titel: String
    var text: String?
}
struct WMitteilungen: Codable {
    var ungelesen: Int?
    var letzte: [WMitteilung]?
}
/// Offene Rückfrage (server.mjs widgetFrage). optionen stehen nur da, wenn hubai sie für das Widget freigegeben hat.
struct WFrage: Codable, Hashable {
    var k: String
    var v: String
    var frage: String
    var von: String?
    var optionen: [String]?
    var frei: Bool?
    var direkt: Bool?
    var dazu: String?
    var link: String?

    /// Nur damit gibt es Knöpfe im Widget.
    var antwortbar: Frage? {
        guard direkt == true, optionen?.isEmpty == false else { return nil }
        return Frage(k: k, v: v, text: frage, optionen: optionen, frei: frei, dazu: dazu)
    }
    var ziel: URL {
        let l = (link ?? "").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return URL(string: l.isEmpty ? "hubai://fragen" : "hubai://link/" + l) ?? URL(string: "hubai://fragen")!
    }
}
struct WFragen: Codable {
    var anzahl: Int?
    var liste: [WFrage]?
}
struct WFrist: Codable, Hashable {
    var id: String?
    var name: String
    var kuendigen_bis: String?
}

struct WDaten: Codable {
    var neues_aussehen: Bool?
    var gesperrt: Bool?
    var heute: String?
    var termine: [WTermin]?
    var aufgaben: WAufgaben?
    var einkauf: [WEinkauf]?
    // Die Listen sind gekürzt. Diese Zahlen zählen alles, sobald hubai sie mitschickt.
    var einkauf_anzahl: Int?
    var heute_anzahl: Int?
    var zahlEinkauf: Int { max(einkauf_anzahl ?? 0, einkauf?.count ?? 0) }
    var zahlHeute: Int { max(heute_anzahl ?? aufgaben?.heute_anzahl ?? 0, aufgaben?.heute?.count ?? 0) }
    var zuhause: [WGeraet]?
    var konto: WKonto?
    var projekte: WProjekte?
    var mitteilungen: WMitteilungen?
    var fristen: [WFrist]?
    var fragen: WFragen?
    /// nicht vom Server: true = letzter gespeicherter Stand (hubai gerade nicht erreichbar)
    var alt: Bool?
    var zeit: Double?
    var stand: Date? { zeit.map { Date(timeIntervalSince1970: $0 / 1000) } }

    func kommende(ab jetzt: Date, aufgaben: Bool = true) -> [WTermin] {
        (termine ?? []).filter { $0.schluss > jetzt && (aufgaben || $0.aufgabe != true) }.sorted { $0.beginn < $1.beginn }
    }
    func geraet(_ id: String?) -> WGeraet? {
        guard let id else { return nil }
        return (zuhause ?? []).first { $0.geraet == id }
    }

    static var beispiel: WDaten {
        let k = Calendar.current, h = k.startOfDay(for: Date())
        func t(_ tag: Int, _ std: Int, _ min: Int) -> String { Zeit.iso.string(from: k.date(byAdding: .minute, value: tag * 1440 + std * 60 + min, to: h) ?? h) }
        return WDaten(
            heute: Zeit.tag.string(from: Date()),
            termine: [
                WTermin(titel: "Werkstatt", start: t(0, 9, 0), ende: t(0, 10, 0), ganztag: false, farbe: "#4C8DFF", ort: "", kalender: "Google", aufgabe: false),
                WTermin(titel: "Zahnarzt", start: t(0, 17, 15), ende: t(0, 18, 0), ganztag: false, farbe: "#4C8DFF", ort: "", kalender: "Google", aufgabe: false),
                WTermin(titel: "Training", start: t(0, 21, 30), ende: t(0, 23, 0), ganztag: false, farbe: "#FF2968", ort: "", kalender: "Privat", aufgabe: false),
                WTermin(titel: "Meisterschule", start: t(1, 8, 0), ende: t(1, 15, 30), ganztag: false, farbe: "#4C8DFF", ort: "", kalender: "Google", aufgabe: false),
            ],
            aufgaben: WAufgaben(heute: [WAufgabe(id: "1", titel: "Reifen wechseln"), WAufgabe(id: "2", titel: "Steuer abschicken")], offen: 6, ueberfaellig: 1,
                                naechste: [WAufgabe(id: "1", titel: "Reifen wechseln"), WAufgabe(id: "2", titel: "Steuer abschicken"), WAufgabe(id: "3", titel: "Mama anrufen")]),
            einkauf: [WEinkauf(id: "e1", titel: "Milch", menge: "2"), WEinkauf(id: "e2", titel: "Brot"), WEinkauf(id: "e3", titel: "Kaffee")],
            zuhause: [
                WGeraet(geraet: "climate.wohnzimmer", art: "climate", name: "Heizung", zustand: "heat", temperatur: 21.5, soll: 22),
                WGeraet(geraet: "light.kueche", art: "light", name: "Küche", zustand: "on", helligkeit: 80),
                WGeraet(geraet: "light.flur", art: "light", name: "Flur", zustand: "off"),
                WGeraet(geraet: "vacuum.sauger", art: "vacuum", name: "Sauger", zustand: "docked", akku: 100),
            ],
            konto: WKonto(stand: 2480.12, monat_raus: 912.4, monat_rein: 2300),
            projekte: WProjekte(warten: 1, frage: "Kalender statt Finanzen unten?", laufen: 2, liste: [ProjektInfo(id: "p1", name: "Hubai", icon: "chat")]),
            mitteilungen: WMitteilungen(ungelesen: 2, letzte: [WMitteilung(titel: "Sauger fertig", text: "Wohnung gesaugt"), WMitteilung(titel: "Paket kommt", text: "heute 14–16 Uhr")]),
            fristen: [WFrist(id: "v1", name: "Handyvertrag", kuendigen_bis: "2026-12-15")],
            fragen: WFragen(anzahl: 2, liste: [WFrage(k: "c-0000000000000000", v: "000000000000", frage: "Soll ich die Packliste nach Tagen sortieren?", von: "Urlaub", optionen: ["Ja", "Nein"], frei: false, direkt: true)]),
            alt: nil)
    }
}

@MainActor
enum Hubai {
    // Nach einer Sperre dürfen frühere Abrufe weder Daten noch Aktionen freigeben.
    private static let abruf = GemeinsamerAbruf<WDaten>()
    static var basis: URL { Verbindung.zentrale }
    private static let speicher = "hubai.widget.daten"

    private static func anfrage(_ teil: String, _ body: [String: Any], zeit: TimeInterval = 15) -> URLRequest {
        var r = URLRequest(url: basis.appendingPathComponent(teil), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: zeit)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        if let s = Verbindung.schluessel, !Verbindung.ueberTailscale { r.setValue("hubai_geraet=\(s)", forHTTPHeaderField: "Cookie") }
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return r
    }

    /// Nur lesen. Ein Ausfall unterwegs oder ein abgemeldetes Gerät ist ein Netzfehler, keine Sperre.
    private static func holen(_ teil: String, zeit: TimeInterval = 15) async throws -> (daten: Data, ok: Bool) {
        let (daten, antwort) = try await URLSession.shared.data(for: anfrage(teil, [:], zeit: zeit))
        let code = (antwort as? HTTPURLResponse)?.statusCode ?? 0
        if code >= 500 { throw URLError(.badServerResponse) }
        if code == 401, await entkoppelt() { throw URLError(.userAuthenticationRequired) }
        return (daten, code == 200)
    }

    /// Höchstens einmal am Tag: Meldet Antonius die Widgets ab oder lässt sich der Schlüssel nicht speichern, steht nicht
    /// bei jedem Abruf ein neues Gerät in der Liste. Über Tailscale laden sie bis dahin weiter.
    private static func koppeln() async {
        guard Verbindung.ohneSchluessel else { return }
        // Verwirft eine Aktion den laufenden Abruf, wartet der nächste auf dasselbe Koppeln
        if let koppelLauf { return await koppelLauf.value }
        if let d = UserDefaults.standard.object(forKey: koppelFach) as? Date, (0..<86400).contains(Date().timeIntervalSince(d)) { return }
        let lauf = Task {
            // Bleibt nur die Antwort aus, in einer Stunde noch einmal
            let da = await Verbindung.automatischKoppeln(name: "iPhone · Widgets") { UserDefaults.standard.set(Date().addingTimeInterval(-82800), forKey: koppelFach) }
            if da { UserDefaults.standard.set(Date(), forKey: koppelFach) }
        }
        koppelLauf = lauf
        await lauf.value
        koppelLauf = nil
    }
    private static let koppelFach = "hubai.widget.gekoppelt"
    private static var koppelLauf: Task<Void, Never>?

    /// Wie in App und Teilen: Erst die zweite klare Antwort zählt. Danach geht es wie beim ersten Mal über Tailscale los.
    private static func entkoppelt() async -> Bool {
        guard await Verbindung.abgemeldet() else { return false }
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        guard await Verbindung.abgemeldet(nachfrage: true) else { return false }
        Verbindung.schluessel = nil
        UserDefaults.standard.set(Date(), forKey: koppelFach)
        return true
    }

    private static let zeit = speicher + ".zeit"
    private static let offline = speicher + ".offline"

    private static func verwerfen() {
        abruf.sperren()
        cacheEntfernen()
    }

    private static func cacheEntfernen() {
        UserDefaults.standard.set(true, forKey: offline)
        UserDefaults.standard.removeObject(forKey: speicher)
        UserDefaults.standard.removeObject(forKey: zeit)
    }

    private static func zugelassen() async throws -> Bool {
        // Hängt die öffentliche Adresse nur, bleibt so noch Zeit für den Weg über Tailscale
        let (daten, ok) = try await holen("einstellungen", zeit: Verbindung.schluessel != nil && !Verbindung.ueberTailscale ? 6 : 15)
        guard ok else { return false }
        return try JSONDecoder().decode(WidgetSchutz.Einstellungen.self, from: daten).erlaubt
    }

    /// Vor einer Aktion: Geht der eine Weg gerade nicht, einmal auf dem anderen fragen. Die Aktion selbst geht nie zweimal hinaus.
    /// Antwort ist der Weg (true = Tailscale), nil heißt gesperrt. Ein Abruf nebenher stellt den gemeinsamen Schalter um.
    private static func freigabe() async throws -> Bool? {
        var weg = Verbindung.ueberTailscale
        do { return try await zugelassen() ? weg : nil } catch {
            guard Verbindung.schluessel != nil || (error as? URLError)?.code == .userAuthenticationRequired else { throw error }
            weg.toggle()
            Verbindung.ueberTailscale = weg
            return try await zugelassen() ? weg : nil
        }
    }

    // Gleichzeitige Widgets teilen genau eine Anfrage und damit dasselbe Ergebnis.
    static func laden() async -> WDaten {
        // Ein Tipp entwertet den Abruf, der gerade läuft. Dann gleich noch einmal, sonst stünde statt der Liste kurz das Schloss da.
        // Ob die App-Sperre an ist, prüft jeder Abruf neu.
        for _ in 0..<3 {
            if let wert = await abruf.laden({ stand in await abrufen(stand) }) { return wert }
        }
        return WDaten(gesperrt: true)
    }

    private static func abrufen(_ stand: UUID) async -> WDaten {
        let beginn = Date()
        Verbindung.ueberTailscale = false
        await koppeln()
        do {
            return try await einAbruf(stand)
        } catch {
            guard stand == abruf.stand else { return WDaten(gesperrt: true) }
            // Geht die öffentliche Adresse gerade nicht, einmal wie früher über Tailscale. iOS lässt Widgets nur kurz laufen.
            let oeffentlich = Verbindung.schluessel != nil || (error as? URLError)?.code == .userAuthenticationRequired
            if oeffentlich, Date().timeIntervalSince(beginn) < 10 {
                Verbindung.ueberTailscale = true
                if let w = try? await einAbruf(stand) { return w }
                guard stand == abruf.stand else { return WDaten(gesperrt: true) }
            }
            cacheEntfernen()
            return WDaten(alt: true)
        }
    }

    private static func einAbruf(_ stand: UUID) async throws -> WDaten {
        guard try await zugelassen(), stand == abruf.stand else {
            if stand == abruf.stand { verwerfen() }
            return WDaten(gesperrt: true)
        }
        // Bleibt nur dieser zweite Abruf hängen, reicht die Zeit so ebenfalls noch für den Weg über Tailscale
        let (data, ok) = try await holen("widget", zeit: Verbindung.schluessel != nil && !Verbindung.ueberTailscale ? 9 : 15)
        guard stand == abruf.stand else { return WDaten(gesperrt: true) }
        guard ok, let w = try? JSONDecoder().decode(WDaten.self, from: data),
              w.heute?.isEmpty == false, w.gesperrt != true, w.alt != true,
              let datum = w.stand, WidgetSchutz.gueltig(datum) else {
            verwerfen()
            return WDaten(gesperrt: true)
        }
        // Auch während des Datenabrufs kann die App-Sperre eingeschaltet werden.
        guard try await zugelassen(), stand == abruf.stand, WidgetSchutz.gueltig(datum) else {
            if stand == abruf.stand { verwerfen() }
            return WDaten(gesperrt: true)
        }
        UserDefaults.standard.set(false, forKey: offline)
        UserDefaults.standard.removeObject(forKey: speicher)
        UserDefaults.standard.set(datum, forKey: zeit)
        return w
    }

    // Er hakt gern mehrere Sachen hintereinander ab. Jede wartet, bis die vorige ganz durch ist, statt verloren zu gehen.
    private static var reihe: Task<Void, Error>?
    private static var wartend: Set<String> = []

    static func tun(_ body: [String: Any]) async throws {
        // Derselbe Tipp noch einmal, bevor das Widget neu gezeichnet ist, zählt nicht. Nur bei der Heizung ist jeder eine Stufe,
        // und bei Schaltern gilt immer der letzte.
        let was = body["art"] as? String == "heizung" || body["an"] != nil ? UUID().uuidString : body.keys.sorted().map { "\($0)=\(body[$0] ?? "")" }.joined(separator: "&")
        guard wartend.insert(was).inserted else { return }
        defer { wartend.remove(was) }
        let davor = reihe
        let lauf = Task {
            _ = await davor?.result
            try await einzeln(body)
        }
        reihe = lauf
        try await lauf.value
    }

    private static func einzeln(_ body: [String: Any]) async throws {
        do {
            try await aktion {
                let (daten, antwort) = try await URLSession.shared.data(for: anfrage("widget-tun", body))
                guard (antwort as? HTTPURLResponse)?.statusCode == 200,
                      let ergebnis = try JSONSerialization.jsonObject(with: daten) as? [String: Any],
                      !ergebnis.isEmpty, ergebnis["gesperrt"] as? Bool != true,
                      ergebnis["ok"] as? Bool != false, ergebnis["fehler"] == nil else {
                    throw URLError(.badServerResponse)
                }
            }
        } catch {
            // Wartet noch ein Tipp, braucht er frische Daten, sonst ginge er mit verloren
            if wartend.count > 1 { _ = await laden() }
            throw error
        }
        _ = await laden()
    }

    /// Rückfrage beantworten. Bestätigt ist sie erst, wenn hubai es sagt. Ohne klare Antwort steht genau das im Widget.
    static func antworten(_ a: FrageAntwort) async {
        // Ein zweiter Tipp ändert nichts, solange die erste Antwort unterwegs ist oder genau diese Fassung schon abgeschlossen ist.
        // iOS zeichnet die Knöpfe erst nach dem Ende der Aktion neu, darum kommen solche Tipps noch an.
        if let m = FragenMeldung.lesen(Date()), (m.stand == .unterwegs && m.frisch(Date())) || (m.danach == nil && m.k == a.k && m.v == a.v) { return }
        // Vor dem Senden merken: Bis die Antwort feststeht, hat das Widget keine Knöpfe.
        FragenMeldung.merken(.unterwegs, a)
        // Auch die Antwort stellt sich an. Was er danach abhakt, wartet so auf sie.
        let davor = reihe
        let lauf = Task<Void, Error> {
            if let davor, case .failure = await davor.result { _ = await laden() }
            await beantworten(a)
        }
        reihe = lauf
        _ = await lauf.result
    }

    private static func beantworten(_ a: FrageAntwort) async {
        var ergebnis = FrageErgebnis.nichtGesendet
        try? await aktion {
            ergebnis = .unklar
            let (daten, antwort) = try await URLSession.shared.data(for: anfrage("frage-antworten", a.daten(weg: "widget")))
            guard let h = antwort as? HTTPURLResponse else { return }
            ergebnis = FrageErgebnis(status: h.statusCode, antwort: (try? JSONSerialization.jsonObject(with: daten)) as? [String: Any] ?? [:])
        }
        FragenMeldung.merken(ergebnis, a)
        WidgetCenter.shared.reloadAllTimelines()
        _ = await laden()
        // iOS zeichnet das Widget erst nach dem Ende dieser Aktion neu. Die Rückmeldung zählt darum ab jetzt.
        FragenMeldung.merken(ergebnis, a)
    }

    // Gemeinsamer Schutz für alles, was ein Widget auslöst.
    private static func aktion(_ ausfuehren: @escaping @MainActor () async throws -> Void) async throws {
        defer { WidgetCenter.shared.reloadAllTimelines() }
        guard !UserDefaults.standard.bool(forKey: offline),
              let datum = UserDefaults.standard.object(forKey: zeit) as? Date,
              WidgetSchutz.gueltig(datum) else {
            throw URLError(.resourceUnavailable)
        }
        try await abruf.aktion({
            let vorher = abruf.stand
            guard let weg = try await freigabe(), vorher == abruf.stand, WidgetSchutz.gueltig(datum) else {
                throw URLError(.resourceUnavailable)
            }
            Verbindung.ueberTailscale = weg
            try await ausfuehren()
        }, verwerfen: cacheEntfernen)
    }
}

/// Was aus der letzten Antwort im Widget wurde. Ohne Wortlaut, nur im Speicher der Widgets.
struct FragenMeldung: Codable {
    let ergebnis: String
    let k: String            // zu welcher Frage
    let v: String            // und welcher Fassung
    let zeit: Date

    private static let fach = "hubai.widget.frage"
    private static let sichtbar: TimeInterval = 3600     // länger als ein regulärer Abruf (15 Minuten)

    static func merken(_ e: FrageErgebnis, _ a: FrageAntwort) {
        UserDefaults.standard.set(try? JSONEncoder().encode(FragenMeldung(ergebnis: e.rawValue, k: a.k, v: a.v, zeit: Date())), forKey: fach)
    }
    static func lesen(_ jetzt: Date) -> FragenMeldung? {
        guard let d = UserDefaults.standard.data(forKey: fach), let m = try? JSONDecoder().decode(FragenMeldung.self, from: d),
              (0..<sichtbar).contains(jetzt.timeIntervalSince(m.zeit)) else { return nil }
        return m
    }
    var stand: FrageErgebnis { FrageErgebnis(rawValue: ergebnis) ?? .unklar }
    /// Gerade erst passiert: Das Widget zeigt zuerst nur die Rückmeldung.
    func frisch(_ jetzt: Date) -> Bool { jetzt < zeit.addingTimeInterval(20) }
    /// So lange stehen keine Knöpfe da, gerechnet ab dem Moment, in dem die Rückmeldung erscheint. Ein zweiter Tipp trifft
    /// so nie die nächste Frage, auch wenn der Abruf dazwischen lange dauert.
    func ruheBis(_ gezeigt: Date) -> Date { max(gezeigt.addingTimeInterval(4), stand == .unterwegs ? zeit.addingTimeInterval(20) : gezeigt) }
    /// Danach bleibt nur stehen, was noch offen ist: Eine abgebrochene Sendung gilt als nicht bestätigt.
    var danach: FrageErgebnis? {
        switch stand {
        case .gesendet, .erledigt, .geaendert: return nil
        case .unterwegs: return .unklar
        default: return stand
        }
    }
}

enum Zeit {
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    static let isoKurz = ISO8601DateFormatter()
    static let tag: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current; f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static let uhr: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "HH:mm"; return f }()
    static let wochentag: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEEE"; return f }()
    static let wtKurz: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "EEE d. MMM"; return f }()
    static let monat: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "LLLL"; return f }()
    static let euro: NumberFormatter = {
        let f = NumberFormatter(); f.locale = Locale(identifier: "de_DE"); f.numberStyle = .currency; f.currencyCode = "EUR"; f.maximumFractionDigits = 0; return f
    }()

    static func datum(_ s: String) -> Date? {
        if s.count == 10 { return tag.date(from: s) }
        return iso.date(from: s) ?? isoKurz.date(from: s)
    }
    static func grad(_ t: Double) -> String { String(format: "%.1f°", t).replacingOccurrences(of: ".", with: ",") }
    static func betrag(_ d: Double?) -> String { euro.string(from: NSNumber(value: d ?? 0)) ?? "–" }
    /// Vom Zeitpunkt des Eintrags aus: iOS zeichnet Widgets im Voraus, kurz vor Mitternacht wäre „jetzt“ noch der alte Tag.
    static func tagName(_ d: Date, ab jetzt: Date) -> String {
        let k = Calendar.current
        if k.isDate(d, inSameDayAs: jetzt) { return "Heute" }
        if let morgen = k.date(byAdding: .day, value: 1, to: jetzt), k.isDate(d, inSameDayAs: morgen) { return "Morgen" }
        return wtKurz.string(from: d)
    }
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if s.count > 6 { s = String(s.prefix(6)) }
        let v = UInt64(s, radix: 16) ?? 0x4C8DFF
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
    static let hubai = Color(hex: "#4C8DFF")
    static let hubaiViolett = Color(hex: "#8B5CF6")
    static let karte = Color.primary.opacity(0.08)
    static let leise = Color.secondary
}
