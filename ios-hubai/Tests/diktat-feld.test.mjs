// Diktat direkt im Eingabefeld: ein Tipp aufs Mikrofon, das Gesprochene läuft ins Feld, Stopp lässt es zum Bearbeiten stehen.
// Zwischenstände, Korrekturen und Tippen rechnet ein Modell (diktat-modell.mjs). Dass die App dasselbe rechnet, prüft der erste Test
// am echten Swift-Code, wenn ein Übersetzer da ist, und sonst der Quelltext. Kein Mikrofon, kein Versand, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { Chat, Feld, amSchluss, block, hintenSchreiben, lies, schreiben, zeichen } from './diktat-modell.mjs';
import { swiftLauf } from './uebersetzen.mjs';

const swift = lies('Hubai/Nativ.swift');
const teil = (von, bis) => { const a = swift.indexOf(von), b = swift.indexOf(bis, a); assert.ok(a >= 0 && b > a, von); return swift.slice(a, b); };
const bereich = teil('private var eingabeBereich:', '/// Eine Zeile: nichts geschrieben');
const knopf = teil('private var micKnopf:', 'private func diktatStarten()');
const feldQuelle = block(swift, 'private struct DiktatFeld:');

// [Entwurf, Diktat, Ort, das tippt er ins Feld, nur davor oder dahinter?, Entwurf danach, Ort danach]
const faelle = [
  ['', '', amSchluss, 'x', true, 'x', amSchluss],
  ['Satz', '', { hinten: 2, buendig: true }, 'Satzx', true, 'Satzx', amSchluss],
  ['', 'Hallo', amSchluss, 'Hallo du', true, ' du', { hinten: 3, buendig: false }],
  ['Satz', 'weiter', amSchluss, 'Satz weiter!', true, 'Satz!', { hinten: 1, buendig: false }],
  ['Satz!', 'weiter', { hinten: 1, buendig: false }, 'Satz weiter', true, 'Satz', amSchluss],
  ['Satz', 'weiter', amSchluss, 'Ein Satz weiter', true, 'Ein Satz', amSchluss],
  ['Satz ', 'weiter', amSchluss, 'Ein Satz weiter', true, 'Ein Satz ', { hinten: 0, buendig: true }],
  ['Satz', 'weiter', amSchluss, 'Satz  weiter', true, 'Satz ', { hinten: 0, buendig: true, anzeigeAbstand: true }],
  ['Satz', 'weiter', amSchluss, 'Satz xweiter', true, 'Satz x', { hinten: 0, buendig: true, anzeigeAbstand: false }],
  ['', 'weiter', amSchluss, 'Hweiter', true, 'H', { hinten: 0, buendig: true }],
  ['Satz', 'weiter', amSchluss, 'Satzweiter', true, 'Satz', { hinten: 0, buendig: true }],
  ['Satz!', 'weiter', { hinten: 1, buendig: false }, 'Satz mit weiter!', true, 'Satz mit!', { hinten: 1, buendig: false }],
  ['Zeile\n', 'zwei', amSchluss, 'Zeile\nzwei\ndrei', true, 'Zeile\n\ndrei', { hinten: 5, buendig: false }],
  ['👋🏽', 'Grüß dich', amSchluss, '👋🏽 Grüß dich 👨‍👩‍👧', true, '👋🏽 👨‍👩‍👧', { hinten: 2, buendig: false }],
  // Ohne Cursorangabe sind Einfügen vorne und hinten ununterscheidbar. Nicht raten.
  ['', 'Nein', amSchluss, 'Nein, Nein', false, '', amSchluss],
  ['Vor!', 'Nein', { hinten: 1, buendig: false }, 'Vor Nein, Nein!', false, 'Vor!', { hinten: 1, buendig: false }],
  // Alte und neue Diktatposition können dieselben Zeichen enthalten.
  ['Nein', 'Nein', amSchluss, 'Nein', false, 'Nein', amSchluss],
  [' Nein', 'Nein', { hinten: 5, buendig: false }, 'Nein', false, ' Nein', { hinten: 5, buendig: false }],
  ['A', 'Aha', { hinten: 0, buendig: true }, 'Aha', false, 'A', { hinten: 0, buendig: true }],
  ['X', 'AAX', { hinten: 1, buendig: false }, 'AAX', false, 'X', { hinten: 1, buendig: false }],
  ['👋🏽', '👋🏽', amSchluss, '👋🏽', false, '👋🏽', amSchluss],
  ['Start Nein Ende', 'Nein', { hinten: 5, buendig: false }, 'Start Nein Ende', false, 'Start Nein Ende', { hinten: 5, buendig: false }],
  // In die erkannten Wörter hinein: Alles bleibt, wie es war.
  ['Satz', 'weiter', amSchluss, 'Satz wieder', false, 'Satz', amSchluss],
  ['Satz', 'weiter', amSchluss, 'Satz weite', false, 'Satz', amSchluss],
  ['', 'Cafe', amSchluss, 'Cafe\u0301', false, '', amSchluss],
  ['Satz', 'weiter', amSchluss, '', false, 'Satz', amSchluss],
  ['Satz!', 'weiter', { hinten: 1, buendig: false }, 'Satz wetter!', false, 'Satz!', { hinten: 1, buendig: false }],
];
// Eingriffe an beliebiger Stelle, zufällig, aber bei jedem Lauf dieselben
const gewuerfelt = (() => {
  let z = 1;
  const wurf = n => (z = z * 48271 % 2147483647) % n;
  const stuecke = ['Hallo', 'du', 'weiter', '\u00e9', '👋🏽', ' ', ' ', '\n', ',', '.'];
  const satz = n => Array.from({ length: wurf(n + 1) }, () => stuecke[wurf(stuecke.length)]).join('');
  return Array.from({ length: 1500 }, () => {
    const entwurf = satz(6), diktat = satz(6);
    const feld = new Feld(entwurf, diktat, { hinten: wurf(zeichen(entwurf).length + 1), buendig: wurf(2) === 1 });
    const da = zeichen(feld.text), ab = wurf(da.length + 1), bis = Math.min(da.length, ab + wurf(4));
    return { feld, ab, bis, neu: [...da.slice(0, ab), satz(2), ...da.slice(bis)].join('') };
  });
})();

