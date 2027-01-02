// Doppelte Diktate: Nach einer Sprechpause meldet das iPhone denselben Text manchmal noch einmal, leicht verbessert.
// Ist der Text wortgleich und hört hubai ihn am Ton nur einmal, bleibt einer. Hört es beide oder antwortet es nicht, bleibt alles stehen.
// Ist er nur ähnlich, bleibt immer beides: Das kann auch ein zweiter Auftrag sein. Erfundene Texte.
import test from 'node:test';
import assert from 'node:assert/strict';
import { Erkennung, block, lies } from './diktat-modell.mjs';
import { swiftLauf } from './uebersetzen.mjs';
const app = lies('Hubai/HubaiApp.swift');
const A = 'Und ja der Gartenzaun ist auch der gleiche nur halt jetzt ein bisschen anders aber wir haben ja extra ne richtig dicke Platte';
const V = 'Und ja, der Garten am Zaun ist auch der gleiche. Nur halt jetzt ein bisschen anders, aber wir haben ja extra ne richtig dicke Platte';
const L = 'Wenn ich nachher nach Hause komme dann mach bitte gleich das Licht im ', B = 'Sende bitte den fertigen Bericht heute nach der Besprechung noch an das ganze Team';
const rechts = 'Gehe bitte ein Feld nach rechts', kurz = 'Bitte heute die blaue Datei öffnen', dazu = ' und dann schauen wir weiter';
const proben = []; // [Name, Meldungen [Text, Beginn, Ende], Fassung von hubai, Endtext, Sekunden Sprache ohne Wort bei hubai]
const p = (name, meldungen, hubai, soll, ohne = 0) => proben.push([name, meldungen, hubai, soll, ohne]);
// Eine Wiederholung: hubai hört es einmal, ohne hubai und bei zwei gehörten Sätzen bleibt beides
const einmal = (name, a, b, hubai = b) => {
  const m = [[a, 0.2, 2], [b, 4.5, 8.3]];
  p(name + ' · hubai einmal', m, hubai, b); p(name + ' · hubai zweimal', m, a + ' ' + b, `${a} ${b}`); p(name + ' · ohne hubai', m, null, `${a} ${b}`);
};
const aehnlich = (name, a, b, hubai = b) => {
  const m = [[a, 0.2, 2], [b, 4.5, 8.3]];
  for (const [wie, h] of [['einmal', hubai], ['hört den ersten', a], ['zweimal', a + ' ' + b], ['antwortet nicht', null]]) p(`${name} · hubai ${wie}`, m, h, `${a} ${b}`);
};
aehnlich('Verbessert nach der Pause', A, V);
aehnlich('Mit Fortsetzung', A, V + dazu);
einmal('Gleicher Wortlaut', kurz, kurz);
einmal('Gleich bis auf den letzten Punkt', A, A + '.');
aehnlich('Erster Buchstabe anders', A, A.replace('Und', 'und'));
aehnlich('Satzzeichen mittendrin anders', A, A.replace('gleiche nur', 'gleiche. Nur'));
einmal('hubai setzt andere Satzzeichen', kurz, kurz, 'Bitte heute, die blaue Datei öffnen!');
aehnlich('Kurz mit langer Fortsetzung', kurz, `${kurz}. ${A}`);
// Codex' Gegenproben: ähnlich, aber vielleicht zwei Aufträge
aehnlich('Bad und Flur', L + 'Bad an', L + 'Flur an');
aehnlich('Wohnzimmer und Schlafzimmer', L + 'Wohnzimmer einschalten', L + 'Schlafzimmer einschalten');
aehnlich('Ein und aus', L + 'Bad einschalten', L + 'Bad ausschalten');
aehnlich('Paul und Paula', 'Bitte schicke diese Nachricht an Paul', 'Bitte schicke diese Nachricht an Paula');
aehnlich('Stopp sofort', 'Stopp sofort. ' + B, 'Ja. ' + B);
aehnlich('Rot und Blau', B + ' Rot', B + ' Blau');
aehnlich('Noch wird nicht', B, B.replace('noch', 'nicht'));
aehnlich('Zahl', L + 'Bad um sechs an', L + 'Bad um sieben an');
// Im Zweifel bleibt beides
const beide = (name, a, b, hubai, ohne) => p(name, [[a, 0.2, 2], [b, 4.5, 8.3]], hubai, `${a} ${b}`, ohne);
const bad = L + 'Bad an', flur = L + 'Flur an';
beide('Gleicher Satz zweimal gesprochen, hubai lässt einen aus', bad, bad, bad, 1.3);
beide('Knapp über der Grenze', bad, bad, bad, 0.31);
beide('Ohne Wort unbekannt', bad, bad, bad, null);
p('Kleine Messungenauigkeit', [[bad, 0.2, 2], [bad, 4.5, 8]], bad, bad, 0.3);
beide('Der zweite stark anders verstanden', bad, bad, bad + ' wenn er nach Hause kam dann macht er gleich das Licht');
beide('hubai hört danach noch etwas', bad, bad, bad + ' oder');
beide('hubai hört zweimal im Satz', rechts, rechts, 'Gehe bitte zweimal ein Feld nach rechts.');
beide('hubai hört ein Wort anders', A, A, A.replace('dicke', 'dichte'));
beide('hubai fehlt ein Wort', bad, bad, bad.replace('gleich ', ''));
beide('hubai schreibt ein anderes Zeichen', 'Gib bitte heute genau 15 % Rabatt', 'Gib bitte heute genau 15 % Rabatt', 'Gib bitte heute genau 15 € Rabatt');
// Groß und Klein und Satzzeichen ändern den Sinn
aehnlich('Milliwatt und Megawatt', 'Stell bitte die Leistung auf 10 mW ein', 'Stell bitte die Leistung auf 10 MW ein');
aehnlich('Dateiname', 'Öffne bitte für mich die Datei README.md jetzt', 'Öffne bitte für mich die Datei readme.md jetzt');
for (const [a, b] of [['mW für den Test einstellen und dann warten', 'MW für den Test einstellen und dann warten'], ['mbar für den Test einstellen und dann warten', 'Mbar für den Test einstellen und dann warten'], ['Makefile bitte heute noch für das Team öffnen', 'makefile bitte heute noch für das Team öffnen'], ['Test.txt bitte heute noch an das Team schicken', 'test.txt bitte heute noch an das Team schicken']])
  for (const [x, y] of [[a, b], [b, a]]) { aehnlich('Am Anfang ' + x.split(' ')[0], x, y); p(`Nach der Pause ${x.split(' ')[0]}`, [['Stell bitte die Leistung auf 10', 0.2, 2], [x, 3, 5], [y, 6, 9]], 'Stell bitte die Leistung auf 10 ' + y, `Stell bitte die Leistung auf 10 ${x} ${y}`); }
