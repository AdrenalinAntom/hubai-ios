import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const verlauf = swift.slice(swift.indexOf('private var verlauf: some View'), swift.indexOf('private var liveTeil') > 0 ? swift.indexOf('@ViewBuilder private var liveTeil') : undefined);
const aenderung = name => {
  const i = verlauf.indexOf(`.onChange(of: ${name})`);
  assert.ok(i >= 0, name);
  const j = verlauf.indexOf('\n            .onChange', i + 10);
  return verlauf.slice(i, j < 0 ? undefined : j);
};
// Modell der Entscheidung (spiegelt VerlaufFolgen.folgt; unten wird die Quelle gegengeprüft)
const folgt = ({ neu = true, amEnde = false, vorher = 0, jetzt = 0, id = null, wer = null, sendet = false }) => {
  if (!neu || amEnde) return true;
  if (!(jetzt > vorher)) return false;
  return vorher === 0 || (sendet && wer === 'du' && !!id && id.startsWith('lokal-'));
};
// Zustandsmodell des Verlaufs: onAppear / Anzahl-Änderung / Chatwechsel setzen letzteAnzahl wie in der Quelle
function verlaufModell(anzahlBeimErscheinen, neu = true) {
  const z = { letzte: anzahlBeimErscheinen, anzahl: anzahlBeimErscheinen, amEnde: false, spruenge: 0, sendet: false, id: null, wer: null };
  const aendern = (n, extra = {}) => {
    Object.assign(z, extra);
    const vorher = z.letzte; z.letzte = n; z.anzahl = n;
    if (folgt({ neu, amEnde: z.amEnde, vorher, jetzt: n, id: z.id, wer: z.wer, sendet: z.sendet })) z.spruenge++;
  };
  z.aendern = aendern;
  z.wechseln = () => { z.anzahl = 0; z.letzte = 0; };
  return z;
}

test('Zustandsübergang: bereits geladener Verlauf, hochgescrollt, 500→501 springt nicht', () => {
  const z = verlaufModell(500);
  z.aendern(501, { id: '500-123', wer: 'claude' });
  assert.equal(z.spruenge, 0);
  z.aendern(502, { id: '501-1', wer: 'du' });
  assert.equal(z.spruenge, 0, 'Rolle „du“ von anderem Gerät ist kein lokales Senden');
  z.aendern(400);
  assert.equal(z.spruenge, 0, 'sinkende Anzahl');
});

test('Zustandsübergang: langsame erste Ladung 0→500 und Chatwechsel springen ans Ende', () => {
  const z = verlaufModell(0);
  z.aendern(500, { id: '499-1', wer: 'claude' });
  assert.equal(z.spruenge, 1);
  const w = verlaufModell(500);
  w.wechseln();
  w.aendern(500, { id: '499-1', wer: 'claude' });
  assert.equal(w.spruenge, 1, 'Chatwechsel mit gleicher Anzahl: Laden von 0 aus');
  w.aendern(501, { id: '500-1', wer: 'claude' });
  assert.equal(w.spruenge, 1, 'danach wieder Lesestelle');
});

test('Zustandsübergang: lokales Senden, Ende und alte Ansicht wie bisher', () => {
  const z = verlaufModell(500);
  z.aendern(501, { id: 'lokal-ABC', wer: 'du', sendet: true });
  assert.equal(z.spruenge, 1);
  const e = verlaufModell(500); e.amEnde = true;
  e.aendern(501, { id: '500-1', wer: 'claude' });
  assert.equal(e.spruenge, 1);
  const alt = verlaufModell(500, false);
  alt.aendern(501, { id: '500-1', wer: 'claude' });
  assert.equal(alt.spruenge, 1);
});

test('Quelle: VerlaufFolgen und Aufrufer entsprechen dem Modell', () => {
  assert.match(swift, /static func folgt\(neu: Bool, amEnde: Bool, vorher: Int = 0, jetzt: Int = 0, letzteId: String\? = nil, letzteWer: String\? = nil, sendet: Bool = false\) -> Bool \{\s*if !neu \|\| amEnde \{ return true \}\s*guard jetzt > vorher else \{ return false \}\s*let erste = vorher == 0\s*let eigene = sendet && letzteWer == "du" && \(letzteId\?\.hasPrefix\("lokal-"\) \?\? false\)\s*return erste \|\| eigene/);
  const anzahl = aenderung('m.nachrichten.count');
  assert.match(anzahl, /let vorher = letzteAnzahl\s*letzteAnzahl = n/);
  assert.match(anzahl, /vorher: vorher, jetzt: n, letzteId: m\.nachrichten\.last\?\.id, letzteWer: m\.nachrichten\.last\?\.wer, sendet: m\.sendet/);
  assert.match(verlauf, /\.onAppear \{\s*letzteAnzahl = m\.nachrichten\.count/);
  assert.match(aenderung('m.id'), /letzteAnzahl = m\.nachrichten\.count/);
});

test('Laufende springt nur über VerlaufFolgen', () => {
  const laeuft = aenderung('m.laeuft');
  assert.match(laeuft, /if VerlaufFolgen\.folgt\(neu: umgebung\.neu, amEnde: amEnde\)/);
});

test('Chatwechsel und verspätete Aktionen: nur im selben Chat', () => {
  assert.match(verlauf, /\.onAppear \{\s*letzteAnzahl = m\.nachrichten\.count\s*let id = m\.id\s*DispatchQueue\.main\.asyncAfter\(deadline: \.now\(\) \+ 0\.35\) \{ if m\.id == id \{/);
  assert.match(aenderung('fokus'), /let id = m\.id[\s\S]*if m\.id == id \{/);
  const wechsel = aenderung('m.id');
    assert.match(wechsel, /if m\.id == neueId \{ leser\.scrollTo\("ende"/);
});

test('Selbst senden, Schritte und Text am Ende bleiben erhalten', () => {
  assert.match(aenderung('m.sendet'), /if an \{ withAnimation/);
  assert.match(aenderung('m.schritte.count'), /if amEnde/);
  assert.match(aenderung('m.entwurf.count / 40'), /if amEnde/);
});

test('Pfeil: 44×44 pt Tippfläche, VoiceOver-Name, Symbol unverändert; alte Ansicht gleich', () => {
  assert.match(verlauf, /\.frame\(width: 38, height: 38\)\.background\(Circle\(\)\.fill\(stil\.fl\)\)/);
  assert.match(verlauf, /\.frame\(width: umgebung\.neu \? 44 : 38, height: umgebung\.neu \? 44 : 38\)\s*\.contentShape\(Rectangle\(\)\)/);
  assert.match(verlauf, /\.modifier\(PfeilBeschriftung\(neu: umgebung\.neu\)\)/);
  assert.match(swift, /if neu \{ content\.accessibilityLabel\("Zur neuesten Nachricht"\) \} else \{ content \}/);
  assert.match(verlauf, /leser\.scrollTo\("ende", anchor: \.bottom\) \} \} label:/, 'Antippen springt zum Ende');
  assert.doesNotMatch(verlauf, /Timer|Task \{/, 'keine neuen Timer');
});
