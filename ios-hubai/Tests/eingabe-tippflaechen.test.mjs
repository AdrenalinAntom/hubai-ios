import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const bereich = swift.slice(swift.indexOf('private var eingabeBereich:'), swift.indexOf('private var anhangMenue:'));
const tasten = swift.slice(swift.indexOf('private var anhangMenue:'), swift.indexOf('.gesture(DragGesture', swift.indexOf('private var micKnopf:')));
const rand = Number(swift.match(/func eingabeTippflaeche\(_ neu: Bool\) -> some View \{\s*padding\(neu \? (\d+) : 0\)/)?.[1]);

test('Alle sechs Trefferbereiche liegen im Label bzw. vor der Mikrofon-Geste', () => {
  assert.match(swift.slice(swift.indexOf('func eingabeTippflaeche')), /func eingabeTippflaeche[^{]+\{[^{}]+\.background \{\s*if neu \{\s*Color\.clear\.contentShape\(Rectangle\(\)\)/);
  const mass = Number(swift.match(/private var tastenMass: CGFloat \{ umgebung\.neu \? (\d+) : 34 \}/)[1]);
  assert.equal(mass + 2 * rand, 44);
  const flaechen = tasten.split('.eingabeTippflaeche(umgebung.neu)');
  assert.equal(flaechen.length, 7);
  const symbole = ['"plus"', 'm.stoppen()', 'aufnahmeSenden()', '"waveform"', 'abschicken(', '"mic"'];
  for (const [i, symbol] of symbole.entries()) {
    const teil = flaechen[i].slice(flaechen[i].lastIndexOf(i === 5 ? 'private var micKnopf:' : 'Button'));
    assert.ok(teil.includes(symbol), symbol);
    assert.match(teil, i === 0 ? /\.frame\(width: umgebung\.neu \? 36 : 34, height: umgebung\.neu \? 36 : 34\)[^{}]*$/ : /\.frame\(width: tastenMass, height: tastenMass\)[^{}]*(?:\{[^{}]*\}[^{}]*)*$/);
    if (i < 5) {
      assert.ok(teil.includes('} label: {'));
      assert.match(flaechen[i+1], /^\s*\}/);
    }
  }
  assert.match(flaechen[5], /\.scaleEffect[\s\S]*\.contentShape\(Circle\(\)\)\s*$/);
  assert.equal(flaechen[6].trim(), '');
});

test('Kamera steht im Plus-Menü, ein einziges stabiles Schreibfeld in einer oder zwei Zeilen', () => {
  const bausteine = readFileSync(new URL('../Hubai/Bausteine.swift', import.meta.url), 'utf8');
  const feld = bereich.match(/let anordnung = EingabeAnordnung\(eng: eng\)\s+anordnung \{([^]+?)\n {20}\}\n/)?.[1];
  assert.ok(feld);
  // Vier feste Teile: Der Wechsel zwischen einer und zwei Zeilen ordnet nur um, das Feld behält Fokus und Entwurf.
  assert.equal(feld.match(/^ {24}\S/gm).filter(z => !z.trim().startsWith('.')).length, 4);
  assert.match(feld, /TextField\(mic\.hoert \? hoerHinweis : "Frag Hubai", text: feldText, axis: \.vertical\)[^]*\.focused\(\$fokus\)[^]*anhangMenue\s+ZStack\(alignment: \.leading\) \{ if !eng \{ kiKnopf[^\n]*\s+eingabeAktionen/);
  assert.match(bausteine, /struct EingabeAnordnung: Layout[^]*guard subviews\.count == 4/);
  assert.doesNotMatch(bereich, /kameraAuf/);
  assert.match(bereich, /private var kameraFrei: Bool \{\s*!mikroBeruehrt && !druck\.aktiv && !mic\.hoert && !mic\.prueft && !mic\.sendenNachStopp\s*\}/);
  assert.match(tasten, /guard !umgebung\.neu \|\| kameraFrei else \{ return \}\s*kameraAuf = true\s*\} label: \{ Label\("Kamera"[^\n]+\s*\.disabled\(umgebung\.neu && !kameraFrei\)/);
  assert.match(tasten, /if mic\.hoert \|\| \(leer \? !m\.belegt : umgebung\.neu\) \{\s*micKnopf\s*\}\s*if m\.laeuft && leer && !mic\.hoert/);
  const luecke = Number(bausteine.match(/static let luecke: CGFloat = (\d+)/)[1]);
  const [, innen] = bereich.match(/\.padding\(\.horizontal, umgebung\.neu \? (\d+) : 12\)/).map(Number);
  const [, ruhe, tippen] = bereich.match(/\.padding\(\.horizontal, umgebung\.neu \? eingabeEng \? (\d+) : (\d+) : 10\)/).map(Number);
  assert.deepEqual([ruhe, tippen], [16, 8]);
  // Eine Zeile ist 56 hoch: Taste 44, darum je 6
  assert.equal(44 + 2 * innen, 56);
  for (const breite of [320, 349, 375, 390, 430]) {
    const eng = breite - 2 * (ruhe + innen) - 3 * 44 - 2 * luecke;
    assert.ok(eng - 16 >= 100, `Platz für „Frag Hubai“ bei ${breite}: ${eng}`);
    assert.ok(breite - 2 * (tippen + innen) - 16 >= 0.85 * breite - 16, 'beim Schreiben fast die ganze Breite');
  }
});

test('Schreibfläche – das Diktat bekommt dieselben Zeilen wie das Schreiben, kurz nur mit Tastatur, Anhang und Fehler', () => {
  const zeilen = swift.split('private var zeilenImEntwurf: Int {')[1]?.split('\n    }')[0] ?? '';
  assert.match(zeilen, /let eng = fokus && \(!anhangEntwuerfe\.isEmpty \|\| entwurfFehler != nil\)\s*if schriftstufe\.isAccessibilitySize \{ return eng \? 1 : 2 \}\s*return eng \? 3 : 6\s*$/);
  // Kürzer war es beim Diktat nur, weil Aufnahmezeile und Vorschau darüber Platz brauchten.
  assert.doesNotMatch(zeilen, /mic\./);
  assert.match(bereich, /TextField\(mic\.hoert \? hoerHinweis : "Frag Hubai", text: feldText, axis: \.vertical\)\s*\.lineLimit\(1\.\.\.zeilenImEntwurf\)/);
  assert.doesNotMatch(bereich, /eingabe\s*=|eingabe\.prefix|mic\.text\s*=/);
  assert.match(bereich, /if mic\.hoert && !umgebung\.neu \{[\s\S]*?if !mic\.text\.isEmpty \{\s*Text\(mic\.text\)[^\n]*\.truncationMode\(\.head\)/);
  assert.equal(bereich.match(/Text\((?:verbatim: )?mic\.text\)/g).length, 1, 'gekürzt nur noch in der alten Ansicht');
  assert.match(bereich, /ScrollView\(\.vertical\) \{\s*eingabeFehler\.frame\(maxWidth: \.infinity, alignment: \.leading\)\s*\}\s*\.frame\(height: 56\)/);
});

test('Diktat – Verwerfen und Stopp passen bei großer Schrift auch über Fotos', () => {
  const bild = swift.slice(swift.indexOf('private var aufnahmeImBild:'), swift.indexOf('private var wechselGesperrt:'));
  const taste = swift.slice(swift.indexOf('private var verwerfenKnopf:'), swift.indexOf('private var micKnopf:'));
  assert.match(bild, /systemImage: mic\.prueft \? "hourglass" : "stop\.circle\.fill"/);
  for (const [teil, name] of [[bild, 'Aufnahme stoppen'], [taste, 'Verwerfen']]) {
    assert.match(teil, /diktatTaste\(/);
    assert.ok(teil.includes(name));
  }
  assert.match(swift,/func diktatTaste\([^\n]+\{[\s\S]*schriftstufe > \.large[\s\S]*\.labelStyle\(\.iconOnly\)[\s\S]*\.frame\(width: 44, height: 44\)/);
  assert.match(bereich,/mic\.bereit && !mic\.prueft \? "Ich höre zu …" : aufnahmeHinweis/);
});
