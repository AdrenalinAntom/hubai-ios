// Quellprüfungen und synthetisches Ablaufmodell. Kein SwiftUI-Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift=readFileSync(new URL('../Hubai/ChatExtras.swift',import.meta.url),'utf8');
const modell=swift.slice(swift.indexOf('final class ChatListe:'),swift.indexOf('struct ChatSeitenleiste:'));
const sicht=swift.slice(swift.indexOf('struct ChatSeitenleiste:'),swift.indexOf('extension ChatSeitenleiste'));
test('Chat-, Projekt- und Lauftitel haben dieselbe kompakte Vorschau, bisherige Ansicht eine Zeile',()=>{
  const seite=swift.slice(swift.indexOf('struct ChatSeitenleiste:'),swift.indexOf('// MARK: - Sprachmodus'));
  const titel=sicht.slice(sicht.indexOf('private func listenTitel'),sicht.indexOf('private func titelAnzeigen'));
  assert.match(titel,/if neu \{[^]*Text\(verbatim: titel\)[^]*\.lineLimit\(schriftgrad\.isAccessibilitySize \? 3 : 2\)[^]*\.truncationMode\(\.middle\)[^]*else \{\s*Text\(titel\)[^\n]*\.lineLimit\(1\)/);
  for(const name of ['info.name','c.titel','l.titel']) {
    assert.ok(seite.includes('listenTitel('+name),name);
    assert.ok(seite.includes('titelAnzeigen('+name),name);
  }
  assert.match(sicht,/if neu \{ titelAnzeigen\(c\.titel, projekt: info\?\.name\) \}\s*Button \{ neuerName = c\.titel/);
  assert.match(sicht,/gruppenLauf\(l, projekt: gruppe\.projekt\)/);
  assert.match(sicht,/laufZeile\(l, info: info\)\s*\.contextMenu \{ titelAnzeigen\(l\.titel, projekt: projekt\?\.name \?\? info\?\.name\)/);
  assert.match(sicht,/else \{ ForEach\(liste\.laeufe\) \{ l in laufZeile\(l\) \} \}/);
  assert.match(seite,/waehlen\(c\.id, c\.titel\)/);
  assert.match(seite,/gehe\(\["b": "projekte", "pid": info\.id\]\)/);
  assert.match(seite,/if let c = l\.chat \{ waehlen\(c, l\.titel\) \}/);
});

test('Vollständiger Titel vor der Auswahl ist rein lesend und übernimmt den Originaltext',()=>{
  const details=sicht.slice(sicht.indexOf('private func titelAnzeigen'),sicht.indexOf('private func seitenSymbol'));
  assert.match(details,/titelDetails = TitelDetails\(titel: titel, projekt: projekt\)/);
  assert.match(sicht,/\.sheet\(item: \$titelDetails\) \{ [^}]*titelAnsicht/);
  assert.match(details,/ScrollView \{[^]*Text\(verbatim: eintrag\.titel\)[^]*Text\(verbatim: projekt\)/);
  assert.match(details,/Button\("Fertig"\) \{ titelDetails = nil \}/);
  assert.doesNotMatch(details,/prefix\(|suffix\(|\.lineLimit\(\d|URL\(|\.onTapGesture|gehe\(|waehlen\(|Task \{|liste\.|\.suchen\(|UIPasteboard|\.trimmingCharacters/);
});

test('Leeren und beide Symbolziele haben eine eigene Tippfläche im neuen Aussehen',()=>{
  assert.match(sicht,/if neu \{\s*Image\(systemName: name\)[^}]*\.frame\(width: 44, height: 44\)\s*\.contentShape\(Rectangle\(\)\)\s*\} else \{\s*Image\(systemName: name\)/);
  for(const [ziel,symbol,name] of [
    ['liste.suchen("")','xmark.circle.fill','Suche löschen'],
    ['gehe(["b": "aussehen"])','paintbrush','Aussehen'],
    ['gehe(["b": "hubai"])','square.grid.2x2','Hubai: Chats, Projekte, Live'],
  ]){
    const taste='Button { '+ziel+' } label: { seitenSymbol("'+symbol+'") }';
    const start=sicht.indexOf(taste);
    assert.ok(start>=0,symbol);
    assert.ok(sicht.slice(start+taste.length).trimStart().startsWith('.accessibilityLabel("'+name+'")'),name);
  }
  assert.match(sicht,/\.focused\(\$suchFokus\)[^\n]*\n\s*\.frame\(minHeight: neu \? 44 : nil\)/);
  assert.match(sicht,/\.padding\(\.vertical, neu \? 0 : 10\)/);
});

test('Zur App bleibt bei Platzmangel bedienbar und kurze Listeneinträge haben Mindesthöhe',()=>{
  assert.match(sicht,/Button \{ gehe\(\["b": "start"\]\) \} label: \{\s*if neu \{\s*ViewThatFits\(in: \.horizontal\)[^]*Label\("Zur App"[^]*\.fixedSize\(\)[^]*Text\("Zur App"\)[^]*\.fixedSize\(\)[^]*Image\(systemName: "house"\)[^]*\.frame\(minWidth: 44, minHeight: 44\)[^]*\.accessibilityLabel\("Zur App"\)[^]*else \{\s*Label\("Zur App"/);
  assert.match(sicht,/HStack\(spacing: neu \? 6 : 18\)/);
  assert.match(sicht,/\.layoutPriority\(neu \? 1 : 0\)\s*Spacer\(minLength: neu \? 0 : nil\)/);
  assert.match(sicht,/\.padding\(\.horizontal, neu \? 12 : 18\)\.padding\(\.vertical, neu \? 4 : 14\)/);
  const aktion=sicht.slice(sicht.indexOf('private func aktion'),sicht.indexOf('private func projektZeile'));
  assert.match(aktion,/Text\(t\)[^\n]*\.lineLimit\(neu \? nil : 1\)/);
  const lauf=swift.slice(swift.indexOf('func laufZeile'),swift.indexOf('// MARK: - Sprachmodus'));
  for(const block of [aktion,lauf]) assert.match(block,/\.frame\(minHeight: neu \? 44 : nil\)\s*\.contentShape\(Rectangle\(\)\)/);
});

test('Änderung und Leeren entwerten alte Antworten, identische Eingaben starten keine neue Suche',()=>{
  assert.match(modell,/func suchen\(_ text: String\) \{\s*guard !text\.utf8\.elementsEqual\(suchtext\.utf8\) else \{ return \}\s*suchtext = text\s*sucheAktualisieren\(\)/);
  assert.match(modell,/func sucheAktualisieren\(\) \{[^}]*suchstand = \.wartet[^}]*suchlauf = UUID\(\)/);
  assert.match(sicht,/Button \{ liste\.sucheAktualisieren\(\) \} label: \{\s*Text\("Erneut versuchen"\)/);
  assert.match(sicht,/set: \{ liste\.suchen\(\$0\) \}/);
  assert.match(sicht,/Button \{ liste\.suchen\(""\) \}/);
  assert.match(sicht,/let suchlauf = liste\.suchlauf/);
  assert.match(sicht,/\.task\(id: suchlauf\) \{ await liste\.trefferLaden\(suchlauf\) \}/);
  assert.doesNotMatch(sicht,/Task \{ await liste\.suchen/);
});

test('Vor und nach der Netzantwort zählen Suchlauf und Abbruch, auch bei leerem Ergebnis',()=>{
  const abruf=modell.slice(modell.indexOf('func trefferLaden'),modell.indexOf('func anheften'));
  const [vor,nach]=abruf.split('await HubaiAPI.post("chats", ["suche":');
  assert.match(vor,/count >= 2[\s\S]*Task\.sleep\(nanoseconds: 300_000_000\)[\s\S]*!Task\.isCancelled, id == suchlauf/);
  assert.match(nach,/guard !Task\.isCancelled, id == suchlauf else \{ return \}/);
  assert.match(nach,/j\["gespraeche"\] as\? \[\[String: Any\]\][\s\S]*suchstand = \.fehler[\s\S]*suchstand = \.fertig\(Self\.eintraege\(j\)\)/);
  assert.doesNotMatch(nach,/if !\w+\.isEmpty/);
  assert.match(sicht,/case \.wartet:[\s\S]*case \.fehler:[\s\S]*Erneut versuchen[\s\S]*case \.fertig:[\s\S]*Nichts gefunden/);
  assert.match(modell,/if nachAenderung[^\n]*sucheAktualisieren\(\)/);
});

test('Ablaufmodell für vertauschte Antworten, Leeren, Abbruch, Ausfall und neue Suche',()=>{
  let lauf=0,anzeige,anfragen=0,text;
  const setzen=(q,manuell=false)=>{
    if(!manuell && text===q)return;
    text=q;
    const id=++lauf;
    const aktiv=q.trim().length>=2;
    anzeige=aktiv?'wartet':'Übersicht';
    return ()=>{
      if(!aktiv || id!==lauf) return;
      anfragen++;
      return (treffer,abbruch=false)=>{
        if(abbruch || id!==lauf) return;
        anzeige=treffer??'Fehler';
      };
    };
  };
  const kurz=setzen('Pl'),weiter=setzen('Pla'),aktuell=setzen('Plan');
  kurz();weiter();
  const a=aktuell();
  assert.equal(anfragen,1);
  assert.equal(setzen('Plan'),undefined);
  assert.equal(anfragen,1);
  const b=setzen('Reise')();
  b(['Reise']);a(['Plan']);
  assert.deepEqual(anzeige,['Reise']);
  const c=setzen('Plan')();
  setzen('')();c(['Plan']);
  assert.equal(anzeige,'Übersicht');
  const d=setzen('Plan')();
  setzen('P')();d(null);
  assert.equal(anzeige,'Übersicht');
  const e=setzen('Plan')();
  setzen('Reise')();
  const f=setzen('Plan')();
  f([]);e(['Plan alt']);
  assert.deepEqual(anzeige,[]);
  setzen('Plan',true)()(null);
  assert.equal(anzeige,'Fehler');
  setzen('Plan',true)()(['veraltet'],true);
  assert.equal(anzeige,'wartet');
  setzen('Plan',true)()(['Plan neu']);
  assert.deepEqual(anzeige,['Plan neu']);
});
