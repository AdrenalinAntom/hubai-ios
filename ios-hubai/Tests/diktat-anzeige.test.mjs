import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { block, lies, Chat, hintenSchreiben } from './diktat-modell.mjs';

const swift = lies('Hubai/Nativ.swift');
const anzeige = block(swift, 'private struct DiktatAnzeige');
const mikro = block(swift, 'final class ChatMikro:');
const empfang = block(mikro, 'private func empfang(');
const lang = Array.from({length: 1800}, (_, i) => 'Wort' + i).join(' ');
const woerter = ['Nein', 'ich', 'komme', 'heute', 'nicht'];
const ausschnitte = woerter.flatMap((_,i) => woerter.slice(i).map((_,j) =>
  woerter.slice(i,i+j+1).join(' '))).filter(s => s !== woerter.join(' '));

// Gesamtstände aus Sprache.gesamt(), kein Audio. Erwartungswerte unabhängig
// von der Implementierung. Letzte Meldung immer fertig, auch beim Abbruch.
const faelle = [
  [['Ich', 'Wir kommen', 'Wir kommen nicht'], 'Wir kommen nicht'],
  [['Ich komme', 'Ich komme nicht'], 'Ich komme nicht', {unterbrochen:true}],
  [['Ich komme nicht', 'Ich komme'], 'Ich komme nicht', {unterbrochen:true}],
  [['Ich komme', 'Heute komme ich'], 'Ich komme', {unterbrochen:true}],
  [['Ich komme', 'Ich komme nicht'], 'Ich komme', {fehler:'Abbruch'}],
  [['Ich komme', 'Wir kommen'], 'Ich komme', {unterbrochen:true}],
  [['Ich komme.', 'Ich komme nicht'], 'Ich komme nicht', {unterbrochen:true}],
  [['Ich komme', 'Ich komme heute nicht'], 'Ich komme heute nicht', {unterbrochen:true, fehler:'Unterbrochen'}],
  [['Ich komme', 'Heute komme ich nicht'], 'Ich komme', {unterbrochen:true}],
  [['Ich komme', 'Nein ich komme'], 'Nein ich komme', {unterbrochen:true}],
  [['Ich komme', ''], 'Ich komme', {unterbrochen:true}],
  [['Ich komme', ''], 'Ich komme'],
  [['Ich komme', null], 'Ich komme'],
  [['Ich komme', 'Wir kommen'], 'Ich komme', {prueft:true}],
  [['Ich komme nicht', 'Ich komme', 'Ich komme nicht allein'], 'Ich komme nicht allein'],
  [['Nein ich komme', 'Ich komme'], 'Ich komme'],
  [['Ich komme', 'Wir kommen'], 'Wir kommen'],
  [['Ich komme nicht', 'Ich komme'], 'Ich komme'],
  [['Ich komme nicht', 'Ich komme.'], 'Ich komme.'],
  [['Ich komme nicht', 'Heute Abend'], 'Heute Abend'],
  [['Plan steht', 'Ich komme nicht', 'Wir kommen'], 'Wir kommen'],
  [['Plan steht', 'Plan steht Ich komme nicht', 'Plan steht Ich komme'], 'Plan steht Ich komme'],
  [['Morgen früh', 'früh zum Park', 'Morgen früh zum Park'], 'Morgen früh zum Park'],
  [['Ja ja', 'Ja ja'], 'Ja ja'],
  [['Ja ja', 'Ja ja ja'], 'Ja ja ja'],
  [['ja bitte ja bitte', 'ja bitte ja bitte'], 'ja bitte ja bitte'],
  [['Morgen früh', 'Morgen früh früh zum Park'], 'Morgen früh früh zum Park'],
  [['Sehr sehr gut', 'Sehr sehr'], 'Sehr sehr'],
  [[lang, 'Wort1798 Wort1799 Ende', lang + ' Ende'], lang + ' Ende'],
  [[lang + ' nicht', lang], lang],
  ...ausschnitte.flatMap(ende => [
    [[woerter.join(' '),ende], ende],
    [['Termin steht','Termin steht ' + woerter.join(' '),'Termin steht ' + ende], 'Termin steht ' + ende]
  ])
];

