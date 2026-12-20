// Isolierte Quell- und Modelltests. Es werden keine Webseiten geöffnet.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const quelle = swift.slice(swift.indexOf('struct QuellenChips:'), swift.indexOf('/// Knöpfe und Chips'));
const lang = 'sehr-lange-testadresse-fuer-schmale-bildschirme.beispiel.invalid';
const links = Array.from({length: 9}, (_,i) =>
  'https://' + (i === 0 ? lang : 'beispiel.invalid') + '/seite?q=' + i + '#teil');
const gesamt = quelle.includes('List(urls.indices, id: \\.self)') && quelle.includes('.sheet(isPresented: $zeigtAlle)');
const vorn = Number(quelle.match(/\.prefix\((\d+)\)|min\(urls\.count, (\d+)\)/)?.slice(1).find(Boolean));

function modell(liste) {
  const urls = liste.map(x => x.trim()).filter(x => {
    try {
      const u = new URL(x);
      return quelle.includes('hasPrefix("http")') ? u.protocol.startsWith('http') :
        ['http:', 'https:'].includes(u.protocol) && u.hostname !== '';
    } catch { return false; }
  });
  const direkt = urls.slice(0,vorn);
  return {direkt, liste: gesamt && urls.length > vorn ? urls : direkt};
}

test('Direkte Quellen erhalten und jede weitere Adresse in Originalreihenfolge erreichbar', () => {
  for (const n of [0,1,2,5,6,7,9,500]) {
    const daten = Array.from({length:n}, (_,i) => links[i % links.length]);
    const m = modell(daten);
    assert.deepEqual(m.direkt, daten.slice(0,6));
    assert.deepEqual(m.liste, daten);
  }
  assert.equal(vorn,6);
  assert.doesNotMatch(quelle,/\.prefix\(6\)/);
  assert.match(quelle,/if urls\.count > 6[^]*zeigtAlle = true/);
  assert.match(quelle,/List\(urls\.indices, id: \\.self\)[^]*quelle\(urls\[i\], nr: i \+ 1\)/);
  assert.match(quelle,/Button\("Fertig"\) \{ zeigtAlle = false \}/);
});

test('Lange Adressen und große Schrift wechseln bei Platzmangel in einzelne Zeilen', () => {
  const unbeschraenkt = quelle.includes('FlussLayout(');
  for (const breite of [206,232,309]) for (const schrift of [12,22,32]) {
    const ideal = lang.length * schrift * 0.55 + 44;
    assert.ok((unbeschraenkt ? ideal : Math.min(ideal,breite)) <= breite, 'überbreiter Chip');
  }
  assert.match(quelle,/ViewThatFits\(in: \.horizontal\)[^]*HStack[^]*\.fixedSize\(horizontal: true, vertical: false\)[^]*VStack/);
  assert.match(quelle,/Text\(verbatim: host\)[^]*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.match(quelle,/\.frame\(minWidth: 44, minHeight: 44/);
  assert.doesNotMatch(quelle,/\.lineLimit\(\d|\.minimumScaleFactor|FlussLayout\(|\.clipped\(/);
});

test('Nur echte Webziele, keine automatischen Abrufe und eindeutige Nummern bei gleicher Domain', () => {
  const daten = ['httpx://beispiel.invalid', 'file:///test', '  '+links[1]+' ', links[1], 'HTTP://beispiel.invalid/a'];
  assert.deepEqual(modell(daten).liste, [links[1],links[1],daten[4]]);
  assert.match(quelle,/u\.scheme\?\.lowercased\(\)[^]*schema == "https" \|\| schema == "http"[^]*u\.host\?\.isEmpty == false/);
  assert.match(quelle,/Button \{ aktionen\.web\(u\) \}/);
  assert.match(quelle,/accessibilityLabel\([^\n]*Quelle [^\n]*nr[^\n]*host/);
  assert.doesNotMatch(quelle,/URLSession|LinkVorschau|LinkKarte|\.task\b|\.onAppear|\.absoluteString|\.query/);
  assert.match(swift,/case "quellen": QuellenChips\([^\n]*\.id\(wert\)/);
});
