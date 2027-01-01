// 3D-Druckdateien zeigen (Antonius 25.12.: „eine kleine Vorschau vom 3d Druck, bei dem Datei Icon, und bei rauf drücken
// das Modell in groß, dass man es direkt drehen kann und zoomen kann“). Gelesen wird in Modell3D.swift.
import Metal
import SceneKit
import SwiftUI
import UIKit

extension Modell3D {
    /// Das Modell in einer ruhigen Farbe, die Kamera schräg von vorn oben. grund nil: durchsichtig.
    func szene(grund: UIColor? = nil) -> (szene: SCNScene, kamera: SCNNode) {
        let daten = werte.withUnsafeBufferPointer { Data(buffer: $0) }
        func quelle(_ art: SCNGeometrySource.Semantic, ab: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: daten, semantic: art, vectorCount: ecken, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: ab, dataStride: 24)
        }
        let form = SCNGeometry(sources: [quelle(.vertex, ab: 0), quelle(.normal, ab: 12)],
                               elements: [SCNGeometryElement(indices: Array(0..<UInt32(ecken)), primitiveType: .triangles)])
        let stoff = SCNMaterial()
        stoff.lightingModel = .lambert
        stoff.diffuse.contents = UIColor(red: 0.5, green: 0.64, blue: 0.82, alpha: 1)
        stoff.isDoubleSided = true
        form.materials = [stoff]

        let kamera = SCNNode(), linse = SCNCamera(), winkel: Float = 30
        linse.fieldOfView = CGFloat(winkel)
        linse.projectionDirection = .horizontal     // hochkant ist die Breite knapp
        linse.automaticallyAdjustsZRange = true
        kamera.camera = linse
        let richtung = Punkt(-0.48, 0.6, 0.64)
        kamera.simdPosition = richtung * abstand(richtung, winkel: winkel * .pi / 180) * 1.08
        kamera.simdLook(at: Punkt(0, 0, 0))

        let s = SCNScene()
        if let grund { s.background.contents = grund }
        s.rootNode.addChildNode(SCNNode(geometry: form))
        s.rootNode.addChildNode(kamera)
        // Festes Licht von vorn oben: Oben, vorn und seitlich sind verschieden hell, so erkennt man die Form sofort.
        func licht(_ art: SCNLight.LightType, _ staerke: CGFloat, von: Punkt = Punkt(0, 1, 0.01)) {
            let n = SCNNode(), l = SCNLight()
            l.type = art
            l.intensity = staerke
            n.light = l
            n.simdPosition = von
            n.simdLook(at: Punkt(0, 0, 0))
            s.rootNode.addChildNode(n)
        }
        licht(.ambient, 220)
        licht(.directional, 800, von: Punkt(-0.25, 0.85, 0.46))
        licht(.directional, 260, von: Punkt(0.9, 0.15, 0.4))
        licht(.directional, 200, von: Punkt(-0.3, -0.9, -0.3))
        return (s, kamera)
    }
}

/// Kleines Bild des Modells für die Dateikarte
enum ModellBild {
    private final class Eintrag {
        let bild: UIImage, bytes: Int
        init(_ bild: UIImage, _ bytes: Int) { self.bild = bild; self.bytes = bytes }
    }
    private static let fertig: NSCache<NSString, Eintrag> = {
        let c = NSCache<NSString, Eintrag>()
        c.countLimit = 60
        return c
    }()
    private static let zeichner = Zeichner()
    private static func schluessel(_ u: URL, _ hell: Bool) -> NSString { (u.absoluteString + (hell ? "|hell" : "|dunkel")) as NSString }
    static func sofort(_ u: URL, hell: Bool) -> UIImage? { fertig.object(forKey: schluessel(u, hell))?.bild }

