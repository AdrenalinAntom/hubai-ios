import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {test} from 'node:test'
import {swiftLauf} from './uebersetzen.mjs'

const n=readFileSync(new URL('../Hubai/Nativ.swift',import.meta.url),'utf8')
function block(anfang,ende){
  const teile=n.split(anfang)
  assert.equal(teile.length,2,anfang)
  const bis=teile[1].indexOf(ende)
  assert.ok(bis>0,ende)
  return anfang+teile[1].slice(0,bis)+ende
}

test('Erneut hochladen bleibt an der vorhandenen Kachel, Entfernen beginnt keine neue Auswahl',()=>{
  const neu=block('private func anhaengeLaden(', 'private func fotoHochladen(')
  assert.match(n,/anhangEntwuerfe\[i\]\.fehler = nil\s+anhangEntwuerfe\[i\]\.zuGross = false\s+anhaengeLaden\(\[teil\]\)/)
  assert.match(neu,/HubaiAPI\.hochladen\(daten, name: u\.lastPathComponent, kennung: teil\.id\)/)
  assert.match(neu,/anhangEntwuerfe\[i\]\.daten = daten\s+anhangEntwuerfe\[i\]\.bild = klein/)
  assert.match(neu,/let daten = teil\.daten \?\? /)
  assert.match(neu,/fehler\.domain == "Hubai", fehler\.code == 409 \{\s+anhangEntwuerfe\[i\]\.fehler = "Bitte entferne diesen Anhang und wähle ihn neu aus\."/)
  assert.match(n,/let pfad = try await HubaiAPI\.hochladen\(daten, name: name\)/)
})

test('Bei einem Konflikt bleibt Entfernen möglich, die Kachel bietet keine Endlosschleife an',()=>{
  const kachel=block('private func anhangKachel(', 'private func entwurfsDateiOeffnen')
  assert.match(n,/fehler\.code == 409 \{[^}]*anhangEntwuerfe\[i\]\.neuWaehlen = true/)
  assert.match(n,/teil\.neuWaehlen \? "" : hinweis/)
  assert.match(kachel,/let aktion = teil\.neuWaehlen \? "neu auswählen"/)
  assert.match(kachel,/gesperrt: teil\.neuWaehlen, medium: teil\.bild != nil, oeffnen:[\s\S]*?!anhangEntwuerfe\[i\]\.neuWaehlen,/)
  assert.match(kachel,/teil\.neuWaehlen \? "exclamationmark\.triangle\.fill" : "arrow\.clockwise\.circle\.fill"/)
  assert.match(kachel,/\.disabled\(gesperrt\)[\s\S]*?Button\(role: \.destructive, action: entfernen\)/)
  assert.doesNotMatch(kachel.split('Button(role: .destructive, action: entfernen)')[1],/\.disabled\(/)
})

// Originales Anlegen der Anfrage, Kachel und letzter Schritt nach der Bildaufbereitung.
// Ein lokaler Empfänger hält die Anfragen fest und lässt die erste Antwort ausfallen.
test('Foto und Video behalten bei späterem Tipp Name, Bytes und Uploadkennung',()=>{
  const api=block('static func hochladen(_ daten:', '\n    }')
  const entwurf=block('private struct AnhangEntwurf:', '\n}')
  const laden=block('let kennung = String(teil.id.uuidString.prefix(8))','\n    }')
  assert.match(api,/URLSession\.shared\.data\(for: r\)/)
  const s=String.raw`
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct PhotosPickerItem {}
struct UIImage {}
${entwurf}
private actor Empfang {
    var anfragen: [URLRequest] = []
    func data(for r: URLRequest) throws -> (Data, URLResponse) {
        anfragen.append(r)
        if anfragen.count == 1 || anfragen.count == 3 { throw URLError(.networkConnectionLost) }
        let konflikt = anfragen.count == 8
        let j = konflikt ? ["fehler":"Bitte neu auswählen."] : ["abgelegt":"Eingang/Test"]
        return (try JSONSerialization.data(withJSONObject: j),
            HTTPURLResponse(url:r.url!, statusCode:konflikt ? 409 : 200, httpVersion:nil, headerFields:nil)!)
    }
}
private enum URLSession { static let shared = Empfang() }
private enum HubaiAPI {
    static let basis = URL(string:"https://beispiel.invalid")!
    ${api}
}

private final class Auswahl {
    static var zeit = "10-30-10"
    static func stempel() -> String { zeit }
    var anhangEntwuerfe = [AnhangEntwurf(),AnhangEntwurf()]
    func laden(_ i: Int, _ video: Bool, _ daten: Data) async throws -> String {
        let teil = anhangEntwuerfe[i]
        ${laden}
}
@main struct Probe {
    static func main() async throws {
        let a = Auswahl(), bytes = Data([0,1,128,255])
        do { _ = try await a.laden(0,false,bytes); preconditionFailure() }
        catch let e as URLError { precondition(e.code == .networkConnectionLost) }
        Auswahl.zeit = "10-35-10"
        let pfad = try await a.laden(0,false,bytes)
        precondition(pfad == "Eingang/Test")
        do { _ = try await a.laden(1,true,bytes); preconditionFailure() }
        catch let e as URLError { precondition(e.code == .networkConnectionLost) }
        Auswahl.zeit = "10-37-22"
        _ = try await a.laden(1,true,bytes)
        let datei = AnhangEntwurf(datei:URL(fileURLWithPath:"/A+B & Ä.txt"))
        for _ in 1...2 {
            _ = try await HubaiAPI.hochladen(bytes,name:datei.datei!.lastPathComponent,kennung:datei.id)
        }
        _ = try await HubaiAPI.hochladen(bytes,name:"Alt")
        do {
            _ = try await HubaiAPI.hochladen(Data([42]),name:datei.datei!.lastPathComponent,kennung:datei.id)
            preconditionFailure()
        } catch { let e = error as NSError; precondition(e.domain == "Hubai" && e.code == 409) }
        let rs = await URLSession.shared.anfragen
        precondition(rs.count == 8)
        precondition(rs[7].value(forHTTPHeaderField:"x-hubai-upload") == datei.id.uuidString)
        let ids = [a.anhangEntwuerfe[0].id,a.anhangEntwuerfe[1].id,datei.id]
        precondition(Set(ids).count == 3)
        let namen = ["Foto 10-30-10-" + String(ids[0].uuidString.prefix(8)) + ".jpg",
                     "Video 10-35-10-" + String(ids[1].uuidString.prefix(8)) + ".mov", "A+B & Ä.txt"]
        for (i,r) in rs.prefix(7).enumerated() {
            precondition(r.httpMethod == "POST" && r.httpBody == bytes && r.url?.path == "/z/hochladen")
            precondition(r.value(forHTTPHeaderField:"x-zentrale") == "1")
            let id = r.value(forHTTPHeaderField:"x-hubai-upload")
            if i == 6 { precondition(id == nil); continue }
            let teile = URLComponents(url:r.url!,resolvingAgainstBaseURL:false)!.queryItems!
            precondition(teile == [URLQueryItem(name:"ordner",value:"Eingang"),
                                  URLQueryItem(name:"name",value:String(namen[i/2]))])
            precondition(id == ids[i/2].uuidString)
            if i%2 == 1 { precondition(r.url == rs[i-1].url) }
        }
        print("Upload OK")
    }
}
`
  const r=swiftLauf({'Upload.swift':s})
  assert.ok(r)
  assert.equal(r.code,0,r.aus)
  assert.equal(r.aus.trim(),'Upload OK')
})
