// Sprache ist ein einmaliger Wunsch. Andere Ziele behalten Zustellung und Wiederholung.
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';

const quelle = name => readFileSync(new URL(name + '.swift', import.meta.url), 'utf8');
const app = quelle('../Hubai/HubaiApp');
const bruecke = quelle('../Hubai/Uebergabe');
const abschnitt = (anfang, ende) => app.split(anfang)[1].split(ende)[0];

test('Die native Warteschlange enthält keine automatischen Sprachstarts', () => {
  const neu = abschnitt('func oeffne(_ link:', 'private var mitteilungen').replace(/^\s*\/\/.*$/gm, '');
  // Hinter der Sperre wartet höchstens ein Wunsch. Ein älterer, der schon vorher an einem offenen Chat hing, zählt nicht mit.
  assert.match(neu, /guard offen \|\| \(!Push\.links\.contains\(where: \{ \$0\.id == Push\.hinterSperre \}\) && !Push\.sprachstart\.wartet\(\)\) else \{ return \}/);
  assert.match(neu, /if !offen \{ Push\.hinterSperre = id \}/);
  assert.match(abschnitt('func weitergeben() {', '// Hülle 6'), /linkLaeuft == nil else \{ return \}\s+Push\.hinterSperre = nil/);
  assert.match(neu, /Push\.sprachstart\.verwerfen\(\)\s+if Sprachstart\.istSprache\(link\) \{\s*if Push\.links\.isEmpty \{ Push\.sprachstart\.vormerken\(\) \}\s*\} else \{\s*let id = UUID\(\)\.uuidString\s+Push\.links\.append\(\(id, link\)\)/);
  assert.match(bruecke, /ziel == "sprechen" \|\| ziel\.utf8\.starts\(with: "sprechen:"\.utf8\)/);
  assert.match(bruecke, /jetzt >= beginn[\s\S]*jetzt - beginn < 8000/);
  assert.match(bruecke, /func nehmen\([^{]*\{\s*defer \{ verwerfen\(\) \}/);
  const weiter = abschnitt('func weitergeben() {', '// Hülle 6');
  assert.match(weiter, /if chatWechsel \|\| presentedViewController != nil \|\| !Push\.links\.isEmpty \{\s*Push\.sprachstart\.verwerfen\(\)/);
  assert.match(weiter, /guard geladen, aktiv, frei, !chatSchutz\.wartet, !chatWechsel, linkLaeuft == nil[\s\S]*if !verdeckt, let beginn = Push\.sprachstart\.nehmen\(\)[\s\S]*uebergabe\("sprachstart", String\(beginn\), auftrag: UUID\(\)\.uuidString\)/);
  assert.match(weiter, /if let blatt = presentedViewController[\s\S]*uebergabe\("link", link\.ziel, auftrag: link\.id\)/);
  assert.match(app, /func pausieren\(\) \{\s*dateiAbbrechen\(\)\s*Push\.sprachstart\.verwerfen/);
  assert.match(app, /if warFrei && !frei \{ Push\.sprachstart\.verwerfen/);
  assert.match(app, /if chatWechsel \{ Push\.sprachstart\.verwerfen/);
});

test('Chat, Pause, Kaltstart und verspätete WebKit-Antwort mit der echten JS-Brücke', () => {
  const code = text => text.split('#"""')[1].split('"""#')[0];
  const ctx = vm.createContext({});
  for (const skript of [code(quelle('UebergabeTests')), code(bruecke),
    'sitzung=true;window.hubaiNativ=m=>links.push(m.link);ereignisse.DOMContentLoaded();Date.now=()=>zeit;'])
    vm.runInContext(skript, ctx, {timeout: 1000});
  // Modell der nativen Übergabe. Die Zeit und die sichtbaren Ansichten sind synthetisch.
  let start, nr = 0;
  const vormerken = () => { start = 10000; };
  const weiter = ({chat=false, pause=false, geladen=true, jetzt=10010, verzug=0}={}) => {
    if (chat || pause) start = undefined;
    if (!geladen || start === undefined) return;
    const ursprung = start;
    start = undefined;
    if (jetzt < ursprung || jetzt - ursprung >= 8000) return;
    vm.runInContext('zeit=' + (jetzt + verzug), ctx);
    return ctx.hubaiUebergabe('sprachstart', String(ursprung), 'test' + ++nr);
  };
  vormerken(); weiter({chat:true}); weiter();
  vormerken(); weiter({pause:true}); weiter();
  vormerken(); weiter({jetzt:130000});
  vormerken(); assert.equal(weiter({jetzt:17999,verzug:1}), 'verworfen');
  assert.equal(vm.runInContext('links.length', ctx), 0);
  vormerken(); weiter({geladen:false});
  assert.equal(weiter({jetzt:15500}),true);
  weiter();
  ctx.hubaiUebergabe('link','projekt:probe','projekt');
  assert.deepEqual(Array.from(vm.runInContext('links', ctx)), ['sprechen','projekt:probe']);
});
