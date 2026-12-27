import SwiftUI

// Was ein Chat im Projekt zusätzlich zeigt (Antonius 25.12.: eine Ansicht für jeden Chat): Checkliste und Schritte
// eines Threads als Blatt. Dazu die letzten Chats unter einem leeren.

/// Reaktionen und Teilen stehen im Menü als eine Reihe Symbole.
struct SymbolReihe: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *) { content.controlGroupStyle(.compactMenu) } else { content }
    }
}

/// Die letzten drei Chats unter einem leeren, „Alle“ öffnet die Chatliste.
@MainActor
struct LetzteChats: View {
    let stil: ChatStil
    let oeffnen: (String, String) -> Void
    let alle: () -> Void
    @State private var chats: [ChatEintrag] = []

    var body: some View {
        VStack(spacing: 0) {
            if !chats.isEmpty {
                HStack {
                    Text("Zuletzt").font(.footnote.weight(.medium)).foregroundColor(stil.leise)
                    Spacer(minLength: 0)
                    Button(action: alle) {
                        Text("Alle").font(.footnote.weight(.semibold)).foregroundColor(stil.akzent)
                            .frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
                    }
                    .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
                    .accessibilityLabel("Alle Chats")
                }
                ForEach(Array(chats.enumerated()), id: \.element.id) { i, c in
                    ListenZeile(titel: c.titel, marken: c.marken, stil: stil) { oeffnen(c.id, c.titel) }
                        .auftritt(i + 1, ruhig: stil.wenigBewegung)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .task {
            guard let j = try? await HubaiAPI.post("chats", [:]), !Task.isCancelled else { return }
            chats = Array(ChatListe.eintraege(j).prefix(3))
        }
    }
}

/// Checkliste eines Threads
@MainActor
struct ChecklisteBlatt: View {
    @ObservedObject var modell: ChatModell
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        let punkte = modell.team?.punkte ?? []
        NavigationStack {
            List(punkte.indices, id: \.self) { i in
                let p = punkte[i]
                Label {
                    Text(verbatim: p.text).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: p.stand == "fertig" ? "checkmark.circle.fill" : p.stand == "laeuft" ? "circle.dotted" : "circle")
                        .foregroundColor(p.stand == "fertig" ? .green : p.stand == "laeuft" ? .accentColor : .secondary)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(p.stand == "fertig" ? "fertig" : p.stand == "laeuft" ? "läuft" : "offen")
            }
            .listStyle(.plain)
            .navigationTitle("Checkliste")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Meldungen geben den zuletzt bestätigten Stand wieder, auch wenn sie älter sind.
@MainActor
struct PruefverlaufBlatt: View {
    @ObservedObject var modell: ChatModell
    let stil: ChatStil
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            let meldungen = modell.frischerStand(am: Date())?.bauStand ?? []
            List(meldungen.indices, id: \.self) { i in
                let meldung = meldungen[i]
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: meldung.titel).font(.headline)
                    Text(verbatim: meldung.phase)
                    Text(verbatim: meldung.ort + " · " + meldung.zeit.formatted(date: .abbreviated, time: .shortened))
                        .font(.footnote).foregroundColor(.secondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .listStyle(.plain)
            .overlay {
                if meldungen.isEmpty {
                    Text("Gerade keine aktuellen Meldungen").foregroundColor(.secondary).padding()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let nummer = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
                   !nummer.isEmpty {
                    Text("Auf diesem iPhone installiert · Build " + nummer)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                        .background(.bar)
                }
            }
            .navigationTitle("Zuletzt gemeldet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
        }
        .presentationDetents([.medium, .large])
        .modifier(BlattGrund(stil: stil))
    }
}

/// Was ein Thread gerade auf hubai tut
@MainActor
struct ThreadSchritteBlatt: View {
    @ObservedObject var modell: ChatModell
    @Environment(\.dismiss) private var schliessen
    @State private var schritte: [Schritt] = []
    @State private var hinweis = "Lädt …"

    private struct Schritt: Equatable { let name: String; let was: String }

    var body: some View {
        NavigationStack {
            ScrollViewReader { leser in
                List {
                    if schritte.isEmpty { Text(hinweis).foregroundColor(.secondary) }
                    ForEach(Array(schritte.enumerated()), id: \.offset) { i, s in
                        VStack(alignment: .leading, spacing: 2) {
                            if !s.name.isEmpty { Text(verbatim: s.name).font(.caption.weight(.semibold)).foregroundColor(.secondary) }
                            Text(verbatim: s.was).font(s.name.isEmpty ? .body : .footnote.monospaced()).lineLimit(s.name.isEmpty ? nil : 2)
                        }
                        .id(i)
                        .accessibilityElement(children: .combine)
                    }
                }
                .listStyle(.plain)
                .onChange(of: schritte.count) { n in if n > 0 { leser.scrollTo(n - 1, anchor: .bottom) } }
            }
            .navigationTitle("Schritte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
        }
        .presentationDetents([.medium, .large])
        .task { await beobachten() }
    }

    private func beobachten() async {
        guard let pid = modell.ort.pid, let tid = modell.ort.tid else { return }
        while !Task.isCancelled {
            let j = try? await HubaiAPI.post("projekt-live", ["pid": pid, "tid": tid])
            guard !Task.isCancelled else { return }
            if let j {
                let neu = (j["schritte"] as? [[String: Any]] ?? []).compactMap { s in
                    (s["was"] as? String).map { Schritt(name: s["art"] as? String == "text" ? "" : s["name"] as? String ?? "", was: $0) }
                }
                let laeuft = j["laeuft"] as? Bool == true
                if !neu.isEmpty && neu != schritte { schritte = neu }
                hinweis = laeuft ? "Noch keine Schritte" : "Gerade läuft hier nichts."
                if !laeuft { return } // was er gerade liest, bleibt stehen
            } else if schritte.isEmpty { hinweis = "Gerade keine Verbindung. Es geht von selbst weiter." }
            do { try await Task.sleep(nanoseconds: 2_500_000_000) } catch { return }
        }
    }
}
