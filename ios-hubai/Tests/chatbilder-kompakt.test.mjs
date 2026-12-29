import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const bilder = swift.split('struct BilderAnsicht: View {')[1].split('struct BildMenue:')[0];
const neu = bilder.split('} else if pfade.count <= 3')[0];
const vorschau = swift.split('else if kompakteVorschau {')[1]?.split('} else {')[0] ?? '';
const galerie = swift.split('struct BildVollbild: View {')[1].split('struct ZoomBild:')[0];
const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');

test('Bildwechsel trennt Ladezustände und VoiceOver behält Fehler und Vollbildaktion', () => {
  const bild = swift.split('struct HubaiBild: View {')[1].split('// MARK: - Antwort zeichnen')[0];
  assert.match(bild, /ChatBildInhalt\([^\n]+\)\s*\.id\(Data\(pfad\.utf8\)\)/);
  for (const gruppe of ['andere', 'videos']) {
    assert.ok(nativ.includes('ForEach(ChatNachricht.dateiPlaetze(' + gruppe + ')) { platz in'));
  }
  assert.match(bild, /struct ChatBildInhalt: View \{[^]*@State private var bild: UIImage\?[^]*@State private var fehler/);
  assert.match(bild, /\.accessibilityValue\(Text\(.*Bild konnte nicht geladen werden/);
  assert.match(bild, /\.task \{\s*guard bild == nil else \{ return \}\s*fehler = false; hakt = false\s*if let b = await BildLader\.shared\.geduldig\(u, hakt: \{ gibtAuf in fehler = gibtAuf; hakt = true \}\)/);
  assert.match(bild, /fehler \? "Bild konnte nicht geladen werden" : hakt \? "Schwache Verbindung, lädt noch" : "Wird geladen"/);
  assert.match(swift, /if netzfehler == nil, let d, let b = UIImage\(data: d\)/, 'kein halbes Bild nach einem Abriss');
  for (const feld of [neu, bilder.split('private func einzeln')[1].split('.contextMenu')[0]]) {
    assert.doesNotMatch(feld, /\.accessibilityElement\(children: \.ignore\)/);
    assert.match(feld, /\.accessibilityAction \{ aktionen\.vollbild\(pfade, i\) \}/);
  }
});

test('Jede Bildkachel hat eine benannte Vollbildaktion für ihre eigene Position', () => {
  for (const feld of [neu, bilder.split('private func einzeln')[1]]) {
    assert.match(feld, /\.accessibilityLabel\("Bild \\\(i \+ 1\) von \\\(pfade\.count\)"\)/);
    assert.match(feld, /\.accessibilityAddTraits\(\.isButton\)/);
    assert.match(feld, /\.accessibilityAction \{ aktionen\.vollbild\(pfade, i\) \}/);
    assert.match(feld, /\.contextMenu \{ BildMenue\(pfad: p/);
  }
});

test('Schon der erste Aufbau der Galerie verwendet das angetippte Bild und seine Datei', () => {
  assert.match(galerie, /_seite = State\(initialValue: auswahl\.start\)/);
  assert.doesNotMatch(galerie, /var seite = 0|onAppear.*seite =/);
  assert.match(galerie, /TabView\(selection: \$seite\)[\s\S]*ZoomBild\(url: HubaiAPI.dateiURL\(p\), aktiv: i == seite, [^\n]+\).tag\(i\)/);
  assert.match(galerie, /let p = auswahl\.pfade\[seite\]/);
  assert.match(galerie, /Menu \{ BildMenue\(pfad: p,/);
  assert.match(nativ, /galerie\(v\).id\(v.id\)/);
  assert.match(swift, /s.maximumZoomScale = 5/);
  assert.match(swift, /d.numberOfTapsRequired = 2/);
});

test('Herangezoomtes Bild meldet sich der Galerie, Ziehen schließt sie dann nicht (Quelltext)', () => {
  const zoom = swift.split('struct ZoomBild:')[1].split('// MARK: - Vorlesen')[0];
  // Ziehen schließt nur, wenn in diesem Zug nie gezoomt war
  assert.match(galerie, /if gezoomt \{ zoomZug = v\.startLocation \}\s+guard zoomZug != v\.startLocation else \{ return \}/);
  assert.match(galerie, /let nurZoom = gezoomt \|\| zoomZug == v\.startLocation\s+zoomZug = nil\s+if !nurZoom && /);
  assert.match(galerie, /onChange\(of: gezoomt\) \{ if \$0 \{ zuruecksetzen\(\) \} \}/);
  // Bricht iOS den Zug ab (z. B. Mitteilungszentrale), bleibt das Bild nicht verschoben hängen
  assert.match(galerie, /\.updating\(\$zieht\) \{ _, an, _ in an = true \}/);
  assert.match(galerie, /onChange\(of: zieht\) \{ if !\$0 && !schliesst \{ zuruecksetzen\(\) \} \}/);
  assert.match(galerie, /onChange\(of: seite\) \{ _ in gezoomt = false \}/);
  // Zwei Finger, Zoomstand und Ende werden gemeldet
  assert.match(zoom, /scrollViewWillBeginZooming[^\n]+melden\(true\)/);
  assert.match(zoom, /scrollViewDidZoom[^\n]+mittig\(s\); melden\(s\.isZooming \|\| s\.zoomScale > 1\.01\)/);
  assert.match(zoom, /scrollViewDidEndZooming[^\n]+melden\(scale > 1\.01\)/);
  // Weggeblättert steht das Bild wieder ganz da, auch in der Vorschau eigener Bilder
  assert.match(zoom, /if !aktiv && s\.zoomScale != 1 \{[^]*?asyncAfter[^\n]+if !c\.aktiv \{ s\.zoomScale = 1; c\.anpassen\(s\) \}/);
  assert.match(zoom, /c\.zoom = zoom\s+c\.aktiv = aktiv/);
  assert.match(zoom, /if c\.aktiv \{ c\.nachmelden\(\) \}/);
  assert.match(zoom, /func nachmelden\(\) \{ zoom\(gemeldet\) \}/);
  assert.match(galerie, /zoom: \{ if i == seite && gezoomt != \$0 \{ gezoomt = \$0 \} \}/);
  assert.match(galerie, /schliesst = true; schliessen\(\) \}\s+else \{ zuruecksetzen\(\) \}/);
  assert.match(galerie, /func zuruecksetzen\(\) \{\s+guard versatz != 0 else \{ return \}\s+withAnimation\([^\n]+\{ versatz = 0 \}/);
  assert.match(zoom, /min\(platz\.width, b\.width \* f\), height: min\(platz\.height, b\.height \* f\)/);
  assert.match(nativ, /lokal: lokaleBilder\[i\], aktiv: i == lokaleSeite\)/);
});

test('Galerie hat sechs benannte Tippflächen, Platz für Diktat und große Schrift', () => {
  assert.ok(galerie.includes('.accessibilityLabel("Vollbild schließen")'));
  assert.ok(galerie.includes('.accessibilityLabel("Bildaktionen")'));
  assert.ok(galerie.includes('.accessibilityLabel(Text(t))'));
  assert.match(galerie, /\.frame\(width: 44, height: 44\)\s*\.contentShape\(Rectangle\(\)\)/);
  assert.match(galerie, /maxWidth: \.infinity, minHeight: 44\)\s*\.contentShape\(Rectangle\(\)\)/);
  assert.match(galerie, /if !schrift\.isAccessibilitySize/);
  for (const name of ['Teilen', 'Sichern', 'Hubai fragen', 'Ordner']) {
    assert.match(galerie, new RegExp('leistenKnopf\\("[^"]+", "'+name+'"\\)'));
  }
  const aufnahme = nativ.split('private var aufnahmeImBild:')[1].split('private var wechselGesperrt')[0];
  assert.ok(Number(aufnahme.match(/padding\(\.top, (\d+)\)/)?.[1]) >= 44);
});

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
  assert.match(neu, /HubaiBild\(pfad: p, kompakteVorschau: true\)\s+\.id\(p\)\s+\.frame\(width: seite, height: seite\)\s+\.background\([^\n]*stil\.fl2\)\)[^]*\.contentShape\(Rectangle\(\)\)\s+\.modifier\(BildDruck\([^\n]*aktionen.vollbild\(pfade, i\) \}\)\)\s+\.contextMenu/);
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
