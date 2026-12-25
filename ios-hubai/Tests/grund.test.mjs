// Eine Quelle für alle Farben: Web, Laptop und iPhone zeigen dasselbe Hell und Dunkel (Antonius 25.12.).
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const grund = readFileSync(new URL('../Gemeinsam/Grund.swift', import.meta.url), 'utf8');
const design = readFileSync(new URL('../../homeserver/hausmeister/design.mjs', import.meta.url), 'utf8');

test('Die festen Farben der App sind dieselben wie GRUND im Web', () => {
  const web = (stil) => { const a = design.indexOf(`  ${stil}: {`, design.indexOf('export const GRUND')); return Object.fromEntries([...design.slice(a, design.indexOf('},', a)).matchAll(/(\w+): '(#\w+)'/g)].map((m) => [m[1], m[2].toUpperCase()])); };
  const hell = web('hell'), dunkel = web('dunkel'), namen = grund.match(/enum Grund[^\n]*\n\s+case ([^\n]+)/)[1].split(', ');
  assert.ok(namen.length >= 17);
  for (const n of namen) {
    const [, h, d] = grund.match(new RegExp(`case \\.${n}: return (?:hell \\? "(#\\w+)" : )?"(#\\w+)"`)) || assert.fail(n);
    assert.deepEqual([h || d, d], [hell[n], dunkel[n]], n);
  }
});
