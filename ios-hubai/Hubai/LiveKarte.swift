// Live-Karte im Chat (Antonius 24.12., Entwurf G2): PC oder Home-Server als bewegtes Bild, darunter Hubais Schritte, „Groß“ und „Stopp“.
// Dieselben Regeln wie im Web (homeserver/hausmeister/zentrale-lib/neu-9-geraete.js), derselbe Strom (/z/geraete-live).
import AVFoundation
import Combine
import SwiftUI
import UIKit

// MARK: - Was hubai schickt

/// Was Hubai mit dieser Antwort an einem Bildschirm getan hat
struct LiveSchirm: Equatable {
    struct Schritt: Equatable {
        let text: String
        let jetzt: Bool
        let fehler: Bool
    }
    static let namen = ["pc": "Mein PC", "server": "Home-Server"]

    let id: String
    let pc: String          // Name des PCs, falls es mehrere gibt
    let geraet: String      // genau dieses Gerät, nur im Live-Gespräch bekannt
    let nr: Int             // Nummer der Karte im Live-Gespräch, sonst 0
    let schritte: [Schritt]

    init?(_ roh: Any?) {
        guard let j = roh as? [String: Any], let kennung = j["id"] as? String, LiveSchirm.namen[kennung] != nil else { return nil }
        id = kennung
        pc = j["pc"] as? String ?? ""
        geraet = j["geraet"] as? String ?? ""
        nr = (j["nr"] as? NSNumber)?.intValue ?? 0
        schritte = (j["schritte"] as? [[String: Any]] ?? []).map { s in
            Schritt(text: s["text"] as? String ?? "", jetzt: s["jetzt"] as? Bool ?? false, fehler: s["fehler"] as? Bool ?? false)
        }
    }
}

/// Eine Stelle im Chat, an der ein Gerät live zu sehen sein kann
struct LivePlatz: Identifiable, Equatable {
    enum Art { case lauf, text, auto }   // Hubai arbeitet gerade, von ihm in die Antwort geschrieben, von selbst dazu
    static let ruhe: Double = 10 * 60_000   // so lange läuft das Bild nach der Antwort weiter

    let geraet: String
    let art: Art
    let nachricht: String?
    let schirm: LiveSchirm?
    let lauf: String?
    let beginn: Double      // wann Hubai mit dieser Aufgabe angefangen hat (Unix-Millisekunden)
    let zeit: Double        // wann die Antwort da war
    var id: String { (nachricht ?? "lauf") + "/" + geraet }
    var frisch: Bool { art == .lauf || Date().timeIntervalSince1970 * 1000 - zeit < LivePlatz.ruhe }

    static func alle(_ nachrichten: [ChatNachricht], laeuft: Bool, schirm: LiveSchirm?, lauf: String?, start: Double?) -> [LivePlatz] {
        var aus: [LivePlatz] = []
        for n in nachrichten where n.wer == "claude" && (!n.live.isEmpty || n.schirm != nil) {
            let zeit = n.zeit ?? 0
            let beginn = zeit - Double(n.dauer ?? 0) * 1000
            for g in n.live {
                aus.append(LivePlatz(geraet: g, art: .text, nachricht: n.id, schirm: n.schirm?.id == g ? n.schirm : nil, lauf: n.laufId, beginn: beginn, zeit: zeit))
            }
            if let s = n.schirm, !n.live.contains(s.id) {
                aus.append(LivePlatz(geraet: s.id, art: .auto, nachricht: n.id, schirm: s, lauf: n.laufId, beginn: beginn, zeit: zeit))
            }
        }
        if laeuft, let s = schirm {
            aus.append(LivePlatz(geraet: s.id, art: .lauf, nachricht: nil, schirm: s, lauf: lauf, beginn: start ?? 0, zeit: 0))
        }
        return aus
    }
}

// MARK: - Der Strom

/// Eine Verbindung zu /z/geraete-live. Je Rahmen: 4 Byte Länge Kopf, 4 Byte Länge Bild, Kopf (JSON), Bild (H.264 mit Längen davor oder JPEG).
/// Zerlegt wird auf einer eigenen Warteschlange. Alles, was die Anzeige berührt, geht der Reihe nach auf den Hauptthread.
final class LiveStrom: NSObject, URLSessionDataDelegate {
    enum Ereignis {
        case video(CMSampleBuffer, Bool, CGSize)   // true = Vollbild
        case foto(UIImage)              // Einzelbild, falls das Gerät kein H.264 liefert
        case zeiger(CGPoint)            // Mauszeiger am PC, 0…1
        case hinkt                      // Bilder kommen dauerhaft zu spät: frisch verbinden statt hinterherlaufen
        case ende(String, Bool)         // Grund, falls bekannt; true = es bleibt dabei, nicht neu verbinden
    }

    private let melden: @MainActor (Ereignis) -> Void
    private var sitzung: URLSession?
    private var puffer = Data()
    private var status = 200
    private var grund = ""
    private var form: CMVideoFormatDescription?
    private var fassung = ""
    private var zeiger = CGPoint(x: -1, y: -1)
    private var kuerzester = Double.infinity   // kleinster Abstand zwischen Aufnahme und Ankunft
    private var zuSpaet = 0

