import { readFileSync } from 'node:fs';
import test from 'node:test';
import assert from 'node:assert/strict';

const lesen = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const app = lesen('Hubai/HubaiApp.swift'); const nativ = lesen('Hubai/Nativ.swift');
const teil = (s, von, bis) => { const a = s.indexOf(von); assert.ok(a >= 0, von); const b = s.indexOf(bis, a + von.length); assert.ok(b > a, bis); return s.slice(a, b); };

test('Nach einem Ladefehler geht es von selbst weiter, nie nach einer Sperre und nie im Hintergrund', () => {
  const f = teil(app, '// MARK: Funkloch', '@objc private func neuLaden');
  assert.match(f, /guard pfad\.status == \.satisfied else \{ return \}/);
  assert.match(f, /self\.neuerVersuch != nil else \{ return \}/, 'nur wenn ein Ladefehler wartet');
  assert.match(f, /guard let self, self\.neuerVersuch == versuch, !self\.geladen, !self\.offline\.isHidden else \{ return \}\s+\/\/ Ein offener Chat[^\n]*\s+guard self\.aktiv, self\.presentedViewController == nil else \{ return self\.spaeterLaden\(nach: 5\) \}/);
  assert.match(f, /Verbindung\.ueberTailscale = false\s+self\.laden\(still: true\)/, 'wie „Nochmal versuchen“, die Hinweisseite bleibt stehen');
  // Geplant wird nur beim Ladefehler selbst, nicht beim Zeitlimit der Zugangsprüfung oder nach „Seite beendet“
  assert.equal(app.replace(f, '').match(/spaeterLaden\(/g).length, 1);
  assert.match(teil(app, 'func zeigeOffline', '// MARK: Navigation'), /offline\.isHidden = false\s+spaeterLaden\(nach: min\(60, 5 \* pow\(2, Double\(min\(versuche, 4\)\)\)\)\)/);
  assert.match(teil(app, 'private func laden(still: Bool = false)', 'let los = {'), /neuerVersuch = nil\s+if !still \{ offline\.isHidden = true \}/, 'jeder Versuch löst den geplanten ab');
  assert.match(teil(app, 'didFinish n:', 'randMelden(erzwingen: true)'), /geladen = true\s+versuche = 0[\s\S]*neuerVersuch = nil/, 'geladen heißt: kein weiterer Versuch');
});

test('Chat und Chatliste sagen im Funkloch ruhig, was los ist', () => {
  assert.match(nativ, /fehler = e\.domain == SendeFehler\.domain && e\.code == 404 \? \(ort\.tid != nil \? "Diesen Thread gibt es nicht mehr\." : ort\.koordinator \? "Dieses Projekt gibt es nicht mehr\." : "Diesen Chat gibt es nicht mehr\."\)\s+: neuesAussehen && Self\.funkloch\(error\) \? Self\.funklochText : error\.localizedDescription/);
  assert.match(nativ, /func funkloch\(_ e: Error\) -> Bool \{ \(e as NSError\)\.domain == NSURLErrorDomain && \(e as NSError\)\.code != NSURLErrorCancelled \}/, 'Fehler von hubai bleiben im Wortlaut stehen');
  const extras = lesen('Hubai/ChatExtras.swift');
  const chats = teil(extras, 'let chatAntwort =', 'let projektAntwort =');
  assert.match(chats, /await HubaiAPI\.post\("chats", \[:\]\)\s+guard !Task\.isCancelled, nr == listenAbruf else \{ return \}\s+if let j = chatAntwort,/);
  assert.match(chats, /if ladeFehler \{ ladeFehler = false \}\s+\} else \{[^]*if chats\.isEmpty, !ladeFehler \{ ladeFehler = true \}/);
  const projekte = teil(extras, 'let projektAntwort =', 'if !geladen { geladen = true }');
  assert.match(projekte, /await HubaiAPI\.post\("projekte", \["mitAutomationen": true\]\)\s+guard !Task\.isCancelled, nr == listenAbruf else \{ return \}\s+if let j = projektAntwort,/);
  assert.match(projekte, /if projekteFehler \{ projekteFehler = false \}\s+\} else \{[^]*if projekte\.isEmpty, !projekteFehler \{ projekteFehler = true \}/);
  assert.match(extras, /if gewartet >= \(ladeFehler \|\| projekteFehler \? 6 : laeuft \? 8 : 20\) \{\s+gewartet = 0\s+if let pid \{ await threadsLaden\(pid\) \} else \{ await laden\(\) \}\s+\}\s+do \{ try await Task\.sleep\(nanoseconds: 2_000_000_000\) \} catch \{ return \}/);
  assert.match(extras, /\.task\(id: phase == \.active\) \{ if neu, threads == nil, phase == \.active \{ await liste\.auffrischen\(nil\) \} \}/, 'Chats und Projekte nur solange die Liste zu sehen ist');
  assert.match(extras, /\.task\(id: ladeziel\) \{ \[ladeziel\] in\s+guard let pid = ladeziel.ziel, !Task.isCancelled else \{ return \}\s+if neu \{ await liste.auffrischen\(pid\) \}/);
});

test('Vorleseleiste: drei Tasten mit 44 Punkten, eigenem Namen und ohne Doppeltipp beim Ausblenden', () => {
  const l = teil(lesen('Hubai/ChatInhalt.swift'), 'struct VorleseLeiste', '// MARK: - Text auswählen');
  assert.match(l, /let flaeche: CGFloat\? = stil\.neu \? 44 : nil/);
  assert.equal(l.match(/flaeche\)\.contentShape\(Rectangle\(\)\)/g).length, 3);
  for (const n of ['v.pausiert ? "Weiterlesen" : "Pause"', '"Tempo"', '"Vorlesen beenden"']) assert.ok(l.includes(`.accessibilityLabel(${n})`), n);
  assert.match(l, /\.allowsHitTesting\(!geht\)/);
  assert.ok(44 * 3 + 18 * 3 + 17 * 2 <= 320 - 32, 'passt auf das schmalste iPhone');
});

test('Medienfenster und Teilen: Tasten haben Namen, 44 Punkte und reagieren auf der ganzen Zeile', () => {
  const m = lesen('Hubai/MedienBrowser.swift');
  for (const n of ['zu.accessibilityLabel = "Schließen"', 'teilen.accessibilityLabel = "In Safari öffnen"', 'zurueck.accessibilityLabel = "Zurück"', 'vor.accessibilityLabel = "Vorwärts"', 'x.accessibilityLabel = "Schließen"']) assert.ok(m.includes(n), n);
  assert.match(m, /let x = GrosseTaste\(type: \.system\)/);
  const t = lesen('HubaiTeilen/TeilenController.swift');
  assert.match(t, /Text\("Abbrechen"\)[^\n]*\.frame\(minHeight: 44\)\.contentShape\(Rectangle\(\)\)/);
  assert.match(t, /minHeight: 50\)\s+\.background\([^\n]+\)\.contentShape\(Capsule\(\)\)/);
  const g = lesen('Hubai/Geteiltes.swift');
  assert.match(g, /Image\(systemName: "xmark"\)[^\n]*\n\s*\.frame\(width: 48, height: hoehe\)\.contentShape\(Rectangle\(\)\)/, 'das ✕ einer Zeile');
  assert.match(g, /\.frame\(maxWidth: \.infinity, minHeight: 52, alignment: \.leading\)[\s\S]{0,220}\.contentShape\(Rectangle\(\)\)/);
});

