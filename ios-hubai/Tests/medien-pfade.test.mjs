import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { swiftLauf } from './uebersetzen.mjs';

const lies = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const n = lies('Nativ'), c = lies('ChatInhalt'), m = lies('MedienKarte');
function teil(s, anfang, ende = '\n}\n') {
  const a = s.indexOf(anfang), b = s.indexOf(ende, a);
  assert.ok(a >= 0 && b > a, anfang);
  return s.slice(a, b + (ende === '\n}\n' ? 3 : 0));
}

test('Medien im Chat behalten ihre Datei beim Nachladen und beim Wechsel des Players', t => {
  const swift = [
    'import Foundation',
    teil(c, 'enum ChatBlock:'), teil(c, 'enum ChatParser {', '    static let nackteURL'), '}', teil(n, 'enum ChatText {'),
    'enum DateiHelfer {', teil(c, '    static func name(_ p:', '    static func symbol'), '}',
    'enum HubaiAPI { static let basis = URL(string: "https://probe.invalid")!',
    teil(n, '    static func dateiURL', '\n}\n\n//'), '}',
    teil(m, 'struct MedienOrt:'),
    teil(m, 'final class ChatMedien:').replace(': ObservableObject', '').replaceAll('@Published ', '')
      .replace(/    let gewachsen = .*/, ''),
    teil(n, 'struct ChatNachricht:', '    let id: String\n    let wer: String'),
    String.raw`
    let id: String, wer: String
    @Wortlaut var text: String
    @AnhangPfade var anhaenge: [String] = []
    @AntwortTeil var teil: String? = nil
    enum Zustand { case mitschrift, sendet }
    var sende: Zustand? = nil
    var zeit: Double? = nil, kennung: String? = nil, von: String? = nil
    var sprache = false, importStelle = false
    struct Zeile: Equatable { let id: String }
    var threads: [Zeile] = []
}
final class DateiModell {
    let url: URL
    var zuEnde: (() -> Void)?
    var fertig = false, anteil = 0.0
    enum Stand { case spielt, laedt, ruht }
    var zustand = Stand.ruht, laeuft = false
    init(_ url: URL, erlaubt: @escaping () -> Bool) { self.url = url }
    func umschalten() { if zustand == .spielt { laeuft.toggle() } }
    func ruhen() { zustand = .ruht; laeuft = false }
    func anhalten() { laeuft = false }
    func laden() { zustand = .spielt; laeuft = true }
}
@main struct Probe {
    static func main() {
        let x = "Eingang/\u{c4}hre.mov", y = "Eingang/A\u{308}hre.mov"
        let a = MedienOrt(nachricht: "alt", pfad: x), b = MedienOrt(nachricht: "alt", pfad: y)
        precondition(x == y && Set([a,b,a]).count == 2)
        let m = ChatMedien.shared, karte = UUID()
        let mx = m.modell(x), my = m.modell(y)
        precondition(mx !== my && mx === m.modell(x) && mx.url != my.url)
        m.sehen(karte,a,true)
        m.tippen(a)
        precondition(m.imBild && m.aktiv === mx)
        m.tippen(b)
        precondition(!m.imBild && m.aktiv === my && mx.zustand == .ruht && !mx.laeuft)
        m.sehen(karte,b,true)
        m.sehen(karte,a,false)
        precondition(m.imBild)
        let alt = ChatNachricht(id:"alt",wer:"du",text:y,anhaenge:[x])
        let neu = ChatNachricht(id:"neu",wer:"du",text:"",anhaenge:[y])
        let code = ChatNachricht(id:"code",wer:"claude",text:"~~~\n[[datei:\(y)]]\n~~~")
        let antwort = ChatNachricht(id:"karte",wer:"claude",text:"[[datei:\(x)]] [[datei:\(y)]]")
        precondition(b.ziel(in:[alt,code]) == nil)
        precondition(b.ziel(in:[alt,code,neu])?.id == "neu")
        for wer in ["system","threads","fehler"] {
            let hinweis = ChatNachricht(id:"info",wer:wer,text:antwort.text)
            precondition(b.ziel(in:[hinweis,neu])?.id == "neu")
            precondition(b.ziel(in:[hinweis]) == nil)
        }
        let doppelt = ChatNachricht(id:neu.id,wer:"system",text:"Kein Ziel")
        precondition(b.ziel(in:[neu,doppelt]) == nil)
        precondition(b.ziel(in:[alt,antwort])?.id == "karte")
        precondition(b.ziel(in:[alt,antwort,neu]) == nil)
        let start = ChatNachricht(id:"alt",wer:"du",text:"Film",anhaenge:[y],zeit:123)
        let jetzt = ChatNachricht(id:"neu",wer:"du",text:"Film",anhaenge:[y],zeit:123)
        let ort = MedienOrt(nachricht:"alt",pfad:y,ursprung:start)
        m.starten(ort)
        precondition(m.ort.ziel(in:[start,antwort])?.id == "alt")
        precondition(m.ort.ziel(in:[alt,jetzt,antwort])?.id == "neu")
        precondition(m.ort.ziel(in:[start,jetzt,antwort]) == nil)
        precondition(m.ort.ziel(in:[alt,antwort]) == nil)
        precondition(m.ort == b && Set([m.ort,b]).count == 1)
        m.tippen(ort)
        precondition(!my.laeuft && my.zustand == .spielt)
        let wieder = MedienOrt(nachricht:antwort.id,pfad:y,ursprung:antwort)
        m.tippen(wieder)
        m.sehen(karte,b,false)
        precondition(!m.imBild && my.laeuft && m.ort.ziel(in:[start,antwort])?.id == antwort.id)
        m.reglerBenutzt(ort)
        m.reglerBenutzt(a)
        precondition(m.ort.ziel(in:[start,antwort])?.id == start.id && m.aktiv === my)
        m.tippen(MedienOrt(nachricht:"",pfad:y))
        precondition(!my.laeuft && m.ort.ziel(in:[start,antwort]) == nil)
        m.tippen(ort)
        precondition(my.laeuft && m.ort.ziel(in:[start,antwort])?.id == start.id)
        let rechts = UUID()
        m.sehen(karte,ort,true)
        m.sehen(rechts,wieder,true)
        precondition(m.spielkarte == karte)
        m.videoZeigen(wieder,karte:rechts)
        precondition(m.spielkarte == rechts && my.laeuft && m.ort.ursprung?.id == antwort.id)
        m.sehen(rechts,wieder,false)
        precondition(!m.imBild && m.spielkarte == nil)
        m.sehen(rechts,wieder,true)
        my.umschalten()
        m.videoZeigen(ort,karte:karte)
        precondition(m.spielkarte == karte && my.laeuft && m.ort.ursprung?.id == start.id)
        m.imVollbild(true)
        m.sehen(karte,ort,false)
        precondition(m.imBild && m.spielkarte == karte)
        m.schliessen()
        precondition(m.ort.ursprung == nil && m.spielkarte == nil)
        let lokal = ChatNachricht(id:"lokal-abc",wer:"du",text:"Film",anhaenge:[y],sende:.sendet,kennung:"abc")
        let gesendet = ChatNachricht(id:"server",wer:"du",text:"Film",anhaenge:[y],zeit:124,kennung:"abc")
        let tausch = ChatNachricht(id:"tausch",wer:"du",text:"Film",anhaenge:[x],zeit:124,kennung:"abc")
        let ausBlase = MedienOrt(nachricht:lokal.id,pfad:y,ursprung:lokal)
        precondition(ausBlase.ziel(in:[lokal,antwort])?.id == lokal.id)
        precondition(ausBlase.ziel(in:[gesendet,antwort])?.id == gesendet.id)
        precondition(ausBlase.ziel(in:[tausch,antwort]) == nil)
        precondition(ausBlase.ziel(in:[tausch,gesendet]) == nil)
        precondition(ausBlase.ziel(in:[jetzt,antwort]) == nil)
        let gesprochen = ChatNachricht(id:"lokal-abc",wer:"du",text:"Film",anhaenge:[y],sende:.mitschrift,kennung:"abc",sprache:true)
        let fest = ChatNachricht(id:"server",wer:"du",text:"Film.",anhaenge:[y],zeit:124,kennung:"abc",sprache:true)
        let diktat = MedienOrt(nachricht:gesprochen.id,pfad:y,ursprung:gesprochen)
        precondition(diktat.ziel(in:[antwort,fest])?.id == fest.id)
        var andereDatei = fest
        andereDatei.anhaenge = [x]
        precondition(diktat.ziel(in:[andereDatei]) == nil)
        precondition(diktat.ziel(in:[fest,andereDatei]) == nil)
        precondition(diktat.ziel(in:[gesendet]) == nil)
        var abgeschlossen = gesprochen
        abgeschlossen.sende = .sendet
        precondition(abgeschlossen.lesestelle(in:[fest]) == nil)
        m.sehen(karte,ausBlase,true)
        m.videoZeigen(ausBlase,karte:karte)
        m.nachgeladen([gesendet,antwort])
        precondition(m.ort.nachricht == gesendet.id && !m.imBild && m.spielkarte == nil)
        m.sehen(karte,m.ort,true)
        precondition(m.spielkarte == karte)
        m.nachgeladen([tausch,antwort])
        precondition(!m.imBild && m.spielkarte == nil)
        m.kleinTippen(my)
        precondition(!m.imBild && m.spielkarte == nil && !my.laeuft)
        m.kleinTippen(my)
        precondition(!m.imBild && m.spielkarte == nil && my.laeuft)
        m.videoZeigen(ort,karte:karte)
        m.sehen(karte,ort,true)
        m.nachgeladen([start,jetzt,antwort])
        m.kleinTippen(my)
        m.kleinTippen(my)
        m.kleinTippen(mx)
        precondition(!m.imBild && m.spielkarte == nil && my.laeuft && !mx.laeuft)
        let fehler = ChatNachricht(id:"abbruch",wer:"fehler",text:"Abbruch",teil:"[[datei:\(y)]]")
        let ausTeil = MedienOrt(nachricht:fehler.id,pfad:y,ursprung:fehler)
        precondition(ausTeil.ziel(in:[antwort,fehler])?.id == fehler.id)
        precondition(ausTeil.ziel(in:[antwort]) == nil)
        precondition(MedienOrt(nachricht:"",pfad:y).ziel(in:[antwort]) == nil)
        let liveA = MedienOrt(nachricht:"",pfad:y,liveKarte:karte)
        let liveB = MedienOrt(nachricht:"",pfad:y,liveKarte:rechts)
        m.sehen(karte,liveA,true)
        m.videoZeigen(liveA,karte:karte)
        precondition(m.spielkarte == karte)
        m.sehen(karte,liveA,false)
        m.sehen(rechts,liveB,true)
        precondition(!m.imBild && m.spielkarte == nil && m.ort == liveA)
        m.videoZeigen(liveB,karte:rechts)
        precondition(m.imBild && m.spielkarte == rechts && m.ort == liveB)
        let medien = ChatText.antwortMedien(x + "\n" + y + "\n" + x, neu:true).1
        precondition(medien.map { Data($0.utf8) } == [Data(x.utf8),Data(y.utf8)])
        let fotos = [x,y,x].map { $0.replacingOccurrences(of:".mov",with:".jpg") }
        precondition(ChatText.eigeneNachricht(fotos.joined(separator:"\n")).1.count == 2)
        precondition(ChatText.ohnePfade(y,[x]).utf8.elementsEqual(y.utf8))
        let film = "A/x.mov"
        for teil in ["[[datei:A/x.mov]]","[[datei:B/A/x.mov]]","[Film](https://probe.invalid/B/A/x.mov)",
                     "[A/x.mov](A/x.mov)","~~~\nA/x.mov\n~~~"] {
            let (text,extra) = ChatText.antwortMedien(teil + "\n" + film,neu:true)
            precondition(text.trimmingCharacters(in:.whitespacesAndNewlines).utf8.elementsEqual(teil.utf8) && extra == [film])
        }
        let (weg,beide) = ChatText.antwortMedien(film + "\nB/" + film,neu:true)
        precondition(weg.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && beide == [film,"B/"+film])
        let link = "[Film](Eingang/A.mov)"
        let (titel,vorschau) = ChatText.antwortMedien(link,neu:true)
        precondition(titel == link && vorschau == ["Eingang/A.mov"])
        for l in [#"[Film](A/x.mov "Titel")"#,"[Film]( A/x.mov )","[Film](A/x.mov 'Titel')","[Film](A/x.mov (Titel))",
                  #"[Film](A/x.mov "Schnitt (alt) B/y.mov")"#, #"[Film](A/x.mov 'Schnitt ) B/y.mov')"#,
                  #"[Film](A/x.mov "Schnitt \"alt) B/y.mov")"#, #"[Film](A/x.mov (alt \(noch\) B/y.mov))"#] {
            let (text,filmListe) = ChatText.antwortMedien(l,neu:true)
            precondition(text == l && filmListe == [film])
            let (mitFolge,beide) = ChatText.antwortMedien(l + "\nC/z.mov",neu:true)
            precondition(mitFolge.trimmingCharacters(in:.whitespacesAndNewlines) == l && beide == [film,"C/z.mov"])
        }
        for l in ["[Film](A/x.mov (Best of '24))",#"[Film](A/x.mov (Best of "24))"#] {
            let (satz,medien) = ChatText.antwortMedien(l + " und C/z.mov",neu:true)
            precondition(satz == l + " und " && medien == [film,"C/z.mov"])
        }
        let halb = "[Film](A/x.mov \"Schnitt (alt) B/y.mov"
        let (anfang,karteNeu) = ChatText.antwortMedien(halb + "\nC/z.mov",neu:true)
        precondition(anfang.trimmingCharacters(in:.whitespacesAndNewlines) == halb && karteNeu == ["C/z.mov"])
        let verborgen = ChatText.antwortMedien(film + "\nTechnisch\n[[datei:A/x.mov]]",neu:true)
        let abschnitt = ChatText.technikTeile(verborgen.0)
        precondition(abschnitt.map { ChatText.technikKlappbar($0.vorn,$0.technik,$0.rest) } == false)
        precondition(ChatText.ohneVorhandeneKarten(verborgen.1,in:verborgen.0).isEmpty)
        precondition(ChatText.technikKlappbar("","~~~\n[[datei:A/x.mov]]\n~~~",""))
        precondition(ChatText.technikKlappbar("","Nur Text",""))
        let doppeltText = "[[datei:A/x.mov]]\nTechnisch\nText\nTesten\n[[datei:A/x.mov]]\nA/x.mov"
        let (gesamt,pfade) = ChatText.antwortMedien(doppeltText,neu:true)
        let teile = ChatText.technikTeile(gesamt)
        precondition(teile.map { ChatText.technikKlappbar($0.vorn,$0.technik,$0.rest) } == false)
        precondition(ChatParser.bloecke(gesamt).filter { if case .datei = $0 { return true }; return false }.count == 1)
        precondition(ChatText.ohneVorhandeneKarten(pfade,in:gesamt).isEmpty)
        precondition(ChatText.technikKlappbar("[[datei:\(x)]]","Text","[[datei:\(y)]]"))
        precondition(ChatText.antwortMedien("[Film](https://probe.invalid/Eingang/A.mov)",neu:true).1.isEmpty)
        let (kartenText,zusatz) = ChatText.antwortMedien("[[datei:A/x.mov]]\nA/x.mov",neu:true)
        let karten = ChatParser.bloecke(kartenText).compactMap { block -> String? in
            if case .datei(let p) = block { return p }
            return nil
        }
        precondition(karten == [film] && zusatz == [film])
        precondition(ChatText.ohneVorhandeneKarten(zusatz,in:kartenText).isEmpty)
        let getrennt = ChatText.ohneVorhandeneKarten([x,y],in:"[[datei:\(x)]]")
        precondition(getrennt.count == 1 && getrennt[0].utf8.elementsEqual(y.utf8))
        precondition(ChatText.ohneVorhandeneKarten([x],in:"~~~\n[[datei:\(x)]]\n~~~") == [x])
    }
}
`
  ].join('\n');
  const r = swiftLauf({'Medien.swift': swift});
  if (!r) return t.skip('Kein Swift-Übersetzer');
  assert.equal(r.code, 0, r.aus);
});

