import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const lesen = name => readFileSync(new URL('../Hubai/' + name + '.swift', import.meta.url), 'utf8');
const swift = lesen('Nativ');
const extras = lesen('ChatExtras');
const skript = lesen('Uebergabe').split('#"""')[1].split('"""#')[0];

test('Live aus der Leiste nutzt die geschützte Übergabe und lässt Entwürfe stehen', () => {
  let starts = 0, gesperrt = true, treffer = '#hbSeg', text = '';
  const window = {
    hubaiFab: () => { starts++; },
    hubaiNativ() {}, addEventListener() {},
    webkit: { messageHandlers: { hubai: { postMessage() {} } } }
  };
  const document = {
    body: { classList: { contains: () => gesperrt } }, visibilityState: 'visible',
    querySelector: s => s.split(',').some(t => t.trim().endsWith(treffer)),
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
  assert.equal(starts,0);
  assert.equal(live(),true);
  assert.equal(starts,1);
  text = 'Offener Entwurf';
  assert.equal(live(),true);
  text = '';
  treffer = '.nimmtauf';
  assert.equal(live(),false);
  treffer = 'andere Seite';
  assert.equal(live(),true);
  assert.equal(starts,1);
  treffer = '#pjRolle';
  assert.equal(live(),true);
  assert.equal(starts,2);
  assert.match(lesen('HubaiApp'),/func kugelGespräch\(\)[\s\S]*?uebergabe\("chat", "live"\)/);
});

test('Nur echte aktive Audiodaten lassen die echte Taste pulsieren', () => {
  assert.match(swift,/modalPresentationStyle = \.overFullScreen/);
  assert.match(swift,/fab\.layer\.removeAnimation\(forKey: name\)[\s\S]*?isReduceMotionEnabled[\s\S]*?fab\.layer\.add\(puls/);
  assert.match(extras,/phase == \.active && !wenigerBewegung && mitLive &&\s+live.bereit && live.mikroLiefert && !live.stumm && live.meldung == nil/);
  assert.match(extras,/\.onDisappear \{ puls\?\(false\); live\.ende\(\)/);
  assert.match(extras,/if ausKugel && mitLive && live.meldung == nil \{ gespraechskarte \}\s+else \{ vollbild \}/);
});

test('Neues Diktat bleibt beim Loslassen aktiv, Stopp übernimmt, nur der Pfeil sendet', () => {
  const ende = swift.slice(swift.indexOf('guard druck.loslassen()'),swift.indexOf('private func micFertig'));
  assert.match(ende,/if !umgebung\.neu && mic\.hoert && Date\(\)\.timeIntervalSince\(druckStart\) > 0\.45 \{\s+mic\.sendenNachStopp = true\s+mic\.stop\(\)\s+\}\s+else \{ mic\.halten = false \}/);
  assert.match(ende,/else if mic\.hoert \{ mic\.stop\(\) \}/);
  assert.match(swift,/if umgebung\.neu \|\| !mic\.halten \{ return "Pfeil sendet/);
  assert.match(swift,/LinearGradient\(colors: \[\.black, \.clear\].*height: 16/);
});
