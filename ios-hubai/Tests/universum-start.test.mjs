import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const lies=name=>readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8');
const app=lies('HubaiApp'), ui=lies('Universum');
const nativ=lies('Nativ');
const blatt=nativ.slice(nativ.indexOf('final class StartUniversum:'),nativ.indexOf('final class KugelGespräch:'));
const auf=app.slice(app.indexOf('private var universumMoeglich:'),app.indexOf('private func kugelGespräch('));

test('Startkugel öffnet eine eigene Ansicht nach erneuter Freigabe und ohne Chat',()=>{
  assert.match(app,/window\.HUBAI_UNIVERSUM=1;.*atDocumentStart.*forMainFrameOnly: true/);
  assert.match(app,/case "universum-start":\s*(?:\/\/[^\n]*\n\s*)*guard let id, let webID = d\["id"\] as\? String else \{ return \}\s*let ort = StartUniversum\.kugel\(d, in: web.bounds\).map \{ web.convert\(\$0, to: nil\) \}\s*universumOeffnen\(id, webID: webID, ort: ort\)/);
  assert.match(auf,/leiste\.neu && geladen && nimmtWeitereZieleAn && !chatWechsel/);
  assert.match(auf,/presentedViewController == nil && linkLaeuft == nil/);
  assert.match(auf,/guard universumMoeglich[\s\S]+chatWechsel = true[\s\S]+uebergabe\("chat", "universum"\)[\s\S]+guard ok, self\.universumMoeglich/);
  assert.match(auf,/Universum\(sichtbar: true,[\s\S]+zugang: Universum\.Bereichszugang\(\), vonStartseite: true/);
  assert.match(blatt,/class StartUniversum: UIHostingController<UniversumStartansicht>, UIViewControllerTransitioningDelegate \{\s*override var supportedInterfaceOrientations: UIInterfaceOrientationMask \{ \.portrait \}/);
  assert.match(blatt,/super\.init\(rootView: UniversumStartansicht\(inhalt: inhalt\)\)\s*modalPresentationStyle = \.overFullScreen/);
  assert.match(auf,/StartUniversum\(inhalt, ort: ort\)[\s\S]*self\.present\(blatt, animated: !ruhig\)/);
  assert.doesNotMatch(auf,/ChatController|chatOeffnen|hubaiEntwurfWeg|auftragOffen|hubaiZurueck/);
  const pause=app.split('func pausieren() {')[1].split('func fortsetzen(')[0];
  assert.match(pause,/^\s*dateiAbbrechen\(\)\s*Push\.sprachstart\.verwerfen\(\)\s*dateiFenster\?\.pausieren\(\)\s*ChatMedien\.shared\.aktiv\?\.pausieren\(\)[\s\S]+frei = false[\s\S]+if let blatt = startUniversum \{\s*blatt\.viewIfLoaded\?\.isHidden = true\s*blatt\.dismiss\(animated: false\)/);
});

test('Direkter Einstieg ohne zweite Kugel, Rückweg auch bei Ladefehlern',()=>{
  assert.match(ui,/var vonStartseite = false/);
  assert.match(ui,/private var innen: Bool \{ vonStartseite \|\| eingetaucht \}[\s\S]*\.onAppear \{ if imThread \{ eingetaucht = true \} \}/);
  assert.match(ui,/vonStartseite \? "Zur Startseite"/);
  assert.equal((ui.match(/Button\(rueckweg, action: uebersicht\)/g)||[]).length,2);
  assert.match(ui,/if \(!imThread && !vonStartseite\) \|\| !weg.isEmpty/);
  assert.match(auf,/uebersicht: \{ \[weak self\] in self\?\.universumZu\(\) \}/);
  assert.match(auf,/presentedViewController === blatt[\s\S]+blatt\.dismiss/);
  assert.match(blatt,/override func viewDidDisappear[\s\S]+geschlossen\?\(\)\s*geschlossen = nil/);
  assert.match(auf,/blatt\.geschlossen = \{ \[weak self\][\s\S]+self\.seite == dokument[\s\S]+window\.hubaiUniversumZu\?\.\(" \+ Self\.jsText\(webID\)/);
});

test('Swift gibt beim Schließen die ursprüngliche Webnummer zurück und verwirft veraltete Rückwege',t=>{
  const bruecke=lies('Uebergabe').match(/struct Rueckmeldungen \{[\s\S]*?\n\}/)[0];
  const jsText=app.match(/static func jsText\([\s\S]*?\n    \}/)[0];
  const abschluss=auf.slice(auf.indexOf('let dokument = self.seite'),auf.indexOf('self.startUniversum = blatt'));
  const kopf=auf.match(/private func universumOeffnen\([^\n]+\{/)[0];
  const eingang=app.split('case "universum-start":')[1].split('case "live-start":')[0]
    .replace(/let ort = StartUniversum\.kugel[^\n]+/,'let ort: CGRect? = nil');
  const programm=['import Foundation',bruecke,'final class Blatt { var geschlossen: (() -> Void)? }',
    'final class Probe { var seite = UUID(); var rueckmeldungen = Rueckmeldungen(); let blatt = Blatt()',
    'var meldung = ""; func js(_ text: String) { meldung = text }',jsText,
    'func oeffnen(_ d: [String: Any]) { let id = rueckmeldungen.beginnen(d["id"] as? String)',eingang,'}',
    kopf,abschluss,'precondition(rueckmeldungen.abschliessen(id) == webID && id != webID) } }',
    'let p = Probe()',
    'for nr in ["n1","n3","n154"] { p.oeffnen(["id":nr]); p.blatt.geschlossen!(); precondition(p.meldung == "window.hubaiUniversumZu?.(\\"" + nr + "\\")") }',
    'p.oeffnen(["id":"n155"]); p.meldung = ""; p.seite = UUID(); p.blatt.geschlossen!(); precondition(p.meldung.isEmpty)'
  ].join('\n');
  const r=spawnSync('swift',['-'],{input:programm,encoding:'utf8',timeout:60000});
  if (r.error?.code==='ENOENT') return t.skip('Kein lokales Swift');
  assert.ifError(r.error);
  assert.equal(r.status,0,r.stderr);
});

test('Hin- und Rückweg gehören derselben Kugel und beachten reduzierte Bewegung',()=>{
  assert.match(blatt,/transitioningDelegate = self/);
  assert.deepEqual([...blatt.matchAll(/KugelUebergang\(auf: (\w+), leiste: nil, ort: ort, eintauchen: true\)/g)].map(m=>m[1]),['true','false']);
  assert.match(auf,/let ruhig = self\.leiste\.ruhig \|\| UIAccessibility\.isReduceMotionEnabled \|\| ort == nil/);
  assert.match(auf,/let bewegt = !leiste\.ruhig && !UIAccessibility\.isReduceMotionEnabled && [^\n]+ort != nil\s*blatt\.dismiss\(animated: bewegt\)/);
  assert.match(nativ,/let licht = eintauchen \? tiefe\([\s\S]+bild\.layer\.mask = nil\s*licht\?\.removeFromSuperlayer\(\)/);
  assert.match(nativ,/if self\.auf == kontext\.transitionWasCancelled \{ bild\.removeFromSuperview\(\) \}/);
});

test('Swift prüft die tatsächliche Bildschirmposition bei verschiedenen Kugelgrößen',t=>{
  const quelle=blatt.slice(blatt.indexOf('static func kugel('),blatt.indexOf('init(_ inhalt:'));
  const programm='import Foundation\nstruct Position {\n'+quelle+'\n}\n'+String.raw`
let fenster = CGRect(x:0,y:0,width:393,height:852)
for groesse in [44.0,87.5,124.25,172.0] {
    let m = Position.kugel(["x":48.5,"y":171.25,"b":groesse,"h":groesse],in:fenster)!
    precondition(m == CGRect(x:48.5,y:171.25,width:groesse,height:groesse))
}
for fall in [[1.0,2.0,0.0,0.0],[-400,10,40,40],[1,1,80,40],[1,1,600,600],[1,990,40,40],[Double.nan,10,20,20],[1,1,Double.infinity,30]] {
    precondition(Position.kugel(["x":fall[0],"y":fall[1],"b":fall[2],"h":fall[3]],in:fenster) == nil)
}
precondition(Position.kugel([:],in:fenster) == nil)
`;
  const r=spawnSync('swift',['-'],{input:programm,encoding:'utf8',timeout:60000});
  if (r.error?.code==='ENOENT') return t.skip('Kein lokales Swift');
  assert.ifError(r.error);
  assert.equal(r.status,0,r.stderr);
});
