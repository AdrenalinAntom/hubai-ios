import Foundation

/// Nur Verweise und Status aus derselben Projektantwort. Kein Gesprächsverlauf.
struct BereichsListe {
    struct Ziel: Identifiable {
        let id, titel, ort: String
        let zeit: Double
        let marken: Marken
        let istKoordinator: Bool

        var zeitFreigegeben = false

        var herkunft: String {
            [ort, wann].filter { !$0.isEmpty }.joined(separator: " · ")
        }

        var wann: String {
            guard zeit > 0 else { return "" }
            let datum = Date(timeIntervalSince1970: zeit / 1000)
            return datum.formatted(date: Calendar.current.isDateInToday(datum) ? .omitted : .abbreviated, time: .shortened)
        }
    }
    struct Bereich: Identifiable {
        let id, name: String
        let marken: Marken
        let koordinator: Ziel
        let threads: [Ziel]
        let zeit: Double
    }
    let pid: String
    let unvollstaendig, lokalDefekt: Bool
    let haupt: (id: String, name: String)?
    let bereiche: [Bereich]
    private let verweise: Set<String>
    let hauptBekannt: Bool
    let hauptMarken: Marken
    var aktiv: Bool { aktivBis > 0 || bereiche.first?.marken.laeuft == true }
    // Ein Verlauf über alle Bereiche. Die vollständige Ziel-ID enthält
    // das Projekt, auch wenn zwei Threads dieselbe lokale ID haben.
    let verlauf: [Ziel]
    private let quelle: [Ziel]

    private let position: [String: Int]
    private let aktivBis: Int
    private let hinweise: [Int]

    func anzahl(_ angefordert: Int) -> Int { max(angefordert, aktivBis) }

    static func auswahl<T>(_ liste: [T], bis: Int, index: Int?) -> [T] {
        var seite = Array(liste.prefix(bis))
        if let index, index >= bis, liste.indices.contains(index) { seite.append(liste[index]) }
        return seite
    }
    func seite(bis: Int, aktuell: String) -> [Ziel] {
        Self.auswahl(verlauf, bis: anzahl(bis), index: position[aktuell])
    }
    func verdeckt(ab: Int, aktuell: String = "") -> [Ziel] {
        // Höchstens fünf Direktziele und ein Beleg für weitere Hinweise.
        var unten = 0, oben = hinweise.count
        while unten < oben {
            let mitte = (unten + oben) / 2
            if hinweise[mitte] < ab { unten = mitte + 1 } else { oben = mitte }
        }
        return hinweise.dropFirst(unten).prefix(7).filter { $0 != position[aktuell] }.prefix(6).map { verlauf[$0] }
    }
    func vollstaendig(_ pid: String, bis: Int, aktuell: String = "") -> Bool {
        let direkt = "projekt:" + pid + "/"
        // listeGesehen betrifft nur Neu und Fehler des direkten Projekts.
        // Offene Fragen bleiben davon unabhängig bis zur Antwort bestehen.
        let grenze = anzahl(bis)
        return !hinweise.contains { i in
            guard i >= grenze else { return false }
            let z = verlauf[i]
            return z.id != aktuell && z.id.hasPrefix(direkt) && (z.marken.neu > 0 || z.marken.fehler > 0)
        }
    }

    static func neuere(_ a: Ziel, _ b: Ziel) -> Bool {
        if a.marken.laeuft != b.marken.laeuft { return a.marken.laeuft }
        if a.zeit != b.zeit { return a.zeit > b.zeit }
        return a.id < b.id
    }

