import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// Große Schrift, VoiceOver, wenig Akku und Mitteilungen bei offener App. Was die Ansagen auslöst, prüft chat-modell.test.mjs am echten Modell.
const lies = (p) => readFileSync(new URL('../Hubai/' + p, import.meta.url), 'utf8');
const nativ = lies('Nativ.swift'), extras = lies('ChatExtras.swift'), app = lies('HubaiApp.swift'), kugel = lies('Kugel.swift'), inhalt = lies('ChatInhalt.swift');
const teil = (s, von, bis) => { const a = s.indexOf(von), b = s.indexOf(bis, a + von.length); assert.ok(a >= 0 && b > a, von); return s.slice(a, b); };

test('Ansagen gehen nur über Ansage.swift, also hintereinander und nur mit VoiceOver', () => {
  const ansage = lies('../Gemeinsam/Ansage.swift');
  assert.match(ansage, /guard UIAccessibility\.isVoiceOverRunning, !text\.isEmpty/);
  assert.match(ansage, /accessibilitySpeechQueueAnnouncement: true/);
  for (const [name, s] of Object.entries({ nativ, extras, app, inhalt, koppeln: lies('Koppeln.swift') })) assert.doesNotMatch(s, /UIAccessibility\.post\(notification: \.announcement/, name);
  assert.match(nativ, /func melden\(_ t: String, _ mindestens: Double = 1\.8, stumm: Bool = false\) \{[^]*?hinweis = t \}\s+if !stumm \{ Ansage\.sagen\(t\) \}/);
  assert.equal(nativ.match(/, stumm: /g).length, 2, 'stumm bleibt nur ein Hinweis, der sonst mit in die Aufnahme käme');
  assert.match(nativ, /\.onChange\(of: entwurfFehler\) \{ if let f = \$0 \{ Ansage\.sagen\(f\) \} \}/);
  assert.match(nativ, /vorgaenge\[i\]\.meldung = e\.meldung\s+if hier \{ Ansage\.sagen\(e\.zustand\.text\) \}/);
});

test('Offene Chatliste: VoiceOver bleibt darin und kommt wieder heraus', () => {
  const s = teil(nativ, 'private var chatInhalt: some View', 'private var hinweisBlase');
  assert.match(s, /\.accessibilityHidden\(seitenleiste \|\| schickenAuf \|\| \(umgebung\.neu && \(vollbild != nil \|\| !lokaleBilder\.isEmpty\)\)\)/);
  assert.match(s, /accessibilityLabel\(threadsAuf \? "Threads schließen" : "Chatliste schließen"\)\.accessibilityAddTraits\(\.isButton\)\s+\.accessibilityAction \{ seitenleiste = false \}/);
  assert.match(s, /\.accessibilityElement\(children: \.contain\)\s+\.accessibilityAction\(\.escape\) \{ seitenleiste = false \}/);
  assert.match(lies('../Hubai/Bausteine.swift'), /\.accessibilityAddTraits\(hier \? \[\.isButton, \.isSelected\] : \.isButton\)/);
  assert.match(inhalt, /\.accessibilityElement\(children: \.contain\)\s+\.accessibilityAction\(\.escape, schliessen\)/);
});

test('VoiceOver sagt, wer spricht, und große Schrift bekommt den Platz', () => {
  assert.match(nativ, /\.padding\(\.leading, schriftstufe\.isAccessibilitySize \? 12 : umgebung\.neu \? 64 : 48\)\s+\.accessibilityElement\(children: \.contain\)\.accessibilityLabel\("Deine Nachricht"\)/);
  assert.match(nativ, /\.accessibilityElement\(children: \.contain\)\.accessibilityLabel\(\(kopf\?\.faden\.titel \?\? n\.von\)\.map \{ "Antwort, " \+ \$0 \} \?\? "Antwort von Hubai"\)/);
  assert.match(nativ, /Text\("Was soll ich für dich tun\?"\)\.font\(\.title2\.weight\(\.bold\)/);
  assert.match(nativ, /lineLimit\(f\.wartet \|\| schrift\.isAccessibilitySize \? nil : 1\)/);
  assert.match(lies('../Hubai/Bausteine.swift'), /Text\(verbatim: titel\)[^\n]*\n\s*\.lineLimit\(schrift\.isAccessibilitySize \? 2 : 1\)/);
});

test('„Schicken an“ und Teilen: Auswahl hörbar, Fehler angesagt, VoiceOver kommt wieder heraus', () => {
  const g = lies('../Hubai/Geteiltes.swift'), t = lies('../HubaiTeilen/TeilenController.swift');
  assert.match(g, /\.accessibilityAddTraits\(hier \? \.isSelected : \[\]\)/);
  assert.match(g, /\.accessibilityLabel\(Text\(verbatim: "Threads in " \+ titel\)\)\s+\.accessibilityValue\(offen \? "aufgeklappt" : "zugeklappt"\)/, 'der Pfeil ist eine eigene Taste');
  assert.match(g, /\.accessibilityLabel\(Text\(verbatim: zeile\.titel \+ " entfernen"\)\)/, 'jedes ✕ sagt, was es entfernt');
  assert.match(g, /@ScaledMetric\(relativeTo: \.body\) private var platz/);
  const l = teil(nativ, 'private var schickenLeiste: some View', '/// Was wirklich gesendet wird');
  assert.match(l, /accessibilityLabel\("Auswahl schließen"\)\.accessibilityAddTraits\(\.isButton\)\s+\.accessibilityAction \{ schicken\(auf: false\) \}/);
  assert.match(l, /\.accessibilityElement\(children: \.contain\)\s+\.accessibilityAction\(\.escape\) \{ schicken\(auf: false\) \}/);
  assert.match(t, /if case \.fehler\(let t, _\) = stand \{ Ansage\.sagen\(t\) \}/);
  assert.match(t, /if case \.bereit = stand \{ Ansage\.sagen\(/);
});

test('Im Stromsparmodus zeichnet die Kugel höchstens 15 Bilder je Sekunde, am Finger 30', () => {
  assert.match(kugel, /takten\(uhr, ProcessInfo\.processInfo\.isLowPowerModeEnabled \? \(gegriffen \? 30 : 15\) : schnell \? 60 : 30\)/);
});

test('Mitteilungen kommen auch bei offener App immer mit Banner und Ton, nur eine Zahl ohne Text zeigt kein leeres Banner', () => {
  // Auch zum offenen Chat: Liest er weiter oben, stünde eine Ja-Karte sonst unbemerkt am Ende, bis sie verfällt.
  assert.match(app, /let leer = n\.request\.content\.title\.isEmpty && n\.request\.content\.body\.isEmpty\s+fertig\(leer \? \[\.badge\] : \[\.banner, \.list, \.sound, \.badge\]\)/);
  assert.equal(app.match(/\.banner/g).length, 1);
});

test('Schwaches Netz: Bilder versuchen es von selbst weiter und sagen, woran es liegt', () => {
  const g = teil(inhalt, 'func geduldig(_ u: URL', '\n    }\n');
  assert.match(g, /let pausen: \[Double\] = \[3, 8, 20, 45\]/);
  assert.equal(g.match(/guard !Task\.isCancelled else \{ return nil \}/g).length, 2);
  assert.match(g, /let gibtAuf = versuch == pausen\.count \|\| fehlt\.contains\(u\)\s+hakt\(gibtAuf\)\s+guard !gibtAuf else \{ return nil \}/);
  assert.match(inhalt, /let code = d == nil \|\| netzfehler != nil \? 0 : \(antwort as\? HTTPURLResponse\)\?\.statusCode \?\? 0/);
  assert.match(inhalt, /if bild == nil, BildLader\.endgueltig\(code\) \{ self\.fehlt\.insert\(u\) \} else \{ self\.fehlt\.remove\(u\) \}/);
  assert.match(inhalt, /static func dismantleUIView\(_ s: UIScrollView, coordinator: Helfer\) \{ coordinator\.abruf\?\.cancel\(\) \}/);
  assert.match(inhalt, /Schwache Verbindung\. Das Bild lädt noch\./);
  assert.match(inhalt, /melden\("Bild kopiert"\) \} else \{ aktionen\.melden\("Laden ging nicht"\) \}/);
});

test('App-Karte: Vorschau geht vor, unbekannte Kennungen zeigen nichts, Tippen geht den Weg der Mitteilung', () => {
  const k = lies('AppKarte.swift');
  assert.match(inhalt, /case "app" where EigeneApp\.gueltig\(wert\):/);
  assert.match(inhalt, /aktionen\.gehe\(\["link": "app:" \+ wert\]\)/);
  assert.match(app, /if let link = z\["link"\] as\? String \{\s+self\?\.dismiss\(animated: true\) \{ \(UIApplication\.shared\.delegate as\? AppDelegate\)\?\.oeffne\(link\) \}\s+return/);
  assert.match(k, /entwurf == nil \? "App öffnen" : app\["installiert"\] as\? Bool == true \? "Neue Fassung ansehen" : "Vorschau ansehen und installieren"/);
  // Jedes Zeichen, das Hubai einer App geben darf, hat hier ein eigenes
  const apps = readFileSync(new URL('../../homeserver/hausmeister/apps.mjs', import.meta.url), 'utf8');
  const namen = [...apps.match(/APP_SYMBOLE = \[([^\]]+)\]/)[1].matchAll(/'([a-z]+)'/g)].map((x) => x[1]);
  assert.ok(namen.length > 20);
  for (const n of namen) assert.ok(k.includes(`"${n}": "`), n);
});
