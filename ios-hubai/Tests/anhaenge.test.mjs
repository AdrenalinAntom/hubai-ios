import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const neu = swift.slice(swift.indexOf('private var anhangStreifen:'), swift.indexOf('private var alterAnhangStreifen:'));
const zahl = muster => Number(neu.match(muster)?.[1]);

test('Neue Ansicht verwendet ausschließlich das senkrechte Raster', () => {
  assert.match(neu, /if umgebung.neu \{/);
  assert.match(neu, /ScrollView\(\.vertical\)\s*\{\s*LazyVGrid\(columns: spalten, spacing: abstand\)/);
  assert.doesNotMatch(neu, /ScrollView\(\.horizontal|onTapGesture|\.offset\(/);
  assert.match(neu, /let anzahl = fotos.count \+ anhaenge.count \+ \(hochladend > 0 \? 1 : 0\)/);
  assert.match(neu, /if hochladend > 0 \{\s*ProgressView/);
  assert.match(neu, /GridItem\(\.flexible\(\), spacing: abstand\)/);
  assert.match(neu, /\.scrollDisabled\(anzahl <= spalten.count\)/);
});

// Geometrie aus der Darstellung, keine SwiftUI-Messung. Eine kurze Eingabe,
// Kopf und Tastatur sind synthetische Reservierungen in Punkten.
test('Alle Tasten sind in beiden Achsen erreichbar und getrennt', () => {
  const horizontal = neu.includes('ScrollView(.horizontal');
  const spalten = horizontal ? 10 : zahl(/GridItem.*count: (\d+)/);
  const abstand = horizontal ? 8 : zahl(/let abstand: CGFloat = (\d+)/);
  const h = horizontal ? 64 : zahl(/let hoehe: CGFloat = (\d+)/);
  const extra = zahl(/\.frame\(height: anzahl > spalten.count \? hoehe \+ (\d+) : hoehe\)/);
  const vorschau = horizontal ? 64 : zahl(/\.frame\(width: (\d+), height: hoehe\)/);
  const entfernen = horizontal ? 20 : zahl(/\.frame\(width: (\d+), height: hoehe\)\s*\.contentShape\(Rectangle\(\)\)\s*\}\s*\.accessibilityLabel\(".*entfernen/);
  const rand = Number(swift.match(/padding\(\.horizontal, umgebung.neu \? (\d+) : 12\)/)?.[1]) + 10;
  for (const [breite, hoch, tastatur] of [[320,568,216],[390,844,336]]) {
    for (const unten of [0,tastatur]) for (const schrift of [22,56]) {
      const feld = hoch - unten - Math.max(44, schrift) - 16;
      const platz = breite - 2 * rand;
      const zelle = (platz - (spalten - 1) * abstand) / spalten;
      for (let n = 1; n <= 10; n++) {
        const arten = ['lokales Foto', 'Fehler', 'Bild', 'Datei', 'Fortschritt'];
        const auswahl = Array.from({length: n}, (_, i) => arten[i === 4 ? 4 : i % 4]);
        const fenster = horizontal || n <= spalten ? h : h + extra;
        const oben = feld - 6 - fenster;
        const ende = Math.ceil(n / spalten) * (h + abstand) - abstand;
        assert.ok(oben >= 88 + 44 && fenster <= 80, 'Verlauf bleibt sichtbar');
        if (n > spalten) assert.ok(fenster > h + abstand, 'weitere Reihe erkennbar');
        for (let i = 0; i < n; i++) {
          const x = rand + (i % spalten) * (zelle + abstand);
          const y = Math.floor(i / spalten) * (h + abstand);
          const sichtbar = oben + y - Math.min(y, ende - fenster);
          const paar = auswahl[i] !== 'Fortschritt';
          const w = paar ? vorschau + abstand + entfernen : vorschau;
          assert.ok(w <= zelle && x >= rand && x + zelle <= breite - rand,
            auswahl[i] + ' vollständig sichtbar');
          assert.ok(Math.min(h, vorschau, entfernen) >= 44);
          assert.ok(sichtbar >= oben && sichtbar + h <= oben + fenster && sichtbar + h < feld);
        }
      }
    }
  }
});

test('Gemischte Zustände verwenden aktuelle Identität und getrennte Aktionen', () => {
  assert.match(neu, /ForEach\(fotos\).*foto in/);
  assert.match(neu, /fotos.firstIndex.*\.id == foto.id/);
  assert.match(neu, /lokaleSeite = fotos.prefix\(i\).*\n.*lokaleBilder = fotos.compactMap/);
  assert.match(neu, /await fotoLaden\(foto\)/);
  assert.match(neu, /fotos.removeAll.*\.id == foto.id/);
  assert.match(neu, /ForEach\(anhaenge, id: \\.self\)/);
  assert.match(neu, /anhaenge.contains\(p\)/);
  assert.match(neu, /bilder.firstIndex\(of: p\).*\n.*VollbildAuswahl/);
  assert.match(neu, /umgebung.oeffnen\(HubaiAPI.dateiURL\(p\)\)/);
  assert.match(neu, /anhaenge.removeAll.*== p/);
  assert.match(neu, /HStack\(spacing: abstand\)\s*\{\s*Button\(action: oeffnen\)/);
  assert.match(neu, /Button\(role: .destructive, action: entfernen\)/);
  assert.equal(neu.match(/\.contentShape\(Rectangle\(\)\)/g)?.length, 2);
  assert.match(neu, /erneut hochladen/);
  assert.match(neu, /lastPathComponent/);
  assert.match(neu, /ViewThatFits\(in: .vertical\)/);
  assert.match(neu, /foto.fehler \{\s*Image.*arrow.clockwise[\s\S]*?else \{\s*ProgressView/);
});
