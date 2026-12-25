// „An Hubai“ teilen (Antonius 25.12.2026: „dass man direkt in einem neuen Chat ist und dabei in ein Chat oder Projekt springen kann“).
// Das Fenster fragt nichts. Es bringt das Geteilte zu hubai und öffnet die App, dort hängt es am Eingabefeld eines neuen Chats
// (Geteiltes.swift). Öffnet iOS die App nicht, wartet es auf hubai und steht beim nächsten Öffnen da.
// Die Erweiterung hat einen eigenen Schlüsselbund: Beim ersten Mal koppelt sie sich selbst über Tailscale als eigenes Gerät.
import SwiftUI
import UIKit

@objc(TeilenController)
final class TeilenController: UIViewController {
    private let modell = TeilenModell()

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = Grund.bg.ui(hell: false)
        modell.schliessen = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        modell.abbrechen = { [weak self] in self?.extensionContext?.cancelRequest(withError: NSError(domain: "Hubai", code: 0)) }
        modell.oeffnen = { [weak self] url in await self?.appOeffnen(url) ?? false }
        let h = UIHostingController(rootView: TeilenAnsicht(m: modell))
        h.view.backgroundColor = .clear
        addChild(h)
        h.view.frame = view.bounds
        h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(h.view)
        h.didMove(toParent: self)
        // Ging Hubai auf, ohne dass iOS es meldet, soll dieses Fenster nicht in der anderen App stehen bleiben.
        NotificationCenter.default.addObserver(self, selector: #selector(imHintergrund), name: Notification.Name("NSExtensionHostDidEnterBackgroundNotification"), object: nil)
        modell.beginnen(extensionContext?.inputItems as? [NSExtensionItem] ?? [])
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        modell.beenden()
    }
    @objc private func imHintergrund() { modell.imHintergrund() }

    /// Für Erweiterungen gibt es dafür keinen eigenen Weg. Über die Responder-Kette geht es, auch mit iOS 26 und 27.
    /// UIApplication ist hier gesperrt (APPLICATION_EXTENSION_API_ONLY = YES), darum über den Selektor.
    private func appOeffnen(_ url: URL) async -> Bool {
        let antwort = TeilenAntwort()
        return await withCheckedContinuation { (weiter: CheckedContinuation<Bool, Never>) in
            antwort.weiter = weiter
            let meldung: @convention(block) (Bool) -> Void = { ok in Task { @MainActor in antwort.geben(ok) } }
            let sel = NSSelectorFromString("openURL:options:completionHandler:")
            var gerufen = false
            var r: UIResponder? = self
            while let x = r {
                if x is UIApplication, x.responds(to: sel), let imp = x.method(for: sel) {
                    typealias Oeffnen = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                    unsafeBitCast(imp, to: Oeffnen.self)(x, sel, url as NSURL, NSDictionary(), unsafeBitCast(meldung, to: AnyObject.self))
                    gerufen = true
                    break
                }
                r = x.next
            }
            guard gerufen else { antwort.geben(false); return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                antwort.geben(false)
            }
        }
    }
}

/// Genau eine Antwort, auch wenn iOS sich gar nicht oder zu spät meldet
@MainActor
private final class TeilenAntwort {
    var weiter: CheckedContinuation<Bool, Never>?
    func geben(_ ok: Bool) { weiter?.resume(returning: ok); weiter = nil }
}

/// Wie weit das Hochladen ist
private final class TeilenFortschritt: NSObject, URLSessionTaskDelegate {
    private let melden: @Sendable (Int64) -> Void
    init(_ melden: @escaping @Sendable (Int64) -> Void) { self.melden = melden }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        melden(totalBytesSent)
    }
}

@MainActor
final class TeilenModell: ObservableObject {
    enum Stand: Equatable {
        case liest
        case laedt(Double)
        case bereit                 // liegt auf hubai, die App ging nicht von selbst auf
        case fehler(String, nochmal: Bool)
    }
    @Published private(set) var stand: Stand = .liest {
        didSet {
            guard stand != oldValue else { return }
            if case .fehler(let t, _) = stand { Ansage.sagen(t) }
            if case .bereit = stand { Ansage.sagen("Liegt bei Hubai bereit. Öffne Hubai.") }
        }
    }
    var schliessen: () -> Void = {}
    var abbrechen: () -> Void = {}
    var oeffnen: (URL) async -> Bool = { _ in false }

