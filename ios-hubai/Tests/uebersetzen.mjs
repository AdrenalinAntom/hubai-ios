// Führt Swift ohne iPhone aus: mit swiftc oder dem schon geladenen Docker-Bild swift:6.0. null, wenn beides fehlt.
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const geht = (b, a) => spawnSync(b, a, { stdio: 'ignore' }).status === 0;
export function swiftLauf(dateien) {
  const selbst = geht('swiftc', ['--version']);
  if (!selbst && !geht('docker', ['image', 'inspect', 'swift:6.0'])) return null;
  const ordner = mkdtempSync(join(tmpdir(), 'hubai-swift-'));
  try {
    for (const [name, text] of Object.entries(dateien)) writeFileSync(join(ordner, name), text);
    const bauen = 'aus=$(mktemp -d) && swiftc -swift-version 5 -suppress-warnings -parse-as-library *.swift -o "$aus/lauf" && "$aus/lauf"; e=$?; rm -rf "$aus"; exit $e';
    const r = selbst ? spawnSync('sh', ['-c', bauen], { cwd: ordner, encoding: 'utf8' })
      : spawnSync('docker', ['run', '--rm', '--network', 'none', '-v', ordner + ':/w:ro', '-w', '/w', 'swift:6.0', 'sh', '-c', bauen], { encoding: 'utf8' });
    return { code: r.status, aus: r.stdout + r.stderr };
  } finally { rmSync(ordner, { recursive: true, force: true }); }
}
