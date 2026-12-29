import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const ui = readFileSync(new URL('../Hubai/Universum.swift', import.meta.url), 'utf8');
const hinweis = ui.match(/\} else if ([^\n{]+) \{\s*(Text\("Tippe in einem Projektthread[^}]+)\}/);
assert.ok(hinweis, 'Hinweis im bisherigen Textzweig erwartet');
const [, bedingung, ansicht] = hinweis;

test('Nur ein mehrzeiliger Hinweis auf das Titelmenü, ohne Aktion oder Aktivitätsversprechen', () => {
  assert.match(ansicht, /oben auf den Titel und wähle „Universum“/);
  assert.match(ansicht, /Einzelne Geräte, Räume und Dateien sind hier noch nicht verfügbar/);
  assert.doesNotMatch(ui, /Geräte, Räume, Projekte und Dateien sind hier noch nicht verfügbar/);
  assert.equal((ui.match(/Tippe in einem Projektthread/g) ?? []).length, 1);
  assert.doesNotMatch(ansicht, /Projektchat|Koordinator/);
  assert.match(ansicht, /\.font\(\.footnote\)[\s\S]*\.fixedSize\(horizontal: false, vertical: true\)/);
  assert.doesNotMatch(ansicht, /Button|Link\(|Gesture|onTap|lineLimit|accessibilityHidden|[Aa]ktiv|freigegeben/);
});

test('Das Titelmenü öffnet den Eintrag nur für einen geladenen Projektthread', () => {
  const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
  assert.match(nativ, /Menu \{ kopfMenue \} label: \{ kopfPille/);
  assert.match(nativ, /else if m\.ort\.tid != nil \{\s*threadMenue\(stand\)/);
  const menue = nativ.slice(nativ.indexOf('private func threadMenue(')).split('if let team = m.team, !team.punkte.isEmpty')[0];
  assert.match(menue, /if umgebung\.neu, m\.geladen, m\.team\?\.archiv == false, m\.projekt\?\.id == m\.ort\.pid \{/);
  assert.match(menue, /m\.imUniversumZeigen\(stand\)\s*\} label: \{ Label\("Universum", systemImage: "sparkles"\)/);
});

test('Eine offene Position führt aus dem geschlossenen Checklistenblatt in denselben Thread', () => {
  const check = readFileSync(new URL('../Hubai/ChatProjekt.swift', import.meta.url), 'utf8');
  const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
  const ansicht = check.slice(check.indexOf('struct ChecklisteBlatt:'), check.indexOf('struct PruefverlaufBlatt:'));
  assert.match(ansicht, /let wahlen = punkte.indices\.map[^]*let wahl = wahlen\[i\][^]*Button \{ zeigen\(wahl\) \}/);
  assert.match(ansicht, /frame\(width: 44, height: 44\)[^]*im Universum zeigen/);
  assert.doesNotMatch(ansicht, /HubaiAPI|\.laden\(|\.senden\(/);
  assert.match(nativ, /onDismiss: punktOeffnen[^]*gewaehlterPunkt = wahl\s+checklisteAuf = false/);
  assert.match(nativ, /onChange\(of: chatPhase\)\s*\{\s*if \$0 != \.active \{\s*gewaehlterPunkt = nil\s*m\.universumSchliessen\(\)/);
  assert.match(nativ, /guard punktErlaubt, menuePasst\(wahl.stand\), m.universumZiel == nil[^]*?m.imUniversumZeigen\(wahl.stand, punkt: wahl\)/);
  assert.match(nativ, /chatPhase == \.active && umgebung.neu && !wechselGesperrt && !geteiltDabei/);
  const zeile = ui.slice(ui.indexOf('if let auftrag, let t = auftrag.aufgaben'),ui.indexOf('Kein bestätigter Thread verfügbar'));
  assert.match(zeile, /Button\(action: uebersicht\)[^]*Thread aktiv[^]*if !nurAktiv, let nr = thread\?\.punkt[^]*· offen/);
  assert.doesNotMatch(zeile, /checkliste|\.text\b|HubaiAPI/);
});

test('Inaktiv zwischen Checkliste und Universum verwirft auch die Auswahl im Modell', () => {
  const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
  const rahmen = nativ.slice(nativ.indexOf('struct ChatAnsicht:'),nativ.indexOf('private struct ThreadUniversum:'));
  assert.match(rahmen, /\.onChange\(of: chatPhase\)\s*\{\s*if \$0 != \.active \{\s*gewaehlterPunkt = nil\s*m\.universumSchliessen\(\)/);
  assert.match(rahmen, /willResignActiveNotification[^]*?gewaehlterPunkt = nil\s*m\.universumSchliessen\(\)/);
  assert.match(nativ, /func universumSchliessen\(\) \{\s*naechsterPunkt = nil[^]*?bestaetigterPunkt = nil[^]*?einzelnachweis = nil[^]*?universumZiel = nil/);
});

test('Schutz, Fehler und vorhandene Threadanzeige gehen vor', () => {
  assert.match(ui, /if \(innen \|\| imThread \|\| vonStartseite\) && !empfangen[\s\S]*?else if innen && \(!eingang.erlaubt \|\| !eingang.verbunden\)[\s\S]*?Ladeansicht[\s\S]*?else if innen \{\s*netz/);
  assert.match(ui, /private var bereichAktuell: Bool \{\s*guard empfangen, eingang.erlaubt, eingang.verbunden, anzeige.stand != nil,\s*let ende = anzeige.frist else \{ return false \}\s*return ContinuousClock.now < ende/);
  assert.match(ui.slice(0, hinweis.index), /Text\("Kein bestätigter Thread verfügbar"\)[^\n]*\s*$/);
  assert.match(ansicht, /\.transition\(\.identity\)/);
});

// Nur die im Swift-Zweig verwendeten einfachen UND-Bedingungen auswerten.
const klauseln = bedingung.split(' && ');
const basis = { '!imThread': true, 'weg.isEmpty': true, 'begriff.isEmpty': true,
  '!nurAktiv': true, 'quelle == nil': true, bereichAktuell: true };
for (const [fall, aus] of [
  ['Startseite', null], ['Leerer Chat', null], ['Thread', '!imThread'],
  ['Unterebene', 'weg.isEmpty'], ['Suche', 'begriff.isEmpty'], ['Nur aktiv', '!nurAktiv'],
  ['Vorhandene Quelle', 'quelle == nil'], ['Fehlender oder abgelaufener Stand', 'bereichAktuell']
]) {
  test('Hinweisbedingung – ' + fall, () => {
    const werte = { ...basis, vonStartseite: fall === 'Startseite', '!vonStartseite': fall !== 'Startseite' };
    if (aus) werte[aus] = false;
    assert.equal(klauseln.every(k => werte[k] === true), aus === null);
  });
}
