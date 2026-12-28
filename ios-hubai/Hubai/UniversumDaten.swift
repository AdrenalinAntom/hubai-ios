import Foundation
import SwiftUI

// Nur der öffentlich anzeigbare Ausschnitt des Katalogs. Unbekannte Felder,
// gekoppelte Endgeräte, Argumente, Konten und Protokolle nicht übernehmen.
enum UniversumDaten {
    typealias Punkt = Universum.Punkt
    enum Fehler: Error { case gesperrt, ungueltig }
    struct Netz: Decodable {
        let version: Int
        let anbieter: [Anbieter]
        let apps: [String]
        let bausteine: [Baustein]
        let werkzeuge: [Werkzeug]
        struct Anbieter: Decodable, Equatable {
            let id: String
            let kontingent: Limit?
        }
        struct Baustein: Decodable { let art: String; let name: String }
        struct Werkzeug: Decodable { let name: String; let text: String }
        struct Limit: Decodable, Equatable {
            let gesperrt: Bool
            let gesperrtBis: Int64?
            let fenster: [Fenster]
            struct Fenster: Decodable, Equatable { let art: String; let anteil: Double?; let zurueck: Int64? }
            // Ein Fenster kann vor der Anbietersperre auslaufen. Ohne eigenes
            // Ende gilt die Meldung nur bis zur nächsten Antwort bzw. deren Frist.
            var sperrende: Int64? { gesperrtBis }
            func termine(nach jetzt: Date) -> [Date] {
                var zeiten = Set(fenster.compactMap(\.zurueck))
                if gesperrt, let sperrende { zeiten.insert(sperrende) }
                return zeiten.sorted().map { Date(timeIntervalSince1970: Double($0) / 1000) }.filter { $0 > jetzt }
            }
            func beschreibung(am jetzt: Date) -> String? {
                let gilt = sperrende.map { Date(timeIntervalSince1970: Double($0) / 1000) > jetzt } ?? true
                var zeilen = gesperrt && gilt ? ["Kontingent gesperrt"] : []
                for f in fenster {
                    let titel = ["five_hour":"5 Stunden", "seven_day":"Woche", "seven_day_opus":"Opus · Woche",
                                 "seven_day_sonnet":"Sonnet · Woche"][f.art] ?? "Kontingent"
                    var werte: [String] = []
                    if let wert = f.anteil, (0...1).contains(wert) {
                        werte.append("\(Int((wert * 100).rounded())) % genutzt")
                    }
                    if let zeit = f.zurueck {
                        let datum = Date(timeIntervalSince1970: Double(zeit) / 1000)
                        guard datum > jetzt else { continue }
                        werte.append("Erneuerung " + datum.formatted(date: .abbreviated, time: .shortened))
                    }
                    if !werte.isEmpty { zeilen.append(titel + " · " + werte.joined(separator: " · ")) }
                }
                return zeilen.isEmpty ? nil : zeilen.joined(separator: "\n")
            }
        }
    }

    private static func lesen<T: Decodable>(_ typ: T.Type, _ json: [String: Any]) throws -> T {
        try JSONDecoder().decode(typ, from: JSONSerialization.data(withJSONObject: json))
    }

    private static func titel(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name.count <= 100
            && name.rangeOfCharacter(from: .controlCharacters) == nil
            && !name.contains("/") && !name.contains("\\")
    }

    static var leer: Punkt {
        Punkt(id: "hubai", name: "Hubai", typ: .mitte, farbe: .blue, zweck: "Verbindet deine KIs und Werkzeuge")
    }

    static func katalog(_ json: [String: Any]) throws -> Punkt {
        let netz = try lesen(Netz.self, json)
        guard netz.version == 1 else { throw Fehler.ungueltig }
        var wurzel = leer
        var gesehen = Set<String>()
        for ki in netz.anbieter {
            guard let name = ["chatgpt": "ChatGPT", "claude": "Claude", "gemini": "Gemini"][ki.id],
                  gesehen.insert(ki.id).inserted else { continue }
            wurzel.kinder.append(Punkt(id: "ki:" + ki.id, name: name, typ: .ki,
                farbe: ki.id == "chatgpt" ? .mint : ki.id == "claude" ? .orange : .blue,
                zweck: "KI-Anbieter", einstellungen: true))
        }
        var apps = Punkt(id: "apps", name: "Apps", typ: .apps, farbe: .indigo, zweck: "Installierte Apps")
        var skills = Punkt(id: "skills", name: "Skills", typ: .skills, farbe: .purple, zweck: "Gelernte Fähigkeiten")
        var tools = Punkt(id: "tools", name: "Werkzeuge", typ: .werkzeuge, farbe: .cyan, zweck: "Werkzeuge im MCP-Katalog")
        for (i, name) in netz.apps.enumerated() where titel(name) {
            apps.kinder.append(Punkt(id: "app:\(i)", name: name, typ: .app, farbe: .indigo, zweck: "Installierte App"))
        }
        for (i, skill) in netz.bausteine.enumerated() where skill.art == "skill" && titel(skill.name) {
            skills.kinder.append(Punkt(id: "skill:\(i)", name: skill.name, typ: .skill, farbe: .purple, zweck: "Fähigkeit"))
        }
        for w in netz.werkzeuge {
            let id = "tool:" + w.name
            guard w.name.range(of: #"^[a-zA-Z0-9_-]{1,80}$"#, options: .regularExpression) != nil,
                  titel(w.text), gesehen.insert(id).inserted else { continue }
            let haus = w.name == "smarthome"
            tools.kinder.append(Punkt(id: id, name: haus ? "Smart Home" : w.text, typ: haus ? .haus : .werkzeug,
                                     farbe: haus ? .mint : .cyan, zweck: haus ? w.text : "MCP-Werkzeug"))
        }
        wurzel.kinder += [apps, skills, tools].filter { !$0.kinder.isEmpty }
        return wurzel
    }

    static func stand(_ json: [String: Any]) throws -> Universum.Stand {
        if json["aktiv"] is NSNull { throw Fehler.gesperrt }
        let neu = try lesen(Universum.Stand.self, json)
        guard neu.version == 1, neu.jetzt > 0 else { throw Fehler.ungueltig }
        let aktiv = neu.aktiv.compactMap { ruf -> Universum.Aufruf? in
            guard ruf.anzahl > 0 else { return nil }
            return .init(ki: "ki:" + ruf.ki, werkzeug: "tool:" + ruf.werkzeug, art: ruf.art, anzahl: ruf.anzahl)
        }
        return .init(version: neu.version, jetzt: neu.jetzt, aktiv: aktiv, anbieter: neu.anbieter)
    }
}
