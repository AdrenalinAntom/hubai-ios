import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { spawnSync } from 'node:child_process';

const swift=readFileSync(new URL('../Hubai/HubaiApp.swift',import.meta.url),'utf8');
const kern=swift.slice(swift.indexOf('private struct DiktatAbschnitt {'),swift.indexOf('/// Spracherkennung am iPhone'));
const aufgabe=swift.slice(swift.indexOf('private func neueAufgabe()'),swift.indexOf('private func abschnittAbgeben()'));
const antwort=swift.slice(swift.indexOf('private func hubaiAntwort('),swift.indexOf('private func abschliessen()'));

test('Manuelles Diktat behält Text bei leerem Ende und trennt Zeitfenster je Erkennungsauftrag',()=>{
  assert.ok(kern.includes('guard !neu.isEmpty else { return text }'));
  assert.ok(kern.includes('ab > ende') && kern.includes('bis > ab'));
  assert.ok(aufgabe.includes('var diktat = DiktatAbschnitt()'));
  assert.match(aufgabe,/if self\.pauseBeendet \{[\s\S]+else \{[\s\S]+diktat\.uebernehmen\(/);
  assert.match(aufgabe,/first\?\.timestamp[\s\S]+\.timestamp \+ \$0\.duration/);
});

test('Nur vollständige Nachbesserung, auch bei neuer iPhone-Fassung nach Stopp',()=>{
  assert.ok(kern.includes('guard fund') && kern.includes('while let wort'));
  const abgleich=swift.slice(swift.indexOf('private func abgleichen(_ nr:'),swift.indexOf('private var nachSchnitt'));
  assert.match(antwort,/vorschlaege\[nr\] = t\s+abgleichen\(nr\)/);
  assert.match(abgleich,/pauseBeendet \?[\s\S]+DiktatAbschnitt\.vollstaendig\(t, fuer: roh\[nr\]\)[\s\S]+genau\[nr\] = !echoVerdacht && passt \? t : nil/);
  assert.match(aufgabe,/self\.roh\[nr\] = self\.teilText[\s\S]+!self\.pauseBeendet[\s\S]+self\.abgleichen\(nr\)/);
  assert.ok(swift.includes('for i in 0..<roh.count { teile.append(genau[i] ?? roh[i]) }'));
});

// Echte Swift-Logik ohne Mikrofon, Netzwerk oder App. Auf Rechnern mit Swift automatisch ausführen.
test('Swift · Pause, kumulatives Finale, Korrektur, lange und kurze Lücken',t=>{
  const r=spawnSync('swift',['-'],{encoding:'utf8',input:'import Foundation\n'+kern+String.raw`
private var d = DiktatAbschnitt()
precondition(d.uebernehmen("Bitte nicht", ab: 0, bis: 1) == "Bitte nicht")
precondition(d.uebernehmen("Bitte nicht löschen", ab: 0, bis: 2) == "Bitte nicht löschen")
precondition(d.uebernehmen(" ", ab: 0, bis: 0) == "Bitte nicht löschen")
precondition(d.uebernehmen("löschen", ab: 1, bis: 2) == "Bitte nicht löschen")
precondition(d.uebernehmen("nur", ab: 4, bis: 5) == "Bitte nicht löschen nur")
precondition(d.uebernehmen("nur prüfen", ab: 4, bis: 6) == "Bitte nicht löschen nur prüfen")
precondition(d.uebernehmen("Bitte nicht löschen", ab: 0, bis: 2) == "Bitte nicht löschen nur prüfen")
precondition(d.uebernehmen("Bitte nicht löschen, nur prüfen.", ab: 0, bis: 6) == "Bitte nicht löschen, nur prüfen.")
precondition(DiktatAbschnitt.vollstaendig("Bitte, NICHT löschen!", fuer: "bitte nicht löschen"))
precondition(!DiktatAbschnitt.vollstaendig("Bitte jetzt löschen", fuer: "bitte nicht löschen"))
precondition(!DiktatAbschnitt.vollstaendig("Bitte nicht", fuer: "Bitte nicht löschen"))
let lang = (0..<900).map { "Wort\($0)" }
precondition(!DiktatAbschnitt.vollstaendig(lang.suffix(600).joined(separator:" "), fuer: lang.joined(separator:" ")))
precondition(DiktatAbschnitt.vollstaendig(lang.joined(separator:" "), fuer: lang.joined(separator:" ")))
`});
  if(r.error?.code==='ENOENT') return t.skip('Kein Swift-Interpreter');
  assert.equal(r.status,0,r.stderr);
});
