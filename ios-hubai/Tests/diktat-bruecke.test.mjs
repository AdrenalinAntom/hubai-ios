import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const swift = readFileSync(new URL('../Hubai/HubaiApp.swift', import.meta.url), 'utf8');
test('Diktat – Kennung bleibt an der Rückmeldung der ursprünglichen Aufnahme', () => {
  assert.match(swift,/window\.HUBAI_MIKRO_ID=true;/);
  assert.match(swift,/UUID\(uuidString: \$0\)/);
  assert.match(swift,/Sprache\.shared\.start\(controller: self, id: id, aufnahme: aufnahme, dokument: seite\)/);
  const start = swift.slice(swift.indexOf('func start(controller:'),swift.indexOf('func webStopp('));
  assert.match(start,/if let aufnahme \{ daten\["aufnahme"\] = aufnahme \}\s+c\?\.senden\(daten, dokument: dokument\)/);
  assert.match(swift,/DispatchQueue\.main\.async \{\s*if let dokument, self\.seite != dokument \{ return \}\s*self\.web\.evaluateJavaScript/);
  assert.doesNotMatch(start,/daten\["aufnahme"\] = (self\.)?webAufnahme/);
});
test('Diktat – nur der Besitzer darf stoppen oder eine Berechtigungsabfrage verwerfen', () => {
  assert.match(swift,/Sprache\.shared\.webStopp\(controller: self, aufnahme: aufnahme/);
  assert.match(swift,/guard webBesitzer === controller, webAufnahme == aufnahme else \{ return \}\s+if verwerfen && aufnahme != nil \{\s+abbrechen\(\)/);
  assert.match(swift,/func start\(melden:[^\n]+\n\s+webTrennen\(\)/);
  assert.match(swift,/func abbrechen\(\) \{\s+webTrennen\(\)\s+lauf \+= 1\s+startNr \+= 1/);
  assert.match(swift,/if self\.startNr == nr \{ self\.los\(id: nil\)/);
});

test('Diktat – Dokumentwechsel und WebKit-Ende beenden nur das zugehörige Webmikrofon',()=>{
  const block=name=>swift.split(name)[1].split('\n    }')[0];
  for (const weg of ['didCommit n:', 'func webViewWebContentProcessDidTerminate(']) {
    assert.match(block(weg),/Sprache\.shared\.webSeiteBeenden\(controller: self\)/);
  }
  assert.doesNotMatch(block('didStartProvisionalNavigation n:'),/webSeiteBeenden/);
  assert.match(block('func webSeiteBeenden('),/guard webBesitzer === controller else \{ return \}\s+abbrechen\(\)/);
  assert.match(swift,/requestAuthorization \{ st in\s+DispatchQueue\.main\.async \{\s+guard self\.startNr == nr else \{ return \}[\s\S]*?requestRecordPermission/);
  for(const name of ['private func fertigMelden()', 'private func ende(fehler:']) {
    assert.match(block(name),/webBesitzer = nil\s+webAufnahme = nil/);
  }
});
