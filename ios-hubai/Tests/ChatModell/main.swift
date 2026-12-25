// Das echte ChatModell aus Hubai/Nativ.swift gegen einen nachgestellten Server: Fehlerkarte, Nochmal, Ja und Nein bei Aussetzern.
// Nur Beispielwerte, kein Netz. Start über ../chat-modell.test.mjs, eine Zeile „FEHLER“ heißt durchgefallen.
import Foundation
import Dispatch
func fehler(_ c: Int, _ t: String?, _ art: String = "") -> NSError { NSError(domain: "Hubai", code: c, userInfo: [NSLocalizedDescriptionKey: t ?? "Fehler \(c)", "art": art, "satz": t != nil]) }
func netz(_ c: Int) -> NSError { NSError(domain: NSURLErrorDomain, code: c, userInfo: [NSLocalizedDescriptionKey: "Netzfehler \(c)"]) }
func j(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }
@MainActor final class S { var chat = [String: Any](); var post: [[String: Any]] = []; var wirft: NSError?; var danach: (() -> Void)?; var tot = 0; var haengt = 0.0; var langsam = 0.0, dauert = 0.0, apps = 0 }
@MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
@MainActor var gut = 0, schlecht = 0
@MainActor func p(_ b: Bool, _ t: String) { print(b ? "ok    " : "FEHLER", t); if b { gut += 1 } else { schlecht += 1 } }
@MainActor func lauf() async {
  let s = S(); let jetzt = Date().timeIntervalSince1970 * 1000
  HubaiAPI.antwort = { t, d in
    if t == "chat" { if s.haengt > 0 { try? await Task.sleep(nanoseconds: UInt64(s.haengt * 1e9)); throw netz(-1001) }; if s.tot > 0 { s.tot -= 1; throw netz(-1009) }; let stand = s.chat; if s.langsam > 0 { await warte(s.langsam) }; return stand }
    if t == "apps" { s.apps += 1; await warte(0.05); if s.tot > 0 { s.tot -= 1; throw netz(-1009) }; return s.chat }
    s.post.append(d.merging(["_": t]) { a, _ in a })
    s.danach?()
    if let w = s.wirft { throw w }
    if s.dauert > 0 { await warte(s.dauert) }
    return ["id": "A", "status": "erledigt"]
  }
  func karte(_ bis: Double?, _ zus: String = "") -> [String: Any] {
    j("{\"laeuft\":false,\"titel\":\"T\",\"ki\":\"auto\",\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))},{\"wer\":\"fehler\",\"text\":\"Claude hat sein Kontingent erreicht.\",\"zeit\":\(Int(jetzt - 50000)),\"teil\":\"Schon halb\",\"laufId\":\"l1\",\"abo\":{\"id\":\"k1\",\"von\":\"claude\",\"ziele\":[\"chatgpt\",\"gemini\"]\(bis.map { ",\"bis\":\(Int($0))" } ?? "")\(zus)}}]}")
  }
  func modell() async -> ChatModell { s.post = []; s.wirft = nil; s.danach = nil; s.tot = 0; s.haengt = 0; s.langsam = 0; s.dauert = 0; let m = ChatModell(id: "A", titel: ""); m.neuesAussehen = true; await m.laden(); return m }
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
  // KI-Karte zu einem Auftrag aus dem Live-Gespräch, danach noch Mitgeschriebenes
  var gespraech = karte(jetzt + 3.6e6); var verlauf = gespraech["nachrichten"] as! [[String: Any]]; verlauf[0]["live"] = true; verlauf[0]["liveAuftrag"] = true
  verlauf += [j("{\"wer\":\"du\",\"text\":\"Okay, tschüss.\",\"zeit\":\(Int(jetzt - 40000)),\"live\":true}"), j("{\"wer\":\"claude\",\"text\":\"Tschüss.\",\"zeit\":\(Int(jetzt - 39000)),\"live\":true}")]
  gespraech["nachrichten"] = verlauf; s.chat = gespraech; m = await modell()
  p(m.letzteNachricht?.abo?.id == "k1" && m.ohneReaktion == nil, "Nach „tschüss“ bleibt die KI-Karte dran"); await m.erneut(m.letzteNachricht!, mit: "gemini"); p(s.post.count == 1 && s.post[0]["abo"] as? String == "k1", "und ihr Knopf sendet genau einmal")
  verlauf.append(j("{\"wer\":\"du\",\"text\":\"Neue Frage\",\"zeit\":\(Int(jetzt - 30000))}")); gespraech["nachrichten"] = verlauf; s.chat = gespraech; m = await modell(); await m.erneut(m.nachrichten[1], mit: "gemini")
  p(m.letzteNachricht?.text == "Neue Frage" && s.post.isEmpty, "Nach einer neuen Frage nicht mehr")
  // Hat Hubai inzwischen einen geteilten Link geprüft, steht dessen Ergebnis nur dazwischen: Karte und Taste bleiben dran.
  let link: [String: Any] = ["wer": "claude", "text": "Zu deinem geteilten Link: …", "zeit": jetzt - 1000, "geteilt": true]
  var geteilt = karte(jetzt + 3.6e6); geteilt["nachrichten"] = (geteilt["nachrichten"] as! [[String: Any]]) + [link]; s.chat = geteilt
  m = await modell(); p(m.nachrichten.last!.geteilt && m.letzteNachricht?.abo?.id == "k1", "Nach einem geteilten Link bleibt die KI-Karte dran")
  await m.nochmal(chat: m.id, stand: m.antwortStand, antwort: m.nachrichten.last!); p(s.post.isEmpty, "Unter dem Link-Ergebnis geht nie ein alter Auftrag noch einmal hinaus")
  s.chat = ["laeuft": false, "nachrichten": [["wer": "du", "text": "Offen", "zeit": jetzt - 60000], link]]
  m = await modell(); p(m.ohneReaktion?.text == "Offen", "Nach einem geteilten Link bleibt „Nochmal senden“")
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
  // VoiceOver: Neues wird angesagt, beim Öffnen des Chats aber nichts
  fg("wartet"); Ansage.gesagt = []; m = await modell(); p(Ansage.gesagt.isEmpty, "Beim Öffnen keine Ansage"); fg("ja"); await m.laden(); Ansage.gesagt = []
  fg("wartet"); await m.laden(); await m.laden(); p(Ansage.gesagt == ["Hubai braucht dein Ja."], "Neue Ja-Karte: einmal angesagt")
  s.chat = j("{\"laeuft\":true,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))}]}"); m = await modell(); Ansage.gesagt = []
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))},{\"wer\":\"claude\",\"text\":\"Hi\",\"zeit\":\(Int(jetzt))}]}")
  await m.laden(); await m.laden(); p(Ansage.gesagt == ["Hubai hat geantwortet."], "Antwort fertig: einmal angesagt")
  s.chat["laeuft"] = true; await m.laden(); Ansage.gesagt = []; s.chat = karte(jetzt + 3.6e6); await m.laden(); p(Ansage.gesagt == ["Hubai konnte nicht antworten."], "Fehlerkarte: angesagt")
  s.chat["laeuft"] = true; await m.laden(); Ansage.gesagt = []; s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))},{\"wer\":\"claude\",\"text\":\"Ich\",\"zeit\":\(Int(jetzt)),\"gestoppt\":true}]}")
  await m.laden(); p(Ansage.gesagt == ["Hubai wurde gestoppt."], "Nach Stopp: nicht „geantwortet“"); s.chat["laeuft"] = true; await m.laden(); Ansage.gesagt = []; s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt))}]}"); await m.laden(); p(Ansage.gesagt.isEmpty, "Ende ohne Antwort: auch nicht")
  s.chat = karte(jetzt + 3.6e6); m = await modell(); s.wirft = fehler(409, "Hubai antwortet noch."); Ansage.gesagt = []; await m.erneut(m.nachrichten.last!, mit: "gemini"); p(Ansage.gesagt == ["Hubai antwortet noch."], "Grund an der Karte: einmal angesagt")
  // Klare Absage, sofort noch einmal getippt: Die Sperre gehört dem zweiten Tipp, auch wenn der erste erst danach fertig wird
  s.chat = karte(jetzt + 3.6e6); m = await modell(); n = m.nachrichten.last!; s.wirft = fehler(409, "Hubai antwortet noch."); s.langsam = 0.6
  let erster = Task { await m.erneut(n, mit: "claude") }; await warte(0.2); s.wirft = nil; s.dauert = 1.5
  let zweiter = Task { await m.erneut(n, mit: "gemini") }; await erster.value; await warte(0.1); await m.erneut(n, mit: "chatgpt")
  p(m.sendet && s.post.count == 2, "Zweiter Tipp unterwegs: gesperrt, kein dritter"); await zweiter.value; p(!m.sendet, "danach wieder frei")
  // Sehr langsames Netz bei laufendem Takt: Nachsehen und normaler Abruf verwerfen sich nicht gegenseitig
  fg("wartet"); m = await modell(); await warte(0.7); s.langsam = 4; m.start(); await warte(0.5); s.wirft = netz(-1005); s.danach = { fg("ja") }; ab = Date(); await m.freigabe(m.freigaben[0], ja: true)
  p(m.freigabeFehler.isEmpty && m.freigaben[0].status == "ja" && Date().timeIntervalSince(ab) < 6, "4 s je Abruf: nach \(Int(Date().timeIntervalSince(ab))) s der wahre Stand"); m.stopp()
  // Ein Abruf von vor dem Tipp kennt sein Ja nicht und zählt nicht
  fg("wartet"); m = await modell(); await warte(0.7); s.langsam = 1; let alt = Task { await m.laden() }; await warte(0.5); s.wirft = netz(-1005); s.danach = { fg("ja") }; await m.freigabe(m.freigaben[0], ja: true); await alt.value
  p(m.freigabeFehler.isEmpty && m.freigaben[0].status == "ja", "Alter Abruf von vor dem Ja zählt nicht")
  // Nach dem Nachsehen läuft der normale Takt weiter
  fg("wartet"); m = await modell(); await warte(0.7); m.start(); await warte(0.3); s.wirft = netz(-1005); await m.freigabe(m.freigaben[0], ja: true); s.wirft = nil; fg("ja"); await warte(2.5)
  p(m.freigaben[0].status == "ja", "Nach dem Nachsehen lädt der Chat von selbst weiter"); m.stopp()
  // Karte [[app:id]]
  s.tot = 0; s.apps = 0; let alle = EigeneApps.shared
  s.chat = j("{\"apps\":[{\"id\":\"kasse\",\"name\":\"Kasse\",\"symbol\":\"beleg\",\"farbe\":2,\"installiert\":true},{\"id\":\"um\",\"name\":\"Alt\",\"symbol\":\"stern\",\"farbe\":0,\"installiert\":true,\"entwurf\":{\"name\":\"Neu\",\"symbol\":\"pfote\",\"farbe\":4}},{\"id\":\"erst\",\"name\":\"Erst\",\"symbol\":\"gibtsnicht\",\"farbe\":9,\"installiert\":false,\"entwurf\":{\"name\":\"Erst\",\"symbol\":\"gibtsnicht\",\"farbe\":9}},{\"id\":\"kaputt\"}]}")
  async let a1: Void = alle.laden(); async let a2: Void = alle.laden(); _ = await (a1, a2); p(s.apps == 1 && alle.apps.count == 3, "Zwei App-Karten, ein Abruf")
  p(alle.apps["kasse"].map { [$0.name, $0.symbol, $0.unter] } == ["Kasse", "doc.plaintext.fill", "App öffnen"] && alle.apps["kasse"]?.farbe == 2, "Installierte App")
  p(alle.apps["um"].map { [$0.name, $0.symbol, $0.unter] } == ["Neu", "pawprint.fill", "Neue Fassung ansehen"], "Neue Fassung geht vor")
  p(alle.apps["erst"].map { [$0.symbol, $0.unter] } == ["star.fill", "Vorschau ansehen und installieren"] && alle.apps["erst"]?.farbe == 3, "Erste Vorschau, unbekanntes Zeichen")
  await warte(3.1); s.tot = 1; await alle.laden(); p(alle.apps.count == 3, "Funkloch: letzter Stand bleibt"); s.chat = j("{\"apps\":[]}"); await alle.laden(); p(s.apps == 3 && alle.apps.isEmpty, "danach wieder frei, entfernte App verschwindet")
  p(EigeneApp.gueltig("mein-plan2") && !["a", "A1", "1a", "x_y", "a/b"].contains(where: EigeneApp.gueltig), "Nur echte Kennungen")
  p([404, 403, 200].allSatisfy(BildLader.endgueltig) && ![0, 401, 408, 429, 500, 502, 503].contains(where: BildLader.endgueltig), "Fehlendes Bild gilt, Aussetzer nicht")
  print(gut, "ok,", schlecht, "Fehler"); exit(0)
}
Task { @MainActor in await lauf() }
dispatchMain()
