import Foundation

/// Eine Welt für Zeichnung, Tiefenfolge und Treffer. Nur Geometrie, keine Kataloginhalte.
enum UniversumRaum {
    typealias V = SIMD3<Double>
    static let startRadius: CGFloat = 92
    static let fuss: CGFloat = 56

    /// Eine Zeitbasis für den Kern in der Ladeansicht und im ersten Raumbild.
    /// Erst mit der bestätigten Antwort dürfen sich die Äste öffnen.
    struct Kernflug: Equatable {
        let start: Double
        private(set) var antwort: Double?

        init(start: Double) { self.start = start }

        mutating func ankommen(um jetzt: Double) {
            if antwort == nil { antwort = max(start, jetzt) }
        }

        private func glatt(_ wert: Double) -> Double {
            let t = min(1, max(0, wert))
            return t*t*(3-2*t)
        }

        func offen(um jetzt: Double) -> Double {
            guard let antwort else { return 0 }
            return glatt((jetzt-antwort)/0.82)
        }

        // Bei längerer Wartezeit schon bis zu sieben Punkte der späteren
        // Verkleinerung vorwegnehmen. Beim Empfang weich abbremsen.
        func vorlauf(um jetzt: Double) -> Double {
            let bis = min(jetzt, antwort ?? jetzt)
            guard bis > start + 0.12 else { return 0 }
            let t = bis-(start+0.12)
            let nachlauf = 0.05 * (1-exp(-(jetzt-bis)/0.05))
            return 7 * glatt((t+nachlauf)/0.48)
        }
    }

    static func ankunft(in feld: CGRect, oben: CGFloat, unten: CGFloat) -> CGPoint {
        CGPoint(x: feld.midX, y: feld.midY + (oben + 48 - unten - fuss) / 2)
    }

    struct Ort {
        let id: String
        let eltern: Int
        let tiefe: Int
        let punkt: V
        var vorschau = true
    }
    struct Bild {
        let index: Int
        let mitte: CGPoint
        let radius: Double
        let abstand: Double
        let licht: Double
    }

    // Feste Plätze innerhalb von Technik. Die Gruppen sind keine weiteren
    // Knoten. Nur tatsächlich im Katalog vorhandene Einträge erscheinen.
    private static let technik: [String:(gruppe:Int, stelle:Int)] = {
        let gruppen = [
            ["stand","app_einstellungen","aktualisieren","verbrauch","protokoll","app"],
            ["server_stand","befehl","github","deploy_key","dns","dyndns","proxmox"],
            ["geheimnis","secret_setzen","eintrag_setzen","eintrag_loeschen",
             "hauptpasswort_setzen","hauptpasswort_vergessen","sperren"]
        ]
        var index = [String:(Int,Int)]()
        for (g, ids) in gruppen.enumerated() {
            for (j, id) in ids.enumerated() { index["tool:" + id] = (g,j) }
        }
        return index
    }()

    static func familie(_ id: String) -> Int? { technik[id]?.gruppe }

    private static func technikOrt(_ g: Int, _ j: Int) -> V {
        let a = [Double.pi/2, 7*Double.pi/6, -Double.pi/6][g]
        let mitte = V(0.39*cos(a),0.39*sin(a),[0.01,-0.05,0.05][g])
        if j == 6 { return mitte }
        let b = a + Double(j)*Double.pi/3 + 0.49 + Double(g)*0.18
        let z = [0.7,-0.5,0.93,-0.92,0.4,-0.31][j] * (g == 1 ? -1.0 : 1.0)
        return mitte + V(0.168*cos(b),0.168*sin(b),0.19*z)
    }

