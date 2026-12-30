// Die bewegte Hubai-Blase (Antonius 24.12.: „soll sich bewegen und animiert sein, so als würde sie sich drehen“).
// Dieselbe Zeichnung wie im Web (homeserver/hausmeister/neu-kugel.mjs): Farben, Lichtbänder und Glas, hier in Metal.
// Ohne Metal, bei „Bewegung reduzieren“, bei wenigBewegung und im Hintergrund steht das feste Bild „HubaiKugel“ da.
import UIKit
import SwiftUI
import Metal
import QuartzCore

enum KugelZustand { case ruhe, hoert, denkt, spricht, stumm }

// MARK: - Zeichnen

/// Übersetzt die Zeichnung, sobald die erste Kugel sich bewegen soll. Klappt das nicht, bleibt überall das feste Bild.
final class KugelMaler {
    static let geteilt = KugelMaler()
    static let fertig = Notification.Name("hubai.kugel.fertig")
    let geraet: MTLDevice? = MTLCreateSystemDefaultDevice()
    private var schlange: MTLCommandQueue?
    private var ablauf: MTLRenderPipelineState?
    private var versuche = 0
    private var uebersetzt = false

    private init() {}

    /// Nur vom Hauptthread und nie im Hintergrund fragen. Nach einem Fehlschlag gibt die nächste Frage einen neuen Versuch, höchstens drei.
    var bereit: Bool {
        if ablauf != nil { return true }
        vorbereiten()
        return false
    }

    private func vorbereiten() {
        guard !uebersetzt, versuche < 3, let geraet = geraet else { return }
        if schlange == nil { schlange = geraet.makeCommandQueue() }
        guard schlange != nil else { return }
        uebersetzt = true
        versuche += 1
        geraet.makeLibrary(source: KugelMaler.zeichnung, options: nil) { [weak self] (sammlung: MTLLibrary?, _: Error?) in
            var neu: MTLRenderPipelineState?
            if let ecke = sammlung?.makeFunction(name: "kugelEcke"), let farbe = sammlung?.makeFunction(name: "kugelFarbe") {
                let plan = MTLRenderPipelineDescriptor()
                plan.vertexFunction = ecke
                plan.fragmentFunction = farbe
                plan.colorAttachments[0].pixelFormat = .bgra8Unorm
                neu = try? geraet.makeRenderPipelineState(descriptor: plan)
            }
            DispatchQueue.main.async {
                self?.uebersetzt = false
                guard let neu = neu else { return }
                self?.ablauf = neu
                NotificationCenter.default.post(name: KugelMaler.fertig, object: nil)
            }
        }
    }

    /// werte: Mitte x, y, Radius, Zeit · Drehung, Neigung, Rollen, Feinheit · Kraft · drei Spalten der freien Drehung
    /// gezeichnet: kommt auf dem Hauptthread, sobald das Bild wirklich fertig ist.
    func malen(_ flaeche: CAMetalLayer, werte: [SIMD4<Float>], gezeichnet: (() -> Void)?) -> Bool {
        guard let ablauf = ablauf, let schlange = schlange,
              let blatt = flaeche.nextDrawable(), let befehl = schlange.makeCommandBuffer() else { return false }
        let gang = MTLRenderPassDescriptor()
        gang.colorAttachments[0].texture = blatt.texture
        gang.colorAttachments[0].loadAction = .clear
        gang.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        gang.colorAttachments[0].storeAction = .store
        guard let stift = befehl.makeRenderCommandEncoder(descriptor: gang) else { return false }
        stift.setRenderPipelineState(ablauf)
        stift.setFragmentBytes(werte, length: MemoryLayout<SIMD4<Float>>.stride * werte.count, index: 0)
        stift.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        stift.endEncoding()
        if let gezeichnet = gezeichnet {
            befehl.addCompletedHandler { ergebnis in
                if ergebnis.status == .completed { DispatchQueue.main.async(execute: gezeichnet) }
            }
        }
        befehl.present(blatt)
        befehl.commit()
        return true
    }

