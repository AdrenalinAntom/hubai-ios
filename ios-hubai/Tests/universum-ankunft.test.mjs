import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'
const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const ui=lies('Universum'), nativ=lies('Nativ'), feld=lies('UniversumSternfeld')

test('Ein Startkern bei Übergabe, Ladezeit und erstem Bild, sofortige Bedienung bei Fehler',()=>{
  assert.match(nativ,/case \.wartet:\s*Label\("Universum wird geöffnet"[\s\S]*?\.modifier\(UniversumAnkunft\(imFlug: true\)\)/)
  assert.match(ui,/if rueckweg == nil && !lage\.fehler \{[\s\S]*?\.modifier\(UniversumAnkunft\(kernflug: kernflug\)\)/)
  const ankunft=ui.slice(ui.indexOf('struct UniversumAnkunft:'),ui.indexOf('struct Universum:'))
  assert.match(ankunft,/geo\.size\.height - UniversumRaum\.fuss/)
  assert.match(ankunft,/Image\("HubaiKugel"\)[\s\S]*?\.position\(mitte\)/)
  assert.match(ankunft,/guard !imFlug[\s\S]*?milliseconds\(400\)[\s\S]*?guard !Task\.isCancelled/)
  assert.doesNotMatch(ankunft,/HubaiAPI|Threadstand|\.post\(|\.task\.detached/)
  assert.match(nativ,/let d = 2 \* UniversumRaum\.startRadius[\s\S]*?UniversumRaum\.ankunft\(in: bild\.bounds, oben: rand\.top, unten: rand\.bottom\)/)
  assert.match(nativ,/groesse\.fromValue = auf \? faktor : 1\s*groesse\.toValue = auf \? 1 : faktor/)
  assert.match(ui,/transition\(ruhig \|\| vonStartseite \? \.identity/)
  assert.match(feld,/Raum\.gliedern\(voll,[\s\S]*?gezeichnet = bild\.filter/)
  assert.match(ui,/katalogSuche = vonStartseite && alsListe && weg\.isEmpty/)
  assert.match(ui,/katalog = try UniversumDaten\.katalog\(daten, vonStartseite: vonStartseite\)/)
  assert.match(ui,/ForEach\(funde\)[\s\S]*?if auswahl == fund\.id \{\s*details\(fund\.ziel, aktiv\)[\s\S]*?Button\("In 3D zeigen"\) \{\s*ansichtWaehlen\(\.raum\)\s*\}/)
  assert.match(ui,/private func ansichtsPfad\(_ neu: Ansicht\) \{\s*aktiveAuswahlPruefen\(\)\s*let ziel = auswahl[\s\S]*?raumWahl\(ziel\)/)
})

test('Katalog, parallele Aktivität, Suche und Projektion mit 89 Funktionen und drei Geräteformaten', t=>{
  const modell = ui.slice(ui.indexOf('    enum Art:'),ui.indexOf('    let sichtbar: Bool'))
  const probe = String.raw`
import Foundation
@main struct Probe {
    typealias R = UniversumRaum
    static func main() throws {
        let namen = """
        ueberweisen empfaenger_hinzufuegen stand server_stand befehl geheimnis secret_setzen
        github deploy_key dns dyndns proxmox browser_hoch eintrag_setzen
        eintrag_loeschen sparkasse einkauf browser bedienen webseiten_lesen websuche
        video_lesen werkzeug_suchen teilen stimmen_studio fernseher orte mediathek
        geld_limit traderepublic finanzen vertraege aufgaben empfaenger tiktok
        archiv desktop pc seite beobachten zeitplaene aufraeumen
        mail sendungen kalender smarthome papierkorb app_einstellungen browser_anmelden
        wissen wissen_schreiben aktualisieren staerken mitdenken kuemmern verbrauch
        lernen bau_auftrag mitteilen dokument_ablegen mail_anhang_ablegen dokumente fotos
        dokument_suchen dokument_lesen mitschrift dokumente_abgleich dokument_aendern dokument_kopieren dokument_loeschen
        hauptpasswort_setzen hauptpasswort_vergessen vorgaenge vorgang vorgang_setzen vorgang_loeschen vorgang_eintrag
        zeigen protokoll alexa auto ki_fragen bild_erzeugen app
        ki_modelle ki_konten projekte chats sperren
        """.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        precondition(namen.count == 89)
        var tools = namen.enumerated().map { ["name": $0.element, "text": "Beschreibung \($0.offset)"] }
        tools += [tools[0],["name":"verworfen","text":"privat/datei"],["name":"x/y","text":"Ungültig"]]
        var json: [String:Any] = ["version":1, "anbieter":["claude","chatgpt","gemini"].map { ["id":$0] },
            "apps":["Beispiel"], "bausteine":[["art":"skill","name":"A"],["art":"skill","name":"B"]],
            "werkzeuge":tools]
        let chat = try UniversumDaten.katalog(json, vonStartseite:false)
        let karte = Universum.kartenseite(chat.kinder,0)
        precondition(karte.map(\.id) == ["ki:claude","ki:chatgpt","ki:gemini","apps","skills","tools"])
        precondition(karte.last?.kinder.map(\.id) == namen.map { "tool:" + $0 })
        for id in ["websuche","webseiten_lesen","dokument_suchen","dokument_lesen","dokument_ablegen",
                   "dokument_aendern","wissen_schreiben","dokumente"] {
            precondition(karte.contains { $0.id == "ki:chatgpt" })
            precondition(karte.contains { $0.typ != .ki && $0.alle.contains { $0.id == "tool:" + id } })
        }
        let u = try UniversumDaten.katalog(json, vonStartseite:true)
        let gruppen = u.kinder.filter { $0.typ == .gruppe }
        precondition(gruppen.count == 8 && gruppen.allSatisfy { (1...20).contains($0.kinder.count) })
        let ziele = gruppen.flatMap { $0.kinder }
        precondition(ziele.count == 89 && Set(ziele.map(\.id)) == Set(namen.map { "tool:" + $0 }))
        precondition(ziele.allSatisfy { $0.kinder.isEmpty && $0.zweck.hasPrefix("Beschreibung ") })
        precondition(Set(u.alle.map(\.id)).count == u.alle.count)
        precondition(u.pfad(["funktionen:geraete","tool:smarthome"]).last?.typ == .haus)
        let aktiv = [Universum.Aufruf(ki:"ki:chatgpt",werkzeug:"tool:kalender",art:.lesen,anzahl:1),
                     Universum.Aufruf(ki:"ki:claude",werkzeug:"tool:mail_anhang_ablegen",art:.schreiben,anzahl:2)]
        let alle = u.funde("mAiL",nurAktiv:false,aktiv:aktiv)
        precondition(Set(alle.map(\.id)) == ["tool:mail", "tool:mail_anhang_ablegen"])
        let jetzt = u.funde("Mail",nurAktiv:true,aktiv:aktiv)
        precondition(jetzt.count == 1 && jetzt[0].ast.name == "Ablage" && jetzt[0].id == "tool:mail_anhang_ablegen")
        precondition(u.funde("Postfach",nurAktiv:true,aktiv:aktiv).isEmpty)
        precondition(u.funde("Termine",nurAktiv:true,aktiv:aktiv).map(\.id) == ["tool:kalender"])
        precondition(u.funde("Smart Home",nurAktiv:false,aktiv:[]).first?.ast.name == "Geräte")
        precondition(u.funde("Beschreibung 88",nurAktiv:false,aktiv:[]).map(\.id) == ["tool:sperren"])
        precondition(u.funde("",nurAktiv:false,aktiv:[]).isEmpty)
        json["werkzeuge"] = [["name":"mail_neu","text":"Neue Funktion"]]
        let neu = try UniversumDaten.katalog(json, vonStartseite:true)
        precondition(neu.kinder.filter { $0.typ == .gruppe }.map(\.name) == ["Weitere"])
        precondition(neu.alle.filter { $0.typ == .werkzeug }.map(\.id) == ["tool:mail_neu"])
        let orte = R.orte(u.kinder.map { ($0.id,$0.kinder.map(\.id)) })
        let live = Set(orte.indices.filter { aktiv.map(\.werkzeug).contains(orte[$0].id) })
        for (breite,hoehe,oben,unten) in [(320,568,20,0),(393,852,59,34),(744,1024,24,20)] as [(CGFloat,CGFloat,CGFloat,CGFloat)] {
            let fenster = CGRect(x:0,y:0,width:breite,height:hoehe)
            let ziel = R.ankunft(in:fenster,oben:oben,unten:unten)
            let feld = CGRect(x:0,y:0,width:breite,height:hoehe-oben-unten-48-56)
            let k = R.Kamera()
            let leer = k.bild(orte,in:feld.size,offen:0)
            precondition(leer.count == 1 && CGFloat(leer[0].radius) == R.startRadius)
            precondition(ziel.x == leer[0].mitte.x && ziel.y == leer[0].mitte.y+oben+48)
            for d in [56,72,130,168] { precondition(CGFloat(d) <= R.startRadius * 2) }
            let voll = k.bild(orte,in:feld.size)
            let v = R.gliedern(voll,orte:orte,fokus:0,aktiv:[],zoom:1)
            precondition(v.count < 50 && v.count > 16)
            let vLive = R.gliedern(voll,orte:orte,fokus:0,aktiv:live,zoom:1)
            precondition(live.count == 2 && live.isSubset(of:Set(vLive.map(\.index))))
            for b in v where orte[b.index].tiefe < 2 {
                precondition(feld.insetBy(dx:22,dy:22).contains(b.mitte))
                precondition(R.treffer(b.mitte,v,in:feld) == b.index,orte[b.index].id)
                let blatt = orte.indices.filter { orte[$0].eltern == b.index && orte[$0].tiefe == 2 }
                precondition(v.filter { blatt.contains($0.index) }.count <= 3)
                var nah = k
                nah.ziel = orte[b.index].punkt
                nah.zoom = 1.94
                let fokus = R.gliedern(nah.bild(orte,in:feld.size),orte:orte,fokus:b.index,aktiv:[],zoom:nah.zoom)
                precondition(Set(blatt).isSubset(of:Set(fokus.map(\.index))))
            }
            precondition(R.gliedern(voll,orte:orte,fokus:0,aktiv:[],zoom:1.75).count == voll.count)
        }
        print("89 Funktionen in acht Ästen")
    }
}
`
  const r = swiftLauf({'Modell.swift':['import Foundation','enum Color { case mint, blue, orange, cyan, indigo, purple }',
    'enum Universum {',modell,'}',lies('UniversumDaten').replace('import SwiftUI','')].join('\n'),
    'Raum.swift':lies('UniversumRaum'),'Probe.swift':probe})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/89 Funktionen in acht Ästen/)
})
