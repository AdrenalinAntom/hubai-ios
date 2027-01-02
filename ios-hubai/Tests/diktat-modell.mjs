// Modelle für die Diktat-Tests: Feld und Chat rechnen wie Nativ.swift, Abschnitt und Erkennung wie HubaiApp.swift.
// Ob der Swift-Code dasselbe rechnet, prüfen diktat-feld.test.mjs und diktat-verlust.test.mjs. Kein Mikrofon, kein Netz, kein Versand.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';

export const lies = pfad => readFileSync(new URL('../' + pfad, import.meta.url), 'utf8');
export const block = (text, von) => {
  const a = text.indexOf(von);
  assert.ok(a >= 0, von);
  for (let i = text.indexOf('{', a), t = 0; i < text.length; i++) {
    if (text[i] === '{') t++;
    if (text[i] === '}' && !--t) return text.slice(a, i + 1);
  }
};

// Ein Zeichen wie Character in Swift, also auch 👨‍👩‍👧
export const zeichen = s => [...new Intl.Segmenter('de', { granularity: 'grapheme' }).segment(s)].map(z => z.segment);
const ohneAnfang = (s, n) => zeichen(s).slice(n).join('');
const ohneEnde = (s, n) => { const z = zeichen(s); return z.slice(0, Math.max(0, z.length - n)).join(''); };
const amEnde = (s, n) => { const z = zeichen(s); return z.slice(Math.max(0, z.length - n)).join(''); };
const verbinden = (vor, wort) => vor + (/\S$/u.test(vor) && /^[^\s,.;:!?…)]/u.test(wort) ? ' ' : '') + wort;
export const amSchluss = { hinten: 0, buendig: false };

// DiktatFeld
export class Feld {
  constructor(entwurf, diktat = '', ort = amSchluss) { Object.assign(this, { entwurf, diktat, ort }); }
  get davor() { return ohneEnde(this.entwurf, this.ort.hinten); }
  get danach() { return amEnde(this.entwurf, this.ort.hinten); }
  get bisDiktat() {
    const abstand = this.ort.anzeigeAbstand;
    if (abstand != null) return this.davor + (abstand && this.diktat ? ' ' : '') + this.diktat;
    return this.ort.buendig ? this.davor + this.diktat : verbinden(this.davor, this.diktat);
  }
  vorne(vorn) {
    const { davor, danach, diktat, ort } = this;
    const direkt = new Feld(vorn + danach, diktat, { hinten: ort.hinten, buendig: true });
    if (ort.anzeigeAbstand == null && this.bisDiktat === davor + diktat) return direkt;
    if (!vorn.endsWith(' ')) {
      if (vorn !== davor) direkt.ort.anzeigeAbstand = false;
      return direkt;
    }
    const rein = vorn.slice(0, -1);
    const normal = new Feld(rein + danach, diktat, { hinten: ort.hinten, buendig: false });
    if (normal.bisDiktat === vorn + diktat) return normal;
    return new Feld(rein + danach, diktat, { hinten: ort.hinten, buendig: true, anzeigeAbstand: true });
  }
  get text() { return this.bisDiktat + this.danach; }
  // [Hat er nur davor oder dahinter geschrieben?, neuer Stand]
  tippen(neu) {
    const { davor, danach, diktat, bisDiktat, ort } = this;
    if (!diktat) return [true, new Feld(neu)];
    if (neu === this.text) return [true, this];
    const dahinter = ohneAnfang(neu, zeichen(bisDiktat).length), vorn = ohneEnde(neu, zeichen(diktat + danach).length);
    const kandidaten = [new Feld(davor + dahinter, diktat, { ...ort, hinten: zeichen(dahinter).length }), this.vorne(vorn)].filter(s => s.text.normalize() === neu.normalize());
    const [stand, andere] = kandidaten;
    if (andere && stand.ort.hinten !== andere.ort.hinten) return [false, this];
    if (!stand) return [false, this];
    const alt = zeichen(this.text), neuZ = zeichen(neu);
    if (neuZ.length >= alt.length) return [true, stand];
    const delta = neuZ.length - alt.length;
    if (stand.ort.hinten !== ort.hinten || neu.startsWith(bisDiktat)) {
      const n = Math.min(ort.hinten, stand.ort.hinten) + 1;
      if (alt.slice(-n).join('') === neuZ.slice(-n).join('')) return [false, this];
    } else {
      const n = zeichen(bisDiktat).length - zeichen(diktat).length + delta + 1;
      if (alt.slice(0, n).join('') === neuZ.slice(0, n).join('')) return [false, this];
    }
    return [true, stand];
  }
}

