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
const setzen = teil('func setzen(', '/// Der Verlauf löst seine Farben');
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
  assert.match(teil('func zielFuerZug(', 'private func knopf('), /freieKnoepfe\.firstIndex \{ \$0\.frame\.minX <= punkt && punkt < \$0\.frame\.maxX \}/);
  // Die alte Ansicht wird weiter nur blasser
  assert.match(leiste, /\} else \{\s+b\.addAction\(UIAction \{ \[weak b\] _ in b\?\.alpha = 0\.5 \}, for: \.touchDown\)/);
});

test('Nur Symbole wie in der Claude-App: das gewählte gefüllt auf einer runden Fläche, der Name für VoiceOver und lange Drücken', () => {
  assert.match(setzen, /let nurSymbol = neu \|\| k\.count > 8/);
  assert.match(fuellen, /let voll = neu && x\.an \? UIImage\(systemName: x\.symbol \+ "\.fill"\) : nil\s+b\.bild\.image = \(voll \?\? UIImage\(systemName: x\.symbol\)/);
  assert.match(fuellen, /b\.showsLargeContentViewer = true\s+b\.largeContentTitle = x\.titel/);
  assert.match(leiste, /addInteraction\(UILargeContentViewerInteraction\(delegate: nil\)\)/);
  assert.match(fuellen, /b\.accessibilityLabel = x\.titel/);
  assert.match(legen, /breite = min\(64, taste\.width - 2\)[^]*y: taste\.midY - 22, width: breite, height: 44/);
  assert.match(setzen, /marke\.backgroundColor = UIColor\.label\.withAlphaComponent\(0\.09\)/);
  // Fünf Bereiche und die Kugel passen auch auf das schmalste iPhone, jede Tippfläche mindestens 44
  const kugel = zahl(layout, /let kugelPlatz: CGFloat = (\d+)/), ziel = zahl(setzen, /zielBreiten = k\.map \{ _ in (\d+) \}/);
  assert.ok(ziel >= 44 && 320 - 16 >= kugel + 16 + 4 * ziel);
  assert.ok(kugel >= 48 + 8);
});

test('Kein Kasten, keine Linie, kein Ring: Die Seite verschwindet weich unter der Leiste', () => {
  assert.doesNotMatch(leiste, /\bring\b|\bschatten\b/);
  assert.match(setzen, /for v in \[linie, hinten, farbe\] \{ v\.isHidden = neu \}/);
  assert.match(leiste, /auslauf\.colors = \[f\.withAlphaComponent\(0\)\.cgColor, f\.withAlphaComponent\(0\.94\)\.cgColor, f\.cgColor\]/);
  assert.match(leiste, /auslauf\.isHidden = !neu/);
  assert.match(layout, /auslauf\.frame = bounds/);
  assert.match(leiste, /hasDifferentColorAppearance\(comparedTo: previousTraitCollection\) \{ grund\(\) \}/);
  // Die alte Ansicht behält ihren Kasten in der Farbe der Seite
  assert.match(setzen, /if !neu, let bg = bg \{ farbe\.backgroundColor = bg\.withAlphaComponent\(0\.92\) \}/);
  assert.match(layout, /linie\.frame = CGRect\(x: 0, y: 0, width: bounds\.width/);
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
  assert.match(leiste, /kugelbild\.bewegen\(neu && !ruhig && !isHidden\)\s+drehen\.isEnabled = neu && !still/);
  assert.match(leiste, /override var isHidden: Bool \{ didSet \{ kugelAbgleichen\(\) \} \}/);
  assert.match(setzen, /kugelbild\.isHidden = !neu[\s\S]*?kugelAbgleichen\(\)/);
  assert.match(leiste, /func loslassen\(\) \{\s+kugelbild\.gedrueckt = false/);
  assert.match(teil('func kugelHalten(', 'private func kugelDrehen('), /loslassen\(\)\s+liveStart\?\(\)/);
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
