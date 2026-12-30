import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'

const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8')
const flug = nativ.slice(nativ.indexOf('private final class KugelUebergang:'), nativ.indexOf('// MARK: - Chatblasen im neuen Aussehen'))

test('Nur der Universumsflug öffnet die Kugeloberfläche, Sterne folgen dem Kern', () => {
  assert.match(flug, /eintauchen \? \(auf \? 0\.56 : 0\.42\)/)
  assert.match(flug, /if eintauchen && !auf \{[^}]+wachsen\.timingFunction[^}]+\}\s*let licht = eintauchen \? tiefe\(in: bild, ort: ort, weit: weit, kreis: wachsen\) : nil/)
  assert.match(flug, /kern\.contents = bildKugel[^]*?saum\.contents = bildKugel\s*saum\.bounds = kern\.bounds\s*saum\.position = farbe\.position/)
  assert.match(flug, /randlicht\.type = \.radial[^]*?UIColor\.clear\.cgColor[^]*?saum\.mask = randlicht/)
  assert.match(flug, /licht\.addSublayer\(himmel\)[^]*?licht\.addSublayer\(saum\)[^]*?licht\.addSublayer\(kern\)/)
  assert.match(flug, /himmel\.position = kern\.position\s*himmel\.add\(ortswechsel,[^]*?himmel\.addSublayer\(sterne\)[^]*?flug\.values = Self\.sternflug\(ort: ort, weit: weit, ebene: ebene, auf: auf\)/)
  assert.doesNotMatch(flug, /snapshotView|drawHierarchy|HubaiAPI|asyncAfter|Task\s*\{|Timer|CADisplayLink/)
})

test('Swift prüft Saum, Fluchtrichtung und Tiefenstaffelung in beiden Richtungen', t => {
  const teil = muster => {
    const treffer = flug.match(muster)
    assert.ok(treffer, String(muster))
    return treffer[0]
  }
  const code = `
import Foundation
final class CABasicAnimation {
    init(keyPath: String) { precondition(keyPath == "transform.scale") }
    var fromValue: CGFloat = 0, toValue: CGFloat = 0, duration = 0.0, timingFunction = 0
}
@main struct Probe {
    ${teil(/private static func sternflug\([^]*?\n    \}/)}
    static func main() {
        let kreis = CABasicAnimation(keyPath: "transform.scale")
        kreis.timingFunction = 17
        let d: CGFloat = 184
        struct Buehne { let bounds: CGRect }
        var geprueft = 0
        for (w,h) in [(320,568),(393,852),(744,1024)] {
            let buehne = Buehne(bounds:CGRect(x:0,y:0,width:w,height:h))
            for breite: CGFloat in [1,44,87.5,124,168,buehne.bounds.width] {
                for x: CGFloat in [0,buehne.bounds.midX] {
                    let ort = CGRect(x:x-breite/2,y:80,width:breite,height:breite)
                    ${teil(/let weit = hypot\(.+/)}
                    ${teil(/let faktor = ort\.width \/ d/)}
                    for auf in [true,false] {
                        kreis.duration = auf ? 0.56 : 0.42
                        ${teil(/let dauer = kreis\.duration/)}
                        ${teil(/let durchflug = CABasicAnimation[^]*?durchflug\.timingFunction = kreis\.timingFunction/)}
                        precondition(durchflug.duration == kreis.duration && durchflug.timingFunction == 17)
                        precondition(abs((auf ? durchflug.fromValue : durchflug.toValue)*d-breite) < 1e-8)
                        precondition(abs((auf ? durchflug.toValue : durchflug.fromValue)*d-2*weit) < 1e-8)
                    }
                    var fern: [Double] = []
                    for ebene in 0..<3 {
                        let hin = sternflug(ort:ort,weit:weit,ebene:ebene,auf:true)
                        let her = sternflug(ort:ort,weit:weit,ebene:ebene,auf:false)
                        precondition(hin.count >= 3 && hin.elementsEqual(her.reversed()))
                        precondition(abs(CGFloat(hin[0])*weit-breite/2) < 1e-8)
                        for k in 1..<hin.count {
                            precondition(hin[k].isFinite && hin[k] > hin[k-1])
                            if ebene > 0 { precondition(hin[k] > fern[k]) }
                        }
                        precondition(hin.last! >= 0.999 && hin.last! < 2.5)
                        fern = hin
                    }
                    geprueft += 1
                }
            }
        }
        print(geprueft, "Kugeln")
    }
}
`
  const r = swiftLauf({'Probe.swift':code})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code, 0, r.aus)
  assert.match(r.aus, /36 Kugeln/)
})
