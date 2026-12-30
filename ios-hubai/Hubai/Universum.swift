import SwiftUI
import UIKit
import QuartzCore
import Combine

/// Vor und nach der Fensterfreigabe liegt derselbe Kern schon am Ort des
/// ersten 3D-Bilds. Die Meldung beeinflusst seine Lage auch beim Umbruch nicht.
struct UniversumAnkunft: ViewModifier {
    var imFlug = false
    var kernflug: UniversumRaum.Kernflug? = nil
    @State private var bildzeit = 0.0
    @State private var hinweis = false
    @Environment(\.accessibilityVoiceOverEnabled) private var vorlesen

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let radius = UniversumRaum.startRadius - CGFloat(kernflug?.vorlauf(um: bildzeit) ?? 0)
            let hoehe = max(0, geo.size.height - UniversumRaum.fuss)
            let mitte = CGPoint(x: geo.size.width / 2, y: hoehe / 2)
            let unterhalb = mitte.y + UniversumRaum.startRadius + 16
            ZStack(alignment: .top) {
                Color(red: 0.018, green: 0.024, blue: 0.075)
                RadialGradient(colors: [Color(red: 0.11, green: 0.14, blue: 0.39).opacity(0.66), .clear],
                               center: .center, startRadius: 0, endRadius: min(geo.size.width, hoehe) * 0.84)
                    .frame(height: hoehe)
                Group {
                    if !imFlug && kernflug != nil {
                        KugelBild(imUniversum: true)
                    } else {
                        Image("HubaiKugel").resizable()
                    }
                }
                    .frame(width: 2 * radius, height: 2 * radius)
                    .shadow(color: .indigo.opacity(0.6), radius: 34)
                    .position(mitte).accessibilityHidden(true)
                if hinweis || vorlesen {
                    ScrollView {
                        content.multilineTextAlignment(.center).padding(.horizontal)
                            .frame(maxWidth: .infinity)
                    }
                    .padding(.top, min(unterhalb, max(0, geo.size.height - 70)))
                }
            }
        }
        .task(id: kernflug) {
            guard let kernflug, !imFlug else { return }
            do { try await ContinuousClock().sleep(for: .milliseconds(120)) }
            catch { return }
            // Nur die kurze Vorbewegung. Keine Dauerschleife bei langsamer Antwort.
            for _ in 0..<32 {
                guard !Task.isCancelled else { return }
                bildzeit = CACurrentMediaTime()
                if bildzeit >= kernflug.start + 0.6 { return }
                do { try await ContinuousClock().sleep(for: .milliseconds(16)) }
                catch { return }
            }
        }
        .task {
            guard !imFlug else { return }
            do { try await ContinuousClock().sleep(for: .milliseconds(400)) }
            catch { return }
            guard !Task.isCancelled else { return }
            hinweis = true
        }
    }
}

// Ansicht für iOS 16. Nur freigegebene, kurze Anzeigenamen übergeben.
// IDs sind undurchsichtig und global eindeutig. Keine Pfade oder Inhalte übergeben.
struct Universum: View {
    enum Art: String, Decodable {
        case suchen, lesen, schreiben, nutzen
    }

    struct Aufruf: Equatable, Decodable {
        let ki: String
        let werkzeug: String
        let art: Art
        let anzahl: Int

        // Nur Dienst und Tätigkeit. Ein Werkzeugaufruf belegt kein Einzelziel.
        var dienst: String? {
            guard anzahl > 0 else { return nil }
            switch (werkzeug, art) {
            case ("tool:dokumente", .nutzen): return "Ablage · Übersicht"
            case ("tool:dokument_suchen", .suchen): return "Ablage · Suchen"
            case ("tool:dokument_lesen", .lesen): return "Ablage · Lesen"
            case ("tool:dokument_ablegen", .schreiben),
                 ("tool:dokument_aendern", .schreiben): return "Ablage · Schreiben"
            case ("tool:smarthome", .lesen): return "Smart Home · Abfragen"
            case ("tool:mail", .lesen): return "E-Mail · Abfrage"
            case ("tool:auto", .lesen): return "Android · Auto-Display abfragen"
            case ("tool:mitteilen", .nutzen): return "Mitteilungsfunktion"
            default: return nil
            }
        }
    }

    // Vollständiger Schnappschuss. Zeit in Unix-Millisekunden.
    struct Stand: Equatable, Decodable {
        let version: Int
        let jetzt: Int64
        let aktiv: [Aufruf]
        let anbieter: [UniversumDaten.Netz.Anbieter]?
        var serverzeit: Date { Date(timeIntervalSince1970: Double(jetzt) / 1000) }
        func limit(_ id: String) -> UniversumDaten.Netz.Limit? {
            anbieter?.first { "ki:" + $0.id == id }?.kontingent
        }
    }

    struct Eingang: Equatable {
        let verbunden: Bool
        let erlaubt: Bool
        let stand: Stand?
    }

    // Das reine Modell kann auch ohne den lokalen Textkatalog verwendet werden.
    protocol Funktionshilfe {
        var erklaerung: (satz: String, beispiel: String)? { get }
    }

    struct Punkt: Identifiable {
        enum Typ {
            case mitte, ki, apps, skills, werkzeuge, haus, raum, gruppe
            case app, skill, werkzeug, ordner, datei, aufgabe, geraet

            var symbol: String {
                switch self {
                case .mitte: return "sparkles"
                case .ki: return "star.fill"
                case .apps, .app: return "square.grid.2x2.fill"
                case .skills, .skill: return "wand.and.stars"
                case .werkzeuge, .werkzeug: return "wrench.and.screwdriver.fill"
                case .haus: return "house.fill"
                case .raum: return "door.left.hand.open"
                case .gruppe: return "square.stack.3d.up"
                case .ordner: return "folder.fill"
                case .datei: return "doc.fill"
                case .aufgabe: return "checklist"
                case .geraet: return "lightbulb.fill"
                }
            }

            var ziel: Bool {
                switch self {
                case .app, .skill, .werkzeug, .haus, .geraet, .ordner, .datei, .aufgabe: return true
                default: return false
                }
            }
        }

        let id: String
        let name: String
        let typ: Typ
        let farbe: Color
        let zweck: String
        var zustand: String? = nil
        var zuletzt: Date? = nil
        var einstellungen = false
        var kinder: [Punkt] = []

        var alle: [Punkt] { [self] + kinder.flatMap { $0.alle } }

        func pfad(_ schritte: [String]) -> [Punkt] {
            var weg = [self]
            for id in schritte {
                guard let punkt = weg.last?.kinder.first(where: { $0.id == id }) else { break }
                weg.append(punkt)
            }
            return weg
        }

        struct Fund: Identifiable {
            let ast: Punkt
            let ziel: Punkt
            var id: String { ziel.id }
        }

        // Nur den bereits empfangenen Katalog durchsuchen. Aktivität eines
        // Geschwisters ist keine Aktivität des gesuchten Ziels.
        func funde(_ begriff: String, nurAktiv: Bool, aktiv: [Aufruf]) -> [Fund] {
            guard !begriff.isEmpty else { return [] }
            let laufend = Set(aktiv.map(\.werkzeug))
            return kinder.flatMap { ast in
                ast.kinder.compactMap { ziel -> Fund? in
                    guard !nurAktiv || laufend.contains(ziel.id) else { return nil }
                    guard ziel.passt(begriff) else { return nil }
                    return Fund(ast: ast, ziel: ziel)
                }
            }
        }

        var hilfe: (satz: String, beispiel: String)? {
            (self as? Funktionshilfe)?.erklaerung
        }

        func passendeKinder(_ begriff: String, vonStartseite: Bool) -> [Punkt] {
            kinder.filter { punkt in
                vonStartseite ? punkt.passt(begriff) : begriff.isEmpty
                    || punkt.name.localizedCaseInsensitiveContains(begriff)
                    || punkt.hilfe?.satz.localizedCaseInsensitiveContains(begriff) == true
            }
        }

        // Nur für leere Ergebnislisten. Kein Zugriff auf ausgeblendete Einzelquellen.
        func filterHinweis(_ begriff: String, nurAktiv: Bool, vonStartseite: Bool,
                           ganzeUebersicht: Bool) -> String? {
            guard nurAktiv, !begriff.isEmpty else { return nil }
            var ids = Set(passendeKinder(begriff, vonStartseite: vonStartseite).map(\.id))
            if ganzeUebersicht {
                ids.formUnion(funde(begriff, nurAktiv: false, aktiv: []).map(\.id))
            }
            let anzahl = ids.count
            guard anzahl > 0 else { return nil }
            return anzahl == 1 ? "1 Treffer ist ausgeblendet" : "\(anzahl) Treffer sind ausgeblendet"
        }

        func passt(_ begriff: String) -> Bool {
            if begriff.isEmpty || name.localizedCaseInsensitiveContains(begriff) { return true }
            guard typ == .werkzeug || typ == .haus else { return false }
            return zweck.localizedCaseInsensitiveContains(begriff)
                || hilfe?.satz.localizedCaseInsensitiveContains(begriff) == true
                || (id == "tool:mail" && "Email Postfach".localizedCaseInsensitiveContains(begriff))
                || (id == "tool:kalender" && "Termine".localizedCaseInsensitiveContains(begriff))
        }
    }

    // Physische Geräte einmal nach ID übernehmen. Gruppen sind keine Einzelgeräte.
    struct Geraet {
        let punkt: Punkt
        let raumID: String?
    }

    static func raeume(_ raumliste: [Punkt], _ geraete: [Geraet]) -> [Punkt] {
        let namen = Freigabe.raumNamen(raumliste.compactMap {
            $0.typ == .raum ? Freigabe.Raum(id: $0.id, name: $0.name) : nil
        })
        var geraeteNachID = [String: Geraet]()
        var konflikte = Set<String>()
        for g in geraete where g.punkt.typ == .geraet {
            let id = g.punkt.id
            if let alt = geraeteNachID[id],
               alt.raumID != g.raumID || alt.punkt.name != g.punkt.name || alt.punkt.zustand != g.punkt.zustand {
                konflikte.insert(id)
            }
            geraeteNachID[id] = g
        }
        var gesehen = Set<String>()
        var zuordnung = [String: [Punkt]]()
        var lose = [Punkt]()
        for eintrag in geraete where eintrag.punkt.typ == .geraet {
            let punkt = eintrag.punkt
            guard !punkt.id.isEmpty, !konflikte.contains(punkt.id),
                  gesehen.insert(punkt.id).inserted, let name = Freigabe.titel(punkt.name) else { continue }
            let geraet = Punkt(id: punkt.id, name: name, typ: .geraet, farbe: punkt.farbe,
                               zweck: punkt.zweck, zustand: punkt.zustand, zuletzt: punkt.zuletzt)
            if let id = eintrag.raumID, namen[id] != nil, geraeteNachID[id] == nil {
                zuordnung[id, default: []].append(geraet)
            } else {
                lose.append(geraet)
            }
        }
        var ergebnis = raumliste.compactMap { raum -> Punkt? in
            guard raum.typ == .raum, let name = namen[raum.id], geraeteNachID[raum.id] == nil,
                  gesehen.insert(raum.id).inserted else { return nil }
            return Punkt(id: raum.id, name: name, typ: .raum, farbe: raum.farbe,
                         zweck: raum.zweck, kinder: zuordnung[raum.id] ?? [])
        }
        if !lose.isEmpty {
            let basis = "raum-ohne-zuordnung"
            let id = gesehen.contains(basis)
                ? (1...gesehen.count).lazy.map { basis + "-\($0)" }.first { !gesehen.contains($0) } ?? basis
                : basis
            ergebnis.append(Punkt(id: id, name: "Ohne Raum", typ: .raum,
                                   farbe: .mint, zweck: "Kein Raum bekannt", kinder: lose))
        }
        return ergebnis
    }

    // Nur vollständige, neuere Stände akzeptieren. Sperren löschen auch den Puffer.
    static func kartenseite(_ treffer: [Punkt], _ seite: Int) -> [Punkt] {
        let index = min(max(0, seite), max(0, treffer.count - 1) / 6)
        return Array(treffer.dropFirst(index * 6).prefix(6))
    }

    // Nur lokal. Auch zwei gleichzeitige Antworten mit gleichem Inhalt
    // erhalten beim Annehmen jeweils eine eigene Kennung.
    struct Empfang: Equatable {
        let id = UUID()
        let zeit: ContinuousClock.Instant
    }

    // Vor einer asynchronen Bestätigung erfassen und unverändert zurückgeben.
    // Niemals beim Eintreffen der Bestätigung die dann aktuelle Sicht einsetzen.
    struct BereichsSicht: Equatable {
        let empfang: Empfang
        let rechte: UUID
    }

