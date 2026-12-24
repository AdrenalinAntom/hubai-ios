// Eigenständiger Test mit Gemeinsam/Frage.swift, ohne iOS und ohne echte Fragen:
//   swiftc Gemeinsam/Frage.swift Tests/FrageTests.swift -parse-as-library -o /tmp/frage && /tmp/frage
import Foundation

@main struct FrageTests {
    static func main() {
        var n = 0
        func gleich<T: Equatable>(_ a: T, _ b: T, _ was: String, zeile: Int = #line) {
            n += 1
            if a != b { print("FEHLER Zeile \(zeile) \(was): \(a) statt \(b)"); exit(1) }
        }
        let k = "c-0123456789abcdef", v = "0123456789ab"
        func push(_ x: [String: Any]) -> Frage? {
            var f: [String: Any] = ["k": k, "v": v, "text": "Soll ich sortieren?", "optionen": ["Ja", "Nein"], "frei": false]
            for (s, w) in x { f[s] = w is NSNull ? nil : w }
            return Frage(mitteilung: ["art": "chat", "frage": f])
        }

        // Aus der Mitteilung
        let f = push([:])!
        gleich(f.optionen, ["Ja", "Nein"], "Optionen")
        gleich(f.dazu, "", "ohne Zusammenhang")
        gleich(f.kategorie, "frage-c-0123456789abcdef-0123456789ab", "Kategorie")
        gleich(push(["dazu": " 24 Sachen.\n"])?.dazu, "24 Sachen.", "Zusammenhang")
        for (was, x) in [
            ("Kennung", ["k": "x-0123456789abcdef"]), ("Kennung kurz", ["k": "c-0123"]), ("Kennung Großbuchstaben", ["k": "c-0123456789ABCDEF"]),
            ("Fassung", ["v": "0123"]), ("ohne Fassung", ["v": NSNull()]), ("ohne Text", ["text": "  "]), ("Text zu lang", ["text": String(repeating: "a", count: 401)]),
            ("nichts zu antworten", ["optionen": [String]()]), ("ohne Optionen", ["optionen": NSNull()]), ("doppelte Optionen", ["optionen": ["Ja", "Ja"]]),
            ("zu viele", ["optionen": ["1", "2", "3", "4", "5"]]), ("leere Option", ["optionen": ["Ja", " "]]), ("fremder Inhalt", ["optionen": ["Ja", 3]]),
            ("Zusammenhang unlesbar", ["dazu": 5]), ("Zusammenhang zu lang", ["dazu": String(repeating: "a", count: 801)]),
        ] as [(String, [String: Any])] { gleich(push(x), nil, was) }
        gleich(Frage(mitteilung: [:]), nil, "gewöhnliche Mitteilung")
        gleich(Frage(mitteilung: ["frage": "Soll ich?"]), nil, "unlesbar")

        // Knöpfe
        gleich(f.wahl(knopf: "frage-wahl-1", text: nil), .option(1), "Nein")
        for x in ["frage-wahl-2", "frage-wahl--1", "frage-wahl-", "com.apple.UNNotificationDefaultActionIdentifier", "com.apple.UNNotificationDismissActionIdentifier", ""] {
            gleich(f.wahl(knopf: x, text: "Ja"), nil, "keine Antwort: " + x)
        }
        gleich(f.wahl(knopf: Frage.textKnopf, text: "Hallo"), nil, "eigene Antwort nicht erlaubt")
        let frei = push(["frei": true, "optionen": ["A", "B", "C"]])!, voll = push(["frei": true, "optionen": ["A", "B", "C", "D"]])!, nur = push(["frei": true, "optionen": [String]()])!
        gleich(frei.wahl(knopf: Frage.textKnopf, text: "  Lieber Freitag \n"), .text("Lieber Freitag"), "eigene Antwort")
        gleich(frei.wahl(knopf: Frage.textKnopf, text: " \n"), nil, "leere Antwort")
        gleich([frei.eigeneAntwort, voll.eigeneAntwort, nur.eigeneAntwort], [true, false, true], "höchstens vier Knöpfe")

        // Sendung
        let ja = FrageAntwort(f, .option(0))!, nein = FrageAntwort(f, .option(1))!
        gleich(FrageAntwort(f, .option(2)), nil, "Option außerhalb")
        gleich(FrageAntwort(f, .text("x")), nil, "Text nicht erlaubt")
        let d = ja.daten(weg: "mitteilung", geraet: "0a1b2c3d")
        gleich(d["kennung"] as? String, k + "-" + v + "-w0-0a1b2c3d", "Kennung der Sendung")
        gleich(d["weg"] as? String, "mitteilung", "Weg")
        let a = (d["antworten"] as! [[String: Any]])[0]
        gleich(Set(a.keys), ["kennung", "version", "auswahl", "titel"], "Felder")
        gleich([a["kennung"] as? String, a["version"] as? String, a["titel"] as? String], [k, v, "Ja"], "Inhalt")
        gleich(a["auswahl"] as? Int, 0, "Auswahl")
        let t = FrageAntwort(frei, .text("Lieber Freitag"))!, u = FrageAntwort(frei, .text("Lieber Samstag"))!
        gleich(Set(((t.daten(weg: "widget", geraet: "0a1b2c3d")["antworten"] as! [[String: Any]])[0]).keys), ["kennung", "version", "freitext"], "Felder bei eigenem Text")
        let kennungen = [ja, nein, t, u].map { $0.kennung("0a1b2c3d") }
        gleich(Set(kennungen).count, 4, "verschiedene Antworten, verschiedene Kennungen")
        gleich(ja.kennung("0a1b2c3d"), FrageAntwort(k: k, v: v, auswahl: 0, titel: "Ja")!.kennung("0a1b2c3d"), "gleiche Antwort, gleiche Kennung")
        for x in kennungen + [t.kennung("Ü-_ x"), t.kennung("")] {
            gleich(x.range(of: "^[A-Za-z0-9_-]{16,64}$", options: .regularExpression) != nil, true, "für hubai gültig: " + x)
        }
        gleich(FrageAntwort(k: "falsch", v: v, auswahl: 0, titel: "Ja"), nil, "Widget-Knopf ohne gültige Frage")
        let g = FrageAntwort.diesesGeraet
        gleich([g.count == 8, g == FrageAntwort.diesesGeraet], [true, true], "Gerätename bleibt")

        // Was hubai antwortet
        func e(_ s: Int, _ x: [String: Any]) -> FrageErgebnis { FrageErgebnis(status: s, antwort: x) }
        gleich(e(200, ["ok": true]), .gesendet, "bestätigt")
        gleich(e(200, ["id": "c1", "ok": true]), .gesendet, "Einzelchat")
        gleich(e(200, ["ok": true, "wiederholt": true]), .gesendet, "schon angekommen")
        gleich(e(200, [:]), .unklar, "200 ohne Bestätigung")
        gleich(e(200, ["ok": true, "fehler": "x"]), .unklar, "Widerspruch")
        gleich(e(409, ["art": "nicht_offen"]), .erledigt, "schon beantwortet")
        gleich(e(409, ["art": "veraltet"]), .geaendert, "neue Fassung")
        gleich(e(409, ["art": "auswahl"]), .geaendert, "Auswahl weg")
        gleich(e(409, ["art": "original"]), .gespraech, "nur im Gespräch")
        gleich(e(409, ["art": "konflikt"]), .gespraech, "Konflikt nie als beantwortet")
        gleich(e(409, [:]), .gespraech, "409 ohne Grund")
        gleich(e(409, ["art": "in_arbeit"]), .unklar, "in Arbeit")
        gleich(e(409, ["art": "abgelehnt"]), .nichtGesendet, "abgelehnt")
        gleich([e(401, [:]), e(403, [:])], [.zugang, .zugang], "Zugang")
        gleich([e(500, ["art": "unklar"]), e(502, [:]), e(429, [:])], [.unklar, .unklar, .unklar], "Störung")
        gleich([e(400, ["art": "abgelehnt"]), e(302, [:])], [.nichtGesendet, .nichtGesendet], "nicht angenommen")
        for x: FrageErgebnis in [.unterwegs, .gesendet, .unklar, .erledigt, .geaendert, .gespraech, .zugang, .nichtGesendet] { gleich(x.titel.isEmpty, false, "Titel") }
        print("Frage: \(n) Prüfungen bestanden")
    }
}