    /// Große Dateien und alles im Datensparmodus lädt erst das Antippen.
    @MainActor static func holen(_ u: URL, hell: Bool) async -> UIImage? {
        guard Modell3D.endungen.contains(u.pathExtension.lowercased()) else { return nil }
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        r.setValue("1", forHTTPHeaderField: "x-zentrale")
        r.allowsConstrainedNetworkAccess = false
        r.httpMethod = "HEAD"
        guard let kopf = try? await URLSession.shared.data(for: r).1 as? HTTPURLResponse, kopf.statusCode == 200,
              let bytes = Int(kopf.value(forHTTPHeaderField: "Content-Length") ?? ""), bytes <= 12_000_000 else { return nil }
        // Dieselbe Datei kann inzwischen eine neue Fassung haben.
        if let da = fertig.object(forKey: schluessel(u, hell)), da.bytes == bytes { return da.bild }
        r.httpMethod = "GET"
        guard let (d, antwort) = try? await URLSession.shared.data(for: r), (antwort as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        // Im Hintergrund darf eine App nichts zeichnen, das Bild bliebe leer.
        func vorne() -> Bool { UIApplication.shared.applicationState != .background }
        guard vorne(), let bild = await zeichner.bild(d, endung: u.pathExtension, hell: hell), vorne() else { return nil }
        fertig.setObject(Eintrag(bild, bytes), forKey: schluessel(u, hell))
        return bild
    }

    /// Eins nach dem anderen: Mehrere große Modelle zugleich brauchten zu viel Speicher.
    private actor Zeichner {
        func bild(_ d: Data, endung: String, hell: Bool) -> UIImage? {
            guard !Task.isCancelled, let g = MTLCreateSystemDefaultDevice(), let m = Modell3D(d, endung: endung) else { return nil }
            let (szene, kamera) = m.szene(grund: hell ? UIColor(red: 0.92, green: 0.935, blue: 0.955, alpha: 1) : UIColor(red: 0.17, green: 0.19, blue: 0.22, alpha: 1))
            let r = SCNRenderer(device: g, options: nil)
            r.scene = szene
            r.pointOfView = kamera
            return r.snapshot(atTime: 0, with: CGSize(width: 216, height: 216), antialiasingMode: .multisampling4X)
        }
    }
}

struct ModellVorschau: View {
    let url: URL
    let symbol: (String, Color)
    @Environment(\.colorScheme) private var schema
    @State private var bild: UIImage?
    @State private var versuch = 0

    var body: some View {
        let hell = schema == .light
        ZStack {
            symbol.1.opacity(0.16)
            if let b = bild ?? ModellBild.sofort(url, hell: hell) {
                Image(uiImage: b).resizable().scaledToFill().transition(.opacity)
            } else {
                Image(systemName: symbol.0).font(.system(size: 24, weight: .semibold)).foregroundColor(symbol.1)
            }
        }
        .frame(width: 68, height: 68)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if bild == nil { versuch += 1 }   // beim Laden die App gewechselt
        }
        .task(id: "\(hell) \(versuch)") {
            guard let b = await ModellBild.holen(url, hell: hell), !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { bild = b }
        }
    }
}

/// Das Modell groß: ein Finger dreht, zwei zoomen und verschieben, zweimal tippen setzt zurück.
struct ModellAnsicht<Sonst: View>: View {
    let datei: URL
    @ViewBuilder let sonst: () -> Sonst
    @State private var modell: (szene: SCNScene, kamera: SCNNode)?
    @State private var unlesbar = false

    var body: some View {
        Group {
            if let modell { Buehne(szene: modell.szene, kamera: modell.kamera) }
            else if unlesbar { sonst() }
            else { ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task {
            guard modell == nil else { return }
            let datei = self.datei
            let m = await Task.detached(priority: .userInitiated) {
                (try? Data(contentsOf: datei)).flatMap { Modell3D($0, endung: datei.pathExtension) }?.szene()
            }.value
            modell = m
            unlesbar = m == nil
        }
    }

    private struct Buehne: UIViewRepresentable {
        let szene: SCNScene
        let kamera: SCNNode
        func makeUIView(context: Context) -> SCNView {
            let v = SCNView()
            v.scene = szene
            v.pointOfView = kamera
            v.backgroundColor = .clear
            v.antialiasingMode = .multisampling4X
            v.allowsCameraControl = true
            v.defaultCameraController.interactionMode = .orbitTurntable
            v.isAccessibilityElement = true
            v.accessibilityLabel = "3D-Modell"
            v.accessibilityHint = "Mit einem Finger drehen, mit zwei Fingern zoomen"
            v.accessibilityTraits = .allowsDirectInteraction   // sonst blättert ein Finger mit VoiceOver nur weiter
            return v
        }
        func updateUIView(_ v: SCNView, context: Context) {}
    }
}
