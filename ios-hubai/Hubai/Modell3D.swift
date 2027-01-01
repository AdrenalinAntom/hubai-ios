// 3D-Druckdateien lesen: 3MF und STL. iOS zeigt beide nicht von selbst.
// Hier steht nur das Lesen, gezeichnet wird in ModellAnsicht.swift.
import Compression
import Foundation

struct Modell3D {
    typealias Punkt = SIMD3<Float>
    /// Je Ecke sechs Zahlen: Ort und Richtung ihrer Fläche. Y zeigt nach oben, die Mitte liegt im Nullpunkt.
    let werte: [Float]
    let masse: Punkt
    var ecken: Int { werte.count / 6 }

    static let endungen: Set<String> = ["3mf", "stl"]
    /// Diese macht hubai vorher zu STL.
    static let vonHubai: Set<String> = ["obj", "glb", "gltf", "ply", "step", "stp", "iges", "igs"]
    /// Mehr Dreiecke würden den Speicher des iPhones sprengen.
    static let hoechstens = 1_000_000

    init?(_ daten: Data, endung: String) {
        let b = [UInt8](daten)
        guard let punkte = endung.lowercased() == "3mf" ? DreiMF(b)?.punkte() : Self.stl(b) else { return nil }
        var von = Punkt(repeating: .infinity), bis = Punkt(repeating: -.infinity)
        var w: [Float] = []
        w.reserveCapacity(punkte.count * 6)
        for i in stride(from: 0, to: punkte.count - 2, by: 3) {
            // Beim Drucken zeigt Z nach oben, beim Zeichnen Y.
            let d = [punkte[i], punkte[i + 1], punkte[i + 2]].map { Punkt($0.x, $0.z, -$0.y) }
            let r = Self.kreuz(d[1] - d[0], d[2] - d[0]), laenge = (r * r).sum().squareRoot()
            guard laenge.isFinite, laenge > 0 else { continue }   // ohne Fläche oder mit kaputter Zahl
            for p in d {
                von = pointwiseMin(von, p)
                bis = pointwiseMax(bis, p)
                w += [p.x, p.y, p.z, r.x / laenge, r.y / laenge, r.z / laenge]
            }
        }
        guard !w.isEmpty else { return nil }
        let mitte = (von + bis) / 2
        for i in stride(from: 0, to: w.count, by: 6) {
            w[i] -= mitte.x
            w[i + 1] -= mitte.y
            w[i + 2] -= mitte.z
        }
        werte = w
        masse = bis - von
    }

    static func kreuz(_ a: Punkt, _ b: Punkt) -> Punkt {
        Punkt(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }

    /// So weit muss die Kamera weg, damit alles ins Quadrat passt. richtung: vom Modell zur Kamera, Länge 1. winkel: ganzer Blickwinkel.
    func abstand(_ richtung: Punkt, winkel: Float) -> Float {
        let quer = Self.kreuz(Punkt(0, 1, 0), richtung), rechts = quer / (quer * quer).sum().squareRoot()
        let hoch = Self.kreuz(richtung, rechts), t = tan(winkel / 2)
        var weit: Float = 0
        for i in 0..<8 {
            let e = masse / 2 * Punkt(i & 1 == 0 ? 1 : -1, i & 2 == 0 ? 1 : -1, i & 4 == 0 ? 1 : -1)
            weit = max(weit, (e * richtung).sum() + max(abs((e * rechts).sum()), abs((e * hoch).sum())) / t)
        }
        return weit
    }

    // MARK: STL

    private static func stl(_ b: [UInt8]) -> [Punkt]? {
        let alsText = b.starts(with: Array("solid".utf8))
        if b.count >= 84 {
            let n = b.zahl32(80), ende = 84 + 50 * n
            if b.count == ende || (!alsText && b.count > ende) {
                guard n <= hoechstens else { return nil }
                func wert(_ i: Int) -> Float { Float(bitPattern: UInt32(b.zahl32(i))) }
                return (0..<3 * n).map { k in
                    let i = 84 + 50 * (k / 3) + 12 * (k % 3 + 1)
                    return Punkt(wert(i), wert(i + 4), wert(i + 8))
                }
            }
        }
        guard alsText else { return nil }
        var punkte: [Punkt] = [], offen: [Float]?
        var i = 0
        while true {
            while i < b.count, b[i] <= 32 { i += 1 }
            let von = i
            while i < b.count, b[i] > 32 { i += 1 }
            guard von < i else { break }
            let wort = b[von..<i]
            if var zahlen = offen {
                zahlen.append(Float(String(decoding: wort, as: UTF8.self)) ?? .nan)
                offen = zahlen.count == 3 ? nil : zahlen
                if zahlen.count == 3 { punkte.append(Punkt(zahlen[0], zahlen[1], zahlen[2])) }
                guard punkte.count <= 3 * hoechstens else { return nil }
            } else if wort.elementsEqual("vertex".utf8) { offen = [] }
        }
        return punkte
    }
}

extension Array where Element == UInt8 {
    /// Kleinstes Byte zuerst, wie in Zip und STL
    func zahl16(_ i: Int) -> Int { Int(self[i]) | Int(self[i + 1]) << 8 }
    func zahl32(_ i: Int) -> Int { zahl16(i) | zahl16(i + 2) << 16 }
    /// Acht Byte. So große Dateien gibt es hier nicht, darüber bleibt es beim größten Wert aus vier.
    func zahl64(_ i: Int) -> Int { zahl32(i + 4) == 0 ? zahl32(i) : 0xffff_ffff }
}

/// 3MF: ein Zip mit XML darin. Große Programme legen die Teile in eigene Dateien und verweisen darauf.
private final class DreiMF {
    private let zip: Zip
    private var dateien: [String: DreiMFDatei] = [:]
    private var anzahl = 0

