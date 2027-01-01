// Hubai-Chat wie die Claude-App (Antonius 03.12.: „ich will da keinen Link haben … gedrückt halten … Link kopieren …
// immer geordnet, ganz übersichtlich … wirklich ganz schön“). Entwürfe C1–C5 und H5 in /mnt/project-files/chat-entwurf/.
// Hier: Antwort in Blöcke zerlegen (Markdown + Karten [[art:wert]]) und nativ zeichnen, Bilder mit Menü und Vollbild, Vorlesen.
import UIKit
import SwiftUI
import AVFoundation
import LinkPresentation
import Photos

// MARK: - Stil (Farben des gewählten Hubai-Stils, kommen von der Seite)

struct ChatStil {
    var akzent: Color
    let sendefarbe: Color
    let wenigBewegung: Bool
    var bg: Color
    var fl: Color
    var fl2: Color
    var rand: Color
    var text: Color
    var leise: Color
    var hell: Bool
    let neu: Bool
    let eckig: Bool
    let faktor: CGFloat?
    // Farben nach Antonius' Vorbild (25.12.): neutral, eigene Nachrichten rotbraun, ein heller Hauptknopf
    let blase: Color
    let feld: Color
    let feldrand: Color
    let haupt: Color
    let aufHaupt: Color
    /// Schrift auf der Sendefarbe
    let aufSende: Color
    private let marken: [Marken.Art: MarkenFarbe]
    struct MarkenFarbe { let flaeche: Color; let schrift: Color }
    func marke(_ art: Marken.Art) -> MarkenFarbe { marken[art] ?? MarkenFarbe(flaeche: leise, schrift: bg) }

    static func aus(_ d: [String: Any], akzent: UIColor, hintergrund: UIColor, hell: Bool) -> ChatStil {
        func f(_ k: String, _ alt: UIColor) -> Color { Color(uiColor: UIColor(hubaiHex: d[k] as? String) ?? alt) }
        // JSON-Zahlen wie 1 lassen sich ebenfalls zu Bool überbrücken.
        let neu = (d["neu"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } ?? false
        let groesse = neu ? d["chat_groesse"] as? String : nil
        // Das gerade gewählte Aussehen schickt die Seite mit („grund“). Fehlt etwas, gelten die festen Werte der App.
        let grund = d["grund"] as? [String: Any] ?? [:]
        func g(_ k: Grund) -> Color { Color(uiColor: UIColor(hubaiHex: grund[k.rawValue] as? String) ?? k.ui(hell: hell)) }
        return ChatStil(
            akzent: neu && d["chat_blau"] as? Bool == true ? Color(uiColor: UIColor(hubaiHex: hell ? "#1F5AD0" : "#8DBAFF") ?? akzent) : Color(uiColor: akzent),
            sendefarbe: neu ? g(.haupt) : Color(uiColor: akzent),
            wenigBewegung: neu && d["chat_ruhig"] as? Bool == true,
            bg: Color(uiColor: hintergrund),
            fl: f("fl", Grund.karte.ui(hell: hell)),
            fl2: f("fl2", Grund.taste.ui(hell: hell)),
            rand: f("rand", Grund.rand.ui(hell: hell)),
            text: f("text", Grund.text.ui(hell: hell)),
            leise: f("leise", Grund.leise.ui(hell: hell)),
            hell: hell,
            neu: neu,
            eckig: neu && d["chat_stil"] as? String == "eckig",
            faktor: groesse == "klein" ? 0.9 : groesse == "gross" ? 1.17 : nil,
            blase: g(.eigen), feld: g(.feld), feldrand: g(.feldrand), haupt: g(.haupt), aufHaupt: g(.aufHaupt),
            aufSende: neu ? g(.aufHaupt) : .white,
            marken: [.frage: MarkenFarbe(flaeche: g(.frage), schrift: g(.aufFrage)), .neu: MarkenFarbe(flaeche: g(.neu), schrift: g(.aufNeu)),
                     .fehler: MarkenFarbe(flaeche: g(.fehler), schrift: g(.aufFehler))])
    }

    /// Alle Blasen und Karten im Chat haben rundum dieselben Ecken.
    var form: RoundedRectangle { RoundedRectangle(cornerRadius: eckig ? 8 : 24, style: .continuous) }
}

// MARK: - Was der Chat-Bildschirm für die Karten tun kann

struct ChatAktionen {
    var oeffnen: (URL) -> Void = { _ in }                 // Datei groß ansehen (DateiFenster)
    var teilen: (URL, String?) -> Void = { _, _ in }      // Datei laden und Teilen-Menü
    var gehe: ([String: Any]) -> Void = { _ in }          // Seite der App öffnen (Dateien, Vorgänge …)
    var web: (URL) -> Void = { _ in }                     // Webseite in der App öffnen
    var chat: (String) -> Void = { _ in }                 // anderer Chat, Thread oder Projekt, auf den die Antwort verweist
    /// Antwort auf eine Frage-Karte. false: nichts angelegt, die Karte bleibt offen.
    /// Das zweite Stück läuft, wenn hubai die Antwort später ausdrücklich ablehnt. true: auf einem anderen Gerät schon beantwortet.
    /// Es sagt, ob der Text ins Eingabefeld soll, weil er sonst verloren wäre.
    /// Das mittlere Stück nennt die Nachricht, in der die Karte steht.
    var senden: (String, String?, @escaping (Bool) -> Bool) -> Bool = { _, _, _ in false }
    var fragen: (String) -> Void = { _ in }               // Datei an die nächste Nachricht hängen
    var vollbild: ([String], Int) -> Void = { _, _ in }   // Bilder im Vollbild
    var melden: (String) -> Void = { _ in }               // kurzer Hinweis oben („Gesichert“)
}

// MARK: - Blöcke

enum ChatBlock: Identifiable {
    case absatz(String)
    case ueberschrift(Int, String)
    case liste([(String, Int)], Bool)          // (Text, Ebene), nummeriert?
    case tabelle([String], [[String]])
    case code(String, String)
    case zitat(String)
    case linie
    case link(URL, String?)
    case bilder([String])
    case datei(String)
    case karte(String, String)                  // ordner, vorgang, passwort, angebot, kauf, app, balken, quellen
    case frage(String, String, Int)             // art (frage|zahlung), wert, Nummer

    var id: String {
        switch self {
        case .absatz(let t): return "a" + String(t.hashValue)
        case .ueberschrift(let n, let t): return "u\(n)" + t
        case .liste(let l, _): return "l" + l.map(\.0).joined(separator: "|")
        case .tabelle(let k, let r): return "t" + k.joined() + "\(r.count)"
        case .code(let s, let t): return "c" + s + String(t.hashValue)
        case .zitat(let t): return "z" + t
        case .linie: return "-" + UUID().uuidString
        case .link(let u, _): return "w" + u.absoluteString
        case .bilder(let l): return "b" + l.joined(separator: "|")
        case .datei(let p): return "d" + p
        case .karte(let a, let w): return "k" + a + w
        case .frage(let a, let w, let n): return "f\(n)" + a + w
        }
    }
}

enum ChatParser {
    static let karten = try! NSRegularExpression(pattern: "\\[\\[([a-z]+):([^\\]\\n]*)\\]\\]", options: [])
    static let vonHubai: Set<String> = ["svg", "svgz", "avif", "bmp", "tif", "tiff", "ico", "psd", "tga"]
    static let bildEndung: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "svg", "svgz", "avif", "bmp", "tif", "tiff", "ico", "psd", "tga"]
    static let videoEndung: Set<String> = ["mp4", "mov", "m4v"]

    static func istBild(_ p: String) -> Bool { bildEndung.contains((p as NSString).pathExtension.lowercased()) }
    static func nurVonHubai(_ p: String) -> Bool { vonHubai.contains((p as NSString).pathExtension.lowercased()) }
    static func istVideo(_ p: String) -> Bool { videoEndung.contains((p as NSString).pathExtension.lowercased()) }

    // Markdown-Code vor der Suche nach Karten und lokalen Medien abtrennen.
    // Einfache Pfade in Backticks bleiben die bisherigen Werkzeug-Vorschauen.
    private static let inlineCode = try! NSRegularExpression(pattern: #"(?<!`)(`+)([^`\r\n]+)\1(?!`)"#)
    static func codeTeile(_ t: String) -> [(code: Bool, text: String)] {
        guard t.contains("`") || t.contains("~~~") else { return [(false, t)] }
        let ns = t as NSString
        let alle = NSRange(location: 0, length: ns.length)
        var teile: [(code: Bool, text: String)] = []
        var pos = 0
        func einfuegen(_ r: NSRange) {
            if pos < r.location { teile.append((false, ns.substring(with: NSRange(location: pos, length: r.location - pos)))) }
            teile.append((true, ns.substring(with: r)))
            pos = NSMaxRange(r)
        }
        let mitKarten = t.contains("[[")
        func spannen(bis ende: Int) {
            guard mitKarten, pos < ende else { return }
            let bereich = NSRange(location: pos, length: ende - pos)
            for m in inlineCode.matches(in: t, range: bereich) where ns.substring(with: m.range(at: 2)).contains("[[") {
                einfuegen(m.range)
            }
        }
        for m in ChatText.technikZaun.matches(in: t, range: alle) {
            spannen(bis: m.range.location)
            einfuegen(m.range)
        }
        spannen(bis: ns.length)
        if pos < ns.length { teile.append((false, ns.substring(from: pos))) }
        return teile
    }

    private static func beispiel(_ t: String) -> ChatBlock {
        let zeilen = t.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard zeilen.count > 1 else { return .absatz(t) }
        let kopf = zeilen[0].trimmingCharacters(in: .whitespaces)
        guard let zeichen = kopf.first else { return .absatz(t) }
        let zaun = kopf.prefix { $0 == zeichen }
        let sprache = String(kopf.dropFirst(zaun.count)).trimmingCharacters(in: .whitespaces)
        let ende = (zeilen.last ?? "").trimmingCharacters(in: .whitespaces)
        let geschlossen = ende.count >= zaun.count && ende.allSatisfy { $0 == zeichen }
        return .code(sprache, zeilen.dropFirst().dropLast(geschlossen ? 1 : 0).joined(separator: "\n"))
    }

    /// Vorschläge ([[vorschlaege:A|B]]) stehen über der Eingabe, nicht in der Antwort
    static func vorschlaege(_ roh: String) -> [String] {
        let t = codeTeile(roh).map { $0.code ? "\n" : $0.text }.joined()
        let ns = t as NSString
        for m in karten.matches(in: t, range: NSRange(location: 0, length: ns.length)) where ns.substring(with: m.range(at: 1)) == "vorschlaege" {
            return ns.substring(with: m.range(at: 2)).split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(4).map { $0 }
        }
        return []
    }

    /// Bei reinen JSON-Objekten und Listen sind auch Markdown-Zeichen Nutzdaten.
    /// Nur prüfen und das Original kopieren. Karten, Links und Medien wie bisher behandeln.
    static func kopiertext(_ t: String) -> String {
        guard let start = t.first(where: { !$0.isWhitespace }), start == "{" || start == "[",
              !t.contains("]("), !t.contains("://"),
              karten.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) == nil,
              (try? JSONSerialization.jsonObject(with: Data(t.utf8))) != nil,
              ChatText.antwortMedien(t, neu: true).1.isEmpty else { return klartext(t) }
        return t
    }

    /// Reiner Text zum Vorlesen und Teilen (ohne Karten und Markdown-Zeichen)
    static func klartext(_ t: String) -> String {
        let teile = codeTeile(t)
        let aus = teile.map { $0.code ? $0.text : prosaKlartext($0.text) }.joined()
        return teile.contains(where: { $0.code }) || t.contains("`") ? aus : aus.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Code zuerst erkennen: ein Ausdruck wie liste[i](x) ist im Code kein Link.
    private static let klartextSpanne = try! NSRegularExpression(pattern: inlineCode.pattern + #"|\[([^\]]+)\]\([^)]+\)"#)

    private static func prosaKlartext(_ t: String) -> String {
        let ns = t as NSString
        var s = karten.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        s = s.replacingOccurrences(of: "(?m)^#{1,6}\\s*", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?m)^\\s*\\|?\\s*:?-{2,}.*$", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?m)^>\\s?", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)
        // Nur den Text außerhalb von Inline-Code von Markdown befreien.
        // Pipes, Einrückung und Operatoren im Befehl müssen erhalten bleiben.
        guard s.contains("`") || s.contains("](") else { return ohneAuszeichnung(s) }
        let quelle = s as NSString
        var aus = ""
        var pos = 0
        for m in klartextSpanne.matches(in: s, range: NSRange(location: 0, length: quelle.length)) {
            aus += ohneAuszeichnung(quelle.substring(with: NSRange(location: pos, length: m.range.location - pos)))
            if m.range(at: 2).location != NSNotFound {
                aus += quelle.substring(with: m.range(at: 2))
            } else {
                aus += ohneAuszeichnung(quelle.substring(with: m.range(at: 3)))
            }
            pos = NSMaxRange(m.range)
        }
        aus += ohneAuszeichnung(quelle.substring(from: pos))
        return aus
    }

    private static func ohneAuszeichnung(_ text: String) -> String {
        var s = text
        for z in ["**", "__", "`"] { s = s.replacingOccurrences(of: z, with: "") }
        s = s.replacingOccurrences(of: "|", with: " ")
        return s
    }

    static func bloecke(_ roh: String, live: Bool = false) -> [ChatBlock] {
        var aus: [ChatBlock] = []
        var gezeigt = Set<Data>()
        var frageNr = 0
        for teil in codeTeile(roh) {
            if teil.code {
                aus.append(beispiel(teil.text))
            } else {
                aus += kartenBloecke(einmal(teil.text, &gezeigt), live: live, frageNr: &frageNr)
            }
        }
        return aus
    }

    /// Dieselbe Datei steht nur einmal als Karte da. Nennt Hubai sie im Satz noch einmal, reicht der Name.
    private static func einmal(_ t: String, _ gezeigt: inout Set<Data>) -> String {
        let ns = t as NSString
        var doppelt: [(NSRange, String)] = []
        for m in karten.matches(in: t, range: NSRange(location: 0, length: ns.length)) where ["datei", "bild"].contains(ns.substring(with: m.range(at: 1))) {
            let p = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
            if !istBild(p), !gezeigt.insert(Data(p.utf8)).inserted { doppelt.append((m.range, "**" + DateiHelfer.name(p) + "**")) }
        }
        return doppelt.reversed().reduce(ns) { $0.replacingCharacters(in: $1.0, with: $1.1) as NSString } as String
    }

    private static func kartenBloecke(_ roh: String, live: Bool, frageNr: inout Int) -> [ChatBlock] {
        var t = roh
        // Während Hubai schreibt: halbe Karte am Ende noch nicht zeigen
        if live, let r = t.range(of: "\\[\\[[^\\]]*$", options: .regularExpression) { t.removeSubrange(r) }
        let ns = t as NSString
        var aus: [ChatBlock] = []
        var pos = 0
        func bilderDazu(_ p: String) {
            if case .bilder(let l)? = aus.last { aus[aus.count - 1] = .bilder(l + [p]) } else { aus.append(.bilder([p])) }
        }
        for m in karten.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            let vorher = ns.substring(with: NSRange(location: pos, length: m.range.location - pos))
            let tb = text(vorher)
            // Zwischen zwei Bildern nur Leerraum: zusammen als Galerie
            if !tb.isEmpty { aus += tb }
            pos = m.range.location + m.range.length
            let art = ns.substring(with: m.range(at: 1))
            let wert = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
            switch art {
            case "datei", "bild": if istBild(wert) { bilderDazu(wert) } else { aus.append(.datei(wert)) }
            case "frage", "zahlung": aus.append(.frage(art, wert, frageNr)); frageNr += 1
            case "vorschlaege": break
            default: aus.append(.karte(art, wert))
            }
        }
        aus += text(ns.substring(from: pos))
        return aus
    }