test('DiktatFeld im echten Swift-Code rechnet wie das Modell hier', { timeout: 300_000 }, t => {
  const alle = [...faelle.map(([entwurf, diktat, ort, neu]) => ({ feld: new Feld(entwurf, diktat, ort), neu })), ...gewuerfelt].map(({ feld, neu }) => {
    const [bleibt, stand] = feld.tippen(neu);
    return { entwurf: feld.entwurf, diktat: feld.diktat, ...feld.ort, text: feld.text, neu, bleibt, danach: stand.entwurf, danachHinten: stand.ort.hinten, danachBuendig: stand.ort.buendig, danachTrennung: stand.ort.anzeigeAbstand };
  });
  const r = swiftLauf({
    'Feld.swift': 'import Foundation\n' + feldQuelle.replace('private struct', 'struct'),
    'faelle.json': JSON.stringify(alle),
    'Lauf.swift': String.raw`import Foundation
struct Fall: Decodable {
    let entwurf, diktat, text, neu, danach: String
    let hinten, danachHinten: Int
    let danachTrennung: Bool?
    let buendig, danachBuendig, bleibt: Bool
}
@main struct Lauf {
    static func main() throws {
        let faelle = try JSONDecoder().decode([Fall].self, from: Data(contentsOf: URL(fileURLWithPath: "faelle.json")))
        for f in faelle {
            var feld = DiktatFeld(entwurf: f.entwurf, ort: DiktatFeld.Ort(hinten: f.hinten, buendig: f.buendig), diktat: f.diktat)
            precondition(feld.text == f.text, "Anzeige \(feld) statt \(f)")
            let bleibt = feld.tippen(f.neu)
            precondition(bleibt == f.bleibt, "Diktat bleibt: \(bleibt) bei \(f)")
            precondition(feld.text == (f.bleibt ? f.neu : f.text), "Im Feld steht weder das Getippte noch der Stand davor: \(feld) bei \(f)")
            precondition(feld.entwurf == f.danach && feld.ort == DiktatFeld.Ort(hinten: f.danachHinten, buendig: f.danachBuendig, anzeigeAbstand: f.danachTrennung), "Entwurf \(feld) bei \(f)")
        }
        // Jede Aufteilung derselben Eingabe muss denselben Entwurf ergeben.
        for (eingabe, erwartet) in [("sehr ", "Heute sehr"), ("viel zu ", "Heute viel zu"),
                                     ("sehr", "Heute sehr"), ("sehr  ", "Heute sehr "),
                                     ("👋🏽 ", "Heute 👋🏽"), ("sehr\n", "Heute sehr\n")] {
            for schnitt in 0...eingabe.count {
                var feld = DiktatFeld(entwurf: "Heute!", ort: .init(hinten: 1), diktat: "gut")
                var vorn = "Heute "
                for teil in [eingabe.prefix(schnitt), eingabe.dropFirst(schnitt)] where !teil.isEmpty {
                    vorn += teil
                    precondition(feld.tippen(vorn + "gut!"))
                }
                precondition(feld.text == vorn + "gut!")
                precondition(feld.entwurf == erwartet + "!", "Abbruch: \(feld.entwurf) bei \(schnitt)")
            }
        }
        print("DiktatFeld ok, \(faelle.count) Fälle")
    }
}
`,
  });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-3000)); assert.match(r.aus, /DiktatFeld ok/);
});

