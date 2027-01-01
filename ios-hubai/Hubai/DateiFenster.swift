// Eine Datei ansehen (Antonius 25.12.: „dass sich da direkt was öffnet und es entweder da noch lädt oder sich direkt öffnet“).
// Das Fenster steht mit dem Tippen da. Video und Ton spielen schon beim Laden, alles andere lädt mit Balken und steht dann gleich dort.
// Klappt etwas nicht, steht der Grund im Fenster. Still abbrechen darf hier nichts.
import AVFoundation
import AVKit
import QuickLook
import SwiftUI
import UIKit

final class DateiFenster: UIHostingController<DateiAnsicht> {
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    private let modell: DateiModell
    private let grund: UIColor
    private let darf: () -> Bool
    private var teilenWartet: URL?
    private(set) var erschienen = false

    /// darf: Nichts spielt und kein Blatt geht auf, solange der Sichtschutz darüber liegt oder der Chat gesperrt ist.
    init(url: URL, hell: Bool, grund: UIColor, darf: @escaping () -> Bool) {
        let m = DateiModell(url, darf: darf)
        self.darf = darf
        modell = m
        self.grund = grund
        super.init(rootView: DateiAnsicht(m: m, grund: Color(uiColor: grund)))
        overrideUserInterfaceStyle = hell ? .light : .dark
        rootView.schliessen = { [weak self] in self?.dismiss(animated: true) }
        rootView.teilen = { [weak self] datei in self?.teilen(datei) }
        if m.art == .modell {
            // Ein Blatt ginge zu, sobald er das Modell nach unten dreht.
            modalPresentationStyle = .overFullScreen
            modalPresentationCapturesStatusBarAppearance = true
            return
        }
        modalPresentationStyle = .pageSheet
        if let s = sheetPresentationController {
            s.detents = [.large()]
            s.prefersGrabberVisible = true
            s.preferredCornerRadius = 24
        }
    }
    @MainActor required dynamic init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = grund
        modell.laden()
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        erschienen = true
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Beim Vollbild des Videos liegt das Fenster nur darunter und lädt weiter.
        if isBeingDismissed || presentingViewController == nil { modell.ende() }
    }
    /// Sperre: sofort still, nicht erst, wenn das Fenster verschwunden ist
    func beenden() {
        teilenWartet = nil
        modell.ende()
    }
    /// Die App tritt in den Hintergrund: Unter dem Sichtschutz spielt nichts weiter.
    func pausieren() { modell.pausieren() }
    /// Der Sichtschutz ist weg: Was darunter gewartet hat, geht jetzt weiter.
    func weiter() {
        modell.weiter()
        if let datei = teilenWartet { teilen(datei) }
    }
    private func teilen(_ datei: URL) {
        guard darf() else { teilenWartet = datei; return }
        teilenWartet = nil
        let oben = oberster   // auch über dem Vollbild des Videos
        guard !(oben is UIActivityViewController) else { return }
        let vc = UIActivityViewController(activityItems: [datei], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = oben.view
        vc.popoverPresentationController?.sourceRect = CGRect(x: oben.view.bounds.midX, y: 60, width: 1, height: 1)
        oben.present(vc, animated: true)
    }
}

enum DateiArt: Equatable {
    case video, ton, text, modell, andere

    static func von(_ name: String) -> DateiArt {
        let e = (name as NSString).pathExtension.lowercased()
        if ChatParser.videoEndung.contains(e) { return .video }
        if ["mp3", "m4a", "wav", "aac", "flac", "caf", "aif", "aiff"].contains(e) { return .ton }
        // QuickLook rät bei reinem Text die Schrift und zeigt Umlaute dann manchmal falsch.
        if ["txt", "md", "log", "json", "srt", "vtt", "yml", "yaml", "xml", "ini", "js", "mjs", "cjs", "ts", "py", "sh", "sql", "swift", "ino", "c", "h", "cpp", "css", "patch", "diff", "tsv", "jsonl"].contains(e) { return .text }
        if Modell3D.endungen.contains(e) || Modell3D.vonHubai.contains(e) { return .modell }
        return .andere
    }
    /// Was das iPhone nicht selbst zeigen kann, kommt von hubai fertig zum Ansehen: Modelle als STL, alles andere als Bild.
    static func ansicht(_ name: String) -> String? {
        let e = (name as NSString).pathExtension.lowercased()
        if Modell3D.vonHubai.contains(e) { return "modell" }
        if ChatParser.nurVonHubai(name) || ["webm", "avi", "mkv", "3gp", "mpg", "mpeg", "wmv", "gpx", "kml", "geojson", "ttf", "otf", "dxf", "odt", "ods", "odp", "odg", "vsd", "vsdx", "zip"].contains(e) { return "bild&gross=1" }
        return nil
    }
    var spielt: Bool { self == .video || self == .ton }
}

