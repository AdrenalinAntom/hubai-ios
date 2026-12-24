// Rückfragen von Hubai direkt auf dem Home-Bildschirm beantworten (Bauauftrag 8fcd898e4e).
// Knöpfe nur, wenn die Frage samt Zusammenhang und allen Antworten vollständig ins Widget passt und hubai sie dafür
// freigegeben hat. Alles andere öffnet das Gespräch. Auf dem gesperrten iPhone verdeckt iOS den Inhalt (.privacySensitive).
import WidgetKit
import SwiftUI
import AppIntents

struct FragenEintrag: TimelineEntry {
    let date: Date
    let d: WDaten
    var ruhe: FrageErgebnis? = nil      // gerade geantwortet: nur die Rückmeldung, keine Knöpfe
    var notiz: FrageErgebnis? = nil     // letzte Antwort noch offen, gehört zu genau dieser Frage
}

struct FragenProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FragenEintrag { FragenEintrag(date: Date(), d: .beispiel) }

    func snapshot(for configuration: FragenKonfig, in context: Context) async -> FragenEintrag {
        if context.isPreview { return placeholder(in: context) }
        let vorher = Date(), m = FragenMeldung.lesen(vorher), d = await Hubai.laden()
        return FragenEintrag(date: Date(), d: d, ruhe: m.flatMap { $0.frisch(vorher) ? $0.stand : nil }, notiz: Self.notiz(m, d))
    }

    /// Nur über derselben Frage. Ist sie nicht mehr offen, kam die Antwort an und es gibt nichts mehr zu melden.
    private static func notiz(_ m: FragenMeldung?, _ d: WDaten) -> FrageErgebnis? {
        guard let m, let danach = m.danach else { return nil }
        return d.fragen == nil || d.fragen?.liste?.first?.k == m.k ? danach : nil
    }

    func timeline(for configuration: FragenKonfig, in context: Context) async -> Timeline<FragenEintrag> {
        // Vor dem Abruf nachsehen: Er kann länger dauern als die Rückmeldung stehen soll.
        let vorher = Date(), m = FragenMeldung.lesen(vorher), frisch = m?.frisch(vorher) == true
        let d = await Hubai.laden()
        let jetzt = Date(), bald = jetzt.addingTimeInterval(900)
        let leer = WDaten(neues_aussehen: d.neues_aussehen, alt: true)
        guard let stand = d.stand, WidgetSchutz.gueltig(stand, jetzt: jetzt) else {
            // Ohne Verbindung sagt das Widget trotzdem, was aus der Antwort wurde. Dafür braucht es keine Daten von hubai.
            let ohne = WDaten(neues_aussehen: d.neues_aussehen), rest = FragenEintrag(date: jetzt, d: d.gesperrt == true ? d : leer)
            guard let m, vorher.timeIntervalSince(m.zeit) < 900 else { return Timeline(entries: [rest], policy: .after(bald)) }
            let danach = m.danach
            if frisch, danach == nil || m.stand == .unterwegs {
                let bis = m.ruheBis(jetzt), dann = danach == nil ? FragenEintrag(date: bis, d: rest.d) : FragenEintrag(date: bis, d: ohne, ruhe: danach)
                return Timeline(entries: [FragenEintrag(date: jetzt, d: ohne, ruhe: m.stand), dann], policy: .after(bald))
            }
            return Timeline(entries: [danach == nil ? rest : FragenEintrag(date: jetzt, d: ohne, ruhe: danach)], policy: .after(bald))
        }
        var l: [FragenEintrag] = []
        if let m, frisch {
            l.append(FragenEintrag(date: jetzt, d: d, ruhe: m.stand))
            l.append(FragenEintrag(date: m.ruheBis(jetzt), d: d, notiz: Self.notiz(m, d)))
        } else {
            l.append(FragenEintrag(date: jetzt, d: d, notiz: Self.notiz(m, d)))
        }
        let ende = stand.addingTimeInterval(3600)
        l.append(FragenEintrag(date: ende, d: leer))
        return Timeline(entries: l, policy: .after(min(ende, bald)))
    }
}

struct FragenAnsicht: View {
    let e: FragenEintrag
    fileprivate var farben = WidgetFarben()
    @Environment(\.widgetFamily) var familie

