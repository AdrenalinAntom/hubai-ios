// node --test ios-hubai/Tests/universum-hausansicht.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const ui = lies('Universum');
const haus = lies('UniversumHausansicht');
const modell = ui.slice(ui.indexOf('    enum Art:'), ui.indexOf('    let sichtbar: Bool'));
assert.ok(modell.includes('struct Bereichsquelle'));

test('Die Übergabe verwendet die vorhandenen Nachweise ohne weiteren Abruf', () => {
  assert.doesNotMatch(haus, /HubaiAPI|URLSession|FileManager|UserDefaults|UUID\(\)|\.aktualisieren\(/);
  assert.match(haus, /hausSicht\.sicht == sicht, hausSicht\.jetzt == jetzt/);
  assert.match(haus, /hausSicht\.bestaetigtAm == bestaetigtAm/);
  assert.match(haus, /guard sichtbar\.contains\(ziel\)/);
  assert.match(haus, /raumJeZiel\[ziel\] == raum\.id/);
  assert.match(haus, /wert\.aktiv && laufend\.contains\(ziel\)/);
  assert.match(ui, /await quelle\.bestaetigt[\s\S]*?angefragt == bereichsSicht[\s\S]*?daten\.gilt/);
});

test('Raumabschnitte und Aufklappzustand hängen an der Raumkennung', () => {
  assert.ok(ui.includes('Dictionary(grouping: liste, by: { $0.raum?.id })'));
  assert.ok(ui.includes('ForEach(namen, id: \\.id)'));
  assert.ok(ui.includes('raum(name.name, gruppen[name.id] ?? [], .raum(name.id))'));
  assert.ok(ui.includes('Bereichsliste.aufgeklappt(ort, in: $bedienung)') ||
            ui.includes('Self.aufgeklappt(ort, in: $bedienung)'));
  assert.ok(ui.includes('.id(quelle?.rechte)'));
});

test('Beim Zeichnen neu filtern und auch ohne Widerruf zum frühesten Ende aufwachen', () => {
  assert.match(haus, /return zeit < ende/);
  assert.match(haus, /var wecken = grenze[\s\S]*wecken = min\(wecken, ende\)/);
  assert.match(haus, /stand\?\.anzeigen[\s\S]*Bereichsrahmen\(daten: ausgabe\?\.treffer/);
  assert.match(haus, /\.task\(id: ende\)[\s\S]*sleep\(until: ende\)[\s\S]*geweckt = ende/);
});

const swift = [
  'import Foundation',
  'enum Color { case mint, blue, orange, cyan, indigo, purple }',
  'enum Universum {', modell, '}',
  lies('UniversumDaten').replace('import SwiftUI', ''),
  haus.split('#if canImport(SwiftUI)')[0],
  String.raw`
typealias U = Universum
typealias F = U.Freigabe
typealias H = U.Hausansicht
let start = ContinuousClock.now.advanced(by: .milliseconds(-100))
func t(_ ms: Int) -> ContinuousClock.Instant { start.advanced(by: .milliseconds(ms)) }
var anzeige = U.Anzeige()
let ok = U.Eingang(verbunden:true, erlaubt:true, stand:.init(version:1, jetzt:77, aktiv:[], anbieter:nil))
anzeige.empfange(ok, seit:t(0), um:t(1))
let a = U.BereichsSicht(empfang:anzeige.empfang!, rechte:UUID())
let b = U.BereichsSicht(empfang:a.empfang, rechte:UUID())
let lampe = F.Eintrag(id:"x", name:"Lampe", art:.geraet, zustand:.an, raum:.init(id:"r", name:"Nord"))
let licht = F.Eintrag(id:"y", name:"Licht", art:.geraet, zustand:.aus,
                      raum:.init(id:"s", name:"Nord"), aktiv:true)
let gruppe = F.Eintrag(id:"x", name:"Gruppe", art:.gruppe, aktiv:true)
let fremd = F.Eintrag(id:"z", name:"Fremd", art:.geraet,
                      raum:.init(id:"r", name:"Verdeckt"), aktiv:true)
let bestand = [lampe,licht,gruppe,fremd]
func daten(_ sicht: U.BereichsSicht, _ zeilen: [F.Eintrag], ms: Int = 2) -> F {
    F(sicht:sicht, bestaetigtAm:t(ms), jetzt:77, laufendeKoordinatoren:[],
      haus:zeilen, projekte:nil, laufendeAufgaben:[:])
}
func enden(_ ende: Int) -> [H.Recht: ContinuousClock.Instant] {
    [.name(.geraet("x")):t(ende), .name(.geraet("y")):t(ende), .name(.gruppe("x")):t(ende),
     .name(.geraet("z")):t(ende), .raum(.geraet("x"),"r"):t(ende), .raum(.geraet("y"),"s"):t(ende),
     .zustand(.geraet("x")):t(ende), .aktivitaet(.geraet("y")):t(ende),
     .aktivitaet(.gruppe("x")):t(ende), .aktivitaet(.geraet("z")):t(ende)]
}
func rechte(_ sicht: U.BereichsSicht, _ ziele: Set<H.Ziel>, ms: Int = 2, jetzt: Int64 = 77,
            fristen: [H.Recht: ContinuousClock.Instant] = enden(8000)) -> H {
    H(sicht:sicht, jetzt:jetzt, bestaetigtAm:t(ms), sichtbar:ziele,
      raumJeZiel:[.geraet("x"):"r", .geraet("y"):"s"],
      mitZustand:[.geraet("x")], laufend:[.geraet("y"), .geraet("z")], bestaetigteEnden:fristen)
}
func liste(_ f: U.Hausstand?, _ sicht: U.BereichsSicht?, suche: String = "", aktiv: Bool = false,
           offen: Bool = true, ms: Int = 4) -> U.Bereichstreffer? {
    f?.anzeigen(in:anzeige, sicht:sicht, offen:offen,
        filter:.init(suche:suche, nurAktiv:aktiv), um:t(ms)).treffer
}
func wecken(_ f: U.Hausstand?, _ sicht: U.BereichsSicht?, _ ms: Int) -> ContinuousClock.Instant? {
    f?.anzeigen(in:anzeige, sicht:sicht, offen:true,
        filter:.init(suche:"", nurAktiv:false), um:t(ms)).wecken
}
let ziele: Set<H.Ziel> = [.geraet("x"), .geraet("y"), .gruppe("x")]
let roh = daten(a,bestand)
let erlaubt = rechte(a,ziele)
let quelle = U.Bereichsquelle.ausAnzeige(rechte:a.rechte) { _,_ in (roh,erlaubt) }
let leer = U.Bereichsquelle.ausAnzeige(rechte:a.rechte) { _,_ in nil }
let keinStand = await leer.bestaetigt(a,in:anzeige)
precondition(keinStand == nil)
let beleg = await quelle.bestaetigt(a,in:anzeige)
let beide = liste(beleg,a)!
let geraete = beide.geraete!
precondition(geraete.map(\.name) == ["Lampe","Licht"])
precondition(geraete.compactMap { $0.raum?.name } == ["Nord","Nord"])
precondition(geraete.compactMap { $0.raum?.id } == ["r","s"])
let abschnitte = Dictionary(grouping:geraete,by:{ $0.raum?.id })
precondition(abschnitte.count == 2 && abschnitte["r"]?.first?.id == "x" && abschnitte["s"]?.first?.id == "y")
var bedienung = U.Bereichsbedienung()
bedienung[aufgeklappt:.raum("r")] = true
precondition(!bedienung[aufgeklappt:.raum("s")])
precondition(geraete[0].zustand == .an && !geraete[0].aktiv)
precondition(geraete[1].zustand == nil && geraete[1].aktiv)
precondition(beide.gruppen?.first?.aktiv == false)
precondition(liste(beleg,a,aktiv:true)?.geraete?.map(\.id) == ["y"])
precondition(liste(beleg,a,suche:"Fremd") == nil && liste(beleg,a,suche:"Verdeckt") == nil)
precondition(liste(beleg,a,suche:"Nord")?.geraete?.count == 2)

// Gerät und Gruppe teilen eine Kennung, nie die Einzelrechte.
let nurGruppe = roh.mitHausansicht(rechte(a,[.gruppe("x")]))
precondition(liste(nurGruppe,a)?.geraete?.isEmpty == true)
precondition(liste(nurGruppe,a)?.gruppen?.map(\.name) == ["Gruppe"])
let ohneRaum = H(sicht:a, jetzt:77, bestaetigtAm:t(2), sichtbar:[.geraet("x")],
                  raumJeZiel:[.geraet("x"):"s"], mitZustand:[], laufend:[], bestaetigteEnden:enden(8000))
let einzeln = roh.mitHausansicht(ohneRaum)
precondition(liste(einzeln,a)?.geraete?.count == 1)
precondition(liste(einzeln,a)?.geraete?.first?.raum == nil)
precondition(liste(einzeln,a,suche:"Nord") == nil)
precondition(liste(einzeln,a)?.geraete?.first?.zustand == nil)
precondition(liste(einzeln,a)?.gruppen?.isEmpty == true)
let falscherLauf = H(sicht:a, jetzt:77, bestaetigtAm:t(2), sichtbar:[.geraet("x")],
                      raumJeZiel:[:], mitZustand:[], laufend:[.geraet("x")], bestaetigteEnden:enden(8000))
precondition(liste(roh.mitHausansicht(falscherLauf),a,aktiv:true)?.geraete?.isEmpty == true)
let pfad = F.Eintrag(id:"x",name:"Privat/Plan",art:.geraet)
precondition(liste(daten(a,[pfad]).mitHausansicht(erlaubt),a,suche:"Plan") == nil)
let unklar = F.Eintrag(id:"x", name:"Andere", art:.geraet)
let konflikt = daten(a,bestand+[unklar]).mitHausansicht(erlaubt)
precondition(liste(konflikt,a,suche:"Lampe") == nil)
precondition(liste(konflikt,a)?.gruppen?.count == 1)

// Weder fehlende noch veraltete Einzelrechte aus der Antwort ergänzen.
for fehlt in [nil, rechte(a,[]), rechte(b,ziele), rechte(a,ziele,ms:3), rechte(a,ziele,jetzt:76)] as [H?] {
    precondition(liste(roh.mitHausansicht(fehlt),a) == nil)
}
precondition(liste(beleg,nil) == nil && liste(beleg,b) == nil && liste(beleg,a,offen:false) == nil)
precondition(liste(beleg,a,ms:1) == nil && liste(beleg,a,ms:4999) != nil && liste(beleg,a,ms:5000) == nil)
let andererName = F.Eintrag(id:"x", name:"Neu", art:.geraet)
let aktuell = daten(b,[andererName]).mitHausansicht(rechte(b,[.geraet("x")]))
precondition(liste(aktuell,b)?.geraete?.map(\.name) == ["Neu"])
precondition(liste(aktuell,b,suche:"Lampe") == nil)

// Dieselbe gespeicherte Antwort wieder anzeigen, ohne Widerruf oder neuen Abruf.
let kurz = roh.mitHausansicht(rechte(a,ziele,fristen:enden(2000)))
precondition(wecken(kurz,a,4) == t(2000))
precondition(liste(kurz,a,ms:1999)?.geraete?.count == 2)
precondition(liste(kurz,a,ms:2000) == nil && liste(kurz,a,ms:2001) == nil)
precondition(wecken(kurz,a,2000) == nil && liste(kurz,a,suche:"Nord",ms:2001) == nil)
precondition(wecken(beleg,a,4) == t(5000))
precondition(liste(beleg,a,ms:5001) == nil)
precondition(liste(roh.mitHausansicht(rechte(a,ziele,fristen:[:])),a) == nil)
let nurFrist = roh.mitHausansicht(rechte(a,[],fristen:enden(8000)))
precondition(liste(nurFrist,a) == nil)
let zuSpaet = daten(a,bestand,ms:2001).mitHausansicht(rechte(a,ziele,ms:2001,fristen:enden(2000)))
precondition(liste(zuSpaet,a,ms:2001) == nil)
precondition(liste(kurz,b,ms:1999) == nil && wecken(kurz,nil,1999) == nil)

// Fristen für Raum, Zustand, Aktivität und Name wirken unabhängig.
var staffel = enden(8000)
staffel[.raum(.geraet("x"),"r")] = t(1000)
staffel[.zustand(.geraet("x"))] = t(1500)
staffel[.aktivitaet(.geraet("y"))] = t(2000)
staffel[.name(.geraet("x"))] = t(2500)
staffel[.name(.gruppe("x"))] = t(3000)
let getrennt = roh.mitHausansicht(rechte(a,ziele,fristen:staffel))
precondition(wecken(getrennt,a,4) == t(1000))
precondition(liste(getrennt,a,ms:999)?.geraete?.first?.raum?.id == "r")
precondition(liste(getrennt,a,ms:1000)?.geraete?.first?.raum == nil)
precondition(liste(getrennt,a,suche:"Nord",ms:1001)?.geraete?.map(\.id) == ["y"])
precondition(wecken(getrennt,a,1000) == t(1500))
precondition(liste(getrennt,a,ms:1499)?.geraete?.first?.zustand == .an)
precondition(liste(getrennt,a,ms:1500)?.geraete?.first?.zustand == nil)
precondition(wecken(getrennt,a,1501) == t(2000))
precondition(liste(getrennt,a,aktiv:true,ms:1999)?.geraete?.count == 1)
precondition(liste(getrennt,a,aktiv:true,ms:2000)?.geraete?.isEmpty == true)
precondition(liste(getrennt,a,ms:2001)?.geraete?.last?.aktiv == false)
precondition(wecken(getrennt,a,2001) == t(2500))
precondition(liste(getrennt,a,ms:2500)?.geraete?.map(\.id) == ["y"])
precondition(liste(getrennt,a,ms:2500)?.gruppen?.count == 1)
precondition(liste(getrennt,a,ms:3000)?.gruppen?.isEmpty == true)
precondition(wecken(getrennt,a,3000) == t(5000))

// Auch wenn eine abweichende Zuordnung später wegfällt, bleibt der Raum unklar.
let nachbar = F.Eintrag(id:"n", name:"Sensor", art:.geraet, raum:.init(id:"r", name:"Süd"))
let paar = H(sicht:a, jetzt:77, bestaetigtAm:t(2), sichtbar:[.geraet("x"),.geraet("n")],
    raumJeZiel:[.geraet("x"):"r",.geraet("n"):"r"], mitZustand:[], laufend:[],
    bestaetigteEnden:[.name(.geraet("x")):t(4000),.raum(.geraet("x"),"r"):t(4000),
                      .name(.geraet("n")):t(2000),.raum(.geraet("n"),"r"):t(2000)])
let raumkonflikt = daten(a,[lampe,nachbar]).mitHausansicht(paar)
precondition(liste(raumkonflikt,a,ms:1999)?.geraete?.count == 2)
precondition(liste(raumkonflikt,a,ms:2001)?.geraete?.count == 1)
precondition(liste(raumkonflikt,a,suche:"Nord",ms:2001) == nil)

// Späte Bestätigung startet die fünf Sekunden ab Versand nicht neu.
let spaet = daten(a,bestand,ms:4900).mitHausansicht(rechte(a,ziele,ms:4900))
precondition(liste(spaet,a,ms:4899) == nil && wecken(spaet,a,4900) == t(5000))
precondition(liste(spaet,a,ms:4999) != nil && liste(spaet,a,ms:5000) == nil)
let erneuert = daten(b,[andererName],ms:2100).mitHausansicht(rechte(b,ziele,ms:2100,fristen:enden(4000)))
precondition(liste(erneuert,b,ms:2099) == nil && liste(erneuert,a,ms:2101) == nil)
precondition(liste(erneuert,b,ms:2101)?.geraete?.map(\.name) == ["Neu"])
precondition(liste(erneuert,b,ms:4000) == nil)

// Dieselbe Serverzeit reicht nicht, die alte Antwort trifft verspätet ein.
anzeige.empfange(ok, seit:t(5), um:t(6))
let c = U.BereichsSicht(empfang:anzeige.empfang!, rechte:a.rechte)
let alt = await quelle.bestaetigt(c,in:anzeige)
precondition(alt == nil && liste(beleg,c,ms:8) == nil && liste(beleg,a,ms:8) == nil)
let neu = U.Bereichsquelle.ausAnzeige(rechte:c.rechte) { _,_ in
    (daten(c,[lampe],ms:7),rechte(c,[.geraet("x")],ms:7))
}
let frisch = await neu.bestaetigt(c,in:anzeige)
precondition(liste(frisch,c,ms:8)?.geraete?.map(\.name) == ["Lampe"])
anzeige.empfange(.init(verbunden:false,erlaubt:false,stand:nil),seit:t(9),um:t(10))
precondition(liste(frisch,c,ms:11) == nil)
print("Hausansicht geprüft")
`].join('\n');

test('Swift prüft die Hausansicht mit dem bestehenden Universum-Modell', t => {
  const lauf = spawnSync('swift', ['-'], { input: swift, encoding: 'utf8', timeout: 60000 });
  if (lauf.error?.code === 'ENOENT') return t.skip('Kein lokales Swift');
  assert.ifError(lauf.error);
  assert.equal(lauf.status, 0, lauf.stderr);
  assert.equal(lauf.stdout.trim(), 'Hausansicht geprüft');
});
