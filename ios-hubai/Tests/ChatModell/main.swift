// Das echte ChatModell aus Hubai/Nativ.swift gegen einen nachgestellten Server: Fehlerkarte, Nochmal, Ja und Nein bei Aussetzern.
// Nur Beispielwerte, kein Netz. Start über ../chat-modell.test.mjs, eine Zeile „FEHLER“ heißt durchgefallen.
import Foundation
import Dispatch
func fehler(_ c: Int, _ t: String?, _ art: String = "") -> NSError { NSError(domain: "Hubai", code: c, userInfo: [NSLocalizedDescriptionKey: t ?? "Fehler \(c)", "art": art, "satz": t != nil]) }
func netz(_ c: Int) -> NSError { NSError(domain: NSURLErrorDomain, code: c, userInfo: [NSLocalizedDescriptionKey: "Netzfehler \(c)"]) }
func j(_ s: String) -> [String: Any] { try! JSONSerialization.jsonObject(with: Data(s.utf8)) as! [String: Any] }
@MainActor final class S { var festhalten = false; var spaeter: CheckedContinuation<Void, Never>?; var chat = [String: Any](); var post: [[String: Any]] = []; var wirft: NSError?; var danach: (() -> Void)?; var tot = 0; var haengt = 0.0; var langsam = 0.0, dauert = 0.0, apps = 0; var fragen: [[String: Any]] = []; var antwort: [String: Any]? }
@MainActor func warte(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }
@MainActor var gut = 0, schlecht = 0
@MainActor func p(_ b: Bool, _ t: String) { print(b ? "ok    " : "FEHLER", t); if b { gut += 1 } else { schlecht += 1 } }
@MainActor func pruefeThreadboegen() async {
    let vorher = HubaiAPI.antwort
    defer { HubaiAPI.antwort = vorher }
    let m = ChatModell(id: "projekt:p1", titel: "Wohnung")
    m.neuesAussehen = true
    typealias Zeile = [String: Any]
    // Wie in der App werden die Zahlen aus einer JSON-Antwort gelesen.
    let eins: Zeile = j(#"{"tid":"t1","titel":"Küche","fertig":3,"alle":5}"#)
    let zwei: Zeile = ["tid":"t2", "titel":"Bad"]
    let antwort: Zeile = ["id":"antwort", "wer":"claude", "text":"Ich plane die Küche."]
    let wartet: Zeile = ["id":"threads-dran", "wer":"threads", "threads":[zwei]]
    func bogen(_ liste: [Zeile]) -> Zeile { ["id":"threads-t1", "wer":"threads", "threads":liste] }
    @MainActor func laden(_ liste: [Zeile], aktiv: [Zeile] = []) async {
        HubaiAPI.antwort = { _, _ in ["nachrichten":liste, "aktiveThreads":aktiv, "laeuft":false] }
        await m.laden()
    }
    for aktiv in [[eins], [eins, zwei]] {
        await laden([bogen(aktiv)], aktiv:aktiv)
        p(m.nachrichten.isEmpty && m.zuletzt == nil && m.laufendeThreads(am: Date()).map(\.id) == aktiv.map { $0["tid"] as! String },
          "Im leeren Hauptchat nur die \(aktiv.count) aktiven Ziele über der Eingabe")
        await laden([antwort, bogen(aktiv), wartet], aktiv:aktiv)
        p(m.nachrichten.map(\.id) == ["antwort"] && m.dran.map(\.id) == ["t2"], "Kein Bogen nach der Antwort oder vor wartenden Threads")
    }
    let dazwischen: [Zeile] = [
        ["wer":"du"], ["wer":"system"], ["wer":"fehler"], ["wer":"claude", "text":"  \n"],
        ["wer":"claude", "von":"Koordinator"], ["wer":"claude", "faden":"offen"],
        ["wer":"claude", "geteilt":true], ["wer":"claude", "gestoppt":true], ["wer":"claude", "live":true]
    ]
    for fall in dazwischen {
        let fremd: Zeile = ["id":"andere","text":"Etwas anderes"].merging(fall) { _, neu in neu }
        await laden([bogen([eins]), fremd, antwort])
        p(m.nachrichten.map(\.id) == ["andere","antwort"], "Kein Sprung zur nächsten fremden Antwort über \(fall)")
    }
    await laden([bogen([eins]), wartet, antwort])
    p(m.nachrichten.map(\.id) == ["antwort"] && m.dran.count == 1, "Auch ausgeblendete Zeilen trennen den Bezug")
    await laden([bogen([["titel":"ohne Kennung"]]), antwort])
    p(m.nachrichten.map(\.id) == ["antwort"], "Kein leerer Bogen")
    await laden([bogen([eins]), antwort], aktiv:[eins])
    let start = m.nachrichten.first?.threads.first
    p(m.nachrichten.map(\.id) == ["threads-t1","antwort"] && start?.fertig == 3 && start?.alle == 5 &&
      m.laufendeThreads(am: Date()).first?.id == "t1", "Bezug vor der Antwort mit Fortschritt und aktivem Ziel")
}

// Nur die ausdrücklich gewählte Position, auch bei 24 identischen Texten.
@MainActor func pruefeRueckkehr() async {
    let vorher = HubaiAPI.antwort
    defer { HubaiAPI.antwort = vorher }
    let id = "projekt:bc12345678/de12345678"
    let m = ChatModell(id:id, titel:"Probe")
    m.neuesAussehen = true
    let liste = Array(repeating:["text":"Identischer Punkt","stand":"offen"], count:24)
    var gleich = false, antwort = 21, zahl = 0
    HubaiAPI.antwort = { weg, daten in
        precondition(weg == "chat" && !String(describing:daten).contains("Identischer Punkt"))
        zahl += 1
        var r: [String:Any] = gleich ? ["gleich":true, "marke":"m1"] :
          ["id":id,"art":"thread","projekt":["id":"bc12345678","name":"Garten"],
           "titel":"Pflanzen","nachrichten":[],"laeuft":false,"marke":"m1","checkliste":liste]
        if let anfrage = daten["universum"] as? String {
            r["universum"] = ["anfrage":anfrage,"aktivMs":0,"punkt":antwort] as [String:Any]
        }
        return r
    }
    await m.laden()
    gleich = true
    let erste = m.punktwahl(20)!
    @MainActor func zeige() async -> ChatModell.Einzelnachweis {
        m.imUniversumZeigen(m.menueStand, punkt:m.punktwahl(20)!)
        await m.laden(takt:true)
        return m.einzelnachweis!
    }
    @MainActor func antippen(_ n: ChatModell.Einzelnachweis, _ nr:Int=21) -> Bool {
        m.punktAntippen(ziel:n.ziel, seit:n.seit, position:nr)
    }
    @MainActor func sichtbar() -> [ChatModell.Punktwahl?] {
        liste.indices.map { m.punktwahl($0) }
    }
    @MainActor func nehmen(_ n: ChatModell.Einzelnachweis) -> ChatModell.Punktwahl? {
        _ = m.rueckkehrOeffnen(ziel:n.ziel)
        return m.rueckkehrNehmen(ziel:n.ziel, sichtbar:sichtbar())
    }
    var n = await zeige()
    let beginn = zahl
    p(!antippen(n,20) && !antippen(n,Int.min) && !antippen(n,Int.max), "Keine fremde Position")
    p(!m.punktAntippen(ziel:UUID(),seit:n.seit,position:21), "Kein fremdes Blatt")
    p(antippen(n) && !antippen(n) && m.universumZiel == nil, "Genau ein Wechsel")
    p(m.rueckkehrNehmen(ziel:n.ziel, sichtbar:sichtbar()) == nil, "Kein Sprung vor dem Öffnen")
    p(!m.rueckkehrOeffnen(ziel:UUID()), "Kein Öffnen eines anderen Ziels")
    p(m.rueckkehrOeffnen(ziel:n.ziel) && !m.rueckkehrOeffnen(ziel:n.ziel), "Nur ein Öffnen")
    p(m.rueckkehrNehmen(ziel:UUID(), sichtbar:sichtbar()) == nil, "Keine fremde Rückmeldung")
    p(nehmen(n) == erste && nehmen(n) == nil, "Punkt 21 genau einmal bei 24 gleichen Namen")
    p(zahl == beginn, "Kein zusätzliches Nachladen")
    for versuch in 0...2 {
        n = await zeige()
        precondition(antippen(n) && m.rueckkehrOeffnen(ziel:n.ziel))
        var zeilen = sichtbar()
        if versuch == 0 { zeilen.removeLast(4) }
        if versuch == 1 { zeilen[20] = zeilen[19] }
        if versuch == 2 { zeilen[20] = nil }
        p(m.rueckkehrNehmen(ziel:n.ziel, sichtbar:zeilen) == nil && nehmen(n) == nil,
          "Veränderte Ansicht verbraucht Sprung ohne Nachholen")
    }
    n = await zeige()
    precondition(antippen(n) && m.rueckkehrOeffnen(ziel:n.ziel))
    await m.laden(takt:true)
    p(nehmen(n) == nil, "Zwischen Blatt und Erscheinen zählt auch ein gleicher Abruf")
    n = await zeige()
    precondition(antippen(n) && m.rueckkehrOeffnen(ziel:n.ziel))
    m.rueckkehrVerwerfen(ziel:n.ziel)
    p(nehmen(n) == nil, "Manuell geöffnete Liste springt nicht")
    n = await zeige()
    m.universumSchliessen()
    p(!antippen(n) && nehmen(n) == nil, "Normales Schließen wählt nichts")
    n = await zeige()
    await m.laden(takt:true)
    p(!antippen(n) && m.bestaetigterPunkt == 21, "Alter Tipp ist nach erneuter Bestätigung ungültig")
    n = m.einzelnachweis!
    precondition(antippen(n))
    await m.laden(takt:true)
    p(nehmen(n) == nil, "Unveränderter Abruf während des Wechsels verwirft den Tipp")
    n = await zeige()
    precondition(antippen(n))
    m.universumSchliessen()
    p(nehmen(n) == nil, "Abbruch zwischen beiden Blättern")
    antwort = 20
    n = await zeige()
    p(!antippen(n) && nehmen(n) == nil, "Falsche Position vom Server")
    m.universumSchliessen()
    antwort = 21
    n = await zeige()
    precondition(antippen(n))
    m.imUniversumZeigen(m.menueStand)
    m.universumSchliessen()
    p(nehmen(n) == nil, "Kein Nachholen nach erneutem Öffnen")
    n = await zeige()
    precondition(antippen(n))
    gleich = false
    await m.laden()
    p(m.punktwahl(20) != erste && nehmen(n) == nil, "Neue Liste mit identischen Texten")
    gleich = true
    n = await zeige()
    await warte(2.0)
    precondition(antippen(n))
    precondition(m.rueckkehrOeffnen(ziel:n.ziel))
    await warte(3.2)
    p(nehmen(n) == nil, "Tipp verlängert die Frist seit Versand nicht")
    n = await zeige()
    await warte(5.1)
    p(!antippen(n) && nehmen(n) == nil, "Tipp nach Ablauf verworfen")
    m.universumSchliessen()
    n = await zeige()
    precondition(antippen(n))
    gleich = false
    m.wechseln("projekt:bc12345678/abcdef1234")
    m.wechseln(id)
    await warte(0.1)
    await m.laden()
    p(m.menueStand != erste.stand && m.punktwahl(20) != nil && nehmen(n) == nil, "A nach B nach A")
    gleich = true
    n = await zeige()
    precondition(antippen(n))
    m.sperren()
    p(nehmen(n) == nil, "Gesperrt")
}

@MainActor func pruefePunktwahl() async {
  let vorher = HubaiAPI.antwort
  defer { HubaiAPI.antwort = vorher }
  let id = "projekt:bc12345678/de12345678"
  let m = ChatModell(id:id, titel:"Probe")
  m.neuesAussehen = true
  let a = ["text":"Nur im Chat A","stand":"offen"]
  let b = ["text":"Nur im Chat B","stand":"offen"]
  let c = ["text":"Früher aktiv","stand":"laeuft"]
  var liste = [a,b,c], marke = "m1"
  var gleich = false, antwort: Any? = 2, falsch = false, wechsel = false, fehler = false, pause = false
  var fragen = [[String:Any]]()
  var letzte: String?
  HubaiAPI.antwort = { weg, daten in
    precondition(weg == "chat" && !String(describing:daten).contains("Nur im Chat"))
    precondition(m.bestaetigterPunkt == nil)
    fragen.append(daten)
    if fehler { throw netz(-1009) }
    var r: [String:Any] = gleich ? ["gleich":true, "marke":marke] :
      ["id":id,"art":"thread","projekt":["id":"bc12345678","name":"Garten"],
       "titel":"Pflanzen","nachrichten":[],"laeuft":true,"marke":marke,"checkliste":liste]
    if let anfrage = daten["universum"] as? String {
      precondition(anfrage != letzte)
      var beleg: [String:Any] = ["anfrage":falsch ? letzte ?? "alt" : anfrage,"aktivMs":1900]
      if let antwort { beleg["punkt"] = antwort }
      r["universum"] = beleg
      letzte = anfrage
    }
    if wechsel { m.universumSchliessen(); m.imUniversumZeigen(m.menueStand) }
    if pause { m.universumSchliessen() }
    return r
  }
  await m.laden()
  p(m.punktwahl(-1) == nil && m.punktwahl(2) == nil && m.punktwahl(3) == nil, "Nur ursprünglich offene Positionen")
  m.imUniversumZeigen(m.menueStand)
  gleich = true
  await m.laden(takt:true)
  p(fragen.last?["punkt"] == nil && m.bestaetigterPunkt == nil, "Keine automatische Auswahl beim Titelaufruf")
  m.universumSchliessen()
  let wahl = m.punktwahl(1)!
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  for _ in 0..<2 {
    await m.laden(takt:true)
    p(fragen.last?["punkt"] as? Int == 2 && m.bestaetigterPunkt == 2 &&
      m.einzelnachweis?.aktivMs == 1900, "Nur ausdrückliche Auswahl beim nächsten Abruf mit eigener Kennung")
  }
  falsch = true
  await m.laden(takt:true)
  p(m.bestaetigterPunkt == nil && m.einzelnachweis == nil, "Alte Kennung verwirft beide Belege")
  falsch = false
  await m.laden(takt:true)
  p(fragen.last?["punkt"] == nil && m.bestaetigterPunkt == nil && m.einzelnachweis != nil, "Nur der Titel kehrt zurück")
  for wert: Any? in [nil, true, 1, 2.1, "2", [2]] {
    m.universumSchliessen()
    m.imUniversumZeigen(m.menueStand, punkt:wahl)
    antwort = wert
    await m.laden(takt:true)
    p(fragen.last?["punkt"] as? Int == 2 && m.bestaetigterPunkt == nil &&
      m.einzelnachweis?.aktivMs == 1900, "Ungültige Position lässt nur den Titel stehen")
  }
  antwort = 2
  m.universumSchliessen()
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  wechsel = true
  await m.laden(takt:true)
  wechsel = false
  p(m.bestaetigterPunkt == nil && m.einzelnachweis == nil, "Schließen und Wiederöffnen während der Anfrage")
  // ChatAnsicht verliert die Aktivität, ehe das Zielblatt erscheinen kann.
  m.universumSchliessen()
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  m.universumSchliessen()
  await m.laden(takt:true)
  p(fragen.last?["punkt"] == nil && fragen.last?["universum"] == nil && m.universumZiel == nil,
    "Pause vor dem ersten Takt entfernt die vorgemerkte Auswahl")
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  pause = true
  await m.laden(takt:true)
  pause = false
  p(fragen.last?["punkt"] as? Int == 2 && m.bestaetigterPunkt == nil &&
    m.einzelnachweis == nil && m.universumZiel == nil, "Pause während des ersten Takts verwirft die Antwort")
  await m.laden(takt:true)
  p(fragen.last?["punkt"] == nil && fragen.last?["universum"] == nil, "Keine Auswahl bei Rückkehr in den Chat")
  m.universumSchliessen()
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  fehler = true
  await m.laden(takt:true)
  fehler = false
  await m.laden(takt:true)
  p(fragen.last?["punkt"] == nil && m.bestaetigterPunkt == nil, "Nach Funkloch keine Wiederaufnahme der Auswahl")
  m.universumSchliessen()
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  gleich = false
  marke = "m2"; liste = [b,a,c]
  await m.laden(takt:true)
  marke = "m1"; liste = [a,b,c]
  await m.laden(takt:true)
  p(m.bestaetigterPunkt == nil && m.einzelnachweis != nil, "Volle Antwort gibt keine alte Position frei")
  m.universumSchliessen()
  m.imUniversumZeigen(m.menueStand, punkt:wahl)
  p(m.universumZiel == nil, "Auch vor dem Öffnen gilt der Wechsel m1 zu m2 zu m1")
  for defekt in [[["stand":"offen"],a,b],[a,b,["text":" ","stand":"offen"]],
                 [a,b,["text":"X","stand":"offen","intern":"ja"]],[a,b,["text":"X","stand":"neu"]]] {
    liste = defekt
    await m.laden()
    p(m.punktwahl(1) == nil, "Fehlende, verkürzte und unbekannte Nachbarzeilen")
  }
  liste = [a,b,c]
  await m.laden()
  m.imUniversumZeigen(m.menueStand, punkt:m.punktwahl(1)!)
  gleich = true
  await m.laden(takt:true)
  p(m.bestaetigterPunkt == 2, "Erneute bewusste Auswahl")
  m.sperren()
  p(m.bestaetigterPunkt == nil && m.punktwahl(1) == nil, "Sperre verwirft Punkt und Auswahl")
}

@MainActor func pruefeAnhangfolge() async {
  let vorher = HubaiAPI.antwort
  defer { HubaiAPI.antwort = vorher }
  let x = "A/\u{00C4}hre.txt", y = "A/A\u{0308}hre.txt"
  let zeit = 1_798_492_000_050.0
  let id = "projekt:bc12345678/de12345678"
  let m = ChatModell(id:id, titel:"Probe")
  m.neuesAussehen = true
  let oben = "1798492000050-du", unten = oben + "-1"
  func zeile(_ z: String, _ dateien: [String]) -> [String:Any] {
    ["wer":"du","id":z,"zeit":zeit,"text":"Mai","anhaenge":dateien]
  }
  var stand = 0
  let folgen = [[zeile(oben,[x])], [zeile(oben,[y])], [zeile(oben,[x]),zeile(unten,[y])]]
  HubaiAPI.antwort = { weg, daten in
    precondition(weg == "chat" && daten["id"] as? String == id)
    if stand == 2 { precondition(daten["ab"] as? Int == 0) }
    defer { stand += 1 }
    let antwort: [String:Any] = ["id":id,"titel":"Probe","art":"thread","projekt":["id":"bc12345678","name":"Garten"],
            "laeuft":false,"ab":stand == 2 ? 0 : 50,"marke":"m\(stand)","nachrichten":folgen[stand]]
    return try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: antwort)) as! [String:Any]
  }
  await m.laden()
  guard let a = m.nachrichten.first, m.aeltere, a.anhaenge.count == 1 else { p(false,"Erster Ausschnitt mit Anhang fehlt"); return }
  await m.laden(takt:true)
  guard let b = m.nachrichten.first, m.aeltere, b.anhaenge.count == 1 else { p(false,"Zweiter Ausschnitt mit Anhang fehlt"); return }
  p(x == y && a != b && a.anhaenge[0].utf8.elementsEqual(x.utf8) && b.anhaenge[0].utf8.elementsEqual(y.utf8),
    "Gleich aussehende Dateipfade bleiben auf dem Server verschieden")
  let stelle = await m.aeltereLaden()
  guard m.nachrichten.count == 2, m.nachrichten[1].anhaenge.count == 1 else { p(false,"Älterer Ausschnitt fehlt"); return }
  p(stand == 3 && stelle == unten && m.nachrichten[1].anhaenge[0].utf8.elementsEqual(y.utf8),
    "Lesestelle bleibt beim Anhang, wenn die alte Kennung einem zeitgleichen Beitrag gehört")
  let z = m.nachrichten[1]
  var text = b, spaeterText = z
  text.anhaenge = []
  spaeterText.anhaenge = []
  p(text.lesestelle(in:[a,spaeterText]) == unten && text.lesestelle(in:[a]) == nil &&
    text.lesestelle(in:[text,spaeterText]) == nil, "Textstelle springt weder auf fremden Anhang noch auf mehrdeutigen Text")
  let eins = ChatNachricht(id:oben, wer:"claude", text:"[[datei:\(x)]]", ki:nil, zeit:zeit)
  let zwei = ChatNachricht(id:oben, wer:"claude", text:"[[datei:\(y)]]", ki:nil, zeit:zeit)
  p(eins != zwei && eins.lesestelle(in:[zwei]) == nil, "Eingebettete Dateipfade werden bytegenau verglichen")
  let lokal = ChatNachricht(id:"lokal-xyz",wer:"du",text:"Film",ki:nil,anhaenge:[x],kennung:"xyz",sende:.sendet)
  let angekommen = ChatNachricht(id:"server",wer:"du",text:"Film",ki:nil,anhaenge:[x],zeit:zeit,kennung:"xyz")
  let andererText = ChatNachricht(id:"text",wer:"du",text:"Bild",ki:nil,anhaenge:[x],zeit:zeit,kennung:"xyz")
  p(lokal.lesestelle(in:[angekommen]) == "server" && lokal.lesestelle(in:[andererText]) == nil &&
    lokal.lesestelle(in:[angekommen,andererText]) == nil, "Lokale Karte folgt nur der eindeutig bestätigten gleichen Sendung")
  var aufnahme = lokal, fertig = andererText
  aufnahme.sende = .mitschrift
  aufnahme.sprache = true
  fertig.sprache = true
  p(aufnahme.lesestelle(in:[fertig]) == fertig.id && aufnahme.lesestelle(in:[andererText]) == nil,
    "Während der lokalen Mitschrift darf der Text der eindeutigen Sprachnachricht noch wechseln")
  aufnahme.sende = .sendet
  p(aufnahme.lesestelle(in:[fertig]) == nil, "Beim Versand gilt wieder der endgültige Wortlaut")
  let teilX = ChatNachricht(id:"teil",wer:"fehler",text:"Abbruch",ki:nil,teil:eins.text)
  let teilY = ChatNachricht(id:"teil",wer:"fehler",text:"Abbruch",ki:nil,teil:zwei.text)
  p(teilX != teilY && teilX.lesestelle(in:[teilY]) == nil, "Datei im Antwortteil bleibt bytegenau")
  for (quelle,ziel) in [("neu","A"),("projekt:p1/neu","projekt:p1/t9")] {
    let m = ChatModell(id:quelle,titel:"Probe")
    m.neuesAussehen = true
    guard let k = m.beginnen("Film",anhaenge:[x]), let lokal = m.nachrichten.last else {
      p(false,"Lokaler Erstversand fehlt"); return
    }
    p(!m.ersteKarteBleibt(lokal,in:quelle), "Vor Bestätigung keine Ausnahme")
    HubaiAPI.antwort = { weg, _ in
      if weg != "chat" { return ["ok":true,"id":ziel,"kennung":k] }
      let n: [String:Any] = ["id":"erste","wer":"du","text":"Film","kennung":k,"zeit":zeit,"anhaenge":[x]]
      return ["id":ziel,"laeuft":false,"nachrichten":[n]]
    }
    let ok = await m.ausfuehren(k)
    p(ok && m.id == ziel && m.nachrichten.first?.id == "erste" && m.ersteKarteBleibt(lokal,in:ziel) &&
      m.ersteKarteBleibt(m.nachrichten.first,in:ziel), "Erste Sendung behält den Player trotz endgültiger Chatkennung")
    var falsch = lokal
    falsch.anhaenge = [y]
    p(!m.ersteKarteBleibt(falsch,in:ziel) && !m.ersteKarteBleibt(lokal,in:quelle) &&
      !m.ersteKarteBleibt(angekommen,in:ziel), "Ausnahme gilt nur für den ausgewählten Anhang und die richtige Sendung")
    m.wechseln("B")
    m.wechseln(ziel)
    await m.laden()
    p(!m.ersteKarteBleibt(lokal,in:ziel), "Echter Chatwechsel hebt den ersten Versand auf")
    m.sperren()
    p(!m.ersteKarteBleibt(lokal,in:ziel), "Sperre verwirft den ersten Versand")
  }
  let live = ChatModell(id:id,titel:"Probe")
  live.neuesAussehen = true
  for pfad in [x,y,x] {
    let karte = "[[datei:\(pfad).mov]]"
    HubaiAPI.antwort = { _, _ in ["laeuft":true,"entwurf":karte,"nachrichten":[[String:Any]]()] }
    await live.laden(takt:true)
    p(live.entwurf.utf8.elementsEqual(karte.utf8), "Laufende Antwort übernimmt die aktuelle Datei bytegenau")
  }
  let bogen = ChatNachricht(id:"threads-links",wer:"threads",text:"",ki:nil)
  let anderer = ChatNachricht(id:"threads-rechts",wer:"threads",text:"",ki:nil)
  let falsch = ChatNachricht(id:bogen.id,wer:"du",text:"",ki:nil)
  p(bogen.lesestelle(in:[anderer,bogen]) == bogen.id && bogen.lesestelle(in:[anderer]) == nil &&
    bogen.lesestelle(in:[falsch]) == nil && bogen.lesestelle(in:[bogen,falsch]) == nil,
    "Mehrere Threadbögen behalten die eindeutige Stelle ohne Sendezeit")
  let links = ThreadZeile(["tid":"links"])!, rechts = ThreadZeile(["tid":"rechts"])!
  var einzeln = bogen, davor = anderer
  einzeln.threads = [links]
  davor.threads = [rechts]
  var gemeinsam = davor
  gemeinsam.threads = [rechts,links]
  p(einzeln.lesestelle(in:[davor,einzeln]) == einzeln.id && einzeln.lesestelle(in:[gemeinsam]) == gemeinsam.id &&
    einzeln.lesestelle(in:[davor]) == nil && einzeln.lesestelle(in:[einzeln,gemeinsam]) == nil,
    "Der erste Thread identifiziert auch den zusammengeführten Bogen")
  for ersatz in [zeit, nil, 0.0] as [Double?] {
    let imp = ChatModell(id:id, titel:"Import")
    func importZeile(_ i: Int) -> [String:Any] {
      var n: [String:Any] = ["wer":"du","id":"0-du-\(i)","text":"Ja"]
      if let ersatz { n["zeit"] = ersatz }
      return n
    }
    let oben = importZeile(50), davor = importZeile(12)
    HubaiAPI.antwort = { _, daten in
      let alt = daten["ab"] != nil
      let antwort: [String:Any] = ["laeuft":false,"ab":alt ? 0 : 50,"nachrichten":alt ? [davor,oben] : [oben]]
      return try JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: antwort)) as! [String:Any]
    }
    await imp.laden()
    let ort = await imp.aeltereLaden()
    guard let alt = imp.nachrichten.first, let ziel = imp.nachrichten.last, imp.nachrichten.count == 2
      else { p(false,"Importfenster unvollständig"); return }
    let ersetzt = ChatNachricht(id:ziel.id,wer:"du",text:"Nein",ki:nil,zeit:ziel.zeit,importStelle:ziel.importStelle)
    p(ort == (ersatz == 0 ? nil : "0-du-50") && ziel.lesestelle(in:[alt]) == nil && ziel.lesestelle(in:[ersetzt]) == nil &&
      ziel.lesestelle(in:[ziel,ziel]) == nil, "Absolute Importposition bleibt erhalten, Zeitwert null bleibt mehrdeutig")
  }
  p(b.lesestelle(in:[a]) == nil && b.lesestelle(in:[b,z]) == nil && b.lesestelle(in:[a,b]) == nil,
    "Kein Sprung bei entferntem Anhang, gleichem Inhalt oder doppelter Zielkennung")
  var fremd = z
  fremd.kennung = "andere-Sendung"
  var spaeter = z
  spaeter.zeit = zeit + 1
  p(b.lesestelle(in:[fremd,spaeter]) == nil, "Fremde Sendung und andere Zeit sind keine Lesestelle")
  let alt = ChatNachricht.dateiPlaetze([x,y,x,"B/Mai.pdf"])
  let neu = ChatNachricht.dateiPlaetze(["B/Mai.pdf",y,x,x])
  p(Set(alt.map(\.id)).count == 4 && neu.map(\.id) == [alt[3].id,alt[1].id,alt[0].id,alt[2].id],
    "Dateikarten haben getrennte und bei Umsortierung stabile Kennungen")
}

