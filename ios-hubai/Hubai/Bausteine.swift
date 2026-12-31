import SwiftUI

// Bausteine, aus denen Chat, Projekte und Threads gleich aussehen (Antonius 25.12., Vorbild Claude-App):
// schwebende runde Knöpfe, Zeilen nur mit Titel, eine kleine Zahl, ein dünner Balken, eine pulsierende Kugel.

// MARK: - Zahlen

/// Was hubai je Chat, Projekt und Thread zählt (marken.mjs)
struct Marken: Equatable {
    var frage = 0, neu = 0, fehler = 0
    var laeuft = false
    var prozent: Int?

    init(frage: Int = 0, neu: Int = 0, fehler: Int = 0, laeuft: Bool = false, prozent: Int? = nil) {
        self.frage = frage; self.neu = neu; self.fehler = fehler; self.laeuft = laeuft; self.prozent = prozent
    }
    init(_ roh: Any?) {
        guard let d = roh as? [String: Any] else { return }
        func zahl(_ k: String) -> Int { max(0, ChatNachricht.ganz(d[k]) ?? 0) }
        frage = zahl("frage"); neu = zahl("neu"); fehler = zahl("fehler")
        // In einer Summe steht dort eine Anzahl, an einem Eintrag wahr oder falsch.
        laeuft = d["laeuft"] as? Bool ?? false || zahl("laeuft") > 0
        prozent = ChatNachricht.ganz(d["prozent"]).map { min(max($0, 0), 100) }
    }

    /// Eine Summe ohne diese Einträge
    static func ohne(_ teile: [Any?], in summe: Any?) -> Marken {
        var m = Marken(summe)
        let weg = teile.map { Marken($0) }
        m.frage = max(0, m.frage - weg.reduce(0) { $0 + $1.frage })
        m.neu = max(0, m.neu - weg.reduce(0) { $0 + $1.neu })
        m.fehler = max(0, m.fehler - weg.reduce(0) { $0 + $1.fehler })
        let anzahl = ChatNachricht.ganz((summe as? [String: Any])?["laeuft"]) ?? 0
        if anzahl > 0 { m.laeuft = anzahl > weg.filter(\.laeuft).count }
        return m
    }

    enum Art: CaseIterable { case fehler, frage, neu }
    /// Höchstens eine Zahl: rot vor gelb vor blau
    var eine: (art: Art, zahl: Int)? {
        fehler > 0 ? (.fehler, fehler) : frage > 0 ? (.frage, frage) : neu > 0 ? (.neu, neu) : nil
    }
    /// Der Reihe nach zu allem mit einer Zahl: Fehler, dann Fragen, dann Erledigtes, darin wie in der Liste. Nach dem Letzten wieder das Erste.
    static func naechstes(_ liste: [(id: String, marken: Marken)], nach letztes: String?) -> String? {
        let mit = Art.allCases.flatMap { art in liste.filter { $0.marken.eine?.art == art } }
        guard !mit.isEmpty else { return nil }
        return mit[((mit.firstIndex { $0.id == letztes } ?? -1) + 1) % mit.count].id
    }
    var gesprochen: String {
        let zahl: String? = eine.map { e in
            switch e.art {
            case .fehler: return e.zahl == 1 ? "1 Fehler" : "\(e.zahl) Fehler"
            case .frage: return e.zahl == 1 ? "1 offene Frage" : "\(e.zahl) offene Fragen"
            case .neu: return e.zahl == 1 ? "1 erledigt" : "\(e.zahl) erledigt"
            }
        }
        return [laeuft ? "Hubai überlegt" : nil, zahl, prozent.map { "\($0) Prozent" }].compactMap { $0 }.joined(separator: ", ")
    }
}

/// Die kleine Zahl. Nichts, wenn nichts offen ist.
struct MarkenZahl: View {
    let marken: Marken
    let stil: ChatStil
    var body: some View {
        if let e = marken.eine {
            let f = stil.marke(e.art)
            Text(e.zahl > 99 ? "99+" : "\(e.zahl)").font(.caption2.weight(.bold)).monospacedDigit().foregroundColor(f.schrift)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .frame(minWidth: 20, minHeight: 20)
                .background(Capsule().fill(f.flaeche))
                .accessibilityHidden(true)
                .transition(.scale(scale: 0.5).combined(with: .opacity))
        }
    }
}

