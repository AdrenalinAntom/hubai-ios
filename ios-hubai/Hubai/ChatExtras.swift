// Seitenleiste mit allen Chats (Entwurf H3) und Sprachmodus (Entwurf H4) für den nativen Hubai-Chat.
// Antonius 03.12.: „direkt in den neuen Chat … und die ganzen anderen Chats da hat, so wie hier bei Claude“
// und „das Vorlesen … wenn ich jetzt hier bei Claude ein Audio mache, finde ich super“.
import UIKit
import SwiftUI
import Combine

// MARK: - Seitenleiste (H3)

struct ChatEintrag: Identifiable, Equatable {
    let id: String
    let titel: String
    let zeit: Date
    let projekt: String?
    let projektInfo: ProjektInfo?
    let angeheftet: Bool
    let treffer: String?
    var ki: String? = nil
}

/// Checklisten gehören zum Thread, nicht zum gesamten Projekt oder zum Werkzeugprotokoll.
enum LaufStand: Equatable {
    case aktiv, abruf, freigabe
    case checkliste(Int, Int)

    var wartend: Bool { self == .abruf || self == .freigabe }

    init(_ x: [String: Any], ziel: [String: Any]) {
        func flag(_ wert: Any?) -> Bool? {
            guard let n = wert as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        func zahl(_ wert: Any?) -> Int? {
            guard let n = wert as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
                  let i = n as? Int, i <= 9_007_199_254_740_991 else { return nil }
            return i
        }
        let abruf = flag(x["abrufWartet"])
        let freigabe = flag(x["wartet"])
        if abruf == true { self = .abruf; return }
        if freigabe == true { self = .freigabe; return }
        guard x["art"] as? String == "projekt", ziel["b"] as? String == "projekte",
              abruf == false, freigabe == false, x["privat"] == nil || flag(x["privat"]) == false,
              let pid = ziel["pid"] as? String, !pid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let tid = ziel["tid"] as? String, !tid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              x["pid"] == nil || x["pid"] as? String == pid,
              x["tid"] == nil || x["tid"] as? String == tid,
              x["projektInfo"] == nil || (x["projektInfo"] as? [String: Any])?["id"] as? String == pid,
              let stand = x["checkstand"] as? [String: Any],
              let fertig = zahl(stand["fertig"]), let alle = zahl(stand["alle"]),
              alle > 0, fertig >= 0, fertig <= alle else { self = .aktiv; return }
        self = .checkliste(fertig, alle)
    }
}

/// Ein laufender Lauf aus dem gemeinsamen Strom (/z/live): Chat, Projekt oder Zeitplan (Entwurf U2 „Läuft gerade“)
struct LaufKurz: Identifiable, Equatable {
    let id: String
    let titel: String
    let ki: String
    let schritt: String
    let stand: LaufStand
    let chat: String?
    let pid: String?
    let tid: String?
    let projektName: String?
    let projektInfo: ProjektInfo?
}

struct LaufGruppe: Identifiable {
    let id: String
    let projekt: ProjektInfo?
    var laeufe: [LaufKurz]
}

enum KiFarbe {
    static func farbe(_ ki: String?) -> Color {
        switch ki ?? "" {
        case "claude": return Color(red: 0.91, green: 0.55, blue: 0.38)
        case "chatgpt": return Color(red: 0.13, green: 0.77, blue: 0.56)
        case "gemini": return Color(red: 0.36, green: 0.58, blue: 1)
        default: return Color(red: 0.55, green: 0.58, blue: 0.65)
        }
    }
    static func name(_ ki: String?) -> String {
        switch ki ?? "" {
        case "claude": return "Claude"
        case "chatgpt": return "ChatGPT"
        case "gemini": return "Gemini"
        default: return ""
        }
    }
    /// „14:12“ für heute und gestern, sonst „8. Dez.“
    static func wann(_ d: Date) -> String {
        let k = Calendar.current
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = (k.isDateInToday(d) || k.isDateInYesterday(d)) ? "HH:mm" : "d. MMM"
        return f.string(from: d)
    }
}

@MainActor
final class ChatListe: ObservableObject {
    @Published var chats: [ChatEintrag] = []
    @Published var laeuft: Set<String> = []
    @Published var projekte: [ProjektInfo] = []

    // Nur die Übersicht verdichten. Laufende Threads behalten ihr echtes Ziel.
    var hauptprojekte: [ProjektInfo] { ProjektGruppe.aus(projekte).map(\.haupt) }

    func projekt(_ id: String?) -> ProjektInfo? {
        projekte.first { $0.id == id }
    }

    // Reihenfolge des ersten Auftretens behalten. Einzelchats bleiben einzeln.
    var gruppiert: [LaufGruppe] {
        var ergebnis: [LaufGruppe] = []
        var index: [String: Int] = [:]
        for lauf in laeufe {
            guard let pid = lauf.pid, !pid.isEmpty, lauf.chat == nil else {
                ergebnis.append(LaufGruppe(id: "lauf-" + lauf.id, projekt: nil, laeufe: [lauf]))
                continue
            }
            if let i = index[pid] {
                ergebnis[i].laeufe.append(lauf)
            } else {
                index[pid] = ergebnis.count
                let info = lauf.projektInfo ?? projekt(pid) ?? ProjektInfo(id: pid, name: lauf.projektName ?? "Projekt")
                ergebnis.append(LaufGruppe(id: "projekt-" + pid, projekt: info, laeufe: [lauf]))
            }
        }
        return ergebnis
    }
    enum Suchstand {
        case wartet
        case fertig([ChatEintrag])
        case fehler
    }
    @Published private(set) var suchtext = ""
    @Published private(set) var suchlauf = UUID()
    @Published private(set) var suchstand: Suchstand = .wartet

    private var begriff: String { suchtext.trimmingCharacters(in: .whitespacesAndNewlines) }

    var treffer: [ChatEintrag]? {
        let s = begriff
        guard s.count >= 2 else { return nil }
        if case .fertig(let liste) = suchstand { return liste }
        // Bis zur Antwort und bei Ausfall bleiben passende geladene Titel erreichbar.
        return chats.filter { $0.titel.localizedCaseInsensitiveContains(s) }
    }

    @Published private(set) var laeufe: [LaufKurz] = []
    @Published private(set) var liveFehler = false

    /// hubai schickt die Reihenfolge des Anlegens. Oben steht, was zuletzt benutzt wurde, auch in der Suche.
    static func eintraege(_ j: [String: Any]) -> [ChatEintrag] {
        let alle = (j["gespraeche"] as? [[String: Any]] ?? []).compactMap { g -> ChatEintrag? in
            guard let id = g["id"] as? String else { return nil }
            return ChatEintrag(id: id, titel: g["titel"] as? String ?? "Chat", zeit: Date(timeIntervalSince1970: (g["zeit"] as? Double ?? 0) / 1000), projekt: g["projekt"] as? String, projektInfo: ProjektInfo(g["projektInfo"]), angeheftet: g["angeheftet"] != nil && !(g["angeheftet"] is NSNull), treffer: g["treffer"] as? String, ki: g["ki"] as? String)
        }
        return alle.sorted { $0.zeit > $1.zeit }
    }

    /// Noch keine Liste da und der Abruf ging schief: Dann steht das da, statt einer leeren Seite.
    @Published private(set) var ladeFehler = false

    func laden(nachAenderung: Bool = false) async {
        if nachAenderung && begriff.count >= 2 { sucheAktualisieren() }
        if let j = try? await HubaiAPI.post("chats", [:]) {
            chats = Self.eintraege(j)
            laeuft = Set(j["laeuft"] as? [String] ?? [])
            if ladeFehler { ladeFehler = false }
        } else if !Task.isCancelled, chats.isEmpty, !ladeFehler { ladeFehler = true }
        if let j = try? await HubaiAPI.post("projekte", [:]) {
            projekte = (j["projekte"] as? [[String: Any]] ?? []).compactMap { ProjektInfo($0) }
        }
    }

