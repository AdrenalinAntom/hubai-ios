// Widgets für Home-Bildschirm, Sperrbildschirm und StandBy (Entwürfe W1–W3, /mnt/project-files/kalender-widgets-entwurf).
// Alle einstellbar (lange drücken → Widget bearbeiten). Antippen öffnet Hubai an der passenden Stelle (hubai://…).
import WidgetKit
import SwiftUI
import AppIntents

// MARK: Zeitleiste

struct HEintrag<K: WidgetConfigurationIntent>: TimelineEntry {
    let date: Date
    let d: WDaten
    let k: K
}

struct DatenProvider<K: WidgetConfigurationIntent>: AppIntentTimelineProvider {
    typealias Entry = HEintrag<K>
    typealias Intent = K

    func placeholder(in context: Context) -> HEintrag<K> {
        HEintrag(date: Date(), d: .beispiel, k: K())
    }
    func snapshot(for configuration: K, in context: Context) async -> HEintrag<K> {
        if context.isPreview { return HEintrag(date: Date(), d: .beispiel, k: configuration) }
        return HEintrag(date: Date(), d: await Hubai.laden(), k: configuration)
    }
    func timeline(for configuration: K, in context: Context) async -> Timeline<HEintrag<K>> {
        let d = await Hubai.laden()
        let jetzt = Date()
        let leer = WDaten(neues_aussehen: d.neues_aussehen, alt: true)
        guard let stand = d.stand, WidgetSchutz.gueltig(stand, jetzt: jetzt) else {
            return Timeline(entries: [HEintrag(date: jetzt, d: d.gesperrt == true ? d : leer, k: configuration)],
                            policy: .after(jetzt.addingTimeInterval(900)))
        }
        let ende = stand.addingTimeInterval(3600)
        // Dazu genau Mitternacht, damit „Heute“ und das Datum pünktlich wechseln
        let k = Calendar.current, mitternacht = k.date(byAdding: .day, value: 1, to: k.startOfDay(for: jetzt)) ?? ende
        var zeiten: [Date] = (0..<4).map { jetzt.addingTimeInterval(Double($0) * 900) }
        if !zeiten.contains(mitternacht) { zeiten.append(mitternacht) }
        var l = zeiten.sorted()
            .filter { $0 < ende }
            .map { HEintrag(date: $0, d: d, k: configuration) }
        l.append(HEintrag(date: ende, d: leer, k: configuration))
        return Timeline(entries: l, policy: .after(min(ende, jetzt.addingTimeInterval(900))))
    }
}

// MARK: Bausteine

// Nur für farbige Home-Widgets. Sperrbildschirm, getönte Darstellung und
// das bisherige Aussehen behalten ihre System- und Bereichsfarben.
struct WidgetFarben: DynamicProperty {
    @Environment(\.colorScheme) private var schema
    @Environment(\.widgetRenderingMode) private var modus
    @Environment(\.widgetFamily) private var familie

    func aktiv(_ daten: WDaten) -> Bool {
        daten.neues_aussehen == true && modus == .fullColor &&
            (familie == .systemSmall || familie == .systemMedium || familie == .systemLarge)
    }

    func blau(_ daten: WDaten) -> Color {
        aktiv(daten) ? Color(hex: schema == .light ? "#3659BE" : "#A9C5FF") : .hubai
    }
    func mint(_ daten: WDaten) -> Color {
        aktiv(daten) ? Color(hex: schema == .light ? "#087367" : "#68DCC1") : Color(hex: "#3DD68C")
    }
    func warm(_ daten: WDaten) -> Color {
        aktiv(daten) ? Color(hex: schema == .light ? "#914609" : "#FFC283") : Color(hex: "#F5A524")
    }
    func violett(_ daten: WDaten) -> Color {
        aktiv(daten) ? Color(hex: schema == .light ? "#6245A6" : "#CFBAFF") : .hubaiViolett
    }
}

extension View {
    func hubaiHintergrund(_ daten: WDaten, knopf: Bool = false) -> some View {
        modifier(WidgetRahmen(d: daten, knopf: knopf))
    }
}

private struct WidgetRahmen: ViewModifier {
    let d: WDaten
    let knopf: Bool
    @Environment(\.colorScheme) var schema
    @Environment(\.widgetFamily) var familie
    fileprivate var farben = WidgetFarben()

    func body(content: Content) -> some View {
        let neu = d.neues_aussehen == true
        let sperrformat = familie == .accessoryInline || familie == .accessoryCircular || familie == .accessoryRectangular
        Group {
            if !knopf && (d.gesperrt == true || (d.alt == true && d.heute == nil)) {
                Label(d.gesperrt == true ? "Hubai öffnen" : "Offline",
                      systemImage: d.gesperrt == true ? "lock" : "wifi.slash")
                    .font(.caption)
                    .widgetURL(URL(string: "hubai://start"))
            } else {
                content
                    .privacySensitive(!knopf)
                    .overlay(alignment: .bottomTrailing) {
                        if !knopf, !sperrformat, let stand = d.stand {
                            Text(stand, style: .relative)
                                .font(.caption2).padding(3)
                                .background(.regularMaterial, in: Capsule())
                                .accessibilityLabel(Text("Stand \(stand, style: .relative)"))
                        }
                    }
            }
        }
        .environment(\.colorScheme, neu || sperrformat ? schema : .dark)
        .containerBackground(for: .widget) {
            if farben.aktiv(d) { Grund.karte.farbe(hell: schema == .light) }
            else if neu { Color(uiColor: .secondarySystemGroupedBackground) }
            else { LinearGradient(colors: [Color(hex: "#161B26"), Color(hex: "#0B0D12")], startPoint: .top, endPoint: .bottom) }
        }
    }
}

