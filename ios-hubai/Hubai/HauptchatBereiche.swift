import SwiftUI
import UIKit

// Der Hauptchat zeigt auf einen Blick, wer sich meldet (Antonius 30.12.: „mit einem Blick … ohne den ganzen Namen“, gewählt: ganze Nachricht getönt).
// Farbe = Bereich, Zeichen = Thread, Ecke = Stand. Alles kommt fertig von hubai (hauptchat.mjs), die App zählt und deutet nichts selbst.

// MARK: - Daten

/// Der eine Stand in der Ecke, die Reihenfolge legt hubai fest. „neu“ ist eine ungesehene Antwort, „fertig“ nur ein fertiger Auftrag. Unbekanntes bleibt ohne Ecke statt falsch.
enum FadenStand: String, Equatable {
    case frage, stopp, laeuft, pruefung, neu, fertig
    var wort: String {
        switch self {
        case .frage: return "fragt dich"
        case .stopp: return "gestoppt"
        case .laeuft: return "arbeitet"
        case .pruefung: return "wird geprüft"
        case .neu: return "neues Ergebnis"
        case .fertig: return "fertig"
        }
    }
}

/// Ein Thread, der im Hauptchat spricht oder in der Leiste steht
struct FadenBild: Equatable, Identifiable {
    let id: String
    let titel: String
    let zeichen: Zeichen?
    let stand: FadenStand?
    let pid: String?        // nur wenn er in einem Bereich liegt
    let bereich: String?
    let neu: Bool

    init?(_ roh: Any?, id: String?, wege: [String: Path], pid: String? = nil, bereich: String? = nil) {
        guard let d = roh as? [String: Any], let id, !id.isEmpty, let titel = d["titel"] as? String, !titel.isEmpty else { return nil }
        self.id = id
        self.titel = titel
        zeichen = Zeichen(d["zeichen"], wege: wege)
        stand = (d["stand"] as? String).flatMap(FadenStand.init(rawValue:))
        self.pid = d["pid"] as? String ?? pid
        self.bereich = d["bereich"] as? String ?? bereich
        neu = d["neu"] as? Bool ?? false
    }

    /// Gehört in die Leiste: Er braucht etwas, arbeitet, oder sein Ergebnis ist noch ungesehen.
    var wach: Bool { stand != nil && (stand != .fertig || neu) }
    /// Ziel wie überall in der App. Eigene Threads liegen im geöffneten Projekt.
    func ort(in projekt: String) -> String { "projekt:\(pid ?? projekt)/\(id)" }
    var ansage: String { [titel, bereich, stand?.wort].compactMap { $0 }.joined(separator: ", ") }
}

struct BereichBild: Equatable, Identifiable {
    let id: String
    let name: String
    let zeichen: Zeichen
    let stand: FadenStand?
    let selbst: Bool        // der Koordinator des Bereichs fragt, nicht nur ein Thread darin
    let threads: [FadenBild]

    init?(_ d: [String: Any], wege: [String: Path]) {
        guard let id = d["pid"] as? String, !id.isEmpty, let name = d["name"] as? String, !name.isEmpty,
              let zeichen = Zeichen(d["zeichen"], wege: wege) else { return nil }
        self.id = id
        self.name = name
        self.zeichen = zeichen
        stand = (d["stand"] as? String).flatMap(FadenStand.init(rawValue:))
        selbst = d["selbst"] as? Bool ?? false
        threads = (d["threads"] as? [[String: Any]] ?? []).compactMap { FadenBild($0, id: $0["tid"] as? String, wege: wege, pid: id, bereich: name) }
    }

    /// In der Leiste. Den ganzen Namen sagt VoiceOver, und er steht im Blatt.
    var kurz: String { name.count > 24 ? name.prefix(23).trimmingCharacters(in: .whitespaces) + "…" : name }
    /// So viele Bilder wie Platz ist. Eine offene Frage versteckt sich nie hinter „+2“, hubai schickt Fragen zuerst.
    func gezeigt(_ platz: Int) -> (bilder: [FadenBild], rest: Int) {
        let l = threads.filter(\.wach), fragen = l.filter { $0.stand == .frage }.count
        let n = min(l.count, max(platz, min(fragen, 3)))
        return (Array(l.prefix(n)), l.count - n)
    }
    var ansage: String {
        let l = threads.filter(\.wach)
        let eigen = selbst ? FadenStand.frage : l.isEmpty ? stand : nil
        return name + (eigen.map { ", " + $0.wort } ?? "") + (l.isEmpty ? "" : ": " + l.map { $0.titel + " " + ($0.stand?.wort ?? "") }.joined(separator: ", "))
    }
}

