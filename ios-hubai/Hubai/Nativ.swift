// Hubai nativ, Schritt 1 (Antonius 27.11.: „ich will dass es keine Browser-App mehr ist“, Entwürfe N1–N3, „Hast mein ok“):
// echte iOS-Leiste unten (UIKit) und der Hubai-Chat in SwiftUI. Die übrigen Seiten bleiben vorerst im Web-Kern (hubai-app.js).
// Die Leiste bekommt ihre Knöpfe von der Seite (Brücke „leiste“), der Chat spricht direkt mit hubai (/z/chat, /z/chat-senden …).
import UIKit
import SwiftUI
import PhotosUI
import CoreTransferable
import UniformTypeIdentifiers
import Combine
import CryptoKit
import LocalAuthentication

// MARK: - Farben

extension UIColor {
    convenience init?(hubaiHex s: String?) {
        guard let s = s, s.count == 7, s.hasPrefix("#"), let v = UInt32(s.dropFirst(), radix: 16) else { return nil }
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Verbindung zu hubai

enum HubaiAPI {
    static var basis: URL { Verbindung.basis }

    static func post(_ teil: String, _ daten: [String: Any], frist: TimeInterval = 30) async throws -> [String: Any] {
        var r = URLRequest(url: basis.appendingPathComponent("z/" + teil), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: frist)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try JSONSerialization.data(withJSONObject: daten)
        let (d, antwort) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        if let h = antwort as? HTTPURLResponse, h.statusCode >= 400 {
            throw NSError(domain: SendeFehler.domain, code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: (j["fehler"] as? String) ?? "Fehler \(h.statusCode)", SendeFehler.artSchluessel: (j["art"] as? String) ?? "", SendeFehler.satzSchluessel: j["fehler"] is String])
        }
        return j
    }

    /// Kein Netz, oder Hubai startet gerade neu (dann antwortet nur der Vorbau): Ob die Anfrage ankam, ist offen.
    static func ohneAntwort(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSURLErrorDomain { return true }
        return e.domain == SendeFehler.domain && [502, 503, 504].contains(e.code) && e.userInfo[SendeFehler.satzSchluessel] as? Bool != true
    }

    /// Schutz je Sache (Umbau Schritt 3): mit Face ID entsperren (15 Minuten), z. B. vor dem Ja auf einer Karte im Chat.
    /// Geht nur, wenn das Hauptpasswort im Schlüsselbund gemerkt ist; sonst false.
    static func entsperren(grund: String) async -> Bool {
        guard Schluessel.vorhanden() else { return false }
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Abbrechen"
        ctx.localizedFallbackTitle = "Code eingeben"
        guard let ok = try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: grund), ok, let pw = Schluessel.lesen() else { return false }
        return (try? await post("sitzung", ["passwort": pw, "faceid": true])) != nil
    }

    /// Datei in die Ablage (Ordner Eingang), Antwort: abgelegter Pfad
    static func hochladen(_ daten: Data, name: String, kennung: UUID? = nil) async throws -> String {
        var k = URLComponents(url: basis.appendingPathComponent("z/hochladen"), resolvingAgainstBaseURL: false)!
        k.queryItems = [URLQueryItem(name: "ordner", value: "Eingang"), URLQueryItem(name: "name", value: name)]
        var r = URLRequest(url: k.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        if let kennung { r.setValue(kennung.uuidString, forHTTPHeaderField: "x-hubai-upload") }
        r.httpBody = daten
        let (d, antwort) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        if let h = antwort as? HTTPURLResponse, h.statusCode >= 400 {
            throw NSError(domain: "Hubai", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: (j["fehler"] as? String) ?? "Hochladen ging nicht"])
        }
        return (j["abgelegt"] as? String) ?? (j["pfad"] as? String) ?? ""
    }

    /// Genaue Spracherkennung auf hubai (Antonius 10.12.): Aufnahme als WAV (16 kHz mono), Antwort ist der Text.
    /// nil, wenn hubai nicht rechtzeitig antwortet; dann gilt der Text vom iPhone.
    static func erkennen(_ wav: Data, zeit: TimeInterval) async -> String? {
        var r = URLRequest(url: basis.appendingPathComponent("z/erkennen"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: zeit)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("audio/wav", forHTTPHeaderField: "content-type")
        r.httpBody = wav
        guard let (d, antwort) = try? await URLSession.shared.data(for: r),
              let h = antwort as? HTTPURLResponse, h.statusCode == 200,
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
        return j["text"] as? String
    }

    /// Ton für einen Satz mit einer Stimme von hubai (Antonius 10.12.). nil, wenn hubai nicht antwortet; dann spricht das iPhone.
    static func sprechen(_ text: String, stimme: String) async -> Data? {
        var r = URLRequest(url: basis.appendingPathComponent("z/sprechen"), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try? JSONSerialization.data(withJSONObject: ["text": text, "stimme": stimme])
        guard let (d, antwort) = try? await URLSession.shared.data(for: r),
              let h = antwort as? HTTPURLResponse, h.statusCode == 200,
              (h.value(forHTTPHeaderField: "content-type") ?? "").hasPrefix("audio/"), d.count > 100 else { return nil }
        return d
    }

    static func dateiURL(_ pfad: String) -> URL {
        let teile = pfad.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/?#"))) ?? String($0) }
        return URL(string: basis.absoluteString + "/z/datei/" + teile.joined(separator: "/"))!
    }

    // MARK: Vorschaubilder (W-154): hubai macht zu jeder Datei, die man sich ansehen kann, ein Bild. Dieselbe Liste steht in vorschaubild.mjs.
    private static let mitVorschau = Set(("png jpg jpeg gif webp svg svgz heic heif avif bmp tif tiff ico psd tga mp4 mov m4v webm avi mkv 3gp mpg mpeg wmv mp3 m4a wav aac flac ogg oga opus caf aif aiff "
        + "stl 3mf obj glb gltf ply step stp iges igs txt md log csv tsv json jsonl srt vtt yml yaml xml ini js mjs cjs ts py sh sql swift ino c h cpp css patch diff gpx kml geojson zip ttf otf "
        + "pages numbers key pdf html htm doc docx xls xlsx ppt pptx rtf odt ods odp odg dxf vsd vsdx").split(separator: " ").map(String.init))
    static func hatVorschau(_ pfad: String) -> Bool { mitVorschau.contains((pfad as NSString).pathExtension.lowercased()) }
    static func ansichtURL(_ datei: URL, _ ansicht: String) -> URL { URL(string: datei.absoluteString + "?ansicht=" + ansicht) ?? datei }
    static func vorschauURL(_ pfad: String) -> URL { ansichtURL(dateiURL(pfad), "bild") }
    /// Zum Zeigen im Chat und im Vollbild. Was iOS nicht selbst als Bild liest (SVG, PSD …), kommt fertig gezeichnet von hubai.
    static func bildURL(_ pfad: String) -> URL { ChatParser.nurVonHubai(pfad) ? ansichtURL(dateiURL(pfad), "bild&gross=1") : dateiURL(pfad) }
}

// MARK: - Leiste unten (echtes iOS-Bauteil, Entwurf N1)

struct LeistenKnopf { let id: String; let titel: String; let symbol: String; let an: Bool; var farbe: UIColor? = nil }  // farbe: Bereichsfarbe (einheitliches Design 08.12.)

final class HubaiLeiste: UIView, UIGestureRecognizerDelegate {
    var tippen: ((String) -> Void)?
    var hubai: (() -> Void)?
    var lang: (() -> Void)?
    var fabMenue: ((String) -> Void)?   // lange auf den Hubai-Knopf drücken (Entwurf H1)
    // Antonius 27.11. (IMG_5263): „nicht mehr so schön … Wörter abgeschnitten … immer noch zu hoch“
    // → flacher (50 pt statt 56), unten nur ein knapper Rand zum Home-Strich, Farbe wie die Seite, Namen verkleinern sich statt abzuschneiden
    static let hoehe: CGFloat = 50
    static func gesamt(_ unten: CGFloat) -> CGFloat { hoehe + (unten > 0 ? max(unten - 16, 8) : 6) }
    private let hinten = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterial))
    private let farbe = UIView()
    private let linie = UIView()
    private final class LeistenBand: UIScrollView {
        override func touchesShouldCancel(in view: UIView) -> Bool {
            if view is UIControl { return true }
            return super.touchesShouldCancel(in: view)
        }
    }
    /// Ein Knopf der Leiste. Im neuen Aussehen bleibt er bei gleicher Belegung stehen, damit Druck, Bewegung und VoiceOver nicht abreißen.
    private final class LeistenTaste: UIControl {
        var id = ""
        let inhalt = UIView()
        let bild = UIImageView()
        let titel = UILabel()

        /// Der Inhalt gibt beim Drücken weich nach. Der Rahmen des Knopfs bleibt für Markierung und zielFuerZug stehen.
        func druck(_ an: Bool, still: Bool) {
            let klein = an && !still
            HubaiLeiste.federn(an ? 0.2 : 0.45, daempfung: an ? 1 : 0.6, still: still) {
                self.inhalt.alpha = an ? 0.6 : 1
                self.inhalt.transform = klein ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }

        /// Das Symbol des neu gewählten Bereichs federt einmal auf. Die Ebene selbst bleibt auf 1, also bleibt nie etwas klein stehen.
        func aufspringen() {
            let auf = CASpringAnimation(keyPath: "transform.scale")
            auf.fromValue = 0.82
            auf.toValue = 1.0
            auf.stiffness = 320
            auf.damping = 20
            auf.duration = auf.settlingDuration
            bild.layer.add(auf, forKey: "hubai.auf")
        }
    }
    /// Die Kugel nimmt im neuen Aussehen auch den schmalen Streifen bis zu ihren Nachbarn an.
    private final class KugelTaste: UIButton {
        var rand = CGSize.zero
        override func point(inside p: CGPoint, with e: UIEvent?) -> Bool {
            bounds.insetBy(dx: -rand.width, dy: -rand.height).contains(p)
        }
    }
    private let band = LeistenBand()
    private(set) var neu = false
    private(set) var ruhig = false   // Hubais eigene Einstellung „Bewegung: Weniger“, nur neues Aussehen
    private var still: Bool { ruhig || UIAccessibility.isReduceMotionEnabled }
    private var freieKnoepfe: [LeistenTaste] = []
    private var zielBreiten: [CGFloat] = []
    private var auswahl: Int?
    private var ausrichten = false
    private var belegung: [LeistenKnopf] = []
    private var markierung: Int?
    // Neues Aussehen (Antonius 25.12., wie in der Claude-App): nur Symbole direkt auf der Seite, das gewählte auf einer runden Fläche
    private let auslauf = CAGradientLayer()   // Die Seite verschwindet weich unter der Leiste, ohne Kante.
    private var seite: UIColor = HINTERGRUND
    private let marke = UIView()
    private var markePlatz: CGRect?
    private var markeSofort = true   // Belegung, Breite, Schrift neu oder Leiste nicht zu sehen: ohne Gleiten an den Platz
    private static let leise = UIColor { Grund.leise.ui(hell: $0.userInterfaceStyle != .dark) }
    private static let deutlich = UIColor { Grund.text.ui(hell: $0.userInterfaceStyle != .dark) }

    /// Feder wie Bewegung.feder (0,35 s Antwort), immer von der sichtbaren Lage aus. Bei wenig Bewegung sofort.
    private static func federn(_ dauer: TimeInterval = 0.45, daempfung: CGFloat = 0.78, still: Bool, schritt: @escaping () -> Void) {
        guard !still else { schritt(); return }
        UIView.animate(withDuration: dauer, delay: 0, usingSpringWithDamping: daempfung, initialSpringVelocity: 0,
                       options: [.beginFromCurrentState, .allowUserInteraction], animations: schritt)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if neu && traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) { grund() }
        if neu && previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory {
            markeSofort = true
            setzen(belegung, akzent: akzent, hintergrund: seite, hubai: stelle, neu: true, ruhig: ruhig, ziel: markierung)
        }
    }
    private let links = UIStackView()
    private let rechts = UIStackView()
    var liveStart: (() -> Void)?
    private var klassischesMenue: UIMenu?
    private lazy var halten = UILongPressGestureRecognizer(target: self, action: #selector(kugelHalten(_:)))
    private lazy var drehen = UIPanGestureRecognizer(target: self, action: #selector(kugelDrehen(_:)))

    @objc private func kugelHalten(_ g: UILongPressGestureRecognizer) {
        guard neu, g.state == .began else { return }
        fab.cancelTracking(with: nil)
        loslassen()
        liveStart?()
    }

    /// Ziehen dreht die Kugel frei, dann öffnet sie nichts. Ruhig gehalten startet das Gespräch.
    @objc private func kugelDrehen(_ g: UIPanGestureRecognizer) {
        switch g.state {
        case .began:
            let weg = g.translation(in: kugelbild), ort = g.location(in: kugelbild)
            loslassen()
            kugelbild.greifen(CGPoint(x: ort.x - weg.x, y: ort.y - weg.y))
            kugelbild.ziehen(ort)
        case .changed: kugelbild.ziehen(g.location(in: kugelbild))
        case .ended, .cancelled, .failed: kugelbild.auslassen()
        default: break
        }
    }
    /// Wo die Kugel gerade steht: Von dort wächst das Gespräch auf.
    func kugelOrt(in ziel: UIView) -> CGRect { kugelbild.convert(kugelbild.bounds, to: ziel) }

    /// Neues Aussehen: Die Kugel federt zurück und dreht wieder ruhig.
    private func loslassen() {
        kugelbild.gedrueckt = false
        Self.federn(daempfung: 0.6, still: still) { self.fab.transform = .identity }
    }

    /// Nur im neuen Aussehen und nur solange die Leiste zu sehen ist. Fenster, Hintergrund und „Bewegung reduzieren“ prüft die Kugel selbst.
    private func kugelAbgleichen() {
        kugelbild.bewegen(neu && !ruhig && !isHidden)
        drehen.isEnabled = neu && !still
    }
    override var isHidden: Bool { didSet { kugelAbgleichen() } }
    /// Der Chat liegt als Blatt ganz über der Leiste, ohne sie aus dem Fenster zu nehmen.
    var verdeckt: (() -> Bool)? { didSet { kugelbild.verdeckt = verdeckt } }

    private let fab = KugelTaste(type: .custom)
    private let fabVerlauf = CAGradientLayer()
    private let fabGlanz = CAGradientLayer()
    private let kugelbild = KugelView(frame: .zero)   // dreht sich nur innen: Der Druck liegt auf fab
    private var akzent = AKZENT

    override init(frame: CGRect) {
        super.init(frame: frame)
        auslauf.isHidden = true
        auslauf.locations = [0, 0.3, 1]
        layer.addSublayer(auslauf)
        addInteraction(UILargeContentViewerInteraction(delegate: nil))
        addSubview(hinten)
        farbe.backgroundColor = HINTERGRUND.withAlphaComponent(0.9)
        addSubview(farbe)
        linie.backgroundColor = UIColor.separator.withAlphaComponent(0.5)
        addSubview(linie)
        band.showsHorizontalScrollIndicator = false
        band.contentInsetAdjustmentBehavior = .never
        band.canCancelContentTouches = true
        band.delaysContentTouches = false
        addSubview(band)
        for s in [links, rechts] { s.axis = .horizontal; s.distribution = .fillEqually; s.alignment = .fill; band.addSubview(s) }
        marke.isHidden = true
        marke.alpha = 0
        marke.isUserInteractionEnabled = false
        band.insertSubview(marke, at: 0)
        // Einheitliches Design (08.12.): Hubai-Kugel wie in App, Windows, Android und Auto – Verlauf Blau → Violett → Lila, Glanzpunkt oben links
        fab.layer.cornerRadius = 26
        fabVerlauf.cornerRadius = 26
        fabVerlauf.type = .conic
        fabVerlauf.startPoint = CGPoint(x: 0.5, y: 0.5)
        fabVerlauf.endPoint = CGPoint(x: 0.5, y: 0)
        fabVerlauf.colors = [UIColor(hubaiHex: "#5B9BFF")!.cgColor, UIColor(hubaiHex: "#7A5CFF")!.cgColor, UIColor(hubaiHex: "#B45CFF")!.cgColor, UIColor(hubaiHex: "#5B9BFF")!.cgColor]
        fabVerlauf.masksToBounds = true
        fab.layer.insertSublayer(fabVerlauf, at: 0)
        fabGlanz.type = .radial
        fabGlanz.colors = [UIColor.white.withAlphaComponent(0.55).cgColor, UIColor.white.withAlphaComponent(0).cgColor]
        fabGlanz.startPoint = CGPoint(x: 0.32, y: 0.28)
        fabGlanz.endPoint = CGPoint(x: 0.75, y: 0.7)
        fabGlanz.cornerRadius = 26
        fab.layer.insertSublayer(fabGlanz, above: fabVerlauf)
        kugelbild.isHidden = true
        fab.addSubview(kugelbild)
        fab.layer.shadowColor = UIColor(hubaiHex: "#7A5CFF")!.cgColor
        fab.layer.shadowOpacity = 0.55
        fab.layer.shadowRadius = 12
        fab.layer.shadowOffset = CGSize(width: 0, height: 5)
        // Entwurf H1: leuchtende Kugel mit Funkeln; tippen = neuer Chat, lange drücken = Menü
        fab.menu = UIMenu(children: [
            UIAction(title: "Neuer Chat", image: UIImage(systemName: "square.and.pencil")) { [weak self] _ in self?.fabMenue?("neu") },
            UIAction(title: "Letzter Chat", image: UIImage(systemName: "clock.arrow.circlepath")) { [weak self] _ in self?.fabMenue?("letzter") },
            UIAction(title: "Foto an Hubai", image: UIImage(systemName: "camera")) { [weak self] _ in self?.fabMenue?("kamera") },
            UIAction(title: "Sprachmodus", image: UIImage(systemName: "waveform")) { [weak self] _ in self?.fabMenue?("sprache") },
        ])
        klassischesMenue = fab.menu
        halten.minimumPressDuration = 0.4
        halten.cancelsTouchesInView = true
        halten.isEnabled = false
        fab.addGestureRecognizer(halten)
        drehen.maximumNumberOfTouches = 1
        drehen.isEnabled = false
        fab.addGestureRecognizer(drehen)
        // Auf der Kugel dreht der Finger sie, daneben schiebt er weiter die Leiste.
        band.panGestureRecognizer.require(toFail: drehen)
        fab.showsMenuAsPrimaryAction = false
        fab.tintColor = .white
        fab.accessibilityLabel = "Hubai"
        fab.addAction(UIAction { [weak self] _ in UIImpactFeedbackGenerator(style: .medium).impactOccurred(); self?.hubai?() }, for: .touchUpInside)
        fab.addAction(UIAction { [weak self] _ in guard self?.still == false else { return }; UIView.animate(withDuration: 0.12) { self?.fab.transform = CGAffineTransform(scaleX: 0.92, y: 0.92) } }, for: .touchDown)
        fab.addAction(UIAction { [weak self] _ in self?.kugelbild.gedrueckt = true }, for: [.touchDown, .touchDragEnter])
        fab.addAction(UIAction { [weak self] _ in self?.kugelbild.gedrueckt = false }, for: .touchDragExit)
        fab.addAction(UIAction { [weak self] _ in self?.kugelbild.schwung() }, for: .touchUpInside)
        fab.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.kugelbild.gedrueckt = false
            if self.neu { self.loslassen() }
            else { UIView.animate(withDuration: 0.18) { self.fab.transform = .identity } }
        }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        band.addSubview(fab)
        fab.accessibilityHint = "Öffnet einen neuen Chat. Gedrückt halten für weitere Aktionen."
        let lg = UILongPressGestureRecognizer(target: self, action: #selector(langGedrueckt(_:)))
        lg.minimumPressDuration = 0.6
        lg.delegate = self
        addGestureRecognizer(lg)
    }
    required init?(coder: NSCoder) { fatalError() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // Bei sehr großer Schrift zeigt langes Drücken den Namen groß an. Bearbeiten geht dann über VoiceOver und die Einstellungen.
        !(neu && traitCollection.preferredContentSizeCategory.isAccessibilityCategory) && !fab.point(inside: touch.location(in: fab), with: nil)
    }

    @objc private func langGedrueckt(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }

        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        lang?()
    }

    // Stelle des Hubai-Knopfs unter den Knöpfen (Antonius 08.12.: frei setzbar): 0 = ganz links, anzahl = ganz rechts
    private var anzahl = 0
    private var stelle = 0

    func setzen(_ k: [LeistenKnopf], akzent a: UIColor?, hintergrund bg: UIColor? = nil, hubai h: Int? = nil, neu: Bool = false, ruhig: Bool = false, ziel: Int? = nil) {
        if self.neu != neu {
            kugelbild.gedrueckt = false
            fab.menu = neu ? nil : klassischesMenue
            halten.isEnabled = neu
            fab.accessibilityHint = neu ? "Öffnet die Übersicht. Gedrückt halten für ein Live-Gespräch." : "Öffnet einen neuen Chat. Gedrückt halten für weitere Aktionen."
            fab.accessibilityCustomActions = neu ? [
                UIAccessibilityCustomAction(name: "Live-Gespräch") { [weak self] _ in
                    guard let self, self.neu else { return false }
                    self.liveStart?()
                    return true
                }
            ] : nil
        }
        let warNeu = self.neu
        self.neu = neu
        self.ruhig = neu && ruhig
        kugelbild.isHidden = !neu
        fabVerlauf.isHidden = neu
        fabGlanz.isHidden = neu
        kugelAbgleichen()
        if !neu { fab.layer.shadowPath = nil }
        markierung = ziel
        marke.isHidden = !neu
        for v in [linie, hinten, farbe] { v.isHidden = neu }
        fab.layer.shadowOpacity = neu ? 0.26 : 0.55
        fab.layer.shadowRadius = neu ? 5 : 12
        if neu, let bg { seite = bg }
        grund()
        if let a = a { akzent = a }
        if !neu, let bg = bg { farbe.backgroundColor = bg.withAlphaComponent(0.92) }
        marke.backgroundColor = UIColor.label.withAlphaComponent(0.09)
        var halb = (k.count + 1) / 2
        if let h = h, h >= 0, h <= k.count { halb = h }
        // Gleiche Belegung: Die Knöpfe bleiben stehen und wechseln nur ihren Zustand. Gruppen ändern dabei ihre id, nicht Namen und Symbol.
        let gleich = neu && warNeu && halb == stelle && freieKnoepfe.count == k.count && belegung.count == k.count &&
            zip(belegung, k).allSatisfy { $0.titel == $1.titel && $0.symbol == $1.symbol }
        if !gleich || window == nil || isHidden || alpha < 0.01 { markeSofort = true }
        belegung = k
        anzahl = k.count; stelle = halb
        let nurSymbol = neu || k.count > 8
        zielBreiten = k.map { _ in 48 }
        let aktiv = k.firstIndex { $0.an }
        let wechsel = aktiv != auswahl
        ausrichten = ziel == nil && (ausrichten || wechsel || freieKnoepfe.count != k.count)
        auswahl = aktiv
        links.isHidden = neu; rechts.isHidden = neu
        setNeedsLayout()
        if gleich {
            for (i, x) in k.enumerated() { fuellen(freieKnoepfe[i], x, nurSymbol: true, ziel: ziel == i) }
            if wechsel, !markeSofort, !still, let i = aktiv { freieKnoepfe[i].aufspringen() }
            return
        }
        for s in [links, rechts] { for v in s.arrangedSubviews { s.removeArrangedSubview(v); v.removeFromSuperview() } }
        for b in freieKnoepfe { b.removeFromSuperview() }
        freieKnoepfe.removeAll()
        var reihe: [UIView] = []
        for (i, x) in k.enumerated() {
            let b = knopf(x, nurSymbol: nurSymbol, ziel: neu && ziel == i)
            if neu { band.addSubview(b); freieKnoepfe.append(b) }
            else { (i < halb ? links : rechts).addArrangedSubview(b) }
            reihe.append(b)
        }
        reihe.insert(fab, at: halb)
        band.accessibilityElements = reihe
    }

    /// Der Verlauf löst seine Farben fest auf, deshalb auch beim Wechsel zwischen hell und dunkel neu setzen.
    private func grund() {
        let f = seite.resolvedColor(with: traitCollection)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        auslauf.isHidden = !neu
        auslauf.colors = [f.withAlphaComponent(0).cgColor, f.withAlphaComponent(0.94).cgColor, f.cgColor]
        CATransaction.commit()
    }

    /// Die Markierung gleitet nur beim Wechsel der Auswahl. Ist sie gerade nicht zu sehen, erscheint sie gleich am richtigen Platz.
    private func markeLegen() {
        let sofort = markeSofort || still
        markeSofort = false
        guard let i = auswahl, i != markierung, freieKnoepfe.indices.contains(i) else {
            markeBlenden(0, sofort: sofort)
            return
        }
        let taste = freieKnoepfe[i].frame, breite = min(64, taste.width - 2)
        let platz = CGRect(x: taste.midX - breite / 2, y: taste.midY - 22, width: breite, height: 44)
        let legen: () -> Void = {
            self.marke.frame = platz
            self.marke.layer.cornerRadius = 22
        }
        if sofort || (marke.layer.presentation() ?? marke.layer).opacity < 0.01 {
            marke.layer.removeAllAnimations()
            legen()
        } else if platz != markePlatz {
            Self.federn(still: still, schritt: legen)
        }
        markePlatz = platz
        markeBlenden(1, sofort: sofort)
    }

    private func markeBlenden(_ deckkraft: CGFloat, sofort: Bool) {
        if sofort { marke.layer.removeAnimation(forKey: "opacity"); marke.alpha = deckkraft; return }
        guard marke.alpha != deckkraft else { return }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut],
                       animations: { self.marke.alpha = deckkraft })
    }

    // Web-Geste bleibt in der Seite. Das Ziel folgt der echten Position nach dem Scrollen.
    func zielFuerZug(x: CGFloat) -> Int? {
        guard neu, x.isFinite, band.frame.minX <= x, x <= band.frame.maxX else { return nil }
        let punkt = x - band.frame.minX + band.contentOffset.x
        return freieKnoepfe.firstIndex { $0.frame.minX <= punkt && punkt < $0.frame.maxX }
    }

    private func knopf(_ x: LeistenKnopf, nurSymbol: Bool, ziel: Bool) -> LeistenTaste {
        let b = LeistenTaste()
        b.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Leiste bearbeiten") { [weak self] _ in
            self?.lang?()
            return true
        }]
        let bild = b.bild
        bild.contentMode = .center
        bild.isUserInteractionEnabled = false
        bild.translatesAutoresizingMaskIntoConstraints = false
        var c: [NSLayoutConstraint] = []
        let flaeche: UIView
        if neu {
            flaeche = b.inhalt
            flaeche.isUserInteractionEnabled = false
            flaeche.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(flaeche)
            c += [flaeche.leadingAnchor.constraint(equalTo: b.leadingAnchor), flaeche.trailingAnchor.constraint(equalTo: b.trailingAnchor),
                  flaeche.topAnchor.constraint(equalTo: b.topAnchor), flaeche.bottomAnchor.constraint(equalTo: b.bottomAnchor)]
        } else {
            flaeche = b
            // Aktiver Bereich: weiche Pille in der Bereichsfarbe hinter dem Symbol (wie in der Web-App)
            let pille = UIView()
            pille.backgroundColor = x.an ? (x.farbe ?? akzent).withAlphaComponent(0.18) : .clear
            pille.layer.cornerRadius = 13
            pille.isUserInteractionEnabled = false
            pille.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(pille)
            c += [pille.centerXAnchor.constraint(equalTo: bild.centerXAnchor), pille.centerYAnchor.constraint(equalTo: bild.centerYAnchor),
                  pille.widthAnchor.constraint(equalToConstant: 46), pille.heightAnchor.constraint(equalToConstant: 26)]
        }
        flaeche.addSubview(bild)
        c += [bild.centerXAnchor.constraint(equalTo: flaeche.centerXAnchor), bild.heightAnchor.constraint(equalToConstant: 26)]
        if nurSymbol {
            c.append(bild.centerYAnchor.constraint(equalTo: flaeche.centerYAnchor))
        } else {
            let t = b.titel
            t.textAlignment = .center
            t.adjustsFontSizeToFitWidth = true
            t.minimumScaleFactor = 0.62
            t.lineBreakMode = .byClipping
            t.isUserInteractionEnabled = false
            t.translatesAutoresizingMaskIntoConstraints = false
            flaeche.addSubview(t)
            c += [bild.topAnchor.constraint(equalTo: flaeche.topAnchor, constant: 6),
                  t.topAnchor.constraint(equalTo: bild.bottomAnchor, constant: 1),
                  t.leadingAnchor.constraint(equalTo: flaeche.leadingAnchor, constant: 1),
                  t.trailingAnchor.constraint(equalTo: flaeche.trailingAnchor, constant: -1)]
        }
        NSLayoutConstraint.activate(c)
        fuellen(b, x, nurSymbol: nurSymbol, ziel: ziel)
        b.isAccessibilityElement = true
        b.addAction(UIAction { [weak self, weak b] _ in
            guard let b else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            self?.tippen?(b.id)
        }, for: .touchUpInside)
        if neu {
            b.addAction(UIAction { [weak self, weak b] _ in b?.druck(true, still: self?.still ?? true) }, for: [.touchDown, .touchDragEnter])
            b.addAction(UIAction { [weak self, weak b] _ in b?.druck(false, still: self?.still ?? true) }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        } else {
            b.addAction(UIAction { [weak b] _ in b?.alpha = 0.5 }, for: .touchDown)
            b.addAction(UIAction { [weak b] _ in UIView.animate(withDuration: 0.15) { b?.alpha = 1 } }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        }
        return b
    }

    /// Der Zustand eines Knopfs: Ziel, Farbe, Gewicht und Ansage. Den aktiven Bereich hebt im neuen Aussehen die Markierung dahinter hervor.
    private func fuellen(_ b: LeistenTaste, _ x: LeistenKnopf, nurSymbol: Bool, ziel: Bool) {
        b.id = x.id
        let farbe = ziel ? akzent : x.an ? (neu ? Self.deutlich : x.farbe ?? akzent) : neu ? Self.leise : UIColor.secondaryLabel
        if neu {
            b.backgroundColor = ziel ? akzent.withAlphaComponent(0.2) : .clear
            b.layer.cornerRadius = 28
            // Ohne Namen: Lange drücken zeigt sie bei sehr großer Schrift groß an.
            b.showsLargeContentViewer = true
            b.largeContentTitle = x.titel
            b.largeContentImage = UIImage(systemName: x.symbol)
        }
        let gewicht: UIImage.SymbolWeight = neu ? (x.an ? .medium : .regular) : (x.an ? .semibold : .medium)
        let voll = neu && x.an ? UIImage(systemName: x.symbol + ".fill") : nil
        b.bild.image = (voll ?? UIImage(systemName: x.symbol) ?? UIImage(systemName: "circle"))?.withConfiguration(UIImage.SymbolConfiguration(pointSize: nurSymbol ? 22 : 20, weight: gewicht))
        b.bild.tintColor = farbe
        b.titel.text = x.titel
        b.titel.font = .systemFont(ofSize: 10.5, weight: x.an ? .semibold : .medium)
        b.titel.textColor = farbe
        b.accessibilityLabel = x.titel
        b.accessibilityTraits = x.an ? [.button, .selected] : .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let flaeche = neu ? CGRect(x: 8, y: 0, width: max(0, bounds.width - 16), height: 64) : bounds
        band.isScrollEnabled = neu
        if band.frame.width != flaeche.width { markeSofort = true }
        band.frame = flaeche
        band.clipsToBounds = neu
        CATransaction.begin(); CATransaction.setDisableActions(true)
        auslauf.frame = bounds
        CATransaction.commit()
        hinten.frame = flaeche
        farbe.frame = flaeche
        let radius: CGFloat = neu ? 24 : 26
        for layer in [fab.layer, fabVerlauf, fabGlanz] { layer.cornerRadius = radius }
        if neu {
            let kugelPlatz: CGFloat = 60   // Kugel 48, dazu Luft zur Markierung daneben
            let fest = kugelPlatz + 16
            let breite = max(band.bounds.width, zielBreiten.reduce(0, +) + fest)
            let inhalt = CGSize(width: breite, height: 64)
            if band.contentSize != inhalt { band.contentSize = inhalt }   // sanftes Scrollen zur Auswahl nicht abbrechen
            let extra = (breite - fest - zielBreiten.reduce(0, +)) / CGFloat(max(1, anzahl))
            let knoepfe = freieKnoepfe
            var x: CGFloat = anzahl == 0 ? (breite - kugelPlatz) / 2 : 8
            for i in 0...anzahl {
                if i == stelle {
                    // Größe und Mitte statt Rahmen: Die Kugel kann gerade gedrückt und damit verkleinert sein
                    fab.bounds = CGRect(x: 0, y: 0, width: 48, height: 48)
                    fab.center = CGPoint(x: x + kugelPlatz / 2, y: 32)
                    kugelbild.frame = fab.bounds.insetBy(dx: 2, dy: 2)
                    fab.rand = CGSize(width: (kugelPlatz - 48) / 2, height: 8)
                    fab.layer.shadowPath = UIBezierPath(ovalIn: kugelbild.frame).cgPath
                    x += kugelPlatz
                }
                guard i < anzahl else { break }
                let w = zielBreiten[i] + extra
                knoepfe[i].frame = CGRect(x: x, y: 4, width: w, height: 56)
                x += w
            }
            if ausrichten, let i = auswahl, knoepfe.indices.contains(i) {
                band.scrollRectToVisible(knoepfe[i].frame.insetBy(dx: -8, dy: 0), animated: !markeSofort && !still)
            }
            ausrichten = false
            markeLegen()
            fabVerlauf.frame = fab.bounds
            fabGlanz.frame = fab.bounds
            return
        }
        fab.rand = .zero
        band.contentOffset = .zero
        band.contentSize = bounds.size
        linie.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1 / UIScreen.main.scale)
        let h = HubaiLeiste.hoehe
        let mitte: CGFloat = 66
        // Alle Knöpfe gleich breit; der Hubai-Knopf sitzt zwischen den beiden Seiten, auch ganz links oder ganz rechts
        let platz = max(bounds.width - mitte - 4, 0)
        let breit = anzahl > 0 ? platz / CGFloat(anzahl) : 0
        let l = anzahl > 0 ? breit * CGFloat(stelle) : platz / 2
        links.frame = CGRect(x: 2, y: 0, width: l, height: h)
        rechts.frame = CGRect(x: 2 + l + mitte, y: 0, width: platz - l, height: h)
        fab.frame = CGRect(x: 2 + l + (mitte - 52) / 2, y: h / 2 - 26 - 8, width: 52, height: 52)
        fabVerlauf.frame = fab.bounds
        fabGlanz.frame = fab.bounds
    }

    // Der Hubai-Knopf ragt oben heraus: dort auch Tipps annehmen
    override func hitTest(_ p: CGPoint, with event: UIEvent?) -> UIView? {
        if !neu && !isHidden && alpha > 0.01 && isUserInteractionEnabled && fab.frame.contains(p) { return fab }
        return super.hitTest(p, with: event)
    }

    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool {
        if !neu && fab.frame.contains(p) { return true }
        return super.point(inside: p, with: e)
    }
}

/// Neues Aussehen: eindeutiger VoiceOver-Name; alte Ansicht bleibt ohne eigene Beschriftung.
struct PfeilBeschriftung: ViewModifier {
    let neu: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if neu { content.accessibilityLabel("Zur neuesten Nachricht") } else { content }
    }
}

/// Neues Aussehen: Knöpfe geben beim Drücken weich nach. Die alte Ansicht behält ihren Knopfstil.
private struct NeuerDruck: ViewModifier {
    let neu: Bool
    let ruhig: Bool
    var blass = true
    @ViewBuilder func body(content: Content) -> some View {
        if neu { content.buttonStyle(DruckStil(ruhig: ruhig, blass: blass)) } else { content }
    }
}

/// Neues Aussehen: Ein Wechsel von `wert` läuft weich, die alte Ansicht schaltet wie bisher um.
private struct WeicherWechsel<Wert: Equatable>: ViewModifier {
    let neu: Bool
    let animation: Animation?
    let wert: Wert
    @ViewBuilder func body(content: Content) -> some View {
        if neu { content.animation(animation, value: wert) } else { content }
    }
}

/// Die bestehende Scrollbewegung beobachten. Bloßes Berühren, automatische
/// Animationen und Größenänderungen durch die Tastatur zählen nicht als Wischen.
private struct LeseBewegung: ViewModifier {
    let neu: Bool
    let begonnen: () -> Void

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 18.0, *), neu {
            content.onScrollPhaseChange { _, phase in
                if phase == .interacting { begonnen() }
            }
        } else { content }
    }
}

/// Entscheidet, ob der Verlauf bei einer Änderung zum Ende springt. Alte Ansicht: immer wie bisher.
enum VerlaufFolgen {
    /// vorher/jetzt = Nachrichtenzahl vor und nach der Änderung. Erste Ladung = 0 → mehr; eigene = lokal gesendete Nachricht (id "lokal-…") während des Sendens.
    static func folgt(neu: Bool, amEnde: Bool, vorher: Int = 0, jetzt: Int = 0, letzteId: String? = nil, letzteWer: String? = nil, sendet: Bool = false) -> Bool {
        if !neu || amEnde { return true }
        guard jetzt > vorher else { return false }
        let erste = vorher == 0
        let eigene = sendet && letzteWer == "du" && (letzteId?.hasPrefix("lokal-") ?? false)
        return erste || eigene
    }
}

/// Welche Antworten beim Nachladen wirklich neu sind und deshalb weich hereinkommen (nur neues Aussehen).
enum FrischeAntworten {
    /// alt/neu = Verlauf laut Server vor und nach dem Abruf. Nichts ist frisch bei der ersten Ladung, bei verschobenem
    /// Verlauf oder wenn der Text schon live zu lesen war. Eigene Nachrichten zählen nie: Ihre Blase stand schon da.
    static func ids(alt: [ChatNachricht], neu: [ChatNachricht], geladen: Bool, liveGezeigt: Bool) -> [String] {
        guard geladen, !liveGezeigt else { return [] }
        return angehaengt(alt: alt, neu: neu).filter { $0.wer == "claude" }.map { $0.id }
    }

    static func angehaengt(alt: [ChatNachricht], neu: [ChatNachricht]) -> [ChatNachricht] {
        guard neu.count > alt.count, zip(alt, neu).allSatisfy({ $0.id == $1.id }) else { return [] }
        return Array(neu.dropFirst(alt.count))
    }
}

// MARK: - Hubai-Chat (Entwürfe N3, C1–C5, H2, H5)

struct ChatNachricht: Identifiable, Equatable {
    // Swift betrachtet etwa „Ä“ und „A“ mit folgendem Trema als gleich.
    // Der Server kann unter diesen Pfaden zwei verschiedene Dateien halten.
    // Auch im Antworttext können Dateikarten stehen.
    @propertyWrapper
    struct Wortlaut: Equatable {
        let wrappedValue: String
        init(wrappedValue: String) { self.wrappedValue = wrappedValue }
        static func == (links: Self, rechts: Self) -> Bool {
            links.wrappedValue.utf8.elementsEqual(rechts.wrappedValue.utf8)
        }
    }

    @propertyWrapper
    struct AntwortTeil: Equatable {
        var wrappedValue: String?
        static func == (links: Self, rechts: Self) -> Bool {
            links.wrappedValue.map { Wortlaut(wrappedValue: $0) } == rechts.wrappedValue.map { Wortlaut(wrappedValue: $0) }
        }
    }

    @propertyWrapper
    struct AnhangPfade: Equatable {
        var wrappedValue: [String]

        static func == (links: Self, rechts: Self) -> Bool {
            links.wrappedValue.elementsEqual(rechts.wrappedValue) { $0.utf8.elementsEqual($1.utf8) }
        }
    }

    struct DateiPlatz: Identifiable {
        struct ID: Hashable {
            let pfad: Data
            let vorkommen: Int
        }
        let id: ID
        let pfad: String
    }

    static func dateiPlaetze(_ pfade: [String]) -> [DateiPlatz] {
        var zaehler = [Data: Int]()
        return pfade.map { pfad in
            let bytes = Data(pfad.utf8)
            let nr = zaehler[bytes, default: 0]
            zaehler[bytes] = nr + 1
            return DateiPlatz(id: .init(pfad: bytes, vorkommen: nr), pfad: pfad)
        }
    }

    // Bei gleicher Sendezeit kann der Server die Kennungen im größeren
    // Ausschnitt neu durchnummerieren. Nur die Lesestelle wiederfinden.
    func lesestelle(in liste: [ChatNachricht]) -> String? {
        // Ein früherer Thread kann beim Nachladen vor den bisherigen in
        // denselben Bogen rücken. Der bisher erste bleibt die Lesestelle.
        if wer == "threads" {
            let ziele = liste.filter { n in
                guard n.wer == wer else { return false }
                guard let erster = threads.first?.id else { return n.id == id }
                return n.threads.contains { $0.id == erster }
            }
            guard ziele.count == 1, let ziel = ziele.first,
                  liste.lazy.filter({ $0.id == ziel.id }).count == 1 else { return nil }
            return ziel.id
        }
        // Beim Übergang aus der lokalen Sendeblase vergibt der Server
        // erstmals Zeit und ID. Die Sendekennung muss eindeutig bleiben.
        let lokal = wer == "du" && sende != nil && zeit == nil &&
            kennung?.isEmpty == false && id == "lokal-" + (kennung ?? "")
        if lokal && liste.lazy.filter({ $0.kennung == self.kennung }).count != 1 { return nil }
        let passend = liste.filter { n in
            guard n.wer == wer, n.kennung == kennung, n.von == von, n.sprache == sprache,
                  n.importStelle == importStelle, !importStelle || n.id == id else { return false }
            guard n.zeit == zeit || (lokal && n.sende == nil) else { return false }
            // Nur während einer lokalen Mitschrift kann der erkannte
            // Wortlaut bis zum Versand noch ergänzt werden.
            let diktiert = lokal && sprache && sende == .mitschrift && !anhaenge.isEmpty
            return (n._text == _text || diktiert) && n._teil == _teil && n._anhaenge == _anhaenge
        }
        guard passend.count == 1, let ziel = passend.first,
              zeit != nil || kennung?.isEmpty == false || ziel.id == id,
              liste.lazy.filter({ $0.id == ziel.id }).count == 1 else { return nil }
        return ziel.id
    }

    let id: String
    let wer: String
    @Wortlaut var text: String
    let ki: String?
    var schritte: [ChatSchritt] = []
    // Ein Projektlauf kann auch mit einer Rückfrage enden. Nie „Erledigt“ daraus ableiten.
    var ablauf: [ChatSchritt] = []
    var hatProjektablauf: Bool { !ablauf.isEmpty }
    var dauer: Int? = nil
    @AnhangPfade var anhaenge: [String] = []
    var sprache = false
    var gestoppt = false
    var abo: ChatAbo? = nil
    /// Sendezeit in Unix-Millisekunden, nur wenn hubai einen gültigen Wert geliefert hat (sonst nil, nie abgeleitet).
    var zeit: Double? = nil
    var kennung: String? = nil          // Sendekennung laut Server (erkennt angekommene Nachrichten)
    var laenge: Int? = nil              // Sekunden einer eigenen Sprachnachricht, solange ihre Blase nur lokal ist
    var sende: SendeZustand? = nil      // nur bei lokalen Blasen, die noch nicht bestätigt sind
    var live: [String] = []             // Geräte, die Hubai mit dieser Antwort live zeigt („pc“, „server“)
    var schirm: LiveSchirm? = nil       // was er dabei an einem Bildschirm getan hat
    var laufId: String? = nil
    @AntwortTeil var teil: String? = nil // was von der Antwort schon dastand, bevor sie abbrach
    var startFehler = false             // gespeichert, aber die KI konnte gar nicht erst starten
    var imGespraech = false             // stammt aus einem Live-Gespräch: Darunter steht nie „Nochmal senden“
    var liveAuftrag = false             // dort erteilter Auftrag. Alles andere daraus ist nur mitgeschrieben, weder Frage noch Antwort
    var geteilt = false                 // Ergebnis zu einem geteilten Link: steht nur dazwischen, ist nie Hubais Antwort auf ihn
    var von: String? = nil              // im Projekt: wer sonst hier schreibt, etwa der Koordinator in einem Thread
    var vonThread: String? = nil        // beim Koordinator: Diese Nachricht kommt von diesem Thread („Projekt/Thread“), Name und Bild stehen in HauptchatBild
    var threads: [ThreadZeile] = []     // im Projekt: gestartete Threads, stehen als „2 Threads“ über der Antwort
    var weiter: Double? = nil           // im Projekt: Hubai schlägt vor, das hier an ein anderes Projekt zu geben
    var reaktionen: [Reaktion] = []
    // Bei Importen ohne ursprüngliche Zeit enthält die ID die absolute
    // Position. Mehrere Beiträge können die gleiche Ersatzzeit haben.
    var importStelle = false
    var mitKennung = false              // hubai hat ihr eine feste Kennung gegeben: Darauf kann er reagieren
    var faden: String? = nil            // beim Koordinator: Frage eines Threads, „offen“ bis zur Antwort, dann „zu“. Steht auch an der Antwort selbst

    var spracheTitel: String {
        guard let s = laenge else { return "Sprachnachricht" }
        return "Sprachnachricht · \(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    /// Ganzzahl wie bisher (Nachkommastellen abgeschnitten); nil bei fehlendem, nicht endlichem oder zu großem Wert statt Absturz.
    static func ganz(_ roh: Any?) -> Int? {
        guard let d = roh as? Double else { return nil }
        return Int(exactly: d.rounded(.towardZero))
    }
}

/// Daumen hoch und Ähnliches an einer Nachricht
struct Reaktion: Equatable, Hashable {
    let emoji: String
    let hubai: Bool     // sonst von ihm selbst

    static func liste(_ roh: Any?) -> [Reaktion] {
        (roh as? [[String: Any]] ?? []).compactMap { r in
            guard let e = r["emoji"] as? String, !e.isEmpty, e.count <= 2 else { return nil }
            return Reaktion(emoji: e, hubai: r["von"] as? String == "hubai")
        }
    }
}

/// Ein Thread, wie er im Gespräch mit dem Koordinator steht.
struct ThreadZeile: Equatable, Identifiable {
    let id: String
    let titel: String
    let stand: String
    let fertig: Int
    let alle: Int
    let frage: Bool

    init?(_ roh: Any?) {
        guard let t = roh as? [String: Any], let id = t["tid"] as? String, !id.isEmpty else { return nil }
        self.id = id
        titel = t["titel"] as? String ?? "Thread"
        stand = t["stand"] as? String ?? ""
        fertig = ChatNachricht.ganz(t["fertig"]) ?? 0
        alle = ChatNachricht.ganz(t["alle"]) ?? 0
        frage = t["frage"] as? Bool ?? false
    }

    var arbeitet: Bool { stand == "arbeitet" }
    /// Die Zahl, wenn hubai ihn als wartend nennt. Eine offene Frage geht vor, wie dort.
    var wartet: Marken { frage ? Marken(frage: 1) : stand == "fehler" ? Marken(fehler: 1) : Marken(neu: 1) }
}

/// Was ein Projekt-Gespräch über die Nachrichten hinaus zeigt: Checkliste und Stand eines Threads, Offenes beim Koordinator.
struct ProjektStand: Equatable {
    struct Punkt: Equatable { let text: String; let stand: String }
    struct Meldung: Equatable {
        let titel: String
        let phase: String
        let ort: String
        let zeit: Date
    }
    let bauStand: [Meldung]
    let stand: String
    let punkte: [Punkt]
    let laufBestaetigt: Bool
    let fertig: Int
    let alle: Int
    let threads: Marken     // alle Threads zusammen, am Knopf oben rechts
    let aktiveThreads: [ThreadZeile]
    let archiv: Bool
    let fest: Bool          // aus Claude übernommen: Der Titel gehört dorthin

    init(_ j: [String: Any], laufBestaetigt: Bool = false) {
        self.laufBestaetigt = laufBestaetigt
        func zahl(_ roh: Any?, _ k: String) -> Int { ChatNachricht.ganz((roh as? [String: Any])?[k]) ?? 0 }
        bauStand = (j["bauStand"] as? [[String: Any]] ?? []).compactMap { eintrag in
            guard let titel = eintrag["titel"] as? String, !titel.isEmpty,
                  let phase = eintrag["phase"] as? String, !phase.isEmpty,
                  let ort = eintrag["ort"] as? String, !ort.isEmpty,
                  let ms = eintrag["zeit"] as? Double, ms.isFinite, ms > 0 else { return nil }
            return Meldung(titel: titel, phase: phase, ort: ort, zeit: Date(timeIntervalSince1970: ms / 1000))
        }
        stand = j["stand"] as? String ?? ""
        punkte = (j["checkliste"] as? [[String: Any]] ?? []).compactMap { p in
            (p["text"] as? String).map { Punkt(text: $0, stand: p["stand"] as? String ?? "") }
        }
        fertig = zahl(j["fortschritt"], "fertig"); alle = zahl(j["fortschritt"], "alle")
        threads = Marken(j["marken"])
        var bekannt = Set<String>()
        aktiveThreads = (j["aktiveThreads"] as? [Any] ?? []).compactMap(ThreadZeile.init).filter {
            !$0.frage && $0.id != "neu" && ChatOrt($0.id).gueltig && !$0.id.contains("/") && bekannt.insert($0.id).inserted
        }
        archiv = j["archiv"] as? Bool ?? false
        fest = j["import"] as? Bool ?? false
    }

    /// Dünner Balken im Kopf eines Threads, solange noch etwas zu tun ist
    var prozent: Int? { alle > 0 && fertig < alle && stand != "fertig" ? fertig * 100 / alle : nil }
}

/// Nur eigenständige, sichtbare Fragekarten der letzten Antwort. Die Nummern
/// müssen lückenlos mit der Darstellung durch AntwortInhalt übereinstimmen.
enum FragenSprung {
    static func titel(_ roh: String) -> [String] {
        guard roh.contains("[[frage:") else { return [] }
        let (text, _) = ChatText.antwortMedien(roh, neu: true)
        guard ChatText.technikTeile(text) == nil else { return [] }
        let zeilen = text.components(separatedBy: .newlines).filter { $0.contains("[[frage:") }
        var aus: [String] = []
        for block in ChatParser.bloecke(text) {
            guard case .frage(let art, let wert, let nr) = block else { continue }
            guard art == "frage", nr == aus.count, nr < zeilen.count, !wert.contains("[[") else { return [] }
            let zeile = zeilen[nr].trimmingCharacters(in: .whitespaces)
            let start = "[[frage:"
            guard zeile.hasPrefix(start), zeile.hasSuffix("]]"),
                  zeile.dropFirst(start.count).dropLast(2).trimmingCharacters(in: .whitespaces) == wert else { return [] }
            let teile = wert.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            guard teile.count >= 2, !teile.contains(where: { $0.isEmpty }) else { return [] }
            aus.append(teile[0])
        }
        return aus.count == zeilen.count ? aus : []
    }
}

private struct FragenLeiste: View {
    let titel: [String]
    let stil: ChatStil
    @ObservedObject var sammler: FragenSammler
    let springen: (Int) -> Void
    @State private var zuletzt = -1
    @Environment(\.dynamicTypeSize) private var schrift
    @Environment(\.accessibilityReduceMotion) private var systemRuhe

    var body: some View {
        let offen = titel.indices.filter { sammler.antworten[$0] == nil }
        if let nr = offen.first(where: { $0 > zuletzt }) ?? offen.first {
            Button {
                guard sammler.antworten[nr] == nil else { return }
                zuletzt = nr
                springen(nr)
            } label: {
                HStack(spacing: 12) {
                    Circle().fill(stil.marke(.frage).flaeche).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: kopfzeile(nr)).font(.caption.weight(.semibold)).monospacedDigit().foregroundColor(stil.leise)
                        Text(verbatim: titel[nr]).font(.subheadline).foregroundColor(stil.text).lineLimit(1)
                    }
                    .contentTransition(.opacity)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundColor(stil.leise)
                }
                .animation(stil.wenigBewegung || systemRuhe ? nil : Bewegung.blende, value: nr)
                .padding(.horizontal, 16).padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .glas(RoundedRectangle(cornerRadius: stil.eckig ? 8 : 24, style: .continuous), stil)
                .contentShape(Rectangle())
            }
            .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
            .accessibilityLabel(Text("Zur Frage \(nr + 1) von \(titel.count): \(titel[nr])"))
            .padding(.horizontal, 16).padding(.bottom, 6)
        }
    }

    // Bei sehr großer Schrift bleibt die Zeile kurz, die Nummer spricht VoiceOver.
    private func kopfzeile(_ nr: Int) -> String {
        titel.count > 1 && !schrift.isAccessibilitySize ? "Offene Frage · \(nr + 1) von \(titel.count)" : "Offene Frage"
    }
}

/// Wann eine Nachricht kam. Steht nur im Menü der Nachricht (Antonius 25.12.). Nur belegte Zeiten zählen; nichts wird aus ID, Index oder aktueller Uhrzeit abgeleitet.
enum ChatZeit {
    /// Gültig: endlich und ab Jahr 1973 in Millisekunden (kleinere Werte wären Sekunden/Platzhalter → nicht anzeigen).
    static func gueltig(_ roh: Any?) -> Double? {
        guard let z = roh as? Double, z.isFinite, z >= 1e11, z <= 1e14 else { return nil }
        return z
    }

    private static let zeitFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent; f.timeZone = .autoupdatingCurrent
        f.dateStyle = .none; f.timeStyle = .short
        return f
    }()
    private static let tagFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = .autoupdatingCurrent; f.timeZone = .autoupdatingCurrent
        f.dateStyle = .medium; f.timeStyle = .short; f.doesRelativeDateFormatting = true
        return f
    }()

    static func uhrzeit(_ ms: Double?) -> String? {
        guard let ms = ms else { return nil }
        return zeitFormat.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    /// „Heute, 10:58“, nicht bei Systemhinweisen und Fehlern
    static func imMenue(_ n: ChatNachricht) -> String? {
        guard n.wer != "system", n.wer != "fehler", let ms = n.zeit else { return nil }
        return tagFormat.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}

/// Eine nicht bestätigte Nachricht kommt mit Text und Anhängen zurück ins Eingabefeld.
struct SendeRueckgabe: Equatable {
    let id = UUID()
    let text: String
    let anhaenge: [String]
    var grund: String? = nil   // warum hubai die Nachricht abgelehnt hat
    var sprache = false        // kommt aus einem Diktat
    var geteilt = GeteilterInhalt()   // aus einer anderen App
}

struct SendeVorgang {
    var auftrag: SendeAuftrag
    var zustand: SendeZustand = .sendet
    var meldung: String? = nil
    var laeuft = false
    var chat: String                     // wo die Blase steht: Chat-ID oder „neu“ (wechselt nach der Bestätigung auf die echte ID)
    let neuToken: Int                    // gehört zu genau einem „neuen Chat“ (bei Chatwechsel ungültig)
    let sprache: Bool
    var sekunden: Int? = nil             // Länge der Sprachnachricht
    var getippt: String? = nil           // was vor der Aufnahme im Feld stand; nil = darin war schon Gesprochenes
    var karteOeffnen: ((Bool) -> Bool)? = nil // Antwort aus einer Frage-Karte: öffnet sie wieder, wenn hubai ausdrücklich ablehnt
    var geteilt = GeteilterInhalt()      // aus einer anderen App, war mit im Entwurf
}

struct HubaiTransport: SendeTransport {
    func post(_ teil: String, _ daten: [String: Any]) async throws -> [String: Any] { try await HubaiAPI.post(teil, daten) }
}

/// Nur die aktuelle Karte bestimmt die einmalige Auswahl, unabhängig von der Chat-Einstellung.
struct ChatAbo: Equatable {
    let id: String
    let von: String
    let ziele: [String]
    let bis: Double?        // wann die leere KI voraussichtlich wieder geht (Unix-Millisekunden)
    let anmeldung: Bool     // nicht leer, sondern abgemeldet

    init?(_ roh: Any?) {
        guard let karte = roh as? [String: Any],
              let id = karte["id"] as? String, !id.isEmpty,
              let von = karte["von"] as? String, !von.isEmpty,
              let ziele = karte["ziele"] as? [String] else { return nil }
        self.id = id
        self.von = von
        self.ziele = ziele
        bis = (karte["bis"] as? Double).flatMap { $0 > 0 ? $0 : nil }
        anmeldung = karte["anmeldung"] as? Bool ?? false
    }

    var auswahl: [String] { ziele + [von] }
    /// Die gemeldete Zeit ist noch nicht um. Nur bis dahin kann der Chat bei der anderen KI bleiben.
    var wartet: Bool { (bis ?? 0) > Date().timeIntervalSince1970 * 1000 }
}

/// Ein Schritt, den Hubai gemacht hat oder gerade macht (Entwürfe L1–L4). text = fertig, jetzt = laufend.
struct ChatSchritt: Identifiable, Equatable {
    let id: String
    let zeit: Double
    let text: String
    let jetzt: String
    let fehler: Bool
    var wartet = false      // auf sein Ja: Es ist noch nichts geschehen
    var offen = false       // läuft noch. Nutzt Hubai mehrere Werkzeuge zugleich, sind es mehrere
    var ki: String? = nil   // nur falls für diesen Schritt eigens belegt

    static func liste(_ roh: Any?) -> [ChatSchritt] {
        (roh as? [[String: Any]] ?? []).enumerated().map { i, s in
            let z = s["zeit"] as? Double ?? 0
            let nummer = Int(exactly: z.rounded(.towardZero)) ?? 0
            return ChatSchritt(id: "\(i)-\(nummer)", zeit: z, text: s["text"] as? String ?? "", jetzt: s["jetzt"] as? String ?? "", fehler: s["fehler"] as? Bool ?? false, wartet: s["wartet"] as? Bool ?? false, offen: s["offen"] as? Bool ?? false, ki: s["ki"] as? String)
        }
    }

    static func projektName(_ ki: String?) -> String? {
        switch ki {
        case "claude": return "Claude"
        case "chatgpt": return "Codex"
        case "gemini": return "Gemini"
        default: return nil
        }
    }

    // Nur das an dieser Projektantwort belegte Zeitpaar akzeptieren.
    // Der laufende Stand, die Checkliste und benachbarte Antworten sind unabhängig.
    static func projektAblauf(_ n: [String: Any]) -> [ChatSchritt] {
        guard n["wer"] as? String == "claude", n["faden"] == nil,
              n["geteilt"] as? Bool != true, n["live"] == nil || n["live"] as? Bool == false,
              n["gestoppt"] as? Bool != true,
              let id = n["id"] as? String, !id.isEmpty, !id.hasPrefix("0-"),
              let ki = n["ki"] as? String, let name = projektName(ki),
              n["von"] == nil || n["von"] as? String == "Hubai · " + name,
              let zeit = ChatZeit.gueltig(n["zeit"]),
              let paar = n["ablauf"] as? [[String: Any]], paar.count == 2 else { return [] }
        let l = liste(paar)
        guard l[0].text == "Bearbeitung begonnen", l[1].text == "Antwort bereit",
              let beginn = ChatZeit.gueltig(l[0].zeit), beginn <= zeit, l[1].zeit == zeit,
              l.allSatisfy({ $0.ki == ki && !$0.offen && !$0.wartet && !$0.fehler }) else { return [] }
        return l
    }

    // Ein Absender kann auch einen fremden Beitrag kennzeichnen. Nur mit
    // passendem KI-Namen und Zeitpaar ist er eine eigene Projektantwort.
    static func threadAntwort(_ n: [String: Any]) -> Bool {
        guard n["wer"] as? String == "claude", n["faden"] == nil,
              n["geteilt"] as? Bool != true, n["live"] == nil || n["live"] as? Bool == false,
              n["gestoppt"] as? Bool != true,
              let text = n["text"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        return n["von"] == nil || !projektAblauf(n).isEmpty
    }

    var arbeitet: Bool { offen && !wartet }
    var verlaufsText: String { wartet && (text.isEmpty || text == jetzt) ? "Um dein Okay gebeten" : text }

    /// Zeichen und Farbe, sobald der Schritt vorbei ist. Ein Haken heißt: Das ist wirklich geschehen.
    var zeichen: String { fehler ? "xmark" : wartet ? "clock" : "checkmark" }
    var farbe: Color { fehler ? .red : wartet ? .orange : .green }

    /// Passendes SF-Symbol zum Schritt
    var symbol: String {
        let t = (jetzt + " " + text).lowercased()
        let tabelle: [(String, String)] = [
            ("überlegt", "sparkles"), ("sparkasse", "building.columns"), ("überweis", "eurosign.circle"), ("depot", "chart.line.uptrend.xyaxis"),
            ("finanz", "chart.bar"), ("im netz", "magnifyingglass"), ("tresor", "key"), ("meldet sich", "key"), ("angemeldet", "key"),
            ("unterlagen", "doc.text.magnifyingglass"), ("legt", "tray.and.arrow.down"), ("abgelegt", "tray.and.arrow.down"), ("verschiebt", "folder"),
            ("dokument", "doc.text"), ("liest „", "doc.text"), ("kalender", "calendar"), ("termin", "calendar"), ("schaltet", "lightbulb"),
            ("smart home", "house"), ("notiz", "book"), ("aufgabe", "checklist"), ("vertr", "doc.plaintext"), ("mitteilung", "bell"),
            ("chatgpt", "bubble.left.and.bubble.right"), ("gemini", "bubble.left.and.bubble.right"), ("server", "server.rack"),
            ("öffnet", "globe"), ("webseite", "globe"), ("liest", "globe"), ("klickt", "hand.tap"), ("trägt", "keyboard"),
        ]
        return tabelle.first { t.contains($0.0) }?.1 ?? "bolt"
    }
}

extension Array where Element == ChatSchritt {
    /// Ältere Server melden die Ja-Pause nur in der Karte oder im Schritt.
    var letzteMeldung: ChatSchritt? { last(where: { $0.offen }) ?? last }

    /// Die Bitte um ein Ja bleibt nach der Antwort im Verlauf. Ohne weitere
    /// Tätigkeit kommt dann die neutrale Anzeige statt eines alten Schritts.
    var aktuell: ChatSchritt? {
        if let aktiv = last(where: \.arbeitet) { return aktiv }
        guard let schritt = last, !schritt.wartet else { return nil }
        return schritt
    }
}

struct ChatStand: Equatable {
    let id: String
    let generation: Int
}

enum ChatAktion {
    case umbenennen(String)
    case anheften(Bool)
    case loeschen
}


@MainActor
final class ChatModell: ObservableObject {
    @Published var id: String
    @Published var titel: String
    var neuesAussehen = false
    @Published var projekt: ProjektInfo?
    @Published private(set) var zeichen: Zeichen?   // kleines farbiges Symbol im Kopf, sobald hubai eins mitschickt
    @Published private(set) var hauptchat = HauptchatBild.leer          // wer sich hier meldet, dazu die Leiste der Bereiche
    @Published private(set) var fortschritte: [FortschrittBild] = []   // wie weit die Threads sind, kommt auch ohne neuen Verlauf
    private var fortschrittMarke: String?   // nur was sich geändert hat, kommt neu
    @Published private(set) var koepfe: [String: NachrichtKopf] = [:]   // je Nachricht aus einem Thread
    // Koordinator und Threads zeigen dieselbe Ansicht (Antonius 25.12.), nur mit diesen Angaben dazu.
    @Published private(set) var team: ProjektStand?
    private var teamAbfrage = Date.distantPast
    func frischerStand(am zeit: Date) -> ProjektStand? {
        guard ort.koordinator, !gesperrt, geladen, fehler == nil, let team, !team.archiv,
              (0..<8).contains(zeit.timeIntervalSince(teamAbfrage)) else { return nil }
        return team
    }
    func laufendeThreads(am zeit: Date) -> [ThreadZeile] {
        frischerStand(am: zeit)?.aktiveThreads ?? []
    }
    @Published private(set) var dran: [ThreadZeile] = []   // Threads, in denen etwas auf ihn wartet
    @Published private(set) var aeltere = false     // davor gibt es noch mehr
    private var reaktionSoll: [String: String?] = [:] // je Nachricht die zuletzt getippte, noch nicht gesendete Reaktion (nil nimmt sie weg)
    private var reaktionLaeuft: Set<String> = []
    private var abNachricht: Int?                    // ab wo er schon nachgeladen hat
    private var ab = 0
    private var marke: String?                       // Stand laut hubai: Ist er gleich, kommt der Verlauf nicht noch einmal
    private var lauf: Double?
    /// Woher er kam, etwa vom Koordinator in einen Thread. Der Pfeil führt dorthin zurück statt aus dem Chat.
    private(set) var rueckweg: [(id: String, titel: String, stelle: String?)] = []
    /// Nach „zurück“: die Nachricht, von der aus er weitergegangen ist
    var sprungNach: String?
    /// Welche Seite hinter einem neuen Chat offen ist. Geht einmal mit der ersten Nachricht mit.
    var kontext: String?
    /// Auf einer Seite schon abgeschickt: Der neue Chat sendet ihn beim Öffnen, genau einmal.
    var auftrag: (text: String, sprache: Bool)?
    /// Was die Seite als Entwurf mitgab, ist hier gesendet oder verworfen. Erst dann vergisst sie ihn.
    var entwurfWeg: (() -> Void)?
    private func entwurfErledigt() { entwurfWeg?(); entwurfWeg = nil }

    // Aus einer anderen App geteilt: Damit darf er den Chat wechseln, es zieht mit um. hubai hebt es auf, bis die Nachricht damit
    // angekommen ist oder er es weggenommen hat. Stirbt die App vorher oder sperrt sie, liegt es beim nächsten Öffnen wieder da.
    @Published private(set) var geteilt: [String] = []
    private(set) var geteilterText = false
    var geteiltWeg: (([String]) -> Void)?
    func geteiltesDazu(_ g: GeteilterInhalt) {
        geteilt += g.ids.filter { !geteilt.contains($0) }
        if g.mitText { geteilterText = true }
    }
    func geteiltesVerwerfen() { geteiltErledigt(geteiltesMitnehmen(GeteilterInhalt())) }
    /// Der Entwurf wird zur Nachricht. Was danach dazukommt, gehört schon zum nächsten.
    private func geteiltesMitnehmen(_ g: GeteilterInhalt) -> GeteilterInhalt {
        let mit = GeteilterInhalt(ids: geteilt, links: g.links, infos: g.infos, mitText: geteilterText)
        if !geteilt.isEmpty { geteilt = []; geteilterText = false }
        return mit
    }
    private func geteiltErledigt(_ g: GeteilterInhalt) { if !g.ids.isEmpty { geteiltWeg?(g.ids) } }
    /// Nichts gesendet: Der Entwurf steht wieder im Feld, Geteiltes in seinen eigenen Zeilen.
    private func zurueckInsFeld(_ v: SendeVorgang, grund: String? = nil, sprache: Bool? = nil) {
        let a = v.auftrag
        rueckgabe = SendeRueckgabe(text: v.geteilt.ohneLinks(a.text), anhaenge: a.anhaenge, grund: grund, sprache: sprache ?? a.sprache, geteilt: v.geteilt)
        geteiltesDazu(v.geteilt)
    }
    // Ein offenes Antwortmenü kann den Chatwechsel überleben. Ein neuer
    // Verlauf entwertet es auch bei gleichen IDs oder nach A → B → A.
    private(set) var antwortStand = UUID()
    @Published var nachrichten: [ChatNachricht] = [] {
        didSet { antwortStand = UUID() }
    }
    @Published var freigaben: [ChatFreigabe] = []
    /// Je Karte, warum das Ja oder Nein nicht ankam
    @Published private(set) var freigabeFehler: [String: String] = [:] { didSet { Ansage.neues(freigabeFehler, zuvor: oldValue) } }
    /// Je Nachricht, warum es noch nicht weiterging
    @Published private(set) var erneutGrund: [String: String] = [:] { didSet { Ansage.neues(erneutGrund, zuvor: oldValue) } }
    @Published private(set) var freigabeUnterwegs: Set<String> = []
    private var kartenSeit: ContinuousClock.Instant?     // seit wann die Ja-Karten so dastehen
    @Published var laeuft = false
    @Published private(set) var wartetAufEigenesJa = false
    @Published private(set) var abrufWartet = false
    @Published var schritte: [ChatSchritt] = []
    @Published var laufStart: Double?
    @Published private(set) var schirm: LiveSchirm?   // Bildschirm, an dem Hubai gerade arbeitet
    private(set) var laufId: String?
    @Published var entwurf = ""                 // Antwort, während Hubai noch schreibt (Wort für Wort)
    @Published var fehler: String?
    @Published var sendet = false
    @Published var laedtHoch = false
    @Published var ki = "auto"                  // auto | claude | chatgpt | gemini
    @Published private(set) var kiWechselt = false
    @Published private(set) var kiUnklar = false
    var kiSperrhinweis: String? {
        if kiWechselt { return "Die KI wird gerade gewechselt." }
        if kiUnklar { return "KI-Wechsel unbestätigt. Bitte die KI erneut auswählen." }
        if !geladen { return fehler ?? "Bitte warten, bis der Chat geladen ist." }
        return nil
    }
    @Published var angeheftet = false
    @Published var hinweis: String?
    @Published var geladen = false
    private var abfrage: Task<Void, Never>?
    private(set) var gesperrt = false
    private(set) var kannReagieren = false         // hubai nimmt Reaktionen an und merkt sie sich für alle Geräte
    private var generation = 0
    var gegriffen = false                          // er hat seit dem Öffnen in den Verlauf gegriffen: Erst dann lädt oben Älteres nach, je Griff ein Stück
    private var geladenerAbruf = 0                // letzter übernommener Stand, unabhängig von der Gerätezeit
    private var siehtNach = 0                     // so lange ruht der normale Takt, sonst verwerfen sich beide im langsamen Netz gegenseitig
    private var unklar: Set<String> = []          // Nachrichten und Ja-Karten, zu denen noch keine klare Antwort kam
    var menueStand: ChatStand { ChatStand(id: id, generation: generation) }
    // Einzige Ausnahme vom Schließen beim Chatwechsel: Dieselbe erste
    // Sendung wechselt vom Platzhalter auf ihre bestätigte Chatkennung.
    private var ersterVersand: (stand: ChatStand, kennung: String)?
    func ersteKarteBleibt(_ ursprung: ChatNachricht?, in chat: String) -> Bool {
        guard !gesperrt, chat == id, let ersterVersand, ersterVersand.stand == menueStand,
              let ursprung, ursprung.wer == "du", !ursprung.anhaenge.isEmpty,
              ursprung.kennung == ersterVersand.kennung,
              nachrichten.lazy.filter({ $0.kennung == ersterVersand.kennung }).count == 1
        else { return false }
        return ursprung.lesestelle(in: nachrichten) != nil
    }
    struct UniversumZiel: Identifiable {
        let id = UUID()
        let stand: ChatStand
    }
    // Eine Position gilt nur für die gerade sichtbare, vollständige Liste.
    // Der Text bleibt in der Checkliste, auch beim Wechsel ins Universum.
    struct Punktwahl: Equatable {
        let stand: ChatStand
        fileprivate let liste: UUID
        let position: Int
    }
    @Published private var listenID: UUID?
    // Nur mit ausdrücklicher Wahl aus der gerade angezeigten
    // Bestätigung zur identischen, schon geladenen Checkliste zurückgehen.
    // Es wird keine Aufgabenbeschreibung gespeichert oder übertragen.
    private var rueckkehr: (ziel: UUID, wahl: Punktwahl, abruf: Int, seit: ContinuousClock.Instant, geoeffnet: Bool)?

    func punktAntippen(ziel: UUID, seit: ContinuousClock.Instant, position: Int) -> Bool {
        guard position > 0, universumZiel?.id == ziel, universumZiel?.stand == menueStand,
              let n = einzelnachweis, n.ziel == ziel, n.seit == seit,
              n.projekt == projekt?.name, n.thread == titel,
              seit <= .now, seit.duration(to: .now) < .seconds(5),
              geladenerAbruf == abruf, bestaetigterPunkt == position,
              let wahl = punktwahl(position - 1) else { return false }
        let stand = abruf
        universumSchliessen()
        rueckkehr = (ziel, wahl, stand, seit, false)
        return true
    }

    // Das Blatt und seine Zeile erscheinen zu verschiedenen Zeiten.
    // Beide Male müssen Abruf, Ort, Liste und ursprüngliche Frist passen.
    private func rueckkehrWahl(_ ziel: UUID) -> Punktwahl? {
        guard let r = rueckkehr, r.ziel == ziel, universumErlaubt(r.wahl.stand),
              r.abruf == abruf, r.seit.duration(to: .now) < .seconds(5),
              punktwahl(r.wahl.position - 1) == r.wahl else { return nil }
        return r.wahl
    }

    func rueckkehrVerwerfen(ziel: UUID) {
        if rueckkehr?.ziel == ziel { rueckkehr = nil }
    }

    func rueckkehrOeffnen(ziel: UUID) -> Bool {
        guard rueckkehr?.geoeffnet == false, rueckkehrWahl(ziel) != nil else { return false }
        rueckkehr?.geoeffnet = true
        return true
    }

    func rueckkehrNehmen(ziel: UUID, sichtbar: [Punktwahl?]) -> Punktwahl? {
        guard rueckkehr?.ziel == ziel, rueckkehr?.geoeffnet == true else { return nil }
        defer { rueckkehr = nil }
        guard let wahl = rueckkehrWahl(ziel), sichtbar.indices.contains(wahl.position - 1),
              sichtbar[wahl.position - 1] == wahl else { return nil }
        return wahl
    }

    @Published private(set) var bestaetigterPunkt: Int?
    private var naechsterPunkt: (wahl: Punktwahl, abruf: Int, seit: ContinuousClock.Instant)?

    func punktwahl(_ index: Int) -> Punktwahl? {
        guard let liste = listenID, let punkte = team?.punkte, punkte.indices.contains(index),
              punkte[index].stand == "offen", let titel = bestaetigterTitel,
              titel.stand == menueStand, titel.marke == marke, titel.thread == self.titel,
              titel.projekt == projekt?.name, ort.tid != nil, projekt?.id == ort.pid,
              team?.archiv == false, neuesAussehen, !gesperrt, !loescht, geladen, fehler == nil else { return nil }
        return Punktwahl(stand: menueStand, liste: liste, position: index + 1)
    }

    private func listePasst(_ roh: Any?) -> Bool {
        guard let liste = roh as? [[String: Any]], !liste.isEmpty,
              let punkte = team?.punkte, liste.count == punkte.count else { return false }
        // compactMap der normalen Anzeige kann einzelne Zeilen ausgelassen haben.
        return zip(liste, punkte).allSatisfy { zeile, punkt in
            guard zeile.count == 2, let text = zeile["text"] as? String,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  text.utf8.elementsEqual(punkt.text.utf8), let stand = zeile["stand"] as? String,
                  ["offen","laeuft","fertig"].contains(stand) else { return false }
            return stand == punkt.stand
        }
    }
    struct Einzelnachweis {
        let ziel: UUID
        let seit: ContinuousClock.Instant
        let aktivMs: Int
        let projekt: String
        let thread: String
    }
    @Published private(set) var universumZiel: UniversumZiel?
    @Published private(set) var einzelnachweis: Einzelnachweis?
    private var bestaetigterTitel: (stand: ChatStand, marke: String, projekt: String, thread: String)?

    func universumErlaubt(_ stand: ChatStand) -> Bool {
        stand == menueStand && !gesperrt && neuesAussehen && geladen && !loescht && fehler == nil &&
            universumZiel == nil && ort.tid != nil && projekt?.id == ort.pid && team?.archiv == false
    }
    func imUniversumZeigen(_ stand: ChatStand, punkt: Punktwahl? = nil) {
        guard universumErlaubt(stand) else { return }
        if let punkt {
            guard geladenerAbruf == abruf, punktwahl(punkt.position - 1) == punkt else { return }
            naechsterPunkt = (punkt, abruf + 1, .now)
        }
        rueckkehr = nil
        universumZiel = UniversumZiel(stand: stand)
    }
    func universumSchliessen() {
        naechsterPunkt = nil
        rueckkehr = nil
        if bestaetigterPunkt != nil { bestaetigterPunkt = nil }
        if einzelnachweis != nil { einzelnachweis = nil }
        if universumZiel != nil { universumZiel = nil }
    }
    // Der Server bestätigt die Verwendung der zwei bereits sichtbaren Titel
    // nur für diesen Abruf. Bei "gleich" beide an die letzte volle Antwort binden.
    private func universumEmpfangen(_ j: [String: Any], anfrage: String?, ziel: UUID?,
                                     seit: ContinuousClock.Instant, gleich: Bool, punkt: Punktwahl? = nil) {
        defer { if universumZiel?.stand != menueStand || team?.archiv != false { universumSchliessen() } }
        if !gleich {
            bestaetigterTitel = nil
            if listenID != nil { listenID = nil }
            if neuesAussehen, ort.tid != nil, j["art"] as? String == "thread", j["id"] as? String == id,
               let p = j["projekt"] as? [String: Any], let pid = p["id"] as? String, pid == ort.pid,
               let name = p["name"] as? String, let thread = j["titel"] as? String,
               let marke, !marke.isEmpty, team?.archiv == false {
                bestaetigterTitel = (menueStand, marke, name, thread)
                if listePasst(j["checkliste"]) { listenID = UUID() }
            }
        }
        guard let ziel, let anfrage, let auswahl = universumZiel, auswahl.id == ziel,
              auswahl.stand == menueStand, !gesperrt, !loescht, neuesAussehen,
              let vorher = bestaetigterTitel, vorher.stand == menueStand, vorher.marke == marke,
              j["marke"] as? String == vorher.marke, projekt?.id == ort.pid,
              vorher.projekt == projekt?.name, vorher.thread == titel,
              let beleg = j["universum"] as? [String: Any], beleg["anfrage"] as? String == anfrage,
              let ms = beleg["aktivMs"] as? NSNumber, CFGetTypeID(ms) != CFBooleanGetTypeID(),
              let dauer = Int(exactly: ms.doubleValue), (0...3000).contains(dauer),
              seit.duration(to: .now) < .seconds(5) else {
            if einzelnachweis != nil { einzelnachweis = nil }
            return
        }
        einzelnachweis = Einzelnachweis(ziel: ziel, seit: seit,
            aktivMs: laeuft && !wartetAufEigenesJa && !abrufWartet ? dauer : 0,
            projekt: vorher.projekt, thread: vorher.thread)
        // Nur eine bestätigte Position darf beim nächsten Takt erneut
        // angefragt werden. Ein fehlender Beleg beendet diese Auswahl.
        if gleich, j.count == 3, beleg.count == 3, let punkt, punktwahl(punkt.position - 1) == punkt,
           let nr = beleg["punkt"] as? NSNumber, CFGetTypeID(nr) != CFBooleanGetTypeID(),
           Int(exactly: nr.doubleValue) == punkt.position {
            bestaetigterPunkt = punkt.position
            naechsterPunkt = (punkt, abruf + 1, seit)
        }
    }
    private var menueAktiv = false
    /// Im Feld steht noch etwas, das beim Schließen verloren ginge (setzt die Ansicht)
    var entwurfOffen = false
    @Published private(set) var loescht = false
    // Ein Wechsel A → B → A ist für einen ausstehenden Download ebenfalls ein Wechsel.
    var dateiStand: Int? { gesperrt ? nil : generation }
    private var abruf = 0 {
        didSet {
            rueckkehr = nil
            if bestaetigterPunkt != nil { bestaetigterPunkt = nil }
        }
    }
    @Published var rueckgabe: SendeRueckgabe?   // Inhalt einer zurückgenommenen Sendung, die View legt ihn ins Feld
    private var vorgaenge: [SendeVorgang] = []    // nur Arbeitsspeicher: keine Nachrichtentexte auf dem Gerät
    private var neuToken = 0
    // Absichtlich nicht veröffentlicht: was noch nie zu sehen war und einmal weich hereinkommt (neues Aussehen).
    private var frisch: Set<String> = []
    private var liveGezeigt = false               // Text der laufenden Antwort war schon Wort für Wort zu lesen
    static let liveKennung = "live"
    private var erneutLaeuft = false              // Fehlerkarte „Nochmal versuchen“ läuft (nicht vom Sendestatus überschreiben)
    private let transport: SendeTransport = HubaiTransport()

    init(id: String, titel: String) { self.id = id; self.titel = titel; if istNeu { geladen = true } }
    var ort: ChatOrt { ChatOrt(id) }
    var istNeu: Bool { ort.istNeu }
    var imProjekt: Bool { ort.pid != nil }
    /// In einem Projekt reiht hubai Nachrichten ein. Dort darf er weiterschreiben, während noch gearbeitet wird.
    var reihtEin: Bool { imProjekt }
    /// Hubai antwortet noch und nimmt hier gerade nichts an.
    var belegt: Bool { laeuft && !reihtEin }

    func start() {
        guard !gesperrt, abfrage == nil else { return }
        abfrage = Task { [weak self] in
            while !Task.isCancelled, let s = self {
                await s.laden(takt: true)
                await s.neuenChatFinden()
                // Die Pause richtet sich nach dem Stand von jetzt: Nach dem Senden zählt sofort der kurze Takt, nicht der Rest der langen Ruhe.
                let seit = Date()
                while !Task.isCancelled, s.siehtNach > 0 || (0..<s.takt).contains(Date().timeIntervalSince(seit)) {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
        }
    }
    /// Sekunden bis zum nächsten Nachladen
    private var takt: Double {
        if universumZiel != nil { return 2 }
        if imProjekt { return laeuft || team?.aktiveThreads.isEmpty == false || freigaben.contains(where: \.offen) ? 2 : 5 }
        return laeuft ? 0.7 : freigaben.contains(where: \.offen) ? 1.2 : 6
    }

    // Eine Fotoauswahl pausiert nur das Nachladen. Eine echte Sperre
    // beendet diesen Controller dauerhaft, auch für ausstehende Antworten.
    func stopp() {
        universumSchliessen()
        abfrage?.cancel()
        abfrage = nil
        abruf += 1
    }

    func sperren() {
        guard !gesperrt else { return }
        gesperrt = true
        generation += 1; gegriffen = false
        vorgaenge.removeAll() // Texte nicht im Speicher behalten; der Server kennt die Kennungen weiter
        ersterVersand = nil
        bestaetigterTitel = nil
        nachrichten.removeAll { $0.sende != nil }
        frischVergessen()
        rueckgabe = nil
        nachlaufEnden()
        stopp()
        kiWechselt = false
        kiUnklar = false
    }

    /// Vom Koordinator in einen Thread und mit dem Pfeil wieder zurück
    func hinein(_ neu: String, titel t: String = "", stelle: String? = nil) {
        guard !gesperrt, neu != id else { return }
        let weg = rueckweg + (istNeu ? [] : [(id: id, titel: titel, stelle: stelle)])
        wechseln(neu, titel: t)
        if id == neu { rueckweg = Array(weg.suffix(8)) }
    }
    /// false: Hier geht es nicht weiter zurück, der Pfeil schließt den Chat.
    func zurueck() -> Bool {
        guard !gesperrt, let ziel = rueckweg.last else { return false }
        let weg = rueckweg.dropLast()
        wechseln(ziel.id, titel: ziel.titel)
        rueckweg = Array(weg)
        sprungNach = ziel.stelle
        return true
    }

    /// Anderen Chat zeigen (Seitenleiste) oder neuen anfangen
    func wechseln(_ neu: String, titel t: String = "") {
        guard !gesperrt else { return }
        universumSchliessen()
        bestaetigterTitel = nil
        let ziel = ChatOrt(neu)
        // „Neuer Chat“ mit ungeklärter Sendung: bleibt stehen, die Sendung gehört dorthin
        if ziel.istNeu, id == neu, vorgaenge.contains(where: { $0.chat == neu }) {
            melden("Bitte zuerst die offene Nachricht klären.")
            return
        }
        ersterVersand = nil
        generation += 1; gegriffen = false
        if !vorgaenge.contains(where: { ChatOrt($0.chat).istNeu }) { neuToken += 1 } // Ungeklärte Sendung im neuen Chat bleibt sichtbar, bis sie geklärt ist
        sendet = false
        erneutLaeuft = false
        kiWechselt = false
        kiUnklar = false
        laufStart = nil
        wartetAufEigenesJa = false
        abrufWartet = false
        schirm = nil
        laufId = nil
        hinweis = nil
        if ziel.pid == nil || ziel.pid != projekt?.id { projekt = nil }
        if zeichen != nil { zeichen = nil }
        if hauptchat != .leer { hauptchat = .leer }
        if !koepfe.isEmpty { koepfe = [:] }
        if !fortschritte.isEmpty { fortschritte = [] }
        fortschrittMarke = nil
        team = nil; dran = []; aeltere = false; abNachricht = nil; ab = 0; marke = nil; lauf = nil; kontext = nil
        rueckweg = []; sprungNach = nil
        rueckgabe = nil
        frischVergessen()
        id = neu; titel = t; nachrichten = []; freigaben = []; freigabeFehler = [:]; erneutGrund = [:]; unklar = []; schritte = []; entwurf = ""; laeuft = false; fehler = nil; angeheftet = false
        geladen = ziel.istNeu
        sendetAktualisieren()
        blasenMischen()
        if ziel.istNeu { ki = UserDefaults.standard.string(forKey: "hubaiKi") ?? "auto" }
        Task { await laden() }
    }

    /// takt: regelmäßiges Nachladen. Nur dort reicht im Projekt die Antwort „unverändert“, sonst zählt immer der ganze Stand.
    func laden(takt: Bool = false) async {
        guard !gesperrt, !istNeu else { return }
        abruf += 1
        let nummer = abruf
        let gen = generation
        if !takt { marke = nil }
        // „live“: Diese App zeigt die Live-Karte selbst. Ohne den Hinweis schickt hubai nur den Weg zu „Geräte live“ als Text.
        var frage: [String: Any] = neuesAussehen ? ["id": id, "live": 1] : ["id": id]
        frage["reaktionen"] = 1 // Reaktionen gelten auf allen Geräten, dazu gehören Kennungen, die sich nie verschieben
        let ziel = universumZiel.flatMap { $0.stand == menueStand ? $0.id : nil }
        let anfrage = ziel.map { _ in UUID().uuidString }
        if let anfrage { frage["universum"] = anfrage }
        let punkt: Punktwahl?
        if takt, anfrage != nil, let n = naechsterPunkt, n.abruf == nummer,
           n.seit.duration(to: .now) < .seconds(5), punktwahl(n.wahl.position - 1) == n.wahl {
            punkt = n.wahl
            frage["punkt"] = n.wahl.position
        } else { punkt = nil }
        naechsterPunkt = nil
        if imProjekt {
            if let marke { frage["marke"] = marke }
            if let abNachricht { frage["ab"] = abNachricht }
            if neuesAussehen, ort.koordinator {
                frage["fortschritt"] = 1
                if let fortschrittMarke { frage["fortschritt_marke"] = fortschrittMarke }
            }
        }
        do {
            let beginn = Date()
            let versand = ContinuousClock.now
            let j = try await HubaiAPI.post("chat", frage)
            guard gen == generation, nummer == abruf else { return }
            teamAbfrage = beginn // Auch eine leere Änderungsantwort bestätigt den Stand.
            if neuesAussehen, ort.koordinator, let neu = FortschrittBild.liste(j) {
                fortschrittMarke = j["fortschritt_marke"] as? String
                if neu != fortschritte { fortschritte = neu }
            }
            if let gleich = j["gleich"] as? Bool, gleich, geladen {
                universumEmpfangen(j, anfrage: anfrage, ziel: ziel, seit: versand,
                                    gleich: stimmt(j["gleich"], true), punkt: punkt)
                fehler = nil
                geladenerAbruf = nummer
                unklaresKlaeren()
                return
            }
            guard let roh = j["nachrichten"] as? [[String: Any]] else {
                universumSchliessen()
                fehler = "Der Chat konnte nicht aktualisiert werden."
                return
            }
            // Wer im Projekt auf ihn wartet, steht immer ganz unten. Als Nachricht verdeckte es, dass davor eine Antwort dazukam.
            let wartet = (roh.first { $0["id"] as? String == "threads-dran" }?["threads"] as? [Any] ?? []).compactMap(ThreadZeile.init)
            if wartet != dran { dran = wartet }
            let mitAblauf = neuesAussehen && imProjekt && j["id"] as? String == id
            let neu: [ChatNachricht] = roh.enumerated().compactMap { i, n in
                guard n["id"] as? String != "threads-dran" else { return nil }
                let threads = (n["threads"] as? [Any] ?? []).compactMap(ThreadZeile.init)
                // Ältere Server hängen auch Starts ohne Antwort an. Nur direkt vor
                // der Antwort im selben Abruf zeichnen, nie weiter unten danach suchen.
                if n["wer"] as? String == "threads" {
                    guard ort.koordinator, !threads.isEmpty, roh.indices.contains(i + 1) else { return nil }
                    let antwort = roh[i + 1]
                    guard ChatSchritt.threadAntwort(antwort) else { return nil }
                }
                let zeit = ChatNachricht.ganz(n["zeit"]).map { String($0) } ?? String(i)
                let live = n["live"] as? [String] ?? []
                return ChatNachricht(id: n["id"] as? String ?? "\(i)-\(zeit)", wer: n["wer"] as? String ?? "", text: n["text"] as? String ?? "", ki: n["ki"] as? String, schritte: imProjekt ? [] : ChatSchritt.liste(n["schritte"]),
                    ablauf: mitAblauf ? ChatSchritt.projektAblauf(n) : [], dauer: ChatNachricht.ganz(n["dauer"]), anhaenge: n["anhaenge"] as? [String] ?? [], sprache: n["sprache"] as? Bool ?? false, gestoppt: n["gestoppt"] as? Bool ?? false, abo: ChatAbo(n["abo"]), zeit: ChatZeit.gueltig(n["zeit"]), kennung: n["kennung"] as? String, live: live, schirm: LiveSchirm(n["schirm"]), laufId: n["laufId"] as? String,
                    teil: (n["teil"] as? String).flatMap { $0.isEmpty ? nil : $0 }, startFehler: n["startFehler"] as? Bool ?? false,
                    imGespraech: n["live"] as? Bool ?? false, liveAuftrag: n["liveAuftrag"] as? Bool ?? false,
                    geteilt: n["geteilt"] as? Bool ?? false, von: n["von"] as? String, vonThread: n["vonThread"] as? String,
                    threads: threads, weiter: n["weiter"] as? Double, reaktionen: Reaktion.liste(n["reaktionen"]),
                    importStelle: (n["id"] as? String)?.hasPrefix("0-") == true && (n["zeit"] as? Double) != 0,
                    mitKennung: n["id"] is String, faden: n["faden"] as? String)
            }
            angekommenErkennen(in: neu)
            kannReagieren = j["reagieren"] as? Bool == true
            if neuesAussehen {
                let wege = Zeichen.wege(j["zeichen_pfade"]), z = Zeichen(j["zeichen"], wege: wege)
                if zeichen != z { zeichen = z }
                let bild = ort.koordinator ? HauptchatBild(j, wege: wege) : .leer
                if hauptchat != bild { hauptchat = bild }
                let wer = bild.koepfe(neu.map { ($0.id, $0.vonThread) })
                if koepfe != wer { koepfe = wer }
                let info = ProjektInfo(j["projekt"])
                if projekt != info { projekt = info }
            }
            if imProjekt {
                let t = ProjektStand(j, laufBestaetigt: stimmt(j["laeuft"], true))
                if t != team { team = t }
                ab = ChatNachricht.ganz(j["ab"]) ?? 0
                if aeltere != (ab > 0) { aeltere = ab > 0 }
                if let nummer = j["lauf"] as? NSNumber, CFGetTypeID(nummer) != CFBooleanGetTypeID(), nummer.doubleValue.isFinite {
                    lauf = nummer.doubleValue
                } else { lauf = nil }
            }
            let live = ChatSchritt.liste(j["schritte"])
            if neuesAussehen && live != schritte { schritte = live }
            else if live != schritte { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { schritte = live } }
            laufStart = j["lauf_start"] as? Double
            laufId = j["lauf_id"] as? String
            let s = LiveSchirm(j["schirm"])
            if s != schirm { schirm = s }
            let e = j["entwurf"] as? String ?? ""
            let gemischt = neu + offeneBlasen()
            if neuesAussehen { frischeErkennen(in: neu, entwurf: e) }
            if neuesAussehen && gemischt != nachrichten { nachrichten = gemischt }
            else if gemischt != nachrichten { withAnimation(.easeOut(duration: 0.25)) { nachrichten = gemischt } }
            if !e.utf8.elementsEqual(entwurf.utf8) { entwurf = e }
            let f = (j["freigaben"] as? [[String: Any]] ?? []).map(ChatFreigabe.init)
            // Am Koordinator stehen auch Ja-Karten der Threads. Nur ein echtes
            // JSON-Bool darf die Zuordnung ersetzen, auch bei unveränderten Karten.
            let eigenes = j["wartetAufEigenesJa"]
            let wartetJa = stimmt(eigenes, true) || (!stimmt(eigenes, false) &&
                (f.contains(where: \.wartet) || live.letzteMeldung?.wartet == true))
            if wartetJa != wartetAufEigenesJa { wartetAufEigenesJa = wartetJa }
            let pause = (j["abrufWartet"] != nil && !stimmt(j["abrufWartet"], false)) || roh.contains {
                $0["wer"] as? String == "system" && (stimmt($0["abrufInfo"], true) || (imProjekt && $0["id"] as? String == "abruf"))
            }
            if pause != abrufWartet { abrufWartet = pause }
            if f != freigaben {
                kartenSeit = .now
                // Dauerte es länger als eine Anfrage, etwa mit pushTAN, oder riss sie ab, kam das Ergebnis nicht als Antwort auf sein Ja
                let laufend = Set(freigaben.filter { $0.status == "ja" || ($0.status == "wartet" && freigabeFehler[$0.id] != nil) }.map(\.id)).subtracting(freigabeUnterwegs)
                if f.contains(where: { laufend.contains($0.id) && $0.status == "erledigt" && $0.gut }) {
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    melden("Erledigt")
                }
                let bekannt = Set(freigaben.filter(\.wartet).map(\.id))
                if geladen, f.contains(where: { $0.wartet && !bekannt.contains($0.id) }) { Ansage.sagen("Hubai braucht dein Ja.") }
                freigaben = f
            }
            let l = j["laeuft"] as? Bool ?? false
            if l != laeuft {
                if laeuft && !l {
                    UINotificationFeedbackGenerator().notificationOccurred(.success); entwurf = ""
                    // „Stopp“ kann auch von einem anderen Gerät oder nach zu langer Arbeit von hubai selbst kommen.
                    if geladen, let n = letzteNachricht, n.wer != "du" { Ansage.sagen(n.gestoppt ? "Hubai wurde gestoppt." : n.wer == "fehler" ? "Hubai konnte nicht antworten." : "Hubai hat geantwortet.") }
                }
                laeuft = l
            }
            if let t = j["titel"] as? String, !t.isEmpty, t != titel { titel = t }
            if !kiWechselt, let k = j["ki"] as? String, !k.isEmpty, k != ki { ki = k }
            let an = j["angeheftet"] != nil && !(j["angeheftet"] is NSNull)
            if an != angeheftet { angeheftet = an }
            fehler = nil
            geladen = true
            geladenerAbruf = nummer
            marke = j["marke"] as? String
            universumEmpfangen(j, anfrage: anfrage, ziel: ziel, seit: versand, gleich: false)
            unklaresKlaeren()
        } catch {
            guard gen == generation, nummer == abruf else { return }
            if einzelnachweis != nil { einzelnachweis = nil }
            let e = error as NSError
            fehler = e.domain == SendeFehler.domain && e.code == 404 ? (ort.tid != nil ? "Diesen Thread gibt es nicht mehr." : ort.koordinator ? "Dieses Projekt gibt es nicht mehr." : "Diesen Chat gibt es nicht mehr.")
                : neuesAussehen && Self.funkloch(error) ? Self.funklochText : error.localizedDescription
        }
    }

    /// Ältere Nachrichten eines langen Projekt-Gesprächs dazuholen. Zurück kommt die Nachricht, die bis dahin oben stand.
    func aeltereLaden() async -> String? {
        guard aeltere, !gesperrt else { return nil }
        let oben = nachrichten.first, gen = generation
        siehtNach += 1
        defer { siehtNach -= 1 }
        abNachricht = max(0, ab - 100)
        await laden()
        guard gen == generation, !gesperrt, fehler == nil else { return nil }
        return oben?.lesestelle(in: nachrichten)
    }

    /// Seine Reaktion steht sofort da. Kommt sie nicht an, gilt wieder, was vorher dort stand. nil nimmt sie weg.
    func reagieren(_ nachricht: String, _ emoji: String?) async {
        guard kannReagieren, !gesperrt, let i = nachrichten.firstIndex(where: { $0.id == nachricht && $0.mitKennung }) else { return }
        let chat = id, gen = generation, vorher = nachrichten[i].reaktionen
        let meine = vorher.filter(\.hubai) + (emoji.map { [Reaktion(emoji: $0, hubai: false)] } ?? [])
        func setzen(_ l: [Reaktion], statt: [Reaktion]? = nil) {
            guard gen == generation, let i = nachrichten.firstIndex(where: { $0.id == nachricht }), nachrichten[i].reaktionen != l, statt == nil || nachrichten[i].reaktionen == statt else { return }
            abruf += 1 // Eine Abfrage von vorher kennt diesen Stand noch nicht
            nachrichten[i].reaktionen = l
        }
        setzen(meine)
        // Je Nachricht geht immer nur eine Reaktion hinaus. Tippt er schnell weiter, folgt danach nur die letzte,
        // sonst könnte die erste die zweite überholen und auf dem Server stehen bleiben.
        let stelle = chat + " " + nachricht
        reaktionSoll.updateValue(emoji, forKey: stelle)
        guard reaktionLaeuft.insert(stelle).inserted else { return }
        defer { reaktionLaeuft.remove(stelle) }
        var sicher = vorher
        while let soll = reaktionSoll.removeValue(forKey: stelle) {
            let gezeigt = sicher.filter(\.hubai) + (soll.map { [Reaktion(emoji: $0, hubai: false)] } ?? [])
            do {
                let j = try await HubaiAPI.post("chat-reaktion", ["id": chat, "nachricht": nachricht, "emoji": soll ?? NSNull()])
                sicher = gezeigt
                if j["reaktionen"] != nil { sicher = Reaktion.liste(j["reaktionen"]); setzen(sicher, statt: gezeigt) }
                else if id == chat { marke = nil } // Ohne Bestätigung entscheidet der nächste ganze Stand.
            } catch {
                setzen(sicher, statt: gezeigt)
                if id == chat { marke = nil } // Vielleicht kam sie doch an: Der nächste Abruf holt den ganzen Stand.
                if id == chat, !gesperrt { melden(HubaiAPI.ohneAntwort(error) ? "Reaktion nicht bestätigt, keine Verbindung." : error.localizedDescription) }
            }
        }
    }

    /// Der Chat fragt ohnehin alle paar Sekunden nach. Im Funkloch reicht das als ruhiger Hinweis statt einer roten Meldung.
    static let funklochText = "Gerade keine Verbindung. Der Chat lädt von selbst weiter."
    static func funkloch(_ e: Error) -> Bool { (e as NSError).domain == NSURLErrorDomain && (e as NSError).code != NSURLErrorCancelled }

    // MARK: Auftritt neuer Nachrichten (24.12.)
    // Nur eigene, gerade abgeschickte Blasen und neue Antworten nach der ersten Ladung. Nach dem Zeigen verbraucht,
    // damit beim Zurückscrollen nichts erneut hereinkommt.
    func istFrisch(_ kennung: String) -> Bool { frisch.contains(kennung) }
    func gesehen(_ kennung: String) { frisch.remove(kennung) }
    private func frischVergessen() { frisch = []; liveGezeigt = false }

    private func eigeneFrisch(_ kennung: String) {
        guard neuesAussehen else { return }
        frisch.insert("lokal-" + kennung)
        liveGezeigt = false
    }

    /// Vor dem Übernehmen eines Abrufs: `nachrichten`, `entwurf` und `geladen` sind noch der alte Stand.
    private func frischeErkennen(in neu: [ChatNachricht], entwurf e: String) {
        func lesbar(_ t: String) -> Bool { !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let alt = nachrichten.filter { $0.sende == nil }
        frisch.formUnion(FrischeAntworten.ids(alt: alt, neu: neu, geladen: geladen, liveGezeigt: liveGezeigt))
        if FrischeAntworten.angehaengt(alt: alt, neu: neu).contains(where: { $0.wer == "claude" }) { liveGezeigt = false }
        if !lesbar(e) { frisch.remove(Self.liveKennung) }
        else {
            if geladen && !lesbar(entwurf) { frisch.insert(Self.liveKennung) }
            liveGezeigt = true
        }
    }

    // MARK: Idempotenter Versand (b1b734f4e7)
    // Jede Nachricht ist ein Vorgang mit fester Kennung. Die Blase bleibt, bis der Server „angekommen“ bestätigt oder die
    // Nachricht ausdrücklich zurückgenommen wird. Erneut gesendet wird nur auf Tippen, immer mit derselben Kennung.

    private func sichtbar(_ v: SendeVorgang) -> Bool {
        !gesperrt && v.chat == id && (!ChatOrt(v.chat).istNeu || v.neuToken == neuToken)
    }
    private func index(_ kennung: String) -> Int? { vorgaenge.firstIndex { $0.auftrag.kennung == kennung } }
    private func sendetAktualisieren() {
        let an = erneutLaeuft || vorgaenge.contains { $0.laeuft && sichtbar($0) }
        if sendet != an { sendet = an }
    }
    /// In irgendeinem Chat dieser Ansicht steht noch eine unbestätigte Nachricht. Sie liegt nur im Arbeitsspeicher: Schließen erst nach Rückfrage.
    var ungeklaert: Bool { vorgaenge.contains { $0.zustand != .gesendet } }
    /// Offene Nachricht im gezeigten Chat: bis sie geklärt ist, geht keine weitere raus (Reihenfolge, kein Doppelversand).
    var offeneSendung: Bool { vorgaenge.contains { sichtbar($0) && $0.zustand != .gesendet } }

    private func offeneBlasen() -> [ChatNachricht] {
        func faden(_ frage: String?) -> String? { nachrichten.first { $0.id == frage }?.faden }
        return vorgaenge.filter { sichtbar($0) }.map {
            ChatNachricht(id: "lokal-" + $0.auftrag.kennung, wer: "du", text: $0.auftrag.text, ki: nil, anhaenge: $0.auftrag.anhaenge, sprache: $0.sprache, kennung: $0.auftrag.kennung, laenge: $0.sekunden, sende: $0.zustand, faden: faden($0.auftrag.bezug))
        }
    }
    private func blasenMischen() {
        let neu = nachrichten.filter { $0.sende == nil } + offeneBlasen()
        if neu != nachrichten { nachrichten = neu }
    }
    /// Steht eine Nachricht mit unserer Kennung im Verlauf, ist sie angekommen: Blase und Vorgang weg.
    private func angekommenErkennen(in verlauf: [ChatNachricht]) {
        let da = Set(verlauf.compactMap { $0.kennung })
        for v in vorgaenge where sichtbar(v) && da.contains(v.auftrag.kennung) { geteiltErledigt(v.geteilt) }
        vorgaenge.removeAll { sichtbar($0) && da.contains($0.auftrag.kennung) }
        sendetAktualisieren()
    }

    /// Legt die Sendung an und zeigt die Blase. nil = es wurde nichts angelegt (Eingabe bleibt im Feld).
    /// entwurf: Der Entwurf aus dem Feld geht hinaus. nil = etwas anderes, etwa die Antwort auf eine Karte. Der Entwurf bleibt dann stehen.
    func beginnen(_ text: String, anhaenge: [String] = [], sprache: Bool = false, gespraech: Bool = false, gesehen: Double? = nil, bezug: String? = nil, entwurf: GeteilterInhalt? = nil) -> String? {
        if schreibtMit { melden(Self.mitschriftHinweis); return nil }
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : text
        guard !gesperrt, !t.isEmpty || !anhaenge.isEmpty, !sendet else { return nil }
        if let grund = kiSperrhinweis { melden(grund); return nil }
        guard !offeneSendung else {
            melden("Erst die offene Nachricht klären: prüfen, erneut senden oder zurück ins Feld.")
            return nil
        }
        Vorleser.shared.stopp()
        let mit = entwurf.map { geteiltesMitnehmen($0) } ?? GeteilterInhalt()
        let a = SendeAuftrag(kennung: SendeKennung.neu(), ziel: id, text: t, anhaenge: anhaenge, sprache: sprache, gespraech: gespraech, ki: istNeu ? ki : nil, gesehen: gesehen, bezug: bezug, kontext: istNeu ? kontext : nil, geteiltes: mit.ids)
        vorgaenge.append(SendeVorgang(auftrag: a, chat: id, neuToken: neuToken, sprache: sprache, geteilt: mit))
        eigeneFrisch(a.kennung)
        blasenMischen()
        if entwurf != nil { entwurfErledigt() }
        return a.kennung
    }

    // MARK: Sprachnachricht sofort zeigen (b1b734f4e7)
    // Nach dem Pfeil steht die Blase schon da, während hubai noch mitschreibt. Sie ist von Anfang an ein Vorgang mit
    // fester Kennung, geht aber erst mit dem fertigen Text raus. Bleibt der Text aus, kommt alles zurück ins Feld.

    static let mitschriftHinweis = "Deine Sprachnachricht wird noch mitgeschrieben."
    var schreibtMit: Bool { vorgaenge.contains { $0.zustand == .mitschrift } }
    private func mitschrift(_ kennung: String) -> Int? { index(kennung).flatMap { vorgaenge[$0].zustand == .mitschrift ? $0 : nil } }

    // Die Blase sieht aus wie abgeschickt. Verlässt er die App gleich danach, gibt iOS noch etwa 30 Sekunden zum Fertigwerden.
    private var nachlauf: UIBackgroundTaskIdentifier = .invalid
    private var nachlaufFuer: String?       // gehört immer der jüngsten Sprachnachricht
    private func nachlaufBeginnen(_ kennung: String) {
        nachlaufEnden()
        nachlaufFuer = kennung
        nachlauf = UIApplication.shared.beginBackgroundTask { self.nachlaufEnden() }
    }
    private func nachlaufEnden() {
        guard nachlauf != .invalid else { return }
        UIApplication.shared.endBackgroundTask(nachlauf)
        nachlauf = .invalid
    }

    /// Zeigt die Blase mit dem bisher erkannten Text. nil = es wurde nichts angelegt (Eingabe bleibt im Feld).
    func diktatBeginnen(_ bisher: String, getippt: String?, anhaenge: [String], sekunden: Int, entwurf: GeteilterInhalt) -> String? {
        guard !gesperrt, !sendet, !belegt, !offeneSendung, kiSperrhinweis == nil else { return nil }
        let mit = geteiltesMitnehmen(entwurf)
        let a = SendeAuftrag(kennung: SendeKennung.neu(), ziel: id, text: bisher, anhaenge: anhaenge, sprache: true, gespraech: false, ki: istNeu ? ki : nil, kontext: istNeu ? kontext : nil, geteiltes: mit.ids)
        // laeuft: Bis der Text da ist, gilt für Chatwechsel, KI-Wahl und weitere Nachrichten dasselbe wie beim Senden.
        vorgaenge.append(SendeVorgang(auftrag: a, zustand: .mitschrift, laeuft: true, chat: id, neuToken: neuToken, sprache: true, sekunden: sekunden, getippt: getippt, geteilt: mit))
        nachlaufBeginnen(a.kennung)
        eigeneFrisch(a.kennung)
        sendetAktualisieren(); blasenMischen()
        return a.kennung
    }

    func diktatText(_ kennung: String, _ text: String) {
        guard let i = mitschrift(kennung), vorgaenge[i].auftrag.text != text else { return }
        vorgaenge[i].auftrag = vorgaenge[i].auftrag.mitText(text)
        blasenMischen()
    }

    /// Der Text steht fest: jetzt geht die Nachricht raus, wie jede andere.
    func diktatSenden(_ kennung: String, _ text: String) async {
        guard !gesperrt, let i = mitschrift(kennung) else { return }
        vorgaenge[i].auftrag = vorgaenge[i].auftrag.mitText(text)
        vorgaenge[i].zustand = .sendet; vorgaenge[i].laeuft = false
        if sichtbar(vorgaenge[i]) { entwurfErledigt() }
        _ = await ausfuehren(kennung)
        if nachlaufFuer == kennung { nachlaufEnden() }
    }

    /// Noch nichts gesendet: Text und Anhänge kommen zurück ins Feld. Ist der Chat nicht mehr offen, bleiben sie dort in der Blase.
    func diktatZurueck(_ kennung: String, text: String? = nil, grund: String? = nil) {
        guard !gesperrt, let i = mitschrift(kennung) else { return }
        let a = text.map { vorgaenge[i].auftrag.mitText($0) } ?? vorgaenge[i].auftrag
        if sichtbar(vorgaenge[i]) || (a.text.isEmpty && a.anhaenge.isEmpty) {
            let hier = sichtbar(vorgaenge[i]), gesprochen = a.text != vorgaenge[i].getippt // nichts verstanden: bleibt ein getippter Entwurf
            vorgaenge[i].auftrag = a
            let v = vorgaenge.remove(at: i)
            if hier { zurueckInsFeld(v, grund: grund, sprache: gesprochen) }
        } else {
            vorgaenge[i].auftrag = a
            vorgaenge[i].zustand = .wiederholbar; vorgaenge[i].laeuft = false; vorgaenge[i].meldung = grund
            if let grund { Ansage.sagen(grund) }
        }
        if nachlaufFuer == kennung { nachlaufEnden() }
        sendetAktualisieren(); blasenMischen()
    }

    /// Sendet (bzw. prüft und sendet erneut) und wartet auf das Ergebnis. true = angekommen.
    func ausfuehren(_ kennung: String, erneut: Bool = false) async -> Bool {
        guard let i = index(kennung), !vorgaenge[i].laeuft, !gesperrt else { return false }
        let alt = vorgaenge[i].zustand
        vorgaenge[i].laeuft = true; vorgaenge[i].zustand = .sendet; vorgaenge[i].meldung = nil
        let a = vorgaenge[i].auftrag
        sendetAktualisieren(); blasenMischen()
        var e: SendeErgebnis
        if erneut { e = await SendeAblauf.erneut(a, zustand: alt, api: transport) }
        else { e = await SendeAblauf.versuchen(a, api: transport) }
        // Ein früherer Versuch kann noch unterwegs sein: nur der erste Versuch darf den Inhalt ohne Serversperre zurückgeben.
        // „Schon geantwortet“ gilt immer: Auch ein verspäteter erster Versuch würde ebenso abgelehnt.
        if e.zurueck && !e.ueberholt && (erneut || alt != .sendet) { e = SendeErgebnis(zustand: .unklar, meldung: e.meldung) }
        return await anwenden(kennung, e)
    }

    private func anwenden(_ kennung: String, _ e: SendeErgebnis) async -> Bool {
        guard !gesperrt else { return false } // Nach der Sperre ändert nichts mehr die Ansicht
        let fundstelle = index(kennung)
        let v = fundstelle.map { vorgaenge[$0] }
        let zeigen = v.map { self.sichtbar($0) } ?? true  // schon durch den Verlauf erkannt: Ergebnis trotzdem verarbeiten
        if e.zustand == .gesendet {
            if let v { geteiltErledigt(v.geteilt) }
            guard zeigen, let f = fundstelle else {
                if let f = fundstelle { vorgaenge.remove(at: f) }
                sendetAktualisieren()
                return true
            }
            // Die Blase bleibt („Gesendet“), bis der Verlauf neu geladen ist; dann räumt sie sich selbst ab.
            vorgaenge[f].laeuft = false
            vorgaenge[f].zustand = .gesendet
            vorgaenge[f].geteilt = GeteilterInhalt()
            if let neu = e.chatID, neu != id, ChatOrt(vorgaenge[f].chat).istNeu {
                generation += 1; id = neu; vorgaenge[f].chat = neu; kontext = nil
                ersterVersand = (menueStand, kennung)
                if titel.isEmpty { titel = String(vorgaenge[f].auftrag.text.prefix(60)) }
            }
            sendetAktualisieren(); blasenMischen()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            laeuft = true
            entwurf = ""
            await laden() // Findet der Verlauf die Kennung, räumt angekommenErkennen die Blase ab; sonst bleibt sie bis zum nächsten Abruf
            return true
        }
        guard let i = fundstelle else { return true } // Der Verlauf zeigt die Nachricht schon: angekommen
        let hier = sichtbar(vorgaenge[i])
        // Entweder Karte oder Feld, sonst ginge dieselbe Antwort leicht zweimal hinaus.
        // Selbst Geschriebenes kommt ins Feld, wenn die Karte wegen einer anderen Antwort zu bleibt.
        // Ist gerade ein anderer Chat offen, bleibt dafür die Blase stehen.
        let insFeld = e.zurueck && (hier || e.ueberholt) ? vorgaenge[i].karteOeffnen?(e.ueberholt) ?? true : true
        if e.zurueck && (hier || (e.ueberholt && !insFeld)) {
            // Der Server sagt ausdrücklich „nichts gesendet“: Inhalt zurück ins Feld, Grund zeigen.
            let v = vorgaenge.remove(at: i)
            if hier && !insFeld { melden(e.meldung ?? "Nicht gesendet. Bitte noch einmal antworten.") }
            if hier && e.ueberholt { Task { await laden() } } // zeigt, welche Antwort gilt
            if hier && insFeld { zurueckInsFeld(v, grund: e.meldung) }
        } else {
            vorgaenge[i].laeuft = false
            vorgaenge[i].zustand = e.zustand
            vorgaenge[i].meldung = e.meldung
            if hier { Ansage.sagen(e.zustand.text) }
        }
        if e.zustand != .arbeit { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        sendetAktualisieren(); blasenMischen()
        return false
    }

    /// Auf Tippen: Status lesen (ändert nichts am Chat).
    func sendungPruefen(_ kennung: String) async {
        guard let i = index(kennung), !vorgaenge[i].laeuft, vorgaenge[i].zustand.kannPruefen else { return }
        vorgaenge[i].laeuft = true; sendetAktualisieren()
        let antwort = await SendeAblauf.pruefen(vorgaenge[i].auftrag, zustand: vorgaenge[i].zustand, api: transport)
        guard !gesperrt else { return }
        guard let s = antwort else {
            if let j = index(kennung) { vorgaenge[j].laeuft = false }
            sendetAktualisieren()
            melden("Keine klare Antwort. Bitte später noch einmal prüfen.")
            return
        }
        _ = await anwenden(kennung, s)
    }

    /// Ein neuer Chat hat noch keinen Verlauf, in dem sich die Nachricht nach einem Funkloch wiederfinden ließe.
    /// Darum liest die Abfrage hier den Status. Sie sendet nie und übernimmt nur ein klares „angekommen“.
    private func neuenChatFinden() async {
        guard !gesperrt, istNeu, let v = vorgaenge.first(where: { sichtbar($0) && !$0.laeuft && ($0.zustand == .unklar || $0.zustand == .arbeit) }) else { return }
        let kennung = v.auftrag.kennung
        guard let s = await SendeAblauf.pruefen(v.auftrag, zustand: v.zustand, api: transport), s.zustand == .gesendet,
              !gesperrt, let i = index(kennung), !vorgaenge[i].laeuft, vorgaenge[i].zustand == v.zustand else { return }
        _ = await anwenden(kennung, s)
    }

    /// Auf Tippen: Prüfen, dann mit derselben Kennung erneut senden, falls nichts angekommen ist.
    func sendungErneut(_ kennung: String) async {
        guard let i = index(kennung), vorgaenge[i].zustand.kannErneut else { return }
        _ = await ausfuehren(kennung, erneut: true)
    }

    /// Auf Tippen: Sendung zurücknehmen. Erst wenn der Server die Kennung sperrt (oder sie selbst ablehnte), kommt der Inhalt zurück.
    func sendungZurueck(_ kennung: String) async {
        guard let i = index(kennung), !vorgaenge[i].laeuft, vorgaenge[i].zustand.kannZurueck else { return }
        let a = vorgaenge[i].auftrag
        vorgaenge[i].laeuft = true; sendetAktualisieren()
        let antwort = await SendeAblauf.verwerfen(a, zustand: vorgaenge[i].zustand, api: transport)
        guard !gesperrt, let j = index(kennung) else { return }
        guard let r = antwort else {
            vorgaenge[j].laeuft = false; sendetAktualisieren()
            melden("Nicht sicher zurückgenommen. Die Nachricht bleibt stehen. Bei Konflikt oder alter Sendung: „Als Entwurf übernehmen“.")
            return
        }
        if r.zustand == .verworfen {
            guard sichtbar(vorgaenge[j]) else { vorgaenge[j].laeuft = false; vorgaenge[j].zustand = .verworfen; return } // Chat gewechselt: Text bleibt in der Blase
            let v = vorgaenge.remove(at: j)
            sendetAktualisieren(); blasenMischen()
            zurueckInsFeld(v)
        } else {
            _ = await anwenden(kennung, r)
        }
    }

    func sendeMeldung(_ kennung: String) -> String? { index(kennung).flatMap { vorgaenge[$0].meldung } }

    /// Ob für diese Sendung „Als Entwurf übernehmen“ angeboten wird: nach einem Konflikt oder wenn sie für sicheres Erneut-Senden zu alt ist.
    func entwurfMoeglich(_ kennung: String) -> Bool {
        guard let i = index(kennung), vorgaenge[i].zustand.kannZurueck else { return false }
        return vorgaenge[i].zustand == .konflikt || SendeAblauf.zuAlt(vorgaenge[i].auftrag)
    }

    /// Nur auf ausdrückliches Tippen: Text und Anhänge als neuen Entwurf ins Feld. Beim Senden bekommt er eine NEUE Kennung;
    /// die Nachricht kann schon angekommen sein, dann steht sie doppelt im Chat. Nichts wird automatisch gesendet oder gelöscht.
    func sendungAlsEntwurf(_ kennung: String) {
        guard let i = index(kennung), !vorgaenge[i].laeuft, entwurfMoeglich(kennung), sichtbar(vorgaenge[i]) else { return }
        let v = vorgaenge.remove(at: i)
        sendetAktualisieren(); blasenMischen()
        zurueckInsFeld(v)
    }

    /// gespraech: aus dem Sprachmodus, die Antwort wird vorgelesen (Hubai antwortet dann kurz und gesprochen)
    func senden(_ text: String, anhaenge: [String] = [], sprache: Bool = false, gespraech: Bool = false) async -> Bool {
        guard let k = beginnen(text, anhaenge: anhaenge, sprache: sprache, gespraech: gespraech) else { return false }
        return await ausfuehren(k)
    }

    /// Antwort aus einer Frage-Karte. false: Es wurde nichts angelegt, die Karte bleibt offen.
    /// frage: die Nachricht mit der Karte. In einem Projekt können mehrere Fragen offen sein, hubai ordnet die Antwort danach zu.
    func antworten(_ text: String, frage: String? = nil, abgelehnt: @escaping (Bool) -> Bool) -> Bool {
        // Solange eine eigene Nachricht noch nicht im Verlauf steht, kennt das iPhone deren Zeit nicht
        let gesehen = vorgaenge.contains { sichtbar($0) } ? nil : nachrichten.compactMap(\.zeit).max()
        guard let k = beginnen(text, gesehen: gesehen, bezug: imProjekt ? frage : nil) else {
            if sendet && !schreibtMit { melden("Eine Nachricht geht gerade hinaus. Tippe danach noch einmal.") }
            return false
        }
        if let i = index(k) { vorgaenge[i].karteOeffnen = abgelehnt }
        Task { _ = await ausfuehren(k) }
        return true
    }

    /// Stopp-Knopf (H5): was Hubai schon geschrieben hat, bleibt stehen
    func stoppen() async {
        guard !gesperrt else { return }
        let gen = generation
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        var offen = false
        do { _ = try await HubaiAPI.post("chat-stopp", imProjekt && lauf != nil ? ["id": id, "lauf": lauf ?? 0] : ["id": id]) } catch { offen = true }
        guard gen == generation else { return }
        await laden()
        // Erst nach dem Nachladen: Oft ist Hubai da schon fertig, nur die Antwort ging verloren.
        guard gen == generation else { return }
        if offen, laeuft { melden("Stopp ist nicht bestätigt. Bitte noch einmal tippen.", 4) }
        // Vor dem ersten Wort gestoppt: Es gibt keine Antwort, an der man es hören könnte.
        if !offen, !laeuft, letzteNachricht?.wer == "du" { Ansage.sagen("Hubai wurde gestoppt.") }
    }

    /// Nur die Frage zur weiterhin angezeigten letzten Antwort wiederholen.
    func nochmal(chat: String, stand: UUID, antwort: ChatNachricht) async {
        guard !gesperrt, !sendet, !laeuft else { return }
        guard geladen, !istNeu, chat == id, stand == antwortStand,
              nachrichten.last == antwort, antwort.wer != "fehler", !antwort.geteilt,
              let du = nachrichten.last(where: { $0.wer == "du" }) else {
            melden("Bitte öffne die letzte Antwort erneut.")
            return
        }
        _ = await senden(du.text, anhaenge: du.anhaenge)
    }

    /// Die letzte Frage noch einmal, nach einem Fehler oder wenn nie eine Antwort kam. Bei leerer oder abgemeldeter KI mit seiner Wahl.
    /// bleiben: Bis die leere KI wieder geht, antwortet in diesem Chat die gewählte.
    func erneut(_ n: ChatNachricht, mit anbieter: String? = nil, bleiben: Bool = false) async {
        guard !gesperrt, !sendet, !laeuft, n.wer == "fehler" || (n.wer == "du" && n.sende == nil),
              letzteNachricht == n, !n.imGespraech else { return }
        if let grund = kiSperrhinweis { melden(grund); return }
        var daten: [String: Any] = ["id": id]
        if let karte = n.abo {
            guard let k = anbieter, karte.auswahl.contains(k) else { return }
            daten["abo"] = karte.id
            daten["ki"] = k
            if bleiben, karte.wartet, k != karte.von { daten["bleiben"] = true }
        } else if n.startFehler, let lauf = n.laufId { daten["startFehler"] = lauf }
        sendet = true; erneutLaeuft = true
        erneutGrund[n.id] = nil
        unklar.remove(n.id)
        var gen = generation, frei = false
        defer { if gen == generation, !frei { erneutLaeuft = false; sendetAktualisieren() } }
        do {
            _ = try await HubaiAPI.post("chat-nochmal", daten, frist: 15) // Danach nachsehen: hubai kennt den Lauf dann schon
            guard gen == generation else { return }
            generation += 1 // Ältere Abfragen dürfen die verwendete Karte nicht zurückbringen.
            gen = generation
            laeuft = true
            await laden()
        } catch {
            guard gen == generation else { return }
            guard HubaiAPI.ohneAntwort(error) else {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
                erneutGrund[n.id] = error.localizedDescription
                erneutLaeuft = false; sendetAktualisieren()
                frei = true // Ab hier gehört die Sperre schon dem nächsten Tipp
                await laden()
                if gen == generation, laeuft || letzteNachricht?.id != n.id { erneutGrund[n.id] = nil } // Es ging doch schon weiter
                return
            }
            // Riss nur die Antwort ab, arbeitet Hubai vielleicht schon. Das zeigt das Nachladen.
            let gesehen = await nachsehen()
            guard gen == generation, !laeuft, letzteNachricht == n else { return }
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            erneutGrund[n.id] = gesehen ? Self.nichtAngekommen : "Hubai ist gerade nicht erreichbar. Ob es ankam, siehst du hier, sobald die Verbindung steht."
            if !gesehen { unklar.insert(n.id) }
        }
    }

    /// Startet Hubai gerade neu oder fehlt kurz das Netz, sieht die App selbst nach, statt gleich noch einmal tippen zu lassen.
    /// true: Ein neuer Stand ist da, er sagt, was wirklich ankam. Nach 15 Sekunden ist Schluss, auch wenn ein Abruf noch hängt.
    private func nachsehen() async -> Bool {
        let gen = generation
        let frist = ContinuousClock.now.advanced(by: .seconds(15))
        siehtNach += 1
        defer { siehtNach -= 1 }
        abruf += 1 // Eine Abfrage von vorher kennt seinen Tipp noch nicht
        let vorher = abruf
        func offen() -> Bool { gen == generation && geladenerAbruf <= vorher && ContinuousClock.now < frist }
        Task {
            while offen() {
                await laden()
                if offen() { try? await Task.sleep(nanoseconds: 1_500_000_000) }
            }
        }
        while offen(), !Task.isCancelled { try? await Task.sleep(nanoseconds: 100_000_000) }
        return gen == generation && geladenerAbruf > vorher
    }

    /// Nach jedem gelungenen Abruf: Was bis dahin unklar war, ist es jetzt nicht mehr.
    private func unklaresKlaeren() {
        guard !unklar.isEmpty else { return }
        for k in unklar {
            if erneutGrund[k] != nil { erneutGrund[k] = !laeuft && letzteNachricht?.id == k ? Self.nichtAngekommen : nil }
            if freigabeFehler[k] != nil { freigabeFehler[k] = freigaben.contains(where: { $0.id == k && $0.status == "wartet" }) ? Self.nichtAngekommen : nil }
        }
        unklar = []
    }
    static let nichtAngekommen = "Das kam nicht an. Bitte tipp noch einmal."
    /// Um die es gerade geht. Das Ergebnis zu einem geteilten Link steht nur dazwischen. Mitgeschriebenes aus einem Live-Gespräch zählt nicht: Nach einem „Danke, tschüss“ bleibt die Karte zum Auftrag dran.
    var letzteNachricht: ChatNachricht? { nachrichten.last(where: { $0.wer != "system" && $0.wer != "threads" && !$0.geteilt && (!$0.imGespraech || $0.liveAuftrag) }) }

    /// Was zuletzt gesagt wurde. Hinweise und die Karte mit gestarteten Threads stehen nur darunter.
    var zuletzt: ChatNachricht? { nachrichten.last(where: { $0.wer != "threads" && $0.wer != "system" }) }

    /// Seine letzte Nachricht liegt auf hubai, aber niemand arbeitet daran, etwa nach einem Neustart.
    /// Nie für Mitgeschriebenes aus einem Live-Gespräch: Dahinter kann ein älterer Auftrag stehen, der sonst zweimal liefe.
    var ohneReaktion: ChatNachricht? {
        guard geladen, !istNeu, !imProjekt, !laeuft, let n = nachrichten.last(where: { !$0.geteilt }), n.wer == "du", n.sende == nil, !n.imGespraech,
              let zeit = n.zeit, Date().timeIntervalSince1970 * 1000 - zeit > 15_000 else { return nil }
        return n
    }

    func kiSetzen(_ k: String) async {
        guard !gesperrt, !sendet, !kiWechselt, geladen else { return }
        if istNeu {
            ki = k
            UserDefaults.standard.set(k, forKey: "hubaiKi")
            UISelectionFeedbackGenerator().selectionChanged()
            return
        }
        let gen = generation
        kiWechselt = true
        // Vor oder während der Auswahl begonnene Abfragen kennen noch den alten Stand.
        abruf += 1
        defer {
            if gen == generation {
                abruf += 1
                kiWechselt = false
            }
        }
        do {
            let j = try await HubaiAPI.post("chat-ki", ["id": id, "ki": k])
            guard gen == generation else { return }
            guard (j["ki"] as? String) == k, j["fehler"] == nil else { throw URLError(.badServerResponse) }
            ki = k
            kiUnklar = false
            UISelectionFeedbackGenerator().selectionChanged()
        } catch {
            guard gen == generation else { return }
            kiUnklar = true
            melden("KI-Wechsel unbestätigt. Bitte die KI erneut auswählen.")
        }
    }
    // Kopfmenü und Seitenleiste verwenden dieselbe Bestätigung. Auch nach
    // A → B → A gehört ein alter Dialog nicht zum neu geöffneten Chat.
    func chatAendern(_ aktion: ChatAktion, chat: String, von stand: ChatStand) async -> Bool {
        guard !gesperrt, stand == menueStand, !ChatOrt(chat).istNeu,
              !chat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard !menueAktiv else { melden("Eine Änderung läuft noch."); return false }
        let hier = chat == id
        if hier, case .loeschen = aktion {
            guard geladen, !laeuft, !sendet, !kiWechselt, !laedtHoch, entwurf.isEmpty else {
                melden("Bitte warte, bis der Chat bereit ist.")
                return false
            }
        }
        menueAktiv = true
        defer { menueAktiv = false; if loescht { loescht = false } }
        do {
            let j: [String: Any]
            var schonWeg = false
            switch aktion {
            case .umbenennen(let name):
                guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    melden("Bitte gib einen Namen ein.")
                    return false
                }
                j = try await HubaiAPI.post("chat-umbenennen", ["id": chat, "titel": name])
            case .anheften(let an):
                j = try await HubaiAPI.post("chat-anheften", ["id": chat, "an": an])
            case .loeschen:
                loescht = true
                do { j = try await HubaiAPI.post("chat-loeschen", ["id": chat]) }
                catch let e as NSError where e.domain == SendeFehler.domain && e.code == 404 {
                    // hubai kennt ihn nicht mehr, etwa weil die Antwort auf den ersten Tipp verloren ging. Dann ist er gelöscht.
                    schonWeg = true
                    j = ["ok": true]
                }
            }
            guard stand == menueStand else { return false }
            guard stimmt(j["ok"], true), j["fehler"] == nil else { throw URLError(.badServerResponse) }
            switch aktion {
            case .umbenennen:
                guard let neu = j["titel"] as? String, !neu.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw URLError(.badServerResponse)
                }
                if hier { abruf += 1; titel = neu }
            case .anheften(let an):
                guard stimmt(j["angeheftet"], an) else { throw URLError(.badServerResponse) }
                if hier { abruf += 1; angeheftet = an }
                melden(an ? "Angeheftet" : "Nicht mehr angeheftet")
            case .loeschen:
                for v in vorgaenge where v.chat == chat { geteiltErledigt(v.geteilt) }
                vorgaenge.removeAll { $0.chat == chat } // Mit dem Chat ist auch seine offene Nachricht weg
                // Aus einem Thread geht es dorthin zurück, wo er herkam, sonst zu seinem Koordinator.
                if hier, !zurueck() { wechseln(ort.pid.map { "projekt:" + $0 } ?? "neu") }
                if schonWeg { melden("Diesen Chat gibt es nicht mehr.", 4) }
            }
            return true
        } catch {
            guard stand == menueStand else { return false }
            // Sagt hubai selbst klar Nein, steht der Grund da. Nur ohne klare Antwort ist es offen.
            let e = error as NSError
            let klar = e.domain == SendeFehler.domain && [400, 403, 404, 409, 422].contains(e.code)
            melden(klar ? "Nicht geändert: " + e.localizedDescription : "Änderung unbestätigt. Bitte prüfe die Chatliste.", 4)
            return false
        }
    }

    /// Thread abschließen oder wieder öffnen
    func fertigSetzen(_ fertig: Bool, von stand: ChatStand) async {
        guard !gesperrt, stand == menueStand, let pid = ort.pid, let tid = ort.tid else { return }
        guard !menueAktiv else { melden("Eine Änderung läuft noch."); return }
        menueAktiv = true
        defer { menueAktiv = false }
        let soll = fertig ? "fertig" : "offen"
        do {
            let j = try await HubaiAPI.post("thread-stand", ["pid": pid, "tid": tid, "stand": soll])
            guard stand == menueStand else { return }
            guard j["stand"] as? String == soll else { throw URLError(.badServerResponse) }
            melden(fertig ? "Fertig" : "Wieder geöffnet")
            await laden()
        } catch {
            guard stand == menueStand else { return }
            let e = error as NSError
            melden(e.domain == SendeFehler.domain && e.code < 500 ? "Nicht geändert: " + e.localizedDescription : "Änderung unbestätigt. Bitte noch einmal versuchen.", 4)
        }
    }

    /// Die Checkliste kann nach einem Stopp noch „laeuft“ enthalten. Auch
    /// lokales Senden setzt laeuft schon vor dem nächsten bestätigten Stand.
    func checkStand(_ punkt: ProjektStand.Punkt) -> String {
        guard punkt.stand == "laeuft" else { return punkt.stand }
        guard ort.tid != nil, let team, team.laufBestaetigt, !team.archiv,
              geladen, !gesperrt, laeuft, (lauf ?? 0) >= 0, arbeitsPause == nil else { return "offen" }
        return "laeuft"
    }

    /// Der Auftrag bleibt beim Warten belegt und gegen Löschen geschützt.
    var arbeitsPause: String? {
        guard laeuft else { return nil }
        if abrufWartet || fehler != nil { return "Warte auf den aktuellen Stand" }
        if wartetAufEigenesJa { return "Wartet auf dein Ja" }
        return nil
    }

    private func stimmt(_ wert: Any?, _ soll: Bool) -> Bool {
        guard let n = wert as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return false }
        return n.boolValue == soll
    }

    func freigabe(_ f: ChatFreigabe, ja: Bool) async {
        guard !gesperrt, !freigabeUnterwegs.contains(f.id) else { return }
        // Gerade ist eine Karte dazugekommen oder verrutscht: Dieser Tipp galt vielleicht noch der anderen
        if ja, let kartenSeit, kartenSeit.duration(to: .now) < .milliseconds(600) { return }
        let gen = generation
        freigabeUnterwegs.insert(f.id)
        defer { freigabeUnterwegs.remove(f.id) }
        freigabeFehler[f.id] = nil
        unklar.remove(f.id)
        var grund: String?
        var offen = false
        do {
            var r: [String: Any]
            do {
                r = try await HubaiAPI.post("freigabe", ["id": f.id, "ja": ja])
            } catch {
                let e = error as NSError
                guard gen == generation, ja, e.code == 403,
                      e.localizedDescription.contains("entsperren"),
                      await HubaiAPI.entsperren(grund: String(f.satz.prefix(200))) else { throw error }
                guard gen == generation, freigaben.contains(where: { $0.id == f.id && $0.status == "wartet" }) else { return }
                r = try await HubaiAPI.post("freigabe", ["id": f.id, "ja": true])
            }
            guard gen == generation else { return }
            // Schon am anderen Gerät entschieden, oder die Antwort auf den ersten Tipp ging verloren: Dann gilt, was hubai sagt
            let stand = r["status"] as? String ?? ""
            let schon = stand == "abgelaufen" ? "Diese Anfrage war schon abgelaufen. Es ist nichts passiert."
                : ja && stand == "nein" ? "Das hast du schon abgelehnt."
                : !ja && ["ja", "erledigt", "fehler"].contains(stand) ? "Das hast du schon bestätigt." : nil
            // Ein Befehl kann durchgelaufen und trotzdem gescheitert sein, dann steht sein Fehlercode dabei
            // oder statt des Codes steht „null“ da, wenn hubai ihn nach der Zeitgrenze abgebrochen hat
            let roh = f.aufgabe == "befehl" ? (r["ergebnis"] as? [String: Any])?["code"] : nil
            let code = roh is NSNull ? -1 : ChatNachricht.ganz(roh) ?? 0
            let schief = stand == "fehler" || (stand == "erledigt" && code != 0)
            UINotificationFeedbackGenerator().notificationOccurred(schief ? .error : ja && schon == nil ? .success : .warning)
            if let schon { melden(schon, 4) }
        } catch {
            guard gen == generation else { return }
            offen = HubaiAPI.ohneAntwort(error)
            grund = offen ? "Hubai war gerade nicht erreichbar. Ob dein \(ja ? "Ja" : "Nein") ankam, ist noch nicht bestätigt." : error.localizedDescription
        }
        if !offen { await laden() }
        else if await nachsehen() { offen = false; if freigaben.contains(where: { $0.id == f.id && $0.status == "wartet" }) { grund = Self.nichtAngekommen } }
        // Das Nachladen räumt `fehler` auf. Was schiefging, steht darum an der Karte selbst.
        guard gen == generation, let grund else { return }
        let karte = freigaben.first(where: { $0.id == f.id })
        switch karte?.status {
        case "wartet":
            freigabeFehler[f.id] = grund
            if offen { unklar.insert(f.id) }   // Der nächste gelungene Abruf sagt es
        case "erledigt" where !ja: melden("Das hast du schon bestätigt.", 4)
        case "erledigt" where karte?.gut == true:
            // Nur die Antwort ging verloren. Die Karte ist damit weg, also sagt es ein Hinweis.
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            melden("Erledigt")
        case nil: melden(grund, 4)
        default: break   // die Karte zeigt jetzt selbst, was daraus wurde
        }
    }

    /// Mindestens so lange, wie man zum Lesen braucht. stumm: ohne Ansage, denn sie käme mit in eine laufende Aufnahme.
    func melden(_ t: String, _ mindestens: Double = 1.8, stumm: Bool = false) {
        let sekunden = max(mindestens, min(8, Double(t.count) * 0.06))
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { hinweis = t }
        if !stumm { Ansage.sagen(t) }
        let jetzt = t
        DispatchQueue.main.asyncAfter(deadline: .now() + sekunden) { [weak self] in if self?.hinweis == jetzt { withAnimation(.easeOut(duration: 0.25)) { self?.hinweis = nil } } }
    }

    /// Ganzer Chat als Text (Teilen)
    var alsText: String {
        nachrichten.filter { $0.wer == "du" || $0.wer == "claude" }.map { ($0.wer == "du" ? "Antonius: " : "Hubai: ") + ChatParser.klartext($0.text) }.joined(separator: "\n\n")
    }
}

/// Text einer Nachricht: Dateipfade zu Bildern/Videos herausziehen (ältere Antworten ohne Karten)
enum ChatText {
    /// Meldungen vom Server nennen manchmal die Firma der KI. Im Chat heißt sie Hubai (Antonius 16.12.).
    static func ohneFirma(_ t: String) -> String {
        t.replacingOccurrences(of: #"\b(Claude|ChatGPT|Gemini)\b"#, with: "Hubai", options: .regularExpression)
    }

    static let medienMuster = try! NSRegularExpression(pattern: "(?:^|[\\s(„\"`])((?:[\\wÄÖÜäöüß.\\-]+/)(?:[\\wÄÖÜäöüß.\\- ]+?/)*[\\wÄÖÜäöüß.\\- ]*?[\\wÄÖÜäöüß\\-]\\.(?:png|jpe?g|gif|webp|heic|mp4|mov|m4v))(?=$|[\\s),.;:!?“\"`])", options: [.caseInsensitive])

    // Karten und Markdown-Links behalten ihren vollständigen Inhalt,
    // auch wenn sie mit dem Namen eines anderen Films enden.
    private static func medienLinks(_ text: String) -> [NSRange: NSRange] {
        guard text.contains("](") else { return [:] }
        // UTF-16 wie bei den Fundstellen der regulären Ausdrücke. Nur die
        // äußere Klammer beendet den Link, auch bei Titeln wie „Film (alt)“.
        let zeichen = Array(text.utf16)
        var links: [NSRange: NSRange] = [:]
        var offen: [Int] = [], i = 0
        while i < zeichen.count {
            let c = zeichen[i]
            i += 1
            if c == 10 || c == 13 { offen.removeAll(keepingCapacity: true); continue }
            if c == 92, i < zeichen.count, zeichen[i] != 10, zeichen[i] != 13 { i += 1; continue }
            if c == 91 { offen.append(i - 1); continue }
            guard c == 93, let start = offen.popLast(), i < zeichen.count, zeichen[i] == 40 else { continue }
            i += 1
            let innen = i
            var tiefe = 1, zitat: UInt16?
            while i < zeichen.count {
                let z = zeichen[i]
                if z == 10 || z == 13 { break }
                i += 1
                if z == 92, i < zeichen.count, zeichen[i] != 10, zeichen[i] != 13 { i += 1; continue }
                if let ende = zitat {
                    if z == ende { zitat = nil }
                    continue
                }
                if tiefe == 1, (z == 34 || z == 39), i > innen + 1, zeichen[i - 2] == 32 || zeichen[i - 2] == 9 {
                    zitat = z
                } else if z == 40 {
                    tiefe += 1
                } else if z == 41 {
                    tiefe -= 1
                    if tiefe == 0 { break }
                }
            }
            // Ein noch nicht geschlossener Link bleibt bis zum Zeilenende
            // unverändert und ist keine Quelle für weitere Dateikarten.
            let span = NSRange(location: start, length: i - start)
            links[span] = NSRange(location: innen, length: tiefe == 0 ? i - 1 - innen : 0)
        }
        return links
    }

    private static func medienStellen(_ t: String) -> [(pfad: String, stelle: NSRange?)] {
        let ns = t as NSString
        let alle = NSRange(location: 0, length: ns.length)
        let funde = medienMuster.matches(in: t, range: alle)
        guard !funde.isEmpty else { return [] }
        let ziele = medienLinks(t)
        let geschuetzt = (ChatParser.karten.matches(in: t, range: alle).map(\.range) + Array(ziele.keys))
            .sorted { $0.location < $1.location }
        var index = 0, stellen: [(String, NSRange?)] = []
        for m in funde {
            let r = m.range(at: 1)
            while index < geschuetzt.count && NSMaxRange(geschuetzt[index]) <= r.location { index += 1 }
            let p = ns.substring(with: r)
            if p.lowercased().hasPrefix("http") || p.lowercased().hasPrefix("www") { continue }
            if index < geschuetzt.count && geschuetzt[index].location < NSMaxRange(r) {
                // Ein vollständiges lokales Linkziel bekommt seine bisherige
                // Vorschau, der Markdown-Link selbst bleibt unverändert.
                if let ziel = ziele[geschuetzt[index]], ziel.location <= r.location, NSMaxRange(r) <= NSMaxRange(ziel) {
                    let davor = ns.substring(with: NSRange(location: ziel.location, length: r.location - ziel.location))
                    let danach = ns.substring(with: NSRange(location: NSMaxRange(r), length: NSMaxRange(ziel) - NSMaxRange(r)))
                    let titel = danach.trimmingCharacters(in: .whitespaces)
                    guard davor.trimmingCharacters(in: .whitespaces).isEmpty,
                          titel.isEmpty || (danach.first?.isWhitespace == true &&
                            (titel.hasPrefix("\"") || titel.hasPrefix("'") || titel.hasPrefix("("))) else { continue }
                    stellen.append((p, nil))
                }
                continue
            }
            stellen.append((p, r))
        }
        return stellen
    }

    static func medien(_ t: String) -> [String] {
        var l: [String] = []
        for (p, _) in medienStellen(t) {
            if !l.contains(where: { $0.utf8.elementsEqual(p.utf8) }) { l.append(p) }
            if l.count == 9 { break }
        }
        return l
    }

    // Nur der alte, eindeutige Versandvorspann ist Metadaten.
    // Backticks oder Bildpfade mitten in einer Nachricht gehören zum Original.
    static let alterVersand = try! NSRegularExpression(
        pattern: #"^(?:`[^`\r\n]{1,300}`[ \t]*){1,10}habe ich dir geschickt\.(?=[ \t\r\n]|$) ?"#,
        options: [.caseInsensitive]
    )

    static func eigeneNachricht(_ text: String) -> (String, [String]) {
        func lokal(_ p: String) -> Bool {
            !p.isEmpty && !p.contains(":") && !p.contains("\\") && !p.contains("`") &&
                p.rangeOfCharacter(from: .controlCharacters) == nil &&
                !p.components(separatedBy: "/").contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
        }
        let ns = text as NSString
        if text.hasPrefix("`"), let m = alterVersand.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            let teile = ns.substring(with: m.range).components(separatedBy: "`")
            var pfade: [String] = []
            for i in stride(from: 1, to: teile.count, by: 2) {
                let p = teile[i]
                guard lokal(p), istMedium(p) else { return (text, []) }
                if !pfade.contains(where: { $0.utf8.elementsEqual(p.utf8) }) { pfade.append(p) }
            }
            return (ns.substring(from: NSMaxRange(m.range)), pfade)
        }
        // Alte reine Foto-Nachrichten. Kein zeilenweises Filtern von Code oder Prosa.
        guard text.hasPrefix("Eingang/") || text.hasPrefix("[[bild:") || text.hasPrefix("[[datei:") else {
            return (text, [])
        }
        var bilder: [String] = []
        for zeile in text.components(separatedBy: "\n") {
            var p = zeile
            if (p.hasPrefix("[[bild:") || p.hasPrefix("[[datei:")) && p.hasSuffix("]]") {
                p = String(p.dropFirst(p.hasPrefix("[[bild:") ? 7 : 8).dropLast(2))
                guard !p.contains("[["), !p.contains("]]") else { return (text, []) }
            } else if !p.hasPrefix("Eingang/") { return (text, []) }
            guard lokal(p), ChatParser.istBild(p), bilder.count < 10 else { return (text, []) }
            if !bilder.contains(where: { $0.utf8.elementsEqual(p.utf8) }) { bilder.append(p) }
        }
        return ("", bilder)
    }
    /// Hubais Text ohne Pfade, die unten als Bild gezeigt werden
    static func ohnePfade(_ t: String, _ pfade: [String]) -> String {
        let gezeigt = Set(pfade.map { Data($0.utf8) })
        let s = NSMutableString(string: t)
        for (p, stelle) in medienStellen(t).reversed() where gezeigt.contains(Data(p.utf8)) {
            guard let r = stelle else { continue }
            if r.location > 0, NSMaxRange(r) < s.length,
               s.character(at: r.location - 1) == 96, s.character(at: NSMaxRange(r)) == 96 {
                s.deleteCharacters(in: NSRange(location: r.location - 1, length: r.length + 2))
            } else {
                s.deleteCharacters(in: r)
            }
        }
        return s as String
    }
    // Alte Nachrichten bestehen teils nur aus Pfadzeilen aus dem Eingang.
    static func mitBildern(_ text: String, karten: Bool = true) -> (String, [String]) {
        var bilder: [String] = []
        let zeilen = text.components(separatedBy: "\n").filter { zeile in
            var p = zeile.trimmingCharacters(in: .whitespacesAndNewlines)
            if p.hasPrefix("`"), p.hasSuffix("`") { p = String(p.dropFirst().dropLast()) }
            if karten && (p.hasPrefix("[[bild:") || p.hasPrefix("[[datei:")) && p.hasSuffix("]]") {
                p = String(p.dropFirst(p.hasPrefix("[[bild:") ? 7 : 8).dropLast(2))
            } else if !p.hasPrefix("Eingang/") { return true }
            guard ChatParser.istBild(p), !p.hasPrefix("/"), !p.contains("://"),
                  !p.components(separatedBy: "/").contains("..") else { return true }
            if !bilder.contains(where: { $0.utf8.elementsEqual(p.utf8) }) { bilder.append(p) }
            return false
        }
        return (zeilen.joined(separator: "\n"), bilder)
    }
    // Nur Freitext wird zur Galerie. Auch ein zweites Vorkommen desselben
    // Dateinamens in einem Codebeispiel bleibt vollständig erhalten.
    static func antwortMedien(_ t: String, neu: Bool) -> (String, [String]) {
        let teile = ChatParser.codeTeile(t)
        var bilder: [String] = []
        let texte = teile.map { teil -> String in
            guard !teil.code, neu else { return teil.text }
            let (text, pfade) = mitBildern(teil.text, karten: false)
            for p in pfade where !bilder.contains(where: { $0.utf8.elementsEqual(p.utf8) }) { bilder.append(p) }
            return text
        }
        let prosa = teile.indices.map { teile[$0].code ? "\n" : texte[$0] }.joined()
        let extra = bilder + medien(prosa).filter { p in !bilder.contains(where: { $0.utf8.elementsEqual(p.utf8) }) }
        guard !extra.isEmpty else { return (t, []) }
        let text = teile.indices.map { teile[$0].code ? texte[$0] : ohnePfade(texte[$0], extra) }.joined()
        return (text, extra)
    }

    // Technisches einklappen (Antonius 16.12., wie Web #299): ab einer eigenen Zeile „Technisch“ bis zu Testen / Selbst machen / Nichts zu tun oder der nächsten Frage.
    static let technikZeile = try! NSRegularExpression(pattern: "^[ \\t]*(?:#{1,4}[ \\t]*)?(?:\\*\\*)?Technisch(?:e (?:Einzelheiten|Details))?(?:\\*\\*)?[ \\t]*:?(?:\\*\\*)?[ \\t]*$", options: [.caseInsensitive, .anchorsMatchLines])
    static let technikEnde = try! NSRegularExpression(pattern: "^[ \\t]*(?:#{1,4}[ \\t]*)?(?:\\*\\*)?(?:Testen|Selbst machen|Nichts zu tun)(?=\\.?\\*\\*|[ \\t]*:|[ \\t]*\\.?[ \\t]*$)", options: [.caseInsensitive, .anchorsMatchLines])
    static let technikFrage = try! NSRegularExpression(pattern: "^[^\\r\\n]*\\?[ *_)\\t]*$", options: [.anchorsMatchLines])
    // Auch ein Hinweis mitten in einer Liste bleibt mit dem nachfolgenden Text sichtbar.
    static let technikHinweis = try! NSRegularExpression(
        pattern: #"^[^\r\n]*\b(?:achtung|warnung|wichtig|sicherheit\w*|risiko|gefahr|datenverlust|kostenpflichtig|freigabe\w*|freigeben|freigegeben|zustimmung|bestätig\w*|dein (?:Ja|Okay)|gesperrt|blockiert)\b"#,
        options: [.caseInsensitive, .anchorsMatchLines])
    static let technikKarte = try! NSRegularExpression(pattern: "\\[\\[(?:frage|zahlung|vorschlaege|angebot|kauf):", options: [])
    static let technikZaun = try! NSRegularExpression(pattern: "^[ \\t]*(?:(`{3,})[^`\\n]*\\n.*?(?:^[ \\t]*\\1`*[ \\t]*$|\\z)|(~{3,})[^\\n]*\\n.*?(?:^[ \\t]*\\2~*[ \\t]*$|\\z))", options: [.anchorsMatchLines, .dotMatchesLineSeparators])
    /// Erste Fundstelle außerhalb von Codezäunen (Codeblöcke und Überschriften darin werden nie zerteilt)
    private static func ausserhalbZaun(_ re: NSRegularExpression, in t: String) -> NSRange? {
        let alle = NSRange(location: 0, length: (t as NSString).length)
        let zaeune = technikZaun.matches(in: t, range: alle).map { $0.range }
        return re.matches(in: t, range: alle).first { m in !zaeune.contains { NSLocationInRange(m.range.location, $0) } }?.range
    }
    /// Nur Anzeige: Der gespeicherte Text bleibt das Original (Kopieren, Vorlesen, Teilen nutzen ihn).
    static func technikTeile(_ t: String) -> (vorn: String, technik: String, rest: String)? {
        let ns = t as NSString
        guard t.range(of: "technisch", options: .caseInsensitive) != nil,
              let m = ausserhalbZaun(technikZeile, in: t) else { return nil }
        // Steht vor dem Abschnitt schon eine Frage-/Zahlungskarte, bleibt die Antwort ungeteilt (sonst zählt jeder Teil Fragen für sich und die erste Wahl blockiert die zweite)
        if ausserhalbZaun(technikKarte, in: ns.substring(to: m.location)) != nil { return nil }
        let ab = ns.substring(from: m.location + m.length) as NSString
        let ende = [technikEnde, technikKarte, technikFrage, technikHinweis].compactMap { ausserhalbZaun($0, in: ab as String)?.location }.min()
        let technik = (ende.map { ab.substring(to: $0) } ?? (ab as String)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !technik.isEmpty else { return nil }
        // Auch bei unvollständigen Karten vorsichtshalber nicht aufteilen. Die Nummerierung
        // darf nie in zwei Antwortansichten mit derselben Nachrichten-ID neu beginnen.
        if t.contains("[[") {
            let karten = ChatParser.karten.matches(in: t, range: NSRange(location: 0, length: ns.length))
                .filter { ["frage", "zahlung"].contains(ns.substring(with: $0.range(at: 1))) }
            if let erste = karten.first, let letzte = karten.last,
               erste.range.location < m.location && letzte.range.location >= m.location { return nil }
            let grenze = m.location + m.length + (ende ?? ab.length)
            if karten.contains(where: { $0.range.location >= m.location && $0.range.location < grenze }) { return nil }
        }
        let rest = ende.map { ab.substring(from: $0) } ?? ""
        return (ns.substring(to: m.location), technik, rest.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    // Nur feste Erklärungen zu den Begriffen. Aus einer Befehlszeile oder
    // „Kein Upload“ lässt sich kein ausgeführter Schritt ableiten.
    static func technikHilfe(_ text: String) -> [String] {
        let begriffe = [
            (#"(?<![\w./-])Zweig\b"#, "Ein Zweig ist ein eigener Arbeitsstand."),
            (#"\bÄnderung[ \t:*#\x60„“]{1,20}[0-9a-f]{6,64}\b"#, "Das Kürzel hinter „Änderung“ hilft, sie wiederzufinden."),
            (#"\bTypprüfung\b"#, "Die Typprüfung erkennt etwa Text, wo eine Zahl erwartet wird."),
            (#"\bgit[ \t]+revert\b"#, "Mit „git revert“ lässt sich eine Änderung rückgängig machen."),
            (#"(?<![\w./-])Upload\b"#, "Ein Upload überträgt Dateien auf einen Server."),
            (#"\bVeröffentlichung\b"#, "Eine Veröffentlichung macht die Änderung für Nutzer verfügbar.")
        ]
        return begriffe.compactMap { muster, hilfe in
            text.range(of: muster, options: [.regularExpression, .caseInsensitive]) != nil ? hilfe : nil
        }
    }

    // Eine abspielbare Karte muss auch das Ziel des kleinen Players
    // bleiben. Nur Text und Beispiele dürfen im Technikteil verschwinden.
    static func technikKlappbar(_ vorn: String, _ technik: String, _ rest: String) -> Bool {
        guard kartenPfade(technik).isEmpty else { return false }
        // Getrennte Antwortansichten erkennen gleiche Karten nur im
        // eigenen Abschnitt. Doppelte Ziele zusammenhängend zeichnen.
        guard vorn.contains("[["), rest.contains("[[") else { return true }
        return kartenPfade(vorn).isDisjoint(with: kartenPfade(rest))
    }

    private static func kartenPfade(_ text: String) -> Set<Data> {
        guard text.contains("[[") else { return [] }
        var gezeigt = Set<Data>()
        for block in ChatParser.bloecke(text) {
            switch block {
            case .bilder(let bilder): for p in bilder { gezeigt.insert(Data(p.utf8)) }
            case .datei(let p): gezeigt.insert(Data(p.utf8))
            default: break
            }
        }
        return gezeigt
    }

    /// Für Pfade im Freitext, die schon eine Karte besitzen, keine zweite anlegen.
    static func ohneVorhandeneKarten(_ pfade: [String], in text: String) -> [String] {
        guard !pfade.isEmpty else { return [] }
        let gezeigt = kartenPfade(text)
        return pfade.filter { !gezeigt.contains(Data($0.utf8)) }
    }

    /// Videos spielen in ihrer eigenen Karte, im Bilderraster blieben sie leer.
    static func getrennt(_ l: [String]) -> (bilder: [String], videos: [String]) {
        (l.filter { !ChatParser.istVideo($0) }, l.filter(ChatParser.istVideo))
    }
    static func istMedium(_ p: String) -> Bool { ["png", "jpg", "jpeg", "gif", "webp", "heic", "mp4", "mov", "m4v"].contains((p as NSString).pathExtension.lowercased()) }
}

/// Ausschließlich die Angaben an dieser Antwort. „claude“ im Feld wer
/// bezeichnet auch andere KIs, die aktuelle Auswahl gilt erst für neue Fragen.
struct AntwortAblauf {
    struct Zeile: Identifiable {
        let id: String
        let zeit: Double?
        let text: String
        var anzahl = 1
    }

    let kopf: String
    let zeilen: [Zeile]
    let mitDatum: Bool
    let mitSekunden: Bool

    init(_ antwort: ChatNachricht) {
        func name(_ ki: String?) -> String? {
            if !antwort.ablauf.isEmpty { return ChatSchritt.projektName(ki) }
            switch ki {
            case "claude": return "Claude"
            case "chatgpt": return "ChatGPT"
            case "codex": return "Codex"
            case "gemini": return "Gemini"
            default: return nil
            }
        }
        let ki = name(antwort.ki)
        let zeit = antwort.importStelle ? nil : ChatZeit.gueltig(antwort.zeit)
        let titel = ki.map { "Antwort von " + $0 } ?? "KI nicht vermerkt"
        // Im Projekt steht dieselbe Uhrzeit bereits am letzten Schritt.
        let schritte = antwort.ablauf.isEmpty ? antwort.schritte : antwort.ablauf
        let beimTitel = zeit == nil || !antwort.ablauf.isEmpty ? nil : ChatZeit.imMenue(antwort)
        kopf = [titel, beimTitel].compactMap { $0 }.joined(separator: " · ")

        // Gleiche Zeiten behalten die gemeldete Reihenfolge. Schritte ohne
        // belegte Zeit stehen separat, ohne ihnen eine Uhrzeit zuzuweisen.
        let eintraege = schritte.compactMap { s -> Zeile? in
            var text = (s.arbeitet ? s.jetzt : s.verlaufsText).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.fehler { text = text.isEmpty ? "Fehler" : "Fehler · " + text }
            else if s.arbeitet { text = text.isEmpty ? "Noch offen" : "Noch offen · " + text }
            guard !text.isEmpty else { return nil }
            if let beteiligt = name(s.ki), beteiligt != ki { text += " · " + beteiligt }
            // Bei einem offenen Platzhalter gehört die Zeit zum gesamten Lauf.
            let uhr = s.offen && s.text.isEmpty ? nil : ChatZeit.gueltig(s.zeit)
            return Zeile(id: s.id, zeit: uhr, text: text)
        }.sorted { ($0.zeit ?? .infinity) < ($1.zeit ?? .infinity) }

        var liste: [Zeile] = []
        for z in eintraege {
            if let letzte = liste.last, letzte.text == z.text, let a = letzte.zeit, let b = z.zeit,
               Int(a / 60_000) == Int(b / 60_000) {
                liste[liste.count - 1].anzahl += 1
            } else {
                liste.append(z)
            }
        }
        zeilen = liste
        var zeiten = liste.compactMap(\.zeit)
        // Kurze Vorgänge sollen nicht zweimal dieselbe Minute anzeigen.
        var kurz = false
        for i in zeiten.indices.dropFirst() {
            let a = zeiten[i-1], b = zeiten[i]
            if a != b && Int(a / 60_000) == Int(b / 60_000) { kurz = true; break }
        }
        mitSekunden = kurz
        if let zeit { zeiten.append(zeit) }
        if let ab = zeiten.min(), let bis = zeiten.max() {
            mitDatum = !Calendar.autoupdatingCurrent.isDate(Date(timeIntervalSince1970: ab / 1000),
                                                           inSameDayAs: Date(timeIntervalSince1970: bis / 1000))
        } else { mitDatum = false }
    }

    func uhr(_ z: Zeile) -> String? {
        guard let ms = z.zeit else { return nil }
        return Date(timeIntervalSince1970: ms / 1000).formatted(date: mitDatum ? .numeric : .omitted,
                                                              time: mitSekunden ? .standard : .shortened)
    }
}

private struct AntwortSchritte: View {
    let antwort: ChatNachricht
    let stil: ChatStil
    @State private var alle = false
    @Environment(\.dynamicTypeSize) private var schrift

    var body: some View {
        let ablauf = AntwortAblauf(antwort)
        let zeilen = ablauf.zeilen
        let ersteOhneZeit = zeilen.first(where: { $0.zeit == nil })?.id
        let anordnung = schrift.isAccessibilitySize || ablauf.mitDatum
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
        VStack(alignment: .leading, spacing: 7) {
            Text(verbatim: ablauf.kopf).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if zeilen.isEmpty {
                Text("Keine einzelnen Schritte gespeichert.").foregroundColor(stil.leise)
            }
            ForEach(zeilen.prefix(alle ? zeilen.count : 5)) { zeile in
                if zeile.id == ersteOhneZeit {
                    Text("Ohne Uhrzeit").font(.caption).foregroundColor(stil.leise).accessibilityAddTraits(.isHeader)
                }
                anordnung {
                    if let uhr = ablauf.uhr(zeile) {
                        Text(verbatim: uhr).font(.caption.monospacedDigit()).foregroundColor(stil.leise).layoutPriority(1)
                    }
                    Text(verbatim: zeile.text + (zeile.anzahl > 1 ? " (\(zeile.anzahl)×)" : ""))
                }
                .accessibilityElement(children: .combine)
            }
            if zeilen.count > 5 {
                Button { alle.toggle() } label: {
                    Text(alle ? "Weniger anzeigen" : "Alle Schritte anzeigen")
                        .font(.footnote.weight(.medium)).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(alle ? "aufgeklappt" : "eingeklappt")
            }
        }
        .font(.subheadline)
        .foregroundColor(stil.text)
    }
}

private struct TechnikHilfe: View {
    let text: String
    let stil: ChatStil

    var body: some View {
        let hilfen = ChatText.technikHilfe(text)
        if !hilfen.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                Text("Kurz erklärt").font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
                ForEach(hilfen, id: \.self) { hilfe in Text(verbatim: hilfe).font(.footnote) }
            }
            .padding(.top, 6)
            .foregroundColor(stil.text)
        }
    }
}

/// Kleine Beschriftung mit voller Tippfläche für Ablauf und technischen Wortlaut.
struct TechnikEinklapper<Inhalt: View>: View {
    let stil: ChatStil
    let titel: String
    let inhalt: Inhalt
    @State private var offen = false
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    init(stil: ChatStil, titel: String = "Technischer Wortlaut", @ViewBuilder inhalt: () -> Inhalt) {
        self.stil = stil
        self.titel = titel
        self.inhalt = inhalt()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let ruhig = stil.wenigBewegung || systemRuhe
            Button { withAnimation(ruhig ? nil : Bewegung.blende) { offen.toggle() } } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).rotationEffect(.degrees(offen ? 90 : 0))
                    Text(verbatim: titel).font(.footnote.weight(.medium))
                }
                .foregroundColor(stil.leise)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: titel))
            .accessibilityValue(offen ? "aufgeklappt" : "eingeklappt")
            .accessibilityAddTraits(.isButton)
            if offen { inhalt.font(.subheadline).transition(.opacity) }
        }
    }
}

/// Was der Chat-Bildschirm von der App braucht (Vorschau, Teilen, Seiten öffnen, Webseiten)
struct ChatUmgebung {
    // Ausschließlich eine bereits autorisierte Quelle, nie die ungefilterte Chatliste.
    let universumZugang = Universum.Bereichszugang()
    var neu = false
    var oeffnen: (URL) -> Void = { _ in }
    var teilen: (URL, String?) -> Void = { _, _ in }
    var teilenText: (String) -> Void = { _ in }
    var gehe: ([String: Any]) -> Void = { _ in }
    var web: (URL) -> Void = { _ in }
    var schliessen: () -> Void = {}
}

// Dieselbe Grenze je Datei wie /z/hochladen. Ein Größenfehler bleibt an
// der Kachel, damit keine unvollständige Auswahl gesendet werden kann.
private enum AnhangImport: LocalizedError {
    case zuGross, geaendert
    static let maximum = 200_000_000

    var errorDescription: String? {
        switch self {
        case .zuGross: return "Zu groß. Maximal 200 MB pro Anhang."
        case .geaendert: return "Die Dateigröße hat sich beim Lesen geändert."
        }
    }

    static func pruefe(_ anzahl: Int) throws {
        guard anzahl <= maximum else { throw AnhangImport.zuGross }
    }

    static func lesen(_ url: URL) throws -> Data {
        var quelle = url
        quelle.removeCachedResourceValue(forKey: .fileSizeKey)
        let groesse = try? quelle.resourceValues(forKeys: [.fileSizeKey]).fileSize
        if let groesse { try pruefe(groesse) }
        let datei = try FileHandle(forReadingFrom: quelle)
        defer { try? datei.close() }
        var daten = Data()
        if let groesse, groesse > 0 { daten.reserveCapacity(groesse) }
        // Anbieter können die Größe noch nicht kennen. Am Limit genau ein
        // weiteres Byte prüfen, niemals einen abgeschnittenen Inhalt hochladen.
        while true {
            try Task.checkCancellation()
            let anzahl = min(1_048_576, maximum - daten.count + 1)
            guard let block = try datei.read(upToCount: anzahl), !block.isEmpty else { break }
            try pruefe(daten.count + block.count)
            daten.append(block)
        }
        if let groesse, groesse != daten.count { throw AnhangImport.geaendert }
        return daten
    }
}

// Die temporäre URL aus Fotos ist nur während des Imports gültig.
// Den Größenfehler als Ergebnis behalten, auch wenn der Anbieter Fehler verpackt.
private struct AnhangVideo: Transferable {
    let ergebnis: Result<Data, AnhangImport>

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { eingang in
            do {
                return AnhangVideo(ergebnis: .success(try AnhangImport.lesen(eingang.file)))
            } catch let fehler as AnhangImport {
                return AnhangVideo(ergebnis: .failure(fehler))
            }
        }
    }
}

/// Angehängtes Video über dem Textfeld: Standbild im eigenen Format mit Abspielzeichen. Ohne Standbild steht der Name da.
private struct VideoVorschau: View {
    let pfad: String
    let platz: CGSize
    @State private var bild: UIImage?

    var body: some View {
        let b = bild ?? StandBild.sofort(pfad)
        let g: CGSize = b.map { HubaiBild.passend($0.size, in: platz) } ?? platz
        ZStack {
            if let b { Image(uiImage: b).resizable() } else { Color(uiColor: .tertiarySystemFill) }
            VStack(spacing: 1) {
                Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundColor(.white)
                    .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.55)))
                if b == nil { Text(verbatim: (pfad as NSString).lastPathComponent).font(.caption2).lineLimit(1).truncationMode(.middle).padding(.horizontal, 4) }
            }
        }
        .frame(width: g.width, height: g.height)
        .clipShape(RoundedRectangle(cornerRadius: min(12, min(g.width, g.height) / 4), style: .continuous))
        .task { if let neu = await StandBild.holen(pfad), !Task.isCancelled { bild = neu } }
    }
}

/// Tippfläche zum Entfernen: Die ersten `ueber` Punkte liegen über dem Bild und gelten nur in der oberen Hälfte.
private struct EntfernenFlaeche: Shape {
    let ueber: CGFloat
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(CGRect(x: rect.minX + ueber, y: rect.minY, width: rect.width - ueber, height: rect.height))
        if ueber > 0 { p.addRect(CGRect(x: rect.minX, y: rect.minY, width: ueber, height: rect.height / 2)) }
        return p
    }
}

// Ein fester Platz pro Auswahl, unabhängig von der Dauer des Hochladens.
private struct AnhangEntwurf: Identifiable {
    var id = UUID()
    var quelle: PhotosPickerItem?
    var datei: URL?
    var pfad: String?
    var daten: Data?
    var bild: UIImage?
    // Nach einer verlorenen Antwort erwartet der Server dieselbe Kennung und denselben Namen.
    var medienname: String?
    var fehler: String?
    var zuGross = false
    var neuWaehlen = false
}

// Nachrichten-IDs sind nur innerhalb eines Chats eindeutig. Der alte Bestand
// hubaiBewertung enthält keinen Chatbezug und bleibt unverändert erhalten.
@MainActor
private final class ChatBewertungen: ObservableObject {
    static let gemeinsam = ChatBewertungen()
    private static let speicher = "hubaiBewertungenV2"
    @Published private var werte: [String: Int]?

    private init() {
        if let daten = UserDefaults.standard.object(forKey: Self.speicher) {
            werte = daten as? [String: Int]
        } else {
            werte = [:]
        }
    }

    private func schluessel(_ chat: String, _ id: String) -> String {
        Data(SHA256.hash(data: Data(chat.utf8))).base64EncodedString() + "." + id
    }

    func wert(_ chat: String, _ id: String) -> Int {
        werte?[schluessel(chat, id)] ?? 0
    }

    func umschalten(_ chat: String, _ id: String, _ w: Int) -> Int? {
        // Einen nicht lesbaren Bestand niemals mit einer leeren Liste ersetzen.
        guard var neu = werte else { return nil }
        let key = schluessel(chat, id)
        neu[key] = neu[key] == w ? nil : w
        UserDefaults.standard.set(neu, forKey: Self.speicher)
        werte = neu
        return neu[key] ?? 0
    }
}

@MainActor
struct ChatAnsicht: View {
    private var schrift = ChatSchrift()
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @StateObject var m: ChatModell
    let stil: ChatStil
    let umgebung: ChatUmgebung
    let start: String?

    init(m: ChatModell, stil: ChatStil, umgebung: ChatUmgebung, mic: ChatMikro, start: String? = nil) {
        self.mic = mic
        _m = StateObject(wrappedValue: m)
        self.stil = stil
        self.umgebung = umgebung
        self.start = start
    }
    private var akzent: Color { stil.akzent }
    @Environment(\.dynamicTypeSize) private var schriftstufe
    @Environment(\.accessibilityVoiceOverEnabled) private var vorlesehilfe   // dann stehen die Knöpfe unter jeder Antwort
    @State private var fortschrittAuf: Set<String> = []   // aufgeklappte Karten, bleiben beim Rollen offen
    @State private var bereichAuf: BereichBild?     // Blatt eines Bereichs im Hauptchat
    @State private var eingabe = ""
    @State private var auswahl: [PhotosPickerItem] = []
    @State private var fotosAuf = false
    @State private var dateienAuf = false
    @State private var kameraAuf = false
    @State private var anhangEntwuerfe: [AnhangEntwurf] = []
    @State private var anhangLeser: [UUID: Task<Data, Error>] = [:]
    @State private var dateiDetails: DateiDetails?
    private var anhaenge: [String] { anhangEntwuerfe.compactMap(\.pfad) }
    private var offeneAnhaenge: Bool { anhangEntwuerfe.contains { $0.pfad == nil } }
    // Geteiltes (Geteiltes.swift): Links haben ihre eigene Zeile und gehen beim Senden vor den Text.
    @State private var links: [String] = []
    @State private var anhangInfos: [Data: AnhangInfo] = [:]
    @State private var schickenAuf = false
    @ScaledMetric(relativeTo: .body) private var zeilenHoehe: CGFloat = 56
    @State private var verlassen = false
    @State private var entwurfFehler: String?
    @State private var vergleichAuf = false
    @State private var hochladend = 0
    @State private var ausSprache = false
    @ObservedObject private var mic: ChatMikro
    @ObservedObject private var vorleser = Vorleser.shared
    // Im neuen Chat beendet nur er selbst das Diktat: mit Stopp, mit dem Pfeil oder mit „Verwerfen“, nie durch Tippen.
    @GestureState private var mikroBeruehrt = false
    @State private var druck = MikroDruck()
    @State private var druckStart = Date()
    @State private var druckStartetMic = false
    @State private var diktatVergleich: DiktatStand?
    @State private var diktatOrt = DiktatFeld.Ort()
    @State private var abgewiesen: String?     // Änderung an den erkannten Wörtern, nur für einen Durchgang (feldText)
    @State private var abweisungen = 0         // zählt sie, damit auch zweimal dieselbe wieder verschwindet
    @State private var holtZurueck: String?    // Sprachnachricht, die fertig mitgeschrieben ins Feld kommt statt hinauszugehen
    @FocusState private var fokus: Bool
    @State private var seitenleiste = false
    @State private var threadsAuf = false   // die Leiste zeigt die Threads dieses Projekts und kommt von rechts
    @State private var lokaleBilder: [UIImage] = []
    @State private var lokaleSeite = 0
    @State private var vollbild: VollbildAuswahl?
    @State private var sprachmodus = false
    @State private var auswahlText: AuswahlTextEintrag?
    @State private var schrittAuswahl: SchrittAuswahl?
    @State private var amEnde = true
    @State private var griff = 0        // zählt, wie oft er selbst in den Verlauf gegriffen hat (ab iOS 18)
    @State private var obenSichtbar = false
    @State private var fokusFolge = 0
    @State private var sprungFolge = 0
    @State private var letzteAnzahl = 0
    @State private var umbenennenAuf = false
    @State private var neuerName = ""
    @State private var loeschenFrage = false
    @State private var nameZiel: ChatStand?
    @State private var loeschZiel: ChatStand?
    @State private var universumStart = true
    @State private var checklisteAuf = false
    @State private var gewaehlterPunkt: ChatModell.Punktwahl?
    @State private var punktRueckweg: ChatModell.UniversumZiel?
    @Environment(\.scenePhase) private var chatPhase
    @State private var schritteAuf = false
    @State private var schrittZiel: ChatStand?
    @State private var pruefverlaufAuf = false
    @State private var antippZeit = Date.distantPast
    @State private var angetippt: String?       // Antwort, unter der gerade die Knöpfe stehen
    @ObservedObject private var bewertungen = ChatBewertungen.gemeinsam
    @State private var gestartet = false
    @State private var schreibt = false     // folgt dem Fokus weich: Eingabe in zwei Zeilen
    @State private var gesendetUm = Date.distantPast
    /// Nach dem Senden liegt an derselben Stelle „Live“ oder „Stopp“. Ein zweiter schneller Tipp gilt noch der Nachricht.
    private var geradeGesendet: Bool { umgebung.neu && (0..<0.6).contains(Date().timeIntervalSince(gesendetUm)) }

    private var chatInhalt: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                if !umgebung.neu { kopfAlt }
                if m.istNeu && m.nachrichten.isEmpty && !m.laeuft {
                    if umgebung.neu && universumStart && !m.imProjekt && !geteiltDabei {
                        Universum(sichtbar: !seitenleiste && !sprachmodus && !m.gesperrt && !schickenAuf
                            && vollbild == nil && lokaleBilder.isEmpty,
                            sprache: {
                                guard !wechselGesperrt, !mic.abgegeben, !geradeGesendet, !m.ungeklaert else { return }
                                fokus = false; sprachmodus = true
                            }, uebersicht: { universumStart = false },
                            einstellungen: { aktionen.gehe(["b": "kikonten"]) }, ohneBewegung: stil.wenigBewegung,
                            zugang: umgebung.universumZugang)
                    } else if umgebung.neu {
                        GeometryReader { platz in
                            ScrollView {
                                leerAnsicht.frame(minHeight: platz.size.height)
                            }
                            .scrollDismissesKeyboard(.interactively)
                        }
                    } else { leerAnsicht }
                } else { verlauf }
            }
            // Neues Aussehen: Kopf und Eingabe schweben, der Verlauf läuft darunter durch.
            .safeAreaInset(edge: .top, spacing: 0) { if umgebung.neu { kopfNeu } }
            .background { stil.bg.ignoresSafeArea() }
            .safeAreaInset(edge: .bottom, spacing: 0) { eingabeBereich }
            .accessibilityHidden(seitenleiste || schickenAuf || (umgebung.neu && (vollbild != nil || !lokaleBilder.isEmpty)))
            // vom linken Rand wischen öffnet die Chats (wie ChatGPT)
            Color.clear.frame(width: 12).frame(maxHeight: .infinity).contentShape(Rectangle()).padding(.top, 64)
                .gesture(DragGesture(minimumDistance: 12).onEnded { v in if v.translation.width > 50 && !umzugGesperrt { leisteOeffnen() } })
            if seitenleiste {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = false } }
                    .accessibilityElement().accessibilityLabel(threadsAuf ? "Threads schließen" : "Chatliste schließen").accessibilityAddTraits(.isButton)
                    .accessibilityAction { seitenleiste = false }
                    .transition(.opacity)
                leiste
            }
            if schickenAuf { schickenLeiste }
            hinweisBlase
        }
    }

    /// Chats und Projekte von links, die Threads eines Projekts von rechts
    private var leiste: some View {
        let stand = m.menueStand
        let seite: Edge = threadsAuf ? .trailing : .leading
        let aktiv = m.laeuft && m.geladen && !m.gesperrt && m.arbeitsPause == nil
        return ChatSeitenleiste(stil: stil, neu: umgebung.neu, aktuell: m.id, laeuftHier: m.laeuft, arbeitetHier: aktiv, threads: threadsAuf ? m.ort.pid : nil, aendern: { aktion, chat in
            await chatAktion(aktion, chat: chat, von: stand, liste: true)
        }, waehlen: { id, titel in
            guard seitenleiste else { return }   // ein neues Projekt war erst fertig, als er schon woanders war
            let ziel = ChatOrt(id)
            // Nur ein Thread oder der Sprung in ein anderes Projekt hat einen Rückweg.
            // Der eigene Koordinator bleibt wie bisher die oberste Ebene.
            let hinein = threadsAuf && (!ziel.koordinator || ziel.pid != m.ort.pid)
            leisteSchliessen()
            if threadsAuf && id == m.id { return }
            if hinein { chatHier(id, titel: titel) } else { m.wechseln(id, titel: titel) }
        }, sprachmodus: {
            leisteSchliessen()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { sprachmodus = true }
        }, gehe: { z in
            guard !umgebung.neu else { return }
            seitenleiste = false
            seiteOeffnen(z)
        }, schliessen: leisteSchliessen)
        .frame(maxWidth: .infinity, alignment: threadsAuf ? .trailing : .leading)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { seitenleiste = false }
        .transition(.move(edge: seite))
        .gesture(DragGesture(minimumDistance: 16).onEnded { v in
            if threadsAuf ? v.translation.width > 60 : v.translation.width < -60 { leisteSchliessen() }
        })
    }
    private func leisteOeffnen(threads: Bool = false) {
        fokus = false
        if geteiltDabei && !threads { return schicken(auf: true) }
        threadsAuf = threads
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = true }
    }
    private func leisteSchliessen() {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = false }
    }

    // MARK: Geteiltes

    /// Etwas Geteiltes steht im Entwurf. Ein Link hat nur in dieser Ansicht seine Zeile, darum zählt er immer.
    private var geteiltDabei: Bool {
        guard umgebung.neu else { return false }
        if !links.isEmpty { return true }
        return !m.geteilt.isEmpty && (m.geteilterText && !eingabe.isEmpty || anhangEntwuerfe.contains { $0.pfad.map { anhangInfos[Data($0.utf8)] != nil } ?? false })
    }
    /// Mit Geteiltem darf er wechseln, nur nicht mitten im Senden oder Aufnehmen
    private var umzugGesperrt: Bool {
        geteiltDabei ? m.sendet || m.schreibtMit || mic.hoert || mic.prueft : wechselGesperrt
    }
    private func schicken(auf: Bool) {
        if auf && !mic.fassungen.isEmpty { vergleichAuf = true; return }
        fokus = false
        withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { schickenAuf = auf }
    }
    @ViewBuilder private var schickenLeiste: some View {
        Color.black.opacity(0.45).ignoresSafeArea()
            .onTapGesture { schicken(auf: false) }
            .accessibilityElement().accessibilityLabel("Auswahl schließen").accessibilityAddTraits(.isButton)
            .accessibilityAction { schicken(auf: false) }
            .transition(.opacity)
        SchickenAnListe(stil: stil, aktuell: m.id) { id, titel in
            guard schickenAuf else { return }
            schicken(auf: false)
            guard id != m.id, !umzugGesperrt else { return }
            Vorleser.shared.stopp()
            m.wechseln(id, titel: titel)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape) { schicken(auf: false) }
        .transition(.move(edge: .leading))
        .gesture(DragGesture(minimumDistance: 16).onEnded { v in if v.translation.width < -60 { schicken(auf: false) } })
    }
    /// Was wirklich gesendet wird: erst die Links, dann sein Text
    private func mitLinks(_ text: String) -> String {
        links.isEmpty ? text : (links + [text]).filter { !$0.isEmpty }.joined(separator: "\n")
    }
    /// Über die volle Breite: Er soll lesen können, was mitgeht.
    private var geteilteZeilen: some View {
        let anzahl = anhangEntwuerfe.count + links.count
        let hoechstens = schriftstufe.isAccessibilitySize ? 1 : fokus || mic.hoert ? 2 : 4
        let sichtbar = min(anzahl, hoechstens)
        return ScrollView(.vertical) {
            VStack(spacing: 6) {
                ForEach(anhangEntwuerfe) { teil in geteilteZeile(teil) }
                ForEach(links, id: \.self) { l in
                    GeteiltZeile(zeile: .link(l), hoehe: zeilenHoehe, stil: stil,
                                 oeffnen: { if let u = URL(string: l) { umgebung.web(u) } },
                                 entfernen: { links.removeAll { $0 == l } })
                }
            }
        }
        // Passt nicht alles, schaut der Anfang der nächsten Zeile heraus.
        .frame(height: CGFloat(sichtbar) * (zeilenHoehe + 6) - 6 + (anzahl > sichtbar ? 24 : 0))
        .scrollDisabled(anzahl <= sichtbar)
    }
    @ViewBuilder private func geteilteZeile(_ teil: AnhangEntwurf) -> some View {
        if let p = teil.pfad {
            GeteiltZeile(zeile: .datei(p, anhangInfos[Data(p.utf8)]), bild: ChatParser.istBild(p) ? p : nil, datei: p, hoehe: zeilenHoehe, stil: stil,
                         oeffnen: { entwurfsDateiOeffnen(teil) }, entfernen: { entwurfsDateiEntfernen(teil) })
        } else { // hier dazu ausgesucht, lädt noch hoch
            anhangKachel(teil, 48, 8).frame(maxWidth: .infinity, minHeight: zeilenHoehe, maxHeight: zeilenHoehe, alignment: .leading)
        }
    }

    @ViewBuilder private var hinweisBlase: some View {
        if m.loescht || m.hinweis != nil {
            HStack(spacing: 8) {
                if m.loescht {
                    ProgressView().tint(stil.text)
                    Text("Löschen läuft …")
                } else if let h = m.hinweis {
                    Text(h)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundColor(stil.text)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(stil.fl).shadow(color: .black.opacity(0.25), radius: 12, y: 4))
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity).padding(.top, 62)
            .allowsHitTesting(false)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    /// Zurückgenommene Sendung oder eine Vorlage von der Seite: Text und Anhänge kommen ins Feld, Eigenes bleibt darunter stehen.
    private func auftragSenden() {
        guard let a = m.auftrag else { return }
        m.auftrag = nil
        guard a.text.utf16.count <= 20000, let kennung = m.beginnen(a.text, sprache: a.sprache, entwurf: GeteilterInhalt()) else { eingabe = a.text; return }
        gesendetUm = Date()
        Task { _ = await m.ausfuehren(kennung) }
    }
    // Zurückgegebene Dateien stehen vorne. Unfertige Uploads behalten ihren Platz dahinter.
    private func anhaengeZuruecknehmen(_ pfade: [String]) {
        let zurueck = Set(pfade.map { Data($0.utf8) })
        anhangEntwuerfe = pfade.map { AnhangEntwurf(pfad: $0) } + anhangEntwuerfe.filter { e in
            guard let p = e.pfad else { return true }
            return !zurueck.contains(Data(p.utf8))
        }
    }

    private func rueckgabeNehmen(_ r: SendeRueckgabe?) {
        guard let r else { return }
        eingabe = [r.text, eingabe].filter { !$0.isEmpty }.joined(separator: "\n")
        anhaengeZuruecknehmen(r.anhaenge)
        if r.sprache { ausSprache = true }
        links += r.geteilt.links.filter { !links.contains($0) }
        anhangInfos.merge(r.geteilt.infos) { _, neu in neu }
        if let grund = r.grund { if umgebung.neu { entwurfFehler = grund } else { m.melden(grund) } }
        m.rueckgabe = nil
    }

    // In zwei Teilen: An einem Stück braucht der Übersetzer zu lange.
    private var chatRahmen: some View {
        chatInhalt
        .transaction { t in
            if systemRuhe || stil.wenigBewegung {
                t.animation = nil
                t.disablesAnimations = true
            }
        }
        .disabled(m.loescht)
        .onChange(of: auswahl) { neu in
            guard !neu.isEmpty else { return }
            let liste = neu
            auswahl = []
            if umgebung.neu {
                auswahlAnhaengen(liste.map { AnhangEntwurf(quelle: $0) })
            } else {
                Task { for item in liste { await fotoHochladen(item) } }
            }
        }
        .onChange(of: mic.hoert) { aktiv in if !aktiv { diktatVergleich = nil } }
        .photosPicker(isPresented: $fotosAuf, selection: $auswahl, maxSelectionCount: max(1, freieAnhangplaetze),
                      selectionBehavior: umgebung.neu ? .ordered : .default, matching: .any(of: [.images, .videos]))
        .fileImporter(isPresented: $dateienAuf, allowedContentTypes: [.item], allowsMultipleSelection: true) { erg in
            guard case .success(let urls) = erg else { return }
            if umgebung.neu {
                guard hatAnhangplatz(urls.count) else { return }
                auswahlAnhaengen(urls.map { AnhangEntwurf(datei: $0) })
            } else {
                Task { for u in urls { await dateiHochladen(u) } }
            }
        }
        .fullScreenCover(isPresented: $kameraAuf) {
            KameraAnsicht { bild in
                kameraAuf = false
                if let bild {
                    if umgebung.neu { bildAnhaengen(bild) }
                    else if let d = bild.jpegData(compressionQuality: 0.85) {
                        Task { await hochladenDaten(d, name: "Foto " + ChatAnsicht.stempel() + ".jpg") }
                    }
                }
            }
            .ignoresSafeArea()
        }
    }

    // Xcode prüft diese Teile einzeln. Reihenfolge und gemeinsame
    // Identität des Chatrahmens bleiben bei allen Blattwechseln erhalten.
    private var chatMitVorschau: some View {
        chatRahmen
        // Im neuen Aussehen bleibt der Chat beim Zoomen in der Ansichtshierarchie.
        .overlay {
            if umgebung.neu, let v = vollbild {
                galerie(v).id(v.id)
            } else if umgebung.neu && !lokaleBilder.isEmpty {
                ZStack(alignment: .topTrailing) {
                    Color.black.ignoresSafeArea()
                    TabView(selection: $lokaleSeite) {
                        ForEach(lokaleBilder.indices, id: \.self) { i in
                            ZoomBild(url: nil, lokal: lokaleBilder[i], aktiv: i == lokaleSeite).tag(i)
                        }
                    }.tabViewStyle(.page)
                    Button { lokaleBilder = [] } label: {
                        Image(systemName: "xmark.circle.fill").font(.title).foregroundColor(.white).padding()
                    }.accessibilityLabel("Vorschau schließen")
                    aufnahmeImBild.frame(maxWidth: .infinity)
                }
            }
        }
        .fullScreenCover(item: Binding<VollbildAuswahl?>(
            get: { umgebung.neu ? nil : vollbild }, set: { if !umgebung.neu { vollbild = $0 } }
        )) { v in galerie(v) }
    }

    private var projektBlaetter: some View {
        Color.clear
            .sheet(isPresented: $checklisteAuf, onDismiss: punktOeffnen) {
                ChecklisteBlatt(modell: m, auswahlErlaubt: punktErlaubt, rueckweg: punktRueckweg) { wahl in
                    guard punktErlaubt, gewaehlterPunkt == nil,
                          menuePasst(wahl.stand), m.punktwahl(wahl.position - 1) == wahl else { return }
                    gewaehlterPunkt = wahl
                    checklisteAuf = false
                }.modifier(BlattGrund(stil: stil))
            }
            // Zwischen den beiden Blättern gibt es noch kein
            // ThreadUniversum, das den Wechsel beobachten könnte.
            .onChange(of: chatPhase) {
                if $0 != .active {
                    gewaehlterPunkt = nil
                    m.universumSchliessen()
                    schrittZiel = nil
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                gewaehlterPunkt = nil
                m.universumSchliessen()
                schrittZiel = nil
            }
            .sheet(item: universumBlatt, onDismiss: nachUniversum) { ziel in
                ThreadUniversum(m: m, ziel: ziel, ruhig: stil.wenigBewegung, punktZeigen: { seit, nr in
                    guard punktErlaubt, !checklisteAuf, punktRueckweg == nil, menuePasst(ziel.stand),
                          m.punktAntippen(ziel: ziel.id, seit: seit, position: nr) else { return }
                    punktRueckweg = ziel
                }) {
                    guard menuePasst(ziel.stand) else { return }
                    arbeitsSeite(["b": "kikonten"], stand: ziel.stand)
                }
            }
            .sheet(isPresented: $pruefverlaufAuf) { PruefverlaufBlatt(modell: m, stil: stil) }
            .sheet(isPresented: $schritteAuf, onDismiss: nachSchritten) {
                ThreadSchritteBlatt(modell: m, wechselErlaubt: punktErlaubt, zeigen: ausSchritten)
                    .modifier(BlattGrund(stil: stil))
            }
    }

    private var chatMitDialogen: some View {
        chatMitVorschau
        .confirmationDialog(verlustFrage, isPresented: $verlassen, titleVisibility: .visible) {
            Button(m.rueckweg.isEmpty ? "Trotzdem schließen" : "Verwerfen", role: .destructive) { weggehen() }
            Button("Weiter bearbeiten", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $sprachmodus) { SprachModus(m: m, stil: stil, schliessen: { sprachmodus = false }) }
        .sheet(item: $auswahlText) { e in TextAuswahl(text: e.text, schliessen: { auswahlText = nil }).modifier(BlattGrund(stil: stil)) }
        .sheet(item: $dateiDetails) { DateiDetailsBlatt(details: $0).modifier(BlattGrund(stil: stil)) }
        .sheet(item: $schrittAuswahl) { auswahl in
            ArbeitsschritteBlatt(modell: m, auswahl: auswahl).modifier(BlattGrund(stil: stil))
        }
        .background { projektBlaetter }
        .alert("Umbenennen", isPresented: $umbenennenAuf, presenting: nameZiel) { ziel in
            TextField("Name", text: $neuerName)
            Button("Sichern") {
                let t = neuerName
                Task { await chatAktion(.umbenennen(t), chat: ziel.id, von: ziel) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .confirmationDialog(m.imProjekt ? "Thread löschen?" : "Chat löschen?", isPresented: $loeschenFrage, titleVisibility: .visible, presenting: loeschZiel) { ziel in
            Button("Löschen", role: .destructive) {
                Task { await chatAktion(.loeschen, chat: ziel.id, von: ziel) }
            }
        }
    }

    var body: some View {
        chatMitDialogen
        .onAppear {
            m.start()
            guard !gestartet else { return }
            gestartet = true
            rueckgabeNehmen(m.rueckgabe)
            auftragSenden()
            switch start {
            case "sprache": DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { sprachmodus = true }
            case "foto": DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                if hatAnhangplatz() { fotosAuf = true }
            }
            case "kamera": DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                guard hatAnhangplatz() else { return }
                kameraAuf = UIImagePickerController.isSourceTypeAvailable(.camera)
                if !kameraAuf { fotosAuf = true }
            }
            default: if m.istNeu && !umgebung.neu { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { fokus = true } }
            }
        }
        // Am immer vorhandenen Rahmen: Im neuen Chat verschwindet der Verlauf zusammen mit der einzigen Sendeblase.
        .onChange(of: m.rueckgabe) { rueckgabeNehmen($0) }
        .onChange(of: vollbild?.id) { id in
            if umgebung.neu && id != nil { fokus = false }
        }
        .interactiveDismissDisabled(m.loescht || m.ungeklaert || !mic.fassungen.isEmpty || (umgebung.neu && entwurfAktiv))
        .onDisappear {
            fokusFolge &+= 1
            sprungFolge &+= 1
            m.stopp()
            gewaehlterPunkt = nil
            rueckwegVerwerfen()
            schrittZiel = nil
            // Verdeckt ist nicht verworfen: Das Gesagte kommt ins Feld. Schließt der Chat, beendet ChatController alles.
            // Nur die alte Ansicht bricht wie bisher ab, sonst ginge nach langem Druck ein ausstehender Versand noch hinaus.
            if !umgebung.neu { mic.abbrechen() }
            else if !(fotosAuf || dateienAuf || kameraAuf) { mic.stop() }
        }
    }

    private func galerie(_ v: VollbildAuswahl) -> some View {
        BildVollbild(auswahl: v, aktionen: aktionen, stil: stil, schliessen: { vollbild = nil })
            .overlay(alignment: .top) { aufnahmeImBild }
            .overlay(alignment: .top) { hinweisBlase }   // „Gesichert“ und Fehler stünden sonst unsichtbar hinter dem Bild
    }

    @ViewBuilder private var aufnahmeImBild: some View {
        if umgebung.neu && mic.hoert {
            HStack {
                verwerfenKnopf.foregroundColor(.white).background(.black.opacity(0.75), in: Capsule())
                Button { mic.stop(pruefen: true) } label: {
                    diktatTaste(Label(mic.prueft ? "Prüfe Diktat" : "Aufnahme stoppen", systemImage: mic.prueft ? "hourglass" : "stop.circle.fill"))
                        .foregroundColor(.white).background(.red, in: Capsule())
                }.disabled(mic.prueft)
            }.padding(.top, 48)
        }
    }

    private var verlustFrage: String {
        // Zurück im selben Projekt bleiben offene Nachrichten in ihrem Thread stehen, nur der Entwurf geht weg.
        !m.rueckweg.isEmpty ? "Entwurf verwerfen?" : m.schreibtMit ? "Deine Sprachnachricht wird noch mitgeschrieben. Beim Verlassen geht sie verloren." :
            m.ungeklaert ? "Eine Nachricht ist noch nicht bestätigt. Ihr Text geht beim Verlassen verloren." : "Entwurf verwerfen?"
    }

    /// Andere Seiten schließen den Chat: nicht, solange dort eine unbestätigte Nachricht steht.
    private func seiteOeffnen(_ z: [String: Any]) {
        guard !m.ungeklaert else { m.melden(m.schreibtMit ? ChatModell.mitschriftHinweis : m.offeneSendung ? "Bitte zuerst die offene Nachricht klären." : "In einem anderen Chat ist noch eine Nachricht offen."); return }
        umgebung.gehe(z)
    }

    private var wechselGesperrt: Bool {
        umgebung.neu && (m.sendet || entwurfAktiv) || mic.hoert || mic.prueft || !mic.fassungen.isEmpty
    }

    // MARK: Aktionen für die Karten
    private var aktionen: ChatAktionen {
        var a = ChatAktionen()
        a.oeffnen = umgebung.oeffnen
        a.teilen = umgebung.teilen
        a.web = umgebung.web
        a.chat = { ort in chatHier(ort) }
        let mid = m.id, imProjekt = m.imProjekt
        a.gehe = { z in
            guard !wechselGesperrt else {
                m.melden(m.schreibtMit ? ChatModell.mitschriftHinweis : mic.hoert || mic.prueft ? "Bitte zuerst das Diktat abschließen." : "Bitte zuerst den Entwurf abschließen.")
                return
            }
            var z = z; if z["b"] as? String == "hubai", !imProjekt { z["id"] = mid }; seiteOeffnen(z) }
        a.senden = { t, frage, abgelehnt in m.antworten(t, frage: frage, abgelehnt: abgelehnt) }
        a.fragen = { p in
            if !anhaenge.contains(where: { $0.utf8.elementsEqual(p.utf8) }) {
                guard hatAnhangplatz() else { return }
                anhangEntwuerfe.append(AnhangEntwurf(pfad: p))
            }
            fokus = true
        }
        a.vollbild = { l, i in vollbild = VollbildAuswahl(pfade: l, start: i) }
        a.melden = { t in m.melden(t) }
        return a
    }

    private static let kiNamen: [(String, String, String)] = [("auto", "Automatisch", "sparkles"), ("claude", "Claude", "asterisk"), ("chatgpt", "ChatGPT", "circle.hexagongrid"), ("gemini", "Gemini", "diamond")]
    private var kiName: String {
        if m.kiWechselt { return "Wechsel …" }
        if m.kiUnklar { return "KI wählen" }
        if !m.geladen { return "Lädt …" }
        return Self.kiNamen.first { $0.0 == m.ki }?.1 ?? "Automatisch"
    }

    private func menuePasst(_ stand: ChatStand, liste: Bool = false) -> Bool {
        !m.gesperrt && stand == m.menueStand && !verlassen && seitenleiste == liste
    }

    /// Die Live-Seite schließt den Chat. Die Karten-Navigation prüft auch
    /// Entwürfe, Diktat und unbestätigte Nachrichten unmittelbar vor dem Wechsel.
    private func arbeitsSeite(_ ziel: [String: Any], stand: ChatStand) {
        guard menuePasst(stand), !m.loescht, !m.laedtHoch, m.rueckgabe == nil,
              !schickenAuf, !sprachmodus, !fotosAuf, !dateienAuf, !kameraAuf, auswahl.isEmpty,
              !druck.aktiv, !mikroBeruehrt, !vorschlagSendet else { return }
        aktionen.gehe(ziel)
    }

    @discardableResult
    private func chatAktion(_ aktion: ChatAktion, chat: String, von stand: ChatStand, liste: Bool = false) async -> Bool {
        guard menuePasst(stand, liste: liste), liste || chat == stand.id else { return false }
        if case .loeschen = aktion, chat == stand.id,
           entwurfAktiv || m.offeneSendung || sprachmodus || fotosAuf || dateienAuf || kameraAuf ||
           !auswahl.isEmpty || druck.aktiv || mikroBeruehrt || vorschlagSendet {
            m.melden("Bitte schließe zuerst deine Eingabe ab.")
            return false
        }
        let ok = await m.chatAendern(aktion, chat: chat, von: stand)
        if ok, liste, case .loeschen = aktion, chat == stand.id { seitenleiste = false }
        return ok
    }

    // MARK: Kopf (Antonius 25.12., Vorbild Claude-App): runder Pfeil, Titel als Pille, rechts ein runder Knopf. Alles Übrige steht hinter dem Titel.
    private var kopfNeu: some View {
        HStack(spacing: 10) {
            GlasKnopf(symbol: "chevron.left", name: "Zurück", stil: stil) { zurueckTippen() }
            Menu { kopfMenue } label: { kopfPille }.frame(maxWidth: .infinity)
            if m.imProjekt {
                GlasKnopf(symbol: "checklist", name: "Threads", stil: stil, marken: m.team?.threads ?? Marken()) { leisteOeffnen(threads: true) }
                    .disabled(umzugGesperrt)
            } else {
                GlasKnopf(symbol: "square.and.pencil", name: "Neuer Chat", stil: stil) {
                    Vorleser.shared.stopp()
                    withAnimation(.easeOut(duration: 0.2)) { m.wechseln("neu") }
                    fokus = true
                }
                .disabled(umzugGesperrt)
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 10)
        .background { WeicherRand(farbe: stil.bg, oben: true).padding(.bottom, -14).ignoresSafeArea(edges: .top) }
    }

    /// Aus einem Thread zurück zum Koordinator, sonst aus dem Chat. Offene Nachrichten bleiben im Thread stehen.
    private func zurueckTippen() {
        guard mic.fassungen.isEmpty else { vergleichAuf = true; return }
        // Geteiltes zieht mit zurück, es gehört noch zu keinem Chat.
        if geteiltDabei, !m.rueckweg.isEmpty, !umzugGesperrt {
            Vorleser.shared.stopp()
            withAnimation(.easeOut(duration: 0.2)) { _ = m.zurueck() }
            return
        }
        if m.rueckweg.isEmpty ? entwurfAktiv || m.ungeklaert : entwurfAktiv { verlassen = true; return }
        guard !m.sendet || m.rueckweg.isEmpty else { m.melden("Eine Nachricht geht gerade hinaus."); return }
        weggehen()
    }
    private func weggehen() {
        mic.abbrechen()
        if m.rueckweg.isEmpty { umgebung.schliessen(); return }
        Vorleser.shared.stopp()
        entwurfVerwerfen()
        withAnimation(.easeOut(duration: 0.2)) { _ = m.zurueck() }
    }
    private func entwurfVerwerfen() {
        mic.vergleichBeenden()
        for laeuft in anhangLeser.values { laeuft.cancel() }
        eingabe = ""; anhangEntwuerfe = []; links = []; anhangInfos = [:]; entwurfFehler = nil; ausSprache = false
    }

    private var kopfName: String {
        if m.istNeu { return m.imProjekt ? "Neuer Thread" : "Neuer Chat" }
        return m.titel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Hubai" : m.titel
    }

    private var kopfPille: some View {
        let archiv = m.ort.koordinator && m.team?.archiv == true
        return HStack(spacing: m.zeichen == nil || m.istNeu ? 6 : 8) {
            if let z = m.zeichen, !m.istNeu { ZeichenBild.Feld(zeichen: z, hell: stil.hell) }
            Text(kopfName).font(.body.weight(.semibold)).foregroundColor(stil.text).lineLimit(schriftstufe.isAccessibilitySize ? 2 : 1)
            if archiv { Image(systemName: "archivebox").font(.footnote).foregroundColor(stil.leise) }
        }
        .multilineTextAlignment(.center)
        .padding(.leading, m.zeichen == nil || m.istNeu ? 18 : 6).padding(.trailing, 18)
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) {
            if let p = m.team?.prozent { DuennerBalken(prozent: p, stil: stil).frame(width: 56).padding(.bottom, 5) }
        }
        .glas(Capsule(), stil)
        .contentShape(Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text([kopfName, archiv ? "Archiv" : nil, m.team?.prozent.map { "\($0) Prozent" }].compactMap { $0 }.joined(separator: ", ")))
        .accessibilityHint("Öffnet das Menü")
        .accessibilityAddTraits(.isHeader)
    }

    /// Höchstens sechs Einträge, ein bis zwei Wörter, Löschen zuletzt.
    @ViewBuilder private var kopfMenue: some View {
        let stand = m.menueStand
        Section {
            if m.ort.koordinator {
                projektSeite("Notizen", "note.text", ["teil": "notizen"])
                projektSeite("Dateien", "folder", ["teil": "dateien"])
                if m.frischerStand(am: Date())?.bauStand.isEmpty == false {
                    Button {
                        guard menuePasst(stand), m.frischerStand(am: Date())?.bauStand.isEmpty == false else { return }
                        pruefverlaufAuf = true
                    } label: { Label("Prüfverlauf", systemImage: "list.clipboard") }
                }
                projektSeite("Einstellungen", "gearshape", ["teil": "threads", "einst": 1])
            } else if m.ort.tid != nil {
                threadMenue(stand)
            } else {
                Button { leisteOeffnen() } label: { Label("Alle Chats", systemImage: "bubble.left.and.bubble.right") }
                    .disabled(umzugGesperrt)
                if !m.istNeu { chatMenue(stand) }
            }
        } header: { // Ganzer Titel, falls er in der Pille abgeschnitten ist, und bei einem Thread sein Projekt
            let zeilen = [kopfName.count > 18 ? kopfName : nil, m.ort.tid != nil ? m.projekt?.name : nil].compactMap { $0 }
            if !zeilen.isEmpty { Text(verbatim: zeilen.joined(separator: " · ")) }
        }
        if m.geladen, !m.istNeu, !m.ort.koordinator, !(m.imProjekt && m.laeuft) {
            Section {
                Button(role: .destructive) {
                    guard menuePasst(stand) else { return }
                    loeschZiel = stand; loeschenFrage = true
                } label: { Label("Löschen", systemImage: "trash") }
            }
        }
    }

    @ViewBuilder private func chatMenue(_ stand: ChatStand) -> some View {
        let an = !m.angeheftet
        umbenennenKnopf(stand)
        Button { Task { await chatAktion(.anheften(an), chat: stand.id, von: stand) } } label: {
            Label(an ? "Anheften" : "Lösen", systemImage: an ? "pin" : "pin.slash")
        }
        Button {
            guard menuePasst(stand) else { return }
            umgebung.teilenText(m.alsText)
        } label: { Label("Teilen", systemImage: "square.and.arrow.up") }
    }

    private var punktErlaubt: Bool {
        chatPhase == .active && umgebung.neu && !wechselGesperrt && !geteiltDabei &&
            !m.laedtHoch && !sprachmodus && !m.loescht && !m.gesperrt
    }

    // Ein verspätetes nil nach dem bewussten Wechsel darf die vorgemerkte
    // Position nicht löschen oder ein anderes Universum schließen.
    private var universumBlatt: Binding<ChatModell.UniversumZiel?> {
        let modell = m
        let id = modell.universumZiel?.id
        return Binding(get: { modell.universumZiel }, set: { neu in
            if neu == nil, let id, modell.universumZiel?.id == id { modell.universumSchliessen() }
        })
    }

    private func rueckwegVerwerfen() {
        if let ziel = punktRueckweg { m.rueckkehrVerwerfen(ziel: ziel.id) }
        punktRueckweg = nil
    }

    private func nachUniversum() {
        guard let ziel = punktRueckweg, !checklisteAuf else { return }
        guard punktErlaubt, menuePasst(ziel.stand), !schritteAuf, !pruefverlaufAuf,
              m.rueckkehrOeffnen(ziel: ziel.id) else {
            rueckwegVerwerfen()
            return
        }
        checklisteAuf = true
    }

    // Erst anbieten, wenn das vorherige Blatt wirklich geschlossen ist.
    private func punktOeffnen() {
        rueckwegVerwerfen()
        guard let wahl = gewaehlterPunkt else { return }
        gewaehlterPunkt = nil
        guard punktErlaubt, menuePasst(wahl.stand), m.universumZiel == nil else { return }
        fokus = false
        m.imUniversumZeigen(wahl.stand, punkt: wahl)
        if m.universumZiel == nil { m.melden("Bitte wähle den Punkt in der aktuellen Checkliste erneut.") }
    }

    // Das Schritte-Blatt gibt nur den ursprünglichen Thread weiter.
    // Ob er noch arbeitet, bestätigt der nächste normale Chatabruf.
    private func ausSchritten(_ stand: ChatStand) {
        guard schritteAuf, schrittZiel == nil, punktErlaubt, menuePasst(stand),
              m.universumErlaubt(stand) else { return }
        schrittZiel = stand
        schritteAuf = false
    }

    private func nachSchritten() {
        guard let stand = schrittZiel else { return }
        schrittZiel = nil
        guard !schritteAuf, punktErlaubt, menuePasst(stand), m.universumErlaubt(stand) else { return }
        fokus = false
        m.imUniversumZeigen(stand)
    }

    @ViewBuilder private func threadMenue(_ stand: ChatStand) -> some View {
        if umgebung.neu, m.geladen, m.team?.archiv == false, m.projekt?.id == m.ort.pid {
            Button {
                guard menuePasst(stand), !wechselGesperrt, !geteiltDabei else { return }
                fokus = false
                m.imUniversumZeigen(stand)
            } label: { Label("Universum", systemImage: "sparkles") }
            .accessibilityHint("Projekt und Thread für diese Ansicht im Universum zeigen")
            .disabled(wechselGesperrt || geteiltDabei || m.fehler != nil)
        }
        if let team = m.team, !team.punkte.isEmpty {
            Button { rueckwegVerwerfen(); checklisteAuf = true } label: { Label("Checkliste", systemImage: "checklist") }
        }
        if m.laeuft {
            Button { schritteAuf = true } label: { Label("Schritte", systemImage: "list.bullet") }
        }
        if m.team?.fest != true { umbenennenKnopf(stand) }
        if !m.laeuft, let team = m.team {
            let fertig = team.stand == "fertig"
            Button { Task { await m.fertigSetzen(!fertig, von: stand) } } label: {
                Label(fertig ? "Öffnen" : "Fertig", systemImage: fertig ? "arrow.uturn.backward" : "checkmark.circle")
            }
        }
    }

    private func umbenennenKnopf(_ stand: ChatStand) -> some View {
        Button {
            guard menuePasst(stand) else { return }
            neuerName = m.titel; nameZiel = stand; umbenennenAuf = true
        } label: { Label("Umbenennen", systemImage: "pencil") }
    }

    @ViewBuilder private func kiAuswahl(_ stand: ChatStand) -> some View {
        ForEach(Self.kiNamen, id: \.0) { k in
            Button { Task { guard menuePasst(stand) else { return }; await m.kiSetzen(k.0) } } label: { Label(k.1, systemImage: m.geladen && !m.kiWechselt && !m.kiUnklar && m.ki == k.0 ? "checkmark" : k.2) }
                .disabled(!m.geladen || m.kiWechselt || m.sendet)
        }
    }

    /// Welche KI antwortet. Steht in der Eingabe, sobald er tippt.
    private var kiKnopf: some View {
        Menu { kiAuswahl(m.menueStand) } label: {
            HStack(spacing: 6) {
                if m.kiUnklar { Circle().fill(stil.marke(.frage).flaeche).frame(width: 8, height: 8) }
                Text(m.kiWechselt ? "Wechselt …" : m.kiUnklar ? "KI wählen" : m.ki == "auto" ? "Auto" : kiName).font(.subheadline.weight(.medium)).foregroundColor(stil.text).lineLimit(1)
            }
                .padding(.horizontal, 14).frame(minHeight: 36)
                .background(Capsule().fill(stil.fl2))
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("KI: \(kiName)")
    }

    private func projektSeite(_ name: String, _ symbol: String, _ ziel: [String: Any]) -> some View {
        Button {
            guard let pid = m.ort.pid else { return }
            aktionen.gehe(ziel.merging(["b": "projekte", "pid": pid]) { alt, _ in alt })
        } label: { Label(name, systemImage: symbol) }
    }

    /// Kopf im alten Aussehen (H2): Chats, Titel mit KI-Wahl, neuer Chat
    private var kopfAlt: some View {
        let stand = m.menueStand
        let an = !m.angeheftet
        return HStack(spacing: 10) {
            rundKnopf("line.3.horizontal", "Alle Chats") { leisteOeffnen() }
                .disabled(wechselGesperrt)
            Spacer(minLength: 0)
            Menu {
                Section("KI") { kiAuswahl(stand) }
                if !m.istNeu {
                    Section {
                        umbenennenKnopf(stand)
                        Button { Task { await chatAktion(.anheften(an), chat: stand.id, von: stand) } } label: {
                            Label(an ? "Anheften" : "Nicht mehr anheften", systemImage: an ? "pin" : "pin.slash")
                        }
                        Button {
                            guard menuePasst(stand) else { return }
                            umgebung.teilenText(m.alsText)
                        } label: { Label("Chat teilen", systemImage: "square.and.arrow.up") }
                        Button(role: .destructive) {
                            guard menuePasst(stand) else { return }
                            loeschZiel = stand; loeschenFrage = true
                        } label: { Label("Löschen", systemImage: "trash") }
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    if let projekt = m.projekt {
                        ProjektIcon(info: projekt)
                    } else {
                        Circle().fill(LinearGradient(colors: [Color(red: 0.3, green: 0.55, blue: 1), Color(red: 0.72, green: 0.58, blue: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 16, height: 16)
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(m.projekt?.name ?? (m.istNeu || m.titel.isEmpty ? "Hubai" : m.titel)).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(1)
                        Text(kiName).font(.caption2).foregroundColor(stil.leise)
                    }
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundColor(stil.leise)
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(stil.fl))
                .overlay(Capsule().stroke(stil.rand, lineWidth: 0.5))
                .frame(maxWidth: 240)
            }
            Spacer(minLength: 0)
            rundKnopf("square.and.pencil", "Neuer Chat") { Vorleser.shared.stopp(); withAnimation(.easeOut(duration: 0.2)) { m.wechseln("neu") }; fokus = true }
                .disabled(wechselGesperrt)
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background { stil.bg.ignoresSafeArea(edges: .top) }
    }

    private func rundKnopf(_ s: String, _ name: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: s).font(.system(size: 16, weight: .semibold)).foregroundColor(stil.text)
                .frame(width: 44, height: 44)
                .background(Circle().fill(stil.fl))
                .overlay(Circle().stroke(stil.rand, lineWidth: 0.5))
        }
        .accessibilityLabel(name)
    }

    // MARK: Neuer Chat
    private var gruss: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 5 ? "Gute Nacht" : h < 11 ? "Guten Morgen" : h < 14 ? "Mahlzeit" : h < 18 ? "Hallo" : "Guten Abend"
    }
    private var vorschlagKarten: [(String, String)] {
        let h = Calendar.current.component(.hour, from: Date())
        if h >= 5 && h < 11 { return [("Was steht heute an?", "Termine und Aufgaben"), ("Wie wird das Wetter?", "Heute in Berlin"), ("Licht an", "Wohnzimmer und Küche"), ("Kontostand", "Sparkasse und Depot")] }
        if h >= 18 || h < 5 { return [("Was steht morgen an?", "Termine und Aufgaben"), ("Alles aus", "Licht aus, Heizung runter"), ("Ausgaben diesen Monat", "Nach Bereichen"), ("Sauger starten", "Ganze Wohnung")] }
        return [("Was steht heute an?", "Termine und Aufgaben"), ("Licht aus", "Alle Lampen zu Hause"), ("Kontostand", "Sparkasse und Depot"), ("Brief ablegen", "Foto machen, Hubai sortiert")]
    }

    private var klassischeKarten: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
            ForEach(vorschlagKarten, id: \.0) { v in
                Button {
                    if v.0 == "Brief ablegen" { kameraAuf = UIImagePickerController.isSourceTypeAvailable(.camera); if !kameraAuf { fotosAuf = true }; return }
                    Task { _ = await m.senden(v.0) }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.0).font(.subheadline.weight(.semibold)).foregroundColor(stil.text)
                        Text(v.1).font(.footnote).foregroundColor(stil.leise)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(stil.fl))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var leerAnsicht: some View {
        if geteiltDabei {
            Text("Was soll ich damit tun?").font(.title2.weight(.bold)).foregroundColor(stil.text).multilineTextAlignment(.center)
                .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture { fokus = false }
        } else { begruessung }
    }
    private var begruessung: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            if umgebung.neu && !m.imProjekt {
                Button { universumStart = true } label: { Label("Universum", systemImage: "sparkles").frame(minHeight: 44) }
            }
            HubaiKugel(groesse: umgebung.neu ? 90 : 72, zustand: .ruhe, ruhig: umgebung.neu, wenigBewegung: stil.wenigBewegung)
                .accessibilityHidden(umgebung.neu)
                .padding(.bottom, 18)
            if umgebung.neu {
                Text("Was soll ich für dich tun?").font(.title2.weight(.bold)).foregroundColor(stil.text).multilineTextAlignment(.center)
                    .auftritt(0, ruhig: stil.wenigBewegung)
                Spacer(minLength: 20)
                // Im Projekt beginnt hier ein Thread. Dort helfen die letzten Chats nicht weiter.
                if !m.imProjekt { LetzteChats(stil: stil, oeffnen: { m.wechseln($0, titel: $1) }, alle: { leisteOeffnen() }).disabled(wechselGesperrt) }
            } else {
                Text("\(gruss), Antonius").font(.system(size: 28, weight: .bold)).foregroundColor(stil.text).multilineTextAlignment(.center)
                Text("Was soll ich für dich tun?").font(.body).foregroundColor(stil.leise).padding(.top, 4)
                Spacer(minLength: 20)
                klassischeKarten
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { fokus = false }
    }

    private var letzteFrage: ChatNachricht? {
        guard umgebung.neu, m.geladen, !m.sendet, !m.laeuft, m.fehler == nil,
              let n = m.zuletzt, n.wer == "claude", !n.gestoppt,
              !m.istNeu, !m.id.isEmpty, !n.id.isEmpty else { return nil }
        return n
    }

    @ViewBuilder private func fragenLeiste(_ leser: ScrollViewProxy) -> some View {
        if let n = letzteFrage {
            let titel = FragenSprung.titel(n.text)
            if !titel.isEmpty {
                let chat = m.id
                let sammler = FragenSammler.fuer(FragenGruppe(chat: chat, nachricht: n.id))
                FragenLeiste(titel: titel, stil: stil, sammler: sammler) { nr in
                    guard m.id == chat, letzteFrage == n else { return }
                    fokusFolge &+= 1
                    sprungFolge &+= 1
                    let stand = sprungFolge
                    // Erst die Zeile im LazyVStack laden, dann die einzelne Karte ansteuern.
                    leser.scrollTo(n.id, anchor: .top)
                    DispatchQueue.main.async {
                        guard sprungFolge == stand, m.id == chat, letzteFrage == n,
                              sammler.antworten[nr] == nil else { return }
                        leser.scrollTo(FrageZiel(nachricht: n.id, nr: nr), anchor: .top)
                    }
                }
                .id([chat, n.id])
            }
        }
    }

    @ViewBuilder private var projektArbeit: some View {
        // Solange die eigene Arbeitszeile da ist, gehören die Threadziele dorthin.
        if m.ort.koordinator, let team = m.team, !team.aktiveThreads.isEmpty,
           !umgebung.neu || !m.laeuft || projektHinweis != nil {
            TimelineView(.periodic(from: .now, by: 1)) { zeit in
                if let stand = m.frischerStand(am: zeit.date), let erster = stand.aktiveThreads.first {
                    threadArbeit(stand.aktiveThreads, erster: erster)
                        .padding(.horizontal, 14)
                        .padding(.bottom, umgebung.neu ? -4 : 0) // Vier Punkte Luft zur Eingabe, volle Tippfläche.
                }
            }
        }
    }

    private func threadArbeit(_ liste: [ThreadZeile], erster: ThreadZeile) -> some View {
        let titel = liste.count == 1 ? (erster.titel.isEmpty ? "Thread aktiv" : erster.titel) : "\(liste.count) Threads aktiv"
        let stand = m.menueStand
        return Group {
            if liste.count == 1 {
                Button {
                    guard menuePasst(stand), liste == m.laufendeThreads(am: Date()) else { return }
                    threadsOeffnen(liste, in: "ende")
                } label: { arbeitsTitel(titel) }
                .accessibilityLabel("Aktiver Thread: " + titel)
                .accessibilityHint("Aktiven Thread öffnen")
            } else {
                Menu {
                    ForEach(liste) { t in
                        Button {
                            guard menuePasst(stand), !umzugGesperrt, m.laufendeThreads(am: Date()).contains(t) else { return }
                            threadsOeffnen([t], in: "ende")
                        } label: { Text(verbatim: t.titel.isEmpty ? "Thread" : t.titel) }
                    }
                } label: { arbeitsTitel(titel) }
                .accessibilityLabel(titel)
                .accessibilityHint("Thread auswählen")
            }
        }
        .buttonStyle(.plain).disabled(umzugGesperrt)
    }

    private func arbeitsTitel(_ titel: String) -> some View {
        HStack(spacing: 8) {
            Arbeitspunkte(farbe: akzent, wenigBewegung: stil.wenigBewegung)
            Text(titel).font(.subheadline.weight(.medium)).lineLimit(1)
            Image(systemName: "chevron.right").font(.caption).foregroundColor(stil.leise)
        }
        .foregroundColor(stil.text).padding(.horizontal, 14).frame(minHeight: 44)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(stil.rand, lineWidth: 0.5))
    }

    /// Einer geht direkt auf, bei mehreren erscheint die Threadliste.
    private func threadsOeffnen(_ l: [ThreadZeile], in karte: String) {
        guard let pid = m.ort.pid else { return }
        if l.count == 1, let t = l.first { chatHier("projekt:" + pid + "/" + t.id, titel: t.titel, stelle: karte) }
        else if !umzugGesperrt { leisteOeffnen(threads: true) }
    }

    /// Ein anderer Chat, auf den dieser zeigt, geht in derselben Ansicht auf. Der Pfeil führt wieder hierher.
    private func chatHier(_ id: String, titel: String = "", stelle: String? = nil) {
        guard !umzugGesperrt else {
            m.melden(m.schreibtMit ? ChatModell.mitschriftHinweis : mic.hoert || mic.prueft ? "Bitte zuerst das Diktat abschließen." : "Bitte zuerst den Entwurf abschließen.")
            return
        }
        Vorleser.shared.stopp()
        withAnimation(.easeOut(duration: 0.2)) { m.hinein(id, titel: titel, stelle: stelle) }
    }

    // MARK: Verlauf
    private var verlauf: some View {
        ScrollViewReader { leser in
            verlaufListe(leser).modifier(MedienVerlauf(stil: stil) { zumMedium(leser) })
                .onChange(of: m.nachrichten) { ChatMedien.shared.nachgeladen($0) }
                .onReceive(ChatMedien.shared.gewachsen) { _ in if amEnde { DispatchQueue.main.async { leser.scrollTo("ende", anchor: .bottom) } } }
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        if umgebung.neu, m.ort.koordinator, !m.hauptchat.bereiche.isEmpty { BereichsLeiste(bereiche: m.hauptchat.bereiche, stil: stil) { bereichAuf = $0 } }
                        fragenLeiste(leser)
                    }
                }
                .sheet(item: $bereichAuf) { auf in
                    // Solange das Blatt offen ist, zeigt es den neuesten Stand.
                    BereichBlatt(bereich: m.hauptchat.bereiche.first { $0.id == auf.id } ?? auf, stil: stil) { ziel in zumFaden(ziel, leser) }
                }
                // Gibt es den Bereich nicht mehr oder ist er privat geworden, bleiben seine Namen nicht stehen.
                .onChange(of: m.hauptchat.bereiche) { da in if let auf = bereichAuf, !da.contains(where: { $0.id == auf.id }) { bereichAuf = nil } }
        }
    }

    private var offeneKarte: String? { m.freigaben.last(where: \.wartet)?.id }

    /// Eine neue Ja-Karte zeigt zuerst ihren Anfang: Bei langen Angaben stünde sonst nur das „Ja“ auf dem Schirm.
    private func zurKarte(_ id: String?, _ leser: ScrollViewProxy) {
        guard let id, amEnde else { return }
        zurStelle(id, leser, .top)
    }
    private func zurStelle(_ id: String, _ leser: ScrollViewProxy, _ anker: UnitPoint) {
        // Noch geplante Sprünge ans Ende verwerfen
        fokusFolge &+= 1
        sprungFolge &+= 1
        let stand = sprungFolge
        DispatchQueue.main.async { if sprungFolge == stand { leser.scrollTo(id, anchor: anker) } }
    }

    /// Vom kleinen Player zurück zur Karte: erst die Zeile laden, dann genau hin
    private func zumMedium(_ leser: ScrollViewProxy) {
        let ort = ChatMedien.shared.ort
        guard !m.gesperrt, let n = ort.ziel(in: m.nachrichten) else { return }
        let chat = m.menueStand
        fokusFolge &+= 1
        sprungFolge &+= 1
        let stand = sprungFolge
        leser.scrollTo(n.id, anchor: .top)
        DispatchQueue.main.async {
            guard sprungFolge == stand, !m.gesperrt, m.menueStand == chat,
                  ChatMedien.shared.ort == ort, ort.ziel(in: m.nachrichten)?.id == n.id,
                  ChatMedien.shared.ort.ziel(in: m.nachrichten)?.id == n.id else { return }
            leser.scrollTo(MedienOrt(nachricht: n.id, pfad: ort.pfad), anchor: .center)
        }
    }

    private var mitschriftText: String? { m.schreibtMit ? m.nachrichten.last?.text : nil }

    private func verlaufListe(_ leser: ScrollViewProxy) -> some View {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: umgebung.neu ? 12 : 18) {
                    if !m.geladen && m.nachrichten.isEmpty && m.fehler == nil {
                        HStack(spacing: 10) { ProgressView(); Text("Chat wird geladen …").font(.subheadline).foregroundColor(stil.leise) }
                            .frame(maxWidth: .infinity).padding(.top, 40).transition(.opacity)
                    }
                    if m.aeltere {
                        // Lädt von selbst nach, sobald er beim Lesen oben ankommt. Ein Tipp geht auch, etwa mit VoiceOver oder nach dem Tipp auf die Uhr.
                        Button { aeltereHolen(leser) } label: {
                            Group {
                                if #available(iOS 18.0, *) { ProgressView() } else { Text("Ältere laden").font(.subheadline).foregroundColor(stil.leise) }
                            }
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityLabel("Ältere Nachrichten laden")
                        .onAppear { obenSichtbar = true; if m.gegriffen { aeltereHolen(leser) } }
                        .onDisappear { obenSichtbar = false }
                        .onChange(of: griff) { _ in if obenSichtbar { aeltereHolen(leser) } }
                    }
                    let live: [LivePlatz] = umgebung.neu ? LivePlatz.alle(m.nachrichten, laeuft: m.laeuft, schirm: m.schirm, lauf: m.laufId, start: m.laufStart) : []
                    ForEach(Array(m.nachrichten.enumerated()), id: \.element.id) { i, n in
                        ForEach(live.filter { $0.nachricht == n.id }) { p in liveStelle(p, live, leser) }
                        nachricht(n, i).id(n.id).environment(\.medienBeitrag, n)
                        if umgebung.neu, m.ort.koordinator { fortschrittKarten(bei: n.id) }
                    }
                    if umgebung.neu, m.ort.koordinator { fortschrittKarten(bei: nil) }
                    ForEach(live.filter { $0.nachricht == nil }) { p in liveStelle(p, live, leser) }
                    ForEach(m.freigaben.filter(\.zeigen)) { f in freigabeKarte(f).id(f.id) }
                    if let n = m.ohneReaktion, !m.freigaben.contains(where: \.zeigen) {
                        VStack(alignment: .trailing, spacing: 6) { nochmalKnopf(n, "Nochmal senden") }.frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if m.laeuft || (m.sendet && !m.schreibtMit) {
                        liveTeil.id(m.laufId).id(m.laufStart).id("denkt").transition(umgebung.neu ? .identity : .opacity)
                    }
                    if let f = m.fehler {
                        Label(f, systemImage: "wifi.exclamationmark").font(.footnote)
                            .foregroundColor(f == ChatModell.funklochText ? stil.leise : .red).padding(.top, 4)
                    }
                    if !m.dran.isEmpty { DranZeilen(threads: m.dran, stil: stil) { t in threadsOeffnen(t.map { [$0] } ?? [], in: "ende") } }
                    Color.clear.frame(height: 6).id("ende")
                        .onAppear { amEnde = true }
                        .onDisappear { amEnde = false }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, umgebung.neu ? 10 : 0)
            }
            .modifier(LeseBewegung(neu: umgebung.neu) {
                // Nur bereits geplante Sprünge verwerfen. Der Endmarker bleibt maßgeblich.
                if m.geladen { m.gegriffen = true } // Ziehen beim Laden zählt nicht: Da ist der Anfang nur kurz zu sehen.
                griff &+= 1
                fokusFolge &+= 1
                sprungFolge &+= 1
            })
            .refreshable { if !aelteresVonSelbst { await m.laden() } } // Oben lädt schon Älteres nach, ein zweiter Abruf verwürfe es.
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottomTrailing) {
                ZStack {
                    if !amEnde {
                        Button { withAnimation(.easeOut(duration: 0.3)) { leser.scrollTo("ende", anchor: .bottom) } } label: {
                            Image(systemName: "arrow.down").font(.system(size: 15, weight: .bold)).foregroundColor(stil.text)
                                .frame(width: 38, height: 38).background(Circle().fill(stil.fl)).overlay(Circle().stroke(stil.rand, lineWidth: 0.5))
                                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                                .frame(width: umgebung.neu ? 44 : 38, height: umgebung.neu ? 44 : 38)
                                .contentShape(Rectangle())
                        }
                        .modifier(NeuerDruck(neu: umgebung.neu, ruhig: stil.wenigBewegung))
                        .modifier(PfeilBeschriftung(neu: umgebung.neu))
                        .padding(.trailing, umgebung.neu ? 13 : 16).padding(.bottom, umgebung.neu ? 7 : 10)
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .modifier(WeicherWechsel(neu: umgebung.neu, animation: stil.wenigBewegung || systemRuhe ? nil : Bewegung.blende, wert: amEnde))
            }
            .onAppear {
                guard !ChatMedien.shared.vollbild else { return }   // zurück aus dem Video: Die Lesestelle bleibt
                letzteAnzahl = m.nachrichten.count
                let id = m.id
                let stand = sprungFolge
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    if m.id == id && sprungFolge == stand { leser.scrollTo("ende", anchor: .bottom) }
                }
            }
            // Neues Aussehen: nur am Ende (oder bei erster Ladung / eigener Nachricht) mitfahren; weiter oben bleibt die Lesestelle.
            .onChange(of: m.nachrichten.count) { n in
                let vorher = letzteAnzahl
                letzteAnzahl = n
                if n > 0, let stelle = m.sprungNach {
                    m.sprungNach = nil
                    if m.nachrichten.contains(where: { $0.id == stelle }) { return zurStelle(stelle, leser, .center) }
                    if let f = m.fortschritte.first(where: { "fortschritt-" + $0.id == stelle }) { return zumFortschritt(f, leser) }
                }
                if VerlaufFolgen.folgt(neu: umgebung.neu, amEnde: amEnde, vorher: vorher, jetzt: n, letzteId: m.nachrichten.last?.id, letzteWer: m.nachrichten.last?.wer, sendet: m.sendet) {
                    withAnimation(umgebung.neu ? nil : .easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) }
                }
            }
            .onChange(of: m.laeuft) { _ in
                if VerlaufFolgen.folgt(neu: umgebung.neu, amEnde: amEnde) { withAnimation(umgebung.neu ? nil : .easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } }
            }
            .onChange(of: m.fortschritte) { _ in if amEnde { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.dran) { _ in if amEnde { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.schirm) { _ in if amEnde { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: offeneKarte) { id in zurKarte(id, leser) }
            .onChange(of: m.freigabeFehler) { _ in if amEnde { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.erneutGrund) { _ in if amEnde { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.schritte.count) { _ in if amEnde { withAnimation(umgebung.neu ? nil : .easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } } }
            .onChange(of: m.entwurf.count / 40) { _ in if amEnde { withAnimation(umgebung.neu ? nil : .easeOut(duration: 0.2)) { leser.scrollTo("ende", anchor: .bottom) } } }
            .onChange(of: m.sendet) { an in if an { withAnimation(umgebung.neu ? nil : .easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } } }
            // Die eigene Blase wächst beim Mitschreiben, danach folgt darunter der Sendestatus.
            .onChange(of: mitschriftText) { _ in if amEnde { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: fokus) { an in
                // Vor dem Einblenden entscheiden, da die Tastatur den Endmarker verschieben kann.
                fokusFolge &+= 1
                let neu = umgebung.neu
                guard an, VerlaufFolgen.folgt(neu: neu, amEnde: amEnde) else { return }
                let folge = fokusFolge
                let id = m.id
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if m.id == id {
                        guard !neu || (fokus && fokusFolge == folge) else { return }
                        withAnimation { leser.scrollTo("ende", anchor: .bottom) }
                    }
                }
            }
            .onChange(of: m.id) { neueId in
                schrittAuswahl = nil
                bereichAuf = nil
                if !m.ersteKarteBleibt(ChatMedien.shared.ort.ursprung, in: neueId) {
                    ChatMedien.shared.schliessen()
                }
                angetippt = nil
                fokusFolge &+= 1
                sprungFolge &+= 1
                let stand = sprungFolge
                letzteAnzahl = m.nachrichten.count   // beim Wechsel leer (0) → Ladung gilt als erste
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if m.id == neueId && sprungFolge == stand { leser.scrollTo("ende", anchor: .bottom) }
                }
            }
    }

    private var aelteresVonSelbst: Bool { if #available(iOS 18.0, *) { return umgebung.neu && m.aeltere } else { return false } }

    /// Je Griff in den Verlauf höchstens ein Stück. Beim Öffnen ist der Anfang nur kurz zu sehen, dann lädt nichts nach.
    private func aeltereHolen(_ leser: ScrollViewProxy) {
        m.gegriffen = false
        Task {
            guard let oben = await m.aeltereLaden() else { return }
            leser.scrollTo(oben, anchor: .top) // was er gerade las, bleibt stehen
        }
    }

    private enum ProjektHinweis { case verdeckt, platz, senden, wartet, laden }

    /// Nur eine bestätigte Tätigkeit bekommt die gemeinsame Arbeitszeile.
    private var projektHinweis: ProjektHinweis? {
        guard m.imProjekt else { return nil }
        if m.fehler != nil || m.abrufWartet { return .verdeckt }
        if m.wartetAufPlatz { return .platz }
        if m.wartetAufEigenesJa { return offeneKarte == nil ? .wartet : .verdeckt }
        if !m.laeuft { return .senden }
        if !m.schritte.contains(where: \.arbeitet) { return .laden }
        return nil
    }

    private var projektZiele: LiveSchritte.ProjektZiele? {
        guard umgebung.neu, m.imProjekt, projektHinweis == nil else { return nil }
        let stand = m.menueStand, start = m.laufStart
        return LiveSchritte.ProjektZiele(aktiv: { m.laufendeThreads(am: $0) }, oeffnen: { t in
            guard menuePasst(stand), m.laufStart == start, projektHinweis == nil,
                  m.laufendeThreads(am: Date()).contains(t) else { return }
            threadsOeffnen([t], in: "ende")
        }, alle: {
            guard m.laufStart == start, projektHinweis == nil else { return }
            arbeitsSeite(["b": "live", "teil": "jetzt"], stand: stand)
        })
    }

    /// Während Hubai arbeitet: Schritte, dann die Antwort Wort für Wort (H5)
    /// Antonius 13.12.: „immer mitangezeigt, wenn was lädt oder gemacht wird … wie bei der Claude-App“
    @ViewBuilder private var liveTeil: some View {
        VStack(alignment: .leading, spacing: 10) {
            let schritte = LiveSchritte(schritte: m.schritte, akzent: akzent, start: m.laufStart, kompakt: !m.entwurf.isEmpty, sendet: m.sendet && !m.laeuft, ruhig: umgebung.neu, wenigBewegung: stil.wenigBewegung, projektChat: m.imProjekt ? m.id : nil, ziele: projektZiele, pause: m.arbeitsPause)
            if let projektHinweis {
                switch projektHinweis {
                case .verdeckt: EmptyView()
                case .platz: Label("Wartet auf einen freien Platz", systemImage: "clock").font(.footnote).foregroundColor(stil.leise)
                case .senden: Text("Wird gesendet").font(.footnote).foregroundColor(stil.leise)
                case .wartet: Label("Wartet", systemImage: "clock").font(.footnote).foregroundColor(stil.leise)
                case .laden: Text("Warte auf den aktuellen Stand").font(.footnote).foregroundColor(stil.leise)
                }
            } else if umgebung.neu {
                schritte.antwortBlase(stil, schmal: true)
                // nur Leerraum (Leerzeichen, Zeilenumbrüche, CRLF) → keine leere Blase, aber auch nicht der alte Zweig
                if !m.entwurf.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    AntwortInhalt(text: m.entwurf, stil: stil, aktionen: aktionen, live: true).antwortBlase(stil)
                        .auftritt(aktiv: m.istFrisch(ChatModell.liveKennung), ruhig: stil.wenigBewegung, anker: .bottomLeading) { m.gesehen(ChatModell.liveKennung) }
                }
            } else {
                schritte
                if !m.entwurf.isEmpty { LiveAntwort(text: m.entwurf, stil: stil, aktionen: aktionen) }
            }
        }
    }

    /// PC oder Home-Server live. Je Gerät läuft nur ein Bild, und zwar an der neuesten Stelle im Chat.
    private func liveStelle(_ p: LivePlatz, _ alle: [LivePlatz], _ leser: ScrollViewProxy) -> some View {
        LiveStelle(platz: p, neueste: alle.last(where: { $0.geraet == p.geraet }) == p, stil: stil, aktionen: aktionen,
                   aufgabeStoppen: { Task { await m.stoppen() } },
                   neueHoehe: { if amEnde { leser.scrollTo("ende", anchor: .bottom) } })
    }

    /// Womit er eine Frage beantwortet hat. Fragen der Threads beim Koordinator bleiben offen, bis hubai sie schließt,
    /// auch wenn er dazwischen anderes schreibt. Seine Antwort darauf beantwortet umgekehrt keine Frage des Koordinators.
    private func naechsteDu(_ i: Int) -> String? {
        guard i + 1 < m.nachrichten.count, m.nachrichten[i].faden != "offen" else { return nil }
        return m.nachrichten[(i + 1)...].first { $0.wer == "du" && $0.faden == nil }?.text
    }

    @ViewBuilder private func nachricht(_ n: ChatNachricht, _ i: Int) -> some View {
        if n.wer == "du" {
            duBlase(n).auftritt(aktiv: istFrisch(n), ruhig: stil.wenigBewegung, anker: .bottomTrailing) { m.gesehen(n.id) }
        }
        else if n.wer == "system" {
            Text(ChatParser.inline(n.text)).font(.footnote).foregroundColor(stil.leise).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        } else if n.wer == "threads" {
            // Wer eine Fortschrittskarte hat, steht nicht noch einmal in der Zeile darüber.
            let ohne = umgebung.neu ? n.threads.filter { t in !m.fortschritte.contains { $0.faden.pid == nil && $0.faden.id == t.id } } : n.threads
            if !ohne.isEmpty { ThreadBogen(threads: ohne, stil: stil) { threadsOeffnen(ohne, in: n.id) } }
        } else if n.wer == "fehler" {
            fehlerKarte(n, dran: n.id == m.letzteNachricht?.id && !m.laeuft)
        } else {
            hubaiAntwort(n, i).auftritt(aktiv: istFrisch(n), ruhig: stil.wenigBewegung, anker: .bottomLeading) { m.gesehen(n.id) }
        }
    }

    /// Was von der Antwort schon dastand, bleibt über der Meldung stehen.
    private func fehlerKarte(_ n: ChatNachricht, dran: Bool) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let t = n.teil {
                VStack(alignment: .leading, spacing: 6) {
                    AntwortInhalt(text: t, stil: stil, aktionen: aktionen, nachrichtID: n.id)
                    Text("So weit kam die Antwort").font(.caption).foregroundColor(stil.leise)
                }
                .antwortBlase(stil)
            }
            if let karte = n.abo {
                KiPauseKarte(text: n.text, karte: karte, dran: dran, sendet: m.sendet, stil: stil, akzent: akzent, meldung: m.erneutGrund[n.id],
                             namen: { k in Self.kiNamen.first { $0.0 == k }?.1 ?? k },
                             anmelden: { aktionen.gehe(["b": "kikonten"]) }) { k, bleiben in Task { await m.erneut(n, mit: k, bleiben: bleiben) } }
                    .id(karte.id)
            } else {
                Label(ChatText.ohneFirma(n.text), systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundColor(.red)
                // Im Projekt lässt sich nur wiederholen, was hubai dafür aufgehoben hat.
                if dran, !m.imProjekt || n.startFehler { nochmalKnopf(n, n.startFehler ? "KI erneut starten" : "Nochmal versuchen") }
            }
        }
    }

    @ViewBuilder private func nochmalKnopf(_ n: ChatNachricht, _ titel: String) -> some View {
        Button { Task { await m.erneut(n) } } label: { Label(titel, systemImage: "arrow.clockwise").font(.subheadline.weight(.semibold)).frame(minHeight: 30) }
            .buttonStyle(.bordered).tint(akzent).disabled(m.sendet)
        if let grund = m.erneutGrund[n.id] { Text(grund).font(.footnote).foregroundColor(.red) }
    }

    private func istFrisch(_ n: ChatNachricht) -> Bool { umgebung.neu && m.istFrisch(n.id) }

    private func duBlase(_ n: ChatNachricht) -> some View {
        let akzent = umgebung.neu ? stil.blase : stil.sendefarbe
        let schriftfarbe = umgebung.neu ? stil.text : Color.white
        let zart = umgebung.neu ? stil.leise : Color.white.opacity(0.85)
        let chat = m.id
        let inhalt = n.anhaenge.isEmpty ? ChatText.eigeneNachricht(n.text) : (n.text, [String]())
        let text = inhalt.0
        let alle = n.anhaenge.filter(ChatText.istMedium) + inhalt.1
        let (bilder, videos) = umgebung.neu ? ChatText.getrennt(alle) : (alle, [])
        let andere = n.anhaenge.filter { !ChatText.istMedium($0) } + videos
        return VStack(alignment: .trailing, spacing: 6) {
            if let von = n.von { Text(von).font(.caption.weight(.medium)).foregroundColor(stil.leise) }
            if umgebung.neu && !bilder.isEmpty {
                BilderAnsicht(pfade: bilder, stil: stil, aktionen: aktionen)
            } else if !bilder.isEmpty {
                HStack(spacing: 6) {
                    ForEach(Array(bilder.prefix(4).enumerated()), id: \.offset) { j, p in
                        HubaiBild(pfad: p, fuellen: true)
                            .frame(width: bilder.count == 1 ? 200 : 96, height: bilder.count == 1 ? 200 : 96)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onTapGesture { vollbild = VollbildAuswahl(pfade: bilder, start: j) }
                            .contextMenu { BildMenue(pfad: p, aktionen: aktionen) }
                    }
                }
            }
            ForEach(ChatNachricht.dateiPlaetze(andere)) { platz in
                DateiKarte(pfad: platz.pfad, stil: stil, aktionen: aktionen, nachricht: n.id).frame(maxWidth: 260)
            }
            if !text.isEmpty || n.sprache {
                VStack(alignment: .leading, spacing: 3) {
                    if n.sprache {
                        Label(n.spracheTitel, systemImage: "mic.fill")
                            .font(.caption2.weight(.semibold)).monospacedDigit().foregroundColor(zart)
                    }
                    if n.sende == .mitschrift, let k = n.kennung {
                        Button { holtZurueck = k } label: {
                            SprachWelle(ruhig: systemRuhe || stil.wenigBewegung, farbe: zart)
                                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Mitschrift als Entwurf behalten")
                        .disabled(holtZurueck == k)
                    }
                    if !text.isEmpty {
                        // Codezaun, eingerückte Zeile oder Inline-Code: auch Links im Original zeigen.
                        let codeMuster = #"(?m)^ {0,3}(?:```|~~~)|^(?: {4}| {0,3}\t)[ \t]*\S|`[^`]+`"#
                        if umgebung.neu && text.range(of: codeMuster, options: .regularExpression) != nil {
                            Text(verbatim: text)
                                .font(schrift.text(stil).monospaced())
                                .foregroundColor(schriftfarbe)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text(ChatParser.inline(text)).font(schrift.text(stil)).foregroundColor(schriftfarbe).tint(schriftfarbe)
                        }
                    }
                }
                .padding(.horizontal, umgebung.neu ? 16 : 14)
                .padding(.vertical, umgebung.neu ? 14 : 9)
                .background((umgebung.neu ? stil.form : RoundedRectangle(cornerRadius: 20, style: .continuous)).fill(akzent))
                .reaktionen(umgebung.neu ? n.reaktionen : [], links: true, stil)
                .contextMenu {
                    Section {
                        Button { UIPasteboard.general.string = text; m.melden("Kopiert") } label: { Label("Kopieren", systemImage: "doc.on.doc") }
                        Button {
                            guard menueFrei(chat, n) else { return }
                            eingabe = text; fokus = true
                        } label: { Label("Bearbeiten", systemImage: "pencil") }
                        Button { auswahlText = AuswahlTextEintrag(text: text) } label: { Label("Text auswählen", systemImage: "selection.pin.in.out") }
                    } header: { nachrichtZeit(n) }
                }
            }
            if let z = n.sende, let k = n.kennung {
                if z == .mitschrift {
                    // Die Welle in der Blase zeigt den Nachlauf bereits an.
                    if holtZurueck == k { Text("Entwurf wird gesichert …").font(.caption).foregroundColor(stil.leise) }
                } else { sendeLeiste(z, k) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, schriftstufe.isAccessibilitySize ? 12 : umgebung.neu ? 64 : 48)
        .accessibilityElement(children: .contain).accessibilityLabel("Deine Nachricht")
    }

    /// Datum und Uhrzeit stehen als Überschrift im Menü der eigenen Nachricht, nicht mehr darunter (Antonius 25.12.).
    @ViewBuilder private func nachrichtZeit(_ n: ChatNachricht) -> some View {
        if umgebung.neu, let z = ChatZeit.imMenue(n) { Text(z) }
    }

    /// Ehrlicher Sendestatus unter der eigenen Blase; erneut gesendet wird nur auf Tippen (gleiche Kennung).
    @ViewBuilder private func sendeLeiste(_ z: SendeZustand, _ k: String) -> some View {
        VStack(alignment: .trailing, spacing: 6) {
            let ruhig = z == .mitschrift || z == .sendet || z == .gesendet
            Text(z.text).font(.caption).foregroundColor(ruhig ? stil.leise : Color.orange)
            if let hinweis = m.sendeMeldung(k), !hinweis.isEmpty, !ruhig { Text(hinweis).font(.caption2).foregroundColor(stil.leise).multilineTextAlignment(.trailing) }
            // Drei bis vier Knöpfe passen auf schmalen Geräten nicht nebeneinander.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { sendeKnoepfe(z, k) }
                VStack(alignment: .trailing, spacing: 6) { sendeKnoepfe(z, k) }
            }
            .font(.footnote.weight(.semibold)).buttonStyle(.bordered).tint(akzent)
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func sendeKnoepfe(_ z: SendeZustand, _ k: String) -> some View {
        if z.kannPruefen { Button { Task { await m.sendungPruefen(k) } } label: { sendeText("Status prüfen") } }
        if z.kannErneut { Button { Task { await m.sendungErneut(k) } } label: { sendeText("Erneut senden") } }
        if z.kannZurueck { Button { Task { await m.sendungZurueck(k) } } label: { sendeText("Zurück ins Feld") } }
        if m.entwurfMoeglich(k) { Button { m.sendungAlsEntwurf(k) } label: { sendeText("Als Entwurf übernehmen") } }
    }
    private func sendeText(_ t: String) -> some View { Text(t).frame(minHeight: 30) } // mit dem Rand des Knopfs mindestens 44 Punkte

    private func hubaiAntwort(_ n: ChatNachricht, _ i: Int) -> some View {
        let (text, extra) = ChatText.antwortMedien(n.text, neu: umgebung.neu)
        let letzte = n.id == m.zuletzt?.id
        let chat = m.id
        let kopf = umgebung.neu ? m.koepfe[n.id] : nil
        return VStack(alignment: .leading, spacing: umgebung.neu ? 4 : 10) {
            if kopf == nil, let von = n.von { Text(von).font(.caption.weight(.medium)).foregroundColor(stil.leise) }
            if let kopf, kopf.zeigen, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { absender(kopf, in: n.id) }   // nur Bilder oder Dateien: Der Kopf steht darüber
            if !umgebung.neu && !n.schritte.isEmpty { FertigSchritte(schritte: n.schritte, dauer: n.dauer, akzent: akzent) }
            if umgebung.neu {
                let schrittFehler = n.schritte.contains(where: { $0.fehler })
                if schrittFehler || (!n.schritte.isEmpty && extra.isEmpty && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) {
                    Button { schritteZeigen(chat, n) } label: {
                        Label(schrittFehler ? "Fehler in Arbeitsschritten" : "Arbeitsschritte",
                              systemImage: schrittFehler ? "exclamationmark.triangle" : "list.bullet")
                            .font(.subheadline).multilineTextAlignment(.leading)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Öffnet den Verlauf dieser Antwort")
                }
                // Neues Aussehen: Antworttext in eigener, dezenter Fläche; reine Medien/Leertext bekommen keine leere Blase
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    antwortKern(text, n, i).antwortBlase(stil, ton: kopf?.faden.zeichen) { if let kopf, kopf.zeigen { absender(kopf, in: n.id).padding(.top, -6) } }
                        .reaktionen(reaktionen(n), links: false, stil)
                        .onTapGesture { antippen(n) }
                        .environment(\.antwortTipp, { antippen(n) })
                } else if m.imProjekt && n.hatProjektablauf {
                    ablauf(n) { EmptyView() }
                }
            } else {
                antwortKern(text, n, i)
            }
            let (bilder, filme) = umgebung.neu ? ChatText.getrennt(extra) : (extra, [])
            let galerie = ChatText.ohneVorhandeneKarten(bilder, in: text)
            let videos = ChatText.ohneVorhandeneKarten(filme, in: text)
            if !galerie.isEmpty { BilderAnsicht(pfade: galerie, stil: stil, aktionen: aktionen) }
            ForEach(ChatNachricht.dateiPlaetze(videos)) { platz in
                DateiKarte(pfad: platz.pfad, stil: stil, aktionen: aktionen, nachricht: n.id)
            }
            if n.gestoppt { Text("Gestoppt").font(.caption).foregroundColor(stil.leise) }
            if vorleser.aktiv == n.id { VorleseLeiste(stil: stil).transition(.opacity) }
            if !umgebung.neu { aktionsZeile(n, letzte: letzte) }
            else if angetippt == n.id || vorleser.aktiv == n.id || vorlesehilfe {
                aktionsZeileNeu(n).transition(.opacity)
            }
            if umgebung.neu, letzte, !m.laeuft, let zeit = n.weiter { weitergabeKnopf(zeit) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityLabel((kopf?.faden.titel ?? n.von).map { "Antwort, " + $0 } ?? "Antwort von Hubai")
    }

    /// Welcher Thread sich meldet. Ein Tipp öffnet ihn, zurück führt der Pfeil wieder hierher.
    private func absender(_ kopf: NachrichtKopf, in nachricht: String) -> some View {
        AbsenderKopf(kopf: kopf, stil: stil) {
            guard let pid = m.ort.pid, m.ort.koordinator else { return }
            chatHier(kopf.faden.ort(in: pid), titel: kopf.faden.titel, stelle: nachricht)
        }
    }

    /// Erst zur Nachricht darüber: Eine weit entfernte Karte ist noch nicht gezeichnet und hätte sonst kein Ziel.
    private func zumFortschritt(_ f: FortschrittBild, _ leser: ScrollViewProxy) {
        leser.scrollTo(m.nachrichten.first { $0.id == f.bei }?.id ?? "ende", anchor: .bottom)
        zurStelle("fortschritt-" + f.id, leser, .center)
    }

    /// Wie weit die Threads sind, die an dieser Stelle gestartet wurden. Ohne passende Nachricht stehen sie am Ende.
    private func fortschrittKarten(bei nachricht: String?) -> some View {
        ForEach(m.fortschritte.filter { f in nachricht == nil ? !m.nachrichten.contains { $0.id == f.bei } : f.bei == nachricht }) { f in
            FortschrittKarte(bild: f, stil: stil, auf: fortschrittAuf.contains(f.id)) {
                withAnimation(stil.wenigBewegung || systemRuhe ? nil : .easeOut(duration: 0.2)) { if fortschrittAuf.remove(f.id) == nil { fortschrittAuf.insert(f.id) } }
            } oeffnen: {
                guard let pid = m.ort.pid else { return }
                chatHier(f.faden.ort(in: pid), titel: f.faden.titel, stelle: "fortschritt-" + f.id)
            }
            .id("fortschritt-" + f.id)
        }
    }

    /// Steht vom Thread schon etwas im Chat, führt ein Tipp im Blatt dorthin, zuerst zu einer offenen Frage. Sonst öffnet er sich.
    private func zumFaden(_ ziel: BereichZiel, _ leser: ScrollViewProxy) {
        let von = ziel.von.map { ort in m.nachrichten.filter { $0.vonThread == ort } } ?? []
        if let n = von.last(where: { $0.faden == "offen" }) ?? von.last { zurStelle(n.id, leser, .center) }
        else if let f = m.fortschritte.first(where: { $0.id == ziel.von }) { zumFortschritt(f, leser) }
        else { chatHier(ziel.ort, titel: ziel.titel) }
    }

    /// Ziel und Wortlaut zeigt danach die Seite des Projekts, gesendet wird erst dort.
    private func weitergabeKnopf(_ zeit: Double) -> some View {
        Button {
            guard let pid = m.ort.pid else { return }
            var ziel: [String: Any] = ["b": "projekte", "pid": pid, "teil": "threads", "weiter": zeit]
            if let tid = m.ort.tid { ziel["vonThread"] = tid }
            aktionen.gehe(ziel)
        } label: {
            Label("An Projekt senden", systemImage: "arrowshape.turn.up.right").font(.subheadline.weight(.medium)).foregroundColor(akzent)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
    }

    /// Knöpfe und Uhrzeit kommen und gehen mit einem Tipp auf die Antwort.
    private func antippen(_ n: ChatNachricht) {
        // Text und Blase melden denselben Tipp unter Umständen beide
        guard umgebung.neu, Date().timeIntervalSince(antippZeit) > 0.3 else { return }
        antippZeit = Date()
        if fokus { fokus = false; return }
        guard !vorlesehilfe else { return }
        withAnimation(stil.wenigBewegung || systemRuhe ? nil : Bewegung.blende) { angetippt = angetippt == n.id ? nil : n.id }
    }

    private func ablauf<Inhalt: View>(_ n: ChatNachricht, @ViewBuilder technik: () -> Inhalt) -> some View {
        TechnikEinklapper(stil: stil, titel: "KI und Ablauf") {
            AntwortSchritte(antwort: n, stil: stil)
            technik()
        }
        .id([m.id, n.id])
        .padding(.vertical, -5)
    }

    /// Alle Teile (auch „Technisch“) in EINEM Container, damit die Blase genau eine Fläche ist.
    private func antwortKern(_ text: String, _ n: ChatNachricht, _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if umgebung.neu, let t = ChatText.technikTeile(text), ChatText.technikKlappbar(t.vorn, t.technik, t.rest) {
                if !t.vorn.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { AntwortInhalt(text: t.vorn, stil: stil, aktionen: aktionen, antwort: naechsteDu(i), fragenChat: m.id, nachrichtID: n.id) }
                ablauf(n) {
                    TechnikHilfe(text: t.technik, stil: stil)
                    TechnikEinklapper(stil: stil) { AntwortInhalt(text: t.technik, stil: stil, aktionen: aktionen, antwort: naechsteDu(i), fragenChat: m.id, nachrichtID: n.id, teil: "technik") }
                }
                if !t.rest.isEmpty { AntwortInhalt(text: t.rest, stil: stil, aktionen: aktionen, antwort: naechsteDu(i), fragenChat: m.id, nachrichtID: n.id, teil: "rest") }
            } else {
                AntwortInhalt(text: text, stil: stil, aktionen: aktionen, antwort: naechsteDu(i), fragenChat: m.id, nachrichtID: n.id, sprungZiele: umgebung.neu)
                if umgebung.neu, m.imProjekt, n.hatProjektablauf {
                    ablauf(n) { EmptyView() }
                }
            }
        }
    }

    private func antwortWiederholen(_ chat: String, stand: UUID, antwort: ChatNachricht) {
        Task {
            guard !verlassen, !seitenleiste else { return }
            await m.nochmal(chat: chat, stand: stand, antwort: antwort)
        }
    }

    /// Unter jeder Antwort (H5): Kopieren, Vorlesen, Teilen, Nochmal, Daumen
    private func aktionsZeile(_ n: ChatNachricht, letzte: Bool) -> some View {
        let chat = m.id
        let stand = m.antwortStand
        let b = bewertungen.wert(chat, n.id)
        let knoepfe = HStack(spacing: 0) {
            klein("doc.on.doc", "Kopieren") { UIPasteboard.general.string = ChatParser.kopiertext(n.text); UINotificationFeedbackGenerator().notificationOccurred(.success); m.melden("Kopiert") }
            klein(vorleser.aktiv == n.id ? "speaker.wave.2.fill" : "speaker.wave.2", "Vorlesen", an: vorleser.aktiv == n.id) {
                if vorleser.aktiv == n.id { vorleser.stopp() } else { vorleser.lesen(n.text, id: n.id) }
            }
            klein("square.and.arrow.up", "Teilen") { umgebung.teilenText(ChatParser.klartext(n.text)) }
            if letzte && !m.laeuft && !n.geteilt { klein("arrow.clockwise", "Nochmal") { antwortWiederholen(chat, stand: stand, antwort: n) } }
            klein(b == 1 ? "hand.thumbsup.fill" : "hand.thumbsup", "Gut", an: b == 1) { bewerten(chat, stand, n, 1) }
            klein(b == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown", "Nicht gut", an: b == -1) { bewerten(chat, stand, n, -1) }
            Menu {
                Button { auswahlText = AuswahlTextEintrag(text: ChatParser.kopiertext(n.text)) } label: { Label("Text auswählen", systemImage: "selection.pin.in.out") }
                Button {
                    guard menueFrei(chat, n) else { return }
                    eingabe = "Zu deiner Antwort: "; fokus = true
                } label: { Label("Darauf antworten", systemImage: "arrowshape.turn.up.left") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundColor(stil.leise).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Mehr")
        }
        let zeigeModell = !umgebung.neu && n.ki != nil && n.ki != "claude" && n.ki != ""
        let modell = Text(n.ki == "chatgpt" ? "ChatGPT" : n.ki == "gemini" ? "Gemini" : (n.ki ?? ""))
            .font(.caption2).foregroundColor(stil.leise)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 2) {
                knoepfe
                Spacer(minLength: 0)
                if zeigeModell { modell.fixedSize() }
            }
            VStack(alignment: .trailing, spacing: 0) {
                knoepfe
                if zeigeModell { modell }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    knoepfe
                    if zeigeModell { modell }
                }
            }
        }
        .padding(.leading, -8)
        .padding(.vertical, -6)
    }

    // Nur die Herkunft beim Erstellen festhalten. Den Entwurf erst beim Tippen prüfen.
    private func menueFrei(_ chat: String, _ nachricht: ChatNachricht) -> Bool {
        guard !chat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              chat == m.id, !m.istNeu, m.geladen, m.nachrichten.contains(nachricht),
              !verlassen, !seitenleiste else {
            m.melden("Bitte öffne das Menü erneut.")
            return false
        }
        // wechselGesperrt berücksichtigt Entwürfe nur im neuen Aussehen.
        guard !m.offeneSendung, !m.sendet, !entwurfAktiv, !fokus, entwurfFehler == nil, !ausSprache,
              !druck.aktiv, !mikroBeruehrt, !sprachmodus, !m.laedtHoch,
              auswahl.isEmpty, !fotosAuf, !dateienAuf, !kameraAuf,
              !vorschlagSendet, !m.belegt, m.entwurf.isEmpty else {
            m.melden(m.belegt ? "Hubai antwortet noch." : "Das Eingabefeld ist noch belegt.")
            return false
        }
        return true
    }

    private func bewerten(_ chat: String, _ stand: UUID, _ n: ChatNachricht, _ w: Int) {
        guard !m.gesperrt, m.geladen, !m.istNeu, !chat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              chat == m.id, stand == m.antwortStand, m.nachrichten.contains(n),
              !verlassen, !seitenleiste else {
            m.melden("Bitte öffne das Menü erneut.")
            return
        }
        guard let neu = bewertungen.umschalten(chat, n.id, w) else {
            m.melden("Die Bewertung konnte nicht gespeichert werden.")
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        if neu == -1 && menueFrei(chat, n) {
            eingabe = "Das war nicht gut, weil "; fokus = true
        }
    }

    /// Merkt hubai sich Reaktionen, gelten sie überall. Sonst bleibt der Daumen auf diesem iPhone.
    private func reaktionen(_ n: ChatNachricht) -> [Reaktion] {
        if m.kannReagieren && n.mitKennung { return n.reaktionen }
        let b = bewertungen.wert(m.id, n.id)
        return b == 0 ? [] : [Reaktion(emoji: b == 1 ? "👍" : "👎", hubai: false)]
    }

    private func reagieren(_ chat: String, _ stand: UUID, _ n: ChatNachricht, _ emoji: String) {
        guard m.kannReagieren && n.mitKennung else { bewerten(chat, stand, n, emoji == "👍" ? 1 : -1); return }
        guard !m.gesperrt, m.geladen, chat == m.id, m.nachrichten.contains(n), !verlassen, !seitenleiste else {
            m.melden("Bitte öffne das Menü erneut.")
            return
        }
        let weg = n.reaktionen.contains(Reaktion(emoji: emoji, hubai: false))
        UISelectionFeedbackGenerator().selectionChanged()
        if !weg, emoji == "👎", menueFrei(chat, n) { eingabe = "Das war nicht gut, weil "; fokus = true }
        Task { await m.reagieren(n.id, weg ? nil : emoji) }
    }

    private func klein(_ s: String, _ name: String, an: Bool = false, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: s).font(.system(size: 15, weight: .medium)).foregroundColor(an ? akzent : stil.leise)
                .frame(width: 34, height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(an ? akzent.opacity(0.14) : Color.clear))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(name)
    }

    // Ein bereits geöffnetes Menü kann einen Chatwechsel überleben.
    // Lesen braucht kein leeres Eingabefeld und verändert keinen Entwurf.
    private func schritteZeigen(_ chat: String, _ n: ChatNachricht) {
        guard chat == m.id, !verlassen, !seitenleiste,
              !n.schritte.isEmpty, m.nachrichten.contains(n) else {
            m.melden("Bitte öffne die Antwort erneut.")
            return
        }
        schrittAuswahl = SchrittAuswahl(chat: chat, antwort: n)
    }

    /// Neues Aussehen (Antonius 25.12.): nur vier Symbole, alles Übrige kurz benannt im Menü.
    private func aktionsZeileNeu(_ n: ChatNachricht) -> some View {
        let chat = m.id
        let stand = m.antwortStand
        let eigene = reaktionen(n).first { !$0.hubai }?.emoji
        let gut = eigene == "👍"
        let ueberall = m.kannReagieren && n.mitKennung
        let liest = vorleser.aktiv == n.id
        let kopieren = Button {
            UIPasteboard.general.string = ChatParser.kopiertext(n.text); UINotificationFeedbackGenerator().notificationOccurred(.success); m.melden("Kopiert")
        } label: {
            Image(systemName: "doc.on.doc").font(.system(size: 15, weight: .medium)).foregroundColor(stil.leise)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Kopieren")
        let vorlesen = Button {
            if liest { vorleser.stopp() } else { vorleser.lesen(n.text, id: n.id) }
        } label: {
            Image(systemName: liest ? "speaker.wave.2.fill" : "speaker.wave.2").font(.system(size: 15, weight: .medium)).foregroundColor(liest ? akzent : stil.leise)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(liest ? "Vorlesen stoppen" : "Vorlesen")
        .accessibilityValue(liest ? "läuft" : "")
        let daumen = Button { reagieren(chat, stand, n, "👍") } label: {
            Image(systemName: gut ? "hand.thumbsup.fill" : "hand.thumbsup").font(.system(size: 15, weight: .medium)).foregroundColor(gut ? akzent : stil.leise)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Daumen hoch")
        .accessibilityAddTraits(gut ? .isSelected : [])
        let mehr = Menu {
            ControlGroup {
                Button { reagieren(chat, stand, n, "👎") } label: { Label("Nicht gut", systemImage: "hand.thumbsdown") }
                if ueberall {
                    Button { reagieren(chat, stand, n, "❤️") } label: { Label("Herz", systemImage: "heart") }
                    Button { reagieren(chat, stand, n, "😂") } label: { Label("Lachen", systemImage: "face.smiling") }
                }
                Button { umgebung.teilenText(ChatParser.klartext(n.text)) } label: { Label("Teilen", systemImage: "square.and.arrow.up") }
            }
            .modifier(SymbolReihe())
            Button {
                guard menueFrei(chat, n) else { return }
                eingabe = "Zu deiner Antwort: "; fokus = true
            } label: { Label("Antworten", systemImage: "arrowshape.turn.up.left") }
            if m.nachrichten.last == n && !m.laeuft && !n.geteilt && !m.imProjekt { Button { antwortWiederholen(chat, stand: stand, antwort: n) } label: { Label("Nochmal", systemImage: "arrow.clockwise") } }
            Button { auswahlText = AuswahlTextEintrag(text: ChatParser.kopiertext(n.text)) } label: { Label("Text auswählen", systemImage: "selection.pin.in.out") }
            if !n.schritte.isEmpty {
                Button { schritteZeigen(chat, n) } label: { Label("Schritte", systemImage: "list.bullet") }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundColor(stil.leise)
                .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Mehr")
        return HStack(spacing: 0) {
            kopieren; vorlesen; daumen; mehr
            Spacer(minLength: 8)
            if let zeit = ChatZeit.imMenue(n) { Text(zeit).font(.caption).monospacedDigit().foregroundColor(stil.leise).lineLimit(1) }
        }
        .padding(.leading, -8)
        .padding(.vertical, -6)
    }

    private func freigabeKarte(_ f: ChatFreigabe) -> some View {
        FreigabeKarte(f: f, stil: stil, unterwegs: m.freigabeUnterwegs.contains(f.id), meldung: m.freigabeFehler[f.id]) { ja in
            Task { await m.freigabe(f, ja: ja) }
        }
    }

    // MARK: Eingabe (H2/H5)
    private var entwurfAktiv: Bool {
        !eingabe.isEmpty || !anhangEntwuerfe.isEmpty || !links.isEmpty || hochladend > 0 || mic.hoert || mic.prueft
    }
    private var leer: Bool { anhangEntwuerfe.isEmpty && links.isEmpty && eingabe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var vorschlaege: [String] {
        guard !m.laeuft, let l = m.zuletzt, l.wer == "claude" else { return [] }
        return ChatParser.vorschlaege(l.text)
    }

    private struct Angebot: Identifiable, Equatable {
        let chat: String
        let id: String
        let antwort: String
        let texte: [String]
    }

    @State private var vorschlagsBlatt: Angebot?
    @State private var vorschlagSendet = false

    private var aktuellesAngebot: Angebot? {
        guard umgebung.neu, !wechselGesperrt, !m.laedtHoch, !sprachmodus, m.entwurf.isEmpty,
              let letzte = m.zuletzt else { return nil }
        let texte = vorschlaege
        guard !texte.isEmpty else { return nil }
        return Angebot(chat: m.id, id: letzte.id, antwort: letzte.text, texte: texte)
    }

    private func waehlen(_ text: String, aus angebot: Angebot) {
        guard !vorschlagSendet, aktuellesAngebot == angebot else { return }
        vorschlagSendet = true
        vorschlagsBlatt = nil
        Task { @MainActor in
            defer { vorschlagSendet = false }
            guard aktuellesAngebot == angebot else { return }
            _ = await m.senden(text)
        }
    }

    private func vorschlagsZeile(_ angebot: Angebot) -> some View {
        ViewThatFits(in: .horizontal) {
            if !angebot.texte.contains(where: { $0.contains(where: \.isNewline) }) {
                HStack(spacing: 8) {
                    ForEach(angebot.texte.indices, id: \.self) { i in
                        let text = angebot.texte[i]
                        Button { waehlen(text, aus: angebot) } label: {
                            Text(verbatim: text).font(.subheadline).foregroundColor(stil.text)
                                .padding(.horizontal, 13).padding(.vertical, 8)
                                .frame(minWidth: 44, minHeight: 44)
                                .background(Capsule().fill(stil.fl))
                                .overlay(Capsule().stroke(stil.rand, lineWidth: 0.5))
                                .contentShape(Rectangle())
                        }
                        .accessibilityHint("Sendet diesen Vorschlag")
                        .auftritt(i, ruhig: stil.wenigBewegung)
                    }
                }
                .fixedSize()
            }
            Button {
                guard aktuellesAngebot == angebot else { return }
                fokus = false
                vorschlagsBlatt = angebot
            } label: {
                ViewThatFits(in: .horizontal) {
                    Text("Vorschläge (\(angebot.texte.count))").fixedSize()
                    Image(systemName: "list.bullet")
                }
                .font(.subheadline).foregroundColor(stil.text)
                .padding(.horizontal, 13).padding(.vertical, 8)
                .frame(minWidth: 44, minHeight: 44)
                .background(Capsule().fill(stil.fl))
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Vorschläge (\(angebot.texte.count))")
            .accessibilityHint("Öffnet die Auswahl")
            .auftritt(ruhig: stil.wenigBewegung)
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung))
        .disabled(vorschlagSendet)
        .padding(.horizontal, 14)
        .sheet(item: $vorschlagsBlatt) { auswahl in
            NavigationStack {
                ScrollView(.vertical) {
                    VStack(spacing: 8) {
                        ForEach(auswahl.texte.indices, id: \.self) { i in
                            let text = auswahl.texte[i]
                            Button {
                                guard vorschlagsBlatt == auswahl else { return }
                                waehlen(text, aus: auswahl)
                            } label: {
                                Text(verbatim: text).font(.body).multilineTextAlignment(.leading)
                                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                                    .padding(.vertical, 8).padding(.horizontal, 13)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .background(stil.fl2, in: RoundedRectangle(cornerRadius: 16))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Sendet diesen Vorschlag")
                        }
                    }
                    .padding(16)
                }
                .navigationTitle("Vorschläge")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Abbrechen") { vorschlagsBlatt = nil }
                    }
                }
            }
            .modifier(BlattGrund(stil: stil))
        }
    }

    private var eingabeBereich: some View {
        let angebot = aktuellesAngebot
        return VStack(alignment: .leading, spacing: 8) {
            if umgebung.neu {
                if let angebot {
                    vorschlagsZeile(angebot)
                }
            } else if !vorschlaege.isEmpty && eingabe.isEmpty && !wechselGesperrt {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(vorschlaege, id: \.self) { v in
                            Button { Task { _ = await m.senden(v) } } label: {
                                Text(v).font(.subheadline).foregroundColor(stil.text).padding(.horizontal, 13).padding(.vertical, 8)
                                    .background(Capsule().fill(stil.fl)).overlay(Capsule().stroke(stil.rand, lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            projektArbeit
            if umgebung.neu && mic.hoert && mic.vergleichVorgemerkt {
                Text("Diktat geändert. Nach Stopp kannst du die Fassungen vergleichen.")
                    .font(.footnote).padding(.horizontal, 16)
            }
            if umgebung.neu && !mic.fassungen.isEmpty {
                Button { vergleichAuf = true } label: {
                    Label("Diktatfassungen vergleichen", systemImage: "doc.on.doc")
                }
                .padding(.horizontal, 16)
                .sheet(isPresented: $vergleichAuf) { diktatVergleichBlatt }
            }
            if geteiltDabei {
                SchickenAnKnopf(name: kopfName, stil: stil) { schicken(auf: true) }
                    .disabled(umzugGesperrt).padding(.horizontal, 16)
            }
            VStack(alignment: .leading, spacing: 6) {
                if umgebung.neu, entwurfFehler != nil || anhangEntwuerfe.contains(where: { $0.fehler != nil }) {
                    // Auch bei unbestimmter Höhe im unteren Inset bleibt die ganze Meldung lesbar.
                    ScrollView(.vertical) {
                        eingabeFehler.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 56)
                }
                if geteiltDabei, !anhangEntwuerfe.isEmpty || !links.isEmpty { geteilteZeilen }
                else if !anhangEntwuerfe.isEmpty || (!umgebung.neu && hochladend > 0) { anhangStreifen }
                // Nur die alte Ansicht hat eine Aufnahmezeile mit Vorschau. Im neuen Aussehen steht das Diktat gleich im Feld.
                if mic.hoert && !umgebung.neu {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform").font(.system(size: 16)).foregroundColor(.red).scaleEffect(1 + CGFloat(mic.pegel) * 0.4).animation(.easeOut(duration: 0.1), value: mic.pegel)
                            .accessibilityHidden(true)
                        Text(aufnahmeHinweis).font(.caption).foregroundColor(stil.leise)
                    }
                    .padding(.horizontal, 4)
                    if !mic.text.isEmpty {
                        Text(mic.text).font(.footnote).lineLimit(2).truncationMode(.head).foregroundColor(stil.leise)
                    }
                }
                if umgebung.neu {
                    // Eine Zeile, solange nichts passiert. Beim Schreiben rückt das Feld nach oben und die KI kommt dazu (Vorbild Claude-App).
                    // Das Feld bleibt dabei dieselbe Ansicht, sonst verlöre es Fokus und Entwurf.
                    let eng = eingabeEng
                    let anordnung = EingabeAnordnung(eng: eng)
                    anordnung {
                        TextField(mic.hoert ? hoerHinweis : "Frag Hubai", text: feldText, axis: .vertical)
                            .lineLimit(1...zeilenImEntwurf).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                            .focused($fokus).foregroundColor(stil.text)
                            .accessibilityHint(mic.hoert ? aufnahmeHinweis : "")
                            .onChange(of: abweisungen) { _ in abgewiesen = nil }
                            .background { FeldEnde(diktat: mic.hoert ? mic.text : nil) }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                        anhangMenue
                        ZStack(alignment: .leading) { if !eng { kiKnopf.transition(.opacity) } }
                        eingabeAktionen
                    }
                } else {
                    TextField(mic.hoert ? hoerHinweis : "Nachricht an Hubai", text: $eingabe, axis: .vertical)
                        .lineLimit(1...8)
                        .focused($fokus)
                        .foregroundColor(stil.text)
                        .padding(.horizontal, 4)
                        .padding(.top, 2)
                        .onChange(of: fokus) { an in if an && mic.hoert { mic.stop() } }
                    HStack(spacing: 10) {
                        anhangMenue
                        Spacer()
                        eingabeAktionen
                    }
                }
            }
            .padding(.horizontal, umgebung.neu ? 6 : 12)
            .padding(.top, umgebung.neu ? 6 : 10)
            .padding(.bottom, umgebung.neu ? 6 : 8)
            .background(RoundedRectangle(cornerRadius: umgebung.neu ? 28 : 24, style: .continuous).fill(umgebung.neu ? stil.feld : stil.fl))
            .overlay(eingabeRand)
            .padding(.horizontal, umgebung.neu ? eingabeEng ? 16 : 8 : 10)
        }
        .padding(.top, 6)
        .padding(.bottom, umgebung.neu && !fokus ? 12 : 6)
        .background { eingabeGrund }
        // Erst nach dem Umbruch durch die Tastatur: So federt nur der Wechsel zwischen einer und zwei Zeilen.
        .onChange(of: fokus) { an in
            if umgebung.neu { withAnimation(stil.wenigBewegung || systemRuhe ? nil : Bewegung.feder) { schreibt = an } }
        }
        .onChange(of: angebot) { _ in vorschlagsBlatt = nil }
        .onChange(of: entwurfAktiv) { m.entwurfOffen = $0 }
        // Alles Geteilte wieder weggenommen: hubai muss es nicht länger aufheben. Gesendetes hat die Nachricht schon mitgenommen.
        .onChange(of: geteiltDabei) { an in if !an { m.geteiltesVerwerfen() } }
        .onChange(of: entwurfFehler) { if let f = $0 { Ansage.sagen(f) } }
    }

    /// Eine Zeile: nichts geschrieben, nichts angehängt, keine Aufnahme, keine Tastatur
    private var eingabeEng: Bool {
        !schreibt && !entwurfAktiv && entwurfFehler == nil && !m.kiUnklar && !schriftstufe.isAccessibilitySize
    }

    @ViewBuilder private var eingabeRand: some View {
        let form = RoundedRectangle(cornerRadius: umgebung.neu ? 28 : 24, style: .continuous)
        if umgebung.neu {
            // Heller Rand oben, der nach unten ruhiger wird
            form.strokeBorder(LinearGradient(colors: [stil.feldrand.opacity(1), stil.feldrand.opacity(0.7)], startPoint: .top, endPoint: .bottom), lineWidth: 1).allowsHitTesting(false)
        } else { form.stroke(stil.rand, lineWidth: 0.5) }
    }

    @ViewBuilder private var eingabeGrund: some View {
        if umgebung.neu { WeicherRand(farbe: stil.bg, oben: false).padding(.top, -14).ignoresSafeArea(edges: .bottom) }
        else { stil.bg.opacity(0.96).ignoresSafeArea(edges: .bottom) }
    }

    private var diktatVergleichBlatt: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Die Fassungen unterscheiden sich. Du kannst Text markieren, kopieren und den Entwurf danach bearbeiten.")
                    ForEach(Array(mic.fassungen.enumerated()), id: \.offset) { i, fassung in
                        Text(i == 0 ? "Bisherige Fassung" : "Weitere Fassung").font(.headline)
                        Text(verbatim: fassung).textSelection(.enabled)
                    }
                    Button("Vergleich beenden und nur den Entwurf behalten") {
                        vergleichAuf = false
                        if entwurfFehler == DiktatAnzeige.vergleichHinweis { entwurfFehler = nil }
                        mic.vergleichBeenden()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("Diktat prüfen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Zurück") { vergleichAuf = false } }
        }
    }

    private var eingabeFehler: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let fehler = entwurfFehler {
                Text(verbatim: fehler)
            }
            ForEach(anhangEntwuerfe) { teil in
                if let fehler = teil.fehler, let i = anhangEntwuerfe.firstIndex(where: { $0.id == teil.id }) {
                    let hinweis = teil.zuGross ? " Bitte entfernen oder verkleinern." : " Zum Wiederholen antippen oder entfernen."
                    Text(verbatim: "Anhang \(i + 1) · " + fehler + (teil.neuWaehlen ? "" : hinweis))
                }
            }
        }
        .font(.footnote).foregroundColor(.red)
    }

    // Nur die sichtbare Höhe des scrollbaren Felds ändern. Fokus und Entwurf bleiben am selben Feld.
    // Beim Diktat gilt dasselbe wie beim Schreiben, denn darüber steht nichts Eigenes mehr.
    private var zeilenImEntwurf: Int {
        let eng = fokus && (!anhangEntwuerfe.isEmpty || entwurfFehler != nil)
        if schriftstufe.isAccessibilitySize { return eng ? 1 : 2 }
        return eng ? 3 : 6
    }

    /// Im leeren Feld während der Aufnahme: Ab wann er sprechen kann
    private var hoerHinweis: String {
        mic.bereit && !mic.prueft ? "Ich höre zu …" : aufnahmeHinweis
    }

    // Auch vor Aufnahmebeginn und zwischen Stopp und Rückmeldung schützen.
    private var kameraFrei: Bool {
        !mikroBeruehrt && !druck.aktiv && !mic.hoert && !mic.prueft && !mic.sendenNachStopp
    }

    private var anhangMenue: some View {
        Menu {
            Button { if hatAnhangplatz() { fotosAuf = true } } label: { Label("Fotos", systemImage: "photo.on.rectangle") }
            if umgebung.neu {
                Button {
                    guard !m.sendet else { return }
                    guard hatAnhangplatz() else { return }
                    // Erst auf ausdrücklichen Wunsch lesen. Text fügt das Textfeld selbst ein.
                    guard let bilder = UIPasteboard.general.images, !bilder.isEmpty else {
                        m.melden("Kein Bild zum Einfügen verfügbar.")
                        return
                    }
                    guard bilder.count <= 10 else {
                        m.melden("Bitte höchstens 10 Bilder auf einmal einfügen.")
                        return
                    }
                    guard hatAnhangplatz(bilder.count) else { return }
                    for bild in bilder { bildAnhaengen(bild) }
                } label: { Label("Einfügen", systemImage: "doc.on.clipboard") }
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button {
                    guard hatAnhangplatz() else { return }
                    guard !umgebung.neu || kameraFrei else { return }
                    kameraAuf = true
                } label: { Label("Kamera", systemImage: "camera") }
                .disabled(umgebung.neu && !kameraFrei)
            }
            Button { if hatAnhangplatz() { dateienAuf = true } } label: { Label("Dateien", systemImage: "folder") }
            // Solange das Feld eine Zeile ist, steht die KI-Wahl nur hier.
            if umgebung.neu { Section { Menu { kiAuswahl(m.menueStand) } label: { Label("KI: \(kiName)", systemImage: "cpu") } } }
            if umgebung.neu && mic.hoert {
                Section { Button(role: .destructive) { diktatVerwerfen() } label: { Label("Diktat verwerfen", systemImage: "trash") } }
            }
        } label: {
            Image(systemName: hochladend > 0 ? "hourglass" : "plus")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(umgebung.neu ? stil.text : stil.leise)
                .frame(width: umgebung.neu ? 36 : 34, height: umgebung.neu ? 36 : 34)
                .background(Circle().fill(stil.fl2))
                .eingabeTippflaeche(umgebung.neu)
        }
        .accessibilityLabel(umgebung.neu ? "Anhängen oder KI wählen" : "Foto oder Datei anhängen")
    }

    // Nach Stopp bleibt hoert bis zum Ergebnis wahr. Ein Tipp auf den
    // Ladekreis darf den Bearbeitungswunsch nicht in einen Versand ändern.
    private var aufnahmeSendbar: Bool {
        mic.hoert && mic.bereit && !mic.prueft && !mic.sendenNachStopp && !offeneAnhaenge && hochladend == 0
    }

    /// Runde Tasten in der Eingabe: 36 sichtbar, mit dem Rand darum 44 zum Tippen
    private var tastenMass: CGFloat { umgebung.neu ? 36 : 34 }

    /// Welche Taste rechts steht. Nur ihr Wechsel federt, Platz und Tippfläche bleiben gleich.
    private var rechteTaste: Int {
        if mic.hoert { return 1 }
        if leer { return m.laeuft ? 0 : 2 }
        return 3
    }
    private var tastenWechsel: AnyTransition {
        umgebung.neu ? AnyTransition.scale(scale: 0.6).combined(with: .opacity) : AnyTransition.opacity
    }

    @ViewBuilder private var eingabeAktionen: some View {
        if umgebung.neu {
            HStack(spacing: 0) { aktionsTasten }
                .animation(stil.wenigBewegung || systemRuhe ? nil : Bewegung.feder, value: rechteTaste)
        } else { aktionsTasten }
    }

    @ViewBuilder private var aktionsTasten: some View {
        // Dieselbe Gestenfläche bleibt beim Wechsel vom Live-Knopf zum Sendepfeil bestehen.
        if mic.hoert || (leer ? !m.belegt : umgebung.neu) {
            micKnopf
        }
        if m.laeuft && leer && !mic.hoert {
            Button { if !geradeGesendet { Task { await m.stoppen() } } } label: {
                RoundedRectangle(cornerRadius: 3).fill(umgebung.neu ? stil.aufHaupt : stil.hell ? .white : .black).frame(width: 12, height: 12)
                    .frame(width: tastenMass, height: tastenMass).background(Circle().fill(umgebung.neu ? stil.haupt : stil.text))
                    .eingabeTippflaeche(umgebung.neu)
            }
            .modifier(NeuerDruck(neu: umgebung.neu, ruhig: stil.wenigBewegung))
            .accessibilityLabel("Stopp")
            .transition(tastenWechsel)
        } else if mic.hoert {
            // Antonius 13.12.: wie Claude, aus der Aufnahme wird rechts ein Pfeil zum direkten Abschicken
            Button { aufnahmeSenden() } label: {
                ZStack {
                    Circle().fill(stil.sendefarbe)
                    if !mic.bereit || mic.prueft || mic.sendenNachStopp { ProgressView().tint(stil.aufSende) }
                    else { Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundColor(stil.aufSende) }
                }
                .frame(width: tastenMass, height: tastenMass)
                .eingabeTippflaeche(umgebung.neu)
            }
            .modifier(NeuerDruck(neu: umgebung.neu, ruhig: stil.wenigBewegung, blass: false))
            .disabled(!aufnahmeSendbar)
            .accessibilityHidden(!mic.bereit || mic.prueft || mic.sendenNachStopp)
            .accessibilityLabel("Aufnahme senden")
            .transition(umgebung.neu ? tastenWechsel : AnyTransition.scale.combined(with: .opacity))
        } else if leer {
            Button {
                // Nach dem Pfeil liegt dieser Knopf an derselben Stelle: Ein Doppeltipp darf das Mitschreiben nicht abbrechen.
                guard !mic.abgegeben else { m.melden(ChatModell.mitschriftHinweis); return }
                guard !geradeGesendet else { return }
                fokus = false; sprachmodus = true
            } label: {
                Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundColor(umgebung.neu ? stil.aufHaupt : (stil.hell ? .white : .black))
                    .frame(width: tastenMass, height: tastenMass).background(Circle().fill(umgebung.neu ? stil.haupt : stil.text))
                    .eingabeTippflaeche(umgebung.neu)
            }
            .modifier(NeuerDruck(neu: umgebung.neu, ruhig: stil.wenigBewegung))
            .accessibilityLabel("Live-Gespräch starten")
            .transition(tastenWechsel)
        } else {
            sendenKnopf
        }
    }

    /// Pfeil während der Aufnahme. Neues Aussehen: Die Blase steht sofort im Chat, das Feld ist frei und hubai schreibt im
    /// Hintergrund zu Ende mit. Geht das gerade nicht (z. B. Hubai antwortet noch), wartet das Diktat wie bisher in der Eingabe.
    private func aufnahmeSenden() {
        guard aufnahmeSendbar else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let davor = links.isEmpty ? eingabe : mitLinks(eingabe) + (eingabe.isEmpty ? "\n" : "")
        if umgebung.neu, mic.abgebbar, diktatStand != nil, anhaenge.count <= 10,
           let k = m.diktatBeginnen(mitDiktat(mic.text, nach: davor), getippt: ausSprache && !davor.isEmpty ? nil : davor, anhaenge: anhaenge, sekunden: mic.sekunden,
                                       entwurf: GeteilterInhalt(links: links, infos: anhangInfos)) {
            eingabe = ""
            ausSprache = false
            anhangEntwuerfe = []
            links = []
            anhangInfos = [:]
            entwurfFehler = nil
            Ansage.sagen("Sprachnachricht wird mitgeschrieben")
            mic.abgeben(text: { m.diktatText(k, mitDiktat($0, nach: davor)) },
                        fertig: { text, fehler in diktatFertig(k, mitDiktat(text, nach: davor), leer: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, fehler: fehler) })
            return
        }
        diktatVergleich = diktatStand
        mic.sendenNachStopp = true
        mic.stop()
    }

    private func diktatFertig(_ kennung: String, _ text: String, leer: Bool, fehler: String?) {
        let grund = fehler ?? (leer ? "Ich habe nichts verstanden. Dein Entwurf bleibt erhalten." :
            text.utf16.count > 20000 ? "Bitte höchstens 20.000 Zeichen pro Nachricht senden." : nil)
        if let grund { return m.diktatZurueck(kennung, text: text, grund: grund) }
        // Der Rücknahmetipp kann noch zwischen Abschluss und Task-Start eintreffen.
        Task { @MainActor in
            if holtZurueck == kennung { return m.diktatZurueck(kennung, text: text) }
            await m.diktatSenden(kennung, text)
        }
    }

    private var sendenKnopf: some View {
        let aus = offeneAnhaenge || hochladend > 0 || m.sendet || m.belegt
        return Button { abschicken(sprache: ausSprache) } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(aus && umgebung.neu ? stil.leise : stil.aufSende)
                .frame(width: tastenMass, height: tastenMass)
                .background(Circle().fill(aus ? umgebung.neu ? stil.fl2 : Color.gray.opacity(0.5) : stil.sendefarbe))
                .eingabeTippflaeche(umgebung.neu)
        }
        .modifier(NeuerDruck(neu: umgebung.neu, ruhig: stil.wenigBewegung, blass: false))
        .disabled(aus && !m.schreibtMit) // dann sagt der Tipp, worauf die Nachricht wartet
        .accessibilityLabel("Senden")
        .transition(tastenWechsel)
    }

    // Mikrofon (Antonius 03.12.: „keine Sprachnachricht mehr, wenn ich schon im Chat bin“)
    private var aufnahmeHinweis: String {
        if mic.prueft { return "Diktat wird geprüft" }
        if !mic.bereit { return "Mikrofon startet …" }
        if umgebung.neu || !mic.halten { return "Pfeil sendet · Stopp zum Bearbeiten" }
        return "Loslassen zum Senden"
    }

    @ViewBuilder private func diktatTaste(_ titel: Label<Text, Image>) -> some View {
        if schriftstufe > .large {
            titel.labelStyle(.iconOnly).font(.system(size: 22, weight: .medium))
                .frame(width: 44, height: 44).contentShape(Rectangle())
        } else {
            titel.font(.caption.bold()).padding(.horizontal, 8).frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
    }

    private var verwerfenKnopf: some View {
        Button {
            druck.verwerfen()
            mic.abbrechen()
        } label: {
            diktatTaste(Label("Verwerfen", systemImage: "trash"))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var micKnopf: some View {
        ZStack {
            if umgebung.neu && mic.hoert && !mic.prueft {
                PegelRing(pegel: mic.pegel, ruhig: systemRuhe || stil.wenigBewegung)
            }
            Circle().fill(mic.hoert ? (mic.prueft ? Color.gray : Color.red) : stil.fl2)
            if mic.hoert {
                RoundedRectangle(cornerRadius: 3).fill(Color.white).frame(width: 12, height: 12)
            } else {
                Image(systemName: "mic").font(.system(size: 16, weight: .semibold)).foregroundColor(umgebung.neu ? stil.text : stil.leise)
            }
        }
        .frame(width: tastenMass, height: tastenMass)
        .scaleEffect(druck.aktiv ? 1.15 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: druck.aktiv)
        .contentShape(Circle())
        .eingabeTippflaeche(umgebung.neu)
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($mikroBeruehrt) { _, aktiv, _ in aktiv = true }
            .onChanged { wert in
                if umgebung.neu && wert.translation.width <= -64 {
                    druck.verwerfen()
                    mic.abbrechen()
                    return
                }
                guard druck.beginnen() else { return }
                druckStart = Date()
                druckStartetMic = false
                if mic.hoert { return }
                guard !m.belegt else { return }
                druckStartetMic = true
                diktatStarten()
            }
            .onEnded { wert in
                guard druck.loslassen() else { return }
                if umgebung.neu && wert.translation.width <= -64 {
                    mic.abbrechen()
                    return
                }
                if druckStartetMic {
                    if !umgebung.neu && mic.hoert && Date().timeIntervalSince(druckStart) > 0.45 {
                        mic.sendenNachStopp = true
                        mic.stop()
                    }
                    else { mic.halten = false }
                } else if mic.hoert { mic.stop(pruefen: true) }
            })
        .onChange(of: mikroBeruehrt) { aktiv in
            // Bei einer Systemunterbrechung kann onEnded ausbleiben.
            guard !aktiv, druck.aktiv else { return }
            druck = MikroDruck()
            // Hat er schon etwas gesagt, läuft die Aufnahme weiter wie nach dem Loslassen.
            if druckStartetMic && umgebung.neu && mic.text.isEmpty { mic.abbrechen() }
        }
        // Beim Prüfen die laufende Geste erhalten, auch wenn ein zweiter
        // Finger den Pfeil gedrückt hat. stop() ignoriert weitere Stopps.
        .disabled(!mic.hoert && m.belegt)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(mic.prueft)
        .accessibilityLabel(mic.hoert ? "Aufnahme stoppen" : "Diktieren")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            guard !druck.aktiv, !mikroBeruehrt, !mic.prueft, !verlassen else { return }
            if mic.hoert { mic.stop(pruefen: true) }
            else if !m.belegt && (!m.sendet || mic.abgegeben) {
                diktatStarten()
                mic.halten = false
            }
        }
        // Für VoiceOver, was sonst das Wischen nach links macht
        .accessibilityActions {
            if umgebung.neu && mic.hoert { Button("Diktat verwerfen") { diktatVerwerfen() } }
        }
        // Erst nach dem Stopp, sonst käme die Ansage mit in die Aufnahme.
        .onChange(of: mic.prueft) { an in if an && umgebung.neu { Ansage.sagen("Diktat wird geprüft") } }
        .transition(tastenWechsel)
    }

    private func diktatStarten() {
        guard !mic.abgegeben else { m.melden(ChatModell.mitschriftHinweis); return }
        guard mic.fassungen.isEmpty else { vergleichAuf = true; return }
        // In der alten Ansicht kann schon das Loslassen den Versand auslösen.
        diktatVergleich = umgebung.neu ? nil : diktatStand
        diktatOrt = DiktatFeld.Ort()
        fokus = false
        Vorleser.shared.stopp()
        mic.start(eingabefeld: umgebung.neu) { text, fehler in micFertig(text, fehler: fehler) }
    }

    /// Nur das Gesprochene geht weg. Der Entwurf von vorher steht noch da, denn Zwischenstände kommen nie hinein.
    private func diktatVerwerfen() {
        guard mic.hoert else { return }   // Im offenen Menü kann der Abschluss schon da sein, dann ist nichts mehr zu verwerfen.
        druck.verwerfen()
        mic.abbrechen()
        Ansage.sagen("Diktat verworfen")
    }

    // Den Entwurf und das gelieferte Diktat unverändert verbinden.
    private func mitDiktat(_ text: String, nach entwurf: String) -> String {
        DiktatFeld(entwurf: entwurf, ort: diktatOrt, diktat: text).text
    }

    /// Entwurf und laufendes Diktat, wie sie zusammen im Eingabefeld stehen. Das Diktat ist darin ein eigener Abschnitt:
    /// Jede neue Meldung ersetzt genau ihn, was er selbst davor oder dahinter schreibt, bleibt.
    private struct DiktatFeld: Equatable {
        /// Wo es im Entwurf steht. Vom Ende her gezählt, denn eine zurückgenommene Nachricht kommt vorn dazu.
        struct Ort: Equatable {
            var hinten = 0        // so viele Zeichen des Entwurfs stehen hinter dem Diktat
            var buendig = false   // er hat direkt davor geschrieben, dann kommt kein Leerzeichen von selbst dazu
            // Beim Tippen in den automatisch erzeugten Zwischenraum gehört
            // höchstens der letzte Abstand zur Anzeige. Innere Wortgrenzen
            // sind immer Teil des eingegebenen Texts.
            var anzeigeAbstand: Bool?
        }
        var entwurf: String
        var ort = Ort()
        var diktat = ""

        private var davor: String { String(entwurf.dropLast(ort.hinten)) }
        private var danach: String { String(entwurf.suffix(ort.hinten)) }
        private var bisDiktat: String {
            if let abstand = ort.anzeigeAbstand {
                return davor + (abstand && !diktat.isEmpty ? " " : "") + diktat
            }
            return ort.buendig ? davor + diktat : Self.verbinden(davor, diktat)
        }
        var text: String { bisDiktat + danach }

        static func verbinden(_ entwurf: String, _ text: String) -> String {
            guard let letztes = entwurf.last, let erstes = text.first else { return entwurf + text }
            let trennen = !letztes.isWhitespace && !erstes.isWhitespace && !",.;:!?…)".contains(erstes)
            return entwurf + (trennen ? " " : "") + text
        }

        // Ausschließlich den Abstand unmittelbar vor der Erkennung ausblenden.
        // So bleiben die Wörter im Entwurf auch nach Abbruch getrennt, egal
        // in wie vielen Änderungen die Tastatur den Text geschickt hat.
        private func vorDemDiktat(_ vorn: String) -> DiktatFeld {
            var direkt = DiktatFeld(entwurf: vorn + danach, ort: Ort(hinten: ort.hinten, buendig: true), diktat: diktat)
            guard ort.anzeigeAbstand != nil || bisDiktat != davor + diktat else { return direkt }
            guard vorn.last == " " else {
                // Er hat den Abstand gelöscht oder tippt direkt vor das erste
                // erkannte Wort. Ein späterer Abstand darf nur im zweiten Fall
                // wieder zum Diktat gehören.
                if vorn != davor { direkt.ort.anzeigeAbstand = false }
                return direkt
            }
            var feld = DiktatFeld(entwurf: String(vorn.dropLast()) + danach, ort: Ort(hinten: ort.hinten), diktat: diktat)
            if feld.bisDiktat != vorn + diktat {
                // Alle weiteren Leerzeichen sind ausdrücklich eingegeben.
                feld.ort.buendig = true
                feld.ort.anzeigeAbstand = true
            }
            return feld
        }

        /// Übernimmt, was er vor oder hinter das Diktat getippt hat. Danach ist `text` genau das.
        /// false: Er hat die erkannten Wörter selbst geändert. Dann bleibt hier alles, wie es war.
        mutating func tippen(_ neu: String) -> Bool {
            guard !diktat.isEmpty else { self = DiktatFeld(entwurf: neu); return true }
            let alt = text
            if neu == alt { return true }
            let kuerzer = neu.count < alt.count
            let dahinter = String(neu.dropFirst(bisDiktat.count)), vorn = String(neu.dropLast((diktat + danach).count))
            var hinten = DiktatFeld(entwurf: davor + dahinter, ort: ort, diktat: diktat)
            hinten.ort.hinten = dahinter.count
            let vorne = vorDemDiktat(vorn)
            // Bei Wiederholungen kann derselbe Text zu zwei Positionen passen.
            // Ohne Cursorposition keine davon als Diktat überschreiben.
            if hinten.text == neu {
                guard vorne.text != neu || hinten.ort.hinten == vorne.ort.hinten else { return false }
                // Beim Kürzen könnte die Tastatur auch einen Teil des Diktats
                // entfernt haben. Bleibt der alte Schluss bis hinein ins Diktat
                // gleich, ist nicht klar, welche Zeichen wirklich weg sollten.
                let schluss = dahinter.count + 1
                if kuerzer && alt.suffix(schluss) == neu.suffix(schluss) { return false }
                self = hinten
            } else if vorne.text == neu {
                // Spiegelbildlich am Anfang, z. B. „Nein Nein“ wird zu „Nein“.
                // Ohne die Auswahl im Feld lässt sich die Löschung nicht zuordnen.
                let anfang = vorn.count + 1
                if kuerzer && alt.prefix(anfang) == neu.prefix(anfang) { return false }
                self = vorne
            } else { return false }
            return true
        }
    }

    private var diktatFeld: DiktatFeld { DiktatFeld(entwurf: eingabe, ort: diktatOrt, diktat: mic.hoert ? mic.text : "") }

    /// Was im neuen Eingabefeld steht. Zwischenstände sind nur Anzeige, in den Entwurf kommt erst der Abschluss (micFertig).
    private var feldText: Binding<String> {
        guard mic.hoert else { return $eingabe }
        // Er tippt in das, was er sieht. Bis der Buchstabe ankommt, kann schon die nächste Meldung da sein.
        let gezeigt = diktatFeld
        // Abgewiesenes steht für einen Durchgang im Wert und geht dann wieder. Ohne diesen Wechsel ließe SwiftUI es im Feld stehen.
        let versuch = abgewiesen
        return Binding(get: { versuch ?? diktatFeld.text }, set: { feldAendern($0, gezeigt: gezeigt) })
    }

    /// Davor und dahinter schreibt er frei. Die erkannten Wörter ändert bis zum Abschluss nur die Erkennung, denn die nächste
    /// Meldung würde seine Fassung überschreiben. Tippt er hinein, läuft das Diktat weiter und ein Hinweis sagt, wie es geht.
    private func feldAendern(_ neu: String, gezeigt: DiktatFeld) {
        guard neu != gezeigt.text else { return }
        var stand = gezeigt
        let daneben = stand.tippen(neu)
        guard mic.hoert else {
            // Eben fertig geworden, das Feld zeigte noch den Stand davor: Der fertige Text gilt, sein Buchstabe kommt dazu.
            // Schon abgeschickt oder verworfen: Von dort kommt nichts zurück.
            var fertig = gezeigt
            fertig.diktat = mic.text
            if eingabe == gezeigt.text { eingabe = neu }
            else if daneben, eingabe == fertig.text { stand.diktat = mic.text; eingabe = stand.text }
            return
        }
        // Ein überholter Feldwert darf zwischenzeitlich eingetippten oder
        // zurückgeholten Text nicht ersetzen. Die Erkennung selbst darf weiterlaufen.
        guard daneben, eingabe == gezeigt.entwurf, diktatOrt == gezeigt.ort else {
            abgewiesen = neu
            abweisungen += 1
            fokus = false   // Der Cursor steht danach am Ende, die nächsten Buchstaben landeten sonst hinter dem Diktat.
            m.melden(aufnahmeHinweis, stumm: !mic.prueft)
            return
        }
        eingabe = stand.entwurf
        diktatOrt = stand.ort
    }

    private struct DiktatStand {
        let chat: String
        let ki: String
        let text: String
        let anhaenge: [UUID]

        func passt(zu anderer: DiktatStand?) -> Bool {
            guard let anderer else { return false }
            return chat == anderer.chat && ki == anderer.ki && anhaenge == anderer.anhaenge &&
                text.utf8.elementsEqual(anderer.text.utf8)
        }
    }

    private var diktatStand: DiktatStand? {
        guard !m.offeneSendung, !m.sendet, !m.belegt, !m.laedtHoch, m.kiSperrhinweis == nil,
              hochladend == 0, !offeneAnhaenge, !fotosAuf, !dateienAuf, !kameraAuf else { return nil }
        return DiktatStand(chat: m.id, ki: m.ki, text: mitLinks(eingabe), anhaenge: anhangEntwuerfe.map(\.id))
    }

    private func micFertig(_ text: String, fehler: String?) {
        let hatText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let direkt = mic.sendenNachStopp
        let unveraendert = direkt && diktatVergleich?.passt(zu: diktatStand) == true
        diktatVergleich = nil
        mic.sendenNachStopp = false
        if hatText {
            eingabe = mitDiktat(text, nach: eingabe)
            ausSprache = true
        }
        if umgebung.neu {
            entwurfFehler = fehler ?? (hatText ? nil : "Ich habe nichts verstanden. Dein Entwurf bleibt erhalten.")
            if fehler == nil, hatText, !direkt { Ansage.sagen("Diktat steht im Eingabefeld") }
        } else if let fehler {
            m.fehler = fehler
        }
        guard direkt, fehler == nil, hatText else { return }
        guard unveraendert else {
            let hinweis = m.belegt ? "Die Antwort läuft noch. Das Diktat bleibt im Entwurf." : "Diktat eingefügt. Bitte vor dem Senden prüfen."
            m.melden(m.kiSperrhinweis ?? hinweis)
            return
        }
        abschicken(sprache: true)
    }

    private func abschicken(sprache: Bool) {
        guard !m.schreibtMit else {
            m.melden(ChatModell.mitschriftHinweis)
            return
        }
        let t = mitLinks(eingabe)
        let mit = anhaenge
        guard mic.fassungen.isEmpty else { vergleichAuf = true; return }
        guard !(t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && mit.isEmpty), hochladend == 0 else { return }
        if let grund = m.kiSperrhinweis { m.melden(grund); return }
        if umgebung.neu {
            guard !m.sendet, !m.belegt, !offeneAnhaenge, !mic.hoert else { return }
            guard mit.count <= 10, t.utf16.count <= 20000 else {
                entwurfFehler = "Bitte höchstens 10 Anhänge und 20.000 Zeichen pro Nachricht senden."
                return
            }
            entwurfFehler = nil
        }
        // Ab hier gehört der Inhalt der Sendeblase (feste Kennung): Feld leeren, nie zweimal dieselbe Nachricht im Feld und in der Blase.
        guard let kennung = m.beginnen(t, anhaenge: mit, sprache: sprache, entwurf: GeteilterInhalt(links: links, infos: anhangInfos)) else { return }
        gesendetUm = Date()
        eingabe = ""
        ausSprache = false
        anhangEntwuerfe = []
        links = []
        anhangInfos = [:]
        Task { _ = await m.ausfuehren(kennung) }
    }

    // Angehängt, aber noch nicht gesendet: kleine Vorschau mit x
    @ViewBuilder private var anhangStreifen: some View {
        if umgebung.neu {
            let abstand: CGFloat = 8
            let hoehe: CGFloat = 48
            let spalten = Array(repeating: GridItem(.flexible(), spacing: abstand), count: 2)
            let anzahl = anhangEntwuerfe.count
            ScrollView(.vertical) {
                LazyVGrid(columns: spalten, spacing: abstand) {
                    ForEach(anhangEntwuerfe) { teil in
                        anhangKachel(teil, hoehe, abstand)
                    }
                }
            }
            // Eine volle Reihe und bei Bedarf den Anfang der nächsten zeigen.
            .frame(height: anzahl > spalten.count ? hoehe + 24 : hoehe)
            .scrollDisabled(anzahl <= spalten.count)
        } else {
            alterAnhangStreifen
        }
    }

    @ViewBuilder private func anhangKachel(_ teil: AnhangEntwurf, _ hoehe: CGFloat, _ abstand: CGFloat) -> some View {
        if let p = teil.pfad {
            let name = (p as NSString).lastPathComponent
            let ordner = (p as NSString).deletingLastPathComponent
            let medium = ChatParser.istBild(p) || ChatParser.istVideo(p)
            anhangPaar(name, "öffnen", hoehe, abstand, ordner: ordner, medium: medium, oeffnen: {
                entwurfsDateiOeffnen(teil)
            }, entfernen: {
                entwurfsDateiEntfernen(teil)
            }) {
                if ChatParser.istBild(p) {
                    HubaiBild(pfad: p, hoechstens: anhangPlatz(hoehe))
                } else if medium {
                    VideoVorschau(pfad: p, platz: anhangPlatz(hoehe)).id(Data(p.utf8))
                } else {
                    let sf = DateiHelfer.symbol(p)
                    KleineVorschau(pfad: p) { ViewThatFits(in: .vertical) {
                        VStack(spacing: 2) {
                            if ordner.isEmpty { Image(systemName: sf.0).foregroundColor(sf.1) }
                            Text(name).font(.caption2).lineLimit(1).truncationMode(.middle)
                            if !ordner.isEmpty {
                                Text(verbatim: ordner).font(.caption2).foregroundColor(stil.leise)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                        }
                        .padding(.horizontal, 2)
                        Image(systemName: sf.0).font(.system(size: 24)).foregroundColor(sf.1)
                    } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(stil.fl2)
                }
            }
        } else if let index = anhangEntwuerfe.firstIndex(where: { $0.id == teil.id }) {
            let nummer = index + 1
            let name = teil.datei?.lastPathComponent ?? "Medium"
            let aktion = teil.neuWaehlen ? "neu auswählen" : teil.fehler != nil ? "erneut hochladen" :
                (teil.bild == nil ? "wird geladen" : "wird hochgeladen, vergrößern")
            anhangPaar(name, aktion, hoehe, abstand, nummer: nummer, mitDetails: teil.datei != nil, gesperrt: teil.neuWaehlen, medium: teil.bild != nil, oeffnen: {
                guard let i = anhangEntwuerfe.firstIndex(where: { $0.id == teil.id && $0.pfad == nil }),
                      !anhangEntwuerfe[i].neuWaehlen,
                      anhangEntwuerfe[i].fehler == teil.fehler else { return }
                if teil.fehler != nil {
                    anhangEntwuerfe[i].fehler = nil
                    anhangEntwuerfe[i].zuGross = false
                    anhaengeLaden([teil])
                } else if anhangEntwuerfe[i].bild != nil {
                    fokus = false
                    lokaleSeite = anhangEntwuerfe.prefix(i).compactMap { $0.bild }.count
                    lokaleBilder = anhangEntwuerfe.compactMap { $0.bild }
                }
            }, entfernen: {
                anhangLeser[teil.id]?.cancel()
                anhangEntwuerfe.removeAll { $0.id == teil.id }
            }) {
                ZStack {
                    if let bild = teil.bild {
                        let g = HubaiBild.passend(bild.size, in: anhangPlatz(hoehe))
                        Image(uiImage: bild).resizable().frame(width: g.width, height: g.height)
                            .clipShape(RoundedRectangle(cornerRadius: min(12, min(g.width, g.height) / 4), style: .continuous))
                    } else { stil.fl2 }
                    VStack(spacing: 1) {
                        if teil.fehler != nil {
                            HStack(spacing: 2) {
                                Image(systemName: teil.neuWaehlen ? "exclamationmark.triangle.fill" : "arrow.clockwise.circle.fill").font(.system(size: 22))
                                Text(verbatim: String(nummer)).font(.system(size: 15, weight: .bold)).monospacedDigit()
                            }
                            .fixedSize().padding(.leading, 2).padding(.trailing, 6).padding(.vertical, 2)
                            .foregroundColor(.white).background(Color(red: 0.72, green: 0.09, blue: 0.16), in: Capsule())
                            .layoutPriority(1)
                        } else {
                            ProgressView().padding(5).background(.thinMaterial, in: Circle())
                        }
                        if teil.datei != nil, teil.bild == nil {
                            Text(name).font(.caption2).lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
            }
        }
    }

    private func anhangPaar<Inhalt: View>(_ name: String, _ aktion: String, _ hoehe: CGFloat, _ abstand: CGFloat,
                                          ordner: String = "", nummer: Int? = nil, mitDetails: Bool = true, gesperrt: Bool = false, medium: Bool = false,
                                          oeffnen: @escaping () -> Void, entfernen: @escaping () -> Void,
                                          @ViewBuilder inhalt: () -> Inhalt) -> some View {
        let platz = nummer.map { "Anhang \($0), " } ?? ""
        let bezeichnung = platz + (ordner.isEmpty ? name : "\(name), Ordner \(ordner)")
        let ecke: CGFloat = medium ? 0 : 12
        // Bilder und Videos stehen im eigenen Format, das x klein und rund an der Ecke oben rechts (Antonius 25.12.).
        // Seine Tippfläche liegt neben dem Bild und reicht nur oben an der Ecke 10 Punkte hinein. Sonst öffnet jeder Tipp auf das Bild.
        return HStack(spacing: medium ? -10 : abstand) {
            Button(action: oeffnen) {
                Group {
                    if medium {
                        inhalt().frame(minWidth: 54, minHeight: hoehe, maxHeight: hoehe, alignment: .topTrailing)
                    } else {
                        inhalt().frame(width: 64, height: hoehe)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: ecke))
                .contentShape(Rectangle())
            }
            .accessibilityLabel("\(bezeichnung), \(aktion)")
            .disabled(gesperrt)
            .contextMenu {
                if mitDetails {
                    Button {
                        dateiDetails = DateiDetails(name: name, ordner: ordner)
                    } label: { Label("Dateidetails", systemImage: "info.circle") }
                }
            }
            Button(role: .destructive, action: entfernen) {
                entfernenZeichen(medium)
                    .frame(width: 48, height: hoehe, alignment: medium ? .topLeading : .center)
                    .contentShape(EntfernenFlaeche(ueber: medium ? 10 : 0))
            }
            .accessibilityLabel("\(bezeichnung) entfernen")
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: 12).fill(medium ? Color.clear : stil.fl2))
    }

    @ViewBuilder private func entfernenZeichen(_ medium: Bool) -> some View {
        if medium {
            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.7)))
        } else {
            Image(systemName: "xmark.circle.fill").font(.system(size: 22)).foregroundColor(stil.leise)
        }
    }

    private func anhangPlatz(_ hoehe: CGFloat) -> CGSize { CGSize(width: 82, height: hoehe) }

    private func entwurfsDateiOeffnen(_ teil: AnhangEntwurf) {
        guard let p = teil.pfad, anhangEntwuerfe.contains(where: {
            $0.id == teil.id && $0.pfad?.utf8.elementsEqual(p.utf8) == true
        }) else { return }
        let bilder = anhangEntwuerfe.filter { $0.pfad.map(ChatParser.istBild) == true }
        if let i = bilder.firstIndex(where: { $0.id == teil.id }) {
            vollbild = VollbildAuswahl(pfade: bilder.compactMap(\.pfad), start: i)
        } else { umgebung.oeffnen(HubaiAPI.dateiURL(p)) }
    }

    private func entwurfsDateiEntfernen(_ teil: AnhangEntwurf) {
        guard let p = teil.pfad, let i = anhangEntwuerfe.firstIndex(where: {
            $0.id == teil.id && $0.pfad?.utf8.elementsEqual(p.utf8) == true
        }) else { return }
        anhangEntwuerfe.remove(at: i)
        if !anhaenge.contains(where: { $0.utf8.elementsEqual(p.utf8) }) {
            anhangInfos.removeValue(forKey: Data(p.utf8))
        }
    }

    private var alterAnhangStreifen: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(anhangEntwuerfe) { teil in
                  if let p = teil.pfad {
                    ZStack(alignment: .topTrailing) {
                        vorschau(p).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .onTapGesture {
                                guard umgebung.neu else { return }
                                entwurfsDateiOeffnen(teil)
                            }
                        Button { entwurfsDateiEntfernen(teil) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.6)))
                        }
                        .padding(4)
                        .accessibilityLabel("Entfernen")
                    }
                  }
                }
                if hochladend > 0 {
                    ProgressView().frame(width: 64, height: 64).background(RoundedRectangle(cornerRadius: 12).fill(stil.fl2))
                }
            }
            .padding(.horizontal, 2)
        }
    }

    @ViewBuilder private func vorschau(_ p: String) -> some View {
        if ChatParser.istBild(p) {
            HubaiBild(pfad: p, fuellen: true)
        } else {
            let sf = DateiHelfer.symbol(p)
            KleineVorschau(pfad: p) { VStack(spacing: 2) {
                Image(systemName: sf.0).font(.title3).foregroundColor(sf.1)
                Text((p as NSString).pathExtension.uppercased()).font(.caption2.weight(.semibold)).foregroundColor(stil.leise)
            } }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(stil.fl2)
        }
    }

    static func stempel() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"; return f.string(from: Date()) }

    // Auch laufende und fehlgeschlagene Anhänge belegen ihren Platz bis zum
    // Entfernen. Eine weitere Auswahl nur vollständig übernehmen.
    private var freieAnhangplaetze: Int {
        umgebung.neu ? max(0, 10 - anhangEntwuerfe.count) : 10
    }

    private func hatAnhangplatz(_ anzahl: Int = 1) -> Bool {
        let frei = freieAnhangplaetze
        guard umgebung.neu, anzahl > frei else { return true }
        let text = frei == 0 ? "Schon 10 Anhänge. Entferne zuerst einen." :
            "Nichts hinzugefügt. Noch \(frei) \(frei == 1 ? "Platz" : "Plätze") frei."
        m.melden(text)
        return false
    }

    private func bildAnhaengen(_ bild: UIImage) {
        auswahlAnhaengen([AnhangEntwurf(bild: bild)])
    }

    private func auswahlAnhaengen(_ neu: [AnhangEntwurf]) {
        guard !neu.isEmpty, hatAnhangplatz(neu.count) else { return }
        anhangEntwuerfe.append(contentsOf: neu)
        anhaengeLaden(neu)
    }

    private func anhangLesen(_ id: UUID, _ lesen: @escaping @Sendable () async throws -> Data) async throws -> Data {
        let job = Task.detached(priority: .userInitiated, operation: lesen)
        anhangLeser[id] = job
        defer { anhangLeser[id] = nil }
        return try await job.value
    }

    private func anhaengeLaden(_ teile: [AnhangEntwurf]) {
        let dateiImport = teile.contains { $0.datei != nil }
        if dateiImport { hochladend += 1; m.laedtHoch = true }
        Task {
            defer {
                if dateiImport { hochladend -= 1; m.laedtHoch = hochladend > 0 }
            }
            for teil in teile {
                guard anhangEntwuerfe.contains(where: { $0.id == teil.id && $0.pfad == nil }) else { continue }
                do {
                    let pfad: String
                    if let u = teil.datei {
                        let zugriff = u.startAccessingSecurityScopedResource()
                        defer { if zugriff { u.stopAccessingSecurityScopedResource() } }
                        let daten = try await anhangLesen(teil.id) { try AnhangImport.lesen(u) }
                        guard anhangEntwuerfe.contains(where: { $0.id == teil.id }) else { continue }
                        pfad = try await HubaiAPI.hochladen(daten, name: u.lastPathComponent, kennung: teil.id)
                    } else {
                        pfad = try await fotoLaden(teil)
                    }
                    guard !pfad.isEmpty else { throw URLError(.badServerResponse) }
                    guard let i = anhangEntwuerfe.firstIndex(where: { $0.id == teil.id && $0.pfad == nil }) else { continue }
                    guard !anhaenge.contains(where: { $0.utf8.elementsEqual(pfad.utf8) }) else {
                        anhangEntwuerfe[i].fehler = "Dieser Anhang ist schon im Entwurf."
                        continue
                    }
                    anhangEntwuerfe[i] = AnhangEntwurf(id: teil.id, pfad: pfad)
                    if teil.datei != nil { UINotificationFeedbackGenerator().notificationOccurred(.success) }
                } catch {
                    guard let i = anhangEntwuerfe.firstIndex(where: { $0.id == teil.id && $0.pfad == nil }) else { continue }
                    anhangEntwuerfe[i].fehler = teil.datei.map { "\($0.lastPathComponent) – \(error.localizedDescription)" }
                        ?? (error as? AnhangImport)?.errorDescription
                        ?? "Anhang konnte nicht geladen werden."
                    let fehler = error as NSError
                    if fehler.domain == "Hubai", fehler.code == 409 {
                        anhangEntwuerfe[i].fehler = "Bitte entferne diesen Anhang und wähle ihn neu aus."
                        anhangEntwuerfe[i].neuWaehlen = true
                    }
                    if let grund = error as? AnhangImport {
                        anhangEntwuerfe[i].zuGross = grund == .zuGross
                        Ansage.sagen("Anhang \(i + 1). " + grund.localizedDescription)
                    }
                }
            }
        }
    }

    private func fotoLaden(_ teil: AnhangEntwurf) async throws -> String {
        let video = teil.quelle?.supportedContentTypes.contains { $0.conforms(to: .movie) } ?? false
        var roh = teil.daten
        if roh == nil, let quelle = teil.quelle {
            if video {
                roh = try await anhangLesen(teil.id) {
                    guard let film = try await quelle.loadTransferable(type: AnhangVideo.self) else {
                        throw URLError(.cannotDecodeContentData)
                    }
                    return try film.ergebnis.get()
                }
            } else {
                roh = try await quelle.loadTransferable(type: Data.self)
            }
        }
        let original = roh
        let (daten, klein) = try await Task.detached(priority: .userInitiated) { () throws -> (Data, UIImage?) in
            let bild = video ? nil : (teil.bild ?? original.flatMap { UIImage(data: $0) })
            guard let daten = teil.daten ?? (video ? original : bild?.jpegData(compressionQuality: 0.85)),
                  !daten.isEmpty else { throw URLError(.cannotDecodeContentData) }
            try AnhangImport.pruefe(daten.count)
            return (daten, bild?.preparingThumbnail(of: CGSize(width: 720, height: 720)) ?? bild)
        }.value
        guard let i = anhangEntwuerfe.firstIndex(where: { $0.id == teil.id && $0.pfad == nil }) else { throw CancellationError() }
        anhangEntwuerfe[i].daten = daten
        anhangEntwuerfe[i].bild = klein
        let kennung = String(teil.id.uuidString.prefix(8))
        let name = anhangEntwuerfe[i].medienname
            ?? ((video ? "Video " : "Foto ") + Self.stempel() + "-" + kennung + (video ? ".mov" : ".jpg"))
        anhangEntwuerfe[i].medienname = name
        return try await HubaiAPI.hochladen(daten, name: name, kennung: teil.id)
    }

    private func fotoHochladen(_ item: PhotosPickerItem) async {
        do {
            guard var daten = try await item.loadTransferable(type: Data.self) else { return }
            let istVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
            var endung = istVideo ? "mov" : "jpg"
            if !istVideo, let b = UIImage(data: daten), let j = b.jpegData(compressionQuality: 0.85) { daten = j } else if !istVideo { endung = "heic" }
            await hochladenDaten(daten, name: (istVideo ? "Video " : "Foto ") + ChatAnsicht.stempel() + "." + endung)
        } catch {
            if umgebung.neu { entwurfFehler = error.localizedDescription }
            else { m.fehler = error.localizedDescription }
        }
    }

    private func dateiHochladen(_ u: URL) async {
        let zugriff = u.startAccessingSecurityScopedResource()
        defer { if zugriff { u.stopAccessingSecurityScopedResource() } }
        do {
            let daten = try await Task.detached { try Data(contentsOf: u) }.value
            await hochladenDaten(daten, name: u.lastPathComponent)
        } catch {
            if umgebung.neu { entwurfFehler = error.localizedDescription }
            else { m.fehler = error.localizedDescription }
        }
    }

    /// In die Ablage (Eingang), dann als Anhang an die nächste Nachricht (kein Pfad im Text)
    private func hochladenDaten(_ daten: Data, name: String) async {
        hochladend += 1
        m.laedtHoch = true
        defer { hochladend -= 1; m.laedtHoch = hochladend > 0 }
        do {
            let pfad = try await HubaiAPI.hochladen(daten, name: name)
            guard !pfad.isEmpty else { throw URLError(.badServerResponse) }
            if !anhaenge.contains(where: { $0.utf8.elementsEqual(pfad.utf8) }) { anhangEntwuerfe.append(AnhangEntwurf(pfad: pfad)) }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            if umgebung.neu { entwurfFehler = error.localizedDescription }
            else { m.fehler = error.localizedDescription }
        }
    }
}

struct AuswahlTextEintrag: Identifiable {
    let id = UUID()
    let text: String
}

/// Antwort, die gerade entsteht: Text läuft weich nach, statt in Sprüngen zu kommen (H5)
struct LiveAntwort: View {
    let text: String
    let stil: ChatStil
    let aktionen: ChatAktionen
    @State private var sichtbar = 0
    private let takt = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    var body: some View {
        let t = String(text.prefix(sichtbar))
        AntwortInhalt(text: t, stil: stil, aktionen: aktionen, live: true)
        .onReceive(takt) { _ in
            let n = text.count
            if sichtbar > n { sichtbar = n }
            guard sichtbar < n else { return }
            sichtbar = min(n, sichtbar + max(3, (n - sichtbar) / 8))
        }
        .onAppear { sichtbar = max(0, text.count - 40) }
    }
}

/// Ruhige Wellenform in der eigenen Blase, solange hubai eine Sprachnachricht noch mitschreibt
private struct SprachWelle: View {
    let ruhig: Bool
    let farbe: Color
    private static let hoehen: [CGFloat] = [6, 11, 17, 9, 14, 20, 12, 7, 15, 19, 10, 16, 8, 13, 6]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15, paused: ruhig)) { zeit in
            HStack(spacing: 3) {
                ForEach(Self.hoehen.indices, id: \.self) { i in
                    Capsule().frame(width: 3, height: hoehe(i, zeit.date.timeIntervalSinceReferenceDate))
                }
            }
        }
        .frame(height: 20)
        .foregroundColor(farbe)
        .accessibilityHidden(true)
    }

    private func hoehe(_ i: Int, _ zeit: TimeInterval) -> CGFloat {
        ruhig ? Self.hoehen[i] : Self.hoehen[i] * CGFloat(0.65 + 0.35 * sin(zeit * 6 + Double(i) * 0.9))
    }
}

/// Ring um die Aufnahmetaste, so weit wie die Stimme laut ist. Bleibt in der Tippfläche und nimmt keine Tipps an.
private struct PegelRing: View {
    let pegel: Double
    let ruhig: Bool

    var body: some View {
        let laut: CGFloat = ruhig ? 0 : CGFloat(min(max(pegel, 0), 1))
        Circle().stroke(Color.red.opacity(0.45), lineWidth: 2)
            .scaleEffect(1 + laut * 0.28)
            .animation(ruhig ? nil : .easeOut(duration: 0.12), value: laut)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Hält beim Diktieren das Ende im Eingabefeld sichtbar. SwiftUI kann ein Textfeld nicht selbst blättern, darum sucht diese
/// leere Ansicht dahinter das UITextView davor. Findet sie es nicht, steht trotzdem alles im Feld und er blättert von Hand.
private struct FeldEnde: UIViewRepresentable {
    /// nil: kein Diktat. Auch dieser Wechsel zählt, denn dann steht der fertige Text im Feld.
    let diktat: String?

    func makeUIView(context: Context) -> Marke {
        let marke = Marke()
        marke.isUserInteractionEnabled = false
        return marke
    }

    func updateUIView(_ marke: Marke, context: Context) {
        guard marke.diktat != diktat else { return }
        marke.diktat = diktat
        marke.faellig = true
        // Gleich beim Umbruch, damit nichts springt, und einmal danach, falls das Feld seinen Text erst dann hat.
        marke.setNeedsLayout()
        DispatchQueue.main.async { marke.blaettern(); marke.faellig = false }
    }

    final class Marke: UIView {
        var diktat: String?
        var faellig = false
        private weak var gefunden: UITextView?

        override func layoutSubviews() {
            super.layoutSubviews()
            if faellig || diktat != nil { blaettern() }
        }

        func blaettern() {
            guard let feld = textfeld, !feld.isTracking, !feld.isDecelerating else { return }
            feld.layoutIfNeeded()
            let laenge = feld.text.utf16.count
            // Schreibt er gerade selbst, bleibt sein Cursor im Blick, sonst das Ende.
            let stelle = feld.isFirstResponder ? feld.selectedRange : NSRange(location: max(0, laenge - 1), length: min(1, laenge))
            UIView.performWithoutAnimation { feld.scrollRangeToVisible(stelle) }
        }

        private var textfeld: UITextView? {
            if let gefunden, gefunden.window != nil { return gefunden }
            // Nur im eigenen Bildschirm: Im selben Fenster können Blätter mit fremden Feldern darüber liegen.
            var halter: UIResponder? = self
            while let h = halter, !(h is UIViewController) { halter = h.next }
            guard let bildschirm = (halter as? UIViewController)?.viewIfLoaded else { return nil }
            var offen: [UIView] = [bildschirm]
            while let v = offen.popLast() {
                if let t = v as? UITextView, t.isEditable, t.convert(t.bounds, to: self).intersects(bounds) {
                    gefunden = t
                    return t
                }
                // In einer Blätterfläche steht es nie, dort liegt der womöglich lange Verlauf.
                if !(v is UIScrollView) { offen += v.subviews }
            }
            return nil
        }
    }
}

/// Sprache.gesamt() liefert für dieselbe Aufnahme jeweils den gesamten Text.
/// Keine Abschnittsgrenzen aus den Wörtern ableiten und keine Fassungen addieren.
private struct DiktatAnzeige {
    private var stand = ""
    private var original = ""
    private var unklar = false
    private var liveKonflikt = false
    private var abweichendeVorschau: String?
    // Nach dem Stoppen kommen häufig der Satzpunkt oder die letzten Wörter
    // nach. Nur einen eindeutigen Abschluss zulassen, nie eine Ersetzung.
    private func sauberErgaenzt(_ ende: String) -> Bool {
        guard !liveKonflikt, abweichendeVorschau == nil, !unklar, let basis = pruefBasis, !basis.isEmpty else { return false }
        let alt = basis.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ende.hasPrefix(alt) else { return false }
        let rest = ende.dropFirst(alt.count)
        guard rest == "." || rest.first?.isWhitespace == true else { return false }
        if rest != "." {
            guard !Self.kritisch(alt, ende) else { return false }
            for token in rest.split(whereSeparator: { !$0.isLetter }) {
                let w = token.lowercased()
                if Self.verneinungen.contains(w) || Self.zahlwort(w) || Self.einheiten.contains(w) { return false }
            }
            guard !rest.contains(where: { $0.isNumber || $0.isSymbol }) else { return false }
        }
        // Keine abweichende oder abgeschnittene Prüfvorschau verwerfen.
        return fassungen.allSatisfy { Self.passt($0, zwischen: alt, und: ende) }
    }
    private static func passt(_ fassung: String, zwischen basis: String, und ende: String) -> Bool {
        func ganz(_ anfang: String, in text: String) -> Bool {
            guard text.hasPrefix(anfang) else { return false }
            let rest = text.dropFirst(anfang.count)
            return rest.isEmpty || rest == "." || rest.first?.isWhitespace == true
        }
        let teil = fassung.trimmingCharacters(in: .whitespacesAndNewlines)
        return ganz(basis.trimmingCharacters(in: .whitespacesAndNewlines), in: teil)
            && ganz(teil, in: ende.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    private var pruefBasis: String?
    // Nur vor dem Stopp filtern. Gewöhnliche Wortkorrekturen laufen still mit.
    private static let verneinungen: Set<String> = [
        "nicht", "nichts", "nie", "niemals", "nein", "ohne", "niemand", "weder", "keinesfalls",
        "kein", "keine", "keinen", "keinem", "keiner", "keines"
    ]
    // Nur ein Erkennungshinweis. Aus Zahlwörtern nie selbst Werte ableiten.
    private static let zahlEnden = [
        "null", "eins", "zwei", "zwo", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun",
        "zehn", "elf", "zwölf", "zwanzig", "dreißig", "dreissig", "vierzig", "fünfzig", "sechzig",
        "siebzig", "achtzig", "neunzig", "hundert", "tausend", "million", "millionen", "milliarde",
        "milliarden", "billion", "billionen"
    ]
    private static let einheiten: Set<String> = [
        "g", "mg", "kg", "µg", "ml", "cl", "l", "mm", "cm", "km", "m", "h", "min", "sek",
        "gramm", "milligramm", "mikrogramm", "kilogramm", "kilo", "liter", "milliliter",
        "meter", "zentimeter", "millimeter", "kilometer", "prozent", "stunde", "stunden",
        "minute", "minuten", "sekunde", "sekunden", "euro", "euros", "eur", "cent", "cents",
        "dollar", "franken", "pfund", "usd", "gbp", "chf", "yen"
    ]
    private static let artikel: Set<String> = ["ein", "eine", "einen", "einer", "einem", "eines"]
    private static func zahlwort(_ w: String) -> Bool {
        if ["halb", "halbe", "halben", "viertel"].contains(w) { return true }
        guard let ende = zahlEnden.first(where: { w.hasSuffix($0) }) else { return false }
        let davor = w.dropLast(ende.count)
        return davor.isEmpty || davor.hasSuffix("und") || davor.hasSuffix("hundert") ||
            davor.hasSuffix("tausend") || ["hundert", "tausend", "zehn"].contains(ende)
    }
    private static func kritisch(_ alt: String, _ neu: String) -> Bool {
        guard !alt.isEmpty, alt != neu else { return false }
        let bindung: Set<String> = ["im","am","in","für","die","der","den","das","einem","einer","alle","jeden","jede","jedes"]
        let zeitraum: Set<String> = ["tag","tage","tagen","woche","wochen","monat","monate","monaten",
                "quartal","quartale","quartalen","jahr","jahre","jahren","sekunde","sekunden","minute","minuten","stunde","stunden","nacht","nächte","werktag","werktage","werktagen"]
        let bezuege: Set<String> = ["pro","je","per","stündlich","täglich","wöchentlich",
                "monatlich","jährlich","jährl","monatl","einmalig","zweimal","dreimal","halbjährlich","vierteljährlich"]
        // Zuerst Dezimal- und Gruppentrennzeichen an beide Ziffern binden,
        // sonst könnte die Satzzeichenbereinigung einen Wert verändern.
        func zahlzeichen(_ text: String) -> String {
            text.replacingOccurrences(of: #"(?<=\d)\s*([.,])\s*(?=\d)"#, with: "$1", options: .regularExpression)
        }
        // Satzzeichen zwischen den Wörtern dürfen beim Weitersprechen
        // nachrücken. Dezimalstellen und Einheiten bleiben Teil des Wortes.
        func satz(_ text: String) -> String {
            text.replacingOccurrences(of: #"[.,!?;:…]+(?=\s|$)"#, with: "", options: .regularExpression)
        }
        func norm(_ text: String) -> String {
            zahlzeichen(text)
                .replacingOccurrences(of: #"(?i)\bhub\s*ai\b"#, with: "Hubai", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)\btest\s*flight\b"#, with: "TestFlight", options: .regularExpression)
                .replacingOccurrences(of: #"\s*[/⁄∕]\s*"#, with: " / ", options: .regularExpression)        }
        let links = norm(alt), rechts = norm(neu)
        let direkt = rechts.hasPrefix(links) && rechts.dropFirst(links.count).first?.isWhitespace == true
        let vorher = direkt ? links : satz(links)
        let jetzt = direkt ? rechts : satz(rechts)
        if vorher == jetzt { return false }
        if !vorher.isEmpty, jetzt.hasPrefix(vorher), jetzt.dropFirst(vorher.count).first?.isWhitespace == true {
            let beginn = vorher.lastIndex(where: { $0.isWhitespace }).map { vorher.index(after: $0) } ?? vorher.startIndex
            let ende = vorher[beginn...]
            // Ein neuer Satz bezieht sich nicht automatisch auf frühere Zahlen.
            let grenze = rechts.dropFirst(vorher.count)
            if grenze.first.map({ ".!?…".contains($0) }) == true,
               grenze.dropFirst().first?.isWhitespace == true { return false }
            if direkt && alt.last.map({ ".!?…".contains($0) }) == true { return false }
            let zusatzText = jetzt.dropFirst(vorher.count)
            let neueWorte = zusatzText.split(whereSeparator: { $0.isWhitespace })
            guard let zusatz = neueWorte.first else { return false }
            // Der Bezug kann auf mehrere Teilmeldungen verteilt sein. Mehrere
            // neue Wörter und den Übergang zum bisherigen Satz einbeziehen.
            let einheit = einheiten.contains(wort(ende)) || ende.contains(where: { $0.isNumber || "€$£¥%".contains($0) })
            let grenzen = neueWorte.map(wort)
            let rate = bezuege.contains(wort(zusatz)) || zusatz.first == "/" ||
                (grenzen.prefix(3).contains { zeitraum.contains($0) } &&
                    (bindung.contains(wort(ende)) || bindung.contains(wort(zusatz))))
            let anteil = grenzen.first.map { ["prozent","prozente","promille","prozentpunkte"].contains($0) } == true ||
                zusatz.first == "%" || zusatz.first == "‰"
            if rate || anteil {
                if einheit || zahlwort(wort(ende)) { return true }
                // Ein mehrteiliger Bezug darf im vorherigen Teilergebnis beginnen.
                if bindung.contains(wort(ende)) {
                    let davor = vorher[..<beginn].split(whereSeparator: { $0.isWhitespace }).last
                    if let davor, einheiten.contains(wort(davor)) || davor.contains(where: { $0.isNumber || "€$£¥%".contains($0) }) { return true }
                }
            }
            guard ende.contains(where: { $0.isNumber }) || zahlwort(wort(ende)) || artikel.contains(wort(ende)) else { return false }
            return zusatz.contains(where: { $0.isNumber }) || zahlwort(wort(zusatz)) ||
                zusatz.first.map { ",.:/%+-−".contains($0) } == true || ["komma", "punkt"].contains(wort(zusatz))
        }
        func merkmale(_ text: String) -> [String] {
            let normal = text
            let teile = normal.split(whereSeparator: { $0.isWhitespace })
            var signatur: [String] = []
            // Nur die Angabe mit Einheit und möglichem Bezug vergleichen.
            // Eine Korrektur im restlichen Satz verändert die Menge nicht.
            let bezug: Set<String> = ["/","pro","je","per","am","im","alle","jeden","jede","jedes","in","für"]
            let worte = teile.map(wort)
            for (i, teil) in teile.enumerated() {
                let w = worte[i]
                let istEinheit = einheiten.contains(w) || w == "uhr" || w == "promille"
                let menge = teil.contains(where: { $0.isNumber || "€$£¥%‰".contains($0) }) ||
                    zahlwort(w) || (istEinheit && i > 0 && artikel.contains(worte[i-1]))
                if menge {
                    var start = i
                    if i > 0 && (["-", "−", "+", "minus", "plus"].contains(worte[i-1]) || (istEinheit && artikel.contains(worte[i-1]))) {
                        start -= 1
                    }
                    var ende = i + 1
                    if ende < teile.count, einheiten.contains(worte[ende]) || (ende + 1 < teile.count && worte[ende+1] == "/") || ["uhr","promille","%","€","$","£","¥"].contains(worte[ende]) {
                        ende += 1
                    }
                    if ende < teile.count {
                        let beginn = worte[ende]
                        if bezug.contains(beginn) || bindung.contains(beginn) {
                            // Artikel, Zahlwörter und Einheit gehören zum selben Bezug.
                            // Hinter der Zeiteinheit beginnt wieder normaler Freitext.
                            let ab = ende + 1
                            if let zeit = (ab..<min(ab + 5, worte.count)).first(where: { zeitraum.contains(worte[$0]) }) {
                                ende = zeit + 1
                            } else if bezug.contains(beginn) && ab < worte.count {
                                ende = ab + 1
                                if ende < teile.count && (artikel.contains(worte[ab]) || ["der", "dem", "die", "den"].contains(worte[ab]) || zahlwort(worte[ab]) || teile[ab].contains(where: { $0.isNumber })) {
                                    ende += 1
                                }
                            }
                        } else if bezuege.contains(beginn) || zeitraum.contains(beginn) {
                            ende += 1
                        }
                    }
                    let ausdruck = teile[start..<ende].joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ".,!?;:…"))
                    signatur.append("Menge " + ausdruck)
                }
                for token in teil.split(whereSeparator: { !$0.isLetter }) {
                    let klein = token.lowercased()
                    if verneinungen.contains(klein) { signatur.append(klein) }
                }
            }
            return signatur
        }
        return merkmale(links) != merkmale(rechts)
    }

    private static func wort(_ s: Substring) -> String {
        let w = String(s).trimmingCharacters(in: .punctuationCharacters)
        return w.isEmpty ? String(s) : w.lowercased()
    }

    // Nur vollständige Wörter vergleichen. Zeichen innerhalb von Beträgen,
    // Vorzeichen und Einheiten bleiben unverändert, auch bei Leerzeichen.
    private func ergaenzt(_ neu: String) -> Bool {
        if stand.isEmpty { return true }
        let beide = stand + " " + neu
        let streng = beide.contains { $0.isNumber || $0.isSymbol } ||
            beide.split(whereSeparator: { !$0.isLetter }).contains { teil in
                let klein = teil.lowercased()
                return Self.zahlwort(klein) || Self.einheiten.contains(klein) || Self.artikel.contains(klein)
            }
        func teile(_ s: String) -> [String] {
            s.split(whereSeparator: { $0.isWhitespace }).map { token in
                let original = String(token)
                guard !streng else { return original }
                let ohneSatzende = original.trimmingCharacters(in: CharacterSet(charactersIn: ".,!?…"))
                guard !ohneSatzende.isEmpty, ohneSatzende.allSatisfy({ $0.isLetter }) else { return original }
                return ohneSatzende.lowercased()
            }
        }
        let alt = teile(stand), jetzt = teile(neu)
        guard jetzt.count > alt.count else { return false }
        var i = 0
        for wort in jetzt {
            if i < alt.count && alt[i] == wort {
                i += 1
            } else if streng {
                // Keine Einheit, Ziffer oder weitere Mengenangabe erraten.
                guard ["nein", "nicht"].contains(wort.lowercased()) else { return false }
            } else if !wort.allSatisfy({ $0.isLetter }) {
                return false
            }
        }
        return i == alt.count
    }

    // Beide Originale getrennt vom versendbaren Entwurf aufbewahren.
    // Auch nach einer kompatiblen Ergänzung kann sich der Sinn geändert haben.
    private(set) var fassungen: [String] = []
    // Ab Stopp, Pfeil oder erster Prüfvorschau bleibt der Wortlaut vor der
    // Prüfung fest. Eine leere Aufnahme bekommt die erste gelieferte Fassung.
    mutating func pruefungBeginnen() {
        if pruefBasis == nil { pruefBasis = original }
        if !fassungen.isEmpty && !original.isEmpty { vergleichen(original) }
    }

    private mutating func vergleichen(_ neu: String) {
        guard !neu.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let basis = pruefBasis ?? original
        if basis.isEmpty {
            pruefBasis = neu
            return
        }
        guard basis != neu || !fassungen.isEmpty else { return }
        if !fassungen.contains(basis) { fassungen.append(basis) }
        if !fassungen.contains(neu) { fassungen.append(neu) }
        // Erste Abweichung und die jüngsten Varianten inklusive Abschluss.
        // Ein langes Diktat braucht nie für jedes Wort eine vollständige Kopie.
        while fassungen.count > 6 {
            // Die Speichergrenze darf einen früheren Widerspruch nicht
            // aus der Versandentscheidung entfernen.
            if pruefBasis != nil && abweichendeVorschau == nil {
                abweichendeVorschau = fassungen.first { !Self.passt($0, zwischen: basis, und: neu) }
            }
            guard let i = fassungen.indices.dropFirst(2).first(where: {
                fassungen[$0] != basis && fassungen[$0] != neu && fassungen[$0] != stand && fassungen[$0] != abweichendeVorschau
            }) else { break }
            fassungen.remove(at: i)
        }
    }

    mutating func beimWechsel(_ ergebnis: String) -> String {
        vergleichen(ergebnis)
        let neu = ergebnis.trimmingCharacters(in: .whitespacesAndNewlines)
        return !neu.isEmpty && ergaenzt(neu) ? neu : stand
    }

    mutating func empfangen(_ d: [String: Any]) -> String {
        let roh = d["text"] as? String ?? ""
        let neu = roh.trimmingCharacters(in: .whitespacesAndNewlines)
        let ende = d["fertig"] as? Bool == true
        let unterbrochen = d["unterbrochen"] as? Bool == true
        let wartet = d["prueft"] as? Bool == true
        if wartet { pruefungBeginnen() }
        guard d["art"] as? String == "mic", !neu.isEmpty else {
            if ende || unterbrochen || d["fehler"] != nil { unklar = true }
            return stand
        }
        if ende && !unterbrochen && !wartet && d["fehler"] == nil {
            if sauberErgaenzt(neu) { fassungen = [] }
            else { vergleichen(roh) }
            stand = neu
            return stand
        }
        if unterbrochen || ende || d["fehler"] != nil {
            unklar = true
            vergleichen(roh)
            if stand.isEmpty || ((unterbrochen || (wartet && d["fehler"] == nil)) && ergaenzt(neu)) {
                stand = neu
            }
            return stand
        }
        // Jede Meldung ist eine Gesamtfassung. Eine Vorschau darf sichtbar
        // wechseln, ohne den Rückfallstand bei Abbruch zu verbrauchen.
        if pruefBasis != nil {
            vergleichen(roh)
            if ergaenzt(neu) { stand = neu }
            return neu
        }
        if Self.kritisch(stand, neu) { liveKonflikt = true; vergleichen(roh) }
        original = roh
        stand = neu
        return stand
    }

    // Für jede Blocklänge p liegt im ersten Block mindestens eine Position,
    // die ein Vielfaches von p ist. Von dort beide Richtungen prüfen.
    // Auch ein mehrfach vorkommendes Wort im Block verdeckt ihn so nicht.
    private static func wiederholt(_ w: [String]) -> Bool {
        var p = 1
        while p <= w.count / 2 {
            var i = 0
            while i + p < w.count {
                var rechts = 0
                while rechts < p && i + p + rechts < w.count && w[i + rechts] == w[i + p + rechts] {
                    rechts += 1
                }
                if rechts > 0 {
                    var links = 0
                    while links + rechts < p && links < i && w[i - links - 1] == w[i + p - links - 1] {
                        links += 1
                    }
                    if links + rechts == p { return true }
                }
                i += p
            }
            p += 1
        }
        return false
    }

    static let vergleichHinweis = "Das Diktat hat sich geändert. Bitte vergleiche die Fassungen vor dem Senden."
    var hinweis: String? {
        if !fassungen.isEmpty { return Self.vergleichHinweis }
        if unklar {
            return "Die letzte Fassung lässt sich nicht sicher zuordnen. Der bisherige Text bleibt zum Bearbeiten im Feld."
        }
        // Auch die letzte Rückmeldung kann erstmals eine Wiederholung enthalten.
        // „Sehr sehr“ kann Absicht sein. Die Wörter bleiben editierbar.
        let w = stand.split(whereSeparator: { $0.isWhitespace }).map(Self.wort)
        if Self.wiederholt(w) {
            return "Im Diktat wiederholt sich etwas. Bitte vor dem Senden prüfen."
        }
        return nil
    }
}

@MainActor
private struct ThreadUniversum: View {
    @ObservedObject var m: ChatModell
    let ziel: ChatModell.UniversumZiel
    let ruhig: Bool
    let punktZeigen: (ContinuousClock.Instant, Int) -> Void
    let einstellungen: () -> Void
    @Environment(\.scenePhase) private var phase
    @StateObject private var zugang = Universum.Bereichszugang()

    private var offen: Bool {
        !m.gesperrt && m.universumZiel?.id == ziel.id && m.menueStand == ziel.stand &&
            m.team?.archiv == false && m.ort.tid != nil && m.projekt?.id == m.ort.pid && !m.loescht
    }
    private var nachweis: Universum.Threadstand? {
        guard offen, phase == .active, m.fehler == nil, let n = m.einzelnachweis,
              n.ziel == ziel.id, n.projekt == m.projekt?.name, n.thread == m.titel else { return nil }
        return Universum.Threadstand(projekt: n.projekt, titel: n.thread, seit: n.seit,
            aktivMs: m.laeuft && !m.abrufWartet && !m.wartetAufEigenesJa ? n.aktivMs : 0,
            punkt: m.bestaetigterPunkt)
    }
    private func schliessen() {
        if m.universumZiel?.id == ziel.id { m.universumSchliessen() }
    }
    var body: some View {
        Universum(sichtbar: offen && phase == .active, sprache: schliessen, uebersicht: schliessen,
                  einstellungen: { guard offen else { return }; schliessen(); einstellungen() },
                  ohneBewegung: ruhig, zugang: zugang, imThread: true, thread: nachweis,
                  punktZeigen: punktZeigen)
            .onChange(of: phase) { if $0 != .active { schliessen() } }
            .onChange(of: offen) { if !$0 { schliessen() } }
            .onDisappear { schliessen() }
    }
}

/// Sprechen im nativen Chat: nutzt dieselbe Spracherkennung wie die Seite (Sprache.shared)
@MainActor
final class ChatMikro: ObservableObject {
    @Published var hoert = false
    @Published var text = ""
    @Published var pegel: Double = 0
    @Published var halten = true
    @Published var prueft = false   // Mikrofon ist aus, hubai prüft den Text noch (genaue Erkennung)
    var sendenNachStopp = false
    // Nach dem Pfeil: Das Mikrofon ist aus und die Eingabe schon wieder frei, hubai schreibt noch zu Ende mit.
    @Published private(set) var abgegeben = false
    private var zwischenstand: ((String) -> Void)?
    private var seit: Date?
    var sekunden: Int { seit.map { max(0, Int(Date().timeIntervalSince($0).rounded())) } ?? 0 }
    private var aufnahme = UUID()
    // Die UUID trennt eigene Versuche, die Startnummer auch andere Mikrofonbenutzer.
    private var mikroStart: Int?
    private var hatMikro: Bool { mikroStart == Sprache.shared.startNr }
    @Published private(set) var bereit = false
    private var fertig: ((String, String?) -> Void)?

    private var anzeige: DiktatAnzeige?
    var vergleichVorgemerkt: Bool { anzeige?.fassungen.isEmpty == false }
    @Published private(set) var fassungen: [String] = []
    func vergleichBeenden() { fassungen = [] }

    func start(eingabefeld: Bool, fertig: @escaping (String, String?) -> Void) {
        anzeige = eingabefeld ? DiktatAnzeige() : nil
        self.fertig = fertig
        text = ""; pegel = 0; halten = true; sendenNachStopp = false; prueft = false
        bereit = false; seit = nil
        hoert = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        let nummer = UUID()
        aufnahme = nummer
        Sprache.shared.start(melden: { [weak self] d in
            Task { @MainActor in
                guard let self, self.aufnahme == nummer else { return }
                self.empfang(d)
            }
        }, bereit: { [weak self] in
            guard let self, self.aufnahme == nummer, self.hatMikro else { return }
            self.bereit = true; self.seit = Date()
        }, mitVergleich: eingabefeld, startErsetzt: { [weak self] in
            Task { @MainActor in
                guard let self, self.aufnahme == nummer else { return }
                self.mikroWechsel()
            }
        })
        mikroStart = Sprache.shared.startNr
    }

    private func mikroWechsel(_ ergebnis: String = "") {
        guard hoert || abgegeben else { return }
        // Auch ohne Abschluss aus dem geschützten Stand zurückgeben.
        // text kann eine unverbindliche Prüfvorschau enthalten.
        if let stand = anzeige?.beimWechsel(ergebnis) { text = stand }
        else if !ergebnis.isEmpty { text = ergebnis }
        fassungen = anzeige?.fassungen ?? []
        anzeige = nil
        hoert = false; bereit = false; prueft = false
        sendenNachStopp = false; abgegeben = false; zwischenstand = nil
        let f = fertig; fertig = nil
        f?(text, "Das Mikrofon wurde gewechselt. Bitte prüfe deinen Entwurf.")
    }

    private func empfang(_ d: [String: Any]) {
        guard hoert || abgegeben else { return }
        if !hatMikro {
            // Ein anderer Start schließt nur den bisherigen Versuch ab.
            guard d["fertig"] as? Bool == true else { return }
            mikroWechsel(d["text"] as? String ?? "")
            return
        }
        if d["art"] as? String == "pegel" { pegel = (d["wert"] as? Float).map(Double.init) ?? (d["wert"] as? Double) ?? 0; return }
        if let stand = anzeige?.empfangen(d) {
            text = stand
        } else if d["fehler"] == nil {
            text = d["text"] as? String ?? text
        }
        if abgegeben { zwischenstand?(text) }
        else if d["prueft"] as? Bool == true { prueft = true; pegel = 0 }
        if d["fertig"] as? Bool == true {
            hoert = false; prueft = false; abgegeben = false; zwischenstand = nil
            let f = fertig; fertig = nil
            let ab = d["unterbrochen"] as? Bool == true
                ? "Die Aufnahme wurde unterbrochen." + (text.isEmpty ? "" : " Dein Text bis dahin steht im Feld.") : nil
            let hinweis = anzeige?.hinweis
            fassungen = anzeige?.fassungen ?? []
            anzeige = nil
            f?(text, d["fehler"] as? String ?? ab ?? hinweis)
        }
    }
    func stop(pruefen: Bool = false) {
        guard hoert, !prueft else { return }
        // Der ausstehende Abschluss oder startErsetzt liefert den Entwurf zurück.
        guard hatMikro else { sendenNachStopp = false; return }
        guard bereit else {
            let rueckgabe = fertig
            abbrechen()
            rueckgabe?("", "Mikrofon war noch nicht bereit. Bitte erneut versuchen.")
            return
        }
        anzeige?.pruefungBeginnen()
        prueft = true
        if pruefen || sendenNachStopp { Sprache.shared.zumPruefenStoppen() }
        else { Sprache.shared.stop() }
    }

    var abgebbar: Bool { hoert && bereit && !prueft && hatMikro }

    /// Aufnahme beenden und die Eingabe sofort freigeben. Zwischenstände und das Ergebnis gehen an die Blase (nur, wenn abgebbar).
    func abgeben(text: @escaping (String) -> Void, fertig: @escaping (String, String?) -> Void) {
        guard abgebbar else { return }
        anzeige?.pruefungBeginnen()
        zwischenstand = text
        self.fertig = fertig
        abgegeben = true
        hoert = false; bereit = false; pegel = 0
        Sprache.shared.zumPruefenStoppen()
    }

    /// Nur für ausdrückliches Verwerfen und das Schließen des Chats: Ein laufender Abschluss ist damit weg.
    /// Ein schon abgegebenes Diktat läuft weiter, außer der Chat wird geschlossen.
    func abbrechen(auchAbgabe: Bool = false) {
        guard hoert || (auchAbgabe && abgegeben) else { return }
        let meine = hatMikro
        aufnahme = UUID()
        fertig = nil; zwischenstand = nil
        anzeige = nil
        hoert = false; abgegeben = false
        prueft = false
        sendenNachStopp = false
        if meine { Sprache.shared.abbrechen() }
    }
}

/// Kamera für den Chat (Foto direkt anhängen)
struct KameraAnsicht: UIViewControllerRepresentable {
    let fertig: (UIImage?) -> Void
    func makeCoordinator() -> Helfer { Helfer(fertig) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ u: UIImagePickerController, context: Context) {}
    final class Helfer: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let fertig: (UIImage?) -> Void
        init(_ f: @escaping (UIImage?) -> Void) { fertig = f }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) { fertig(info[.originalImage] as? UIImage) }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { fertig(nil) }
    }
}

/// Bildschirm für den Chat (Hülle 8): als Blatt über der App, nach unten wischen schließt (Entwurf H2)
final class ChatController: UIHostingController<ChatAnsicht> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    private let hell: Bool
    private let bg: UIColor
    let mikro: ChatMikro
    let modell: ChatModell
    var zu: ((_ gesperrt: Bool) -> Void)?

    init(id: String, titel: String, stil: ChatStil, hintergrund: UIColor, hell: Bool, start: String?, umgebung: ChatUmgebung) {
        let m = ChatModell(id: id, titel: titel)
        modell = m
        m.neuesAussehen = umgebung.neu
        if m.istNeu { m.ki = UserDefaults.standard.string(forKey: "hubaiKi") ?? "auto" }
        self.hell = hell
        bg = hintergrund
        let aufnahme = ChatMikro()
        mikro = aufnahme
        super.init(rootView: ChatAnsicht(m: m, stil: stil, umgebung: umgebung, mic: aufnahme, start: start))
        overrideUserInterfaceStyle = hell ? .light : .dark
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            let gesperrt = modell.gesperrt   // dann hat er nichts verworfen
            modell.sperren(); mikro.abbrechen(auchAbgabe: true); zu?(gesperrt); zu = nil
            ChatMedien.shared.schliessen()
        }
    }
    override var preferredStatusBarStyle: UIStatusBarStyle { hell ? .darkContent : .lightContent }
}

/// Hülle mit echter iOS-Navigation; die Statusleiste richtet sich nach dem obersten Bildschirm
final class HubaiNavigation: UINavigationController {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var childForStatusBarStyle: UIViewController? { topViewController }
    override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
    }
}

extension UIViewController {
    /// Oberster gezeigter Bildschirm (auch über dem Chat-Blatt)
    var oberster: UIViewController { var v: UIViewController = self; while let p = v.presentedViewController, !p.isBeingDismissed { v = p }; return v }
}


// MARK: - Live-Schritte (Entwürfe L1–L4)

/// Lichtschimmer, der über einen Text läuft (L1)
private struct Schimmer: ViewModifier {
    @State private var phase: CGFloat = -0.7
    func body(content: Content) -> some View {
        content
            .foregroundColor(.secondary)
            .overlay(
                GeometryReader { g in
                    LinearGradient(colors: [.clear, .primary.opacity(0.95), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.55)
                        .offset(x: phase * g.size.width)
                }
                .mask(content)
                .allowsHitTesting(false)
            )
            .onAppear { withAnimation(.linear(duration: 1.7).repeatForever(autoreverses: false)) { phase = 1.1 } }
    }
}

/// Neues Aussehen: Der Text steht, nur ein Licht wandert darüber. Ruht ohne Taktgeber, sobald `aktiv` falsch ist.
private struct RuhigerSchimmer: ViewModifier {
    let aktiv: Bool

    func body(content: Content) -> some View {
        content
            .opacity(aktiv ? 0.72 : 1)
            .overlay {
                if aktiv {
                    TimelineView(.animation(minimumInterval: 1.0 / 30)) { zeit in
                        licht(Self.stelle(zeit.date))
                    }
                    .mask { content }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
    }

    private func licht(_ x: CGFloat) -> some View {
        LinearGradient(colors: [Color.primary.opacity(0), Color.primary, Color.primary.opacity(0)],
                       startPoint: UnitPoint(x: x, y: 0.5), endPoint: UnitPoint(x: x + 0.5, y: 0.5))
    }

    /// Läuft in 2,4 Sekunden von links vor dem Text bis rechts dahinter.
    private static func stelle(_ jetzt: Date) -> CGFloat {
        let dauer = 2.4
        let anteil = jetzt.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: dauer) / dauer
        return CGFloat(anteil * 1.8 - 0.6)
    }
}

/// Drehender Ring mit Symbol; kurz ein grüner Haken, wenn ein Schritt fertig wird
private struct SchrittRing: View {
    let symbol: String
    let akzent: Color
    let haken: Bool
    @State private var dreh = false
    var body: some View {
        ZStack {
            Circle().fill((haken ? Color.green : akzent).opacity(0.16))
            Circle().trim(from: 0, to: 0.68)
                .stroke(AngularGradient(gradient: Gradient(colors: [akzent.opacity(0.1), akzent]), center: .center), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(dreh ? 360 : 0))
                .opacity(haken ? 0 : 1)
            Image(systemName: haken ? "checkmark" : symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(haken ? .green : akzent)
                .transition(.scale.combined(with: .opacity))
                .id(haken ? "haken" : symbol)
        }
        .frame(width: 26, height: 26)
        .onAppear { withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { dreh = true } }
    }
}

/// Liste aller Schritte mit Uhrzeit (L3). laufend = Hubai arbeitet noch: Die offenen Schritte laufen, sonst der letzte.
private struct SchrittVerlauf: View {
    let schritte: [ChatSchritt]
    let laufend: Bool
    let akzent: Color
    var ruhig = false
    @State private var puls = false
    private static let uhr: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    private var mehrere: Bool { schritte.contains(where: \.arbeitet) }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(schritte.enumerated()), id: \.element.id) { i, s in
                let jetzt = laufend && !s.wartet && (mehrere ? s.offen : i == schritte.count - 1)
                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        Circle().fill((jetzt ? akzent : s.farbe).opacity(jetzt ? 0.18 : 0.15))
                        if jetzt && ruhig {
                            Circle().fill(akzent).frame(width: 8, height: 8)
                        } else if jetzt {
                            Circle().fill(akzent).frame(width: 8, height: 8).scaleEffect(puls ? 1.25 : 0.8)
                                .animation(.easeInOut(duration: 0.8).repeatForever(), value: puls)
                                .onAppear { puls = true }
                        } else {
                            Image(systemName: s.zeichen).font(.system(size: 10, weight: .bold)).foregroundColor(s.farbe)
                        }
                    }
                    .frame(width: 22, height: 22)
                    Text(jetzt && !s.jetzt.isEmpty ? s.jetzt : s.verlaufsText)
                        .font(.subheadline.weight(jetzt ? .semibold : .regular))
                        .foregroundColor(s.fehler ? .red : .primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(jetzt ? "jetzt" : (s.zeit > 0 ? Self.uhr.string(from: Date(timeIntervalSince1970: s.zeit / 1000)) : ""))
                        .font(.caption).foregroundColor(.secondary).padding(.top, 2)
                }
                .padding(.bottom, i == schritte.count - 1 ? 2 : 12)
                .background(alignment: .topLeading) {
                    if i < schritte.count - 1 { Rectangle().fill(Color(uiColor: .separator)).frame(width: 1.5).padding(.leading, 10.25).padding(.top, 24) }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

/// Ausschließlich neben einer echten laufenden Aktivität. Bei reduzierter
/// Bewegung und im Hintergrund wird kein Taktgeber angelegt.
struct Arbeitspunkte: View {
    let farbe: Color
    let wenigBewegung: Bool
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if wenigBewegung || systemRuhe || phase != .active {
                punkte(nil)
            } else {
                TimelineView(.periodic(from: .now, by: 0.24)) { zeit in
                    punkte(Int(zeit.date.timeIntervalSinceReferenceDate / 0.24) % 4)
                }
            }
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }

    private func punkte(_ aktiv: Int?) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<4, id: \.self) { i in
                Circle().fill(farbe).frame(width: 4, height: 4)
                    .opacity(aktiv == nil || aktiv == i ? 1 : 0.55)
                    .offset(y: aktiv == i ? -2 : 0)
            }
        }
        .animation(aktiv == nil ? nil : .easeInOut(duration: 0.19), value: aktiv)
    }
}

private extension ChatModell {
    // Nur für die Anzeige: negative Laufkennung = noch in der Warteschlange.
    var wartetAufPlatz: Bool { imProjekt && laeuft && (lauf ?? 0) < 0 }
}

/// Während Hubai arbeitet: immer der aktuelle Schritt, weicher Übergang zum nächsten, antippen = Verlauf (L1–L3)
struct LiveSchritte: View {
    let schritte: [ChatSchritt]
    let akzent: Color
    var start: Double? = nil        // Laufbeginn auf hubai (ms), für die mitlaufende Zeit
    var kompakt = false             // Text kommt schon: nur die Kopfzeile, Verlauf per Tipp
    var sendet = false              // Nachricht ist unterwegs, hubai hat noch nicht angefangen
    @State private var offen = false
    var ruhig = false
    var wenigBewegung = false
    var projektChat: String? = nil
    var ziele: ProjektZiele? = nil
    var pause: String? = nil
    @State private var lokalStart = Date()
    @State private var haken = false
    @Environment(\.accessibilityReduceMotion) private var systemRuhe
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var schrift
    private var schimmert: Bool { ruhig && !wenigBewegung && !systemRuhe && phase == .active }
    private var aktuell: ChatSchritt { schritte.aktuell ?? ChatSchritt(id: "start", zeit: 0, text: "", jetzt: sendet ? "Wird gesendet" : "Hubai überlegt", fehler: false) }
    /// Alles außer dem, was oben steht: Fertiges und was nebenher noch läuft
    private var weitere: [ChatSchritt] { let a = aktuell.id; return schritte.filter { $0.id != a } }
    private var hatWeitere: Bool { schritte.count > 1 || schritte.last?.wartet == true }
    private func sekunden(_ jetzt: Date) -> Int {
        let s = start.map { jetzt.timeIntervalSince1970 - $0 / 1000 } ?? jetzt.timeIntervalSince(lokalStart)
        return max(0, Int(s < 0 || s > 3600 ? jetzt.timeIntervalSince(lokalStart) : s))
    }
    private func dauer(_ n: Int) -> String { n < 60 ? "\(n) s" : "\(n / 60):\(String(format: "%02d", n % 60)) Min" }
    private var pfeil: some View {
        Image(systemName: offen ? "chevron.up" : "chevron.down")
            .font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
            .opacity(hatWeitere ? 1 : 0)
    }

    var body: some View {
        if let projektChat {
            ProjektZeile(schritte: schritte, start: start, akzent: akzent, wenigBewegung: wenigBewegung, ziele: ziele)
                .id(start).id(projektChat)
        } else if let pause {
            let bisher = schritte.filter { !$0.offen && !$0.wartet }
            let hinweis = Label(pause, systemImage: "clock").font(.footnote).foregroundColor(.secondary)
            if bisher.isEmpty {
                hinweis
            } else {
                DisclosureGroup {
                    SchrittVerlauf(schritte: bisher, laufend: false, akzent: akzent, ruhig: ruhig)
                } label: { hinweis.frame(minHeight: 44) }
            }
        } else {
            normaleSchritte
        }
    }

    struct ProjektZiele: View {
        let aktiv: (Date) -> [ThreadZeile]
        let oeffnen: (ThreadZeile) -> Void
        let alle: () -> Void

        @ViewBuilder var aktiveZiele: some View {
            if !aktiv(Date()).isEmpty {
                // Bei Funkstille laufen die bestätigten Threadziele auch ohne
                // neuen Serverstand ab. Der Takt holt selbst keine Daten.
                TimelineView(.periodic(from: .now, by: 1)) { zeit in
                    let liste = aktiv(zeit.date)
                    if liste.count == 1, let t = liste.first {
                        Button { oeffnen(t) } label: {
                            Label(t.titel.isEmpty ? "Aktiver Thread" : t.titel, systemImage: "bubble.left")
                                .multilineTextAlignment(.leading).frame(minHeight: 44)
                        }
                        .accessibilityHint("Aktiven Thread öffnen")
                    } else if liste.count > 1 {
                        Menu {
                            ForEach(liste) { t in
                                Button { oeffnen(t) } label: { Text(verbatim: t.titel.isEmpty ? "Thread" : t.titel) }
                            }
                        } label: {
                            Label("\(liste.count) aktive Threads", systemImage: "bubble.left.and.bubble.right")
                                .frame(minHeight: 44)
                        }
                        .accessibilityHint("Thread auswählen")
                    }
                }
            }
        }

        var body: some View {
            aktiveZiele
            Button(action: alle) {
                Label("Alle laufenden Aufgaben", systemImage: "list.bullet")
                    .multilineTextAlignment(.leading).frame(minHeight: 44)
            }
        }
    }

    private struct ProjektZeile: View {
        let schritte: [ChatSchritt]
        let start: Double?
        let akzent: Color
        let wenigBewegung: Bool
        let ziele: ProjektZiele?
        @State private var offen = false
        @State private var alleSchritte = false
        @Environment(\.dynamicTypeSize) private var schrift

        // Nur feste Tätigkeiten aus projekte.mjs. Freitext und interne Namen bleiben unsichtbar.
        private static let taetigkeiten: Set<String> = [
            "Prüft den Plan", "Prüft die Änderung", "Liest den Projektstand", "Liest den Verlauf",
            "Gibt den Auftrag weiter", "Bereitet eine Aufgabe vor", "Verteilt Aufgaben",
            "Arbeitet mit den Notizen", "Aktualisiert den Fortschritt", "Bereitet die Vorschau vor",
            "Bereitet eine Frage vor", "Liest Projekthinweise", "Sucht Dateien", "Sucht ein Dokument",
            "Liest ein Dokument", "Legt eine Datei ab", "Erstellt ein Bild", "Fragt eine zweite KI",
            "Prüft Sendungen", "Arbeitet mit GitHub", "Führt einen Arbeitsschritt aus",
            "Prüft den Stopp", "Prüft den Start", "Bereitet den Start vor"
        ]
        private static let ergebnisse: Set<String> = [
            "Planprüfung", "Änderungsprüfung", "Projektabfrage", "Verlauf abgerufen",
            "Übergabe angefragt", "Start angefragt", "Projektnotizen", "Fortschrittsmeldung",
            "Vorschau", "Rückfrage", "Projekthinweise", "Dateisuche", "Dokumentsuche",
            "Dokumentzugriff", "Dateiablage", "Bilderstellung", "Rücksprache",
            "Sendungsabfrage", "GitHub", "Arbeitsschritt"
        ]

        private var aktuelleTaetigkeit: String {
            guard let s = schritte.aktuell, Self.taetigkeiten.contains(s.jetzt) else {
                return "Ich arbeite gerade …"
            }
            return s.jetzt
        }

        private func bezeichnung(_ schritt: ChatSchritt) -> String? {
            if !schritt.offen {
                return Self.ergebnisse.contains(schritt.text) ? schritt.text : nil
            }
            if Self.taetigkeiten.contains(schritt.jetzt) { return schritt.jetzt }
            if schritt.jetzt.hasPrefix("Zuletzt "),
               Self.ergebnisse.contains(String(schritt.jetzt.dropFirst("Zuletzt ".count))) {
                return schritt.jetzt
            }
            return nil
        }

        /// Erst die freigegebenen Namen bestimmen, erst danach zählen und kürzen.
        private struct Eintrag: Identifiable {
            let id, name: String
            let uhr: String?
        }

        private func schrittListe(alle: Bool, beginn: String?) -> (zeilen: [Eintrag], anzahl: Int) {
            var erlaubt: [(ChatSchritt, String)] = []
            for schritt in schritte {
                guard let name = bezeichnung(schritt) else { continue }
                // Der offene Statuseintrag kann das letzte Ergebnis noch
                // einmal benennen. Zwei echte Zugriffe bleiben zwei Schritte.
                if schritt.offen, let letzter = erlaubt.last, !letzter.0.offen,
                   name == "Zuletzt " + letzter.1 { continue }
                erlaubt.append((schritt, name))
            }
            var letzte = beginn
            let zeilen = erlaubt.suffix(alle ? erlaubt.count : 3).map { schritt, name in
                // Im Status-Platzhalter ist zeit der Beginn des gesamten Laufs.
                let uhr = schritt.offen && schritt.text.isEmpty ? nil : ChatZeit.uhrzeit(ChatZeit.gueltig(schritt.zeit))
                let neu = letzte != uhr
                if let uhr { letzte = uhr }
                return Eintrag(id: schritt.id, name: name, uhr: neu ? uhr : nil)
            }
            return (zeilen, erlaubt.count)
        }

        private var einzelheiten: some View {
            let beginn = ChatZeit.uhrzeit(ChatZeit.gueltig(start))
            let liste = schrittListe(alle: alleSchritte, beginn: beginn)
            return VStack(alignment: .leading, spacing: 7) {
                if let beginn { Text("Beginn um \(beginn)").font(.caption) }
                if liste.zeilen.isEmpty { Text("Noch kein genauer Schritt gemeldet.") }
                ForEach(liste.zeilen) { eintrag in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").accessibilityHidden(true)
                        Text(verbatim: eintrag.name).foregroundColor(.primary.opacity(0.8))
                            .fixedSize(horizontal: false, vertical: true)
                        if let uhr = eintrag.uhr {
                            Spacer(minLength: 0)
                            Text(uhr).font(.caption.monospacedDigit()).fixedSize()
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if liste.anzahl > 3 {
                    Button { alleSchritte.toggle() } label: {
                        HStack(spacing: 5) {
                            Text(alleSchritte ? "Weniger Schritte" : "Alle \(liste.anzahl) Schritte")
                            Image(systemName: alleSchritte ? "chevron.up" : "chevron.down")
                                .font(.caption).accessibilityHidden(true)
                        }
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.leading, 7)
            .frame(maxWidth: schrift.isAccessibilitySize ? .infinity : 250, alignment: .leading)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 6) {
                Button { offen.toggle(); alleSchritte = false } label: {
                    HStack(spacing: 8) {
                        Arbeitspunkte(farbe: akzent, wenigBewegung: wenigBewegung)
                        Text(aktuelleTaetigkeit)
                            .font(.subheadline.weight(.medium)).foregroundColor(.primary)
                            .lineLimit(schrift.isAccessibilitySize ? nil : 1)
                            .multilineTextAlignment(.leading)
                        Image(systemName: offen ? "chevron.up" : "chevron.down")
                            .font(.caption).accessibilityHidden(true)
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(offen ? "Schritte ausblenden" : "Schritte anzeigen")

                if offen {
                    einzelheiten
                    if let ziele { ziele.font(.subheadline.weight(.medium)).foregroundColor(akzent) }
                } else if let ziele {
                    ziele.aktiveZiele.font(.subheadline.weight(.medium)).foregroundColor(akzent)
                }
            }
            .font(.footnote).foregroundColor(.secondary)
        }
    }

    private var normaleSchritte: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { offen.toggle() }
            } label: {
                HStack(spacing: 10) {
                    if ruhig {
                        PulsKugel(groesse: 22, wenigBewegung: wenigBewegung)
                        Text(aktuell.jetzt.isEmpty ? aktuell.text : aktuell.jetzt)
                            .font(.subheadline.weight(.medium))   // wächst mit der Schriftgröße des iPhones
                            .lineLimit(schrift.isAccessibilitySize ? 2 : 1)
                            .multilineTextAlignment(.leading)
                            .contentTransition(.opacity)
                            .modifier(RuhigerSchimmer(aktiv: schimmert))
                            // Feste Breite: Beim Schrittwechsel blendet nur der Text, nichts rückt.
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .animation(schimmert ? Bewegung.blende : nil, value: aktuell)
                    } else {
                        SchrittRing(symbol: aktuell.symbol, akzent: akzent, haken: haken)
                        ZStack(alignment: .leading) {
                            Text(aktuell.jetzt.isEmpty ? aktuell.text : aktuell.jetzt)
                                .font(.system(size: 15.5, weight: .medium))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .modifier(Schimmer())
                                .id(aktuell.id)
                                .transition(.asymmetric(
                                    insertion: .move(edge: .bottom).combined(with: .opacity),
                                    removal: .move(edge: .top).combined(with: .opacity)))
                        }
                        .clipped()
                    }
                    if !ruhig { Spacer(minLength: 4) }
                    if ruhig { pfeil }   // die Zeit steht ganz rechts am Rand
                    TimelineView(.periodic(from: .now, by: 1)) { k in
                        Text(dauer(sekunden(k.date))).font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                    }
                    .frame(minWidth: ruhig ? 40 : nil, alignment: .trailing)
                    if !ruhig && hatWeitere { pfeil }
                }
                .padding(.vertical, 6).padding(.leading, 4).padding(.trailing, ruhig ? 0 : 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Antonius 13.12.: alles mitbeobachten wie in der Claude-App, die letzten erledigten Schritte stehen immer da
            if !offen && !kompakt && !weitere.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(weitere.suffix(3)) { f in
                        HStack(spacing: 8) {
                            Image(systemName: f.arbeitet ? "circle.fill" : f.zeichen).font(.system(size: f.arbeitet ? 6 : 9, weight: .bold)).foregroundColor(f.arbeitet ? akzent : f.farbe)
                                .frame(width: 26)
                                .accessibilityLabel(f.arbeitet ? "Läuft noch" : f.fehler ? "Ging nicht" : f.wartet ? "Um dein Okay gebeten" : "Fertig")
                            Text(f.wartet ? f.verlaufsText : (f.text.isEmpty || (f.offen && !f.jetzt.isEmpty) ? f.jetzt : f.text)).font(.footnote).foregroundColor(.secondary).lineLimit(f.wartet || schrift.isAccessibilitySize ? nil : 1)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if weitere.count > 3 {
                        Text("+ \(weitere.count - 3) weitere").font(.caption).foregroundColor(.secondary).padding(.leading, 34)
                    }
                }
                .padding(.leading, 4)
            }
            if offen && hatWeitere {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Was Hubai macht").font(.footnote).foregroundColor(.secondary)
                    SchrittVerlauf(schritte: schritte, laufend: true, akzent: akzent, ruhig: ruhig)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(ruhig ? Color.primary.opacity(0.05) : Color(uiColor: .secondarySystemBackground)))
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(ruhig ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: aktuell.id)
        .animation(ruhig ? nil : .easeOut(duration: 0.25), value: kompakt)
        .onChange(of: schritte.count) { _ in
            guard !ruhig else { return }
            // kurz ein Haken, dann der neue Schritt
            withAnimation(.easeOut(duration: 0.15)) { haken = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.easeIn(duration: 0.2)) { haken = false } }
        }
    }
}

private struct SchrittAuswahl: Identifiable {
    let id = UUID()
    let chat: String
    let antwort: ChatNachricht
}

@MainActor
private struct ArbeitsschritteBlatt: View {
    @ObservedObject var modell: ChatModell
    let auswahl: SchrittAuswahl
    @Environment(\.dismiss) private var schliessen

    private var zusammenfassung: String {
        let n = auswahl.antwort
        var text = n.schritte.count == 1 ? "1 Schritt" : "\(n.schritte.count) Schritte"
        if let dauer = n.dauer, dauer > 0 { text += " · \(dauer) s" }
        if n.gestoppt { text += " · Gestoppt" }
        return text
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { schliessen() } label: {
                    Text("Schließen").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
            }
            .padding(.horizontal)
            if modell.id == auswahl.chat && modell.nachrichten.contains(auswahl.antwort) {
                List {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Arbeitsschritte").font(.title2.bold()).accessibilityAddTraits(.isHeader)
                        Text(zusammenfassung).font(.subheadline).foregroundColor(.secondary)
                    }
                    ForEach(auswahl.antwort.schritte) { schritt in
                        VStack(alignment: .leading, spacing: 4) {
                            if let zeit = ChatZeit.uhrzeit(ChatZeit.gueltig(schritt.zeit)) {
                                Text(zeit).font(.caption).foregroundColor(.secondary)
                            }
                            if schritt.fehler {
                                Label("Fehler", systemImage: "exclamationmark.triangle").font(.subheadline.bold())
                            }
                            Text(verbatim: schritt.text).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .listStyle(.plain)
            } else {
                Text("Die Antwort ist nicht mehr verfügbar.").padding()
                Spacer()
            }
        }
    }
}

/// Nach der Antwort: klein „Erledigt · 6 Schritte · 48 s“, antippen = Verlauf (L4)
struct FertigSchritte: View {
    let schritte: [ChatSchritt]
    let dauer: Int?
    let akzent: Color
    @State private var offen = false
    private var zeile: String {
        var t = schritte.contains(where: { $0.fehler }) ? "Erledigt, nicht alles hat geklappt" : "Erledigt"
        t += " · \(schritte.count) \(schritte.count == 1 ? "Schritt" : "Schritte")"
        if let d = dauer, d > 0 { t += d < 90 ? " · \(d) s" : " · \(Int((Double(d) / 60).rounded())) Min" }
        return t
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { offen.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundColor(schritte.contains(where: { $0.fehler }) ? .orange : .green)
                    Text(zeile)
                    Image(systemName: offen ? "chevron.up" : "chevron.right").font(.system(size: 9, weight: .semibold))
                }
                .font(.footnote).foregroundColor(.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if offen {
                SchrittVerlauf(schritte: schritte, laufend: false, akzent: akzent)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
                    .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
    }
}

/// Ein Blatt wird höchstens einmal freigegeben. Nach einer Pause nur über die Startseite neu öffnen.
enum UniversumStartbild {
    case wartet, offen, beendet

    func nachEinblendung(freigegeben: Bool, eigenesFenster: Bool, aktiv: Bool, szeneAktiv: Bool?) -> Self {
        guard self == .wartet, freigegeben, eigenesFenster, aktiv, szeneAktiv != false else { return .beendet }
        return .offen
    }
}

/// Der Rückweg hängt weder vom ersten Netzabruf noch von der SwiftUI-Szenenphase ab.
struct UniversumStartansicht: View {
    let inhalt: Universum
    var bild = UniversumStartbild.wartet

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.10, blue: 0.22), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            switch bild {
            case .wartet:
                Label("Universum wird geöffnet", systemImage: "sparkles").font(.headline)
                    .labelStyle(.titleOnly)
                    .modifier(UniversumAnkunft(imFlug: true))
            case .offen:
                // Dieses AppDelegate-Fenster kann ohne SwiftUI-Szene laufen. Nur für dieses
                // Blatt liefert das tatsächlich aktive UIKit-Fenster die Phase.
                inhalt.environment(\.scenePhase, .active)
            case .beendet:
                Text("Bitte öffne das Universum erneut.").multilineTextAlignment(.center).padding()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Button(action: inhalt.uebersicht) {
                    Label("Zur Startseite", systemImage: "chevron.left")
                        .labelStyle(.iconOnly)
                        .font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.16), lineWidth: 1))
                        .frame(minWidth: 48, minHeight: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .accessibilityAction(.escape) { inhalt.uebersicht() }
    }
}

/// Die große Kugel auf der Startseite hat eine andere Lage als der Knopf in der Leiste.
final class StartUniversum: UIHostingController<UniversumStartansicht>, UIViewControllerTransitioningDelegate {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    let ort: CGRect?
    var geschlossen: (() -> Void)?
    var zurueckNachStart = false
    private(set) var eingeblendet = false

    func einblenden(in fenster: UIWindow?, freigegeben: Bool) {
        eingeblendet = true
        let app = UIApplication.shared
        let sichtbar = viewIfLoaded?.window
        let szene = sichtbar?.windowScene
        if let szene {
            NotificationCenter.default.addObserver(self, selector: #selector(unterbrochen(_:)),
                                                   name: UIScene.willDeactivateNotification, object: szene)
        }
        rootView.bild = rootView.bild.nachEinblendung(
            freigegeben: freigegeben && !zurueckNachStart && !isBeingDismissed,
            eigenesFenster: sichtbar != nil && sichtbar === fenster && sichtbar?.isHidden == false && viewIfLoaded?.isHidden == false,
            aktiv: app.applicationState == .active && app.isProtectedDataAvailable,
            szeneAktiv: szene.map { $0.activationState == .foregroundActive })
    }

    func beenden() {
        if rootView.bild != .beendet { rootView.bild = .beendet }
    }

    @objc private func unterbrochen(_ meldung: Notification) { beenden() }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        beenden()
        geschlossen?()
        geschlossen = nil
    }

    static func kugel(_ daten: [String: Any], in rahmen: CGRect) -> CGRect? {
        guard let x = daten["x"] as? Double, let y = daten["y"] as? Double,
              let b = daten["b"] as? Double, let h = daten["h"] as? Double,
              x.isFinite, y.isFinite, b.isFinite, h.isFinite,
              b >= 1, h >= 1, b <= rahmen.width, h <= rahmen.height, abs(b - h) <= 1 else { return nil }
        let box = CGRect(x: x, y: y, width: b, height: h)
        return rahmen.contains(CGPoint(x: box.midX, y: box.midY)) ? box : nil
    }

    init(_ inhalt: Universum, ort: CGRect?) {
        self.ort = ort
        super.init(rootView: UniversumStartansicht(inhalt: inhalt))
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
        transitioningDelegate = self
        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification,
                     UIApplication.protectedDataWillBecomeUnavailableNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(unterbrochen(_:)), name: name, object: nil)
        }
        view.backgroundColor = UIColor(red: 0.07, green: 0.10, blue: 0.22, alpha: 1)
        view.accessibilityViewIsModal = true
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    func animationController(forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        KugelUebergang(auf: true, leiste: nil, ort: ort, eintauchen: true)
    }
    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        KugelUebergang(auf: false, leiste: nil, ort: ort, eintauchen: true)
    }
}

/// Kugel unten gedrückt halten: dasselbe Gespräch wie oben (Antonius 25.12.). Es wächst aus der Kugel auf und fällt in sie zurück.
/// Die Seite darunter bleibt mit allen Entwürfen stehen.
final class KugelGespräch: UIHostingController<SprachModus>, UIViewControllerTransitioningDelegate {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }   // wie die Seite darunter
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    private weak var leiste: HubaiLeiste?
    private let ort: CGRect?   // Kugel auf der Seite statt in der Leiste

    init(leiste: HubaiLeiste, ort: CGRect? = nil, stil: ChatStil, schliessen: @escaping (String?) -> Void) {
        self.leiste = leiste
        self.ort = ort
        let chat = ChatModell(id: "neu", titel: "Live-Gespräch")
        chat.neuesAussehen = true
        super.init(rootView: SprachModus(m: chat, stil: stil, schliessen: { schliessen(chat.istNeu ? nil : chat.id) }))
        modalPresentationStyle = .overFullScreen
        modalPresentationCapturesStatusBarAppearance = true
        transitioningDelegate = self
        view.backgroundColor = .clear
        view.isOpaque = false
        view.accessibilityViewIsModal = true
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    func animationController(forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        KugelUebergang(auf: true, leiste: leiste, ort: ort)
    }
    func animationController(forDismissed dismissed: UIViewController) -> UIViewControllerAnimatedTransitioning? {
        KugelUebergang(auf: false, leiste: leiste, ort: ort)
    }
}

/// Ein Kreis wächst von der Kugel über den ganzen Schirm, beim Schließen zieht er sich dorthin zurück.
private final class KugelUebergang: NSObject, UIViewControllerAnimatedTransitioning {
    private var flugKugel: KugelView?
    private let auf: Bool
    private weak var leiste: HubaiLeiste?
    private let von: CGRect?
    private let eintauchen: Bool
    init(auf: Bool, leiste: HubaiLeiste?, ort: CGRect? = nil, eintauchen: Bool = false) {
        self.auf = auf; self.leiste = leiste; von = ort; self.eintauchen = eintauchen
    }

    func transitionDuration(using kontext: UIViewControllerContextTransitioning?) -> TimeInterval {
        eintauchen ? (auf ? 0.56 : 0.42) : (auf ? 0.42 : 0.34)
    }

    // Alle Sterne beginnen innerhalb der berührten Kugel. Mit jeder Ebene
    // wächst die Vergrößerung schneller. Auf dem Rückweg dieselben Bilder.
    private static func sternflug(ort: CGRect, weit: CGFloat, ebene: Int, auf: Bool) -> [Double] {
        let start = Double(ort.width / (2 * weit))
        let ende = 1 + Double(ebene) * 0.65
        return (0...16).map { schritt in
            let t = Double(auf ? schritt : 16 - schritt) / 16
            return start * pow(ende / start, t)
        }
    }

    // Ein weicher Saum in den Farben der Kugel öffnet sich um den Inhalt.
    // Verläufe und Lichtpunkte sind rein dekorativ. Keine Kopie des Bildschirms.
    private func tiefe(in bild: UIView, ort: CGRect, weit: CGFloat, kreis: CABasicAnimation) -> CALayer {
        let dauer = kreis.duration
        let licht = CALayer()
        licht.frame = bild.bounds
        bild.layer.addSublayer(licht)
        let farbe = CAGradientLayer()
        farbe.type = .radial
        farbe.bounds = CGRect(x: 0, y: 0, width: 2 * weit, height: 2 * weit)
        farbe.position = CGPoint(x: ort.midX, y: ort.midY)
        farbe.startPoint = CGPoint(x: 0.5, y: 0.5)
        farbe.endPoint = CGPoint(x: 1, y: 1)
        farbe.colors = [UIColor(red: 0.11, green: 0.14, blue: 0.39, alpha: 1).cgColor,
                        UIColor(red: 0.018, green: 0.024, blue: 0.075, alpha: 1).cgColor]
        licht.addSublayer(farbe)
        let blende = CAKeyframeAnimation(keyPath: "opacity")
        blende.values = auf ? [1.0, 1.0, 0.0] : [0.0, 0.0, 1.0]
        blende.keyTimes = auf ? [0, 0.82, 1] : [0, 0.35, 1]
        blende.duration = dauer
        farbe.opacity = auf ? 0 : 1
        farbe.add(blende, forKey: "farbe")
        let himmel = CALayer()
        himmel.position = farbe.position
        licht.addSublayer(himmel)
        // Dieselbe Oberfläche von der berührten Startblase bis zum Kern.
        // Nur das eigene Kugelbild, kein Foto des darunterliegenden Chats.
        if let bildKugel = UIImage(named: "HubaiKugel")?.cgImage {
            // Für Metal muss die bewegte Kugel im aktiven Fenster liegen.
            // Rückweg und Wartebild folgen derselben Bewegung wie der Kern.
            let bewegt = !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled
            let kugel = bewegt ? KugelView(frame: .zero) : nil
            let kern = kugel?.layer ?? CALayer()
            if kugel == nil { kern.contents = bildKugel }
            let d = 2 * UniversumRaum.startRadius
            let rand = bild.safeAreaInsets
            let ziel = UniversumRaum.ankunft(in: bild.bounds, oben: rand.top, unten: rand.bottom)
            kern.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            kern.position = auf ? ziel : farbe.position
            let faktor = ort.width / d
            if !auf { kern.transform = CATransform3DMakeScale(faktor, faktor, 1) }
            // Durch die transparente Mitte sieht man schon den Kern. Der nahe
            // Rand der Kugel zieht mit der Kreismaske am Betrachter vorbei.
            let saum = CALayer()
            saum.contents = bildKugel
            saum.bounds = kern.bounds
            saum.position = farbe.position
            let randlicht = CAGradientLayer()
            randlicht.type = .radial
            randlicht.frame = saum.bounds
            randlicht.startPoint = farbe.startPoint
            randlicht.endPoint = farbe.endPoint
            randlicht.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
            randlicht.locations = [0.48, 1]
            saum.mask = randlicht
            saum.opacity = 0
            licht.addSublayer(saum)
            let durchflug = CABasicAnimation(keyPath: "transform.scale")
            durchflug.fromValue = auf ? faktor : 2 * weit / d
            durchflug.toValue = auf ? 2 * weit / d : faktor
            durchflug.duration = dauer
            durchflug.timingFunction = kreis.timingFunction
            saum.add(durchflug, forKey: "durchflug")
            let schimmer = CAKeyframeAnimation(keyPath: "opacity")
            schimmer.values = auf ? [1, 0.58, 0, 0] : [0, 0, 0.58, 1]
            schimmer.keyTimes = auf ? [0, 0.18, 0.56, 1] : [0, 0.44, 0.82, 1]
            schimmer.duration = dauer
            saum.add(schimmer, forKey: "schimmer")

            if let kugel {
                flugKugel = kugel
                kugel.imUniversum = true
                bild.addSubview(kugel)
                kugel.layoutIfNeeded()
                kugel.bewegen(true)
            } else {
                licht.addSublayer(kern)
            }
            let ortswechsel = CABasicAnimation(keyPath: "position")
            ortswechsel.fromValue = NSValue(cgPoint: farbe.position)
            if !auf { ortswechsel.fromValue = NSValue(cgPoint: ziel) }
            ortswechsel.toValue = NSValue(cgPoint: kern.position)
            let groesse = CABasicAnimation(keyPath: "transform.scale")
            groesse.fromValue = auf ? faktor : 1
            groesse.toValue = auf ? 1 : faktor
            for bewegung in [ortswechsel, groesse] {
                bewegung.duration = auf ? dauer * 0.82 : dauer
                bewegung.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                kern.add(bewegung, forKey: nil)
            }
            himmel.position = kern.position
            himmel.add(ortswechsel, forKey: "fluchtpunkt")
            if !auf {
                let zurueck = CAKeyframeAnimation(keyPath: "opacity")
                zurueck.values = [0, 0, 1, 1]
                zurueck.keyTimes = [0, 0.32, 0.85, 1]
                zurueck.duration = dauer
                kern.add(zurueck, forKey: "zurueck")
            }
        }
        // Drei Tiefenebenen. Die nahen Punkte ziehen schneller am Betrachter vorbei.
        for ebene in 0..<3 {
            let sterne = CAShapeLayer()
            let pfad = UIBezierPath()
            let radius = CGFloat(ebene + 2) * 0.45
            for i in 0..<16 {
                let winkel = CGFloat(i * 3 + ebene) * 2.39996323
                let r = weit * (0.08 + CGFloat((i * 13 + ebene * 3) % 17) / 20)
                pfad.append(UIBezierPath(ovalIn: CGRect(x: cos(winkel) * r - radius, y: sin(winkel) * r - radius,
                                                       width: radius * 2, height: radius * 2)))
            }
            sterne.path = pfad.cgPath
            sterne.fillColor = UIColor.white.cgColor
            sterne.opacity = 0
            himmel.addSublayer(sterne)
            let flug = CAKeyframeAnimation(keyPath: "transform.scale")
            flug.values = Self.sternflug(ort: ort, weit: weit, ebene: ebene, auf: auf)
            flug.duration = dauer
            sterne.add(flug, forKey: "flug")
            let glanz = CAKeyframeAnimation(keyPath: "opacity")
            glanz.values = auf ? [0, 0.76, 0.55, 0] : [0, 0.55, 0.76, 0]
            glanz.keyTimes = auf ? [0, 0.28, 0.62, 1] : [0, 0.38, 0.72, 1]
            glanz.duration = dauer
            sterne.add(glanz, forKey: "glanz")
        }
        return licht
    }

    func animateTransition(using kontext: UIViewControllerContextTransitioning) {
        guard let vc = kontext.viewController(forKey: auf ? .to : .from), let bild = vc.view else {
            kontext.completeTransition(!kontext.transitionWasCancelled)
            return
        }
        let buehne = kontext.containerView
        if auf {
            bild.frame = kontext.finalFrame(for: vc)
            buehne.addSubview(bild)
            if eintauchen { bild.layoutIfNeeded() }
        }
        let ort = von.map { buehne.convert($0, from: nil) } ?? leiste?.kugelOrt(in: buehne) ?? CGRect(x: buehne.bounds.midX - 22, y: buehne.bounds.maxY - 80, width: 44, height: 44)
        let weit = hypot(max(ort.midX, buehne.bounds.width - ort.midX), max(ort.midY, buehne.bounds.height - ort.midY))
        let klein = UIBezierPath(ovalIn: ort).cgPath
        let gross = UIBezierPath(ovalIn: CGRect(x: ort.midX - weit, y: ort.midY - weit, width: 2 * weit, height: 2 * weit)).cgPath
        let maske = CAShapeLayer()
        maske.frame = buehne.bounds
        maske.path = auf ? gross : klein
        bild.layer.mask = maske
        let wachsen = CABasicAnimation(keyPath: "path")
        wachsen.fromValue = auf ? klein : gross
        wachsen.toValue = maske.path
        wachsen.duration = transitionDuration(using: kontext)
        wachsen.timingFunction = CAMediaTimingFunction(controlPoints: 0.32, 0.72, 0.24, 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if eintauchen && !auf {
            wachsen.timingFunction = CAMediaTimingFunction(controlPoints: 0.76, 0, 0.68, 0.28)
        }
        let licht = eintauchen ? tiefe(in: bild, ort: ort, weit: weit, kreis: wachsen) : nil
        CATransaction.setCompletionBlock {
            bild.layer.mask = nil
            licht?.removeFromSuperlayer()
            self.flugKugel?.bewegen(false)
            self.flugKugel?.removeFromSuperview()
            self.flugKugel = nil
            if self.auf == kontext.transitionWasCancelled { bild.removeFromSuperview() }
            kontext.completeTransition(!kontext.transitionWasCancelled)
        }
        maske.add(wachsen, forKey: "hubai.kreis")
        CATransaction.commit()
    }
}

// MARK: - Chatblasen im neuen Aussehen (0a7be0f582, 3B.1/3B.5, VI7/VI40)

extension View {
    fileprivate func eingabeTippflaeche(_ neu: Bool) -> some View {
        padding(neu ? 4 : 0)
            .background {
                if neu { Color.clear.contentShape(Rectangle()) }
            }
    }

    /// Graue Fläche über die volle Breite. schmal: weniger Rand, für die eine Zeile, während Hubai arbeitet.
    /// ton: Zeichen des Threads, von dem die Nachricht kommt. Dann ist die ganze Fläche zart in seiner Farbe getönt.
    func antwortBlase(_ stil: ChatStil, schmal: Bool = false, ton: Zeichen? = nil) -> some View {
        environment(\.antwortUmbruch, true)
            .padding(.horizontal, 16)
            .padding(.vertical, schmal ? 6 : 14)
            .background(stil.form.fill(stil.getoent(ton)))
    }
}
