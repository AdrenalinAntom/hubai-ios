import Foundation

/// Mehrere Widgets teilen einen Abruf. Auch nach dem Warten muss die
/// Berechtigung noch dieselbe sein, bevor ein Ergebnis zurückgegeben wird.
@MainActor
final class GemeinsamerAbruf<Wert: Sendable> {
    private var aktionLaeuft = false
    private var lauf: Task<Wert, Never>?
    private(set) var stand = UUID()

    func sperren() {
        stand = UUID()
        lauf = nil
    }

    func aktion(_ ausfuehren: @MainActor () async throws -> Void, verwerfen: () -> Void) async throws {
        guard !aktionLaeuft else { throw URLError(.resourceUnavailable) }
        aktionLaeuft = true
        defer { aktionLaeuft = false }
        let vorher = stand
        do {
            try await ausfuehren()
        } catch {
            if stand == vorher { sperren(); verwerfen() }
            throw error
        }
        guard stand == vorher else { throw URLError(.cancelled) }
        // Der alte Abruf darf den Zustand vor der Änderung nicht mehr ausliefern.
        sperren()
        verwerfen()
    }

    func laden(_ holen: @escaping @MainActor (UUID) async -> Wert) async -> Wert? {
        let vorher = stand
        let auftrag: Task<Wert, Never>
        let erster = lauf == nil
        if let lauf { auftrag = lauf }
        else {
            auftrag = Task { await holen(vorher) }
            lauf = auftrag
        }
        let wert = await auftrag.value
        guard vorher == stand else { return nil }
        if erster { lauf = nil }
        return wert
    }
}

enum WidgetSchutz {
    static func gueltig(_ datum: Date, jetzt: Date = Date()) -> Bool {
        (0..<3600).contains(jetzt.timeIntervalSince(datum))
    }

    // Die Erweiterung kennt das lokale Sperrbild nicht. Eine Serversitzung
    // allein kann daher bei eingeschalteter App-Sperre keine Daten freigeben.
    struct Einstellungen: Decodable {
        struct Schutz: Decodable { let oeffnen: Bool }
        let schutz: Schutz
        var erlaubt: Bool { !schutz.oeffnen }
    }
}