    init?(_ j: [String: Any], pid: String, vorher: BereichsListe? = nil, teilantwort: Bool = false, gesamt: BereichsListe? = nil, nurQuelle: Bool = false) {
        guard j["id"] as? String == pid, let roheKinder = j["bereiche"] as? [Any] else { return nil }
        let kinder = roheKinder.compactMap { $0 as? [String: Any] }
        func zeit(_ x: [String: Any]) -> Double {
            guard let t = x["zeit"] as? Double, t.isFinite, t > 0, t < 32_503_680_000_000 else { return 0 }
            return t
        }
        func projekt(_ x: [String: Any]) -> (id: String, name: String)? {
            guard let id = x["id"] as? String, id != pid, id != "neu", ChatOrt("projekt:" + id).koordinator,
                  let name = x["name"] as? String, !name.isEmpty else { return nil }
            return (id, name)
        }
        var defekt = teilantwort || kinder.count != roheKinder.count
        func zeilen(_ x: [String: Any], _ id: String, _ name: String) -> [Ziel] {
            var gesehen = Set<String>()
            guard let liste = x["threads"] as? [Any] else { defekt = true; return [] }
            return liste.compactMap { roh -> Ziel? in
                guard let t = roh as? [String: Any] else { defekt = true; return nil }
                guard let tid = t["id"] as? String, tid != "neu",
                      ChatOrt("projekt:" + id + "/" + tid).tid == tid, gesehen.insert(tid).inserted else { defekt = true; return nil }
                return Ziel(id: "projekt:" + id + "/" + tid, titel: t["titel"] as? String ?? "Thread",
                            ort: name, zeit: zeit(t), marken: Marken(t["marken"]), istKoordinator: false,
                            zeitFreigegeben: (t["zeit"] as? Double) == zeit(t) && (t["zeit"] as? NSNumber)?.objCType.pointee != 99)
            }
        }
        self.pid = pid
        haupt = (j["hauptprojekt"] as? [String: Any]).flatMap(projekt)
        let direkt = zeilen(j, pid, j["name"] as? String ?? "Projekt")
        if (j["hauptprojekt"] != nil && !(j["hauptprojekt"] is NSNull) && haupt == nil) || (haupt != nil && !kinder.isEmpty) { defekt = true }
        lokalDefekt = defekt
        var gruppen: [Bereich] = []
        var bekannt = Set<String>()
        var verweis = Set<String>()
        for x in kinder where haupt == nil {
            guard let p = projekt(x), bekannt.insert(p.id).inserted else { defekt = true; continue }
            if x.count == 3, (x["threads"] as? [Any])?.isEmpty == true { verweis.insert(p.id) }
            let k = x["koord"] as? [String: Any] ?? [:]
            let koord = Ziel(id: "projekt:" + p.id, titel: p.name, ort: "Bereichskoordinator",
                             zeit: zeit(k), marken: Marken(k["marken"]), istKoordinator: true)
            let threads = zeilen(x, p.id, p.name)
            var marken = Marken(x["marken"])
            marken.laeuft = marken.laeuft || koord.marken.laeuft || threads.contains { $0.marken.laeuft }
            let stand = max(zeit(x), koord.zeit, threads.map { $0.zeit }.max() ?? 0)
            gruppen.append(Bereich(id: p.id, name: p.name, marken: marken,
                                    koordinator: koord, threads: threads, zeit: stand))
        }
        // Vom Hauptprojekt nur die ausdrücklich für Bereiche sichtbaren
        // Zeilen. Ohne bestätigte Rückverknüpfung keine Geschwister anzeigen.
        verweise = verweis
        var eltern: [Ziel] = []
        if let gesamt, let oben = haupt, roheKinder.isEmpty, gesamt.pid == oben.id,
           gesamt.hauptBekannt, !gesamt.unvollstaendig, gesamt.haupt == nil,
           gesamt.verweise == [pid],
           gesamt.bereiche.allSatisfy({ $0.threads.allSatisfy { $0.zeitFreigegeben } }) {
            gruppen = gesamt.bereiche.filter { $0.id != pid }
            eltern = gesamt.verlauf.filter { $0.id.hasPrefix("projekt:" + oben.id + "/") && $0.zeitFreigegeben }
            defekt = defekt || gesamt.unvollstaendig
            hauptBekannt = true
            hauptMarken = gesamt.hauptMarken
        } else {
            // Alte Server bestätigen den direkten Elternverweis, liefern
            // aber noch keine Geschwister. Kein Widerspruch ohne Verbund.
            hauptBekannt = gesamt == nil && j["verbund"] == nil &&
                (j["hauptprojekt"] == nil || j["hauptprojekt"] is NSNull || (haupt != nil && roheKinder.isEmpty))
            if !hauptBekannt { defekt = true; gruppen.removeAll() }
            hauptMarken = haupt == nil ? Marken((j["koord"] as? [String:Any])?["marken"]) : Marken(nil)
        }
        unvollstaendig = defekt
        // Im Zusatzobjekt nur die Rohgruppen und die direkten Ziele
        // verwenden. Erst die gemeinsame Ansicht sortiert und indiziert.
        if nurQuelle {
            bereiche = gruppen
            verlauf = direkt
            quelle = []
            position = [:]
            aktivBis = 0
            hinweise = []
            return
        }
        bereiche = gruppen.sorted { a,b in
            if a.marken.laeuft != b.marken.laeuft { return a.marken.laeuft }
            return a.zeit > b.zeit
        }
        let alle = direkt + eltern + gruppen.flatMap { $0.threads }
        quelle = alle
        // Häufige Aktualisierungen ändern meist nur einzelne Fortschrittswerte.
        // Reihenfolge wiederverwenden, Inhalte immer aus der neuen Antwort.
        if let vorher, alle.elementsEqual(vorher.quelle, by: {
            $0.id == $1.id && $0.zeit == $1.zeit && $0.marken.laeuft == $1.marken.laeuft
        }) {
            let aktuell = Dictionary(alle.map { ($0.id, $0) }, uniquingKeysWith: { erster, _ in erster })
            verlauf = vorher.verlauf.compactMap { aktuell[$0.id] }
        } else {
            verlauf = alle.sorted(by: Self.neuere)
        }
        let liste = verlauf
        aktivBis = liste.prefix(while: { $0.marken.laeuft }).count
        position = Dictionary(liste.enumerated().lazy.map { ($0.element.id, $0.offset) }, uniquingKeysWith: max)
        hinweise = liste.indices.filter { liste[$0].marken.eine != nil }
    }
}

