import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const zeitEnum = swift.slice(swift.indexOf('enum ChatZeit'), swift.indexOf('/// Nur die aktuelle Karte'));

// Spiegel der Swift-Logik (gueltig + marken), nur für den synthetischen Nachweis; kein Gerät, kein Swift-Lauf.
const gueltig = z => (typeof z === 'number' && Number.isFinite(z) && z >= 1e11 && z <= 1e14) ? z : null;
const tag = (ms, tz) => new Intl.DateTimeFormat('de-DE', { timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit', era: 'short' }).format(new Date(ms));
function marken(liste, tz) {
  const aus = {}; let letzter = null;
  liste.forEach((n, i) => {
    if (n.wer === 'system' || n.wer === 'fehler' || n.zeit == null) return;
    const t = tag(n.zeit, tz);
    if (t !== letzter) { aus[i] = t; letzter = t; }
  });
  return aus;
}
const berlin = (iso) => Date.parse(iso); // Zeitpunkte mit Offset
const TZ = 'Europe/Berlin';

test('Tagesmarke: erster datierter Eintrag, Sprung 23:59 → 00:00 Berlin, gleiche Zeit, fehlende Zeit, Systemhinweise', () => {
  const l = [
    { wer: 'system', zeit: berlin('2026-12-16T10:00:00+01:00') },     // Systemhinweis zählt nicht
    { wer: 'du', zeit: null },                                          // fehlende Zeit: keine Marke, kein Reset
    { wer: 'du', zeit: berlin('2026-12-16T23:59:00+01:00') },
    { wer: 'ki', zeit: berlin('2026-12-16T23:59:00+01:00') },           // gleiche Zeit
    { wer: 'fehler', zeit: berlin('2026-12-17T05:00:00+01:00') },       // Fehler zählt nicht
    { wer: 'du', zeit: null },
    { wer: 'ki', zeit: berlin('2026-12-17T00:00:00+01:00') },
    { wer: 'du', zeit: berlin('2026-12-17T00:01:00+01:00') },
  ];
  assert.deepEqual(Object.keys(marken(l, TZ)).map(Number), [2, 6]);
});

test('Synthetisch 500 Nachrichten: eine Marke je Tag, linear', () => {
  const start = berlin('2026-12-10T12:00:00+01:00');
  const l = Array.from({ length: 500 }, (_, i) => ({ wer: i % 2 ? 'ki' : 'du', zeit: start + i * 3 * 3600e3 }));
  const m = marken(l, TZ);
  assert.equal(Object.keys(m).length, new Set(l.map(n => tag(n.zeit, TZ))).size);
  assert.ok(m[0]);
});

test('Ungültige Zeitwerte werden nie angezeigt', () => {
  for (const z of [undefined, null, 0, -1, NaN, Infinity, '1765900000000', 1765900000, 1e15]) assert.equal(gueltig(z), null, String(z));
  assert.equal(gueltig(1765900000000), 1765900000000);
});

test('Swift-Vertrag: Zeit nur aus dem Server-Feld, ID/Reihenfolge unverändert', () => {
  assert.match(swift, /zeit: ChatZeit\.gueltig\(n\["zeit"\]\)/);
  assert.match(swift, /return ChatNachricht\(id: n\["id"\] as\? String \?\? "\\\(i\)-\\\(zeit\)"/, 'im Einzelchat ID wie vorher, im Projekt vom Server');
  assert.match(zeitEnum, /guard let z = roh as\? Double, z\.isFinite, z >= 1e11, z <= 1e14/);
  assert.doesNotMatch(zeitEnum, /Date\(\)|Timer|\.id\b|Date\.now/, 'nie aus aktueller Uhrzeit/ID');
  assert.match(zeitEnum, /static let zeitFormat: DateFormatter|private static let zeitFormat: DateFormatter/);
  assert.match(zeitEnum, /autoupdatingCurrent/);
  assert.doesNotMatch(zeitEnum, /Heute|Gestern/, 'Datum absolut');
  // lokal gesendete (unbestätigte) Nachricht bekommt keine Zeit
  assert.match(swift, /ChatNachricht\(id: "lokal-" \+ (?:(?!zeit:)[^\n])*sende: \$0\.zustand\)/);
});

test('Swift-Vertrag: Darstellung nur im neuen Aussehen, keine Platzhalter', () => {
  assert.match(swift, /let marken = umgebung\.neu \? ChatZeit\.marken\(m\.nachrichten\) : \[:\]/);
  assert.equal(swift.match(/ChatZeit\.marken\(/g).length, 1, 'einmal je Darstellung, nicht je Zeile (nicht quadratisch)');
  const du = swift.slice(swift.indexOf('private func duBlase'), swift.indexOf('private func zeitText'));
  assert.match(du, /if !text\.isEmpty \|\| n\.sprache \{[\s\S]+if umgebung\.neu \{ zeitText\(n, eigene: true\) \}[\s\S]+\.contextMenu/);
  assert.match(du, /if umgebung\.neu, text\.isEmpty, !n\.sprache, !bilder\.isEmpty \|\| !andere\.isEmpty \{ zeitText\(n\) \}/);
  assert.equal(du.match(/zeitText\(/g).length,2);
  const an = swift.slice(swift.indexOf('private func hubaiAntwort'), swift.indexOf('/// Alle Teile'));
  assert.match(an, /if umgebung\.neu, text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty, !extra\.isEmpty \{ zeitText\(n\) \}/);
  const kern = swift.slice(swift.indexOf('private func antwortKern'), swift.indexOf('/// Unter jeder Antwort'));
  assert.match(kern, /TechnikEinklapper[\s\S]*if umgebung\.neu \{ zeitText\(n\) \}/);
  assert.equal((an+kern).match(/zeitText\(/g).length,2);
  const z = swift.slice(swift.indexOf('private func zeitText'), swift.indexOf('private func hubaiAntwort'));
  assert.match(z, /ChatZeit\.zeigtZeit\(n\), let z = ChatZeit\.uhrzeit\(n\.zeit\)/);
  assert.match(z, /\.font\(\.caption2\)/);
  assert.match(z, /accessibilityLabel\("Gesendet um/);
  // Live-Entwurf, Systemhinweis, Fehler: kein Aufruf
  const live = swift.slice(swift.indexOf('private var liveTeil'), swift.indexOf('private func naechsteDu'));
  assert.doesNotMatch(live, /zeitText|ChatZeit/);
  const nach = swift.slice(swift.indexOf('@ViewBuilder private func nachricht('), swift.indexOf('private func duBlase'));
  assert.doesNotMatch(nach, /zeitText/);
  assert.match(zeitEnum, /n\.wer != "system" && n\.wer != "fehler" && n\.zeit != nil/);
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
