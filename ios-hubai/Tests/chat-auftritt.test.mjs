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
  assert.match(laden, /if neuesAussehen \{ frischeErkennen\(in: neu, entwurf: e\) \}\s*if neuesAussehen && gemischt != nachrichten \{ nachrichten = gemischt \}[^]*if e != entwurf \{ entwurf = e \}[^]*geladen = true/);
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
const farbe = name => inhalt.match(new RegExp(name + ': sanft \\? fest\\("(#[\\dA-F]{6})", "(#[\\dA-F]{6})"\\)'))?.slice(1);

test('Schrift, Uhrzeit und Sprachtitel der blauen Blase sind hell und dunkel lesbar', () => {
  const blase = farbe('blase'), text = farbe('blasenText'), leise = farbe('blasenLeise');
  for (const i of [0, 1]) for (const f of [text, leise]) assert.ok(kontrast(f[i], blase[i]) >= 4.5, f[i] + ' auf ' + blase[i]);
  assert.match(inhalt, /blase: sanft \? [^\n]* : sendefarbe,\s*blasenText: sanft \? [^\n]* : \.white,\s*blasenLeise: sanft \? [^\n]* : \.white,/, 'sonst Weiß auf der geprüften Sendefarbe');
});

test('Im neuen Aussehen ist in der eigenen Blase nichts fest weiß', () => {
  const eigene = block(swift, 'private func duBlase(');
  assert.match(eigene, /let akzent = umgebung\.neu \? stil\.blase : stil\.sendefarbe/);
  const weiss = eigene.split('\n').filter(z => /\.white\b/.test(z));
  assert.equal(weiss.length, 2);
  for (const z of weiss) assert.match(z, /= umgebung\.neu \? stil\.blasen(Text|Leise) : Color\.white/);
  assert.match(eigene, /SprachWelle\(ruhig: [^\n]*, farbe: zart\)/);
  assert.doesNotMatch(block(swift, 'private struct SprachWelle:'), /\.white/);
  assert.match(block(swift, 'private func zeitText('), /eigene \? stil\.blasenLeise : stil\.leise/);
});

test('Graue Hinweise bleiben auf dem hellen Schein lesbar', () => {
  const grund = block(swift, 'private var grund:');
  const [, x, y, radius] = grund.match(/schein\.opacity\(stil\.hell \? 0\.7 : 1\)[^\n]*UnitPoint\(x: ([\d.]+), y: ([\d.]+)\), startRadius: 0, endRadius: (\d+)/);
  const [, schein, scheinDunkel, scheinGedimmt] = inhalt.match(/schein: sanft \? fest\("(#\w{6})", schwarz \? "(#\w{6})" : "(#\w{6})"\)/), paar = i => [1, 3, 5].map(j => parseInt(i.slice(j, j + 2), 16));
  // Mittige Zeile direkt unter dem Kopf, iPhone 390 × 844. Farben der hellen Seite.
  const anteil = 0.7 * Math.max(0, 1 - Math.hypot(195 - 390 * x, 112 - 844 * y) / radius);
  const web = readFileSync(new URL('../../homeserver/hausmeister/design-hubai.mjs', import.meta.url), 'utf8');
  const [, bgWeb, leiseWeb, scheinWeb] = web.match(/neu-hell\{--bg:(#\w{6});[^}]*--leise:(#\w{6});[^}]*--schein:(#\w{6})/);
  assert.equal(schein.toLowerCase(), scheinWeb, 'derselbe Schein wie in der Webansicht');
  assert.ok(new RegExp(`neu-gedimmt\\{[^}]*--schein:${scheinGedimmt}`, 'i').test(web) && new RegExp(`neu-dunkel\\{[^}]*--schein:${scheinDunkel}`, 'i').test(web));
  // „Dunkel“ und „Gedimmt“ unterscheidet die App am Grund
  const rot = n => parseInt(web.match(new RegExp(`neu-${n}\\{--bg:#(\\w{2})`))[1], 16) / 255;
  const grenze = Number(inhalt.match(/let schwarz = rot < ([\d.]+)/)[1]);
  assert.ok(rot('dunkel') < grenze && rot('gedimmt') > grenze);
  for (const [leise, bg] of [[leiseWeb, bgWeb], ['#5E6677', '#F4F5F8']]) {
    const b = paar(schein), misch = '#' + paar(bg).map((a, i) => Math.round(a + (b[i] - a) * anteil).toString(16).padStart(2, '0')).join('');
    assert.ok(kontrast(leise, misch) >= 4.5, leise + ' auf ' + misch);
  }
});

test('Eigene Blase und Blau sehen aus wie in der Webansicht und bleiben lesbar', () => {
  const web = readFileSync(new URL('../../homeserver/hausmeister/design-hubai.mjs', import.meta.url), 'utf8');
  const [hell, dunkel] = farbe('blase').map(f => f.toLowerCase());
  assert.ok(web.includes('.gv-z.du .gv-karte{background:' + hell), hell);
  assert.ok(web.includes('.gv-z.du .gv-karte{background:' + dunkel), dunkel);
  for (const t of ['blasenText', 'blasenLeise']) farbe(t).forEach((f, i) => assert.ok(kontrast(f, [hell, dunkel][i]) >= 4.5, t));
  const app = readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/hubai-app.js', import.meta.url), 'utf8');
  const [, sh, sd] = inhalt.match(/akzent: sanft \? fest\("(#\w{6})", "(#\w{6})"\)/);
  assert.ok(app.includes(`schrift: hell ? '${sh}' : '${sd}'`), 'Schrift und Symbole');
  assert.ok(kontrast(sh, '#FFFFFF') >= 4.5 && kontrast(sd, '#1A1D28') >= 4.5);
  // Weiße Schrift steht nur auf der Sendefarbe, nie auf dem hellen Blau für Schrift
  assert.doesNotMatch(swift + inhalt, /\.fill\(an[^\n)]*\? stil\.akzent|\.background\(Circle\(\)\.fill\(stil\.akzent\)\)|borderedProminent\)\.tint\(akzent\)/);
});

test('Schimmer, Pegelring und Tastenwechsel ruhen bei wenig Bewegung und halten den Platz', () => {
  const lauf = block(swift, 'struct LiveSchritte:');
  assert.match(lauf, /var schimmert: Bool \{ ruhig && !wenigBewegung && !systemRuhe && phase == \.active \}/);
  assert.match(lauf, /\.lineLimit\(2, reservesSpace: true\)[^]*?RuhigerSchimmer\(aktiv: schimmert\)[^]*?\.frame\(maxWidth: \.infinity, alignment: \.leading\)\s*\.animation\(schimmert \? Bewegung\.blende : nil, value: aktuell\)/);
  assert.match(block(swift, 'private struct RuhigerSchimmer:'), /if aktiv \{\s*TimelineView/);
  assert.match(block(swift, 'private struct PegelRing:'), /ruhig \? 0 : [^]*allowsHitTesting\(false\)/);
  assert.match(block(swift, 'private var eingabeAktionen:'), /if umgebung\.neu \{\s*HStack\(spacing: 0\) \{ aktionsTasten \}\s*\.animation\(stil\.wenigBewegung \|\| systemRuhe \? nil : Bewegung\.feder, value: rechteTaste\)\s*\} else \{ aktionsTasten \}/);
});
