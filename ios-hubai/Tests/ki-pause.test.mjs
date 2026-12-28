import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lies = (p) => readFileSync(new URL(p, import.meta.url), 'utf8');
const nativ = lies('../Hubai/Nativ.swift'), karte = lies('../Hubai/KiPause.swift'), extras = lies('../Hubai/ChatExtras.swift');
const server = lies('../../homeserver/hausmeister/server.mjs'), pause = lies('../../homeserver/hausmeister/abo-pause.mjs'), schritte = lies('../../homeserver/hausmeister/schritte.mjs');
const teil = (s, von, bis) => { const a = s.indexOf(von), b = s.indexOf(bis, a + 1); assert.ok(a >= 0 && b > a, von); return s.slice(a, b); };
const erneut = teil(nativ, 'func erneut(_ n:', 'private func nachsehen()');

test('Die Karte liest dieselben Felder, die hubai schickt', () => {
  assert.match(pause, /\.\.\.\(anmeldung \? \{ anmeldung:true \} : bis > 0 \? \{ bis \} : \{\}\)/);
  assert.match(nativ, /karte\["bis"\] as\? Double/);
  assert.match(nativ, /karte\["anmeldung"\] as\? Bool/);
  assert.match(server, /if \(job\.teil\) n\.teil = job\.teil;/);
  assert.match(server, /startFehler:true/);
  assert.match(nativ, /n\["teil"\] as\? String/);
  assert.match(nativ, /n\["startFehler"\] as\? Bool/);
});

