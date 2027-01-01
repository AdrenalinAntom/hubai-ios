import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';

const swift = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const neu = swift.slice(swift.indexOf('private var anhangStreifen:'), swift.indexOf('private var alterAnhangStreifen:'));
const zahl = muster => Number(neu.match(muster)?.[1]);
const inhalt = readFileSync(new URL('../Hubai/ChatInhalt.swift', import.meta.url), 'utf8');
const karte = inhalt.slice(inhalt.indexOf('struct DateiKarte:'), inhalt.indexOf('// MARK: Link-Vorschau'));

test('Größe nur aus einer erfolgreichen Kopfantwort für genau diese Datei', () => {
  const abruf = inhalt.slice(inhalt.indexOf('private static var groessen'), inhalt.indexOf('// MARK: Datei-Karte'));
  assert.match(abruf, /r\.httpMethod = "HEAD"/);
  assert.match(abruf, /r\.setValue\("1", forHTTPHeaderField: "x-zentrale"\)/);
  assert.match(abruf, /h\.statusCode == 200, h\.url == url/);
  assert.match(abruf, /h\.value\(forHTTPHeaderField: "Content-Length"\)/);
  assert.match(abruf, /bytes >= 0/);
  assert.match(abruf, /bytes == 0 \? "0 Byte"/);
  assert.doesNotMatch(abruf, /expectedContentLength|\.httpMethod = "GET"/);
});

test('Nur laufende Anfragen derselben Adresse zusammenlegen und spätere Karten neu prüfen', () => {
  assert.match(inhalt, /@MainActor private static var groessen: \[URL: Task<String\?, Never>\]/);
  assert.match(inhalt, /@MainActor\s+static func groesse\(_ url: URL\) async -> String\?/);
  assert.match(inhalt, /if let aktiv = groessen\[url\] \{ return await aktiv\.value \}/);
  assert.match(inhalt, /groessen\[url\] = abruf\s*defer \{ groessen\[url\] = nil \}\s*return await abruf\.value/);
  assert.match(karte, /info\?\.url == u/);
  assert.match(karte, /\.task\(id: u\)[\s\S]*DateiHelfer\.groesse\(u\)[\s\S]*guard !Task\.isCancelled[\s\S]*info = /);
});

