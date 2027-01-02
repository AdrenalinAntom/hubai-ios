// Messung doppelter Aufnahmen: Die App schickt zur Aufnahme nur die Anzahl der Buchstaben mit, nie den Text.
import test from 'node:test';
import assert from 'node:assert/strict';
import { block, lies } from './diktat-modell.mjs';
import { swiftLauf } from './uebersetzen.mjs';

const app = lies('Hubai/HubaiApp.swift'), nativ = lies('Hubai/Nativ.swift');
const proben = [['', 'nil'], ['?!', 'nil'], ['Heute 3 Äpfel!', '11'], ['Der rote Ball ist weg. Der rote Ball ist weg', '17,17'],
  ['Der Schrankohr ist noch der gleiche Der Schrank bei Ohr ist noch der gleiche', '30,33'], ['Der rote Ball ist weg und der Hund schläft', '34'], ['Ja ja ja ja', '8']];

test('Gezählt werden Buchstaben, je Hälfte bei gleichem Anfang', t => {
  const r = swiftLauf({ 'p.json': JSON.stringify(proben.map(p => p[0])), 'probe.swift': `import Foundation
${block(app, 'private struct DiktatAbschnitt')}
@main struct Lauf { static func main() throws {
 for s in try JSONDecoder().decode([String].self, from: Data(contentsOf: URL(fileURLWithPath: "p.json"))) { print(DiktatAbschnitt.buchstaben(s) ?? "nil") } } }` });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-3000));
  assert.deepEqual(r.aus.trim().split('\n'), proben.map(p => p[1]));
});
test('Mitgeschickt wird nur die Anzahl, nicht im Sprachmodus', () => {
  assert.match(app, /let buchstaben = !pauseBeendet && roh\.indices\.contains\(nr\) \? DiktatAbschnitt\.buchstaben\(roh\[nr\]\) : nil/);
  assert.match(nativ, /if let buchstaben \{ r\.setValue\(buchstaben, forHTTPHeaderField: "x-diktat-vorlaeufig"\) \}/);
});
