// Hubai – iPhone-App für Antonius' Hubai-Zentrale (nur im Tailnet erreichbar, Tailscale muss an sein).
// Die Oberfläche kommt von hubai (homeserver/hausmeister/zentrale-lib/hubai-app.js). Diese Hülle gibt ihr,
// was eine Webseite nicht kann: Spracherkennung am iPhone, Face ID + Schlüsselbund fürs Hauptpasswort,
// Teilen-Menü, Datei-Vorschau (QuickLook) und Push-Mitteilungen (APNs). Brücke: window.webkit.messageHandlers.hubai ⇄ window.hubaiNativ().
import UIKit
import WebKit
import Speech
import AVFoundation
import LocalAuthentication
import Security
import QuickLook
import SafariServices
import UserNotifications
import CoreLocation
import WidgetKit

// Gekoppelt: öffentliche Adresse ohne Tailscale, sonst über Tailscale (Gemeinsam/Verbindung.swift)
var ZENTRALE: URL { Verbindung.zentrale }
// Hintergrund = zuletzt gewählte Design-Farbe (kein dunkles oder weißes Aufblitzen beim Start)
let HINTERGRUND: UIColor = {
    if let hx = UserDefaults.standard.string(forKey: "hubaiFarbe"), hx.count == 7, let v = UInt32(hx.dropFirst(), radix: 16) {
        return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    return UIColor(red: 0x0B / 255, green: 0x0D / 255, blue: 0x12 / 255, alpha: 1)
}()
let AKZENT = UIColor(red: 0x4C / 255, green: 0x8D / 255, blue: 0xFF / 255, alpha: 1)

/// Push (Antonius 26.11.: „Push-Nachrichten … wenn jetzt was fertig ist, Saugroboter abgeschlossen“).
/// Das Gerät-Token geht über die Brücke an hubai (/z/push-token); hubai schickt die Mitteilungen über APNs.
enum Push {
    static var token: String?
    static var fehler: String?
    static var warten: [(String?, String?) -> Void] = []
    static var offenerLink: String?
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
    // Sichtschutz: im App-Umschalter keine Passwörter oder Kontostände zeigen
    private let schutz: UIView = {
        let v = UIView(); v.backgroundColor = HINTERGRUND
        let l = UILabel(); l.text = "Hubai"; l.textColor = .white; l.font = .systemFont(ofSize: 28, weight: .bold)
        l.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(l)
        NSLayoutConstraint.activate([l.centerXAnchor.constraint(equalTo: v.centerXAnchor), l.centerYAnchor.constraint(equalTo: v.centerYAnchor)])
        return v
    }()
    func applicationWillResignActive(_ application: UIApplication) {
        Weckwort.shared.anhalten()
        guard let w = window else { return }
        schutz.frame = w.bounds; schutz.autoresizingMask = [.flexibleWidth, .flexibleHeight]; w.addSubview(schutz)
    }
    func applicationDidBecomeActive(_ application: UIApplication) { schutz.removeFromSuperview(); Standort.shared.nachholen(); WidgetCenter.shared.reloadAllTimelines(); Weckwort.shared.starten() }

    // MARK: Push
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Push.token = deviceToken.map { String(format: "%02x", $0) }.joined(); Push.fehler = nil; Push.fertig()
        (hauptController)?.senden(["art": "push-token", "token": Push.token ?? "", "umgebung": "production"])
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Push.fehler = error.localizedDescription; Push.fertig()
    }
    // Auch bei offener App oben als Banner zeigen
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification, withCompletionHandler fertig: @escaping (UNNotificationPresentationOptions) -> Void) {
        fertig([.banner, .list, .sound, .badge])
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
        if let hc = hauptController, hc.istGeladen { hc.senden(["art": "oeffnen", "link": link]) } else { Push.offenerLink = link }
    }
    // Antippen: passende Stelle in der App öffnen
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler fertig: @escaping () -> Void) {
        let link = r.notification.request.content.userInfo["link"] as? String ?? "mitteilungen"
        if let hc = hauptController, hc.istGeladen { hc.senden(["art": "oeffnen", "link": link]) } else { Push.offenerLink = link }
        fertig()
    }
}

