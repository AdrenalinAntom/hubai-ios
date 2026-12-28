// Quellprüfungen und Rechenmodell für Seitenleiste und Sprachmodus. Kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatExtras.swift', import.meta.url), 'utf8');
const [oben, sprache] = swift.split('// MARK: - Sprachmodus (H4)');
const seite = oben.slice(oben.indexOf('struct ChatSeitenleiste:'));
const teil = name => sprache.split('private struct ' + name + ': View {')[1].split('\n}')[0];
const linear = x => x <= 0.04045 ? x / 12.92 : ((x + 0.055) / 1.055) ** 2.4;
const helligkeit = ([r, g, b]) => 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
const kontrast = (a, b) => (Math.max(helligkeit(a), helligkeit(b)) + 0.05) / (Math.min(helligkeit(a), helligkeit(b)) + 0.05);
const mischen = (grund, farbe, deckung) => grund.map((g, i) => g * (1 - deckung) + farbe[i] * deckung);
const hex = h => h.match(/[\dA-Fa-f]{2}/g).map(s => parseInt(s, 16) / 255);

test('Nur beim Öffnen gleiten höchstens acht Zeilen herein, nicht bei Suche, Scrollen oder Aktualisierung', () => {
  const gleitend = seite.split('func gleitend<')[1].split('\n    }')[0];
  assert.match(gleitend, /\.auftritt\(min\(nr, 7\), aktiv: !aufgetreten, ruhig: stil\.wenigBewegung\)/);
  assert.match(seite, /\.task \{\s+if threads == nil \{ await liste\.laden\(\) \}[^}]*Task\.sleep\(nanoseconds: 700_000_000\)\s+aufgetreten = true/);
  assert.match(seite, /\.onChange\(of: suchlauf\) \{ _ in aufgetreten = true \}/);
  assert.doesNotMatch(seite, /aufgetreten = false\s*\}/);
  assert.equal(seite.match(/gleitend\(/g).length, 4, 'Bereichsthreads, Threads, Projekte, Chats');
});

test('Was läuft, trägt eine kleine pulsierende Kugel am Eintrag, keinen eigenen Bereich', () => {
  const bausteine = readFileSync(new URL('../Hubai/Bausteine.swift', import.meta.url), 'utf8');
  assert.match(bausteine, /if marken\.laeuft \{ PulsKugel\(wenigBewegung: stil\.wenigBewegung\)\.transition\(\.opacity\) \}/);
  assert.match(seite, /marken\.laeuft = laeuft\(c\) && marken\.frage == 0/, 'wartet sie auf ihn, steht dort die gelbe Zahl statt der Kugel');
  assert.match(seite, /if !neu \{ await liste\.laeufeBeobachten/, 'die Läufe holt nur noch die alte Ansicht einzeln');
});

test('Tipp auf den offenen Reiter springt weiter, auch hinter „Mehr anzeigen“ und aus der Suche heraus', () => {
  const bausteine = readFileSync(new URL('../Hubai/Bausteine.swift', import.meta.url), 'utf8');
  assert.match(bausteine, /guard !an else \{ nochmal\?\(\); return \}/);
  assert.match(seite, /projekteMarken: liste\.projekteMarken, stil: stil\) \{ weiterSpringen\(\) \}/);
  const sprung = seite.split('private func weiterSpringen() {')[1].split('\n    }')[0];
  assert.match(sprung, /if !liste\.suchtext\.isEmpty \{ liste\.suchen\(""\) \}/);
  assert.match(sprung, /let platz = projekte \? auswahl\.zeigen\(alle\[i\]\.id, in: liste\.projektGruppen\) \?\? i : i\s+let bis = \(platz \/ 50 \+ 1\) \* 50\s*if projekte \{ projektAnzahl = max\(projektAnzahl, bis\) \} else \{ chatAnzahl = max\(chatAnzahl, bis\) \}/);
  assert.match(sprung, /liste\.geordnet\.map \{ \(\$0\.id, \$0\.titel, marken\(\$0\)\) \}/, 'dieselbe Zahl wie in der Zeile, der offene Chat zählt nur mit Frage');
  assert.match(seite, /leser\.scrollTo\(s\.ziel \?\? "listenanfang", anchor: s\.ziel == nil \? \.top : \.center\)/);
  assert.match(seite, /\.task\(id: sprung\) \{[^}]*2_000_000_000\)\s*if !Task\.isCancelled, gemeint != nil \{ gemeint = nil \}/);
  assert.doesNotMatch(readFileSync(new URL('../Hubai/Geteiltes.swift', import.meta.url), 'utf8'), /weiterSpringen|nochmal:/, 'beim Teilen stehen keine Zahlen');
});