#if canImport(SwiftUI)
import SwiftUI

struct Hauptziel: View {
    let liste: BereichsListe?
    let pid, name: String
    let aktuell: String
    let stil: ChatStil
    let waehlen: (String, String) -> Void
    let schliessen: () -> Void

    var body: some View {
        let id = "projekt:" + (liste?.haupt?.id ?? pid)
        let hier = liste != nil && aktuell == id
        let titel = liste?.haupt?.name ?? (name.isEmpty ? "Projekt" : name)
        let signal = liste?.hauptMarken ?? Marken()
        Button {
            guard let liste else { return }
            if aktuell == id { schliessen() } else { waehlen(id, liste.haupt?.name ?? name) }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "bubble.left.and.bubble.right.fill")
                    .font(.body).foregroundColor(stil.akzent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: titel)
                        .font(.headline).foregroundColor(stil.text).lineLimit(1)
                    Text("Koordinator").font(.caption).foregroundColor(stil.leise).lineLimit(1).minimumScaleFactor(0.8)
                    if let p = signal.prozent { DuennerBalken(prozent: p, stil: stil).frame(maxWidth: 160).padding(.top, 3) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if signal.laeuft { PulsKugel(wenigBewegung: stil.wenigBewegung) }
                MarkenZahl(marken: signal, stil: stil)
            }
            .padding(.horizontal, 8).padding(.vertical, 4).frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous).fill(hier ? stil.fl2 : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(liste == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: titel + ", Koordinator"))
        .accessibilityValue(signal.gesprochen)
        .accessibilityAddTraits(hier ? [.isButton, .isHeader, .isSelected] : [.isButton, .isHeader])
        .accessibilityHint(Text(hier ? "Seitenleiste schließen" : "Projektchat öffnen"))
    }
}
#endif