test('Empfang verarbeitet Gesamtstände vor Blase, Abschluss und Rückgabe', () => {
  const quelle = lies('Hubai/HubaiApp.swift');
  assert.match(block(quelle,'private func fertigMelden()'),/text = gesamt\(\)[\s\S]*"fertig": true[\s\S]*"unterbrochen"/);
  assert.match(quelle,/self\.text = self\.gesamt\(\)[\s\S]*self\.melden\(\["art": "mic", "text": self\.text/);
  assert.match(swift,/mic\.start\(eingabefeld: umgebung\.neu\)/);
  assert.match(mikro,/guard let self, self\.aufnahme == nummer else \{ return \}\s+self\.empfang\(d\)/);
  assert.match(empfang,/guard hoert \|\| abgegeben[\s\S]*if !hatMikro[\s\S]*if let stand = anzeige\?\.empfangen\(d\) \{\s+text = stand[\s\S]*zwischenstand\?\(text\)[\s\S]*f\?\(text, d\["fehler"\] as\? String \?\? ab \?\? hinweis\)/);
  const auswahl = block(anzeige,'mutating func empfangen(');
  assert.match(auswahl,/if ende && !unterbrochen && !wartet && d\["fehler"\] == nil \{\s+if sauberErgaenzt\(neu\) \{ fassungen = \[\] \}\s+else \{ vergleichen\(roh\) \}\s+stand = neu\s+return stand/);
  assert.match(auswahl,/if stand\.isEmpty \|\| \(\(unterbrochen [^\n]*ergaenzt\(neu\)\) \{\s+stand = neu/);
  assert.doesNotMatch(anzeige,/ueberlappung|abschnittBeenden|davor \+/);
});

// Lokale Gegenprobe für den Feldinhalt. Der Swift-Test unten ruft darüber
// hinaus den unveränderten Empfangscode mit denselben Ereignissen auf.
function modell(folge, flags = {}) {
  let stand = '';
  for (const text of folge.slice(0,-1)) {
    if (text?.trim()) stand = text.trim();
  }
  const neu = folge.at(-1);
  if (!neu) return stand;
  if (!flags.unterbrochen) return flags.fehler || flags.prueft ? stand : neu;
  return beiWechsel(stand,neu);
}

function beiWechsel(stand,roh) {
  const neu = roh.trim();
  if (!stand) return neu;
  const streng = /[\p{N}\p{S}]/u.test(stand+neu) || /\b(zehn|millionen|gramm|euro|prozent)\b/iu.test(stand+' '+neu);
  const teile = s => s.split(/\s+/u).filter(Boolean).map(w => {
    const kurz = w.replace(/^[.,!?…]+|[.,!?…]+$/gu,'');
    return !streng && /^\p{L}+$/u.test(kurz) ? kurz.toLowerCase() : w;
  });
  const a = teile(stand), b = teile(neu);
  if (b.length <= a.length) return stand;
  let i = 0;
  for (const w of b) {
    if (w === a[i]) i++;
    else if (streng ? !/^(nein|nicht)$/iu.test(w) : !/^\p{L}+$/u.test(w)) return stand;
  }
  return i === a.length ? neu : stand;
}

test('Modell – Endfassung und Unterbrechung lassen getippten Text und Bild im Entwurf', () => {
  for (const [folge,soll,flags] of faelle) {
    const c = new Chat('Plan',['foto']);
    c.starten(); c.meldung(folge[0]); hintenSchreiben(c,' bitte');
    for (const text of folge.slice(1,-1)) c.meldung(text);
    c.stopp();
    const text = modell(folge,flags);
    assert.equal(text,soll);
    c.meldung(text); c.fertig(text,'Prüfen'); c.meldung('zu spät');
    assert.equal(c.feld,'Plan ' + soll + ' bitte');
    assert.deepEqual(c.bilder,['foto']);
    assert.deepEqual(c.gesendet,[]);
  }
});

test('Modell – Rückgabe nach Pfeil bewahrt die neue Eingabe und bleibt editierbar', () => {
  for (const [folge,soll,flags] of faelle.slice(0,2)) {
    const c = new Chat('Plan',['foto']);
    c.starten();
    for (const text of folge.slice(0,-1)) c.meldung(text);
    c.pfeil(); c.tippen('Neu');
    const text = modell(folge,flags);
    c.meldung(text); c.fertig(text,'Prüfen'); c.meldung('zu spät');
    assert.equal(c.feld,'Plan ' + soll + '\nNeu');
    c.tippen('Bearbeitet\nNeu');
    assert.equal(c.feld,'Bearbeitet\nNeu');
    assert.deepEqual(c.bilder,['foto']);
    assert.deepEqual(c.gesendet,[]);
  }
});

const wechsel = [
  ['Ich komme','Ich komme nicht','Ich komme nicht'],
  ['Ich komme nicht','Ich komme','Ich komme nicht'],
  ['Ich komme','Nein ich komme','Nein ich komme'],
  ['Ich komme','Wir fahren später','Ich komme'],
  ['Ich komme','  ','Ich komme'],
  ['','Ich komme','Ich komme']
];
const wiederholungen = [
  ['Ich sage ich komme ich sage ich komme', true],
  ['Vorher Ich sage ich komme ich sage ich komme danach', true],
  ['Ich sage, ich komme. Ich sage, ich komme!', true],
  ['ja ja', true],
  ['Ich sage ich komme', false],
  ['Ich sage ich komme ich sage ich gehe', false],
  ['Ich sage ich komme und ich sage ich komme', false],
  ['', false],
  [lang, false]
];

test('R121 – nur die alte Aufnahme erhält die kompatible Ergänzung, auch nach dem Pfeil', () => {
  const altpfad = block(empfang, 'if !hatMikro');
  assert.match(altpfad,/guard d\["fertig"\] as\? Bool == true[\s\S]*mikroWechsel\(d\["text"\] as\? String \?\? ""\)/);
  assert.match(block(mikro,'private func mikroWechsel('),/if let stand = anzeige\?\.beimWechsel\(ergebnis\) \{ text = stand \}[\s\S]*fassungen = anzeige/);
  assert.match(block(anzeige,'func beimWechsel('),/!neu\.isEmpty && ergaenzt\(neu\) \? neu : stand/);
  assert.match(block(mikro,'private func mikroWechsel('),/sendenNachStopp = false[\s\S]*fertig = nil[\s\S]*f\?\(text,/);
  for (const [alt,ende,soll] of wechsel) {
    for (const pfeil of [false,true]) {
      const c = new Chat('Plan',['foto']);
      c.starten(); c.meldung(alt);
      if (pfeil) { c.pfeil(); c.tippen('Neuer Entwurf'); }
      const text = modell([alt,ende.trim()],{unterbrochen:true});
      assert.equal(text,soll);
      c.meldung(text); c.fertig(text,'Mikrofon gewechselt');
      c.meldung('zu spät');
      assert.equal(c.feld,'Plan ' + soll + (pfeil ? '\nNeuer Entwurf' : ''));
      assert.deepEqual(c.bilder,['foto']);
      assert.deepEqual(c.gesendet,[]);
    }
  }
});

// Dieselben Blockgrenzen wie in Swift. Gegenprobe unten probiert unabhängig
// jeden möglichen Beginn aus, auch mitten im Satz.
function wiederholt(w) {
  for (let p = 1; 2*p <= w.length; p++) {
    for (let i = 0; i+p < w.length; i += p) {
      let rechts = 0, links = 0;
      while (rechts < p && i+p+rechts < w.length && w[i+rechts] === w[i+p+rechts]) rechts++;
      if (!rechts) continue;
      while (links+rechts < p && links < i && w[i-links-1] === w[i+p-links-1]) links++;
      if (links+rechts === p) return true;
    }
  }
  return false;
}

test('R121 – gleiche Zwischen- und Endfassung mit innerem „ich“ warnt und bleibt vollständig', () => {
  assert.match(block(anzeige,'var hinweis:'),/if Self\.wiederholt\(w\)[\s\S]*wiederholt sich/);
  assert.match(block(anzeige,'func wiederholt('),/i \+= p[\s\S]*p \+= 1/);
  for (const [text,soll] of wiederholungen) {
    const w = text.toLowerCase().match(/[\p{L}\p{N}]+/gu) ?? [];
    assert.equal(wiederholt(w),soll);
    assert.equal(modell([text,text]),text);
    if (!soll) continue;
    const c = new Chat('Plan',['foto']);
    c.starten(); c.meldung(text); c.pfeil(); c.tippen('Neu');
    c.meldung(text); c.fertig(text,'Wiederholung prüfen');
    assert.equal(c.feld,'Plan ' + text + '\nNeu');
    assert.deepEqual(c.bilder,['foto']);
    assert.deepEqual(c.gesendet,[]);
  }
});

test('Blockprüfung stimmt für alle Wortfolgen bis Länge acht aus drei Wörtern', () => {
  for (let n=0; n<=8; n++) {
    for (let code=0; code<3**n; code++) {
      const w = Array.from({length:n}, (_,i) => Math.floor(code/3**i)%3);
      let doppelt = false;
      for (let i=0; i<n; i++) {
        for (let p=1; i+2*p<=n; p++) {
          if (w.slice(i,i+p).every((wert,j)=>wert === w[i+p+j])) doppelt = true;
        }
      }
      assert.equal(wiederholt(w),doppelt,w.join(' '));
    }
  }
});

const abweichungen = [
  ['Überweise zehn Euro', 'Überweise zehn Millionen Euro'],
  ['Dosis ein Gramm', 'Dosis ein Gramm pro Woche'],
  ['Zehn', 'Zehn Millionen'],
  ['Preis zehn', 'Preis zehn Prozent'],
  ['Überweise 10', 'Überweise 100'],
  ['Überweise 100', 'Überweise 10'],
  ['Überweise 10', 'Überweise 10,50 Euro'],
  ['Überweise 10', 'Überweise 10.000'],
  ['Überweise 10', 'Überweise 10 000 Euro'],
  ['Überweise 10', 'Überweise 10\u202f000'],
  ['Überweise 10', 'Überweise 10 , 50 Euro'],
  ['Überweise 10', 'Überweise 10 . 000'],
  ['Überweise 10,00 €', 'Überweise 10.00 € heute'],
  ['Überweise 1.000,00 Euro', 'Überweise 1,000.00 Euro'],
  ['Überweise 10', 'Überweise 100 statt 10'],
  ['Überweise 10', 'Überweise -10 heute'],
  ['Überweise 10', 'Überweise 10 %'],
  ['Preis 10 €', 'Preis 10 $'],
  ['Abstand 10 m', 'Abstand 10 mm'],
  ['Länge 10', 'Länge 10 km'],
  ['Menge 10 mg', 'Menge 10 Mg heute'],
  ['Menge 10mg', 'Menge 10mg/ml'],
  ['Dauer 10', 'Dauer 10:30 Uhr'],
  ['Wir fahren nach Essen', 'Wir fahren nach Essendorf'],
  ['Ich komme', 'Ich kommentiere heute'],
  ['Ja!', 'Ja?'],
  ['Ja', 'Ja.'],
  ['Ich komme', 'Ich komme nicht', 'Ich komme nicht'],
  ['Ich komme.', 'Ich komme heute nicht.', 'Ich komme heute nicht.'],
  ['Ich komme morgen', 'Nein ich komme morgen nicht', 'Nein ich komme morgen nicht'],
  ['Überweise 10 Euro', 'Überweise nicht 10 Euro', 'Überweise nicht 10 Euro'],
  ['Ich komme nicht', 'Ich komme'],
  ['Preis 10,00', '  Preis 100,00  ']
].map(([alt,neu,soll=alt]) => [alt,neu,soll]);

test('R129 – Zahlen, Wörter, Einheiten und beide Originale bei Abbruch und Wechsel', () => {
  const regel = block(anzeige,'private func ergaenzt(');
  assert.doesNotMatch(regel,/hasPrefix/);
  assert.match(regel,/isNumber.*isSymbol/);
  assert.match(regel,/alt\[i\] == wort/);
  assert.match(anzeige,/fassungen\.append\(basis\)[\s\S]*fassungen\.append\(neu\)/);
  assert.match(block(anzeige,'func beimWechsel('),/vergleichen\(ergebnis\)/);
  assert.match(block(anzeige,'mutating func empfangen('),/unklar = true\s+vergleichen\(roh\)/);
  for (const [alt,neu,soll] of abweichungen) {
    for (const weg of ['Abbruch','Wechsel']) {
      for (const pfeil of [false,true]) {
        const c = new Chat('Plan',['foto']);
        c.starten(); c.meldung(alt);
        if (pfeil) { c.pfeil(); c.tippen('Neu'); }
        const text = weg === 'Wechsel' ? beiWechsel(alt,neu) : modell([alt,neu],{unterbrochen:true});
        assert.equal(text,soll,weg + ' ' + neu);
        c.meldung(text); c.fertig(text,weg); c.meldung('zu spät');
        assert.equal(c.feld,'Plan ' + soll + (pfeil ? '\nNeu' : ''));
        assert.deepEqual(c.bilder,['foto']);
        assert.deepEqual(c.gesendet,[]);
      }
    }
  }
});

test('R129 – Vergleich getrennt vom Entwurf und kein Versand beim Schließen', () => {
  const blatt = block(swift,'private var diktatVergleichBlatt:');
  assert.match(blatt,/mic\.fassungen\.enumerated\(\)[\s\S]*Text\(verbatim: fassung\)\.textSelection\(\.enabled\)/);
  assert.doesNotMatch(blatt,/abschicken|ausfuehren|diktatSenden|eingabe =/);
  assert.match(block(mikro,'private func mikroWechsel('),/fassungen = anzeige\?\.fassungen/);
  assert.match(empfang,/fassungen = anzeige\?\.fassungen \?\? \[\]\s+anzeige = nil/);
  for (const start of ['private func diktatStarten()', 'private func abschicken(sprache:', 'private func zurueckTippen()']) {
    assert.match(block(swift,start),/guard mic\.fassungen\.isEmpty else \{ vergleichAuf = true; return \}/);
  }
  assert.match(block(swift,'private func diktatFertig('),/if let grund \{ return m\.diktatZurueck/);
  assert.match(block(swift,'private func micFertig('),/guard direkt, fehler == nil, hatText else \{ return \}/);
});

// Eingaben vor dem Stopp, danach Vorschau(en), schließlich ein Abschluss.
// Erlaubt ist nur der ausdrücklich gewählte Pfeil mit konfliktfreiem Abschluss.
const paare = [
  ['Ich komme','Ich komme nicht'],
  ['Ich komme nicht','Ich komme'],
  ['Zahl 10','Zahl 100'],
  ['Zahl 100','Zahl 10'],
  ['Termin morgen','Termin morgen'],
  ['','Termin morgen']
];
const optionen = Array.from({length:64},(_,i)=>({
  pfeil:!!(i&1), vorschau:!!(i&2), prueft:!!(i&4),
  unterbrochen:!!(i&8), wechsel:!!(i&16), fehler:!!(i&32)
}));
function folgen() {
  const tests = [];
  for (const [alt,neu] of paare) for (const o of optionen) {
    const abweichend = !!alt && alt !== neu;
    const unklar = o.prueft || o.unterbrochen || o.wechsel || o.fehler;
    const laenger = !alt || neu === 'Ich komme nicht';
    const ergaenzung = o.vorschau || o.unterbrochen || o.wechsel || (o.prueft && !o.fehler);
    const soll = !alt || !unklar || (ergaenzung && laenger) ? neu : alt;
    tests.push({alt,neu,...o,vorher:o.vorschau?[neu]:[],soll,
      vergleich:abweichend?[alt,neu]:[],hinweis:unklar||abweichend});
  }
  for (const pfeil of [false,true]) {
    const basis = {alt:'Ich komme',pfeil,prueft:false,unterbrochen:false,wechsel:false,fehler:false,hinweis:true};
    for (const neu of ['Ich komme','Ich komme nicht','Ich komme erst morgen','']) {
      const vorher = ['Ich komme nicht','Ich komme nicht','Ich komme heute nicht'];
      tests.push({...basis,neu,vorher,soll:neu||'Ich komme heute nicht',
        vergleich:[...new Set([basis.alt,...vorher,neu].filter(Boolean))]});
    }
    tests.push({...basis,alt:'',vorher:['Zahl 10'],neu:'Zahl 100',soll:'Zahl 100',vergleich:['Zahl 10','Zahl 100']});
  }
  return tests;
}

test('R138 – Vorschau ersetzt die Vergleichsbasis nicht, auch bei erneutem Stopp', () => {
  const beginn = block(anzeige,'mutating func pruefungBeginnen(');
  assert.match(beginn,/if pruefBasis == nil \{ pruefBasis = original \}/);
  for (const f of ['func stop(pruefen:', 'func abgeben(']) {
    assert.match(block(mikro,f),/anzeige\?\.pruefungBeginnen\(\)[\s\S]*Sprache\.shared\.zumPruefenStoppen\(\)/);
  }
  const empfangen = block(anzeige,'mutating func empfangen(');
  assert.match(empfangen,/if wartet \{ pruefungBeginnen\(\) \}/);
  const vorschau = block(empfangen,'if pruefBasis != nil');
  assert.match(vorschau,/vergleichen\(roh\)[\s\S]*return neu/);
  assert.doesNotMatch(vorschau,/original =|pruefBasis =/);
  assert.match(block(anzeige,'var hinweis:'),/if !fassungen\.isEmpty \{ return Self\.vergleichHinweis/);
  assert.match(empfang,/let hinweis = anzeige\?\.hinweis\s+fassungen = anzeige\?\.fassungen \?\? \[\]\s+anzeige = nil/);
});

test('R138 – kombinierter Abschluss erhält ersten Text und blockiert die direkte Übergabe', () => {
  const empfangen = block(anzeige,'mutating func empfangen(');
  assert.match(empfangen,/if unterbrochen \|\| ende \|\| d\["fehler"\] != nil \{\s+unklar = true\s+vergleichen\(roh\)\s+if stand\.isEmpty \|\| [^\n]*\{\s+stand = neu/);
  assert.match(block(anzeige,'var hinweis:'),/if unklar \{\s+return "/);
  assert.match(block(swift,'private func micFertig('),/guard direkt, fehler == nil, hatText else \{ return \}/);
  assert.match(block(swift,'private func diktatFertig('),/if let grund \{ return m\.diktatZurueck/);
});

test('R138 – Modell mit und ohne Pfeil, Vorschau, Zahl, Verneinung, Unterbrechung und Wechsel', () => {
  for (const f of folgen()) {
    const c = new Chat('Plan',['foto']);
    c.starten();
    if (f.alt) c.meldung(f.alt);
    if (f.pfeil) { c.pfeil(); c.tippen('Neu'); } else c.stopp();
    let stand = f.alt;
    const gesehen = new Set(stand ? [stand] : []);
    for (const v of f.vorher) {
      gesehen.add(v);
      stand = beiWechsel(stand,v);
      c.meldung(stand);
    }
    if (f.neu) gesehen.add(f.neu);
    const problem = f.wechsel || f.unterbrochen || f.fehler || f.prueft || !f.neu;
    if (!problem || !stand) stand = f.neu;
    else if (f.wechsel || f.unterbrochen || (f.prueft && !f.fehler)) stand = beiWechsel(stand,f.neu);
    const vergleich = gesehen.size > 1 ? [...gesehen] : [];
    const hinweis = problem || vergleich.length > 0;
    assert.deepEqual([stand,vergleich,hinweis],[f.soll,f.vergleich,f.hinweis],JSON.stringify(f));
    c.meldung(stand); c.fertig(stand,hinweis ? 'Prüfen' : null);
    c.meldung('zu spät');
    if (f.pfeil && !f.hinweis) {
      assert.equal(c.gesendet.length,1);
      assert.equal(c.feld,'Neu');
    } else {
      assert.deepEqual(c.gesendet,[]);
      assert.equal(c.feld,'Plan '+f.soll+(f.pfeil?'\nNeu':''));
      assert.deepEqual(c.bilder,['foto']);
    }
  }
});

// Originalklasse einschließlich privatem empfang(), stop() und abgeben().
const live = [
  ['Überweise 100','Überweise 10',true],
  ['Hub AI überweise 100 Euro','Hubai überweise 10 Euro',true],
  ['Überweise 10','Überweise 100',true],
  ['Preis 10,50 €','Preis 10,5 €',true],
  ['Preis 1.000 Euro','Preis 1.00 Euro',true],
  ['Abstand 10 mm','Abstand 10 m',true],
  ['Wert -10','Wert 10',true],
  ['Preis zehn Euro','Preis hundert Euro',true],
  ['Preis 10','Preis 10 000',true],
  ['Überweise 1 . 000 Euro','Überweise 1 , 000 Euro',true],
  ['Überweise 1 , 000 Euro','Überweise 1 . 000 Euro',true],
  ['Preis 10 , 50','Preis 10 . 50',true],
  ['Preis 10 ,','Preis 10 , 50 Euro',true],
  ['Preis 10 .','Preis 10 . 000 Euro',true],
  ['Preis 10,','Preis 10, 50 Euro',true],
  ['Preis 10.','Preis 10. 000 Euro',true],
  ['Preis 10 , 50','Preis 10 50',true],
  ['Preis 10 . 50','Preis 10.50',false],
  ['Preis 10','Preis 10 Millionen',true],
  ['Überweise 10','Überweise 10 , 50 Euro',true],
  ['Überweise 10','Überweise 10 . 000',true],
  ['Überweise zehn Millionen Euro','Überweise zwei Millionen Euro',true],
  ['Überweise zehn','Überweise hundert',true],
  ['Überweise zehn','Überweise zehn Millionen',true],
  ['Dosis zehn Milligramm','Dosis zehn Gramm',true],
  ['Dosis ein Gramm','Dosis ein Milligramm',true],
  ['Dosis 10 mg','Dosis 10 mg / ml',true],
  ['Dosis 10 mg/Tag','Dosis 10 mg/Woche',true],
  ['Dosis 10 mg/ml','Dosis 10 g/ml',true],
  ['Dosis 10 mg / Tag','Dosis 10 mg / Woche',true],
  ['Dosis 10 mg/ Tag','Dosis 10 mg/ Woche',true],
  ['Dosis 10 mg /Tag','Dosis 10 mg /Woche',true],
  ['Dosis 10 mg/Tag guten Morgn','Dosis 10 mg/Tag guten Morgen',false],
  ['Preis 10 €','Preis 10 € pro Monat',true],
  ['Preis 10 €','Preis 10 € / Monat',true],
  ['Preis 10 €','Preis 10 € monatlich',true],
  ['Preis 10 € monatlich','Preis 10 € jährlich',true],
  ['Preis 10 € im Monat','Preis 10 € im Jahr',true],
  ['Dosis 10 mg alle zwei Tage','Dosis 10 mg alle zwei Wochen',true],
  ['Dosis 10 mg alle 2 Tage','Dosis 10 mg alle 2 Wochen',true],
  ['Dosis 10 mg alle zwei Tage guten Morgn','Dosis 10 mg alle zwei Tage guten Morgen',false],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder. Alle schlafen',false],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder im Alter von vier Jahren',false],
  ['Termin um 10 Uhr, guten Morgn','Termin um 10 Uhr, guten Morgen',false],
  ['Termin um 10 Uhr guten Morgn','Termin um 10 Uhr guten Morgen',false],
  ['Guten Morgn um 10 Uhr','Guten Morgen um 10 Uhr',false],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder und alle schlafen',false],
  ['Ich habe 2 Kinder.','Ich habe 2 Kinder. Alle schlafen',false],
  ['Ich habe 2 Kinder','Ich habe 2 Kinder. Jeden Tag üben wir',false],
  ['Preis 10 €','Preis 10 € alle zwei Monate',true],
  ['Preis 10 €','Preis 10 € im Monat',true],
  ['Preis 10 €','Preis 10 € in der Woche',true],
  ['Preis 10 €','Preis 10 € jeden zweiten Monat',true],
  ['Rabatt 10','Rabatt 10 Prozent',true],
  ['Rabatt zehn','Rabatt zehn Prozent',true],
  ['Rabatt 10','Rabatt 10 %',true],
  ['Preis 10 €','Preis 10 €, danke',false],
  ['Termin um 10 Uhr','Termin um 10 Uhr, bitte bestätigen',false],
  ['Termin um 10 Uhr','Termin um 10 Uhr. Bitte bestätigen',false],
  ['Termin um 10 Uhr.','Termin um 10 Uhr, bitte bestätigen',false],
  ['Dosis 10 mg','Dosis 10 mg pro ml',true],
  ['Dosis ein Gramm','Dosis ein Gramm / ml',true],
  ['Ich habe eine Frage','Ich habe eine Frage, die wichtig ist',false],
  ['Ich habe eine frage','Ich habe eine Frage',false],
  ['Dosis 10 mg pro Tag','Dosis 10 mg pro Stunde',true],
  ['Dosis 10 mg pro Tag','Dosis 10 mg pro Tag morgens',false],
  ['Dosis 10 mg pro Tag','Dosis 10 mg pro Tag.',false],
  ['Es ist ein schöner Tag','Es ist ein schöner Tag heute',false],
  ['Dosis zehn Milligramm','Dosis zehn Milligramm heute',false],
  ['Dosis 10 Milligramm','Dosis 10 Gramm',true],
  ['Überweise zehn','Überweise zehn Euro',false],
  ['Überweise einhundert','Überweise zweihundert',true],
  ['Bitte Hub AI nicht löschen','Bitte Hubai nicht löschen',false],
  ['Bitte Hub AI öffnen','Bitte hubai öffnen und um 10 Uhr anrufen',false],
  ['Bitte Test Flight prüfen','Bitte Testflight prüfen und um 10 Uhr anrufen',false],
  ['Bitte Hub AI nicht löschen','Bitte Hubai nicht löschen und um 10 Uhr anrufen',false],
  ['Bitte Test Flight prüfen','Bitte TestFlight prüfen und um 10 Uhr anrufen',false],
  ['Ich komme nicht','Ich komme',true],
  ['Ich komme','Ich komme nicht',false],
  ['Ich kann','Ich kann nicht kommen',false],
  ['Ich komme nicht','Ich komme heute nicht',false],
  ['Ich komme nicht','Ich komme heute doch',true],
  ['Überweise zehn Euro','Überweise zehn Dollar',true],
  ['Überweise zehn Euro','Überweise zehn Cent',true],
  ['Kein Termin','Ein Termin',true],
  ['Ich gehe nie','Ich gehe nicht',true],
  ['Termin morgens','Termin morgen',false],
  ['Termin morgens hier','Termin morgen hier',false],
  ['Guten Morgn','Guten Morgen',false],
  ['Ich','Wir kommen',false],
  ['Preis 10','Preis 10 Euro',false],
  ['Termin 10 Uhr','Termin 10 Uhr morgen',false],
];

test('R143 – Live-Fassung vor Stopp, Vergleich und Feld sind getrennt', () => {
  const weg = block(anzeige,'mutating func empfangen(');
  assert.doesNotMatch(weg,/stand\.hasPrefix|neu\.hasPrefix/);
  assert.match(weg,/Self\.kritisch\(stand, neu\).*vergleichen\(roh\)[\s\S]*original = roh\s+stand = neu\s+return stand/);
  assert.match(swift,/TextField\(mic\.hoert [^\n]*text: feldText/);
  assert.match(swift,/diktat: mic\.hoert \? mic\.text : ""/);
  assert.match(block(swift,'private var feldText:'),/return \$eingabe[\s\S]*diktatFeld\.text/);
  assert.match(swift,/mic\.hoert && mic\.vergleichVorgemerkt/);
  assert.match(block(swift,'private var diktatVergleichBlatt:'),/if entwurfFehler == DiktatAnzeige\.vergleichHinweis \{ entwurfFehler = nil \}/);
});

test('R143 – Modell für Varianten vor Stopp, bei leerem Ende und nach dem Pfeil', () => {
  const nein = new Set(JSON.parse(anzeige.match(/verneinungen: Set<String> = (\[[^\]]+\])/)[1]));
  function signatur(text) {
    const normal = text.toLowerCase().replace(/(\d)\s*([.,])\s*(?=\d)/g,'$1$2').replace(/\bhub\s+ai\b/g,'hubai').replace(/[.!?]+$/,'');
    const w = normal.split(/\s+/), n = [];
    w.forEach((wort,i) => {
      for (const t of wort.split(/[^\p{L}]+/u)) if (nein.has(t)) n.push(t);
    });
    const zahlen = /[\p{N}€$£¥%]|\b(ein|zehn|hundert|einhundert|zweihundert|euro|cent|dollar)\b/u.test(normal);
    const zeit = normal.match(/\b\d+\s+(?:uhr|mg\/tag|mg alle \S+ \S+)\b/g);
    return [JSON.stringify(n),zeit ? zeit.join(',') : zahlen ? normal : ''];
  }
  for (const [alt,neu,kritisch] of live) {
    const [n,z] = signatur(alt), [m,y] = signatur(neu);
    const produkt = t => t.replace(/\bhub\s*ai\b/gi,'Hubai').replace(/\btest\s*flight\b/gi,'TestFlight');
    const weiter = produkt(neu).replace(/[,.!?](?=\s)/g,'').startsWith(produkt(alt).replace(/[,.!?]$/,'')+' ');
    const sprung = /\d\s*[.,]$/.test(alt) && /^ \d/.test(neu.slice(alt.length)) || /^ (?:[\/]|pro |alle zwei Monate|monatlich|im Monat|in der Woche|jeden zweiten Monat|Prozent|%)/.test(neu.slice(alt.length)) || /(\d|zehn)$/.test(alt) && /^ ([.,]|\d|hundert|tausend|million|milliarde)/i.test(neu.slice(alt.length));
    const konflikt = weiter ? sprung : n !== m || z !== y;
    assert.equal(konflikt,kritisch,neu);
    const c = new Chat('Plan',['foto']);
    c.starten(); c.meldung(alt); c.meldung(neu); c.pfeil();
    c.fertig(neu,konflikt ? 'Vergleichen' : null);
    assert.equal(c.gesendet.length,kritisch ? 0 : 1);
    if (kritisch) assert.equal(c.feld,'Plan '+neu);
  }
});

test('R143 – Modell zeigt auch Kürzungen sofort und behält sie bei leerem Abbruch editierbar', () => {
  for (const [alt,neu] of live) {
    const c = new Chat('Plan',['foto']);
    c.starten(); c.meldung(alt); hintenSchreiben(c,' bitte');
    const text = modell([alt,neu,''],{unterbrochen:true});
    c.meldung(text);
    assert.equal(c.feld,'Plan '+neu+' bitte');
    c.stopp(); c.fertig(text,'Abbruch');
    assert.equal(c.feld,'Plan '+neu+' bitte');
    c.tippen('Plan korrigiert bitte'); c.meldung(alt);
    assert.equal(c.feld,'Plan korrigiert bitte');
    assert.deepEqual(c.bilder,['foto']);
    assert.deepEqual(c.gesendet,[]);
  }
});

// Nur Plattform, Erkennung und Haptik ersetzen. Aufruf im selben Swift-File
// per Extension, ohne Änderungen an der Sichtbarkeit des App-Codes.
test('Swift – ChatMikro.empfang direkt mit Stopp und Übergabe, ohne Mikrofon oder Netz', t => {
  const proben = [...faelle,...abweichungen.map(([a,b,s])=>[[a,b],s,{unterbrochen:true}])].map(([folge,soll,flags={}]) => ({
    soll, meldungen:folge.map((text,i) => {
      const fertig = i === folge.length-1;
      return {art:'mic',genau:true,fertig,...(text === null ? {} : {text}),...(fertig ? flags : {})};
    })
  }));
  const kombinationen = Buffer.from(JSON.stringify(folgen())).toString('base64');
  const daten = Buffer.from(JSON.stringify(proben)).toString('base64');
  const wechselDaten = JSON.stringify([...wechsel,...abweichungen]);
  const wortDaten = JSON.stringify(wiederholungen);
  const input = `import Foundation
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
struct Folge: Decodable {
    let alt, neu, soll: String
    let vorher, vergleich: [String]
    let pfeil, prueft, unterbrochen, wechsel, fehler, hinweis: Bool
}
extension ChatMikro {
    static func pruefeLive(_ alt: String, _ neu: String, _ kritisch: Bool, modus: Int) {
        let mic = ChatMikro()
        var anzahl = 0
        let ende: (String,String?) -> Void = { text, grund in
            anzahl += 1
            precondition(text == neu && (grund != nil) == (kritisch || modus >= 2))
        }
        mic.start(eingabefeld: true, fertig: ende)
        mic.bereit = true
        for text in [alt,neu,neu] {
            mic.empfang(["art":"mic","text":text])
            precondition(mic.text == text && anzahl == 0)
        }
        precondition(mic.vergleichVorgemerkt == kritisch)
        if modus == 1 { mic.abgeben(text: { _ in }, fertig: ende) }
        else { mic.stop() }
        if modus == 3 { Sprache.shared.startNr += 1 }
        mic.empfang(["art":"mic","text":modus >= 2 ? "" : neu,"fertig":true,"unterbrochen":modus == 2])
        precondition(anzahl == 1 && mic.fassungen == (kritisch ? [alt,neu] : []))
    }

    static func pruefeFolge(_ f: Folge) {
        let mic = ChatMikro()
        var anzahl = 0
        let ende: (String,String?) -> Void = { text, grund in
            anzahl += 1
            precondition(text == f.soll && (grund != nil) == f.hinweis, "Falsche Rückgabe für " + String(describing: f))
        }
        mic.start(eingabefeld: true, fertig: ende)
        mic.bereit = true
        if !f.alt.isEmpty { mic.empfang(["art":"mic","text":f.alt,"fertig":false]) }
        if f.pfeil { mic.abgeben(text: { _ in }, fertig: ende) } else { mic.stop() }
        for v in f.vorher {
            mic.empfang(["art":"mic","text":v,"prueft":true,"fertig":false])
            precondition(anzahl == 0)
        }
        if f.wechsel { Sprache.shared.startNr += 1 }
        var meldung: [String:Any] = ["art":"mic","text":f.neu,"fertig":true,
                                      "unterbrochen":f.unterbrochen,"prueft":f.prueft]
        if f.fehler { meldung["fehler"] = "Abbruch" }
        mic.empfang(meldung)
        mic.empfang(["art":"mic","text":"zu spät","fertig":true])
        precondition(anzahl == 1 && mic.text == f.soll && mic.fassungen == f.vergleich,
                     "Falscher Vergleich für " + String(describing: f))
    }

    static func pruefeVorschauWechsel(_ zuerst: Bool, pfeil: Bool) {
        let mic = ChatMikro()
        var rueckgaben = [String]()
        let ende: (String,String?) -> Void = { text, grund in
            precondition(grund?.contains("gewechselt") == true)
            rueckgaben.append(text)
        }
        mic.start(eingabefeld: true, fertig: ende)
        mic.bereit = true
        mic.empfang(["art":"mic","text":"Dosis 10 mg"])
        if pfeil { mic.abgeben(text: { _ in }, fertig: ende) } else { mic.stop() }
        mic.empfang(["art":"mic","text":"Dosis 100 mg","prueft":true])
        precondition(mic.text == "Dosis 100 mg")
        Sprache.shared.startNr += 1
        if zuerst { mic.mikroWechsel() }
        mic.empfang(["art":"mic","text":"","fertig":true])
        mic.mikroWechsel()
        precondition(rueckgaben == ["Dosis 10 mg"] && mic.text == "Dosis 10 mg")
        precondition(mic.fassungen == ["Dosis 10 mg", "Dosis 100 mg"])
    }

    static func pruefeWechsel(_ fall: [String], pfeil: Bool) {
        let alt = ChatMikro(), neu = ChatMikro()
        var rueckgaben = [String]()
        let ende: (String,String?) -> Void = { text, grund in
            precondition(grund?.contains("gewechselt") == true)
            rueckgaben.append(text)
        }
        alt.start(eingabefeld: true, fertig: ende)
        alt.bereit = true
        alt.empfang(["art":"mic","text":fall[0],"fertig":false])
        if pfeil { alt.abgeben(text: { _ in }, fertig: ende) }
        neu.start(eingabefeld: true) { _,_ in preconditionFailure("Neuer Entwurf beendet") }
        neu.empfang(["art":"mic","text":"Neuer Entwurf","fertig":false])
        precondition(!alt.hatMikro && neu.hatMikro)
        alt.empfang(["art":"mic","text":"veraltet","fertig":false])
        precondition(rueckgaben.isEmpty)
        alt.empfang(["art":"mic","text":fall[1],"fertig":true])
        alt.empfang(["art":"mic","text":"zu spät","fertig":true])
        precondition(rueckgaben == [fall[2]] && alt.text == fall[2])
        precondition(!alt.hoert && !alt.abgegeben && !alt.sendenNachStopp)
        precondition(neu.hoert && neu.text == "Neuer Entwurf" && neu.fassungen.isEmpty)
        if !fall[0].isEmpty && !fall[1].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            precondition(alt.fassungen == Array(fall.prefix(2)))
        }
    }

    static func pruefeHinweis(_ text: String, _ erwartet: Bool, pfeil: Bool) {
        let mic = ChatMikro()
        var anzahl = 0
        let ende: (String,String?) -> Void = { ergebnis, grund in
            anzahl += 1
            precondition(ergebnis == text)
            precondition((grund?.contains("wiederholt sich") == true) == erwartet)
            if !erwartet { precondition(grund == nil) }
        }
        mic.start(eingabefeld: true, fertig: ende)
        mic.bereit = true
        mic.empfang(["art":"mic","text":text,"fertig":false])
        if pfeil { mic.abgeben(text: { _ in }, fertig: ende) } else { mic.stop() }
        mic.empfang(["art":"mic","text":text,"fertig":true])
        precondition(anzahl == 1 && mic.text == text)
    }

    static func pruefen(_ meldungen: [[String:Any]], _ soll: String, pfeil: Bool) {
        let mic = ChatMikro()
        var abschluesse = 0
        var vorschau: String?
        let ende: (String,String?) -> Void = { text, grund in
            abschluesse += 1
            precondition(text == soll, "Falsche Endfassung: " + text)
            precondition(grund != nil, "Änderung oder Unterbrechung muss zur Prüfung zurück")
        }
        mic.start(eingabefeld: true, fertig: ende)
        mic.bereit = true
        for d in meldungen.dropLast() { mic.empfang(d) }
        precondition(abschluesse == 0)
        if pfeil { mic.abgeben(text: { vorschau = $0 }, fertig: ende) }
        else { mic.stop() }
        mic.empfang(meldungen.last!)
        mic.empfang(["art":"mic","text":"zu spät","fertig":true])
        precondition(abschluesse == 1 && mic.text == soll && !mic.hoert && !mic.abgegeben)
        if pfeil { precondition(vorschau == soll) }
        if meldungen.last?["unterbrochen"] as? Bool == true,
           let alt = meldungen.first?["text"] as? String,
           let neu = meldungen.last?["text"] as? String, !neu.isEmpty, alt != neu {
            precondition(mic.fassungen == [alt,neu])
            mic.vergleichBeenden()
            precondition(mic.fassungen.isEmpty && mic.text == soll)
        }
    }
}
MainActor.assumeIsolated {
    let paare: [[Any]] = ${JSON.stringify(live)}
    for paar in paare {
        for modus in 0...3 {
            ChatMikro.pruefeLive(paar[0] as! String, paar[1] as! String, paar[2] as! Bool, modus: modus)
        }
    }
    do {
        var a = DiktatAnzeige()
        for text in ["Überweise 100", "Überweise 10", "Überweise 10 Euro heute"] {
            _ = a.empfangen(["art":"mic","text":text])
        }
        a.pruefungBeginnen()
        _ = a.empfangen(["art":"mic","text":"Überweise 10 Euro heute","fertig":true])
        precondition(a.fassungen == ["Überweise 100", "Überweise 10", "Überweise 10 Euro heute"])
        var b = DiktatAnzeige()
        for text in ["Ich kann", "Ich kann nicht", "Ich kann nicht kommen"] {
            _ = b.empfangen(["art":"mic","text":text])
        }
        _ = b.empfangen(["art":"mic","text":"Ich kann nicht kommen","fertig":true])
        precondition(b.hinweis == nil && b.fassungen.isEmpty)
        var c = DiktatAnzeige()
        for i in 1...120 {
            _ = c.empfangen(["art":"mic","text":"Preis " + String(i)])
        }
        c.pruefungBeginnen()
        _ = c.empfangen(["art":"mic","text":"Preis 121","fertig":true])
        precondition(c.fassungen.count <= 6 && c.fassungen.first == "Preis 1" && c.fassungen.last == "Preis 121")
    }
    do {
        var a = DiktatAnzeige()
        for i in 1...3 { _ = a.empfangen(["art":"mic","text":"Preis " + String(i)]) }
        a.pruefungBeginnen()
        for i in 4...6 { _ = a.empfangen(["art":"mic","text":"Preis " + String(i),"prueft":true]) }
        _ = a.empfangen(["art":"mic","text":"Preis 7","fertig":true])
        precondition(a.fassungen.contains("Preis 3") && a.fassungen.contains("Preis 7") && a.fassungen.count <= 6)
    }
    do {
        var a = DiktatAnzeige()
        for text in ["Überweise zehn", "Überweise hundert", "Überweise hundert Euro"] {
            _ = a.empfangen(["art":"mic","text":text])
        }
        a.pruefungBeginnen()
        _ = a.empfangen(["art":"mic","text":"Überweise hundert Euro","fertig":true])
        precondition(a.hinweis != nil && a.fassungen.contains("Überweise zehn"))
    }
    for (alt,neu) in [("Ich komme","Ich komme heute"),("Ich komme","Ich komme."),("Morgen früh zum Park","Morgen früh zum Park gehen")] {
        for vorschau in [false,true] {
            var a = DiktatAnzeige()
            _ = a.empfangen(["art":"mic","text":alt])
            a.pruefungBeginnen()
            if vorschau { _ = a.empfangen(["art":"mic","text":neu,"prueft":true]) }
            precondition(a.empfangen(["art":"mic","text":neu,"fertig":true]) == neu)
            precondition(a.hinweis == nil && a.fassungen.isEmpty)
        }
    }
    do {
        var a = DiktatAnzeige()
        _ = a.empfangen(["art":"mic","text":"Ich komme"])
        a.pruefungBeginnen()
        _ = a.empfangen(["art":"mic","text":"Ich komme heute","prueft":true])
        _ = a.empfangen(["art":"mic","text":"Ich komme heute Abend","fertig":true])
        precondition(a.hinweis == nil && a.fassungen.isEmpty)
        var b = DiktatAnzeige()
        _ = b.empfangen(["art":"mic","text":"Ich komme"])
        b.pruefungBeginnen()
        _ = b.empfangen(["art":"mic","text":"Ich komme morgen","prueft":true])
        _ = b.empfangen(["art":"mic","text":"Ich komme heute Abend","fertig":true])
        precondition(b.hinweis != nil && b.fassungen.contains("Ich komme morgen"))
    }
    for variante in ["Ich komme heute","Ich komme morgen","Ich"] {
        let konflikt = variante != "Ich komme heute"
        var a = DiktatAnzeige()
        _ = a.empfangen(["art":"mic","text":"Ich komme"])
        a.pruefungBeginnen()
        let liste = ["Ich komme heute", variante, "Ich komme heute nach", "Ich komme heute nach der", "Ich komme heute nach der Arbeit", "Ich komme heute nach der Arbeit vorbei", "Ich komme heute nach der Arbeit vorbei und", "Ich komme heute nach der Arbeit vorbei und bringe Blumen"]
        for text in liste { _ = a.empfangen(["art":"mic","text":text,"prueft":true]) }
        _ = a.empfangen(["art":"mic","text":liste.last!,"fertig":true])
        precondition((a.hinweis != nil) == konflikt && a.fassungen.count <= 6)
        if konflikt { precondition(a.fassungen.contains(variante) && a.fassungen.contains(liste.last!)) }
    }
    let reihen = Data(base64Encoded: "${kombinationen}")!
    let folgen = try! JSONDecoder().decode([Folge].self, from: reihen)
    for f in folgen { ChatMikro.pruefeFolge(f) }
    let daten = Data(base64Encoded: "${daten}")!
    let proben = try! JSONSerialization.jsonObject(with: daten) as! [[String:Any]]
    for probe in proben {
        for pfeil in [false,true] {
            ChatMikro.pruefen(probe["meldungen"] as! [[String:Any]], probe["soll"] as! String, pfeil: pfeil)
        }
    }
    do {
        var anzeige = DiktatAnzeige()
        let alt = "  Überweise 10  "
        let neu = "Überweise 100"
        _ = anzeige.empfangen(["art":"mic","text":alt])
        precondition(anzeige.empfangen(["art":"mic","text":neu,"prueft":true]) == neu)
        precondition(anzeige.empfangen(["art":"mic","text":neu,"fertig":true,"unterbrochen":true]) == "Überweise 10")
        precondition(anzeige.fassungen == [alt,neu])
    }
    let wechsel: [[String]] = ${wechselDaten}
    let woerter: [[Any]] = ${wortDaten}
    for pfeil in [false,true] {
        for zuerst in [false,true] { ChatMikro.pruefeVorschauWechsel(zuerst,pfeil:pfeil) }
        for fall in wechsel { ChatMikro.pruefeWechsel(fall, pfeil: pfeil) }
        for fall in woerter {
            let text = fall[0] as! String
            if !text.isEmpty { ChatMikro.pruefeHinweis(text, fall[1] as! Bool, pfeil: pfeil) }
        }
    }
    print("Empfang ok")
}`;
  const r = spawnSync('swift',['-swift-version','5','-'],{input,encoding:'utf8',timeout:120000});
  if (r.error?.code === 'ENOENT') return t.skip('Swift fehlt');
  assert.equal(r.status,0,r.error?.message ?? r.stderr);
  assert.match(r.stdout,/Empfang ok/);
});
