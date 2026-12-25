import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const datei = pfad => readFileSync(new URL('../Hubai/' + pfad, import.meta.url));
const chat = datei('Nativ.swift').toString();
const sprachmodus = datei('ChatExtras.swift').toString();
const kugel = datei('Kugel.swift').toString();

test('Leiste, Antworten und Sprachmodus nutzen dieselbe transparente iPhone-Kugel', () => {
  const ordner = 'Assets.xcassets/HubaiKugel.imageset/';
  const paket = JSON.parse(datei(ordner + 'Contents.json'));
  const bild = datei(ordner + paket.images.find(i => i.idiom === 'universal').filename);
  assert.equal(bild.toString('hex', 0, 8), '89504e470d0a1a0a');
  assert.equal(bild.readUInt32BE(16), bild.readUInt32BE(20));
  assert.ok(bild.readUInt32BE(16) >= 3 * 90);
  assert.equal(bild[25], 6, 'RGB mit Alpha');
  // Leiste, Begrüßung und Sprachmodus nehmen die bewegte Kugel, das feste Bild steckt als Rückfall darin.
  assert.ok(kugel.includes('UIImage(named: "HubaiKugel")'));
  assert.match(sprachmodus, /HubaiKugel\(groesse: /);
  assert.match(chat, /HubaiKugel\(groesse: /);
  assert.match(datei('Bausteine.swift').toString(), /struct PulsKugel:[^]*Image\("HubaiKugel"\)/, 'die kleine Kugel zeigt dasselbe Bild');
});

test('Solange Hubai arbeitet, bleibt der Arbeitstext stehen, die Punkte ruhen im Hintergrund', () => {
  const punkte = chat.slice(chat.indexOf('struct Arbeitspunkte:'), chat.indexOf('struct LiveSchritte:'));
  assert.match(punkte, /wenigBewegung \|\| systemRuhe \|\| phase != \.active \{\s*punkte\(nil\)\s*\} else \{\s*TimelineView/);
  assert.match(punkte, /ForEach\(0\.\.<4,/);
  assert.match(chat, /PulsKugel\(groesse: 22,[^\n]*\s*Text\(aktuell\.jetzt\.isEmpty \? aktuell\.text : aktuell\.jetzt\)/);
  assert.match(sprachmodus, /if !live\.auftraege\.isEmpty \{[^}]*Arbeitspunkte\(farbe: \.primary, wenigBewegung: wenigBewegung\)/);
});

test('Widgetfarben bleiben auf ihrem Grund lesbar und gelten nur für farbige Home-Widgets', () => {
  const widgets = readFileSync(new URL('../HubaiWidgets/Widgets.swift', import.meta.url), 'utf8');
  const palette = widgets.slice(widgets.indexOf('struct WidgetFarben:'), widgets.indexOf('extension View'));
  assert.match(palette, /daten\.neues_aussehen == true && modus == \.fullColor &&\s*\(familie == \.systemSmall \|\| familie == \.systemMedium \|\| familie == \.systemLarge\)/);
  const helligkeit = hex => {
    const [r,g,b] = hex.match(/[\dA-F]{2}/g).map(s => parseInt(s,16)/255)
      .map(x => x <= 0.04045 ? x/12.92 : ((x+0.055)/1.055)**2.4);
    return 0.2126*r + 0.7152*g + 0.0722*b;
  };
  const paare = [...palette.matchAll(/schema == \.light \? "(#[\dA-F]{6})" : "(#[\dA-F]{6})"/g)];
  assert.equal(paare.length, 4);
  assert.match(widgets, /Grund\.karte\.farbe\(hell: schema == \.light\)/);
  const [, weiss, dunkelGrund] = readFileSync(new URL('../Gemeinsam/Grund.swift', import.meta.url), 'utf8').match(/case \.karte: return hell \? "(#[\dA-F]{6})" : "(#[\dA-F]{6})"/);
  for (const [,hell,dunkel] of paare) {
    for (const [farbe,grund] of [[hell,weiss],[dunkel,dunkelGrund]]) {
      const a = helligkeit(grund), b = helligkeit(farbe);
      assert.ok((Math.max(a,b)+0.05)/(Math.min(a,b)+0.05) >= 4.5, farbe+' auf '+grund);
    }
  }
});
