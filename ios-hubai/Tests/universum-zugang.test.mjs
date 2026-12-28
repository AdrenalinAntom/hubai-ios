import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const ui = lies('Universum');
const chat = lies('Nativ');

test('Der Chat reicht den beobachteten Zugang durch und behält die Sperre', () => {
  const aufruf = chat.slice(chat.indexOf('Universum(sichtbar:'), chat.indexOf('zugang: umgebung.universumZugang)') + 32);
  assert.match(aufruf, /!m\.gesperrt[\s\S]*zugang: umgebung\.universumZugang/);
  assert.match(ui, /@ObservedObject var zugang: Bereichszugang/);
  assert.match(ui, /@Published private\(set\) var quelle: Bereichsquelle\? = nil/);
  assert.match(ui, /offen: empfangen && eingang\.erlaubt && eingang\.verbunden/);
  assert.match(ui, /onChange\(of: quelle\?\.rechte\) \{ _ in\s+freigabe = nil/);
  assert.match(ui, /await quelle\.bestaetigt[\s\S]*?angefragt == bereichsSicht,[\s\S]*?daten\.gilt[\s\S]*?freigabe = daten/);
  assert.deepEqual([...ui.matchAll(/HubaiAPI\.post\("([^"]+)"/g)].map(m => m[1]), ['universum']);
});

test('Swift prüft die Übergabe mit fehlender, geänderter und verspäteter Sicht', t => {
  const modell = ui.slice(ui.indexOf('    enum Art:'), ui.indexOf('    let sichtbar: Bool'));
  assert.ok(modell.includes('struct Bereichsquelle'));
  const swift = [
    'import Foundation',
    'enum Color { case mint, blue, orange, cyan, indigo, purple }',
    'enum Universum {', modell, '}',
    lies('UniversumDaten').replace('import SwiftUI', ''),
    String.raw`
typealias U = Universum
let start = ContinuousClock.now.advanced(by: .milliseconds(-100))
let thread = U.Threadstand(projekt:"Terrasse", titel:"Licht", seit:start, aktivMs:1975)
func suche(_ ms: Int, _ text: String = "", _ aktiv: Bool = false) -> U.Freigabe.Eintrag? {
    thread.zeile(um:start.advanced(by:.milliseconds(ms)), suche:text, nurAktiv:aktiv)
}
precondition(suche(-1) == nil && suche(0, "Licht", true)?.aufgaben?.first?.aktiv == true)
precondition(suche(1974, "terr", true)?.name == "Terrasse")
precondition(suche(1975, "", true) == nil && suche(1975)?.aufgaben?.first?.aktiv == false)
precondition(suche(4999)?.name == "Terrasse" && suche(5000) == nil && suche(4700, "Garten") == nil)
precondition(U.Threadstand(projekt:"A", titel:"/pfad/x", seit:start, aktivMs:0)
    .zeile(um:.now, suche:"", nurAktiv:false) == nil)
precondition(U.Threadstand(projekt:"A", titel:"B", seit:start, aktivMs:3001)
    .zeile(um:.now, suche:"", nurAktiv:false) == nil)
let ok = U.Eingang(verbunden:true, erlaubt:true, stand:.init(version:1, jetzt:7, aktiv:[], anbieter:nil))
var anzeige = U.Anzeige()
let quelle = U.Bereichsquelle(rechte:UUID()) { sicht, jetzt in
    U.Freigabe(sicht:sicht, bestaetigtAm:.now, jetzt:jetzt, laufendeKoordinatoren:[],
               haus:[.init(id:"g", name:"Lampe", art:.geraet, raum:.init(id:"r", name:"Nord"))],
               projekte:[.init(id:"p", name:"Garten", koord:nil, threads:nil)], laufendeAufgaben:[:])
}
precondition(quelle.sicht(in:anzeige, offen:true, um:.now) == nil)
anzeige.empfange(ok, seit:start, um:start.advanced(by:.milliseconds(1)))
precondition(quelle.sicht(in:anzeige, offen:false, um:.now) == nil)
precondition(quelle.sicht(in:anzeige, offen:true, um:start.advanced(by:.seconds(5))) == nil)
let a = quelle.sicht(in:anzeige, offen:true, um:.now)!
let daten = await quelle.bestaetigt(a, in:anzeige)!
func liste(_ sicht: U.BereichsSicht?, _ beleg: U.Freigabe?) -> U.Bereichstreffer? {
    U.Bereichstreffer.aktuell(aktiv:true, freigabe:beleg, bereichsSicht:sicht, anzeige:anzeige,
                               um:.now, suche:"", nurAktiv:false)
}
precondition(liste(a,daten)?.geraete?.first?.raum?.name == "Nord")
precondition(liste(a,daten)?.projekte?.first?.name == "Garten")
precondition(liste(a,nil) == nil && liste(nil,daten) == nil)
let fremd = U.BereichsSicht(empfang:a.empfang, rechte:UUID())
precondition(liste(fremd,daten) == nil)
anzeige.empfange(ok, seit:start.advanced(by:.milliseconds(10)), um:start.advanced(by:.milliseconds(11)))
let b = quelle.sicht(in:anzeige, offen:true, um:.now)!
precondition(liste(b,daten) == nil && liste(a,daten) == nil)
let verspaetet = U.Bereichsquelle(rechte:b.rechte) { _,_ in daten }
let alt = await verspaetet.bestaetigt(b, in:anzeige)
precondition(alt == nil)
let frisch = await quelle.bestaetigt(b, in:anzeige)
precondition(liste(b,frisch) != nil)
anzeige.empfange(.init(verbunden:true, erlaubt:false, stand:nil), seit:.now)
precondition(liste(b,frisch) == nil)
print("Zugang geprüft")
`].join('\n');
  const lauf = spawnSync('swift', ['-'], { input: swift, encoding: 'utf8', timeout: 60000 });
  if (lauf.error?.code === 'ENOENT') return t.skip('Kein lokales Swift');
  assert.ifError(lauf.error);
  assert.equal(lauf.status, 0, lauf.stderr);
  assert.equal(lauf.stdout.trim(), 'Zugang geprüft');
});
