// Daten für alle Widgets: ein Abruf POST /z/widget (homeserver/hausmeister/server.mjs widgetDaten), Schalten über /z/widget-tun.
// Wie die App nur im Tailnet erreichbar; ohne Verbindung zeigen die Widgets den letzten Stand.
import Foundation
import SwiftUI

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
struct WProjekt: Codable, Hashable {
    var id: String
    var name: String
    var farbe: String?
}
struct WProjekte: Codable {
    var warten: Int?
    var frage: String?
    var laufen: Int?
    var liste: [WProjekt]?
}
struct WMitteilung: Codable, Hashable {
    var titel: String
    var text: String?
}
struct WMitteilungen: Codable {
    var ungelesen: Int?
    var letzte: [WMitteilung]?
}
struct WFrist: Codable, Hashable {
    var id: String?
    var name: String
    var kuendigen_bis: String?
}

struct WDaten: Codable {
    var heute: String?
    var termine: [WTermin]?
    var aufgaben: WAufgaben?
    var einkauf: [WEinkauf]?
    var zuhause: [WGeraet]?
    var konto: WKonto?
    var projekte: WProjekte?
    var mitteilungen: WMitteilungen?
    var fristen: [WFrist]?
    /// nicht vom Server: true = letzter gespeicherter Stand (hubai gerade nicht erreichbar)
    var alt: Bool?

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
            projekte: WProjekte(warten: 1, frage: "Kalender statt Finanzen unten?", laufen: 2, liste: [WProjekt(id: "p1", name: "Hubai")]),
            mitteilungen: WMitteilungen(ungelesen: 2, letzte: [WMitteilung(titel: "Sauger fertig", text: "Wohnung gesaugt"), WMitteilung(titel: "Paket kommt", text: "heute 14–16 Uhr")]),
            fristen: [WFrist(id: "v1", name: "Handyvertrag", kuendigen_bis: "2026-12-15")],
            alt: nil)
    }
}

enum Hubai {
    static var basis: URL { Verbindung.zentrale }
    private static let speicher = "hubai.widget.daten"

    private static func anfrage(_ teil: String, _ body: [String: Any]) -> URLRequest {
        var r = URLRequest(url: basis.appendingPathComponent(teil), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return r
    }

    static func gespeichert() -> WDaten? {
        guard let d = UserDefaults.standard.data(forKey: speicher), var w = try? JSONDecoder().decode(WDaten.self, from: d) else { return nil }
        w.alt = true
        return w
    }

    static func laden() async -> WDaten {
        do {
            let (data, antwort) = try await URLSession.shared.data(for: anfrage("widget", [:]))
            guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let w = try JSONDecoder().decode(WDaten.self, from: data)
            UserDefaults.standard.set(data, forKey: speicher)
            return w
        } catch {
            return gespeichert() ?? WDaten(alt: true)
        }
    }

    static func tun(_ body: [String: Any]) async throws {
        let (_, antwort) = try await URLSession.shared.data(for: anfrage("widget-tun", body))
        guard (antwort as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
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
    static func tagName(_ d: Date) -> String {
        let k = Calendar.current
        if k.isDateInToday(d) { return "Heute" }
        if k.isDateInTomorrow(d) { return "Morgen" }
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
    static let karte = Color.white.opacity(0.08)
    static let leise = Color.white.opacity(0.6)
}
