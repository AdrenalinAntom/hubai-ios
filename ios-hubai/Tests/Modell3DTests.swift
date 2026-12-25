import Foundation

// Auf Linux fehlt Compression. Die Testdateien hier sind darum ungepackt.
let COMPRESSION_ZLIB = 0
func compression_decode_buffer(_ z: UnsafeMutablePointer<UInt8>, _ zn: Int, _ q: UnsafePointer<UInt8>, _ qn: Int, _ x: UnsafeMutableRawPointer?, _ a: Int) -> Int { 0 }

func pruefe(_ ok: Bool, _ was: String) {
    print(ok ? "ok" : "FEHLER", was)
    if !ok { fehler += 1 }
}
var fehler = 0

func le(_ n: Int, _ bytes: Int) -> [UInt8] { (0..<bytes).map { $0 < 8 ? UInt8(truncatingIfNeeded: n >> (8 * $0)) : 0 } }
/// gross: im Format für riesige Dateien (ZIP64), so schreibt es lib3mf immer
func zip(_ dateien: [(String, String)], gross: Bool = false) -> Data {
    var aus: [UInt8] = [], buch: [UInt8] = []
    for (name, text) in dateien {
        let n = Array(name.utf8), t = Array(text.utf8), ab = aus.count
        let kern: [UInt8] = le(0, 12) + le(t.count, 4) + le(t.count, 4) + le(n.count, 2)
        aus += le(0x04034b50, 4) + le(20, 2) + kern
        aus += le(0, 2) + n + t
        if gross {
            buch += le(0x02014b50, 4) + le(45, 2) + le(45, 2) + le(0, 12) + le(0xffffffff, 4) + le(0xffffffff, 4) + le(n.count, 2)
            buch += le(28, 2) + le(0, 10) + le(0xffffffff, 4) + n + le(1, 2) + le(24, 2)
            buch += le(t.count, 8) + le(t.count, 8) + le(ab, 8)
        } else {
            buch += le(0x02014b50, 4) + le(20, 2) + le(20, 2) + kern
            buch += le(0, 12) + le(ab, 4) + n
        }
    }
    let ab = aus.count
    if gross {
        aus += buch
        let kopf = aus.count
        aus += le(0x06064b50, 4) + le(44, 8) + le(45, 2) + le(45, 2) + le(0, 8)
        aus += le(dateien.count, 8) + le(dateien.count, 8) + le(buch.count, 8) + le(ab, 8)
        aus += le(0x07064b50, 4) + le(0, 4) + le(kopf, 8) + le(1, 4)
        aus += le(0x06054b50, 4) + le(0, 4) + le(0xffff, 2) + le(0xffff, 2) + le(0xffffffff, 4) + le(0xffffffff, 4) + le(0, 2)
        return Data(aus)
    }
    aus += buch + le(0x06054b50, 4) + le(0, 4)
    aus += le(dateien.count, 2) + le(dateien.count, 2) + le(buch.count, 4) + le(ab, 4) + le(0, 2)
    return Data(aus)
}

let ecken: [[Float]] = [[0, 0, 0], [10, 0, 0], [0, 20, 0], [0, 0, 30]]
let flaechen = [[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]]
let punkte = ecken.map { "<vertex x=\"\($0[0])\" y='\($0[1])' z=\"\($0[2])\"/>" }.joined()
let dreiecke = flaechen.map { "<triangle v1=\"\($0[0])\" v2=\"\($0[1])\" v3=\"\($0[2])\" />" }.joined(separator: "\n")
let netz = "<mesh><vertices>\(punkte)</vertices><triangles>\(dreiecke)</triangles></mesh>"
func modell(_ t: String) -> String { "<?xml version=\"1.0\"?><!-- <object id=\"9\"> --><model xmlns:p=\"x\">" + t + "</model>" }
func gleich(_ a: SIMD3<Float>?, _ b: SIMD3<Float>) -> Bool { a.map { d in (0..<3).allSatisfy { abs(d[$0] - b[$0]) < 0.001 } } ?? false }

