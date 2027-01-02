// Hubai – iPhone-App für Antonius' Hubai-Zentrale (nur im Tailnet erreichbar, Tailscale muss an sein).
// Die Oberfläche kommt von hubai (homeserver/hausmeister/zentrale-lib/hubai-app.js). Diese Hülle gibt ihr,
// was eine Webseite nicht kann: Spracherkennung am iPhone, Face ID + Schlüsselbund fürs Hauptpasswort,
// Teilen-Menü, Dateien ansehen (DateiFenster.swift) und Push-Mitteilungen (APNs). Brücke: window.webkit.messageHandlers.hubai ⇄ window.hubaiNativ().
import UIKit
import WebKit
import Speech
import AVFoundation
import LocalAuthentication
import Security
import SafariServices
import UserNotifications
import CoreLocation
import WidgetKit
import Network

// Gekoppelt: öffentliche Adresse ohne Tailscale, sonst über Tailscale (Gemeinsam/Verbindung.swift)
var ZENTRALE: URL { Verbindung.zentrale }
// Hintergrund = zuletzt gewählte Design-Farbe (kein dunkles oder weißes Aufblitzen beim Start)
let HINTERGRUND: UIColor = {
    if let hx = UserDefaults.standard.string(forKey: "hubaiFarbe"), hx.count == 7, let v = UInt32(hx.dropFirst(), radix: 16) {
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    return Grund.bg.ui(hell: false)
}()
/// Schrift, die auf dieser Farbe lesbar ist (die Designs sind mal hell, mal dunkel)
func schriftAuf(_ farbe: UIColor) -> UIColor {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
    farbe.getRed(&r, green: &g, blue: &b, alpha: nil)
    return 0.299 * r + 0.587 * g + 0.114 * b > 0.6 ? .black : .white
}
let AKZENT = UIColor(red: 0x4C / 255, green: 0x8D / 255, blue: 0xFF / 255, alpha: 1)

/// Push (Antonius 26.11.: „Push-Nachrichten … wenn jetzt was fertig ist, Saugroboter abgeschlossen“).
/// Das Gerät-Token geht über die Brücke an hubai (/z/push-token); hubai schickt die Mitteilungen über APNs.
enum Push {
    static var token: String?
    static var fehler: String?
    static var warten: [(String?, String?) -> Void] = []
    static var sprachstart = Sprachstart()
    static var links: [(id: String, ziel: String)] = []
    static var zurueckgestellt: [(id: String, ziel: String)] = []
    /// Der jüngste Wunsch von ihm selbst. Nur dafür darf sich ein offener Chat oder Safari schließen, nicht für einen alten, der noch wartet.
    static var angetippt: (id: String, um: Date)?
    static func frisch(_ id: String) -> Bool { angetippt.map { $0.id == id && abs($0.um.timeIntervalSinceNow) < 120 } ?? false }
    /// Der eine Wunsch, der hinter der Sperre auf Freigabe wartet. Ältere, die nur auf das Schließen eines Chats warten, zählen nicht mit.
    static var hinterSperre: String?
    static func nachholen() {
        links.append(contentsOf: zurueckgestellt)
        zurueckgestellt.removeAll()
    }
    static func fertig() { let w = warten; warten = []; for f in w { f(token, fehler) } }
}

/// Ziel aus Kontrollzentrum, Kurzbefehl oder Action Button (OeffnenIntent in Gemeinsam/)
enum HubaiStart {
    @MainActor static func oeffnen(_ link: String) { (UIApplication.shared.delegate as? AppDelegate)?.oeffne(link) }
}

@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var window: UIWindow?
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Ältere Versionen haben für den Start einen privaten Schnappschuss abgelegt.
        if let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? FileManager.default.removeItem(at: cache.appendingPathComponent("letzter-bildschirm.png"))
        }
        Werbeblock.shared.vorbereiten()
        UNUserNotificationCenter.current().delegate = self
        // Standort-Bereich: iOS weckt die App beim Kommen/Gehen (auch wenn sie zu ist), der Empfänger muss dann bereitstehen
        _ = Standort.shared
        // Schon erlaubt? Dann Token gleich holen (ändert sich manchmal)
        UNUserNotificationCenter.current().getNotificationSettings { s in
            if s.authorizationStatus == .authorized || s.authorizationStatus == .provisional { DispatchQueue.main.async { application.registerForRemoteNotifications() } }
        }
        let w = UIWindow(frame: UIScreen.main.bounds)
        w.backgroundColor = HINTERGRUND
        // Schritt 1 nativ (Antonius 27.11.): echte iOS-Navigation um den Web-Kern, darin der native Hubai-Chat
        w.rootViewController = HubaiNavigation(rootViewController: HubaiController())
        w.makeKeyAndVisible()
        window = w
        return true
    }
    private var hauptController: HubaiController? { (window?.rootViewController as? UINavigationController)?.viewControllers.first as? HubaiController }
    /// Der Sichtschutz liegt gerade über allem.
    var abgedeckt: Bool { schutz.superview != nil }
    // Sichtschutz: im App-Umschalter keine Passwörter oder Kontostände zeigen
    private let schutz: UIView = {
        let v = UIView(); v.backgroundColor = HINTERGRUND
        v.accessibilityViewIsModal = true
        let l = UILabel(); l.text = "Hubai"; l.textColor = schriftAuf(HINTERGRUND); l.font = .systemFont(ofSize: 28, weight: .bold)
        l.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(l)
        NSLayoutConstraint.activate([l.centerXAnchor.constraint(equalTo: v.centerXAnchor), l.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
        return v
    }()
    func applicationWillResignActive(_ application: UIApplication) {
        hauptController?.pausieren()
        Weckwort.shared.anhalten()
        guard let w = window else { return }
        schutz.frame = w.bounds; schutz.autoresizingMask = [.flexibleWidth, .flexibleHeight]; w.addSubview(schutz)
    }
    func applicationDidBecomeActive(_ application: UIApplication) {
        if let c = hauptController { c.fortsetzen(schutz) } else { schutz.removeFromSuperview() }
        Standort.shared.nachholen()
        WidgetCenter.shared.reloadAllTimelines()
        Weckwort.shared.starten()
        Task { await FrageVersand.aufraeumen() }
    }

    // MARK: Push
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Push.token = deviceToken.map { String(format: "%02x", $0) }.joined(); Push.fehler = nil; Push.fertig()
        (hauptController)?.senden(["art": "push-token", "token": Push.token ?? "", "umgebung": "production"])
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Push.fehler = error.localizedDescription; Push.fertig()
    }
    // Stiller Hinweis von hubai: Mitteilungen zu beantworteten Fragen verschwinden auch hier
    func application(_ application: UIApplication, didReceiveRemoteNotification info: [AnyHashable: Any], fetchCompletionHandler fertig: @escaping (UIBackgroundFetchResult) -> Void) {
        guard let weg = info["erledigt"] as? [String], !weg.isEmpty else { return fertig(.noData) }
        let zahl = info["zahl"] as? Int
        Task { @MainActor in
            await FrageVersand.erledigt(weg, zahl: zahl)
            fertig(.newData)
        }
    }
    // Auch bei offener App oben als Banner zeigen. Sieht er den Chat gerade, schickt hubai normale Antworten gar nicht erst.
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler fertig: @escaping (UNNotificationPresentationOptions) -> Void) {
        // Nur die Zahl am App-Symbol, ohne Text: nie ein leeres Banner
        let leer = n.request.content.title.isEmpty && n.request.content.body.isEmpty
        fertig(leer ? [.badge] : [.banner, .list, .sound, .badge])
        if !leer, n.request.trigger is UNPushNotificationTrigger {
            NotificationCenter.default.post(name: .universumEmpfang, object: nil)
        }
    }
    // Widgets und Kurzbefehle (hubai://sprechen, hubai://kalender, hubai://link/<link>): passende Stelle öffnen
    func application(_ app: UIApplication, open url: URL, options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        guard url.scheme == "hubai" else { return false }
        var link = (url.host ?? "") + url.path
        if link.hasPrefix("link/") { link = String(link.dropFirst(5)).removingPercentEncoding ?? "" }
        if link.isEmpty { link = "start" }
        oeffne(link)
        return true
    }
    func oeffne(_ link: String) {
        guard !link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              link.utf8.count <= 2048, link.rangeOfCharacter(from: .controlCharacters) == nil else { return }
        Push.nachholen()
        // Hinter der Sperre darf nur der erste Wunsch auf Freigabe warten.
        let offen = hauptController?.nimmtWeitereZieleAn == true
        guard offen || (!Push.links.contains(where: { $0.id == Push.hinterSperre }) && !Push.sprachstart.wartet()) else { return }
        Push.sprachstart.verwerfen()
        if Sprachstart.istSprache(link) {
            // Keine automatische Aufnahme hinter einem anderen Auftrag.
            if Push.links.isEmpty { Push.sprachstart.vormerken() }
        } else {
            let id = UUID().uuidString
            Push.links.append((id, link))
            Push.angetippt = (id, Date())
            if !offen { Push.hinterSperre = id }
        }
        hauptController?.weitergeben()
    }
    private var mitteilungen = Set<String>()
    // Antippen: passende Stelle in der App öffnen
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler fertig: @escaping () -> Void) {
        let nachricht = r.notification.request
        let link = nachricht.content.userInfo["link"] as? String ?? "mitteilungen"
        let identitaet = nachricht.identifier + String(r.notification.date.timeIntervalSince1970)
        DispatchQueue.main.async {
            // Antwort auf eine Rückfrage: geht direkt an hubai, die App bleibt zu.
            if FrageVersand.annehmen(r, fertig: fertig) { return }
            defer { fertig() }
            guard r.actionIdentifier == UNNotificationDefaultActionIdentifier,
                  self.mitteilungen.insert(identitaet).inserted else { return }
            self.oeffne(link)
        }
    }
}

/// Verhindert einen Kreis WKUserContentController → Controller.
final class SchwacheBruecke: NSObject, WKScriptMessageHandler {
    weak var ziel: WKScriptMessageHandler?
    init(_ ziel: WKScriptMessageHandler) { self.ziel = ziel }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { ziel?.userContentController(c, didReceive: m) }
}

/// Meldet auch das Ende eines Blatts, bei dem die darunterliegende
/// Seite durchgehend sichtbar bleibt. Vorhandene Delegates bleiben erhalten.
private final class BlattEnde: UIView {
    var entfernt: (() -> Void)?
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil, let melden = entfernt else { return }
        entfernt = nil
        DispatchQueue.main.async { [weak self] in
            self?.removeFromSuperview()
            melden()
        }
    }
}

final class HubaiController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UIScrollViewDelegate {
    // Die App bleibt hochkant; nur der Mediathek-Player/-Browser darf sich drehen (Info.plist erlaubt quer)
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    private var web: WKWebView!
    private let offline = UIView()
    private let offlineTitel = UILabel()
    private let offlineText = UILabel()
    private let tailscale = UIButton()
    private let lade = UIActivityIndicatorView(style: .large)
    private var geladen = false
    private var koppelnVersucht = false
    private var hell = false
    private let startBild = UILabel()
    private var frei = false {
        didSet {
            LiveGeraet.freigabe(frei)   // unter Sichtschutz und Sperre fließt kein Live-Bild
            if !frei { startUniversum?.beenden() }
        }
    }
    fileprivate var nimmtWeitereZieleAn: Bool { aktiv && frei && !verdeckt && !chatSchutz.wartet }
    private var seite = UUID()
    private var rueckmeldungen = Rueckmeldungen()
    private var chatWechsel = false {
        didSet { if chatWechsel { Push.sprachstart.verwerfen() } }
    }
    private var linkLaeuft: String?
    private var zweiterVersuch = Set<String>()
    private var spaeteWiederholung = Set<String>()
    private weak var auffrischen: UIRefreshControl?
    private var navigation: WKNavigation?
    private let beginn = ProcessInfo.processInfo.systemUptime
    private var gemessen = Set<String>()

    private func messen(_ punkt: String) {
        guard gemessen.insert(punkt).inserted else { return }
        let ms = Int((ProcessInfo.processInfo.systemUptime - beginn) * 1000)
        NSLog("Hubai Start %@ %ld ms", punkt, ms)
    }

    private var aktiv: Bool {
        UIApplication.shared.applicationState == .active && UIApplication.shared.isProtectedDataAvailable
    }

    private var chatSchutz = ChatSchutz()

    private func ansichtenSperren() {
        dateiAbbrechen()
        // Das Fenster für den Koppel-Code zeigt nichts Privates. Wer den Code gerade nachsieht, soll ihn hier noch eintippen können.
        if let koppeln = presentedViewController as? KoppelController {
            if koppeln.presentedViewController != nil { koppeln.dismiss(animated: false) }
            return
        }
        // Auch Quick Look, Teilen und weitere Blätter über dem Chat schützen.
        var oben = presentedViewController
        while let vc = oben {
            (vc as? ChatController)?.modell.sperren()
            (vc as? ChatController)?.mikro.abbrechen(auchAbgabe: true)
            (vc as? DateiFenster)?.beenden()
            ChatMedien.shared.schliessen()
            vc.viewIfLoaded?.isUserInteractionEnabled = false
            vc.viewIfLoaded?.isHidden = true
            oben = vc.presentedViewController
        }
        if presentedViewController != nil { dismiss(animated: false) }
    }

    private var frist: UUID?
    private var verdeckt = false
    private func verdecken(_ wert: Bool) {
        if !wert { frist = nil; laedtSelbst = false }
        verdeckt = wert
        web.alpha = wert ? 0 : 1
        web.isUserInteractionEnabled = !wert
        web.accessibilityElementsHidden = wert
        leiste.isHidden = wert || !frei || !leisteAn
        if !wert {
            offline.isHidden = true
            startBildWeg()
            if geladen { lade.stopAnimating() }
            if !leiste.isHidden { messen("Leiste") }
        }
    }

    private var zugangStand = UUID()
    private var rueckkehrPruefen: (() -> Void)?

    private weak var zugangErneut: UIButton?