    /// Die Plätze bleiben beim Ausblenden einzelner Äste frei. x/y bezeichnen
    /// das Startbild, z die Tiefe. Die Kamera kann alle Achsen frei drehen.
    static func orte(_ aeste: [(id: String, kinder: [String])]) -> [Ort] {
        let mitte = Ort(id: "hubai", eltern: 0, tiefe: 0, punkt: .zero)
        let plaetze: [String: V] = [
            "ki:chatgpt": V(-0.79, 1.13, 0.18), "ki:gemini": V(-0.04, 1.20, -0.72),
            "ki:claude": V(0.77, 1.12, -0.21), "apps": V(0.86, 0.50, 0.31),
            "skills": V(-0.87, 0.46, 0.24), "tools": V(0.53, -0.36, -0.24),
            "funktionen:projekte": V(0.02, 0.65, 0.37),
            "funktionen:alltag": V(-0.78, -0.15, 0.17), "funktionen:ablage": V(0.75, -0.11, 0.09),
            "funktionen:geraete": V(-0.87, -0.75, -0.18), "funktionen:medien": V(-0.06, -0.62, 0.13),
            "funktionen:geld": V(0.84, -0.73, -0.24), "funktionen:wissen": V(-0.57, -1.27, 0.19),
            "funktionen:technik": V(0.53, -1.26, -0.31), "funktionen:weitere": V(0.0, -1.32, 0.08)
        ]
        var alle = [mitte]
        for (i, ast) in aeste.enumerated() {
            let a = Double(i) * 2.39996323
            let p = plaetze[ast.id] ?? V(cos(a)*0.7, sin(a)*0.8, cos(a*2)*0.3)
            let platz = V(p.x*(1-p.z/3.4), p.y*(1-p.z/3.4), p.z)
            let winkel = atan2(p.y,p.x)
            let eltern = alle.count
            alle.append(Ort(id: ast.id, eltern: 0, tiefe: 1, punkt: platz))
            var angedeutet = Set<Int>()
            for (j, id) in ast.kinder.enumerated() {
                if ast.id == "funktionen:technik", let fach = technik[id] {
                    let ort = platz + technikOrt(fach.gruppe, fach.stelle)
                    alle.append(Ort(id: id, eltern: eltern, tiefe: 2, punkt: ort,
                                    vorschau: angedeutet.insert(fach.gruppe).inserted))
                    continue
                }
                let t = (Double(j) + 0.5) / Double(ast.kinder.count)
                let y = 1 - 2*t
                let r = sqrt(max(0, 1-y*y))
                let a = Double(j) * 2.39996323 + winkel
                let v = V(cos(a)*r*0.37, y*0.39, sin(a)*r*0.45)
                let groesse = 0.72 + 0.28 * Double((j*37 + 3) % 17) / 16
                let n = ast.kinder.count
                let probe = n <= 3 || (j+1)*3/n != j*3/n
                alle.append(Ort(id: id, eltern: eltern, tiefe: 2, punkt: platz + v * groesse, vorschau: probe))
            }
        }
        return alle
    }

    /// Sicht und Treffer verwenden denselben Ausschnitt. Bei freiem Zoom
    /// erscheinen die Blätter stufenlos. Laufende Aufrufe bleiben unverändert.
    static func gliedern(_ bild: [Bild], orte: [Ort], fokus: Int, aktiv: Set<Int>, zoom: Double) -> [Bild] {
        let ast = orte[fokus].tiefe == 2 ? orte[fokus].eltern : fokus
        let naehe = min(1, max(0, (zoom - 1.08) / 0.55))
        let haupt = bild.filter { orte[$0.index].tiefe < 2 }
        return bild.compactMap { b in
            let ort = orte[b.index]
            guard ort.tiefe == 2, !aktiv.contains(b.index), b.index != fokus else { return b }
            let offen = ast == 0 || ort.eltern == ast ? naehe : min(1, max(0, zoom - 2.2))
            if offen == 1 { return b }
            let frei = ort.vorschau && !haupt.contains {
                hypot(b.mitte.x - $0.mitte.x, b.mitte.y - $0.mitte.y) < CGFloat($0.radius + 9)
            }
            let licht = b.licht * (offen + (frei ? 0.55 * (1 - offen) : 0))
            guard licht > 0.02 else { return nil }
            return Bild(index: b.index, mitte: b.mitte, radius: b.radius, abstand: b.abstand, licht: licht)
        }
    }

