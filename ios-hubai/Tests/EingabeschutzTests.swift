// Eigenständiger Linux-Test mit Gemeinsam/Eingabeschutz.swift, ohne iOS oder Netzwerk.
import Foundation

@main
struct EingabeschutzTests {
    static func main() {
        var druck = MikroDruck()
        precondition(druck.beginnen())
        druck.verwerfen()
        precondition(!druck.beginnen())
        precondition(!druck.loslassen())
        precondition(!druck.loslassen())
        druck.verwerfen() // Abbruch nach kurzem Tippen sperrt den nächsten Druck nicht.
        precondition(druck.beginnen())
        precondition(druck.loslassen())

        var wache = TonFrist()
        let erster = wache.setzen()
        let nachPaket = wache.setzen()
        precondition(!wache.ablaufen(erster))
        wache.stoppen()
        precondition(!wache.ablaufen(nachPaket))
        let nachPause = wache.setzen()
        precondition(!wache.ablaufen(nachPaket))
        precondition(wache.ablaufen(nachPause))
        precondition(!wache.ablaufen(nachPause))
        let vorEnde = wache.setzen()
        wache.stoppen()
        precondition(!wache.ablaufen(vorEnde))

        let plist = "com.apple.property-list"
        let link = URL(string: "https://example.org/seite")!
        precondition(TeilenPruefung.nurMetadaten([plist], name: nil))
        precondition(TeilenPruefung.nurMetadaten(["com.apple.linkpresentation.metadata"], name: nil))
        precondition(!TeilenPruefung.nurMetadaten([plist], name: "Daten.plist"))
        precondition(!TeilenPruefung.nurMetadaten([], name: nil))
        for typ in ["public.file-url", "com.adobe.pdf", "public.jpeg", "public.url", "unbekannt"] {
            precondition(!TeilenPruefung.nurMetadaten([plist, typ], name: nil))
            precondition(!TeilenPruefung.nurMetadaten([typ], name: nil))
        }
        precondition(TeilenPruefung.webLink(link))
        precondition(!TeilenPruefung.webLink(URL(fileURLWithPath: "/Beispiel.pdf")))
        precondition(!TeilenPruefung.webLink(URL(string: "https:kein-host")!))
        precondition(TeilenPruefung.hatInhalt(link: link, text: "", bilder: 0))
        precondition(TeilenPruefung.hatInhalt(link: nil, text: "Test", bilder: 0))
        precondition(TeilenPruefung.hatInhalt(link: nil, text: "", bilder: 1))
        precondition(!TeilenPruefung.hatInhalt(link: nil, text: " \n", bilder: 0))
    }
}