    /// seit: warum es laufen soll. "jetzt" = angetippt, eine Zeit = Beginn von Hubais Aufgabe. Nach Esc am PC entscheidet danach hubai.
    init(id: String, seit: String, melden: @escaping @MainActor (Ereignis) -> Void) {
        self.melden = melden
        super.init()
        var k = URLComponents(url: Verbindung.basis.appendingPathComponent("z/geraete-live"), resolvingAgainstBaseURL: false)
        k?.queryItems = [URLQueryItem(name: "id", value: id), URLQueryItem(name: "art", value: ""), URLQueryItem(name: "seit", value: seit)]
        guard let u = k?.url else { return }
        // Steht der Bildschirm still, kommt trotzdem regelmäßig ein Lebenszeichen. 25 Sekunden Stille heißt: Verbindung weg.
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        let einst = URLSessionConfiguration.default
        einst.timeoutIntervalForRequest = 25
        einst.urlCache = nil
        let schlange = OperationQueue()
        schlange.maxConcurrentOperationCount = 1
        let s = URLSession(configuration: einst, delegate: self, delegateQueue: schlange)
        sitzung = s
        s.dataTask(with: r).resume()
    }

    func stopp() {
        sitzung?.invalidateAndCancel()
        sitzung = nil
    }

    /// Kein Task: Nur die Hauptwarteschlange hält die Reihenfolge der Bilder sicher ein.
    private func sagen(_ e: Ereignis) {
        let melden = self.melden
        DispatchQueue.main.async { MainActor.assumeIsolated { melden(e) } }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        status = (response as? HTTPURLResponse)?.statusCode ?? 0
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard status == 200 else {
            if puffer.count < 20_000 { puffer.append(data) }   // Meldung lesen, mehr nicht
            return
        }
        puffer.append(data)
        var i = 0
        while puffer.count - i >= 8 {
            let k = zahl(i), b = zahl(i + 4)
            guard k <= 10_000, b <= 30_000_000 else {
                puffer = Data()
                dataTask.cancel()
                sagen(.ende("Das Bild ist nicht lesbar.", false))
                return
            }
            guard puffer.count - i >= 8 + k + b else { break }
            let kopf = Data(puffer[(i + 8)..<(i + 8 + k)])
            let bild = Data(puffer[(i + 8 + k)..<(i + 8 + k + b)])
            i += 8 + k + b
            if let j = (try? JSONSerialization.jsonObject(with: kopf)) as? [String: Any] { rahmen(j, bild) }
        }
        if i > 0 { puffer = Data(puffer[i...]) }   // Data neu anlegen, damit die Zählung wieder bei 0 beginnt
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        if (error as NSError?)?.code == NSURLErrorCancelled { return }
        if status == 423 { grund = "Hubai ist gesperrt." }
        else if status != 200 {
            let j = (try? JSONSerialization.jsonObject(with: puffer)) as? [String: Any]
            grund = j?["fehler"] as? String ?? "Keine Verbindung zu Hubai"
        } else if error != nil, grund.isEmpty { grund = "Keine Verbindung zu Hubai" }
        let bleibt = status == 403 || grund == "gestoppt" || grund.contains("Esc am PC gestoppt")
        sagen(.ende(grund, bleibt))
    }

    private func zahl(_ i: Int) -> Int {
        Int(puffer[i]) << 24 | Int(puffer[i + 1]) << 16 | Int(puffer[i + 2]) << 8 | Int(puffer[i + 3])
    }

    /// Wie im Web: mehr als 20 Bilder in Folge über 1,5 Sekunden zurück
    private func spaet(_ t: Double) -> Bool {
        let abstand = ProcessInfo.processInfo.systemUptime * 1000 - t
        kuerzester = abstand < kuerzester ? abstand : kuerzester + 0.02
        zuSpaet = abstand - kuerzester > 1500 ? zuSpaet + 1 : 0
        return zuSpaet > 20
    }

    private func rahmen(_ j: [String: Any], _ bild: Data) {
        if let e = j["ende"] as? String { grund = e; return }
        if let t = j["t"] as? Double, spaet(t) { return sagen(.hinkt) }
        guard j["lebt"] == nil else { return }
        if let m = j["m"] as? [Double], m.count == 2, m[0] != Double(zeiger.x) || m[1] != Double(zeiger.y) {
            zeiger = CGPoint(x: m[0], y: m[1])
            sagen(.zeiger(zeiger))
        }
        guard !bild.isEmpty else { return }
        let art = j["c"] as? String ?? ""
        if art == "jpeg" {
            if let f = UIImage(data: bild) { sagen(.foto(f)) }
            return
        }
        let voll = j["k"] != nil
        if voll, let d = j["d"] as? String, art + d != fassung, let roh = Data(base64Encoded: d) {
            form = LiveStrom.beschreibung(roh)
            fassung = art + d
        }
        guard let form, let probe = LiveStrom.probe(bild, form, voll: voll) else { return }
        let m = CMVideoFormatDescriptionGetDimensions(form)
        sagen(.video(probe, voll, CGSize(width: CGFloat(m.width), height: CGFloat(m.height))))
    }