    // Markdown-Text (ohne Karten) → Blöcke
    static func text(_ s: String) -> [ChatBlock] {
        var aus: [ChatBlock] = []
        let zeilen = s.components(separatedBy: "\n")
        var absatz: [String] = []
        var liste: [(String, Int)] = []
        var nummeriert = false
        var zitat: [String] = []
        func schliessen() {
            let a = absatz.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !a.isEmpty { aus.append(.absatz(a)) }
            absatz = []
            if !liste.isEmpty { aus.append(.liste(liste, nummeriert)); liste = [] }
            if !zitat.isEmpty { aus.append(.zitat(zitat.joined(separator: "\n"))); zitat = [] }
        }
        var i = 0
        while i < zeilen.count {
            let z = zeilen[i]
            let k = z.trimmingCharacters(in: .whitespaces)
            // Codeblock
            if k.hasPrefix("```") {
                schliessen()
                let sprache = String(k.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                i += 1
                while i < zeilen.count, !zeilen[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") { code.append(zeilen[i]); i += 1 }
                aus.append(.code(sprache, code.joined(separator: "\n")))
                i += 1
                continue
            }
            // Tabelle
            if k.hasPrefix("|"), k.hasSuffix("|"), i + 1 < zeilen.count, zeilen[i + 1].range(of: "^\\s*\\|?\\s*:?-{2,}", options: .regularExpression) != nil {
                schliessen()
                let zellen: (String) -> [String] = { r in
                    var x = r.trimmingCharacters(in: .whitespaces)
                    if x.hasPrefix("|") { x.removeFirst() }
                    if x.hasSuffix("|") { x.removeLast() }
                    return x.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                }
                let kopf = zellen(z)
                var rumpf: [[String]] = []
                i += 2
                while i < zeilen.count {
                    let r = zeilen[i].trimmingCharacters(in: .whitespaces)
                    guard r.hasPrefix("|") else { break }
                    rumpf.append(zellen(r)); i += 1
                }
                aus.append(.tabelle(kopf, rumpf))
                continue
            }
            if k.isEmpty { schliessen(); i += 1; continue }
            if let m = k.range(of: "^#{1,4}\\s+", options: .regularExpression) {
                schliessen()
                aus.append(.ueberschrift(k[m].filter { $0 == "#" }.count, String(k[m.upperBound...])))
                i += 1; continue
            }
            if k.range(of: "^(-{3,}|\\*{3,}|_{3,})$", options: .regularExpression) != nil { schliessen(); aus.append(.linie); i += 1; continue }
            if k.hasPrefix(">") {
                if !absatz.isEmpty || !liste.isEmpty { let z2 = zitat; zitat = []; schliessen(); zitat = z2 }
                zitat.append(String(k.dropFirst()).trimmingCharacters(in: .whitespaces)); i += 1; continue
            }
            let einzug = z.prefix { $0 == " " }.count / 2
            if let m = k.range(of: "^[-*•]\\s+", options: .regularExpression) {
                if !absatz.isEmpty || !zitat.isEmpty || (nummeriert && !liste.isEmpty) { schliessen() }
                nummeriert = false
                liste.append((String(k[m.upperBound...]), min(einzug, 2))); i += 1; continue
            }
            if let m = k.range(of: "^\\d{1,3}[.)]\\s+", options: .regularExpression) {
                if !absatz.isEmpty || !zitat.isEmpty || (!nummeriert && !liste.isEmpty) { schliessen() }
                nummeriert = true
                liste.append((String(k[k.startIndex..<m.upperBound]).trimmingCharacters(in: .whitespaces) + " " + String(k[m.upperBound...]), min(einzug, 2))); i += 1; continue
            }
            // Link allein in einer Zeile → Vorschaukarte
            if let l = alleinLink(k) { schliessen(); aus.append(.link(l.0, l.1)); i += 1; continue }
            if !liste.isEmpty && einzug > 0, let letzt = liste.last { liste[liste.count - 1] = (letzt.0 + " " + k, letzt.1); i += 1; continue }
            if !liste.isEmpty || !zitat.isEmpty { schliessen() }
            absatz.append(z)
            i += 1
        }
        schliessen()
        return aus
    }

    static func alleinLink(_ k: String) -> (URL, String?)? {
        if k.range(of: "^https?://\\S+$", options: .regularExpression) != nil, let u = URL(string: k) { return (u, nil) }
        if let r = k.range(of: "^\\[([^\\]]+)\\]\\((https?://[^)\\s]+)\\)$", options: .regularExpression) {
            let inner = String(k[r]).dropFirst()
            guard let zu = inner.firstIndex(of: "]") else { return nil }
            let titel = String(inner[inner.startIndex..<zu])
            let url = String(inner[inner.index(zu, offsetBy: 2)...].dropLast())
            if let u = URL(string: url) { return (u, titel) }
        }
        return nil
    }

    static let nackteURL = try! NSRegularExpression(pattern: "(?<![\\(<\\[\"])(https?://[^\\s)\\]>]+)", options: [])
    /// Fließtext: Markdown fett/kursiv/Code/Links; nackte Adressen werden zum kurzen Namen (Antonius: „ich will da keinen Link haben“)
    static func inline(_ t: String) -> AttributedString {
        let ns = t as NSString
        var s = t
        var ersatz: [(NSRange, String)] = []
        for m in nackteURL.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            var u = ns.substring(with: m.range(at: 1))
            while let l = u.last, ".,;:!?".contains(l) { u.removeLast() }
            let host = URL(string: u)?.host?.replacingOccurrences(of: "www.", with: "") ?? u
            ersatz.append((NSRange(location: m.range(at: 1).location, length: (u as NSString).length), "[\(host)](\(u))"))
        }
        for (r, x) in ersatz.reversed() { s = (s as NSString).replacingCharacters(in: r, with: x) }
        if let a = try? AttributedString(markdown: s, options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)) { return a }
        return AttributedString(s)
    }

    /// Zahl aus „39,99 €“, „1.250“ …
    static func zahl(_ s: String) -> Double? {
        let x = s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        guard let r = x.range(of: "-?\\d+(\\.\\d+)?", options: .regularExpression) else { return nil }
        return Double(x[r])
    }
}

// MARK: - Bilder laden (mit Zwischenspeicher)

final class BildLader {
    static let shared = BildLader()
    private let cache = NSCache<NSURL, UIImage>()
    private var laufend: [URL: [(UIImage?) -> Void]] = [:]
    private var fehlt = Set<URL>()     // hubai hat geantwortet, aber ohne Bild (gelöscht, kein Bild): Warten hilft nicht
    init() { cache.totalCostLimit = 120 * 1024 * 1024 }

    func sofort(_ u: URL) -> UIImage? { cache.object(forKey: u as NSURL) }

    func laden(_ u: URL, fertig: @escaping (UIImage?) -> Void) {
        if let b = cache.object(forKey: u as NSURL) { return fertig(b) }
        DispatchQueue.main.async {
            if self.laufend[u] != nil { self.laufend[u]!.append(fertig); return }
            self.laufend[u] = [fertig]
            var r = URLRequest(url: u, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 60)
            r.setValue("1", forHTTPHeaderField: "x-zentrale")
            URLSession.shared.dataTask(with: r) { d, antwort, netzfehler in
                var bild: UIImage? = nil
                let code = d == nil || netzfehler != nil ? 0 : (antwort as? HTTPURLResponse)?.statusCode ?? 0
                if netzfehler == nil, let d, let b = UIImage(data: d) {   // abgerissen: kein halbes Bild
                    // groß genug fürs Vollbild, aber nicht riesig im Speicher
                    bild = b.preparingThumbnail(of: BildLader.zielGroesse(b.size)) ?? b
                    self.cache.setObject(bild!, forKey: u as NSURL, cost: Int(bild!.size.width * bild!.size.height * 4))
                }
                DispatchQueue.main.async {
                    let l = self.laufend.removeValue(forKey: u) ?? []
                    if bild == nil, BildLader.endgueltig(code) { self.fehlt.insert(u) } else { self.fehlt.remove(u) }
                    for f in l { f(bild) }
                }
            }.resume()
        }
    }
    /// Diese Antwort ändert sich nicht durch Warten. Anmeldung, Zeitüberschreitung, zu viele Anfragen und Serverfehler dagegen schon.
    static func endgueltig(_ code: Int) -> Bool { (200..<500).contains(code) && ![401, 408, 429].contains(code) }

    /// Im schwachen Netz von selbst weiter versuchen, solange das Bild zu sehen ist. `hakt` kommt nach jedem Fehlschlag.
    @MainActor
    func geduldig(_ u: URL, hakt: (_ gibtAuf: Bool) -> Void) async -> UIImage? {
        let pausen: [Double] = [3, 8, 20, 45]
        for versuch in 0...pausen.count {
            if let b = await withCheckedContinuation({ k in laden(u) { k.resume(returning: $0) } }) { return b }
            guard !Task.isCancelled else { return nil }
            let gibtAuf = versuch == pausen.count || fehlt.contains(u)
            hakt(gibtAuf)
            guard !gibtAuf else { return nil }
            try? await Task.sleep(nanoseconds: UInt64(pausen[versuch] * 1_000_000_000))
            guard !Task.isCancelled else { return nil }
        }
        return nil
    }
    static func zielGroesse(_ s: CGSize) -> CGSize {
        let maxSeite: CGFloat = 2200
        let f = min(1, maxSeite / max(s.width, s.height, 1))
        return CGSize(width: s.width * f, height: s.height * f)
    }

    /// Rohdaten (zum Sichern in Fotos, Kopieren)
    static func daten(_ u: URL) async -> Data? {
        var r = URLRequest(url: u, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 60)
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        return try? await URLSession.shared.data(for: r).0
    }
}

struct HubaiBild: View {
    let pfad: String
    var fuellen = false
    var kompakteVorschau = false
    /// Im Chat: eigenes Seitenverhältnis, höchstens so groß, ohne Fläche drumherum (W-16).
    var hoechstens: CGSize? = nil

    var body: some View {
        // Auch bei gleicher Position im Raster gehört der Ladezustand nur zu diesem Pfad.
        ChatBildInhalt(pfad: pfad, fuellen: fuellen, kompakteVorschau: kompakteVorschau, hoechstens: hoechstens)
            .id(Data(pfad.utf8))
    }

    /// Ganzes Bild in `platz`, nie abgeschnitten und nie vergrößert.
    static func passend(_ bild: CGSize, in platz: CGSize) -> CGSize {
        guard bild.width > 0, bild.height > 0 else { return platz }
        let f = min(1, platz.width / bild.width, platz.height / bild.height)
        return CGSize(width: max(1, bild.width * f), height: max(1, bild.height * f))
    }
}

private struct ChatBildInhalt: View {
    let pfad: String
    let fuellen: Bool
    let kompakteVorschau: Bool
    let hoechstens: CGSize?
    @State private var bild: UIImage?
    @State private var fehler = false
    @State private var hakt = false

    var body: some View {
        let u = HubaiAPI.bildURL(pfad)
        let sichtbar = bild ?? BildLader.shared.sofort(u)
        Group {
            if let b = sichtbar {
                if fuellen {
                    Image(uiImage: b).resizable().scaledToFill()
                } else if let platz = hoechstens {
                    let g = HubaiBild.passend(b.size, in: platz)
                    Image(uiImage: b).resizable().frame(width: g.width, height: g.height)
                        .clipShape(RoundedRectangle(cornerRadius: min(12, min(g.width, g.height) / 4), style: .continuous))
                } else if kompakteVorschau {
                    Image(uiImage: b).resizable().aspectRatio(b.size, contentMode: .fit)
                        .frame(maxWidth: b.size.width, maxHeight: b.size.height)
                } else {
                    Image(uiImage: b).resizable().aspectRatio(b.size, contentMode: .fit)
                }
            } else if let platz = hoechstens {
                // Beim Laden gleich der größte Platz: Das Bild schiebt später nichts aus dem Blick.
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(uiColor: .tertiarySystemFill))
                    if fehler {
                        Image(systemName: "exclamationmark.triangle").font(.title2).foregroundColor(.secondary)
                    } else { ProgressView() }
                }
                .frame(width: platz.width, height: platz.height)
            } else {
                ZStack {
                    // Die kompakte Kachel hat schon ihre eigene Fläche.
                    Rectangle().fill(kompakteVorschau ? Color.clear : Color(uiColor: .tertiarySystemFill))
                    if fehler {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title2).foregroundColor(.secondary)
                    } else { ProgressView() }
                }
                .aspectRatio(fuellen ? nil : 16 / 9, contentMode: .fit)
            }
        }
        // Die Kachel ergänzt außen Position und Vollbildaktion, ohne den Wert zu ersetzen.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Bild")
        .accessibilityValue(Text(sichtbar != nil ? "" : (fehler ? "Bild konnte nicht geladen werden" : hakt ? "Schwache Verbindung, lädt noch" : "Wird geladen")))
        .task {
            guard bild == nil else { return }
            fehler = false; hakt = false
            if let b = await BildLader.shared.geduldig(u, hakt: { gibtAuf in fehler = gibtAuf; hakt = true }) { withAnimation(.easeOut(duration: 0.2)) { bild = b } }
        }
    }
}

// MARK: - Bewegung der Karten (nur neues Aussehen)

extension View {
    /// Tippbare Karten geben beim Drücken weich nach. Die alte Ansicht behält ihren bisherigen Knopf.
    @ViewBuilder fileprivate func weicherDruck(_ stil: ChatStil) -> some View {
        if stil.neu {
            buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.97))
        } else {
            buttonStyle(.plain)
        }
    }
}

/// Einmal weich einblenden, Platz und Lage bleiben gleich. `aktiv: false` steht sofort da, etwa bei Bildern aus dem Zwischenspeicher.
private struct Einblenden: ViewModifier {
    let aktiv: Bool
    let ruhig: Bool
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @State private var da = false

    func body(content: Content) -> some View {
        content
            .opacity(aktiv && !ruhig && !systemRuhe && !da ? 0 : 1)
            .onAppear { withAnimation(Bewegung.blende) { da = true } }
    }
}

/// Bilder geben wie DruckStil nach und behalten dabei ihr eigenes VoiceOver-Element.
/// Die Taste darüber ist unsichtbar. Ein Kontextmenü gehört außen darum.
private struct BildDruck: ViewModifier {
    let ruhig: Bool
    let tippen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @State private var gedrueckt = false
    private var still: Bool { ruhig || systemRuhe }

    func body(content: Content) -> some View {
        content
            .scaleEffect(gedrueckt && !still ? 0.95 : 1)
            .opacity(gedrueckt ? 0.75 : 1)
            .animation(still ? nil : .spring(response: 0.25, dampingFraction: 0.7), value: gedrueckt)
            .overlay {
                Button(action: tippen) { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(Melder(gedrueckt: $gedrueckt))
                    .accessibilityHidden(true)
            }
    }

    private struct Melder: ButtonStyle {
        @Binding var gedrueckt: Bool
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.onChange(of: configuration.isPressed) { gedrueckt = $0 }
        }
    }
}

// MARK: - Antwort zeichnen

/// Ein Tipp in den Antworttext. Das Textfeld nimmt Berührungen selbst an, die Blase darum bekäme sie nicht sicher mit.
private enum AntwortTipp: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var antwortTipp: (() -> Void)? { get { self[AntwortTipp.self] } set { self[AntwortTipp.self] = newValue } }
}

private enum AntwortUmbruch: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var antwortUmbruch: Bool {
        get { self[AntwortUmbruch.self] }
        set { self[AntwortUmbruch.self] = newValue }
    }
}

/// Einmal relativ zur Systemschrift skalieren. Ohne Sondergröße bleiben die nativen Textstile.
struct ChatSchrift: DynamicProperty {
    @ScaledMetric(relativeTo: .body) private var basis: CGFloat = 17

    init() {}

    func punkte(_ stil: ChatStil) -> CGFloat? {
        return stil.faktor.map { basis * $0 }
    }

    func text(_ stil: ChatStil) -> Font {
        return punkte(stil).map { Font.system(size: $0) } ?? .body
    }

    func titel(_ stil: ChatStil, gross: Bool) -> Font {
        guard let p = punkte(stil) else { return gross ? .title3.weight(.bold) : .headline }
        return gross ? .system(size: p * 1.18, weight: .bold) : .system(size: p, weight: .semibold)
    }
}

struct FrageZiel: Hashable {
    let nachricht: String
    let nr: Int
}

struct AntwortInhalt: View {
    var schrift = ChatSchrift()
    let text: String
    let stil: ChatStil
    let aktionen: ChatAktionen
    var antwort: String? = nil     // nächste eigene Nachricht (dann sind Fragen beantwortet)
    var live = false
    var fragenChat = ""
    var nachrichtID = ""
    var teil = ""
    var sprungZiele = false

    // Ein Entwurf kann noch weitere Fragen enthalten und hat keine stabile Nachricht.
    private var fragenGruppe: FragenGruppe? {
        guard !live, !fragenChat.isEmpty, fragenChat != "neu", !nachrichtID.isEmpty else { return nil }
        return FragenGruppe(chat: fragenChat, nachricht: nachrichtID, teil: teil)
    }

