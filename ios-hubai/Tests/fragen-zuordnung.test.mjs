// Quell- und Ablaufmodell der iPhone-Fragekarten. Kein Gerätetest, kein Versand.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const inhalt = swift('ChatInhalt');
const app = swift('Nativ');
const gruppe = inhalt.slice(inhalt.indexOf('struct AntwortInhalt:'), inhalt.indexOf('/// Fertige Antworten:'));
const sammler = inhalt.slice(inhalt.indexOf('final class FragenSammler:'), inhalt.indexOf('struct FrageKarte:'));
const karte = inhalt.slice(inhalt.indexOf('struct FrageKarte:'), inhalt.indexOf('private func knopf('));
const verlauf = app.slice(app.indexOf('private func antwortKern('), app.indexOf('private func antwortKern(') + 1450);

function probe() {
  const gespeichert = new Map();
  const nachChat = sammler.includes('[FragenGruppe: FragenSammler]') && verlauf.includes('fragenChat: m.id');
  const nurLesen = karte.includes('guard !vorschau, !fertig') && gruppe.includes('guard !live, !fragenChat.isEmpty');
  function karten(chat, id, live = false) {
    const preview = nurLesen && (live || !chat || chat === 'neu' || !id);
    const key = nachChat ? JSON.stringify([chat,id]) : id;
    const werte = preview ? new Map() : gespeichert.get(key) ?? new Map();
    if (!preview) gespeichert.set(key,werte);
    return {
      werte,
      waehlen(nr, text) {
        if (preview || werte.has(nr)) return false;
        werte.set(nr,text);
        return true;
      }
    };
  }
  return {gespeichert,karten};
}

test('Beide Live-Ansichten teilen weder eine Auswahl noch einen leeren Schlüssel', () => {
  const {karten,gespeichert} = probe();
  const a = karten('A','',true);
  a.waehlen(0,'Testfarbe');
  assert.equal(karten('B','',true).werte.size,0);
  assert.equal(gespeichert.size,0);
  assert.match(app,/AntwortInhalt\(text: m\.entwurf,[^\n]*live: true\)/);
  assert.match(app,/struct LiveAntwort[^]*AntwortInhalt\(text: t,[^\n]*live: true\)/);
  assert.match(sammler,/guard let gruppe else \{ return FragenSammler\(\) \}/);
});

test('Keine vorzeitige Auswahl oder Texteingabe in noch wachsenden Antworten', () => {
  const {karten,gespeichert} = probe();
  for (const [chat,id,live] of [['A','vorab',true],['A','',false],['','1-1',false],['neu','1-1',false]]) {
    assert.equal(karten(chat,id,live).waehlen(0,'Beispiel'),false);
  }
  assert.equal(gespeichert.size,0);
  assert.match(gruppe,/guard !live, !fragenChat\.isEmpty, fragenChat != "neu", !nachrichtID\.isEmpty else \{ return nil \}/);
  assert.match(karte,/vorschau = gruppe == nil/);
  assert.match(karte,/\.disabled\(vorschau\)/);
  assert.match(karte,/guard !vorschau, !fertig else \{ return \}[^]*sammler\.antworten\[nr\] =/);
  assert.match(karte,/if vorschau[^]*nr == 0[^]*Text\("Antworten, sobald Hubai fertig ist"\)/);
});

test('Gleiche Positions- und Zeitkennung in zwei Chats vermischt keine Mehrfachauswahl', () => {
  const {karten} = probe();
  const a = karten('A','1-1');
  a.waehlen(0,'Orange');
  const b = karten('B','1-1');
  assert.equal(b.werte.size,0);
  b.waehlen(1,'Kreis');
  assert.equal(karten('A','1-1').werte.get(0),'Orange');
  assert.equal(a.werte.has(1),false);
  assert.equal(a.waehlen(0,'Rot'),false);
  assert.equal(a.waehlen(1,'Stern'),true);
  assert.deepEqual([...a.werte.values()],['Orange','Stern']);
  assert.deepEqual([...b.werte.values()],['Kreis']);
  assert.equal(karten('A','2-2').werte.size,0);
  assert.match(gruppe,/FragenGruppe\(chat: fragenChat, nachricht: nachrichtID, teil: teil\)/);
  assert.match(gruppe,/\.id\(fragenGruppe\)/);
  assert.match(karte,/FragenSammler\.fuer\(gruppe\)/);
});

test('Angeheftete Frage und fertige Karte verwenden dieselbe Gruppe, Technik und Nachtrag sind getrennt', () => {
  assert.match(app,/let chat = m\.id\s+let sammler = FragenSammler\.fuer\(FragenGruppe\(chat: chat, nachricht: n\.id\)\)/);
  assert.equal(verlauf.match(/fragenChat: m\.id, nachrichtID: n\.id/g)?.length,4);
  assert.match(verlauf,/t\.technik,[^\n]*nachrichtID: n\.id, teil: "technik"\)/);
  assert.match(verlauf,/t\.rest,[^\n]*nachrichtID: n\.id, teil: "rest"\)/);
  assert.match(gruppe,/\.id\(FrageZiel\(nachricht: nachrichtID, nr: n\)\)/);
  assert.match(gruppe,/FrageKarte\([^\n]*gruppe: fragenGruppe\)/);
  // Zurück an hubai geht die unveränderte Kennung der Nachricht: Mit einem Anhängsel fände der Server die Frage nicht.
  assert.match(karte,/nachricht = gruppe\?\.nachricht/); assert.doesNotMatch(verlauf,/nachrichtID: n\.id \+/);
  assert.match(karte,/if anzahl <= 1 \|\| sammler\.antworten\.count >= anzahl \{\s+let text = gesammelt\s/);
});

