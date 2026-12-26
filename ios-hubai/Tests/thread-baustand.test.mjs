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
  assert.match(ui,/if phase == \.active, let letzte = liste\.bauMeldungen.first/);
  assert.match(ui,/if threads != nil && p != \.active \{ liste\.threadStandLeeren\(\) \}/);
  assert.match(ui,/fund: t.hinweis/);
});

test('Bei Rückkehr vor der ersten Antwort sofort laden, ohne doppelten Erstabruf', () => {
  assert.match(ui, /var gewartet: UInt64 = pid != nil \|\| geladen \? 20 : 0/);
  assert.match(ui, /if let threads \{\s+if !neu \{ await liste\.threadsLaden\(threads\) \}\s+\} else \{ await liste\.laden\(\) \}/);
  assert.match(ui, /\.task\(id: phase == \.active\) \{ if neu, phase == \.active \{ await liste\.auffrischen\(threads\) \} \}/);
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
