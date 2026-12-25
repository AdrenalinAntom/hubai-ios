// VoiceOver sagt an, was sonst nur zu sehen ist: kurze Hinweise, neue Antworten und warum etwas nicht ging.
import UIKit

enum Ansage {
    /// Kurz nach dem Tipp und hintereinander, sonst verschluckt VoiceOver sie beim Vorlesen der Taste.
    static func sagen(_ text: String) {
        guard UIAccessibility.isVoiceOverRunning, !text.isEmpty else { return }
        let ansage = NSAttributedString(string: text, attributes: [.accessibilitySpeechQueueAnnouncement: true])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { UIAccessibility.post(notification: .announcement, argument: ansage) }
    }

    /// Nur, was gegenüber vorher neu dasteht
    static func neues(_ jetzt: [String: String], zuvor: [String: String]) {
        for (stelle, text) in jetzt where zuvor[stelle] != text { sagen(text) }
    }
}