test('Widgets: Abhaken und Heizung haben Namen, der Kreis lässt sich leichter treffen', () => {
  const w = lesen('HubaiWidgets/Widgets.swift');
  assert.equal(w.match(/\.kreisFlaeche\(\)/g).length, 4);
  assert.match(w, /\.accessibilityLabel\("Neuer Termin"\)/);
  assert.match(w, /\.accessibilityLabel\(e\.d\.mitStand\(g\.name \+ ", " \+ g\.zustandText\)\)/, 'der Kreis im Sperrbildschirm nennt Gerät und Stand');
  // Benachbarte Kreise überlappen nicht: halber Zeilenabstand der beiden Listen
  assert.equal(w.match(/VStack\(alignment: \.leading, spacing: 4\) \{\s+(HStack \{\s+Kopf|ForEach\(l, id)/g).length, 3);
  assert.equal(w.match(/ \+ " abhaken"\)/g).length, 2);
  assert.match(w, /schritt: -0\.5\)\) \{[\s\S]{0,340}Grad kälter"\)[\s\S]{0,80}schritt: 0\.5\)\) \{[\s\S]{0,340}Grad wärmer"\)/);
  // Hinein und wieder heraus: gleicher Platz im Widget
  assert.match(w, /padding\(\.horizontal, 10\)\.padding\(\.vertical, 2\)\.contentShape\(Rectangle\(\)\)\.padding\(\.horizontal, -10\)\.padding\(\.vertical, -2\)/);
});

test('Teilen: im Funkloch von selbst weiter, abgemeldet sagt klar, was hilft', () => {
  const t = lesen('HubaiTeilen/TeilenController.swift');
  const hin = t.slice(t.indexOf('private func hinbringen()'), t.indexOf('private func uebergeben()'));
  assert.match(hin, /while !Task\.isCancelled \{\s+await verbinden\(\)/);
  assert.match(hin, /guard vonSelbst else \{ return \}\s+try\? await Task\.sleep/);
  assert.match(t, /viewDidDisappear[\s\S]{0,120}modell\.beenden\(\)/, 'nur solange das Fenster offen ist');
  assert.match(t, /func beenden\(\) \{\s+lauf\?\.cancel\(\)\s+try\? FileManager\.default\.removeItem\(at: ordner\)/, 'danach liegt nichts mehr auf dem iPhone herum');
  // Der Schlüssel fällt nur, wenn hubai ihn zweimal ausdrücklich nicht mehr kennt
  assert.match(t, /await Verbindung\.abgemeldet\(\) \{[^=]*Task\.sleep\(nanoseconds: 2_000_000_000\)\s+if await Verbindung\.abgemeldet\(nachfrage: true\) \{ Verbindung\.schluessel = nil \}/);
  assert.equal(t.match(/Verbindung\.schluessel = /g).length, 1);
  assert.match(t, /n\.domain == "Hubai", \[502, 503, 504\]\.contains\(n\.code\) \{ return \([^\n]+, true\) \}/, 'startet hubai gerade neu, geht es von selbst weiter');
  assert.match(t, /return \(fehler\.localizedDescription, false\)/, 'ein klares Nein von hubai steht da, wie es ist');
  assert.match(t, /Schalte zum Teilen einmal Tailscale ein/);
});