    var body: some View {
        let bl = ChatParser.bloecke(text, live: live)
        let fragen = bl.filter { if case .frage = $0 { return true } else { return false } }.count
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(bl.enumerated()), id: \.offset) { _, b in block(b, fragen: fragen) }
                .id(fragenGruppe)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.openURL, OpenURLAction { u in
            if u.scheme == "hubai" { oeffnen(u); return .handled }
            if u.scheme == "http" || u.scheme == "https" { aktionen.web(u); return .handled }
            return .systemAction
        })
    }

    private func oeffnen(_ u: URL) {
        if u.scheme == "hubai" { if let ort = ChatOrt(verweis: u.absoluteString) { aktionen.chat(ort.id) } } else { aktionen.web(u) }
    }

    @ViewBuilder private func block(_ b: ChatBlock, fragen: Int) -> some View {
        switch b {
        case .absatz(let t):
            if live {
                Text(ChatParser.inline(t)).font(schrift.text(stil)).foregroundColor(stil.text).tint(stil.akzent).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            } else { wahl(t, .body, zeilen: 3) }
        case .ueberschrift(let n, let t):
            if live {
                Text(ChatParser.inline(t)).font(schrift.titel(stil, gross: n <= 2)).foregroundColor(stil.text).padding(.top, 4)
            } else { wahl(t, n <= 2 ? .title3 : .headline, fett: n <= 2).padding(.top, 4) }
        case .liste(let l, let nr):
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(l.enumerated()), id: \.offset) { _, e in
                    HStack(alignment: live ? .firstTextBaseline : .top, spacing: 8) {
                        if nr, let r = e.0.range(of: "^\\S+", options: .regularExpression) {
                            Text(String(e.0[r])).font(schrift.text(stil).weight(.semibold).monospacedDigit()).foregroundColor(stil.leise).frame(minWidth: 18, alignment: .trailing)
                            let rest = String(e.0[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                            if live { Text(ChatParser.inline(rest)).font(schrift.text(stil)).foregroundColor(stil.text).tint(stil.akzent).fixedSize(horizontal: false, vertical: true) }
                            else { wahl(rest, .body) }
                        } else {
                            Circle().fill(e.1 == 0 ? stil.akzent : stil.leise).frame(width: 6, height: 6)
                                .offset(y: live ? -3 : 0).padding(.top, live ? 0 : 8)
                            if live { Text(ChatParser.inline(e.0)).font(schrift.text(stil)).foregroundColor(stil.text).tint(stil.akzent).fixedSize(horizontal: false, vertical: true) }
                            else { wahl(e.0, .body) }
                        }
                    }
                    .padding(.leading, CGFloat(e.1) * 18)
                }
            }
        case .tabelle(let k, let r): TabelleAnsicht(kopf: k, zeilen: r, stil: stil)
        case .code(let s, let t): CodeAnsicht(sprache: s, code: t, stil: stil, melden: aktionen.melden)
        case .zitat(let t):
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(stil.akzent.opacity(0.8)).frame(width: 3)
                if live { Text(ChatParser.inline(t)).font(schrift.text(stil)).foregroundColor(stil.text.opacity(0.88)).tint(stil.akzent).fixedSize(horizontal: false, vertical: true) }
                else { wahl(t, .body, farbe: stil.text.opacity(0.88)) }
            }
            .fixedSize(horizontal: false, vertical: true)
        case .linie: Rectangle().fill(stil.rand).frame(height: 1).padding(.vertical, 4)
        case .link(let u, let t): LinkKarte(url: u, titel: t, stil: stil, aktionen: aktionen, live: live)
        case .bilder(let l): BilderAnsicht(pfade: l, stil: stil, aktionen: aktionen)
        case .datei(let p): DateiKarte(pfad: p, stil: stil, aktionen: aktionen, nachricht: nachrichtID).id(Data(p.utf8))
        case .karte(let a, let w): KartenAnsicht(art: a, wert: w, stil: stil, aktionen: aktionen)
        case .frage(let a, let w, let n):
            let karte = FrageKarte(art: a, wert: w, nr: n, anzahl: fragen, antwort: antwort, stil: stil, aktionen: aktionen, gruppe: fragenGruppe)
            if sprungZiele && !live && a == "frage" && !nachrichtID.isEmpty {
                karte.id(FrageZiel(nachricht: nachrichtID, nr: n))
            } else { karte }
        }
    }

    /// Fertige Antworten: Text direkt gedrückt halten → Wörter markieren, Griffe ziehen, kopieren (wie in Claude)
    private func wahl(_ t: String, _ stilArt: UIFont.TextStyle, fett: Bool = false, zeilen: CGFloat = 0, farbe: Color? = nil) -> some View {
        let inhalt = ChatParser.inline(t)
        let chips = inhalt.runs.contains { $0.link?.scheme == "hubai" }
        return WahlText(text: inhalt, chips: chips, art: stilArt, punkte: schrift.punkte(stil), fett: fett, zeilenAbstand: zeilen, farbe: UIColor(farbe ?? stil.text), akzent: UIColor(stil.akzent),
                 ganz: { ChatParser.kopiertext(text) }, link: { oeffnen($0) }, kopiert: { aktionen.melden("Kopiert") })
            .id(chips)
    }
}

// MARK: - Markierbarer Text (Antonius 13.12.: „direkt beim Text gedrückt halten … einzeln auswählen … oder alles kopieren, genauso wie bei Claude“)

struct WahlText: UIViewRepresentable {
    let text: AttributedString
    /// Verweise auf Threads und Chats stehen als blaue Chips im Text (Antonius 25.12.).
    let chips: Bool
    let art: UIFont.TextStyle
    let punkte: CGFloat?
    var fett = false
    var zeilenAbstand: CGFloat = 0
    let farbe: UIColor
    let akzent: UIColor
    let ganz: () -> String
    let link: (URL) -> Void
    let kopiert: () -> Void

    func makeCoordinator() -> Helfer { Helfer() }

    func makeUIView(context: Context) -> UITextView {
        let t = chips ? context.coordinator.mitChips() : UITextView()
        t.isEditable = false
        t.isSelectable = true
        t.isScrollEnabled = false
        t.backgroundColor = .clear
        t.textContainerInset = .zero
        t.textContainer.lineFragmentPadding = 0
        t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        t.setContentHuggingPriority(.defaultHigh, for: .vertical)
        t.delegate = context.coordinator
        let tipp = UITapGestureRecognizer(target: context.coordinator, action: #selector(Helfer.getippt(_:)))
        tipp.cancelsTouchesInView = false
        tipp.delegate = context.coordinator
        t.addGestureRecognizer(tipp)
        return t
    }

    func updateUIView(_ t: UITextView, context: Context) {
        context.coordinator.tipp = context.environment.antwortTipp
        context.coordinator.ganz = ganz
        context.coordinator.link = link
        context.coordinator.kopiert = kopiert
        t.adjustsFontForContentSizeCategory = punkte == nil
        let neu = Self.bauen(text, art: art, punkte: punkte, fett: fett, zeilen: zeilenAbstand, farbe: farbe, chip: akzent)
        // Das Zeichen im Chip entsteht jedes Mal neu und gleicht deshalb nie dem alten.
        let stand = chips ? "\(text)\(farbe)\(akzent)\(punkte ?? 0)\(t.traitCollection.preferredContentSizeCategory.rawValue)" : ""
        if chips ? context.coordinator.stand != stand : t.attributedText != neu { t.attributedText = neu; context.coordinator.stand = stand }
        t.linkTextAttributes = [.foregroundColor: akzent]
        t.tintColor = akzent
    }

    func sizeThatFits(_ vorschlag: ProposedViewSize, uiView t: UITextView, context: Context) -> CGSize? {
        var b = vorschlag.width ?? 0
        if !b.isFinite || b <= 0 { b = t.window?.windowScene?.screen.bounds.width ?? 390; b -= 32 }
        let g = t.sizeThatFits(CGSize(width: b, height: .greatestFiniteMagnitude))
        return CGSize(width: b, height: ceil(g.height))
    }

    static func schrift(_ art: UIFont.TextStyle, punkte: CGFloat?, fett: Bool, kursiv: Bool = false, code: Bool = false) -> UIFont {
        let basis: UIFont
        if let punkte {
            let p = art == .title3 ? punkte * 1.18 : punkte
            if code { return .monospacedSystemFont(ofSize: p * 0.92, weight: fett ? .semibold : .regular) }
            basis = .systemFont(ofSize: p, weight: art == .headline ? .semibold : .regular)
        } else {
            basis = UIFont.preferredFont(forTextStyle: art)
            if code { return UIFontMetrics(forTextStyle: art).scaledFont(for: .monospacedSystemFont(ofSize: basis.pointSize * 0.92, weight: fett ? .semibold : .regular)) }
        }
        var z = basis.fontDescriptor.symbolicTraits
        if fett { z.insert(.traitBold) }
        if kursiv { z.insert(.traitItalic) }
        guard let d = basis.fontDescriptor.withSymbolicTraits(z) else { return basis }
        return UIFont(descriptor: d, size: 0)
    }

    static func bauen(_ a: AttributedString, art: UIFont.TextStyle, punkte: CGFloat?, fett: Bool, zeilen: CGFloat, farbe: UIColor, chip: UIColor) -> NSAttributedString {
        let absatz = NSMutableParagraphStyle()
        absatz.lineSpacing = zeilen
        let m = NSMutableAttributedString()
        for lauf in a.runs {
            let stueck = String(a[lauf.range].characters)
            let i = lauf.inlinePresentationIntent ?? []
            var attr: [NSAttributedString.Key: Any] = [
                .font: schrift(art, punkte: punkte, fett: fett || i.contains(.stronglyEmphasized), kursiv: i.contains(.emphasized), code: i.contains(.code)),
                .foregroundColor: farbe,
                .paragraphStyle: absatz,
            ]
            if i.contains(.strikethrough) { attr[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            if let u = lauf.link {
                attr[.link] = u
                if u.scheme == "hubai" {
                    attr[.backgroundColor] = chip.withAlphaComponent(0.13)
                    let zeichen = NSTextAttachment()
                    zeichen.accessibilityLabel = "Öffnen:"
                    let gross = UIImage.SymbolConfiguration(font: attr[.font] as? UIFont ?? .preferredFont(forTextStyle: art), scale: .small)
                    zeichen.image = UIImage(systemName: "bubble.left", withConfiguration: gross)?.withTintColor(chip, renderingMode: .alwaysOriginal)
                    let vorn = NSMutableAttributedString(attachment: zeichen)
                    vorn.append(NSAttributedString(string: "\u{00A0}"))
                    vorn.addAttributes(attr, range: NSRange(location: 0, length: vorn.length))
                    m.append(vorn)
                }
            }
            m.append(NSAttributedString(string: stueck, attributes: attr))
        }
        return m
    }

    final class Helfer: NSObject, UITextViewDelegate, UIGestureRecognizerDelegate {
        var tipp: (() -> Void)?
        var ganz: () -> String = { "" }
        var link: (URL) -> Void = { _ in }
        var kopiert: () -> Void = {}
        var stand = ""
        private var speicher: NSTextStorage?

        /// Nur dieser Weg kann die Fläche hinter einem Verweis rund zeichnen.
        func mitChips() -> UITextView {
            let text = NSTextStorage(), satz = ChipSatz(), platz = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
            platz.widthTracksTextView = true
            text.addLayoutManager(satz)
            satz.addTextContainer(platz)
            speicher = text
            return UITextView(frame: .zero, textContainer: platz)
        }

        func textView(_ t: UITextView, shouldInteractWith u: URL, in r: NSRange, interaction: UITextItemInteraction) -> Bool {
            if interaction == .invokeDefaultAction, ["http", "https", "hubai"].contains(u.scheme ?? "") { link(u); return false }
            return u.scheme != "hubai"
        }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith andere: UIGestureRecognizer) -> Bool { true }
        /// Ein Link öffnet sich nur, und wer gerade Text markiert, hebt damit die Markierung auf.
        @objc func getippt(_ g: UITapGestureRecognizer) {
            guard let tipp, let t = g.view as? UITextView, t.selectedRange.length == 0 else { return }
            if let stelle = t.closestPosition(to: g.location(in: t)) {
                let i = t.offset(from: t.beginningOfDocument, to: stelle), text: NSAttributedString = t.attributedText
                for j in [i, i - 1] where j >= 0 && j < text.length { if text.attribute(.link, at: j, effectiveRange: nil) != nil { return } }
            }
            tipp()
        }

        // Menü beim Markieren: Kopieren, Alles auswählen … plus „Ganze Antwort kopieren“
        func textView(_ t: UITextView, editMenuForTextIn r: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            let alles = UIAction(title: "Ganze Antwort kopieren", image: UIImage(systemName: "doc.on.doc")) { [weak self, weak t] _ in
                guard let self = self else { return }
                UIPasteboard.general.string = self.ganz()
                t?.selectedTextRange = nil
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                self.kopiert()
            }
            return UIMenu(children: suggestedActions + [alles])
        }

    }
}

/// Zeichnet die Fläche hinter einem Verweis je Zeile als runden Chip.
private final class ChipSatz: NSLayoutManager {
    override func fillBackgroundRectArray(_ flaechen: UnsafePointer<CGRect>, count: Int, forCharacterRange bereich: NSRange, color: UIColor) {
        color.setFill()
        for i in 0..<count {
            let f = flaechen[i].insetBy(dx: -3, dy: 1)
            UIBezierPath(roundedRect: f, cornerRadius: min(9, f.height / 2)).fill()
        }
    }
}

// MARK: Tabelle

struct TabelleAnsicht: View {
    let kopf: [String]
    let zeilen: [[String]]
    let stil: ChatStil

    @Environment(\.antwortUmbruch) private var umbruch

    var body: some View {
        if umbruch {
            AntwortTabelle(kopf: kopf, zeilen: zeilen, stil: stil)
        } else {
            bisher
        }
    }

    private var bisher: some View {
        let zahl = kopf.indices.map { i in !zeilen.isEmpty && zeilen.allSatisfy { r in i >= r.count || r[i].isEmpty || r[i].range(of: "^[-+]?[\\d.,]+\\s*(€|%|[A-Za-z/]{0,8})?\\**$", options: .regularExpression) != nil || r[i].range(of: "^\\*\\*[-+]?[\\d.,]+", options: .regularExpression) != nil } }
        return ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(kopf.indices, id: \.self) { i in
                        Text(ChatParser.inline(kopf[i])).font(.caption.weight(.semibold)).foregroundColor(stil.leise)
                            .frame(maxWidth: .infinity, alignment: zahl[i] ? .trailing : .leading)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .frame(maxHeight: .infinity)
                            .background(stil.fl2)
                    }
                }
                ForEach(zeilen.indices, id: \.self) { j in
                    GridRow {
                        ForEach(kopf.indices, id: \.self) { i in
                            zelle(zeilen[j], i, rechts: zahl[i])
                        }
                    }
                }
            }
            .frame(minWidth: UIScreen.main.bounds.width - 32)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
    }
}

extension TabelleAnsicht {
    func zelle(_ r: [String], _ i: Int, rechts: Bool) -> some View {
        let best = r.contains { $0.hasPrefix("**") }
        return Text(ChatParser.inline(i < r.count ? r[i] : "")).font(.subheadline).foregroundColor(stil.text)
            .frame(maxWidth: 220, alignment: rechts ? .trailing : .leading)
            .frame(maxWidth: .infinity, alignment: rechts ? .trailing : .leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxHeight: .infinity)
            .background(best ? Color.green.opacity(stil.hell ? 0.10 : 0.09) : Color.clear)
            .overlay(Rectangle().fill(stil.rand).frame(height: 0.5), alignment: .top)
    }
}

