import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const ui = lies('Universum');

test('Die Übersicht verwendet nur geprüfte Aufrufe, die Ablage nur die aktuelle Sicht', () => {
  assert.match(ui, /let aktiv = anzeige\.aktiv\(um: .now, in: wurzel\)[\s\S]*?aktiv\.compactMap\(\\.dienst\)/);
  assert.match(ui, /ordner = nurAktiv \? nil : filtern\(daten\.ordnerZeilen, .ordner\)/);
  assert.match(ui, /case \.datei:\s+guard passt, !nurAktiv else \{ return nil \}/);
  assert.deepEqual([...ui.matchAll(/HubaiAPI\.post\("([^"]+)"/g)].map(m => m[1]), ['universum']);
  assert.doesNotMatch(ui, /FileManager|URLSession|raumAusName|threadsGesehen/);
});

test('Swift prüft Ablage, Konflikte, Aktivität und Rechteverlust', t => {
  const modell = ui.slice(ui.indexOf('    enum Art:'), ui.indexOf('    let sichtbar: Bool'));
  assert.ok(modell.includes('struct Ordner: Equatable'));
  const swift = [
    'import Foundation',
    'enum Color { case mint, blue, orange, cyan, indigo, purple }',
    'enum Universum {', modell, '}',
    lies('UniversumDaten').replace('import SwiftUI', ''),
    String.raw`
typealias U = Universum
typealias F = U.Freigabe
let start = ContinuousClock.now
func zeit(_ n: Int) -> ContinuousClock.Instant { start.advanced(by:.milliseconds(n)) }
let liste = U.Aufruf(ki:"ki:chatgpt",werkzeug:"tool:dokumente",art:.nutzen,anzahl:1)
let lesen = U.Aufruf(ki:"ki:chatgpt",werkzeug:"tool:dokument_lesen",art:.lesen,anzahl:2)
let falsch = U.Aufruf(ki:"ki:chatgpt",werkzeug:"tool:dokumente",art:.lesen,anzahl:1)
precondition(liste.dienst == "Ablage · Übersicht" && falsch.dienst == nil)
let stand = U.Stand(version:1,jetzt:1,aktiv:[liste,lesen],anbieter:nil)
let ok = U.Eingang(verbunden:true,erlaubt:true,stand:stand)
var anzeige = U.Anzeige()
anzeige.empfange(ok,seit:start,um:zeit(1))
var wurzel = UniversumDaten.leer
wurzel.kinder = [.init(id:liste.ki,name:"Test",typ:.ki,farbe:.blue,zweck:""),
                 .init(id:liste.werkzeug,name:"Liste",typ:.werkzeug,farbe:.mint,zweck:""),
                 .init(id:lesen.werkzeug,name:"Lesen",typ:.werkzeug,farbe:.mint,zweck:"")]
precondition(anzeige.aktiv(um:zeit(3),in:wurzel).compactMap(\.dienst) == ["Ablage · Übersicht","Ablage · Lesen"])
let sicht = U.BereichsSicht(empfang:anzeige.empfang!,rechte:UUID())
let datei = F.Ordner.Datei(id:"x",name:"Plan")
let ordner = F.Ordner(id:"o",name:"Reise",dateien:[datei,datei,.init(id:"z",name:"a/b")])
func treffer(_ ordner: [F.Ordner]?, _ suche: String = "", aktiv: Bool = false,
             offen: Bool = true, rechte: U.BereichsSicht? = sicht) -> U.Bereichstreffer? {
    let daten = F(sicht:sicht,bestaetigtAm:zeit(2),jetzt:1,laufendeKoordinatoren:[],
                  haus:nil,projekte:nil,laufendeAufgaben:[:],ablage:ordner)
    return U.Bereichstreffer.aktuell(aktiv:offen,freigabe:daten,bereichsSicht:rechte,
        anzeige:anzeige,um:zeit(4),suche:suche,nurAktiv:aktiv)
}
precondition(treffer(nil) == nil)
precondition(treffer([ordner,ordner])?.ordner?.count == 1)
precondition(treffer([ordner],"Plan")?.ordner?.first?.dateien?.map(\.name) == ["Plan"])
precondition(treffer([ordner],"a/b") == nil && treffer([ordner],aktiv:true) == nil)
let nurOrdner = F.Ordner(id:"o",name:"Reise",dateien:nil)
precondition(treffer([nurOrdner],"Plan") == nil)
precondition(treffer([nurOrdner,ordner],"Reise") == nil)
let konflikt = F.Ordner(id:"a",name:"Ziel",dateien:[datei,.init(id:"x",name:"Anders")])
precondition(treffer([konflikt],"Plan") == nil)
precondition(treffer([ordner],offen:false) == nil && treffer([ordner],rechte:nil) == nil)
precondition(treffer([ordner],rechte:.init(empfang:sicht.empfang,rechte:UUID())) == nil)
precondition(anzeige.aktiv(um:zeit(5000),in:wurzel).isEmpty)
anzeige.empfange(.init(verbunden:false,erlaubt:true,stand:nil),seit:zeit(3),um:zeit(3))
precondition(treffer([ordner]) == nil && anzeige.aktiv(um:zeit(4),in:wurzel).isEmpty)
print("Ablage geprüft")
`].join('\n');
  const lauf = spawnSync('swift', ['-'], { input: swift, encoding: 'utf8', timeout: 60000 });
  if (lauf.error?.code === 'ENOENT') return t.skip('Kein lokales Swift');
  assert.ifError(lauf.error);
  assert.equal(lauf.status, 0, lauf.stderr);
  assert.equal(lauf.stdout.trim(), 'Ablage geprüft');
});