/// Warum es nicht ging, in einem Satz für ihn
struct DateiFehler: Error, Equatable {
    let text: String
    var netz = false       // nur die Verbindung, die Datei selbst ist in Ordnung

    static func aus(_ antwort: URLResponse?, _ fehler: Error?) -> DateiFehler? {
        if let fehler {
            let n = fehler as NSError
            if n.domain == NSURLErrorDomain {
                switch n.code {
                case NSURLErrorNotConnectedToInternet: return DateiFehler(text: "Das iPhone hat gerade kein Internet.", netz: true)
                case NSURLErrorCannotCreateFile, NSURLErrorCannotWriteToFile: return DateiFehler(text: "Auf dem iPhone ist zu wenig Platz für diese Datei.")
                default: return DateiFehler(text: "Die Verbindung zu Hubai ist abgebrochen.", netz: true)
                }
            }
            return DateiFehler(text: "Die Datei ließ sich nicht laden.")
        }
        switch (antwort as? HTTPURLResponse)?.statusCode {
        case 200: return nil
        case 404: return DateiFehler(text: "Diese Datei gibt es auf hubai nicht mehr. Vielleicht wurde sie verschoben oder umbenannt.")
        case 401: return DateiFehler(text: "Dieses iPhone ist gerade nicht bei Hubai angemeldet.")
        case 423: return DateiFehler(text: "Hubai ist gerade gesperrt.")
        default: return DateiFehler(text: "Hubai konnte die Datei gerade nicht schicken.")
        }
    }
}

/// Holt die Datei oder spielt sie gleich vom Server ab. Alles läuft auf dem Hauptfaden, nur das Ablegen nicht.
final class DateiModell: ObservableObject {
    enum Zustand: Equatable {
        case ruht            // nur im Chat: noch nicht angetippt oder wieder still
        case laedt
        case spielt          // Video oder Ton, lädt beim Abspielen weiter
        case da(URL)
        case text(String)
        case fehler(String)
    }
    let url: URL
    let name: String
    let art: DateiArt
    @Published private(set) var zustand = Zustand.ruht
    @Published private(set) var geladen: Int64 = 0
    @Published private(set) var gesamt: Int64 = 0
    @Published private(set) var zaeh = false
    @Published private(set) var holtZumTeilen = false
    @Published var hinweis: String?
    // Für Regler und Tasten im Chat (MedienKarte.swift)
    @Published private(set) var laeuft = false
    @Published private(set) var zeit = 0.0
    @Published private(set) var dauer = 0.0
    @Published var anteil: Double?                   // dorthin gezogen, bevor die Länge bekannt war
    private(set) var spieler: AVPlayer?
    private(set) var fertig = false                  // bis zum Ende gespielt
    @Published private(set) var mikroVor = false     // wollte spielen, aber das Mikrofon ist an
    static let mikroText = "Das Mikrofon ist gerade an. Danach kannst du das abspielen."
    var zuEnde: () -> Void = {}

    private var versuch = UUID()                     // zählt für alles, was dieses Fenster gerade zeigt
    private var lauf = UUID()                        // zählt für den einen Abruf der ganzen Datei
    private var aufgabe: URLSessionDownloadTask?
    private var takt: Timer?
    private var datei: URL?
    private var zumAnsehen: URL?                     // die Fassung von hubai, geteilt wird immer das Original
    private var ohneAnsicht = false                  // hubai konnte keine machen, dann zeigt iOS das Original
    private var ganz = false                         // ging das Abspielen vom Server nicht, lädt der nächste Versuch erst alles
    private var stelle: CMTime?
    private var abgerissen = 0                       // so oft brach das Abspielen mittendrin ab
    private var unterbrochen = false
    private var wiederDa = Date.distantPast
    private var vorne: Bool { UIApplication.shared.applicationState == .active }
    private var beobachtung: NSKeyValueObservation?
    private var laufBeobachtung: NSKeyValueObservation?
    private var abbruch: NSObjectProtocol?
    private var schluss: NSObjectProtocol?
    private var uhr: Any?
    private var suche: UUID?                         // springt gerade, die alte Zeit gilt nicht mehr
    private var tonAn = false
    private let darf: () -> Bool
    private var spieltGleich = false                 // spielt nach dem Sichtschutz (weiter)
    private var hinweisWartet: String?
    /// Lädt gerade schon die ganze Datei, darf Teilen diesen Abruf nicht ablösen.
    var teilbar: Bool { !(zustand == .laedt && (ganz || !art.spielt)) }

