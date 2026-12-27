// The world of cli/life.odin, written anew from PLAN.md on top of base camp's engine.js and camp three's homes.js. Used by second_voice.js and by the page.
const M64 = (1n << 64n) - 1n, Dice = s => ({ s: BigInt(s) });
function roll(d) { d.s = d.s + 0x9E3779B97F4A7C15n & M64; let z = d.s; z = (z ^ z >> 30n) * 0xBF58476D1CE4E5B9n & M64; z = (z ^ z >> 27n) * 0x94D049BB133111EBn & M64; return z ^ z >> 31n; }
const below = (d, x) => Number((roll(d) >> 33n) % BigInt(x));
// Homes on places chosen by lot: they never walk, and are used where they save most
function shareAtSites(w, v) {
  const to = hands(w)[v]; let most = 1, f = null;
  for (let h = STATIONS; h < NODES; h++) { if (w.at[h] >= 0) continue; const s = w.site[h], far = q => apart(w.z, s, w.at[q]); for (const a of to) for (const b of to) if (b > a) { const save = between(w, v, a) + between(w, v, b) - far(v) - far(a) - far(b); if (save > most) { most = save; f = [h, a, b]; } } }
  if (!f) return false; const was = w.thread.map(t => t.slice());
  if (putBetween(w, v, f[1], f[0]) && putBetween(w, v, f[2], f[0])) { w.at[f[0]] = w.site[f[0]]; return true; } w.thread = was; return false;
}
function turnByLot(w) {
  let busy = false;
  for (let h = STATIONS; h < NODES; h++) { if (w.at[h] < 0) continue; if (hands(w)[h].length <= 2) { leave(w, h); busy = true; continue; } for (let i = 0; i < NODES; i++) if (i !== h && w.at[i] === w.at[h]) { w.thread = w.thread.map(t => { t = t.map(q => q === h ? i : q); straighten(t); return t; }); w.at[h] = -1; busy = true; break; } }
  for (let v = 0; v < NODES; v++) if (w.at[v] >= 0) busy = shareAtSites(w, v) || busy;
  return busy;
}
function World(homes, byLot, seed) {
  const b = Body(6, homes ? { life: 1 } : {}, 4, 256), luck = Dice(seed), w = { b, homes, byLot, talk: Dice(seed + 1), restless: true, busy: true, stale: true, tick: 0, name: 0, out: new Map(), n: { sent: 0, came: 0, lost: 0, refused: 0, took: 0, least: 0 }, tubes: 0, late: 0, built: 0 };
  for (let p = 0; p < 4096; p++) { const x = p & 63, y = p >> 6; if (x % 8 === 7 && y % 8 === 7 || x > 55 && y > 55) { b.dead[p] = 1; b.goo[p] = 0; } }
  w.st = []; while (w.st.length < 8) { const q = below(luck, 4096); if (!b.dead[q] && w.st.every(x => apart(b.z, x, q) >= 12)) w.st.push(q); }
  w.friend = []; w.stay = []; for (let i = 0; i < 8; i++) { w.friend.push(i + 1 + below(w.talk, 7) & 7); w.stay.push(1 + below(w.talk, 60)); }
  w.web = Web(b.z, w.st); w.web.site = Array.from({ length: NODES }, () => { let q; do q = below(luck, 4096); while (b.dead[q]); return q; });
  w.d = Ground(b); w.cell = w.st.map(Cell); w.was = [new Int32Array(4096), new Int32Array(4096)]; return w;
}
function other(w, i, f) { let a = i + 1 + f & 7; if (a === w.friend[i]) a = i + 7 & 7; w.friend[i] = a; }
function day(w) {
  const b = w.b, t = b.now;
  if (t % 4 === 0) {
    const i = t / 4 % 8, f = below(w.talk, 6), long = 1 + below(w.talk, 60), stray = below(w.talk, 100), any = below(w.talk, 7);
    if (w.restless) { if (w.stay[i] === 0) { other(w, i, f); w.stay[i] = long; } w.stay[i]--; }
    const to = stray < 10 ? i + 1 + any & 7 : w.friend[i]; w.name = w.name % 65000 + 1; w.n.sent++;
    if (send(b, w.st[i], w.st[to], w.name, w.name)) w.out.set(w.name, [t, apart(b.z, w.st[i], w.st[to]), i, to]); else w.n.refused++;
    wrote(w.cell[i], to, { mind: false, body: false, hold: 0, trust: 0 });
    if (w.homes) { const r = decide(w.web, i, rates(w.cell[i])); if (r.changed) w.busy = w.stale = true; }
  }
  if (w.homes && t % 8 === 7) { if (w.busy) for (let k = 0; k < 4; k++) { w.busy = w.byLot ? turnByLot(w.web) : turn(w.web); w.stale = w.stale || w.busy; } if (w.stale && !w.busy) { lay(w.d, w.web); w.stale = false; } }
  live(b); if (w.homes) tend(w.d);
  for (const x of b.reports) { const l = w.out.get(x.letter.name); if (!l) continue; w.out.delete(x.letter.name); if (x.news === 'ARRIVED') { w.n.came++; w.n.took += b.now - l[0]; w.n.least += l[1]; came(w.cell[l[3]], l[2]); } else w.n.lost++; }
  for (const l of w.out.values()) if (b.now - l[0] > l[1]) w.late++;
  for (const q of [0, 1]) for (let p = 0; p < 4096; p++) { const x = b.thick[q][p]; w.tubes += x; if (x > w.was[q][p]) w.built += x - w.was[q][p]; w.was[q][p] = x; }
}
// What happens before anybody becomes young, and becoming young
function shock(w, sky, seed) { if (sky !== 'CALM') { w.restless = sky === 'UPHEAVAL'; for (let i = 0; i < 8; i++) { other(w, i, below(Dice(seed + 77 + i), 6)); w.stay[i] = 6 + below(Dice(seed + 177 + i), 60); } } }
function handOver(w, homes) { const b = w.b; if (!homes && w.homes) { b.h.life = 64; for (const q of [0, 1]) for (let p = 0; p < 4096; p++) if (b.thick[q][p] >= 13) b.life[q][p] = 64; } w.homes = homes; w.byLot = false; w.busy = true; }
function youngHead(w) { for (const c of w.cell) c.slow = c.fast.map(x => x.slice()); }
function youngFeet(w) { const b = w.b; for (const q of [0, 1]) { for (let p = 0; p < 4096; p++) { b.goo[p] += b.thick[q][p]; b.thick[q][p] = 0; b.life[q][p] = 0; } w.d.want[q].fill(0); w.was[q].fill(0); } w.web.thread = w.web.thread.map(() => []); w.web.at.fill(-1, 8); w.busy = w.stale = true; }
function twin(from) { const w = structuredClone(from); w.web.z = w.b.z; w.d.b = w.b; return w; }