    struct Kamera {
        var ziel = V.zero
        var zoom = 1.0
        private(set) var rechts = V(1,0,0)
        private(set) var oben = V(0,1,0)
        private(set) var vorne = V(0,0,1)

        private func mal(_ a: V, _ b: V) -> Double { a.x*b.x + a.y*b.y + a.z*b.z }
        private func kreuz(_ a: V, _ b: V) -> V {
            V(a.y*b.z-a.z*b.y, a.z*b.x-a.x*b.z, a.x*b.y-a.y*b.x)
        }
        private func norm(_ a: V) -> V { a / sqrt(max(1e-12, mal(a,a))) }

        // Drehung um die momentanen Bildschirmachsen. Kein Sprung am Pol.
        mutating func drehen(_ dx: Double, _ dy: Double) {
            guard dx.isFinite, dy.isFinite else { return }
            let r = rechts * cos(dx) + vorne * sin(dx)
            let n = vorne * cos(dx) - rechts * sin(dx)
            rechts = norm(r)
            oben = norm(oben * cos(dy) - n * sin(dy))
            vorne = norm(kreuz(rechts, oben))
            oben = kreuz(vorne, rechts)
        }

        static func einheit(_ s: CGSize) -> Double {
            max(1, min(Double(s.width)*0.39, Double(s.height)*0.29))
        }

        /// Den Weltpunkt in der Fokusebene unter dem Finger verankern.
        mutating func vergroessern(_ faktor: Double, bei p: CGPoint, in s: CGSize) {
            guard faktor.isFinite, faktor > 0, p.x.isFinite, p.y.isFinite else { return }
            let gross = min(7.5, max(0.72, zoom*faktor))
            let x = Double(p.x - s.width/2), y = Double(s.height/2 - p.y)
            let verschiebung = (rechts*x + oben*y) * ((1/zoom - 1/gross) / Self.einheit(s))
            let neu = ziel + verschiebung
            if mal(neu,neu) < 3.61 { ziel = neu }
            if gross < 1 && gross < zoom {
                ziel *= max(0,(gross-0.72)/(min(1,zoom)-0.72))
            }
            zoom = gross
        }

        func sichtbar(_ orte: [Ort], in s: CGSize) -> Bool {
            let rahmen = CGRect(origin:.zero,size:s).insetBy(dx:12,dy:12)
            return bild(orte,in:s).contains { $0.licht > 0.18 && rahmen.contains($0.mitte) }
        }

        mutating func zoomen(_ faktor: Double, bei p: CGPoint, in s: CGSize, orte: [Ort]) {
            var neu = self
            neu.vergroessern(faktor, bei:p, in:s)
            // Herauszoomen bleibt auch nach einer unterbrochenen Fahrt immer möglich.
            if neu.zoom < zoom || neu.sichtbar(orte,in:s) { self = neu }
        }

        mutating func wischen(_ dx: Double, _ dy: Double, in s: CGSize, orte: [Ort]) -> Bool {
            var neu = self
            neu.drehen(dx,dy)
            guard neu.sichtbar(orte,in:s) else { return false }
            self = neu
            return true
        }

