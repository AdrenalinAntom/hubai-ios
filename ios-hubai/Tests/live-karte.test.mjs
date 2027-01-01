import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lesen = (d) => readFileSync(new URL('../Hubai/' + d, import.meta.url), 'utf8');
const karte = lesen('LiveKarte.swift'), nativ = lesen('Nativ.swift'), app = lesen('HubaiApp.swift');
const web = readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/neu-9-geraete.js', import.meta.url), 'utf8');
const server = readFileSync(new URL('../../homeserver/hausmeister/server.mjs', import.meta.url), 'utf8');
const teil = (t, von, bis) => { const i = t.indexOf(von); assert.ok(i >= 0, von); return t.slice(i, t.indexOf(bis, i)); };

test('Chat fragt mit „live“, hubai nimmt die Zeile dann aus dem Text', () => {
  assert.match(nativ, /var frage: \[String: Any\] = neuesAussehen \? \["id": id, "live": 1\] : \["id": id\][\s\S]*HubaiAPI\.post\("chat", frage\)/);
  assert.match(server, /liveFuerApp\(chat, a\.live === 1\)/);
  for (const feld of ['live', 'schirm', 'laufId']) assert.ok(nativ.includes(`n["${feld}"]`), feld);
  // Beim Chatwechsel bleibt nichts vom vorigen Lauf stehen
  assert.match(teil(nativ, 'func wechseln(', 'func laden()'), /schirm = nil\s+laufId = nil/);
});

