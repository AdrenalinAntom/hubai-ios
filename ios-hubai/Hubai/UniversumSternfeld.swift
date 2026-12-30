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
    let kernflug: UniversumRaum.Kernflug?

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
    private var kernflug: Raum.Kernflug?
    private var bildzeit = 0.0
    private var entfaltet = 0.0
    private var letzterTakt = 0.0
    private var takt: CADisplayLink?
    private var ruhig = false
    private var mitte = 0
    private var waehlen: ((String) -> Void)?
    private var gezeichnet = [Bild]()
    private var schilder = [(CGRect,Int)]()
    private let kugel = UIImage(named: "HubaiKugel")
    private var flugKern: KugelView?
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
        kernflug = nil
        waehlen = nil
        orte = []; namen = []; index = [:]; farben = []
        gezeichnet = []; schilder = []; aktiv = []; hell = []
        layer.contents = nil
    }

    private func anhalten() {
        kernEntfernen()
        takt?.invalidate()
        takt = nil
        letzterTakt = 0
    }

    private func kernEntfernen() {
        flugKern?.bewegen(false)
        flugKern?.removeFromSuperview()
        flugKern = nil
    }

    private func ankunft(_ kern: Bild?) {
        let anteil = UniversumDrehung.anteil(offen: entfaltet)
        guard let kern, anteil > 0, kernflug != nil, !ruhig, window != nil else {
            kernEntfernen()
            return
        }
        // Feste Zeichenfläche, nur die Ansicht schrumpft mit der Projektion.
        let d = 2 * Raum.startRadius
        let ansicht = flugKern ?? KugelView(frame: CGRect(x: 0, y: 0, width: d, height: d))
        if flugKern == nil {
            flugKern = ansicht
            ansicht.imUniversum = true
            addSubview(ansicht)
            ansicht.bewegen(true)
        }
        let mass = CGFloat(kern.radius) / Raum.startRadius
        ansicht.transform = CGAffineTransform(scaleX: mass, y: mass)
        ansicht.center = kern.mitte
        ansicht.alpha = CGFloat(kern.licht * anteil)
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
            // Hubai und Apps, Server und Netz, Zugang und Schutz. Die
            // eigenen Aktivitätsringe und die Farbe der Verbindungen bleiben.
            let technik: [UIColor] = [.systemBlue, .systemPurple, .systemOrange]
            for (i,p) in orte.enumerated() where orte[p.eltern].id == "funktionen:technik" {
                if let g = Raum.familie(p.id) { farben[i] = technik[g] }
            }
            index = [:]
            for (i,p) in orte.enumerated() { index[p.id] = i }
            fokus = 0
            kamera = Kamera()
            beginn = CACurrentMediaTime()
            bildzeit = beginn
            kernflug = neu.kernflug?.antwort == nil ? nil : neu.kernflug
            entfaltet = ruhig ? 1 : (kernflug?.offen(um: bildzeit) ?? 0)
            gezeichnet = []; schilder = []; bewegung = .zero; flug = nil
        }
        aktiv = neu.aktiv
        hell = UniversumPuls.endpunkte(aktiv, index:index)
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
            kernflug = nil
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
            // Der erste DisplayLink-Zeitstempel kann vor dem ersten Bild liegen.
            bildzeit = max(bildzeit, jetzt)
            let t = max(0,min(1,(jetzt-beginn)/0.82))
            entfaltet = kernflug?.offen(um: bildzeit) ?? (t*t*(3-2*t))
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
        c.setStrokeColor(farbe.withAlphaComponent(staerke*0.12).cgColor)
        c.setLineWidth(haupt ? 4.5 : 2)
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
        guard breite > 0, !orte.isEmpty else { kernEntfernen(); return }
        schein(c,z,breite*0.84,UIColor(red:0.11,green:0.14,blue:0.39,alpha:1),0.66)
        // Hintergrundstaub ist dekorativ. Er hat weder Ziele noch Status.
        for i in 1...150 {
            let x = CGFloat((i*149)%337)/337 * bounds.width
            let y = CGFloat((i*277)%449)/449 * bounds.height
            c.setFillColor(UIColor.white.withAlphaComponent(i%5 == 0 ? 0.33 : 0.15).cgColor)
            c.fillEllipse(in:kreis(CGPoint(x:x,y:y),i%7 == 0 ? 0.92 : 0.46))
        }
        let voll = kamera.bild(orte,in:bounds.size,offen:entfaltet,
                               vorlauf: kernflug?.vorlauf(um: bildzeit) ?? 0)
        let auszug = Raum.gliedern(voll, orte:orte, fokus:fokus, aktiv:hell, zoom:kamera.zoom)
        let innen = bounds.insetBy(dx:12,dy:12)
        // Beim freien Drehen am Netzrand darf der einzige sichtbare Punkt
        // nicht aus der Übersicht herausfallen.
        let bild = auszug.contains { $0.licht > 0.18 && innen.contains($0.mitte) } ? auszug : voll
        let zu = Dictionary(uniqueKeysWithValues:bild.map { ($0.index,$0) })
        let aktivZeit: Double? = ruhig ? nil : CACurrentMediaTime()
        c.setLineCap(.round)
        c.setBlendMode(.screen)
        for b in bild where b.index > 0 {
            let ort = orte[b.index]
            guard let a = zu[ort.eltern] else { continue }
            let stark = ort.tiefe == 1
            let kraft = CGFloat(b.licht) * (stark ? 0.48 : 0.32)
            ader(c,a,b,farben[b.index],kraft,stark)
        }
        // Querverbindungen nur bei einem tatsächlichen aktuellen Aufruf.
        var pfeile = [CGRect]()
        c.saveGState()
        c.setShadow(offset:.zero, blur:4, color:UIColor.systemMint.withAlphaComponent(0.65).cgColor)
        for p in UniversumPuls.spuren(aktiv,index:index,bild:zu,zeit:aktivZeit) {
            c.setStrokeColor(UIColor.systemMint.withAlphaComponent(p.staerke).cgColor)
            c.setLineWidth(2.2)
            c.move(to:p.start); c.addLine(to:p.spitze); c.strokePath()
            c.setStrokeColor(UIColor.white.cgColor)
            c.move(to:p.links); c.addLine(to:p.spitze); c.addLine(to:p.rechts); c.strokePath()
            if let pos = p.punkt {
                schein(c,pos,14,.systemMint,0.9)
                c.setFillColor(UIColor.white.cgColor)
                c.fillEllipse(in:kreis(pos,2.4))
            }
            pfeile.append(p.pfeil)
        }
        c.restoreGState()
        c.setBlendMode(.normal)
        gezeichnet = bild.filter { bounds.insetBy(dx:-80,dy:-80).contains($0.mitte) }
        ankunft(gezeichnet.first { $0.index == 0 })
        for b in gezeichnet {
            let i = b.index, p = b.mitte, r = CGFloat(b.radius)
            let farbe = farben[i]
            c.setAlpha(CGFloat(b.licht))
            let gross = orte[i].tiefe < 2 || i == fokus
            if hell.contains(i) {
                schein(c,p,max(16,r*2.6),.systemMint,0.76)
            } else {
                schein(c,p,r*(gross ? 2.4 : 2),farbe,gross ? 0.28 : 0.16)
            }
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
        beschriften(freihalten:pfeile)
    }

    private func beschriften(freihalten pfeile: [CGRect]) {
        schilder = []
        guard entfaltet > 0.86 else { return }
        let reihe = Raum.namensfolge(gezeichnet, orte:orte, fokus:fokus)
        let ast = orte[fokus].tiefe == 2 ? orte[fokus].eltern : fokus
        let rand = bounds.insetBy(dx:6,dy:6)
        var stege = pfeile
        var ringe = hell
        if fokus != 0 { ringe.insert(fokus) }
        var kinder = 0
        for b in reihe where b.licht > 0.18 && rand.contains(b.mitte) {
            let i = b.index
            let haupt = orte[i].tiefe == 1
            if !haupt && kinder >= 3 && schilder.count >= 11 { break }
            let technik = orte[ast].id == "funktionen:technik" && !haupt
            let name = namen[i]
            let text = (name.count > 19 ? String(name.prefix(18))+"…" : name) as NSString
            let stil: [NSAttributedString.Key:Any] = [.font:UIFont.systemFont(ofSize:haupt ? 12 : 13,weight:.semibold),.foregroundColor:UIColor.white]
            let mass = text.size(withAttributes:stil)
            let w = ceil(mass.width) + (haupt ? 10 : 16)
            let box: CGRect
            if technik {
                guard let ort = Raum.technikSchild(b,breite:w,in:bounds,bild:gezeichnet,
                                                  schilder:schilder.map { $0.0 },stege:stege,ringe:ringe) else { continue }
                box = ort.box
                stege.append(ort.steg)
                farben[i].withAlphaComponent(0.82).setFill()
                UIBezierPath(roundedRect:ort.steg,cornerRadius:1).fill()
            } else {
                guard let ort = Raum.schild(b,breite:w,haupt:haupt,in:bounds,bild:gezeichnet,
                                            schilder:schilder.map { $0.0 },stege:stege,ringe:ringe) else { continue }
                box = ort.box
                stege.append(ort.steg)
                let steg = UIBezierPath()
                steg.move(to:ort.von)
                steg.addLine(to:ort.bis)
                farben[i].withAlphaComponent(0.72).setStroke()
                steg.stroke()
            }
            UIColor(red:0.025,green:0.04,blue:0.115,alpha:0.92).setFill()
            UIBezierPath(roundedRect:box,cornerRadius:haupt ? 7 : 11).fill()
            text.draw(at:CGPoint(x:box.midX-mass.width/2,y:box.midY-mass.height/2),withAttributes:stil)
            schilder.append((box,i))
            if !haupt { kinder += 1 }
        }
    }
}