    init(_ url: URL, darf: @escaping () -> Bool) {
        self.url = url
        self.darf = darf
        // lastPathComponent ist bereits dekodiert. Ein wörtliches „%20“ bleibt erhalten.
        let n = url.lastPathComponent.replacingOccurrences(of: "/", with: "-")
        name = ["", ".", ".."].contains(n) ? "Datei" : n
        art = DateiArt.von(name)
    }
    deinit { ende() }

    func laden() {
        let nr = UUID()
        versuch = nr
        zustand = .laedt
        zaeh = false
        holtZumTeilen = false
        unterbrochen = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in
            if let self, self.versuch == nr, self.zustand == .laedt { self.zaeh = true }
        }
        if art.spielt && !ganz { return abspielen(url) }
        let ansicht = ohneAnsicht ? nil : DateiArt.ansicht(name)
        holen(ansicht) { [weak self] ergebnis in
            guard let self, self.versuch == nr else { return }
            switch ergebnis {
            case .failure(let e) where ansicht != nil && !e.netz:
                self.ohneAnsicht = true
                self.laden()
            case .success(let f):
                if self.art.spielt { self.abspielen(f) }
                else if self.art == .text, let t = Self.text(f) { self.zustand = .text(t) }
                else { self.zustand = .da(f) }
            case .failure(let e): self.scheitern(e)
            }
        }
    }

    /// Zurück in der App und freigegeben: Was nur wegen der Pause abbrach, lädt von selbst weiter.
    func weiter() {
        wiederDa = Date()
        if let h = hinweisWartet { hinweisWartet = nil; hinweis = h }
        if unterbrochen { laden() } else if spieltGleich { spieltGleich = false; fortsetzen() }
    }

    func pausieren() {
        guard zustand == .spielt, let s = spieler, s.timeControlStatus != .paused else { return }
        s.pause()
        spieltGleich = true
    }

    func zumTeilen(_ fertig: @escaping (URL) -> Void) {
        guard !holtZumTeilen, teilbar else { return }
        holtZumTeilen = true
        holen { [weak self] ergebnis in
            guard let self else { return }
            self.holtZumTeilen = false
            switch ergebnis {
            case .success(let f): fertig(f)
            case .failure(let e): if self.darf() { self.hinweis = e.text } else { self.hinweisWartet = e.text }
            }
        }
    }

    func ende() {
        unterbrochen = false
        hinweisWartet = nil
        versuch = UUID()
        lauf = UUID()
        aufgabe?.cancel()
        aufgabe = nil
        takt?.invalidate()
        takt = nil
        medienWeg()
        tonGeben()
        if let datei { Self.weg(datei) }
        if let zumAnsehen { Self.weg(zumAnsehen) }
        datei = nil
        zumAnsehen = nil
    }

    private func scheitern(_ e: DateiFehler) {
        // Hat iOS die App angehalten, meldet sich der abgerissene Abruf erst nach der Rückkehr.
        if e.netz, darf(), Date().timeIntervalSince(wiederDa) < 10 {
            wiederDa = .distantPast
            return laden()
        }
        unterbrochen = e.netz && !(vorne && darf())
        tonGeben()
        zustand = .fehler(e.text)
    }

    // MARK: Ganze Datei

    private func holen(_ ansicht: String? = nil, _ fertig: @escaping (Result<URL, DateiFehler>) -> Void) {
        if let datei = ansicht == nil ? datei : zumAnsehen { return fertig(.success(datei)) }
        aufgabe?.cancel()
        geladen = 0
        gesamt = 0
        let nr = UUID(), name = ansicht.map { self.name + ($0 == "modell" ? ".stl" : ".png") } ?? self.name
        let quelle = ansicht.map { HubaiAPI.ansichtURL(url, $0) } ?? url
        lauf = nr
        var r = URLRequest(url: quelle, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: ansicht == nil ? 60 : 150)
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        let a = URLSession.shared.downloadTask(with: r) { [weak self] tmp, antwort, fehler in
            // Die geladene Datei gibt es nur, solange dieser Aufruf läuft.
            let ergebnis = Self.ablegen(tmp, antwort, fehler, name: name, alsPNG: ansicht?.hasPrefix("bild") == true)
            DispatchQueue.main.async {
                guard let self, self.lauf == nr else {
                    if case .success(let f) = ergebnis { Self.weg(f) }
                    return
                }
                self.aufgabe = nil
                self.takt?.invalidate()
                self.takt = nil
                if case .success(let f) = ergebnis { if ansicht == nil { self.datei = f } else { self.zumAnsehen = f } }
                fertig(ergebnis)
            }
        }
        aufgabe = a
        takt?.invalidate()
        takt = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, self.lauf == nr else { return }
            if self.geladen != a.countOfBytesReceived { self.geladen = a.countOfBytesReceived }
            if self.gesamt != a.countOfBytesExpectedToReceive { self.gesamt = max(0, a.countOfBytesExpectedToReceive) }
        }
        a.resume()
    }

    private static func ablegen(_ tmp: URL?, _ antwort: URLResponse?, _ fehler: Error?, name: String, alsPNG: Bool = false) -> Result<URL, DateiFehler> {
        if let e = DateiFehler.aus(antwort, fehler) { return .failure(e) }
        guard let tmp else { return .failure(DateiFehler(text: "Die Datei ließ sich nicht laden.")) }
        let ordner = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let ziel = ordner.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
            if alsPNG { // hubai schickt WebP
                guard let png = (try? Data(contentsOf: tmp)).flatMap({ UIImage(data: $0) })?.pngData() else {
                    try? FileManager.default.removeItem(at: ordner)
                    return .failure(DateiFehler(text: "Die Vorschau ließ sich nicht zeigen."))
                }
                try png.write(to: ziel)
                return .success(ziel)
            }
            try FileManager.default.moveItem(at: tmp, to: ziel)
            return .success(ziel)
        } catch {
            try? FileManager.default.removeItem(at: ordner)
            return .failure(DateiFehler(text: "Auf dem iPhone ist zu wenig Platz für diese Datei."))
        }
    }

    private static func weg(_ datei: URL) { try? FileManager.default.removeItem(at: datei.deletingLastPathComponent()) }

    /// Kurze Texte zeigt das Fenster selbst, sehr lange und unlesbare übernimmt QuickLook.
    private static func text(_ datei: URL) -> String? {
        guard let bytes = (try? datei.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, bytes <= 2_000_000,
              let d = try? Data(contentsOf: datei) else { return nil }
        guard let t = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) else { return nil }
        return t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Die Datei ist leer." : t
    }

    // MARK: Video und Ton

    static func medium(_ quelle: URL) -> AVURLAsset {
        var wahl: [String: Any] = [:]
        if quelle.host == Verbindung.oeffentlich.host, let c = Verbindung.cookie { wahl[AVURLAssetHTTPCookiesKey] = [c] }
        return AVURLAsset(url: quelle, options: wahl)
    }

    private func abspielen(_ quelle: URL) {
        medienWeg()
        guard tonHolen() else { return scheitern(DateiFehler(text: Self.mikroText)) }
        let stueck = AVPlayerItem(asset: Self.medium(quelle))
        beobachtung = stueck.observe(\.status, options: [.initial, .new]) { [weak self] s, _ in
            DispatchQueue.main.async { self?.stand(s) }
        }
        abbruch = NotificationCenter.default.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: stueck, queue: .main) { [weak self] _ in
            self?.medienFehler()
        }
        schluss = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: stueck, queue: .main) { [weak self] _ in
            self?.fertig = true
            self?.zuEnde()
        }
        let s = AVPlayer(playerItem: stueck)
        spieler = s
        laufBeobachtung = s.observe(\.timeControlStatus, options: [.new]) { [weak self] s, _ in
            DispatchQueue.main.async { self?.laufStand(s) }
        }
        guard art == .ton else { return }
        uhr = s.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] t in
            guard let self, self.zustand == .spielt, self.suche == nil, t.isNumeric else { return }
            self.zeit = t.seconds
        }
    }

    /// Nur solange es spielt, gehört der Ton dem Player. Das Mikrofon geht vor: In ein Diktat spielt nichts hinein.
    private func tonHolen() -> Bool {
        if tonAn { return true }
        ChatMedien.shared.anhalten(ausser: self)
        let belegt = Weckwort.shared.belegt
        if mikroVor != belegt { mikroVor = belegt }
        guard !belegt else { return false }
        if Vorleser.shared.aktiv != nil { Vorleser.shared.stopp() }
        tonAn = true
        Weckwort.shared.pause(medien: true)
        // Auch mit stumm geschaltetem iPhone hörbar, wie in jeder Video-App
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        return true
    }
    /// uebernommen: Jemand anderes nutzt den Ton schon, dann bleibt die Leitung an.
    private func tonGeben(uebernommen: Bool = false) {
        guard tonAn else { return }
        tonAn = false
        if !uebernommen { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        Weckwort.shared.weiter()
    }

    private func laufStand(_ s: AVPlayer) {
        guard s === spieler else { return }
        let an = s.timeControlStatus != .paused
        if laeuft != an {
            laeuft = an
            wach(an)
        }
        if an {
            fertig = false
            if !tonHolen() { s.pause() }
        } else {
            // Beim Ziehen am Regler hält der Player nur kurz an. In einer echten Pause darf das Weckwort wieder zuhören.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                if let self, !self.laeuft, self.zustand == .spielt { self.tonGeben() }
            }
        }
    }
    /// Beim Video sorgt iOS selbst dafür. Bei Ton ginge sonst der Bildschirm aus, und mit der Sperre wäre es still.
    private func wach(_ an: Bool) {
        if art == .ton { Task { @MainActor in Wach.halten("ton", an) } }
    }

    // MARK: Bedienung im Chat

    func umschalten() {
        guard zustand == .spielt, let s = spieler else { return }
        if s.timeControlStatus != .paused { return s.pause() }
        if fertig { springen(zu: 0) } else if let d = s.currentItem?.duration, d.isNumeric, s.currentTime() >= d { springen(zu: 0) }
        fortsetzen()
    }
    func fortsetzen() { if darf(), tonHolen() { spieler?.play() } }

    func springen(zu sekunden: Double) {
        guard let s = spieler else { return }
        let nr = UUID(), spiel = CMTime(value: 1, timescale: 10)
        suche = nr
        fertig = false
        zeit = sekunden
        s.seek(to: CMTime(seconds: sekunden, preferredTimescale: 600), toleranceBefore: spiel, toleranceAfter: spiel) { [weak self] _ in
            DispatchQueue.main.async { if let self, self.suche == nr { self.suche = nil } }
        }
    }

    /// Mikrofon, Vorlesen oder eine andere Datei übernimmt den Ton
    func anhalten() {
        spieltGleich = false
        spieler?.pause()
        tonGeben(uebernommen: true)
        if zustand == .laedt { ruhen() }   // sonst spielte es los, sobald es geladen ist
    }

    /// Still, aber die Stelle bleibt gemerkt
    func ruhen() {
        if zustand == .spielt, let t = spieler?.currentTime(), t.isNumeric {
            zeit = fertig || (dauer > 0 && t.seconds > dauer - 1) ? 0 : t.seconds
            stelle = zeit > 0 ? CMTime(seconds: zeit, preferredTimescale: 600) : nil
        }
        ende()
        zustand = .ruht
    }

    /// Die Länge steht schon vor dem Abspielen da.
    @MainActor func laengeHolen() async {
        guard art == .ton, dauer == 0, let d = try? await Self.medium(url).load(.duration), d.isNumeric, dauer == 0 else { return }
        dauer = d.seconds
    }

    private func stand(_ s: AVPlayerItem) {
        guard s === spieler?.currentItem else { return }
        if s.status == .failed { return medienFehler() }
        guard s.status == .readyToPlay, zustand == .laedt else { return }
        zustand = .spielt
        if s.duration.isNumeric { dauer = s.duration.seconds }
        if let anteil, dauer > 0 { springen(zu: anteil * dauer) } else if let stelle { springen(zu: stelle.seconds) }
        anteil = nil
        stelle = nil
        if darf() { fortsetzen() } else { spieltGleich = true }
    }

    /// Der Player nennt den Grund nur ungenau. Darum kurz bei hubai nachfragen, ob die Datei da ist.
    private func medienFehler() {
        guard let s = spieler else { return }
        if s.currentTime().isNumeric, s.currentTime().seconds > 1 { stelle = s.currentTime() }
        medienWeg()
        if ganz { return scheitern(DateiFehler(text: "Das iPhone kann diese Datei nicht abspielen. Über „Teilen“ kannst du sie in einer anderen App öffnen.")) }
        zustand = .laedt
        let nr = versuch
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        r.httpMethod = "HEAD"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        URLSession.shared.dataTask(with: r) { [weak self] _, antwort, fehler in
            let grund = DateiFehler.aus(antwort, fehler)
            DispatchQueue.main.async {
                guard let self, self.versuch == nr else { return }
                // Riss nur die Leitung mittendrin ab, geht es beim ersten Mal einfach dort weiter.
                if grund == nil, self.stelle != nil { self.abgerissen += 1 }
                self.ganz = grund == nil && (self.stelle == nil || self.abgerissen > 1)
                self.scheitern(grund ?? DateiFehler(text: "Das Abspielen ist abgebrochen." + (self.ganz ? " „Nochmal versuchen“ lädt die Datei erst ganz." : ""), netz: !self.ganz))
            }
        }.resume()
    }

    private func medienWeg() {
        spieltGleich = false
        fertig = false
        suche = nil
        beobachtung?.invalidate()
        beobachtung = nil
        laufBeobachtung?.invalidate()
        laufBeobachtung = nil
        for b in [abbruch, schluss] { if let b { NotificationCenter.default.removeObserver(b) } }
        abbruch = nil
        schluss = nil
        if let uhr { spieler?.removeTimeObserver(uhr) }
        uhr = nil
        if laeuft {
            laeuft = false
            wach(false)
        }
        spieler?.pause()
        spieler?.replaceCurrentItem(with: nil)
        spieler = nil
    }
}