    /// Zahlen und Reihenfolge wie ZEICHNUNG in neu-kugel.mjs, Tests/kugel.test.mjs vergleicht beide.
    static let zeichnung = """
#include <metal_stdlib>
using namespace metal;
struct Werte { float4 lage; float4 dreh; float4 art; float3x3 frei; };
#define uLage u.lage.xyz
#define uZeit u.lage.w
#define uDreh u.dreh.xyz
#define uFein u.dreh.w
#define uKraft u.art.x
#define uFrei u.frei

vertex float4 kugelEcke(uint i [[vertex_id]]) {
  return float4(i == 1 ? 3.0f : -1.0f, i == 2 ? 3.0f : -1.0f, 0.0f, 1.0f);
}
static float zufall(float2 p) { p = fract(p * float2(123.34f, 345.45f)); p += dot(p, p + 34.345f); return fract(p.x * p.y); }
static float2 kreisen(float2 p, float w) { float c = cos(w), s = sin(w); return float2(c * p.x + s * p.y, c * p.y - s * p.x); }
static float3 drehen(float3 p, constant Werte &u) {
  p = uFrei * p;
  p.xy = kreisen(p.xy, uDreh.z);
  p.yz = kreisen(p.yz, uDreh.y);
  p.xz = kreisen(p.xz, uDreh.x);
  return p;
}
static float band(float3 p, float n, float hub, float phase, float mitte, float breite) {
  float l = n * atan2(p.x, p.z) + phase, b = asin(clamp(p.y, -1.0f, 1.0f));
  float steil = hub * n * cos(l) / max(cos(b), 0.25f);
  float d = abs(b - mitte - hub * sin(l)) / sqrt(1.0f + steil * steil);
  float hell = breite / (d + breite) * (1.0f - smoothstep(0.0f, 0.62f, d));
  return hell * hell;
}
static float3 baender(float3 p, float w, constant Werte &u) {
  return float3(1.0f, 0.56f, 0.98f) * band(p, 2.0f, 0.42f, uZeit, 0.06f, w)
    + float3(0.25f, 0.93f, 1.0f) * band(p, 2.0f, 0.34f, 2.3f - uZeit * 0.7f, -0.12f, w) * 1.15f
    + float3(0.72f, 0.52f, 1.0f) * band(p, 3.0f, 0.30f, 4.1f + uZeit * 0.5f, -0.05f, w * 0.6f) * 0.7f * uFein;
}
static float fleck(float2 p, float2 eng) { p *= eng; return exp(-dot(p, p)); }

fragment float4 kugelFarbe(float4 ort [[position]], constant Werte &u [[buffer(0)]]) {
  float2 v = (ort.xy - uLage.xy) / uLage.z;
  v.y = -v.y;
  float r = length(v), kante = 1.0f / uLage.z;
  float deckung = 1.0f - smoothstep(1.0f - 2.0f * kante, 1.0f, r);
  if (deckung <= 0.0f) return float4(0.0f);
  float z = sqrt(max(0.0f, 1.0f - r * r));
  float3 vorn = drehen(float3(v, z), u), hinten = drehen(float3(v, -z), u);

  // Farben im Inneren drehen sich mit, das Licht von links oben bleibt stehen.
  float3 innen = normalize(vorn + hinten * 0.25f);
  float cyan = smoothstep(0.0f, 1.0f, dot(innen, float3(-0.80f, 0.25f, 0.55f)));
  float blau = smoothstep(0.1f, 1.0f, dot(innen, float3(0.55f, 0.30f, -0.78f)));
  float lila = smoothstep(-0.1f, 1.0f, dot(innen, float3(0.80f, 0.15f, 0.58f)));
  float rosa = smoothstep(0.05f, 0.95f, dot(innen, float3(-0.35f, -0.60f, -0.72f))) + 0.8f * smoothstep(0.25f, 1.0f, dot(innen, float3(0.30f, -0.75f, 0.59f)));
  float3 f = mix(float3(0.30f, 0.35f, 0.93f), float3(0.51f, 0.27f, 1.0f), lila * 0.9f);
  f = mix(f, float3(0.20f, 0.62f, 1.0f), blau * 0.8f);
  f = mix(f, float3(0.88f, 0.52f, 1.0f), min(rosa, 1.0f) * mix(0.85f, 0.62f, uFein));
  f = mix(f, float3(0.22f, 0.84f, 1.0f), cyan * 0.9f);
  f = mix(f, float3(0.42f, 0.88f, 1.0f), smoothstep(0.15f, 1.25f, dot(v, float2(-0.62f, 0.78f)) + 0.35f) * 0.55f);
  f *= 0.74f + 0.30f * z;

  float w = mix(0.085f, 0.019f, uFein);
  f += baender(hinten, w * 1.4f, u) * 0.20f * uFein;
  f += baender(vorn, w, u) * (mix(0.34f, 0.72f, uFein) + 0.35f * uKraft);

  // Feine Lichtpunkte nur auf der großen Kugel
  if (uFein > 0.5f) {
    float2 netz = float2(atan2(vorn.x, vorn.z), asin(clamp(vorn.y, -1.0f, 1.0f))) * 5.73f;
    float2 zelle = floor(netz);
    float wahl = zufall(zelle);
    float2 ab = fract(netz) - 0.15f - 0.7f * float2(zufall(zelle + 7.1f), zufall(zelle + 3.7f));
    ab.x *= max(0.2f, sqrt(1.0f - vorn.y * vorn.y));
    f += step(0.62f, wahl) * (1.0f - smoothstep(0.0f, 0.075f, length(ab))) * (0.45f + 0.4f * sin(uZeit * 5.0f + wahl * 40.0f)) * uFein * smoothstep(0.0f, 0.5f, z);
  }

  // Glas: heller Rand und feste Spiegelungen
  f = mix(f, float3(0.50f, 0.56f, 1.0f), pow(1.0f - z, 2.4f) * 0.62f);
  f += float3(0.55f, 0.72f, 1.0f) * (1.0f - smoothstep(0.0f, 0.05f, abs(r - 0.965f))) * 0.26f * uFein;
  float2 licht = kreisen(v - float2(-0.45f, 0.62f), 0.63f);
  f += float3(0.70f, 0.95f, 1.0f) * fleck(licht, mix(float2(2.1f, 3.2f), float2(2.0f, 3.6f), uFein)) * mix(0.62f, 0.40f, uFein);
  f += float3(0.90f, 1.0f, 1.0f) * fleck(licht, float2(4.2f, 8.5f)) * 0.55f * uFein;
  f += float3(0.80f, 0.92f, 1.0f) * fleck(kreisen(v - float2(0.47f, -0.74f), 0.57f), float2(5.0f, 11.0f)) * 0.52f * uFein;
  f += float3(0.70f, 0.75f, 1.0f) * fleck(v - float2(0.60f, 0.62f), float2(3.7f)) * 0.22f;
  return float4(min(f, 1.0f) * deckung, deckung);
}
"""
}

