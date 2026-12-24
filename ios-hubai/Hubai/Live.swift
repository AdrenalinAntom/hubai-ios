// Live-Sprachmodus (Antonius 13.12.2026: „dieses Live-Ding über den Home-Server … Sachen steuern … und das alles irgendwie live“).
// Das iPhone schickt das Mikrofon als PCM 16 kHz per WebSocket an hubai (/z/live-gespraech), hubai spricht mit Gemini Live und
// schickt den Ton (PCM 24 kHz), die Mitschrift und laufende Hubai-Aufträge zurück. Echo-Unterdrückung des iPhones, damit er
// jederzeit dazwischenreden kann (Gemini merkt das selbst und meldet „unterbrochen“).
import AVFoundation
import SwiftUI

private enum TonFehler: LocalizedError {
    case mikrofon, geraet, format
    var errorDescription: String? {
        switch self {
        case .mikrofon: return "Bitte erlaube Hubai in den iPhone-Einstellungen den Mikrofonzugriff."
        case .geraet: return "Mikrofon oder Lautsprecher ist nicht verfügbar."
        case .format: return "Das Tonformat konnte nicht verarbeitet werden."
        }
    }
}

/// Mikrofon und Lautsprecher (läuft außerhalb des Main-Threads, meldet sich über Closures)
final class LiveTon {
    private let motor = AVAudioEngine()
    private let spieler = AVAudioPlayerNode()
    private let ziel = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private let tonFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
    private var wandler: AVAudioConverter?
    private var sammel = Data()
    private var sitzungAktiv = false
    private var tapAktiv = false
    private var echoAktiv = false
    private let sperre = NSLock()
    private var stumm = false

    private var abschnitt = 0

    func stummschalten(_ wert: Bool) -> Int {
        sperre.lock()
        defer { sperre.unlock() }
        abschnitt += 1
        stumm = wert
        sammel.removeAll(keepingCapacity: true)
        return abschnitt
    }

    var mikro: ((Data, Int) -> Void)?          // ~100 ms PCM16 16 kHz
    var pegel: ((Double, Int) -> Void)?
    /// iOS hat die Tonmaschine angehalten, etwa weil Kopfhörer dazukamen oder weg sind. Kommt nicht vom Hauptthread.
    var gewechselt: (() -> Void)?
    private var beobachter: NSObjectProtocol?
    var laeuft: Bool { motor.isRunning }