    /// avcC (ISO 14496-15) → Formatbeschreibung: SPS und PPS herauslesen
    static func beschreibung(_ d: Data) -> CMVideoFormatDescription? {
        let b = [UInt8](d)
        guard b.count > 6 else { return nil }
        let laenge = Int32(b[4] & 3) + 1
        var i = 5
        var saetze: [[UInt8]] = []
        for maske in [UInt8(0x1f), UInt8(0xff)] {
            guard i < b.count else { return nil }
            let anzahl = Int(b[i] & maske)
            i += 1
            for _ in 0..<anzahl {
                guard i + 2 <= b.count else { return nil }
                let n = Int(b[i]) << 8 | Int(b[i + 1])
                i += 2
                guard n > 0, i + n <= b.count else { return nil }
                saetze.append(Array(b[i..<(i + n)]))
                i += n
            }
        }
        guard saetze.count >= 2 else { return nil }
        // Alle Sätze hintereinander in einen Speicher, dann bleiben die Zeiger während des Aufrufs gültig
        let alles = saetze.flatMap { $0 }
        let groessen = saetze.map(\.count)
        var form: CMFormatDescription?
        let ok = alles.withUnsafeBufferPointer { p -> OSStatus in
            guard let anfang = p.baseAddress else { return -1 }
            var zeiger: [UnsafePointer<UInt8>] = []
            var ab = 0
            for n in groessen { zeiger.append(anfang + ab); ab += n }
            return CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: kCFAllocatorDefault, parameterSetCount: zeiger.count, parameterSetPointers: zeiger, parameterSetSizes: groessen, nalUnitHeaderLength: laenge, formatDescriptionOut: &form)
        }
        return ok == noErr ? form : nil
    }

    private static func probe(_ d: Data, _ form: CMVideoFormatDescription, voll: Bool) -> CMSampleBuffer? {
        var block: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: d.count, blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: d.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == noErr, let block else { return nil }
        let kopiert = d.withUnsafeBytes { p -> OSStatus in
            guard let anfang = p.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: anfang, blockBuffer: block, offsetIntoDestination: 0, dataLength: d.count)
        }
        guard kopiert == noErr else { return nil }
        var zeit = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var groesse = d.count
        var probe: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: form, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &zeit, sampleSizeEntryCount: 1, sampleSizeArray: &groesse, sampleBufferOut: &probe) == noErr, let probe else { return nil }
        // Jedes Bild sofort zeigen: Es zählt, was gerade am Gerät zu sehen ist, nicht ein gleichmäßiger Takt
        if let l = CMSampleBufferGetSampleAttachmentsArray(probe, createIfNecessary: true), CFArrayGetCount(l) > 0 {
            let a = unsafeBitCast(CFArrayGetValueAtIndex(l, 0), to: CFMutableDictionary.self)
            func ja(_ k: CFString) { CFDictionarySetValue(a, Unmanaged.passUnretained(k).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque()) }
            ja(kCMSampleAttachmentKey_DisplayImmediately)
            if !voll { ja(kCMSampleAttachmentKey_NotSync) }
        }
        return probe
    }
}

// MARK: - Bildfläche

final class LiveBild: UIView {
    let ebene = AVSampleBufferDisplayLayer()
    private let foto = UIImageView()
    private let pfeil = CAShapeLayer()
    private var zeiger: CGPoint?
    private var wartetAufVoll = true
    var fensterWechsel: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        ebene.videoGravity = .resizeAspect
        layer.addSublayer(ebene)
        foto.contentMode = .scaleAspectFit
        foto.isHidden = true
        addSubview(foto)
        // Der PC schickt den Mauszeiger nur als Ort, gemalt wird er hier (dieselbe Form wie im Web)
        let ecken: [(CGFloat, CGFloat)] = [(0, 17), (4, 13.4), (6.8, 19.6), (9.6, 18.4), (6.9, 12.4), (12.4, 12.4)]
        let weg = UIBezierPath()
        weg.move(to: .zero)
        for (x, y) in ecken { weg.addLine(to: CGPoint(x: x, y: y)) }
        weg.close()
        pfeil.path = weg.cgPath
        pfeil.fillColor = UIColor.white.cgColor
        pfeil.strokeColor = UIColor.black.cgColor
        pfeil.lineWidth = 1.3
        pfeil.anchorPoint = .zero
        pfeil.isHidden = true
        layer.addSublayer(pfeil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        fensterWechsel?()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ebene.frame = bounds
        foto.frame = bounds
        if let z = zeiger {
            let s = max(0.45, bounds.width / 1280)
            pfeil.setAffineTransform(CGAffineTransform(scaleX: s, y: s))
            pfeil.position = CGPoint(x: z.x * bounds.width, y: z.y * bounds.height)
        }
        pfeil.isHidden = zeiger == nil
        CATransaction.commit()
    }

