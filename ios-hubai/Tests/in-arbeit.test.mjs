import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';
import { swiftLauf } from './uebersetzen.mjs';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const ui = lies('ChatExtras'), chat = lies('Nativ'), app = lies('HubaiApp');
const teil = (text, von, bis) => {
  const i = text.indexOf(von), j = text.indexOf(bis, i + von.length);
  assert.ok(i >= 0 && j > i, von);
  return text.slice(i, j);
};

test('„In Arbeit“ bleibt auf der Startseite. In den Listen bleiben die Kugeln direkt an Projekten, Chats und Threads', () => {
  const liste = teil(ui, '// MARK: Neues Aussehen', '// MARK: Altes Aussehen');
  assert.doesNotMatch(ui + chat + lies('Bausteine'), /"In Arbeit\b|zeigtArbeit|arbeitsKnopf/i);
  assert.match(ui, /\{ suchfeld \}\s+zeilen\(laufSichtbar\)\s+if !neu \{ fusszeile \}/);
  assert.doesNotMatch(liste, /gehe\(|Arbeitspunkte|\.inArbeit\(/);
  assert.match(liste, /marken: offen \? liste\.projektMarken\[p\.id\] \?\? Marken\(\) : g\.summe\(liste\.projektMarken\),\s+gruppenKugel: kugel/);
  assert.match(liste, /case \.ziel\(let p, let stufe\):\s+ListenZeile\(titel: p\.name, marken: liste\.projektMarken\[p\.id\] \?\? Marken\(\),[^]*gruppenKugel: kugel/);
  assert.match(liste, /private func laeuft\(_ c: ChatEintrag\) -> Bool \{ c\.marken\.laeuft && \(c\.id != aktuell \|\| arbeitetHier\) \}/);
  assert.match(chat, /let aktiv = m\.laeuft && m\.geladen && !m\.gesperrt && m\.arbeitsPause == nil\s+return ChatSeitenleiste\([^\n]*laeuftHier: m\.laeuft, arbeitetHier: aktiv/);
  assert.match(liste, /ListenZeile\(titel: t\.titel, marken: t\.marken,[^\n]*\n\s+guard appAktiv, threads == pid, let i = liste\.threadPosition\[t\.id\],\s+let zeilen = liste\.threads, zeilen\.indices\.contains\(i\), zeilen\[i\]\.id == t\.id else \{ return \}\s+let t = zeilen\[i\]\s+waehlen\("projekt:" \+ pid \+ "\/" \+ t\.id, t\.titel\)/);
});

test('Chatliste und Suchtreffer trennen Kugel und Ansage vom Löschschutz, auch im offenen Chat', t => {
  const probe = [
    'import Foundation',
    'enum ChatNachricht { static func ganz(_ wert: Any?) -> Int? { wert as? Int } }',
    'struct Zeichen: Equatable { static func wege(_ d: Any?) -> Int { 0 }; init?(_ d: Any?, wege: Int) { return nil } }',
    teil(lies('Bausteine'), 'struct Marken:', '/// Die kleine Zahl.'),
    teil(ui, 'struct ChatEintrag:', '/// Ein Thread in der Liste'),
    'struct Liste { var laeuft: Set<String> = ["A"]',
    teil(ui, 'static func eintraege(', '/// Noch keine Liste da'),
    '}',
    '@main struct Leiste { var liste = Liste(); var aktuell = "A"; var laeuftHier = true; var arbeitetHier = true',
    teil(ui, 'private func loeschschutz(', 'private func chatZeileNeu('),
    'static func main() {',
    'func zeile(_ aktiv: Bool, _ info: [String:Any] = [:], _ frage: Int = 0) -> ChatEintrag {',
    '    var c = info; c["id"] = "A"; c["marken"] = ["laeuft":aktiv,"frage":frage] as [String:Any]',
    '    return Liste.eintraege(["gespraeche":[c]])[0] }',
    'var l = Leiste(); let aktiv = zeile(true)',
    'for id in ["A", "B"] {',
    '    l.aktuell = id',
    '    precondition(l.marken(aktiv).gesprochen == "Hubai überlegt" && l.loeschschutz(aktiv))',
    '    for c in [zeile(false), zeile(true, ["abrufWartet":true]), zeile(true, ["ja":true]), zeile(true, ["treffer":"Probe","ja":true])] {',
    '        precondition(l.loeschschutz(c) && !l.marken(c).laeuft && l.marken(c).gesprochen.isEmpty) }',
    '    precondition(l.marken(zeile(true, [:], 1)).gesprochen == "1 offene Frage")',
    '}',
    'l.aktuell = "A"; l.arbeitetHier = false; l.liste.laeuft = []',
    'precondition(!l.marken(aktiv).laeuft && l.loeschschutz(aktiv))',
    'l.laeuftHier = false; precondition(!l.loeschschutz(zeile(false)))',
    '} }'
  ].join('\n');
  const r = swiftLauf({ 'Leiste.swift': probe });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-1800));
});

test('Der Ladetakt für aktive Ziele bleibt erhalten, kein weiterer Live-Abruf', () => {
  assert.equal(ui.match(/HubaiAPI\.post\("live"/g).length, 1);
  assert.match(ui, /if !neu \{ await liste\.laeufeBeobachten/);
  assert.match(ui, /let laeuft = inArbeit\(pid\)[^]*func inArbeit[^]*bereichsListe\?\.hauptMarken\.laeuft == true[^]*bereichsListe\?\.aktiv == true/);
});

test('Eine Arbeitszeile. Nach den gefilterten Schritten kommen nur bestätigte Threadziele und die Übersicht', () => {
  const ziele = teil(chat, 'struct ProjektZiele: View', 'private struct ProjektZeile:');
  const zeile = teil(chat, 'private struct ProjektZeile:', 'private var normaleSchritte:');
  assert.match(zeile, /Self\.taetigkeiten\.contains\(s\.jetzt\)[^]*"Ich arbeite gerade …"/);
  assert.match(zeile, /Self\.ergebnisse\.contains\(schritt\.text\) \? schritt\.text : nil/);
  assert.match(zeile, /guard let name = bezeichnung\(schritt\) else \{ continue \}[^]*erlaubt\.append\(\(schritt, name\)\)[^]*Eintrag\(id: schritt\.id, name: name,[^]*ForEach\(liste\.zeilen\)[^]*Text\(verbatim: eintrag\.name\)/);
  assert.match(zeile, /if liste\.anzahl > 3 \{\s+Button \{ alleSchritte\.toggle\(\) \}[^]*minHeight: 44[^]*if offen \{\s+einzelheiten\s+if let ziele/);
  assert.match(zeile, /Button \{ offen\.toggle\(\); alleSchritte = false \}/);
  assert.doesNotMatch(zeile + ziele, /Text\((?:verbatim: )?schritt\.|HubaiAPI|\.bauStand|\.meldung|\.phase|\.ort|\.schritte\.map/);
  assert.match(ziele, /let liste = aktiv\(zeit\.date\)[^]*liste\.count == 1[^]*oeffnen\(t\)[^]*liste\.count > 1[^]*Menu \{\s+ForEach\(liste\)[^]*oeffnen\(t\)/);
  assert.match(ziele, /Button\(action: alle\) \{\s+Label\("Alle laufenden Aufgaben"/);
  assert.match(chat, /!umgebung\.neu \|\| !m\.laeuft \|\| projektHinweis != nil \{\s+TimelineView/);
  const wahl = teil(chat, 'private var projektZiele:', 'private var liveTeil:');
  assert.match(wahl, /guard umgebung\.neu, m\.imProjekt, projektHinweis == nil/);
  assert.match(wahl, /guard menuePasst\(stand\), m\.laufStart == start, projektHinweis == nil,\s+m\.laufendeThreads\(am: Date\(\)\)\.contains\(t\) else \{ return \}\s+threadsOeffnen\(\[t\], in: "ende"\)/);
  assert.match(wahl, /guard m\.laufStart == start, projektHinweis == nil else \{ return \}\s+arbeitsSeite\(\["b": "live", "teil": "jetzt"\], stand: stand\)/);
  const hinweis = teil(chat, 'private var projektHinweis:', 'private var projektZiele:');
  assert.match(hinweis, /m\.fehler != nil \|\| m\.abrufWartet[^]*\.verdeckt[^]*m\.wartetAufPlatz[^]*m\.wartetAufEigenesJa \{ return offeneKarte == nil \? \.wartet : \.verdeckt \}[^]*!m\.laeuft[^]*!m\.schritte\.contains\(where: \\.arbeitet\)/);
  assert.doesNotMatch(hinweis, /freigaben\.contains|schritte\.(?:aktuell|letzteMeldung)\?\.wartet/);
  assert.match(chat, /let eigenes = j\["wartetAufEigenesJa"\]\s+let wartetJa = stimmt\(eigenes, true\) \|\| \(!stimmt\(eigenes, false\) &&\s+\(f\.contains\(where: \\.wartet\) \|\| live\.letzteMeldung\?\.wartet == true\)\)/);
  assert.match(chat, /if wartetAufEigenesJa \{ return "Wartet auf dein Ja" \}\s+return nil/);
  assert.match(chat, /stimmt\(\$0\["abrufInfo"\], true\)[^\n]*imProjekt && \$0\["id"\] as\? String == "abruf"/);
  assert.match(chat, /laufStart = nil\s+wartetAufEigenesJa = false\s+abrufWartet = false/);
  assert.match(chat, /LiveSchritte\(schritte: m\.schritte,[^\n]*pause: m\.arbeitsPause\)/);
  assert.match(chat, /else if let pause \{\s+let bisher = schritte\.filter \{ !\$0\.offen && !\$0\.wartet \}[^]*SchrittVerlauf\(schritte: bisher, laufend: false,[^]*\} else \{\s+normaleSchritte\s+\}/);
});

test('Nur erlaubte Schritte zählen. Kurze und ganze Liste behalten Reihenfolge und zeigen die Uhrzeit nur bei Wechsel', t => {
  const modell = teil(chat, 'private static let taetigkeiten:', 'private var einzelheiten:');
  const zeiten = teil(chat, 'enum ChatZeit {', '/// Eine nicht bestätigte Nachricht');
  const schritt = teil(chat, 'struct ChatSchritt:', '/// Zeichen und Farbe, sobald');
  const aktuell = teil(chat, 'extension Array where Element == ChatSchritt', 'struct ChatStand:');
  const probe = `import Foundation
struct ChatNachricht { let wer: String; let zeit: Double? }
${zeiten}
${schritt}
}
${aktuell}
@main struct Probe {
    let schritte: [ChatSchritt]
    ${modell}
    static func main() {
        let start = 1_800_000_000_000.0
        let beginn = ChatZeit.uhrzeit(start)!
        func s(_ nr: Int, _ text: String, _ minute: Int, _ offen: Bool = false) -> ChatSchritt {
            ChatSchritt(id: String(nr), zeit: start + Double(minute) * 60_000, text: text, jetzt: text, fehler: false, offen: offen)
        }
        let p = Probe(schritte: [
            s(1,"Projektabfrage",0), s(2,"nicht freigegeben",0), s(3,"Dateisuche",0),
            s(4,"Planprüfung",1), s(5,"Zuletzt Rückfrage",1,true), s(6,"Liest den Verlauf",2,true),
            s(7,"Zuletzt intern",3,true)
        ])
        let kurz = p.schrittListe(alle:false, beginn:beginn)
        let alle = p.schrittListe(alle:true, beginn:beginn)
        precondition(kurz.anzahl == 5 && alle.anzahl == 5)
        precondition(kurz.zeilen.map { $0.id } == ["4","5","6"])
        precondition(alle.zeilen.map { $0.name } == ["Projektabfrage","Dateisuche","Planprüfung","Zuletzt Rückfrage","Liest den Verlauf"])
        precondition(alle.zeilen.map { $0.uhr } == [nil,nil,ChatZeit.uhrzeit(start+60000),nil,ChatZeit.uhrzeit(start+120000)])
        precondition(p.aktuelleTaetigkeit == "Ich arbeite gerade …")
        let unklar = Probe(schritte: [s(8,"intern",0,true)])
        precondition(unklar.schrittListe(alle:true,beginn:nil).zeilen.isEmpty)
        func status(_ text: String) -> ChatSchritt {
            ChatSchritt(id:"stand", zeit:start, text:"", jetzt:text, fehler:false, offen:true)
        }
        let zugriffe = [s(9,"Dokumentzugriff",1), s(10,"Dokumentzugriff",3)]
        let zuletzt = Probe(schritte:zugriffe + [status("Zuletzt Dokumentzugriff")])
        let jetzt = Probe(schritte:zugriffe + [status("Prüft den Plan")])
        for ganz in [true,false] {
            let fertig = zuletzt.schrittListe(alle:ganz,beginn:beginn)
            precondition(fertig.anzahl == 2 && fertig.zeilen.map { $0.id } == ["9","10"])
            let weiter = jetzt.schrittListe(alle:ganz,beginn:beginn)
            precondition(weiter.anzahl == 3 && weiter.zeilen.last?.name == "Prüft den Plan")
            precondition(weiter.zeilen.map { $0.uhr } == [ChatZeit.uhrzeit(start+60000),ChatZeit.uhrzeit(start+180000),nil])
        }
        precondition(jetzt.aktuelleTaetigkeit == "Prüft den Plan")
    }
}`;
  const r = swiftLauf({ 'Schritte.swift': probe });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-1800));
});

test('Nur die Statuszeile öffnet die laufenden Aufgaben und schützt Entwurf, Aufnahme, Anhänge, unbestätigten Versand und fremde Fenster', () => {
  assert.match(chat, /gehe: \{ z in\s+guard !umgebung\.neu else \{ return \}\s+seitenleiste = false\s+seiteOeffnen\(z\)/);
  assert.equal(chat.match(/arbeitsSeite\(\["b": "live", "teil": "jetzt"\], stand: stand\)/g).length, 1);
  assert.match(chat, /private func menuePasst\(_ stand: ChatStand, liste: Bool = false\)[^]*?!m\.gesperrt && stand == m\.menueStand && !verlassen && seitenleiste == liste/);
  const weg = teil(chat, 'private func arbeitsSeite(', '@discardableResult');
  assert.match(weg, /guard menuePasst\(stand\), !m\.loescht, !m\.laedtHoch, m\.rueckgabe == nil,[^]*!schickenAuf, !sprachmodus, !fotosAuf, !dateienAuf, !kameraAuf, auswahl\.isEmpty,\s+!druck\.aktiv, !mikroBeruehrt, !vorschlagSendet else \{ return \}\s+aktionen\.gehe\(ziel\)/);
  assert.match(chat, /a\.gehe = \{ z in\s+guard !wechselGesperrt else \{[^]*?return\s+\}[^]*?seiteOeffnen\(z\)/);
  assert.match(chat, /private var wechselGesperrt: Bool \{\s+umgebung\.neu && \(m\.sendet \|\| entwurfAktiv\) \|\| mic\.hoert \|\| mic\.prueft \|\| !mic\.fassungen\.isEmpty/);
  assert.match(chat, /func seiteOeffnen[^\n]+\s+guard !m\.ungeklaert else \{[^\n]+return \}\s+umgebung\.gehe\(z\)/);
  assert.match(app, /u\.gehe = \{[^]*?JSONSerialization\.data\(withJSONObject: z\)[^]*?self\.dismiss\(animated: true\) \{ self\.uebergabe\("leiste", t\) \}/);
});

test('Die geschützte iOS-Übergabe erreicht im neuen Aussehen Live → Jetzt und wahrt die Wechselsperre', async () => {
  const web = readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/hubai-app.js', import.meta.url), 'utf8');
  const quelle = [
    lies('Uebergabe').split('#"""')[1].split('"""#')[0],
    web.match(/^const ALT = .*$/m)[0], web.match(/^const altesZiel = .*$/m)[0],
    teil(web, 'const EIN_CHAT =', 'if (NATIV_LEISTE)'),
    teil(web, 'function gehe(z, ersetzen)', '\n}') + '\n}',
    web.match(/^window\.hubaiLeiste = .*$/m)[0],
    teil(web, 'async function liveSeite(el)', '\n}') + '\n}'
  ].join('\n');
  let gesperrt = true, wechsel = false, gezeichnet = 0, geladen = 0;
  const window = { HUBAI_EINCHAT: 1, hubaiNativ() {}, addEventListener() {},
    webkit: { messageHandlers: { hubai: { postMessage() {} } } } };
  const umgebung = {
    window, document: { visibilityState: 'visible', addEventListener() {}, body: { classList: { contains: () => gesperrt } } },
    MutationObserver: class { observe() {} }, schlossAn: () => true, sitzungAktiv: () => true,
    NATIV: true, neuAn: () => true, alsTab: false, zurueckSperre: null,
    datenWechselGesperrt: () => false, vgWechselGesperrt: () => false, pjLeistenwechselErlaubt: () => wechsel,
    zustand: { b: 'hubai' }, adresse: () => '', fokusStelle: () => null, $: () => ({}), fokusVon: new Map(),
    history: { pushState() {}, replaceState() {} }, verlaufNr: 0, zeigen() { gezeichnet++; },
    clearTimeout() {}, setTimeout() {}, LIVE_T: 0, LIVE_JG: 0, sym: () => '', liveGefiltert: () => false, liveFilter: {},
    liveAbruf: async () => ({ laeufe: [{}], fertig: [{}] }), laeufeMalen() { geladen++; }
  };
  vm.runInNewContext(quelle, umgebung);
  const tipp = () => window.hubaiUebergabe('leiste', JSON.stringify({ b: 'live', teil: 'jetzt' }));
  assert.equal(tipp(), false);
  gesperrt = false;
  tipp();
  assert.equal(gezeichnet, 0);
  wechsel = true;
  assert.equal(tipp(), true);
  assert.equal(gezeichnet, 1);
  assert.deepEqual({ ...umgebung.zustand }, { b: 'live', teil: 'jetzt' });
  await umgebung.liveSeite({});
  assert.equal(geladen, 1);
});
