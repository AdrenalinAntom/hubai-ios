// Quelltext und synthetisches Modell, keine SwiftUI-Ausführung.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const funktion = name => swift.split('private func ' + name + '(')[1]?.split('\n    }')[0].replace(/\s+/g, ' ') ?? '';
const du = funktion('duBlase'), mehr = funktion('aktionsZeileNeu'), wert = funktion('bewerten');
const frei = funktion('menueFrei');
const regeln = [...frei.matchAll(/guard (.*?) else \{ m\.melden\("[^"]+"\) return false \}/g)]
  .flatMap(m => m[1].split(', '));

test('Auch das bisherige Aussehen schützt den Entwurf beim Bearbeiten, Antworten und Bewerten', () => {
  const alt=funktion('aktionsZeile');
  assert.match(alt, /let chat = m.id .*Button \{ guard menueFrei\(chat, n\) else \{ return \} eingabe = "Zu deiner Antwort: "; fokus = true \} label: \{ Label\("Darauf antworten"/);
  assert.match(alt, /"Nicht gut".*bewerten\(n.id, -1\) \{ menueFrei\(chat, n\) \}/);
  assert.doesNotMatch(du+alt+wert+frei, /!umgebung\.neu \|\| (?:menueFrei|darfEinfuegen)/);
  assert.ok(['!versand','!m.sendet','!entwurfAktiv'].every(r=>regeln.includes(r)));
});

test('Herkunft vor dem Menü, Prüfung im Knopf vor Text und Fokus', () => {
  assert.match(du, /let chat = m.id .*\.contextMenu \{ .*Button \{ guard menueFrei\(chat, n\) else \{ return \} eingabe = text; fokus = true \} label: \{ Label\("Bearbeiten"/);
  assert.match(mehr, /let chat = m.id .*let mehr = Menu .*Button \{ guard menueFrei\(chat, n\) else \{ return \} eingabe = "Zu deiner Antwort: "; fokus = true \} label: \{ Label\("Darauf antworten"/);
  assert.match(mehr, /Button \{ bewerten\(n.id, 1\) \} label: \{ Label\("Gut"/);
  assert.match(mehr, /Button \{ bewerten\(n.id, -1\) \{ menueFrei\(chat, n\) \} \} label: \{ Label\("Nicht gut"/);
  assert.match(wert, /bewertung\[id\] = bewertung\[id\] == w \? 0 : w UserDefaults.* if bewertung\[id\] == -1 && darfEinfuegen\(\) \{ eingabe = "Das war nicht gut, weil "; fokus = true \}/);
  assert.match(frei, /return false \} return true$/);
  assert.doesNotMatch(frei, /(?:\w+ = [^=]|Task|await|asyncAfter|senden\()/);
  assert.match(swift, /var wechselGesperrt: Bool \{\s*umgebung.neu && \(versand \|\| m.sendet \|\| entwurfAktiv\)/);
  assert.match(swift, /var entwurfAktiv: Bool \{\s*!eingabe.isEmpty \|\| !anhangEntwuerfe.isEmpty \|\| hochladend > 0 \|\| mic.hoert \|\| mic.prueft/);
});

// Die tatsächlich im Swift-Guard gefundenen Bedingungen auf den Tippzustand anwenden.
const sperren = ['wechselt','verlassen','seitenleiste','fokus','ausSprache','druck.aktiv',
  'mikroBeruehrt','sprachmodus','m.laedtHoch','fotosAuf','dateienAuf','kameraAuf','vorschlagSendet','m.laeuft'];
function oeffnen(s, aktion) {
  const chat = s.id;
  return () => {
    if (typeof aktion === 'number') {
      s.wert = s.wert === aktion ? 0 : aktion;
      if (s.wert !== -1) return;
    }
    const erlaubt = {
      '!chat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty': !!chat.trim(),
      'chat == m.id': chat === s.id, '!m.istNeu': s.id !== 'neu', 'm.geladen': !s.laedt,
      'm.nachrichten.contains(nachricht)': !s.entfernt, 'wechselZiel == nil': !s.ziel,
      'entwurfFehler == nil': !s.fehler, 'auswahl.isEmpty': !s.auswahl, 'm.entwurf.isEmpty': !s.live,
      '!entwurfAktiv': !(s.text || s.datei || s.foto || s.upload || s.hoert || s.prueft),
      '!versand': !s.versand, '!m.sendet': !s.sendet,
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
  for (const k of [...sperren,'ziel','laedt','entfernt','auswahl','live','datei','foto','upload','hoert','prueft','versand','sendet'])
    faelle.push({[k]:true});
  faelle.push({id:'B'}, {fehler:'Fehler'}, {fokus:true, text:'x', fehler:'Fehler'});
  for (const aktion of aktionen) for (const neu of faelle) {
    const s = leer(), tippen = oeffnen(s, aktion);
    Object.assign(s, neu);
    const vorher = {...s};
    tippen();
    assert.deepEqual(s, {...vorher, hinweis:true, wert:aktion === -1 ? -1 : 0});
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