// ChatMikro, das Eingabefeld und die Blase nach dem Pfeil
export class Chat {
  constructor(eingabe = '', bilder = []) {
    Object.assign(this, { eingabe, bilder, ort: amSchluss, hoert: false, prueft: false, text: '', ausSprache: false, tastatur: false, fehler: null, hinweise: [], blase: null, gesendet: [] });
  }
  get diktatFeld() { return new Feld(this.eingabe, this.hoert ? this.text : '', this.ort); }
  get feld() { return this.hoert ? this.diktatFeld.text : this.eingabe; }
  starten() { if (!this.blase) Object.assign(this, { ort: amSchluss, text: '', hoert: true, prueft: false }); }
  stopp() { if (this.hoert) this.prueft = true; }
  abbrechen() { this.hoert = this.prueft = false; }
  meldung(text) {
    if (!this.hoert && !this.blase) return;
    this.text = text;
    if (this.blase) this.blase.text = new Feld(this.blase.davor, text, this.ort).text;
  }
  fertig(text, fehler = null) {
    if (!this.hoert && !this.blase) return;
    if (!fehler) this.text = text;
    const hatText = this.text.trim() !== '', grund = fehler ?? (hatText ? null : 'nichts verstanden');
    if (this.blase) { this.blaseFertig(grund); return; }
    this.abbrechen();
    if (hatText) { this.eingabe = new Feld(this.eingabe, this.text, this.ort).text; this.ausSprache = true; }
    this.fehler = grund;
  }
  tippen(neu, gezeigt = this.diktatFeld) {
    if (neu === gezeigt.text) return;
    const [daneben, stand] = gezeigt.tippen(neu);
    if (!this.hoert) {
      if (this.eingabe === gezeigt.text) this.eingabe = neu;
      else if (daneben && this.eingabe === new Feld(gezeigt.entwurf, this.text, gezeigt.ort).text) this.eingabe = new Feld(stand.entwurf, this.text, stand.ort).text;
      return;
    }
    if (!daneben || this.eingabe !== gezeigt.entwurf || this.ort.hinten !== gezeigt.ort.hinten || this.ort.buendig !== gezeigt.ort.buendig || this.ort.anzeigeAbstand !== gezeigt.ort.anzeigeAbstand) {
      this.tastatur = false;
      this.hinweise.push(this.prueft ? 'Diktat wird geprüft' : 'Stopp zum Bearbeiten');
      return;
    }
    this.eingabe = stand.entwurf;
    this.ort = stand.ort;
  }
  // Pfeil während der Aufnahme: Das Feld ist frei, die Blase schreibt noch mit. Hinaus geht sie erst mit dem fertigen Text.
  pfeil() {
    this.blase = { davor: this.eingabe, text: this.feld, bilder: this.bilder, holen: false };
    Object.assign(this, { eingabe: '', bilder: [], hoert: false, ausSprache: false });
  }
  // „Zurück ins Feld“ an dieser Blase
  zurueck() { if (this.blase) this.blase.holen = true; }
  blaseFertig(grund) {
    const { davor, bilder, holen } = this.blase, text = new Feld(davor, this.text, this.ort).text;
    this.blase = null;
    if (!grund && !holen) { this.gesendet.push({ text, bilder }); return; }
    this.eingabe = [text, this.eingabe].filter(Boolean).join('\n');
    this.bilder = [...bilder, ...this.bilder];
    this.fehler = grund;
  }
}
// Buchstabe für Buchstabe, wie es die Tastatur tut
export const schreiben = (c, stelle, text) => zeichen(text).forEach((b, i) => {
  const z = zeichen(c.feld);
  z.splice(stelle + i, 0, b);
  c.tippen(z.join(''));
});
export const hintenSchreiben = (c, text) => schreiben(c, zeichen(c.feld).length, text);

