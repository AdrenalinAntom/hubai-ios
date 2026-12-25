// Eigenständiger Test mit Gemeinsam/Sendestatus.swift, ohne iOS, Netzwerk oder echte Nachrichten:
//   swiftc Gemeinsam/Sendestatus.swift Tests/SendestatusTests.swift -o /tmp/sendestatus && /tmp/sendestatus
// Die Attrappe spielt hubai nach (chat-senden mit Kennung, chat-senden-status) wie homeserver/hausmeister/sendestatus.mjs,
// samt synthetischer Uhr (7-Tage-Frist) und verspätet eintreffenden Anfragen.
import Foundation

func hubaiFehler(_ code: Int, _ text: String, art: String = "") -> NSError {
    NSError(domain: SendeFehler.domain, code: code, userInfo: [NSLocalizedDescriptionKey: text, SendeFehler.artSchluessel: art])
}

/// Attrappe: Server mit Kennungsspeicher und Uhr. Eine Kennung wird nach 7 Tagen vergessen (wie FRIST im Servermodul).
final class AttrappeServer: SendeTransport {
    var jetzt: TimeInterval = 0                      // synthetische Uhr in Sekunden
    var verlauf: [String: (chat: String, text: String, zeit: TimeInterval)] = [:]
    var verworfen: [String: TimeInterval] = [:]
    var verzoegert: [[String: Any]] = []             // unterwegs: kommt erst bei liefereVerzoegerte() an
    var antwortVerloren = 0                          // gespeichert, aber die Antwort fehlt
    var abbrechenVorSpeichern = 0                    // Anfrage geht unterwegs verloren, kommt später (verzögert) an
    var vorherFehler: [NSError] = []                 // Fehler vor dem Speichern
    var statusFehler = false
    var sendungen: [[String: Any]] = []
    var statusAufrufe = 0
    var nachrichten = 0

    func vergessen(_ k: String) -> Bool { if let v = verlauf[k], jetzt - v.zeit > 7 * 86400 { verlauf[k] = nil; return true }; return false }

    func verarbeiten(_ daten: [String: Any]) throws -> [String: Any] {
        let k = daten["kennung"] as! String
        _ = vergessen(k)
        if let v = verworfen[k], jetzt - v <= 7 * 86400 { throw hubaiFehler(409, "Diese Sendung wurde abgelehnt.", art: "konflikt") }
        let text = daten["text"] as? String ?? ""
        if let alt = verlauf[k], alt.text != text { throw hubaiFehler(409, "Diese Sendung wurde abgelehnt.", art: "konflikt") }
        if let alt = verlauf[k] { return ["id": alt.chat, "wiederholt": true] }                 // idempotent
        let chat = (daten["id"] as? String) == "neu" ? "chat1" : daten["id"] as! String
        verlauf[k] = (chat, text, jetzt); nachrichten += 1
        return ["id": chat]
    }

    func liefereVerzoegerte() { for d in verzoegert { _ = try? verarbeiten(d) }; verzoegert = [] }

    func post(_ teil: String, _ daten: [String: Any]) async throws -> [String: Any] {
        if teil == "chat-senden" {
            sendungen.append(daten)
            if !vorherFehler.isEmpty { throw vorherFehler.removeFirst() }
            if abbrechenVorSpeichern > 0 { abbrechenVorSpeichern -= 1; verzoegert.append(daten); throw URLError(.timedOut) }
            let r = try verarbeiten(daten)
            if antwortVerloren > 0 { antwortVerloren -= 1; throw URLError(.networkConnectionLost) }
            return r
        }
        if teil == "chat-senden-status" {
            statusAufrufe += 1
            if statusFehler { throw URLError(.notConnectedToInternet) }
            let k = daten["kennung"] as! String
            _ = vergessen(k)
            if daten["verwerfen"] as? Bool == true {
                if let v = verlauf[k] { return ["status": "erfolg", "ergebnis": ["id": v.chat]] } // auch bei anderem Inhalt!
                verworfen[k] = jetzt; return ["status": "verworfen"]
            }
            if let v = verlauf[k] { return ["status": "erfolg", "ergebnis": ["id": v.chat]] }
            return ["status": "unbekannt"]
        }
        throw hubaiFehler(404, "unbekannt")
    }
}

