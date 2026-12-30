import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

test('Threadbogen endet an der Antwort und behält seine volle Tippfläche', () => {
  const lies=name=>readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8');
  const quelle=lies('Bausteine').split('struct ThreadBogen: View')[1].split('private struct Bogen: Shape')[0];
  const abstand=Number(lies('Nativ').match(/LazyVStack\(alignment: \.leading, spacing: umgebung\.neu \? (\d+) : 18\)/)[1]);
  assert.match(quelle,/HStack\(alignment: stil\.neu \? \.bottom : \.center/);
  assert.match(quelle,/offset\(y: stil\.neu \? 0 : 6\)/);
  assert.match(quelle,/frame\(minHeight: 44, alignment: stil\.neu \? \.bottom : \.center\)\.contentShape\(Rectangle\(\)\)/);
  assert.equal(Number(quelle.match(/padding\(\.bottom, stil\.neu \? (-\d+) : -14\)/)[1])+abstand,0);
  assert.match(quelle,/\.accessibilityAction \{ oeffnen\(\) \}/);
});

test('Nur die sichtbare aktive Threadzeile rückt näher an die Eingabe', () => {
  const swift=readFileSync(new URL('../Hubai/Nativ.swift',import.meta.url),'utf8');
  const zeile=swift.slice(swift.indexOf('private var projektArbeit:'),swift.indexOf('private func threadsOeffnen'));
  assert.match(zeile,/threadArbeit\(stand\.aktiveThreads, erster: erster\)\s+\.padding\(\.horizontal, 14\)\s+\.padding\(\.bottom, umgebung\.neu \? -4 : 0\)/);
  assert.match(zeile,/\.frame\(minHeight: 44\)/);
  assert.match(swift,/private var eingabeBereich:[\s\S]*?VStack\(alignment: \.leading, spacing: 8\)[\s\S]*?\n            projektArbeit\n/);
});

test('Über der Eingabe geht ein Thread direkt auf, mehrere sind einzeln auswählbar', () => {
  const swift=readFileSync(new URL('../Hubai/Nativ.swift',import.meta.url),'utf8');
  const zeile=swift.slice(swift.indexOf('private func threadArbeit('), swift.indexOf('private func threadsOeffnen'));
  assert.match(zeile,/let stand = m\.menueStand\s+return Group \{\s+if liste\.count == 1 \{\s+Button \{\s+guard menuePasst\(stand\), liste == m\.laufendeThreads\(am: Date\(\)\) else \{ return \}\s+threadsOeffnen\(liste, in: "ende"\)/);
  assert.match(zeile,/Menu \{\s+ForEach\(liste\) \{ t in\s+Button \{\s+guard menuePasst\(stand\), !umzugGesperrt, m\.laufendeThreads\(am: Date\(\)\)\.contains\(t\) else \{ return \}\s+threadsOeffnen\(\[t\], in: "ende"\)/);
  assert.match(zeile,/Text\(verbatim: t\.titel\.isEmpty \? "Thread" : t\.titel\)/);
  assert.match(zeile,/\.accessibilityHint\("Aktiven Thread öffnen"\)[^]*\.accessibilityHint\("Thread auswählen"\)[^]*\.disabled\(umzugGesperrt\)/);
  assert.equal(zeile.match(/label: \{ arbeitsTitel\(titel\) \}/g).length,2);
});

test('Auch beim aktiven Koordinator sind die Threadziele direkt erreichbar', () => {
  const s = readFileSync(new URL('../Hubai/Nativ.swift',import.meta.url),'utf8');
  const z = s.slice(s.indexOf('struct ProjektZiele: View'), s.indexOf('private var normaleSchritte:'));
  assert.match(z,/var aktiveZiele: some View[^]*let liste = aktiv\(zeit\.date\)[^]*liste\.count == 1[^]*oeffnen\(t\)[^]*liste\.count > 1[^]*Menu \{[^]*oeffnen\(t\)/);
  assert.match(z,/if offen \{\s+einzelheiten\s+if let ziele \{ ziele\.font[^\n]*\n\s*\} else if let ziele \{\s+ziele\.aktiveZiele\.font/);
});
