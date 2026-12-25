// Quellprüfungen für den Kopf im neuen Aussehen (Antonius 25.12.): in jedem Chat gleich, egal wie er geöffnet wurde.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const kopf = swift.slice(swift.indexOf('// MARK: Kopf (Antonius 25.12.)'), swift.indexOf('// MARK: Neuer Chat'));
const teil = (von, bis) => {
  const a = kopf.indexOf(von), b = kopf.indexOf(bis, a + von.length);
  assert.ok(a >= 0 && b > a, von);
  return kopf.slice(a, b);
};
const neu = teil('private var kopfNeu:', '/// Aus einem Thread zurück');
const auswahl = teil('private var kopfAuswahl:', '/// Höchstens sechs Einträge');
const menue = teil('private var kopfMenue:', '@ViewBuilder private func chatMenue(');
const chat = teil('private func chatMenue(', '@ViewBuilder private func threadMenue(');
const thread = teil('private func threadMenue(', 'private func umbenennenKnopf(');

test('Einzelchat, Koordinator und Thread haben denselben Kopf: Pfeil, Titel, Stift', () => {
  assert.match(kopf, /if umgebung\.neu \{ kopfNeu \} else \{ kopfAlt \}/);
  assert.match(neu, /Button \{ zurueckTippen\(\) \} label: \{\s+Label\("Zurück", systemImage: "chevron\.left"\)[^]*Menu \{ kopfMenue \} label: \{ kopfAuswahl \}\s+\.frame\(maxWidth: \.infinity\)\s+rundKnopf\("square\.and\.pencil"/);
  assert.equal(neu.match(/Button \{|rundKnopf\(|Menu \{/g).length, 3, 'nichts Weiteres im Kopf');
  assert.doesNotMatch(neu, /koordinator|\.tid|seitenleiste/, 'kein Unterschied nach Herkunft');
  // Der Stift legt daneben an: im Projekt einen Thread, sonst einen Chat
  assert.match(neu, /m\.imProjekt \? "Neuer Thread" : "Neuer Chat"[^]*m\.wechseln\(m\.ort\.daneben\)/);
  assert.match(neu, /\.disabled\(wechselGesperrt \|\| m\.team\?\.archiv == true\)/);
});

test('Titel einzeilig, darunter höchstens eine kleine Zeile, bei großer Schrift zwei Zeilen für den Namen', () => {
  assert.match(auswahl, /Text\(kopfName\)[^\n]*\.lineLimit\(schriftstufe\.isAccessibilitySize \? 2 : 1\)/);
  assert.match(auswahl, /if let zeile = kopfZeile \{\s+Text\(zeile\)\.font\(\.caption\)[^\n]*\.lineLimit\(1\)/);
  assert.match(auswahl, /\.frame\(maxWidth: \.infinity, minHeight: 44\)\s+\.contentShape\(Rectangle\(\)\)/);
  assert.match(auswahl, /accessibilityLabel\(Text\(\[kopfName, kopfZeile\]\.compactMap \{ \$0 \}\.joined\(separator: ", "\)\)\)/);
  assert.match(auswahl, /accessibilityAddTraits\(\.isHeader\)/);
  assert.doesNotMatch(auswahl, /minimumScaleFactor|kiName/, 'welche KI läuft, steht im Menü');
  const zeile = teil('private var kopfZeile:', 'private var kopfAuswahl:');
  assert.match(zeile, /m\.ort\.koordinator \{ return m\.team\?\.archiv == true \? "Projekt · Archiv" : "Projekt" \}/);
  assert.match(zeile, /m\.projekt\?\.name, m\.team\.flatMap \{ \$0\.alle > 0 \? "\\\(\$0\.fertig\) von \\\(\$0\.alle\)"/);
  assert.match(zeile, /return zeile\.isEmpty \? nil : zeile/, 'ohne Projekt steht dort nichts');
});

test('Menüs: höchstens sechs Einträge mit ein bis zwei Wörtern, Löschen zuletzt und rot', () => {
  const eintraege = t => [...t.matchAll(/Label\((?:"([^"]+)"|\w+ \? "([^"]+)" : "([^"]+)")|projektSeite\("([^"]+)"|(umbenennenKnopf|kiMenue)\(/g)].map(m => m[1] ?? m[2] ?? m[4] ?? ({ umbenennenKnopf: 'Umbenennen', kiMenue: 'KI' })[m[5]]);
  const koordinator = eintraege(menue.slice(menue.indexOf('koordinator {'), menue.indexOf('} else if m.ort.tid')));
  assert.deepEqual(koordinator, ['Threads', 'Notizen', 'Dateien', 'KI', 'Einstellungen']);
  const einzel = eintraege(menue.slice(menue.indexOf('} else {'), menue.indexOf('} header:'))).concat(eintraege(chat), 'Löschen');
  assert.deepEqual(einzel, ['Alle Chats', 'KI', 'Umbenennen', 'Anheften', 'Teilen', 'Löschen']);
  const faden = eintraege(thread);
  assert.deepEqual(faden, ['Checkliste', 'Schritte', 'KI', 'Umbenennen', 'Öffnen']);
  // „Schritte“ gibt es nur, solange er läuft, „Fertig“ und „Löschen“ nur danach
  assert.match(thread, /if m\.laeuft \{\s+Button \{ schritteAuf = true \}/);
  assert.match(thread, /if !m\.laeuft, let team = m\.team \{/);
  assert.match(menue, /if m\.geladen, !m\.istNeu, !m\.ort\.koordinator, !\(m\.imProjekt && m\.laeuft\) \{\s+Section \{\s+Button\(role: \.destructive\)/);
  assert.ok(menue.indexOf('role: .destructive') > menue.indexOf('} header:'));
  for (const name of [...koordinator, ...einzel, ...faden]) assert.ok(name.split(' ').length <= 2, name);
});

test('Jeder Menüpunkt gilt nur für den Chat, für den das Menü aufging', () => {
  assert.match(menue, /let stand = m\.menueStand/);
  assert.match(menue, /guard menuePasst\(stand\) else \{ return \}\s+loeschZiel = stand; loeschenFrage = true/);
  assert.match(kopf, /private func umbenennenKnopf\(_ stand: ChatStand\)[^]*?guard menuePasst\(stand\) else \{ return \}\s+neuerName = m\.titel; nameZiel = stand; umbenennenAuf = true/);
  assert.match(kopf, /guard menuePasst\(stand\) else \{ return \}; await m\.kiSetzen\(k\.0\)/);
  assert.match(chat, /chatAktion\(\.anheften\(an\), chat: stand\.id, von: stand\)/);
  assert.match(thread, /m\.fertigSetzen\(!fertig, von: stand\)/);
});

test('Ein langer Titel steht im Menü ganz da, ohne Titel heißt der Chat Hubai', () => {
  assert.match(menue, /header: \{ if kopfName\.count > 28 \{ Text\(kopfName\) \} \}/);
  assert.match(kopf, /if m\.istNeu \{ return m\.imProjekt \? "Neuer Thread" : "Neuer Chat" \}\s+return m\.titel\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \? "Hubai" : m\.titel/);
  const inhalt = swift.slice(swift.indexOf('private var chatInhalt:'), swift.indexOf('// MARK: Kopf (Antonius 25.12.)'));
  assert.doesNotMatch(inhalt, /Text\(m\.titel\)|largeTitle/, 'der Name steht nur einmal da');
});

test('Zurück: aus einem Thread zum Koordinator, Angefangenes nur nach Rückfrage weg', () => {
  const z = teil('private func zurueckTippen()', 'private var kopfName:');
  assert.match(z, /if m\.rueckweg\.isEmpty \? entwurfAktiv \|\| m\.ungeklaert : entwurfAktiv \{ verlassen = true; return \}/);
  assert.match(z, /guard !m\.sendet \|\| m\.rueckweg\.isEmpty else/);
  assert.match(z, /if m\.rueckweg\.isEmpty \{ umgebung\.schliessen\(\); return \}[^]*entwurfVerwerfen\(\)[^]*m\.zurueck\(\)/);
  assert.match(swift, /Button\(m\.rueckweg\.isEmpty \? "Trotzdem schließen" : "Verwerfen", role: \.destructive\) \{ weggehen\(\) \}/);
});
