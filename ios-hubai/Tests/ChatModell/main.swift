// Das echte ChatModell aus Hubai/Nativ.swift gegen einen nachgestellten Server: Fehlerkarte, Nochmal, Ja und Nein bei Aussetzern.
// Nur Beispielwerte, kein Netz. Start über ../chat-modell.test.mjs, eine Zeile „FEHLER“ heißt durchgefallen.
import Foundation
import Dispatch
func fehler(_ c: Int, _ t: String?, _ art: String = "") -> NSError { NSError(domain: "Hubai", code: c, userInfo: [NSLocalizedDescriptionKey: t ?? "Fehler \(c)", "art": art, "satz": t != nil]) }
func netz(_ c: Int) -> NSError { NSError(domain: NSURLErrorDomain, code: c, userInfo: [NSLocalizedDescriptionKey: "Netzfehler \(c)"]) }
func j(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }
@MainActor final class S { var chat = [String: Any](); var post: [[String: Any]] = []; var wirft: NSError?; var danach: (() -> Void)?; var tot = 0; var haengt = 0.0 }
@MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
@MainActor var gut = 0, schlecht = 0
@MainActor func p(_ b: Bool, _ t: String) { print(b ? "ok    " : "FEHLER", t); if b { gut += 1 } else { schlecht += 1 } }
@MainActor func lauf() async {
  let s = S(); let jetzt = Date().timeIntervalSince1970 * 1000
  HubaiAPI.antwort = { t, d in
    if t == "chat" { if s.haengt > 0 { try? await Task.sleep(nanoseconds: UInt64(s.haengt * 1e9)); throw netz(-1001) }; if s.tot > 0 { s.tot -= 1; throw netz(-1009) }; return s.chat }
    s.post.append(d.merging(["_": t]) { a, _ in a })
    s.danach?()
    if let w = s.wirft { throw w }
    return ["id": "A", "status": "erledigt"]
  }
  func karte(_ bis: Double?, _ zus: String = "") -> [String: Any] {
    j("{\"laeuft\":false,\"titel\":\"T\",\"ki\":\"auto\",\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))},{\"wer\":\"fehler\",\"text\":\"Claude hat sein Kontingent erreicht.\",\"zeit\":\(Int(jetzt - 50000)),\"teil\":\"Schon halb\",\"laufId\":\"l1\",\"abo\":{\"id\":\"k1\",\"von\":\"claude\",\"ziele\":[\"chatgpt\",\"gemini\"]\(bis.map { ",\"bis\":\(Int($0))" } ?? "")\(zus)}}]}")
  }
  func modell() async -> ChatModell { s.post = []; s.wirft = nil; s.danach = nil; s.tot = 0; s.haengt = 0; let m = ChatModell(id: "A", titel: ""); m.neuesAussehen = true; await m.laden(); return m }
  s.chat = karte(jetzt + 3.6e6); var m = await modell(); var n = m.nachrichten.last!
  p(n.teil == "Schon halb" && n.abo?.wartet == true && n.abo?.anmeldung == false && n.abo?.auswahl == ["chatgpt", "gemini", "claude"], "Karte gelesen")
  p(m.ohneReaktion == nil, "keine doppelte Taste bei einer Fehlerkarte")
  await m.erneut(n, mit: "chatgpt", bleiben: true)
  p(s.post.count == 1 && s.post[0]["ki"] as? String == "chatgpt" && s.post[0]["abo"] as? String == "k1" && s.post[0]["bleiben"] as? Bool == true, "Mit Haken: bleiben geht mit")
  m = await modell(); await m.erneut(m.nachrichten.last!, mit: "chatgpt"); p(s.post[0]["bleiben"] == nil, "Ohne Haken: nur einmal")
  m = await modell(); await m.erneut(m.nachrichten.last!, mit: "claude", bleiben: true); p(s.post[0]["bleiben"] == nil, "Dieselbe KI: nie bleiben")
  m = await modell(); await m.erneut(m.nachrichten.last!, mit: "anders"); p(s.post.isEmpty, "Unbekannte KI: nichts")
  m = await modell(); await m.erneut(m.nachrichten.last!); p(s.post.isEmpty, "Ohne Wahl: nichts")
  s.chat = karte(jetzt - 1000); m = await modell(); await m.erneut(m.nachrichten.last!, mit: "gemini", bleiben: true); p(s.post[0]["bleiben"] == nil && m.nachrichten.last!.abo?.wartet == false, "Zeit ist um: nicht bleiben")
  s.chat = karte(nil, ",\"anmeldung\":true"); m = await modell(); p(m.nachrichten.last!.abo?.anmeldung == true && m.nachrichten.last!.abo?.wartet == false, "abgemeldet erkannt")
  // 409 mit Uhrzeit
  s.chat = karte(jetzt + 3.6e6); m = await modell(); n = m.nachrichten.last!; s.wirft = fehler(409, "Hubai kann voraussichtlich erst ab 25.12.26, 03:00 Uhr (Freitag) weitermachen. Dein Auftrag wartet hier so lange.")
  await m.erneut(n, mit: "claude"); p(m.erneutGrund[n.id]?.contains("03:00") == true && !m.sendet && !m.laeuft && m.fehler == nil, "409: Uhrzeit an der Karte")
  await m.laden(); p(m.erneutGrund[n.id] != nil, "409: bleibt nach dem Nachladen stehen")
  s.wirft = nil; await m.erneut(n, mit: "gemini"); p(m.erneutGrund[n.id] == nil, "Nächster Tipp räumt auf")
  // 502 beim Neustart
  m = await modell(); s.wirft = fehler(502, nil); s.tot = 2; var ab = Date(); await m.erneut(m.nachrichten.last!, mit: "gemini")
  p(m.erneutGrund.values.first == "Das kam nicht an. Bitte tipp noch einmal." && s.post.count == 1, "502, danach unverändert: noch einmal tippen (\(String(format: "%.1f", Date().timeIntervalSince(ab))) s), nur einmal gesendet")
  m = await modell(); s.wirft = netz(-1005); s.danach = { s.chat["laeuft"] = true }; await m.erneut(m.nachrichten.last!, mit: "gemini")
  p(m.laeuft && m.erneutGrund.isEmpty && !m.sendet, "Antwort verloren, Hubai arbeitet schon: keine Meldung")
  s.chat = karte(jetzt + 3.6e6); m = await modell(); s.wirft = netz(-1009); s.tot = 99; ab = Date(); await m.erneut(m.nachrichten.last!, mit: "gemini")
  p(m.erneutGrund.values.first?.hasPrefix("Hubai ist gerade nicht erreichbar") == true && Date().timeIntervalSince(ab) < 18, "Offline: ehrlich unklar nach \(Int(Date().timeIntervalSince(ab))) s")
  s.tot = 0; await m.laden(); p(m.erneutGrund.values.first == "Das kam nicht an. Bitte tipp noch einmal.", "Verbindung wieder da: Der unklare Satz wird klar")
  m = await modell(); s.wirft = netz(-1009); s.tot = 99; await m.erneut(m.nachrichten.last!, mit: "gemini"); s.tot = 0; s.chat["laeuft"] = true; await m.laden()
  p(m.erneutGrund.isEmpty && m.laeuft, "Verbindung wieder da, Hubai arbeitet: Satz weg"); s.chat = karte(jetzt + 3.6e6)
  m = await modell(); s.wirft = netz(-1001); s.haengt = 25; ab = Date(); await m.erneut(m.nachrichten.last!, mit: "gemini"); p(Date().timeIntervalSince(ab) < 16.5 && !m.sendet, "Hängendes Netz: nach \(Int(Date().timeIntervalSince(ab))) s wieder frei")
  m = await modell(); s.wirft = fehler(401, "Gerät nicht gekoppelt"); s.haengt = 5; n = m.nachrichten.last!; let t401 = Task { await m.erneut(n, mit: "gemini") }; await warte(0.4)
  p(m.erneutGrund[n.id] == "Gerät nicht gekoppelt" && !m.sendet, "Klare Antwort steht sofort da"); await t401.value
  m = await modell(); s.wirft = fehler(503, "Nachricht gespeichert. Die KI konnte nicht starten."); await m.erneut(m.nachrichten.last!, mit: "gemini"); p(m.erneutGrund.values.first?.hasPrefix("Nachricht gespeichert") == true, "503 mit Satz von hubai: der Satz steht da")
  // neue Karte während des Nachsehens
  m = await modell(); n = m.nachrichten.last!; s.wirft = fehler(503, "x"); s.danach = { var l = s.chat["nachrichten"] as! [[String: Any]]; l[1]["zeit"] = jetzt; s.chat["nachrichten"] = l }; await m.erneut(n, mit: "gemini"); p(m.erneutGrund.isEmpty, "Neue Karte: kein alter Grund")
  // startFehler
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))},{\"wer\":\"fehler\",\"text\":\"x\",\"zeit\":\(Int(jetzt)),\"startFehler\":true,\"laufId\":\"l7\"}]}")
  m = await modell(); await m.erneut(m.nachrichten.last!); p(s.post[0]["startFehler"] as? String == "l7", "Start gescheitert: richtige Laufnummer")
  // ohne Reaktion
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))}]}")
  m = await modell(); p(m.ohneReaktion != nil, "Nachricht ohne Reaktion: Taste"); await m.erneut(m.ohneReaktion!); p(s.post.count == 1 && s.post[0].count == 2, "Nochmal senden: nur der Chat \(s.post[0])")
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(Date().timeIntervalSince1970 * 1000 - 3000))}]}")
  m = await modell(); p(m.ohneReaktion == nil, "Frisch gesendet: noch keine Taste")
  s.chat = j("{\"laeuft\":true,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))}],\"schritte\":[{\"zeit\":1,\"text\":\"A\",\"jetzt\":\"a\"},{\"zeit\":2,\"text\":\"liest B\",\"jetzt\":\"liest B\",\"offen\":true},{\"zeit\":3,\"text\":\"C\",\"jetzt\":\"c\"}]}")
  m = await modell(); p(m.ohneReaktion == nil && m.schritte.aktuell?.jetzt == "liest B", "Läuft: keine Taste, offener Schritt oben"); p([ChatSchritt]().aktuell == nil, "ohne Schritte")
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Auftrag: Schick Max die Mail\",\"zeit\":\(Int(jetzt - 90000)),\"live\":true,\"liveAuftrag\":true},{\"wer\":\"fehler\",\"text\":\"x\",\"zeit\":\(Int(jetzt - 80000)),\"begonnen\":true},{\"wer\":\"du\",\"text\":\"Okay, tschüss.\",\"zeit\":\(Int(jetzt - 60000)),\"live\":true}]}")
  m = await modell(); p(m.nachrichten.last!.imGespraech && m.ohneReaktion == nil, "Ende eines Live-Gesprächs: keine Taste"); await m.erneut(m.nachrichten.last!); p(s.post.isEmpty, "Live-Gespräch: nie ein alter Auftrag noch einmal")
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"x\",\"zeit\":\(Int(jetzt - 90000))},{\"wer\":\"claude\",\"text\":\"y\",\"zeit\":\(Int(jetzt - 80000)),\"live\":[\"pc\"]}]}"); m = await modell()
  p(m.nachrichten.last!.live == ["pc"] && !m.nachrichten.last!.imGespraech && m.ohneReaktion == nil, "Live-Bilder in einer Antwort sind kein Gespräch")
  // Freigabe beim Neustart
  func fg(_ st: String) { s.chat = j("{\"laeuft\":true,\"nachrichten\":[],\"freigaben\":[{\"id\":\"f\",\"status\":\"\(st)\",\"aufgabe\":\"x\",\"gut\":true}]}") }
  fg("wartet"); m = await modell(); s.wirft = fehler(502, nil); s.tot = 1; let f = m.freigaben[0]; await m.freigabe(f, ja: true); await warte(0.7)
  if m.freigabeFehler.isEmpty { await m.freigabe(f, ja: true) }
  p(m.freigabeFehler["f"] == "Das kam nicht an. Bitte tipp noch einmal.", "Ja bei 502, Karte wartet noch: noch einmal tippen")
  fg("wartet"); m = await modell(); await warte(0.7); s.wirft = fehler(502, nil); s.tot = 1; s.danach = { fg("erledigt") }; await m.freigabe(m.freigaben[0], ja: true); p(m.hinweis == "Erledigt" && m.freigabeFehler.isEmpty, "Ja bei 502, war angekommen: Erledigt")
  fg("wartet"); m = await modell(); await warte(0.7); s.wirft = netz(-1009); s.tot = 99; await m.freigabe(m.freigaben[0], ja: true); p(m.freigabeFehler["f"]?.contains("noch nicht bestätigt") == true && !m.freigabeUnterwegs.contains("f"), "Ja offline: nicht bestätigt")
  s.tot = 0; await m.laden(); p(m.freigabeFehler["f"] == "Das kam nicht an. Bitte tipp noch einmal.", "Ja offline, Verbindung wieder da, wartet noch: klar gesagt")
  fg("wartet"); m = await modell(); await warte(0.7); s.wirft = netz(-1009); s.tot = 99; await m.freigabe(m.freigaben[0], ja: true); s.tot = 0; fg("erledigt"); await m.laden(); p(m.freigabeFehler.isEmpty && m.hinweis == "Erledigt" && s.post.count == 1, "Ja offline, war angekommen: Erledigt, nur einmal gesendet")
  fg("wartet"); m = await modell(); await warte(0.7); s.wirft = fehler(409, "Limit erreicht"); await m.freigabe(m.freigaben[0], ja: true); p(m.freigabeFehler["f"] == "Limit erreicht", "Klares Nein vom Server: der Satz")
  print(gut, "ok,", schlecht, "Fehler"); exit(0)
}
Task { @MainActor in await lauf() }
dispatchMain()
