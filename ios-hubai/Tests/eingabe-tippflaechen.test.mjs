import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const bereich = swift.slice(swift.indexOf('private var eingabeBereich:'), swift.indexOf('private var anhangMenue:'));
const tasten = swift.slice(swift.indexOf('private var anhangMenue:'), swift.indexOf('.gesture(DragGesture', swift.indexOf('private var micKnopf:')));
const rand = Number(swift.match(/func eingabeTippflaeche\(_ neu: Bool\) -> some View \{\s*padding\(neu \? (\d+) : 0\)/)?.[1]);

test('Alle sechs Trefferbereiche liegen im Label bzw. vor der Mikrofon-Geste', () => {
  assert.match(swift.slice(swift.indexOf('func eingabeTippflaeche')), /func eingabeTippflaeche[^{]+\{[^{}]+\.background \{\s*if neu \{\s*Color\.clear\.contentShape\(Rectangle\(\)\)/);
  assert.equal(34 + 2 * rand, 44);
  const flaechen = tasten.split('.eingabeTippflaeche(umgebung.neu)');
  assert.equal(flaechen.length, 7);
  const symbole = ['"plus"', 'm.stoppen()', 'mic.sendenNachStopp = true', '"waveform"', 'abschicken(', '"mic"'];
  for (const [i, symbol] of symbole.entries()) {
    const teil = flaechen[i].slice(flaechen[i].lastIndexOf(i === 5 ? 'private var micKnopf:' : 'Button'));
    assert.ok(teil.includes(symbol), symbol);
    assert.match(teil, /\.frame\(width: 34, height: 34\)[^{}]*$/);
    if (i < 5) {
      assert.ok(teil.includes('} label: {'));
      assert.match(flaechen[i+1], /^\s*\}/);
    }
  }
  assert.match(flaechen[5], /\.scaleEffect[\s\S]*\.contentShape\(Circle\(\)\)\s*$/);
  assert.equal(flaechen[6].trim(), '');
});

test('Kamera nur in Ruhe, eigene 44pt-Taste und ein einziges stabiles Schreibfeld', () => {
  const zeile = bereich.match(/HStack\(alignment: \.center, spacing: (\d+)\) \{\s*anhangMenue\s*TextField[\s\S]+?eingabeAktionen\s*\}\s*\.padding\(\.horizontal, (-?\d+)\)/);
  assert.ok(zeile);
  assert.equal(zeile[0].match(/TextField\(/g).length,1);
  assert.match(zeile[0], /TextField\("Frag Hubai"[\s\S]*\.focused\(\$fokus\)[\s\S]*padding\(\.horizontal, 10\)[\s\S]*if kameraDirekt \{[\s\S]+guard kameraDirekt else \{ return \}\s*kameraAuf = true[\s\S]*frame\(width: 44, height: 44\)/);
  assert.match(bereich, /size\.width >= 350 \} action: \{ platzFuerKamera = \$0 \}/);
  assert.match(bereich, /umgebung\.neu && platzFuerKamera && schriftstufe <= \.large && kameraFrei &&\s*!fokus && !wechselGesperrt && !wechselt &&\s*!m\.laeuft && !m\.laedtHoch && !sprachmodus && !fotosAuf && !dateienAuf &&\s*UIImagePickerController\.isSourceTypeAvailable\(\.camera\)/);
  assert.match(bereich, /private var kameraFrei: Bool \{\s*!mikroBeruehrt && !druck\.aktiv && !mic\.hoert && !mic\.prueft && !mic\.sendenNachStopp\s*\}/);
  assert.match(tasten,/guard !umgebung\.neu \|\| kameraFrei else \{ return \}\s*kameraAuf = true\s*\} label: \{ Label\("Kamera"[^\n]+\s*\.disabled\(umgebung\.neu && !kameraFrei\)/);
  assert.match(zeile[0], /\.lineLimit\(1\.\.\.zeilenImEntwurf\).*\s+\.frame\(maxWidth: \.infinity, minHeight: 34, alignment: \.leading\)/);
  assert.match(bereich, /\.padding\(\.horizontal, umgebung.neu \? 7 : 12\)[^{}]+\.padding\(\.horizontal, 10\)/);
  assert.match(tasten, /if mic\.hoert \|\| \(leer \? !m\.laeuft : umgebung\.neu\) \{\s*micKnopf\s*\}\s*if m\.laeuft && leer && !mic\.hoert/);
  const abstand = Number(zeile[1]), aussen = 10 + 7 + Number(zeile[2]);
  const taste = 34 + 2 * rand;
  assert.ok(aussen >= 10);
  for (const breite of [320, 349, 350, 375, 390, 393, 430]) {
    for (const zustand of ['leer', 'Kamera', 'Entwurf', 'Aufnahme', 'Stopp']) {
      const kamera = zustand === 'Kamera' && breite >= 350;
      const anzahl = zustand === 'Stopp' ? 2 : kamera ? 4 : 3;
      const feld = breite - 2 * aussen - anzahl * (taste + abstand);
      if (!kamera) assert.ok(feld >= breite - 34 - anzahl * (34 + 6));
      assert.ok(feld - 20 >= (kamera ? 132 : 146));
      for (const schrift of [21, 42]) for (const zeilen of [1, 3, 6]) {
        const text = Math.max(34, schrift * zeilen);
        const hoehe = Math.max(taste, text);
        let x = aussen;
        for (const [w, h] of [[taste,taste], [feld,text], ...Array(anzahl - 1).fill([taste,taste])]) {
          const y = (hoehe - h) / 2;
          assert.ok(y >= 0 && y + h <= hoehe && x + w <= breite - aussen);
          x += w + abstand;
        }
        assert.equal(x - abstand, breite - aussen);
      }
    }
  }
});

test('Schreibfläche – kurze Ansicht bei Diktat, Tastatur und großer Schrift behält alle Eingaben', () => {
  const zeilen = swift.split('private var zeilenImEntwurf: Int {')[1]?.split('\n    }')[0] ?? '';
  assert.match(zeilen, /schriftstufe\.isAccessibilitySize \{\s*let eng = mic\.hoert \|\| !anhangEntwuerfe\.isEmpty \|\| entwurfFehler != nil\s*return fokus && eng \? 1 : 2/);
  assert.match(zeilen, /mic\.hoert \{ return fokus \? 2 : 4 \}/);
  assert.match(zeilen, /return 6/);
  assert.match(bereich, /TextField\("Frag Hubai", text: \$eingabe, axis: \.vertical\)\s*\.lineLimit\(1\.\.\.zeilenImEntwurf\)/);
  assert.doesNotMatch(bereich, /eingabe\s*=|eingabe\.prefix|mic\.text\s*=/);
  assert.match(bereich, /if diktatKompakt[\s\S]*Text\(verbatim: mic\.text\)[\s\S]*\.truncationMode\(\.head\)/);
  assert.match(bereich, /if !diktatKompakt && mic\.hoert && !mic\.text\.isEmpty/);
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
