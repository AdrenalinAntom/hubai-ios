import ImageIO
import UIKit
import UniformTypeIdentifiers

struct TeilenDatei {
    let ort: URL
    let name: String
    let bytes: Int64
}

struct TeilenPaket {
    var text = ""
    var link = ""
    var dateien: [TeilenDatei] = []
    var leer: Bool { text.isEmpty && link.isEmpty && dateien.isEmpty }
}

enum TeilenFehler: LocalizedError {
    case nichts, unlesbar, ordner, zuViele, zuGross(String)
    var errorDescription: String? {
        switch self {
        case .nichts: return "Damit kann Hubai noch nichts anfangen."
        case .unlesbar: return "Ein Teil ließ sich nicht lesen. Bitte teile es noch einmal."
        case .ordner: return "Ganze Ordner gehen nicht. Komprimiere den Ordner in der App „Dateien“ und teile die ZIP."
        case .zuViele: return "Bitte höchstens zehn Dateien auf einmal teilen."
        case .zuGross(let name): return "„\(name)“ ist zu groß. Höchstens 200 MB gehen auf einmal."
        }
    }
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

    static func jpeg(_ d: Data) -> Data? {
        autoreleasepool { () -> Data? in
            guard let jpg = lesen(d, punkte: 12_500_000)?.jpegData(compressionQuality: 0.85), !jpg.isEmpty else { return nil }
            return jpg
        }
    }
}

/// Holt alles Geteilte aus der anderen App in einen eigenen Ordner. Eins nach dem anderen: iOS beendet das Teilen,
/// sobald mehrere große Dateien gleichzeitig im Speicher liegen.
@MainActor
struct TeilenLeser {
    static let hoechstens: Int64 = 200_000_000   // wie /z/hochladen
    let ordner: URL
    private let zeit = TeilenLeser.stempel()

    init(ordner: URL) { self.ordner = ordner }

    func lesen(_ items: [NSExtensionItem]) async throws -> TeilenPaket {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        var paket = TeilenPaket(), worte = TeilenText()
        for item in items {
            if let t = item.attributedContentText?.string { worte.text(t) }
            for p in item.attachments ?? [] {
                try Task.checkCancellation()
                let art = TeilenArt.aus(p.registeredTypeIdentifiers, name: p.suggestedName) { typ, ober in
                    typ == ober || UTType(typ)?.conforms(to: UTType(ober) ?? .item) == true && UTType(ober) != nil
                }
                switch art {
                case .uebergehen: continue
                case .ordner: throw TeilenFehler.ordner
                case .unbekannt: throw TeilenFehler.nichts
                case .link:
                    let u = try await linkLesen(p)
                    if u.isFileURL { try await dateiDazu(&paket, p, typ: nil) }
                    else if TeilenPruefung.webLink(u) { worte.link(u) }
                    else { worte.text(u.absoluteString) } // etwa mailto: oder tel:
                case .text: worte.text(try await textLesen(p))
                case .bild(let typ): try await bildDazu(&paket, p, typ: typ)
                case .datei(let typ): try await dateiDazu(&paket, p, typ: typ)
                }
            }
        }
        let (text, link) = worte.fertig
        paket.link = link
        if text.utf16.count > TeilenText.imFeld {
            let ort = try platz(paket)
            try Data(text.utf8).write(to: ort)
            try dazu(&paket, ort, name: "Geteilter Text \(zeit).txt")
        } else { paket.text = text }
        guard !paket.leer else { throw TeilenFehler.nichts }
        return paket
    }

