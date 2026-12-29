import Foundation

/// Ein Sprachwunsch darf den Kaltstart überbrücken, aber keine spätere
/// Aufnahme nach einem Chat oder einer Unterbrechung auslösen.
struct Sprachstart {
    private var beginn: Int64?

    static func istSprache(_ ziel: String) -> Bool {
        // Die Webansicht trennt am ersten Doppelpunkt, auch vor Kombinationszeichen.
        ziel == "sprechen" || ziel.utf8.starts(with: "sprechen:".utf8)
    }

    static var jetzt: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    mutating func vormerken(jetzt: Int64 = Sprachstart.jetzt) { beginn = jetzt }
    mutating func verwerfen() { beginn = nil }

    func wartet(jetzt: Int64 = Sprachstart.jetzt) -> Bool {
        guard let beginn, jetzt >= beginn else { return false }
        return jetzt - beginn < 8000
    }

    mutating func nehmen(jetzt: Int64 = Sprachstart.jetzt) -> Int64? {
        defer { verwerfen() }
        return wartet(jetzt: jetzt) ? beginn : nil
    }
}

/// Nur im Hauptdokument der Zentrale. Der Zugriff wird beim Tippen erneut geprüft.
/// Bei älteren Seiten bleibt die bestehende Sitzungsprüfung maßgeblich.
enum Uebergabe {
    static let skript = #"""
    (() => {
        let freigabe, zuletzt, letztesBild, letztePause, pausiert = false;
        let rueckweg, inaktiv = false, auftragOffen;
        const erledigt = new Map(), ausstehend = new Map();
        function offen() {
            if (inaktiv || pausiert || document.visibilityState !== 'visible' || !document.body ||
                document.body.classList.contains('gesperrt') ||
                typeof window.hubaiNativ !== 'function') return false;
            if (freigabe !== undefined && freigabe !== true) return false;
            return typeof schlossAn === 'function' && typeof sitzungAktiv === 'function' &&
                   (!schlossAn() || sitzungAktiv());
        }
        function melden() {
            const frei = offen();
            const sperrbild = document.visibilityState === 'visible' &&
                document.body?.classList.contains('gesperrt') === true;
            const pause = pausiert && !document.body?.classList.contains('gesperrt');
            if (zuletzt === frei && letztesBild === sperrbild && letztePause === pause) return;
            letztesBild = sperrbild;
            letztePause = pause;
            zuletzt = frei;
            window.webkit.messageHandlers.hubai.postMessage({art:'zugang', frei, sperrbild, pause});
        }
        // Pro Prüfung genau ein undurchsichtiges Objekt. Auch bei gleichem
        // Wunsch und Rückweg kann eine verspätete Antwort es nicht ersetzen.
        window.hubaiZugangStart = wunsch => {
            if (inaktiv || document.visibilityState !== 'visible' ||
                typeof wunsch !== 'string' || !wunsch.trim()) return null;
            auftragOffen = Object.freeze({wunsch, lauf: rueckweg});
            if (freigabe === undefined) freigabe = false;
            return auftragOffen;
        };
        window.hubaiZugang = (wert, kennung, wunsch) => {
            // Eine ausdrückliche Sperre ohne Bezug bleibt jederzeit möglich.
            if (kennung !== undefined || wert === true) {
                if (!kennung || kennung !== auftragOffen || kennung.wunsch !== wunsch ||
                    inaktiv || kennung.lauf !== rueckweg) return false;
            }
            auftragOffen = undefined;
            freigabe = wert === true;
            pausiert = false;
            if (freigabe && !offen()) freigabe = false;
            if (freigabe) zuletzt = undefined;
            melden();
            return freigabe;
        };
        window.hubaiUebergabe = (art, wert, auftrag) => {
            if (art === 'aktiv') {
                auftragOffen = undefined;
                inaktiv = false;
                rueckweg = wert;
                window.dispatchEvent(new CustomEvent('hubai-rueckkehr', {detail: wert}));
                return true;
            }
            if (art === 'pause') {
                inaktiv = true;
                auftragOffen = undefined;
                pausiert = true;
                if (freigabe !== undefined) freigabe = false;
                melden();
                return true;
            }
            if (art === 'erneut') {
                zuletzt = undefined;
                melden();
                return true;
            }
            if (art === 'rueckkehr' && !inaktiv && freigabe === undefined && document.visibilityState === 'visible') {
                pausiert = false;
                melden();
            }
            if (art === 'rueckkehr' && document.visibilityState === 'visible' &&
                document.body?.classList.contains('gesperrt')) return 'sperrbild';
            if (!offen()) { melden(); return false; }
            switch (art) {
            case 'rueckkehr': return true;
            case 'chat':
                if (wert === 'universum') {
                    const kugel = document.querySelector('.start5 .hubKern[data-eintauchen]');
                    return !!kugel?.getClientRects().length && !document.hidden &&
                        !document.querySelector('.nimmtauf,.aufnahme3:not([hidden]),dialog[open],.blatt2,.kioffen,.nativchat,#cAnh[aria-busy=true],#cs[data-busy]');
                }
                if (wert === 'live') return !document.querySelector('.nimmtauf,.aufnahme3:not([hidden])');
                if (wert?.startsWith('fertig:')) {
                    // Nach dem Gespräch die Mitschrift zeigen, aber nie die Aufgabe einer Eingabe erzwingen.
                    const id = wert.slice(7), hat = selector => document.querySelector(selector);
                    const behalten = hat('.nimmtauf,.aufnahme3:not([hidden]),dialog[open],.blatt2,.kioffen,[contenteditable=true],#cAnh:not([hidden]),#cAnh[aria-busy=true],.lokal3:not(:empty),#cs[data-busy],#cs:disabled,.kwackeln,#inhalt form') ||
                        Array.from(document.querySelectorAll('#inhalt textarea, #inhalt input')).some(f => f.value);
                    if (id && !behalten && typeof window.hubaiLeiste === 'function') window.hubaiLeiste(JSON.stringify({b:'hubai', id}));
                }
                return true;
            case 'leiste': window.hubaiLeiste(wert); break;
            case 'lang': window.hubaiLeisteLang(); break;
            case 'fab': window.hubaiFab(wert || undefined); break;
            case 'sprachstart': {
                // Auch der Aufruf selbst kann in WebKit warten. Abgelaufene
                // Wünsche nie erneut zustellen, normale Links bleiben erhalten.
                const alter = Date.now() - Number(wert);
                if (!(alter >= 0 && alter < 8000)) return 'verworfen';
                return window.hubaiUebergabe('link', 'sprechen', auftrag);
            }
            case 'link':
                if (!auftrag || typeof wert !== 'string' || !wert.trim() ||
                    wert.length > 2048 || /[\x00-\x1f\x7f]/.test(wert)) return 'verworfen';
                if (erledigt.has(auftrag)) return erledigt.get(auftrag);
                // Das Zeitlimit gibt die Warteschlange frei. Eine bereits
                // laufende Aktion darf es nicht ein zweites Mal auslösen.
                if (ausstehend.has(auftrag)) return 'wartet';
                try {
                    const antwort = window.hubaiNativ({art:'oeffnen', link:wert});
                    // Die Seite hat einen offenen Entwurf geschützt und den Nutzer informiert.
                    // Ein späterer Wechsel braucht einen neuen Tipp mit eigener Kennung.
                    if (antwort === 'verworfen') {
                        erledigt.set(auftrag, 'verworfen');
                        return 'verworfen';
                    }
                    if (antwort === false) return 'spaeter';
                    if (antwort && typeof antwort.then === 'function') {
                        const versuch = {};
                        ausstehend.set(auftrag, versuch);
                        return Promise.resolve(antwort).then(ergebnis => {
                            if (ausstehend.get(auftrag) === versuch) ausstehend.delete(auftrag);
                            if (ergebnis === false) return 'spaeter';
                            const status = ergebnis === 'verworfen' ? 'verworfen' : true;
                            erledigt.set(auftrag, status);
                            return status;
                        }, () => {
                            if (ausstehend.get(auftrag) === versuch) ausstehend.delete(auftrag);
                            return erledigt.get(auftrag) ?? 'spaeter';
                        });
                    }
                } catch { return 'spaeter'; }
                erledigt.set(auftrag, true);
                break;
            default: return false;
            }
            return true;
        };
        document.addEventListener('visibilitychange', () => {
            if (document.visibilityState !== 'visible') {
                auftragOffen = undefined;
                pausiert = true;
                if (freigabe !== undefined) freigabe = false;
            } else if (!inaktiv && freigabe !== false) pausiert = false;
            melden();
        });
        function beobachten() {
            if (!document.body) return;
            new MutationObserver((aenderungen = []) => {
                const gesperrt = document.body.classList.contains('gesperrt');
                const warGesperrt = a => (a.oldValue || '').split(/\s+/).includes('gesperrt');
                // Nur der Eintritt in eine Sperre verwirft die Prüfung.
                // Das Entfernen des Schlosses gehört zur laufenden Entsperrung.
                if (aenderungen.some((a, i) => !warGesperrt(a) &&
                    (i + 1 < aenderungen.length ? warGesperrt(aenderungen[i + 1]) : gesperrt))) {
                    auftragOffen = undefined;
                    if (freigabe !== undefined) freigabe = false;
                }
                // Auch eine im selben Durchlauf wieder entfernte Sperre zählt.
                if (!gesperrt && aenderungen.some(warGesperrt)) {
                    window.webkit.messageHandlers.hubai.postMessage({art:'zugang', frei:false, pause:false});
                    zuletzt = undefined;
                }
                melden();
            }).observe(document.body, {attributes:true, attributeOldValue:true, attributeFilter:['class']});
            melden();
        }
        if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', beobachten, {once:true});
        else beobachten();
        window.addEventListener('load', melden, {once:true});
    })()
    """#

    static func chat(_ d: [String: Any]) -> String? {
        // Alte Seiten verwenden id für den Chat selbst. Darauf keine fremde Anfrage quittieren.
        guard let id = (d["chatId"] ?? d["id"]) as? String,
              ChatOrt(id).gueltig else { return nil }
        if let start = d["start"] {
            guard let s = start as? String, ["sprache", "foto", "kamera"].contains(s) else { return nil }
        }
        return id
    }
}

/// Die Webseite zählt pro Dokument ab n1. Eine späte Antwort aus einer alten Seite
/// darf weder eine neue Anfrage bedienen noch zweimal zugestellt werden.
struct Rueckmeldungen {
    private var letzte = 0
    private var offen: [String: String] = [:]

    mutating func beginnen(_ id: String?) -> String? {
        guard let id, id.first == "n", (2...17).contains(id.count),
              let nummer = Int(id.dropFirst()), id == "n" + String(nummer),
              nummer > letzte else { return nil }
        letzte = nummer
        let schluessel = UUID().uuidString
        offen[schluessel] = id
        return schluessel
    }

    mutating func abschliessen(_ schluessel: String) -> String? {
        offen.removeValue(forKey: schluessel)
    }
}

/// Nur der aktuelle Rückweg darf den Sichtschutz entfernen.
/// Eine Sperre während der Prüfung hat Vorrang vor einem alten Ja.
struct ChatSchutz {
    private(set) var lauf = UUID()
    private(set) var sperre = UUID()
    private var offen = false
    private var vorPause: UUID?
    var wartet: Bool { vorPause != nil || offen }

    func darfOeffnen(_ stand: UUID, aktuell: UUID, frei: Bool, verdeckt: Bool) -> Bool {
        stand == aktuell && frei && !verdeckt && !wartet
    }

    mutating func pausieren() {
        if vorPause == nil { vorPause = sperre }
        lauf = UUID()
        offen = false
    }

    mutating func beginnen() -> UUID {
        lauf = UUID()
        offen = true
        return lauf
    }

    mutating func sperren() { sperre = UUID() }

    // Ein Zeitlimit ist keine Sperrmeldung. Die laufende Prüfung bleibt
    // gültig, solange weder die App noch die Sitzung gewechselt hat.
    func darfVerdecktWarten(_ id: UUID, stand: UUID) -> Bool {
        offen && id == lauf && stand == sperre && (vorPause ?? stand) == sperre
    }

    mutating func abschliessen(_ id: UUID, stand: UUID, erlaubt: Bool, aktiv: Bool) -> Bool? {
        guard offen, id == lauf else { return nil }
        offen = false
        defer { vorPause = nil }
        return aktiv && erlaubt && stand == sperre && (vorPause ?? stand) == sperre
    }
}

enum RueckkehrAnzeige {
    @MainActor
    static func anwenden(frei: Bool, sperrbild: Bool, behalten: Bool,
                         bildEntfernen: () -> Void, schliessen: () -> Void, verdecken: (Bool) -> Void, aufdecken: () -> Void) {
        bildEntfernen()
        if !frei || !behalten { schliessen() }
        verdecken(!frei && !sperrbild)
        aufdecken()
    }
}

/// Zeitlimit und WebKit-Antwort laufen auf dem MainActor. Nur die erste zählt.
@MainActor
final class Zustellversuch {
    private var offen = true

    func beenden() -> Bool {
        guard offen else { return false }
        offen = false
        return true
    }
}
