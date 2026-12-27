// The gel that dreams in JavaScript: the same steps as src/dream.odin and src/home.odin, on top of a00's engine.js and a01's nest.js. oracles/page_replay.js compares.
const WINDOW = 128;
function Dreamer(t, b) { const z = b.z, flat = new Int32Array(t.total); for (let p = 0; p < t.total; p++) { const [x, y] = xy(t, p); flat[p] = y << z.k | x; } const small = t.book[0].z.n + 1; return { t, b, flat, small, gels: t.book[1].z.n, homes: new Uint8Array(t.total / small).fill(homeOf(0, 0)), passed: new Int32Array(t.total / small) }; }
const anatomy = (d, p) => (d.b.thick[0][d.flat[p]] >= CLOSED ? 1 : 0) | (d.b.thick[1][d.flat[p]] >= CLOSED ? 2 : 0);
function note(d) { let n = 0; for (let p = 0; p < d.t.total; p++) if (d.t.is[p]) { const v = (d.t.cells[p] ^ anatomy(d, p)) & 3; if (v) { writeCell(d.t, p, 0, v); n++; } } return n; }
function meltTube(b, w, f) { b.goo[f] += b.thick[w][f]; b.thick[w][f] = 0; b.life[w][f] = 0; }
function forget(d, who) { const t = d.t; for (let p = 0; p < t.total; p++) if (who[p / d.small | 0] && t.is[p]) { t.lost[p] = (1 << t.rungs) - 1; for (let r = 0; r < t.rungs; r++) t.cells[r * t.total + p] = 0; meltTube(d.b, 0, d.flat[p]); meltTube(d.b, 1, d.flat[p]); } }
const recall = d => mendNest(d.t).whole;
function putBack(d) {
  const { t, b } = d;
  for (let p = 0; p < t.total; p++) if (t.is[p]) for (let w = 0; w < 2; w++) { const f = d.flat[p], q = beside(b.z, f, w); if (!(t.cells[p] >> w & 1)) meltTube(b, w, f); else if (q >= 0 && !b.dead[f] && !b.dead[q]) b.life[w][f] = Math.max(b.life[w][f], b.h.life); }
}
const bound = b => { let s = 0; for (const l of b.thick) for (const x of l) s += x; return s; };
// new and old: {bound, ticks, least}. Whole numbers, and small enough for these to be exact
function better(a, o) {
  if (!a.least || !o.least || !o.bound) return false;
  const u = BigInt(a.bound) * 10000n, s = BigInt(a.ticks) * BigInt(o.least) * 10000n, u0 = BigInt(o.bound), s0 = BigInt(o.ticks) * BigInt(a.least);
  return u <= 10100n * u0 && s <= 10100n * s0 && u * s0 + s * u0 <= 19800n * u0 * s0;
}
function homeOf(v, doubt) { const a = v & 1, b = v >> 1 & 1, c = v >> 2 & 1; return v & 7 | (a ^ b) << 3 | (a ^ c) << 4 | (b ^ c) << 5 | doubt << 6; }
function homeWord(x) { // [word, sure]
  const a = x & 1, b = x >> 1 & 1, c = x >> 2 & 1, e = (x >> 3 & 1 ^ a ^ b) | (x >> 4 & 1 ^ a ^ c) << 1 | (x >> 5 & 1 ^ b ^ c) << 2;
  return [(e === 3 ? x ^ 1 : e === 5 ? x ^ 2 : e === 6 ? x ^ 4 : x) & 7, e !== 7];
}
function tellHome(x, news) { const [v, sure] = homeWord(x), doubt = x >> 6; return sure && v === (news & 7) ? homeOf(v, 0) : doubt >= 2 ? homeOf(news, 0) : sure ? homeOf(v, doubt + 1) : x & 63 | doubt + 1 << 6; }
function listen(d) { const u = d.b.used; for (let p = 0; p < d.t.total; p++) { const f = 4 * d.flat[p]; d.passed[p / d.small | 0] += u[f] + u[f + 1] + u[f + 2] + u[f + 3]; } }
function speak(d) {
  for (let g = 0; g < d.homes.length; g++) {
    let road = 0, v = 0; for (let p = g * d.small; p < (g + 1) * d.small; p++) { const a = anatomy(d, p); road += (a & 1) + (a >> 1); }
    while (v < 7 && road << 4 >= d.passed[g] * (v + 1) && road > 0) v++;
    d.homes[g] = tellHome(d.homes[g], v); d.passed[g] = 0;
  }
}
function canWake(d, who) { const b = d.t.book[1]; b.cells.fill(0); for (let x = 0; x < d.gels; x++) b.lost[x] = who[x] ? (1 << b.rungs) - 1 : 0; return mend(b).whole; }
// dice: {s: BigInt}
function fallAsleep(d, byWord, count, dice, who) {
  who.fill(0); const refused = new Uint8Array(d.gels), ticket = x => { const [v] = homeWord(d.homes[x]); return byWord ? v * v : 1; }; let asleep = 0;
  while (asleep < count) {
    let all = 0; for (let x = 0; x < d.gels; x++) if (!who[x] && !refused[x]) all += ticket(x);
    if (!all) break;
    dice.s = BigInt.asUintN(64, dice.s * 6364136223846793005n + 1442695040888963407n);
    let draw = Number((dice.s >> 32n) * BigInt(all) >> 32n);
    for (let x = 0; x < d.gels; x++) { if (who[x] || refused[x]) continue; const w = ticket(x); if (draw >= w) { draw -= w; continue; } who[x] = 1; if (canWake(d, who)) asleep++; else { who[x] = 0; refused[x] = 1; } break; }
  }
  return asleep;
}
