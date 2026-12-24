// Quellprüfungen und Rechenmodell für Seitenleiste und Sprachmodus. Kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatExtras.swift', import.meta.url), 'utf8');
const [oben, sprache] = swift.split('// MARK: - Sprachmodus (H4)');
const seite = oben.slice(oben.indexOf('struct ChatSeitenleiste:'));
const teil = name => sprache.split('private struct ' + name + ': View {')[1].split('\n}')[0];
const linear = x => x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4;
const helligkeit = ([r, g, b]) => 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
const kontrast = (a, b) => (Math.max(helligkeit(a), helligkeit(b)) + 0.05) / (Math.min(helligkeit(a), helligkeit(b)) + 0.05);
const mischen = (grund, farbe, deckung) => grund.map((g, i) => g * (1 - deckung) + farbe[i] * deckung);
const hex = h => h.match(/[\dA-Fa-f]{2}/g).map(s => parseInt(s, 16) / 255);

test('Nur beim Öffnen gleiten höchstens acht Zeilen herein, nicht bei Suche, Scrollen oder Aktualisierung', () => {
  assert.match(seite, /let erste: \[String\] = neu && !aufgetreten && treffer == nil \? ersteZeilen\(mitLaeufen: laufSichtbar\) : \[\]/);
  assert.match(seite, /return Array\(zeilen\.prefix\(8\)\)/);
  assert.match(seite, /\.auftritt\(nr \?\? 7, aktiv: !erste\.isEmpty, ruhig: stil\.wenigBewegung\)/);
  assert.match(seite, /await liste\.laden\(\)[^}]*aufgetreten = true/);
  assert.match(seite, /\.onChange\(of: suchlauf\) \{ _ in aufgetreten = true \}/);
  assert.doesNotMatch(seite, /aufgetreten = false\s*\}/);
  // Treffer der Suche bleiben ohne Auftritt
  assert.match(seite, /ForEach\(t\) \{ c in chatZeile\(c\) \}/);
  // Jede Zeile, die mitzählt, gleitet auch unter demselben Namen herein
  const liste = seite.slice(seite.indexOf('private func ersteZeilen'), seite.indexOf('private func gleitend'));
  for (const name of ['"neu"', '"sprache"', '"live"', '"a-" + info.id', '"l-" + $0.id', '"p-" + $0.id', '"c-" + $0.id']) assert.ok(liste.includes(name), name);
  for (const name of ['"neu"', '"sprache"', '"live"', '"a-" + info.id', '"l-" + l.id', '"p-" + p.id', '"c-" + c.id']) assert.ok(seite.includes(', ' + name + ', erste)'), name);
});

