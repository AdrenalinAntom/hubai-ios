// Quellprüfungen, Swift-Suchmodell und synthetische Antworten. Kein SwiftUI-Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';

const swift=readFileSync(new URL('../Hubai/ChatExtras.swift',import.meta.url),'utf8');
const modell=swift.slice(swift.indexOf('final class ChatListe:'),swift.indexOf('struct ChatSeitenleiste:'));
const sicht=swift.slice(swift.indexOf('struct ChatSeitenleiste:'),swift.indexOf('// MARK: - Sprachmodus'));
const neueListe=sicht.slice(sicht.indexOf('// MARK: Neues Aussehen'),sicht.indexOf('// MARK: Altes Aussehen'));
const alteListe=sicht.slice(sicht.indexOf('// MARK: Altes Aussehen'));
const bausteine=readFileSync(new URL('../Hubai/Bausteine.swift',import.meta.url),'utf8');
const zeile=bausteine.slice(bausteine.indexOf('struct ListenZeile:'),bausteine.indexOf('// MARK: - Umschalter'));

test('Bei Chats nur Chats, bei Projekten nur Projekte, Threads sehen genauso aus',()=>{
  assert.match(neueListe,/if let threads \{ threadZeilen\(threads\) \}\s+else if zeigtProjekte \{ projektZeilen \}\s+else \{ chatZeilen \}/);
  assert.equal(neueListe.match(/ListenZeile\(/g).length,6,'Lokaler Projektchat, weitere Hinweise, Bereichsthread, Thread, Projekt, Chat. Hauptkoordinator steht einmal im Kopf');
  assert.equal(neueListe.match(/ListenZeile\(titel: "Mehr anzeigen", marken: weitere/g).length,1);
  assert.match(neueListe,/waehlen\("projekt:" \+ pid \+ "\/" \+ t\.id, t\.titel\)/);
  assert.match(neueListe,/waehlen\("projekt:" \+ p\.id, p\.name\)/);
  assert.match(neueListe,/waehlen\(c\.id, c\.titel\)/);
  assert.doesNotMatch(neueListe,/gehe\(|abschnitt\(|"Läuft|ProjektIcon|KiFarbe|Gestern|wann\(/,'keine Abschnitte, Symbole, KI-Punkte, Uhrzeiten');
  // Der ganze Titel steht im Menü der Zeile
  assert.match(neueListe,/\.contextMenu \{[^]*?Section \{ chatMenue\([^\n]*\) \} header: \{ Text\(verbatim: c\.titel\) \}/);
});

test('Eine Zeile zeigt Titel, Kugel, eine Zahl und höchstens einen dünnen Balken',()=>{
  assert.match(zeile,/Text\(verbatim: titel\)[^]*if let p = marken\.prozent \{ DuennerBalken[^]*if marken\.laeuft \{ PulsKugel[^]*MarkenZahl\(marken: marken, stil: stil\)/);
  assert.equal(zeile.match(/Text\(verbatim: /g).length,3,'Titel, Textstelle der Suche, Ansage');
  assert.match(bausteine,/fehler > 0 \? \(\.fehler, fehler\) : frage > 0 \? \(\.frage, frage\) : neu > 0 \? \(\.neu, neu\) : nil/,'rot vor gelb vor blau');
  assert.match(zeile,/\.accessibilityValue\(marken\.gesprochen\)/);
  // Was er gerade ansieht, ist gesehen
  assert.match(neueListe,/var marken = c\.id == aktuell \? Marken\(frage: c\.marken\.frage\) : c\.marken/);
});

test('Kopf der Liste: Umschalter mit Zahlen und „+“, das zum gewählten Bereich passt',()=>{
  assert.match(neueListe,/ListenUmschalter\([^]*chatsMarken: liste\.chatsMarken, projekteMarken: liste\.projekteMarken/);
  assert.match(neueListe,/threads != nil \? "Neuer Thread" : zeigtProjekte \? "Neues Projekt" : "Neuer Chat"/);
  assert.match(sicht,/var zeigtProjekte: Bool \{ projekteAuf \?\? \(ChatOrt\(aktuell\)\.pid != nil\) \}/);
  assert.match(sicht,/if !neu \{ fusszeile \}/);
  assert.doesNotMatch(neueListe,/aktion\(|"Aussehen"|"Zur App"|Live & Verlauf/);
  for (const s of ['"Zur App"','paintbrush','square.grid.2x2','aktion("waveform", "Sprachmodus"']) assert.ok(alteListe.includes(s),s);
});

test('Alle Chats sind gleich da, Angeheftetes zuerst, „Mehr anzeigen“ nur unter fünfzig',()=>{
  assert.match(modell,/var geordnet: \[ChatEintrag\] \{ chats\.filter\(\\\.angeheftet\) \+ chats\.filter \{ !\$0\.angeheftet \} \}/);
  assert.match(sicht,/chatAnzahl = 50/);assert.match(sicht,/projektAnzahl = 50/);
  assert.match(neueListe,/mehr\(alle\.count > chatAnzahl\) \{ chatAnzahl \+= 50 \}/);
  assert.match(neueListe,/mehr\(alle\.count > projektAnzahl\) \{ projektAnzahl \+= 50 \}/);
});

test('Neues Projekt: bei Funkstille erst nachsehen, ob es schon angelegt ist',()=>{
  const f=sicht.split('private func projektAnlegen(')[1].split('\n    }\n')[0];
  assert.match(f,/guard !name\.isEmpty else \{ return \}/);
  assert.equal(f.match(/HubaiAPI\.post/g).length,1,'nie von selbst noch einmal');
  assert.match(f,/catch \{[^]*await liste\.laden\(\)\s+projektFehler = liste\.projekte\.contains \{ \$0\.name == name \}/);
});

test('Zeilen und „Suche löschen“ haben eine Tippfläche von 44 Punkten',()=>{
  assert.match(zeile,/\.frame\(maxWidth: \.infinity, minHeight: 56, alignment: \.leading\)[^]*?\.contentShape\(Rectangle\(\)\)/);
  assert.match(sicht,/\.frame\(minHeight: neu \? 44 : nil\)/);
  assert.match(sicht,/Image\(systemName: "xmark\.circle\.fill"\)[^\n]*\s+\.frame\(width: neu \? 44 : nil, height: neu \? 44 : nil\)\.contentShape\(Rectangle\(\)\)\s+\}\s+\.accessibilityLabel\("Suche löschen"\)/);
});

test('Suche gilt für das, was gerade zu sehen ist',()=>{
  assert.match(sicht,/if neu \{ kopf \}\s+if !neu \|\| threads == nil \{ suchfeld \}\s+zeilen\(laufSichtbar\)/);
  assert.match(sicht,/let chatsSuchen = !neu \|\| \(threads == nil && !zeigtProjekte\)/);
  assert.match(neueListe,/let sucht = liste\.sucht\s+let alle = sucht \? liste\.passendeProjekte\.map \{ ProjektGruppe\(haupt: \$0\) \} : liste\.projektGruppen/);
  assert.match(neueListe,/let sichtbar = auswahl\.zeilen\(alle, bis: projektAnzahl\)/);
  assert.match(neueListe,/let treffer = liste\.treffer, alle = treffer \?\? liste\.geordnet/);
  assert.match(neueListe,/projekteAuf = \$0; aufgetreten = true; suchFokus = false; liste\.suchen\(""\)/);
  assert.match(modell,/var passendeProjekte: \[ProjektInfo\] \{\s+guard sucht else \{ return \[\] \}\s+let s = begriff\s+return projekte\.filter \{ \$0\.name\.localizedCaseInsensitiveContains\(s\) \}/);
  assert.match(modell,/var treffer: \[ChatEintrag\]\? \{\s+guard sucht else \{ return nil \}/);
  assert.doesNotMatch(neueListe.split('private var projektZeilen:')[1].split('private var chatZeilen:')[0],/liste\.treffer|HubaiAPI/);
  const teilen=readFileSync(new URL('../Hubai/Geteiltes.swift',import.meta.url),'utf8');
  assert.match(teilen,/\.task\(id: suchlauf\) \{ await liste\.trefferLaden\(suchlauf, chats: !zeigtProjekte\) \}/);
  assert.match(teilen,/let sucht = liste\.sucht, alle = sucht \? liste\.passendeProjekte : liste\.projektListe/);
});

test('Änderung und Leeren entwerten alte Antworten, identische Eingaben starten keine neue Suche',()=>{
  assert.match(modell,/func suchen\(_ text: String\) \{\s*guard !text\.utf8\.elementsEqual\(suchtext\.utf8\) else \{ return \}\s*suchtext = text\s*sucheAktualisieren\(\)/);
  assert.match(modell,/func sucheAktualisieren\(\) \{[^}]*suchstand = \.wartet[^}]*suchlauf = UUID\(\)/);
  assert.match(sicht,/Button \{ liste\.sucheAktualisieren\(\) \} label: \{\s*Text\(neu \? "Nochmal" : "Erneut versuchen"\)/);
  assert.match(sicht,/set: \{ liste\.suchen\(\$0\) \}/);
  assert.match(sicht,/Button \{ liste\.suchen\(""\) \}/);
  assert.match(sicht,/let suchlauf = liste\.suchlauf/);
  assert.match(sicht,/\.task\(id: suchlauf\) \{ await liste\.trefferLaden\(suchlauf, chats: chatsSuchen\) \}/);
  assert.doesNotMatch(sicht,/Task \{ await liste\.suchen/);
});

test('Vor und nach der Netzantwort zählen Suchlauf und Abbruch, auch bei leerem Ergebnis',()=>{
  const abruf=modell.split('func trefferLaden')[1].split(/\r?\n    \}/)[0];
  const [vor,nach]=abruf.split('await HubaiAPI.post("chats", ["suche":');
  assert.match(modell,/var sucht: Bool \{ begriff\.count >= 2 \}/);
  assert.match(vor,/guard chats, sucht, id == suchlauf else \{ return \}\s+let s = begriff[\s\S]*Task\.sleep\(nanoseconds: 300_000_000\)[\s\S]*!Task\.isCancelled, id == suchlauf/);
  assert.match(nach,/guard !Task\.isCancelled, id == suchlauf else \{ return \}/);
  assert.match(nach,/j\["gespraeche"\] as\? \[\[String: Any\]\][\s\S]*suchstand = \.fehler[\s\S]*suchstand = \.fertig\(Self\.eintraege\(j\)\)/);
  assert.doesNotMatch(nach,/if !\w+\.isEmpty/);
  assert.match(sicht,/case \.wartet:[\s\S]*case \.fehler:[\s\S]*Nochmal[\s\S]*case \.fertig:[\s\S]*Nichts gefunden/);
  assert.match(modell,/if nachAenderung[^\n]*sucheAktualisieren\(\)/);
});

test('Projektname im geschlossenen Zweig bleibt lokal. Leeren stellt die Gruppe wieder her, Chatabruf erst im Chat',t=>{
  const projekte=readFileSync(new URL('../Gemeinsam/ProjektInfo.swift',import.meta.url),'utf8').split('#if canImport')[0];
  const suche=modell.slice(modell.indexOf('enum Suchstand'),modell.indexOf('@Published private(set) var laeufe:')).replaceAll('@Published ','');
  const laden=modell.slice(modell.indexOf('func suchen(_')).split(/\r?\n\}/)[0];
  const auswahl=swift.slice(swift.indexOf('struct ProjektAuswahl {'),swift.indexOf('@MainActor\nfinal class ChatListe:'));
  const probe=[
    'import Foundation', 'struct Marken { let laeuft: Bool }', auswahl,
    'struct ChatEintrag { let titel: String }',
    '@MainActor enum HubaiAPI { static var anfragen: [String] = []',
    'static func post(_ art: String, _ d: [String:Any]) async throws -> [String:Any] {',
    'precondition(art == "chats"); anfragen.append(d["suche"] as! String); return ["gespraeche":[["id":"1"]]] } }',
    '@MainActor final class Liste { var chats: [ChatEintrag] = []',
    'let projekte = [ProjektInfo(id:"p",name:"Werkstatt"),ProjektInfo(id:"t",name:"Suche verbessern",bereichVon:"p")]',
    'static func eintraege(_ j: [String:Any]) -> [ChatEintrag] { [ChatEintrag(titel:"Treffer")] }',
    suche,laden,'}',
    '@main struct Probe { @MainActor static func main() async {',
    'let l = Liste(); var w = ProjektAuswahl()',
    'func ids() -> [String] { let alle = l.sucht ? l.passendeProjekte.map { ProjektGruppe(haupt:$0) } : ProjektGruppe.aus(l.projekte)',
    'return w.zeilen(alle,bis:50).map { $0.id } }',
    'precondition(ids() == ["p"])',
    'l.suchen("  s  "); precondition(ids() == ["p"])',
    'l.suchen("  SUche  "); let alt = l.suchlauf; await l.trefferLaden(alt,chats:false)',
    'precondition(ids() == ["t"] && HubaiAPI.anfragen.isEmpty)',
    'l.suchen("werk"); precondition(ids() == ["p"])',
    'l.suchen("nichts"); precondition(ids().isEmpty)',
    'l.suchen(""); precondition(ids() == ["p"])',
    'w.klappen("p"); l.suchen("suche"); precondition(ids() == ["t"]); l.suchen(""); precondition(ids() == ["p","t"])',
    'l.suchen("Hallo"); await l.trefferLaden(alt,chats:true); precondition(HubaiAPI.anfragen.isEmpty)',
    'await l.trefferLaden(l.suchlauf,chats:true)',
    'precondition(HubaiAPI.anfragen == ["Hallo"] && l.treffer?.first?.titel == "Treffer")',
    '} }'
  ].join('\n');
  const r=swiftLauf({'Projekte.swift':projekte,'Suche.swift':probe});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code,0,r.aus.slice(-1800));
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
test('Wer die Threadliste schließt, hat ihre Zahlen gesehen',()=>{
  assert.match(sicht,/\.onDisappear \{[\s\S]+if appAktiv, let threads, !neu \|\| liste\.bereichsListe\?\.ansicht\(gesamt: gesamtverlauf\)\.vollstaendig\(threads, bis: threadAnzahl, aktuell: aktuell\) != false \{\s+liste\.threadsGesehen\(threads\)/);
  assert.match(modell,/func threadsGesehen\(_ pid: String\) \{\s+guard threads != nil, threadsStand > 0 else \{ return \}\s+let bis = threadsStand[^\n]*\s+Task \{ _ = try\? await HubaiAPI\.post\("projekt", \["pid": pid, "nurAufgaben": true, "threadsGesehen": bis\]\) \}/);
});
