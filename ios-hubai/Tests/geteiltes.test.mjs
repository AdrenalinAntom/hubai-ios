// Geteiltes am Eingabefeld und „Schicken an“ (Antonius 25.12.: „direkt in einem neuen Chat … dabei in ein Chat oder Projekt springen“).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
const g = lies('Hubai/Geteiltes.swift'), nativ = lies('Hubai/Nativ.swift'), app = lies('Hubai/HubaiApp.swift');
const teil = (s, von, bis) => { const a = s.indexOf(von), b = s.indexOf(bis, a + von.length); assert.ok(a >= 0 && b > a, von); return s.slice(a, b); };

test('Zeilen heißen so, wie man es sagen würde: echte Funktionen', { timeout: 300_000 }, t => {
  const oben = teil(g, 'import SwiftUI', '// MARK: - Über dem Eingabefeld').replace('import SwiftUI', 'import Foundation');
  const r = swiftLauf({ 'Geteiltes.swift': oben, 'Tests.swift': lies('Tests/GeteiltesTests.swift') });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-3000)); assert.match(r.aus, /Geteiltes ok/);
});

test('Geteiltes sperrt den Chatwechsel nicht, nur mitten im Senden oder Aufnehmen', () => {
  assert.match(nativ, /var umzugGesperrt: Bool \{\s+geteiltDabei \? m\.sendet \|\| m\.schreibtMit \|\| mic\.hoert \|\| mic\.prueft : wechselGesperrt/);
  const dabei = teil(nativ, 'private var geteiltDabei: Bool', '\n    }\n');
  assert.match(dabei, /guard umgebung\.neu else \{ return false \}\s+if !links\.isEmpty \{ return true \}/, 'ein Link hat nur hier seine Zeile und reist nie ungesehen mit');
  assert.match(dabei, /return !m\.geteilt\.isEmpty && \(m\.geteilterText && !eingabe\.isEmpty \|\| anhangEntwuerfe\.contains \{ \$0\.pfad\.map \{ anhangInfos\[Data\(\$0\.utf8\)\] != nil \} \?\? false \}\)/, 'ein gewöhnlicher Entwurf bleibt in seinem Chat');
  const l = teil(nativ, 'private var schickenLeiste: some View', '/// Was wirklich gesendet wird');
  assert.match(l, /guard schickenAuf else \{ return \}\s+schicken\(auf: false\)\s+guard id != m\.id, !umzugGesperrt else \{ return \}/, 'ein zweiter Tipp während der Bewegung zählt nicht');
  assert.doesNotMatch(l, /beginnen\(|senden|HubaiAPI/, 'die Auswahl springt nur, sie sendet nie');
  const zurueck = teil(nativ, 'private func zurueckTippen()', '\n    }\n');
  assert.match(zurueck, /if geteiltDabei, !m\.rueckweg\.isEmpty, !umzugGesperrt \{[^}]*\{ _ = m\.zurueck\(\) \}\s+return/, 'der Pfeil nimmt es mit zurück');
});

test('Links gehen auf jedem Weg mit hinaus: getippt und gesprochen', () => {
  assert.match(teil(nativ, 'private func abschicken(sprache:', '\n    }\n'), /let t = mitLinks\(eingabe\)/);
  const gesprochen = teil(nativ, 'private func aufnahmeSenden()', '\n    }\n');
  assert.match(gesprochen, /let davor = links\.isEmpty \? eingabe : mitLinks\(eingabe\) \+ \(eingabe\.isEmpty \? "\\n" : ""\)/);
  assert.match(gesprochen, /mitDiktat\(\$0, nach: davor\)/);
  assert.match(nativ, /var leer: Bool \{ anhangEntwuerfe\.isEmpty && links\.isEmpty && /, 'ein Link allein lässt sich senden');
  assert.equal(nativ.match(/\blinks = \[\]/g).length, 3, 'verwerfen, gesprochen, getippt');
  const zuerst = teil(nativ, 'func rueckgabeNehmen(', '\n    }\n');
  assert.match(zuerst, /links \+= r\.geteilt\.links\.filter \{ !links\.contains\(\$0\) \}\s+anhangInfos\.merge\(r\.geteilt\.infos\)/);
});

test('hubai hebt Geteiltes auf, bis die Nachricht angekommen ist oder er es wegnimmt', () => {
  assert.match(nativ, /\.onChange\(of: geteiltDabei\) \{ an in if !an \{ m\.geteiltesVerwerfen\(\) \} \}/, 'auch wenn sein eigener Text stehen bleibt');
  assert.equal(nativ.match(/entwurf: GeteilterInhalt\(links: links, infos: anhangInfos\)/g).length, 2, 'getippt und gesprochen');
  assert.equal(nativ.match(/\bentwurf: GeteilterInhalt/g).length, 5, 'zwei Annahmen im Modell, dazu die Aufgabe aus einer Seite. Karten und „Nochmal“ nehmen nichts mit');
  assert.match(teil(nativ, 'private func angekommenErkennen(', '\n    }\n'), /da\.contains\(v\.auftrag\.kennung\) \{ geteiltErledigt\(v\.geteilt\) \}\s+vorgaenge\.removeAll/);
  // Die Seite hört beim Senden nur vom Entwurf, vom Geteilten erst danach. Verworfen heißt alles
  assert.match(app, /geteiltWeg = \{ \[weak self\] ids in self\?\.geteiltMelden\("hubaiGeteiltWeg", ids\) \}/);
});

test('Aus dem Safari in der App geteilt: Es geht zu, dann erst kommt das Geteilte', () => {
  const s = teil(app, 'private func safariSchliessen()', '\n    }\n');
  assert.match(s, /\(presentedViewController as\? ChatController\) \?\? self\s+guard let s = traeger\.presentedViewController as\? SFSafariViewController else \{ return false \}/);
  assert.match(s, /traeger\.dismiss\(animated: true\) \{ \[weak self\] in self\?\.weitergeben\(\) \}/); assert.match(s, /if s\.isBeingDismissed/, 'er schließt es gerade selbst');
  assert.match(teil(app, '\n    func weitergeben() {', '\n    }\n'), /if let blatt = presentedViewController \{\s+if link\.ziel\.hasPrefix\("geteilt:"\), Push\.frisch\(link\.id\), safariSchliessen\(\) \{ return \}/, 'ein alter Wunsch schließt ihm kein Safari');
});

test('Ist gerade ein Chat mit Entwurf offen, kommt das Geteilte dazu. Sonst macht er Platz', () => {
  const p = teil(app, 'private func chatMachtPlatz(', '\n    }\n');
  assert.match(p, /let steht = m\.geteilt\.contains\(nr\)/, 'derselbe Wunsch noch einmal legt nichts doppelt hinein');
  assert.match(p, /if steht \|\| \(m\.entwurfOffen && m\.neuesAussehen && !m\.ungeklaert && !m\.sendet && !m\.loescht && !chat\.mikro\.hoert && !chat\.mikro\.abgegeben\)/);
  const dazu = teil(app, 'private func geteiltDazu(', '\n    }\n');
  assert.match(dazu, /\["aktion": "holen", "id": nr\]/);
  assert.match(dazu, /guard let self, let chat, !chat\.modell\.gesperrt, !chat\.isBeingDismissed else \{ return \}/, 'geht er gerade zu, wartet es auf hubai');
  assert.ok(dazu.indexOf('m.rueckgabe = ') < dazu.indexOf('hubaiGeteiltDazu') && dazu.indexOf('guard !g.ids.isEmpty') < dazu.indexOf('m.rueckgabe = '), 'erst steht es im Feld, dann merkt es sich die Seite');
  assert.match(teil(app, 'private func geteiltMelden(', '\n    }\n'), /JSONSerialization\.data\(withJSONObject: ids\)/, 'Kennungen gehen nur als JSON in die Seite');
  assert.match(app, /links: u\.neu \? d\["geteiltLinks"\] : nil/, 'im alten Aussehen bleibt der Link im Text');
});

test('„Schicken an“: Chats und Projekte getrennt, je Projekt eine eigene Liste, Häkchen am gewählten Ziel', () => {
  assert.match(g, /ListenUmschalter\(projekte:/);
  assert.match(teil(g, 'private struct ProjektZiele', '\n}\n'), /@StateObject private var liste = ChatListe\(\)/);
  assert.match(g, /ZielZeile\(titel: "Neuer Chat"[^\n]*hier: aktuell == "neu"\)/);
  assert.match(g, /if hier \{ Image\(systemName: "checkmark"\)/);
  assert.match(g, /waehlen\("projekt:" \+ pid \+ "\/" \+ t\.id, t\.titel\)/);
  assert.doesNotMatch(g, /"chat-senden"|"projekt-senden"|HubaiAPI\.post/);
});

test('„Schicken an“: Ein Tipp auf das Projekt wählt seinen Projekt-Chat, nur der Pfeil zeigt die Threads', () => {
  const zeilen = teil(g, 'private var projektZeilen: some View', '\n    }\n');
  assert.match(zeilen, /hier: aktuell == "projekt:" \+ p\.id,\s+offen: offen == p\.id, klappen: \{ withAnimation[^\n]*\{ offen = offen == p\.id \? nil : p\.id \} \}\) \{\s+waehlen\("projekt:" \+ p\.id, p\.name\)\s+\}/);
  assert.doesNotMatch(g, /"Koordinator"/, 'das ist die Zeile des Projekts selbst');
  assert.match(g, /offen = o\.koordinator \? nil : o\.pid/, 'von selbst offen nur, wenn er in einem Thread steht');
  const z = teil(g, 'private struct ZielZeile', '\n}\n');
  assert.match(z, /Button\(action: tippen\)[^]*if let klappen \{\s+Button\(action: klappen\)/, 'zwei getrennte Tasten, nicht ineinander');
  assert.match(z, /\.frame\(minWidth: 56, minHeight: 52, maxHeight: \.infinity\)\.contentShape\(Rectangle\(\)\)/, 'der Pfeil ist gut zu treffen');
  assert.match(z, /"Threads in " \+ titel/);
  assert.match(teil(g, 'private struct ProjektZiele', '\n}\n'), /if threads\.isEmpty \{ hinweis\("Noch keine Threads"\) \}/);
});