// Im Sperrformat hat der Datenstand eigenen Platz und wächst nicht mit der abgelaufenen Zeit.
private struct KompaktStand: View {
    let stand: Date?

    var body: some View {
        if let stand {
            Text(verbatim: "↻" + Zeit.uhr.string(from: stand))
                .font(.system(size: 9, weight: .medium)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(width: 30, height: 10)
                .accessibilityLabel(Text("Stand \(stand, style: .relative)"))
                .allowsHitTesting(false)
        }
    }
}

private extension WDaten {
    // Inline bleibt genau eine Textzeile mit dem eigentlichen Inhalt zuerst.
    func mitStand(_ text: String) -> String {
        guard let stand else { return text }
        return text + " · Stand " + Zeit.uhr.string(from: stand)
    }
}

struct Kopf: View {
    let symbol: String
    let titel: String
    var farbe: Color = .hubai
    var rechts: String = ""
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(farbe)
            Text(titel).font(.system(size: 13, weight: .bold)).foregroundStyle(farbe)
            Spacer(minLength: 0)
            if !rechts.isEmpty { Text(rechts).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.leise) }
        }
    }
}

struct TerminZeile: View {
    let t: WTermin
    /// Nur gesetzt, wenn der Tag dabeistehen soll: der Zeitpunkt, von dem aus „Heute“ und „Morgen“ zählen
    var tagAb: Date? = nil
    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2).fill(t.tint).frame(width: 4)
            VStack(alignment: .leading, spacing: 1) {
                Text(t.titel).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text((tagAb.map { Zeit.tagName(t.beginn, ab: $0) + " · " } ?? "") + t.spanne).font(.system(size: 11)).foregroundStyle(Color.leise).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 30)
    }
}

struct Leer: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 13)).foregroundStyle(Color.leise).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }
}

// MARK: 1 Hubai-Knopf

struct KnopfAnsicht: View {
    let e: HEintrag<KnopfKonfig>
    @Environment(\.widgetFamily) var familie
    var a: HubaiAktion { e.k.aktion }
    var body: some View {
        Group {
            switch familie {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: a.symbol).font(.system(size: 22, weight: .semibold))
                }
                .widgetLabel(a.kurz)
            case .accessoryRectangular:
                HStack(spacing: 8) {
                    ZStack { Circle().fill(.white.opacity(0.2)); Image(systemName: a.symbol).font(.system(size: 18, weight: .bold)) }.frame(width: 38, height: 38)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Hubai").font(.system(size: 15, weight: .bold))
                        Text(a.kurz).font(.system(size: 13)).opacity(0.8)
                    }
                    Spacer(minLength: 0)
                }
            case .accessoryInline:
                Label("Hubai · " + a.kurz, systemImage: a.symbol)
            default:
                VStack(alignment: .leading, spacing: 0) {
                    ZStack {
                        Circle().fill(LinearGradient(colors: [.hubai, .hubaiViolett], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: a.symbol).font(.system(size: 26, weight: .bold)).foregroundStyle(.white)
                    }
                    .frame(width: 58, height: 58)
                    Spacer(minLength: 0)
                    Text("Hubai").font(.system(size: 17, weight: .bold))
                    Text(a == .sprechen ? "Tippen und sprechen" : a.kurz).font(.system(size: 12)).foregroundStyle(Color.leise)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .widgetURL(a.url)
        .hubaiHintergrund(e.d, knopf: true)
    }
}

struct KnopfProvider: AppIntentTimelineProvider {
    typealias Entry = HEintrag<KnopfKonfig>
    typealias Intent = KnopfKonfig
    func placeholder(in context: Context) -> HEintrag<KnopfKonfig> { HEintrag(date: Date(), d: WDaten(), k: KnopfKonfig()) }
    func snapshot(for configuration: KnopfKonfig, in context: Context) async -> HEintrag<KnopfKonfig> { HEintrag(date: Date(), d: WDaten(), k: configuration) }
    func timeline(for configuration: KnopfKonfig, in context: Context) async -> Timeline<HEintrag<KnopfKonfig>> {
        Timeline(entries: [HEintrag(date: Date(), d: WDaten(), k: configuration)], policy: .never)
    }
}

struct KnopfWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "knopf", intent: KnopfKonfig.self, provider: KnopfProvider()) { e in KnopfAnsicht(e: e) }
            .configurationDisplayName("Hubai-Knopf")
            .description("Ein Tipp, und du sprichst mit Hubai. Oder: Chats, Termin, Aufgabe, Einkauf.")
            .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: 2 Kalender

struct KalenderAnsicht: View {
    let e: HEintrag<KalenderKonfig>
    fileprivate var farben = WidgetFarben()
    @Environment(\.widgetFamily) var familie
    var kommende: [WTermin] { e.d.kommende(ab: e.date, aufgaben: e.k.aufgaben) }
    var heute: [WTermin] { kommende.filter { $0.amTag(e.date) } }

