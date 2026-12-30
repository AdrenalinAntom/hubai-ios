import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'

const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const kugel = lies('Kugel')

test('Flug, Warten und Entfalten teilen die Rotation. Kein zweiter Dauerbetrieb', () => {
  const nativ = lies('Nativ')
  const flug = nativ.slice(nativ.indexOf('private final class KugelUebergang:'))
  const feld = lies('UniversumSternfeld')
  assert.match(kugel,/malen\(zeit: jetzt - KugelView\.beginn\)/)
  assert.match(kugel,/imUniversum \? UniversumDrehung\.lage\(t, fein: fein\)/)
  assert.match(kugel,/if !imUniversum \{\s+KugelView\.letzterWinkel/)
  assert.match(flug,/!UIAccessibility\.isReduceMotionEnabled && !ProcessInfo\.processInfo\.isLowPowerModeEnabled/)
  assert.match(flug,/kugel\.imUniversum = true\s+bild\.addSubview\(kugel\)[^]*?kugel\.bewegen\(true\)/)
  assert.match(flug,/setCompletionBlock[^]*?flugKugel\?\.bewegen\(false\)[^]*?flugKugel\?\.removeFromSuperview\(\)/)
  assert.match(lies('Universum'),/if !imFlug && kernflug != nil \{\s+KugelBild\(imUniversum: true\)/)
  assert.match(feld,/private func anhalten\(\) \{\s+kernEntfernen\(\)/)
  assert.match(feld,/flugKern\?\.bewegen\(false\)[^]*?flugKern\?\.removeFromSuperview\(\)/)
  assert.match(feld,/anteil > 0, kernflug != nil, !ruhig, window != nil else \{\s+kernEntfernen\(\)/)
  assert.match(feld,/ansicht\.imUniversum = true[^]*?ansicht\.center = kern\.mitte/)
})

test('Swift prüft die Übergänge und das Ende vor Freigabe der Tippziele', t => {
  const quelle = kugel.slice(kugel.indexOf('enum UniversumDrehung {'),kugel.indexOf('/// Füllt ihren Rahmen'))
  const probe = 'import Foundation\n' + quelle + '\n' + `
@main struct Probe {
    static func main() {
        for t in [0.0, 0.56, 1.2, 2 * Double.pi / 0.7, 86400.0] {
            let a = UniversumDrehung.lage(t, fein: 1)
            let b = UniversumDrehung.lage(t, fein: 1)
            precondition(a == b)
            let c = UniversumDrehung.lage(t + 1.0/30, fein: 1)
            precondition(abs(sin(c.winkel - a.winkel) - sin(0.7 / 30)) < 1e-9)
            precondition(abs(c.neigung - a.neigung) < 0.01 && abs(c.rollen - a.rollen) < 0.005)
        }
        var vorher = 1.0
        for i in -10...110 {
            let x = Double(i)/100
            let a = UniversumDrehung.anteil(offen: x)
            precondition(a <= vorher && a >= 0 && vorher - a < 0.05)
            if x <= 0.38 { precondition(a == 1) }
            if x >= 0.70 { precondition(a == 0) }
            vorher = a
        }
    }
}
`
  const r = swiftLauf({'Probe.swift':probe})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
})