aehnlich('Frage und Auftrag', 'Du schickst die Mail heute noch ab?', 'Du schickst die Mail heute noch ab!');
aehnlich('Frage und Aussage', 'Du schickst die Mail heute noch ab?', 'Du schickst die Mail heute noch ab.');
aehnlich('n und n Fakultät', 'Bitte rechne für mich heute mal n', 'Bitte rechne für mich heute mal n!');
aehnlich('Warte nicht, abschicken', 'Bitte warte, nicht abschicken. Ich prüfe noch.', 'Bitte warte nicht. Abschicken! Ich prüfe noch.');
aehnlich('Fakultät', 'Bitte rechne für mich heute 5! plus 2 aus', 'Bitte rechne für mich heute 5 plus 2 aus');
aehnlich('Fakultät am Ende', 'Bitte rechne für mich heute mal 5!', 'Bitte rechne für mich heute mal 5');
// Drei Züge, zweimal derselbe
const vorsatz = 'Ich mache genau drei Züge', links = 'Gehe bitte ein Feld nach links', zuege = [[vorsatz, 0.2, 2], [rechts, 3, 5], [rechts, 6, 8], [links, 9, 11]];
for (const [wie, h] of [['zweimal rechts', `${vorsatz}. ${rechts}. ${rechts}. Dann links.`], ['zweimal kurz', `${vorsatz}. ${rechts}. Dann rechts. Dann links.`], ['einmal rechts, dann links', `${vorsatz}. ${rechts}. Dann links.`],
  ['den zweiten undeutlich', `${vorsatz}. ${rechts}. Gehe bitte ein Fell nach echt. ${links}.`], ['alle', zuege.map(z => z[0]).join(' ')]])
  p(`Drei Züge, hubai hört ${wie}`, zuege, h, zuege.map(z => z[0]).join(' '));