    struct Anzeige {
        private(set) var stand: Stand?
        private(set) var empfang: Empfang?
        private var grenze: ContinuousClock.Instant?
        private struct Termin: Hashable {
            let ki: String
            let fenster: String? // nil bezeichnet die Sperre des Anbieters
            let ende: Int64
        }
        private var ablauf: [Termin: ContinuousClock.Instant] = [:]
        private(set) var frist: ContinuousClock.Instant?

        // Eine neue vollständige Antwort entsteht im POST selbst. Ab dem
        // Versand zählen höchstens fünf Sekunden, inklusive aller Netzlatenz.
        // Die Serveruhr beeinflusst weder die Reihenfolge noch die Frische der Aktivität.
        mutating func empfange(_ eingang: Eingang, seit start: ContinuousClock.Instant,
                               um jetzt: ContinuousClock.Instant = .now) {
            guard eingang.erlaubt, eingang.verbunden, let neu = eingang.stand, neu.version == 1 else {
                stand = nil
                frist = nil
                empfang = nil
                ablauf.removeAll()
                grenze = jetzt
                return
            }
            if let grenze, start <= grenze { return }
            grenze = start
            let ende = start.advanced(by: .seconds(5))
            guard start <= jetzt, jetzt < ende else { stand = nil; frist = nil; empfang = nil; return }
            // Der Server lässt abgelaufene Fenster und ggf. den Anbieter weg.
            // Auch diese Fristen mit der Serverzeit abgleichen. Eine Uhrkorrektur
            // darf dieselbe Frist verkürzen, aber nicht wieder verlängern.
            func bis(_ ms: Int64) -> ContinuousClock.Instant {
                let datum = Date(timeIntervalSince1970: Double(ms) / 1000)
                return start.advanced(by: .seconds(max(0, datum.timeIntervalSince(neu.serverzeit))))
            }
            for (termin, alt) in ablauf where alt > start {
                ablauf[termin] = min(alt, bis(termin.ende))
            }
            for ki in neu.anbieter ?? [] {
                guard let limit = ki.kontingent else { continue }
                let id = "ki:" + ki.id
                if limit.gesperrt, let ms = limit.sperrende {
                    let termin = Termin(ki: id, fenster: nil, ende: ms)
                    if ablauf[termin] == nil { ablauf[termin] = bis(ms) }
                }
                for f in limit.fenster {
                    guard let ms = f.zurueck else { continue }
                    let termin = Termin(ki: id, fenster: f.art, ende: ms)
                    if ablauf[termin] == nil { ablauf[termin] = bis(ms) }
                }
            }
            empfang = Empfang(zeit: jetzt)
            stand = neu
            frist = ende
        }

        mutating func ablaufen(_ zeit: ContinuousClock.Instant) {
            if frist == zeit { stand = nil; frist = nil; empfang = nil }
        }

        // Der Katalog kann 90 Sekunden alt sein. Sperren und Verbrauch gelten
        // nur mit frischem Serverstand. Die Laufzeit seit dem Senden zählt mit,
        // damit auch eine verspätete Antwort keine Sperre verlängert.
        func kontingent(_ id: String, um jetzt: ContinuousClock.Instant)
            -> (text: String, wecken: ContinuousClock.Instant)? {
            guard let stand, let start = grenze, let frist, start <= jetzt, jetzt < frist,
                  let limit = stand.limit(id) else { return nil }
            var wecken = frist
            func gilt(_ fenster: String?, _ ende: Int64?) -> Bool {
                guard let ende else { return true }
                let termin = Termin(ki: id, fenster: fenster, ende: ende)
                guard let bis = ablauf[termin], jetzt < bis else { return false }
                wecken = min(wecken, bis)
                return true
            }
            let sichtbar = UniversumDaten.Netz.Limit(
                gesperrt: limit.gesperrt && gilt(nil, limit.sperrende),
                gesperrtBis: limit.sperrende, fenster: limit.fenster.filter { gilt($0.art, $0.zurueck) })
            guard let text = sichtbar.beschreibung(am: stand.serverzeit) else { return nil }
            return (text, wecken)
        }

        func aktiv(um jetzt: ContinuousClock.Instant, in wurzel: Punkt) -> [Aufruf] {
            guard let stand, let frist, jetzt < frist else { return [] }
            let punkte = wurzel.alle
            let kis = Set(punkte.filter { $0.typ == .ki }.map(\.id))
            let ziele = Set(punkte.filter { $0.typ.ziel }.map(\.id))
            return stand.aktiv.filter {
                $0.anzahl > 0 && kis.contains($0.ki) && ziele.contains($0.werkzeug)
            }
        }
    }

    // Reine Anzeigeeingabe, kein weiterer Abruf. Nur bereits freigegebene
    // Kurzbezeichnungen desselben Stands übergeben. nil bedeutet keine Sicht.
    struct Freigabe {
        struct Raum: Hashable {
            let id: String
            let name: String
        }

        // Projektion der vorhandenen Projektansicht (nurAufgaben).
        // Ausschließlich für schon freigegebene Projekte und Aufgaben.
        struct Projekt: Decodable {
            struct Marken: Decodable { let laeuft: Bool? }
            struct Leitung: Decodable { let marken: Marken? }
            struct Aufgabe: Decodable {
                let id: String
                let titel: String
                let marken: Marken?
            }
            let id: String
            let name: String
            let koord: Leitung?
            let threads: [Aufgabe]?

            // marken.laeuft kann auch aus dem gespeicherten Stand stammen.
            // Nur eine zusätzlich bestätigte laufende Aufgabe hervorheben.
            func zeile(leitungAktiv: Bool, laufend: Set<String>) -> Eintrag {
                Eintrag(id: id, name: name, art: .projekt,
                        koordinator: leitungAktiv && koord?.marken?.laeuft == true,
                        aufgaben: threads?.map {
                            Eintrag(id: $0.id, name: $0.titel, art: .aufgabe,
                                    aktiv: $0.marken?.laeuft == true && laufend.contains($0.id))
                        })
            }
        }

        // Ausschließlich von der Bereichsquelle erlaubte Kurznamen.
        // Eine Freigabe für einen Ordner schließt keine Dateien ein.
        struct Ordner: Equatable {
            struct Datei: Equatable {
                let id: String
                let name: String
            }
            let id: String
            let name: String
            let dateien: [Datei]?
        }

        struct Eintrag: Equatable {
            enum Art { case geraet, gruppe, projekt, aufgabe, ordner, datei }
            enum Zustand: String { case an = "An", aus = "Aus", offline = "Nicht erreichbar" }
            let id: String
            let name: String
            let art: Art
            var zustand: Zustand? = nil
            // Ausschließlich bestätigte Zuordnung, nie aus dem Namen gewinnen.
            var raum: Raum? = nil
            // Nur ein belegter Einzelaufruf oder eine bestätigte laufende Aufgabe.
            var aktiv = false
            // Ein bestätigter Koordinator braucht keine laufende Unteraufgabe.
            var koordinator = false
            var aufgaben: [Eintrag]? = nil
            var dateien: [Eintrag]? = nil
        }

        // Unveränderlicher Nachweis aus derselben Antwort. Die aktuelle Sicht
        // muss unabhängig vorliegen und bei jeder Rechteänderung neu sein.
        let sicht: BereichsSicht
        let bestaetigtAm: ContinuousClock.Instant
        let jetzt: Int64
        let laufendeKoordinatoren: Set<String>
        let haus: [Eintrag]?
        let projekte: [Projekt]?
        let laufendeAufgaben: [String: Set<String>]
        var ablage: [Ordner]? = nil

        var ordnerZeilen: [Eintrag]? {
            ablage?.map { ordner in
                Eintrag(id: ordner.id, name: ordner.name, art: .ordner,
                        dateien: ordner.dateien?.map { Eintrag(id: $0.id, name: $0.name, art: .datei) })
            }
        }

        func gilt(sicht aktuell: BereichsSicht?, anzeige: Anzeige, um zeit: ContinuousClock.Instant) -> Bool {
            guard let aktuell, aktuell == sicht, let stand = anzeige.stand,
                  stand.jetzt == jetzt, let empfang = anzeige.empfang,
                  aktuell.empfang == empfang,
                  let frist = anzeige.frist else { return false }
            return empfang.zeit < bestaetigtAm && bestaetigtAm <= zeit && zeit < frist
        }

        var projektZeilen: [Eintrag]? {
            projekte?.map {
                $0.zeile(leitungAktiv: laufendeKoordinatoren.contains($0.id),
                         laufend: laufendeAufgaben[$0.id] ?? [])
            }
        }

        static func titel(_ name: String) -> String? {
            let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text.count <= 80, text != ".", text != "..",
                  !name.contains("/"), !name.contains("\\"),
                  name.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
            return text
        }

        // Aus allen freigegebenen Zuordnungen vor Suche, Aktivität und Auswahl.
        // Ein ungültiger oder abweichender Titel sperrt nur die Raumzuordnung.
        static func raumNamen(_ raeume: [Raum]) -> [String: String] {
            var namen = [String: String]()
            var gesperrt = Set<String>()
            for raum in raeume {
                let id = raum.id
                guard !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      !gesperrt.contains(id) else { continue }
                guard let name = titel(raum.name), namen[id] == nil || namen[id] == name else {
                    gesperrt.insert(id)
                    namen[id] = nil
                    continue
                }
                namen[id] = name
            }
            return namen
        }

        // Kennungen sind nur innerhalb einer Art eindeutig. Konflikte vor
        // Suche und Aktivitätsfilter prüfen, damit keine Variante durchrutscht.
        static func auswahl(_ liste: [Eintrag], art: Eintrag.Art, nurAktiv: Bool,
                            suche: String) -> [Eintrag] {
            let raeume = (art == .geraet || art == .gruppe) ? raumNamen(liste.compactMap {
                $0.art == .geraet || $0.art == .gruppe ? $0.raum : nil
            }) : [:]
            var erste = [String: Eintrag]()
            var konflikt = Set<String>()
            for e in liste where e.art == art {
                if let alt = erste[e.id], alt != e { konflikt.insert(e.id) }
                else { erste[e.id] = e }
            }
            return liste.compactMap { e in
                guard e.art == art, !e.id.isEmpty, !konflikt.contains(e.id),
                      erste.removeValue(forKey: e.id) != nil,
                      let name = titel(e.name) else { return nil }
                var zeile = Eintrag(id: e.id, name: name, art: art)
                let passt = suche.isEmpty || name.localizedCaseInsensitiveContains(suche)
                switch art {
                case .ordner:
                    guard !nurAktiv else { return nil }
                    let dateien = e.dateien.map {
                        auswahl($0, art: .datei, nurAktiv: false, suche: passt ? "" : suche)
                    }
                    guard passt || dateien?.isEmpty == false else { return nil }
                    zeile.dateien = dateien
                case .datei:
                    guard passt, !nurAktiv else { return nil }
                case .projekt:
                    zeile.koordinator = passt && e.koordinator
                    let kinder = e.aufgaben.map {
                        auswahl($0, art: .aufgabe, nurAktiv: nurAktiv, suche: "")
                    }
                    zeile.aufgaben = kinder?.filter {
                        suche.isEmpty || $0.name.localizedCaseInsensitiveContains(suche)
                    }
                    guard passt || zeile.aufgaben?.isEmpty == false else { return nil }
                    let relevant = passt ? kinder : zeile.aufgaben
                    zeile.aktiv = zeile.koordinator || relevant?.contains(where: { $0.aktiv }) == true
                case .geraet, .gruppe:
                    if let raum = e.raum, let name = raeume[raum.id] {
                        zeile.raum = Raum(id: raum.id, name: name)
                    }
                    guard passt || zeile.raum?.name.localizedCaseInsensitiveContains(suche) == true
                    else { return nil }
                    zeile.zustand = e.zustand
                    zeile.aktiv = e.aktiv
                case .aufgabe:
                    guard passt else { return nil }
                    zeile.aktiv = e.aktiv
                }
                return nurAktiv && !zeile.aktiv ? nil : zeile
            }
        }
    }

    // Nur Bedienung ändert den Filter. Neue Antworten behalten die Seitenwahl.
    struct Seitenfilter: Equatable {
        let suche: String
        let nurAktiv: Bool
    }

    struct Seitenwahl {
        let filter: Seitenfilter
        let seite: Int

        func index(fuer aktuell: Seitenfilter, letzte: Int) -> Int {
            filter == aktuell ? min(max(0, seite), letzte) : 0
        }
    }