    private func wiederholungAnbieten(auf schutz: UIView) {
        let knopf = UIButton(configuration: .filled())
        knopf.setTitle("Zugang erneut prüfen", for: .normal)
        knopf.addAction(UIAction { [weak self, weak schutz] _ in
            guard let self, let schutz, schutz.superview != nil, self.aktiv,
                  self.chatSchutz.wartet else { return }
            self.fortsetzen(schutz)
        }, for: .touchUpInside)
        knopf.translatesAutoresizingMaskIntoConstraints = false
        schutz.addSubview(knopf)
        NSLayoutConstraint.activate([
            knopf.centerXAnchor.constraint(equalTo: schutz.centerXAnchor),
            knopf.topAnchor.constraint(equalTo: schutz.centerYAnchor, constant: 36),
            knopf.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        zugangErneut = knopf
        UIAccessibility.post(notification: .layoutChanged, argument: knopf)
    }

    func pausieren() {
        dateiAbbrechen()
        Push.sprachstart.verwerfen()
        dateiFenster?.pausieren()
        ChatMedien.shared.aktiv?.pausieren()
        zugangErneut?.removeFromSuperview()
        rueckkehrPruefen = nil
        chatSchutz.pausieren()
        js("window.hubaiUebergabe?.('pause')")
        deckel.removeFromSuperview()
        deckel.image = nil
        frei = false
        leiste.isUserInteractionEnabled = false
        // Keine alte Universum-Ansicht während der erneuten Zugangsprüfung.
        if let blatt = startUniversum {
            blatt.viewIfLoaded?.isHidden = true
            blatt.dismiss(animated: false)
        }
    }

    func fortsetzen(_ schutz: UIView) {
        zugangErneut?.removeFromSuperview()
        if beendetImHintergrund { beendetImHintergrund = false; selbstLaden() }
        Push.nachholen()
        abgemeldetNachfragen()
        guard chatSchutz.wartet || schutz.superview != nil else {
            // Der Erststart hat sein eigenes Zeitlimit ab didCommit.
            if verdeckt { js("window.hubaiUebergabe?.('erneut')") }
            leiste.isUserInteractionEnabled = frei && aktiv
            weitergeben()
            return
        }
        // Vor dem Codefeld nicht auf die Webseite warten. Sie ist darunter verdeckt.
        if verdeckt, presentedViewController is KoppelController { schutz.removeFromSuperview() }
        let lauf = chatSchutz.beginnen()
        let sperre = chatSchutz.sperre
        func beenden(_ erlaubt: Bool, sperrbild: Bool = false) {
            let aktiv = self.aktiv
            guard let chatBehalten = self.chatSchutz.abschliessen(lauf, stand: sperre, erlaubt: erlaubt, aktiv: aktiv) else { return }
            self.rueckkehrPruefen = nil
            self.zugangErneut?.removeFromSuperview()

            // Die frische Freigabe gilt für die aktuelle Seite. Ein zuvor
            // gesperrter Chat bleibt geschlossen, auch nach neuer Anmeldung.
            self.frei = erlaubt && aktiv

            self.leiste.isUserInteractionEnabled = self.frei
            if !self.frei && !sperrbild {
                self.startBildWeg()
                // Lädt die Seite gerade von selbst neu, dreht sich der Kreisel weiter, bis sie da ist.
                if !self.laedtSelbst {
                    self.lade.stopAnimating()
                    // Keine Eingaben durch automatisches Neuladen verlieren.
                    self.offlineText.text = self.zugangHinweis
                    self.view.bringSubviewToFront(self.offline)
                    self.offline.isHidden = false
                }
                self.js("window.hubaiUebergabe?.('erneut')")
            }
            RueckkehrAnzeige.anwenden(frei: self.frei, sperrbild: sperrbild, behalten: chatBehalten,
                bildEntfernen: {
                    self.deckel.removeFromSuperview()
                    self.deckel.image = nil
                },
                schliessen: self.ansichtenSperren, verdecken: self.verdecken,
                aufdecken: { schutz.removeFromSuperview() })
            self.dateiFenster?.weiter()
            ChatMedien.shared.aktiv?.weiter()
            self.weitergeben()
        }
        // Ein neues Dokument und jede neue Zugangsmeldung entwerten die
        // alte Antwort. Nur Freigabe, sichtbares Schloss oder Zeitlimit beenden.
        var letzte = UUID()
        rueckkehrPruefen = {
            let stand = self.seite
            let zugang = self.zugangStand
            let nr = UUID()
            letzte = nr
            self.web?.evaluateJavaScript("window.hubaiUebergabe?.('rueckkehr')") { ok, _ in
                guard stand == self.seite, zugang == self.zugangStand, nr == letzte, lauf == self.chatSchutz.lauf else { return }
                if self.verdeckt && !self.chatSchutz.wartet && self.aktiv {
                    // Nach dem Zeitlimit nur das Ergebnis der weiterhin aktuellen
                    // Prüfung annehmen. Der geschlossene Chat bleibt geschlossen.
                    guard ok as? Bool == true || ok as? String == "sperrbild" else { return }
                    self.frei = ok as? Bool == true
                    self.verdecken(false)
                    if self.geladen { self.lade.stopAnimating() }
                    self.leiste.isUserInteractionEnabled = self.frei
                    self.weitergeben()
                    return
                }
                if ok as? Bool == true { beenden(true) }
                else if ok as? String == "sperrbild" { beenden(false, sperrbild: true) }
            }
        }
        js("window.hubaiUebergabe?.('aktiv'," + Self.jsText(lauf.uuidString) + ")")
        rueckkehrPruefen?()
        // Die Sitzung wird lokal im Webfenster geprüft. Zwei Sekunden sind
        // nur die Wartezeit bis zur manuellen Wiederholung, keine Freigabe.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard self.chatSchutz.lauf == lauf, self.chatSchutz.wartet else { return }
            // Der Chat hält den Entwurf nur im Speicher. Bei langsamer
            // Antwort bleibt er unter dem Sichtschutz, auch bei der Fotoauswahl.
            if self.aktiv, schutz.superview != nil, self.presentedViewController is ChatController,
               self.chatSchutz.darfVerdecktWarten(lauf, stand: sperre) {
                self.wiederholungAnbieten(auf: schutz)
                return
            }
            beenden(false)
        }
    }

    private func uebergabe(_ art: String, _ wert: String = "", auftrag: String = "", fertig: ((Bool) -> Void)? = nil) {
        // Ein Chat kann schon aus dem laufenden Seitenaufbau kommen.
        guard aktiv, frei, !chatSchutz.wartet, !verdeckt, art == "chat" || geladen else { fertig?(false); return }
        let stand = seite
        let lauf = chatSchutz.lauf
        let sperre = chatSchutz.sperre
        let zugang = zugangStand
        let args = [art, wert, auftrag].map(Self.jsText).joined(separator: ",")
        let skript = "window.hubaiUebergabe && window.hubaiUebergabe(" + args + ")"
        let versuch = Zustellversuch()
        let abschliessen: (Any?) -> Void = { [weak self] ok in
            guard let self else { return }
            if art == "link" {
                // Zustellbestätigungen gehören zum Auftrag, auch über das
                // Zeitlimit und einen Wechsel des Hauptdokuments hinaus.
                if ok as? Bool == true || ok as? String == "verworfen" {
                    _ = versuch.beenden()
                    Push.links.removeAll { $0.id == auftrag }
                    Push.zurueckgestellt.removeAll { $0.id == auftrag }
                    self.zweiterVersuch.remove(auftrag)
                    self.spaeteWiederholung.remove(auftrag)
                    if self.linkLaeuft == auftrag { self.linkLaeuft = nil }
                    self.weitergeben()
                    return
                }
                guard versuch.beenden() else {
                    // Nach dem Zeitlimit kann der erste Aufruf noch scheitern.
                    // Solange er lief, hat die Seite keinen zweiten gestartet.
                    if ok as? String == "spaeter",
                       let i = Push.zurueckgestellt.firstIndex(where: { $0.id == auftrag }),
                       self.spaeteWiederholung.insert(auftrag).inserted {
                        let wartend = Push.zurueckgestellt.remove(at: i)
                        Push.links.append(wartend)
                        self.weitergeben()
                    }
                    return
                }
                guard self.linkLaeuft == auftrag else { return }
                // Ein WebKit-Fehler ist keine Zustellung. Andere Ziele dürfen
                // weiterlaufen, dieser Auftrag bleibt mit derselben ID erhalten.
                if (ok == nil || ok is NSNull || ok as? String == "spaeter" || ok as? String == "wartet"), Push.links.first?.id == auftrag,
                   self.linkLaeuft == auftrag {
                    let link = Push.links.removeFirst()
                    Push.zurueckgestellt.append(link)
                    if ok as? String != "wartet", self.zweiterVersuch.insert(auftrag).inserted {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                            guard let self, let i = Push.zurueckgestellt.firstIndex(where: { $0.id == auftrag }) else { return }
                            let wartend = Push.zurueckgestellt.remove(at: i)
                            Push.links.append(wartend)
                            self.weitergeben()
                        }
                    }
                    self.linkLaeuft = nil
                    self.weitergeben()
                    return
                }
                fertig?(false)
            } else {
                guard self.seite == stand, versuch.beenden() else { return }
                fertig?(ok as? Bool == true && self.aktiv && lauf == self.chatSchutz.lauf &&
                    sperre == self.chatSchutz.sperre && self.chatSchutz.darfOeffnen(
                        zugang, aktuell: self.zugangStand, frei: self.frei, verdeckt: self.verdeckt))
            }
        }
        web.callAsyncJavaScript("return await (" + skript + ")", arguments: [:], in: nil, in: .page) { ergebnis in
            abschliessen(try? ergebnis.get())
        }
        if art == "link" || art == "chat" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { abschliessen(nil) }
        }
    }

    private weak var blattEnde: BlattEnde?

    func weitergeben() {
        if chatWechsel || presentedViewController != nil || !Push.links.isEmpty {
            Push.sprachstart.verwerfen()
        }
        guard geladen, aktiv, frei, !chatSchutz.wartet, !chatWechsel, linkLaeuft == nil else { return }
        Push.hinterSperre = nil
        // Was er gerade angetippt hat, gilt. Ein älterer Wunsch, der noch auf das Schließen eines Chats wartet, legte sich sonst gleich darüber.
        if let t = Push.angetippt, abs(t.um.timeIntervalSinceNow) < 120, let frisch = Push.links.first(where: { $0.id == t.id }), Push.links.count > 1 {
            Push.links = [frisch]
        }
        guard let link = Push.links.first else {
            // Nur einmal übergeben. Weder WebKit-Fehler noch eine erneute
            // Freigabe dürfen eine alte Mikrofonaktivierung nachholen.
            if !verdeckt, let beginn = Push.sprachstart.nehmen() {
                uebergabe("sprachstart", String(beginn), auftrag: UUID().uuidString)
            }
            return
        }
        if let blatt = presentedViewController {
            if link.ziel.hasPrefix("geteilt:"), Push.frisch(link.id), safariSchliessen() { return }
            if let chat = blatt as? ChatController, chatMachtPlatz(chat, link) { return }
            if blattEnde?.superview !== blatt.view {
                let ende = BlattEnde(frame: .zero)
                ende.isUserInteractionEnabled = false
                ende.entfernt = { [weak self] in self?.weitergeben() }
                blattEnde = ende
                blatt.view.addSubview(ende)
            }
            return
        }
        let zugang = zugangStand
        let lauf = chatSchutz.lauf
        linkLaeuft = link.id
        let dokument = seite
        uebergabe("link", link.ziel, auftrag: link.id) { [weak self] _ in
            guard let self, self.linkLaeuft == link.id else { return }
            self.linkLaeuft = nil
            guard Push.links.first?.id == link.id else { return }
            // Nur eine vorübergehende Sperre kommt hier an.
            if dokument != self.seite || zugang != self.zugangStand || lauf != self.chatSchutz.lauf {
                self.weitergeben()
            }
        }
    }
    private var platzGemeldet: String?

    /// Aus dem Safari in der App geteilt: Es geht zu, sonst käme das Geteilte ungesehen dahinter an. Danach geht es hier weiter.
    private func safariSchliessen() -> Bool {
        let traeger: UIViewController = (presentedViewController as? ChatController) ?? self
        guard let s = traeger.presentedViewController as? SFSafariViewController else { return false }
        if s.isBeingDismissed { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.weitergeben() } }
        else { traeger.dismiss(animated: true) { [weak self] in self?.weitergeben() } }
        return true
    }

    /// Er hat eine Mitteilung angetippt, während ein Chat offen ist. Ist es derselbe Chat, lädt er nur neu. Sonst geht er
    /// zu und das Ziel auf. Offen bleibt er nur, wenn dabei etwas verloren ginge. true: Der Wunsch ist damit erledigt.
    private func chatMachtPlatz(_ chat: ChatController, _ link: (id: String, ziel: String)) -> Bool {
        let m = chat.modell
        guard !chat.isBeingDismissed, !chat.isBeingPresented, Push.frisch(link.id) else { return false }
        if link.ziel == (m.imProjekt ? m.id : "chat:" + m.id) {
            Push.links.removeAll { $0.id == link.id }
            Task { await m.laden() }
            weitergeben()
            return true
        }
        let geteilt = link.ziel.hasPrefix("geteilt:")
        if geteilt {
            let nr = String(link.ziel.dropFirst(8))
            let steht = m.geteilt.contains(nr)
            // Hier ist schon etwas angefangen: Es kommt dazu, statt dass er es erst verwerfen muss.
            if steht || (m.entwurfOffen && m.neuesAussehen && !m.ungeklaert && !m.sendet && !m.loescht && !chat.mikro.hoert && !chat.mikro.abgegeben) {
                Push.links.removeAll { $0.id == link.id }
                if !steht { geteiltDazu(chat, nr) }
                weitergeben()
                return true
            }
        }
        guard chat.presentedViewController == nil, !m.entwurfOffen, !m.ungeklaert, !m.sendet, !m.loescht,
              !chat.mikro.hoert, !chat.mikro.abgegeben, !chat.isModalInPresentation else {
            if platzGemeldet != link.id {
                platzGemeldet = link.id
                m.melden(geteilt ? "Schließ diesen Chat, dann kommt das Geteilte." : "Schließ diesen Chat, dann öffnet sich die Mitteilung.", 4)
            }
            return false
        }
        chat.dismiss(animated: true)   // danach ruft das Ende des Blatts wieder hierher
        return false
    }

    /// Geteiltes in den offenen Entwurf legen. Geht etwas schief, wartet es weiter auf hubai und kommt beim nächsten Öffnen.
    private func geteiltDazu(_ chat: ChatController, _ nr: String) {
        Task { [weak self, weak chat] in
            let j = try? await HubaiAPI.post("geteilt", ["aktion": "holen", "id": nr])
            guard let self, let chat, !chat.modell.gesperrt, !chat.isBeingDismissed else { return }
            let m = chat.modell
            guard let j else { return m.melden("Keine Verbindung. Das Geteilte wartet bei Hubai.", 4) }
            let anhaenge = j["anhaenge"] as? [String] ?? [], text = j["text"] as? String ?? ""
            let g = GeteilterInhalt.aus(ids: j["ids"], links: j["links"], anhaenge: anhaenge, infos: j["infos"], text: text)
            guard !g.ids.isEmpty else { return m.melden("Das ist schon gesendet oder nicht mehr da.", 4) }
            m.rueckgabe = SendeRueckgabe(text: text, anhaenge: anhaenge, geteilt: g)
            m.geteiltesDazu(g)
            self.geteiltMelden("hubaiGeteiltDazu", g.ids)
        }
    }
    private func geteiltMelden(_ funktion: String, _ ids: [String]) {
        guard let roh = try? JSONSerialization.data(withJSONObject: ids), let liste = String(data: roh, encoding: .utf8) else { return }
        js("window.\(funktion) && window.\(funktion)(\(liste))")
    }

    // Hülle 6 (Antonius 27.11.: „unten verschoben … oben Hubai hinter der Notch … Gefühl wie ein Browser“)
    private var rand: UIEdgeInsets = .init(top: -1, left: 0, bottom: -1, right: 0)
    private let deckel = UIImageView()  // letztes Bild über der Seite, solange sie mit neuem Stand neu lädt
    // Echte iOS-Leiste unten (Entwurf N1); die Knöpfe schickt die Seite über die Brücke („leiste“)
    private let leiste = HubaiLeiste()
    private var leisteAn = false

    override var preferredStatusBarStyle: UIStatusBarStyle { hell ? .darkContent : .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = HINTERGRUND
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.userContentController.add(SchwacheBruecke(self), name: "hubai")
        cfg.applicationNameForUserAgent = "HubaiApp/2"
        // Feste App-Seite (Antonius 27.11.: „lässt sich immer noch easy verschieben … Gefühl, ich nutze einen Browser“):
        // die Seite weiß schon vor dem ersten Zeichnen, dass sie in der App läuft, und baut sich als feste Oberfläche auf
        cfg.userContentController.addUserScript(WKUserScript(source: "document.documentElement.classList.add('nativ','fest');window.HUBAI_HUELLE=10;window.HUBAI_MIKRO_ID=true;window.HUBAI_EINCHAT=1;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController.addUserScript(WKUserScript(source: "window.HUBAI_UNIVERSUM=1;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // App-gebundene Domain (Info.plist WKAppBoundDomains): erlaubt den Service Worker, der die Oberfläche auf dem iPhone speichert
        if #available(iOS 14.0, *) { cfg.limitsNavigationsToAppBoundDomains = true }
        cfg.userContentController.addUserScript(WKUserScript(source: Uebergabe.skript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: view.bounds, configuration: cfg)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.isOpaque = false
        web.backgroundColor = HINTERGRUND
        web.scrollView.backgroundColor = HINTERGRUND
        web.scrollView.contentInsetAdjustmentBehavior = .never
        // Wie eine App: kein Gummiband, kein seitliches Verschieben, kein Zoomen (Antonius 26.11.)
        web.scrollView.bounces = false
        web.scrollView.alwaysBounceVertical = false
        web.scrollView.alwaysBounceHorizontal = false
        web.scrollView.showsHorizontalScrollIndicator = false
        web.scrollView.isDirectionalLockEnabled = true
        web.scrollView.pinchGestureRecognizer?.isEnabled = false
        // Die Seite selbst bewegt sich nie: nur der Inhalt darin scrollt (wie bei einer echten App)
        web.scrollView.isScrollEnabled = false
        web.scrollView.minimumZoomScale = 1
        web.scrollView.maximumZoomScale = 1
        web.scrollView.delegate = self
        web.allowsLinkPreview = false
        // Kein Safari-Zurückwischen mit Standbild: die Seite wischt selbst (folgt dem Finger)
        web.allowsBackForwardNavigationGestures = false
        if #available(iOS 15.0, *) { web.underPageBackgroundColor = HINTERGRUND }
        web.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
        // WebKit soll bei der Tastatur nichts verschieben oder einrücken: das macht die Seite selbst (hubaiTastatur)
        for n in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification, UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification, UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification] {
            NotificationCenter.default.removeObserver(web!, name: n, object: nil)
        }
        // Keine Browser-Leiste über der Tastatur (Pfeile und „Fertig“)
        TastaturLeiste.entfernen(web)
        deckel.contentMode = .scaleAspectFill
        web.navigationDelegate = self
        web.uiDelegate = self
        if #available(iOS 16.4, *) { web.isInspectable = true }
        view.addSubview(web)
        leiste.isHidden = true
        leiste.alpha = 0
        leiste.tippen = { [weak self] ziel in self?.uebergabe("leiste", ziel) }
        leiste.liveStart = { [weak self] in _ = self?.kugelGespräch() }
        leiste.hubai = { [weak self] in self?.uebergabe("fab") }
        leiste.lang = { [weak self] in self?.uebergabe("lang") }
        leiste.fabMenue = { [weak self] art in self?.uebergabe("fab", art) }
        leiste.verdeckt = { [weak self] in
            guard let oben = self?.presentedViewController, oben is ChatController || oben is KugelGespräch || oben is StartUniversum else { return false }
            return !oben.isBeingPresented && !oben.isBeingDismissed
        }
        view.addSubview(leiste)
        offlineBauen()
        lade.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(lade)
        NSLayoutConstraint.activate([lade.centerXAnchor.constraint(equalTo: view.centerXAnchor), lade.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 48)])
        startBild.frame = view.bounds
        startBild.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Keine privaten Inhalte vor der Freigabe und keine Bildschirmkopie auf der Platte.
        startBild.text = "Hubai"
        startBild.font = .preferredFont(forTextStyle: .largeTitle)
        startBild.textAlignment = .center
        startBild.backgroundColor = HINTERGRUND
        startBild.textColor = schriftAuf(HINTERGRUND)
        lade.color = schriftAuf(HINTERGRUND).withAlphaComponent(0.6)
        view.addSubview(startBild)
        // Kreisel nur, wenn es wirklich dauert
        lade.hidesWhenStopped = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, !self.geladen, self.offline.isHidden else { return }
            self.lade.startAnimating()
            self.view.bringSubviewToFront(self.lade)
        }
        netzBeobachten()
        laden()
        NotificationCenter.default.addObserver(self, selector: #selector(tastatur(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(tastatur(_:)), name: UIResponder.keyboardWillHideNotification, object: nil)
    }

    // MARK: Feste Seite
    // iOS schiebt eine Webseite beim Tippen nach oben, damit das Feld sichtbar ist. In Hubai rückt stattdessen die
    // Eingabe selbst genau über die Tastatur; die Seite bleibt stehen.
    func scrollViewDidScroll(_ s: UIScrollView) { if s.contentOffset != .zero { s.contentOffset = .zero } }
    @objc private func tastatur(_ n: Notification) {
        var hoehe: CGFloat = 0
        if n.name != UIResponder.keyboardWillHideNotification, let r = (n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue {
            let rr = view.convert(r, from: nil)
            hoehe = max(0, view.bounds.maxY - rr.minY)
        }
        let dauer = (n.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double) ?? 0.25
        web.scrollView.contentOffset = .zero
        web.evaluateJavaScript("window.hubaiTastatur && window.hubaiTastatur(\(Int(hoehe.rounded())), \(dauer))")
    }

    // MARK: Notch und Home-Strich
    override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); randMelden(); leisteLegen() }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if startBild.superview != nil { messen("Startbild") }
        weitergeben()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        // ChatController.zu meldet das Ende genau einmal, auch beim Zuziehen.
    }
    /// So weit rückt die Leiste in den Rand am Home-Strich (Antonius 25.12.: „weiter runter, damit da nicht so viel Platz verschwendet wird“).
    private static func tief(_ unten: CGFloat) -> CGFloat { min(18, max(0, unten - 8)) }
    private func leisteLegen() {
        let unten = view.safeAreaInsets.bottom
        let h = leiste.neu ? 64 + max(8, unten - Self.tief(unten)) : HubaiLeiste.gesamt(unten)
        leiste.frame = CGRect(x: 0, y: view.bounds.height - h, width: view.bounds.width, height: h)
    }
    private func js(_ s: String) { web?.evaluateJavaScript(s, completionHandler: nil) }
    static func jsText(_ s: String) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: [s]), let j = String(data: d, encoding: .utf8) else { return "\"\"" }
        return String(j.dropFirst().dropLast())
    }
    override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); randMelden() }
    /// Echte Abstände zu Notch/Dynamic Island und Home-Strich als --n-oben/--n-unten an die Seite
    /// (env(safe-area-inset-*) war in der Webansicht nicht verlässlich: Titel rutschte unter die Notch)
    private func randMelden(erzwingen: Bool = false) {
        guard let web = web else { return }
        let i = view.safeAreaInsets
        guard erzwingen || i != rand else { return }
        rand = i
        let js = "(function(){var s=document.documentElement.style;s.setProperty('--n-oben','\(Int(i.top.rounded()))px');s.setProperty('--n-unten','\(Int(i.bottom.rounded()))px');s.setProperty('--n-tief','\(Int(Self.tief(i.bottom).rounded()))px');})();"
        web.evaluateJavaScript(js, completionHandler: nil)
        // auch für jedes neue Laden schon vor dem ersten Bild
        let uc = web.configuration.userContentController
        let alle = uc.userScripts.filter { !$0.source.contains("--n-oben") }
        uc.removeAllUserScripts()
        for u in alle { uc.addUserScript(u) }
        uc.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    /// Letztes Bild über die Seite legen, bis sie neu geladen ist (kein Aufblitzen beim Update)
    private func deckelAuf(_ fertig: @escaping () -> Void) {
        guard frei, aktiv, !chatSchutz.wartet else { fertig(); return }
        let lauf = chatSchutz.lauf
        let zugang = zugangStand
        let dokument = seite
        web.takeSnapshot(with: WKSnapshotConfiguration()) { bild, _ in
            if let bild, self.aktiv, self.frei, lauf == self.chatSchutz.lauf,
               dokument == self.seite, zugang == self.zugangStand {
                self.deckel.image = bild
                self.deckel.frame = self.web.frame
                self.deckel.alpha = 1
                self.view.addSubview(self.deckel)
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { self.deckelWeg() }
            }
            fertig()
        }
    }
    private func deckelWeg() {
        guard deckel.superview != nil else { return }
        UIView.animate(withDuration: 0.2, animations: { self.deckel.alpha = 0 }) { _ in self.deckel.removeFromSuperview(); self.deckel.image = nil }
    }

    /// still: Ein Versuch von selbst lässt die Hinweisseite stehen, bis Hubai wirklich wieder da ist.
    private func laden(still: Bool = false) {
        neuerVersuch = nil
        if !still { offline.isHidden = true }
        // Noch nicht gekoppelt: einmal von selbst koppeln, solange Tailscale noch geht (Antonius 07.12.: „eine App statt zwei“)
        if Verbindung.schluessel == nil && !koppelnVersucht {
            koppelnVersucht = true
            Task { _ = await Verbindung.automatischKoppeln(name: UIDevice.current.name); await MainActor.run { self.laden() } }
            return
        }
        let los = {
            let anfrage = URLRequest(url: ZENTRALE, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)
            // Gleich merken: Der Abbruch eines älteren Versuchs kommt noch danach an und gilt dann nicht mehr.
            if let neu = self.web.load(anfrage) { self.navigation = neu } else {
                self.laedtSelbst = false
                self.auffrischenBeenden()
                self.startBildWeg()
                self.lade.stopAnimating()
                self.offline.isHidden = false
            }
        }
        if let c = Verbindung.cookie, !Verbindung.ueberTailscale {
            Verbindung.cookieSetzen()
            web.configuration.websiteDataStore.httpCookieStore.setCookie(c) { los() }
        } else { los() }
    }

    // MARK: Funkloch
    private let netz = NWPathMonitor()
    private var neuerVersuch: UUID?
    private var versuche = 0

    private func netzBeobachten() {
        netz.pathUpdateHandler = { [weak self] pfad in
            guard pfad.status == .satisfied else { return }
            DispatchQueue.main.async {
                // Nur nach einem Ladefehler. Eine Sekunde Luft, bis das Netz auch trägt.
                guard let self, self.neuerVersuch != nil else { return }
                self.versuche = 0
                self.spaeterLaden(nach: 1)
            }
        }
        netz.start(queue: .main)
    }
    /// Nach einem Ladefehler geht es von selbst weiter: sobald das Netz zurück ist, sonst in größer werdenden Abständen.
    private func spaeterLaden(nach sekunden: Double) {
        let versuch = UUID()
        neuerVersuch = versuch
        DispatchQueue.main.asyncAfter(deadline: .now() + sekunden) { [weak self] in
            guard let self, self.neuerVersuch == versuch, !self.geladen, !self.offline.isHidden else { return }
            // Ein offener Chat arbeitet selbst weiter. Neu geladen würde er samt Entwurf geschlossen.
            guard self.aktiv, self.presentedViewController == nil else { return self.spaeterLaden(nach: 5) }
            self.versuche += 1
            Verbindung.ueberTailscale = false
            self.laden(still: true)
        }
    }

    @objc private func neuLaden(_ r: UIRefreshControl) {
        auffrischen = r
        if geladen {
            if web.reload() == nil { auffrischenBeenden() }
        } else { laden() }
    }

    private func auffrischenBeenden() {
        if auffrischen != nil { WidgetCenter.shared.reloadAllTimelines() }
        auffrischen?.endRefreshing()
        auffrischen = nil
    }

    private func startBildWeg() {
        guard startBild.superview != nil else { return }
        UIView.animate(withDuration: 0.18, animations: { self.startBild.alpha = 0 }) { _ in self.startBild.removeFromSuperview() }
    }

    private func offlineFaerben(_ farbe: UIColor) {
        offline.backgroundColor = farbe
        offlineTitel.textColor = schriftAuf(farbe)
        offlineText.textColor = schriftAuf(farbe).withAlphaComponent(0.66)
    }

    private func offlineBauen() {
        offlineFaerben(HINTERGRUND)
        offline.frame = view.bounds
        offline.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        offline.isHidden = true
        let titel = offlineTitel
        titel.text = "Hubai ist nicht erreichbar"
        titel.font = UIFontMetrics(forTextStyle: .title2).scaledFont(for: .systemFont(ofSize: 22, weight: .bold))
        titel.adjustsFontForContentSizeCategory = true
        titel.numberOfLines = 0
        titel.textAlignment = .center
        offlineText.text = "Hubai ist gerade nicht erreichbar. Ist das Internet an?"
        offlineText.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(for: .systemFont(ofSize: 15))
        offlineText.adjustsFontForContentSizeCategory = true
        offlineText.numberOfLines = 0
        offlineText.textAlignment = .center
        var k = UIButton.Configuration.filled()
        k.title = "Nochmal versuchen"
        k.baseBackgroundColor = AKZENT
        k.cornerStyle = .large
        k.buttonSize = .large
        let knopf = UIButton(configuration: k, primaryAction: UIAction { [weak self] _ in Verbindung.ueberTailscale = false; self?.ladenZeigen() })
        var t = UIButton.Configuration.plain()
        t.title = "Tailscale öffnen"
        t.baseForegroundColor = AKZENT
        let ts = tailscale
        ts.isHidden = Verbindung.schluessel != nil   // gekoppelt läuft Hubai ohne Tailscale
        ts.configuration = t
        ts.addAction(UIAction { _ in
            if let u = URL(string: "tailscale://") { UIApplication.shared.open(u) { ok in if !ok, let s = URL(string: "https://apps.apple.com/app/tailscale/id1470499037") { UIApplication.shared.open(s) } } }
        }, for: .primaryActionTriggered)
        let stapel = UIStackView(arrangedSubviews: [titel, offlineText, knopf, ts])
        stapel.maximumContentSizeCategory = .accessibilityMedium   // darüber rutschten die Tasten aus dem Bild
        stapel.axis = .vertical
        stapel.alignment = .center
        stapel.spacing = 14
        stapel.setCustomSpacing(24, after: offlineText)
        stapel.translatesAutoresizingMaskIntoConstraints = false
        offline.addSubview(stapel)
        NSLayoutConstraint.activate([
            stapel.centerYAnchor.constraint(equalTo: offline.centerYAnchor),
            stapel.leadingAnchor.constraint(equalTo: offline.leadingAnchor, constant: 32),
            stapel.trailingAnchor.constraint(equalTo: offline.trailingAnchor, constant: -32),
        ])
        view.addSubview(offline)
    }
    private func zeigeOffline(_ e: Error) {
        deckel.removeFromSuperview()
        deckel.image = nil
        let n = e as NSError
        if n.domain == NSURLErrorDomain && n.code == NSURLErrorCancelled {
            laedtSelbst = false
            lade.stopAnimating()
            startBildWeg()
            return
        }
        geladen = false
        // Öffentliche Adresse geht gerade nicht: einmal über Tailscale versuchen
        if Verbindung.schluessel != nil && !Verbindung.ueberTailscale { Verbindung.ueberTailscale = true; laden(still: !offline.isHidden); return }
        laedtSelbst = false
        lade.stopAnimating()
        startBildWeg()
        let ohneNetz = netz.currentPath.status != .satisfied
        tailscale.isHidden = Verbindung.schluessel != nil && ohneNetz   // mit Internet kann es noch über Tailscale gehen
        offlineText.text = (Verbindung.schluessel == nil ? "Dieses iPhone ist noch nicht gekoppelt. Mit Tailscale an koppelt es sich von selbst." : ohneNetz ? "Das iPhone hat gerade kein Internet. Sobald es wieder geht, lädt die App von selbst weiter." : "Hubai ist gerade nicht erreichbar. Sobald es wieder geht, lädt die App von selbst weiter.") + "\n\n(" + e.localizedDescription + ")"
        offline.isHidden = false
        spaeterLaden(nach: min(60, 5 * pow(2, Double(min(versuche, 4)))))
    }

    // MARK: Navigation
    func webView(_ w: WKWebView, didStartProvisionalNavigation n: WKNavigation!) {
        dateiAbbrechen()
        navigation = n
    }

    func webView(_ w: WKWebView, didCommit n: WKNavigation!) {
        if geladen { Push.sprachstart.verwerfen() }
        Sprache.shared.webSeiteBeenden(controller: self)
        ansichtenSperren()
        deckel.removeFromSuperview()
        deckel.image = nil
        seite = UUID()
        verdecken(true)
        geladen = false
        frei = false
        // Der laufende Auftrag wird durch Antwort oder Zeitlimit beendet.
        chatWechsel = false
        rueckmeldungen = Rueckmeldungen()
        leisteAn = false
        leiste.isHidden = true
        leiste.alpha = 0
        zugangZeitlimit()
    }

    // MARK: Neu koppeln
    private var koppelFrageLaeuft = false
    private var koppelGefragt = Date.distantPast

    /// Nach dem Laden, bei jeder Rückkehr und nach jedem Chat: höchstens einmal je Minute, damit „Später“ gilt.
    private func abgemeldetNachfragen() {
        if geladen, abs(koppelGefragt.timeIntervalSinceNow) > 60 { abgemeldetPruefen() }
    }

    /// Eine gespeicherte Seite öffnet sich auch auf einem abgemeldeten iPhone noch. Nur hubai selbst weiß es.
    /// Zwei klare Antworten, dann kommt das Fenster für den Code. Bei einer Störung, ohne Netz oder über Tailscale nie.
    /// Auf der Koppelseite steht die App nur, wenn hubai sie schon dorthin geschickt hat. Das ist die erste Antwort.
    private func abgemeldetPruefen() {
        guard !koppelFrageLaeuft, !(presentedViewController is KoppelController) else { return }
        koppelFrageLaeuft = true
        koppelGefragt = Date()
        let hingeschickt = Self.istKoppelseite(web.url)
        Task { [weak self] in
            var abgemeldet = await Verbindung.abgemeldet()
            if abgemeldet, !hingeschickt {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                abgemeldet = await Verbindung.abgemeldet(nachfrage: true)
            }
            guard let self else { return }
            // Face ID oder ein offenes Blatt gehen vor. Dauert es länger als eine Minute, fragt die nächste Rückkehr erneut.
            var geduld = 30
            while abgemeldet, geduld > 0, !self.aktiv || self.presentedViewController != nil {
                geduld -= 1
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
            self.koppelFrageLaeuft = false
            guard abgemeldet, self.aktiv, self.presentedViewController == nil else { return }
            // „Später“ gilt ab dem Tippen eine Minute, auch wenn das Fenster länger offen stand
            let fenster = KoppelController(spaeter: { [weak self] in self?.koppelGefragt = Date() }) { [weak self] in
                Verbindung.ueberTailscale = false
                self?.js("try { sessionStorage.removeItem('hubai:abgemeldet') } catch {}")   // sonst zeigt die Webseite noch kurz „abgemeldet“
                self?.laden()
            }
            fenster.overrideUserInterfaceStyle = self.overrideUserInterfaceStyle
            self.present(fenster, animated: true)
        }
    }

    private var zugangHinweis: String {
        Self.istKoppelseite(web.url) ? "Dieses iPhone ist in Hubai abgemeldet." : "Der Zugang konnte noch nicht geprüft werden."
    }
    private static func istKoppelseite(_ u: URL?) -> Bool { u?.host == Verbindung.oeffentlich.host && u?.path == "/z/koppeln" }

    private func zugangZeitlimit() {
        let dokument = seite
        let versuch = UUID()
        frist = versuch
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.seite == dokument, self.verdeckt, self.frist == versuch else { return }
            self.frist = nil
            self.laedtSelbst = false
            self.startBildWeg()
            self.lade.stopAnimating()
            self.offlineText.text = self.zugangHinweis
            self.view.bringSubviewToFront(self.offline)
            self.offline.isHidden = false
        }
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        guard n === navigation else { return }
        auffrischenBeenden()
        Push.nachholen()
        geladen = true
        versuche = 0
        if !verdeckt { lade.stopAnimating(); offline.isHidden = true }
        neuerVersuch = nil
        if Verbindung.schluessel == nil, w.url?.host == Verbindung.oeffentlich.host {
            w.configuration.websiteDataStore.httpCookieStore.getAllCookies { cs in
                if let c = cs.first(where: { $0.name == "hubai_geraet" && !$0.value.isEmpty }) { Verbindung.schluessel = c.value; Verbindung.cookieSetzen() }
            }
        } else if Self.istKoppelseite(w.url) { abgemeldetPruefen() } else { abgemeldetNachfragen() }
        randMelden(erzwingen: true)
        weitergeben()
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) {
        guard n === navigation else { return }
        auffrischenBeenden()
        zeigeOffline(e)
    }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) {
        guard n === navigation else { return }
        auffrischenBeenden()
        zeigeOffline(e)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        Push.sprachstart.verwerfen()
        Sprache.shared.webSeiteBeenden(controller: self)
        auffrischenBeenden()
        geladen = false
        frei = false
        seite = UUID()
        rueckmeldungen = Rueckmeldungen()
        chatWechsel = false
        linkLaeuft = nil
        ansichtenSperren()
        deckel.removeFromSuperview()
        deckel.image = nil
        verdecken(true)
        startBildWeg()
        // Nach einer langen Pause räumt iOS die Seite weg, dann lädt sie einfach neu. Passiert es gleich noch einmal, liegt es an der Seite selbst.
        let wiederholt = abs(beendetUm.timeIntervalSinceNow) < 60
        beendetUm = Date()
        if !wiederholt {
            if UIApplication.shared.applicationState == .background { beendetImHintergrund = true } else { selbstLaden() }
            return
        }
        laedtSelbst = false
        lade.stopAnimating()
        offlineText.text = "Die Seite wurde beendet. Bitte lade sie erneut."
        view.bringSubviewToFront(offline)
        offline.isHidden = false
    }
    private var beendetUm = Date.distantPast
    private var beendetImHintergrund = false
    private var laedtSelbst = false   // bis die Seite frei zu sehen ist, das Laden scheitert oder die Prüfung zu lange dauert
    private func selbstLaden() {
        laedtSelbst = true
        ladenZeigen()
    }
    /// Laden mit Kreisel, statt einer leeren Seite
    private func ladenZeigen() {
        lade.startAnimating()
        view.bringSubviewToFront(lade)
        laden()
    }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = a.request.url else { return decisionHandler(.cancel) }
        // „Zurück“ führt nach dem Koppeln nicht wieder auf die Koppelseite
        if a.navigationType == .backForward, Self.istKoppelseite(url) { return decisionHandler(.cancel) }
        if ["tel", "mailto", "sms"].contains(url.scheme ?? "") { UIApplication.shared.open(url); return decisionHandler(.cancel) }
        if a.targetFrame?.isMainFrame == true && !istZentrale(url) && url.scheme != "about" && url.scheme != "blob" && url.scheme != "data" {
            UIApplication.shared.open(url); return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }
    // target=_blank: Dateien aus der Ablage im Datei-Fenster, alles andere in Safari
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if let url = a.request.url {
            if istZentrale(url) && url.path.hasPrefix("/z/datei/") { vorschau(url) } else { UIApplication.shared.open(url) }
        }
        return nil
    }
    // alert/confirm/prompt der Webseite: ohne diese Methoden tut WKWebView nichts (Knöpfe wirkten tot)
    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler fertig: @escaping () -> Void) {
        let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in fertig() })
        present(a, animated: true)
    }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler fertig: @escaping (Bool) -> Void) {
        let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in fertig(false) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in fertig(true) })
        present(a, animated: true)
    }
    func webView(_ w: WKWebView, runJavaScriptTextInputPanelWithPrompt p: String, defaultText t: String?, initiatedByFrame f: WKFrameInfo, completionHandler fertig: @escaping (String?) -> Void) {
        let a = UIAlertController(title: nil, message: p, preferredStyle: .alert)
        a.addTextField { $0.text = t }
        a.addAction(UIAlertAction(title: "Abbrechen", style: .cancel) { _ in fertig(nil) })
        a.addAction(UIAlertAction(title: "OK", style: .default) { _ in fertig(a.textFields?.first?.text) })
        present(a, animated: true)
    }
    private func istZentrale(_ u: URL) -> Bool { Verbindung.istHubai(u) }

    // MARK: Brücke
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard m.frameInfo.isMainFrame, let url = m.frameInfo.request.url,
              url.scheme == "https", istZentrale(url), ["/z", "/z/"].contains(url.path) else { return }
        guard let d = m.body as? [String: Any], let art = d["art"] as? String else { return }
        let id: String?
        if art == "zugang" || (art == "mic-stop" && d["id"] == nil) ||
            (art == "chat-oeffnen" && d["chatId"] == nil) {
            id = nil
        } else {
            guard let auftrag = rueckmeldungen.beginnen(d["id"] as? String) else { return }
            id = auftrag
        }
        switch art {
        case "zugang":
            zugangStand = UUID()
            let erlaubt = d["frei"] as? Bool == true
            let warFrei = frei
            frei = erlaubt && aktiv
            if warFrei && !frei { Push.sprachstart.verwerfen() }
            if frei != warFrei || d["sperrbild"] as? Bool == true { WidgetCenter.shared.reloadAllTimelines() }
            if aktiv && (erlaubt || d["sperrbild"] as? Bool == true) {
                verdecken(false)
                if geladen { lade.stopAnimating() }
            } else {
                let neuVerdeckt = !verdeckt
                verdecken(true)
                if neuVerdeckt { zugangZeitlimit() }
            }
            leiste.isUserInteractionEnabled = frei && aktiv
            if frei { Push.nachholen(); weitergeben() }
            else if d["pause"] as? Bool != true {
                chatSchutz.sperren()
                deckel.removeFromSuperview()
                deckel.image = nil
                if aktiv { ansichtenSperren() }
                else if !erlaubt {
                    (presentedViewController as? ChatController)?.modell.sperren()
                    dateiFenster?.beenden()
                    ChatMedien.shared.schliessen()
                }
            }
            rueckkehrPruefen?()
        case "bedienbar":
            guard frei, aktiv, d["erfolg"] as? Bool == true else { return fehler(id, "Noch nicht bereit") }
            messen("Erster erfolgreicher Tipp")
            antwort(id, [:])
        case "status":
            antwort(id, ["hpGespeichert": Schluessel.vorhanden(), "faceid": LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil), "sprache": true, "version": 14, "push": true, "standort": true, "weckwort": Weckwort.shared.an])
        case "deckel": deckelAuf { self.antwort(id, [:]) }
        case "kopieren":
            UIPasteboard.general.string = d["text"] as? String ?? ""
            antwort(id, [:])
        case "live-stopp":
            // „Stopp“ in der großen Ansicht gilt auch für die Live-Karte im Chat
            if let g = d["geraet"] as? String, LiveSchirm.namen[g] != nil { LiveGeraet.von(g).stopp() }
            antwort(id, [:])
        case "push-anmelden":
            // Fragt beim ersten Mal nach der Erlaubnis, danach kommt nur das Token zurück
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { ok, err in
                guard ok else { return self.antwort(id, ["erlaubt": false, "fehler": err?.localizedDescription ?? "nicht erlaubt"]) }
                DispatchQueue.main.async {
                    Push.warten.append { t, f in if let t = t { self.antwort(id, ["erlaubt": true, "token": t, "umgebung": "production"]) } else { self.fehler(id, f ?? "kein Token") } }
                    UIApplication.shared.registerForRemoteNotifications()
                }
            }
        case "push-stand":
            UNUserNotificationCenter.current().getNotificationSettings { s in
                let st: String
                switch s.authorizationStatus { case .authorized, .provisional, .ephemeral: st = "erlaubt"; case .denied: st = "verboten"; default: st = "offen" }
                let vorschau: String   // Antworten direkt aus der Mitteilung gehen nur bei „entsperrt“ (HubaiPush/FrageMitteilung.swift)
                switch s.showPreviewsSetting { case .always: vorschau = "immer"; case .whenAuthenticated: vorschau = "entsperrt"; default: vorschau = "nie" }
                self.antwort(id, ["stand": st, "token": Push.token ?? "", "vorschau": vorschau])
            }
        case "push-einstellungen":
            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
            antwort(id, [:])
        case "badge":
            let n = d["zahl"] as? Int ?? 0
            if #available(iOS 16.0, *) { UNUserNotificationCenter.current().setBadgeCount(n) } else { UIApplication.shared.applicationIconBadgeNumber = n }
            antwort(id, [:])
        case "standort-stand": antwort(id, Standort.shared.stand())
        case "standort-an": Standort.shared.an(radius: d["radius"] as? Double ?? 150, neuesZuhause: d["hier"] as? Bool ?? false) { erg in self.antwort(id, erg) }
        case "standort-aus": Standort.shared.aus(); antwort(id, Standort.shared.stand())
        case "mic-start", "mic-stop":
            let aufnahme = d["aufnahme"] as? String
            if d["aufnahme"] != nil && aufnahme.flatMap({ UUID(uuidString: $0) }) == nil {
                fehler(id, "Ungültige Aufnahme")
                return
            }
            if art == "mic-start" {
                Sprache.shared.start(controller: self, id: id, aufnahme: aufnahme, dokument: seite)
            } else {
                Sprache.shared.webStopp(controller: self, aufnahme: aufnahme, verwerfen: d["verwerfen"] as? Bool == true)
                antwort(id, [:])
            }
        case "weckwort": Weckwort.shared.an = d["an"] as? Bool ?? true; antwort(id, ["an": Weckwort.shared.an])
        case "stimme":   // Vorlese-Stimme aus den Einstellungen (iphone oder eine Stimme von hubai), dazu: im Sprachmodus dazwischenreden
            Vorleser.wahlMerken(d["wahl"] as? String)
            if let u = d["unterbrechen"] as? Bool { UserDefaults.standard.set(u, forKey: "sprachUnterbrechen") }
            antwort(id, [:])
        case "haptik":
            switch d["stil"] as? String ?? "mittel" {
            case "leicht": UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case "erfolg": UINotificationFeedbackGenerator().notificationOccurred(.success)
            case "fehler": UINotificationFeedbackGenerator().notificationOccurred(.error)
            case "auswahl": UISelectionFeedbackGenerator().selectionChanged()
            default: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
            antwort(id, [:])
        case "aussehen":
            // Hell/Dunkel der App auch für Statusleiste und Hintergrund
            hell = d["hell"] as? Bool ?? false
            var farbe = hell ? Grund.bg.ui(hell: true) : HINTERGRUND
            // Genau die Farbe des Designs (Ozean, Wald …), damit beim Laden und Wechseln nichts aufblitzt
            if let hx = d["farbe"] as? String, hx.count == 7, hx.hasPrefix("#"), let v = UInt32(hx.dropFirst(), radix: 16) {
                farbe = UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
                UserDefaults.standard.set(hx, forKey: "hubaiFarbe")
            }
            overrideUserInterfaceStyle = hell ? .light : .dark
            view.backgroundColor = farbe; web.backgroundColor = farbe; web.scrollView.backgroundColor = farbe
            if #available(iOS 15.0, *) { web.underPageBackgroundColor = farbe }
            view.window?.backgroundColor = farbe
            offlineFaerben(farbe)
            setNeedsStatusBarAppearanceUpdate()
            antwort(id, [:])
        case "leisten-ziel":
            guard frei, aktiv, leisteAn, let x = d["x"] as? Double,
                  let breite = d["breite"] as? Double, breite.isFinite, breite > 0 else {
                return fehler(id, "Kein gültiger Platz")
            }
            let punkt = CGFloat(x / breite) * leiste.bounds.width
            antwort(id, ["ziel": leiste.zielFuerZug(x: punkt) ?? -1])
        case "leiste":
            // Knöpfe der echten Leiste: [{id, titel, symbol, an}], dazu sichtbar und Akzentfarbe
            let roh = d["knoepfe"] as? [[String: Any]] ?? []
            let k = roh.map { LeistenKnopf(id: $0["id"] as? String ?? "", titel: $0["titel"] as? String ?? "", symbol: $0["symbol"] as? String ?? "circle", an: $0["an"] as? Bool ?? false, farbe: UIColor(hubaiHex: $0["farbe"] as? String)) }
            let neu = d["neu"] as? Bool == true
            leiste.setzen(k, akzent: UIColor(hubaiHex: d["akzent"] as? String),
                          hintergrund: UIColor(hubaiHex: d["bg"] as? String), hubai: d["hubai"] as? Int,
                          neu: neu, ruhig: d["ruhig"] as? Bool == true, ziel: d["ziel"] as? Int)
            leisteLegen()
            let sichtbar = (d["sichtbar"] as? Bool ?? true) && (neu || !k.isEmpty)
            if sichtbar != leisteAn {
                leisteAn = sichtbar
                if sichtbar && frei && !verdeckt { leiste.isHidden = false; view.bringSubviewToFront(leiste) }
                UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2, animations: {
                    self.leiste.alpha = sichtbar ? 1 : 0
                }) { fertig in
                    if !self.leisteAn { self.leiste.isHidden = true }
                    else if fertig && sichtbar && !self.leiste.isHidden { self.messen("Leiste") }
                }
            }
            antwort(id, [:])
        case "medien-browser":
            // Mediathek (Hülle 9): seine Links/Suchseiten im Browser in Hubai, „Zur Mediathek“ gibt Adresse + Titel zurück
            let roh = d["seiten"] as? [[String: Any]] ?? []
            let seiten = roh.compactMap { x -> MedienBrowser.Seite? in
                guard let s = x["url"] as? String, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return nil }
                return MedienBrowser.Seite(name: x["name"] as? String ?? (u.host ?? "Seite"), url: u)
            }
            guard !seiten.isEmpty else { return fehler(id, "Kein Link") }
            let modus = d["modus"] as? String ?? "ansehen"
            let zeigen = {
                let vc = MedienBrowser(seiten: seiten, start: d["start"] as? Int ?? 0, modus: modus, akzent: UIColor(hubaiHex: d["akzent"] as? String) ?? AKZENT)
                vc.ergebnis = { [weak self] art, url, titel in self?.senden(["art": art, "url": url, "titel": titel]) }
                self.oberster.present(vc, animated: true)
            }
            // Ansehen: gehört der Link einer App (Netflix, Crunchyroll, ARD …), öffnet ihn die App; sonst randlos in Hubai
            if modus == "ansehen", seiten.count == 1 {
                UIApplication.shared.open(seiten[0].url, options: [.universalLinksOnly: true]) { ok in if !ok { zeigen() } }
            } else { zeigen() }
            antwort(id, [:])
        case "video":
            guard let s = d["url"] as? String, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? "") else { return fehler(id, "Kein Video-Link") }
            MedienPlayer.zeigen(u, titel: d["titel"] as? String ?? "", auf: oberster)
            antwort(id, [:])
        case "chat-oeffnen":
            // Hubai-Chat nativ (Entwurf N3): echter iOS-Bildschirm mit Zurück-Wischen
            let anfrage = id
            guard let chat = Uebergabe.chat(d), !chatWechsel, presentedViewController == nil else {
                if let nr = anfrage { fehler(nr, "Chat nicht verfügbar") }
                return
            }
            chatWechsel = true
            uebergabe("chat") { [weak self] ok in
                guard let self else { return }
                self.chatWechsel = false
                guard ok, self.presentedViewController == nil else {
                    if let nr = anfrage { self.fehler(nr, "Chat gesperrt") }
                    self.js("window.hubaiZurueck && window.hubaiZurueck()")
                    self.weitergeben()
                    return
                }
                self.chatOeffnen(d, chat: chat, anfrage: anfrage)
            }
        case "universum-start":
            // id ist der interne Antwortschlüssel. Die Startseite kennt
            // nur die von Rueckmeldungen.beginnen geprüfte Webnummer.
            guard let id, let webID = d["id"] as? String else { return }
            let ort = StartUniversum.kugel(d, in: web.bounds).map { web.convert($0, to: nil) }
            universumOeffnen(id, webID: webID, ort: ort)
        case "live-start":
            // Blase auf der Seite gedrückt gehalten: gleich das Gespräch, ohne den neuen Chat davor (Antonius 25.12.)
            var ort: CGRect?
            if let x = d["x"] as? Double, let y = d["y"] as? Double, let b = d["b"] as? Double, let h = d["h"] as? Double, b > 0, h > 0 {
                ort = web.convert(CGRect(x: x, y: y, width: b, height: h), to: nil)
            }
            if kugelGespräch(vonSeite: true, ort: ort) { antwort(id, [:]) } else { fehler(id, "Gerade nicht möglich") }
        case "faceid": faceID(grund: d["grund"] as? String ?? "Tresor öffnen", id: id)
        case "hp-merken":
            if let pw = d["passwort"] as? String, !pw.isEmpty, Schluessel.speichern(pw) { antwort(id, [:]) } else { fehler(id, "Merken ging nicht") }
        case "hp-vergessen": Schluessel.loeschen(); antwort(id, [:])
        case "teilen":
            if let s = d["url"] as? String, let u = URL(string: s) { teilen(u, name: d["name"] as? String, id: id) } else { fehler(id, "Adresse fehlt") }
        default: fehler(id, "unbekannt: " + art)
        }
    }
    func senden(_ obj: [String: Any], dokument: UUID? = nil) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let json = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async {
            if let dokument, self.seite != dokument { return }
            self.web.evaluateJavaScript("window.hubaiNativ && window.hubaiNativ(" + json + ")")
        }
    }
    func antwort(_ id: String?, _ obj: [String: Any]) {
        quittieren(id, obj, ok: true)
    }

    func fehler(_ id: String?, _ text: String) {
        quittieren(id, ["fehler": text], ok: false)
    }

    private func quittieren(_ id: String?, _ obj: [String: Any], ok: Bool) {
        guard let id else { return }
        DispatchQueue.main.async {
            guard let nr = self.rueckmeldungen.abschliessen(id) else { return }
            var daten = obj
            daten["id"] = nr
            daten["ok"] = ok
            guard let data = try? JSONSerialization.data(withJSONObject: daten),
                  let json = String(data: data, encoding: .utf8) else { return }
            self.web.evaluateJavaScript("window.hubaiNativ && window.hubaiNativ(" + json + ")")
        }
    }

    // MARK: Face ID + Schlüsselbund
    private func faceID(grund: String, id: String?) {
        guard Schluessel.vorhanden() else { return fehler(id, "Kein Hauptpasswort gemerkt") }
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Abbrechen"
        ctx.localizedFallbackTitle = "Code eingeben"
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: grund) { ok, err in
            if ok, let pw = Schluessel.lesen() { self.antwort(id, ["passwort": pw]) }
            else { self.fehler(id, (err as? LAError)?.code == .userCancel ? "abgebrochen" : (err?.localizedDescription ?? "abgebrochen")) }
        }
    }

    // MARK: Teilen + Vorschau
    private struct DateiStand: Equatable {
        let seite, zugang, lauf, sperre: UUID
        let adresse: URL?
        let chat: Int?
    }
    private var dateiStand: DateiStand? {
        guard nimmtWeitereZieleAn, geladen, !chatWechsel else { return nil }
        let chat = presentedViewController as? ChatController
        if let chat, chat.modell.dateiStand == nil { return nil }
        return DateiStand(seite: seite, zugang: zugangStand, lauf: chatSchutz.lauf,
                          sperre: chatSchutz.sperre, adresse: chat == nil ? web.url : nil,
                          chat: chat?.modell.dateiStand)
    }
    private static let dateiLaedt = "Datei wird geladen …"
    private var dateiAuftrag: UUID?
    private var dateiDownload: URLSessionDownloadTask?
    private func dateiAbbrechen() {
        dateiAuftrag = nil
        dateiDownload?.cancel()
        dateiDownload = nil
    }

    private func holen(_ url: URL, name: String?, id: String?, zeigen: @escaping (URL, UIViewController) -> Void) {
        let oben = oberster
        guard let stand = dateiStand, url.scheme == "https", istZentrale(url),
              !oben.isBeingDismissed, oben.presentedViewController == nil,
              id == nil || oben === self else {
            if id == nil { (presentedViewController as? ChatController)?.modell.melden("Das geht gerade nicht. Bitte versuch es gleich noch einmal.", 4) }
            return fehler(id, "abgebrochen")
        }
        dateiAbbrechen()
        let nr = UUID()
        dateiAuftrag = nr
        let chat = (oben as? ChatController)?.modell
        // Große Videos brauchen. Bis dahin steht im Chat, dass etwas passiert.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            if self?.dateiAuftrag == nr { chat?.melden(Self.dateiLaedt, 120) }
        }
        let fertig: (URL?, String?) -> Void = { [weak oben] datei, fehler in
            DispatchQueue.main.async {
                if chat?.hinweis == Self.dateiLaedt { chat?.hinweis = nil }
                let aktuell = self.dateiAuftrag == nr
                if aktuell {
                    self.dateiAuftrag = nil
                    self.dateiDownload = nil
                }
                // cancel() kann eine bereits eingereihte Antwort nicht mehr aufhalten.
                guard aktuell, self.dateiStand == stand, let oben, self.oberster === oben,
                      !oben.isBeingDismissed, oben.presentedViewController == nil,
                      oben.viewIfLoaded?.window != nil else {
                    // Nur die eigene, noch nicht gezeigte temporäre Kopie verwerfen.
                    if let datei { try? FileManager.default.removeItem(at: datei) }
                    return self.fehler(id, "abgebrochen")
                }
                guard let datei else {
                    if let chat { chat.melden("Die Datei ließ sich nicht laden. Bitte tippe noch einmal darauf.", 4) }
                    else if let id { self.fehler(id, fehler ?? "Laden ging nicht") }
                    else { self.senden(["art": "meldung", "text": fehler ?? "Laden ging nicht"]) }
                    return
                }
                zeigen(datei, oben)
            }
        }
        // lastPathComponent ist bereits dekodiert. Ein wörtliches „%20“ bleibt erhalten.
        let dateiname = (name ?? url.lastPathComponent).replacingOccurrences(of: "/", with: "-")
        dateiDownload = URLSession.shared.downloadTask(with: url) { tmp, antwort, err in
            guard err == nil, let tmp, let http = antwort as? HTTPURLResponse, http.statusCode == 200,
                  !dateiname.isEmpty, dateiname != ".", dateiname != ".." else {
                return fertig(nil, err?.localizedDescription ?? "Laden ging nicht")
            }
            let ordner = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let ziel = ordner.appendingPathComponent(dateiname)
            do { try FileManager.default.moveItem(at: tmp, to: ziel); fertig(ziel, nil) } catch { fertig(nil, error.localizedDescription) }
        }
        dateiDownload?.resume()
    }
    private func teilen(_ url: URL, name: String?, id: String?) {
        holen(url, name: name, id: id) { datei, _ in
            self.teilenZeigen([datei]) { ok in if ok { self.antwort(id, [:]) } else { self.fehler(id, "abgebrochen") } }
        }
    }
    private func teilenZeigen(_ dinge: [Any], fertig: ((Bool) -> Void)? = nil) {
        dateiAbbrechen()
        let vc = UIActivityViewController(activityItems: dinge, applicationActivities: nil)
        let oben = oberster
        vc.popoverPresentationController?.sourceView = oben.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: oben.view.bounds.midX, y: oben.view.bounds.maxY - 80, width: 1, height: 1)
        vc.completionWithItemsHandler = { _, ok, _, _ in fertig?(ok) }
        oben.present(vc, animated: true)
    }

    private weak var startUniversum: StartUniversum?

    private var universumMoeglich: Bool {
        leiste.neu && geladen && nimmtWeitereZieleAn && !chatWechsel &&
        presentedViewController == nil && linkLaeuft == nil && viewIfLoaded?.window != nil
    }

    private func universumOeffnen(_ id: String, webID: String, ort: CGRect?) {
        guard universumMoeglich else { fehler(id, "Gerade nicht möglich"); return }
        chatWechsel = true
        uebergabe("chat", "universum") { [weak self] ok in
            guard let self else { return }
            self.chatWechsel = false
            guard ok, self.universumMoeglich else {
                self.fehler(id, "Startseite nicht bereit")
                self.weitergeben()
                return
            }
            self.view.endEditing(true)
            let ruhig = self.leiste.ruhig || UIAccessibility.isReduceMotionEnabled || ort == nil
            let inhalt = Universum(sichtbar: true, sprache: {},
                uebersicht: { [weak self] in self?.universumZu() },
                einstellungen: { [weak self] in self?.universumZu(einstellungen: true) },
                ohneBewegung: ruhig, zugang: Universum.Bereichszugang(), vonStartseite: true)
            let blatt = StartUniversum(inhalt, ort: ort)
            let dokument = self.seite
            blatt.geschlossen = { [weak self] in
                guard let self, self.seite == dokument else { return }
                self.js("window.hubaiUniversumZu?.(" + Self.jsText(webID) + ")")
            }
            self.startUniversum = blatt
            self.present(blatt, animated: !ruhig) { [weak self, weak blatt] in
                guard let self, let blatt, self.startUniversum === blatt else { return }
                // Pause noch während der Einblendung. UIKit kann dann das
                // erste Schließen ablehnen. Kein unsichtbares Blatt behalten.
                if blatt.viewIfLoaded?.isHidden == true || blatt.zurueckNachStart {
                    if !blatt.isBeingDismissed { blatt.dismiss(animated: false) { [weak self] in self?.weitergeben() } }
                    return
                }
                blatt.einblenden(in: self.viewIfLoaded?.window, freigegeben:
                    self.presentedViewController === blatt && self.seite == dokument &&
                    self.geladen && self.nimmtWeitereZieleAn)
            }
            self.antwort(id, [:])
        }
    }

    private func universumZu(einstellungen: Bool = false) {
        guard let blatt = startUniversum, presentedViewController === blatt,
              !blatt.isBeingDismissed else { return }
        if !blatt.eingeblendet { blatt.zurueckNachStart = true; return }
        let bewegt = !leiste.ruhig && !UIAccessibility.isReduceMotionEnabled && blatt.ort != nil
        blatt.dismiss(animated: bewegt) { [weak self] in
            guard let self else { return }
            if einstellungen { self.uebergabe("leiste", #"{"b":"kikonten"}"#) }
            self.weitergeben()
        }
    }

    /// ort (im Fenster): Kugel auf der Seite, von dort wächst das Gespräch auf. Sonst aus der Leiste.
    @discardableResult
    private func kugelGespräch(vonSeite: Bool = false, ort: CGRect? = nil) -> Bool {
        guard leiste.neu, leisteAn || vonSeite, geladen, nimmtWeitereZieleAn, !chatWechsel,
              presentedViewController == nil, linkLaeuft == nil else { return false }
        chatWechsel = true
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        uebergabe("chat", "live") { [weak self] ok in
            guard let self else { return }
            self.chatWechsel = false
            guard ok, self.leiste.neu, self.leisteAn || vonSeite, self.nimmtWeitereZieleAn,
                  self.presentedViewController == nil else { self.weitergeben(); return }
            self.view.endEditing(true)
            let stil = ChatStil.aus(["neu": true, "chat_ruhig": self.leiste.ruhig], akzent: AKZENT, hintergrund: HINTERGRUND, hell: false)
            let bewegt = !UIAccessibility.isReduceMotionEnabled && !stil.wenigBewegung
            let vc = KugelGespräch(leiste: self.leiste, ort: ort, stil: stil) { [weak self] chat in
                guard let self, let live = self.presentedViewController as? KugelGespräch else { return }
                live.dismiss(animated: bewegt) {
                    // Wie nach dem Gespräch oben: Die Mitschrift steht als Chat da. Über einem Entwurf bleibt die Seite stehen.
                    if let chat { self.uebergabe("chat", "fertig:" + chat) }
                    self.weitergeben()
                }
            }
            self.present(vc, animated: bewegt)
        }
        return true
    }

    // MARK: Nativer Chat (Hülle 8, Entwürfe C1–C5, H1–H5)
    private func chatOeffnen(_ d: [String: Any], chat: String, anfrage: String?) {
        let farbe = UIColor(hubaiHex: d["bg"] as? String) ?? (view.backgroundColor ?? HINTERGRUND)
        let istHell = d["hell"] as? Bool ?? hell
        let stil = ChatStil.aus(d, akzent: UIColor(hubaiHex: d["akzent"] as? String) ?? AKZENT, hintergrund: farbe, hell: istHell)
        var u = ChatUmgebung()
        u.neu = d["neu"] as? Bool == true
        u.oeffnen = { [weak self] url in self?.vorschau(url) }
        u.teilen = { [weak self] url, name in
            guard let self = self else { return }
            if self.istZentrale(url) { self.teilen(url, name: name, id: nil) } else { self.teilenZeigen([url]) }
        }
        u.teilenText = { [weak self] t in self?.teilenZeigen([t]) }
        u.web = { [weak self] url in
            guard let self = self else { return }
            let s = SFSafariViewController(url: url)
            s.preferredControlTintColor = AKZENT
            self.oberster.present(s, animated: true)
        }
        u.gehe = { [weak self] z in
            // Wie eine angetippte Mitteilung: Die Seite sieht selbst nach, was dort gerade wartet.
            if let link = z["link"] as? String {
                self?.dismiss(animated: true) { (UIApplication.shared.delegate as? AppDelegate)?.oeffne(link) }
                return
            }
            guard let self = self, let j = try? JSONSerialization.data(withJSONObject: z), let t = String(data: j, encoding: .utf8) else { return }
            self.dismiss(animated: true) { self.uebergabe("leiste", t) }
        }
        u.schliessen = { [weak self] in self?.dismiss(animated: true) }
        let vc = ChatController(id: chat, titel: d["titel"] as? String ?? "", stil: stil, hintergrund: farbe, hell: istHell, start: d["start"] as? String, umgebung: u)
        // Vorlage oder Angefangenes aus der Seite steht gleich im Feld, gesendet wird es erst mit seinem Tippen.
        // „absenden“: Getippt hat er schon auf der Seite.
        let eingabe = d["eingabe"] as? String ?? "", anhaenge = d["anhaenge"] as? [String] ?? [], hinweis = d["hinweis"] as? String
        if d["absenden"] as? Bool == true, vc.modell.istNeu, !eingabe.isEmpty {
            vc.modell.auftrag = (text: eingabe, sprache: d["sprache"] as? Bool == true)
        } else if !eingabe.isEmpty || !anhaenge.isEmpty || hinweis != nil {
            let g = GeteilterInhalt.aus(ids: d["geteilt"], links: u.neu ? d["geteiltLinks"] : nil, anhaenge: anhaenge, infos: d["geteiltInfos"], text: eingabe)
            vc.modell.rueckgabe = SendeRueckgabe(text: g.ohneLinks(eingabe), anhaenge: anhaenge, grund: hinweis, geteilt: g)
            vc.modell.geteiltesDazu(g)
        }
        vc.modell.kontext = d["kontext"] as? String
        vc.modell.entwurfWeg = { [weak self] in self?.js("window.hubaiEntwurfWeg && window.hubaiEntwurfWeg([])") } // Geteiltes meldet sich selbst
        vc.modell.geteiltWeg = { [weak self] ids in self?.geteiltMelden("hubaiGeteiltWeg", ids) }
        ChatMedien.shared.darf = { (UIApplication.shared.delegate as? AppDelegate)?.abgedeckt != true }
        let chatSeite = seite
        vc.zu = { [weak self] gesperrt in
            guard self?.seite == chatSeite else { return }
            if !gesperrt { self?.js("window.hubaiEntwurfWeg && window.hubaiEntwurfWeg()") }
            self?.js("window.hubaiZurueck && window.hubaiZurueck()")
            DispatchQueue.main.async { self?.weitergeben(); self?.abgemeldetNachfragen() }
        }
        vc.modalPresentationStyle = .pageSheet
        if let s = vc.sheetPresentationController {
            s.detents = [.large()]
            s.prefersGrabberVisible = true
            s.preferredCornerRadius = 24
        }
        let stand = seite
        present(vc, animated: true) { [weak self] in
            guard let self, stand == self.seite, let nr = anfrage else { return }
            self.antwort(nr, [:])
        }
    }
    /// Das Fenster steht sofort da, geladen wird darin (DateiFenster.swift). Im offenen Chat zählt nur dessen eigene Sperre:
    /// Was er dort sieht und antippt, darf er auch öffnen. Geht es trotzdem nicht, steht das da, statt dass nichts passiert.
    private func vorschau(_ url: URL) {
        guard url.scheme == "https", istZentrale(url) else { return }
        let chat = presentedViewController as? ChatController
        var oben = oberster
        if let chat, oben.viewIfLoaded?.window == nil, chat.viewIfLoaded?.window != nil {
            chat.dismiss(animated: false)   // ein Blatt, das schon weg ist, aber noch als offen gilt
            oben = chat
        }
        guard !(oben is DateiFenster) else { return }   // doppelt getippt
        let darf = chat.map { !$0.modell.gesperrt } ?? (dateiStand != nil)
        if darf, !oben.isBeingDismissed {
            dateiAbbrechen()
            let f = DateiFenster(url: url, hell: chat == nil ? hell : oben.traitCollection.userInterfaceStyle == .light,
                                 grund: chat?.view.backgroundColor ?? view.backgroundColor ?? HINTERGRUND) { [weak chatModell = chat?.modell] in
                chatModell?.gesperrt != true && (UIApplication.shared.delegate as? AppDelegate)?.abgedeckt != true
            }
            oben.present(f, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { if !f.erschienen { self.dateiGehtNicht() } }
        } else { dateiGehtNicht() }
    }
    private func dateiGehtNicht() {
        let text = "Die Datei lässt sich gerade nicht öffnen. Bitte versuch es gleich noch einmal."
        if let chat = presentedViewController as? ChatController { chat.modell.melden(text, 4) } else { senden(["art": "meldung", "text": text]) }
    }
    private var dateiFenster: DateiFenster? {
        var v = presentedViewController
        while let vc = v { if let f = vc as? DateiFenster { return f }; v = vc.presentedViewController }
        return nil
    }
}

/// Ohne die Browser-Leiste über der Tastatur (Pfeile hoch/runter und „Fertig“), wie in jeder iPhone-App:
/// die Inhaltsansicht von WKWebView bekommt eine Unterklasse, deren inputAccessoryView leer ist.
enum TastaturLeiste {
    static func entfernen(_ web: WKWebView) {
        guard let inhalt = web.scrollView.subviews.first(where: { String(describing: type(of: $0)).hasPrefix("WKContent") }),
              let basis = object_getClass(inhalt) else { return }
        let name = String(cString: class_getName(basis)) + "_OhneLeiste"
        var klasse: AnyClass? = NSClassFromString(name)
        if klasse == nil, let neu = objc_allocateClassPair(basis, name, 0) {
            let leer: @convention(block) (AnyObject) -> AnyObject? = { _ in nil }
            let sel = #selector(getter: UIResponder.inputAccessoryView)
            if let m = class_getInstanceMethod(UIView.self, sel) {
                class_addMethod(neu, sel, imp_implementationWithBlock(leer), method_getTypeEncoding(m))
                objc_registerClassPair(neu)
                klasse = neu
            } else { objc_disposeClassPair(neu) }
        }
        if let k = klasse { object_setClass(inhalt, k) }
    }
}

/// Hauptpasswort im iPhone-Schlüsselbund (nur dieses Gerät, nur entsperrt). Gelesen wird es nur nach Face ID/Code.
enum Schluessel {
    static let dienst = "de.huntervsrunner.hubai.hauptpasswort"
    static let merker = "hauptpasswortGemerkt"
    private static var basis: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: dienst, kSecAttrAccount as String: "antonius"] }
    static func vorhanden() -> Bool { UserDefaults.standard.bool(forKey: merker) }
    static func speichern(_ pw: String) -> Bool {
        SecItemDelete(basis as CFDictionary)
        var q = basis
        q[kSecValueData as String] = Data(pw.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let ok = SecItemAdd(q as CFDictionary, nil) == errSecSuccess
        UserDefaults.standard.set(ok, forKey: merker)
        return ok
    }
    static func lesen() -> String? {
        var q = basis
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var r: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func loeschen() { SecItemDelete(basis as CFDictionary); UserDefaults.standard.set(false, forKey: merker) }
}

/// Aufnahme für die genaue Erkennung auf hubai (Antonius 10.12.: „bei der Handy-App ist das Sprachmodell gar nicht gut“).
/// Das Mikrofon liefert meist 48 kHz; hubai will 16 kHz mono 16 bit. Die Aufnahme bleibt nur im Speicher.
final class SprachAufnahme {
    private let schloss = NSLock()
    private var toene = Data()
    private var summe: Float = 0
    private var zahl: Float = 0
    private var phase = 0.0
    private var letzter: Int16 = 0
    // Erkennung und WAV wechseln zusammen. Kein Puffer gehört zu zwei Abschnitten.
    private var ziel: SFSpeechAudioBufferRecognitionRequest?
    func verbinden(_ neu: SFSpeechAudioBufferRecognitionRequest?) {
        schloss.lock()
        ziel = neu
        schloss.unlock()
    }

    /// Vom Mikrofon (Audio-Thread): auf 16 kHz bringen (Mittelwert je Schritt) und anhängen
    func anhaengen(_ p: AVAudioPCMBuffer) {
        guard let d = p.floatChannelData?[0], p.format.sampleRate > 0 else { return }
        let n = Int(p.frameLength)
        let schritt = 16000.0 / p.format.sampleRate
        var neu = [Int16]()
        neu.reserveCapacity(Int(Double(n) * schritt) + 4)
        schloss.lock()
        defer { schloss.unlock() }
        ziel?.append(p)
        // Auch bei blockierter Oberfläche bleibt der Speicher begrenzt.
        guard toene.count < 32000 * 600 else { return }
        for i in 0..<n {
            summe += d[i]
            zahl += 1
            phase += schritt
            if phase >= 1 {
                let w = summe / zahl
                letzter = w.isFinite ? Int16(max(-1, min(1, w)) * 32767) : 0
                summe = 0
                zahl = 0
                while phase >= 1 { neu.append(letzter); phase -= 1 }
            }
        }
        neu.withUnsafeBufferPointer { toene.append($0) }
    }

    // Nur der Aufrufer von schneiden liest diese Länge, unmittelbar
    // nach dem Schnitt. Der Mikrofon-Thread schreibt ausschließlich toene.
    private(set) var nutzlaenge = 0
    /// Nach einem laufenden Diktat auch kurze Schlusswörter zur Prüfung retten.
    func schneiden(weiter: SFSpeechAudioBufferRecognitionRequest? = nil, kurzBehalten: Bool = false) -> Data? {
        schloss.lock()
        ziel = weiter
        // Bei 44,1 und 48 kHz kann ein Teil eines Ausgabesamples fehlen.
        // Der bisherige Mittelwert gehört vollständig zum alten Abschnitt.
        if zahl > 0 {
            let w = summe / zahl
            var ende: Int16 = w.isFinite ? Int16(max(-1, min(1, w)) * 32767) : 0
            withUnsafeBytes(of: &ende) { toene.append(contentsOf: $0) }
        }
        summe = 0; zahl = 0; phase = 0
        var t = toene
        toene = Data()
        schloss.unlock()
        nutzlaenge = t.count
        // Der Erkenner benötigt mindestens 300 ms. Das Ende mit Stille
        // auffüllen, keine Sprache aus dem vorherigen Abschnitt wiederholen.
        if kurzBehalten && !t.isEmpty && t.count < 9600 {
            t.append(Data(count: 9600 - t.count))
        }
        guard t.count >= 9600 else { return nil }
        return Self.wav(t)
    }

    func leeren() {
        schloss.lock()
        toene = Data(); summe = 0; zahl = 0; phase = 0
        schloss.unlock()
    }

    /// Alles seit dem letzten Schnitt als WAV, ohne es herauszunehmen (Vorab-Erkennung in einer Sprechpause)
    func kopie() -> Data? {
        schloss.lock()
        let t = toene
        schloss.unlock()
        guard t.count >= 9600 else { return nil }
        return Self.wav(t)
    }

    /// Den Anfang wegnehmen (Unterbrechen im Sprachmodus: davor sprach nur Hubai)
    func vorneWeg(sekunden: Double) {
        schloss.lock()
        let n = min(toene.count, max(0, Int(sekunden * 16000)) * 2)
        if n > 0 { toene = Data(toene.dropFirst(n)) }
        schloss.unlock()
    }

    var sekunden: Double {
        schloss.lock()
        defer { schloss.unlock() }
        return Double(toene.count) / 32000
    }

    static func wav(_ t: Data) -> Data {
        var k = Data()
        func u32(_ v: UInt32) { var w = v.littleEndian; k.append(Data(bytes: &w, count: 4)) }
        func u16(_ v: UInt16) { var w = v.littleEndian; k.append(Data(bytes: &w, count: 2)) }
        k.append(Data("RIFF".utf8)); u32(UInt32(36 + t.count)); k.append(Data("WAVEfmt ".utf8))
        u32(16); u16(1); u16(1); u32(16000); u32(32000); u16(2); u16(16)
        k.append(Data("data".utf8)); u32(UInt32(t.count))
        k.append(t)
        return k
    }
}

/// Je Erkennungsauftrag. Nach einer Pause liefert die Erkennung teils nur das
/// neue Zeitfenster, teils wieder den gesamten Text. Nur getrennte Zeiten verbinden.
private struct DiktatAbschnitt {
    var mitVergleich = false
    private var davor = "" {
        didSet { if davor.isEmpty { saetze = [] } else { saetze.append(aktuell) } }
    }
    private var saetze: [String] = []   // aus denen davor besteht
    private var aktuell = ""
    private var ende: TimeInterval = 0
    private var grenze: TimeInterval = 0
    private var beginn: TimeInterval = 0   // des laufenden Satzes
    private var anfang: TimeInterval = 0   // des ganzen Texts
    private var text: String { davor.isEmpty ? aktuell : davor + " " + aktuell }

    mutating func uebernehmen(_ roh: String, ab: TimeInterval, bis: TimeInterval) -> String {
        func anzahl(_ s: String) -> Int { s.split(whereSeparator: { $0.isWhitespace }).count }
        let neu = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !neu.isEmpty else { return text }
        if ende > 0 && ab > ende && bis > ab {
            davor = text
            grenze = ende
            beginn = ab
        } else if !davor.isEmpty && ab <= grenze {
            // Ältere Teilfassung oder wieder die ganze Aufnahme. Nie die erste Hälfte doppeln.
            if Self.vollstaendig(neu, fuer: text) || Self.ganzeFassung(neu, von: text)
                || (Self.waechst(aktuell, zu: neu) && String(Self.zeichen(neu)).contains(String(Self.zeichen(davor)))) {
                davor = ""
                grenze = 0
                beginn = ab
            } else if Self.nurAus(neu, davor) || Self.stehtIn(neu, davor) {
                return text
            } else if bis > ab ? ab <= anfang + 0.3 : !Self.beginntWie(neu, aktuell) && Self.beginntWie(neu, davor) {
                // Wieder von vorn, aber zusammengezogen („Hausmeister“, „1200“). Nur wenn auch der laufende Satz darin steht.
                guard Self.waechst(aktuell, zu: neu) else { return text }
                davor = ""
                grenze = 0
                beginn = ab
            } else if !Self.waechst(aktuell, zu: neu) {
                // Ohne brauchbare Zeiten: nachgebessert, oder nach der nächsten Pause beginnt noch ein Satz.
                if Self.fremd(neu, zu: aktuell) {
                    davor = text
                    beginn = ab
                } else if anzahl(neu) < anzahl(aktuell) {
                    return text
                }
            }
        } else if !(bis > ab && (ab <= beginn + 0.3 || bis <= ende)) && !Self.stehtIn(neu, aktuell) && Self.fremd(neu, zu: aktuell) {
            // Nach einer Pause kommt teils nur das Neue, ohne oder mit überlappenden Zeiten. Der Satz davor bleibt.
            // Beginnt es nach seinen Zeiten an derselben Stelle, ist es eine Korrektur. Endet es nicht später, ist es nicht neu.
            davor = text
            grenze = max(ende, ab)
            beginn = ab
        } else {
            // Bei einer kürzeren Rohfassung müssen die Wörter des bisherigen
            // Texts noch vorhanden sein. App-Namen und Satzzeichen dürfen die
            // Schreibweise wechseln. Nachgebesserte Ziffern gelten.
            func verbunden(_ s: String) -> String {
                s.lowercased().replacingOccurrences(of: #"\bhub\s+ai\b"#, with: "hubai", options: .regularExpression)
                    .replacingOccurrences(of: #"\btest\s+flight\b"#, with: "testflight", options: .regularExpression)
            }
            if anzahl(neu) < anzahl(aktuell) {
                guard mitVergleich else { return text }
                func vergleich(_ s: String) -> String {
                    verbunden(s).replacingOccurrences(of: #"\d+"#, with: "0", options: .regularExpression)
                }
                guard Self.vollstaendig(vergleich(neu), fuer: vergleich(aktuell)) else { return text }
            } else if mitVergleich && anzahl(neu) == anzahl(aktuell) {
                // Ein getrennter Name darf keine Lücke an anderer Stelle verdecken.
                let alt = verbunden(aktuell), jetzt = verbunden(neu)
                if anzahl(jetzt) < anzahl(alt) && Self.vollstaendig(alt, fuer: jetzt) { return text }
            }
        }
        if aktuell.isEmpty { beginn = ab }
        if davor.isEmpty { anfang = ab }
        aktuell = neu
        ende = max(ende, bis)
        return text
    }

    /// Der Text ohne einen Satz, der gleich danach wortgleich noch einmal kommt. So geht höchstens eine Wiederholung verloren, nie ein Wort.
    /// Ähnliche Sätze bleiben beide: Am Text lässt sich eine Verbesserung nicht von einem zweiten Auftrag unterscheiden.
    /// Das iPhone meldet nach einer Pause manchmal dasselbe noch einmal, oder er hat es zweimal gesagt. Das entscheidet hubai am Ton (nurEinmal).
    /// nil: keine Wiederholung oder mehrere. Dann bleibt alles stehen.
    var einfach: String? {
        guard !saetze.isEmpty else { return nil }
        var liste: [String] = [], doppelt = 0
        for satz in saetze + [aktuell] {
            let neu = Self.genau(satz), lang = Self.woerter(satz).count >= 6
            if lang, Self.genau(liste.joined(separator: " ")) == neu { liste = []; doppelt += 1 }
            else if lang, let letzter = liste.last, Self.genau(letzter) == neu { liste.removeLast(); doppelt += 1 }
            liste.append(satz)
        }
        return doppelt == 1 ? liste.joined(separator: " ") : nil
    }

    /// Hat hubai am Ton dieses Abschnitts genau den einfachen Text gehört, Wort für Wort? Jedes Wort mehr, weniger oder anders heißt nein.
    /// Satzzeichen hinter Wörtern zählen hier nicht, hubai setzt sie anders als das iPhone. Stehen bleibt ohnehin der iPhone-Text.
    /// ohneWort: Sekunden Sprache, zu denen hubai kein Wort hat. Lässt hubai einen gesprochenen Satz aus, sind das viele.
    static func nurEinmal(_ hubai: String, einfach: String, ohneWort: Double?) -> Bool {
        guard let ohneWort, ohneWort >= 0, ohneWort <= 0.3 else { return false }
        func worte(_ s: String) -> [Substring] {
            s.lowercased().split(whereSeparator: { $0.isWhitespace }).map { w in w.lastIndex { !".,!?".contains($0) }.map { w[...$0] } ?? w }
        }
        return worte(hubai) == worte(einfach)
    }

    /// Für den Vergleich der beiden iPhone-Sätze: zeichengleich. Anders sein darf nur der erste Buchstabe in Groß und Klein,
    /// wenn dort ein gewöhnliches Wort ab drei Buchstaben steht, und ein Punkt oder Komma am Ende, nach einer Zahl auch das nicht.
    /// 10 mW ist nicht 10 MW, Test.txt nicht test.txt, eine Frage kein Auftrag.
    private static func genau(_ s: String) -> String {
        let t = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let ende = t.last.map { ".,".contains($0) } == true && t.dropLast().last?.isLetter == true
        let satz = String(ende ? t.dropLast() : t[...]), erstes = satz.prefix { $0 != " " }
        guard erstes.count >= 3, erstes.allSatisfy({ $0.isLetter }), erstes.dropFirst().allSatisfy({ $0.isLowercase }) else { return satz }
        return satz.prefix(1).lowercased() + satz.dropFirst()
    }

    private static func woerter(_ s: String) -> [Substring] {
        s.lowercased().split { !$0.isLetter && !$0.isNumber }
    }

    /// Nur zum Messen doppelter Aufnahmen: die Anzahl der Buchstaben. Kommt das erste Wort in der Mitte noch einmal, je Hälfte.
    /// Gezählt wird beim Abschicken der Aufnahme, also vorläufig. Eine Regel über den endgültigen Text darf sich nicht darauf stützen.
    static func buchstaben(_ s: String) -> String? {
        let w = woerter(s), alle = w.reduce(0) { $0 + $1.count }
        guard alle > 0 else { return nil }
        var vorn = 0
        for i in w.indices {
            let kurz = min(vorn, alle - vorn), lang = max(vorn, alle - vorn)
            if i >= 3, w[i] == w[0], kurz * 10 >= lang * 9 { return "\(vorn),\(alle - vorn)" }
            vorn += w[i].count
        }
        return "\(alle)"
    }

    /// Wie viele Teile (Wörter oder Zeichen) beide in derselben Reihenfolge haben.
    private static func gemeinsam<T: Equatable>(_ a: [T], _ b: [T]) -> Int {
        var zeile = [Int](repeating: 0, count: b.count + 1)
        for x in a {
            var schraeg = 0
            for (j, y) in b.enumerated() {
                let oben = zeile[j + 1]
                zeile[j + 1] = x == y ? schraeg + 1 : max(oben, zeile[j])
                schraeg = oben
            }
        }
        return zeile[b.count]
    }

    /// Nur Buchstaben und Ziffern, damit „Haus Meister“ und „Hausmeister“ gleich sind.
    private static func zeichen(_ s: String) -> [Character] { woerter(s).flatMap { Array($0) } }

    /// Derselbe Satz, nur anders gehört oder geschrieben.
    private static func aehnlich(_ a: String, _ b: String) -> Bool {
        let x = zeichen(a), y = zeichen(b)
        let kurz = min(x.count, y.count), lang = max(x.count, y.count)
        guard kurz > 0 else { return true }
        let anfang = zip(x, y).prefix { $0 == $1 }.count
        return anfang * 2 >= kurz || gemeinsam(x, y) * 5 >= lang * 3
    }

    /// Fängt `neu` mit `satz` an, auch anders gehört oder geschrieben?
    private static func beginntWie(_ neu: String, _ satz: String) -> Bool {
        let a = woerter(satz), b = woerter(neu)
        let x = zeichen(satz), y = Array(zeichen(neu).prefix(x.count))
        return zip(x, y).prefix { $0 == $1 }.count * 2 >= x.count || gemeinsam(x, y) * 10 >= x.count * 7
            || (a.first == b.first && zahlenform(a, b))
    }

    /// Eine verspätete Teilfassung: Mindestens sieben Zehntel davon stehen dort am Stück.
    private static func stehtIn(_ neu: String, _ alt: String) -> Bool {
        let x = zeichen(neu), y = zeichen(alt)
        var zeile = [Int](repeating: 0, count: y.count + 1), laengste = 0
        for a in x {
            for j in stride(from: y.count, to: 0, by: -1) {
                zeile[j] = a == y[j - 1] ? zeile[j - 1] + 1 : 0
                laengste = max(laengste, zeile[j])
            }
        }
        return laengste * 10 >= x.count * 7
    }

    private static func zahlwort(_ w: Substring) -> Bool {
        ["null", "eins", "zwei", "zwo", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "elf", "zwölf"].contains(String(w))
            || ["zehn", "zig", "ßig", "hundert", "tausend", "million", "millionen"].contains { w.hasSuffix($0) }
    }

    /// Aus „zwölf Uhr dreißig“ wird „12:30“: In beiden steht eine Zahl, mindestens einmal in Ziffern.
    private static func zahlenform(_ a: [Substring], _ b: [Substring]) -> Bool {
        func ziffern(_ l: [Substring]) -> Bool { l.contains { $0.contains(where: \.isNumber) } }
        func zahl(_ l: [Substring]) -> Bool { ziffern(l) || l.contains(where: zahlwort) }
        return (ziffern(a) || ziffern(b)) && zahl(a) && zahl(b)
    }

    /// Ein neuer Satz statt einer Korrektur: höchstens ein Viertel der bisherigen Wörter kommt wieder vor, und es ist
    /// auch nicht derselbe Satz in anderer Schreibweise. Im Zweifel und bei ein oder zwei Wörtern gilt es als Korrektur.
    private static func fremd(_ neu: String, zu alt: String) -> Bool {
        let a = woerter(alt), b = woerter(neu)
        return a.count >= 3 && !b.isEmpty && gemeinsam(a, b) * 4 <= a.count && !zahlenform(a, b) && !aehnlich(alt, neu)
    }

    /// Der laufende Satz geht weiter: Mindestens die Hälfte seiner Wörter steht noch da.
    private static func waechst(_ alt: String, zu neu: String) -> Bool {
        let a = woerter(alt), b = woerter(neu)
        return b.count >= a.count && gemeinsam(a, b) * 2 >= a.count
    }

    /// Eine ältere Teilfassung: fast nur Wörter, die davor schon stehen.
    private static func nurAus(_ neu: String, _ davor: String) -> Bool {
        let b = woerter(neu)
        return gemeinsam(woerter(davor), b) * 4 >= b.count * 3
    }

    /// Wieder die ganze Aufnahme, nur mit einzelnen nachgebesserten Wörtern.
    private static func ganzeFassung(_ neu: String, von alt: String) -> Bool {
        let a = woerter(alt), b = woerter(neu)
        return b.count >= a.count && gemeinsam(a, b) * 4 >= a.count * 3
    }

    /// Die zweite Erkennung darf Wörter ergänzen und anders formatieren.
    /// Bei einer Lücke oder widersprüchlichem Wortlaut bleibt das Diktat erhalten.
    static func vollstaendig(_ vorschlag: String, fuer original: String) -> Bool {
        var rest = woerter(vorschlag).makeIterator()
        for gesucht in woerter(original) {
            var fund = false
            while let wort = rest.next() {
                if wort == gesucht { fund = true; break }
            }
            guard fund else { return false }
        }
        return true
    }
}

/// Spracherkennung am iPhone (Deutsch), Zwischenergebnisse und Pegel gehen laufend an die Seite.
/// Seit 10.12.: Das iPhone erkennt weiter selbst (Vorschau beim Reden, Rückfall ohne Netz). Jeder Abschnitt geht zusätzlich
/// als Aufnahme an hubai (/z/erkennen). Das manuelle Diktat prüft die Vollständigkeit vor dem Ersetzen.
final class Sprache {
    static let shared = Sprache()
    /// Ein Anruf, eine andere App, die Sperre oder andere Kopfhörer nehmen das Mikrofon weg. Ohne das hier
    /// liefe nur noch die Anzeige weiter. So endet das Diktat, und was er bis dahin gesagt hat, bleibt erhalten.
    /// Hat er noch nichts gesagt, beginnt die Aufnahme einfach neu: Kopfhörer schalten oft erst jetzt ihr Mikrofon ein.
    private init() {
        let z = NotificationCenter.default
        z.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] n in
            guard let typ = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  typ == AVAudioSession.InterruptionType.began.rawValue else { return }
            self?.unterbrechen()
        }
        z.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.unterbrechen()
        }
        z.addObserver(forName: .AVAudioEngineConfigurationChange, object: motor, queue: nil) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                guard let self, self.laeuftNoch, !self.motor.isRunning else { return }
                if self.neustarts < 2, self.gesamt().isEmpty, self.auslaeufe.isEmpty, self.wartenderTon.isEmpty, self.offen == 0, !self.unterbrochen {
                    self.neustarts += 1
                    self.los(id: nil)
                } else {
                    self.unterbrechen()
                }
            }
        }
    }
    private var unterbrochen = false
    private var neustarts = 0
    /// Er spricht oder soll gleich sprechen. Hört das Mikrofon nur mit, während Hubai redet, regelt das der Sprachmodus.
    private var laeuftNoch: Bool { anfrage != nil && !mithoeren && !nutzerStop && !schliesst && !fertigGemeldet }
    private func unterbrechen() {
        guard laeuftNoch else { return }
        if pauseBeendet {
            // Sprachmodus: keinen halben Satz abschicken, sondern zeigen, dass gerade niemand zuhört
            lauf += 1
            fertigGemeldet = true
            vorabWeg()
            stopIntern()
            melden(["art": "mic", "text": "", "fertig": true, "fehler": "Das Mikrofon wurde unterbrochen. Tippe auf das Mikrofon, dann höre ich wieder zu."])
            return
        }
        unterbrochen = true
        stop()
    }
    private var wachSeit = Date.distantPast
    /// Ohne neue Wörter gilt nach fünf Minuten wieder die normale Sperre.
    private func wach(_ an: Bool) {
        wachSeit = an ? Date() : .distantPast
        Task { @MainActor in Wach.halten("mikrofon", an, hoechstens: 300) }
    }
    private let motor = AVAudioEngine()
    private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    private var aufgabe: SFSpeechRecognitionTask?
    private let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    // Wohin Text und Pegel gehen: an die Seite (Web-Kern) oder an den nativen Chat (Antonius 03.12.: Sprachnachricht im offenen Chat)
    private var melden: ([String: Any]) -> Void = { _ in }
    private var bereit: () -> Void = {}
    private var scheitern: (String) -> Void = { _ in }
    private var text = ""
    private var teilText = ""        // Text vom iPhone im laufenden Abschnitt (die Erkennung endet bei Pausen von selbst)
    private var roh: [String] = []   // Text vom iPhone je fertigem Abschnitt
    private var genau: [Int: String] = [:]   // Text von hubai je Abschnitt, sobald er da ist
    private let aufnahme = SprachAufnahme()
    private var offen = 0            // Abschnitte, die hubai noch prüft
    private var lauf = 0             // zählt die Aufnahmen: Antworten zu einer alten Aufnahme werden verworfen
    private var stoppNr: Int?        // Abschnitt, der beim Stopp schon an hubai ging (der iPhone-Text wird nachgetragen)
    private var schliesst = false    // Mikrofon ist aus, es fehlt nur noch der Text von hubai
    private var warten: Double = 6   // so lange wird am Ende höchstens auf hubai gewartet
    private var nutzerStop = false  // erst wenn er loslässt/stoppt, ist die Nachricht fertig
    private var fertigGemeldet = false
    private var pauseBeendet = false   // Sprachmodus (H4): eine Pause beendet den Satz
    private var letzterPegel = Date.distantPast
    private var weckPausiert = false   // Weckwort schweigt, solange hier das Mikrofon läuft
    // Sprachmodus wie im Auto (Antonius 10.12.): Satzende nach Stille, Vorab-Erkennung, Mithören während Hubai spricht
    private var gesprochen = false          // er hat in dieser Aufnahme schon etwas gesagt
    private var letzteSprache = Date()      // letzter Moment mit neuen Wörtern oder lauter Stimme
    private var rauschen: Float = -60       // Grundpegel in dB: fällt sofort, steigt langsam
    private var wortStand = ""              // erkannte Wörter ohne Satzzeichen (ändern sie sich, spricht er noch)
    private var vorab: (zeit: Date, aufgabe: Task<String?, Never>)?   // Aufnahme, die in einer Sprechpause schon an hubai ging
    private var echoGewuenscht = false      // Echo-Unterdrückung des iPhones einschalten (Unterbrechen per Stimme)
    private var echoAn = false              // … und sie läuft wirklich
    private var mithoeren = false           // Hubai spricht gerade: nur auf fremde Wörter achten
    private var hubaiSagt: () -> String = { "" }
    private var fremdZuvor = 0              // fremde Wörter im vorigen Zwischenstand
    private var vorlauf = 0                 // nach dem Unterbrechen: so viele Wörter am Anfang gehörten noch Hubai
    private var unterbrochenNr: Set<Int> = []   // Abschnitte, die mit einem Unterbrechen begannen (Echo am Anfang möglich)
    private(set) var startNr = 0            // zählt die Starts: Ein abgebrochener Start schaltet das Mikrofon nicht mehr ein
    // Vor der Erlaubnis gibt es noch keine Erkennungsanfrage, die fertigMelden abschließen kann.
    private var mitVergleich = false
    private var startErsetzt: (() -> Void)?
    static let stoppWoerter: Set<String> = ["stopp", "stop", "halt", "warte", "moment", "hubai", "pause", "abbrechen", "genug", "reicht", "ruhe"]

    /// Über Bluetooth würde das offene Mikrofon den Ton auf Telefon-Qualität drücken: Dort wird nur per Tippen unterbrochen
    static var tonUeberBluetooth: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .bluetoothA2DP || $0.portType == .bluetoothHFP || $0.portType == .bluetoothLE }
    }
    /// Wörter, die beim Vorlesen aus Zahlen und Zeichen entstehen („14:30“ wird „vierzehn Uhr dreißig“, „€“ wird „Euro“):
    /// Sie stehen so nicht in Hubais Text, sind beim Mithören aber trotzdem Hubais eigene Stimme.
    private static let leseWoerter: Set<String> = ["euro", "cent", "prozent", "grad", "celsius", "uhr", "komma", "punkt", "zum", "beispiel", "circa",
        "kilometer", "meter", "stunde", "stunden", "minuten", "sekunden", "und", "plus", "minus", "gleich", "pro", "link", "januar", "februar", "märz",
        "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember", "million", "millionen", "milliarde", "milliarden"]
    private static let zahlTeile = ["hundert", "tausend", "zwanzig", "dreißig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig",
        "sieben", "zwölf", "zehn", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sech", "sieb", "acht", "neun", "null", "elf", "ein", "und",
        "sten", "ste", "ten", "te"]
    static func gesprocheneForm(_ w: String) -> Bool {
        if leseWoerter.contains(w) || w.allSatisfy({ $0.isNumber }) { return true }
        var rest = Substring(w)
        while !rest.isEmpty {
            guard let teil = zahlTeile.first(where: { rest.hasPrefix($0) }) else { return false }
            rest = rest.dropFirst(teil.count)
        }
        return true
    }
    /// Nur Buchstaben und Ziffern, klein: zum Vergleichen von Wörtern
    static func nurWoerter(_ t: String) -> String { String(t.lowercased().filter { $0.isLetter || $0.isNumber }) }
    static func woerter(_ t: String) -> [String] { t.lowercased().split(whereSeparator: { !($0.isLetter || $0.isNumber) }).map(String.init) }

    private weak var webBesitzer: HubaiController?
    private var webAufnahme: String?

    func start(controller: HubaiController, id: String?, aufnahme: String?, dokument: UUID) {
        weak var c = controller
        // Auch bereits eingereihte Rückmeldungen behalten die Kennung ihres Starts.
        start(melden: { meldung in
            var daten = meldung
            if let aufnahme { daten["aufnahme"] = aufnahme }
            // Ein Ende ohne Fehler hält die Seite für eine Sprechpause und schaltet das Mikrofon gleich wieder ein.
            if daten["unterbrochen"] as? Bool == true { daten["fehler"] = "Die Aufnahme wurde unterbrochen." }
            c?.senden(daten, dokument: dokument)
        }, bereit: { c?.antwort(id, [:]) }, scheitern: { c?.fehler(id, $0) }, pauseBeendet: false)
        webBesitzer = controller
        webAufnahme = aufnahme
    }

    // Erst bei endgültigem Dokumentwechsel oder Prozessende. Ein abgelehnter
    // Seitenwechsel lässt das Diktat der weiterhin sichtbaren Seite in Ruhe.
    func webSeiteBeenden(controller: HubaiController) {
        guard webBesitzer === controller else { return }
        abbrechen()
    }

    func webStopp(controller: HubaiController, aufnahme: String?, verwerfen: Bool) {
        guard webBesitzer === controller, webAufnahme == aufnahme else { return }
        if verwerfen && aufnahme != nil {
            abbrechen()
        } else if !nutzerStop {
            if !verwerfen && !pauseBeendet { zumPruefenStoppen() }
            else { stop() }
        }
    }
    /// Für den nativen Chat: melden bekommt ["art": "mic"|"pegel", …] wie die Seite
    /// echo: Echo-Unterdrückung an (Sprachmodus). mithoeren: Hubai spricht gerade und nennt hier seinen Text; gemeldet wird
    /// dann nur ["art": "unterbrochen"], sobald Antonius dazwischenredet, und ab da läuft die Aufnahme normal weiter.
    func start(melden: @escaping ([String: Any]) -> Void, bereit: @escaping () -> Void = {}, scheitern: @escaping (String) -> Void = { _ in }, pauseBeendet: Bool = false, echo: Bool = false, mithoeren: (() -> String)? = nil, mitVergleich: Bool = false, startErsetzt: (() -> Void)? = nil) {
        webTrennen()
        self.startErsetzt?()
        self.startErsetzt = startErsetzt
        // Läuft noch eine Aufnahme (oder prüft hubai noch), bekommt sie ihren bisherigen Text als Ergebnis
        if anfrage != nil || (schliesst && !fertigGemeldet) {
            let nurMitgehoert = self.mithoeren
            stopIntern()
            if nurMitgehoert { fertigGemeldet = true } else { fertigMelden() }
        }
        lauf += 1
        self.mitVergleich = mitVergleich
        self.melden = melden; self.bereit = bereit; self.scheitern = scheitern; self.pauseBeendet = pauseBeendet
        echoGewuenscht = echo
        self.mithoeren = mithoeren != nil
        hubaiSagt = mithoeren ?? { "" }
        startNr += 1
        neustarts = 0
        let nr = startNr
        SFSpeechRecognizer.requestAuthorization { st in
            DispatchQueue.main.async {
                guard self.startNr == nr else { return }
                guard st == .authorized else { return self.ende(fehler: "Spracherkennung ist in den Einstellungen aus (Einstellungen → Hubai)", id: nil) }
                AVAudioSession.sharedInstance().requestRecordPermission { ok in
                    guard ok else { return DispatchQueue.main.async { if self.startNr == nr { self.ende(fehler: "Mikrofon ist in den Einstellungen aus (Einstellungen → Hubai)", id: nil) } } }
                    DispatchQueue.main.async { if self.startNr == nr { self.los(id: nil) } }
                }
            }
        }
    }
    private func los(id: String?) {
        startErsetzt = nil
        stopIntern()
        if !weckPausiert { weckPausiert = true; Weckwort.shared.pause() }
        lauf += 1
        text = ""; teilText = ""; roh = []; genau = [:]; offen = 0; nachlaeufeVerwerfen(); lokaleFristVorbei = false; stoppNr = nil; schliesst = false; warten = 6
        nutzerStop = false; fertigGemeldet = false; unterbrochen = false
        gesprochen = false; letzteSprache = Date(); rauschen = -60; wortStand = ""; vorabWeg()
        fremdZuvor = 0; vorlauf = 0; unterbrochenNr = []
        aufnahme.leeren()
        guard let erkenner = erkenner, erkenner.isAvailable else { return ende(fehler: "Spracherkennung gerade nicht verfügbar", id: id) }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: echoGewuenscht ? .default : .measurement, options: [.duckOthers, .defaultToSpeaker, .allowBluetooth])
            try s.setActive(true, options: .notifyOthersOnDeactivation)
            let eingang = motor.inputNode
            // Echo-Unterdrückung (Sprachmodus): Das Mikrofon hört Hubais eigene Stimme dann kaum, er kann dazwischenreden.
            // Geht sie nicht an, läuft alles wie ohne (fremde Wörter werden trotzdem am Text erkannt).
            if eingang.isVoiceProcessingEnabled != echoGewuenscht { try? eingang.setVoiceProcessingEnabled(echoGewuenscht) }
            if eingang.isVoiceProcessingEnabled, #available(iOS 17.0, *) {
                eingang.voiceProcessingOtherAudioDuckingConfiguration = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
            }
            echoAn = eingang.isVoiceProcessingEnabled
            let format = eingang.outputFormat(forBus: 0)
            // Mitten in einem Gerätewechsel gibt es kurz kein Mikrofon. Damit zu starten, beendete die App.
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw NSError(domain: "Hubai", code: 0, userInfo: [NSLocalizedDescriptionKey: "gerade nicht bereit. Bitte noch einmal tippen."])
            }
            eingang.removeTap(onBus: 0)
            eingang.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] puffer, _ in
                self?.aufnahme.anhaengen(puffer)
                self?.pegel(puffer)
            }
            // Bereits der erste Puffer nach dem Motorstart gehört zum ersten Auftrag.
            naechsteAnfrage = anfrageErstellen(erkenner)
            aufnahme.verbinden(naechsteAnfrage)
            motor.prepare()
            try motor.start()
            wach(true)
            neueAufgabe()
            bereit()
        } catch {
            aufnahme.verbinden(nil)
            naechsteAnfrage = nil
            // Mit Echo-Unterdrückung ging das Mikrofon nicht an: einmal ohne versuchen (dann wird nur per Tippen unterbrochen)
            if echoGewuenscht {
                echoGewuenscht = false
                motor.inputNode.removeTap(onBus: 0)
                try? motor.inputNode.setVoiceProcessingEnabled(false)
                return los(id: id)
            }
            ende(fehler: "Mikrofon: " + error.localizedDescription, id: id)
        }
    }
    /// Alles bisher Gesagte: je Abschnitt der Text von hubai, sonst der vom iPhone; dazu der laufende Abschnitt
    private func gesamt() -> String {
        var teile: [String] = []
        for i in 0..<roh.count { teile.append(genau[i] ?? roh[i]) }
        if stoppNr == nil && !schliesst { teile.append(teilText) }
        return teile.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }
    // Vorläufige Apple-Texte können sich noch verändern. Die Serverfassung
    // deshalb erst bei jedem Abgleich bewerten, nie wegen einer Vorschau löschen.
    private var vorschlaege: [Int: String] = [:]
    private var einfach: [Int: String] = [:]   // roh ohne Sätze, die vielleicht nur noch einmal gemeldet wurden
    private var ohneWort: [Int: Double] = [:]   // Sekunden Sprache, zu denen hubai kein Wort hat
    private var teilEinfach: String?            // dasselbe für teilText
    private func abgleichen(_ nr: Int) {
        guard let t = vorschlaege[nr], roh.indices.contains(nr) else { return }
        let woerterHubai = t.split(separator: " ").count
        let woerterIphone = roh[nr].split(separator: " ").count
        let echoVerdacht = unterbrochenNr.contains(nr) && woerterHubai > woerterIphone * 2 + 3
        let passt = pauseBeendet ? (woerterIphone < 8 || woerterHubai * 5 >= woerterIphone * 2)
            : DiktatAbschnitt.vollstaendig(t, fuer: roh[nr])
        genau[nr] = !echoVerdacht && passt ? t : nil
        // Steht am iPhone etwas doppelt und hat hubai es nur einmal gehört, gilt der iPhone-Text ohne die Wiederholung.
        if !pauseBeendet, !passt, let e = einfach[nr], DiktatAbschnitt.nurEinmal(t, einfach: e, ohneWort: ohneWort[nr]) { genau[nr] = e }
    }
    // Bis zur ersten iPhone-Mitschrift bleibt der Abschnitt auf dem Gerät.
    // Verwerfen löscht ihn, beim Abschließen zählt auch verspäteter Ton.
    // Fehlende iPhone-Ergebnisse dürfen nicht stundenlang WAV im RAM
    // halten. Der Dateiname verschwindet vor dem ersten Schreibzugriff.
    // Mit dem letzten Handle (auch bei Prozessende) verschwindet der Inhalt.
    private final class TonAblage {
        private var datei: FileHandle?
        // Feste Blöcke werden wiederverwendet, auch wenn ein sehr alter
        // Abschnitt während des gesamten Gesprächs auf Antwort wartet.
        private let block = 32768
        private var frei = Set<Int>()
        private(set) var ende = 0
        private var stellen: [Int: ([Int], Int)] = [:]
        // Obergrenze nur für *ungeklärten* Ton bei anhaltendem Ausfall.
        // Bei Platzmangel den betroffenen Abschnitt im RAM retten und den
        // Entwurf abschließen, bevor weitere ungesicherte Daten entstehen.
        private let maxBloecke: Int
        init(maxBloecke: Int = 2048) { self.maxBloecke = maxBloecke }
        private var reserve: (nr: Int, ton: Data)?
        var notstopp: Bool { reserve != nil }
        var isEmpty: Bool { stellen.isEmpty && reserve == nil }
        var nummern: [Int] { (Array(stellen.keys) + (reserve.map { [$0.nr] } ?? [])).sorted(by: >) }
        func entfernen(_ nr: Int) {
            if reserve?.nr == nr { reserve = nil; return }
            guard let (seiten, _) = stellen.removeValue(forKey: nr) else { return }
            platzFreigeben(seiten)
            if stellen.isEmpty { datei = nil }
        }
        private func platzFreigeben(_ seiten: [Int]) {
            frei.formUnion(seiten)
            let vorher = ende
            while ende > 0 && frei.remove(ende - 1) != nil { ende -= 1 }
            if ende < vorher { try? datei?.truncate(atOffset: UInt64(ende * block)) }
        }
        func enthaelt(_ nr: Int) -> Bool { stellen[nr] != nil || reserve?.nr == nr }
        func laenge(_ nr: Int) -> Int { reserve?.nr == nr ? (reserve?.ton.count ?? 0) : (stellen[nr]?.1 ?? 0) }
        func ablegen(_ nr: Int, _ wav: Data) throws {
            guard reserve == nil else { throw CocoaError(.fileWriteOutOfSpace) }
            do { try schreiben(nr,wav) }
            catch { reserve = (nr,wav) }
        }
        private func schreiben(_ nr: Int, _ wav: Data) throws {
            guard wav.count <= (maxBloecke - ende + frei.count) * block else { throw CocoaError(.fileWriteOutOfSpace) }
            if datei == nil {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                #if os(iOS)
                // Auch beim Sperren muss dieser bereits offene Deskriptor
                // für das Abschließen noch lesbar sein. Kein Wiederöffnen.
                try Data().write(to: url, options: [.withoutOverwriting, .completeFileProtectionUnlessOpen])
                #else
                try Data().write(to: url, options: .withoutOverwriting)
                #endif
                let h = try FileHandle(forUpdating: url)
                try FileManager.default.removeItem(at: url)
                datei = h
            }
            guard let h = datei else { throw CocoaError(.fileWriteUnknown) }
            var seiten = [Int]()
            do {
                for ab in stride(from: 0, to: wav.count, by: block) {
                    let platz = frei.popFirst() ?? ende
                    if platz == ende { ende += 1 }
                    seiten.append(platz)
                    try h.seek(toOffset: UInt64(platz * block))
                    try h.write(contentsOf: wav[ab..<min(ab + block, wav.count)])
                }
                stellen[nr] = (seiten, wav.count)
            } catch {
                platzFreigeben(seiten)
                throw error
            }
        }
        func holen(_ nr: Int) throws -> Data {
            if let r = reserve, r.nr == nr { reserve = nil; return r.ton }
            guard let (seiten, laenge) = stellen[nr], let h = datei else { throw CocoaError(.fileReadUnknown) }
            var ton = Data()
            ton.reserveCapacity(laenge)
            for platz in seiten {
                let n = min(block, laenge - ton.count)
                try h.seek(toOffset: UInt64(platz * block))
                guard let d = try h.read(upToCount: n), d.count == n else { throw CocoaError(.fileReadUnknown) }
                ton.append(d)
            }
            entfernen(nr)
            return ton
        }
    }
    private var wartenderTon = TonAblage()
    private var zurPruefung: [Int] = []
    private var netzAbbruch = [Int: () -> Void]()
    private var nachpruefung: Int?
    private var fristNr = 0
    private var fristAbgelaufen = false
    private func tonPruefen(_ nr: Int) {
        do { hubaiFragen(nr, try wartenderTon.holen(nr)) }
        catch {
            // Der Inhalt ist beim ersten Lesefehler noch verfügbar.
            do { hubaiFragen(nr, try wartenderTon.holen(nr)) }
            catch { unterbrochen = true }
        }
    }
    private func naechstenTonPruefen() {
        guard nachpruefung == nil, !fertigGemeldet else { return }
        while let nr = zurPruefung.popLast() {
            let vorher = offen
            // Nur unmittelbar benachbarte, bereits lokal abgeschlossene
            // Stücke ohne Worte zusammen prüfen. Keine alte Mitschrift ersetzen.
            var bis = nr
            var groesse = wartenderTon.laenge(nr)
            while let folgt = zurPruefung.last, folgt == bis + 1,
                  !auslaeufe.contains(nr), !auslaeufe.contains(folgt),
                  roh[nr].isEmpty, roh[folgt].isEmpty,
                  groesse + wartenderTon.laenge(folgt) <= 45 * 32000 {
                groesse += wartenderTon.laenge(folgt)
                bis = folgt
                zurPruefung.removeLast()
            }
            if bis == nr { tonPruefen(nr) }
            else {
                var pcm = Data()
                for index in nr...bis {
                    do { pcm.append(try wartenderTon.holen(index).dropFirst(44)) }
                    catch { unterbrochen = true }
                }
                if !pcm.isEmpty { hubaiFragen(nr, SprachAufnahme.wav(pcm)) }
            }
            if offen > vorher {
                nachpruefung = nr
                // Zeitgrenze für einen einzelnen hängenden Netzaufruf.
                // Ein langer Rückstand laufender Prüfungen läuft nicht ab.
                let l = lauf
                DispatchQueue.main.asyncAfter(deadline: .now() + 90) { [weak self] in
                    guard let s = self, s.lauf == l, !s.fertigGemeldet, s.nachpruefung == nr else { return }
                    s.unterbrochen = true
                    // URLSession abbrechen. Erst der reguläre Abschluss
                    // dieses Task gibt den nächsten Netzauftrag frei.
                    s.netzAbbruch[nr]?()
                }
                if schliesst { serverFristStarten() }
                return
            }
        }
    }
    // Nur zusammen mit einem erfolgreichen, leeren Apple-Finale.
    // Eine einzelne Spitze oder ein Gleichanteil reichen nicht aus.
    // Auch ein sehr leises Wort erzeugt einen Wechsel der Lautstärke
    // oder eine zusammenhängende Schwingung. Beides zur Prüfung behalten.
    private func nurGrundrauschen(_ wav: Data) -> Bool {
        guard wav.count > 44 else { return false }
        return wav.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
            let grenze = min(bytes.count, 44 + aufnahme.nutzlaenge)
            var i = 44, minimum = Double.infinity, maximum = 0.0, fenster = 0
            // Ein Ausreißer kann auch genau am Anfang oder Ende liegen.
            // Bei einem Knackser ist der Median der ersten drei Samples
            // unabhängig von dessen Position der unveränderte Grundwert.
            func sample(_ i: Int) -> Int {
                Int(Int16(bitPattern: UInt16(bytes[i]) | (UInt16(bytes[i + 1]) << 8)))
            }
            guard grenze >= 50 else { return true }
            // Nur reines Netzbrummen: in jedem 100-ms-Block müssen mehr
            // als 99,9 % der Energie auf dieselbe Netzfrequenz entfallen.
            // Bei Sprachanteilen, Pausen oder kurzen Resten nachprüfen.
            func netzbrummen(_ hz: Double) -> Bool {
                let anzahl = (grenze - 44) / 2
                guard anzahl >= 1600 else { return false }
                let faktor = 2 * cos(2 * Double.pi * hz / 16000)
                var start = 0
                while start < anzahl {
                    let ab = min(start, anzahl - 1600)
                    var a = 0.0, b = 0.0, energie = 0.0
                    for nr in ab..<(ab + 1600) {
                        let x = Double(sample(44 + 2 * nr))
                        energie += x * x
                        let v = x + faktor * a - b
                        b = a
                        a = v
                    }
                    guard energie > 0, (a*a + b*b - faktor*a*b) > 0.999 * 800 * energie else { return false }
                    start += 1600
                }
                return true
            }
            if netzbrummen(50) || netzbrummen(60) { return true }
            let basis = [sample(44), sample(46), sample(48)].sorted()[1]
            var abweichungen = 0, strukturiert = false
            while i + 1 < grenze {
                // Sehr kurze Reste mit dem letzten vollständigen Fenster
                // auswerten. Kein Nutzsample am Ende überspringen.
                let bis = grenze - i < 480 ? grenze : i + 320
                let anfang = i
                var n = 0, summe = 0.0, quadrate = 0.0, differenzen = 0.0
                var vorher = 0.0
                while i + 1 < bis {
                    let wert = sample(i)
                    if wert != basis { abweichungen += 1 }
                    let v = Double(wert)
                    summe += v
                    quadrate += v * v
                    if n > 0 { differenzen += (v - vorher) * (v - vorher) }
                    vorher = v
                    n += 1
                    i += 2
                }
                if n >= 80 {
                    // Wechselanteil ohne Gleichspannung. Sprachähnliche
                    // Schwingungen sind selbst bei gleichbleibendem Pegel
                    // über benachbarte Samples korreliert. Weißes Rauschen
                    // hat dagegen eine hohe Differenzenergie.
                    let energie = max(0, quadrate - summe * summe / Double(n))
                    // Bei weißem Rauschen ist die Differenzenergie etwa
                    // doppelt so groß wie die Wechselenergie. Bei gemischten
                    // Tönen reicht schon eine Korrelation in einer der beiden
                    // Richtungen. Keine Suche nach einer bestimmten Tonperiode.
                    if energie > Double(n) {
                        if abs(differenzen - 2*energie) > 0.8*energie { strukturiert = true }
                        let mittel = summe / Double(n)
                        for versatz in 2...8 where !strukturiert {
                            var produkt = 0.0
                            for k in versatz..<n {
                                let x = Double(sample(anfang + 2*k)) - mittel
                                let y = Double(sample(anfang + 2*(k-versatz))) - mittel
                                produkt += x*y
                            }
                            if abs(produkt) > 0.42*energie { strukturiert = true }
                        }
                    }
                    if strukturiert && abweichungen > 1 { return false }
                    if energie > 0 && differenzen < 0.30 * energie { return false }
                    let pegel = (energie / Double(n)).squareRoot()
                    maximum = max(maximum, pegel)
                    minimum = min(minimum, pegel)
                    fenster += 1
                }
            }
            if abweichungen <= 1 { return true }
            guard !strukturiert, fenster > 1, maximum <= minimum * 1.6 + 0.25 else { return false }
            // Flattern um höchstens ein Quantisierungsbit, ohne hörbare Nutzdaten.
            if maximum <= 1 && (0..<((grenze - 44) / 2)).allSatisfy({ abs(sample(44 + 2*$0)) <= 1 }) { return true }
            // Normierte Korrelation erkennt auch wiederkehrende Wellenformen
            // bei wechselnder Amplitude. Den Aufwand pro Aufnahme begrenzen.
            let n = (grenze - 44) / 2
            let breite = min(n / 2, 160)
            let werte = (0..<min(n, breite + 1600)).map { Double(sample(44 + 2*$0)) }
            let mittel = werte.prefix(breite).reduce(0,+) / Double(breite)
            let x = werte.prefix(breite).map { $0 - mittel }
            let energie = x.reduce(0) { $0 + $1*$1 }
            if energie > 0 {
                for versatz in 2...(werte.count - breite) {
                    var summe = 0.0, quadrate = 0.0, produkt = 0.0
                    for k in 0..<breite {
                        let y = werte[k+versatz]
                        summe += y
                        quadrate += y*y
                        produkt += x[k]*y
                    }
                    let e = quadrate - summe*summe/Double(breite)
                    if e > 0 && produkt*produkt > 0.49*energie*e { return false }
                }
            }
            return true
        }
    }
    private var stillerRest: Data?
    private var grundrauschen = Set<Int>()
    // Nur ausdrückliches Abschließen per Mikrofontaste oder Pfeil darf Tonreste nachreichen.
    // Fokuswechsel, Sperren, ein Anruf und automatischer Stopp tun das nie.
    private var pruefungAngefordert = false
    func zumPruefenStoppen() {
        guard laeuftNoch else { return }
        pruefungAngefordert = true
        stop()
    }
    private var nachSchnitt = false
    private var leeresFinale = false
    private var abschlussUnklar = false
    private var nachlaeufe: [Int: SFSpeechRecognitionTask] = [:]
    private func nachlaeufeVerwerfen() {
        nachSchnitt = false
        pruefungAngefordert = false
        stillerRest = nil
        grundrauschen.removeAll()
        for stopp in netzAbbruch.values { stopp() }
        netzAbbruch.removeAll()
        wartenderTon = TonAblage()
        zurPruefung.removeAll()
        nachpruefung = nil
        abschlussUnklar = false
        vorschlaege.removeAll()
        einfach.removeAll()
        ohneWort.removeAll()
        teilEinfach = nil
        for auftrag in nachlaeufe.values { auftrag.cancel() }
        nachlaeufe.removeAll()
        auslaeufe.removeAll()
    }
    private var lokaleFristVorbei = false
    private var geplanterWechsel = false
    private var auslaeufe = Set<Int>()
    private var naechsteAnfrage: SFSpeechAudioBufferRecognitionRequest?
    private func anfrageErstellen(_ erkenner: SFSpeechRecognizer) -> SFSpeechAudioBufferRecognitionRequest {
        let a = SFSpeechAudioBufferRecognitionRequest()
        a.shouldReportPartialResults = true
        if erkenner.supportsOnDeviceRecognition { a.requiresOnDeviceRecognition = true }
        a.addsPunctuation = true
        a.taskHint = .dictation
        if mitVergleich { a.contextualStrings = ["Hubai", "Codex", "TestFlight"] }
        return a
    }

    private func abschnittWechseln() {
        guard let erkenner, !nutzerStop, !schliesst else { return }
        if !pauseBeendet && !mithoeren { nachSchnitt = true }
        naechsteAnfrage = anfrageErstellen(erkenner)
        abschnittAbgeben()
        anfrage?.endAudio()
        neueAufgabe()
        if wartenderTon.notstopp {
            unterbrochen = true
            let l = lauf
            DispatchQueue.main.async { [weak self] in
                guard let self, self.lauf == l, self.laeuftNoch else { return }
                self.stop()
            }
        }
    }

    /// Ein Erkennungs-Abschnitt. Endet er von selbst (Pause, Zeitlimit), läuft das Mikrofon weiter und ein neuer beginnt.
    private func neueAufgabe() {
        guard let erkenner = erkenner else { return }
        let a = naechsteAnfrage ?? anfrageErstellen(erkenner)
        naechsteAnfrage = nil
        aufnahme.verbinden(a)
        anfrage = a
        var abschnittFertig = false
        var diktat = DiktatAbschnitt()
        diktat.mitVergleich = mitVergleich
        let l = lauf
        var auslauf: Int?
        // Apple kann einen einzelnen Erkennungsauftrag nach einer Minute beenden.
        // Der Motor läuft während des Wechsels ununterbrochen weiter.
        if !pauseBeendet && !mithoeren {
            DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self, weak a] in
                guard let self, let a, self.lauf == l, self.anfrage === a,
                      self.laeuftNoch, !abschnittFertig else { return }
                let platz = self.roh.count
                let vorher = self.aufgabe
                self.nachSchnitt = true
                self.geplanterWechsel = true
                self.abschnittWechseln()
                self.geplanterWechsel = false
                guard self.roh.count > platz else { abschnittFertig = true; return }
                auslauf = platz
                self.nachlaeufe[platz] = vorher
                self.auslaeufe.insert(platz)
                self.offen += 1
                // Auch bei langsamer Erkennung das alte Finale noch annehmen.
                // Höchstens einen weiteren Abschnitt auf diese Aufgabe warten.
                DispatchQueue.main.asyncAfter(deadline: .now() + 44) { [weak self] in
                    guard let self, self.lauf == l, !abschnittFertig, !self.fertigGemeldet, self.auslaeufe.contains(platz) else { return }
                    abschnittFertig = true
                    self.nachlaeufe[platz]?.cancel()
                    self.unterbrochen = true
                    self.nachlaufBeendet(platz)
                }
            }
        }
        // Neuer Abschnitt: Beim Mithören beginnt die Aufnahme mit ihm neu, damit die Zeiten der Wörter zur Aufnahme passen
        vorlauf = 0; fremdZuvor = 0
        if mithoeren { aufnahme.leeren() }
        aufgabe = erkenner.recognitionTask(with: a) { [weak self] r, e in
            DispatchQueue.main.async {
                guard let self = self, self.lauf == l, !abschnittFertig, !self.fertigGemeldet else { return }
                if let nr = auslauf {
                    guard self.auslaeufe.contains(nr) else { return }
                    // Ein spätes Finale darf nur diesen abgeschlossenen Teil ergänzen.
                    if r?.isFinal == true || e != nil { abschnittFertig = true }
                    if let r, nr < self.roh.count {
                        let transkript = r.bestTranscription
                        let neu = diktat.uebernehmen(transkript.formattedString,
                            ab: transkript.segments.first?.timestamp ?? 0,
                            bis: transkript.segments.last.map { $0.timestamp + $0.duration } ?? 0)
                        if !neu.isEmpty {
                            self.roh[nr] = neu
                            self.einfach[nr] = diktat.einfach
                            if !self.nutzerStop && self.wartenderTon.enthaelt(nr) { self.tonPruefen(nr) }
                            self.abgleichen(nr)
                            self.text = self.gesamt()
                            self.melden(["art": "mic", "text": self.text, "fertig": false, "genau": true])
                        }
                    }
                    if abschnittFertig {
                        // Keine vollständige Schlussfassung belegt: Die Aufnahme
                        // läuft weiter, beim Senden bleibt der Entwurf zur Prüfung.
                        let finale = r?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                        if e == nil, finale?.isEmpty == true, self.roh.indices.contains(nr),
                           self.roh[nr].isEmpty, self.grundrauschen.contains(nr) {
                            self.wartenderTon.entfernen(nr)
                        } else if e != nil || finale?.isEmpty != false || !self.roh.indices.contains(nr) || self.roh[nr].isEmpty {
                            self.unterbrochen = true
                        }
                        self.nachlaufBeendet(nr)
                    }
                    return
                }
                guard !self.schliesst else { return }
                // Hubai spricht: nichts melden, nur prüfen, ob er dazwischenredet (dann geht es gleich normal weiter)
                if let r = r, !self.mithoeren || self.dazwischen(r.bestTranscription) {
                    let transkript = r.bestTranscription
                    if abs(self.wachSeit.timeIntervalSinceNow) > 10 { self.wach(true) }
                    if self.pauseBeendet {
                        self.teilText = self.vorlauf > 0
                            ? transkript.segments.dropFirst(self.vorlauf).map { $0.substring }.joined(separator: " ")
                            : transkript.formattedString
                    } else {
                        self.teilText = diktat.uebernehmen(transkript.formattedString,
                            ab: transkript.segments.first?.timestamp ?? 0,
                            bis: transkript.segments.last.map { $0.timestamp + $0.duration } ?? 0)
                        self.teilEinfach = diktat.einfach
                    }
                    if let nr = self.stoppNr, nr < self.roh.count {
                        self.roh[nr] = self.teilText
                        self.einfach[nr] = self.teilEinfach
                        // Beim Stoppen kann die Serverantwort vor den letzten Wörtern eintreffen.
                        if !self.pauseBeendet { self.abgleichen(nr) }
                    }
                    self.text = self.gesamt()
                    let w = Sprache.nurWoerter(self.teilText)
                    if w != self.wortStand { self.wortStand = w; if !w.isEmpty { self.gesprochen = true; self.letzteSprache = Date() } }
                    if !r.isFinal || !self.nutzerStop { self.melden(["art": "mic", "text": self.text, "fertig": false, "genau": true]) }
                }
                let ende = (r?.isFinal ?? false) || e != nil
                guard ende else { return }
                abschnittFertig = true
                if self.mithoeren {
                    // Abschnitt endet, während Hubai spricht: neu ansetzen und weiter mithören
                    self.anfrage?.endAudio()
                    self.neueAufgabe()
                    return
                }
                if !self.pauseBeendet && (e != nil || r?.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false) {
                    if self.nutzerStop {
                        if self.stillerRest != nil, e == nil, r?.isFinal == true, self.teilText.isEmpty {
                            self.stillerRest = nil
                        } else { self.unterbrochen = true }
                    } else {
                        self.abschlussUnklar = true
                        self.leeresFinale = e == nil && r?.isFinal == true
                    }
                }
                if self.nutzerStop || (self.pauseBeendet && !self.text.trimmingCharacters(in: .whitespaces).isEmpty) {
                    self.abschliessen()
                } else {
                    // Pause: weiter zuhören, neuer Abschnitt hängt sich an
                    self.abschnittWechseln()
                }
            }
        }
    }
    /// Abschnitt zu Ende: Text vom iPhone merken und die Aufnahme dazu an hubai schicken. Hat das iPhone nichts gehört, bleibt sie hier.
    private func abschnittAbgeben() {
        let wav = aufnahme.schneiden(weiter: naechsteAnfrage, kurzBehalten: nachSchnitt)
        guard stoppNr == nil else { return }
        let t = teilText.trimmingCharacters(in: .whitespacesAndNewlines)
        teilText = ""
        vorabWeg()
        // Reserviere auch bei noch ausstehender Vorschau einen festen Platz.
        let unklar = abschlussUnklar, leer = leeresFinale
        abschlussUnklar = false
        leeresFinale = false
        // Digitale Stille im gesamten WAV-Nutzteil ist kein verlorener Satz.
        // Bei vorhandenen Samples lieber einen unsicheren Entwurf behalten.
        if t.isEmpty, let wav, wav.count > 44, wav.dropFirst(44).allSatisfy({ $0 == 0 }) { return }
        // Mit kurzBehalten bedeutet nil, dass kein einziges Sample vorlag.
        if nachSchnitt && t.isEmpty && wav == nil { return }
        if unklar && leer && t.isEmpty, let wav, nurGrundrauschen(wav) { return }
        if unklar { unterbrochen = true }
        let nachpruefen = unklar && nachSchnitt && wav != nil
        guard !t.isEmpty || geplanterWechsel || nachpruefen else { return }
        roh.append(t)
        einfach[roh.count - 1] = teilEinfach
        teilEinfach = nil
        if vorlauf > 0 { unterbrochenNr.insert(roh.count - 1) }
        if let wav {
            let nr = roh.count - 1
            if t.isEmpty {
                if nurGrundrauschen(wav) { grundrauschen.insert(nr) }
                do { try wartenderTon.ablegen(nr, wav) }
                catch { unterbrochen = true }
            }
            else if !nutzerStop || pauseBeendet || pruefungAngefordert { hubaiFragen(nr, wav) }
        }
    }
    /// vorab: Die Aufnahme ging in der Sprechpause schon an hubai; kam danach nichts mehr dazu, zählt dieses Ergebnis (spart die Wartezeit)
    private func hubaiFragen(_ nr: Int, _ wav: Data, vorab v: Task<String?, Never>? = nil) {
        let l = lauf
        let sek = Double(wav.count) / 32000
        offen += 1
        // Gemessen am 10.12. auf hubai: 15 s Sprache brauchen 3,6 s, 30 s brauchen 7 s, 60 s brauchen 12 s. Ohne Netz kommt der Fehler sofort.
        warten = max(warten, min(40, 6 + sek * 0.35))
        let buchstaben = !pauseBeendet && roh.indices.contains(nr) ? DiktatAbschnitt.buchstaben(roh[nr]) : nil
        let netz = Task {
            var t: String? = nil, ohne: Double? = nil
            if let v = v { t = await v.value }
            if !Task.isCancelled, (t ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let antwort = await HubaiAPI.erkennen(wav, zeit: min(60, 10 + sek * 0.5), buchstaben: buchstaben)
                t = antwort?.text
                ohne = antwort?.ohneWort
            }
            let ergebnis = t, sekunden = ohne
            DispatchQueue.main.async { self.hubaiAntwort(l, nr, ergebnis, ohneWort: sekunden) }
        }
        netzAbbruch[nr] = { netz.cancel() }
    }
    private func vorabWeg() {
        vorab?.aufgabe.cancel()
        vorab = nil
    }
    /// Sprachmodus, wie im Auto: 1,3 s Stille nach dem Sprechen beenden den Satz. Schon nach 0,5 s geht die Aufnahme vorab an hubai.
    /// „Stille“ heißt: keine neuen Wörter und der Pegel liegt nicht deutlich über dem Grundrauschen.
    private func stilleMessen(_ db: Float) {
        guard pauseBeendet, !mithoeren, anfrage != nil, !nutzerStop, !schliesst else { return }
        rauschen = db < rauschen ? db : min(db, rauschen + 0.25)
        if db > max(rauschen + 9, -50) { letzteSprache = Date() }
        guard gesprochen else { return }
        let still = Date().timeIntervalSince(letzteSprache)
        if still >= 1.3 {
            stop()
        } else if still >= 0.5, stoppNr == nil, vorab.map({ $0.zeit < letzteSprache }) ?? true, let wav = aufnahme.kopie() {
            vorab?.aufgabe.cancel()
            let sek = Double(wav.count) / 32000
            vorab = (zeit: Date(), aufgabe: Task<String?, Never> { await HubaiAPI.erkennen(wav, zeit: min(60, 10 + sek * 0.5))?.text })
        }
    }
    /// Hubai spricht und das Mikrofon hört mit. Wörter aus Hubais eigenem Text sind Echo. Zwei fremde Wörter (über zwei
    /// Zwischenstände hinweg) oder ein klares „Stopp“, „Warte“, „Hubai“ heißen: Er redet dazwischen. Dann zählt alles ab
    /// seinem ersten Wort als neue Nachricht, und die Aufnahme davor (nur Hubais Stimme) fällt weg.
    private func dazwischen(_ t: SFTranscription) -> Bool {
        // Ohne Echo-Unterdrückung hört das Mikrofon vor allem Hubai selbst: Dann wird nur per Tippen unterbrochen
        guard echoAn else { return false }
        let eigene = Set(Sprache.woerter(hubaiSagt()))
        let seg = t.segments
        var erstes = -1
        var zahl = 0
        var stark = false
        for (i, s) in seg.enumerated() {
            let w = Sprache.nurWoerter(s.substring)
            guard w.count >= 2, !eigene.contains(w), !Sprache.gesprocheneForm(w) else { continue }
            // lange Wörter auch als Anfang oder Ende eines Wortes von Hubai gelten lassen (die Erkennung hört Echo oft halb)
            if w.count >= 5, eigene.contains(where: { $0.count >= 5 && ($0.hasPrefix(w) || w.hasPrefix($0)) }) { continue }
            if erstes < 0 { erstes = i }
            zahl += 1
            if Sprache.stoppWoerter.contains(w) { stark = true }
        }
        let zuvor = fremdZuvor
        fremdZuvor = zahl
        guard erstes >= 0, stark || (zahl >= 2 && zuvor >= 1) else { return false }
        mithoeren = false
        vorlauf = erstes
        let ab = seg[erstes].timestamp
        // Ohne Zeitangabe der Erkennung: nur die letzten Sekunden behalten (rund 0,4 s je Wort und etwas Vorlauf)
        aufnahme.vorneWeg(sekunden: ab > 0 || erstes == 0 ? max(0, ab - 0.25) : max(0, aufnahme.sekunden - (1.5 + 0.4 * Double(seg.count - erstes))))
        gesprochen = true; letzteSprache = Date(); wortStand = ""; rauschen = -60
        vorabWeg()
        melden(["art": "unterbrochen"])
        return true
    }
    /// Hubai ist fertig mit Sprechen und das Mikrofon läuft schon: Ab jetzt zählt, was er sagt. false = Mikrofon läuft nicht (mehr).
    func jetztZuhoeren() -> Bool {
        guard mithoeren, anfrage != nil, motor.isRunning else { return false }
        mithoeren = false
        lauf += 1
        text = ""; teilText = ""; roh = []; genau = [:]; offen = 0; nachlaeufeVerwerfen(); lokaleFristVorbei = false; stoppNr = nil; schliesst = false; warten = 6
        nutzerStop = false; fertigGemeldet = false
        gesprochen = false; letzteSprache = Date(); rauschen = -60; wortStand = ""; vorabWeg()
        unterbrochenNr = []
        aufnahme.leeren()
        aufgabe?.cancel()
        anfrage?.endAudio()
        neueAufgabe()
        return true
    }
    private func webTrennen() {
        // Eine noch offene Startanfrage abschließen, auch während der Berechtigungsabfrage.
        if webBesitzer != nil { scheitern("Aufnahme beendet") }
        webBesitzer = nil
        webAufnahme = nil
    }
    /// Mikrofon aus, ohne etwas zu melden (Sprachmodus wird geschlossen, während Hubai spricht)
    func abbrechen() {
        webTrennen()
        lauf += 1
        startNr += 1
        startErsetzt?()
        startErsetzt = nil
        mithoeren = false
        fertigGemeldet = true
        nachlaeufeVerwerfen()
        vorabWeg()
        stopIntern()
    }
    private func nachlaufBeendet(_ nr: Int) {
        nachlaeufe[nr] = nil
        guard auslaeufe.remove(nr) != nil else { return }
        if pruefungAngefordert, nutzerStop, grundrauschen.contains(nr), wartenderTon.enthaelt(nr) {
            // Leisen Ton erst nach dem Finale einreihen. Bei bestätigter
            // Stille ist das Stück bereits entfernt.
            zurPruefung.insert(nr, at: 0)
            naechstenTonPruefen()
        }
        offen -= 1
        if schliesst && offen == 0 { fertigMelden() }
    }
    private func hubaiAntwort(_ l: Int, _ nr: Int, _ t: String?, ohneWort ohne: Double? = nil) {
        guard l == lauf, !fertigGemeldet else { return }
        netzAbbruch[nr] = nil
        offen -= 1
        if let t = t?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, nr < roh.count {
            ohneWort[nr] = ohne
            vorschlaege[nr] = t
            abgleichen(nr)
        }
        guard !fertigGemeldet else { return }
        if nachpruefung == nr {
            nachpruefung = nil
            naechstenTonPruefen()
        }
        if schliesst {
            if offen <= 0 { fertigMelden() }
            else if fristAbgelaufen && nachpruefung == nil { fertigMelden() }
            else if lokaleFristVorbei && offen == auslaeufe.count { fertigMelden() }
        } else {
            text = gesamt()
            melden(["art": "mic", "text": text, "fertig": false, "genau": true])
        }
    }
    /// Mikrofon aus; die Nachricht ist fertig, sobald hubai alle Abschnitte geprüft hat (oder nach kurzer Wartezeit mit dem iPhone-Text)
    private func letztesFinaleAbwarten() {
        let l = lauf
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            guard let self, self.lauf == l, !self.schliesst, !self.fertigGemeldet else { return }
            self.unterbrochen = true
            self.abschliessen()
        }
    }
    private func lokaleFristStarten() {
        // Erst beim Abschließen wie den letzten Abschnitt nachprüfen.
        // Frühere Sprache geht auch bei ausgebliebenem Apple-Finale mit.
        // Ein niedriger Pegel allein bestätigt keine Stille. Nur ein
        // erfolgreiches leeres Finale hat den Eintrag bereits entfernt.
        if pruefungAngefordert {
            zurPruefung = wartenderTon.nummern.filter { !grundrauschen.contains($0) || !auslaeufe.contains($0) }
        } else if wartenderTon.nummern.contains(where: { !auslaeufe.contains($0) && roh[$0].isEmpty }) {
            unterbrochen = true
        }
        naechstenTonPruefen()
        let l = lauf
        // Eine lange Serverfrist nur für tatsächlich offene Serverantworten
        // verwenden. Ohne Apple-Finale bleibt das Diktat als Entwurf erhalten.
        if !auslaeufe.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
                guard let s = self, s.lauf == l, !s.fertigGemeldet else { return }
                s.lokaleFristVorbei = true
                for nr in s.auslaeufe.filter({ s.grundrauschen.contains($0) && s.wartenderTon.enthaelt($0) }) {
                    s.unterbrochen = true
                    s.nachlaeufe[nr]?.cancel()
                    s.nachlaufBeendet(nr)
                }
                if s.schliesst && s.offen == s.auslaeufe.count { s.fertigMelden() }
            }
        }
    }
    private func abschliessen() {
        guard !fertigGemeldet, !schliesst else { return }
        if let wav = stillerRest, let nr = stoppNr {
            stillerRest = nil
            if pruefungAngefordert { hubaiFragen(nr, wav) }
        }
        if stoppNr == nil { abschnittAbgeben() }
        schliesst = true
        stopIntern()
        if offen <= 0 { return fertigMelden() }
        // Die lokale Frist kann schon vor dem letzten Apple-Auftrag ablaufen.
        if lokaleFristVorbei && offen == auslaeufe.count { return fertigMelden() }
        melden(["art": "mic", "text": gesamt(), "fertig": false, "genau": true, "prueft": true])
        serverFristStarten()
    }
    private func serverFristStarten() {
        fristAbgelaufen = false
        fristNr += 1
        let l = lauf, frist = fristNr
        DispatchQueue.main.asyncAfter(deadline: .now() + warten) { [weak self] in
            guard let s = self, s.lauf == l, !s.fertigGemeldet, s.fristNr == frist else { return }
            if s.nachpruefung != nil {
                // Die Netzwerkanfrage hat eine eigene Zeitgrenze. Erst nach
                // ihrer Antwort den nächsten Abschnitt aus dem Speicher holen.
                s.unterbrochen = true
                s.fristAbgelaufen = true
                return
            }
            s.fertigMelden()
        }
    }
    private func fertigMelden() {
        guard !fertigGemeldet else { return }
        fertigGemeldet = true
        webBesitzer = nil
        webAufnahme = nil
        text = gesamt()
        var d: [String: Any] = ["art": "mic", "text": text, "fertig": true, "genau": true]
        if !auslaeufe.isEmpty { unterbrochen = true }
        nachlaeufeVerwerfen()
        if unterbrochen { d["unterbrochen"] = true }
        melden(d)
    }
    private func pegel(_ p: AVAudioPCMBuffer) {
        guard Date().timeIntervalSince(letzterPegel) > 0.1, let d = p.floatChannelData?[0] else { return }
        letzterPegel = Date()
        var summe: Float = 0
        let n = Int(p.frameLength)
        for i in 0..<n { summe += d[i] * d[i] }
        let rms = sqrt(summe / Float(max(n, 1)))
        let db = 20 * log10(max(rms, 1e-6))
        let wert = min(1, max(0.08, (db + 55) / 45))
        let m = melden
        DispatchQueue.main.async { m(["art": "pegel", "wert": wert]); self.stilleMessen(db) }
    }
    func stop() {
        guard anfrage != nil else { return }
        nutzerStop = true
        motor.stop()
        motor.inputNode.removeTap(onBus: 0)
        anfrage?.endAudio()
        lokaleFristStarten()
        // Die Aufnahme ist jetzt vollständig: Der letzte Abschnitt geht sofort an hubai, das iPhone liefert seinen Text nach
        if stoppNr == nil, let wav = aufnahme.schneiden(kurzBehalten: nachSchnitt) {
            roh.append(teilText)
            stoppNr = roh.count - 1
            einfach[roh.count - 1] = teilEinfach
            if nachSchnitt, teilText.isEmpty, wav.count > 44, wav.dropFirst(44).allSatisfy({ $0 == 0 }) {
                // Keine Sprache seit dem Wechsel. Keine leere Datei übertragen.
                vorabWeg()
                abschliessen()
                return
            }
            if !pauseBeendet && !pruefungAngefordert {
                // Keine weitere Übertragung nach automatischem Stopp, auch
                // dann nicht, wenn Apple schon eine Vorschau geliefert hat.
                if nurGrundrauschen(wav) { stillerRest = wav }
                vorabWeg()
                letztesFinaleAbwarten()
                return
            }
            if nachSchnitt, teilText.isEmpty, nurGrundrauschen(wav) {
                stillerRest = wav
                vorabWeg()
                letztesFinaleAbwarten()
                return
            }
            if vorlauf > 0 { unterbrochenNr.insert(roh.count - 1) }
            // Seit der Vorab-Erkennung kam nichts mehr dazu: Ihr Ergebnis zählt
            let v = vorab.flatMap { $0.zeit >= letzteSprache ? $0.aufgabe : nil }
            if v == nil { vorabWeg() } else { vorab = nil }
            hubaiFragen(roh.count - 1, wav, vorab: v)
        }
        if nachSchnitt && stoppNr == nil && teilText.isEmpty {
            // Zwischen dem Wechsel und dem ersten Puffer ist kein Ton verloren.
            abschliessen()
            return
        }
        // Auch längere Reststücke können ohne verwertbare Serverantwort
        // bleiben. Nach einem Schnitt immer auf das lokale Finale achten.
        if nachSchnitt { letztesFinaleAbwarten(); return }
        // Falls das Endergebnis vom iPhone ausbleibt: nach 1,5 s mit dem bisherigen Text abschließen
        let l = lauf
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if self.lauf == l { self.abschliessen() }
        }
    }
    private func stopIntern() {
        wach(false)
        if motor.isRunning { motor.stop(); motor.inputNode.removeTap(onBus: 0) }
        naechsteAnfrage = nil
        aufnahme.verbinden(nil)
        anfrage?.endAudio(); anfrage = nil
        aufgabe?.cancel(); aufgabe = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if weckPausiert { weckPausiert = false; Weckwort.shared.weiter() }
    }
    private func ende(fehler: String, id: String?) {
        startErsetzt = nil
        webBesitzer = nil
        webAufnahme = nil
        // Ging das Mikrofon nicht an, ist die Leitung wieder frei: für andere Musik und für das Weckwort
        if weckPausiert {
            weckPausiert = false
            if !mithoeren { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
            Weckwort.shared.weiter()
        }
        scheitern(fehler)
        melden(["art": "mic", "text": "", "fertig": true, "fehler": fehler])
    }
}

