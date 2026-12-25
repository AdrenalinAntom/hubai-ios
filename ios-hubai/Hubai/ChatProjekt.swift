import SwiftUI

// Was ein Chat im Projekt zusätzlich zeigt (Antonius 25.12.: eine Ansicht für jeden Chat): gestartete Threads als Karte,
// Checkliste und Schritte als Blatt. Dazu die letzten Chats unter einem leeren.

/// Rückt etwas unter oder über einer Antwort so weit ein wie ihre Blase neben der Kugel.
private struct AntwortEinzug: ViewModifier {
    @Environment(\.dynamicTypeSize) private var schrift
    let neu: Bool
    func body(content: Content) -> some View { content.padding(.leading, neu && schrift <= .large ? 30 : 0) }
}

/// Gut, Nicht gut und Teilen stehen im Menü als eine Reihe Symbole.
struct SymbolReihe: ViewModifier {
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *) { content.controlGroupStyle(.compactMenu) } else { content }
    }
}

extension View {
    func antwortEinzug(_ stil: ChatStil) -> some View { modifier(AntwortEinzug(neu: stil.neu)) }
}

/// Threads, die der Koordinator an dieser Stelle gestartet hat. Ein Tipp öffnet den Thread in derselben Ansicht.
struct ThreadKarte: View {
    let threads: [ThreadZeile]
    let stil: ChatStil
    let oeffnen: (ThreadZeile) -> Void

    var body: some View {
        let form = RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous)
        VStack(spacing: 0) {
            ForEach(threads) { t in
                if t.id != threads.first?.id { Rectangle().fill(stil.rand).frame(height: 0.5).padding(.leading, 46) }
                Button { oeffnen(t) } label: {
                    HStack(spacing: 10) {
                        Group {
                            if t.arbeitet && !t.frage { Arbeitspunkte(farbe: stil.akzent, wenigBewegung: stil.wenigBewegung) }
                            else { Image(systemName: t.symbol).font(.body).foregroundColor(t.frage ? .orange : t.stand == "fertig" ? .green : stil.leise) }
                        }
                        .frame(width: 24)
                        Text(t.titel).font(.subheadline.weight(.medium)).foregroundColor(stil.text).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Text(t.zeile).font(.caption).monospacedDigit().foregroundColor(stil.leise).lineLimit(1).fixedSize()
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundColor(stil.leise)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Thread \(t.titel), \(t.zeile)"))
                .accessibilityAddTraits(.isButton)
            }
        }
        .background(form.fill(stil.fl))
        .overlay(form.stroke(stil.rand, lineWidth: 0.5))
        .padding(.trailing, 24)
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
                    Button { oeffnen(c.id, c.titel) } label: {
                        HStack(spacing: 10) {
                            Text(verbatim: c.titel).font(.body).foregroundColor(stil.text).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(KiFarbe.wann(c.zeit)).font(.caption).monospacedDigit().foregroundColor(stil.leise)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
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
