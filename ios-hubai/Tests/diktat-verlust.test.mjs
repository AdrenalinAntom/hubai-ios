// Geht beim langen Diktat etwas verloren? Er „spricht“ markierte Abschnitte (A1 A2 A3, B1 …), iPhone und hubai melden sie in
// verschiedener Reihenfolge, und am Ende muss jede Marke genau einmal dastehen: nichts fehlt, nichts ist doppelt, nichts erfunden.
// Alles rechnet ein Modell (diktat-modell.mjs), das der Quelltext und, wo ein Übersetzer da ist, der echte Swift-Code bestätigen.
// Kein Mikrofon, kein Netz, kein Versand, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { Abschnitt, Chat, Erkennung, block, hintenSchreiben, lies } from './diktat-modell.mjs';
import { swiftLauf } from './uebersetzen.mjs';

const nativ = lies('Hubai/Nativ.swift'), app = lies('Hubai/HubaiApp.swift');
const sprache = app.slice(app.indexOf('final class Sprache {'));
const abschnittQuelle = block(app, 'private struct DiktatAbschnitt');
const [A, B, C, D] = ['A', 'B', 'C', 'D'].map(marke => [1, 2, 3].map(n => marke + n).join(' '));

// Ein Diktat vom Tipp aufs Mikrofon an
const diktat = (entwurf = '', bilder = []) => {
  const c = new Chat(entwurf, bilder);
  const e = new Erkennung((text, fertig) => fertig ? c.fertig(text) : c.meldung(text));
  let gesagt = [];   // im laufenden Erkennungsauftrag
  c.starten();
  const d = {
    c, e,
    // Der Rekorder nimmt alles auf. Das iPhone meldet nach jedem Wort den ganzen Auftrag, oder es hängt noch hinterher.
    spricht(text, erkannt = true) {
      for (const wort of text.split(' ')) {
        e.ton.push(wort);
        gesagt.push(wort);
        if (erkannt) d.erkennt();
      }
    },
    erkennt() { e.iphone(gesagt.join(' '), 0.2, gesagt.length); },
    pause() { e.auftragEnde(); gesagt = []; },
    stopp() { c.stopp(); e.stopp(); },
    pfeil() { c.pfeil(); e.stopp(); },
  };
  return d;
};

test('Während der Aufnahme und über Pausen: Bei jeder Meldung steht alles Gesagte da, egal wann hubai antwortet', () => {
  for (const reihe of [[0, 1, 2], [2, 1, 0], [1, 2, 0]]) {
    for (const ohneNetz of [[], [1], [0, 1, 2]]) {
      const d = diktat('Notiz:', ['Foto.jpg']), bisher = [];
      const steht = () => assert.equal(d.c.feld, 'Notiz: ' + bisher.join(' '), JSON.stringify({ reihe, ohneNetz }));
      for (const text of [A, B, C]) {
        for (const wort of text.split(' ')) { bisher.push(wort); d.spricht(wort); steht(); }
        d.pause();
        steht();
      }
      bisher.push(D);
      d.spricht(D);
      for (const nr of reihe) { d.e.hubai(nr, ohneNetz.includes(nr) ? null : undefined); steht(); }
      assert.deepEqual([d.c.eingabe, d.c.bilder, d.c.hoert], ['Notiz:', ['Foto.jpg'], true], 'Zwischenstände stehen nie im Entwurf');
    }
  }
});

test('Stopp: Worte, die beim Tippen noch niemand erkannt hatte, kommen vom iPhone oder von hubai nach', () => {
  const nachlauf = {
    'das iPhone liefert nach, hubai fehlt': d => { d.erkennt(); d.e.auftragEnde(); d.e.hubai(1, null); },
    'das iPhone bleibt stumm, hubai hat sie gehört': d => { d.e.abschliessen(); d.e.hubai(1); },
    'hubai antwortet ohne sie, dann kommt das iPhone': d => { d.e.hubai(1, B); d.erkennt(); d.e.auftragEnde(); },
  };
  for (const [fall, weiter] of Object.entries(nachlauf)) {
    const d = diktat('Notiz:', ['Foto.jpg']);
    d.spricht(A);
    d.pause();
    d.e.hubai(0);
    d.spricht(B);
    d.spricht(C, false);
    d.stopp();
    assert.equal(d.c.feld, `Notiz: ${A} ${B}`, fall);
    weiter(d);
    assert.deepEqual([d.c.eingabe, d.c.bilder, d.c.gesendet], [`Notiz: ${A} ${B} ${C}`, ['Foto.jpg'], []], fall);
  }
});

