// Funde aus dem kompletten Durchspielen der App (24.12.): Start, Chat, Live-Gespräch, Widgets, Teilen.
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';

const lesen = name => readFileSync(new URL('../' + name, import.meta.url), 'utf8');
const teil = (text, von, bis) => { assert.ok(text.includes(von), von); return text.split(von)[1].split(bis)[0]; };
const app = lesen('Hubai/HubaiApp.swift');
const nativ = lesen('Hubai/Nativ.swift');
const live = lesen('Hubai/Live.swift');

test('Mitteilung antippen bei offenem Chat: derselbe lädt neu, ein anderer macht Platz, nichts geht verloren', () => {
  const f = teil(app, 'private func chatMachtPlatz(', '\n    // Hülle 6');
  assert.match(f, /Push\.frisch\(link\.id\) else \{ return false \}/, 'nur für einen frischen Wunsch');
  assert.match(app, /static func frisch\(_ id: String\) -> Bool \{ angetippt\.map \{ \$0\.id == id && abs\(\$0\.um\.timeIntervalSinceNow\) < 120 \} \?\? false \}/);
  assert.match(f, /if link\.ziel == \(m\.imProjekt \? m\.id : "chat:" \+ m\.id\) \{\s+Push\.links\.removeAll \{ \$0\.id == link\.id \}\s+Task \{ await m\.laden\(\) \}/);
  for (const s of ['chat.presentedViewController == nil', '!m.entwurfOffen', '!m.ungeklaert', '!m.sendet', '!m.loescht', '!chat.mikro.hoert', '!chat.mikro.abgegeben', '!chat.isModalInPresentation'])
    assert.ok(f.split('else {')[1].includes(s) || f.includes(s), s);
  assert.ok(f.indexOf('"Schließ diesen Chat, dann öffnet') < f.indexOf('chat.dismiss(animated: true)'));
  assert.match(nativ, /\.onChange\(of: entwurfAktiv\) \{ m\.entwurfOffen = \$0 \}/);
  assert.match(app, /Push\.links\.append\(\(id, link\)\)\s+Push\.angetippt = \(id, Date\(\)\)/);
  assert.equal(app.match(/Push\.angetippt = /g).length, 1, 'ein aufgeschobener Wunsch schließt keinen Chat');
  assert.match(teil(app, '\n    func weitergeben() {', '\n    }\n'), /< 120, let frisch = Push\.links\.first\(where: \{ \$0\.id == t\.id \}\), Push\.links\.count > 1 \{\s+Push\.links = \[frisch\]\s+\}\s+guard let link = Push\.links\.first/, 'er landet beim zuletzt Angetippten');
});

test('Nach dem Senden zählt sofort der kurze Takt', () => {
  const f = teil(nativ, '    func start() {\n        guard !gesperrt, abfrage == nil', '    // Eine Fotoauswahl');
  assert.match(f, /await s\.laden\(takt: true\)\s+await s\.neuenChatFinden\(\)/);
  assert.match(f, /while !Task\.isCancelled, s\.siehtNach > 0 \|\| \(0\.\.<s\.takt\)\.contains\(Date\(\)\.timeIntervalSince\(seit\)\)/);
  assert.match(f, /laeuft \? 0\.7 : freigaben\.contains\(where: \\\.offen\) \? 1\.2 : 6/);
});

test('Neuer Chat nach dem Funkloch: nur Status lesen, nie selbst senden', () => {
  const f = teil(nativ, 'private func neuenChatFinden() async {', '\n    }\n');
  assert.match(f, /guard !gesperrt, istNeu/);
  assert.match(f, /SendeAblauf\.pruefen\(/);
  assert.match(f, /s\.zustand == \.gesendet/);
  assert.match(f, /!vorgaenge\[i\]\.laeuft, vorgaenge\[i\]\.zustand == v\.zustand else \{ return \}/, 'ein Tipp in der Zwischenzeit hat Vorrang');
  assert.doesNotMatch(f, /ausfuehren|erneut\(|versuchen|einmal\(/);
});

test('Diktat: Anruf, Hintergrund und andere Kopfhörer beenden es, der Text bleibt', () => {
  const s = teil(app, 'static let shared = Sprache()', 'private let motor');
  for (const n of ['AVAudioSession.interruptionNotification', 'UIApplication.didEnterBackgroundNotification', '.AVAudioEngineConfigurationChange']) assert.ok(s.includes(n), n);
  assert.match(s, /laeuftNoch: Bool \{ anfrage != nil && !mithoeren && !nutzerStop && !schliesst && !fertigGemeldet \}/);
  assert.match(s, /guard laeuftNoch else \{ return \}[\s\S]*unterbrochen = true\s+stop\(\)/);
  // Noch kein Wort da: neu beginnen, höchstens zweimal je Start
  assert.match(s, /if self\.neustarts < 2, self\.gesamt\(\)\.isEmpty, self\.auslaeufe\.isEmpty, self\.wartenderTon\.isEmpty, self\.offen == 0, !self\.unterbrochen \{\s+self\.neustarts \+= 1\s+self\.los\(id: nil\)/);
  assert.equal(app.match(/neustarts = 0/g).length, 2, 'Anfangswert und jeder neue Start');
  // Der Sprachmodus schickt keinen halben Satz ab und zeigt, dass niemand mehr zuhört
  const modus = s.split('if pauseBeendet {')[1].split('return')[0];
  assert.match(modus, /stopIntern\(\)\s+melden\(\["art": "mic", "text": "", "fertig": true, "fehler": /);
  assert.doesNotMatch(modus, /\bstop\(\)|abschliessen/);
  assert.match(app, /if unterbrochen \{ d\["unterbrochen"\] = true \}/);
  assert.match(app, /fertigGemeldet = false; unterbrochen = false/);
  assert.match(nativ, /f\?\(text, d\["fehler"\] as\? String \?\? ab \?\? hinweis\)/);
});

test('Der Bildschirm bleibt nur mit Grund an, und die Gründe stören einander nicht', () => {
  const w = lesen('Hubai/Wach.swift');
  assert.match(w, /let nr = UUID\(\)\s+gruende\[grund\] = an \? nr : nil\s+anwenden\(\)/);
  assert.match(w, /guard gruende\[grund\] == nr else \{ return \}\s+gruende\[grund\] = nil\s+anwenden\(\)/, 'ein neuer Anlass verlängert');
  assert.match(app, /Wach\.halten\("mikrofon", an, hoechstens: 300\)/, 'ein vergessenes Diktat hält ihn nicht für immer an');
  const alle = ['Hubai/HubaiApp.swift', 'Hubai/Live.swift', 'Hubai/LiveKarte.swift', 'Hubai/ChatExtras.swift', 'Hubai/Nativ.swift'].map(lesen).join('\n');
  assert.doesNotMatch(alle, /isIdleTimerDisabled/, 'nur Wach stellt es um');
  assert.match(live, /private var aktiv = false \{\s+didSet \{ if aktiv != oldValue \{ Wach\.halten\("live", aktiv\) \} \}/);
  assert.match(teil(app, '    private func stopIntern() {\n        wach', '\n    }'), /^\(false\)/);
});

test('AirPods wechseln: Ton einmal neu starten, dieselbe Sitzung, Gespräch bleibt', () => {
  const f = teil(live, 'private func tonWechseln() {', '\n    }\n');
  assert.match(f, /wechsel\?\.cancel\(\)[\s\S]*guard !Task\.isCancelled, let self, self\.versuch == nr else \{ return \}[\s\S]*let ton = self\.ton, !ton\.laeuft else \{ return \}/);
  assert.ok(f.indexOf('self.ausgabeStoppen()') < f.indexOf('try ton.neuStarten()'));
  assert.match(f, /if lieferte \{ self\.tonWacheSetzen\(\) \}/, 'ein Hin und Her endet über die Frist des Mikrofons');
  assert.match(live, /guard ton\.laeuft else \{\s+if wechsel == nil \{ tonWechseln\(\) \}\s+return\s+\}/, 'ankommende Töne schieben den Neustart nicht hinaus');
  const n = teil(live, 'func neuStarten() throws {', '\n    }\n');
  assert.doesNotMatch(n, /setActive|stumm = /, 'Sitzung und Stumm bleiben');
  assert.match(teil(live, 'func stopp() {', '\n    }\n'), /removeObserver\(beobachter\)/);
});

test('Nach langer Pause lädt die Seite einmal von selbst, danach entscheidet er', () => {
  const f = teil(app, 'func webViewWebContentProcessDidTerminate(', 'private var beendetUm');
  assert.match(f, /let wiederholt = abs\(beendetUm\.timeIntervalSinceNow\) < 60\s+beendetUm = Date\(\)\s+if !wiederholt \{/);
  assert.match(f, /applicationState == \.background \{ beendetImHintergrund = true \} else \{ selbstLaden\(\) \}\s+return/);
  assert.ok(f.indexOf('ansichtenSperren()') < f.indexOf('selbstLaden()'));
  assert.match(app, /if beendetImHintergrund \{ beendetImHintergrund = false; selbstLaden\(\) \}/);
  // Bis die Seite frei ist, dreht sich der Kreisel. Danach, nach 8 s ohne Freigabe und bei Fehlern ist Schluss.
  assert.doesNotMatch(teil(app, 'func webView(_ w: WKWebView, didCommit n:', '\n    }\n'), /laedtSelbst/);
  assert.match(teil(app, 'private func verdecken(', '\n    }\n'), /if !wert \{ frist = nil; laedtSelbst = false \}/);
  assert.match(teil(app, 'private func zugangZeitlimit() {', '\n    }\n'), /self\.frist = nil\s+self\.laedtSelbst = false/);
  assert.match(teil(app, 'private func laden(still:', '\n    }\n'), /if let neu = self\.web\.load\(anfrage\) \{ self\.navigation = neu \} else \{/, 'der Abbruch des alten Versuchs zählt nicht');
  assert.match(teil(app, 'private func zeigeOffline(', '\n    }\n'), /laedtSelbst = false\s+lade\.stopAnimating\(\)/);
});

test('Die Hinweisseite ist auf hellen und dunklen Farben lesbar', () => {
  const f = teil(app, 'func schriftAuf(', '\n}\n');
  assert.match(f, /0\.299 \* r \+ 0\.587 \* g \+ 0\.114 \* b > 0\.6 \? \.black : \.white/);
  const hell = (r, g, b) => (0.299 * r + 0.587 * g + 0.114 * b) / 255 > 0.6;
  assert.equal(hell(0xF4, 0xF5, 0xF8), true);
  assert.equal(hell(0x0B, 0x0D, 0x12), false);
  assert.doesNotMatch(teil(app, 'private func offlineBauen() {', '\n    }\n'), /textColor/);
  assert.match(teil(app, 'case "aussehen":', 'antwort(id'), /offlineFaerben\(farbe\)/);
});

test('Weckwort: ein abgelöster Abschnitt bricht den neuen nicht ab', () => {
  const w = lesen('Hubai/Weckwort.swift');
  assert.match(w, /DispatchQueue\.main\.async \{[^\n]*\n[^\n]*\n\s+guard self\.laeuft, self\.anfrage === a else \{ return \}/);
  assert.equal(w.match(/self\.anfrage === a/g).length, 2);
  assert.doesNotMatch(w, /options: \[[^\]]*\.allowBluetooth\b/);
  assert.match(w, /if AVAudioSession\.sharedInstance\(\)\.category == \.playAndRecord \{ self\.starten\(\) \}/, 'nicht mitten in ein Video');
  for (const t of [w, app]) assert.match(t, /guard format\.sampleRate > 0, format\.channelCount > 0 else \{[\s\S]{0,260}installTap/);
});

test('Vorlesen: Das Weckwort schweigt so lange und hört danach wieder zu', () => {
  const v = lesen('Hubai/ChatInhalt.swift');
  assert.match(teil(v, 'private func sitzungAn() {', '\n    }\n'), /guard !fremdeSitzung else \{ return \}\s+weckPause = true/);
  assert.match(teil(v, 'private func sitzungAus() {', '\n    }\n'), /^\s+defer \{ weckPause = false \}/);
  assert.match(teil(v, 'func lesen(_ text: String, id:', '\n    }\n'), /if aktiv == id \{[^\n]*\n[^\n]*\n\s+if pausiert \{ sitzungAn\(\) \} else \{ weckPause = false \}/, 'in der Pause hört das Weckwort zu');
  assert.match(teil(app, '    private func ende(fehler:', '\n    }\n'), /if weckPausiert \{\s+weckPausiert = false[\s\S]*Weckwort\.shared\.weiter\(\)/, 'auch wenn das Mikrofon nicht anging');
  assert.match(teil(v, '    func stopp() {\n        fertig = nil', '\n    }\n'), /weckPause = false/);
  assert.match(v, /guard weckPause != oldValue else \{ return \}\s+if weckPause \{ Weckwort\.shared\.pause\(\) \} else \{ Weckwort\.shared\.weiter\(\) \}/);
});

test('Eine angefangene eigene Antwort überlebt das Schließen des Chats', () => {
  const v = lesen('Hubai/ChatInhalt.swift');
  assert.match(teil(v, 'final class FragenSammler', '\n}\n'), /@Published var eigene: \[Int: String\] = \[:\]/);
  assert.doesNotMatch(v, /@State private var eigen\b/);
});

test('Stopp und Löschen: Eine verlorene Antwort führt zu keiner falschen Meldung', () => {
  const s = teil(nativ, 'func stoppen() async {', '\n    }\n');
  assert.ok(s.indexOf('await laden()') < s.indexOf('melden("Stopp ist nicht bestätigt'));
  assert.match(s, /await laden\(\)[\s\S]*guard gen == generation else \{ return \}\s+if offen, laeuft \{ melden/);
  const l = teil(nativ, 'func chatAendern(', '\n    }\n');
  assert.match(l, /where e\.domain == SendeFehler\.domain && e\.code == 404 \{[\s\S]*schonWeg = true/);
});

test('Chatliste, Suche und „Schicken an“ zeigen Zuletztbenutztes oben', () => {
  const e = teil(lesen('Hubai/ChatExtras.swift'), 'static func eintraege(', '\n    }\n');
  assert.match(e, /return alle\.sorted \{ \$0\.zeit > \$1\.zeit \}/);
  assert.match(lesen('Hubai/Geteiltes.swift'), /alle = treffer \?\? liste\.geordnet/);
});

test('Widgets: mehrere Tipps stellen sich an, ein Doppeltipp zählt nur bei Heizung und Schaltern', () => {
  const d = lesen('HubaiWidgets/Daten.swift');
  const f = teil(d, 'static func tun(', '\n    }\n');
  assert.match(f, /body\["art"\] as\? String == "heizung" \|\| body\["an"\] != nil \? UUID\(\)\.uuidString :/, 'an, aus, an endet auf an');
  assert.match(teil(d, 'private static func einzeln(', '\n    }\n'), /\} catch \{[^}]*if wartend\.count > 1 \{ _ = await laden\(\) \}\s+throw error/, 'ein Fehler reißt die Wartenden nicht mit');
  assert.match(teil(d, 'static func laden() async -> WDaten {', '\n    }\n'), /for _ in 0\.\.<3 \{\s+if let wert = await abruf\.laden\(/);
  assert.match(f, /guard wartend\.insert\(was\)\.inserted else \{ return \}\s+defer \{ wartend\.remove\(was\) \}/);
  assert.match(f, /_ = await davor\?\.result\s+try await einzeln\(body\)/);
  const w = lesen('HubaiWidgets/Widgets.swift');
  assert.equal(w.match(/\\\(anzahl\)/g).length, 3);
  assert.match(d, /max\(einkauf_anzahl \?\? 0, einkauf\?\.count \?\? 0\)/);
});

test('Widgets: „Heute“ zählt ab dem Eintrag, nicht ab dem Zeichnen, und wechselt um Mitternacht', () => {
  // iOS zeichnet alle Einträge im Voraus. isDateInToday sähe dabei für den Eintrag nach Mitternacht noch den alten Tag.
  const alles = ['Daten', 'Widgets', 'Fragen'].map(x => lesen(`HubaiWidgets/${x}.swift`)).join('\n');
  assert.doesNotMatch(alles, /isDateIn(Today|Tomorrow|Yesterday)/);
  const w = lesen('HubaiWidgets/Widgets.swift');
  assert.match(teil(w, 'struct DatenProvider', '// MARK: Bausteine'), /mitternacht = k\.date\(byAdding: \.day, value: 1, to: k\.startOfDay\(for: jetzt\)\)[\s\S]*zeiten\.append\(mitternacht\)[\s\S]*\.filter \{ \$0 < ende \}/);
  assert.equal(w.match(/Zeit\.tagName\(/g).length, w.match(/Zeit\.tagName\([^()]+, ab: (?:\$0|e\.date|jetzt)\)/g).length);
});

test('Teilen: gesendet wird erst im Chat, ein zweiter Versuch legt nichts doppelt ab', () => {
  const t = lesen('HubaiTeilen/TeilenController.swift');
  assert.doesNotMatch(t, /"chat-senden"|"projekt-senden"/);
  assert.match(t, /private let nr = UUID\(\)/, 'eine Kennung für alle Versuche');
  assert.match(t, /if pfade\[i\] == nil \{ pfade\[i\] = try await hochladen\(d, kennung: kennungen\[i\]/, 'was schon oben ist, geht nicht noch einmal');
  const l = lesen('HubaiTeilen/TeilenLeser.swift');
  assert.match(l, /kCGImageSourceCreateThumbnailWithTransform/, 'gedrehte Fotos bleiben richtig herum');
  // Lange Bildschirmfotos behalten genug Punkte, um lesbar zu bleiben
  const seite = (b, h, p) => b * h > p ? Math.trunc(Math.max(b, h) * Math.sqrt(p / (b * h))) : Math.max(b, h);
  assert.equal(seite(3024, 4032, 12.5e6), 4032, 'ein normales Foto bleibt, wie es ist');
  assert.ok(seite(6048, 8064, 12.5e6) < 4100);
  assert.ok(1290 * seite(1290, 15000, 12.5e6) / 15000 > 1000);
});
