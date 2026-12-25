// Sprache überall (Antonius 08.12.2026: „Sprachaktivierung … immer aktiv“, gewählt: „Siri + ‚Hubai‘ bei offener App“).
// 1. Siri: „Hey Siri, Hubai“ / „Sprich mit Hubai“ öffnet den Sprachmodus, auch gesperrt und bei geschlossener App.
// 2. Weckwort: Solange die App offen ist, hört sie auf „Hubai“ (nur auf dem iPhone erkannt, nichts geht ins Netz)
//    und öffnet dann den Sprachmodus. iOS erlaubt Apps kein Dauer-Zuhören im Hintergrund, darum nur bei offener App.
import AppIntents
import AVFoundation
import Speech
import UIKit

struct SprechenIntent: AppIntent {
    static let title: LocalizedStringResource = "Mit Hubai sprechen"
    static let description = IntentDescription("Öffnet Hubai direkt im Sprachmodus.")
    static let openAppWhenRun: Bool = true
    @MainActor
    func perform() async throws -> some IntentResult {
        HubaiStart.oeffnen("sprechen")
        return .result()
    }
}

struct HubaiSiri: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: SprechenIntent(), phrases: [
            "\(.applicationName)",
            "Sprich mit \(.applicationName)",
            "Frag \(.applicationName)",
            "Hey \(.applicationName)",
        ])
    }
}

/// Hört bei offener App auf „Hubai“. Pausiert, solange die normale Spracheingabe oder der Sprachmodus läuft.
final class Weckwort {
    static let shared = Weckwort()
    static let schluessel = "hubai.weckwort"
    var an: Bool {
        get { UserDefaults.standard.object(forKey: Weckwort.schluessel) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Weckwort.schluessel); newValue ? starten() : anhalten() }
    }
    private let motor = AVAudioEngine()
    private var anfrage: SFSpeechAudioBufferRecognitionRequest?
    private var aufgabe: SFSpeechRecognitionTask?
    private let erkenner = SFSpeechRecognizer(locale: Locale(identifier: "de-DE"))
    private var laeuft = false
    private init() {
        // Kopfhörer rein oder raus: iOS hält die Tonmaschine an, sonst hörte hier bis zum nächsten Öffnen niemand mehr zu.
        // Steht sie, weil gerade ein Video läuft, bleibt das Weckwort still.
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: motor, queue: nil) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                guard let self, self.laeuft, !self.motor.isRunning else { return }
                self.stopIntern()
                if AVAudioSession.sharedInstance().category == .playAndRecord { self.starten() }
            }
        }
    }
    private var pausen = 0          // > 0: Spracheingabe/Sprachmodus hat das Mikrofon
    private var neustart: Timer?
    // „Hubai“ wird oft anders verstanden (Antonius' Sprachnachrichten: Huber, Huawei, Hubei …)
    private let muster = try! NSRegularExpression(pattern: "\\b(hubai|hu bai|hubei|hu bei|hubay|huby|hubi|huwai|huawei|huber)\\b", options: [.caseInsensitive])

    private var aktiv: Bool { UIApplication.shared.applicationState == .active }

    /// Mikrofon gehört jemand anderem (Spracheingabe, Sprachmodus)
    /// Wer hier anklopft, übernimmt den Ton. Was im Chat spielt, hält dafür an (medien: Es ist selbst der Grund).
    func pause(medien: Bool = false) { pausen += 1; stopIntern(); if !medien { ChatMedien.shared.anhalten() } }
    /// Nutzt gerade jemand das Mikrofon? Das Vorlesen zählt nicht, das darf eine Datei ablösen.
    var belegt: Bool { pausen > (Vorleser.shared.haeltTon ? 1 : 0) }
    func weiter() { pausen = max(0, pausen - 1); if pausen == 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.starten() } } }

    func starten() {
        guard an, pausen == 0, !laeuft, aktiv else { return }
        // Nur wenn schon erlaubt: das Weckwort fragt nie selbst nach Rechten (das macht der Mikro-Knopf)
        guard SFSpeechRecognizer.authorizationStatus() == .authorized, AVAudioSession.sharedInstance().recordPermission == .granted,
              let erkenner = erkenner, erkenner.isAvailable, erkenner.supportsOnDeviceRecognition else { return }
        do {
            let s = AVAudioSession.sharedInstance()
            // Nur A2DP: Das Weckwort hört über das iPhone. Mit dem Mikrofon der Kopfhörer oder des Autos klänge Musik dort wie am Telefon.
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetoothA2DP])
            try s.setActive(true)
            let eingang = motor.inputNode
            let format = eingang.outputFormat(forBus: 0)
            // Mitten in einem Gerätewechsel gibt es kurz kein Mikrofon. Damit zu starten, beendete die App.
            guard format.sampleRate > 0, format.channelCount > 0 else { return stopIntern() }
            eingang.removeTap(onBus: 0)
            eingang.installTap(onBus: 0, bufferSize: 2048, format: format) { [weak self] p, _ in self?.anfrage?.append(p) }
            motor.prepare(); try motor.start()
            laeuft = true
            abschnitt()
        } catch { stopIntern() }
    }
    func anhalten() { stopIntern() }

    private func abschnitt() {
        guard laeuft, let erkenner = erkenner else { return }
        aufgabe?.cancel(); anfrage?.endAudio()
        let a = SFSpeechAudioBufferRecognitionRequest()
        a.shouldReportPartialResults = true
        a.requiresOnDeviceRecognition = true   // bleibt auf dem iPhone
        a.taskHint = .search
        a.contextualStrings = ["Hubai"]
        anfrage = a
        aufgabe = erkenner.recognitionTask(with: a) { [weak self] r, e in
            guard let self = self else { return }
            let t = r?.bestTranscription.formattedString ?? ""
            let gefallen = self.muster.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil
            let fertig = e != nil || (r?.isFinal ?? false)
            DispatchQueue.main.async {
                // Ein abgelöster Abschnitt meldet sich noch als abgebrochen. Ohne diese Prüfung bräche er den neuen ab, und so immer weiter.
                guard self.laeuft, self.anfrage === a else { return }
                if gefallen { return self.gehoert() }
                guard fertig else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + (e == nil ? 0 : 1)) {
                    if self.laeuft, self.anfrage === a { self.abschnitt() }
                }
            }
        }
        // Lange Abschnitte werden ungenau: alle 50 s frisch anfangen
        neustart?.invalidate()
        neustart = Timer.scheduledTimer(withTimeInterval: 50, repeats: false) { [weak self] _ in self?.abschnitt() }
    }

    private func gehoert() {
        guard laeuft else { return }
        stopIntern()
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        Task { @MainActor in HubaiStart.oeffnen("sprechen") }
        // Der Sprachmodus übernimmt das Mikrofon (pause/weiter); falls er nicht aufgeht, nach 8 s wieder zuhören
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.starten() }
    }

    private func stopIntern() {
        neustart?.invalidate(); neustart = nil
        aufgabe?.cancel(); aufgabe = nil
        anfrage?.endAudio(); anfrage = nil
        if motor.isRunning { motor.stop() }
        motor.inputNode.removeTap(onBus: 0)
        laeuft = false
    }
}
