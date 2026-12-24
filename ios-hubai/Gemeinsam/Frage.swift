import Foundation

// Eine Rückfrage von Hubai direkt in der Mitteilung oder im Widget beantworten (Bauauftrag 8fcd898e4e).
// Reine Logik ohne iOS, damit sie ohne Gerät getestet wird (Tests/FrageTests.swift). Gegenstück auf hubai:
// frageFuerPush (offene-fragen.mjs), widgetFrage und frageAntworten (server.mjs).
//
// Regeln:
// - Knöpfe gibt es nur, wenn hubai die Frage dafür freigegeben hat und alles Nötige dabeisteht. Sonst öffnet sich das Gespräch.
// - hubai prüft jede Antwort noch einmal: Frage noch offen, gleiche Fassung, Auswahl und Wortlaut passen.
// - Dieselbe Antwort hat immer dieselbe Kennung. Nochmal senden zählt deshalb nie doppelt.
// - „Beantwortet“ gilt erst, wenn hubai es bestätigt hat.

struct Frage: Hashable, Sendable {
    let k: String            // Kennung der Frage
    let v: String            // Fassung
    let text: String
    let optionen: [String]
    let frei: Bool           // eigene Antwort erlaubt
    let dazu: String         // alles, was neben der Frage steht (Zusammenhang, Folgen)

