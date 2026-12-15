import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const lesen = pfad => readFileSync(new URL(pfad, import.meta.url), 'utf8');
const swift = lesen('../Hubai/Nativ.swift');
const app = lesen('../Hubai/HubaiApp.swift');
const modell = swift.slice(swift.indexOf('final class ChatModell:'));
function methode(name) {
  const block = modell.split('    func ' + name + '(')[1];
  assert.ok(block, name);
  return block.split('\n    }')[0];
}

test('Bilder auf iOS nur nach Antippen über das Anhangmenü einfügen', () => {
  assert.doesNotMatch(swift, /\.onPasteCommand\s*\(/);
  const menue = swift.slice(swift.indexOf('private var anhangMenue:'), swift.indexOf('private var eingabeAktionen:'));
  assert.match(menue, /if umgebung\.neu\s*\{\s*Button\s*\{\s*guard !versand, !m\.sendet/);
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
  assert.match(methode('sperren'), /gesperrt = true\s+generation \+= 1\s+stopp\(\)/);
  assert.match(methode('stopp'), /abfrage\?\.cancel\(\)\s+abfrage = nil\s+abruf \+= 1/);
  assert.doesNotMatch(methode('stopp'), /gesperrt = true/);
  assert.match(methode('start'), /!gesperrt, abfrage == nil[\s\S]*while !Task.isCancelled/);
  assert.equal(methode('laden').match(/gen == generation, nummer == abruf/g)?.length, 2);
});

test('Swift-Vertrag für Chatwechsel während Versand, Abo-Auswahl und Face ID', () => {
  assert.match(methode('wechseln'), /generation \+= 1\s+sendet = false/);
  for (const name of ['senden', 'erneut']) {
    const code = methode(name);
    assert.match(code, /guard !gesperrt/);
    assert.match(code, /defer \{ if gen == generation \{ sendet = false/);
    assert.match(code, /await HubaiAPI.post[^\n]+\s+guard gen == generation/);
    assert.match(code, /catch \{\s+guard gen == generation/);
    assert.match(code, /generation \+= 1[^\n]*\s*gen = generation/);
  }
  assert.match(methode('freigabe'), /await HubaiAPI.entsperren[^\n]+\s+guard gen == generation, freigaben.contains/);
  assert.match(methode('loeschen'), /guard gen == generation else \{ return \}\s+wechseln/);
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
  assert.match(lesen('../HubaiWidgets/Widgets.swift'), /zahl\(p\?\.laufen \?\? 0, "arbeiten"/);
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
  assert.equal(teilen.match(/defer \{ self.offen -= 1; self.inhaltPruefen\(\) \}/g)?.length, 3);
  assert.match(teilen, /UTType.pdf.identifier[\s\S]*UTType.fileURL.identifier[\s\S]*lesefehler = "Diese Datei/);
  assert.match(teilen, /guard fehler == nil, let jpg = daten/);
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
  assert.match(mikro, /func abbrechen\(\)[\s\S]*aufnahme = UUID\(\)\s+fertig = nil[\s\S]*sendenNachStopp = false/);
  assert.match(swift, /aufnahmeImBild: some View[\s\S]*?verwerfenKnopf\.foregroundColor\(\.white\)/);
});