/// Anteil erledigter Schritte, dünn und ohne Worte
struct DuennerBalken: View {
    let prozent: Int
    let stil: ChatStil
    var body: some View {
        GeometryReader { platz in
            Capsule().fill(stil.fl2)
                .overlay(alignment: .leading) { Capsule().fill(stil.leise).frame(width: max(3, platz.size.width * CGFloat(prozent) / 100)) }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }
}

/// Kleine Hubai-Kugel, die ruhig pulsiert, solange gearbeitet wird. Sie ersetzt „Läuft gerade“.
struct PulsKugel: View {
    var groesse: CGFloat = 18
    let wenigBewegung: Bool
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @Environment(\.scenePhase) private var phase

    /// 0 klein, 1 groß, einmal hin und zurück in 1,6 Sekunden
    static func atem(_ zeit: TimeInterval) -> Double { (1 - cos(zeit * 2 * .pi / 1.6)) / 2 }

    var body: some View {
        Group {
            if wenigBewegung || systemRuhe || phase != .active { bild(1) }
            else { TimelineView(.animation(minimumInterval: 1.0 / 30)) { z in bild(Self.atem(z.date.timeIntervalSinceReferenceDate)) } }
        }
        .frame(width: groesse, height: groesse)
        .accessibilityHidden(true)
    }
    private func bild(_ p: Double) -> some View {
        Image("HubaiKugel").resizable().scaledToFit().scaleEffect(0.72 + 0.28 * p).opacity(0.6 + 0.4 * p)
    }
}

// MARK: - Zeile

/// Beim Klappen tauschen Kopf und erstes aktives Ziel die Position derselben Kugel.
struct GruppenKugel: View {
    let ziel: String
    let raum: Namespace.ID
    let wenigBewegung: Bool

    var body: some View {
        PulsKugel(wenigBewegung: wenigBewegung)
            .matchedGeometryEffect(id: ziel, in: raum, properties: .position)
            .transition(.identity)
    }
}

/// Ein Chat, ein Projekt oder ein Thread: kleines Symbol, Titel, rechts Kugel und Zahl. Keine Uhrzeit.
struct ListenZeile: View {
    let titel: String
    let marken: Marken
    let stil: ChatStil
    var hier = false
    var fund: String? = nil          // Textstelle aus der Suche
    var ganzeHerkunft = false
    var zeichen: Zeichen? = nil
    var mitZeichen = false           // In dieser Liste haben Einträge ein Symbol: Dann stehen alle Titel auf einer Linie.
    var gruppenKugel: GruppenKugel? = nil
    var trenner = false              // feine Linie zur nächsten Zeile, ab dem Titel
    var gemeint = false              // gerade angesprungen, kurz eingefärbt
    let tippen: () -> Void
    @Environment(\.dynamicTypeSize) private var schrift
    @ScaledMetric(relativeTo: .body) private var symbolHoehe: CGFloat = 32
    private var symbol: CGFloat { min(symbolHoehe, 44) }   // In sehr großer Schrift gehört der Platz dem Titel.

