import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const senden = swift.slice(swift.indexOf('func beginnen(_ text: String'),swift.indexOf('func stoppen()',swift.indexOf('func beginnen(_ text: String')));
const auftrag = readFileSync(new URL('../Gemeinsam/Sendestatus.swift', import.meta.url), 'utf8');

test('Einzelchat sendet den Originaltext und behandelt nur reine Leerraum-Eingaben als leer', () => {
  assert.match(senden, /let t = text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \? "" : text\s+guard !gesperrt, !t\.isEmpty \|\| !anhaenge\.isEmpty, !sendet/);
  assert.match(senden, /SendeAuftrag\(kennung: SendeKennung\.neu\(\), ziel: id, text: t, anhaenge: anhaenge,/);
  assert.match(swift, /ChatNachricht\(id: "lokal-" \+ \$0\.auftrag\.kennung, wer: "du", text: \$0\.auftrag\.text,/);
  assert.match(swift, /links\.isEmpty \? text : \(links \+ \[text\]\)\.filter \{ !\$0\.isEmpty \}\.joined\(separator: "\\n"\)/, 'geteilte Links stehen davor, sein Text bleibt');
  assert.match(auftrag, /"text": text, "anhaenge": anhaenge/);
  assert.match(auftrag, /api\.post\("chat-senden", a\.daten\(\)\)/);
  assert.match(swift,/let t = mitLinks\(eingabe\)\s+let mit = anhaenge[\s\S]*?guard let kennung = m\.beginnen\(t, anhaenge: mit, sprache: sprache, entwurf: GeteilterInhalt\(links: links, infos: anhangInfos\)\) else \{ return \}/);
});

const mikro = swift.slice(swift.indexOf('private var micKnopf:'),swift.indexOf('private func abschicken(sprache:'));
test('Vorläufige Sprache steht neu im Feld und alt darüber, in beiden Ansichten aber nie im Entwurf',()=>{
  assert.doesNotMatch(swift,/\.onChange\(of: mic\.text\)|micVorher/);
  assert.match(swift,/if mic\.hoert && !umgebung\.neu \{[\s\S]*?if !mic\.text\.isEmpty \{\s*Text\(mic\.text\).*lineLimit\(2\)\.truncationMode\(\.head\)[^\n]*\s*\}\s*\}\s*if umgebung\.neu/);
  // Das neue Feld zeigt Entwurf und Zwischenstand zusammen an, ohne den Zwischenstand zu speichern (diktat-feld.test.mjs).
  assert.match(mikro,/private var feldText: Binding<String> \{\s*guard mic\.hoert else \{ return \$eingabe \}[\s\S]*?return Binding\(get: \{ versuch \?\? diktatFeld\.text \}, set: \{ feldAendern\(\$0, gezeigt: gezeigt\) \}\)/);
  assert.equal((mikro.match(/\beingabe = /g)||[]).length,4,'beim Tippen (drei Stellen) und beim Abschluss');
  assert.match(mikro,/if hatText \{\s*eingabe = mitDiktat\(text, nach: eingabe\)/);
  assert.doesNotMatch(mikro,/let diktat = text\.trimming|eingabe = ""/);
});
test('Stopp bleibt Bearbeiten: weder beim Start noch auf dem Ladekreis einen Versand vormerken',()=>{
  const aktionen = swift.split('private var eingabeAktionen:')[1].split('private var sendenKnopf:')[0];
  const bedingung = swift.match(/private var aufnahmeSendbar: Bool \{\s*([^\n]+)/)?.[1];
  assert.ok(bedingung, 'Gemeinsame Sperre für den Knopf und seine Aktion fehlt');
  const flags = ['mic.hoert','mic.bereit','mic.prueft','mic.sendenNachStopp','offeneAnhaenge','hochladend == 0'];
  const teile = bedingung.trim().split(' && ');
  assert.deepEqual(teile.map(t=>t.replace(/^!/,'')),flags);
  for(let maske=0;maske<64;maske++){
    const [hoert,bereit,prueft,sendet,offen,frei] = flags.map((_,i)=>Boolean(maske & (1<<i)));
    const aktiv = teile.every((t,i)=>t.startsWith('!') !== Boolean(maske & (1<<i)));
    assert.equal(aktiv,hoert && bereit && !prueft && !sendet && !offen && frei);
  }
  assert.match(aktionen,/guard aufnahmeSendbar else \{ return \}[\s\S]*?diktatVergleich = diktatStand\s+mic\.sendenNachStopp = true\s+mic\.stop\(\)/);
  assert.match(aktionen,/if !mic\.bereit \|\| mic\.prueft \|\| mic\.sendenNachStopp \{ ProgressView[\s\S]*?\.disabled\(!aufnahmeSendbar\)/);
  assert.match(swift,/@Published private\(set\) var bereit = false[\s\S]*?self\.aufnahme == nummer[\s\S]*?self\.bereit = true/);
});
test('Bedienungshilfen starten dasselbe Diktat und stoppen nur zum Bearbeiten',()=>{
  const aktion = mikro.split('.accessibilityAction {')[1]?.split('private func diktatStarten')[0];
  assert.ok(aktion);
  assert.match(aktion,/!druck\.aktiv, !mikroBeruehrt, !mic\.prueft/);
  assert.match(aktion,/if mic\.hoert \{ mic\.stop\(pruefen: true\) \}[\s\S]*diktatStarten\(\)[\s\S]*mic\.halten = false/);
  assert.doesNotMatch(aktion,/abschicken|sendenNachStopp\s*=\s*true/);
  assert.match(mikro,/druckStartetMic = true\s+diktatStarten\(\)/);
  assert.match(swift,/if mic\.prueft \{ return "Diktat wird geprüft" \}\s*if !mic\.bereit \{ return "Mikrofon startet …" \}/);
  const knopf = mikro.split('private func diktatStarten')[0];
  assert.match(knopf,/\.accessibilityHidden\(mic\.prueft\)/);
  assert.doesNotMatch(knopf,/\.disabled\([^\n]*mic\.prueft/,'Eine laufende Geste beim Prüfbeginn nicht abschalten');
});
test('Nur der unveränderte Entwurf darf mit einem erfolgreichen Ergebnis direkt gesendet werden',()=>{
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