// DiktatAbschnitt.vollstaendig: Jedes Wort des Originals steht in derselben Reihenfolge im Vorschlag
const woerter = s => s.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter(Boolean);
const vollstaendig = (vorschlag, original) => {
  const rest = woerter(vorschlag);
  let ab = 0;
  return woerter(original).every(wort => (ab = rest.indexOf(wort, ab) + 1) > 0);
};

const gemeinsam = (a, b) => {
  const t = Array.from({ length: a.length + 1 }, () => Array(b.length + 1).fill(0));
  a.forEach((x, i) => b.forEach((y, j) => { t[i + 1][j + 1] = x === y ? t[i][j] + 1 : Math.max(t[i][j + 1], t[i + 1][j]); }));
  return t[a.length][b.length];
};
const buchstaben = s => zeichen(woerter(s).join(''));
const aehnlich = (a, b) => {
  const x = buchstaben(a), y = buchstaben(b), kurz = Math.min(x.length, y.length);
  if (!kurz) return true;
  let anfang = 0;
  while (anfang < kurz && x[anfang] === y[anfang]) anfang++;
  return anfang >= kurz / 2 || gemeinsam(x, y) >= Math.max(x.length, y.length) * 3 / 5;
};
const ziffern = l => l.some(w => /\p{N}/u.test(w));
const mitZahl = l => ziffern(l) || l.some(w => /^(null|eins|zwei|zwo|drei|vier|fünf|sechs|sieben|acht|neun|elf|zwölf)$|(zehn|zig|ßig|hundert|tausend|million|millionen)$/u.test(w));
const zahlenform = (a, b) => (ziffern(a) || ziffern(b)) && mitZahl(a) && mitZahl(b);
const beginntWie = (neu, satz) => {
  const a = woerter(satz), b = woerter(neu), x = buchstaben(satz), y = buchstaben(neu).slice(0, x.length);
  let gleich = 0;
  while (gleich < y.length && x[gleich] === y[gleich]) gleich++;
  return gleich >= x.length / 2 || gemeinsam(x, y) >= x.length * 7 / 10 || (a[0] === b[0] && zahlenform(a, b));
};
const stehtIn = (neu, alt) => {
  const x = buchstaben(neu), y = buchstaben(alt);
  let zeile = [], laengste = 0;
  for (const a of x) {
    zeile = y.map((b, j) => a === b ? (j ? zeile[j - 1] ?? 0 : 0) + 1 : 0);
    laengste = Math.max(laengste, ...zeile);
  }
  return laengste * 10 >= x.length * 7;
};
const fremd = (neu, alt) => {
  const a = woerter(alt), b = woerter(neu);
  return a.length >= 3 && b.length > 0 && gemeinsam(a, b) <= a.length / 4 && !zahlenform(a, b) && !aehnlich(alt, neu);
};
const waechst = (alt, neu) => { const a = woerter(alt), b = woerter(neu); return b.length >= a.length && gemeinsam(a, b) >= a.length / 2; };
const nurAus = (neu, davor) => { const b = woerter(neu); return gemeinsam(woerter(davor), b) >= b.length * 3 / 4; };
const ganzeFassung = (neu, alt) => { const a = woerter(alt), b = woerter(neu); return b.length >= a.length && gemeinsam(a, b) >= a.length * 3 / 4; };

// DiktatAbschnitt: was das iPhone in einem Erkennungsauftrag meldet
// Zeichengleich. Anders sein darf nur der erste Buchstabe eines gewöhnlichen Worts ab drei Buchstaben und ein Punkt oder Komma am Ende, nicht nach einer Zahl
const genau = s => s.trim().split(/\s+/u).join(' ').replace(/(?<=\p{L}\p{M}*)[.,]$/u, '')
  .replace(/^\p{L}(?=\p{Ll}{2,}(?: |$))/u, b => b.toLowerCase());