    init?(_ b: [UInt8]) {
        guard let z = Zip(b) else { return nil }
        zip = z
    }

    func punkte() -> [Modell3D.Punkt]? {
        let namen = zip.namen.filter { $0.hasSuffix(".model") }
        guard let haupt = namen.contains("3d/3dmodel.model") ? "3d/3dmodel.model" : namen.min(by: { ($0.count, $0) < ($1.count, $1) }),
              let bau = datei(haupt)?.bau else { return nil }
        var alle: [Modell3D.Punkt] = []
        for v in bau {
            guard let p = punkte(v, in: haupt, tiefe: 0) else { return nil }
            alle += p
        }
        return alle
    }

    private func punkte(_ v: DreiMFDatei.Verweis, in heimat: String, tiefe: Int) -> [Modell3D.Punkt]? {
        let ort = v.pfad.map(Zip.schluessel) ?? heimat
        guard tiefe < 10, let k = datei(ort)?.koerper[v.id] else { return nil }
        guard k.zaehlt else { return [] }
        anzahl += k.flaechen.count / 3
        guard anzahl <= Modell3D.hoechstens else { return nil }
        var alle = k.flaechen.map { k.ecken.indices.contains($0) ? k.ecken[$0] : Modell3D.Punkt(repeating: .nan) }
        for t in k.teile {
            guard let p = punkte(t, in: ort, tiefe: tiefe + 1) else { return nil }
            alle += p
        }
        guard let m = v.lage else { return alle }
        return alle.map { p in
            Modell3D.Punkt(p.x * m[0] + p.y * m[3] + p.z * m[6] + m[9],
                           p.x * m[1] + p.y * m[4] + p.z * m[7] + m[10],
                           p.x * m[2] + p.y * m[5] + p.z * m[8] + m[11])
        }
    }

    private func datei(_ name: String) -> DreiMFDatei? {
        if let d = dateien[name] { return d }
        guard let b = zip.daten(name), let d = DreiMFDatei(b) else { return nil }
        dateien[name] = d
        return d
    }
}

/// Eigener kleiner Leser: XMLParser brach im Test bei 300.000 Dreiecken ab. Gebraucht werden nur wenige Zeilenarten ohne Text dazwischen.
private struct DreiMFDatei {
    struct Verweis {
        let id: String
        let pfad: String?
        let lage: [Float]?     // zwölf Zahlen: drei Achsen, dann die Verschiebung
    }
    struct Koerper {
        var zaehlt = true      // Hilfskörper der Druckprogramme werden nicht gedruckt
        var ecken: [Modell3D.Punkt] = []
        var flaechen: [Int] = []
        var teile: [Verweis] = []
    }
    private(set) var koerper: [String: Koerper] = [:]
    private(set) var bau: [Verweis] = []