    /// Nur vollständige, eindeutige Fragen. Fehlt etwas, bleibt es beim Hinweis ohne Knöpfe.
    init?(k: String?, v: String?, text: String?, optionen: [String]?, frei: Bool?, dazu: String?) {
        guard let k, let v, let text, Frage.kennungGueltig(k), v.count == 12, v.allSatisfy(Frage.hex),
              !Frage.leer(text), text.count <= 400 else { return nil }
        let o = optionen ?? [], frei = frei ?? false
        guard o.count <= 4, Set(o).count == o.count, !o.contains(where: { Frage.leer($0) || $0.count > 80 }),
              frei || !o.isEmpty, (dazu ?? "").count <= 800 else { return nil }
        self.k = k; self.v = v; self.text = text; self.optionen = o; self.frei = frei
        self.dazu = (dazu ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Aus der Mitteilung: userInfo["frage"] = {k, v, text, optionen, frei, dazu?}
    init?(mitteilung: [AnyHashable: Any]) {
        guard let f = mitteilung["frage"] as? [String: Any], let o = f["optionen"] as? [Any] else { return nil }
        let texte = o.compactMap { $0 as? String }
        guard texte.count == o.count, f["dazu"] == nil || f["dazu"] is String else { return nil }
        self.init(k: f["k"] as? String, v: f["v"] as? String, text: f["text"] as? String,
                  optionen: texte, frei: f["frei"] as? Bool, dazu: f["dazu"] as? String)
    }

    var kategorie: String { Frage.kategorieAnfang + k + "-" + v }
    static let kategorieAnfang = "frage-"

    // Höchstens vier Knöpfe zeigt das iPhone sicher. Passt die eigene Antwort nicht mehr dazu, führt Antippen ins Gespräch.
    static let knoepfe = 4
    var eigeneAntwort: Bool { frei && optionen.count < Frage.knoepfe }

    /// Welche Antwort ein Knopf der Mitteilung meint. Unbekanntes ist nie eine Antwort.
    func wahl(knopf: String, text: String?) -> FrageWahl? {
        if knopf == Frage.textKnopf {
            guard eigeneAntwort, let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return .text(t)
        }
        return optionen.indices.first { Frage.knopf($0) == knopf }.map { .option($0) }
    }
    static func knopf(_ i: Int) -> String { "frage-wahl-\(i)" }
    static let textKnopf = "frage-text"

    private static func leer(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private static func hex(_ c: Character) -> Bool { "0123456789abcdef".contains(c) }
    static func kennungGueltig(_ k: String) -> Bool {
        k.count == 18 && ["c-", "k-", "m-", "t-"].contains(String(k.prefix(2))) && k.dropFirst(2).allSatisfy(hex)
    }
}

enum FrageWahl: Hashable, Sendable {
    case option(Int)
    case text(String)
}

struct FrageAntwort: Hashable, Sendable {
    let k: String
    let v: String
    let wahl: FrageWahl
    let titel: String        // Wortlaut der gewählten Antwort

    init?(_ f: Frage, _ wahl: FrageWahl) {
        switch wahl {
        case .option(let i):
            guard f.optionen.indices.contains(i) else { return nil }
            titel = f.optionen[i]
        case .text(let t):
            guard f.frei, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            titel = t
        }
        k = f.k; v = f.v; self.wahl = wahl
    }

    /// Aus einem Widget-Knopf: Der Wortlaut reist mit, damit nie eine andere Antwort an derselben Stelle gemeint ist.
    init?(k: String, v: String, auswahl: Int, titel: String) {
        guard Frage.kennungGueltig(k), auswahl >= 0, !titel.isEmpty else { return nil }
        self.k = k; self.v = v; wahl = .option(auswahl); self.titel = titel
    }

    /// Gleiche Antwort auf dieselbe Fassung = gleiche Kennung (Server: ^[A-Za-z0-9_-]{16,64}$). hubai merkt sie sich je Gerät,
    /// darum gehört ein fester Gerätename dazu.
    func kennung(_ geraet: String) -> String {
        let ende = "-" + geraet.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8)
        switch wahl {
        case .option(let i): return k + "-" + v + "-w\(i)" + ende
        case .text(let t):
            // FNV-1a, 64 Bit. Bei gleichem Wert für verschiedene Texte lehnt hubai ab (Prüfsumme über den Inhalt).
            var h: UInt64 = 0xcbf29ce484222325
            for b in t.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            let s = String(h, radix: 16)
            return k + "-" + v + "-t" + String(repeating: "0", count: 16 - s.count) + s + ende
        }
    }

    func daten(weg: String, geraet: String = FrageAntwort.diesesGeraet) -> [String: Any] {
        var a: [String: Any] = ["kennung": k, "version": v]
        switch wahl {
        case .option(let i): a["auswahl"] = i; a["titel"] = titel
        case .text(let t): a["freitext"] = t
        }
        return ["kennung": kennung(geraet), "weg": weg, "antworten": [a]]
    }

    static var diesesGeraet: String {
        let fach = "hubai.frage.geraet"
        if let g = UserDefaults.standard.string(forKey: fach), g.count == 8 { return g }
        let g = String(UUID().uuidString.lowercased().prefix(8))
        UserDefaults.standard.set(g, forKey: fach)
        return g
    }
}

/// Was nach dem Senden gilt.
enum FrageErgebnis: String, Sendable {
    case unterwegs       // wird gerade gesendet
    case gesendet        // von hubai bestätigt
    case unklar          // keine klare Antwort: dieselbe Antwort darf noch einmal gesendet werden
    case erledigt        // schon beantwortet oder nicht mehr offen
    case geaendert       // neue Fassung, bitte neu ansehen
    case gespraech       // geht nur im Gespräch
    case zugang          // hubai kennt dieses Gerät gerade nicht oder ist gesperrt
    case nichtGesendet   // gar nicht erst losgeschickt oder abgelehnt

    init(status: Int, antwort: [String: Any]) {
        let art = antwort["art"] as? String ?? ""
        switch status {
        case 200...299:
            self = antwort["fehler"] == nil && (antwort["ok"] as? Bool == true || antwort["wiederholt"] as? Bool == true) ? .gesendet : .unklar
        case 401, 403: self = .zugang
        case 404: self = .gespraech
        case 409:
            switch art {
            case "in_arbeit", "unklar", "wiederholbar": self = .unklar
            case "nicht_offen": self = .erledigt
            case "veraltet", "auswahl": self = .geaendert
            case "abgelehnt": self = .nichtGesendet
            default: self = .gespraech
            }
        case 408, 429, 500...599: self = .unklar
        default: self = .nichtGesendet
        }
    }

    /// Kurz und ohne Inhalt der Frage, darf auch auf dem Sperrbildschirm stehen.
    var titel: String {
        switch self {
        case .unterwegs: return "Wird gesendet …"
        case .gesendet: return "Antwort gesendet"
        case .unklar: return "Antwort nicht bestätigt"
        case .erledigt: return "Schon beantwortet"
        case .geaendert: return "Die Frage hat sich geändert"
        case .gespraech: return "Bitte im Gespräch antworten"
        case .zugang, .nichtGesendet: return "Antwort nicht gesendet"
        }
    }
    var hinweis: String {
        switch self {
        case .unterwegs, .gesendet: return ""
        case .unklar: return "Hubai hat sie noch nicht bestätigt. Antworte noch einmal, es zählt nur einmal."
        case .erledigt: return "Diese Frage ist nicht mehr offen. Deine Antwort zählt nicht noch einmal."
        case .geaendert: return "Tipp hier und sieh sie dir neu an."
        case .gespraech: return "Diese Frage beantwortest du in Hubai. Tipp hier."
        case .zugang, .nichtGesendet: return "Tipp hier und antworte in Hubai."
        }
    }
}
