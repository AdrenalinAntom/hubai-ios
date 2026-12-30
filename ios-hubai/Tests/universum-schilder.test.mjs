import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'

const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const feld = lies('UniversumSternfeld')

test('Gezeichnete Schilder sind die Tippflächen. Nur Live-Endpunkte leuchten mintfarben',()=>{
  const namen = feld.slice(feld.indexOf('private func beschriften(freihalten pfeile: [CGRect])'),feld.indexOf('private struct UniversumPuls'))
  assert.match(namen,/Raum\.namensfolge\(gezeichnet, orte:orte, fokus:fokus\)/)
  assert.doesNotMatch(namen,/kamera\.zoom|hell\.contains/)
  assert.match(namen,/var stege = pfeile[^]*?var ringe = hell[^]*?stege:stege,ringe:ringe/)
  assert.match(namen,/Raum\.schild\(b,breite:w,haupt:haupt,in:bounds,bild:gezeichnet,[^]*?box = ort\.box[^]*?schilder\.append\(\(box,i\)\)/)
  assert.match(feld,/schilder\.first \{ \$0\.0\.contains\(p\) \}\?\.1 \?\?\s*Raum\.treffer/)
  assert.match(feld,/hell = UniversumPuls\.endpunkte\(aktiv, index:index\)/)
  assert.match(feld,/if hell\.contains\(i\) \{\s*schein\(c,p,[^\n]+\.systemMint/)
})

test('Swift prüft Astwechsel, Vorschau, Live-Paare und die Tippziele in 36 Perspektiven',t=>{
  const puls = feld.slice(feld.indexOf('private struct UniversumPuls {'))
  const probe = String.raw`
@main struct Probe {
    typealias R = UniversumRaum
    typealias A = Universum.Aufruf
    static func main() {
        let aeste = ["ki:chatgpt","ki:gemini","ki:claude","apps","skills","funktionen:alltag",
                     "funktionen:ablage","funktionen:projekte","funktionen:geld","funktionen:geraete",
                     "funktionen:medien","funktionen:wissen","funktionen:technik"]
        let technik = ["stand","app_einstellungen","aktualisieren","verbrauch","protokoll","app",
                       "server_stand","befehl","github","deploy_key","dns","dyndns","proxmox",
                       "geheimnis","secret_setzen","eintrag_setzen","eintrag_loeschen",
                       "hauptpasswort_setzen","hauptpasswort_vergessen","sperren"].map { "tool:" + $0 }
        let anzahl = [0,0,0,4,7,7,11,13,8,7,13,10,20]
        let o = R.orte(aeste.enumerated().map { i,id in
            let kinder = (0..<anzahl[i]).map { id + ":" + String($0) }
            return (id, id == "funktionen:technik" ? technik : kinder)
        })
        let index = Dictionary(uniqueKeysWithValues:o.indices.map { (o[$0].id,$0) })
        let haupt = aeste.map { index[$0]! }
        // Künstliche, unterschiedliche Schildbreiten in Punkten.
        let breite = Dictionary(uniqueKeysWithValues:zip(haupt,[62,52,52,42,40,46,53,60,65,51,94,55,58]))
        let ruf = A(ki:"ki:chatgpt",werkzeug:"tool:github",anzahl:1)
        let leer = A(ki:ruf.ki,werkzeug:"tool:server_stand",anzahl:0)
        let fehlt = A(ki:"ki:fehlt",werkzeug:"tool:stand",anzahl:1)
        let live = UniversumPuls.endpunkte([ruf,ruf,leer,fehlt],index:index)
        precondition(live == [index[ruf.ki]!,index[ruf.werkzeug]!])
        precondition(UniversumPuls.endpunkte([],index:index).isEmpty)
        let s = CGSize(width:320,height:444)
        // Die normale Position ist frei, würde aber einen Aktivitätsring
        // oder die Richtung eines Pfeils verdecken.
        let rahmen = CGRect(origin:.zero,size:s)
        let ast = R.Bild(index:1,mitte:CGPoint(x:160,y:42),radius:14,abstand:1,licht:1)
        let nachbar = R.Bild(index:2,mitte:CGPoint(x:123,y:73),radius:4,abstand:1,licht:1)
        let ring = CGRect(x:114,y:64,width:18,height:18)
        func name(_ ringe: Set<Int>, _ pfeile: [CGRect]) -> R.Schild {
            R.schild(ast,breite:60,haupt:true,in:rahmen,bild:[ast,nachbar],
                     schilder:[],stege:pfeile,ringe:ringe)!
        }
        precondition(name([],[]).box.intersects(ring) && !name([2],[]).box.intersects(ring))
        let ziel = R.Bild(index:index[ruf.werkzeug]!,mitte:CGPoint(x:176,y:73),radius:4,abstand:1,licht:1)
        let quelle = R.Bild(index:index[ruf.ki]!,mitte:CGPoint(x:80,y:73),radius:12,abstand:1,licht:1)
        let spur = UniversumPuls.spuren([ruf],index:index,bild:[ziel.index:ziel,quelle.index:quelle],zeit:nil)[0]
        precondition([spur.spitze,spur.links,spur.rechts].allSatisfy { spur.pfeil.contains($0) })
        precondition(name([],[]).box.intersects(spur.pfeil) && !name([],[spur.pfeil]).box.intersects(spur.pfeil))
        let voll = R.Kamera().bild(o,in:s)
        for zoom in [0.72,1.0,1.6,4.2] {
            let bild = R.gliedern(voll,orte:o,fokus:0,aktiv:live,zoom:zoom)
            precondition(bild.contains { o[$0.index].tiefe == 2 && !live.contains($0.index) })
            precondition(live.isSubset(of:Set(bild.map(\.index))))
            precondition(R.namensfolge(bild,orte:o,fokus:0).map(\.index) == haupt)
        }
        for id in ["apps","apps:1","skills","funktionen:technik","tool:github","ki:chatgpt"] {
            let i = index[id]!, ast = o[i].tiefe == 2 ? o[i].eltern : i
            let namen = R.namensfolge(voll,orte:o,fokus:i).map(\.index)
            let kinder = o.indices.filter { o[$0].eltern == ast }
            precondition(namen.first == i && Set(namen) == Set(haupt + kinder))
            precondition(Set(namen).count == namen.count)
            let ohneFokus = namen.dropFirst().filter { $0 != ast }
            precondition(ohneFokus.drop(while:{ o[$0].tiefe == 1 }).allSatisfy { o[$0].tiefe == 2 })
        }

        var sichtbar = 0, benannt = 0
        for (w,h) in [(320,444),(393,655),(580,254)] {
            let feld = CGRect(x:0,y:0,width:w,height:h)
            let rand = feld.insetBy(dx:6,dy:6)
            for zoom in [0.72,1.0,1.7] {
                for d in [0.0,0.3,1.2,2.4] {
                    var k = R.Kamera()
                    k.zoom = zoom
                    k.drehen(d,d*0.37)
                    let bild = R.gliedern(k.bild(o,in:feld.size),orte:o,fokus:0,aktiv:[],zoom:zoom)
                    var schilder = [CGRect](), stege = [CGRect]()
                    for p in R.namensfolge(bild,orte:o,fokus:0) {
                        let frei = rand.contains(p.mitte) && p.licht > 0.18 && R.treffer(p.mitte,bild,in:feld) == p.index
                        if frei { sichtbar += 1 }
                        guard let z = R.schild(p,breite:CGFloat(breite[p.index]!),haupt:true,in:feld,
                                               bild:bild,schilder:schilder,stege:stege) else { continue }
                        precondition(frei && rand.contains(z.box))
                        precondition(!(schilder+stege).contains { z.box.intersects($0) || z.steg.intersects($0) })
                        precondition(z.steg.contains(z.von) || z.steg.insetBy(dx:-1,dy:-1).contains(z.von))
                        precondition(z.box.insetBy(dx:-1,dy:-1).contains(z.bis))
                        for q in bild where q.index != p.index {
                            let r = CGFloat(q.radius)
                            let kreis = CGRect(x:q.mitte.x-r,y:q.mitte.y-r,width:2*r,height:2*r)
                            precondition(!z.box.intersects(kreis) && !z.steg.intersects(kreis))
                        }
                        benannt += 1
                        schilder.append(z.box)
                        stege.append(z.steg)
                    }
                    if d == 0 && zoom == 1 && w <= 393 { precondition(schilder.count == 13) }
                    for p in bild {
                        let vorher = R.treffer(p.mitte,bild,in:feld)
                        precondition(!schilder.contains { $0.contains(p.mitte) })
                        precondition(vorher == R.treffer(p.mitte,bild,in:feld,schilder:schilder))
                    }
                }
            }
        }
        precondition(sichtbar > 300 && benannt * 100 >= sichtbar * 82)

        let eng = CGRect(x:0,y:0,width:72,height:58)
        let p = R.Bild(index:1,mitte:CGPoint(x:36,y:29),radius:14,abstand:1,licht:1)
        precondition(R.schild(p,breite:56,haupt:true,in:eng,bild:[p],schilder:[],stege:[]) == nil)
        precondition(R.treffer(p.mitte,[p],in:eng) == 1)
        print("Perspektiven geprüft",benannt,sichtbar)
    }
}
`
  const swift = ['import Foundation','enum Universum { struct Aufruf { let ki, werkzeug:String; let anzahl:Int } }',puls,probe].join('\n')
  const r = swiftLauf({'Raum.swift':lies('UniversumRaum'),'Probe.swift':swift})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/Perspektiven geprüft/)
})