@main struct Lauf {
    static func main() {
        let einfach = Modell3D(zip([("3D/3dmodel.model", modell("<resources><object id=\"1\">" + netz + "</object></resources><build><item objectid=\"1\"/></build>"))]), endung: "3MF")
        pruefe(einfach?.ecken == 12 && gleich(einfach?.masse, SIMD3(10, 30, 20)), "3MF: Höhe zeigt nach oben")
        let riesig = zip([("3D/3dmodel.model", modell("<resources><object id=\"1\">" + netz + "</object></resources><build><item objectid=\"1\"/></build>"))], gross: true)
        pruefe(Modell3D(riesig, endung: "3mf")?.werte == einfach?.werte, "ZIP64 wie von lib3mf")
        for i in stride(from: riesig.count - 220, to: riesig.count, by: 1) {
            var d = riesig
            d[i] = 0xff
            _ = Modell3D(d, endung: "3mf")   // darf nicht abstürzen
            _ = Modell3D(d.prefix(i), endung: "3mf")
        }
        let zwei = Modell3D(zip([("3D/3dmodel.model", modell("<resources><object id=\"1\">" + netz + "</object></resources><build><item objectid=\"1\"/><item objectid=\"1\" transform=\"0 1 0 -1 0 0 0 0 1 100 0 0\"/></build>"))]), endung: "3mf")
        pruefe(zwei?.ecken == 24 && gleich(zwei?.masse, SIMD3(100, 30, 20)), "Teile stehen gedreht und verschoben auf der Platte")
        let verteilt = Modell3D(zip([
            ("3D/3dmodel.model", modell("<resources><object id=\"8\"><components><component p:path=\"/3D/Objects/a.model\" objectid=\"1\"/><component p:path=\"/3D/Objects/a.model\" objectid=\"2\"/></components></object></resources><build><item objectid=\"8\" transform=\"2 0 0 0 2 0 0 0 2 0 0 0\"/></build>")),
            ("3D/Objects/a.model", modell("<resources><object id=\"1\">" + netz + "</object><object id=\"2\" type=\"other\">" + netz + "</object></resources><build/>"))]), endung: "3mf")
        pruefe(verteilt?.ecken == 12 && gleich(verteilt?.masse, SIMD3(20, 60, 40)), "Teile aus eigenen Dateien, ohne Hilfskörper")
        pruefe(Modell3D(zip([("3D/3dmodel.model", modell("<resources><object id=\"1\"><components><component objectid=\"1\"/></components></object></resources><build><item objectid=\"1\"/></build>"))]), endung: "3mf") == nil, "Verweis auf sich selbst endet")

        var stl = [UInt8](repeating: 0, count: 80) + le(4, 4)
        for f in flaechen {
            stl += [UInt8](repeating: 0, count: 12)
            for i in f { for z in ecken[i] { stl += le(Int(z.bitPattern), 4) } }
            stl += [0, 0]
        }
        let fest = Modell3D(Data(stl), endung: "stl")
        pruefe(fest?.werte == einfach?.werte, "STL ergibt dasselbe wie 3MF")
        var text = "solid a\n"
        for f in flaechen {
            text += "facet normal 0 0 0\nouter loop\n"
            for i in f { text += "vertex \(ecken[i][0]) \(ecken[i][1]) \(ecken[i][2])\n" }
            text += "endloop\nendfacet\n"
        }
        pruefe(Modell3D(Data(text.utf8), endung: "stl")?.werte == einfach?.werte, "STL als Text auch")

        for (daten, endung) in [(Data(), "3mf"), (Data(), "stl"), (Data(stl.prefix(200)), "stl"), (Data("PK kaputt".utf8), "3mf"), (Data("solid".utf8), "stl"), (zip([("a.txt", "x")]), "3mf"), (zip([("3D/3dmodel.model", "<model><object id=\"1")]), "3mf")] {
            pruefe(Modell3D(daten, endung: endung) == nil, "Kaputte Datei stürzt nicht ab (\(endung), \(daten.count))")
        }
        if let m = einfach {
            let r = SIMD3<Float>(-0.48, 0.6, 0.64), weit = m.abstand(r, winkel: .pi / 6)
            let halb = (m.masse * m.masse).sum().squareRoot() / 2
            pruefe(weit > halb && weit < halb / sin(.pi / 12) + 0.001, "Kamera steht so, dass alles ins Bild passt")
        }
        exit(fehler == 0 ? 0 : 1)
    }
}