    private let nr = UUID().uuidString.lowercased()     // dieselbe bei jedem Versuch: So liegt es nie doppelt auf hubai
    private let ordner = FileManager.default.temporaryDirectory.appendingPathComponent("teilen-" + UUID().uuidString)
    private var paket: TeilenPaket?
    private var kennungen: [String] = []
    private var pfade: [String?] = []
    @Published private(set) var liegtBereit = false     // ab hier wartet es auf hubai, Abbrechen ginge ins Leere
    private var lauf: Task<Void, Never>?

    func beginnen(_ items: [NSExtensionItem]) {
        altesLoeschen()
        lauf = Task { [weak self] in
            guard let self else { return }
            do {
                let p = try await TeilenLeser(ordner: self.ordner).lesen(items)
                self.paket = p
                self.kennungen = p.dateien.map { _ in UUID().uuidString }
                self.pfade = p.dateien.map { _ in nil }
            } catch {
                if !Task.isCancelled { self.stand = .fehler((error as? TeilenFehler ?? .unlesbar).localizedDescription, nochmal: false) }
                return
            }
            await self.hinbringen()
        }
    }
    func nochmal() {
        lauf?.cancel()
        stand = .liest
        lauf = Task { [weak self] in await self?.hinbringen() }
    }
    func beenden() {
        lauf?.cancel()
        try? FileManager.default.removeItem(at: ordner)
    }
    /// iOS hält das Fenster manchmal an, bevor es aufräumen kann. Ein anderes Teilen kann gerade laufen, darum erst nach einer Stunde.
    private func altesLoeschen() {
        let f = FileManager.default
        for u in (try? f.contentsOfDirectory(at: f.temporaryDirectory, includingPropertiesForKeys: [.creationDateKey])) ?? [] where u.lastPathComponent.hasPrefix("teilen-") {
            if let seit = (try? u.resourceValues(forKeys: [.creationDateKey]))?.creationDate, seit.timeIntervalSinceNow < -3600 { try? f.removeItem(at: u) }
        }
    }
    func imHintergrund() { if liegtBereit { fertig() } }
    func fertig() {
        guard !zu else { return }
        zu = true
        schliessen()
    }
    private var zu = false