    func zeigen(_ p: CMSampleBuffer, voll: Bool) {
        // Nach einem Fehler oder einer Pause im Hintergrund geht es erst mit dem nächsten Vollbild weiter
        if ebene.status == .failed || ebene.requiresFlushToResumeDecoding {
            ebene.flush()
            wartetAufVoll = true
        }
        if voll { wartetAufVoll = false }
        if !wartetAufVoll { ebene.enqueue(p) }
    }
    func zeigen(_ f: UIImage) { foto.image = f; foto.isHidden = false }
    func zeigen(_ z: CGPoint) { zeiger = z; setNeedsLayout() }
    func leeren() {
        ebene.flushAndRemoveImage()
        wartetAufVoll = true
        foto.image = nil
        foto.isHidden = true
        zeiger = nil
        setNeedsLayout()
    }
}

/// Es gibt je Gerät nur eine Bildfläche. Sie hängt an der Karte, die gerade dran ist; zieht die Karte um, läuft das Bild weiter.
private struct LiveBildAnsicht: UIViewRepresentable {
    let bild: LiveBild
    let dran: Bool

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .black
        v.isUserInteractionEnabled = false
        return v
    }
    func updateUIView(_ v: UIView, context: Context) {
        guard dran, bild.superview !== v else { return }
        bild.frame = v.bounds
        bild.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        v.addSubview(bild)
    }
}

// MARK: - Zustand je Gerät

@MainActor
final class LiveGeraet: ObservableObject {
    enum Lage: Equatable {
        case ruht               // keine Karte zu sehen
        case an                 // verbindet oder läuft
        case nein(String)       // geht gerade nicht, mit Grund
        case aus(String)        // angehalten, bis er oder eine neue Aufgabe es will
    }
    private static var alle: [String: LiveGeraet] = [:]
    static func von(_ id: String) -> LiveGeraet {
        if let g = alle[id] { return g }
        let g = LiveGeraet(id)
        alle[id] = g
        return g
    }

    let id: String
    let bild = LiveBild()
    @Published private(set) var lage = Lage.ruht
    @Published private(set) var live = false {          // es kommt gerade ein Bild
        didSet { if live != oldValue { LiveGeraet.wachHalten() } }
    }
    /// Wer Hubai bei der Arbeit oder im Gespräch zusieht, tippt nicht: Der Bildschirm bleibt so lange an. Danach gilt wieder die normale Sperre.
    private static func wachHalten() {
        let an = alle.values.contains { $0.live && $0.platz?.art == .lauf }
        if UIApplication.shared.isIdleTimerDisabled != an { UIApplication.shared.isIdleTimerDisabled = an }
    }
    @Published private(set) var hinweis: String?        // steht über dem Bild, z. B. „Verbinde …“
    @Published private(set) var seiten: CGFloat = 16 / 9
    @Published private(set) var name = ""
    @Published private(set) var traeger: UUID?          // welche Karte das Bild gerade zeigt
    private(set) var ziel = ""

    /// Alle Karten, die dieses Gerät gerade zeigen wollen. Das Bild hat immer nur eine.
    private struct Karte {
        let id: UUID
        var platz: LivePlatz
        let rang: Int           // 0 im Chat, 1 im Live-Gespräch darüber, 2 dort in „Groß“
    }
    private var karten: [Karte] = []
    private var dran: Karte? {
        let oben = karten.map(\.rang).max()
        return karten.last { $0.rang == oben }
    }
    private var chatStand: (lage: Lage, lauf: String?, gestoppt: (um: Double, lauf: String?)?)?   // wie es im Chat stand, bevor das Gespräch das Bild nahm
    /// Das Bild ist gerade im Live-Gespräch zu sehen
    var imGespraech: Bool { live && traeger != nil && (dran?.rang ?? 0) > 0 }
    var inGross: Bool { dran?.rang == 2 }

    private var platz: LivePlatz?
    private var lauf: String?
    private var gestoppt: (um: Double, lauf: String?)?
    private var gesucht = ""
    private var haltUm = Date.distantPast
    private var strom: LiveStrom?
    private var seit = "0"
    private var versuch = 0
    private var fehlschlaege = 0
    private var ruhe: Task<Void, Never>?

    private init(_ id: String) {
        self.id = id
        bild.fensterWechsel = { [weak self] in self?.fensterPruefen() }
    }

    /// Läuft das Bild gerade an dieser Stelle im Chat?
    func laeuft(an p: LivePlatz) -> Bool { lage == .an && platz?.id == p.id }

    // MARK: Freigabe der App

    /// Liegt der Sichtschutz über der App, ist sie gesperrt oder im Hintergrund, fließt kein Bild. Die Karten bleiben stehen und machen danach weiter.
    private static var frei = false
    static func freigabe(_ an: Bool) {
        guard an != frei else { return }
        frei = an
        for g in alle.values { if an { g.zurueck() } else { g.trennen() } }
    }

    private func zurueck() {
        guard strom == nil else { return }   // ohne Karte beendet ruhenFalls das Bild gleich wieder
        switch lage {
        case .an where !ziel.isEmpty: verbinden()
        case .an, .nein: starten(seit)   // vielleicht läuft das Programm am PC inzwischen
        case .ruht, .aus: break
        }
    }

    // MARK: Karte kommt und geht

