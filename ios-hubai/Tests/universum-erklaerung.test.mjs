import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const pfad = name => new URL('../Hubai/' + name + '.swift', import.meta.url);
const lies = name => readFileSync(pfad(name), 'utf8');
const ui = lies('Universum');
const daten = lies('UniversumDaten');
const quelle = existsSync(pfad('UniversumErklaerung')) ? lies('UniversumErklaerung') : '';
const namen = [...daten.split('static let namen:')[1].split('\n        ]')[0].matchAll(/^\s*"([^"]+)": \(\./gm)].map(m => m[1]);
const zeilen = [...quelle.matchAll(/^\s*"tool:([^"]+)": \("([^"]+)", "([^"]+)"\),$/gm)];

test('Jede Funktion aus Bereich.namen hat genau einen Eintrag', () => {
  assert.ok(namen.length > 0);
  assert.equal(zeilen.length, namen.length);
  assert.deepEqual(zeilen.map(m => m[1]).sort(), [...namen].sort());
  assert.equal(new Set(zeilen.map(m => m[1])).size, namen.length);
});

test('Sätze und Beispiele sind kurz, eigenständig und frei von technischen Kürzeln', () => {
  const texte = new Set();
  for (const [, id, satz, beispiel] of zeilen) {
    assert.match(satz, /^[^.!?]+[.]$/, id);
    for (const [text, limit] of [[satz,90],[beispiel,60]]) {
      assert.ok([...text].length <= limit, id + ' ' + [...text].length);
      assert.equal(text, text.trim(), id);
      assert.ok(!texte.has(text), id);
      texte.add(text);
      assert.doesNotMatch(text, /MCP|\bAPI\b|Token|Server[- ]?Befehl|(?<!\p{L})(PR|SSH|DNS|IBAN|Repo|Commit|Branch|Deploy|Container|Hash|URL|JSON|IMAP|PushTAN)(?!\p{L})|https?:|@|[0-9€]/iu, id);
    }
  }
});

test('Depotabruf im Chat und täglicher Abgleich bei bestehender Anmeldung sind unterscheidbar', () => {
  const [, , satz, beispiel] = zeilen.find(m => m[1] === 'traderepublic');
  assert.match(satz, /Nach deinem Ja .*teils mit Mitteilung/);
  assert.match(beispiel, /tägliche Abgleich ohne Chat nach Anmeldung/);
});

test('Mitdenken erklärt die Grenze der Selbstständigkeit und nennt die Bereiche', () => {
  const [, , satz, beispiel] = zeilen.find(m => m[1] === 'mitdenken');
  assert.match(satz, /Paketen.*prüfe und entwerfe nur/);
  assert.match(beispiel, /Termine, Verträge und Mails/);
});

