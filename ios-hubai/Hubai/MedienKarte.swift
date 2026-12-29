// Ton und Video direkt im Chat (Antonius 25.12.: „so eine Leiste, wo man den Regler verschieben kann“, „Vollbild wie bei YouTube“,
// „die Videos dann im Chat laufen, auch während man schreibt oder scrollt“).
// Der Player gehört nicht der Karte, sondern ChatMedien. Darum läuft er weiter, wenn die Liste neu zeichnet oder die Karte aus dem Bild ist.
import AVFoundation
import Combine
import SwiftUI
import UIKit

private struct MedienBeitrag: EnvironmentKey {
    static let defaultValue: ChatNachricht? = nil
}

extension EnvironmentValues {
    var medienBeitrag: ChatNachricht? {
        get { self[MedienBeitrag.self] }
        set { self[MedienBeitrag.self] = newValue }
    }
}

/// Wo im Verlauf eine Karte steht, auch als Ziel zum Hinspringen
struct MedienOrt: Hashable {
    var nachricht = ""
    var pfad = ""
    // Nur für die Rückkehr zum abgespielten Beitrag. Die Scroll-ID
    // bleibt unabhängig von dessen Reaktionen oder Fortschritt.
    var ursprung: ChatNachricht? = nil
    // Ohne feste Nachrichten-ID gehört das Video nur dieser Live-Karte.
    var liveKarte: UUID? = nil

    static func == (links: Self, rechts: Self) -> Bool {
        links.liveKarte == rechts.liveKarte &&
        links.nachricht == rechts.nachricht && links.pfad.utf8.elementsEqual(rechts.pfad.utf8)
    }

    func hash(into h: inout Hasher) {
        h.combine(nachricht)
        h.combine(liveKarte)
        h.combine(Data(pfad.utf8))
    }

    // Nach dem Nachladen kann eine andere Nachricht die alte ID tragen.
    // Ein bloßes Zitat oder ein Codebeispiel hat keine abspielbare Karte.
    func ziel(in liste: [ChatNachricht]) -> ChatNachricht? {
        // Eine Live-Antwort ohne feste Nachricht ist kein Rücksprungziel.
        guard !pfad.isEmpty, !nachricht.isEmpty else { return nil }
        func stimmt(_ p: String) -> Bool { p.utf8.elementsEqual(pfad.utf8) }
        func datei(in text: String) -> Bool {
            ChatParser.bloecke(text).contains {
                if case .datei(let p) = $0 { return stimmt(p) }
                return false
            }
        }
        let kandidaten: [ChatNachricht]
        if let ursprung {
            guard ursprung.id == nachricht, let id = ursprung.lesestelle(in: liste),
                  let ziel = liste.first(where: { $0.id == id }) else { return nil }
            kandidaten = [ziel]
        } else {
            kandidaten = liste
        }
        let treffer = kandidaten.filter { n in
            guard n.wer != "system", n.wer != "threads" else { return false }
            if n.wer == "fehler" {
                guard ursprung != nil, let teil = n.teil else { return false }
                return datei(in: teil)
            }
            if n.wer == "du", !n.anhaenge.isEmpty { return n.anhaenge.contains(where: stimmt) }
            guard n.text.range(of: pfad, options: .literal) != nil else { return false }
            if n.wer == "du" { return ChatText.eigeneNachricht(n.text).1.contains(where: stimmt) }
            let (text, extra) = ChatText.antwortMedien(n.text, neu: true)
            return extra.contains(where: stimmt) || datei(in: text)
        }
        guard treffer.count == 1, let ziel = treffer.first,
              liste.lazy.filter({ $0.id == ziel.id }).count == 1 else { return nil }
        return ziel
    }
}

final class ChatMedien: ObservableObject {
    static let shared = ChatMedien()
    @Published private(set) var aktiv: DateiModell?     // immer nur eins
    @Published private(set) var imBild = true
    @Published var hoehe: CGFloat = 0                   // sichtbarer Verlauf, mit Tastatur kleiner
    let gewachsen = PassthroughSubject<Void, Never>()   // eine Karte hat ihre endgültige Höhe
    private(set) var ort = MedienOrt()
    private(set) var vollbild = false
    var darf: () -> Bool = { false }                    // unter dem Sichtschutz spielt nichts, setzt HubaiController
    private var vollbildNr = UUID()
    private var modelle: [Data: DateiModell] = [:]
    private var sichtbar: [UUID: MedienOrt] = [:]
    @Published private(set) var spielkarte: UUID?
    private var zugeordnet = true