struct HauptchatBild: Equatable {
    let absender: [String: FadenBild]   // nach „Projekt/Thread“, genau das steht als vonThread an der Nachricht. Eine Kennung allein kann es doppelt geben
    let bereiche: [BereichBild]
    static let leer = HauptchatBild([:], wege: [:])

    /// j: die Antwort „chat“. Fehlt etwas oder kennt hubai es noch nicht, bleibt der Chat wie bisher.
    init(_ j: [String: Any], wege: [String: Path]) {
        var a: [String: FadenBild] = [:]
        for (ort, roh) in j["absender"] as? [String: Any] ?? [:] { a[ort] = FadenBild(roh, id: (roh as? [String: Any])?["tid"] as? String, wege: wege) }
        absender = a
        bereiche = (j["bereiche"] as? [[String: Any]] ?? []).compactMap { BereichBild($0, wege: wege) }
    }

    /// Wer in welcher Nachricht spricht. Hintereinander vom selben Thread steht sein Kopf nur einmal, wie bei WhatsApp.
    /// Den Stand trägt nur seine neueste Nachricht, an alten Ergebnissen stünde sonst etwas Falsches.
    func koepfe(_ nachrichten: [(id: String, faden: String?)]) -> [String: NachrichtKopf] {
        var aus: [String: NachrichtKopf] = [:], dran = Set<String>(), stelle = nachrichten.count - 1
        while stelle >= 0 {
            guard let von = nachrichten[stelle].faden, let f = absender[von] else { stelle -= 1; continue }
            var erste = stelle
            while erste > 0, nachrichten[erste - 1].faden == von { erste -= 1 }
            let neueste = dran.insert(von).inserted
            for i in erste...stelle { aus[nachrichten[i].id] = NachrichtKopf(faden: f, zeigen: i == erste, stand: i == erste && neueste ? f.stand : nil) }
            stelle = erste - 1
        }
        return aus
    }
}

/// Wie weit ein Thread ist. Die Karte steht dort, wo er gestartet wurde, und ändert sich an Ort und Stelle (Antonius 30.12.: „wie weit was ist und welche Punkte abgearbeitet werden“).
struct FortschrittBild: Equatable, Identifiable {
    let id: String          // „Projekt/Thread“
    let faden: FadenBild
    let fertig: Int
    let alle: Int
    let jetzt: String?
    let bei: String?        // unter dieser Nachricht, sonst am Ende

