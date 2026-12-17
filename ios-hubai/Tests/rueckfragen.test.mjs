import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const quelle = swift('ChatInhalt');
const karte = quelle.slice(quelle.indexOf('struct FrageKarte:'), quelle.indexOf('private var zahlung:'));
const taste = karte.slice(karte.indexOf('private func antwortZeile('), karte.indexOf('@ViewBuilder private var frage:'));
const frage = karte.slice(karte.indexOf('@ViewBuilder private var frage:'));
const neu = frage.slice(frage.indexOf('if umgebung.antwortUmbruch &&'), frage.indexOf('} else if jaNein'));

test('Nur neue einfache Fragen und Ja/Nein, auch im Verlauf und live', () => {
  const app = swift('Nativ');
  assert.match(app, /live: true\)\.antwortBlase\(stil\)/);
  assert.match(app, /antwortKern\(text, n, i\)\.antwortBlase\(stil\)/);
  assert.match(app, /func antwortBlase[^]*?\.environment\(\\\.antwortUmbruch, true\)/);
  assert.match(karte, /@Environment\(\\\.self\) private var umgebung/);
  assert.match(karte, /if art == "zahlung" \{ zahlung \} else \{ frage \}/);
  assert.match(frage, /let jaNein = wahl.count == 2 && wahl\[0\].lowercased\(\).hasPrefix\("ja"\) && wahl\[1\].lowercased\(\).hasPrefix\("nein"\)/);
  assert.match(neu, /if umgebung\.antwortUmbruch && \(jaNein \|\| !wahl.contains\(where: \{ \$0.contains\(" – "\) \}\)\)/);
  assert.match(neu, /VStack\(spacing: 8\) \{\s*if jaNein \{\s*antwortZeile\(wahl\[1\]\)\s*antwortZeile\(wahl\[0\]\)\s*\} else \{\s*ForEach\(wahl, id: \\\.self\) \{ o in antwortZeile\(o\) \}/);
  assert.match(frage, /else if jaNein \{\s*HStack.*knopf\(wahl\[1\].*knopf\(wahl\[0\][^]*FlussLayout[^]*if let e = eigenOpt, !fertig/);
});

test('Voller Wert, Auswahl, Vorlesen und ganze Zeile als Taste', () => {
  assert.match(taste, /let an = gewaehlt == t.lowercased\(\)\s*return Button \{ waehlen\(t\) \} label:/);
  assert.match(taste, /Text\(t\)[^]*\.lineLimit\(nil\)\s*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.match(taste, /HStack\(spacing: 8\) \{\s*Text\(t\)/);
  assert.match(taste, /if an \{ Image\(systemName: "checkmark"\)/);
  assert.match(taste, /\.frame\(maxWidth: \.infinity, minHeight: 44, alignment: \.leading\)[^]*\.contentShape\(Rectangle\(\)\)/);
  assert.match(taste, /\.disabled\(fertig\)\s*\.accessibilityLabel\(Text\(t\)\)\s*\.accessibilityAddTraits\(an \? \.isSelected : \[\]\)/);
  assert.doesNotMatch(taste + neu, /minimumScaleFactor|lineLimit\(\d|ScrollView|FlussLayout|\.clipped|\.offset|\.frame\((width|height):/);
});

// Synthetisches Breitenmodell mit Abständen aus Swift, keine SwiftUI-Messung.
// Karten erlauben keine eingebetteten Zeilenwechsel. Lange Texte erzwingen Umbruch.
for (const breite of [320, 390, 430]) for (const zeichen of [7, 24]) {
  test('Mehrere Fragen bei ' + breite + ' pt und Zeichenbreite ' + zeichen, () => {
    const platz = breite - 112;
    const wort = 'W'.repeat(60);
    const ja = 'Ja, ' + 'bitte alle Varianten zeigen '.repeat(5).trim();
    const nein = 'Nein, ' + wort;
    const karten = [[wort, 'Kurz', 'Noch eine Variante', 'eigen:Anderes'], [ja, nein], ['Ja', 'Nein'], ['A', 'B', 'C', 'D', wort]];
    assert.equal(wort.length * 7 + 28 - platz, {320:240, 390:170, 430:130}[breite]);
    assert.ok([ja, nein].every(t => t.length * zeichen > 2 * ((platz - 8) / 2 - 20)));
    const mass = re => Number(taste.match(re)?.[1]);
    const raender = taste.match(/padding\(\.horizontal, umgebung\.dynamicTypeSize\.isAccessibilitySize \? (\d+) : (\d+)\)/);
    const rand = Number(raender?.[zeichen === 24 ? 1 : 2]);
    const innen = mass(/padding\(\.vertical, (\d+)/);
    const abstand = mass(/HStack\(spacing: (\d+)/);
    const minimum = mass(/minHeight: (\d+)/);
    const luecke = Number(neu.match(/VStack\(spacing: (\d+)/)?.[1]);
    let unten = 0;
    for (const optionen of karten) {
      const wahl = optionen.filter(t => !t.startsWith('eigen:'));
      const paar = wahl.length === 2 && /^ja/i.test(wahl[0]) && /^nein/i.test(wahl[1]);
      const reihen = paar ? [wahl[1], wahl[0]] : wahl;
      for (const t of reihen) {
        const haken = t === wort || t === nein ? 2 * zeichen + abstand : 0;
        const frei = platz - 2 * rand - haken;
        const anzahl = Math.floor(frei / zeichen);
        assert.ok(anzahl > 0);
        const zeilen = t.match(new RegExp('.{1,' + anzahl + '}', 'gu'));
        assert.equal(zeilen.join(''), t);
        assert.ok(zeilen.every(z => z.length * zeichen + haken + 2 * rand <= platz));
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