    /// Im Funkloch von selbst weiter versuchen, solange das Fenster offen ist
    private func hinbringen() async {
        while !Task.isCancelled {
            await verbinden()
            let schluessel = Verbindung.schluessel
            do {
                try await uebergeben()
                break
            } catch {
                guard !Task.isCancelled else { return }
                let (text, vonSelbst) = await deuten(error, mit: schluessel)
                guard !Task.isCancelled else { return }
                stand = .fehler(text, nochmal: true)
                guard vonSelbst else { return }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        guard !Task.isCancelled, let u = URL(string: "hubai://link/geteilt%3A" + nr) else { return }
        liegtBereit = true
        try? FileManager.default.removeItem(at: ordner) // alles auf hubai, die Kopien braucht niemand mehr
        if await oeffnen(u) { fertig() } else { stand = .bereit }
    }

    private func uebergeben() async throws {
        guard let paket else { throw TeilenFehler.nichts }
        let gesamt = max(1, paket.dateien.reduce(0) { $0 + $1.bytes })
        var vorher: Int64 = 0
        for (i, d) in paket.dateien.enumerated() {
            try Task.checkCancellation()
            if pfade[i] == nil { pfade[i] = try await hochladen(d, kennung: kennungen[i], vorher: vorher, gesamt: gesamt) }
            vorher += d.bytes
        }
        do {
            _ = try await antwort(anfrage("geteilt", ["aktion": "neu", "id": nr, "text": paket.text, "link": paket.link, "anhaenge": pfade.compactMap { $0 }]))
        } catch {
            // Eine Datei liegt nicht mehr dort: beim nächsten Versuch noch einmal hochladen
            if (error as NSError).domain == "Hubai", (error as NSError).code == 409 { neuHochladen() }
            throw error
        }
    }
    private func neuHochladen() {
        kennungen = kennungen.map { _ in UUID().uuidString }
        pfade = pfade.map { _ in nil }
    }

    // MARK: hubai

    private func kopf(_ url: URL, frist: TimeInterval) -> URLRequest {
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: frist)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        if let s = Verbindung.schluessel, !Verbindung.ueberTailscale { r.setValue("hubai_geraet=\(s)", forHTTPHeaderField: "Cookie") }
        return r
    }
    private func anfrage(_ teil: String, _ daten: [String: Any]) throws -> URLRequest {
        var r = kopf(Verbindung.basis.appendingPathComponent("z/" + teil), frist: 20)
        r.setValue("application/json", forHTTPHeaderField: "content-type")
        r.httpBody = try JSONSerialization.data(withJSONObject: daten)
        return r
    }
    private func antwort(_ r: URLRequest) async throws -> [String: Any] {
        let (d, a) = try await URLSession.shared.data(for: r)
        return try auspacken(d, a)
    }
    private func auspacken(_ d: Data, _ a: URLResponse) throws -> [String: Any] {
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        if let h = a as? HTTPURLResponse, h.statusCode >= 400 {
            throw NSError(domain: "Hubai", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: (j["fehler"] as? String) ?? "Fehler \(h.statusCode)"])
        }
        return j
    }

    /// „geteilt“ sagt hubai, dass Antonius die Datei selbst geschickt hat: Nur solche Aufnahmen werden zu Text.
    private func hochladen(_ d: TeilenDatei, kennung: String, vorher: Int64, gesamt: Int64) async throws -> String {
        var k = URLComponents(url: Verbindung.basis.appendingPathComponent("z/hochladen"), resolvingAgainstBaseURL: false)!
        k.queryItems = [URLQueryItem(name: "ordner", value: "Eingang"), URLQueryItem(name: "name", value: d.name), URLQueryItem(name: "geteilt", value: "1")]
        var r = kopf(k.url!, frist: 120)
        r.setValue(kennung, forHTTPHeaderField: "x-hubai-upload")
        r.setValue("application/octet-stream", forHTTPHeaderField: "content-type")
        let fortschritt = TeilenFortschritt { [weak self] gesendet in
            Task { @MainActor in self?.vorangekommen(Double(vorher + gesendet) / Double(gesamt)) }
        }
        do {
            // Aus der Datei, nicht aus dem Speicher: Ein Video wäre für dieses Fenster zu groß.
            let (roh, a) = try await URLSession.shared.upload(for: r, fromFile: d.ort, delegate: fortschritt)
            let j = try auspacken(roh, a)
            guard let pfad = (j["abgelegt"] as? String) ?? (j["pfad"] as? String), !pfad.isEmpty else { throw URLError(.badServerResponse) }
            return pfad
        } catch {
            if (error as NSError).domain == "Hubai", (error as NSError).code == 409 { neuHochladen() }
            throw error
        }
    }
    private func vorangekommen(_ anteil: Double) {
        guard !liegtBereit, paket?.dateien.isEmpty == false else { return }
        if case .laedt(let bisher) = stand, anteil - bisher < 0.01, anteil >= bisher { return }
        stand = .laedt(min(1, max(0, anteil)))
    }

    /// Erweiterung koppeln (einmal, über Tailscale), sonst direkt über Tailscale
    private func verbinden() async {
        guard Verbindung.schluessel == nil else { return }
        _ = await Verbindung.automatischKoppeln(name: "iPhone · Teilen")
    }

