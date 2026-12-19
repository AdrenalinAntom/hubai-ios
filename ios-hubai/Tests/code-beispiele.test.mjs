import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const chat = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');

test('JSON ohne Codezaun beim Kopieren und Auswählen original erhalten',()=>{
  const json=' \r\n'+JSON.stringify({name:'**Probe**',code:'__wert__ | y',zeile:'    x\n\t🟢'},null,2)+'  \r\n';
  const liste=JSON.stringify(['__init__','**fett**','A | B','  🟢  '.repeat(210)],null,2)+'\n';
  const start=chat.indexOf('static func kopiertext(');
  assert.ok(start>=0);
  const kopie=chat.slice(start,chat.indexOf('static func klartext(',start));
  assert.match(kopie,/karten\.firstMatch/);
  assert.match(kopie,/ChatText\.antwortMedien\(t, neu: true\)\.1\.isEmpty/);
  assert.match(kopie,/!t\.contains\("\]\("\)/);
  assert.match(kopie,/JSONSerialization\.jsonObject\(with: Data\(t.utf8\)\)/);
  assert.match(kopie,/return klartext\(t\)[\s\S]*return t\s*\}/);
  assert.equal((nativ.match(/UIPasteboard\.general\.string = ChatParser\.kopiertext\(n\.text\)/g)||[]).length,2);
  assert.equal((nativ.match(/AuswahlTextEintrag\(text: ChatParser\.kopiertext\(n\.text\)\)/g)||[]).length,2);
  assert.match(chat,/ganz: \{ ChatParser\.kopiertext\(text\) \}/);
  for(const s of [json,liste]){
    const alt=s.replace(/\*\*|__/g,'').replaceAll('|',' ').trim();
    assert.notDeepEqual(JSON.parse(alt),JSON.parse(s));
  }
});

// Das gemeinsame Teilschema der Swift-Ausdrücke mit synthetischen Nachrichten testen.
// SwiftUI und die Ausführung des Swift-Codes müssen getrennt geprüft werden.
const zaun = new RegExp(nativ.match(/static let technikZaun = try! NSRegularExpression\(pattern: "(.*?)", options/)[1]
  .replaceAll('\\\\', '\\').replaceAll('\\z', '(?![\\s\\S])'), 'gms');

test('Die Codegrenzen schließen echte Karten und Bildpfade außerhalb nicht ein', () => {
  assert.deepEqual([...'\`\`\`[[frage:Beispiel?|A|B]]\`\`\`\n[[frage:Echt?|A|B]]'.matchAll(zaun)], []);
  const beispiel = '    [[frage:Test?|A|B]]\nEingang/bild.png\n[[zahlung:Beispiel]]\n[[vorschlaege:A|B]]';
  for (const [auf,zu] of [['```md','```'], ['~~~','~~~~'], ['````md\n```','```\n````']]) {
    const code = auf + '\n' + beispiel + '\n' + zu;
    const t = '🧑‍💻\n' + code + '\n[[frage:Echt?|A|B]]\nEingang/bild.png';
    const mitErklaerung = 'Blöcke beginnen mit ```\nBeispiel:\n' + code + '\n[[frage:Echt?|A|B]]';
    assert.deepEqual([...mitErklaerung.matchAll(zaun)].map(m=>m[0]), [code]);
    assert.deepEqual([...t.matchAll(zaun)].map(m=>m[0]), [code]);
    assert.deepEqual([...(auf+'\n'+beispiel).matchAll(zaun)].map(m=>m[0]), [auf+'\n'+beispiel]);
  }
});

test('Als Inline-Code zitierte Karten werden erkannt, Werkzeugpfade bleiben nutzbar', () => {
  const re = new RegExp(chat.match(/static let inlineCode = try! NSRegularExpression\(pattern: #"(.*?)"#/)[1], 'g');
  const t = '`[[frage:A?|Ja|Nein]]` und ``[[bild:Demo.png]]`` und `Bilder/Foto.jpg`';
  assert.deepEqual([...t.matchAll(re)].filter(m=>m[2].includes('[[')).map(m=>m[2]), ['[[frage:A?|Ja|Nein]]', '[[bild:Demo.png]]']);
});

test('Darstellung, Klartext, Vorschläge und Medien nutzen dieselben geschützten Abschnitte', () => {
  assert.match(chat,/for m in ChatText\.technikZaun\.matches/);
  assert.match(chat,/let teile = codeTeile\(t\)[\s\S]*?\$0\.code \? \$0\.text : prosaKlartext/);
  assert.match(chat,/func vorschlaege\(_ roh: String\)[\s\S]*?codeTeile\(roh\)\.map/);
  assert.match(chat,/var frageNr = 0\s+for teil in codeTeile\(roh\)[\s\S]*?aus\.append\(beispiel\(teil\.text\)\)[\s\S]*?frageNr: &frageNr/);
  assert.match(nativ,/let \(text, extra\) = ChatText\.antwortMedien\(n\.text, neu: umgebung\.neu\)/);
  assert.match(nativ,/guard !teil\.code, neu else \{ return teil\.text \}/);
  assert.match(nativ,/teile\[\$0\]\.code \? texte\[\$0\] : ohnePfade/);
});

// Den Swift-Mustertext auslesen und die Trennung von Code und Prosa mit
// denselben UTF-16-Grenzen prüfen. Kein Ersatz für die Geräteabnahme.
test('Klartext behält Befehle mit Pipes, Potenzen und doppelten Unterstrichen',()=>{
  const kopie=chat.slice(chat.indexOf('private static func prosaKlartext'),chat.indexOf('static func bloecke'));
  assert.match(kopie,/klartextSpanne\.matches\(in: s,/);
  assert.match(kopie,/if m\.range\(at: 2\)\.location != NSNotFound/);
  assert.match(kopie,/aus \+= quelle\.substring\(with: m\.range\(at: 2\)\)/);
  assert.match(kopie,/pos = NSMaxRange\(m\.range\)/);
  assert.match(kopie,/aus \+= ohneAuszeichnung\(quelle\.substring\(from: pos\)\)/);
  const inline=new RegExp(chat.match(/static let inlineCode = try! NSRegularExpression\(pattern: #"(.*?)"#/)[1]+
    chat.match(/static let klartextSpanne = try! NSRegularExpression\(pattern: inlineCode\.pattern \+ #"(.*?)"#/)[1],'g');
  const befehl='  cat datei | sort | uniq  ';
  const code='x__wert = 2 ** 3 ** 4 + liste[i](x)';
  const text='🟢 **Probe** `'+befehl+'` und ``'+code+'`` | [Ende](https://example.invalid)';
  const ohne=t=>t.replace(/\*\*|__|`/g,'').replaceAll('|',' ');
  let aus='',pos=0;
  for(const m of text.matchAll(inline)){
    aus+=ohne(text.slice(pos,m.index))+(m[2]??ohne(m[3]));
    pos=m.index+m[0].length;
  }
  assert.equal(aus+ohne(text.slice(pos)),'🟢 Probe '+befehl+' und '+code+'   Ende');
  assert.notEqual(ohne(text),'🟢 Probe '+befehl+' und '+code+'   Ende');
});
