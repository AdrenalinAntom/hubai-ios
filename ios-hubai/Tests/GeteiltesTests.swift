// Ohne iOS mit dem oberen Teil von Hubai/Geteiltes.swift kompilieren (Start: geteiltes.test.mjs)
import Foundation

@main
struct GeteiltesTests {
    static func zeile(_ pfad: String, _ bytes: Int = 0, _ sek: Int = 0) -> String {
        let z = AnhangZeile.datei(pfad, AnhangInfo(bytes: bytes, sek: sek))
        return [z.titel, z.unter, z.symbol].joined(separator: " | ")
    }
    static func link(_ l: String) -> String { let z = AnhangZeile.link(l); return [z.titel, z.unter, z.symbol].joined(separator: " | ") }
    static func gleich(_ a: String, _ b: String) { precondition(a == b, "\(a) statt \(b)") }

    static func main() {
        // WhatsApp, iOS und Android
        gleich(zeile("Eingang/PTT-20261225-WA0001.opus", 90_000, 42), "Sprachnachricht | WhatsApp · 0:42 | waveform")
        gleich(zeile("Eingang/AUDIO-2026-12-25-10-31-02.m4a", 90_000, 3_725), "Sprachnachricht | WhatsApp · 1:02:05 | waveform")
        gleich(zeile("Eingang/WhatsApp Chat - Mama.zip", 1_200_000), "Chat mit Mama | WhatsApp-Export · 1,2 MB | bubble.left")
        gleich(zeile("Eingang/WhatsApp Chat - Mama (2).zip", 1_000_000), "Chat mit Mama | WhatsApp-Export · 1 MB | bubble.left")
        gleich(zeile("Eingang/WhatsApp-Chat mit Dr. Müller.txt", 4_000), "Chat mit Dr. Müller | WhatsApp-Export · 4 KB | bubble.left")
        gleich(zeile("Eingang/WhatsApp Chat with Mum.zip", 25_400_000), "Chat mit Mum | WhatsApp-Export · 25 MB | bubble.left")
        gleich(zeile("Eingang/IMG-20261225-WA0004.jpg", 300_000), "Foto | WhatsApp · 300 KB | photo")
        gleich(zeile("Eingang/VIDEO-2026-12-25-10-31-02.mp4", 5_000_000, 61), "Video | WhatsApp · 1:01 | play.rectangle")
        // Fotos, Dateien und Aufnahmen mit eigenem Namen
        gleich(zeile("Eingang/IMG_4711.jpg", 940_000), "Foto | 940 KB | photo")
        gleich(zeile("Eingang/Foto 2026-12-25 11-02-03.jpg"), "Foto |  | photo")
        gleich(zeile("Eingang/Urlaub am See.jpg", 10), "Urlaub am See | Foto · 1 KB | photo")
        gleich(zeile("Eingang/Besprechung.m4a", 90_000, 0), "Besprechung | Audio · 90 KB | waveform")
        gleich(zeile("Eingang/Vertrag 2026.v2.pdf", 9_960_000), "Vertrag 2026.v2 | PDF · 10 MB | doc.text")
        gleich(zeile("Eingang/Max Muster.vcf", 200), "Max Muster | Kontakt | person.crop.circle")
        gleich(zeile("Eingang/Geteilter Text 2026-12-25 11-02-03.txt", 9_000), "Geteilter Text | 9 KB | text.alignleft")
        gleich(zeile("Eingang/Projekt.zip"), "Projekt | ZIP | doc.zipper")
        gleich(zeile("README"), "README | Datei | doc")
        gleich(zeile("a/b.swift", 1), "b | SWIFT · 1 KB | doc")
        // Links
        gleich(link("https://youtu.be/abc?si=1"), "youtu.be | Link von YouTube | play.rectangle")
        gleich(link("https://www.instagram.com/reel/x/"), "instagram.com | Link von Instagram | camera")
        gleich(link("https://vm.tiktok.com/x"), "vm.tiktok.com | Link von TikTok | play.rectangle")
        gleich(link("https://notyoutube.com/x"), "notyoutube.com | Link | link")
        gleich(link("https://M.example.org"), "example.org | Link | link")

        // Was hubai mitschickt
        let wert: [String: Any] = ["ids": ["g1"], "links": ["https://youtu.be/x"], "infos": [["bytes": 9, "sek": 4], NSNull(), ["bytes": "x"]]]
        let g = GeteilterInhalt.aus(ids: wert["ids"], links: wert["links"], anhaenge: ["a", "b", "c", "d"], infos: wert["infos"], text: "https://youtu.be/x")
        precondition(g.ids == ["g1"] && g.infos == [Data("a".utf8): AnhangInfo(bytes: 9, sek: 4), Data("b".utf8): AnhangInfo(), Data("c".utf8): AnhangInfo(), Data("d".utf8): AnhangInfo()] && !g.mitText, "jede Datei zählt als geteilt, auch ohne Größe")
        gleich(g.ohneLinks("https://youtu.be/x\nSchau mal\n\n  eingerückt"), "Schau mal\n\n  eingerückt")
        gleich(g.ohneLinks("Schau https://youtu.be/x"), "Schau https://youtu.be/x")
        gleich(g.ohneLinks("https://youtu.be/x"), "")
        precondition(GeteilterInhalt.aus(ids: ["g1"], links: ["https://youtu.be/x"], anhaenge: [], infos: nil, text: "Schau mal\nhttps://youtu.be/x").mitText)
        let alt = GeteilterInhalt.aus(ids: nil, links: nil, anhaenge: ["a"], infos: nil, text: "https://youtu.be/x\nA")
        precondition(alt == GeteilterInhalt()); gleich(alt.ohneLinks("https://youtu.be/x\nA"), "https://youtu.be/x\nA")
        print("Geteiltes ok")
    }
}
