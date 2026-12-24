import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const quelle = swift('ChatInhalt');
const karte = quelle.slice(quelle.indexOf('struct FrageKarte:'), quelle.indexOf('private var zahlung:'));
const teil = (von, bis) => karte.slice(karte.indexOf(von), karte.indexOf(bis, karte.indexOf(von)));
const frage = karte.slice(karte.indexOf('@ViewBuilder private var frage:'));
const neu = teil('@ViewBuilder private var neueFrage:', '/// Gleich breit nebeneinander');
const paar = teil('private func jaNeinTasten(', 'private func halbeTaste(');
const haelfte = teil('private func halbeTaste(', 'private func antwortZeile(');
const zeile = teil('private func antwortZeile(', '/// Nach der Wahl treten');
const taste = teil('private func antwortTaste<', '/// Der Platz ist auch ohne Wahl');
const haken = teil('private func haken(', 'private func eigenesFeld(');
const linie = Number(karte.match(/var trennlinie: some View \{\s*Rectangle\(\)\.fill\(stil\.rand\)\.frame\(height: ([\d.]+)\)/)?.[1]);

test('Nur neue einfache Fragen und Ja/Nein, auch im Verlauf und live', () => {
  const app = swift('Nativ');
  assert.match(app, /live: true\)\.antwortBlase\(stil, kugel: \.denkt\)/);
  assert.match(app, /antwortKern\(text, n, i\)\.antwortBlase\(stil, kugel: letzte && !m\.laeuft \? \.ruhe : nil\)/);
  assert.match(app, /func antwortBlase[^]*?\.environment\(\\\.antwortUmbruch, true\)/);
  assert.match(karte, /@Environment\(\\\.self\) private var umgebung/);
  assert.match(karte, /if art == "zahlung" \{ zahlung \} else if stil\.neu \{ neueFrage \} else \{ frage \}/);
  assert.match(karte, /var jaNein: Bool \{\s*let wahl = self\.wahl\s*return wahl.count == 2 && wahl\[0\].lowercased\(\).hasPrefix\("ja"\) && wahl\[1\].lowercased\(\).hasPrefix\("nein"\)/);
  assert.match(neu, /VStack\(spacing: 0\) \{\s*if jaNein \{\s*trennlinie\s*jaNeinTasten\(ja: wahl\[0\], nein: wahl\[1\]\)\s*\} else \{\s*ForEach\(wahl, id: \\\.self\)/);
  assert.match(neu, /if let e = eigenOpt, !fertig \|\| sammler\.antworten\[nr\] != nil \{\s*eigenesFeld\(/);
  assert.match(frage, /if jaNein \{\s*HStack.*knopf\(wahl\[1\].*knopf\(wahl\[0\][^]*FlussLayout[^]*if let e = eigenOpt, !fertig/);
});

test('Ja und Nein nebeneinander in gleicher Breite, sonst ungekürzt untereinander, Nein bleibt vorn', () => {
  assert.match(paar, /ViewThatFits\(in: \.horizontal\) \{\s*HStack\(spacing: 0\) \{\s*halbeTaste\(nein, neben: ja\)\s*halbeTaste\(ja, neben: nein\)\s*\}/);
  assert.match(paar, /VStack\(spacing: 0\) \{\s*antwortZeile\(nein\)\s*trennlinie\s*antwortZeile\(ja\)/);
  // Beide Hälften messen beide Texte, erst dann entscheidet ViewThatFits.
  assert.match(haelfte, /ZStack \{[^]*halberInhalt\(neben, an: false\)\.hidden\(\)\s*halberInhalt\(t, an: an\)/);
  assert.match(haelfte, /haken\(an\)\s*Text\(t\)[^]*\.lineLimit\(nil\)\s*\.fixedSize\(horizontal: false, vertical: true\)\s*haken\(false\)/);
});

test('Nach der Wahl ändern sich nur Deckkraft und Größe, die Höhe bleibt', () => {
  // Der Haken belegt seinen Platz immer, sonst bräche eine lange Antwort nach der Wahl um.
  assert.doesNotMatch(neu + paar + haelfte + zeile + taste + haken, /if an \{|\ban \? "/);
  assert.match(haken, /Image\(systemName: "checkmark"\)[^]*\.scaleEffect\(an \? 1 : [\d.]+\)\s*\.opacity\(an \? 1 : 0\)\s*\.animation\(still \? nil : \.spring\([^\n]*value: an\)\s*\.accessibilityHidden\(true\)/);
  assert.match(taste, /\.opacity\(fertig && !an \? [\d.]+ : 1\)\s*\.animation\(still \? nil : Bewegung\.blende, value: fertig\)/);
  assert.match(karte, /var still: Bool \{ stil\.wenigBewegung \|\| umgebung\.accessibilityReduceMotion \}/);
});

test('Im neuen Aussehen kein Kasten im Kasten, die Zahlung behält Kasten und getrennte Knöpfe', () => {
  assert.match(karte, /let kasten = !stil\.neu \|\| art == "zahlung"/);
  assert.match(karte, /\.padding\(kasten \? 14 : 0\)[^]*fill\(kasten \? stil\.fl : Color\.clear\)[^]*stroke\(kasten \? stil\.rand : Color\.clear/);
  const zahlung = quelle.split('private var zahlung: some View {')[1].split('// MARK: - Bilder im Vollbild')[0];
  assert.match(zahlung, /HStack\(spacing: 8\) \{ knopf\("Nein", haupt: false\); knopf\("Ja, schicken", haupt: true\) \}/);
  assert.doesNotMatch(zahlung, /antwortTaste|jaNeinTasten|trennlinie/);
});

test('Voller Wert, Auswahl, Vorlesen und ganze Zeile als Taste', () => {
  assert.match(taste, /let an = gewaehlt == t.lowercased\(\)[^]*return Button \{ waehlen\(t\) \} label:/);
  assert.match(zeile, /Text\(t\)[^]*\.lineLimit\(nil\)\s*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.match(zeile, /HStack\(spacing: 8\) \{\s*VStack\([^\n]*\{\s*Text\(t\)[^]*\.frame\(maxWidth: \.infinity, alignment: \.leading\)\s*haken\(an\)/);
  assert.match(taste, /\.frame\(maxWidth: \.infinity, minHeight: 44\)[^]*\.contentShape\(Rectangle\(\)\)/);
  assert.match(taste, /\.disabled\(fertig\)[^]*\.accessibilityLabel\(Text\(dazu\.isEmpty \? t : [^\n]*\)\)\s*\.accessibilityAddTraits\(an \? \.isSelected : \[\]\)/);
  assert.doesNotMatch(taste + zeile + haelfte + neu, /minimumScaleFactor|lineLimit\(\d|ScrollView|FlussLayout|\.clipped|\.offset|\.frame\((width|height):/);
});

// Synthetisches Breitenmodell mit Abständen aus Swift, keine SwiftUI-Messung.
// Karten erlauben keine eingebetteten Zeilenwechsel. Lange Texte erzwingen Umbruch.
for (const breite of [320, 390, 430]) for (const zeichen of [7, 24]) {
  test('Mehrere Fragen bei ' + breite + ' pt und Zeichenbreite ' + zeichen, () => {
    // Listenrand 32, Blase 24 + 28, Kugel 30. Die Karte selbst hat keinen Rand mehr.
    const platz = breite - 114;
    const wort = 'W'.repeat(60);
    const ja = 'Ja, ' + 'bitte alle Varianten zeigen '.repeat(5).trim();
    const nein = 'Nein, ' + wort;
    const karten = [[wort, 'Kurz', 'Noch eine Variante', 'eigen:Anderes'], [ja, nein], ['Ja', 'Nein'], ['A', 'B', 'C', 'D', wort]];
    assert.equal(wort.length * 7 + 28 - platz, {320:242, 390:172, 430:132}[breite]);
    assert.ok([ja, nein].every(t => t.length * zeichen > 2 * ((platz - 8) / 2 - 20)));
    const mass = (t, re) => Number(t.match(re)?.[1]);
    assert.doesNotMatch(zeile + taste, /padding\(\.horizontal/);
    const innen = mass(taste, /padding\(\.vertical, (\d+)/);
    const abstand = mass(zeile, /HStack\(spacing: (\d+)/);
    const minimum = mass(taste, /minHeight: (\d+)/);
    const luecke = mass(neu, /VStack\(spacing: (\d+)/) + linie;
    assert.ok(luecke > 0);
    // Breite einer Hälfte: der längere Text, links und rechts der Platz für den Haken
    const haelfteBreite = texte => Math.max(...texte.map(t => t.length)) * zeichen
      + 2 * (2 * zeichen + mass(haelfte, /HStack\(spacing: (\d+)/)) + 2 * mass(haelfte, /padding\(\.horizontal, (\d+)/);
    assert.equal(2 * haelfteBreite(['Ja', 'Nein']) <= platz, zeichen === 7);
    assert.ok(2 * haelfteBreite([ja, nein]) > platz);
    let unten = 0;
    for (const optionen of karten) {
      const wahl = optionen.filter(t => !t.startsWith('eigen:'));
      const paar = wahl.length === 2 && /^ja/i.test(wahl[0]) && /^nein/i.test(wahl[1]);
      if (paar && 2 * haelfteBreite(wahl) <= platz) {
        assert.ok(platz / 2 >= 44 && minimum >= 44);
        unten += luecke + Math.max(minimum, 2 * zeichen + 2 * innen);
        continue;
      }
      const reihen = paar ? [wahl[1], wahl[0]] : wahl;
      for (const t of reihen) {
        const haken = 2 * zeichen + abstand;
        const frei = platz - haken;
        const anzahl = Math.floor(frei / zeichen);
        assert.ok(anzahl > 0);
        const zeilen = t.match(new RegExp('.{1,' + anzahl + '}', 'gu'));
        assert.equal(zeilen.join(''), t);
        assert.ok(zeilen.every(z => z.length * zeichen + haken <= platz));
        if ([wort, ja, nein].includes(t)) assert.ok(zeilen.length >= 2);
        const oben = unten + luecke;
        const inhalt = zeilen.length * zeichen * 2;
        const hoehe = Math.max(minimum, inhalt + 2 * innen);
        assert.ok(oben > unten && hoehe >= 44 && hoehe >= inhalt);
        unten = oben + hoehe;
      }
    }
  });
}
