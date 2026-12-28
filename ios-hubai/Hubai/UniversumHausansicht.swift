import Foundation

extension Universum {
    // Bereits bestätigter Anzeigeumfang aus derselben Antwort wie Freigabe.
    // Die aufrufende Stelle liefert ihn einschließlich der Einzelrechte.
    struct Hausansicht {
        enum Ziel: Hashable {
            case geraet(String)
            case gruppe(String)
        }

        let sicht: BereichsSicht
        let jetzt: Int64
        let bestaetigtAm: ContinuousClock.Instant
        let sichtbar: Set<Ziel>
        // Nur ausdrücklich bestätigte Paare Ziel → Raumkennung.
        let raumJeZiel: [Ziel: String]
        let mitZustand: Set<Ziel>
        // Nur aktuell belegte, für die Anzeige erlaubte Einzelaufrufe.
        let laufend: Set<Ziel>

        enum Recht: Hashable {
            case name(Ziel), raum(Ziel, String), zustand(Ziel), aktivitaet(Ziel)
        }

        // Nur bestätigte absolute Enden aus genau dieser Sicht. Fehlende
        // Schlüssel sperren das jeweilige Feld. Keine Frist ersetzt ein Recht.
        let bestaetigteEnden: [Recht: ContinuousClock.Instant]

        fileprivate func zeile(_ wert: Freigabe.Eintrag, um zeit: ContinuousClock.Instant) -> Freigabe.Eintrag? {
            func gilt(_ recht: Recht) -> Bool {
                guard let ende = bestaetigteEnden[recht] else { return false }
                return zeit < ende
            }
            guard !wert.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let ziel: Ziel
            switch wert.art {
            case .geraet: ziel = .geraet(wert.id)
            case .gruppe: ziel = .gruppe(wert.id)
            default: return nil
            }
            guard sichtbar.contains(ziel), gilt(.name(ziel)) else { return nil }

            var zeile = Freigabe.Eintrag(id: wert.id, name: wert.name, art: wert.art)
            if let raum = wert.raum, raumJeZiel[ziel] == raum.id, gilt(.raum(ziel, raum.id)) {
                zeile.raum = raum
            }
            if mitZustand.contains(ziel), gilt(.zustand(ziel)) { zeile.zustand = wert.zustand }
            zeile.aktiv = wert.aktiv && laufend.contains(ziel) && gilt(.aktivitaet(ziel))
            return zeile
        }
    }
}

extension Universum.Freigabe {
    // Keinen einmal gefilterten Hausbestand als langlebige Freigabe herausgeben.
    func mitHausansicht(_ hausSicht: Universum.Hausansicht?) -> Universum.Hausstand {
        var bestaetigt: Universum.Hausansicht?
        var zeilen: [Eintrag]?
        if let hausSicht, hausSicht.sicht == sicht, hausSicht.jetzt == jetzt,
           hausSicht.bestaetigtAm == bestaetigtAm, let haus {
            // Der Ablauf darf einen Konflikt nicht nachträglich auflösen.
            // Nur die beim Bestätigen eindeutigen Zeilen können später bleiben.
            let erlaubt = haus.compactMap { hausSicht.zeile($0, um: bestaetigtAm) }
            let geraete = Self.auswahl(erlaubt, art: .geraet, nurAktiv: false, suche: "")
            let gruppen = Self.auswahl(erlaubt, art: .gruppe, nurAktiv: false, suche: "")
            zeilen = geraete + gruppen
            bestaetigt = hausSicht
        }
        return .init(daten: mitZeilen(zeilen), haus: bestaetigt)
    }

    fileprivate func mitZeilen(_ zeilen: [Eintrag]?) -> Self {
        Self(sicht: sicht, bestaetigtAm: bestaetigtAm, jetzt: jetzt,
             laufendeKoordinatoren: laufendeKoordinatoren, haus: zeilen,
             projekte: projekte, laufendeAufgaben: laufendeAufgaben, ablage: ablage)
    }
}

