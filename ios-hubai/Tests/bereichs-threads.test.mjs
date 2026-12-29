import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const lies = p => readFileSync(new URL('../' + p + '.swift', import.meta.url), 'utf8');
const ui = lies('Hubai/ChatExtras'), daten = lies('Hubai/BereichsListe');
const teil = (text, start, ende) => {
  const a = text.indexOf(start), b = text.indexOf(ende, a);
  assert.ok(a >= 0 && b > a, start);
  return text.slice(a, b);
};

test('Rechte Leiste trennt Koordinator, Pfeil und einzelnen Thread ohne Lesequittung beim Aufklappen', () => {
  const kopf = teil(daten, 'struct Bereichskopf:', 'struct BereichsThread:');
  assert.match(kopf, /ListenZeile\(titel: bereich\.name[^]*tippen: oeffnen\)\s+\.accessibilityHint\("Bereichskoordinator öffnen"\)\s+Button\(action: klappen\)/);
  assert.match(kopf, /frame\(width: 44, height: 56\)\.contentShape\(Rectangle\(\)\)[^]*"Threads von " \+ bereich\.name[^]*"Aufgeklappt" : "Zugeklappt"/);
  assert.match(kopf, /offen && anzahl > 0 \? bereich\.kopfMarken : bereich\.marken/);
  assert.match(daten, /kopfMarken: \(x\["kopfMarken"\] as\? \[String:Any\]\)\.map \{ Marken\(\$0\) \} \?\? koord\.marken/);
  assert.match(ui, /let weitere = b\.weitere\(ab: umfang\)\s+ListenZeile\(titel: "Mehr anzeigen", marken: weitere, stil: stil\)/);
  assert.match(lies('Hubai/Bausteine'), /Text\("Hauptprojekt"\)[^\n]*\n\s*if let p = marken\.prozent \{ DuennerBalken\(prozent: p, stil: stil\)/);
  assert.match(daten, /ListenZeile\(titel: ziel\.titel, marken: ziel\.marken, stil: stil, tippen: oeffnen\)/);
  const anzeige = teil(ui, 'private func projektChats(', 'private func verweis(');
  assert.match(anzeige, /if blick\.hatGesamtverlauf \{\s+Toggle\("Gesamtverlauf", isOn: \$gesamtverlauf\)/);
  assert.match(anzeige, /if blick\.haupt == nil && !blick\.bereiche\.isEmpty && !\(blick\.hatGesamtverlauf && gesamtverlauf\) \{\s+ForEach\(blick\.bereiche\) \{ b in\s+bereich\(b\)/);
  assert.match(anzeige, /oeffnen: \{\s+zielOeffnen\(b\.koordinator, imBereich: b\.id\)\s+\}, klappen: \{/);
  const klappen = teil(anzeige, '}, klappen: {', 'if let umfang');
  assert.match(klappen, /blick\.ziel\(b\.koordinator, imBereich: b\.id\) != nil[^]*offeneBereiche\[b\.id\] == nil \? 10 : nil/);
  assert.doesNotMatch(klappen, /zielOeffnen|waehlen|schliessen/);
  assert.match(anzeige, /ForEach\(b\.zweig\.prefix\(umfang\)\)[^]*zielOeffnen\(z, imBereich: b\.id\)[^]*if b\.zweig\.count > umfang[^]*offeneBereiche\[b\.id\] = umfang \+ 50/);
  assert.doesNotMatch(anzeige + daten, /HubaiAPI|threadsGesehen|\.threadsLaden\(/);
  assert.equal(ui.match(/liste\.threadsGesehen\(/g).length, 1);
  assert.equal(ui.match(/\.ansicht\(gesamt: gesamtverlauf\)/g).length, 3, 'identische Ansicht für Hinweise, Threadseite und Quittung');
});

test('Nur eine Projektantwort und nur aktuell bestätigte vollständige Ziele bei Rückkehr und Ausfall', () => {
  const abruf = teil(ui, 'func threadsLaden(', 'func threadsGesehen(');
  assert.equal(abruf.match(/HubaiAPI\.post/g).length, 1);
  assert.match(abruf, /"mitVerbund": verbund, "mitBereichsThreads": verbund[^]*guard nr == threadAbruf, !Task\.isCancelled[^]*j\["id"\] as\? String == pid else \{\s+threadStandLeeren\(\)/);
  assert.match(ui, /UIApplication\.willResignActiveNotification[^]*appAktiv = false\s+if threads != nil \{ liste\.threadStandLeeren\(\) \}/);
  assert.match(ui, /func threadStandLeeren\(\) \{\s+threadAbruf &\+= 1\s+bereichsListe = nil[^]*threadsStand = 0/);
  assert.match(ui, /private func zielOeffnen\([^]*guard appAktiv, let blick = liste\.bereichsListe, blick\.pid == threads[^]*if let frisch = blick\.ziel\(ziel, imBereich: id\) \{ waehlen\(frisch\.id, frisch\.titel\)/);
  assert.match(lies('Hubai/Nativ'), /let hinein = threadsAuf && \(!ziel\.koordinator \|\| ziel\.pid != m\.ort\.pid\)[^]*if hinein \{ chatHier\(id, titel: titel\) \}/);
});

test('Swift prüft getrennte und gemeinsame Listen, Hinweise, gleiche lokale IDs und Ausfall einzelner Bereiche', t => {
  const probe = [
    'import Foundation',
    teil(lies('Gemeinsam/Sendestatus'), 'struct ChatOrt:', '/// Zustand einer Sendung'),
    'enum ChatNachricht { static func ganz(_ wert: Any?) -> Int? { wert as? Int } }',
    teil(lies('Hubai/Bausteine'), 'struct Marken:', '/// Die kleine Zahl.'),
    '@main struct Probe { static func main() {',
    'typealias Daten = [String: Any]',
    'func t(_ id: String, _ zeit: Double, _ marken: Daten = [:]) -> Daten {',
    '  ["id":id, "titel":id, "zeit":zeit, "marken":marken] }',
    'func bereich(_ id: String, _ zeilen: [Daten], getrennt: Bool = true) -> Daten {',
    '  var b: Daten = ["id":id, "name":"Gleicher Name", "threads":[], "koord":["marken":["frage":1]]]',
    '  b[getrennt ? "bereichsThreads" : "threads"] = zeilen; return b }',
    'func liste(_ eigene: [Daten], _ kinder: [Daten], _ vorher: BereichsListe? = nil) -> BereichsListe {',
    '  BereichsListe(["id":"p","threads":eigene,"bereiche":kinder], pid:"p", vorher:vorher)! }',
    'let gross = (1...2000).map { t(String($0), Double($0)) }',
    'let a = bereich("a", gross + [t("x", 1, ["fehler":1]), t("y", 2, ["laeuft":true,"prozent":38])])',
    'let b = bereich("b", [t("x", 5, ["frage":2])])',
    'let s = liste([t("x", 3)], [b, a])',
    'precondition(!s.unvollstaendig && s.aktiv && !s.hatGesamtverlauf && s.bereiche.count == 2)',
    'precondition(s.ansicht(gesamt:true).verlauf.map { $0.id } == ["projekt:p/x"])',
    'let aa = s.bereiche[0], bb = s.bereiche[1]',
    'precondition(aa.kopfMarken.frage == 1)',
    'var mitKopf = b; mitKopf["kopfMarken"] = ["frage":3]',
    'let beide = liste([], [mitKopf]).bereiche[0]',
    'precondition(beide.kopfMarken.frage == 3 && beide.koordinator.marken.frage == 1)',
    'let hinweise = (1...10).map { t(String($0), Double($0+1), ["neu":1]) }',
    'let rest = liste([], [bereich("c",hinweise+[t("alt",1,["fehler":1])])]).bereiche[0]',
    'precondition(rest.weitere(ab:10).fehler == 1 && rest.weitere(ab:10).neu == 0)',
    'precondition(rest.weitere(ab:11).eine == nil && rest.weitere(ab:0).neu == 10)',
    'precondition(aa.id == "a" && aa.threads.isEmpty && aa.zweig.count == 2002 && aa.koordinator.marken.frage == 1)',
    'precondition(aa.zweig[0].id == "projekt:a/y" && aa.zweig[0].marken.prozent == 38)',
    'let x = aa.zweig[1]',
    'precondition(x.id == "projekt:a/x" && x.marken.fehler == 1 && bb.zweig[0].marken.frage == 2)',
    'precondition(s.ziel(x) == nil && s.ziel(x, imBereich:"a")?.id == "projekt:a/x")',
    'precondition(s.ziel(x, imBereich:"b") == nil && s.ziel(s.verlauf[0], imBereich:"a") == nil)',
    'precondition(s.ziel(aa.koordinator, imBereich:"a")?.id == "projekt:a" && s.ziel(aa.koordinator, imBereich:"b") == nil)',
    'precondition(s.vollstaendig("p", bis:1) && !s.vollstaendig("a", bis:2002))',
    'var neu = t("x", 1); neu["titel"] = "Aktuell"',
    'let frisch = liste([], [bereich("a", [neu])], s)',
    'precondition(frisch.ziel(x, imBereich:"a")?.titel == "Aktuell" && !frisch.aktiv)',
    'let geloest = liste([t("x", 3)], [b], frisch)',
    'precondition(geloest.ziel(x, imBereich:"a") == nil && geloest.ziel(aa.koordinator, imBereich:"a") == nil)',
    'let alt = liste([], [bereich("a", [], getrennt:false)], s)',
    'precondition(alt.bereiche.first?.zweig.isEmpty == true && alt.ziel(x, imBereich:"a") == nil)',
    'precondition(alt.ziel(aa.koordinator, imBereich:"a")?.id == "projekt:a")',
    'let defekt = liste([], [bereich("a", [["id":"x"], t("neu",1), t("p/x",1)]), b], s)',
    'precondition(defekt.unvollstaendig && defekt.ziel(x, imBereich:"a") == nil && defekt.ziel(bb.zweig[0], imBereich:"b") != nil)',
    'var beides = a; beides["threads"] = [t("x",1)]',
    'let unklar = liste([], [beides], s)',
    'precondition(unklar.unvollstaendig && unklar.verlauf.isEmpty && unklar.ziel(x, imBereich:"a") == nil)',
    'let fremd = bereich("a", gross, getrennt:false)',
    'let lokal = [t("x",0,["neu":1])]',
    'let gemischt = liste(lokal, [fremd], s)',
    'let direkt = gemischt.ansicht(gesamt:false)',
    'precondition(gemischt.hatGesamtverlauf && direkt.verlauf.count == 1 && direkt.verlauf[0].id == "projekt:p/x")',
    'precondition(direkt.verdeckt(ab:50).isEmpty && direkt.vollstaendig("p",bis:50))',
    'let alle = direkt.ansicht(gesamt:true)',
    'precondition(alle.verlauf.count == 2001 && alle.verdeckt(ab:50).first?.id == "projekt:p/x")',
    'precondition(!alle.vollstaendig("p",bis:50) && alle.vollstaendig("p",bis:50,aktuell:"projekt:p/x"))',
    'precondition(alle.seite(bis:50,aktuell:"projekt:p/x").last?.id == "projekt:p/x")',
    'let aktualisiert = liste(lokal, [fremd], direkt)',
    'precondition(aktualisiert.verlauf.count == 2001 && aktualisiert.ansicht(gesamt:false).verlauf.count == 1)',
    'let voll = liste(gross + lokal, [a], aktualisiert)',
    'precondition(!voll.ansicht(gesamt:false).vollstaendig("p",bis:50) && voll.vollstaendig("p",bis:2001))',
    '} }'
  ].join('\n');
  const r = swiftLauf({ 'Bereiche.swift': daten.split('#if canImport')[0], 'Probe.swift': probe });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-2200));
});
