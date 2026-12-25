import { readFileSync } from 'node:fs';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import assert from 'node:assert/strict';
import { geraeteModul } from '../../homeserver/hausmeister/geraete.mjs';

const lesen = (p) => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const app = lesen('Hubai/HubaiApp.swift');
const verbindung = lesen('Gemeinsam/Verbindung.swift');
const fenster = lesen('Hubai/Koppeln.swift');
const server = lesen('../homeserver/hausmeister/server.mjs');
const teil = (von, bis) => { const a = app.indexOf(von); assert.ok(a > 0, von); const b = app.indexOf(bis, a + von.length); assert.ok(b > a, bis); return app.slice(a, b); };

test('Ein abgemeldetes iPhone fragt nach dem Code, nie wegen einer Störung', () => {
  assert.match(verbindung, /static func abgemeldet\(nachfrage: Bool = false\) async -> Bool \{\s+guard let s = schluessel, !ueberTailscale else \{ return false \}/);
  assert.match(verbindung, /statusCode == 401,[\s\S]*j\["koppeln"\] as\? String == "\/z\/koppeln" else \{ return false \}\s+return s == schluessel/);
  const p = teil('private func abgemeldetPruefen', 'private static func istKoppelseite');
  // Zwei klare Antworten. Auf der Koppelseite war die Umleitung von hubai schon die erste.
  assert.match(p, /let hingeschickt = Self\.istKoppelseite\(web\.url\)\s+Task \{ \[weak self\] in\s+var abgemeldet = await Verbindung\.abgemeldet\(\)\s+if abgemeldet, !hingeschickt \{\s+try\? await Task\.sleep\(nanoseconds: 2_000_000_000\)\s+abgemeldet = await Verbindung\.abgemeldet\(nachfrage: true\)\s+\}/);
  // Der Schlüssel geht einmal von Hand und einmal über den Cookie-Speicher mit: Fehlt er auf einem Weg, meldet das niemanden ab
  assert.match(verbindung, /if nachfrage \{ cookieSetzen\(\) \} else \{\s+r\.httpShouldHandleCookies = false\s+r\.setValue\("hubai_geraet=\\\(s\)", forHTTPHeaderField: "Cookie"\)\s+\}/);
  assert.match(server, /const NICHT_GEKOPPELT = \{ fehler: 'Gerät nicht gekoppelt', koppeln: '\/z\/koppeln' \};/);
  assert.match(server, /res\.writeHead\(401,[^\n]*\); return res\.end\(JSON\.stringify\(NICHT_GEKOPPELT\)\)/);
});

test('Face ID oder ein offenes Fenster schieben die Frage nur auf', () => {
  const p = teil('private func abgemeldetPruefen', 'private static func istKoppelseite');
  assert.match(p, /while abgemeldet, geduld > 0, !self\.aktiv \|\| self\.presentedViewController != nil \{/);
  assert.match(p, /self\.koppelFrageLaeuft = false\s+guard abgemeldet, self\.aktiv, self\.presentedViewController == nil else \{ return \}/, 'die Sperre fällt auf jedem Weg');
  // Nach jedem Laden und bei jeder Rückkehr, höchstens einmal je Minute
  assert.match(teil('didFinish n:', 'randMelden(erzwingen: true)'), /\} else if Self\.istKoppelseite\(w\.url\) \{ abgemeldetPruefen\(\) \} else \{ abgemeldetNachfragen\(\) \}/, '„Später“ gilt eine Minute, außer man will selbst koppeln');
  assert.match(app, /if geladen, abs\(koppelGefragt\.timeIntervalSinceNow\) > 60 \{ abgemeldetPruefen\(\) \}/);
  assert.match(p, /koppelGefragt = Date\(\)/);
  assert.match(teil('func fortsetzen(', 'guard chatSchutz.wartet'), /abgemeldetNachfragen\(\)/);
  assert.match(teil('vc.zu = {', 'vc.modalPresentationStyle'), /abgemeldetNachfragen\(\)/, 'nach einem langen Chat');
  assert.match(p, /self\.present\(fenster, animated: true\)/);
});

test('Die Webseite bleibt beim Koppeln verdeckt, und der Code überlebt einen App-Wechsel', () => {
  // Die Freigabe kommt weiter nur von Hubai selbst, nie von der Koppelseite
  const da = teil('didCommit n:', '// MARK: Neu koppeln');
  assert.match(da, /verdecken\(true\)/);
  assert.doesNotMatch(da, /verdecken\(false\)|oppelseite/);
  assert.doesNotMatch(teil('rueckkehrPruefen = {', "js(\"window.hubaiUebergabe?.('aktiv'"), /oppelseite/);
  assert.match(teil('private func ansichtenSperren', 'var oben = presentedViewController'), /if let koppeln = presentedViewController as\? KoppelController \{\s+if koppeln\.presentedViewController != nil \{ koppeln\.dismiss\(animated: false\) \}\s+return\s+\}/);
  // Der Sichtschutz wartet nur dann nicht auf die Webseite, wenn sie unter dem Fenster verdeckt ist
  assert.match(app, /if verdeckt, presentedViewController is KoppelController \{ schutz\.removeFromSuperview\(\) \}/);
  assert.match(app, /if a\.navigationType == \.backForward, Self\.istKoppelseite\(url\) \{ return decisionHandler\(\.cancel\) \}/);
});

test('Der alte Schlüssel weicht erst dem neuen', () => {
  const k = verbindung.slice(verbindung.indexOf('static func koppeln('), verbindung.indexOf('static func abgemeldet('));
  assert.match(k, /statusCode == 200, let s = j\["token"\] as\? String, !s\.isEmpty else \{\s+throw/);
  assert.ok(k.indexOf('schluessel = s') > k.indexOf('throw KoppelFehler'), 'erst prüfen, dann speichern');
  assert.match(k, /schluessel = s\s+guard schluessel == s else \{ throw[^\n]+\s+cookieSetzen\(\)/);
  assert.doesNotMatch(k, /schluessel = nil/);
  // Danach lädt die App mit dem neuen Schlüssel
  assert.match(app, /KoppelController\(spaeter: \{ \[weak self\] in self\?\.koppelGefragt = Date\(\) \}\) \{ \[weak self\] in\s+Verbindung\.ueberTailscale = false\s+self\?\.js\("[^\n]*removeItem\('hubai:abgemeldet'\)[^\n]*\n\s+self\?\.laden\(\)/);
  assert.match(fenster, /dismiss\(animated: true, completion: gekoppelt\)/);
  assert.match(lesen('../homeserver/hausmeister/zentrale-lib/hubai-app.js'), /marke: 'hubai:abgemeldet',/, 'die Webseite merkt es sich unter demselben Namen');
});

test('App und Server verstehen denselben Code', () => {
  const ordner = fs.mkdtempSync(path.join(os.tmpdir(), 'koppeln-'));
  try {
    const g = geraeteModul({ P: (n) => path.join(ordner, n), fs });
    const { code } = g.kopplungStarten('Test');
    assert.equal(code.length, Number(/static let laenge = (\d+)/.exec(verbindung)[1]));
    assert.match(code, /^[A-Z0-9]+$/);
    assert.match(verbindung, /t\.uppercased\(\)\.unicodeScalars\.filter \{ \("A"\.\.\."Z"\)\.contains\(\$0\) \|\| \("0"\.\.\."9"\)\.contains\(\$0\) \}/, 'die App lässt genau diese Zeichen durch');
    assert.throws(() => g.koppeln('FALSCH00', {}), /Einstellungen → Geräte/);
    const r = g.koppeln(code, { name: 'iPhone', art: 'iPhone' });
    assert.ok(g.pruefen(r.token));
    assert.throws(() => g.koppeln(code, {}), 'nur einmal gültig');
  } finally { fs.rmSync(ordner, { recursive: true, force: true }); }
  assert.match(server, /GER\.koppeln\(f\.c \|\| f\.code, \{ name: f\.name[^}]*art: f\.art/);
  assert.match(server, /JSON\.stringify\(\{ token: r\.token, geraet: r\.geraet \}\)/);
  assert.match(verbindung, /withJSONObject: \["code": code, "name": name, "art": "iPhone"\]/);
});

test('Das Fenster lässt sich bedienen: Eingabetaste, „Später“, Fehler sichtbar und vorgelesen', () => {
  assert.match(fenster, /\.onSubmit \{ koppeln\(\) \}/);
  assert.match(fenster, /Button\("Später", action: spaeter\)\.disabled\(laeuft\)/);
  assert.match(fenster, /var bereit: Bool \{ !laeuft && KoppelCode\.sauber\(code\)\.count == KoppelCode\.laenge \}/);
  assert.match(fenster, /private func koppeln\(\) \{\s+guard bereit else \{ return \}\s+laeuft = true/, 'nie doppelt senden');
  assert.match(fenster, /laeuft = false\s+fehler = error\.localizedDescription\s+Ansage\.sagen\(error\.localizedDescription\)/);
  assert.match(fenster, /spaeter: \{ \[weak self\] in spaeter\(\); self\?\.dismiss\(animated: true\) \}/);
  assert.match(fenster, /isModalInPresentation = true/);
});