func auftrag(ziel: String = "neu", text: String = "Hallo", erstellt: Date = Date()) -> SendeAuftrag {
    SendeAuftrag(kennung: SendeKennung.neu(), ziel: ziel, text: text, anhaenge: ["Eingang/a.jpg"], sprache: true, gespraech: false, ki: ziel == "neu" ? "auto" : nil, erstellt: erstellt)
}

@main
struct SendestatusTests {
    static func main() async {
        // Kennung: gültig für die Server-Prüfung, jedes Mal neu
        let k1 = SendeKennung.neu(), k2 = SendeKennung.neu()
        precondition(k1 != k2 && SendeKennung.gueltig(k1) && k1.count == 32)
        precondition(!SendeKennung.gueltig("kurz") && !SendeKennung.gueltig(String(repeating: "a", count: 65)) && !SendeKennung.gueltig(String(repeating: "ä", count: 20)))
        let a0 = auftrag()
        let d = a0.daten()
        precondition(d["kennung"] as? String == a0.kennung && d["sprache"] as? Bool == true && d["ki"] as? String == "auto" && d["id"] as? String == "neu")

        // 1. Normalfall: genau eine Nachricht
        do {
            let s = AttrappeServer(); let a = auftrag()
            let e = await SendeAblauf.versuchen(a, api: s)
            precondition(e.zustand == .gesendet && e.chatID == "chat1" && s.nachrichten == 1 && s.statusAufrufe == 0)
        }

        // 2. Antwortverlust: Status erkennt den Erfolg, KEIN zweiter Versand
        do {
            let s = AttrappeServer(); s.antwortVerloren = 1; let a = auftrag()
            let e = await SendeAblauf.versuchen(a, api: s)
            precondition(e.zustand == .gesendet && e.chatID == "chat1" && s.sendungen.count == 1 && s.nachrichten == 1 && s.statusAufrufe == 1)
        }

        // 3. Antwortverlust und Status nicht erreichbar → unklar; „Erneut“ sendet ohne klare Statusantwort NICHT
        do {
            let s = AttrappeServer(); s.antwortVerloren = 1; s.statusFehler = true; let a = auftrag()
            let e = await SendeAblauf.versuchen(a, api: s)
            precondition(e.zustand == .unklar && s.sendungen.count == 1)
            let e2 = await SendeAblauf.erneut(a, zustand: .unklar, api: s)
            precondition(e2.zustand == .unklar && s.sendungen.count == 1)
            s.statusFehler = false
            let e3 = await SendeAblauf.erneut(a, zustand: .unklar, api: s)
            precondition(e3.zustand == .gesendet && s.sendungen.count == 1 && s.nachrichten == 1)
        }

        // 4. Befund 1: Anfrage geht verloren, nach 61 s meldet der Server noch „unbekannt“, danach trifft sie ein.
        //    „unbekannt“ heißt immer nur „Status unklar“ (nie „nicht angekommen“); die Sendung wird weder verworfen noch doppelt.
        do {
            let s = AttrappeServer(); s.abbrechenVorSpeichern = 1; let a = auftrag()
            let e = await SendeAblauf.versuchen(a, api: s)
            precondition(e.zustand == .unklar && s.nachrichten == 0)
            s.jetzt = 61
            let p = await SendeAblauf.pruefen(a, zustand: .unklar, api: s)
            precondition(p?.zustand == .unklar && p?.chatID == nil)                   // auch nach 61 s: unklar
            s.liefereVerzoegerte()                                                    // verspätete Erstanfrage wird angenommen
            precondition(s.nachrichten == 1)
            let p2 = await SendeAblauf.pruefen(a, zustand: .unklar, api: s)
            precondition(p2?.zustand == .gesendet && p2?.chatID == "chat1")
            // Wäre vorher „Erneut“ getippt worden: dieselbe Kennung, am Ende eine Nachricht
            let t = AttrappeServer(); t.abbrechenVorSpeichern = 1; let b = auftrag()
            _ = await SendeAblauf.versuchen(b, api: t)
            t.jetzt = 61
            let r = await SendeAblauf.erneut(b, zustand: .unklar, api: t)
            precondition(r.zustand == .gesendet && t.nachrichten == 1)
            t.liefereVerzoegerte()
            precondition(t.nachrichten == 1 && (t.sendungen[0]["kennung"] as? String) == (t.sendungen[1]["kennung"] as? String))
        }

        // 5. Fehlerarten (Server: art bei 409/500, sonst keine Aussage)
        precondition(SendeAblauf.fehler(hubaiFehler(409, "x", art: "in_arbeit")).zustand == .arbeit)
        precondition(SendeAblauf.fehler(hubaiFehler(409, "Claude antwortet noch.", art: "wiederholbar")).zustand == .wiederholbar)
        precondition(SendeAblauf.fehler(hubaiFehler(500, "nicht gespeichert", art: "wiederholbar")).zustand == .wiederholbar)
        precondition(SendeAblauf.fehler(hubaiFehler(409, "x", art: "konflikt")).zustand == .konflikt)
        precondition(SendeAblauf.fehler(hubaiFehler(409, "Plan")).zustand == .konflikt)          // 409 ohne art: ungeklärt
        precondition(!SendeAblauf.fehler(hubaiFehler(409, "x", art: "konflikt")).zurueck && !SendeAblauf.fehler(hubaiFehler(409, "Plan")).zurueck)
        precondition(SendeAblauf.fehler(hubaiFehler(500, "kaputt")).zustand == .unklar)
        precondition(SendeAblauf.fehler(hubaiFehler(502, "Gateway")).zustand == .unklar)
        precondition(SendeAblauf.fehler(hubaiFehler(429, "zu viele")).zustand == .unklar && SendeAblauf.fehler(hubaiFehler(408, "Zeit")).zustand == .unklar)
        precondition(SendeAblauf.fehler(URLError(.timedOut)).zustand == .unklar)
        precondition(SendeAblauf.fehler(CancellationError()).zustand == .unklar)
        let abgelehnt = SendeAblauf.fehler(hubaiFehler(409, "Dieser Chat ist nicht mehr verfügbar.", art: "abgelehnt"))
        precondition(abgelehnt.zurueck && abgelehnt.zustand != .konflikt)                          // Server: nichts gesendet
        let klar = SendeAblauf.fehler(hubaiFehler(400, "Text fehlt"))
        precondition(klar.zurueck && klar.meldung == "Text fehlt")

        // 6. Antwort ohne richtige Bestätigung zählt nie als Erfolg
        precondition(SendeAblauf.bestaetigteID(["id": "abc"], ziel: "neu") == "abc")
        precondition(SendeAblauf.bestaetigteID(["id": "abc"], ziel: "abc") == "abc")
        precondition(SendeAblauf.bestaetigteID(["id": "abc"], ziel: "anderer") == nil)
        precondition(SendeAblauf.bestaetigteID(["id": "neu"], ziel: "neu") == nil && SendeAblauf.bestaetigteID(["id": ""], ziel: "neu") == nil)
        precondition(SendeAblauf.bestaetigteID([:], ziel: "neu") == nil && SendeAblauf.bestaetigteID(["id": "abc", "fehler": "x"], ziel: "neu") == nil)

        // 7. Statusantworten: nur ausdrückliche Aussagen; „unbekannt“ wird nie zu „nicht angekommen“
        precondition(SendeAblauf.serverStatus(["status": "erfolg", "ergebnis": ["id": "c"]], ziel: "neu") == ServerStatus.erfolg("c"))
        precondition(SendeAblauf.serverStatus(["status": "erfolg"], ziel: "neu") == nil)
        precondition(SendeAblauf.serverStatus(["status": "erfolg", "ergebnis": ["id": "fremd"]], ziel: "chat1") == nil)
        precondition(SendeAblauf.serverStatus(["status": "arbeit"], ziel: "neu") == .arbeit && SendeAblauf.serverStatus(["status": "verworfen"], ziel: "neu") == .verworfen)
        precondition(SendeAblauf.serverStatus(["status": "was-anderes"], ziel: "neu") == nil && SendeAblauf.serverStatus([:], ziel: "neu") == nil)
        precondition(SendeAblauf.anzeige(.unbekannt, vorher: .unklar)?.zustand == .unklar)
        precondition(SendeAblauf.anzeige(.unbekannt, vorher: .wiederholbar)?.zustand == .unklar)

        // 8. „Erneut“ bei „arbeit“/„konflikt“/„verworfen“/„gesendet“ sendet nie
        do {
            let s = AttrappeServer(); let a = auftrag()
            for z in [SendeZustand.arbeit, .konflikt, .verworfen, .gesendet, .sendet] {
                let e = await SendeAblauf.erneut(a, zustand: z, api: s)
                precondition(e.zustand == z)
            }
            precondition(s.sendungen.isEmpty && s.statusAufrufe == 0)
        }

        // 9. Befund 2: Konflikt (Kennung schon mit ANDERER Nachricht gespeichert)
        do {
            let s = AttrappeServer()
            let erste = auftrag(ziel: "chat1", text: "Erste Nachricht")
            let ersteAntwort = await SendeAblauf.versuchen(erste, api: s)
            precondition(ersteAntwort.zustand == .gesendet && s.nachrichten == 1)
            let fremd = SendeAuftrag(kennung: erste.kennung, ziel: "chat1", text: "Andere Nachricht", anhaenge: [], sprache: false, gespraech: false, ki: nil)
            let e = await SendeAblauf.versuchen(fremd, api: s)
            precondition(e.zustand == .konflikt && e.chatID == nil && !e.zurueck && s.nachrichten == 1)   // nie „gesendet“
            // Kein Erneut-Senden, kein stilles Zurückgeben
            let n = s.sendungen.count
            let e3 = await SendeAblauf.erneut(fremd, zustand: .konflikt, api: s)
            precondition(e3.zustand == .konflikt && s.sendungen.count == n)
            // Der Server nennt „erfolg“ (für die ORIGINALE Sendung): zählt für die andere Sendung nicht
            let pr = await SendeAblauf.pruefen(fremd, zustand: .konflikt, api: s)
            precondition(pr == nil)
            let zr = await SendeAblauf.verwerfen(fremd, zustand: .konflikt, api: s)
            precondition(zr == nil)
            // Ohne Konflikt-Vorgeschichte zählt „erfolg“ beim Verwerfen als „angekommen“ (eigene Sendung)
            let eigen = await SendeAblauf.verwerfen(erste, zustand: .unklar, api: s)
            precondition(eigen?.zustand == .gesendet)
        }

        // 10. „Zurück ins Feld“: nur bei ausdrücklichem „verworfen“; die verspätete Erstanfrage wird danach abgewiesen
        do {
            let s = AttrappeServer(); s.abbrechenVorSpeichern = 1; let a = auftrag()
            _ = await SendeAblauf.versuchen(a, api: s)
            let r = await SendeAblauf.verwerfen(a, zustand: .unklar, api: s)
            precondition(r?.zustand == .verworfen)
            s.liefereVerzoegerte()
            precondition(s.nachrichten == 0)
            // Nicht erreichbar: nichts wird verworfen
            let t = AttrappeServer(); t.statusFehler = true
            let rn = await SendeAblauf.verwerfen(auftrag(), zustand: .unklar, api: t)
            precondition(rn == nil)
            // Auch bei „wiederholbar“ (Server hat freigegeben) braucht „Zurück“ das ausdrückliche „verworfen“
            let u = AttrappeServer(); let b = auftrag()
            let ru = await SendeAblauf.verwerfen(b, zustand: .wiederholbar, api: u)
            precondition(ru?.zustand == .verworfen && u.statusAufrufe == 1)
            // Antwort „unbekannt“/„wiederholbar“ auf verwerfen ist keine bestätigte Sperre
            final class Unbestimmt: SendeTransport {
                func post(_ teil: String, _ daten: [String: Any]) async throws -> [String: Any] { ["status": "unbekannt"] }
            }
            let rb = await SendeAblauf.verwerfen(auftrag(), zustand: .unklar, api: Unbestimmt())
            precondition(rb == nil)
        }

        // 11. Befund 3: 7-Tage-Grenze des Servers (nach 7 Tagen nähme er die Kennung wie neu an)
        do {
            let jetzt = Date()
            let alt = auftrag(erstellt: jetzt.addingTimeInterval(-6 * 86400 - 1))
            let jung = auftrag(erstellt: jetzt.addingTimeInterval(-6 * 86400 + 60))
            let zukunft = auftrag(erstellt: jetzt.addingTimeInterval(120))     // Uhr zurückgestellt: Alter unsicher
            precondition(SendeAblauf.zuAlt(alt, jetzt: jetzt) && !SendeAblauf.zuAlt(jung, jetzt: jetzt) && SendeAblauf.zuAlt(zukunft, jetzt: jetzt))
            let s = AttrappeServer()
            for a in [alt, zukunft] {
                for z in [SendeZustand.unklar, .wiederholbar] {
                    let e = await SendeAblauf.erneut(a, zustand: z, api: s, jetzt: jetzt)
                    precondition(e.zustand == z && e.chatID == nil && e.meldung != nil)  // Text bleibt zugänglich, nichts gesendet
                }
                let v = await SendeAblauf.verwerfen(a, zustand: .unklar, api: s, jetzt: jetzt)
                precondition(v == nil)
            }
            precondition(s.sendungen.isEmpty && s.statusAufrufe == 0)
            // Junger Auftrag darf erneut gesendet werden (gleiche Kennung)
            let e = await SendeAblauf.erneut(jung, zustand: .wiederholbar, api: s, jetzt: jetzt)
            precondition(e.zustand == .gesendet && s.nachrichten == 1)
            // Server-Uhr: nach 7 Tagen kennt er die Kennung nicht mehr (Attrappe wie Servermodul)
            s.jetzt = 7 * 86400 + 1
            let danach = await SendeAblauf.abfragen(jung, api: s)
            precondition(danach == .unbekannt)
        }

        // 12. Knöpfe je Zustand
        precondition(SendeZustand.arbeit.kannPruefen && !SendeZustand.arbeit.kannErneut && !SendeZustand.arbeit.kannZurueck)
        precondition(SendeZustand.unklar.kannPruefen && SendeZustand.unklar.kannErneut && SendeZustand.unklar.kannZurueck)
        precondition(!SendeZustand.sendet.kannPruefen && !SendeZustand.sendet.kannErneut && !SendeZustand.sendet.kannZurueck)
        precondition(SendeZustand.konflikt.kannPruefen && !SendeZustand.konflikt.kannErneut && SendeZustand.konflikt.kannZurueck)
        precondition(SendeZustand.wiederholbar.kannErneut && !SendeZustand.verworfen.kannErneut)
        precondition(!SendeZustand.unklar.text.lowercased().contains("nicht angekommen") && !SendeZustand.konflikt.text.lowercased().contains("nicht angekommen"))

        // 13. Sprachnachricht: Beim Mitschreiben gibt es noch nichts zu prüfen, zu wiederholen oder beim Server zu sperren.
        //     Der fertige Text ändert weder Kennung noch Ziel, Anhänge oder KI.
        precondition(!SendeZustand.mitschrift.kannPruefen && !SendeZustand.mitschrift.kannErneut && !SendeZustand.mitschrift.kannZurueck)
        let roh = SendeAuftrag(kennung: SendeKennung.neu(), ziel: "neu", text: "Hal", anhaenge: ["a.png"], sprache: true, gespraech: false, ki: "claude")
        let ganz = roh.mitText("Hallo")
        precondition(ganz.kennung == roh.kennung && ganz.text == "Hallo" && ganz.ziel == "neu" && ganz.anhaenge == ["a.png"] && ganz.sprache && ganz.ki == "claude")

        // 14. Antwort aus einer Fragekarte: Hat ein anderes Gerät schon geantwortet, ist hier sicher nichts gesendet.
        //     Ohne „gesehen“ oder ohne diese ausdrückliche Aussage bleibt ein 409 ungeklärt.
        do {
            let schon = "Darauf hast du schon geantwortet, vielleicht auf deinem anderen Gerät. Nichts gesendet."
            func antwort(_ gesehen: Double?) -> SendeAuftrag {
                SendeAuftrag(kennung: SendeKennung.neu(), ziel: "chat1", text: "Blau", anhaenge: [], sprache: false, gespraech: false, ki: nil, gesehen: gesehen)
            }
            precondition(antwort(5000).daten()["gesehen"] as? Double == 5000 && antwort(nil).daten()["gesehen"] == nil)
            let s = AttrappeServer()
            s.vorherFehler = [hubaiFehler(409, schon), hubaiFehler(409, schon), hubaiFehler(409, "Der Plan hat sich geändert."), hubaiFehler(409, schon, art: "konflikt")]
            let e = await SendeAblauf.versuchen(antwort(5000), api: s)
            precondition(e.ueberholt && e.zurueck && e.meldung == schon && s.statusAufrufe == 0 && s.nachrichten == 0)
            for a in [antwort(nil), antwort(5000), antwort(5000)] {
                let u = await SendeAblauf.versuchen(a, api: s)
                precondition(u.zustand == .konflikt && !u.ueberholt && !u.zurueck)
            }
            precondition(s.vorherFehler.isEmpty)
        }

        // 15. Ein Ort je Gespräch: Einzelchat, Koordinator, Thread und neuer Thread gehen denselben Weg.
        do {
            let k = ChatOrt("projekt:p1"), t = ChatOrt("projekt:p1/t1"), nt = ChatOrt("projekt:p1/neu"), c = ChatOrt("a1b2"), nc = ChatOrt("neu")
            precondition(k.koordinator && k.pid == "p1" && k.tid == nil && !k.istNeu && k.daneben == "projekt:p1/neu")
            precondition(!t.koordinator && t.pid == "p1" && t.tid == "t1" && !t.istNeu && t.daneben == "projekt:p1/neu")
            precondition(nt.istNeu && nt.tid == nil && !nt.koordinator && nc.istNeu && nc.pid == nil && nc.daneben == "neu" && !c.istNeu && c.daneben == "neu")
            precondition([k, t, nt, c, nc].allSatisfy(\.gueltig) && ChatOrt("projekt:neu").koordinator)
            for kaputt in ["", "projekt:", "projekt:p1/", "projekt:p1/t1/x", "projekt:p 1", "projekt:p1/../x", "a/b", "chat:a", String(repeating: "a", count: 129)] { precondition(!ChatOrt(kaputt).gueltig, kaputt) }
            // Bestätigt ist nur derselbe Ort. Ein neuer Thread bleibt in seinem Projekt, ein neuer Chat landet nie in einem.
            precondition(t.bestaetigt("projekt:p1/t1") && !t.bestaetigt("projekt:p1/t2") && !t.bestaetigt("projekt:p1") && c.bestaetigt("a1b2") && !c.bestaetigt(""))
            precondition(nt.bestaetigt("projekt:p1/t9") && !nt.bestaetigt("projekt:p2/t9") && !nt.bestaetigt("projekt:p1") && !nt.bestaetigt("projekt:p1/neu") && !nt.bestaetigt("a1b2"))
            precondition(nc.bestaetigt("a1b2") && !nc.bestaetigt("neu") && !nc.bestaetigt("projekt:p1/t9") && !nc.bestaetigt(""))
            // Kontext der Seite nur, wenn es einen gibt, und er übersteht das Mitschreiben
            let a = SendeAuftrag(kennung: SendeKennung.neu(), ziel: "neu", text: "Hal", anhaenge: [], sprache: true, gespraech: false, ki: nil, kontext: "Kalender")
            precondition(a.mitText("Hallo").daten()["kontext"] as? String == "Kalender" && roh.daten()["kontext"] == nil)
        }

        print("Sendestatus-Tests ok")
    }
}
