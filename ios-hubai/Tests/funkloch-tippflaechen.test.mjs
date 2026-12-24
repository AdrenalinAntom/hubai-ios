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
  assert.match(nativ, /fehler = neuesAussehen && Self\.funkloch\(error\) \? Self\.funklochText : error\.localizedDescription/);
  assert.match(nativ, /func funkloch\(_ e: Error\) -> Bool \{ \(e as NSError\)\.domain == NSURLErrorDomain && \(e as NSError\)\.code != NSURLErrorCancelled \}/, 'Fehler von hubai bleiben im Wortlaut stehen');
  const extras = lesen('Hubai/ChatExtras.swift');
  assert.match(extras, /else if !Task\.isCancelled, chats\.isEmpty, !ladeFehler \{ ladeFehler = true \}/);
  assert.match(extras, /while neu, liste\.ladeFehler, !Task\.isCancelled \{\s+do \{ try await Task\.sleep\(nanoseconds: 6_000_000_000\) \} catch \{ return \}\s+await liste\.laden\(\)/);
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
  assert.equal(t.match(/\.contentShape\(Rectangle\(\)\)/g).length >= 3, true);
});
