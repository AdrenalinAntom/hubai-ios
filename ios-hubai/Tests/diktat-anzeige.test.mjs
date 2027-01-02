import test from 'node:test';
import assert from 'node:assert/strict';
import { block, lies } from './diktat-modell.mjs';
import { swiftLauf } from './uebersetzen.mjs';

// Antonius 02.01.: „dass es dann aufploppt und sowas“ nervt. Die Erkennung darf ihren Text nachbessern, ohne dass
// etwas aufgeht, der Versand anhält oder er Fassungen vergleichen muss. Nur ein echter Abbruch bringt den Text zurück ins Feld.
const swift = lies('Hubai/Nativ.swift');
const anzeige = block(swift, 'private struct DiktatAnzeige');
const mikro = block(swift, 'final class ChatMikro:');

// [vor dem Stopp, Abschluss]: Zahlen, Verneinungen, Namen und gewöhnliche Korrekturen
const live = [
  ['Überweise 100','Überweise 10'],
  ['Hub AI überweise 100 Euro','Hubai überweise 10 Euro'],
  ['Überweise 10','Überweise 100'],
  ['Preis 10,50 €','Preis 10,5 €'],
  ['Preis 1.000 Euro','Preis 1.00 Euro'],
  ['Abstand 10 mm','Abstand 10 m'],
  ['Wert -10','Wert 10'],
  ['Preis zehn Euro','Preis hundert Euro'],
  ['Preis 10','Preis 10 000'],
  ['Überweise 1 . 000 Euro','Überweise 1 , 000 Euro'],
  ['Überweise 1 , 000 Euro','Überweise 1 . 000 Euro'],
  ['Preis 10 , 50','Preis 10 . 50'],
  ['Preis 10 ,','Preis 10 , 50 Euro'],
  ['Preis 10 .','Preis 10 . 000 Euro'],
  ['Preis 10,','Preis 10, 50 Euro'],
  ['Preis 10.','Preis 10. 000 Euro'],
  ['Preis 10 , 50','Preis 10 50'],
  ['Preis 10 . 50','Preis 10.50'],
  ['Preis 10','Preis 10 Millionen'],
  ['Überweise 10','Überweise 10 , 50 Euro'],
  ['Überweise 10','Überweise 10 . 000'],
  ['Überweise zehn Millionen Euro','Überweise zwei Millionen Euro'],
  ['Überweise zehn','Überweise hundert'],
  ['Überweise zehn','Überweise zehn Millionen'],
  ['Dosis zehn Milligramm','Dosis zehn Gramm'],
  ['Dosis ein Gramm','Dosis ein Milligramm'],
  ['Dosis 10 mg','Dosis 10 mg / ml'],
  ['Dosis 10 mg/Tag','Dosis 10 mg/Woche'],
  ['Dosis 10 mg/ml','Dosis 10 g/ml'],
  ['Dosis 10 mg / Tag','Dosis 10 mg / Woche'],
  ['Dosis 10 mg/ Tag','Dosis 10 mg/ Woche'],
  ['Dosis 10 mg /Tag','Dosis 10 mg /Woche'],
  ['Dosis 10 mg/Tag guten Morgn','Dosis 10 mg/Tag guten Morgen'],
  ['Preis 10 €','Preis 10 € pro Monat'],
  ['Preis 10 €','Preis 10 € / Monat'],
  ['Preis 10 €','Preis 10 € monatlich'],
  ['Preis 10 € monatlich','Preis 10 € jährlich'],
  ['Preis 10 € im Monat','Preis 10 € im Jahr'],
  ['Dosis 10 mg alle zwei Tage','Dosis 10 mg alle zwei Wochen'],
  ['Dosis 10 mg alle 2 Tage','Dosis 10 mg alle 2 Wochen'],
  ['Dosis 10 mg alle zwei Tage guten Morgn','Dosis 10 mg alle zwei Tage guten Morgen'],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder. Alle schlafen'],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder im Alter von vier Jahren'],
  ['Termin um 10 Uhr, guten Morgn','Termin um 10 Uhr, guten Morgen'],
  ['Termin um 10 Uhr guten Morgn','Termin um 10 Uhr guten Morgen'],
  ['Guten Morgn um 10 Uhr','Guten Morgen um 10 Uhr'],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder und alle schlafen'],
  ['Ich habe 2 Kinder.','Ich habe 2 Kinder. Alle schlafen'],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder. Jeden Tag üben wir'],
  ['Preis 10 €','Preis 10 € alle zwei Monate'],
  ['Preis 10 €','Preis 10 € im Monat'],
  ['Preis 10 €','Preis 10 € in der Woche'],
  ['Preis 10 €','Preis 10 € jeden zweiten Monat'],
  ['Rabatt 10','Rabatt 10 Prozent'],
  ['Rabatt zehn','Rabatt zehn Prozent'],
  ['Rabatt 10','Rabatt 10 %'],
  ['Preis 10 €','Preis 10 €, danke'],
  ['Termin um 10 Uhr','Termin um 10 Uhr, bitte bestätigen'],
  ['Termin um 10 Uhr','Termin um 10 Uhr. Bitte bestätigen'],
  ['Termin um 10 Uhr.','Termin um 10 Uhr, bitte bestätigen'],
  ['Dosis 10 mg','Dosis 10 mg pro ml'],
  ['Dosis ein Gramm','Dosis ein Gramm / ml'],
  ['Ich habe eine Frage','Ich habe eine Frage, die wichtig ist'],
  ['Ich habe eine frage','Ich habe eine Frage'],
  ['Dosis 10 mg pro Tag','Dosis 10 mg pro Stunde'],
  ['Dosis 10 mg pro Tag','Dosis 10 mg pro Tag morgens'],
  ['Dosis 10 mg pro Tag','Dosis 10 mg pro Tag.'],
  ['Es ist ein schöner Tag','Es ist ein schöner Tag heute'],
  ['Dosis zehn Milligramm','Dosis zehn Milligramm heute'],
  ['Dosis 10 Milligramm','Dosis 10 Gramm'],
  ['Überweise zehn','Überweise zehn Euro'],
  ['Überweise einhundert','Überweise zweihundert'],
  ['Bitte Hub AI nicht löschen','Bitte Hubai nicht löschen'],
  ['Bitte Hub AI öffnen','Bitte hubai öffnen und um 10 Uhr anrufen'],
  ['Bitte Test Flight prüfen','Bitte Testflight prüfen und um 10 Uhr anrufen'],
  ['Bitte Hub AI nicht löschen','Bitte Hubai nicht löschen und um 10 Uhr anrufen'],
  ['Bitte Test Flight prüfen','Bitte TestFlight prüfen und um 10 Uhr anrufen'],
  ['Ich komme nicht','Ich komme'],
  ['Ich komme','Ich komme nicht'],
  ['Ich kann','Ich kann nicht kommen'],
  ['Ich komme nicht','Ich komme heute nicht'],
  ['Ich komme nicht','Ich komme heute doch'],
  ['Überweise zehn Euro','Überweise zehn Dollar'],
  ['Überweise zehn Euro','Überweise zehn Cent'],
  ['Kein Termin','Ein Termin'],
  ['Ich gehe nie','Ich gehe nicht'],
  ['Termin morgens','Termin morgen'],
  ['Termin morgens hier','Termin morgen hier'],
  ['Guten Morgn','Guten Morgen'],
  ['Ich','Wir kommen'],
  ['Preis 10','Preis 10 Euro'],
  ['Termin 10 Uhr','Termin 10 Uhr morgen'],
];
const weitere = [
  ['ja ja','ja ja'], ['ja bitte ja bitte','ja bitte ja bitte'], ['Sehr sehr gut','Sehr sehr'],
  ['Ich komme','Ich komme.'], ['Ich komme','Ich komme heute Abend'], ['Plan steht','Heute Abend'], ['','Termin morgen']
];
const paare = [...live, ...weitere];

