import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const quelle = readFileSync(new URL('../Hubai/ChatProjekt.swift', import.meta.url), 'utf8');
const stand = quelle.slice(quelle.indexOf('private struct ThreadSchrittStand'));
const blatt = quelle.slice(quelle.indexOf('struct ThreadSchritteBlatt:'), quelle.indexOf('private struct ThreadSchrittStand'));
const abfrage = blatt.slice(blatt.indexOf('private func beobachten()'), blatt.indexOf('\n}', blatt.indexOf('private func beobachten()')));

test('Schritte und aktueller Hinweis bleiben getrennt. Das Blatt folgt nur dem geöffneten Thread', () => {
  assert.match(blatt, /let schritte = passt \? anzeige\.schritte : \[\]/);
  assert.match(blatt, /\.safeAreaInset\(edge: \.top, spacing: 0\) \{\s+if passt, let hinweis = anzeige\.hinweis/);
  assert.doesNotMatch(blatt, /schritte\.isEmpty/);
  assert.match(blatt, /if anzeige\.erneut[^]*Button\("Erneut versuchen"\)[^]*anzeige\.neuVersuchen\(\)\s+versuch \+= 1/);
  assert.match(blatt, /\.task\(id: versuch\) \{ await beobachten\(\) \}/);
  assert.match(blatt, /!modell\.gesperrt && modell\.menueStand == ziel/);
  assert.match(blatt, /\.onChange\(of: passt\) \{ if !\$0 \{ schliessen\(\) \} \}/);
  assert.match(abfrage, /while !Task\.isCancelled && passt[^]*"projekt-live", \["pid": pid, "tid": tid\], frist: 20[^]*guard !Task\.isCancelled, passt, let pause = anzeige\.uebernehmen\(j\) else \{ return \}/);
  assert.match(abfrage, /Task\.sleep\(nanoseconds: pause\) \} catch \{ return \}/);
});

test('Swift prüft Pausen, Folgefehler, Laufwechsel und späte Antworten ohne Gerät und Netz', t => {
  const swift = [
    'import Foundation\nimport CoreFoundation', stand,
    '@MainActor private enum HubaiAPI {',
    '  static var danach: () -> Void = {}',
    '  static func post(_ teil: String, _ daten: [String: Any], frist: TimeInterval) async throws -> [String: Any] {',
    '    danach(); return ["laeuft": false, "schritte": [] as [Any]]',
    '  }',
    '}',
    '@MainActor private final class Blatt {',
    '  var passt = true, anzeige = ThreadSchrittStand()',
    '  var modell = (ort: (pid: "p" as String?, tid: "t" as String?), titel: "Test")',
    '  func schliessen() { passt = false }',
    '  func starten() async { await beobachten() }', abfrage,
    '}',
    '@main struct Probe {',
    '  @MainActor static func main() async {',
    '    var s = ThreadSchrittStand()',
    '    let basis: [String: Any] = ["laeuft":true, "abrufWartet":false, "wartetAufEigenesJa":false, "schritte":[] as [Any]]',
    '    func mit(_ zusatz: [String: Any]) -> [String: Any] { basis.merging(zusatz) { _, neu in neu } }',
    '    let pause = mit(["abrufWartet":true]), ja = mit(["wartetAufEigenesJa":true])',
    '    let aktiv = mit(["schritte":[["art":"text","was":"Eins"],["art":"werkzeug","name":"Probe","was":"Zwei"]]])',
    '    precondition(s.uebernehmen(pause) == 5_000_000_000 && s.hinweis?.contains("Abruf") == true)',
    '    precondition(s.uebernehmen(ja) == 5_000_000_000 && s.hinweis == "Wartet auf dein Ja")',
    '    precondition(s.uebernehmen(basis) == 2_500_000_000 && s.hinweis == "Noch keine Schritte")',
    '    precondition(s.uebernehmen(aktiv) != nil && s.hinweis == nil && s.schritte.count == 2)',
    '    let alt = s.schritte',
    '    precondition(s.uebernehmen(pause) != nil && s.hinweis?.contains("Abruf") == true && s.schritte == alt)',
    '    precondition(s.uebernehmen(ja) != nil && s.hinweis == "Wartet auf dein Ja" && s.schritte == alt)',
    '    precondition(s.uebernehmen(nil) == 2_000_000_000 && s.schritte == alt && s.hinweis?.contains("nicht abrufbar") == true)',
    '    precondition(s.uebernehmen([:]) == 4_000_000_000 && !s.erneut)',
    '    precondition(s.uebernehmen(["laeuft":true]) == nil && s.erneut && s.schritte == alt)',
    '    s.neuVersuchen(); precondition(!s.erneut && s.schritte == alt)',
    '    let falsch: [[String:Any]] = [["laeuft":true,"schritte":[] as [Any]],mit(["laeuft":0]),mit(["abrufWartet":1]),mit(["wartetAufEigenesJa":"false"]),mit(["schritte":[NSNull()]]),mit(["schritte":[["art":"text"]]]),mit(["seit":true])]',
    '    for j in falsch {',
    '      precondition(s.uebernehmen(j) == 2_000_000_000 && s.hinweis?.contains("nicht abrufbar") == true && s.schritte == alt)',
    '      precondition(s.uebernehmen(aktiv) != nil && !s.erneut && s.hinweis == nil)',
    '    }',
    '    precondition(s.uebernehmen(["laeuft":false,"schritte":[] as [Any]]) == nil && s.hinweis == "Gerade läuft hier nichts." && s.schritte == alt && !s.erneut)',
    '    var lauf = aktiv; lauf["seit"] = 1; _ = s.uebernehmen(lauf)',
    '    lauf = pause; lauf["seit"] = 2; _ = s.uebernehmen(lauf)',
    '    precondition(s.schritte.isEmpty && s.hinweis?.contains("Abruf") == true)',
    '    let wechsel = Blatt(); HubaiAPI.danach = { wechsel.passt = false }; await wechsel.starten()',
    '    precondition(wechsel.anzeige.hinweis == "Lädt …")',
    '    let abbruch = Blatt(); HubaiAPI.danach = { withUnsafeCurrentTask { task in if let task { task.cancel() } } }',
    '    await Task { await abbruch.starten() }.value',
    '    precondition(abbruch.anzeige.hinweis == "Lädt …")',
    '  }',
    '}',
  ].join('\n');
  const r = swiftLauf({ 'Schritte.swift': swift });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-2400));
});
