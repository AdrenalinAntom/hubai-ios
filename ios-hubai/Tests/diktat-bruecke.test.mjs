import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
const swift = readFileSync(new URL('../Hubai/HubaiApp.swift', import.meta.url), 'utf8');
const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const chat = nativ.split('final class ChatMikro:')[1].split('\n}')[0];
const methode = name => chat.split('func ' + name + '(')[1]?.split('\n    }')[0] ?? '';

test('Einzelchat – ein überholter Stopp oder Abbruch lässt die neue Aufnahme in Ruhe', () => {
  assert.match(chat,/var hatMikro: Bool \{ mikroStart == Sprache\.shared\.startNr \}/);
  assert.match(methode('start'),/Sprache\.shared\.start\([\s\S]+mikroStart = Sprache\.shared\.startNr/);
  assert.match(methode('stop'),/guard hatMikro else \{ sendenNachStopp = false; return \}\s+guard bereit else[\s\S]+Sprache\.shared\.stop\(\)/);
  assert.match(methode('abbrechen'),/let meine = hatMikro[\s\S]+aufnahme = UUID\(\)[\s\S]+if meine \{ Sprache\.shared\.abbrechen\(\) \}/);
  // Nur verdeckt: Neu kommt das Gesagte ins Feld, die alte Ansicht bricht ab, auch einen ausstehenden Versand.
  // Geschlossen oder gesperrt: Alles endet.
  assert.match(nativ,/\.onDisappear \{[^}]+\sif !umgebung\.neu \{ mic\.abbrechen\(\) \}\s+else if [^{}]+\{ mic\.stop\(\) \}\s+\}/);
  assert.match(methode('abbrechen'),/fertig = nil[\s\S]+sendenNachStopp = false/);
  assert.match(nativ,/modell\.sperren\(\); mikro\.abbrechen\(auchAbgabe: true\)/);
});

