import SwiftUI

// Symbol und Farbe eines Chats, Projekts oder Threads selbst aussuchen (Antonius 25.12.: „kleine Icons in verschiedenen Farben“,
// viel größere Auswahl). Sonst vergibt Hubai sie von selbst. Die Auswahl kommt von hubai, neue Symbole brauchen kein Update.

/// Wessen Symbol er gerade ändert
struct SymbolZiel: Identifiable, Equatable {
    enum Art: String { case chat, projekt, thread }
    let art: Art
    let id: String          // Threads: „projekt:<pid>/<tid>“
    let titel: String
    let zeichen: Zeichen?
}

struct SymbolAuswahl: Equatable {
    struct Symbol: Identifiable, Equatable { let id: String; let name: String; let weg: Path }
    struct Gruppe: Identifiable, Equatable { let name: String; let symbole: [Symbol]; var id: String { name } }
    struct Farbe: Identifiable, Equatable { let id: String; let name: String; let hell: String; let dunkel: String }
    let gruppen: [Gruppe]
    let farben: [Farbe]

    /// Was sich nicht zeichnen lässt, fehlt in der Auswahl. Bleibt nichts übrig, gibt es keine.
    init?(_ j: [String: Any]) {
        let wege = Zeichen.wege(j["zeichen_pfade"])
        gruppen = (j["gruppen"] as? [[String: Any]] ?? []).compactMap { g in
            let symbole = (g["zeichen"] as? [[String: Any]] ?? []).compactMap { z -> Symbol? in
                guard let id = z["id"] as? String, let weg = wege[id] else { return nil }
                return Symbol(id: id, name: z["name"] as? String ?? "Symbol", weg: weg)
            }
            return symbole.isEmpty ? nil : Gruppe(name: g["name"] as? String ?? "", symbole: symbole)
        }
        farben = (j["farben"] as? [[String: Any]] ?? []).compactMap { f in
            guard let id = f["id"] as? String, let paar = f["farbe"] as? [String], paar.count == 2, paar.allSatisfy({ Grund.ui($0) != nil }) else { return nil }
            return Farbe(id: id, name: f["name"] as? String ?? "Farbe", hell: paar[0], dunkel: paar[1])
        }
        if gruppen.isEmpty || farben.isEmpty { return nil }
    }

    func symbol(_ id: String?) -> Symbol? { gruppen.lazy.flatMap(\.symbole).first { $0.id == id } }
    /// hubai schickt am Eintrag nur das Farbpaar
    func farbe(von z: Zeichen?) -> Farbe? {
        farben.first { $0.hell.caseInsensitiveCompare(z?.hell ?? "") == .orderedSame && $0.dunkel.caseInsensitiveCompare(z?.dunkel ?? "") == .orderedSame }
    }
}

struct SymbolBlatt: View {
    let ziel: SymbolZiel
    let stil: ChatStil
    let geaendert: () -> Void
    @State private var auswahl: SymbolAuswahl?
    @State private var symbol: String?      // nil: noch nichts Neues gewählt
    @State private var farbe: String?
    @State private var speichert = false
    @State private var fehler: String?
    @Environment(\.dismiss) private var schliessen
    @ScaledMetric(relativeTo: .body) private var groesse: CGFloat = 26