    // Nur solange die Seitenleiste sichtbar ist. Keine erneute Suche oder Verlaufsabfrage.
    func laeufeBeobachten(sichtbar: Bool) async {
        guard !Task.isCancelled else { return }
        if !laeufe.isEmpty { laeufe = [] }
        if liveFehler { liveFehler = false }
        guard sichtbar else { return }
        while !Task.isCancelled {
            let antwort = (try? await HubaiAPI.post("live", [:])) ?? [:]
            guard !Task.isCancelled else { return }
            let daten = antwort["laeufe"] as? [[String: Any]]
            let roh = daten ?? []
            var gesehen = Set<String>()
            var l: [LaufKurz] = []
            for x in roh {
                guard let id = x["id"] as? String, !id.isEmpty, gesehen.insert(id).inserted else { continue }
                let schritte = x["schritte"] as? [[String: Any]] ?? []
                let ziel = x["ziel"] as? [String: Any] ?? [:]
                let chat: String? = (ziel["b"] as? String) == "hubai" ? (ziel["id"] as? String) : nil
                l.append(LaufKurz(id: id, titel: x["titel"] as? String ?? "Hubai arbeitet", ki: x["ki"] as? String ?? "", schritt: (schritte.last(where: { $0["offen"] as? Bool == true }) ?? schritte.last)?["text"] as? String ?? "", stand: LaufStand(x, ziel: ziel), chat: chat,
                    pid: (ziel["pid"] ?? x["pid"]) as? String, tid: (ziel["tid"] ?? x["tid"]) as? String,
                    projektName: x["unter"] as? String, projektInfo: ProjektInfo(x["projektInfo"])))
            }
            if laeufe != l { laeufe = l }
            let fehler = daten == nil
            if liveFehler != fehler { liveFehler = fehler }
            let pause: UInt64 = l.isEmpty ? 30 : 10
            do { try await Task.sleep(nanoseconds: pause * 1_000_000_000) } catch { return }
        }
    }

    // Die Eingabe entwertet den alten Abruf synchron, auch bei A → B → A.
    func suchen(_ text: String) {
        guard !text.utf8.elementsEqual(suchtext.utf8) else { return }
        suchtext = text
        sucheAktualisieren()
    }

    func sucheAktualisieren() {
        suchstand = .wartet
        suchlauf = UUID()
    }

    func trefferLaden(_ id: UUID) async {
        let s = begriff
        guard s.count >= 2, id == suchlauf else { return }
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled, id == suchlauf else { return }
        let antwort = try? await HubaiAPI.post("chats", ["suche": s])
        guard !Task.isCancelled, id == suchlauf else { return }
        guard let j = antwort, let zeilen = j["gespraeche"] as? [[String: Any]],
              zeilen.allSatisfy({ $0["id"] is String }) else {
            suchstand = .fehler
            return
        }
        suchstand = .fertig(Self.eintraege(j))
    }

}

private extension View {
    /// Gibt im neuen Aussehen beim Drücken weich nach. Bisher waren Zeilen schlicht, andere Knöpfe im Standardstil.
    @ViewBuilder func nachgeben(_ neu: Bool, ruhig: Bool, zeile: Bool = false) -> some View {
        if neu { buttonStyle(DruckStil(ruhig: ruhig, skala: zeile ? 0.98 : 0.95)) }
        else if zeile { buttonStyle(.plain) }
        else { self }
    }
}

/// Balken der Checkliste: wächst weich mit jedem erledigten Punkt.
private struct Fortschrittsbalken: View {
    let anteil: Double
    let farbe: Color
    let grund: Color
    let ruhig: Bool
    @Environment(\.accessibilityReduceMotion) private var systemRuhe

    var body: some View {
        Rectangle().fill(farbe)
            .scaleEffect(x: CGFloat(min(1, max(0.001, anteil))), anchor: .leading)
            .frame(height: 4)
            .background(grund)
            .clipShape(Capsule())
            .animation(ruhig || systemRuhe ? nil : Animation.easeOut(duration: 0.5), value: anteil)
    }
}

struct ChatSeitenleiste: View {
    let stil: ChatStil
    let neu: Bool
    let aktuell: String
    let laeuftHier: Bool
    let aendern: @MainActor (ChatAktion, String) async -> Bool
    let waehlen: (String, String) -> Void
    let sprachmodus: () -> Void
    let gehe: ([String: Any]) -> Void
    let schliessen: () -> Void
    @StateObject private var liste = ChatListe()
    @Environment(\.scenePhase) private var phase
    @State private var umbenennen: ChatEintrag?
    @State private var neuerName = ""
    @State private var loeschen: ChatEintrag?
    @FocusState private var suchFokus: Bool
    @Environment(\.dynamicTypeSize) fileprivate var schriftgrad
    @State private var titelDetails: TitelDetails?
    // Nur beim Öffnen gleiten die ersten Zeilen herein
    @State private var aufgetreten = false
    // Links in jeder Zeile gleich viel Platz, damit beim Wechsel nichts verrutscht
    private static let spalte: CGFloat = 28

    private struct TitelDetails: Identifiable {
        let id = UUID()
        let titel: String
        let projekt: String?
    }

    private var gruppen: [(String, [ChatEintrag])] {
        let k = Calendar.current
        let l = liste.chats
        var g: [(String, [ChatEintrag])] = []
        let an = l.filter { $0.angeheftet }
        if !an.isEmpty { g.append(("Angeheftet", an)) }
        let rest = l.filter { !$0.angeheftet }
        let heute = rest.filter { k.isDateInToday($0.zeit) }
        let gestern = rest.filter { k.isDateInYesterday($0.zeit) }
        let woche = rest.filter { !k.isDateInToday($0.zeit) && !k.isDateInYesterday($0.zeit) && $0.zeit > Date().addingTimeInterval(-7 * 86400) }
        let frueher = rest.filter { $0.zeit <= Date().addingTimeInterval(-7 * 86400) && !k.isDateInYesterday($0.zeit) }
        if !heute.isEmpty { g.append(("Heute", heute)) }
        if !gestern.isEmpty { g.append(("Gestern", gestern)) }
        if !woche.isEmpty { g.append(("Letzte 7 Tage", woche)) }
        if !frueher.isEmpty { g.append(("Früher", frueher)) }
        return g
    }

    /// Die ersten acht Zeilen von oben, in der Reihenfolge der Anzeige
    private func ersteZeilen(mitLaeufen: Bool) -> [String] {
        var zeilen: [String] = ["neu", "sprache", "live"]
        if mitLaeufen {
            for gruppe in liste.gruppiert {
                if let info = gruppe.projekt { zeilen.append("a-" + info.id) }
                zeilen += gruppe.laeufe.map { "l-" + $0.id }
            }
        }
        zeilen += liste.hauptprojekte.map { "p-" + $0.id }
        for g in gruppen { zeilen += g.1.map { "c-" + $0.id } }
        return Array(zeilen.prefix(8))
    }

    /// Beim Öffnen gestaffelt herein, ab der achten Zeile gemeinsam. Danach (`erste` leer) steht alles sofort.
    private func gleitend<Zeile: View>(_ zeile: Zeile, _ name: String?, _ erste: [String]) -> some View {
        let nr = name.flatMap { n in erste.firstIndex(of: n) }
        return zeile.auftritt(nr ?? 7, aktiv: !erste.isEmpty, ruhig: stil.wenigBewegung)
    }

    @ViewBuilder private func listenTitel(_ titel: String, schrift: Font = .body) -> some View {
        if neu {
            Text(verbatim: titel).font(schrift).foregroundColor(stil.text)
                .lineLimit(schriftgrad.isAccessibilitySize ? 3 : 2)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(titel).font(schrift).foregroundColor(stil.text).lineLimit(1)
        }
    }

    private func titelAnzeigen(_ titel: String, projekt: String? = nil) -> some View {
        Button {
            titelDetails = TitelDetails(titel: titel, projekt: projekt)
        } label: { Label("Vollständigen Titel anzeigen", systemImage: "info.circle") }
    }

