import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../HubaiWidgets/Widgets.swift', import.meta.url), 'utf8');
const ansicht = name => swift.split('struct ' + name + 'Ansicht: View {')[1].split('\n}')[0];

test('Entscheidungen – bei mehreren offenen Fragen ist die Zahl projektübergreifend', () => {
  const kurz = ansicht('Kurz');
  const entscheidungen = kurz.split('case .entscheidungen:')[1].split('case .konto:')[0];
  assert.match(entscheidungen, /if n == 1 \{ return \(info\.symbol,/);
  assert.match(entscheidungen, /return \("square\.stack\.3d\.up", "\\\(n\)", "\\\(n\) offen · zuerst " \+ info\.name, "projekte"\)/);
  assert.match(kurz, /\(e\.d\.projekte\?\.warten \?\? 0\) == 1 \? e\.d\.projekte\?\.frageProjekt : nil/);
  assert.doesNotMatch(entscheidungen, /info\.name \+ " · \\\(n\) offen"/);
  const lage = ansicht('Lage').split('var projekte:')[1].split('func zahl(')[0];
  assert.match(lage,/zahl\(p\?\.warten \?\? 0, "insgesamt offen"[\s\S]*zahl\(p\?\.laufen \?\? 0, "insgesamt aktiv"[\s\S]*if let info \{ ProjektLabel\(info: info\) \}[\s\S]*if let f = p\?\.frage/);
  assert.match(lage,/\.widgetURL\(URL\(string: "hubai:\/\/projekte"\)\)/);
});
const zweig = (name, art) => ansicht(name).split('case .accessory' + art + ':')[1].split(/\n            (?:case |default:)/)[0];

test('Sperrbildschirm – keine Zeitkapsel über Inhalt oder Schaltfläche', () => {
  const rahmen = swift.split('private struct WidgetRahmen: ViewModifier')[1].split('\n}')[0];
  assert.match(rahmen, /let sperrformat = familie == \.accessoryInline \|\| familie == \.accessoryCircular \|\| familie == \.accessoryRectangular/);
  assert.match(rahmen, /if !knopf, !sperrformat, let stand = d\.stand \{\s*Text\(stand, style: \.relative\)/);
  assert.match(rahmen, /if !knopf && \(d\.gesperrt == true \|\| \(d\.alt == true && d\.heute == nil\)\)[\s\S]*else \{\s*content\s*\.privacySensitive\(!knopf\)/);
  assert.match(swift,/WidgetSchutz\.gueltig\(stand, jetzt: jetzt\)[\s\S]*stand\.addingTimeInterval\(3600\)[\s\S]*date: ende, d: leer/);
  assert.doesNotMatch(ansicht('Knopf'),/KompaktStand|mitStand\(/);
  assert.match(ansicht('Knopf'),/hubaiHintergrund\(e.d, knopf: true\)/);
});

test('Sperrbildschirm – jede Datenansicht nutzt die Zeit ihres eigenen Abrufs', () => {
  for (const name of ['Aufgaben','Zuhause','Kurz','Kalender','Konto']) {
    assert.match(zweig(name,'Rectangular'), /KompaktStand\(stand: e\.d\.stand\)/,name);
    if (!['Kalender','Konto'].includes(name)) {
      assert.match(zweig(name,'Circular'), /KompaktStand\(stand: e\.d\.stand\)/,name);
    }
    if (!['Aufgaben','Zuhause'].includes(name)) {
      const zeile = zweig(name,'Inline');
      assert.match(zeile,/e\.d\.mitStand\(/,name);
      assert.doesNotMatch(zeile,/HStack|VStack|overlay/);
    }
  }
  const stand = swift.split('private struct KompaktStand: View')[1].split('\n}')[0];
  assert.match(stand,/if let stand[\s\S]*Zeit\.uhr\.string\(from: stand\)[\s\S]*accessibilityLabel\(Text\("Stand /);
  assert.doesNotMatch(stand,/Date\(\)|\.overlay|Button|Link/);
  assert.match(swift,/guard let stand else \{ return text \}\s*return text \+ " · Stand " \+ Zeit\.uhr\.string\(from: stand\)/);
  assert.match(zweig('Konto','Inline'),/\.privacySensitive\(\)/);
  assert.match(zweig('Zuhause','Circular'),/Button\(intent: SchaltenIntent\(geraet: g\.geraet\)\)/);
});

test('Kreis – Stand und Wert bekommen getrennte Zeilen innerhalb der Kreisfläche', () => {
  const zeit = swift.match(/\.frame\(width: (\d+), height: (\d+)\)\s*\.accessibilityLabel\(Text\("Stand /);
  assert.ok(zeit);
  const [breite,hoehe] = zeit.slice(1).map(Number);
  for (const name of ['Aufgaben','Zuhause','Kurz']) {
    const kreis = zweig(name,'Circular');
    assert.match(kreis,/VStack\(spacing: 0\)[\s\S]*\.frame\(height: 11\)[\s\S]*\.frame\(height: 16\)\s*(?:\}\s*)?KompaktStand/);
    for(const d of [48,50,54,58]){
      assert.ok(Math.hypot(breite / 2,(11+16+hoehe) / 2) <= d / 2,name);
    }
  }
});
