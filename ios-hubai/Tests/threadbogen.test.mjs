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