struct DateiAnsicht: View {
    @ObservedObject var m: DateiModell
    let grund: Color
    var schliessen: () -> Void = {}
    var teilen: (URL) -> Void = { _ in }

    var body: some View {
        NavigationStack {
            ZStack {
                grund.ignoresSafeArea()
                inhalt
            }
            .navigationTitle(DateiHelfer.name(m.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen", action: schliessen) }
                ToolbarItem(placement: .primaryAction) { teilenTaste }
            }
        }
        .alert("Teilen ging nicht", isPresented: Binding(get: { m.hinweis != nil }, set: { if !$0 { m.hinweis = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(verbatim: m.hinweis ?? "") }
    }

    @ViewBuilder private var teilenTaste: some View {
        if m.holtZumTeilen {
            HStack(spacing: 6) {
                if m.gesamt > 0 { Text(verbatim: "\(100 * min(m.geladen, m.gesamt) / m.gesamt) %").font(.footnote.monospacedDigit()).foregroundColor(.secondary) }
                ProgressView()
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Wird zum Teilen geladen")
        } else {
            Button { m.zumTeilen(teilen) } label: { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Teilen")
                .disabled(!m.teilbar)
        }
    }

    @ViewBuilder private var inhalt: some View {
        switch m.zustand {
        case .ruht, .laedt: laden
        case .spielt: if let s = m.spieler { medium(s) }
        case .da(let datei) where m.art == .modell:
            ModellAnsicht(datei: datei) { DateiBild(datei: datei) }.ignoresSafeArea(edges: .bottom)
        case .da(let datei): DateiBild(datei: datei).ignoresSafeArea(edges: .bottom)
        case .text(let t): TextBild(text: t).ignoresSafeArea(edges: .bottom)
        case .fehler(let t):
            VStack(spacing: 16) {
                kopf
                Text(verbatim: t).font(.body).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button("Nochmal versuchen") { m.laden() }.buttonStyle(.borderedProminent)
            }
            .padding(32)
        }
    }

    private var kopf: some View {
        let s = DateiHelfer.symbol(m.name)
        return Image(systemName: s.0).font(.system(size: 34, weight: .semibold)).foregroundColor(s.1)
            .frame(width: 76, height: 76)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(s.1.opacity(0.16)))
            .accessibilityHidden(true)
    }

    private var laden: some View {
        VStack(spacing: 16) {
            kopf
            if m.gesamt > 0 && !m.art.spielt {
                ProgressView(value: Double(min(m.geladen, m.gesamt)), total: Double(m.gesamt)).frame(maxWidth: 240)
                Text(verbatim: Self.groesse(m.geladen) + " von " + Self.groesse(m.gesamt)).font(.subheadline.monospacedDigit()).foregroundColor(.secondary)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(m.zaeh ? "Schwache Verbindung. Es lädt noch." : "Wird geladen …").font(.subheadline).foregroundColor(.secondary)
        }
        .padding(32)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func medium(_ s: AVPlayer) -> some View {
        if m.art == .ton {
            VStack(spacing: 24) {
                kopf
                Spieler(m: m, spieler: s).frame(height: 220).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(20)
        } else {
            Spieler(m: m, spieler: s).ignoresSafeArea(edges: .bottom)
        }
    }

    static func groesse(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}

/// Der Player von iOS mit Vor, Zurück, Lautstärke und Vollbild
struct Spieler: UIViewControllerRepresentable {
    let m: DateiModell
    let spieler: AVPlayer
    var vollbild: (Bool) -> Void = { _ in }
    func makeCoordinator() -> Vollbild { Vollbild(m, vollbild) }
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = spieler
        c.delegate = context.coordinator
        c.allowsPictureInPicturePlayback = false   // sonst liefe Privates neben einer gesperrten App weiter
        c.updatesNowPlayingInfoCenter = false      // und der Name stünde auf dem Sperrbildschirm
        return c
    }
    func updateUIViewController(_ c: AVPlayerViewController, context: Context) {
        if c.player !== spieler { c.player = spieler }
    }
    static func dismantleUIViewController(_ c: AVPlayerViewController, coordinator: Vollbild) { c.player = nil }

    /// iOS hält das Video beim Verlassen des Vollbilds an. Lief es, läuft es weiter.
    final class Vollbild: NSObject, AVPlayerViewControllerDelegate {
        private let m: DateiModell
        private let melden: (Bool) -> Void
        init(_ m: DateiModell, _ melden: @escaping (Bool) -> Void) { self.m = m; self.melden = melden; super.init() }
        func playerViewController(_ c: AVPlayerViewController, willBeginFullScreenPresentationWithAnimationCoordinator k: UIViewControllerTransitionCoordinator) {
            melden(true)
            k.animate(alongsideTransition: nil) { if $0.isCancelled { self.melden(false) } }
        }
        func playerViewController(_ c: AVPlayerViewController, willEndFullScreenPresentationWithAnimationCoordinator k: UIViewControllerTransitionCoordinator) {
            let lief = m.laeuft
            k.animate(alongsideTransition: nil) {
                guard !$0.isCancelled else { return }
                self.melden(false)
                if lief { self.m.fortsetzen() }
            }
        }
    }
}

/// Text zum Lesen und Markieren, auch eine lange Mitschrift rollt flüssig
private struct TextBild: UIViewRepresentable {
    let text: String
    func makeUIView(context: Context) -> UITextView {
        let t = UITextView()
        t.isEditable = false
        t.backgroundColor = .clear
        t.font = .preferredFont(forTextStyle: .body)
        t.adjustsFontForContentSizeCategory = true
        t.textColor = .label
        t.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 40, right: 16)
        t.alwaysBounceVertical = true
        t.text = text
        return t
    }
    func updateUIView(_ t: UITextView, context: Context) {}
}

/// QuickLook für PDF, Office, Bilder und alles Weitere
private struct DateiBild: UIViewControllerRepresentable {
    let datei: URL
    func makeCoordinator() -> Quelle { Quelle(datei) }
    func makeUIViewController(context: Context) -> QLPreviewController {
        let c = QLPreviewController()
        c.dataSource = context.coordinator   // QuickLook hält sie nur schwach, der Koordinator lebt so lange wie die Ansicht
        return c
    }
    func updateUIViewController(_ c: QLPreviewController, context: Context) {}

    final class Quelle: NSObject, QLPreviewControllerDataSource {
        let datei: NSURL
        init(_ url: URL) { datei = url as NSURL; super.init() }
        func numberOfPreviewItems(in c: QLPreviewController) -> Int { 1 }
        func previewController(_ c: QLPreviewController, previewItemAt i: Int) -> QLPreviewItem { datei }
    }
}