test('Späte Korrektur: hubais Fassung ersetzt nur das Diktat, und Tippen hält sie nicht auf', () => {
  const d = diktat('Notiz:', ['Foto.jpg']);
  d.spricht(A);
  d.pause();
  d.spricht(B);
  d.stopp();
  hintenSchreiben(d.c, ' Gruß');
  d.c.tippen(`Notiz: ${A} neu`);   // mitten hinein
  assert.deepEqual([d.c.feld, d.c.hoert, d.c.prueft], [`Notiz: ${A} ${B} Gruß`, true, true], 'die Prüfung läuft weiter');
  d.e.auftragEnde();
  d.e.hubai(1, 'B1, B2: B3!');
  d.e.hubai(0, 'A1, A2 und A3.');
  assert.deepEqual([d.c.eingabe, d.c.bilder, d.c.gesendet], ['Notiz: A1, A2 und A3. B1, B2: B3! Gruß', ['Foto.jpg'], []]);
});

test('Nach dem Versand schreibt die Blase bis zum letzten Wort mit, das Feld gehört schon der nächsten Nachricht', () => {
  const d = diktat('Notiz:', ['Foto.jpg']);
  d.spricht(A);
  d.pause();
  d.spricht(B);
  d.spricht(C, false);
  d.pfeil();   // schnell gesendet: C hat noch niemand erkannt
  assert.deepEqual([d.c.feld, d.c.blase.text, d.c.gesendet], ['', `Notiz: ${A} ${B}`, []]);
  hintenSchreiben(d.c, 'Nächste');
  d.erkennt();
  assert.equal(d.c.blase.text, `Notiz: ${A} ${B} ${C}`);
  d.e.auftragEnde();
  d.e.hubai(0);
  d.e.hubai(1);
  const nachricht = { text: `Notiz: ${A} ${B} ${C}`, bilder: ['Foto.jpg'] };
  assert.deepEqual(d.c.gesendet, [nachricht]);
  d.erkennt();              // Nachzügler
  d.e.hubai(0, 'A9');
  assert.deepEqual([d.c.feld, d.c.gesendet], ['Nächste', [nachricht]]);
});

test('„Zurück ins Feld“ gleich nach dem Pfeil bringt auch die Worte mit, die noch niemand erkannt hatte', () => {
  for (const weiter of [d => { d.erkennt(); d.e.auftragEnde(); d.e.hubai(0, null); }, d => { d.e.abschliessen(); d.e.hubai(0); }]) {
    const d = diktat('Notiz:', ['Foto.jpg']);
    d.spricht(A);
    d.spricht(B, false);
    d.pfeil();
    hintenSchreiben(d.c, 'Nächste');
    d.c.zurueck();
    assert.equal(d.c.blase.text, `Notiz: ${A}`, 'nur so viel bliebe, wenn der Tipp das Mitschreiben abbräche');
    weiter(d);
    assert.deepEqual([d.c.eingabe, d.c.bilder, d.c.gesendet, d.c.blase], [`Notiz: ${A} ${B}\nNächste`, ['Foto.jpg'], [], null]);
  }
});

test('Verbindungsabbruch: Es gilt der Text vom iPhone, auch wenn hubai mittendrin wegbleibt oder zu spät antwortet', () => {
  const abbruch = [
    d => { for (const nr of [0, 1, 2]) d.e.hubai(nr, null); },
    d => { d.e.hubai(1); d.e.fertigMelden(); d.e.hubai(0); d.e.hubai(2); },   // Die Wartezeit ist um.
  ];
  for (const antworten of abbruch) {
    for (const weg of ['stopp', 'pfeil']) {
      const d = diktat();
      d.spricht(A);
      d.pause();
      d.spricht(B);
      d.pause();
      d.spricht(C);
      d[weg]();
      d.e.auftragEnde();
      antworten(d);
      assert.deepEqual([d.c.eingabe, d.c.gesendet.map(n => n.text)], weg === 'stopp' ? [`${A} ${B} ${C}`, []] : ['', [`${A} ${B} ${C}`]]);
    }
  }
});

