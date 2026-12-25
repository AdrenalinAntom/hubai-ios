import SwiftUI

/// Eine Ja-Karte im Chat: Hubai möchte etwas tun, das Antonius' Ja braucht.
struct ChatFreigabe: Identifiable, Equatable {
    /// Bezeichnung und Wert, so wie hubai sie liefert (Unsichtbares ist dort schon sichtbar gemacht)
    struct Angabe: Equatable {
        let name: String
        let wert: String

        /// Sehr lange Werte in Stücken: Ein einzelner, viele Bildschirme hoher Text kann leer bleiben.
        func stuecke(_ laenge: Int = 2000) -> [String] {
            guard wert.count > laenge else { return [wert] }
            var l: [String] = [], zeilen: [Substring] = [], n = 0
            func ab() {
                if !zeilen.isEmpty { l.append(zeilen.joined(separator: "\n")) }
                zeilen = []; n = 0
            }
            for zeile in wert.split(separator: "\n", omittingEmptySubsequences: false) {
                var rest = zeile
                while rest.count > laenge { ab(); l.append(String(rest.prefix(laenge))); rest = rest.dropFirst(laenge) }
                if n + rest.count > laenge { ab() }
                zeilen.append(rest); n += rest.count + 1
            }
            ab()
            return l
        }
    }

    /// Was bei einem Ja passiert, in einem einfachen Satz. hubai liest es aus dem Auftrag selbst, nicht aus dem genannten Grund.
    struct Satz: Equatable {
        enum Art: String { case ok, info, achtung, unklar }
        let art: Art
        let text: String

        var symbol: String {
            switch art {
            case .ok: return "checkmark.circle"
            case .info: return "info.circle"
            case .achtung: return "exclamationmark.triangle"
            case .unklar: return "questionmark.circle"
            }
        }
        /// Was sonst nur das Symbol sagt
        var gesprochen: String { art == .achtung ? "Achtung: " + text : art == .unklar ? "Nicht sicher: " + text : text }
    }

    let id: String
    let aufgabe: String
    let status: String      // wartet | ja (läuft) | erledigt | nein | fehler | abgelaufen
    let braucht: String     // "entsperren" = Ja mit Face ID, "iphone" = von einem anderen Gerät gefragt, sonst leer
    let von: String
    let satz: String        // „Hubai möchte 912,50 € an … überweisen“
    let warum: String
    let erklaert: [Satz]
    let angaben: [Angabe]   // steht immer offen da
    let technik: [Angabe]   // Befehle, Kennungen und Ähnliches, zugeklappt unter „Technische Details“
    let gekuerzt: Bool      // hubai hat dort einen langen Wert ersetzt, ganz steht er unter „Alles lesen“
    let technikGekuerzt: Bool
    let gut: Bool
    let unterbrochen: Bool
    let einzelheiten: String

    init(_ j: [String: Any]) {
        func text(_ k: String) -> String { j[k] as? String ?? "" }
        id = text("id"); aufgabe = text("aufgabe"); status = text("status"); braucht = text("braucht")
        von = text("von"); warum = text("warum"); einzelheiten = text("einzelheiten")
        let sache = text("sache")
        satz = !text("wunsch").isEmpty ? text("wunsch") : sache.isEmpty ? "Hubai möchte „\(aufgabe)“ ausführen"
            : aufgabe == "schutz-oeffnen" ? sache : "\(sache) (\(aufgabe))"
        gut = j["gut"] as? Bool ?? (status != "fehler")
        unterbrochen = j["unterbrochen"] as? Bool ?? false
        let genannt = Self.zeilen(j["angaben"])
        var zeilen = genannt ?? Self.rohe(j["args"], grund: text("grund"))
        // Langer Befehl: statt „[4389 Zeichen]“, wie lang er ist und wie er anfängt
        let laenge = aufgabe == "befehl" ? j["laenge"] as? Int ?? 0 : 0
        if laenge > 0, let i = zeilen.firstIndex(where: { $0.name == "Befehl" }) {
            zeilen[i] = Angabe(name: "Befehl mit \(laenge) Zeichen, er beginnt mit", wert: text("kopf"))
        }
        // Fehlt etwas davon, ist hubai älter: Dann steht wie bisher alles offen da.
        let saetze = Self.saetze(j["erklaert"]), stellen: Set<Int> = saetze == nil || genannt == nil ? [] : Set(j["technik"] as? [Int] ?? [])
        func kurz(_ l: [Angabe]) -> Bool { l.contains { $0.wert.range(of: "(?m)^\\[\\d+ Zeichen\\]$", options: .regularExpression) != nil } }
        let offen = zeilen.enumerated().filter { !stellen.contains($0.offset) }.map(\.element)
        let tief = zeilen.enumerated().filter { stellen.contains($0.offset) }.map(\.element)
        erklaert = saetze ?? []; angaben = offen; technik = tief
        gekuerzt = kurz(offen) || (laenge > 0 && tief.isEmpty)
        technikGekuerzt = kurz(tief) || (laenge > 0 && !tief.isEmpty)
    }

