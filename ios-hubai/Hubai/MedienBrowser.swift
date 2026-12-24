// Mediathek: Browser in Hubai (Antonius 03.12., Entwürfe S2/S3). Öffnet SEINE Links bzw. seine Suchseiten mit seinem Begriff.
// Hubai liest hier nichts aus: Die Seite zeigt sich selbst, er wählt. „Zur Mediathek“ gibt nur Adresse und Titel der offenen Seite
// an die Mediathek weiter (window.hubaiNativ {art:"medien-uebernehmen"}), „Als Suchseite speichern“ die Adresse ({art:"medien-quelle"}).
// Pop-ups werden nicht geöffnet. Videos laufen im normalen iOS-Player (Vollbild).
import UIKit
import WebKit
import AVKit

// Werbeblocker (Antonius 03.12.: „uBlock … überall“, auch die Extra-Listen): hubai baut täglich Regeln aus uBlock filters,
// Badware, Annoyances, EasyList (+Germany), EasyPrivacy u. a. (/z/werbeblock); die App kompiliert sie als WKContentRuleList.
final class Werbeblock {
    static let shared = Werbeblock()
    private(set) var liste: WKContentRuleList?
    private let kennung = "hubai-werbeblock"
    private var laeuft = false
    func vorbereiten() {
        WKContentRuleListStore.default().lookUpContentRuleList(forIdentifier: kennung) { l, _ in
            DispatchQueue.main.async {
                if let l = l { self.liste = l }
                let alt = UserDefaults.standard.double(forKey: "werbeblockZeit")
                if l == nil || Date().timeIntervalSince1970 - alt > 86400 { self.holen() }
            }
        }
    }
    private func holen() {
        guard !laeuft else { return }; laeuft = true
        var r = URLRequest(url: Verbindung.zentrale.appendingPathComponent("werbeblock"))
        r.httpMethod = "POST"; r.timeoutInterval = 90
        r.setValue("1", forHTTPHeaderField: "x-zentrale"); r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = Data("{}".utf8)
        URLSession.shared.dataTask(with: r) { d, _, _ in
            guard let d = d, let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let regeln = j["regeln"] as? [Any], regeln.count > 10,
                  let roh = try? JSONSerialization.data(withJSONObject: regeln), let text = String(data: roh, encoding: .utf8) else { DispatchQueue.main.async { self.laeuft = false }; return }
            WKContentRuleListStore.default().compileContentRuleList(forIdentifier: self.kennung, encodedContentRuleList: text) { l, _ in
                DispatchQueue.main.async {
                    self.laeuft = false
                    if let l = l { self.liste = l; UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "werbeblockZeit") }
                }
            }
        }.resume()
    }
}

final class MedienBrowser: UIViewController, WKNavigationDelegate, WKUIDelegate {
    struct Seite { let name: String; let url: URL }
    private let seiten: [Seite]
    private var aktiv: Int
    private let modus: String            // "ansehen" | "suche" | "quelle"
    private let akzent: UIColor
    var ergebnis: (_ art: String, _ url: String, _ titel: String) -> Void = { _, _, _ in }

    private var webs: [Int: WKWebView] = [:]
    private let adresse = UILabel()
    private let chips = UIStackView()
    private let laden = UIProgressView(progressViewStyle: .bar)
    private let zurueck = UIButton(type: .system)
    private let vor = UIButton(type: .system)
    private let haupt = UIButton(type: .system)
    private let rahmen = UIView()
    private var beobachter: [NSKeyValueObservation] = []

    init(seiten: [Seite], start: Int, modus: String, akzent: UIColor) {
        self.seiten = seiten; self.aktiv = max(0, min(start, seiten.count - 1)); self.modus = modus; self.akzent = akzent
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        Werbeblock.shared.vorbereiten()
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.07, green: 0.11, blue: 0.18, alpha: 1)
        let zu = UIButton(type: .system)
        zu.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        zu.tintColor = .white; zu.backgroundColor = UIColor.white.withAlphaComponent(0.1); zu.layer.cornerRadius = 22
        zu.accessibilityLabel = "Schließen"
        zu.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
        adresse.font = .systemFont(ofSize: 13); adresse.textColor = UIColor.white.withAlphaComponent(0.7); adresse.textAlignment = .center
        adresse.backgroundColor = UIColor.white.withAlphaComponent(0.08); adresse.layer.cornerRadius = 12; adresse.clipsToBounds = true
        let teilen = UIButton(type: .system)
        teilen.setImage(UIImage(systemName: "safari"), for: .normal); teilen.tintColor = .white
        teilen.accessibilityLabel = "In Safari öffnen"
        teilen.addAction(UIAction { [weak self] _ in if let u = self?.webs[self?.aktiv ?? 0]?.url { UIApplication.shared.open(u) } }, for: .touchUpInside)
        let oben = UIStackView(arrangedSubviews: [zu, adresse, teilen]); oben.spacing = 10; oben.alignment = .center

