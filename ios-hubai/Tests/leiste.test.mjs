// Quellprüfungen für die Leiste unten im neuen Aussehen, kein Gerätetest.
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const leiste = swift.slice(swift.indexOf('final class HubaiLeiste:'), swift.indexOf('struct PfeilBeschriftung:'));
const teil = (von, bis) => {
  const a = leiste.indexOf(von), b = leiste.indexOf(bis, a);
  assert.ok(a >= 0 && b > a, von);
  return leiste.slice(a, b);
};
const taste = teil('final class LeistenTaste:', 'private let band');
const setzen = teil('func setzen(', '/// Rand und Schatten');
const legen = teil('func markeLegen()', 'func markeBlenden(');
const blenden = teil('func markeBlenden(', '// Web-Geste');
const fuellen = teil('func fuellen(', 'override func layoutSubviews()');
const layout = teil('override func layoutSubviews()', '// Der Hubai-Knopf ragt');
const zahl = (text, muster) => { const t = text.match(muster); assert.ok(t, muster); return Number(t[1]); };

test('Eine dauerhafte Markierung liegt hinter allen Knöpfen, der Knopf selbst färbt nur noch das Ziel', () => {
  assert.match(leiste, /private let marke = UIView\(\)/);
  assert.equal(leiste.match(/insertSubview\(marke, at: 0\)/g)?.length, 1);
  assert.doesNotMatch(setzen, /marke\.removeFromSuperview|addSubview\(marke\)/);
  assert.match(setzen, /marke\.isHidden = !neu/);
  assert.match(leiste, /marke\.isUserInteractionEnabled = false/);
  assert.match(fuellen, /b\.backgroundColor = ziel \? akzent\.withAlphaComponent\(0\.2\) : \.clear/);
  assert.match(layout, /ausrichten = false\s+markeLegen\(\)/);
});