test('Nur Stopp, der Pfeil und ausdrückliches Verwerfen beenden ein Diktat in der Ansicht, in der alten auch das Verdecken', () => {
  const abbrueche = text => (text.match(/\bmic\.abbrechen\(/g) ?? []).length;
  const verdeckt = '.onDisappear {\n            fokusFolge';
  // weggehen() kommt mit laufendem Diktat erst nach der Rückfrage. Im Mikrofonknopf: zweimal Wischen nach links und die leere Berührung.
  const orte = { 'private func weggehen()': 1, 'private var verwerfenKnopf:': 1, 'private var micKnopf:': 3, 'private func diktatVerwerfen()': 1, [verdeckt]: 1 };
  for (const [ort, zahl] of Object.entries(orte)) assert.equal(abbrueche(block(nativ, ort)), zahl, ort);
  assert.equal(abbrueche(nativ), 7);
  assert.match(nativ, /if m\.rueckweg\.isEmpty \? entwurfAktiv \|\| m\.ungeklaert : entwurfAktiv \{ verlassen = true; return \}/);
  assert.match(nativ, /private var entwurfAktiv: Bool \{[^}]*\|\| mic\.hoert \|\| mic\.prueft\s+\}/);
  // Nimmt das System die Berührung weg oder verdeckt ein anderer Bildschirm den Chat, bleibt Gesagtes in der neuen Ansicht erhalten.
  assert.match(nativ, /if druckStartetMic && umgebung\.neu && mic\.text\.isEmpty \{ mic\.abbrechen\(\) \}/);
  // Die alte bricht verdeckt immer ab, auch hinter Fotos, Dateien und Kamera: Sonst ginge ein ausstehender Versand noch hinaus.
  assert.match(block(nativ, verdeckt), /\sif !umgebung\.neu \{ mic\.abbrechen\(\) \}\s+else if !\(fotosAuf \|\| dateienAuf \|\| kameraAuf\) \{ mic\.stop\(\) \}\s+\}$/);
});

