// Quellprüfungen und synthetisches Modell für die iPhone-Seitenleiste, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/ChatExtras.swift',import.meta.url),'utf8');
const parse = swift.slice(swift.indexOf('enum LaufStand:'),swift.indexOf('struct LaufKurz:'));
const poll = swift.slice(swift.indexOf('func laeufeBeobachten'),swift.indexOf('// Die Eingabe entwertet'));
const zeile = swift.slice(swift.indexOf('func laufZeile('),swift.indexOf('// MARK: - Sprachmodus'));
const kurz = swift.slice(swift.indexOf('struct LaufKurz:'),swift.indexOf('final class ChatListe:'));
const detail = readFileSync(new URL('../Hubai/ChatProjekt.swift',import.meta.url),'utf8');
const modell = readFileSync(new URL('../Hubai/Nativ.swift',import.meta.url),'utf8');
const projekt = {art:'projekt',ziel:{b:'projekte',pid:'p',tid:'t'},projektInfo:{id:'p'},
  wartet:false,abrufWartet:false,checkstand:{fertig:2,alle:5},n:36,schritte:[{text:'Test'}]};

function stand(x) {
  if (x.abrufWartet===true) return 'abruf';
  if (x.wartet===true) return 'freigabe';
  const z = x.ziel, c = x.checkstand;
  if (x.art!=='projekt' || z?.b!=='projekte' || !z.pid?.trim() || !z.tid?.trim()
      || x.abrufWartet!==false || x.wartet!==false || ('privat' in x && x.privat!==false)
      || ('pid' in x && x.pid!==z.pid) || ('tid' in x && x.tid!==z.tid)
      || ('projektInfo' in x && x.projektInfo?.id!==z.pid)
      || !Number.isSafeInteger(c?.fertig) || !Number.isSafeInteger(c?.alle)
      || c.alle<=0 || c.fertig<0 || c.fertig>c.alle) return null;
  return [c.fertig,c.alle];
}

test('Nur echte Checklisten des passenden Projektthreads, niemals Loglänge oder Gesamtprojekt',()=>{
  assert.match(parse,/x\["art"\].*"projekt"[^]*ziel\["b"\].*"projekte"[^]*ziel\["pid"\][^]*ziel\["tid"\][^]*x\["checkstand"\]/);
  assert.doesNotMatch(parse,/schritte|\["n"\]/);
  assert.match(parse,/CFGetTypeID\(n\) != CFBooleanGetTypeID\(\)/);
  assert.match(parse,/alle > 0, fertig >= 0, fertig <= alle/);
  for (const fertig of [0,2,5]) assert.deepEqual(stand({...projekt,checkstand:{fertig,alle:5}}),[fertig,5]);
  for (const bad of [{art:'chat'},{ziel:{b:'projekte',pid:'p'}},{ziel:{...projekt.ziel,pid:' '}},
    {privat:true},{pid:'q'},{tid:'u'},{projektInfo:{id:'q'}},{abrufWartet:undefined},{wartet:1},
    {checkstand:null}]) assert.equal(stand({...projekt,...bad}),null);
  for (const [fertig,alle] of [[0,0],[6,5],[-1,2],[true,5],[1,'2'],[0.3,1],[0,2**53]])
    assert.equal(stand({...projekt,checkstand:{fertig,alle}}),null);
});

test('Im Checklistenblatt folgen Symbol, Farbe und VoiceOver demselben bestätigten Threadstand',()=>{
  const blatt = detail.slice(detail.indexOf('struct ChecklisteBlatt:'),detail.indexOf('struct PruefverlaufBlatt:'));
  assert.match(modell,/ProjektStand\(j, laufBestaetigt: stimmt\(j\["laeuft"\], true\)\)/);
  assert.match(modell,/func checkStand\(_ punkt: ProjektStand\.Punkt\)[^]*guard punkt\.stand == "laeuft" else \{ return punkt\.stand \}[^]*team\.laufBestaetigt, !team\.archiv,[^]*geladen, !gesperrt, laeuft, \(lauf \?\? 0\) >= 0, arbeitsPause == nil else \{ return "offen" \}/);
  assert.match(blatt,/let stand = modell\.checkStand\(p\)/);
  assert.doesNotMatch(blatt,/p\.stand/);
  assert.match(blatt,/Image\(systemName: stand == "fertig" \? "checkmark\.circle\.fill" : stand == "laeuft" \? "circle\.dotted" : "circle"\)/);
  assert.match(blatt,/\.foregroundColor\(stand == "fertig" \? \.green : stand == "laeuft" \? \.accentColor : \.secondary\)/);
  assert.match(blatt,/\.accessibilityValue\(stand == "fertig" \? "fertig" : stand == "laeuft" \? "läuft" : "offen"\)/);
});

test('Warten hat Vorrang, Checklistenwert, letzte Aktion und Sprungziel bleiben getrennt',()=>{
  assert.match(swift,/stand: LaufStand\(x, ziel: ziel\)/);
  assert.match(kurz,/case \.freigabe: return "Braucht dein Ja"\s+case \.abruf: return "Ausgabe steht aus"\s+case \.checkliste\(let fertig, let alle\): return "\\\(fertig\) von \\\(alle\)"\s+case \.aktiv: return schritt/);
  assert.match(zeile,/l\.schritt[^]*Checkliste · \\\(fertig\) von \\\(alle\)[^]*l\.stand\.wartend \{ Text\(l\.kurz\)/);
  assert.match(zeile,/ProgressView\(value: Double\(fertig\), total: Double\(alle\)\)/);
  assert.match(zeile,/accessibilityHidden\(true\)/);
  assert.match(zeile,/l\.stand\.wartend \? Color\.orange : Color\.green/);
  assert.equal(stand({...projekt,abrufWartet:true}),'abruf');
  assert.equal(stand({...projekt,art:'chat',wartet:true}),'freigabe');
});

test('Nur sichtbare Aktivität aktualisieren, nach Abbruch nichts veröffentlichen, Fehler leeren',()=>{
  assert.match(swift,/let laufSichtbar = phase == \.active && !liste\.sucht/);
  assert.match(swift,/var sucht: Bool \{ begriff\.count >= 2 \}[^]*var treffer: \[ChatEintrag\]\? \{\s+guard sucht else \{ return nil \}/);
  assert.match(swift,/\.task\(id: laufSichtbar\)[^]*await liste\.laeufeBeobachten/);
  assert.equal(swift.match(/HubaiAPI\.post\("live"/g)?.length,1);
  assert.match(poll,/while !Task\.isCancelled[^]*await HubaiAPI\.post\("live"[^]*guard !Task\.isCancelled else \{ return \}[^]*if laeufe != l[^]*Task\.sleep/);
  assert.match(poll,/let roh = [^\n]*\?\? \[\]/);
  assert.match(poll,/antwort\["laeufe"\]/);
  assert.doesNotMatch(poll,/\.post\("(chats|projekte)"|Task\.detached|Timer/);
  const anzeige = (alt,antwort,abbruch) => abbruch ? alt : antwort?.laeufe?.map(stand) ?? [];
  const alt = anzeige([], {laeufe:[projekt]}, false);
  assert.deepEqual(alt,[[2,5]]);
  assert.deepEqual(anzeige(alt,{laeufe:[]},false),[]);
  assert.deepEqual(anzeige(alt,null,false),[]);
  assert.deepEqual(anzeige([], {laeufe:[projekt]},true),[]);
});