    private func titelAnsicht(_ eintrag: TitelDetails) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: eintrag.titel).font(.body)
                    if let projekt = eintrag.projekt, !projekt.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Projekt").font(.caption).foregroundColor(.secondary)
                            Text(verbatim: projekt)
                        }
                    }
                }
                .lineLimit(nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Titel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { titelDetails = nil } } }
        }
    }

    @ViewBuilder private func seitenSymbol(_ name: String) -> some View {
        if neu {
            Image(systemName: name).font(.system(size: 18)).foregroundColor(stil.leise)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        } else {
            Image(systemName: name).foregroundColor(stil.leise)
        }
    }

    var body: some View {
        let breite = min(330, UIScreen.main.bounds.width * 0.84)
        let suchlauf = liste.suchlauf
        let treffer = liste.treffer
        let laufSichtbar = phase == .active && treffer == nil && titelDetails == nil
        let erste: [String] = neu && !aufgetreten && treffer == nil ? ersteZeilen(mitLaeufen: laufSichtbar) : []
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(stil.leise)
                TextField("Chats durchsuchen", text: Binding(get: { liste.suchtext }, set: { liste.suchen($0) }))
                    .focused($suchFokus).foregroundColor(stil.text).submitLabel(.search)
                    .frame(minHeight: neu ? 44 : nil)
                if !liste.suchtext.isEmpty {
                    Button { liste.suchen("") } label: { seitenSymbol("xmark.circle.fill") }
                        .accessibilityLabel("Suche löschen")
                        .nachgeben(neu, ruhig: stil.wenigBewegung)
                }
            }
            .padding(.leading, 12).padding(.trailing, neu && !liste.suchtext.isEmpty ? 0 : 12)
            .padding(.vertical, neu ? 0 : 10)
            .background(RoundedRectangle(cornerRadius: neu ? 14 : 12, style: .continuous).fill(stil.fl2))
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let t = treffer {
                        abschnitt("Treffer")
                        suchhinweis(leer: t.isEmpty)
                        ForEach(t) { c in chatZeile(c) }
                    } else {
                        gleitend(aktion("square.and.pencil", "Neuer Chat", Color(red: 0.3, green: 0.55, blue: 1)) { waehlen("neu", "") }, "neu", erste)
                        gleitend(aktion("waveform", "Sprachmodus", Color(red: 0.96, green: 0.65, blue: 0.14)) { sprachmodus() }, "sprache", erste)
                        gleitend(aktion("bolt.fill", "Live & Verlauf", Color(red: 0.24, green: 0.84, blue: 0.55)) { gehe(["b": "live", "hb": 1]) }, "live", erste)
                        if neu && liste.ladeFehler {
                            Text("Die Chats laden gerade nicht. Sobald es wieder geht, stehen sie hier.").font(.subheadline).foregroundColor(stil.leise)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 18).padding(.vertical, 8)
                        } else if laufSichtbar && liste.liveFehler {
                            Text("Aktivität nicht verfügbar").font(.caption).foregroundColor(stil.leise)
                                .padding(.horizontal, 18).padding(.vertical, 8)
                        }
                        if laufSichtbar && !liste.laeufe.isEmpty {
                            gleitend(abschnitt("Aktivität"), erste.dropFirst(3).first, erste)
                            if neu {
                                ForEach(liste.gruppiert) { gruppe in
                                    if let info = gruppe.projekt { gleitend(projektZeile(info), "a-" + info.id, erste) }
                                    ForEach(gruppe.laeufe) { l in
                                        gleitend(gruppenLauf(l, projekt: gruppe.projekt), "l-" + l.id, erste)
                                    }
                                }
                            } else { ForEach(liste.laeufe) { l in laufZeile(l) } }
                        }
                        if !liste.projekte.isEmpty {
                            gleitend(abschnitt("Projekte"), liste.hauptprojekte.first.map { "p-" + $0.id }, erste)
                            ForEach(Array(liste.hauptprojekte.enumerated()), id: \.element.id) { i, p in
                                if neu { gleitend(projektZeile(p), "p-" + p.id, erste) }
                                else { aktion("folder.fill", p.name, BalkenAnsicht.farben[(i + 1) % BalkenAnsicht.farben.count]) { gehe(["b": "projekte", "pid": p.id]) } }
                            }
                        }
                        ForEach(gruppen, id: \.0) { g in
                            gleitend(abschnitt(g.0), g.1.first.map { "c-" + $0.id }, erste)
                            ForEach(g.1) { c in gleitend(chatZeile(c), "c-" + c.id, erste) }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            Divider().overlay(stil.rand)
            HStack(spacing: neu ? 6 : 18) {
                Button { gehe(["b": "start"]) } label: {
                    if neu {
                        ViewThatFits(in: .horizontal) {
                            Label("Zur App", systemImage: "house").fixedSize()
                            Text("Zur App").fixedSize()
                            Image(systemName: "house").font(.system(size: 18))
                        }
                        .font(.subheadline.weight(.medium)).foregroundColor(stil.text)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                        .accessibilityLabel("Zur App")
                    } else {
                        Label("Zur App", systemImage: "house").font(.subheadline.weight(.medium)).foregroundColor(stil.text)
                    }
                }
                .layoutPriority(neu ? 1 : 0)
                Spacer(minLength: neu ? 0 : nil)
                Button { gehe(["b": "aussehen"]) } label: { seitenSymbol("paintbrush") }.accessibilityLabel("Aussehen")
                Button { gehe(["b": "hubai"]) } label: { seitenSymbol("square.grid.2x2") }.accessibilityLabel("Hubai: Chats, Projekte, Live")
            }
            .padding(.horizontal, neu ? 12 : 18).padding(.vertical, neu ? 4 : 14)
            .nachgeben(neu, ruhig: stil.wenigBewegung)
        }
        .frame(width: breite)
        .frame(maxHeight: .infinity)
        .background(stil.bg.ignoresSafeArea())
        .overlay(Rectangle().fill(stil.rand).frame(width: 0.5).ignoresSafeArea(), alignment: .trailing)
        .task {
            await liste.laden()
            // Stehen die ersten Zeilen, gleitet beim Scrollen und Aktualisieren nichts mehr herein.
            try? await Task.sleep(nanoseconds: 700_000_000)
            aufgetreten = true
            // Im Funkloch weiter versuchen, solange die Liste offen ist.
            while neu, liste.ladeFehler, !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 6_000_000_000) } catch { return }
                await liste.laden()
            }
        }
        .onChange(of: suchlauf) { _ in aufgetreten = true }
        .task(id: laufSichtbar) { await liste.laeufeBeobachten(sichtbar: laufSichtbar) }
        .task(id: suchlauf) { await liste.trefferLaden(suchlauf) }
        .sheet(item: $titelDetails) { eintrag in titelAnsicht(eintrag) }
        .alert("Chat umbenennen", isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennen = nil } }), presenting: umbenennen) { c in
            TextField("Name", text: $neuerName)
            Button("Sichern") {
                let t = neuerName
                Task {
                    if await aendern(.umbenennen(t), c.id) { await liste.laden(nachAenderung: true) }
                }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .confirmationDialog("Chat löschen?", isPresented: Binding(get: { loeschen != nil }, set: { if !$0 { loeschen = nil } }), titleVisibility: .visible, presenting: loeschen) { c in
            Button("Löschen", role: .destructive) {
                Task {
                    guard !liste.laeuft.contains(c.id) else { return }
                    if await aendern(.loeschen, c.id), c.id != aktuell { await liste.laden(nachAenderung: true) }
                }
            }
        }
    }

    @ViewBuilder private func suchhinweis(leer: Bool) -> some View {
        switch liste.suchstand {
        case .wartet:
            Text("Suche läuft …").font(.subheadline).foregroundColor(stil.leise).padding(.horizontal, 18)
        case .fehler:
            VStack(alignment: .leading, spacing: 4) {
                Text(leer ? "Suche gerade nicht verfügbar." : "Nur geladene Titel durchsucht.")
                    .foregroundColor(stil.leise).fixedSize(horizontal: false, vertical: true)
                Button { liste.sucheAktualisieren() } label: {
                    Text("Erneut versuchen").frame(minHeight: 44).contentShape(Rectangle())
                }
            }
            .font(.subheadline).padding(.horizontal, 18)
        case .fertig:
            if leer { Text("Nichts gefunden").font(.subheadline).foregroundColor(stil.leise).padding(.horizontal, 18) }
        }
    }

    private func abschnitt(_ t: String) -> some View {
        Text(neu ? t : t.uppercased(with: Locale(identifier: "de_DE")))
            .font(neu ? Font.footnote.weight(.medium) : Font.caption.weight(.semibold))
            .foregroundColor(neu ? stil.leise : stil.leise.opacity(0.8))
            .padding(.horizontal, 18).padding(.top, neu ? 20 : 16).padding(.bottom, neu ? 6 : 4)
    }

    private func aktion(_ s: String, _ t: String, _ farbe: Color, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            HStack(spacing: neu ? 10 : 11) {
                if neu {
                    Image(systemName: s).font(.system(size: 18, weight: .medium)).foregroundColor(stil.akzent)
                        .frame(width: Self.spalte, height: 28)
                } else {
                    Image(systemName: s).font(.system(size: 14, weight: .semibold)).foregroundColor(farbe)
                        .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(farbe.opacity(0.16)))
                }
                Text(t).font(.body).foregroundColor(stil.text).lineLimit(neu ? nil : 1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, neu ? 18 : 16).padding(.vertical, neu ? 8 : 6)
            .frame(minHeight: neu ? 44 : nil)
            .contentShape(Rectangle())
        }
        .nachgeben(neu, ruhig: stil.wenigBewegung, zeile: true)
    }

    /// Springende Punkte bei Arbeit, sonst ein ruhiger Punkt, immer auf derselben Breite.
    private func zeilenZeichen(arbeitet: Bool, farbe: Color) -> some View {
        ZStack {
            if arbeitet { Arbeitspunkte(farbe: stil.akzent, wenigBewegung: stil.wenigBewegung) }
            else { Circle().fill(farbe).frame(width: 8, height: 8) }
        }
        .frame(width: Self.spalte, height: 26)
    }

    private func gruppenLauf(_ l: LaufKurz, projekt: ProjektInfo?) -> some View {
        let info: ProjektInfo? = l.chat == nil ? nil : (l.projektInfo ?? liste.projekt(liste.chats.first { $0.id == l.chat }?.projekt))
        return laufZeile(l, info: info)
            .contextMenu { titelAnzeigen(l.titel, projekt: projekt?.name ?? info?.name) }
            .padding(.leading, projekt == nil ? 0 : 20)
    }

    private func projektZeile(_ info: ProjektInfo) -> some View {
        Button { gehe(["b": "projekte", "pid": info.id]) } label: {
            HStack(spacing: 10) {
                ProjektIcon(info: info, groesse: Self.spalte)
                listenTitel(info.name, schrift: .body.weight(.medium))
                Spacer(minLength: 0)
            }.padding(.horizontal, 18).padding(.vertical, 8).contentShape(Rectangle())
        }.nachgeben(neu, ruhig: stil.wenigBewegung, zeile: true)
        .contextMenu { titelAnzeigen(info.name) }
    }

    private func chatZeile(_ c: ChatEintrag) -> some View {
        let laeuft = liste.laeuft.contains(c.id) || (c.id == aktuell && laeuftHier)
        let info = neu ? (c.projektInfo ?? liste.projekt(c.projekt)) : nil
        let hier = c.id == aktuell
        let flaeche: Color = !hier ? Color.clear : neu ? stil.akzent.opacity(stil.hell ? 0.1 : 0.16) : stil.fl2
        // Auf der getönten Fläche braucht die kleine Schrift mehr Kontrast
        let leise: Color = neu && hier ? stil.text.opacity(0.75) : stil.leise
        return Button { waehlen(c.id, c.titel) } label: {
            HStack(spacing: 10) {
                if neu { zeilenZeichen(arbeitet: laeuft, farbe: KiFarbe.farbe(c.ki)) }
                else if laeuft { Circle().fill(Color.green).frame(width: 7, height: 7).shadow(color: .green, radius: 4) }
                else { Circle().fill(KiFarbe.farbe(c.ki)).frame(width: 7, height: 7) }
                VStack(alignment: .leading, spacing: 2) {
                    if let info { ProjektLabel(info: info) }
                    listenTitel(c.titel)
                    if let t = c.treffer, !t.isEmpty { Text(t).font(.caption).foregroundColor(leise).lineLimit(2) }
                    else { Text(laeuft ? "Hubai arbeitet" : unterzeile(c)).font(.caption).foregroundColor(leise).lineLimit(schriftgrad.isAccessibilitySize ? nil : 1) }
                }
                Spacer(minLength: 0)
                if c.angeheftet { Image(systemName: "pin.fill").font(.caption2).foregroundColor(leise) }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: neu ? 14 : 10, style: .continuous).fill(flaeche))
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .nachgeben(neu, ruhig: stil.wenigBewegung, zeile: true)
        .accessibilityAddTraits(hier ? .isSelected : [])
        .contextMenu {
            if neu { titelAnzeigen(c.titel, projekt: info?.name) }
            Button { neuerName = c.titel; umbenennen = c } label: { Label("Umbenennen", systemImage: "pencil") }
            Button {
                Task {
                    if await aendern(.anheften(!c.angeheftet), c.id) { await liste.laden(nachAenderung: true) }
                }
            } label: { Label(c.angeheftet ? "Nicht mehr anheften" : "Anheften", systemImage: c.angeheftet ? "pin.slash" : "pin") }
            Button(role: .destructive) { loeschen = c } label: { Label("Löschen", systemImage: "trash") }
                .disabled(laeuft)
        }
    }
}

