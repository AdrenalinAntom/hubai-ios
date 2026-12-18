// Ohne iOS oder Netzwerk mit HubaiTeilen/TeilenInhalt.swift kompilieren.
import Foundation

@main
struct TeilenInhaltTests {
    static func main() {
        var auswahl = TeilenInhalt()
        let code = "    if offen:\r\n\tprint('🟢')  \n"
        auswahl.begleittext(code)
        let a = auswahl.textPlatz()
        let b = auswahl.textPlatz()
        let c = auswahl.textPlatz()
        let bilder = (0..<10).map { _ in auswahl.bildPlatz()! }
        precondition(auswahl.bildPlatz() == nil)
        for i in bilder.reversed() { auswahl.bild(Data([UInt8(i)]), an: i) }
        auswahl.text("Ende", an: c, auchAlsBegleittext: nil)
        auswahl.text(code, an: b, auchAlsBegleittext: nil)
        precondition(auswahl.vollstaendig() == nil)
        auswahl.text(code, an: a, auchAlsBegleittext: code)
        let ergebnis = auswahl.vollstaendig()!
        let erwartet = code + "\n" + code + "\nEnde"
        precondition(ergebnis.text.utf8.elementsEqual(erwartet.utf8))
        precondition(ergebnis.bilder == bilder.map { Data([UInt8($0)]) })

        let link = URL(string: "https://example.invalid/")!
        let notiz = "\tPrüfe das  \n"
        let text = TeilenInhalt.nachricht(quelle: "Probe", link: link, text: erwartet, schnell: "Auftrag", notiz: notiz)
        precondition(text.utf8.elementsEqual("[Geteilt aus Probe]\nhttps://example.invalid/\n\(erwartet)\n\nAuftrag\n\(notiz)".utf8))
        let nurLink = TeilenInhalt.nachricht(quelle: "Probe", link: link, text: "", schnell: nil, notiz: notiz)
        precondition(nurLink.contains(link.absoluteString))
        let mitLink = TeilenInhalt.nachricht(quelle: "Probe", link: link, text: "  \(link)  ", schnell: nil, notiz: notiz)
        precondition(mitLink == "[Geteilt aus Probe]\n  \(link)  \n\n\(notiz)")
        var fehlt = TeilenInhalt()
        _ = fehlt.bildPlatz()
        precondition(fehlt.vollstaendig() == nil)
    }
}
