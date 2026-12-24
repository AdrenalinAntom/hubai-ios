import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const datei = pfad => readFileSync(new URL('../Hubai/' + pfad, import.meta.url));
const chat = datei('Nativ.swift').toString();
const stil = datei('ChatInhalt.swift').toString();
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
  assert.ok(chat.includes('"HubaiKugel"'), 'ältere Antworten behalten das feste Bild');
});

test('Beide Standardfarben der eigenen Nachricht haben mindestens 4,5 zu 1 gegen Weiß', () => {
  const farben = stil.match(/let senden = blau .*?hell \? "(#[\dA-F]{6})" : "(#[\dA-F]{6})"/)?.slice(1);
  assert.equal(farben?.length, 2);
  for (const hex of farben) {
    const [r,g,b] = hex.match(/[\dA-F]{2}/g).map(s => parseInt(s,16)/255)
      .map(x => x <= 0.04045 ? x/12.92 : ((x+0.055)/1.055)**2.4);
    assert.ok(1.05 / (0.2126*r + 0.7152*g + 0.0722*b + 0.05) >= 4.5, hex);
  }
});

test('Vier Aktivitätspunkte lassen den Arbeitstext stehen und ruhen im Hintergrund', () => {
  const punkte = chat.slice(chat.indexOf('struct Arbeitspunkte:'), chat.indexOf('struct LiveSchritte:'));
  assert.match(punkte, /wenigBewegung \|\| systemRuhe \|\| phase != \.active \{\s*punkte\(nil\)\s*\} else \{\s*TimelineView/);
  assert.match(punkte, /ForEach\(0\.\.<4,/);
  assert.match(chat, /Arbeitspunkte\(farbe: akzent,[^\n]*\s*Text\(aktuell\.jetzt\.isEmpty \? aktuell\.text : aktuell\.jetzt\)/);
  assert.match(sprachmodus, /if !live\.auftraege\.isEmpty \{[^}]*Arbeitspunkte\(farbe: \.primary, wenigBewegung: wenigBewegung\)/);
});

test('Widgetfarben bleiben auf beiden Enden des Verlaufs lesbar und gelten nur für farbige Home-Widgets', () => {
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
  for (const [,hell,dunkel] of paare) {
    for (const [farbe,grund] of [[hell,'#FFFFFF'],[hell,'#F4F6FB'],[dunkel,'#1A2333'],[dunkel,'#0E1420']]) {
      assert.ok(widgets.includes(grund));
      const a = helligkeit(grund), b = helligkeit(farbe);
      assert.ok((Math.max(a,b)+0.05)/(Math.min(a,b)+0.05) >= 4.5, farbe+' auf '+grund);
    }
  }
});
