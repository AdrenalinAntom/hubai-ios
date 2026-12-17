import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const chat = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');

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