    /// Jede Datei behält ihre Stelle, bis die App neu startet.
    func modell(_ pfad: String) -> DateiModell {
        let key = Data(pfad.utf8)
        if let m = modelle[key] { return m }
        let m = DateiModell(HubaiAPI.dateiURL(pfad)) { [weak self] in self?.darf() ?? false }
        m.zuEnde = { [weak self, weak m] in
            if let self, self.aktiv === m { self.bildStand() }
        }
        modelle[key] = m
        return m
    }

    /// Abspielen oder Pause
    func tippen(_ ziel: MedienOrt) {
        let m = modell(ziel.pfad)
        if aktiv === m {
            // Auch nach Pause läuft dasselbe Modell weiter. Für die
            // Rückkehr zählt die Karte, an der er es zuletzt bedient hat.
            ort = ziel
            zugeordnet = true
            bildStand()
            if m.zustand == .spielt { return m.umschalten() }
            if m.zustand == .laedt { return }
        }
        starten(ziel)
    }
    /// Pause im kleinen Player ist keine neue Wahl einer Karte.
    func kleinTippen(_ m: DateiModell) {
        guard aktiv === m else { return }
        if m.zustand == .spielt { m.umschalten() }
        else if m.zustand != .laedt { m.laden() }
    }

    func reglerBenutzt(_ ziel: MedienOrt) {
        guard let m = aktiv, m === modelle[Data(ziel.pfad.utf8)] else { return }
        ort = ziel
        zugeordnet = true
        bildStand()
    }

    /// Nur eine sichtbare Videokarte bekommt den iOS-Player. Eine zweite
    /// zeigt das Standbild. Ihr Startknopf übernimmt den laufenden Film.
    func videoZeigen(_ ziel: MedienOrt, karte: UUID) {
        guard !vollbild else { return }
        if sichtbar[karte] == ziel { spielkarte = karte }
        if let m = aktiv, m === modelle[Data(ziel.pfad.utf8)], m.zustand == .spielt, m.laeuft {
            reglerBenutzt(ziel)
        } else {
            tippen(ziel)
        }
    }

    func nachgeladen(_ liste: [ChatNachricht]) {
        guard aktiv != nil, ort.ursprung != nil else { return }
        let ziel = ort.ziel(in: liste)
        zugeordnet = ziel != nil
        if let ziel { ort = MedienOrt(nachricht: ziel.id, pfad: ort.pfad, ursprung: ziel) }
        bildStand()
    }
    func starten(_ ziel: MedienOrt, bei anteil: Double? = nil) {
        let m = modell(ziel.pfad)
        if aktiv !== m { aktiv?.ruhen() }
        ort = ziel
        zugeordnet = true
        aktiv = m
        if let anteil { m.anteil = anteil }
        bildStand()
        m.laden()
    }
    func anhalten(ausser m: DateiModell? = nil) { if aktiv !== m { aktiv?.anhalten() } }
    func schliessen() {
        vollbild = false
        aktiv?.ruhen()
        aktiv = nil
        ort = MedienOrt()
        bildStand()
    }

