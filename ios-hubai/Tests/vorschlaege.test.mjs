import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const code = swift.slice(swift.indexOf('private var vorschlaege:'), swift.indexOf('if let fehler = entwurfFehler'));
const neu = code.split('} else if !vorschlaege.isEmpty')[0];

// Synthetische Idealbreiten inklusive Padding, keine Messung von SwiftUI.
// Ohne Breitenwahl entspricht die erste sichtbare Fläche der alten ScrollView.
function pruefeLage(breite, hoehe, ideal, zeile) {
  const rand = Number(neu.match(/\.padding\(\.horizontal, (\d+)\)\s*\.sheet/)?.[1] ?? 14);
  const abstand = Number(neu.match(/HStack\(spacing: (\d+)\)/)?.[1]);
  const feldOben = hoehe - 62;
  const rahmen = [...neu.matchAll(/\.frame\(minWidth: (\d+), minHeight: (\d+)\)/g)];
  const innen = Number(neu.match(/\.padding\(\.vertical, (\d+)\)/)?.[1]);
  const platz = breite - 2 * rand;
  const summe = ideal.reduce((a, b) => a + b) + abstand * (ideal.length - 1);
  const blatt = neu.includes('ViewThatFits(in: .horizontal)') && summe > platz;
  const knoepfe = blatt ? [Math.min(platz, 190)] : ideal;
  const taste = rahmen[blatt ? 1 : 0];
  const h = Math.max(Number(taste?.[2] ?? 0), zeile + 2 * innen);
  let x = rand;
  for (const w of knoepfe) {
    const y = feldOben - abstand - h;
    assert.ok(x >= rand && x + w <= breite - rand, 'Taste waagrecht vollständig sichtbar');
    assert.ok(y >= 44 && y + h < feldOben && feldOben + 56 <= hoehe, 'Platz für Nachricht und Eingabe');
    assert.ok(w >= 44);
    x += w + abstand;
  }
  assert.ok(h >= 44);
  assert.equal(blatt, summe > platz);
  if (!blatt) return;
  // Umbruch im Blatt, auch bei einer Zeile, die höher als der sichtbare Bereich wird.
  const fenster = hoehe - 60;
  let oben = 0;
  const liste = neu.split('.sheet(item:')[1];
  const aussen = Number(liste.match(/\.padding\((\d+)\)/)?.[1]);
  const textRand = Number(liste.match(/\.padding\(\.horizontal, (\d+)\)/)?.[1]);
  const textBreite = breite - 2 * (aussen + textRand);
  assert.ok(textBreite > 0 && aussen >= 0 && textRand >= 0);
  const zeilen = ideal.map(w => Math.ceil((w - 26) / textBreite));
  const ende = zeilen.reduce((a, n) => a + Math.max(44, n * zeile + 16) + abstand, 0);
  for (const n of zeilen) {
    for (let i = 0; i < n; i++) {
      const y = oben + 8 + i * zeile;
      const scroll = neu.includes('ScrollView(.vertical)') ? Math.min(y, Math.max(0, ende - fenster)) : 0;
      assert.ok(y >= scroll && y + zeile <= scroll + fenster, 'jede Textzeile senkrecht erreichbar');
    }
    oben += Math.max(44, n * zeile + 16) + abstand;
  }
}

for (const breite of [320, 390]) {
  test('Kurze und doppelte Texte bei ' + breite, () => {
    pruefeLage(breite, 260, [55, 55, 70], 20);
  });
  test('Lange Auswahl mit Tastatur bei ' + breite, () => {
    pruefeLage(breite, 260, [180, 191, 208, 180], 20);
  });
  test('Sehr große Schrift bei ' + breite, () => pruefeLage(breite, 260, [320, 2400, 320, 460], 54));
}