    init?(_ d: [String: Any], wege: [String: Path]) {
        guard let ort = d["ort"] as? String, !ort.isEmpty, let f = FadenBild(d, id: d["tid"] as? String, wege: wege),
              let alle = d["alle"] as? Int, alle > 0, let fertig = d["fertig"] as? Int, (0...alle).contains(fertig) else { return nil }
        id = ort
        faden = f
        self.fertig = fertig
        self.alle = alle
        jetzt = f.stand == .fertig ? nil : (d["jetzt"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        bei = d["bei"] as? String
    }
    /// nil: Dieser Server kennt es noch nicht, konnte gerade nicht nachsehen oder es ist nichts anders. Dann bleibt, was da steht.
    static func liste(_ j: [String: Any]) -> [FortschrittBild]? {
        guard let l = j["fortschritte"] as? [[String: Any]] else { return nil }
        let wege = Zeichen.wege(j["fortschritt_pfade"])
        var da = Set<String>()
        return l.compactMap { FortschrittBild($0, wege: wege) }.filter { da.insert($0.id).inserted }
    }

    var zahl: String { "\(fertig) von \(alle)" }
    var wo: String? { faden.stand == .fertig ? "fertig" : faden.bereich ?? ([.frage, .stopp, .pruefung].contains(faden.stand) ? faden.stand?.wort : nil) }
    var ansage: String { [faden.titel, faden.bereich, zahl + " erledigt", faden.stand?.wort, jetzt.map { "gerade: " + $0 }].compactMap { $0 }.joined(separator: ", ") }
}

/// Ein Punkt der Checkliste, geholt erst beim Aufklappen
struct FortschrittPunkt: Equatable {
    enum Art: String { case fertig, laeuft, offen }
    let text: String
    let art: Art
    static func liste(_ roh: Any?) -> [FortschrittPunkt] {
        (roh as? [[String: Any]] ?? []).compactMap { d in
            guard let t = d["text"] as? String, !t.isEmpty else { return nil }
            return FortschrittPunkt(text: t, art: Art(rawValue: d["stand"] as? String ?? "") ?? .offen)
        }
    }
    var ansage: String { (art == .fertig ? "Erledigt: " : art == .laeuft ? "Gerade: " : "Offen: ") + text }
}

/// Wohin ein Tipp im Blatt führt. von: der Thread als „Projekt/Thread“ wie an der Nachricht, ohne ihn ist es der Bereich selbst.
struct BereichZiel: Equatable {
    let ort: String
    let titel: String
    let von: String?
}

struct NachrichtKopf: Equatable {
    let faden: FadenBild
    let zeigen: Bool        // sonst nur die Tönung, der Kopf steht schon darüber
    let stand: FadenStand?
}

// MARK: - Farben

extension Zeichen {
    func ton(_ stil: ChatStil) -> Color { Color(uiColor: Grund.ui(stil.hell ? hell : dunkel) ?? .gray) }
}

private extension Color {
    /// Zwei deckende Farben gemischt, damit Schrift in der Bereichsfarbe auf der Tönung lesbar bleibt
    func gemischt(mit andere: Color, _ anteil: CGFloat) -> Color {
        var a = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), d: CGFloat(0)), b = a
        guard UIColor(self).getRed(&a.r, green: &a.g, blue: &a.b, alpha: &a.d), UIColor(andere).getRed(&b.r, green: &b.g, blue: &b.b, alpha: &b.d) else { return self }
        func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * anteil }
        return Color(red: Double(m(a.r, b.r)), green: Double(m(a.g, b.g)), blue: Double(m(a.b, b.b)))
    }
}

extension ChatStil {
    /// Fläche einer Nachricht aus einem Thread: ein Hauch seiner Farbe
    func getoent(_ z: Zeichen?) -> Color { z.map { fl.gemischt(mit: $0.ton(self), 0.11) } ?? fl }
    /// Leise Schrift braucht auf der Tönung etwas mehr Kraft
    fileprivate var leiseAufTon: Color { leise.gemischt(mit: text, 0.25) }
    fileprivate func leistenFlaeche(_ z: Zeichen) -> Color { bg.gemischt(mit: z.ton(self), hell ? 0.13 : 0.20) }
    fileprivate func schrift(_ z: Zeichen?) -> Color { z.map { $0.ton(self).gemischt(mit: text, 0.18) } ?? text }
}

// MARK: - Bausteine

/// Zeichen mit Stand in der Ecke. voll: der Bereich selbst, weißes Zeichen auf seiner Farbe.
struct FadenSymbol: View {
    let zeichen: Zeichen?
    let stand: FadenStand?
    let stil: ChatStil
    let grund: Color
    var groesse: CGFloat = 32
    var voll = false

    var body: some View {
        ZStack {
            Circle().fill(voll ? zeichen?.ton(stil) ?? stil.leise : stil.fl)
            if let zeichen {
                if voll { ZeichenBild(zeichen: Zeichen(id: zeichen.id, weg: zeichen.weg, hell: "#FFFFFF", dunkel: "#1A1A1A"), hell: stil.hell, groesse: groesse * 17 / 32) }
                else { ZeichenBild(zeichen: zeichen, hell: stil.hell, groesse: groesse * 18 / 32) }
            }
        }
        .frame(width: groesse, height: groesse)
        .overlay(alignment: .bottomTrailing) {
            if let stand { StandEcke(stand: stand, stil: stil, grund: grund, groesse: max(14, groesse / 2)).offset(x: 4, y: 4) }
        }
        .accessibilityHidden(true)   // Name und Stand sagt die Zeile, zu der es gehört
    }
}

/// Immer Farbe und Form zusammen, nie nur Farbe.
private struct StandEcke: View {
    let stand: FadenStand
    let stil: ChatStil
    let grund: Color
    let groesse: CGFloat

