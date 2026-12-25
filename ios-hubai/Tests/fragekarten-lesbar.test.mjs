import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const frage = swift.split('@ViewBuilder private var frage: some View {')[1].split('private var zahlung:')[0];
const teil = (von, bis) => swift.slice(swift.indexOf(von), swift.indexOf(bis, swift.indexOf(von)));
const liste = frage.split('} else if wahl.count > 4')[1].split('FlussLayout')[0];
const neu = teil('@ViewBuilder private var neueFrage:', '/// Gleich breit nebeneinander');
const zeile = teil('private func antwortZeile(', '/// Nach der Wahl treten');
const taste = teil('private func antwortTaste<', '/// Der Platz ist auch ohne Wahl');
const option = zeile + taste;
const eigen = teil('private func eigenesFeld(', '// MARK: Bisherige Ansicht');
const [feld, ok] = eigen.split('Button {');
const mass = (text, re) => Number(text?.match(re)?.[1]);

test('Eigene Antworten bleiben beim Sammeln sichtbar, die Vorschau bleibt schreibgeschützt', () => {
  const antwort = teil('private var eigeneAntwort:', '// MARK: Neues Aussehen');
  assert.match(antwort, /guard !vorschau, vonHier, eigenOpt != nil, let auswahl = sammler\.antworten\[nr\]\?\.1,[^]*else \{ return nil \}/);
  assert.match(antwort, /let ganz = jaNein[^]*wahl\.contains[^]*ganz \? option :[^]*return angeboten \? nil : auswahl[^]*Text\(verbatim: text\)/);
  assert.doesNotMatch(antwort, /waehlen\(|\.senden\(|\.prefix\(/);
  assert.match(frage, /if anzahl > 1, antwort == nil, let auswahl = eigeneAntwort \{ deineAntwort\(auswahl\) \}/);
  assert.match(eigen, /let eigene = eigeneAntwort[^]*if let eigene \{ deineAntwort\(eigene\) \}/);
  assert.match(swift, /anzahl > 1 && \(!fertig \|\| stil\.neu \|\| \(art != "zahlung" && antwort == nil\)\)/);
});

test('Beide Layouts behalten Erklärungen mit weiteren Gedankenstrichen bei', () => {
  assert.equal(liste.match(/tt\.dropFirst\(\)\.joined\(separator: " – "\)/g)?.length, 1);
  assert.match(swift, /static func zerlegt\([^]*?teile\.dropFirst\(\)\.joined\(separator: " – "\)/);
  assert.match(liste, /Button \{ waehlen\(tt\[0\]\) \}/);
  assert.match(neu, /antwortZeile\(z\.titel, dazu: z\.dazu, empfohlen: z\.empfohlen/);
  assert.match(taste, /Button \{ waehlen\(t\) \}/);
});

test('Beschriebene und gemischte Optionen im neuen Stil', () => {
  assert.match(liste, /let tt = o.components\(separatedBy: " – "\)\s+let an = gewaehlt == tt\[0\].lowercased\(\)/);
  assert.match(neu, /ForEach\(wahl, id: \\\.self\) \{ o in\s+let z = Self\.zerlegt\(o\)\s+trennlinie\s+antwortZeile\(z\.titel/);
  assert.match(zeile, /Text\(t\)[^]*if !dazu\.isEmpty \{\s*Text\(verbatim: dazu\)/);
  assert.match(zeile, /\.lineLimit\(nil\)\s*\.fixedSize\(horizontal: false, vertical: true\)\s*\.multilineTextAlignment\(\.leading\)/);
  assert.match(taste, /let an = gewaehlt == t\.lowercased\(\)/);
  assert.match(taste, /\.frame\(maxWidth: \.infinity, minHeight: 44\)\s*\.contentShape\(Rectangle\(\)\)\s*\}\s*\.buttonStyle\(DruckStil\([^\n]*blass: vorschau\)\)\s*\.disabled\(fertig\)/);
  assert.match(taste, /\.accessibilityLabel\(Text\(dazu\.isEmpty \? t : t \+ ", " \+ dazu\)\)\s*\.accessibilityAddTraits\(an \? \.isSelected : \[\]\)/);
  assert.doesNotMatch(option + eigen, /ScrollView|minimumScaleFactor|lineLimit\(\d|\.clipped|\.offset|\.frame\((width|height):/);
});

test('Eigene Antwort und OK in getrennten Zeilen, Senden unverändert', () => {
  assert.match(feld, /VStack\(alignment: \.trailing, spacing: 8\) \{\s*TextField\([^]*text: eigenFeld\)[^]*\.frame\(maxWidth: \.infinity, minHeight: 44\)/);
  assert.match(feld, /\.submitLabel\(\.send\)\s*\.onSubmit \{ if !eigen.isEmpty \{ waehlen\(eigen\) \} \}/);
  assert.match(eigen, /\.disabled\(fertig\)[^]*\.accessibilityHidden\(fertig\)/);
  assert.match(ok, /if !eigen.isEmpty \{ waehlen\(eigen\) \} \} label: \{\s*Text\("OK"\)[^]*\.frame\(minWidth: 44, minHeight: 44\)[^]*\.contentShape\(Rectangle\(\)\)\s*\}/);
});

// Synthetisches Platzmodell wie in rueckfragen.test.mjs, keine SwiftUI-Messung.
for (const breite of [320, 375, 390, 430]) for (const zeichen of [7, 24]) {
  test('Mehrere Karten bei ' + breite + ' pt, Zeichenbreite ' + zeichen, () => {
    // Listenrand 32, Blase 24 + 28, Kugel 30. Die Karte selbst hat im neuen Aussehen keinen Rand mehr.
    const platz = breite - 114;
    const rand = 0;
    assert.doesNotMatch(option, /padding\(\.horizontal/);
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
        const oben = unten + mass(neu, /VStack\(spacing: (\d+)/) + mass(swift, /var trennlinie: some View \{\s*Rectangle\(\)\.fill\(stil\.rand\)\.frame\(height: ([\d.]+)\)/);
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
