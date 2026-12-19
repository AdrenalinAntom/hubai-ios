import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const senden = swift.slice(swift.indexOf('func senden(_ text: String'),swift.indexOf('func stoppen()',swift.indexOf('func senden(_ text: String')));

test('Einzelchat sendet den Originaltext und behandelt nur reine Leerraum-Eingaben als leer', () => {
  assert.match(senden, /let t = text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \? "" : text\s+guard !gesperrt, !t\.isEmpty \|\| !anhaenge\.isEmpty, !sendet/);
  assert.match(senden, /ChatNachricht\(id: lokal, wer: "du", text: t,/);
  assert.match(senden, /"text": t, "anhaenge": anhaenge/);
  assert.match(senden, /HubaiAPI\.post\("chat-senden", daten\)/);
  assert.match(swift,/let t = eingabe\s+let mit = anhaenge[\s\S]*?guard await m\.senden\(t, anhaenge: mit, sprache: sprache\)/);
});

const mikro = swift.slice(swift.indexOf('private var micKnopf:'),swift.indexOf('private func abschicken(sprache:'));
test('Vorläufige Sprache bleibt in beiden Ansichten außerhalb des Entwurfs',()=>{
  assert.doesNotMatch(swift,/\.onChange\(of: mic\.text\)|micVorher/);
  assert.match(swift,/if mic\.hoert && !mic\.text\.isEmpty \{\s*Text\(mic\.text\).*lineLimit\(2\)\.truncationMode\(\.head\)[^\n]*\s*\}\s*if umgebung\.neu/);
  assert.match(mikro,/if hatText \{\s*eingabe = mitDiktat\(text, nach: eingabe\)/);
  assert.doesNotMatch(mikro,/let diktat = text\.trimming|eingabe = ""/);
});
test('Nur der unveränderte Entwurf darf mit einem erfolgreichen Ergebnis direkt gesendet werden',()=>{
  assert.match(swift,/guard mic\.hoert, !mic\.sendenNachStopp else \{ return \}\s+diktatVergleich = diktatStand\s+mic\.sendenNachStopp = true/);
  assert.match(mikro,/diktatVergleich = umgebung\.neu \? nil : diktatStand[\s\S]*?mic\.start/);
  assert.match(mikro,/let hatText = !text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty/);
  assert.match(mikro,/let direkt = mic\.sendenNachStopp[\s\S]*?diktatVergleich = nil\s+mic\.sendenNachStopp = false/);
  assert.match(mikro,/guard direkt, fehler == nil, hatText else \{ return \}\s+guard unveraendert else \{[\s\S]*?return\s+\}\s+abschicken\(sprache: true\)/);
  assert.match(mikro,/let unveraendert = direkt && diktatVergleich\?\.passt\(zu: diktatStand\) == true/);
  assert.match(mikro,/chat == anderer\.chat && ki == anderer\.ki && anhaenge == anderer\.anhaenge &&\s+text\.utf8\.elementsEqual\(anderer\.text\.utf8\)/);
  assert.match(swift,/var wechselGesperrt: Bool \{[^}]*\|\| mic\.hoert \|\| mic\.prueft/);
  assert.match(swift,/anhangEntwuerfe\.map\(\\\.id\)/);
  assert.match(swift,/hochladend == 0, !offeneAnhaenge, !fotosAuf, !dateienAuf, !kameraAuf/);
  assert.match(mikro,/m\.melden\(m\.kiSperrhinweis \?\? hinweis\)/);
  assert.equal((mikro.match(/abschicken\(sprache:/g)||[]).length,1);
});
test('Ablaufmodell für Tippen während der Prüfung, Anhänge, Fehler und Abbruch',()=>{
  const beginn={text:'',bilder:[],chat:'A',ki:'auto'};
  const beimPfeil={...beginn,text:'    probe()\n',bilder:['a','b']};
  const getippt={...beimPfeil,text:'    probe()\n\tweiter  '};
  // Teilmeldungen sind Vorschau. Ausschließlich der gültige Abschluss verändert den Entwurf.
  const abschluss=({vergleich,jetzt,text='Ende',fehler=false,abbruch=false,versand=true})=>{
    if(abbruch)return {feld:jetzt.text,sendet:false};
    const gleich=vergleich!=null && jetzt!=null && vergleich.text===jetzt.text &&
      vergleich.chat===jetzt.chat && vergleich.ki===jetzt.ki && JSON.stringify(vergleich.bilder)===JSON.stringify(jetzt.bilder);
    const hatText=!!text.trim();
    const feld=jetzt.text+(hatText?(/\S$/.test(jetzt.text)?' ':'')+text:'');
    return {feld,sendet:versand && !fehler && hatText && gleich};
  };
  assert.deepEqual(abschluss({vergleich:beimPfeil,jetzt:getippt}),{feld:getippt.text+'Ende',sendet:false});
  assert.deepEqual(abschluss({vergleich:beginn,jetzt:getippt,text:''}),{feld:getippt.text,sendet:false});
  assert.deepEqual(abschluss({vergleich:beginn,jetzt:getippt,abbruch:true}),{feld:getippt.text,sendet:false});
  for(const vergleich of [beginn,beimPfeil]){
    assert.equal(abschluss({vergleich,jetzt:vergleich}).sendet,true);
    for(const a of [{text:'  '},{fehler:true},{abbruch:true},{versand:false},{vergleich:null},
      {jetzt:{...vergleich,chat:'B'}},{jetzt:{...vergleich,ki:'andere'}},{jetzt:{...vergleich,bilder:['b','a']}},{jetzt:getippt}])
      assert.equal(abschluss({vergleich,jetzt:vergleich,...a}).sendet,false);
  }
  assert.equal(abschluss({vergleich:{...beginn,text:'é'},jetzt:{...beginn,text:'e\u0301'}}).sendet,false);
});
test('Wortabstand, Satzzeichen und Originalformat wie in der Web-Eingabe',()=>{
  const zeichen=',.;:!?…)';
  assert.ok(mikro.includes('!letztes.isWhitespace && !erstes.isWhitespace && !"'+zeichen+'".contains(erstes)'));
  assert.ok(mikro.includes('return entwurf + (trennen ? " " : "") + text'));
  // Synthetisches Ablaufmodell der Verbindung von Entwurf und Erkennung.
  const verbinden=(vor,wort)=>vor+(/\S$/.test(vor) && /^[^\s,.;:!?…)]/.test(wort)?' ':'')+wort;
  for(const [vor,wort,soll] of [
    ['','Hallo','Hallo'],['  \n\t','Hallo','  \n\tHallo'],['Satz',', Ende','Satz, Ende'],
    ['  Satz','weiter','  Satz weiter'],['A','  B  ','A  B  '],
    ['    if ok:\n','\tprobe()\n','    if ok:\n\tprobe()\n'],['A\n','B','A\nB']
  ]) assert.equal(verbinden(vor,wort),soll);
  for(const z of zeichen) assert.equal(verbinden('Wort',z),'Wort'+z);
});