// Hat hubai genau den einfachen Text gehört, Wort für Wort? ohneWort: Sekunden Sprache, zu denen es kein Wort hat.
const worte = s => s.toLowerCase().trim().split(/\s+/u).map(w => w.replace(/[.,!?]+$/, '') || w).join(' ');
export const nurEinmal = (hubai, einfach, ohneWort) => Number.isFinite(ohneWort) && ohneWort >= 0 && ohneWort <= 0.3 && worte(hubai) === worte(einfach);
export class Abschnitt {
  #davor = '';
  saetze = [];        // aus denen davor besteht
  get davor() { return this.#davor; }
  set davor(s) { this.#davor = s; if (s) this.saetze.push(this.aktuell); else this.saetze = []; }
  aktuell = '';
  ende = 0;
  grenze = 0;
  beginn = 0;
  anfang = 0;
  get text() { return this.davor ? this.davor + ' ' + this.aktuell : this.aktuell; }
  // Der Text ohne einen Satz, der gleich danach wortgleich noch einmal kommt. null: keine Wiederholung oder mehrere.
  get einfach() {
    if (!this.saetze.length) return null;
    let liste = [], doppelt = 0;
    for (const satz of [...this.saetze, this.aktuell]) {
      const lang = woerter(satz).length >= 6;
      if (lang && genau(liste.join(' ')) === genau(satz)) { liste = []; doppelt++; }
      else if (lang && liste.length && genau(liste.at(-1)) === genau(satz)) { liste.pop(); doppelt++; }
      liste.push(satz);
    }
    return doppelt === 1 ? liste.join(' ') : null;
  }
  uebernehmen(roh, ab, bis) {
    const neu = roh.trim(), zahl = s => s.split(/\s+/u).filter(Boolean).length;
    if (!neu) return this.text;
    if (this.ende > 0 && ab > this.ende && bis > ab) {
      this.davor = this.text;
      this.grenze = this.ende;
      this.beginn = ab;
    } else if (this.davor && ab <= this.grenze) {
      if (vollstaendig(neu, this.text) || ganzeFassung(neu, this.text)
        || (waechst(this.aktuell, neu) && buchstaben(neu).join('').includes(buchstaben(this.davor).join('')))) {
        this.davor = '';
        this.grenze = 0;
        this.beginn = ab;
      } else if (nurAus(neu, this.davor) || stehtIn(neu, this.davor)) return this.text;
      else if (bis > ab ? ab <= this.anfang + 0.3 : !beginntWie(neu, this.aktuell) && beginntWie(neu, this.davor)) {
        if (!waechst(this.aktuell, neu)) return this.text;
        this.davor = '';
        this.grenze = 0;
        this.beginn = ab;
      }
      else if (!waechst(this.aktuell, neu)) {
        if (fremd(neu, this.aktuell)) {
          this.davor = this.text;
          this.beginn = ab;
        } else if (zahl(neu) < zahl(this.aktuell)) return this.text;
      }
    } else if (!(bis > ab && (ab <= this.beginn + 0.3 || bis <= this.ende)) && !stehtIn(neu, this.aktuell) && fremd(neu, this.aktuell)) {
      this.davor = this.text;
      this.grenze = Math.max(this.ende, ab);
      this.beginn = ab;
    } else {
      const verbunden = s => s.toLowerCase().replace(/(?<![\p{L}\p{N}_])hub\s+ai(?![\p{L}\p{N}_])/gu,'hubai').replace(/(?<![\p{L}\p{N}_])test\s+flight(?![\p{L}\p{N}_])/gu,'testflight');
      const vergleich = s => verbunden(s).replace(/\p{Nd}+/gu,'0');
      if (zahl(neu) < zahl(this.aktuell) && !vollstaendig(vergleich(neu),vergleich(this.aktuell))) return this.text;
      if (zahl(neu) === zahl(this.aktuell) && zahl(verbunden(neu)) < zahl(verbunden(this.aktuell)) && vollstaendig(verbunden(this.aktuell),verbunden(neu))) return this.text;
    }
    if (!this.aktuell) this.beginn = ab;
    if (!this.davor) this.anfang = ab;
    this.aktuell = neu;
    this.ende = Math.max(this.ende, bis);
    return this.text;
  }
}

// Sprache, soweit es den Text eines Diktats angeht. melden(text, fertig) geht an den Chat.
export class Erkennung {
  roh = [];           // Text vom iPhone je Abschnitt
  genau = {};         // Text von hubai je Abschnitt
  vorschlaege = {};
  ohneWort = {};      // Sekunden Sprache, zu denen hubai kein Wort hat
  einfach = {};       // roh ohne Sätze, die vielleicht nur noch einmal gemeldet wurden
  teil = '';          // Text vom iPhone im laufenden Auftrag
  ton = [];           // was der Rekorder seit dem letzten Schnitt aufgenommen hat
  anHubai = [];       // was auf der Aufnahme ist, die hubai je Abschnitt bekommt
  offen = 0;
  stoppNr = null;
  gestoppt = false;
  schliesst = false;
  fertig = false;
  auftrag = new Abschnitt();
  constructor(melden) { this.melden = melden; }
  get gesamt() {
    const teile = this.roh.map((text, nr) => this.genau[nr] ?? text);
    if (this.stoppNr === null && !this.schliesst) teile.push(this.teil);
    return teile.map(t => t.trim()).filter(Boolean).join(' ');
  }
  iphone(text, ab, bis) {
    if (this.schliesst || this.fertig) return;
    this.teil = this.auftrag.uebernehmen(text, ab, bis);
    const nr = this.stoppNr;
    if (nr !== null) {
      this.roh[nr] = this.teil;
      this.einfach[nr] = this.auftrag.einfach;
      this.abgleichen(nr);
    }
    this.melden(this.gesamt, false);
  }
  // Das iPhone beendet seinen Auftrag: in einer Pause von selbst, sonst nach Stopp
  auftragEnde() {
    if (this.schliesst || this.fertig) return;
    if (this.gestoppt) { this.abschliessen(); return; }
    this.abgeben();
    this.auftrag = new Abschnitt();
  }
  abgleichen(nr) {
    const t = this.vorschlaege[nr], e = this.einfach[nr];
    if (!t) return;
    if (vollstaendig(t, this.roh[nr])) this.genau[nr] = t;
    else if (e && nurEinmal(t, e, this.ohneWort[nr])) this.genau[nr] = e;
    else delete this.genau[nr];
  }
  abgeben() {
    const ton = this.schneiden();
    if (this.stoppNr !== null) return;
    const t = this.teil.trim();
    this.teil = '';
    if (!t) return;
    this.roh.push(t);
    this.einfach[this.roh.length - 1] = this.auftrag.einfach;
    if (ton) this.fragen(ton);
  }
  schneiden() { return this.ton.splice(0).join(' '); }
  fragen(ton) { this.offen++; this.anHubai[this.roh.length - 1] = ton; }
  // hubai antwortet. Ohne Angabe hat es jedes Wort der Aufnahme gehört, null heißt: keine Verbindung.
  hubai(nr, text = this.anHubai[nr], ohneWort) {
    this.offen--;
    if (text) { this.ohneWort[nr] = ohneWort; this.vorschlaege[nr] = text; this.abgleichen(nr); }
    if (this.fertig) return;
    if (!this.schliesst) this.melden(this.gesamt, false);
    else if (this.offen <= 0) this.fertigMelden();
  }
  stopp() {
    this.gestoppt = true;
    if (this.stoppNr !== null) return;
    const ton = this.schneiden();
    if (!ton) return;
    this.roh.push(this.teil);
    this.stoppNr = this.roh.length - 1;
    this.einfach[this.stoppNr] = this.auftrag.einfach;
    this.fragen(ton);
  }
  // Das iPhone ist fertig, oder 1,5 Sekunden nach Stopp
  abschliessen() {
    if (this.schliesst || this.fertig) return;
    if (this.stoppNr === null) this.abgeben();
    this.schliesst = true;
    if (this.offen <= 0) this.fertigMelden();
    else this.melden(this.gesamt, false);
  }
  // Alle Antworten sind da, oder die Wartezeit auf hubai ist um
  fertigMelden() {
    if (this.fertig) return;
    this.fertig = true;
    this.melden(this.gesamt, true);
  }
}
