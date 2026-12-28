import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const lesen = (name) => readFileSync(new URL('../Hubai/' + name, import.meta.url), 'utf8');
const karte = lesen('Freigabe.swift'), nativ = lesen('Nativ.swift');
const teil = (text, von, bis) => {
  const a = text.indexOf(von), b = text.indexOf(bis, a + von.length);
  assert.ok(a >= 0 && b > a, von);
  return text.slice(a, b);
};

test('Die Ja-Karte zeigt Satz, jede Angabe ungekürzt und den Grund, bevor er Ja sagt', () => {
  const body = teil(karte, 'struct FreigabeKarte: View', 'private var knoepfe');
  assert.match(body, /Text\(verbatim: f\.satz\)/);
  assert.match(body, /if f\.wartet \{\s+if !f\.erklaert\.isEmpty \{ saetze \}\s+if !f\.angaben\.isEmpty \{ AngabenListe\(angaben: f\.angaben,[^]*if f\.gekuerzt \{ ganzLesen \}\s+if !f\.technik\.isEmpty \{ technik \}[^]*"Warum ein Ja: " \+ f\.warum[^]*knoepfe/);
  assert.doesNotMatch(karte, /lineLimit\(\d/);
  // Kein Markdown und keine Links aus fremdem Text, jeder Wert mit eigenem Rand
  const liste = teil(karte, 'private struct AngabenListe', 'private struct FreigabeGanz');
  assert.match(liste, /Text\(verbatim: a\.name\)[^]*a\.stuecke\(\)[^]*Text\(verbatim: t\.isEmpty \? " " : t\)[^]*\.overlay\(alignment: \.leading\)/);
  assert.match(nativ, /map\(ChatFreigabe\.init\)/);
  assert.doesNotMatch(nativ, /Darf ich/);
});

test('Lange Werte sind vor dem Ja ganz zu lesen', () => {
  assert.match(teil(karte, 'private var technik: some View', 'private var ganzLesen'), /if technikAuf \{\s+AngabenListe\(angaben: f\.technik,[^]*if f\.technikGekuerzt \{ ganzLesen \}/);
  assert.match(teil(karte, 'private struct FreigabeGanz', '\n}\n'), /HubaiAPI\.post\("freigabe-inhalt", \["id": id\]\)/);
});

test('Nur eine Antwort zur Zeit. Was schiefging, bleibt an der Karte stehen', () => {
  const f = teil(nativ, 'func freigabe(_ f: ChatFreigabe, ja: Bool) async {', 'func melden(');
  assert.match(f, /guard !gesperrt, !freigabeUnterwegs\.contains\(f\.id\) else \{ return \}[^]*freigabeUnterwegs\.insert\(f\.id\)\s+defer \{ freigabeUnterwegs\.remove\(f\.id\) \}/);
  assert.match(f, /await laden\(\)[^]*guard gen == generation, let grund else \{ return \}[^]*case "wartet":\s+freigabeFehler\[f\.id\] = grund\s+if offen \{ unklar\.insert\(f\.id\) \}.*\s+case "erledigt" where !ja: melden\("Das hast du schon bestätigt\.", 4\)\s+case "erledigt" where karte\?\.gut == true:[^]*melden\("Erledigt"\)\s+case nil: melden\(grund, 4\)/);
  assert.match(karte, /\.disabled\(unterwegs\)/);
  assert.match(nativ, /\$0\.status == "ja" \|\| \(\$0\.status == "wartet" && freigabeFehler\[\$0\.id\] != nil\) \}\.map\(\\\.id\)\)\.subtracting\(freigabeUnterwegs\)/);
  // Die neue Karte zeigt ihren Anfang, auch wenn beim Öffnen noch ein Sprung ans Ende geplant ist
  assert.match(nativ, /func zurKarte[^]*guard let id, amEnde else \{ return \}\s+zurStelle\(id, leser, \.top\)[^]*sprungFolge &\+= 1[^]*if sprungFolge == stand \{ leser\.scrollTo\(id, anchor: anker\) \}/);
  // Verrutschte Karten: kein Ja auf Verdacht. Schon entschieden: Es gilt, was hubai sagt
  assert.match(f, /if ja, let kartenSeit, kartenSeit\.duration\(to: \.now\) < \.milliseconds\(600\) \{ return \}/);
  assert.match(nativ, /if f != freigaben \{\s+kartenSeit = \.now/);
  assert.match(f, /ja && stand == "nein" \? "Das hast du schon abgelehnt\."\s+: !ja && \["ja", "erledigt", "fehler"\]\.contains\(stand\) \? "Das hast du schon bestätigt\."/);
  assert.match(nativ, /freigaben = \[\]; freigabeFehler = \[:\]/);
});

test('Abgelaufenes und Gescheitertes bleibt zu lesen, Erledigtes und Abgelehntes nicht', () => {
  assert.match(karte, /var zeigen: Bool \{ offen \|\| status == "abgelaufen" \|\| unterbrochen \|\| !gut \}/);
  assert.match(nativ, /ForEach\(m\.freigaben\.filter\(\\\.zeigen\)\) \{ f in freigabeKarte\(f\)\.id\(f\.id\) \}/);
  assert.match(karte, /"Abgelaufen", "clock", stil\.leise, "Es ist nichts passiert\./);
});

test('Ein Schritt, der auf sein Ja wartet, trägt keinen Haken und wird nicht abgeschnitten', () => {
  assert.match(nativ, /var zeichen: String \{ fehler \? "xmark" : wartet \? "clock" : "checkmark" \}/);
  assert.match(nativ, /wartet: s\["wartet"\] as\? Bool \?\? false/);
  assert.match(nativ, /var arbeitet: Bool \{ offen && !wartet \}/);
  assert.match(nativ, /Image\(systemName: s\.zeichen\)/); assert.match(nativ, /Image\(systemName: f\.arbeitet \? "circle\.fill" : f\.zeichen\)/);
  assert.match(nativ, /f\.wartet \? "Um dein Okay gebeten" : "Fertig"/);
  assert.match(nativ, /\.lineLimit\(f\.wartet \|\| schrift\.isAccessibilitySize \? nil : 1\)/);
});

const geht = (b, a) => spawnSync(b, a, { stdio: 'ignore' }).status === 0;
test('Technisches ist zugeklappt, alles andere steht offen da, und ein älterer Stand zeigt alles', { timeout: 300_000 }, (t) => {
  const selbst = geht('swiftc', ['--version']), docker = !selbst && geht('docker', ['image', 'inspect', 'swift:6.0']);
  if (!selbst && !docker) return t.skip('Kein Swift-Übersetzer');
  const quelle = 'import Foundation\n' + teil(karte, '/// Eine Ja-Karte im Chat', 'struct FreigabeKarte: View') + `
func p(_ b: Bool, _ t: String) { if !b { print("FEHLER", t) } }
func k(_ json: String) -> ChatFreigabe { ChatFreigabe(try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [String: Any]) }
let b = k(#"{"id":"1","aufgabe":"befehl","status":"wartet","wunsch":"Hubai möchte Sprachaufnahmen in Text umwandeln","erklaert":[{"art":"unklar","text":"Ganz sicher ist das nicht."},{"art":"neuartig","text":"Neu"},{"art":"ok","text":""}],"angaben":[["Grund","Zwei Aufnahmen"],["Befehl","[4389 Zeichen]"],["Zeit","60"]],"technik":[1,2,9,-1],"laenge":4389,"kopf":"cd /tmp"}"#)
p(b.satz == "Hubai möchte Sprachaufnahmen in Text umwandeln" && b.angaben.map(\\.name) == ["Grund"] && !b.gekuerzt, "offen steht nur der Grund")
p(b.technik.map(\\.name) == ["Befehl mit 4389 Zeichen, er beginnt mit", "Zeit"] && b.technik[0].wert == "cd /tmp" && b.technikGekuerzt, "der Befehl ist zugeklappt und ganz zu lesen")
p(b.erklaert.map(\\.art) == [.unklar, .unklar] && b.erklaert[0].gesprochen.hasPrefix("Nicht sicher: "), "Unbekanntes gilt als unklar")
let g = k(#"{"id":"2","aufgabe":"ueberweisen","status":"wartet","erklaert":[{"art":"achtung","text":"Zurückholen geht dann nicht."}],"angaben":[["Empfänger","A"],["IBAN","DE"],["Betrag","5 €"],["Zweck","Miete"]],"technik":[]}"#)
p(g.angaben.count == 4 && g.technik.isEmpty && !g.gekuerzt && !g.technikGekuerzt && g.erklaert.first?.art == .achtung, "bei Geld bleibt alles offen")
let a = k(#"{"id":"3","aufgabe":"befehl","status":"wartet","angaben":[["Befehl","[900 Zeichen]"]],"technik":[0],"laenge":900,"kopf":"ls"}"#)
p(a.angaben.count == 1 && a.technik.isEmpty && a.gekuerzt && a.erklaert.isEmpty, "ohne Sätze steht alles offen da")
let o = k(#"{"id":"4","aufgabe":"mail-senden","status":"wartet","erklaert":[],"angaben":[["Text","Hallo\\n[5000 Zeichen]"],["Kennung","x"]],"technik":[1]}"#)
p(o.gekuerzt && !o.technikGekuerzt && o.technik.map(\\.name) == ["Kennung"], "langer offener Wert")
let r = k(#"{"id":"5","aufgabe":"x","status":"wartet","erklaert":[],"args":{"a":1},"technik":"kaputt"}"#)
p(r.angaben.map(\\.name) == ["a"] && r.technik.isEmpty, "Rohdaten")
let q = k(#"{"id":"6","aufgabe":"x","status":"wartet","erklaert":[],"args":{"a":1,"b":2},"technik":[0]}"#)
p(q.angaben.count == 2 && q.technik.isEmpty, "Stellen gelten nur für die Angaben, zu denen sie gehören")
print("fertig")
`;
  const ordner = mkdtempSync(join(tmpdir(), 'freigabe-'));
  try {
    writeFileSync(join(ordner, 'main.swift'), quelle);
    const bauen = 'swiftc -swift-version 5 -suppress-warnings main.swift -o /tmp/freigabe && /tmp/freigabe';
    const r = selbst ? spawnSync('sh', ['-c', bauen], { cwd: ordner, encoding: 'utf8' }) : spawnSync('docker', ['run', '--rm', '--network', 'none', '-v', ordner + ':/w:ro', '-w', '/w', 'swift:6.0', 'sh', '-c', bauen], { encoding: 'utf8' });
    assert.equal(r.stdout + r.stderr, 'fertig\n');
  } finally { rmSync(ordner, { recursive: true, force: true }); }
});
