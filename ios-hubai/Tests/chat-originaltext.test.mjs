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
