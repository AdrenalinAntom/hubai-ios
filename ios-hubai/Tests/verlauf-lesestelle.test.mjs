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
  assert.match(verlauf, /\.onAppear \{\s*guard !ChatMedien\.shared\.vollbild else \{ return \}[^\n]*\s*letzteAnzahl = m\.nachrichten\.count/);
  assert.match(aenderung('m.id'), /letzteAnzahl = m\.nachrichten\.count/);
});

test('Laufende springt nur über VerlaufFolgen', () => {
  const laeuft = aenderung('m.laeuft');
  assert.match(laeuft, /if VerlaufFolgen\.folgt\(neu: umgebung\.neu, amEnde: amEnde\)/);
});

test('Fokus beim Lesen älterer Nachrichten plant keinen Sprung zur neuesten Antwort', () => {
  const block = aenderung('fokus');
  assert.match(block, /guard an, VerlaufFolgen\.folgt\(neu: neu, amEnde: amEnde\) else \{ return \}[\s\S]*DispatchQueue\.main\.asyncAfter/);
  assert.equal((block.match(/scrollTo\(/g) || []).length, 1);
  assert.doesNotMatch(block.slice(block.indexOf('asyncAfter')), /\bamEnde\b/, 'Tastatur kann den Endmarker schon verschoben haben');
});

test('Nur der aktuelle Fokus darf nach dem Einblenden der Tastatur nachführen', () => {
  const block = aenderung('fokus');
  assert.match(block, /fokusFolge &\+= 1\s+let neu = umgebung\.neu\s+guard an,/);
  assert.match(block, /let folge = fokusFolge[\s\S]*asyncAfter[\s\S]*if m\.id == id \{\s*guard !neu \|\| \(fokus && fokusFolge == folge\) else \{ return \}\s*withAnimation \{ leser\.scrollTo\("ende"/);
  assert.match(swift, /\.onDisappear \{\s*fokusFolge &\+= 1\s*sprungFolge &\+= 1\s*m\.stopp\(\)/);
  assert.match(aenderung('m.id'), /fokusFolge &\+= 1/);
});

test('Fokuswechsel, Tastaturanimation und verspätete Rückrufe', () => {
  let id = 'a', folge = 0, fokus = false, amEnde = false;
  const wechsel = neuerChat => { id = neuerChat; folge++; };
  const planen = (an, neu = true) => {
    fokus = an;
    const stand = ++folge, chat = id;
    if (!an || !folgt({ neu, amEnde })) return () => false;
    return () => id === chat && (!neu || (fokus && folge === stand));
  };
  const beimLesen = planen(true);
  amEnde = true;
  assert.equal(beimLesen(), false);
  planen(false);
  const unten = planen(true);
  amEnde = false;
  assert.equal(unten(), true, 'Tastatur schiebt die letzte Nachricht aus dem Blick');
  planen(false);
  assert.equal(unten(), false);
  amEnde = true;
  const erneut = planen(true);
  assert.equal(unten(), false, 'erneuter Fokus im selben Chat');
  assert.equal(erneut(), true);
  wechsel('b');
  assert.equal(erneut(), false);
  wechsel('a');
  assert.equal(erneut(), false);
  amEnde = false;
  const alt = planen(true, false);
  planen(false);
  assert.equal(alt(), true, 'alte Ansicht behält den bisherigen Sprung');
  wechsel('b');
  assert.equal(alt(), false);
});

test('Manuelles Scrollen stoppt bereits geplante Sprünge, auch wenn der Fokus bleibt', () => {
  // Synthetische Ereignisse im selben Chat. Die Verzögerungen und die in der
  // Scrollaktion tatsächlich entwerteten Zähler stammen aus der Swift-Quelle.
  const beobachter = swift.match(/private struct LeseBewegung: ViewModifier \{[^]*?\n\}/)?.[0] ?? '';
  const aktion = verlauf.match(/\.modifier\(LeseBewegung\(neu: umgebung\.neu\) \{([^]*?)\}\)/)?.[1] ?? '';
  const ereignis = beobachter.match(/\.onScrollPhaseChange \{ _, phase in\s*if phase == \.(\w+) \{ begonnen\(\) \}/)?.[1];
  const zaehler = [...aktion.matchAll(/(\w+) &\+= 1/g)].map(t => t[1]);
  function ablauf(phasen, neu = true, ios = 18) {
    const stand = { fokusFolge: 0, sprungFolge: 0 };
    const offen = [...verlauf.matchAll(/asyncAfter\(deadline: \.now\(\) \+ ([\d.]+)\) \{([^]*?)leser\.scrollTo\("ende"/g)]
      .map(([, zeit, guard]) => {
        const key = guard.match(/(fokusFolge|sprungFolge) == (?:folge|stand)/)?.[1];
        assert.ok(key, 'jeder verzögerte Sprung hat einen Gültigkeitszähler');
        return { ms: Math.round(Number(zeit) * 1000), key, wert: stand[key] };
      });
    for (const phase of phasen) {
      if (ios >= 18 && neu && phase === ereignis) {
        for (const key of zaehler) stand[key]++;
      }
    }
    return offen.filter(x => stand[x.key] === x.wert).map(x => x.ms).sort();
  }
  const alle = [300, 350, 400];
  assert.deepEqual(ablauf(['tracking', 'interacting', 'decelerating', 'idle']), [],
    'Wischen vor Ablauf der Verzögerung darf die Lesestelle nicht zurücksetzen');
  assert.deepEqual(ablauf(['tracking', 'idle', 'animating', 'idle']), alle, 'Berührung oder Animation allein');
  assert.deepEqual(ablauf(['interacting'], false), alle, 'alte Ansicht');
  assert.deepEqual(ablauf(['interacting'], true, 17), alle, 'ältere iOS-Version');
  assert.deepEqual(ablauf([]), alle, 'frisch geplante Sprünge bleiben möglich');
  assert.match(beobachter, /if #available\(iOS 18\.0, \*\), neu \{\s*content\.onScrollPhaseChange/);
  assert.match(beobachter, /else \{ content \}/);
  assert.doesNotMatch(beobachter + aktion, /Gesture|scrollTo|Timer|amEnde|DispatchQueue/);
});

test('Chatwechsel und verspätete Aktionen: nur im selben Chat', () => {
  assert.match(verlauf, /\.onAppear \{\s*guard !ChatMedien\.shared\.vollbild else \{ return \}[^\n]*\s*letzteAnzahl = m\.nachrichten\.count\s*let id = m\.id\s*let stand = sprungFolge\s*DispatchQueue\.main\.asyncAfter\(deadline: \.now\(\) \+ 0\.35\) \{\s*if m\.id == id && sprungFolge == stand \{ leser\.scrollTo\("ende"/);
  assert.match(aenderung('fokus'), /let id = m\.id[\s\S]*if m\.id == id \{/);
  const wechsel = aenderung('m.id');
  assert.match(wechsel, /sprungFolge &\+= 1\s*let stand = sprungFolge[^]*0\.4\) \{\s*if m\.id == neueId && sprungFolge == stand \{ leser\.scrollTo\("ende"/);
});

test('Fragenleiste navigiert nur zu aktuellen Karten, ohne eine Antwort auszulösen', () => {
  const inhalt = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
  const pin = swift.slice(swift.indexOf('private var letzteFrage'), swift.indexOf('// MARK: Verlauf'));
  assert.match(pin, /umgebung\.neu, m\.geladen, !m\.sendet, !m\.laeuft, m\.fehler == nil/);
  assert.match(pin, /m\.zuletzt, n\.wer == "claude", !n\.gestoppt/);
  assert.match(pin, /fokusFolge &\+= 1\s*sprungFolge &\+= 1[^]*scrollTo\(n\.id[^]*DispatchQueue\.main\.async \{[^]*sprungFolge == stand, m\.id == chat, letzteFrage == n,[^]*sammler\.antworten\[nr\] == nil[^]*scrollTo\(FrageZiel\(nachricht: n\.id, nr: nr\)/);
  assert.doesNotMatch(pin, /senden\(|waehlen\(|antworten\[nr\] = [^=]/);
  assert.match(inhalt, /sprungZiele && !live && a == "frage"[^]*\.id\(FrageZiel\(nachricht: nachrichtID, nr: n\)\)/);
  assert.match(swift, /AntwortInhalt\(text: text, .*nachrichtID: n\.id, sprungZiele: umgebung\.neu\)/);
  assert.match(swift, /ChatParser\.bloecke\(text\)[^]*art == "frage"[^]*teile\.count >= 2/);
  const leiste = swift.slice(swift.indexOf('private struct FragenLeiste:'), swift.indexOf('enum ChatZeit'));
  assert.match(leiste, /sammler\.antworten\[\$0\] == nil[^]*\.frame\(maxWidth: \.infinity, minHeight: 48[^]*\.contentShape\(Rectangle\(\)\)[^]*\.accessibilityLabel\(Text\("Zur Frage \\\(nr \+ 1\) von \\\(titel\.count\): \\\(titel\[nr\]\)"\)\)/);
  assert.match(leiste, /titel\.count > 1 && !schrift\.isAccessibilitySize \? "Offene Frage · \\\(nr \+ 1\) von \\\(titel\.count\)" : "Offene Frage"/);
});

test('Nur offene Nummern zyklisch besuchen und bei Wechsel den ausstehenden Sprung verwerfen', () => {
  let stand = 0, chat = 'a', letzte = -1;
  const gewaehlt = new Set();
  function tippen() {
    const offen = [0, 1, 2].filter(i => !gewaehlt.has(i));
    const nr = offen.find(i => i > letzte) ?? offen[0];
    if (nr == null) return null;
    letzte = nr;
    const id = chat, folge = ++stand;
    return () => stand === folge && id === chat && !gewaehlt.has(nr) ? nr : null;
  }
  const alt = tippen();
  assert.equal(tippen()(), 1);
  assert.equal(alt(), null);
  gewaehlt.add(2);
  assert.equal(tippen()(), 0);
  const auswahl = tippen();
  gewaehlt.add(1);
  assert.equal(auswahl(), null);
  const wechsel = tippen();
  chat = 'b'; stand++; chat = 'a'; stand++;
  assert.equal(wechsel(), null);
  gewaehlt.add(0);
  assert.equal(tippen(), null);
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
  assert.equal(verlauf.match(/Timer|Task \{/g)?.length, 1, 'keine neuen Timer');
  assert.match(verlauf, /Task \{\s+guard let oben = await m\.aeltereLaden\(\) else \{ return \}/, 'nur das Nachladen älterer Nachrichten');
});

test('Älteres lädt oben erst nach, wenn er selbst in diesen Chat gegriffen hat', () => {
  assert.match(swift, /\.onAppear \{ obenSichtbar = true; if m\.gegriffen \{ aeltereHolen\(leser\) \} \}/);
  assert.match(swift, /private func aeltereHolen\(_ leser: ScrollViewProxy\) \{\s+m\.gegriffen = false/);
  assert.match(swift, /\.refreshable \{ if !aelteresVonSelbst \{ await m\.laden\(\) \} \}/);
  assert.match(swift, /private var aelteresVonSelbst: Bool \{ if #available\(iOS 18\.0, \*\) \{ return umgebung\.neu && m\.aeltere \} else \{ return false \} \}/, 'vor iOS 18 zählt die App keine Griffe, da holt Ziehen wie bisher den Stand');
  assert.equal(swift.match(/generation \+= 1; gegriffen = false/g)?.length, 2, 'auch zurück in denselben Chat beginnt es neu');
});