beide('hubai hörte das Wort aus dem ersten Satz', L + 'Bad an', L + 'Flur an', L + 'Bad an');
const sinn = 'Bitte heute das Fenster nicht öffnen und die Tür öffnen', getauscht = 'Bitte heute das Fenster öffnen und die Tür nicht öffnen';
const licht = (a, b) => `Bitte mache das Licht heute im ${a} an und im ${b} aus`, grad = z => `Draußen sind es heute früh ${z} Grad`, paul = 'Bitte schicke diese Nachricht an';
aehnlich('Fenster und Tür', sinn, getauscht);
aehnlich('Räume getauscht', licht('Bad', 'Flur'), licht('Flur', 'Bad'));
aehnlich('Minus', grad('15'), grad('-15'));
beide('Minus, hubai schreibt es aus', grad('15'), grad('-15'), grad('minus 15'));
beide('Fenster und Tür, hubai hört den ersten', sinn, getauscht, sinn);
beide('Räume getauscht, hubai hört den ersten', licht('Bad', 'Flur'), licht('Flur', 'Bad'), licht('Bad', 'Flur'));
beide('Minus, hubai hört den ersten', grad('-15'), grad('15'), grad('-15'));
beide('Paul und Paula, hubai bricht ab', paul + ' Paul', paul + ' Paula', paul);
beide('Am Unterschied fehlt das Wort', L + 'Bad einschalten', L + 'Flur einschalten', L + 'einschalten');
beide('Am Unterschied steht ein drittes Wort', L + 'Bad einschalten', L + 'Flur einschalten', L + 'Keller einschalten');
beide('Das letzte Wort fehlt', A, V, V.replace(' Platte', ''));
beide('Der zweite ist am Ende kürzer, hubai hört mehr', B + ' schnell', B, B + ' Karl');
beide('Vorn abgeschnitten, das Ende des ersten ist noch da', licht('Bad', 'Flur'), licht('Flur', 'Bad'), 'aus ' + licht('Flur', 'Bad'));
p('Vorn abgeschnitten nach einem Satz davor', [['Hallo zusammen hier kommt etwas Neues', 0.2, 1], [bad, 2, 3], [flur, 5, 9]], `Hallo zusammen hier kommt etwas Neues an ${flur}`, `Hallo zusammen hier kommt etwas Neues ${bad} ${flur}`);
aehnlich('Ein Wort mehr', B + ' um acht', B + ' um acht ab');
aehnlich('Ein Name mehr', paul + ' Paul', paul + ' Paul und Paula');
beide('Das Wort mehr fehlt', B + ' um acht', B + ' um acht ab und danke', B + ' um acht und danke');
beide('Der Name mehr ist anders', paul + ' Paul', paul + ' Paul und Paula sowie Max', paul + ' Paul und Paul sowie Max');
for (const [x, y] of [['− 15', '15'], ['- 15', '15'], ['1.250', '1,250'], ['1,5', '15'], ['8:30', '830'],
  ['15 %', '15 €'], ['15 €', '15 $'], ['5+3', '5*3'], ['1-2', '1 2'], ['a.txt', 'a_txt'], ['‑15', '15'], ['‒15', '15'], ['2^3', '2 3']]) {
  beide(`Zahl zeichengenau: ${x}, hubai hört den ersten`, grad(x), grad(y), grad(x));
  beide(`Zahl zeichengenau: ${y}, hubai hört den ersten`, grad(y), grad(x), grad(y));
}
aehnlich('Minus mit Leerzeichen', grad('15'), grad('− 15'));
for (const [x, y] of [['Bitte stelle den Wecker für morgen früh um acht', ' ab'], ['Bitte schicke den Bericht von gestern Abend an Paul', ' und Paula']])
  p(`Zusatz${y}, hubai hört den ersten und Danke`, [[x, 0.2, 3], [x + y, 4.5, 8], ['Danke', 9.5, 10]], x + ' Danke', `${x} ${x}${y} Danke`);
