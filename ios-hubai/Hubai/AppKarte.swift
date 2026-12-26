// Karte [[app:id]] im Chat: eine App, die Hubai selbst gebaut hat. Wartet eine Fassung auf sein Ja, sagt die Karte das.
import SwiftUI

struct EigeneApp: Equatable {
    let name: String
    let symbol: String
    let farbe: Int
    let unter: String

    /// `entwurf` ist die Fassung, die auf sein Ja wartet. Sie geht vor, genau wie im Web.
    init?(_ app: [String: Any]) {
        let entwurf = app["entwurf"] as? [String: Any]
        let zeigt = entwurf ?? app
        guard let name = zeigt["name"] as? String, !name.isEmpty else { return nil }
        self.name = name
        symbol = Self.symbole[zeigt["symbol"] as? String ?? ""] ?? "star.fill"
        farbe = abs(zeigt["farbe"] as? Int ?? 0) % 6
        unter = entwurf == nil ? "App öffnen" : app["installiert"] as? Bool == true ? "Neue Fassung ansehen" : "Vorschau ansehen und installieren"
    }

    static func gueltig(_ id: String) -> Bool { id.range(of: "^[a-z][a-z0-9-]{1,30}$", options: .regularExpression) != nil }

    // Die Namen aus apps.mjs (APP_SYMBOLE), dazu das Schloss von Hubais eigenem Tresor
    static let symbole = [
        "stern": "star.fill", "haken": "checkmark", "herz": "heart.fill", "paket": "shippingbox.fill", "wagen": "cart.fill", "person": "person.fill",
        "ordner": "folder.fill", "uhr": "clock.fill", "brief": "envelope.fill", "akte": "doc.text.fill", "foto": "photo.fill", "chat": "bubble.left.fill",
        "auto": "car.fill", "haus": "house.fill", "karte": "mappin.circle.fill", "koffer": "briefcase.fill", "beleg": "doc.plaintext.fill", "korb": "cart.fill",
        "globus": "globe", "licht": "lightbulb.fill", "baum": "list.bullet.indent", "projekt": "square.stack.3d.up.fill", "hand": "hand.raised.fill",
        "thermo": "thermometer.medium", "glocke": "bell.fill", "ort": "mappin", "blitz": "bolt.fill", "hantel": "dumbbell.fill", "leute": "person.2.fill",
        "kalender": "calendar", "note": "music.note", "tasche": "bag.fill", "werkzeug": "wrench.fill", "pfote": "pawprint.fill", "film": "film.fill",
        "stift": "pencil", "schloss": "lock.fill",
    ]
}

@MainActor
final class EigeneApps: ObservableObject {
    static let shared = EigeneApps()
    @Published private(set) var apps: [String: EigeneApp] = [:]
    private var geladen: ContinuousClock.Instant?
    private var abruf: Task<Void, Never>?

    /// Mehrere Karten teilen sich einen Abruf. Klappt er nicht, bleibt der letzte Stand, und Tippen geht trotzdem.
    func laden() async {
        if let abruf { return await abruf.value }
        if let geladen, geladen.duration(to: .now) <= .seconds(3) { return }
        let neu = Task {
            if let j = try? await HubaiAPI.post("apps", [:]), let liste = j["apps"] as? [[String: Any]] {
                geladen = .now
                var alle: [String: EigeneApp] = [:]
                for a in liste { if let id = a["id"] as? String, let app = EigeneApp(a) { alle[id] = app } }
                if alle != apps { apps = alle }
            }
            abruf = nil
        }
        abruf = neu
        await neu.value
    }
}

struct AppKarte<Zeile: View>: View {
    let id: String
    @ViewBuilder let zeile: (EigeneApp?) -> Zeile
    @ObservedObject private var eigene = EigeneApps.shared

    init(id: String, @ViewBuilder zeile: @escaping (EigeneApp?) -> Zeile) {
        self.id = id
        self.zeile = zeile
    }

    var body: some View {
        zeile(eigene.apps[id]).task {
            // Beim Erscheinen immer nachsehen. Nur wenn sie dann noch fehlt, etwa im Funkloch, noch zweimal.
            await eigene.laden()
            for pause in [5.0, 20] where eigene.apps[id] == nil {
                try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
                guard !Task.isCancelled else { return }
                await eigene.laden()
            }
        }
    }
}
