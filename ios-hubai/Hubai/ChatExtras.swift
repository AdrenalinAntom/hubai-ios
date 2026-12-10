// Seitenleiste mit allen Chats (Entwurf H3) und Sprachmodus (Entwurf H4) für den nativen Hubai-Chat.
// Antonius 03.12.: „direkt in den neuen Chat … und die ganzen anderen Chats da hat, so wie hier bei Claude“
// und „das Vorlesen … wenn ich jetzt hier bei Claude ein Audio mache, finde ich super“.
import UIKit
import SwiftUI
import Combine

// MARK: - Hubai-Kugel (Knopf, neuer Chat, Sprachmodus)

enum KugelZustand { case ruhe, hoert, denkt, spricht, stumm }

struct HubaiKugel: View {
    let groesse: CGFloat
    var zustand: KugelZustand = .ruhe
    var pegel: Double = 0

    private func atmen(_ t: Double) -> Double {
        switch zustand {
        case .spricht: return 0.06 * sin(t * 7) + 0.04 * sin(t * 11.3)
        case .ruhe: return 0.025 * sin(t * 1.6)
        case .denkt: return 0.03 * sin(t * 3)
        default: return 0
        }
    }

    var body: some View {
        TimelineView(.animation) { kontext in
            let t = kontext.date.timeIntervalSinceReferenceDate
            let skala: CGFloat = 1 + CGFloat(atmen(t)) + (zustand == .hoert ? CGFloat(pegel) * 0.28 : 0)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.72, green: 0.83, blue: 1), Color(red: 0.3, green: 0.55, blue: 1), Color(red: 0.48, green: 0.3, blue: 1), Color(red: 0.16, green: 0.1, blue: 0.36)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: groesse * 0.75))
                if zustand == .denkt {
                    Circle().trim(from: 0, to: 0.3)
                        .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: max(2, groesse * 0.025), lineCap: .round))
                        .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 1.2) / 1.2 * 360))
                        .padding(-groesse * 0.06)
                }
                Circle().fill(RadialGradient(colors: [Color.white.opacity(0.35), Color.clear], center: UnitPoint(x: 0.3, y: 0.25), startRadius: 0, endRadius: groesse * 0.35))
            }
            .frame(width: groesse, height: groesse)
            .scaleEffect(skala)
            .shadow(color: Color(red: 0.42, green: 0.45, blue: 1).opacity(zustand == .stumm ? 0.15 : 0.55), radius: groesse * 0.35)
            .opacity(zustand == .stumm ? 0.55 : 1)
            .animation(.easeOut(duration: 0.12), value: pegel)
        }
    }
}

// MARK: - Seitenleiste (H3)

struct ChatEintrag: Identifiable, Equatable {
    let id: String
    let titel: String
    let zeit: Date
    let projekt: String?
    let angeheftet: Bool
    let treffer: String?
    var ki: String? = nil
}

/// Ein laufender Lauf aus dem gemeinsamen Strom (/z/live): Chat, Projekt oder Zeitplan (Entwurf U2 „Läuft gerade“)
struct LaufKurz: Identifiable, Equatable {
    let id: String
    let titel: String
    let ki: String
    let schritt: String
    let chat: String?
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
    @Published var projekte: [(String, String)] = []
    @Published var treffer: [ChatEintrag]?
    @Published var laeufe: [LaufKurz] = []

    static func eintraege(_ j: [String: Any]) -> [ChatEintrag] {
        (j["gespraeche"] as? [[String: Any]] ?? []).compactMap { g in
            guard let id = g["id"] as? String else { return nil }
            return ChatEintrag(id: id, titel: g["titel"] as? String ?? "Chat", zeit: Date(timeIntervalSince1970: (g["zeit"] as? Double ?? 0) / 1000), projekt: g["projekt"] as? String, angeheftet: g["angeheftet"] != nil && !(g["angeheftet"] is NSNull), treffer: g["treffer"] as? String, ki: g["ki"] as? String)
        }
    }

