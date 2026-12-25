import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const inhalt = swift('ChatInhalt'), nativ = swift('Nativ');

test('Öffnungswerte je Feld, nur im neuen Chat', () => {
  // Nur die eng begrenzten Swift-Vergleiche und Zahlen auswerten.
  const neu = inhalt.match(/let neu = \(d\["(\w+)"\] as\? NSNumber\).map \{ CFGetTypeID\(\$0\) == CFBooleanGetTypeID\(\) && \$0.boolValue \} \?\? false/);
  const form = inhalt.match(/eckig: neu && d\["(\w+)"\] as\? String == "(\w+)"/);
  const groesse = inhalt.match(/let groesse = neu \? d\["(\w+)"\] as\? String : nil/);
  const faktor = inhalt.match(/faktor: groesse == "(\w+)" \? ([\d.]+) : groesse == "(\w+)" \? ([\d.]+) : nil/);
  assert.ok(neu && form && groesse && faktor);
  function lesen(d) {
    const aktiv = d[neu[1]] === true, g = aktiv ? d[groesse[1]] : null;
    return [aktiv && d[form[1]] === form[2], g === faktor[1] ? +faktor[2] : g === faktor[3] ? +faktor[4] : null];
  }
  for (const chat_stil of ['rund', 'eckig']) {
    for (const [chat_groesse, wert] of [['klein', 0.9], ['normal', null], ['gross', 1.17]]) {
      const d = { chat_stil, chat_groesse };
      assert.deepEqual(lesen({ ...d, neu: true }), [chat_stil === 'eckig', wert]);
      assert.deepEqual(lesen({ ...d, neu: false }), [false, null]);
      assert.deepEqual(lesen({ ...d, neu: 1 }), [false, null]);
      assert.deepEqual(lesen(d), [false, null]);
    }
  }
  for (const x of [undefined, null, 1, true, ['gross'], ['eckig'], {}, 'Gross', 'eckig ']) {
    assert.deepEqual(lesen({ neu: true, chat_stil: x, chat_groesse: 'gross' }), [false, 1.17]);
    assert.deepEqual(lesen({ neu: true, chat_stil: 'eckig', chat_groesse: x }), [true, null]);
  }
});

test('Eigener Text, Live-Absatz, beide Listen, Zitat und fertiger Text teilen die Skalierung', () => {
  assert.match(nativ, /Text\(ChatParser.inline\(text\)\).font\(schrift.text\(stil\)\).foregroundColor\(schriftfarbe\)/);
  assert.match(inhalt, /@ScaledMetric\(relativeTo: .body\) private var basis: CGFloat = 17/);
  assert.match(inhalt, /return stil.faktor.map \{ basis \* \$0 \}/);
  assert.match(inhalt, /return punkte\(stil\).map \{ Font.system\(size: \$0\) \} \?\? .body/);
  const block = inhalt.slice(inhalt.indexOf('private func block('), inhalt.indexOf('struct WahlText'));
  assert.equal(block.match(/Text\(ChatParser.inline\((t|rest|e\.0)\)\).font\(schrift.text\(stil\)\)/g)?.length, 4);
  assert.match(block, /font\(schrift.text\(stil\).weight\(.semibold\).monospacedDigit\(\)\)/);
  assert.equal(block.match(/wahl\((t|rest|e\.0), .body/g)?.length, 4);
  assert.match(block, /let inhalt = ChatParser.inline\(t\)[^]*WahlText\(text: inhalt, chips: chips, art: stilArt, punkte: schrift.punkte\(stil\)/);
  assert.match(nativ, /TechnikEinklapper\(stil: stil\) \{ AntwortInhalt\(text: t.technik, stil: stil/);
  assert.match(inhalt, /Self.bauen\(text, art: art, punkte: punkte/);
  assert.match(inhalt, /\.font: schrift\(art, punkte: punkte/);
  assert.match(inhalt, /t.adjustsFontForContentSizeCategory = punkte == nil/);
  assert.match(inhalt, /if let punkte \{[\s\S]*?return .monospacedSystemFont[\s\S]*?else \{[\s\S]*?UIFont.preferredFont/);
});

test('Große Systemschrift bleibt bei beiden Breiten einmal skaliert, Überschriften bleiben erkennbar', () => {
  const titel = inhalt.match(/return gross \? .system\(size: p \* ([\d.]+), weight: .bold\) : .system\(size: p, weight: .semibold\)/);
  assert.ok(titel);
  assert.match(inhalt, /schrift.titel\(stil, gross: n <= 2\)/);
  assert.match(inhalt, /wahl\(t, n <= 2 \? .title3 : .headline, fett: n <= 2\)/);
  const ui = inhalt.match(/let p = art == .title3 \? punkte \* ([\d.]+) : punkte/);
  assert.equal(ui[1], titel[1]);
  assert.match(inhalt, /basis = .systemFont\(ofSize: p, weight: art == .headline \? .semibold : .regular\)/);
  assert.doesNotMatch(inhalt.slice(inhalt.indexOf('if let punkte {'), inhalt.indexOf('basis = UIFont.preferredFont')), /UIFontMetrics|scaledFont/);
  // Synthetisches Breitenmodell, kein Ersatz für die Layoutmessung in ChatStilTests.swift.
  const faktor = inhalt.match(/faktor: groesse == "klein" \? ([\d.]+) : groesse == "gross" \? ([\d.]+) : nil/);
  for (const breite of [320, 390]) {
    for (const basis of [17, 53]) {
      const punkte = [+faktor[1], 1, +faktor[2]].map(f => basis * f);
      assert.ok(punkte[0] < punkte[1] && punkte[1] < punkte[2]);
      for (const text of ['A', 'Wort '.repeat(60)]) {
        const zeilen = punkte.map(p => Math.ceil(text.length / Math.floor((breite - 32 - 24 - 28) / (p / 2))));
        if (text === 'A') assert.deepEqual(zeilen, [1, 1, 1]);
        else assert.ok(zeilen[0] < zeilen[2]);
      }
      assert.ok(punkte[2] * Number(titel[1]) > punkte[2]);
    }
  }
});
