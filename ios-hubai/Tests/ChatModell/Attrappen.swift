// Nur so viel iOS, dass das echte ChatModell ohne iPhone läuft. Wer es startet: ../chat-modell.test.mjs
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T; init(wrappedValue: T) { self.wrappedValue = wrappedValue } }
struct Color { static let red = Color(), orange = Color(), green = Color() }
struct Animation { static func spring(response: Double, dampingFraction: Double) -> Animation { .init() }; static func easeOut(duration: Double) -> Animation { .init() } }
func withAnimation<R>(_ a: Animation? = nil, _ f: () throws -> R) rethrows -> R { try f() }
struct UIBackgroundTaskIdentifier: Equatable { let n: Int; static let invalid = UIBackgroundTaskIdentifier(n: 0) }
final class UIApplication { static let shared = UIApplication(); func beginBackgroundTask(_ h: @escaping () -> Void) -> UIBackgroundTaskIdentifier { .init(n: 1) }; func endBackgroundTask(_ i: UIBackgroundTaskIdentifier) {} }
final class UIImpactFeedbackGenerator { enum S { case light, medium }; init(style: S) {}; func impactOccurred() {} }
final class UINotificationFeedbackGenerator { enum S { case success, error, warning }; func notificationOccurred(_ s: S) {} }
final class UISelectionFeedbackGenerator { func selectionChanged() {} }
final class Vorleser { static let shared = Vorleser(); func stopp() {} }
struct LiveSchirm: Equatable { init?(_ r: Any?) { return nil } }
struct Zeichen: Equatable { let id: String; init?(_ r: Any?, wege: [String: String]) { guard let j = r as? [String: Any], let i = j["id"] as? String, wege[i] != nil else { return nil }; id = i }; static func wege(_ r: Any?) -> [String: String] { r as? [String: String] ?? [:] } }
struct ProjektInfo: Equatable { let id: String, name: String; init?(_ r: Any?) { guard let j = r as? [String: Any], let i = j["id"] as? String else { return nil }; id = i; name = j["name"] as? String ?? "" } }
struct ChatFreigabe: Identifiable, Equatable { let id: String, status: String, satz: String, aufgabe: String, gut: Bool; var wartet: Bool { status == "wartet" }; var offen: Bool { wartet || status == "ja" }
  init(_ j: [String: Any]) { id = j["id"] as? String ?? ""; status = j["status"] as? String ?? ""; satz = ""; aufgabe = j["aufgabe"] as? String ?? ""; gut = j["gut"] as? Bool ?? true } }
enum ChatParser { static func klartext(_ t: String) -> String { t } }
extension Notification { }
enum HubaiAPI {
  nonisolated(unsafe) static var antwort: (String, [String: Any]) async throws -> [String: Any] = { _, _ in [:] }
  static func post(_ t: String, _ d: [String: Any], frist: TimeInterval = 30) async throws -> [String: Any] { try await antwort(t, d) }
  static func entsperren(grund: String) async -> Bool { false }
}
@MainActor enum Ansage { static var gesagt: [String] = []; static func sagen(_ t: String) { gesagt.append(t) } }   // `neues` kommt aus dem Original
func CFGetTypeID(_ n: NSNumber) -> Int { CFBooleanGetTypeID() }
func CFBooleanGetTypeID() -> Int { 1 }
