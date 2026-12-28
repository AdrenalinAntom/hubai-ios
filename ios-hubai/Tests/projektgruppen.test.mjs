import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
import { swiftLauf } from './uebersetzen.mjs';

const lies = name => readFileSync(new URL('../' + name + '.swift', import.meta.url), 'utf8');
const ui = lies('Hubai/ChatExtras'), teile = lies('Hubai/Bausteine');

test('iPhone-Startliste übergibt auch die aufgeklappte fünfte Gruppe an den richtigen nativen Chat', async () => {
  const web = readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/hubai-app.js', import.meta.url), 'utf8');
  const abschnitt = (von, bis) => {
    const i = web.indexOf(von), j = web.indexOf(bis, i + von.length);
    assert.ok(i >= 0 && j > i, von);
    return web.slice(i, j);
  };
  const start = lies('Hubai/HubaiApp').match(/WKUserScript\(source: "([^"]+HUBAI_EINCHAT[^"]+)", injectionTime: \.atDocumentStart/)[1];
  const projekte = Array.from({ length: 5 }, (_, i) => ({ id: 'p' + i, zeit: 10 - i }));
  projekte.push({ id: 'kind', bereichVon: 'p4', zeit: 1 });
  let laedt = false;
  const ziele = [];
  const fenster = { scrollTop: 0, getBoundingClientRect: () => ({ top: 0, bottom: 224 }) };
  const kopf = { dataset: { pjgruppe: 'p4' }, parentElement: fenster };
  const box = {
    contains: () => false,
    set innerHTML(html) {
      assert.match(html, /data-pjgruppe="p4"/);
      this.zeilen = [...html.matchAll(/data-recent="([^"]+)"/g)].map(([, recent]) => ({
        dataset: { recent }, hasAttribute: () => false
      }));
      fenster.scrollTop = 0;
    }
  };
  const laden = runInNewContext([
    start,
    abschnitt('const EIN_CHAT =', 'if (NATIV_LEISTE)'),
    abschnitt('function pjGruppen(', 'const pjOffen='),
    abschnitt('let pjWechselUm=', 'function pjArbeitet('),
    abschnitt('function pjZeilen(', 'async function projekteSeite('),
    abschnitt('function zuletztEintraege(', 'function zuletztSichtbar('),
    abschnitt('const wechsel=async ziel=>', "const kern=$('.hubKern'"),
    'const pjOffen={start:new Set()}; let zuletztRueckkehr=null;',
    'function gehe(z) { if (chatNativ(z)) ziele.push(chatOrt(z)); }',
    '() => zuletztMalen(box,wechsel,{ch:{},pj:{projekte}})'
  ].join('\n'), {
    window: {}, document: { documentElement: { classList: { add() {} } } }, NATIV: true, neuAn: () => true,
    projekte, ziele, box, h: x => x, pjAnzeige: x => x, markenSumme: () => ({}), listenZeile: x => x.attr + x.name,
    $: () => fenster, $$: s => s === '[data-pjgruppe]' ? [kopf] : box.zeilen,
    startSatz() {}, pjArbeitBinden() {}, pjKugelnAnhalten() {}, pjKugelStart() {}, pjKugelGleiten() {},
    LISTEN: {pjSeit:0,chSeit:0}, performance: { now: () => 1 }, history: { replaceState() {} }, location: { href: '' },
    alsTab: false, imBlatt: false, ta: { _entwurf: true }, anh: { laedt: () => laedt, ladeHinweis() {} },
    Unterwegs: { in: () => [] }
  });
  laden();
  assert.equal(box.zeilen.length, 4);
  fenster.scrollTop = 56;
  kopf.onclick();
  assert.equal(fenster.scrollTop, 56);
  projekte[5].name = 'Neuer Titel';
  laden();
  assert.deepEqual(box.zeilen.map(b => b.dataset.recent), ['p0', 'p1', 'p2', 'p3', 'p4', 'kind']);
  assert.equal(fenster.scrollTop, 56);
  laedt = true;
  await box.zeilen[5].onclick();
  assert.deepEqual(ziele, []);
  laedt = false;
  for (const knopf of box.zeilen.slice(4)) await knopf.onclick();
  assert.deepEqual(ziele, ['projekt:p4', 'projekt:kind']);
});

