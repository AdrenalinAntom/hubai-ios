import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const frage = swift.split('@ViewBuilder private var frage: some View {')[1].split('private var zahlung:')[0];
const neu = teil => teil.split('if umgebung.antwortUmbruch {')[1]?.split('} else {')[0] ?? '';
const liste = frage.split('} else if wahl.count > 4')[1].split('FlussLayout')[0];
const option = neu(liste);
const eigen = neu(frage.split('if let e = eigenOpt, !fertig {')[1]);
const [feld, ok] = eigen.split('Button {');
const mass = (text, re) => Number(text?.match(re)?.[1]);

test('Eigene Antworten bleiben beim Sammeln sichtbar, die Vorschau bleibt schreibgeschützt', () => {
  const antwort = frage.split('if eigenOpt != nil,')[1].split('if let e = eigenOpt')[0];
  assert.match(antwort, /anzahl > 1, !vorschau, antwort == nil,[^]*sammler\.antworten\[nr\]\?\.1/);
  assert.match(antwort, /!wahl\.contains[^]*jaNein \? option :[^]*Text\(verbatim: auswahl\)/);
  assert.doesNotMatch(antwort, /waehlen\(|\.senden\(|\.prefix\(/);
  assert.match(swift, /anzahl > 1 && \(!fertig \|\| \(art != "zahlung" && antwort == nil\)\)/);
});

test('Beide Layouts behalten Erklärungen mit weiteren Gedankenstrichen bei', () => {
  assert.equal(liste.match(/tt\.dropFirst\(\)\.joined\(separator: " – "\)/g)?.length, 2);
  assert.equal(liste.match(/Button \{ waehlen\(tt\[0\]\) \}/g)?.length, 2);
});

test('Beschriebene und gemischte Optionen im neuen Stil', () => {
  assert.match(liste, /let tt = o.components\(separatedBy: " – "\)\s+let an = gewaehlt == tt\[0\].lowercased\(\)/);
  assert.match(option, /Button \{ waehlen\(tt\[0\]\) \} label: \{[^]*Text\(tt\[0\]\)[^]*if tt.count > 1[^]*Text\(tt\[1\]\)/);
  assert.match(option, /\.lineLimit\(nil\)\s*\.fixedSize\(horizontal: false, vertical: true\)\s*\.multilineTextAlignment\(\.leading\)/);
  assert.match(option, /an \? "checkmark.circle.fill" : "chevron.right"[^]*\.accessibilityHidden\(true\)/);
  assert.match(option, /\.frame\(maxWidth: \.infinity, minHeight: 44, alignment: \.leading\)[^]*\.contentShape\(Rectangle\(\)\)\s*\}\s*\.buttonStyle\(\.plain\)\s*\.disabled\(fertig\)\s*\.accessibilityAddTraits\(an \? \.isSelected : \[\]\)/);
  assert.doesNotMatch(option + eigen, /ScrollView|minimumScaleFactor|lineLimit\(\d|\.clipped|\.offset|\.frame\((width|height):/);
});

test('Eigene Antwort und OK in getrennten Zeilen, Senden unverändert', () => {
  assert.match(feld, /VStack\(alignment: \.trailing, spacing: 8\) \{\s*TextField\([^]*text: \$eigen\)[^]*\.frame\(maxWidth: \.infinity, minHeight: 44\)/);
  assert.match(feld, /\.submitLabel\(\.send\)\s*\.onSubmit \{ if !eigen.isEmpty \{ waehlen\(eigen\) \} \}/);
  assert.match(ok, /if !eigen.isEmpty \{ waehlen\(eigen\) \} \} label: \{\s*Text\("OK"\)[^]*\.frame\(minWidth: 44, minHeight: 44\)[^]*\.contentShape\(Rectangle\(\)\)\s*\}/);
});

// Synthetisches Platzmodell wie in rueckfragen.test.mjs, keine SwiftUI-Messung.
for (const breite of [320, 375, 390, 430]) for (const zeichen of [7, 24]) {
  test('Mehrere Karten bei ' + breite + ' pt, Zeichenbreite ' + zeichen, () => {
    const platz = breite - 112;
    const rand = mass(option, /padding\(\.horizontal, (\d+)/);
    const innen = mass(option, /padding\(\.vertical, (\d+)/);
    const frei = platz - 2 * rand - mass(option, /HStack\(spacing: (\d+)/) - 2 * zeichen;
    const proZeile = Math.floor(frei / zeichen);
    assert.ok(proZeile > 0);
    const lang = 'W'.repeat(90);
    let unten = 0;
    for (const beantwortet of [false, true]) {
      for (const wert of ['A', lang + ' – ' + 'Lange Erklärung '.repeat(12), 'B – ' + lang]) {
        const texte = wert.split(' – ');
        const zeilen = texte.map(t => t.match(new RegExp('.{1,' + proZeile + '}', 'gu')));
        assert.deepEqual(zeilen.map(z => z.join('')), texte);
        assert.ok(zeilen.flat().every(z => z.length * zeichen <= frei));
        if (wert.includes(lang)) assert.ok(zeilen.flat().length > 2);
        const inhalt = zeilen.flat().length * 2 * zeichen + (texte.length - 1) * mass(option, /leading, spacing: (\d+)/);
        const hoehe = Math.max(mass(option, /minHeight: (\d+)/), inhalt + 2 * innen);
        const oben = unten + mass(liste, /VStack\(spacing: (\d+)/);
        assert.ok(oben > unten && hoehe >= 44 && hoehe >= inhalt && platz >= 44);
        unten = oben + hoehe;
      }
      if (!beantwortet) {
        assert.ok(platz - 2 * mass(feld, /horizontal, (\d+)/) >= 7 * zeichen);
        const feldEnde = unten + mass(feld, /minHeight: (\d+)/);
        const okOben = feldEnde + mass(feld, /spacing: (\d+)/);
        const okBreite = Math.max(mass(ok, /minWidth: (\d+)/), 2 * zeichen + 2 * mass(ok, /horizontal, (\d+)/));
        assert.ok(okBreite >= 44 && okBreite <= platz && okOben > feldEnde);
        unten = okOben + mass(ok, /minHeight: (\d+)/);
        assert.ok(unten - okOben >= 44);
      }
    }
  });
}