beide('Zusatz aus, danke', 'Bitte schalte das Licht im Bad heute Abend', 'Bitte schalte das Licht im Bad heute Abend aus, danke', 'Bitte schalte das Licht im Bad heute Abend an, danke');
p('A A B B', [[A, 0.2, 2], [A, 3, 5], [kurz, 6, 7], [kurz, 8, 9]], `${A} ${kurz} ${kurz}`, `${A} ${A} ${kurz} ${kurz}`);
beide('hubai fehlt eine Verneinung', sinn, sinn, sinn.replace('nicht ', ''));
beide('hubai hat eine Verneinung mehr', B, B, B.replace('noch', 'noch nicht'));
beide('hubai hört nur die Hälfte', A, V, V.slice(0, 60));
beide('Beide Sätze gehört, der erste anders verstanden', A, V, 'Und dann war hier noch der Gärtner mit seinem großen alten Rasenmäher und einer Schaufel ' + V);
beide('Zu kurz zum Vergleichen', 'Gehe ein Feld weiter', 'Gehe ein Feld weiter', 'Gehe ein Feld weiter');
beide('Zwei verschiedene Sätze', A, 'Morgen fahren wir mit dem Zug an die Ostsee', 'Morgen fahren wir mit dem Zug an die Ostsee');
// Drumherum bleibt alles stehen
const davor = 'Hallo zusammen hier kommt etwas Neues';
p('Ein Satz davor bleibt', [[davor, 0.2, 1], [A, 2, 3], [A, 5, 9]], `${davor} ${A}`, `${davor} ${A}`);
p('Ganzer Text mit dem Satz davor', [[davor, 0.2, 1], [A, 2, 3], [`${davor} ${A}`, 5, 9]], `${davor} ${A}`, `${davor} ${A}`);
p('Ein Satz danach bleibt', [[A, 0.2, 2], [A, 3, 9], [davor, 11, 13]], `${A} ${davor}`, `${A} ${davor}`);
p('Die Wiederholung wächst Wort für Wort', [[A, 0.2, 2], ...A.split(' ').map((_, i, l) => [l.slice(0, i + 1).join(' '), 3, 3.5 + i * 0.3])], A, A);
p('Dreimal gemeldet bleibt stehen', [[A, 0.2, 2], [A, 3, 5], [A + '.', 6, 9]], A, `${A} ${A} ${A}.`);

// Codex' Gegenproben aus 120 bis 122: überall wie vor dieser Änderung, ohne hubai, mit der zweiten und mit der ganzen Fassung
const wieBisher = { 'Stopp mit Punkt': ['Stopp Bitte die Datei öffnen. Danke', , 'Stopp Bitte die Datei öffnen Danke'], 'Minusgrade': [, 'Draußen sind es 15 Grad Danke', ],
  'Licht an und aus': Array(3).fill('Bitte nicht das Licht ausschalten, sondern anschalten') };
for (const [name, meldungen, eine, ganz] of [
  ['Stopp mit Punkt',[['Stopp',.1,.5],['Bitte die Datei öffnen',.55,3],['Bitte die Datei öffnen.',.49,3],['Danke',4,6]],'Bitte die Datei öffnen. Danke','Stopp Bitte die Datei öffnen Danke'],
  ['Teilweise Überdeckung',[['Stopp bitte',.1,.7],['Datei öffnen',.8,1.4],['Danke',2,3],['Bitte die Datei öffnen',.1,1.2]],'Bitte die Datei öffnen Danke','Stopp bitte Datei öffnen Danke'],
  ['Bezug der Verneinung',[['Fenster nicht öffnen Tür öffnen',.2,3],['Danke',4,6],['Tür nicht öffnen Fenster öffnen',.2,3]],'Tür nicht öffnen Fenster öffnen Danke','Fenster nicht öffnen Tür öffnen Danke'],
  ['Minusgrade',[['Draußen sind es -15 Grad',.2,3],['Danke',4,6],['Draußen sind es 15 Grad',.2,3]],'Draußen sind es 15 Grad Danke','Draußen sind es -15 Grad Danke'],
  ['Anderes Zeitfenster',[['Fenster nicht öffnen',.2,3],['Tür schließen',4,6],['Fenster öffnen Tür schließen',7,10],['Fenster öffnen Tür schließen',.2,6]],'Fenster öffnen Tür schließen','Fenster nicht öffnen Tür schließen Fenster öffnen Tür schließen'],
  ['Stopp bitte warten',[['Stopp bitte warten',.1,.9],['Tür schließen',1,1.6],['Bitte warten Tür schließen',2,2.9],['Bitte warten Tür schließen',.1,1.6]],'Bitte warten Tür schließen','Stopp bitte warten Tür schließen Bitte warten Tür schließen'],
  ['Nein und Ja',[['Nein',.1,.8],['Danke',2,3],['Ja',.3,.44]],'Ja Danke','Nein Danke'],
  ['Licht an und aus',[['Bitte nicht das Licht anschalten',.2,3],['Danke',4,6],['Bitte nicht das Licht ausschalten, sondern anschalten',.2,3]],'Bitte nicht das Licht ausschalten, sondern anschalten','Bitte nicht das Licht anschalten Danke'],
  ['Wasser mit Eis',[['Bitte bestelle morgen für alle Kinder Wasser mit Eis',.2,5],['Bitte bestelle morgen für alle Kinder Wassereis',6,11]],'Bitte bestelle morgen für alle Kinder Wassereis','Bitte bestelle morgen für alle Kinder Wasser mit Eis Bitte bestelle morgen für alle Kinder Wassereis']
]) [null, eine, ganz].forEach((h, i) => p(`${name} · ${['ohne hubai', 'hubai einmal', 'hubai ganz'][i]}`, meldungen, h, wieBisher[name]?.[i] ?? wieBisher[name]?.[0] ?? ganz));

