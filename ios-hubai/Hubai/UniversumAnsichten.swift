import SwiftUI

extension Notification.Name {
    static let universumEmpfang = Notification.Name("Hubai.Universum.Empfang")
}

extension Universum {
    enum Ansicht: String, CaseIterable {
        case raum = "3D", karte = "2D", liste = "Liste"

        var symbol: String {
            switch self {
            case .raum: return "cube"
            case .karte: return "square.grid.2x2"
            case .liste: return "list.bullet"
            }
        }

        func sichtbar(vorlesen: Bool, grosseSchrift: Bool) -> Self {
            vorlesen || grosseSchrift ? .liste : self
        }
    }

    // Immer eine Projektion des aktuellen Katalogs, keine Kopie von Rechten
    // oder Aufrufen. Ein Suchtreffer unter einem Ast öffnet nur diesen Pfad.
    struct Kartenast: Identifiable {
        var id: String { punkt.id }
        let punkt: Punkt
        let kinder: [Punkt]
        let offen: Bool
        let aktiv: Bool

        static func baum(_ wurzel: Punkt, offen: Set<String>, suche: String,
                         nurAktiv: Bool, aktiv: [Aufruf]) -> [Self] {
            let ids = Set(aktiv.flatMap { [$0.ki, $0.werkzeug] })
            return wurzel.kinder.compactMap { ast -> Self? in
                let passend = ast.passt(suche)
                let kinder = ast.kinder.filter {
                    (passend || $0.passt(suche)) && (!nurAktiv || ids.contains($0.id))
                }
                let laeuft = ids.contains(ast.id) || ast.kinder.contains { ids.contains($0.id) }
                guard (!nurAktiv || laeuft) && (passend || !kinder.isEmpty) else { return nil }
                let zeigen = !kinder.isEmpty && (offen.contains(ast.id) || !suche.isEmpty || nurAktiv)
                return Self(punkt: ast, kinder: kinder, offen: zeigen, aktiv: laeuft)
            }
        }
    }

    struct Spur: Identifiable {
        struct Paar: Hashable { let von: String; let nach: String }
        let id: Paar
        let quelle: String
        let ziel: String

        static func sichtbar(in wurzel: Punkt, aktiv: [Aufruf]) -> [Self] {
            var gesehen = Set<Paar>()
            let punkte = wurzel.alle
            return aktiv.compactMap { ruf -> Self? in
                let paar = Paar(von: ruf.ki, nach: ruf.werkzeug)
                guard ruf.anzahl > 0,
                      let von = wurzel.kinder.first(where: { $0.id == paar.von && $0.typ == .ki }),
                      let nach = punkte.first(where: { $0.id == paar.nach && $0.typ.ziel }),
                      gesehen.insert(paar).inserted else { return nil }
                let name = ruf.werkzeug == "tool:auto" && ruf.art == .lesen ? "Auto-Display" : nach.name
                return Self(id: paar, quelle: von.name, ziel: name)
            }
        }
    }

    // Kein Inhalt, keine Adresse und kein Absender im Signal. Es lebt nur in
    // der offenen Ansicht und zeigt einen Empfang, keine laufende Übertragung.
    struct Empfangslicht {
        let seit: ContinuousClock.Instant
        var bis: ContinuousClock.Instant { seit.advanced(by: .seconds(4)) }

        func sichtbar(um jetzt: ContinuousClock.Instant, offen: Bool) -> Bool {
            offen && seit <= jetzt && jetzt < bis
        }
    }
}

struct UniversumSpur: View {
    let von: String
    let nach: String
    let ruhig: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: von)
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: ruhig)) { zeit in
                let t = zeit.date.timeIntervalSinceReferenceDate / 1.6
                let f = ruhig ? 0.5 : t - floor(t)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.mint.opacity(0.55)).frame(height: 1.5)
                    Circle().fill(.mint).frame(width: 5, height: 5)
                        .offset(x: 25 * CGFloat(f))
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).offset(x: 27)
                }
                .frame(width: 34, height: 12)
            }
            Text(verbatim: nach)
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.mint)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(von) verwendet \(nach)"))
    }
}

// Kurzer Abzweig von der Achse zum Symbol. Die Höhe folgt der Beschriftung.
struct UniversumAstlinie: Shape {
    let ende: Bool

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: ende ? r.midY - 7 : r.maxY))
        p.move(to: CGPoint(x: r.minX, y: r.midY - 7))
        p.addQuadCurve(to: CGPoint(x: r.minX + 7, y: r.midY), control: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        return p
    }
}
