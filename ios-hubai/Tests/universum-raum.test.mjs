import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'
const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const raum=lies('UniversumRaum'), bild=lies('UniversumSternfeld'), ui=lies('Universum')

test('Räumlicher Start im freigegebenen Netz, vorhandene Liste für Suche, VoiceOver und große Schrift',()=>{
  assert.match(ui,/if vonStartseite && darstellung == \.raum \{\s*raum\(anzeige\.aktiv\(um: \.now, in: wurzel\)\)\s*\} else \{\s*ebenen/)
  assert.match(ui,/private var darstellung: Ansicht \{\s*ansicht\.sichtbar\(vorlesen: vorlesen, grosseSchrift: schrift\.isAccessibilitySize\)/)
  assert.match(lies('UniversumAnsichten'),/vorlesen \|\| grosseSchrift \? \.liste : self/)
  assert.match(ui,/UniversumSternfeld\(wurzel: wurzel, aktiv: aktiv, fokus: punkt\?\.id \?\? mitte\.id/)
  assert.match(ui,/if ast\.kinder\.contains\(where:[^\n]+\{\s*wechseln\(\[ast\.id\]\)\s*auswahl = id/)
  assert.match(ui,/details\(punkt, aktiv\)/)
  assert.match(ui,/Button \{ raumWahl\(wurzel.id\) \}/)
  assert.match(ui,/accessibilityLabel\("Liste und Suche"\)/)
  assert.doesNotMatch(raum+bild,/UserDefaults|URLSession|HubaiAPI|Threadstand|dokument_|\.post\(/)
  assert.match(lies('Nativ'),/kern\.contents = bildKugel[\s\S]+ortswechsel\.fromValue = NSValue\(cgPoint: farbe\.position\)/)
})

test('Berührungen gelten der gezeichneten Ansicht, Ruhe und Abbau beenden den Takt',()=>{
  assert.match(bild,/tipp\.require\(toFail:drehung\)\s*tipp\.require\(toFail:zoom\)/)
  assert.match(bild,/Raum\.treffer\(p,gezeichnet,in:bounds,schilder:schilder\.map \{ \$0\.0 \}\)/)
  assert.match(ui,/VStack\(spacing: 0\) \{\s*UniversumSternfeld\([\s\S]*?VStack\(spacing: 10\) \{\s*if let punkt/)
  assert.match(bild,/g\.state == \.ended && !ruhig && !zweiFinger/)
  assert.match(bild,/entfaltet > 0\.7, flug == nil/)
  assert.match(bild,/for ruf in aktiv \{\s*guard let ki = index\[ruf\.ki\], let ziel = index\[ruf\.werkzeug\]/)
  assert.match(bild,/guard takt == nil, !ruhig, window != nil/)
  assert.match(bild,/if aktiv\.isEmpty \{ anhalten\(\) \}/)
  assert.match(bild,/func abbauen\(\) \{\s*anhalten\(\)[\s\S]*waehlen = nil[\s\S]*layer.contents = nil/)
  assert.match(bild,/if window == nil \{ anhalten\(\) \}/)
  assert.match(bild,/if ruhig \{[\s\S]*entfaltet = 1\s*anhalten\(\)/)
})

test('Echte Drehung, Anflug, Tiefenfolge und Fingeranker auf drei Bildschirmgrößen', t=>{
  const fall=String.raw`
import Foundation
@main struct Probe {
    typealias R = UniversumRaum
    static func main() {
        let kinder = (0..<89).map { "x" + String($0) }
        let aeste: [(id:String,kinder:[String])] = [
            ("ki:claude",[]),("ki:gemini",[]),("ki:chatgpt",[]),
            ("apps",["a","b","c"]),("skills",["s","t"]),("tools",kinder)
        ]
        let o = R.orte(aeste)
        precondition(o.count == 101 && Set(o.map(\.id)).count == o.count)
        precondition(o[0].punkt == .zero && Set(o.map { $0.punkt.z }).count > 65)
        precondition(o.allSatisfy{ $0.tiefe == 0 || o[$0.eltern].tiefe == $0.tiefe-1 })
        for s in [CGSize(width:320,height:450),CGSize(width:393,height:692),CGSize(width:744,height:932)] {
            let rand = CGRect(origin:.zero,size:s).insetBy(dx:22,dy:22)
            let voll = CGRect(origin:.zero,size:s)
            let z = CGPoint(x:s.width/2,y:s.height/2)
            var k = R.Kamera()
            let leer = k.bild(o,in:s,offen:0)
            precondition(leer.count == 1 && leer[0].mitte == z)
            let normal = k.bild(o,in:s)
            precondition(normal.count == o.count)
            for b in normal where o[b.index].tiefe < 2 {
                precondition(rand.contains(b.mitte))
                precondition(R.treffer(b.mitte,normal,in:voll) == b.index, o[b.index].id)
            }
            let p = CGPoint(x:z.x+23,y:z.y-40)
            let anker = R.V(23,40,0)/R.Kamera.einheit(s)
            k.vergroessern(2.1,bei:p,in:s)
            let fix = k.bild([R.Ort(id:"fix",eltern:0,tiefe:0,punkt:anker)],in:s)[0]
            precondition(hypot(fix.mitte.x-p.x,fix.mitte.y-p.y)<0.001)
            k.vergroessern(0.0001,bei:z,in:s)
            precondition(k.zoom==0.72)
            k.vergroessern(100,bei:z,in:s)
            k.vergroessern(.nan,bei:z,in:s)
            precondition(k.zoom==7.5)
            k = R.Kamera()
            k.drehen(0,.pi)
            precondition(k.oben.y < -0.999 && k.vorne.z < -0.999)
            for i in 1...5000 { k.drehen(sin(Double(i))/7,0.008) }
            for v in [k.vorne,k.oben,k.rechts] {
                precondition(abs(v.x*v.x+v.y*v.y+v.z*v.z-1) < 1e-10)
            }
            precondition(k.bild(o,in:s).map(\.mitte) != normal.map(\.mitte))
            for (i,punkt) in o.enumerated() {
                k.ziel = punkt.punkt
                k.zoom = punkt.tiefe == 2 ? 4.2 : 1.94
                let bild = k.bild(o,in:s)
                let fokus = bild.first { $0.index == i }!
                precondition(fokus.mitte == z)
                precondition(bild.allSatisfy { $0.abstand>0.16 && $0.radius.isFinite && $0.mitte.x.isFinite && $0.mitte.y.isFinite })
                precondition(bild.map(\.abstand) == bild.map(\.abstand).sorted(by:>))
            }
            let vorn = R.Bild(index:2,mitte:z,radius:5,abstand:1,licht:1)
            let hinten = R.Bild(index:1,mitte:z,radius:25,abstand:3,licht:1)
            precondition(R.treffer(z,[hinten,vorn],in:voll) == 2)
            precondition(R.treffer(CGPoint(x:z.x+21,y:z.y),[vorn],in:voll) == 2)
            precondition(R.treffer(CGPoint(x:z.x+24,y:z.y),[vorn],in:voll) == nil)
            let weg = R.Bild(index:3,mitte:CGPoint(x:-10,y:200),radius:4,abstand:1,licht:1)
            precondition(R.treffer(CGPoint(x:3,y:200),[weg],in:voll) == nil)
            let verdeckt = R.Bild(index:4,mitte:CGPoint(x:109,y:100),radius:3,abstand:2,licht:1)
            let gross = R.Bild(index:5,mitte:CGPoint(x:100,y:100),radius:14,abstand:1,licht:1)
            precondition(R.treffer(CGPoint(x:116,y:100),[verdeckt,gross],in:voll) == 5)
            let mini = R.Bild(index:6,mitte:CGPoint(x:283,y:427),radius:3,abstand:1,licht:1)
            let blech = CGRect(x:228,y:416,width:88,height:25)
            let daneben = CGPoint(x:283,y:443)
            precondition(R.treffer(daneben,[mini],in:voll) == 6)
            precondition(R.treffer(daneben,[mini],in:voll,schilder:[blech]) == nil)
            var flug = R.Kamera()
            let angriff = CGPoint(x:z.x,y:z.y-1.10*R.Kamera.einheit(s))
            flug.zoomen(7.5,bei:angriff,in:s,orte:o)
            precondition(flug.zoom == 7.5)
            var sicher = flug
            _ = sicher.wischen(0,-Double.pi/2,in:s,orte:o)
            precondition(sicher.sichtbar(o,in:s))
            flug.drehen(0,-Double.pi/2)
            if s.width == 393 { precondition(!flug.sichtbar(o,in:s)) }
            for _ in 0..<120 { flug.zoomen(0.98,bei:z,in:s,orte:o) }
            precondition(flug.zoom == 0.72 && flug.ziel == .zero && flug.sichtbar(o,in:s))
        }
        print("Drei Ansichten, je 101 Punkte")
    }
}
`
  const r=swiftLauf({'Raum.swift':raum,'Probe.swift':fall})
  if(!r)return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/je 101 Punkte/)
})