test('Einzelchat – bei Wechsel vor der Erlaubnis wird nur der alte Versuch beendet', () => {
  const engine = swift.split('final class Sprache {')[1];
  assert.match(engine,/func start\(melden:[^\n]+startErsetzt: \(\(\) -> Void\)\? = nil[\s\S]*?self\.startErsetzt\?\(\)\s+self\.startErsetzt = startErsetzt[\s\S]*?requestAuthorization/);
  for (const f of ['private func los(id:', 'private func ende(fehler:']) {
    assert.match(engine.split(f)[1].split('\n    }')[0], /startErsetzt = nil/);
  }
  assert.match(engine,/func abbrechen\(\) \{[^}]*startErsetzt\?\(\)\s+startErsetzt = nil/);
  assert.match(methode('start'),/startErsetzt: \{ \[weak self\] in\s+Task \{ @MainActor in\s+guard let self, self\.aufnahme == nummer else \{ return \}\s+self\.mikroWechsel\(\)/);
});

test('Einzelchat – ein verdrängtes Endergebnis geht einmal in den Entwurf und nie direkt in den Versand', () => {
  const eingang = methode('empfang').replace(/\/\/[^\n]*/g, '');
  assert.match(eingang,/if !hatMikro \{\s+guard d\["fertig"\] as\? Bool == true else \{ return \}\s+mikroWechsel\(d\["text"\] as\? String \?\? ""\)\s+return/);
  const wechsel = methode('mikroWechsel');
  assert.match(wechsel,/anzeige\?\.beimWechsel\(ergebnis\) \{ text = stand \}\s+else if !ergebnis\.isEmpty \{ text = ergebnis \}/);
  assert.match(wechsel,/guard hoert \|\| abgegeben else \{ return \}[\s\S]*?sendenNachStopp = false[\s\S]+let f = fertig; fertig = nil\s+f\?\(text, "/);
  assert.doesNotMatch(wechsel,/Sprache\.shared|abschicken\(/);
  assert.match(nativ,/eingabe = mitDiktat\(text, nach: eingabe\)[\s\S]*?guard direkt, fehler == nil, hatText else \{ return \}/);
});

test('Einzelchat – erlaubte Aktionen beim Start, während der Aufnahme und im Abschluss', () => {
  // Modell der Schutzbedingungen im Swift-Code, ohne Mikrofon oder echten Versand.
  const stopp = methode('stop'), abbruch = methode('abbrechen'), eingang = methode('empfang');
  for (const phase of ['startet', 'bereit', 'prüft']) {
    for (const wechsel of [false, true]) {
      for (const aktion of ['stopp', 'abbrechen', 'warten']) {
        const bereit = phase !== 'startet', prueft = phase === 'prüft';
        const stoppMoeglich = aktion === 'stopp' && !prueft && (!wechsel || !stopp.includes('guard hatMikro'));
        const verwerfen = aktion === 'abbrechen' || (stoppMoeglich && !bereit);
        const abgebrochen = verwerfen && (!wechsel || !abbruch.includes('if meine'));
        const gestoppt = stoppMoeglich && bereit;
        const ende = !verwerfen && wechsel && (bereit || swift.includes('self.startErsetzt?()'));
        const nurEntwurf = ende && eingang.includes('if !hatMikro') && methode('mikroWechsel').includes('sendenNachStopp = false');
        const fall = [phase, wechsel, aktion].join('/');
        assert.equal(abgebrochen, !wechsel && (aktion === 'abbrechen' || (aktion === 'stopp' && !bereit)), fall);
        assert.equal(gestoppt, !wechsel && phase === 'bereit' && aktion === 'stopp', fall);
        assert.equal(nurEntwurf, wechsel && aktion !== 'abbrechen', fall);
      }
    }
  }
});
test('Diktat – Kennung bleibt an der Rückmeldung der ursprünglichen Aufnahme', () => {
  assert.match(swift,/window\.HUBAI_MIKRO_ID=true;/);
  assert.match(swift,/UUID\(uuidString: \$0\)/);
  assert.match(swift,/Sprache\.shared\.start\(controller: self, id: id, aufnahme: aufnahme, dokument: seite\)/);
  const start = swift.slice(swift.indexOf('func start(controller:'),swift.indexOf('func webStopp('));
  assert.match(start,/if let aufnahme \{ daten\["aufnahme"\] = aufnahme \}[\s\S]*c\?\.senden\(daten, dokument: dokument\)/);
  // Ohne Fehler hielte die Seite das Ende für eine Sprechpause und schaltete das Mikrofon gleich wieder ein.
  assert.match(start,/if daten\["unterbrochen"\] as\? Bool == true \{ daten\["fehler"\] = "[^"]+" \}\s+c\?\.senden/);
  assert.match(swift,/DispatchQueue\.main\.async \{\s*if let dokument, self\.seite != dokument \{ return \}\s*self\.web\.evaluateJavaScript/);
  assert.doesNotMatch(start,/daten\["aufnahme"\] = (self\.)?webAufnahme/);
});
test('Diktat – nur der Besitzer darf stoppen oder eine Berechtigungsabfrage verwerfen', () => {
  assert.match(swift,/Sprache\.shared\.webStopp\(controller: self, aufnahme: aufnahme/);
  assert.match(swift,/guard webBesitzer === controller, webAufnahme == aufnahme else \{ return \}\s+if verwerfen && aufnahme != nil \{\s+abbrechen\(\)/);
  assert.match(swift,/func start\(melden:[^\n]+\n\s+webTrennen\(\)/);
  assert.match(swift,/func abbrechen\(\) \{\s+webTrennen\(\)\s+lauf \+= 1\s+startNr \+= 1/);
  assert.match(swift,/if self\.startNr == nr \{ self\.los\(id: nil\)/);
});

test('Diktat – Dokumentwechsel und WebKit-Ende beenden nur das zugehörige Webmikrofon',()=>{
  const block=name=>swift.split(name)[1].split('\n    }')[0];
  for (const weg of ['didCommit n:', 'func webViewWebContentProcessDidTerminate(']) {
    assert.match(block(weg),/Sprache\.shared\.webSeiteBeenden\(controller: self\)/);
  }
  assert.doesNotMatch(block('didStartProvisionalNavigation n:'),/webSeiteBeenden/);
  assert.match(block('func webSeiteBeenden('),/guard webBesitzer === controller else \{ return \}\s+abbrechen\(\)/);
  assert.match(swift,/requestAuthorization \{ st in\s+DispatchQueue\.main\.async \{\s+guard self\.startNr == nr else \{ return \}[\s\S]*?requestRecordPermission/);
  for(const name of ['private func fertigMelden()', 'private func ende(fehler:']) {
    assert.match(block(name),/webBesitzer = nil\s+webAufnahme = nil/);
  }
});
