// Das Teilen-Fenster (Antonius 25.12.): Es fragt nichts, bringt alles vollständig zu hubai und öffnet die App.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
const inhalt = lies('HubaiTeilen/TeilenInhalt.swift'), leser = lies('HubaiTeilen/TeilenLeser.swift'), fenster = lies('HubaiTeilen/TeilenController.swift');
const projekt = lies('project.yml');

test('Arten, Texte, Links und Namen: echte Funktionen mit dem, was WhatsApp, Fotos, YouTube und Dateien herausgeben', { timeout: 300_000 }, t => {
  const r = swiftLauf({ 'Inhalt.swift': inhalt, 'Schutz.swift': lies('Gemeinsam/Eingabeschutz.swift'), 'Tests.swift': lies('Tests/TeilenInhaltTests.swift') });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-3000)); assert.match(r.aus, /TeilenInhalt ok/);
});

test('Hubai steht in der Teilen-Liste: Links, Text, Bilder, Videos und Dateien, auch gemischt', () => {
  const t = projekt.slice(projekt.indexOf('  HubaiTeilen:\n'));
  assert.match(t, /NSExtensionActivationDictionaryVersion: 2/);
  assert.match(t, /SupportsWebURLWithMaxCount: 1\n/);
  assert.match(t, /SupportsText: true\n/);
  // Mehr als die zehn, die gehen: Sonst lässt iOS still welche weg, statt dass das Fenster es sagt
  for (const art of ['Image', 'Movie', 'File']) assert.match(t, new RegExp(`Supports${art}WithMaxCount: 20\\n`), art);
  assert.match(leser, /guard paket\.dateien\.count < 10 else \{ throw TeilenFehler\.zuViele \}/);
  assert.match(t, /APPLICATION_EXTENSION_API_ONLY: YES/);
});

test('Eins nach dem anderen und aus der Datei: Große Videos passen nicht in den Speicher des Fensters', () => {
  assert.doesNotMatch(leser, /TaskGroup|async let|loadObject/);
  assert.match(leser, /for p in item\.attachments \?\? \[\] \{\s+try Task\.checkCancellation\(\)/);
  assert.match(leser, /loadFileRepresentation\(forTypeIdentifier: typ\)/);
  // Nur Fotos gehen durch den Speicher, und die werden dabei gleich kleiner
  assert.equal(leser.match(/Data\(contentsOf:/g).length, 1);
  assert.match(leser, /flatMap \{ try\? Data\(contentsOf: \$0\) \}\.flatMap \{ TeilenFoto\.jpeg\(\$0\) \}/);
  assert.match(fenster, /URLSession\.shared\.upload\(for: r, fromFile: d\.ort, delegate: fortschritt\)/);
  assert.doesNotMatch(fenster, /Data\(contentsOf:/);
});

test('Selbst geteilt heißt selbst geteilt: Nur dieser Weg kennzeichnet Aufnahmen für das Mitschreiben', () => {
  assert.match(fenster, /URLQueryItem\(name: "geteilt", value: "1"\)/);
  assert.match(fenster, /r\.setValue\(kennung, forHTTPHeaderField: "x-hubai-upload"\)/);
  for (const datei of ['Hubai/Nativ.swift', 'Hubai/HubaiApp.swift']) assert.doesNotMatch(lies(datei), /name: "geteilt"/, datei);
});

test('Danach geht Hubai auf. Geht es nicht, liegt alles bereit und das Fenster sagt es', () => {
  assert.match(fenster, /"aktion": "neu", "id": nr, "text": paket\.text, "link": paket\.link, "anhaenge"/);
  assert.match(fenster, /"hubai:\/\/link\/geteilt%3A" \+ nr/);
  assert.match(fenster, /liegtBereit = true\s+try\? FileManager\.default\.removeItem\(at: ordner\)[^\n]*\s+if await oeffnen\(u\) \{ fertig\(\) \} else \{ stand = \.bereit \}/);
  assert.match(fenster, /NSSelectorFromString\("openURL:options:completionHandler:"\)/);
  assert.match(fenster, /Task\.sleep\(nanoseconds: 2_000_000_000\)\s+antwort\.geben\(false\)/, 'meldet sich iOS nicht, hängt das Fenster nicht');
  assert.match(fenster, /func geben\(_ ok: Bool\) \{ weiter\?\.resume\(returning: ok\); weiter = nil \}/, 'nie zweimal');
  assert.match(fenster, /func fertig\(\) \{\s+guard !zu else \{ return \}\s+zu = true\s+schliessen\(\)/);
  assert.match(fenster, /satz\("Öffne Hubai\. Es hängt dann am Eingabefeld\."\)/);
});

test('Auf dem iPhone bleiben keine Kopien liegen, auch wenn iOS das Fenster vorher anhält', () => {
  assert.match(fenster, /func beginnen\(_ items: \[NSExtensionItem\]\) \{\s+altesLoeschen\(\)/);
  const alt = fenster.slice(fenster.indexOf('private func altesLoeschen()'), fenster.indexOf('\n    }\n', fenster.indexOf('private func altesLoeschen()')));
  assert.match(alt, /hasPrefix\("teilen-"\)/); assert.match(alt, /timeIntervalSinceNow < -3600 \{ try\? f\.removeItem\(at: u\) \}/, 'ein anderes Teilen kann gerade laufen');
  assert.match(fenster, /temporaryDirectory\.appendingPathComponent\("teilen-"/);
  assert.match(fenster, /\.opacity\(m\.liegtBereit \? 0 : 1\)\.disabled\(m\.liegtBereit\)/, 'ab hier wartet es auf hubai, Abbrechen ginge ins Leere');
});