    var body: some View {
        Button(action: tippen) {
            HStack(spacing: 10) {
                if mitZeichen {
                    ZStack { if let zeichen { ZeichenBild.Feld(zeichen: zeichen, hell: stil.hell, groesse: symbol) } }.frame(width: symbol, height: symbol).padding(.trailing, 2)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: titel).font(.body.weight(marken.eine == nil ? .regular : .medium)).foregroundColor(stil.text)
                        .lineLimit(schrift.isAccessibilitySize ? 2 : 1).truncationMode(.tail).multilineTextAlignment(.leading)
                    if let fund, !fund.isEmpty {
                        Text(verbatim: fund).font(.footnote).foregroundColor(stil.leise)
                            .lineLimit(ganzeHerkunft ? nil : 1)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: ganzeHerkunft)
                    }
                    if let p = marken.prozent { DuennerBalken(prozent: p, stil: stil).frame(maxWidth: 160) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if marken.laeuft, let gruppenKugel { gruppenKugel }
                else if marken.laeuft { PulsKugel(wenigBewegung: stil.wenigBewegung).transition(.opacity) }
                MarkenZahl(marken: marken, stil: stil)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous).fill(gemeint ? stil.akzent.opacity(0.16) : hier ? stil.fl2 : Color.clear).padding(.vertical, 2))
            .overlay(alignment: .bottom) { if trenner { Rectangle().fill(stil.rand.opacity(0.7)).frame(height: 0.5).padding(.leading, mitZeichen ? symbol + 26 : 14).padding(.trailing, 14) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
        .animation(stil.wenigBewegung ? nil : Bewegung.blende, value: marken)
        .animation(stil.wenigBewegung ? nil : Bewegung.blende, value: gemeint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [titel, fund].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")))
        .accessibilityValue(marken.gesprochen)
        .accessibilityAddTraits(hier ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { tippen() }
    }
}

// MARK: - Umschalter

/// „Chats | Projekte“ mit je einer Zahl
struct ListenUmschalter: View {
    @Binding var projekte: Bool
    let chatsMarken: Marken
    let projekteMarken: Marken
    let stil: ChatStil
    var nochmal: (() -> Void)? = nil     // Tipp auf den Reiter, der schon offen ist
    @Namespace private var raum

    var body: some View {
        HStack(spacing: 0) {
            feld("Chats", chatsMarken, an: !projekte) { projekte = false }
            feld("Projekte", projekteMarken, an: projekte) { projekte = true }
        }
        .padding(4)
        .background(Capsule().fill(stil.fl2))
        .accessibilityElement(children: .contain)
    }
    private func feld(_ name: String, _ m: Marken, an: Bool, _ tippen: @escaping () -> Void) -> some View {
        Button {
            guard !an else { nochmal?(); return }
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(stil.wenigBewegung ? nil : Bewegung.feder) { tippen() }
        } label: {
            HStack(spacing: 7) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundColor(an ? stil.aufHaupt : stil.text).lineLimit(1).minimumScaleFactor(0.8)
                MarkenZahl(marken: m, stil: stil)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background { if an { Capsule().fill(stil.haupt).matchedGeometryEffect(id: "an", in: raum) } }
            .contentShape(Capsule())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.97))
        .accessibilityLabel(name).accessibilityValue(m.gesprochen)
        .accessibilityHint(an && nochmal != nil && m.eine != nil ? "Springt zum nächsten Eintrag mit einer Zahl" : "")
        .accessibilityAddTraits(an ? .isSelected : [])
    }
}

/// Der Name führt immer zum Hauptchat. Der Pfeil schaltet nur die Bereiche um.
struct ProjektGruppenKopf: View {
    let projekt: ProjektInfo
    let zeichen: Zeichen?
    let stil: ChatStil
    let offen, hier, gemeint: Bool
    let marken: Marken
    let gruppenKugel: GruppenKugel?
    let oeffnen: () -> Void
    let klappen: () -> Void
    @Environment(\.dynamicTypeSize) private var schrift
    @ScaledMetric(relativeTo: .body) private var groesse: CGFloat = 32

    var body: some View {
        let symbol = min(groesse, 44)
        HStack(spacing: 0) {
            Button(action: oeffnen) {
                HStack(spacing: 8) {
                    if !schrift.isAccessibilitySize {
                        if let zeichen { ZeichenBild.Feld(zeichen: zeichen, hell: stil.hell, groesse: symbol) }
                        else { ProjektIcon(info: projekt, groesse: symbol) }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: projekt.name).font(.body.weight(.semibold)).foregroundColor(stil.text)
                            .lineLimit(schrift.isAccessibilitySize ? nil : 2)
                        Text("Hauptprojekt").font(.caption).foregroundColor(stil.leise)
                        if let p = marken.prozent { DuennerBalken(prozent: p, stil: stil).frame(maxWidth: 160) }
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if marken.laeuft, let gruppenKugel { gruppenKugel }
                    else if marken.laeuft { PulsKugel(wenigBewegung: stil.wenigBewegung) }
                    MarkenZahl(marken: marken, stil: stil)
                }
                .padding(.leading, 14).padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: 56)
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: projekt.name + ", Hauptprojekt"))
            .accessibilityValue(marken.gesprochen)
            .accessibilityHint("Projektchat öffnen")
            .accessibilityAddTraits(hier ? [.isButton, .isHeader, .isSelected] : [.isButton, .isHeader])
            Button(action: klappen) {
                Image(systemName: offen ? "chevron.down" : "chevron.forward")
                    .font(.subheadline.weight(.semibold)).foregroundColor(stil.leise)
                    .frame(width: 44, height: 56).contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: "Bereiche von " + projekt.name))
            .accessibilityValue(offen ? "Aufgeklappt" : "Zugeklappt")
            .accessibilityHint(offen ? "Bereiche ausblenden" : "Bereiche anzeigen")
        }
        .background(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 16, style: .continuous)
            .fill(gemeint ? stil.akzent.opacity(0.16) : hier ? stil.fl2 : Color.clear).padding(.vertical, 2))
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
    }
}