test('Davor und dahinter steht genau das Getippte im Feld, in den erkannten Wörtern ändert Tippen nichts', () => {
  for (const [entwurf, diktat, ort, neu, bleibt, danach, ortDanach] of faelle) {
    const feld = new Feld(entwurf, diktat, ort), [gilt, stand] = feld.tippen(neu);
    assert.deepEqual([gilt, stand.entwurf, stand.ort, stand.text], [bleibt, danach, ortDanach, bleibt ? neu : feld.text], JSON.stringify(neu));
  }
  for (const { feld, ab, bis, neu } of gewuerfelt) {
    const [gilt, stand] = feld.tippen(neu), fall = JSON.stringify({ ...feld, ab, bis, neu });
    assert.equal(stand.text, gilt ? neu : feld.text, fall);
    assert.equal(stand.diktat, feld.diktat, fall);
    const ende = zeichen(feld.bisDiktat).length, anfang = ende - zeichen(feld.diktat).length;
    if (!feld.diktat || neu === feld.text) { assert.ok(gilt, fall); continue; }
    // Unabhängige Referenz: Grenzen aller kürzesten zusammenhängenden Ersetzungen.
    const alt = zeichen(feld.text), ziel = zeichen(neu);
    let links = 0, rechts = 0;
    while (links < Math.min(alt.length, ziel.length) && alt[links] === ziel[links]) links++;
    while (rechts < Math.min(alt.length, ziel.length) && alt.at(-1 - rechts) === ziel.at(-1 - rechts)) rechts++;
    const gemeinsam = Math.min(alt.length, ziel.length, links + rechts);
    const fruehestens = gemeinsam - rechts, spaetestens = links + alt.length - gemeinsam;
    const doppelt = neu.startsWith(feld.bisDiktat) && neu.endsWith(feld.diktat + feld.danach) && ziel.length !== alt.length;
    if (doppelt || (ziel.length < alt.length && fruehestens < ende && spaetestens > anfang)) assert.equal(gilt, false, fall);
    else if (bis <= anfang || ab >= ende) assert.ok(gilt, fall);
  }
});

test('Bei mehrdeutiger Löschung bleiben Entwurf und Anhänge vor und nach dem Diktat erhalten', () => {
  for (const vorne of [true, false]) {
    const c = new Chat(vorne ? 'Nein' : '', ['Foto.jpg']);
    c.starten();
    c.meldung('Nein');
    if (!vorne) { c.meldung('Ja'); c.tippen('Ja Nein'); c.meldung('Nein'); }
    const original = vorne ? 'Nein' : ' Nein';
    assert.equal(c.feld, 'Nein Nein');
    c.tippen('Nein');
    assert.equal(c.hinweise.at(-1), 'Stopp zum Bearbeiten');
    c.meldung('Nein!');
    assert.equal(c.eingabe, original);
    c.abbrechen();
    assert.deepEqual([c.feld, c.bilder, c.gesendet], [original, ['Foto.jpg'], []]);
  }
});

test('Eine verspätete Bearbeitung entfernt keinen zurückgeholten Entwurf', () => {
  const c = new Chat('Zuerst');
  c.starten(); c.meldung('mitten');
  const gezeigt = c.diktatFeld;
  c.tippen(gezeigt.text + ' Ende');
  c.eingabe = 'Zurück · ' + c.eingabe;
  c.tippen(gezeigt.text + '!', gezeigt);
  c.abbrechen();
  assert.equal(c.feld, 'Zurück · Zuerst Ende');
  assert.equal(c.hinweise.at(-1), 'Stopp zum Bearbeiten');
});

test('Zwischenstände laufen ins Feld, im Entwurf steht bis zum Abschluss nur sein eigener Text', () => {
  const c = new Chat('Für morgen:', ['Foto.jpg']);
  c.starten();
  assert.equal(c.feld, 'Für morgen:', 'der Tipp allein ändert am Text nichts');
  for (const text of ['ich', 'ich komme', 'Ich komme um', 'Ich komme um acht']) {
    c.meldung(text);
    assert.equal(c.feld, 'Für morgen: ' + text);
    assert.equal(c.eingabe, 'Für morgen:');
  }
  c.stopp();
  c.fertig('Ich komme um acht.');
  assert.equal(c.feld, 'Für morgen: Ich komme um acht.');
  assert.equal(c.eingabe, c.feld);
  assert.deepEqual([c.bilder, c.gesendet], [['Foto.jpg'], []]);
});

test('Eine Korrektur ersetzt denselben Abschnitt, auch wenn sie kürzer ist oder weit vorn ansetzt', () => {
  for (const entwurf of ['', 'Frage:']) {
    const c = new Chat(entwurf);
    c.starten();
    for (const text of ['treffen wir uns am dritten', 'Treffen wir uns am 3. Mai', 'Treffen wir uns am 3. Mai, oder doch', 'Treffen wir uns am 3. Mai?', 'Treffen wir uns?']) {
      c.meldung(text);
      assert.equal(c.feld, entwurf ? entwurf + ' ' + text : text);
    }
    c.fertig('Treffen wir uns?');
    assert.equal(c.eingabe.match(/Treffen/g).length, 1);
  }
});

