import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {test} from 'node:test'
import {swiftLauf} from './uebersetzen.mjs'

const lies=name=>readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const n=lies('Nativ'), g=lies('Geteiltes')
function ausschnitt(s,von,bis) {
  const treffer=s.split(von)
  assert.equal(treffer.length,2,von)
  const ende=treffer[1].indexOf(bis)
  assert.ok(ende>0,bis)
  return treffer[1].slice(0,ende)
}

test('Beide Uploadwege, drei Darstellungen und die Rückgabe nutzen den exakten Anhang',()=>{
  assert.equal(n.match(/!anhaenge\.contains\(where: \{ \$0\.utf8\.elementsEqual\(pfad\.utf8\) \}\)/g)?.length,2)
  assert.equal(n.match(/entwurfsDateiOeffnen\(teil\)/g)?.length,3)
  assert.equal(n.match(/entwurfsDateiEntfernen\(teil\)/g)?.length,3)
  const alt=ausschnitt(n,'private var alterAnhangStreifen:','static func stempel()')
  assert.match(alt,/ForEach\(anhangEntwuerfe\) \{ teil in\s+if let p = teil\.pfad/)
  assert.match(alt,/guard umgebung\.neu else \{ return \}\s+entwurfsDateiOeffnen\(teil\)/)
  assert.match(n,/\.datei\(p, anhangInfos\[Data\(p\.utf8\)\]\)/)
  assert.equal(n.match(/anhangInfos = \[:\]/g)?.length,3)
  assert.doesNotMatch(n,/bilder\.firstIndex\(of: p\)|removeAll \{ \$0\.pfad == p \}/)
})

// Originale Ausdrücke in einem kleinen Swift-Rahmen. Kein Netzwerk und kein SwiftUI.
test('Gleich aussehende Dateinamen bleiben im Entwurf und in der Galerie getrennt',()=>{
  const frage=ausschnitt(n,'a.fragen = { p in\n','\n        }\n        a.vollbild = ')
  const dateien=ausschnitt(n,'private func anhaengeZuruecknehmen','private func rueckgabeNehmen')
  const rueckgabe=ausschnitt(n,'private func rueckgabeNehmen(_ r: SendeRueckgabe?) {','        if let grund = r.grund')
  const kacheln=ausschnitt(n,'    private func entwurfsDateiOeffnen','    private var alterAnhangStreifen:')
  const geteilt=ausschnitt(g,'struct AnhangInfo:','struct AnhangZeile:').trimEnd().split('\n')
  // Nur Deklarationen bis zum Ende von GeteilterInhalt.
  const teile=geteilt.slice(0,geteilt.lastIndexOf('}')+1).join('\n')
  const swift=String.raw`
import Foundation
struct AnhangInfo:${teile}
struct AnhangEntwurf {
    var id = UUID()
    var pfad: String?
}
struct SendeRueckgabe {
    var text = ""
    var anhaenge: [String]
    var sprache = false
    var geteilt = GeteilterInhalt()
}
enum ChatParser { static func istBild(_ p: String) -> Bool { p.hasSuffix(".jpg") } }
enum HubaiAPI { static func dateiURL(_ p: String) -> String { p } }
struct VollbildAuswahl { var pfade:[String]; var start:Int }
final class Umgebung { var weg:String?; func oeffnen(_ p:String){ weg=p } }
final class Probe {
    let umgebung = Umgebung()
    var anhangEntwuerfe:[AnhangEntwurf] = []
    var anhaenge:[String] { anhangEntwuerfe.compactMap(\.pfad) }
    var anhangInfos:[Data:AnhangInfo] = [:]
    var vollbild:VollbildAuswahl?
    var links:[String]=[]
    var fokus=false, ausSprache=false, eingabe=""
    func hatAnhangplatz()->Bool { anhangEntwuerfe.count<10 }
    func frage(_ p:String) {
        ${frage}
    }
    private func anhaengeZuruecknehmen${dateien}
    func nehmen(_ r:SendeRueckgabe?) {
        ${rueckgabe}
    }
    private func entwurfsDateiOeffnen${kacheln}
    func gleich(_ soll:[String?])->Bool {
        anhangEntwuerfe.map{$0.pfad.map{Array($0.utf8)}} == soll.map{$0.map{Array($0.utf8)}}
    }
    func pruefen(_ x:String,_ y:String) {
        let selbe=x.utf8.elementsEqual(y.utf8)
        frage(x); fokus=false; frage(y)
        precondition(gleich(selbe ? [x]:[x,y]) && fokus)
        let zweiter=Probe()
        zweiter.frage(y)
        let offen=AnhangEntwurf(pfad:nil)
        zweiter.anhangEntwuerfe.append(offen)
        zweiter.nehmen(SendeRueckgabe(anhaenge:[x]))
        precondition(zweiter.gleich(selbe ? [x,nil]:[x,y,nil]))
        precondition(zweiter.anhangEntwuerfe.last?.id==offen.id)
    }
    func galerie(_ a:String,_ b:String) {
        let info=GeteilterInhalt.aus(ids:["id"],links:[],anhaenge:[a,b],
            infos:[["bytes":9,"sek":3],["bytes":17,"sek":6]],text:"")
        nehmen(SendeRueckgabe(anhaenge:[a,b],geteilt:info))
        precondition(anhangInfos.count==2)
        precondition(anhangInfos[Data(a.utf8)]==AnhangInfo(bytes:9,sek:3))
        precondition(anhangInfos[Data(b.utf8)]==AnhangInfo(bytes:17,sek:6))
        let erste=anhangEntwuerfe[0], zweite=anhangEntwuerfe[1]
        let andere=AnhangEntwurf(pfad:"A/Brief.txt")
        anhangEntwuerfe.insert(andere,at:0)
        anhangEntwuerfe.insert(AnhangEntwurf(pfad:nil),at:2)
        entwurfsDateiOeffnen(zweite)
        precondition(vollbild?.start==1)
        precondition(vollbild?.pfade.map{Data($0.utf8)} == [Data(a.utf8),Data(b.utf8)])
        vollbild=nil
        var veraltet=zweite
        veraltet.pfad=a
        entwurfsDateiOeffnen(veraltet)
        entwurfsDateiEntfernen(veraltet)
        precondition(vollbild==nil && umgebung.weg==nil && anhangEntwuerfe.count==4)
        entwurfsDateiOeffnen(andere)
        precondition(umgebung.weg==andere.pfad)
        umgebung.weg=nil
        entwurfsDateiEntfernen(erste)
        precondition(gleich([andere.pfad,nil,b]) && anhangInfos.count==1 && anhangInfos[Data(b.utf8)]?.sek==6)
        entwurfsDateiOeffnen(erste)
        precondition(vollbild==nil && umgebung.weg==nil)
        entwurfsDateiOeffnen(zweite)
        precondition(vollbild?.start==0)
        entwurfsDateiEntfernen(zweite)
        precondition(anhangInfos.isEmpty && gleich([andere.pfad,nil]))
    }
}
@main struct Test {
    static func main() {
        let a="A/\u{c4}.jpg", b="A/A\u{308}.jpg", c="B/\u{c4}.jpg"
        precondition(a == b && !a.utf8.elementsEqual(b.utf8))
        for (x,y) in [(a,b),(b,a),(a,a),(a,c)] { Probe().pruefen(x,y) }
        Probe().galerie(a,b)
        Probe().galerie(b,a)
        let voll=Probe(), liste=(1...10).map{String($0)}
        for p in liste { voll.frage(p) }
        voll.fokus=false
        voll.frage(b)
        precondition(voll.gleich(liste) && !voll.fokus)
        print("Entwurf OK")
    }
}
`
  const r=swiftLauf({'Entwurf.swift':swift})
  assert.ok(r)
  assert.equal(r.code,0,r.aus)
  assert.equal(r.aus.trim(),'Entwurf OK')
})
