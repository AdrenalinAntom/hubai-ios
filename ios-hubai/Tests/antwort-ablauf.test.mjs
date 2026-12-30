import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';
import { chatProjektModul } from '../../homeserver/hausmeister/chat-projekt.mjs';

const lesen = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const swift = lesen('Nativ'), inhalt = lesen('ChatInhalt');
function teil(s, anfang, ende = '\n}\n') {
  const a = s.indexOf(anfang), b = s.indexOf(ende, a);
  assert.ok(a >= 0 && b > a, anfang);
  return s.slice(a, b + (ende === '\n}\n' ? 3 : 0));
}

test('Der Ablauf gehört zur Antwort. Der technische Wortlaut hat eine zweite, geschlossene Taste.', () => {
  const kern = teil(swift, 'private func ablauf<Inhalt:', 'private func antwortWiederholen(');
  const taste = teil(swift, 'struct TechnikEinklapper');
  const zeilen = teil(swift, 'private struct AntwortSchritte:');
  assert.match(kern, /titel: "KI und Ablauf"[^]*AntwortSchritte\(antwort: n, stil: stil\)\s+technik\(\)[^]*\.id\(\[m\.id, n\.id\]\)/);
  assert.match(kern, /ablauf\(n\) \{\s+TechnikHilfe\(text: t\.technik, stil: stil\)\s+TechnikEinklapper\(stil: stil\) \{ AntwortInhalt\(text: t\.technik,[^]*if !t\.rest\.isEmpty/);
  assert.match(teil(swift, 'struct ChatNachricht:'), /var hatProjektablauf: Bool \{ !ablauf\.isEmpty \}/);
  assert.match(kern, /if umgebung\.neu, m\.imProjekt, n\.hatProjektablauf \{\s+ablauf\(n\)/);
  assert.match(teil(swift, 'private func hubaiAntwort(', 'private func ablauf<Inhalt:'), /antwortKern\(text, n, i\)\.antwortBlase[^]*\} else if m\.imProjekt && n\.hatProjektablauf \{\s+ablauf\(n\) \{ EmptyView\(\) \}/);
  assert.equal(kern.match(/AntwortSchritte\(/g)?.length, 1);
  assert.match(teil(swift, 'private struct TechnikHilfe:'), /ChatText\.technikHilfe\(text\)[^]*if !hilfen\.isEmpty[^]*Text\("Kurz erklärt"\)/);
  assert.doesNotMatch(teil(swift, 'struct AntwortAblauf {'), /antwort\.text|technikHilfe|ChatParser|\.wer\b/);
  assert.doesNotMatch(kern + zeilen, /m\.(ki|lauf|schritte|nachrichten)|HubaiAPI/);
  assert.match(taste, /titel: String = "Technischer Wortlaut"/);
  assert.match(taste, /@State private var offen = false[^]*if offen \{ inhalt/);
  assert.match(taste, /accessibilityReduceMotion[^]*stil\.wenigBewegung \|\| systemRuhe/);
  assert.match(taste, /font\(\.footnote[^]*minHeight: 44[^]*\.accessibilityValue/);
  assert.match(zeilen, /schrift\.isAccessibilitySize[^]*VStackLayout[^]*HStackLayout/);
  assert.match(zeilen, /prefix\(alle \? zeilen\.count : 5\)[^]*alle\.toggle\(\)[^]*Alle Schritte anzeigen/);
  assert.match(zeilen, /Keine einzelnen Schritte gespeichert/);
});

test('Projektablauf landet nur bei dieser Antwort, weder in Erledigt noch im Schritte-Menü', () => {
  const laden = teil(swift, 'func laden(takt:', 'angekommenErkennen(in: neu)');
  assert.match(laden, /let mitAblauf = neuesAussehen && imProjekt && j\["id"\] as\? String == id/);
  assert.match(laden, /schritte: imProjekt \? \[\] : ChatSchritt\.liste\(n\["schritte"\]\),\s+ablauf: mitAblauf \? ChatSchritt\.projektAblauf\(n\) : \[\]/);
  assert.doesNotMatch(teil(swift, 'private func hubaiAntwort(', 'private func ablauf<Inhalt:'), /n\.ablauf/);
  assert.doesNotMatch(teil(swift, 'private func schritteZeigen(', 'private func freigabeKarte('), /n\.ablauf/);
});

test('Originale Swift-Logik für Rollen, Chronologie, unvollständige Daten und sichtbare Warnungen', t => {
  const probe = [
    'import Foundation',
    teil(swift, 'enum ChatZeit {'),
    teil(swift, 'struct ChatSchritt:', '/// Zeichen und Farbe, sobald'), '}',
    'struct ChatNachricht { let wer = "claude"; var ki: String?; var zeit: Double?; var importStelle = false; var schritte: [ChatSchritt] = []; var ablauf: [ChatSchritt] = [] }',
    teil(swift, 'struct AntwortAblauf {'),
    teil(inhalt, 'enum ChatBlock:'), teil(inhalt, 'enum ChatParser {', '    static let nackteURL'), '}',
    'enum DateiHelfer {', teil(inhalt, '    static func name(_ p:', '    static func symbol'), '}',
    teil(swift, 'enum ChatText {'),
    String.raw`
@main struct Probe {
    static func main() {
        let start = 1_800_000_000_000.0
        for roh in [nil, "auto", "unbekannt"] as [String?] {
            let leer = AntwortAblauf(ChatNachricht(ki: roh))
            precondition(leer.kopf == "KI nicht vermerkt" && leer.zeilen.isEmpty)
        }
        let alt = ChatNachricht(ki: "chatgpt", zeit: start, importStelle: true)
        precondition(AntwortAblauf(alt).kopf == "Antwort von ChatGPT")
        precondition(AntwortAblauf(ChatNachricht(ki: "codex")).kopf == "Antwort von Codex")
        let paar: [[String: Any]] = [
            ["text":"Bearbeitung begonnen", "zeit":start, "ki":"claude"],
            ["text":"Antwort bereit", "zeit":start + 3_000, "ki":"claude"]
        ]
        let roh: [String: Any] = ["wer":"claude", "id":"a", "zeit":start + 3_000, "ki":"claude", "ablauf":paar]
        let projekt = ChatNachricht(ki: "claude", zeit: start + 3_000, ablauf: ChatSchritt.projektAblauf(roh))
        for anders in [["wer":"du"], ["ki":"chatgpt"], ["zeit":start], ["id":"0-alt"],
                       ["von":"Koordinator"], ["gestoppt":true], ["ablauf":[paar[0]]],
                       ["ablauf":Array(paar.reversed())]] as [[String:Any]] {
            precondition(ChatSchritt.projektAblauf(roh.merging(anders) { _, neu in neu }).isEmpty)
        }
        for anders in [["text":"Ungeprüfter Text"], ["ki":"chatgpt"], ["zeit":start + 5_000], ["fehler":true]] as [[String:Any]] {
            var falsch = roh
            falsch["ablauf"] = [paar[0].merging(anders) { _, neu in neu }, paar[1]]
            precondition(ChatSchritt.projektAblauf(falsch).isEmpty)
        }
        let p = AntwortAblauf(projekt)
        precondition(p.kopf == "Antwort von Claude")
        precondition(p.zeilen.map(\.zeit) == [start, start + 3_000])
        precondition(p.mitSekunden && p.uhr(p.zeilen[0]) != p.uhr(p.zeilen[1]))
        var n = ChatNachricht(ki: "gemini", zeit: start + 120_000)
        n.schritte = ChatSchritt.liste([
            ["text":"Prüfung", "zeit":start + 60_000, "ki":"chatgpt"],
            ["text":"Ablage", "zeit":0.0, "fehler":true],
            ["text":"Dateien gesucht", "zeit":start, "ki":"gemini"],
            ["text":"Dateien gesucht", "zeit":start + 1_000],
            ["text":"Nächster Schritt", "zeit":start + 60_000],
            ["text":"Ablage", "zeit":1e30, "ki":"intern"],
            ["text":"", "zeit":start, "jetzt":"Prüft", "offen":true],
            ["text":"", "zeit":Double.nan, "wartet":true],
            ["text":" "]
        ] as [[String:Any]])
        let a = AntwortAblauf(n)
        precondition(a.kopf == "Antwort von Gemini · " + ChatZeit.imMenue(n)!)
        precondition(a.zeilen.map(\.text) == ["Dateien gesucht", "Prüfung · ChatGPT", "Nächster Schritt",
            "Fehler · Ablage", "Ablage", "Noch offen · Prüft", "Um dein Okay gebeten"])
        precondition(a.zeilen[0].anzahl == 2 && !a.mitSekunden && a.uhr(a.zeilen[0]) != nil)
        precondition(a.zeilen.dropFirst(3).allSatisfy { a.uhr($0) == nil })
        n.zeit = start + 172_800_000
        precondition(AntwortAblauf(n).mitDatum)

        let text = "Hier ist das Ergebnis.\nTechnische Einzelheiten\nZweig xy\n~~~\nAchtung\n~~~\n"
        for zeile in ["**Warnung**", "• Keine Freigabe erteilt", "Bitte bestätige die Aktion.",
                      "Datenverlust möglich", "Ohne dein Ja geht es nicht weiter.", "Soll ich weitermachen?",
                      "[[frage:Weiter?|Ja|Nein]]", "Testen"] {
            let teile = ChatText.technikTeile(text + zeile + "\nWeiterer Text")!
            precondition(teile.vorn == "Hier ist das Ergebnis.\n")
            precondition(teile.technik == "Zweig xy\n~~~\nAchtung\n~~~")
            precondition(teile.rest == zeile + "\nWeiterer Text")
        }
        precondition(ChatText.technikTeile("Technisch\nAchtung, Datenverlust!") == nil)
        precondition(ChatText.technikTeile("Eine normale Antwort.") == nil)
        let beispiel = "Zweig \u{60}hubai/studio-tastensuche\u{60}, Änderung \u{60}68a3ab6a0\u{60}.\n33 Tests und Typprüfung erfolgreich.\nRücknahme mit \u{60}git revert 68a3ab6a0\u{60}.\nKein Upload, keine Veröffentlichung."
        let teile = ChatText.technikTeile("Fertig.\nTechnisch\n" + beispiel)!
        precondition(teile.technik == beispiel)
        let hilfen = ChatText.technikHilfe(teile.technik)
        precondition(hilfen.count == 6 && hilfen[1].contains("Kürzel") && hilfen[3].contains("rückgängig"))
        precondition(!hilfen.joined().contains("68a3ab6a0") && !hilfen.joined().contains("erfolgreich"))
        precondition(ChatText.technikHilfe("Änderung gewünscht. codex/upload. Abzweigung.").isEmpty)
        precondition(ChatText.technikHilfe("Kein Upload. Upload offen.") == [hilfen[4]])
        precondition(AntwortAblauf(alt).zeilen.isEmpty)
    }
}
`
  ].join('\n');
  const r = swiftLauf({ 'Ablauf.swift': probe });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus);
});

test('Projektantwort aus dem Server behält ihre Zeitangaben und denselben KI-Namen', async t => {
  const pid='dddddddddd', start=1800000000000;
  const nachrichten=['claude','chatgpt','gemini'].map((ki,i)=>({
    wer:'hubai', ki, text:'Beispiel '+i, zeit:start+3000+i, bearbeitungSeit:start+i,
    ergebnisTid:'abcdef123'+i
  }));
  const projekt={id:pid,name:'Beispiel',koord:{nachrichten},threads:nachrichten.map(n=>({
    id:n.ergebnisTid, titel:'Probe', start, stand:'fertig'
  }))};
  const dienst=chatProjektModul({PJ:{projekt:()=>projekt,mitAboZielen:async d=>d,
    projektKurz:()=>null,laeuft:()=>false}});
  const {daten}=await dienst.lauf('chat',{id:'projekt:'+pid,gesehen:false},{});
  assert.deepEqual(daten.nachrichten.map(n=>n.wer),['threads','claude','threads','claude','threads','claude']);
  assert.deepEqual(daten.nachrichten.filter(n=>n.ablauf).map(n=>n.von),['Hubai · Claude','Hubai · Codex','Hubai · Gemini']);
  const eingang=Buffer.from(JSON.stringify(daten)).toString('base64');
  const probe=[
    'import Foundation',
    teil(swift, 'enum ChatZeit {'),
    teil(swift, 'struct ChatSchritt:', '/// Zeichen und Farbe, sobald'), '}',
    'struct ChatNachricht { let wer = "claude"; var ki: String?; var zeit: Double?; var importStelle = false; var schritte: [ChatSchritt] = []; var ablauf: [ChatSchritt] = [] }',
    teil(swift, 'struct AntwortAblauf {'),
    `
@main struct Probe {
    static func main() throws {
        let json = Data(base64Encoded: "${eingang}")!
        let daten = try JSONSerialization.jsonObject(with: json) as! [String: Any]
        let liste = daten["nachrichten"] as! [[String: Any]]
        precondition(ChatSchritt.threadAntwort(["wer":"claude", "text":"Alt"]))
        precondition(!ChatSchritt.threadAntwort(["wer":"claude", "text":" "]))
        for (i, name) in ["Claude", "Codex", "Gemini"].enumerated() {
            let n = liste[2*i+1]
            let ablauf = ChatSchritt.projektAblauf(n)
            precondition(ablauf.count == 2, "Ablauf fehlt für " + name)
            precondition(ChatSchritt.threadAntwort(n))
            let antwort = ChatNachricht(ki: n["ki"] as? String, zeit: n["zeit"] as? Double, ablauf: ablauf)
            let info = AntwortAblauf(antwort)
            precondition(info.kopf == "Antwort von " + name)
            precondition(info.zeilen.count == 2)
            precondition(info.zeilen[0].zeit == 1800000000000 + Double(i))
            precondition(info.zeilen[1].zeit == 1800000003000 + Double(i))
            for anders in [["von":"Koordinator"], ["von":"Weitergeleitet · " + name], ["von":"Hubai · ChatGPT"],
                           ["von":i == 0 ? "Hubai · Gemini" : "Hubai · Claude"], ["von":NSNull()],
                           ["ablauf":[]], ["faden":"alt"], ["geteilt":true], ["gestoppt":true],
                           ["live":true], ["live":["offen"]], ["wer":"du"]] as [[String:Any]] {
                let fremd = n.merging(anders) { _, neu in neu }
                precondition(ChatSchritt.projektAblauf(fremd).isEmpty)
                precondition(!ChatSchritt.threadAntwort(fremd))
            }
        }
    }
}
`
  ].join('\n');
  const r=swiftLauf({'Projekt.swift':probe});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus);
});
