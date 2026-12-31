import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = pfad => readFileSync(new URL('../' + pfad, import.meta.url), 'utf8');
const ui = lies('Hubai/ChatExtras.swift');
function teil(von, bis, text = ui) {
  const a = text.indexOf(von), b = text.indexOf(bis, a);
  assert.ok(a >= 0 && b > a, von);
  return text.slice(a, b);
}
const listen = teil('static func eintraege(_ j:', 'func threadStandLeeren()');

test('Jeder Listenabruf aktualisiert nur seine eigenen Kugeln, ohne zusätzliche Abfragen', () => {
  assert.deepEqual([...listen.matchAll(/HubaiAPI\.post\("(\w+)"/g)].map(m => m[1]), ['chats', 'projekte']);
  assert.match(listen, /post\("projekte", \["mitAutomationen": true\]\)/, 'sonst sagt hubai nicht, was zu den Automationen gehört');
  assert.equal((listen.match(/guard !Task\.isCancelled, nr == listenAbruf/g) || []).length, 2);
  assert.doesNotMatch(listen, /Task\.sleep|\.sucheAktualisieren\(|while |Timer\(/);
  assert.match(listen, /chatsMarken\.laeuft = false[^]*c\.marken\.laeuft = false[^]*trefferAktivitaet\(\)/);
  assert.match(listen, /projekteMarken\.laeuft = false[^]*projektMarken\.mapValues[^]*m\.laeuft = false/);
  assert.match(ui, /private func loeschschutz\(_ c: ChatEintrag\) -> Bool \{ liste\.laeuft\.contains\(c\.id\) \|\| \(c\.id == aktuell && laeuftHier\)/);
});

test('Swift prüft befüllte Listen, Gruppen, Suche, Teilausfall, verspätete Antworten und Wiederverbindung', t => {
  const code = [
    'import Foundation',
    'enum ChatNachricht { static func ganz(_ wert: Any?) -> Int? { wert as? Int } }',
    'struct Zeichen: Equatable { let name: String; static func wege(_ d: Any?) -> Int { 0 }; init?(_ d: Any?, wege: Int) { guard let n = d as? String else { return nil }; name = n } }',
    teil('struct Marken:', '/// Die kleine Zahl.', lies('Hubai/Bausteine.swift')),
    teil('struct ChatEintrag:', '/// Ein Thread in der Liste'),
    teil('extension ProjektGruppe {', '@MainActor\nfinal class ChatListe:'),
    '@MainActor enum HubaiAPI {',
    '  static var daten: [String:[String:Any]] = [:]',
    '  static var vorAntwort: (@MainActor () async -> Void)?',
    '  static func post(_ art: String, _ d: [String:Any]) async throws -> [String:Any] {',
    '    let antwort = daten[d["suche"] == nil ? art : "suche"]',
    '    let warten = vorAntwort; vorAntwort = nil; await warten?()',
    '    guard let antwort else { throw URLError(.notConnectedToInternet) }; return antwort',
    '  }',
    '}',
    '@MainActor final class Liste {',
    teil('@Published var chats: [ChatEintrag]', '/// Threads des Projekts'),
    teil('var projektGruppen:', '@Published private(set) var laeufe:'),
    listen, teil('func suchen(_ text:', '\n}'),
    '}',
    '@main struct Probe { @MainActor static func main() async {',
    '  let l = Liste(); var w = ProjektAuswahl()',
    '  let marke: [String:Any] = ["laeuft":true,"neu":3,"prozent":40]',
    '  let summe = ["chats":marke,"projekte":marke]',
    '  let chat: [String:Any] = ["id":"a","titel":"Probe","marken":marke,"zeichen":"a"]',
    '  let chats: [String:Any] = ["gespraeche":[chat],"laeuft":["a"],"marken_summe":summe]',
    '  let p: [String:Any] = ["id":"p","name":"Werkstatt","marken":["frage":1]]',
    '  let kind: [String:Any] = ["id":"k","name":"Probe","bereichVon":"p","marken":marke,"zeichen":"k"]',
    '  let projekte: [String:Any] = ["projekte":[p,kind],"marken_summe":summe]',
    '  var fund = chat; fund["treffer"] = "Textfund"',
    '  let gut = ["chats":chats,"projekte":projekte,"suche":["gespraeche":[fund]] as [String:Any]]',
    '  HubaiAPI.daten = [:]',
    '  HubaiAPI.vorAntwort = { withUnsafeCurrentTask { $0?.cancel() } }',
    '  await Task { @MainActor in await l.laden() }.value',
    '  precondition(!l.geladen && !l.ladeFehler && !l.projekteFehler)',
    '  await l.laden(); precondition(l.geladen && l.ladeFehler && l.projekteFehler)',
    '  HubaiAPI.daten = gut; await l.laden(); l.suchen("Probe"); await l.trefferLaden(l.suchlauf, chats:true)',
    '  precondition(l.chatsDa && l.projekteDa)',
    '  @MainActor func pruefe(_ c: Bool, _ p: Bool) {',
    '    precondition(l.chatsDa && l.projekteDa && l.laeuft == ["a"])',
    '    precondition(l.chats.first?.titel == "Probe" && l.chats.first?.zeichen?.name == "a")',
    '    precondition(l.chats.first?.marken.laeuft == c && l.chatsMarken.laeuft == c && l.chatsMarken.neu == 3)',
    '    precondition(l.treffer?.first?.treffer == "Textfund" && l.treffer?.first?.marken.laeuft == c)',
    '    precondition(l.treffer?.first?.marken.gesprochen.contains("Hubai überlegt") == c)',
    '    precondition(l.passendeProjekte.first?.id == "k" && l.projektZeichen["k"]?.name == "k")',
    '    let m = l.projektMarken, gruppe = l.projektGruppen[0].summe(m)',
    '    precondition(gruppe.laeuft == p && gruppe.neu == 3 && gruppe.frage == 1)',
    '    precondition(m["k"]?.laeuft == p && m["k"]?.prozent == 40 && l.projekteMarken.laeuft == p && l.projekteMarken.neu == 3)',
    '    precondition(w.kugelZiele(l.projektGruppen,bis:50,marken:m).isEmpty == !p)',
    '  }',
    '  pruefe(true,true); HubaiAPI.daten["projekte"] = nil; await l.laden(); pruefe(true,false)',
    '  w.klappen("p"); HubaiAPI.daten = ["projekte":projekte]; await l.laden(); pruefe(false,true)',
    '  HubaiAPI.daten = [:]; await l.laden(); pruefe(false,false)',
    '  precondition(l.chatsDa && l.projekteDa)',
    '  HubaiAPI.daten = gut; await l.laden(); pruefe(true,true)',
    '  HubaiAPI.daten = ["chats":["gespraeche":[] as [Any]],"projekte":["projekte":[["id":"k"]]]]; await l.laden(); pruefe(false,false)',
    '  HubaiAPI.daten = gut; HubaiAPI.vorAntwort = { HubaiAPI.daten = [:]; await l.laden() }',
    '  await l.laden(); pruefe(false,false)',
    '  HubaiAPI.daten = gut; await l.laden(); pruefe(true,true)',
    '  HubaiAPI.vorAntwort = { HubaiAPI.daten = [:]; await l.laden() }',
    '  await l.trefferLaden(l.suchlauf, chats:true)',
    '  precondition(l.treffer?.first?.marken.laeuft == false && l.laeuft == ["a"])',
    // Zeitpläne und Daueraufgaben: keine Zeile, keine Zahl oben, auch keine Kugel. Alles andere bleibt.
    '  let uhr: [String:Any] = ["id":"z","name":"Zeitpläne","automationsverlauf":true,"marken":["fehler":2,"neu":1,"laeuft":true] as [String:Any]]',
    '  func antwort(_ laufend: Int) -> [String:Any] { ["projekte":[p,kind,uhr],"marken_summe":["projekte":["frage":1,"neu":4,"fehler":2,"laeuft":laufend]]] }',
    '  HubaiAPI.daten = ["chats":chats,"projekte":antwort(2)]; await l.laden(); l.suchen("Zeit")',
    '  precondition(l.projekte.map(\\.id) == ["p","k"] && l.passendeProjekte.isEmpty && l.projekteMarken == Marken(frage: 1, neu: 3, laeuft: true))',
    '  HubaiAPI.daten["projekte"] = antwort(1); await l.laden(); precondition(l.projekteMarken == Marken(frage: 1, neu: 3))',
    '} }',
  ].join('\n').replaceAll('@Published ', '');
  const r = swiftLauf({'Listen.swift': code, 'Projekte.swift': lies('Gemeinsam/ProjektInfo.swift').split('#if canImport')[0]});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-2400));
});
