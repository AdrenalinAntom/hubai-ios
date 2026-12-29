import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift',import.meta.url),'utf8');
const teil = (text,start,ende) => {
  const i=text.indexOf(start), j=text.indexOf(ende,i+start.length);
  assert.ok(i>=0 && j>i,start);
  return text.slice(i,j);
};
const nativ=lies('Nativ');
const rueckweg=teil(nativ,'private var universumBlatt:', 'private func punktOeffnen()');

test('Eigener Knopf für die bestätigte Nummer, kein Aufgabentext im Universum',()=>{
  const karte=teil(lies('Universum'),'if let auftrag, let t = auftrag.aufgaben','Kein bestätigter Thread verfügbar');
  assert.match(karte,/Button\(action: uebersicht\)[^]*\.buttonStyle\(\.plain\)[^]*if !nurAktiv, let nr = thread\?\.punkt, let seit = thread\?\.seit, let punktZeigen/);
  assert.match(karte,/guard imThread, weg\.isEmpty, bereichAktuell, !nurAktiv[^]*\.zeile\(um: \.now, suche: filter[^]*punktZeigen\(seit, nr\)/);
  assert.doesNotMatch(karte,/HubaiAPI|\.text\b|\.punkte\b|\.laden\(|\.senden\(/);
  assert.match(nativ,/sheet\(item: universumBlatt, onDismiss: nachUniversum\)[^]*?m\.punktAntippen\(ziel: ziel\.id, seit: seit, position: nr\)[^]*?punktRueckweg = ziel/);
});

test('Nur beim Erscheinen der geprüften Checkliste zum gewählten Index scrollen',()=>{
  const blatt=teil(lies('ChatProjekt'),'struct ChecklisteBlatt:', 'struct PruefverlaufBlatt:');
  assert.match(blatt,/ScrollViewReader[^]*?\.id\(i\)[^]*?\.onAppear[^]*?rueckweg\.stand == modell\.menueStand[^]*?rueckkehrNehmen\(ziel: rueckweg\.id, sichtbar: wahlen\)[^]*?index = wahl\.position - 1[^]*?scrollTo\(index, anchor: \.center\)/);
  assert.match(blatt,/markiert != nil && markiert == wahlen\[i\]/);
  assert.match(blatt,/accessibilityAddTraits\(ausgewaehlt \? \.isSelected/);
  assert.equal(blatt.match(/\.scrollTo\(/g)?.length,1);
  assert.doesNotMatch(blatt+rueckweg,/HubaiAPI|\.laden\(|\.senden\(|asyncAfter/);
});

test('Swift führt Blattbindung, Abbruch und Öffnen nach Schließen aus',t=>{
  const code=[
    'import Foundation',
    'struct Binding<V> { let get: () -> V; let set: (V) -> Void }',
    'final class ChatModell {',
    '  struct UniversumZiel { let id=UUID(); let stand:Int }',
    '  var universumZiel:UniversumZiel?, erlaubt=true, schliessen=0, auf=0, verworfen=0',
    '  func universumSchliessen() { universumZiel=nil; schliessen+=1 }',
    '  func rueckkehrOeffnen(ziel:UUID) -> Bool { auf+=1; return erlaubt }',
    '  func rueckkehrVerwerfen(ziel:UUID) { verworfen+=1 }',
    '}',
    'final class Probe {',
    '  let m=ChatModell()',
    '  var punktRueckweg:ChatModell.UniversumZiel?',
    '  var checklisteAuf=false, schritteAuf=false, pruefverlaufAuf=false, punktErlaubt=true',
    '  func menuePasst(_ stand:Int) -> Bool { stand==1 }',
    rueckweg,
    '  func pruefen(_ variante:Int) {',
    '    let ziel=ChatModell.UniversumZiel(stand:variante==1 ? 2 : 1)',
    '    m.universumZiel=ziel',
    '    let alt=universumBlatt',
    '    if variante==0 { alt.set(nil); nachUniversum(); precondition(m.schliessen==1 && !checklisteAuf); return }',
    '    m.universumZiel=nil; punktRueckweg=ziel',
    '    alt.set(nil); precondition(m.schliessen==0)',
    '    if variante==2 { schritteAuf=true }',
    '    if variante==3 { pruefverlaufAuf=true }',
    '    if variante==4 { punktErlaubt=false }',
    '    if variante==5 { m.erlaubt=false }',
    '    nachUniversum()',
    '    schritteAuf=false; pruefverlaufAuf=false; punktErlaubt=true; m.erlaubt=true',
    '    nachUniversum()',
    '    precondition(checklisteAuf==(variante==6) && m.auf==(variante>=5 ? 1 : 0))',
    '    precondition(m.verworfen==(variante==6 ? 0 : 1))',
    '    m.universumZiel=ChatModell.UniversumZiel(stand:1); alt.set(nil); precondition(m.universumZiel != nil)',
    '  }',
    '}',
    '@main struct Test { static func main() { for i in 0...6 { Probe().pruefen(i) } } }'
  ].join('\n');
  const r=swiftLauf({'Rueckkehr.swift':code});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-2400));
});