test('Nur der Gruppenkopf klappt, jede Projektzeile öffnet ihre eigene ID und behält die Symbolwahl', () => {
  const zeile = ui.slice(ui.indexOf('private func projektZeile('), ui.indexOf('private func laeuft(_ c:'));
  const [kopf, ziel] = zeile.split('case .ziel(let p, let stufe):');
  assert.match(kopf, /ProjektGruppenKopf\(projekt: p, zeichen: liste\.projektZeichen\[p\.id\][^]*marken: offen \? Marken\(\) : g\.summe\(liste\.projektMarken\)/);
  assert.match(kopf, /withAnimation\(gruppenRuhig \? nil : \.easeInOut\(duration: 0\.34\)\) \{ auswahl\.klappen\(p\.id\) \}/);
  assert.doesNotMatch(kopf, /waehlen\(|HubaiAPI|projektAnlegen/);
  assert.match(ziel, /ListenZeile\(titel: p\.name, marken: liste\.projektMarken\[p\.id\][^]*fund: stufe == \.haupt \? "Hauptprojekt" : nil/);
  assert.match(ziel, /gemeint: gemeint == p\.id\) \{ waehlen\("projekt:" \+ p\.id, p\.name\) \}/);
  assert.match(ziel, /SymbolMenue\(titel: p\.name, da: liste\.zeichenAendern\)[^]*SymbolZiel\(art: \.projekt, id: p\.id/);
  assert.match(ui, /var projektListe: \[ProjektInfo\] \{\s+projektGruppen\.flatMap \{ \[\$0\.haupt\] \+ \$0\.bereiche \}/);
  assert.match(ui, /liste\.projektListe\.map \{ \(\$0\.id, \$0\.name, liste\.projektMarken\[\$0\.id\]/);
  assert.match(lies('Hubai/Geteiltes'), /sucht \? liste\.passendeProjekte : liste\.projektListe/);
});

test('Nur eine Projektkugel gleitet, ruhig und in der Suche bleibt sie am jeweiligen Eintrag', () => {
  assert.match(ui, /@Namespace private var gruppenRaum\s+@Environment\(\\\.accessibilityReduceMotion\) private var systemRuhe\s+private var gruppenRuhig: Bool \{ stil\.wenigBewegung \|\| systemRuhe \}/);
  assert.match(ui, /gruppenRuhig \|\| sucht \? \[:\] : auswahl\.kugelZiele\(alle, bis: projektAnzahl, marken: liste\.projektMarken\)/);
  assert.match(ui, /kugeln\[zeile\.id\]\.map \{ GruppenKugel\(ziel: \$0, raum: gruppenRaum, wenigBewegung: gruppenRuhig\) \}/);
  assert.equal(ui.match(/gruppenKugel: kugel/g).length, 2, 'nur Kopf und Projektzeile');
  assert.match(teile, /struct GruppenKugel: View[^]*matchedGeometryEffect\(id: ziel, in: raum, properties: \.position\)\s+\.transition\(\.identity\)/);
  assert.equal(teile.match(/if marken\.laeuft, let gruppenKugel \{ gruppenKugel \}\s+else if marken\.laeuft \{ PulsKugel/g).length, 2);
});

test('Der Gruppenknopf hat eine große Tippfläche, Symbol, Pfeil und eine vollständige Ansage', () => {
  const kopf = teile.slice(teile.indexOf('struct ProjektGruppenKopf:'), teile.indexOf('// MARK: - Schwebender Kopf'));
  assert.match(kopf, /Button\(action: klappen\)[^]*ZeichenBild\.Feld[^]*ProjektIcon\(info: projekt/);
  assert.match(kopf, /PulsKugel[^]*MarkenZahl[^]*offen \? "chevron\.down" : "chevron\.forward"/);
  assert.match(kopf, /minHeight: 56[^]*contentShape\(Rectangle\(\)\)/);
  assert.match(kopf, /accessibilityLabel\(Text\(verbatim: "Projektgruppe " \+ projekt\.name\)\)[^]*"Aufgeklappt" : "Zugeklappt", marken\.gesprochen/);
  assert.match(kopf, /accessibilityAddTraits\(hier \? \[\.isButton, \.isHeader, \.isSelected\]/);
});

test('Echte Swift-Auswahl mit ruhenden Kindern, Suche, Gruppenwechsel und Sprung hinter Seite eins', t => {
  const modell = ui.slice(ui.indexOf('extension ProjektGruppe {'), ui.indexOf('@MainActor\nfinal class ChatListe:'));
  const marken = teile.slice(teile.indexOf('struct Marken:'), teile.indexOf('/// Die kleine Zahl.'));
  const probe = [
    'import Foundation', 'enum ChatNachricht { static func ganz(_ wert: Any?) -> Int? { wert as? Int } }',
    marken, modell,
    '@main struct Probe { static func main() {',
    'func p(_ id: String, _ von: String? = nil) -> ProjektInfo { ProjektInfo(id: id, name: "Gleich", bereichVon: von) }',
    'let alle = [p("c","h"),p("allein"),p("a","h"),p("b","h"),p("h"),p("s","u"),p("u"),p("waise","weg")]',
    'let gruppen = ProjektGruppe.aus(alle)',
    'var w = ProjektAuswahl()',
    'func ids(_ bis: Int) -> [String] { w.zeilen(gruppen, bis: bis).map { $0.id } }',
    'let an = Marken(laeuft:true)',
    'let laufend = ["c":an,"b":an,"s":an,"u":an,"allein":an,"waise":an]',
    'func kugeln(_ bis: Int) -> [String:String] { w.kugelZiele(gruppen,bis:bis,marken:laufend) }',
    'precondition(kugeln(50) == ["gruppe:h":"c","gruppe:u":"u"])',
    'precondition(kugeln(1) == ["gruppe:h":"c"])',
    'precondition(w.kugelZiele(gruppen,bis:50,marken:[:]).isEmpty)',
    'precondition(ids(50) == ["gruppe:h","allein","gruppe:u","waise"])',
    'w.klappen("h")',
    'precondition(kugeln(50) == ["c":"c","gruppe:u":"u"])',
    'precondition(ids(1).contains("b") && laufend["b"]?.laeuft == true)',
    'precondition(ids(1) == ["gruppe:h","h","c","a","b"])',
    'guard case .ziel(_, .haupt) = w.zeilen(gruppen,bis:1)[1] else { fatalError() }',
    'w.klappen("u"); w.klappen("h")',
    'precondition(kugeln(50) == ["gruppe:h":"c","u":"u"])',
    'precondition(ids(50) == ["gruppe:h","allein","gruppe:u","u","s","waise"])',
    'let suche = alle.map { ProjektGruppe(haupt: $0) }',
    'precondition(w.kugelZiele(suche,bis:50,marken:laufend).isEmpty)',
    'precondition(w.zeilen(suche, bis: 50).map { $0.id } == alle.map { $0.id })',
    'let marken = ["c":Marken(frage:1,laeuft:true,prozent:8), "h":Marken(frage:2,neu:1,prozent:75), "b":Marken(fehler:2)]',
    'let gruppe = gruppen[0].summe(marken)',
    'precondition(gruppe == Marken(frage:3,neu:1,fehler:2,laeuft:true) && gruppe.prozent == nil)',
    'precondition(gruppen[0].summe(["a":Marken(neu:Int.max),"h":Marken(neu:1)]).neu == Int.max)',
    'let ziele = gruppen.flatMap { [$0.haupt] + $0.bereiche }.map { ($0.id,marken[$0.id] ?? Marken()) }',
    'let ziel = Marken.naechstes(ziele,nach:nil)!',
    'precondition(ziel == "b" && w.zeigen(ziel,in:gruppen) == 0 && ids(1).last == ziel)',
    'w.klappen("h"); precondition(w.zeigen("h",in:gruppen) == 0 && ids(1)[1] == "h")',
    'precondition(w.zeigen("weg",in:gruppen) == nil && w.zeigen("waise",in:gruppen) == 3)',
    'precondition(w.zeilen(ProjektGruppe.aus([p("h")]),bis:1).first?.id == "h")',
    'let davor = (0..<50).map { p(String($0)) }',
    'let kinder = (0..<80).map { p("p"+String($0),"x") }',
    'let lang = ProjektGruppe.aus(davor + kinder + [p("x")])',
    'let platz = w.zeigen("p79",in:lang)!',
    'precondition(platz == 50 && w.zeilen(lang,bis:50).count == 50)',
    'let offen = w.zeilen(lang,bis:(platz / 50 + 1) * 50).map { $0.id }',
    'precondition(offen.count == 132 && Set(offen).count == offen.count && offen.last == "p79")',
    '} }'
  ].join('\n');
  const r = swiftLauf({ 'Projekte.swift': lies('Gemeinsam/ProjektInfo').split('#if canImport')[0], 'Probe.swift': probe });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-1800));
});