test('Gleichnamige Dokumente im Verlauf zeigen den Ordner und behalten die direkten Aktionen', () => {
  assert.match(karte, /let ordner = \(pfad as NSString\)\.deletingLastPathComponent/);
  assert.match(karte, /if stil\.neu, !ordner\.isEmpty \{\s*Text\(verbatim: ordner\)/);
  assert.match(karte, /truncationMode\(stil\.neu \? \.middle : \.tail\)/);
  assert.match(karte, /Button \{ aktionen\.oeffnen\(u\) \} label:/);
  assert.match(karte, /aktionen\.teilen\(u,/);
  assert.match(karte, /\.contextMenu \{[\s\S]*DateiDetails\(name: \(pfad as NSString\)\.lastPathComponent, ordner: ordner\)/);
  assert.match(karte, /\.sheet\(item: \$details\)/);
});

test('Entwurf unterscheidet Ablageordner, lokale Dateien geben nur den Namen preis', () => {
  assert.match(neu, /let ordner = \(p as NSString\)\.deletingLastPathComponent/);
  assert.match(neu, /Text\(verbatim: ordner\)/);
  assert.match(neu, /anhangPaar\(name, "öffnen", hoehe, abstand, ordner: ordner/);
  assert.match(neu, /teil\.datei\?\.lastPathComponent/);
  assert.doesNotMatch(neu, /teil\.datei\?\.(path|absoluteString|deletingLastPathComponent)/);
  assert.match(neu, /\.contextMenu \{[\s\S]*dateiDetails = DateiDetails\(name: name, ordner: ordner\)/);
  assert.match(neu, /accessibilityLabel\("\\\(bezeichnung\), \\\(aktion\)"\)/);
  assert.match(neu, /accessibilityLabel\("\\\(bezeichnung\) entfernen"\)/);
  assert.match(swift, /\.sheet\(item: \$dateiDetails\)/);
});

test('Details sind rein lokal, ungekürzt und auch bei großer Schrift scrollbar', () => {
  const blatt = inhalt.slice(inhalt.indexOf('struct DateiDetailsBlatt:'), inhalt.indexOf('struct DateiKarte:'));
  assert.match(blatt, /ScrollView[\s\S]*Text\(verbatim: details\.name\)[\s\S]*Text\(verbatim: details\.ordner\)/);
  assert.match(blatt, /Button\("Fertig"\)/);
  assert.doesNotMatch(blatt, /lineLimit\(\d|\.prefix\(|HubaiAPI|URLSession|UIPasteboard|Link\(|\.task\b|\.onAppear|\.onTapGesture/);
});

test('Neue Ansicht verwendet ausschließlich das senkrechte Raster', () => {
  assert.match(neu, /if umgebung.neu \{/);
  assert.match(neu, /ScrollView\(\.vertical\)\s*\{\s*LazyVGrid\(columns: spalten, spacing: abstand\)/);
  assert.doesNotMatch(neu, /ScrollView\(\.horizontal|onTapGesture|\.offset\(/);
  assert.match(neu, /let anzahl = anhangEntwuerfe.count/);
  assert.match(neu, /ForEach\(anhangEntwuerfe\)/);
  assert.doesNotMatch(neu, /ForEach\(anhaenge|ForEach\(fotos/);
  assert.match(neu, /GridItem\(\.flexible\(\), spacing: abstand\)/);
  assert.match(neu, /\.scrollDisabled\(anzahl <= spalten.count\)/);
});

// Geometrie aus der Darstellung, keine SwiftUI-Messung. Eine kurze Eingabe,
// Kopf und Tastatur sind synthetische Reservierungen in Punkten.
test('Alle Tasten sind in beiden Achsen erreichbar und getrennt', () => {
  const horizontal = neu.includes('ScrollView(.horizontal');
  const spalten = horizontal ? 10 : zahl(/GridItem.*count: (\d+)/);
  const abstand = horizontal ? 8 : zahl(/let abstand: CGFloat = (\d+)/);
  const h = horizontal ? 64 : zahl(/let hoehe: CGFloat = (\d+)/);
  const extra = zahl(/\.frame\(height: anzahl > spalten.count \? hoehe \+ (\d+) : hoehe\)/);
  const vorschau = horizontal ? 64 : zahl(/inhalt\(\)\.frame\(width: (\d+), height: hoehe\)/);
  const entfernen = horizontal ? 20 : zahl(/\.frame\(width: (\d+), height: hoehe, alignment: medium \? \.topLeading : \.center\)\s*\.contentShape\(EntfernenFlaeche\(ueber: medium \? 10 : 0\)\)\s*\}\s*\.accessibilityLabel\(".*entfernen/);
  const rand = Number(swift.match(/padding\(\.horizontal, umgebung.neu \? (\d+) : 12\)/)?.[1]) + 10;
  for (const [breite, hoch, tastatur] of [[320,568,216],[390,844,336]]) {
    for (const unten of [0,tastatur]) for (const schrift of [22,56]) {
      const feld = hoch - unten - Math.max(44, schrift) - 16;
      const platz = breite - 2 * rand;
      const zelle = (platz - (spalten - 1) * abstand) / spalten;
      for (let n = 1; n <= 10; n++) {
        const arten = ['lokales Foto', 'Fehler', 'Bild', 'Datei', 'Fortschritt'];
        const auswahl = Array.from({length: n}, (_, i) => arten[i === 4 ? 4 : i % 4]);
        const fenster = horizontal || n <= spalten ? h : h + extra;
        const oben = feld - 6 - fenster;
        const ende = Math.ceil(n / spalten) * (h + abstand) - abstand;
        assert.ok(oben >= 88 + 44 && fenster <= 80, 'Verlauf bleibt sichtbar');
        if (n > spalten) assert.ok(fenster > h + abstand, 'weitere Reihe erkennbar');
        for (let i = 0; i < n; i++) {
          const x = rand + (i % spalten) * (zelle + abstand);
          const y = Math.floor(i / spalten) * (h + abstand);
          const sichtbar = oben + y - Math.min(y, ende - fenster);
          const w = vorschau + abstand + entfernen;
          assert.ok(w <= zelle && x >= rand && x + zelle <= breite - rand,
            auswahl[i] + ' vollständig sichtbar');
          assert.ok(Math.min(h, vorschau, entfernen) >= 44);
          assert.ok(sichtbar >= oben && sichtbar + h <= oben + fenster && sichtbar + h < feld);
        }
      }
    }
  }
});

test('Bilder und Videos im eigenen Format mit dem x an der Ecke: Ein Tipp auf die Bildmitte öffnet immer', () => {
  const ueber = zahl(/HStack\(spacing: medium \? -(\d+) : abstand\)/), feld = zahl(/inhalt\(\)\.frame\(minWidth: (\d+), minHeight: hoehe, maxHeight: hoehe, alignment: \.topTrailing\)/);
  const breit = zahl(/func anhangPlatz\(_ hoehe: CGFloat\) -> CGSize \{ CGSize\(width: (\d+), height: hoehe\) \}/), hoch = zahl(/let hoehe: CGFloat = (\d+)/);
  assert.ok(feld - ueber >= 44, 'Öffnen bleibt auch neben einem schmalen Bild gut zu treffen');
  assert.ok(breit - ueber + 48 <= 64 + 8 + 48, 'nie breiter als eine Dateikachel');
  for (const [w, h] of [[1170, 2532], [1080, 1920], [3024, 4032], [2000, 2000], [4032, 3024], [1920, 1080], [3000, 500]]) {
    const b = w * Math.min(1, breit / w, hoch / h); // rechtsbündig im Feld, dahinter beginnt das x
    assert.ok(b / 2 > ueber, w + 'x' + h + ' Bildmitte gehört zum x');
  }
  assert.match(neu, /let medium = ChatParser\.istBild\(p\) \|\| ChatParser\.istVideo\(p\)/);
  assert.match(swift, /x: rect\.minX, y: rect\.minY, width: ueber, height: rect\.height \/ 2/); // in der unteren Hälfte gehört das ganze Bild zum Öffnen
  assert.match(neu, /medium: teil\.bild != nil/);
  assert.match(neu, /fill\(medium \? Color\.clear : stil\.fl2\)/);
  assert.match(swift, /struct VideoVorschau: View[\s\S]*?if b == nil \{ Text[\s\S]*?StandBild\.holen\(pfad\), !Task\.isCancelled/);
});

test('Kein Typname steht zweimal in derselben Datei oder offen in zwei Dateien', () => {
  const offen = new Map();
  for (const datei of readdirSync(new URL('../Hubai/', import.meta.url)).filter((d) => d.endsWith('.swift'))) {
    const hier = new Set();
    for (const [, privat, name] of readFileSync(new URL('../Hubai/' + datei, import.meta.url), 'utf8').matchAll(/^(?:@\w+(?:\([^)\n]*\))? +)*((?:file)?private )?(?:final )?(?:struct|class|enum|actor|protocol) (\w+)/gm)) {
      assert.ok(!hier.has(name), datei + ': ' + name); hier.add(name);
      if (!privat) { assert.ok(!offen.has(name), name + ' in ' + offen.get(name) + ' und ' + datei); offen.set(name, datei); }
    }
  }
  assert.ok(offen.size > 50);
});

test('Gemischte Zustände verwenden aktuelle Identität und getrennte Aktionen', () => {
  assert.match(neu, /if let p = teil.pfad/);
  assert.match(neu, /anhangEntwuerfe.firstIndex.*\.id == teil.id.*\.pfad == nil/);
  assert.match(neu, /lokaleSeite = anhangEntwuerfe.prefix\(i\).*\n.*lokaleBilder = anhangEntwuerfe.compactMap/);
  assert.match(neu, /anhangEntwuerfe\[i\].fehler == teil.fehler/);
  assert.match(neu, /anhaengeLaden\(\[teil\]\)/);
  assert.match(neu, /anhangEntwuerfe.removeAll.*\.id == teil.id/);
  assert.match(neu, /anhangEntwuerfe\.contains\(where: \{\s*\$0\.id == teil\.id && \$0\.pfad\?\.utf8\.elementsEqual\(p\.utf8\) == true\s*\}\) else \{ return \}/);
  assert.match(neu, /bilder\.firstIndex\(where: \{ \$0\.id == teil\.id \}\) \{\s*vollbild = VollbildAuswahl\(pfade: bilder\.compactMap\(\\\.pfad\), start: i\)/);
  assert.match(neu, /umgebung.oeffnen\(HubaiAPI.dateiURL\(p\)\)/);
  assert.match(neu, /let g = HubaiBild\.passend\(bild\.size, in: anhangPlatz\(hoehe\)\)\s+Image\(uiImage: bild\)\.resizable\(\)\.frame\(width: g\.width, height: g\.height\)/);
  assert.match(neu, /HubaiBild\(pfad: p, hoechstens: anhangPlatz\(hoehe\)\)/);
  assert.match(neu, /HStack\(spacing: medium \? -10 : abstand\)\s*\{\s*Button\(action: oeffnen\)/);
  assert.match(neu, /Button\(role: .destructive, action: entfernen\)/);
  assert.equal(neu.match(/\.contentShape\((?:Rectangle\(\)|EntfernenFlaeche\(ueber: medium \? 10 : 0\))\)/g)?.length, 2);
  assert.match(neu, /erneut hochladen/);
  assert.match(neu, /lastPathComponent/);
  assert.match(neu, /ViewThatFits\(in: .vertical\)/);
  assert.match(neu, /teil.fehler != nil \{\s*HStack.*\{\s*Image.*arrow.clockwise[\s\S]*?else \{\s*ProgressView/);
});

test('Alle neuen Quellen reservieren ihre Plätze vor dem Upload, Versand nur bei vollständiger Liste', () => {
  for (const quelle of ['quelle: $0', 'datei: $0', 'bild: bild']) {
    assert.ok(swift.includes('AnhangEntwurf(' + quelle + ')'));
  }
  assert.match(swift, /selectionBehavior: umgebung.neu \? .ordered : .default/);
  assert.match(swift, /anhangEntwuerfe.append\(contentsOf: neu\)\s*anhaengeLaden\(neu\)/);
  assert.match(swift, /anhangEntwuerfe.append\(AnhangEntwurf\(pfad: p\)\)/);
  assert.match(swift, /var anhaenge: \[String\] \{ anhangEntwuerfe.compactMap\(\\\.pfad\) \}/);
  assert.match(swift, /var offeneAnhaenge: Bool \{ anhangEntwuerfe.contains \{ \$0.pfad == nil \}/);
  assert.match(swift, /let mit = anhaenge[\s\S]*?guard !m.sendet, !m.belegt, !offeneAnhaenge, !mic.hoert else \{ return \}/);
  assert.match(swift, /let aus = offeneAnhaenge \|\| hochladend > 0/);
  const laden = swift.slice(swift.indexOf('private func anhaengeLaden'), swift.indexOf('private func fotoHochladen'));
  assert.match(laden, /defer \{ if zugriff \{ u.stopAccessingSecurityScopedResource\(\) \} \}/);
  assert.match(laden, /anhangLesen\(teil.id\) \{ try AnhangImport.lesen\(u\) \}\s*guard .*teil.id.*else \{ continue \}\s*pfad = try await HubaiAPI.hochladen/);
  assert.doesNotMatch(laden, /Data\(contentsOf:/);
  assert.match(laden, /guard !pfad.isEmpty else/);
  assert.match(laden, /guard let i = .*\.id == teil.id.*\.pfad == nil.*\n\s*guard !anhaenge\.contains\(where: \{ \$0\.utf8\.elementsEqual\(pfad\.utf8\) \}\) else \{[^}]*continue[^}]*\}\s*anhangEntwuerfe\[i\] = AnhangEntwurf\(id: teil.id, pfad: pfad\)/);
  assert.match(laden, /catch \{\s*guard let i = .*\.id == teil.id.*\.pfad == nil.*\n\s*anhangEntwuerfe\[i\].fehler = teil.datei.map.*lastPathComponent.*error.localizedDescription/);
  assert.doesNotMatch(laden, /anhangEntwuerfe\.(append|remove)/);
  // Übergabe an die Sendeblase ohne await dazwischen: Es kann kein neuer Anhang dazugekommen sein.
  assert.match(swift, /guard let kennung = m\.beginnen\(t, anhaenge: mit, sprache: sprache, entwurf: GeteilterInhalt\(links: links, infos: anhangInfos\)\) else \{ return \}\s+gesendetUm = Date\(\)\s+eingabe = ""\s+ausSprache = false\s+anhangEntwuerfe = \[\]\s+links = \[\]\s+anhangInfos = \[:\]\s+Task/);
});

test('Jeder Fehler verweist auf den aktuellen Platz im gesamten Entwurf', () => {
  const hinweis = swift.slice(swift.indexOf('private var eingabeFehler:'), swift.indexOf('private var zeilenImEntwurf:'));
  assert.match(hinweis, /ForEach\(anhangEntwuerfe\) \{ teil in/);
  assert.match(hinweis, /if let fehler = teil.fehler, let i = anhangEntwuerfe.firstIndex\(where: \{ \$0.id == teil.id \}\)/);
  assert.ok(hinweis.includes('Text(verbatim: "Anhang \\(i + 1) · " + fehler'));
  assert.doesNotMatch(hinweis, /\.first\(|\.lineLimit\(|\.prefix\(/);
  assert.match(neu, /let nummer = index \+ 1/);
  assert.match(neu, /if teil\.fehler != nil \{[\s\S]*?Text\(verbatim: String\(nummer\)\)/);
  assert.match(neu, /anhangPaar\(name, aktion, hoehe, abstand, nummer: nummer/);
  assert.ok(neu.includes('nummer.map { "Anhang \\($0), " }'));
  assert.ok(neu.includes('let bezeichnung = platz + '));
  assert.match(neu, /dateiDetails = DateiDetails\(name: name, ordner: ordner\)/);
});

test('Modell mit gleichnamigen Dokumenten, Medien und wechselnden Plätzen', () => {
  const liste = [
    {id: 1, name: 'Fertig.pdf'}, {id: 2, name: 'Plan.pdf', fehler: 'Größe'},
    {id: 3, name: 'Plan.pdf', fehler: 'Netz'}, {id: 4, name: 'Medium', fehler: 'Format'}
  ];
  const meldungen = () => liste.flatMap((teil, i) => teil.fehler ? [[teil.id, i + 1, teil.fehler]] : []);
  assert.deepEqual(meldungen(), [[2,2,'Größe'],[3,3,'Netz'],[4,4,'Format']]);
  liste.shift();
  delete liste.find(t => t.id === 3).fehler;
  assert.deepEqual(meldungen(), [[2,1,'Größe'],[4,3,'Format']]);
  liste.splice(0,1);
  assert.deepEqual(meldungen(), [[4,2,'Format']]);
  assert.equal(liste[0].name, 'Plan.pdf');
});

test('Dateien begrenzt lesen, Medien vor dem Speichern der Upload-Daten prüfen', () => {
  const lesen = swift.slice(swift.indexOf('private enum AnhangImport:'),swift.indexOf('private struct AnhangEntwurf:'));
  assert.match(lesen, /static let maximum = 200_000_000\b/);
  assert.match(lesen, /guard anzahl <= maximum else \{ throw AnhangImport.zuGross/);
  assert.match(lesen, /removeCachedResourceValue\(forKey: .fileSizeKey\)[\s\S]*?if let groesse \{ try pruefe\(groesse\) \}\s*let datei = try FileHandle\(forReadingFrom: quelle\)\s*defer \{ try\? datei.close\(\) \}/);
  assert.match(lesen, /min\(1_048_576, maximum - daten.count \+ 1\)\s*guard let block = try datei.read\(upToCount: anzahl\), !block.isEmpty else \{ break \}\s*try pruefe\(daten.count \+ block.count\)\s*daten.append\(block\)/);
  assert.match(lesen, /if let groesse, groesse != daten.count \{ throw AnhangImport.geaendert \}\s*return daten/);
  const foto = swift.slice(swift.indexOf('private func fotoLaden'),swift.indexOf('private func fotoHochladen'));
  assert.match(foto, /jpegData[\s\S]*?try AnhangImport.pruefe\(daten.count\)[\s\S]*?anhangEntwuerfe\[i\].daten = daten[\s\S]*?HubaiAPI.hochladen/);
  assert.match(swift, /\?\? \(error as\? AnhangImport\)\?\.errorDescription/);
  assert.match(swift, /if let grund = error as\? AnhangImport [\s\S]*?zuGross = grund == .zuGross\s*Ansage\.sagen\("Anhang \\\(i \+ 1\)\. " \+ grund.localizedDescription\)/);
  assert.match(swift, /teil.zuGross \? " Bitte entfernen oder verkleinern."/);
});

test('Videos aus Fotos im Import begrenzen, laufende Leseaufträge beim Entfernen abbrechen', () => {
  const film = swift.slice(swift.indexOf('private struct AnhangVideo:'),swift.indexOf('private struct AnhangEntwurf:'));
  assert.match(film, /FileRepresentation\(importedContentType: .movie\)[\s\S]*?\.success\(try AnhangImport.lesen\(eingang.file\)\)[\s\S]*?\.failure\(fehler\)/);
  const laden = swift.slice(swift.indexOf('private func anhangLesen'),swift.indexOf('private func fotoHochladen'));
  assert.match(laden, /let job = Task.detached.*operation: lesen\)\s*anhangLeser\[id\] = job\s*defer \{ anhangLeser\[id\] = nil \}\s*return try await job.value/);
  assert.match(laden, /if roh == nil, let quelle = teil.quelle \{\s*if video \{\s*roh = try await anhangLesen\(teil.id\)[\s\S]*?loadTransferable\(type: AnhangVideo.self\)[\s\S]*?return try film.ergebnis.get\(\)\s*\}\s*\} else \{\s*roh = try await quelle.loadTransferable\(type: Data.self\)/);
  assert.match(neu, /anhangLeser\[teil.id\]\?\.cancel\(\)\s*anhangEntwuerfe.removeAll/);
  assert.match(swift, /while true \{\s*try Task.checkCancellation\(\)\s*let anzahl = min/);
});

test('Synthetische Größen und Teilstücke ohne echte Datei oder Netzverkehr', () => {
  const max = Number(swift.match(/static let maximum = ([\d_]+)/)[1].replaceAll('_',''));
  function importiere(info, ist, stueck = 1048576, entfernt = false) {
    let gelesen=0, gespeichert=0;
    if (info>max) return {gelesen,fehler:'zu groß'};
    while (gelesen<ist) {
      const n = Math.min(stueck, ist-gelesen, max-gespeichert+1);
      gelesen+=n;
      if (gespeichert+n>max) return {gelesen,fehler:'zu groß'};
      gespeichert+=n;
    }
    if (info!=null && info!==gespeichert) return {gelesen,fehler:'geändert'};
    return entfernt ? {gelesen} : {gelesen,upload:gespeichert};
  }
  for (const n of [0,1,1048576,max-1,max]) {
    for (const info of [n,null]) assert.deepEqual(importiere(info,n,32737),{gelesen:n,upload:n});
  }
  for (const n of [max+1,4000000000]) {
    assert.deepEqual(importiere(n,n),{gelesen:0,fehler:'zu groß'});
    for (const info of [null,max]) assert.deepEqual(importiere(info,n),{gelesen:max+1,fehler:'zu groß'});
  }
  assert.deepEqual(importiere(81,80),{gelesen:80,fehler:'geändert'});
  assert.deepEqual(importiere(80,81),{gelesen:81,fehler:'geändert'});
  assert.deepEqual(importiere(40,40,9,true),{gelesen:40});
  const reihe = [17,max+1,23].map(n=>importiere(n,n));
  assert.deepEqual(reihe.map(x=>x.upload),[17,undefined,23]);
  assert.ok(reihe.some(x=>x.fehler));
  reihe[1]=importiere(19,19);
  assert.deepEqual(reihe.map(x=>x.upload),[17,19,23]);
});

test('Neue Auswahl vor dem Laden als Ganzes gegen die freien Plätze prüfen', () => {
  const block = (von, bis) => swift.slice(swift.indexOf(von), swift.indexOf(bis, swift.indexOf(von)));
  const platz = block('private var freieAnhangplaetze:', 'private func bildAnhaengen');
  assert.match(platz, /umgebung\.neu \? max\(0, 10 - anhangEntwuerfe\.count\) : 10/);
  assert.match(platz, /guard umgebung\.neu, anzahl > frei else \{ return true \}/);
  assert.match(platz, /m\.melden\(text\)[\s\S]*?return false/);
  assert.doesNotMatch(platz, /entwurfFehler =|eingabe =|removeAll|\.prefix\(/);
  const neu = block('private func auswahlAnhaengen', 'private func anhaengeLaden');
  assert.match(neu, /guard !neu\.isEmpty, hatAnhangplatz\(neu\.count\) else \{ return \}\s*anhangEntwuerfe\.append\(contentsOf: neu\)\s*anhaengeLaden\(neu\)/);
  assert.match(swift, /maxSelectionCount: max\(1, freieAnhangplaetze\)/);
  assert.match(swift, /auswahlAnhaengen\(liste\.map \{ AnhangEntwurf\(quelle: \$0\)/);
  assert.match(swift, /guard hatAnhangplatz\(urls\.count\) else \{ return \}\s*auswahlAnhaengen\(urls\.map/);
  const menue = block('private var anhangMenue:', 'private var eingabeAktionen:');
  assert.match(menue, /hatAnhangplatz\(\) \{ fotosAuf = true/);
  assert.match(menue, /hatAnhangplatz\(\) \{ dateienAuf = true/);
  assert.match(menue, /guard hatAnhangplatz\(\) else \{ return \}\s*guard !umgebung\.neu \|\| kameraFrei/);
  assert.match(menue, /guard hatAnhangplatz\(\) else \{ return \}[\s\S]*?UIPasteboard\.general\.images[\s\S]*?guard hatAnhangplatz\(bilder\.count\) else \{ return \}\s*for bild in bilder \{ bildAnhaengen\(bild\) \}/);
  assert.match(swift, /if !anhaenge\.contains\(where: \{ \$0\.utf8\.elementsEqual\(p\.utf8\) \}\) \{\s*guard hatAnhangplatz\(\) else \{ return \}\s*anhangEntwuerfe\.append\(AnhangEntwurf\(pfad: p\)\)/);
  assert.match(swift, /guard mit\.count <= 10, t\.utf16\.count <= 20000/);
});

test('Modell: mehrere Auswahlen, Fehler und Abbruch erhalten Entwurf und Reihenfolge', () => {
  const text = '  Probe\n\tText 👋  ';
  const versuch = (entwurf, neu) => {
    const frei = Math.max(0, 10 - entwurf.teile.length);
    if (!neu.length || neu.length > frei) return 0;
    entwurf.teile.push(...neu);
    return neu.length;
  };
  for (let belegt=0; belegt<=10; belegt++) {
    for (let anzahl=0; anzahl<=12; anzahl++) {
      const entwurf = {text,teile:Array.from({length:belegt}, (_,i)=>({id:i,status:['fertig','lädt','Fehler'][i%3]}))};
      const vorher = structuredClone(entwurf);
      const auswahl = Array.from({length:anzahl}, (_,i)=>({id:belegt+i,status:'lädt'}));
      const start = versuch(entwurf,auswahl);
      assert.equal(start, belegt+anzahl>10 ? 0 : anzahl);
      assert.deepEqual(entwurf, {text,teile:[...vorher.teile,...(start ? auswahl : [])]});
      if (entwurf.teile.length===10) {
        const entfernt = entwurf.teile.splice(2,1)[0];
        assert.equal(versuch(entwurf,[{id:20},{id:21}]),0);
        assert.equal(versuch(entwurf,[{id:22}]),1);
        assert.equal(entwurf.teile.at(-1).id,22);
        assert.ok(!entwurf.teile.some(t=>t.id===entfernt.id));
      }
    }
  }
});

// Synthetisches Ablaufmodell zusätzlich zu den Swift-Quellprüfungen.
test('Zwei Auswahlen, Kamera, Einfügen und Datei behalten ihre Plätze in jeder Rückmeldereihenfolge', () => {
  function* folgen(liste) {
    if (!liste.length) yield [];
    for (const id of liste) for (const rest of folgen(liste.filter(x => x !== id))) yield [id, ...rest];
  }
  const ids = ['Foto A', 'Foto B', 'Auswahl 2', 'Kamera', 'Einfügen', 'Datei'];
  let anzahl = 0;
  for (const reihe of folgen(ids)) {
    const liste = ids.map(id => ({id}));
    const fertig = (id, pfad) => {
      const teil = liste.find(t => t.id === id && !t.pfad);
      if (!teil) return;
      if (!pfad || liste.some(t => t.pfad === pfad)) teil.fehler = true;
      else Object.assign(teil, {pfad, fehler: false});
    };
    const versand = () => liste.some(t => !t.pfad) ? null : liste.map(t => t.pfad);
    for (const id of reihe) fertig(id, id);
    assert.deepEqual(versand(), ids);
    liste.splice(0, liste.length, ...ids.map(id => ({id})));
    liste.splice(1, 1);
    const soll = ids.filter(id => id !== 'Foto B');
    for (const id of reihe) {
      fertig(id, id === 'Datei' ? '' : id);
      assert.deepEqual(liste.map(t => t.id), soll);
      assert.equal(versand(), null);
    }
    assert.equal(liste.at(-1).fehler, true);
    fertig('Datei', 'Kamera');
    assert.equal(versand(), null);
    fertig('Datei', 'Datei');
    fertig('Foto B', 'veraltete Rückmeldung');
    assert.deepEqual(versand(), soll);
    anzahl++;
  }
  assert.equal(anzahl, 720);
});

const app = readFileSync(new URL('../Hubai/HubaiApp.swift', import.meta.url), 'utf8');
const nativ = readFileSync(new URL('../Hubai/Nativ.swift', import.meta.url), 'utf8');
const datei = app.slice(app.indexOf('// MARK: Teilen + Vorschau'), app.indexOf('private func kugelGespräch'));
const fenster = readFileSync(new URL('../Hubai/DateiFenster.swift', import.meta.url), 'utf8');
const vorschau = app.slice(app.indexOf('private func vorschau(_ url: URL)'), app.indexOf('/// Ohne die Browser-Leiste'));

test('Jede QuickLook-Ansicht liest ausschließlich ihre eigene Datei', () => {
  assert.doesNotMatch(app, /QLPreviewController/);
  assert.match(fenster, /func makeCoordinator\(\) -> Quelle \{ Quelle\(datei\) \}/);
  assert.match(fenster, /c\.dataSource = context\.coordinator/);
  assert.match(fenster, /final class Quelle: NSObject, QLPreviewControllerDataSource \{\s*let datei: NSURL/);
});

test('Antippen öffnet das Datei-Fenster sofort, geladen wird erst darin', () => {
  assert.doesNotMatch(vorschau, /holen\(|completionHandler/);
  assert.match(vorschau, /url\.scheme == "https", istZentrale\(url\)/);
  assert.match(vorschau, /chat\.map \{ !\$0\.modell\.gesperrt \} \?\? \(dateiStand != nil\)/, 'im Chat zählt dessen eigene Sperre');
  assert.match(vorschau, /oben\.present\(f, animated: true\)\s*DispatchQueue\.main\.asyncAfter\(deadline: \.now\(\) \+ 1\) \{ if !f\.erschienen \{ self\.dateiGehtNicht\(\) \} \}\s*\} else \{ dateiGehtNicht\(\) \}/);
  // Kein stiller Abbruch: Geht das Fenster nicht auf, steht das im Chat oder auf der Seite.
  assert.match(vorschau, /let text = "Die Datei lässt sich gerade nicht öffnen[^]*chat\.modell\.melden\(text, 4\)[^]*"meldung"/);
  assert.match(fenster, /override func viewDidLoad\(\) \{[^}]*modell\.laden\(\)/);
  assert.match(fenster, /if isBeingDismissed \|\| presentingViewController == nil \{ modell\.ende\(\) \}/);
});

test('Video und Ton spielen beim Laden, mit dem Geräte-Schlüssel nur für die eigene Adresse', () => {
  assert.match(fenster, /if art\.spielt && !ganz \{ return abspielen\(url\) \}/);
  assert.match(fenster, /if quelle\.host == Verbindung\.oeffentlich\.host, let c = Verbindung\.cookie \{ wahl\[AVURLAssetHTTPCookiesKey\] = \[c\] \}/);
  assert.match(fenster, /allowsPictureInPicturePlayback = false/);
  assert.equal(fenster.match(/Weckwort\.shared\.pause\(medien: true\)/g).length, 1);
  assert.equal(fenster.match(/Weckwort\.shared\.weiter\(\)/g).length, 1);
});

test('Unter dem Sichtschutz spielt nichts und geht kein Teilen-Blatt auf, bei einer Sperre ist sofort Ruhe', () => {
  assert.match(app, /var abgedeckt: Bool \{ schutz\.superview != nil \}/);
  assert.match(vorschau, /chatModell\?\.gesperrt != true && \(UIApplication\.shared\.delegate as\? AppDelegate\)\?\.abgedeckt != true/);
  assert.deepEqual([...fenster.matchAll(/.*\.play\(\).*/g)].map(m => m[0].trim()), [
    'func fortsetzen() { if darf(), tonHolen() { spieler?.play() } }',
  ], 'nur an einer Stelle, und die fragt Sichtschutz und Mikrofon');
  assert.match(fenster, /if darf\(\) \{ fortsetzen\(\) \} else \{ spieltGleich = true \}/);
  assert.match(fenster, /if unterbrochen \{ laden\(\) \} else if spieltGleich \{ spieltGleich = false; fortsetzen\(\) \}/);
  assert.match(fenster, /private func teilen\(_ datei: URL\) \{\s*guard darf\(\) else \{ teilenWartet = datei; return \}/);
  assert.match(app, /func ansichtenSperren\(\) \{[^]*?\(vc as\? DateiFenster\)\?\.beenden\(\)[^]*?dismiss\(animated: false\)/);
  assert.match(app, /aufdecken: \{ schutz\.removeFromSuperview\(\) \}\)\s*self\.dateiFenster\?\.weiter\(\)/, 'erst nach der Freigabe geht es weiter');
  assert.match(fenster, /func ende\(\) \{\s*unterbrochen = false/);
  assert.match(app, /func pausieren\(\) \{\s*dateiAbbrechen\(\)[^}]*dateiFenster\?\.pausieren\(\)/);
  assert.match(fenster, /timeControlStatus != \.paused else \{ return \}\s*s\.pause\(\)\s*spieltGleich = true/);
  assert.match(app, /else if !erlaubt \{\s*\(presentedViewController as\? ChatController\)\?\.modell\.sperren\(\)\s*dateiFenster\?\.beenden\(\)/);
  assert.match(fenster, /if self\.darf\(\) \{ self\.hinweis = e\.text \} else \{ self\.hinweisWartet = e\.text \}/);
  // Teilen löst nie den Abruf ab, auf den das Fenster gerade wartet, sonst lüde es für immer.
  assert.match(fenster, /var teilbar: Bool \{ !\(zustand == \.laedt && \(ganz \|\| !art\.spielt\)\) \}/);
  assert.match(fenster, /guard !holtZumTeilen, teilbar else \{ return \}/);
  assert.match(fenster, /private func medienWeg\(\) \{\s*spieltGleich = false/);
  assert.match(fenster, /updatesNowPlayingInfoCenter = false/);
});

test('Jeder Fehler im Datei-Fenster steht als Satz da und lässt sich wiederholen', () => {
  const texte = [...fenster.matchAll(/DateiFehler\(text: "([^"]+)"/g)].map(m => m[1]);
  assert.ok(texte.length >= 9);
  for (const t of texte) {
    assert.match(t, /\.$/);
    assert.doesNotMatch(t, /HTTP|Status|Error|Server|URL|\d{3}/, t);
  }
  assert.match(fenster, /case \.fehler\(let t\):[^]*Text\(verbatim: t\)[^]*Button\("Nochmal versuchen"\) \{ m\.laden\(\) \}/);
  assert.match(fenster, /case \.failure\(let e\): self\.scheitern\(e\)/);
  // Eine späte Antwort gehört nie zu einem neueren Versuch, und ihre Datei bleibt nicht liegen.
  assert.match(fenster, /guard let self, self\.lauf == nr else \{\s*if case \.success\(let f\) = ergebnis \{ Self\.weg\(f\) \}\s*return/);
  assert.match(fenster, /func ende\(\) \{[^]*aufgabe\?\.cancel\(\)[^]*Self\.weg\(datei\)/);
});

test('Teilen verwirft verspätete Rückmeldungen', () => {
  assert.match(datei, /holen\(url, name: name, id: id\)/);
  assert.match(datei, /dateiDownload\?\.cancel\(\)/);
  assert.match(app, /func pausieren\(\) \{\s*dateiAbbrechen\(\)/);
  assert.match(app, /func ansichtenSperren\(\) \{\s*dateiAbbrechen\(\)/);
  assert.match(datei, /guard nimmtWeitereZieleAn, geladen, !chatWechsel/);
  assert.match(datei, /seite: seite, zugang: zugangStand, lauf: chatSchutz\.lauf/);
  assert.match(datei, /sperre: chatSchutz\.sperre/);
  assert.match(datei, /web\.url/);
  assert.match(datei, /chat\?\.modell\.dateiStand/);
  assert.match(swift, /var dateiStand: Int\? \{ gesperrt \? nil : generation \}/);
  assert.match(datei, /DispatchQueue\.main\.async[\s\S]*self\.dateiAuftrag == nr[\s\S]*self\.dateiStand == stand[\s\S]*self\.oberster === oben[\s\S]*!oben\.isBeingDismissed[\s\S]*zeigen\(datei, oben\)/);
  assert.match(datei, /self\.fehler\(id, "abgebrochen"\)/);
  assert.match(datei, /if aktuell \{\s*self\.dateiAuftrag = nil\s*self\.dateiDownload = nil/);
  assert.match(datei, /guard err == nil, let tmp, let http = antwort as\? HTTPURLResponse, http\.statusCode == 200/);
  assert.match(datei, /oben\.viewIfLoaded\?\.window != nil else \{[\s\S]*removeItem\(at: datei\)/);
  assert.match(datei, /url\.scheme == "https", istZentrale\(url\)/);
  assert.match(swift, /func wechseln\(_ neu: String[\s\S]*?generation \+= 1/);
});

// Ablaufmodell der beiden Rückwege. Ein abgebrochener Download kann bereits
// in der Hauptwarteschlange liegen. Beide Reihenfolgen müssen sicher sein.
test('Modell: ein späterer Auftrag gewinnt auch bei verspätetem Abbruch', () => {
  for (const a of ['teilen', 'öffnen']) for (const b of ['teilen', 'öffnen']) {
    for (const ab of [true, false]) for (const wechsel of ['bleiben', 'sperren', 'pause', 'chat', 'blatt', 'seite']) {
      let aktuell, stand = 1, oben = 1;
      const sichtbar = [], beendet = [];
      function auftrag(name, art) {
        const nr = aktuell = Symbol(), vorher = stand, quelle = oben;
        return () => {
          const passt = nr === aktuell;
          if (passt) aktuell = undefined;
          if (passt && vorher === stand && quelle === oben) sichtbar.push([name, art]);
          else beendet.push(name);
        };
      }
      const erste = auftrag('A', a), zweite = auftrag('B', b);
      if (wechsel === 'blatt') oben++;
      if (wechsel === 'sperren' || wechsel === 'pause') aktuell = undefined;
      if (wechsel === 'chat' || wechsel === 'seite') stand++;
      for (const fertig of ab ? [erste, zweite] : [zweite, erste]) fertig();
      assert.deepEqual(sichtbar, wechsel === 'bleiben' ? [['B', b]] : []);
      assert.deepEqual(beendet.sort(), wechsel === 'bleiben' ? ['A'] : ['A', 'B']);
    }
  }
});

test('Dateinamen mit wörtlichem Prozentzeichen bleiben erhalten', () => {
  assert.match(datei, /name \?\? url\.lastPathComponent/);
  assert.doesNotMatch(vorschau + datei, /removingPercentEncoding/);
  for (const name of ['Plan %20.txt', '100% #1.pdf', 'a%2Fb.txt', 'Öffnen & Prüfen 📎.pdf']) {
    const url = new URL('https://example.invalid/z/datei/Eingang/' + encodeURIComponent(name));
    assert.equal(decodeURIComponent(url.pathname.split('/').at(-1)), name);
  }
});

const medien = readFileSync(new URL('../Hubai/MedienKarte.swift', import.meta.url), 'utf8');
const weck = readFileSync(new URL('../Hubai/Weckwort.swift', import.meta.url), 'utf8');

test('Ton und Video spielen in der Karte, die alte Ansicht und andere Dateien bleiben beim Antippen', () => {
  assert.match(karte, /if stil\.neu, DateiArt\.von\(pfad\)\.spielt \{\s*MedienKarte\([^\n]*\{ menue\(u, ordner\) \}\s*\} else \{\s*Button \{ aktionen\.oeffnen\(u\) \}/);
  assert.match(nativ, /umgebung\.neu \? ChatText\.getrennt\(alle\) : \(alle, \[\]\)/, 'eigene Videos liegen nicht im Bilderraster');
  assert.match(nativ, /umgebung\.neu \? ChatText\.getrennt\(extra\) : \(extra, \[\]\)/);
  assert.match(medien, /Slider\(value:[^\n]*in: 0\.\.\.1\)/);
  assert.match(medien, /\.contextMenu \{ menue\(\) \}/);
});

test('Es läuft immer nur eins, und es läuft weiter, wenn die Karte neu gezeichnet wird oder aus dem Bild ist', () => {
  assert.match(medien, /if aktiv !== m \{ aktiv\?\.ruhen\(\) \}/);
  assert.match(medien, /ObservedObject\(wrappedValue: ChatMedien\.shared\.modell\(pfad\)\)/, 'der Player gehört nicht der Karte');
  assert.match(medien, /if let m = medien\.aktiv, !medien\.imBild \{/);
  assert.match(medien, /if !da, aktiv\?\.fertig == true \{ return schliessen\(\) \}/, 'zu Ende Gespieltes taucht beim Scrollen nicht wieder auf');
  assert.match(medien, /aktiv == nil \|\| vollbild \|\| spielkarte != nil/, 'im Vollbild behält der große Player das Bild');
  assert.match(medien, /sichtbar\[\$0\] == ort \? \$0 : nil[^]*aktiv != nil && zugeordnet \? bisher \?\? sichtbar\.first\(where: \{ \$0\.value == ort \}\)\?\.key : nil/);
  assert.match(medien, /links\.nachricht == rechts\.nachricht && links\.pfad\.utf8\.elementsEqual\(rechts\.pfad\.utf8\)/);
  assert.match(fenster, /let lief = m\.laeuft[^]*if lief \{ self\.m\.fortsetzen\(\) \}/, 'nach dem Vollbild läuft es weiter');
});

test('Mikrofon, Vorlesen und Live halten Ton und Video an, ohne dass deren Leitung abbricht', () => {
  assert.match(weck, /func pause\(medien: Bool = false\) \{ pausen \+= 1; stopIntern\(\); if !medien \{ ChatMedien\.shared\.anhalten\(\) \} \}/);
  assert.match(fenster, /func anhalten\(\) \{\s*spieltGleich = false\s*spieler\?\.pause\(\)\s*tonGeben\(uebernommen: true\)\s*if zustand == \.laedt \{ ruhen\(\) \}/, 'auch was gerade erst lädt');
  assert.match(fenster, /guard !belegt else \{ return false \}\s*if Vorleser\.shared\.aktiv != nil \{ Vorleser\.shared\.stopp\(\) \}/, 'erst prüfen, dann ablösen');
  assert.match(fenster, /tonGeben\(\)\s*zustand = \.fehler\(e\.text\)/, 'nach einem Fehler hört das Weckwort wieder zu');
  assert.match(fenster, /if !uebernommen \{ try\? AVAudioSession\.sharedInstance\(\)\.setActive\(false/);
});

test('Sichtschutz, Sperre, Chatwechsel und Schließen gelten auch für Ton und Video im Chat', () => {
  assert.match(app, /func pausieren\(\) \{[^}]*ChatMedien\.shared\.aktiv\?\.pausieren\(\)/);
  assert.match(app, /self\.dateiFenster\?\.weiter\(\)\s*ChatMedien\.shared\.aktiv\?\.weiter\(\)/);
  assert.equal(app.match(/ChatMedien\.shared\.schliessen\(\)/g).length, 2, 'bei jeder Sperre');
  assert.equal(nativ.match(/ChatMedien\.shared\.schliessen\(\)/g).length, 2, 'beim Wechsel und beim Schließen');
});
