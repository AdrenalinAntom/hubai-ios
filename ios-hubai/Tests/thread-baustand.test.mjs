import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { swiftLauf } from './uebersetzen.mjs';

const ui = readFileSync(new URL('../Hubai/ChatExtras.swift',import.meta.url),'utf8');

test('Threadliste zeigt auch Meldungen ohne zugeordneten Thread. Kein zweiter Abruf und kein Start.', () => {
  const modell = ui.slice(ui.indexOf('func threadStandLeeren'),ui.indexOf('func threadsGesehen'));
  assert.equal(modell.match(/HubaiAPI\.post/g).length,1);
  assert.match(modell,/"nurAufgaben": true, "mitBaustand": true/);
  assert.match(modell,/guard nr == threadAbruf, !Task\.isCancelled/);
  assert.match(modell,/j\["id"\] as\? String == pid/);
  assert.match(modell,/threadStandLeeren\(\)\s+ladeFehler = true/);
  assert.match(modell,/bauMeldungen = \[\][\s\S]+m\.laeuft = false/);
  assert.match(ui,/if appAktiv, let letzte = liste\.bauMeldungen.first/);
  assert.match(ui,/UIApplication\.willResignActiveNotification[\s\S]+appAktiv = false\s+if threads != nil \{ liste\.threadStandLeeren\(\) \}/);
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
  const r = swiftLauf({'Liste.swift': `import Foundation
struct Marken: Equatable {
  var laeuft = false, frage = 0, fehler = 0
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
    aufrufe += 1
    if aufrufe == 1 { await withCheckedContinuation { pause = $0 } }
    let zeilen: [[String:Any]] = (0..<111).map { ["id":String($0),"titel":"Thread "+String($0),"marken":["laeuft":true]] }
    return ["id":fremd ? "q" : "p","threads":zeilen,"name":"Probe"]
  }
}
@MainActor final class Liste {
  var threads: [ThreadEintrag]?, threadAbruf = 0, threadsStand = 0.0, geladen = false, ladeFehler = false
  var projekteFehler = false, projektName = "", koordinator = Marken(), chatsMarken = Marken(), projekteMarken = Marken()
  var bauMeldungen: [ProjektStand.Meldung] = []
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
    HubaiAPI.fremd = true
    await l.threadsLaden(a.ziel!)
    precondition(l.ladeFehler && l.threads?.count == 111 && l.threads?.first?.marken.laeuft == false)
    precondition(l.threadWiederholungAnfordern())
    precondition(!l.threadWiederholungAnfordern())
    HubaiAPI.fremd = false
    await l.threadsLaden(retry.ziel!)
    precondition(!l.ladeFehler && l.threads?.first?.marken.laeuft == true && HubaiAPI.aufrufe == 4)
    precondition(!l.threadWiederholungAnfordern())
  }
}`});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-1400));
});

test('Nur echte Threadarbeit überlagert den gemeldeten Stand', t => {
  const typ = ui.slice(ui.indexOf('struct ThreadEintrag:'),ui.indexOf('/// Checklisten gehören'));
  const r = swiftLauf({'Thread.swift': `import Foundation
struct Marken: Equatable { var laeuft = false, frage = 0, fehler = 0 }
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
