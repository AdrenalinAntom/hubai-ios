// Rückfragen aus Mitteilung und Widget (8fcd898e4e): Server, App, Mitteilungs-Erweiterung und Widget müssen dasselbe meinen.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { offeneFragen, frageFuerPush } from '../../homeserver/hausmeister/offene-fragen.mjs';
import { fehlerArt } from '../../homeserver/hausmeister/zentrale-lib/neu-fragen.js';

const lies = p => readFileSync(new URL('../' + p, import.meta.url), 'utf8');
const frage = lies('Gemeinsam/Frage.swift'), push = lies('HubaiPush/FrageMitteilung.swift'), dienst = lies('HubaiPush/NotificationService.swift');
const versand = lies('Hubai/FrageVersand.swift'), app = lies('Hubai/HubaiApp.swift'), widget = lies('HubaiWidgets/Fragen.swift');
const daten = lies('HubaiWidgets/Daten.swift'), intents = lies('HubaiWidgets/Intents.swift'), projekt = lies('project.yml');
const server = readFileSync(new URL('../../homeserver/hausmeister/server.mjs', import.meta.url), 'utf8');
const zahl = r => Number(frage.match(r)?.[1]);

test('Was hubai freigibt, nimmt das iPhone vollständig an', () => {
  const lang = 'ä'.repeat(38), chat = (text) => ({ chats: [{ id: 'c1', titel: 'Urlaub', nachrichten: [{ wer: 'du', text: 'Hallo', zeit: 1 }, { wer: 'claude', text, zeit: 2 }] }] });
  const f = frageFuerPush(chat(`${'Der Garten wird schön. '.repeat(12)}[[frage:${'Welches Beet magst du? '.repeat(7).trim()}|A${lang}|B${lang}|C${lang}|D${lang}|eigen:Anders]]`));
  assert.ok(f, 'größte erlaubte Frage');
  assert.match(f.k, /^[ckmt]-[0-9a-f]{16}$/); assert.match(f.v, /^[0-9a-f]{12}$/);
  assert.ok(f.text.length <= zahl(/text\.count <= (\d+)/) && f.dazu.length <= zahl(/\(dazu \?\? ""\)\.count <= (\d+)/));
  assert.ok(f.optionen.length <= zahl(/o\.count <= (\d+)/) && f.optionen.every(o => o.length <= zahl(/\$0\.count > (\d+)/)));
  assert.deepEqual(Object.keys(f).sort(), ['dazu', 'frei', 'k', 'optionen', 'text', 'v']);
  assert.equal(offeneFragen(chat('[[frage:Passt?|Ja|Nein]]')).fragen[0].kennung.length, 18);
});