    // Ausschließlich Bedienzustand. Raum und Projekt haben getrennte Kennungen.
    enum Abschnitt: Hashable {
        case geraete, gruppen, projekte, ablage, raum(String?), projekt(String), ordner(String)
    }

    struct Bereichsbedienung {
        private var offen = Set<Abschnitt>()
        var seiten = [Abschnitt: Seitenwahl]()

        subscript(aufgeklappt ort: Abschnitt) -> Bool {
            get { offen.contains(ort) }
            set {
                if newValue { offen.insert(ort) }
                else { offen.remove(ort) }
            }
        }
    }

    struct Bereichstreffer {
        typealias Eintrag = Freigabe.Eintrag
        let geraete: [Eintrag]?
        let gruppen: [Eintrag]?
        let projekte: [Eintrag]?
        let ordner: [Eintrag]?
        let filter: Seitenfilter
        var leer: Bool { geraete == nil && gruppen == nil && projekte == nil && ordner == nil }

        // Ohne aktive Szene keine Treffer erzeugen, auch bei gültigem Nachweis.
        static func aktuell(aktiv: Bool, freigabe: Freigabe?, bereichsSicht: BereichsSicht?,
                            anzeige: Anzeige, um zeit: ContinuousClock.Instant,
                            suche: String, nurAktiv: Bool) -> Bereichstreffer? {
            guard aktiv, let freigabe,
                  freigabe.gilt(sicht: bereichsSicht, anzeige: anzeige, um: zeit)
            else { return nil }
            let treffer = Bereichstreffer(freigabe, suche: suche, nurAktiv: nurAktiv)
            return treffer.leer ? nil : treffer
        }

        init(_ daten: Freigabe, suche: String, nurAktiv: Bool) {
            filter = Seitenfilter(suche: suche, nurAktiv: nurAktiv)
            func filtern(_ quelle: [Eintrag]?, _ art: Eintrag.Art) -> [Eintrag]? {
                guard let quelle else { return nil }
                let liste = Freigabe.auswahl(quelle, art: art, nurAktiv: nurAktiv, suche: suche)
                return !suche.isEmpty && liste.isEmpty ? nil : liste
            }
            geraete = filtern(daten.haus, .geraet)
            gruppen = filtern(daten.haus, .gruppe)
            projekte = filtern(daten.projektZeilen, .projekt)
            ordner = nurAktiv ? nil : filtern(daten.ordnerZeilen, .ordner)
        }
    }

    // Die Quelle muss den Rechtewechsel unabhängig von den Nutzdaten melden.
    // Niemals aus einer offenen App oder aus dem Katalog Rechte erzeugen.
    struct Bereichsquelle {
        let rechte: UUID
        let lesen: @MainActor (BereichsSicht, Int64) async -> Freigabe?

        func sicht(in anzeige: Anzeige, offen: Bool, um zeit: ContinuousClock.Instant) -> BereichsSicht? {
            guard offen, let empfang = anzeige.empfang, let frist = anzeige.frist,
                  zeit >= empfang.zeit, zeit < frist, anzeige.stand != nil else { return nil }
            return BereichsSicht(empfang: empfang, rechte: rechte)
        }

        @MainActor func bestaetigt(_ sicht: BereichsSicht, in anzeige: Anzeige) async -> Freigabe? {
            guard !Task.isCancelled, self.sicht(in: anzeige, offen: true, um: .now) == sicht,
                  let stand = anzeige.stand,
                  let daten = await lesen(sicht, stand.jetzt), !Task.isCancelled,
                  daten.gilt(sicht: sicht, anzeige: anzeige, um: .now) else { return nil }
            return daten
        }
    }

    // Aus dem geöffneten Thread. Die Chatbestätigung hat einen eigenen
    // Versandzeitpunkt, ein neuer Katalog verlängert sie niemals.
    struct Threadstand {
        let projekt: String
        let titel: String
        let seit: ContinuousClock.Instant
        let aktivMs: Int
        var punkt: Int? = nil
        var ende: ContinuousClock.Instant { seit.advanced(by: .seconds(5)) }
        var aktivBis: ContinuousClock.Instant { seit.advanced(by: .milliseconds(min(3000, max(0, aktivMs)))) }

        func zeile(um jetzt: ContinuousClock.Instant, suche: String, nurAktiv: Bool) -> Freigabe.Eintrag? {
            guard seit <= jetzt, jetzt < ende, (0...3000).contains(aktivMs),
                  let p = Freigabe.titel(projekt), let t = Freigabe.titel(titel) else { return nil }
            let aktiv = jetzt < aktivBis
            guard !nurAktiv || aktiv, suche.isEmpty || p.localizedCaseInsensitiveContains(suche)
                    || t.localizedCaseInsensitiveContains(suche) else { return nil }
            let aufgabe = Freigabe.Eintrag(id: "hier", name: t, art: .aufgabe, aktiv: aktiv)
            return Freigabe.Eintrag(id: "projekt", name: p, art: .projekt, aktiv: aktiv, aufgaben: [aufgabe])
        }
    }

    let sichtbar: Bool
    @State private var wurzel = UniversumDaten.leer
    @State private var eingang = Eingang(verbunden: false, erlaubt: true, stand: nil)
    @State private var laedt = false
    @State private var versuch = 0
    @State private var sitzung = UUID()
    @State private var kernflug: UniversumRaum.Kernflug? = nil
    let sprache: () -> Void
    let uebersicht: () -> Void
    let einstellungen: () -> Void

    var ohneBewegung = false
    @ObservedObject var zugang: Bereichszugang
    var vonStartseite = false
    var imThread = false
    var thread: Threadstand? = nil
    var punktZeigen: ((ContinuousClock.Instant, Int) -> Void)? = nil
    @State private var weckzeit = ContinuousClock.now
    private var quelle: Bereichsquelle? { zugang.quelle }
    @State private var freigabe: Freigabe? = nil
    private var bereichsSicht: BereichsSicht? {
        quelle?.sicht(in: anzeige, offen: empfangen && eingang.erlaubt && eingang.verbunden, um: .now)
    }
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    private var ruhig: Bool { ohneBewegung || systemRuhe || ProcessInfo.processInfo.isLowPowerModeEnabled }
    @Environment(\.accessibilityVoiceOverEnabled) private var vorlesen
    @Environment(\.dynamicTypeSize) private var schrift
    @Environment(\.scenePhase) private var phase
    @State private var anzeige = Anzeige()
    @State private var limitTakt = ContinuousClock.now
    @State private var eingetaucht = false
    private var innen: Bool { vonStartseite || eingetaucht }
    @State private var winkel = 0.0
    @GestureState private var drehung = 0.0
    @State private var weg = [String]()
    @State private var auswahl: String?
    @State private var suche = ""
    @State private var nurAktiv = false
    @State private var chatListe = false
    @AppStorage("hubai.universum.ansicht") private var ansicht: Ansicht = .raum
    @State private var offeneAeste = Set<String>()
    @State private var eingeklappt = Set<String>()
    @State private var kartenZiel: String?
    @State private var empfangslicht: Empfangslicht?
    @FocusState private var sucht: Bool

    private var darstellung: Ansicht {
        ansicht.sichtbar(vorlesen: vorlesen, grosseSchrift: schrift.isAccessibilitySize)
    }
    @State private var seite = 0
    @State private var raumMitte = 0

    private var kernBewegt: Bool {
        vonStartseite && !ruhig && darstellung == .raum
    }

