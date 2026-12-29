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
    let auswahlErlaubt: Bool
    let rueckweg: ChatModell.UniversumZiel?
    let zeigen: (ChatModell.Punktwahl) -> Void
    @State private var markiert: ChatModell.Punktwahl?
    @AccessibilityFocusState private var stimme: Int?
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        let passt = rueckweg.map { $0.stand == modell.menueStand && !modell.gesperrt } ?? true
        let punkte = passt ? (modell.team?.punkte ?? []) : []
        // Die verzögert erzeugten Zeilen müssen zur selben Liste gehören
        // wie ihre Schaltflächen, auch bei einer Änderung beim Scrollen.
        let wahlen = punkte.indices.map { auswahlErlaubt ? modell.punktwahl($0) : nil }
        NavigationStack {
            ScrollViewReader { leser in
                List(punkte.indices, id: \.self) { i in
                    let p = punkte[i]
                    let stand = modell.checkStand(p)
                    let ausgewaehlt = markiert != nil && markiert == wahlen[i]
                    HStack {
                        Label {
                            Text(verbatim: p.text).fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: stand == "fertig" ? "checkmark.circle.fill" : stand == "laeuft" ? "circle.dotted" : "circle")
                                .foregroundColor(stand == "fertig" ? .green : stand == "laeuft" ? .accentColor : .secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(stand == "fertig" ? "fertig" : stand == "laeuft" ? "läuft" : "offen")
                        .accessibilityAddTraits(ausgewaehlt ? .isSelected : [])
                        .accessibilityFocused($stimme, equals: i)
                        if let wahl = wahlen[i] {
                            Spacer(minLength: 0)
                            Button { zeigen(wahl) } label: {
                                Image(systemName: "sparkles")
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Punkt \(wahl.position) im Universum zeigen")
                            .accessibilityHint("Zeigt nur die Nummer im aktuellen Thread")
                        }
                    }
                    .id(i)
                    .listRowBackground(ausgewaehlt ? Color.mint.opacity(0.14) : nil)
                }
                .listStyle(.plain)
                .onAppear {
                    guard let rueckweg else { return }
                    defer { modell.rueckkehrVerwerfen(ziel: rueckweg.id) }
                    guard auswahlErlaubt, rueckweg.stand == modell.menueStand,
                          let wahl = modell.rueckkehrNehmen(ziel: rueckweg.id, sichtbar: wahlen) else { return }
                    let index = wahl.position - 1
                    markiert = wahl
                    leser.scrollTo(index, anchor: .center)
                    stimme = index
                }
            }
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
    let wechselErlaubt: Bool
    let zeigen: (ChatStand) -> Void
    @Environment(\.dismiss) private var schliessen
    @State private var anzeige = ThreadSchrittStand()
    @State private var versuch = 0
    @State private var ziel: ChatStand

    init(modell: ChatModell, wechselErlaubt: Bool, zeigen: @escaping (ChatStand) -> Void) {
        self.modell = modell
        self.wechselErlaubt = wechselErlaubt
        self.zeigen = zeigen
        _ziel = State(initialValue: modell.menueStand)
    }

    private var passt: Bool { !modell.gesperrt && modell.menueStand == ziel }

    var body: some View {
        let schritte = passt ? anzeige.schritte : []
        NavigationStack {
            ScrollViewReader { leser in
                List {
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
                .safeAreaInset(edge: .top, spacing: 0) {
                    if passt, let hinweis = anzeige.hinweis {
                        VStack(spacing: 4) {
                            Text(verbatim: hinweis).foregroundColor(.secondary)
                            if anzeige.erneut {
                                Button("Erneut versuchen") {
                                    anzeige.neuVersuchen()
                                    versuch += 1
                                }
                                .frame(minHeight: 44)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.bar)
                    }
                }
                .onChange(of: schritte.count) { n in if n > 0 { leser.scrollTo(n - 1, anchor: .bottom) } }
            }
            .navigationTitle("Schritte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if passt && modell.universumErlaubt(ziel) {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button { zeigen(ziel) } label: {
                            Image(systemName: "sparkles")
                                .frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("Thread im Universum zeigen")
                        .disabled(!wechselErlaubt)
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onChange(of: passt) { if !$0 { schliessen() } }
        .task(id: versuch) { await beobachten() }
    }

    private func beobachten() async {
        guard passt, let pid = modell.ort.pid, let tid = modell.ort.tid else { schliessen(); return }
        while !Task.isCancelled && passt {
            let j = try? await HubaiAPI.post("projekt-live", ["pid": pid, "tid": tid], frist: 20)
            guard !Task.isCancelled, passt, let pause = anzeige.uebernehmen(j) else { return }
            do { try await Task.sleep(nanoseconds: pause) } catch { return }
        }
    }
}

/// Ein Hinweis zum aktuellen Abruf bleibt unabhängig von den zuletzt gelesenen Schritten sichtbar.
private struct ThreadSchrittStand {
    struct Schritt: Equatable { let name: String; let was: String }
    private(set) var schritte: [Schritt] = []
    private(set) var hinweis: String? = "Lädt …"
    private var seit: Double?
    private var fehler = 0
    var erneut: Bool { fehler >= 3 }

    mutating func neuVersuchen() {
        fehler = 0
        hinweis = "Lädt …"
    }

    private mutating func nichtAbrufbar() -> UInt64? {
        fehler += 1
        hinweis = erneut ? "Der Stand ist gerade nicht abrufbar." : "Der Stand ist gerade nicht abrufbar. Neuer Versuch folgt …"
        return erneut ? nil : UInt64(fehler) * 2_000_000_000
    }

    /// Wartezeit bis zur nächsten Abfrage. Bei Ende oder nach drei Fehlern endet die Schleife.
    mutating func uebernehmen(_ antwort: [String: Any]?) -> UInt64? {
        func flag(_ wert: Any?) -> Bool? {
            guard let n = wert as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
            return n.boolValue
        }
        guard let j = antwort, let laeuft = flag(j["laeuft"]) else { return nichtAbrufbar() }
        if !laeuft {
            fehler = 0
            hinweis = "Gerade läuft hier nichts."
            return nil
        }
        guard let abruf = flag(j["abrufWartet"]), let ja = flag(j["wartetAufEigenesJa"]),
              let liste = j["schritte"] as? [[String: Any]] else { return nichtAbrufbar() }
        var neu: [Schritt] = []
        for s in liste {
            guard let was = s["was"] as? String else { return nichtAbrufbar() }
            if s["art"] as? String == "text" {
                neu.append(Schritt(name: "", was: was))
            } else if s["art"] as? String == "werkzeug", let name = s["name"] as? String {
                neu.append(Schritt(name: name, was: was))
            } else { return nichtAbrufbar() }
        }
        let start = (j["seit"] as? NSNumber)?.doubleValue
        if j["seit"] != nil, flag(j["seit"]) != nil || start?.isFinite != true { return nichtAbrufbar() }
        if start != seit { schritte = []; seit = start }
        fehler = 0
        if ja || abruf {
            hinweis = ja ? "Wartet auf dein Ja" : "Stand nicht bestätigt. Abruf wird wiederholt …"
            return 5_000_000_000
        }
        if neu != schritte { schritte = neu }
        hinweis = neu.isEmpty ? "Noch keine Schritte" : nil
        return 2_500_000_000
    }
}
