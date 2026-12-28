// Quellprüfungen für den Kopf im neuen Aussehen (Antonius 25.12., Vorbild Claude-App): runder Pfeil, Titel als Pille, rechts ein runder Knopf.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const bausteine = readFileSync(new URL('../Hubai/Bausteine.swift', import.meta.url), 'utf8');
const anfang = swift.indexOf('// MARK: Kopf (Antonius 25.12.');
const kopf = swift.slice(anfang, swift.indexOf('// MARK: Neuer Chat'));
const teil = (von, bis) => {
  const a = kopf.indexOf(von), b = kopf.indexOf(bis, a + von.length);
  assert.ok(a >= 0 && b > a, von);
  return kopf.slice(a, b);
};
const neu = teil('private var kopfNeu:', '/// Aus einem Thread zurück');
const pille = teil('private var kopfPille:', '/// Höchstens sechs Einträge');
const menue = teil('private var kopfMenue:', '@ViewBuilder private func chatMenue(');
const chat = teil('private func chatMenue(', '@ViewBuilder private func threadMenue(');
const thread = teil('private func threadMenue(', 'private func umbenennenKnopf(');

test('Einzelchat, Koordinator und Thread haben denselben Kopf: Pfeil, Titel, ein Knopf', () => {
  assert.match(swift, /if !umgebung\.neu \{ kopfAlt \}/);
  assert.equal(swift.match(/\bkopfNeu\b/g).length, 2);
  assert.match(neu, /GlasKnopf\(symbol: "chevron\.left", name: "Zurück", stil: stil\) \{ zurueckTippen\(\) \}\s+Menu \{ kopfMenue \} label: \{ kopfPille \}\.frame\(maxWidth: \.infinity\)\s+if m\.imProjekt \{\s+GlasKnopf\(symbol: "checklist", name: "Threads"[^\n]*marken: m\.team\?\.threads \?\? Marken\(\)\) \{ leisteOeffnen\(threads: true\) \}[^]*\} else \{\s+GlasKnopf\(symbol: "square\.and\.pencil", name: "Neuer Chat"/);
  assert.equal(neu.match(/GlasKnopf\(|Menu \{/g).length, 4, 'nichts Weiteres im Kopf');
  assert.equal(neu.match(/\.disabled\(umzugGesperrt\)/g).length, 2);
  // Jeder runde Knopf ist 44 groß und trägt höchstens eine Zahl
  const knopf = bausteine.slice(bausteine.indexOf('struct GlasKnopf:'), bausteine.indexOf('\n}\n', bausteine.indexOf('struct GlasKnopf:')));
  assert.match(knopf, /\.frame\(width: 44, height: 44\)/);
  assert.match(knopf, /MarkenZahl\(marken: marken, stil: stil\)/);
  assert.match(knopf, /\.accessibilityLabel\(name\)/);
});

test('Titel einzeilig, darunter nichts, bei großer Schrift zwei Zeilen', () => {
  assert.match(pille, /Text\(kopfName\)[^\n]*\.lineLimit\(schriftstufe\.isAccessibilitySize \? 2 : 1\)/);
  assert.equal(pille.match(/Text\(kopf|Text\(z/g).length, 1, 'keine zweite Zeile');
  assert.match(pille, /\.frame\(minHeight: 44\)[^]*\.contentShape\(Capsule\(\)\)/);
  assert.match(pille, /if let p = m\.team\?\.prozent \{ DuennerBalken\(prozent: p, stil: stil\)/, 'nur ein dünner Balken, solange etwas offen ist');
  assert.match(pille, /accessibilityLabel\(Text\(\[kopfName, archiv \? "Archiv" : nil, m\.team\?\.prozent\.map \{ "\\\(\$0\) Prozent" \}\]/);
  assert.match(pille, /accessibilityAddTraits\(\.isHeader\)/);
  assert.doesNotMatch(pille, /minimumScaleFactor|kiName/);
});

test('Menüs: höchstens sechs Einträge mit ein bis zwei Wörtern, Löschen zuletzt und rot', () => {
  const eintraege = t => [...t.matchAll(/Label\((?:"([^"]+)"|\w+ \? "([^"]+)" : "([^"]+)")|projektSeite\("([^"]+)"|(umbenennenKnopf)\(/g)].map(m => m[1] ?? m[2] ?? m[4] ?? 'Umbenennen');
  const koordinator = eintraege(menue.slice(menue.indexOf('koordinator {'), menue.indexOf('} else if m.ort.tid')));
  assert.deepEqual(koordinator, ['Notizen', 'Dateien', 'Prüfverlauf', 'Einstellungen']);
  const einzel = eintraege(menue.slice(menue.indexOf('} else {'), menue.indexOf('} header:'))).concat(eintraege(chat), 'Löschen');
  assert.deepEqual(einzel, ['Alle Chats', 'Umbenennen', 'Anheften', 'Teilen', 'Löschen']);
  const faden = eintraege(thread);
  assert.deepEqual(faden, ['Universum', 'Checkliste', 'Schritte', 'Umbenennen', 'Öffnen']);
  assert.ok(faden.length + 1 <= 6, 'Auch mit Löschen höchstens sechs Einträge');
  assert.match(thread, /guard menuePasst\(stand\), !wechselGesperrt, !geteiltDabei[^]*?m\.imUniversumZeigen\(stand\)/);
  // „Schritte“ gibt es nur, solange er läuft, „Fertig“ und „Löschen“ nur danach
  assert.match(thread, /if m\.laeuft \{\s+Button \{ schritteAuf = true \}/);
  assert.match(thread, /if !m\.laeuft, let team = m\.team \{/);
  assert.match(menue, /if m\.geladen, !m\.istNeu, !m\.ort\.koordinator, !\(m\.imProjekt && m\.laeuft\) \{\s+Section \{\s+Button\(role: \.destructive\)/);
  assert.ok(menue.indexOf('role: .destructive') > menue.indexOf('} header:'));
  for (const name of [...koordinator, ...einzel, ...faden]) assert.ok(name.split(' ').length <= 2, name);
});

test('Die KI wählt er in der Eingabe, sobald er schreibt', () => {
  const knopf = teil('private var kiKnopf:', 'private func projektSeite(');
  assert.match(knopf, /Menu \{ kiAuswahl\(m\.menueStand\) \} label:/);
  assert.match(knopf, /m\.kiWechselt \? "Wechselt …" : m\.kiUnklar \? "KI wählen" : m\.ki == "auto" \? "Auto" : kiName/);
  assert.match(knopf, /\.frame\(minHeight: 44\)\.contentShape\(Rectangle\(\)\)/);
  assert.match(swift, /ZStack\(alignment: \.leading\) \{ if !eng \{ kiKnopf\.transition\(\.opacity\) \} \}/);
  // Eine offene Wahl macht das Feld von selbst auf, sonst sähe er sie nicht
  assert.match(swift, /private var eingabeEng: Bool \{\s+!schreibt && !entwurfAktiv && entwurfFehler == nil && !m\.kiUnklar && !schriftstufe\.isAccessibilitySize/);
});

test('Jeder Menüpunkt gilt nur für den Chat, für den das Menü aufging', () => {
  assert.match(menue, /let stand = m\.menueStand/);
  assert.match(menue, /guard menuePasst\(stand\) else \{ return \}\s+loeschZiel = stand; loeschenFrage = true/);
  assert.match(kopf, /private func umbenennenKnopf\(_ stand: ChatStand\)[^]*?guard menuePasst\(stand\) else \{ return \}\s+neuerName = m\.titel; nameZiel = stand; umbenennenAuf = true/);
  assert.match(kopf, /guard menuePasst\(stand\) else \{ return \}; await m\.kiSetzen\(k\.0\)/);
  assert.match(chat, /chatAktion\(\.anheften\(an\), chat: stand\.id, von: stand\)/);
  assert.match(thread, /m\.fertigSetzen\(!fertig, von: stand\)/);
});

test('Ein langer Titel steht im Menü ganz da, bei einem Thread auch sein Projekt, ohne Titel heißt der Chat Hubai', () => {
  assert.match(menue, /let zeilen = \[kopfName\.count > 18 \? kopfName : nil, m\.ort\.tid != nil \? m\.projekt\?\.name : nil\]\.compactMap \{ \$0 \}\s+if !zeilen\.isEmpty \{ Text\(verbatim: zeilen\.joined\(separator: " · "\)\) \}/);
  assert.match(kopf, /if m\.istNeu \{ return m\.imProjekt \? "Neuer Thread" : "Neuer Chat" \}\s+return m\.titel\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \? "Hubai" : m\.titel/);
  const inhalt = swift.slice(swift.indexOf('private var chatInhalt:'), anfang);
  assert.doesNotMatch(inhalt, /Text\(m\.titel\)|largeTitle/, 'der Name steht nur einmal da');
});

test('Zurück: aus einem Thread zum Koordinator, Angefangenes nur nach Rückfrage weg', () => {
  const z = teil('private func zurueckTippen()', 'private var kopfName:');
  assert.match(z, /if m\.rueckweg\.isEmpty \? entwurfAktiv \|\| m\.ungeklaert : entwurfAktiv \{ verlassen = true; return \}/);
  assert.match(z, /guard !m\.sendet \|\| m\.rueckweg\.isEmpty else/);
  assert.match(z, /if m\.rueckweg\.isEmpty \{ umgebung\.schliessen\(\); return \}[^]*entwurfVerwerfen\(\)[^]*m\.zurueck\(\)/);
  assert.match(swift, /Button\(m\.rueckweg\.isEmpty \? "Trotzdem schließen" : "Verwerfen", role: \.destructive\) \{ weggehen\(\) \}/);
});
