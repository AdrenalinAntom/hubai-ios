// Quellprüfung der Kartenbewegungen im neuen Aussehen. Kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const bereich = (von, bis) => {
  const a = swift.indexOf(von), b = swift.indexOf(bis, a);
  assert.ok(a >= 0 && b > a, von);
  return swift.slice(a, b);
};
const zaehle = (t, re) => t.match(re)?.length ?? 0;

test('Tippbare Karten geben nur im neuen Aussehen nach, die alte Ansicht behält ihren Knopf', () => {
  assert.match(swift, /fileprivate func weicherDruck\(_ stil: ChatStil\) -> some View \{\s*if stil\.neu \{\s*buttonStyle\(DruckStil\(ruhig: stil\.wenigBewegung, skala: [\d.]+\)\)\s*\} else \{\s*buttonStyle\(\.plain\)/);
  for (const [von, bis, anzahl] of [
    ['struct DateiKarte: View', '// MARK: Link-Vorschau', 1],
    ['struct LinkKarte: View', '// MARK: Weitere Karten', 1],
    ['struct KartenAnsicht: View', 'struct BalkenAnsicht', 1],
    ['struct QuellenChips: View', '/// Knöpfe und Chips', 2],
  ]) {
    const karte = bereich(von, bis);
    assert.equal(zaehle(karte, /\.weicherDruck\(stil\)/g), anzahl, von);
    assert.doesNotMatch(karte, /\.buttonStyle\(/, von);
  }
  // Menüs bleiben außen am Knopf.
  for (const von of ['struct DateiKarte: View', 'struct LinkKarte: View']) {
    assert.match(bereich(von, '// MARK:'), /\.weicherDruck\(stil\)\s*\.contextMenu \{/);
  }
});

test('Bilder: unsichtbare Taste unter dem Kontextmenü, VoiceOver behält das Bild', () => {
  const druck = bereich('private struct BildDruck', '// MARK: - Antwort zeichnen');
  assert.match(druck, /\.scaleEffect\(gedrueckt && !still \? [\d.]+ : 1\)[^]*\.overlay \{\s*Button\(action: tippen\) \{ Color\.clear\.contentShape\(Rectangle\(\)\) \}[^]*\.accessibilityHidden\(true\)/);
  assert.doesNotMatch(druck, /Gesture|Timer|DispatchQueue/);
  const kachel = bereich('private var kompakt: some View', '    var body: some View');
  const folge = ['.accessibilityLabel(', '.accessibilityAction {', '.modifier(BildDruck(', '.contextMenu {'].map(t => kachel.indexOf(t));
  assert.ok(folge.every((x, i) => x > (i ? folge[i - 1] : 0)), folge.join());
});

test('Balken wachsen einmal, ohne Platz im Verlauf zu ändern und ohne Überschwingen', () => {
  const balken = bereich('struct BalkenAnsicht', 'struct QuellenChips');
  assert.match(balken, /let voll = gewachsen \|\| !stil\.neu \|\| stil\.wenigBewegung \|\| systemRuhe \|\| Self\.gezeigt\.contains\(wert\)/);
  assert.match(balken, /GeometryReader \{ g in\s*Capsule\(\)[^\n]*\.frame\(width: voll \? max\(6, [^\n]* : 6, height: 10\)[^\n]*\s*\.animation\(Self\.wachsen\(i\), value: voll\)\s*\}\s*\.frame\(height: 14\)/);
  assert.match(balken, /dampingFraction: 1\)\.delay\(Double\(min\(nr, 7\)\) \* 0\.03\)/);
  assert.match(balken, /\.onAppear \{ gewachsen = true; Self\.gezeigt\.insert\(wert\) \}/);
});

test('Frische Bilder blenden ein, Bilder aus dem Zwischenspeicher stehen sofort da', () => {
  const blende = bereich('private struct Einblenden', '/// Bilder geben wie DruckStil');
  assert.match(blende, /\.opacity\(aktiv && !ruhig && !systemRuhe && !da \? 0 : 1\)/);
  assert.doesNotMatch(blende, /\.frame|\.offset|\.padding|\.scaleEffect/);
  const link = bereich('struct LinkKarte: View', '// MARK: Weitere Karten');
  assert.match(link, /Einblenden\(aktiv: stil\.neu && geladen != nil, ruhig: stil\.wenigBewegung\)/);
  assert.equal(zaehle(link, /\.modifier\(einblenden\)/g), 2);
  const zoom = bereich('struct ZoomBild:', '// MARK: - Vorlesen');
  assert.match(zoom, /if let b = BildLader\.shared\.sofort\(url\) \{ iv\.image = b \} else \{ c\.laden\(url, in: s, weich: weich\) \}[^]*guard weich else \{ return \}\s*iv\.alpha = 0\s*UIView\.animate\([^\n]*\.allowUserInteraction\]\) \{ iv\.alpha = 1 \}/);
  assert.match(bereich('private struct ChatBildInhalt', '// MARK: - Bewegung'), /let sichtbar = bild \?\? BildLader\.shared\.sofort\(u\)/);
});

test('Vollbild und Vorleseleiste blenden ihre Bedienung, ohne Zoom, Wischen oder Ton zu verzögern', () => {
  const bild = bereich('struct BildVollbild', '/// Bild zum Zoomen');
  assert.match(bild, /bedienung\.modifier\(Einblenden\(aktiv: neu, ruhig: still\)\)/);
  assert.match(bild, /\.opacity\(abs\(versatz\) > 20 \? 0 : 1\)[^]*\.animation\(blende, value: neu \? abs\(versatz\) > 20 : versatz == 0\)/);
  assert.match(bild, /if !neu \{ return Animation\.easeOut\(duration: 0\.15\) \}\s*return still \? nil : Bewegung\.blende/);
  const leiste = bereich('struct VorleseLeiste', '// MARK: - Text auswählen');
  assert.match(leiste, /guard stil\.neu, !stil\.wenigBewegung, !systemRuhe, let id = v\.aktiv, !geht else \{ return v\.stopp\(\) \}\s*if !v\.pausiert \{ v\.lesen\("", id: id\) \}/);
  // Eine inzwischen gestartete andere Nachricht liest weiter.
  assert.match(leiste, /if v\.aktiv == id \{ v\.stopp\(\) \}/);
  assert.match(leiste, /Einblenden\(aktiv: stil\.neu && v\.fortschritt == 0 && !v\.pausiert/);
});