private struct AntwortTabelle: View {
    let kopf: [String]
    let zeilen: [[String]]
    let stil: ChatStil
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        let spalten = max(kopf.count, zeilen.map(\.count).max() ?? 0)
        let titel = ueberschriften(spalten)
        let werte = zeilen.map { $0.map { ChatParser.inline($0) } }
        Group {
            if schrift >= .xxLarge {
                liste(titel, werte)
            } else {
                ViewThatFits(in: .horizontal) {
                    raster(titel, werte).fixedSize(horizontal: true, vertical: true)
                    liste(titel, werte)
                }
            }
        }
        .tint(stil.akzent)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(stil.rand, lineWidth: 0.5))
    }

    private func ueberschriften(_ anzahl: Int) -> [AttributedString] {
        let namen = kopf.map { ChatParser.inline($0) }
        let sichtbar = namen.map { String($0.characters).trimmingCharacters(in: .whitespacesAndNewlines) }
        let nummerieren = Set(sichtbar).count != anzahl || sichtbar.contains("")
        return (0..<anzahl).map { i in
            let nummer = AttributedString("Spalte \(i + 1)")
            guard i < namen.count, !sichtbar[i].isEmpty else { return nummer }
            return nummerieren ? nummer + AttributedString(" · ") + namen[i] : namen[i]
        }
    }

    private func hintergrund(_ j: Int) -> Color {
        zeilen[j].contains { $0.hasPrefix("**") }
            ? Color.green.opacity(stil.hell ? 0.10 : 0.09) : .clear
    }

    private func titelText(_ t: AttributedString) -> some View {
        Text(t).font(.caption.weight(.semibold)).foregroundColor(stil.leise)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func wertText(_ t: AttributedString) -> some View {
        Text(t).font(.subheadline).foregroundColor(stil.text)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func raster(_ titel: [AttributedString], _ werte: [[AttributedString]]) -> some View {
        Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(titel.indices, id: \.self) { i in titelText(titel[i]).padding(8) }
            }
            ForEach(werte.indices, id: \.self) { j in
                GridRow {
                    ForEach(werte[j].indices, id: \.self) { i in
                        wertText(werte[j][i]).padding(8)
                    }
                }
                .background(hintergrund(j))
            }
        }
    }

    private func liste(_ titel: [AttributedString], _ werte: [[AttributedString]]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if werte.isEmpty {
                ForEach(titel.indices, id: \.self) { i in titelText(titel[i]).padding(8) }
            }
            ForEach(werte.indices, id: \.self) { j in
                if j > 0 { Divider() }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(0..<max(kopf.count, werte[j].count), id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            titelText(titel[i])
                            if i < werte[j].count { wertText(werte[j][i]) }
                        }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(hintergrund(j))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: Code

struct CodeAnsicht: View {
    let sprache: String
    let code: String
    let stil: ChatStil
    let melden: (String) -> Void
    @State private var kopiert = false

    @Environment(\.antwortUmbruch) private var umbruch

    private func kopieren() {
        UIPasteboard.general.string = code
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation { kopiert = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { withAnimation { kopiert = false } }
    }

    private var umbrochen: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: sprache.isEmpty ? "Code" : sprache)
                    .font(.caption).foregroundColor(stil.leise)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: kopieren) {
                    Image(systemName: kopiert ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(kopiert ? .green : stil.akzent)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(kopiert ? "Code kopiert" : "Code kopieren")
            }
            .padding(.leading, 12).padding(.trailing, 4)
            .background(stil.fl2)
            Text(verbatim: code).font(.system(.footnote, design: .monospaced))
                .foregroundColor(stil.text).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if umbruch {
                umbrochen
            } else {
                HStack {
                    Text(sprache.isEmpty ? "Code" : sprache).font(.caption).foregroundColor(stil.leise)
                    Spacer()
                    Button(action: kopieren) {
                        Label(kopiert ? "Kopiert" : "Kopieren", systemImage: kopiert ? "checkmark" : "doc.on.doc").font(.caption.weight(.medium)).foregroundColor(kopiert ? .green : stil.leise)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(stil.fl2)
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code).font(.system(.footnote, design: .monospaced)).foregroundColor(stil.text).textSelection(.enabled)
                        .padding(12).fixedSize(horizontal: true, vertical: true)
                }
            }
        }
        .background(stil.hell ? Color(uiColor: .secondarySystemBackground) : Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
    }
}

// MARK: Bilder (C1–C3)

struct BilderAnsicht: View {
    let pfade: [String]
    let stil: ChatStil
    let aktionen: ChatAktionen

    /// Antonius 25.12.: Bilder im eigenen Format, ohne graue Fläche.
    @ViewBuilder private var kompakt: some View {
        if pfade.count == 1 {
            chatBild(pfade[0], 0, CGSize(width: 220, height: 220))
        } else {
            let seite: CGFloat = 108
            let raster = Array(repeating: GridItem(.fixed(seite), spacing: 8, alignment: .topLeading), count: 2)
            LazyVGrid(columns: raster, alignment: .leading, spacing: 8) {
                ForEach(Array(pfade.enumerated()), id: \.offset) { i, p in
                    chatBild(p, i, CGSize(width: seite, height: seite))
                }
            }
            .frame(width: 2 * seite + 8)
        }
    }

    private func chatBild(_ p: String, _ i: Int, _ platz: CGSize) -> some View {
        HubaiBild(pfad: p, hoechstens: platz)
            .id(p)
            // Auch ein sehr schmales Bild bleibt gut zu treffen.
            .frame(minWidth: 44, minHeight: 44)
            .accessibilityLabel("Bild \(i + 1) von \(pfade.count)")
            .accessibilityHint("Öffnet das Bild im Vollbild")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { aktionen.vollbild(pfade, i) }
            .contentShape(Rectangle())
            .modifier(BildDruck(ruhig: stil.wenigBewegung, tippen: { UIImpactFeedbackGenerator(style: .light).impactOccurred(); aktionen.vollbild(pfade, i) }))
            .contextMenu { BildMenue(pfad: p, aktionen: aktionen) } preview: {
                HubaiBild(pfad: p).frame(width: UIScreen.main.bounds.width - 32)
            }
    }

    var body: some View {
        if stil.neu {
            kompakt
        } else if pfade.count <= 3 {
            VStack(spacing: 8) {
                ForEach(Array(pfade.enumerated()), id: \.offset) { i, p in
                    einzeln(p, i, fuellen: false).frame(maxHeight: 460)
                }
            }
        } else {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(Array(pfade.enumerated()), id: \.offset) { i, p in
                    Color.clear.aspectRatio(1, contentMode: .fit).overlay(einzeln(p, i, fuellen: true))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    private func einzeln(_ p: String, _ i: Int, fuellen: Bool) -> some View {
        HubaiBild(pfad: p, fuellen: fuellen)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture { UIImpactFeedbackGenerator(style: .light).impactOccurred(); aktionen.vollbild(pfade, i) }
            .accessibilityLabel("Bild \(i + 1) von \(pfade.count)")
            .accessibilityHint("Öffnet das Bild im Vollbild")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { aktionen.vollbild(pfade, i) }
            .contextMenu { BildMenue(pfad: p, aktionen: aktionen) } preview: {
                HubaiBild(pfad: p).frame(width: UIScreen.main.bounds.width - 32)
            }
    }
}

/// Menü beim langen Drücken auf ein Bild (Entwurf C2)
struct BildMenue: View {
    let pfad: String
    let aktionen: ChatAktionen
    var body: some View {
        let u = HubaiAPI.dateiURL(pfad)
        Button { aktionen.teilen(u, (pfad as NSString).lastPathComponent) } label: { Label("Teilen …", systemImage: "square.and.arrow.up") }
        Button { Task { await DateiHelfer.inFotos(HubaiAPI.bildURL(pfad), melden: aktionen.melden) } } label: { Label("In Fotos sichern", systemImage: "square.and.arrow.down") }
        Button {
            BildLader.shared.laden(HubaiAPI.bildURL(pfad)) { b in if let b = b { UIPasteboard.general.image = b; aktionen.melden("Bild kopiert") } else { aktionen.melden("Laden ging nicht") } }
        } label: { Label("Bild kopieren", systemImage: "doc.on.doc") }
        Button { UIPasteboard.general.url = u; aktionen.melden("Link kopiert") } label: { Label("Link kopieren", systemImage: "link") }
        Divider()
        Button { aktionen.gehe(["b": "dateien", "ordner": (pfad as NSString).deletingLastPathComponent]) } label: { Label("Im Ordner zeigen", systemImage: "folder") }
        Button { aktionen.fragen(pfad) } label: { Label("Hubai dazu fragen", systemImage: "bubble.left") }
    }
}

enum DateiHelfer {
    @MainActor
    static func inFotos(_ u: URL, melden: @escaping (String) -> Void) async {
        guard var d = await BildLader.daten(u) else { return melden("Laden ging nicht") }
        if u.query != nil { // von hubai gezeichnet, für die Fotos-App als PNG
            guard let png = UIImage(data: d)?.pngData() else { return melden("Laden ging nicht") }
            d = png
        }
        let inhalt = d
        let st = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard st == .authorized || st == .limited else { return melden("Fotos-Zugriff ist aus (Einstellungen → Hubai)") }
        let video = ChatParser.istVideo(u.path)
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let r = PHAssetCreationRequest.forAsset()
                r.addResource(with: video ? .video : .photo, data: inhalt, options: nil)
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            melden("In Fotos gesichert")
        } catch {
            melden("Sichern ging nicht")
        }
    }

    /// Name ohne Endung. Kennungen davor fallen weg („c01a27e84 1ce4094bd Druckplatte“ heißt „Druckplatte“), ein Datum bleibt.
    static func name(_ p: String) -> String {
        ((p as NSString).lastPathComponent as NSString).deletingPathExtension
            .replacingOccurrences(of: #"^(?:(?=[0-9]*[a-f])(?=[a-f]*[0-9])[0-9a-f]{8,12}[ _-]+)+(?=\S)(?![0-9a-f]{4}-)"#, with: "", options: .regularExpression)
    }

    static func symbol(_ p: String) -> (String, Color) {
        switch (p as NSString).pathExtension.lowercased() {
        case "pdf": return ("doc.richtext.fill", Color(red: 1, green: 0.42, blue: 0.42))
        case "doc", "docx", "pages", "rtf", "txt", "md": return ("doc.text.fill", Color(red: 0.3, green: 0.55, blue: 1))
        case "xls", "xlsx", "numbers", "csv": return ("tablecells.fill", Color(red: 0.24, green: 0.84, blue: 0.55))
        case "ppt", "pptx", "key": return ("rectangle.on.rectangle.angled.fill", Color(red: 0.96, green: 0.65, blue: 0.14))
        case "zip", "rar", "7z": return ("doc.zipper", Color.gray)
        case "mp3", "m4a", "wav", "aac": return ("waveform", Color(red: 0.96, green: 0.65, blue: 0.14))
        case "mp4", "mov", "m4v": return ("film.fill", Color(red: 0.72, green: 0.58, blue: 1))
        case "3mf", "stl", "obj", "step", "stp", "glb", "gltf", "ply", "iges", "igs": return ("cube.fill", Color(red: 0.36, green: 0.56, blue: 0.82))
        default: return ("doc.fill", Color(red: 0.6, green: 0.64, blue: 0.7))
        }
    }

    // Nur gleichzeitige Abrufe teilen. Eine Datei am selben Ort kann später ersetzt sein.
    @MainActor private static var groessen: [URL: Task<String?, Never>] = [:]
    @MainActor
    static func groesse(_ url: URL) async -> String? {
        guard !Task.isCancelled else { return nil }
        if let aktiv = groessen[url] { return await aktiv.value }
        let abruf = Task<String?, Never> {
            var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            r.httpMethod = "HEAD"
            r.setValue("1", forHTTPHeaderField: "x-zentrale")
            guard let erg = try? await URLSession.shared.data(for: r),
                  let h = erg.1 as? HTTPURLResponse, h.statusCode == 200, h.url == url,
                  let laenge = h.value(forHTTPHeaderField: "Content-Length"),
                  let bytes = Int64(laenge), bytes >= 0 else { return nil }
            return bytes == 0 ? "0 Byte" : ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        groessen[url] = abruf
        defer { groessen[url] = nil }
        return await abruf.value
    }
}

// MARK: Datei-Karte (C5)

/// Das Bild einer Datei in einer kleinen Kachel. Bis es da ist, oder wenn es keins gibt, steht dort das Symbol.
struct KleineVorschau<Symbol: View>: View {
    let pfad: String
    @ViewBuilder let symbol: () -> Symbol
    @State private var bild: UIImage?

    var body: some View {
        let u = HubaiAPI.vorschauURL(pfad), da = HubaiAPI.hatVorschau(pfad)
        ZStack {
            if let b = bild ?? (da ? BildLader.shared.sofort(u) : nil) {
                // Das Bild füllt die Kachel von oben, ohne sie größer zu machen.
                Color.clear.overlay(alignment: .top) { Image(uiImage: b).resizable().scaledToFill() }.clipped()
            } else { symbol() }
        }
        .task(id: pfad) {
            bild = nil
            guard da, let b = await BildLader.shared.geduldig(u, hakt: { _ in }), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { bild = b }
        }
    }
}

// Nur eine Momentaufnahme der Beschriftung. Lokale Dateipfade gehören nicht ins Blatt.
struct DateiDetails: Identifiable {
    let id = UUID()
    let name: String
    let ordner: String
}

struct DateiDetailsBlatt: View {
    let details: DateiDetails
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Dateiname").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: details.name).font(.headline)
                    if !details.ordner.isEmpty {
                        Label("Ordner", systemImage: "folder").font(.caption).foregroundStyle(.secondary)
                            .padding(.top, 12)
                        Text(verbatim: details.ordner)
                    }
                }
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Dateidetails")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { schliessen() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct DateiKarte: View {
    let pfad: String
    let stil: ChatStil
    let aktionen: ChatAktionen
    var nachricht = ""
    @State private var info: (url: URL, groesse: String)?
    @State private var details: DateiDetails?
    @State private var bild: UIImage?
    @State private var ohneBild = false
    @ScaledMetric(relativeTo: .body) private var bildHoehe: CGFloat = 170
    private var mitBild: Bool { stil.neu && !ohneBild && HubaiAPI.hatVorschau(pfad) && !DateiArt.von(pfad).spielt }

    var body: some View {
        let u = HubaiAPI.dateiURL(pfad)
        let sf = DateiHelfer.symbol(pfad)
        let ordner = (pfad as NSString).deletingLastPathComponent
        let name = DateiHelfer.name(pfad)
        let art = (pfad as NSString).pathExtension.uppercased()
        let groesse = info?.url == u ? info?.groesse : nil
        let zeile = [art, groesse ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
        Group {
            if stil.neu, DateiArt.von(pfad).spielt {
                MedienKarte(pfad: pfad, nachricht: nachricht, name: name, zeile: zeile, stil: stil) { menue(u, ordner) }
            } else {
                Button { aktionen.oeffnen(u) } label: {
                    VStack(spacing: 0) {
                    if mitBild { grossesBild(sf) }
                    HStack(spacing: 12) {
                        if !mitBild { zeichen(u, sf) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(2).multilineTextAlignment(.leading)
                                .truncationMode(stil.neu ? .middle : .tail)
                            if stil.neu, !ordner.isEmpty {
                                Text(verbatim: ordner).font(.caption).foregroundColor(stil.leise)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Text(verbatim: zeile).font(.caption).foregroundColor(stil.leise)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(stil.leise.opacity(0.7))
                    }
                    .padding(10)
                    }
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(stil.fl))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
                }
                .weicherDruck(stil)
                .contextMenu { menue(u, ordner) }
            }
        }
        .sheet(item: $details) { DateiDetailsBlatt(details: $0) }
        .task(id: pfad) { @MainActor in
            guard mitBild, bild == nil else { return }
            // Ohne Vorschau wird daraus wieder die flache Karte mit dem Symbol.
            guard let b = await BildLader.shared.geduldig(HubaiAPI.vorschauURL(pfad), hakt: { if $0 { ohneBild = true } }), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { bild = b }
        }
        .task(id: u) { @MainActor in
            guard !Task.isCancelled else { return }
            info = nil
            let wert = await DateiHelfer.groesse(u)
            guard !Task.isCancelled else { return }
            info = wert.map { (url: u, groesse: $0) }
        }
    }

    /// Modelle ganz, Seiten und Tabellen von oben. Der Platz steht von Anfang an fest, damit nichts verrutscht.
    private func grossesBild(_ sf: (String, Color)) -> some View {
        let ganz = DateiArt.von(pfad) == .modell
        return ZStack {
            stil.fl2
            if let b = bild ?? BildLader.shared.sofort(HubaiAPI.vorschauURL(pfad)) {
                if ganz { Image(uiImage: b).resizable().scaledToFit().padding(8) }
                else { Color.clear.overlay(alignment: .topLeading) { Image(uiImage: b).resizable().scaledToFill() } }
            } else {
                Image(systemName: sf.0).font(.system(size: 30, weight: .semibold)).foregroundColor(sf.1)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: min(bildHoehe, 240))
        .clipped()
        .accessibilityHidden(true)
    }

    @ViewBuilder private func zeichen(_ u: URL, _ sf: (String, Color)) -> some View {
        if stil.neu, DateiArt.von(pfad) == .modell {
            ModellVorschau(url: u, symbol: sf).id(u)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(sf.1.opacity(0.16))
                Image(systemName: sf.0).font(.system(size: 20, weight: .semibold)).foregroundColor(sf.1)
            }
            .frame(width: 42, height: 48)
        }
    }

    @ViewBuilder private func menue(_ u: URL, _ ordner: String) -> some View {
        if stil.neu {
            Button {
                details = DateiDetails(name: (pfad as NSString).lastPathComponent, ordner: ordner)
            } label: { Label("Dateidetails", systemImage: "info.circle") }
        }
        Button { aktionen.oeffnen(u) } label: { Label("Öffnen", systemImage: "eye") }
        Button { aktionen.teilen(u, (pfad as NSString).lastPathComponent) } label: { Label("Teilen …", systemImage: "square.and.arrow.up") }
        Button { UIPasteboard.general.url = u; aktionen.melden("Link kopiert") } label: { Label("Link kopieren", systemImage: "link") }
        Divider()
        Button { aktionen.gehe(["b": "dateien", "ordner": (pfad as NSString).deletingLastPathComponent]) } label: { Label("Im Ordner zeigen", systemImage: "folder") }
        Button { aktionen.fragen(pfad) } label: { Label("Hubai dazu fragen", systemImage: "bubble.left") }
    }
}

// MARK: Link-Vorschau (C5)

final class LinkVorschau {
    static let shared = LinkVorschau()

    final class Eintrag {
        let url: URL
        let titel: String?
        let bild: UIImage?

        init(url: URL, titel: String?, bild: UIImage?) {
            self.url = url
            self.titel = titel
            self.bild = bild
        }
    }

    private let fertig = NSCache<NSURL, Eintrag>()
    private let pause = NSCache<NSURL, NSDate>()

    /// Schon geholte Vorschau, ohne Warten und ohne Abruf
    func sofort(_ u: URL) -> Eintrag? { fertig.object(forKey: u as NSURL) }

    private init() {
        fertig.countLimit = 64
        pause.countLimit = 64
        fertig.totalCostLimit = 16 * 1024 * 1024
    }

    @MainActor
    func holen(_ u: URL) async -> Eintrag? {
        guard !Task.isCancelled else { return nil }
        if let f = fertig.object(forKey: u as NSURL) { return f }
        if let bis = pause.object(forKey: u as NSURL), bis.timeIntervalSinceNow > 0 { return nil }
        let p = LPMetadataProvider()
        p.timeout = 8
        let metadaten = try? await withTaskCancellationHandler(operation: {
            try await p.startFetchingMetadata(for: u)
        }, onCancel: {
            Task { @MainActor in p.cancel() }
        })
        guard !Task.isCancelled else { return nil }
        guard let m = metadaten else {
            // Beim Scrollen nicht sofort erneut anfragen. Später bleibt ein neuer Versuch möglich.
            pause.setObject(NSDate(timeIntervalSinceNow: 60), forKey: u as NSURL)
            return nil
        }
        var bild: UIImage? = nil
        if let ip = m.imageProvider ?? m.iconProvider {
            bild = await withCheckedContinuation { (c: CheckedContinuation<UIImage?, Never>) in
                ip.loadObject(ofClass: UIImage.self) { o, _ in c.resume(returning: o as? UIImage) }
            }
        }
        guard !Task.isCancelled else { return nil }
        guard m.title != nil || bild != nil else {
            pause.setObject(NSDate(timeIntervalSinceNow: 60), forKey: u as NSURL)
            return nil
        }
        pause.removeObject(forKey: u as NSURL)
        let e = Eintrag(url: u, titel: m.title, bild: bild)
        // Bilder ohne messbaren Speicherbedarf und große Einzelbilder nur in der Karte halten.
        if let bild {
            if let cg = bild.cgImage, cg.height > 0, cg.bytesPerRow <= fertig.totalCostLimit / cg.height {
                fertig.setObject(e, forKey: u as NSURL, cost: cg.bytesPerRow * cg.height)
            }
        } else {
            fertig.setObject(e, forKey: u as NSURL)
        }
        return e
    }
}

struct LinkKarte: View {
    let url: URL
    let titel: String?
    let stil: ChatStil
    let aktionen: ChatAktionen
    let live: Bool
    @State private var vorschau: LinkVorschau.Eintrag?

    var body: some View {
        // Eine Live-URL kann beim nächsten Textstück noch wachsen. Ein Block kann
        // seine Position behalten, obwohl sich sein Link bereits geändert hat.
        let ziel: URL? = live ? nil : url
        let geladen = vorschau?.url == ziel ? vorschau : nil
        let meta = geladen ?? (stil.neu ? ziel.flatMap { LinkVorschau.shared.sofort($0) } : nil)
        let einblenden = Einblenden(aktiv: stil.neu && geladen != nil, ruhig: stil.wenigBewegung)
        let host = url.host?.replacingOccurrences(of: "www.", with: "") ?? url.absoluteString
        Button { aktionen.web(url) } label: {
            VStack(alignment: .leading, spacing: 0) {
                if let b = meta?.bild, b.size.width > 200 {
                    Image(uiImage: b).resizable().scaledToFit().frame(maxHeight: 130).frame(maxWidth: .infinity)
                        .modifier(einblenden)
                }
                HStack(spacing: 10) {
                    if let b = meta?.bild, b.size.width <= 200 {
                        Image(uiImage: b).resizable().scaledToFit().frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 6))
                            .modifier(einblenden)
                    } else if meta?.bild == nil {
                        Image(systemName: "globe").font(.title3).foregroundColor(stil.akzent).frame(width: 28, height: 28)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meta?.titel ?? titel ?? host).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(2).multilineTextAlignment(.leading)
                        Text(host).font(.caption).foregroundColor(stil.leise)
                    }
                    Spacer(minLength: 0)
                }
                .padding(11)
            }
            .background(stil.fl)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
        }
        .weicherDruck(stil)
        .contextMenu {
            Button { aktionen.web(url) } label: { Label("Öffnen", systemImage: "safari") }
            Button { UIPasteboard.general.url = url; aktionen.melden("Link kopiert") } label: { Label("Link kopieren", systemImage: "link") }
            Button { aktionen.teilen(url, nil) } label: { Label("Teilen …", systemImage: "square.and.arrow.up") }
        }
        .task(id: ziel) {
            guard let ziel, !Task.isCancelled else { return }
            let eintrag = await LinkVorschau.shared.holen(ziel)
            guard !Task.isCancelled else { return }
            vorschau = eintrag
        }
    }
}

// MARK: Weitere Karten: Ordner, Vorgang, Passwort, Einkauf, Balken, Quellen

struct KartenAnsicht: View {
    let art: String
    let wert: String
    let stil: ChatStil
    let aktionen: ChatAktionen
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        switch art {
        case "balken": BalkenAnsicht(wert: wert, stil: stil)
        case "quellen": QuellenChips(wert: wert, stil: stil, aktionen: aktionen).id(wert)
        case "ordner":
            zeile(symbol: "folder.fill", farbe: Color(red: 0.96, green: 0.65, blue: 0.14), titel: (wert as NSString).lastPathComponent, unter: (wert as NSString).deletingLastPathComponent.isEmpty ? "Ordner" : "Ordner · " + (wert as NSString).deletingLastPathComponent) {
                aktionen.gehe(["b": "dateien", "ordner": wert])
            }
        case "vorgang":
            zeile(symbol: "doc.text.fill", farbe: Color(red: 0.72, green: 0.58, blue: 1), titel: wert, unter: "Vorgang") { aktionen.gehe(["b": "vorgaenge", "name": wert]) }
        case "passwort":
            zeile(symbol: "key.fill", farbe: Color(red: 0.72, green: 0.58, blue: 1), titel: wert, unter: "Im Tresor ansehen (Face ID)") { aktionen.gehe(["b": "tresor"]) }
        case "angebot", "kauf":
            zeile(symbol: art == "kauf" ? "cart.fill" : "tag.fill", farbe: Color(red: 0.24, green: 0.84, blue: 0.55), titel: art == "kauf" ? "Kauf ansehen" : "Angebot ansehen", unter: "Mit Bild, Preis und Kaufen-Knopf") { aktionen.gehe(["b": "hubai", "web": true]) }
        case "app" where EigeneApp.gueltig(wert):
            AppKarte(id: wert) { app in
                zeile(symbol: app?.symbol ?? "star.fill", farbe: BalkenAnsicht.farben[app?.farbe ?? 0], titel: app?.name ?? "Eigene App", unter: app?.unter ?? "Zum Öffnen antippen") {
                    aktionen.gehe(["link": "app:" + wert])
                }
            }
        default: EmptyView()
        }
    }

    private func zeile(symbol: String, farbe: Color, titel: String, unter: String, tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(farbe.opacity(0.16))
                    Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundColor(farbe)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    // Bei sehr großer Schrift umbrechen statt nach wenigen Zeichen abschneiden
                    Text(titel).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(schrift.isAccessibilitySize ? 3 : 1)
                    Text(unter).font(.caption).foregroundColor(stil.leise).lineLimit(schrift.isAccessibilitySize ? 3 : 1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(stil.leise.opacity(0.7))
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(stil.fl))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
        }
        .weicherDruck(stil)
    }
}

struct BalkenAnsicht: View {
    let wert: String
    let stil: ChatStil
    /// Schon gezeigte Balken stehen beim Zurückscrollen und nach dem Schreiben sofort in voller Länge da.
    private static var gezeigt: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @Environment(\.dynamicTypeSize) private var schrift
    @State private var gewachsen = false
    /// Ohne Überschwingen, denn der längste Balken darf nicht in die Zahl ragen
    private static func wachsen(_ nr: Int) -> Animation {
        Animation.spring(response: 0.35, dampingFraction: 1).delay(Double(min(nr, 7)) * 0.03)
    }
    static let farben: [Color] = [Color(red: 0.48, green: 0.67, blue: 1), Color(red: 0.24, green: 0.84, blue: 0.55), Color(red: 0.96, green: 0.65, blue: 0.14), Color(red: 0.72, green: 0.58, blue: 1), Color(red: 1, green: 0.42, blue: 0.42), Color(red: 0.35, green: 0.82, blue: 0.9)]

    var body: some View {
        let teile = wert.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        let titel = teile.first ?? ""
        let l: [(String, String, Double)] = teile.dropFirst().compactMap { (p: String) -> (String, String, Double)? in
            guard let i = p.lastIndex(of: "=") else { return nil }
            let t = String(p[p.index(after: i)...]).trimmingCharacters(in: .whitespaces)
            guard let w = ChatParser.zahl(t) else { return nil }
            return (String(p[..<i]).trimmingCharacters(in: .whitespaces), t, w)
        }
        let maxW = max(l.map { abs($0.2) }.max() ?? 1, 0.0001)
        let voll = gewachsen || !stil.neu || stil.wenigBewegung || systemRuhe || Self.gezeigt.contains(wert)
        VStack(alignment: .leading, spacing: 8) {
            if !titel.isEmpty { Text(titel).font(.caption.weight(.semibold)).foregroundColor(stil.leise) }
            ForEach(Array(l.prefix(20).enumerated()), id: \.offset) { i, x in
                let balken = GeometryReader { g in
                    Capsule().fill(Self.farben[i % Self.farben.count]).frame(width: voll ? max(6, g.size.width * CGFloat(abs(x.2) / maxW)) : 6, height: 10).frame(maxHeight: .infinity, alignment: .center)
                        .animation(Self.wachsen(i), value: voll)
                }
                .frame(height: 14)
                Group {
                    if schrift.isAccessibilitySize {
                        // Sehr große Schrift: Name und Wert über dem Balken, sonst bliebe für alle drei kein Platz
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.0).font(.footnote).foregroundColor(stil.text)
                            Text(x.1).font(.footnote.monospacedDigit()).foregroundColor(stil.text)
                            balken
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(x.0).font(.footnote).foregroundColor(stil.text).frame(width: 84, alignment: .leading).lineLimit(1)
                            balken
                            Text(x.1).font(.footnote.monospacedDigit()).foregroundColor(stil.text).frame(minWidth: 56, alignment: .trailing)
                        }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: x.0 + ", " + x.1))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(stil.fl))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
        .onAppear { gewachsen = true; Self.gezeigt.insert(wert) }
    }
}

