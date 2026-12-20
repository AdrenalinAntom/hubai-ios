import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const kopf = swift.slice(swift.indexOf('// MARK: Kopf (H2)'), swift.indexOf('// MARK: Neuer Chat (H2)'));
const auswahl = kopf.slice(kopf.indexOf('private var kopfAuswahl:'), kopf.indexOf('private func rundKnopf'));
const namen = [...kopf.split('private var kiName:')[0].matchAll(/\("[^"]+", "([^"]+)"/g)].map(m => m[1]);

test('Neuer Kopf zeigt die aktuelle Auswahl und spricht den vollen Namen', () => {
  assert.deepEqual(namen, ['Automatisch', 'Claude', 'ChatGPT', 'Gemini']);
  assert.match(kopf, /first \{ \$0\.0 == m\.ki \}/);
  assert.match(kopf, /if umgebung\.neu \{\s*kopfAuswahl\s*\} else \{\s*HStack\(spacing: 7\)/);
  assert.match(auswahl, /let name = kopfName/);
  assert.match(kopf, /return m\.projekt\?\.name \?\? "Hubai"/);
  assert.match(auswahl, /Text\(name\).*subheadline.*lineLimit\(2\)/);
  assert.match(auswahl, /Text\(kiName\).*font\(\.caption\).*lineLimit\(nil\)/);
  assert.match(auswahl, /accessibilityLabel.*\\\(name\).*KI auswählen.*\\\(kopfDetails\).*Chatmenü/);
  assert.ok(auswahl.includes('.accessibilityValue(Text(kiName))'));
  assert.doesNotMatch(auswahl, /minimumScaleFactor|dynamicTypeSize|truncationMode/);
  assert.match(auswahl, /frame\(minHeight: 44\)\s*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.equal(kopf.match(/frame\(width: 44, height: 44\)/g)?.length, 2);
});

test('Chatname nur einmal im neuen Kopf, ursprüngliche Schreibweise und Projekt bleiben zugänglich', () => {
  const inhalt = swift.slice(swift.indexOf('private var chatInhalt:'), swift.indexOf('// MARK: Kopf (H2)'));
  assert.doesNotMatch(inhalt, /Text\(m\.titel\)|largeTitle/);
  assert.match(kopf, /if !m\.istNeu && !m\.titel\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \{ return m\.titel \}/);
  assert.ok(kopf.includes('return "\\(kopfName)\\nProjekt: \\(projekt)"'));
  assert.match(auswahl, /projekt != name[\s\S]*Text\(projekt\)[\s\S]*Text\(kiName\).*layoutPriority\(1\)/);
  assert.match(auswahl, /accessibilityAddTraits\(\.isHeader\)/);
  const details = kopf.slice(kopf.indexOf('if !m.istNeu {')).split(/Button\s*\{\s*guard menuePasst\(stand\)/)[0];
  assert.match(details, /if umgebung\.neu \{\s*Button \{\s*guard chatID == m\.id, !m\.istNeu else \{ return \}\s*auswahlText = AuswahlTextEintrag\(text: kopfDetails\)/);
  assert.doesNotMatch(details, /senden|wechseln|eingabe|fokus|umbenennen/);
  assert.ok(kopf.includes('m.projekt?.name ?? (umgebung.neu || m.istNeu || m.titel.isEmpty ? "Hubai" : m.titel)'));
});

test('Zentriert, kompakt, eigene Zeile – jeweils dieselben Tasten', () => {
  const layout = kopf.slice(kopf.indexOf('ViewThatFits(in: .horizontal)'), kopf.indexOf('HStack(spacing: 10)')).replace(/\s+/g, ' ');
  const mitte = 'HStack(spacing: 8) { links menue.fixedSize(horizontal: true, vertical: false).frame(maxWidth: .infinity) neu';
  const flexibel = 'HStack(spacing: 8) { links menue.frame(minWidth: kopfMinimum, idealWidth: kopfMinimum, maxWidth: .infinity) neu }';
  assert.match(swift, /@ScaledMetric\(relativeTo: \.caption\) private var kopfMinimum: CGFloat = 135/);
  assert.ok(layout.includes(mitte + '.frame(width: 96, alignment: .trailing) } ' + mitte + ' } ' + flexibel + ' VStack(spacing: 4) { HStack(spacing: 8) { links Spacer(minLength: 0) neu } menue }'));
  assert.match(kopf, /let links = HStack\(spacing: 8\).*?"Zurück".*?chats\s*\}/s);
  assert.match(kopf, /\.padding\(\.horizontal, 14\)/);
  assert.match(auswahl, /HStack\(spacing: 4\).*?padding\(\.horizontal, 8\)/s);
});

// Synthetische Textbreiten in pt, keine Messung von SwiftUI oder SF Symbols.
test('Platz für kurze und lange Namen bei normaler und großer Schrift', () => {
  const faelle = new Set();
  for (const breite of [320, 375, 390, 393, 430]) for (const faktor of [1, 1.5, 2, 3]) {
    for (const name of ['Hubai', 'Ein sehr langes Projekt mit vielen verschiedenen Aufgaben']) for (const ki of namen) {
      const innen = breite - 2 * 14;
      const links = 44 * 2 + 8;
      const text = Math.max(name.length * 8, ki.length * 7) * faktor;
      const zusatz = 2 * 8 + 4 + 12 * faktor;
      const mittig = innen - 2 * (links + 8);
      const kompakt = innen - links - 44 - 2 * 8;
      const flexibel = text + zusatz > kompakt && 135 * faktor <= kompakt;
      const platz = text + zusatz <= mittig ? mittig : text + zusatz <= kompakt || flexibel ? kompakt : innen;
      faelle.add(flexibel ? 'flexibel' : platz === mittig ? 'mittig' : platz === kompakt ? 'kompakt' : 'unten');
      if (breite === 393 && name !== 'Hubai') {
        assert.equal(flexibel, faktor <= 1.5);
        assert.equal(platz, faktor <= 1.5 ? 209 : innen);
      }
      assert.ok(platz - zusatz >= ki.length * 7 * faktor);
      if (breite === 320 && faktor === 1 && name === 'Hubai' && ki === 'Automatisch') {
        assert.equal(platz - zusatz, 104);
      }
    }
  }
  assert.equal(faelle.size, 4);
});
