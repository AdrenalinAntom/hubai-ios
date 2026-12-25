// „An Hubai“ teilen (Antonius 13.12.2026: „dass ich von Insta an die App schicken kann und dann in verschiedene Threads oder einfach
// so an einen neuen Chat“; Entwurf T1–T3 in /mnt/project-files/teilen-entwurf/, „passt“). Teilen-Erweiterung: Vorschau, Satz dazu,
// Schnellknöpfe, Ziel (neuer Chat, Chat, Projekt), dann über /z/chat-senden bzw. /z/projekt-senden an hubai.
// Die Erweiterung hat einen eigenen Schlüsselbund: Beim ersten Mal koppelt sie sich selbst über Tailscale als eigenes Gerät.
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@objc(TeilenController)
final class TeilenController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.04, green: 0.05, blue: 0.07, alpha: 1)
        let modell = TeilenModell()
        modell.schliessen = { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
        modell.abbrechen = { [weak self] in self?.extensionContext?.cancelRequest(withError: NSError(domain: "Hubai", code: 0)) }
        modell.oeffnen = { [weak self] url in self?.appOeffnen(url) }
        let h = UIHostingController(rootView: TeilenAnsicht(m: modell))
        h.view.backgroundColor = .clear
        addChild(h)
        h.view.frame = view.bounds
        h.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(h.view)
        h.didMove(toParent: self)
        modell.einlesen(extensionContext?.inputItems as? [NSExtensionItem] ?? [])
        laden = Task { [weak modell] in
            // Im Funkloch von selbst weiter versuchen, solange das Fenster offen ist
            while !Task.isCancelled, await modell?.zieleLaden() == false { try? await Task.sleep(nanoseconds: 6_000_000_000) }
        }
    }
    private var laden: Task<Void, Never>?
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        laden?.cancel()
    }

    /// Erweiterungen dürfen keine Apps öffnen; der Weg über die Responder-Kette geht trotzdem meistens. Sonst einfach schließen.
    private func appOeffnen(_ url: URL) {
        var r: UIResponder? = self
        while let x = r {
            // UIApplication.open ist in Erweiterungen gesperrt (APPLICATION_EXTENSION_API_ONLY = YES), darum über den Selektor.
            let sel = NSSelectorFromString("openURL:options:completionHandler:")
            if x is UIApplication, x.responds(to: sel), let imp = x.method(for: sel) {
                typealias Oeffnen = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                unsafeBitCast(imp, to: Oeffnen.self)(x, sel, url as NSURL, NSDictionary(), nil)
                break
            }
            r = x.next
        }
        extensionContext?.completeRequest(returningItems: nil)
    }
}

struct TeilenZiel: Identifiable, Equatable {
    let id: String          // "neu", "chat:<id>", "projekt:<pid>"
    let titel: String
    let unter: String
    let symbol: String
    var istBereich = false
}

/// Fotos in einer Größe, die in den knappen Speicher des Teilen-Fensters passt
enum TeilenFoto {
    /// Seitenlänge, mit der ein Bild höchstens so viele Punkte hat. Ein langes Bildschirmfoto bleibt damit lesbar.
    static func seite(_ breite: Double, _ hoehe: Double, punkte: Double) -> Int {
        let lang = max(breite, hoehe)
        guard breite > 0, hoehe > 0, breite * hoehe > punkte else { return max(1, Int(lang)) }
        return max(1, Int(lang * (punkte / (breite * hoehe)).squareRoot()))
    }

