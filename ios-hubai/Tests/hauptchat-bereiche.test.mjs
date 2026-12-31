// Wer sich im Hauptchat der App meldet: Farbe = Bereich, Zeichen = Thread, Ecke = Stand (Antonius 30.12.).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = (p) => readFileSync(new URL(p, import.meta.url), 'utf8');
const datei = lies('../Hubai/HauptchatBereiche.swift'), zeichen = lies('../Gemeinsam/Zeichen.swift');
const teil = (von, bis) => { const a = datei.indexOf(von), b = datei.indexOf(bis); assert.ok(a >= 0 && b > a, von); return datei.slice(a, b); };

test('Die App kennt genau die Stände, die hubai schickt', async () => {
  const { fadenStand } = await import('../../homeserver/hausmeister/hauptchat.mjs');
  const server = new Set([{ marken: { frage: 1 } }, { marken: { fehler: 1 } }, { marken: { laeuft: true } }, { pruefungOffen: true }, { marken: { neu: 1 } }, { stand: 'fertig' }].map((x) => fadenStand(x)));
  assert.deepEqual(new Set(/enum FadenStand[^{]*\{\s*case ([^\n]+)/.exec(datei)[1].split(', ')), server);
});

test('Stand steht nie nur als Farbe da, und jede Fläche zum Tippen ist groß genug', () => {
  assert.equal((teil('private struct StandEcke', '/// Kopf einer Nachricht').match(/punkt\("/g) || []).length, 4);
  for (const [von, bis] of [['struct AbsenderKopf', '/// Unter dem Kopf'], ['struct BereichsLeiste', '/// Tipp auf einen Bereich']]) {
    const t = teil(von, bis); assert.match(t, /minHeight: 44/); assert.match(t, /\.accessibilityLabel\(Text\(verbatim:/);
  }
  assert.match(teil('struct BereichBlatt', '    private func zu('), /minHeight: 56/);
});

const PROBE = `
func p(_ b: Bool, _ t: String) { if !b { print("FEHLER", t); exit(1) } }
@main struct Lauf { static func main() {
  let wege = Zeichen.wege(["haus": "M1 2L3 4", "ton": "M1 1L2 2"]), lila = ["#112233", "#445566"]
  func z(_ id: String) -> [String: Any] { ["id": id, "farbe": lila] }
  func t(_ id: String, _ stand: String?, neu: Bool = false) -> [String: Any] {
    var d: [String: Any] = ["tid": id, "titel": "T" + id, "zeichen": z("haus")]; if let stand { d["stand"] = stand }; if neu { d["neu"] = true }; return d }
  let j: [String: Any] = ["absender": ["haupt/a": ["tid": "a", "titel": "Rechnung", "zeichen": z("haus"), "stand": "fertig"], "app/a": ["tid": "a", "titel": "Karte", "zeichen": z("fehlt"), "stand": "frage", "pid": "app", "bereich": "App"], "haupt/leer": ["tid": "leer", "titel": ""], "haupt/ohne": ["titel": "Ohne Kennung"], "falsch": 3] as [String: Any],
    "bereiche": [["pid": "app", "name": "App", "zeichen": z("ton"), "stand": "frage", "threads": [t("1", "frage"), t("2", "frage"), t("3", "laeuft"), t("4", "pruefung"), t("5", "fertig", neu: true), t("6", "fertig"), t("9", "neu", neu: true), t("7", nil), t("8", "erfunden"), ["tid": ""]]] as [String: Any],
      ["pid": "ohne", "name": "Ohne Zeichen", "zeichen": z("fehlt")] as [String: Any]]]
  let h = HauptchatBild(j, wege: wege)
  p(Set(h.absender.keys) == ["haupt/a", "app/a"], "nur vollständige Absender"); p(h.absender["app/a"]?.zeichen == nil, "ohne Zeichen bleibt der Name")
  p(h.absender["haupt/a"]?.ort(in: "haupt") == "projekt:haupt/a" && h.absender["app/a"]?.ort(in: "haupt") == "projekt:app/a", "gleiche Kennung, eigenes Ziel"); p(h.absender["app/a"]?.ansage == "Karte, App, fragt dich", "Ansage")
  p(h.bereiche.map(\\.id) == ["app"], "Bereich ohne Zeichen fehlt"); let b = h.bereiche[0]
  p(b.kurz == "App" && BereichBild(["pid": "l", "name": "Gestaltung und Bilder für alles", "zeichen": z("ton")], wege: wege)?.kurz == "Gestaltung und Bilder f…", "kurzer Name in der Leiste")
  p(b.threads.count == 9 && b.threads[8].stand == nil && b.threads[0].pid == "app", "Threads, Unbekanntes ohne Ecke")
  p(b.gezeigt(3).bilder.map(\\.id) == ["1", "2", "3"] && b.gezeigt(3).rest == 3, "drei und Rest"); p(b.gezeigt(1).bilder.count == 2 && b.gezeigt(1).rest == 4, "Fragen bleiben sichtbar"); p(b.gezeigt(9).rest == 0, "alles")
  p(b.ansage == "App: T1 fragt dich, T2 fragt dich, T3 arbeitet, T4 wird geprüft, T5 fertig, T9 neues Ergebnis", b.ansage)
  func eins(_ mehr: [String: Any]) -> BereichBild { HauptchatBild(["bereiche": [["pid": "x", "name": "PC", "zeichen": z("ton"), "stand": "frage"].merging(mehr) { $1 }]], wege: wege).bereiche[0] }
  p(eins(["selbst": true, "threads": [t("5", "neu")]]).ansage == "PC, fragt dich: T5 neues Ergebnis" && eins(["selbst": true]).ansage == "PC, fragt dich" && !eins([:]).selbst && eins([:]).ansage == "PC, fragt dich", "Der Bereich fragt selbst")
  let k = h.koepfe([("1", "haupt/a"), ("2", nil), ("3", "haupt/a"), ("4", "haupt/a"), ("5", "app/a"), ("6", "weg"), ("7", "app/a")])
  p(Set(k.keys) == ["1", "3", "4", "5", "7"], "nur bekannte Absender"); p(k["1"]?.zeigen == true && k["1"]?.stand == nil, "alte Nachricht ohne Stand")
  p(k["3"]?.zeigen == true && k["3"]?.stand == .fertig && k["4"]?.zeigen == false && k["4"]?.stand == nil, "Folge hat einen Kopf"); p(k["5"]?.stand == nil && k["7"]?.stand == .frage, "nur die neueste")
  p(h.koepfe([]).isEmpty && HauptchatBild.leer.koepfe([("1", "haupt/a")]).isEmpty, "leer"); p(HauptchatBild(["absender": 1, "bereiche": "x"], wege: wege) == .leer, "Unsinn"); p(HauptchatBild(j, wege: wege) == h, "gleich")
  // Fortschritt: nur vollständige Angaben, jeder Thread einmal, ein fertiger hat keinen laufenden Punkt mehr
  let k1: [String: Any] = ["ort": "haupt/a", "tid": "a", "titel": "Karte", "zeichen": z("haus"), "stand": "laeuft", "fertig": 1, "alle": 3, "jetzt": "Schritt 2", "bei": "9-hubai"]
  func mit(_ d: [String: Any]) -> [String: Any] { k1.merging(d) { $1 } }
  let fort: [String: Any] = ["fortschritt_pfade": ["haus": "M1 2L3 4"], "fortschritte": [k1, k1, mit(["ort": "app/a", "pid": "app", "bereich": "App", "stand": "frage", "bei": ""]), mit(["ort": "haupt/b", "stand": "fertig", "fertig": 3]), mit(["ort": "x/1", "alle": 0]), mit(["ort": "x/2", "fertig": 4]), mit(["ort": "x/3", "titel": ""]), mit(["ort": ""]), [:]]]
  let fl = FortschrittBild.liste(fort) ?? []
  p(fl.map(\\.id) == ["haupt/a", "app/a", "haupt/b"], "nur vollständige Karten"); p(fl[0].zahl == "1 von 3" && fl[0].jetzt == "Schritt 2" && fl[0].bei == "9-hubai" && fl[0].wo == nil && fl[0].faden.zeichen != nil, "Zahl und Stelle")
  p(fl[1].wo == "App" && fl[1].faden.ort(in: "haupt") == "projekt:app/a" && fl[1].ansage == "Karte, App, 1 von 3 erledigt, fragt dich, gerade: Schritt 2", fl[1].ansage); p(fl[2].jetzt == nil && fl[2].wo == "fertig", "fertig")
  p(FortschrittBild.liste([:]) == nil && FortschrittBild.liste(["fortschritte": "x"]) == nil && FortschrittBild.liste(["fortschritte": [[String: Any]]()]) == [], "ohne Angabe bleibt es, leer räumt auf")
  let pl = FortschrittPunkt.liste([["text": "A", "stand": "fertig"], ["text": "B", "stand": "laeuft"], ["text": "C"], ["text": ""], ["stand": "offen"]])
  p(pl.map(\\.ansage) == ["Erledigt: A", "Gerade: B", "Offen: C"] && FortschrittPunkt.liste(nil).isEmpty, "Punkte")
  print("fertig") } }`;
const GERUEST = `import Foundation
struct Path: Equatable { var z: [String] = []; var isEmpty: Bool { z.isEmpty }
  mutating func move(to p: CGPoint) { z.append("M\\(p)") }; mutating func addLine(to p: CGPoint) { z.append("L\\(p)") }
  mutating func addCurve(to p: CGPoint, control1 a: CGPoint, control2 b: CGPoint) { z.append("C\\(a)\\(b)\\(p)") }; mutating func closeSubpath() { z.append("Z") } }
enum Grund { static func ui(_ h: String?) -> Int? { h?.count == 7 && h?.first == "#" ? 1 : nil } }
`;
test('Absender, Reihenfolge, Stand und Leiste kommen richtig an', { timeout: 300_000 }, (t) => {
  const kern = zeichen.slice(zeichen.indexOf('struct Zeichen:'), zeichen.indexOf('struct ZeichenBild:'));
  const r = swiftLauf({ 'Probe.swift': GERUEST + kern + teil('/// Der eine Stand in der Ecke', '// MARK: - Farben') + PROBE });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-2500)); assert.match(r.aus, /fertig/);
});

test('Aufgeklappte Karte: Bei Fehlern fragt sie immer seltener, und gibt es den Thread nicht mehr, gar nicht', (t) => {
  const holen = teil('    @MainActor private func holen() async', '/// Unter dem Kopf: je Bereich').replace('private func', 'func').replace(/\}\s*$/, '')
    .replace('try? await Task.sleep(nanoseconds: pause * 1_000_000_000)', 'pausen.append(pause); if pausen.count == ende { Netz.code = nil }');
  const code = `import Foundation
enum SendeFehler { static let domain = "hubai" }
enum Netz { nonisolated(unsafe) static var code: Int? = nil; nonisolated(unsafe) static var fragen = 0 }
enum HubaiAPI { static func post(_ a: String, _ d: [String: Any]) async throws -> [String: Any] { Netz.fragen += 1; if let c = Netz.code { throw NSError(domain: "hubai", code: c) }; return ["checkliste": ["Eins"]] } }
enum FortschrittPunkt { static func liste(_ d: Any?) -> [String] { d as? [String] ?? [] } }
struct Bild { let id = "haupt01/eigen01" }
@MainActor final class Karte { let bild = Bild(); var punkte: [String]? = ["alt"]; var hinweis: String?; var pausen: [UInt64] = []; let ende = 7
${holen}
}
@main struct Probe { @MainActor static func main() async {
  let a = Karte(); Netz.code = 500; await a.holen()
  precondition(a.pausen == [3, 6, 12, 24, 48, 60, 60] && a.punkte == ["Eins"] && a.hinweis == nil && Netz.fragen == 8)
  let b = Karte(); Netz.code = 404; Netz.fragen = 0; await b.holen()
  precondition(Netz.fragen == 1 && b.pausen.isEmpty && b.punkte == nil && b.hinweis == "Diesen Thread gibt es nicht mehr.")
} }`;
  const r = swiftLauf({ 'Karte.swift': code });
  if (!r) return t.skip('Swift fehlt');
  assert.equal(r.code, 0, r.aus);
});