test('Die Markierung gleitet nur beim Wechsel der Auswahl und beginnt an der sichtbaren Stelle', () => {
  assert.match(setzen, /let gleich = neu && warNeu && halb == stelle && freieKnoepfe\.count == k\.count[\s\S]*?\$0\.titel == \$1\.titel && \$0\.symbol == \$1\.symbol/);
  // Neue Belegung und unsichtbare Leiste, Schrift und Breite: ohne Gleiten
  assert.match(setzen, /if !gleich \|\| window == nil \|\| isHidden \|\| alpha < 0\.01 \{ markeSofort = true \}/);
  assert.match(leiste, /preferredContentSizeCategory \{\s+markeSofort = true\s+setzen\(belegung,/);
  assert.match(layout, /if band\.frame\.width != flaeche\.width \{ markeSofort = true \}\s+band\.frame = flaeche/);
  assert.match(legen, /let sofort = markeSofort \|\| still\s+markeSofort = false/);
  assert.match(legen, /if sofort \|\| \(marke\.layer\.presentation\(\) \?\? marke\.layer\)\.opacity < 0\.01 \{\s+marke\.layer\.removeAllAnimations\(\)\s+legen\(\)\s+\} else if platz != markePlatz \{\s+Self\.federn\(still: still, schritt: legen\)/);
  // Ohne aktiven Bereich und beim Umsortieren auf das Ziel selbst blendet sie aus
  assert.match(legen, /guard let i = auswahl, i != markierung, [^{]*else \{\s+markeBlenden\(0, sofort: sofort\)\s+return/);
  assert.match(blenden, /options: \[\.beginFromCurrentState,/);
  const feder = teil('static func federn(', 'override func traitCollectionDidChange');
  assert.match(feder, /guard !still else \{ schritt\(\); return \}\s+UIView\.animate\([\s\S]*usingSpringWithDamping: daempfung[\s\S]*options: \[\.beginFromCurrentState, \.allowUserInteraction\]/);
});

test('Bei gleicher Belegung bleiben die Knöpfe stehen, nur das neu gewählte Symbol federt auf', () => {
  assert.match(setzen, /if gleich \{\s+for \(i, x\) in k\.enumerated\(\) \{ fuellen\(freieKnoepfe\[i\], x, [^}]*\}\s+if wechsel, !markeSofort, !still, let i = aktiv \{ freieKnoepfe\[i\]\.aufspringen\(\) \}\s+return\s+\}/);
  assert.ok(setzen.indexOf('if gleich {') < setzen.indexOf('b.removeFromSuperview()'));
  assert.ok(setzen.indexOf('setNeedsLayout()') < setzen.indexOf('if gleich {'));
  // Eine Gruppe wechselt ihr Ziel, ohne dass der Knopf neu entsteht
  assert.match(fuellen, /b\.id = x\.id/);
  assert.match(leiste, /self\?\.tippen\?\(b\.id\)/);
  assert.match(fuellen, /b\.accessibilityTraits = x\.an \? \[\.button, \.selected\] : \.button/);
  assert.match(taste, /fromValue = 0\.82\s+auf\.toValue = 1\.0/);
});

test('Drücken verkleinert nur den Inhalt, damit Markierung und Ziel beim Ziehen echte Rahmen lesen', () => {
  assert.match(taste, /self\.inhalt\.transform = klein \? CGAffineTransform\(scaleX: 0\.92, y: 0\.92\) : \.identity/);
  assert.match(taste, /let klein = an && !still/);
  assert.doesNotMatch(taste, /self\.transform|self\.alpha/);
  assert.match(teil('func zielFuerZug(', 'private static func schrift'), /freieKnoepfe\.firstIndex \{ \$0\.frame\.minX <= punkt && punkt < \$0\.frame\.maxX \}/);
  // Die alte Ansicht wird weiter nur blasser
  assert.match(leiste, /\} else \{\s+b\.addAction\(UIAction \{ \[weak b\] _ in b\?\.alpha = 0\.5 \}, for: \.touchDown\)/);
});

test('Der Ring lässt 3 Punkte Abstand und bleibt auch im Live-Gespräch in der 64 Punkte hohen Leiste', () => {
  const strich = zahl(leiste, /ring\.layer\.borderWidth = ([\d.]+)/);
  const kugel = zahl(layout, /fab\.bounds = CGRect\(x: 0, y: 0, width: (\d+)/) - 2 * zahl(layout, /kugelbild\.frame = fab\.bounds\.insetBy\(dx: (\d+)/);
  const ueber = zahl(layout, /ring\.frame = kugelbild\.frame\.insetBy\(dx: -([\d.]+)/);
  assert.equal(strich, 1.5);
  assert.equal(ueber - strich, 3);
  assert.match(leiste, /ring\.layer\.borderColor = UIColor\(hubaiHex: "#659CFF"\)/);
  const puls = teil('func livePuls(', '@objc private func kugelHalten');
  const weit = [...puls.matchAll(/(?:puls|weit)\.toValue = ([\d.]+)/g)].map(t => Number(t[1]));
  assert.equal(weit.length, 2);
  assert.ok((kugel + 2 * ueber) * weit[0] * weit[1] <= 64);
  assert.ok(kugel + 2 * ueber <= zahl(layout, /let kugelPlatz: CGFloat = (\d+)/));
  assert.match(puls, /ring\.layer\.removeAnimation\(forKey: name\)\s+[\s\S]*?guard aktiv, neu, !still else \{ return \}/);
  assert.match(setzen, /ring\.isHidden = !neu/);
});

test('Der Schatten hat eine eigene Ansicht hinter der abschneidenden Leiste', () => {
  assert.match(leiste, /addSubview\(schatten\)\s+addSubview\(hinten\)/);
  assert.match(layout, /schatten\.layer\.shadowPath = UIBezierPath\(roundedRect: schatten\.bounds, cornerRadius: 32\)\.cgPath/);
  assert.match(leiste, /schatten\.isHidden = !neu/);
  assert.match(leiste, /hasDifferentColorAppearance\(comparedTo: previousTraitCollection\) \{ tiefe\(\) \}/);
});

test('„Bewegung reduzieren“ und Hubais „Weniger“ halten jede Bewegung der Leiste an', () => {
  assert.match(leiste, /private var still: Bool \{ ruhig \|\| UIAccessibility\.isReduceMotionEnabled \}/);
  assert.match(setzen, /self\.ruhig = neu && ruhig/);
  // Außer in „still“ selbst fragt keine Stelle nur nach der iPhone-Einstellung
  assert.equal(leiste.match(/isReduceMotionEnabled/g).length, 1);
  assert.equal(leiste.match(/druck\((?:true|false), still: self\?\.still \?\? true\)/g).length, 2);
  assert.match(leiste, /preferredContentSizeCategory \{[\s\S]*?neu: true, ruhig: ruhig, ziel: markierung\)/);
  const app = readFileSync(new URL('../Hubai/HubaiApp.swift', import.meta.url), 'utf8');
  assert.match(app, /neu: neu, ruhig: d\["ruhig"\] as\? Bool == true, ziel:/);
  assert.match(app, /ChatStil\.aus\(\["neu": true, "chat_ruhig": self\.leiste\.ruhig\]/);
});

test('Die Kugel dreht sich nur in der sichtbaren neuen Leiste und reagiert auf den Finger', () => {
  assert.match(leiste, /kugelbild\.bewegen\(neu && !ruhig && !isHidden\)/);
  assert.match(leiste, /override var isHidden: Bool \{ didSet \{ kugelAbgleichen\(\) \} \}/);
  assert.match(setzen, /kugelbild\.isHidden = !neu[\s\S]*?kugelAbgleichen\(\)/);
  assert.match(leiste, /func loslassen\(\) \{\s+kugelbild\.gedrueckt = false/);
  assert.match(teil('func kugelHalten(', 'private func loslassen()'), /loslassen\(\)\s+liveStart\?\(\)/);
  assert.match(leiste, /schwung\(\) \}, for: \.touchUpInside\)/);
  // Auch die alte Ansicht lässt los, sonst rast die Kugel nach dem Umschalten
  assert.match(leiste, /self\.kugelbild\.gedrueckt = false\s+if self\.neu \{ self\.loslassen\(\) \}/);
  assert.match(setzen, /if self\.neu != neu \{\s+kugelbild\.gedrueckt = false/);
});

test('Der Streifen zwischen Kugel und Nachbarn gehört im neuen Aussehen zur Kugel', () => {
  assert.match(leiste, /bounds\.insetBy\(dx: -rand\.width, dy: -rand\.height\)\.contains\(p\)/);
  assert.match(layout, /fab\.rand = CGSize\(width: \(kugelPlatz - 48\) \/ 2, height: 8\)/);
  assert.match(layout, /fab\.rand = \.zero/);
  assert.match(leiste, /!fab\.point\(inside: touch\.location\(in: fab\), with: nil\)/);
});
