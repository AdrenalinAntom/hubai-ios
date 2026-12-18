import Foundation

/// Die Reihenfolge kommt aus der Auswahl. Die Ladezeiten der Anbieter
/// entscheiden weder über die Bildnummern noch über die Reihenfolge im Text.
struct TeilenInhalt {
    private var texte: [String?] = []
    private var bilder: [Data?] = []

    mutating func begleittext(_ text: String?) {
        if let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            texte.append(text)
        }
    }

    mutating func textPlatz() -> Int {
        texte.append(nil)
        return texte.count - 1
    }

    mutating func text(_ text: String, an platz: Int, auchAlsBegleittext: String?) {
        // Manche Apps liefern denselben Text zweimal im selben Eintrag.
        // Eigenständige gleiche Einträge bleiben erhalten.
        if let auchAlsBegleittext, text.utf8.elementsEqual(auchAlsBegleittext.utf8) {
            texte[platz] = ""
        } else {
            texte[platz] = text
        }
    }

    mutating func bildPlatz() -> Int? {
        guard bilder.count < 10 else { return nil }
        bilder.append(nil)
        return bilder.count - 1
    }

    mutating func bild(_ daten: Data, an platz: Int) {
        bilder[platz] = daten
    }

    func vollstaendig() -> (text: String, bilder: [Data])? {
        let fertig = texte.compactMap { $0 }
        let fotos = bilder.compactMap { $0 }
        guard fertig.count == texte.count, fotos.count == bilder.count else { return nil }
        return (fertig.filter { !$0.isEmpty }.joined(separator: "\n"), fotos)
    }

    static func nurLink(_ text: String, _ link: URL?) -> Bool {
        guard let link else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines) == link.absoluteString
    }

    static func nachricht(quelle: String, link: URL?, text: String, schnell: String?, notiz: String) -> String {
        var teile = ["[Geteilt aus \(quelle)]"]
        if let link, !nurLink(text, link) {
            teile.append(link.absoluteString)
        }
        if !text.isEmpty { teile.append(text) }
        var auftrag: [String] = []
        if let schnell { auftrag.append(schnell) }
        if !notiz.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { auftrag.append(notiz) }
        if auftrag.isEmpty { auftrag.append("Schau dir das an und sag kurz, was es ist.") }
        return teile.joined(separator: "\n") + "\n\n" + auftrag.joined(separator: "\n")
    }
}