    var body: some View {
        Group {
            switch stand {
            case .laeuft: PulsKugel(groesse: groesse - 1, wenigBewegung: stil.wenigBewegung)
            case .frage: punkt("questionmark", stil.marke(.frage).flaeche, stil.marke(.frage).schrift)
            case .stopp: punkt("exclamationmark", farbe("#C93A35"), .white)
            case .pruefung: punkt("magnifyingglass", farbe("#5F6368"), .white)
            case .neu: Circle().fill(stil.marke(.neu).flaeche).overlay(Circle().fill(stil.marke(.neu).schrift).frame(width: groesse * 0.34, height: groesse * 0.34))
            case .fertig: punkt("checkmark", farbe("#2E8540"), .white)
            }
        }
        .frame(width: groesse, height: groesse)
        .background(Circle().fill(grund).padding(-2))
    }
    private func punkt(_ bild: String, _ flaeche: Color, _ schrift: Color) -> some View {
        Circle().fill(flaeche).overlay(Image(systemName: bild).font(.system(size: groesse * 0.56, weight: .heavy)).foregroundColor(schrift))
    }
    private func farbe(_ h: String) -> Color { Color(uiColor: Grund.ui(h) ?? .gray) }
}

extension View {
    /// Antwort eines Threads: Der Absender steht mit in derselben getönten Fläche.
    func antwortBlase<Kopf: View>(_ stil: ChatStil, ton: Zeichen?, @ViewBuilder kopf: () -> Kopf) -> some View {
        VStack(alignment: .leading, spacing: 6) { kopf(); self }.antwortBlase(stil, ton: ton)
    }
}

/// Kopf einer Nachricht aus einem Thread. Ein Tipp öffnet ihn.
struct AbsenderKopf: View {
    let kopf: NachrichtKopf
    let stil: ChatStil
    let oeffnen: () -> Void
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        let f = kopf.faden
        Button(action: oeffnen) {
            HStack(spacing: 11) {
                FadenSymbol(zeichen: f.zeichen, stand: kopf.stand, stil: stil, grund: stil.getoent(f.zeichen))
                if schrift.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { name(f, zeilen: 2); bereich(f) }
                } else {
                    name(f, zeilen: 1)
                    Spacer(minLength: 8)
                    bereich(f).layoutPriority(-1)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [f.titel, f.bereich, kopf.stand?.wort].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityHint("Öffnet den Thread")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, oeffnen)
    }
    private func name(_ f: FadenBild, zeilen: Int) -> some View {
        Text(verbatim: f.titel).font(.subheadline.weight(.semibold)).foregroundColor(stil.schrift(f.zeichen)).lineLimit(zeilen).truncationMode(.tail)
    }
    @ViewBuilder private func bereich(_ f: FadenBild) -> some View {
        if let b = f.bereich { Text(verbatim: b).font(.caption).foregroundColor(stil.leiseAufTon).lineLimit(1) }
    }
}

/// Wie weit ein Thread ist. Zugeklappt der laufende Punkt, ein Tipp zeigt alle.
struct FortschrittKarte: View {
    let bild: FortschrittBild
    let stil: ChatStil
    let auf: Bool
    let klappen: () -> Void
    let oeffnen: () -> Void
    @State private var punkte: [FortschrittPunkt]?
    @State private var hinweis: String?
    @Environment(\.dynamicTypeSize) private var schrift
    @Environment(\.accessibilityReduceMotion) private var ruhig

