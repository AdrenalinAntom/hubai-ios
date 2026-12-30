import test from 'node:test'
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {swiftLauf} from './uebersetzen.mjs'
const lies = name => readFileSync(new URL('../Hubai/'+name+'.swift',import.meta.url),'utf8')
const ui=lies('Universum'), k=lies('UniversumAnsichten'), app=lies('HubaiApp')

test('Ein Ansichtsmenü, eine lokale Anzeigepräferenz, keine zusätzlichen Abrufe',()=>{
  assert.match(ui,/@AppStorage\("hubai\.universum\.ansicht"\) private var ansicht: Ansicht = \.raum/)
  assert.equal((ui.match(/@AppStorage/g)||[]).length,1)
  const menue=ui.slice(ui.indexOf('private func ansichtWaehlen('),ui.indexOf('@ViewBuilder private var ebenen:'))
  assert.match(menue,/if neu == \.karte \{[^]*?offeneAeste\.insert\(ast\.id\)[^]*?auswahl = ziel/)
  assert.match(menue,/text: Binding\(get: \{ suche \}, set: suchtext\)/)
  assert.doesNotMatch(menue,/\.onChange\(of: suche\)/)
  assert.match(menue,/leser\.scrollTo\(ziel, anchor: \.center\)[^]*?\.id\(weg\)\s*\.id\(darstellung\)/)
  assert.match(ui,/\.onChange\(of: darstellung\) \{ neu in[^]*?if vonStartseite \{ ansichtsPfad\(neu\) \}/)
  assert.match(ui,/Picker\("Ansicht", selection: Binding\(get: \{ darstellung \}, set: ansichtWaehlen\)\)/)
  assert.match(ui,/let alsListe = vonStartseite \? darstellung == \.liste : \(chatListe \|\| vorlesen \|\| schrift\.isAccessibilitySize\)/)
  assert.match(ui,/if darstellung == \.karte \{\s*baum\(aktiv,[^]*?else \{\s*katalogListe\(aktiv,/)
  assert.match(ui,/if vonStartseite && darstellung == \.raum \{\s*raum\(anzeige\.aktiv/)
  assert.match(ui,/Kartenast\.baum\(wurzel, offen: offeneAeste,[^]*?if offen \{\s*ForEach\(ast.kinder\)/)
  assert.match(ui,/if weg\.isEmpty, begriff\.isEmpty \{\s*lauflicht\(aktiv, kompakt: false\)/)
  assert.match(ui,/\.onChange\(of: sitzung\) \{ _ in\s*empfangslicht = nil\s*offeneAeste\.removeAll\(\)/)
  assert.doesNotMatch(k,/UserDefaults|HubaiAPI|URLSession|\.post\(|\.scheduledTimer/)
  assert.equal((ui.match(/HubaiAPI\.post\("universum",/g)||[]).length,1)
})

test('Auswahl folgt dem Ablauf und der Antwort, Aktivität bleibt bei reduzierter Bewegung lesbar',()=>{
  assert.match(ui,/if vonStartseite \{ fristPruefen\(um: \.now\) \}\s*anzeige\.ablaufen\(ende\)\s*if vonStartseite \{ aktiveAuswahlPruefen\(\) \}/)
  assert.match(ui,/if vonStartseite \{ fristPruefen\(um: jetzt\) \}\s*anzeige\.empfange\(wert, seit: start, um: jetzt\)[^]*?if vonStartseite \{ aktiveAuswahlPruefen\(\) \}\s*kernflug\?\.ankommen/)
  assert.match(ui,/if \(blatt \|\| offen\) && auswahl == punkt.id \{ details\(punkt, aktiv\) \}/)
  assert.match(ui,/if !weg\.isEmpty && auswahl == mitte\.id \{\s*listenzeile\(mitte, aktiv: aktiv\)/)
  assert.match(k,/TimelineView\(\.animation\([^)]*paused: ruhig\)\)/)
  assert.match(k,/let f = ruhig \? 0\.5 : t - floor\(t\)/)
  assert.ok(k.includes('.accessibilityLabel(Text("\\(von) verwendet \\(nach)"))'))
  assert.match(ui,/UniversumSpur\(von: erste\.quelle, nach: erste\.ziel, ruhig: ruhig\)/)
})

test('Große 2D-Äste zentrieren die Taste und bieten keinen zweiten Ebenenwechsel an',()=>{
  const ast=ui.slice(ui.indexOf('private func baum('),ui.indexOf('private var leerstand:'))
  assert.match(ast,/\.accessibilityValue\([^\n]+\n\s*\.id\(Astanker\(id: punkt\.id\)\)\s*if \(blatt \|\| offen\)/)
  assert.doesNotMatch(ast,/\.id\(punkt\.id\)/)
  assert.match(ast,/\.id\(kind.id\)\s*if auswahl == kind.id/)
  assert.match(ui,/if darstellung == \.karte && wurzel\.kinder\.contains\(where: \{ \$0\.id == ziel \}\) \{\s*leser\.scrollTo\(Astanker\(id: ziel\), anchor: \.center\)/)
  assert.match(ui,/zeigeKatalogZiel\(ziel, mit: leser\)[^]*?\.onChange\(of: kartenZiel\)[^]*?zeigeKatalogZiel\(auswahl \?\? ziel, mit: leser\)/)
  assert.match(ui,/if !punkt\.kinder\.isEmpty && punkt\.id != mitte\.id && \(!vonStartseite \|\| darstellung != \.karte\) \{\s*Button\("Hineinzoomen"\)/)
  assert.equal((ui.match(/Button\("Hineinzoomen"\)/g)||[]).length,1)
})

test('Nur echte sichtbare Vordergrund-Pushs senden ein leeres lokales Signal',()=>{
  const empfang=app.slice(app.indexOf('func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent'),app.indexOf('// Widgets und Kurzbefehle'))
  assert.match(empfang,/if !leer, n\.request\.trigger is UNPushNotificationTrigger \{\s*NotificationCenter\.default\.post\(name: \.universumEmpfang, object: nil\)\s*\}/)
  assert.equal((app.match(/\.post\(name: \.universumEmpfang/g)||[]).length,1)
  assert.doesNotMatch(empfang,/userInfo|\.identifier|URLSession/)
  assert.match(ui,/guard vonStartseite, bereichAktuell else \{ return \}\s*empfangslicht = Empfangslicht\(seit: \.now\)/)
  assert.match(ui,/guard let ende = empfangslicht\?\.bis[^]*?empfangslicht\?\.bis == ende \{ empfangslicht = nil \}/)
  assert.match(ui,/empfangslicht\?\.sichtbar\(um: \.now, offen: bereichAktuell\) == true/)
  assert.match(ui,/\.safeAreaInset\(edge: \.top, spacing: 0\) \{\s*if lichtAn \{\s*geraeteHinweis/)
  assert.match(ui,/if kompakt && lichtAn \{ geraeteHinweis \}/)
  assert.ok(empfang.indexOf('fertig(leer ?') < empfang.indexOf('.post(name: .universumEmpfang'))
})

test('Swift prüft Suchpfade und alle Ansichten mit parallelen echten Aufrufarten und Ablauf',t=>{
  const modell = ui.slice(ui.indexOf('    enum Art:'),ui.indexOf('    let sichtbar: Bool'))
  const baum=k.slice(k.indexOf('extension Universum {'),k.indexOf('struct UniversumSpur:'))
  const teil=(von,bis)=>ui.slice(ui.indexOf(von),ui.indexOf(bis))
  const wechsel=teil('    private func wechseln(', '    private func betreten(')
  const wahl=teil('    private func raumWahl(', '    private func raumTitel(')
  const pfad=teil('    private func ansichtWaehlen(', '    private var ansichtsmenue:')
  const taste=ui.match(/Button\("In 3D zeigen"\) \{([^{}]+)\}/)
  assert.ok(taste)
  const aktuell=teil('    private var bereichAktuell:', '    @ViewBuilder private var netzInhalt:')
  const hinweis=ui.match(/if kompakt, let erste = spuren\.first \{[^]*?Button \{([^]*?)\} label:/)
  const ast=ui.match(/private func listenzeile\(_ punkt: Punkt[^]*?let weiter = ([^\n]+)[^]*?Button \{([^]*?)\} label:/)
  const fundtaste=ui.match(/ForEach\(funde\) \{ fund in\s*Button \{([^]*?)\} label:/)
  assert.ok(fundtaste)
  const waehlen=teil('    private func aufrufe(', '    private func zeile(')
  const blitz=ui.match(/Button \{([^{}]*?nurAktiv\.toggle\(\)[^{}]*?)\} label:/)
  const asttaste=ui.match(/ForEach\(aeste\) \{ ast in[^]*?Button \{([^]*?)\} label:/)
  const kindtaste=ui.match(/ForEach\(ast.kinder\) \{ kind in\s*Button \{([^]*?)\} label:/)
  const schliessen=ui.match(/private func details\([^]*?Button\("Schließen"\) \{([^{}]*)\}/)
  const leertext=ui.match(/private var leerstand: some View \{\s*Text\(([^\n]+)\)/)
  assert.ok(blitz && asttaste && kindtaste && schliessen && leertext)
  const eingabe=teil('    private func suchtext(', '    private var suchenUndFiltern:')
  assert.ok(hinweis && ast)
  assert.match(ui,/if kompakt, let erste = spuren\.first \{\s*let lichtSitzung = sitzung\s*Button \{/)
  const steuerung=`
extension Universum {
    final class Navigation {
        var weg = [String](), auswahl: String?, suche = "", nurAktiv = false, seite = 0, raumMitte = 0
        var wurzel: Punkt, kartenZiel: String?, offeneAeste = Set<String>(), eingeklappt = Set<String>()
        var anzeige = Anzeige()
        var empfangslicht: Empfangslicht?
        struct Schrift { let isAccessibilitySize = false }
        let schrift = Schrift(), vonStartseite = true, vorlesen = false
        var ansicht = Ansicht.liste, sucht = true
        var empfangen = true, sitzung = UUID()
        var eingang = Eingang(verbunden:false,erlaubt:false,stand:nil)
        ${aktuell}
        ${waehlen}
        ${eingabe}
        func suchen(_ text: String) { suchtext(text) }
        func filtern() {
            ${blitz[1]}
        }
        func hinweis(_ lichtSitzung: UUID) {
            let vorher = darstellung
            ${hinweis[1]}
            if darstellung != vorher { ansichtsPfad(darstellung) }
        }
        func zeile(_ punkt: Punkt) {
            let weiter = ${ast[1]}
            ${ast[2]}
        }
        func fund(_ fund: Punkt.Fund) {
            ${fundtaste[1]}
        }
        func kartenAst(_ punkt: Punkt, offen: Bool) {
            let blatt=punkt.kinder.isEmpty
            let filter=nurAktiv || !suche.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty
            ${asttaste[1]}
        }
        func kartenKind(_ punkt: Punkt, _ kind: Punkt) {
            ${kindtaste[1]}
        }
        func schliessen() { ${schliessen[1]} }
        var leertext: String { ${leertext[1]} }
        func menue(_ neu: Ansicht) {
            let vorher = darstellung
            ansichtWaehlen(neu)
            if darstellung != vorher { ansichtsPfad(darstellung) }
        }
        var darstellung: Ansicht { ansicht.sichtbar(vorlesen:vorlesen,grosseSchrift:schrift.isAccessibilitySize) }
        init(_ u: Punkt) { wurzel = u }
        ${wechsel}
        ${wahl}
        ${pfad}
        func anzeige(_ a: Ansicht) { ansichtsPfad(a) }
        func zeigen(_ fund: Punkt) {
            let vorher = darstellung
            ${taste[1]}
            if darstellung != vorher { ansichtsPfad(darstellung) }
        }
        func frist(_ jetzt: ContinuousClock.Instant) { fristPruefen(um: jetzt) }
        func antwort(_ stand: Stand, _ jetzt: ContinuousClock.Instant) {
            fristPruefen(um: jetzt)
            anzeige.empfange(.init(verbunden:true,erlaubt:true,stand:stand),seit:jetzt,um:jetzt)
            aktiveAuswahlPruefen(um: jetzt)
            eingang = .init(verbunden:true,erlaubt:true,stand:stand)
        }
    }
}
`
  const probe = String.raw`
@main struct Probe {
    static func main() throws {
        typealias U = Universum
        let arten = U.Ansicht.allCases
        precondition(arten.map(\.rawValue) == ["3D","2D","Liste"])
        for a in arten {
            precondition(a.sichtbar(vorlesen:false,grosseSchrift:false) == a)
            precondition(a.sichtbar(vorlesen:true,grosseSchrift:false) == .liste)
            precondition(a.sichtbar(vorlesen:false,grosseSchrift:true) == .liste)
        }
        let netz: [String:Any] = ["version":1,"anbieter":[["id":"chatgpt"],["id":"claude"]],
            "apps":["Test-App"],"bausteine":[["art":"skill","name":"Probe"]],
            "werkzeuge":["auto","bedienen","mail","kalender","mitteilen"].map { ["name":$0,"text":"Dienst"] }]
        let u = try UniversumDaten.katalog(netz,vonStartseite:true)
        let json: [String:Any] = ["version":1,"jetzt":1,"aktiv":[
            ["ki":"chatgpt","werkzeug":"mail","art":"lesen","anzahl":2],
            ["ki":"claude","werkzeug":"auto","art":"lesen","anzahl":1],
            ["ki":"claude","werkzeug":"mitteilen","art":"nutzen","anzahl":1],
            ["ki":"claude","werkzeug":"fehlt","art":"nutzen","anzahl":1],
            ["ki":"fehlend","werkzeug":"mail","art":"lesen","anzahl":1]]]
        var zeige = U.Anzeige()
        let start = ContinuousClock.now
        let stand = try UniversumDaten.stand(json)
        zeige.empfange(.init(verbunden:true,erlaubt:true,stand:stand),seit:start,um:start)
        let aktiv = zeige.aktiv(um:start,in:u)
        let nav=U.Navigation(u)
        nav.weg=["funktionen:geraete"]
        nav.auswahl="tool:auto"
        nav.suche="Auto"
        for modus in [U.Ansicht.karte, .liste, .karte, .raum, .liste] {
            nav.anzeige(modus)
            precondition(nav.auswahl=="tool:auto" && nav.suche.isEmpty)
            if modus == .karte {
                precondition(nav.weg.isEmpty && nav.offeneAeste.contains("funktionen:geraete"))
            } else {
                precondition(nav.weg==["funktionen:geraete"])
            }
        }
        nav.weg=[]; nav.auswahl=nil; nav.nurAktiv=true
        nav.anzeige(.liste)
        precondition(nav.nurAktiv)
        nav.anzeige(.raum)
        precondition(!nav.nurAktiv)
        precondition(aktiv.count == 3 && aktiv.compactMap(\.dienst) ==
            ["E-Mail · Abfrage","Android · Auto-Display abfragen","Mitteilungsfunktion"])
        let spuren = U.Spur.sichtbar(in:u,aktiv:aktiv+aktiv)
        precondition(spuren.map(\.quelle) == ["ChatGPT","Claude","Claude"])
        precondition(spuren.map(\.ziel) == ["E-Mail","Auto-Display","Mitteilungen"])
        precondition(U.Spur.sichtbar(in:u,aktiv:[]).isEmpty)
        func baum(_ offen:Set<String> = [],_ suche:String = "",_ nur:Bool = false) -> [U.Kartenast] {
            U.Kartenast.baum(u,offen:offen,suche:suche,nurAktiv:nur,aktiv:aktiv)
        }
        precondition(baum().allSatisfy{ !$0.offen })
        let auf = baum(["funktionen:geraete","funktionen:alltag"])
        precondition(auf.filter(\.offen).count == 2 && auf.filter(\.offen).flatMap(\.kinder).count == 5)
        let treffer = baum([],"Postfach")
        precondition(treffer.count == 1 && treffer[0].offen && treffer[0].kinder.map(\.id) == ["tool:mail"])
        precondition(baum([],"Bildschirm",true).isEmpty && baum([],"Kalender",true).isEmpty)
        precondition(baum([],"Geräte",true).flatMap(\.kinder).map(\.id) == ["tool:auto"])
        precondition(baum([],"Probe").flatMap(\.kinder).map(\.id) == ["skill:0"])
        precondition(baum([],"Probe",true).isEmpty)
        precondition(baum([],"",true).count == 4 && baum([],"",true).allSatisfy(\.aktiv))
        precondition(zeige.aktiv(um:start.advanced(by:.seconds(5)),in:u).isEmpty)
        // Ein entfallener Treffer darf weder den Filter lösen noch beim
        // Wechsel der Darstellung sein inzwischen leeres Detail öffnen.
        let leer=U.Navigation(u)
        leer.auswahl="tool:auto"
        leer.nurAktiv=true
        leer.anzeige(.liste)
        precondition(leer.auswahl == nil && leer.nurAktiv, "Abgelaufene Auswahl")
        leer.suche="Auto"
        for modus in [U.Ansicht.karte, .liste, .karte] {
            leer.anzeige(modus)
            precondition(leer.suche == "Auto" && leer.nurAktiv, "Filterwechsel")
        }
        leer.anzeige(.raum)
        precondition(!leer.nurAktiv && leer.suche.isEmpty)
        let ast=U.Navigation(u)
        ast.weg=["funktionen:geraete"]
        ast.anzeige(.karte)
        precondition(ast.weg.isEmpty && ast.kartenZiel == "funktionen:geraete")
        ast.anzeige(.raum)
        precondition(ast.weg == ["funktionen:geraete"] && ast.auswahl == nil, "Astfokus")
        ast.auswahl="funktionen:geraete"
        for modus in [U.Ansicht.karte, .liste, .raum, .liste, .karte, .raum] {
            ast.anzeige(modus)
            precondition(ast.auswahl == "funktionen:geraete", "Astdetail")
            precondition(modus == .karte ? ast.weg.isEmpty : ast.weg == ["funktionen:geraete"])
        }
        let aktivNav=U.Navigation(u)
        aktivNav.anzeige = zeige
        aktivNav.auswahl="tool:auto"
        aktivNav.nurAktiv=true
        for modus in [U.Ansicht.liste, .karte, .liste] {
            aktivNav.anzeige(modus)
            precondition(aktivNav.nurAktiv && aktivNav.auswahl == "tool:auto")
        }
        aktivNav.anzeige.ablaufen(aktivNav.anzeige.frist!)
        aktivNav.anzeige(.karte)
        precondition(aktivNav.nurAktiv && aktivNav.auswahl == nil)
        precondition(aktivNav.kartenZiel == nil && !aktivNav.offeneAeste.contains("funktionen:geraete"),
                     "Der ausgeblendete Ast darf kein Scrollziel werden")
        aktivNav.anzeige=zeige
        aktivNav.anzeige(.liste)
        precondition(aktivNav.auswahl == nil && aktivNav.nurAktiv)
        var nurMail = json
        nurMail["aktiv"] = [["ki":"chatgpt","werkzeug":"mail","art":"lesen","anzahl":1]]
        let rest = try UniversumDaten.stand(nurMail)
        // Tasten aus der echten 3D-Anzeige und der gefilterten Liste.
        let geraete=u.kinder.first { $0.id == "funktionen:geraete" }!
        func waehrend(_ stand: U.Stand) -> U.Navigation {
            let n=U.Navigation(u)
            n.ansicht = .raum
            n.antwort(stand,.now.advanced(by:.seconds(-1)))
            n.weg = [geraete.id]
            n.auswahl = "tool:auto"
            return n
        }
        var abweichungen = [String]()
        for weg in [[U.Ansicht.raum],[.karte,.raum],[.karte,.liste,.raum]] {
            let n=waehrend(stand)
            n.hinweis(n.sitzung)
            precondition(n.darstellung == .liste && n.nurAktiv && n.weg.isEmpty && n.auswahl == nil)
            n.zeile(geraete)
            precondition(n.weg == [geraete.id] && n.auswahl == nil)
            for modus in weg {
                n.menue(modus)
                precondition(n.darstellung == modus && n.nurAktiv == (modus != .raum))
                if modus == .karte { precondition(n.kartenZiel == geraete.id) }
                else if n.weg != [geraete.id] { abweichungen.append("Ast verloren bei \(modus)") }
            }
        }
        for text in ["Auto","  auto "," "] {
            for modus in [U.Ansicht.raum,.liste] {
                for gefiltert in [true,false] {
                    let n=waehrend(stand)
                    n.hinweis(n.sitzung)
                    if !gefiltert { n.filtern() }
                    precondition(n.nurAktiv == gefiltert)
                    n.zeile(geraete)
                    n.suchen(text)
                    n.menue(.karte)
                    precondition(n.kartenZiel == geraete.id && n.suche == text)
                    n.menue(modus)
                    precondition(n.suche == (modus == .raum ? "" : text) && n.auswahl == nil)
                    if n.weg != [geraete.id] { abweichungen.append("Ast fehlt bei \(text) in \(modus)") }
                }
            }
        }
        // Der Blitz muss den richtigen Ort schon vor dem nächsten Empfang zeigen.
        for karte in [false,true] {
            for aktiv in [false,true] {
                let n=U.Navigation(u)
                let daten=aktiv ? stand : rest
                n.antwort(daten,.now)
                n.zeile(geraete)
                n.suchen("Auto")
                if karte { n.menue(.karte) }
                n.filtern()
                precondition(n.nurAktiv && n.suche == "Auto" && n.auswahl == nil)
                let ort = karte ? n.kartenZiel : n.weg.first
                if ort != (aktiv ? geraete.id : nil) { abweichungen.append("Blitz bei Karte=\(karte) aktiv=\(aktiv)") }
                n.antwort(daten,.now)
                if (karte ? n.kartenZiel : n.weg.first) != ort { abweichungen.append("Verspäteter Sprung") }
                n.filtern()
                precondition(!n.nurAktiv && n.suche == "Auto")
                if karte { n.menue(.liste) }
                if n.weg != (aktiv ? [geraete.id] : []) { abweichungen.append("Blitz beim Ausschalten") }
            }
        }
        let allein=U.Navigation(u)
        allein.antwort(rest,.now)
        allein.zeile(geraete)
        allein.filtern()
        if !allein.weg.isEmpty { abweichungen.append("Leerer Ast trotz aktiver E-Mail") }
        let spaet=waehrend(stand)
        spaet.hinweis(spaet.sitzung)
        spaet.antwort(rest,.now)
        spaet.zeile(geraete)
        if !spaet.weg.isEmpty { abweichungen.append("Inaktive Zeile geöffnet") }
        let leererFilter=U.Navigation(u)
        leererFilter.filtern()
        for text in ["","  ","\t ","\n"] {
            leererFilter.suchen(text)
            precondition(leererFilter.leertext == "Gerade keine bestätigten Aufrufe", "Leere Aktivsuche")
        }
        leererFilter.suchen("  Termine ")
        precondition(leererFilter.leertext == "Keine Treffer")
        leererFilter.filtern()
        leererFilter.suchen(" ")
        precondition(leererFilter.leertext == "Keine Treffer")
        let erloschen = waehrend(stand)
        erloschen.hinweis(erloschen.sitzung)
        erloschen.zeile(geraete)
        erloschen.menue(.karte)
        erloschen.antwort(rest,.now)
        erloschen.menue(.raum)
        precondition(erloschen.weg.isEmpty && erloschen.auswahl == nil && !erloschen.nurAktiv)
        let alltag=u.kinder.first { $0.id == "funktionen:alltag" }!
        // Nur das gesuchte Kind endet. Der aktive Nachbar soll es nicht ersetzen.
        for modus in [U.Ansicht.liste,.raum] {
            let n=waehrend(stand)
            n.hinweis(n.sitzung)
            n.zeile(alltag)
            n.suchen("Mitteilung")
            n.menue(.karte)
            precondition(n.kartenZiel == alltag.id)
            n.antwort(rest,.now)
            if n.kartenZiel != nil { abweichungen.append("Treffer veraltet") }
            n.antwort(stand,.now)
            n.menue(modus)
            precondition(n.suche == (modus == .raum ? "" : "Mitteilung"))
            if !n.weg.isEmpty { abweichungen.append("Treffer wiederbelebt") }
        }
        for modus in [U.Ansicht.raum,.karte] {
            let n=waehrend(stand)
            n.hinweis(n.sitzung)
            n.zeile(geraete)
            n.suchen("Postfach")
            n.menue(modus)
            if n.kartenZiel != nil || !n.weg.isEmpty { abweichungen.append("Kein lokaler Treffer") }
            precondition(n.suche == (modus == .raum ? "" : "Postfach"))
        }
        let geaendert=waehrend(stand)
        geaendert.hinweis(geaendert.sitzung)
        geaendert.zeile(geraete)
        geaendert.suchen("Auto")
        geaendert.menue(.karte)
        geaendert.suchen("Postfach")
        geaendert.menue(.liste)
        precondition(geaendert.weg.isEmpty && geaendert.suche == "Postfach" && geaendert.nurAktiv)
        let mitteilung=alltag.kinder.first { $0.id == "tool:mitteilen" }!
        let mitteilungsFund=U.Punkt.Fund(ast:alltag,ziel:mitteilung)
        for gefiltert in [false,true] {
            func liste() -> U.Navigation {
                let n=waehrend(stand)
                n.hinweis(n.sitzung)
                if !gefiltert { n.filtern() }
                return n
            }
            let lokal=liste()
            lokal.zeile(alltag)
            lokal.suchen("Mitteilung")
            lokal.suchen("Postfach")
            lokal.zeile(mitteilung)
            lokal.menue(.karte)
            if lokal.auswahl != nil || lokal.suche != "Postfach" || lokal.kartenZiel != alltag.id {
                abweichungen.append("Alter lokaler Treffer")
            }
            let global=liste()
            global.suchen("Mitteilung")
            global.fund(mitteilungsFund)
            precondition(global.auswahl == mitteilung.id)
            global.suchen("Postfach")
            global.fund(mitteilungsFund)
            if global.auswahl != nil { abweichungen.append("Alter globaler Treffer") }
            let tief=liste()
            tief.zeile(geraete)
            tief.suchen("Mitteilung")
            tief.fund(mitteilungsFund)
            precondition(tief.auswahl == nil)
            tief.zeile(mitteilung)
            if tief.auswahl != nil || tief.weg != [geraete.id] { abweichungen.append("Alte Ebene") }
            let kopf=liste()
            kopf.zeile(alltag)
            kopf.auswahl=alltag.id
            kopf.zeile(alltag)
            precondition(kopf.auswahl == nil && kopf.weg == [alltag.id])
            kopf.suchen("Mitteilung")
            kopf.zeile(mitteilung)
            precondition(kopf.auswahl == mitteilung.id)
            let suchfeld=liste()
            suchfeld.suchen("Postfach")
            suchfeld.zeile(geraete)
            if !suchfeld.weg.isEmpty || suchfeld.suche != "Postfach" { abweichungen.append("Alter Listenast") }
            for modus in [U.Ansicht.raum,.karte] {
                let n=liste()
                n.menue(modus)
                n.zeile(geraete)
                if !n.weg.isEmpty || n.auswahl != nil { abweichungen.append("Alte Liste") }
                let f=liste()
                f.suchen("Mitteilung")
                f.menue(modus)
                f.fund(mitteilungsFund)
                if f.auswahl != nil { abweichungen.append("Alte Fundliste") }
            }
        }
        func ausAlltag(_ text: String="i") -> U.Navigation {
            let n=waehrend(stand)
            n.hinweis(n.sitzung)
            n.zeile(alltag)
            n.suchen(text)
            n.menue(.karte)
            precondition(n.kartenZiel == alltag.id && n.nurAktiv)
            return n
        }
        for modus in [U.Ansicht.raum,.liste] {
            for ende in ["Taste","erneut","Ablauf","altes Kind","alter Ast"] {
                let n=ausAlltag()
                if ende.hasPrefix("alt") {
                    n.antwort(rest,.now)
                    if ende == "alter Ast" { n.kartenAst(geraete,offen:true) }
                    else { n.kartenKind(alltag,mitteilung) }
                } else {
                    n.kartenKind(alltag,mitteilung)
                    precondition(n.auswahl == mitteilung.id)
                    if ende == "Taste" { n.schliessen() }
                    else if ende == "erneut" { n.kartenKind(alltag,mitteilung) }
                    else { n.antwort(rest,.now) }
                }
                precondition(n.auswahl == nil)
                n.menue(modus)
                if n.weg != [alltag.id] { abweichungen.append("2D verliert Alltag bei \(ende)") }
                precondition(n.suche == (modus == .raum ? "" : "i"))
            }
        }
        let zu=ausAlltag()
        zu.kartenAst(alltag,offen:true)
        precondition(zu.kartenZiel == nil && zu.eingeklappt.contains(alltag.id))
        zu.kartenKind(alltag,mitteilung)
        precondition(zu.auswahl == nil)
        zu.menue(.liste)
        precondition(zu.weg.isEmpty && zu.suche == "i")
        let neuGesucht=ausAlltag()
        neuGesucht.suchen("Postfach")
        neuGesucht.kartenKind(alltag,mitteilung)
        precondition(neuGesucht.auswahl == nil && neuGesucht.suche == "Postfach")
        let anders=ausAlltag()
        anders.kartenKind(geraete,geraete.kinder.first { $0.id == "tool:auto" }!)
        precondition(anders.auswahl == "tool:auto" && anders.kartenZiel != alltag.id)
        anders.menue(.raum)
        precondition(anders.weg == [geraete.id] && anders.auswahl == "tool:auto")
        let ohneRest=ausAlltag("Mitteilung")
        ohneRest.kartenKind(alltag,mitteilung)
        ohneRest.antwort(rest,.now)
        ohneRest.menue(.liste)
        precondition(ohneRest.weg.isEmpty && ohneRest.auswahl == nil && ohneRest.suche == "Mitteilung")
        let kind=waehrend(stand)
        kind.hinweis(kind.sitzung)
        kind.zeile(alltag)
        kind.antwort(rest,.now)
        kind.zeile(alltag.kinder.first { $0.id == "tool:mitteilen" }!)
        if kind.auswahl != nil { abweichungen.append("Inaktives Detail geöffnet") }
        precondition(kind.weg == [alltag.id])
        let einzeln=waehrend(stand)
        einzeln.hinweis(einzeln.sitzung)
        einzeln.zeile(alltag)
        einzeln.zeile(alltag.kinder.first { $0.id == "tool:mitteilen" }!)
        precondition(einzeln.auswahl == "tool:mitteilen")
        einzeln.menue(.karte)
        einzeln.antwort(rest,.now)
        precondition(einzeln.auswahl == nil && einzeln.kartenZiel == alltag.id)
        einzeln.menue(.raum)
        if einzeln.weg != [alltag.id] { abweichungen.append("Zweites aktives Blatt übergangen") }
        var beendet=json
        beendet["aktiv"] = []
        let fertig = try UniversumDaten.stand(beendet)
        for fall in ["leer", "abgelaufen", "neue Sitzung", "andere Ansicht", "getrennt"] {
            let n=waehrend(stand)
            let vorher=n.sitzung
            switch fall {
            case "leer": n.antwort(fertig,.now)
            case "abgelaufen":
                n.anzeige = U.Anzeige()
                n.antwort(stand,.now.advanced(by:.seconds(-5)))
            case "neue Sitzung": n.sitzung=UUID()
            case "andere Ansicht": n.ansicht = .karte
            default: n.empfangen=false
            }
            let modus=n.darstellung
            n.hinweis(vorher)
            if n.darstellung != modus || n.nurAktiv || n.weg != [geraete.id] || n.auswahl != "tool:auto" {
                abweichungen.append("Alter Hinweis bei \(fall)")
            }
        }
        let aktuell=waehrend(stand)
        aktuell.antwort(rest,.now)
        aktuell.hinweis(aktuell.sitzung)
        precondition(aktuell.darstellung == .liste && aktuell.nurAktiv && aktuell.weg.isEmpty)
        precondition(abweichungen.isEmpty,abweichungen.joined(separator:", "))
        let wechsel=U.Navigation(u)
        wechsel.anzeige=zeige
        wechsel.nurAktiv=true
        wechsel.auswahl="tool:auto"
        wechsel.anzeige(.liste)
        precondition(wechsel.weg == ["funktionen:geraete"])
        wechsel.anzeige.empfange(.init(verbunden:true,erlaubt:true,stand:rest),seit:.now)
        wechsel.anzeige(.karte)
        precondition(wechsel.weg.isEmpty && wechsel.auswahl == nil && wechsel.nurAktiv)
        precondition(wechsel.kartenZiel == nil && !wechsel.offeneAeste.contains("funktionen:geraete"))
        aktivNav.auswahl="tool:auto"
        aktivNav.anzeige.empfange(.init(verbunden:true,erlaubt:true,stand:rest),seit:.now)
        aktivNav.anzeige(.karte)
        precondition(aktivNav.auswahl == nil && aktivNav.nurAktiv)
        aktivNav.auswahl="tool:mail"
        aktivNav.anzeige(.liste)
        precondition(aktivNav.auswahl == "tool:mail" && aktivNav.nurAktiv)
        aktivNav.anzeige(.raum)
        precondition(aktivNav.auswahl == "tool:mail" && !aktivNav.nurAktiv)
        // Ausstehender Tipp auf die echte Suchtaste, bevor der Frist-Task läuft.
        let auto = u.alle.first { $0.id == "tool:auto" }!
        for alt in [true,false] {
            let tipp = U.Navigation(u)
            let zeit = ContinuousClock.now.advanced(by:.seconds(alt ? -5 : 0))
            tipp.antwort(stand,zeit)
            tipp.nurAktiv=true
            tipp.suche="Auto"
            tipp.auswahl=auto.id
            precondition(tipp.anzeige.stand != nil)
            tipp.zeigen(auto)
            precondition(tipp.darstellung == .raum && !tipp.nurAktiv && tipp.suche.isEmpty)
            if alt {
                precondition(tipp.auswahl == nil && tipp.weg.isEmpty, "3D-Taste öffnet abgelaufenen Treffer")
            } else {
                precondition(tipp.auswahl == auto.id && tipp.weg == ["funktionen:geraete"])
            }
            precondition(!tipp.sucht)
        }
        let ausSuche=U.Navigation(u)
        ausSuche.suche="Auto"
        ausSuche.auswahl="tool:auto"
        ausSuche.anzeige(.karte)
        precondition(ausSuche.weg.isEmpty && ausSuche.kartenZiel == "funktionen:geraete")
        precondition(ausSuche.offeneAeste.contains("funktionen:geraete") && ausSuche.auswahl == "tool:auto")
        // Eine neue Antwort kann nach Ablauf der alten Frist, aber
        // noch vor dem wartenden Task eintreffen. Nicht erneut aufleuchten.
        let luecke=U.Navigation(u)
        luecke.nurAktiv=true
        luecke.antwort(stand,start)
        luecke.auswahl="tool:auto"
        luecke.kartenZiel="funktionen:geraete"
        luecke.offeneAeste=["funktionen:geraete","apps"]
        let hinweis = U.Empfangslicht(seit:start.advanced(by:.seconds(4)))
        luecke.empfangslicht=hinweis
        luecke.frist(start.advanced(by:.milliseconds(4999)))
        precondition(luecke.empfangslicht != nil && luecke.auswahl == "tool:auto")
        let grenze = start.advanced(by:.seconds(5))
        precondition(hinweis.sichtbar(um:grenze,offen:true))
        luecke.antwort(stand,grenze)
        precondition(luecke.empfangslicht == nil && luecke.auswahl == nil)
        precondition(luecke.kartenZiel == nil && luecke.offeneAeste == ["apps"])
        precondition(luecke.nurAktiv && luecke.anzeige.aktiv(um:grenze,in:u).count == 3)
        // Ein neuer Hinweis und eine neue Auswahl überleben den alten Wecker.
        luecke.empfangslicht = .init(seit:grenze)
        luecke.auswahl="tool:auto"
        luecke.frist(grenze.advanced(by:.milliseconds(1)))
        luecke.anzeige.ablaufen(grenze)
        precondition(luecke.empfangslicht != nil && luecke.auswahl == "tool:auto")
        luecke.antwort(stand,grenze.advanced(by:.seconds(1)))
        precondition(luecke.empfangslicht != nil && luecke.auswahl == "tool:auto")
        luecke.nurAktiv=false
        luecke.frist(grenze.advanced(by:.seconds(6)))
        precondition(luecke.empfangslicht == nil && luecke.auswahl == "tool:auto")
        let ohneFilter=U.Navigation(u)
        ohneFilter.auswahl="tool:mail"
        ohneFilter.anzeige(.karte)
        precondition(ohneFilter.auswahl == "tool:mail", "Detail bleibt ohne Aktivfilter")
        let empfang = U.Empfangslicht(seit:start)
        precondition(!empfang.sichtbar(um:start,offen:false))
        precondition(!empfang.sichtbar(um:start.advanced(by:.seconds(-1)),offen:true))
        precondition(empfang.sichtbar(um:start.advanced(by:.milliseconds(3999)),offen:true))
        precondition(!empfang.sichtbar(um:start.advanced(by:.seconds(4)),offen:true))
        print("Drei Ansichten und drei Aufrufe geprüft")
    }
}
`
  const r = swiftLauf({'Modell.swift':['import Foundation','enum Color { case mint, blue, orange, cyan, indigo, purple }',
    'enum Universum {',modell,'}',lies('UniversumDaten').replace('import SwiftUI',''),baum,steuerung,probe].join('\n')})
  if (!r) return t.skip('Kein Swift-Übersetzer')
  assert.equal(r.code,0,r.aus)
  assert.match(r.aus,/Drei Ansichten und drei Aufrufe geprüft/)
})