    private var pfad: [Punkt] { wurzel.pfad(weg) }
    private var mitte: Punkt { pfad.last ?? wurzel }
    private var animation: Animation? { ruhig ? nil : .easeInOut(duration: 0.32) }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.10, blue: 0.22), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
            if (innen || imThread || vonStartseite) && !empfangen {
                // Keine ausblendenden Inhalte im App-Umschalter.
                Color.black.ignoresSafeArea().accessibilityHidden(true)
            } else if innen && (!eingang.erlaubt || !eingang.verbunden) {
                Ladeansicht(sitzung: sitzung, laedt: laedt, erlaubt: eingang.erlaubt, ruhig: ruhig,
                             rueckweg: vonStartseite ? nil : rueckweg, uebersicht: uebersicht,
                             zurKugel: imThread || vonStartseite ? nil : { eingetaucht = false },
                             erneut: { versuch += 1 }, kernflug: kernBewegt ? kernflug : nil)
                    .transition(ruhig ? .identity : .opacity)
            } else if innen {
                netz
                    .id(sitzung)
                    .transition(ruhig || vonStartseite ? .identity : .asymmetric(
                        insertion: .scale(scale: 0.35).combined(with: .opacity), removal: .identity))
                    .privacySensitive()
            } else {
                start.transition(ruhig ? .identity : .scale(scale: 2).combined(with: .opacity))
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .transaction { transaktion in
            if !empfangen && innen {
                transaktion.animation = nil
                transaktion.disablesAnimations = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .universumEmpfang).receive(on: RunLoop.main)) { _ in
            guard vonStartseite, bereichAktuell else { return }
            empfangslicht = Empfangslicht(seit: .now)
        }
        .task(id: empfangslicht?.bis) {
            guard let ende = empfangslicht?.bis else { return }
            do { try await ContinuousClock().sleep(until: ende) } catch { return }
            if !Task.isCancelled, empfangslicht?.bis == ende { empfangslicht = nil }
        }
        .onChange(of: quelle?.rechte) { _ in
            freigabe = nil
            eingeklappt.removeAll()
            kartenZiel = nil
            empfangslicht = nil
            offeneAeste.removeAll()
            wechseln([])
            nurAktiv = false
        }
        .onChange(of: sitzung) { _ in
            empfangslicht = nil
            offeneAeste.removeAll()
            eingeklappt.removeAll()
            kartenZiel = nil
            nurAktiv = false
        }
        .onChange(of: darstellung) { neu in
            // VoiceOver und große Schrift können die Ansicht ohne Menüwahl
            // ändern. Der gespeicherte Wunsch bleibt dabei unangetastet.
            if vonStartseite { ansichtsPfad(neu) }
        }
        .onChange(of: kernBewegt) { aktiv in
            if !aktiv { kernflug = nil }
        }
        .onChange(of: empfangen) { aktiv in
            // Auch bei schneller Rückkehr vor dem nächsten Task ungültig machen.
            if !aktiv { leeren() }
        }
        .task(id: empfangen ? versuch : nil) {
            guard empfangen else { leeren(); return }
            await abrufen()
        }
        .onDisappear { leeren() }
        .onAppear { if imThread { eingetaucht = true } }
        .task(id: thread?.seit) {
            guard let thread else { return }
            for zeit in [thread.aktivBis, thread.ende] {
                do { try await ContinuousClock().sleep(until: zeit) } catch { return }
                guard !Task.isCancelled else { return }
                weckzeit = zeit
            }
        }
        .task(id: bereichsSicht) { @MainActor [angefragt = bereichsSicht] in
            guard !Task.isCancelled, angefragt == bereichsSicht else { return }
            freigabe = nil
            guard let quelle, let angefragt else { return }
            let daten = await quelle.bestaetigt(angefragt, in: anzeige)
            // Auch nach einem gleich datierten Folgeabruf nur den aktuellen Empfang übernehmen.
            guard !Task.isCancelled, angefragt == bereichsSicht,
                  let daten, daten.gilt(sicht: bereichsSicht, anzeige: anzeige, um: .now) else { return }
            freigabe = daten
        }
        .task(id: anzeige.frist) {
            guard let ende = anzeige.frist else { return }
            do { try await ContinuousClock().sleep(until: ende) }
            catch { return }
            guard !Task.isCancelled else { return }
            if vonStartseite { fristPruefen(um: .now) }
            anzeige.ablaufen(ende)
            if vonStartseite { aktiveAuswahlPruefen() }
        }
    }

    private var empfangen: Bool { innen && sichtbar && phase == .active }
    private var rueckweg: String { vonStartseite ? "Zur Startseite" : (imThread ? "Zum Thread" : "Übersicht") }

    enum Ladezustand: Hashable {
        case laden, erneut, verbindung, gesperrt

        init(laedt: Bool, erlaubt: Bool, neuerVersuch: Bool, fehlerSichtbar: Bool) {
            if laedt || (erlaubt && !fehlerSichtbar) {
                self = neuerVersuch ? .erneut : .laden
            } else {
                self = erlaubt ? .verbindung : .gesperrt
            }
        }

        var titel: String {
            switch self {
            case .laden: return "Universum wird geladen …"
            case .erneut: return "Neuer Versuch …"
            case .verbindung: return "Keine Verbindung zum Universum"
            case .gesperrt: return "Keine Berechtigung für das Universum"
            }
        }

        var fehler: Bool { self == .verbindung || self == .gesperrt }
    }

    struct Ladeansicht: View {
        let sitzung: UUID
        let laedt: Bool
        let erlaubt: Bool
        let ruhig: Bool
        let rueckweg: String?
        let uebersicht: () -> Void
        let zurKugel: (() -> Void)?
        let erneut: () -> Void
        var kernflug: UniversumRaum.Kernflug? = nil
        @State private var wiederholung: UUID? = nil
        @State private var fehlerSichtbar = false
        @AccessibilityFocusState private var meldungImFokus: Ladezustand?

        var body: some View {
            let neuerVersuch = wiederholung == sitzung
            let lage = Ladezustand(laedt: laedt || neuerVersuch, erlaubt: erlaubt,
                                    neuerVersuch: neuerVersuch, fehlerSichtbar: fehlerSichtbar)
            VStack(spacing: 0) {
                if let rueckweg {
                    Button(rueckweg, action: uebersicht)
                        .buttonStyle(Ruecktaste())
                        .padding(.horizontal, 16).padding(.vertical, 8)
                }
                if rueckweg == nil && !lage.fehler {
                    Text(lage == .laden ? "Universum wird geöffnet" : lage.titel)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($meldungImFokus, equals: lage)
                        .modifier(UniversumAnkunft(kernflug: kernflug))
                } else {
                    GeometryReader { platz in
                        ScrollView {
                            VStack(spacing: 20) {
                                symbol(lage)
                                    .frame(minHeight: 44)
                                    .accessibilityHidden(true)
                                Text(lage.titel)
                                    .font(.title2.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                    .accessibilityFocused($meldungImFokus, equals: lage)
                                if lage.fehler {
                                    Button {
                                        wiederholung = sitzung
                                        fehlerSichtbar = false
                                        erneut()
                                    } label: {
                                        Text("Erneut versuchen").frame(maxWidth: .infinity, minHeight: 44)
                                    }
                                    .buttonStyle(.borderedProminent).tint(.indigo)
                                }
                                if let zurKugel {
                                    Button("Zurück zur Kugel", action: zurKugel)
                                        .buttonStyle(Ruecktaste())
                                }
                            }
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 380)
                            .padding(20)
                            .frame(maxWidth: .infinity, minHeight: platz.size.height, alignment: .center)
                        }
                    }
                }
            }
            .background {
                RadialGradient(colors: [.white.opacity(0.13), .cyan.opacity(0.13),
                                        .indigo.opacity(0.24), .clear],
                               center: .init(x: 0.32, y: 0.25), startRadius: 0, endRadius: 360)
                    .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
            .onChange(of: lage) { meldungImFokus = $0 }
            // Vor dem ersten Abruf sind Verbindung und Ladeflag noch beide aus.
            // Nur die Fehlermeldung kurz zurückhalten, niemals den Rückweg.
            .task(id: laedt || !erlaubt ? nil : sitzung) {
                guard !laedt, erlaubt, !fehlerSichtbar else { return }
                do { try await ContinuousClock().sleep(for: .milliseconds(180)) }
                catch { return }
                guard !Task.isCancelled else { return }
                fehlerSichtbar = true
            }
        }

        @ViewBuilder private func symbol(_ lage: Ladezustand) -> some View {
            if !lage.fehler && !ruhig {
                ProgressView().tint(.cyan).controlSize(.large)
            } else {
                Image(systemName: lage == .gesperrt ? "lock.fill" :
                        (lage == .verbindung ? "wifi.slash" : "hourglass"))
                    .font(.largeTitle).foregroundStyle(.cyan)
            }
        }

        private struct Ruecktaste: ButtonStyle {
            func makeBody(configuration: Configuration) -> some View {
                HStack(spacing: 10) {
                    Image(systemName: "chevron.backward").accessibilityHidden(true)
                    configuration.label.fixedSize(horizontal: false, vertical: true)
                }
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(.white.opacity(configuration.isPressed ? 0.24 : 0.12),
                            in: RoundedRectangle(cornerRadius: 16))
                .contentShape(Rectangle())
            }
        }
    }

    private func leeren(gesperrt: Bool = false) {
        sitzung = UUID()
        kernflug = nil
        // Ein neues Sternfeld darf den Zentrierbefehl der alten Sitzung nicht wiederholen.
        raumMitte = 0
        freigabe = nil
        wurzel = UniversumDaten.leer
        eingang = Eingang(verbunden: false, erlaubt: !gesperrt, stand: nil)
        anzeige.empfange(eingang, seit: .now)
        laedt = false
        wechseln([])
    }

    // Nur bei geöffnetem Netz abfragen. Keine parallelen Abrufe, keine Daten im Hintergrund.
    @MainActor private func abrufen() async {
        var lauf = sitzung
        kernflug = kernBewegt ? UniversumRaum.Kernflug(start: CACurrentMediaTime()) : nil
        laedt = true
        var katalog: Punkt?
        var erneuern = ContinuousClock.now
        var fehler = 0
        while !Task.isCancelled && empfangen && lauf == sitzung {
            do {
                let neuerKatalog = katalog == nil || ContinuousClock.now >= erneuern
                let start = ContinuousClock.now
                let json = try await HubaiAPI.post("universum", ["katalog": neuerKatalog], frist: 4)
                guard !Task.isCancelled, empfangen else { return }
                guard lauf == sitzung else { return }
                let stand = try UniversumDaten.stand(json)
                if neuerKatalog {
                    guard let daten = json["katalog"] as? [String: Any] else { throw UniversumDaten.Fehler.ungueltig }
                    katalog = try UniversumDaten.katalog(daten, vonStartseite: vonStartseite)
                    erneuern = ContinuousClock.now.advanced(by: .seconds(90))
                }
                guard let baum = katalog, start.duration(to: .now) < .seconds(5) else {
                    throw UniversumDaten.Fehler.ungueltig
                }
                let wert = Eingang(verbunden: true, erlaubt: true, stand: stand)
                let jetzt = ContinuousClock.now
                if vonStartseite { fristPruefen(um: jetzt) }
                anzeige.empfange(wert, seit: start, um: jetzt)
                if neuerKatalog {
                    let gleich = wurzel.alle.elementsEqual(baum.alle) {
                        $0.id == $1.id && $0.typ == $1.typ && $0.name == $1.name
                    }
                    if !eingang.verbunden || !gleich {
                        offeneAeste.removeAll()
                        eingeklappt.removeAll()
                        kartenZiel = nil
                        wechseln([])
                    }
                    wurzel = baum
                }
                if vonStartseite { aktiveAuswahlPruefen() }
                kernflug?.ankommen(um: CACurrentMediaTime())
                eingang = wert
                laedt = false
                fehler = 0
            } catch {
                guard !Task.isCancelled, empfangen, lauf == sitzung else { return }
                let code = (error as NSError).code
                let gesperrt = (error as? UniversumDaten.Fehler) == .gesperrt || [401, 403, 423].contains(code)
                leeren(gesperrt: gesperrt)
                katalog = nil
                lauf = sitzung
                fehler += 1
                if gesperrt || code == 404 || fehler >= 3 { return }
            }
            do { try await Task.sleep(nanoseconds: fehler > 0 ? 6_000_000_000 : ruhig ? 3_000_000_000 : 2_000_000_000) }
            catch { return }
        }
    }

    private func wechseln(_ neu: [String]) {
        weg = neu
        auswahl = nil
        suche = ""
        seite = 0
    }

    private func betreten() {
        withAnimation(animation) { eingetaucht = true }
    }

    private var drehen: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($drehung) { wert, delta, _ in delta = Double(wert.translation.width) / 85 }
            .onEnded { winkel += Double($0.translation.width) / 85 }
    }

    private var start: some View {
        ViewThatFits(in: .vertical) {
            kugel
            ScrollView { kugel }
        }
    }

    private var kugel: some View {
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(RadialGradient(colors: [.white, .cyan, .indigo, .black],
                        center: .init(x: 0.32, y: 0.25), startRadius: 0, endRadius: 210))
                        .shadow(color: .cyan.opacity(0.35), radius: 32)
                    ForEach(0..<8, id: \.self) { i in
                        let a = winkel + drehung + Double(i) * .pi / 8
                        Circle().stroke(.white.opacity(0.35), lineWidth: 1)
                            .scaleEffect(x: CGFloat(cos(a)), y: 1)
                    }
                    .rotationEffect(.degrees(-22))
                    Image(systemName: "sparkles").font(.largeTitle)
                }
                .aspectRatio(1, contentMode: .fit).frame(maxWidth: 240)
                .contentShape(Circle())
                .gesture(LongPressGesture(minimumDuration: 0.5, maximumDistance: 11)
                    .onEnded { _ in sprache() }
                    .exclusively(before: drehen.exclusively(before: TapGesture().onEnded { betreten() })))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Universum öffnen")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { betreten() }
                .accessibilityAction(named: "Sprechen") { sprache() }
                Text("Tippen zum Eintauchen\nZiehen zum Drehen · Halten zum Sprechen")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Übersicht", action: uebersicht).buttonStyle(.bordered)
            }
            .padding().frame(maxWidth: .infinity)
    }

    private func bereichstreffer(_ begriff: String) -> Bereichstreffer? {
        guard weg.isEmpty, empfangen, eingang.erlaubt, eingang.verbunden else { return nil }
        return Bereichstreffer.aktuell(aktiv: phase == .active, freigabe: freigabe,
                                     bereichsSicht: bereichsSicht, anzeige: anzeige,
                                     um: .now, suche: begriff, nurAktiv: nurAktiv)
    }

    @ViewBuilder private var netz: some View {
        if phase == .active && empfangen && eingang.erlaubt && eingang.verbunden {
            netzInhalt
        }
    }

    private var bereichAktuell: Bool {
        guard empfangen, eingang.erlaubt, eingang.verbunden, anzeige.stand != nil,
              let ende = anzeige.frist else { return false }
        return ContinuousClock.now < ende
    }

    @ViewBuilder private var netzInhalt: some View {
        if vonStartseite && darstellung == .raum {
            raum(anzeige.aktiv(um: .now, in: wurzel))
        } else {
            ebenen
        }
    }

    private func raumWahl(_ id: String) {
        if id == wurzel.id {
            wechseln([])
            raumMitte &+= 1
            return
        }
        for ast in wurzel.kinder {
            if ast.id == id {
                if ast.kinder.isEmpty {
                    wechseln([])
                    auswahl = id
                } else if weg == [id] && auswahl == nil {
                    auswahl = id
                } else {
                    wechseln([id])
                }
                return
            }
            if ast.kinder.contains(where: { $0.id == id }) {
                wechseln([ast.id])
                auswahl = id
                return
            }
        }
    }

    private func raumTitel(_ punkt: Punkt?) -> String {
        if mitte.id == "funktionen:technik", let punkt, let gruppe = UniversumRaum.familie(punkt.id) {
            return ["Hubai und Apps", "Server und Netz", "Zugang und Schutz"][gruppe]
        }
        return weg.isEmpty ? mitte.name : "\(mitte.name) · \(mitte.kinder.count)"
    }

    private var raumSchliessen: some View {
        Button { auswahl = nil } label: {
            Image(systemName: "xmark.circle.fill")
                .font(.title3).foregroundStyle(.secondary)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Schließen")
    }

    private func raumDetails(_ punkt: Punkt, _ aktiv: [Aufruf]) -> some View {
        let titel = Text(punkt.name).font(.headline).fixedSize()
        let inhalt = ScrollView {
            details(punkt, aktiv, mitTitel: false)
                .buttonStyle(.bordered).fixedSize(horizontal: false, vertical: true)
        }
        .frame(idealWidth: 120, minHeight: 44, idealHeight: 44)
        // Wenn der volle Name neben der Taste keinen Platz hat, rückt die
        // Taste eine Zeile nach unten. Bei sehr wenig Höhe bleibt alles erreichbar.
        return ViewThatFits {
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    titel
                    Spacer(minLength: 0)
                    raumSchliessen
                }
                .padding(.leading, 12).padding(.trailing, 4)
                inhalt
            }
            VStack(alignment: .leading, spacing: 4) {
                titel.padding(.horizontal, 12)
                HStack(alignment: .top, spacing: 0) {
                    inhalt
                    raumSchliessen
                }
            }
            .padding(.top, 4)
            ScrollView {
                details(punkt, aktiv)
                    .buttonStyle(.bordered).fixedSize(horizontal: false, vertical: true)
            }
        }
        .id(punkt.id)
    }

    private func raum(_ aktiv: [Aufruf]) -> some View {
        let punkt = ([mitte] + mitte.kinder).first { $0.id == auswahl }
        return GeometryReader { geo in
            VStack(spacing: 0) {
                UniversumSternfeld(wurzel: wurzel, aktiv: aktiv, fokus: punkt?.id ?? mitte.id,
                                   ruhig: ruhig, zentrieren: raumMitte, waehlen: raumWahl,
                                   kernflug: kernBewegt ? kernflug : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityHidden(true)
                VStack(spacing: 10) {
                    if let punkt {
                        raumDetails(punkt, aktiv)
                            .frame(height: min(226, geo.size.height * 0.32))
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
                    }
                    HStack(spacing: 6) {
                        if !weg.isEmpty || auswahl != nil {
                            Button {
                                if auswahl != nil { auswahl = nil }
                                else { wechseln([]) }
                            } label: {
                                Image(systemName: "chevron.backward").frame(width: 44, height: 46)
                            }.accessibilityLabel("Eine Ebene zurück")
                        }
                        Text(raumTitel(punkt))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1).padding(.leading, weg.isEmpty && auswahl == nil ? 12 : 0)
                        Spacer(minLength: 0)
                        Button { raumWahl(wurzel.id) } label: {
                            Image(systemName: "scope").frame(width: 44, height: 46)
                        }.accessibilityLabel("Gesamtansicht")
                        ansichtsmenue
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 0.8))
                }
                .padding(.horizontal, 14).padding(.bottom, 10)
                .background(Color(red: 0.018, green: 0.024, blue: 0.075))
            }
            .overlay(alignment: .top) {
                lauflicht(aktiv, kompakt: true).padding(.horizontal, 12).padding(.top, 4)
            }
        }
    }

    private func ansichtWaehlen(_ neu: Ansicht) {
        guard vonStartseite, neu != darstellung, !vorlesen, !schrift.isAccessibilitySize else { return }
        sucht = false
        ansicht = neu
    }

    private func ansichtsPfad(_ neu: Ansicht) {
        aktiveAuswahlPruefen()
        let ziel = auswahl
        let text = neu != .raum && ziel == nil ? suche : ""
        // Eine Suche innerhalb eines Astes behält beim Wechsel ihren Ort,
        // solange ein passendes Kind auch unter dem Aktivfilter sichtbar ist.
        if ziel == nil, !suche.isEmpty, let ast = weg.first,
           !hatSuchziel(ast, aktiv: anzeige.aktiv(um: .now, in: wurzel)) {
            wechseln([])
        }
        if neu == .karte {
            kartenZiel = weg.first
            if let id = weg.first { offeneAeste.insert(id) }
            wechseln([])
            if let ziel, let ast = wurzel.kinder.first(where: { $0.kinder.contains { $0.id == ziel } }) {
                offeneAeste.insert(ast.id)
                kartenZiel = ast.id
            }
            auswahl = ziel
        } else {
            if let ziel, ziel != wurzel.id {
                // Ein Ansichtswechsel ist kein weiterer Tipp auf denselben Ast.
                if wurzel.kinder.contains(where: { $0.id == ziel && !$0.kinder.isEmpty }) {
                    wechseln([ziel])
                    auswahl = ziel
                } else {
                    raumWahl(ziel)
                }
            } else if let ast = kartenZiel, offeneAeste.contains(ast) {
                wechseln([ast])
            }
            kartenZiel = nil
        }
        suche = text
        if neu == .raum { nurAktiv = false }
        eingeklappt.removeAll()
    }

    // Bei einer Lücke zwischen zwei Antworten darf dieselbe Lichtspur
    // keinen alten Hinweis oder ein abgelaufenes Detail zurückbringen.
    private func fristPruefen(um jetzt: ContinuousClock.Instant) {
        guard let frist = anzeige.frist, jetzt >= frist else { return }
        empfangslicht = nil
        aktiveAuswahlPruefen(um: jetzt)
    }

    private var suchbegriff: String {
        suche.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func hatSuchziel(_ ast: String, aktiv: [Aufruf]) -> Bool {
        let begriff = suchbegriff
        return begriff.isEmpty || wurzel.funde(begriff, nurAktiv: nurAktiv, aktiv: aktiv)
            .contains { $0.ast.id == ast }
    }

    private func aktiveAuswahlPruefen(um jetzt: ContinuousClock.Instant = .now) {
        guard nurAktiv, auswahl != nil || kartenZiel != nil || !weg.isEmpty else { return }
        let aktiv = anzeige.aktiv(um: jetzt, in: wurzel)
        let ids = Set(aktiv.flatMap { [$0.ki, $0.werkzeug] })
        let punkte = wurzel.alle
        func sichtbar(_ id: String) -> Bool {
            guard let punkt = punkte.first(where: { $0.id == id }) else { return false }
            return punkt.alle.contains { ids.contains($0.id) }
        }
        if let ziel = auswahl, !sichtbar(ziel) { auswahl = nil }
        if let ast = kartenZiel, !sichtbar(ast) || !hatSuchziel(ast, aktiv: aktiv) {
            offeneAeste.remove(ast)
            kartenZiel = nil
        }
        if let ast = weg.first, !sichtbar(ast) {
            offeneAeste.remove(ast)
            weg = []
            seite = 0
        }
    }

    private var ansichtsmenue: some View {
        Menu {
            Picker("Ansicht", selection: Binding(get: { darstellung }, set: ansichtWaehlen)) {
                ForEach(Ansicht.allCases, id: \.self) { wert in
                    Label(wert.rawValue, systemImage: wert.symbol).tag(wert)
                }
            }
            if darstellung == .raum {
                Button {
                    wechseln([])
                    ansichtWaehlen(.liste)
                    sucht = true
                } label: { Label("Suchen", systemImage: "magnifyingglass") }
                .accessibilityLabel("Liste und Suche")
            }
        } label: {
            HStack(spacing: 5) {
                Text(darstellung.rawValue).font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .padding(.horizontal, 10)
            .frame(minWidth: 48, minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Ansicht")
        .accessibilityValue(Text(darstellung.rawValue))
    }

    private var lichtAn: Bool {
        empfangslicht?.sichtbar(um: .now, offen: bereichAktuell) == true
    }

    private var geraeteHinweis: some View {
        let ipad = UIDevice.current.userInterfaceIdiom == .pad
        return Label(ipad ? "Mitteilung auf diesem iPad" : "Mitteilung auf diesem iPhone",
                     systemImage: "bell.badge.fill")
            .font(.subheadline).foregroundStyle(.mint)
    }

    @ViewBuilder private func lauflicht(_ aktiv: [Aufruf], kompakt: Bool) -> some View {
        let spuren = Spur.sichtbar(in: wurzel, aktiv: aktiv)
        if (kompakt && lichtAn) || !spuren.isEmpty {
            VStack(spacing: 6) {
                if kompakt && lichtAn { geraeteHinweis }
                if kompakt, let erste = spuren.first {
                    let lichtSitzung = sitzung
                    Button {
                        guard vonStartseite, darstellung == .raum, sitzung == lichtSitzung,
                              bereichAktuell else { return }
                        let jetztAktiv = anzeige.aktiv(um: .now, in: wurzel)
                        guard !Spur.sichtbar(in: wurzel, aktiv: jetztAktiv).isEmpty else { return }
                        wechseln([])
                        ansichtWaehlen(.liste)
                        nurAktiv = true
                    } label: {
                        HStack(spacing: 6) {
                            UniversumSpur(von: erste.quelle, nach: erste.ziel, ruhig: ruhig).lineLimit(1)
                            if spuren.count > 1 { Text("+\(spuren.count - 1)").font(.caption.bold()) }
                        }.frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Alle aktuellen Verbindungen anzeigen")
                } else {
                    ForEach(spuren) { spur in
                        UniversumSpur(von: spur.quelle, nach: spur.ziel, ruhig: ruhig)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, kompakt && !spuren.isEmpty ? 0 : 9)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 19))
            .transition(.identity)
        }
    }

    // Die Auswahl nur bei direkter Eingabe lösen. Ein Wechsel der Ansicht
    // räumt den Suchtext auf und behält das gerade geöffnete Ziel.
    private func suchtext(_ text: String) {
        guard suche != text else { return }
        suche = text
        kartenZiel = nil
        eingeklappt.removeAll()
        seite = 0
        auswahl = nil
    }

    // Die Karte kann sich zwischen Anzeige und Tipp durch eine Antwort,
    // einen Filter oder eine neue Suche geändert haben.
    private func kartenEintrag(_ id: String) -> Kartenast? {
        guard darstellung == .karte else { return nil }
        return Kartenast.baum(wurzel, offen: offeneAeste,
                              suche: suchbegriff,
                              nurAktiv: nurAktiv, aktiv: anzeige.aktiv(um: .now, in: wurzel))
            .first { $0.id == id }
    }

    private var suchenUndFiltern: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(weg.isEmpty ? "Im Universum suchen" : "Hier suchen",
                          text: Binding(get: { suche }, set: suchtext))
                    .focused($sucht).autocorrectionDisabled().submitLabel(.search)
                if !suche.isEmpty {
                    Button { suchtext("") } label: {
                        Image(systemName: "xmark.circle.fill").frame(width: 44, height: 44)
                    }.accessibilityLabel("Suche löschen")
                }
            }
            .padding(.leading, 14).frame(minHeight: 46)
            .background(.white.opacity(0.08), in: Capsule())
            Button {
                eingeklappt.removeAll()
                auswahl = nil
                // Beim Ausschalten noch den bisherigen Filter prüfen, beim
                // Einschalten sofort den neuen. Nie auf den nächsten Abruf warten.
                aktiveAuswahlPruefen()
                nurAktiv.toggle()
                aktiveAuswahlPruefen()
            } label: {
                Image(systemName: nurAktiv ? "bolt.fill" : "bolt")
                    .foregroundStyle(nurAktiv ? Color.mint : Color.secondary)
                    .frame(width: 46, height: 46)
                    .background(.white.opacity(0.08), in: Circle())
            }
            .accessibilityLabel("Nur aktiv")
            .accessibilityAddTraits(nurAktiv ? .isSelected : [])
        }
        .buttonStyle(.plain)
    }

    private var untereLeiste: some View {
        HStack(spacing: 6) {
            if !weg.isEmpty {
                Button { wechseln([]) } label: {
                    Image(systemName: "chevron.backward").frame(width: 44, height: 46)
                }.accessibilityLabel("Alle Bereiche")
            }
            Text(mitte.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.leading, weg.isEmpty ? 12 : 0)
            Spacer(minLength: 0)
            if sucht {
                Button("Fertig") { sucht = false }.frame(minHeight: 44).padding(.trailing, 10)
            } else if vorlesen || schrift.isAccessibilitySize {
                Image(systemName: "list.bullet").frame(width: 44, height: 46)
                    .accessibilityLabel("Liste")
            } else {
                ansichtsmenue
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .frame(minHeight: 46)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.13), lineWidth: 0.8))
        .padding(.horizontal, 14).padding(.bottom, 10)
    }

    private func schaltzeile(_ punkt: Punkt, aktiv: Bool, pfeil: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: punkt.id == "funktionen:geraete" ? "desktopcomputer" : punkt.typ.symbol)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(punkt.farbe)
                .frame(width: 34, height: 34)
                .background(punkt.farbe.opacity(0.14), in: Circle())
                .accessibilityHidden(true)
            Text(verbatim: punkt.name).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if aktiv {
                Image(systemName: "bolt.fill").foregroundStyle(.mint).accessibilityLabel("Aktiv")
            }
            if !punkt.kinder.isEmpty {
                Text("\(punkt.kinder.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let pfeil {
                Image(systemName: pfeil).font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 6).frame(minHeight: 48).contentShape(Rectangle())
    }

    @ViewBuilder private func baum(_ aktiv: [Aufruf], begriff: String, hatBereiche: Bool) -> some View {
        let aeste = Kartenast.baum(wurzel, offen: offeneAeste, suche: begriff,
                                  nurAktiv: nurAktiv, aktiv: aktiv)
        let filter = !begriff.isEmpty || nurAktiv
        if !aeste.isEmpty {
            HStack(spacing: 10) {
                Image("HubaiKugel").resizable().frame(width: 34, height: 34)
                    .accessibilityHidden(true)
                Text(wurzel.name).font(.headline)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        if aeste.isEmpty && !hatBereiche {
            suchLeerstand
        }
        ForEach(aeste) { ast in
            let punkt = ast.punkt
            let blatt = punkt.kinder.isEmpty
            let offen = ast.offen && !(filter && eingeklappt.contains(punkt.id))
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    guard kartenEintrag(punkt.id) != nil else { return }
                    kartenZiel = nil
                    if blatt {
                        waehlen(punkt)
                    } else if filter {
                        if offen {
                            eingeklappt.insert(punkt.id)
                            if punkt.alle.contains(where: { $0.id == auswahl }) { auswahl = nil }
                        } else { eingeklappt.remove(punkt.id) }
                    } else if offeneAeste.contains(punkt.id) {
                        offeneAeste.remove(punkt.id)
                        if punkt.alle.contains(where: { $0.id == auswahl }) { auswahl = nil }
                    } else {
                        offeneAeste.insert(punkt.id)
                    }
                } label: {
                    schaltzeile(punkt, aktiv: ast.aktiv, pfeil: blatt ? nil :
                                    (offen ? "chevron.down" : "chevron.right"))
                }
                .buttonStyle(.plain)
                .accessibilityValue(Text(blatt ? "" : (offen ? "Ausgeklappt" : "Eingeklappt")))
                .id(Astanker(id: punkt.id))
                if (blatt || offen) && auswahl == punkt.id { details(punkt, aktiv) }
                if offen {
                    ForEach(ast.kinder) { kind in
                        Button {
                            guard let jetzt = kartenEintrag(punkt.id), jetzt.offen,
                                  !eingeklappt.contains(punkt.id),
                                  jetzt.kinder.contains(where: { $0.id == kind.id }) else { return }
                            // Bei einem Detail im selben Ast bleibt der Rückweg erhalten.
                            if kartenZiel != punkt.id { kartenZiel = nil }
                            waehlen(kind)
                        } label: {
                            HStack(spacing: 5) {
                                UniversumAstlinie(ende: kind.id == ast.kinder.last?.id)
                                    .stroke(punkt.farbe.opacity(0.65), lineWidth: 1.4)
                                    .frame(width: 21)
                                schaltzeile(kind, aktiv: !aufrufe(kind, aktiv).isEmpty, pfeil: nil)
                                    .font(.subheadline)
                            }
                            .frame(minHeight: 48)
                            .fixedSize(horizontal: false, vertical: true)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(auswahl == kind.id ? .isSelected : [])
                        .id(kind.id)
                        if auswahl == kind.id {
                            details(kind, aktiv)
                                .padding(.leading, 24)
                                .overlay(alignment: .leading) {
                                    if kind.id != ast.kinder.last?.id {
                                        Rectangle().fill(punkt.farbe.opacity(0.65)).frame(width: 1.4)
                                    }
                                }
                        }
                    }
                    .padding(.leading, 17)
                }
            }
            .padding(.leading, 32)
            .overlay(alignment: .topLeading) {
                UniversumAstlinie(ende: ast.id == aeste.last?.id)
                    .stroke(.white.opacity(0.23), lineWidth: 1.4)
                    .frame(width: 15, height: 48)
                    .padding(.leading, 17).allowsHitTesting(false)
            }
            .background(alignment: .leading) {
                if ast.id != aeste.last?.id {
                    Rectangle().fill(.white.opacity(0.23)).frame(width: 1.4).padding(.leading, 16.3)
                }
            }
        }
    }

    @ViewBuilder private var suchLeerstand: some View {
        let gesamt = vonStartseite && (darstellung == .karte || weg.isEmpty)
        let ebene = gesamt ? wurzel : mitte
        if let hinweis = ebene.filterHinweis(suchbegriff, nurAktiv: nurAktiv,
                                             vonStartseite: vonStartseite, ganzeUebersicht: gesamt) {
            VStack(spacing: 8) {
                Text(hinweis).font(.subheadline)
                Button("Filter ausschalten") {
                    guard nurAktiv else { return }
                    eingeklappt.removeAll()
                    auswahl = nil
                    if vonStartseite { aktiveAuswahlPruefen() }
                    nurAktiv = false
                }
                .frame(minHeight: 44)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 16)
        } else if vonStartseite {
            leerstand
        } else {
            Text("Keine Treffer auf dieser Ebene")
        }
    }

    private var leerstand: some View {
        Text(nurAktiv && suchbegriff.isEmpty ? "Gerade keine bestätigten Aufrufe" : "Keine Treffer")
            .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 16)
    }

    private func listenzeile(_ punkt: Punkt, aktiv: [Aufruf]) -> some View {
        let weiter = weg.isEmpty && !punkt.kinder.isEmpty
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                guard listenEintrag(punkt, weiter: weiter) else { return }
                if weiter { wechseln([punkt.id]) }
                else { waehlen(punkt) }
            } label: {
                schaltzeile(punkt, aktiv: !aufrufe(punkt, aktiv).isEmpty,
                            pfeil: weiter ? "chevron.right" : nil)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(auswahl == punkt.id ? .isSelected : [])
            if auswahl == punkt.id { details(punkt, aktiv) }
            Divider().padding(.leading, 46)
        }
        .id(punkt.id)
    }

    @ViewBuilder private func katalogListe(_ aktiv: [Aufruf], treffer: [Punkt],
                                           funde: [Punkt.Fund], hatBereiche: Bool) -> some View {
        if treffer.isEmpty && funde.isEmpty && !hatBereiche {
            suchLeerstand
        }
        VStack(alignment: .leading, spacing: 0) {
            if !weg.isEmpty && auswahl == mitte.id {
                listenzeile(mitte, aktiv: aktiv)
            }
            ForEach(funde) { fund in
                Button { fundWaehlen(fund) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(fund.ast.name).font(.caption).foregroundStyle(.secondary)
                        schaltzeile(fund.ziel, aktiv: !aufrufe(fund.ziel, aktiv).isEmpty, pfeil: nil)
                    }
                    .padding(.top, 8)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(auswahl == fund.id ? .isSelected : [])
                .accessibilityHint("Details anzeigen")
                if auswahl == fund.id {
                    details(fund.ziel, aktiv)
                    if !vorlesen && !schrift.isAccessibilitySize {
                        Button("In 3D zeigen") {
                            ansichtWaehlen(.raum)
                        }
                    }
                }
                Divider().padding(.leading, 46)
            }
            ForEach(treffer) { punkt in listenzeile(punkt, aktiv: aktiv) }
        }
    }

    // Bei langen, offenen Ästen die kurze Taste statt aller Kinder zentrieren.
    private struct Astanker: Hashable { let id: String }

    private func zeigeKatalogZiel(_ ziel: String, mit leser: ScrollViewProxy) {
        if darstellung == .karte && wurzel.kinder.contains(where: { $0.id == ziel }) {
            leser.scrollTo(Astanker(id: ziel), anchor: .center)
        } else {
            leser.scrollTo(ziel, anchor: .center)
        }
    }

    private func katalogAnsicht(_ aktiv: [Aufruf], begriff: String, treffer: [Punkt],
                                funde: [Punkt.Fund], bereiche: Bereichstreffer?) -> some View {
        ScrollViewReader { leser in
            ScrollView {
                VStack(spacing: 0) {
                    suchenUndFiltern.padding(.bottom, 12)
                    if anzeige.stand == nil {
                        Text("Kein aktueller Stand").font(.caption).foregroundStyle(.secondary)
                    }
                    if weg.isEmpty, begriff.isEmpty {
                        lauflicht(aktiv, kompakt: false).padding(.bottom, 8)
                    }
                    Bereichsrahmen(daten: bereiche, filter: .init(suche: begriff, nurAktiv: nurAktiv))
                        .id(quelle?.rechte).transition(.identity)
                    if darstellung == .karte {
                        baum(aktiv, begriff: begriff, hatBereiche: bereiche != nil)
                    } else {
                        katalogListe(aktiv, treffer: treffer, funde: funde, hatBereiche: bereiche != nil)
                    }
                }
                .buttonStyle(.bordered)
                .padding(.horizontal, 18).padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                if !vorlesen, let ziel = auswahl ?? (darstellung == .karte ? kartenZiel : nil) {
                    zeigeKatalogZiel(ziel, mit: leser)
                }
            }
            .onChange(of: kartenZiel) { ziel in
                if !vorlesen, darstellung == .karte, let ziel {
                    zeigeKatalogZiel(auswahl ?? ziel, mit: leser)
                }
            }
            .id(weg)
            .id(darstellung)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if lichtAn {
                geraeteHinweis.padding(.horizontal, 14).padding(.vertical, 9)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 19))
                    .transition(.identity)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 4) { untereLeiste }
    }

    @ViewBuilder private var ebenen: some View {
        let aktiv = anzeige.aktiv(um: .now, in: wurzel)
        let begriff = suchbegriff
        let bereiche = bereichstreffer(begriff)
        let auftrag = imThread && weg.isEmpty && bereichAktuell
            ? thread?.zeile(um: max(weckzeit, ContinuousClock.now), suche: begriff, nurAktiv: nurAktiv) : nil
        let dienste = weg.isEmpty ? aktiv.compactMap(\.dienst).filter {
            begriff.isEmpty || $0.localizedCaseInsensitiveContains(begriff)
        } : []
        let treffer = mitte.passendeKinder(begriff, vonStartseite: vonStartseite)
            .filter { !nurAktiv || !aufrufe($0, aktiv).isEmpty }
        let alsListe = vonStartseite ? darstellung == .liste : (chatListe || vorlesen || schrift.isAccessibilitySize)
        let katalogSuche = vonStartseite && alsListe && weg.isEmpty
        if vonStartseite {
            let funde = katalogSuche ? wurzel.funde(begriff, nurAktiv: nurAktiv, aktiv: aktiv) : []
            katalogAnsicht(aktiv, begriff: begriff, treffer: treffer, funde: funde, bereiche: bereiche)
        } else {
            let sichtbar = ([mitte] + (alsListe ? treffer : Self.kartenseite(treffer, seite))).first { $0.id == auswahl }
            chatEbenen(aktiv, begriff: begriff, treffer: treffer, bereiche: bereiche, dienste: dienste,
                       auftrag: auftrag, sichtbar: sichtbar, alsListe: alsListe)
        }
    }

    private func chatEbenen(_ aktiv: [Aufruf], begriff: String, treffer: [Punkt], bereiche: Bereichstreffer?,
                            dienste: [String], auftrag: Freigabe.Eintrag?, sichtbar: Punkt?, alsListe: Bool) -> some View {
        ScrollView {
            VStack(spacing: 12) {
                HStack {
                    if (!imThread && !vonStartseite) || !weg.isEmpty { Button {
                        if weg.isEmpty { withAnimation(animation) { eingetaucht = false } }
                        else { wechseln(Array(weg.dropLast())) }
                    } label: {
                        Label(weg.isEmpty ? "Kugel" : "Zurück", systemImage: "chevron.left")
                    } }
                    Spacer()
                    if !vonStartseite { Button(rueckweg, action: uebersicht) }
                }
                Text(mitte.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                if !eingang.verbunden {
                    Label("Verbindung unterbrochen", systemImage: "wifi.slash")
                } else if anzeige.stand == nil {
                    Text("Kein aktueller Stand").foregroundStyle(.secondary)
                } else {
                    Text(aktiv.isEmpty ? "Keine belegten App-Aufrufe" : "Aktive Aufrufe im App-Chat").font(.caption).foregroundStyle(.secondary)
                }
                TextField("Auf dieser Ebene suchen", text: $suche)
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                    .onChange(of: suche) { _ in seite = 0; auswahl = nil }
                Toggle("Nur aktiv", isOn: $nurAktiv)
                    .onChange(of: nurAktiv) { _ in seite = 0; auswahl = nil }
                HStack {
                    Button(chatListe ? "Netz" : "Liste") {
                        chatListe.toggle()
                    }
                        .disabled(vorlesen || schrift.isAccessibilitySize)
                    Spacer()
                    Button("Zentrieren") {
                        withAnimation(animation) { winkel = 0; wechseln([]); nurAktiv = false }
                    }
                }
                ForEach(Array(Set(dienste)).sorted(), id: \.self) { dienst in
                    Label(dienst, systemImage: "bolt.fill").foregroundStyle(.mint)
                        .accessibilityValue("Aktiv").transition(.identity)
                }
                if let auftrag, let t = auftrag.aufgaben?.first {
                    VStack(spacing: 0) {
                        Button(action: uebersicht) {
                            HStack(spacing: 12) {
                                Image(systemName: "folder").foregroundStyle(.mint)
                                VStack(alignment: .leading) {
                                    Text(verbatim: auftrag.name).font(.caption).foregroundStyle(.secondary)
                                    Text(verbatim: t.name).font(.headline)
                                    if t.aktiv { Label("Thread aktiv", systemImage: "bolt.fill").foregroundStyle(.mint) }
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                            }.padding().contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityHint("Zurück zum Thread").transition(.identity)
                        if !nurAktiv, let nr = thread?.punkt, let seit = thread?.seit, let punktZeigen {
                            Divider().padding(.leading, 16)
                            Button {
                                let filter = suchbegriff
                                guard imThread, weg.isEmpty, bereichAktuell, !nurAktiv,
                                      thread?.zeile(um: .now, suche: filter, nurAktiv: false) != nil else { return }
                                punktZeigen(seit, nr)
                            } label: {
                                HStack {
                                    Label("Punkt \(nr) · offen", systemImage: "checklist")
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Image(systemName: "chevron.right").accessibilityHidden(true)
                                }
                                .font(.subheadline.weight(.medium)).foregroundStyle(.mint)
                                .padding(.horizontal).padding(.vertical, 8)
                                .frame(minHeight: 48).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Zeigt den Punkt in der Checkliste")
                        }
                    }
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .transition(.identity)
                } else if imThread && weg.isEmpty && begriff.isEmpty && !nurAktiv {
                    Text("Kein bestätigter Thread verfügbar").font(.footnote).foregroundStyle(.secondary)
                } else if !imThread && weg.isEmpty && begriff.isEmpty && !nurAktiv && quelle == nil && bereichAktuell {
                    Text("Tippe in einem Projektthread oben auf den Titel und wähle „Universum“.\nEinzelne Geräte, Räume und Dateien sind hier noch nicht verfügbar.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transition(.identity)
                }
                // Eine ausstehende Bestätigung entfernt nur die Inhalte.
                // Neue oder entzogene Rechte ersetzen auch den Bedienzustand.
                Bereichsrahmen(daten: bereiche, filter: .init(suche: begriff, nurAktiv: nurAktiv))
                    .id(quelle?.rechte)
                    .transition(.identity)
                if treffer.isEmpty {
                    if bereiche == nil && dienste.isEmpty && auftrag == nil {
                        suchLeerstand
                    }
                } else if alsListe {
                    zeile(mitte, aktiv)
                    ForEach(treffer) { punkt in zeile(punkt, aktiv) }
                } else {
                    karte(treffer, aktiv)
                }
                if let fokus = sichtbar, !alsListe, !treffer.isEmpty {
                    details(fokus, aktiv)
                } else if sichtbar == nil && !treffer.isEmpty {
                    Text("Punkt für Details auswählen").foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.bordered).padding()
        }
    }

    private func aufrufe(_ punkt: Punkt, _ alle: [Aufruf]) -> [Aufruf] {
        let ids = Set(punkt.alle.map(\.id))
        return alle.filter { ids.contains($0.ki) || ids.contains($0.werkzeug) }
    }

    // Die Liste hat zwei Arten von Zeilen. Lokale Treffer bleiben auf
    // ihrer Ebene, die übergreifende Suche gibt es nur in der Übersicht.
    private func listenEintrag(_ punkt: Punkt, weiter: Bool) -> Bool {
        guard vonStartseite, darstellung == .liste, aktuellWaehlbar(punkt),
              let ebene = wurzel.pfad(weg).last else { return false }
        if !weg.isEmpty && ebene.id == punkt.id {
            return !weiter && auswahl == punkt.id
        }
        guard let jetzt = ebene.kinder.first(where: { $0.id == punkt.id }),
              weiter == (weg.isEmpty && !jetzt.kinder.isEmpty) else { return false }
        return jetzt.passt(suchbegriff)
    }

    private func fundWaehlen(_ fund: Punkt.Fund) {
        guard vonStartseite, darstellung == .liste, weg.isEmpty else { return }
        let aktiv = anzeige.aktiv(um: .now, in: wurzel)
        let treffer = wurzel.funde(suchbegriff, nurAktiv: nurAktiv, aktiv: aktiv)
        guard let jetzt = treffer.first(where: { $0.ast.id == fund.ast.id && $0.id == fund.id }) else { return }
        waehlen(jetzt.ziel)
    }

    private func aktuellWaehlbar(_ punkt: Punkt) -> Bool {
        !vonStartseite || !nurAktiv || !aufrufe(punkt, anzeige.aktiv(um: .now, in: wurzel)).isEmpty
    }

    private func waehlen(_ punkt: Punkt) {
        guard aktuellWaehlbar(punkt) else { return }
        auswahl = auswahl == punkt.id ? nil : punkt.id
    }

    private func zeile(_ punkt: Punkt, _ aktiv: [Aufruf]) -> some View {
        let laeuft = !aufrufe(punkt, aktiv).isEmpty
        return VStack(alignment: .leading) {
            Button {
                waehlen(punkt)
            } label: {
                VStack(alignment: .leading) {
                    Label(punkt.name, systemImage: punkt.typ.symbol)
                    if punkt.typ == .gruppe { Text(punkt.zweck).font(.caption) }
                    if laeuft { Label("Aktiv", systemImage: "bolt.fill").foregroundStyle(.mint) }
                    if let zustand = punkt.zustand { Text(zustand).font(.caption) }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .accessibilityAddTraits(auswahl == punkt.id ? .isSelected : [])
            if auswahl == punkt.id { details(punkt, aktiv) }
        }
    }

    private struct BeispielKopie: View {
        let text: String
        @State private var quittung: UUID?

        var body: some View {
            Button {
                UIPasteboard.general.string = text
                quittung = UUID()
                UIAccessibility.post(notification: .announcement, argument: "Kopiert")
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: quittung == nil ? "doc.on.doc" : "checkmark")
                    if quittung != nil { Text("Kopiert").font(.caption) }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Beispiel kopieren")
            .task(id: quittung) {
                guard let aktuell = quittung else { return }
                do { try await ContinuousClock().sleep(for: .seconds(2)) }
                catch { return }
                if quittung == aktuell { quittung = nil }
            }
        }
    }

    private func details(_ punkt: Punkt, _ aktiv: [Aufruf], mitTitel: Bool = true) -> some View {
        let verbindungen = aufrufe(punkt, aktiv)
        return VStack(alignment: .leading, spacing: 9) {
            if mitTitel {
                HStack {
                    Text(punkt.name).font(.headline)
                    Spacer()
                    Button("Schließen") { auswahl = nil }
                }
            }
            if let hilfe = punkt.hilfe {
                VStack(alignment: .leading, spacing: 6) {
                    Text(hilfe.satz)
                    let layout = schrift.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    layout {
                        Text("Sag zum Beispiel: „\(hilfe.beispiel)“")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        BeispielKopie(text: hilfe.beispiel).id(punkt.id)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .contain)
            } else {
                Text(punkt.zweck)
            }
            if punkt.typ == .haus || punkt.id == "tool:projekte" {
                Text("Hier siehst du nur Aufrufe des Werkzeugs. Einzelne Geräte und Aufgaben brauchen eigene Nachweise.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let zustand = punkt.zustand { Text(zustand) }
            if let zuletzt = punkt.zuletzt {
                Text("Zuletzt genutzt am \(zuletzt.formatted(date: .abbreviated, time: .shortened))")
            }
            if punkt.typ == .ki { kontingent(punkt.id) }
            ForEach(verbindungen.indices, id: \.self) { i in
                let ruf = verbindungen[i]
                let quelle = wurzel.kinder.first { $0.id == ruf.ki }?.name ?? "KI"
                let ziel = wurzel.alle.first { $0.id == ruf.werkzeug }?.name ?? "Bereich"
                Text("\(quelle) → \(ziel) · \(ruf.art.rawValue) × \(ruf.anzahl)")
                    .foregroundStyle(.mint)
            }
            if !punkt.kinder.isEmpty && punkt.id != mitte.id && (!vonStartseite || darstellung != .karte) {
                Button("Hineinzoomen") {
                    withAnimation(animation) { wechseln(weg + [punkt.id]) }
                }
            }
            if punkt.einstellungen {
                Button("Einstellungen") { einstellungen() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, mitTitel ? 16 : 12)
        .padding(.vertical, mitTitel ? 16 : 4)
        .background(.white.opacity(mitTitel ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 18))
    }

    // Keine Kalenderuhr des iPhone, auch der Wecker ist monoton.
    @ViewBuilder private func kontingent(_ id: String) -> some View {
        if let stand = anzeige.kontingent(id, um: max(limitTakt, .now)) {
            Text(verbatim: stand.text).task(id: stand.wecken) {
                do { try await ContinuousClock().sleep(until: stand.wecken) }
                catch { return }
                guard !Task.isCancelled else { return }
                limitTakt = .now
            }
        }
    }

    private func karte(_ treffer: [Punkt], _ aktiv: [Aufruf]) -> some View {
        let anzahl = (treffer.count + 5) / 6
        let index = min(seite, anzahl - 1)
        let sichtbar = Self.kartenseite(treffer, index)
        let fokus = ([mitte] + sichtbar).first { $0.id == auswahl }
        let auszug = fokus.map { aufrufe($0, aktiv) } ?? aktiv
        return VStack {
            GeometryReader { geo in
                let d = min(geo.size.width, geo.size.height)
                let zentrum = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let plaetze = mitte.kinder.count <= 6 ? mitte.kinder : sichtbar
                let orte = positionen(plaetze, zentrum, d)
                let linien = verbindungen(sichtbar, orte, zentrum, auszug)
                ZStack {
                    Circle().stroke(.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [2, 6]))
                        .frame(width: d * 0.72, height: d * 0.72)
                    if !linien.isEmpty {
                        Licht(linien: linien, ruhig: ruhig)
                            .allowsHitTesting(false).accessibilityHidden(true)
                    }
                    // Auswahl filtert nur die Linien. Andere aktive Punkte bleiben aktiv.
                    knoten(mitte, aktiv: !aufrufe(mitte, aktiv).isEmpty, breite: d * 0.29)
                        .position(zentrum)
                    ForEach(sichtbar) { punkt in
                        knoten(punkt, aktiv: !aufrufe(punkt, aktiv).isEmpty, breite: d * 0.29)
                            .position(orte[punkt.id] ?? zentrum)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle()).simultaneousGesture(drehen)
            }
            .aspectRatio(1, contentMode: .fit).frame(maxWidth: 510)
            .id(mitte.id)
            if anzahl > 1 {
                HStack {
                    Button("Zurückblättern") { seite = index - 1; auswahl = nil }.disabled(index == 0)
                    Text("\(index + 1) / \(anzahl)")
                    Button("Weiter") { seite = index + 1; auswahl = nil }.disabled(index + 1 >= anzahl)
                }
            }
        }
    }

    private func positionen(_ punkte: [Punkt], _ z: CGPoint, _ d: CGFloat) -> [String: CGPoint] {
        var orte = [String: CGPoint]()
        for (i, p) in punkte.enumerated() {
            let a = winkel + drehung + 2 * .pi * Double(i) / Double(punkte.count)
            orte[p.id] = CGPoint(x: z.x + CGFloat(sin(a)) * d * 0.36,
                                  y: z.y - CGFloat(cos(a)) * d * 0.36)
        }
        return orte
    }

    private func knoten(_ punkt: Punkt, aktiv: Bool, breite: CGFloat) -> some View {
        let gross = punkt.typ == .ki || punkt.typ == .mitte
        let radius: CGFloat = gross ? 44 : 34
        return Button {
            waehlen(punkt)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: punkt.typ.symbol)
                    .font(gross ? .title2 : .body)
                    .frame(width: radius, height: radius)
                    .background(RadialGradient(colors: [punkt.farbe, punkt.farbe.opacity(0.25)],
                        center: .topLeading, startRadius: 1, endRadius: radius), in: Circle())
                    .overlay(Circle().stroke(auswahl == punkt.id ? .white : .clear, lineWidth: 2))
                    .shadow(color: aktiv ? .mint : .clear, radius: 8)
                    .overlay(alignment: .topTrailing) {
                        if aktiv { Image(systemName: "bolt.fill").font(.caption).foregroundStyle(.mint) }
                    }
                Text(punkt.name).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.8)
                    .padding(.horizontal, 3).background(.black.opacity(0.8), in: Capsule())
            }
            .frame(minWidth: breite, maxWidth: breite, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(punkt.name)
        .accessibilityValue(aktiv ? "Aktiv" : "")
    }

    private struct Linie {
        let start: CGPoint
        let ende: CGPoint
    }

    // Pro sichtbarem Paar eine Spur. Anzahl und Art bleiben in den Details getrennt.
    private func verbindungen(_ punkte: [Punkt], _ orte: [String: CGPoint], _ z: CGPoint,
                              _ aktiv: [Aufruf]) -> [Linie] {
        var linien = [Linie]()
        for ziel in punkte where ziel.typ != .ki {
            guard let ende = orte[ziel.id] else { continue }
            let quellen = Set(aufrufe(ziel, aktiv).map(\.ki))
            if !weg.isEmpty {
                if !quellen.isEmpty { linien.append(Linie(start: z, ende: ende)) }
            } else {
                var erreicht = false
                for ki in quellen.sorted() {
                    guard punkte.contains(where: { $0.id == ki }), let start = orte[ki] else { continue }
                    linien.append(Linie(start: start, ende: z))
                    erreicht = true
                }
                if erreicht { linien.append(Linie(start: z, ende: ende)) }
            }
        }
        return linien
    }

    private struct Licht: View {
        let linien: [Linie]
        let ruhig: Bool

        var body: some View {
            TimelineView(.animation(minimumInterval: 1.0 / 24, paused: ruhig)) { zeit in
                Canvas { kontext, _ in
                    let t = zeit.date.timeIntervalSinceReferenceDate / 1.5
                    for linie in linien {
                        let a = linie.start
                        let b = linie.ende
                        let winkel = atan2(b.y - a.y, b.x - a.x)
                        var spur = Path()
                        spur.move(to: a)
                        spur.addLine(to: b)
                        kontext.stroke(spur, with: .color(.mint.opacity(0.75)), lineWidth: 2)
                        let f: CGFloat = ruhig ? 0.5 : CGFloat(0.28 + 0.44 * (t - floor(t)))
                        let p = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
                        var pfeil = Path()
                        for delta in [-0.62, 0.62] as [CGFloat] {
                            pfeil.move(to: p)
                            pfeil.addLine(to: CGPoint(x: p.x - 8 * cos(winkel + delta),
                                                       y: p.y - 8 * sin(winkel + delta)))
                        }
                        kontext.stroke(pfeil, with: .color(.white), lineWidth: 2.5)
                    }
                }
            }
        }
    }
}

extension Universum {
    // Änderungen der Sicht müssen auch ohne neuen Chat oder Netzabruf wirken.
    final class Bereichszugang: ObservableObject {
        @Published private(set) var quelle: Bereichsquelle? = nil
        @MainActor func aktualisieren(_ neu: Bereichsquelle?) { quelle = neu }
    }

    struct Bereichsrahmen: View {
        let daten: Bereichstreffer?
        let filter: Seitenfilter
        @State private var bedienung = Bereichsbedienung()

        var body: some View {
            VStack(spacing: 0) {
                if let daten {
                    Bereichsliste(daten: daten, bedienung: $bedienung)
                        .transition(.identity)
                }
            }
            .onChange(of: filter) { _ in bedienung.seiten.removeAll() }
        }
    }

    // Ein getrennter Bereich, damit ein Projektstatus nie als KI-Verbindung erscheint.
    struct Bereichsliste: View {
        typealias Eintrag = Freigabe.Eintrag
        let daten: Bereichstreffer
        @Binding var bedienung: Bereichsbedienung
        @Environment(\.scenePhase) private var phase

        var body: some View {
            if phase == .active {
                inhalt.transition(.identity)
            }
        }

        private var inhalt: some View {
            VStack(alignment: .leading, spacing: 12) {
                if let geraete = daten.geraete {
                    bereich("Geräte", "lightbulb", geraete, .geraete)
                }
                if let gruppen = daten.gruppen {
                    bereich("Gruppen", "square.stack.3d.up", gruppen, .gruppen)
                }
                if let ordner = daten.ordner {
                    bereich("Ablage", "tray", ordner, .ablage)
                }
                if let projekte = daten.projekte {
                    bereich("Projekte", "folder", projekte, .projekte)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private static func aufgeklappt(_ ort: Abschnitt, in zustand: Binding<Bereichsbedienung>) -> Binding<Bool> {
            Binding(get: { zustand.wrappedValue[aufgeklappt: ort] },
                    set: { zustand.wrappedValue[aufgeklappt: ort] = $0 })
        }

        private func bereich(_ titel: String, _ symbol: String, _ liste: [Eintrag],
                             _ ort: Abschnitt) -> some View {
            let aktiv = liste.filter { $0.aktiv }.count
            return DisclosureGroup(isExpanded: Self.aufgeklappt(ort, in: $bedienung)) {
                if liste.isEmpty {
                    Text(daten.filter.nurAktiv ? "Keine belegte Aktivität" : "Keine freigegebenen Einträge")
                        .foregroundStyle(.secondary)
                } else if ort == .geraete {
                    raeume(liste)
                } else {
                    Seiten(liste: liste, filter: daten.filter, ort: ort, bedienung: $bedienung)
                }
            } label: {
                VStack(alignment: .leading) {
                    Label("\(titel) · \(liste.count)", systemImage: symbol).font(.headline)
                    if aktiv > 0 {
                        Label("\(aktiv) aktiv", systemImage: "bolt.fill").foregroundStyle(.mint)
                    }
                }
                .frame(minHeight: 44)
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 16))
        }

        private func raeume(_ liste: [Eintrag]) -> some View {
            let gruppen = Dictionary(grouping: liste, by: { $0.raum?.id })
            let namen = gruppen.values.compactMap { $0.first?.raum }.sorted {
                $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name
            }
            return VStack(alignment: .leading) {
                ForEach(namen, id: \.id) { name in
                    raum(name.name, gruppen[name.id] ?? [], .raum(name.id))
                }
                if let lose = gruppen[nil] { raum("Ohne Raum", lose, .raum(nil)) }
            }
        }

        private func raum(_ name: String, _ liste: [Eintrag], _ ort: Abschnitt) -> some View {
            DisclosureGroup(isExpanded: Self.aufgeklappt(ort, in: $bedienung)) {
                Seiten(liste: liste, filter: daten.filter, ort: ort, bedienung: $bedienung)
            } label: {
                Text("\(name) · \(liste.count)").frame(minHeight: 44)
            }
        }

        private struct Seiten: View {
            let liste: [Eintrag]
            let filter: Seitenfilter
            let ort: Abschnitt
            @Binding var bedienung: Bereichsbedienung

            private var wahl: Seitenwahl? {
                get { bedienung.seiten[ort] }
                nonmutating set { bedienung.seiten[ort] = newValue }
            }
            private let groesse = 12
            @Environment(\.scenePhase) private var phase

            var body: some View {
                if phase == .active {
                    inhalt.transition(.identity)
                }
            }

            @ViewBuilder private var inhalt: some View {
                let letzte = max(0, liste.count - 1) / groesse
                // Schon beim ersten Zeichnen mit neuem Filter Seite eins zeigen.
                let index = wahl?.index(fuer: filter, letzte: letzte) ?? 0
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(liste.dropFirst(index * groesse).prefix(groesse), id: \.id) { e in
                        Divider()
                        if e.art == .ordner, let dateien = e.dateien, !dateien.isEmpty {
                            DisclosureGroup(isExpanded: Bereichsliste.aufgeklappt(.ordner(e.id), in: $bedienung)) {
                                Unterliste(liste: dateien, filter: filter, ort: .ordner(e.id), bedienung: $bedienung)
                            } label: { zeile(e) }
                        } else if e.art == .projekt, let aufgaben = e.aufgaben {
                            DisclosureGroup(isExpanded: Bereichsliste.aufgeklappt(.projekt(e.id), in: $bedienung)) {
                                if aufgaben.isEmpty {
                                    Text("Keine angezeigten Aufgaben").foregroundStyle(.secondary)
                                } else {
                                    Unterliste(liste: aufgaben, filter: filter, ort: .projekt(e.id),
                                             bedienung: $bedienung)
                                }
                            } label: { zeile(e) }
                        } else {
                            zeile(e)
                        }
                    }
                    if letzte > 0 {
                        HStack {
                            Button("Zurück") { wahl = Seitenwahl(filter: filter, seite: index - 1) }.disabled(index == 0)
                            Spacer()
                            Text("\(index + 1) / \(letzte + 1)").monospacedDigit()
                            Spacer()
                            Button("Weiter") { wahl = Seitenwahl(filter: filter, seite: index + 1) }.disabled(index == letzte)
                        }
                    }
                }
                .onAppear { begrenzen(letzte) }
                .onChange(of: letzte) { begrenzen($0) }
            }

            private func begrenzen(_ ende: Int) {
                if let alt = wahl, alt.filter == filter, alt.seite > ende {
                    wahl = Seitenwahl(filter: filter, seite: ende)
                }
            }

            // Eigene Ansicht unterbricht die rekursive Typableitung der Seiten.
            private struct Unterliste: View {
                let liste: [Eintrag]
                let filter: Seitenfilter
                let ort: Abschnitt
                @Binding var bedienung: Bereichsbedienung
                var body: some View {
                    Seiten(liste: liste, filter: filter, ort: ort, bedienung: $bedienung)
                }
            }

            private func zeile(_ e: Eintrag) -> some View {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: e.name)
                    if let zustand = e.zustand {
                        Label(zustand.rawValue, systemImage: zustand == .offline ? "wifi.slash" :
                              (zustand == .an ? "power.circle.fill" : "power.circle"))
                            .foregroundStyle(.secondary)
                    }
                    if e.aktiv {
                        Label(e.koordinator ? "Koordinator aktiv" : "Aktiv", systemImage: "bolt.fill")
                            .foregroundStyle(.mint)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

#if DEBUG
private struct UniversumLadeVorschau: PreviewProvider {
    static var previews: some View {
        Group {
            Universum.Ladeansicht(sitzung: UUID(), laedt: true, erlaubt: true, ruhig: false,
                rueckweg: "Zum Thread", uebersicht: {}, zurKugel: nil, erneut: {})
            Universum.Ladeansicht(sitzung: UUID(), laedt: false, erlaubt: true, ruhig: true,
                rueckweg: "Zur Startseite", uebersicht: {}, zurKugel: nil, erneut: {})
                .environment(\.dynamicTypeSize, .accessibility5)
            Universum.Ladeansicht(sitzung: UUID(), laedt: false, erlaubt: false, ruhig: true,
                rueckweg: "Übersicht", uebersicht: {}, zurKugel: {}, erneut: {})
                .environment(\.dynamicTypeSize, .accessibility3)
        }
        .background(Color.black).foregroundStyle(.white)
        .previewLayout(.fixed(width: 320, height: 568))
    }
}

// Isolierte Vorschau ohne Startseite, Netzabruf oder Bedienung von Geräten.
private struct UniversumBereicheVorschau: PreviewProvider {
    typealias Daten = Universum.Freigabe
    static var previews: some View {
        let raum = Daten.Raum(id: "r", name: "Leseraum")
        let gruppen = (0..<1000).map { i in
            Daten.Eintrag(id: "g\(i)", name: "Gruppe \(i + 1)", art: .gruppe)
        }
        let haus: [Daten.Eintrag] = [
            // Dieselbe Kennung wie die erste Gruppe, aber ein eigenes Gerät.
            .init(id: "g0", name: "Licht", art: .geraet, zustand: .an, raum: raum),
            .init(id: "b", name: "Steckdose", art: .geraet, zustand: .aus, aktiv: true),
            .init(id: "c", name: "Ordner/Datei", art: .geraet, aktiv: true)
        ]
        let leitung = Daten.Projekt.Leitung(marken: .init(laeuft: true))
        let projekte: [Daten.Projekt] = [
            .init(id: "p", name: "Ausflug", koord: leitung, threads: []),
            .init(id: "q", name: "Garten", koord: nil, threads: [
                .init(id: "t", titel: "Einkauf", marken: .init(laeuft: true))
            ])
        ]
        let sicht = Universum.BereichsSicht(empfang: .init(zeit: .now), rechte: UUID())
        let voll = Daten(sicht: sicht, bestaetigtAm: .now, jetzt: 1,
                         laufendeKoordinatoren: ["p"], haus: haus + gruppen, projekte: projekte,
                         laufendeAufgaben: ["q": ["t"]],
                         ablage: [.init(id: "p", name: "Reise", dateien: [.init(id: "t", name: "Packliste")])])
        return Group {
            ScrollView { Universum.Bereichsrahmen(daten: .init(voll, suche: "", nurAktiv: false), filter: .init(suche: "", nurAktiv: false)) }
            ScrollView { Universum.Bereichsrahmen(daten: .init(voll, suche: "", nurAktiv: true), filter: .init(suche: "", nurAktiv: true)) }
                .environment(\.dynamicTypeSize, .accessibility2)
            Universum.Bereichsrahmen(daten: .init(voll, suche: "Einkauf", nurAktiv: true), filter: .init(suche: "Einkauf", nurAktiv: true))
        }
        .padding().preferredColorScheme(.dark)
        .previewLayout(.fixed(width: 320, height: 568))
    }
}
#endif
