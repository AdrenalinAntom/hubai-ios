// „An Hubai“ teilen (Antonius 13.12.2026: „dass ich von Insta an die App schicken kann und dann in verschiedene Threads oder einfach
// so an einen neuen Chat“; Entwurf T1–T3 in /mnt/project-files/teilen-entwurf/, „passt“). Teilen-Erweiterung: Vorschau, Satz dazu,
// Schnellknöpfe, Ziel (neuer Chat, Chat, Projekt), dann über /z/chat-senden bzw. /z/projekt-senden an hubai.
// Die Erweiterung hat einen eigenen Schlüsselbund: Beim ersten Mal koppelt sie sich selbst über Tailscale als eigenes Gerät.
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
        Task { await modell.zieleLaden() }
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
    @Published private(set) var lesefehler: String?
    private var hochgeladen: [String: String] = [:]
    @Published var fehler: String?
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

    private func textErgaenzen(_ teil: String) {
        guard !teil.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text != teil else { return }
        if !text.isEmpty { text += "\n" }
        text += teil
    }

    private func inhaltPruefen() {
        guard offen == 0, lesefehler == nil else { return }
        if link == nil, let u = Self.ersterLink(text), TeilenPruefung.webLink(u) { link = u }
        if !TeilenPruefung.hatInhalt(link: link, text: text, bilder: bilder.count) {
            lesefehler = "Bitte einen Link, Text oder ein Bild teilen."
        }
    }

    func einlesen(_ items: [NSExtensionItem]) {
        for item in items {
            if let t = item.attributedContentText?.string { textErgaenzen(t) }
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
                    p.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { d, fehler in
                        let b = d.flatMap { UIImage(data: $0) }
                        let daten = b?.jpegData(compressionQuality: 0.85)
                        Task { @MainActor in
                            defer { self.offen -= 1; self.inhaltPruefen() }
                            guard fehler == nil, let jpg = daten, !jpg.isEmpty else {
                                self.lesefehler = "Ein Bild fehlt. Bitte die Bilder erneut teilen."
                                return
                            }
                            guard self.bilder.count < 10 else {
                                self.lesefehler = "Bitte höchstens zehn Bilder auf einmal teilen."
                                return
                            }
                            self.bilder.append((jpg, "Geteilt \(Self.stempel())-\(self.bilder.count + 1).jpg"))
                            if self.vorschau == nil { self.vorschau = b }
                        }
                    }
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { d, fehler in
                        let t = (d as? String) ?? (d as? Data).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        Task { @MainActor in
                            defer { self.offen -= 1; self.inhaltPruefen() }
                            guard fehler == nil, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                                self.lesefehler = "Der Text fehlt. Bitte erneut teilen."
                                return
                            }
                            self.textErgaenzen(t)
                        }
                    }
                } else {
                    offen -= 1
                    lesefehler = "Dieser Anhang lässt sich nicht teilen."
                }
            }
        }
        inhaltPruefen()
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
        if Verbindung.schluessel == nil { _ = await Verbindung.automatischKoppeln(name: "iPhone · Teilen") }
    }

    func zieleLaden() async {
        await verbinden()
        var neu = [ziele[0]]
        let uhr = DateFormatter(); uhr.dateFormat = "dd.MM. HH:mm"
        do {
            let c = try await anfrage("chats")
            let l = (c["gespraeche"] as? [[String: Any]] ?? []).compactMap { g -> TeilenZiel? in
                guard let id = g["id"] as? String else { return nil }
                let z = (g["zeit"] as? Double).map { uhr.string(from: Date(timeIntervalSince1970: $0 / 1000)) } ?? ""
                return TeilenZiel(id: "chat:\(id)", titel: g["titel"] as? String ?? "Chat", unter: "Chat · \(z)", symbol: "bubble.left")
            }
            alleChats = l
            neu += l.prefix(3)
        } catch { fehler = "Hubai nicht erreichbar. Einmal mit Tailscale an teilen, danach geht es überall." }
        if let p = try? await anfrage("projekte"), let l = p["projekte"] as? [[String: Any]] {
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
        ziele = neu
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

    func senden() async {
        guard !sendet, fertig == nil, offen == 0, lesefehler == nil else { return }
        guard TeilenPruefung.hatInhalt(link: link, text: text, bilder: bilder.count) else { return }
        let ziel = self.ziel
        sendet = true; fehler = nil
        defer { sendet = false }
        var abgeschickt = false
        do {
            await verbinden()
            let projekt = ziel.hasPrefix("projekt:")
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            var neu = false
            if (projekt && !bilder.isEmpty) || t.count > 4000 {
                let info = try await anfrage("einstellungen")
                neu = (info["einstellungen"] as? [String: Any])?["neues_aussehen"] as? Bool == true
            }
            var teile: [String] = ["[Geteilt aus \(quelle)]"]
            if let l = link { teile.append(l.absoluteString) }
            if !t.isEmpty, t != link?.absoluteString {
                guard neu || t.count <= 4000 else {
                    fehler = "Bitte den geteilten Text auf höchstens 4.000 Zeichen kürzen."
                    return
                }
                teile.append(t)
            }
            var auftrag: [String] = []
            if let s = schnell, let x = Self.schnellTexte.first(where: { $0.0 == s }) { auftrag.append(x.1) }
            let n = notiz.trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { auftrag.append(n) }
            if auftrag.isEmpty { auftrag.append("Schau dir das an und sag kurz, was es ist.") }
            let nachricht = teile.joined(separator: "\n") + "\n\n" + auftrag.joined(separator: " ")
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
            fehler = abgeschickt ? "Versand nicht bestätigt. Bitte vor erneutem Senden den Verlauf prüfen. " + error.localizedDescription : error.localizedDescription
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

    var body: some View {
        ZStack {
            RadialGradient(colors: [Color(red: 0.11, green: 0.09, blue: 0.25), Color(red: 0.04, green: 0.05, blue: 0.07)], center: .top, startRadius: 10, endRadius: 600).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button("Abbrechen") { m.abbrechen() }.foregroundColor(akzent)
                    Spacer()
                    Text("An Hubai").font(.headline).foregroundColor(.white)
                    Spacer()
                    Text("Abbrechen").opacity(0)
                }
                .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 10)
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
                            }
                            .buttonStyle(.plain)
                            if m.sucheOffen {
                                TextField("Suchen", text: $m.suche).foregroundColor(.white).padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06))).padding(.horizontal, 14).padding(.bottom, 8)
                                ForEach(m.gefiltert.prefix(30)) { z in
                                    Button { m.waehlen(z) } label: {
                                        HStack { Text(z.titel).foregroundColor(.white).lineLimit(1); Spacer(); Text(z.unter).font(.caption).foregroundColor(leise) }
                                            .padding(.horizontal, 14).padding(.vertical, 9)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .background(RoundedRectangle(cornerRadius: 14).fill(fl))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(rand))
                    }
                    .padding(.horizontal, 16).padding(.bottom, 100)
                }
            }
            .disabled(m.sendet)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let f = m.lesefehler ?? m.fehler {
                    Label(f, systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundColor(.orange)
                        .padding(.horizontal, 16).padding(.bottom, 86)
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
                if let b = m.vorschau { Image(uiImage: b).resizable().scaledToFill() }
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
                    Text(z.titel).foregroundColor(.white).lineLimit(1)
                    Text(z.unter).font(.caption).foregroundColor(leise).lineLimit(1)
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
                .padding(.top, 6)
            }
            .padding(24)
            .frame(width: 290)
            .background(RoundedRectangle(cornerRadius: 22).fill(Color(red: 0.11, green: 0.12, blue: 0.16)))
        }
        .transition(.opacity)
    }
}

/// Schnellknöpfe in Zeilen umbrechen
struct FlussZeile: View {
    let eintraege: [String]
    let an: String?
    let akzent: Color, fl: Color, rand: Color
    let tippen: (String) -> Void
    var body: some View {
        let zeilen = stride(from: 0, to: eintraege.count, by: 3).map { Array(eintraege[$0..<min($0 + 3, eintraege.count)]) }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(zeilen, id: \.self) { z in
                HStack(spacing: 8) {
                    ForEach(z, id: \.self) { e in
                        Button { tippen(e) } label: {
                            Text(e).font(.subheadline).foregroundColor(.white).padding(.horizontal, 12).padding(.vertical, 8)
                                .background(Capsule().fill(an == e ? akzent : fl)).overlay(Capsule().stroke(an == e ? akzent : rand))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
