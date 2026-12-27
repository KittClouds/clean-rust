// node nights.js : part three once more with the JavaScript nest of camps one and two, and other dice. 31 of 63 asleep, one spoilt cell a day.
const fs = require('fs'), path = require('path'), read = p => fs.readFileSync(path.join(__dirname, p), 'utf8');
new Function('console', 'process', read('../../bc-goldentimegel-a00/oracles/engine.js') + read('../../bc-goldentimegel-a01/oracles/nest.js') + read('../../bc-goldentimegel-a02/oracles/dream.js') + `
let s = 12345; const rnd = n => { s = Math.imul(s ^ s >>> 15, 1 | s) + 0x6D2B79F5 | 0; let t = s ^ s >>> 14; t = Math.imul(t ^ t >>> 7, 61 | t); return ((t ^ t >>> 14) >>> 0) % n; }, word = () => (rnd(65536) << 16 | rnd(65536)) >>> 0;
let ok = true; const NIGHTS = 60;
for (const first of [true, false]) for (let life = 0; life < 3; life++) {
  const t = Nest([3, 3]); for (let p = 0; p < t.total; p++) if (t.is[p]) { t.cells[p] = word(); t.cells[t.total + p] = word(); } settleNest(t); const was = t.cells.slice(), who = new Uint8Array(63), d = { t, gels: 63, homes: new Uint8Array(63) }, dice = { s: BigInt(life + 5) };
  const same = () => { for (let i = 0; i < was.length; i++) if (t.is[i % t.total] && was[i] !== t.cells[i]) return false; return true; };
  let night = 0; for (; night < NIGHTS; night++) {
    for (;;) { const p = rnd(t.total); if (t.is[p]) { t.cells[rnd(t.rungs) * t.total + p] = word(); break; } }
    if (first) mendNest(t);
    fallAsleep(d, false, 31, dice, who); for (let p = 0; p < t.total; p++) if (who[p >> 6] && t.is[p]) { t.lost[p] = (1 << t.rungs) - 1; for (let r = 0; r < t.rungs; r++) t.cells[r * t.total + p] = 0; }
    const whole = mendNest(t).whole; if (whole && !same()) { ok = false; console.log('says whole and is not'); } if (!whole || !same()) break;
  }
  if (first !== (night === NIGHTS)) { ok = false; console.log('UNEXPECTED', first, life, night); }
  console.log((first ? 'heals first' : 'sleeps as it is') + ', life ' + life + ': whole for ' + night + ' of ' + NIGHTS + ' nights');
}
console.log('nights: ' + (ok ? 'as in the judging' : 'NOT as in the judging')); process.exit(ok ? 0 : 1);`)(console, process);
