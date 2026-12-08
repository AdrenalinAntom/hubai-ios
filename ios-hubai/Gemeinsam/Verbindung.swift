import Foundation
import Security

/// Hubai ohne Tailscale (Antonius 07.12.2026: „eine App statt zwei“).
/// Ist dieses Gerät gekoppelt (Schlüssel im Schlüsselbund), geht alles über die öffentliche Adresse mit dem Geräte-Schlüssel
/// als Cookie „hubai_geraet“ (gilt für die Webseite und für URLSession.shared, also auch Bilder und Dateien).
/// Sonst, oder wenn die öffentliche Adresse gerade nicht geht, wie bisher über Tailscale.
enum Verbindung {
    static let oeffentlich = URL(string: "https://hubai.berlinhunted.de")!
    static let tailnet = URL(string: "https://hubai.tail9c36b1.ts.net:8446")!
    private static let dienst = "de.huntervsrunner.hubai.geraet"
    private static var abfrage: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst, kSecAttrAccount as String: "schluessel"]
    }

    static var schluessel: String? {
        get {
            var q = abfrage
            q[kSecReturnData as String] = true
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            var r: AnyObject?
            guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data,
                  let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
            return s
        }
        set {
            SecItemDelete(abfrage as CFDictionary)
            guard let s = newValue, !s.isEmpty else { return }
            var q = abfrage
            q[kSecValueData as String] = Data(s.utf8)
            q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    /// Ersatzweg: true, wenn die öffentliche Adresse gerade nicht ging (bis zum nächsten „Nochmal versuchen“ oder Neustart)
    static var ueberTailscale = false
    static var basis: URL { (schluessel != nil && !ueberTailscale) ? oeffentlich : tailnet }
    static var zentrale: URL { basis.appendingPathComponent("z") }

    static func istHubai(_ u: URL) -> Bool {
        [oeffentlich, tailnet].contains { u.host == $0.host && (u.port ?? 443) == ($0.port ?? 443) }
    }

    /// Cookie mit dem Geräte-Schlüssel (für WKWebView und HTTPCookieStorage.shared)
    static var cookie: HTTPCookie? {
        guard let s = schluessel, let host = oeffentlich.host else { return nil }
        return HTTPCookie(properties: [
            .domain: host, .path: "/z", .name: "hubai_geraet", .value: s,
            .secure: "TRUE", .expires: Date().addingTimeInterval(10 * 365 * 86400),
        ])
    }
    static func cookieSetzen() { if let c = cookie { HTTPCookieStorage.shared.setCookie(c) } }

    /// Einmal von selbst koppeln, solange Tailscale noch geht: Code über Tailscale holen, damit bei der öffentlichen Adresse koppeln.
    static func automatischKoppeln(name: String) async -> Bool {
        if schluessel != nil { return true }
        func post(_ url: URL, _ body: [String: Any], zentrale: Bool) async -> [String: Any]? {
            var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            r.httpMethod = "POST"
            if zentrale { r.setValue("1", forHTTPHeaderField: "x-zentrale") }
            r.setValue("application/json", forHTTPHeaderField: "content-type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: body)
            guard let antwort = try? await URLSession.shared.data(for: r),
                  (antwort.1 as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return (try? JSONSerialization.jsonObject(with: antwort.0)) as? [String: Any]
        }
        guard let k = await post(tailnet.appendingPathComponent("z/geraet-koppeln"), [:], zentrale: true),
              let code = k["code"] as? String,
              let g = await post(oeffentlich.appendingPathComponent("z/koppeln"), ["code": code, "name": name, "art": "iPhone"], zentrale: false),
              let s = g["token"] as? String, !s.isEmpty else { return false }
        schluessel = s
        cookieSetzen()
        return true
    }
}