    /// Eine unbekannte Art gilt als unklar, nie als harmlos.
    static func saetze(_ roh: Any?) -> [Satz]? {
        guard let l = roh as? [[String: Any]] else { return nil }
        return l.compactMap { s in
            guard let text = s["text"] as? String, !text.isEmpty else { return nil }
            return Satz(art: Satz.Art(rawValue: s["art"] as? String ?? "") ?? .unklar, text: text)
        }
    }

    static func zeilen(_ roh: Any?) -> [Angabe]? {
        guard let l = roh as? [[String]], l.allSatisfy({ $0.count == 2 }) else { return nil }
        return l.map { Angabe(name: $0[0], wert: $0[1]) }
    }

    /// Ein älterer Stand von hubai liefert nur die Rohdaten. Auch dann steht jede Angabe da.
    private static func rohe(_ args: Any?, grund: String) -> [Angabe] {
        var l = grund.isEmpty ? [] : [Angabe(name: "Grund", wert: grund)]
        for (k, v) in (args as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) where k != "grund" {
            var wert = "\(v)"
            if JSONSerialization.isValidJSONObject(v), let d = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys, .withoutEscapingSlashes]) {
                wert = String(decoding: d, as: UTF8.self)
            }
            l.append(Angabe(name: k, wert: wert))
        }
        return l
    }

    var wartet: Bool { status == "wartet" }
    /// Hier ändert sich gleich etwas, also schneller nachsehen
    var offen: Bool { wartet || status == "ja" }
    /// Was geklappt hat oder abgelehnt ist, braucht keine Karte mehr. Was schiefging oder verfallen ist, bleibt zu lesen.
    var zeigen: Bool { offen || status == "abgelaufen" || unterbrochen || !gut }
}

struct FreigabeKarte: View {
    let f: ChatFreigabe
    let stil: ChatStil
    let unterwegs: Bool
    let meldung: String?
    let antworten: (Bool) -> Void
    @State private var ganz = false
    @State private var technikAuf = false
    @Environment(\.dynamicTypeSize) private var schrift

