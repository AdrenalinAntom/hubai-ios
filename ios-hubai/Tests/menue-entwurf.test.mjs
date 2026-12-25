// Quelltext und synthetisches Modell, keine SwiftUI-Ausführung.
import test from 'node:test';
import { createHash } from 'node:crypto';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const funktion = name => swift.split('private func ' + name + '(')[1]?.split('\n    }')[0].replace(/\s+/g, ' ') ?? '';
const du = funktion('duBlase'), mehr = funktion('aktionsZeileNeu'), wert = funktion('bewerten');
const frei = funktion('menueFrei');
const regeln = [...frei.matchAll(/guard (.*?) else \{ m\.melden\([^)]+\) return false \}/g)]
  .flatMap(m => m[1].split(', '));

test('Beide Ansichten lesen und schreiben chatbezogen, alte unzuordenbare Daumen bleiben unberührt', () => {
  const alt=funktion('aktionsZeile');
  assert.match(alt, /let chat = m.id let stand = m.antwortStand let b = bewertungen.wert\(chat, n.id\)/);
  assert.match(alt, /bewerten\(chat, stand, n, 1\).*bewerten\(chat, stand, n, -1\)/);
  assert.match(mehr, /let chat = m.id let stand = m.antwortStand let eigene = reaktionen\(n\)\.first \{ !\$0\.hubai \}\?\.emoji/);
  assert.match(mehr, /reagieren\(chat, stand, n, "👍"\).*reagieren\(chat, stand, n, "👎"\)/);
  // Merkt sich hubai Reaktionen noch nicht, bleiben die Daumen auf dem iPhone gespeichert.
  assert.match(swift, /if m\.kannReagieren && n\.mitKennung \{ return n\.reaktionen \}\s+let b = bewertungen\.wert\(m\.id, n\.id\)/);
  assert.match(funktion('reagieren'), /guard m\.kannReagieren && n\.mitKennung else \{ bewerten\(chat, stand, n, emoji == "👍" \? 1 : -1\); return \}/);
  assert.match(swift, /@ObservedObject private var bewertungen = ChatBewertungen\.gemeinsam/);
  const archiv=swift.split('private final class ChatBewertungen: ObservableObject {')[1].split('\n}')[0];
  assert.match(archiv,/private static let speicher = "hubaiBewertungenV2"/);
  assert.doesNotMatch(swift,/"hubaiBewertung"/);
  assert.match(archiv,/Data\(SHA256\.hash\(data: Data\(chat\.utf8\)\)\)\.base64EncodedString\(\) \+ "\." \+ id/);
  assert.match(archiv,/werte\?\[schluessel\(chat, id\)\] \?\? 0/);
  assert.match(archiv,/guard var neu = werte else \{ return nil \}[\s\S]*let key = schluessel\(chat, id\)[\s\S]*neu\[key\] = neu\[key\] == w \? nil : w[\s\S]*set\(neu, forKey: Self.speicher\)/);
  assert.doesNotMatch(archiv,/\.text\b|\.anhaenge|HubaiAPI|senden\(|removeObject/);
});

test('Beim Tippen vor dem Speichern Herkunft und Stand prüfen, auch bei A → B → A', () => {
  assert.match(wert,/guard !m.gesperrt, m.geladen, !m.istNeu, .*chat == m.id, stand == m.antwortStand, m.nachrichten.contains\(n\), !verlassen, !seitenleiste else \{ .*return \} guard let neu = bewertungen.umschalten\(chat, n.id, w\)/);
  assert.doesNotMatch(wert,/Task|await|asyncAfter|\.senden\(/);
  const alt={'1-1':1}, speicher={alt};
  const key=(chat,id)=>createHash('sha256').update(chat).digest('base64')+'.'+id;
  for (const zeit of [undefined,1760000000000]) {
    const id='1-'+(zeit ?? 1), a=key('A',id), b=key('B',id);
    assert.notEqual(a,b);
    let zustand={id:'A', stand:1};
    function menue(w) {
      const chat=zustand.id, stand=zustand.stand;
      return () => {
        if (chat!==zustand.id || stand!==zustand.stand) return;
        const k=key(chat,id), werte=speicher.neu??={};
        if (werte[k]===w) delete werte[k]; else werte[k]=w;
      };
    }
    menue(1)();
    const veraltet=menue(-1);
    zustand={id:'B',stand:2};
    veraltet();
    assert.equal(speicher.neu[b],undefined);
    menue(-1)();
    speicher.neu=JSON.parse(JSON.stringify(speicher.neu));
    zustand={id:'A',stand:3};
    veraltet();
    assert.equal(speicher.neu[a],1);
    assert.equal(speicher.neu[b],-1);
    menue(1)();
    assert.equal(speicher.neu[a],undefined);
    assert.equal(speicher.neu[b],-1);
    assert.deepEqual(speicher.alt,{'1-1':1});
  }
});

test('Auch das bisherige Aussehen schützt den Entwurf beim Bearbeiten, Antworten und Bewerten', () => {
  const alt=funktion('aktionsZeile');
  assert.match(alt, /let chat = m.id .*Button \{ guard menueFrei\(chat, n\) else \{ return \} eingabe = "Zu deiner Antwort: "; fokus = true \} label: \{ Label\("Darauf antworten"/);
  assert.match(alt, /"Nicht gut".*bewerten\(chat, stand, n, -1\)/);
  assert.doesNotMatch(du+alt+wert+frei, /!umgebung\.neu \|\| (?:menueFrei|darfEinfuegen)/);
  assert.ok(['!m.offeneSendung','!m.sendet','!entwurfAktiv'].every(r=>regeln.includes(r)));
});

test('Herkunft vor dem Menü, Prüfung im Knopf vor Text und Fokus', () => {
  assert.match(du, /let chat = m.id .*\.contextMenu \{ .*Button \{ guard menueFrei\(chat, n\) else \{ return \} eingabe = text; fokus = true \} label: \{ Label\("Bearbeiten"/);
  assert.match(mehr, /let chat = m.id .*let mehr = Menu .*Button \{ guard menueFrei\(chat, n\) else \{ return \} eingabe = "Zu deiner Antwort: "; fokus = true \} label: \{ Label\("Antworten"/);
  assert.match(mehr, /let daumen = Button \{ reagieren\(chat, stand, n, "👍"\) \}/);
  assert.match(mehr, /Button \{ reagieren\(chat, stand, n, "👎"\) \} label: \{ Label\("Nicht gut"/);
  assert.match(funktion('reagieren'), /guard !m\.gesperrt, m\.geladen, chat == m\.id, m\.nachrichten\.contains\(n\), !verlassen, !seitenleiste else \{ .*return \}.*if !weg, emoji == "👎", menueFrei\(chat, n\) \{ eingabe = "Das war nicht gut, weil "; fokus = true \}/);
  assert.match(wert, /if neu == -1 && menueFrei\(chat, n\) \{ eingabe = "Das war nicht gut, weil "; fokus = true \}/);
  assert.match(frei, /return false \} return true$/);
  assert.doesNotMatch(frei, /(?:\w+ = [^=]|Task|await|asyncAfter|senden\()/);
  assert.match(swift, /var wechselGesperrt: Bool \{\s*umgebung.neu && \(m.sendet \|\| entwurfAktiv\)/);
  assert.match(swift, /var entwurfAktiv: Bool \{\s*!eingabe.isEmpty \|\| !anhangEntwuerfe.isEmpty \|\| !links.isEmpty \|\| hochladend > 0 \|\| mic.hoert \|\| mic.prueft/);
});

// Die tatsächlich im Swift-Guard gefundenen Bedingungen auf den Tippzustand anwenden.
const sperren = ['verlassen','seitenleiste','fokus','ausSprache','druck.aktiv',
  'mikroBeruehrt','sprachmodus','m.laedtHoch','fotosAuf','dateienAuf','kameraAuf','vorschlagSendet','m.belegt'];
function oeffnen(s, aktion) {
  const chat = s.id;
  return () => {
    if (typeof aktion === 'number') {
      if (s.id!==chat || !chat.trim() || chat==='neu' || s.verlassen || s.seitenleiste || s.laedt || s.entfernt || s.gesperrt) {
        s.hinweis=true; return;
      }
      s.wert = s.wert === aktion ? 0 : aktion;
      if (s.wert !== -1) return;
    }
    const erlaubt = {
      '!chat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty': !!chat.trim(),
      'chat == m.id': chat === s.id, '!m.istNeu': s.id !== 'neu', 'm.geladen': !s.laedt,
      'm.nachrichten.contains(nachricht)': !s.entfernt,
      'entwurfFehler == nil': !s.fehler, 'auswahl.isEmpty': !s.auswahl, 'm.entwurf.isEmpty': !s.live,
      '!entwurfAktiv': !(s.text || s.datei || s.foto || s.upload || s.hoert || s.prueft),
      '!m.offeneSendung': !s.offen, '!m.sendet': !s.sendet,
      ...Object.fromEntries(sperren.map(k => ['!' + k, !s[k]]))
    };
    if (!regeln.every(r => erlaubt[r])) { s.hinweis = true; return; }
    s.text = aktion === -1 ? 'Das war nicht gut, weil ' : aktion;
    s.fokus = true;
  };
}

const leer = () => ({ id: 'A', text: '', fokus: false, wert: 0 });
const aktionen = ['Original', 'Zu deiner Antwort: ', -1];
test('Auch nach Öffnen bleiben Text, Anlagen, Fehler und Fokus erhalten', () => {
  const faelle = [' ', '\n', 'Entwurf', 'a\nb'].flatMap(text => [{text}, {text, datei:true}]);
  for (const k of [...sperren,'laedt','entfernt','auswahl','live','datei','foto','upload','hoert','prueft','offen','sendet'])
    faelle.push({[k]:true});
  faelle.push({id:'B'}, {fehler:'Fehler'}, {fokus:true, text:'x', fehler:'Fehler'});
  for (const aktion of aktionen) for (const neu of faelle) {
    const s = leer(), tippen = oeffnen(s, aktion);
    Object.assign(s, neu);
    const vorher = {...s};
    tippen();
    const aktuell=!(neu.id || neu.verlassen || neu.seitenleiste || neu.laedt || neu.entfernt);
    assert.deepEqual(s, {...vorher, hinweis:true, wert:aktion === -1 && aktuell ? -1 : 0});
  }
});

test('Unbekannter Chat, freies Feld, erneuter Tipp und Bewertung', () => {
  for (const id of ['', ' ', 'neu']) {
    const s = {...leer(), id};
    oeffnen(s, 'Original')();
    assert.deepEqual(s, {...leer(), id, hinweis:true});
  }
  for (const aktion of aktionen) {
    const s = {...leer(), text:'vorher'}, tippen = oeffnen(s, aktion);
    s.text = '';
    tippen();
    const text = aktion === -1 ? 'Das war nicht gut, weil ' : aktion;
    assert.deepEqual(s, {...leer(), text, fokus:true, wert:aktion === -1 ? -1 : 0});
    tippen();
    assert.deepEqual(s, {...leer(), text, fokus:true, ...(aktion === -1 ? {} : {hinweis:true})});
  }
  const s = leer(), gut = oeffnen(s, 1);
  gut();
  assert.deepEqual(s, {...leer(), wert:1});
  gut();
  assert.deepEqual(s, leer());
});