    init?(_ b: [UInt8]) {
        var id: String?, offen = Koerper()
        var i = 0
        func text(_ von: Int, _ bis: Int) -> String { String(decoding: b[von..<bis], as: UTF8.self) }
        func bis(_ von: Int, _ ende: (UInt8) -> Bool) -> Int {
            var j = von
            while j < b.count, !ende(b[j]) { j += 1 }
            return j
        }
        while true {
            i = bis(i) { $0 == UInt8(ascii: "<") } + 1
            guard i < b.count else { break }
            if b[i...].starts(with: Array("!--".utf8)) {
                i += 3
                while i + 2 < b.count, !(b[i] == UInt8(ascii: "-") && b[i + 1] == UInt8(ascii: "-") && b[i + 2] == UInt8(ascii: ">")) { i += 1 }
                continue
            }
            if b[i] == UInt8(ascii: "!") || b[i] == UInt8(ascii: "?") { continue }
            let zu = b[i] == UInt8(ascii: "/")
            var j = bis(i + 1) { $0 <= 32 || $0 == UInt8(ascii: ">") || $0 == UInt8(ascii: "/") }
            let name = text(zu ? i + 1 : i, j).split(separator: ":").last.map(String.init) ?? ""
            if zu {
                if name == "object", let nr = id { koerper[nr] = offen; id = nil }
                i = j
                continue
            }
            var a: [String: String] = [:]
            while true {
                j = bis(j) { $0 > 32 }
                guard j < b.count else { return nil }
                if b[j] == UInt8(ascii: ">") { break }
                if b[j] == UInt8(ascii: "/") { j += 1; continue }
                let gleich = bis(j) { $0 == UInt8(ascii: "=") }, auf = bis(gleich) { $0 == 34 || $0 == 39 }
                guard auf < b.count else { return nil }
                let ende = bis(auf + 1) { $0 == b[auf] }
                guard ende < b.count else { return nil }
                a[text(j, bis(j) { $0 <= 32 || $0 == UInt8(ascii: "=") })] = text(auf + 1, ende)
                j = ende + 1
            }
            i = j
            func zahl(_ n: String) -> Float { a[n].flatMap { Float($0) } ?? .nan }
            func ecke(_ n: String) -> Int { a[n].flatMap { Int($0) } ?? -1 }
            var verweis: Verweis {
                let lage = (a["transform"] ?? "").split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
                return Verweis(id: a["objectid"] ?? "", pfad: a.first { $0.key.hasSuffix(":path") }?.value, lage: lage.count == 12 ? lage : nil)
            }
            switch name {
            case "object":
                id = a["id"]
                offen = Koerper(zaehlt: a["type"] != "other")
            case "vertex" where id != nil: offen.ecken.append(Modell3D.Punkt(zahl("x"), zahl("y"), zahl("z")))
            case "triangle" where id != nil:
                offen.flaechen += [ecke("v1"), ecke("v2"), ecke("v3")]
                guard offen.flaechen.count <= 3 * Modell3D.hoechstens else { return nil }
            case "component" where id != nil: offen.teile.append(verweis)
            case "item": bau.append(verweis)
            default: break
            }
        }
    }
}

/// Nur so viel Zip, wie eine 3MF-Datei braucht
private struct Zip {
    private struct Eintrag { let gepackt: Bool, klein: Int, gross: Int, ab: Int }
    private let b: [UInt8]
    private var eintraege: [String: Eintrag] = [:]
    var namen: [String] { Array(eintraege.keys) }
    static func schluessel(_ pfad: String) -> String { String(pfad.drop { $0 == "/" }).lowercased() }

    init?(_ b: [UInt8]) {
        self.b = b
        // Das Verzeichnis steht hinten, danach folgt höchstens noch ein Kommentar.
        guard b.count >= 22, let ende = stride(from: b.count - 22, through: max(0, b.count - 22 - 0xffff), by: -1).first(where: { b.zahl32($0) == 0x06054b50 }) else { return nil }
        var i = b.zahl32(ende + 16), anzahl = b.zahl16(ende + 10)
        // Manche Programme schreiben auch kleine Dateien im Format für riesige (ZIP64). Die echten Zahlen stehen dann daneben.
        if ende >= 20, b.zahl32(ende - 20) == 0x07064b50 {
            let kopf = b.zahl64(ende - 12)
            guard kopf + 56 <= b.count, b.zahl32(kopf) == 0x06064b50 else { return nil }
            anzahl = b.zahl64(kopf + 32)
            i = b.zahl64(kopf + 48)
        }
        for _ in 0..<anzahl {
            guard i + 46 <= b.count, b.zahl32(i) == 0x02014b50 else { return nil }
            let name = i + 46 + b.zahl16(i + 28), zusatz = name + b.zahl16(i + 30), art = b.zahl16(i + 10)
            guard zusatz <= b.count else { return nil }
            var zahlen = [24, 20, 42].map { b.zahl32(i + $0) }   // ausgepackt, gepackt, Stelle
            var k = name
            while k + 4 <= zusatz {
                let bis = min(zusatz, k + 4 + b.zahl16(k + 2))
                if b.zahl16(k) == 1 {
                    var z = k + 4
                    for n in 0..<3 where zahlen[n] == 0xffff_ffff && z + 8 <= bis {
                        zahlen[n] = b.zahl64(z)
                        z += 8
                    }
                }
                k = bis
            }
            if art == 0 || art == 8 {
                eintraege[Self.schluessel(String(decoding: b[(i + 46)..<name], as: UTF8.self))] =
                    Eintrag(gepackt: art == 8, klein: zahlen[1], gross: zahlen[0], ab: zahlen[2])
            }
            i = zusatz + b.zahl16(i + 32)
        }
    }

    func daten(_ name: String) -> [UInt8]? {
        guard let e = eintraege[name], e.ab + 30 <= b.count, e.klein > 0, (1...200_000_000).contains(e.gross) else { return nil }
        let von = e.ab + 30 + b.zahl16(e.ab + 26) + b.zahl16(e.ab + 28)
        guard von + e.klein <= b.count else { return nil }
        let roh = b[von..<(von + e.klein)]
        guard e.gepackt else { return Array(roh) }
        var aus = [UInt8](repeating: 0, count: e.gross)
        let n = roh.withUnsafeBufferPointer { q in
            aus.withUnsafeMutableBufferPointer { compression_decode_buffer($0.baseAddress!, e.gross, q.baseAddress!, e.klein, nil, COMPRESSION_ZLIB) }
        }
        return n == e.gross ? aus : nil
    }
}
