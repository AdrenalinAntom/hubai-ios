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
    private var pausen = 0          // > 0: Spracheingabe/Sprachmodus hat das Mikrofon
    private var neustart: Timer?
    // „Hubai“ wird oft anders verstanden (Antonius' Sprachnachrichten: Huber, Huawei, Hubei …)
    private let muster = try! NSRegularExpression(pattern: "\\b(hubai|hu bai|hubei|hu bei|hubay|huby|hubi|huwai|huawei|huber)\\b", options: [.caseInsensitive])

    private var aktiv: Bool { UIApplication.shared.applicationState == .active }

    /// Mikrofon gehört jemand anderem (Spracheingabe, Sprachmodus)
    func pause() { pausen += 1; stopIntern() }
    func weiter() { pausen = max(0, pausen - 1); if pausen == 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.starten() } } }

    func starten() {
        guard an, pausen == 0, !laeuft, aktiv else { return }
        // Nur wenn schon erlaubt: das Weckwort fragt nie selbst nach Rechten (das macht der Mikro-Knopf)
        guard SFSpeechRecognizer.authorizationStatus() == .authorized, AVAudioSession.sharedInstance().recordPermission == .granted,
              let erkenner = erkenner, erkenner.isAvailable, erkenner.supportsOnDeviceRecognition else { return }
        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playAndRecord, mode: .default, options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth])
            try s.setActive(true)
            let eingang = motor.inputNode
            eingang.removeTap(onBus: 0)
            eingang.installTap(onBus: 0, bufferSize: 2048, format: eingang.outputFormat(forBus: 0)) { [weak self] p, _ in self?.anfrage?.append(p) }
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
            if let t = r?.bestTranscription.formattedString, self.muster.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil {
                DispatchQueue.main.async { self.gehoert() }
                return
            }
            if e != nil || (r?.isFinal ?? false) { DispatchQueue.main.async { if self.laeuft { self.abschnitt() } } }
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
