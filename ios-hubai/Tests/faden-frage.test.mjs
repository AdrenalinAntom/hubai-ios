import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');

test('Frage eines Threads beim Koordinator bleibt offen, bis hubai sie schließt', () => {
  assert.match(swift, /mitKennung: n\["id"\] is String, faden: n\["faden"\] as\? String\)/);
  const f = swift.slice(swift.indexOf('private func naechsteDu'), swift.indexOf('@ViewBuilder private func nachricht(_ n: ChatNachricht'));
  assert.match(f, /guard i \+ 1 < m\.nachrichten\.count, m\.nachrichten\[i\]\.faden != "offen" else \{ return nil \}/);
  assert.match(f, /first \{ \$0\.wer == "du" && \$0\.faden == nil \}\?\.text/, 'die Antwort an einen Thread beantwortet keine Frage des Koordinators');
});

test('Auch die noch nicht bestätigte Antwort an einen Thread schließt keine andere Frage', () => {
  const f = swift.slice(swift.indexOf('private func offeneBlasen'), swift.indexOf('private func blasenMischen'));
  assert.match(f, /nachrichten\.first \{ \$0\.id == frage \}\?\.faden \}[\s\S]*faden: faden\(\$0\.auftrag\.bezug\)\)/);
});