test('Die bisherige Liste behält Farben, Großbuchstaben, Punkte und Knopfstil', () => {
  assert.match(oben, /if neu \{ buttonStyle\(DruckStil\([^\n]*\n\s*else if zeile \{ buttonStyle\(\.plain\) \}\n\s*else \{ self \}/);
  assert.match(seite, /Text\(t\.uppercased\(with: Locale\(identifier: "de_DE"\)\)\)/);
  assert.match(seite, /if laeuft \{ Circle\(\)\.fill\(Color\.green\)/);
  assert.match(seite, /Circle\(\)\.fill\(l\.stand\.wartend \? Color\.orange : Color\.green\)/);
  assert.match(seite, /private func aktion\([^\n]*\n[^\n]*\n[^\n]*\n\s*Image\(systemName: s\)[^\n]*foregroundColor\(farbe\)/);
  assert.match(seite, /if !neu \{ fusszeile \}/);
});

test('Wellen: ein Taktgeber, keiner bei Stille, Denken, stumm, reduzierter Bewegung oder im Hintergrund', () => {
  assert.equal(sprache.match(/TimelineView\(/g).length, 1);
  const wellen = teil('Wellenringe');
  assert.match(wellen, /if takt && !still \{\s*TimelineView\(/);
  assert.match(wellen, /if still \{ return 0 \}\s*switch zustand \{\s*case \.spricht: return [\d.]+\s*case \.hoert: return pegel < 0\.08 \? 0 : [^\n]*\s*default: return 0/);
  assert.match(wellen, /guard ziel == 0, takt else \{ return \}[^]*Task\.sleep[^]*guard !Task\.isCancelled else \{ return \}\s*takt = false/);
  assert.match(wellen, /\.allowsHitTesting\(false\)\s*\.accessibilityHidden\(true\)/);
  assert.doesNotMatch(wellen, /\.blur\(|\.shadow\(|\.padding\(/);
  // Als Hintergrund der Kugel nehmen die Ringe keinen Platz ein
  assert.match(sprache, /\.background \{\s*if m\.neuesAussehen \{\s*Wellenringe\([^\n]*still: ruhe \|\| phase != \.active\)/);
  assert.match(sprache, /var ruhe: Bool \{ wenigerBewegung \|\| stil\.wenigBewegung \}/);
});

test('Ringe erscheinen am Rand der Kugel und verschwinden außen ohne Sprung', () => {
  const wellen = teil('Wellenringe');
  assert.match(wellen, /\.scaleEffect\(innen \+ \(1 - innen\) \* CGFloat\(weg\)\)\s*\.opacity\(\(1 - weg\) \* min\(1, weg \* 5\)\)/);
  const weite = Number(wellen.match(/weite: CGFloat = ([\d.]+)/)[1]);
  const deckung = weg => (1 - weg) * Math.min(1, weg * 5);
  assert.equal(deckung(0), 0);
  assert.equal(deckung(1), 0);
  // Auf niedrigen Displays (Kugel 96) und normal (190) bleiben die Ringe schmaler als das schmalste iPhone
  for (const kugel of [96, 190]) assert.ok(kugel * weite <= 320);
});

test('Live-Gespräch: ruhiger dunkler Grund wie überall, Schrift darauf lesbar', () => {
  assert.doesNotMatch(sprache, /Sprachschein/);
  assert.match(sprache, /if m\.neuesAussehen \{\s+Grund\.bg\.farbe\(hell: false\)\.ignoresSafeArea\(\)/);
  const farben = [...sprache.split('enum SprachFarbe')[1].split('\n}')[0].matchAll(/Color\(red: ([\d.]+) \/ 255, green: ([\d.]+) \/ 255, blue: ([\d.]+)( \/ 255)?\)/g)]
    .map(f => [f[1] / 255, f[2] / 255, f[4] ? f[3] / 255 : +f[3]]);
  assert.deepEqual(farben, ['32B4FF', '535DF9', '8448FF'].map(hex));
  const grund = hex('#191919');
  for (const deckung of [0.86, 0.7]) assert.ok(kontrast(mischen(grund, [1, 1, 1], deckung), grund) >= 4.5, String(deckung));
});

test('Zustandstext blendet bei fester Höhe über, VoiceOver liest ihn weiter vollständig', () => {
  const text = teil('Zustandstext');
  assert.match(text, /\.lineLimit\(schriftgrad\.isAccessibilitySize \? 4 : 2, reservesSpace: true\)/);
  assert.match(text, /\.id\(text\)\s*\.transition\(\.opacity\)/);
  assert.match(text, /\.accessibilityElement\(children: \.ignore\)\s*\.accessibilityLabel\(text\)/);
  assert.equal(sprache.match(/Zustandstext\(text: zustandText, ruhig: ruhe\)/g).length, 1);
});

test('Solange Hubai nachdenkt, steht überall „Hubai überlegt“, nie „arbeitet“ oder „denkt nach“', () => {
  const ordner = ['Hubai', 'Gemeinsam', 'HubaiWidgets', 'HubaiTeilen', 'HubaiPush'];
  for (const o of ordner) for (const f of readdirSync(new URL(`../${o}/`, import.meta.url)).filter(f => f.endsWith('.swift')))
    assert.doesNotMatch(readFileSync(new URL(`../${o}/${f}`, import.meta.url), 'utf8'), /"[^"\n]*Hubai (?:arbeitet|denkt nach)/, `${o}/${f}`);
  assert.equal(sprache.match(/"Hubai überlegt …"/g).length, 2, 'Live und bisheriger Sprachmodus');
});