struct QuellenChips: View {
    let wert: String
    let stil: ChatStil
    let aktionen: ChatAktionen
    @State private var zeigtAlle = false

    var body: some View {
        let urls = wert.split(separator: "|").compactMap { teil -> URL? in
            guard let u = URL(string: teil.trimmingCharacters(in: .whitespacesAndNewlines)),
                  let schema = u.scheme?.lowercased(), schema == "https" || schema == "http",
                  u.host?.isEmpty == false else { return nil }
            return u
        }
        // Bis zu sechs Ziele direkt in der Antwort, längere Listen separat und scrollbar.
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(stride(from: 0, to: min(urls.count, 6), by: 2)), id: \.self) { i in
                if i + 1 < urls.count {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) {
                            quelle(urls[i], nr: i + 1)
                            quelle(urls[i + 1], nr: i + 2)
                        }
                        .fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 2) {
                            quelle(urls[i], nr: i + 1)
                            quelle(urls[i + 1], nr: i + 2)
                        }
                    }
                } else {
                    quelle(urls[i], nr: i + 1)
                }
            }
            if urls.count > 6 {
                Button { zeigtAlle = true } label: {
                    Label("Alle \(urls.count) Quellen", systemImage: "list.bullet")
                        .font(.subheadline.weight(.medium)).foregroundColor(stil.akzent)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .weicherDruck(stil)
                .sheet(isPresented: $zeigtAlle) {
                    NavigationStack {
                        List(urls.indices, id: \.self) { i in
                            quelle(urls[i], nr: i + 1)
                        }
                        .listStyle(.plain)
                        .navigationTitle("Quellen")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Fertig") { zeigtAlle = false }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quelle(_ u: URL, nr: Int) -> some View {
        let host = u.host ?? "Quelle"
        let farbe = BalkenAnsicht.farben[(nr - 1) % BalkenAnsicht.farben.count]
        return Button { aktionen.web(u) } label: {
            HStack(spacing: 6) {
                Text("\(nr)").font(.caption.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(farbe.opacity(0.22)))
                Text(verbatim: host).font(.caption)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundColor(stil.text)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(stil.fl2))
            .frame(minWidth: 44, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .weicherDruck(stil)
        .accessibilityLabel(Text("Quelle \(nr), \(host)"))
        .accessibilityHint("Öffnet die Webseite")
    }
}

/// Knöpfe und Chips, die in die nächste Zeile umbrechen
struct FlussLayout: Layout {
    var abstand: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let breite = proposal.width ?? 320
        var x: CGFloat = 0, y: CGFloat = 0, zeile: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > 0 && x + g.width > breite { x = 0; y += zeile + abstand; zeile = 0 }
            x += g.width + abstand; zeile = max(zeile, g.height); maxX = max(maxX, x - abstand)
        }
        return CGSize(width: min(maxX, breite), height: y + zeile)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, zeile: CGFloat = 0
        for s in subviews {
            let g = s.sizeThatFits(.unspecified)
            if x > b.minX && x + g.width > b.maxX { x = b.minX; y += zeile + abstand; zeile = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(g))
            x += g.width + abstand; zeile = max(zeile, g.height)
        }
    }
}

// MARK: Frage- und Zahlungskarten (Antwort-Knöpfe)

// Positions- und Zeitkennung einer Nachricht können in zwei Chats gleich sein.
struct FragenGruppe: Hashable {
    let chat: String
    let nachricht: String   // Kennung, wie hubai sie kennt: Sie geht mit der Antwort zurück
    var teil = ""           // „Technisch“ und der Rest darunter sammeln ihre Antworten getrennt
}

/// Mehrere Fragen in einer Nachricht: Antworten sammeln und zusammen schicken („Frage → Antwort“ je Zeile)
final class FragenSammler: ObservableObject {
    private static var alle: [FragenGruppe: FragenSammler] = [:]

    static func fuer(_ gruppe: FragenGruppe?) -> FragenSammler {
        guard let gruppe else { return FragenSammler() }
        if let vorhanden = alle[gruppe] { return vorhanden }
        let neu = FragenSammler()
        alle[gruppe] = neu
        return neu
    }

    @Published var antworten: [Int: (String, String)] = [:]
    /// Angefangene eigene Antworten. Hier bleiben sie auch stehen, wenn der Chat zwischendurch zugeht.
    @Published var eigene: [Int: String] = [:]
}

struct FrageKarte: View {
    let art: String
    let wert: String
    let nr: Int
    let anzahl: Int
    let antwort: String?
    let stil: ChatStil
    let aktionen: ChatAktionen
    private let vorschau: Bool
    private let nachricht: String?
    @State private var eigenAuf = false
    private var schrift = ChatSchrift()
    @ObservedObject private var sammler: FragenSammler

    init(art: String, wert: String, nr: Int, anzahl: Int, antwort: String?, stil: ChatStil, aktionen: ChatAktionen, gruppe: FragenGruppe?) {
        self.art = art; self.wert = wert; self.nr = nr; self.anzahl = anzahl; self.antwort = antwort; self.stil = stil; self.aktionen = aktionen
        vorschau = gruppe == nil; nachricht = gruppe?.nachricht
        _sammler = ObservedObject(wrappedValue: FragenSammler.fuer(gruppe))
    }

    private var eigen: String {
        get { sammler.eigene[nr] ?? "" }
        nonmutating set { sammler.eigene[nr] = newValue }
    }
    private var eigenFeld: Binding<String> {
        Binding(get: { [sammler, nr] in sammler.eigene[nr] ?? "" }, set: { [sammler, nr] in sammler.eigene[nr] = $0 })
    }

    private var teile: [String] { wert.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    private var frageText: String {
        if art == "zahlung" { let t = teile; return (t.count > 3 ? t[3] : "Soll ich das jetzt schicken?") + " (" + (t.count > 2 ? t[2] : "") + " an " + (t.count > 1 ? t[1] : "") + ")" }
        return teile.first ?? ""
    }
    /// Was diese Karte oder ihre Gruppe verschickt: eine Antwort allein, mehrere als „Frage → Antwort“ je Zeile
    private var gesammelt: String {
        anzahl <= 1 ? sammler.antworten[nr]?.1 ?? "" : (0..<anzahl).compactMap { sammler.antworten[$0] }.map { "\($0.0) → \($0.1)" }.joined(separator: "\n")
    }
    /// Die Auswahl hier gilt, bis im Verlauf eine andere Antwort steht, etwa vom Laptop.
    private var vonHier: Bool {
        guard let antwort else { return true }
        return antwort.trimmingCharacters(in: .whitespacesAndNewlines) == gesammelt.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var gewaehlt: String? {
        if vonHier, let a = sammler.antworten[nr] { return a.1.lowercased() }
        guard var a = antwort?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        if anzahl > 1 {
            let z = a.components(separatedBy: "\n").first { $0.lowercased().hasPrefix(frageText.lowercased() + " →") }
            a = z.map { String($0.dropFirst(frageText.count + 2)).trimmingCharacters(in: .whitespaces) } ?? ""
        } else if a.lowercased().hasPrefix(frageText.lowercased() + " → ") { // so nennt hubai die Frage, wenn danach schon die nächste stand
            a = String(a.dropFirst(frageText.count + 3))
        }
        return a.lowercased()
    }
    private var fertig: Bool { antwort != nil || sammler.antworten[nr] != nil }

    var body: some View {
        // Im neuen Aussehen sitzt die Frage schon in Hubais Blase. Nur die Zahlung behält ihren eigenen Kasten.
        let kasten = !stil.neu || art == "zahlung"
        VStack(alignment: .leading, spacing: kasten ? 12 : 8) {
            if !kasten && nr > 0 { trennlinie }
            if vorschau {
                if nr == 0 {
                    Text("Antworten, sobald Hubai fertig ist")
                        .font(.caption).foregroundColor(stil.leise)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else if anzahl > 1 && (!fertig || stil.neu || (art != "zahlung" && antwort == nil)) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Frage \(nr + 1) von \(anzahl)").font(.caption.weight(.semibold)).foregroundColor(stil.leise)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if aenderbar { aendernTaste }
                }
                .zIndex(1) // Die Tippfläche von „Ändern“ ragt ein Stück über den Fragetext
            }
            if art == "zahlung" { zahlung } else if stil.neu { neueFrage } else { frage }
        }
        .padding(kasten ? 14 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(kasten ? stil.fl : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(kasten ? stil.rand : Color.clear, lineWidth: 0.5))
        .opacity(fertig && gewaehlt == nil ? 0.6 : 1)
        .disabled(vorschau)
    }

    private func waehlen(_ t: String) {
        guard !vorschau, !fertig else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        sammler.antworten[nr] = (frageText, t)
        if anzahl <= 1 || sammler.antworten.count >= anzahl {
            let text = gesammelt
            // Ging nichts hinaus, etwa weil noch eine andere Nachricht offen ist, bleibt diese Karte offen
            // Gilt schon eine andere Antwort, zeigt die Karte diese und keine Auswahl von hier
            let selbst = anzahl <= 1 && eigeneAntwort != nil
            let oeffnen = { [sammler, nr] (ueberholt: Bool) -> Bool in
                if ueberholt { sammler.antworten = [:] } else { sammler.antworten[nr] = nil }
                return ueberholt && selbst
            }
            guard aktionen.senden(text, nachricht, oeffnen) else { _ = oeffnen(false); return }
        }
        if stil.neu && t != eigen { eigen = "" }   // angefangener Text gehört nicht zur gewählten Antwort
    }

    /// Bis zur letzten Antwort ist noch nichts gesendet.
    private var aenderbar: Bool {
        stil.neu && !vorschau && anzahl > 1 && antwort == nil && sammler.antworten[nr] != nil && sammler.antworten.count < anzahl
    }

    private var aendernTaste: some View {
        Button {
            guard aenderbar else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            if let eigene = eigeneAntwort { eigen = eigene }
            sammler.antworten[nr] = nil
        } label: {
            // Große Tippfläche, ohne dass die Zeile höher wird
            Text("Ändern").font(.caption.weight(.semibold)).foregroundColor(stil.akzent)
                .lineLimit(1).fixedSize()
                .padding(14).contentShape(Rectangle()).padding(-14)
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        .accessibilityLabel(Text("Antwort auf Frage \(nr + 1) ändern"))
    }

    private func knopf(_ t: String, haupt: Bool) -> some View {
        let an = gewaehlt == t.lowercased()
        return Button { waehlen(t) } label: {
            HStack(spacing: 6) {
                if an { Image(systemName: "checkmark").font(.footnote.weight(.bold)) }
                Text(t).font(.subheadline.weight(.semibold)).lineLimit(2)
            }
            .foregroundColor(an || (haupt && !fertig) ? stil.aufSende : stil.text)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11).padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(an || (haupt && !fertig) ? stil.sendefarbe : stil.fl2))
        }
        .buttonStyle(.plain)
        .disabled(fertig)
    }

    @Environment(\.self) private var umgebung

    private var eigenOpt: String? { teile.dropFirst().first { $0.lowercased().hasPrefix("eigen:") } }
    private var wahl: [String] { teile.dropFirst().filter { !$0.lowercased().hasPrefix("eigen:") } }
    private var jaNein: Bool {
        let wahl = self.wahl
        return wahl.count == 2 && wahl[0].lowercased().hasPrefix("ja") && wahl[1].lowercased().hasPrefix("nein")
            && !(stil.neu && wahl.contains { $0.contains(" – ") })   // mit Erklärung stehen beide als Zeilen, wie im Web
    }
    /// Selbst geschriebene Antwort dieser Karte, also keine der angebotenen
    private var eigeneAntwort: String? {
        guard !vorschau, vonHier, eigenOpt != nil, let auswahl = sammler.antworten[nr]?.1,
              !auswahl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let ganz = jaNein
        let angeboten = wahl.contains(where: { option in
            let titel = ganz ? option : (option.components(separatedBy: " – ").first ?? option)
            return titel.lowercased() == auswahl.lowercased()
        })
        return angeboten ? nil : auswahl
    }

    private func deineAntwort(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Deine Antwort").font(.caption).foregroundColor(stil.leise)
            Text(verbatim: text).font(.subheadline).foregroundColor(stil.text)
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Neues Aussehen: wie in der Codex-Simulation ohne Kasten im Kasten, nur mit zarten Linien

    private var still: Bool { stil.wenigBewegung || umgebung.accessibilityReduceMotion }

    private var antwortSchrift: Font {
        schrift.punkte(stil).map { Font.system(size: $0 * 0.9, weight: .semibold) } ?? .subheadline.weight(.semibold)
    }

    private var trennlinie: some View {
        Rectangle().fill(stil.rand).frame(height: 0.5)
    }

    @ViewBuilder private var neueFrage: some View {
        Text(ChatParser.inline(teile.first ?? "")).font(schrift.text(stil).weight(.semibold)).foregroundColor(stil.text)
            .fixedSize(horizontal: false, vertical: true)
        VStack(spacing: 0) {
            if jaNein {
                trennlinie
                jaNeinTasten(ja: wahl[0], nein: wahl[1])
            } else {
                ForEach(wahl, id: \.self) { o in
                    let z = Self.zerlegt(o)
                    trennlinie
                    antwortZeile(z.titel, dazu: z.dazu, empfohlen: z.empfohlen, ganz: o)
                }
            }
        }
        // Der Platz des Feldes bleibt nach der Wahl stehen, damit die nächste Frage nicht unter dem Finger wegrutscht.
        if let e = eigenOpt, !fertig || sammler.antworten[nr] != nil {
            eigenesFeld(String(e.dropFirst(6)))
        }
    }

    /// Gleich breit nebeneinander. Passt eine Antwort nicht in ihre Hälfte, stehen beide ungekürzt untereinander.
    private func jaNeinTasten(ja: String, nein: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                halbeTaste(nein, neben: ja)
                halbeTaste(ja, neben: nein)
            }
            .overlay { Rectangle().fill(stil.rand).frame(width: 0.5).allowsHitTesting(false) }
            VStack(spacing: 0) {
                antwortZeile(nein)
                trennlinie
                antwortZeile(ja)
            }
        }
    }

    private func halbeTaste(_ t: String, neben: String) -> some View {
        antwortTaste(t, skala: 0.95) { an in
            ZStack {
                // Unsichtbar mitgemessen, damit beide Hälften denselben Platz verlangen
                halberInhalt(neben, an: false).hidden()
                halberInhalt(t, an: an)
            }
            .padding(.horizontal, 4)
        }
    }

    private func halberInhalt(_ t: String, an: Bool) -> some View {
        HStack(spacing: 6) {
            haken(an)
            Text(t).font(antwortSchrift).foregroundColor(stil.akzent)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            haken(false) // Gegengewicht, damit die Schrift mittig steht
        }
    }

    /// „Titel – Empfohlen. Erklärung“: „Empfohlen“ steht klein neben dem Titel, nicht im Text (Antonius 25.12.). Geschickt wird nur der Titel.
    static func zerlegt(_ antwort: String) -> (titel: String, dazu: String, empfohlen: Bool) {
        let teile = antwort.components(separatedBy: " – "), voll = teile.dropFirst().joined(separator: " – ")
        guard let r = voll.range(of: "^Empfohlen(?:[.:,]\\s*|\\s*$)", options: [.regularExpression, .caseInsensitive]) else { return (teile[0], voll, false) }
        return (teile[0], String(voll[r.upperBound...]), true)
    }

    /// Das Schildchen steht neben dem Titel, in sehr großer Schrift darunter.
    @ViewBuilder private func mitSchild<Titel: View>(_ empfohlen: Bool, @ViewBuilder titel: () -> Titel) -> some View {
        if empfohlen {
            let reihe = umgebung.dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
            reihe {
                titel()
                Text("Empfohlen").font(.caption2.weight(.semibold)).foregroundColor(stil.akzent)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(stil.akzent.opacity(0.13)))
                    .fixedSize()
            }
        } else { titel() }
    }

    private func antwortZeile(_ t: String, dazu: String = "", empfohlen: Bool = false, ganz: String = "") -> some View {
        antwortTaste(t, dazu: [empfohlen ? "Empfohlen" : "", dazu].filter { !$0.isEmpty }.joined(separator: ". "), ganz: ganz, skala: 0.98) { an in
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    mitSchild(empfohlen) { Text(t).font(antwortSchrift).foregroundColor(stil.akzent) }
                    if !dazu.isEmpty {
                        Text(verbatim: dazu).font(.footnote).foregroundColor(stil.leise)
                    }
                }
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                haken(an)
            }
        }
    }

    /// Nach der Wahl treten die übrigen Antworten zurück. Nur Deckkraft und Größe ändern sich, nie die Höhe.
    /// `ganz`: So stand eine Antwort mit Erklärung früher im Verlauf.
    private func antwortTaste<Inhalt: View>(_ t: String, dazu: String = "", ganz: String = "", skala: CGFloat, @ViewBuilder inhalt: (Bool) -> Inhalt) -> some View {
        let an = gewaehlt == t.lowercased() || (!ganz.isEmpty && gewaehlt == ganz.lowercased())
        let ansicht = inhalt(an)
        return Button { waehlen(t) } label: {
            ansicht
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: skala, blass: vorschau))
        .disabled(fertig)
        .opacity(fertig && !an ? 0.5 : 1)
        .animation(still ? nil : Bewegung.blende, value: fertig)
        .accessibilityLabel(Text(dazu.isEmpty ? t : t + ", " + dazu))
        .accessibilityAddTraits(an ? .isSelected : [])
    }

    /// Der Platz ist auch ohne Wahl vergeben, damit die Antwort danach nicht anders umbricht.
    private func haken(_ an: Bool) -> some View {
        Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundColor(stil.akzent)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .scaleEffect(an ? 1 : 0.4)
            .opacity(an ? 1 : 0)
            .animation(still ? nil : .spring(response: 0.35, dampingFraction: 0.55), value: an)
            .accessibilityHidden(true)
    }

    private func eigenesFeld(_ hinweis: String) -> some View {
        let eigene = eigeneAntwort
        return ZStack(alignment: .topLeading) {
            VStack(alignment: .trailing, spacing: 8) {
                TextField(hinweis.isEmpty ? "Eigene Antwort" : hinweis, text: eigenFeld)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(stil.fl2))
                    .submitLabel(.send)
                    .onSubmit { if !eigen.isEmpty { waehlen(eigen) } }
                Button { if !eigen.isEmpty { waehlen(eigen) } } label: {
                    Text("OK").font(antwortSchrift).foregroundColor(stil.akzent)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(Capsule().fill(stil.fl2))
                        .contentShape(Rectangle())
                }
                .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, blass: vorschau))
            }
            .disabled(fertig)
            .opacity(eigene != nil ? 0 : fertig ? 0.5 : 1)
            .accessibilityHidden(fertig)
            if let eigene { deineAntwort(eigene) }
        }
        .animation(still ? nil : Bewegung.blende, value: fertig)
    }

    // MARK: Bisherige Ansicht

    @ViewBuilder private var frage: some View {
        let t = teile
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: wahl.contains { ChatParser.zahl($0) != nil && $0.contains("€") } ? "eurosign.circle.fill" : "questionmark.circle.fill").foregroundColor(stil.akzent)
            Text(ChatParser.inline(t.first ?? "")).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).fixedSize(horizontal: false, vertical: true)
        }
        if jaNein {
            HStack(spacing: 8) { knopf(wahl[1], haupt: false); knopf(wahl[0], haupt: true) }
        } else if wahl.count > 4 || wahl.contains(where: { $0.contains(" – ") }) {
            VStack(spacing: 6) {
                ForEach(wahl, id: \.self) { o in
                    let tt = o.components(separatedBy: " – ")
                    let an = gewaehlt == tt[0].lowercased()
                    Button { waehlen(tt[0]) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tt[0]).font(.subheadline.weight(.semibold)).foregroundColor(stil.text)
                                if tt.count > 1 {
                                    Text(verbatim: tt.dropFirst().joined(separator: " – "))
                                        .font(.caption).foregroundColor(stil.leise)
                                }
                            }
                            Spacer()
                            Image(systemName: an ? "checkmark.circle.fill" : "chevron.right").foregroundColor(an ? stil.akzent : stil.leise)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(stil.fl2))
                    }
                    .buttonStyle(.plain)
                    .disabled(fertig)
                }
            }
        } else {
            FlussLayout(abstand: 8) {
                ForEach(wahl, id: \.self) { o in
                    let an = gewaehlt == o.lowercased()
                    Button { waehlen(o) } label: {
                        Text(o).font(.subheadline.weight(.medium)).foregroundColor(an ? stil.aufSende : stil.text)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Capsule().fill(an ? stil.sendefarbe : stil.fl2))
                    }
                    .buttonStyle(.plain)
                    .disabled(fertig)
                }
            }
        }
        if anzahl > 1, antwort == nil, let auswahl = eigeneAntwort { deineAntwort(auswahl) }
        if let e = eigenOpt, !fertig {
            HStack(spacing: 8) {
                TextField(String(e.dropFirst(6)).isEmpty ? "Eigene Antwort" : String(e.dropFirst(6)), text: eigenFeld)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(stil.fl2))
                    .submitLabel(.send)
                    .onSubmit { if !eigen.isEmpty { waehlen(eigen) } }
                Button("OK") { if !eigen.isEmpty { waehlen(eigen) } }.font(.subheadline.weight(.semibold)).foregroundColor(stil.akzent)
            }
        }
    }

    @ViewBuilder private var zahlung: some View {
        let t = teile
        VStack(alignment: .leading, spacing: 4) {
            Text((t.first ?? "") + " → " + (t.count > 1 ? t[1] : "")).font(.footnote).foregroundColor(stil.leise)
            Text(t.count > 2 ? t[2] : "").font(.title2.weight(.bold).monospacedDigit()).foregroundColor(stil.text)
            Text(t.count > 3 ? t[3] : "Soll ich das jetzt schicken?").font(.subheadline).foregroundColor(stil.text)
        }
        HStack(spacing: 8) { knopf("Nein", haupt: false); knopf("Ja, schicken", haupt: true) }
        if !fertig { Label("Tageslimit wird beim Senden geprüft", systemImage: "shield").font(.caption).foregroundColor(stil.leise) }
    }
}

