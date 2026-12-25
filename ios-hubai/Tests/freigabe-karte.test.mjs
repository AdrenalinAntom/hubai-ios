import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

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
  assert.match(body, /if f\.wartet \{\s+if !f\.angaben\.isEmpty \{ AngabenListe\(angaben: f\.angaben,[^]*"Warum ein Ja: " \+ f\.warum[^]*if f\.gekuerzt \{[^]*knoepfe/);
  assert.doesNotMatch(karte, /lineLimit\(\d/);
  // Kein Markdown und keine Links aus fremdem Text, jeder Wert mit eigenem Rand
  const liste = teil(karte, 'private struct AngabenListe', 'private struct FreigabeGanz');
  assert.match(liste, /Text\(verbatim: a\.name\)[^]*a\.stuecke\(\)[^]*Text\(verbatim: t\.isEmpty \? " " : t\)[^]*\.overlay\(alignment: \.leading\)/);
  assert.match(nativ, /map\(ChatFreigabe\.init\)/);
  assert.doesNotMatch(nativ, /Darf ich/);
});

test('Lange Werte sind vor dem Ja ganz zu lesen', () => {
  assert.match(karte, /gekuerzt = laenge > 0 \|\| zeilen\.contains \{ \$0\.wert\.range\(of: "\(\?m\)\^\\\\\[\\\\d\+ Zeichen\\\\\]\$", options: \.regularExpression\) != nil \}/);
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
  assert.match(f, /if ja, \(0\.\.<0\.6\)\.contains\(Date\(\)\.timeIntervalSince\(kartenSeit\)\) \{ return \}/);
  assert.match(nativ, /if f != freigaben \{\s+kartenSeit = Date\(\)/);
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
  assert.match(nativ, /Image\(systemName: s\.zeichen\)/); assert.match(nativ, /Image\(systemName: f\.offen \? "circle\.fill" : f\.zeichen\)/);
  assert.match(nativ, /\.lineLimit\(f\.wartet \|\| schrift\.isAccessibilitySize \? nil : 1\)/);
});