extension ChatSeitenleiste {
    /// „Claude · 14:12“ (Entwurf U2)
    func unterzeile(_ c: ChatEintrag) -> String {
        let n = KiFarbe.name(c.ki)
        let w = KiFarbe.wann(c.zeit)
        return n.isEmpty ? w : n + " · " + w
    }

    /// Ein laufender Lauf: Tipp öffnet den Chat dazu, sonst die Live-Seite
    func laufZeile(_ l: LaufKurz, info: ProjektInfo? = nil) -> some View {
        let unten: String = [KiFarbe.name(l.ki), l.schritt].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button {
            if let c = l.chat { waehlen(c, l.titel) }
            else if neu, let pid = l.pid, !pid.isEmpty {
                var ziel = ["b": "projekte", "pid": pid]
                ziel["tid"] = l.tid
                gehe(ziel)
            } else { gehe(["b": "live", "hb": 1]) }
        } label: {
            HStack(spacing: 10) {
                if neu { zeilenZeichen(arbeitet: !l.stand.wartend, farbe: Color.orange) }
                else { Circle().fill(KiFarbe.farbe(l.ki)).frame(width: 7, height: 7) }
                VStack(alignment: .leading, spacing: 2) {
                    if let info { ProjektLabel(info: info) }
                    listenTitel(l.titel)
                    if !unten.isEmpty { Text(unten).font(.caption).foregroundColor(stil.leise).lineLimit(schriftgrad.isAccessibilitySize ? 3 : 1) }
                    switch l.stand {
                    case .checkliste(let fertig, let alle):
                        Text("Checkliste · \(fertig) von \(alle)")
                            .font(.caption.monospacedDigit()).foregroundColor(stil.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Group {
                            if neu {
                                Fortschrittsbalken(anteil: Double(fertig) / Double(alle), farbe: stil.akzent, grund: stil.fl2, ruhig: stil.wenigBewegung)
                            } else {
                                ProgressView(value: Double(fertig), total: Double(alle))
                                    .progressViewStyle(.linear).tint(KiFarbe.farbe(l.ki))
                            }
                        }
                        .accessibilityHidden(true)
                    case .abruf:
                        Text("Ausgabe steht aus").font(.caption).foregroundColor(stil.text)
                    case .freigabe:
                        Text("Wartet auf Freigabe").font(.caption).foregroundColor(stil.text)
                    case .aktiv:
                        EmptyView()
                    }
                }
                Spacer(minLength: 0)
                if !neu { Circle().fill(l.stand.wartend ? Color.orange : Color.green).frame(width: 7, height: 7) }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .padding(.horizontal, 8)
            .frame(minHeight: neu ? 44 : nil)
            .contentShape(Rectangle())
        }
        .nachgeben(neu, ruhig: stil.wenigBewegung, zeile: true)
    }
}

// MARK: - Sprachmodus (H4)

@MainActor
final class SprachSteuerung: ObservableObject {
    @Published var zustand: KugelZustand = .stumm {
        didSet { if zustand != oldValue { Wach.halten("sprachmodus", aktiv && zustand != .stumm, hoechstens: 600) } }
    }
    @Published private(set) var mikroBereit = false
    @Published var pegel: Double = 0
    @Published var duText = ""
    @Published var hubaiText = ""
    weak var m: ChatModell?
    private var aktiv = true
    // Beim Dazwischenreden wechselt die Gesprächsrunde, das Mikrofon läuft weiter.
    private var mikroID: UUID?
    // Ein Start in einer anderen Ansicht entzieht uns den Zugriff auf das gemeinsame Mikrofon.
    private var letzterStart: Int?
    private var hatMikro: Bool { mikroID != nil && letzterStart == Sprache.shared.startNr }

    private func aufnahmeVerwerfen() {
        let meine = hatMikro
        mikroID = nil
        mikroBereit = false
        if meine {
            Sprache.shared.abbrechen()
            letzterStart = Sprache.shared.startNr
        }
        prueft = false
        pegel = 0
    }

    private var prueft = false   // Mikrofon ist aus, hubai prüft den Text noch (genaue Erkennung)
    // Antonius 10.12.: „genau so gut wie bei Claude und Hubai am Auto“. Die Antwort wird schon vorgelesen, während Hubai
    // schreibt, und er kann dazwischenreden: Dafür läuft das Mikrofon mit, solange Hubai spricht.
    private var runde = 0            // zählt Frage und Antwort: Was zu einer alten Runde gehört, meldet sich nicht mehr
    private var mikroMit = false     // Mikrofon läuft, während Hubai spricht
    private var mikroStartet = false // … und geht gerade erst an: Der Text wartet so lange
    private var wartet: (text: String, id: String, ende: Bool)?
    private var nachUnterbrechen = false   // die laufende Aufnahme begann damit, dass er dazwischengeredet hat

    /// Dazwischenreden: an, solange er es nicht abschaltet. Über Bluetooth nicht (das offene Mikrofon drückt den Ton dort auf Telefon-Qualität).
    private var perStimme: Bool { (UserDefaults.standard.object(forKey: "sprachUnterbrechen") as? Bool ?? true) && !Sprache.tonUeberBluetooth }

    func start(_ m: ChatModell) { self.m = m; aktiv = true; hoeren() }

    func hoeren() {
        guard aktiv else { return }
        runde += 1
        Vorleser.shared.stopp()
        Vorleser.shared.fremdeSitzung = false
        mikroMit = false; mikroStartet = false; wartet = nil; nachUnterbrechen = false
        mikroBereit = false
        prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let idMikro = UUID()
        mikroID = idMikro
        Sprache.shared.start(melden: { [weak self] d in
            Task { @MainActor in self?.empfang(d, id: idMikro) }
        }, bereit: { [weak self] in
            guard let self, self.mikroID == idMikro, self.hatMikro else { return }
            self.mikroBereit = true
        }, pauseBeendet: true, echo: perStimme)
        letzterStart = Sprache.shared.startNr
    }

    private func empfang(_ d: [String: Any], id: UUID) {
        guard aktiv, mikroID == id, hatMikro else { return }
        if d["art"] as? String == "unterbrochen" { unterbrochen(); return }
        guard zustand == .hoert || prueft else { return }
        if d["art"] as? String == "pegel" { pegel = (d["wert"] as? Float).map(Double.init) ?? (d["wert"] as? Double) ?? 0; return }
        duText = d["text"] as? String ?? duText
        // Er ist fertig mit Reden, hubai prüft den Text noch: Die Kugel zeigt schon „denkt“
        if d["prueft"] as? Bool == true { prueft = true; pegel = 0; zustand = .denkt }
        guard d["fertig"] as? Bool == true else { return }
        mikroBereit = false
        if prueft { prueft = false; zustand = .hoert }
        let t = duText
        if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let f = d["fehler"] as? String { hubaiText = f; zustand = .stumm; return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                guard let self, self.aktiv, self.mikroID == id, self.hatMikro, self.zustand == .hoert else { return }
                self.hoeren()
            }
            return
        }
        // Nur „Stopp“ oder „Warte“ dazwischengerufen: Hubai schweigt und hört einfach wieder zu, ohne darauf zu antworten
        let nurStopp = nachUnterbrechen && Self.nurStopp(t)
        nachUnterbrechen = false
        if nurStopp { hoeren(); return }
        senden(t)
    }
    static func nurStopp(_ t: String) -> Bool {
        let w = Sprache.woerter(t)
        let dazu: Set<String> = ["bitte", "mal", "kurz", "ok", "okay", "danke", "jetzt", "sei", "still"]
        return !w.isEmpty && w.count <= 4 && w.allSatisfy { Sprache.stoppWoerter.contains($0) || dazu.contains($0) } && w.contains { Sprache.stoppWoerter.contains($0) }
    }

    private func senden(_ t: String) {
        guard let m = m else { return }
        runde += 1
        let r = runde
        zustand = .denkt
        hubaiText = ""
        Task {
            // Hat er Hubai gerade unterbrochen, läuft die abgebrochene Antwort auf hubai noch kurz aus: so lange warten (höchstens 5 s)
            var warte = 0
            while m.laeuft, warte < 12, aktiv, runde == r {
                try? await Task.sleep(nanoseconds: 400_000_000)
                await m.laden()
                warte += 1
            }
            guard aktiv, runde == r else { return }
            let wartet = m.offeneSendung
            let ok = await m.senden(t, sprache: true, gespraech: true)
            // Solange eine Nachricht offen ist, geht nichts Neues raus: Das Gesagte kommt als Entwurf in den Chat.
            if !ok, wartet { m.rueckgabe = SendeRueckgabe(text: t, anhaenge: []) }
            guard aktiv, runde == r else { return }
            guard ok else {
                hubaiText = m.offeneSendung ? "Eine Nachricht ist noch nicht bestätigt. Bitte im Chat prüfen." : m.fehler ?? m.rueckgabe?.grund ?? "Das hat nicht geklappt."
                zustand = .stumm
                return
            }
            // Während Hubai schreibt: fertige Sätze schon vorlesen
            let id = "sprache-\(r)-\(Int(Date().timeIntervalSince1970))"
            var letzter = ""
            var n = 0
            while aktiv && runde == r && (m.laeuft || m.sendet) && n < 1500 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                n += 1
                await m.laden()
                guard aktiv, runde == r else { return }
                if m.laeuft, m.entwurf != letzter { letzter = m.entwurf; mitlesen(letzter, id: id, ende: false, runde: r) }
            }
            guard aktiv, runde == r else { return }
            guard let a = m.nachrichten.last(where: { !$0.geteilt }), a.wer != "du" else {
                if zustand == .spricht { mitlesen("", id: id, ende: true, runde: r) } else { zustand = .stumm }
                return
            }
            mitlesen(a.text, id: id, ende: true, runde: r)
        }
    }