extension Universum {
    struct Hausstand {
        fileprivate let daten: Freigabe
        fileprivate let haus: Hausansicht?

        // Eine feste Uhrzeit für die gesamte Projektion und den nächsten
        // Weckpunkt. Anzeige.frist kommt vom Versand, nicht vom Empfang.
        func anzeigen(in anzeige: Anzeige, sicht: BereichsSicht?, offen: Bool,
                      filter: Seitenfilter, um zeit: ContinuousClock.Instant)
            -> (treffer: Bereichstreffer?, wecken: ContinuousClock.Instant?) {
            guard offen, daten.gilt(sicht: sicht, anzeige: anzeige, um: zeit),
                  let grenze = anzeige.frist else { return (nil, nil) }

            var zeilen: [Freigabe.Eintrag]?
            var wecken = grenze
            if let haus, let bestand = daten.haus {
                let erlaubt = bestand.compactMap { haus.zeile($0, um: zeit) }
                if !erlaubt.isEmpty {
                    zeilen = erlaubt
                    for ende in haus.bestaetigteEnden.values where zeit < ende {
                        wecken = min(wecken, ende)
                    }
                }
            }
            let jetzt = daten.mitZeilen(zeilen)
            let treffer = Bereichstreffer.aktuell(aktiv: offen, freigabe: jetzt,
                bereichsSicht: sicht, anzeige: anzeige, um: zeit,
                suche: filter.suche, nurAktiv: filter.nurAktiv)
            return (treffer, treffer == nil ? nil : wecken)
        }
    }

    struct Hausquelle {
        let rechte: UUID
        let stand: @MainActor (BereichsSicht, Int64) -> (Freigabe, Hausansicht?)?

        @MainActor func bestaetigt(_ sicht: BereichsSicht, in anzeige: Anzeige) -> Hausstand? {
            guard !Task.isCancelled, sicht.rechte == rechte, sicht.empfang == anzeige.empfang,
                  let jetzt = anzeige.stand?.jetzt, let (daten, haus) = stand(sicht, jetzt),
                  daten.gilt(sicht: sicht, anzeige: anzeige, um: .now) else { return nil }
            return daten.mitHausansicht(haus)
        }
    }
}

extension Universum.Bereichsquelle {
    // Nur lokales Nachschlagen. Eine alte Antwort nie auf die neue Sicht umstempeln.
    static func ausAnzeige(
        rechte: UUID,
        stand: @escaping @MainActor (Universum.BereichsSicht, Int64) ->
            (Universum.Freigabe, Universum.Hausansicht?)?
    ) -> Universum.Hausquelle {
        .init(rechte: rechte, stand: stand)
    }
}

#if canImport(SwiftUI)
import SwiftUI

extension Universum {
    // Beim Anschluss den Stand behalten, niemals die Treffer der letzten Anzeige.
    struct Hausrahmen: View {
        let stand: Hausstand?
        let anzeige: Anzeige
        let sicht: BereichsSicht?
        let offen: Bool
        let filter: Seitenfilter
        @Environment(\.scenePhase) private var phase
        @State private var geweckt: ContinuousClock.Instant? = nil

        var body: some View {
            let zeit = max(ContinuousClock.now, geweckt ?? .now)
            let ausgabe = stand?.anzeigen(in: anzeige, sicht: sicht,
                offen: offen && phase == .active, filter: filter, um: zeit)
            let ende = ausgabe?.wecken
            Bereichsrahmen(daten: ausgabe?.treffer, filter: filter)
                .id(sicht?.rechte)
                .transaction {
                    $0.disablesAnimations = true
                    $0.animation = nil
                }
                .task(id: ende) {
                    guard let ende else { return }
                    do { try await ContinuousClock().sleep(until: ende) }
                    catch { return }
                    guard !Task.isCancelled else { return }
                    geweckt = ende
                }
        }
    }
}
#endif
