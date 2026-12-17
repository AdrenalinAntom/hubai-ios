// Für ein iOS-XCTest-Ziel mit der Hubai-App als Host (iOS 16+).
// Kein Netz, keine Zwischenablage. Verändert jeweils genau ein sichtbares Zeichen.
import XCTest
import SwiftUI
@testable import Hubai

final class AntwortUmbruchTests: XCTestCase {
    @MainActor
    func testUmbruch() throws {
        let stil = ChatStil.aus([:], akzent: .blue, hintergrund: .white, hell: true)
        for breite in [320, 390, 430] {
            for schrift in [DynamicTypeSize.large, .accessibility5] {
                for live in [false, true] {
                    @MainActor func bild(_ text: String) throws -> [UInt32] {
                        let inhalt = AntwortInhalt(text: text, stil: stil, aktionen: ChatAktionen(), live: live)
                            .monospacedDigit().antwortBlase(stil).padding(.horizontal, 16)
                            .frame(width: CGFloat(breite))
                            .environment(\.dynamicTypeSize, schrift)
                        let bild = try XCTUnwrap(ImageRenderer(content: inhalt).cgImage)
                        XCTAssertEqual(bild.width, breite)
                        let kontext = try XCTUnwrap(CGContext(data: nil, width: bild.width, height: bild.height,
                            bitsPerComponent: 8, bytesPerRow: bild.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                        kontext.draw(bild, in: CGRect(x: 0, y: 0, width: CGFloat(bild.width), height: CGFloat(bild.height)))
                        let daten = try XCTUnwrap(kontext.data).assumingMemoryBound(to: UInt32.self)
                        return Array(UnsafeBufferPointer(start: daten, count: bild.width * bild.height))
                    }

                    // Wo ändert sich das Bild, wenn die markierte Ziffer wechselt?
                    @MainActor func lage(_ muster: String) throws -> CGRect {
                        let a = try bild(muster.replacingOccurrences(of: "#", with: "2"))
                        let b = try bild(muster.replacingOccurrences(of: "#", with: "5"))
                        XCTAssertEqual(a.count, b.count)
                        var ort = CGRect.null
                        for i in 0..<min(a.count, b.count) where a[i] != b[i] {
                            ort = ort.union(CGRect(x: CGFloat(i % breite), y: CGFloat(i / breite), width: 1, height: 1))
                        }
                        XCTAssertFalse(ort.isNull, "Zeichen fehlt bei \(breite), \(schrift), live \(live)")
                        XCTAssertGreaterThanOrEqual(ort.minX, 30)
                        XCTAssertLessThanOrEqual(ort.maxX, CGFloat(breite - 54))
                        XCTAssertGreaterThanOrEqual(ort.minY, 10)
                        XCTAssertLessThanOrEqual(ort.maxY, CGFloat(a.count / breite - 10))
                        return ort
                    }

                    let lang = String(repeating: "x", count: 120)
                    let code = "```swift\n  #\(lang)2\n\n\t<&>\n```"
                    let anfang = try lage(code)
                    let ende = try lage(code.replacingOccurrences(of: "#\(lang)2", with: "2\(lang)#"))
                    XCTAssertGreaterThan(ende.minY, anfang.maxY)

                    let kurz = "|A|B|\n|---|---|\n"
                    let links = try lage(kurz + "|#|2|")
                    let rechts = try lage(kurz + "|2|#|")
                    if schrift == .large {
                        XCTAssertGreaterThan(rechts.minX, links.maxX)
                        XCTAssertEqual(links.minY, rechts.minY, accuracy: 2)
                    } else {
                        XCTAssertGreaterThan(rechts.minY, links.maxY)
                    }

                    let kopf = "|A|A||\n|---|---|---|\n"
                    let oben = try lage(kopf + "|#|**\(lang)2**|3|4|")
                    let mitte = try lage(kopf + "|2|**\(lang)#**|3|4|")
                    let unten = try lage(kopf + "|2|**\(lang)2**|3|#|")
                    XCTAssertGreaterThan(mitte.minY, oben.maxY)
                    XCTAssertGreaterThan(unten.minY, mitte.maxY)
                }
            }
        }
    }
}