// MARK: - Freies Drehen (Antonius 25.12.: „dass man die Blase in alle Richtungen einfach drehen kann“)

/// Die Kugel folgt dem Finger wie eine echte: Die Stelle darunter bleibt unter ihm, nach dem Loslassen läuft der Schwung aus.
/// Punkte liegen um die Kugelmitte, x nach rechts und y nach oben. Dieselben Zahlen wie im Web (neu-kugel.mjs).
struct KugelDrehung {
    static let griffweite = 60.0       // so groß ist der Griff mindestens, auch um die kleine Kugel in der Leiste
    static let hoechstens = 25.0       // Schwung in rad/s
    static let still = 0.08            // so lange still gehalten: kein Schwung

    /// Wohin die Achsen der Kugel zeigen, vom Betrachter aus gesehen
    private(set) var achsen: [SIMD3<Double>] = [SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)]
    private(set) var schwung = SIMD3<Double>.zero
    private var griff: SIMD3<Double>?
    private var spur: [(zeit: Double, weg: SIMD3<Double>)] = []

    var gegriffen: Bool { griff != nil }
    var tempo: Double { Self.laenge(schwung) }

    /// Für die Zeichnung: Sie rechnet vom Bild zurück auf die Kugel, also mit der umgekehrten Drehung.
    var spalten: [SIMD4<Float>] {
        (0..<3).map { i in SIMD4(Float(achsen[0][i]), Float(achsen[1][i]), Float(achsen[2][i]), 0) }
    }

    mutating func greifen(x: Double, y: Double, radius: Double, zeit: Double) {
        griff = Self.aufKugel(x, y, radius)
        schwung = .zero
        spur = [(zeit, .zero)]
    }

    mutating func ziehen(x: Double, y: Double, radius: Double, zeit: Double) {
        guard let von = griff else { return }
        let nach = Self.aufKugel(x, y, radius)
        griff = nach
        let quer = Self.kreuz(von, nach)
        let s = Self.laenge(quer)
        let weg = s > 1e-9 ? quer / s * atan2(s, Self.mal(von, nach)) : SIMD3<Double>.zero
        drehen(weg)
        spur.append((zeit, weg))
        // Eine Stelle vor dem Zeitfenster bleibt stehen, an ihr hängt die Dauer.
        while spur.count > 2, spur[1].zeit < zeit - Self.still { spur.removeFirst() }
    }

    mutating func loslassen(zeit: Double) {
        guard griff != nil else { return }
        griff = nil
        defer { spur = [] }
        guard spur.count > 1, let letzte = spur.last, zeit - letzte.zeit < Self.still else { return }
        // Erst still gehalten und dann angeschubst: Die Pause davor zählt nicht mit.
        let beginn = max(spur[0].zeit, spur[1].zeit - 1.0 / 60)
        let neu = spur.dropFirst().reduce(SIMD3<Double>.zero) { $0 + $1.weg } / max(1.0 / 60, letzte.zeit - beginn)
        let t = Self.laenge(neu)
        schwung = t > Self.hoechstens ? neu * (Self.hoechstens / t) : neu
    }

    /// Ein Bild weiter: Schwung ausrollen, danach richtet sich die Kugel langsam wieder auf.
    mutating func weiter(_ dt: Double) {
        guard griff == nil, dt > 0 else { return }
        let t = tempo
        if t > 0 {
            drehen(schwung * dt)
            schwung = t < 0.02 ? .zero : schwung * exp(-1.1 * dt)
        }
        let quer = Self.kreuz(achsen[1], SIMD3(0, 1, 0))
        let s = Self.laenge(quer)
        let schief = atan2(s, achsen[1].y)
        guard schief > 1e-4 else { return }
        // Genau auf dem Kopf gibt es keine kürzeste Richtung, dann kippt sie nach vorn.
        drehen((s > 1e-6 ? quer / s : SIMD3(1, 0, 0)) * (schief * (1 - exp(-0.35 / (1 + t) * dt))))
    }

    /// Um diese Achse, so weit wie sie lang ist
    private mutating func drehen(_ weg: SIMD3<Double>) {
        let w = Self.laenge(weg)
        guard w > 1e-9 else { return }
        let k = weg / w, c = cos(w), s = sin(w)
        for i in 0..<3 {
            let v = achsen[i]
            achsen[i] = v * c + Self.kreuz(k, v) * s + k * (Self.mal(k, v) * (1 - c))
        }
        // Rundungsfehler summieren sich sonst über viele Bilder.
        achsen[0] /= Self.laenge(achsen[0])
        achsen[1] -= achsen[0] * Self.mal(achsen[0], achsen[1])
        achsen[1] /= Self.laenge(achsen[1])
        achsen[2] = Self.kreuz(achsen[0], achsen[1])
    }

    /// Der Punkt unter dem Finger. Neben der Kugel greift er ihren Rand, dort rollt sie.
    private static func aufKugel(_ x: Double, _ y: Double, _ radius: Double) -> SIMD3<Double> {
        let r = max(radius, griffweite)
        let p = SIMD3(x / r, y / r, 0)
        let q = mal(p, p)
        return q < 1 ? SIMD3(p.x, p.y, (1 - q).squareRoot()) : p / q.squareRoot()
    }
    private static func mal(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
    private static func laenge(_ a: SIMD3<Double>) -> Double { mal(a, a).squareRoot() }
    private static func kreuz(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
        SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
}

// MARK: - UIKit-Ansicht (Leiste, neueste Antwort)

/// Die drei Ansichten eines Flugs lesen dieselbe Zeit. Die Mitte bleibt beim
/// Vergrößern fest, wie bei der Startblase im Web bewegt sich das Innere.
enum UniversumDrehung {
    static func lage(_ t: Double, fein: Double) -> (winkel: Double, neigung: Double, rollen: Double) {
        let winkel = (0.7 * t).truncatingRemainder(dividingBy: 2 * Double.pi)
        let hub = sin(t * 1.15) * (0.03 + 0.05 * fein)
        return (winkel, 0.16 + 0.34 * sin(t * 0.43) + hub, -0.18 + 0.22 * sin(t * 0.29))
    }

    // Der große, rotierende Kern geht in den tiefensortierten Punkt über,
    // bevor die vorderen Äste einzeln angetippt werden können.
    static func anteil(offen: Double) -> Double {
        let t = min(1, max(0, (offen - 0.38) / 0.32))
        return 1 - t*t*(3 - 2*t)
    }
}

/// Füllt ihren Rahmen mit der Kugel und dreht sie nur innen: kein eigenes transform, kein Ring, kein Schatten.
/// Beim Schweben ragt sie wenige Punkte über den Rahmen, darum nicht beschneiden.
final class KugelView: UIView {
    private static let platz = 0.2                    // Rand der Zeichenfläche um die Kugel
    private static let beginn = CACurrentMediaTime()
    private static var letzterWinkel = 0.0            // eine neue Ansicht dreht dort weiter, wo die letzte war
    private static var letztesWiegen = 0.0

    var zustand: KugelZustand = .ruhe
    var imUniversum = false
    /// Finger liegt auf dem Knopf: schneller drehen
    var gedrueckt = false
    /// Liegt etwas ganz über der Kugel, das nur ihr Besitzer kennt? Dann wird nichts gezeichnet, das letzte Bild bleibt stehen.
    var verdeckt: (() -> Bool)?

    private let bild = UIImageView(image: UIImage(named: "HubaiKugel"))
    private let flaeche = CAMetalLayer()
    private var takt: CADisplayLink?
    private var gewollt = false
    private var zuletzt: CFTimeInterval = 0
    private var gemalt = 0
    private var winkel = KugelView.letzterWinkel
    private var wiegen = KugelView.letztesWiegen      // Neigen und Rollen, ruht unter dem Finger
    private var tempo = 0.7
    private var kraft = 0.0
    private var stimme = 0.0
    private var drehung = KugelDrehung()
    private var bilder: Float = 0
    private var fehlschlaege = 0                      // hintereinander ohne Zeichenfläche

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        clipsToBounds = false
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        bild.contentMode = .scaleAspectFit
        bild.isAccessibilityElement = false
        addSubview(bild)
        flaeche.pixelFormat = .bgra8Unorm
        flaeche.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        flaeche.framebufferOnly = true
        flaeche.isOpaque = false
        flaeche.isHidden = true
        layer.addSublayer(flaeche)
        for name in [KugelMaler.fertig, UIAccessibility.reduceMotionStatusDidChangeNotification,
                     UIApplication.didEnterBackgroundNotification, UIApplication.willEnterForegroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(abgleichen), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(neuVersuchen), name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { takt?.invalidate() }

    /// Ein- und ausschalten. Steht sie still, ist das feste Bild zu sehen.
    func bewegen(_ an: Bool) {
        gewollt = an
        abgleichen()
    }
    /// Beim Antippen: kurz Schwung holen
    func schwung() { tempo = max(tempo, 8) }

    /// Der Finger dreht sie frei. Orte in dieser Ansicht. Steht das feste Bild da, gibt es nichts zu drehen.
    func greifen(_ ort: CGPoint) {
        guard takt != nil else { return }
        gedrueckt = false
        let p = umMitte(ort)
        drehung.greifen(x: p.x, y: p.y, radius: p.radius, zeit: CACurrentMediaTime())
    }
    func ziehen(_ ort: CGPoint) {
        let p = umMitte(ort)
        drehung.ziehen(x: p.x, y: p.y, radius: p.radius, zeit: CACurrentMediaTime())
    }
    func auslassen() {
        guard drehung.gegriffen else { return }
        drehung.loslassen(zeit: CACurrentMediaTime())
        tempo = 0
    }

    private func umMitte(_ ort: CGPoint) -> (x: Double, y: Double, radius: Double) {
        (Double(ort.x - bounds.midX), Double(bounds.midY - ort.y), Double(min(bounds.width, bounds.height)) / 2)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        setNeedsLayout()
        abgleichen()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bild.frame = bounds
        let seite = Double(min(bounds.width, bounds.height))
        let kante = seite * (1 + 2 * KugelView.platz)
        let schaerfe = max(1, Double(traitCollection.displayScale))
        let pixel = (kante * schaerfe).rounded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flaeche.frame = CGRect(x: Double(bounds.midX) - kante / 2, y: Double(bounds.midY) - kante / 2, width: kante, height: kante)
        flaeche.contentsScale = CGFloat(schaerfe)
        if pixel >= 1 { flaeche.drawableSize = CGSize(width: pixel, height: pixel) }
        CATransaction.commit()
        abgleichen()
    }

    @objc private func neuVersuchen() {
        fehlschlaege = 0
        abgleichen()
    }

    @objc private func abgleichen() {
        // Der Maler kommt zuletzt: Er übersetzt erst, wenn die Kugel sich wirklich bewegen soll und die App vorn ist.
        let an = gewollt && window != nil && bounds.width > 1 && bounds.height > 1 && fehlschlaege < 3
            && !UIAccessibility.isReduceMotionEnabled && UIApplication.shared.applicationState != .background
            && KugelMaler.geteilt.bereit
        if an, takt == nil {
            if flaeche.device == nil { flaeche.device = KugelMaler.geteilt.geraet }
            zuletzt = 0
            gemalt = 0
            bilder = 0
            let neu = CADisplayLink(target: KugelTakt(self), selector: #selector(KugelTakt.schritt(_:)))
            takten(neu, 30)
            neu.add(to: .main, forMode: .common)
            takt = neu
        } else if !an, takt != nil {
            takt?.invalidate()
            takt = nil
            drehung = KugelDrehung()
            zeigen(bewegt: false)
        }
    }

    private func zeigen(bewegt: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flaeche.isHidden = !bewegt
        // Das feste Bild geht erst weg, wenn die bewegte Kugel sicher zu sehen ist.
        bild.isHidden = bewegt && gemalt > 2
        CATransaction.commit()
    }

    private func takten(_ uhr: CADisplayLink, _ neu: Float) {
        guard bilder != neu else { return }
        bilder = neu
        uhr.preferredFrameRateRange = CAFrameRateRange(minimum: neu / 2, maximum: neu, preferred: neu)
    }

    /// Weggescrollt oder verdeckt lohnt kein Bild.
    private var zuSehen: Bool {
        guard let fenster = window, fenster.bounds.intersects(convert(bounds, to: fenster)) else { return false }
        return verdeckt?() != true
    }

    fileprivate func schritt(_ uhr: CADisplayLink) {
        guard zuSehen else {
            zuletzt = 0
            takten(uhr, 8)   // nur noch nachsehen, ob sie wieder zu sehen ist
            return
        }
        let jetzt = uhr.timestamp
        let dt = zuletzt == 0 ? 0 : min(0.1, max(0, jetzt - zuletzt))
        zuletzt = jetzt
        let ziel: Double
        switch zustand {
        case .ruhe: ziel = 0.7
        case .hoert: ziel = 1.1
        case .denkt: ziel = 2.4
        case .spricht: ziel = 2.8
        case .stumm: ziel = 0.25
        }
        let arbeitet = gedrueckt || zustand == .denkt || zustand == .spricht
        // Unter dem Finger hält die eigene Drehung an, sonst liefe die Stelle darunter weg.
        let gegriffen = drehung.gegriffen
        if !gegriffen { wiegen += dt }
        tempo += ((gegriffen ? 0 : gedrueckt ? 9 : ziel) - tempo) * (1 - exp(-dt * (gegriffen ? 18 : gedrueckt ? 5 : 2.2)))
        drehung.weiter(dt)
        let glanz = arbeitet || gegriffen ? 1 : min(1, drehung.tempo / 8)
        kraft += (glanz - kraft) * (1 - exp(-dt * 3))
        stimme += ((zustand == .spricht ? 1 : 0) - stimme) * (1 - exp(-dt * 5))
        winkel = (winkel + tempo * dt).truncatingRemainder(dividingBy: 2 * Double.pi)
        if !imUniversum {
            KugelView.letzterWinkel = winkel
            KugelView.letztesWiegen = wiegen
        }
        // In Ruhe genügen 30 Bilder je Sekunde, im Stromsparmodus 15: Sie bleibt lebendig, braucht aber weniger Akku.
        // Unter dem Finger doppelt so viele, sonst ruckelt sie hinterher.
        let schnell = gegriffen || tempo > 3 || drehung.tempo > 1
        takten(uhr, ProcessInfo.processInfo.isLowPowerModeEnabled ? (gegriffen ? 30 : 15) : schnell ? 60 : 30)
        let vorher = CACurrentMediaTime()
        if malen(zeit: jetzt - KugelView.beginn) {
            fehlschlaege = 0
        } else {
            // nextDrawable kann den Hauptthread aufhalten. Nach drei Fehlschlägen steht das feste Bild, bis die App wieder nach vorn kommt.
            // Hat schon einer spürbar gedauert, reicht dieser eine.
            fehlschlaege = CACurrentMediaTime() - vorher > 0.3 ? 3 : fehlschlaege + 1
            if fehlschlaege >= 3 { abgleichen() }
        }
    }

    /// Ein Bild ist wirklich fertig gezeichnet. Erst dann darf das feste Bild weichen.
    private func gezeichnet() {
        guard takt != nil, gemalt < 3 else { return }
        gemalt += 1
        zeigen(bewegt: true)
    }

    private func malen(zeit t: Double) -> Bool {
        let pixel = Double(flaeche.drawableSize.width)
        guard pixel >= 1 else { return false }
        let seite = Double(min(bounds.width, bounds.height))
        let fein = max(0, min(1, (seite - 40) / 50))
        let atem = stimme * (0.05 * sin(t * 7) + 0.03 * sin(t * 11.3))
        let radius = pixel / (1 + 2 * KugelView.platz) / 2
        let hub = imUniversum ? 0 : sin(t * 1.15) * radius * (0.03 + 0.05 * fein)
        let kern = imUniversum ? UniversumDrehung.lage(t, fein: fein) : nil
        let baender = (t * 0.22).truncatingRemainder(dividingBy: 20 * Double.pi)
        return KugelMaler.geteilt.malen(flaeche, werte: [
            SIMD4<Float>(Float(pixel / 2), Float(pixel / 2 - hub), Float(radius * (1 + atem)), Float(baender)),
            SIMD4<Float>(Float(kern?.winkel ?? winkel), Float(kern?.neigung ?? (0.16 + 0.34 * sin(wiegen * 0.43))), Float(kern?.rollen ?? (-0.18 + 0.22 * sin(wiegen * 0.29))), Float(fein)),
            SIMD4<Float>(Float(kraft), 0, 0, 0),
        ] + drehung.spalten, gezeichnet: gemalt < 3 ? { [weak self] in self?.gezeichnet() } : nil)
    }
}

/// CADisplayLink hält sein Ziel fest. Der Umweg lässt die Ansicht trotzdem los.
@MainActor
private final class KugelTakt: NSObject {
    private weak var ansicht: KugelView?
    init(_ ansicht: KugelView) { self.ansicht = ansicht }
    @objc func schritt(_ uhr: CADisplayLink) {
        guard let ansicht = ansicht else { return uhr.invalidate() }
        ansicht.schritt(uhr)
    }
}

// MARK: - SwiftUI

/// Verbindet die Geste in SwiftUI mit der gezeichneten Kugel.
final class KugelGriff {
    fileprivate weak var ansicht: KugelView?
    private var zieht = false
    @MainActor func ziehen(von start: CGPoint, nach ort: CGPoint) {
        if !zieht { zieht = true; ansicht?.greifen(start) }
        ansicht?.ziehen(ort)
    }
    @MainActor func auslassen() {
        guard zieht else { return }
        zieht = false
        ansicht?.auslassen()
    }
}

/// Nur die Kugel, ohne Schein. Für kleine Stellen wie die neueste Antwort.
struct KugelBild: UIViewRepresentable {
    var zustand: KugelZustand = .ruhe
    var bewegt = true
    var griff: KugelGriff?
    var imUniversum = false

    func makeUIView(context: Context) -> KugelView {
        let ansicht = KugelView(frame: .zero)
        griff?.ansicht = ansicht
        updateUIView(ansicht, context: context)
        return ansicht
    }
    func updateUIView(_ ansicht: KugelView, context: Context) {
        ansicht.zustand = zustand
        ansicht.imUniversum = imUniversum
        ansicht.bewegen(bewegt)
    }
}

/// Große Kugel für Begrüßung und Sprachmodus. ruhig = neues Aussehen.
struct HubaiKugel: View {
    let groesse: CGFloat
    var zustand: KugelZustand = .ruhe
    var pegel: Double = 0
    @Environment(\.accessibilityReduceMotion) private var systemRuhe

    var ruhig = false
    var wenigBewegung = false
    private var ohneAnimation: Bool { systemRuhe || wenigBewegung }

    var body: some View {
        if ruhig { neueKugel } else { bisherigeKugel }
    }

    @State private var griff = KugelGriff()
    @GestureState private var zieht = false

    private var neueKugel: some View {
        KugelBild(zustand: zustand, bewegt: !ohneAnimation, griff: griff)
            .frame(width: groesse, height: groesse)
            .background(
                RadialGradient(colors: [Color(red: 0.42, green: 0.45, blue: 1).opacity(zustand == .stumm ? 0.12 : 0.42), Color.clear],
                               center: .center, startRadius: groesse * 0.4, endRadius: groesse * 0.8)
                    .frame(width: groesse * 1.6, height: groesse * 1.6)
                    .allowsHitTesting(false)
            )
            .scaleEffect(ohneAnimation || zustand != .hoert ? 1 : 1 + CGFloat(pegel) * 0.28)
            .opacity(zustand == .stumm ? 0.55 : 1)
            // Eine eigene Tippfläche: Die UIKit-Ansicht darunter nimmt keine Berührung an.
            .overlay(Color.clear.contentShape(Circle()))
            // Unter 10 Punkten, sonst nimmt eine Liste oder das Blatt darunter den Zug. Auch ein Abbruch lässt los.
            .gesture(DragGesture(minimumDistance: 9)
                .updating($zieht) { _, an, _ in an = true }
                .onChanged { z in griff.ziehen(von: z.startLocation, nach: z.location) }, including: ohneAnimation ? .subviews : .all)
            .onChange(of: zieht) { an in if !an { griff.auslassen() } }
            .animation(ohneAnimation ? nil : .easeOut(duration: 0.12), value: pegel)
            // Ein Element für VoiceOver, den Namen gibt die Stelle, an der sie steht.
            .accessibilityElement(children: .ignore)
    }

    // Bisheriges Aussehen, unverändert
    private func atmen(_ t: Double) -> Double {
        switch zustand {
        case .spricht: return 0.06 * sin(t * 7) + 0.04 * sin(t * 11.3)
        case .ruhe: return 0.025 * sin(t * 1.6)
        case .denkt: return 0.03 * sin(t * 3)
        default: return 0
        }
    }

    private var bisherigeKugel: some View {
        TimelineView(.animation(paused: ohneAnimation)) { kontext in
            let t = kontext.date.timeIntervalSinceReferenceDate
            let skala: CGFloat = 1 + CGFloat(atmen(t)) + (zustand == .hoert ? CGFloat(pegel) * 0.28 : 0)
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.72, green: 0.83, blue: 1), Color(red: 0.3, green: 0.55, blue: 1), Color(red: 0.48, green: 0.3, blue: 1), Color(red: 0.16, green: 0.1, blue: 0.36)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: groesse * 0.75))
                if zustand == .denkt {
                    Circle().trim(from: 0, to: 0.3)
                        .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: max(2, groesse * 0.025), lineCap: .round))
                        .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 1.2) / 1.2 * 360))
                        .padding(-groesse * 0.06)
                }
                Circle().fill(RadialGradient(colors: [Color.white.opacity(0.35), Color.clear], center: UnitPoint(x: 0.3, y: 0.25), startRadius: 0, endRadius: groesse * 0.35))
            }
            .frame(width: groesse, height: groesse)
            .scaleEffect(ohneAnimation ? 1 : skala)
            .shadow(color: Color(red: 0.42, green: 0.45, blue: 1).opacity(zustand == .stumm ? 0.15 : 0.55), radius: groesse * 0.35)
            .opacity(zustand == .stumm ? 0.55 : 1)
            .animation(ohneAnimation ? nil : .easeOut(duration: 0.12), value: pegel)
        }
    }
}
