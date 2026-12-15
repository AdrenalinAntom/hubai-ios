// Hubai nativ, Schritt 1 (Antonius 27.11.: „ich will dass es keine Browser-App mehr ist“, Entwürfe N1–N3, „Hast mein ok“):
// echte iOS-Leiste unten (UIKit) und der Hubai-Chat in SwiftUI. Die übrigen Seiten bleiben vorerst im Web-Kern (hubai-app.js).
// Die Leiste bekommt ihre Knöpfe von der Seite (Brücke „leiste“), der Chat spricht direkt mit hubai (/z/chat, /z/chat-senden …).
import UIKit
import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import Combine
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

    static func post(_ teil: String, _ daten: [String: Any]) async throws -> [String: Any] {
        var r = URLRequest(url: basis.appendingPathComponent("z/" + teil), cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try JSONSerialization.data(withJSONObject: daten)
        let (d, antwort) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        if let h = antwort as? HTTPURLResponse, h.statusCode >= 400 {
            throw NSError(domain: "Hubai", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: (j["fehler"] as? String) ?? "Fehler \(h.statusCode)"])
        }
        return j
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
    static func hochladen(_ daten: Data, name: String) async throws -> String {
        var k = URLComponents(url: basis.appendingPathComponent("z/hochladen"), resolvingAgainstBaseURL: false)!
        k.queryItems = [URLQueryItem(name: "ordner", value: "Eingang"), URLQueryItem(name: "name", value: name)]
        var r = URLRequest(url: k.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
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
}

// MARK: - Leiste unten (echtes iOS-Bauteil, Entwurf N1)

struct LeistenKnopf { let id: String; let titel: String; let symbol: String; let an: Bool; var farbe: UIColor? = nil }  // farbe: Bereichsfarbe (einheitliches Design 08.12.)

final class HubaiLeiste: UIView {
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
    private let links = UIStackView()
    private let rechts = UIStackView()
    private let fab = UIButton(type: .custom)
    private let fabVerlauf = CAGradientLayer()
    private let fabGlanz = CAGradientLayer()
    private var akzent = AKZENT

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(hinten)
        farbe.backgroundColor = HINTERGRUND.withAlphaComponent(0.9)
        addSubview(farbe)
        linie.backgroundColor = UIColor.separator.withAlphaComponent(0.5)
        addSubview(linie)
        for s in [links, rechts] { s.axis = .horizontal; s.distribution = .fillEqually; s.alignment = .fill; addSubview(s) }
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
        fab.showsMenuAsPrimaryAction = false
        fab.tintColor = .white
        fab.accessibilityLabel = "Hubai"
        fab.addAction(UIAction { [weak self] _ in UIImpactFeedbackGenerator(style: .medium).impactOccurred(); self?.hubai?() }, for: .touchUpInside)
        fab.addAction(UIAction { [weak self] _ in UIView.animate(withDuration: 0.12) { self?.fab.transform = CGAffineTransform(scaleX: 0.92, y: 0.92) } }, for: .touchDown)
        fab.addAction(UIAction { [weak self] _ in UIView.animate(withDuration: 0.18) { self?.fab.transform = .identity } }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addSubview(fab)
        let lg = UILongPressGestureRecognizer(target: self, action: #selector(langGedrueckt(_:)))
        lg.minimumPressDuration = 0.6
        addGestureRecognizer(lg)
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func langGedrueckt(_ g: UILongPressGestureRecognizer) {
        guard g.state == .began else { return }
        if fab.frame.insetBy(dx: -8, dy: -8).contains(g.location(in: self)) { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        lang?()
    }

    // Stelle des Hubai-Knopfs unter den Knöpfen (Antonius 08.12.: frei setzbar): 0 = ganz links, anzahl = ganz rechts
    private var anzahl = 0
    private var stelle = 0

    func setzen(_ k: [LeistenKnopf], akzent a: UIColor?, hintergrund bg: UIColor? = nil, hubai h: Int? = nil) {
        if let a = a { akzent = a }
        if let bg = bg { farbe.backgroundColor = bg.withAlphaComponent(0.92) }
        for s in [links, rechts] { for v in s.arrangedSubviews { s.removeArrangedSubview(v); v.removeFromSuperview() } }
        var halb = (k.count + 1) / 2
        if let h = h, h >= 0, h <= k.count { halb = h }
        anzahl = k.count; stelle = halb
        let nurSymbol = k.count > 8
        for (i, x) in k.enumerated() { (i < halb ? links : rechts).addArrangedSubview(knopf(x, nurSymbol: nurSymbol)) }
        setNeedsLayout()
    }

    private func knopf(_ x: LeistenKnopf, nurSymbol: Bool) -> UIControl {
        let b = UIControl()
        let farbe = x.an ? (x.farbe ?? akzent) : UIColor.secondaryLabel
        let bild = UIImageView(image: (UIImage(systemName: x.symbol) ?? UIImage(systemName: "circle"))?.withConfiguration(UIImage.SymbolConfiguration(pointSize: nurSymbol ? 22 : 20, weight: x.an ? .semibold : .medium)))
        bild.tintColor = farbe
        bild.contentMode = .center
        bild.isUserInteractionEnabled = false
        bild.translatesAutoresizingMaskIntoConstraints = false
        // Aktiver Bereich: weiche Pille in der Bereichsfarbe hinter dem Symbol (wie in der Web-App)
        let pille = UIView()
        pille.backgroundColor = x.an ? farbe.withAlphaComponent(0.18) : .clear
        pille.layer.cornerRadius = 13
        pille.isUserInteractionEnabled = false
        pille.translatesAutoresizingMaskIntoConstraints = false
        b.addSubview(pille)
        b.addSubview(bild)
        var c = [bild.centerXAnchor.constraint(equalTo: b.centerXAnchor), bild.heightAnchor.constraint(equalToConstant: 26),
                 pille.centerXAnchor.constraint(equalTo: bild.centerXAnchor), pille.centerYAnchor.constraint(equalTo: bild.centerYAnchor),
                 pille.widthAnchor.constraint(equalToConstant: 46), pille.heightAnchor.constraint(equalToConstant: 26)]
        if nurSymbol {
            c.append(bild.centerYAnchor.constraint(equalTo: b.centerYAnchor))
        } else {
            let t = UILabel()
            t.text = x.titel
            t.font = .systemFont(ofSize: 10.5, weight: x.an ? .semibold : .medium)
            t.textColor = farbe
            t.textAlignment = .center
            t.adjustsFontSizeToFitWidth = true
            t.minimumScaleFactor = 0.62
            t.lineBreakMode = .byClipping
            t.isUserInteractionEnabled = false
            t.translatesAutoresizingMaskIntoConstraints = false
            b.addSubview(t)
            c += [bild.topAnchor.constraint(equalTo: b.topAnchor, constant: 6),
                  t.topAnchor.constraint(equalTo: bild.bottomAnchor, constant: 1),
                  t.leadingAnchor.constraint(equalTo: b.leadingAnchor, constant: 1),
                  t.trailingAnchor.constraint(equalTo: b.trailingAnchor, constant: -1)]
        }
        NSLayoutConstraint.activate(c)
        b.accessibilityLabel = x.titel
        b.isAccessibilityElement = true
        b.accessibilityTraits = x.an ? [.button, .selected] : .button
        let id = x.id
        b.addAction(UIAction { [weak self] _ in UISelectionFeedbackGenerator().selectionChanged(); self?.tippen?(id) }, for: .touchUpInside)
        b.addAction(UIAction { [weak b] _ in b?.alpha = 0.5 }, for: .touchDown)
        b.addAction(UIAction { [weak b] _ in UIView.animate(withDuration: 0.15) { b?.alpha = 1 } }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        return b
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        hinten.frame = bounds
        farbe.frame = bounds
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
    override func point(inside p: CGPoint, with e: UIEvent?) -> Bool {
        if fab.frame.contains(p) { return true }
        return super.point(inside: p, with: e)
    }
}

// MARK: - Hubai-Chat (Entwürfe N3, C1–C5, H2, H5)

struct ChatNachricht: Identifiable, Equatable {
    let id: String
    let wer: String
    let text: String
    let ki: String?
    var schritte: [ChatSchritt] = []
    var dauer: Int? = nil
    var anhaenge: [String] = []
    var sprache = false
    var gestoppt = false
    var abo: ChatAbo? = nil
}

/// Nur die aktuelle Karte bestimmt die einmalige Auswahl, unabhängig von der Chat-Einstellung.
struct ChatAbo: Equatable {
    let id: String
    let von: String
    let ziele: [String]

    init?(_ roh: Any?) {
        guard let karte = roh as? [String: Any],
              let id = karte["id"] as? String, !id.isEmpty,
              let von = karte["von"] as? String, !von.isEmpty,
              let ziele = karte["ziele"] as? [String] else { return nil }
        self.id = id
        self.von = von
        self.ziele = ziele
    }

    var auswahl: [String] { ziele + [von] }
}

/// Ein Schritt, den Hubai gemacht hat oder gerade macht (Entwürfe L1–L4). text = fertig, jetzt = laufend.
struct ChatSchritt: Identifiable, Equatable {
    let id: String
    let zeit: Double
    let text: String
    let jetzt: String
    let fehler: Bool

    static func liste(_ roh: Any?) -> [ChatSchritt] {
        (roh as? [[String: Any]] ?? []).enumerated().map { i, s in
            let z = s["zeit"] as? Double ?? 0
            return ChatSchritt(id: "\(i)-\(Int(z))", zeit: z, text: s["text"] as? String ?? "", jetzt: s["jetzt"] as? String ?? "", fehler: s["fehler"] as? Bool ?? false)
        }
    }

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

struct ChatFreigabe: Identifiable, Equatable {
    let id: String
    let aufgabe: String
    let status: String
    /// "entsperren" = Ja mit Face ID, "iphone" = von einem anderen Gerät gefragt, sonst leer
    var braucht: String = ""
}

@MainActor
final class ChatModell: ObservableObject {
    @Published var id: String
    @Published var titel: String
    @Published var nachrichten: [ChatNachricht] = []
    @Published var freigaben: [ChatFreigabe] = []
    @Published var laeuft = false
    @Published var schritte: [ChatSchritt] = []
    @Published var laufStart: Double?
    @Published var entwurf = ""                 // Antwort, während Hubai noch schreibt (Wort für Wort)
    @Published var fehler: String?
    @Published var sendet = false
    @Published var laedtHoch = false
    @Published var ki = "auto"                  // auto | claude | chatgpt | gemini
    @Published var angeheftet = false
    @Published var hinweis: String?
    @Published var geladen = false
    private var aktiv = false
    private var generation = 0

    init(id: String, titel: String) { self.id = id; self.titel = titel; if id == "neu" { geladen = true } }
    var istNeu: Bool { id == "neu" }

    func start() {
        guard !aktiv else { return }
        aktiv = true
        Task { [weak self] in
            while let s = self, s.aktiv {
                await s.laden()
                let pause: UInt64 = s.laeuft ? 700_000_000 : s.freigaben.contains(where: { $0.status == "wartet" }) ? 1_200_000_000 : 6_000_000_000
                try? await Task.sleep(nanoseconds: pause)
            }
        }
    }
    func stopp() { aktiv = false }

    /// Anderen Chat zeigen (Seitenleiste) oder neuen anfangen
    func wechseln(_ neu: String, titel t: String = "") {
        generation += 1
        id = neu; titel = t; nachrichten = []; freigaben = []; schritte = []; entwurf = ""; laeuft = false; fehler = nil; angeheftet = false
        geladen = neu == "neu"
        if neu == "neu" { ki = UserDefaults.standard.string(forKey: "hubaiKi") ?? "auto" }
        Task { await laden() }
    }

    func laden() async {
        guard !istNeu else { return }
        let gen = generation
        do {
            let j = try await HubaiAPI.post("chat", ["id": id])
            guard gen == generation else { return }
            let roh = j["nachrichten"] as? [[String: Any]] ?? []
            let neu: [ChatNachricht] = roh.enumerated().map { i, n in
                let zeit = (n["zeit"] as? Double).map { String(Int($0)) } ?? String(i)
                return ChatNachricht(id: "\(i)-\(zeit)", wer: n["wer"] as? String ?? "", text: n["text"] as? String ?? "", ki: n["ki"] as? String, schritte: ChatSchritt.liste(n["schritte"]), dauer: (n["dauer"] as? Double).map { Int($0) }, anhaenge: n["anhaenge"] as? [String] ?? [], sprache: n["sprache"] as? Bool ?? false, gestoppt: n["gestoppt"] as? Bool ?? false, abo: ChatAbo(n["abo"]))
            }
            let live = ChatSchritt.liste(j["schritte"])
            if live != schritte { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { schritte = live } }
            laufStart = j["lauf_start"] as? Double
            let e = j["entwurf"] as? String ?? ""
            if neu != nachrichten { withAnimation(.easeOut(duration: 0.25)) { nachrichten = neu } }
            if e != entwurf { entwurf = e }
            let f = (j["freigaben"] as? [[String: Any]] ?? []).map { ChatFreigabe(id: $0["id"] as? String ?? "", aufgabe: $0["aufgabe"] as? String ?? "", status: $0["status"] as? String ?? "", braucht: $0["braucht"] as? String ?? "") }
            if f != freigaben { freigaben = f }
            let l = j["laeuft"] as? Bool ?? false
            if l != laeuft {
                if laeuft && !l { UINotificationFeedbackGenerator().notificationOccurred(.success); entwurf = "" }
                laeuft = l
            }
            if let t = j["titel"] as? String, !t.isEmpty, t != titel { titel = t }
            if let k = j["ki"] as? String, !k.isEmpty, k != ki { ki = k }
            let an = j["angeheftet"] != nil && !(j["angeheftet"] is NSNull)
            if an != angeheftet { angeheftet = an }
            fehler = nil
            geladen = true
        } catch {
            guard gen == generation else { return }
            fehler = error.localizedDescription
        }
    }

    /// gespraech: aus dem Sprachmodus, die Antwort wird vorgelesen (Hubai antwortet dann kurz und gesprochen)
    func senden(_ text: String, anhaenge: [String] = [], sprache: Bool = false, gespraech: Bool = false) async -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty || !anhaenge.isEmpty, !sendet else { return false }
        sendet = true
        defer { sendet = false }
        Vorleser.shared.stopp()
        // gleich zeigen, nicht erst nach der Antwort von hubai
        nachrichten.append(ChatNachricht(id: "lokal-\(Date().timeIntervalSince1970)", wer: "du", text: t, ki: nil, anhaenge: anhaenge, sprache: sprache))
        do {
            var daten: [String: Any] = ["id": id, "text": t, "anhaenge": anhaenge]
            if sprache { daten["sprache"] = true }
            if gespraech { daten["sprachmodus"] = true }
            if istNeu { daten["ki"] = ki }
            let j = try await HubaiAPI.post("chat-senden", daten)
            if let neu = j["id"] as? String, neu != id { generation += 1; id = neu; if titel.isEmpty { titel = String(t.prefix(60)) } }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            laeuft = true
            entwurf = ""
            await laden()
            return true
        } catch {
            fehler = error.localizedDescription
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            await laden()
            return false
        }
    }

    /// Stopp-Knopf (H5): was Hubai schon geschrieben hat, bleibt stehen
    func stoppen() async {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        _ = try? await HubaiAPI.post("chat-stopp", ["id": id])
        await laden()
    }

    /// Antwort nochmal erzeugen: letzte eigene Nachricht erneut schicken
    func nochmal() async {
        guard !laeuft, nachrichten.last(where: { $0.wer != "system" })?.wer != "fehler", let du = nachrichten.last(where: { $0.wer == "du" }) else { return }
        _ = await senden(du.text, anhaenge: du.anhaenge)
    }

    func erneut(_ n: ChatNachricht, mit anbieter: String? = nil) async {
        guard !sendet, !laeuft, n.wer == "fehler", nachrichten.last(where: { $0.wer != "system" }) == n else { return }
        var daten = ["id": id]
        if let karte = n.abo {
            guard let k = anbieter, karte.auswahl.contains(k) else { return }
            daten["abo"] = karte.id
            daten["ki"] = k
        }
        sendet = true
        defer { sendet = false }
        let gen = generation
        do {
            _ = try await HubaiAPI.post("chat-nochmal", daten)
            guard gen == generation else { return }
            generation += 1 // Ältere Abfragen dürfen die verwendete Karte nicht zurückbringen.
            laeuft = true
            await laden()
        } catch {
            guard gen == generation else { return }
            fehler = error.localizedDescription
        }
    }

    func kiSetzen(_ k: String) async {
        ki = k
        UISelectionFeedbackGenerator().selectionChanged()
        if istNeu { UserDefaults.standard.set(k, forKey: "hubaiKi"); return }
        _ = try? await HubaiAPI.post("chat-ki", ["id": id, "ki": k])
    }
    func umbenennen(_ t: String) async {
        guard !istNeu, !t.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        if let j = try? await HubaiAPI.post("chat-umbenennen", ["id": id, "titel": t]), let neu = j["titel"] as? String { titel = neu }
    }
    func anheften() async {
        guard !istNeu else { return }
        let an = !angeheftet
        angeheftet = an
        _ = try? await HubaiAPI.post("chat-anheften", ["id": id, "an": an])
        melden(an ? "Angeheftet" : "Nicht mehr angeheftet")
    }
    func loeschen() async {
        guard !istNeu else { return }
        _ = try? await HubaiAPI.post("chat-loeschen", ["id": id])
        wechseln("neu")
    }

    func freigabe(_ f: ChatFreigabe, ja: Bool) async {
        do { _ = try await HubaiAPI.post("freigabe", ["id": f.id, "ja": ja]); UINotificationFeedbackGenerator().notificationOccurred(ja ? .success : .warning) }
        catch {
            // Verlangt der Server Face ID (403 „erst entsperren“): hier fragen und das Ja noch einmal senden
            let e = error as NSError
            if ja, e.code == 403, e.localizedDescription.contains("entsperren"), await HubaiAPI.entsperren(grund: "„\(f.aufgabe)“ bestätigen") {
                do { _ = try await HubaiAPI.post("freigabe", ["id": f.id, "ja": true]); UINotificationFeedbackGenerator().notificationOccurred(.success) } catch { fehler = error.localizedDescription }
            } else { fehler = e.localizedDescription }
        }
        await laden()
    }

    func melden(_ t: String) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { hinweis = t }
        let jetzt = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in if self?.hinweis == jetzt { withAnimation(.easeOut(duration: 0.25)) { self?.hinweis = nil } } }
    }

    /// Ganzer Chat als Text (Teilen)
    var alsText: String {
        nachrichten.filter { $0.wer == "du" || $0.wer == "claude" }.map { ($0.wer == "du" ? "Antonius: " : "Hubai: ") + ChatParser.klartext($0.text) }.joined(separator: "\n\n")
    }
}

/// Text einer Nachricht: Dateipfade zu Bildern/Videos herausziehen (ältere Antworten ohne Karten)
enum ChatText {
    static let medienMuster = try! NSRegularExpression(pattern: "(?:^|[\\s(„\"`])((?:[\\wÄÖÜäöüß.\\-]+/)(?:[\\wÄÖÜäöüß.\\- ]+?/)*[\\wÄÖÜäöüß.\\- ]*?[\\wÄÖÜäöüß\\-]\\.(?:png|jpe?g|gif|webp|heic|mp4|mov|m4v))(?=$|[\\s),.;:!?“\"`])", options: [.caseInsensitive])

    static func medien(_ t: String) -> [String] {
        var l: [String] = []
        let ns = t as NSString
        for m in medienMuster.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            let p = ns.substring(with: m.range(at: 1))
            if p.lowercased().hasPrefix("http") || p.lowercased().hasPrefix("www") { continue }
            if !l.contains(p) { l.append(p) }
        }
        return Array(l.prefix(9))
    }

    static let pfadMuster = try! NSRegularExpression(pattern: "`[^`\\n]+\\.(?:png|jpe?g|gif|webp|heic|mp4|mov|m4v)`", options: [.caseInsensitive])
    /// Deine Nachricht ohne Foto-Pfade (Antonius 03.12.: „Den Link will ich dazu gar nicht sehen“)
    static func duText(_ t: String) -> String {
        let ns = t as NSString
        var s = pfadMuster.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        if let r = s.range(of: "^\\s*habe ich dir geschickt\\.?", options: [.regularExpression, .caseInsensitive]) { s.removeSubrange(r) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Hubais Text ohne Pfade, die unten als Bild gezeigt werden
    static func ohnePfade(_ t: String, _ pfade: [String]) -> String {
        var s = t
        for p in pfade { s = s.replacingOccurrences(of: "`" + p + "`", with: "").replacingOccurrences(of: p, with: "") }
        return s
    }
    static func istMedium(_ p: String) -> Bool { ["png", "jpg", "jpeg", "gif", "webp", "heic", "mp4", "mov", "m4v"].contains((p as NSString).pathExtension.lowercased()) }
}

/// Was der Chat-Bildschirm von der App braucht (Vorschau, Teilen, Seiten öffnen, Webseiten)
struct ChatUmgebung {
    var oeffnen: (URL) -> Void = { _ in }
    var teilen: (URL, String?) -> Void = { _, _ in }
    var teilenText: (String) -> Void = { _ in }
    var gehe: ([String: Any]) -> Void = { _ in }
    var web: (URL) -> Void = { _ in }
    var schliessen: () -> Void = {}
}

@MainActor
struct ChatAnsicht: View {
    @StateObject var m: ChatModell
    let stil: ChatStil
    let umgebung: ChatUmgebung
    let start: String?

    init(m: ChatModell, stil: ChatStil, umgebung: ChatUmgebung, start: String? = nil) {
        _m = StateObject(wrappedValue: m)
        self.stil = stil
        self.umgebung = umgebung
        self.start = start
    }
    private var akzent: Color { stil.akzent }
    @State private var eingabe = ""
    @State private var auswahl: [PhotosPickerItem] = []
    @State private var fotosAuf = false
    @State private var dateienAuf = false
    @State private var kameraAuf = false
    @State private var anhaenge: [String] = []
    @State private var hochladend = 0
    @State private var ausSprache = false
    @StateObject private var mic = ChatMikro()
    @ObservedObject private var vorleser = Vorleser.shared
    // Sprechen-Knopf: halten = beim Loslassen senden, kurz tippen = freihändig (nochmal tippen = Text ins Feld)
    @State private var gedrueckt = false
    @State private var druckStart = Date()
    @State private var druckStartetMic = false
    @State private var micVorher = ""
    @FocusState private var fokus: Bool
    @State private var seitenleiste = false
    @State private var vollbild: VollbildAuswahl?
    @State private var sprachmodus = false
    @State private var auswahlText: AuswahlTextEintrag?
    @State private var amEnde = true
    @State private var umbenennenAuf = false
    @State private var neuerName = ""
    @State private var loeschenFrage = false
    @State private var bewertung: [String: Int] = (UserDefaults.standard.dictionary(forKey: "hubaiBewertung") as? [String: Int]) ?? [:]
    @State private var gestartet = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                kopf
                if m.istNeu && m.nachrichten.isEmpty && !m.laeuft { leerAnsicht } else { verlauf }
            }
            .background(stil.bg.ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { eingabeBereich }
            // vom linken Rand wischen öffnet die Chats (wie ChatGPT)
            Color.clear.frame(width: 12).frame(maxHeight: .infinity).contentShape(Rectangle()).padding(.top, 64)
                .gesture(DragGesture(minimumDistance: 12).onEnded { v in if v.translation.width > 50 { withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = true } } })
            if seitenleiste {
                Color.black.opacity(0.45).ignoresSafeArea()
                    .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = false } }
                    .transition(.opacity)
                ChatSeitenleiste(stil: stil, aktuell: m.id, laeuftHier: m.laeuft, waehlen: { id, titel in
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = false }
                    m.wechseln(id, titel: titel)
                }, sprachmodus: {
                    withAnimation { seitenleiste = false }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { sprachmodus = true }
                }, gehe: { z in seitenleiste = false; umgebung.gehe(z) }, schliessen: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = false }
                })
                .transition(.move(edge: .leading))
                .gesture(DragGesture(minimumDistance: 16).onEnded { v in if v.translation.width < -60 { withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = false } } })
            }
            if let h = m.hinweis {
                Text(h).font(.subheadline.weight(.semibold)).foregroundColor(stil.text)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Capsule().fill(stil.fl).shadow(color: .black.opacity(0.25), radius: 12, y: 4))
                    .frame(maxWidth: .infinity).padding(.top, 58)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: auswahl) { neu in
            guard !neu.isEmpty else { return }
            let liste = neu
            auswahl = []
            Task { for item in liste { await fotoHochladen(item) } }
        }
        .onChange(of: mic.text) { t in if mic.hoert { eingabe = [micVorher, t].filter { !$0.isEmpty }.joined(separator: " ") } }
        .photosPicker(isPresented: $fotosAuf, selection: $auswahl, maxSelectionCount: 10, matching: .any(of: [.images, .videos]))
        .fileImporter(isPresented: $dateienAuf, allowedContentTypes: [.item], allowsMultipleSelection: true) { erg in
            guard case .success(let urls) = erg else { return }
            Task { for u in urls { await dateiHochladen(u) } }
        }
        .fullScreenCover(isPresented: $kameraAuf) {
            KameraAnsicht { bild in
                kameraAuf = false
                if let bild = bild, let d = bild.jpegData(compressionQuality: 0.85) { Task { await hochladenDaten(d, name: "Foto " + ChatAnsicht.stempel() + ".jpg") } }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $vollbild) { v in BildVollbild(auswahl: v, aktionen: aktionen, schliessen: { vollbild = nil }) }
        .fullScreenCover(isPresented: $sprachmodus) { SprachModus(m: m, stil: stil, schliessen: { sprachmodus = false }) }
        .sheet(item: $auswahlText) { e in TextAuswahl(text: e.text, schliessen: { auswahlText = nil }) }
        .alert("Chat umbenennen", isPresented: $umbenennenAuf) {
            TextField("Name", text: $neuerName)
            Button("Sichern") { let t = neuerName; Task { await m.umbenennen(t) } }
            Button("Abbrechen", role: .cancel) {}
        }
        .confirmationDialog("Chat löschen?", isPresented: $loeschenFrage, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { Task { await m.loeschen() } }
        }
        .onAppear {
            m.start()
            guard !gestartet else { return }
            gestartet = true
            switch start {
            case "sprache": DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { sprachmodus = true }
            case "foto": DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { fotosAuf = true }
            case "kamera": DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { kameraAuf = UIImagePickerController.isSourceTypeAvailable(.camera); if !kameraAuf { fotosAuf = true } }
            default: if m.istNeu { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { fokus = true } }
            }
        }
        .onDisappear { m.stopp(); mic.abbrechen() }
    }

    // MARK: Aktionen für die Karten
    private var aktionen: ChatAktionen {
        var a = ChatAktionen()
        a.oeffnen = umgebung.oeffnen
        a.teilen = umgebung.teilen
        a.web = umgebung.web
        let mid = m.id
        a.gehe = { z in var z = z; if z["b"] as? String == "hubai" { z["id"] = mid }; umgebung.gehe(z) }
        a.senden = { t in Task { _ = await m.senden(t) } }
        a.fragen = { p in if !anhaenge.contains(p) { anhaenge.append(p) }; fokus = true }
        a.vollbild = { l, i in vollbild = VollbildAuswahl(pfade: l, start: i) }
        a.melden = { t in m.melden(t) }
        return a
    }

    // MARK: Kopf (H2): Chats, Titel mit KI-Wahl, neuer Chat
    private static let kiNamen: [(String, String, String)] = [("auto", "Automatisch", "sparkles"), ("claude", "Claude", "asterisk"), ("chatgpt", "ChatGPT", "circle.hexagongrid"), ("gemini", "Gemini", "diamond")]
    private var kiName: String { Self.kiNamen.first { $0.0 == m.ki }?.1 ?? "Automatisch" }

    private var kopf: some View {
        HStack(spacing: 10) {
            rundKnopf("line.3.horizontal", "Alle Chats") { fokus = false; withAnimation(.spring(response: 0.35, dampingFraction: 0.86)) { seitenleiste = true } }
            Spacer(minLength: 0)
            Menu {
                Section("KI") {
                    ForEach(Self.kiNamen, id: \.0) { k in
                        Button { Task { await m.kiSetzen(k.0) } } label: { Label(k.1, systemImage: m.ki == k.0 ? "checkmark" : k.2) }
                    }
                }
                if !m.istNeu {
                    Section {
                        Button { neuerName = m.titel; umbenennenAuf = true } label: { Label("Umbenennen", systemImage: "pencil") }
                        Button { Task { await m.anheften() } } label: { Label(m.angeheftet ? "Nicht mehr anheften" : "Anheften", systemImage: m.angeheftet ? "pin.slash" : "pin") }
                        Button { umgebung.teilenText(m.alsText) } label: { Label("Chat teilen", systemImage: "square.and.arrow.up") }
                        Button(role: .destructive) { loeschenFrage = true } label: { Label("Löschen", systemImage: "trash") }
                    }
                }
            } label: {
                HStack(spacing: 7) {
                    Circle().fill(LinearGradient(colors: [Color(red: 0.3, green: 0.55, blue: 1), Color(red: 0.72, green: 0.58, blue: 1)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 16, height: 16)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(m.istNeu || m.titel.isEmpty ? "Hubai" : m.titel).font(.subheadline.weight(.semibold)).foregroundColor(stil.text).lineLimit(1)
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
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 6)
        .background(stil.bg)
    }

    private func rundKnopf(_ s: String, _ name: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: s).font(.system(size: 16, weight: .semibold)).foregroundColor(stil.text)
                .frame(width: 38, height: 38)
                .background(Circle().fill(stil.fl))
                .overlay(Circle().stroke(stil.rand, lineWidth: 0.5))
        }
        .accessibilityLabel(name)
    }

    // MARK: Neuer Chat (H2): Begrüßung und Vorschläge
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

    private var leerAnsicht: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 20)
            HubaiKugel(groesse: 72, zustand: .ruhe)
                .padding(.bottom, 18)
            Text("\(gruss), Antonius").font(.system(size: 28, weight: .bold)).foregroundColor(stil.text).multilineTextAlignment(.center)
            Text("Was soll ich für dich tun?").font(.body).foregroundColor(stil.leise).padding(.top, 4)
            Spacer(minLength: 20)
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
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { fokus = false }
    }

    // MARK: Verlauf
    private var verlauf: some View {
        ScrollViewReader { leser in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    if !m.geladen && m.nachrichten.isEmpty {
                        HStack(spacing: 10) { ProgressView(); Text("Chat wird geladen …").font(.subheadline).foregroundColor(stil.leise) }
                            .frame(maxWidth: .infinity).padding(.top, 40).transition(.opacity)
                    }
                    ForEach(Array(m.nachrichten.enumerated()), id: \.element.id) { i, n in nachricht(n, i).id(n.id) }
                    ForEach(m.freigaben.filter { $0.status == "wartet" }) { f in freigabeKarte(f) }
                    if m.laeuft || m.sendet { liveTeil.id("denkt").transition(.opacity) }
                    if let f = m.fehler {
                        Label(f, systemImage: "wifi.exclamationmark").font(.footnote).foregroundColor(.red).padding(.top, 4)
                    }
                    Color.clear.frame(height: 6).id("ende")
                        .onAppear { amEnde = true }
                        .onDisappear { amEnde = false }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .overlay(alignment: .bottomTrailing) {
                if !amEnde {
                    Button { withAnimation(.easeOut(duration: 0.3)) { leser.scrollTo("ende", anchor: .bottom) } } label: {
                        Image(systemName: "arrow.down").font(.system(size: 15, weight: .bold)).foregroundColor(stil.text)
                            .frame(width: 38, height: 38).background(Circle().fill(stil.fl)).overlay(Circle().stroke(stil.rand, lineWidth: 0.5))
                            .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                    }
                    .padding(.trailing, 16).padding(.bottom, 10)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.nachrichten.count) { _ in withAnimation(.easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.laeuft) { _ in withAnimation(.easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } }
            .onChange(of: m.schritte.count) { _ in if amEnde { withAnimation(.easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } } }
            .onChange(of: m.entwurf.count / 40) { _ in if amEnde { withAnimation(.easeOut(duration: 0.2)) { leser.scrollTo("ende", anchor: .bottom) } } }
            .onChange(of: m.sendet) { an in if an { withAnimation(.easeOut(duration: 0.25)) { leser.scrollTo("ende", anchor: .bottom) } } }
            .onChange(of: fokus) { an in if an { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { withAnimation { leser.scrollTo("ende", anchor: .bottom) } } } }
            .onChange(of: m.id) { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { leser.scrollTo("ende", anchor: .bottom) } }
        }
    }

    /// Während Hubai arbeitet: Schritte, dann die Antwort Wort für Wort (H5)
    /// Antonius 13.12.: „immer mitangezeigt, wenn was lädt oder gemacht wird … wie bei der Claude-App“
    @ViewBuilder private var liveTeil: some View {
        VStack(alignment: .leading, spacing: 10) {
            LiveSchritte(schritte: m.schritte, akzent: akzent, start: m.laufStart, kompakt: !m.entwurf.isEmpty, sendet: m.sendet && !m.laeuft)
            if !m.entwurf.isEmpty { LiveAntwort(text: m.entwurf, stil: stil, aktionen: aktionen) }
        }
    }

    private func naechsteDu(_ i: Int) -> String? {
        guard i + 1 < m.nachrichten.count else { return nil }
        return m.nachrichten[(i + 1)...].first { $0.wer == "du" }?.text
    }

    @ViewBuilder private func nachricht(_ n: ChatNachricht, _ i: Int) -> some View {
        if n.wer == "du" { duBlase(n) }
        else if n.wer == "system" {
            Text(ChatParser.inline(n.text)).font(.footnote).foregroundColor(stil.leise).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        } else if n.wer == "fehler" {
            VStack(alignment: .leading, spacing: 8) {
                Label(n.text, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundColor(.red)
                if i == m.nachrichten.lastIndex(where: { $0.wer != "system" }) && !m.laeuft && !m.sendet {
                    if let karte = n.abo {
                        ForEach(karte.auswahl, id: \.self) { k in
                            let name = Self.kiNamen.first { $0.0 == k }?.1 ?? k
                            Button { Task { await m.erneut(n, mit: k) } } label: {
                                Label((k == karte.von ? "Erneut mit " : "Einmal weiter mit ") + name, systemImage: "arrow.clockwise")
                                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 34)
                            }
                            .buttonStyle(.bordered).tint(akzent)
                        }
                        Text("Ohne Auswahl bleibt die Anfrage pausiert.").font(.footnote).foregroundColor(stil.leise)
                    } else {
                        Button { Task { await m.erneut(n) } } label: { Label("Nochmal versuchen", systemImage: "arrow.clockwise").font(.subheadline.weight(.semibold)) }
                            .buttonStyle(.bordered).tint(akzent)
                    }
                }
            }
        } else { hubaiAntwort(n, i) }
    }

    private func duBlase(_ n: ChatNachricht) -> some View {
        let text = ChatText.duText(n.text)
        let bilder = n.anhaenge.filter(ChatText.istMedium)
        let andere = n.anhaenge.filter { !ChatText.istMedium($0) }
        return VStack(alignment: .trailing, spacing: 6) {
            if !bilder.isEmpty {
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
            ForEach(andere, id: \.self) { p in DateiKarte(pfad: p, stil: stil, aktionen: aktionen).frame(maxWidth: 260) }
            if !text.isEmpty || n.sprache {
                VStack(alignment: .leading, spacing: 3) {
                    if n.sprache { Label("Sprachnachricht", systemImage: "mic.fill").font(.caption2.weight(.semibold)).foregroundColor(.white.opacity(0.85)) }
                    if !text.isEmpty { Text(ChatParser.inline(text)).font(.body).foregroundColor(.white).tint(.white) }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(akzent))
                .contextMenu {
                    Button { UIPasteboard.general.string = text; m.melden("Kopiert") } label: { Label("Kopieren", systemImage: "doc.on.doc") }
                    Button { eingabe = text; fokus = true } label: { Label("Bearbeiten", systemImage: "pencil") }
                    Button { auswahlText = AuswahlTextEintrag(text: text) } label: { Label("Text auswählen", systemImage: "selection.pin.in.out") }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
    }

    private func hubaiAntwort(_ n: ChatNachricht, _ i: Int) -> some View {
        let extra = ChatText.medien(n.text)
        let text = extra.isEmpty ? n.text : ChatText.ohnePfade(n.text, extra)
        let letzte = i == m.nachrichten.count - 1
        return VStack(alignment: .leading, spacing: 10) {
            if !n.schritte.isEmpty { FertigSchritte(schritte: n.schritte, dauer: n.dauer, akzent: akzent) }
            AntwortInhalt(text: text, stil: stil, aktionen: aktionen, antwort: naechsteDu(i), nachrichtID: n.id)
            if !extra.isEmpty { BilderAnsicht(pfade: extra, stil: stil, aktionen: aktionen) }
            if n.gestoppt { Text("Gestoppt").font(.caption).foregroundColor(stil.leise) }
            if vorleser.aktiv == n.id { VorleseLeiste(stil: stil).transition(.opacity) }
            aktionsZeile(n, letzte: letzte)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Unter jeder Antwort (H5): Kopieren, Vorlesen, Teilen, Nochmal, Daumen
    private func aktionsZeile(_ n: ChatNachricht, letzte: Bool) -> some View {
        let b = bewertung[n.id] ?? 0
        return HStack(spacing: 2) {
            klein("doc.on.doc", "Kopieren") { UIPasteboard.general.string = ChatParser.klartext(n.text); UINotificationFeedbackGenerator().notificationOccurred(.success); m.melden("Kopiert") }
            klein(vorleser.aktiv == n.id ? "speaker.wave.2.fill" : "speaker.wave.2", "Vorlesen", an: vorleser.aktiv == n.id) {
                if vorleser.aktiv == n.id { vorleser.stopp() } else { vorleser.lesen(n.text, id: n.id) }
            }
            klein("square.and.arrow.up", "Teilen") { umgebung.teilenText(ChatParser.klartext(n.text)) }
            if letzte && !m.laeuft { klein("arrow.clockwise", "Nochmal") { Task { await m.nochmal() } } }
            klein(b == 1 ? "hand.thumbsup.fill" : "hand.thumbsup", "Gut", an: b == 1) { bewerten(n.id, 1) }
            klein(b == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown", "Nicht gut", an: b == -1) { bewerten(n.id, -1) }
            Menu {
                Button { auswahlText = AuswahlTextEintrag(text: ChatParser.klartext(n.text)) } label: { Label("Text auswählen", systemImage: "selection.pin.in.out") }
                Button { eingabe = "Zu deiner Antwort: "; fokus = true } label: { Label("Darauf antworten", systemImage: "arrowshape.turn.up.left") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .medium)).foregroundColor(stil.leise).frame(width: 34, height: 32)
            }
            Spacer(minLength: 0)
            if let ki = n.ki, ki != "claude", !ki.isEmpty {
                Text(ki == "chatgpt" ? "ChatGPT" : ki == "gemini" ? "Gemini" : ki).font(.caption2).foregroundColor(stil.leise)
            }
        }
        .padding(.leading, -8)
    }

    private func bewerten(_ id: String, _ w: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        bewertung[id] = bewertung[id] == w ? 0 : w
        UserDefaults.standard.set(bewertung, forKey: "hubaiBewertung")
        if bewertung[id] == -1 { eingabe = "Das war nicht gut, weil "; fokus = true }
    }

    private func klein(_ s: String, _ name: String, an: Bool = false, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Image(systemName: s).font(.system(size: 15, weight: .medium)).foregroundColor(an ? akzent : stil.leise)
                .frame(width: 34, height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(an ? akzent.opacity(0.14) : Color.clear))
        }
        .accessibilityLabel(name)
    }

    private func freigabeKarte(_ f: ChatFreigabe) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Hubai fragt: Darf ich „\(f.aufgabe)“ ausführen?", systemImage: "checkmark.shield").font(.subheadline.weight(.semibold)).foregroundColor(stil.text)
            HStack {
                Button("Nein") { Task { await m.freigabe(f, ja: false) } }.buttonStyle(.bordered)
                Button(f.braucht == "entsperren" ? "Ja, mit Face ID" : "Ja") { Task { await m.freigabe(f, ja: true) } }.buttonStyle(.borderedProminent).tint(akzent)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(stil.fl))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
    }

    // MARK: Eingabe (H2/H5)
    private var leer: Bool { eingabe.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && anhaenge.isEmpty }
    private var vorschlaege: [String] {
        guard !m.laeuft, let l = m.nachrichten.last, l.wer == "claude" else { return [] }
        return ChatParser.vorschlaege(l.text)
    }

    private var eingabeBereich: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !vorschlaege.isEmpty && eingabe.isEmpty {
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
            VStack(alignment: .leading, spacing: 6) {
                if !anhaenge.isEmpty || hochladend > 0 { anhangStreifen }
                if mic.hoert {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform").foregroundColor(.red).scaleEffect(1 + CGFloat(mic.pegel) * 0.4).animation(.easeOut(duration: 0.1), value: mic.pegel)
                        Text(mic.prueft ? "Hubai hört genau hin …" : mic.halten ? "Loslassen zum Senden" : "Ich höre zu … Pfeil schickt ab, Stopp schreibt ins Feld").font(.caption).foregroundColor(stil.leise)
                    }
                    .padding(.horizontal, 4)
                }
                TextField(mic.hoert ? "Ich höre zu …" : "Nachricht an Hubai", text: $eingabe, axis: .vertical)
                    .lineLimit(1...8)
                    .focused($fokus)
                    .foregroundColor(stil.text)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                    .onChange(of: fokus) { an in if an && mic.hoert { mic.stop() } }
                HStack(spacing: 10) {
                    Menu {
                        Button { fotosAuf = true } label: { Label("Fotos", systemImage: "photo.on.rectangle") }
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            Button { kameraAuf = true } label: { Label("Kamera", systemImage: "camera") }
                        }
                        Button { dateienAuf = true } label: { Label("Dateien", systemImage: "folder") }
                    } label: {
                        Image(systemName: hochladend > 0 ? "hourglass" : "plus")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(stil.leise)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(stil.fl2))
                    }
                    .accessibilityLabel("Foto oder Datei anhängen")
                    Spacer()
                    if m.laeuft && leer && !mic.hoert {
                        Button { Task { await m.stoppen() } } label: {
                            RoundedRectangle(cornerRadius: 3).fill(stil.hell ? Color.white : Color.black).frame(width: 12, height: 12)
                                .frame(width: 34, height: 34).background(Circle().fill(stil.text))
                        }
                        .accessibilityLabel("Stopp")
                    } else if mic.hoert {
                        // Antonius 13.12.: wie Claude, aus der Aufnahme wird rechts ein Pfeil zum direkten Abschicken
                        micKnopf
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            mic.sendenNachStopp = true
                            if !mic.prueft { mic.stop() }
                        } label: {
                            ZStack {
                                Circle().fill(akzent)
                                if mic.prueft || mic.sendenNachStopp { ProgressView().tint(.white) }
                                else { Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundColor(.white) }
                            }
                            .frame(width: 34, height: 34)
                        }
                        .accessibilityLabel("Aufnahme senden")
                        .transition(.scale.combined(with: .opacity))
                    } else if leer {
                        micKnopf
                        Button { fokus = false; sprachmodus = true } label: {
                            Image(systemName: "waveform").font(.system(size: 15, weight: .bold)).foregroundColor(stil.hell ? .white : .black)
                                .frame(width: 34, height: 34).background(Circle().fill(stil.text))
                        }
                        .accessibilityLabel("Sprachmodus")
                    } else { sendenKnopf }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(stil.fl))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(stil.rand, lineWidth: 0.5))
            .padding(.horizontal, 10)
        }
        .padding(.top, 6)
        .padding(.bottom, 6)
        .background(stil.bg.opacity(0.96).ignoresSafeArea(edges: .bottom))
    }

    private var sendenKnopf: some View {
        let aus = hochladend > 0 || m.sendet || m.laeuft
        return Button { abschicken(sprache: ausSprache) } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(aus ? Color.gray.opacity(0.5) : akzent))
        }
        .disabled(aus)
        .accessibilityLabel("Senden")
    }

    // Mikrofon (Antonius 03.12.: „keine Sprachnachricht mehr, wenn ich schon im Chat bin“)
    private var micKnopf: some View {
        ZStack {
            Circle().fill(mic.hoert ? (mic.prueft ? Color.gray : Color.red) : stil.fl2)
            if mic.hoert {
                RoundedRectangle(cornerRadius: 3).fill(Color.white).frame(width: 12, height: 12)
            } else {
                Image(systemName: "mic").font(.system(size: 16, weight: .semibold)).foregroundColor(stil.leise)
            }
        }
        .frame(width: 34, height: 34)
        .scaleEffect(gedrueckt ? 1.15 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: gedrueckt)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !gedrueckt else { return }
                gedrueckt = true
                druckStart = Date()
                druckStartetMic = false
                if mic.hoert { return }
                guard !m.laeuft else { return }
                druckStartetMic = true
                micVorher = eingabe.trimmingCharacters(in: .whitespacesAndNewlines)
                fokus = false
                Vorleser.shared.stopp()
                mic.start { text, fehler in micFertig(text, fehler: fehler) }
            }
            .onEnded { _ in
                gedrueckt = false
                if druckStartetMic {
                    if Date().timeIntervalSince(druckStart) > 0.45 { mic.sendenNachStopp = true; mic.stop() }
                    else { mic.halten = false }
                } else if mic.hoert { mic.stop() }
            })
        .accessibilityLabel(mic.hoert ? "Aufnahme stoppen" : "Diktieren")
        .accessibilityAddTraits(.isButton)
    }

    private func micFertig(_ text: String, fehler: String?) {
        let t = [micVorher, text.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: " ")
        if let f = fehler, text.isEmpty { m.fehler = f }
        eingabe = t
        if !text.isEmpty { ausSprache = true }
        if mic.sendenNachStopp && !t.isEmpty { abschicken(sprache: true) }
        mic.sendenNachStopp = false
    }

    private func abschicken(sprache: Bool) {
        let t = eingabe
        let mit = anhaenge
        guard !(t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && mit.isEmpty), hochladend == 0 else { return }
        eingabe = ""
        anhaenge = []
        ausSprache = false
        Task {
            if !(await m.senden(t, anhaenge: mit, sprache: sprache)) {
                if eingabe.isEmpty { eingabe = t }
                if anhaenge.isEmpty { anhaenge = mit }
            }
        }
    }

    // Angehängt, aber noch nicht gesendet: kleine Vorschau mit x
    private var anhangStreifen: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(anhaenge, id: \.self) { p in
                    ZStack(alignment: .topTrailing) {
                        vorschau(p).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button { anhaenge.removeAll { $0 == p } } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundColor(.white)
                                .frame(width: 20, height: 20).background(Circle().fill(Color.black.opacity(0.6)))
                        }
                        .padding(4)
                        .accessibilityLabel("Entfernen")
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
            VStack(spacing: 2) {
                Image(systemName: sf.0).font(.title3).foregroundColor(sf.1)
                Text((p as NSString).pathExtension.uppercased()).font(.caption2.weight(.semibold)).foregroundColor(stil.leise)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(stil.fl2)
        }
    }

    static func stempel() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"; return f.string(from: Date()) }

    private func fotoHochladen(_ item: PhotosPickerItem) async {
        do {
            guard var daten = try await item.loadTransferable(type: Data.self) else { return }
            let istVideo = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
            var endung = istVideo ? "mov" : "jpg"
            if !istVideo, let b = UIImage(data: daten), let j = b.jpegData(compressionQuality: 0.85) { daten = j } else if !istVideo { endung = "heic" }
            await hochladenDaten(daten, name: (istVideo ? "Video " : "Foto ") + ChatAnsicht.stempel() + "." + endung)
        } catch {
            m.fehler = error.localizedDescription
        }
    }

    private func dateiHochladen(_ u: URL) async {
        let zugriff = u.startAccessingSecurityScopedResource()
        defer { if zugriff { u.stopAccessingSecurityScopedResource() } }
        do { await hochladenDaten(try Data(contentsOf: u), name: u.lastPathComponent) } catch { m.fehler = error.localizedDescription }
    }

    /// In die Ablage (Eingang), dann als Anhang an die nächste Nachricht (kein Pfad im Text)
    private func hochladenDaten(_ daten: Data, name: String) async {
        hochladend += 1
        m.laedtHoch = true
        defer { hochladend -= 1; m.laedtHoch = hochladend > 0 }
        do {
            let pfad = try await HubaiAPI.hochladen(daten, name: name)
            if !pfad.isEmpty, !anhaenge.contains(pfad) { anhaenge.append(pfad) }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            m.fehler = error.localizedDescription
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

/// Sprechen im nativen Chat: nutzt dieselbe Spracherkennung wie die Seite (Sprache.shared)
@MainActor
final class ChatMikro: ObservableObject {
    @Published var hoert = false
    @Published var text = ""
    @Published var pegel: Double = 0
    @Published var halten = true
    @Published var prueft = false   // Mikrofon ist aus, hubai prüft den Text noch (genaue Erkennung)
    var sendenNachStopp = false
    private var fertig: ((String, String?) -> Void)?

    func start(fertig: @escaping (String, String?) -> Void) {
        self.fertig = fertig
        text = ""; pegel = 0; halten = true; sendenNachStopp = false; prueft = false
        hoert = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Sprache.shared.start(melden: { [weak self] d in Task { @MainActor in self?.empfang(d) } })
    }
    private func empfang(_ d: [String: Any]) {
        guard hoert else { return }
        if d["art"] as? String == "pegel" { pegel = (d["wert"] as? Float).map(Double.init) ?? (d["wert"] as? Double) ?? 0; return }
        text = d["text"] as? String ?? text
        if d["prueft"] as? Bool == true { prueft = true; pegel = 0 }
        if d["fertig"] as? Bool == true {
            hoert = false; prueft = false
            let f = fertig; fertig = nil
            f?(text, d["fehler"] as? String)
        }
    }
    func stop() { guard hoert else { return }; Sprache.shared.stop() }
    func abbrechen() { guard hoert else { return }; fertig = nil; hoert = false; Sprache.shared.stop() }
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
    var zu: (() -> Void)?

    init(id: String, titel: String, stil: ChatStil, hintergrund: UIColor, hell: Bool, start: String?, umgebung: ChatUmgebung) {
        let m = ChatModell(id: id, titel: titel)
        if id == "neu" { m.ki = UserDefaults.standard.string(forKey: "hubaiKi") ?? "auto" }
        self.hell = hell
        bg = hintergrund
        super.init(rootView: ChatAnsicht(m: m, stil: stil, umgebung: umgebung, start: start))
        overrideUserInterfaceStyle = hell ? .light : .dark
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = bg
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil { zu?(); zu = nil }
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

/// Liste aller Schritte mit Uhrzeit (L3). laufend = der letzte Schritt läuft noch.
private struct SchrittVerlauf: View {
    let schritte: [ChatSchritt]
    let laufend: Bool
    let akzent: Color
    @State private var puls = false
    private static let uhr: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(schritte.enumerated()), id: \.element.id) { i, s in
                let jetzt = laufend && i == schritte.count - 1
                HStack(alignment: .top, spacing: 10) {
                    ZStack {
                        Circle().fill(jetzt ? akzent.opacity(0.18) : (s.fehler ? Color.red.opacity(0.15) : Color.green.opacity(0.15)))
                        if jetzt {
                            Circle().fill(akzent).frame(width: 8, height: 8).scaleEffect(puls ? 1.25 : 0.8)
                                .animation(.easeInOut(duration: 0.8).repeatForever(), value: puls)
                                .onAppear { puls = true }
                        } else {
                            Image(systemName: s.fehler ? "xmark" : "checkmark").font(.system(size: 10, weight: .bold)).foregroundColor(s.fehler ? .red : .green)
                        }
                    }
                    .frame(width: 22, height: 22)
                    Text(jetzt ? s.jetzt : s.text)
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

/// Während Hubai arbeitet: immer der aktuelle Schritt, weicher Übergang zum nächsten, antippen = Verlauf (L1–L3)
struct LiveSchritte: View {
    let schritte: [ChatSchritt]
    let akzent: Color
    var start: Double? = nil        // Laufbeginn auf hubai (ms), für die mitlaufende Zeit
    var kompakt = false             // Text kommt schon: nur die Kopfzeile, Verlauf per Tipp
    var sendet = false              // Nachricht ist unterwegs, hubai hat noch nicht angefangen
    @State private var offen = false
    @State private var lokalStart = Date()
    @State private var haken = false
    private var aktuell: ChatSchritt { schritte.last ?? ChatSchritt(id: "start", zeit: 0, text: "", jetzt: sendet ? "Wird gesendet" : "Hubai überlegt", fehler: false) }
    private var fertige: [ChatSchritt] { Array(schritte.dropLast()) }
    private func sekunden(_ jetzt: Date) -> Int {
        let s = start.map { jetzt.timeIntervalSince1970 - $0 / 1000 } ?? jetzt.timeIntervalSince(lokalStart)
        return max(0, Int(s < 0 || s > 3600 ? jetzt.timeIntervalSince(lokalStart) : s))
    }
    private func dauer(_ n: Int) -> String { n < 60 ? "\(n) s" : "\(n / 60):\(String(format: "%02d", n % 60)) Min" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { offen.toggle() }
            } label: {
                HStack(spacing: 10) {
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
                    Spacer(minLength: 4)
                    TimelineView(.periodic(from: .now, by: 1)) { k in
                        Text(dauer(sekunden(k.date))).font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                    }
                    if schritte.count > 1 {
                        Image(systemName: offen ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 6).padding(.horizontal, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Antonius 13.12.: alles mitbeobachten wie in der Claude-App, die letzten erledigten Schritte stehen immer da
            if !offen && !kompakt && !fertige.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(fertige.suffix(3)) { f in
                        HStack(spacing: 8) {
                            Image(systemName: f.fehler ? "xmark" : "checkmark").font(.system(size: 9, weight: .bold)).foregroundColor(f.fehler ? .red : .green)
                                .frame(width: 26)
                            Text(f.text.isEmpty ? f.jetzt : f.text).font(.footnote).foregroundColor(.secondary).lineLimit(1)
                        }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if fertige.count > 3 {
                        Text("+ \(fertige.count - 3) weitere").font(.caption).foregroundColor(.secondary).padding(.leading, 34)
                    }
                }
                .padding(.leading, 4)
            }
            if offen && schritte.count > 1 {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Was Hubai macht").font(.footnote).foregroundColor(.secondary)
                    SchrittVerlauf(schritte: schritte, laufend: true, akzent: akzent)
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color(uiColor: .secondarySystemBackground)))
                .transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: aktuell.id)
        .animation(.easeOut(duration: 0.25), value: kompakt)
        .onChange(of: schritte.count) { _ in
            // kurz ein Haken, dann der neue Schritt
            withAnimation(.easeOut(duration: 0.15)) { haken = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { withAnimation(.easeIn(duration: 0.2)) { haken = false } }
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
