import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { copyFileSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

// Führt das echte ChatModell aus, ohne iPhone und ohne Netz. Braucht swiftc oder das schon geladene Docker-Bild swift:6.0.
const lies = (p) => readFileSync(new URL(p, import.meta.url), 'utf8');
const ansage = lies('../Gemeinsam/Ansage.swift'), apps = lies('../Hubai/AppKarte.swift'), inhalt = lies('../Hubai/ChatInhalt.swift'), bausteine = lies('../Hubai/Bausteine.swift'), hauptchat = lies('../Hubai/HauptchatBereiche.swift'), geteiltes = lies('../Hubai/Geteiltes.swift');
const nativ = lies('../Hubai/Nativ.swift'), extras = lies('../Hubai/ChatExtras.swift') + nativ;
const teil = (s, kopf) => { const a = s.indexOf('\n' + kopf) + 1, b = s.indexOf('\n}\n', a) + 3; assert.ok(a > 0 && b > a, kopf); return s.slice(a, b); };
const modell = () => {
  const von = nativ.indexOf('    /// Kein Netz, oder Hubai startet gerade neu'), bis = nativ.indexOf('    /// Schutz je Sache', von); assert.ok(von > 0 && bis > von);
  return ['import Foundation\nimport CoreFoundation', ...['enum FrischeAntworten', 'enum ChatZeit', 'struct ChatNachricht:', 'struct Reaktion:', 'struct ThreadZeile', 'struct ProjektStand', 'struct SendeRueckgabe', 'struct SendeVorgang', 'struct HubaiTransport', 'struct ChatAbo', 'struct ChatSchritt',
    'extension Array where Element == ChatSchritt', 'struct ChatStand', 'enum ChatAktion', 'final class ChatModell'].map((k) => (/ChatModell/.test(k) ? '@MainActor\n' : '') + teil(nativ, k)),
  'extension HubaiAPI {\n' + nativ.slice(von, bis) + '}\n', '@MainActor extension Ansage {\n' + ansage.slice(ansage.indexOf('    static func neues('), ansage.lastIndexOf('}')) + '}\n',
  hauptchat.slice(hauptchat.indexOf('/// Der eine Stand in der Ecke'), hauptchat.indexOf('// MARK: - Farben')), teil(geteiltes, 'struct AnhangInfo'), teil(geteiltes, 'struct GeteilterInhalt'), teil(bausteine, 'struct Marken:'), teil(apps, 'struct EigeneApp:'), '@MainActor\n' + teil(apps, 'final class EigeneApps:'), 'enum FrageTeile {\n' + inhalt.match(/ {4}static func zerlegt[^]*?\n {4}\}\n/)[0] + '}\n', 'enum BildLader {\n' + inhalt.match(/ {4}static func endgueltig[^\n]+\n/)[0] + '}\n'].join('\n');
};
const geht = (b, a) => spawnSync(b, a, { stdio: 'ignore' }).status === 0;

test('ChatModell: Fehlerkarte, Nochmal, Ja und Nein bei Aussetzern', { timeout: 600_000 }, (t) => {
  const quelle = modell();
  const selbst = geht('swiftc', ['--version']), docker = !selbst && geht('docker', ['image', 'inspect', 'swift:6.0']);
  if (!selbst && !docker) return t.skip('Kein Swift-Übersetzer');
  const ordner = mkdtempSync(join(tmpdir(), 'chat-modell-'));
  try {
    writeFileSync(join(ordner, 'Modell.swift'), quelle);
    for (const [von, als] of [['ChatModell/Attrappen.swift', 'Attrappen.swift'], ['ChatModell/main.swift', 'main.swift'], ['../Gemeinsam/Sendestatus.swift', 'Sendestatus.swift']]) copyFileSync(new URL(von, import.meta.url), join(ordner, als));
    const bauen = 'swiftc -swift-version 5 -suppress-warnings *.swift -o /tmp/chat-modell && /tmp/chat-modell';
    const r = selbst ? spawnSync('sh', ['-c', bauen], { cwd: ordner, encoding: 'utf8' }) : spawnSync('docker', ['run', '--rm', '--network', 'none', '-v', ordner + ':/w:ro', '-w', '/w', 'swift:6.0', 'sh', '-c', bauen], { encoding: 'utf8' });
    const aus = r.stdout + r.stderr;
    const fehler = aus.split('\n').filter(zeile => zeile.startsWith('FEHLER')).join('\n');
    assert.match(aus, /\d+ ok, 0 Fehler/, fehler + '\n' + aus.slice(-4000)); assert.doesNotMatch(aus, /^FEHLER/m, aus);
    t.diagnostic(aus.trim().split('\n').at(-1));
  } finally { rmSync(ordner, { recursive: true, force: true }); }
});
