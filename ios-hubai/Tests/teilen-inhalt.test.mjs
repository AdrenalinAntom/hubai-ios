import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lesen = name => readFileSync(new URL('../HubaiTeilen/' + name + '.swift', import.meta.url), 'utf8');
const modell = lesen('TeilenController');
const inhalt = lesen('TeilenInhalt');
const senden = modell.slice(modell.indexOf('func senden() async'),modell.indexOf('struct TeilenAnsicht'));

test('Teilen behält Text, Einrückung und Notiz bis zu beiden Versandwegen',()=>{
  assert.doesNotMatch(senden,/text\.trimmingCharacters|notiz\.trimmingCharacters|\.prefix\(/);
  assert.match(senden,/TeilenInhalt\.nachricht\([\s\S]*text: text, schnell: [\s\S]*notiz: notiz/);
  assert.match(inhalt,/teile\.append\(text\)/);
  assert.match(inhalt,/auftrag\.append\(notiz\)/);
  assert.match(senden,/guard nachricht\.utf16\.count <= 20_000[\s\S]*for \(d, name\) in bilder/);
  assert.match(senden,/guard inhalt\.utf16\.count <= 20_000[\s\S]*"projekt-senden"[\s\S]*"text": inhalt/);
  assert.match(senden,/"chat-senden"[\s\S]*"text": nachricht, "anhaenge": anhaenge/);
});

test('Plätze werden vor dem Laden reserviert, Fehler sperren die gesamte Auswahl',()=>{
  assert.match(modell,/let platz = auswahl\.textPlatz\(\)[\s\S]*p\.loadItem[\s\S]*self\.auswahl\.text\(t, an: platz/);
  assert.match(modell,/guard let platz = auswahl\.bildPlatz\(\)[\s\S]*fotos\.append\(\(p, platz\)\)/);
  assert.match(modell,/for \(p, platz\) in fotos \{ await fotoLesen\(p, platz\) \}[\s\S]*p\.loadDataRepresentation[\s\S]*auswahl\.bild\(foto\.jpg, an: platz\)/, 'eins nach dem anderen');
  assert.match(modell,/if platz == 0 \{ vorschau = foto\.klein \}/);
  assert.match(modell,/guard offen == 0, lesefehler == nil[\s\S]*guard let inhalt = auswahl\.vollstaendig\(\) else \{\s*lesefehler/);
  assert.match(modell,/bilder = inhalt\.bilder\.enumerated\(\)\.map/);
  assert.match(inhalt,/guard bilder\.count < 10 else/);
  assert.match(inhalt,/fertig\.count == texte\.count, fotos\.count == bilder\.count else \{ return nil \}/);
  assert.match(inhalt,/texte\[platz\] = text/);
  assert.match(inhalt,/bilder\[platz\] = daten/);
  assert.doesNotMatch(modell,/self\.bilder\.append|self\.textErgaenzen/);
  assert.match(modell,/Image\(uiImage: b\)\.resizable\(\)\.scaledToFit\(\)/);
});
