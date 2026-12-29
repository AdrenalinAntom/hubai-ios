import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'

const lesen = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const n = lesen('Nativ'), a = lesen('HubaiApp'), u = lesen('Universum')
function teil(text,von,bis) {
  const x = text.split(von)
  assert.equal(x.length,2,von)
  assert.ok(x[1].indexOf(bis)>0,bis)
  return von+x[1].slice(0,x[1].indexOf(bis))
}
const rahmen = teil(n,'struct UniversumStartansicht:', 'final class StartUniversum:')
const blatt = teil(n,'final class StartUniversum:', 'final class KugelGespräch:')
const start = teil(a,'private func universumOeffnen(', 'private func kugelGespräch(')

test('Zur Startseite bleibt im eigenen Rahmen vor dem Abruf, im Netz und bei Fehler erreichbar',()=>{
  assert.match(rahmen,/switch bild \{\s*case \.wartet:\s*Label\("Universum wird geöffnet"[\s\S]+case \.offen:[\s\S]*inhalt\.environment\(\\\.scenePhase, \.active\)\s*case \.beendet:\s*Text\([^\n]+\s*\}\s*\}\s*\.safeAreaInset\(edge: \.top, spacing: 0\)/)
  assert.equal(rahmen.match(/inhalt\.environment/g)?.length,1)
  assert.match(rahmen,/\.safeAreaInset[\s\S]+Button\(action: inhalt\.uebersicht\) \{\s*Label\("Zur Startseite"[\s\S]*?fixedSize\(horizontal: false, vertical: true\)[\s\S]*?minHeight: 48/)
  assert.match(rahmen,/\.accessibilityAction\(\.escape\) \{ inhalt\.uebersicht\(\) \}/)
  assert.doesNotMatch(rahmen,/ScrollView|\.disabled\(|\.lineLimit\(|\.hidden\(|\.allowsHitTesting\(/)
  assert.match(u,/rueckweg: vonStartseite \? nil : rueckweg, uebersicht: uebersicht/)
  assert.match(u,/if !vonStartseite \{ Button\(rueckweg, action: uebersicht\) \}/)
  assert.match(u,/if phase == \.active && empfangen && eingang.erlaubt && eingang.verbunden \{\s*netzInhalt/)
})

test('Einblendung prüft die ursprüngliche Seite und das eigene Fenster. Unterbrechung beendet nur dieses Blatt',()=>{
  assert.match(start,/self\.startUniversum === blatt[\s\S]*blatt\.einblenden\(in: self\.viewIfLoaded\?\.window, freigegeben:\s*self\.presentedViewController === blatt && self\.seite == dokument &&\s*self\.geladen && self\.nimmtWeitereZieleAn\)/)
  assert.match(a,/var nimmtWeitereZieleAn: Bool \{ aktiv && frei && !verdeckt && !chatSchutz\.wartet \}/)
  assert.match(a,/if !frei \{ startUniversum\?\.beenden\(\) \}/)
  assert.match(blatt,/UIApplication\.willResignActiveNotification, UIApplication\.didEnterBackgroundNotification,\s*UIApplication\.protectedDataWillBecomeUnavailableNotification\] \{\s*NotificationCenter\.default\.addObserver\(self, selector: #selector\(unterbrochen\(_:\)\)/)
  assert.match(blatt,/selector: #selector\(unterbrochen\(_:\)\),\s*name: UIScene\.willDeactivateNotification, object: szene/)
  assert.match(blatt,/func unterbrochen\(_ meldung: Notification\) \{ beenden\(\) \}/)
  assert.match(blatt,/super\.viewDidDisappear\(animated\)\s*beenden\(\)\s*geschlossen\?\(\)/)
  assert.doesNotMatch(blatt,/didBecomeActiveNotification|willEnterForegroundNotification/)
  assert.match(start,/if !blatt\.eingeblendet \{ blatt\.zurueckNachStart = true; return \}/)
  assert.match(start,/if blatt\.viewIfLoaded\?\.isHidden == true \|\| blatt\.zurueckNachStart \{\s*if !blatt\.isBeingDismissed \{ blatt\.dismiss\(animated: false\)[^\n]*\n\s*return\s*\}\s*blatt\.einblenden/)
})

// Die echten Zustandswechsel und Fensterprüfungen mit nachgebildeten UIKit-Werten ausführen.
// Keine Aussage über die tatsächlich gezeichneten Pixel oder die auf dem iPhone gemeldete Phase.
test('Swift prüft Start ohne Szenenmeldung, Fensterwechsel, Pause und verfrühte Rückkehr',()=>{
  const zustand=teil(n,'enum UniversumStartbild {','/// Der Rückweg hängt')
  const wechsel=teil(blatt,'func einblenden(in fenster:', '    @objc private func unterbrochen')
    .replace(/        if let szene \{\s*NotificationCenter\.default\.addObserver\([^}]*\}/,'')
  const innen=u.match(/private var innen: Bool \{[^\n]+/)[0]
  const empfangen=u.match(/private var empfangen: Bool \{[^\n]+/)[0]
  const swift = ['import Foundation',zustand,
    'enum Phase {case inactive, background, active, foregroundActive}',
    'final class Szene { var activationState = Phase.foregroundActive }',
    'final class UIWindow { var isHidden=false; var windowScene:Szene? }',
    'final class Blick { var window:UIWindow?; var isHidden=false }',
    'final class UIApplication { static let shared=UIApplication(); var applicationState=Phase.active; var isProtectedDataAvailable=true }',
    'struct Rahmen { var bild=UniversumStartbild.wartet }',
    'final class Probe { var rootView=Rahmen(); var viewIfLoaded:Blick?=Blick()',
    'var eingeblendet=false, zurueckNachStart=false, isBeingDismissed=false',wechsel,'}',
    'struct Innen { var vonStartseite:Bool, eingetaucht=false, sichtbar=true; var phase:Phase',
    innen,empfangen,'var laedt:Bool { empfangen } }',
    '@main struct Test { static func main() {',
    'for phase in [Phase.inactive,.background,.active] {',
    '  precondition(Innen(vonStartseite:false,eingetaucht:true,phase:phase).laedt == (phase == .active))',
    '  precondition(!Innen(vonStartseite:false,phase:phase).laedt)',
    '  for nr in 0...13 {',
    '    let alt=Probe(), w=UIWindow(), app=UIApplication.shared',
    '    app.applicationState = nr == 1 ? .inactive : nr == 2 ? .background : .active',
    '    app.isProtectedDataAvailable = nr != 3',
    '    if nr==4 || nr==5 { w.windowScene=Szene() }',
    '    if nr==4 { w.windowScene?.activationState = .inactive }',
    '    w.isHidden = nr==6; alt.viewIfLoaded?.isHidden = nr==7',
    '    alt.viewIfLoaded?.window = nr==8 ? nil : nr==9 ? UIWindow() : w',
    '    alt.zurueckNachStart = nr==10; alt.isBeingDismissed = nr==11',
    '    precondition(alt.rootView.bild == .wartet)',
    '    if nr==12 { alt.beenden() }',
    '    alt.einblenden(in:w,freigegeben:nr != 13)',
    '    let aktiv = nr==0 || nr==5',
    '    precondition(alt.eingeblendet && alt.rootView.bild == (aktiv ? .offen : .beendet))',
    '    if aktiv { precondition(Innen(vonStartseite:true,phase:.active).laedt) }',
    '    alt.beenden(); app.applicationState = .active; app.isProtectedDataAvailable = true',
    '    let anderes=UIWindow(); alt.viewIfLoaded=Blick(); alt.viewIfLoaded?.window=anderes',
    '    alt.zurueckNachStart=false; alt.isBeingDismissed=false',
    '    alt.einblenden(in:anderes,freigegeben:true); precondition(alt.rootView.bild == .beendet)',
    '  }',
    '}', 'print("Start OK")', '} }'].join('\n')
  const r=swiftLauf({'Start.swift':swift})
  assert.ok(r)
  assert.equal(r.code,0,r.aus)
  assert.equal(r.aus.trim(),'Start OK')
})