/// Vom Aktivitätsring der KI zum Ring der Funktion. Ohne Bewegung bleibt der Pfeil stehen.
private struct UniversumPuls {
    let start, spitze, links, rechts: CGPoint
    let punkt: CGPoint?
    let staerke: CGFloat

    // Die Spitze zeigt die Richtung auch bei reduzierter Bewegung.
    var pfeil: CGRect {
        let x = min(spitze.x,links.x,rechts.x), y = min(spitze.y,links.y,rechts.y)
        return CGRect(x:x-2,y:y-2,width:max(spitze.x,links.x,rechts.x)-x+4,
                     height:max(spitze.y,links.y,rechts.y)-y+4)
    }

    // Die Eltern dienen der Navigation. Nur Quelle und Ziel des bereits
    // auf Gültigkeit geprüften Aufrufs tragen ein Live-Licht.
    static func endpunkte(_ aktiv: [Universum.Aufruf], index: [String:Int]) -> Set<Int> {
        var punkte = Set<Int>()
        for ruf in aktiv {
            guard let ki = index[ruf.ki], let ziel = index[ruf.werkzeug], ruf.anzahl > 0 else { continue }
            punkte.insert(ki)
            punkte.insert(ziel)
        }
        return punkte
    }

    static func spuren(_ aktiv: [Universum.Aufruf], index: [String:Int],
                       bild: [Int:UniversumRaum.Bild], zeit: Double?) -> [UniversumPuls] {
        guard !aktiv.isEmpty else { return [] }
        let phase = zeit.map { ($0 / 1.6).truncatingRemainder(dividingBy:1) }
        let staerke = CGFloat(phase.map { 0.78 - 0.16 * cos(2 * Double.pi * $0) } ?? 0.84)
        // Mehrere Tätigkeiten desselben Paars sollen die Spur nicht aufhellen.
        struct Paar: Hashable { let ki: Int; let ziel: Int }
        var paare = Set<Paar>()
        var spuren = [UniversumPuls]()
        for ruf in aktiv {
            guard let ki = index[ruf.ki], let ziel = index[ruf.werkzeug],
                  ruf.anzahl > 0, let a = bild[ki], let b = bild[ziel],
                  paare.insert(Paar(ki:ki,ziel:ziel)).inserted else { continue }
            let dx = b.mitte.x - a.mitte.x, dy = b.mitte.y - a.mitte.y
            let laenge = hypot(dx,dy)
            let von = CGFloat(a.radius) + 4, bis = laenge - CGFloat(b.radius) - 7
            // Bei überlappenden Ringen ist keine Richtung ablesbar.
            guard bis - von >= 6 else { continue }
            let x = dx / laenge, y = dy / laenge
            func ort(_ s: CGFloat) -> CGPoint { CGPoint(x:a.mitte.x+x*s, y:a.mitte.y+y*s) }
            let fluegel = min(8, bis - von)
            let fuss = ort(bis - fluegel)
            let links = CGPoint(x:fuss.x-y*fluegel*0.6, y:fuss.y+x*fluegel*0.6)
            let rechts = CGPoint(x:fuss.x+y*fluegel*0.6, y:fuss.y-x*fluegel*0.6)
            let punkt = phase.map { ort(von + (bis - von) * CGFloat($0)) }
            spuren.append(UniversumPuls(start:ort(von), spitze:ort(bis), links:links, rechts:rechts,
                                        punkt:punkt, staerke:staerke))
        }
        return spuren
    }
}
