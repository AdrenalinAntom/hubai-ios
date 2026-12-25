// Auf einem Mac als eigenständigen Test mit Hubai/Uebergabe.swift sowie Gemeinsam/GemeinsamerAbruf.swift, Gemeinsam/ProjektInfo.swift und Gemeinsam/Sendestatus.swift ausführen.
// Keine Netzwerk- oder Gerätezugriffe.
import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

@main
struct UebergabeTests {
    @MainActor
    static func main() async {
        let haus = ProjektInfo(["id": "p1", "name": "Wohnung", "icon": "haus", "farbe": "#2488AA"])
        precondition(haus?.symbol == "house.fill" && haus?.rgb == 0x2488AA)
        precondition(ProjektInfo(["name": "Ohne ID"]) == nil)
        let altProjekt = ProjektInfo(["id": "p2", "name": "Alt"])
        precondition(altProjekt?.symbol == "folder.fill")
        let daten = Data(#"{"id":"p3","name":"Äpfel","icon":"Ä","arbeiten":2}"#.utf8)
        let apfel = try? JSONDecoder().decode(ProjektInfo.self, from: daten)
        precondition(apfel?.buchstabe == "Ä" && apfel?.arbeiten == 2)
        precondition(ProjektInfo(id: "p4", name: "Test", icon: "unbekannt").buchstabe == nil)
        // #259: fünf aktuelle Bereiche vor ihren drei Eltern, auch jenseits
        // der alten Grenzen von zwei, vier und sechs Einträgen.
        let eltern = ["a", "b", "c"].map { ProjektInfo(id: $0, name: $0) }
        let kinder = ["c", "a", "a", "c", "b"].enumerated().compactMap { i, pid in
            ProjektInfo(["id": "k\(i)", "name": "Bereich", "bereichVon": pid])
        }
        let gruppen = ProjektGruppe.aus(kinder + eltern)
        precondition(gruppen.map { $0.haupt.id } == ["c", "a", "b"])
        let ziele = gruppen.flatMap { [$0.haupt.id] + $0.bereiche.map(\.id) }
        precondition(ziele == ["c", "k0", "k3", "a", "k1", "k2", "b", "k4"])
        let ohneB = ProjektGruppe.aus(kinder + eltern.filter { $0.id != "b" })
        precondition(ohneB.map { $0.haupt.id } == ["c", "a", "k4"])
        let kreis = [ProjektInfo(id: "x", name: "X", bereichVon: "y"),
                     ProjektInfo(id: "y", name: "Y", bereichVon: "x")]
        precondition(ProjektGruppe.aus(kreis).count == 2)
        let jetzt = Date()
        precondition(WidgetSchutz.gueltig(jetzt, jetzt: jetzt))
        precondition(WidgetSchutz.gueltig(jetzt.addingTimeInterval(-3599), jetzt: jetzt))
        precondition(!WidgetSchutz.gueltig(jetzt.addingTimeInterval(-3600), jetzt: jetzt))
        precondition(!WidgetSchutz.gueltig(jetzt.addingTimeInterval(1), jetzt: jetzt))
        func erlaubt(_ json: String) -> Bool {
            (try? JSONDecoder().decode(WidgetSchutz.Einstellungen.self, from: Data(json.utf8)))?.erlaubt == true
        }
        precondition(!erlaubt("{}"))
        precondition(!erlaubt(#"{"schutz":{"oeffnen":true}}"#))
        precondition(erlaubt(#"{"schutz":{"oeffnen":false}}"#))
        // /z/einstellungen liefert zwei Geschwister. Das Widget prüft den
        // Geräteschutz auf oberster Ebene, Teilen nutzt die App-Einstellungen.
        // Die beiden Werte dürfen sich gegenseitig nicht beeinflussen.
        for sperre in [true, false] {
            for neu in [true, false] {
                let antwort = #"{"einstellungen":{"neues_aussehen":\#(neu)},"schutz":{"oeffnen":\#(sperre)},"apps":[],"sitzung":0}"#
                precondition(erlaubt(antwort) == !sperre)
                let info = try! JSONSerialization.jsonObject(with: Data(antwort.utf8)) as! [String:Any]
                precondition((info["einstellungen"] as? [String:Any])?["neues_aussehen"] as? Bool == neu)
            }
        }
        precondition(!erlaubt(#"{"einstellungen":{"schutz":{"oeffnen":false}}}"#))
        precondition(!erlaubt(#"{"einstellungen":{},"schutz":{"oeffnen":"false"}}"#))
        let ohneAntwort = Zustellversuch()
        var startwunsch = Sprachstart()
        precondition(Sprachstart.istSprache("sprechen") && Sprachstart.istSprache("sprechen:probe"))
        precondition(Sprachstart.istSprache("sprechen:\u{301}"))
        precondition(!Sprachstart.istSprache("projekt:sprechen"))
        startwunsch.vormerken(jetzt: 10000)
        precondition(!startwunsch.wartet(jetzt: 9999))
        precondition(startwunsch.nehmen(jetzt: 17999) == 10000)
        precondition(startwunsch.nehmen(jetzt: 17999) == nil)
        startwunsch.vormerken(jetzt: 10000)
        precondition(startwunsch.nehmen(jetzt: 18000) == nil)
        startwunsch.vormerken(jetzt: 20000)
        startwunsch.verwerfen()
        precondition(startwunsch.nehmen(jetzt: 20001) == nil)
        precondition(ohneAntwort.beenden()) // Zeitlimit
        precondition(!ohneAntwort.beenden()) // Antwort nach Zeitlimit
        let abruf = GemeinsamerAbruf<Int>()
        var anzahl = 0
        let (start, gestartet) = AsyncStream<Void>.makeStream()
        let (ende, beenden) = AsyncStream<Void>.makeStream()
        let erster = Task { @MainActor in
            await abruf.laden { _ in
                anzahl += 1
                gestartet.finish()
                var signal = ende.makeAsyncIterator()
                _ = await signal.next()
                return 1
            }
        }
        var signal = start.makeAsyncIterator()
        _ = await signal.next()
        // Der MainActor führt die Sperre erst aus, wenn der zweite Aufrufer wartet.
        Task { @MainActor in
            abruf.sperren()
            beenden.finish()
        }
        let b = await abruf.laden { _ in anzahl += 1; return 2 }
        let a = await erster.value
        precondition(a == nil && b == nil && anzahl == 1)
        let frisch = await abruf.laden { _ in 3 }
        precondition(frisch == 3)
        for spaeterFehler in [false, true] {
            var geloescht = false
            do {
                try await abruf.aktion({
                    abruf.sperren()
                    if spaeterFehler { throw URLError(.timedOut) }
                }, verwerfen: { geloescht = true })
                preconditionFailure("Überholte Aktion als Erfolg gemeldet")
            } catch {
                precondition(!geloescht)
            }
        }
        let vorAktion = abruf.stand
        var cacheLeer = false
        do {
            try await abruf.aktion({
                do {
                    try await abruf.aktion({ preconditionFailure("Zweite Aktion versendet") }, verwerfen: {})
                    preconditionFailure("Parallele Aktion akzeptiert")
                } catch { precondition((error as? URLError)?.code == .resourceUnavailable) }
            }, verwerfen: { cacheLeer = true })
        } catch { preconditionFailure("Aktion fehlgeschlagen") }
        precondition(cacheLeer && abruf.stand != vorAktion)
        var vorschau = true
        var verdeckt = false
        var sichtschutz = true
        RueckkehrAnzeige.anwenden(frei: false, sperrbild: false, behalten: false,
            bildEntfernen: {}, schliessen: { vorschau = false }, verdecken: { verdeckt = $0 },
            aufdecken: {
                precondition(!vorschau && verdeckt)
                sichtschutz = false
            })
        precondition(!sichtschutz)
        var altesBild = true
        RueckkehrAnzeige.anwenden(frei: true, sperrbild: false, behalten: false,
            bildEntfernen: { altesBild = false }, schliessen: {}, verdecken: { _ in },
            aufdecken: { precondition(!altesBild) })
        var schutz = ChatSchutz()
        let zugang = UUID()
        precondition(schutz.darfOeffnen(zugang, aktuell: zugang, frei: true, verdeckt: false))
        precondition(!schutz.darfOeffnen(zugang, aktuell: UUID(), frei: true, verdeckt: false))
        precondition(!schutz.darfOeffnen(zugang, aktuell: zugang, frei: true, verdeckt: true))
        precondition(!schutz.darfOeffnen(zugang, aktuell: zugang, frei: false, verdeckt: false))
        schutz.pausieren()
        let normal = schutz.beginnen()
        let normalStand = schutz.sperre
        precondition(schutz.abschliessen(normal, stand: normalStand, erlaubt: true, aktiv: true) == true)
        let alt = schutz.beginnen()
        let stand = schutz.sperre
        schutz.pausieren()
        precondition(schutz.abschliessen(alt, stand: stand, erlaubt: true, aktiv: true) == nil)
        let rueckweg = schutz.beginnen()
        schutz.sperren()
        precondition(schutz.abschliessen(rueckweg, stand: stand, erlaubt: true, aktiv: true) == false)
        let neuStand = schutz.sperre
        precondition(schutz.abschliessen(rueckweg, stand: neuStand, erlaubt: true, aktiv: true) == nil)
        let inaktiv = schutz.beginnen()
        precondition(schutz.abschliessen(inaktiv, stand: neuStand, erlaubt: true, aktiv: false) == false)
        schutz.pausieren()
        let langsam = schutz.beginnen()
        precondition(schutz.darfVerdecktWarten(langsam, stand: neuStand))
        precondition(!schutz.darfOeffnen(zugang, aktuell: zugang, frei: true, verdeckt: false))
        let erneut = schutz.beginnen()
        precondition(!schutz.darfVerdecktWarten(langsam, stand: neuStand))
        precondition(schutz.abschliessen(langsam, stand: neuStand, erlaubt: true, aktiv: true) == nil)
        precondition(schutz.abschliessen(erneut, stand: neuStand, erlaubt: true, aktiv: true) == true)
        precondition(!schutz.darfVerdecktWarten(erneut, stand: neuStand))
        let zeitlimit = schutz.beginnen()
        precondition(schutz.abschliessen(zeitlimit, stand: neuStand, erlaubt: false, aktiv: true) == false)
        let entsperrt = schutz.beginnen()
        precondition(schutz.abschliessen(zeitlimit, stand: neuStand, erlaubt: true, aktiv: true) == nil)
        precondition(schutz.abschliessen(entsperrt, stand: neuStand, erlaubt: true, aktiv: true) == true)
        schutz.pausieren()
        schutz.sperren()
        let nachSperre = schutz.sperre
        let nachPause = schutz.beginnen()
        precondition(schutz.wartet)
        precondition(!schutz.darfVerdecktWarten(nachPause, stand: nachSperre))
        precondition(schutz.abschliessen(nachPause, stand: nachSperre, erlaubt: true, aktiv: true) == false)
        precondition(!schutz.wartet)
        var antworten = Rueckmeldungen()
        for id in ["", "neu", "n0", "n-1", "n01", "n1 ", "n1\n", "n99999999999999999999"] {
            precondition(antworten.beginnen(id) == nil)
        }
        let eins = antworten.beginnen("n1")!
        let zwei = antworten.beginnen("n2")!
        precondition(antworten.beginnen("n2") == nil)
        precondition(antworten.abschliessen("unbekannt") == nil)
        precondition(antworten.abschliessen(zwei) == "n2")
        precondition(antworten.abschliessen(zwei) == nil)
        antworten = Rueckmeldungen()
        let neu = antworten.beginnen("n1")!
        precondition(antworten.abschliessen(eins) == nil)
        precondition(antworten.abschliessen(neu) == "n1")
        precondition(Uebergabe.chat(["id": "n1", "chatId": "abc-123"]) == "abc-123")
        precondition(Uebergabe.chat(["id": "neu", "start": "kamera"]) == "neu")
        precondition(Uebergabe.chat(["id": "n1", "chatId": false]) == nil)
        precondition(Uebergabe.chat(["id": "neu", "start": "falsch"]) == nil)
        precondition(Uebergabe.chat(["id": "../"]) == nil)
        for ort in ["projekt:p1", "projekt:p1/t1", "projekt:p1/neu"] { precondition(Uebergabe.chat(["id": "n1", "chatId": ort]) == ort) }
        for falsch in ["projekt:", "projekt:p1/", "projekt:p1/t1/x", "projekt:../t1", "projekt:p1?x"] { precondition(Uebergabe.chat(["chatId": falsch]) == nil) }
        #if canImport(JavaScriptCore)
        let kontext = JSContext()!
        kontext.exceptionHandler = { _, e in fatalError(e?.toString() ?? "Skriptfehler") }
        kontext.evaluateScript(umgebung)
        kontext.evaluateScript(Uebergabe.skript)
        kontext.evaluateScript(pruefung)
        #endif
    }

    static let umgebung = #"""
    let zeit = 0;
    const performance = {now: () => zeit};
    const window = globalThis, pausen = [], meldungen = [], links = [], ereignisse = {};
    let sperre = false, sitzung = false, schutz = true;
    const schlossAn = () => schutz, sitzungAktiv = () => sitzung;
    const document = { readyState:'loading', visibilityState:'visible',
        body:{classList:{contains: () => sperre}},
        addEventListener: (art, f) => ereignisse[art] = f };
    window.addEventListener = document.addEventListener;
    class CustomEvent { constructor(type, data) { this.type = type; this.detail = data.detail; } }
    window.dispatchEvent = e => { window.lauf = e.detail; };
    window.webkit = {messageHandlers:{hubai:{postMessage: m => { meldungen.push(m.frei); pausen.push(m.pause); }}}};
    class MutationObserver {
        constructor(f) { ereignisse.klasse = f; }
        observe() {}
    }
    function pruefe(ok) { if (!ok) throw Error('Übergabe fehlgeschlagen'); }
    """#

    static let pruefung = #"""
    const freigeben = () => hubaiZugang(true, hubaiZugangStart('seite'), 'seite');
    const senden = (auftrag, ziel = 'kalender') => hubaiUebergabe('link', ziel, auftrag);
    ereignisse.DOMContentLoaded();
    pruefe(!senden('a'));
    window.hubaiNativ = m => links.push(m.link);
    // Bereits während des Ladens darf ein entsperrter Chat öffnen.
    sitzung = true;
    pruefe(document.readyState === 'loading' && hubaiUebergabe('chat'));
    hubaiUebergabe('pause');
    document.visibilityState = 'hidden';
    ereignisse.visibilitychange();
    document.visibilityState = 'visible';
    ereignisse.visibilitychange();
    pruefe(pausen.at(-1) === true && !hubaiUebergabe('chat'));
    hubaiUebergabe('aktiv','eins');
    pruefe(hubaiUebergabe('rueckkehr'));
    sitzung = false;
    ereignisse.load();
    pruefe(pausen[pausen.length - 1] === false);
    pruefe(meldungen.join() === 'false,false,true,false');
    pruefe(!senden('a') && !hubaiUebergabe('chat'));
    sitzung = true;
    hubaiZugang('ja');
    const erster = hubaiZugangStart('chat-a');
    const alt = hubaiZugangStart('chat-a');
    pruefe(!hubaiZugang(true, erster, 'chat-a') && !hubaiUebergabe('chat'));
    const neu = hubaiZugangStart('chat-b');
    pruefe(!hubaiZugang(true, alt, 'chat-a') && !hubaiUebergabe('chat'));
    pruefe(!hubaiZugang(true, neu, 'chat-a') && !hubaiUebergabe('chat'));
    pruefe(!hubaiZugang(true, {...neu}, 'chat-b') && !hubaiUebergabe('chat'));
    pruefe(!senden('a'));
    pruefe(hubaiZugang(true, neu, 'chat-b'));
    const anzahl = meldungen.length;
    pruefe(!hubaiZugang(true, neu, 'chat-b') && meldungen.length === anzahl);
    pruefe(senden('a') && senden('a') && links.length === 1);
    pruefe([senden('', 'chat:neu'), senden('b', 42), senden('b', 'x\ny')].every(x => x === 'verworfen'));
    pruefe(['x'.repeat(2049), ' ', '\uFEFF'].every(z => senden('b', z) === 'verworfen'));
    pruefe(hubaiUebergabe('rueckkehr') === true);
    sperre = true;
    pruefe(hubaiUebergabe('rueckkehr') === 'sperrbild');
    ereignisse.klasse();
    pruefe(!senden('b') && !hubaiUebergabe('chat'));
    const linkStand = links.length;
    pruefe(!senden('push', 'chat:neu') && !senden('widget', 'chat:neu') && links.length === linkStand);
    sperre = false;
    document.visibilityState = 'hidden';
    ereignisse.visibilitychange();
    pruefe(!senden('b') && hubaiUebergabe('rueckkehr') === false);
    freigeben();
    pruefe(!hubaiUebergabe('chat'));
    document.visibilityState = 'visible';
    ereignisse.visibilitychange();
    pruefe(!hubaiUebergabe('chat') && freigeben() && hubaiUebergabe('chat'));
    const wartend = ['kaputt', 'danach'];
    window.hubaiNativ = m => {
        if (m.link === 'kaputt') throw Error('Abbruch');
        links.push(m.link);
    };
    const vorherigeFunktion = window.hubaiNativ;
    window.hubaiNativ = () => false;
    pruefe(senden('abgelehnt') === 'spaeter');
    window.hubaiNativ = () => true;
    pruefe(senden('abgelehnt') === true);
    let versuche = 0;
    window.hubaiNativ = () => { versuche++; return new Promise(() => {}); };
    pruefe(senden('haengt') instanceof Promise);
    pruefe(senden('haengt') === 'wartet' && versuche === 1);
    zeit += 8001;
    window.hubaiNativ = () => { versuche++; return true; };
    pruefe(senden('haengt') === 'wartet' && versuche === 1);
    pruefe(senden('neuerTipp') === true && versuche === 2);
    window.hubaiNativ = vorherigeFunktion;
    const erneut = wartend.shift();
    pruefe(senden(erneut, erneut) === 'spaeter');
    pruefe(senden(wartend[0], wartend[0]) === true && links.pop() === 'danach');
    window.hubaiNativ = m => links.push(m.link);
    pruefe(senden(erneut, erneut) === true && links.pop() === erneut);
    pruefe(senden('b') && senden('a') && links.length === 2);
    pruefe(meldungen.join() === 'false,false,true,false,true,false,false,true');
    const vorher = meldungen.length;
    hubaiUebergabe('erneut');
    freigeben();
    pruefe(meldungen.length === vorher + 2 && meldungen.slice(-2).every(Boolean));
    const vorPause = hubaiZugangStart('chat');
    hubaiUebergabe('pause');
    hubaiZugang(true, 'eins');
    pruefe(document.visibilityState === 'visible' && !hubaiUebergabe('rueckkehr'));
    hubaiUebergabe('aktiv','zwei');
    pruefe(!hubaiZugang(true, vorPause, 'chat'));
    hubaiZugang(true, 'eins');
    pruefe(!hubaiUebergabe('rueckkehr'));
    freigeben();
    pruefe(hubaiUebergabe('rueckkehr'));
    ereignisse.klasse([{oldValue:'seite'}, {oldValue:'seite gesperrt aktiv'}]);
    pruefe(!hubaiUebergabe('chat'));
    pruefe(freigeben() && meldungen.slice(-2).join() === 'false,true');
    let chatOffen = hubaiUebergabe('chat');
    pruefe(chatOffen);
    sitzung = false;
    pruefe(!hubaiUebergabe('chat') && meldungen.pop() === false);
    pruefe(!senden('c'));
    schutz = false;
    pruefe(senden('c') && hubaiUebergabe('chat'));
    document.visibilityState = 'hidden';
    ereignisse.visibilitychange();
    pruefe(pausen[pausen.length - 1] === true);
    sperre = true;
    ereignisse.klasse();
    pruefe(pausen[pausen.length - 1] === false);
    hubaiZugang(false);
    sperre = false;
    document.visibilityState = 'visible';
    ereignisse.visibilitychange();
    const beendet = hubaiZugangStart('chat');
    hubaiZugang(false);
    pruefe(!hubaiZugang(true, beendet, 'chat') && !hubaiUebergabe('chat'));
    pruefe(!senden('d') && !hubaiUebergabe('leiste'));
    const sprachwunsch = (ms, id) => hubaiUebergabe('sprachstart', String(ms), id);
    const alteZeit = Date.now, vorSprache = links.length;
    Date.now = () => 20000;
    pruefe(!sprachwunsch(20000, 'gesperrt'));
    pruefe(freigeben());
    pruefe(sprachwunsch(12000, 'alt') === 'verworfen');
    pruefe(sprachwunsch(20001, 'zukunft') === 'verworfen');
    pruefe(sprachwunsch('kaputt', 'kaputt') === 'verworfen');
    pruefe(links.length === vorSprache);
    pruefe(sprachwunsch(12001, 'neu') === true && sprachwunsch(12001, 'neu') === true);
    pruefe(links.length === vorSprache + 1 && links.at(-1) === 'sprechen');
    pruefe(senden('normal', 'projekt:sprechen') && links.at(-1) === 'projekt:sprechen');
    Date.now = alteZeit;
    """#
}