    func sehen(_ karte: UUID, _ ziel: MedienOrt, _ da: Bool) {
        if !da && sichtbar[karte] != ziel { return }
        if ziel.nachricht.isEmpty && ziel.liveKarte != karte { return }
        sichtbar[karte] = da ? MedienOrt(nachricht: ziel.nachricht, pfad: ziel.pfad, liveKarte: ziel.liveKarte) : nil
        bildStand()
    }
    /// Im Vollbild gilt die Karte als sichtbar, sonst nähme ihr der kleine Player das Bild weg.
    func imVollbild(_ an: Bool) {
        let nr = UUID()
        vollbildNr = nr
        if an {
            vollbild = true
            return bildStand()
        }
        // Erst wenn der Chat wieder steht, sonst spränge er ans Ende.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.vollbildNr == nr else { return }
            self.vollbild = false
            self.bildStand()
        }
    }
    private func bildStand() {
        if !vollbild {
            let bisher = spielkarte.flatMap { sichtbar[$0] == ort ? $0 : nil }
            let karte = aktiv != nil && zugeordnet ? bisher ?? sichtbar.first(where: { $0.value == ort })?.key : nil
            if spielkarte != karte { spielkarte = karte }
        }
        let da = aktiv == nil || vollbild || spielkarte != nil
        // Zu Ende und niemand sieht hin: Dann braucht es keinen kleinen Player.
        if !da, aktiv?.fertig == true { return schliessen() }
        if imBild != da { imBild = da }
    }
}

/// Standbild eines Videos. Es kommt aus den ersten Sekunden, die ganze Datei lädt dafür nicht.
enum StandBild {
    private static let fertig: NSCache<NSData, UIImage> = {
        let c = NSCache<NSData, UIImage>()
        c.countLimit = 40
        return c
    }()
    static func sofort(_ pfad: String) -> UIImage? { fertig.object(forKey: Data(pfad.utf8) as NSData) }

    @MainActor static func holen(_ pfad: String) async -> UIImage? {
        if let b = sofort(pfad) { return b }
        let g = AVAssetImageGenerator(asset: DateiModell.medium(HubaiAPI.dateiURL(pfad)))
        g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 1000, height: 1000)
        guard let b = try? await g.image(at: CMTime(value: 1, timescale: 1)) else { return nil }
        let bild = UIImage(cgImage: b.image)
        fertig.setObject(bild, forKey: Data(pfad.utf8) as NSData)
        return bild
    }
    static func verhaeltnis(_ b: UIImage?) -> CGFloat {
        guard let g = b?.size, g.width > 0, g.height > 0 else { return 16 / 9 }
        return min(max(g.width / g.height, 0.5), 2.4)
    }
}

struct MedienKarte<Menue: View>: View {
    @Environment(\.medienBeitrag) private var beitrag
    private let adresse: MedienOrt
    private var ort: MedienOrt {
        var ziel = adresse
        if ziel.nachricht.isEmpty { ziel.liveKarte = nr }
        else if beitrag?.id == ziel.nachricht { ziel.ursprung = beitrag }
        return ziel
    }
    private let name: String
    private let zeile: String
    private let stil: ChatStil
    private let menue: () -> Menue
    @ObservedObject private var m: DateiModell
    @ObservedObject private var medien = ChatMedien.shared
    @State private var nr = UUID()
    @State private var bild: UIImage?
    @State private var zieht: Double?

