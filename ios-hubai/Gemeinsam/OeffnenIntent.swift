// Gemeinsam für App und Widgets (Antonius 26.11.: „Knopf, womit man schnell kommunizieren kann mit Hubai“).
// Öffnet Hubai an einer Stelle: Sprechen, Chats, neuer Termin … Läuft im App-Prozess (openAppWhenRun),
// darum ist die Datei in beiden Zielen. Nutzbar im Kontrollzentrum, auf dem Sperrbildschirm, in Kurzbefehlen und am Action Button.
import AppIntents
import Foundation

enum HubaiAktion: String, AppEnum {
    case sprechen, chat, termin, aufgabe, einkauf, kalender

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Aktion"
    static let caseDisplayRepresentations: [HubaiAktion: DisplayRepresentation] = [
        .sprechen: "Mit Hubai sprechen",
        .chat: "Projekte & Chats",
        .termin: "Neuer Termin",
        .aufgabe: "Neue Aufgabe",
        .einkauf: "Einkaufsliste",
        .kalender: "Kalender",
    ]

    /// Ziel in der App (oeffneLink in hubai-app.js)
    var link: String {
        switch self {
        case .sprechen: return "sprechen"
        case .chat: return "hubai"
        case .termin: return "neu-termin"
        case .aufgabe: return "neu-aufgabe"
        case .einkauf: return "einkauf"
        case .kalender: return "kalender"
        }
    }
    var url: URL { URL(string: "hubai://" + link)! }
    var symbol: String {
        switch self {
        case .sprechen: return "waveform"
        case .chat: return "bubble.left.and.bubble.right.fill"
        case .termin: return "calendar.badge.plus"
        case .aufgabe: return "checkmark.circle"
        case .einkauf: return "cart.fill"
        case .kalender: return "calendar"
        }
    }
    var kurz: String {
        switch self {
        case .sprechen: return "Sprechen"
        case .chat: return "Chats"
        case .termin: return "Termin"
        case .aufgabe: return "Aufgabe"
        case .einkauf: return "Einkauf"
        case .kalender: return "Kalender"
        }
    }
}

struct OeffnenIntent: AppIntent {
    static let title: LocalizedStringResource = "Hubai öffnen"
    static let description = IntentDescription("Öffnet Hubai direkt beim Sprechen, bei den Chats oder bei einem neuen Termin.")
    static let openAppWhenRun: Bool = true

    @Parameter(title: "Ziel", default: .sprechen)
    var aktion: HubaiAktion

    init() {}
    init(aktion: HubaiAktion) { self.aktion = aktion }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if HUBAI_APP
        HubaiStart.oeffnen(aktion.link)
        #endif
        return .result()
    }
}