// MARK: - Bilder im Vollbild (Entwurf C3)

struct VollbildAuswahl: Identifiable {
    let id = UUID()
    let pfade: [String]
    let start: Int
}

struct BildVollbild: View {
    let auswahl: VollbildAuswahl
    let aktionen: ChatAktionen
    let schliessen: () -> Void
    let stil: ChatStil?                           // nur im neuen Aussehen: Bedienung und Bilder blenden weich
    @Environment(\.dynamicTypeSize) private var schrift
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @State private var seite: Int
    @State private var versatz: CGFloat = 0
    @State private var gezoomt = false            // herangezoomt oder zwei Finger drauf: Ziehen verschiebt dann nur das Bild
    @GestureState private var zieht = false       // geht auch aus, wenn iOS den Zug abbricht (dann kommt kein onEnded)
    @State private var schliesst = false
    @State private var zoomZug: CGPoint?          // Zug, in dem gezoomt wurde: Er schließt auch nach dem Rauszoomen nichts mehr

    init(auswahl: VollbildAuswahl, aktionen: ChatAktionen, stil: ChatStil? = nil, schliessen: @escaping () -> Void) {
        self.auswahl = auswahl
        self.aktionen = aktionen
        self.stil = stil
        self.schliessen = schliessen
        // Auswahl und Aktionen müssen schon vor dem ersten Zeichnen zusammenpassen.
        _seite = State(initialValue: auswahl.start)
    }