    /// Antwort vorlesen, auch schon während Hubai schreibt (immer der ganze bisherige Text). Mit dem ersten fertigen Satz
    /// geht zuerst das Mikrofon zum Mithören an (mit Echo-Unterdrückung), dann spricht die Stimme.
    private func mitlesen(_ text: String, id: String, ende: Bool, runde r: Int) {
        guard aktiv, runde == r else { return }
        let k = ChatParser.klartext(text).trimmingCharacters(in: .whitespacesAndNewlines)
        if zustand == .denkt {
            guard hatMikro else { zustand = .stumm; return }
            if k.isEmpty { if ende { hoeren() }; return }
            guard ende || Vorleser.satzende(Array(k + " "), ab: 0) != nil || k.contains("\n") else { return }   // noch kein ganzer Satz da
            zustand = .spricht
            if perStimme {
                mikroMit = true; mikroStartet = true
                Vorleser.shared.stopp()
                Vorleser.shared.fremdeSitzung = true
                let idMikro = UUID()
                mikroID = idMikro
                Sprache.shared.start(
                    melden: { [weak self] d in Task { @MainActor in self?.empfang(d, id: idMikro) } },
                    bereit: { [weak self] in Task { @MainActor in self?.mikroDa(true, runde: r) } },
                    scheitern: { [weak self] _ in Task { @MainActor in self?.mikroDa(false, runde: r) } },
                    pauseBeendet: true, echo: true, mithoeren: { Vorleser.shared.gesagt })
                letzterStart = Sprache.shared.startNr
                // Geht das Mikrofon nicht gleich an, spricht Hubai trotzdem (dann wird nur per Tippen unterbrochen)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                    guard let s = self, s.mikroStartet, s.runde == r, s.mikroID == idMikro else { return }
                    if s.hatMikro { s.aufnahmeVerwerfen() }
                    s.mikroDa(false, runde: r)
                }
            } else {
                mikroMit = false; mikroStartet = false
                Vorleser.shared.fremdeSitzung = false
            }
        }
        guard zustand == .spricht else { return }
        if !k.isEmpty { hubaiText = k.count > 260 ? String(k.prefix(260)) + " …" : k }
        if mikroStartet { wartet = (text, id, ende); return }
        vorlesen(text, id: id, ende: ende, runde: r)
    }

    private func vorlesen(_ text: String, id: String, ende: Bool, runde r: Int) {
        Vorleser.shared.mitlesen(text, id: id, ende: ende) { [weak self] in
            Task { @MainActor in self?.ausgeredet(runde: r) }
        }
    }

    /// Das Mikrofon zum Mithören läuft (oder ging nicht an, dann wird nur per Tippen unterbrochen): jetzt spricht die Stimme
    private func mikroDa(_ ok: Bool, runde r: Int) {
        guard aktiv, runde == r, mikroStartet else { return }
        mikroStartet = false
        guard letzterStart == Sprache.shared.startNr else {
            mikroMit = false; wartet = nil; zustand = .stumm
            Vorleser.shared.fremdeSitzung = false
            return
        }
        if !ok { mikroMit = false; Vorleser.shared.fremdeSitzung = false }
        if let w = wartet { wartet = nil; vorlesen(w.text, id: w.id, ende: w.ende, runde: r) }
    }

    /// Hubai hat alles gesagt: wieder zuhören. Läuft das Mikrofon schon mit, geht es ohne Pause weiter.
    private func ausgeredet(runde r: Int) {
        guard aktiv, runde == r, zustand == .spricht else { return }
        Vorleser.shared.fremdeSitzung = false
        guard letzterStart == Sprache.shared.startNr else { zustand = .stumm; return }
        guard mikroMit, Sprache.shared.jetztZuhoeren() else { hoeren(); return }
        runde += 1
        mikroMit = false; nachUnterbrechen = false
        mikroBereit = true
        prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Er redet dazwischen: Hubai schweigt sofort, was er sagt, läuft schon als neue Aufnahme
    private func unterbrochen() {
        guard zustand == .spricht, mikroMit else { return }
        runde += 1
        mikroMit = false; mikroStartet = false; wartet = nil; nachUnterbrechen = true
        Vorleser.shared.stopp()
        Vorleser.shared.fremdeSitzung = false
        mikroBereit = true
        prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        antwortStoppen()
    }

    /// Schreibt Hubai noch an der Antwort, die er gerade nicht mehr hören will: abbrechen, damit die neue Frage gleich losgehen kann
    private func antwortStoppen() {
        guard let m = m, m.laeuft else { return }
        Task { await m.stoppen() }
    }

    /// Kugel antippen: beim Sprechen unterbrechen, beim Zuhören sofort abschicken, sonst wieder zuhören
    func kugelTippen() {
        switch zustand {
        case .spricht:
            guard letzterStart == Sprache.shared.startNr else { return }
            antwortStoppen(); hoeren()
        case .hoert:
            if hatMikro && mikroBereit { Sprache.shared.stop() }
            else { aufnahmeVerwerfen(); zustand = .stumm }
        case .stumm, .ruhe: hoeren()
        case .denkt: break
        }
    }

    func stummSchalten() {
        if zustand == .hoert || prueft { aufnahmeVerwerfen(); zustand = .stumm }
        else if zustand == .stumm { hoeren() }
    }

    func ende() {
        aktiv = false
        Wach.halten("sprachmodus", false)
        runde += 1
        if zustand == .hoert || prueft || mikroMit || mikroStartet { aufnahmeVerwerfen() }
        mikroMit = false; mikroStartet = false; wartet = nil
        Vorleser.shared.stopp()
        Vorleser.shared.fremdeSitzung = false
    }
}