const rechnen = ([, meldungen, hubai, , ohne], frueh) => {
  let text = ''; const e = new Erkennung(t => { text = t; });
  e.ton.push('Ton');
  if (frueh) { e.iphone(...meldungen[0]); e.stopp(); e.hubai(0, hubai, ohne); for (const m of meldungen.slice(1)) e.iphone(...m); e.abschliessen(); }
  else { for (const m of meldungen) e.iphone(...m); e.stopp(); e.abschliessen(); e.hubai(0, hubai, ohne); }
  return text;
};
for (const probe of proben) test('Doppeltes Diktat · ' + probe[0], () => {
  assert.equal(rechnen(probe), probe[3]);
  assert.equal(rechnen(probe, true), probe[3], 'auch wenn hubai vor dem letzten Text vom iPhone antwortet');
});
test('Die App merkt sich die einfache Fassung bei jedem Text vom iPhone und nutzt sie nur für denselben Abschnitt', () => {
  const auftrag = block(app, 'private func neueAufgabe()');
  assert.match(auftrag, /self\.roh\[nr\] = neu\s+self\.einfach\[nr\] = diktat\.einfach/);
  assert.match(auftrag, /self\.teilEinfach = diktat\.einfach[\s\S]+self\.roh\[nr\] = self\.teilText\s+self\.einfach\[nr\] = self\.teilEinfach/);
  assert.match(block(app, 'private func hubaiFragen('), /ohne = antwort\?\.ohneWort/);
  assert.match(block(app, 'private func hubaiAntwort('), /ohneWort\[nr\] = ohne\s+vorschlaege\[nr\] = t/);
  assert.match(lies('Hubai/Nativ.swift'), /j\["ohneWort"\] as\? NSNumber/);
  assert.match(block(app, 'private func abschnittAbgeben()'), /roh\.append\(t\)\s+einfach\[roh\.count - 1\] = teilEinfach\s+teilEinfach = nil/);
  assert.match(block(app, 'private func abgleichen(_ nr'), /if !pauseBeendet, !passt, let e = einfach\[nr\], DiktatAbschnitt\.nurEinmal\(t, einfach: e, ohneWort: ohneWort\[nr\]\) \{ genau\[nr\] = e \}/);
});
const r = swiftLauf({ 'p.json': JSON.stringify(proben.map(x => ({ m: x[1].map(([text, ab, bis]) => ({ text, ab, bis })), hubai: x[2], ohne: x[4] }))), 'probe.swift': `import Foundation
${block(app, 'private struct DiktatAbschnitt')}
struct M: Decodable { let text: String; let ab, bis: Double }
struct P: Decodable { let m: [M]; let hubai: String?; let ohne: Double? }
@main struct Lauf { static func main() throws {
 for p in try JSONDecoder().decode([P].self, from: Data(contentsOf: URL(fileURLWithPath: "p.json"))) {
  var a = DiktatAbschnitt(); a.mitVergleich = true; var t = ""
  for m in p.m { t = a.uebernehmen(m.text, ab: m.ab, bis: m.bis) }
  if let h = p.hubai { if DiktatAbschnitt.vollstaendig(h, fuer: t) { t = h } else if let e = a.einfach, DiktatAbschnitt.nurEinmal(h, einfach: e, ohneWort: p.ohne) { t = e } }
  print(t) } } }` });
test('Doppeltes Diktat: Der Swift-Code rechnet wie das Modell', t => {
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-3000));
  assert.deepEqual(r.aus.trim().split('\n'), proben.map(x => x[3]));
});
