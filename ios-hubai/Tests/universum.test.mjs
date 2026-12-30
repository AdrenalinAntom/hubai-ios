import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';
import { swiftLauf } from './uebersetzen.mjs';

const lies = datei => readFileSync(new URL('../Hubai/' + datei + '.swift', import.meta.url), 'utf8');
const ui = lies('Universum'), daten = lies('UniversumDaten'), nativ = lies('Nativ');

test('Auswahl grenzt nur die Linien ein. Andere laufende Knoten bleiben auch für VoiceOver aktiv.', () => {
  const karte = ui.slice(ui.indexOf('private func karte('), ui.indexOf('private func knoten('));
  assert.match(karte,/verbindungen\(sichtbar, orte, zentrum, auszug\)/);
  assert.match(karte,/knoten\(mitte, aktiv: !aufrufe\(mitte, aktiv\)\.isEmpty/);
  assert.match(karte,/knoten\(punkt, aktiv: !aufrufe\(punkt, aktiv\)\.isEmpty/);
  assert.doesNotMatch(karte,/aufrufe\([^,]+, auszug\)/);
});

test('Nur der leere neue Einzelchat startet mit Kugel und behält die Übersicht', () => {
  assert.match(nativ, /m\.istNeu && m\.nachrichten\.isEmpty && !m\.laeuft[\s\S]+?umgebung\.neu && universumStart && !m\.imProjekt && !geteiltDabei/);
  assert.match(nativ, /uebersicht: \{ universumStart = false \}/);
  assert.match(nativ, /Button \{ universumStart = true \}[\s\S]+LetzteChats/);
  assert.match(nativ, /!wechselGesperrt, !mic\.abgegeben, !geradeGesendet, !m\.ungeklaert/);
  assert.match(ui, /LongPressGesture[\s\S]+?\.exclusively\(before: drehen\.exclusively\(before: TapGesture/);
  assert.match(ui, /vorlesen \|\| schrift\.isAccessibilitySize/);
});

test('Nur im geöffneten Netz nachladen, bei Sperre und Funkloch leeren', () => {
  const wege = [...ui.matchAll(/HubaiAPI\.post\("([^"]+)"/g)].map(t => t[1]);
  assert.deepEqual(wege, ['universum']);
  assert.match(ui, /"universum", \["katalog": neuerKatalog\], frist: 4/);
  assert.doesNotMatch(ui, /Date\.now|Date\(\)/);
  assert.doesNotMatch(ui.slice(ui.indexOf('mutating func empfange'), ui.indexOf('mutating func ablaufen')), /\.jetzt/);
  assert.match(ui, /ContinuousClock\(\)\.sleep\(until: stand\.wecken\)/);
  assert.match(ui, /innen && sichtbar && phase == \.active/);
  assert.match(ui, /guard !Task\.isCancelled, empfangen else \{ return \}/);
  assert.match(ui, /leeren\(gesperrt: gesperrt\)\s+katalog = nil/);
  assert.match(ui, /\.onDisappear \{ leeren\(\) \}/);
  assert.doesNotMatch(ui + daten, /UniversumBeispiel|URLSession|UserDefaults|geraete-schirme/);
});

test('Netzabruf pausiert bei Vollbild und lokalen Bildern unabhängig voneinander', () => {
  const bedingung = nativ.match(/Universum\(sichtbar:\s*([^,]+),/)[1];
  assert.match(bedingung, /!schickenAuf\s*&&\s*vollbild == nil\s*&&\s*lokaleBilder\.isEmpty/);
  assert.match(ui, /\.task\(id: empfangen \? versuch : nil\)\s*\{\s*guard empfangen else \{ leeren\(\); return \}/);
});

test('Gesamte Universum-Ansicht: Swift 5 für iOS 16 parsen, mit Apple-SDK zusätzlich Typen prüfen', t => {
  const ios = process.platform === 'darwin';
  const ziel = ['-swift-version', '5', '-target', 'arm64-apple-ios16.0', '-'];
  // Einziger externer Verweis. Die Ansicht und die Datenmodelle bleiben vollständig.
  const api = 'enum HubaiAPI { static func post(_ teil: String, _ daten: [String: Any], frist: TimeInterval = 30) async throws -> [String: Any] { fatalError() } }';
  const quelle = [ui, daten, lies('UniversumRaum'), lies('UniversumSternfeld'), lies('UniversumAnsichten'), lies('Kugel'), api].join('\n');
  for (const typ of ['struct KugelBild:', 'final class KugelView:', 'enum UniversumDrehung {']) assert.ok(quelle.includes(typ), typ);
  const r = spawnSync(ios ? 'xcrun' : 'swiftc', ios
    ? ['--sdk', 'iphoneos', 'swiftc', '-typecheck', '-parse-as-library', ...ziel]
    : ['-frontend', '-parse', ...ziel], { input: quelle, encoding: 'utf8' });
  if (!ios && r.error?.code === 'ENOENT') return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.status, 0, r.stderr || String(r.error));
  t.diagnostic(ios ? 'SwiftUI mit iOS-SDK typgeprüft' : 'Syntaxprüfung der vollständigen Ansicht, kein Apple-SDK');
});

test('Swift: aktuelle parallele Aufrufe, getrennte Ziele, Rechteentzug und verspätete Meldungen', t => {
  const modell = ui.slice(ui.indexOf('    enum Art:'), ui.indexOf('    let sichtbar: Bool'));
  assert.ok(modell.length > 2000);
  const swift = [
    'import Foundation',
    'enum Color { case mint, blue, orange, cyan, indigo, purple }',
    'enum Universum {', modell, '}',
    daten.replace('import SwiftUI', ''),
    'func sichtbar(_ vollbild: Int?, _ lokaleBilder: [Int]) -> Bool {',
    'let seitenleiste = false, sprachmodus = false, schickenAuf = false',
    'struct Modell { let gesperrt = false }; let m = Modell()',
    'return ' + nativ.match(/Universum\(sichtbar:\s*([^,]+),/)[1], '}',
    String.raw`@main struct Test {
    static func main() throws {
        precondition(sichtbar(nil, []))
        precondition(!sichtbar(1, []) && !sichtbar(nil, [1]) && !sichtbar(1, [1]))
        let katalog: [String: Any] = [
            "version": 1,
            "anbieter": [["id": "chatgpt", "status": "angemeldet", "konto": "intern"], ["id": "chatgpt", "status": "fehlt"]],
            "apps": ["Kalender", "/versteckt/ordner"], "geraete": [["name": "Privater Rechner"]],
            "bausteine": [["art": "skill", "name": "Planen"], ["art": "intern", "name": "Privat"]],
            "werkzeuge": [["name": "lesen", "text": "Liest"], ["name": "lesen", "text": "Doppelt"], ["name": "smarthome", "text": "Geräte"]]
        ]
        let basis = try UniversumDaten.katalog(katalog)
        func prueflimit(_ bis: Int64?) throws -> UniversumDaten.Netz.Limit {
            var daten: [String: Any] = ["version": 1, "jetzt": 12000, "aktiv": []]
            var limit: [String: Any] = ["gesperrt": true, "fenster": [
                ["art": "five_hour", "anteil": 1, "zurueck": 20000],
                ["art": "seven_day", "anteil": 0.4, "zurueck": 30000]
            ]]
            if let bis { limit["gesperrtBis"] = bis }
            daten["anbieter"] = [["id": "chatgpt", "kontingent": limit]]
            return try UniversumDaten.stand(daten).limit("ki:chatgpt")!
        }
        func datum(_ sekunden: Double) -> Date { Date(timeIntervalSince1970: sekunden) }
        let l = try prueflimit(15000)
        precondition(l.termine(nach: datum(12)) == [datum(15), datum(20), datum(30)])
        precondition(l.beschreibung(am: datum(14.999))!.contains("gesperrt"))
        precondition(!l.beschreibung(am: datum(15))!.contains("gesperrt"))
        precondition(l.beschreibung(am: datum(15))!.contains("5 Stunden"))
        precondition(!l.beschreibung(am: datum(20))!.contains("5 Stunden"))
        precondition(l.beschreibung(am: datum(20))!.contains("Woche"))
        precondition(l.beschreibung(am: datum(30)) == nil)
        let alt = try prueflimit(nil)
        precondition(alt.beschreibung(am: datum(20))!.contains("gesperrt"))
        precondition(!alt.beschreibung(am: datum(20))!.contains("5 Stunden"))
        let punkte = basis.alle
        precondition(Set(punkte.map(\.id)).count == punkte.count)
        precondition(punkte.filter { $0.typ == .ki }.count == 1)
        precondition(!punkte.contains { $0.name.contains("Privat") || $0.name.contains("/") || $0.zustand == "fehlt" })
        precondition(punkte.contains { $0.typ == .haus && $0.kinder.isEmpty })
        let aufruf: [String: Any] = ["ki": "chatgpt", "werkzeug": "lesen", "art": "lesen", "anzahl": 2]
        let falsch: [String: Any] = ["ki": "chatgpt", "werkzeug": "fremd", "art": "lesen", "anzahl": 1]
        func neu(_ zeit: Int, _ aktiv: [[String: Any]]) throws -> Universum.Eingang {
            let stand = try UniversumDaten.stand(["version": 1, "jetzt": zeit, "aktiv": aktiv])
            return .init(verbunden: true, erlaubt: true, stand: stand)
        }
        var a = Universum.Anzeige()
        let null = ContinuousClock.now
        func t(_ ms: Int) -> ContinuousClock.Instant { null.advanced(by: .milliseconds(ms)) }
        // Der Server meldet 12 Sekunden. Unabhängig von der Geräteuhr
        // endet die Sperre drei Sekunden nach dem Senden, nicht dem Empfang.
        let id = "ki:chatgpt"
        func mitLimit(_ zeit: Int64, _ limit: UniversumDaten.Netz.Limit) -> Universum.Eingang {
            .init(verbunden: true, erlaubt: true, stand: .init(version: 1, jetzt: zeit, aktiv: [],
                anbieter: [.init(id: "chatgpt", kontingent: limit)]))
        }
        // Derselbe Ausgangsstand. Der Server filtert abgelaufene Fenster,
        // ein Rücksprung der Uhr darf sie nicht wieder sichtbar machen.
        for rest in [Array(l.fenster.suffix(1)), []] {
            var wechsel = Universum.Anzeige()
            wechsel.empfange(mitLimit(12000, l), seit: t(100), um: t(101))
            let ohne = UniversumDaten.Netz.Limit(gesperrt: false, gesperrtBis: nil, fenster: rest)
            let zwischen = rest.isEmpty ? try neu(21000, []) : mitLimit(21000, ohne)
            wechsel.empfange(zwischen, seit: t(200), um: t(201))
            wechsel.empfange(mitLimit(12000, l), seit: t(300), um: t(301))
            let text = wechsel.kontingent(id, um: t(302))!.text
            precondition(!text.contains("gesperrt") && !text.contains("5 Stunden") && text.contains("Woche"))
            wechsel.empfange(mitLimit(12000, try prueflimit(16000)), seit: t(400), um: t(401))
            let neuGesetzt = wechsel.kontingent(id, um: t(402))!
            precondition(neuGesetzt.text.contains("gesperrt") && !neuGesetzt.text.contains("5 Stunden"))
            precondition(neuGesetzt.wecken == t(4400))
        }
        var ohneEnde = Universum.Anzeige()
        ohneEnde.empfange(mitLimit(19000, alt), seit: t(100), um: t(200))
        precondition(ohneEnde.kontingent(id, um: t(1200))!.text.contains("gesperrt"))
        precondition(!ohneEnde.kontingent(id, um: t(1200))!.text.contains("5 Stunden"))
        precondition(ohneEnde.kontingent(id, um: t(5100)) == nil)
        var uhr = Universum.Anzeige()
        uhr.empfange(mitLimit(12000, l), seit: t(100), um: t(900))
        precondition(uhr.kontingent(id, um: t(900))?.wecken == t(3100))
        precondition(uhr.kontingent(id, um: t(3099))!.text.contains("gesperrt"))
        precondition(!uhr.kontingent(id, um: t(3100))!.text.contains("gesperrt"))
        precondition(uhr.kontingent(id, um: t(3100))?.wecken == t(5100))
        precondition(uhr.kontingent(id, um: t(5100)) == nil)
        uhr.empfange(mitLimit(12000, l), seit: t(3150), um: t(3200))
        precondition(!uhr.kontingent(id, um: t(3200))!.text.contains("gesperrt"))
        uhr.empfange(mitLimit(11000, try prueflimit(14000)), seit: t(3300), um: t(3301))
        precondition(uhr.kontingent(id, um: t(3301))!.text.contains("gesperrt"))
        let ersetzt = try UniversumDaten.stand(["version": 1, "jetzt": 12000, "aktiv": [],
            "anbieter": [["id": "chatgpt", "kontingent": ["gesperrt": false, "fenster": []]]]])
        uhr.empfange(.init(verbunden: true, erlaubt: true, stand: ersetzt), seit: t(3400), um: t(3500))
        precondition(uhr.stand?.limit(id)?.gesperrt == false)
        precondition(uhr.kontingent(id, um: t(3500)) == nil)
        uhr.empfange(try neu(16000, []), seit: t(5200), um: t(5300))
        precondition(uhr.stand?.limit(id) == nil)
        uhr.empfange(mitLimit(3600000, l), seit: t(5350), um: t(5351))
        uhr.empfange(.init(verbunden: false, erlaubt: true, stand: nil), seit: t(5400), um: t(5500))
        precondition(uhr.kontingent(id, um: t(5500)) == nil)
        uhr.empfange(mitLimit(12000, l), seit: t(5600), um: t(5601))
        precondition(uhr.kontingent(id, um: t(5601))!.text.contains("gesperrt"))
        let sieben = Array(repeating: punkte[0], count: 6) + [punkte[1]]
        precondition(!Universum.kartenseite(sieben, 0).contains { $0.id == punkte[1].id })
        precondition(Universum.kartenseite(sieben, 1).first?.id == punkte[1].id)
        precondition(Universum.kartenseite([], 1).isEmpty)
        // Server liegt vorne, springt zurück, danach bleiben sogar zwei Zeitstempel gleich.
        a.empfange(try neu(10000000, [aufruf, falsch]), seit: t(100), um: t(105))
        precondition(a.aktiv(um: t(106), in: basis).map(\.anzahl) == [2])
        precondition(a.aktiv(um: t(5100), in: basis).isEmpty)
        a.empfange(try neu(110, []), seit: t(110), um: t(112))
        a.empfange(try neu(10000001, [aufruf]), seit: t(109), um: t(113))
        precondition(a.aktiv(um: t(114), in: basis).isEmpty)
        a.empfange(try neu(110, [aufruf]), seit: t(116), um: t(116))
        a.ablaufen(t(5110))
        precondition(a.aktiv(um: t(117), in: basis).count == 1)
        a.empfange(.init(verbunden: false, erlaubt: true, stand: nil), seit: t(119), um: t(119))
        a.empfange(try neu(118, [aufruf]), seit: t(118), um: t(120))
        precondition(a.aktiv(um: t(121), in: basis).isEmpty)
        a.empfange(try neu(130, [aufruf]), seit: t(130), um: t(132))
        a.empfange(.init(verbunden: true, erlaubt: false, stand: nil), seit: t(133), um: t(133))
        precondition(a.stand == nil)
        a.empfange(try neu(10000002, [aufruf]), seit: t(135), um: t(5136))
        precondition(a.stand == nil)
        do {
            _ = try UniversumDaten.stand(["version": 1, "jetzt": 130, "aktiv": NSNull()])
            preconditionFailure("Sperre übersehen")
        } catch UniversumDaten.Fehler.gesperrt {}
        let lampen = (0..<1000).map { Universum.Geraet(punkt: .init(id: "g\($0)", name: "Licht", typ: .geraet, farbe: .mint, zweck: ""), raumID: nil) }
        let raeume = Universum.raeume([], lampen + lampen)
        precondition(raeume.count == 1 && raeume[0].kinder.count == 1000)
        print("Universum ok")
    }
}`
  ].join('\n');
  const r = swiftLauf({ 'UniversumTest.swift': swift });
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus.slice(-2000));
  assert.match(r.aus, /Universum ok/);
});
