// node --test ios-hubai/Tests/universum-v8-raumtest.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const ui = lies('Universum');
const anfang = ui.indexOf('    enum Art:');
const ende = ui.indexOf('    let sichtbar: Bool', anfang);
assert.ok(anfang >= 0 && ende > anfang, 'Modellgrenzen in Universum.swift prüfen');
const modell = ui.slice(anfang, ende);
const groesse = Number(ui.match(/private let groesse = (\d+)/)?.[1]);

test('Raumzuordnung vor Trefferfilter, Gruppierung nach Raum-ID und Seitenbegrenzung', () => {
  assert.match(modell, /func auswahl\([\s\S]*?raumNamen\(liste\.compactMap[\s\S]*?return liste\.compactMap/);
  assert.match(ui, /Dictionary\(grouping: liste, by: \{ \$0\.raum\?\.id \}\)/);
  assert.equal(groesse, 12);
  assert.ok(ui.includes('liste.dropFirst(index * groesse).prefix(groesse)'));
});

// Nur die SwiftUI-Farben ersetzen. Auswahl, Freigabe und Sicht stammen aus der App.
const swift = [
  'import Foundation',
  'enum Color { case mint, blue, orange, cyan, indigo, purple }',
  'enum Universum {', modell, '}',
  lies('UniversumDaten').replace('import SwiftUI', ''),
  'let breite = ' + groesse,
  String.raw`
typealias F = Universum.Freigabe
let recht = UUID(), anderes = UUID()
let start = ContinuousClock.now
func t(_ i: Int) -> ContinuousClock.Instant { start.advanced(by: .milliseconds(i)) }
var anzeige = Universum.Anzeige()
let stand = Universum.Stand(version: 1, jetzt: 7, aktiv: [], anbieter: nil)
let ok = Universum.Eingang(verbunden: true, erlaubt: true, stand: stand)
anzeige.empfange(ok, seit: t(0), um: t(1))
typealias Sicht = Universum.BereichsSicht
let a = Sicht(empfang: anzeige.empfang!, rechte: recht)
let fremd = Sicht(empfang: anzeige.empfang!, rechte: anderes)
let lampe = F.Eintrag(id:"x", name:"Lampe", art:.geraet, zustand:.an, raum:.init(id:"r", name:"Nord"))
let gruppe = F.Eintrag(id:"x", name:"Lichter", art:.gruppe, zustand:.aus, aktiv:true)
let abweichend = F.Eintrag(id:"x", name:"Leuchte", art:.geraet)
var inaktiv = gruppe
inaktiv.aktiv = false
func haus(_ liste: [F.Eintrag], _ suche: String = "", _ aktiv: Bool = false,
          sicht: Sicht = a) -> Universum.Bereichstreffer? {
    let daten = F(sicht:a, bestaetigtAm:t(2), jetzt:7, laufendeKoordinatoren:[],
                  haus:liste, projekte:nil, laufendeAufgaben:[:])
    return Universum.Bereichstreffer.aktuell(aktiv:true, freigabe:daten, bereichsSicht:sicht,
        anzeige:anzeige, um:t(3), suche:suche, nurAktiv:aktiv)
}
for liste in [[lampe,gruppe],[gruppe,lampe],[lampe,gruppe,lampe,gruppe]] {
    precondition(F.auswahl(liste, art:.geraet, nurAktiv:false, suche:"") == [lampe])
    precondition(F.auswahl(liste, art:.gruppe, nurAktiv:false, suche:"") == [gruppe])
    let beide = haus(liste)
    precondition(beide?.geraete == [lampe] && beide?.gruppen == [gruppe])
    precondition(haus(liste,"",true)?.geraete?.isEmpty == true)
    precondition(haus(liste,"",true)?.gruppen == [gruppe])
    precondition(haus(liste,"Lampe")?.gruppen == nil)
    precondition(haus(liste,sicht:fremd) == nil)
}
let widerspruch = haus([lampe,abweichend,gruppe,lampe])
precondition(widerspruch?.geraete?.isEmpty == true && widerspruch?.gruppen == [gruppe])
precondition(haus([lampe,abweichend,gruppe],"Lampe") == nil)
precondition(haus([lampe,gruppe,inaktiv],"",true)?.gruppen?.isEmpty == true)
precondition(haus([lampe,gruppe,inaktiv])?.geraete == [lampe])
precondition(haus([gruppe])?.geraete?.isEmpty == true)
precondition(haus([lampe])?.gruppen?.isEmpty == true)

let sensor141 = F.Eintrag(id:"s", name:"Sensor", art:.geraet, raum:.init(id:"r", name:"Süd"), aktiv:true)
for paar in [[lampe,sensor141],[sensor141,lampe]] {
    let beide141 = haus(paar)!.geraete!
    precondition(beide141.count == 2 && beide141.allSatisfy { $0.raum == nil })
    precondition(haus(paar,"Nord") == nil && haus(paar,"Süd") == nil)
    precondition(haus(paar,sicht:fremd) == nil)
    let nurSensor = haus(paar,"",true)!.geraete!
    precondition(nurSensor.count == 1 && nurSensor[0].name == "Sensor" && nurSensor[0].raum == nil)
    let nurLampe = haus(paar,"Lampe")!.geraete!
    precondition(nurLampe.count == 1 && nurLampe[0].raum == nil && !nurLampe[0].aktiv)
}
var gleich141 = sensor141
gleich141.raum = lampe.raum
precondition(haus([lampe,gleich141])!.geraete!.allSatisfy { $0.raum?.name == "Nord" })
gleich141.raum = .init(id:"z",name:"Nord")
precondition(haus([lampe,gleich141])!.geraete!.compactMap { $0.raum?.id } == ["r","z"])
gleich141.raum = .init(id:"r",name:"Pfad/Datei")
precondition(haus([lampe,gleich141])!.geraete!.allSatisfy { $0.raum == nil })
let fremd141 = F.Eintrag(id:"u", name:"Pfad/Datei", art:.geraet, raum:sensor141.raum)
let ohne141 = haus([lampe,fremd141])!.geraete!
precondition(ohne141.count == 1 && ohne141[0].raum == nil)
let raum141 = Universum.Punkt(id:"r",name:"Nord",typ:.raum,farbe:.mint,zweck:"")
let raum142 = Universum.Punkt(id:"r",name:"Süd",typ:.raum,farbe:.mint,zweck:"")
let alterEintrag = Universum.Geraet(punkt:.init(id:"g",name:"Lampe",typ:.geraet,farbe:.mint,zweck:""),raumID:"r")
let alterBaum = Universum.raeume([raum141,raum142,raum141],[alterEintrag])
precondition(alterBaum.count == 1 && alterBaum[0].name == "Ohne Raum" && alterBaum[0].kinder.count == 1)
precondition(Universum.raeume([raum141,raum141],[alterEintrag]).count == 1)

// Der letzte Eintrag widerspricht dem ersten, auch jenseits der ersten Seite.
// Durch die Suche bleiben exakt n Treffer, durch Nur aktiv nur einer.
precondition(haus([])?.geraete == [])
for n in [1, breite-1, breite, breite+1, 2*breite, 999, 1000, 1001] {
    let mitte: [F.Eintrag] = (1..<n).map { i in
        .init(id:"m\(i)", name:"Lampe \(i)", art:.geraet, raum:.init(id:"z", name:"West"))
    }
    let liste = [lampe] + mitte + [sensor141]
    let alle = haus(liste)!.geraete!
    precondition(alle.count == n+1 && alle.first!.raum == nil && alle.last!.raum == nil)
    precondition(Array(alle.dropFirst().dropLast()) == mitte)
    let treffer = haus(liste, "Lampe")!
    let zeilen = treffer.geraete!
    precondition(zeilen.count == n && zeilen[0].raum == nil)
    precondition(haus(liste,"Nord") == nil && haus(liste,"Süd") == nil)
    precondition(haus(liste,"Lampe",true) == nil)
    precondition(haus(liste,"Sensor",true)?.geraete == [alle.last!])
    let zweite = Universum.Seitenwahl(filter:treffer.filter, seite:1)
    let index = zweite.index(fuer:treffer.filter, letzte:(zeilen.count-1)/breite)
    precondition(index == (n > breite ? 1 : 0))
    precondition(zweite.index(fuer:haus(liste)!.filter, letzte:1) == 0)
    precondition(haus(liste + [lampe],"Lampe")?.geraete == zeilen)
    let konflikt = haus(liste + [abweichend,gruppe])!
    precondition(konflikt.geraete?.count == n && konflikt.gruppen == [gruppe])
    precondition(konflikt.geraete!.allSatisfy { $0.id != lampe.id })
    precondition(haus(liste,"Lampe",sicht:fremd) == nil)
}

// Alle Geräte landen im selben Abschnitt ohne Raum. Der Widerspruch
// auf der Folgeseite darf auch nach einer Suche keinen Raumnamen liefern.
for n in [breite-1, breite, breite+1] {
    let vorn: [F.Eintrag] = (1..<n).map { i in
        .init(id:"v\(i)", name:"Licht \(i)", art:.geraet, raum:lampe.raum)
    }
    let liste = vorn + [sensor141]
    let alle = haus(liste)!.geraete!
    precondition(alle.count == n && alle.allSatisfy { $0.raum == nil })
    let licht = haus(liste,"Licht")!.geraete!
    precondition(licht.count == n-1 && licht.allSatisfy { $0.raum == nil })
    precondition(haus(liste,"Nord") == nil)
}

// Gleiche Serverzeit darf eine alte Freigabe nicht wiederbeleben.
func sichtbar(_ sicht: Sicht?, _ daten: F?, _ ms: Int, aktiv: Bool = true) -> Bool {
    Universum.Bereichstreffer.aktuell(aktiv:aktiv, freigabe:daten, bereichsSicht:sicht,
        anzeige:anzeige, um:t(ms), suche:"Sensor", nurAktiv:true) != nil
}
func beleg(_ sicht: Sicht, _ ms: Int) -> F {
    F(sicht:sicht, bestaetigtAm:t(ms), jetzt:7, laufendeKoordinatoren:[],
      haus:[lampe,sensor141], projekte:nil, laufendeAufgaben:[:])
}
let alt = beleg(a,2)
precondition(sichtbar(a,alt,3))
precondition(!sichtbar(nil,alt,3) && !sichtbar(a,nil,3) && !sichtbar(fremd,alt,3))
precondition(!sichtbar(a,alt,3,aktiv:false))
anzeige.empfange(ok, seit:t(4), um:t(5))
let neu = Sicht(empfang:anzeige.empfang!, rechte:recht)
precondition(!sichtbar(a,alt,6) && !sichtbar(neu,beleg(a,6),7))
let frisch = beleg(neu,7)
precondition(!sichtbar(neu,frisch,6) && sichtbar(neu,frisch,8))
precondition(sichtbar(neu,frisch,5003) && !sichtbar(neu,frisch,5004))
anzeige.empfange(ok, seit:t(5005), um:t(5006))
let letzteSicht = Sicht(empfang:anzeige.empfang!, rechte:recht)
let letzterBeleg = beleg(letzteSicht,5007)
precondition(sichtbar(letzteSicht,letzterBeleg,5008))
anzeige.empfange(.init(verbunden:true, erlaubt:false, stand:nil), seit:t(5009), um:t(5010))
precondition(!sichtbar(letzteSicht,letzterBeleg,5011))
print("Raumtest bestanden")
`].join('\n');

test('Swift-Modell mit Raumkonflikten, doppelten IDs, Filtern und Sichtwechsel', t => {
  const lauf = spawnSync('swift', ['-'], { input: swift, encoding: 'utf8', timeout: 60000 });
  if (lauf.error?.code === 'ENOENT') return t.skip('Swift fehlt – Modell nicht ausgeführt');
  assert.ifError(lauf.error);
  assert.equal(lauf.status, 0, lauf.stderr);
  assert.equal(lauf.stdout.trim(), 'Raumtest bestanden');
});
