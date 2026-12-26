import Foundation

/// Nur Verweise und Status aus derselben Projektantwort. Kein Gesprächsverlauf.
struct BereichsListe {
    struct Ziel: Identifiable {
        let id, titel, ort: String
        let zeit: Double
        let marken: Marken
        let istKoordinator: Bool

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
    let haupt: (id: String, name: String)?
    let bereiche: [Bereich]
    let aktiv: [Ziel]
    let zuletzt: [Ziel]

    static func neuere(_ a: Ziel, _ b: Ziel) -> Bool {
        if a.marken.laeuft != b.marken.laeuft { return a.marken.laeuft }
        if a.zeit != b.zeit { return a.zeit > b.zeit }
        return a.id < b.id
    }

    init?(_ j: [String: Any], pid: String) {
        guard j["id"] as? String == pid, let kinder = j["bereiche"] as? [[String: Any]] else { return nil }
        func zeit(_ x: [String: Any]) -> Double {
            guard let t = x["zeit"] as? Double, t.isFinite, t > 0, t < 32_503_680_000_000 else { return 0 }
            return t
        }
        func projekt(_ x: [String: Any]) -> (id: String, name: String)? {
            guard let id = x["id"] as? String, id != pid, id != "neu", ChatOrt("projekt:" + id).koordinator,
                  let name = x["name"] as? String, !name.isEmpty else { return nil }
            return (id, name)
        }
        func zeilen(_ x: [String: Any], _ id: String, _ name: String) -> [Ziel] {
            var gesehen = Set<String>()
            return (x["threads"] as? [[String: Any]] ?? []).compactMap { t -> Ziel? in
                guard let tid = t["id"] as? String, tid != "neu",
                      ChatOrt("projekt:" + id + "/" + tid).tid == tid, gesehen.insert(tid).inserted else { return nil }
                return Ziel(id: "projekt:" + id + "/" + tid, titel: t["titel"] as? String ?? "Thread",
                            ort: name, zeit: zeit(t), marken: Marken(t["marken"]), istKoordinator: false)
            }
        }
        haupt = (j["hauptprojekt"] as? [String: Any]).flatMap(projekt)
        var alle = zeilen(j, pid, j["name"] as? String ?? "Projekt")
        var gruppen: [Bereich] = []
        var bekannt = Set<String>()
        for x in kinder where haupt == nil {
            guard let p = projekt(x), bekannt.insert(p.id).inserted else { continue }
            let k = x["koord"] as? [String: Any] ?? [:]
            let koord = Ziel(id: "projekt:" + p.id, titel: p.name, ort: "Bereichskoordinator",
                             zeit: zeit(k), marken: Marken(k["marken"]), istKoordinator: true)
            let threads = zeilen(x, p.id, p.name).sorted(by: Self.neuere)
            gruppen.append(Bereich(id: p.id, name: p.name, marken: Marken(x["marken"]),
                                    koordinator: koord, threads: threads, zeit: zeit(x)))
            alle.append(koord)
            alle += threads
        }
        bereiche = gruppen.sorted { a,b in
            if a.marken.laeuft != b.marken.laeuft { return a.marken.laeuft }
            return a.zeit == b.zeit ? a.id < b.id : a.zeit > b.zeit
        }
        aktiv = alle.filter { $0.marken.laeuft }.sorted(by: Self.neuere)
        zuletzt = alle.filter { !$0.marken.laeuft && $0.zeit > 0 }.sorted(by: Self.neuere)
    }
}

#if canImport(SwiftUI)
import SwiftUI

struct Hauptziel: View {
    let liste: BereichsListe
    let pid, name: String
    let marken: Marken
    let aktuell: String
    let stil: ChatStil
    let waehlen: (String, String) -> Void
    let schliessen, nachOben: () -> Void

