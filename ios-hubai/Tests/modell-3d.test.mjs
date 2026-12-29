import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = (n) => readFileSync(new URL(n, import.meta.url), 'utf8');
const quelle = (n) => lies('../Hubai/' + n + '.swift');
const chat = quelle('ChatInhalt'), fenster = quelle('DateiFenster'), ansicht = quelle('ModellAnsicht'), nativ = quelle('Nativ');
const stueck = (s, von, bis) => { const i = s.indexOf(von); assert.ok(i >= 0, von); return s.slice(i, s.indexOf(bis, i)); };

test('3MF und STL lesen: Lage, Teile aus eigenen Dateien, kaputte Dateien', (t) => {
  const r = swiftLauf({ 'Modell3D.swift': quelle('Modell3D').replace('import Compression\n', ''), 'Tests.swift': lies('./Modell3DTests.swift') });
  if (!r) return t.skip('kein Swift hier');
  assert.equal(r.code, 0, r.aus);
});

test('Name ohne Kennungen davor, dieselbe Datei nur einmal als Karte', (t) => {
  const parser = 'enum ChatParser {\n' + stueck(chat, '    static let karten = ', '    static let videoEndung') + stueck(chat, '    static func istBild', '    static func istVideo')
    + stueck(chat, '    private static func einmal', '    private static func kartenBloecke').replace('private ', '') + '}\n';
  const helfer = 'enum DateiHelfer {\n' + stueck(chat, '    static func name(_ p: String)', '    static func symbol') + '}\n';
  const r = swiftLauf({ 'Lauf.swift': 'import Foundation\n' + parser + helfer + `
@main struct Lauf { static func main() {
    for n in ["x/c01a27e84 1ce4094bd Druckplatte.3mf", "c01a27e84-Haube.stl", "20261218 Rechnung.pdf", "00_Passprobe.stl", "c01a27e84.pdf", "3f2a37a6-683c-4674-b3a1-e9e838def9c8.pdf", "Hubai-A205-R4.22.zip"] { print(DateiHelfer.name(n)) }
    var g = Set<Data>()
    let eins = "[[datei:a/\\u{c4}.mov]]", zwei = "[[datei:a/A\\u{308}.mov]]"
    precondition(ChatParser.einmal(eins + zwei + eins, &g).utf8.elementsEqual((eins + zwei + "**Ä**").utf8))
    precondition(g.count == 2)
    print(ChatParser.einmal("[[datei:a/B.3mf]]\\nText\\n[[datei:a/B.3mf]] ist der erste [[datei:a/C.3mf]] [[bild:x.png]] [[bild:x.png]] [[frage:B|Ja]]", &g))
    print(ChatParser.einmal("[[datei:a/C.3mf]]", &g))
} }` });
  if (!r) return t.skip('kein Swift hier');
  assert.equal(r.code, 0, r.aus);
  assert.deepEqual(r.aus.trim().split('\n'), ['Druckplatte', 'Haube', '20261218 Rechnung', '00_Passprobe', 'c01a27e84', '3f2a37a6-683c-4674-b3a1-e9e838def9c8', 'Hubai-A205-R4.22',
    '[[datei:a/B.3mf]]', 'Text', '**B** ist der erste [[datei:a/C.3mf]] [[bild:x.png]] [[bild:x.png]] [[frage:B|Ja]]', '**C**']);
});

test('Antippen öffnet das Modell über den ganzen Bildschirm, Unlesbares zeigt weiter iOS', () => {
  assert.match(fenster, /if m\.art == \.modell \{[\s\S]{0,200}modalPresentationStyle = \.overFullScreen/);
  assert.match(fenster, /case \.da\(let datei\) where m\.art == \.modell:\s+ModellAnsicht\(datei: datei\) \{ DateiBild\(datei: datei\) \}/);
  assert.match(ansicht, /allowsCameraControl = true/);
  assert.match(chat, /if stil\.neu, DateiArt\.von\(pfad\) == \.modell \{\s+ModellVorschau\(url: u, symbol: sf\)/);
  assert.match(ansicht, /allowsConstrainedNetworkAccess = false[\s\S]*bytes <= 12_000_000/, 'lädt nichts Großes von selbst');
});

test('Die Zeit steht ganz rechts, der Pfeil davor', () => {
  const regel = stueck(nativ, 'private var hatWeitere:', 'private func sekunden(');
  assert.match(regel, /var hatWeitere: Bool \{ schritte\.count > 1 \|\| schritte\.last\?\.wartet == true \}/);
  assert.match(stueck(nativ, 'private var pfeil: some View', 'var body: some View'), /\.opacity\(hatWeitere \? 1 : 0\)/);
  const zeile = stueck(nativ, 'if ruhig { pfeil }', '.contentShape(Rectangle())');
  assert.match(zeile, /^if ruhig \{ pfeil \}[\s\S]*TimelineView[\s\S]*\.frame\(minWidth: ruhig \? 40 : nil, alignment: \.trailing\)\s+if !ruhig && hatWeitere \{ pfeil \}\s+\}\s+\.padding\(\.vertical, 6\)\.padding\(\.leading, 4\)\.padding\(\.trailing, ruhig \? 0 : 4\)/);
});
