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
test('Diktat erhält den bisherigen Entwurf in beiden Ansichten, auch bei Teilmeldungen',()=>{
  assert.match(mikro,/micVorher = eingabe\n/);
  assert.match(swift,/if !umgebung\.neu && mic\.hoert \{ eingabe = mitDiktat\(t, nach: micVorher\)/);
  assert.match(mikro,/eingabe = mitDiktat\(text, nach: eingabe\)/);
  assert.match(mikro,/eingabe = mitDiktat\(text, nach: micVorher\)/);
  assert.doesNotMatch(mikro,/let diktat = text\.trimming|micVorher = eingabe\.trimming/);
});
test('Stopp und Fehler senden keinen Entwurf, der Sendepfeil erfordert erkannten Text',()=>{
  assert.match(mikro,/let hatText = !text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty/);
  assert.match(mikro,/guard fehler == nil, hatText else \{[\s\S]*?return\s+\}[\s\S]*?if direkt \{ abschicken\(sprache: true\)/);
  assert.match(mikro,/if mic\.sendenNachStopp, fehler == nil, hatText \{ abschicken\(sprache: true\) \}/);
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