    /// In dieser Farbe steht gerade alles da
    private var paar: (hell: String, dunkel: String) {
        let f = auswahl?.farben.first { $0.id == farbe }
        return (f?.hell ?? ziel.zeichen?.hell ?? auswahl?.farben.first?.hell ?? "", f?.dunkel ?? ziel.zeichen?.dunkel ?? auswahl?.farben.first?.dunkel ?? "")
    }
    /// So sähe es mit seiner Wahl aus
    private var vorschau: Zeichen? {
        guard let weg = auswahl?.symbol(symbol)?.weg ?? ziel.zeichen?.weg else { return nil }
        return Zeichen(id: symbol ?? ziel.zeichen?.id ?? "", weg: weg, hell: paar.hell, dunkel: paar.dunkel)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 12) {
                        if let vorschau { ZeichenBild.Feld(zeichen: vorschau, hell: stil.hell, groesse: groesse * 40 / 26) }
                        Text(verbatim: ziel.titel).font(.headline).foregroundColor(stil.text).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    if let fehler { Text(verbatim: fehler).font(.subheadline).foregroundColor(.red).fixedSize(horizontal: false, vertical: true) }
                    if let auswahl { farbReihe(auswahl); symbolGruppen(auswahl) }
                    else if fehler != nil { Button("Nochmal") { Task { await laden() } }.frame(minHeight: 44) }
                    else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            .navigationTitle("Symbol")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { schliessen() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { fertig() }.disabled(speichert || auswahl == nil)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Hubai aussuchen lassen") { sichern(["zeichen": NSNull(), "farbe": NSNull()]) }.disabled(speichert || auswahl == nil)
                }
            }
        }
        .tint(stil.akzent)
        .presentationDetents([.medium, .large])
        .modifier(BlattGrund(stil: stil))
        .interactiveDismissDisabled(speichert)
        .task { await laden() }
    }

    private func farbReihe(_ a: SymbolAuswahl) -> some View {
        let gewaehlt = farbe ?? a.farbe(von: ziel.zeichen)?.id
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 4)], alignment: .leading, spacing: 4) {
            ForEach(a.farben) { f in
                Button { farbe = f.id } label: {
                    Circle().fill(Color(uiColor: Grund.ui(stil.hell ? f.hell : f.dunkel) ?? .gray)).frame(width: 28, height: 28)
                        .padding(4).overlay(Circle().stroke(gewaehlt == f.id ? stil.text : .clear, lineWidth: 2))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
                .accessibilityLabel(Text(verbatim: f.name)).accessibilityAddTraits(gewaehlt == f.id ? .isSelected : [])
            }
        }
    }

    private func symbolGruppen(_ a: SymbolAuswahl) -> some View {
        let gewaehlt = symbol ?? ziel.zeichen?.id, farben = paar
        return LazyVStack(alignment: .leading, spacing: 14) {
            // Ein von Hubai selbst gezeichnetes steht nicht in der Auswahl. So kommt er auch dahin zurück.
            if let eigen = ziel.zeichen, a.symbol(eigen.id) == nil {
                gruppe("Von Hubai gezeichnet", [SymbolAuswahl.Symbol(id: eigen.id, name: "Von Hubai gezeichnet", weg: eigen.weg)], gewaehlt, farben)
            }
            ForEach(a.gruppen) { g in gruppe(g.name, g.symbole, gewaehlt, farben) }
        }
    }

    private func gruppe(_ name: String, _ symbole: [SymbolAuswahl.Symbol], _ gewaehlt: String?, _ farben: (hell: String, dunkel: String)) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !name.isEmpty { Text(verbatim: name).font(.footnote.weight(.semibold)).foregroundColor(stil.leise).accessibilityAddTraits(.isHeader) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: max(48, groesse + 22)), spacing: 6)], spacing: 6) {
                ForEach(symbole) { s in
                    Button { symbol = s.id } label: {
                        ZeichenBild(zeichen: Zeichen(id: s.id, weg: s.weg, hell: farben.hell, dunkel: farben.dunkel), hell: stil.hell, groesse: groesse)
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 14, style: .continuous).fill(gewaehlt == s.id ? stil.fl2 : .clear))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
                    .accessibilityLabel(Text(verbatim: s.name)).accessibilityAddTraits(gewaehlt == s.id ? .isSelected : [])
                }
            }
        }
    }

    private func laden() async {
        fehler = nil
        do {
            let j = try await HubaiAPI.post("zeichen-auswahl", [:])
            auswahl = SymbolAuswahl(j)
            if auswahl == nil { fehler = "Die Auswahl kam nicht an." }
        } catch { if !Task.isCancelled { fehler = error.localizedDescription } }
    }

    /// Nur was er wirklich geändert hat, geht an hubai.
    private func fertig() {
        var neu: [String: Any] = [:]
        if let symbol, symbol != ziel.zeichen?.id { neu["zeichen"] = symbol }
        if let farbe, farbe != auswahl?.farbe(von: ziel.zeichen)?.id { neu["farbe"] = farbe }
        if neu.isEmpty { schliessen() } else { sichern(neu) }
    }

    private func sichern(_ neu: [String: Any]) {
        guard !speichert else { return }
        speichert = true; fehler = nil
        Task {
            defer { speichert = false }
            do {
                _ = try await HubaiAPI.post("zeichen-setzen", neu.merging(["art": ziel.art.rawValue, "id": ziel.id]) { a, _ in a })
                geaendert()
                schliessen()
            } catch { fehler = HubaiAPI.ohneAntwort(error) ? "Nicht bestätigt, keine Verbindung. Bitte noch einmal." : error.localizedDescription }
        }
    }
}

/// „Symbol ändern“ für Zeilen, die sonst kein Menü haben. Kann hubai es noch nicht, gibt es auch kein leeres Menü.
struct SymbolMenue: ViewModifier {
    let titel: String
    let da: Bool
    let tun: () -> Void
    @ViewBuilder func body(content: Content) -> some View {
        if da {
            content.contextMenu {
                Section { Button(action: tun) { Label("Symbol ändern", systemImage: "paintpalette") } } header: { Text(verbatim: titel) }
            }
        } else { content }
    }
}
