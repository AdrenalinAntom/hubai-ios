// Live-Sprachmodus (Antonius 13.12.2026: „dieses Live-Ding über den Home-Server … Sachen steuern … und das alles irgendwie live“).
// Das iPhone schickt das Mikrofon als PCM 16 kHz per WebSocket an hubai (/z/live-gespraech), hubai spricht mit Gemini Live und
// schickt den Ton (PCM 24 kHz), die Mitschrift und laufende Hubai-Aufträge zurück. Echo-Unterdrückung des iPhones, damit er
// jederzeit dazwischenreden kann (Gemini merkt das selbst und meldet „unterbrochen“).
import AVFoundation
import SwiftUI

/// Mikrofon und Lautsprecher (läuft außerhalb des Main-Threads, meldet sich über Closures)
final class LiveTon {
    private let motor = AVAudioEngine()
    private let spieler = AVAudioPlayerNode()
    private let ziel = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
    private let tonFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24000, channels: 1, interleaved: false)!
    private var wandler: AVAudioConverter?
    private var sammel = Data()
    private let schlange = DispatchQueue(label: "hubai.live.ton")
    private var geplant = 0
    var stumm = false
    var mikro: ((Data) -> Void)?          // ~100 ms PCM16 16 kHz
    var pegel: ((Double) -> Void)?
    var sprichtGeaendert: ((Bool) -> Void)?

    func start() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
        try s.setActive(true, options: .notifyOthersOnDeactivation)
        let eingang = motor.inputNode
        try? eingang.setVoiceProcessingEnabled(true)
        motor.attach(spieler)
        motor.connect(spieler, to: motor.mainMixerNode, format: tonFormat)
        let format = eingang.outputFormat(forBus: 0)
        wandler = AVAudioConverter(from: format, to: ziel)
        eingang.removeTap(onBus: 0)
        eingang.installTap(onBus: 0, bufferSize: 1600, format: format) { [weak self] puffer, _ in self?.aufgenommen(puffer) }
        motor.prepare()
        try motor.start()
        spieler.play()
    }

    func stopp() {
        motor.inputNode.removeTap(onBus: 0)
        spieler.stop()
        motor.stop()
        try? motor.inputNode.setVoiceProcessingEnabled(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func aufgenommen(_ b: AVAudioPCMBuffer) {
        if let k = b.floatChannelData, b.frameLength > 0 {
            var summe: Float = 0
            for i in 0..<Int(b.frameLength) { summe += k[0][i] * k[0][i] }
            let rms = sqrt(summe / Float(b.frameLength))
            pegel?(Double(min(1, rms * 12)))
        }
        guard !stumm, let d = umwandeln(b) else { return }
        sammel.append(d)
        if sammel.count >= 3200 { let raus = sammel; sammel = Data(); mikro?(raus) }
    }

    private func umwandeln(_ b: AVAudioPCMBuffer) -> Data? {
        guard let w = wandler else { return nil }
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
    func spielen(_ d: Data, rate: Double) {
        let n = d.count / 2
        guard n > 0 else { return }
        let fmt = rate == 24000 ? tonFormat : AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        guard let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)), let k = b.floatChannelData else { return }
        b.frameLength = AVAudioFrameCount(n)
        d.withUnsafeBytes { (roh: UnsafeRawBufferPointer) in
            for i in 0..<n {
                let v = Int16(littleEndian: roh.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                k[0][i] = Float(v) / 32768
            }
        }
        schlange.async {
            self.geplant += 1
            if self.geplant == 1 { self.sprichtGeaendert?(true) }
        }
        spieler.scheduleBuffer(b) { [weak self] in
            guard let s = self else { return }
            s.schlange.async {
                s.geplant = max(0, s.geplant - 1)
                if s.geplant == 0 { s.sprichtGeaendert?(false) }
            }
        }
        if !spieler.isPlaying { spieler.play() }
    }

    /// Er redet dazwischen: sofort still
    func still() {
        spieler.stop()
        schlange.async { self.geplant = 0; self.sprichtGeaendert?(false) }
        spieler.play()
    }
}

@MainActor
final class LiveSteuerung: ObservableObject {
    @Published var zustand: KugelZustand = .denkt
    @Published var pegel: Double = 0
    @Published var duText = ""
    @Published var hubaiText = ""
    @Published var auftraege: [String: String] = [:]     // id → was Hubai gerade erledigt
    @Published var bereit = false
    @Published var stumm = false
    @Published var meldung: String?
    var chatID: String?
    private var task: URLSessionWebSocketTask?
    private let ton = LiveTon()
    private var spricht = false
    private var aktiv = false
    private var scheitern: ((String) -> Void)?
    private var neuDu = true
    private var neuHubai = true

    /// Verbinden. Geht es nicht (kein Netz, kein Live auf hubai), ruft es fehlschlag einmal auf.
    func start(fehlschlag: @escaping (String) -> Void) {
        guard !aktiv else { return }
        aktiv = true
        scheitern = fehlschlag
        var k = URLComponents(url: Verbindung.basis.appendingPathComponent("z/live-gespraech"), resolvingAgainstBaseURL: false)
        let wsArt = k?.scheme == "http" ? "ws" : "wss"
        k?.scheme = wsArt
        guard let u = k?.url else { aufgeben("Adresse fehlt"); return }
        var r = URLRequest(url: u)
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        if let s = Verbindung.schluessel, !Verbindung.ueberTailscale { r.setValue("hubai_geraet=\(s)", forHTTPHeaderField: "Cookie") }
        let t = URLSession.shared.webSocketTask(with: r)
        t.maximumMessageSize = 4_000_000
        task = t
        t.resume()
        empfangen(t)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            guard let s = self, s.aktiv, !s.bereit else { return }
            s.aufgeben("Live antwortet nicht.")
        }
    }

    private func aufgeben(_ grund: String) {
        let f = scheitern
        scheitern = nil
        ende()
        f?(grund)
    }

    private func empfangen(_ t: URLSessionWebSocketTask) {
        t.receive { [weak self] r in
            Task { @MainActor in
                guard let s = self, s.aktiv, s.task === t else { return }
                switch r {
                case .failure(let e):
                    if s.bereit { s.meldung = "Verbindung weg: \(e.localizedDescription)"; s.zustand = .stumm; s.tonAus() } else { s.aufgeben(e.localizedDescription) }
                case .success(let n):
                    var text: String?
                    if case .string(let x) = n { text = x }
                    if case .data(let d) = n { text = String(data: d, encoding: .utf8) }
                    if let x = text, let j = (try? JSONSerialization.jsonObject(with: Data(x.utf8))) as? [String: Any] { s.nachricht(j) }
                    s.empfangen(t)
                }
            }
        }
    }

    private func senden(_ o: [String: Any]) {
        guard let t = task, let d = try? JSONSerialization.data(withJSONObject: o), let s = String(data: d, encoding: .utf8) else { return }
        t.send(.string(s)) { _ in }
    }

    private func nachricht(_ j: [String: Any]) {
        switch j["art"] as? String ?? "" {
        case "chat": chatID = j["id"] as? String
        case "bereit":
            guard !bereit else { return }
            do { try tonAn() } catch { aufgeben("Mikrofon: \(error.localizedDescription)"); return }
            bereit = true
            scheitern = nil
            zustand = stumm ? .stumm : .hoert
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case "ton":
            guard let b = j["daten"] as? String, let d = Data(base64Encoded: b) else { return }
            ton.spielen(d, rate: j["rate"] as? Double ?? 24000)
        case "unterbrochen":
            ton.still()
            neuHubai = true
        case "du":
            if neuDu { duText = ""; neuDu = false; neuHubai = true }
            duText += j["text"] as? String ?? ""
        case "hubai":
            if neuHubai { hubaiText = ""; neuHubai = false; neuDu = true }
            hubaiText += j["text"] as? String ?? ""
            if hubaiText.count > 300 { hubaiText = "… " + String(hubaiText.suffix(280)) }
        case "fertig": neuHubai = true; neuDu = true
        case "auftrag":
            if let id = j["id"] as? String { auftraege[id] = j["text"] as? String ?? "Hubai arbeitet" }
            UISelectionFeedbackGenerator().selectionChanged()
        case "auftrag_fertig":
            if let id = j["id"] as? String { auftraege[id] = nil }
            if j["status"] as? String == "fehler" { UINotificationFeedbackGenerator().notificationOccurred(.warning) } else { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        case "fehler":
            let t = j["text"] as? String ?? "Live ging nicht."
            if bereit { meldung = t; zustand = .stumm } else { aufgeben(t) }
        default: break
        }
        if bereit && !spricht && zustand != .stumm { zustand = auftraege.isEmpty ? .hoert : .denkt }
    }

    private func tonAn() throws {
        ton.mikro = { [weak self] d in
            let b = d.base64EncodedString()
            Task { @MainActor in self?.senden(["art": "ton", "daten": b]) }
        }
        ton.pegel = { [weak self] p in Task { @MainActor in self?.pegel = p } }
        ton.sprichtGeaendert = { [weak self] an in
            Task { @MainActor in
                guard let s = self, s.bereit else { return }
                s.spricht = an
                if s.zustand != .stumm { s.zustand = an ? .spricht : (s.auftraege.isEmpty ? .hoert : .denkt) }
            }
        }
        try ton.start()
    }

    private func tonAus() { ton.mikro = nil; ton.pegel = nil; ton.sprichtGeaendert = nil; ton.stopp() }

    /// Kugel antippen: beim Sprechen unterbrechen (Hubai schweigt), sonst nichts – er redet einfach
    func kugelTippen() {
        if spricht { ton.still(); senden(["art": "ton_ende"]) }
    }

    func stummSchalten() {
        stumm.toggle()
        ton.stumm = stumm
        if stumm { senden(["art": "ton_ende"]) }
        zustand = stumm ? .stumm : (spricht ? .spricht : .hoert)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func ende() {
        guard aktiv else { return }
        aktiv = false
        senden(["art": "ende"])
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        if bereit { tonAus() }
        bereit = false
    }
}