test('Gemeinsame Details bleiben lesbar und passiv, Unbekanntes behält den Zweck', () => {
  const details = ui.slice(ui.indexOf('private func details('),ui.indexOf('if punkt.typ == .haus || punkt.id == "tool:projekte"'));
  const block = details.slice(details.indexOf('if let hilfe = punkt.hilfe'));
  assert.match(block, /Text\(hilfe.satz\)[\s\S]*Sag zum Beispiel: [\s\S]*hilfe.beispiel[\s\S]*else \{\s*Text\(punkt.zweck\)/);
  assert.doesNotMatch(block + quelle, /Button|Gesture|onTap|HubaiAPI|URLSession|Link\(|lineLimit|accessibilityHidden/);
  assert.match(block, /fixedSize\(horizontal: false, vertical: true\)/);
  assert.match(ui, /ScrollView \{\s*details\(punkt, aktiv, mitTitel: false\)/);
  assert.match(ui, /punkt\.passt\(begriff\)/);
});

const ansichten = lies('UniversumAnsichten');
const karte = ansichten.slice(ansichten.indexOf('    struct Kartenast:'),ansichten.indexOf('    struct Spur:'));

test('Paket und Rechnung stehen im durchsuchten Satz und der Aktivitätsfilter bleibt erhalten', () => {
  const texte = new Map(zeilen.map(([,id,satz]) => [id,satz]));
  assert.match(texte.get('sendungen'), /Paket/i);
  assert.match(texte.get('dokument_suchen'), /Rechnung/i);
  assert.ok(ui.includes('hilfe?.satz.localizedCaseInsensitiveContains(begriff) == true'));
  assert.ok(ui.includes('guard !nurAktiv || laufend.contains(ziel.id) else { return nil }'));
  assert.ok(karte.includes('$0.passt(suche)'));
  assert.ok(ui.includes('details(kind, aktiv)') && ui.includes('details(fund.ziel, aktiv)'));
});

test('Swift findet Erklärungen in Liste und Karte und lässt unbekannte Ziele unverändert', t => {
  const modell = ui.slice(ui.indexOf('    enum Art:'),ui.indexOf('    let sichtbar: Bool'));
  const swift = ['import Foundation','enum Color { case mint, blue, orange, cyan, indigo, purple }',
    'enum Universum {', modell, karte, '}', daten.replace('import SwiftUI',''), quelle, String.raw`
typealias P = Universum.Punkt
let paket = P(id:"tool:sendungen",name:"Sendungen",typ:.werkzeug,farbe:.cyan,zweck:"Dienst")
let rechnung = P(id:"tool:dokument_suchen",name:"Suche",typ:.werkzeug,farbe:.cyan,zweck:"Dienst")
let fremd = P(id:"tool:neu",name:"Sendungen",typ:.werkzeug,farbe:.cyan,zweck:"Alter Text")
let haus = P(id:"tool:smarthome",name:"Haus",typ:.haus,farbe:.mint,zweck:"Dienst")
let app = P(id:"app:sendungen",name:"App",typ:.app,farbe:.cyan,zweck:"App")
precondition(fremd.hilfe == nil && fremd.passt("Alter Text") && !fremd.passt("Paket"))
precondition(haus.hilfe != nil && app.hilfe == nil && !app.passt("Paket"))
let ast = P(id:"ast",name:"Ast",typ:.gruppe,farbe:.cyan,zweck:"",kinder:[paket,rechnung,fremd,app])
let wurzel = P(id:"wurzel",name:"Alle",typ:.mitte,farbe:.mint,zweck:"",kinder:[ast])
precondition(paket.passt("PAKET") && rechnung.passt("rechnung"))
precondition(wurzel.funde("Paket",nurAktiv:false,aktiv:[]).map(\.id) == [paket.id])
precondition(wurzel.funde("Rechnung",nurAktiv:false,aktiv:[]).map(\.id) == [rechnung.id])
precondition(wurzel.funde("Paket",nurAktiv:true,aktiv:[]).isEmpty)
let treffer = Universum.Kartenast.baum(wurzel,offen:[],suche:"Rechnung",nurAktiv:false,aktiv:[])
precondition(treffer.count == 1 && treffer[0].offen && treffer[0].kinder.map(\.id) == [rechnung.id])
precondition(Universum.Kartenast.baum(wurzel,offen:[],suche:"Rechnung",nurAktiv:true,aktiv:[]).isEmpty)
let namen: [String] = ${JSON.stringify(namen)}
let daten: [String: Any] = ["version": 1, "anbieter": [], "apps": [], "bausteine": [],
                           "werkzeuge": namen.map { ["name": $0, "text": "Test"] }]
let katalog = try UniversumDaten.katalog(daten, vonStartseite: true)
precondition(katalog.kinder.flatMap(\.kinder).count == namen.count)
func meldung(_ wort: String, _ aktiv: Bool = true) -> String? {
    katalog.filterHinweis(wort, nurAktiv: aktiv, vonStartseite: true, ganzeUebersicht: true)
}
precondition(meldung("Paket") == "2 Treffer sind ausgeblendet")
precondition(meldung("Rechnung") == "1 Treffer ist ausgeblendet")
precondition(meldung("") == nil && meldung("NirgendsXYZ") == nil && meldung("Paket", false) == nil)
let lauf = Universum.Aufruf(ki: "ki:test", werkzeug: "tool:sendungen", art: .lesen, anzahl: 1)
precondition(katalog.funde("Paket", nurAktiv: true, aktiv: []).isEmpty)
precondition(katalog.funde("Paket", nurAktiv: true, aktiv: [lauf]).map(\.id) == ["tool:sendungen"])
precondition(katalog.funde("Rechnung", nurAktiv: true, aktiv: [lauf]).isEmpty)
precondition(katalog.funde("Rechnung", nurAktiv: false, aktiv: [lauf]).map(\.id) == ["tool:dokument_suchen"])
let ids = Set(katalog.funde("Paket", nurAktiv: false, aktiv: []).map(\.id))
precondition(ids == ["tool:sendungen", "tool:mitdenken"])
let karte = Universum.Kartenast.baum(katalog, offen: [], suche: "Paket", nurAktiv: false, aktiv: [])
precondition(Set(karte.flatMap(\.kinder).map(\.id)) == ids)
precondition(ast.filterHinweis("Paket", nurAktiv: true, vonStartseite: false, ganzeUebersicht: false) == "1 Treffer ist ausgeblendet")
print("OK")
`].join('\n');
  const r = spawnSync('swift',['-'],{input:swift,encoding:'utf8',timeout:60000});
  if (r.error?.code === 'ENOENT') return t.skip('Swift fehlt');
  assert.ifError(r.error);
  assert.equal(r.status,0,r.stderr);
  assert.equal(r.stdout.trim(),'OK');
});

const wirkungen = {
  werkzeug_suchen: 'senden',
  dokument_lesen: 'lege',
  traderepublic: 'speichere',
  video_lesen: 'starte',
  geheimnis: 'melden',
  mail: 'ordne',
  kalender: 'trage',
  sendungen: 'nehme',
  einkauf: 'lege',
  orte: 'stelle',
  zeitplaene: 'starten',
  mitteilen: 'schicke',
  dokument_ablegen: 'speichere',
  dokument_aendern: 'verschiebe',
  dokument_kopieren: 'erstelle',
  dokument_loeschen: 'verschiebe',
  dokumente_abgleich: 'erfasse',
  mail_anhang_ablegen: 'speichere',
  papierkorb: 'hole',
  teilen: 'starte',
  aufraeumen: 'verschiebe',
  projekte: 'schicke',
  archiv: 'übernehme',
  aufgaben: 'lege',
  bau_auftrag: 'merke',
  vorgang_setzen: 'lege',
  vorgang_loeschen: 'lege',
  vorgang_eintrag: 'ergänze',
  beobachten: 'melde',
  zeigen: 'blende',
  finanzen: 'übernehme',
  geld_limit: 'merke',
  sparkasse: 'leite',
  vertraege: 'erfasse',
  ueberweisen: 'leite',
  empfaenger_hinzufuegen: 'speichere',
  smarthome: 'schalten',
  alexa: 'speichere',
  auto: 'bediene',
  fernseher: 'steuere',
  pc: 'bediene',
  desktop: 'bediene',
  bedienen: 'merke',
  browser: 'bediene',
  browser_anmelden: 'melde',
  browser_hoch: 'öffne',
  seite: 'erstelle',
  mediathek: 'speichere',
  tiktok: 'veröffentliche',
  stimmen_studio: 'erstelle',
  bild_erzeugen: 'erstelle',
  mitschrift: 'schalte',
  wissen: 'legen',
  wissen_schreiben: 'merke',
  lernen: 'behalte',
  staerken: 'aktualisiere',
  mitdenken: 'merke',
  kuemmern: 'starten',
  ki_fragen: 'schicke',
  befehl: 'führe',
  secret_setzen: 'hinterlege',
  github: 'bearbeite',
  deploy_key: 'richte',
  dns: 'ändere',
  dyndns: 'passe',
  proxmox: 'steuere',
  eintrag_setzen: 'speichere',
  eintrag_loeschen: 'lösche',
  app_einstellungen: 'passe',
  aktualisieren: 'aktualisieren',
  verbrauch: 'stelle',
  hauptpasswort_setzen: 'ändere',
  hauptpasswort_vergessen: 'schicke',
  app: 'ändern',
  sperren: 'sperre',
};

test('Jede verändernde Funktion benennt ihre Wirkung, auch bei Anzeige und Prüfung', () => {
  const saetze = new Map(zeilen.map(([,id,satz]) => [id,satz]));
  const fehlen = Object.entries(wirkungen).filter(([id,wort]) =>
    !saetze.get(id)?.toLowerCase().split(/[^\p{L}]+/u).includes(wort));
  assert.deepEqual(fehlen.map(([id]) => id), []);
  for (const id of ['zeigen','sperren']) {
    assert.match(saetze.get(id), /Hubai/);
    assert.doesNotMatch(zeilen.find(m => m[1] === id)[0], /Hausmeister/);
  }
  assert.match(saetze.get('tiktok'), /Entwurf.*plane.*veröffentliche/);
  assert.match(saetze.get('dns'), /frage vor dem Löschen/);
  assert.doesNotMatch(saetze.get('sparkasse'), /frage.*Abruf/);
});

test('Nur die eigene Taste kopiert das reine Beispiel und bestätigt es auch für VoiceOver', () => {
  const kopie = ui.match(/private struct BeispielKopie: View \{[\s\S]+?\n    \}/)?.[0];
  assert.ok(kopie);
  assert.match(ui, /BeispielKopie\(text: hilfe.beispiel\)\.id\(punkt.id\)/);
  assert.match(kopie, /Button \{\s*UIPasteboard\.general\.string = text\s*quittung = UUID\(\)/);
  assert.equal((ui.match(/UIPasteboard/g) ?? []).length, 1);
  assert.match(kopie, /frame\(minWidth: 44, minHeight: 44\)/);
  assert.match(kopie, /accessibilityLabel\("Beispiel kopieren"\)/);
  assert.match(kopie, /UIAccessibility.post\(notification: .announcement, argument: "Kopiert"\)/);
  assert.match(kopie, /Text\("Kopiert"\)/);
  assert.doesNotMatch(kopie, /HubaiAPI|URLSession|send\(|senden\(|openURL|onTapGesture/);
});

test('Leere Suche erklärt nur wirklich ausgeblendete Treffer im vollständigen Katalog', () => {
  const titel = new Map([...daten.matchAll(/^\s*"([^"]+)": \(\.\w+, "([^"]+)"\)/gm)]
    .map(m => [m[1],m[2]]));
  const saetze = new Map(zeilen.map(([,id,satz]) => [id, satz]));
  const suche = wort => namen.filter(id => [titel.get(id),saetze.get(id)]
    .some(text => text.toLowerCase().includes(wort.toLowerCase())));
  assert.equal(titel.size,namen.length);
  assert.deepEqual(suche('Paket'), ['sendungen','mitdenken']);
  assert.deepEqual(suche('Rechnung'), ['dokument_suchen']);
  const format = ui.match(/anzahl == 1 \? "([^"]+)" : "([^"]+)"/);
  assert.ok(format);
  const meldung = n => n === 1 ? format[1] : format[2].replace('\\(anzahl)',String(n));
  assert.equal(meldung(suche('Rechnung').length),'1 Treffer ist ausgeblendet');
  assert.equal(meldung(suche('Paket').length),'2 Treffer sind ausgeblendet');
  assert.match(ui, /guard nurAktiv, !begriff.isEmpty else \{ return nil \}/);
  assert.match(ui, /guard anzahl > 0 else \{ return nil \}/);
  assert.match(ui, /Button\("Filter ausschalten"\) \{[\s\S]*?nurAktiv = false/);
  assert.match(ui, /aeste.isEmpty && !hatBereiche \{\s*suchLeerstand/);
  assert.match(ui, /treffer.isEmpty && funde.isEmpty && !hatBereiche \{\s*suchLeerstand/);
  assert.match(ui, /bereiche == nil && dienste.isEmpty && auftrag == nil \{\s*suchLeerstand/);
});

const folgen = {
  seite: [/auf Wunsch/i, /jeder mit Link/, /alle Einträge ändern und löschen/],
  smarthome: [/Abläufe anlegen oder löschen/],
  stimmen_studio: [/mit Erlaubnis Stimmen nachbilden/],
  archiv: [/neuen Chat/],
  aufraeumen: [/Projekte ins Archiv/, /Wissen/],
  sparkasse: [/archiviere Umsätze/, /Bank-App bestätigst/],
  dokument_ablegen: [/automatisch mitschreiben/],
  mitschrift: [/mit deinem Ja/, /einzelne Aufnahmen/],
  pc: [/Ablage kopieren/],
  browser: [/speichere Dateien/, /nach deinem Ja Käufe/],
  secret_setzen: [/verschlüsselt bei GitHub/],
  staerken: [/aktualisiere.*Helferprogramme/, /starte Recherchen/],
  mitdenken: [/kann ich selbst handeln/, /merke mir dein Nein/],
  teilen: [/Helfer/, /speichere.*Chat/],
  beobachten: [/Arbeit.*anstoßen/],
  aktualisieren: [/neu starten/],
  sendungen: [/Mails/, /melde/],
  github: [/übernehme/, /frage vor Löschanfragen/],
  wissen_schreiben: [/ersetzen/],
  werkzeug_suchen: [/Suchwörter.*senden/],
  dokument_lesen: [/ZIP/, /dauerhaft in der Ablage/, /Datei.*ab\./],
  traderepublic: [/deinem Ja/, /Depot und Umsätze im Finanzarchiv/, /Mitteilung/],
  video_lesen: [/Ohne Untertitel/, /Mitschrift im Hintergrund/, /live/, /abgewählt/],
  geheimnis: [/Tresorwert/, /Hauptpasswort/, /Zugriff.*Mitteilung.*melden/],
  mediathek: [/speichere Links und Fortschritt/, /Handy.*Link.*Antippen/],
  ki_konten: [/hinterlegte Zugänge/, /Anmeldefehler/],
  browser_anmelden: [/Passwörter/, /hohem Schutz/],
  eintrag_setzen: [/Tresor/, /lösche.*Download/],
  papierkorb: [/automatisch/, /Frist/],
  bild_erzeugen: [/Vorlagen/, /Anbieter/],
  app: [/sofort/],
};

for (const [id, merkmale] of Object.entries(folgen)) {
  test('Folgen und Grenzen von ' + id, () => {
    const [, , satz, beispiel] = zeilen.find(m => m[1] === id);
    for (const merkmal of merkmale) assert.match(satz, merkmal);
    if (id === 'ki_konten') {
      assert.doesNotMatch(satz + beispiel, /angemeldet|eingeloggt/i);
      assert.ok(!Object.hasOwn(wirkungen, id));
    } else {
      assert.ok(Object.hasOwn(wirkungen, id));
    }
    if (id === 'mediathek') assert.doesNotMatch(satz, /speichere.*(Filme|Serien)/);
  });
}
