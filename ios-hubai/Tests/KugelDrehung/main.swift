// Die echte KugelDrehung aus Hubai/Kugel.swift durchgerechnet. Start über ../kugel-drehung.test.mjs, eine Zeile „FEHLER“ heißt durchgefallen.
import Foundation
var gut = 0, schlecht = 0
func p(_ b: Bool, _ t: String) { print(b ? "ok    " : "FEHLER", t); if b { gut += 1 } else { schlecht += 1 } }
func nah(_ a: Double, _ b: Double, _ e: Double = 1e-6) -> Bool { abs(a - b) < e }
func mal(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
/// Wohin eine Stelle der Kugel gerade zeigt
func ort(_ k: KugelDrehung, _ p: SIMD3<Double>) -> SIMD3<Double> { k.achsen[0] * p.x + k.achsen[1] * p.y + k.achsen[2] * p.z }
func echt(_ k: KugelDrehung) -> Bool {
    (0..<3).allSatisfy { i in (0..<3).allSatisfy { j in nah(mal(k.achsen[i], k.achsen[j]), i == j ? 1 : 0) } }
}

// Große Kugel, Radius 95: Die Stelle unter dem Finger bleibt unter ihm, in jede Richtung
for (x, y, name) in [(60.0, 0.0, "rechts"), (-60, 0, "links"), (0, 60, "oben"), (0, -60, "unten"), (45, 45, "schräg")] {
    var k = KugelDrehung()
    k.greifen(x: 0, y: 0, radius: 95, zeit: 0)
    for i in 1...20 { k.ziehen(x: x * Double(i) / 20, y: y * Double(i) / 20, radius: 95, zeit: Double(i) / 60) }
    let da = ort(k, SIMD3(0, 0, 1)) * 95
    p(nah(da.x, x, 0.01) && nah(da.y, y, 0.01) && echt(k), "Nach \(name): Mitte liegt unter dem Finger")
}

// Kleine Kugel in der Leiste: griffig wie eine mit Radius 60, auch weit außerhalb ohne Sprung
var k = KugelDrehung()
k.greifen(x: 0, y: 0, radius: 22, zeit: 0)
k.ziehen(x: 30, y: 0, radius: 22, zeit: 0.02)
p(nah(ort(k, SIMD3(0, 0, 1)).x, 0.5, 1e-6), "Kleine Kugel: halber Griff, 30 Grad")
var vorher = k.achsen, sprung = 0.0
for i in 0...300 {
    k.ziehen(x: 30 + Double(i), y: Double(i) / 3, radius: 22, zeit: 0.02 + Double(i) / 120)
    sprung = max(sprung, acos(min(1, mal(vorher[2], k.achsen[2])))); vorher = k.achsen
}
p(sprung < 0.2 && echt(k), "Neben der Kugel weiter ohne Sprung (\(sprung))")

// Schwung: so schnell wie zuletzt gezogen, höchstens 25, und nur aus der Bewegung heraus
func wurf(_ v: Double, pause: Double = 0) -> KugelDrehung {
    var k = KugelDrehung(); k.greifen(x: 0, y: 0, radius: 60, zeit: 0)
    for i in 1...4 { k.ziehen(x: v * Double(i) / 60, y: 0, radius: 60, zeit: Double(i) / 60) }
    k.loslassen(zeit: 4.0 / 60 + pause); return k
}
p(abs(wurf(180).tempo - 3) < 0.15, "Sanft geworfen: etwa 3 rad/s (\(wurf(180).tempo))")
p(wurf(900).tempo <= 25 && wurf(900).tempo > 10, "Kräftig geworfen: schnell, höchstens 25")
p(wurf(180, pause: 0.1).tempo == 0, "Still gehalten: kein Schwung")
var getippt = KugelDrehung(); getippt.greifen(x: 5, y: 5, radius: 60, zeit: 0); getippt.loslassen(zeit: 0.05)
p(getippt.tempo == 0 && !getippt.gegriffen && getippt.achsen == KugelDrehung().achsen, "Nur berührt: nichts dreht sich")
var ruhend = KugelDrehung(); ruhend.greifen(x: 0, y: 0, radius: 60, zeit: 0); ruhend.ziehen(x: 1, y: 0, radius: 60, zeit: 2); ruhend.ziehen(x: 3, y: 0, radius: 60, zeit: 2 + 1.0 / 60); ruhend.loslassen(zeit: 2.02)
p(ruhend.tempo > 0.5, "Nach langem Halten angeschubst: Die Pause davor bremst nicht")

// Ausrollen und Aufrichten, bei 15, 30 und 60 Bildern gleich
for bilder in [15.0, 30, 60] {
    var k = wurf(300); let start = k.tempo
    for _ in 0..<Int(bilder) { k.weiter(1 / bilder) }
    p(nah(k.tempo, start * exp(-1.1), 1e-6), "Nach 1 s noch ein Drittel Schwung (\(Int(bilder)) Bilder)")
    for _ in 0..<Int(bilder * 25) { k.weiter(1 / bilder) }
    p(k.tempo == 0 && k.achsen[1].y > 0.999 && echt(k), "Nach 26 s wieder aufrecht (\(Int(bilder)) Bilder)")
}
var kopf = KugelDrehung(); kopf.greifen(x: 0, y: 0, radius: 60, zeit: 0)
for i in 1...400 { let w = Double(i) / 400 * Double.pi; kopf.ziehen(x: 0, y: -60 * sin(w / 2), radius: 60, zeit: Double(i)) ; if i == 400 { kopf.greifen(x: 0, y: 0, radius: 60, zeit: 500); kopf.ziehen(x: 0, y: -60, radius: 60, zeit: 501) } }
kopf.loslassen(zeit: 600); let tief = kopf.achsen[1].y
for _ in 0..<900 { kopf.weiter(1.0 / 30) }
p(tief < -0.9 && kopf.achsen[1].y > 0.999 && echt(kopf), "Auch vom Kopf stellt sie sich wieder auf (vorher \(tief))")

// Lange gedreht: keine Verzerrung durch Rundung. Kaputte Werte ändern nichts.
var lang = KugelDrehung(); lang.greifen(x: 0, y: 0, radius: 60, zeit: 0)
for i in 1...20000 { lang.ziehen(x: 50 * sin(Double(i) / 7), y: 50 * cos(Double(i) / 11), radius: 60, zeit: Double(i) / 60) }
p(echt(lang), "Nach 20.000 Bewegungen noch eine saubere Drehung")
var fern = KugelDrehung(); fern.ziehen(x: 10, y: 0, radius: 60, zeit: 1); fern.loslassen(zeit: 1); fern.weiter(0); fern.weiter(-1)
p(fern.achsen == KugelDrehung().achsen, "Ohne Griff bewegt Ziehen nichts")
let s = lang.spalten
p(s.count == 3 && (0..<3).allSatisfy { i in (0..<3).allSatisfy { j in nah(Double(s[i][j]), lang.achsen[j][i], 1e-5) } }, "Die Zeichnung bekommt die umgekehrte Drehung")
print(gut, "ok,", schlecht, "Fehler"); exit(schlecht == 0 ? 0 : 1)