    init(pfad: String, nachricht: String, name: String, zeile: String, stil: ChatStil, @ViewBuilder menue: @escaping () -> Menue) {
        adresse = MedienOrt(nachricht: nachricht, pfad: pfad)
        self.name = name
        self.zeile = zeile
        self.stil = stil
        self.menue = menue
        _m = ObservedObject(wrappedValue: ChatMedien.shared.modell(pfad))
        _bild = State(initialValue: StandBild.sofort(pfad))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if m.art == .video {
                video
                kopf.padding(.horizontal, 4)
            } else {
                HStack(spacing: 12) {
                    taste
                    kopf
                }
                regler
            }
            if m.mikroVor, m.zustand == .spielt {
                Text(verbatim: DateiModell.mikroText).font(.footnote).foregroundColor(stil.text).fixedSize(horizontal: false, vertical: true)
            }
            if case .fehler(let t) = m.zustand {
                Text(verbatim: t).font(.footnote).foregroundColor(stil.text).fixedSize(horizontal: false, vertical: true)
                Button("Nochmal versuchen") { ChatMedien.shared.starten(ort) }.font(.footnote.weight(.semibold)).buttonStyle(.bordered).tint(stil.akzent)
            }
        }
        .padding(m.art == .video ? 0 : 12)
        .background { if m.art == .ton { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(stil.fl) } }
        .overlay { if m.art == .ton { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5) } }
        .background(GeometryReader { g in
            let r = g.frame(in: .named(MedienVerlauf.raum))
            let da = medien.hoehe == 0 || (r.maxY > 8 && r.minY < medien.hoehe - 8)
            Color.clear
                .onAppear { medien.sehen(nr, ort, da) }
                .onChange(of: da) { medien.sehen(nr, ort, $0) }
                .onDisappear { medien.sehen(nr, ort, false) }
        })
        .id(ort)
        .task(id: Data(ort.pfad.utf8)) {
            await m.laengeHolen()
            guard m.art == .video, bild == nil, let b = await StandBild.holen(ort.pfad), !Task.isCancelled else { return }
            medien.gewachsen.send()
            bild = b
        }
    }

    /// Das Menü hängt nur am Namen, sonst käme es beim langsamen Ziehen am Regler dazwischen.
    private var kopf: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(2).truncationMode(.middle)
            Text(verbatim: zeile).font(.caption).foregroundColor(stil.leise)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .contextMenu { menue() }
    }

    private var taste: some View {
        Button { ChatMedien.shared.tippen(ort) } label: {
            ZStack {
                Circle().fill(stil.haupt)
                if m.zustand == .laedt { ProgressView().tint(stil.aufHaupt) }
                else { Image(systemName: m.laeuft ? "pause.fill" : "play.fill").font(.system(size: 17, weight: .bold)).foregroundColor(stil.aufHaupt) }
            }
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(m.zustand == .laedt ? "Wird geladen" : m.laeuft ? "Pause" : "Abspielen")
    }

    private var regler: some View {
        let anteil = zieht ?? m.anteil ?? (m.dauer > 0 ? min(1, m.zeit / m.dauer) : 0)
        let jetzt = m.dauer > 0 ? anteil * m.dauer : 0
        return VStack(spacing: 0) {
            Slider(value: Binding(get: { anteil }, set: { zieht = $0 }), in: 0...1) { anfang in
                guard !anfang, let ziel = zieht else { return }
                zieht = nil
                setzen(ziel)
            }
            .tint(stil.akzent)
            .accessibilityLabel("Stelle")
            .accessibilityValue(Self.uhr(jetzt) + (m.dauer > 0 ? " von " + Self.uhr(m.dauer) : ""))
            .accessibilityAdjustableAction { setzen(min(1, max(0, anteil + ($0 == .increment ? 0.1 : -0.1)))) }
            HStack {
                Text(verbatim: Self.uhr(jetzt))
                Spacer()
                if m.dauer > 0 { Text(verbatim: Self.uhr(m.dauer)) }
            }
            .font(.caption.monospacedDigit()).foregroundColor(stil.leise).accessibilityHidden(true)
        }
    }

    private func setzen(_ ziel: Double) {
        ChatMedien.shared.reglerBenutzt(ort)
        switch m.zustand {
        case .spielt: if m.dauer > 0 { m.springen(zu: ziel * m.dauer) }
        case .laedt: m.anteil = ziel
        default: ChatMedien.shared.starten(ort, bei: ziel)
        }
    }

    private var video: some View {
        let v = StandBild.verhaeltnis(bild)
        return ZStack {
            Color.black
            if m.zustand == .spielt, medien.spielkarte == nr, let s = m.spieler {
                Spieler(m: m, spieler: s) { ChatMedien.shared.imVollbild($0) }
            } else {
                if let bild { Image(uiImage: bild).resizable().scaledToFit().accessibilityHidden(true) }
                if m.zustand == .laedt {
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.large).tint(.white)
                        if m.gesamt > 0 { Text(verbatim: "\(100 * min(m.geladen, m.gesamt) / m.gesamt) %").font(.footnote.monospacedDigit()).foregroundColor(.white) }
                    }
                    .padding(14).background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.45)))
                } else {
                    Button { ChatMedien.shared.videoZeigen(ort, karte: nr) } label: {
                        Image(systemName: "play.fill").font(.system(size: 24, weight: .bold)).foregroundColor(.white)
                            .frame(width: 60, height: 60).background(Circle().fill(Color.black.opacity(0.55)))
                            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Video abspielen, " + name)
                }
            }
        }
        .aspectRatio(v, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .frame(maxWidth: 380 * v)   // Hochkant füllt sonst den ganzen Bildschirm
    }

    static func uhr(_ sekunden: Double) -> String {
        let s = sekunden.isFinite ? max(0, Int(sekunden)) : 0
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// Misst den sichtbaren Verlauf und legt den kleinen Player darüber, solange die Karte nicht zu sehen ist
struct MedienVerlauf: ViewModifier {
    static let raum = "verlauf"
    let stil: ChatStil
    let zurueck: () -> Void

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: Self.raum)
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { ChatMedien.shared.hoehe = g.size.height }
                    .onChange(of: g.size.height) { ChatMedien.shared.hoehe = $0 }
            })
            .overlay(alignment: .topTrailing) { KleinerPlayer(stil: stil, zurueck: zurueck) }
    }
}

