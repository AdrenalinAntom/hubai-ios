// Widgets ohne Tailscale (Antonius 24.12.2026): ein eigenes Gerät, einmal über Tailscale gekoppelt.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lies = (name) => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
const daten = lies('HubaiWidgets/Daten.swift'), verbindung = lies('Gemeinsam/Verbindung.swift');
const teil = (von, bis) => daten.slice(daten.indexOf(von), daten.indexOf(bis, daten.indexOf(von)));

test('Koppeln nur ohne Schlüssel, höchstens einmal am Tag und nur im gemeinsamen Abruf', () => {
  const koppeln = teil('private static func koppeln()', 'private static func entkoppelt()');
  assert.match(koppeln, /guard Verbindung\.ohneSchluessel else \{ return \}[^]*if let koppelLauf \{ return await koppelLauf\.value \}\s+if let d = [^\n]*\(0\.\.<86400\)\.contains\(Date\(\)\.timeIntervalSince\(d\)\) \{ return \}/);
  // Schon vor dem Einlösen gesperrt (eine Stunde), nach Erfolg für den ganzen Tag
  assert.match(koppeln, /automatischKoppeln\(name: "iPhone · Widgets"\) \{ UserDefaults\.standard\.set\(Date\(\)\.addingTimeInterval\(-82800\), forKey: koppelFach\) \}\s+if da \{ UserDefaults\.standard\.set\(Date\(\), forKey: koppelFach\) \}/);
  assert.match(verbindung, /let code = k\["code"\] as\? String else \{ return false \}\s+codeDa\(\)\s+guard let g = await post\(oeffentlich/);
  assert.equal(daten.match(/automatischKoppeln\(/g).length, 1);
  assert.equal(daten.match(/await koppeln\(\)/g).length, 1);
  assert.match(teil('private static func abrufen(', 'private static func einAbruf('), /Verbindung\.ueberTailscale = false\s+await koppeln\(\)\s+do \{\s+return try await einAbruf\(stand\)/);
  // Vor dem ersten Entsperren ist der Schlüssel nur nicht lesbar
  assert.match(verbindung, /static var ohneSchluessel: Bool \{ SecItemCopyMatching\(abfrage as CFDictionary, nil\) == errSecItemNotFound \}/);
});

test('Eine Aktion fragt die Freigabe notfalls auf dem anderen Weg und geht selbst nur einmal hinaus', () => {
  assert.match(teil('private static func freigabe()', '// Gleichzeitige Widgets'), /var weg = Verbindung\.ueberTailscale\s+do \{ return try await zugelassen\(\) \? weg : nil \} catch \{\s+guard [^\n]*else \{ throw error \}\s+weg\.toggle\(\)\s+Verbindung\.ueberTailscale = weg\s+return try await zugelassen\(\) \? weg : nil/);
  const aktion = daten.slice(daten.indexOf('private static func aktion('));
  assert.match(aktion, /guard let weg = try await freigabe\(\), vorher == abruf\.stand, WidgetSchutz\.gueltig\(datum\) else \{[^}]*\}\s+Verbindung\.ueberTailscale = weg\s+try await ausfuehren\(\)/);
  assert.equal(aktion.match(/try await ausfuehren\(\)/g).length, 1);
});

test('Der Schlüssel geht nur an die öffentliche Adresse und fällt erst nach zwei klaren Antworten', () => {
  assert.match(teil('private static func anfrage(', 'private static func holen('), /if let s = Verbindung\.schluessel, !Verbindung\.ueberTailscale \{ r\.setValue\("hubai_geraet=\\\(s\)", forHTTPHeaderField: "Cookie"\) \}/);
  assert.match(teil('private static func entkoppelt()', 'private static let zeit'), /guard await Verbindung\.abgemeldet\(\) else \{ return false \}[^]*2_000_000_000[^]*guard await Verbindung\.abgemeldet\(nachfrage: true\) else \{ return false \}\s+Verbindung\.schluessel = nil\s+UserDefaults\.standard\.set\(Date\(\), forKey: koppelFach\)/);
  assert.equal(daten.match(/Verbindung\.schluessel = /g).length, 1);
});

test('Ausfall unterwegs heißt Offline oder Tailscale, eine Sperre bleibt eine Sperre', () => {
  const holen = teil('private static func holen(', 'private static func koppeln()');
  assert.match(holen, /if code >= 500 \{ throw URLError\(\.badServerResponse\) \}\s+if code == 401, await entkoppelt\(\) \{ throw URLError\(\.userAuthenticationRequired\) \}\s+return \(daten, code == 200\)/);
  const abrufen = teil('private static func abrufen(', 'private static func einAbruf(');
  assert.match(abrufen, /if oeffentlich, Date\(\)\.timeIntervalSince\(beginn\) < 10 \{\s+Verbindung\.ueberTailscale = true\s+if let w = try\? await einAbruf\(stand\) \{ return w \}\s+guard stand == abruf\.stand/);
  const einmal = teil('private static func einAbruf(', 'static func tun(');
  // Freigabe vor und nach den Daten, wie bisher
  assert.equal(einmal.match(/guard try await zugelassen\(\), stand == abruf\.stand/g).length, 2);
  assert.match(einmal, /guard ok, let w = try\? JSONDecoder\(\)[^]*w\.gesperrt != true, w\.alt != true,[^]*verwerfen\(\)\s+return WDaten\(gesperrt: true\)/);
});
