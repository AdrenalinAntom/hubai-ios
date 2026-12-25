import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const s=readFileSync(new URL('../Hubai/Nativ.swift',import.meta.url),'utf8');
const teil=(von,bis)=>{
  const a=s.indexOf(von), b=s.indexOf(bis,a+1);
  assert.ok(a>=0 && b>a);
  return s.slice(a,b);
};
const wahl=teil('func kiSetzen(', 'func chatAendern(');
const senden=teil('func beginnen(_ text: String','func ausfuehren(');
const laden=teil('func laden(takt: Bool = false) async','func beginnen(_ text: String');
test('Bestehender Chat zeigt die KI erst nach passender Bestätigung',()=>{
  const bestehend=wahl.slice(wahl.indexOf('let gen = generation'));
  assert.doesNotMatch(wahl,/try\? await HubaiAPI.post/);
  assert.match(wahl,/if istNeu[\s\S]*UserDefaults.standard.set\(k, forKey: "hubaiKi"\)[\s\S]*return/);
  assert.match(bestehend,/try await HubaiAPI.post\("chat-ki"[\s\S]*guard gen == generation[\s\S]*j\["ki"\] as\? String\) == k, j\["fehler"\] == nil[\s\S]*ki = k\s+kiUnklar = false/);
  assert.match(bestehend,/catch \{\s*guard gen == generation else \{ return \}\s*kiUnklar = true\s*melden\(/);
});
test('Keine konkurrierende Wahl oder veraltete Abfrage und keine Übernahme in einen anderen Chat',()=>{
  assert.match(wahl,/guard !gesperrt, !sendet, !kiWechselt, geladen/);
  assert.match(s,/if !m\.geladen \{ return "Lädt …" \}/);
  assert.match(s,/if !geladen \{ return fehler \?\? "Bitte warten, bis der Chat geladen ist\."/);
  assert.match(wahl,/kiWechselt = true[\s\S]*abruf \+= 1\s*defer \{\s*if gen == generation \{\s*abruf \+= 1\s*kiWechselt = false/);
  assert.match(laden,/if !kiWechselt, let k = j\["ki"\]/);
  assert.match(teil('func wechseln(_ neu:', 'func laden(takt: Bool = false) async'),/generation \+= 1[\s\S]*kiWechselt = false\s*kiUnklar = false/);
});
test('Sperre beendet die Wahl und entwertet Abfragen, ein neuer Chat ist sendebereit',()=>{
  const modell=teil('final class ChatModell:', 'func laden(takt: Bool = false) async');
  assert.match(modell,/func sperren\(\)[\s\S]*gesperrt = true\s*generation \+= 1[\s\S]*stopp\(\)\s*kiWechselt = false\s*kiUnklar = false/);
  assert.match(modell,/func stopp\(\)[\s\S]*abruf \+= 1/);
  assert.match(modell,/init\(id:[^\n]*if istNeu \{ geladen = true/);
  assert.match(modell,/func wechseln\(_ neu:[\s\S]*geladen = ziel\.istNeu/);
});
test('Unklare oder laufende Wahl blockiert Versand, Wiederholen und Entwurfsfreigabe',()=>{
  assert.match(s,/var kiSperrhinweis: String\? \{\s*if kiWechselt[\s\S]*if kiUnklar/);
  assert.match(senden,/if let grund = kiSperrhinweis \{ melden\(grund\); return nil \}[\s\S]*vorgaenge\.append/);
  assert.match(teil('func erneut(_ n:', 'func kiSetzen('),/if let grund = kiSperrhinweis[\s\S]*return \}[\s\S]*HubaiAPI.post\("chat-nochmal"/);
  assert.match(s,/if let grund = m.kiSperrhinweis \{ m.melden\(grund\); return \}\s*if umgebung.neu/);
  assert.match(s,/!m.kiUnklar && m.ki == k\.0/);
});
