// Auftritt neuer Nachrichten und Farben der eigenen Blase. Quelltext und Modell, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const lesen = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const swift = lesen('Nativ'), inhalt = lesen('ChatInhalt'), bewegung = lesen('Bewegung');
const block = (text, von) => {
  const a = text.indexOf(von);
  assert.ok(a >= 0, von);
  for (let i = text.indexOf('{', a), t = 0; i < text.length; i++) {
    if (text[i] === '{') t++;
    if (text[i] === '}' && !--t) return text.slice(a, i + 1);
  }
};
const modell = block(swift, 'final class ChatModell:');

// Modell von frischeErkennen und FrischeAntworten, unten gegen die Quelle geprüft.
function chat() {
  const z = { nachrichten: [], geladen: false, entwurf: '', frisch: new Set(), live: false };
  const lesbar = t => t.trim() !== '';
  z.senden = k => { z.frisch.add('lokal-' + k); z.live = false; z.nachrichten.push({ id: 'lokal-' + k, wer: 'du', sende: true, kennung: k }); };
  z.laden = (neu, e = '') => {
    const alt = z.nachrichten.filter(n => !n.sende);
    const dazu = neu.length > alt.length && alt.every((n, i) => n.id === neu[i].id) ? neu.slice(alt.length) : [];
    const antworten = dazu.filter(n => n.wer === 'claude');
    if (z.geladen && !z.live) for (const n of antworten) z.frisch.add(n.id);
    if (antworten.length) z.live = false;
    if (!lesbar(e)) z.frisch.delete('live');
    else { if (z.geladen && !lesbar(z.entwurf)) z.frisch.add('live'); z.live = true; }
    const da = new Set(neu.map(n => n.kennung).filter(Boolean));
    z.nachrichten = [...neu, ...z.nachrichten.filter(n => n.sende && !da.has(n.kennung))];
    z.entwurf = e; z.geladen = true;
  };
  z.wechseln = () => { z.frisch = new Set(); z.live = false; z.nachrichten = []; z.entwurf = ''; z.geladen = false; };
  z.zeigen = id => { const neu = z.frisch.has(id); z.frisch.delete(id); return neu; };
  return z;
}
const du = (i, kennung) => ({ id: i + '-1', wer: 'du', kennung }), ki = i => ({ id: i + '-1', wer: 'claude' });

test('Erste Ladung und Chatwechsel stehen sofort, eine neue Antwort kommt genau einmal weich', () => {
  const z = chat();
  z.laden([du(0), ki(1)]);
  assert.equal(z.frisch.size, 0);
  z.laden([du(0), ki(1), du(2), ki(3)]);
  assert.deepEqual([...z.frisch], ['3-1'], 'fremde eigene Nachricht zählt nicht');
  assert.equal(z.zeigen('3-1'), true);
  assert.equal(z.zeigen('3-1'), false, 'beim Zurückscrollen verbraucht');
  z.laden([du(0), ki(1), du(2), ki(3)]);
  assert.equal(z.frisch.size, 0);
  z.wechseln();
  z.laden([du(0), ki(1), du(2), ki(3), ki(4)]);
  assert.equal(z.frisch.size, 0, 'A → B → A lädt neu');
});

test('Eigene Blase kommt beim Senden, ihre bestätigte Fassung steht still', () => {
  const z = chat();
  z.laden([ki(0)]);
  z.senden('K');
  assert.equal(z.zeigen('lokal-K'), true);
  z.laden([ki(0), du(1, 'K')]);
  assert.deepEqual(z.nachrichten.map(n => n.id), ['0-1', '1-1']);
  assert.equal(z.zeigen('1-1'), false);
  assert.equal(z.zeigen('lokal-K'), false);
});

test('War der Text live zu lesen, steht die fertige Antwort sofort da, auch nach einer Lücke', () => {
  const z = chat();
  z.laden([ki(0)]);
  z.senden('K');
  z.laden([ki(0), du(1, 'K')], ' \n');
  assert.equal(z.frisch.has('live'), false, 'Leerraum ist keine Blase');
  z.laden([ki(0), du(1, 'K')], 'Hal');
  assert.equal(z.zeigen('live'), true);
  z.laden([ki(0), du(1, 'K')], 'Hallo');
  assert.equal(z.zeigen('live'), false, 'wachsender Text kommt nicht erneut');
  z.laden([ki(0), du(1, 'K')], '');
  z.laden([ki(0), du(1, 'K'), ki(2)], '');
  assert.equal(z.zeigen('2-1'), false);
  z.senden('L');
  z.laden([ki(0), du(1, 'K'), ki(2), du(3, 'L'), ki(4)]);
  assert.equal(z.zeigen('4-1'), true, 'nächste Antwort ohne Live-Text');
});