    var body: some View {
        let id = "projekt:" + (liste.haupt?.id ?? pid)
        let anzahl = liste.aktiv.count + (marken.laeuft ? 1 : 0)
        HStack(spacing: 0) {
            ListenZeile(titel: "Hauptkoordinator", marken: liste.haupt == nil ? marken : Marken(),
                        stil: stil, hier: aktuell == id, fund: liste.haupt?.name) {
                if aktuell == id { schliessen() } else { waehlen(id, liste.haupt?.name ?? name) }
            }
            Button(action: nachOben) {
                HStack(spacing: 4) {
                    if anzahl > 0 { Text(String(anzahl)).monospacedDigit() }
                    Image(systemName: "arrow.up.to.line")
                }.font(.subheadline.weight(.semibold)).foregroundColor(stil.akzent)
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Zur aktuellen Arbeit")
            .accessibilityValue(Text(verbatim: String(anzahl) + " aktiv"))
        }.padding(.horizontal, 8)
    }
}

struct BereichsZeilen: View {
    let liste: BereichsListe
    let aktuell: String
    let stil: ChatStil
    let waehlen: (String, String) -> Void
    @State private var offen = Set<String>()
    @State private var letzteAnzahl = 2
    @State private var sichtbar: [String: Int] = [:]

    private func titel(_ name: String) -> some View {
        Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundColor(stil.leise)
            .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 3).accessibilityAddTraits(.isHeader)
    }

    private func ziel(_ z: BereichsListe.Ziel, innen: Bool = false) -> some View {
        let beschriftung = innen && z.istKoordinator ? "Bereichskoordinator" : z.titel
        let ort = innen ? "" : z.ort
        let hinweis = [z.marken.laeuft ? "Aktiv" : z.wann, ort].filter { !$0.isEmpty }.joined(separator: " · ")
        return ListenZeile(titel: beschriftung, marken: z.marken, stil: stil, hier: z.id == aktuell, fund: hinweis) {
            waehlen(z.id, z.titel)
        }.accessibilityHint("Gespräch öffnen")
    }

    private func gruppe(_ b: BereichsListe.Bereich) -> some View {
        let auf = offen.contains(b.id)
        return Button {
            if auf { offen.remove(b.id) } else { offen.insert(b.id) }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: auf ? "folder.fill" : "folder").foregroundColor(stil.akzent)
                Text(verbatim: b.name).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                    .foregroundColor(stil.text).frame(maxWidth: .infinity, alignment: .leading)
                if b.marken.laeuft { PulsKugel(wenigBewegung: stil.wenigBewegung) }
                MarkenZahl(marken: b.marken, stil: stil)
                Image(systemName: auf ? "chevron.down" : "chevron.right").font(.caption.weight(.bold)).foregroundColor(stil.leise)
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: b.name))
        .accessibilityValue(Text(verbatim: [auf ? "Geöffnet" : "Geschlossen", b.marken.gesprochen].filter { !$0.isEmpty }.joined(separator: ", ")))
    }

    var body: some View {
        if !liste.aktiv.isEmpty {
            titel("Läuft gerade")
            ForEach(liste.aktiv) { z in ziel(z) }
        }
        if !liste.zuletzt.isEmpty {
            titel("Zuletzt")
            ForEach(Array(liste.zuletzt.prefix(letzteAnzahl))) { z in ziel(z) }
            HStack {
                if liste.zuletzt.count > letzteAnzahl {
                    Button("Weitere anzeigen") { letzteAnzahl += 10 }.frame(minHeight: 44)
                }
                if letzteAnzahl > 2 {
                    Button("Weniger") { letzteAnzahl = 2 }.frame(minHeight: 44)
                }
            }.font(.footnote.weight(.medium)).foregroundColor(stil.akzent).padding(.horizontal, 14)
        }
        if !liste.bereiche.isEmpty {
            titel("Bereiche")
            ForEach(liste.bereiche) { b in
                gruppe(b)
                if offen.contains(b.id) {
                    let anzahl = sichtbar[b.id] ?? 5
                    ziel(b.koordinator, innen: true).padding(.leading, 14)
                    ForEach(Array(b.threads.prefix(anzahl))) { t in ziel(t, innen: true).padding(.leading, 14) }
                    if b.threads.count > anzahl {
                        Button("Weitere Threads anzeigen") { sichtbar[b.id] = anzahl + 20 }
                            .font(.footnote.weight(.medium)).foregroundColor(stil.akzent)
                            .padding(.horizontal, 28).frame(minHeight: 44)
                            .accessibilityHint(Text(verbatim: b.name))
                    }
                }
            }
        }
    }
}
#endif
