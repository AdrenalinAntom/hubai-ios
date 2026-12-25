import SwiftUI

/// Kleines farbiges Symbol für Chats, Projekte und Threads (Antonius 25.12.). Hubai vergibt es und schickt die Linien gleich mit,
/// deshalb erscheinen auch neue und selbst gezeichnete Symbole ohne Update der App.
struct Zeichen: Equatable {
    let id: String
    let weg: Path        // auf 24 × 24
    let hell: String
    let dunkel: String

    /// roh: `{ id, farbe: [hell, dunkel] }`, wege: alle Linien der Antwort nach Kennung. Fehlt etwas, bleibt der Platz leer.
    init?(_ roh: Any?, wege: [String: Path]) {
        guard let z = roh as? [String: Any], let id = z["id"] as? String, let weg = wege[id],
              let farbe = z["farbe"] as? [String], farbe.count == 2, farbe.allSatisfy({ Grund.ui($0) != nil }) else { return nil }
        self.init(id: id, weg: weg, hell: farbe[0], dunkel: farbe[1])
    }
    init(id: String, weg: Path, hell: String, dunkel: String) {
        self.id = id; self.weg = weg; self.hell = hell; self.dunkel = dunkel
    }

    static func wege(_ roh: Any?) -> [String: Path] {
        (roh as? [String: String] ?? [:]).compactMapValues { Self.linie($0) }
    }

    /// Nur M, L, C und Z mit festen Koordinaten, wie hubai sie schickt. Alles andere ist kein Symbol.
    static func linie(_ text: String) -> Path? {
        guard text.count <= 6000 else { return nil }
        var p = Path(), befehl: Character = " ", zahlen: [CGFloat] = [], wort = ""
        func punkt(_ i: Int) -> CGPoint { CGPoint(x: zahlen[i], y: zahlen[i + 1]) }
        func zahlZuEnde() -> Bool {
            guard !wort.isEmpty else { return true }
            guard let z = Double(wort), z.isFinite, abs(z) <= 100 else { return false }
            wort = ""; zahlen.append(CGFloat(z))
            switch befehl {
            case "M" where zahlen.count == 2: p.move(to: punkt(0)); befehl = "L"; zahlen = []   // weitere Paare sind Linien
            case "L" where zahlen.count == 2: p.addLine(to: punkt(0)); zahlen = []
            case "C" where zahlen.count == 6: p.addCurve(to: punkt(4), control1: punkt(0), control2: punkt(2)); zahlen = []
            case "M", "L", "C": break
            default: return false
            }
            return true
        }
        for z in text {
            switch z {
            case "0"..."9", ".": wort.append(z)
            case "-": guard zahlZuEnde() else { return nil }; wort = "-"
            case " ", ",", "\n": guard zahlZuEnde() else { return nil }
            case "M", "L", "C", "Z":
                guard zahlZuEnde(), zahlen.isEmpty, z == "M" || !p.isEmpty else { return nil }
                if z == "Z" { p.closeSubpath() }
                befehl = z
            default: return nil
            }
        }
        return zahlZuEnde() && zahlen.isEmpty && !p.isEmpty ? p : nil
    }
}

struct ZeichenBild: View {
    let zeichen: Zeichen
    let hell: Bool
    var groesse: CGFloat = 22

    var body: some View {
        Form24(weg: zeichen.weg)
            .stroke(Color(uiColor: Grund.ui(hell ? zeichen.hell : zeichen.dunkel) ?? .gray), style: StrokeStyle(lineWidth: groesse / 12, lineCap: .round, lineJoin: .round))
            .frame(width: groesse, height: groesse)
            .accessibilityHidden(true)
    }

    /// Wie im Kopf der Claude-App: das Symbol in einem runden Feld in seiner Farbe
    struct Feld: View {
        let zeichen: Zeichen
        let hell: Bool
        var groesse: CGFloat = 32

        var body: some View {
            ZeichenBild(zeichen: zeichen, hell: hell, groesse: groesse * 17 / 32)
                .frame(width: groesse, height: groesse)
                .background(Circle().fill(Color(uiColor: Grund.ui(hell ? zeichen.hell : zeichen.dunkel) ?? .gray).opacity(hell ? 0.14 : 0.18)))
        }
    }

    private struct Form24: Shape {
        let weg: Path
        func path(in r: CGRect) -> Path { weg.applying(CGAffineTransform(scaleX: r.width / 24, y: r.height / 24)) }
    }
}
