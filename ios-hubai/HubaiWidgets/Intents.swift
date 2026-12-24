import Foundation
// Einstellungen der Widgets (lange drücken → Widget bearbeiten) und Knöpfe in den Widgets.
// Antonius 26.11.: „dass sie alle einstellbar sind … statt der Heizung auf was anderes“
import AppIntents
import WidgetKit

// MARK: Geräte aus Home Assistant (über hubai)

struct GeraetEntity: AppEntity {
    let id: String
    let name: String
    let art: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Gerät"
    static let defaultQuery = GeraetQuery()
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(GeraetEntity.artName(art))")
    }
    static func artName(_ a: String) -> String {
        ["light": "Licht", "climate": "Heizung", "vacuum": "Sauger", "switch": "Schalter", "fan": "Ventilator", "scene": "Szene", "script": "Ablauf", "media_player": "Musik", "cover": "Rollo"][a] ?? a
    }
    init(id: String, name: String, art: String) { self.id = id; self.name = name; self.art = art }
    init(_ g: WGeraet) { self.init(id: g.geraet, name: g.name, art: g.art) }
}

struct GeraetQuery: EntityQuery {
    init() {}
    func entities(for identifiers: [GeraetEntity.ID]) async throws -> [GeraetEntity] {
        let d = await Hubai.laden()
        return identifiers.map { id in d.geraet(id).map { GeraetEntity($0) } ?? GeraetEntity(id: id, name: id, art: String(id.split(separator: ".").first ?? "")) }
    }
    func suggestedEntities() async throws -> [GeraetEntity] {
        let rang = ["climate", "light", "vacuum", "switch", "scene", "fan", "cover", "media_player", "script"]
        let liste: [WGeraet] = (await Hubai.laden()).zuhause ?? []
        func platz(_ g: WGeraet) -> Int { rang.firstIndex(of: g.art) ?? 99 }
        let sortiert = liste.sorted { a, b in platz(a) != platz(b) ? platz(a) < platz(b) : a.name < b.name }
        return sortiert.map { GeraetEntity($0) }
    }
}

// MARK: Einstellungen je Widget

struct KnopfKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hubai-Knopf"
    static let description = IntentDescription("Was der Knopf öffnet.")
    @Parameter(title: "Aktion", default: .sprechen) var aktion: HubaiAktion
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

enum KalenderAnsichtArt: String, AppEnum {
    case heute, naechste, monat
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ansicht"
    static let caseDisplayRepresentations: [KalenderAnsichtArt: DisplayRepresentation] = [
        .heute: "Heute", .naechste: "Nächste Termine", .monat: "Monat",
    ]
}
struct KalenderKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Kalender"
    @Parameter(title: "Ansicht", default: .naechste) var ansicht: KalenderAnsichtArt
    @Parameter(title: "Aufgaben mit Datum zeigen", default: true) var aufgaben: Bool
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

enum AufgabenListe: String, AppEnum {
    case heute, alle, einkaufen
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Liste"
    static let caseDisplayRepresentations: [AufgabenListe: DisplayRepresentation] = [
        .heute: "Für heute", .alle: "Alle offenen", .einkaufen: "Einkaufsliste",
    ]
}
struct AufgabenKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Aufgaben"
    @Parameter(title: "Liste", default: .heute) var liste: AufgabenListe
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}
struct EinkaufKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Einkaufsliste"
    @Parameter(title: "Mengen zeigen", default: true) var mengen: Bool
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

struct ZuhauseKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Zuhause"
    static let description = IntentDescription("Bis zu vier Geräte. Leer lassen: Heizung und Lichter.")
    @Parameter(title: "Gerät 1") var geraet1: GeraetEntity?
    @Parameter(title: "Gerät 2") var geraet2: GeraetEntity?
    @Parameter(title: "Gerät 3") var geraet3: GeraetEntity?
    @Parameter(title: "Gerät 4") var geraet4: GeraetEntity?
    init() {}
    func perform() async throws -> some IntentResult { .result() }
    var ids: [String] { [geraet1, geraet2, geraet3, geraet4].compactMap { $0?.id } }
}