test('Die andere KI bleibt nur mit Haken, nur bis zur Rückkehrzeit und nie für die leere KI selbst', () => {
  assert.match(server, /a\.bleiben === true && bestaetigt !== letzte\.abo\.von && letzte\.abo\.bis/);
  assert.match(erneut, /if bleiben, karte\.wartet, k != karte\.von \{ daten\["bleiben"\] = true \}/);
  assert.match(karte, /@State private var bleiben = false/);
  assert.match(karte, /if karte\.wartet, !karte\.ziele\.isEmpty \{\s*Toggle\(isOn: \$bleiben\) \{\s*Text\("Bis dahin in diesem Chat bei der anderen KI bleiben"\)/);
  assert.match(karte, /weiter\(karte\.von, false\)/);
  // Eine neue Karte beginnt ohne Haken
  assert.match(nativ, /KiPauseKarte\([\s\S]*?\.id\(karte\.id\)/);
});

test('Die Karte wechselt nie von selbst, und nur die letzte hat Knöpfe', () => {
  assert.doesNotMatch(karte, /onAppear|\.task|\.onChange/);
  assert.match(karte, /if dran \{ wahl\.disabled\(sendet\) \}/);
  assert.match(nativ, /fehlerKarte\(n, dran: n\.id == m\.letzteNachricht\?\.id && !m\.laeuft\)/);
  assert.match(nativ, /if let t = n\.teil \{\s*VStack/);
  assert.match(karte, /ForEach\(karte\.ziele, id: \\\.self\) \{ k in Button\(namen\(k\)\) \{ weiter\(k, bleiben\) \} \}/);
  assert.match(nativ, /anmelden: \{ aktionen\.gehe\(\["b": "kikonten"\]\) \}/);
});

test('Warum es nicht weiterging, steht an der Karte, auch nach dem Nachladen, und rückt ins Bild', () => {
  assert.match(server, /senden\(res, 409, \{ fehler: `Hubai kann voraussichtlich erst ab /);
  assert.match(erneut, /guard HubaiAPI\.ohneAntwort\(error\) else \{\s*UINotification.*\s*erneutGrund\[n\.id\] = error\.localizedDescription\s*erneutLaeuft = false; sendetAktualisieren\(\)\s*frei = true.*\s*await laden\(\)/);
  assert.doesNotMatch(teil(nativ, 'func laden(takt: Bool = false) async', 'static let funklochText'), /erneutGrund/);
  assert.match(nativ, /\.onChange\(of: m\.erneutGrund\) \{ _ in if amEnde \{ leser\.scrollTo\("ende", anchor: \.bottom\) \} \}/);
  assert.match(teil(nativ, 'func wechseln(_ neu:', 'func laden(takt: Bool = false) async'), /erneutGrund = \[:\]/);
  assert.match(erneut, /else if n\.startFehler, let lauf = n\.laufId \{ daten\["startFehler"\] = lauf \}/);
});

test('Ohne klare Antwort sieht die App selbst nach und sendet nie von selbst noch einmal', () => {
  assert.equal(erneut.match(/HubaiAPI\.post/g).length, 1);
  const nachsehen = teil(nativ, 'private func nachsehen()', 'var ohneReaktion');
  assert.doesNotMatch(nachsehen, /HubaiAPI\.post/);
  // Bei identischem oder zurückgestelltem Datum darf der Stand vor dem Tipp nie als Bestätigung dienen.
  assert.doesNotMatch(nachsehen, /Date\(|geladenUm/);
  assert.match(nachsehen, /abruf \+= 1[^\n]*\n\s*let vorher = abruf/);
  assert.match(nachsehen, /let frist = ContinuousClock\.now\.advanced\(by: \.seconds\(15\)\)/);
  assert.match(nachsehen, /geladenerAbruf <= vorher && ContinuousClock\.now < frist/);
  assert.match(nachsehen, /return gen == generation && geladenerAbruf > vorher/);
  const laden = teil(nativ, 'func laden(takt: Bool = false) async', 'func aeltereLaden');
  assert.equal(laden.match(/geladenerAbruf = nummer/g)?.length, 2, 'voller und unveränderter Stand');
  const freigabe = teil(nativ, 'func freigabe(_ f: ChatFreigabe, ja: Bool)', 'func melden(');
  assert.match(freigabe, /if !offen \{ await laden\(\) \}\s*else if await nachsehen\(\) \{ offen = false;/);
  assert.doesNotMatch(teil(nativ, 'private func unklaresKlaeren()', 'var ohneReaktion'), /HubaiAPI|erneut\(|freigabe\(/);
  assert.match(nativ, /\[502, 503, 504\]\.contains\(e\.code\) && e\.userInfo\[SendeFehler\.satzSchluessel\] as\? Bool != true/);
});

test('Im Chat heißt die KI Hubai, auch in Meldungen vom Server', () => {
  assert.match(nativ, /\\b\(Claude\|ChatGPT\|Gemini\)\\b/);
  assert.match(karte, /Text\(ChatText\.ohneFirma\(text\)\)/);
  assert.match(nativ, /Label\(ChatText\.ohneFirma\(n\.text\)/);
});

test('Gerade dran ist, was noch offen ist, sonst der letzte Schritt', () => {
  assert.match(schritte, /\.\.\.\(offen \? \{ offen: true \} : \{\}\)/);
  assert.match(nativ, /offen: s\["offen"\] as\? Bool \?\? false/);
  assert.match(nativ, /var letzteMeldung: ChatSchritt\? \{ last\(where: \{ \$0\.offen \}\) \?\? last \}/);
  assert.match(nativ, /var arbeitet: Bool \{ offen && !wartet \}/);
  assert.match(nativ, /var aktuell: ChatSchritt\? \{\s+if let aktiv = last\(where: \\.arbeitet\) \{ return aktiv \}\s+guard let schritt = last, !schritt\.wartet else \{ return nil \}\s+return schritt/);
  assert.match(nativ, /let jetzt = laufend && !s\.wartet && \(mehrere \? s\.offen : i == schritte\.count - 1\)/);
  assert.match(nativ, /Text\(jetzt && !s\.jetzt\.isEmpty \? s\.jetzt : s\.verlaufsText\)/);
  assert.match(nativ, /var hatWeitere: Bool \{ schritte\.count > 1 \|\| schritte\.last\?\.wartet == true \}/);
  assert.match(extras, /let schritte = ChatSchritt\.liste\(x\["schritte"\]\)[^]*schritt: schritte\.aktuell\?\.text \?\? ""/);
  assert.match(extras, /l\.stand\.wartend \? "" : l\.schritt/);
  assert.match(extras, /m\.arbeitsPause \?\? m\.schritte\.aktuell\?\.jetzt/);
});

test('„Nochmal senden“ steht nur an einer liegen gebliebenen Nachricht, nie nach einem Live-Gespräch', () => {
  // Der Server sucht rückwärts nach der letzten Frage und lässt Mitgeschriebenes aus. Dahinter läge ein alter Auftrag.
  assert.match(server, /live: true/);
  assert.match(nativ, /imGespraech: n\["live"\] as\? Bool \?\? false/);
  assert.match(nativ, /if let n = m\.ohneReaktion, !m\.freigaben\.contains\(where: \\\.zeigen\) \{\s*VStack\(alignment: \.trailing, spacing: 6\) \{ nochmalKnopf\(n, "Nochmal senden"\) \}/);
  assert.match(erneut, /letzteNachricht == n, !n\.imGespraech else \{ return \}/);
  // Wann genau, führt chat-modell.test.mjs vor.
  assert.match(teil(nativ, 'var ohneReaktion', 'func kiSetzen('), /guard geladen, !istNeu, !imProjekt, !laeuft, let n = nachrichten\.last\(where: \{ !\$0\.geteilt \}\), n\.wer == "du", n\.sende == nil, !n\.imGespraech,[^{}]*> 15_000 else \{ return nil \}/);
});