        func bild(_ orte: [Ort], in s: CGSize, offen: Double = 1, vorlauf: Double = 0) -> [Bild] {
            let einheit = Self.einheit(s)
            let entfernung = 3.4 / zoom
            var punkte = [Bild]()
            for (i, ort) in orte.enumerated() {
                let ausdehnung = ort.tiefe == 2 ? min(1,max(0, (offen-0.18)/0.82)) : offen
                let v = ort.punkt * ausdehnung - ziel
                let abstand = entfernung - mal(v,vorne)
                guard abstand > 0.16 else { continue }
                let mass = 3.4 / abstand
                let x = Double(s.width/2) + einheit*mass*mal(v,rechts)
                let y = Double(s.height/2) - einheit*mass*mal(v,oben)
                let radius: Double
                switch ort.tiefe {
                case 0: radius = min(76, max(15, 31*pow(mass,0.64))) + (1-offen)*(Double(startRadius)-31-vorlauf)
                case 1: radius = min(31, max(8, 14*pow(mass,0.67)))
                default: radius = min(20, max(1.7, 3.5*pow(mass,0.92)))
                }
                let nah = min(1, (abstand-0.16)/0.23)
                let hell = min(1, max(0.27, 0.77 + (entfernung-abstand)*0.62))
                let licht = nah * (ort.tiefe == 0 ? 1 : hell * ausdehnung)
                guard licht > 0.02 else { continue }
                punkte.append(Bild(index: i, mitte: CGPoint(x:x,y:y), radius:radius,
                                    abstand:abstand, licht:licht))
            }
            return punkte.sorted { $0.abstand == $1.abstand ? $0.index < $1.index : $0.abstand > $1.abstand }
        }
    }

    /// Nur die Auswahl öffnet einen Ast für Namen. Die Hauptnamen behalten
    /// auch beim Wechsel der Tiefenfolge ihre feste Reihenfolge im Katalog.
    static func namensfolge(_ bild: [Bild], orte: [Ort], fokus: Int) -> [Bild] {
        let ast = orte[fokus].tiefe == 2 ? orte[fokus].eltern : fokus
        let haupt = bild.filter { orte[$0.index].tiefe == 1 && $0.index != fokus }
                        .sorted { $0.index < $1.index }
        guard ast != 0 else { return haupt }
        var reihe = bild.filter { $0.index == fokus } + haupt
        reihe += bild.reversed().filter { $0.index != fokus && orte[$0.index].eltern == ast }
        return reihe
    }

    struct Schild {
        let box, steg: CGRect
        let von, bis: CGPoint
    }

    private static let schraeg: [(CGFloat,CGFloat)] = [CGFloat.pi/4, CGFloat.pi/8, 3 * CGFloat.pi/8]
        .map { (cos($0),sin($0)) }

    /// Technik behält ihre kurzen, geraden Zuordnungen in den drei Gruppen.
    static func technikSchild(_ b: Bild, breite w: CGFloat, in feld: CGRect, bild: [Bild],
                              schilder: [CGRect], stege: [CGRect], ringe: Set<Int> = []) -> Schild? {
        schild(b, breite:w, haupt:false, in:feld, bild:bild, schilder:schilder, stege:stege, ringe:ringe)
    }

