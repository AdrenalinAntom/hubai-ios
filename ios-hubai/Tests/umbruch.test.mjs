import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const quelle = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const chat = quelle('ChatInhalt');
const nativ = quelle('Nativ');
const blase = nativ.slice(nativ.indexOf('func antwortBlase('));
const code = chat.slice(chat.indexOf('struct CodeAnsicht:'), chat.indexOf('// MARK: Bilder'));
const neu = code.slice(code.indexOf('private var umbrochen:'), code.indexOf('    var body:'));
const tabelle = chat.slice(chat.indexOf('private struct AntwortTabelle:'), chat.indexOf('// MARK: Code'));
const liste = tabelle.slice(tabelle.indexOf('private func liste('));
const zahl = (s, re) => Number(s.match(re)?.[1]);

test('Nur die neue Blase schaltet Verlauf, Technik und Live um', () => {
  assert.ok(chat.includes('enum AntwortUmbruch: EnvironmentKey {\n    static let defaultValue = false'));
  assert.ok(blase.includes('.environment(\\.antwortUmbruch, true)'));
  assert.equal(chat.match(/@Environment\(\\\.antwortUmbruch\)/g)?.length, 2);
  assert.match(nativ, /live: true\)\.antwortBlase\(stil, kugel: \.denkt\)/);
  assert.match(nativ, /antwortKern\(text, n, i\)\.antwortBlase\(stil, kugel: letzte && !m\.laeuft \? \.ruhe : nil\)/);
  assert.match(nativ, /TechnikEinklapper.*AntwortInhalt/);
  assert.match(code, /if umbruch \{\s*umbrochen\s*\} else \{[\s\S]*ScrollView\(\.horizontal/);
  assert.match(chat, /if umbruch \{\s*AntwortTabelle\(kopf: kopf, zeilen: zeilen, stil: stil\)\s*\} else \{\s*bisher/);
});

test('TabelleAnsicht.bisher gibt nach der Spaltenberechnung die ScrollView zurück', () => {
  const ansicht = chat.match(/struct TabelleAnsicht: View \{[\s\S]*?\n\}/)?.[0] ?? '';
  assert.match(ansicht, /private var bisher: some View \{\s*let zahl = .*\n\s*return ScrollView\(\.horizontal, showsIndicators: false\) \{/);
});

test('Original bleibt auswählbar und geht unverändert an die Zwischenablage', () => {
  assert.match(neu, /Text\(verbatim: code\).*\.monospaced\)\)[\s\S]*textSelection\(\.enabled\)\s*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.match(neu, /Button\(action: kopieren\)[\s\S]*contentShape\(Rectangle\(\)\)[\s\S]*accessibilityLabel\(kopiert \? "Code kopiert" : "Code kopieren"\)/);
  assert.match(code, /func kopieren\(\) \{\s*UIPasteboard\.general\.string = code\n/);
  assert.doesNotMatch(neu + tabelle, /ScrollView|lineLimit|minimumScaleFactor|\.offset\(|\.clipped|GeometryReader|Timer/);
});

test('Spalten aus allen Zeilen, eindeutige Titel und formatierte Werte in beiden Ansichten', () => {
  assert.ok(tabelle.includes('max(kopf.count, zeilen.map(\\.count).max() ?? 0)'));
  assert.ok(tabelle.includes('Set(sichtbar).count != anzahl || sichtbar.contains("")'));
  assert.ok(tabelle.includes('AttributedString("Spalte \\(i + 1)")'));
  assert.match(tabelle, /guard i < namen.count, !sichtbar\[i\].isEmpty else \{ return nummer \}/);
  assert.match(tabelle, /nummerieren \? nummer .* \+ namen\[i\] : namen\[i\]/);
  assert.match(tabelle, /zeilen.map \{ \$0.map \{ ChatParser.inline\(\$0\) \} \}/);
  assert.match(tabelle, /ViewThatFits\(in: .horizontal\) \{\s*raster\(titel, werte\).fixedSize\(horizontal: true, vertical: true\)\s*liste\(titel, werte\)/);
  assert.ok(tabelle.includes('schrift >= .xxLarge'));
  assert.ok(tabelle.includes('ForEach(werte[j].indices'));
  assert.ok(liste.includes('0..<max(kopf.count, werte[j].count)'));
  assert.match(liste, /titelText\(titel\[i\]\)\s*if i < werte\[j\].count \{ wertText\(werte\[j\]\[i\]\)/);
  assert.equal(tabelle.match(/wertText\(werte\[j\]\[i\]\)/g)?.length, 2);
  assert.equal(tabelle.match(/background\(hintergrund\(j\)\)/g)?.length, 2);
});

// Synthetische Punktgeometrie, keine SwiftUI-Messung. Auch den alten Pfad
// auswerten, damit seitliches Scrollen im Ausgangsstand messbar fehlschlägt.
for (const art of ['Code', 'Tabelle']) for (const live of [false, true]) {
  test(art + (live ? ' live' : ' im Verlauf') + ' bleibt in der Blase', () => {
    const aktiv = blase.includes('.environment(\\.antwortUmbruch, true)') &&
      nativ.includes((live ? 'live: true)' : 'antwortKern(text, n, i)') + '.antwortBlase(stil,');
    for (const breite of [320,390,430]) for (const em of [8,25]) {
      const platz = breite - 32 - 2*zahl(blase,/horizontal, (\d+)/) - zahl(blase,/trailing, (\d+)/);
      const alt = art === 'Code' ? 120*em : breite - zahl(chat,/UIScreen.main.bounds.width - (\d+)/);
      const rand = art === 'Code' ? zahl(neu,/\.padding\((\d+)\)/) : zahl(liste,/\.padding\((\d+)\)/);
      const passt = aktiv && (art === 'Code' ? neu.includes('horizontal: false, vertical: true') :
        tabelle.includes('ViewThatFits(in: .horizontal)') && liste.includes('horizontal: false, vertical: true'));
      const innen = passt ? platz - 2*rand : alt;
      assert.ok(innen > 0 && innen <= platz, innen + ' pt in ' + platz + ' pt');
      let y = rand;
      if (art === 'Code') {
        const w = zahl(neu,/frame\(width: (\d+)/), h = zahl(neu,/height: (\d+)/);
        const x = platz - w - zahl(neu,/trailing, (\d+)/);
        const sprache = x - zahl(neu,/leading, (\d+)/) - zahl(neu,/HStack\(spacing: (\d+)/);
        assert.ok(w >= 44 && h >= 44 && x+w <= platz && sprache >= em);
        y += Math.max(h, Math.ceil(48 / Math.floor(sprache/em))*2*em);
      }
      const texte = art === 'Code' ? ['  <&>\t', '', 'x'.repeat(120)] :
        ['Name','A','Spalte 2','x'.repeat(120),'Spalte 3','Ende'];
      const proZeile = Math.floor(innen/em);
      const hoch = texte.map(t => Math.max(1, Math.ceil(t.length/proZeile))*2*em);
      const ende = y + hoch.reduce((a,b) => a+b) + rand;
      for (const [i,t] of texte.entries()) {
        for (let k=0; k<t.length; k++) {
          const rechts = rand + (k%proZeile + 1)*em;
          const unten = y + (Math.floor(k/proZeile)+1)*2*em;
          assert.ok(rechts <= platz-rand && unten <= y+hoch[i] && unten <= ende-rand);
        }
        y += hoch[i];
      }
    }
  });
}
