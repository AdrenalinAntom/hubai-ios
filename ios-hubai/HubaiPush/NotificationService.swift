// Push mit eigenem Bild je Art (Antonius 26.11.: „schöneres Icon … verschiedene“).
// Links steht groß das Bild der Art (Smart Home, Geld, Termine …), unten rechts klein das Hubai-Zeichen.
// Das geht über „Communication Notifications“: eine INSendMessageIntent mit dem Bild als Absender.
// Fehlt die Fähigkeit, bleibt die Mitteilung wie sie ist und bekommt das Bild als kleines Vorschaubild.
import UserNotifications
import Intents

final class NotificationService: UNNotificationServiceExtension {
    private var fertig: ((UNNotificationContent) -> Void)?
    private var inhalt: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        fertig = contentHandler
        guard let c = request.content.mutableCopy() as? UNMutableNotificationContent else { contentHandler(request.content); return }
        inhalt = c
        let art = (c.userInfo["art"] as? String) ?? (c.threadIdentifier.isEmpty ? "sonst" : c.threadIdentifier)
        let name = Self.bildName(art: art, titel: c.title)
        guard let url = Bundle.main.url(forResource: name, withExtension: "png") else { contentHandler(c); return }

        if #available(iOS 15.0, *), let neu = Self.alsKommunikation(c, bild: url, art: art) {
            contentHandler(neu); return
        }
        if let a = try? Self.anhang(url) { c.attachments = [a] }
        contentHandler(c)
    }

    override func serviceExtensionTimeWillExpire() {
        if let f = fertig, let c = inhalt { f(c) }
    }

    // Sauger gehört zu Smart Home (Antonius 26.11.), Anmeldungen bekommen den Schlüssel.
    static func bildName(art: String, titel: String) -> String {
        let t = titel.lowercased()
        switch art {
        case "chat": return "chat"
        case "smarthome", "sauger": return "smarthome"
        case "geld": return "geld"
        case "kalender": return "kalender"
        case "aufgaben": return "aufgaben"
        case "projekte": return "projekte"
        case "vertraege": return "vertraege"
        case "vorgaenge", "dokumente": return "vorgaenge"
        case "freigabe": return "freigabe"
        case "server": return (t.contains("angemeldet") || t.contains("passwort")) ? "anmeldung" : "sicherheit"
        default: return "sonst"
        }
    }

    @available(iOS 15.0, *)
    static func alsKommunikation(_ c: UNMutableNotificationContent, bild: URL, art: String) -> UNNotificationContent? {
        guard let daten = try? Data(contentsOf: bild) else { return nil }
        let absender = INPerson(personHandle: INPersonHandle(value: "hubai-" + art, type: .unknown),
                                nameComponents: nil, displayName: c.title, image: INImage(imageData: daten),
                                contactIdentifier: nil, customIdentifier: "hubai-" + art)
        let intent = INSendMessageIntent(recipients: nil, outgoingMessageType: .outgoingMessageText, content: c.body,
                                         speakableGroupName: nil, conversationIdentifier: "hubai-" + art,
                                         serviceName: nil, sender: absender, attachments: nil)
        intent.setImage(INImage(imageData: daten), forParameterNamed: \.sender)
        let i = INInteraction(intent: intent, response: nil)
        i.direction = .incoming
        i.donate(completion: nil)
        return try? c.updating(from: intent)
    }

    static func anhang(_ url: URL) throws -> UNNotificationAttachment {
        let ziel = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
        try FileManager.default.copyItem(at: url, to: ziel)
        return try UNNotificationAttachment(identifier: "bild", url: ziel, options: nil)
    }
}
