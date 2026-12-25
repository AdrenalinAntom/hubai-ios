// Ohne iOS oder Netzwerk mit HubaiTeilen/TeilenInhalt.swift und Gemeinsam/Eingabeschutz.swift kompilieren.
import Foundation

@main
struct TeilenInhaltTests {
    // Wie iOS die Arten ordnet, soweit sie hier vorkommen
    static let ueber: [String: [String]] = [
        "public.jpeg": ["public.image"], "public.heic": ["public.image"], "public.image": ["public.data", "public.content"], "com.compuserve.gif": ["public.image"],
        "public.mpeg-4-audio": ["public.audio"], "org.xiph.opus": ["public.audio"], "public.audio": ["public.audiovisual-content"],
        "public.mpeg-4": ["public.movie"], "com.apple.quicktime-movie": ["public.movie"], "public.movie": ["public.audiovisual-content"], "public.audiovisual-content": ["public.data", "public.content"],
        "com.adobe.pdf": ["public.data", "public.composite-content"], "public.zip-archive": ["public.data", "public.archive"], "public.archive": ["public.item"],
        "public.utf8-plain-text": ["public.plain-text"], "public.plain-text": ["public.text"], "public.text": ["public.data", "public.content"], "public.vcard": ["public.text"], "public.html": ["public.text"],
        "public.file-url": ["public.url"], "public.url": ["public.data"], "com.apple.property-list": ["public.data"], "public.folder": ["public.directory"], "com.apple.mapkit.map-item": [],
    ]
    static func ist(_ t: String, _ ober: String) -> Bool { t == ober || (ueber[t] ?? []).contains { ist($0, ober) } }
    static func art(_ typen: String..., name: String? = nil) -> TeilenArt { TeilenArt.aus(typen, name: name, ist: ist) }

    static func main() {
        // Was WhatsApp, Fotos, YouTube, Dateien und Kontakte herausgeben
        precondition(art("org.xiph.opus", "public.file-url") == .datei("org.xiph.opus"))
        precondition(art("public.mpeg-4-audio") == .datei("public.mpeg-4-audio"))
        precondition(art("public.file-url", name: "WhatsApp Chat - Mama.zip") == .datei(nil))
        precondition(art("public.zip-archive", "public.file-url") == .datei("public.zip-archive"))
        precondition(art("com.apple.quicktime-movie") == .datei("com.apple.quicktime-movie"))
        precondition(art("public.mpeg-4", "public.url") == .datei("public.mpeg-4"))
        precondition(art("com.adobe.pdf", "public.file-url") == .datei("com.adobe.pdf"))
        precondition(art("public.heic", "public.jpeg") == .bild("public.heic"))
        precondition(art("public.jpeg", "public.file-url") == .bild("public.jpeg"))
        precondition(art("com.compuserve.gif", "public.jpeg") == .datei("com.compuserve.gif"))
        precondition(art("public.url", "public.utf8-plain-text") == .link)
        precondition(art("com.apple.mapkit.map-item", "public.url") == .link)
        precondition(art("public.url", "com.apple.property-list") == .link)
        precondition(art("public.utf8-plain-text") == .text)
        precondition(art("public.html", "public.utf8-plain-text") == .text)
        precondition(art("public.utf8-plain-text", "public.file-url") == .datei("public.utf8-plain-text"))
        precondition(art("public.vcard") == .datei("public.vcard"))
        precondition(art("dyn.age80c6du", "public.file-url") == .datei(nil))
        precondition(art("public.folder", "public.file-url") == .ordner)
        precondition(art("com.apple.linkpresentation.metadata") == .uebergehen)
        precondition(art("com.apple.property-list", name: "a.plist") == .unbekannt)
        precondition(art("com.beispiel.eigenes") == .unbekannt)
        precondition(art() == .unbekannt)

        // Text und Link
        func fertig(_ tun: (inout TeilenText) -> Void) -> (text: String, link: String) { var t = TeilenText(); tun(&t); return t.fertig }
        let yt = URL(string: "https://youtu.be/x?si=1")!, zwei = URL(string: "https://example.org/a")!
        var r = fertig { $0.link(yt) }; precondition(r == ("", "https://youtu.be/x?si=1"))
        r = fertig { $0.text(" https://youtu.be/x?si=1\n") }; precondition(r == ("", "https://youtu.be/x?si=1"))
        r = fertig { $0.text("https://youtu.be/x?si=1"); $0.link(yt); $0.link(yt) }; precondition(r == ("", "https://youtu.be/x?si=1"))
        r = fertig { $0.text("Schau mal: https://youtu.be/x?si=1"); $0.link(yt) }; precondition(r == ("Schau mal: https://youtu.be/x?si=1", ""))
        r = fertig { $0.text("Titel"); $0.link(yt); $0.link(zwei) }; precondition(r == ("Titel\nhttps://example.org/a", "https://youtu.be/x?si=1"))
        let code = "    if offen:\r\n\tprint('🟢')  \n"
        r = fertig { $0.text(code); $0.text(code); $0.text(" \n"); $0.text("Ende") }; precondition(r.text.utf8.elementsEqual((code + "\nEnde").utf8) && r.link.isEmpty)
        r = fertig { $0.text("mailto:a@example.org") }; precondition(r == ("mailto:a@example.org", ""))
        r = fertig { _ in }; precondition(r == ("", ""))

        // Namen: Die Endung bleibt, Verbotenes nicht
        func name(_ v: String?, _ d: String, _ e: String? = nil) -> String { TeilenName.sauber(v, datei: d, endung: e, ersatz: "Geteilt 1") }
        precondition(name("WhatsApp Chat - Mama.zip", "x.zip") == "WhatsApp Chat - Mama.zip")
        precondition(name("WhatsApp Chat - Dr. Müller", "x.zip") == "WhatsApp Chat - Dr. Müller.zip")
        precondition(name(nil, "PTT-20261225-WA0001.opus") == "PTT-20261225-WA0001.opus")
        precondition(name("", "Aufnahme", "m4a") == "Aufnahme.m4a")
        precondition(name("Foto.JPG", "", "jpg") == "Foto.jpg")
        precondition(name("a/b:c\u{0}?.pdf", "a.PDF") == "a-b-c--.PDF")
        precondition(name("..\\..\\etc", "", nil) == "-..-etc")
        precondition(name(".versteckt", "") == "versteckt")
        precondition(name(" . ", "", "pdf") == "Geteilt 1.pdf")
        precondition(name(nil, "") == "Geteilt 1")
        precondition(name("Mu\u{0308}ller", "a.vcf") == "M\u{00FC}ller.vcf" && name("Mu\u{0308}ller", "a.vcf").unicodeScalars.count == 10)
        let lang = name(String(repeating: "ä", count: 300), "a.opus")
        precondition(lang.count == 95 && lang.hasSuffix("ä.opus"))
        // hubai zählt UTF-16 und Bytes. Ein Emoji wird nie zerteilt und bleibt eines
        let familie = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}", viele = name(String(repeating: familie, count: 40), "a.zip")
        precondition(viele.utf16.count <= 110 && viele.utf8.count <= 200 && viele == String(repeating: familie, count: viele.count - 4) + ".zip" && viele.count > 8)
        precondition(name("Chat mit \(familie)", "a.zip") == "Chat mit \(familie).zip")
        precondition(name(String(repeating: "漢", count: 300), "a.pdf").utf8.count <= 200 && name("Lied", "", String(repeating: "x", count: 300)).count <= 20)
        print("TeilenInhalt ok")
    }
}