    private var ton: Color { bild.faden.zeichen?.ton(stil) ?? stil.leise }
    private var grund: Color { stil.getoent(bild.faden.zeichen) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: klappen) { kopf }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: bild.ansage))
                .accessibilityValue(auf ? "Aufgeklappt" : "Zugeklappt")
                .accessibilityHint(auf ? "Klappt die Punkte zu" : "Zeigt alle Punkte")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, klappen)
            if auf { inhalt }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(stil.form.fill(grund))
        // Jeder erledigte Schritt holt die offene Liste neu. Eine zugeklappte Karte lädt nichts.
        .task(id: auf ? "\(bild.fertig)/\(bild.alle)/\(bild.jetzt ?? "")" : nil) { if auf { await holen() } }
    }

    private var kopf: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 11) {
                FadenSymbol(zeichen: bild.faden.zeichen, stand: bild.faden.stand, stil: stil, grund: grund)
                if schrift.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) { name(zeilen: 2); stand }
                    Spacer(minLength: 0)
                } else {
                    name(zeilen: 1)
                    Spacer(minLength: 8)
                    stand
                }
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundColor(stil.leise).rotationEffect(.degrees(auf ? 180 : 0))
            }
            .frame(minHeight: 44)
            if !auf, let j = bild.jetzt { Text(verbatim: j).font(.body).foregroundColor(stil.text).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true) }
            balken
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 14)
        .contentShape(Rectangle())
    }
    private func name(zeilen: Int) -> some View {
        Text(verbatim: bild.faden.titel).font(.subheadline.weight(.semibold)).foregroundColor(stil.schrift(bild.faden.zeichen)).lineLimit(zeilen).truncationMode(.tail)
    }
    private var stand: some View {
        // Die Zahl steht immer ganz da. Ein langer Bereich wird gekürzt, bevor er dem Namen den Platz nimmt.
        HStack(spacing: 4) {
            Text(verbatim: bild.zahl).monospacedDigit().fixedSize()
            if let wo = bild.wo { Text(verbatim: "· " + wo).truncationMode(.tail) }
        }
        .font(.caption).foregroundColor(stil.leiseAufTon).lineLimit(1)
    }
    private var balken: some View {
        Capsule().fill(ton.opacity(0.2)).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { g in Capsule().fill(ton).frame(width: g.size.width * CGFloat(bild.fertig) / CGFloat(bild.alle)) }
            }
            .animation(ruhig || stil.wenigBewegung ? nil : .easeOut(duration: 0.4), value: bild.fertig)
    }

    private var inhalt: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let punkte { ForEach(Array(punkte.enumerated()), id: \.offset) { _, p in zeile(p) } }
            else { Text(verbatim: hinweis ?? "Lädt …").font(.subheadline).foregroundColor(stil.leiseAufTon).padding(.vertical, 7) }
            Button(action: oeffnen) {
                Text("Thread öffnen").font(.subheadline.weight(.semibold)).foregroundColor(stil.schrift(bild.faden.zeichen)).frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16).padding(.bottom, 6)
    }
    private func zeile(_ p: FortschrittPunkt) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 11) {
            Image(systemName: p.art == .fertig ? "checkmark.circle.fill" : p.art == .laeuft ? "circle.lefthalf.filled" : "circle.dotted").font(.body).foregroundColor(ton)
            Text(verbatim: p.text).font(p.art == .laeuft ? .body.weight(.semibold) : .body).strikethrough(p.art == .fertig)
                .foregroundColor(p.art == .fertig ? stil.leiseAufTon : stil.text).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: p.ansage))
    }

    /// Dieselbe Grenze wie für Name und Bild: Wird darin etwas privat, schickt hubai keine Punkte mehr.
    @MainActor private func holen() async {
        let teile = bild.id.split(separator: "/").map(String.init)
        guard teile.count == 2 else { return }
        var pause: UInt64 = 3   // Sekunden bis zum nächsten Versuch, jedes Mal doppelt, höchstens eine Minute
        while !Task.isCancelled {
            do {
                let j = try await HubaiAPI.post("thread", ["pid": teile[0], "tid": teile[1], "gesehen": false, "vorschau": true])
                guard !Task.isCancelled else { return }
                let privat = j["privat"] as? Bool == true
                punkte = privat ? nil : FortschrittPunkt.liste(j["checkliste"])
                hinweis = privat ? "Privat. Den Inhalt siehst du nur im Thread selbst." : nil
                return
            } catch {
                if Task.isCancelled { return }
                let e = error as NSError
                if e.domain == SendeFehler.domain && e.code == 404 { punkte = nil; hinweis = "Diesen Thread gibt es nicht mehr."; return }
                hinweis = "Gerade nicht erreichbar. Hubai versucht es noch einmal."
                try? await Task.sleep(nanoseconds: pause * 1_000_000_000)
                pause = min(pause * 2, 60)
            }
        }
    }
}

/// Unter dem Kopf: je Bereich, wer gerade etwas braucht, arbeitet oder fertig ist. Reicht der Platz nicht, bleiben Name und Dringendstes, der Rest lässt sich seitlich schieben.
struct BereichsLeiste: View {
    let bereiche: [BereichBild]
    let stil: ChatStil
    let tippen: (BereichBild) -> Void
    @Environment(\.verticalSizeClass) private var hoehe

