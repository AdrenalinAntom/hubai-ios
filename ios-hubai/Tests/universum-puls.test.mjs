import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'

const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const feld = lies('UniversumSternfeld'), ui = lies('Universum')

test('Das Sternfeld zeichnet aktive Aufrufe mit Pfeil, ohne Bewegung bleibt nur die feste Spur',()=>{
  assert.match(ui,/raum\(anzeige\.aktiv\(um: \.now, in: wurzel\)\)/)
  assert.match(feld,/aktiv = neu\.aktiv/)
  assert.match(feld,/let aktivZeit: Double\? = ruhig \? nil : CACurrentMediaTime\(\)/)
  assert.match(feld,/for p in UniversumPuls\.spuren\(aktiv,index:index,bild:zu,zeit:aktivZeit\) \{\s*c\.setStrokeColor\(UIColor\.systemMint\.withAlphaComponent\(p\.staerke\)/)
  assert.match(feld,/c\.move\(to:p\.start\); c\.addLine\(to:p\.spitze\); c\.strokePath\(\)/)
  assert.match(feld,/c\.move\(to:p\.links\); c\.addLine\(to:p\.spitze\); c\.addLine\(to:p\.rechts\); c\.strokePath\(\)\s*if let pos = p\.punkt/)
  assert.doesNotMatch(feld,/Timer|TimelineView|\.random\(/)
})

test('Swift prüft echte Paare, Richtung, Puls, Ruhe, Ablauf und Entzug',t=>{
  const modell = ui.slice(ui.indexOf('    enum Art:'),ui.indexOf('    let sichtbar: Bool'))
  const puls = feld.slice(feld.indexOf('private struct UniversumPuls {'))
  assert.ok(puls.includes('static func spuren('))
  const probe = String.raw`
@main struct Probe {
    static func main() {
        typealias U = Universum
        typealias B = UniversumRaum.Bild
        typealias P = UniversumPuls
        let lesen = U.Aufruf(ki:"ki:chatgpt",werkzeug:"tool:mail",art:.lesen,anzahl:2)
        let schreiben = U.Aufruf(ki:lesen.ki,werkzeug:lesen.werkzeug,art:.schreiben,anzahl:1)
        let parallel = U.Aufruf(ki:"ki:gemini",werkzeug:lesen.werkzeug,art:.lesen,anzahl:1)
        let vorbei = U.Aufruf(ki:lesen.ki,werkzeug:"tool:kalender",art:.lesen,anzahl:0)
        let unbekannt = U.Aufruf(ki:"ki:fehlt",werkzeug:lesen.werkzeug,art:.lesen,anzahl:1)
        var wurzel = UniversumDaten.leer
        wurzel.kinder = [.init(id:lesen.ki,name:"A",typ:.ki,farbe:.mint,zweck:""),
                         .init(id:parallel.ki,name:"B",typ:.ki,farbe:.blue,zweck:""),
                         .init(id:lesen.werkzeug,name:"Post",typ:.werkzeug,farbe:.orange,zweck:""),
                         .init(id:vorbei.werkzeug,name:"Termine",typ:.werkzeug,farbe:.orange,zweck:"")]
        let ids = [lesen.ki:1, parallel.ki:2, lesen.werkzeug:3, vorbei.werkzeug:4]
        func bild(_ i: Int, _ x: CGFloat, _ y: CGFloat) -> B {
            B(index:i,mitte:CGPoint(x:x,y:y),radius:8,abstand:1,licht:1)
        }
        let bilder = [1:bild(1,0,0), 2:bild(2,240,0), 3:bild(3,120,0), 4:bild(4,120,120)]
        let start = ContinuousClock.now
        func zeit(_ ms: Int) -> ContinuousClock.Instant { start.advanced(by:.milliseconds(ms)) }
        var anzeige = U.Anzeige()
        func aktiv(_ ms: Int) -> [U.Aufruf] { anzeige.aktiv(um:zeit(ms),in:wurzel) }
        func spuren(_ ms: Int, _ phase: Double?) -> [P] {
            P.spuren(aktiv(ms),index:ids,bild:bilder,zeit:phase)
        }
        precondition(spuren(0,0).isEmpty)
        let stand = U.Stand(version:1,jetzt:1,aktiv:[lesen,schreiben,parallel,vorbei,unbekannt],anbieter:nil)
        anzeige.empfange(.init(verbunden:true,erlaubt:true,stand:stand),seit:start,um:zeit(10))
        let ruhig = spuren(11,nil)
        precondition(aktiv(11).count == 3 && ruhig.count == 2 && ruhig.allSatisfy { $0.punkt == nil })
        let anfang = spuren(11,0), mitte = spuren(11,0.8), ende = spuren(11,1.6)
        for i in ruhig.indices {
            let p = ruhig[i], richtung: CGFloat = i == 0 ? 1 : -1
            precondition((p.spitze.x - p.start.x) * richtung > 0 && p.spitze.y == 0)
            precondition((p.spitze.x - p.links.x) * richtung > 0 && p.links.y * p.rechts.y < 0)
            precondition(p.spitze == mitte[i].spitze && p.links == mitte[i].links && p.rechts == mitte[i].rechts)
            precondition(anfang[i].punkt == p.start && ende[i].punkt == p.start)
            precondition(mitte[i].punkt!.x == (p.start.x + p.spitze.x)/2)
            precondition(anfang[i].staerke > 0.5 && anfang[i].staerke < mitte[i].staerke)
            precondition(ende[i].staerke == anfang[i].staerke && mitte[i].staerke <= 1)
        }
        let termin = U.Aufruf(ki:lesen.ki,werkzeug:vorbei.werkzeug,art:.lesen,anzahl:1)
        precondition(P.spuren([lesen,termin],index:ids,bild:bilder,zeit:nil).count == 2)
        var gedreht = bilder
        gedreht[3] = bild(3,0,-120)
        let oben = P.spuren([lesen],index:ids,bild:gedreht,zeit:0.4)[0]
        precondition(oben.spitze.y < oben.punkt!.y && oben.punkt!.y < oben.start.y)
        precondition(oben.links.x * oben.rechts.x < 0 && oben.links.y > oben.spitze.y)
        gedreht[3] = bild(3,0,0)
        precondition(P.spuren([lesen],index:ids,bild:gedreht,zeit:0).isEmpty)
        gedreht[3] = nil
        precondition(P.spuren(aktiv(11),index:ids,bild:gedreht,zeit:nil).isEmpty)
        precondition(spuren(4999,nil).count == 2 && spuren(5000,0).isEmpty)
        anzeige.empfange(.init(verbunden:true,erlaubt:false,stand:stand),seit:zeit(20),um:zeit(21))
        precondition(spuren(22,nil).isEmpty)
        print("Puls geprüft")
    }
}
`
  const r = swiftLauf({
    'Modell.swift':['import Foundation','enum Color { case mint, blue, orange, cyan, indigo, purple }',
      'enum Universum {',modell,'}',lies('UniversumDaten').replace('import SwiftUI','')].join('\n'),
    'Raum.swift':lies('UniversumRaum'),
    'Probe.swift':['import Foundation',puls,probe].join('\n')
  })
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/Puls geprüft/)
})
