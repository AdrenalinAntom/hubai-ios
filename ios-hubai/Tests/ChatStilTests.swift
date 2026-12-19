// Für ein iOS-Testziel mit Hubai als Host. UIHostingController berücksichtigt auch UITextView.
import XCTest
import SwiftUI
@testable import Hubai

final class ChatStilTests: XCTestCase {
    func testFragenSprung() {
        let karte = "[[frage: Farbe? | Rot | Blau ]]"
        XCTAssertEqual(FragenSprung.titel("Einleitung\n\(karte)\n[[frage:Weiter?|Ja|Nein]]"), ["Farbe?", "Weiter?"])
        for fall in ["Frage?", "Beispiel: \(karte)", "«\(karte)»", "xx\n" + String(repeating: "~", count: 3) + "\n\(karte)\n~~~",
                     "[[zahlung:1|Ziel|12]]\n\(karte)", "[[frage:Ohne Auswahl]]", "[[frage:|Ja|Nein]]",
                     "[[frage:Farbe?|Rot|]]", "[[frage:Unfertig", "\(karte) \(karte)",
                     "Technisch\nEinzelheiten\n\(karte)"] {
            XCTAssertTrue(FragenSprung.titel(fall).isEmpty, fall)
        }
    }

    @MainActor
    func testOeffnen() {
        func lesen(_ daten: [String: Any]) -> ChatStil {
            return ChatStil.aus(daten, akzent: .blue, hintergrund: .white, hell: true)
        }
        XCTAssertNil(lesen([:]).faktor)
        XCTAssertFalse(lesen(["neu": true]).eckig)
        for wert: Any in [NSNull(), 1, true, ["gross"], ["eckig"], "falsch"] {
            let a = lesen(["neu": true, "chat_stil": wert, "chat_groesse": "gross"])
            XCTAssertFalse(a.eckig)
            XCTAssertEqual(a.faktor, 1.17)
            let b = lesen(["neu": true, "chat_stil": "eckig", "chat_groesse": wert])
            XCTAssertTrue(b.eckig)
            XCTAssertNil(b.faktor)
        }
        XCTAssertFalse(lesen(["neu": NSNumber(value: 1), "chat_stil": "eckig"]).eckig)
        let alt = lesen(["neu": false, "chat_stil": "eckig", "chat_groesse": "klein"])
        XCTAssertNil(alt.faktor)
        XCTAssertFalse(alt.eckig)
    }

    @MainActor
    func testAntwortHoehen() {
        let lang = String(repeating: "Worte mit **Fett** und *Kursiv*. ", count: 8)
        for breite: CGFloat in [320, 390] {
            for form in ["rund", "eckig"] {
                for live in [true, false] {
                    for text in ["A", lang, "- " + lang, "1. " + lang, "> " + lang] {
                        var vorher: [CGFloat] = []
                        for kategorie in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
                            let traits = UITraitCollection(preferredContentSizeCategory: kategorie)
                            var hoehen: [CGFloat] = []
                            traits.performAsCurrent {
                                for name in ["klein", "normal", "gross"] {
                                    let stil = ChatStil.aus(["neu": true, "chat_stil": form, "chat_groesse": name],
                                        akzent: .blue, hintergrund: .white, hell: true)
                                    XCTAssertEqual(stil.eckig, form == "eckig")
                                    let antwort = AntwortInhalt(text: text, stil: stil, aktionen: ChatAktionen(), live: live)
                                        .antwortBlase(stil).padding(.horizontal, 16)
                                        .environment(\.dynamicTypeSize, kategorie == .large ? .large : .accessibility5)
                                    let host = UIHostingController(rootView: antwort)
                                    let mass = host.sizeThatFits(in: CGSize(width: breite, height: 100000))
                                    XCTAssertLessThanOrEqual(mass.width, breite)
                                    XCTAssertGreaterThan(mass.height, 20)
                                    hoehen.append(mass.height)
                                }
                            }
                            XCTAssertLessThan(hoehen[0], hoehen[1])
                            XCTAssertLessThan(hoehen[1], hoehen[2])
                            for (klein, gross) in zip(vorher, hoehen) { XCTAssertLessThan(klein, gross) }
                            vorher = hoehen
                        }
                    }
                }
            }
        }
    }
}
