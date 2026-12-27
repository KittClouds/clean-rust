// Camp three: homes that walk, Why's mind and a blastema. The same whole numbers as src/*.odin; page_replay.js holds the two together.
const STATIONS = 8, NODES = 24, LONG = 14, UNHEARD = 1 << 20, LETTER = 256, UNIT = 7, FINE = 4, QUICK = 2, PATIENT = 5, ALWAYS = 255, GRACE = 96;
const REASONS = ['SURE', 'NOTHING_LEFT', 'NOT_WORTH_IT', 'NO_WORDS', 'NEEDS_A_FRIEND'];
function Web(z, at) { return { z, at: Int32Array.from({ length: NODES }, (_, i) => i < STATIONS ? at[i] : -1), thread: Array.from({ length: STATIONS }, () => []), alone: false, still: false }; }
const between = (w, a, b) => apart(w.z, w.at[a], w.at[b]);
function hands(w, but) { const to = Array.from({ length: NODES }, () => new Set()); w.thread.forEach((t, k) => { if (k !== but) for (let i = 1; i < t.length; i++) { to[t[i - 1]].add(t[i]); to[t[i]].add(t[i - 1]); } }); return to.map(s => [...s].sort((a, b) => a - b)); }
function roadLength(w) { let s = 0; hands(w).forEach((h, a) => { for (const b of h) if (b > a) s += between(w, a, b); }); return s; }
function straighten(t) { for (let i = 0; i < t.length; i++) { const j = t.lastIndexOf(t[i]); if (j > i) t.splice(i, j - i); } }
function putBetween(w, a, b, home) {
  for (const t of w.thread) for (let i = 1; i < t.length; i++) if (t[i - 1] === a && t[i] === b || t[i - 1] === b && t[i] === a) { if (t.length === LONG) return false; t.splice(i, 0, home); i++; }
  w.thread.forEach(straighten); return true;
}
function leave(w, home) { w.thread = w.thread.map(t => t.filter(x => x !== home)); w.at[home] = -1; }
function turn(w) {
  let busy = false; const xy = i => [w.at[i] & w.z.side - 1, w.at[i] >> w.z.k], step = (more, less, all) => 2 * more > all ? 1 : 2 * less > all ? -1 : 0;
  for (let h = STATIONS; h < NODES; h++) {
    if (w.at[h] < 0) continue;
    const mine = hands(w)[h], all = mine.length; if (all <= 2) { leave(w, h); busy = true; continue; }
    const [x, y] = xy(h); let r = 0, l = 0, d = 0, u = 0;
    for (const i of mine) { const [a, b] = xy(i); r += a > x; l += a < x; d += b > y; u += b < y; }
    let dx = step(r, l, all), dy = step(d, u, all); if (dx && dy) { if (Math.abs(r - l) >= Math.abs(d - u)) dy = 0; else dx = 0; }
    const p = (y + dy << w.z.k) + x + dx; if ((dx || dy) && p < w.z.n) { w.at[h] = p; busy = true; }
    for (let i = 0; i < NODES; i++) if (i !== h && w.at[i] === w.at[h]) { w.thread = w.thread.map(t => { t = t.map(q => q === h ? i : q); straighten(t); return t; }); w.at[h] = -1; busy = true; break; }
  }
  if (!w.alone) for (let v = 0; v < NODES; v++) if (w.at[v] >= 0) busy = share(w, v) || busy;
  return busy;
}
function share(w, v) {
  const to = hands(w)[v], xy = i => [w.at[i] & w.z.side - 1, w.at[i] >> w.z.k], [x, y] = xy(v); let most = 1, fa = -1, fb = -1, fx = 0, fy = 0;
  const common = (o, a, b) => Math.min(a, b) > o ? Math.min(a, b) - o : Math.max(a, b) < o ? Math.max(a, b) - o : 0;
  for (const a of to) for (const b of to) { if (b <= a) continue; const [ax, ay] = xy(a), [bx, by] = xy(b), dx = common(x, ax, bx), dy = common(y, ay, by), s = Math.abs(dx) + Math.abs(dy); if (s > most) { most = s; fa = a; fb = b; fx = dx; fy = dy; } }
  if (fa < 0) return false;
  const was = w.thread.map(t => t.slice()), p = (y + fy << w.z.k) + x + fx;
  if (p === w.at[fa] || p === w.at[fb]) { const [a, b] = p === w.at[fa] ? [fa, fb] : [fb, fa]; if (putBetween(w, v, b, a)) return true; w.thread = was; return false; }
  const free = w.at.indexOf(-1, STATIONS); if (free < 0 || p >= w.z.n) return false;
  if (putBetween(w, v, fa, free) && putBetween(w, v, fb, free)) { w.at[free] = (y + (fx ? 0 : Math.sign(fy)) << w.z.k) + x + Math.sign(fx); return true; }
  w.thread = was; return false;
}
function askRound(w, from, but) {
  const to = hands(w, but), far = new Array(NODES).fill(UNHEARD), back = new Array(NODES).fill(0), done = new Set(); let own = 0;
  if (but >= 0) { const t = w.thread[but]; for (let i = 1; i < t.length; i++) if (!to[t[i - 1]].includes(t[i])) own += between(w, t[i - 1], t[i]); }
  far[from] = 0; back[from] = from;
  for (;;) { let n = -1; far.forEach((f, i) => { if (!done.has(i) && f < UNHEARD && (n < 0 || f < far[n])) n = i; }); if (n < 0) return { far, back, own }; done.add(n); for (const i of to[n]) { const d = far[n] + between(w, n, i); if (d < far[i]) { far[i] = d; back[i] = n; } } }
}
function decide(w, i, rate, unit = 1 << UNIT) { // unit: what one tube costs. The page lets you change it
  const was = w.thread[i], late = (j, way, r) => { const l = between(w, i, j); return (Math.min(way, 3 * l) - l) * r; }; let top = 0, sum = 0; rate.forEach((x, j) => { sum += x; if (x > rate[top]) top = j; });
  const all = []; for (let x = 0; x < STATIONS; x++) all.push(askRound(w, x, i)); const { far, back, own } = all[i];
  let least = 0, best = -1; rate.forEach((x, j) => { if (j !== i) least += late(j, far[j], x); });
  for (let x = 0; x < STATIONS; x++) { if (x === i) continue; const d = between(w, i, x); let cost = d * unit; rate.forEach((y, j) => { if (j !== i) cost += late(j, Math.min(far[j], d + all[x].far[j]), y); }); if (cost < least) { least = cost; best = x; } }
  if (was.length > 1 && was[0] === i) { const now = askRound(w, i, -1).far; let keep = (own - (own >> 3)) * unit; rate.forEach((x, j) => { if (j !== i) keep += late(j, now[j], x); }); if (own > 0 && keep <= least) return { why: was[was.length - 1] === top ? 'SURE' : 'NEEDS_A_FRIEND', changed: false }; }
  let t = [], why;
  if (best >= 0) { t = [i, best]; why = best === top ? 'SURE' : 'NEEDS_A_FRIEND'; }
  else if (far[top] < 3 * between(w, i, top)) { why = far[top] === between(w, i, top) ? 'NOTHING_LEFT' : 'NEEDS_A_FRIEND'; const way = [top]; for (let p = top; p !== i;) way.push(p = back[p]); if (way.length <= LONG && rate[top] > 0) t = way.reverse(); }
  else why = rate[top] * 3 < sum ? 'NO_WORDS' : 'NOT_WORTH_IT';
  w.thread[i] = t; return { why, changed: t.join() !== was.join() };
}
function Cell() { const m = () => [new Int32Array(STATIONS), new Int32Array(STATIONS)]; return { fast: m(), slow: m(), home: 0, guest: 0, held: 0 }; }
const favourite = c => c.reduce((top, x, j) => x > c[top] ? j : top, 0);
function came(c, from) { c.fast[1][from] += LETTER << FINE - QUICK; c.slow[1][from] += LETTER << FINE + 1 >> PATIENT + 1; }
function wrote(c, to, n = { mind: true, body: false, hold: 4, trust: 5 }) { // true: it has felt a change
  for (const x of c.fast) for (let j = 0; j < STATIONS; j++) x[j] -= x[j] >> QUICK; for (const x of c.slow) for (let j = 0; j < STATIONS; j++) x[j] -= x[j] >> PATIENT;
  if (to < 0) return false; c.fast[0][to] += LETTER << FINE - QUICK; c.slow[0][to] += LETTER << FINE + 1 >> PATIENT + 1;
  const now = favourite(c.fast[0]); if (now === c.home) { c.held = 0; return false; } if (now === c.guest) c.held++; else { c.guest = now; c.held = 1; }
  if (c.held < n.hold || c.fast[0][now] < n.trust << 5 + FINE) return false;
  c.home = now; c.held = 0; if (n.mind) c.slow[0] = c.fast[0].slice(); return true;
}
const rates = (c, quick) => { const m = quick ? c.fast : c.slow; return Array.from(m[0], (x, j) => x + m[1][j] >> FINE); };
function letGo(w, i) { for (const x of w.thread[i].slice()) if (x >= STATIONS) leave(w, x); w.thread[i] = []; }
function Ground(b) { const n = b.z.n + 1; return { b, want: [new Uint8Array(n), new Uint8Array(n)], far: new Int32Array(n), queue: new Int32Array(n) }; }
function pave(d, from, to) {
  const z = d.b.z, { far, queue } = d; far.fill(-1); far[to] = 0; queue[0] = to;
  search: for (let head = 0, tail = 1; head < tail; head++) { const p = queue[head]; for (let w = 0; w < 4; w++) { const q = beside(z, p, w); if (q >= 0 && d.b.dead[q] === 0 && far[q] < 0) { far[q] = far[p] + 1; queue[tail++] = q; if (q === from) break search; } } }
  if (far[from] < 0) return false; let last = -1;
  for (let p = from; p !== to;) { let way = -1, best = -1; for (let w = 0; w < 4; w++) { const q = beside(z, p, w); if (q < 0 || far[q] < 0 || far[q] !== far[p] - 1) continue; const [l, r] = tubeOf(z, p, w), v = 2 * (d.want[l][r] === ALWAYS) + (w === last); if (v > best) { best = v; way = w; } } const [l, r] = tubeOf(z, p, way); d.want[l][r] = ALWAYS; last = way; p = beside(z, p, way); }
  return true;
}
function living(d, p) { if (!d.b.dead[p]) return p; let best = 1 << 30, at = p; for (let q = 0; q < d.b.z.n; q++) if (!d.b.dead[q]) { const a = apart(d.b.z, p, q); if (a < best) { best = a; at = q; } } return at; }
function lay(d, w) { for (const x of d.want) for (let p = 0; p < x.length; p++) if (x[p] === ALWAYS) x[p] = GRACE; hands(w).forEach((h, a) => { for (const b of h) if (b > a) pave(d, living(d, w.at[a]), living(d, w.at[b])); }); }
function tend(d) { for (let w = 0; w < 2; w++) { const x = d.want[w], thick = d.b.thick[w], life = d.b.life[w]; for (let p = 0; p < x.length; p++) { if (x[p] > 0) { life[p] = 2; if (x[p] !== ALWAYS && --x[p] === 0) life[p] = 0; } if (x[p] === 0 && life[p] === 0 && thick[p] >= CLOSED) { thick[p]--; d.b.goo[p]++; } } } }