private struct KleinerPlayer: View {
    let stil: ChatStil
    let zurueck: () -> Void
    @ObservedObject private var medien = ChatMedien.shared
    @Environment(\.accessibilityReduceMotion) private var systemRuhe

    var body: some View {
        ZStack {
            if let m = medien.aktiv, !medien.imBild {
                Inhalt(m: m, stil: stil, zurueck: zurueck)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12).padding(.top, 8)
        .animation(stil.wenigBewegung || systemRuhe ? nil : Bewegung.blende, value: medien.imBild)
    }

    private struct Inhalt: View {
        @ObservedObject var m: DateiModell
        let stil: ChatStil
        let zurueck: () -> Void

        var body: some View {
            if m.art == .video { video } else { ton }
        }

        private var ton: some View {
            HStack(spacing: 4) {
                pause(stil.text)
                Button(action: zurueck) {
                    Text(verbatim: DateiHelfer.name(m.name)).font(.subheadline.weight(.medium)).foregroundColor(stil.text)
                        .lineLimit(1).truncationMode(.middle)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .accessibilityHint("Springt zurück zur Datei")
                schliessen(stil.leise)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(stil.fl))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
        }

        private var video: some View {
            let v = StandBild.verhaeltnis(StandBild.sofort(ChatMedien.shared.ort.pfad))
            return ZStack {
                Color.black
                if m.zustand == .spielt, let s = m.spieler { VideoEbene(spieler: s) } else if m.zustand == .laedt { ProgressView().tint(.white) }
                Button(action: zurueck) { Color.clear.contentShape(Rectangle()) }
                    .accessibilityLabel("Zurück zum Video")
            }
            .overlay(alignment: .topTrailing) { schliessen(.white) }
            .overlay(alignment: .bottomLeading) { pause(.white) }
            .buttonStyle(.plain)
            .aspectRatio(v, contentMode: .fit)
            .frame(width: v < 1 ? 116 : 200)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
        }

        private func pause(_ farbe: Color) -> some View {
            Button { ChatMedien.shared.kleinTippen(m) } label: { zeichen(m.laeuft ? "pause.fill" : "play.fill", farbe) }
                .accessibilityLabel(m.laeuft ? "Pause" : "Abspielen")
        }
        private func schliessen(_ farbe: Color) -> some View {
            Button { ChatMedien.shared.schliessen() } label: { zeichen("xmark", farbe) }
                .accessibilityLabel("Beenden")
        }
        private func zeichen(_ n: String, _ farbe: Color) -> some View {
            Image(systemName: n).font(.system(size: 14, weight: .bold)).foregroundColor(farbe)
                .frame(width: 30, height: 30).background { if m.art == .video { Circle().fill(Color.black.opacity(0.5)) } }
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
    }
}

/// Nur das laufende Bild, ohne Tasten
private struct VideoEbene: UIViewRepresentable {
    let spieler: AVPlayer
    final class Flaeche: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        var ebene: AVPlayerLayer? { layer as? AVPlayerLayer }
    }
    func makeUIView(context: Context) -> Flaeche {
        let f = Flaeche()
        f.isUserInteractionEnabled = false
        f.ebene?.player = spieler
        return f
    }
    func updateUIView(_ f: Flaeche, context: Context) { if f.ebene?.player !== spieler { f.ebene?.player = spieler } }
    static func dismantleUIView(_ f: Flaeche, coordinator: ()) { f.ebene?.player = nil }
}
