import UIKit
import UserNotifications
import WidgetKit

/// Antworten aus der Mitteilung an hubai geben, ohne die App zu öffnen (Bauauftrag 8fcd898e4e). Logik in Gemeinsam/Frage.swift.
/// iOS verlangt vor jedem Knopf das entsperrte iPhone (.authenticationRequired, gesetzt in HubaiPush/FrageMitteilung.swift).
@MainActor
enum FrageVersand {
    /// true, wenn der Knopf eine Antwort war. fertig wird genau einmal aufgerufen, sobald feststeht, was gilt.
    static func annehmen(_ r: UNNotificationResponse, fertig: @escaping () -> Void) -> Bool {
        let inhalt = r.notification.request.content
        guard let frage = Frage(mitteilung: inhalt.userInfo),
              let wahl = frage.wahl(knopf: r.actionIdentifier, text: (r as? UNTextInputNotificationResponse)?.userText),
              let antwort = FrageAntwort(frage, wahl) else { return false }
        // iOS hält die App nach einem Knopf nur kurz wach. Die Hintergrundzeit reicht für alle Versuche.
        var zeit = UIBackgroundTaskIdentifier.invalid
        let enden = {
            if zeit != .invalid { UIApplication.shared.endBackgroundTask(zeit) }
            zeit = .invalid
        }
        zeit = UIApplication.shared.beginBackgroundTask(withName: "Antwort an Hubai") { enden() }
        Task {
            await melden(await senden(antwort), frage: frage, inhalt: inhalt)
            fertig()
            enden()
        }
        return true
    }

    /// Wiederholt nur bei fehlender Bestätigung und immer mit derselben Kennung. hubai zählt sie höchstens einmal.
    private static func senden(_ antwort: FrageAntwort) async -> FrageErgebnis {
        var ergebnis = FrageErgebnis.unklar
        for pause in [0, 2, 4] {
            if pause > 0 { try? await Task.sleep(nanoseconds: UInt64(pause) * 1_000_000_000) }
            ergebnis = await post("frage-antworten", antwort.daten(weg: "mitteilung")).map { FrageErgebnis(status: $0.status, antwort: $0.antwort) } ?? .unklar
            if ergebnis != .unklar { break }
        }
        return ergebnis
    }

    private static func post(_ teil: String, _ daten: [String: Any]) async -> (status: Int, antwort: [String: Any])? {
        Verbindung.cookieSetzen()
        var r = URLRequest(url: Verbindung.zentrale.appendingPathComponent(teil), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: daten)
        guard let (d, antwort) = try? await URLSession.shared.data(for: r), let h = antwort as? HTTPURLResponse else { return nil }
        return (h.statusCode, (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:])
    }

    /// Bestätigt: nichts weiter, die Mitteilung ist weg und der Zähler sinkt. Alles andere sagt Hubai ehrlich dazu.
    private static func melden(_ e: FrageErgebnis, frage: Frage, inhalt: UNNotificationContent) async {
        WidgetCenter.shared.reloadAllTimelines()
        let zentrale = UNUserNotificationCenter.current()
        guard e != .gesendet else {
            // hubai hat die Mitteilung schon als erledigt gezählt. Die Zahl kommt von dort, nie geraten.
            if let r = await post("mitteilungen", [:]), r.status == 200, let n = r.antwort["ungelesen"] as? Int, n >= 0 { try? await zentrale.setBadgeCount(n) }
            return
        }
        let neu = UNMutableNotificationContent()
        neu.title = e.titel
        neu.threadIdentifier = inhalt.threadIdentifier
        neu.sound = .default
        if e == .unklar {
            // Dieselbe Frage noch einmal mit denselben Knöpfen. Den Wortlaut verdeckt weiter die Kategorie.
            neu.subtitle = e.hinweis
            neu.body = inhalt.body
            neu.categoryIdentifier = inhalt.categoryIdentifier
            neu.userInfo = inhalt.userInfo
        } else {
            neu.body = e.hinweis
            neu.userInfo = ["link": inhalt.userInfo["link"] as? String ?? "mitteilungen"]
            // Ist die Frage noch offen, verschwindet auch dieser Hinweis mit der Antwort.
            if e != .erledigt, let id = inhalt.userInfo["id"] as? String { neu.userInfo["id"] = id }
        }
        try? await zentrale.add(UNNotificationRequest(identifier: frage.kategorie, content: neu, trigger: nil))
    }

    // MARK: Aufräumen

    /// Stiller Hinweis von hubai: Diese Mitteilungen sind erledigt, egal auf welchem Gerät die Antwort kam.
    static func erledigt(_ ids: [String], zahl: Int?) async {
        await entfernen { ids.contains($0["id"] as? String ?? "") }
        if let zahl, zahl >= 0 { try? await UNUserNotificationCenter.current().setBadgeCount(zahl) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Beim Öffnen der App: Was hubai als erledigt führt, verschwindet, auch wenn der stille Hinweis nie ankam.
    static func aufraeumen() async {
        let zentrale = UNUserNotificationCenter.current()
        let da = await zentrale.deliveredNotifications()
        // Woran eine Rückfrage zu erkennen ist: Die Gruppe kann iOS beim Darstellen als Nachricht ändern, die Daten nicht.
        let istFrage: (UNNotificationContent) -> Bool = { $0.threadIdentifier == "fragen" || $0.userInfo["frage"] != nil || $0.userInfo["wortlaut"] != nil }
        if da.contains(where: { istFrage($0.request.content) }),
           let r = await post("mitteilungen", [:]), r.status == 200, let l = r.antwort["mitteilungen"] as? [[String: Any]] {
            let weg = Set(l.filter { $0["erledigt"] != nil }.compactMap { $0["id"] as? String })
            await entfernen { weg.contains($0["id"] as? String ?? "") }
        }
        // Knöpfe zu verschwundenen Mitteilungen werden nicht mehr gebraucht. Erst ab einer Reihe davon, damit eine Frage,
        // die genau jetzt eintrifft, ihre nicht verliert.
        let noetig = Set(await zentrale.deliveredNotifications().map { $0.request.content.categoryIdentifier })
        let alle = await zentrale.notificationCategories()
        let bleibt = alle.filter { !$0.identifier.hasPrefix(Frage.kategorieAnfang) || noetig.contains($0.identifier) }
        if alle.count - bleibt.count > 20 { zentrale.setNotificationCategories(bleibt) }
    }

    private static func entfernen(_ weg: ([AnyHashable: Any]) -> Bool) async {
        let zentrale = UNUserNotificationCenter.current()
        let ids = await zentrale.deliveredNotifications().filter { weg($0.request.content.userInfo) }.map { $0.request.identifier }
        if !ids.isEmpty { zentrale.removeDeliveredNotifications(withIdentifiers: ids) }
    }
}
