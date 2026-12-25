// Die kleinen farbigen Symbole (Antonius 25.12.): hubai schickt Linien und Farben, die App zeichnet sie nur.
import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const zeichen = readFileSync(new URL('../Gemeinsam/Zeichen.swift', import.meta.url), 'utf8');
const bausteine = readFileSync(new URL('../Hubai/Bausteine.swift', import.meta.url), 'utf8');
const extras = readFileSync(new URL('../Hubai/ChatExtras.swift', import.meta.url), 'utf8');
const wahl = readFileSync(new URL('../Hubai/SymbolWahl.swift', import.meta.url), 'utf8');

test('Ohne Symbole bleibt die Spalte weg, mit Symbolen stehen alle Titel auf einer Linie', () => {
  assert.match(bausteine, /if mitZeichen \{\s+ZStack \{ if let zeichen \{ ZeichenBild\.Feld\([^\n]*\.frame\(width: symbol, height: symbol\)/);
  assert.match(extras, /symbole = alle\.contains \{ \$0\.zeichen != nil \}/);
  assert.match(zeichen, /\.accessibilityHidden\(true\)/, 'der Titel sagt schon alles');
  for (const feld of ['j["zeichen_pfade"]', 'g["zeichen"]', 't["zeichen"]', 'p["zeichen"]']) assert.ok(extras.includes(feld), feld);
});

test('„Symbol ändern“ erscheint erst, wenn hubai es kann, und schickt nur, was er geändert hat', () => {
  assert.match(extras, /let an = j\["zeichen_aendern"\] as\? Bool == true/);
  assert.equal(extras.match(/SymbolMenue\(titel: [^)]*da: liste\.zeichenAendern\)/g)?.length, 2, 'Projekte und Threads');
  assert.match(extras, /if neu, liste\.zeichenAendern \{\s+Button \{ symbolFuer = SymbolZiel\(art: \.chat/);
  assert.match(wahl, /if da \{\s+content\.contextMenu/);
  assert.match(wahl, /if let symbol, symbol != ziel\.zeichen\?\.id \{ neu\["zeichen"\] = symbol \}\s+if let farbe, farbe != auswahl\?\.farbe\(von: ziel\.zeichen\)\?\.id \{ neu\["farbe"\] = farbe \}\s+if neu\.isEmpty \{ schliessen\(\) \}/);
  assert.match(wahl, /sichern\(\["zeichen": NSNull\(\), "farbe": NSNull\(\)\]\)/);
});

const geht = (b, a) => spawnSync(b, a, { stdio: 'ignore' }).status === 0;
test('Nur feste M, L, C und Z werden gezeichnet, alles andere ist kein Symbol', { timeout: 300_000 }, (t) => {
  const selbst = geht('swiftc', ['--version']), docker = !selbst && geht('docker', ['image', 'inspect', 'swift:6.0']);
  if (!selbst && !docker) return t.skip('Kein Swift-Übersetzer');
  const kern = zeichen.slice(zeichen.indexOf('struct Zeichen:'), zeichen.indexOf('struct ZeichenBild:')) + wahl.slice(wahl.indexOf('struct SymbolAuswahl:'), wahl.indexOf('struct SymbolBlatt:'));
  const quelle = `import Foundation
struct Path: Equatable { var z: [String] = []; var isEmpty: Bool { z.isEmpty }
  mutating func move(to p: CGPoint) { z.append("M\\(p.x) \\(p.y)") }
  mutating func addLine(to p: CGPoint) { z.append("L\\(p.x) \\(p.y)") }
  mutating func addCurve(to p: CGPoint, control1 a: CGPoint, control2 b: CGPoint) { z.append("C\\(a.x) \\(a.y) \\(b.x) \\(b.y) \\(p.x) \\(p.y)") }
  mutating func closeSubpath() { z.append("Z") } }
enum Grund { static func ui(_ h: String?) -> Int? { h?.count == 7 && h?.first == "#" ? 1 : nil } }
${kern}
func p(_ b: Bool, _ t: String) { if !b { print("FEHLER", t) } }
p(Zeichen.linie("M3 4L5.5 -6C1 2,3 4 5 6Z M0 0 L-1-2")?.z == ["M3.0 4.0", "L5.5 -6.0", "C1.0 2.0 3.0 4.0 5.0 6.0", "Z", "M0.0 0.0", "L-1.0 -2.0"], "gelesen")
p(Zeichen.linie("M1 2 3 4 5 6")?.z == ["M1.0 2.0", "L3.0 4.0", "L5.0 6.0"], "weitere Paare sind Linien")
for s in ["", " ", "L1 2", "M1", "M1 2L3", "M1 2 C1 2 3 4", "M1 2 Q1 2 3 4", "m1 2", "M1 2Z3 4", "M1..2 3", "M1e9 2", "M999 2", "M- 1 2", "<svg>", String(repeating: "M1 2", count: 2000)] { p(Zeichen.linie(s) == nil, "abgewiesen: " + String(s.prefix(20))) }
let w = Zeichen.wege(["haus": "M1 2L3 4", "kaputt": "x"])
p(w.count == 1 && Zeichen.wege(nil).isEmpty && Zeichen.wege(["a": 1]).isEmpty, "Wege")
p(Zeichen(["id": "haus", "farbe": ["#112233", "#445566"]], wege: w)?.dunkel == "#445566", "Symbol")
for r in [["id": "fehlt", "farbe": ["#112233", "#445566"]], ["id": "haus"], ["id": "haus", "farbe": ["#112233"]], ["id": "haus", "farbe": ["rot", "#445566"]]] as [[String: Any]] { p(Zeichen(r, wege: w) == nil, "unvollständig") }
let roh: [String: Any] = ["zeichen_pfade": ["haus": "M1 2L3 4", "kaputt": "x"], "gruppen": [["name": "Zuhause", "zeichen": [["id": "haus", "name": "Haus"], ["id": "kaputt", "name": "Kaputt"], ["id": "fehlt"]]], ["name": "Leer", "zeichen": [] as [Any]] as [String: Any]], "farben": [["id": "rot", "name": "Rot", "farbe": ["#aa0000", "#FF6666"]], ["id": "x", "farbe": ["rot"]]]]
let au = SymbolAuswahl(roh)
p(au?.gruppen.map(\\.name) == ["Zuhause"] && au?.gruppen.first?.symbole.map(\\.id) == ["haus"] && au?.farben.map(\\.id) == ["rot"], "Auswahl ohne Kaputtes")
p(au?.farbe(von: Zeichen(["id": "haus", "farbe": ["#AA0000", "#ff6666"]], wege: w))?.id == "rot" && au?.farbe(von: nil) == nil && au?.symbol("haus")?.name == "Haus" && au?.symbol(nil) == nil, "Farbe am Paar erkannt")
p(SymbolAuswahl([:]) == nil && SymbolAuswahl(["gruppen": roh["gruppen"]!, "farben": roh["farben"]!]) == nil, "ohne Linien keine Auswahl")
print("fertig")
`;
  const ordner = mkdtempSync(join(tmpdir(), 'zeichen-'));
  try {
    writeFileSync(join(ordner, 'main.swift'), quelle);
    const bauen = 'swiftc -swift-version 5 -suppress-warnings main.swift -o /tmp/zeichen && /tmp/zeichen';
    const r = selbst ? spawnSync('sh', ['-c', bauen], { cwd: ordner, encoding: 'utf8' }) : spawnSync('docker', ['run', '--rm', '--network', 'none', '-v', ordner + ':/w:ro', '-w', '/w', 'swift:6.0', 'sh', '-c', bauen], { encoding: 'utf8' });
    assert.equal(r.stdout + r.stderr, 'fertig\n');
  } finally { rmSync(ordner, { recursive: true, force: true }); }
});
