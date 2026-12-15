import Foundation

/// Ein abgelaufener Timer kann bereits Arbeit auf der Hauptwarteschlange
/// hinterlassen haben. Nur der jeweils letzte Termin darf den Ton beenden.
struct TonFrist {
    private var aktuell: UUID?

    mutating func setzen() -> UUID {
        let id = UUID()
        aktuell = id
        return id
    }

    mutating func stoppen() { aktuell = nil }

    mutating func ablaufen(_ id: UUID) -> Bool {
        guard aktuell == id else { return false }
        aktuell = nil
        return true
    }
}

enum TeilenPruefung {
    // Nur eigenständige Vorschauinformationen ohne Dateinamen übergehen.
    // Unbekannte Typen, Dateien und gemischte Anbieter sind keine Metadaten.
    static func nurMetadaten(_ typen: [String], name: String?) -> Bool {
        let erlaubt: Set<String> = ["com.apple.property-list", "com.apple.linkpresentation.metadata"]
        return name?.isEmpty != false && !typen.isEmpty && typen.allSatisfy(erlaubt.contains)
    }

    static func webLink(_ url: URL) -> Bool {
        ["http", "https"].contains(url.scheme?.lowercased() ?? "") && url.host?.isEmpty == false
    }

    static func hatInhalt(link: URL?, text: String, bilder: Int) -> Bool {
        link != nil || bilder > 0 || !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