        chips.spacing = 8
        let chipScroll = UIScrollView(); chipScroll.showsHorizontalScrollIndicator = false; chipScroll.addSubview(chips)
        chips.translatesAutoresizingMaskIntoConstraints = false
        for (i, s) in seiten.enumerated() {
            let b = UIButton(type: .system)
            b.setTitle(s.name, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
            b.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14); b.layer.cornerRadius = 22; b.tag = i
            b.addAction(UIAction { [weak self] _ in self?.zeige(i) }, for: .touchUpInside)
            chips.addArrangedSubview(b)
        }
        chipScroll.isHidden = seiten.count < 2

        laden.progressTintColor = akzent; laden.trackTintColor = .clear
        rahmen.backgroundColor = .white

        for (b, s) in [(zurueck, "chevron.left"), (vor, "chevron.right")] {
            b.setImage(UIImage(systemName: s, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)), for: .normal)
            b.tintColor = .white; b.backgroundColor = UIColor.white.withAlphaComponent(0.1); b.layer.cornerRadius = 22
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true; b.heightAnchor.constraint(equalToConstant: 44).isActive = true
        }
        zurueck.accessibilityLabel = "Zurück"
        vor.accessibilityLabel = "Vorwärts"
        zurueck.addAction(UIAction { [weak self] _ in self?.web?.goBack() }, for: .touchUpInside)
        vor.addAction(UIAction { [weak self] _ in self?.web?.goForward() }, for: .touchUpInside)
        haupt.setTitle(modus == "quelle" ? "Als Suchseite speichern" : "＋ Zur Mediathek", for: .normal)
        haupt.titleLabel?.font = .systemFont(ofSize: 16, weight: .bold); haupt.setTitleColor(.white, for: .normal)
        haupt.backgroundColor = akzent; haupt.layer.cornerRadius = 22
        haupt.heightAnchor.constraint(equalToConstant: 44).isActive = true
        haupt.addAction(UIAction { [weak self] _ in self?.uebernehmen() }, for: .touchUpInside)
        let unten = UIStackView(arrangedSubviews: [zurueck, vor, haupt]); unten.spacing = 10; unten.alignment = .center

        for v in [oben, chipScroll, rahmen, laden, unten] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            oben.topAnchor.constraint(equalTo: g.topAnchor, constant: 6), oben.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14), oben.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            zu.widthAnchor.constraint(equalToConstant: 44), zu.heightAnchor.constraint(equalToConstant: 44), adresse.heightAnchor.constraint(equalToConstant: 36), teilen.widthAnchor.constraint(equalToConstant: 44), teilen.heightAnchor.constraint(equalToConstant: 44),
            chipScroll.topAnchor.constraint(equalTo: oben.bottomAnchor, constant: 8), chipScroll.leadingAnchor.constraint(equalTo: view.leadingAnchor), chipScroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            chipScroll.heightAnchor.constraint(equalToConstant: seiten.count < 2 ? 0 : 44),
            chips.leadingAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.leadingAnchor, constant: 14), chips.trailingAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.trailingAnchor, constant: -14),
            chips.topAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.topAnchor), chips.bottomAnchor.constraint(equalTo: chipScroll.contentLayoutGuide.bottomAnchor), chips.heightAnchor.constraint(equalTo: chipScroll.frameLayoutGuide.heightAnchor),
            rahmen.topAnchor.constraint(equalTo: chipScroll.bottomAnchor, constant: 8), rahmen.leadingAnchor.constraint(equalTo: view.leadingAnchor), rahmen.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            laden.topAnchor.constraint(equalTo: rahmen.topAnchor), laden.leadingAnchor.constraint(equalTo: view.leadingAnchor), laden.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            unten.topAnchor.constraint(equalTo: rahmen.bottomAnchor, constant: 8), unten.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14), unten.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            unten.bottomAnchor.constraint(equalTo: g.bottomAnchor, constant: -6),
        ])
        haupt.isHidden = modus == "ansehen"
        if modus == "ansehen" {
            // Antonius 03.12.: „ohne das drum herum … direkt Vollbild“: keine Leisten, Seite bis an den Rand, nur ein kleines X
            view.backgroundColor = .black
            [oben, chipScroll, unten, laden].forEach { $0.isHidden = true }
            NSLayoutConstraint.deactivate(view.constraints.filter { ($0.firstItem as? UIView) === rahmen || ($0.secondItem as? UIView) === rahmen })
            NSLayoutConstraint.activate([rahmen.topAnchor.constraint(equalTo: view.topAnchor), rahmen.bottomAnchor.constraint(equalTo: view.bottomAnchor),
                                         rahmen.leadingAnchor.constraint(equalTo: view.leadingAnchor), rahmen.trailingAnchor.constraint(equalTo: view.trailingAnchor)])
            let x = GrosseTaste(type: .system)   // bleibt klein zu sehen, reagiert aber auf 44 Punkten
            x.accessibilityLabel = "Schließen"
            x.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .bold)), for: .normal)
            x.tintColor = .white; x.backgroundColor = UIColor.black.withAlphaComponent(0.45); x.layer.cornerRadius = 17
            x.addAction(UIAction { [weak self] _ in self?.dismiss(animated: true) }, for: .touchUpInside)
            x.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(x)
            NSLayoutConstraint.activate([x.topAnchor.constraint(equalTo: g.topAnchor, constant: 4), x.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
                                         x.widthAnchor.constraint(equalToConstant: 34), x.heightAnchor.constraint(equalToConstant: 34)])
            rahmen.backgroundColor = .black
        }
        zeige(aktiv)
    }

    private var web: WKWebView? { webs[aktiv] }
    override var prefersStatusBarHidden: Bool { modus == "ansehen" }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }

    private func zeige(_ i: Int) {
        aktiv = i
        for case let b as UIButton in chips.arrangedSubviews {
            let an = b.tag == i
            b.backgroundColor = an ? akzent : UIColor.white.withAlphaComponent(0.1); b.setTitleColor(.white, for: .normal)
        }
        webs.values.forEach { $0.isHidden = true }
        let w: WKWebView
        if let alt = webs[i] { w = alt } else {
            let cfg = WKWebViewConfiguration()
            cfg.allowsInlineMediaPlayback = true
            cfg.mediaTypesRequiringUserActionForPlayback = []
            cfg.websiteDataStore = .default()
            if #available(iOS 15.4, *) { cfg.preferences.isElementFullscreenEnabled = true }
            if let l = Werbeblock.shared.liste { cfg.userContentController.add(l) }
            w = WKWebView(frame: rahmen.bounds, configuration: cfg)
            w.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            if modus == "ansehen" { w.scrollView.contentInsetAdjustmentBehavior = .never; w.isOpaque = false; w.backgroundColor = .black }
            w.navigationDelegate = self; w.uiDelegate = self; w.allowsBackForwardNavigationGestures = true
            rahmen.addSubview(w); webs[i] = w
            beobachter.append(w.observe(\.estimatedProgress) { [weak self] w, _ in DispatchQueue.main.async { self?.fortschritt(w) } })
            beobachter.append(w.observe(\.url) { [weak self] w, _ in DispatchQueue.main.async { self?.knoepfe(w) } })
            w.load(URLRequest(url: seiten[i].url))
        }
        w.isHidden = false
        knoepfe(w); fortschritt(w)
    }
    private func fortschritt(_ w: WKWebView) {
        guard w === web else { return }
        laden.isHidden = w.estimatedProgress >= 1; laden.setProgress(Float(w.estimatedProgress), animated: true)
    }
    private func knoepfe(_ w: WKWebView) {
        guard w === web else { return }
        adresse.text = "  " + (w.url?.host ?? "") + (w.url?.path ?? "") + "  "
        zurueck.alpha = w.canGoBack ? 1 : 0.35; vor.alpha = w.canGoForward ? 1 : 0.35
    }
    private func uebernehmen() {
        guard let w = web, let u = w.url?.absoluteString, u.hasPrefix("http") else { return }
        let titel = w.title ?? ""
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss(animated: true) { self.ergebnis(self.modus == "quelle" ? "medien-quelle" : "medien-uebernehmen", u, titel) }
    }

    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { knoepfe(w); fortschritt(w) }
    // Nur Web-Links in diesem Fenster; App-Links (z. B. Netflix) an iOS, alles andere nicht
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let u = a.request.url, let s = u.scheme?.lowercased() else { return decisionHandler(.cancel) }
        if ["http", "https", "about", "blob", "data"].contains(s) { return decisionHandler(.allow) }
        if a.navigationType == .linkActivated { UIApplication.shared.open(u) }
        decisionHandler(.cancel)
    }
    // Pop-ups/neue Fenster: nicht öffnen (Werbung). Ein echter Klick auf einen Link mit target=_blank lädt im selben Fenster.
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? {
        if a.navigationType == .linkActivated, let u = a.request.url { w.load(URLRequest(url: u)) }
        return nil
    }
}

// Direkte Video-Links (seine eigenen .mp4/.m3u8 oder Videos aus ARD/ZDF & Co.): eigener Player, sofort Vollbild und Start.
final class MedienPlayer: AVPlayerViewController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .allButUpsideDown }
    static func zeigen(_ url: URL, titel: String, auf vc: UIViewController) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let p = MedienPlayer()
        let item = AVPlayerItem(url: url)
        if !titel.isEmpty { let m = AVMutableMetadataItem(); m.identifier = .commonIdentifierTitle; m.value = titel as NSString; item.externalMetadata = [m] }
        p.player = AVPlayer(playerItem: item)
        p.modalPresentationStyle = .fullScreen
        p.entersFullScreenWhenPlaybackBegins = true
        p.allowsPictureInPicturePlayback = true
        vc.present(p, animated: true) { p.player?.play() }
    }
}

/// Kleine Taste mit mindestens 44 Punkten Tippfläche rundherum
private final class GrosseTaste: UIButton {
    override func point(inside p: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2)).contains(p)
    }
}