    var body: some View {
        Group {
            switch familie {
            case .accessoryInline:
                Label(e.d.mitStand(kommende.first.map { $0.uhrzeit + " " + $0.titel } ?? "Keine Termine"), systemImage: "calendar")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Text(kommende.first.map { Zeit.tagName($0.beginn, ab: e.date) + " · " + $0.uhrzeit } ?? "Kalender")
                            .font(.system(size: 12, weight: .semibold)).opacity(0.8)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        KompaktStand(stand: e.d.stand)
                    }
                    if let t = kommende.first {
                        Text(t.titel).font(.system(size: 15, weight: .bold)).lineLimit(1)
                        if kommende.count > 1 { Text("dann " + kommende[1].titel).font(.system(size: 12)).opacity(0.7).lineLimit(1) }
                    } else {
                        Text("Keine Termine").font(.system(size: 15, weight: .bold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                if e.k.ansicht == .monat { monat } else { liste }
            }
        }
        .widgetURL(URL(string: "hubai://kalender"))
        .hubaiHintergrund(e.d)
    }

    var anzahl: Int { familie == .systemLarge ? 8 : (familie == .systemMedium ? 3 : 2) }

    var liste: some View {
        let l = e.k.ansicht == .heute ? heute : kommende
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(Zeit.wochentag.string(from: e.date).uppercased()).font(.system(size: 11, weight: .bold))
                        .foregroundStyle(farben.aktiv(e.d) ? farben.blau(e.d) : Color(hex: "#FF5A5F"))
                    Text("\(Calendar.current.component(.day, from: e.date))").font(.system(size: familie == .systemSmall ? 30 : 26, weight: .bold))
                }
                Spacer(minLength: 0)
                if familie != .systemSmall {
                    Link(destination: URL(string: "hubai://neu-termin")!) {
                        Image(systemName: "plus").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 28, height: 28).background(Circle().fill(farben.aktiv(e.d) ? Color(hex: "#425DBD") : Color.hubai))
                            .kreisFlaeche()
                    }
                    .accessibilityLabel("Neuer Termin")
                }
            }
            if l.isEmpty {
                Leer(text: e.k.ansicht == .heute ? "Heute frei" : "Keine Termine")
            } else {
                ForEach(Array(l.prefix(anzahl).enumerated()), id: \.offset) { _, t in
                    TerminZeile(t: t, tagAb: e.k.ansicht == .naechste && !t.amTag(e.date) ? e.date : nil)
                }
                Spacer(minLength: 0)
            }
        }
    }

    var monat: some View {
        HStack(alignment: .top, spacing: 12) {
            MonatsGitter(datum: e.date, termine: kommende, klein: familie != .systemLarge,
                         akzent: farben.aktiv(e.d) ? farben.blau(e.d) : nil)
            if familie == .systemMedium {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(kommende.prefix(3).enumerated()), id: \.offset) { _, t in TerminZeile(t: t, tagAb: t.amTag(e.date) ? nil : e.date) }
                    if kommende.isEmpty { Leer(text: "Keine Termine") }
                    Spacer(minLength: 0)
                }
            }
        }
    }
}