    func laden() async {
        if let j = try? await HubaiAPI.post("chats", [:]) {
            chats = Self.eintraege(j)
            laeuft = Set(j["laeuft"] as? [String] ?? [])
        }
        if let j = try? await HubaiAPI.post("projekte", [:]) {
            projekte = (j["projekte"] as? [[String: Any]] ?? []).compactMap { p in (p["id"] as? String).map { ($0, p["name"] as? String ?? "Projekt") } }
        }
        if let j = try? await HubaiAPI.post("live", [:]) {
            let roh = j["laeufe"] as? [[String: Any]] ?? []
            var l: [LaufKurz] = []
            for x in roh {
                guard let id = x["id"] as? String else { continue }
                let schritte = x["schritte"] as? [[String: Any]] ?? []
                let ziel = x["ziel"] as? [String: Any] ?? [:]
                let chat: String? = (ziel["b"] as? String) == "hubai" ? (ziel["id"] as? String) : nil
                l.append(LaufKurz(id: id, titel: x["titel"] as? String ?? "Hubai arbeitet", ki: x["ki"] as? String ?? "", schritt: schritte.last?["text"] as? String ?? "", chat: chat))
            }
            laeufe = l
        }
    }

    func suchen(_ q: String) async {
        let s = q.trimmingCharacters(in: .whitespaces)
        guard s.count >= 2 else { treffer = nil; return }
        treffer = chats.filter { $0.titel.localizedCaseInsensitiveContains(s) }
        if let j = try? await HubaiAPI.post("chats", ["suche": s]) {
            let l = Self.eintraege(j)
            if !l.isEmpty { treffer = l }
        }
    }

    func anheften(_ c: ChatEintrag) async { _ = try? await HubaiAPI.post("chat-anheften", ["id": c.id, "an": !c.angeheftet]); await laden() }
    func umbenennen(_ c: ChatEintrag, _ t: String) async { _ = try? await HubaiAPI.post("chat-umbenennen", ["id": c.id, "titel": t]); await laden() }
    func loeschen(_ c: ChatEintrag) async { _ = try? await HubaiAPI.post("chat-loeschen", ["id": c.id]); await laden() }
}

struct ChatSeitenleiste: View {
    let stil: ChatStil
    let aktuell: String
    let laeuftHier: Bool
    let waehlen: (String, String) -> Void
    let sprachmodus: () -> Void
    let gehe: ([String: Any]) -> Void
    let schliessen: () -> Void
    @StateObject private var liste = ChatListe()
    @State private var suche = ""
    @State private var umbenennen: ChatEintrag?
    @State private var neuerName = ""
    @State private var loeschen: ChatEintrag?
    @FocusState private var suchFokus: Bool

    private var gruppen: [(String, [ChatEintrag])] {
        let k = Calendar.current
        let l = liste.chats
        var g: [(String, [ChatEintrag])] = []
        let an = l.filter { $0.angeheftet }
        if !an.isEmpty { g.append(("ANGEHEFTET", an)) }
        let rest = l.filter { !$0.angeheftet }
        let heute = rest.filter { k.isDateInToday($0.zeit) }
        let gestern = rest.filter { k.isDateInYesterday($0.zeit) }
        let woche = rest.filter { !k.isDateInToday($0.zeit) && !k.isDateInYesterday($0.zeit) && $0.zeit > Date().addingTimeInterval(-7 * 86400) }
        let frueher = rest.filter { $0.zeit <= Date().addingTimeInterval(-7 * 86400) && !k.isDateInYesterday($0.zeit) }
        if !heute.isEmpty { g.append(("HEUTE", heute)) }
        if !gestern.isEmpty { g.append(("GESTERN", gestern)) }
        if !woche.isEmpty { g.append(("LETZTE 7 TAGE", woche)) }
        if !frueher.isEmpty { g.append(("FRÜHER", frueher)) }
        return g
    }

