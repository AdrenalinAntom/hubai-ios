import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const bilder = swift.split('struct BilderAnsicht: View {')[1].split('struct BildMenue:')[0];
const neu = bilder.split('} else if pfade.count <= 3')[0];
const vorschau = swift.split('else if kompakteVorschau {')[1]?.split('} else {')[0] ?? '';

test('Nur die neue Darstellung nutzt die kompakten Bilder, unabhängig von Schrift und Blasenform', () => {
  assert.match(swift, /let neu: Bool\s+let eckig: Bool/);
  assert.match(swift, /hell: hell,\s+neu: neu,\s+eckig: neu &&/);
  assert.match(bilder, /if stil\.neu \{\s+kompakt\s+\} else if pfade.count <= 3/);
  assert.match(bilder, /einzeln\(p, i, fuellen: false\).frame\(maxHeight: 460\)/);
  assert.match(bilder, /overlay\(einzeln\(p, i, fuellen: true\)\)/);
  assert.doesNotMatch(neu + vorschau, /stil\.(faktor|eckig)|scaledToFill|clipShape|clipped|ScrollView/);
});

test('Platz, Tipp und Menü hängen am selben Feld, unabhängig vom Ladezustand', () => {
  assert.match(neu, /ForEach\(Array\(pfade.enumerated\(\)\), id: \\.offset\) \{ i, p in\s+HubaiBild\(pfad: p, kompakteVorschau: true\)/);
  assert.match(neu, /HubaiBild\(pfad: p, kompakteVorschau: true\)\s+\.id\(p\)\s+\.frame\(width: seite, height: seite\)\s+\.contentShape\(Rectangle\(\)\)\s+\.onTapGesture .*aktionen.vollbild\(pfade, i\)/);
  assert.match(neu, /contextMenu \{ BildMenue\(pfad: p, aktionen: aktionen\) \} preview: \{\s+HubaiBild\(pfad: p\)/);
  assert.doesNotMatch(bilder, /BildLader|HubaiAPI|\.onAppear/);
});

test('Geometriemodell für gesendete Bilder und Antworten', () => {
  const [, einzeln, raster] = neu.match(/let seite: CGFloat = pfade.count == 1 \? (\d+) : (\d+)/) ?? [];
  const [, spalten] = neu.match(/let spalten = pfade.count == 1 \? 1 : (\d+)/) ?? [];
  const [, abstand] = neu.match(/GridItem\(\.fixed\(seite\), spacing: (\d+)\), count: spalten/) ?? [];
  assert.deepEqual([einzeln, raster, spalten, abstand], ['148', '88', '2', '8']);
  assert.match(neu, /LazyVGrid\(columns: raster, spacing: 8\)/);
  assert.match(neu, /\.frame\(width: CGFloat\(spalten\) \* seite \+ CGFloat\(spalten - 1\) \* 8\)/);
  assert.match(vorschau, /Image\(uiImage: b\).resizable\(\).aspectRatio\(b.size, contentMode: .fit\)\s+\.frame\(maxWidth: b.size.width, maxHeight: b.size.height\)/);
  for (const breite of [320, 375, 390, 430]) {
    // Listenrand 2×16, eigene Nachricht 48 oder Antwort 24 + 2×14.
    for (const platz of [breite - 32 - 48, breite - 32 - 52, breite - 32]) {
      for (const n of [1, 2, 3, 4, 10]) {
        const s = Number(n === 1 ? einzeln : raster);
        const cols = n === 1 ? 1 : Number(spalten);
        const feldBreite = cols * s + (cols - 1) * Number(abstand);
        const feldHoehe = Math.ceil(n / cols) * (s + Number(abstand)) - Number(abstand);
        assert.ok(s >= 44 && feldBreite <= platz);
        for (let i = 0; i < n; i++) {
          const x = i % cols * (s + Number(abstand));
          const y = Math.floor(i / cols) * (s + Number(abstand));
          assert.ok(x + s <= feldBreite && y + s <= feldHoehe);
          for (const [w, h] of [[600, 1600], [1600, 600], [2200, 80], [8, 5], [800, 800]]) {
            const f = Math.min(1, s / w, s / h);
            const links = x + (s - w * f) / 2, oben = y + (s - h * f) / 2;
            for (const dx of [0, w]) for (const dy of [0, h]) {
              assert.ok(links + dx * f >= x && links + dx * f <= x + s);
              assert.ok(oben + dy * f >= y && oben + dy * f <= y + s);
            }
            if (Math.max(w, h) <= s) assert.equal(f, 1);
          }
        }
      }
    }
  }
});