    /// Richtig herum gedreht. ImageIO holt das Foto dafür nicht erst in voller Größe in den Speicher.
    static func lesen(_ d: Data, punkte: Double) -> UIImage? {
        guard let q = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let m = CGImageSourceCopyPropertiesAtIndex(q, 0, nil) as? [CFString: Any],
              let breite = (m[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let hoehe = (m[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue,
              let b = CGImageSourceCreateThumbnailAtIndex(q, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: seite(breite, hoehe, punkte: punkte),
              ] as [CFString: Any] as CFDictionary) else { return UIImage(data: d) }
        return UIImage(cgImage: b)
    }
}

@MainActor
final class TeilenModell: ObservableObject {
    @Published var link: URL?
    @Published var text = ""
    @Published var bilder: [(Data, String)] = []
    @Published var vorschau: UIImage?
    @Published var notiz = ""
    @Published var schnell: String? = "Zusammenfassen"
    @Published var ziel = "neu"
    @Published var ziele: [TeilenZiel] = [TeilenZiel(id: "neu", titel: "Neuer Chat", unter: "Hubai fängt frisch an", symbol: "plus")]
    @Published var alleChats: [TeilenZiel] = []
    @Published var suche = ""
    @Published var sucheOffen = false
    @Published var sendet = false
    @Published private(set) var offen = 0
    @Published private(set) var lesefehler: String? { didSet { if let f = lesefehler, f != oldValue { Ansage.sagen(f) } } }
    private var hochgeladen: [String: String] = [:]
    @Published var fehler: String? { didSet { if let f = fehler, f != oldValue { Ansage.sagen(f) } } }
    /// Warum die Chats und Projekte noch fehlen
    @Published private(set) var zielHinweis: String?
    @Published var fertig: (titel: String, link: String)?
    var schliessen: () -> Void = {}
    var abbrechen: () -> Void = {}
    var oeffnen: (URL) -> Void = { _ in }

    static let schnellTexte: [(String, String)] = [
        ("Zusammenfassen", "Fass das kurz zusammen: Worum geht es, was ist wichtig?"),
        ("Tool prüfen", "Prüf das Tool oder Plugin darin: seriös, kostenlos, nützlich für Hubai? Wenn ja, schlag vor, wie wir es einbauen."),
        ("Merken", "Merk dir das an der passenden Stelle (Hubai-Wissen oder Ablage) und sag kurz, wo."),
        ("Rezept speichern", "Speicher das Rezept in meiner Ablage im Ordner Rezepte, mit Zutaten und Schritten."),
    ]

    var quelle: String {
        guard let h = link?.host?.replacingOccurrences(of: "www.", with: "") else { return bilder.isEmpty ? "Text" : (bilder.count == 1 ? "Bild" : "\(bilder.count) Bilder") }
        if h.contains("instagram") { return link!.path.contains("/reel") ? "Instagram · Reel" : "Instagram" }
        if h.contains("tiktok") { return "TikTok" }
        if h.contains("youtu") { return "YouTube" }
        return h
    }

    private var auswahl = TeilenInhalt()

    private func inhaltPruefen() {
        guard offen == 0, lesefehler == nil else { return }
        guard let inhalt = auswahl.vollstaendig() else {
            lesefehler = "Ein Teil fehlt. Bitte erneut teilen."
            return
        }
        text = inhalt.text
        let zeit = Self.stempel()
        bilder = inhalt.bilder.enumerated().map { i, jpg in (jpg, "Geteilt \(zeit)-\(i + 1).jpg") }
        if link == nil, let u = Self.ersterLink(text), TeilenPruefung.webLink(u) { link = u }
        if !TeilenPruefung.hatInhalt(link: link, text: text, bilder: bilder.count) {
            lesefehler = "Bitte einen Link, Text oder ein Bild teilen."
        }
    }

    func einlesen(_ items: [NSExtensionItem]) {
        var fotos: [(NSItemProvider, Int)] = []
        for item in items {
            var begleittext = item.attributedContentText?.string
            auswahl.begleittext(begleittext)
            for p in item.attachments ?? [] {
                if TeilenPruefung.nurMetadaten(p.registeredTypeIdentifiers, name: p.suggestedName) { continue }
                if p.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) ||
                    (p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) &&
                     !p.hasItemConformingToTypeIdentifier(UTType.image.identifier)) {
                    lesefehler = "Diese Datei lässt sich nicht teilen. Es wurde nichts gesendet."
                    continue
                }
                offen += 1
                if p.hasItemConformingToTypeIdentifier(UTType.url.identifier) && !p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { d, fehler in
                        var u: URL? = d as? URL
                        if u == nil, let n = d as? NSURL { u = n as URL }
                        if u == nil, let roh = d as? Data { u = URL(dataRepresentation: roh, relativeTo: nil) }
                        Task { @MainActor in
                            defer { self.offen -= 1; self.inhaltPruefen() }
                            guard fehler == nil, let u, TeilenPruefung.webLink(u) else {
                                self.lesefehler = "Der Link konnte nicht gelesen werden. Bitte erneut teilen."
                                return
                            }
                            if let bisher = self.link, bisher != u {
                                self.lesefehler = "Bitte nur einen Link auf einmal teilen."
                                return
                            }
                            self.link = u
                        }
                    }
                } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    guard let platz = auswahl.bildPlatz() else {
                        offen -= 1
                        lesefehler = "Bitte höchstens zehn Bilder auf einmal teilen."
                        continue
                    }
                    fotos.append((p, platz))
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    let platz = auswahl.textPlatz()
                    let vergleich = begleittext
                    begleittext = nil
                    p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { d, fehler in
                        let t = (d as? String) ?? (d as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        Task { @MainActor in
                            defer { self.offen -= 1; self.inhaltPruefen() }
                            guard fehler == nil, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                                self.lesefehler = "Der Text fehlt. Bitte erneut teilen."
                                return
                            }
                            self.auswahl.text(t, an: platz, auchAlsBegleittext: vergleich)
                        }
                    }
                } else {
                    offen -= 1
                    lesefehler = "Dieser Anhang lässt sich nicht teilen."
                }
            }
        }
        inhaltPruefen()
        // Eins nach dem anderen: iOS beendet das Teilen, sobald mehrere große Fotos gleichzeitig im Speicher liegen.
        Task { for (p, platz) in fotos { await fotoLesen(p, platz) } }
    }

    private func fotoLesen(_ p: NSItemProvider, _ platz: Int) async {
        defer { offen -= 1; inhaltPruefen() }
        let foto: (jpg: Data, klein: UIImage?)? = await withCheckedContinuation { weiter in
            p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, _ in
                weiter.resume(returning: autoreleasepool { () -> (jpg: Data, klein: UIImage?)? in
                    guard let d, let jpg = TeilenFoto.lesen(d, punkte: 12_500_000)?.jpegData(compressionQuality: 0.85), !jpg.isEmpty else { return nil }
                    return (jpg, platz == 0 ? TeilenFoto.lesen(jpg, punkte: 500_000) : nil)
                })
            }
        }
        guard let foto else {
            lesefehler = "Ein Bild fehlt. Bitte die Bilder erneut teilen."
            return
        }
        auswahl.bild(foto.jpg, an: platz)
        if platz == 0 { vorschau = foto.klein }
    }

    static func ersterLink(_ t: String) -> URL? {
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return d.firstMatch(in: t, range: NSRange(t.startIndex..., in: t))?.url
    }
    static func stempel() -> String { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH-mm-ss"; return f.string(from: Date()) }

    // MARK: hubai

    private func anfrage(_ teil: String, _ daten: [String: Any]? = nil, roh: Data? = nil, query: [URLQueryItem] = []) async throws -> [String: Any] {
        var k = URLComponents(url: Verbindung.basis.appendingPathComponent("z/" + teil), resolvingAgainstBaseURL: false)!
        if !query.isEmpty { k.queryItems = query }
        var r = URLRequest(url: k.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: roh == nil ? 20 : 120)
        r.httpMethod = "POST"
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        if let s = Verbindung.schluessel, !Verbindung.ueberTailscale { r.setValue("hubai_geraet=\(s)", forHTTPHeaderField: "Cookie") }
        if let roh = roh { r.httpBody = roh } else {
            r.setValue("application/json", forHTTPHeaderField: "content-type")
            r.httpBody = try JSONSerialization.data(withJSONObject: daten ?? [:])
        }
        let (d, a) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
        if let h = a as? HTTPURLResponse, h.statusCode >= 400 {
            throw NSError(domain: "Hubai", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: (j["fehler"] as? String) ?? "Fehler \(h.statusCode)"])
        }
        return j
    }

    /// Erweiterung koppeln (einmal, über Tailscale), sonst direkt über Tailscale
    private func verbinden() async {
        guard Verbindung.schluessel == nil else { return }
        // Nachladen und Senden warten auf dasselbe Koppeln, sonst stünde das Teilen zweimal in der Geräteliste
        if let koppeln { _ = await koppeln.value; return }
        let lauf = Task { await Verbindung.automatischKoppeln(name: "iPhone · Teilen") }
        koppeln = lauf
        _ = await lauf.value
        koppeln = nil
    }
    private var koppeln: Task<Bool, Never>?

    /// Das Teilen ist ein eigenes Gerät. Hat hubai es abgemeldet, geht es wie beim ersten Mal wieder über Tailscale los.
    private func abgemeldet(_ fehler: Error, mit schluessel: String?) async -> Bool {
        guard (fehler as NSError).domain == "Hubai", (fehler as NSError).code == 401, let schluessel else { return false }
        // Nachladen und Senden fragen gemeinsam nach. Hat der andere Weg den Schlüssel schon gelöscht oder ersetzt, gilt das auch hier.
        if let nachfrage {
            await nachfrage.value
        } else if Verbindung.schluessel == schluessel {
            let lauf = Task {
                guard await Verbindung.abgemeldet() else { return }
                // Wie in der App: erst die zweite klare Antwort zählt
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if await Verbindung.abgemeldet(nachfrage: true) { Verbindung.schluessel = nil }
            }
            nachfrage = lauf
            await lauf.value
            nachfrage = nil
        }
        return Verbindung.schluessel != schluessel
    }
    private var nachfrage: Task<Void, Never>?
    private static let ohneSchluessel = "Schalte zum Teilen einmal Tailscale ein. Danach geht es überall."

    /// false: später noch einmal versuchen
    func zieleLaden() async -> Bool {
        await verbinden()
        let schluessel = Verbindung.schluessel
        var neu = [ziele[0]]
        let uhr = DateFormatter(); uhr.dateFormat = "dd.MM. HH:mm"
        do {
            let c = try await anfrage("chats")
            // Zuletzt benutzte zuerst, wie in der App. hubai schickt die Reihenfolge des Anlegens.
            let zuletzt = (c["gespraeche"] as? [[String: Any]] ?? []).sorted { ($0["zeit"] as? Double ?? 0) > ($1["zeit"] as? Double ?? 0) }
            let l = zuletzt.compactMap { g -> TeilenZiel? in
                guard let id = g["id"] as? String else { return nil }
                let z = (g["zeit"] as? Double).map { uhr.string(from: Date(timeIntervalSince1970: $0 / 1000)) } ?? ""
                return TeilenZiel(id: "chat:\(id)", titel: g["titel"] as? String ?? "Chat", unter: "Chat · \(z)", symbol: "bubble.left")
            }
            alleChats = l
            neu += l.prefix(3)
        } catch {
            let ohne = await abgemeldet(error, mit: schluessel)
            zielHinweis = ohne || Verbindung.schluessel == nil ? Self.ohneSchluessel : "Gerade keine Verbindung zu Hubai. Deine Chats erscheinen, sobald sie wieder da ist."
            return false
        }
        let p = try? await anfrage("projekte")
        if let l = p?["projekte"] as? [[String: Any]] {
            for gruppe in ProjektGruppe.aus(l.compactMap { ProjektInfo($0) }) {
                let projekt = gruppe.haupt
                neu.append(TeilenZiel(id: "projekt:\(projekt.id)", titel: "Projekt \(projekt.name)",
                                      unter: "An den Koordinator", symbol: projekt.symbol))
                for bereich in gruppe.bereiche {
                    neu.append(TeilenZiel(id: "projekt:\(bereich.id)", titel: bereich.name,
                                          unter: "Bereich von \(projekt.name)", symbol: "arrow.turn.down.right",
                                          istBereich: true))
                }
            }
        }
        // Wer inzwischen einen Chat gewählt hat, behält ihn in der Liste
        if let g = ziele.first(where: { $0.id == ziel }), !neu.contains(where: { $0.id == ziel }) { neu.insert(g, at: 1) }
        ziele = neu
        zielHinweis = p == nil ? "Deine Projekte fehlen noch. Sie erscheinen, sobald Hubai antwortet." : nil
        return p != nil
    }

    var gefiltert: [TeilenZiel] {
        let s = suche.trimmingCharacters(in: .whitespaces).lowercased()
        return s.isEmpty ? alleChats : alleChats.filter { $0.titel.lowercased().contains(s) }
    }

    func waehlen(_ z: TeilenZiel) {
        ziel = z.id
        if !ziele.contains(z) { ziele.insert(z, at: min(1, ziele.count)) }
        sucheOffen = false
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private var unbestaetigt = false   // ein Versuch blieb ohne klare Antwort

    func senden() async {
        guard !sendet, fertig == nil, offen == 0, lesefehler == nil else { return }
        guard TeilenPruefung.hatInhalt(link: link, text: text, bilder: bilder.count) else { return }
        let ziel = self.ziel
        sendet = true; fehler = nil
        defer { sendet = false }
        var abgeschickt = false
        await verbinden()
        let schluessel = Verbindung.schluessel
        var erreicht = schluessel != nil
        do {
            // Ohne Schlüssel geht es nur über Tailscale. Erst nachsehen, ob hubai da ist, dann senden.
            if !erreicht { _ = try await anfrage("einstellungen"); erreicht = true }
            let projekt = ziel.hasPrefix("projekt:")
            var neu = false
            if (projekt && !bilder.isEmpty) || text.count > 4000 {
                let info = try await anfrage("einstellungen")
                neu = (info["einstellungen"] as? [String: Any])?["neues_aussehen"] as? Bool == true
            }
            guard neu || text.count <= 4000 || TeilenInhalt.nurLink(text, link) else {
                fehler = "Bitte den geteilten Text auf höchstens 4.000 Zeichen kürzen."
                return
            }
            let kurzauftrag = Self.schnellTexte.first { $0.0 == schnell }?.1
            let nachricht = TeilenInhalt.nachricht(quelle: quelle, link: link, text: text, schnell: kurzauftrag, notiz: notiz)
            let zielName = ziele.first(where: { $0.id == ziel })?.titel ?? "Neuer Chat"
            guard nachricht.utf16.count <= 20_000 else {
                fehler = "Bitte die Nachricht kürzen. Mit Link und Auftrag sind höchstens 20.000 Zeichen möglich."
                return
            }
            var anhaenge: [String] = []
            for (d, name) in bilder {
                if let pfad = hochgeladen[name] {
                    anhaenge.append(pfad)
                    continue
                }
                let j = try await anfrage("hochladen", roh: d, query: [URLQueryItem(name: "ordner", value: "Eingang"), URLQueryItem(name: "name", value: name)])
                guard let pfad = (j["abgelegt"] as? String) ?? (j["pfad"] as? String),
                      !pfad.isEmpty, !anhaenge.contains(pfad) else {
                    fehler = "Ein Bild wurde nicht bestätigt. Bitte erneut versuchen."
                    return
                }
                hochgeladen[name] = pfad
                anhaenge.append(pfad)
            }
            if projekt {
                let pid = String(ziel.dropFirst(8))
                let inhalt: String
                if neu {
                    inhalt = ([nachricht] + anhaenge.map { "`\($0)`" }).joined(separator: "\n")
                } else {
                    inhalt = nachricht + (anhaenge.isEmpty ? "" : "\n[Anhänge in der Ablage: \(anhaenge.joined(separator: "; "))]")
                }
                guard inhalt.utf16.count <= 20_000 else {
                    fehler = "Bitte die Nachricht kürzen, damit alle Bildpfade in die 20.000 Zeichen passen."
                    return
                }
                abgeschickt = true
                let j = try await anfrage("projekt-senden", ["pid": pid, "text": inhalt])
                guard j["ok"] as? Bool == true else { throw URLError(.badServerResponse) }
                fertig = (zielName, "projekt:\(pid)")
            } else {
                let id = ziel.hasPrefix("chat:") ? String(ziel.dropFirst(5)) : "neu"
                abgeschickt = true
                let j = try await anfrage("chat-senden", ["id": id, "text": nachricht, "anhaenge": anhaenge])
                guard let chat = j["id"] as? String, !chat.isEmpty, chat != "neu", id == "neu" || chat == id else {
                    throw URLError(.badServerResponse)
                }
                fertig = (zielName, "chat:\(chat)")
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            // Nicht erreicht oder 401: In beiden Fällen hat hubai sicher nichts angenommen.
            var ohne = !erreicht && error is URLError
            if !ohne { ohne = await abgemeldet(error, mit: schluessel) }
            if ohne {
                fehler = (error as? URLError)?.code == .notConnectedToInternet ? "Gerade kein Internet. Bitte gleich noch einmal senden." : Self.ohneSchluessel
            } else {
                // Sagt hubai selbst Nein, etwa weil es in dem Chat noch antwortet, ist sicher nichts angekommen.
                let n = error as NSError
                let klar = n.domain == "Hubai" && (400..<500).contains(n.code) && n.code != 408 && n.code != 429
                if klar { abgeschickt = false }
                if abgeschickt { unbestaetigt = true }
                let satz = error.localizedDescription
                fehler = abgeschickt ? "Versand nicht bestätigt. Bitte vor erneutem Senden den Verlauf prüfen. " + satz
                    // Blieb ein früherer Versuch offen, kann er angekommen sein. Dann nie „nichts gesendet“ behaupten.
                    : klar && unbestaetigt ? satz + (satz.hasSuffix(".") ? "" : ".") + " Dein erster Versuch ist vielleicht schon angekommen. Bitte den Verlauf prüfen."
                    : !klar || satz.lowercased().contains("gesendet") ? satz : satz + (satz.hasSuffix(".") ? "" : ".") + " Es wurde nichts gesendet."
            }
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}

struct TeilenAnsicht: View {
    @ObservedObject var m: TeilenModell
    private let akzent = Color(red: 0.49, green: 0.42, blue: 1)
    private let fl = Color(red: 0.086, green: 0.10, blue: 0.14)
    private let rand = Color(red: 0.15, green: 0.17, blue: 0.24)
    private let leise = Color(red: 0.54, green: 0.58, blue: 0.66)
    @Environment(\.dynamicTypeSize) private var schrift
    @ScaledMetric(relativeTo: .headline) private var knopfPlatz: CGFloat = 86   // so viel braucht „An Hubai schicken“ unten

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.11, green: 0.09, blue: 0.25), Color(red: 0.04, green: 0.05, blue: 0.07)], center: .top, startRadius: 10, endRadius: 600).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button { m.abbrechen() } label: { Text("Abbrechen").frame(minHeight: 44).contentShape(Rectangle()) }.foregroundColor(akzent)
                    Spacer()
                    Text("An Hubai").font(.headline).foregroundColor(.white)
                    Spacer()
                    Text("Abbrechen").opacity(0)
                }
                .padding(.horizontal, 18).padding(.top, 5)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        karte
                        TextField("Was soll Hubai damit? (optional)", text: $m.notiz, axis: .vertical)
                            .lineLimit(1...4)
                            .foregroundColor(.white)
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(fl))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(rand))
                        titel("SCHNELL")
                        FlussZeile(eintraege: TeilenModell.schnellTexte.map { $0.0 }, an: m.schnell, akzent: akzent, fl: fl, rand: rand) { s in
                            m.schnell = m.schnell == s ? nil : s
                            UISelectionFeedbackGenerator().selectionChanged()
                        }
                        titel("WOHIN")
                        VStack(spacing: 0) {
                            ForEach(m.ziele) { z in zeile(z).padding(.leading, z.istBereich ? 20 : 0) }
                            Button { withAnimation { m.sucheOffen.toggle() } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "ellipsis").frame(width: 30, height: 30).background(Circle().fill(Color.white.opacity(0.08)))
                                    Text("Andere Chats suchen …").foregroundColor(.white)
                                    Spacer()
                                    Image(systemName: m.sucheOffen ? "chevron.up" : "chevron.right").foregroundColor(leise)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if m.sucheOffen {
                                TextField("Suchen", text: $m.suche).foregroundColor(.white).padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06))).padding(.horizontal, 14).padding(.bottom, 8)
                                ForEach(m.gefiltert.prefix(30)) { z in
                                    Button { m.waehlen(z) } label: {
                                        HStack { Text(z.titel).foregroundColor(.white).lineLimit(schrift.isAccessibilitySize ? 3 : 1); Spacer(); Text(z.unter).font(.caption).foregroundColor(leise) }
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                            .frame(minHeight: 44).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 14).fill(fl))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(rand))
                    }
                    .padding(.horizontal, 16).padding(.bottom, knopfPlatz + 14)
                }
            }
            .disabled(m.sendet)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let f = m.lesefehler ?? m.fehler ?? m.zielHinweis {
                    let ruhig = m.lesefehler == nil && m.fehler == nil
                    Label(f, systemImage: ruhig ? "wifi.slash" : "exclamationmark.triangle")
                        .font(.footnote).foregroundColor(ruhig ? leise : .orange)
                        .padding(.horizontal, 16).padding(.bottom, knopfPlatz)
                }
            }
            VStack {
                Spacer()
                Button { Task { await m.senden() } } label: {
                    HStack(spacing: 8) {
                        if m.sendet { ProgressView().tint(.white) }
                        Text(m.offen > 0 ? "Wird geladen …" : m.sendet ? "Wird geschickt …" : "An Hubai schicken").font(.headline)
                    }
                    .foregroundColor(.white).frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 16).fill(akzent))
                }
                .disabled(m.sendet || m.offen > 0 || m.lesefehler != nil)
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
            if let f = m.fertig { geschickt(f) }
        }
        .preferredColorScheme(.dark)
    }

    private var karte: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if let b = m.vorschau { Image(uiImage: b).resizable().scaledToFit() }
                else { LinearGradient(colors: [Color(red: 0.23, green: 0.11, blue: 0.36), Color(red: 0.76, green: 0.34, blue: 0.23)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Image(systemName: m.link == nil ? "text.alignleft" : "link").foregroundColor(.white.opacity(0.8))) }
            }
            .frame(width: 64, height: 84).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(m.quelle).font(.caption).foregroundColor(leise)
                Text(kopf).font(.subheadline.weight(.semibold)).foregroundColor(.white).lineLimit(3)
                if let l = m.link { Text(l.absoluteString).font(.caption).foregroundColor(leise).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(fl))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(rand))
    }
    private var kopf: String {
        let t = m.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty && t != m.link?.absoluteString { return String(t.prefix(140)) }
        return m.link == nil ? (m.bilder.isEmpty ? "Inhalt" : "Bild") : "Link"
    }

    private func titel(_ t: String) -> some View { Text(t).font(.caption).foregroundColor(leise).padding(.leading, 4).padding(.top, 4) }

    private func zeile(_ z: TeilenZiel) -> some View {
        Button { m.waehlen(z) } label: {
            HStack(spacing: 12) {
                Image(systemName: z.symbol).font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                    .frame(width: 30, height: 30).background(Circle().fill(z.id.hasPrefix("projekt:") ? Color(red: 0.23, green: 0.16, blue: 0.42) : Color.white.opacity(0.08)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(z.titel).foregroundColor(.white).lineLimit(schrift.isAccessibilitySize ? 3 : 1)
                    Text(z.unter).font(.caption).foregroundColor(leise).lineLimit(schrift.isAccessibilitySize ? 2 : 1)
                }
                Spacer()
                ZStack {
                    Circle().stroke(m.ziel == z.id ? akzent : Color.white.opacity(0.25), lineWidth: 2).frame(width: 22, height: 22)
                    if m.ziel == z.id { Circle().fill(akzent).frame(width: 12, height: 12) }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(m.ziel == z.id ? .isSelected : [])
    }

    private func geschickt(_ f: (titel: String, link: String)) -> some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 10) {
                Image(systemName: "checkmark").font(.system(size: 26, weight: .bold)).foregroundColor(.white).frame(width: 54, height: 54).background(Circle().fill(Color.green))
                Text("An Hubai geschickt").font(.headline).foregroundColor(.white)
                Text("\(f.titel)\(m.schnell.map { " · \($0)" } ?? "")").font(.subheadline).foregroundColor(leise).multilineTextAlignment(.center)
                HStack(spacing: 10) {
                    Button { m.schliessen() } label: { Text("Fertig").font(.headline).foregroundColor(.white).frame(maxWidth: .infinity).padding(.vertical, 11).background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.1))) }
                    Button {
                        let enc = f.link.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? f.link
                        if let u = URL(string: "hubai://link/\(enc)") { m.oeffnen(u) } else { m.schliessen() }
                    } label: { Text("Öffnen").font(.headline).foregroundColor(.white).frame(maxWidth: .infinity).padding(.vertical, 11).background(RoundedRectangle(cornerRadius: 12).fill(akzent)) }
                }
                .lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, 6)
            }
            .padding(24)
            .frame(width: 290)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.11, green: 0.12, blue: 0.16)))
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { UIAccessibility.post(notification: .screenChanged, argument: nil) }
        .transition(.opacity)
    }
}

/// Schnellknöpfe in Zeilen umbrechen
struct FlussZeile: View {
    let eintraege: [String]
    let an: String?
    let akzent: Color, fl: Color, rand: Color
    let tippen: (String) -> Void
    @Environment(\.dynamicTypeSize) private var schrift
    var body: some View {
        let je = schrift.isAccessibilitySize ? 1 : 3
        let zeilen = stride(from: 0, to: eintraege.count, by: je).map { Array(eintraege[$0..<min($0 + je, eintraege.count)]) }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(zeilen, id: \.self) { z in
                HStack(spacing: 8) {
                    ForEach(z, id: \.self) { e in
                        Button { tippen(e) } label: {
                            Text(e).font(.subheadline).foregroundColor(.white).padding(.horizontal, 12).frame(minHeight: 44)
                                .background(Capsule().fill(an == e ? akzent : fl)).overlay(Capsule().stroke(an == e ? akzent : rand))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(an == e ? .isSelected : [])
                    }
                }
            }
        }
    }
}