    private var liste: [WFrage] { e.d.fragen?.liste ?? [] }
    private var anzahl: Int { max(e.d.fragen?.anzahl ?? 0, liste.count) }
    private var klein: Bool { familie == .systemSmall }
    // Die Uhrzeit des Stands steht im Kopf. Unten rechts läge sie auf einem Knopf.
    private var ohneKapsel: WDaten { var d = e.d; d.zeit = nil; return d }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Kopf(symbol: "questionmark.bubble.fill", titel: klein ? "Hubai" : "Hubai fragt", farbe: farben.warm(e.d), rechts: rechts)
            if let r = e.ruhe { rueckmeldung(r) }
            else {
                if let n = e.notiz { Text(n.titel).font(.system(size: 11, weight: .semibold)).foregroundStyle(farben.warm(e.d)).lineLimit(1) }
                if let f = liste.first {
                    // Von oben nach unten: das Erste, das ganz hineinpasst. Gekürztes hat nie Antwortknöpfe.
                    ViewThatFits(in: .vertical) {
                        if let a = f.antwortbar, nebeneinander(a) { mitKnoepfen(f, a, HStackLayout(spacing: 6)) }
                        if let a = f.antwortbar { mitKnoepfen(f, a, VStackLayout(spacing: 5)) }
                        nurOeffnen(f)
                    }
                } else {
                    Leer(text: e.d.fragen == nil ? "Gerade nicht verfügbar" : "Keine Frage offen")
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(e.ruhe == nil ? liste.first?.ziel ?? URL(string: "hubai://fragen") : URL(string: "hubai://fragen"))
        .hubaiHintergrund(ohneKapsel)
    }

    private var rechts: String {
        let uhr = e.d.stand.map { Zeit.uhr.string(from: $0) } ?? ""
        let n = e.ruhe == nil && anzahl > 1 ? "1 von \(anzahl)" : ""
        return klein ? n : [n, uhr].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func rueckmeldung(_ r: FrageErgebnis) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Label(r.titel, systemImage: r == .gesendet ? "checkmark.circle.fill" : r == .unterwegs ? "paperplane.fill" : "exclamationmark.circle.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(r == .gesendet ? farben.mint(e.d) : Color.primary)
            if r == .gesendet, anzahl > 0 {
                Text(anzahl == 1 ? "Noch eine Frage offen" : "Noch \(anzahl) Fragen offen").font(.system(size: 12)).foregroundStyle(Color.leise)
            }
            if r != .gesendet, r != .unterwegs {
                Text("Tippen und in Hubai nachsehen").font(.system(size: 12)).foregroundStyle(Color.leise).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func herkunft(_ f: WFrage) -> some View {
        Text(f.von ?? "").font(.system(size: 11)).foregroundStyle(Color.leise).lineLimit(1)
    }

    // Nur wenn kein Wort im schmalen Knopf zerbricht
    private func nebeneinander(_ a: Frage) -> Bool {
        let n = a.optionen.count + (a.frei && !klein ? 1 : 0)
        let wort = a.optionen.flatMap { $0.split(separator: " ") }.map(\.count).max() ?? 0
        return n <= (klein ? 2 : 3) && wort <= (klein ? 8 : n < 3 ? 18 : 11)
    }

    private func mitKnoepfen<L: Layout>(_ f: WFrage, _ a: Frage, _ anordnung: L) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if !klein { herkunft(f) }
            Text(a.text).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            if !a.dazu.isEmpty { Text(a.dazu).font(.system(size: 12)).foregroundStyle(Color.leise).fixedSize(horizontal: false, vertical: true) }
            anordnung {
                ForEach(a.optionen.indices, id: \.self) { i in
                    Button(intent: FrageAntwortIntent(a, i)) { knopf(a.optionen[i]) }.buttonStyle(.plain)
                }
                if a.frei && !klein {
                    Link(destination: f.ziel) { knopf("Eigene …", leise: true) }
                }
            }
        }
        // Zeigt sofort nach dem Tipp, dass gesendet wird. Vorher ändert sich im Widget sonst nichts.
        .invalidatableContent()
    }

    private func knopf(_ t: String, leise: Bool = false) -> some View {
        Text(t).font(.system(size: 13, weight: .semibold)).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(leise ? Color.leise : Color.primary)
            .padding(.horizontal, 6).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 32)
            .background(RoundedRectangle(cornerRadius: 11).fill(leise ? Color.karte : farben.blau(e.d).opacity(0.28)))
            .contentShape(Rectangle())
    }

    private func nurOeffnen(_ f: WFrage) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            herkunft(f)
            Text(f.frage).font(.system(size: 14, weight: .semibold)).lineLimit(klein ? 4 : 3)
            Text("Tippen und in Hubai antworten").font(.system(size: 11)).foregroundStyle(Color.leise).lineLimit(1)
        }
    }
}

struct FragenWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "fragen", intent: FragenKonfig.self, provider: FragenProvider()) { e in FragenAnsicht(e: e) }
            .configurationDisplayName("Rückfragen")
            .description("Fragen von Hubai direkt hier beantworten.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
