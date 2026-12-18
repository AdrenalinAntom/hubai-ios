// Quellprüfungen für den nativen Einzelchat. Kein Ersatz für die Geräteprüfung.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const teil = (von, bis) => {
  const start = swift.indexOf(von);
  const ende = swift.indexOf(bis, start + von.length);
  assert.ok(start >= 0 && ende > start, von);
  return swift.slice(start, ende).replace(/\s+/g, ' ');
};
const antwort = teil('private func hubaiAntwort(', 'private func antwortKern(');
const menu = teil('private func aktionsZeileNeu(', 'private func freigabeKarte(');
const auf = teil('private func schritteZeigen(', 'private func aktionsZeileNeu(');
const blatt = teil('private struct ArbeitsschritteBlatt:', '/// Nach der Antwort:');

test('Nur das bisherige Aussehen hat die Erledigt-Zeile. Live-Schritte bleiben unverändert erreichbar', () => {
  assert.match(antwort, /if !umgebung\.neu && !n\.schritte\.isEmpty \{ FertigSchritte\(/);
  assert.equal(antwort.match(/FertigSchritte\(/g)?.length, 1);
  assert.match(swift, /var liveTeil: some View[\s\S]*LiveSchritte\(schritte: m\.schritte/);
  assert.match(menu, /let mehr = Menu \{ if !n\.schritte\.isEmpty \{ Button \{ schritteZeigen\(chat, n\) \} label: \{ Label\("Arbeitsschritte"/);
});

test('Fehler und Antworten nur aus Schritten bieten direkten Zugriff, auch mit Entwurf', () => {
  assert.match(antwort, /let schrittFehler = n\.schritte\.contains\(where: \{ \$0\.fehler \}\)/);
  assert.match(antwort, /if schrittFehler \|\| \(!n\.schritte\.isEmpty && extra\.isEmpty && text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty\)/);
  assert.match(antwort, /Button \{ schritteZeigen\(chat, n\) \} label: \{ Label\(schrittFehler \? "Fehler in Arbeitsschritten" : "Arbeitsschritte"/);
  assert.doesNotMatch(auf + blatt, /eingabe|fokus =|menueFrei|\.senden\(|HubaiAPI|UserDefaults|\.nochmal\(/);
});

test('Veraltete Menüs und andere Chats dürfen den Verlauf nicht anzeigen', () => {
  assert.match(auf, /guard chat == m\.id, !wechselt, wechselZiel == nil, !verlassen, !seitenleiste, !n\.schritte\.isEmpty, m\.nachrichten\.contains\(n\) else .* return \} schrittAuswahl = SchrittAuswahl\(chat: chat, antwort: n\)/);
  assert.match(swift, /\.onChange\(of: m\.id\) \{ neueId in\s*schrittAuswahl = nil/);
  assert.match(swift, /\.sheet\(item: \$schrittAuswahl\) \{ auswahl in\s*ArbeitsschritteBlatt\(modell: m, auswahl: auswahl\)/);
  assert.match(blatt, /@ObservedObject var modell: ChatModell/);
  assert.match(blatt, /if modell\.id == auswahl\.chat && modell\.nachrichten\.contains\(auswahl\.antwort\) \{ List/);
});

test('Eigene vertikale Liste mit vollständigem Text, Zeit, Fehler, Dauer und Stopp', () => {
  assert.match(blatt, /if let dauer = n\.dauer, dauer > 0/);
  assert.match(blatt, /if n\.gestoppt/);
  assert.match(blatt, /ForEach\(auswahl\.antwort\.schritte\).*ChatZeit\.uhrzeit\(ChatZeit\.gueltig\(schritt\.zeit\)\).*if schritt\.fehler.*Label\("Fehler".*Text\(verbatim: schritt\.text\)/);
  assert.match(blatt, /Text\("Schließen"\)\.frame\(minWidth: 44, minHeight: 44\)/);
  assert.doesNotMatch(blatt, /lineLimit|\.prefix\(|\.suffix\(|ScrollView\(\.horizontal|Erledigt/);
});
