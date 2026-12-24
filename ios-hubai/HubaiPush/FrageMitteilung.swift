import Foundation
import UserNotifications

/// Rückfrage mit Antwortknöpfen direkt in der Mitteilung (gedrückt halten). hubai schickt nur einen neutralen Hinweis,
/// Wortlaut und Knöpfe setzt erst das iPhone ein.
///
/// Nur bei „Vorschauen: Wenn entsperrt“ (Standard mit Face ID): Dann zeigt iOS den Wortlaut erst dem erkannten Besitzer.
/// Bei „Immer“ stünde Privates auf dem gesperrten iPhone, bei „Nie“ wären die Knöpfe ohne Frage. In beiden Fällen bleibt
/// es beim Hinweis, Antippen öffnet das Gespräch.
enum FrageMitteilung {
    static func einsetzen(_ f: Frage, in c: UNMutableNotificationContent) async -> Bool {
        let einstellung = await UNUserNotificationCenter.current().notificationSettings().showPreviewsSetting
        guard einstellung == .whenAuthenticated, await anmelden(kategorie(f)) else { return false }
        c.body = f.dazu.isEmpty ? f.text : f.text + "\n\n" + f.dazu
        c.categoryIdentifier = f.kategorie
        return true
    }

    /// Frage ohne Knöpfe, zum Beispiel eine Freigabe im Thread: Worum es geht, steht erst auf dem entsperrten iPhone da.
    static func wortlaut(_ d: [String: Any], in c: UNMutableNotificationContent) async -> Bool {
        guard let titel = d["titel"] as? String, !titel.isEmpty,
              await UNUserNotificationCenter.current().notificationSettings().showPreviewsSetting == .whenAuthenticated else { return false }
        // Der Titel bleibt neutral: Er wird zum Absender, und den zeigt iOS womöglich auch auf dem gesperrten iPhone.
        c.body = [titel == c.title ? "" : titel, d["text"] as? String ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
        return true
    }

    static func kategorie(_ f: Frage) -> UNNotificationCategory {
        var knoepfe: [UNNotificationAction] = f.optionen.enumerated().map { i, titel in
            UNNotificationAction(identifier: Frage.knopf(i), title: titel, options: [.authenticationRequired])
        }
        if f.eigeneAntwort {
            knoepfe.append(UNTextInputNotificationAction(identifier: Frage.textKnopf, title: "Eigene Antwort", options: [.authenticationRequired],
                                                         textInputButtonTitle: "Senden", textInputPlaceholder: "Deine Antwort"))
        }
        return UNNotificationCategory(identifier: f.kategorie, actions: knoepfe, intentIdentifiers: [],
                                      hiddenPreviewsBodyPlaceholder: "Eine Frage wartet auf deine Antwort.", options: [.hiddenPreviewsShowTitle])
    }

    /// iOS ersetzt beim Anmelden immer die ganze Liste und meldet nicht, wann sie gilt. Darum: dazulegen, nachsehen, bei
    /// zwei gleichzeitigen Mitteilungen noch einmal. Ohne Bestätigung gibt es keine Knöpfe.
    private static func anmelden(_ neu: UNNotificationCategory) async -> Bool {
        let zentrale = UNUserNotificationCenter.current()
        for _ in 0..<6 {
            let alle = await zentrale.notificationCategories()
            if alle.contains(where: { $0.identifier == neu.identifier }) { return true }
            zentrale.setNotificationCategories(alle.union([neu]))
            try? await Task.sleep(nanoseconds: 120_000_000)
        }
        return await zentrale.notificationCategories().contains { $0.identifier == neu.identifier }
    }
}
