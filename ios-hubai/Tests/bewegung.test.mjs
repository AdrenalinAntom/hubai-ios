// Quellprüfungen für die gemeinsamen Bewegungen, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lies = name => readFileSync(new URL('../Hubai/' + name, import.meta.url), 'utf8');
const bewegung = lies('Bewegung.swift'), nativ = lies('Nativ.swift'), inhalt = lies('ChatInhalt.swift');
const teil = (text, von, bis) => {
  const a = text.indexOf(von), b = text.indexOf(bis, a + 1);
  assert.ok(a >= 0 && b > a, von);
  return text.slice(a, b);
};

test('Ein Auftritt endet immer sichtbar, auch bei wenig Bewegung', () => {
  const auftritt = teil(bewegung, 'struct Auftritt:', 'extension View');
  assert.match(auftritt, /var bewegt: Bool \{ aktiv && !ruhig && !systemRuhe \}/);
  assert.match(auftritt, /var versteckt: Bool \{ bewegt && !da \}/);
  assert.match(auftritt, /\.onAppear \{\s+guard !da else \{ return \}\s+if bewegt \{ withAnimation\([^\n]+\) \{ da = true \} \} else \{ da = true \}\s+gezeigt\(\)/);
  assert.match(auftritt, /accessibilityReduceMotion\) private var systemRuhe/);
  const blende = teil(inhalt, 'struct Einblenden:', 'struct BildDruck:');
  assert.match(blende, /\.opacity\(aktiv && !ruhig && !systemRuhe && !da \? 0 : 1\)\s+\.onAppear \{ withAnimation\(Bewegung\.blende\) \{ da = true \} \}/);
});

test('Bewegt werden nur Deckkraft, Größe und ein kleiner Versatz', () => {
  assert.ok(Number(bewegung.match(/static let versatz: CGFloat = ([\d.]+)/)[1]) <= 12);
  assert.match(bewegung, /min\(max\(nr, 0\), 7\)\) \* 0\.03/);
  assert.doesNotMatch(bewegung, /\.frame\(|\.padding\(|\.transition\(/);
});

test('Knöpfe geben nach, bei wenig Bewegung ohne Größenwechsel, gesperrte sind blasser', () => {
  const druck = teil(bewegung, 'struct DruckStil:', '/// Einmaliges Hereingleiten');
  assert.match(druck, /var still: Bool \{ ruhig \|\| systemRuhe \}/);
  assert.match(druck, /\.scaleEffect\(gedrueckt && !still \? skala : 1\)/);
  assert.match(druck, /\.opacity\(!bedienbar && blass \? 0\.45 : gedrueckt \? 0\.75 : 1\)/);
  assert.match(druck, /\.animation\(still \? nil : /);
});

test('Pfeil, Fragenleiste und Eingaberand beachten beide Einstellungen für wenig Bewegung', () => {
  assert.equal(nativ.match(/stil\.wenigBewegung \|\| systemRuhe \? nil : Bewegung\.blende/g).length, 4); // auch die Knöpfe unter einer angetippten Antwort
  assert.doesNotMatch(nativ, /withAnimation\(Bewegung\.blende\)/);
  assert.match(teil(nativ, 'struct WeicherWechsel<', '/// Die bestehende Scrollbewegung'), /let animation: Animation\?/);
});

test('Im Chat bewegt nur die neueste oder entstehende Antwort ihre Kugel', () => {
  const absender = teil(nativ, 'struct AntwortAbsender:', '/// Chatblase (Radius');
  assert.match(absender, /if let kugel \{ KugelBild\(zustand: kugel\) \} else \{ Image\("HubaiKugel"\)\.resizable\(\) \}\s+\}\s+\.frame\(width: 24, height: 24\)\s+\.accessibilityHidden\(true\)\.allowsHitTesting\(false\)/);
  assert.match(nativ, /AntwortAbsender\(neu: stil\.neu, kugel: stil\.wenigBewegung \? nil : kugel\)/);
  assert.match(nativ, /HubaiKugel\(groesse: umgebung\.neu \? 90 : 72, zustand: \.ruhe, ruhig: umgebung\.neu, wenigBewegung: stil\.wenigBewegung\)/);
});

test('Ein zweiter schneller Tipp nach dem Senden öffnet kein Live-Gespräch und stoppt nichts', () => {
  assert.match(nativ, /var geradeGesendet: Bool \{ umgebung\.neu && \(0\.\.<0\.6\)\.contains\(Date\(\)\.timeIntervalSince\(gesendetUm\)\) \}/);
  assert.match(nativ, /Button \{ if !geradeGesendet \{ Task \{ await m\.stoppen\(\) \} \} \} label:/);
  assert.match(nativ, /guard !geradeGesendet else \{ return \}\s+fokus = false; sprachmodus = true/);
});