    /// Das Teilen ist ein eigenes Gerät. Hat hubai es abgemeldet, geht es wie beim ersten Mal wieder über Tailscale los.
    private func abgemeldet(_ fehler: Error, mit schluessel: String?) async -> Bool {
        guard (fehler as NSError).domain == "Hubai", (fehler as NSError).code == 401, let schluessel else { return false }
        if Verbindung.schluessel == schluessel, await Verbindung.abgemeldet() {
            // Wie in der App: erst die zweite klare Antwort zählt
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if await Verbindung.abgemeldet(nachfrage: true) { Verbindung.schluessel = nil }
        }
        return Verbindung.schluessel != schluessel
    }

    /// Was dasteht und ob es von selbst weitergeht
    private func deuten(_ fehler: Error, mit schluessel: String?) async -> (String, Bool) {
        let ohneSchluessel = "Schalte zum Teilen einmal Tailscale ein. Danach geht es überall."
        if await abgemeldet(fehler, mit: schluessel) { return (ohneSchluessel, true) }
        if let netz = fehler as? URLError {
            if netz.code == .notConnectedToInternet { return ("Gerade kein Internet. Es geht von selbst weiter.", true) }
            return (Verbindung.schluessel == nil ? ohneSchluessel : "Gerade keine Verbindung zu Hubai. Es geht von selbst weiter.", true)
        }
        let n = fehler as NSError
        if n.domain == "Hubai", [502, 503, 504].contains(n.code) { return ("Hubai startet gerade neu. Es geht von selbst weiter.", true) }
        return (fehler.localizedDescription, false)
    }
}

struct TeilenAnsicht: View {
    @ObservedObject var m: TeilenModell
    @Environment(\.accessibilityReduceMotion) private var ruhig
    private let text = Grund.text.farbe(hell: false), leise = Grund.leise.farbe(hell: false)

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { m.abbrechen() } label: { Text("Abbrechen").foregroundColor(text).frame(minHeight: 44).contentShape(Rectangle()) }
                    .opacity(m.liegtBereit ? 0 : 1).disabled(m.liegtBereit)
                Spacer()
            }
            .padding(.horizontal, 20).padding(.top, 6)
            Spacer(minLength: 20)
            mitte.padding(.horizontal, 32).frame(maxWidth: 420)
            Spacer(minLength: 20)
            unten.padding(.horizontal, 20).padding(.bottom, 16)
        }
        .animation(ruhig ? nil : .easeOut(duration: 0.2), value: m.stand)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var mitte: some View {
        switch m.stand {
        case .liest:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large).tint(text)
                titel("Kommt zu Hubai")
            }
            .accessibilityElement(children: .combine)
        case .laedt(let anteil):
            VStack(spacing: 16) {
                titel("Kommt zu Hubai")
                ProgressView(value: anteil).tint(text).frame(maxWidth: 220)
                Text("\(Int((anteil * 100).rounded())) %").font(.subheadline).monospacedDigit().foregroundColor(leise)
            }
            .accessibilityElement(children: .combine)
        case .bereit:
            VStack(spacing: 10) {
                Image(systemName: "checkmark").font(.title.weight(.semibold)).foregroundColor(text).padding(.bottom, 6).accessibilityHidden(true)
                titel("Liegt bei Hubai bereit")
                satz("Öffne Hubai. Es hängt dann am Eingabefeld.")
            }
        case .fehler(let grund, _):
            VStack(spacing: 10) {
                titel("Noch nicht bei Hubai")
                satz(grund)
            }
        }
    }
    @ViewBuilder private var unten: some View {
        switch m.stand {
        case .bereit: knopf("Fertig") { m.fertig() }
        case .fehler(_, nochmal: true): knopf("Nochmal") { m.nochmal() }
        default: EmptyView()
        }
    }
    private func titel(_ t: String) -> some View {
        Text(t).font(.title3.weight(.semibold)).foregroundColor(text).multilineTextAlignment(.center)
    }
    private func satz(_ t: String) -> some View {
        Text(t).font(.body).foregroundColor(leise).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func knopf(_ t: String, _ tippen: @escaping () -> Void) -> some View {
        Button(action: tippen) {
            Text(t).font(.headline).foregroundColor(Grund.aufHaupt.farbe(hell: false)).frame(maxWidth: 420, minHeight: 50)
                .background(Capsule().fill(Grund.haupt.farbe(hell: false))).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