test('Ein langes Diktat steht bei jedem Zwischenstand vollständig da, nichts fehlt und nichts ist doppelt', () => {
  const woerter = Array.from({ length: 900 }, (_, i) => 'wort' + i), c = new Chat('Notiz');
  let gesagt = '';
  c.starten();
  for (let n = 3; n <= woerter.length; n += 3) {
    // Nach einer Sprechpause schickt hubai den genauen Text und ändert damit auch, was weit vorn steht.
    if (n % 30 === 0) woerter[n - 30] = 'Wort' + (n - 30) + ',';
    gesagt = woerter.slice(0, n).join(' ');
    c.meldung(gesagt);
    assert.equal(c.feld, 'Notiz ' + gesagt);
  }
  hintenSchreiben(c, ' Ende');
  c.stopp();
  c.fertig(gesagt + '.');
  assert.equal(c.eingabe, 'Notiz ' + gesagt + '. Ende');
  assert.equal(c.eingabe.split(' ').length, 902);
});

test('Stopp sendet nie: Beim Prüfen bleibt der Text lesbar, danach steht alles bearbeitbar im Feld', () => {
  const c = new Chat('Hallo Max,', ['Foto.jpg']);
  c.starten();
  c.meldung('wir treffen uns um 8');
  c.stopp();
  c.stopp();   // ungeduldig noch einmal
  assert.equal(c.feld, 'Hallo Max, wir treffen uns um 8');
  c.fertig('wir treffen uns um acht.');
  c.tippen('Hallo Max, wir treffen uns um neun.');
  assert.deepEqual([c.eingabe, c.feld], Array(2).fill('Hallo Max, wir treffen uns um neun.'));
  assert.deepEqual([c.bilder, c.gesendet], [['Foto.jpg'], []]);
  // In der Quelle merkt nur der Pfeil einen Versand vor, in der alten Ansicht dazu das Loslassen nach dem Halten.
  assert.equal(swift.match(/sendenNachStopp = true/g).length, 2);
  assert.match(block(swift, 'private func aufnahmeSenden()'), /mic\.sendenNachStopp = true/);
  assert.match(knopf, /if !umgebung\.neu && mic\.hoert && [^\n]+\{\s+mic\.sendenNachStopp = true/);
});

test('Tippen vor, hinter und direkt an den gesprochenen Wörtern, während sie sich noch ändern', () => {
  const c = new Chat();
  c.starten();
  c.meldung('kommst du');
  schreiben(c, 0, 'Max, ');
  assert.equal(c.feld, 'Max, kommst du');
  c.meldung('Kommst du morgen?');
  hintenSchreiben(c, ' Gruß');
  assert.equal(c.feld, 'Max, Kommst du morgen? Gruß');
  c.meldung('Kommst du morgen Abend?');
  assert.ok(c.hoert, 'das Mikrofon hört weiter zu');
  assert.equal(c.feld, 'Max, Kommst du morgen Abend? Gruß');
  // Eine zurückgenommene Nachricht kommt vorn dazu und verschiebt nichts.
  c.eingabe = 'Zurück\n' + c.eingabe;
  c.fertig('Kommst du morgen Abend mit?');
  assert.equal(c.eingabe, 'Zurück\nMax, Kommst du morgen Abend mit? Gruß');
});

test('Trifft beim Tippen schon die nächste Meldung ein, bleiben Buchstabe und Meldung erhalten', () => {
  const c = new Chat('Betreff:');
  c.starten();
  c.meldung('wir kommen');
  const gezeigt = c.diktatFeld;            // das sieht er
  c.meldung('Wir kommen um acht.');        // das zeigt das Feld erst gleich
  c.tippen(gezeigt.text + ' Danke', gezeigt);
  assert.equal(c.feld, 'Betreff: Wir kommen um acht. Danke');
  c.tippen(gezeigt.text, gezeigt);         // meldet sich das Feld ohne Änderung, zählt das nicht
  assert.equal(c.feld, 'Betreff: Wir kommen um acht. Danke');
  assert.ok(c.hoert);
});

test('Tippt er in die erkannten Wörter, beendet und verwirft das nichts: Er liest, wie es geht, und ändert sie nach dem Abschluss', () => {
  for (const geprueft of [false, true]) {
    for (const neu of ['Treffen: um neun am Bahnhof', 'Treffen: ', '']) {
      const c = new Chat('Treffen:', ['Foto.jpg']);
      c.starten();
      c.meldung('um acht am Bahnhof');
      if (geprueft) c.stopp();
      c.tastatur = true;
      c.tippen(neu);
      assert.deepEqual([c.feld, c.eingabe, c.hoert, c.prueft], ['Treffen: um acht am Bahnhof', 'Treffen:', true, geprueft]);
      assert.deepEqual([c.hinweise, c.tastatur], [[geprueft ? 'Diktat wird geprüft' : 'Stopp zum Bearbeiten'], false]);
      c.meldung('um acht am Bahnhof bitte');
      c.fertig('um acht am Bahnhof bitte.');
      assert.deepEqual([c.eingabe, c.bilder, c.gesendet], ['Treffen: um acht am Bahnhof bitte.', ['Foto.jpg'], []]);
      c.tippen('Treffen: um neun am Bahnhof bitte.');
      assert.equal(c.eingabe, 'Treffen: um neun am Bahnhof bitte.');
    }
  }
});

test('Ein Buchstabe aus dem Stand vor dem Abschluss überschreibt den fertigen Text nicht', () => {
  const alt = 'Betreff: wir kommen', danach = (getippt, ende) => {
    const c = new Chat('Betreff:');
    c.starten();
    c.meldung('wir kommen');
    const gezeigt = c.diktatFeld;   // Das Feld zeigt noch das hier, wenn der Abschluss schon da ist.
    ende(c);
    c.tippen(getippt, gezeigt);
    return c.eingabe;
  };
  const besser = c => c.fertig('Wir kommen um acht.');
  assert.equal(danach(alt + ' Danke', besser), 'Betreff: Wir kommen um acht. Danke');
  assert.equal(danach('Hallo, ' + alt, besser), 'Hallo, Betreff: Wir kommen um acht.');
  assert.equal(danach('Betreff: wir komen', besser), 'Betreff: Wir kommen um acht.', 'passt der Buchstabe nicht mehr, gilt der fertige Text');
  assert.equal(danach('Betreff: wir komen', c => c.fertig('wir kommen')), 'Betreff: wir komen', 'hat sich nichts geändert, gilt sein Tippen');
  assert.equal(danach(alt + '!', c => c.fertig('')), 'Betreff:!', 'nichts verstanden: Der Entwurf bleibt samt Buchstabe');
  // Verworfen oder schon abgeschickt: Das Diktat kommt mit dem Buchstaben nicht zurück.
  assert.equal(danach(alt + '!', c => c.abbrechen()), 'Betreff:');
  assert.equal(danach(alt + '!', c => c.pfeil()), '');
});

test('Abbruch erhält Wortgrenzen unabhängig von Einfügen, Tippen, Tastaturblöcken und Korrekturen', () => {
  for (const [eingabe, erwartet] of [['sehr ', 'Heute sehr'], ['sehr', 'Heute sehr'], ['nicht so ', 'Heute nicht so'],
    ['sehr  ', 'Heute sehr '], ['sehr\n', 'Heute sehr\n'], ['👋🏽 ', 'Heute 👋🏽']]) {
    const z = zeichen(eingabe);
    const teile = [z, [eingabe], ...z.map((_, i) => [z.slice(0, i).join(''), z.slice(i).join('')])];
    for (const aufteilung of teile) {
      const c = new Chat('Heute', ['Foto.jpg']);
      c.starten(); c.meldung('gut');
      let vorn = 'Heute ';
      for (const stueck of aufteilung) {
        vorn += stueck;
        c.tippen(vorn + 'gut');
        assert.equal(c.feld, vorn + 'gut');
      }
      hintenSchreiben(c, '!');
      c.meldung('gut gelaufen');
      assert.equal(c.feld, vorn + 'gut gelaufen!');
      c.abbrechen();
      assert.deepEqual([c.feld, c.bilder, c.gesendet], [erwartet + '!', ['Foto.jpg'], []]);
    }
  }
});

test('Beim Verwerfen verschwindet nur der automatisch ergänzte Abstand', () => {
  for (const ende of ['', ' ', '  ', '\t', '\n', '\u00a0']) {
    const c = new Chat('Satz' + ende, ['Foto.jpg']);
    c.starten(); c.meldung('weiter');
    c.tippen('Ein ' + c.feld);
    hintenSchreiben(c, '!');
    c.meldung('weiter geht es');
    c.abbrechen();
    assert.deepEqual([c.feld, c.bilder, c.gesendet], ['Ein Satz' + ende + '!', ['Foto.jpg'], []]);
  }
  const c = new Chat('Satz');
  c.starten(); c.meldung('weiter');
  c.tippen('Satz  weiter');
  c.tippen('Ein Satz  weiter');
  assert.equal(c.feld, 'Ein Satz  weiter');
  c.abbrechen();
  assert.equal(c.feld, 'Ein Satz ');
});

test('Verwerfen lässt genau den Entwurf von vorher stehen, samt Leerraum und Foto', () => {
  for (const entwurf of ['', 'Einkauf:', '  Zeile\n\t', 'Satz ']) {
    for (const geprueft of [false, true]) {
      const c = new Chat(entwurf, ['Foto.jpg']);
      c.starten();
      c.meldung('Milch und');
      if (geprueft) c.stopp();
      c.abbrechen();
      c.fertig('Milch und Brot');
      assert.deepEqual([c.feld, c.eingabe, c.bilder, c.ausSprache], [entwurf, entwurf, ['Foto.jpg'], false]);
    }
  }
});

test('Fehler und leeres Ergebnis: Entwurf und schon Gesprochenes bleiben, der Hinweis steht darüber', () => {
  const c = new Chat('Entwurf', ['Foto.jpg']);
  c.starten();
  c.meldung('halber Satz');
  c.fertig('', 'Das Mikrofon wurde gewechselt.');
  assert.deepEqual([c.eingabe, c.fehler, c.bilder], ['Entwurf halber Satz', 'Das Mikrofon wurde gewechselt.', ['Foto.jpg']]);
  c.starten();
  assert.equal(c.feld, 'Entwurf halber Satz', 'der alte Zwischenstand erscheint nicht noch einmal');
  c.stopp();
  c.fertig('');
  assert.deepEqual([c.eingabe, c.fehler, c.bilder], ['Entwurf halber Satz', 'nichts verstanden', ['Foto.jpg']]);
});

test('Der Pfeil während der Aufnahme sendet, was im Feld steht, und hält die Reihenfolge bis zum letzten Wort', () => {
  const c = new Chat('Einkauf:', ['Liste.jpg']);
  c.starten();
  c.meldung('Milch');
  hintenSchreiben(c, ' und Brot');
  c.pfeil();
  assert.deepEqual([c.blase.text, c.gesendet], ['Einkauf: Milch und Brot', []], 'die Blase steht da, hinaus geht erst der fertige Text');
  assert.deepEqual([c.feld, c.bilder], ['', []]);
  c.tippen('Nächste Nachricht');
  c.meldung('Milch, Butter');
  assert.equal(c.blase.text, 'Einkauf: Milch, Butter und Brot');
  c.fertig('Milch, Butter');
  assert.deepEqual(c.gesendet, [{ text: 'Einkauf: Milch, Butter und Brot', bilder: ['Liste.jpg'] }]);
  assert.equal(c.feld, 'Nächste Nachricht');
});

test('Die App rechnet so: Die Anzeige ist abgeleitet, geschrieben wird nur beim Tippen und beim Abschluss', () => {
  assert.match(feldQuelle, /entwurf\.dropLast\(ort\.hinten\)[\s\S]*entwurf\.suffix\(ort\.hinten\)[\s\S]*ort\.buendig \? davor \+ diktat : Self\.verbinden\(davor, diktat\)[\s\S]*var text: String \{ bisDiktat \+ danach \}/);
  assert.match(feldQuelle, /guard !diktat\.isEmpty else \{ self = DiktatFeld\(entwurf: neu\); return true \}[\s\S]+let dahinter = String\(neu\.dropFirst\(bisDiktat\.count\)\), vorn = String\(neu\.dropLast\(\(diktat \+ danach\)\.count\)\)/);
  assert.match(feldQuelle, /if hinten\.text == neu \{\s+guard vorne\.text != neu \|\| hinten\.ort\.hinten == vorne\.ort\.hinten else \{ return false \}[\s\S]*alt\.suffix\(schluss\) == neu\.suffix\(schluss\) \{ return false \}\s+self = hinten\s+\} else if vorne\.text == neu \{[\s\S]*alt\.prefix\(anfang\) == neu\.prefix\(anfang\) \{ return false \}\s+self = vorne/);
  assert.match(swift, /private var diktatFeld: DiktatFeld \{ DiktatFeld\(entwurf: eingabe, ort: diktatOrt, diktat: mic\.hoert \? mic\.text : ""\) \}/);
  assert.match(block(swift, 'private var feldText:'), /guard mic\.hoert else \{ return \$eingabe \}[\s\S]*let gezeigt = diktatFeld\s[\s\S]*let versuch = abgewiesen\s+return Binding\(get: \{ versuch \?\? diktatFeld\.text \}, set: \{ feldAendern\(\$0, gezeigt: gezeigt\) \}\)/);
  const aendern = block(swift, 'private func feldAendern('), fertig = block(swift, 'private func micFertig(');
  assert.match(aendern, /guard neu != gezeigt\.text else \{ return \}\s+var stand = gezeigt\s+let daneben = stand\.tippen\(neu\)\s+guard mic\.hoert else \{/);
  assert.match(aendern, /var fertig = gezeigt\s+fertig\.diktat = mic\.text\s+if eingabe == gezeigt\.text \{ eingabe = neu \}\s+else if daneben, eingabe == fertig\.text \{ stand\.diktat = mic\.text; eingabe = stand\.text \}\s+return\s+\}/);
  assert.match(aendern, /guard daneben, eingabe == gezeigt\.entwurf, diktatOrt == gezeigt\.ort else \{\s+abgewiesen = neu\s+abweisungen \+= 1\s+fokus = false[^\n]*\s+m\.melden\(aufnahmeHinweis, stumm: !mic\.prueft\)\s+return\s+\}\s+eingabe = stand\.entwurf\s+diktatOrt = stand\.ort\s+\}$/);
  assert.doesNotMatch(aendern, /mic\.(?:abbrechen|stop)\(|entwurfFehler|ausSprache/, 'Tippen beendet kein Diktat');
  // Abgewiesenes muss einmal im Wert gestanden haben und jedes Mal wieder gehen, sonst zeigt das Feld weiter, was nirgends gilt.
  assert.match(bereich, /text: feldText, axis: \.vertical\)[\s\S]*?\.onChange\(of: abweisungen\) \{ _ in abgewiesen = nil \}/);
  assert.equal(swift.match(/\babgewiesen = /g).length, 2);
  assert.match(fertig, /if hatText \{\s+eingabe = mitDiktat\(text, nach: eingabe\)/);
  assert.doesNotMatch(aendern + fertig, /anhangEntwuerfe|links = /, 'Fotos und Links bleiben, wo sie sind');
  assert.match(block(swift, 'private func mitDiktat('), /DiktatFeld\(entwurf: entwurf, ort: diktatOrt, diktat: text\)\.text/);
  // Der Ort gilt bis zum nächsten Start. Den gibt es erst, wenn eine abgeschickte Sprachnachricht fertig mitgeschrieben ist.
  assert.equal(swift.match(/\bdiktatOrt = /g).length, 3);
  assert.match(block(swift, 'private func diktatStarten()'), /^[^\n]+\n\s+guard !mic\.abgegeben else \{[^\n]+return \}[\s\S]*diktatOrt = DiktatFeld\.Ort\(\)[\s\S]*mic\.start/);
});

test('Ein Tipp: Nur das Symbol wechselt, am selben Platz. Keine Aufnahmeleiste, keine Vorschau neben dem Feld', () => {
  // Projektchat, Threads und neuer Chat sind dieselbe Ansicht, also gilt alles hier für sie gemeinsam.
  assert.equal(swift.match(/\bChatAnsicht\(m: /g).length, 1);
  assert.equal(swift.match(/\beingabeBereich\b/g).length, 2, 'einmal beschrieben, einmal eingesetzt');
  const alteZeile = block(bereich, 'if mic.hoert && !umgebung.neu');
  assert.match(alteZeile, /"waveform"[\s\S]*Text\(aufnahmeHinweis\)[\s\S]*Text\(mic\.text\)/, 'die alte Ansicht behält Zeile und Vorschau');
  assert.doesNotMatch(bereich.replace(alteZeile, ''), /waveform|Text\((?:verbatim: )?mic\.text\)|verwerfenKnopf|mic\.pegel/);
  assert.match(bereich, /TextField\(mic\.hoert \? hoerHinweis : "Nachricht an Hubai", text: \$eingabe, axis: \.vertical\)\s+\.lineLimit\(1\.\.\.8\)[\s\S]*\.onChange\(of: fokus\) \{ an in if an && mic\.hoert \{ mic\.stop\(\) \} \}/, 'und ihr Feld');
  assert.match(block(swift, 'private var aktionsTasten:'), /if mic\.hoert \|\| \(leer \? !m\.belegt : umgebung\.neu\) \{\s*micKnopf\s*\}/);
  assert.match(knopf, /Circle\(\)\.fill\(mic\.hoert \? \(mic\.prueft \? Color\.gray : Color\.red\) : stil\.fl2\)\s+if mic\.hoert \{\s+RoundedRectangle\(cornerRadius: 3\)[^\n]+\s+\} else \{\s+Image\(systemName: "mic"\)[^\n]+\s+\}\s+\}\s+\.frame\(width: tastenMass, height: tastenMass\)/);
  // Das Feld klappt beim Start auf wie beim Schreiben. Die Tasten bleiben auf ihrer Höhe und rücken nur so wenig nach außen,
  // dass ein zweiter Tipp auf dieselbe Stelle den Stoppknopf trifft.
  assert.match(lies('Hubai/Bausteine.swift'), /let mitte = eng \? rahmen\.midY : rahmen\.maxY - max\(m\.plus\.height, m\.ki\.height, m\.tasten\.height\) \/ 2/);
  const [, ruhe, offen] = bereich.match(/umgebung\.neu \? eingabeEng \? (\d+) : (\d+) : 10/).map(Number);
  assert.ok(Math.abs(ruhe - offen) < 44 / 2);
});

test('Das Ende langer Diktate bleibt sichtbar, außer sein Finger liegt auf dem Feld oder er schreibt gerade', () => {
  assert.match(bereich, /text: feldText, axis: \.vertical\)[\s\S]*?\.background \{ FeldEnde\(diktat: mic\.hoert \? mic\.text : nil\) \}/);
  const ende = block(swift, 'private struct FeldEnde:');
  assert.match(ende, /guard marke\.diktat != diktat else \{ return \}/, 'nur bei neuem Text, nicht bei jedem Pegel');
  assert.match(ende, /marke\.setNeedsLayout\(\)\s+DispatchQueue\.main\.async \{ marke\.blaettern\(\); marke\.faellig = false \}/);
  assert.match(ende, /if faellig \|\| diktat != nil \{ blaettern\(\) \}/, 'ohne Diktat blättert es nie von selbst');
  assert.match(ende, /guard let feld = textfeld, !feld\.isTracking, !feld\.isDecelerating else \{ return \}/);
  assert.match(ende, /let stelle = feld\.isFirstResponder \? feld\.selectedRange : NSRange\(location: max\(0, laenge - 1\), length: min\(1, laenge\)\)\s+UIView\.performWithoutAnimation \{ feld\.scrollRangeToVisible\(stelle\) \}/);
  assert.match(ende, /t\.isEditable, t\.convert\(t\.bounds, to: self\)\.intersects\(bounds\)/, 'nur das Feld, hinter dem es liegt');
  // Gesucht wird einmal, nur im eigenen Bildschirm und nicht im Verlauf: keine fremden Felder, kein Gang durch lange Chats.
  assert.match(ende, /if let gefunden, gefunden\.window != nil \{ return gefunden \}[\s\S]*while let h = halter, !\(h is UIViewController\) \{ halter = h\.next \}\s+guard let bildschirm = \(halter as\? UIViewController\)\?\.viewIfLoaded else \{ return nil \}\s+var offen: \[UIView\] = \[bildschirm\]/);
  assert.match(ende, /gefunden = t\s+return t\s+\}\s+(?:\/\/[^\n]+\s+)?if !\(v is UIScrollView\) \{ offen \+= v\.subviews \}/);
  assert.doesNotMatch(ende, /\[window\]|let window|rootViewController|UIApplication/);
  assert.match(ende, /isUserInteractionEnabled = false/);
  assert.doesNotMatch(ende, /\.text = |insertText|becomeFirstResponder|selectedRange = |delegate/, 'es liest das Feld nur');
});