// MARK: - Schwebender Kopf

extension View {
    /// Milchglas mit hellem oberem Rand, für Knöpfe und Titel über dem Verlauf
    func glas<Form: InsettableShape>(_ form: Form, _ stil: ChatStil) -> some View {
        background {
            form.fill(.ultraThinMaterial)
                .overlay(form.fill(stil.hell ? Color.white.opacity(0.55) : Color.white.opacity(0.1)))
                .overlay(form.strokeBorder(LinearGradient(colors: stil.hell ? [.white, .black.opacity(0.08)] : [.white.opacity(0.38), .white.opacity(0.08)], startPoint: .top, endPoint: .bottom), lineWidth: 0.7))
                .shadow(color: .black.opacity(stil.hell ? 0.08 : 0.25), radius: 8, y: 2)
        }
    }
}

/// Runder Knopf im Kopf, 44 groß, mit der einen Zahl an der Ecke
struct GlasKnopf: View {
    let symbol: String
    let name: String
    let stil: ChatStil
    var marken = Marken()
    let tippen: () -> Void
    var body: some View {
        Button(action: tippen) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundColor(stil.text)
                .frame(width: 44, height: 44)
                .glas(Circle(), stil)
                .overlay(alignment: .topTrailing) { MarkenZahl(marken: marken, stil: stil).offset(x: 5, y: -5) }
                .contentShape(Circle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        .accessibilityLabel(name).accessibilityValue(marken.gesprochen)
    }
}

/// Weicher Verlauf hinter Kopf oder Eingabe: Der Chat verschwindet darunter, statt an einer Linie zu enden.
struct WeicherRand: View {
    let farbe: Color
    let oben: Bool
    var body: some View {
        let von: UnitPoint = oben ? .top : .bottom, bis: UnitPoint = oben ? .bottom : .top
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.45), .init(color: .clear, location: 1)], startPoint: von, endPoint: bis))
            LinearGradient(stops: [.init(color: farbe, location: 0), .init(color: farbe.opacity(0.75), location: 0.5), .init(color: farbe.opacity(0), location: 1)], startPoint: von, endPoint: bis)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

// MARK: - Eingabe

/// Vier Teile: Feld, Plus, KI, Tasten. Eng stehen sie in einer Zeile, sonst liegt das Feld über den Knöpfen.
struct EingabeAnordnung: Layout {
    let eng: Bool
    private static let luecke: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let breite = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        guard subviews.count == 4 else { return CGSize(width: breite, height: 0) }
        let m = masse(breite, subviews)
        return CGSize(width: breite, height: eng ? max(m.feld.height, m.plus.height, m.tasten.height) : m.feld.height + max(m.plus.height, m.ki.height, m.tasten.height))
    }

    func placeSubviews(in rahmen: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 4 else { return }
        let m = masse(rahmen.width, subviews)
        // Eng: alles auf einer Mitte. Sonst: Knöpfe in der unteren Zeile.
        let mitte = eng ? rahmen.midY : rahmen.maxY - max(m.plus.height, m.ki.height, m.tasten.height) / 2
        func setzen(_ i: Int, _ x: CGFloat, _ y: CGFloat, _ g: CGSize) { subviews[i].place(at: CGPoint(x: x, y: y), anchor: .leading, proposal: ProposedViewSize(g)) }
        if eng { setzen(0, rahmen.minX + m.plus.width + Self.luecke, mitte, m.feld) }
        else { setzen(0, rahmen.minX, rahmen.minY + m.feld.height / 2, m.feld) }
        setzen(1, rahmen.minX, mitte, m.plus)
        setzen(2, rahmen.minX + m.plus.width + Self.luecke, mitte, m.ki)
        setzen(3, rahmen.maxX - m.tasten.width, mitte, m.tasten)
    }

    private func masse(_ breite: CGFloat, _ teile: Subviews) -> (feld: CGSize, plus: CGSize, ki: CGSize, tasten: CGSize) {
        let plus = teile[1].sizeThatFits(.unspecified), tasten = teile[3].sizeThatFits(.unspecified)
        let rest = max(0, breite - plus.width - tasten.width - 2 * Self.luecke)
        let ki = teile[2].sizeThatFits(ProposedViewSize(width: rest, height: nil))
        let feldBreite = eng ? rest : breite
        let feld = teile[0].sizeThatFits(ProposedViewSize(width: feldBreite, height: nil))
        return (CGSize(width: feldBreite, height: feld.height), plus, CGSize(width: min(ki.width, rest), height: ki.height), tasten)
    }
}

