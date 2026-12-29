import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const ui = readFileSync(new URL('../Hubai/Universum.swift', import.meta.url), 'utf8');
function teil(von, bis) {
  const start = ui.indexOf(von);
  const ende = ui.indexOf(bis, start);
  assert.ok(start >= 0 && ende > start);
  return ui.slice(start, ende);
}
const status = teil('enum Ladezustand:', 'struct Ladeansicht:');
const ansicht = teil('struct Ladeansicht:', 'private func leeren(');
const einstieg = teil('if (innen || imThread || vonStartseite)', 'netz\n                    .id(sitzung)');

test('Inaktive Ansicht bleibt verdeckt und die Ladeansicht erhält keine privaten Inhalte', () => {
  assert.match(einstieg, /&& !empfangen \{[\s\S]*Color\.black[\s\S]*else if innen && \(!eingang.erlaubt \|\| !eingang.verbunden\) \{\s*Ladeansicht/);
  assert.doesNotMatch(ansicht, /HubaiAPI|\.post\(|Threadstand|Freigabe|Bereichstreffer|TimelineView|Knoten|Aufruf|\.gesture\(/);
  assert.match(einstieg, /erneut: \{ versuch \+= 1 \}/);
  assert.match(ansicht, /if lage\.fehler \{\s*Button \{\s*wiederholung = sitzung[\s\S]*?erneut\(\)/);
  assert.match(ui, /leeren\(gesperrt: gesperrt\)/);
});

test('Direkte Rückwege bleiben vor dem scrollbaren Inhalt und unabhängig vom Ladezustand', () => {
  assert.match(ansicht, /VStack\(spacing: 0\) \{\s*if let rueckweg \{\s*Button\(rueckweg, action: uebersicht\)[\s\S]*GeometryReader[\s\S]*ScrollView/);
  assert.match(einstieg, /zurKugel: imThread \|\| vonStartseite \? nil : \{ eingetaucht = false \}/);
  assert.match(ansicht, /Button\("Zurück zur Kugel", action: zurKugel\)/);
  assert.match(ansicht, /configuration.label.fixedSize\(horizontal: false, vertical: true\)/);
  assert.match(ansicht, /minHeight: 48/);
  assert.doesNotMatch(ansicht, /lineLimit|minimumScaleFactor|\.clipped\(/);
  const vorschau = teil('struct UniversumLadeVorschau:', 'struct UniversumBereicheVorschau:');
  assert.match(vorschau, /accessibility5/);
  assert.match(vorschau, /width: 320, height: 568/);
});

test('Ruhige Darstellung ohne Drehung und mit lesbarer Statusmeldung', () => {
  assert.match(einstieg, /transition\(ruhig \? .identity : .opacity\)/);
  assert.match(ansicht, /if !lage.fehler && !ruhig \{\s*ProgressView/);
  assert.match(ansicht, /Text\(lage.titel\)[\s\S]*?accessibilityFocused\(\$meldungImFokus, equals: lage\)/);
  assert.match(ansicht, /onChange\(of: lage\) \{ meldungImFokus = \$0 \}/);
  assert.match(ansicht, /RadialGradient[\s\S]*allowsHitTesting\(false\).accessibilityHidden\(true\)/);
});

test('Swift prüft langsamen Start, Verbindungsfehler, Sperre, erneuten Versuch und alle Rückwege', t => {
  const weg = ui.match(/private var rueckweg: String \{[^\n]+/)[0].replace('private ', '');
  const programm = [status, 'struct Weg { let imThread: Bool; let vonStartseite: Bool', weg, '}',
    String.raw`
func pruefe(_ laden: Bool, _ erlaubt: Bool, _ erneut: Bool, _ sichtbar: Bool,
            _ erwartet: Ladezustand, _ fehler: Bool) {
    let lage = Ladezustand(laedt: laden, erlaubt: erlaubt, neuerVersuch: erneut, fehlerSichtbar: sichtbar)
    precondition(lage == erwartet && lage.fehler == fehler && !lage.titel.isEmpty)
}
pruefe(false,true,false,false,.laden,false)
pruefe(true,true,false,true,.laden,false)
pruefe(false,true,false,true,.verbindung,true)
pruefe(false,false,false,false,.gesperrt,true)
pruefe(true,false,true,false,.erneut,false)
pruefe(true,true,true,true,.erneut,false)
pruefe(false,false,false,true,.gesperrt,true)
precondition(Set([Ladezustand.laden, .erneut, .gesperrt, .verbindung].map(\.titel)).count == 4)
precondition(Weg(imThread:true,vonStartseite:false).rueckweg == "Zum Thread")
precondition(Weg(imThread:false,vonStartseite:true).rueckweg == "Zur Startseite")
precondition(Weg(imThread:false,vonStartseite:false).rueckweg == "Übersicht")
print("OK")
`].join('\n');
  const lauf = spawnSync('swift', ['-'], {input: programm, encoding:'utf8', timeout:60000});
  if (lauf.error?.code === 'ENOENT') return t.skip('Kein lokales Swift');
  assert.ifError(lauf.error);
  assert.equal(lauf.status, 0, lauf.stderr);
  assert.equal(lauf.stdout.trim(), 'OK');
});