    /// Die Karte im Live-Gespräch hat Vorrang vor der im Chat darunter. Diese wartet und bekommt das Bild danach zurück.
    func da(_ karte: UUID, _ p: LivePlatz, rang: Int = 0) {
        if let i = karten.firstIndex(where: { $0.id == karte }) { karten[i].platz = p }
        else { karten.append(Karte(id: karte, platz: p, rang: rang)) }
        guard let neu = dran, neu.id == karte else { return }
        if rang > 0, chatStand == nil { chatStand = (lage, lauf, gestoppt) }
        nehmen(neu)
    }

    func weg(_ karte: UUID) {
        karten.removeAll { $0.id == karte }
        guard traeger == karte else { return }
        let neu = dran
        if (neu?.rang ?? 0) == 0, let v = chatStand {
            chatStand = nil
            lauf = v.lauf
            if case .aus(let text) = v.lage {
                // Im Chat war angehalten, das bleibt auch nach dem Gespräch so
                gestoppt = v.gestoppt
                anhalten(text)
            } else if v.lage == .an || v.lage == .ruht, gestoppt == nil, lage != .an {
                lage = .ruht   // was nur im Gespräch schiefging, bleibt nicht an der Karte im Chat stehen
            }
        }
        if let neu { return nehmen(neu) }
        traeger = nil
        ruhenFalls { $0.traeger == nil }
    }

    /// Das Gespräch ist zu: Keine seiner Karten darf das Bild behalten
    static func gespraechVorbei() {
        for g in alle.values { for k in g.karten where k.rang > 0 { g.weg(k.id) } }
    }

    /// Neuer Stand für eine Karte. Wartet sie noch, zählt er erst, wenn sie das Bild bekommt.
    func stand(_ karte: UUID, _ p: LivePlatz) {
        if let i = karten.firstIndex(where: { $0.id == karte }) { karten[i].platz = p }
        if traeger == karte { stand(p) }
    }

    private func nehmen(_ k: Karte) {
        traeger = k.id
        // Zuletzt war ein anderer PC zu sehen als der, um den es an dieser Stelle geht
        let wunsch = LiveGeraet.wunsch(k.platz)
        if lage == .an, !ziel.isEmpty, wunsch != gesucht, !passt(ziel, name, wunsch) {
            platz = k.platz
            starten(LiveGeraet.zahl(k.platz.beginn))
        }
        stand(k.platz)
    }

    /// Zusätzlich zur Karte zählt, ob die Bildfläche wirklich noch auf dem Bildschirm liegt
    private func fensterPruefen() {
        if bild.window == nil { ruhenFalls { $0.bild.window == nil } }
        else if lage == .ruht, traeger != nil, let p = platz { stand(p) }
    }

