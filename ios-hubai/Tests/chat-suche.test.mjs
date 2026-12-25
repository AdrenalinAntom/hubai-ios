// Quellprüfungen und synthetisches Ablaufmodell. Kein SwiftUI-Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift=readFileSync(new URL('../Hubai/ChatExtras.swift',import.meta.url),'utf8');
const modell=swift.slice(swift.indexOf('final class ChatListe:'),swift.indexOf('struct ChatSeitenleiste:'));
const sicht=swift.slice(swift.indexOf('struct ChatSeitenleiste:'),swift.indexOf('// MARK: - Sprachmodus'));
const neueListe=sicht.slice(sicht.indexOf('// MARK: Neues Aussehen'),sicht.indexOf('// MARK: Altes Aussehen'));
const alteListe=sicht.slice(sicht.indexOf('// MARK: Altes Aussehen'));
test('Neue Liste: eine Zeile je Chat, Projekt und Lauf, jede öffnet dieselbe Chat-Ansicht',()=>{
  assert.match(neueListe,/private func titel\([^\n]*\{\s+Text\(verbatim: t\)[^\n]*\.lineLimit\(schriftgrad\.isAccessibilitySize \? 2 : 1\)\.truncationMode\(\.tail\)/);
  assert.match(neueListe,/zeile\(hier: ChatOrt\(aktuell\)\.pid == info\.id\) \{ waehlen\("projekt:" \+ info\.id, info\.name\) \}/);
  assert.match(neueListe,/zeile\(hier: hier\) \{ waehlen\(c\.id, c\.titel\) \}/);
  assert.match(neueListe,/if let ort \{ waehlen\(ort, l\.titel\) \} else \{ gehe\(\["b": "live", "hb": 1\]\) \}/);
  assert.doesNotMatch(neueListe,/"b": "projekte"/,'kein Umweg über die Projektseite im Web');
  // Der ganze Titel steht im Menü der Zeile
  assert.match(neueListe,/\.contextMenu \{[^]*?Section \{ chatMenue\([^\n]*\) \} header: \{ Text\(verbatim: c\.titel\) \}/);
  assert.match(neueListe,/klein\(KiFarbe\.wann\(c\.zeit\), hier: hier\)\.fixedSize\(\)/);
});

test('Neue Liste ohne Knopfsammlung: „Chats“, Stift und Suche, keine Fußzeile und keine Erklärtexte',()=>{
  const kopf=sicht.slice(sicht.indexOf('var body: some View'),sicht.indexOf('suchfeld\n'));
  assert.match(kopf,/if neu \{[^]*Text\("Chats"\)[^]*\.accessibilityAddTraits\(\.isHeader\)[^]*Button \{ waehlen\("neu", ""\) \}[^]*\.frame\(width: 44, height: 44\)\.contentShape\(Rectangle\(\)\)[^]*\.accessibilityLabel\("Neuer Chat"\)/);
  assert.match(sicht,/if !neu \{ fusszeile \}/);
  assert.doesNotMatch(neueListe,/aktion\(|"Aussehen"|"Zur App"|Live & Verlauf/);
  for (const s of ['"Zur App"','paintbrush','square.grid.2x2','aktion("waveform", "Sprachmodus"']) assert.ok(alteListe.includes(s),s);
});

test('Zeilen und „Suche löschen“ haben eine Tippfläche von 44 Punkten',()=>{
  assert.match(neueListe,/\.frame\(maxWidth: \.infinity, minHeight: 44, alignment: \.leading\)[^]*?\.contentShape\(Rectangle\(\)\)/);
  assert.match(sicht,/\.frame\(minHeight: neu \? 44 : nil\)/);
  assert.match(sicht,/Image\(systemName: "xmark\.circle\.fill"\)[^\n]*\s+\.frame\(width: neu \? 44 : nil, height: neu \? 44 : nil\)\.contentShape\(Rectangle\(\)\)\s+\}\s+\.accessibilityLabel\("Suche löschen"\)/);
});

test('Suche findet auch Projekte beim Namen',()=>{
  assert.match(sicht,/if neu \{ ForEach\(liste\.passendeProjekte\) \{ p in projektZeile\(p\) \} \}/);
  assert.match(sicht,/suchhinweis\(leer: t\.isEmpty && !\(neu && !liste\.passendeProjekte\.isEmpty\)\)/);
  assert.match(modell,/var passendeProjekte: \[ProjektInfo\] \{/);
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
  const abruf=modell.split('func trefferLaden')[1].split(/\r?\n    \}/)[0];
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