    /// Jede Beschriftung muss mit ihrem Knoten verbunden bleiben. Auch
    /// kleine Vorschaupunkte und die Stege anderer Namen bleiben frei.
    static func schild(_ b: Bild, breite w: CGFloat, haupt: Bool, in feld: CGRect, bild: [Bild],
                       schilder: [CGRect], stege: [CGRect], ringe: Set<Int> = []) -> Schild? {
        let rand = feld.insetBy(dx:6,dy:6)
        guard w <= rand.width, b.licht > 0.18, rand.contains(b.mitte),
              treffer(b.mitte,bild,in:feld) == b.index,
              let pos = bild.firstIndex(where:{ $0.index == b.index }),
              !bild.dropFirst(pos+1).contains(where:{
                  hypot(b.mitte.x-$0.mitte.x,b.mitte.y-$0.mitte.y) <= CGFloat($0.radius)
              }) else { return nil }
        let x = b.mitte.x, y = b.mitte.y, r = CGFloat(b.radius)
        let kreise = bild.compactMap { p -> CGRect? in
            guard p.index != b.index else { return nil }
            let radius = CGFloat(p.radius) + (ringe.contains(p.index) ? 5 : 1)
            return CGRect(x:p.mitte.x-radius,y:p.mitte.y-radius,width:2*radius,height:2*radius)
        }
        func passt(_ box: CGRect, _ steg: CGRect) -> Bool {
            guard rand.contains(box) else { return false }
            let aussen = box.insetBy(dx:-3,dy:-3)
            return !schilder.contains { aussen.intersects($0) || steg.intersects($0) }
                && !stege.contains { aussen.intersects($0) || steg.intersects($0) }
                && !kreise.contains { box.intersects($0) || steg.intersects($0) }
        }
        let h: CGFloat = haupt ? 20 : 25
        let ecke: CGFloat = haupt ? 6 : 10
        let seiten: [CGFloat] = haupt ? [0,-4,4] : [0]
        let abstaende: [CGFloat] = haupt ? [7,13,20,27,34,41,49] : [7,16,26,12,21,32]
        for abstand in abstaende {
            for anteil: CGFloat in [0.5,0.2,0.8,0.36,0.64] {
                let links = max(rand.minX,min(rand.maxX-w,x-w*anteil))
                if x-links < ecke || links+w-x < ecke { continue }
                for d: CGFloat in [1,-1] {
                    let kante = y+d*(r+abstand)
                    let box = CGRect(x:links,y:d==1 ? kante : kante-h,width:w,height:h)
                    let steg = CGRect(x:x-1,y:d==1 ? y+r : kante,width:2,height:abstand)
                    if passt(box,steg) {
                        return Schild(box:box,steg:steg,von:CGPoint(x:x,y:y+d*r),bis:CGPoint(x:x,y:kante))
                    }
                }
            }
            for d: CGFloat in [1,-1] {
                let kante = x+d*(r+abstand)
                let steg = CGRect(x:d==1 ? x+r : kante,y:y-1,width:abstand,height:2)
                for versatz in seiten {
                    let box = CGRect(x:d==1 ? kante : kante-w,y:y-h/2+versatz,width:w,height:h)
                    if passt(box,steg) {
                        return Schild(box:box,steg:steg,von:CGPoint(x:x+d*r,y:y),bis:CGPoint(x:kante,y:y))
                    }
                }
            }
            // Zwischen dicht stehenden Nachbarn auch schräg ausweichen.
            // Das ganze Rechteck um die Linie bleibt für sie reserviert.
            guard haupt, abstand >= 13 else { continue }
            for dx: CGFloat in [1,-1] {
                for dy: CGFloat in [1,-1] {
                    for (cosinus,sinus) in schraeg {
                        let u = dx*cosinus, v = dy*sinus
                        let von = CGPoint(x:x+u*r, y:y+v*r)
                        let bis = CGPoint(x:von.x+u*abstand, y:von.y+v*abstand)
                        let box = CGRect(x:bis.x+(dx > 0 ? -4 : 4-w), y:bis.y+(dy > 0 ? -4 : 4-h),
                                         width:w, height:h)
                        let steg = CGRect(x:min(von.x,bis.x)-1, y:min(von.y,bis.y)-1,
                                          width:abs(von.x-bis.x)+2, height:abs(von.y-bis.y)+2)
                        if passt(box,steg) { return Schild(box:box,steg:steg,von:von,bis:bis) }
                    }
                }
            }
        }
        return nil
    }

    /// Erst sichtbare Oberflächen von vorn nach hinten, dann der nächste
    /// Mittelpunkt innerhalb der vergrößerten Tippfläche.
    static func treffer(_ p: CGPoint, _ bild: [Bild], in rahmen: CGRect, schilder: [CGRect] = []) -> Int? {
        guard rahmen.contains(p) else { return nil }
        var beste: Int?
        var kleinster = Double.infinity
        for i in bild.indices.reversed() {
            let b = bild[i]
            guard b.licht > 0.12 else { continue }
            let d = Double(hypot(p.x-b.mitte.x, p.y-b.mitte.y))
            if d <= b.radius { return b.index }
            guard rahmen.contains(b.mitte), d <= max(b.radius+5,22), d < kleinster,
                  !schilder.contains(where: { $0.contains(b.mitte) }) else { continue }
            let verdeckt = bild.dropFirst(i+1).contains { v in
                Double(hypot(v.mitte.x-b.mitte.x,v.mitte.y-b.mitte.y)) <= v.radius
            }
            if !verdeckt { kleinster = d; beste = b.index }
        }
        return beste
    }
}
