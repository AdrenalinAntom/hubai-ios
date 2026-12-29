import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = n => readFileSync(new URL('../Hubai/' + n + '.swift', import.meta.url), 'utf8');
const nativ = lies('Nativ'), projekt = lies('ChatProjekt');
const teil = (text, start, ende) => {
  const i = text.indexOf(start), j = text.indexOf(ende, i + start.length);
  assert.ok(i >= 0 && j > i, start);
  return text.slice(i,j);
};
const knopf = teil(projekt,'struct ThreadSchritteBlatt:','private func beobachten()');
const wechsel = teil(nativ,'private func ausSchritten(', '@ViewBuilder private func threadMenue(');

test('Ein Funke im geöffneten Blatt, unabhängig vom Inhalt der Schritte', () => {
  assert.match(knopf, /_ziel = State\(initialValue: modell\.menueStand\)/);
  assert.match(knopf, /if passt && modell\.universumErlaubt\(ziel\)[^]*Button \{ zeigen\(ziel\) \}/);
  assert.match(knopf, /"sparkles"[^]*frame\(width: 44, height: 44\)[^]*accessibilityLabel\("Thread im Universum zeigen"\)[^]*disabled\(!wechselErlaubt\)/);
  assert.match(knopf, /Button\("Fertig"\) \{ schliessen\(\) \}/);
  assert.doesNotMatch(knopf + wechsel, /HubaiAPI|\.laden\(|\.senden\(|imUniversumZeigen\(stand,/);
  assert.match(nativ, /sheet\(isPresented: \$schritteAuf, onDismiss: nachSchritten\) \{\s*ThreadSchritteBlatt\(modell: m, wechselErlaubt: punktErlaubt, zeigen: ausSchritten\)/);
});

test('Beim Verlassen und bei beiden Wegen in den Hintergrund entfällt die Vormerkung', () => {
  const rahmen = teil(nativ,'struct ChatAnsicht:', 'private struct ThreadUniversum:');
  assert.match(rahmen, /onChange\(of: chatPhase\)\s*\{\s*if \$0 != \.active \{[^}]*schrittZiel = nil/);
  assert.match(rahmen, /willResignActiveNotification\)\) \{ _ in[^}]*schrittZiel = nil/);
  assert.match(rahmen, /onDisappear \{[^}]*m\.stopp\(\)[^}]*schrittZiel = nil/);
});

test('Swift führt die beiden echten Übergänge aus, auch bei Abbruch und Doppeltipp', t => {
  const swift = [
    teil(nativ,'struct ChatStand:', 'enum ChatAktion'),
    'final class Modell {',
    '  var erlaubt = true, ziele = [ChatStand]()',
    '  func universumErlaubt(_ s: ChatStand) -> Bool { erlaubt }',
    '  func imUniversumZeigen(_ s: ChatStand) { ziele.append(s) }',
    '}',
    'final class Probe {',
    '  let m = Modell(), a = ChatStand(id:"a",generation:1)',
    '  var schritteAuf = true, fokus = true, punktErlaubt = true',
    '  var schrittZiel: ChatStand?, generation = 1',
    '  func menuePasst(_ s: ChatStand) -> Bool { s.id == a.id && s.generation == generation }',
    wechsel,
    '  func pruefen() {',
    '    ausSchritten(a); ausSchritten(a)',
    '    precondition(!schritteAuf && fokus && schrittZiel == a && m.ziele.isEmpty)',
    '    nachSchritten(); nachSchritten()',
    '    precondition(!fokus && m.ziele == [a] && schrittZiel == nil)',
    '  }',
    '  func abbruch(_ fallNr: Int) {',
    '    if fallNr != 0 { ausSchritten(a) }',
    '    if fallNr == 1 { generation = 3 }',
    '    if fallNr == 2 { punktErlaubt = false }',
    '    if fallNr == 3 { m.erlaubt = false }',
    '    if fallNr == 4 { schritteAuf = true }',
    '    if fallNr == 5 { schrittZiel = nil }',
    '    nachSchritten()',
    '    generation = 1; punktErlaubt = true; m.erlaubt = true; schritteAuf = false',
    '    ausSchritten(a); nachSchritten()',
    '    precondition(fokus && m.ziele.isEmpty && schrittZiel == nil)',
    '  }',
    '  func ablehnen() {',
    '    ausSchritten(ChatStand(id:"b",generation:1))',
    '    generation = 3; ausSchritten(a); generation = 1',
    '    punktErlaubt = false; ausSchritten(a); punktErlaubt = true',
    '    m.erlaubt = false; ausSchritten(a)',
    '    precondition(schritteAuf && fokus && m.ziele.isEmpty && schrittZiel == nil)',
    '  }',
    '}',
    '@main struct Test { static func main() {',
    '  Probe().pruefen(); Probe().ablehnen(); for i in 0...5 { Probe().abbruch(i) }',
    '} }',
  ].join('\n');
  const r = swiftLauf({ 'Wechsel.swift': swift });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-2400));
});
