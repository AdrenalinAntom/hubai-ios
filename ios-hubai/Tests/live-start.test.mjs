import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const lesen = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const swift = lesen('Nativ');
const extras = lesen('ChatExtras');
const liveQuelle = lesen('Live');
const skript = lesen('Uebergabe').split('#"""')[1].split('"""#')[0];

test('Live aus der Leiste nutzt die geschützte Übergabe und lässt Entwürfe stehen', () => {
  let gesperrt = true, treffer = '', text = '';
  const ziele = [];
  const window = {
    hubaiLeiste: ziel => { ziele.push(JSON.parse(ziel)); },
    hubaiNativ() {}, addEventListener() {},
    webkit: { messageHandlers: { hubai: { postMessage() {} } } }
  };
  const document = {
    body: { classList: { contains: () => gesperrt } }, visibilityState: 'visible',
    querySelector: s => !!treffer && s.split(',').some(t => t.trim() === treffer),
    querySelectorAll: () => [{value: text}], addEventListener() {}
  };
  vm.runInNewContext(skript, {
    document, window, schlossAn: () => true, sitzungAktiv: () => true,
    MutationObserver: class { observe() {} }
  });
  const live = () => window.hubaiUebergabe('chat','live');
  assert.equal(live(),false);
  gesperrt = false;
  assert.equal(window.hubaiUebergabe('chat'),true);
  text = 'Offener Entwurf';
  assert.equal(live(),true, 'liegt über der Seite, der Entwurf bleibt darunter stehen');
  treffer = '.nimmtauf';
  assert.equal(live(),false, 'nie neben einer laufenden Aufnahme');
  // Danach steht die Mitschrift als Chat da, aber nur, wenn auf der Seite nichts Angefangenes liegt.
  const fertig = id => window.hubaiUebergabe('chat','fertig:' + id);
  for (const [t, sperre] of [['Entwurf',''], ['','dialog[open]'], ['','.blatt2'], ['','.nimmtauf'], ['','#cs[data-busy]']]) {
    text = t; treffer = sperre;
    assert.equal(fertig('A'),true);
  }
  assert.deepEqual(ziele,[]);
  text = ''; treffer = '';
  fertig('');
  assert.deepEqual(ziele,[]);
  fertig('A');
  assert.deepEqual(ziele,[{b:'hubai',id:'A'}]);
  assert.match(lesen('HubaiApp'),/func kugelGespräch\([\s\S]*?uebergabe\("chat", "live"\)/);
});

test('Unten gedrückt halten öffnet dasselbe Gespräch wie oben, es wächst aus der Kugel', () => {
  const blatt = swift.slice(swift.indexOf('final class KugelGespräch:'), swift.indexOf('private final class KugelUebergang:'));
  const uebergang = swift.slice(swift.indexOf('private final class KugelUebergang:'), swift.indexOf('// MARK: - Chatblasen im neuen Aussehen'));
  assert.match(blatt, /modalPresentationStyle = \.overFullScreen/);
  assert.match(blatt, /super\.init\(rootView: SprachModus\(m: chat, stil: stil, schliessen: \{ schliessen\(chat\.istNeu \? nil : chat\.id\) \}\)\)/);
  assert.match(swift, /SprachModus\(m: m, stil: stil, schliessen: \{ sprachmodus = false \}\)/, 'oben dieselbe Ansicht mit denselben Angaben');
  assert.doesNotMatch(extras, /ausKugel|gespraechskarte|kompakt: Bool/, 'keine zweite Fassung');
  assert.match(uebergang, /leiste\?\.kugelOrt\(in: buehne\)/);
  assert.equal(uebergang.match(/kontext\.completeTransition\(!kontext\.transitionWasCancelled\)/g).length, 2, 'endet auf jedem Weg');
  assert.match(uebergang, /setCompletionBlock \{\s+bild\.layer\.mask = nil/);
  const app = lesen('HubaiApp'), start = app.slice(app.indexOf('private func kugelGespräch('));
  assert.match(start, /let bewegt = !UIAccessibility\.isReduceMotionEnabled && !stil\.wenigBewegung/);
  assert.match(start, /self\.present\(vc, animated: bewegt\)/);
  assert.match(start, /live\.dismiss\(animated: bewegt\) \{[\s\S]{0,300}?if let chat \{ self\.uebergabe\("chat", "fertig:" \+ chat\) \}/);
});

test('Blase auf der Seite gedrückt halten: das Gespräch kommt direkt, ohne den neuen Chat davor', () => {
  const app = lesen('HubaiApp'), fall = app.slice(app.indexOf('case "live-start":'), app.indexOf('case "faceid":'));
  assert.match(fall, /if kugelGespräch\(vonSeite: true, ort: ort\) \{ antwort\(id, \[:\]\) \} else \{ fehler\(id, /, 'geht es nicht, nimmt die Seite den alten Weg');
  assert.doesNotMatch(fall, /chatOeffnen|ChatController/);
  const web = readFileSync(new URL('../../homeserver/hausmeister/zentrale-lib/hubai-app.js', import.meta.url), 'utf8');
  const f = web.slice(web.indexOf('function gespraechStarten('), web.indexOf("const d=document.createElement('dialog');", web.indexOf('function gespraechStarten(')));
  const gerufen = [], fab = [];
  const starten = (geht) => new Function('NATIV_CHAT8', 'nativ', 'window', f + '}; return gespraechStarten;')(() => true,
    (art, daten) => { gerufen.push([art, daten]); return geht ? Promise.resolve() : Promise.reject(new Error('unbekannt: ' + art)); }, { hubaiFab: (a) => fab.push(a) });
  starten(true)({ ort: { left: 1, top: 2, width: 3, height: 4 } });
  starten(true)(new Event('click'));
  assert.deepEqual(gerufen, [['live-start', { x: 1, y: 2, b: 3, h: 4 }], ['live-start', {}]]);
  return new Promise((ok) => setTimeout(ok, 5)).then(() => { assert.deepEqual(fab, []); starten(false)(); return new Promise((ok) => setTimeout(ok, 5)); })
    .then(() => assert.deepEqual(fab, ['sprache'], 'ältere App: bisheriger Weg'));
});

const sprache = extras.split('final class SprachSteuerung:')[1].split('\n}')[0];
const funktion = name => sprache.split('func ' + name + '(')[1]?.split('\n    }')[0] || '';

test('Bisheriger Sprachmodus verwirft bei Stumm und Ende auch den noch nicht erlaubten Start', () => {
  const engine = lesen('HubaiApp').split('final class Sprache {')[1];
  assert.match(engine, /private\(set\) var startNr = 0/);
  assert.match(engine, /func start\(melden:[\s\S]*?startNr \+= 1[\s\S]*?requestAuthorization/);
  assert.match(engine, /func abbrechen\(\) \{[^}]*startNr \+= 1/);
  assert.match(sprache, /mikroID != nil && letzterStart == Sprache\.shared\.startNr/);
  assert.match(funktion('aufnahmeVerwerfen'), /let meine = hatMikro\s+mikroID = nil\s+mikroBereit = false\s+if meine \{\s+Sprache\.shared\.abbrechen\(\)\s+letzterStart = Sprache\.shared\.startNr/);
  for (const name of ['stummSchalten', 'ende']) {
    assert.match(funktion(name), /aufnahmeVerwerfen\(\)/);
    assert.doesNotMatch(funktion(name), /Sprache\.shared\.(stop|abbrechen)\(/);
  }
  assert.match(funktion('kugelTippen'), /if hatMikro && mikroBereit \{ Sprache\.shared\.stop\(\) \}\s+else \{ aufnahmeVerwerfen\(\); zustand = \.stumm \}/);
  assert.match(funktion('hoeren'), /bereit: \{ \[weak self\] in\s+guard let self, self\.mikroID == idMikro, self\.hatMikro else \{ return \}\s+self\.mikroBereit = true/);
  assert.match(extras, /case \.hoert: return s\.mikroBereit \? "Ich höre zu …" : "Mikrofon startet …"/);
});

test('Sprachmodus bindet Teiltexte, Abschluss und verzögerten Neustart an denselben Mikrofonstart', () => {
  for (const name of ['hoeren', 'mitlesen']) {
    const f = funktion(name);
    assert.match(f, /let idMikro = UUID\(\)\s+mikroID = idMikro/);
    assert.match(f, /empfang\(d, id: idMikro\)/);
    assert.match(f, /Sprache\.shared\.start\([\s\S]*letzterStart = Sprache\.shared\.startNr/);
  }
  const eingang = funktion('empfang');
  assert.match(eingang, /guard aktiv, mikroID == id, hatMikro else \{ return \}/);
  assert.match(eingang, /asyncAfter[\s\S]*self\.mikroID == id, self\.hatMikro[\s\S]*self\.hoeren\(\)/);
  for (const name of ['unterbrochen', 'ausgeredet']) {
    assert.doesNotMatch(funktion(name), /mikroID = (nil|UUID\()/);
    assert.match(funktion(name), /mikroBereit = true/);
  }
  assert.match(funktion('ausgeredet'), /guard letzterStart == Sprache\.shared\.startNr[\s\S]+jetztZuhoeren\(\)/);
  assert.match(funktion('mikroDa'), /guard letzterStart == Sprache\.shared\.startNr/);
  assert.match(eingang, /let t = duText\s+if t\.trimmingCharacters[\s\S]+senden\(t\)/);
  assert.doesNotMatch(sprache, /verwerfen = false/);
});

test('Live speichert den aktuellen Wortlaut getrennt von der begrenzten Vorschau', () => {
  const absatz = liveQuelle.split('struct LiveAbsatz {')[1]?.split('\n}')[0] ?? '';
  assert.match(absatz, /original\.append\(teil\)/);
  assert.match(absatz, /let ende = original\.suffix\(280\)/);
  assert.match(absatz, /nurEnde = ende\.startIndex != original\.startIndex/);
  assert.match(absatz, /vorschau = nurEnde \? "… " \+ String\(ende\) : original/);
  assert.doesNotMatch(absatz, /\.count|trimmingCharacters|original = .*suffix/);
  for (const [rolle, feld, neu] of [['du', 'frage', 'neuDu'], ['hubai', 'antwort', 'neuHubai']]) {
    const block = liveQuelle.split('case "' + rolle + '":')[1].split('case "')[0];
    assert.ok(block.includes('if ' + neu + ' { ' + feld + ' = LiveAbsatz()'));
    assert.ok(block.includes(feld + '.anhaengen(teil)'));
    assert.match(block, /textStand \+= 1/);
  }
  assert.match(liveQuelle, /frage = LiveAbsatz\(\)\s+antwort = LiveAbsatz\(\)\s+textStand \+= 1/);
});

test('Zeitversetzte Transkripte im selben Abschnitt ersetzen sich nicht gegenseitig', () => {
  const block = art => liveQuelle.split('case "' + art + '":')[1].split('case "')[0];
  assert.doesNotMatch(block('du'), /neuHubai\s*=/);
  assert.doesNotMatch(block('hubai'), /neuDu\s*=/);
  for (const art of ['fertig', 'unterbrochen']) {
    assert.match(block(art), /neuHubai = true/);
    assert.match(block(art), /neuDu = true/);
  }
});

test('Das Gespräch bietet einen festen Lesestand und manuelles Aktualisieren im Gespräch', () => {
  assert.equal(extras.match(/LiveMitschrift\(live: live/g)?.length, 1);
  const ansicht = extras.split('struct LiveMitschrift: View {')[1]?.split('\n}')[0] ?? '';
  assert.match(ansicht, /frage: live\.frage\.original, antwort: live\.antwort\.original/);
  assert.match(ansicht, /stand\.nummer != live\.textStand/);
  assert.match(ansicht, /Button\(action: lesen\) \{\s+Label\("Volltext"/);
  assert.match(ansicht, /Button \{ self\.stand = nil \} label: \{\s+Text\("Zurück zu Live"\)/);
  assert.match(ansicht, /ScrollView \{[\s\S]+Text\(verbatim: frage\)[\s\S]+Text\(verbatim: antwort\)/);
  assert.match(ansicht, /stand\?\.nummer/);
  assert.doesNotMatch(ansicht, /\.lineLimit\([0-9]|\.onChange\(|\.sheet\(|\.ende\(|\.stummSchalten\(|\.start\(/);
});

test('Kugeltipp unterbricht ausschließlich den Ton der noch offenen Antwort', () => {
  const ton = liveQuelle.split('case "ton":')[1].split('case "unterbrochen":')[0];
  assert.match(ton, /guard bereit, let ton, antwortTon != \.ueberspringen else \{ return \}[\s\S]*antwortTon = \.offen[\s\S]*try ton\.spielen/);
  const tipp = liveQuelle.split('func kugelTippen()')[1].split('func stummSchalten')[0];
  assert.match(tipp, /guard bereit, spricht else \{ return \}\s+if antwortTon == \.offen \{ antwortTon = \.ueberspringen \}\s+ausgabeStoppen\(\)/);
  assert.doesNotMatch(tipp, /stummSchalten|\.stopp\(|\.ende\(|hubaiText|duText/);
  assert.match(liveQuelle, /case "fertig":\s+antwortTon = \.beendet/);
  assert.match(liveQuelle, /case "unterbrochen":[^:]+antwortTon = \.beendet\s+ausgabeStoppen\(\)/);
  assert.match(liveQuelle, /func ende\(\)[\s\S]*antwortTon = \.beendet\s+ausgabeStoppen\(\)/);
  for (const art of ['du', 'hubai', 'auftrag', 'auftrag_fertig']) {
    assert.doesNotMatch(liveQuelle.split('case "' + art + '":')[1].split('case "')[0], /antwortTon/);
  }
  assert.match(extras, /if mitLive \{ live\.kugelTippen\(\) \}/);
});

test('Nur wirklich abgespielte Puffer der aktuellen Wiedergabe beenden den Sprechzustand', () => {
  assert.match(liveQuelle, /scheduleBuffer\(b, completionCallbackType: \.dataPlayedBack\)[\s\S]*?@MainActor in fertig\(\)/);
  assert.match(liveQuelle, /let nummer = ausgabeNummer\s+offenePuffer \+= 1[\s\S]*?self\.ausgabeNummer == nummer, self\.offenePuffer > 0 else \{ return \}\s+self\.offenePuffer -= 1/);
  const stopp = liveQuelle.split('func ausgabeStoppen()')[1].split('func kugelTippen()')[0];
  assert.match(stopp, /ausgabeNummer \+= 1\s+offenePuffer = 0\s+ton\?\.still\(\)/);
  assert.match(liveQuelle, /var spricht: Bool \{ offenePuffer > 0 \}/);
});

test('Neues Diktat bleibt beim Loslassen aktiv, Stopp übernimmt, nur der Pfeil sendet', () => {
  const ende = swift.slice(swift.indexOf('guard druck.loslassen()'),swift.indexOf('private func micFertig'));
  assert.match(ende,/if !umgebung\.neu && mic\.hoert && Date\(\)\.timeIntervalSince\(druckStart\) > 0\.45 \{\s+mic\.sendenNachStopp = true\s+mic\.stop\(\)\s+\}\s+else \{ mic\.halten = false \}/);
  assert.match(ende,/else if mic\.hoert \{ mic\.stop\(pruefen: true\) \}/);
  assert.match(swift,/if umgebung\.neu \|\| !mic\.halten \{ return "Pfeil sendet/);
  assert.match(swift,/if umgebung\.neu \{ WeicherRand\(farbe: stil\.bg, oben: false\)\.padding\(\.top, -14\)\.ignoresSafeArea\(edges: \.bottom\) \}/);
});
