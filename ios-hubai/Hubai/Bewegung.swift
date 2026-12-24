// Gemeinsame Bewegungen der nativen Ansichten im neuen Aussehen (Antonius 24.12.: „bisschen cleaner alles wird und mehr Animation“).
// Regel: Es bewegen sich nur Deckkraft, Größe und Versatz. Platz und Lesestelle bleiben stehen, damit im Chat nichts springt.
// Bei „Bewegung reduzieren“ (iPhone) oder ruhiger Gestaltung (Hubai) steht alles sofort an seinem Platz.
import SwiftUI

enum Bewegung {
    static let feder = Animation.spring(response: 0.35, dampingFraction: 0.8)
    static let blende = Animation.easeOut(duration: 0.2)
    static let versatz: CGFloat = 12
    /// Listen kommen Zeile für Zeile, ab der achten gemeinsam.
    static func gestaffelt(_ nr: Int) -> Animation { feder.delay(Double(min(max(nr, 0), 7)) * 0.03) }
}

/// Knopf, der beim Drücken weich nachgibt.
struct DruckStil: ButtonStyle {
    var ruhig = false
    var skala: CGFloat = 0.95
    /// Gesperrte Knöpfe blasser zeigen. Aus, wenn der Knopf nach der Wahl stehen bleibt.
    var blass = true

    func makeBody(configuration: Configuration) -> some View {
        Flaeche(inhalt: configuration.label, gedrueckt: configuration.isPressed, ruhig: ruhig, skala: skala, blass: blass)
    }

    private struct Flaeche<Inhalt: View>: View {
        let inhalt: Inhalt
        let gedrueckt: Bool
        let ruhig: Bool
        let skala: CGFloat
        let blass: Bool
        @Environment(\.accessibilityReduceMotion) private var systemRuhe
        @Environment(\.isEnabled) private var bedienbar
        private var still: Bool { ruhig || systemRuhe }

        var body: some View {
            inhalt
                .scaleEffect(gedrueckt && !still ? skala : 1)
                .opacity(!bedienbar && blass ? 0.45 : gedrueckt ? 0.75 : 1)
                .animation(still ? nil : .spring(response: 0.25, dampingFraction: 0.7), value: gedrueckt)
        }
    }
}

/// Einmaliges Hereingleiten beim ersten Zeigen. `aktiv: false` zeigt den Inhalt sofort, etwa beim Zurückscrollen.
struct Auftritt: ViewModifier {
    var aktiv = true
    var nr = 0
    var ruhig = false
    var anker: UnitPoint = .center
    var gezeigt: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @State private var da = false
    private var bewegt: Bool { aktiv && !ruhig && !systemRuhe }
    private var versteckt: Bool { bewegt && !da }

    func body(content: Content) -> some View {
        content
            .opacity(versteckt ? 0 : 1)
            .scaleEffect(versteckt ? 0.97 : 1, anchor: anker)
            .offset(y: versteckt ? Bewegung.versatz : 0)
            .onAppear {
                guard !da else { return }
                if bewegt { withAnimation(Bewegung.gestaffelt(nr)) { da = true } } else { da = true }
                gezeigt()
            }
    }
}

extension View {
    func auftritt(_ nr: Int = 0, aktiv: Bool = true, ruhig: Bool = false, anker: UnitPoint = .center, gezeigt: @escaping () -> Void = {}) -> some View {
        modifier(Auftritt(aktiv: aktiv, nr: nr, ruhig: ruhig, anker: anker, gezeigt: gezeigt))
    }
}