test('Die Erkennung in HubaiApp.swift rechnet so wie das Modell', () => {
  // Die Rechnung selbst vergleicht der Swift-Test unten mit dem Modell.
  assert.match(abschnittQuelle, /if ende > 0 && ab > ende && bis > ab \{\s+davor = text\s+grenze = ende\s+beginn = ab\s+\} else if !davor\.isEmpty && ab <= grenze \{[\s\S]+?if Self\.vollstaendig\(neu, fuer: text\) \|\| Self\.ganzeFassung\(neu, von: text\)[\s\S]+\} else if [^\n]+ && Self\.fremd\(neu, zu: aktuell\) \{[\s\S]+aktuell = neu\s+ende = max\(ende, bis\)\s+return text/);
  const auftrag = block(sprache, 'private func neueAufgabe()');
  assert.match(auftrag, /!self\.fertigGemeldet else \{ return \}\s+if let nr = auslauf[\s\S]+guard !self\.schliesst else \{ return \}/);
  assert.match(auftrag, /ab: transkript\.segments\.first\?\.timestamp \?\? 0,\s+bis: transkript\.segments\.last\.map \{ \$0\.timestamp \+ \$0\.duration \} \?\? 0\)/);
  assert.match(auftrag, /self\.roh\[nr\] = self\.teilText[\s\S]*?if !self\.pauseBeendet \{ self\.abgleichen\(nr\) \}/);
  assert.match(auftrag, /if self\.nutzerStop \|\| [^\n]+\{\s+self\.abschliessen\(\)\s+\} else \{\s+(?:\/\/[^\n]+\s+)?self\.abschnittWechseln\(\)/);
  assert.match(block(sprache, 'private func gesamt()'), /for i in 0\.\.<roh\.count \{ teile\.append\(genau\[i\] \?\? roh\[i\]\) \}\s+if stoppNr == nil && !schliesst \{ teile\.append\(teilText\) \}/);
  assert.match(block(sprache, 'private func abschnittAbgeben()'), /let wav = aufnahme\.schneiden\(weiter: naechsteAnfrage, kurzBehalten: nachSchnitt\)\s+guard stoppNr == nil else \{ return \}\s+let t = teilText\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\s+teilText = ""\s+vorabWeg\(\)[\s\S]*?wav\.dropFirst\(44\)\.allSatisfy[\s\S]+if unklar \{ unterbrochen = true \}[\s\S]+guard !t\.isEmpty \|\| [^\n]+ else \{ return \}[\s\S]+roh\.append\(t\)/);
  assert.match(block(sprache, 'private func abgleichen('), /: DiktatAbschnitt\.vollstaendig\(t, fuer: roh\[nr\]\)\s+genau\[nr\] = !echoVerdacht && passt \? t : nil/);
  assert.match(block(sprache, 'private func hubaiAntwort('), /vorschlaege\[nr\] = t\s+abgleichen\(nr\)\s+\}\s+guard !fertigGemeldet else \{ return \}\s+if nachpruefung == nr \{[\s\S]+naechstenTonPruefen\(\)\s+\}\s+if schliesst \{\s+if offen <= 0 \{ fertigMelden\(\) \}/);
  assert.match(block(sprache, 'func stop()'), /if stoppNr == nil, let wav = aufnahme\.schneiden\(kurzBehalten: nachSchnitt\) \{\s+roh\.append\(teilText\)\s+stoppNr = roh\.count - 1[\s\S]*asyncAfter\(deadline: \.now\(\) \+ 1\.5\) \{\s+if self\.lauf == l \{ self\.abschliessen\(\) \}/);
  assert.match(block(sprache, 'private func abschliessen()'), /if stoppNr == nil \{ abschnittAbgeben\(\) \}\s+schliesst = true\s+stopIntern\(\)\s+if offen <= 0 \{ return fertigMelden\(\) \}/);
});

// Meldungen des iPhones zu einem Erkennungsauftrag: [Text, Beginn, Ende] in Sekunden
test('Live-Korrektur von App-Namen lässt den Satz und die Verneinung stehen', () => {
  assert.match(sprache, /a\.shouldReportPartialResults = true[\s\S]+a\.contextualStrings = \["Hubai", "Codex", "TestFlight"\]/);
  for (const [alt, neu] of [["Öffne Hubai und Test Flut","Öffne Hubai und Test Flight"],["Hubai, Termin um zehn Uhr","Hub AI, Termin um 11:30"],["TestFlight, Termin um zehn Uhr","Test Flight, Termin um 11:30"],["Hub AI, Termin um 10:30","Hubai, Termin um 11:30"],["Test Flight, Termin um 10:30","TestFlight, Termin um 11:30"],["Öffne Hubai","Öffne Hubert"],["Öffne Hub Ei","Öffne Hub AI"],["Öffne Test Flut","Öffne Test Flight"]]) {
    const d = new Abschnitt();
    d.uebernehmen(alt,0,3);
    assert.equal(d.uebernehmen(neu,0,3),neu);
  }
  for (const [alt, neu] of [["Bitte Hub AI morgen öffnen","Bitte Hub Ei öffnen"],["Test Flight heute öffnen","Test Flut öffnen"],["Bitte Hub AI morgen per E-Mail informieren","Bitte Hubai per E Mail informieren"]]) {
    const d = new Abschnitt();
    d.uebernehmen(alt,0,3);
    assert.equal(d.uebernehmen(neu,0,3),alt);
  }
  const b = new Abschnitt();
  b.uebernehmen("Bitte Hub AI morgen öffnen",0,3);
  assert.equal(b.uebernehmen("Bitte Hubai morgen öffnen",0,3),"Bitte Hubai morgen öffnen");
  assert.equal(b.uebernehmen("Bitte Hub AI öffnen",0,3),"Bitte Hubai morgen öffnen");
  const a = new Abschnitt();
  a.uebernehmen("Bitte Hub AI nicht löschen", 0, 3);
  assert.equal(a.uebernehmen("Bitte Hubai nicht löschen", 0, 3), "Bitte Hubai nicht löschen");
  assert.equal(a.uebernehmen("Bitte Hubai löschen", 0, 3), "Bitte Hubai nicht löschen");
});
const korrekturen = [
  ['ein tausend zweihundert', '1200 € an Max'], ['drei Komma fünf', '3,5'], ['zwölf Uhr dreißig', '12:30'], ['0 1 7 6', '0176'],
  ['DE 12 34 56 78', 'DE12345678'], ['Haus Meister Dienst anrufen', 'Hausmeisterdienst anrufen'], ['Hast du das gemacht', 'Hat er dass gemach'],
  ['Ich komme', 'Wir kommen'], ['Ich habe eine frage', 'Ich habe keine Frage mehr'], ['Guten Morgn zusammen', 'Guten Morgen zusammen'],
  ['Überweise zehn Euro', 'Überweise hundert Euro'], ['Öffne Test Flut', 'Öffne TestFlight']
];
const zweiteSaetze = [
  ['Das ist gut', 'Aber das müssen wir morgen noch einmal prüfen'], ['Ich komme heute nicht', 'Und ich komme morgen auch nicht'],
  ['Schreib dem Max', 'Und sag dem Max er soll morgen kommen'], ['Ich komme heute nicht', 'Morgen komme ich nicht so spät']
];
const ganze = [
  ['Bitte Hub AI öffnen', 'Danach das Licht aus', 'Bitte Hubai öffnen, danach das Licht aus.'],
  ['Überweise ein tausend zweihundert Euro', 'Und ruf Max an', 'Überweise 1200 € und ruf Max an'],
  ['Der Haus Meister kommt', 'Mach bitte die Tür auf', 'Der Hausmeister kommt. Mach bitte die Tür auf.'],
  ['Der Haus Meister kommt', 'Und mach bitte auf', 'Der Hausmeister kommt und mach bitte auf']
];
// Je Satz [erst gehört, nachgebessert]. Daraus alle Paare, drei Arten von Zeiten und jede Reihenfolge, in der nichts gemeldet
// wird, bevor er es gesagt hat: erst der erste Satz, die ganze Aufnahme nach Beginn des zweiten, Verspätetes beliebig.
const saetze = [
  ['Bitte Hub AI öffnen', 'Bitte Hubai öffnen'], ['Überweise ein tausend zweihundert Euro', 'Überweise 1200 €'], ['Der Haus Meister kommt', 'Der Hausmeister kommt'],
  ['Danach das Licht aus', 'Danach das Licht aus.'], ['Und ruf Max an', 'Und ruf Max an.'], ['Ich komme heute nicht', 'Ich komme heute nicht.'],
  ['Und ich komme morgen auch nicht', 'Und ich komm morgen auch nicht'], ['Termin um zwölf Uhr dreißig', 'Termin um 12:30'], ['Das ist gut', 'Das ist gut.']
];
const reihen = (() => {
  const alle = l => l.length < 2 ? [l] : l.flatMap((x, i) => alle([...l.slice(0, i), ...l.slice(i + 1)]).map(r => [x, ...r]));
  const anzahl = s => s.split(' ').length, aus = [];
  for (const a of saetze) for (const b of saetze) {
    if (a === b) continue;
    const teil = s => s.split(' ').slice(0, 3).join(' ');
    for (const [za, zb, zg] of [[[0, 0], [0, 0], [0, 0]], [[0.3, 3], [4, 6], [0.3, 6]], [[0.3, 4], [3.8, 6], [0.3, 6]]]) {
      const teile = [[a[0], ...za], [a[1], ...za], [teil(b[0]), ...zb], [b[0], ...zb], [a[1] + ' ' + b[1], ...zg]];
      for (const meldungen of alle(teile)) if (meldungen[0] === teile[0] && meldungen.indexOf(teile[4]) > Math.min(meldungen.indexOf(teile[2]), meldungen.indexOf(teile[3]))) aus.push({ meldungen, hoechstens: Math.max(anzahl(a[0]), anzahl(a[1])) + Math.max(anzahl(b[0]), anzahl(b[1])) });
    }
  }
  return aus;
})();
const folgen = [
  ...ganze.flatMap(([a, b, g]) => [[[a, 0, 0], [b, 0, 0], [g, 0, 0]], [[a, 0.3, 3], [b, 4, 6], [g, 0.3, 6]]]),
  ...reihen.filter((_, i) => i % 29 === 0).map(f => f.meldungen),
  ...korrekturen.flatMap(([a, b]) => [[[a, 0, 0], [b, 0, 0]], [[a, 0.3, 3], [b, 0.3, 4]]]),
  ...zweiteSaetze.map(([a, b]) => [[a, 0, 0], ...b.split(' ').map((_, i, w) => [w.slice(0, i + 1).join(' '), 0, 0])]),
  [["Bitte Hub AI morgen per E-Mail informieren",0,3],["Bitte Hubai per E Mail informieren",0,3]],
  [["Bitte Hub AI morgen öffnen",0,3],["Bitte Hub Ei öffnen",0,3]],
  [["Test Flight heute öffnen",0,3],["Test Flut öffnen",0,3]],
  [["Hub AI, Termin um 10:30",0,3],["Hubai, Termin um 11:30",0,3]],
  [["Test Flight, Termin um 10:30",0,3],["TestFlight, Termin um 11:30",0,3]],
  [["Hubai, Termin um zehn Uhr",0,3],["Hub AI, Termin um 11:30",0,3]],
  [["TestFlight, Termin um zehn Uhr",0,3],["Test Flight, Termin um 11:30",0,3]],
  [["Öffne Hubai und Test Flut",0,3],["Öffne Hubai und Test Flight",0,3]],
  [["Öffne Hubai",0,3],["Öffne Hubert",0,3]],
  [["Öffne Hub Ei",0,3],["Öffne Hub AI",0,3]],
  [["Öffne Test Flut",0,3],["Öffne Test Flight",0,3]],
  [["Bitte Hub AI morgen öffnen",0,3],["Bitte Hubai morgen öffnen",0,3],["Bitte Hub AI öffnen",0,3]],
  [["Öffne TestFlight morgen",0,3],["Öffne Test Flight",0,3]],
  [["Bitte Hub AI nicht löschen",0,3],["Bitte Hubai nicht löschen",0,3],["Bitte Hubai löschen",0,3]],
  [["Öffne Test Flight",0,2],["Öffne TestFlight",0,2]],
  [[A, 0, 0], [B, 0, 0]],
  [[A, 0.2, 4], [B, 3.9, 6]],
  [[A, 0.2, 4], [B, 4.5, 6], [`${A} ${B} C1`, 0.2, 7]],
  [[A, 0, 0], ['B1 B2', 0, 0]],
  [['A1 A2', 0, 2], ['B1 B2', 4, 6], ['A1 X2 B1 B2 C1 C2', 0, 9], ['a1, a2. B1 B2 C1', 0, 9]],
  ...[['Ich komme heute nicht', 'Und dann fahren wir heim', 'Morgen ruft Max an']].map(saetze => [...saetze.flatMap(s => s.split(' ').map((_, i, w) => [w.slice(0, i + 1).join(' '), 0, 0])),
    ['Ich komme heute', 0, 0], [saetze.join(' ') + ' zurück', 0, 0]]),
  [['', 0, 0], [' Ä1  Ä2 ', 0, 1], ['ä1 Ä2 3', 0, 2], ['4', 3, 4], ['Ä1', 0, 1]],
];
const gewuerfelt = (() => {
  let z = 1;
  const wurf = n => (z = z * 48271 % 2147483647) % n;
  const worte = ['A1', 'A2', 'a2,', 'B1', 'B2.', 'Ä1'];
  return Array.from({ length: 500 }, () => Array.from({ length: 2 + wurf(5) }, () => {
    const ab = wurf(8) / 2;
    return [Array.from({ length: wurf(5) }, () => worte[wurf(worte.length)]).join(' '), ab, ab + wurf(6) / 2];
  }));
})();

test('DiktatAbschnitt im echten Swift-Code rechnet wie das Modell', { timeout: 300_000 }, t => {
  const alle = [...folgen, ...gewuerfelt].map(folge => {
    const abschnitt = new Abschnitt();
    return folge.map(([text, ab, bis]) => ({ text, ab, bis, danach: abschnitt.uebernehmen(text, ab, bis) }));
  });
  const r = swiftLauf({
    'Abschnitt.swift': 'import Foundation\n' + abschnittQuelle.replace('private struct', 'struct'),
    'folgen.json': JSON.stringify(alle),
    'Lauf.swift': String.raw`import Foundation
struct Meldung: Decodable {
    let text, danach: String
    let ab, bis: Double
}
@main struct Lauf {
    static func main() throws {
        let folgen = try JSONDecoder().decode([[Meldung]].self, from: Data(contentsOf: URL(fileURLWithPath: "folgen.json")))
        for folge in folgen {
            var abschnitt = DiktatAbschnitt()
            abschnitt.mitVergleich = true
            for m in folge {
                let ist = abschnitt.uebernehmen(m.text, ab: m.ab, bis: m.bis)
                precondition(ist == m.danach, "\(ist) bei \(m) in \(folge)")
            }
        }
        var alt = DiktatAbschnitt()
        _ = alt.uebernehmen("Hub AI überweise 100 Euro", ab:0, bis:3)
        precondition(alt.uebernehmen("Hubai überweise 10 Euro", ab:0, bis:3) == "Hub AI überweise 100 Euro")
        var neu = DiktatAbschnitt()
        neu.mitVergleich = true
        _ = neu.uebernehmen("Hub AI überweise 100 Euro", ab:0, bis:3)
        precondition(neu.uebernehmen("Hubai überweise 10 Euro", ab:0, bis:3) == "Hubai überweise 10 Euro")
        print("DiktatAbschnitt ok, \(folgen.count) Folgen")
    }
}
`,
  });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-3000)); assert.match(r.aus, /DiktatAbschnitt ok/);
});

test('Nach einer Pause bleibt der Satz davor stehen, auch ohne oder mit überlappenden Zeiten', () => {
  const A = 'Ich komme heute', B = 'Morgen ruft Max'; // echte Wörter: „A1“ und „B1“ gälten als Zahlen
  const nachPause = (zeitA, zeitB, hubai) => {
    const d = diktat();
    d.e.ton.push(A);
    d.e.iphone(A, ...zeitA);
    d.e.ton.push(B);
    d.e.iphone(B, ...zeitB);
    const imFeld = d.c.feld;
    d.stopp();
    d.e.auftragEnde();
    d.e.hubai(0, hubai);
    return [imFeld, d.c.eingabe];
  };
  for (const [zeitA, zeitB] of [[[0.2, 4], [4.5, 6]], [[0, 0], [0, 0]], [[0.2, 4], [3.9, 6]]]) {
    for (const hubai of [null, `${A} Morgen ruf Max`, undefined]) assert.deepEqual(nachPause(zeitA, zeitB, hubai), [`${A} ${B}`, `${A} ${B}`]);
  }
});

test('Wort für Wort ohne Zeiten: Jeder Satz nach einer Pause kommt dazu, nichts steht doppelt', () => {
  const a = new Abschnitt(), saetze = ['Ich komme heute nicht', 'Und dann fahren wir heim', 'Morgen ruft Max an'];
  let bisher = '';
  for (const satz of saetze) {
    const w = satz.split(' ');
    w.forEach((_, i) => {
      const teil = w.slice(0, i + 1).join(' ');
      assert.equal(a.uebernehmen(teil, 0, 0), (bisher + ' ' + teil).trim());
    });
    bisher = (bisher + ' ' + satz).trim();
  }
  assert.equal(a.uebernehmen('Ich komme heute', 0, 0), bisher, 'eine alte Teilfassung ändert nichts');
  assert.equal(a.uebernehmen(bisher + ' zurück', 0, 0), bisher + ' zurück', 'die ganze Aufnahme ersetzt alles');
});

test('Korrekturen hängen nichts doppelt an, ohne und mit Zeiten', () => {
  for (const [alt, neu] of korrekturen) for (const [ab, bis] of [[0, 0], [0.3, 3]]) {
    const a = new Abschnitt();
    a.uebernehmen(alt, ab, bis);
    assert.doesNotMatch(a.uebernehmen(neu, ab, bis + (bis && 1)), new RegExp('^' + alt + ' .*' + neu), alt);
  }
  // Nach Zeiten an derselben Stelle: immer eine Korrektur, auch wenn kein Wort gleich bleibt.
  const a = new Abschnitt();
  a.uebernehmen('Hallo wie geht', 0.3, 2);
  assert.equal(a.uebernehmen('Morgen ruft Max an', 0.3, 3), 'Morgen ruft Max an');
});

test('Ein zweiter Satz mit denselben Wörtern wächst Wort für Wort weiter', () => {
  for (const [alt, satz] of zweiteSaetze) {
    const a = new Abschnitt(), w = satz.split(' ');
    a.uebernehmen(alt, 0, 0);
    w.forEach((_, i) => a.uebernehmen(w.slice(0, i + 1).join(' '), 0, 0));
    assert.equal(a.text, alt + ' ' + satz);
  }
});

test('Kommt danach die ganze Aufnahme zusammengezogen, steht nichts doppelt', () => {
  for (const [a, b, ganz] of ganze) for (const zeiten of [[[0, 0], [0, 0], [0, 0]], [[0.3, 3], [4, 6], [0.3, 6]]]) {
    const d = new Abschnitt();
    d.uebernehmen(a, ...zeiten[0]);
    d.uebernehmen(b, ...zeiten[1]);
    assert.equal(d.text, `${a} ${b}`);
    assert.equal(d.uebernehmen(ganz, ...zeiten[2]), ganz);
  }
});

test('Satzpaare in jeder Reihenfolge ergeben nie mehr Wörter, als gesagt wurden', () => {
  const schlecht = [];
  for (const folge of reihen) {
    const d = new Abschnitt();
    for (const m of folge.meldungen) {
      const text = d.uebernehmen(...m);
      if (text.split(' ').length > folge.hoechstens) { schlecht.push([text, ...folge.meldungen]); break; }
    }
  }
  assert.equal(schlecht.length, 0, `${schlecht.length} von ${reihen.length}: ` + JSON.stringify(schlecht.slice(0, 8), null, 1));
});

test('Ändert das iPhone nach einer Pause ein früheres Wort, geht es trotzdem weiter', () => {
  const d = diktat();
  d.e.iphone('A1 A2', 0, 2);
  d.e.iphone('B1 B2', 4, 6);
  assert.equal(d.c.feld, 'A1 A2 B1 B2');
  d.e.iphone('A1 X2 B1 B2 C1 C2', 0, 9);
  d.e.iphone('A1 X2 B1 B2 C1 C2 D1 D2', 0, 12);
  assert.equal(d.c.feld, 'A1 X2 B1 B2 C1 C2 D1 D2');
});

// Ab hier: Verluste in der Erkennung, die es noch gibt. Die Tests halten fest, was heute fehlt.
// Wird das berichtigt, schlagen sie an, und ihre Erwartungen gehören umgedreht.

test('Befund 3, nur gemeldet: Erkennt das iPhone bis zu einer Pause nichts, wird auch die Aufnahme davon weggeworfen', () => {
  const d = diktat();
  d.spricht(A, false);
  d.pause();
  d.spricht(B);
  d.stopp();
  d.e.auftragEnde();
  d.e.hubai(0);
  assert.deepEqual([d.c.eingabe, d.e.anHubai], [B, [B]], 'hubai bekommt A nie zu hören');
  const amStopp = diktat();
  amStopp.spricht(A, false);
  amStopp.stopp();
  amStopp.e.abschliessen();
  amStopp.e.hubai(0);
  assert.equal(amStopp.c.eingabe, A, 'direkt vor Stopp geht dieselbe Aufnahme noch an hubai');
});

test('Befund 4, nur gemeldet: Hört hubai ein Wort anders als das iPhone, zählt sein ganzer Abschnitt nicht', () => {
  const abschnitt = hubai => {
    const d = diktat();
    d.e.ton.push(A, B, C);
    d.e.iphone(`${A} ${C}`, 0.2, 9);   // B ist dem iPhone entgangen
    d.stopp();
    d.e.auftragEnde();
    d.e.hubai(0, hubai);
    return d.c.eingabe;
  };
  assert.equal(abschnitt(), `${A} ${B} ${C}`);
  assert.equal(abschnitt(`A1 X2 A3 ${B} ${C}`), `${A} ${C}`, 'B hat hubai gehört, es kommt trotzdem nicht an');
});

test('Befund 5, nur gemeldet: Vom iPhone zählt nach Stopp nur, was in 1,5 Sekunden kommt. Ohne Verbindung fehlt der Rest', () => {
  const d = diktat();
  d.spricht(A);
  d.spricht(B, false);
  d.stopp();
  d.e.abschliessen();   // 1,5 Sekunden sind um.
  d.erkennt();
  d.e.hubai(0, null);
  assert.equal(d.c.eingabe, A);
});
