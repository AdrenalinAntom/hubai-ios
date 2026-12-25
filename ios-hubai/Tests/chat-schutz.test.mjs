import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const lesen = pfad => readFileSync(new URL(pfad, import.meta.url), 'utf8');
const swift = lesen('../Hubai/Nativ.swift');
const app = lesen('../Hubai/HubaiApp.swift');
test('Vorlesen: lange Wörter in einem Durchgang, bei Fehler den aktuellen Abschnitt vollständig lokal lesen', () => {
  const inhalt = lesen('../Hubai/ChatInhalt.swift');
  const teilen = inhalt.split('static func saetze(_ t: String)')[1].split('private func holen(')[0];
  assert.doesNotMatch(teilen, /akt\.count/);
  assert.match(teilen, /var anzahl = 0[\s\S]*akt\.append\(c\)[\s\S]*anzahl \+= 1[\s\S]*anzahl >= 240[\s\S]*akt = ""[\s\S]*anzahl = 0/);
  const api = swift.split('static func sprechen(')[1].split('static func dateiURL(')[0];
  assert.match(api, /h\.statusCode == 200[\s\S]*else \{ return nil \}/);
  const holen = inhalt.split('private func holen(_ i: Int, stimme: String)')[1].split('private func spielen()')[0];
  assert.match(holen, /self\.lauf == l[\s\S]*else if i == self\.stelle && self\.spieler == nil && !self\.pausiert \{\s*self\.aufIphone\(\)/);
  assert.match(inhalt, /let rest = stuecke\.dropFirst\(stelle\)\.joined[\s\S]*iphoneSatz\(rest\)/);
});
const modell = swift.slice(swift.indexOf('final class ChatModell:'));
function methode(name) {
  const block = modell.split(new RegExp('^    (?:private )?func ' + name + '\\(', 'm'))[1];
  assert.ok(block, name);
  return block.split('\n    }')[0];
}

test('Bilder auf iOS nur nach Antippen über das Anhangmenü einfügen', () => {
  assert.doesNotMatch(swift, /\.onPasteCommand\s*\(/);
  const menue = swift.slice(swift.indexOf('private var anhangMenue:'), swift.indexOf('private var eingabeAktionen:'));
  assert.match(menue, /if umgebung\.neu\s*\{\s*Button\s*\{\s*guard !m\.sendet/);
  assert.match(menue, /UIPasteboard\.general\.images[\s\S]*bilder\.count <= 10[\s\S]*bildAnhaengen\(bild\)/);
  assert.equal(swift.match(/UIPasteboard\.general\.images/g)?.length, 1);
});

test('Die Übergabe prüft verspätete Freigaben auch ohne iPhone', () => {
  const skripte = pfad => [...lesen(pfad).matchAll(/#"""([\s\S]*?)"""#/g)].map(m => m[1]);
  const [vor, nach] = skripte('UebergabeTests.swift');
  const [bruecke] = skripte('../Hubai/Uebergabe.swift');
  const kontext = vm.createContext({});
  for (const code of [vor, bruecke, nach]) vm.runInContext(code, kontext, { timeout: 1000 });
});

test('Swift-Vertrag für Sperre, Fotoauswahl und wiederholtes Öffnen', () => {
  assert.match(app, /modell\.sperren\(\)[\s\S]*?vc\.viewIfLoaded/);
  assert.match(methode('sperren'), /gesperrt = true\s+generation \+= 1\s+vorgaenge\.removeAll\(\)[\s\S]*stopp\(\)/);
  assert.match(methode('stopp'), /abfrage\?\.cancel\(\)\s+abfrage = nil\s+abruf \+= 1/);
  assert.doesNotMatch(methode('stopp'), /gesperrt = true/);
  assert.match(methode('start'), /!gesperrt, abfrage == nil[\s\S]*while !Task.isCancelled/);
  assert.equal(methode('laden').match(/gen == generation, nummer == abruf/g)?.length, 2);
});

test('Swift-Vertrag für Chatwechsel während Versand, Abo-Auswahl und Face ID', () => {
  assert.match(methode('wechseln'), /generation \+= 1\s+if !vorgaenge\.contains[^\n]+neuToken \+= 1[^\n]*\s+sendet = false/);
  for (const name of ['erneut']) {
    const code = methode(name);
    assert.match(code, /guard !gesperrt/);
    assert.match(code, /defer \{ if gen == generation, !frei \{ erneutLaeuft = false; sendetAktualisieren\(\)/);
    assert.match(code, /await HubaiAPI.post[^\n]+\s+guard gen == generation/);
    assert.match(code, /catch \{\s+guard gen == generation/);
    assert.match(code, /generation \+= 1[^\n]*\s*gen = generation/);
  }
  assert.match(methode('freigabe'), /await HubaiAPI.entsperren[^\n]+\s+guard gen == generation, freigaben.contains/);
  assert.match(methode('chatAendern'), /guard stand == menueStand else \{ return false \}[\s\S]*if hier, !zurueck\(\) \{ wechseln\(ort\.pid\.map \{ "projekt:" \+ \$0 \} \?\? "neu"\) \}/);
});

test('Chatmenü und Seitenleiste behalten das Ziel bis zur Bestätigung und im Task', () => {
  const seite=lesen('../Hubai/ChatExtras.swift');
  const code=methode('chatAendern');
  assert.match(swift,/var menueStand: ChatStand \{ ChatStand\(id: id, generation: generation\) \}/);
  assert.match(swift,/let stand = m.menueStand[\s\S]*nameZiel = stand; umbenennenAuf = true[\s\S]*loeschZiel = stand; loeschenFrage = true/);
  assert.match(swift,/presenting: nameZiel\) \{ ziel in[\s\S]*chatAktion\(\.umbenennen\(t\), chat: ziel.id, von: ziel\)/);
  assert.match(swift,/presenting: loeschZiel\) \{ ziel in[\s\S]*chatAktion\(\.loeschen, chat: ziel.id, von: ziel\)/);
  assert.match(swift,/chatAktion\(\.anheften\(an\), chat: stand.id, von: stand\)/);
  assert.match(code,/guard !gesperrt, stand == menueStand[\s\S]*guard !menueAktiv[\s\S]*menueAktiv = true[\s\S]*defer [\s\S]*menueAktiv = false/);
  assert.match(swift,/if case \.loeschen = aktion[\s\S]*entwurfAktiv[\s\S]*return false/);
  const info=swift.split('if m.loescht || m.hinweis != nil')[1].split('var body: some View')[0];
  assert.match(info,/if m.loescht[\s\S]*ProgressView\(\)[\s\S]*Text\("Löschen läuft …"\)[\s\S]*Text\(h\)/);
  assert.match(info,/RoundedRectangle\(cornerRadius: 18[\s\S]*padding\(\.horizontal, 12\)[\s\S]*allowsHitTesting\(false\)/);
  assert.doesNotMatch(info,/Capsule\(|lineLimit\(/);
  assert.match(seite,/guard !liste.laeuft.contains\(c.id\)[\s\S]*await aendern\(\.loeschen, c.id\)/);
  assert.doesNotMatch(seite,/HubaiAPI.post\("chat-(loeschen|umbenennen|anheften)"|await liste.loeschen/);
  assert.match(seite,/await aendern\(\.anheften\(!c.angeheftet\), c.id\)/);
  assert.match(seite,/await aendern\(\.umbenennen\(t\), c.id\)/);
});

test('Kein Wechsel oder Erfolg bei Fehler, widersprüchlicher oder verspäteter Bestätigung',()=>{
  const code=methode('chatAendern');
  assert.doesNotMatch(code,/try\?|\"id\": id|Task\s*\{/);
  for(const name of ['umbenennen','anheften','loeschen'])
    assert.ok(code.includes('try await HubaiAPI.post("chat-'+name+'", ["id": chat'));
  assert.match(code,/guard stand == menueStand else \{ return false \}\s+guard .*j\["ok"\].*j\["fehler"\] == nil[\s\S]*j\["titel"\] as\? String[\s\S]*j\["angeheftet"\][\s\S]*angeheftet = an[\s\S]*wechseln\(/);
  assert.match(code,/catch \{\s*guard stand == menueStand else \{ return false \}[\s\S]*melden\(/);
  assert.equal(code.match(/wechseln\(/g).length,1);
});

test('Synthetische Chataktionen mit A → B → A, verzögerter Antwort und abgelehntem Löschen',()=>{
  const probe=(art,ziel='A')=>{
    const m={id:'A',gen:0,an:false,titel:'Alt',aufrufe:0};
    const aktuell=()=>m.gen===0&&m.id==='A';
    const start=()=>{
      if (!aktuell()||m.aktiv||art==='löschen'&&(m.lauf||m.text)) return;
      m.aktiv=true; m.aufrufe++;
      return j=>{
        m.aktiv=false;
        if(!aktuell()||j?.ok!==true||'fehler' in j||ziel!==m.id)return;
        if(art==='löschen')m.id='neu';
        if(art==='anheften'&&j.angeheftet===true)m.an=true;
        if(art==='umbenennen'&&j.titel?.trim())m.titel=j.titel;
      };
    };
    return {m,start};
  };
  const ok={ok:true,angeheftet:true,titel:'Neu'};
  for(const art of ['löschen','anheften','umbenennen']){
    for(const id of ['A','B']){
      const {m,start}=probe(art);m.gen++;m.id=id;start();assert.equal(m.aufrufe,0);
      const p=probe(art),antwort=p.start();p.start();assert.equal(p.m.aufrufe,1);
      p.m.gen++;p.m.id=id;antwort(ok);assert.deepEqual([p.m.id,p.m.an,p.m.titel],[id,false,'Alt']);
    }
    for (const j of [null,{}, {ok:1}, {ok:false}, {ok:true,fehler:'offline'}]){
      const {m,start}=probe(art);start()(j);assert.deepEqual([m.id,m.an,m.titel],['A',false,'Alt']);
    }
    const fremd=probe(art,'B');fremd.start()(ok);assert.equal(fremd.m.id,'A');
    const {m,start}=probe(art); start()(ok);
    assert.deepEqual([m.id,m.an,m.titel],[art==='löschen'?'neu':'A',art==='anheften',art==='umbenennen'?'Neu':'Alt']);
  }
  for(const k of ['text','lauf']){const {m,start}=probe('löschen');m[k]=true;start();assert.equal(m.aufrufe,0)}
});

test('Idempotenter Versand im Einzelchat: feste Kennung, ehrliche Zustände, nie blind neu senden', () => {
  const lib = lesen('../Gemeinsam/Sendestatus.swift');
  // Eine Kennung je Auftrag, bei jedem Versuch mitgeschickt
  assert.match(lib, /let kennung: String/);
  assert.match(lib, /"kennung": kennung/);
  assert.match(methode('beginnen'), /SendeKennung\.neu\(\)/);
  assert.match(methode('diktatBeginnen'), /SendeKennung\.neu\(\)/);
  assert.equal(modell.match(/SendeKennung\.neu\(\)/g)?.length, 2); // nur beim Anlegen, nie beim Wiederholen
  // Der Wiederholungsweg erzeugt keine neue Kennung und legt keinen neuen Vorgang an
  for (const name of ['diktatText', 'diktatSenden', 'diktatZurueck', 'ausfuehren', 'sendungErneut', 'sendungPruefen', 'sendungZurueck', 'anwenden']) assert.doesNotMatch(methode(name), /SendeKennung\.neu|beginnen\(|vorgaenge\.append/);
  // Kein automatischer Neuversand: Senden nur aus beginnen/ausfuehren, Erneut nur auf Tippen (Knopf)
  assert.doesNotMatch(methode('laden'), /ausfuehren|sendungErneut|HubaiAPI\.post\("chat-senden"/);
  assert.doesNotMatch(modell, /HubaiAPI\.post\("chat-senden"/);
  assert.match(swift, /Button \{ Task \{ await m\.sendungErneut\(k\) \} \} label: \{ sendeText\("Erneut senden"\) \}/);
  // Unklarer Ausgang: erst Status lesen, dann höchstens mit derselben Kennung senden
  const ablauf = lib.slice(lib.indexOf('static func versuchen'));
  assert.match(ablauf, /guard e\.zustand == \.unklar, !e\.zurueck, let s = await abfragen\(a, api: api\)/);
  // „unbekannt“ ist nie „nicht angekommen“; Konflikt und 409 ohne art sind ungeklärt; 7-Tage-Frist des Servers
  assert.doesNotMatch(lib, /case [^\n]*\bunbekannt\b[^\n]*\n[^\n]*Nicht angekommen/);
  assert.doesNotMatch(lib, /Nicht angekommen/);
  assert.match(lib, /art == "konflikt" \{ return SendeErgebnis\(zustand: \.konflikt/);
  assert.match(lib, /e\.code == 409 \{ return SendeErgebnis\(zustand: \.konflikt/);
  assert.match(lib, /static let serverFrist: TimeInterval = 7 \* 86400/);
  assert.match(lib, /guard zustand\.kannErneut else/);
  assert.match(lib, /if zuAlt\(a, jetzt: jetzt\) \{/);
  assert.match(lib, /guard !zuAlt\(a, jetzt: jetzt\) else \{ return nil \}/);
  assert.match(lib, /case \.verworfen: return SendeErgebnis\(zustand: \.verworfen\)/);
  assert.match(lib, /if vorher == \.konflikt \{\s+return s == \.verworfen/);
  assert.match(methode('sendungZurueck'), /r\.zustand == \.verworfen/);
  assert.match(swift, /Button \{ m\.sendungAlsEntwurf\(k\) \} label: \{ sendeText\("Als Entwurf übernehmen"\) \}/);
  assert.match(lib, /e\.domain == SendeFehler\.domain else \{ return SendeErgebnis\(zustand: \.unklar/);
  assert.match(lib, /e\.code >= 500 \{ return SendeErgebnis\(zustand: \.unklar/);
  // Blase bleibt, auch wenn der Ausgang unklar ist; nur der Server oder ausdrückliche Rücknahme räumt sie ab
  assert.doesNotMatch(modell, /nachrichten\.removeAll \{ \$0\.id == lokal \}/);
  assert.match(methode('laden'), /neu \+ offeneBlasen\(\)/);
  // Entwurf, Anhänge und Chat: Zuordnung über Ziel und Token, Sperre räumt den Speicher
  assert.match(modell, /!gesperrt && v\.chat == id && \(!ChatOrt\(v\.chat\)\.istNeu \|\| v\.neuToken == neuToken\)/);
  assert.match(methode('anwenden'), /guard !gesperrt else \{ return false \}/);
  assert.match(methode('beginnen'), /guard !offeneSendung/);
  // Nichts Dauerhaftes: keine Ablage von Nachrichtentext
  assert.doesNotMatch(lib, /UserDefaults|FileManager|Keychain|\.write\(/);
  assert.doesNotMatch(modell.slice(modell.indexOf('MARK: Idempotenter Versand'), modell.indexOf('func stoppen')), /UserDefaults|FileManager|\.write\(/);
  // Die Eingabe wird erst geleert, wenn die Blase den Inhalt hält; Rücknahme legt ihn zurück
  const abschicken = swift.slice(swift.indexOf('private func abschicken'), swift.indexOf('// Angehängt, aber noch nicht gesendet'));
  assert.match(abschicken, /guard let kennung = m\.beginnen\([\s\S]*eingabe = ""[\s\S]*anhangEntwuerfe = \[\][\s\S]*m\.ausfuehren\(kennung\)/);
  assert.doesNotMatch(abschicken, /if !\(await m\.senden/);
  assert.match(swift, /private func rueckgabeNehmen\([^\n]*\s+guard let r else \{ return \}\s+eingabe = \[r\.text, eingabe\][\s\S]{0,600}?m\.rueckgabe = nil\s+\}/);
  // Der Empfänger sitzt am Rahmen, nicht im Verlauf: Der verschwindet im neuen Chat mit der letzten Blase.
  assert.equal(swift.match(/onChange\(of: m\.rueckgabe\)/g).length, 1);
  assert.match(swift, /\.onChange\(of: m\.rueckgabe\) \{ rueckgabeNehmen\(\$0\) \}\s+\.onChange\(of: vollbild\?\.id\)[\s\S]{0,200}?\.interactiveDismissDisabled/);
  assert.match(lib, /art == "abgelehnt" \{ return SendeErgebnis\(zustand: \.unklar, meldung: meldung, zurueck: true\)/);
});

test('Eine unbestätigte Nachricht geht beim Schließen oder Seitenwechsel nicht ohne Rückfrage verloren', () => {
  assert.match(swift, /interactiveDismissDisabled\(m\.loescht \|\| m\.ungeklaert \|\|/);
  assert.match(swift, /if m\.rueckweg\.isEmpty \? entwurfAktiv \|\| m\.ungeklaert : entwurfAktiv \{ verlassen = true; return \}/);
  assert.match(swift, /private func weggehen\(\) \{\s+if m\.rueckweg\.isEmpty \{ umgebung\.schliessen\(\); return \}/);
  assert.equal(swift.match(/umgebung\.schliessen\(\)/g).length, 1, 'nur weggehen schließt den Chat');
  assert.match(swift, /func seiteOeffnen[^\n]+\s+guard !m\.ungeklaert else \{[^\n]+return \}\s+umgebung\.gehe\(z\)/);
  assert.equal(swift.match(/umgebung\.gehe\(/g).length, 1, 'nur seiteOeffnen');
  assert.equal(swift.match(/confirmationDialog\(verlustFrage/g).length, 1);
  assert.match(swift, /var ungeklaert: Bool \{ vorgaenge\.contains \{ \$0\.zustand != \.gesendet \} \}/);
});

test('Drei Hauptprojekte, fünf Bereiche und ein fehlendes Elternprojekt wie in der Webansicht', () => {
  const app = lesen('../../homeserver/hausmeister/zentrale-lib/hubai-app.js');
  const gruppen = vm.runInNewContext(app.slice(app.indexOf('function pjGruppen('),
    app.indexOf('function pjBereiche(')) + '\npjGruppen');
  const eltern = ['a','b','c'].map(id => ({id, zeit: 1}));
  const kinder = ['c','a','a','c','b'].map((bereichVon, i) => ({id: 'k' + i, bereichVon, zeit: 20-i}));
  const liste = gruppen([...kinder, ...eltern]);
  assert.deepEqual(Array.from(liste, p => p.id), ['c','a','b']);
  const ziele = Array.from(liste, p => [p.id, ...p.bereiche.map(k => k.id)]).flat();
  assert.deepEqual(ziele, ['c','k0','k3','a','k1','k2','b','k4']);
  assert.ok(gruppen([...kinder, eltern[0], eltern[2]]).some(p => p.id === 'k4'));
  const chat = lesen('../Hubai/ChatExtras.swift');
  const teilen = lesen('../HubaiTeilen/TeilenController.swift');
  assert.match(chat, /ProjektGruppe\.aus\(projekte\)/);
  assert.match(chat, /liste\.hauptprojekte\.enumerated\(\)/);
  assert.match(chat, /projekte\.first \{ \$0.id == id \}/);
  assert.match(teilen, /ProjektGruppe\.aus\(l\.compactMap[\s\S]*for bereich in gruppe\.bereiche[\s\S]*projekt:\\\(bereich\.id\)/);
});

test('Widget übernimmt fertige Summen einmal und behält das genaue Frageziel', async () => {
  const { widgetProjekte } = await import('../../homeserver/hausmeister/projekte.mjs');
  const projekte = ['c','a','a','c','b'].map((bereichVon, i) =>
    ({id: 'k' + i, bereichVon, zahlen: {arbeitet: i + 1}}));
  projekte.push({id: 'a'}, {id: 'b'}, {id: 'c', zahlen: {arbeitet: 2}});
  const liste = widgetProjekte(projekte, true);
  assert.deepEqual(liste.map(p => [p.id, p.arbeiten]), [['c',7], ['a',5], ['b',5]]);
  const widget = lesen('../HubaiWidgets/Daten.swift');
  assert.doesNotMatch(widget, /anfrage\("projekte"|ProjektGruppe\.aus|w\.projekte\?\.liste\s*=/);
  assert.match(widget, /\(liste \?\? \[\]\)\.filter \{ \(\$0\.arbeiten \?\? 0\) > 0 \}/);
  assert.match(widget, /return frageProjekt/);
  assert.match(lesen('../HubaiWidgets/Widgets.swift'), /zahl\(p\?\.laufen \?\? 0, "insgesamt aktiv"/);
});

test('Bei langsamer Rückkehr bleibt der Chat bis zur Zugangsprüfung verdeckt', () => {
  const block = app.split('func fortsetzen(_ schutz: UIView)')[1].split('private func uebergabe(')[0];
  const frist = block.split('asyncAfter(deadline: .now() + 2)')[1];
  assert.match(frist, /schutz.superview != nil, self.presentedViewController is ChatController/);
  assert.match(frist, /darfVerdecktWarten\(lauf, stand: sperre\) \{\s+self.wiederholungAnbieten\(auf: schutz\)\s+return\s+\}\s+beenden\(false\)/);
  assert.doesNotMatch(frist, /removeFromSuperview|dismiss\(|beenden\(true/);
  assert.match(block, /sperrbild" \{ beenden\(false, sperrbild: true\)/);
  assert.match(lesen('../Hubai/Uebergabe.swift'), /offen && id == lauf && stand == sperre && \(vorPause \?\? stand\) == sperre/);
});

test('Tonwache erneuert den Timer und ignoriert alte Abschnitte und Termine', () => {
  const live = lesen('../Hubai/Live.swift');
  assert.doesNotMatch(live, /tonWache\?\.fireDate/);
  assert.match(live, /tonAbschnitt == abschnitt[\s\S]*?self\.tonWacheSetzen\(\)/);
  assert.match(live, /tonAbschnitt = ton\.stummschalten\(stumm\)\s+mikroLiefert = false\s+tonWacheSetzen\(\)/);
  assert.match(live, /tonWache\?\.invalidate\(\)\s+tonWache = nil\s+tonFrist\.stoppen\(\)\s+guard !stumm/);
  assert.match(live, /tonFrist\.ablaufen\(frist\) else \{ return \}\s+self\.aufgeben/);
});

test('Beim Teilen blockieren fehlende Inhalte den gesamten Versand', () => {
  const teilen = lesen('../HubaiTeilen/TeilenController.swift');
  assert.match(teilen, /nurMetadaten\(p.registeredTypeIdentifiers, name: p.suggestedName\) \{ continue \}/);
  assert.equal(teilen.match(/defer \{ (self\.)?offen -= 1; (self\.)?inhaltPruefen\(\) \}/g)?.length, 3);
  assert.match(teilen, /UTType.pdf.identifier[\s\S]*UTType.fileURL.identifier[\s\S]*lesefehler = "Diese Datei/);
  assert.match(teilen, /guard let foto else \{\s+lesefehler = "Ein Bild fehlt\./);
  assert.match(teilen, /guard fehler == nil, !t.trimmingCharacters/);
  assert.match(teilen, /offen == 0, lesefehler == nil else \{ return \}\s+guard TeilenPruefung.hatInhalt/);
});

test('Die Wiederholung nach zwei Sekunden gilt nur für die laufende Prüfung', () => {
  assert.match(app, /asyncAfter\(deadline: .now\(\) \+ 2\) \{\s+guard self.chatSchutz.lauf == lauf, self.chatSchutz.wartet else \{ return \}/);
  assert.match(app, /self\.chatSchutz\.wartet else \{ return \}\s+self\.fortsetzen\(schutz\)/);
});

test('Antworten haben getrennte 44er Tippflächen bei unveränderter Symbolgröße', () => {
  const zeile = swift.slice(swift.indexOf('private func aktionsZeile'), swift.indexOf('private func bewerten'));
  const klein = swift.split('private func klein(')[1].split('\n    }')[0];
  const flaeche = /\.frame\(width: 44, height: 44\)\.contentShape\(Rectangle\(\)\)/;
  assert.match(zeile.split('Image(systemName: "ellipsis")')[1], flaeche);
  assert.match(zeile, /accessibilityLabel\("Mehr"\)/);
  assert.match(klein, /size: 15[\s\S]*width: 34, height: 32/);
  assert.match(klein, flaeche);
  assert.match(zeile, /ViewThatFits[\s\S]*ScrollView\(\.horizontal/);
});

test('Verwerfen sperrt das Loslassen und trennt späte Diktatantworten', () => {
  const knopf = swift.slice(swift.indexOf('private var verwerfenKnopf'), swift.indexOf('private func micFertig'));
  assert.match(knopf, /druck\.verwerfen\(\)\s+mic\.abbrechen\(\)[\s\S]*Label\("Verwerfen"/);
  assert.match(knopf, /onChanged[\s\S]*translation.width <= -64[\s\S]*druck\.verwerfen\(\)[\s\S]*guard druck\.beginnen/);
  assert.match(knopf, /onEnded[\s\S]*guard druck\.loslassen\(\) else \{ return \}[\s\S]*mic\.sendenNachStopp/);
  assert.match(knopf, /onChange\(of: mikroBeruehrt\)[\s\S]*guard !aktiv, druck\.aktiv[\s\S]*druck = MikroDruck\(\)/);
  const mikro = swift.split('final class ChatMikro:')[1];
  assert.match(mikro, /self\.aufnahme == nummer/);
  assert.match(mikro, /func abbrechen\(auchAbgabe: Bool = false\)[\s\S]*aufnahme = UUID\(\)\s+fertig = nil[\s\S]*sendenNachStopp = false/);
  assert.match(swift, /aufnahmeImBild: some View[\s\S]*?verwerfenKnopf\.foregroundColor\(\.white\)/);
});

// Lesbare Antworten (0a7be0f582 Schritt 1): Technisches einklappen, kein Anbietername im neuen Aussehen
const muster = name => {
  const q = swift.match(new RegExp('static let ' + name + ' = try! NSRegularExpression\\(pattern: "(.*?)", options'))[1];
  return q.replace(/\\\\/g, '\\');
};
function technikTeile(t) {
  const zaun = new RegExp(muster('technikZaun').replaceAll('\\z', '(?![\\s\\S])'), 'gims'), zaeune = [...t.matchAll(zaun)].map(x => [x.index, x.index + x[0].length]);
  const finde = (re, text) => {
    const z = text === t ? zaeune : [...text.matchAll(zaun)].map(x => [x.index, x.index + x[0].length]);
    return [...text.matchAll(re)].find(x => !z.some(([a, b]) => x.index >= a && x.index < b));
  };
  const m = finde(new RegExp(muster('technikZeile'), 'gim'), t);
  if (!m) return null;
  if (finde(new RegExp(muster('technikKarte'), 'g'), t.slice(0, m.index))) return null;
  const ab = t.slice(m.index + m[0].length);
  const ende = [finde(new RegExp(muster('technikEnde'), 'gim'), ab), finde(new RegExp(muster('technikKarte'), 'g'), ab), finde(new RegExp(muster('technikFrage'), 'gm'), ab)].filter(Boolean).map(x => x.index);
  const e = ende.length ? Math.min(...ende) : -1;
  const technik = (e >= 0 ? ab.slice(0, e) : ab).trim();
  if (!technik) return null;
  const karten = [...t.matchAll(/\[\[(?:frage|zahlung):[^\]\n]*\]\]/g)];
  const grenze = m.index + m[0].length + (e < 0 ? ab.length : e);
  if (karten[0]?.index < m.index && karten.at(-1)?.index >= m.index) return null;
  if (karten.some(k => k.index >= m.index && k.index < grenze)) return null;
  return { vorn: t.slice(0, m.index), technik, rest: e >= 0 ? ab.slice(e).trim() : '' };
}

test('Technisches wird nur in der Anzeige eingeklappt', () => {
  const lang = '**Fertig: Der Bericht liegt bereit.**\n\nKurz erklärt.\n\n**Technisch**\nNr. 301, 182 Tests\n[[datei:Projekte/b.pdf]]\nZweite Zeile\n\n**Testen**\nBericht ansehen.';
  const t = technikTeile(lang);
  assert.match(t.vorn, /Fertig/);
  assert.match(t.technik, /Nr\. 301[\s\S]*\[\[datei:[\s\S]*Zweite Zeile/);
  assert.match(t.rest, /^\*\*Testen\*\*/);
  assert.equal(technikTeile('**Fertig.** Alles gut.'), null, 'kurze Antwort ohne Einklappen');
  assert.equal(technikTeile('**Technisch**\n\n**Testen**\nx'), null, 'leerer Abschnitt');
  const nurTechnik = technikTeile('Technische Einzelheiten:\nBefehl abc');
  assert.equal(nurTechnik.vorn.trim(), ''); assert.equal(nurTechnik.technik, 'Befehl abc');
  const frage = technikTeile('Text\n## Technisch\nDatei x\n[[frage:Weiter?|Ja|Nein]]');
  assert.equal(frage.technik, 'Datei x'); assert.match(frage.rest, /^\[\[frage:Weiter\?\|Ja\|Nein\]\]$/);
  for (const k of ['**Testen.**', '**Nichts zu tun.**', '**Selbst machen.**']) assert.equal(technikTeile('**Technisch**\nx\n' + k + '\nEnde').rest, k + '\nEnde', k);
  assert.equal(technikTeile('Der Technisch begabte Mensch'), null, 'nur eigene Zeile');
  assert.equal(technikTeile('**Technisch**\nBefehl\nTesten wir das morgen.\nNoch Technik').rest, '', 'Fließtext mit „Testen“ beendet den Abschnitt nicht');
  assert.match(technikTeile('**Technisch**\nBefehl\nTesten: Bericht ansehen.').rest, /^Testen:/);
});

test('Fragen vor „Technisch“ und Codezäune lassen die Antwort ungeteilt', () => {
  const zwei = 'Text\n[[frage:A?|Ja|Nein]]\n\n**Technisch**\nBefehl\n[[frage:B?|Ja|Nein]]';
  assert.equal(technikTeile(zwei), null, 'sonst zwei Fragekarten mit Index 0');
  assert.ok(technikTeile('Beispiel:\n```\n[[frage:A?|Ja|Nein]]\n```\n**Technisch**\nx'), 'Beispielkarte im Codezaun verhindert nichts');
  assert.equal(technikTeile('Text\n[[zahlung:Miete|50]]\n**Technisch**\nx'), null);
  assert.equal(technikTeile('Code:\n```\nTechnisch\nx\n```\nEnde'), null, 'Technisch nur im Codezaun');
  const mitCode = technikTeile('Kurz.\n**Technisch**\n```sh\nTesten\n## Technisch\nls\n```\nDanach\n**Testen**\ny');
  assert.match(mitCode.technik, /^```sh[\s\S]*Testen[\s\S]*## Technisch[\s\S]*```\s+Danach$/, 'Codezaun ganz im Abschnitt, nichts darin zerteilt');
  assert.equal(mitCode.rest, '**Testen**\ny');
  const vier = technikTeile('**Technisch**\n````md\n```\nx\n```\n````\n[[frage:A?|Ja|Nein]]');
  assert.equal(vier.technik, '````md\n```\nx\n```\n````', 'Vier-Backtick-Zaun mit eingebettetem Dreier-Zaun');
  assert.equal(vier.rest, '[[frage:A?|Ja|Nein]]', 'Frage bleibt sichtbar');
  assert.equal(technikTeile('```\n**Technisch**\nx\n```'), null, 'unabgeschlossener/umschließender Zaun');
  assert.equal(technikTeile('```sh\nTechnisch\nls'), null, 'offener Zaun bis Ende');
  assert.ok(technikTeile('Text\n**Technisch**\nx\n[[frage:A?|Ja|Nein]]').rest.startsWith('[[frage:'), 'eine Frage nach dem Abschnitt bleibt');
  const quelle = swift.slice(swift.indexOf('static func technikTeile'), swift.indexOf('static func istMedium'));
  assert.match(quelle, /ausserhalbZaun\(technikZeile, in: t\)/);
  assert.match(quelle, /ausserhalbZaun\(\$0, in: ab as String\)/);
  assert.doesNotMatch(quelle, /contains\("```"\)/);
  assert.match(quelle, /ausserhalbZaun\(technikKarte, in: ns\.substring\(to: m\.location\)\) != nil \{ return nil \}/);
});

test('Neue Antwortanzeige: Original für Kopieren/Vorlesen, Aktionen erhalten, kein Anbietername', () => {
  const antwort = swift.slice(swift.indexOf('private func hubaiAntwort'), swift.indexOf('/// Unter jeder Antwort'));
  assert.match(antwort, /if umgebung\.neu, let t = ChatText\.technikTeile\(text\)[\s\S]*TechnikEinklapper[\s\S]*\} else \{\s+AntwortInhalt\(text: text/);
  assert.equal(antwort.match(/antwort: naechsteDu\(i\)/g).length, 4, 'Fragen bleiben in allen Teilen beantwortbar');
  assert.match(antwort, /aktionsZeile\(n, letzte: letzte\)/);
  const zeile = swift.slice(swift.indexOf('private func aktionsZeile'), swift.indexOf('private func bewerten'));
  assert.match(zeile, /let zeigeModell = !umgebung\.neu && n\.ki != nil/);
  assert.equal(zeile.match(/if zeigeModell \{/g).length, 3);
  assert.doesNotMatch(zeile, /if let ki = n\.ki/);
  assert.match(zeile, /UIPasteboard\.general\.string = ChatParser\.kopiertext\(n\.text\)/);
  assert.match(zeile, /vorleser\.lesen\(n\.text, id: n\.id\)/);
  assert.match(zeile, /umgebung\.teilenText\(ChatParser\.klartext\(n\.text\)\)/);
  assert.match(swift, /private static let kiNamen[\s\S]*ForEach\(Self\.kiNamen/, 'Modellwahl bleibt erreichbar');
});

test('Einklapper ist VoiceOver-tauglich und skaliert mit der Schrift', () => {
  const k = swift.slice(swift.indexOf('struct TechnikEinklapper'), swift.indexOf('/// Was der Chat-Bildschirm'));
  assert.match(k, /accessibilityValue\(offen \? "aufgeklappt" : "eingeklappt"\)/);
  assert.match(k, /minHeight: 44/);
  assert.match(k, /\.font\(\.subheadline\)/);
  assert.match(k, /stil\.leise/);
  assert.doesNotMatch(k, /fixedSize|lineLimit/);
  assert.match(k, /@State private var offen = false/);
});

test('Codebeispiele mit Tilden und Rückfragen bleiben als Ganzes lesbar', () => {
  for (const z of ['~~~','~~~~','```','````']) {
    assert.equal(technikTeile(z+'md\nTechnisch\nx\n'+z+'\nAntwort.'), null);
    const code = z+'js\nTesten\nif (ok) { /* Weiter? */ }\nWeiter?\n'+z;
    const teile = technikTeile('Kurz.\nTechnisch\n'+code+'\nSoll ich das jetzt umsetzen?');
    assert.equal(teile.technik,code);
    assert.equal(teile.rest,'Soll ich das jetzt umsetzen?');
  }
  assert.equal(technikTeile('Text\nTechnisch\nBefehl\n**Soll ich fortfahren?**\nDanach.' ).rest, '**Soll ich fortfahren?**\nDanach.');
  assert.equal(technikTeile('Technisch\nWeiter?'), null);
  const beispiel = '~~~md\n[[frage:A?|Ja|Nein]]\n~~~';
  assert.equal(technikTeile(beispiel+'\nTechnisch\nx\n[[frage:B?|Ja|Nein]]'), null);
  assert.equal(technikTeile('Technisch\n'+beispiel+'\n[[frage:B?|Ja|Nein]]'), null);
  assert.match(swift,/ChatParser\.karten\.matches\(in: t,/);
});

// Aktionszeile im neuen Aussehen (0a7be0f582, 3B.5 VI7/VI40) – statische Belege am Quelltext, kein Gerätetest
const neueZeile = () => swift.slice(swift.indexOf('private func aktionsZeileNeu'), swift.indexOf('private func freigabeKarte'));

test('Neue Aktionszeile: Vorlesen sichtbar in Akzentfarbe, Stoppen und VoiceOver-Zustand', () => {
  const z = neueZeile();
  assert.match(swift, /if !umgebung\.neu \{ aktionsZeile\(n, letzte: letzte\) \}\s+else if [^\n]*\{\s+aktionsZeileNeu\(n, letzte: letzte\)\.antwortEinzug\(stil\)/);
  assert.match(z, /systemName: liest \? "speaker\.wave\.2\.fill" : "speaker\.wave\.2"\)[^\n]*foregroundColor\(liest \? akzent : stil\.leise\)/);
  assert.match(z, /if liest \{ vorleser\.stopp\(\) \} else \{ vorleser\.lesen\(n\.text, id: n\.id\) \}/, 'Original-Text, Stopp');
  assert.match(z, /accessibilityLabel\(liest \? "Vorlesen stoppen" : "Vorlesen"\)[\s\S]*accessibilityValue\(liest \? "läuft" : ""\)/);
  assert.equal(z.match(/vorleser\.lesen\(/g).length, 1, 'keine Doppelauslösung');
});

test('Neue Aktionszeile: alle Aktionen erhalten, Bewertung mit Auswahlzustand, Nochmal nur bei letzter Antwort', () => {
  const z = neueZeile();
  const menu = z.slice(z.indexOf('let mehr = Menu'), z.indexOf('.accessibilityLabel("Mehr")'));
  for (const s of ['Teilen', 'Nochmal', 'Gut', 'Nicht gut', 'Text auswählen', 'Antworten', 'Schritte']) assert.ok(menu.includes('Label("' + s + '"'), s);
  assert.match(menu, /umgebung\.teilenText\(ChatParser\.klartext\(n\.text\)\)/);
  assert.match(menu, /if m\.nachrichten\.last == n && !m\.laeuft && !n\.geteilt && !m\.imProjekt \{ Button \{ antwortWiederholen\(chat, stand: stand, antwort: n\) \}/);
  assert.match(menu, /bewerten\(chat, stand, n, 1\)[\s\S]*accessibilityValue\(b == 1 \? "ausgewählt"[\s\S]*bewerten\(chat, stand, n, -1\)[\s\S]*accessibilityValue\(b == -1 \? "ausgewählt"/);
  assert.match(z, /UIPasteboard\.general\.string = ChatParser\.kopiertext\(n\.text\)/);
  assert.match(z, /accessibilityLabel\("Kopieren"\)/);
  assert.match(z, /eingabe = "Zu deiner Antwort: "; fokus = true/);
});

test('Nochmal bindet beide Aktionszeilen vor dem Tippen an den angezeigten Verlauf', () => {
  const alt=swift.slice(swift.indexOf('private func aktionsZeile('),swift.indexOf('private func menueFrei('));
  for (const zeile of [alt,neueZeile()]) {
    assert.match(zeile,/let chat = m\.id\s+let stand = m\.antwortStand[\s\S]*if (?:letzte|m\.nachrichten\.last == n) && !m\.laeuft && !n\.geteilt (?:&& !m\.imProjekt )?\{[^\n]*antwortWiederholen\(chat, stand: stand, antwort: n\)/);
  }
  const aktion=swift.split('private func antwortWiederholen(')[1].split('\n    }')[0];
  assert.match(aktion,/Task \{[\s\S]*guard !verlassen, !seitenleiste else \{ return \}\s+await m\.nochmal\(chat: chat, stand: stand, antwort: antwort\)/);
  assert.equal(swift.match(/m\.nochmal\(/g)?.length,1);
});

test('Nochmal prüft nach dem Task-Wechsel die Auswahl, auch bei A → B → A und gleichen Nachrichten-IDs', () => {
  assert.match(modell,/private\(set\) var antwortStand = UUID\(\)/);
  assert.match(modell,/var nachrichten: \[ChatNachricht\] = \[\] \{\s*didSet \{ antwortStand = UUID\(\) \}/);
  assert.match(methode('wechseln'), /nachrichten = \[\]/);
  assert.match(methode('laden'), /if neuesAussehen && gemischt != nachrichten \{ nachrichten = gemischt \}/);
  const aktion=methode('nochmal');
  assert.match(aktion,/guard !gesperrt, !sendet, !laeuft else \{ return \}/);
  assert.match(aktion,/guard geladen, !istNeu, chat == id, stand == antwortStand,\s*nachrichten\.last == antwort,[\s\S]*let du = nachrichten\.last\(where: \{ \$0\.wer == "du" \}\) else \{\s*melden\("[^"]+"\)\s*return\s*\}\s*_ = await senden\(du\.text, anhaenge: du\.anhaenge\)/);
  assert.equal(aktion.match(/\bawait\b/g)?.length,1,'Kein Warten zwischen Prüfung und Übergabe');
  assert.doesNotMatch(aktion,/HubaiAPI|UserDefaults|\.prefix\(|\.trimmingCharacters/);
});

test('Neue Aktionszeile: ohne seitliches Scrollen, 44er Flächen, nur Symbole; alte Zeile unverändert', () => {
  const z = neueZeile();
  assert.doesNotMatch(z, /ScrollView|lineLimit|fixedSize|GeometryReader|onChange|PreferenceKey/);
  assert.match(z, /return HStack\(spacing: 0\) \{ kopieren; vorlesen; mehr \}/);
  assert.equal(z.match(/minHeight: 44/g).length, 3, 'Kopieren, Vorlesen, Mehr');
  assert.equal(z.match(/minWidth: 44/g).length, 3);
  assert.doesNotMatch(z, /zeigeModell/, 'kein Anbietername im neuen Aussehen');
  const alt = swift.slice(swift.indexOf('private func aktionsZeile('), swift.indexOf('private func bewerten'));
  assert.match(alt, /ScrollView\(\.horizontal/, 'horizontaler Rückfall bleibt nur im alten Aussehen');
});

test('Neue Aktionszeile: Breitenrechnung 320/390 pt (synthetisch, Näherung)', () => {
  const flaeche = 44, rand = 16 * 2, links = 8;
  const alt = 7 * flaeche;                       // Kopieren, Vorlesen, Teilen, Nochmal, Gut, Nicht gut, Mehr
  const neu = flaeche + (10 + 18 + 4 + 62 + 10) + flaeche; // Kopieren + „Vorlesen“ (Symbol+Text) + Mehr
  for (const [breite, frei] of [[320, 320 - rand + links], [390, 390 - rand + links]]) {
    assert.ok(neu <= frei, 'neu passt bei ' + breite);
    if (breite === 320) assert.ok(alt > frei - links, 'alt: 308 > 296 → Scroll-Rückfall (Laptop-Befund)');
  }
});

// Chatblasen wie iOS (0a7be0f582, 3B.1/3B.5 VI7/VI40) – statische Belege am Quelltext, kein Gerätetest
test('Chatblasen neu: Form, Seiten, keine leere Blase, alte Ansicht unverändert', () => {
  const du = swift.slice(swift.indexOf('private func duBlase'), swift.indexOf('private func hubaiAntwort'));
  assert.match(du, /umgebung\.neu \? AnyShape\(ChatBlasenForm\(kleineEcke: \.bottomRight, eckig: stil\.eckig\)\)\.fill\(akzent\) : AnyShape\(RoundedRectangle\(cornerRadius: 20, style: \.continuous\)\)\.fill\(akzent\)/, 'alt bleibt Radius 20 rundum');
  assert.match(du, /if !text\.isEmpty \|\| n\.sprache \{/, 'keine leere Blase bei reinen Medien');
  assert.match(du, /\.contextMenu \{[\s\S]*Kopieren[\s\S]*Bearbeiten[\s\S]*Text auswählen/);
  const an = swift.slice(swift.indexOf('private func hubaiAntwort'), swift.indexOf('/// Unter jeder Antwort'));
  assert.match(an, /if !text\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \{\s+antwortKern\(text, n, i\)\.antwortBlase\(stil, kugel: letzte && !m\.laeuft \? \.ruhe : nil\)/);
  assert.match(an, /\} else \{\s+antwortKern\(text, n, i\)\s+\}/, 'alte Ansicht ohne Blase');
  // Aktionszeile, Medien, Vorlesen, Status bleiben außerhalb der Blase
  const nachBlase = an.slice(an.indexOf('.antwortBlase(stil,'));
  for (const w of ['BilderAnsicht', 'Gestoppt', 'VorleseLeiste', 'aktionsZeileNeu', 'aktionsZeile(n, letzte: letzte)']) assert.ok(nachBlase.includes(w), w);
  assert.doesNotMatch(an.slice(0, an.indexOf('.antwortBlase(stil,')), /aktionsZeile/);
  const kern = swift.slice(swift.indexOf('private func antwortKern'), swift.indexOf('/// Unter jeder Antwort'));
  assert.equal(kern.match(/antwort: naechsteDu\(i\)/g).length, 4, 'Fragekarten, Technik-Aufklappen bleiben');
  assert.match(kern, /TechnikEinklapper/);
  const form = swift.slice(swift.indexOf('struct ChatBlasenForm'));
  assert.match(form, /min\(eckig \? 8 : 16, min\(breite, hoehe\) \/ 2\)/);
  assert.match(form, /kleineEcke\.contains\(\.bottomLeft\) \? klein : gross/);
  assert.match(form, /kleineEcke\.contains\(\.bottomRight\) \? klein : gross/);
  assert.match(form, /let form = ChatBlasenForm\(kleineEcke: \.bottomLeft, eckig: stil\.eckig\)/);
  assert.match(form, /\.background\(form\.fill\(stil\.fl\)\)\s+\.overlay\(form\.stroke\(stil\.rand, lineWidth: 0\.5\)\)/);
  assert.match(form, /stroke\(stil\.rand/);
  assert.doesNotMatch(form, /GeometryReader|Timer|onAppear|PreferenceKey/, 'keine Messung/Timer');
  assert.match(swift, /AntwortInhalt\(text: m\.entwurf, stil: stil, aktionen: aktionen, live: true\)\.antwortBlase\(stil, kugel: \.denkt\)/, 'Live-Antwort gleiche Blase, kein Sprung');
});

test('Chatblasen: genau eine Fläche für alle Teile, Live-Leerraum, kleine Blasen', () => {
  // 1) alle Teile (vorn, Technik-Aufklappen, rest) in EINEM Container
  const kern = swift.slice(swift.indexOf('private func antwortKern'), swift.indexOf('/// Unter jeder Antwort'));
  assert.match(kern, /-> some View \{\s+VStack\(alignment: \.trailing, spacing: 3\) \{\s+VStack\(alignment: \.leading, spacing: 10\) \{\s+if umgebung\.neu, let t = ChatText\.technikTeile\(text\)/);
  assert.doesNotMatch(kern, /@ViewBuilder/, 'ein Container statt loser Teile');
  assert.ok(kern.indexOf('TechnikEinklapper') > kern.indexOf('VStack(alignment: .leading'));
  assert.equal((swift.match(/\.antwortBlase\(stil, kugel: /g) || []).length, 2, 'fertig + live, je einmal um den ganzen Kern');
  // 2) Live: Leerraum zählt als leer, im neuen Aussehen nie der alte LiveAntwort-Zweig
  const live = swift.slice(swift.indexOf('private var liveTeil'), swift.indexOf('private func naechsteDu'));
  assert.match(live, /if umgebung\.neu \{[\s\S]*if !m\.entwurf\.trimmingCharacters\(in: \.whitespacesAndNewlines\)\.isEmpty \{\s+AntwortInhalt\([^\n]*live: true\)\.antwortBlase\(stil, kugel: \.denkt\)\s+\.auftritt\([^\n]*\{ m\.gesehen\(ChatModell\.liveKennung\) \}\s+\}\s+\} else if !m\.entwurf\.isEmpty \{ LiveAntwort/);
  assert.doesNotMatch(live, /umgebung\.neu && !m\.entwurf\.isEmpty/, 'Leerraum würde isEmpty passieren und in LiveAntwort fallen');
  // 3) Radien: höchstens halbe kleinere Abmessung, auch die kleine Ecke – Formel aus dem Quelltext ausgewertet
  const g = swift.match(/let g = (max\(0, min\(eckig \? 8 : 16, min\(breite, hoehe\) \/ 2\)\))/);
  const k = swift.match(/let k = (min\(5, g\))/);
  assert.ok(g && k, 'Radienformel vorhanden');
  const radien = new Function('b', 'h', 'eckig', `const min=Math.min,max=Math.max,breite=b,hoehe=h; const g=${g[1]}; const k=${k[1]}; return [g,k];`);
  for (const eckig of [false, true]) {
    for (const [b, h] of [[32, 39], [20, 20], [10, 10], [4, 60], [0, 0], [320, 600], [390, 44], [24, 1000], [11, 11]]) {
      const [gr, kl] = radien(b, h, eckig);
      assert.deepEqual([gr, kl], [Math.min(eckig ? 8 : 16, b / 2, h / 2), Math.min(5, b / 2, h / 2)]);
      const m = Math.min(b, h);
      assert.ok(gr >= 0 && kl >= 0 && kl <= gr, `${b}x${h} Radien gültig`);
      assert.ok(gr <= m / 2, `${b}x${h}: Ecke ${gr} ≤ halbe kleinere Seite ${m / 2}`);
      assert.ok(2 * gr <= b && 2 * gr <= h, `${b}x${h}: obere/seitliche Ecken überschneiden sich nicht`);
      assert.ok(gr + kl <= Math.max(b, h) && gr + kl <= m + 1e-9 || m < 12, `${b}x${h}: gemischte Kante passt`);
    }
  }
  assert.deepEqual(radien(28, 39), [14, 5], '28×39: 16 würde sich überschneiden (32>28), jetzt 14');
  assert.deepEqual(radien(320, 600), [16, 5], 'normale Blase wie in der Simulation');
  assert.deepEqual(radien(10, 10), [5, 5], 'winzig: auch kleine Ecke begrenzt');
  const pfad = swift.slice(swift.indexOf('func path(in rect'), swift.indexOf('extension View'));
  assert.match(pfad, /Self\.radien\(rect\.width, rect\.height, eckig: eckig\)/);
  assert.doesNotMatch(pfad, /CGFloat = \d/, 'kein fester Radius im Pfad');
});