@MainActor func lauf() async {
  let s = S(); let jetzt = Date().timeIntervalSince1970 * 1000
  HubaiAPI.antwort = { t, d in
    if t == "chat" { s.fragen.append(d); if s.haengt > 0 { try? await Task.sleep(nanoseconds: UInt64(s.haengt * 1e9)); throw netz(-1001) }; if s.tot > 0 { s.tot -= 1; throw netz(-1009) }; let stand = s.chat; if s.festhalten { s.festhalten = false; await withCheckedContinuation { s.spaeter = $0 } }; if s.langsam > 0 { await warte(s.langsam) }; return stand }
    if t == "apps" { s.apps += 1; await warte(0.05); if s.tot > 0 { s.tot -= 1; throw netz(-1009) }; return s.chat }
    s.post.append(d.merging(["_": t]) { a, _ in a })
    s.danach?()
    if let w = s.wirft { throw w }
    if s.dauert > 0 { await warte(s.dauert) }
    if let a = s.antwort { return a }
    if t == "chat-loeschen" { return ["ok": true] }
    return ["id": "A", "status": "erledigt"]
  }
  func karte(_ bis: Double?, _ zus: String = "") -> [String: Any] {
    j("{\"laeuft\":false,\"titel\":\"T\",\"ki\":\"auto\",\"nachrichten\":[{\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt - 60000))},{\"wer\":\"fehler\",\"text\":\"Claude hat sein Kontingent erreicht.\",\"zeit\":\(Int(jetzt - 50000)),\"teil\":\"Schon halb\",\"laufId\":\"l1\",\"abo\":{\"id\":\"k1\",\"von\":\"claude\",\"ziele\":[\"chatgpt\",\"gemini\"]\(bis.map { ",\"bis\":\(Int($0))" } ?? "")\(zus)}}]}")
  }
  func modell() async -> ChatModell { s.post = []; s.wirft = nil; s.danach = nil; s.tot = 0; s.haengt = 0; s.langsam = 0; s.dauert = 0; let m = ChatModell(id: "A", titel: ""); m.neuesAussehen = true; await m.laden(); return m }
  do {
    let vorher = HubaiAPI.antwort
    defer { HubaiAPI.antwort = vorher }
    let id = "projekt:bc12345678/de12345678"
    let m = ChatModell(id: id, titel: "Probe")
    m.neuesAussehen = true
    var gleich = false, fremd = false, fehler = false, aus = false
    var dauer = 1900
    var zahl = 0
    HubaiAPI.antwort = { weg, daten in
      precondition(weg == "chat")
      var r: [String: Any] = gleich ? ["gleich":true, "marke":"m1"] :
          ["id":id, "art":"thread", "projekt":["id":"bc12345678","name":"Garten"],
           "titel":"Pflanzen", "nachrichten":[], "laeuft":true, "marke":"m1"]
      if let frage = daten["universum"] as? String {
        zahl += 1
        if fehler { throw netz(-1009) }
        r["universum"] = ["anfrage": fremd ? "alt" : frage, "aktivMs": dauer] as [String:Any]
        if aus { m.universumSchliessen(); m.imUniversumZeigen(m.menueStand) }
      }
      return r
    }
    await m.laden()
    p(zahl == 0 && m.einzelnachweis == nil, "Thread allein öffnet kein Universum")
    let schritte = m.menueStand
    p(m.universumErlaubt(schritte) && zahl == 0, "Das Angebot im Schritte-Blatt fragt keinen Status an")
    m.neuesAussehen = false
    p(!m.universumErlaubt(schritte), "Kein Wechsel aus dem alten Erscheinungsbild")
    m.neuesAussehen = true
    m.imUniversumZeigen(m.menueStand)
    p(!m.universumErlaubt(schritte) && m.bestaetigterPunkt == nil && zahl == 0,
      "Kein zweites Blatt oder Checklistenpunkt beim Öffnen eines Threads")
    gleich = true
    await m.laden(takt: true)
    p(zahl == 1 && m.einzelnachweis?.aktivMs == 1900 && m.einzelnachweis?.thread == "Pflanzen",
      "Bestätigung beim unveränderten Chat")
    dauer = 0
    await m.laden(takt: true)
    p(m.einzelnachweis?.aktivMs == 0, "Ende trotz gleicher Chatmarke")
    dauer = 3001
    await m.laden(takt: true)
    p(m.einzelnachweis == nil, "Zu lange Frist abgelehnt")
    dauer = 2000; fremd = true
    await m.laden(takt: true)
    p(m.einzelnachweis == nil, "Fremde Bestätigung abgelehnt")
    fremd = false; gleich = false
    await m.laden(takt: true)
    p(m.einzelnachweis?.projekt == "Garten", "Vollantwort bestätigt das ursprüngliche Paar")
    fehler = true
    await m.laden(takt: true)
    p(m.einzelnachweis == nil, "Funkloch löscht Status")
    fehler = false
    await m.laden(takt: true)
    aus = true
    await m.laden(takt: true)
    p(m.universumZiel != nil && m.einzelnachweis == nil, "Beim Schließen und erneuten Öffnen keine späte Antwort")
    aus = false
    await m.laden(takt: true)
    let alt = m.menueStand
    m.wechseln("neu")
    p(!m.universumErlaubt(schritte) && !m.universumErlaubt(m.menueStand),
      "Nach dem Wechsel weder den alten Thread noch den normalen Chat anbieten")
    m.imUniversumZeigen(alt)
    p(m.universumZiel == nil && m.einzelnachweis == nil, "Wechsel verwirft auch die alte Auswahl")
    m.sperren()
  }
  await pruefePunktwahl()
  await pruefeThreadboegen()
  await pruefeRueckkehr()
  await pruefeAnhangfolge()
  // Dieselbe Karte kann im Koordinator einem anderen Thread gehören. Die
  // Zuordnung kommt aus der Antwort, unabhängig von der Liste der Ja-Karten.
  for id in ["projekt:p1", "projekt:p1/t1", "A"] {
    let probe = ChatModell(id: id, titel: "Probe")
    probe.neuesAussehen = true
    let aktiv = j(#"{"laeuft":true,"nachrichten":[],"freigaben":[{"id":"a","status":"wartet"}],"schritte":[{"jetzt":"Prüft den Plan","offen":true}],"wartetAufEigenesJa":false}"#)
    s.chat = aktiv
    await probe.laden()
    p(probe.laeuft && probe.freigaben.first?.wartet == true && probe.arbeitsPause == nil, "\(id) fremde Karte bleibt ohne Pause sichtbar")
    s.chat["wartetAufEigenesJa"] = true
    await probe.laden()
    p(probe.wartetAufEigenesJa && probe.arbeitsPause != nil, "\(id) eigene Karte bei unveränderter Liste")
    s.chat = ["gleich": true]
    await probe.laden(takt: true)
    p(probe.wartetAufEigenesJa && probe.arbeitsPause != nil, "\(id) unveränderter Stand behält die Pause")
    s.chat = aktiv
    let ungueltig: [Any?] = [nil, NSNull(), 0, 1, "false", [false]]
    for wert in ungueltig {
      s.chat["wartetAufEigenesJa"] = wert
      await probe.laden()
      p(probe.wartetAufEigenesJa && probe.arbeitsPause != nil, "\(id) ohne gültiges Bool zählt jede wartende Karte")
    }
    s.chat = aktiv
    s.chat["abrufWartet"] = true
    await probe.laden()
    p(probe.laeuft && probe.abrufWartet && probe.arbeitsPause != nil && !probe.wartetAufEigenesJa, "\(id) Abrufpause trotz fremder Karte")
    s.chat = aktiv
    let hinweis: [String: Any] = id == "A" ? ["wer":"system", "abrufInfo":true] : ["wer":"system", "id":"abruf"]
    s.chat["nachrichten"] = [hinweis]
    await probe.laden()
    p(probe.abrufWartet && probe.arbeitsPause != nil, "\(id) alte Systemnachricht zur Abrufpause")
    s.chat = aktiv
    s.chat.removeValue(forKey: "wartetAufEigenesJa")
    s.chat.removeValue(forKey: "freigaben")
    await probe.laden()
    p(probe.laeuft && !probe.abrufWartet && probe.arbeitsPause == nil, "\(id) Arbeit auf älterem Server wieder sichtbar")
    s.chat["wartetAufEigenesJa"] = true
    await probe.laden()
    p(probe.arbeitsPause != nil && probe.freigaben.isEmpty, "\(id) eigenes Ja auch ohne sichtbare Karte")
    let beantwortet = j(#"{"laeuft":true,"nachrichten":[],"wartetAufEigenesJa":false,"freigaben":[{"id":"a","status":"erledigt"}],"schritte":[{"wartet":true,"jetzt":"Wartet auf dein Okay"}]}"#)
    s.chat = beantwortet
    await probe.laden()
    p(probe.laeuft && !probe.wartetAufEigenesJa && probe.arbeitsPause == nil && probe.schritte.aktuell == nil, "\(id) beantwortete Karte unterbricht die Tätigkeit nicht mehr")
    p(probe.schritte.first?.wartet == true && probe.schritte.first?.verlaufsText == "Um dein Okay gebeten", "\(id) die Bitte bleibt als früherer Schritt lesbar")
    for wert in ungueltig {
      s.chat["wartetAufEigenesJa"] = wert
      await probe.laden()
      p(probe.arbeitsPause == "Wartet auf dein Ja", "\(id) früherer Server ohne gültiges Bool berücksichtigt die letzte Bitte")
    }
    s.chat = beantwortet
    s.chat["schritte"] = [["offen":true,"jetzt":"Prüft den Plan"],["wartet":true,"jetzt":"Wartet auf dein Okay","text":"Um dein Okay gebeten"]] as [[String: Any]]
    await probe.laden()
    p(probe.arbeitsPause == nil && probe.schritte.aktuell?.jetzt == "Prüft den Plan", "\(id) paralleler offener Schritt bleibt aktuell")
    s.chat["wartetAufEigenesJa"] = true
    await probe.laden()
    p(probe.arbeitsPause == "Wartet auf dein Ja", "\(id) bestätigte neue Wartezeit hat Vorrang")
  }
  do {
    let probe = ChatModell(id: "projekt:p1/t1", titel: "Checkliste")
    let basis = j(#"{"laeuft":true,"wartetAufEigenesJa":false,"nachrichten":[],"checkliste":[{"text":"Probe","stand":"laeuft"},{"text":"Vorbereitung","stand":"fertig"},{"text":"Später","stand":"offen"}]}"#)
    let faelle: [([String: Any], String)] = [
      ([:], "laeuft"), (["laeuft":false], "offen"), (["wartetAufEigenesJa":true], "offen"),
      (["abrufWartet":true], "offen"), (["nachrichten":[["wer":"system","id":"abruf"]]], "offen"),
      (["lauf":-7], "offen"), (["lauf":-7.0], "offen"), (j(#"{"lauf":-7}"#), "offen"),
      (["lauf":7], "laeuft"), (["archiv":true], "offen"), (["laeuft":1], "offen"), ([:], "laeuft")
    ]
    for (zusatz, soll) in faelle {
      s.chat = basis.merging(zusatz) { _, neu in neu }
      await probe.laden()
      let punkte = probe.team?.punkte ?? []
      p(punkte.map(\.stand) == ["laeuft","fertig","offen"], "Checkliste unverändert")
      p(punkte.map { probe.checkStand($0) } == [soll,"fertig","offen"], "Checkliste im Thread bei \(zusatz)")
      if zusatz["laeuft"] as? Bool == false {
        probe.laeuft = true
        p(punkte.first.map { probe.checkStand($0) } == "offen", "Lokales Senden bestätigt den alten Schritt nicht")
      }
    }
    s.chat = ["gleich":true]
    await probe.laden(takt: true)
    p(probe.team?.punkte.first.map { probe.checkStand($0) } == "laeuft", "Unveränderter aktiver Stand bleibt sichtbar")
  }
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
  s.chat["laeuft"] = true; await m.laden(); Ansage.gesagt = []; s.chat["laeuft"] = false; await m.stoppen(); p(Ansage.gesagt == ["Hubai wurde gestoppt."], "Selbst gestoppt vor dem ersten Wort: angesagt")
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
  fg("wartet"); m = await modell(); await warte(0.7)
  s.festhalten = true
  let alt = Task { await m.laden() }
  let grenze = ContinuousClock.now.advanced(by: .seconds(3))
  while s.spaeter == nil, ContinuousClock.now < grenze { await warte(0.01) }
  s.festhalten = false
  p(s.spaeter != nil, "Alte Antwort ist vor dem Ja unterwegs")
  let vorher = s.fragen.count
  s.wirft = netz(-1005); s.danach = { fg("ja") }
  await m.freigabe(m.freigaben[0], ja: true)
  p(s.post.count == 1 && s.fragen.count > vorher && m.freigaben[0].status == "ja", "Nach dem Ja genau ein Versand und ein frischer Stand")
  s.spaeter?.resume(); s.spaeter = nil; await alt.value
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
  await alle.laden(); p(s.apps == 1, "Innerhalb des Zeitfensters kein weiterer App-Abruf")
  await warte(3.1); s.tot = 1; await alle.laden(); p(alle.apps.count == 3 && s.apps == 2, "Funkloch: letzter Stand bleibt"); s.chat = j("{\"apps\":[]}"); await alle.laden(); p(s.apps == 3 && alle.apps.isEmpty, "danach wieder frei, entfernte App verschwindet")
  p(EigeneApp.gueltig("mein-plan2") && !["a", "A1", "1a", "x_y", "a/b"].contains(where: EigeneApp.gueltig), "Nur echte Kennungen")
  p([404, 403, 200].allSatisfy(BildLader.endgueltig) && ![0, 401, 408, 429, 500, 502, 503].contains(where: BildLader.endgueltig), "Fehlendes Bild gilt, Aussetzer nicht")
  // Eine Ansicht für alles (Antonius 25.12.): Koordinator, Thread und neuer Thread im selben Modell
  func thread(_ zus: String = "", _ n: String = "") -> [String: Any] {
    j("{\"marke\":\"m1\",\"laeuft\":true,\"lauf\":77,\"titel\":\"Küche\",\"projekt\":{\"id\":\"p1\",\"name\":\"Wohnung\"},\"stand\":\"arbeitet\",\"fortschritt\":{\"fertig\":3,\"alle\":5},\"checkliste\":[{\"text\":\"Messen\",\"stand\":\"fertig\"}],\"ab\":40,\"nachrichten\":[{\"id\":\"n41\",\"wer\":\"du\",\"text\":\"Los\",\"zeit\":\(Int(jetzt - 60000))},{\"id\":\"n42\",\"wer\":\"claude\",\"von\":\"Koordinator\",\"text\":\"Mach ich\",\"zeit\":\(Int(jetzt - 50000))},{\"id\":\"n43\",\"wer\":\"system\",\"text\":\"Gestartet\",\"zeit\":\(Int(jetzt - 40000))}\(n)]\(zus)}")
  }
  s.wirft = nil; s.danach = nil; s.tot = 0; s.langsam = 0; s.dauert = 0; s.haengt = 0; s.post = []; s.fragen = []; s.chat = thread()
  m = ChatModell(id: "projekt:p1/t1", titel: "Küche"); m.neuesAussehen = true; await m.laden()
  p(m.imProjekt && m.geladen && m.nachrichten.map(\.id) == ["n41", "n42", "n43"] && m.nachrichten[1].von == "Koordinator", "Thread: Nachrichten mit eigener Kennung und Absender")
  p(m.team?.fertig == 3 && m.team?.alle == 5 && m.projekt?.name == "Wohnung" && m.team?.punkte.first?.stand == "fertig", "Thread: 3 von 5, Projektname")
  p(m.zuletzt?.id == "n42" && m.aeltere && m.ohneReaktion == nil, "Hinweise zählen nicht als letzte Nachricht, Älteres ist da")
  p(s.fragen.last?["marke"] == nil && s.fragen.last?["ab"] == nil, "Erster Abruf holt alles")
  s.chat = ["gleich": true]; await m.laden(takt: true); p(s.fragen.last?["marke"] as? String == "m1" && m.nachrichten.count == 3 && m.laeuft && m.fehler == nil, "Unverändert: der Stand bleibt stehen")
  s.chat = thread(); await m.laden(); p(s.fragen.last?["marke"] == nil, "Nach einer Aktion zählt der ganze Stand")
  let oben = await m.aeltereLaden(); p(oben == "n41" && s.fragen.last?["ab"] as? Int == 0, "Ältere: hundert weiter oben, die Lesestelle bleibt bekannt")
  p(m.kiSperrhinweis == nil && m.reihtEin && m.beginnen("Noch was") != nil && m.nachrichten.last?.text == "Noch was", "Im Thread darf er schreiben, während Hubai arbeitet")
  let kThread = m.nachrichten.last!.kennung!; s.antwort = ["ok": true, "id": "projekt:p1/t1", "kennung": kThread]; _ = await m.ausfuehren(kThread)
  p(!m.belegt && s.post.last?["bezug"] == nil, "Arbeitet das Projekt, ist das Feld nicht belegt")
  p(s.post.last?["_"] as? String == "chat-senden" && s.post.last?["id"] as? String == "projekt:p1/t1" && m.id == "projekt:p1/t1", "Sendet an denselben Thread und bleibt dort")
  s.antwort = nil; s.chat = thread(); await m.laden()
  p(m.antworten("Ja", frage: "n42", abgelehnt: { _ in false }), "Fragekarte im laufenden Thread: angenommen"); await warte(0.1)
  
  let kartenPost = s.post.last { $0["_"] as? String == "chat-senden" }; p(kartenPost?["bezug"] as? String == "n42" && kartenPost?["text"] as? String == "Ja" && kartenPost?["reaktionen"] as? Int == 1 && s.fragen.last?["reaktionen"] as? Int == 1, "Die Antwort nennt ihre Frage, mit denselben Kennungen wie beim Laden")
  s.chat = thread(); m = ChatModell(id: "projekt:p1/t1", titel: "Küche"); m.neuesAussehen = true; await m.laden(); await m.stoppen(); p(s.post.last?["lauf"] as? Double == 77, "Stopp gilt genau diesem Lauf")
  // Thread aus dem Koordinator geöffnet: Zurück führt dorthin, ein neuer Thread bekommt seine Kennung erst beim Senden
  s.chat = j("{\"laeuft\":false,\"titel\":\"Wohnung\",\"marken\":{\"frage\":1,\"neu\":3,\"laeuft\":true},\"nachrichten\":[{\"id\":\"n2\",\"wer\":\"threads\",\"text\":\"\",\"threads\":[{\"tid\":\"t1\",\"titel\":\"Küche\",\"stand\":\"arbeitet\",\"fertig\":3,\"alle\":5},{\"tid\":\"t2\",\"titel\":\"Bad\",\"frage\":true},{\"titel\":\"kaputt\"}]},{\"id\":\"n1\",\"wer\":\"claude\",\"text\":\"Drei Threads laufen.\",\"zeit\":\(Int(jetzt - 60000))}]}")
  m = ChatModell(id: "projekt:p1", titel: "Wohnung"); m.neuesAussehen = true; await m.laden()
  p(m.ort.koordinator && m.team?.threads.eine?.zahl == 1 && m.team?.threads.eine?.art == .frage && m.team?.threads.laeuft == true && m.zuletzt?.id == "n1", "Koordinator: eine Zahl, die Frage geht vor Erledigtem")
  p(m.laufendeThreads(am: Date()).isEmpty, "Historische Threadkarte allein ist kein Aktivitätssignal")
  s.chat["bauStand"] = j("{\"liste\":[{\"titel\":\"Chatbilder\",\"phase\":\"Gegenprüfung\",\"ort\":\"Laptop\",\"zeit\":1700000000000},{\"titel\":\"Defekt\"}]}")["liste"]
  await m.laden()
  let bericht = m.frischerStand(am: Date())?.bauStand
  p(bericht?.count == 1 && bericht?.first?.phase == "Gegenprüfung" && bericht?.first?.zeit.timeIntervalSince1970 == 1700000000, "Externe Prüfung mit dem gemeldeten Datum")
  p(m.laufendeThreads(am: Date()).isEmpty && !m.laeuft, "Meldung belegt keinen laufenden Thread")
  s.chat["aktiveThreads"] = [["tid": "t1", "titel": "Küche"], ["tid": "t1"], ["tid": "neu"], ["tid": "x/y"], ["tid": "t2", "frage": true], ["tid": "t3"]]
  await m.laden()
  p(m.laufendeThreads(am: Date()).map(\.id) == ["t1", "t3"] && !m.laeuft, "Nur echte, eindeutige Threads unabhängig vom Koordinator")
  p(m.laufendeThreads(am: Date().addingTimeInterval(10)).isEmpty, "Kein altes Signal bei hängendem Abruf")
  m.fehler = "Keine Verbindung"
  p(m.laufendeThreads(am: Date()).isEmpty, "Funkloch stoppt die Anzeige sofort")
  p(m.frischerStand(am: Date()) == nil, "Bei Verbindungsfehler keine alte Baumeldung anzeigen")
  s.chat.removeValue(forKey: "bauStand")
  s.chat.removeValue(forKey: "aktiveThreads")
  await m.laden()
  p(m.frischerStand(am: Date())?.bauStand.isEmpty == true, "Ohne Meldungen entfällt der Knopf")
  p(m.laufendeThreads(am: Date()).isEmpty, "Nach Abschluss bleibt die Anzeige leer")
  p(m.nachrichten.first?.threads.map(\.id) == ["t1", "t2"] && m.nachrichten.first?.threads.map(\.arbeitet) == [true, false], "Gestartete Threads mit Stand, Kaputtes fehlt")
  // hubai hängt unten an, welche Threads auf ihn warten. Das ist keine Nachricht: Eine Antwort davor gilt trotzdem als neu.
  let ohneDran = s.chat, bisher = s.chat["nachrichten"] as! [[String: Any]], unten: [String: Any] = ["id": "threads-dran", "wer": "threads", "text": "", "threads": [["tid": "t3", "titel": "Flur", "stand": "fertig"], ["tid": "t2", "titel": "Bad", "stand": "fehler", "frage": true], ["tid": "t4", "titel": "Keller", "stand": "fehler"]]]
  s.chat["nachrichten"] = bisher + [unten]; await m.laden()
  p(m.nachrichten.map(\.id) == ["n2", "n1"] && m.dran.map(\.id) == ["t3", "t2", "t4"] && m.dran.map { $0.wartet.eine?.art } == [.neu, .frage, .fehler], "Wartende Threads mit ihrer Farbe, nicht als Nachricht")
  s.chat["nachrichten"] = bisher + [["id": "n3", "wer": "claude", "text": "Fertig."], unten]; await m.laden()
  p(m.istFrisch("n3") && m.nachrichten.last?.id == "n3" && m.dran.count == 3, "Neue Antwort über den wartenden Threads kommt weich herein")
  s.chat = ohneDran; await m.laden(); p(m.dran.isEmpty, "Wartet nichts mehr, steht dort auch nichts")
  m.gegriffen = true; m.hinein("projekt:p1/t1", titel: "Küche", stelle: "n2"); p(m.id == "projekt:p1/t1" && m.rueckweg.map(\.id) == ["projekt:p1"], "In den Thread hinein")
  p(m.zurueck() && m.id == "projekt:p1" && m.rueckweg.isEmpty && m.sprungNach == "n2" && !m.gegriffen && !m.zurueck(), "Zurück zum Koordinator an dieselbe Stelle, ohne dass dort Älteres nachlädt, von dort hinaus")
  m.hinein("projekt:p1/neu"); p(m.id == "projekt:p1/neu" && m.sprungNach == nil && m.zurueck() && m.id == "projekt:p1", "Vom neuen Thread führt der Pfeil ins Projekt zurück")
  m.wechseln("projekt:p1/neu"); p(m.istNeu && m.imProjekt && m.geladen && m.id == "projekt:p1/neu", "Stift im Projekt: neuer Thread")
  s.chat = thread(); let kNeu = m.beginnen("Lampen kaufen")!; s.antwort = ["ok": true, "id": "projekt:p2/t9", "kennung": kNeu]; _ = await m.ausfuehren(kNeu)
  p(m.id == "projekt:p1/neu" && m.offeneSendung, "Antwort aus einem fremden Projekt: nicht dorthin, Nachricht bleibt offen")
  m.wechseln("projekt:p1"); s.antwort = nil
  m = ChatModell(id: "projekt:p1/neu", titel: ""); m.neuesAussehen = true; let kNeu2 = m.beginnen("Lampen kaufen")!; s.antwort = ["ok": true, "id": "projekt:p1/t9", "kennung": kNeu2]; _ = await m.ausfuehren(kNeu2)
  p(m.id == "projekt:p1/t9" && !m.istNeu, "Neuer Thread bekommt seine Kennung"); s.antwort = nil
  // Nochmal auf „Chats“: Fehler, Fragen, Erledigtes, darin wie in der Liste, dann von vorn
  let reihe: [(id: String, marken: Marken)] = [("a", Marken(neu: 2)), ("b", Marken()), ("c", Marken(frage: 1, neu: 1)), ("d", Marken(fehler: 1)), ("e", Marken(laeuft: true)), ("f", Marken(frage: 1))]
  var wo: String?; var weg2: [String] = []; for _ in 0..<5 { wo = Marken.naechstes(reihe, nach: wo); weg2.append(wo ?? "-") }
  p(weg2 == ["d", "c", "f", "a", "d"], "Springt der Reihe nach und beginnt wieder vorn")
  p(Marken.naechstes(reihe, nach: "weg") == "d" && Marken.naechstes([("b", Marken()), ("e", Marken(laeuft: true))], nach: nil) == nil && Marken.naechstes([("c", Marken(frage: 1))], nach: "c") == "c", "Erledigtes Ziel: von vorn. Ohne Zahl: keins")
  // „Empfohlen“ neben dem Titel
  func z(_ t: String) -> String { let x = FrageTeile.zerlegt(t); return "\(x.titel)|\(x.dazu)|\(x.empfohlen)" }
  p(z("Selbst einsprechen – Empfohlen. Kostet nichts – dauert 5 Minuten") == "Selbst einsprechen|Kostet nichts – dauert 5 Minuten|true" && z("Ja – Empfohlen") == "Ja||true" && z("Ja – empfohlen: schnell") == "Ja|schnell|true", "Empfohlen steht am Titel")
  p(z("Blau – Empfohlene Farbe") == "Blau|Empfohlene Farbe|false" && z("Rot – Nicht Empfohlen.") == "Rot|Nicht Empfohlen.|false" && z("Nur Titel") == "Nur Titel||false", "Sonst bleibt der Text, wie er ist")
  // Gelöscht: aus dem Thread zurück zum Koordinator
  await m.laden(); m.laeuft = false; s.chat["laeuft"] = false; await m.laden(); let weg = m.menueStand; _ = await m.chatAendern(.loeschen, chat: m.id, von: weg)
  p(s.post.last?["_"] as? String == "chat-loeschen" && s.post.last?["id"] as? String == "projekt:p1/t9" && m.id == "projekt:p1", "Thread gelöscht: weiter beim Koordinator")
  // Kontext der Seite geht nur mit der ersten Nachricht eines neuen Chats
  m = ChatModell(id: "neu", titel: ""); m.neuesAussehen = true; m.kontext = "Kalender"; var vergessen = 0; m.entwurfWeg = { vergessen += 1 }; let kK = m.beginnen("Was steht an?", entwurf: GeteilterInhalt())!; s.antwort = ["ok": true, "id": "B", "kennung": kK]; _ = await m.ausfuehren(kK)
  p(s.post.last?["kontext"] as? String == "Kalender" && m.id == "B" && m.kontext == nil && vergessen == 1, "Kontext nur einmal, die Seite vergisst ihren Entwurf erst jetzt"); s.antwort = nil
  s.chat = j("{\"laeuft\":false,\"nachrichten\":[{\"id\":\"x\",\"wer\":\"claude\",\"text\":\"[[frage:Los?|Ja|Nein]]\",\"zeit\":\(Int(jetzt))}]}"); m = ChatModell(id: "C", titel: ""); m.neuesAussehen = true; await m.laden()
  _ = m.antworten("Ja", frage: "x", abgelehnt: { _ in false }); await warte(0.1)
  let chatPost = s.post.last { $0["_"] as? String == "chat-senden" }; p(chatPost?["text"] as? String == "Ja" && chatPost?["bezug"] == nil && chatPost?["reaktionen"] == nil && chatPost?["gesehen"] != nil, "Normaler Chat wie bisher")
  // Reaktionen: sofort da, hubais Stand gilt, bei einem Fehler wieder wie vorher
  func mitReaktion(_ an: Bool = true) -> [String: Any] { j("{\"laeuft\":false,\(an ? "\"reagieren\":true," : "")\"nachrichten\":[{\"id\":\"r1\",\"wer\":\"du\",\"text\":\"Hallo\",\"zeit\":\(Int(jetzt)),\"reaktionen\":[{\"emoji\":\"👍\",\"von\":\"hubai\"},{\"von\":\"du\"}]},{\"id\":\"r2\",\"wer\":\"claude\",\"text\":\"Hi\",\"zeit\":\(Int(jetzt))},{\"wer\":\"claude\",\"text\":\"Ohne Kennung\",\"zeit\":\(Int(jetzt))}]}") }
  s.chat = mitReaktion(); m = await modell()
  p(m.kannReagieren && m.nachrichten[0].reaktionen == [Reaktion(emoji: "👍", hubai: true)] && m.nachrichten[1].reaktionen.isEmpty, "Hubais Reaktion gelesen, Kaputtes fehlt"); p(s.fragen.last?["reaktionen"] as? Int == 1, "Fragt nach Reaktionen")
  s.antwort = ["ok": true, "reaktionen": [["emoji": "❤️", "von": "du"]]]; s.dauert = 0.1
  let setzt = Task { await m.reagieren("r2", "❤️") }; await warte(0.03)
  p(m.nachrichten[1].reaktionen == [Reaktion(emoji: "❤️", hubai: false)], "Seine Reaktion steht sofort da"); await setzt.value
  p(s.post.count == 1 && s.post[0]["_"] as? String == "chat-reaktion" && s.post[0]["id"] as? String == "A" && s.post[0]["nachricht"] as? String == "r2" && s.post[0]["emoji"] as? String == "❤️", "Reaktion geht genau einmal hinaus")
  s.antwort = ["ok": true, "reaktionen": [Any]()]; await m.reagieren("r2", nil); p(s.post.last?["emoji"] is NSNull && m.nachrichten[1].reaktionen.isEmpty, "Noch ein Tipp nimmt sie weg")
  s.wirft = netz(-1001); await m.reagieren("r1", "😂"); p(s.post.count == 3 && m.nachrichten[0].reaktionen == [Reaktion(emoji: "👍", hubai: true)], "Nicht angekommen: wieder wie vorher, nie von selbst noch einmal")
  s.wirft = nil; s.dauert = 0; await m.reagieren(m.nachrichten[2].id, "👍"); p(s.post.count == 3, "Ohne Kennung vom Server keine Reaktion")
  // Schnelle Tipps überholen sich nicht: Es geht immer nur eine hinaus, danach nur noch die letzte
  s.chat = mitReaktion(); m = await modell(); s.antwort = ["ok": true]; s.dauert = 0.1
  let t1 = Task { await m.reagieren("r2", "❤️") }; await warte(0.03); await m.reagieren("r2", "😂"); await m.reagieren("r2", "👍")
  p(s.post.count == 1 && m.nachrichten[1].reaktionen == [Reaktion(emoji: "👍", hubai: false)], "Der letzte Tipp steht sofort da, gesendet ist erst der erste"); await t1.value
  p(s.post.map { $0["emoji"] as? String } == ["❤️", "👍"] && m.nachrichten[1].reaktionen == [Reaktion(emoji: "👍", hubai: false)], "Danach geht nur die letzte hinaus und bleibt stehen")
  let t2 = Task { await m.reagieren("r2", "😂") }; await warte(0.03); await m.reagieren("r2", nil); await t2.value
  p(s.post.count == 4 && s.post[3]["emoji"] is NSNull && m.nachrichten[1].reaktionen.isEmpty, "Wegnehmen gleich nach dem Tippen kommt als Letztes an")
  let t3 = Task { await m.reagieren("r2", "❤️") }; await warte(0.03); s.wirft = netz(-1001); await m.reagieren("r2", "👍"); await t3.value
  p(s.post.count == 6 && m.nachrichten[1].reaktionen != [Reaktion(emoji: "👍", hubai: false)], "Kam die letzte nicht an, bleibt sie auch nicht stehen"); s.wirft = nil; s.dauert = 0
  s.chat = mitReaktion(false); m = await modell(); await m.reagieren("r2", "👍"); p(!m.kannReagieren && s.post.isEmpty, "Kann hubai es noch nicht, geht nichts hinaus"); s.antwort = nil
  // Geteiltes aus einer anderen App zieht mit in einen anderen Chat. hubai hebt es auf, bis die Nachricht damit angekommen ist
  var weggelegt: [[String]] = []; let yt = "https://youtu.be/x", ton = "Eingang/a.opus"
  func neu(_ ids: [String] = ["g1"], text: Bool = false) -> ChatModell {
    let m = ChatModell(id: "neu", titel: ""); m.neuesAussehen = true; vergessen = 0; weggelegt = []; s.post = []; s.wirft = nil; s.antwort = nil; s.dauert = 0
    m.entwurfWeg = { vergessen += 1 }; m.geteiltWeg = { weggelegt.append($0) }; m.geteiltesDazu(GeteilterInhalt(ids: ids, mitText: text)); return m
  }
  let feld = GeteilterInhalt(links: [yt], infos: [Data(ton.utf8): AnhangInfo(bytes: 9, sek: 4)])
  s.chat = mitReaktion(); m = neu(); m.geteiltesDazu(GeteilterInhalt(ids: ["g1", "g2"])); p(m.geteilt == ["g1", "g2"], "Geteiltes gemerkt, nichts doppelt")
  m.wechseln("A"); await m.laden(); p(m.id == "A" && m.geteilt == ["g1", "g2"] && vergessen == 0 && s.post.isEmpty, "Chatwechsel: zieht mit um, gesendet ist nichts")
  m.hinein("projekt:p1/t9", titel: "Thread"); p(m.geteilt.count == 2 && m.zurueck() && m.id == "A" && m.geteilt.count == 2 && weggelegt.isEmpty, "In einen Thread und zurück: noch da")
  await warte(0.2); let kG = m.beginnen(yt + "\nFass zusammen", anhaenge: [ton], entwurf: feld)!
  p(m.geteilt.isEmpty && weggelegt.isEmpty && vergessen == 1, "Getippt auf Senden: noch nicht angekommen, hubai hebt es auf")
  m.geteiltesDazu(GeteilterInhalt(ids: ["g3"])); s.antwort = ["ok": true, "id": "A", "kennung": kG]; _ = await m.ausfuehren(kG); s.antwort = nil
  p(weggelegt == [["g1", "g2"]] && m.geteilt == ["g3"] && s.post.last?["geteiltes"] as? [String] == ["g1", "g2"] && s.post.last?["anhaenge"] as? [String] == [ton], "Angekommen: Genau das ist erledigt, später Geteiltes wartet weiter")
  m.geteiltesVerwerfen(); p(weggelegt.last == ["g3"] && m.geteilt.isEmpty, "Alles weggenommen: auch dann vergisst hubai es"); m.geteiltesVerwerfen(); p(weggelegt.count == 2 && vergessen == 1, "Danach meldet sich nichts mehr")
  // Eine Karte beantwortet, während Geteiltes im Feld steht: Das ist nicht der Entwurf
  m = neu(); m.wechseln("A"); await m.laden(); await warte(0.2); let kJ = m.beginnen("Ja", bezug: "x")!; s.antwort = ["ok": true, "id": "A", "kennung": kJ]; _ = await m.ausfuehren(kJ)
  p(m.geteilt == ["g1"] && weggelegt.isEmpty && vergessen == 0 && s.post.last?["geteiltes"] == nil, "Antwort auf eine Karte: Geteiltes und Entwurf bleiben im Feld")
  // hubai lehnt ab: alles wieder im Feld, der Link in seiner Zeile
  m = neu(text: true); let kN = m.beginnen(yt + "\nSchau mal", anhaenge: [ton], entwurf: feld)!; s.wirft = fehler(400, "Geht nicht.", "abgelehnt"); _ = await m.ausfuehren(kN)
  let r = m.rueckgabe; p(r?.text == "Schau mal" && r?.anhaenge == [ton] && r?.geteilt.links == [yt] && r?.geteilt.infos[Data(ton.utf8)]?.sek == 4 && r?.grund == "Geht nicht.", "Abgelehnt: Text, Link und Datei stehen wieder an ihrem Platz")
  p(m.geteilt == ["g1"] && m.geteilterText && weggelegt.isEmpty, "Abgelehnt: hubai hebt es weiter auf")
  // Funkloch und Sperre: nichts bestätigt, nichts vergessen. Steht sie später im Verlauf, ist es erledigt
  m = neu(); let kF = m.beginnen(yt, entwurf: feld)!; s.wirft = netz(-1009); let faden = Task { _ = await m.ausfuehren(kF) }; await warte(0.1); p(weggelegt.isEmpty, "Funkloch: noch nicht erledigt")
  m.sperren(); await faden.value; p(weggelegt.isEmpty && m.rueckgabe == nil, "Gesperrt mit offener Nachricht: hubai hebt es auf"); s.wirft = nil
  m = neu(); m.wechseln("A"); await m.laden(); await warte(0.2); let kV = m.beginnen(yt, entwurf: feld)!; s.chat = ["laeuft": false, "nachrichten": [["wer": "du", "text": yt, "zeit": jetzt, "kennung": kV]]]; await m.laden()
  p(weggelegt == [["g1"]] && m.offeneSendung == false, "Im Verlauf wiedergefunden: angekommen")
  // Aufnahme dazu
  s.chat = mitReaktion(); m = neu(); let kD = m.diktatBeginnen("Fass das", getippt: yt + "\n", anhaenge: [ton], sekunden: 3, entwurf: feld)!; m.geteiltesDazu(GeteilterInhalt(ids: ["g2"]))
  p(weggelegt.isEmpty && m.geteilt == ["g2"], "Aufnahme abgegeben: Geteiltes reist mit, neu Geteiltes gehört zum nächsten Entwurf")
  s.antwort = ["ok": true, "id": "B", "kennung": kD]; await m.diktatSenden(kD, yt + "\nFass das zusammen"); p(weggelegt == [["g1"]] && m.geteilt == ["g2"] && s.post.last?["geteiltes"] as? [String] == ["g1"], "Aufnahme angekommen: erledigt"); s.antwort = nil
  m = neu(); let kX = m.diktatBeginnen(yt, getippt: yt, anhaenge: [ton], sekunden: 1, entwurf: feld)!; m.diktatZurueck(kX, grund: "Nichts verstanden.")
  p(m.geteilt == ["g1"] && weggelegt.isEmpty && m.rueckgabe?.geteilt.links == [yt] && m.rueckgabe?.text == "" && m.rueckgabe?.sprache == false, "Nichts verstanden: alles zurück, auch der Link")
  // Hauptchat: Wer sich meldet, kommt mit dem Verlauf an und bleibt nie im nächsten Chat hängen
  let bildH: [String: Any] = ["id": "haus", "farbe": ["#112233", "#445566"]]
  let hauptH: [String: Any] = ["id": "projekt:p1", "laeuft": false, "zeichen_pfade": ["haus": "M1 2"], "absender": ["b1/t1": ["tid": "t1", "pid": "b1", "bereich": "App", "titel": "Musik", "zeichen": bildH, "stand": "neu"] as [String: Any]], "bereiche": [["pid": "b1", "name": "App", "zeichen": bildH, "threads": [["tid": "t1", "titel": "Musik", "zeichen": bildH, "stand": "neu", "neu": true] as [String: Any]]] as [String: Any]],
    "nachrichten": [["id": "n1", "wer": "claude", "text": "Eins", "zeit": jetzt, "vonThread": "b1/t1"], ["id": "n2", "wer": "claude", "text": "Zwei", "zeit": jetzt + 1, "vonThread": "b1/t1"], ["id": "n3", "wer": "claude", "text": "Selbst", "zeit": jetzt + 2]] as [[String: Any]]]
  s.chat = hauptH; m = ChatModell(id: "projekt:p1", titel: "Spiel"); m.neuesAussehen = true; await m.laden()
  p(m.koepfe["n1"]?.zeigen == true && m.koepfe["n1"]?.stand == .neu && m.koepfe["n2"]?.zeigen == false && m.koepfe["n3"] == nil && m.hauptchat.bereiche.first?.threads.count == 1, "Hauptchat: Absender, Folge und Leiste kommen an")
  p(m.nachrichten.count == 3 && m.nachrichten[0].vonThread == "b1/t1", "Hauptchat: Herkunft an der Nachricht")
  // Wie weit die Threads sind, kommt auch ohne neuen Verlauf an. Fehlt die Angabe, bleibt stehen, was da ist.
  let weitH: (Int) -> [String: Any] = { n in ["ort": "b1/t1", "tid": "t1", "pid": "b1", "bereich": "App", "titel": "Musik", "zeichen": bildH, "stand": "laeuft", "fertig": n, "alle": 3, "bei": "n1"] }
  s.chat = hauptH.merging(["fortschritte": [weitH(1)], "fortschritt_pfade": ["haus": "M1 2"]]) { $1 }; await m.laden(); p(m.fortschritte.map(\.fertig) == [1] && m.fortschritte.first?.bei == "n1", "Fortschritt kommt an")
  let verlaufH = m.nachrichten; s.chat = ["gleich": true, "marke": "x", "fortschritte": [weitH(2)]]; await m.laden(); p(m.fortschritte.map(\.fertig) == [2] && m.nachrichten == verlaufH, "Fortschritt ohne neuen Verlauf")
  s.chat = ["gleich": true, "marke": "x", "fortschritte": [weitH(3)], "fortschritt_marke": "f3"]; await m.laden(); await m.laden(); p(s.fragen.last?["fortschritt_marke"] as? String == "f3" && s.fragen.last?["fortschritt"] as? Int == 1, "schickt die Marke des Fortschritts mit")
  s.chat = ["gleich": true, "marke": "x"]; await m.laden(); p(m.fortschritte.count == 1, "ohne Angabe bleibt der Fortschritt"); s.chat = ["gleich": true, "marke": "x", "fortschritte": [[String: Any]]()]; await m.laden(); p(m.fortschritte.isEmpty, "Leer räumt auf")
  s.chat = hauptH.merging(["fortschritte": [weitH(1)]]) { $1 }; await m.laden(); p(m.fortschritte.count == 1, "Fortschritt wieder da"); s.chat = hauptH
  m.wechseln("projekt:p1/t1"); p(m.koepfe.isEmpty && m.hauptchat == .leer && m.fortschritte.isEmpty, "Hauptchat: beim Wechsel sofort weg"); await m.laden(); p(m.hauptchat == .leer && m.koepfe.isEmpty, "Im Thread gibt es keine Leiste")
  print(gut, "ok,", schlecht, "Fehler"); exit(0)
}
Task { @MainActor in await lauf() }
dispatchMain()