test('Die neue Eingabe prüft die ganze ungekürzte Zeile vor der kompakten Auswahl', () => {
  assert.match(code, /if umgebung\.neu \{\s*if let angebot \{\s*vorschlagsZeile\(angebot\)\s*\}\s*\} else if !vorschlaege.isEmpty[^{}]+\{\s*ScrollView\(\.horizontal/);
  assert.doesNotMatch(neu, /ScrollView\(\.horizontal|\.offset\(|\.hidden\(|\.opacity\(|\.clipped\(|\.lineLimit\(\d/);
  assert.match(neu, /ViewThatFits\(in: \.horizontal\)[\s\S]*isNewline[\s\S]*HStack\(spacing: 8\)[\s\S]*\.fixedSize\(\)\s*\}\s*Button/);
  assert.equal(neu.match(/\.frame\(minWidth: 44, minHeight: 44\)/g)?.length, 2);
  assert.match(neu, /\.padding\(\.horizontal, 14\)/);
  assert.match(neu, /return VStack\(alignment: \.leading, spacing: 8\) \{\s*if umgebung.neu/);
  assert.match(swift, /\.safeAreaInset\(edge: \.bottom, spacing: 0\) \{ eingabeBereich \}/);
  assert.match(code, /ScrollView\(\.horizontal[\s\S]*\n            \}\s*VStack\(alignment: \.leading, spacing: 6\)/);
  assert.match(neu, /fokus = false\s*vorschlagsBlatt = angebot/);
  assert.match(neu, /\.accessibilityLabel\("Vorschläge/);
  assert.match(neu, /\.sheet\(item: \$vorschlagsBlatt\)[\s\S]*ScrollView\(\.vertical\)[\s\S]*VStack\(spacing: 8\)/);
  assert.match(neu, /\.lineLimit\(nil\)\.fixedSize\(horizontal: false, vertical: true\)[\s\S]*maxWidth: \.infinity, minHeight: 44/);
});

test('Beide Wege zeigen und senden denselben Text je Position, auch bei Duplikaten', () => {
  for (const quelle of ['angebot', 'auswahl']) {
    const teil = neu.split('ForEach(' + quelle + '.texte.indices, id: \\.self) { i in')[1]?.split('.accessibilityHint')[0];
    assert.ok(teil?.includes('let text = ' + quelle + '.texte[i]'));
    assert.ok(teil.includes('waehlen(text, aus: ' + quelle + ')'));
    assert.ok(teil.includes('Text(verbatim: text)'));
  }
  assert.equal(neu.match(/waehlen\(text,/g)?.length, 2);
  assert.equal(neu.match(/\.accessibilityHint\("Sendet diesen Vorschlag"\)/g)?.length, 2);
  assert.match(neu, /Button\("Abbrechen"\) \{ vorschlagsBlatt = nil \}/);
  assert.doesNotMatch(neu, /freigabe|bestaetigen|HubaiAPI/i);
});

test('Chat, Inhalt und Sperren werden vor und nach dem Task-Wechsel geprüft', () => {
  assert.match(neu, /!m.laeuft, let l = m.nachrichten.last, l.wer == "claude"/);
  assert.match(neu, /guard umgebung.neu, !wechselGesperrt, !wechselt, !m.laedtHoch, !sprachmodus, m.entwurf.isEmpty/);
  assert.match(swift, /umgebung.neu && \(versand \|\| m.sendet \|\| entwurfAktiv\)/);
  assert.match(swift, /!eingabe.isEmpty \|\| !anhaenge.isEmpty \|\| !fotos.isEmpty \|\| hochladend > 0 \|\| mic.hoert \|\| mic.prueft/);
  assert.match(neu, /Angebot\(chat: m.id, id: letzte.id, antwort: letzte.text, texte: texte\)/);
  assert.match(swift, /\.onChange\(of: angebot\) \{ _ in vorschlagsBlatt = nil \}/);
  assert.match(neu, /guard vorschlagsBlatt == auswahl else \{ return \}/);
  assert.match(neu, /guard !vorschlagSendet, aktuellesAngebot == angebot else \{ return \}\s*vorschlagSendet = true\s*vorschlagsBlatt = nil\s*Task \{ @MainActor in\s*defer \{ vorschlagSendet = false \}\s*guard aktuellesAngebot == angebot else \{ return \}\s*_ = await m.senden\(text\)/);
  assert.equal(neu.match(/m\.senden\(/g)?.length, 1);
});
