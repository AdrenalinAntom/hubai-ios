import Foundation

/// Der Server wählt das Zeichen. Bei alten Daten bleibt ein neutrales Ordnersymbol.
struct ProjektInfo: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    var farbe: String?
    var icon: String?
    var arbeiten: Int?
    var bereichVon: String?

    static let symbole = [
        "haus": "house.fill", "geld": "eurosign.circle.fill", "kalender": "calendar",
        "foto": "photo.fill", "auto": "car.fill", "globus": "globe", "raster": "square.grid.2x2.fill",
        "brief": "envelope.fill", "chat": "bubble.left.fill", "stern": "star.fill",
        "haken": "checkmark.circle.fill", "projekt": "folder.fill"
    ]
    var symbol: String { Self.symbole[icon ?? ""] ?? "folder.fill" }
    var buchstabe: String? {
        guard let icon, icon.count == 1, icon.first?.isUppercase == true else { return nil }
        return icon
    }
    var rgb: UInt32 {
        guard let farbe, farbe.count == 7, farbe.first == "#",
              let wert = UInt32(farbe.dropFirst(), radix: 16) else { return 0x6366F1 }
        return wert
    }
}

extension ProjektInfo {
    init?(_ roh: Any?) {
        guard let p = roh as? [String: Any], let id = p["id"] as? String, !id.isEmpty,
              let name = p["name"] as? String, !name.isEmpty else { return nil }
        self.init(id: id, name: name, farbe: p["farbe"] as? String, icon: p["icon"] as? String,
                  arbeiten: p["arbeiten"] as? Int,
                  bereichVon: p["bereichVon"] as? String)
    }
}

/// Der Server liefert zuletzt aktive Einträge zuerst. Auch ein Bereich
/// kann sein Hauptprojekt nach vorn holen. Archivierte Eltern fehlen hier.
struct ProjektGruppe {
    let haupt: ProjektInfo
    var bereiche: [ProjektInfo] = []

    static func aus(_ liste: [ProjektInfo]) -> [ProjektGruppe] {
        let eltern = Dictionary(liste.filter { ($0.bereichVon ?? "").isEmpty }
            .map { ($0.id, $0) }, uniquingKeysWith: { erstes, _ in erstes })
        var gruppen: [ProjektGruppe] = []
        var index: [String: Int] = [:]
        for projekt in liste {
            let haupt = eltern[projekt.bereichVon ?? ""] ?? projekt
            let platz = index[haupt.id] ?? gruppen.count
            if platz == gruppen.count {
                index[haupt.id] = platz
                gruppen.append(ProjektGruppe(haupt: haupt))
            }
            if haupt.id != projekt.id { gruppen[platz].bereiche.append(projekt) }
        }
        return gruppen
    }
}

#if canImport(SwiftUI)
import SwiftUI

struct ProjektIcon: View {
    let info: ProjektInfo
    var groesse: CGFloat = 18

    var body: some View {
        let rgb = info.rgb
        let r = Double(rgb >> 16) / 255
        let g = Double((rgb >> 8) & 255) / 255
        let b = Double(rgb & 255) / 255
        let hell = r * 0.299 + g * 0.587 + b * 0.114 > 0.56
        ZStack {
            RoundedRectangle(cornerRadius: groesse * 0.26, style: .continuous)
                .fill(Color(red: r, green: g, blue: b))
            if let zeichen = info.buchstabe { Text(zeichen) }
            else { Image(systemName: info.symbol) }
        }
        .font(.system(size: groesse * 0.55, weight: .semibold))
        .foregroundColor(hell ? .black : .white)
        .frame(width: groesse, height: groesse)
        .accessibilityHidden(true)
    }
}

struct ProjektLabel: View {
    let info: ProjektInfo

    var body: some View {
        HStack(spacing: 5) {
            ProjektIcon(info: info)
            Text(info.name).font(.caption.weight(.medium)).lineLimit(1)
        }
    }
}
#endif
