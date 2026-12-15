import Foundation
// Schalter fürs Kontrollzentrum, den Sperrbildschirm unten (statt Taschenlampe/Kamera) und den Action Button (iOS 18).
// Antonius 26.11.: „schon auf die Sperrseite so einen Knopf … womit man schnell kommunizieren kann mit Hubai“
import WidgetKit
import SwiftUI
import AppIntents

/// Ein Tipp: Hubai geht auf und hört zu
struct SprechenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "de.huntervsrunner.hubai.sprechen") {
            ControlWidgetButton(action: OeffnenIntent(aktion: .sprechen)) {
                Label("Mit Hubai sprechen", systemImage: "waveform")
            }
        }
        .displayName("Mit Hubai sprechen")
        .description("Öffnet Hubai und hört sofort zu.")
    }
}

/// Frei wählbar: Chats, neuer Termin, neue Aufgabe, Einkaufsliste, Kalender
struct OeffnenKonfig: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Hubai öffnen"
    @Parameter(title: "Ziel", default: .chat) var aktion: HubaiAktion
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}
struct OeffnenWert: AppIntentControlValueProvider {
    func previewValue(configuration: OeffnenKonfig) -> HubaiAktion { configuration.aktion }
    func currentValue(configuration: OeffnenKonfig) async throws -> HubaiAktion { configuration.aktion }
}
struct OeffnenControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "de.huntervsrunner.hubai.oeffnen", provider: OeffnenWert()) { a in
            ControlWidgetButton(action: OeffnenIntent(aktion: a)) {
                Label(a.kurz, systemImage: a.symbol)
            }
        }
        .displayName("Hubai öffnen")
        .description("Öffnet Hubai bei Chats, neuem Termin, neuer Aufgabe oder der Einkaufsliste.")
    }
}

/// Ein Gerät aus Zuhause an/aus (Licht, Heizung, Sauger …)
struct GeraetControlKonfig: ControlConfigurationIntent {
    static let title: LocalizedStringResource = "Gerät wählen"
    @Parameter(title: "Gerät") var geraet: GeraetEntity?
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}
struct GeraetZustand {
    let id: String
    let name: String
    let symbol: String
    let an: Bool
}
struct GeraetWert: AppIntentControlValueProvider {
    func previewValue(configuration: GeraetControlKonfig) -> GeraetZustand {
        GeraetZustand(id: configuration.geraet?.id ?? "", name: configuration.geraet?.name ?? "Gerät", symbol: "lightbulb.fill", an: false)
    }
    func currentValue(configuration: GeraetControlKonfig) async throws -> GeraetZustand {
        guard let e = configuration.geraet else { return GeraetZustand(id: "", name: "Gerät wählen", symbol: "house", an: false) }
        let d = await Hubai.laden()
        guard d.alt != true, let g = d.geraet(e.id) else { throw URLError(.resourceUnavailable) }
        return GeraetZustand(id: g.geraet, name: g.name, symbol: g.symbol, an: g.an)
    }
}
struct GeraetSetzenIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Gerät an oder aus"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable: Bool = false
    @Parameter(title: "An") var value: Bool
    @Parameter(title: "Gerät") var geraet: String
    init() {}
    init(geraet: String) { self.geraet = geraet }
    func perform() async throws -> some IntentResult {
        if !geraet.isEmpty { try await Hubai.tun(["art": "schalten", "geraet": geraet, "an": value]) }
        return .result()
    }
}
struct GeraetControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        AppIntentControlConfiguration(kind: "de.huntervsrunner.hubai.geraet", provider: GeraetWert()) { z in
            ControlWidgetToggle(z.name, isOn: z.an, action: GeraetSetzenIntent(geraet: z.id)) { an in
                Label(an ? "An" : "Aus", systemImage: z.symbol)
            }
        }
        .displayName("Zuhause-Schalter")
        .description("Ein Gerät deiner Wahl an- und ausschalten.")
    }
}
