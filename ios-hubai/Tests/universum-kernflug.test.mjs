import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'
const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const ui=lies('Universum'), feld=lies('UniversumSternfeld'), raum=lies('UniversumRaum')

test('Kern bleibt an die freigegebene Ladesitzung gebunden, ohne neuen Datenabruf',()=>{
  const ladezeit=ui.slice(ui.indexOf('struct UniversumAnkunft:'),ui.indexOf('struct Universum:'))
  assert.match(ladezeit,/\.task\(id: kernflug\)[^]*guard let kernflug, !imFlug[^]*milliseconds\(120\)[^]*for _ in 0\.\.<32[^]*guard !Task\.isCancelled[^]*kernflug\.start \+ 0\.6/)
  assert.doesNotMatch(ladezeit,/while |Timer|TimelineView|\.post\(|\.detached/)
  assert.match(ui,/vonStartseite && !ruhig && darstellung == \.raum/)
  assert.match(ui,/private var darstellung: Ansicht \{\s*ansicht\.sichtbar\(vorlesen: vorlesen, grosseSchrift: schrift\.isAccessibilitySize\)/)
  assert.match(lies('UniversumAnsichten'),/vorlesen \|\| grosseSchrift \? \.liste : self/)
  assert.match(ui,/\.onChange\(of: kernBewegt\)[^]*?if !aktiv \{ kernflug = nil \}/)
  assert.match(ui,/private func leeren\([^]*?sitzung = UUID\(\)\s*kernflug = nil/)
  assert.match(ui,/guard empfangen else \{ leeren\(\); return \}\s*await abrufen\(\)/)
  assert.match(ui,/func abrufen\(\) async \{\s*var lauf = sitzung\s*kernflug = kernBewegt \? [^\n]+ : nil/)
  assert.match(ui,/guard lauf == sitzung[^]*?let stand = try UniversumDaten\.stand\(json\)[^]*?kernflug\?\.ankommen\(um: CACurrentMediaTime\(\)\)\s*eingang = wert/)
  assert.equal((ui.match(/HubaiAPI\.post\("universum",/g)||[]).length,1)
  assert.match(ui,/Ladeansicht\(sitzung: sitzung,[^]*?kernflug: kernBewegt \? kernflug : nil/)
  assert.match(ui,/UniversumSternfeld\(wurzel:[^]*?kernflug: kernBewegt \? kernflug : nil/)
  assert.match(feld,/func abbauen\(\) \{\s*anhalten\(\)\s*kernflug = nil/)
  assert.match(feld,/if ruhig \{\s*kernflug = nil/)
  assert.match(feld,/kamera\.bild\(orte,in:bounds\.size,offen:entfaltet,\s*vorlauf: kernflug\?\.vorlauf\(um: bildzeit\) \?\? 0\)/)
})

test('Swift prüft Übergang vor und nach dem Laden, späte Antworten, Wiederöffnung und normale Projektion',t=>{
  const code=String.raw`
import Foundation
@main struct Probe {
    typealias R = UniversumRaum
    static func main() {
        let start = 1512.375
        let orte = R.orte([("apps", ["test"]), ("funktionen:technik", ["eins","zwei"])])
        let kamera=R.Kamera()
        var folgen=0
        for s in [CGSize(width:320,height:444),CGSize(width:393,height:655),CGSize(width:580,height:254)] {
            func bild(_ offen: Double, _ vorlauf: Double) -> R.Bild {
                kamera.bild(orte,in:s,offen:offen,vorlauf:vorlauf).first{$0.index==0}!
            }
            for ms in [0,80,120,121,160,240,600,1200,3900] {
                let warten=Double(ms)/1000, ankunft=start+warten
                var flug=R.Kernflug(start:start)
                precondition(flug.vorlauf(um:start-1)==0 && flug.offen(um:ankunft)==0)
                let davor=Double(R.startRadius)-flug.vorlauf(um:ankunft)
                if ms<=120 { precondition(abs(davor-92)<0.00001) }
                if ms>=600 { precondition(abs(davor-85)<0.00001) }
                flug.ankommen(um:ankunft)
                flug.ankommen(um:ankunft+2)
                precondition(flug.antwort==ankunft)
                let erstes=bild(flug.offen(um:ankunft),flug.vorlauf(um:ankunft))
                precondition(abs(erstes.radius-davor)<0.00001)
                precondition(erstes.mitte==CGPoint(x:s.width/2,y:s.height/2))
                for hz in [60,120] {
                    var r=92.0
                    var alt:Int?, neu:Int?
                    for tick in 0...Int(ceil((warten+0.83)*Double(hz))) {
                        let zeit=start+Double(tick)/Double(hz)
                        let offen=flug.offen(um:zeit)
                        if zeit < ankunft { precondition(offen==0) }
                        let v=flug.vorlauf(um:zeit)
                        let jetzt=bild(offen,v)
                        let normal=kamera.bild(orte,in:s,offen:offen).first{$0.index==0}!
                        precondition(v>=0 && v<=7 && jetzt.radius<=normal.radius)
                        precondition(jetzt.radius<=r+0.00001 && r-jetzt.radius<2.5)
                        if alt==nil && normal.radius<=91 { alt=tick }
                        if neu==nil && jetzt.radius<=91 { neu=tick }
                        r=jetzt.radius
                    }
                    precondition(abs(r-31)<0.00001 && neu!<=alt!)
                    if ms==600 && hz==60 { precondition(neu==15 && alt==40) }
                    folgen+=1
                }
                precondition(flug.offen(um:ankunft+3)==1)
                let neu=R.Kernflug(start:ankunft+3)
                precondition(neu.antwort==nil && neu.vorlauf(um:ankunft+3)==0)
            }
        }
        precondition(folgen==54)
        print("54 Folgen")
    }
}
`
  const r=swiftLauf({'Raum.swift':raum,'Probe.swift':code})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/54 Folgen/)
})

test('Gesamtansicht vor einem Abbruch überspringt beim nächsten Versuch nicht den Kernflug',t=>{
  const teil=(text,von,bis)=>{
    const a=text.indexOf(von), b=text.indexOf(bis,a+von.length)
    assert.ok(a>=0 && b>a)
    return text.slice(a,b)
  }
  const leeren=teil(ui,'private func leeren(gesperrt:', '// Nur bei geöffnetem Netz')
  const waehlen=teil(ui,'private func raumWahl(', 'for ast in wurzel.kinder')
  const zentrieren=teil(feld,'if neu.zentrieren != mitte {','if auswahl != fokus')
  const mitte=feld.match(/private var mitte = \d+/)[0]
  const code=`
import Foundation
struct Eingang { let verbunden, erlaubt: Bool; let stand: Int? }
struct Anzeige { func empfange(_ e:Eingang,seit:ContinuousClock.Instant) {} }
struct Wurzel { let id: String }
enum UniversumDaten { static let leer = Wurzel(id:"hubai") }
struct Auftrag { let zentrieren: Int }
@main final class Probe {
    typealias Kamera=UniversumRaum.Kamera
    var sitzung=UUID(), kernflug:UniversumRaum.Kernflug?, raumMitte=0, freigabe:Int?
    var wurzel=UniversumDaten.leer, eingang=Eingang(verbunden:false,erlaubt:true,stand:nil)
    var anzeige=Anzeige(), laedt=false
    func wechseln(_ neu:[String]) {}
    ${leeren}
    ${waehlen}
    }
    ${mitte}
    func bild(_ neu:Auftrag, um zeit:Double) -> Double {
        var kamera=Kamera(), fokus=0, flug:Int?, bewegung=CGPoint.zero
        var entfaltet=kernflug!.offen(um:zeit)
        ${zentrieren}
        let orte=UniversumRaum.orte([])
        return kamera.bild(orte,in:CGSize(width:393,height:655),offen:entfaltet,
                            vorlauf:kernflug!.vorlauf(um:zeit))[0].radius
    }
    static func main() {
        for gesperrt in [false,true] {
            let p=Probe()
            let vorher=p.sitzung
            p.raumWahl("hubai")
            precondition(p.raumMitte==1)
            p.kernflug=UniversumRaum.Kernflug(start:1)
            p.leeren(gesperrt:gesperrt)
            precondition(p.kernflug==nil && p.sitzung != vorher && p.eingang.erlaubt == !gesperrt)
            if gesperrt { precondition(p.raumMitte==0); continue }
            p.kernflug=UniversumRaum.Kernflug(start:7)
            p.kernflug?.ankommen(um:8)
            precondition(p.bild(Auftrag(zentrieren:p.raumMitte),um:8)==85,"Altbefehl")
            p.raumWahl("hubai")
            precondition(p.bild(Auftrag(zentrieren:p.raumMitte),um:8)==31)
        }
        print("Neustart ohne Altbefehl")
    }
}
`
  const r=swiftLauf({'Raum.swift':raum,'Probe.swift':code})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/Neustart ohne Altbefehl/)
})
