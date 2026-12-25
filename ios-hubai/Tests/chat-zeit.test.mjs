import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const zeitEnum = swift.slice(swift.indexOf('enum ChatZeit'), swift.indexOf('/// Nur die aktuelle Karte'));

// Spiegel der Swift-Logik (gueltig), nur für den synthetischen Nachweis; kein Gerät, kein Swift-Lauf.
const gueltig = z => (typeof z === 'number' && Number.isFinite(z) && z >= 1e11 && z <= 1e14) ? z : null;

test('Ungültige Zeitwerte werden nie angezeigt', () => {
  for (const z of [undefined, null, 0, -1, NaN, Infinity, '1765900000000', 1765900000, 1e15]) assert.equal(gueltig(z), null, String(z));
  assert.equal(gueltig(1765900000000), 1765900000000);
});

test('Swift-Vertrag: Zeit nur aus dem Server-Feld, ID/Reihenfolge unverändert', () => {
  assert.match(swift, /zeit: ChatZeit\.gueltig\(n\["zeit"\]\)/);
  assert.match(swift, /return ChatNachricht\(id: n\["id"\] as\? String \?\? "\\\(i\)-\\\(zeit\)"/, 'im Einzelchat ID wie vorher, im Projekt vom Server');
  assert.match(zeitEnum, /guard let z = roh as\? Double, z\.isFinite, z >= 1e11, z <= 1e14/);
  assert.doesNotMatch(zeitEnum, /Date\(\)|Timer|\.id\b|Date\.now/, 'nie aus aktueller Uhrzeit/ID');
  assert.match(zeitEnum, /private static let tagFormat: DateFormatter/);
  assert.match(zeitEnum, /autoupdatingCurrent/);
  // lokal gesendete (unbestätigte) Nachricht bekommt keine Zeit
  assert.match(swift, /ChatNachricht\(id: "lokal-" \+ (?:(?!zeit:)[^\n])*sende: \$0\.zustand[,)]/);
});

test('Swift-Vertrag: Die Zeit steht nur in den Menüs und in der Zeile unter der angetippten Antwort, nie zwischen den Blasen', () => {
  assert.doesNotMatch(swift, /zeitText|ChatZeit\.marken|zeigtZeit/, 'keine Tagesmarken, keine Uhrzeit unter jeder Blase');
  assert.equal(swift.match(/ChatZeit\.imMenue\(n\)/g).length, 2);
  const menue = swift.slice(swift.indexOf('private func nachrichtZeit('), swift.indexOf('/// Ehrlicher Sendestatus'));
  assert.match(menue, /if umgebung\.neu, let z = ChatZeit\.imMenue\(n\) \{ Text\(z\) \}/, 'alte Ansicht unverändert');
  const du = swift.slice(swift.indexOf('private func duBlase'), swift.indexOf('private func nachrichtZeit('));
  assert.match(du, /\.contextMenu \{[^]*\} header: \{ nachrichtZeit\(n\) \}/);
  const zeile = swift.slice(swift.indexOf('private func aktionsZeileNeu('));
  assert.match(zeile, /if let zeit = ChatZeit\.imMenue\(n\) \{\s+Text\(zeit\)\.font\(\.caption\)/);
  // Systemhinweis, Fehler und Nachrichten ohne belegte Zeit bekommen keine
  assert.match(zeitEnum, /guard n\.wer != "system", n\.wer != "fehler", let ms = n\.zeit else \{ return nil \}/);
  assert.match(zeitEnum, /doesRelativeDateFormatting = true/, '„Heute, 10:58“');
});

// Einlesepfad (laden): ID-Zeit und Dauer ohne Absturz bei Randwerten
const INT_MIN = -(2n ** 63n), INT_MAX = 2n ** 63n - 1n;
// Spiegel von Int(exactly: d.rounded(.towardZero)) auf 64 Bit
function ganz(roh) {
  if (typeof roh !== 'number' || !Number.isFinite(roh)) return null;
  const t = BigInt(Math.trunc(roh));
  return t >= INT_MIN && t <= INT_MAX ? t : null;
}
const idTeil = (zeit, i) => { const g = ganz(zeit); return g === null ? String(i) : String(g); };

test('Einlesen: gültige Werte exakt wie bisher, Randwerte ohne Absturz', () => {
  assert.equal(idTeil(1765900000000, 3), '1765900000000');
  assert.equal(idTeil(1765900000000.9, 3), '1765900000000', 'Nachkommastellen abgeschnitten wie Int($0)');
  assert.equal(idTeil(-1.9, 3), '-1');
  assert.equal(idTeil(undefined, 3), '3', 'fehlend → Index-Rückfall');
  assert.equal(idTeil(1e20, 4), '4');
  assert.equal(idTeil(-1e20, 4), '4');
  assert.equal(idTeil(2 ** 63, 5), '5');
  assert.equal(idTeil(-(2 ** 63), 5), String(INT_MIN), '-2^63 ist noch darstellbar, gleiche ID wie bisher');
  assert.equal(idTeil(NaN, 6), '6');
  assert.equal(idTeil(Infinity, 6), '6');
  assert.equal(ganz(42.7), 42n); assert.equal(ganz(1e20), null); assert.equal(ganz(-1e20), null);
  assert.equal(ganz(2 ** 63), null); assert.equal(ganz(undefined), null); assert.equal(ganz('5'), null);
});

test('Swift-Vertrag Einlesepfad: kein ungesichertes Int($0) mehr für zeit/dauer', () => {
  const laden = swift.slice(swift.indexOf('let neu: [ChatNachricht] = roh.enumerated()'), swift.indexOf('if neuesAussehen {', swift.indexOf('let neu: [ChatNachricht] = roh.enumerated()')));
  assert.doesNotMatch(laden, /Int\(\$0\)/, 'auf c19eb3f vorhanden → Test rot');
  assert.match(laden, /let zeit = ChatNachricht\.ganz\(n\["zeit"\]\)\.map \{ String\(\$0\) \} \?\? String\(i\)/);
  assert.match(laden, /return ChatNachricht\(id: n\["id"\] as\? String \?\? "\\\(i\)-\\\(zeit\)"/);
  assert.match(laden, /dauer: ChatNachricht\.ganz\(n\["dauer"\]\),/);
  assert.match(laden, /zeit: ChatZeit\.gueltig\(n\["zeit"\]\)/, 'Anzeige-Zeit getrennt von der ID');
  assert.match(swift, /return Int\(exactly: d\.rounded\(\.towardZero\)\)/);
});