    func start() throws {
        let s = AVAudioSession.sharedInstance()
        guard s.recordPermission == .granted else { throw TonFehler.mikrofon }
        try s.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
        try s.setActive(true)
        sitzungAktiv = true
        beobachter = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: motor, queue: nil) { [weak self] _ in
            self?.gewechselt?()
        }
        try aufbauen()
    }

    /// Nach einem Wechsel der Kopfhörer: dieselbe Sitzung, aber mit dem Format des neuen Geräts. Stumm bleibt stumm.
    func neuStarten() throws {
        guard sitzungAktiv else { throw TonFehler.geraet }
        if tapAktiv {
            motor.inputNode.removeTap(onBus: 0)
            tapAktiv = false
        }
        spieler.stop()
        motor.stop()
        sperre.lock()
        sammel.removeAll(keepingCapacity: true)
        sperre.unlock()
        try aufbauen()
    }

    private func aufbauen() throws {
        let s = AVAudioSession.sharedInstance()
        guard s.isInputAvailable, !s.currentRoute.inputs.isEmpty,
              !s.currentRoute.outputs.isEmpty else { throw TonFehler.geraet }
        let eingang = motor.inputNode
        if !echoAktiv { try eingang.setVoiceProcessingEnabled(true) }
        echoAktiv = true
        let format = eingang.outputFormat(forBus: 0)
        let ausgang = motor.outputNode.inputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0,
              ausgang.channelCount > 0, ausgang.sampleRate > 0,
              let konverter = AVAudioConverter(from: format, to: ziel) else { throw TonFehler.format }
        wandler = konverter
        if spieler.engine == nil { motor.attach(spieler) }
        motor.connect(spieler, to: motor.mainMixerNode, format: tonFormat)
        eingang.installTap(onBus: 0, bufferSize: 1600, format: format) { [weak self] puffer, _ in self?.aufgenommen(puffer) }
        tapAktiv = true
        motor.prepare()
        try motor.start()
        guard motor.isRunning else { throw TonFehler.geraet }
        spieler.play()
    }

    func stopp() {
        guard sitzungAktiv else { return }
        sitzungAktiv = false
        if let beobachter { NotificationCenter.default.removeObserver(beobachter) }
        beobachter = nil
        if tapAktiv {
            motor.inputNode.removeTap(onBus: 0)
            tapAktiv = false
            spieler.stop()
        }
        motor.stop()
        if echoAktiv { try? motor.inputNode.setVoiceProcessingEnabled(false) }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func aufgenommen(_ b: AVAudioPCMBuffer) {
        sperre.lock()
        let beginn = abschnitt
        let pausiert = stumm
        sperre.unlock()
        guard !pausiert else { return }
        if let k = b.floatChannelData, b.frameLength > 0 {
            var summe: Float = 0
            for i in 0..<Int(b.frameLength) { summe += k[0][i] * k[0][i] }
            let rms = sqrt(summe / Float(b.frameLength))
            pegel?(Double(min(1, rms * 12)), beginn)
        }
        guard let d = umwandeln(b) else { return }
        sperre.lock()
        defer { sperre.unlock() }
        guard !stumm, beginn == abschnitt else { return }
        sammel.append(d)
        if sammel.count >= 3200 { let raus = sammel; sammel = Data(); mikro?(raus, beginn) }
    }

    private func umwandeln(_ b: AVAudioPCMBuffer) -> Data? {
        guard let w = wandler, b.format.sampleRate > 0 else { return nil }
        let kap = AVAudioFrameCount(Double(b.frameLength) * ziel.sampleRate / b.format.sampleRate + 64)
        guard let aus = AVAudioPCMBuffer(pcmFormat: ziel, frameCapacity: kap) else { return nil }
        var gegeben = false
        var fehler: NSError?
        w.convert(to: aus, error: &fehler) { _, status in
            if gegeben { status.pointee = .noDataNow; return nil }
            gegeben = true
            status.pointee = .haveData
            return b
        }
        guard fehler == nil, aus.frameLength > 0, let p = aus.int16ChannelData else { return nil }
        return Data(bytes: p[0], count: Int(aus.frameLength) * 2)
    }

    /// Ton von hubai (PCM16, little endian) abspielen
    func spielen(_ d: Data, rate: Double, fertig: @escaping @MainActor () -> Void) throws {
        let n = d.count / 2
        // Der Ausgang ist fest mit 24 kHz verbunden.
        guard motor.isRunning, n > 0, d.count.isMultiple(of: 2), rate == tonFormat.sampleRate,
              let b = AVAudioPCMBuffer(pcmFormat: tonFormat, frameCapacity: AVAudioFrameCount(n)),
              let k = b.floatChannelData else { throw TonFehler.format }
        b.frameLength = AVAudioFrameCount(n)
        d.withUnsafeBytes { (roh: UnsafeRawBufferPointer) in
            for i in 0..<n {
                let v = Int16(littleEndian: roh.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                k[0][i] = Float(v) / 32768
            }
        }
        spieler.scheduleBuffer(b, completionCallbackType: .dataPlayedBack) { _ in
            Task { @MainActor in fertig() }
        }
        if motor.isRunning && !spieler.isPlaying { spieler.play() }
    }

    /// Er redet dazwischen: sofort still
    func still() {
        spieler.stop()
        if motor.isRunning { spieler.play() }
    }
}

// Nur der aktuelle Redebeitrag. Die laufende Anzeige arbeitet mit seinem Ende.
struct LiveAbsatz {
    private(set) var original = ""
    private(set) var vorschau = ""
    private(set) var nurEnde = false

    mutating func anhaengen(_ teil: String) {
        original.append(teil)
        let ende = original.suffix(280)
        nurEnde = ende.startIndex != original.startIndex
        vorschau = nurEnde ? "… " + String(ende) : original
    }
}

@MainActor
final class LiveSteuerung: ObservableObject {
    @Published var zustand: KugelZustand = .denkt
    @Published var pegel: Double = 0
    private(set) var frage = LiveAbsatz()
    private(set) var antwort = LiveAbsatz()
    @Published private(set) var textStand = 0
    @Published var auftraege: [String: String] = [:]     // id → was Hubai gerade erledigt
    @Published private(set) var schirm: LiveSchirm?      // der Bildschirm, den Hubai gerade im Gespräch zeigt
    private var zuNr = 0                                 // diese Karte hat er geschlossen, Verspätetes dazu zählt nicht mehr
    @Published var bereit = false
    @Published var stumm = false
    @Published var meldung: String?
    var chatID: String?
    private var task: URLSessionWebSocketTask?
    private var ton: LiveTon?
    private var versuch = UUID()
    private var unterbrechung: NSObjectProtocol?
    private var tonWache: Timer?
    private var tonFrist = TonFrist()
    private var tonAbschnitt = 0
    @Published private(set) var mikroLiefert = false
    @Published var zugriffFehlt = false
    // Das Ende der Übertragung kann vor dem Ende der hörbaren Wiedergabe liegen.
    private enum AntwortTon { case beendet, offen, ueberspringen }
    private var antwortTon: AntwortTon = .beendet
    private var ausgabeNummer = 0
    private var offenePuffer = 0
    private var spricht: Bool { offenePuffer > 0 }
    private var aktiv = false {
        didSet { if aktiv != oldValue { Wach.halten("live", aktiv) } }
    }
    private var wechsel: Task<Void, Never>?     // der Ton geht gleich neu an
    private var neuDu = true
    private var neuHubai = true

    func start() {
        guard !aktiv else { return }
        aktiv = true
        versuch = UUID()
        let nr = versuch
        zustand = .denkt
        stumm = false
        zugriffFehlt = false
        meldung = nil
        chatID = nil
        frage = LiveAbsatz()
        antwort = LiveAbsatz()
        textStand += 1
        neuDu = true
        neuHubai = true
        // Erst nach der iOS-Freigabe verbinden. Die Zeit für den Dialog zählt nicht zum Netzlimit.
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] erlaubt in
            Task { @MainActor in
                guard let self, self.aktiv, self.versuch == nr else { return }
                guard erlaubt else {
                    self.zugriffFehlt = true
                    self.aufgeben(TonFehler.mikrofon.localizedDescription)
                    return
                }
                self.verbinden()
            }
        }
    }

    private func verbinden() {
        var k = URLComponents(url: Verbindung.basis.appendingPathComponent("z/live-gespraech"), resolvingAgainstBaseURL: false)
        let wsArt = k?.scheme == "http" ? "ws" : "wss"
        k?.scheme = wsArt
        k?.queryItems = [URLQueryItem(name: "schirm", value: "1")]   // diese Fassung kann die Live-Karte im Gespräch zeigen
        guard let u = k?.url else { aufgeben("Adresse fehlt"); return }
        var r = URLRequest(url: u)
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        if let s = Verbindung.schluessel, !Verbindung.ueberTailscale { r.setValue("hubai_geraet=\(s)", forHTTPHeaderField: "Cookie") }
        let t = URLSession.shared.webSocketTask(with: r)
        t.maximumMessageSize = 4_000_000
        task = t
        t.resume()
        empfangen(t)
        // Hubai wartet selbst bis zu 15 Sekunden auf die Live-Verbindung.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            guard let s = self, s.aktiv, s.task === t, !s.bereit else { return }
            s.aufgeben("Live antwortet nicht.")
        }
    }

    private func aufgeben(_ grund: String) {
        guard aktiv else { return }
        ende()
        meldung = grund.isEmpty ? "Das Live-Gespräch wurde beendet." : grund
    }

    private func empfangen(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] r in
            Task { @MainActor in
                guard let s = self, s.aktiv, s.task === t else { return }
                switch r {
                case .failure(let e):
                    s.aufgeben("Live-Verbindung unterbrochen. " + e.localizedDescription)
                case .success(let n):
                    var text: String?
                    if case .string(let x) = n { text = x }
                    if case .data(let d) = n { text = String(data: d, encoding: .utf8) }
                    if let x = text, let j = (try? JSONSerialization.jsonObject(with: Data(x.utf8))) as? [String: Any] { s.nachricht(j) }
                    if s.aktiv && s.task === t { s.empfangen(t) }
                }
            }
        }
    }

    private func senden(_ o: [String: Any]) {
        guard let t = task, let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { [weak self] fehler in
            guard let fehler else { return }
            Task { @MainActor in
                guard let self, self.aktiv, self.task === t else { return }
                self.aufgeben("Senden fehlgeschlagen. " + fehler.localizedDescription)
            }
        }
    }

    private func nachricht(_ j: [String: Any]) {
        switch j["art"] as? String ?? "" {
        case "chat": chatID = j["id"] as? String
        case "bereit":
            guard !bereit else { return }
            do { try tonAn() }
            catch {
                zugriffFehlt = AVAudioSession.sharedInstance().recordPermission == .denied
                aufgeben("Der Ton konnte nicht gestartet werden. " + error.localizedDescription)
                return
            }
            bereit = true
            zustand = stumm ? .stumm : .hoert
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "ton":
            guard bereit, let ton, antwortTon != .ueberspringen else { return }
            // Die Kopfhörer wechseln gerade: Dieses Stück fällt aus, das Gespräch geht gleich weiter
            guard ton.laeuft else {
                if wechsel == nil { tonWechseln() }
                return
            }
            guard let b = j["daten"] as? String, let d = Data(base64Encoded: b) else {
                aufgeben(TonFehler.format.localizedDescription)
                return
            }
            antwortTon = .offen
            let nummer = ausgabeNummer
            offenePuffer += 1
            do {
                try ton.spielen(d, rate: j["rate"] as? Double ?? 24000) { [weak self] in
                    guard let self, self.ausgabeNummer == nummer, self.offenePuffer > 0 else { return }
                    self.offenePuffer -= 1
                    if !self.spricht { self.ausgabeAnzeigen() }
                }
                if offenePuffer == 1 { ausgabeAnzeigen() }
            } catch { aufgeben(error.localizedDescription); return }
        case "unterbrochen":
            guard bereit else { return }
            antwortTon = .beendet
            ausgabeStoppen()
            neuHubai = true; neuDu = true
        case "du":
            // Ein- und Ausgabetext können im selben Abschnitt abwechselnd eintreffen.
            guard let teil = j["text"] as? String, !teil.isEmpty else { return }
            if neuDu { frage = LiveAbsatz(); neuDu = false }
            frage.anhaengen(teil)
            textStand += 1
        case "hubai":
            guard let teil = j["text"] as? String, !teil.isEmpty else { return }
            if neuHubai { antwort = LiveAbsatz(); neuHubai = false }
            antwort.anhaengen(teil)
            textStand += 1
        case "fertig":
            antwortTon = .beendet
            neuHubai = true; neuDu = true
        case "auftrag":
            if let id = j["id"] as? String { auftraege[id] = j["text"] as? String ?? "Hubai arbeitet" }
            UISelectionFeedbackGenerator().selectionChanged()
        case "auftrag_fertig":
            if let id = j["id"] as? String { auftraege[id] = nil }
            if j["status"] as? String == "fehler" { UINotificationFeedbackGenerator().notificationOccurred(.warning) } else { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        case "schirm":
            let neu = LiveSchirm(j["schirm"])
            if let neu, neu.nr <= zuNr { break }
            if let neu, neu.nr != schirm?.nr { UISelectionFeedbackGenerator().selectionChanged() }
            if neu != schirm { schirm = neu }
        case "fehler":
            let t = j["text"] as? String ?? "Live ging nicht."
            aufgeben(t)
        default: break
        }
        if bereit && !spricht && zustand != .stumm { zustand = auftraege.isEmpty ? .hoert : .denkt }
    }

    private func tonAn() throws {
        let nr = versuch
        let ton = LiveTon()
        self.ton = ton
        tonAbschnitt = 0
        ton.mikro = { [weak self] daten, abschnitt in
            Task { @MainActor in
                guard let self, self.versuch == nr, self.bereit, !self.stumm, self.tonAbschnitt == abschnitt else { return }
                if !self.mikroLiefert { self.mikroLiefert = true }
                self.tonWacheSetzen()
                self.senden(["art": "ton", "daten": daten.base64EncodedString()])
            }
        }
        ton.pegel = { [weak self] p, abschnitt in
            Task { @MainActor in
                guard let self, self.versuch == nr, self.bereit, !self.stumm, self.tonAbschnitt == abschnitt else { return }
                self.pegel = p
            }
        }
        unterbrechung = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(), queue: .main) { [weak self] n in
            guard let typ = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  typ == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in
                guard let self, self.versuch == nr else { return }
                self.aufgeben("Der Ton wurde unterbrochen. Bitte starte das Gespräch erneut.")
            }
        }
        ton.gewechselt = { [weak self] in
            Task { @MainActor in
                guard let self, self.versuch == nr else { return }
                self.tonWechseln()
            }
        }
        try ton.start()
        tonWacheSetzen()
    }

    /// AirPods rein oder raus: iOS meldet das oft mehrmals hintereinander. Erst wenn Ruhe ist, geht der Ton einmal neu an.
    private func tonWechseln() {
        guard aktiv, bereit else { return }
        let nr = versuch
        wechsel?.cancel()
        wechsel = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, let self, self.versuch == nr else { return }
            self.wechsel = nil
            guard self.aktiv, self.bereit, let ton = self.ton, !ton.laeuft else { return }
            self.ausgabeStoppen()
            // Kam seit dem letzten Neustart nichts vom Mikrofon, läuft dessen Frist weiter. So endet auch ein Hin und Her.
            let lieferte = self.mikroLiefert
            self.mikroLiefert = false
            do {
                try ton.neuStarten()
                if lieferte { self.tonWacheSetzen() }
            } catch {
                self.aufgeben("Der Ton ging nach dem Wechsel der Kopfhörer nicht wieder an. Bitte starte das Gespräch erneut.")
            }
        }
    }

    private func tonWacheSetzen() {
        tonWache?.invalidate()
        tonWache = nil
        tonFrist.stoppen()
        guard !stumm else { return }
        let nr = versuch
        let frist = tonFrist.setzen()
        // Stille liefert ebenfalls PCM. Ohne Pakete nicht „Ich höre zu“ anzeigen.
        tonWache = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.versuch == nr, self.bereit, !self.stumm,
                      self.tonFrist.ablaufen(frist) else { return }
                self.aufgeben("Vom Mikrofon kommen keine Audiodaten. Bitte prüfe die Audioverbindung.")
            }
        }
    }

    private func ausgabeAnzeigen() {
        guard bereit, !stumm else { return }
        zustand = spricht ? .spricht : (auftraege.isEmpty ? .hoert : .denkt)
    }

    private func ausgabeStoppen() {
        // Auch beim Leeren des Players können alte Abschlussmeldungen eintreffen.
        ausgabeNummer += 1
        offenePuffer = 0
        ton?.still()
        ausgabeAnzeigen()
    }

    func kugelTippen() {
        guard bereit, spricht else { return }
        if antwortTon == .offen { antwortTon = .ueberspringen }
        ausgabeStoppen()
        senden(["art": "ton_ende"])
    }

    func stummSchalten() {
        guard bereit, let ton else { return }
        stumm.toggle()
        tonAbschnitt = ton.stummschalten(stumm)
        mikroLiefert = false
        tonWacheSetzen()
        pegel = 0
        if stumm { senden(["art": "ton_ende"]) }
        zustand = stumm ? .stumm : (spricht ? .spricht : .hoert)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// „Stopp“ auf der Live-Karte: Hubai arbeitet dort nicht weiter, das Gespräch läuft normal
    func schirmZu() {
        guard let s = schirm else { return }
        zuNr = s.nr
        schirm = nil
        senden(["art": "schirm_zu", "nr": s.nr])
    }

    /// Hubai bedient den Bildschirm nur, solange er das Bild hier auch sieht
    func schirmDa(_ nr: Int, _ da: Bool) {
        guard schirm?.nr == nr else { return }
        senden(["art": "schirm_da", "nr": nr, "an": da])
    }

    func ende() {
        guard aktiv else { return }
        aktiv = false
        schirm = nil
        wechsel?.cancel()
        wechsel = nil
        senden(["art": "ende"])
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        bereit = false
        mikroLiefert = false
        tonWache?.invalidate()
        tonWache = nil
        tonFrist.stoppen()
        if let unterbrechung { NotificationCenter.default.removeObserver(unterbrechung) }
        unterbrechung = nil
        ton?.stopp()
        ton = nil
        antwortTon = .beendet
        ausgabeStoppen()
        zustand = .stumm
        pegel = 0
        auftraege.removeAll()
    }
}