test('Gekürzter oder verschobener Verlauf bewegt nichts', () => {
  const z = chat();
  z.laden([du(0), ki(1), ki(2)]);
  z.laden([du(0)]);
  assert.equal(z.frisch.size, 0);
  z.laden([{ id: '0-9', wer: 'claude' }, { id: '1-9', wer: 'claude' }]);
  assert.equal(z.frisch.size, 0);
});

test('Quelle entspricht dem Modell, ist nicht veröffentlicht und gilt nur im neuen Aussehen', () => {
  assert.match(modell, /\n    private var frisch: Set<String> = \[\]\n/);
  assert.match(modell, /\n    private var liveGezeigt = false/);
  const regel = block(swift, 'enum FrischeAntworten');
  assert.match(regel, /guard geladen, !liveGezeigt else \{ return \[\] \}\s*return angehaengt\(alt: alt, neu: neu\)\.filter \{ \$0\.wer == "claude" \}/);
  assert.match(regel, /guard neu\.count > alt\.count, zip\(alt, neu\)\.allSatisfy\(\{ \$0\.id == \$1\.id \}\) else \{ return \[\] \}\s*return Array\(neu\.dropFirst\(alt\.count\)\)/);
  const laden = block(modell, 'func laden(takt: Bool = false) async');
  assert.match(laden, /if neuesAussehen \{ frischeErkennen\(in: neu, entwurf: e\) \}\s*if neuesAussehen && gemischt != nachrichten \{ nachrichten = gemischt \}[^]*if !e\.utf8\.elementsEqual\(entwurf\.utf8\) \{ entwurf = e \}[^]*geladen = true/);
  const erkennen = block(modell, 'private func frischeErkennen(');
  assert.match(erkennen, /let alt = nachrichten\.filter \{ \$0\.sende == nil \}/);
  assert.match(erkennen, /\.contains\(where: \{ \$0\.wer == "claude" \}\) \{ liveGezeigt = false \}\s*if !lesbar\(e\) \{ frisch\.remove\(Self\.liveKennung\) \}\s*else \{\s*if geladen && !lesbar\(entwurf\) \{ frisch\.insert\(Self\.liveKennung\) \}\s*liveGezeigt = true\s*\}/);
  assert.match(block(modell, 'private func eigeneFrisch('), /guard neuesAussehen else \{ return \}\s*frisch\.insert\("lokal-" \+ kennung\)\s*liveGezeigt = false/);
  for (const name of ['func beginnen(', 'func diktatBeginnen(']) assert.match(block(modell, name), /vorgaenge\.append\([^]*eigeneFrisch\(a\.kennung\)[^]*blasenMischen\(\)/);
  for (const name of ['func wechseln(', 'func sperren()']) assert.match(block(modell, name), /frischVergessen\(\)/);
  const zeile = block(swift, 'private func nachricht(');
  assert.match(zeile, /duBlase\(n\)\.auftritt\(aktiv: istFrisch\(n\), [^\n]*\{ m\.gesehen\(n\.id\) \}/);
  assert.match(zeile, /hubaiAntwort\(n, i\)\.auftritt\(aktiv: istFrisch\(n\), [^\n]*\{ m\.gesehen\(n\.id\) \}/);
  assert.match(swift, /func istFrisch\(_ n: ChatNachricht\) -> Bool \{ umgebung\.neu && m\.istFrisch\(n\.id\) \}/);
  assert.match(bewegung, /guard !da else \{ return \}[^]*gezeigt\(\)/);
});

const hell = hex => {
  const [r, g, b] = hex.match(/[\dA-F]{2}/gi).map(s => parseInt(s, 16) / 255).map(x => x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const kontrast = (a, b) => (Math.max(hell(a), hell(b)) + 0.05) / (Math.min(hell(a), hell(b)) + 0.05);
const grund = Object.fromEntries([...readFileSync(new URL('../Gemeinsam/Grund.swift', import.meta.url), 'utf8')
  .matchAll(/case \.(\w+): return (?:hell \? "(#[\dA-F]{6})" : "(#[\dA-F]{6})"|"(#[\dA-F]{6})")/g)].map(m => [m[1], m[4] ? [m[4], m[4]] : [m[2], m[3]]]));

test('Alle Schriften und Zahlen sind hell und dunkel auf ihrer Fläche lesbar', () => {
  assert.equal(Object.keys(grund).length, 17);
  for (const [schrift, flaechen] of Object.entries({ text: ['bg', 'karte', 'taste', 'eigen', 'feld'], leise: ['bg', 'karte', 'eigen', 'feld'],
    aufHaupt: ['haupt'], aufFrage: ['frage'], aufNeu: ['neu'], aufFehler: ['fehler'] }))
    for (const flaeche of flaechen) for (const i of [0, 1])
      assert.ok(kontrast(grund[schrift][i], grund[flaeche][i]) >= (schrift.startsWith('auf') || schrift === 'text' ? 4.5 : 4.45), `${schrift} auf ${flaeche} ${i ? 'dunkel' : 'hell'}`);
});

test('Im neuen Aussehen ist in der eigenen Blase nichts fest weiß', () => {
  const eigene = block(swift, 'private func duBlase(');
  assert.match(eigene, /let akzent = umgebung\.neu \? stil\.blase : stil\.sendefarbe/);
  const weiss = eigene.split('\n').filter(z => /\.white\b/.test(z));
  assert.equal(weiss.length, 2);
  for (const z of weiss) assert.match(z, /= umgebung\.neu \? stil\.(text|leise) : Color\.white/);
  assert.match(eigene, /SprachWelle\(ruhig: [^\n]*, farbe: zart\)/);
  assert.doesNotMatch(block(swift, 'private struct SprachWelle:'), /\.white/);
});

test('Farben kommen aus „Grund“, blaue Schrift bleibt lesbar und dient nie als Fläche unter Weiß', () => {
  for (const f of ['blase: g(.eigen)', 'feld: g(.feld)', 'haupt: g(.haupt)', 'aufSende: neu ? g(.aufHaupt) : .white']) assert.ok(inhalt.includes(f), f);
  assert.match(inhalt, /func g\(_ k: Grund\) -> Color \{ Color\(uiColor: UIColor\(hubaiHex: grund\[k\.rawValue\] as\? String\) \?\? k\.ui\(hell: hell\)\) \}/);
  const [, sh, sd] = inhalt.match(/UIColor\(hubaiHex: hell \? "(#\w{6})" : "(#\w{6})"\) \?\? akzent/);
  const app = readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/hubai-app.js', import.meta.url), 'utf8');
  assert.ok(app.includes(`schrift: hell ? '${sh}' : '${sd}'`), 'Schrift und Symbole');
  assert.ok(kontrast(sh, grund.karte[0]) >= 4.5 && kontrast(sd, grund.karte[1]) >= 4.5);
  assert.doesNotMatch(swift + inhalt, /\.fill\(an[^\n)]*\? stil\.akzent|\.background\(Circle\(\)\.fill\(stil\.akzent\)\)|borderedProminent\)\.tint\(akzent\)/);
});

test('Schimmer, Pegelring und Tastenwechsel ruhen bei wenig Bewegung und halten den Platz', () => {
  const lauf = block(swift, 'struct LiveSchritte:');
  assert.match(lauf, /var schimmert: Bool \{ ruhig && !wenigBewegung && !systemRuhe && phase == \.active \}/);
  assert.match(lauf, /\.lineLimit\(schrift\.isAccessibilitySize \? 2 : 1\)[^]*?RuhigerSchimmer\(aktiv: schimmert\)[^]*?\.frame\(maxWidth: \.infinity, alignment: \.leading\)\s*\.animation\(schimmert \? Bewegung\.blende : nil, value: aktuell\)/);
  assert.match(block(swift, 'private struct RuhigerSchimmer:'), /if aktiv \{\s*TimelineView/);
  assert.match(block(swift, 'private struct PegelRing:'), /ruhig \? 0 : [^]*allowsHitTesting\(false\)/);
  assert.match(block(swift, 'private var eingabeAktionen:'), /if umgebung\.neu \{\s*HStack\(spacing: 0\) \{ aktionsTasten \}\s*\.animation\(stil\.wenigBewegung \|\| systemRuhe \? nil : Bewegung\.feder, value: rechteTaste\)\s*\} else \{ aktionsTasten \}/);
});
