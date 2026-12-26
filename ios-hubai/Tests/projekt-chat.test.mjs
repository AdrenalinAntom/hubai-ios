// Eine Chat-Ansicht für Chats, Koordinator und Threads: was die Ansicht darüber hinaus richtig machen muss.
// Das Verhalten des Modells steht in Tests/ChatModell, hier geht es um die Stellen in der Ansicht und in der Hülle.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lies = (n) => readFileSync(new URL('../' + n, import.meta.url), 'utf8');
const nativ = lies('Hubai/Nativ.swift'), inhalt = lies('Hubai/ChatInhalt.swift'), app = lies('Hubai/HubaiApp.swift');
const teil = (s, von, bis) => { const i = s.indexOf(von); assert.ok(i >= 0, von); return s.slice(i, s.indexOf(bis, i)); };

test('Nur Aktivität bleibt über der Eingabe, der Prüfverlauf ist im Projektmenü', () => {
  const status = teil(nativ, 'private var projektArbeit:', 'private func threadsOeffnen');
  assert.match(status, /m\.ort\.koordinator[\s\S]*m\.frischerStand/);
  assert.doesNotMatch(status,/bauStand|Pruefverlauf|BauStandKnopf/);
  assert.match(teil(nativ,'private var kopfMenue:', 'private func chatMenue'),/pruefverlaufAuf = true[\s\S]*"Prüfverlauf"/);
  assert.match(nativ,/\.sheet\(isPresented: \$pruefverlaufAuf\) \{ PruefverlaufBlatt/);
  assert.match(status, /threadsOeffnen\(liste, in: "ende"\)[\s\S]*Arbeitspunkte/);
  assert.match(teil(nativ, 'private var eingabeBereich:', 'if geteiltDabei'), /projektArbeit/);
  const blatt = teil(lies('Hubai/ChatProjekt.swift'), 'struct PruefverlaufBlatt:', 'struct ThreadSchritteBlatt:');
  assert.match(blatt, /Zuletzt gemeldet/);
  assert.ok(blatt.includes('if meldungen.isEmpty'));
  assert.ok(nativ.includes('guard menuePasst(stand), m.frischerStand(am: Date())?.bauStand.isEmpty == false'));
  assert.match(blatt, /meldung\.zeit\.formatted\(date: \.abbreviated, time: \.shortened\)/);
  assert.doesNotMatch(blatt, /Arbeitspunkte|ProgressView|HubaiAPI|senden\(|oeffnen\(/);
});

test('Im Projekt schreibt und spricht er weiter, während Hubai arbeitet: überall dieselbe Bedingung', () => {
  assert.match(nativ, /var belegt: Bool \{ laeuft && !reihtEin \}/);
  assert.match(teil(nativ, 'private func abschicken(', '\n    }\n'), /guard !m\.sendet, !m\.belegt, !offeneAnhaenge, !mic\.hoert else \{ return \}/);
  assert.match(teil(nativ, 'private var sendenKnopf', '\n    }\n'), /m\.sendet \|\| m\.belegt/);
  const mic = teil(nativ, 'private var micKnopf', 'private func diktatStarten()');
  assert.match(mic, /guard !m\.belegt else \{ return \}/); assert.match(mic, /\.disabled\(!mic\.hoert && m\.belegt\)/); assert.match(mic, /else if !m\.belegt && /);
  assert.doesNotMatch(mic, /m\.laeuft/);
});

test('Der Pfeil führt auch aus einem neuen Thread zurück, und zwar an die Stelle, von der er kam', () => {
  assert.match(nativ, /let hinein = threadsAuf && \(!ziel\.koordinator \|\| ziel\.pid != m\.ort\.pid\)\s+leisteSchliessen\(\)\s+if threadsAuf && id == m\.id \{ return \}\s+if hinein \{ chatHier\(id, titel: titel\) \} else \{ m\.wechseln\(id, titel: titel\) \}/);
  assert.match(nativ, /ThreadBogen\(threads: n\.threads, stil: stil\) \{ threadsOeffnen\(n\.threads, in: n\.id\) \}/);
  const auf = teil(nativ, 'private func threadsOeffnen(', '\n    }\n');
  assert.match(auf, /if l\.count == 1, let t = l\.first \{ chatHier\("projekt:" \+ pid \+ "\/" \+ t\.id, titel: t\.titel, stelle: karte\) \}/, 'ein Thread öffnet sich gleich, mehrere als Liste');
  assert.match(teil(nativ, 'private func chatHier(', '\n    }\n'), /guard !umzugGesperrt else \{[^]*m\.hinein\(id, titel: titel, stelle: stelle\)/);
  assert.match(nativ, /if n > 0, let stelle = m\.sprungNach \{\s+m\.sprungNach = nil\s+if m\.nachrichten\.contains\(where: \{ \$0\.id == stelle \}\) \{ return zurStelle\(stelle, leser, \.center\) \}/);
});

test('Auftrag aus einer Seite: genau einmal, mit fester Kennung, und nur in einem neuen Chat', () => {
  assert.match(app, /if d\["absenden"\] as\? Bool == true, vc\.modell\.istNeu, !eingabe\.isEmpty \{\s+vc\.modell\.auftrag = /);
  const f = teil(nativ, 'private func auftragSenden()', '\n    }\n');
  assert.match(f, /guard let a = m\.auftrag else \{ return \}\s+m\.auftrag = nil\s+guard a\.text\.utf16\.count <= 20000, let kennung = m\.beginnen\(a\.text, sprache: a\.sprache, entwurf: GeteilterInhalt\(\)\) else \{ eingabe = a\.text; return \}/);
  assert.equal(nativ.match(/auftragSenden\(\)/g).length, 2);
});

test('Ein Entwurf aus der Seite geht dort erst weg, wenn er gesendet oder verworfen ist, nicht bei einer Sperre', () => {
  assert.match(nativ, /let gesperrt = modell\.gesperrt[^\n]*\s+modell\.sperren\(\); mikro\.abbrechen\(auchAbgabe: true\); zu\?\(gesperrt\); zu = nil/);
  assert.match(app, /if !gesperrt \{ self\?\.js\("window\.hubaiEntwurfWeg && window\.hubaiEntwurfWeg\(\)"\) \}/);
  assert.match(teil(nativ, 'func beginnen(', '\n    }\n'), /if entwurf != nil \{ entwurfErledigt\(\) \}\s+return a\.kennung/, 'die Antwort auf eine Karte ist nicht der Entwurf');
  assert.match(app, /entwurfWeg = [^\n]+window\.hubaiEntwurfWeg\(\[\]\)/, 'Geteiltes meldet sich selbst, erst wenn es angekommen ist');
  assert.match(teil(nativ, 'func diktatSenden(', '\n    }\n'), /if sichtbar\(vorgaenge\[i\]\) \{ entwurfErledigt\(\) \}\s+_ = await ausfuehren/, 'auch gesprochen');
});

test('Tipp auf eine ältere Antwort kommt auch im Textfeld an, ein Link öffnet sich nur', () => {
  const w = teil(inhalt, 'struct WahlText: UIViewRepresentable', '// MARK: Tabelle');
  assert.match(w, /tipp\.cancelsTouchesInView = false\s+tipp\.delegate = context\.coordinator\s+t\.addGestureRecognizer\(tipp\)/);
  assert.match(w, /t\.selectedRange\.length == 0 else \{ return \}/); assert.match(w, /attribute\(\.link, at: j, effectiveRange: nil\) != nil \{ return \}/);
  assert.match(nativ, /Date\(\)\.timeIntervalSince\(antippZeit\) > 0\.3 else \{ return \}/, 'Text und Blase zusammen zählen einmal');
});

test('„An Projekt senden“ öffnet die Rückfrage der Projektseite, sendet selbst nichts', () => {
  const k = teil(nativ, 'private func weitergabeKnopf(', '\n    }\n');
  assert.match(k, /"teil": "threads", "weiter": zeit\]/); assert.match(k, /ziel\["vonThread"\] = tid/); assert.doesNotMatch(k, /HubaiAPI|beginnen/);
});

test('Liste der Schritte: kürzer werdende Listen lesen nie ins Leere', () => {
  assert.match(lies('Hubai/ChatProjekt.swift'), /ForEach\(Array\(schritte\.enumerated\(\)\), id: \\\.offset\) \{ i, s in/);
});