    // Quer ist die Höhe knapp. Dann steht die Leiste nur da, wenn ihn jemand fragt.
    var body: some View { if hoehe != .compact || bereiche.contains(where: { $0.stand == .frage }) { leiste } }

    private var leiste: some View {
        ViewThatFits(in: .horizontal) {
            reihe(platz: bereiche.count > 1 ? 3 : 6)
            reihe(platz: 1)
            ScrollView(.horizontal, showsIndicators: false) { reihe(platz: 1) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)   // Der Name steht auch im Blatt, dort in voller Größe.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bereiche")
    }

    private func reihe(platz: Int) -> some View {
        HStack(spacing: 8) { ForEach(bereiche) { b in knopf(b, platz: platz) } }.padding(.horizontal, 12)
    }

    private func knopf(_ b: BereichBild, platz: Int) -> some View {
        let grund = stil.leistenFlaeche(b.zeichen), da = b.gezeigt(platz)
        return Button { tippen(b) } label: {
            HStack(spacing: 9) {
                Text(verbatim: b.kurz).font(.subheadline.weight(.semibold)).foregroundColor(stil.schrift(b.zeichen)).lineLimit(1).fixedSize()
                // Meldet sich der Bereich selbst, steht sein eigenes Zeichen da, eine Frage immer vorn.
                if let s = b.selbst ? FadenStand.frage : da.bilder.isEmpty ? b.stand : nil { FadenSymbol(zeichen: b.zeichen, stand: s, stil: stil, grund: grund, groesse: 26, voll: true) }
                ForEach(da.bilder) { FadenSymbol(zeichen: $0.zeichen, stand: $0.stand, stil: stil, grund: grund, groesse: 26) }
                if da.rest > 0 { Text(verbatim: "+\(da.rest)").font(.caption.weight(.semibold)).foregroundColor(stil.leiseAufTon) }
            }
            .padding(.horizontal, 13)
            .frame(minWidth: 46, minHeight: 44)
            .background(Capsule().fill(grund))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: b.ansage))
        .accessibilityHint("Zeigt die Threads dieses Bereichs")
    }
}

/// Tipp auf einen Bereich: wer dort arbeitet und wie es steht.
struct BereichBlatt: View {
    let bereich: BereichBild
    let stil: ChatStil
    let oeffnen: (BereichZiel) -> Void
    @Environment(\.dismiss) private var schliessen

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 12) {
                        FadenSymbol(zeichen: bereich.zeichen, stand: bereich.selbst ? .frage : nil, stil: stil, grund: stil.bg, groesse: 40, voll: true)
                        Text(verbatim: bereich.name).font(.title3.weight(.semibold)).foregroundColor(stil.text)
                    }
                    .frame(minHeight: 52).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    ForEach(bereich.threads) { t in zeile(t) }
                    if bereich.threads.isEmpty { Text("Hier läuft gerade nichts.").font(.subheadline).foregroundColor(stil.leise).frame(minHeight: 44) }
                    Button { zu(BereichZiel(ort: "projekt:" + bereich.id, titel: bereich.name, von: nil)) } label: {
                        Text(bereich.selbst ? "Bereich öffnen, dort ist eine Frage offen" : "Bereich öffnen").font(.body.weight(.medium)).foregroundColor(stil.text)
                            .frame(maxWidth: .infinity, minHeight: 50).background(stil.form.fill(stil.fl2)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).padding(.top, 10)
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { schliessen() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
        .modifier(BlattGrund(stil: stil))
    }

    private func zeile(_ t: FadenBild) -> some View {
        Button { zu(BereichZiel(ort: t.ort(in: bereich.id), titel: t.titel, von: bereich.id + "/" + t.id)) } label: {
            HStack(spacing: 13) {
                FadenSymbol(zeichen: t.zeichen, stand: t.stand, stil: stil, grund: stil.bg, groesse: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: t.titel).font(.body).foregroundColor(stil.text).lineLimit(2).multilineTextAlignment(.leading)
                    if let s = t.stand { Text(verbatim: s.wort).font(.footnote).foregroundColor(stil.leise) }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
    private func zu(_ ziel: BereichZiel) { schliessen(); oeffnen(ziel) }
}