test('Je Gerät ein Bild, an der neuesten Stelle, vor der Antwort und vor den Freigaben', () => {
  assert.match(nativ, /ForEach\(live\.filter \{ \$0\.nachricht == n\.id \}\) \{ p in liveStelle\(p, live, leser\) \}\s+nachricht\(n, i\)\.id\(n\.id\)/);
  assert.match(nativ, /ForEach\(live\.filter \{ \$0\.nachricht == nil \}\) \{ p in liveStelle\(p, live, leser\) \}\s+ForEach\(m\.freigaben/);
  assert.match(nativ, /neueste: alle\.last\(where: \{ \$0\.geraet == p\.geraet \}\) == p/);
});

test('Gleiche Regeln wie im Web', () => {
  assert.match(web, /RUHE_MS = 10 \* 60e3/); assert.match(karte, /ruhe: Double = 10 \* 60_000/);
  assert.match(web, /Date\.now\(\) - haltUm < 600/); assert.match(karte, /timeIntervalSince\(haltUm\) > 0\.6/);
  assert.match(web, /if \(s && um > s\.um && \(!laufId \|\| laufId !== s\.lauf\)\) gestoppt\.delete/); assert.match(karte, /p\.beginn > s\.um, p\.lauf == nil \|\| p\.lauf != s\.lauf \{ gestoppt = nil \}/);
  for (const satz of ['Hubai-Programm am PC starten', 'Live ansehen und steuern', 'antwortet gerade nicht', 'Verbinde …', 'Angehalten', 'ging nicht'])
    assert.ok(web.includes(satz) && karte.includes(satz), satz);
  // Esc am PC, „gestoppt“ und eine Absage (403) lösen keinen neuen Versuch aus
  assert.match(karte, /let bleibt = status == 403 \|\| grund == "gestoppt" \|\| grund\.contains\("Esc am PC gestoppt"\)/);
});

test('Kein Bild ohne Zuschauer', () => {
  const g = teil(karte, 'final class LiveGeraet', '// MARK: - Die Karte');
  // Sichtschutz, Sperre und Hintergrund: Die App-Freigabe ist die einzige Stelle, die Bilder erlaubt
  assert.match(app, /private var frei = false \{\s+didSet \{\s+LiveGeraet\.freigabe\(frei\)[^\n]*\n\s+if !frei \{ startUniversum\?\.beenden\(\) \}\s+\}/);
  assert.match(teil(app, 'func pausieren()', 'func fortsetzen('), /frei = false/);
  assert.match(g, /for g in alle\.values \{ if an \{ g\.zurueck\(\) \} else \{ g\.trennen\(\) \} \}/);
  assert.match(teil(g, 'private func starten(', 'private func nachsehen('), /guard LiveGeraet\.frei else \{ return \}[\s\S]*?geraete-schirme/);
  assert.match(teil(g, 'private func verbinden()', 'LiveStrom('), /guard lage == \.an, !ziel\.isEmpty, LiveGeraet\.frei else/);
  assert.match(g, /ruhenFalls \{ \$0\.traeger == nil \}/); assert.match(g, /if bild\.window == nil \{ ruhenFalls \{ \$0\.bild\.window == nil \} \}/);
  assert.match(karte, /\.onDisappear \{ geraet\.weg\(ich\) \}/);
  // Nach dem Anhalten darf kein verspätetes Bild mehr auftauchen. Die Bildfläche gehört dem Hauptthread, die Reihenfolge muss stimmen.
  assert.match(g, /LiveStrom\(id: ziel, seit: seit\) \{ \[weak self\] e in[^{}]*?guard let self, self\.versuch == nr else \{ return \}/);
  const strom = teil(karte, 'final class LiveStrom', '// MARK: - Bildfläche');
  assert.doesNotMatch(strom.replace(/\/\/.*/g, ''), /ebene|Task \{/); assert.match(strom, /DispatchQueue\.main\.async \{ MainActor\.assumeIsolated \{ melden\(e\) \} \}/);
});

test('„Stopp“ in der großen Ansicht hält auch die Karte im Chat an', () => {
  assert.match(web, /if \(t === 'stopp'\) \{ gestoppt = true; stoppMerken\(id\); k\.gestoppt\?\.\(karteZu\(id\)\);/);
  assert.match(app, /case "live-stopp":[\s\S]{0,200}?LiveGeraet\.von\(g\)\.stopp\(\) \}\s+antwort\(id, \[:\]\)/);
});

const live = lesen('Live.swift'), extras = lesen('ChatExtras.swift');
const sitzung = readFileSync(new URL('../../homeserver/hausmeister/live.mjs', import.meta.url), 'utf8');

test('Live-Gespräch: Das iPhone meldet sich mit „schirm=1“ und spricht dieselben Nachrichten wie hubai', () => {
  assert.match(live, /URLQueryItem\(name: "schirm", value: "1"\)/); assert.match(server, /schirm=1/);
  assert.match(server, /ws\.senden\(\{ art: 'schirm', schirm \}\)/); assert.match(live, /case "schirm":\s+let neu = LiveSchirm\(j\["schirm"\]\)/);
  for (const art of ['schirm_zu', 'schirm_da']) { assert.ok(sitzung.includes(`n.art === '${art}'`), art); assert.ok(live.includes(`["art": "${art}", "nr": `), art); }
  assert.match(sitzung, /schirm\?\.sieht\(n\.nr, n\.an === true\)/); assert.match(live, /"schirm_da", "nr": nr, "an": da\]/);
});

test('Live-Gespräch: Eine geschlossene Karte kommt nicht verspätet zurück, das Ende räumt sie weg', () => {
  assert.match(live, /if let neu, neu\.nr <= zuNr \{ break \}/);
  assert.match(teil(live, 'func schirmZu()', 'func schirmDa('), /zuNr = s\.nr\s+schirm = nil\s+senden\(/);
  assert.match(teil(live, 'func schirmDa(', 'func ende()'), /guard schirm\?\.nr == nr else \{ return \}/);
  assert.match(live, /func ende\(\) \{\s+guard aktiv else \{ return \}\s+aktiv = false\s+schirm = nil/);
});

test('Live-Gespräch: Hubai darf nur bedienen, was hier wirklich zu sehen ist', () => {
  assert.match(karte, /var imGespraech: Bool \{ live && traeger != nil && \(dran\?\.rang \?\? 0\) > 0 \}/);
  const g = teil(karte, 'struct GespraechsSchirm: View', 'struct GespraechsSchirmGross');
  assert.match(g, /geraet\.imGespraech && \(geraet\.inGross \|\| erkennbar\) && \(schirm\.geraet\.isEmpty \|\| schirm\.geraet == geraet\.ziel\)/);
  assert.match(g, /\.onChange\(of: zuSehen\) \{ da in sieht\(da\) \}\s+\.task \{[\s\S]*?if !Task\.isCancelled \{ sieht\(zuSehen\) \}/);
  // Nach dem Gespräch gehört das Bild wieder dem Chat, auch wenn eine Karte hängen bleibt
  assert.match(extras, /live\.ende\(\); s\.ende\(\); LiveGeraet\.gespraechVorbei\(\)/);
  // Oben wie unten gestartet ist es dieselbe Ansicht, jede neue Karte zählt neu
  assert.equal(extras.match(/schirmKarte\(schirm, hoehe:/g).length, 1);
  assert.equal(extras.match(/\.id\(schirm\.nr\)/g).length, 2);
});