    private var kopf: String {
        guard f.wartet else { return "Freigabe" }
        switch f.braucht {
        case "entsperren": return "Mit Face ID bestätigen"
        case "iphone": return f.von.isEmpty ? "Von einem anderen Gerät" : "Gefragt von " + f.von
        default: return "Braucht dein Okay"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label(kopf, systemImage: "checkmark.shield").font(.caption.weight(.semibold)).foregroundColor(stil.leise)
                Text(verbatim: f.satz).font(.subheadline.weight(.semibold)).foregroundColor(stil.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            if f.wartet {
                if !f.erklaert.isEmpty { saetze }
                if !f.angaben.isEmpty { AngabenListe(angaben: f.angaben, rand: stil.rand, text: stil.text, leise: stil.leise) }
                if f.gekuerzt { ganzLesen }
                if !f.technik.isEmpty { technik }
                if !f.warum.isEmpty {
                    Text(verbatim: "Warum ein Ja: " + f.warum).font(.footnote).foregroundColor(stil.leise)
                        .fixedSize(horizontal: false, vertical: true)
                }
                knoepfe
                if let meldung {
                    Label(meldung, systemImage: "exclamationmark.triangle").font(.footnote).foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else { ergebnis }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(stil.fl))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
        .sheet(isPresented: $ganz) { FreigabeGanz(id: f.id, satz: f.satz) }
    }

    /// Vollständig und in seinen Worten, direkt unter dem Wunsch
    private var saetze: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(f.erklaert.enumerated()), id: \.offset) { _, s in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Image(systemName: s.symbol).font(.subheadline.weight(.semibold)).foregroundColor(farbe(s.art))
                    Text(verbatim: s.text).font(.subheadline).foregroundColor(stil.text).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: s.gesprochen))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func farbe(_ art: ChatFreigabe.Satz.Art) -> Color {
        switch art {
        case .ok: return .green
        case .info: return stil.leise
        case .achtung, .unklar: return stil.marke(.frage).flaeche
        }
    }

    /// Befehle und Kennungen: zugeklappt, aber vor dem Ja ganz zu lesen
    private var technik: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(stil.wenigBewegung ? nil : .easeOut(duration: 0.2)) { technikAuf.toggle() } } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).rotationEffect(.degrees(technikAuf ? 90 : 0))
                    Text("Technische Details").font(.subheadline)
                }
                .foregroundColor(stil.leise)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
            .accessibilityValue(technikAuf ? "ausgeklappt" : "eingeklappt")
            if technikAuf {
                AngabenListe(angaben: f.technik, rand: stil.rand, text: stil.text, leise: stil.leise)
                if f.technikGekuerzt { ganzLesen }
            }
        }
        .padding(.vertical, -6)
    }

    private var ganzLesen: some View {
        Button { ganz = true } label: {
            Label(f.aufgabe == "befehl" ? "Ganzen Befehl lesen" : "Alles lesen", systemImage: "doc.text.magnifyingglass")
                .font(.subheadline.weight(.medium)).foregroundColor(stil.akzent)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        .padding(.vertical, -6)
    }

    private var knoepfe: some View {
        let reihe = schrift.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 9))
        return reihe {
            knopf("Nein", haupt: false) { antworten(false) }
            knopf(f.braucht == "entsperren" ? "Ja, mit Face ID" : "Ja", haupt: true) { antworten(true) }
        }
        .disabled(unterwegs)
    }

    private func knopf(_ t: String, haupt: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Text(t).font(.subheadline.weight(.semibold)).foregroundColor(haupt ? stil.aufSende : stil.text)
                .multilineTextAlignment(.center)
                .padding(.vertical, 11).padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(haupt ? stil.sendefarbe : stil.fl2))
                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
    }

    @ViewBuilder private var ergebnis: some View {
        let s = stand
        VStack(alignment: .leading, spacing: 4) {
            Label(s.titel, systemImage: s.symbol).font(.subheadline.weight(.medium)).foregroundColor(s.farbe)
            if !s.dazu.isEmpty {
                Text(verbatim: s.dazu).font(.footnote).foregroundColor(stil.leise).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var stand: (titel: String, symbol: String, farbe: Color, dazu: String) {
        if f.status == "abgelaufen" { return ("Abgelaufen", "clock", stil.leise, "Es ist nichts passiert. Wenn du es noch willst, schreib es Hubai noch einmal.") }
        if f.unterbrochen { return ("Unterbrochen, bitte nachsehen", "exclamationmark.triangle", .red, f.einzelheiten) }
        if f.status == "ja" { return ("Wird gerade ausgeführt …", "hourglass", stil.leise, "") }
        return ("Hat nicht geklappt", "xmark.circle", .red, f.einzelheiten)
    }
}

/// Bezeichnung oben, der Wert darunter mit eigenem Rand. So sieht ein Wert mit Umbruch („Miete⏎Betrag: 5 €“) nie wie eine zweite Angabe aus.
private struct AngabenListe: View {
    let angaben: [ChatFreigabe.Angabe]
    let rand: Color
    let text: Color
    let leise: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(angaben.enumerated()), id: \.offset) { _, a in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: a.name).font(.caption).foregroundColor(leise)
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(a.stuecke().enumerated()), id: \.offset) { _, t in Text(verbatim: t.isEmpty ? " " : t) }
                    }
                        .font(.subheadline).foregroundColor(text)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) { Rectangle().fill(rand).frame(width: 2) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Alles im Wortlaut, bevor er Ja sagt. Die Karte zeigt von sehr langen Werten nur die Länge.
private struct FreigabeGanz: View {
    let id: String
    let satz: String
    @State private var angaben: [ChatFreigabe.Angabe]?
    @State private var fehler: String?
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(verbatim: satz).font(.headline).fixedSize(horizontal: false, vertical: true)
                    if let angaben {
                        AngabenListe(angaben: angaben, rand: Color(uiColor: .separator), text: .primary, leise: .secondary).textSelection(.enabled)
                    } else if let fehler {
                        Text(verbatim: fehler).foregroundColor(.red)
                        Button("Nochmal") { Task { await laden() } }.frame(minHeight: 44)
                    } else {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Alle Angaben")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } }
            }
        }
        .task { await laden() }
    }

    private func laden() async {
        fehler = nil
        do {
            let j = try await HubaiAPI.post("freigabe-inhalt", ["id": id])
            guard let l = ChatFreigabe.zeilen(j["angaben"]) else { fehler = "Die Angaben kamen nicht an."; return }
            angaben = l
        } catch { if !Task.isCancelled { fehler = error.localizedDescription } }
    }
}
