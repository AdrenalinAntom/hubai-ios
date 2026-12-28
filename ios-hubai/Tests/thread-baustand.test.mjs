import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { swiftLauf } from './uebersetzen.mjs';

const ui = readFileSync(new URL('../Hubai/ChatExtras.swift',import.meta.url),'utf8');
const bereiche = readFileSync(new URL('../Hubai/BereichsListe.swift',import.meta.url),'utf8');
const orte = readFileSync(new URL('../Gemeinsam/Sendestatus.swift',import.meta.url),'utf8');
const zielTyp = orte.slice(orte.indexOf('struct ChatOrt:'),orte.indexOf('\n}',orte.indexOf('struct ChatOrt:'))+2);

test('Die Leiste öffnet mit dem Hauptkoordinator und je einem Eintrag für jede Arbeit.', () => {
  const modell = ui.slice(ui.indexOf('func threadStandLeeren'),ui.indexOf('func threadsGesehen'));
  assert.equal(modell.match(/HubaiAPI\.post/g).length,1);
  assert.equal(modell.match(/guard nr == threadAbruf, !Task\.isCancelled/g).length,1);
  assert.match(modell,/"nurAufgaben": true, "mitBaustand": true/);
  assert.match(modell,/guard nr == threadAbruf, !Task\.isCancelled/);
  assert.match(modell,/j\["id"\] as\? String == pid/);
  assert.match(modell,/threadStandLeeren\(\)[\s\S]*?threadsStand = 0\s+ladeFehler = true/);
  assert.match(modell,/m\.laeuft = false/);
  const threads = ui.slice(ui.indexOf('private func threadZeilen('),ui.indexOf('private var projektZeilen:'));
  assert.doesNotMatch(threads,/ListenZeile\(titel: "Koordinator"/);
  assert.match(threads,/ForEach\(Array\(seite\.enumerated\(\)\)/);
  assert.doesNotMatch(threads,/Bereichskoordinator|Hauptkoordinator|BereichsZeilen/);
  assert.doesNotMatch(ui,/bauMeldungen|Label\("Baustand"/);
  assert.doesNotMatch(bereiche,/arrow\.up\.to\.line|nachOben|titel\("Zuletzt"/);
  assert.match(ui,/private var kopf: some View \{[\s\S]+if let threads \{\s+Hauptziel/);
  assert.ok(modell.includes('bereichsListe = j["bereiche"] is [Any] ? blick : nil'));
  const projekte = ui.slice(ui.indexOf('private func projektChats('),ui.indexOf('private var neueListe:'));
  assert.doesNotMatch(ui.slice(ui.indexOf('private var kopf:'),ui.indexOf('private var neueListe:')),/Weitere Verläufe|"ellipsis"/i);
  assert.doesNotMatch(projekte,/\bMenu\s*\{/);
  assert.match(projekte,/if let haupt = blick\.haupt \{\s+let id = "projekt:" \+ threads\s+ListenZeile\(titel: "Bereich · " \+ liste\.projektName, marken: liste\.koordinator, stil: stil, hier: aktuell == id\)/);
  assert.match(projekte,/guard appAktiv, liste\.bereichsListe\?\.pid == threads, liste\.bereichsListe\?\.haupt\?\.id == haupt\.id else \{ return \}\s+if aktuell == id \{ schliessen\(\) \} else \{ waehlen\(id, liste\.projektName\) \}/);
  assert.match(projekte,/DisclosureGroup \{\s+ForEach\(blick\.bereiche\)[\s\S]*verweis\(z, \[z\.titel, z\.wann, wert\]\)\s+\.disabled\(!blick\.hauptBekannt\)[\s\S]*Label\("Projekte", systemImage: hinweis \? "bell\.badge" : "folder"/);
  assert.match(projekte,/verweis\(z, \[z\.titel, z\.herkunft, z\.marken\.gesprochen\]\)\s+\.disabled\(!blick\.hauptBekannt && ChatOrt\(z\.id\)\.pid != threads\)[\s\S]*Label\("Hinweise in weiteren Threads", systemImage: "bell\.badge"/);
  assert.match(projekte,/Button \{ zielOeffnen\(ziel\) \} label:/);
  assert.ok(ui.includes("if ChatOrt(ziel.id).pid != blick.pid && !blick.hauptBekannt { return }"));
  assert.equal(ui.split(".disabled(!blick.hauptBekannt").length,4);
  assert.ok(ui.includes('Button("Chat des aktuellen Projekts")'));
  assert.ok(modell.includes('"mitVerbund": verbund'));
  assert.ok(ui.includes("Hauptziel(liste: zielListe,"));
  assert.ok(ui.includes("blick.hauptBekannt else { return nil }"));
  assert.match(ui,/if let threads, let haupt = zielListe\?\.haupt \{\s+Menu \{[\s\S]*haupt\.id \+ "\/neu"[\s\S]*"Projekt · " \+ haupt\.name[\s\S]*threads \+ "\/neu"[\s\S]*"Bereich · " \+ liste\.projektName/);
  assert.match(ui,/\.disabled\(threads != nil && \(!appAktiv \|\| zielListe == nil\)\)/);
  assert.match(ui,/guard appAktiv, let blick = zielListe, blick\.haupt == nil else/);
  assert.equal(ui.match(/zielListe\?\.haupt\?\.id == haupt\.id/g).length,2);
  assert.match(ui.slice(ui.indexOf("private var neueListe:")),/if let threads, let blick = liste\.bereichsListe \{\s+projektChats\(blick, threads\)/);
  assert.match(ui,/if !\(j\["bereiche"\] is \[Any\]\)[\s\S]*if j\["bereiche"\] != nil \{ ladeFehler = true \}[\s\S]*ueberblick\["bereiche"\] = \[\[String: Any\]\]\(\)/);
  assert.ok(threads.includes('ForEach(alle) { t in'));
  assert.ok(!threads.includes('alle.prefix('));
  assert.ok(ui.includes('blick.verdeckt(ab: blick.anzahl(threadAnzahl), aktuell: aktuell)'));
  assert.ok(ui.includes('ForEach(verdeckt.prefix(5))'));
  assert.ok(ui.includes('if verdeckt.count > 5'));

  assert.match(ui,/guard let blick = BereichsListe\(ueberblick,[\s\S]*?else \{\s+threadStandLeeren\(\)[\s\S]*?threadsStand = 0\s+ladeFehler = true\s+return/);
  assert.match(ui,/let direkt = z\.marken\.gesprochen[\s\S]*let zusammen = b\.marken\.gesprochen[\s\S]*\[direkt, "Bereich · " \+ zusammen\][\s\S]*\[z\.titel, z\.wann, wert\]/);
  assert.match(ui,/threadsStand = lokalerFehler \? 0 :/);
  assert.match(modell,/threads = zeilen\.compactMap[\s\S]*id != "neu"[\s\S]*ChatOrt\([^\n]+\.tid == id,[\s\S]*gesehen\[id\] == nil[\s\S]*threadPosition = gesehen/);
  assert.match(projekte,/blick\.bereiche\.contains \{ !\$0\.koordinator\.marken\.gesprochen\.isEmpty \|\| !\$0\.marken\.gesprochen\.isEmpty/);
  assert.match(threads,/if !liste\.ladeFehler && !blick\.unvollstaendig && blick\.verlauf\.isEmpty/);
  assert.ok(ui.includes("fund: z.herkunft, ganzeHerkunft: true"));
  const zeile = readFileSync(new URL('../Hubai/Bausteine.swift',import.meta.url),'utf8');
  assert.match(zeile,/struct ListenZeile:[\s\S]*if let p = marken\.prozent \{ DuennerBalken[\s\S]*if marken\.laeuft \{ PulsKugel[\s\S]*MarkenZahl\(marken: marken, stil: stil\)[\s\S]*\.accessibilityValue\(marken\.gesprochen\)/);
  assert.match(zeile,/var gesprochen: String \{[\s\S]*laeuft \? "Hubai überlegt" : nil, zahl, prozent\.map/);
  assert.ok(zeile.includes('.lineLimit(ganzeHerkunft ? nil : 1)'));
  assert.ok(zeile.includes('.fixedSize(horizontal: false, vertical: ganzeHerkunft)'));
  assert.match(modell,/vorher: lokal, teilantwort: ladeFehler/);
  assert.equal(ui.match(/Hauptziel\(/g).length,1);
  assert.doesNotMatch(ui,/gleitend\(Hauptziel/);
  assert.ok(bereiche.includes("let signal = liste?.hauptMarken ?? Marken()"));
  assert.match(bereiche,/\.disabled\(liste == nil\)/);
  assert.match(bereiche,/signal\.prozent \{ DuennerBalken/);
  assert.match(bereiche,/hier \? stil\.fl2 : Color\.clear/);
  assert.match(bereiche,/accessibilityValue\(signal\.gesprochen\)[\s\S]*hier \? "Seitenleiste schließen" : "Projektchat öffnen"/);
  assert.match(bereiche,/Text\("Koordinator"\)/);
  assert.match(ui,/direkteZeile[\s\S]+modifier\(SymbolMenue/);
  assert.match(ui,/UIApplication\.willResignActiveNotification[\s\S]+appAktiv = false\s+if threads != nil \{ liste\.threadStandLeeren\(\) \}/);
  assert.ok(ui.includes('[z.titel, z.herkunft, z.marken.gesprochen]'));
  assert.ok(ui.includes('[z.titel, z.wann, wert]'));
  assert.match(ui,/fund: t.hinweis/);
});

test('Bei Rückkehr vor der ersten Antwort sofort laden, ohne doppelten Erstabruf', () => {
  assert.match(ui, /var gewartet: UInt64 = pid != nil \|\| geladen \? 20 : 0/);
  assert.match(ui, /onAppear \{ appAktiv = UIApplication.shared.applicationState == \.active \}/);
  assert.match(ui, /UIApplication.didBecomeActiveNotification[\s\S]+appAktiv = true/);
  assert.match(ui, /ThreadLadeziel\(pid: threads, aktiv: appAktiv, versuch: ladeversuch\)/);
  assert.equal(ui.match(/await liste\.auffrischen\(pid\)/g).length,1);
  assert.match(ui, /ProgressView\("Threads werden geladen/);
  assert.match(ui, /Label\("Threads neu laden"/);
  assert.match(ui, /guard appAktiv, liste\.threadWiederholungAnfordern\(\) else \{ return \}\s+ladeversuch &\+= 1/);
});

test('111 Threads beim Öffnen, Unterbrechung, Fehlermeldung und erneuter Abruf', t => {
  const typ = ui.slice(ui.indexOf('struct ThreadEintrag:'),ui.indexOf('/// Checklisten gehören'));
  const ziel = ui.slice(ui.indexOf('struct ThreadLadeziel:'),ui.indexOf('struct ChatSeitenleiste:'));
  const abruf = ui.slice(ui.indexOf('    func threadStandLeeren()'),ui.indexOf('    /// Beim Schließen der Threadliste'));
  const aktualisieren = ui.slice(ui.indexOf('    func auffrischen(_ pid:'),ui.indexOf('    // Nur solange die Seitenleiste sichtbar'));
  const r = swiftLauf({'Bereiche.swift':bereiche.split('#if canImport')[0], 'Liste.swift': `import Foundation
${zielTyp}
struct Marken: Equatable {
  var eine: Int? { nil }
  var laeuft = false, frage = 0, fehler = 0, neu = 0
  var prozent: Int?
  init(_ d: Any? = nil) { laeuft = (d as? [String:Any])?["laeuft"] as? Bool ?? false }
}
struct Zeichen: Equatable {
  static func wege(_ d: Any?) -> Int { 0 }
  init?(_ d: Any?, wege: Int) { return nil }
}
struct ProjektStand {
  struct Meldung: Equatable { let phase, ort: String; let zeit: Date }
  var bauStand: [Meldung] = []
  init(_ j: [String:Any]) {}
}
${typ}
${ziel}
@MainActor enum HubaiAPI {
  static var aufrufe = 0, fremd = false
  static var pause: CheckedContinuation<Void, Never>?
  static func post(_ teil: String, _ daten: [String:Any], frist: TimeInterval) async throws -> [String:Any] {
    precondition(teil == "projekt" && daten["pid"] as? String == "p")
    precondition(daten["nurAufgaben"] as? Bool == true && daten["mitBaustand"] as? Bool == true)
    precondition(daten["mitBereichen"] as? Bool == true)
    aufrufe += 1
    if aufrufe == 1 { await withCheckedContinuation { pause = $0 } }
    let zeilen: [[String:Any]] = (0..<111).map { ["id":String($0),"titel":"Thread "+String($0),"marken":["laeuft":true]] }
    if [7,8,9,10].contains(aufrufe) {
      precondition(daten["mitVerbund"] as? Bool == (aufrufe != 9))
      var j:[String:Any] = ["id":"p","threads":zeilen,"standZeit":150.0,"bereiche":[],"hauptprojekt":["id":"oben","name":"Zusammen"]]
      if aufrufe == 7 || aufrufe == 10 {
        if aufrufe == 10 { j["bereiche"] = ["defekt":true] }
        let v:[String:Any] = ["id":"oben","name":"Zusammen","threads":[["id":"t","zeit":12.0]],"bereiche":[["id":"p","name":"Teil","threads":[]],["id":"b","name":"Zwei","threads":[["id":"u","zeit":13.0]]]]]
        j["verbund"] = v
      }
      return j
    }
    if aufrufe==5 { return ["id":"p","threads":zeilen,"standZeit":142.0] }
    if aufrufe==6 { return ["id":"p","threads":zeilen,"standZeit":144.0,"bereiche":[],"hauptprojekt":["id":"b"]] }
    return ["id":fremd ? "q" : "p","threads":zeilen,"name":"Probe","bereiche":[]]
  }
}
@MainActor final class Liste {
  var threadPosition = [String:Int](), hatZeichen = false
  var threads: [ThreadEintrag]?, threadAbruf = 0, threadsStand = 0.0, geladen = false, ladeFehler = false
  var bereichsListe: BereichsListe?
  var projekteFehler = false, projektName = "", koordinator = Marken(), chatsMarken = Marken(), projekteMarken = Marken()
  func zeichenStand(_ j: [String:Any]) {}
  func laden() async { fatalError() }
  ${abruf}
  ${aktualisieren}
}
@main struct Probe {
  @MainActor static func main() async {
    let a = ThreadLadeziel(pid:"p", aktiv:true, versuch:0)
    let retry = ThreadLadeziel(pid:"p", aktiv:true, versuch:1)
    precondition(a != retry && ThreadLadeziel(pid:"p", aktiv:false, versuch:0).ziel == nil)
    let l = Liste()
    precondition(!l.inArbeit(nil) && !l.inArbeit("p"))
    l.chatsMarken.laeuft = true
    precondition(l.inArbeit(nil) && !l.inArbeit("p"))
    l.chatsMarken.laeuft = false
    l.projekteMarken.laeuft = true
    precondition(l.inArbeit(nil))
    l.projekteMarken.laeuft = false
    l.koordinator.laeuft = true
    precondition(l.inArbeit("p") && !l.inArbeit(nil))
    l.koordinator.laeuft = false
    let erster = Task { await l.threadsLaden(a.ziel!) }
    while HubaiAPI.pause == nil { await Task.yield() }
    l.threadStandLeeren()
    HubaiAPI.pause?.resume()
    await erster.value
    precondition(l.threads == nil)
    let offen = Task { await l.auffrischen(a.ziel) }
    while l.threads == nil { await Task.yield() }
    offen.cancel()
    await offen.value
    precondition(HubaiAPI.aufrufe == 2 && l.threads?.count == 111 && l.threads?.last?.titel == "Thread 110")
    precondition(l.bereichsListe?.verlauf.filter { $0.marken.laeuft }.count == 111)
    precondition(l.inArbeit("p"))
    l.koordinator.prozent = 60
    HubaiAPI.fremd = true
    await l.threadsLaden(a.ziel!)
    precondition(l.ladeFehler && l.threads?.count == 111 && l.threads?.first?.marken.laeuft == false)
    precondition(l.koordinator.prozent == nil && l.threadPosition["110"] == 110 && l.threadPosition.count == 111)
    precondition(l.bereichsListe == nil && l.threadsStand == 0)
    precondition(!l.inArbeit("p"))
    precondition(l.threadWiederholungAnfordern())
    precondition(!l.threadWiederholungAnfordern())
    HubaiAPI.fremd = false
    await l.threadsLaden(retry.ziel!)
    precondition(!l.ladeFehler && l.threads?.first?.marken.laeuft == true && HubaiAPI.aufrufe == 4)
    precondition(!l.threadWiederholungAnfordern())
    await l.threadsLaden("p")
    precondition(l.bereichsListe==nil && l.threadsStand==142 && l.threads?.count==111)
    await l.threadsLaden("p")
    precondition(l.bereichsListe?.hauptBekannt == false && l.threadsStand==0 && l.ladeFehler && l.threads?.count==111)
    await l.threadsLaden("p")
    precondition(HubaiAPI.aufrufe==7 && l.bereichsListe?.verlauf.count==113 && l.threads?.count==111 && l.threadsStand==150)
    await l.threadsLaden("p")
    precondition(!l.ladeFehler && l.threadsStand==150 && l.bereichsListe?.hauptBekannt==true && l.bereichsListe?.verlauf.count==111)
    await l.threadsLaden("p",verbund:false)
    precondition(HubaiAPI.aufrufe==9 && !l.ladeFehler && l.threadsStand==150)
    await l.threadsLaden("p")
    precondition(l.bereichsListe==nil && l.ladeFehler && l.threads?.count==111 && l.threadsStand==0)
  }
}`});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-1400));
});

test('Bereiche und direkte Threads bleiben getrennt. Aktivität und Zeit gelten über alle Bereiche.', t => {
  const r = swiftLauf({'Bereiche.swift':bereiche.split('#if canImport')[0], 'Probe.swift': `import Foundation
${zielTyp}
struct Marken {
  var laeuft: Bool
  var eine: Int?
  var neu=0, fehler=0
  init(_ d: Any?) { let m=d as? [String:Any]; neu=m?["neu"] as? Int ?? 0; fehler=m?["fehler"] as? Int ?? 0; eine = m?["frage"] as? Int ?? (neu+fehler>0 ? 1 : nil); laeuft = (d as? [String:Any])?["laeuft"] as? Bool ?? false }
}
@main struct Probe {
  static func main() {
    func thread(_ id: String, _ ms: Double, _ aktiv: Bool = false) -> [String:Any] {
      ["id":id,"titel":id,"zeit":ms,"marken":["laeuft":aktiv]]
    }
    let b: [String:Any] = ["id":"b","name":"Beta","zeit":12.0,"marken":["laeuft":true],
      "koord":thread("k",7,true), "threads":[thread("x",2,true),thread("y",12),thread("y",9),thread("neu",11),thread("x/y",13)]]
    let c: [String:Any] = ["id":"c","name":"C","zeit":21.0,"threads":[thread("z",21)]]
    var j: [String:Any] = ["id":"p","name":"Projekt","threads":[thread("x",5,true),thread("u",18),thread("o",4),thread("v",0)]]
    precondition(BereichsListe(j,pid:"p") == nil)
    j["bereiche"] = [c,b,b,["id":"p","name":"Selbst"],["id":"z/z","name":"Falsch"]]
    precondition(BereichsListe(j,pid:"q") == nil)
    for falsch: Any in [NSNull(),["kaputt":true] as [String:Bool]] {
      var defekt=j
      defekt["bereiche"]=falsch
      precondition(BereichsListe(defekt,pid:"p")==nil)
    }
    let l = BereichsListe(j,pid:"p")!
    precondition(l.haupt == nil && l.bereiche.map{$0.id} == ["b","c"] && l.bereiche[0].threads.count == 2)
    var defekteEltern = j
    defekteEltern["hauptprojekt"] = ["id":"oben"]
    let teilblick=BereichsListe(defekteEltern,pid:"p")!
    precondition(!teilblick.hauptBekannt && teilblick.bereiche.isEmpty && teilblick.verlauf.count==4 && teilblick.verlauf.allSatisfy{$0.id.hasPrefix("projekt:p/")})
    precondition(l.verlauf.map{$0.id} == ["projekt:p/x","projekt:b/x","projekt:c/z","projekt:p/u","projekt:b/y","projekt:p/o","projekt:p/v"])
    let zwei = [120000.0,480000.0].map { ms in
      BereichsListe.Ziel(id:String(ms),titel:"Plan",ort:"Beta",zeit:ms,marken:l.verlauf[0].marken,istKoordinator:false)
    }
    precondition(zwei[0].herkunft != zwei[1].herkunft && zwei[0].herkunft.hasPrefix("Beta · "))
    let wartet=BereichsListe(["id":"p","threads":[],"bereiche":[]],pid:"p",teilantwort:true)!
    precondition(wartet.unvollstaendig && wartet.verlauf.isEmpty)
    let ohneEltern:[String:Any]=["id":"p","threads":[thread("neu1",28,true)],"bereiche":[c],"hauptprojekt": NSNull()]
    let rest=BereichsListe(ohneEltern,pid:"p",vorher:l)!
    precondition(!rest.unvollstaendig && rest.bereiche.count==1 && rest.verlauf.count==2 && rest.verlauf.first?.id=="projekt:p/neu1")
    let teildefekt:[String:Any]=["id":"p","threads":[thread("neu1",28,true)],"bereiche":[[:],c]]
    precondition(BereichsListe(teildefekt,pid:"p")!.unvollstaendig)
    let gerettet=BereichsListe(teildefekt,pid:"p",vorher:l)!
    precondition(gerettet.bereiche.count==1 && gerettet.bereiche.first?.id=="c" && gerettet.verlauf.count==2)
    let neuerBereich:[String:Any]=["id":"b","name":"Beta","threads":[thread("x",3),thread("lauf",99,true),thread("x/y",2)]]
    let mitFehler=BereichsListe(["id":"p","threads":[],"bereiche":[neuerBereich]],pid:"p",vorher:l)!
    precondition(mitFehler.verlauf.first?.id=="projekt:b/lauf" && mitFehler.verlauf.count==2)
    let gemischt:[String:Any]=["id":"w","name":"Test","threads":[thread("x",14),NSNull()] as [Any]]
    let teilneu:[String:Any]=["id":"p","threads":[],"bereiche":[gemischt,NSNull()] as [Any],"hauptprojekt":NSNull()]
    precondition(BereichsListe(teilneu,pid:"p")!.verlauf.first?.id=="projekt:w/x")
    let gemeinsam=BereichsListe(teilneu,pid:"p",vorher:l)!
    precondition(gemeinsam.haupt==nil && gemeinsam.verlauf.contains{$0.id=="projekt:w/x"})
    for defekt in [["id":"p","bereiche":[]] as [String:Any], ["id":"p","bereiche":[],"threads":NSNull()] as [String:Any]] {
      let leer=BereichsListe(defekt,pid:"p",vorher:l)!
      precondition(leer.unvollstaendig && leer.verlauf.isEmpty && leer.bereiche.isEmpty)
    }
    precondition(l.verlauf.allSatisfy{!$0.istKoordinator})
    precondition(l.bereiche[0].threads.map{$0.id} == ["projekt:b/x","projekt:b/y"])
    var neu = c
    neu["threads"] = [thread("z",58,true)]
    var k = j
    k["bereiche"] = [b,neu]
    let m = BereichsListe(k,pid:"p",vorher:l)!
    let gross = (0..<2000).map {thread(String($0),Double($0),$0==2)}
    let neuListe: [String:Any] = ["id":"p","bereiche":[b,c],"threads":gross]
    let lang = BereichsListe(neuListe,pid:"p")!
    precondition(lang.verlauf.count==2003 && lang.verlauf[0].marken.laeuft)
    precondition(lang.vollstaendig("p",bis:50) && lang.vollstaendig("p",bis:2003))
    let direkt = BereichsListe(["id":"p","bereiche":[],"threads":Array(gross.prefix(51))],pid:"p")!
    precondition(direkt.vollstaendig("p",bis:50) && direkt.vollstaendig("p",bis:51))
    let aktiv = BereichsListe(["id":"p","bereiche":[],"threads":(0..<51).map {thread(String($0),Double($0),true)}],pid:"p")!
    precondition(aktiv.anzahl(50)==51 && aktiv.vollstaendig("p",bis:50))
    precondition(direkt.seite(bis:50,aktuell:"projekt:p/0").count==51)
    let wahl=lang.seite(bis:50,aktuell:"projekt:p/0")
    precondition(wahl.count==51 && wahl.last?.id=="projekt:p/0")
    precondition(BereichsListe.auswahl(Array(0..<100),bis:50,index:99)==Array(0..<50)+[99])
    precondition(BereichsListe.auswahl(Array(0..<100),bis:50,index:49).count==50)
    var markiert = gross
    for i in markiert.indices { markiert[i]["marken"]=["frage":1] }
    let viele=BereichsListe(["id":"p","bereiche":[],"threads":markiert],pid:"p")!
    precondition(viele.vollstaendig("p",bis:50))
    for art in ["neu","fehler"] {
      var zeilen = Array(gross.prefix(51))
      zeilen[50]["marken"]=[art:1]
      let oben=BereichsListe(["id":"p","bereiche":[],"threads":zeilen],pid:"p")!
      precondition(oben.vollstaendig("p",bis:50))
      zeilen[0]["marken"]=[art:1]
      let unten=BereichsListe(["id":"p","bereiche":[],"threads":zeilen],pid:"p")!
      precondition(!unten.vollstaendig("p",bis:50) && unten.vollstaendig("p",bis:51))
    }
    precondition(viele.verdeckt(ab:50).count==6 && viele.verdeckt(ab:1999).first?.id=="projekt:p/0" && viele.verdeckt(ab:2000).isEmpty)
    var neuDaten = neuListe
    var gleich = gross
    gleich[2]["titel"]="Neu"
    neuDaten["threads"]=gleich
    let aktuell = BereichsListe(neuDaten,pid:"p",vorher:lang)!
    precondition(aktuell.verlauf.map{$0.id} == lang.verlauf.map{$0.id})
    precondition(aktuell.verlauf.first{$0.id=="projekt:p/2"}?.titel=="Neu")
    precondition(m.bereiche.first?.id == "c" && m.aktiv == true)
    precondition(m.verlauf.first?.id == "projekt:c/z")
    precondition(m.bereiche.first?.zeit == 58)
    j["hauptprojekt"] = ["id":"oben","name":"Oben"]
    let teil = BereichsListe(j,pid:"p")!
    let oben:[String:Any] = ["id":"oben","name":"Oben","threads":[thread("x",14),thread("ohnezeit",0),["id":"privat"] as [String:Any]],"bereiche":[["id":"p","name":"Teil","threads":[]],["id":"b","name":"Beta","threads":[thread("x",2,true),thread("y",12)]]]]
    let teilDaten:[String:Any]=["id":"p","threads":[thread("x",13)],"hauptprojekt":["id":"oben","name":"Oben"],"bereiche":[]]
    let alt=BereichsListe(teilDaten,pid:"p")!
    precondition(alt.hauptBekannt && alt.haupt?.id=="oben" && !alt.unvollstaendig && alt.verlauf.count==1)
    let roh=BereichsListe(oben,pid:"oben",nurQuelle:true)!
    precondition(roh.bereiche.count==2 && roh.verlauf.count==3)
    let alles=BereichsListe(teilDaten,pid:"p",gesamt:roh)!
    precondition(alles.verlauf.map{$0.id} == ["projekt:b/x","projekt:oben/x","projekt:p/x","projekt:b/y","projekt:oben/ohnezeit"])
    precondition(alles.bereiche.map{$0.id} == ["b"])
    var ohneBezug=teilDaten
    ohneBezug["verbund"]=oben
    ohneBezug.removeValue(forKey:"hauptprojekt")
    precondition(!BereichsListe(ohneBezug,pid:"p")!.hauptBekannt)
    ohneBezug["hauptprojekt"]=NSNull()
    precondition(!BereichsListe(ohneBezug,pid:"p")!.hauptBekannt)
    var defektOben=oben
    defektOben["bereiche"]=[["id":"p","name":"Teil","threads":NSNull()] as [String:Any],c]
    let defektBild=BereichsListe(teilDaten,pid:"p",gesamt:BereichsListe(defektOben,pid:"oben"))!
    precondition(!defektBild.hauptBekannt && defektBild.verlauf.count==1)
    for art in [0,1] {
      var daten = oben
      var lokal:[String:Any]=["id":"p","name":"Teil","threads":[]]
      var fremd:[String:Any]=["id":"b","name":"Beta","threads":[thread("x",14)]]
      if art==0 { lokal["koord"]=["marken":["laeuft":true]] }
      else { fremd["threads"]=[["id":"x","titel":"fremd"]] }
      daten["bereiche"]=[lokal,fremd]
      let unklar=BereichsListe(teilDaten,pid:"p",gesamt:BereichsListe(daten,pid:"oben",nurQuelle:true))!
      precondition(!unklar.hauptBekannt && unklar.verlauf.count==1 && unklar.bereiche.isEmpty)
    }
    var widerspruch = teilDaten
    widerspruch["bereiche"]=[b]
    let nurLokal=BereichsListe(widerspruch,pid:"p",gesamt:BereichsListe(oben,pid:"oben"))!
    precondition(!nurLokal.hauptBekannt && nurLokal.verlauf.map{$0.id}==["projekt:p/x"] && nurLokal.bereiche.isEmpty)
    var getrennt=oben
    getrennt["bereiche"]=[b]
    let isoliert=BereichsListe(teilDaten,pid:"p",vorher:alles,gesamt:BereichsListe(getrennt,pid:"oben"))!
    precondition(alles.hauptBekannt && !isoliert.hauptBekannt && isoliert.unvollstaendig && isoliert.verlauf.map{$0.id}==["projekt:p/x"])
    let solo=BereichsListe(["id":"p","threads":[thread("x",2),thread("x",2)],"bereiche":[]],pid:"p",vorher:teil)!
    precondition(solo.haupt==nil && solo.bereiche.isEmpty && solo.verlauf.count==1)
    precondition(teil.haupt?.id == "oben" && teil.bereiche.isEmpty && teil.verlauf.filter { $0.marken.laeuft }.count == 1)
  }
}`});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-1400));
  assert.doesNotMatch(bereiche,/HubaiAPI|senden\(|threadsGesehen/);
  assert.doesNotMatch(bereiche,/func gruppe|BereichsZeilen/);
  assert.match(bereiche,/if aktuell == id \{ schliessen\(\) \} else \{ waehlen\(id,/);
  const parse = spawnSync('swiftc',['-frontend','-parse','-swift-version','5','-target','arm64-apple-ios16.0','-'],{input:bereiche,encoding:'utf8'});
  if (parse.error?.code !== 'ENOENT') assert.equal(parse.status,0,parse.stderr);
});

test('Nur echte Threadarbeit überlagert den gemeldeten Stand', t => {
  const typ = ui.slice(ui.indexOf('struct ThreadEintrag:'),ui.indexOf('/// Checklisten gehören'));
  const r = swiftLauf({'Thread.swift': `import Foundation
struct Marken: Equatable { var laeuft = false, frage = 0, fehler = 0
  var prozent: Int? }
struct Zeichen: Equatable {}
enum ProjektStand { struct Meldung: Equatable { let phase, ort: String; let zeit: Date } }
${typ}
@main struct Probe {
  static func main() {
    var t = ThreadEintrag(id:"a",titel:"Test",marken:Marken(),zeichen:nil)
    precondition(t.hinweis == nil)
    t.meldung = .init(phase:"Wartet",ort:"Laptop",zeit:Date())
    precondition(t.hinweis!.hasPrefix("Wartet · Laptop") && !t.marken.laeuft)
    let aktiv = ThreadEintrag(id:"b",titel:"Test",marken:Marken(laeuft:true),zeichen:nil,meldung:t.meldung)
    precondition(aktiv.hinweis == "Thread aktiv")
  }
}`});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-900));
  const parse = spawnSync('swiftc',['-frontend','-parse','-swift-version','5','-target','arm64-apple-ios16.0','-'],{input:ui,encoding:'utf8'});
  if (parse.error?.code !== 'ENOENT') assert.equal(parse.status,0,parse.stderr);
});
