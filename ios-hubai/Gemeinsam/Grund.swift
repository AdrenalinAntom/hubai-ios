import SwiftUI

/// Die Farben von Hubai nach Antonius' Vorbild (25.12.): neutral dunkel, eigene Nachrichten rotbraun. Namen und Werte wie GRUND in
/// design.mjs. Fest in der App, damit Chat, Leiste, Live-Gespräch und Widgets auch ohne Verbindung stimmen.
enum Grund: String, CaseIterable {
    case bg, karte, taste, rand, text, leise, eigen, feld, feldrand, haupt, aufHaupt, frage, aufFrage, neu, aufNeu, fehler, aufFehler

    func hex(hell: Bool) -> String {
        switch self {
        case .bg: return hell ? "#F5F5F3" : "#191919"
        case .karte: return hell ? "#FFFFFF" : "#202020"
        case .taste: return hell ? "#E8E8E5" : "#2D2D2D"
        case .rand: return hell ? "#DBDBD7" : "#3A3A3A"
        case .text: return hell ? "#1A1A1A" : "#EFEFEF"
        case .leise: return hell ? "#5F5F5C" : "#959595"
        case .eigen: return hell ? "#F3E3DF" : "#2C2121"
        case .feld: return hell ? "#FFFFFF" : "#1B1B1B"
        case .feldrand: return hell ? "#D9D9D5" : "#414141"
        case .haupt: return hell ? "#1A1A1A" : "#EFEFEF"
        case .aufHaupt: return hell ? "#FFFFFF" : "#191919"
        case .frage: return "#F5A524"
        case .aufFrage: return hell ? "#1A1A1A" : "#191919"
        case .neu: return hell ? "#1F6FD6" : "#65A4F8"
        case .aufNeu: return hell ? "#FFFFFF" : "#101B2A"
        case .fehler: return hell ? "#D92D3A" : "#FF6B6B"
        case .aufFehler: return hell ? "#FFFFFF" : "#2A0F0F"
        }
    }

    func ui(hell: Bool) -> UIColor { Self.ui(hex(hell: hell)) ?? .gray }
    func farbe(hell: Bool) -> Color { Color(uiColor: ui(hell: hell)) }

    static func ui(_ hex: String?) -> UIColor? {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let v = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