    private func platz(_ paket: TeilenPaket) throws -> URL {
        guard paket.dateien.count < 10 else { throw TeilenFehler.zuViele }
        return ordner.appendingPathComponent(String(paket.dateien.count))
    }
    private func dazu(_ paket: inout TeilenPaket, _ ort: URL, name: String) throws {
        let bytes = (try FileManager.default.attributesOfItem(atPath: ort.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard bytes > 0 else { throw TeilenFehler.unlesbar }
        guard bytes <= Self.hoechstens else { throw TeilenFehler.zuGross(name) }
        paket.dateien.append(TeilenDatei(ort: ort, name: name, bytes: bytes))
    }

    private func bildDazu(_ paket: inout TeilenPaket, _ p: NSItemProvider, typ: String) async throws {
        let ort = try platz(paket)
        guard await bildSchreiben(p, typ, ort) else { throw TeilenFehler.unlesbar }
        let ersatz = "Foto \(zeit)" + (paket.dateien.isEmpty ? "" : "-\(paket.dateien.count + 1)")
        // Die Endung der Vorlage zählt nicht mehr, es ist jetzt ein JPEG.
        let name = p.suggestedName.map { NSString(string: $0).deletingPathExtension }
        try dazu(&paket, ort, name: TeilenName.sauber(name, datei: "", endung: "jpg", ersatz: ersatz))
    }
    private func bildSchreiben(_ p: NSItemProvider, _ typ: String, _ ort: URL) async -> Bool {
        let ging: Bool = await withCheckedContinuation { weiter in
            p.loadDataRepresentation(forTypeIdentifier: typ) { d, _ in
                weiter.resume(returning: d.flatMap { TeilenFoto.jpeg($0) }.map { (try? $0.write(to: ort)) != nil } ?? false)
            }
        }
        if ging { return true }
        // Manche Apps geben nur ein fertiges Bild oder den Ort der Datei heraus.
        return await withCheckedContinuation { weiter in
            p.loadItem(forTypeIdentifier: typ, options: nil) { d, _ in
                let jpg = (d as? UIImage)?.jpegData(compressionQuality: 0.85) ?? (d as? URL).flatMap { try? Data(contentsOf: $0) }.flatMap { TeilenFoto.jpeg($0) }
                weiter.resume(returning: jpg.map { (try? $0.write(to: ort)) != nil } ?? false)
            }
        }
    }

    private func dateiDazu(_ paket: inout TeilenPaket, _ p: NSItemProvider, typ: String?) async throws {
        let ort = try platz(paket)
        var name: String?
        if let typ { name = try await kopieren(p, typ, ort) }
        if name == nil { name = try await kopierenVomOrt(p, ort) }
        guard let name else { throw TeilenFehler.unlesbar }
        let ersatz = "Geteilt \(zeit)" + (paket.dateien.isEmpty ? "" : "-\(paket.dateien.count + 1)")
        try dazu(&paket, ort, name: TeilenName.sauber(p.suggestedName, datei: name, endung: typ.flatMap { UTType($0)?.preferredFilenameExtension }, ersatz: ersatz))
    }
    /// iOS löscht seine Kopie, sobald der Rückruf endet. nil: So gibt die App sie nicht heraus.
    private func kopieren(_ p: NSItemProvider, _ typ: String, _ ort: URL) async throws -> String? {
        try await withCheckedThrowingContinuation { weiter in
            p.loadFileRepresentation(forTypeIdentifier: typ) { u, _ in
                guard let u else { return weiter.resume(returning: nil) }
                weiter.resume(with: Result { () throws -> String? in try Self.ablegen(u, ort); return u.lastPathComponent })
            }
        }
    }
    private func kopierenVomOrt(_ p: NSItemProvider, _ ort: URL) async throws -> String? {
        let typ = p.registeredTypeIdentifiers.contains(UTType.fileURL.identifier) ? UTType.fileURL.identifier : UTType.url.identifier
        return try await withCheckedThrowingContinuation { weiter in
            p.loadItem(forTypeIdentifier: typ, options: nil) { d, _ in
                guard let u = Self.url(d), u.isFileURL else { return weiter.resume(returning: nil) }
                weiter.resume(with: Result { () throws -> String? in try Self.ablegen(u, ort); return u.lastPathComponent })
            }
        }
    }
    private nonisolated static func ablegen(_ von: URL, _ nach: URL) throws {
        let zugriff = von.startAccessingSecurityScopedResource()
        defer { if zugriff { von.stopAccessingSecurityScopedResource() } }
        var istOrdner: ObjCBool = false
        if FileManager.default.fileExists(atPath: von.path, isDirectory: &istOrdner), istOrdner.boolValue { throw TeilenFehler.ordner }
        try? FileManager.default.removeItem(at: nach)
        var gesperrt: NSError?, beimKopieren: Error?
        // Lädt eine Datei aus iCloud zuerst ganz herunter
        NSFileCoordinator().coordinate(readingItemAt: von, options: .withoutChanges, error: &gesperrt) { u in
            do { try FileManager.default.copyItem(at: u, to: nach) } catch { beimKopieren = error }
        }
        if beimKopieren != nil || gesperrt != nil { throw TeilenFehler.unlesbar }
    }

    private func linkLesen(_ p: NSItemProvider) async throws -> URL {
        let u: URL? = await withCheckedContinuation { weiter in
            p.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { d, _ in weiter.resume(returning: Self.url(d)) }
        }
        guard let u else { throw TeilenFehler.unlesbar }
        return u
    }
    private func textLesen(_ p: NSItemProvider) async throws -> String {
        let t: String? = await withCheckedContinuation { weiter in
            p.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { d, _ in
                weiter.resume(returning: (d as? String) ?? (d as? NSAttributedString)?.string ?? (d as? Data).flatMap { String(data: $0, encoding: .utf8) })
            }
        }
        guard let t else { throw TeilenFehler.unlesbar }
        return t
    }
    private nonisolated static func url(_ d: NSSecureCoding?) -> URL? {
        if let u = d as? URL { return u }
        if let n = d as? NSURL { return n as URL }
        if let roh = d as? Data { return URL(dataRepresentation: roh, relativeTo: nil) }
        return (d as? String).flatMap { URL(string: $0) }
    }

    private static func stempel() -> String { let f = DateFormatter(); f.locale = Locale(identifier: "de_DE"); f.dateFormat = "yyyy-MM-dd HH-mm-ss"; return f.string(from: Date()) }
}