struct MonatsGitter: View {
    let datum: Date
    let termine: [WTermin]
    let klein: Bool
    let akzent: Color?
    var tage: [Date?] {
        var k = Calendar(identifier: .gregorian); k.firstWeekday = 2
        let start = k.date(from: k.dateComponents([.year, .month], from: datum)) ?? datum
        let anzahl = k.range(of: .day, in: .month, for: start)?.count ?? 30
        let versatz = (k.component(.weekday, from: start) + 5) % 7
        var l: [Date?] = Array(repeating: nil, count: versatz)
        for i in 0..<anzahl { l.append(k.date(byAdding: .day, value: i, to: start)) }
        while l.count % 7 != 0 { l.append(nil) }
        return l
    }
    var body: some View {
        let groesse: CGFloat = klein ? 10 : 13
        VStack(alignment: .leading, spacing: klein ? 2 : 6) {
            Text(Zeit.monat.string(from: datum).uppercased()).font(.system(size: klein ? 11 : 13, weight: .bold)).foregroundStyle(akzent ?? Color(hex: "#FF5A5F"))
            Grid(horizontalSpacing: klein ? 2 : 6, verticalSpacing: klein ? 1 : 6) {
                GridRow { ForEach(["M", "D", "M", "D", "F", "S", "S"].indices, id: \.self) { i in Text(["M", "D", "M", "D", "F", "S", "S"][i]).font(.system(size: groesse - 1, weight: .bold)).foregroundStyle(Color.leise).frame(maxWidth: .infinity) } }
                ForEach(0..<(tage.count / 7), id: \.self) { w in
                    GridRow {
                        ForEach(0..<7, id: \.self) { i in zelle(tage[w * 7 + i], groesse) }
                    }
                }
            }
        }
    }
    @ViewBuilder func zelle(_ t: Date?, _ g: CGFloat) -> some View {
        if let t {
            let heute = Calendar.current.isDate(t, inSameDayAs: datum)
            let belegt = termine.contains { $0.amTag(t) }
            VStack(spacing: 0) {
                Text("\(Calendar.current.component(.day, from: t))")
                    .font(.system(size: g, weight: heute ? .bold : .medium))
                    .foregroundStyle(heute ? Color.white : Color.primary.opacity(0.9))
                    .frame(width: g * 1.9, height: g * 1.7)
                    .background(Circle().fill(heute ? Color(hex: akzent == nil ? "#FF5A5F" : "#425DBD") : Color.clear))
                Circle().fill(belegt && !heute ? (akzent ?? .hubai) : Color.clear).frame(width: 3, height: 3)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel((heute ? "Heute, " : "") + Zeit.wtKurz.string(from: t) + (belegt ? ", mit Termin" : ""))
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}

struct KalenderWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "kalender", intent: KalenderKonfig.self, provider: DatenProvider<KalenderKonfig>()) { e in KalenderAnsicht(e: e) }
            .configurationDisplayName("Kalender")
            .description("Termine aus Google und Apple, auf Wunsch mit Aufgaben. Ansicht: heute, nächste oder Monat.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: 3 Aufgaben

struct AufgabenAnsicht: View {
    let e: HEintrag<AufgabenKonfig>
    fileprivate var farben = WidgetFarben()
    @Environment(\.colorScheme) private var schema
    @Environment(\.widgetFamily) var familie
    var eintraege: [(String, String, String)] {
        switch e.k.liste {
        case .heute: return (e.d.aufgaben?.heute ?? []).map { ($0.id, $0.titel, $0.uhr ?? "") }
        case .alle: return (e.d.aufgaben?.naechste ?? []).map { x in (x.id, x.titel, AufgabenAnsicht.wann(x, ab: e.date)) }
        case .einkaufen: return (e.d.einkauf ?? []).map { ($0.id, $0.titel, $0.menge ?? "") }
        }
    }
    /// Alle, nicht nur die, die hubai fürs Widget mitschickt
    var anzahl: Int {
        switch e.k.liste {
        case .heute: return e.d.zahlHeute
        case .alle: return max(e.d.aufgaben?.offen ?? 0, eintraege.count)
        case .einkaufen: return e.d.zahlEinkauf
        }
    }
    static func wann(_ x: WAufgabe, ab jetzt: Date) -> String {
        guard let f = x.faellig, let d = Zeit.datum(f) else { return "" }
        return Zeit.tagName(d, ab: jetzt)
    }
    var titel: String { e.k.liste == .einkaufen ? "Einkauf" : (e.k.liste == .heute ? "Heute" : "Aufgaben") }
    var symbol: String { e.k.liste == .einkaufen ? "cart.fill" : "checkmark.circle.fill" }
    var farbe: Color { e.k.liste == .einkaufen ? farben.warm(e.d) : farben.mint(e.d) }
    var ziel: URL { URL(string: e.k.liste == .einkaufen ? "hubai://einkauf" : "hubai://aufgaben")! }
    var neu: URL { URL(string: e.k.liste == .einkaufen ? "hubai://einkauf" : "hubai://neu-aufgabe")! }

    var body: some View {
        Group {
            switch familie {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(height: 11)
                        Text("\(anzahl)").font(.system(size: 14, weight: .bold))
                            .lineLimit(1).minimumScaleFactor(0.65).frame(height: 16)
                        KompaktStand(stand: e.d.stand)
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Label(titel + " · \(anzahl)", systemImage: symbol)
                            .font(.system(size: 12, weight: .semibold)).opacity(0.85)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        KompaktStand(stand: e.d.stand)
                    }
                    ForEach(Array(eintraege.prefix(2).enumerated()), id: \.offset) { _, x in Text(x.1).font(.system(size: 14, weight: .semibold)).lineLimit(1) }
                    if eintraege.isEmpty { Text("Alles erledigt").font(.system(size: 14, weight: .semibold)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Kopf(symbol: symbol, titel: titel, farbe: farbe, rechts: "\(anzahl)")
                        if familie != .systemSmall {
                            Link(destination: neu) {
                                Image(systemName: "plus").font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(farben.aktiv(e.d) && schema == .light ? Color.white : Color.black)
                                    .frame(width: 24, height: 24).background(Circle().fill(farbe))
                                    .kreisFlaeche()
                            }
                            .accessibilityLabel(e.k.liste == .einkaufen ? "Einkaufsliste öffnen" : "Neue Aufgabe")
                        }
                    }
                    if eintraege.isEmpty { Leer(text: e.k.liste == .einkaufen ? "Nichts auf der Liste" : "Alles erledigt") }
                    ForEach(Array(eintraege.prefix(familie == .systemLarge ? 9 : (familie == .systemMedium ? 4 : 3)).enumerated()), id: \.offset) { _, x in
                        HStack(spacing: 8) {
                            Button(intent: AbhakenIntent(id: x.0)) {
                                Image(systemName: "circle").font(.system(size: 17, weight: .medium)).foregroundStyle(farbe).kreisFlaeche()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(x.1 + " abhaken")
                            Text(x.1).font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 0)
                            if !x.2.isEmpty { Text(x.2).font(.system(size: 11)).foregroundStyle(Color.leise).lineLimit(1) }
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .widgetURL(ziel)
        .hubaiHintergrund(e.d)
    }
}

struct AufgabenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "aufgaben", intent: AufgabenKonfig.self, provider: DatenProvider<AufgabenKonfig>()) { e in AufgabenAnsicht(e: e) }
            .configurationDisplayName("Aufgaben")
            .description("Heute, alle offenen oder die Einkaufsliste. Abhaken direkt im Widget.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: 4 Zuhause

struct ZuhauseAnsicht: View {
    let e: HEintrag<ZuhauseKonfig>
    @Environment(\.widgetFamily) var familie
    var geraete: [WGeraet] {
        let alle = e.d.zuhause ?? []
        let gewaehlt = e.k.ids.compactMap { id in alle.first { $0.geraet == id } }
        if !gewaehlt.isEmpty { return gewaehlt }
        let heizung = alle.filter { $0.art == "climate" }.prefix(1)
        let licht = alle.filter { $0.art == "light" }.prefix(3)
        return Array(heizung) + Array(licht)
    }

    var body: some View {
        Group {
            switch familie {
            case .accessoryCircular:
                if let g = geraete.first {
                    Button(intent: SchaltenIntent(geraet: g.geraet)) {
                        ZStack {
                            AccessoryWidgetBackground()
                            VStack(spacing: 0) {
                                Image(systemName: g.symbol).font(.system(size: 10, weight: .bold)).frame(height: 11)
                                Text(g.art == "climate" ? (g.temperatur.map { String(Int($0.rounded())) + "°" } ?? "–") : (g.an ? "an" : "aus"))
                                    .font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7).frame(height: 16)
                                KompaktStand(stand: e.d.stand)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(e.d.mitStand(g.name + ", " + g.zustandText))
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        VStack(spacing: 1) {
                            Image(systemName: "house.fill")
                            KompaktStand(stand: e.d.stand)
                        }
                    }
                }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    if geraete.isEmpty { KompaktStand(stand: e.d.stand) }
                    ForEach(Array(geraete.prefix(3).enumerated()), id: \.offset) { i, g in
                        HStack(spacing: 4) {
                            Image(systemName: g.symbol).font(.system(size: 11, weight: .bold)).frame(width: 14)
                            Text(g.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text(g.zustandText).font(.system(size: 12)).opacity(0.8)
                                .lineLimit(1).minimumScaleFactor(0.8).layoutPriority(1)
                            if i == 0 { KompaktStand(stand: e.d.stand) }
                        }
                    }
                }
            case .systemSmall:
                if let g = geraete.first, g.art == "climate", geraete.count == 1 { HeizungKachel(g: g, gross: true) } else { kacheln(2, spalten: 1) }
            case .systemLarge:
                kacheln(4, spalten: 2)
            default:
                kacheln(4, spalten: 2)
            }
        }
        .widgetURL(URL(string: "hubai://smarthome"))
        .hubaiHintergrund(e.d)
    }

    func kacheln(_ n: Int, spalten: Int) -> some View {
        let l = Array(geraete.prefix(n))
        return VStack(alignment: .leading, spacing: 6) {
            if l.isEmpty { Leer(text: "Keine Geräte") }
            ForEach(0..<((l.count + spalten - 1) / spalten), id: \.self) { r in
                HStack(spacing: 6) {
                    ForEach(0..<spalten, id: \.self) { s in
                        if r * spalten + s < l.count {
                            let g = l[r * spalten + s]
                            if g.art == "climate" { HeizungKachel(g: g, gross: false) } else { GeraetKachel(g: g) }
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }
}

struct GeraetKachel: View {
    let g: WGeraet
    var body: some View {
        Button(intent: SchaltenIntent(geraet: g.geraet)) {
            HStack(spacing: 8) {
                Image(systemName: g.symbol).font(.system(size: 16, weight: .bold))
                    .foregroundStyle(g.an ? Color.black : Color.primary)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(g.an ? Color(hex: "#F5C542") : Color.primary.opacity(0.12)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(g.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(g.zustandText).font(.system(size: 11)).foregroundStyle(Color.leise).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14).fill(g.an ? Color.primary.opacity(0.16) : Color.karte))
        }
        .buttonStyle(.plain)
    }
}

extension View {
    /// Die Kreise zum Tippen sind klein. Es geht auch knapp daneben, ohne dass sich im Widget etwas verschiebt.
    /// Senkrecht nur 2: Die Zeilen stehen 4 auseinander, mehr würde die Nachbarzeile abhaken.
    func kreisFlaeche() -> some View {
        padding(.horizontal, 10).padding(.vertical, 2).contentShape(Rectangle()).padding(.horizontal, -10).padding(.vertical, -2)
    }
}

struct HeizungKachel: View {
    let g: WGeraet
    let gross: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: gross ? 4 : 2) {
            HStack(spacing: 4) {
                Image(systemName: "thermometer.medium").font(.system(size: 12, weight: .bold)).foregroundStyle(Color(hex: "#FF8A4C"))
                Text(g.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            Text(g.temperatur.map { Zeit.grad($0) } ?? "–").font(.system(size: gross ? 34 : 20, weight: .bold))
            if gross { Text(g.soll.map { "Ziel " + Zeit.grad($0) } ?? (g.an ? "an" : "aus")).font(.system(size: 12)).foregroundStyle(Color.leise) }
            HStack(spacing: 6) {
                Button(intent: HeizungIntent(geraet: g.geraet, schritt: -0.5)) {
                    Image(systemName: "minus").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity, minHeight: gross ? 30 : 22)
                        .background(Capsule().fill(Color.primary.opacity(0.12)))
                }.buttonStyle(.plain).accessibilityLabel(g.name + " ein halbes Grad kälter")
                Button(intent: HeizungIntent(geraet: g.geraet, schritt: 0.5)) {
                    Image(systemName: "plus").font(.system(size: 13, weight: .bold)).frame(maxWidth: .infinity, minHeight: gross ? 30 : 22)
                        .background(Capsule().fill(Color(hex: "#FF8A4C").opacity(0.35)))
                }.buttonStyle(.plain).accessibilityLabel(g.name + " ein halbes Grad wärmer")
            }
        }
        .padding(gross ? 0 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14).fill(gross ? Color.clear : Color.karte))
    }
}

struct ZuhauseWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "zuhause", intent: ZuhauseKonfig.self, provider: DatenProvider<ZuhauseKonfig>()) { e in ZuhauseAnsicht(e: e) }
            .configurationDisplayName("Zuhause")
            .description("Bis zu vier Geräte deiner Wahl: Heizung, Licht, Sauger, Szenen. Schalten direkt im Widget.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

// MARK: 5 Einkaufsliste

struct EinkaufAnsicht: View {
    let e: HEintrag<EinkaufKonfig>
    fileprivate var farben = WidgetFarben()
    @Environment(\.widgetFamily) var familie
    var body: some View {
        let l = e.d.einkauf ?? []
        let farbe = farben.warm(e.d)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Kopf(symbol: "cart.fill", titel: "Einkauf", farbe: farbe, rechts: "\(e.d.zahlEinkauf)")
            }
            if l.isEmpty { Leer(text: "Nichts auf der Liste") }
            let n = familie == .systemLarge ? 10 : (familie == .systemMedium ? 4 : 3)
            if familie == .systemMedium {
                let links = Array(l.prefix(n)), rechts = Array(l.dropFirst(n).prefix(n))
                HStack(alignment: .top, spacing: 10) {
                    spalte(links, farbe)
                    spalte(rechts, farbe)
                }
            } else {
                spalte(Array(l.prefix(n)), farbe)
            }
            Spacer(minLength: 0)
        }
        .widgetURL(URL(string: "hubai://einkauf"))
        .hubaiHintergrund(e.d)
    }
    func spalte(_ l: [WEinkauf], _ farbe: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(l, id: \.id) { x in
                HStack(spacing: 7) {
                    Button(intent: AbhakenIntent(id: x.id)) {
                        Image(systemName: "circle").font(.system(size: 16, weight: .medium)).foregroundStyle(farbe).kreisFlaeche()
                    }.buttonStyle(.plain).accessibilityLabel(x.titel + " abhaken")
                    Text(x.titel).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    if e.k.mengen, let m = x.menge, !m.isEmpty { Text(m).font(.system(size: 11)).foregroundStyle(Color.leise) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

struct EinkaufWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "einkauf", intent: EinkaufKonfig.self, provider: DatenProvider<EinkaufKonfig>()) { e in EinkaufAnsicht(e: e) }
            .configurationDisplayName("Einkaufsliste")
            .description("Was noch fehlt. Im Laden direkt abhaken.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: 6 Konto

struct KontoAnsicht: View {
    let e: HEintrag<KontoKonfig>
    fileprivate var farben = WidgetFarben()
    @Environment(\.widgetFamily) var familie
    var body: some View {
        let k = e.d.konto
        Group {
            switch familie {
            case .accessoryInline:
                Label(e.d.mitStand(e.k.wert == .ausgaben ? "−" + Zeit.betrag(k?.monat_raus) + " im Monat" : Zeit.betrag(k?.stand)), systemImage: "eurosign.circle")
                    .privacySensitive()
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 3) {
                        Text("Girokonto").font(.system(size: 12, weight: .semibold)).opacity(0.8)
                        Spacer(minLength: 0)
                        KompaktStand(stand: e.d.stand)
                    }
                    Text(e.k.wert == .ausgaben ? "−" + Zeit.betrag(k?.monat_raus) : Zeit.betrag(k?.stand)).font(.system(size: 18, weight: .bold)).privacySensitive()
                    if e.k.wert == .beides { Text("↓ " + Zeit.betrag(k?.monat_raus) + " diesen Monat").font(.system(size: 12)).opacity(0.75).privacySensitive() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Kopf(symbol: "eurosign.circle.fill", titel: "Girokonto", farbe: farben.mint(e.d))
                    Spacer(minLength: 0)
                    if e.k.wert != .ausgaben {
                        Text(Zeit.betrag(k?.stand)).font(.system(size: 26, weight: .bold)).minimumScaleFactor(0.6).lineLimit(1).privacySensitive()
                    }
                    if e.k.wert != .stand {
                        Text("↓ " + Zeit.betrag(k?.monat_raus) + " im " + Zeit.monat.string(from: e.date)).font(.system(size: e.k.wert == .ausgaben ? 18 : 12, weight: e.k.wert == .ausgaben ? .bold : .regular))
                            .foregroundStyle(e.k.wert == .ausgaben ? Color.primary : Color.leise).lineLimit(1).minimumScaleFactor(0.7).privacySensitive()
                        Text("↑ " + Zeit.betrag(k?.monat_rein)).font(.system(size: 12)).foregroundStyle(farben.mint(e.d)).privacySensitive()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .widgetURL(URL(string: "hubai://finanzen"))
        .hubaiHintergrund(e.d)
    }
}

struct KontoWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "konto", intent: KontoKonfig.self, provider: DatenProvider<KontoKonfig>()) { e in KontoAnsicht(e: e) }
            .configurationDisplayName("Konto")
            .description("Kontostand und Ausgaben im Monat. Gesperrt verborgen.")
            .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: 7 Hubai-Lage (Projekte, Mitteilungen, Fristen)

struct LageAnsicht: View {
    let e: HEintrag<LageKonfig>
    fileprivate var farben = WidgetFarben()
    @Environment(\.widgetFamily) var familie
    var body: some View {
        Group {
            switch e.k.was {
            case .projekte: projekte
            case .mitteilungen: mitteilungen
            case .fristen: fristen
            }
        }
        .hubaiHintergrund(e.d)
    }

    var projekte: some View {
        let p = e.d.projekte
        let info = e.d.neues_aussehen == true ? p?.anzeige : nil
        return VStack(alignment: .leading, spacing: 5) {
            if info == nil {
                Kopf(symbol: "square.stack.3d.up.fill", titel: "Projekte", farbe: farben.violett(e.d))
            }
            HStack(spacing: 6) {
                zahl(p?.warten ?? 0, "insgesamt offen", (p?.warten ?? 0) > 0 ? farben.warm(e.d) : Color.leise)
                if familie != .systemSmall { zahl(p?.laufen ?? 0, "insgesamt aktiv", farben.blau(e.d)) }
            }
            // Der Name gehört zur ersten Frage bzw. zum ersten aktiven Projekt, nicht zu den Summen.
            if let info { ProjektLabel(info: info) }
            if let f = p?.frage, !f.isEmpty {
                Text(f).font(.system(size: 12)).foregroundStyle(Color.leise).lineLimit(familie == .systemSmall ? 2 : 3)
            } else if e.d.neues_aussehen == true && familie != .systemSmall && (p?.warten ?? 0) == 0 {
                ForEach(Array((p?.aktiv ?? []).dropFirst().prefix(2))) { projekt in
                    ProjektLabel(info: projekt)
                }
            } else if familie == .systemSmall {
                Text("\(p?.laufen ?? 0) insgesamt aktiv").font(.system(size: 12)).foregroundStyle(Color.leise)
            }
            Spacer(minLength: 0)
        }
        .widgetURL(URL(string: "hubai://projekte"))
    }
    func zahl(_ n: Int, _ t: String, _ f: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").font(.system(size: 26, weight: .bold)).foregroundStyle(f)
            Text(t).font(.system(size: 11)).foregroundStyle(Color.leise)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var mitteilungen: some View {
        let m = e.d.mitteilungen
        return VStack(alignment: .leading, spacing: 5) {
            Kopf(symbol: "bell.fill", titel: "Mitteilungen", farbe: farben.aktiv(e.d) ? farben.warm(e.d) : Color(hex: "#FF5A5F"), rechts: (m?.ungelesen ?? 0) > 0 ? "\(m?.ungelesen ?? 0) neu" : "")
            let l = m?.letzte ?? []
            if l.isEmpty { Leer(text: "Nichts Neues") }
            ForEach(Array(l.prefix(familie == .systemSmall ? 2 : 3).enumerated()), id: \.offset) { _, x in
                VStack(alignment: .leading, spacing: 0) {
                    Text(x.titel).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let t = x.text, !t.isEmpty, familie != .systemSmall { Text(t).font(.system(size: 11)).foregroundStyle(Color.leise).lineLimit(1) }
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(URL(string: "hubai://mitteilungen"))
    }

    var fristen: some View {
        let l = e.d.fristen ?? []
        return VStack(alignment: .leading, spacing: 5) {
            Kopf(symbol: "doc.text.fill", titel: "Fristen", farbe: farben.warm(e.d))
            if l.isEmpty { Leer(text: "Keine Frist bald") }
            ForEach(Array(l.prefix(familie == .systemSmall ? 2 : 3).enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 0) {
                    Text(f.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text("kündigen bis " + (f.kuendigen_bis.flatMap { Zeit.datum($0) }.map { Zeit.wtKurz.string(from: $0) } ?? "–")).font(.system(size: 11)).foregroundStyle(Color.leise)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(URL(string: "hubai://vertraege"))
    }
}

struct LageWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "lage", intent: LageKonfig.self, provider: DatenProvider<LageKonfig>()) { e in LageAnsicht(e: e) }
            .configurationDisplayName("Hubai-Lage")
            .description("Was auf dich wartet: Entscheidungen in Projekten, Mitteilungen oder Vertrags-Fristen.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

// MARK: 8 Kurz-Info (vor allem Sperrbildschirm)

struct KurzAnsicht: View {
    let e: HEintrag<KurzKonfig>
    fileprivate var farben = WidgetFarben()
    @Environment(\.widgetFamily) var familie

    var wert: (symbol: String, gross: String, text: String, link: String) {
        let d = e.d
        switch e.k.wert {
        case .hubai: return ("waveform", "", "Hubai", "sprechen")
        case .termin:
            let t = d.kommende(ab: e.date).first
            return ("calendar", t.map { $0.istGanztag ? "•" : Zeit.uhr.string(from: $0.beginn) } ?? "–", t.map { $0.titel } ?? "Keine Termine", "kalender")
        case .aufgaben:
            let n = d.zahlHeute
            return ("checkmark.circle", "\(n)", n == 1 ? "1 Aufgabe heute" : "\(n) Aufgaben heute", "aufgaben")
        case .einkauf:
            let n = d.zahlEinkauf
            return ("cart", "\(n)", n == 1 ? "1 Sache einkaufen" : "\(n) Sachen einkaufen", "einkauf")
        case .geraet:
            let g = d.geraet(e.k.geraet?.id) ?? d.zuhause?.first { $0.art == "climate" }
            guard let g else { return ("house", "–", "Gerät wählen", "smarthome") }
            let gross = g.art == "climate" ? (g.temperatur.map { String(Int($0.rounded())) + "°" } ?? "–") : (g.an ? "an" : "aus")
            return (g.symbol, gross, g.name + " · " + g.zustandText, "smarthome")
        case .mitteilungen:
            let n = d.mitteilungen?.ungelesen ?? 0
            return ("bell", "\(n)", n == 0 ? "Nichts Neues" : "\(n) ungelesen", "mitteilungen")
        case .fragen:
            let n = d.fragen?.anzahl ?? 0
            return ("questionmark.bubble", "\(n)", n == 0 ? "Keine Frage offen" : (n == 1 ? "1 Frage wartet" : "\(n) Fragen warten"), "fragen")
        case .entscheidungen:
            let n = d.projekte?.warten ?? 0
            if d.neues_aussehen == true, n > 0, let info = d.projekte?.frageProjekt {
                if n == 1 { return (info.symbol, "1", info.name + " · 1 offen", "projekte") }
                return ("square.stack.3d.up", "\(n)", "\(n) offen · zuerst " + info.name, "projekte")
            }
            return ("square.stack.3d.up", "\(n)", n == 0 ? "Nichts wartet" : (n == 1 ? "1 Entscheidung" : "\(n) Entscheidungen"), "projekte")
        case .konto:
            return ("eurosign.circle", "€", Zeit.betrag(d.konto?.stand), "finanzen")
        }
    }

    var body: some View {
        let w = wert
        let info = e.k.wert == .entscheidungen && e.d.neues_aussehen == true &&
            (e.d.projekte?.warten ?? 0) == 1 ? e.d.projekte?.frageProjekt : nil
        Group {
            switch familie {
            case .accessoryCircular:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        if w.gross.isEmpty {
                            Image(systemName: w.symbol).font(.system(size: 19, weight: .semibold))
                        } else {
                            if let info { ProjektIcon(info: info, groesse: 11) }
                            else { Image(systemName: w.symbol).font(.system(size: 10, weight: .bold)).frame(height: 11) }
                            Text(w.gross).font(.system(size: w.gross.count > 3 ? 13 : 14, weight: .bold))
                                .minimumScaleFactor(0.6).lineLimit(1).frame(height: 16)
                        }
                        KompaktStand(stand: e.d.stand)
                    }
                    .padding(.horizontal, 3)
                }
                .widgetLabel(w.text)
            case .accessoryInline:
                if let buchstabe = info?.buchstabe { Text(e.d.mitStand(buchstabe + " · " + w.text)) }
                else { Label(e.d.mitStand(w.text), systemImage: w.symbol) }
            case .accessoryRectangular:
                HStack(spacing: 8) {
                    VStack(spacing: 2) {
                        if let info { ProjektIcon(info: info, groesse: 24) }
                        else { Image(systemName: w.symbol).font(.system(size: 20, weight: .bold)).frame(width: 26) }
                        KompaktStand(stand: e.d.stand)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if !w.gross.isEmpty && e.k.wert != .konto { Text(w.gross).font(.system(size: 18, weight: .bold)) }
                        Text(w.text).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    }
                    Spacer(minLength: 0)
                }
            default:
                VStack(alignment: .leading, spacing: 2) {
                    if let info { ProjektIcon(info: info, groesse: 24) }
                    else { Image(systemName: w.symbol).font(.system(size: 22, weight: .bold)).foregroundStyle(farben.blau(e.d)) }
                    Spacer(minLength: 0)
                    if !w.gross.isEmpty && e.k.wert != .konto { Text(w.gross).font(.system(size: 30, weight: .bold)).lineLimit(1).minimumScaleFactor(0.5) }
                    Text(w.text).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.leise).lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        .privacySensitive(e.k.wert == .konto)
        .widgetURL(URL(string: "hubai://" + w.link))
        .hubaiHintergrund(e.d)
    }
}

struct KurzWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "kurz", intent: KurzKonfig.self, provider: DatenProvider<KurzKonfig>()) { e in KurzAnsicht(e: e) }
            .configurationDisplayName("Kurz-Info")
            .description("Ein Wert deiner Wahl: Termin, Aufgaben, Einkauf, Heizung, Mitteilungen, Rückfragen, Entscheidungen oder der Hubai-Knopf.")
            .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .systemSmall])
    }
}

// MARK: Alle zusammen

// (ein Bündel nimmt höchstens 10, darum zwei Teile)
struct WidgetTeil: WidgetBundle {
    var body: some Widget {
        KnopfWidget()
        KalenderWidget()
        AufgabenWidget()
        ZuhauseWidget()
        EinkaufWidget()
        KontoWidget()
        LageWidget()
        FragenWidget()
        KurzWidget()
    }
}
struct SchalterTeil: WidgetBundle {
    var body: some Widget {
        SprechenControl()
        OeffnenControl()
        GeraetControl()
    }
}
@main
struct HubaiWidgets: WidgetBundle {
    var body: some Widget {
        WidgetTeil().body
        SchalterTeil().body
    }
}
