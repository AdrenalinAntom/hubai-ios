import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const du = swift.slice(swift.indexOf('private func duBlase('), swift.indexOf('private func nachrichtZeit('));
const link = 'https://example.org/pfad/' + 'a'.repeat(160) + '?x=**wert**&y=2';
const beispiele = [
  'Vorher\n```swift\nlet s = "' + link + '"\n```\nNachher',
  '  ~~~txt\r\n**abc** [Link](' + link + ')\r\n  ~~~',
  'Beispiel\n    print("*x*")', '\topen("' + link + '")',
  'Siehe `' + link + '` und **mehr**', '``ein ` Zeichen``',
];

test('Nur neue eigene Code-Nachrichten zeigen den ganzen Text wörtlich', () => {
  const muster = du.match(/let codeMuster = #"\(\?m\)(.+)"#/);
  assert.ok(muster, 'Erkennung in duBlase fehlt');
  const code = new RegExp(muster[1], 'm');
  for (const text of beispiele) assert.match(text, code);
  for (const text of ['**Hallo**', link, '[Link](' + link + ')', '  Hallo\n    \nWelt', 'ein ` allein', '~~alt~~'])
    assert.doesNotMatch(text, code);
  assert.match(du, /if umgebung\.neu && text\.range\(of: codeMuster, options: \.regularExpression\) != nil \{\s*Text\(verbatim: text\)/);
  assert.match(du, /else \{\s*Text\(ChatParser\.inline\(text\)\)\.font\(schrift\.text\(stil\)\)\.foregroundColor\(schriftfarbe\)\.tint\(schriftfarbe\)/);
  // Alte Ansicht weiter weiß, neues Aussehen mit der Schriftfarbe seiner Blase.
  assert.match(du, /let schriftfarbe = umgebung\.neu \? stil\.text : Color\.white\s/);
});

test('Platz für lange Zeilen bei normaler und großer Schrift, ohne Querbewegung', () => {
  const feld = du.match(/Text\(verbatim: text\)([^}]+)/)?.[1] ?? '';
  assert.match(feld, /\.font\(schrift\.text\(stil\)\.monospaced\(\)\)/);
  assert.match(feld, /\.foregroundColor\(schriftfarbe\)/);
  assert.match(feld, /\.lineLimit\(nil\)\s*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.doesNotMatch(du, /ScrollView|minimumScaleFactor|\.clipped\(/);
  const verlauf = swift.slice(swift.indexOf('nachricht(n, i).id(n.id)'));
  const rand = Number(verlauf.match(/\.padding\(\.horizontal, (\d+)\)/)?.[1]);
  const links = Number(du.match(/\.padding\(\.leading, schriftstufe\.isAccessibilitySize \? 12 : umgebung\.neu \? (\d+) : 48\)/)?.[1]);
  const innen = Number(du.match(/\.padding\(\.horizontal, umgebung\.neu \? (\d+) : 14\)/)?.[1]);
  // Synthetisches Raster mit 0,65 em pro Zeichen, keine SwiftUI-Messung.
  for (const breite of [320, 375, 390, 430]) {
    assert.equal(breite - 2 * (rand + innen) - links, breite - 128);
    for (const schrift of [17, 26, 53]) {
      const platz = breite - 2 * (rand + innen) - (schrift > 30 ? 12 : links); // ab den Bedienungshilfen-Größen fast die ganze Breite
      const zelle = schrift * 0.65;
      const spalten = Math.floor(platz / zelle);
      assert.ok(spalten >= 6);
      const zeilen = link.match(new RegExp('.{1,' + spalten + '}', 'g'));
      assert.ok(zeilen.length > 1);
      assert.equal(zeilen.join(''), link);
      for (const zeile of zeilen) assert.ok(zeile.length * zelle <= platz);
    }
  }
});