test('Vorschaubild, Karte und Sprung verwenden denselben bytegenauen Pfad', () => {
  assert.match(m, /fertig\.object\(forKey: Data\(pfad\.utf8\) as NSData\)/);
  assert.match(m, /fertig\.setObject\(bild, forKey: Data\(pfad\.utf8\) as NSData\)/);
  assert.match(c, /case \.datei\(let p\): DateiKarte\([^\n]*\)\.id\(Data\(p\.utf8\)\)/);
  assert.match(n, /guard !m\.gesperrt, let n = ort\.ziel\(in: m\.nachrichten\) else \{ return \}/);
  const sprung = teil(n, '    private func zumMedium(', '    private var mitschriftText')
  assert.match(sprung, /DispatchQueue\.main\.async \{\s*guard sprungFolge == stand, !m\.gesperrt, m\.menueStand == chat,\s*ChatMedien\.shared\.ort == ort, ort\.ziel\(in: m\.nachrichten\)\?\.id == n\.id,\s*ChatMedien\.shared\.ort\.ziel\(in: m\.nachrichten\)\?\.id == n\.id else \{ return \}\s*leser\.scrollTo/);
  assert.match(n, /if !m\.ersteKarteBleibt\(ChatMedien\.shared\.ort\.ursprung, in: neueId\) \{\s*ChatMedien\.shared\.schliessen\(\)/);
  assert.match(n, /nachricht\(n, i\)\.id\(n\.id\)\.environment\(\\\.medienBeitrag, n\)/);
  assert.match(m, /if beitrag\?\.id == ziel\.nachricht \{ ziel\.ursprung = beitrag \}/);
  assert.match(m, /if ziel\.nachricht\.isEmpty \{ ziel\.liveKarte = nr \}/);
  assert.match(n, /liveTeil\.id\(m\.laufId\)\.id\(m\.laufStart\)\.id\("denkt"\)/);
  assert.match(m, /if m\.zustand == \.spielt, medien\.spielkarte == nr, let s = m\.spieler \{\s*Spieler\(/);
  assert.match(m, /Button \{ ChatMedien\.shared\.videoZeigen\(ort, karte: nr\) \}/);
  assert.match(m, /Button \{ ChatMedien\.shared\.kleinTippen\(m\) \}/);
  assert.match(n, /\.onChange\(of: m\.nachrichten\) \{ ChatMedien\.shared\.nachgeladen\(\$0\) \}/);
  assert.match(n, /if umgebung\.neu, let t = ChatText\.technikTeile\(text\), ChatText\.technikKlappbar\(t\.vorn, t\.technik, t\.rest\) \{/);
  assert.match(n, /let \(bilder, filme\) = umgebung\.neu \? ChatText\.getrennt\(extra\) : \(extra, \[\]\)\s+let galerie = ChatText\.ohneVorhandeneKarten\(bilder, in: text\)\s+let videos = ChatText\.ohneVorhandeneKarten\(filme, in: text\)[^\n]*\n[^\n]*\n\s*ForEach\(ChatNachricht\.dateiPlaetze\(videos\)\)/);
  assert.match(n, /if let t = n\.teil \{[^]*?AntwortInhalt\(text: t, stil: stil, aktionen: aktionen, nachrichtID: n\.id\)/);
});
