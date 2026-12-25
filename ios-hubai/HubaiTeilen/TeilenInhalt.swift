import Foundation

/// Als was ein geteilter Eintrag zu Hubai kommt. Hängt nur an den Typen, die die andere App nennt.
enum TeilenArt: Equatable {
    case uebergehen         // nur Angaben für eine Vorschau
    case bild(String)       // Foto, geht als JPEG
    case datei(String?)     // Typ, mit dem iOS die Datei herausgibt. nil: nur ihr Ort ist bekannt
    case link, text
    case ordner, unbekannt

    /// ist(typ, oberart): gehört „public.jpeg“ zu „public.image“?
    static func aus(_ typen: [String], name: String?, ist: (String, String) -> Bool) -> TeilenArt {
        if TeilenPruefung.nurMetadaten(typen, name: name) { return .uebergehen }
        func erster(_ arten: [String]) -> String? { typen.first { t in arten.contains { ist(t, $0) } } }
        if erster(["public.folder"]) != nil { return .ordner }
        if let t = erster(["com.compuserve.gif"]) { return .datei(t) } // als JPEG stünde es still
        if let t = erster(["public.image"]) { return .bild(t) }
        let genau = typen.first { t in
            !ist(t, "public.url") && t != "com.apple.property-list" && t != "com.apple.linkpresentation.metadata" &&
                ["public.data", "public.content", "com.apple.package"].contains { ist(t, $0) }
        }
        // Eine Textdatei ist eine Datei. Text ohne Datei dahinter steht im Eingabefeld.
        if typen.contains("public.file-url") { return .datei(genau) }
        if let t = erster(["public.audiovisual-content", "com.adobe.pdf", "public.archive"]) { return .datei(t) }
        if erster(["public.url"]) != nil { return .link }
        if erster(["public.plain-text"]) != nil { return .text }
        return genau.map { .datei($0) } ?? .unbekannt
    }
}

/// Was in einer Übergabe an Texten und Links steckt, in der Reihenfolge der Auswahl
struct TeilenText {
    static let imFeld = 3000   // Längeres liest sich im Eingabefeld nicht mehr, es geht als Textdatei
    private var texte: [String] = []
    private var links: [String] = []

    /// Viele Apps nennen denselben Text zweimal, einmal als Begleittext.
    mutating func text(_ t: String) {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if !s.isEmpty, !texte.contains(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == s }) { texte.append(t) }
    }
    mutating func link(_ u: URL) {
        if !links.contains(u.absoluteString) { links.append(u.absoluteString) }
    }

    /// Ein Link steht für sich. Kommt er schon im Text vor, reicht der Text.
    var fertig: (text: String, link: String) {
        var worte = texte, offen = links
        // Nur ein Link als Text geteilt (YouTube, Instagram)
        worte.removeAll { t in
            let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.contains(where: \.isWhitespace), let u = URL(string: s), TeilenPruefung.webLink(u) else { return false }
            if !offen.contains(u.absoluteString) { offen.append(u.absoluteString) }
            return true
        }
        let text = worte.joined(separator: "\n")
        offen.removeAll { text.contains($0) }
        guard let erster = offen.first else { return (text, "") }
        return (([text] + offen.dropFirst()).filter { !$0.isEmpty }.joined(separator: "\n"), erster)
    }
}

enum TeilenName {
    /// Ein Name, den hubai annimmt. Die Endung bleibt immer dran, daran erkennt Hubai, was es ist.
    static func sauber(_ vorschlag: String?, datei: String, endung: String?, ersatz: String) -> String {
        let vomSystem = NSString(string: datei).pathExtension
        let ext = kurz(saubern(vomSystem.isEmpty ? endung ?? "" : vomSystem), 12)
        var name = saubern(vorschlag ?? "")
        if name.isEmpty { name = saubern(datei) }
        if !ext.isEmpty, name.lowercased().hasSuffix("." + ext.lowercased()) { name = String(name.dropLast(ext.count + 1)) }
        name = saubern(kurz(name, 90))
        if name.isEmpty { name = ersatz }
        return ext.isEmpty ? name : name + "." + ext
    }
    /// Nur ganze Zeichen. hubai zählt anders als Swift, dort sind manche Emojis allein elf Zeichen lang.
    private static func kurz(_ t: String, _ laenge: Int) -> String {
        var aus = ""
        for z in t {
            guard aus.utf16.count + z.utf16.count <= laenge, aus.utf8.count + z.utf8.count <= laenge * 2 else { break }
            aus.append(z)
        }
        return aus
    }
    private static func saubern(_ t: String) -> String {
        // Das Zeichen, das Emojis zusammenhält, zählt für iOS auch als Steuerzeichen.
        let verboten = CharacterSet(charactersIn: "<>:\"|?*/\\").union(CharacterSet.controlCharacters.subtracting(CharacterSet(charactersIn: "\u{200D}")))
        let s = t.precomposedStringWithCanonicalMapping.components(separatedBy: verboten).joined(separator: "-")
        return s.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines))
    }
}
