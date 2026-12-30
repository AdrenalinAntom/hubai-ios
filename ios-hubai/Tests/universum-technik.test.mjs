import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'

test('Technik hat kurze Zuordnungslinien, der Detailkopf bleibt beim Scrollen erreichbar',()=>{
  const lies=name=>readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
  const ui=lies('Universum'), feld=lies('UniversumSternfeld')
  const detail=ui.slice(ui.indexOf('private func raumDetails('),ui.indexOf('private func raum('))
  assert.match(detail,/let titel = Text\(punkt\.name\)[^\n]*fixedSize\(\)/)
  assert.match(detail,/let inhalt = ScrollView \{\s*details\(punkt, aktiv, mitTitel: false\)/)
  assert.match(detail,/ViewThatFits \{\s*VStack[^]*?titel\s*Spacer[^]*?raumSchliessen[^]*?inhalt\s*\}\s*VStack[^]*?titel\.padding[^]*?inhalt\s*raumSchliessen/)
  assert.match(detail,/ScrollView \{\s*details\(punkt, aktiv\)[^]*?\.id\(punkt\.id\)/)
  assert.match(ui,/private var raumSchliessen:[^]*?Button \{ auswahl = nil \}[^]*?\.frame\(width: 44, height: 44\)[^]*?accessibilityLabel\("Schließen"\)/)
  assert.match(ui,/if let punkt \{\s*raumDetails\(punkt, aktiv\)\s*\.frame\(height: min\(226, geo\.size\.height \* 0\.32\)\)/)
  assert.match(ui,/mitte\.id == "funktionen:technik"[^]*?UniversumRaum\.familie\(punkt\.id\)/)
  assert.match(feld,/let technik = orte\[ast\]\.id == "funktionen:technik"[^]*?if technik \{\s*guard let ort = Raum\.technikSchild[^]*?box = ort\.box[^]*?stege\.append\(ort\.steg\)[^]*?schilder\.append\(\(box,i\)\)/)
})

test('Technik behält alle Ziele und freie Mitten bei sechs Größen und gedrehtem Netz', t=>{
  const raum=readFileSync(new URL('../Hubai/UniversumRaum.swift',import.meta.url),'utf8')
  const probe=String.raw`
import Foundation
@main struct Probe {
    typealias R = UniversumRaum
    static func main() {
        let familien = [
            ["stand","app_einstellungen","aktualisieren","verbrauch","protokoll","app"],
            ["server_stand","befehl","github","deploy_key","dns","dyndns","proxmox"],
            ["geheimnis","secret_setzen","eintrag_setzen","eintrag_loeschen","hauptpasswort_setzen","hauptpasswort_vergessen","sperren"]
        ].map { $0.map { "tool:" + $0 } }
        let ids = familien.flatMap { $0 }, ast = "funktionen:technik"
        for (g,gruppe) in familien.enumerated() {
            precondition(gruppe.allSatisfy { R.familie($0) == g })
        }
        precondition(["stand","app:stand","tool:neu"].allSatisfy { R.familie($0) == nil })
        let o = R.orte([(ast,ids)])
        precondition(o.map(\.id) == ["hubai",ast] + ids && Set(ids).count == 20)
        precondition(o.dropFirst(2).allSatisfy { $0.tiefe == 2 && $0.eltern == 1 })
        let anders = R.orte([(ast,Array(ids.reversed()))])
        for gruppe in familien {
            let orte = o.filter { gruppe.contains($0.id) }
            for katalog in [o,anders] {
                precondition(katalog.filter { gruppe.contains($0.id) && $0.vorschau }.count == 1)
            }
            for x in orte {
                let y = anders.first { $0.id == x.id }!
                precondition(x.punkt == y.punkt)
            }
        }
        // Bekannte Kennungen außerhalb der Technik und unbekannte darin behalten ihre Plätze.
        for zweig in ["tools","funktionen:wissen",ast] {
            let a = R.orte([(zweig,ids + ["tool:neu"])])
            let b = R.orte([(zweig,(0...20).map { "x\($0)" })])
            for i in a.indices where zweig != ast || a[i].id == "tool:neu" {
                precondition(a[i].punkt == b[i].punkt && a[i].vorschau == b[i].vorschau)
            }
        }

        let mitte = CGPoint(x:160,y:120), rand = CGRect(x:0,y:0,width:320,height:240)
        let ziel = R.Bild(index:2,mitte:mitte,radius:8,abstand:2,licht:1)
        let davor = R.Bild(index:3,mitte:mitte,radius:4,abstand:1,licht:0.1)
        precondition(R.technikSchild(ziel,breite:96,in:rand,bild:[ziel,davor],schilder:[],stege:[]) == nil)
        precondition(R.technikSchild(davor,breite:96,in:rand,bild:[davor],schilder:[],stege:[]) == nil)
        precondition(R.technikSchild(ziel,breite:320,in:rand,bild:[ziel],schilder:[],stege:[]) == nil)

        let formate = [(320,444),(375,543),(393,655),(430,730),(744,876),(580,254)]
        var nachbarn = 0
        for (w,h) in formate {
            let feld = CGRect(x:0,y:0,width:w,height:h)
            for d in [8,0,3,14,19] {
                var k = R.Kamera()
                k.ziel = o[1].punkt
                k.zoom = 1.94
                k.drehen(Double(d%8)*Double.pi/4,Double(d/8-1)*Double.pi/5)
                let bild = R.gliedern(k.bild(o,in:feld.size),orte:o,fokus:1,aktiv:[],zoom:k.zoom)
                let punkte = bild.reversed().filter { o[$0.index].eltern == 1 }
                var schilder = [CGRect](), stege = [CGRect]()
                for p in punkte {
                    // Künstliche Schildbreite, keine Annahme über iPhone-Schriftmaße.
                    guard let z = R.technikSchild(p,breite:96,in:feld,bild:bild,schilder:schilder,stege:stege) else { continue }
                    precondition(R.treffer(p.mitte,bild,in:feld) == p.index)
                    precondition(feld.insetBy(dx:6,dy:6).contains(z.box) && z.box.width >= 96)
                    precondition(!z.steg.isEmpty && z.steg.insetBy(dx:-1,dy:-1).intersects(z.box))
                    precondition(!(schilder+stege).contains { z.box.intersects($0) || z.steg.intersects($0) })
                    for q in bild where p.index != q.index {
                        let r = CGFloat(q.radius)
                        let kreis = CGRect(x:q.mitte.x-r,y:q.mitte.y-r,width:2*r,height:2*r)
                        precondition(!z.box.intersects(kreis) && !z.steg.intersects(kreis))
                    }
                    schilder.append(z.box)
                    stege.append(z.steg)
                }
                if d == 8 { precondition(!schilder.isEmpty && punkte.count == 20) }
                for p in punkte {
                    let vorher = R.treffer(p.mitte,bild,in:feld)
                    guard vorher == p.index else { precondition(d != 8); continue }
                    precondition(!schilder.contains { $0.contains(p.mitte) })
                    precondition(R.treffer(p.mitte,bild,in:feld,schilder:schilder) == p.index)
                    if d == 8 {
                        func abstand(_ q: R.Bild) -> CGFloat { hypot(q.mitte.x-p.mitte.x,q.mitte.y-p.mitte.y) }
                        let nah = punkte.filter { $0.index != p.index }.min { abstand($0) < abstand($1) }!
                        precondition(R.familie(o[p.index].id) == R.familie(o[nah.index].id))
                        nachbarn += 1
                    }
                }
            }
        }
        precondition(nachbarn == 120)
        print("120 freie Mitten mit Nachbar derselben Familie")
    }
}
`
  const r=swiftLauf({'Raum.swift':raum,'Probe.swift':probe})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/120 freie Mitten/)
})