// Beim Lesen bleibt die Stelle erhalten, auch wenn Hubai schon weiterspricht.
private struct LiveMitschrift: View {
    @ObservedObject var live: LiveSteuerung
    let hoehe: CGFloat
    let kompakt: Bool
    let neuesAussehen: Bool
    let wenigBewegung: Bool
    private struct Lesestand {
        let frage: String
        let antwort: String
        let nummer: Int
    }
    @State private var stand: Lesestand?

    private func lesen() {
        stand = Lesestand(frage: live.frage.original, antwort: live.antwort.original, nummer: live.textStand)
    }

    var body: some View {
        let frage = stand?.frage ?? live.frage.vorschau
        let antwort = stand?.antwort ?? live.antwort.vorschau
        VStack(spacing: 0) {
            if let stand {
                HStack {
                    Button { self.stand = nil } label: {
                        Text("Zurück zu Live").frame(minHeight: 44).contentShape(Rectangle())
                    }
                    Spacer(minLength: 4)
                    if stand.nummer != live.textStand {
                        Button(action: lesen) {
                            Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Neue Mitschrift anzeigen")
                    }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
            } else if live.frage.nurEnde || live.antwort.nurEnde {
                Button(action: lesen) {
                    Label("Volltext", systemImage: "text.alignleft")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Aktuelle Mitschrift vollständig lesen")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if !frage.isEmpty {
                        Text(verbatim: frage).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if !antwort.isEmpty {
                        Text(verbatim: antwort).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
                    }
                    if !live.auftraege.isEmpty {
                        HStack(spacing: 8) {
                            if neuesAussehen {
                                Arbeitspunkte(farbe: .primary, wenigBewegung: wenigBewegung)
                            } else if !kompakt {
                                ProgressView().tint(.white)
                            }
                            Text("Hubai arbeitet im Hintergrund").font(.caption)
                        }
                        if neuesAussehen {
                            // Der Zustandstext zeigt nur zwei Zeilen, hier steht der Auftrag ganz.
                            ForEach(live.auftraege.sorted { $0.key < $1.key }, id: \.key) { auftrag in
                                Text(verbatim: auftrag.value).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(stand?.nummer)
        }
        .buttonStyle(.plain)
        .frame(maxHeight: stand == nil ? min(174, hoehe * 0.24) : hoehe * 0.46)
    }
}

private extension View {
    /// Das Symbol wechselt weich, etwa beim Stummschalten.
    @ViewBuilder func symbolWechsel(_ symbol: String, ruhig: Bool) -> some View {
        if ruhig {
            self
        } else if #available(iOS 17.0, *) {
            contentTransition(.symbolEffect(.replace)).animation(Bewegung.blende, value: symbol)
        } else {
            contentTransition(.opacity).animation(Bewegung.blende, value: symbol)
        }
    }
}

/// Zustand in Worten: blendet weich über. Die Zeilenzahl steht fest, damit darunter nichts rutscht.
private struct Zustandstext: View {
    let text: String
    let ruhig: Bool
    @Environment(\.dynamicTypeSize) private var schriftgrad

    var body: some View {
        ZStack(alignment: .top) {
            Text(verbatim: text)
                .lineLimit(schriftgrad.isAccessibilitySize ? 4 : 2, reservesSpace: true)
                .multilineTextAlignment(.center)
                .id(text)
                .transition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .animation(ruhig ? nil : Bewegung.blende, value: text)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}

/// Farben des Kugelbilds: #32B4FF, #535DF9, #8448FF
private enum SprachFarbe {
    static let blau = Color(red: 50.0 / 255, green: 180.0 / 255, blue: 1)
    static let indigo = Color(red: 83.0 / 255, green: 93.0 / 255, blue: 249.0 / 255)
    static let violett = Color(red: 132.0 / 255, green: 72.0 / 255, blue: 1)
}

/// Wellen hinter der Kugel: beim Zuhören so stark wie der echte Pegel, beim Sprechen gleichmäßig.
/// Reine Verzierung ohne eigenen Platz. Bei Stille klingen sie aus, danach gibt es keinen Taktgeber mehr.
private struct Wellenringe: View {
    let groesse: CGFloat
    let zustand: KugelZustand
    let pegel: Double
    let still: Bool        // reduzierte Bewegung oder App im Hintergrund
    @State private var staerke: Double = 0
    @State private var takt = false
    private static let weite: CGFloat = 1.6
    private static let dauer: Double = 2.8
    private static let farben: [Color] = [SprachFarbe.blau, SprachFarbe.indigo, SprachFarbe.violett]

    // In Stufen, damit nicht jedes Rauschen eine neue Bewegung auslöst
    private var ziel: Double {
        if still { return 0 }
        switch zustand {
        case .spricht: return 0.65
        case .hoert: return pegel < 0.08 ? 0 : 0.3 + 0.7 * min(1, (pegel * 5).rounded(.up) / 5)
        default: return 0
        }
    }

    var body: some View {
        ZStack {
            if takt && !still {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { zeit in
                    ringe(zeit.date.timeIntervalSinceReferenceDate / Self.dauer)
                }
                .transaction { $0.animation = nil }
                .transition(.identity)
            }
        }
        .frame(width: groesse * Self.weite, height: groesse * Self.weite)
        .scaleEffect(0.9 + 0.1 * CGFloat(staerke))
        .opacity(staerke)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { anpassen(ziel) }
        .onChange(of: ziel) { neu in anpassen(neu) }
        .task(id: ziel > 0) {
            guard ziel == 0, takt else { return }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            takt = false
        }
    }

    /// Schnell lauter, langsam leiser: Kurze Sprechpausen flackern nicht.
    private func anpassen(_ neu: Double) {
        if neu > 0 { takt = true }
        let art = Animation.spring(response: neu > staerke ? 0.3 : 1, dampingFraction: 1)
        withAnimation(still ? nil : art) { staerke = neu }
    }

    private func ringe(_ runde: Double) -> some View {
        ZStack {
            ForEach(0..<3, id: \.self) { i in ring(i, weg: (runde + Double(i) / 3).truncatingRemainder(dividingBy: 1)) }
        }
    }

    /// `weg` läuft von 0 (Rand der Kugel) bis 1 (ganz außen, unsichtbar)
    private func ring(_ i: Int, weg: Double) -> some View {
        let innen: CGFloat = 1 / Self.weite
        return Circle()
            .stroke(Self.farben[i].opacity(0.6), lineWidth: 2)
            .scaleEffect(innen + (1 - innen) * CGFloat(weg))
            .opacity((1 - weg) * min(1, weg * 5))
    }
}

/// Kaum merklicher Farbschein. Er wandert sehr langsam und nur, wenn der Zustand wechselt: In Ruhe steht alles.
private struct Sprachschein: View {
    let zustand: KugelZustand
    let still: Bool
    private static let kraft: Double = 0.1

    private var lage: (blau: CGSize, indigo: CGSize, violett: CGSize) {
        switch zustand {
        case .spricht: return (CGSize(width: 110, height: -200), CGSize(width: -120, height: -30), CGSize(width: -70, height: 230))
        case .denkt: return (CGSize(width: 0, height: -260), CGSize(width: 100, height: 40), CGSize(width: -110, height: 190))
        default: return (CGSize(width: -110, height: -170), CGSize(width: 120, height: -60), CGSize(width: 80, height: 250))
        }
    }

    var body: some View {
        let ort = lage
        Color.clear
            .overlay {
                ZStack {
                    fleck(SprachFarbe.blau).offset(ort.blau)
                    fleck(SprachFarbe.indigo).offset(ort.indigo)
                    fleck(SprachFarbe.violett).offset(ort.violett)
                }
                .opacity(zustand == .stumm ? 0.5 : 1)
            }
            .clipped()
            .animation(still ? nil : Animation.easeInOut(duration: 6), value: zustand)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func fleck(_ farbe: Color) -> some View {
        Circle()
            .fill(RadialGradient(colors: [farbe.opacity(Self.kraft), farbe.opacity(0)], center: .center, startRadius: 0, endRadius: 230))
            .frame(width: 460, height: 460)
    }
}

/// Neben dem Zustand auf der Karte: Balken mit dem echten Mikrofonpegel, sonst Punkte. Immer gleich groß.
private struct SprachZeichen: View {
    let zustand: KugelZustand
    let mikro: Bool
    let pegel: Double
    let ruhig: Bool
    private static let gewichte: [Double] = [0.7, 1, 0.85, 0.55]

    var body: some View {
        ZStack {
            if zustand == .hoert && mikro {
                HStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 1.5).fill(Color.accentColor)
                            .frame(width: 3, height: 18)
                            .scaleEffect(y: hoehe(i))
                    }
                }
                .animation(ruhig ? nil : Animation.easeOut(duration: 0.12), value: pegel)
            } else {
                Arbeitspunkte(farbe: .primary, wenigBewegung: ruhig || zustand == .stumm)
                    .opacity(zustand == .stumm ? 0.45 : 1)
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }

    private func hoehe(_ i: Int) -> CGFloat {
        ruhig ? 0.5 : CGFloat(0.22 + 0.78 * min(1, pegel * Self.gewichte[i]))
    }
}

struct SprachModus: View {
    @ObservedObject var m: ChatModell
    let stil: ChatStil
    let schliessen: () -> Void
    var ausKugel = false
    var puls: ((Bool) -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var wenigerBewegung
    @Environment(\.scenePhase) private var phase
    @StateObject private var s = SprachSteuerung()
    // Live über hubai (Antonius 13.12.), sonst der bisherige Weg (Erkennen → Hubai-Chat → Vorlesen)
    @StateObject private var live = LiveSteuerung()
    @State private var mitLive = true
    @State private var schirmGross = false
    @State private var quer = false          // iPhone im Querformat: Da passt nur das Bild
    @Environment(\.dynamicTypeSize) private var schrift

    private var zustand: KugelZustand { mitLive ? live.zustand : s.zustand }
    private var pegel: Double { mitLive ? live.pegel : s.pegel }
    private var ruhe: Bool { wenigerBewegung || stil.wenigBewegung }
    // Der bisherige Weg meldet Dezibel: Raumrauschen liegt dort bei etwa einem Drittel, Live meldet dann fast 0
    private var lautstaerke: Double { mitLive ? live.pegel : max(0, (s.pegel - 0.35) / 0.65) }
    private var liveTextVorhanden: Bool {
        !live.frage.vorschau.isEmpty || !live.antwort.vorschau.isEmpty || !live.auftraege.isEmpty
    }

    private var zustandText: String {
        if mitLive {
            if live.meldung != nil { return "Live-Gespräch gestoppt" }
            if !live.bereit { return "Verbinde mit Hubai Live …" }
            if !live.mikroLiefert && !live.stumm { return "Mikrofon wird geprüft …" }
            switch live.zustand {
            case .hoert: return "Ich höre zu … rede einfach"
            case .denkt: return live.auftraege.values.first.map { "Hubai erledigt: \($0)" } ?? "Hubai denkt nach …"
            case .spricht: return "Hubai spricht · einfach dazwischenreden"
            case .stumm: return "Mikro aus · tippe auf das Mikro"
            case .ruhe: return ""
            }
        }
        switch s.zustand {
        case .hoert: return s.mikroBereit ? "Ich höre zu …" : "Mikrofon startet …"
        case .denkt:
            let jetzt = m.schritte.aktuell?.jetzt ?? ""
            return jetzt.isEmpty ? "Hubai denkt nach …" : jetzt
        case .spricht: return "Hubai spricht · tippen zum Unterbrechen"
        case .stumm: return "Mikro aus · tippe auf die Kugel"
        case .ruhe: return ""
        }
    }

    private var pulsAktiv: Bool {
        ausKugel && phase == .active && !wenigerBewegung && mitLive &&
            live.bereit && live.mikroLiefert && !live.stumm && live.meldung == nil
    }

    /// Was Hubai gerade am PC oder Home-Server zeigt und tut (Entwurf G3)
    private func schirmKarte(_ schirm: LiveSchirm, hoehe: CGFloat) -> some View {
        // Der Chat dahinter kann hell sein, das Vollbild ist immer dunkel: Farben, die sich selbst anpassen
        var farben = stil
        farben.akzent = .accentColor
        farben.fl = Color(uiColor: .secondarySystemBackground)
        farben.rand = Color(uiColor: .separator)
        farben.text = Color(uiColor: .label)
        farben.leise = Color(uiColor: .secondaryLabel)
        return GespraechsSchirm(schirm: schirm, stil: farben, schritte: schrift.isAccessibilitySize ? 0 : hoehe < 700 ? 1 : 3,
                                gross: { schirmGross = true }, schliessen: { live.schirmZu() },
                                sieht: { live.schirmDa(schirm.nr, $0) }, geraet: LiveGeraet.von(schirm.id))
            .frame(maxWidth: 560)
            .auftritt(ruhig: stil.wenigBewegung, anker: .top)
            .id(schirm.nr)
    }

    // Nur der Aufruf über die Startleiste lässt die bisherige Seite sichtbar.
    // Fehler und der alternative Sprachmodus behalten ihre vollständige Ansicht.
    private var gespraechskarte: some View {
        GeometryReader { platz in
            ZStack(alignment: .bottom) {
                Color.black.opacity(0.18).ignoresSafeArea()
                VStack(spacing: 10) {
                    if let schirm = live.schirm { schirmKarte(schirm, hoehe: platz.size.height).layoutPriority(0.5) }
                    if liveTextVorhanden {
                        LiveMitschrift(live: live, hoehe: platz.size.height, kompakt: true, neuesAussehen: m.neuesAussehen, wenigBewegung: stil.wenigBewegung)
                    }
                    HStack(spacing: 8) {
                        Button { live.stummSchalten() } label: {
                            Image(systemName: live.stumm ? "mic.slash.fill" : "mic.fill")
                                .frame(width: 44, height: 44).background(.thinMaterial, in: Circle())
                                .symbolWechsel(live.stumm ? "aus" : "an", ruhig: ruhe)
                        }
                        .disabled(!live.bereit)
                        .accessibilityLabel(live.stumm ? "Mikrofon einschalten" : "Stummschalten")
                        Button { live.kugelTippen() } label: {
                            VStack(spacing: 3) {
                                HStack(spacing: 6) {
                                    SprachZeichen(zustand: live.zustand, mikro: live.mikroLiefert, pegel: live.pegel, ruhig: ruhe)
                                    Text("Hubai Live").font(.subheadline.weight(.semibold))
                                }
                                Zustandstext(text: zustandText, ruhig: ruhe).font(.caption)
                            }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Hubai Live, \(zustandText)")
                        .accessibilityHint("Beim Sprechen zum Unterbrechen tippen")
                        Button { beenden() } label: {
                            Image(systemName: "xmark").font(.body.bold()).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(Color(red: 0.79, green: 0.17, blue: 0.24), in: Circle())
                        }.accessibilityLabel("Gespräch beenden")
                    }.layoutPriority(1)
                }
                .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                .auftritt(ruhig: stil.wenigBewegung, anker: .bottom)
                .padding(.horizontal, 14)
                .padding(.bottom, platz.size.height > 260 ? 84 : 8)
            }
        }
    }

    private var vollbild: some View {
        GeometryReader { platz in
            vollbildInhalt(hoehe: platz.size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .preferredColorScheme(.dark)
    }

    private func vollbildInhalt(hoehe: CGFloat) -> some View {
        let zeigtLive = mitLive && live.meldung == nil
        let eng = zeigtLive && hoehe < 680
        // Mit Live-Karte gehört der Platz dem Bild: Kugel und Mitschrift werden kleiner
        let schirm = zeigtLive ? live.schirm : nil
        let kugel: CGFloat = schirm != nil ? (eng ? 52 : 72) : eng ? 96 : 190
        let luft: CGFloat = schirm != nil ? 12 : eng ? 22 : m.neuesAussehen ? 30 : 44
        return ZStack {
            RadialGradient(colors: m.neuesAussehen
                           ? [Color(red: 0.14, green: 0.20, blue: 0.35), Color(red: 0.055, green: 0.078, blue: 0.125)]
                           : [Color(red: 0.08, green: 0.1, blue: 0.18), Color(red: 0.02, green: 0.03, blue: 0.05)],
                           center: UnitPoint(x: 0.5, y: 0.38), startRadius: 10, endRadius: 520).ignoresSafeArea()
            if m.neuesAussehen {
                Sprachschein(zustand: zustand, still: ruhe || phase != .active).ignoresSafeArea()
            }
            VStack(spacing: 0) {
                HStack {
                    Text(m.istNeu ? "Hubai" : m.titel).font(.subheadline.weight(.semibold)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 24).padding(.top, 14)
                if let schirm {
                    schirmKarte(schirm, hoehe: hoehe).padding(.horizontal, 16).padding(.top, 12).layoutPriority(1)
                }
                Spacer()
                HubaiKugel(groesse: kugel, zustand: zustand, pegel: pegel, ruhig: m.neuesAussehen, wenigBewegung: stil.wenigBewegung)
                    .onTapGesture { if mitLive { live.kugelTippen() } else { s.kugelTippen() } }
                    .accessibilityLabel("Hubai-Kugel")
                    .accessibilityAddTraits(.isButton)
                    .background {
                        if m.neuesAussehen {
                            Wellenringe(groesse: kugel, zustand: zustand, pegel: lautstaerke, still: ruhe || phase != .active)
                        }
                    }
                if m.neuesAussehen {
                    Zustandstext(text: zustandText, ruhig: ruhe)
                        .font(.footnote.weight(.medium)).foregroundColor(.white.opacity(0.86))
                        .padding(.horizontal, 16).padding(.top, luft)
                } else {
                    Text(zustandText).font(.footnote.weight(.medium)).foregroundColor(.white.opacity(0.6))
                        .multilineTextAlignment(.center).padding(.horizontal, 16)
                        .padding(.top, luft).animation(.easeOut, value: zustand)
                }
                if zeigtLive {
                    LiveMitschrift(live: live, hoehe: schirm != nil ? hoehe * 0.6 : hoehe, kompakt: false, neuesAussehen: m.neuesAussehen, wenigBewegung: stil.wenigBewegung)
                        .padding(.horizontal, 24).padding(.vertical, 12)
                } else {
                    weitereSprache
                }
                Spacer()
                HStack(spacing: 28) {
                    knopf(zustand == .stumm ? "mic.slash.fill" : "mic.fill", hinter: Color.white.opacity(zustand == .stumm ? 0.28 : 0.12), name: zustand == .stumm ? "Mikrofon einschalten" : "Stummschalten") { if mitLive { live.stummSchalten() } else { s.stummSchalten() } }
                        .disabled(mitLive && !live.bereit)
                    knopf("xmark", hinter: Color(red: 1, green: 0.27, blue: 0.23), name: "Beenden") { beenden() }
                }
                .padding(.bottom, eng || schirm != nil ? 16 : 40)
            }
        }
    }

    private var weitereSprache: some View {
        let hubaiText = mitLive ? (live.meldung ?? "") : s.hubaiText
        return VStack(spacing: 14) {
            if !mitLive && !s.duText.isEmpty { Text("„\(s.duText)“").font(.body).foregroundColor(.white.opacity(0.85)).multilineTextAlignment(.center).lineLimit(4) }
            if !hubaiText.isEmpty { Text(hubaiText).font(.body.weight(.semibold)).foregroundColor(.white).multilineTextAlignment(.center).lineLimit(6) }
            if mitLive && live.meldung != nil {
                Button("Erneut versuchen") { live.start() }
                    .buttonStyle(.borderedProminent)
                if live.zugriffFehlt {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("iPhone-Einstellungen öffnen", destination: url).foregroundColor(.white)
                    }
                } else {
                    Button("Bisherigen Sprachmodus nutzen") {
                        mitLive = false
                        s.start(m)
                    }.foregroundColor(.white)
                }
            }
        }
        .padding(.horizontal, 32).padding(.top, 18)
        .frame(minHeight: 150, alignment: .top)
    }

    var body: some View {
        ZStack {
            if ausKugel && mitLive && live.meldung == nil { gespraechskarte }
            else { vollbild }
            if schirmGross || quer, mitLive, let schirm = live.schirm {
                GespraechsSchirmGross(schirm: schirm, ruhig: stil.wenigBewegung, zurueck: quer ? nil : { schirmGross = false },
                                      schliessen: { live.schirmZu() }, geraet: LiveGeraet.von(schirm.id))
                    .id(schirm.nr)
            }
        }
        .background(GeometryReader { platz in
            Color.clear
                .onAppear { gedreht(platz.size) }
                .onChange(of: platz.size) { neu in gedreht(neu) }
        })
        .onChange(of: live.schirm == nil) { zu in if zu { schirmGross = false; LiveGeraet.gespraechVorbei() } }
        .onChange(of: pulsAktiv) { aktiv in puls?(aktiv) }
        .onAppear {
            Weckwort.shared.pause()
            Vorleser.shared.stopp()
            mitLive = true
            live.start()
        }
        .onDisappear { puls?(false); live.ende(); s.ende(); LiveGeraet.gespraechVorbei(); Weckwort.shared.weiter() }
    }

    /// Quer zeigt gleich „Groß“, zurückgedreht steht wieder das Gespräch da. Ein iPad hat auch quer Platz für beides.
    private func gedreht(_ g: CGSize) {
        quer = g.width > g.height && g.height < 500
        if quer { schirmGross = false }
    }

    /// Nach einem Live-Gespräch steht die Mitschrift als Chat „Live-Gespräch …“ da: den zeigen
    private func beenden() {
        puls?(false)
        let id = mitLive ? live.chatID : nil
        live.ende(); s.ende()
        if !ausKugel, let id = id { m.wechseln(id, titel: "Live-Gespräch") }
        schliessen()
    }

    private func knopf(_ sym: String, hinter: Color, name: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: sym).font(.system(size: 24, weight: .semibold)).foregroundColor(.white).frame(width: 64, height: 64).background(Circle().fill(hinter))
                .symbolWechsel(sym, ruhig: ruhe || !m.neuesAussehen)
        }
        .accessibilityLabel(name)
        .nachgeben(m.neuesAussehen, ruhig: stil.wenigBewegung)
    }
}