/// Kommen und Gehen (Antonius 26.11.: „Standort tracken … für tado … die Heizung ausmachen“).
/// Kein dauerndes GPS: iOS überwacht nur einen Bereich um das Zuhause (stromsparend) und meldet Betreten/Verlassen.
/// Die Meldung geht an hubai (/z/standort), dort entscheidet seine Einstellung, was passiert (Heizung, Licht, Sauger).
final class Standort: NSObject, CLLocationManagerDelegate {
    static let shared = Standort()
    private let lm = CLLocationManager()
    private var warteAufOrt: ((CLLocation?) -> Void)?
    private var warteAufErlaubnis: (() -> Void)?
    private let kennung = "hubai-zuhause"
    private let ud = UserDefaults.standard

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
        DispatchQueue.main.async { self.ortStarten() }
    }
    private var erlaubnis: String {
        switch lm.authorizationStatus {
        case .authorizedAlways: return "immer"
        case .authorizedWhenInUse: return "beim-benutzen"
        case .denied, .restricted: return "verboten"
        default: return "offen"
        }
    }
    private var bereich: CLCircularRegion? { lm.monitoredRegions.first { $0.identifier == kennung } as? CLCircularRegion }
    func stand() -> [String: Any] {
        var o: [String: Any] = ["erlaubnis": erlaubnis, "an": bereich != nil]
        if let b = bereich { o["radius"] = b.radius; o["breite"] = b.center.latitude; o["laenge"] = b.center.longitude }
        if let z = ud.string(forKey: "standortZuletzt") { o["zuletzt"] = z; o["zuletztZeit"] = ud.double(forKey: "standortZuletztZeit") }
        return o
    }
    /// Einschalten: Erlaubnis „Immer“ holen, Zuhause = gespeicherter Ort oder (neu/hier) aktueller Ort, Bereich überwachen.
    func an(radius: Double, neuesZuhause: Bool, fertig: @escaping ([String: Any]) -> Void) {
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { var o = stand(); o["fehler"] = "Auf diesem iPhone nicht möglich"; return fertig(o) }
        erlaubnisHolen { [weak self] in
            guard let self = self else { return }
            guard self.lm.authorizationStatus == .authorizedAlways || self.lm.authorizationStatus == .authorizedWhenInUse else {
                var o = self.stand(); o["fehler"] = "Standort ist in den Einstellungen aus (Einstellungen → Hubai → Standort → Immer)"; return fertig(o)
            }
            let gespeichert = self.ud.object(forKey: "zuhauseBreite") != nil
            let setzen: (CLLocationCoordinate2D) -> Void = { mitte in
                self.ud.set(mitte.latitude, forKey: "zuhauseBreite"); self.ud.set(mitte.longitude, forKey: "zuhauseLaenge")
                for r in self.lm.monitoredRegions where r.identifier == self.kennung { self.lm.stopMonitoring(for: r) }
                let r = CLCircularRegion(center: mitte, radius: min(max(radius, 100), self.lm.maximumRegionMonitoringDistance), identifier: self.kennung)
                r.notifyOnEntry = true; r.notifyOnExit = true
                self.lm.startMonitoring(for: r)
                // Startzustand gleich bestimmen
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.lm.requestState(for: r) }
                var o = self.stand(); o["an"] = true; o["radius"] = r.radius; o["breite"] = mitte.latitude; o["laenge"] = mitte.longitude
                if self.lm.authorizationStatus != .authorizedAlways { o["hinweis"] = "Für Kommen/Gehen im Hintergrund: Einstellungen → Hubai → Standort → Immer" }
                fertig(o)
            }
            if gespeichert && !neuesZuhause {
                setzen(CLLocationCoordinate2D(latitude: self.ud.double(forKey: "zuhauseBreite"), longitude: self.ud.double(forKey: "zuhauseLaenge")))
            } else {
                self.warteAufOrt = { ort in
                    guard let ort = ort else { var o = self.stand(); o["fehler"] = "Standort gerade nicht bestimmbar"; return fertig(o) }
                    setzen(ort.coordinate)
                }
                self.lm.requestLocation()
            }
        }
    }
    func aus() {
        for r in lm.monitoredRegions where r.identifier == kennung { lm.stopMonitoring(for: r) }
    }
    private func erlaubnisHolen(_ weiter: @escaping () -> Void) {
        switch lm.authorizationStatus {
        case .notDetermined:
            warteAufErlaubnis = { [weak self] in
                // Nach „Beim Verwenden“ einmal nach „Immer“ fragen (iOS zeigt das nur einmal)
                if self?.lm.authorizationStatus == .authorizedWhenInUse { self?.warteAufErlaubnis = weiter; self?.lm.requestAlwaysAuthorization() } else { weiter() }
            }
            lm.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            if !ud.bool(forKey: "immerGefragt") {
                ud.set(true, forKey: "immerGefragt")
                warteAufErlaubnis = weiter; lm.requestAlwaysAuthorization()
                // Antwortet iOS nicht (schon einmal gefragt), trotzdem weiter
                DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in if let w = self?.warteAufErlaubnis { self?.warteAufErlaubnis = nil; w() } }
            } else { weiter() }
        default: weiter()
        }
    }
    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        if m.authorizationStatus == .authorizedAlways || m.authorizationStatus == .authorizedWhenInUse { ortStarten() }
        guard m.authorizationStatus != .notDetermined, let w = warteAufErlaubnis else { return }
        warteAufErlaubnis = nil
        DispatchQueue.main.async { w() }
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
        if let w = warteAufOrt { warteAufOrt = nil; w(l.last) }
        for o in l { merken(o) }
        ortSenden()
    }
    func locationManager(_ m: CLLocationManager, didVisit v: CLVisit) {
        let weg = v.departureDate != Date.distantFuture
        let zeit = weg ? v.departureDate : v.arrivalDate
        guard zeit != Date.distantPast else { return }
        punktDazu(["t": zeit.timeIntervalSince1970 * 1000, "b": v.coordinate.latitude, "l": v.coordinate.longitude, "g": v.horizontalAccuracy, "a": weg ? "besuch-weg" : "besuch-an"])
        ortSenden()
    }
    func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { let w = warteAufOrt; warteAufOrt = nil; w?(nil) }
    func locationManager(_ m: CLLocationManager, didEnterRegion r: CLRegion) { if r.identifier == kennung { melden("heim") } }
    func locationManager(_ m: CLLocationManager, didExitRegion r: CLRegion) { if r.identifier == kennung { melden("weg") } }
    func locationManager(_ m: CLLocationManager, didDetermineState s: CLRegionState, for r: CLRegion) {
        guard r.identifier == kennung, s != .unknown else { return }
        let jetzt = s == .inside ? "heim" : "weg"
        if ud.string(forKey: "standortZuletzt") != jetzt { melden(jetzt, start: true) }
    }
    /// An hubai melden (über Tailscale). Klappt es nicht, beim nächsten Öffnen der App erneut.
    private func melden(_ ereignis: String, start: Bool = false) {
        ud.set(ereignis, forKey: "standortZuletzt"); ud.set(Date().timeIntervalSince1970, forKey: "standortZuletztZeit")
        let app = UIApplication.shared
        var aufgabe: UIBackgroundTaskIdentifier = .invalid
        aufgabe = app.beginBackgroundTask { app.endBackgroundTask(aufgabe); aufgabe = .invalid }
        var anfrage = URLRequest(url: ZENTRALE.appendingPathComponent("standort"), timeoutInterval: 25)
        anfrage.httpMethod = "POST"
        anfrage.setValue("1", forHTTPHeaderField: "x-zentrale")
        anfrage.setValue("application/json", forHTTPHeaderField: "content-type")
        anfrage.httpBody = try? JSONSerialization.data(withJSONObject: ["ereignis": ereignis, "zeit": Date().timeIntervalSince1970 * 1000, "start": start])
        URLSession.shared.dataTask(with: anfrage) { _, antwort, _ in
            let ok = (antwort as? HTTPURLResponse)?.statusCode == 200
            UserDefaults.standard.set(ok ? "" : ereignis, forKey: "standortOffen")
            if aufgabe != .invalid { app.endBackgroundTask(aufgabe); aufgabe = .invalid }
        }.resume()
    }
    /// Beim Öffnen der App: nicht zugestellte Meldung nachholen
    func nachholen() {
        if let e = ud.string(forKey: "standortOffen"), !e.isEmpty { melden(e) }
        // Standorte an Hubai: beim ersten Mal nach der Erlaubnis fragen (Antonius 06.12.), sonst Offenes senden
        if lm.authorizationStatus == .notDetermined { erlaubnisHolen { [weak self] in self?.ortStarten() } }
        ortSenden()
    }

    // MARK: Standorte an Hubai (Antonius 06.12.: „all meine Geräte … immer die Standorte schicken … bei den anderen Geräten etwas sparsamer“)
    // Standard sparsam: iOS meldet nur deutliche Ortswechsel (~500 m) und Besuche (Ankommen/Weggehen), im Stillstand nichts.
    // Stellt Antonius das iPhone über Hubai genauer (orte einstellen), läuft GPS mit Abstandsfilter im Hintergrund.
    // Die Einstellung kommt bei jedem Senden von hubai zurück (/z/ort → einstellung {an, sekunden, meter}).
    private var ortAn: Bool { ud.object(forKey: "ortAn") == nil ? true : ud.bool(forKey: "ortAn") }
    private var ortSekunden: Double { ud.object(forKey: "ortSekunden") == nil ? 900 : ud.double(forKey: "ortSekunden") }
    private var ortMeter: Double { ud.object(forKey: "ortMeter") == nil ? 500 : ud.double(forKey: "ortMeter") }
    private var sendetGerade = false
    func ortStarten() {
        guard lm.authorizationStatus == .authorizedAlways || lm.authorizationStatus == .authorizedWhenInUse else { return }
        lm.stopMonitoringSignificantLocationChanges(); lm.stopMonitoringVisits(); lm.stopUpdatingLocation()
        guard ortAn else { return }
        lm.startMonitoringVisits()
        if ortMeter >= 500 && ortSekunden >= 300 && CLLocationManager.significantLocationChangeMonitoringAvailable() {
            lm.startMonitoringSignificantLocationChanges()
        } else {
            lm.allowsBackgroundLocationUpdates = true
            lm.pausesLocationUpdatesAutomatically = true
            lm.showsBackgroundLocationIndicator = false
            lm.distanceFilter = max(ortMeter, 5)
            lm.desiredAccuracy = ortMeter < 50 ? kCLLocationAccuracyBest : kCLLocationAccuracyNearestTenMeters
            lm.startUpdatingLocation()
        }
    }
    private func merken(_ o: CLLocation) {
        guard ortAn, o.horizontalAccuracy >= 0, o.horizontalAccuracy < 2000 else { return }
        let t = o.timestamp.timeIntervalSince1970
        // höchstens so oft wie eingestellt, außer er hat sich weiter als eingestellt bewegt
        let letzte = ud.double(forKey: "ortLetzteZeit")
        if t - letzte < min(ortSekunden, 60), let lb = ud.object(forKey: "ortLetzteB") as? Double, let ll = ud.object(forKey: "ortLetzteL") as? Double,
           o.distance(from: CLLocation(latitude: lb, longitude: ll)) < max(ortMeter, 5) { return }
        ud.set(t, forKey: "ortLetzteZeit"); ud.set(o.coordinate.latitude, forKey: "ortLetzteB"); ud.set(o.coordinate.longitude, forKey: "ortLetzteL")
        var p: [String: Any] = ["t": t * 1000, "b": o.coordinate.latitude, "l": o.coordinate.longitude, "g": o.horizontalAccuracy]
        if o.speed >= 0 { p["v"] = o.speed * 3.6 }
        if o.course >= 0 { p["r"] = o.course }
        if o.verticalAccuracy >= 0 { p["h"] = o.altitude }
        punktDazu(p)
    }
    private func punktDazu(_ p: [String: Any]) {
        var offen = ud.array(forKey: "ortOffen") as? [[String: Any]] ?? []
        offen.append(p); if offen.count > 5000 { offen.removeFirst(offen.count - 5000) }
        ud.set(offen, forKey: "ortOffen")
    }
    /// Offene Punkte an hubai (über Tailscale). Klappt es nicht, bleiben sie und gehen beim nächsten Mal mit.
    func ortSenden() {
        guard !sendetGerade else { return }
        let offen = ud.array(forKey: "ortOffen") as? [[String: Any]] ?? []
        let jetzt = Date().timeIntervalSince1970
        if offen.isEmpty && jetzt - ud.double(forKey: "ortEinstellungZeit") < 3600 { return }
        sendetGerade = true
        let app = UIApplication.shared
        var aufgabe: UIBackgroundTaskIdentifier = .invalid
        aufgabe = app.beginBackgroundTask { app.endBackgroundTask(aufgabe); aufgabe = .invalid }
        var anfrage = URLRequest(url: ZENTRALE.appendingPathComponent("ort"), timeoutInterval: 25)
        anfrage.httpMethod = "POST"
        anfrage.setValue("1", forHTTPHeaderField: "x-zentrale")
        anfrage.setValue("application/json", forHTTPHeaderField: "content-type")
        anfrage.httpBody = try? JSONSerialization.data(withJSONObject: ["geraet": "iphone", "punkte": offen])
        URLSession.shared.dataTask(with: anfrage) { daten, antwort, _ in
            DispatchQueue.main.async {
                self.sendetGerade = false
                if (antwort as? HTTPURLResponse)?.statusCode == 200 {
                    // Gesendetes weg, was inzwischen dazukam, bleibt
                    let nun = self.ud.array(forKey: "ortOffen") as? [[String: Any]] ?? []
                    self.ud.set(Array(nun.dropFirst(min(offen.count, nun.count))), forKey: "ortOffen")
                    if let d = daten, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let e = j["einstellung"] as? [String: Any] { self.ortEinstellen(e) }
                }
                if aufgabe != .invalid { app.endBackgroundTask(aufgabe); aufgabe = .invalid }
            }
        }.resume()
    }
    private func ortEinstellen(_ e: [String: Any]) {
        ud.set(Date().timeIntervalSince1970, forKey: "ortEinstellungZeit")
        let an = e["an"] as? Bool ?? true, sek = (e["sekunden"] as? NSNumber)?.doubleValue ?? 900, m = (e["meter"] as? NSNumber)?.doubleValue ?? 500
        guard an != ortAn || sek != ortSekunden || m != ortMeter else { return }
        ud.set(an, forKey: "ortAn"); ud.set(sek, forKey: "ortSekunden"); ud.set(m, forKey: "ortMeter")
        ortStarten()
    }
}