    /// Zieht die Karte nur um, ist sie gleich wieder da. Erst danach endet das Bild.
    private func ruhenFalls(_ fort: @escaping @MainActor (LiveGeraet) -> Bool) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let self, fort(self) else { return }
            self.trennen()
            self.ruhe?.cancel()
            if case .aus = self.lage { return }   // angehalten bleibt angehalten
            self.lage = .ruht
        }
    }

    /// Neuer Stand aus dem Chat
    func stand(_ p: LivePlatz) {
        platz = p
        LiveGeraet.wachHalten()
        let neuerLauf = p.lauf != nil && p.lauf != lauf
        if let l = p.lauf { lauf = l }
        if let s = gestoppt, p.beginn > s.um, p.lauf == nil || p.lauf != s.lauf { gestoppt = nil }
        let darf = gestoppt == nil
        let wunsch = LiveGeraet.wunsch(p)
        switch lage {
        case .ruht:
            if darf { starten(LiveGeraet.zahl(p.beginn)) } else { anhalten("Angehalten") }
            if bild.window == nil { ruhenFalls { $0.bild.window == nil } }
        case .aus, .nein:
            if neuerLauf && darf { starten(LiveGeraet.zahl(p.beginn)) }
        case .an:
            // Hubai arbeitet an einem anderen PC als dem gezeigten
            if p.art == .lauf, !ziel.isEmpty, wunsch != gesucht, !passt(ziel, name, wunsch) { starten(LiveGeraet.zahl(p.beginn)) }
            else {
                if ziel.isEmpty { gesucht = wunsch }   // wird noch gesucht: gleich nach dem richtigen
                if p.art == .lauf { ruheNeu() }
            }
        }
    }

    // MARK: Tasten

    /// „Live ansehen“ und „Nochmal“
    func ansehen() {
        guard Date().timeIntervalSince(haltUm) > 0.6 else { return }   // zweiter Tipp auf „Stopp“, dort liegt jetzt „Live ansehen“
        gestoppt = nil
        starten("jetzt")
    }

    func stopp() {
        haltUm = Date()
        gestoppt = (Date().timeIntervalSince1970 * 1000, lauf)
        anhalten("Angehalten")
    }

    // MARK: Verbinden

    private static func zahl(_ d: Double) -> String { d.isFinite && d > 0 ? String(Int64(d)) : "0" }
    /// Im Live-Gespräch ist das Gerät genau bekannt, im Chat steht höchstens der Name des PCs
    private static func wunsch(_ p: LivePlatz?) -> String { p?.schirm.map { $0.geraet.isEmpty ? $0.pc : $0.geraet } ?? "" }
    private func passt(_ kennung: String, _ name: String, _ wunsch: String) -> Bool {
        wunsch.isEmpty || (wunsch == id || wunsch.hasPrefix(id + ":") ? kennung == wunsch : name.localizedCaseInsensitiveContains(wunsch))
    }

    private func trennen() {
        versuch += 1
        strom?.stopp()
        strom = nil
        live = false
    }

    private func anhalten(_ text: String) {
        trennen()
        ruhe?.cancel()
        bild.leeren()
        hinweis = nil
        lage = .aus(text)
    }

    private func ruheNeu() {
        ruhe?.cancel()
        ruhe = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(LivePlatz.ruhe) * 1_000_000)
            guard !Task.isCancelled, let self, self.lage == .an else { return }
            if self.platz?.art == .lauf { self.ruheNeu() } else { self.anhalten("Angehalten") }
        }
    }

    private func starten(_ warum: String) {
        trennen()
        ruhe?.cancel()
        bild.leeren()
        lage = .an
        hinweis = "Verbinde …"
        seit = warum
        fehlschlaege = 0
        ziel = ""
        gesucht = LiveGeraet.wunsch(platz)
        guard LiveGeraet.frei else { return }   // geht nach der Freigabe weiter
        let nr = versuch
        Task { @MainActor [weak self] in
            var antwort: [String: Any] = [:]
            var fehlt: String?
            do { antwort = try await HubaiAPI.post("geraete-schirme", [:]) }
            catch { fehlt = ChatModell.funkloch(error) ? "Keine Verbindung zu Hubai" : error.localizedDescription }
            guard let self, self.versuch == nr else { return }
            let nein = fehlt ?? (antwort["nein"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let passend = (antwort["geraete"] as? [[String: Any]] ?? []).filter { ($0[self.id == "pc" ? "art" : "id"] as? String) == self.id }
            func laeuft(_ g: [String: Any]) -> Bool { g["live"] as? Bool ?? false }
            let g = passend.first { laeuft($0) && self.passt($0["id"] as? String ?? "", $0["name"] as? String ?? "", self.gesucht) } ?? passend.first(where: laeuft) ?? passend.first
            guard nein == nil, let g, laeuft(g), let kennung = g["id"] as? String else {
                self.lage = .nein(nein ?? g?["text"] as? String ?? "Hubai-Programm am PC starten")
                self.hinweis = nil
                if fehlt != nil { self.nachsehen(nr) }
                return
            }
            self.ziel = kennung
            self.name = g["name"] as? String ?? LiveSchirm.namen[self.id] ?? ""
            self.ruheNeu()
            self.verbinden()
        }
    }

    /// Arbeitet Hubai gerade dort, darf ein Aussetzer beim Nachsehen nicht stehen bleiben
    private func nachsehen(_ nr: Int) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self, self.versuch == nr, self.traeger != nil, let p = self.platz, p.art == .lauf else { return }
            self.starten(self.seit)
        }
    }

    private func verbinden() {
        guard lage == .an, !ziel.isEmpty, LiveGeraet.frei else { return }
        trennen()
        let nr = versuch
        strom = LiveStrom(id: ziel, seit: seit) { [weak self] e in
            // Was nach dem Anhalten noch unterwegs war, wird nicht mehr gezeigt
            guard let self, self.versuch == nr else { return }
            self.ereignis(e)
        }
    }

    /// Es kam ein Bild. Veröffentlicht wird nur, was sich ändert, sonst würde die Karte bei jedem Bild neu gezeichnet.
    private func da(_ g: CGSize) {
        if g.width > 0, g.height > 0, g.width / g.height != seiten { seiten = g.width / g.height }
        guard !live else { return }
        live = true
        hinweis = nil
        fehlschlaege = 0
        if seit == "jetzt" { seit = "0" }
    }

    private func ereignis(_ e: LiveStrom.Ereignis) {
        switch e {
        case .video(let p, let voll, let g):
            bild.zeigen(p, voll: voll)
            da(g)
        case .foto(let f):
            bild.zeigen(f)
            da(f.size)
        case .zeiger(let z): bild.zeigen(z)
        case .hinkt: verbinden()
        case .ende(let grund, let bleibt):
            let text = grund.isEmpty || grund == "gestoppt" ? name + " antwortet gerade nicht" : grund
            if bleibt { anhalten(text); return }
            trennen()
            hinweis = text
            let nr = versuch
            let warten = min(15, pow(2, Double(fehlschlaege)))
            fehlschlaege += 1
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(warten * 1_000_000_000))
                guard let self, self.versuch == nr else { return }
                self.verbinden()
            }
        }
    }
}

// MARK: - Die Karte

/// Eine Stelle im Chat: das laufende Bild an der neuesten, sonst eine Zeile, die wieder hinführt
struct LiveStelle: View {
    let platz: LivePlatz
    let neueste: Bool
    let stil: ChatStil
    let aktionen: ChatAktionen
    let aufgabeStoppen: () -> Void
    let neueHoehe: () -> Void