    private var neu: Bool { stil?.neu == true }
    private var still: Bool { systemRuhe || stil?.wenigBewegung == true }
    private var blende: Animation? {
        if !neu { return Animation.easeOut(duration: 0.15) }
        return still ? nil : Bewegung.blende
    }

    var body: some View {
        ZStack {
            Color.black.opacity(1.0 - min(0.6, Double(abs(versatz)) / 500.0)).ignoresSafeArea()
            TabView(selection: $seite) {
                ForEach(Array(auswahl.pfade.enumerated()), id: \.offset) { i, p in
                    ZoomBild(url: HubaiAPI.bildURL(p), aktiv: i == seite, weich: neu && !still, zoom: { if i == seite && gezoomt != $0 { gezoomt = $0 } }).tag(i).ignoresSafeArea()
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .offset(y: versatz)
            .simultaneousGesture(DragGesture(minimumDistance: 20)
                .updating($zieht) { _, an, _ in an = true }
                .onChanged { v in
                    if gezoomt { zoomZug = v.startLocation }
                    guard zoomZug != v.startLocation else { return }
                    if abs(v.translation.height) > abs(v.translation.width) { versatz = v.translation.height }
                }
                .onEnded { v in
                    let nurZoom = gezoomt || zoomZug == v.startLocation
                    zoomZug = nil
                    if !nurZoom && abs(v.translation.height) > 130 && abs(v.translation.height) > abs(v.translation.width) { schliesst = true; schliessen() }
                    else { zuruecksetzen() }
                })
            .onChange(of: gezoomt) { if $0 { zuruecksetzen() } }
            .onChange(of: zieht) { if !$0 && !schliesst { zuruecksetzen() } }
            .onChange(of: seite) { _ in gezoomt = false }
            if auswahl.pfade.indices.contains(seite) {
                bedienung.modifier(Einblenden(aktiv: neu, ruhig: still))
            } else {
                schliessenKnopf
            }
        }
        .statusBarHidden(true)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, schliessen)
    }

    private func zuruecksetzen() {
        guard versatz != 0 else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { versatz = 0 }
    }

    private var bedienung: some View {
        let p = auswahl.pfade[seite]
        return VStack(spacing: 0) {
            HStack {
                schliessenKnopf
                Spacer(minLength: 0)
                if auswahl.pfade.count > 1 {
                    Text("\(seite + 1) / \(auswahl.pfade.count)")
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.55).frame(maxHeight: 36)
                        .foregroundColor(.white).padding(.horizontal, 12).padding(.vertical, 4)
                        .background(.black.opacity(0.72), in: Capsule())
                        .accessibilityLabel("Bild \(seite + 1) von \(auswahl.pfade.count)")
                }
                Spacer(minLength: 0)
                Menu { BildMenue(pfad: p, aktionen: aktionen) } label: { rund("ellipsis") }
                    .accessibilityLabel("Bildaktionen")
            }
            .padding(.horizontal, 16)
            Spacer()
            VStack(spacing: 8) {
                Text(DateiHelfer.name(p))
                    .font(.caption).foregroundColor(.white).lineLimit(1).truncationMode(.middle).padding(.horizontal, 12)
                if (2...10).contains(auswahl.pfade.count) {
                    HStack(spacing: 6) {
                        ForEach(auswahl.pfade.indices, id: \.self) { i in
                            Circle().fill(i == seite ? Color.white : Color.white.opacity(0.35)).frame(width: 7, height: 7)
                        }
                    }.accessibilityHidden(true)
                }
                HStack(spacing: 4) {
                    leistenKnopf("square.and.arrow.up", "Teilen") { aktionen.teilen(HubaiAPI.dateiURL(p), (p as NSString).lastPathComponent) }
                    leistenKnopf("square.and.arrow.down", "Sichern") { Task { await DateiHelfer.inFotos(HubaiAPI.bildURL(p), melden: aktionen.melden) } }
                    leistenKnopf("bubble.left", "Hubai fragen") { schliessen(); aktionen.fragen(p) }
                    leistenKnopf("folder", "Ordner") { schliessen(); aktionen.gehe(["b": "dateien", "ordner": (p as NSString).deletingLastPathComponent]) }
                }
            }
            .padding(.vertical, 8).padding(.horizontal, 4)
            .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 8).padding(.bottom, 6)
        }
        .opacity(abs(versatz) > 20 ? 0 : 1)
        // Genau an der Schwelle blenden, sonst springt die Bedienung beim Ziehen weg.
        .animation(blende, value: neu ? abs(versatz) > 20 : versatz == 0)
    }

    private var schliessenKnopf: some View {
        Button(action: schliessen) { rund("xmark") }
            .accessibilityLabel("Vollbild schließen")
    }
    private func rund(_ s: String) -> some View {
        Image(systemName: s).font(.system(size: 16, weight: .bold)).foregroundColor(.white)
            .frame(width: 36, height: 36).background(.black.opacity(0.72), in: Circle())
            .frame(width: 44, height: 44).contentShape(Rectangle())
    }
    private func leistenKnopf(_ s: String, _ t: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            VStack(spacing: 5) {
                Image(systemName: s).font(.system(size: 20))
                if !schrift.isAccessibilitySize { Text(t).font(.caption2).lineLimit(2) }
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(Text(t))
        .accessibilityShowsLargeContentViewer { Label(t, systemImage: s) }
    }
}

/// Bild zum Zoomen mit zwei Fingern (doppelt tippen = Zoom an/aus). Wie in der Fotos-App: Das Bild bleibt mittig,
/// herangezogen lässt es sich bis an seinen Rand verschieben, und nach dem Weiterblättern steht es wieder ganz da.
struct ZoomBild: UIViewRepresentable {
    let url: URL?
    var lokal: UIImage? = nil
    var aktiv = true
    var weich = false                       // frisch geladenes Bild einblenden
    var zoom: (Bool) -> Void = { _ in }     // herangezoomt oder gerade mit zwei Fingern dran
    func makeCoordinator() -> Helfer { Helfer() }
    func makeUIView(context: Context) -> UIScrollView {
        let s = UIScrollView()
        s.delegate = context.coordinator
        s.minimumZoomScale = 1
        s.maximumZoomScale = 5
        s.showsHorizontalScrollIndicator = false
        s.showsVerticalScrollIndicator = false
        s.backgroundColor = .clear
        s.contentInsetAdjustmentBehavior = .never
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFit
        iv.isUserInteractionEnabled = true
        s.addSubview(iv)
        context.coordinator.bild = iv
        let d = UITapGestureRecognizer(target: context.coordinator, action: #selector(Helfer.doppelt(_:)))
        d.numberOfTapsRequired = 2
        s.addGestureRecognizer(d)
        let c = context.coordinator
        if let lokal { iv.image = lokal }
        else if let url {
            if let b = BildLader.shared.sofort(url) { iv.image = b } else { c.laden(url, in: s, weich: weich) }
        }
        return s
    }
    static func dismantleUIView(_ s: UIScrollView, coordinator: Helfer) { coordinator.abruf?.cancel() }
    func updateUIView(_ s: UIScrollView, context: Context) {
        let c = context.coordinator
        c.zoom = zoom
        c.aktiv = aktiv
        DispatchQueue.main.async {
            c.anpassen(s)
            if c.aktiv { c.nachmelden() }
        }
        // Erst wenn es sicher aus dem Bild ist, sonst schnappt es beim Weiterblättern sichtbar zurück.
        if !aktiv && s.zoomScale != 1 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { if !c.aktiv { s.zoomScale = 1; c.anpassen(s) } }
        }
    }
    final class Helfer: NSObject, UIScrollViewDelegate {
        weak var bild: UIImageView?
        var zoom: (Bool) -> Void = { _ in }
        var aktiv = true
        private var gemeldet = false
        var abruf: Task<Void, Never>?

        /// Bis das Bild da ist, dreht sich ein Kreis. Hakt das Netz, steht es darunter, statt dass alles schwarz bleibt.
        @MainActor
        func laden(_ url: URL, in s: UIScrollView, weich: Bool) {
            let kreis = UIActivityIndicatorView(style: .large)
            kreis.color = .white
            kreis.startAnimating()
            let hinweis = UILabel()
            hinweis.font = .preferredFont(forTextStyle: .subheadline)
            hinweis.adjustsFontForContentSizeCategory = true
            hinweis.textColor = .white
            hinweis.textAlignment = .center
            hinweis.numberOfLines = 0
            let warten = UIStackView(arrangedSubviews: [kreis, hinweis])
            warten.axis = .vertical
            warten.spacing = 14
            warten.isUserInteractionEnabled = false
            warten.translatesAutoresizingMaskIntoConstraints = false
            s.addSubview(warten)
            NSLayoutConstraint.activate([
                warten.centerXAnchor.constraint(equalTo: s.frameLayoutGuide.centerXAnchor),
                warten.centerYAnchor.constraint(equalTo: s.frameLayoutGuide.centerYAnchor),
                warten.widthAnchor.constraint(equalTo: s.frameLayoutGuide.widthAnchor, constant: -64),
            ])
            abruf = Task { [weak self, weak s] in
                let b = await BildLader.shared.geduldig(url) { gibtAuf in
                    hinweis.text = gibtAuf ? "Das Bild lädt nicht. Öffne es später noch einmal." : "Schwache Verbindung. Das Bild lädt noch."
                    if gibtAuf { kreis.stopAnimating() }
                }
                guard let b, let self, let s, let iv = self.bild else { return }
                warten.removeFromSuperview()
                iv.image = b
                s.zoomScale = 1
                self.anpassen(s)
                guard weich else { return }
                iv.alpha = 0
                UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) { iv.alpha = 1 }
            }
        }
        func viewForZooming(in s: UIScrollView) -> UIView? { bild }
        func scrollViewWillBeginZooming(_ s: UIScrollView, with view: UIView?) { melden(true) }
        func scrollViewDidZoom(_ s: UIScrollView) { mittig(s); melden(s.isZooming || s.zoomScale > 1.01) }
        func scrollViewDidEndZooming(_ s: UIScrollView, with view: UIView?, atScale scale: CGFloat) { melden(scale > 1.01) }
        private func melden(_ an: Bool) {
            guard an != gemeldet else { return }
            gemeldet = an
            zoom(an)
        }
        /// Beim Blättern gemeldeter Zoom ging noch an die vorige Seite: noch einmal sagen, sobald diese dran ist.
        func nachmelden() { zoom(gemeldet) }
        /// Bild auf die Fläche einpassen: Es ist genau so groß wie das Sichtbare, damit beim Verschieben kein Leerraum dazugehört.
        func anpassen(_ s: UIScrollView) {
            guard let iv = bild, s.zoomScale == 1, !s.isZooming else { return }
            let platz = s.bounds.size
            var groesse = platz
            if let b = iv.image?.size, b.width > 0, b.height > 0 {
                let f = min(platz.width / b.width, platz.height / b.height)
                groesse = CGSize(width: min(platz.width, b.width * f), height: min(platz.height, b.height * f)) // Rundung darf nichts scrollbar machen
            }
            iv.frame = CGRect(origin: .zero, size: groesse)
            s.contentSize = groesse
            mittig(s)
        }
        private func mittig(_ s: UIScrollView) {
            bild?.center = CGPoint(x: max(s.contentSize.width, s.bounds.width) / 2, y: max(s.contentSize.height, s.bounds.height) / 2)
        }
        @objc func doppelt(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? UIScrollView else { return }
            if s.zoomScale > 1 { s.setZoomScale(1, animated: true) }
            else { let p = g.location(in: bild); s.zoom(to: CGRect(x: p.x - 60, y: p.y - 60, width: 120, height: 120), animated: true) }
        }
    }
}

// MARK: - Vorlesen (Entwurf H5)