// Nach einem Abbruch zählt der Text mit mehr Wörtern, bei gleich vielen der bisherige.
const abbrueche = [
  ['Ich komme','Ich komme nicht','Ich komme nicht'],
  ['Ich komme nicht','Ich komme','Ich komme nicht'],
  ['Ich komme','Nein ich komme','Nein ich komme'],
  ['Ich komme','Wir kommen','Ich komme'],
  ['Ich komme','Wir fahren später','Wir fahren später'],
  ['Überweise 10','Überweise 100','Überweise 10'],
  ['Überweise 10','Überweise 10 000 Euro','Überweise 10 000 Euro'],
  ['Ich komme','','Ich komme'],
  ['','Ich komme','Ich komme']
];

test('Nichts am Diktat ploppt auf oder hält den Versand an', () => {
  assert.doesNotMatch(swift, /Diktat geändert|Diktat hat sich geändert|Diktatfassungen|Fassungen vergleichen|wiederholt sich etwas/);
  assert.doesNotMatch(swift, /vergleichAuf|mic\.fassungen|diktatVergleichBlatt/);
});

test('Ein Abbruch kommt weiter zurück ins Feld', () => {
  assert.match(block(swift,'private func diktatFertig('), /let grund = fehler \?\?[\s\S]*if let grund \{ return m\.diktatZurueck/);
  assert.match(block(swift,'private func micFertig('), /guard direkt, fehler == nil, hatText else \{ return \}/);
  assert.match(block(mikro,'private func empfang('), /d\["fehler"\] as\? String \?\? ab \?\? hinweis/);
});

// Der unveränderte App-Code. Ersetzt sind nur Plattform, Erkennung und Haptik.
test('Swift: Der Abschluss gilt ohne Hinweis, ein Abbruch verliert keinen Text', t => {
  const r = swiftLauf({ 'probe.swift': `import Foundation
protocol ObservableObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T }
struct UIImpactFeedbackGenerator {
    enum Stil { case medium }
    init(style: Stil) {}
    func impactOccurred() {}
}
@MainActor final class Sprache {
    static let shared = Sprache()
    var startNr = 0
    func start(melden: ([String:Any]) -> Void, bereit: () -> Void, mitVergleich: Bool, startErsetzt: () -> Void) { startNr += 1 }
    func stop() {}
    func zumPruefenStoppen() {}
    func abbrechen() {}
}
${anzeige}
@MainActor
${mikro}
extension ChatMikro {
    /// Liefert Text und Grund der einen Rückgabe.
    static func lauf(_ vor: [String], vorschau: [String], ende: [String:Any], pfeil: Bool, wechsel: Bool = false) -> (String, String?) {
        let mic = ChatMikro()
        var raus = [(String, String?)]()
        var blase: String?
        mic.start(eingabefeld: true) { raus.append(($0, $1)) }
        mic.bereit = true
        for v in vor where !v.isEmpty {
            mic.empfang(["art":"mic","text":v])
            precondition(mic.text == v)
        }
        if pfeil { mic.abgeben(text: { blase = $0 }, fertig: { raus.append(($0, $1)) }) } else { mic.stop() }
        for v in vorschau where !v.isEmpty {
            mic.empfang(["art":"mic","text":v,"prueft":true])
            precondition(mic.text == v && raus.isEmpty && (!pfeil || blase == v))
        }
        if wechsel { Sprache.shared.startNr += 1 }
        mic.empfang(ende.merging(["art":"mic","fertig":true]) { a, _ in a })
        mic.empfang(["art":"mic","text":"zu spät","fertig":true])
        precondition(raus.count == 1 && mic.text == raus[0].0 && !mic.hoert && !mic.abgegeben)
        return raus[0]
    }
}
@main struct Probe {
    @MainActor static func main() {
        let paare: [[String]] = ${JSON.stringify(paare)}
        let abbrueche: [[String]] = ${JSON.stringify(abbrueche)}
        for pfeil in [false, true] {
            for p in paare {
                for (vor, vorschau) in [([p[0]], []), ([p[0], p[1]], []), ([p[0]], [p[1]]), ([p[0]], [p[1], p[0]])] as [([String], [String])] {
                    let (text, grund) = ChatMikro.lauf(vor, vorschau: vorschau, ende: ["text":p[1]], pfeil: pfeil)
                    precondition(text == p[1] && grund == nil, "\\(p) \\(text) \\(grund ?? "-")")
                }
            }
            for p in abbrueche {
                for vorschau in [[], [p[1]]] {
                    for art in 0...2 {
                        var ende: [String:Any] = ["text":p[1]]
                        if art == 0 { ende["unterbrochen"] = true }
                        if art == 1 { ende["fehler"] = "Abbruch" }
                        let (text, grund) = ChatMikro.lauf([p[0]], vorschau: vorschau, ende: ende, pfeil: pfeil, wechsel: art == 2)
                        precondition(text == p[2] && grund != nil, "\\(p) \\(art) \\(text)")
                    }
                }
            }
            // Ohne Abschlusstext ist offen, ob das Ende fehlt: nicht ungesehen senden.
            let (text, grund) = ChatMikro.lauf(["Ich komme"], vorschau: [], ende: ["text":""], pfeil: pfeil)
            precondition(text == "Ich komme" && grund != nil)
            // Ganz ohne Text kein Hinweis auf Text im Feld, dann heißt es „nichts verstanden“.
            let leer = ChatMikro.lauf([], vorschau: [], ende: ["text":""], pfeil: pfeil)
            precondition(leer.0.isEmpty && leer.1 == nil)
        }
        print("Diktat ok")
    }
}` });
  if (!r) return t.skip('Swift fehlt');
  assert.equal(r.code, 0, r.aus);
  assert.match(r.aus, /Diktat ok/);
});