test('Verwerfen geht ohne Leiste weiter: im Plus-Menü, per Wischen, mit VoiceOver und über einem offenen Bild', () => {
  assert.match(block(swift, 'private var anhangMenue:'), /if umgebung\.neu && mic\.hoert \{\s+Section \{ Button\(role: \.destructive\) \{ diktatVerwerfen\(\) \} label: \{ Label\("Diktat verwerfen"/);
  assert.match(knopf, /if umgebung\.neu && wert\.translation\.width <= -64 \{\s+druck\.verwerfen\(\)\s+mic\.abbrechen\(\)/);
  assert.match(knopf, /\.accessibilityActions \{\s+if umgebung\.neu && mic\.hoert \{ Button\("Diktat verwerfen"\) \{ diktatVerwerfen\(\) \} \}/);
  const weg = block(swift, 'private func diktatVerwerfen()');
  // Kam der Abschluss, während das Menü offen stand, steht der Text schon im Feld: nichts verwerfen und nichts ansagen.
  assert.match(weg, /\{\s+guard mic\.hoert else \{ return \}[^\n]*\s+druck\.verwerfen\(\)\s+mic\.abbrechen\(\)\s+Ansage\.sagen\("Diktat verworfen"\)\s+\}$/);
  assert.doesNotMatch(weg, /eingabe|anhangEntwuerfe|links/);
  assert.match(block(swift, 'private var aufnahmeImBild:'), /if umgebung\.neu && mic\.hoert \{[\s\S]*verwerfenKnopf[\s\S]*"Aufnahme stoppen"/);
  assert.equal(swift.match(/\baufnahmeImBild\b/g).length, 3, 'über Bildern im Chat und über der Vorschau vor dem Senden');
});

test('VoiceOver: Stand und Text hängen am Feld, Ansagen kommen erst, wenn das Mikrofon aus ist', () => {
  assert.match(bereich, /text: feldText, axis: \.vertical\)[\s\S]*?\.accessibilityHint\(mic\.hoert \? aufnahmeHinweis : ""\)/);
  assert.match(swift, /private var hoerHinweis: String \{\s+mic\.bereit && !mic\.prueft \? "Ich höre zu …" : aufnahmeHinweis\s+\}/);
  assert.match(knopf, /\.accessibilityLabel\(mic\.hoert \? "Aufnahme stoppen" : "Diktieren"\)/);
  assert.match(knopf, /\.onChange\(of: mic\.prueft\) \{ an in if an && umgebung\.neu \{ Ansage\.sagen\("Diktat wird geprüft"\) \} \}/);
  assert.match(block(swift, 'private func micFertig('), /if fehler == nil, hatText, !direkt \{ Ansage\.sagen\("Diktat steht im Eingabefeld"\) \}/);
  assert.doesNotMatch(block(swift, 'private func diktatStarten()'), /Ansage/, 'sie käme mit in die Aufnahme');
  assert.match(block(swift, 'private func feldAendern('), /m\.melden\(aufnahmeHinweis, stumm: !mic\.prueft\)/, 'beim Zuhören nur sichtbar, beim Prüfen auch gesagt');
});

test('Rücknahme zwischen Erkennungsabschluss und Versand bleibt wirksam', { timeout: 180_000 }, t => {
  const fertig = block(swift, 'private func diktatFertig(').replace('private func', 'func');
  const r = swiftLauf({'Lauf.swift': `import Foundation
@MainActor final class Probe {
    var holtZurueck: String?
    var m: Probe { self }
    var ergebnis = [String]()
    func diktatZurueck(_ k: String, text: String, grund: String? = nil) { ergebnis.append("zurück " + text) }
    func diktatSenden(_ k: String, _ text: String) async { ergebnis.append("gesendet " + text) }
    ${fertig}
}
@main struct Lauf {
    @MainActor static func main() async {
        for zurueck in [true, false] {
            let probe = Probe()
            probe.diktatFertig("k", "vollständig", leer: false, fehler: nil)
            probe.holtZurueck = zurueck ? "k" : "andere"
            for _ in 0..<100 where probe.ergebnis.isEmpty { await Task.yield() }
            precondition(probe.ergebnis == [zurueck ? "zurück vollständig" : "gesendet vollständig"])
        }
        print("Rücknahme ok")
    }
}`});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-1500)); assert.match(r.aus, /Rücknahme ok/);
});
