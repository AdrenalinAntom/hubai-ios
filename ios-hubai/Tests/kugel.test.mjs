import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { kugelLaden } from '../../homeserver/hausmeister/neu-kugel.mjs';

const swift = readFileSync(new URL('../Hubai/Kugel.swift', import.meta.url), 'utf8');
const metall = swift.match(/static let zeichnung = """\n([\s\S]*?)\n"""/)[1];
const web = kugelLaden.toString().match(/const ZEICHNUNG = `([\s\S]*?)`;/)[1];

test('iPhone und Web zeichnen dieselbe Kugel', () => {
  const kern = t => t.slice(t.indexOf('float zufall')).replace(/\/\/.*/g, '');
  const zahlen = t => [...kern(t).matchAll(/(?<![\w.])\d*\.\d+|(?<![\w.])\d+\.\d*/g)].map(m => Number(m[0]));
  assert.ok(zahlen(web).length > 150);
  assert.deepEqual(zahlen(metall), zahlen(web));
  const befehle = t => [...kern(t).matchAll(/\b(mix|smoothstep|fleck|band|kreisen|baender|drehen|normalize|dot|step|pow|exp)\(/g)].map(m => m[1]);
  assert.deepEqual(befehle(metall), befehle(web));
});

test('Die Kugel steht still, wenn Bewegung unerwünscht oder nicht sichtbar ist', () => {
  const abgleich = swift.slice(swift.indexOf('private func abgleichen()'), swift.indexOf('private func zeigen('));
  for (const teil of ['gewollt', 'window != nil', 'KugelMaler.geteilt.bereit', '!UIAccessibility.isReduceMotionEnabled', 'applicationState != .background'])
    assert.ok(abgleich.includes(teil), teil);
  assert.match(abgleich, /!= \.background\s+&& KugelMaler\.geteilt\.bereit/, 'im Hintergrund wird nichts übersetzt');
  assert.match(abgleich, /takt\?\.invalidate\(\)\s*takt = nil\s*drehung = KugelDrehung\(\)\s*zeigen\(bewegt: false\)/);
  assert.match(swift, /KugelBild\(zustand: zustand, bewegt: !ohneAnimation, griff: griff\)/);
  assert.match(swift, /ohneAnimation: Bool \{ systemRuhe \|\| wenigBewegung \}/);
});

test('Die Kugel in der Leiste trägt selbst kein transform und nimmt keine Berührung an', () => {
  const ansicht = swift.slice(swift.indexOf('final class KugelView'), swift.indexOf('// MARK: - SwiftUI'));
  assert.doesNotMatch(ansicht.replace(/\/\/.*/g, ''), /transform|CABasicAnimation/);
  assert.ok(ansicht.includes('isUserInteractionEnabled = false'));
  // Im Sprachmodus muss Antippen trotzdem ankommen.
  assert.ok(swift.includes('.overlay(Color.clear.contentShape(Circle()))'));
});

test('Verdeckt oder weggescrollt zeichnet die Kugel nicht, und Fehlschläge halten die App nicht auf', () => {
  const schritt = swift.slice(swift.indexOf('private var zuSehen'), swift.indexOf('private func malen('));
  assert.match(schritt, /fenster\.bounds\.intersects\(convert\(bounds, to: fenster\)\)[\s\S]*?return verdeckt\?\(\) != true/);
  assert.match(schritt, /func schritt\(_ uhr: CADisplayLink\) \{\s+guard zuSehen else \{\s+zuletzt = 0\s+takten\(uhr, 8\)[^\n]*\s+return\s+\}/);
  assert.match(schritt, /fehlschlaege = CACurrentMediaTime\(\) - vorher > 0\.3 \? 3 : fehlschlaege \+ 1\s+if fehlschlaege >= 3 \{ abgleichen\(\) \}/);
  assert.match(swift, /&& fehlschlaege < 3\s/);
  assert.match(swift, /selector\(neuVersuchen\), name: UIApplication\.didBecomeActiveNotification/);
  const app = readFileSync(new URL('../Hubai/HubaiApp.swift', import.meta.url), 'utf8');
  assert.match(app, /leiste\.verdeckt = \{ \[weak self\] in\s+guard let oben = self\?\.presentedViewController, oben is ChatController \|\| oben is KugelGespräch \|\| oben is StartUniversum else \{ return false \}\s+return !oben\.isBeingPresented && !oben\.isBeingDismissed/);
});

test('Das feste Bild weicht erst, wenn die Grafikkarte drei Bilder wirklich fertig hat', () => {
  assert.match(swift, /if ergebnis\.status == \.completed \{ DispatchQueue\.main\.async\(execute: gezeichnet\) \}/);
  assert.match(swift, /func gezeichnet\(\) \{\s+guard takt != nil, gemalt < 3 else \{ return \}\s+gemalt \+= 1\s+zeigen\(bewegt: true\)/);
  assert.match(swift, /bild\.isHidden = bewegt && gemalt > 2/);
  assert.equal(swift.match(/gemalt \+= 1/g).length, 1);
});
