import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const swift = readFileSync(new URL('../Hubai/HubaiApp.swift', import.meta.url), 'utf8');
test('Diktat – Kennung bleibt an der Rückmeldung der ursprünglichen Aufnahme', () => {
  assert.match(swift,/window\.HUBAI_MIKRO_ID=true;/);
  assert.match(swift,/UUID\(uuidString: \$0\)/);
  assert.match(swift,/Sprache\.shared\.start\(controller: self, id: id, aufnahme: aufnahme\)/);
  const start = swift.slice(swift.indexOf('func start(controller:'),swift.indexOf('func webStopp('));
  assert.match(start,/if let aufnahme \{ daten\["aufnahme"\] = aufnahme \}\s+c\?\.senden\(daten\)/);
  assert.doesNotMatch(start,/daten\["aufnahme"\] = (self\.)?webAufnahme/);
});
test('Diktat – nur der Besitzer darf stoppen oder eine Berechtigungsabfrage verwerfen', () => {
  assert.match(swift,/Sprache\.shared\.webStopp\(controller: self, aufnahme: aufnahme/);
  assert.match(swift,/guard webBesitzer === controller, webAufnahme == aufnahme else \{ return \}\s+if verwerfen && aufnahme != nil \{\s+abbrechen\(\)/);
  assert.match(swift,/func start\(melden:[^\n]+\n\s+webTrennen\(\)/);
  assert.match(swift,/func abbrechen\(\) \{\s+webTrennen\(\)\s+lauf \+= 1\s+startNr \+= 1/);
  assert.match(swift,/if self\.startNr == nr \{ self\.los\(id: nil\)/);
});