/// Vorlesen. Seit 10.12. (Antonius: Stimme der Handy-App verbessern) auf Wunsch mit einer Stimme von hubai:
/// Der Text geht Satz für Satz an /z/sprechen, der Ton kommt zurück und wird hier abgespielt. Die Wahl trifft er in der App
/// (KIs & Regeln, Vorlese-Stimme). Ohne Netz, bei einem Fehler oder mit der Wahl „iPhone-Stimme“ spricht das iPhone selbst.
final class Vorleser: NSObject, ObservableObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    static let shared = Vorleser()
    private let synth = AVSpeechSynthesizer()
    @Published var aktiv: String?          // id der Nachricht, die gerade gelesen wird
    @Published var fortschritt: Double = 0
    @Published var pausiert = false
    @Published var tempo: Double = 1.0     // 1.0 / 1.25 / 1.5
    private var laenge = 1
    private var fertig: (() -> Void)?
    // Stimme von hubai
    private var spieler: AVAudioPlayer?
    private var stuecke: [String] = []     // der Text in Sätzen; leer = das iPhone spricht
    private var toene: [Int: Data] = [:]   // schon geholter Ton je Satz
    private var holt: Set<Int> = []
    private var stelle = 0                 // Satz, der gerade dran ist
    private var lauf = 0                   // zählt die Vorlese-Läufe: Antworten zu einem alten Lauf werden verworfen
    // Sprachmodus (Antonius 10.12.: so gut wie bei Claude und im Auto): schon vorlesen, während Hubai noch schreibt
    var fremdeSitzung = false              // das Mikrofon läuft mit: Die Ton-Sitzung gehört dann der Aufnahme
    private(set) var gesagt = ""           // alles, was in diesem Lauf zum Lesen eingereiht wurde (Echo erkennen beim Mithören)
    private var strom = false              // der Text wächst noch
    private var endeDa = true              // der ganze Text ist da
    private var stromText: [Character] = []   // bisheriger Text des laufenden Abschnitts
    private var stromWeg = 0               // so viele Zeichen davon sind schon eingereiht
    private var iphoneModus = false        // das iPhone spricht (keine Stimme von hubai gewählt oder hubai antwortet nicht)
    private var iphoneSaetze: Set<ObjectIdentifier> = []

    override init() {
        super.init()
        synth.delegate = self
        tempo = UserDefaults.standard.double(forKey: "vorleseTempo") == 0 ? 1.0 : UserDefaults.standard.double(forKey: "vorleseTempo")
        wahlAbgleichen()
    }

    /// Beste deutsche Stimme auf dem iPhone (Premium vor Erweitert vor Standard)
    static var stimme: AVSpeechSynthesisVoice? {
        let de = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("de") }
        return de.max { a, b in a.quality.rawValue < b.quality.rawValue } ?? AVSpeechSynthesisVoice(language: "de-DE")
    }
    /// Gewählte Stimme von hubai; nil = iPhone-Stimme. Die Seite meldet die Wahl (Brücke „stimme“), dazu gleicht die App sie selbst ab.
    static var hubaiWahl: String? {
        let w = UserDefaults.standard.string(forKey: "stimmeWahl") ?? "iphone"
        return w.isEmpty || w == "iphone" ? nil : w
    }
    static func wahlMerken(_ w: String?) { UserDefaults.standard.set(w ?? "iphone", forKey: "stimmeWahl") }
    func wahlAbgleichen() {
        Task {
            guard let j = try? await HubaiAPI.post("stimmen", [:]), let w = j["wahl"] as? String else { return }
            Vorleser.wahlMerken(w)
            if let u = j["unterbrechen"] as? Bool { UserDefaults.standard.set(u, forKey: "sprachUnterbrechen") }
        }
    }

    func lesen(_ text: String, id: String, fertig: (() -> Void)? = nil) {
        if aktiv == id {
            // In der Pause darf das Weckwort wieder zuhören
            if pausiert { sitzungAn() } else { weckPause = false }
            if !stuecke.isEmpty {
                if pausiert { pausiert = false; if let p = spieler { p.play() } else { spielen() } } else { pausiert = true; spieler?.pause() }
            } else if synth.isPaused { synth.continueSpeaking(); pausiert = false } else { synth.pauseSpeaking(at: .word); pausiert = true }
            return
        }
        stopp()
        let t = ChatParser.klartext(text)
        guard !t.isEmpty else { fertig?(); return }
        sitzungAn()
        aktiv = id; fortschritt = 0; pausiert = false
        self.fertig = fertig
        gesagt = t
        guard let s = Self.hubaiWahl else { iphoneModus = true; iphoneSatz(t); return }
        iphoneModus = false
        lauf += 1
        stuecke = Self.saetze(t); stelle = 0; toene = [:]; holt = []
        laenge = max(1, stuecke.reduce(0) { $0 + $1.count })
        holen(0, stimme: s); holen(1, stimme: s)
        // Kommt der erste Ton nicht in 6 s, spricht das iPhone
        let l = lauf
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let v = self, v.lauf == l, v.stelle == 0, v.spieler == nil, v.aktiv != nil, !v.pausiert else { return }
            v.aufIphone()
        }
        wahlAbgleichen()
    }
    /// Das Weckwort nähme der Stimme sonst den Ton weg und hörte Hubai selbst. Danach hört es wieder zu.
    private var weckPause = false {
        didSet {
            guard weckPause != oldValue else { return }
            if weckPause { Weckwort.shared.pause() } else { Weckwort.shared.weiter() }
        }
    }
    var haeltTon: Bool { weckPause }
    private func sitzungAn() {
        guard !fremdeSitzung else { return }
        weckPause = true
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    private func sitzungAus() {
        defer { weckPause = false }
        guard !fremdeSitzung else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    /// Ein Stück mit der Stimme des iPhones sprechen (mehrere reihen sich hintereinander ein)
    private func iphoneSatz(_ t: String) {
        let u = AVSpeechUtterance(string: t)
        u.voice = Self.stimme
        u.rate = Float(Double(AVSpeechUtteranceDefaultSpeechRate) * (0.98 + (tempo - 1) * 0.55))
        u.preUtteranceDelay = iphoneSaetze.isEmpty ? 0.05 : 0
        if !strom { laenge = max(1, (t as NSString).length) }
        iphoneSaetze.insert(ObjectIdentifier(u))
        synth.speak(u)
    }
    func stopp() {
        fertig = nil
        hubaiAus()
        iphoneSaetze = []
        if synth.isSpeaking || synth.isPaused { synth.stopSpeaking(at: .immediate) }
        aktiv = nil; fortschritt = 0; pausiert = false
        strom = false; endeDa = true; stromText = []; stromWeg = 0
        weckPause = false
    }

    // MARK: Mitlesen im Sprachmodus

    /// Vorlesen, während Hubai noch schreibt. Jedes Mal den ganzen bisherigen Text geben, beim letzten Mal mit `ende`.
    /// Gelesen wird Satz für Satz, sobald ein Satz fertig geschrieben ist. Fängt Hubai neu an (erst „Ich sehe nach“, dann die Antwort),
    /// wird der alte Rest noch gelesen und der neue Text von vorn. `fertig` kommt, wenn alles gesprochen ist.
    func mitlesen(_ text: String, id: String, ende: Bool, fertig: (() -> Void)? = nil) {
        // Eine Karte, die Hubai gerade erst anfängt zu schreiben („[[frage:…“), wird nicht mitgelesen
        var roh = text
        if !ende, let auf = roh.range(of: "[[", options: .backwards), roh.range(of: "]]", range: auf.upperBound..<roh.endIndex) == nil {
            roh = String(roh[..<auf.lowerBound])
        }
        let t = Array(ChatParser.klartext(roh).drop(while: { $0 == " " || $0 == "\n" }))
        if aktiv != id || !strom {
            if t.isEmpty { if ende { fertig?() }; return }
            stopp()
            sitzungAn()
            aktiv = id; fortschritt = 0; pausiert = false
            strom = true; endeDa = false; stromText = []; stromWeg = 0; gesagt = ""
            lauf += 1
            stuecke = []; stelle = 0; toene = [:]; holt = []; laenge = 1
            iphoneModus = Self.hubaiWahl == nil
            if !iphoneModus { wahlAbgleichen() }
        }
        if let f = fertig { self.fertig = f }
        if t.isEmpty && !ende {
            // Hubai sieht gerade etwas nach: den angefangenen Satz noch lesen
            einreihen(String(stromText.dropFirst(stromWeg)))
            stromWeg = stromText.count
            return
        }
        if let j = Self.fortsetzung(alt: stromText, bis: stromWeg, neu: t) {
            stromWeg = j
        } else {
            // neuer Abschnitt: den alten Rest noch lesen, dann von vorn
            einreihen(String(stromText.dropFirst(stromWeg)))
            stromWeg = 0
        }
        stromText = t
        let bis = ende ? t.count : (Self.satzende(t, ab: stromWeg) ?? stromWeg)
        if bis > stromWeg { einreihen(String(t[stromWeg..<bis])); stromWeg = bis }
        guard ende else { return }
        endeDa = true
        if iphoneModus { if iphoneSaetze.isEmpty { allesGelesen() } }
        else if spieler == nil && stelle >= stuecke.count { allesGelesen() }
    }
    /// Wo im neuen Text endet, was vom alten schon eingereiht ist? Verglichen werden nur Buchstaben und Ziffern, weil sich
    /// Leerzeichen und Formatierung beim Schreiben noch ändern. nil = der neue Text ist ein anderer Abschnitt.
    static func fortsetzung(alt: [Character], bis: Int, neu: [Character]) -> Int? {
        func zaehlt(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        var j = 0
        for i in 0..<min(bis, alt.count) where zaehlt(alt[i]) {
            while j < neu.count, !zaehlt(neu[j]) { j += 1 }
            guard j < neu.count, neu[j] == alt[i] else { return nil }
            j += 1
        }
        while j < neu.count, !zaehlt(neu[j]) { j += 1 }
        return j
    }
    /// Stelle hinter dem letzten fertig geschriebenen Satz ab `ab` (nil, wenn noch keiner fertig ist)
    static func satzende(_ z: [Character], ab: Int) -> Int? {
        var i = z.count - 2   // dem Satzzeichen muss schon etwas folgen, sonst kann der Satz noch weitergehen
        while i >= ab && i >= 0 {
            let c = z[i]
            if c == "\n" { return i + 1 }
            if (c == "." || c == "!" || c == "?" || c == "…" || c == ":") && (z[i + 1] == " " || z[i + 1] == "\n") {
                let davor: Character = i >= 1 ? z[i - 1] : " "
                let zweiDavor: Character = i >= 2 ? z[i - 2] : " "
                let abkuerzung = c == "." && (davor.isNumber || zweiDavor == " " || zweiDavor == ".")
                if !abkuerzung { return i + 1 }
            }
            i -= 1
        }
        return nil
    }
    /// Fertige Sätze hinten anhängen und loslesen
    private func einreihen(_ s: String) {
        let teile = Self.saetze(s)
        guard !teile.isEmpty, aktiv != nil else { return }
        gesagt += " " + teile.joined(separator: " ")
        laenge += teile.reduce(0) { $0 + $1.count }
        if iphoneModus { for t in teile { iphoneSatz(t) }; return }
        let erster = stuecke.isEmpty && stelle == 0
        stuecke.append(contentsOf: teile)
        guard let st = Self.hubaiWahl else { return aufIphone() }
        if spieler == nil && !pausiert { spielen() }
        holen(stelle + 1, stimme: st); holen(stelle + 2, stimme: st)
        guard erster else { return }
        // Kommt der erste Ton nicht in 6 s, spricht das iPhone
        let l = lauf
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let v = self, v.lauf == l, v.stelle == 0, v.spieler == nil, v.aktiv != nil, !v.pausiert else { return }
            v.aufIphone()
        }
    }
    func tempoWechseln() {
        tempo = tempo >= 1.5 ? 1.0 : tempo + 0.25
        UserDefaults.standard.set(tempo, forKey: "vorleseTempo")
        spieler?.rate = Float(tempo)
    }

    // MARK: Stimme von hubai

    /// Text in Stücke zum Vorlesen teilen: an Satzenden, lange Sätze an einem Komma oder Leerzeichen. Abkürzungen („z. B.“) und
    /// Zahlen mit Punkt („am 10. Dezember“) trennen nicht. Kurze Sätze kommen zusammen, nur der erste bleibt kurz, damit es schnell losgeht.
    static func saetze(_ t: String) -> [String] {
        let z = Array(t)
        var roh: [String] = []
        var akt = ""
        // Swift zählt sonst für jedes Zeichen das gesamte bisherige Wort erneut.
        var anzahl = 0
        for i in 0..<z.count {
            let c = z[i]
            akt.append(c)
            anzahl += 1
            let danach: Character = i + 1 < z.count ? z[i + 1] : " "
            let davor: Character = i >= 1 ? z[i - 1] : " "
            let zweiDavor: Character = i >= 2 ? z[i - 2] : " "
            let abkuerzung = c == "." && (davor.isNumber || zweiDavor == " " || zweiDavor == ".")
            let satzende = (c == "." || c == "!" || c == "?" || c == "…" || c == ":") && (danach == " " || danach == "\n") && anzahl >= 30 && !abkuerzung
            let zeile = c == "\n" && anzahl >= 12
            let lang = anzahl >= 240 && (c == " " || c == ",")
            if satzende || zeile || lang {
                let s = akt.trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { roh.append(s) }
                akt = ""
                anzahl = 0
            }
        }
        let rest = akt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { roh.append(rest) }
        var aus: [String] = []
        for s in roh {
            if aus.count > 1, let l = aus.last, l.count + s.count < 220 { aus[aus.count - 1] = l + " " + s } else { aus.append(s) }
        }
        return aus
    }
    private func holen(_ i: Int, stimme: String) {
        guard i < stuecke.count, toene[i] == nil, !holt.contains(i) else { return }
        holt.insert(i)
        let l = lauf
        let text = stuecke[i]
        Task {
            let d = await HubaiAPI.sprechen(text, stimme: stimme)
            DispatchQueue.main.async {
                guard self.lauf == l else { return }
                self.holt.remove(i)
                if let d = d {
                    self.toene[i] = d
                    if i == self.stelle && self.spieler == nil { self.spielen() }
                } else if i == self.stelle && self.spieler == nil && !self.pausiert {
                    self.aufIphone()   // dieser Satz kam nicht: ab hier liest das iPhone
                }
            }
        }
    }
    private func spielen() {
        guard aktiv != nil, !pausiert, spieler == nil, !stuecke.isEmpty else { return }
        guard stelle < stuecke.count else { if endeDa { allesGelesen() }; return }
        guard let s = Self.hubaiWahl else { return aufIphone() }
        guard let d = toene[stelle] else { holen(stelle, stimme: s); return }
        guard let p = try? AVAudioPlayer(data: d) else { return aufIphone() }
        toene[stelle] = nil
        p.delegate = self
        p.enableRate = true
        p.rate = Float(tempo)
        spieler = p
        if !p.play() { spieler = nil; return aufIphone() }
        holen(stelle + 1, stimme: s); holen(stelle + 2, stimme: s)
    }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async {
            guard player === self.spieler else { return }
            self.spieler = nil
            self.stelle += 1
            let gelesen = self.stuecke.prefix(self.stelle).reduce(0) { $0 + $1.count }
            self.fortschritt = min(1, Double(gelesen) / Double(self.laenge))
            if self.stelle < self.stuecke.count { self.spielen() } else if self.endeDa { self.allesGelesen() }
        }
    }
    /// hubai antwortet nicht (mehr): Den Rest liest das iPhone mit seiner Stimme
    private func aufIphone() {
        let rest = stuecke.dropFirst(stelle).joined(separator: " ")
        hubaiAus()
        guard aktiv != nil else { return }
        iphoneModus = true
        if !rest.isEmpty { fortschritt = 0; iphoneSatz(rest) } else if endeDa { allesGelesen() }
    }
    private func hubaiAus() {
        lauf += 1
        if let p = spieler { p.delegate = nil; p.stop() }
        spieler = nil
        stuecke = []; toene = [:]; holt = []; stelle = 0
    }
    private func allesGelesen() {
        hubaiAus()
        let f = fertig; fertig = nil
        aktiv = nil; fortschritt = 0; pausiert = false
        iphoneSaetze = []; strom = false; endeDa = true; stromText = []; stromWeg = 0
        sitzungAus()
        f?()
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, willSpeakRangeOfSpeechString r: NSRange, utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.fortschritt = Double(r.location + r.length) / Double(self.laenge) }
    }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        DispatchQueue.main.async {
            // Nur Sätze aus dem laufenden Vorlesen zählen; fertig ist es erst, wenn alle gesprochen sind und kein Text mehr kommt
            guard self.iphoneSaetze.remove(ObjectIdentifier(u)) != nil, self.iphoneSaetze.isEmpty, self.endeDa, self.aktiv != nil else { return }
            self.allesGelesen()
        }
    }
}

/// Wiedergabe-Leiste unter einer Antwort, solange vorgelesen wird
struct VorleseLeiste: View {
    @ObservedObject var v = Vorleser.shared
    let stil: ChatStil
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @State private var geht = false

    /// Der Ton hält an (iPhone-Stimme am Wortende), dann blendet die Leiste aus. Erst danach fällt ihr Platz weg.
    private func beenden() {
        guard stil.neu, !stil.wenigBewegung, !systemRuhe, let id = v.aktiv, !geht else { return v.stopp() }
        if !v.pausiert { v.lesen("", id: id) }
        withAnimation(Bewegung.blende) { geht = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if v.aktiv == id { v.stopp() } }
    }

    var body: some View {
        // Neues Aussehen: jede Taste hat 44 Punkte. Der Platz dafür kommt aus den bisherigen Abständen.
        let flaeche: CGFloat? = stil.neu ? 44 : nil
        let tempo = String(format: "%g", v.tempo).replacingOccurrences(of: ".", with: ",")
        HStack(spacing: stil.neu ? 0 : 10) {
            Button { if let a = v.aktiv { v.lesen("", id: a) } } label: {
                Image(systemName: v.pausiert && !geht ? "play.fill" : "pause.fill").font(.system(size: 12, weight: .bold)).foregroundColor(stil.aufSende)
                    .frame(width: 30, height: 30).background(Circle().fill(stil.sendefarbe))
                    .frame(width: flaeche, height: flaeche).contentShape(Rectangle())
            }
            .accessibilityLabel(v.pausiert ? "Weiterlesen" : "Pause")
            .accessibilityValue("\(Int(min(max(v.fortschritt, 0), 1) * 100)) Prozent gelesen")
            HStack(spacing: 2) {
                ForEach(0..<18, id: \.self) { i in
                    let h: [CGFloat] = [6, 12, 18, 10, 14, 8, 16, 12, 6, 14, 9, 16, 7, 12, 18, 9, 13, 6]
                    Capsule().fill(Double(i) / 18 < v.fortschritt ? stil.akzent : stil.leise.opacity(0.35)).frame(width: 3, height: h[i])
                }
            }
            .accessibilityHidden(true)
            Button { v.tempoWechseln() } label: {
                Text(tempo + "×").font(.caption.weight(.semibold).monospacedDigit()).foregroundColor(stil.leise)
                    .fixedSize()
                    .frame(minWidth: flaeche, minHeight: flaeche).contentShape(Rectangle())
            }
            .accessibilityLabel("Tempo")
            .accessibilityValue(tempo + "-fach")
            .accessibilityHint("Wechselt das Tempo")
            Button(action: beenden) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundColor(stil.leise)
                    .frame(minWidth: flaeche, minHeight: flaeche).contentShape(Rectangle())
            }
            .accessibilityLabel("Vorlesen beenden")
        }
        .padding(.leading, stil.neu ? 0 : 6).padding(.trailing, stil.neu ? 0 : 12).padding(.vertical, stil.neu ? 0 : 6)
        .allowsHitTesting(!geht)
        .background(Capsule().fill(stil.fl))
        .overlay(Capsule().stroke(stil.rand, lineWidth: 0.5))
        .opacity(geht ? 0 : 1)
        // Beim Zurückscrollen mitten im Vorlesen steht die Leiste sofort da.
        .modifier(Einblenden(aktiv: stil.neu && v.fortschritt == 0 && !v.pausiert, ruhig: stil.wenigBewegung))
    }
}

// MARK: - Text auswählen (wie in Claude: lange drücken → Text auswählen)

struct TextAuswahl: View {
    let text: String
    let schliessen: () -> Void
    var body: some View {
        NavigationView {
            AuswahlText(text: text)
                .navigationTitle("Text auswählen")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig", action: schliessen) } }
        }
    }
}

struct AuswahlText: UIViewRepresentable {
    let text: String
    func makeUIView(context: Context) -> UITextView {
        let t = UITextView()
        t.isEditable = false
        t.isSelectable = true
        t.backgroundColor = .clear
        t.font = .preferredFont(forTextStyle: .body)
        t.textContainerInset = UIEdgeInsets(top: 16, left: 14, bottom: 30, right: 14)
        t.text = text
        t.dataDetectorTypes = [.link]
        return t
    }
    func updateUIView(_ t: UITextView, context: Context) {}
}