test('Jeder Antwortknopf verlangt das entsperrte iPhone, Wortlaut nur bei „Wenn entsperrt“', () => {
  const knoepfe = push.match(/UN(?:TextInput)?NotificationAction\([\s\S]*?options: \[[^\]]*\]/g);
  assert.equal(knoepfe.length, 2);
  for (const k of knoepfe) assert.match(k, /options: \[\.authenticationRequired\]$/);
  assert.match(intents.split('struct FrageAntwortIntent')[1].split('func perform')[0], /authenticationPolicy: IntentAuthenticationPolicy = \.requiresLocalDeviceAuthentication/);
  for (const teil of ['einsetzen', 'wortlaut']) {
    const f = push.split('static func ' + teil + '(')[1].split('\n    }')[0];
    assert.ok(f.indexOf('whenAuthenticated') > 0 && f.indexOf('whenAuthenticated') < f.search(/c\.body =/), teil);
  }
  assert.doesNotMatch(push, /c\.title =/); // Der Titel wird zum Absender und bleibt neutral.
  // Bekommt Siri nie zu sehen
  assert.match(dienst, /content: privat \? nil : c\.body/); assert.match(dienst, /if !privat \{ i\.donate/);
});

test('Antwort und Aufräumen sprechen dieselben Felder wie hubai', () => {
  for (const [q, weg] of [[versand, 'mitteilung'], [daten, 'widget']]) assert.match(q, new RegExp('"frage-antworten", [a-z]+\\.daten\\(weg: "' + weg + '"\\)'));
  assert.match(server, /\['app', 'mitteilung', 'widget'\]/);
  assert.match(app, /info\["erledigt"\] as\? \[String\]/); assert.match(app, /info\["zahl"\] as\? Int/);
  assert.match(versand, /ids\.contains\(\$0\["id"\] as\? String/);
  const m = readFileSync(new URL('../../homeserver/hausmeister/mitteilungen.mjs', import.meta.url), 'utf8');
  assert.match(versand, /threadIdentifier == "fragen" \|\| \$0\.userInfo\["frage"\] != nil/); assert.match(m, /'thread-id': n \? 'fragen' : m\.art/);
  assert.match(versand, /post\("mitteilungen", \[:\]\)[\s\S]*\["erledigt"\] != nil/); assert.match(m, /m\.erledigt = Date\.now\(\)/);
  assert.match(m, /stillWeg = \(s, g, ids, zahl\) => apnsEins\(s, g, \{ aps: \{ 'content-available': 1 \}, erledigt: ids, zahl \}/); assert.match(m, /stillWeg\(s, g, ids, zahlDraussen\(\)\)/); assert.match(m, /wortlaut: \{ titel: m\.titel, text:/);
  assert.match(dienst, /userInfo\["wortlaut"\] as\? \[String: Any\]/);
  assert.match(projekt, /UIBackgroundModes: \[[^\]]*remote-notification/); assert.match(projekt, /sources: \[HubaiPush, Gemeinsam\/Frage\.swift\]/);
});

test('Fehler des Servers bedeuten in App und Web dasselbe', () => {
  const arten = Object.fromEntries([...frage.split('case 409:')[1].split('case 408')[0].matchAll(/case ((?:"[a-z_]+"(?:, )?)+): self = \.(\w+)/g)].flatMap(([, l, ziel]) => l.split(', ').map(a => [JSON.parse(a), ziel])));
  for (const [art, ziel] of [['unklar', 'unklar'], ['in_arbeit', 'unklar'], ['nicht_offen', 'erledigt'], ['veraltet', 'geaendert'], ['auswahl', 'geaendert']]) {
    assert.equal(arten[art], ziel, art);
    assert.equal(fehlerArt({ status: 409, art }) === 'nochmal', ziel === 'unklar', art);
  }
  assert.equal(arten.original, undefined); // Standard: im Gespräch
  assert.match(frage, /case 404: self = \.gespraech/); assert.equal(fehlerArt({ status: 404 }), 'original');
});

test('Widget: Knöpfe nur vollständig und nie direkt nach einem Tipp', () => {
  const ansicht = widget.split('struct FragenAnsicht: View {')[1].split('\n}')[0];
  assert.match(ansicht, /if let r = e\.ruhe \{ rueckmeldung\(r\) \}/);
  assert.doesNotMatch(ansicht.split('func rueckmeldung')[1].split('\n    }')[0], /Button|Link/);
  const knoepfe = ansicht.split('func mitKnoepfen')[1].split('\n    }')[0];
  assert.doesNotMatch(knoepfe, /lineLimit/); assert.match(knoepfe, /a\.text[\s\S]*fixedSize[\s\S]*a\.dazu[\s\S]*fixedSize/);
  assert.match(daten, /guard direkt == true, optionen\?\.isEmpty == false/);
  // Rückmeldung: vor dem Abruf gelesen, ab der Anzeige gezählt, nur über derselben Frage
  const zeit = widget.split('func timeline(')[1].split('\n    }')[0];
  assert.ok(zeit.indexOf('FragenMeldung.lesen') < zeit.indexOf('Hubai.laden()')); assert.match(zeit, /date: m\.ruheBis\(jetzt\)/);
  assert.match(widget, /liste\?\.first\?\.k == m\.k/);
  // Ein weiterer Tipp zählt nicht, solange gesendet wird oder genau diese Fassung abgeschlossen ist. Eine neue Fassung schon.
  assert.match(daten, /\(m\.stand == \.unterwegs && m\.frisch\(Date\(\)\)\) \|\| \(m\.danach == nil && m\.k == a\.k && m\.v == a\.v\)/);
  assert.match(widget, /"hubai:\/\/fragen"/);
  assert.match(readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/hubai-app.js', import.meta.url), 'utf8'), /art === 'fragen'\) return kurzbefehl\('start'/);
});