    var body: some View {
        let breite = min(330, UIScreen.main.bounds.width * 0.84)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundColor(stil.leise)
                TextField("Chats durchsuchen", text: $suche).focused($suchFokus).foregroundColor(stil.text).submitLabel(.search)
                if !suche.isEmpty { Button { suche = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(stil.leise) } }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(stil.fl2))
            .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let t = liste.treffer {
                        abschnitt("TREFFER")
                        if t.isEmpty { Text("Nichts gefunden").font(.subheadline).foregroundColor(stil.leise).padding(16) }
                        ForEach(t) { c in chatZeile(c) }
                    } else {
                        aktion("square.and.pencil", "Neuer Chat", Color(red: 0.3, green: 0.55, blue: 1)) { waehlen("neu", "") }
                        aktion("waveform", "Sprachmodus", Color(red: 0.96, green: 0.65, blue: 0.14)) { sprachmodus() }
                        aktion("bolt.fill", "Live & Verlauf", Color(red: 0.24, green: 0.84, blue: 0.55)) { gehe(["b": "live", "hb": 1]) }
                        if !liste.laeufe.isEmpty {
                            abschnitt("LÄUFT GERADE")
                            ForEach(liste.laeufe) { l in laufZeile(l) }
                        }
                        if !liste.projekte.isEmpty {
                            abschnitt("PROJEKTE")
                            ForEach(Array(liste.projekte.prefix(6).enumerated()), id: \.offset) { i, p in
                                aktion("folder.fill", p.1, BalkenAnsicht.farben[(i + 1) % BalkenAnsicht.farben.count]) { gehe(["b": "projekte", "pid": p.0]) }
                            }
                        }
                        ForEach(gruppen, id: \.0) { g in
                            abschnitt(g.0)
                            ForEach(g.1) { c in chatZeile(c) }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            Divider().overlay(stil.rand)
            HStack(spacing: 18) {
                Button { gehe(["b": "start"]) } label: { Label("Zur App", systemImage: "house").font(.subheadline.weight(.medium)).foregroundColor(stil.text) }
                Spacer()
                Button { gehe(["b": "aussehen"]) } label: { Image(systemName: "paintbrush").foregroundColor(stil.leise) }.accessibilityLabel("Aussehen")
                Button { gehe(["b": "hubai"]) } label: { Image(systemName: "square.grid.2x2").foregroundColor(stil.leise) }.accessibilityLabel("Hubai: Chats, Projekte, Live")
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .frame(width: breite)
        .frame(maxHeight: .infinity)
        .background(stil.bg.ignoresSafeArea())
        .overlay(Rectangle().fill(stil.rand).frame(width: 0.5).ignoresSafeArea(), alignment: .trailing)
        .task { await liste.laden() }
        .onChange(of: suche) { q in Task { await liste.suchen(q) } }
        .alert("Chat umbenennen", isPresented: Binding(get: { umbenennen != nil }, set: { if !$0 { umbenennen = nil } })) {
            TextField("Name", text: $neuerName)
            Button("Sichern") { if let c = umbenennen { let t = neuerName; Task { await liste.umbenennen(c, t) } } }
            Button("Abbrechen", role: .cancel) {}
        }
        .confirmationDialog("Chat löschen?", isPresented: Binding(get: { loeschen != nil }, set: { if !$0 { loeschen = nil } }), titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { if let c = loeschen { Task { await liste.loeschen(c); if c.id == aktuell { waehlen("neu", "") } } } }
        }
    }

    private func abschnitt(_ t: String) -> some View {
        Text(t).font(.caption.weight(.semibold)).foregroundColor(stil.leise.opacity(0.8)).padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 4)
    }

    private func aktion(_ s: String, _ t: String, _ farbe: Color, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            HStack(spacing: 11) {
                Image(systemName: s).font(.system(size: 14, weight: .semibold)).foregroundColor(farbe)
                    .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(farbe.opacity(0.16)))
                Text(t).font(.body).foregroundColor(stil.text).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func chatZeile(_ c: ChatEintrag) -> some View {
        let laeuft = liste.laeuft.contains(c.id) || (c.id == aktuell && laeuftHier)
        return Button { waehlen(c.id, c.titel) } label: {
            HStack(spacing: 10) {
                if laeuft { Circle().fill(Color.green).frame(width: 7, height: 7).shadow(color: .green, radius: 4) }
                else { Circle().fill(KiFarbe.farbe(c.ki)).frame(width: 7, height: 7) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.titel).font(.body).foregroundColor(stil.text).lineLimit(1)
                    if let t = c.treffer, !t.isEmpty { Text(t).font(.caption).foregroundColor(stil.leise).lineLimit(2) }
                    else { Text(laeuft ? "Hubai arbeitet" : unterzeile(c)).font(.caption).foregroundColor(stil.leise).lineLimit(1) }
                }
                Spacer(minLength: 0)
                if c.angeheftet { Image(systemName: "pin.fill").font(.caption2).foregroundColor(stil.leise) }
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(c.id == aktuell ? stil.fl2 : Color.clear))
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button { neuerName = c.titel; umbenennen = c } label: { Label("Umbenennen", systemImage: "pencil") }
            Button { Task { await liste.anheften(c) } } label: { Label(c.angeheftet ? "Nicht mehr anheften" : "Anheften", systemImage: c.angeheftet ? "pin.slash" : "pin") }
            Button(role: .destructive) { loeschen = c } label: { Label("Löschen", systemImage: "trash") }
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
    func laufZeile(_ l: LaufKurz) -> some View {
        let unten: String = [KiFarbe.name(l.ki), l.schritt].filter { !$0.isEmpty }.joined(separator: " · ")
        return Button {
            if let c = l.chat { waehlen(c, l.titel) } else { gehe(["b": "live", "hb": 1]) }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(KiFarbe.farbe(l.ki)).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.titel).font(.body).foregroundColor(stil.text).lineLimit(1)
                    if !unten.isEmpty { Text(unten).font(.caption).foregroundColor(stil.leise).lineLimit(1) }
                }
                Spacer(minLength: 0)
                Circle().fill(Color.green).frame(width: 7, height: 7).shadow(color: .green, radius: 4)
            }
            .padding(.horizontal, 10).padding(.vertical, 9)
            .padding(.horizontal, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Sprachmodus (H4)

@MainActor
final class SprachSteuerung: ObservableObject {
    @Published var zustand: KugelZustand = .stumm
    @Published var pegel: Double = 0
    @Published var duText = ""
    @Published var hubaiText = ""
    weak var m: ChatModell?
    private var aktiv = true
    private var verwerfen = false
    private var prueft = false   // Mikrofon ist aus, hubai prüft den Text noch (genaue Erkennung)

    func start(_ m: ChatModell) { self.m = m; aktiv = true; hoeren() }

    func hoeren() {
        guard aktiv else { return }
        Vorleser.shared.stopp()
        verwerfen = false; prueft = false
        zustand = .hoert; duText = ""; pegel = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Sprache.shared.start(melden: { [weak self] d in Task { @MainActor in self?.empfang(d) } }, pauseBeendet: true)
    }

    private func empfang(_ d: [String: Any]) {
        guard aktiv, zustand == .hoert || prueft else { return }
        if d["art"] as? String == "pegel" { pegel = (d["wert"] as? Float).map(Double.init) ?? (d["wert"] as? Double) ?? 0; return }
        duText = d["text"] as? String ?? duText
        // Er ist fertig mit Reden, hubai prüft den Text noch: Die Kugel zeigt schon „denkt“
        if d["prueft"] as? Bool == true, !verwerfen { prueft = true; pegel = 0; zustand = .denkt }
        guard d["fertig"] as? Bool == true else { return }
        if prueft { prueft = false; zustand = .hoert }
        if verwerfen { verwerfen = false; zustand = .stumm; return }
        let t = duText.trimmingCharacters(in: .whitespacesAndNewlines)
        if let f = d["fehler"] as? String, t.isEmpty { hubaiText = f; zustand = .stumm; return }
        if t.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in if self?.zustand == .hoert { self?.hoeren() } }; return }
        senden(t)
    }

    private func senden(_ t: String) {
        guard let m = m else { return }
        zustand = .denkt
        hubaiText = ""
        Task {
            let ok = await m.senden(t, sprache: true)
            guard ok else { hubaiText = m.fehler ?? "Das hat nicht geklappt."; zustand = .stumm; return }
            // warten, bis Hubai fertig ist
            var n = 0
            while aktiv && (m.laeuft || m.sendet) && n < 1500 {
                try? await Task.sleep(nanoseconds: 400_000_000)
                n += 1
                if !m.laeuft { await m.laden() }
            }
            guard aktiv else { return }
            guard let a = m.nachrichten.last, a.wer != "du" else { zustand = .stumm; return }
            sprechen(a)
        }
    }

    private func sprechen(_ a: ChatNachricht) {
        zustand = .spricht
        let k = ChatParser.klartext(a.text)
        hubaiText = k.count > 260 ? String(k.prefix(260)) + " …" : k
        Vorleser.shared.lesen(a.text, id: "sprache-" + a.id) { [weak self] in
            guard let s = self, s.aktiv, s.zustand == .spricht else { return }
            s.hoeren()
        }
    }

    /// Kugel antippen: beim Sprechen unterbrechen, beim Zuhören sofort abschicken, sonst wieder zuhören
    func kugelTippen() {
        switch zustand {
        case .spricht: Vorleser.shared.stopp(); hoeren()
        case .hoert: Sprache.shared.stop()
        case .stumm, .ruhe: hoeren()
        case .denkt: break
        }
    }

    func stummSchalten() {
        if zustand == .hoert { verwerfen = true; Sprache.shared.stop(); zustand = .stumm }
        else if zustand == .stumm { hoeren() }
    }

    func ende() {
        aktiv = false
        if zustand == .hoert { verwerfen = true; Sprache.shared.stop() }
        Vorleser.shared.stopp()
    }
}

struct SprachModus: View {
    @ObservedObject var m: ChatModell
    let stil: ChatStil
    let schliessen: () -> Void
    @StateObject private var s = SprachSteuerung()

    private var zustandText: String {
        switch s.zustand {
        case .hoert: return "Ich höre zu …"
        case .denkt: return m.schritte.last?.jetzt.isEmpty == false ? m.schritte.last!.jetzt : "Hubai denkt nach …"
        case .spricht: return "Hubai spricht · tippen zum Unterbrechen"
        case .stumm: return "Mikro aus · tippe auf die Kugel"
        case .ruhe: return ""
        }
    }

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.08, green: 0.1, blue: 0.18), Color(red: 0.02, green: 0.03, blue: 0.05)], center: UnitPoint(x: 0.5, y: 0.38), startRadius: 10, endRadius: 520).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text(m.istNeu ? "Hubai" : m.titel).font(.subheadline.weight(.semibold)).foregroundColor(.white.opacity(0.7)).lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 24).padding(.top, 14)
                Spacer()
                HubaiKugel(groesse: 190, zustand: s.zustand, pegel: s.pegel)
                    .onTapGesture { s.kugelTippen() }
                    .accessibilityLabel("Hubai-Kugel")
                    .accessibilityAddTraits(.isButton)
                Text(zustandText).font(.footnote.weight(.medium)).foregroundColor(.white.opacity(0.6)).padding(.top, 44).animation(.easeOut, value: s.zustand)
                VStack(spacing: 14) {
                    if !s.duText.isEmpty { Text("„\(s.duText)“").font(.body).foregroundColor(.white.opacity(0.85)).multilineTextAlignment(.center).lineLimit(4) }
                    if !s.hubaiText.isEmpty { Text(s.hubaiText).font(.body.weight(.semibold)).foregroundColor(.white).multilineTextAlignment(.center).lineLimit(6) }
                }
                .padding(.horizontal, 32).padding(.top, 18)
                .frame(minHeight: 150, alignment: .top)
                Spacer()
                HStack(spacing: 28) {
                    knopf(s.zustand == .stumm ? "mic.slash.fill" : "mic.fill", hinter: Color.white.opacity(s.zustand == .stumm ? 0.28 : 0.12), name: "Mikro") { s.stummSchalten() }
                    knopf("xmark", hinter: Color(red: 1, green: 0.27, blue: 0.23), name: "Beenden") { s.ende(); schliessen() }
                }
                .padding(.bottom, 40)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { Weckwort.shared.pause(); s.start(m) }
        .onDisappear { s.ende(); Weckwort.shared.weiter() }
    }

    private func knopf(_ sym: String, hinter: Color, name: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: sym).font(.system(size: 24, weight: .semibold)).foregroundColor(.white).frame(width: 64, height: 64).background(Circle().fill(hinter))
        }
        .accessibilityLabel(name)
    }
}
