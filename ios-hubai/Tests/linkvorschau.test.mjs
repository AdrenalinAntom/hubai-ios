// Quellprüfung und isoliertes Modell der SwiftUI-Aufgaben. Kein Netz, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const karte = swift.slice(swift.indexOf('struct LinkKarte:'), swift.indexOf('// MARK: Weitere Karten'));
const lader = swift.slice(swift.indexOf('final class LinkVorschau'), swift.indexOf('struct LinkKarte:'));
const a = 'https://eins.invalid/seite?a=1';
const b = 'https://eins.invalid/seite?a=2';

// Derselbe Blockindex bleibt beim Austausch einer Antwort erhalten.
// Zeitpunkte der simulierten Rückgaben werden vom Test kontrolliert.
function ansicht() {
  const proURL = karte.includes('.task(id: ziel)');
  const wartet = karte.includes('let ziel: URL? = live ? nil : url');
  const filter = karte.includes('vorschau?.url == ziel');
  const abbruch = /await LinkVorschau\.shared\.holen\(ziel\)\s+guard !Task\.isCancelled/.test(karte);
  let id, aktuell, meta, ziel;
  const abrufe = [];
  function zeichnen(url, live = false) {
    ziel = wartet && live ? null : url;
    const neu = proURL ? ziel : 'einmal';
    if (neu === id) return;
    id = neu;
    aktuell = null;
    if (!ziel) return;
    const auftrag = {url, fertig(titel) {
      if (!abbruch || aktuell === auftrag) meta = {url, titel, bild: titel + '.png'};
    }};
    aktuell = auftrag;
    abrufe.push(auftrag);
  }
  return {zeichnen, abrufe, sichtbar: () => !filter || meta?.url === ziel ? meta : undefined};
}

test('Wechsel am selben Blockindex blendet den alten Titel und das Bild sofort aus', () => {
  const k = ansicht();
  k.zeichnen(a);
  k.abrufe[0].fertig('Erster');
  k.zeichnen(b);
  assert.equal(k.sichtbar(), undefined);
  assert.deepEqual(k.abrufe.map(x => x.url), [a,b]);
  k.abrufe[1].fertig('Zweiter');
  assert.deepEqual(k.sichtbar(), {url:b, titel:'Zweiter', bild:'Zweiter.png'});
  assert.match(karte,/let geladen = vorschau\?\.url == ziel \? vorschau : nil/);
  // Auch der Zwischenspeicher wird nur mit der aktuellen Adresse gefragt, live gar nicht.
  assert.match(karte,/let meta = geladen \?\? \(stil\.neu \? ziel\.flatMap \{ LinkVorschau\.shared\.sofort\(\$0\) \} : nil\)/);
  assert.match(lader,/func sofort\(_ u: URL\) -> Eintrag\? \{ fertig\.object\(forKey: u as NSURL\) \}/);
  assert.match(karte,/Text\(meta\?\.titel \?\? titel \?\? host\)/);
  assert.match(karte,/if let b = meta\?\.bild/);
});

test('Keine Abrufe für wachsende Live-Adressen, genau ein Start beim Abschluss', () => {
  const k = ansicht();
  for (const text of [a.slice(0,12), a.slice(0,-2), a, b]) k.zeichnen(text, true);
  assert.equal(k.abrufe.length, 0);
  k.zeichnen(b);
  k.zeichnen(b);
  assert.deepEqual(k.abrufe.map(x => x.url), [b]);
  assert.match(swift,/case \.link\(let u, let t\): LinkKarte\([^\n]*live: live\)/);
  assert.match(karte,/\.task\(id: ziel\) \{\s+guard let ziel, !Task\.isCancelled else/);
});

test('Verspätete Antworten A → B → A überschreiben keinen jüngeren Stand', () => {
  const k = ansicht();
  for (const url of [a,b,a]) k.zeichnen(url);
  assert.equal(k.abrufe.length, 3);
  k.abrufe[2].fertig('Aktuell');
  k.abrufe[1].fertig('Andere URL');
  k.abrufe[0].fertig('Veraltet');
  assert.equal(k.sichtbar()?.titel, 'Aktuell');
  k.zeichnen(a,true);
  assert.equal(k.sichtbar(), undefined);
});

test('Begrenzter Puffer ohne Fehler oder abgebrochene Ergebnisse, ganze Linkbilder, unveränderte Aktionen', () => {
  assert.match(lader,/NSCache<NSURL, Eintrag>/);
  assert.match(lader,/fertig\.countLimit = \d+/);
  assert.match(lader,/fertig\.totalCostLimit = /);
  assert.match(lader,/startFetchingMetadata[^]*!Task\.isCancelled else \{ return nil \}[^]*guard !Task\.isCancelled[^]*fertig\.setObject/);
  assert.doesNotMatch(lader,/fertig\[u\] = \(nil, nil\)/);
  assert.match(karte,/\.scaledToFit\(\)\.frame\(maxHeight: 130\)/);
  assert.doesNotMatch(karte,/scaledToFill/);
  assert.equal(karte.match(/aktionen\.web\(url\)/g)?.length, 2);
  assert.match(karte,/UIPasteboard\.general\.url = url/);
  assert.match(karte,/aktionen\.teilen\(url, nil\)/);
});

test('Schnelles Wiederöffnen nach einem Ausfall bremst Abrufe, Abbruch bleibt ohne Sperre', () => {
  assert.match(lader,/pause\.countLimit = 64/);
  assert.match(lader,/pause\.object\(forKey: u as NSURL\)[^\n]*timeIntervalSinceNow > 0/);
  assert.match(lader,/withTaskCancellationHandler[^]*startFetchingMetadata[^]*onCancel[^]*p\.cancel\(\)/);
  assert.match(lader,/guard !Task\.isCancelled else \{ return nil \}\s+guard let m[^]*pause\.setObject\(NSDate\(timeIntervalSinceNow: 60\)/);
  assert.match(lader,/pause\.removeObject\(forKey: u as NSURL\)/);
  const sperre = new Map();
  const darf = (url, jetzt) => !(sperre.get(url) > jetzt);
  function fehler(url, jetzt, abbruch) { if (!abbruch) sperre.set(url, jetzt + 60); }
  fehler(a, 0, true);
  assert.equal(darf(a,1),true);
  fehler(a,2,false);
  assert.equal(darf(a,61),false);
  assert.equal(darf(b,61),true);
  assert.equal(darf(a,62),true);
});
