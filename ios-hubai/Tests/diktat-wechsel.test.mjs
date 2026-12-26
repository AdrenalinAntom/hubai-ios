import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { swiftLauf } from './uebersetzen.mjs';
const app=readFileSync(new URL('../Hubai/HubaiApp.swift',import.meta.url),'utf8');

test('Manuelles Diktat wechselt vor einer Minute, ein alter Zeitgeber beendet keine neue Aufnahme',()=>{
  assert.match(app,/nutzerStop = true\s+motor\.stop\(\)\s+motor\.inputNode\.removeTap\(onBus: 0\)\s+anfrage\?\.endAudio\(\)\s+lokaleFristStarten\(\)/);
  assert.match(app,/func abbrechen\(\) \{\s+webTrennen\(\)[\s\S]+?nachlaeufeVerwerfen\(\)\s+vorabWeg\(\)/);
  assert.match(app,/if !auslaeufe.isEmpty \{ unterbrochen = true \}\s+nachlaeufeVerwerfen\(\)/);
  assert.match(app,/if nachSchnitt \{ letztesFinaleAbwarten\(\); return \}/);
  const wechsel=app.slice(app.indexOf('private func abschnittWechseln()'),app.indexOf('private func abschnittAbgeben()'));
  assert.match(wechsel,/if !pauseBeendet && !mithoeren \{\s+DispatchQueue.main.asyncAfter\(deadline: .now\(\) \+ 45\)/);
  assert.match(wechsel,/self.lauf == l, self.anfrage === a,\s+self.laeuftNoch, !abschnittFertig/);
  assert.match(wechsel,/naechsteAnfrage = anfrageErstellen\(erkenner\)\s+abschnittAbgeben\(\)\s+anfrage\?.endAudio\(\)\s+neueAufgabe\(\)/);
  assert.doesNotMatch(wechsel,/motor\.(stop|start)\(/);
  assert.match(wechsel,/if let nr = auslauf [\s\S]+?diktat\.uebernehmen\(transkript.formattedString[\s\S]+?return\s+\}/);
});

test('Swift · 40 Abschnitte im selben Mikrofonstrom, jedes Paket genau einmal in WAV und Erkennung',t=>{
  const quelle=app.slice(app.indexOf('final class SprachAufnahme {'),app.indexOf('/// Je Erkennungsauftrag.'));
  const r=swiftLauf({'Test.swift':`import Foundation
final class AVAudioPCMBuffer {
    let frameLength: Int
    let format: Format
    struct Format { let sampleRate: Double }
    let floatChannelData: [[Float]]?
    let nr: Int
    init(_ nr: Int, _ rate: Double = 16000, _ frames: Int = 16000, _ pegel: Float? = nil) {
        frameLength=frames;format=Format(sampleRate:rate);self.nr=nr
        floatChannelData = [Array(repeating: pegel ?? Float(nr % 2), count: frames)]
    }
}
final class SFSpeechAudioBufferRecognitionRequest {
    var ids = [Int]()
    func append(_ buffer: AVAudioPCMBuffer) { ids.append(buffer.nr) }
}
${quelle}
@main struct Test {
    static func main() {
        let ton = SprachAufnahme()
        var a = SFSpeechAudioBufferRecognitionRequest()
        ton.verbinden(a)
        for nr in 0..<40 {
            let erstes = nr * 45
            for i in erstes..<(erstes+45) { ton.anhaengen(AVAudioPCMBuffer(i)) }
            let neu = SFSpeechAudioBufferRecognitionRequest()
            let wav = ton.schneiden(weiter: neu)!
            precondition(wav.count == 44 + 45 * 32000 && ton.sekunden == 0)
            precondition(a.ids == Array(erstes..<(erstes+45)))
            for i in 0..<45 {
                precondition(wav[44+i*32000] == ((erstes+i) % 2 == 0 ? 0 : 255))
            }
            a = neu
        }
        precondition(ton.schneiden() == nil)
        ton.anhaengen(AVAudioPCMBuffer(1800))
        precondition(a.ids.isEmpty)
        ton.leeren()
        ton.anhaengen(AVAudioPCMBuffer(1,16000,1600,0.5))
        let kurz=ton.schneiden(kurzBehalten:true)!
        precondition(ton.nutzlaenge==3200)
        precondition(kurz.count==9644 && kurz[3243]==63 && kurz.dropFirst(3244).allSatisfy{$0==0})
        precondition(ton.schneiden(kurzBehalten:true)==nil)
        for rate in [48000.0,44100.0] {
            let b=SprachAufnahme()
            for i in 0..<1055 {b.anhaengen(AVAudioPCMBuffer(i,rate,2048,0.5))}
            let laut=b.schneiden(weiter:SFSpeechAudioBufferRecognitionRequest())!
            for i in 0..<10 {b.anhaengen(AVAudioPCMBuffer(i,rate,2048,0))}
            let still=b.schneiden()!
            precondition(still.dropFirst(44).allSatisfy{$0==0})
            precondition(laut.count == 44+2*Int(ceil(1055.0*2048*16000/rate)))
            precondition(laut.last==63)
        }
    }
}`});
  if(!r)return t.skip('Swift fehlt');
  assert.equal(r.code,0,r.aus);
});

test('Swift · verspätete Endergebnisse beim Wechsel, Stopp vor dem alten Finale und abgelaufene Zeitgeber',t=>{
  // Die echten Methoden aus Sprache, mit simulierter Uhr und kontrollierten Apple-Antworten.
  const teil=(von,bis)=>app.slice(app.indexOf(von),app.indexOf(bis,app.indexOf(von)));
  assert.match(app,/\.completeFileProtectionUnlessOpen\]/);
  assert.match(app,/try h\.read\(upToCount: n\), d\.count == n else [^\n]+\s+ton\.append\(d\)\s+\}\s+entfernen\(nr\)/);
  assert.match(app,/func webStopp\([\s\S]*?guard webBesitzer === controller, webAufnahme == aufnahme[\s\S]*?if !verwerfen && !pauseBeendet \{ zumPruefenStoppen\(\) \}/);
  const stop=teil('    func stop() {\n        guard anfrage != nil','    private func stopIntern()').replace('.now() + 1.5','.now() + 15');
  assert.match(stop,/func stop/);
  const r=swiftLauf({'Lauf.swift':`import Foundation
extension Int {static func seconds(_ n:Int) -> Int {n}}
enum DispatchQueue {
    static let main = Uhr()
    class Uhr {
        var termine = [Int:[()->Void]]()
        func async(_ aktion:()->Void) { aktion() }
        func asyncAfter(deadline: Int, execute: @escaping ()->Void) { termine[deadline,default:[]].append(execute) }
        func tick(_ zeit: Int) { termine[zeit]!.removeFirst()() }
    }
}
extension Int { static func now() -> Int { 0 } }
enum Hinweis { case dictation }
class SFSpeechAudioBufferRecognitionRequest {
    var shouldReportPartialResults=false, requiresOnDeviceRecognition=false, addsPunctuation=false
    var taskHint = Hinweis.dictation, contextualStrings = [String]()
    func endAudio() {}
}
struct Wort { let timestamp:Double; var duration=1.0; var substring="" }
struct Text { let formattedString:String; let segments:[Wort] }
struct Ergebnis { let bestTranscription:Text; let isFinal:Bool }
class SFSpeechRecognizer {
    var supportsOnDeviceRecognition=true
    var antworten=[(Ergebnis?,Error?)->Void]()
    func recognitionTask(with a:SFSpeechAudioBufferRecognitionRequest, _ f:@escaping (Ergebnis?,Error?)->Void)->Aufgabe {
        antworten.append(f); return Aufgabe()
    }
    func gib(_ i:Int, _ s:String, _ ab:Double, _ fertig:Bool=false) {
        antworten[i](Ergebnis(bestTranscription: Text(formattedString:s,segments:[Wort(timestamp:ab)]),isFinal:fertig),nil)
    }
}
typealias SFSpeechRecognitionTask = Aufgabe
class Aufgabe { var beendet=false;func cancel(){beendet=true} }
enum SprachAufnahme {static func wav(_ pcm:Data)->Data { Data(count:44)+pcm }}
class Aufnahme {
    func verbinden(_ a:SFSpeechAudioBufferRecognitionRequest?) {}
    func leeren() {}
    var sekunden:Double { kurz ? 0.1 : 0.5 }
    var kurz=false
    var nutzlaenge=15956
    var lang=false
    var gemischt=false
    var brummen=0.0
    var weiss=false
    var bipolar=false
    var stoerung=false
    var rauschen=false
    var leer=false
    var still=false
    func schneiden(weiter:SFSpeechAudioBufferRecognitionRequest? = nil, kurzBehalten:Bool=false) ->Data? {
        nutzlaenge = kurz ? 3200 : 15956
        if lang {
            nutzlaenge=1440000
            var d=Data(count:1440044)
            for i in stride(from:44,to:3244,by:2) {d[i]=UInt8(100+i%111)}
            return d
        }
        if brummen > 0 {
            var d=Data(count:44)
            for i in 0..<(nutzlaenge/2) {
                let zeit = 2*Double.pi*Double(i)/16000
                let zweite = brummen==2000 && gemischt ? sin(2500*zeit) : 0
                var wert=Int16(2000*(sin(brummen*zeit)+zweite)).littleEndian
                withUnsafeBytes(of:&wert) {d.append(contentsOf:$0)}
            }
            return d
        }
        if weiss {
            var d=Data(count:16000)
            var seed:UInt32=41
            for i in stride(from:44,to:d.count,by:2) {
                seed = seed &* 1664525 &+ 1013904223
                let v=Int16(Int(seed >> 24)-128)
                d[i]=UInt8(truncatingIfNeeded:v)
                d[i+1]=UInt8(truncatingIfNeeded:v >> 8)
            }
            return d
        }
        if bipolar {
            var d=Data(count:kurz ? 9644 : 16000)
            for i in stride(from:44,to:44+nutzlaenge,by:4) {d[i]=1;d[i+2]=255;d[i+3]=255}
            return d
        }
        if stoerung {
            var d=Data(repeating:1,count:16000)
            d[8001]=120
            return d
        }
        if rauschen {
            var d=Data(count:16000)
            var seed:UInt32=41
            for i in stride(from:44,to:d.count,by:2) {
                seed = seed &* 1664525 &+ 1013904223
                d[i]=UInt8(seed >> 26)
            }
            return d
        }
        if leer || kurz && !kurzBehalten {return nil}
        var d=Data(count:kurz ? 9644 : 16000)
        if !still {
            for i in stride(from:44,to:3244,by:2) {d[i]=UInt8(100+i%111)}
        }
        return d
    }
}
${teil('private struct DiktatAbschnitt {','/// Spracherkennung am iPhone')}
class Sprache {
    let erkenner:SFSpeechRecognizer? = SFSpeechRecognizer()
    var anfrage:SFSpeechAudioBufferRecognitionRequest?,aufgabe:Aufgabe?
    let aufnahme=Aufnahme()
    var lauf=1,vorlauf=0,fremdZuvor=0,offen=0,stoppNr:Int?,unterbrochenNr=Set<Int>()
    var pauseBeendet=false,mithoeren=false,schliesst=false,fertigGemeldet=false,nutzerStop=false
    var mitVergleich=true,gesprochen=false
    var text="",teilText="",wortStand="",roh=[String](),genau=[Int:String](),unterbrochen=false, gesendet=[Int]()
    var wachSeit=Date(),letzteSprache=Date(),warten=6
    var laeuftNoch:Bool { !nutzerStop && !schliesst }
    func vorabWeg(){};func wach(_ b:Bool){};func stopIntern(){}
    func melden(_ daten:[String:Any]){};func dazwischen(_ t:Text)->Bool {false}
    static func nurWoerter(_ t:String)->String {t}
    struct Motor {
        func stop(){}
        var inputNode:Motor {self}
        func removeTap(onBus:Int){}
    }
    let motor=Motor()
    var vorab:(zeit:Date,aufgabe:Int)?
    var laengen=[Int]()
    var serie=false, verzoegert=false, abbruch = -1
    func abgebrochen(){hubaiAntwort(lauf,0,nil)}
    func geliefert(_ nr:Int){hubaiAntwort(lauf,nr,"Teil")}
    var rest=false
    func restAntwort(){hubaiAntwort(lauf,1,"nicht")}
    var mitServer=false
    func hubaiFragen(_ nr:Int,_ daten:Data,vorab:Int? = nil) {
        gesendet.append(nr)
        laengen.append(daten.count)
        if serie {
            offen+=1
            netzAbbruch[nr] = { [weak self] in
                guard let s=self else {return}
                s.abbruch=nr
                if !s.verzoegert {s.hubaiAntwort(s.lauf,nr,nil)}
            }
        }
        if rest && nr==1 {offen+=1}
        if mitServer && nr==0 {offen+=1;warten=22}
    }
    func antwort(_ t:String){hubaiAntwort(lauf,0,t)}
    ${stop}
    var fertig=[String](),unsicher=false
    func fertigMelden(){if !fertigGemeldet {unsicher = !auslaeufe.isEmpty;fertigGemeldet=true;nachlaeufeVerwerfen();fertig.append(gesamt())}}
    ${teil('private func gesamt() -> String','    /// vorab: Die Aufnahme')}
    ${teil('private func nachlaufBeendet(', '    private func letztesFinaleAbwarten() {')}
    ${teil('private func letztesFinaleAbwarten() {','    private func fertigMelden()')}
    func knackserTest() {
        aufnahme.nutzlaenge=3200
        for basis:UInt8 in [0,1,128,255] {
            for i in [44,46,48,50,360,802,3242] {
                var wav=Data(repeating:basis,count:3244)
                wav[i]=232;wav[i+1]=3
                wav.append(Data(count:6400))
                precondition(nurGrundrauschen(wav))
            }
        }
        aufnahme.nutzlaenge=15956
    }
    func mischtoene() {
        for n in 2...79 {
            var rest=Data(count:44+3200)
            for i in 0..<n {rest.append(contentsOf:[0,i%2==0 ? 13 : 26])}
            aufnahme.nutzlaenge=rest.count-44
            precondition(!nurGrundrauschen(rest))
        }
        var signal=Data(count:44)
        aufnahme.nutzlaenge=6400
        for i in 0..<3200 {
            let v = i%16==0 ? 7 : (i%2==0 ? -1 : 0)
            var x=Int16(v*(i<1600 ? 1000 : 1200)).littleEndian
            withUnsafeBytes(of:&x) {signal.append(contentsOf:$0)}
        }
        precondition(!nurGrundrauschen(signal))
        aufnahme.nutzlaenge=15956
        for anzahl in 1...7 {
            var wav=Data(count:44)
            for i in 0..<8000 {
                var wert=0.0
                for f in 1...anzahl {wert += 2000*sin(Double(f*i)*Double.pi/8)}
                var v=Int16(wert.rounded()).littleEndian
                withUnsafeBytes(of:&v) {wav.append(contentsOf:$0)}
            }
            precondition(!nurGrundrauschen(wav))
        }
    }
    func gleichanteil(_ leise:Bool=false)->Bool {
        var wav=Data(count:44)
        for i in 0..<4800 {
            var sample:Int16 = leise ? (i%80<40 ? 16 : 48) : (i%64<32 ? 4000 : 12000)
            withUnsafeBytes(of:&sample) { wav.append(contentsOf:$0) }
        }
        return nurGrundrauschen(wav)
    }
    func leise(_ wert:Int16, konstant:Bool=false)->Bool {
        var wav=Data(count:44)
        for i in 0..<4800 {
            var sample:Int16 = !konstant && (i<1600 || i>=3200) ? 0 : (i%64<32 ? wert : (wert == .min ? .max : -wert))
            withUnsafeBytes(of:&sample) { wav.append(contentsOf:$0) }
        }
        return nurGrundrauschen(wav)
    }
    func platzTest() throws {
        let klein = TonAblage(maxBloecke: 1)
        let daten=Data(repeating:1,count:32000)
        try klein.ablegen(0,daten)
        try klein.ablegen(1,daten)
        precondition(klein.notstopp && klein.ende==1 && klein.nummern==[1,0])
        let rest=try klein.holen(1)
        let anfang=try klein.holen(0)
        precondition(anfang==daten && rest==daten && klein.isEmpty)
        let d = TonAblage()
        let alt=Data(repeating:1,count:72000)
        try d.ablegen(0,alt)
        for nr in 1...80 {
            let paket=Data(repeating:UInt8(nr),count:112000+nr)
            try d.ablegen(nr,paket)
            precondition(d.ende==7)
            let gelesen=try d.holen(nr)
            precondition(gelesen==paket && d.ende==3)
        }
        let gelesen=try d.holen(0)
        precondition(gelesen==alt && d.ende==0)
    }
    func beginnen(){neueAufgabe()}
    func abbrechen(){nachlaeufeVerwerfen()}
    func verwerfen(){abbrechen()}
    var ohneReste:Bool {nachlaeufe.isEmpty && wartenderTon.isEmpty && auslaeufe.isEmpty}
    func anhalten(){pruefungAngefordert=true;nutzerStop=true;lokaleFristStarten()}
    func ohneFinale(){abschliessen()}
    func kurzerStopp(){aufnahme.kurz=true;zumPruefenStoppen()}
}
@main struct Test {
    static func main() {
        let grenze=Sprache()
        try! grenze.platzTest()
        grenze.knackserTest()
        grenze.mischtoene()
        precondition(!grenze.gleichanteil() && !grenze.gleichanteil(true))
        for wert:Int16 in [-32768,-66,-65,-64,-1,0,1,64,65,66,32767] {
            precondition(grenze.leise(wert) == (wert == 0))
            precondition(grenze.leise(wert,konstant:true) == (wert == 0))
        }
        for fall in 0...66 {
            DispatchQueue.main.termine.removeAll()
            let s=Sprache(), a=s.erkenner!
            s.mitServer=[18,20,21,28,29,30].contains(fall)
            s.aufnahme.lang = fall==52
            s.aufnahme.still = fall==7
            s.aufnahme.rauschen = fall==62 || fall==38 || fall==39 || (43...46).contains(fall)
            s.beginnen()
            if fall==66 {
                a.gib(0,"Vorschau",0)
                s.unterbrochen=true
                s.stop()
                a.gib(0,"Vorschau und Ende",0,true)
                precondition(s.gesendet.isEmpty && s.fertig==["Vorschau und Ende"] && s.unterbrochen)
                continue
            }
            if fall==63 {
                s.mitServer=true
                s.zumPruefenStoppen()
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                precondition(s.gesendet==[0])
                s.antwort("Erster Satz")
                precondition(s.fertig==["Erster Satz"] && s.unterbrochen)
                continue
            }
            if fall==64 {
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                precondition(s.gesendet.isEmpty)
                s.mitServer=true
                s.zumPruefenStoppen()
                a.gib(1,"weiter",0,true)
                s.antwort("Anfang")
                precondition(s.fertig==["Anfang weiter"] && s.unterbrochen)
                continue
            }
            if fall==60 {
                a.gib(0,"Warte",0,true)
                s.stop()
                a.gib(1,"",0,true)
                precondition(s.gesendet==[0] && s.fertig==["Warte"] && s.unterbrochen)
                continue
            }
            if fall==0 {a.gib(0,"erster Satz",0);a.gib(0,"zweiter Satz",3)}
            if fall==2 {a.gib(0,"Wir fahren nach Bonn",0)}
            if fall==6 {a.gib(0,"Entwurf",0)}
            let erste=s.aufgabe!
            DispatchQueue.main.tick(45)
            precondition(a.antworten.count == 2 && s.gesendet == ([0,2,6].contains(fall) ? [0] : []))
            s.aufnahme.still=false
            if fall==65 {
                a.gib(0,"Bitte",0,true)
                s.rest=true
                s.aufnahme.kurz=true
                s.zumPruefenStoppen()
                a.gib(1,"",0,true)
                s.restAntwort()
                precondition(s.fertig==["Bitte nicht"] && s.gesendet==[0,1] && s.unterbrochen)
                continue
            }
            if fall>=61 {
                s.aufnahme.rauschen=false
                s.stop()
                a.gib(1,"weiter",0,true)
                a.gib(0,fall==61 ? "Warte" : "",0,true)
                precondition(s.gesendet.isEmpty && !s.unterbrochen && s.fertig==[fall==61 ? "Warte weiter" : "weiter"])
                continue
            }
            if fall==59 {
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                a.gib(1,"",0,true)
                s.unterbrochen=true
                s.stop()
                a.gib(2,"",0,true)
                precondition(s.gesendet.isEmpty && s.fertig.count==1 && s.unterbrochen && s.ohneReste)
                continue
            }
            if fall==58 {
                s.serie=true
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                s.serie=false
                a.gib(1,"dazwischen",0,true)
                s.serie=true
                a.antworten[2](nil,NSError(domain:"Test",code:1))
                s.aufnahme.leer=true
                s.zumPruefenStoppen()
                precondition(s.gesendet.last==0)
                s.verzoegert=true
                DispatchQueue.main.tick(90)
                precondition(s.abbruch==0 && s.gesendet.last==0 && s.fertig.isEmpty)
                s.abgebrochen()
                precondition(s.gesendet.last==2 && s.fertig.isEmpty)
                s.geliefert(2)
                precondition(s.fertig.count==1 && s.unterbrochen)
                continue
            }
            if fall>=56 {
                s.aufnahme.gemischt=fall==57
                a.gib(0,"Fertig",0,true)
                s.aufnahme.brummen=2000
                s.zumPruefenStoppen()
                a.gib(1,"",0,true)
                precondition(s.gesendet==[0,1] && s.unterbrochen)
                continue
            }
            if fall>=54 {
                a.gib(0,"Fertig",0,true)
                s.aufnahme.brummen=fall==54 ? 50 : 60
                s.zumPruefenStoppen()
                a.gib(1,"",0,true)
                precondition(s.fertig==["Fertig"] && !s.unterbrochen && s.gesendet==[0])
                continue
            }
            if fall==52 {
                s.serie=true
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                for i in 1...4 {a.antworten[i](nil,NSError(domain:"Test",code:1))}
                s.aufnahme.lang=false
                s.aufnahme.leer=true
                s.zumPruefenStoppen()
                precondition(DispatchQueue.main.termine[90] != nil)
                for nr in 0...4 {
                    precondition(s.gesendet.last==nr && s.offen==1)
                    s.geliefert(nr)
                }
                precondition(s.fertig==["Teil Teil Teil Teil Teil"] && s.unterbrochen)
                continue
            }
            if fall==51 {
                a.gib(0,"Fertig",0,true)
                s.aufnahme.bipolar=true
                s.kurzerStopp()
                a.gib(1,"",0,true)
                precondition(s.fertig==["Fertig"] && !s.unterbrochen && s.gesendet==[0])
                continue
            }
            if fall==50 {
                s.serie=true
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                s.aufnahme.leer=true
                s.zumPruefenStoppen()
                DispatchQueue.main.tick(90)
                precondition(s.fertig.count==1 && s.unterbrochen && s.ohneReste)
                s.geliefert(0)
                precondition(s.fertig.count==1)
                continue
            }
            if fall==48 {
                s.serie=true
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                s.zumPruefenStoppen()
                a.gib(1,"danach",0,true)
                precondition(s.offen==2)
                DispatchQueue.main.tick(6)
                DispatchQueue.main.tick(6)
                precondition(s.fertig.isEmpty)
                s.geliefert(0)
                precondition(s.fertig==["Teil danach"] && s.unterbrochen)
                s.geliefert(1)
                precondition(s.fertig.count==1)
                continue
            }
            if fall==47 || fall==49 || fall==53 {
                s.aufnahme.weiss=fall==53
                a.gib(0,"Fertig",0,true)
                s.aufnahme.stoerung=fall==47
                s.aufnahme.bipolar=fall==49
                for i in 1...80 {a.gib(i,"",0,true)}
                s.zumPruefenStoppen()
                a.gib(81,"",0,true)
                precondition(s.fertig==["Fertig"] && !s.unterbrochen && s.gesendet==[0] && s.ohneReste)
                continue
            }
            if fall>=43 {
                s.aufnahme.rauschen=false
                s.aufnahme.leer=true
                s.serie=true
                s.zumPruefenStoppen()
                precondition(s.gesendet.isEmpty)
                if fall==43 {
                    a.gib(0,"",0,true)
                    precondition(s.gesendet.isEmpty && !s.unterbrochen && s.fertig==[""])
                } else {
                    if fall==44 {a.antworten[0](nil,NSError(domain:"Test",code:1))}
                    if fall==45 {DispatchQueue.main.tick(6); a.gib(0,"",0,true)}
                    if fall==46 {a.gib(0,"Teil",0,true)}
                    precondition(s.gesendet==[0] && s.fertig.isEmpty)
                    s.geliefert(0)
                    precondition(s.fertig==["Teil"] && s.unterbrochen == (fall != 46))
                }
                continue
            }
            if fall>=38 {
                if fall==38 || fall==39 {
                    if fall==38 { a.antworten[0](nil,NSError(domain:"Test",code:1)) }
                    else { DispatchQueue.main.tick(44) }
                    s.aufnahme.rauschen=false
                    s.aufnahme.leer=true
                    s.zumPruefenStoppen()
                    precondition(s.gesendet==[0] && s.unterbrochen)
                } else {
                    a.gib(0,"Fertig",0,true)
                    s.aufnahme.rauschen=true
                    s.zumPruefenStoppen()
                    if fall==40 {a.antworten[1](nil,NSError(domain:"Test",code:1))}
                    if fall==41 {DispatchQueue.main.tick(6)}
                    if fall==42 {a.gib(1,"bitte",0,true)}
                    precondition(s.gesendet==[0,1] && s.unterbrochen == (fall != 42))
                }
                continue
            }
            if fall>=36 {
                a.gib(0,"Fertig",0,true)
                s.aufnahme.rauschen=true
                for i in 1...80 {a.gib(i,"",0,true)}
                if fall==36 {
                    s.aufnahme.rauschen=false
                    s.anhalten()
                    a.gib(81,"danach",0,true)
                    precondition(s.fertig==["Fertig danach"] && s.gesendet==[0,1])
                } else {
                    s.zumPruefenStoppen()
                    a.gib(81,"",0,true)
                    precondition(s.fertig==["Fertig"] && s.gesendet==[0])
                }
                precondition(!s.unterbrochen && s.ohneReste)
                continue
            }
            if fall==35 {
                s.serie=true
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                for i in 1...80 {a.gib(i,"",0,true)}
                precondition(s.gesendet.isEmpty)
                s.aufnahme.leer=true
                s.zumPruefenStoppen()
                precondition(s.gesendet==[0] && s.offen==1 && s.laengen==[44+81*(16000-44)])
                s.geliefert(0)
                precondition(s.ohneReste && s.unterbrochen && s.fertig==["Teil"])
                continue
            }
            if fall==34 {
                a.antworten[0](nil,NSError(domain:"Test",code:1))
                for i in 1...4 {
                    s.aufnahme.kurz=true
                    a.gib(i,"",0,true)
                }
                s.lauf+=1
                s.verwerfen()
                precondition(s.gesendet.isEmpty && s.ohneReste)
                continue
            }
            if fall>=31 {
                if fall != 33 {a.gib(0,"Fertig",0,true)}
                s.aufnahme.leer=true
                if fall==32 {a.gib(1,"",0,true)}
                s.zumPruefenStoppen()
                if fall==33 {a.gib(0,"Fertig",0,true)}
                precondition(s.fertig==["Fertig"] && !s.unterbrochen && s.gesendet==[0])
                continue
            }
            if fall>=28 {
                if fall==28 {a.gib(0,"",0,true)}
                if fall==29 {a.antworten[0](nil,NSError(domain:"Test",code:1))}
                if fall==30 {DispatchQueue.main.tick(44)}
                s.anhalten()
                a.gib(1,"danach",0,true)
                precondition(s.fertig.isEmpty)
                s.antwort("Alles von vorher")
                precondition(s.fertig==["Alles von vorher danach"] && s.unterbrochen && s.gesendet==[0,1])
                continue
            }
            if fall>=26 {
                s.rest=true
                s.aufnahme.kurz=true
                a.gib(1,"",0,true)
                precondition(s.gesendet.isEmpty)
                if fall==27 {a.gib(0,"Bitte",0,true)}
                s.aufnahme.still=true
                s.zumPruefenStoppen()
                s.restAntwort()
                if fall==26 {a.gib(0,"Bitte",0,true)}
                precondition(s.gesendet==[0,1] && s.fertig==["Bitte nicht"] && s.unterbrochen)
                continue
            }
            if fall>=24 {
                s.rest=true
                a.gib(0,"Bitte",0,true)
                if fall==24 {
                    s.kurzerStopp()
                    a.gib(1,"",0,true)
                } else {
                    s.aufnahme.kurz=true
                    a.gib(1,"",0,true)
                    s.aufnahme.still=true
                    s.zumPruefenStoppen()
                }
                precondition(s.gesendet==[0,1] && s.fertig.isEmpty)
                s.restAntwort()
                precondition(s.fertig==["Bitte nicht"] && s.unterbrochen)
                continue
            }
            if fall>=22 {
                a.gib(0,"Warte",0,true)
                s.aufnahme.still=true
                if fall==22 {a.gib(1,"",0,true)}
                else {a.antworten[1](nil,NSError(domain:"Test",code:1))}
                s.aufnahme.still=false
                s.anhalten()
                a.gib(2,"danach",0,true)
                precondition(s.fertig==["Warte danach"] && !s.unterbrochen && s.gesendet==[0,1])
                continue
            }
            if fall==19 {
                a.gib(0,"Fertig",0,true)
                s.aufnahme.still=true
                s.zumPruefenStoppen()
                a.gib(1,"",0,true)
                precondition(s.fertig==["Fertig"] && !s.unterbrochen && s.gesendet==[0])
                continue
            }
            if fall>=20 {
                a.gib(0,"Bitte",0)
                if fall==20 {s.antwort("Bitte nicht warten")}
                a.gib(0,"Bitte weiter",0)
                if fall==21 {s.antwort("Bitte nicht warten")}
                a.gib(0,"Bitte warten",0,true)
                s.anhalten()
                a.gib(1,"danach",0,true)
                precondition(s.fertig==["Bitte nicht warten danach"] && !s.unterbrochen)
                continue
            }
            if fall==18 {
                s.zumPruefenStoppen()
                a.gib(1,"danach",0,true)
                a.gib(0,"Warte",0,true)
                precondition(s.offen==1 && s.warten==22)
                for _ in 0..<2 { DispatchQueue.main.tick(6) }
                precondition(s.fertig.isEmpty)
                s.antwort("Warte bitte")
                DispatchQueue.main.tick(22)
                precondition(s.fertig == ["Warte bitte danach"] && !s.unterbrochen)
                continue
            }
            if fall==17 {
                s.zumPruefenStoppen()
                DispatchQueue.main.tick(6)
                precondition(s.fertig.isEmpty)
                DispatchQueue.main.tick(6)
                precondition(s.fertig.count == 1 && s.unterbrochen && s.unsicher)
                continue
            }
            if fall>=15 {
                a.gib(0,"Bitte",0,true)
                s.zumPruefenStoppen()
                precondition(s.gesendet==[0,1])
                precondition(DispatchQueue.main.termine[15] == nil)
                if fall==15 {a.gib(1,"nicht",0,true)}
                DispatchQueue.main.tick(6)
                if fall==15 {precondition(s.fertig==["Bitte nicht"] && !s.unterbrochen)}
                else {precondition(s.unterbrochen)}
                continue
            }
            if fall>=13 {
                a.gib(0,"erster Teil",0,true)
                s.aufnahme.kurz=true
                if fall==13 {a.antworten[1](nil,NSError(domain:"Test",code:1))}
                else {a.gib(1,"",0,true)}
                s.anhalten()
                a.gib(2,"danach",0,true)
                precondition(s.unterbrochen && s.fertig == ["erster Teil danach"])
                continue
            }
            if fall>=10 {
                a.gib(0,"erster Teil",0,true)
                s.kurzerStopp()
                precondition(s.fertig.isEmpty)
                if fall==10 { a.gib(1,"nicht",0,true) }
                if fall==11 { a.gib(1,"",0,true) }
                DispatchQueue.main.tick(6)
                if fall==10 {precondition(s.fertig==["erster Teil nicht"] && !s.unterbrochen)}
                else {precondition(s.unterbrochen)}
                continue
            }
            if fall==9 {
                s.lauf += 1
                s.verwerfen()
                precondition(erste.beendet && s.ohneReste)
                DispatchQueue.main.tick(44)
                continue
            }
            if fall==7 {
                a.gib(0,"",0,true)
                s.nutzerStop=true
                a.gib(1,"vollständig",0,true)
                DispatchQueue.main.tick(45)
                precondition(s.fertig==["vollständig"] && !s.unterbrochen && s.offen==0)
                continue
            }
            if fall==8 {s.warten=22}
            s.anhalten()
            if fall==8 {
                precondition(DispatchQueue.main.termine[6]?.count == 1)
                a.gib(1,"danach",0)
                s.ohneFinale()
            } else { a.gib(1,"danach",0,true) }
            if fall==8 {
                DispatchQueue.main.tick(6)
                precondition(s.fertig==["danach"] && s.unsicher && erste.beendet && s.ohneReste)
                continue
            }
            precondition(s.fertig.isEmpty)
            precondition(DispatchQueue.main.termine[3] == nil)
            if fall==3 { DispatchQueue.main.tick(44) }
            if fall==4 { a.antworten[0](nil,NSError(domain:"Test",code:1)) }
            else if fall==5 || fall==6 { a.gib(0,"",0,true) }
            else if fall==2 { a.gib(0,"Wir fahren nach Berlin morgen",0,true) }
            else { a.gib(0,"zweiter Satz ergänzt",3,true) }
            if fall != 3 { DispatchQueue.main.tick(44) }
            DispatchQueue.main.tick(45)
            if fall>=3 { precondition(s.unterbrochen) }
            else if fall==2 { precondition(s.fertig==["Wir fahren nach Berlin morgen danach"]) }
            else { precondition(s.fertig == [(fall==0 ? "erster Satz " : "") + "zweiter Satz ergänzt danach"]) }
            precondition(s.offen==0 && a.antworten.count==2)
            precondition(s.gesendet.sorted() == [0,1])
        }
    }
}`});
  if(!r)return t.skip('Swift fehlt');
  assert.equal(r.code,0,r.aus);
});
