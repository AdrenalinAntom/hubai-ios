// Vorschaubilder für alle Dateien (W-154). Zeichnen prüft erst das echte iPhone, hier stehen Listen und Ablauf.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { IST_MODELL, vorschauArt } from '../../homeserver/hausmeister/vorschaubild.mjs';
const quelle = (n) => readFileSync(new URL('../Hubai/' + n + '.swift', import.meta.url), 'utf8');
const nativ = quelle('Nativ'), chat = quelle('ChatInhalt'), fenster = quelle('DateiFenster'), modell = quelle('Modell3D');
const liste = (s, name) => [...new RegExp('static let ' + name + ': Set<String> = \\[([^\\]]+)\\]').exec(s)[1].matchAll(/"(\w+)"/g)].map((m) => m[1]);
const mit = [...nativ.slice(nativ.indexOf('mitVorschau = Set'), nativ.indexOf('split(separator: " ").map(String.init))')).matchAll(/"([a-z0-9 ]+)"/g)].flatMap((m) => m[1].trim().split(' '));

test('Das iPhone fragt nur nach Bildern, die hubai auch machen kann', () => {
  assert.ok(mit.length > 80); for (const e of mit) assert.ok(vorschauArt('x.' + e), e);
  for (const e of liste(chat, 'vonHubai')) { assert.equal(vorschauArt('x.' + e), 'bild', e); assert.ok(liste(chat, 'bildEndung').includes(e), e); }
  for (const e of liste(modell, 'vonHubai')) assert.ok(IST_MODELL.test('x.' + e), e);
  for (const e of ['env', 'pem', 'exe']) assert.ok(!mit.includes(e));
});
test('Fenster: Fassung von hubai zum Ansehen, geteilt wird das Original, sonst zeigt iOS die Datei selbst', () => {
  assert.match(fenster, /case \.failure\(let e\) where ansicht != nil && !e\.netz:\s+self\.ohneAnsicht = true\s+self\.laden\(\)/);
  assert.match(fenster, /func zumTeilen\([^]*?holen \{ \[weak self\]/);
  assert.match(fenster, /if ansicht == nil \{ self\.datei = f \} else \{ self\.zumAnsehen = f \}/);
  assert.match(fenster, /if let zumAnsehen \{ Self\.weg\(zumAnsehen\) \}/);
});
test('Karte: fester Platz fürs Bild, ohne Bild wieder die flache Karte', () => {
  const karte = chat.slice(chat.indexOf('struct DateiKarte: View'), chat.indexOf('// MARK: Link-Vorschau'));
  assert.match(karte, /if mitBild \{ grossesBild\(sf\) \}/); assert.match(karte, /if !mitBild \{ zeichen\(u, sf\) \}/);
  assert.match(karte, /\.frame\(height: min\(bildHoehe, 240\)\)\s+\.clipped\(\)/); assert.match(karte, /hakt: \{ if \$0 \{ ohneBild = true \} \}/);
});