test('Arbeit zeigt links die vier Punkte auf fester Breite, Warten bleibt ruhig', () => {
  const zeichen = seite.split('private func zeilenZeichen(')[1].split('\n    }')[0];
  assert.match(zeichen, /if arbeitet \{ Arbeitspunkte\(farbe: stil\.akzent, wenigBewegung: stil\.wenigBewegung\) \}/);
  assert.match(zeichen, /\.frame\(width: Self\.spalte, height: 26\)/);
  assert.ok(Number(seite.match(/static let spalte: CGFloat = (\d+)/)[1]) >= 26);
  assert.match(seite, /if neu \{ zeilenZeichen\(arbeitet: laeuft,/);
  assert.match(seite, /if neu \{ zeilenZeichen\(arbeitet: !l\.stand\.wartend,/);
  assert.match(seite, /ProjektIcon\(info: info, groesse: Self\.spalte\)/);
  assert.match(oben, /struct Fortschrittsbalken[^]*?\.animation\(ruhig \|\| systemRuhe \? nil : [^\n]*value: anteil\)/);
});

test('Die bisherige Liste behält Farben, Großbuchstaben, Punkte und Knopfstil', () => {
  assert.match(oben, /if neu \{ buttonStyle\(DruckStil\([^\n]*\n\s*else if zeile \{ buttonStyle\(\.plain\) \}\n\s*else \{ self \}/);
  assert.match(seite, /Text\(neu \? t : t\.uppercased\(with: Locale\(identifier: "de_DE"\)\)\)/);
  assert.match(seite, /else if laeuft \{ Circle\(\)\.fill\(Color\.green\)/);
  assert.match(seite, /if !neu \{ Circle\(\)\.fill\(l\.stand\.wartend/);
  assert.match(seite, /if neu \{\s*Image\(systemName: s\)[^\n]*foregroundColor\(stil\.akzent\)[^]*?\} else \{\s*Image\(systemName: s\)[^\n]*foregroundColor\(farbe\)/);
});

test('Kleine Schrift bleibt auf der zarten Fläche der aktuellen Zeile lesbar', () => {
  const [, hell, dunkel] = seite.match(/stil\.akzent\.opacity\(stil\.hell \? ([\d.]+) : ([\d.]+)\)/).map(Number);
  const deckung = Number(seite.match(/neu && hier \? stil\.text\.opacity\(([\d.]+)\)/)[1]);
  for (const [grund, akzent, text, zart] of [['F4F6FB', '2261DE', '162038', hell], ['F2F2F7', '2261DE', '000000', hell],
    ['0E1420', '86B6FF', 'F4F7FF', dunkel], ['05080E', '86B6FF', 'F4F7FF', dunkel]]) {
    const flaeche = mischen(hex(grund), hex(akzent), zart);
    assert.ok(kontrast(mischen(flaeche, hex(text), deckung), flaeche) >= 4.5, grund);
  }
});

test('Wellen: ein Taktgeber, keiner bei Stille, Denken, stumm, reduzierter Bewegung oder im Hintergrund', () => {
  assert.equal(sprache.match(/TimelineView\(/g).length, 1);
  const wellen = teil('Wellenringe');
  assert.match(wellen, /if takt && !still \{\s*TimelineView\(/);
  assert.match(wellen, /if still \{ return 0 \}\s*switch zustand \{\s*case \.spricht: return [\d.]+\s*case \.hoert: return pegel < 0\.08 \? 0 : [^\n]*\s*default: return 0/);
  assert.match(wellen, /guard ziel == 0, takt else \{ return \}[^]*Task\.sleep[^]*guard !Task\.isCancelled else \{ return \}\s*takt = false/);
  assert.match(wellen, /\.allowsHitTesting\(false\)\s*\.accessibilityHidden\(true\)/);
  assert.doesNotMatch(wellen, /\.blur\(|\.shadow\(|\.padding\(/);
  // Als Hintergrund der Kugel nehmen die Ringe keinen Platz ein
  assert.match(sprache, /\.background \{\s*if m\.neuesAussehen \{\s*Wellenringe\([^\n]*still: ruhe \|\| phase != \.active\)/);
  assert.match(sprache, /var ruhe: Bool \{ wenigerBewegung \|\| stil\.wenigBewegung \}/);
});

test('Ringe erscheinen am Rand der Kugel und verschwinden außen ohne Sprung', () => {
  const wellen = teil('Wellenringe');
  assert.match(wellen, /\.scaleEffect\(innen \+ \(1 - innen\) \* CGFloat\(weg\)\)\s*\.opacity\(\(1 - weg\) \* min\(1, weg \* 5\)\)/);
  const weite = Number(wellen.match(/weite: CGFloat = ([\d.]+)/)[1]);
  const deckung = weg => (1 - weg) * Math.min(1, weg * 5);
  assert.equal(deckung(0), 0);
  assert.equal(deckung(1), 0);
  // Auf niedrigen Displays (Kugel 96) und normal (190) bleiben die Ringe schmaler als das schmalste iPhone
  for (const kugel of [96, 190]) assert.ok(kugel * weite <= 320);
});

test('Farbschein in den Kugelfarben ruht ohne Zustandswechsel und lässt die Schrift lesbar', () => {
  const schein = teil('Sprachschein');
  assert.match(schein, /\.animation\(still \? nil : Animation\.easeInOut\(duration: 6\), value: zustand\)/);
  assert.doesNotMatch(schein, /repeatForever|TimelineView|\.blur\(/);
  const farben = [...sprache.split('enum SprachFarbe')[1].split('\n}')[0].matchAll(/Color\(red: ([\d.]+) \/ 255, green: ([\d.]+) \/ 255, blue: ([\d.]+)( \/ 255)?\)/g)]
    .map(f => [f[1] / 255, f[2] / 255, f[4] ? f[3] / 255 : +f[3]]);
  assert.deepEqual(farben, ['32B4FF', '535DF9', '8448FF'].map(hex));
  const kraft = Number(schein.match(/kraft: Double = ([\d.]+)/)[1]);
  // Ungünstigster Fall: hellste Stelle des Grunds, alle drei Farben übereinander
  const grund = farben.reduce((g, f) => mischen(g, f, kraft), [0.14, 0.20, 0.35]);
  for (const deckung of [0.86, 0.7]) assert.ok(kontrast(mischen(grund, [1, 1, 1], deckung), grund) >= 4.5, String(deckung));
});

test('Zustandstext blendet bei fester Höhe über, VoiceOver liest ihn weiter vollständig', () => {
  const text = teil('Zustandstext');
  assert.match(text, /\.lineLimit\(schriftgrad\.isAccessibilitySize \? 4 : 2, reservesSpace: true\)/);
  assert.match(text, /\.id\(text\)\s*\.transition\(\.opacity\)/);
  assert.match(text, /\.accessibilityElement\(children: \.ignore\)\s*\.accessibilityLabel\(text\)/);
  assert.equal(sprache.match(/Zustandstext\(text: zustandText, ruhig: ruhe\)/g).length, 2);
});

test('Gesprächskarte gleitet herein und zeigt nur den gemessenen Pegel', () => {
  const karte = sprache.split('private var gespraechskarte:')[1].split('private var vollbild:')[0];
  assert.match(karte, /\.auftritt\(ruhig: stil\.wenigBewegung, anker: \.bottom\)/);
  assert.match(karte, /SprachZeichen\(zustand: live\.zustand, mikro: live\.mikroLiefert, pegel: live\.pegel, ruhig: ruhe\)/);
  const zeichen = teil('SprachZeichen');
  assert.match(zeichen, /if zustand == \.hoert && mikro \{/);
  assert.match(zeichen, /Arbeitspunkte\(farbe: \.primary, wenigBewegung: ruhig \|\| zustand == \.stumm\)/);
  assert.match(zeichen, /\.frame\(width: 26, height: 26\)\s*\.accessibilityHidden\(true\)/);
  assert.doesNotMatch(zeichen, /random|sin\(|TimelineView/);
});