/// Verhindert einen Kreis WKUserContentController → Controller.
final class SchwacheBruecke: NSObject, WKScriptMessageHandler {
    weak var ziel: WKScriptMessageHandler?
    init(_ ziel: WKScriptMessageHandler) { self.ziel = ziel }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { ziel?.userContentController(c, didReceive: m) }
}

final class HubaiController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, QLPreviewControllerDataSource, UIScrollViewDelegate {
    // Die App bleibt hochkant; nur der Mediathek-Player/-Browser darf sich drehen (Info.plist erlaubt quer)
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    private var web: WKWebView!
    private let offline = UIView()
    private let offlineText = UILabel()
    private let lade = UIActivityIndicatorView(style: .large)
    private var geladen = false
    private var koppelnVersucht = false
    var istGeladen: Bool { geladen }
    private var hell = false
    // Sofort-Start (Antonius 26.11., Mittelweg „wie eine echte App“): letztes Bild der App zeigen, bis die Seite da ist
    private let startBild = UIImageView()
    private static var bildDatei: URL { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("letzter-bildschirm.png") }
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
        cfg.userContentController.addUserScript(WKUserScript(source: "document.documentElement.classList.add('nativ','fest');window.HUBAI_HUELLE=10;", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        // App-gebundene Domain (Info.plist WKAppBoundDomains): erlaubt den Service Worker, der die Oberfläche auf dem iPhone speichert
        if #available(iOS 14.0, *) { cfg.limitsNavigationsToAppBoundDomains = true }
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
        leiste.tippen = { [weak self] ziel in self?.js("window.hubaiLeiste && window.hubaiLeiste(" + Self.jsText(ziel) + ")") }
        leiste.hubai = { [weak self] in self?.js("window.hubaiFab && window.hubaiFab()") }
        leiste.lang = { [weak self] in self?.js("window.hubaiLeisteLang && window.hubaiLeisteLang()") }
        leiste.fabMenue = { [weak self] art in self?.js("window.hubaiFab && window.hubaiFab(" + Self.jsText(art) + ")") }
        view.addSubview(leiste)
        offlineBauen()
        lade.color = .white
        lade.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(lade)
        NSLayoutConstraint.activate([lade.centerXAnchor.constraint(equalTo: view.centerXAnchor), lade.centerYAnchor.constraint(equalTo: view.centerYAnchor)])
        startBild.frame = view.bounds
        startBild.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        startBild.contentMode = .scaleAspectFill
        startBild.image = UIImage(contentsOfFile: Self.bildDatei.path)
        view.addSubview(startBild)
        // Kreisel nur, wenn es wirklich dauert
        lade.isHidden = true
        lade.startAnimating()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if self?.geladen == false { self?.lade.isHidden = false; self?.view.bringSubviewToFront(self!.lade) } }
        laden()
        NotificationCenter.default.addObserver(self, selector: #selector(bildMerken), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(wiederDa), name: UIApplication.willEnterForegroundNotification, object: nil)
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
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        // Zurück aus dem nativen Chat: die Seite soll ihren Stand (z. B. Chat-Liste) auffrischen
        if geladen { js("window.hubaiZurueck && window.hubaiZurueck()") }
    }
    private func leisteLegen() {
        let h = HubaiLeiste.gesamt(view.safeAreaInsets.bottom)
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
        let js = "(function(){var s=document.documentElement.style;s.setProperty('--n-oben','\(Int(i.top.rounded()))px');s.setProperty('--n-unten','\(Int(i.bottom.rounded()))px');})();"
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
        web.takeSnapshot(with: WKSnapshotConfiguration()) { bild, _ in
            if let bild = bild {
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

    private func laden() {
        offline.isHidden = true
        // Noch nicht gekoppelt: einmal von selbst koppeln, solange Tailscale noch geht (Antonius 07.12.: „eine App statt zwei“)
        if Verbindung.schluessel == nil && !koppelnVersucht {
            koppelnVersucht = true
            Task { _ = await Verbindung.automatischKoppeln(name: UIDevice.current.name); await MainActor.run { self.laden() } }
            return
        }
        let los = { _ = self.web.load(URLRequest(url: ZENTRALE, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 20)) }
        if let c = Verbindung.cookie, !Verbindung.ueberTailscale {
            Verbindung.cookieSetzen()
            web.configuration.websiteDataStore.httpCookieStore.setCookie(c) { los() }
        } else { los() }
    }
    @objc private func neuLaden(_ r: UIRefreshControl) { if geladen { web.reload() } else { laden() }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { r.endRefreshing() } }
    @objc private func wiederDa() { if !geladen { laden() } }
    @objc private func bildMerken() {
        guard geladen else { return }
        let c = WKSnapshotConfiguration()
        web.takeSnapshot(with: c) { bild, _ in
            if let d = bild?.pngData() { try? d.write(to: Self.bildDatei, options: .atomic) }
        }
    }
    private func startBildWeg() {
        guard startBild.superview != nil else { return }
        UIView.animate(withDuration: 0.18, animations: { self.startBild.alpha = 0 }) { _ in self.startBild.removeFromSuperview() }
    }

    private func offlineBauen() {
        offline.backgroundColor = HINTERGRUND
        offline.frame = view.bounds
        offline.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        offline.isHidden = true
        let titel = UILabel()
        titel.text = "Hubai ist nicht erreichbar"
        titel.font = .systemFont(ofSize: 22, weight: .bold)
        titel.textColor = .white
        offlineText.text = "Hubai ist gerade nicht erreichbar. Ist das Internet an?"
        offlineText.font = .systemFont(ofSize: 15)
        offlineText.textColor = UIColor(white: 0.62, alpha: 1)
        offlineText.numberOfLines = 0
        offlineText.textAlignment = .center
        var k = UIButton.Configuration.filled()
        k.title = "Nochmal versuchen"
        k.baseBackgroundColor = AKZENT
        k.cornerStyle = .large
        k.buttonSize = .large
        let knopf = UIButton(configuration: k, primaryAction: UIAction { [weak self] _ in Verbindung.ueberTailscale = false; self?.laden() })
        var t = UIButton.Configuration.plain()
        t.title = "Tailscale öffnen"
        t.baseForegroundColor = AKZENT
        let ts = UIButton(configuration: t, primaryAction: UIAction { _ in
            if let u = URL(string: "tailscale://") { UIApplication.shared.open(u) { ok in if !ok, let s = URL(string: "https://apps.apple.com/app/tailscale/id1470499037") { UIApplication.shared.open(s) } } }
        })
        let stapel = UIStackView(arrangedSubviews: [titel, offlineText, knopf, ts])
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
        lade.stopAnimating()
        startBildWeg()
        let n = e as NSError
        if n.domain == NSURLErrorDomain && n.code == NSURLErrorCancelled { return }
        geladen = false
        // Öffentliche Adresse geht gerade nicht: einmal über Tailscale versuchen
        if Verbindung.schluessel != nil && !Verbindung.ueberTailscale { Verbindung.ueberTailscale = true; laden(); return }
        offlineText.text = (Verbindung.schluessel == nil ? "Dieses iPhone ist noch nicht gekoppelt. Mit Tailscale an koppelt es sich von selbst." : "Hubai ist gerade nicht erreichbar. Ist das Internet an?") + "\n\n(" + e.localizedDescription + ")"
        offline.isHidden = false
    }

    // MARK: Navigation
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        geladen = true; lade.stopAnimating(); offline.isHidden = true
        if Verbindung.schluessel == nil, w.url?.host == Verbindung.oeffentlich.host {
            w.configuration.websiteDataStore.httpCookieStore.getAllCookies { cs in
                if let c = cs.first(where: { $0.name == "hubai_geraet" && !$0.value.isEmpty }) { Verbindung.schluessel = c.value; Verbindung.cookieSetzen() }
            }
        }
        randMelden(erzwingen: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.deckelWeg() }
        if let l = Push.offenerLink { Push.offenerLink = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.senden(["art": "oeffnen", "link": l]) } }
        // kurz warten, bis die Seite gezeichnet ist, dann das Startbild ausblenden
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.startBildWeg() }
    }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { zeigeOffline(e) }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { zeigeOffline(e) }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { w.reload() }

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = a.request.url else { return decisionHandler(.cancel) }
        if ["tel", "mailto", "sms"].contains(url.scheme ?? "") { UIApplication.shared.open(url); return decisionHandler(.cancel) }
        if a.targetFrame?.isMainFrame == true && !istZentrale(url) && url.scheme != "about" && url.scheme != "blob" && url.scheme != "data" {
            UIApplication.shared.open(url); return decisionHandler(.cancel)
        }
        decisionHandler(.allow)
    }
    // target=_blank: Dateien aus der Ablage in QuickLook, alles andere in Safari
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
        guard let d = m.body as? [String: Any], let art = d["art"] as? String else { return }
        let id = d["id"] as? String
        switch art {
        case "status":
            antwort(id, ["hpGespeichert": Schluessel.vorhanden(), "faceid": LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil), "sprache": true, "version": 13, "push": true, "standort": true, "weckwort": Weckwort.shared.an])
        case "deckel": deckelAuf { self.antwort(id, [:]) }
        case "kopieren":
            UIPasteboard.general.string = d["text"] as? String ?? ""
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
                self.antwort(id, ["stand": st, "token": Push.token ?? ""])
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
        case "mic-start": Sprache.shared.start(controller: self, id: id)
        case "mic-stop": Sprache.shared.stop()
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
            var farbe = hell ? UIColor(red: 0xF4 / 255, green: 0xF5 / 255, blue: 0xF8 / 255, alpha: 1) : HINTERGRUND
            // Genau die Farbe des Designs (Ozean, Wald …), damit beim Laden und Wechseln nichts aufblitzt
            if let hx = d["farbe"] as? String, hx.count == 7, hx.hasPrefix("#"), let v = UInt32(hx.dropFirst(), radix: 16) {
                farbe = UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
                UserDefaults.standard.set(hx, forKey: "hubaiFarbe")
            }
            overrideUserInterfaceStyle = hell ? .light : .dark
            view.backgroundColor = farbe; web.backgroundColor = farbe; web.scrollView.backgroundColor = farbe
            if #available(iOS 15.0, *) { web.underPageBackgroundColor = farbe }
            view.window?.backgroundColor = farbe
            setNeedsStatusBarAppearanceUpdate()
            antwort(id, [:])
        case "leiste":
            // Knöpfe der echten Leiste: [{id, titel, symbol, an}], dazu sichtbar und Akzentfarbe
            let roh = d["knoepfe"] as? [[String: Any]] ?? []
            let k = roh.map { LeistenKnopf(id: $0["id"] as? String ?? "", titel: $0["titel"] as? String ?? "", symbol: $0["symbol"] as? String ?? "circle", an: $0["an"] as? Bool ?? false, farbe: UIColor(hubaiHex: $0["farbe"] as? String)) }
            leiste.setzen(k, akzent: UIColor(hubaiHex: d["akzent"] as? String), hintergrund: UIColor(hubaiHex: d["bg"] as? String), hubai: d["hubai"] as? Int)
            let sichtbar = (d["sichtbar"] as? Bool ?? true) && !k.isEmpty
            if sichtbar != leisteAn {
                leisteAn = sichtbar
                if sichtbar { leiste.isHidden = false; view.bringSubviewToFront(leiste) }
                UIView.animate(withDuration: 0.2, animations: { self.leiste.alpha = sichtbar ? 1 : 0 }) { _ in if !self.leisteAn { self.leiste.isHidden = true } }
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
            chatOeffnen(d)
            antwort(id, [:])
        case "faceid": faceID(grund: d["grund"] as? String ?? "Tresor öffnen", id: id)
        case "hp-merken":
            if let pw = d["passwort"] as? String, !pw.isEmpty, Schluessel.speichern(pw) { antwort(id, [:]) } else { fehler(id, "Merken ging nicht") }
        case "hp-vergessen": Schluessel.loeschen(); antwort(id, [:])
        case "teilen":
            if let s = d["url"] as? String, let u = URL(string: s) { teilen(u, name: d["name"] as? String, id: id) } else { fehler(id, "Adresse fehlt") }
        default: fehler(id, "unbekannt: " + art)
        }
    }
    func senden(_ obj: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: obj), let json = String(data: data, encoding: .utf8) else { return }
        DispatchQueue.main.async { self.web.evaluateJavaScript("window.hubaiNativ && window.hubaiNativ(" + json + ")") }
    }
    func antwort(_ id: String?, _ obj: [String: Any]) { var o = obj; o["id"] = id ?? ""; o["ok"] = true; senden(o) }
    func fehler(_ id: String?, _ text: String) { senden(["id": id ?? "", "ok": false, "fehler": text]) }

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
    private var vorschauDatei: URL?
    private func holen(_ url: URL, name: String?, fertig: @escaping (URL?, String?) -> Void) {
        URLSession.shared.downloadTask(with: url) { tmp, antwort, err in
            guard let tmp = tmp, (antwort as? HTTPURLResponse)?.statusCode ?? 0 < 400 else { return fertig(nil, err?.localizedDescription ?? "Laden ging nicht") }
            let dateiname = (name ?? url.lastPathComponent).replacingOccurrences(of: "/", with: "-")
            let ordner = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            let ziel = ordner.appendingPathComponent(dateiname)
            do { try FileManager.default.moveItem(at: tmp, to: ziel); fertig(ziel, nil) } catch { fertig(nil, error.localizedDescription) }
        }.resume()
    }
    private func teilen(_ url: URL, name: String?, id: String?) {
        holen(url, name: name) { datei, err in
            DispatchQueue.main.async {
                guard let datei = datei else { return self.fehler(id, err ?? "Laden ging nicht") }
                self.teilenZeigen([datei]) { ok in if ok { self.antwort(id, [:]) } else { self.fehler(id, "abgebrochen") } }
            }
        }
    }
    private func teilenZeigen(_ dinge: [Any], fertig: ((Bool) -> Void)? = nil) {
        let vc = UIActivityViewController(activityItems: dinge, applicationActivities: nil)
        let oben = oberster
        vc.popoverPresentationController?.sourceView = oben.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: oben.view.bounds.midX, y: oben.view.bounds.maxY - 80, width: 1, height: 1)
        vc.completionWithItemsHandler = { _, ok, _, _ in fertig?(ok) }
        oben.present(vc, animated: true)
    }

    // MARK: Nativer Chat (Hülle 8, Entwürfe C1–C5, H1–H5)
    private func chatOeffnen(_ d: [String: Any]) {
        let farbe = UIColor(hubaiHex: d["bg"] as? String) ?? (view.backgroundColor ?? HINTERGRUND)
        let istHell = d["hell"] as? Bool ?? hell
        let stil = ChatStil.aus(d, akzent: UIColor(hubaiHex: d["akzent"] as? String) ?? AKZENT, hintergrund: farbe, hell: istHell)
        var u = ChatUmgebung()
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
            guard let self = self, let j = try? JSONSerialization.data(withJSONObject: z), let t = String(data: j, encoding: .utf8) else { return }
            self.dismiss(animated: true) { self.js("window.hubaiLeiste && window.hubaiLeiste(" + Self.jsText(t) + ")") }
        }
        u.schliessen = { [weak self] in self?.dismiss(animated: true) }
        let vc = ChatController(id: d["id"] as? String ?? "neu", titel: d["titel"] as? String ?? "", stil: stil, hintergrund: farbe, hell: istHell, start: d["start"] as? String, umgebung: u)
        vc.zu = { [weak self] in self?.js("window.hubaiZurueck && window.hubaiZurueck()") }
        vc.modalPresentationStyle = .pageSheet
        if let s = vc.sheetPresentationController {
            s.detents = [.large()]
            s.prefersGrabberVisible = true
            s.preferredCornerRadius = 24
        }
        // ist schon ein Chat offen: diesen schließen, dann den neuen zeigen
        if presentedViewController is ChatController { dismiss(animated: false) { self.present(vc, animated: true) } }
        else { oberster.present(vc, animated: true) }
    }
    private func vorschau(_ url: URL) {
        let name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        holen(url, name: name) { datei, err in
            DispatchQueue.main.async {
                guard let datei = datei else { return self.senden(["art": "meldung", "text": err ?? "Öffnen ging nicht"]) }
                self.vorschauDatei = datei
                let ql = QLPreviewController()
                ql.dataSource = self
                // auch über dem nativen Chat öffnen
                self.oberster.present(ql, animated: true)
            }
        }
    }
    func numberOfPreviewItems(in c: QLPreviewController) -> Int { vorschauDatei == nil ? 0 : 1 }
    func previewController(_ c: QLPreviewController, previewItemAt i: Int) -> QLPreviewItem { vorschauDatei! as NSURL }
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
    private static let hoechstens = 32000 * 600   // 10 Minuten je Abschnitt

    /// Vom Mikrofon (Audio-Thread): auf 16 kHz bringen (Mittelwert je Schritt) und anhängen
    func anhaengen(_ p: AVAudioPCMBuffer) {
        guard let d = p.floatChannelData?[0], p.format.sampleRate > 0 else { return }
        let n = Int(p.frameLength)
        let schritt = 16000.0 / p.format.sampleRate
        var neu = [Int16]()
        neu.reserveCapacity(Int(Double(n) * schritt) + 4)
        schloss.lock()
        defer { schloss.unlock() }
        guard toene.count < Self.hoechstens else { return }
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

    /// Alles seit dem letzten Schnitt als WAV herausnehmen (nil, wenn kürzer als 0,3 s)
    func schneiden() -> Data? {
        schloss.lock()
        let t = toene
        toene = Data()
        schloss.unlock()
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

/// Spracherkennung am iPhone (Deutsch), Zwischenergebnisse und Pegel gehen laufend an die Seite.
/// Seit 10.12.: Das iPhone erkennt weiter selbst (Vorschau beim Reden, Rückfall ohne Netz). Jeder Abschnitt geht zusätzlich
/// als Aufnahme an hubai (/z/erkennen, großes Modell wie im Auto); dessen Text ersetzt den vom iPhone, sobald er da ist.
final class Sprache {
    static let shared = Sprache()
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
    private var startNr = 0                 // zählt die Starts: Ein abgebrochener Start schaltet das Mikrofon nicht mehr ein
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

    func start(controller: HubaiController, id: String?) {
        weak var c = controller
        start(melden: { c?.senden($0) }, bereit: { c?.antwort(id, [:]) }, scheitern: { c?.fehler(id, $0) }, pauseBeendet: false)
    }
    /// Für den nativen Chat: melden bekommt ["art": "mic"|"pegel", …] wie die Seite
    /// echo: Echo-Unterdrückung an (Sprachmodus). mithoeren: Hubai spricht gerade und nennt hier seinen Text; gemeldet wird
    /// dann nur ["art": "unterbrochen"], sobald Antonius dazwischenredet, und ab da läuft die Aufnahme normal weiter.
    func start(melden: @escaping ([String: Any]) -> Void, bereit: @escaping () -> Void = {}, scheitern: @escaping (String) -> Void = { _ in }, pauseBeendet: Bool = false, echo: Bool = false, mithoeren: (() -> String)? = nil) {
        // Läuft noch eine Aufnahme (oder prüft hubai noch), bekommt sie ihren bisherigen Text als Ergebnis
        if anfrage != nil || (schliesst && !fertigGemeldet) {
            let nurMitgehoert = self.mithoeren
            stopIntern()
            if nurMitgehoert { fertigGemeldet = true } else { fertigMelden() }
        }
        lauf += 1
        self.melden = melden; self.bereit = bereit; self.scheitern = scheitern; self.pauseBeendet = pauseBeendet
        echoGewuenscht = echo
        self.mithoeren = mithoeren != nil
        hubaiSagt = mithoeren ?? { "" }
        startNr += 1
        let nr = startNr
        SFSpeechRecognizer.requestAuthorization { st in
            guard st == .authorized else { return DispatchQueue.main.async { if self.startNr == nr { self.ende(fehler: "Spracherkennung ist in den Einstellungen aus (Einstellungen → Hubai)", id: nil) } } }
            AVAudioSession.sharedInstance().requestRecordPermission { ok in
                guard ok else { return DispatchQueue.main.async { if self.startNr == nr { self.ende(fehler: "Mikrofon ist in den Einstellungen aus (Einstellungen → Hubai)", id: nil) } } }
                DispatchQueue.main.async { if self.startNr == nr { self.los(id: nil) } }
            }
        }
    }
    private func los(id: String?) {
        stopIntern()
        if !weckPausiert { weckPausiert = true; Weckwort.shared.pause() }
        lauf += 1
        text = ""; teilText = ""; roh = []; genau = [:]; offen = 0; stoppNr = nil; schliesst = false; warten = 6
        nutzerStop = false; fertigGemeldet = false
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
            eingang.removeTap(onBus: 0)
            eingang.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] puffer, _ in
                self?.anfrage?.append(puffer)
                self?.aufnahme.anhaengen(puffer)
                self?.pegel(puffer)
            }
            motor.prepare()
            try motor.start()
            neueAufgabe()
            bereit()
        } catch {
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
    /// Ein Erkennungs-Abschnitt. Endet er von selbst (Pause, Zeitlimit), läuft das Mikrofon weiter und ein neuer beginnt.
    private func neueAufgabe() {
        guard let erkenner = erkenner else { return }
        let a = SFSpeechAudioBufferRecognitionRequest()
        a.shouldReportPartialResults = true
        if erkenner.supportsOnDeviceRecognition { a.requiresOnDeviceRecognition = true }
        a.addsPunctuation = true
        a.taskHint = .dictation
        anfrage = a
        var abschnittFertig = false
        let l = lauf
        // Neuer Abschnitt: Beim Mithören beginnt die Aufnahme mit ihm neu, damit die Zeiten der Wörter zur Aufnahme passen
        vorlauf = 0; fremdZuvor = 0
        if mithoeren { aufnahme.leeren() }
        aufgabe = erkenner.recognitionTask(with: a) { [weak self] r, e in
            DispatchQueue.main.async {
                guard let self = self, self.lauf == l, !abschnittFertig, !self.fertigGemeldet, !self.schliesst else { return }
                // Hubai spricht: nichts melden, nur prüfen, ob er dazwischenredet (dann geht es gleich normal weiter)
                if let r = r, !self.mithoeren || self.dazwischen(r.bestTranscription) {
                    self.teilText = self.vorlauf > 0
                        ? r.bestTranscription.segments.dropFirst(self.vorlauf).map { $0.substring }.joined(separator: " ")
                        : r.bestTranscription.formattedString
                    if let nr = self.stoppNr, nr < self.roh.count { self.roh[nr] = self.teilText }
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
                if self.nutzerStop || (self.pauseBeendet && !self.text.trimmingCharacters(in: .whitespaces).isEmpty) {
                    self.abschliessen()
                } else {
                    // Pause: weiter zuhören, neuer Abschnitt hängt sich an
                    self.abschnittAbgeben()
                    self.anfrage?.endAudio()
                    self.neueAufgabe()
                }
            }
        }
    }
    /// Abschnitt zu Ende: Text vom iPhone merken und die Aufnahme dazu an hubai schicken. Hat das iPhone nichts gehört, bleibt sie hier.
    private func abschnittAbgeben() {
        let wav = aufnahme.schneiden()
        guard stoppNr == nil else { return }
        let t = teilText.trimmingCharacters(in: .whitespacesAndNewlines)
        teilText = ""
        vorabWeg()
        guard !t.isEmpty else { return }
        roh.append(t)
        if vorlauf > 0 { unterbrochenNr.insert(roh.count - 1) }
        if let wav = wav { hubaiFragen(roh.count - 1, wav) }
    }
    /// vorab: Die Aufnahme ging in der Sprechpause schon an hubai; kam danach nichts mehr dazu, zählt dieses Ergebnis (spart die Wartezeit)
    private func hubaiFragen(_ nr: Int, _ wav: Data, vorab v: Task<String?, Never>? = nil) {
        let l = lauf
        let sek = Double(wav.count) / 32000
        offen += 1
        // Gemessen am 10.12. auf hubai: 15 s Sprache brauchen 3,6 s, 30 s brauchen 7 s, 60 s brauchen 12 s. Ohne Netz kommt der Fehler sofort.
        warten = max(warten, min(40, 6 + sek * 0.35))
        Task {
            var t: String? = nil
            if let v = v { t = await v.value }
            if (t ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t = await HubaiAPI.erkennen(wav, zeit: min(60, 10 + sek * 0.5)) }
            let ergebnis = t
            DispatchQueue.main.async { self.hubaiAntwort(l, nr, ergebnis) }
        }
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
            vorab = (zeit: Date(), aufgabe: Task<String?, Never> { await HubaiAPI.erkennen(wav, zeit: min(60, 10 + sek * 0.5)) })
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
        text = ""; teilText = ""; roh = []; genau = [:]; offen = 0; stoppNr = nil; schliesst = false; warten = 6
        nutzerStop = false; fertigGemeldet = false
        gesprochen = false; letzteSprache = Date(); rauschen = -60; wortStand = ""; vorabWeg()
        unterbrochenNr = []
        aufnahme.leeren()
        aufgabe?.cancel()
        anfrage?.endAudio()
        neueAufgabe()
        return true
    }
    /// Mikrofon aus, ohne etwas zu melden (Sprachmodus wird geschlossen, während Hubai spricht)
    func abbrechen() {
        lauf += 1
        startNr += 1
        mithoeren = false
        fertigGemeldet = true
        vorabWeg()
        stopIntern()
    }
    private func hubaiAntwort(_ l: Int, _ nr: Int, _ t: String?) {
        guard l == lauf else { return }
        offen -= 1
        if let t = t?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, nr < roh.count {
            // Hat hubai viel weniger verstanden als das iPhone (leise gesprochen, Aufnahme abgeschnitten), bleibt der iPhone-Text
            let woerterHubai = t.split(separator: " ").count
            let woerterIphone = roh[nr].split(separator: " ").count
            // Nach einem Unterbrechen kann am Anfang der Aufnahme noch Hubais Stimme liegen: Hört hubai viel mehr als das iPhone, bleibt der iPhone-Text
            let echoVerdacht = unterbrochenNr.contains(nr) && woerterHubai > woerterIphone * 2 + 3
            if !echoVerdacht && (woerterIphone < 8 || woerterHubai * 5 >= woerterIphone * 2) { genau[nr] = t }
        }
        guard !fertigGemeldet else { return }
        if schliesst {
            if offen <= 0 { fertigMelden() }
        } else {
            text = gesamt()
            melden(["art": "mic", "text": text, "fertig": false, "genau": true])
        }
    }
    /// Mikrofon aus; die Nachricht ist fertig, sobald hubai alle Abschnitte geprüft hat (oder nach kurzer Wartezeit mit dem iPhone-Text)
    private func abschliessen() {
        guard !fertigGemeldet, !schliesst else { return }
        if stoppNr == nil { abschnittAbgeben() }
        schliesst = true
        stopIntern()
        if offen <= 0 { return fertigMelden() }
        melden(["art": "mic", "text": gesamt(), "fertig": false, "genau": true, "prueft": true])
        let l = lauf
        DispatchQueue.main.asyncAfter(deadline: .now() + warten) { [weak self] in
            guard let s = self, s.lauf == l else { return }
            s.fertigMelden()
        }
    }
    private func fertigMelden() {
        guard !fertigGemeldet else { return }
        fertigGemeldet = true
        text = gesamt()
        melden(["art": "mic", "text": text, "fertig": true, "genau": true])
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
        // Die Aufnahme ist jetzt vollständig: Der letzte Abschnitt geht sofort an hubai, das iPhone liefert seinen Text nach
        if stoppNr == nil, let wav = aufnahme.schneiden() {
            roh.append(teilText)
            stoppNr = roh.count - 1
            if vorlauf > 0 { unterbrochenNr.insert(roh.count - 1) }
            // Seit der Vorab-Erkennung kam nichts mehr dazu: Ihr Ergebnis zählt
            let v = vorab.flatMap { $0.zeit >= letzteSprache ? $0.aufgabe : nil }
            if v == nil { vorabWeg() } else { vorab = nil }
            hubaiFragen(roh.count - 1, wav, vorab: v)
        }
        // Falls das Endergebnis vom iPhone ausbleibt: nach 1,5 s mit dem bisherigen Text abschließen
        let l = lauf
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if self.lauf == l { self.abschliessen() }
        }
    }
    private func stopIntern() {
        if motor.isRunning { motor.stop(); motor.inputNode.removeTap(onBus: 0) }
        anfrage?.endAudio(); anfrage = nil
        aufgabe?.cancel(); aufgabe = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if weckPausiert { weckPausiert = false; Weckwort.shared.weiter() }
    }
    private func ende(fehler: String, id: String?) {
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