// MARK: - Blätter

/// Blätter über dem Chat haben denselben Grund wie der Chat. Das alte Aussehen behält die Farben von iOS.
struct BlattGrund: ViewModifier {
    let stil: ChatStil
    @ViewBuilder func body(content: Content) -> some View {
        if stil.neu, #available(iOS 16.4, *) { content.scrollContentBackground(.hidden).presentationBackground(stil.bg).preferredColorScheme(stil.hell ? .light : .dark) } else { content }
    }
}

// MARK: - Reaktionen

/// Daumen hoch und Ähnliches als kleine Blase an der oberen Ecke einer Nachricht
private struct ReaktionBlase: View {
    let reaktionen: [Reaktion]
    let stil: ChatStil
    var body: some View {
        Text(verbatim: reaktionen.map(\.emoji).joined(separator: " ")).font(.system(size: 14))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(stil.fl2).overlay(Capsule().strokeBorder(stil.rand, lineWidth: 0.5)))
            .accessibilityLabel(reaktionen.map { ($0.hubai ? "Hubai" : "Du") + ": " + $0.emoji }.joined(separator: ", "))
            .transition(.scale(scale: 0.3).combined(with: .opacity))
    }
}

extension View {
    func reaktionen(_ l: [Reaktion], links: Bool, _ stil: ChatStil) -> some View {
        overlay(alignment: links ? .topLeading : .topTrailing) {
            ZStack { if !l.isEmpty { ReaktionBlase(reaktionen: l, stil: stil) } }
                .offset(x: links ? -8 : 4, y: -14).allowsHitTesting(false)
        }
        .padding(.top, l.isEmpty ? 0 : 12)
        .animation(stil.wenigBewegung ? nil : Bewegung.feder, value: l)
    }
}

// MARK: - Threads, die auf ihn warten

/// Ganz unten im Projekt-Chat: in welchem Thread die Zahl steckt. Ein Tipp führt hin (Antonius 25.12.: „steht eine 1, aber wenn ich rauf klicke, sehe ich nichts“).
struct DranZeilen: View {
    let threads: [ThreadZeile]
    let stil: ChatStil
    /// nil: alle Threads
    let oeffnen: (ThreadZeile?) -> Void

    var body: some View {
        let alle = Marken.Art.allCases.flatMap { art in threads.filter { $0.wartet.eine?.art == art } }
        let gezeigt = Array(alle.prefix(alle.count > 4 ? 3 : 4))
        VStack(spacing: 0) {
            ForEach(Array(gezeigt.enumerated()), id: \.element.id) { i, t in
                ListenZeile(titel: t.titel, marken: t.wartet, stil: stil, trenner: i + 1 < gezeigt.count || alle.count > gezeigt.count) { oeffnen(t) }
            }
            if alle.count > gezeigt.count {
                ListenZeile(titel: "\(alle.count - gezeigt.count) weitere", marken: Marken(), stil: stil) { oeffnen(nil) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Wartet auf dich")
    }
}

// MARK: - Threads an einer Antwort

/// Die Zuordnung und offene Fragen bleiben hier. Live-Arbeit steht über der Eingabe.
struct ThreadBogen: View {
    let threads: [ThreadZeile]
    let stil: ChatStil
    let oeffnen: () -> Void

    var body: some View {
        let marken = Marken(frage: threads.filter(\.frage).count)
        let text = threads.count == 1 ? "1 Thread" : "\(threads.count) Threads"
        Button(action: oeffnen) {
            HStack(alignment: stil.neu ? .bottom : .center, spacing: 8) {
                Bogen().stroke(stil.leise.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)).frame(width: 14, height: 14).offset(y: stil.neu ? 0 : 6)
                Text(text).font(.subheadline).foregroundColor(stil.leise)
                    .padding(.bottom, stil.neu ? 2 : 0)
                MarkenZahl(marken: marken, stil: stil)
                    .padding(.bottom, stil.neu ? 2 : 0)
            }
            .padding(.leading, 22).padding(.trailing, 12)
            .frame(minHeight: 44, alignment: stil.neu ? .bottom : .center).contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        .padding(.bottom, stil.neu ? -12 : -14) // Nur den Zeilenabstand aufheben.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text).accessibilityValue(marken.gesprochen)
        .accessibilityHint(threads.count == 1 ? "Öffnet den Thread" : "Öffnet die Threads")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { oeffnen() }
    }

    private struct Bogen: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.maxY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
            return p
        }
    }
}
