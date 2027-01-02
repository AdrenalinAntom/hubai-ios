import Foundation
import MetricKit

/// Nach einem Absturz gibt iOS der App beim nächsten Start den Bericht mit der Stelle im Programm. Der geht an hubai,
/// Apple selbst zeigt dem Entwickler sonst nur die Anzahl. Ab iOS 17 kann der Text einer Ausnahme darin stehen, also auch Privates.
final class Absturz: NSObject, MXMetricManagerSubscriber {
    static let shared = Absturz()
    private static let hoechstens = 5            // mehr wartende Berichte braucht niemand
    private static let groesse = 700_000         // mit Umschlag unter der Grenze von hubai
    private var ordner: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("absturz", isDirectory: true)
    }

    func starten() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXMetricPayload]) {}

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let ordner else { return }
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        for p in payloads where !(p.crashDiagnostics ?? []).isEmpty || !(p.hangDiagnostics ?? []).isEmpty || !(p.cpuExceptionDiagnostics ?? []).isEmpty {
            let d = p.jsonRepresentation()
            guard d.count <= Self.groesse else { continue }
            // Erst sichern, dann senden: Stürzt die App gleich wieder ab, ist der Bericht noch da.
            let name = String(format: "%.0f-", Date().timeIntervalSince1970 * 1000) + UUID().uuidString + ".json"
            try? d.write(to: ordner.appendingPathComponent(name), options: .atomic)
        }
        Task { @MainActor in await senden() }
    }

    private var laeuft = false

    /// Auch beim Öffnen der App, falls es vorher kein Netz gab.
    @MainActor func senden() async {
        guard !laeuft, let ordner,
              let da = try? FileManager.default.contentsOfDirectory(at: ordner, includingPropertiesForKeys: nil) else { return }
        laeuft = true
        defer { laeuft = false }
        let neueste = da.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
        for alt in neueste.dropFirst(Self.hoechstens) { try? FileManager.default.removeItem(at: alt) }
        for datei in neueste.prefix(Self.hoechstens) {
            guard let d = try? Data(contentsOf: datei), let j = try? JSONSerialization.jsonObject(with: d) else {
                try? FileManager.default.removeItem(at: datei)
                continue
            }
            do {
                _ = try await HubaiAPI.post("absturz", ["bericht": j])
                try? FileManager.default.removeItem(at: datei)
            } catch {
                // Abgelehnt bleibt abgelehnt. Alles andere kommt beim nächsten Öffnen noch einmal dran.
                let e = error as NSError
                guard e.domain == SendeFehler.domain, e.code == 400 || e.code == 413 else { return }
                try? FileManager.default.removeItem(at: datei)
            }
        }
    }
}
