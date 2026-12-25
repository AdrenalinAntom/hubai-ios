import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Rechnet die echte KugelDrehung aus Hubai/Kugel.swift durch, ohne iPhone. Braucht swiftc oder das schon geladene Docker-Bild swift:6.0.
const kugel = readFileSync(new URL('../Hubai/Kugel.swift', import.meta.url), 'utf8');
const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const web = readFileSync(new URL('../../homeserver/hausmeister/neu-kugel.mjs', import.meta.url), 'utf8');
const geht = (b, a) => spawnSync(b, a, { stdio: 'ignore' }).status === 0;

test('Freies Drehen rechnet richtig: Stelle bleibt unter dem Finger, Schwung läuft aus, die Kugel richtet sich auf', { timeout: 600_000 }, (t) => {
  const a = kugel.indexOf('struct KugelDrehung {'), b = kugel.indexOf('\n}\n', a) + 3;
  assert.ok(a > 0 && b > a);
  const selbst = geht('swiftc', ['--version']), docker = !selbst && geht('docker', ['image', 'inspect', 'swift:6.0']);
  if (!selbst && !docker) return t.skip('Kein Swift-Übersetzer');
  const ordner = mkdtempSync(join(tmpdir(), 'kugel-'));
  try {
    writeFileSync(join(ordner, 'Drehung.swift'), 'import Foundation\n' + kugel.slice(a, b));
    copyFileSync(new URL('KugelDrehung/main.swift', import.meta.url), join(ordner, 'main.swift'));
    const bauen = 'swiftc -swift-version 5 -suppress-warnings *.swift -o /tmp/kugel-drehung && /tmp/kugel-drehung';
    const r = selbst ? spawnSync('sh', ['-c', bauen], { cwd: ordner, encoding: 'utf8' }) : spawnSync('docker', ['run', '--rm', '--network', 'none', '-v', ordner + ':/w:ro', '-w', '/w', 'swift:6.0', 'sh', '-c', bauen], { encoding: 'utf8' });
    const aus = r.stdout + r.stderr;
    assert.match(aus, /\d+ ok, 0 Fehler/, aus.slice(-4000));
    t.diagnostic(aus.trim().split('\n').at(-1));
  } finally { rmSync(ordner, { recursive: true, force: true }); }
});

test('iPhone und Web drehen mit denselben Zahlen', () => {
  assert.match(kugel, /griffweite = 60\.0/); assert.match(web, /Math\.max\(r\.width \/ 2, 60\)/);
  assert.match(kugel, /hoechstens = 25\.0/); assert.match(web, /w \* 25 \/ lauf/);
  assert.match(kugel, /still = 0\.08 /); assert.match(web, /performance\.now\(\) - g\.zeit > 80/);
  assert.match(kugel, /schwung \* exp\(-1\.1 \* dt\)/); assert.match(web, /Math\.exp\(-dt \* 1\.1\)/);
  assert.match(kugel, /exp\(-0\.35 \/ \(1 \+ t\) \* dt\)/); assert.match(web, /-dt \* \.35 \/ \(1 \+ lauf\)/);
  assert.match(kugel, /gegriffen \? 18 : gedrueckt \? 5 : 2\.2/); assert.match(web, /s\.hand \? 18 : druck \? 5 : 2\.2/);
});

test('Ziehen dreht nur: kein Tippen, kein Gespräch, kein Weiterschieben der Leiste', () => {
  assert.match(nativ, /band\.panGestureRecognizer\.require\(toFail: drehen\)/);
  assert.match(nativ, /case \.ended, \.cancelled, \.failed: kugelbild\.auslassen\(\)/, 'auch ein Abbruch lässt los');
  assert.match(nativ, /drehen\.isEnabled = neu && !still/, 'bei wenig Bewegung steht das feste Bild');
  assert.match(kugel, /\.onChange\(of: zieht\) \{ an in if !an \{ griff\.auslassen\(\) \} \}/);
  assert.match(kugel, /DragGesture\(minimumDistance: 9\)/);
});
