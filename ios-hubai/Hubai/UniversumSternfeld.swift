import SwiftUI
import UIKit

/// Für die Startseite. Liste, Detailansicht und Zugriffsprüfung bleiben beim Universum.
struct UniversumSternfeld: UIViewRepresentable {
    let wurzel: Universum.Punkt
    let aktiv: [Universum.Aufruf]
    let fokus: String
    let ruhig: Bool
    let zentrieren: Int
    let waehlen: (String) -> Void

    func makeUIView(context: Context) -> Sternfeld { Sternfeld(frame: .zero) }
    func updateUIView(_ uiView: Sternfeld, context: Context) { uiView.aktualisieren(self) }
    static func dismantleUIView(_ uiView: Sternfeld, coordinator: ()) { uiView.abbauen() }
}

@MainActor private final class UniversumTakt: NSObject {
    weak var bild: Sternfeld?
    @objc func weiter(_ takt: CADisplayLink) { bild?.schritt(takt.timestamp) }
}

final class Sternfeld: UIView, UIGestureRecognizerDelegate {
    private typealias Raum = UniversumRaum
    private typealias Kamera = UniversumRaum.Kamera
    private typealias Bild = UniversumRaum.Bild
    private struct Flug {
        let start: Double
        let vorher: Kamera
        let nachher: Kamera
    }
    private var orte = [Raum.Ort]()
    private var index = [String:Int]()
    private var namen = [String]()
    private var farben = [UIColor]()
    private var aktiv = [Universum.Aufruf]()
    private var hell = Set<Int>()
    private var fokus = 0
    private var kamera = Kamera()
    private var bewegung = CGPoint.zero
    private var zweiFinger = false
    private var flug: Flug?
    private var beginn = 0.0
    private var entfaltet = 0.0
    private var letzterTakt = 0.0
    private var takt: CADisplayLink?
    private var ruhig = false
    private var mitte = 0
    private var waehlen: ((String) -> Void)?
    private var gezeichnet = [Bild]()
    private var schilder = [(CGRect,Int)]()
    private let kugel = UIImage(named: "HubaiKugel")
    private let himmel = UIColor(red:0.018,green:0.024,blue:0.075,alpha:1)
    private let farbraum = CGColorSpaceCreateDeviceRGB()
    private var letzteGroesse = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = himmel
        isOpaque = true
        isMultipleTouchEnabled = true
        clipsToBounds = true
        let drehung = UIPanGestureRecognizer(target:self, action:#selector(drehen(_:)))
        drehung.maximumNumberOfTouches = 1
        let zoom = UIPinchGestureRecognizer(target:self, action:#selector(zoomen(_:)))
        let tipp = UITapGestureRecognizer(target:self, action:#selector(tippen(_:)))
        tipp.require(toFail:drehung)
        tipp.require(toFail:zoom)
        zoom.delegate = self
        addGestureRecognizer(drehung)
        addGestureRecognizer(zoom)
        addGestureRecognizer(tipp)
    }

    required init?(coder: NSCoder) { nil }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        g.view === self && other.view === self && g is UIPinchGestureRecognizer && other is UIPanGestureRecognizer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if letzteGroesse != bounds.size {
            letzteGroesse = bounds.size
            gezeichnet = []
            schilder = []
            setNeedsDisplay()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { anhalten() } else { wecken() }
    }

    func abbauen() {
        anhalten()
        waehlen = nil
        orte = []; namen = []; index = [:]; farben = []
        gezeichnet = []; schilder = []; aktiv = []; hell = []
        layer.contents = nil
    }

    private func anhalten() {
        takt?.invalidate()
        takt = nil
        letzterTakt = 0
    }

    private func wecken() {
        setNeedsDisplay()
        guard takt == nil, !ruhig, window != nil,
              entfaltet < 1 || flug != nil || bewegung != .zero || !aktiv.isEmpty else { return }
        let ziel = UniversumTakt()
        ziel.bild = self
        let t = CADisplayLink(target:ziel, selector:#selector(UniversumTakt.weiter(_:)))
        takt = t
        t.preferredFramesPerSecond = 60
        t.add(to:.main, forMode:.common)
    }

    func aktualisieren(_ neu: UniversumSternfeld) {
        waehlen = neu.waehlen
        ruhig = neu.ruhig
        let katalog = [neu.wurzel] + neu.wurzel.kinder.flatMap { [$0] + $0.kinder }
        let neuAnlegen = !orte.map(\.id).elementsEqual(katalog.map(\.id)) || namen != katalog.map(\.name)
        if neuAnlegen {
            orte = Raum.orte(neu.wurzel.kinder.map { ($0.id, $0.kinder.map(\.id)) })
            namen = katalog.map(\.name)
            farben = katalog.map { UIColor($0.farbe) }
            index = [:]
            for (i,p) in orte.enumerated() { index[p.id] = i }
            fokus = 0
            kamera = Kamera()
            beginn = CACurrentMediaTime()
            entfaltet = ruhig ? 1 : 0
            gezeichnet = []; schilder = []; bewegung = .zero; flug = nil
        }
        aktiv = neu.aktiv
        hell = []
        for ruf in aktiv {
            for id in [ruf.ki,ruf.werkzeug] {
                if let i = index[id] { hell.insert(i); hell.insert(orte[i].eltern) }
            }
        }
        let auswahl = index[neu.fokus] ?? 0
        if neu.zentrieren != mitte {
            mitte = neu.zentrieren
            kamera = Kamera()
            fokus = 0
            flug = nil; bewegung = .zero; entfaltet = 1
        }
        if auswahl != fokus {
            fokus = auswahl
            var k = kamera
            k.ziel = orte[fokus].punkt
            k.zoom = fokus == 0 ? 1 : (orte[fokus].tiefe == 2 ? 4.2 : 1.94)
            bewegung = .zero
            flug = Flug(start: CACurrentMediaTime(), vorher:kamera, nachher:k)
        }
        if ruhig {
            if let f = flug { kamera = f.nachher }
            flug = nil; bewegung = .zero; entfaltet = 1
            anhalten()
        }
        wecken()
    }

    fileprivate func schritt(_ jetzt: Double) {
        let dt = letzterTakt == 0 ? 0 : min(0.048,max(0,jetzt-letzterTakt))
        letzterTakt = jetzt
        if entfaltet < 1 {
            let t = max(0,min(1,(jetzt-beginn)/0.82))
            entfaltet = t*t*(3-2*t)
        }
        if let f = flug {
            let t = max(0,min(1,(jetzt-f.start)/0.54))
            let u = t*t*(3-2*t)
            if t >= 1 { kamera = f.nachher }
            else {
                kamera.ziel = f.vorher.ziel + (f.nachher.ziel-f.vorher.ziel)*u
                kamera.zoom = f.vorher.zoom * pow(f.nachher.zoom/f.vorher.zoom,u)
            }
            if t >= 1 { flug = nil }
        } else if bewegung != .zero {
            if !kamera.wischen(Double(bewegung.x)*dt, Double(bewegung.y)*dt, in:bounds.size, orte:orte) {
                bewegung = .zero
            }
            let reibung = CGFloat(exp(-5*dt))
            bewegung = CGPoint(x: bewegung.x*reibung, y: bewegung.y*reibung)
            if hypot(bewegung.x,bewegung.y) < 0.025 { bewegung = .zero }
        }
        setNeedsDisplay()
        if entfaltet == 1 && flug == nil && bewegung == .zero {
            if aktiv.isEmpty { anhalten() } else { takt?.preferredFramesPerSecond = 24 }
        } else { takt?.preferredFramesPerSecond = 60 }
    }

    @objc private func drehen(_ g: UIPanGestureRecognizer) {
        if g.state == .began { zweiFinger = g.numberOfTouches != 1 }
        if g.numberOfTouches > 1 { zweiFinger = true }
        if g.state == .began || g.state == .changed {
            flug = nil; bewegung = .zero
            let d = g.translation(in:self)
            g.setTranslation(.zero, in:self)
            if g.numberOfTouches == 1 && !zweiFinger {
                _ = kamera.wischen(Double(d.x)/145, Double(d.y)/145, in:bounds.size, orte:orte)
                wecken()
            }
        } else if g.state == .ended && !ruhig && !zweiFinger {
            let v = g.velocity(in:self)
            let n = max(175,hypot(v.x,v.y)/4.5)
            bewegung = CGPoint(x:v.x/n, y:v.y/n)
            wecken()
        }
    }

    @objc private func zoomen(_ g: UIPinchGestureRecognizer) {
        zweiFinger = true
        guard g.state == .began || g.state == .changed else { return }
        flug = nil; bewegung = .zero
        kamera.zoomen(Double(g.scale), bei:g.location(in:self), in:bounds.size, orte:orte)
        g.scale = 1
        wecken()
    }

    @objc private func tippen(_ g: UITapGestureRecognizer) {
        guard g.state == .ended, entfaltet > 0.7, flug == nil else { return }
        let p = g.location(in:self)
        let i = schilder.first { $0.0.contains(p) }?.1 ??
            Raum.treffer(p,gezeichnet,in:bounds,schilder:schilder.map { $0.0 })
        if let i, orte.indices.contains(i) { waehlen?(orte[i].id) }
    }

    private func kreis(_ p: CGPoint, _ r: CGFloat) -> CGRect {
        CGRect(x:p.x-r,y:p.y-r,width:2*r,height:2*r)
    }

    private func schein(_ c: CGContext, _ p: CGPoint, _ r: CGFloat, _ farbe: UIColor, _ staerke: CGFloat) {
        guard let g = CGGradient(colorsSpace:farbraum,
            colors:[farbe.withAlphaComponent(staerke).cgColor,farbe.withAlphaComponent(0).cgColor] as CFArray,
            locations:[0,1]) else { return }
        c.drawRadialGradient(g, startCenter:p, startRadius:0, endCenter:p, endRadius:r, options:[])
    }

    private func ader(_ c: CGContext, _ a: Bild, _ b: Bild, _ farbe: UIColor, _ staerke: CGFloat, _ haupt: Bool) {
        let x = a.mitte.x, y = a.mitte.y, dx = b.mitte.x-x, dy = b.mitte.y-y
        let kurve = CGMutablePath()
        kurve.move(to:a.mitte)
        let abbiegung: CGFloat = b.index % 2 == 0 ? 0.125 : -0.125
        let p = CGPoint(x:x+dx*0.38-dy*abbiegung,y:y+dy*0.38+dx*abbiegung)
        let q = CGPoint(x:x+dx*0.76+dy*abbiegung,y:y+dy*0.76-dx*abbiegung)
        kurve.addCurve(to:b.mitte,control1:p,control2:q)
        c.addPath(kurve)
        c.setStrokeColor(farbe.withAlphaComponent(staerke*0.19).cgColor)
        c.setLineWidth(haupt ? 7 : 2.8)
        c.strokePath()
        c.addPath(kurve)
        c.setStrokeColor(farbe.withAlphaComponent(staerke).cgColor)
        c.setLineWidth(haupt ? 1.5 : 0.72)
        c.strokePath()
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.setFillColor(himmel.cgColor)
        c.fill(bounds)
        let z = CGPoint(x:bounds.midX,y:bounds.midY)
        let breite = min(bounds.width,bounds.height)
        guard breite > 0, !orte.isEmpty else { return }
        schein(c,z,breite*0.84,UIColor(red:0.11,green:0.14,blue:0.39,alpha:1),0.66)
        // Hintergrundstaub ist dekorativ. Er hat weder Ziele noch Status.
        for i in 1...150 {
            let x = CGFloat((i*149)%337)/337 * bounds.width
            let y = CGFloat((i*277)%449)/449 * bounds.height
            c.setFillColor(UIColor.white.withAlphaComponent(i%5 == 0 ? 0.33 : 0.15).cgColor)
            c.fillEllipse(in:kreis(CGPoint(x:x,y:y),i%7 == 0 ? 0.92 : 0.46))
        }
        let voll = kamera.bild(orte,in:bounds.size,offen:entfaltet)
        let auszug = Raum.gliedern(voll, orte:orte, fokus:fokus, aktiv:hell, zoom:kamera.zoom)
        let innen = bounds.insetBy(dx:12,dy:12)
        // Beim freien Drehen am Netzrand darf der einzige sichtbare Punkt
        // nicht aus der Übersicht herausfallen.
        let bild = auszug.contains { $0.licht > 0.18 && innen.contains($0.mitte) } ? auszug : voll
        let zu = Dictionary(uniqueKeysWithValues:bild.map { ($0.index,$0) })
        let aktivZeit = ruhig ? 0 : CACurrentMediaTime()
        c.setLineCap(.round)
        c.setBlendMode(.screen)
        for b in bild where b.index > 0 {
            let ort = orte[b.index]
            guard let a = zu[ort.eltern] else { continue }
            let stark = ort.tiefe == 1
            let kraft = CGFloat(b.licht) * (stark ? 0.90 : 0.55)
            ader(c,a,b,farben[b.index],kraft,stark)
        }
        // Querverbindungen nur bei einem tatsächlichen aktuellen Aufruf.
        for ruf in aktiv {
            guard let ki = index[ruf.ki], let ziel = index[ruf.werkzeug],
                  let a = zu[ki], let b = zu[ziel] else { continue }
            c.setStrokeColor(UIColor.systemMint.withAlphaComponent(0.84).cgColor)
            c.setLineWidth(1.6)
            c.move(to:a.mitte); c.addLine(to:b.mitte); c.strokePath()
            let t = ruhig ? 0.5 : CGFloat((aktivZeit*0.72).truncatingRemainder(dividingBy:1))
            let pos = CGPoint(x:a.mitte.x+(b.mitte.x-a.mitte.x)*t,y:a.mitte.y+(b.mitte.y-a.mitte.y)*t)
            schein(c,pos,14,.systemMint,0.9)
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in:kreis(pos,2.4))
        }
        c.setBlendMode(.normal)
        gezeichnet = bild.filter { bounds.insetBy(dx:-80,dy:-80).contains($0.mitte) }
        for b in gezeichnet {
            let i = b.index, p = b.mitte, r = CGFloat(b.radius)
            let farbe = farben[i]
            c.setAlpha(CGFloat(b.licht))
            let gross = orte[i].tiefe < 2 || i == fokus
            schein(c,p,r*(gross ? 3.2 : 2.6),farbe,0.66)
            let fleck = kreis(p,r)
            if i == 0, let kugel {
                kugel.draw(in:fleck)
            } else {
                let vorn = CGPoint(x:p.x-r*0.32,y:p.y-r*0.38)
                let farben = [UIColor.white.cgColor,farbe.cgColor,himmel.cgColor] as CFArray
                if let g = CGGradient(colorsSpace:farbraum,colors:farben,locations:[0,0.48,1]) {
                    c.saveGState()
                    c.addEllipse(in:fleck); c.clip()
                    c.drawRadialGradient(g,startCenter:vorn,startRadius:0,endCenter:p,endRadius:r*1.1,
                                         options:.drawsAfterEndLocation)
                    c.restoreGState()
                }
                c.setLineWidth(gross ? 1.1 : 0.65)
                c.setStrokeColor(farbe.withAlphaComponent(0.95).cgColor)
                c.strokeEllipse(in:fleck)
            }
            if hell.contains(i) || (i == fokus && fokus != 0) {
                c.setLineWidth(1.5)
                c.setStrokeColor((hell.contains(i) ? UIColor.systemMint : UIColor.white).cgColor)
                c.strokeEllipse(in:kreis(p,r+4))
            }
        }
        c.setAlpha(1)
        beschriften()
    }

    private func beschriften() {
        schilder = []
        guard entfaltet > 0.86 else { return }
        let nah = gezeichnet.reversed()
        var reihe = nah.filter { $0.index == fokus }
        let ast = orte[fokus].tiefe == 2 ? orte[fokus].eltern : fokus
        let kinder = nah.filter { $0.index != fokus && orte[$0.index].tiefe == 2 && (kamera.zoom > 1.45 || hell.contains($0.index)) }
        reihe += kinder.filter { orte[$0.index].eltern == ast }
        reihe += nah.filter { $0.index != fokus && orte[$0.index].tiefe == 1 }
        reihe += kinder.filter { orte[$0.index].eltern != ast }
        let rand = bounds.insetBy(dx:6,dy:6)
        for b in reihe where b.licht > 0.18 && rand.contains(b.mitte) {
            if schilder.count >= (fokus == 0 ? 14 : 11) { break }
            let i = b.index
            if i == 0 { continue }
            if gezeichnet.contains(where: {
                $0.abstand < b.abstand && hypot($0.mitte.x-b.mitte.x,$0.mitte.y-b.mitte.y) < CGFloat($0.radius)
            }) { continue }
            let name = namen[i]
            let text = (name.count > 19 ? String(name.prefix(18))+"…" : name) as NSString
            let stil: [NSAttributedString.Key:Any] = [.font:UIFont.systemFont(ofSize:13,weight:.semibold),.foregroundColor:UIColor.white]
            let w = ceil(text.size(withAttributes:stil).width)+16
            let y = b.mitte.y+CGFloat(b.radius)+5
            let x = max(rand.minX,min(rand.maxX-w,b.mitte.x-w/2))
            let box = CGRect(x:x,y:y,width:w,height:25)
            guard rand.contains(box), !schilder.contains(where: { $0.0.insetBy(dx:-3,dy:-3).intersects(box) || $0.0.contains(b.mitte) }),
                  !gezeichnet.contains(where: { $0.index != i && $0.radius > 7 && kreis($0.mitte,CGFloat($0.radius)).intersects(box) })
                  else { continue }
            UIColor(red:0.025,green:0.04,blue:0.115,alpha:0.83).setFill()
            UIBezierPath(roundedRect:box,cornerRadius:11).fill()
            text.draw(at:CGPoint(x:x+8,y:y+4.5),withAttributes:stil)
            schilder.append((box,i))
        }
    }
}