test('Geht eine Antwort nicht hinaus, bleibt ihre Karte offen, auch die Zahlung', () => {
  // Es gibt nur einen Weg hinaus, und er sagt, ob etwas angelegt wurde
  assert.equal(inhalt.match(/aktionen\.senden\(/g).length,1);
  assert.match(inhalt,/var senden: \(String, String\?, @escaping \(Bool\) -> Bool\) -> Bool = \{ _, _, _ in false \}/);
  assert.match(karte,/let oeffnen = \{ \[sammler, nr\] \(ueberholt: Bool\) -> Bool in\s+if ueberholt \{ sammler\.antworten = \[:\] \} else \{ sammler\.antworten\[nr\] = nil \}\s+return ueberholt && selbst\s+\}\s+guard aktionen\.senden\(text, nachricht, oeffnen\) else \{ _ = oeffnen\(false\); return \}\s+\}\s+if stil\.neu && t != eigen \{ eigen = "" \}/);
  assert.match(app,/a\.senden = \{ t, frage, abgelehnt in m\.antworten\(t, frage: frage, abgelehnt: abgelehnt\) \}/);
  const antworten = app.slice(app.indexOf('func antworten('), app.indexOf('/// Stopp-Knopf (H5)'));
  assert.match(antworten,/let gesehen = vorgaenge\.contains \{ sichtbar\(\$0\) \} \? nil : nachrichten\.compactMap\(\\\.zeit\)\.max\(\)\s+guard let k = beginnen\(text, gesehen: gesehen, bezug: imProjekt \? frage : nil\) else \{\s+if sendet && !schreibtMit \{ melden\([^\n]*\) \}\s+return false\s+\}\s+if let i = index\(k\) \{ vorgaenge\[i\]\.karteOeffnen = abgelehnt \}\s+Task \{ _ = await ausfuehren\(k\) \}\s+return true/);
  // Lehnt hubai ausdrücklich ab, geht die Karte wieder auf. Der Text kommt dann nicht zusätzlich ins Feld.
  assert.equal(app.match(/karteOeffnen/g).length,3);
  assert.match(app,/let insFeld = e\.zurueck && \(hier \|\| e\.ueberholt\) \? vorgaenge\[i\]\.karteOeffnen\?\(e\.ueberholt\) \?\? true : true\s+if e\.zurueck && \(hier \|\| \(e\.ueberholt && !insFeld\)\) \{[^]*?if hier && !insFeld \{ melden\([^\n]*\) \}\s+if hier && e\.ueberholt \{ Task \{ await laden\(\) \} \}[^\n]*\s+if hier && insFeld \{ zurueckInsFeld\(v, grund: e\.meldung\) \}/);
  // „Schon geantwortet“ klärt auch einen wiederholten Versuch, alles andere bleibt dann unklar
  assert.match(app,/if e\.zurueck && !e\.ueberholt && \(erneut \|\| alt != \.sendet\) \{ e = SendeErgebnis\(zustand: \.unklar/);
  // Steht im Verlauf eine andere Antwort, geht sie vor. Die eigene, gerade verschickte zeigt jede Karte wie angetippt.
  assert.match(karte,/if vonHier, let a = sammler\.antworten\[nr\] \{ return a\.1\.lowercased\(\) \}/);
  assert.match(karte,/var vonHier: Bool \{\s+guard let antwort else \{ return true \}\s+return antwort\.trimmingCharacters\([^\n]*\) == gesammelt\.trimmingCharacters\(/);
  assert.match(karte,/var gesammelt: String \{\s+anzahl <= 1 \? sammler\.antworten\[nr\]\?\.1 \?\? "" : \(0\.\.<anzahl\)\.compactMap/);
});

test('Ändern geht nur, solange von mehreren Fragen noch nichts gesendet ist', () => {
  assert.match(karte,/var aenderbar: Bool \{\s+stil\.neu && !vorschau && anzahl > 1 && antwort == nil && sammler\.antworten\[nr\] != nil && sammler\.antworten\.count < anzahl\s+\}/);
  const taste = karte.slice(karte.indexOf('private var aendernTaste:'));
  assert.match(taste,/guard aenderbar else \{ return \}[^]*if let eigene = eigeneAntwort \{ eigen = eigene \}\s+sammler\.antworten\[nr\] = nil/);
  assert.match(taste,/\.padding\(14\)\.contentShape\(Rectangle\(\)\)\.padding\(-14\)/);
  assert.match(taste,/\.accessibilityLabel\(Text\("Antwort auf Frage \\\(nr \+ 1\) ändern"\)\)/);
});