enum KontoWert: String, AppEnum {
    case stand, ausgaben, beides
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Anzeige"
    static let caseDisplayRepresentations: [KontoWert: DisplayRepresentation] = [
        .stand: "Kontostand", .ausgaben: "Ausgaben im Monat", .beides: "Beides",
    ]
}
struct KontoKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Konto"
    @Parameter(title: "Anzeige", default: .beides) var wert: KontoWert
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

enum ProjekteWas: String, AppEnum {
    case projekte, mitteilungen, fristen
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Inhalt"
    static let caseDisplayRepresentations: [ProjekteWas: DisplayRepresentation] = [
        .projekte: "Projekte & Entscheidungen", .mitteilungen: "Mitteilungen", .fristen: "Vertrags-Fristen",
    ]
}
struct LageKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Hubai-Lage"
    @Parameter(title: "Inhalt", default: .projekte) var was: ProjekteWas
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

struct FragenKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Rückfragen"
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

enum KurzWert: String, AppEnum {
    case hubai, termin, aufgaben, einkauf, geraet, mitteilungen, fragen, entscheidungen, konto
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Wert"
    static let caseDisplayRepresentations: [KurzWert: DisplayRepresentation] = [
        .hubai: "Hubai-Knopf (sprechen)", .termin: "Nächster Termin", .aufgaben: "Aufgaben heute", .einkauf: "Einkaufsliste",
        .geraet: "Gerät (Heizung, Licht, Sauger …)", .mitteilungen: "Ungelesene Mitteilungen", .fragen: "Offene Rückfragen", .entscheidungen: "Offene Entscheidungen", .konto: "Kontostand",
    ]
}
struct KurzKonfig: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Kurz-Info"
    static let description = IntentDescription("Ein Wert für Sperrbildschirm oder Home-Bildschirm.")
    @Parameter(title: "Wert", default: .hubai) var wert: KurzWert
    @Parameter(title: "Gerät") var geraet: GeraetEntity?
    init() {}
    func perform() async throws -> some IntentResult { .result() }
}

// MARK: Knöpfe in den Widgets (laufen im Widget, ohne die App zu öffnen)

struct AbhakenIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufgabe abhaken"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable: Bool = false
    @Parameter(title: "Aufgabe") var id: String
    init() {}
    init(id: String) { self.id = id }
    func perform() async throws -> some IntentResult {
        try await Hubai.tun(["art": "abhaken", "id": id])
        return .result()
    }
}

struct FrageAntwortIntent: AppIntent {
    static let title: LocalizedStringResource = "Rückfrage beantworten"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable: Bool = false
    @Parameter(title: "Frage") var frage: String
    @Parameter(title: "Fassung") var fassung: String
    @Parameter(title: "Auswahl") var auswahl: Int
    @Parameter(title: "Antwort") var titel: String
    init() {}
    init(_ f: Frage, _ i: Int) { frage = f.k; fassung = f.v; auswahl = i; titel = f.optionen[i] }
    func perform() async throws -> some IntentResult {
        if let a = FrageAntwort(k: frage, v: fassung, auswahl: auswahl, titel: titel) { await Hubai.antworten(a) }
        return .result()
    }
}

struct SchaltenIntent: AppIntent {
    static let title: LocalizedStringResource = "Gerät schalten"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable: Bool = false
    @Parameter(title: "Gerät") var geraet: String
    init() {}
    init(geraet: String) { self.geraet = geraet }
    func perform() async throws -> some IntentResult {
        try await Hubai.tun(["art": "schalten", "geraet": geraet])
        return .result()
    }
}

struct HeizungIntent: AppIntent {
    static let title: LocalizedStringResource = "Heizung stellen"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    static let isDiscoverable: Bool = false
    @Parameter(title: "Gerät") var geraet: String
    @Parameter(title: "Schritt") var schritt: Double
    init() {}
    init(geraet: String, schritt: Double) { self.geraet = geraet; self.schritt = schritt }
    func perform() async throws -> some IntentResult {
        try await Hubai.tun(["art": "heizung", "geraet": geraet, "schritt": schritt])
        return .result()
    }
}
