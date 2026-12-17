import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const code = swift.slice(swift.indexOf('static let alterVersand'), swift.indexOf('static func ohnePfade'));
const blase = swift.slice(swift.indexOf('private func duBlase('), swift.indexOf('private func zeitText('));

test('Die eigene Blase durchsucht den Nachrichtentext nicht nach beliebigen Bildpfaden', () => {
  assert.doesNotMatch(swift, /static let pfadMuster|static func duText\(/);
  assert.match(blase, /ChatText\.eigeneNachricht\(n\.text\)/);
  assert.doesNotMatch(blase, /ChatText\.mitBildern|ChatText\.duText/);
  assert.match(blase, /n\.anhaenge\.filter\(ChatText\.istMedium\)/);
  assert.match(blase, /n\.anhaenge\.filter \{ !ChatText\.istMedium/);
  assert.match(blase, /UIPasteboard\.general\.string = text/);
  assert.match(blase, /eingabe = text/);
  assert.match(blase, /AuswahlTextEintrag\(text: text\)/);
});

test('Nur eine vollständige alte Foto-Nachricht wird als Galerie gezeigt', () => {
  assert.match(code, /guard text\.hasPrefix\("Eingang\/"\)/);
  assert.match(code, /else if !p\.hasPrefix\("Eingang\/"\) \{ return \(text, \[\]\) \}/);
  assert.match(code, /lokal\(p\), ChatParser\.istBild\(p\), bilder\.count < 10 else \{ return \(text, \[\]\) \}/);
  assert.match(code, /guard lokal\(p\), istMedium\(p\) else \{ return \(text, \[\]\) \}/);
  assert.match(code, /controlCharacters/);
  assert.match(code, /\$0 == "\.\."/);
  assert.doesNotMatch(code, /trimmingCharacters|stringByReplacingMatches/);
});

// Das gemeinsame Teilschema der Swift-Regel in JS mit Beispielen prüfen.
// Das ersetzt keinen Test der Swift-Funktion auf dem Gerät.
test('Der alte Vorspann darf nur am Anfang stehen, der Rest bleibt zeichengetreu', () => {
  const pattern = code.match(/pattern: #"(.*?)"#/)?.[1];
  assert.ok(pattern);
  const vorspann = new RegExp(pattern, 'i');
  const beispiele = ['    let foto = `Bilder/Foto.jpg`;\n', '`Bilder/Foto.jpg`',
    '```\nEingang/Foto.jpg\n```', 'habe ich dir geschickt?', '`T.mp4` habe ich dir geschickt?'];
  for (const original of beispiele) {
    assert.equal(vorspann.test(original), false);
    const alt = '`Eingang/Ä📷.png` `Eingang/Foto.jpg` habe ich dir geschickt. ' + original;
    assert.equal(alt.replace(vorspann, ''), original);
  }
  assert.equal(vorspann.test('`Eingang/Foto.jpg` habe ich dir geschickt.'), true);
  assert.equal(vorspann.test('`bild.jpg` '.repeat(11)+'habe ich dir geschickt.'), false);
  assert.match(code, /ns\.substring\(from: NSMaxRange\(m\.range\)\)/);
});
