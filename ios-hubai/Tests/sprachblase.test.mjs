import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

// Sprachnachricht steht nach dem Pfeil sofort im Chat (b1b734f4e7). Quelltext-Verträge, ohne Mikrofon und ohne Versand.
const lesen = p => readFileSync(new URL(p, import.meta.url), 'utf8');
const nativ = lesen('../Hubai/Nativ.swift'), lib = lesen('../Gemeinsam/Sendestatus.swift');
const block = (text, von) => {
  const a = text.indexOf(von);
  assert.ok(a >= 0, von);
  for (let i = text.indexOf('{', a), t = 0; i < text.length; i++) {
    if (text[i] === '{') t++;
    if (text[i] === '}' && !--t) return text.slice(a, i + 1);
  }
};
const modell = block(nativ, 'final class ChatModell:'), mikro = block(nativ, 'final class ChatMikro:');
const pfeil = block(nativ, 'private func aufnahmeSenden()');

test('Pfeil: erst hält die Blase den Inhalt, dann wird das Feld frei und die Aufnahme abgegeben', () => {
  assert.match(pfeil, /guard aufnahmeSendbar else \{ return \}/);
  assert.match(pfeil, /if umgebung\.neu, mic\.abgebbar, diktatStand != nil, anhaenge\.count <= 10,\s+let k = m\.diktatBeginnen\([^\n]+\s+entwurf: GeteilterInhalt\(links: links, infos: anhangInfos\)\) \{\s+eingabe = ""\s+ausSprache = false\s+anhangEntwuerfe = \[\]\s+links = \[\]\s+anhangInfos = \[:\]\s+entwurfFehler = nil\s+Ansage\.sagen\([^\n]+\s+mic\.abgeben\(/);
  // Sonst bleibt der bisherige Weg: Das Diktat wartet in der Eingabe.
  assert.match(pfeil, /return\s+\}\s+diktatVergleich = diktatStand\s+mic\.sendenNachStopp = true\s+mic\.stop\(\)/);
});

test('Ein Text aus Aufnahme und Entwurf, eine Kennung, ein Versand', () => {
  assert.match(block(modell, 'func diktatBeginnen('), /guard !gesperrt, !sendet, !belegt, !offeneSendung, kiSperrhinweis == nil[\s\S]*zustand: \.mitschrift, laeuft: true/);
  assert.match(block(modell, 'func diktatSenden('), /guard !gesperrt, let i = mitschrift\(kennung\)[\s\S]*mitText\(text\)\s+vorgaenge\[i\]\.zustand = \.sendet; vorgaenge\[i\]\.laeuft = false\s+if sichtbar\(vorgaenge\[i\]\) \{ entwurfErledigt\(\) \}\s+_ = await ausfuehren\(kennung\)/);
  assert.match(block(lib, 'func mitText('), /SendeAuftrag\(kennung: kennung, ziel: ziel, text: neu, anhaenge: anhaenge/);
  assert.match(block(nativ, 'private func abschicken(sprache:'), /^[^\n]+\n\s+guard !m\.schreibtMit else \{\s+m\.melden\(ChatModell\.mitschriftHinweis\)\s+return\s+\}\s+let t = mitLinks\(eingabe\)/);
  assert.match(block(modell, 'func beginnen('), /if schreibtMit \{ melden\(Self\.mitschriftHinweis\); return nil \}/);
});

test('Ohne vollständigen Text geht nichts raus, alles kommt zurück', () => {
  const fertig = block(nativ, 'private func diktatFertig(');
  assert.match(fertig, /let grund = fehler \?\? \(leer \?[\s\S]*if let grund \{[\s\S]*?return m\.diktatZurueck\([\s\S]*Task \{ @MainActor in[\s\S]*await m\.diktatSenden/);
  const zurueck = block(modell, 'func diktatZurueck(');
  assert.match(zurueck, /vorgaenge\[i\]\.auftrag = a\s+let v = vorgaenge\.remove\(at: i\)\s+if hier \{ zurueckInsFeld\(v, grund: grund, sprache: gesprochen\) \}/);
  // Nichts verstanden: Ein getippter Entwurf bleibt getippt, schon Gesprochenes bleibt gesprochen.
  assert.match(zurueck, /gesprochen = a\.text != vorgaenge\[i\]\.getippt/);
  assert.match(block(modell, 'func diktatBeginnen('), /sekunden: sekunden, getippt: getippt, geteilt: mit\)\)/);
  assert.match(pfeil, /getippt: ausSprache && !davor\.isEmpty \? nil : davor,/);
  // Ein Weg zurück ins Feld für alle: Diktat, Absage, Verwerfen, Bearbeiten
  assert.equal(modell.match(/SendeRueckgabe\(/g).length, 1); assert.equal(modell.match(/zurueckInsFeld\(v/g).length, 4);
  assert.match(block(modell, 'private func zurueckInsFeld('), /text: v\.geteilt\.ohneLinks\(a\.text\), anhaenge: a\.anhaenge, grund: grund, sprache: sprache \?\? a\.sprache, geteilt: v\.geteilt\)\s+geteiltesDazu\(v\.geteilt\)/);
  assert.match(zurueck, /else \{\s+vorgaenge\[i\]\.auftrag = a\s+vorgaenge\[i\]\.zustand = \.wiederholbar/);
  assert.doesNotMatch(zurueck, /ausfuehren|HubaiAPI/);
  // „Zurück ins Feld“ bricht das Mitschreiben nicht ab, sonst fehlten die letzten Worte. Der fertige Text geht nur woandershin.
  const knoepfe = block(nativ, 'private func sendeKnoepfe(');
  assert.doesNotMatch(knoepfe, /holtZurueck|\.mitschrift/);
  assert.match(nativ, /if n\.sende == \.mitschrift, let k = n\.kennung \{\s+Button \{ holtZurueck = k \} label: \{\s+SprachWelle\(/);
  assert.match(nativ, /if z == \.mitschrift \{[^}]*holtZurueck == k[^}]*\}\s+\} else \{ sendeLeiste\(z, k\) \}/);
  assert.doesNotMatch(knoepfe, /abbrechen/);
  assert.match(fertig, /if let grund \{[^\n]+\}\s+\/\/[^\n]+\s+Task \{ @MainActor in\s+if holtZurueck == kennung \{ return m\.diktatZurueck\(kennung, text: text\) \}\s+await m\.diktatSenden\(kennung, text\)\s+\}/);
});

test('Nachlauf nach dem Verlassen der App: einmal an, in jedem Ausgang wieder aus', () => {
  assert.match(block(modell, 'private func nachlaufBeginnen('), /nachlaufEnden\(\)\s+nachlaufFuer = kennung\s+nachlauf = UIApplication\.shared\.beginBackgroundTask \{ self\.nachlaufEnden\(\) \}/);
  assert.match(block(modell, 'private func nachlaufEnden()'), /guard nachlauf != \.invalid else \{ return \}\s+UIApplication\.shared\.endBackgroundTask\(nachlauf\)\s+nachlauf = \.invalid/);
  assert.match(block(modell, 'func diktatBeginnen('), /vorgaenge\.append\([^\n]+\s+nachlaufBeginnen\(a\.kennung\)/);
  // Eine ältere Nachricht nimmt der nächsten Sprachnachricht die Zeit nicht weg.
  assert.match(block(modell, 'func diktatSenden('), /await ausfuehren\(kennung\)\s+if nachlaufFuer == kennung \{ nachlaufEnden\(\) \}/);
  assert.match(block(modell, 'func diktatZurueck('), /if nachlaufFuer == kennung \{ nachlaufEnden\(\) \}/);
  assert.match(block(modell, 'func sperren()'), /rueckgabe = nil\s+nachlaufEnden\(\)/);
});

test('Sendepfeil bleibt beim Mitschreiben antippbar und sagt, worauf die Nachricht wartet', () => {
  const knopf = block(nativ, 'private var sendenKnopf:');
  assert.match(knopf, /let aus = offeneAnhaenge \|\| hochladend > 0 \|\| m\.sendet \|\| m\.belegt/);
  assert.match(knopf, /\.disabled\(aus && !m\.schreibtMit\)/);
});

test('Während des Mitschreibens stört nichts das Mikrofon, Schließen beendet es', () => {
  assert.match(block(nativ, 'private func diktatStarten()'), /^[^\n]+\n\s+guard !mic\.abgegeben else/);
  assert.match(nativ, /guard !mic\.abgegeben else \{[^\n]+return \}\s+guard !geradeGesendet else \{ return \}\s+fokus = false; sprachmodus = true/);
  assert.match(block(mikro, 'func abbrechen('), /guard hoert \|\| \(auchAbgabe && abgegeben\) else \{ return \}/);
  assert.match(block(mikro, 'private func empfang('), /if abgegeben \{ zwischenstand\?\(text\) \}\s+else if d\["prueft"\]/);
  assert.match(block(nativ, 'override func viewDidDisappear'), /modell\.sperren\(\); mikro\.abbrechen\(auchAbgabe: true\)/);
  assert.match(lesen('../Hubai/HubaiApp.swift'), /modell\.sperren\(\)\s+\(vc as\? ChatController\)\?\.mikro\.abbrechen\(auchAbgabe: true\)/);
});