    var body: some View {
        let geraet = LiveGeraet.von(platz.geraet)
        if neueste && (platz.frisch || geraet.laeuft(an: platz)) {
            // Groß ansehen und steuern: dieselbe Seite wie im Web
            LiveKarte(platz: platz, stil: stil, gross: { aktionen.gehe(["b": "schirme", "id": $0]) }, aufgabeStoppen: aufgabeStoppen, neueHoehe: neueHoehe, geraet: geraet)
        } else if platz.art == .text {
            Button { aktionen.gehe(["b": "schirme"]) } label: {
                HStack(spacing: 14) {
                    Image(systemName: platz.geraet == "pc" ? "laptopcomputer" : "server.rack").font(.title3).foregroundColor(stil.akzent).frame(width: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(LiveSchirm.namen[platz.geraet] ?? "").font(.body.weight(.semibold)).foregroundColor(stil.text)
                        Text("Live ansehen und steuern").font(.subheadline).foregroundColor(stil.leise)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(stil.leise)
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
                .background(stil.fl, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(stil.rand, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.98))
        }
    }
}

struct LiveKarte: View {
    let platz: LivePlatz
    let stil: ChatStil
    let gross: (String) -> Void     // bekommt die Kennung des Geräts
    let aufgabeStoppen: () -> Void
    var neueHoehe: () -> Void = {}
    var imGespraech = false
    var schritteHoechstens = 3      // im Gespräch ist weniger Platz
    var bildHoehe: (CGFloat) -> Void = { _ in }
    @ObservedObject var geraet: LiveGeraet
    @State private var ich = UUID()
    @Environment(\.dynamicTypeSize) private var schrift

    private var titel: String { LiveSchirm.namen[platz.geraet] ?? "" }
    private var grosseSchrift: Bool { schrift.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            flaeche
            VStack(alignment: .leading, spacing: 12) {
                if let s = platz.schirm, !s.schritte.isEmpty, schritteHoechstens > 0 { schritte(Array(s.schritte.suffix(schritteHoechstens))) }
                knoepfe
            }
            .padding(14)
        }
        .background(stil.fl)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(platz.art == .lauf ? stil.akzent : stil.rand, lineWidth: platz.art == .lauf ? 2 : 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(titel + " live")
        .onAppear { geraet.da(ich, platz, rang: imGespraech ? 1 : 0) }
        .onDisappear { geraet.weg(ich) }
        .onChange(of: geraet.seiten) { _ in neueHoehe() }
        .onChange(of: platz) { neu in geraet.stand(ich, neu) }
    }

    private var text: String? {
        switch geraet.lage {
        case .ruht: return "Verbinde …"
        case .an: return geraet.hinweis
        case .nein(let t), .aus(let t): return t
        }
    }

    private var flaeche: some View {
        ZStack {
            Color.black
            LiveBildAnsicht(bild: geraet.bild, dran: geraet.traeger == ich)
            if let text {
                Text(text).font(.subheadline).foregroundColor(.white.opacity(0.8)).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(12)
            }
        }
        .aspectRatio(geraet.seiten, contentMode: .fit)
        .background(GeometryReader { p in
            Color.clear
                .onAppear { bildHoehe(p.size.height) }
                .onChange(of: p.size.height) { neu in bildHoehe(neu) }
        })
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            if geraet.live {
                HStack(spacing: 6) {
                    Circle().fill(Color.green).frame(width: 7, height: 7)
                    Text(geraet.name).font(.footnote.weight(.semibold)).foregroundColor(.white).lineLimit(1)
                }
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(Color.black.opacity(0.6), in: Capsule())
                .padding(10)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if geraet.live { grossOeffnen() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text ?? "Live-Bild von " + geraet.name)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func schritte(_ l: [LiveSchirm.Schritt]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(l.enumerated()), id: \.offset) { _, s in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    if s.jetzt { Circle().fill(stil.akzent).frame(width: 9, height: 9).frame(width: 18) }
                    else {
                        Image(systemName: s.fehler ? "xmark" : "checkmark").font(.footnote.weight(.bold))
                            .foregroundColor(s.fehler ? .red : .green).frame(width: 18)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: s.text).font(.subheadline.weight(s.jetzt ? .semibold : .regular)).foregroundColor(stil.text)
                            .fixedSize(horizontal: false, vertical: true)
                        if s.fehler && !s.jetzt { Text("ging nicht").font(.caption).foregroundColor(stil.leise) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var knoepfe: some View {
        let reihe = grosseSchrift ? AnyLayout(VStackLayout(spacing: 9)) : AnyLayout(HStackLayout(spacing: 9))
        return reihe {
            switch geraet.lage {
            case .aus:
                knopf("Live ansehen", "play.fill", voll: true) { geraet.ansehen() }
                schliessen
            case .nein:
                knopf("Nochmal", "arrow.clockwise", voll: true) { geraet.ansehen() }
                schliessen
            case .an, .ruht:
                knopf("Groß", "arrow.up.left.and.arrow.down.right", voll: true) { grossOeffnen() }.disabled(geraet.ziel.isEmpty)
                knopf("Stopp", "stop.fill", voll: false) {
                    geraet.stopp()
                    if platz.art == .lauf { aufgabeStoppen() }
                }
            }
        }
    }

    /// Im Gespräch nimmt auch eine Karte ohne Bild Platz weg
    @ViewBuilder private var schliessen: some View {
        if imGespraech { knopf("Schließen", "xmark", voll: false, aufgabeStoppen) }
    }

    private func knopf(_ t: String, _ symbol: String, voll: Bool, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Label(t, systemImage: symbol).font(.subheadline.weight(.semibold))
                .foregroundColor(voll ? .white : .red)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(voll ? stil.sendefarbe : Color.red.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(DruckStil(ruhig: stil.wenigBewegung, skala: 0.97))
    }

    private func grossOeffnen() {
        guard !geraet.ziel.isEmpty else { return }
        gross(geraet.ziel)
    }
}

// MARK: - Im Live-Gespräch (Entwurf G3)

extension LivePlatz {
    /// Der Bildschirm, den Hubai im Gespräch gerade zeigt. Jede neue Karte zählt als neue Aufgabe.
    static func gespraech(_ s: LiveSchirm, beginn: Double) -> LivePlatz {
        LivePlatz(geraet: s.id, art: .lauf, nachricht: nil, schirm: s, lauf: "gespraech-\(s.nr)", beginn: beginn, zeit: 0)
    }
}

/// Die Live-Karte im Gespräch. Gesteuert wird mit der Stimme, und nur solange hier wirklich ein Bild zu sehen ist.
struct GespraechsSchirm: View {
    let schirm: LiveSchirm
    let stil: ChatStil
    let schritte: Int               // so viele passen höchstens darunter
    let gross: () -> Void
    let schliessen: () -> Void
    let sieht: (Bool) -> Void
    @ObservedObject var geraet: LiveGeraet
    @State private var beginn = Date().timeIntervalSince1970 * 1000

    @State private var erkennbar = false     // bei sehr großer Schrift bleibt für das Bild kaum Platz

    private var zuSehen: Bool { geraet.imGespraech && (geraet.inGross || erkennbar) && (schirm.geraet.isEmpty || schirm.geraet == geraet.ziel) }

    var body: some View {
        LiveKarte(platz: LivePlatz.gespraech(schirm, beginn: beginn), stil: stil, gross: { _ in gross() }, aufgabeStoppen: schliessen,
                  imGespraech: true, schritteHoechstens: schritte, bildHoehe: { erkennbar = $0 >= 80 }, geraet: geraet)
            .onChange(of: zuSehen) { da in sieht(da) }
            .task {
                // Kommt eine neue Karte zum selben Bild, ändert sich hier nichts. Darum einmal von selbst melden, wenn alles steht.
                try? await Task.sleep(nanoseconds: 100_000_000)
                if !Task.isCancelled { sieht(zuSehen) }
            }
    }
}

/// „Groß“ im Gespräch: nur ansehen. Hochkant liegt das Bild quer, damit es den Bildschirm füllt.
struct GespraechsSchirmGross: View {
    let schirm: LiveSchirm
    let ruhig: Bool
    let zurueck: (() -> Void)?      // nil: Er hat das iPhone quer, zurück geht es mit dem Drehen
    let schliessen: () -> Void
    @ObservedObject var geraet: LiveGeraet
    @State private var ich = UUID()
    @State private var beginn = Date().timeIntervalSince1970 * 1000

    private var hinweis: String? {
        switch geraet.lage {
        case .ruht: return "Verbinde …"
        case .an: return geraet.hinweis
        case .nein(let t), .aus(let t): return t
        }
    }

    var body: some View {
        GeometryReader { platz in
            let hochkant = platz.size.height > platz.size.width
            quer
                .frame(width: hochkant ? platz.size.height : platz.size.width, height: hochkant ? platz.size.width : platz.size.height)
                .rotationEffect(.degrees(hochkant ? 90 : 0))
                .frame(width: platz.size.width, height: platz.size.height)
        }
        .background(Color.black.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { zurueck?() }
        .onAppear { geraet.da(ich, LivePlatz.gespraech(schirm, beginn: beginn), rang: 2) }
        .onDisappear { geraet.weg(ich) }
        .onChange(of: schirm) { neu in geraet.stand(ich, LivePlatz.gespraech(neu, beginn: beginn)) }
    }

    private var quer: some View {
        ZStack {
            LiveBildAnsicht(bild: geraet.bild, dran: geraet.traeger == ich)
                .aspectRatio(geraet.seiten, contentMode: .fit)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(hinweis ?? "Live-Bild von " + geraet.name)
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    if let zurueck { knopf("Zurück", "arrow.down.right.and.arrow.up.left", zurueck) }
                    Spacer(minLength: 0)
                    knopf("Stopp", "stop.fill") {
                        geraet.stopp()
                        schliessen()
                    }
                }
                Spacer(minLength: 0)
                if let text = hinweis ?? schirm.schritte.last?.text, !text.isEmpty {
                    Text(verbatim: text).font(.subheadline).foregroundColor(.white).multilineTextAlignment(.center).lineLimit(2)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(12)
        }
    }

    private func knopf(_ t: String, _ symbol: String, _ tun: @escaping () -> Void) -> some View {
        Button(action: tun) {
            Label(t, systemImage: symbol).font(.subheadline.weight(.semibold)).foregroundColor(.white)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color.black.opacity(0.7), in: Capsule())
                .overlay(Capsule().stroke(Color.white.opacity(0.3), lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(DruckStil(ruhig: ruhig))
    }
}
