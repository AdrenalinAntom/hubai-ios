import UIKit

/// Der Bildschirm bleibt an, solange es dafür einen Grund gibt: Er sieht Hubai bei der Arbeit zu, führt ein Gespräch oder diktiert.
/// Dabei tippt niemand, und mit der Sperre wäre das Mikrofon weg. Ohne Grund gilt wieder die normale Sperre des iPhones.
@MainActor
enum Wach {
    private static var gruende: [String: UUID] = [:]

    /// hoechstens: Ohne neuen Anlass gilt der Grund nur so lange. Ein vergessenes Diktat ließe den Bildschirm sonst für immer an.
    static func halten(_ grund: String, _ an: Bool, hoechstens: TimeInterval? = nil) {
        let nr = UUID()
        gruende[grund] = an ? nr : nil
        anwenden()
        guard an, let hoechstens else { return }
        Task {
            try? await Task.sleep(nanoseconds: UInt64(hoechstens * 1_000_000_000))
            guard gruende[grund] == nr else { return }
            gruende[grund] = nil
            anwenden()
        }
    }

    private static func anwenden() {
        let wach = !gruende.isEmpty
        if UIApplication.shared.isIdleTimerDisabled != wach { UIApplication.shared.isIdleTimerDisabled = wach }
    }
}
