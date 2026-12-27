// The gel in JavaScript: the same steps as src/line, book, ways and body (without armour and twins). oracles/page_replay.js compares the two.
const NEVER = 1 << 24;
function Sheet(k) { const side = 1 << k; return { k, side, n: side * side - 1 }; }
function round(z, p) { while (p >= z.n) p -= z.n; while (p < 0) p += z.n; return p; }

// ---- The book ----
function Book(k, full) {
  const z = Sheet(k), b = { z, time: [0, 1, 2], law: [], sits: [], born: [] };
  for (let j = 1; j <= k; j++) { if (j > 1) b.time.push(1 << j); if (j < k && (full || j === 1 || j === k - 1)) b.time.push(3 << (j - 1)); }
  b.rungs = b.time.length;
  for (let r = 0; r < b.rungs; r++) b.sits.push([]);
  for (let m = 0; m < b.rungs; m++) for (let j = 0; j < k; j++) {
    const early = b.time.indexOf(b.time[m] - (1 << j)), late = b.time.indexOf(b.time[m] + (1 << j));
    if (early < 0 || late < 0) continue;
    const c = b.law.length;
    b.law.push({ early, mid: m, late, s: [round(z, 1 << j), round(z, z.side << j)] });
    for (const r of [early, m, late]) b.sits[r].push({ c, mid: r === m });
  }
  for (let r = 2; r < b.rungs; r++) b.law.forEach((c, i) => { if (c.late === r && b.time[c.mid] < b.time[r] && b.time[c.early] < b.time[r]) b.born[r] = i; });
  b.checks = b.law.length;
  b.cells = new Uint32Array(b.rungs * z.n); b.lost = new Uint32Array(z.n);
  b.missing = new Uint8Array(b.checks * z.n); b.wrong = new Uint32Array(b.checks * z.n); b.queue = new Int32Array(b.checks * z.n);
  b.fare = new Int32Array(b.rungs * z.n); b.via = new Int32Array(b.rungs * z.n);
  return b;
}
function six(b, j, p, out) {
  const z = b.z, c = b.law[j], m = c.mid * z.n;
  out[0] = c.early * z.n + p; out[1] = c.late * z.n + p;
  out[2] = m + round(z, p + c.s[0]); out[3] = m + round(z, p - c.s[0]); out[4] = m + round(z, p + c.s[1]); out[5] = m + round(z, p - c.s[1]);
  return out;
}
function checksOf(b, r, p, out) {
  let m = 0; const z = b.z;
  for (const q of b.sits[r]) {
    if (!q.mid) { out[m++] = q.c * z.n + p; continue; }
    const s = b.law[q.c].s;
    out[m++] = q.c * z.n + round(z, p + s[0]); out[m++] = q.c * z.n + round(z, p - s[0]); out[m++] = q.c * z.n + round(z, p + s[1]); out[m++] = q.c * z.n + round(z, p - s[1]);
  }
  return m;
}
function settle(b) {
  const n = b.z.n, done = new Set([0, 1]), e = new Int32Array(6);
  while (done.size < b.rungs) for (let r = 2; r < b.rungs; r++) {
    const j = b.born[r], c = b.law[j];
    if (done.has(r) || !done.has(c.mid) || !done.has(c.early)) continue;
    for (let p = 0; p < n; p++) { six(b, j, p, e); b.cells[e[1]] = b.cells[e[0]] ^ b.cells[e[2]] ^ b.cells[e[3]] ^ b.cells[e[4]] ^ b.cells[e[5]]; }
    done.add(r);
  }
}
const isLost = (b, x) => b.lost[x % b.z.n] >>> (x / b.z.n | 0) & 1;
function look(b) {
  const n = b.z.n, e = new Int32Array(6);
  for (let j = 0; j < b.checks; j++) for (let p = 0; p < n; p++) {
    let m = 0, v = 0; six(b, j, p, e);
    for (let i = 0; i < 6; i++) { m += isLost(b, e[i]); v ^= b.cells[e[i]]; }
    b.missing[j * n + p] = m; b.wrong[j * n + p] = v;
  }
}
function doubt(b, strict, f) {
  const n = b.z.n, all = b.checks * n, at = new Int32Array(64), before = f.doubted;
  let trouble = false;
  for (let i = 0; i < all; i++) if (b.wrong[i] !== 0 && b.missing[i] === 0) { trouble = true; break; }
  if (!trouble && !strict) return false;
  for (let r = 0; r < b.rungs; r++) for (let p = 0; p < n; p++) {
    if (b.lost[p] >>> r & 1) continue;
    const m = checksOf(b, r, p, at); let good = false, bad = false;
    for (let i = 0; i < m; i++) if (b.missing[at[i]] === 0) { if (b.wrong[at[i]] === 0) good = true; else bad = true; }
    if (!good && (bad || strict)) { b.lost[p] |= 1 << r; b.cells[r * n + p] = 0; f.doubted++; }
  }
  return f.doubted > before;
}
function grow(b, f) { // f.order: the cells in the order in which they grew back, f.ends: where each round ends
  const n = b.z.n, at = new Int32Array(64), e = new Int32Array(6); let head = 0, tail = 0;
  for (let c = 0; c < b.checks * n; c++) if (b.missing[c] === 1) b.queue[tail++] = c;
  while (head < tail) {
    for (const end = tail; head < end; head++) {
      const c = b.queue[head]; if (b.missing[c] !== 1) continue;
      six(b, c / n | 0, c % n, e);
      for (let i = 0; i < 6; i++) {
        const x = e[i]; if (!isLost(b, x)) continue;
        const r = x / n | 0, p = x % n, v = b.wrong[c];
        b.lost[p] &= ~(1 << r); b.cells[x] ^= v; f.order.push(x);
        const m = checksOf(b, r, p, at);
        for (let y = 0; y < m; y++) { b.wrong[at[y]] ^= v; if (--b.missing[at[y]] === 1) b.queue[tail++] = at[y]; }
        break;
      }
    }
    f.ends.push(f.order.length);
  }
}
function mend(b) {
  const n = b.z.n;
  for (let p = 0; p < n; p++) for (let r = 0; r < b.rungs; r++) if (b.lost[p] >>> r & 1) b.cells[r * n + p] = 0;
  const cells = b.cells.slice(), lost = b.lost.slice(); let f;
  for (const strict of [false, true]) {
    f = { doubted: 0, order: [], ends: [], strict };
    if (strict) { b.cells.set(cells); b.lost.set(lost); }
    look(b); if (doubt(b, strict, f)) look(b);
    grow(b, f);
    f.whole = b.lost.every(x => x === 0) && b.wrong.every(x => x === 0);
    if (f.whole) break;
  }
  return f;
}
function fares(b) {
  const n = b.z.n, e = new Int32Array(6), F = b.fare;
  for (let x = 0; x < b.rungs * n; x++) F[x] = isLost(b, x) ? NEVER : 1;
  for (let again = true; again;) {
    again = false;
    for (let j = 0; j < b.checks; j++) for (let p = 0; p < n; p++) {
      six(b, j, p, e); let sum = 0; for (let i = 0; i < 6; i++) sum += F[e[i]];
      if (sum === 6 || sum >= 2 * NEVER) continue;
      for (let i = 0; i < 6; i++) if (sum - F[e[i]] < F[e[i]]) { F[e[i]] = sum - F[e[i]]; b.via[e[i]] = j * n + p; again = true; break; }
    }
  }
}
function questions(b, x0, most) { // null: it cannot be told, or it takes too many
  if (b.fare[x0] >= NEVER) return null;
  const n = b.z.n, ask = [x0], e = new Int32Array(6);
  for (;;) {
    let d = -1; ask.forEach((x, i) => { if (b.fare[x] > 1 && (d < 0 || b.fare[x] > b.fare[ask[d]])) d = i; });
    if (d < 0) return ask;
    const x = ask[d]; ask[d] = ask[ask.length - 1]; ask.pop();
    six(b, b.via[x] / n | 0, b.via[x] % n, e);
    for (let i = 0; i < 6; i++) { if (e[i] === x) continue; const o = ask.indexOf(e[i]); if (o >= 0) { ask[o] = ask[ask.length - 1]; ask.pop(); continue; } if (ask.length === most) return null; ask.push(e[i]); }
  }
}

// ---- The ways ----
const FREE = 0, LEFT_HAND = 1, RIGHT_HAND = 2, CLOSED = 13, FEED = 3;
function beside(z, p, way) {
  const x = p & (z.side - 1);
  if (way === 0) return x < z.side - 1 ? p + 1 : -1;
  if (way === 1) return p < z.side * (z.side - 1) ? p + z.side : -1;
  if (way === 2) return x > 0 ? p - 1 : -1;
  return p >= z.side ? p - z.side : -1;
}
const apart = (z, p, q) => Math.abs((p & (z.side - 1)) - (q & (z.side - 1))) + Math.abs((p >> z.k) - (q >> z.k));
function isOpen(z, dead, p, way) { const q = beside(z, p, way); return q >= 0 && dead[q] === 0; }
function nearer(z, p, to) { const x = (to & (z.side - 1)) - (p & (z.side - 1)), y = (to >> z.k) - (p >> z.k); return [x === 0 ? -1 : x > 0 ? 0 : 2, y === 0 ? -1 : y > 0 ? 1 : 3]; }
function along(z, dead, w) {
  const side = w.mode === LEFT_HAND ? -1 : 1;
  for (let r = 0; r < 4; r++) { const turn = side * (1 - r), way = w.head + turn & 3; if (isOpen(z, dead, w.at, way)) { w.turns += turn; return way; } }
  return -1;
}
function think(z, dead, w, likes) { // [what, way]
  if (w.at === w.to) return ['ARRIVED', 0];
  if (w.mode !== FREE && apart(z, w.at, w.to) < w.best) w.mode = FREE;
  if (w.mode === FREE) {
    const can = nearer(z, w.at, w.to).map(c => c >= 0 && isOpen(z, dead, w.at, c) ? c : -1);
    if (can[0] < 0 && can[1] < 0) return ['WALL', 0];
    if (can[0] < 0) return ['STEP', can[1]];
    if (can[1] < 0) return ['STEP', can[0]];
    const a = likes >> can[0] & 1, c = likes >> can[1] & 1;
    if (a !== c) return ['STEP', a > c ? can[0] : can[1]];
    return ['STEP', w.head === can[1] ? can[1] : can[0]];
  }
  const way = along(z, dead, w);
  return way < 0 || w.at === w.met && way === w.first ? ['NO_WAY', 0] : ['STEP', way];
}
function takeHand(z, dead, w, left) {
  const m = nearer(z, w.at, w.to), wall = m[0] >= 0 ? m[0] : m[1];
  w.mode = left ? LEFT_HAND : RIGHT_HAND; w.best = apart(z, w.at, w.to); w.met = w.at; w.head = (left ? wall + 1 : wall - 1) & 3;
  const way = along(z, dead, w); w.turns = 0;
  if (way < 0) return ['NO_WAY', 0];
  w.first = way; return ['STEP', way];
}

// ---- The body ----
const GOOD = { wade: 3, lanes: 6, life: 64, hunger: 24, call: 32, tubes: true, slip: false };
function Body(k, h, crumbs, slots) {
  const z = Sheet(k), n = z.n + 1, b = { z, h: { ...GOOD, ...h }, dead: new Uint8Array(n), goo: new Int32Array(n).fill(crumbs), thick: [new Int16Array(n), new Int16Array(n)], life: [new Int16Array(n), new Int16Array(n)],
    hungry: new Uint8Array(n), old: new Uint8Array(n), used: new Uint8Array(4 * n), letters: new Array(slots).fill(null), reports: [], now: 0, weather: 0, scent: [] };
  b.dead[z.n] = 1; b.goo[z.n] = 0;
  for (let i = 0; i < 16; i++) b.scent.push({ goal: -1, heat: 0, since: 0, call: 0, far: new Uint16Array(n), num: new Uint8Array(n), way: new Uint8Array(n), front: new Int32Array(n), tubeAt: 0, gooAt: 0, end: 0 });
  return b;
}
function matter(b) { let m = 0; for (let p = 0; p <= b.z.n; p++) m += b.goo[p] + b.thick[0][p] + b.thick[1][p]; return m; }
function send(b, from, to, name, load) {
  if (b.dead[from]) return false;
  const i = b.letters.indexOf(null); if (i < 0) return false;
  b.letters[i] = { at: from, to, from, mode: 0, head: 0, best: 0, met: 0, first: 0, turns: 0, name, load, weather: 0, rest: 0, steps: 0, trail: 0, heard: 0 };
  return true;
}
const tubeOf = (z, p, way) => way === 0 ? [0, p] : way === 1 ? [1, p] : way === 2 ? [0, p - 1] : [1, p - z.side];
function closedTube(b, p, way) { const [w, q] = tubeOf(b.z, p, way); return b.thick[w][q] >= CLOSED; }
function warm(b, goal) {
  let cold = b.scent[0];
  for (const s of b.scent) { if (s.goal === goal) { s.heat = Math.min(s.heat + 256, 4096); return; } if (s.heat < cold.heat) cold = s; }
  if (cold.heat > 0 || b.h.call === 0) return;
  cold.goal = goal; cold.heat = 256; cold.since = -1; cold.end = 0; cold.far.fill(0); cold.num.fill(0); cold.way.fill(4);
}
function callOut(b) {
  const z = b.z;
  for (const s of b.scent) {
    if (s.goal < 0) continue;
    if (s.heat > 0) s.heat--;
    if (b.dead[s.goal]) continue;
    if (s.since < 0 || s.gooAt === s.end && b.now - s.since >= b.h.call && s.heat > 0) {
      s.since = b.now; s.tubeAt = 0; s.gooAt = 0; s.call = s.call + 1 & 255; s.far[s.goal] = 0; s.num[s.goal] = s.call; s.way[s.goal] = 0; s.front[0] = s.goal; s.end = 1; continue;
    }
    const pass = (p, tubes) => { for (let w = 0; w < 4; w++) {
      const q = beside(z, p, w);
      if (q < 0 || b.dead[q] || s.num[q] === s.call && s.way[q] < 4 || tubes && !closedTube(b, p, w)) continue;
      s.far[q] = Math.min(b.now - s.since, 65535); s.num[q] = s.call; s.way[q] = w + 2 & 3; s.front[s.end++] = q;
    } };
    const end = s.end;
    for (; s.tubeAt < end; s.tubeAt++) if (!b.dead[s.front[s.tubeAt]]) pass(s.front[s.tubeAt], b.h.wade > 1);
    for (; s.gooAt < end && b.now - s.since - s.far[s.front[s.gooAt]] >= b.h.wade; s.gooAt++) if (!b.dead[s.front[s.gooAt]]) pass(s.front[s.gooAt], false);
  }
}
function sniff(b, l) {
  for (const s of b.scent) {
    if (s.goal !== l.to) continue;
    const far = s.far[l.at], call = s.num[l.at], way = s.way[l.at];
    if (way > 3 || call === l.heard && far >= l.trail || !isOpen(b.z, b.dead, l.at, way)) return -1;
    if (call !== l.heard && (call - l.heard & 255) > 127 && l.trail !== 0) return -1;
    l.trailNow = [far, call]; return way;
  }
  return -1;
}
function stepTo(b, l, way) {
  const lane = 4 * l.at + way;
  if (b.used[lane] >= b.h.lanes) return false;
  b.used[lane]++;
  const [w, q] = tubeOf(b.z, l.at, way);
  b.life[w][q] = b.h.life; l.rest = b.thick[w][q] >= CLOSED ? 0 : b.h.wade - 1;
  l.at = beside(b.z, l.at, way); l.head = way; l.steps = l.steps + 1 & 65535;
  return true;
}
function letters(b) {
  const z = b.z; b.used.fill(0);
  for (let i = 0; i < b.letters.length; i++) {
    let l = b.letters[i]; if (!l) continue;
    if (b.dead[l.at]) { b.reports.push({ news: 'FELL_IN', letter: l }); b.letters[i] = null; continue; }
    if (l.rest > 0) { l.rest--; continue; }
    if (l.mode !== FREE && l.weather !== b.weather) l.mode = FREE;
    let likes = 0;
    if (b.h.tubes) for (let w = 0; w < 4; w++) if (beside(z, l.at, w) >= 0 && closedTube(b, l.at, w)) likes |= 1 << w;
    const before = { ...l }, s = sniff(b, l);
    if (s >= 0 && l.at !== l.to) { [l.trail, l.heard] = l.trailNow; l.mode = FREE; const was = { ...before }; if (!stepTo(b, l, s)) b.letters[i] = was; continue; }
    let [what, way] = think(z, b.dead, l, likes);
    if (what === 'WALL') { l.weather = b.weather; [what, way] = takeHand(z, b.dead, l, false); }
    if (what === 'ARRIVED') { warm(b, l.at); b.reports.push({ news: 'ARRIVED', letter: l }); b.letters[i] = null; }
    else if (what === 'NO_WAY') { b.reports.push({ news: 'NO_WAY', shutIn: l.turns === (l.mode === LEFT_HAND ? -4 : 4), letter: l }); b.letters[i] = null; }
    else if (!stepTo(b, l, way)) { if (before.mode === FREE && l.mode !== FREE) l.mode = FREE; else { before.weather = l.weather; b.letters[i] = before; } }
  }
}
function tear(b, middle, radius) {
  const z = b.z, x = middle & (z.side - 1), y = middle >> z.k;
  const near = (p, r) => { const dx = (p & (z.side - 1)) - x, dy = (p >> z.k) - y; return dx * dx + dy * dy <= r * r; };
  for (let p = 0; p < z.n; p++) if (near(p, radius)) b.dead[p]++;
  let pushed = 0;
  for (let p = 0; p < z.n; p++) {
    if (b.dead[p]) { pushed += b.goo[p]; b.goo[p] = 0; }
    for (let w = 0; w < 2; w++) {
      const q = beside(z, p, w), t = b.thick[w][p];
      if (q < 0 || t === 0 || !b.dead[p] && !b.dead[q]) continue;
      if (!b.dead[p]) b.goo[p] += t; else if (!b.dead[q]) b.goo[q] += t; else pushed += t;
      b.thick[w][p] = 0; b.life[w][p] = 0;
    }
  }
  for (let wide = radius + 1; pushed > 0 && wide < 3 * z.side; wide++) for (let again = true; again && pushed > 0;) { again = false; for (let p = 0; p < z.n; p++) if (pushed > 0 && !b.dead[p] && near(p, wide)) { b.goo[p]++; pushed--; again = true; } }
  b.weather = b.weather + 1 & 65535;
}
function close(b, middle, radius) {
  const z = b.z, x = middle & (z.side - 1), y = middle >> z.k;
  for (let p = 0; p < z.n; p++) { const dx = (p & (z.side - 1)) - x, dy = (p >> z.k) - y; if (dx * dx + dy * dy <= radius * radius) b.dead[p]--; }
  b.weather = b.weather + 1 & 65535;
}
function crumbs(b) {
  const z = b.z, n = z.n;
  [b.hungry, b.old] = [b.old, b.hungry]; const H = b.hungry, O = b.old;
  for (let p = 0; p < n; p++) { let h = 1; for (let w = 0; w < 4; w++) { const q = beside(z, p, w); if (q >= 0 && O[q] > h) h = O[q]; } H[p] = h - 1; }
  for (let w = 0; w < 2; w++) for (let p = 0; p < n; p++) {
    const T = b.thick[w], L = b.life[w]; if (T[p] === 0 && L[p] === 0) continue;
    const q = w === 0 ? p + 1 : p + z.side;
    if (L[p] > 0) {
      L[p]--; if (T[p] >= CLOSED || b.dead[p] || b.dead[q]) continue;
      for (const e of [p, q]) { const m = Math.min(CLOSED - T[p], FEED, b.goo[e]); b.goo[e] -= m; T[p] += m; }
      if (T[p] < CLOSED) for (const e of [p, q]) if (b.goo[e] < FEED) H[e] = b.h.hunger;
    } else if (T[p] < CLOSED || Math.max(H[p], H[q]) > 0) { const m = Math.min(T[p], FEED); T[p] -= m; b.goo[p] += m >> 1; b.goo[q] += m - (m >> 1); }
  }
  const w = b.now & 1, second = b.now >> 1 & 1;
  for (let p = 0; p < n; p++) {
    if (((w === 0 ? p & (z.side - 1) : p >> z.k) & 1) !== second) continue;
    const q = beside(z, p, w); if (q < 0 || b.dead[p] || b.dead[q]) continue;
    const all = b.goo[p] + b.goo[q];
    b.goo[p] = H[q] > H[p] ? 0 : H[p] > H[q] ? all : all + (b.now >> 2 & 1) >> 1; b.goo[q] = all - b.goo[p];
  }
}
function live(b) { b.reports = []; callOut(b); letters(b); if (b.h.tubes) crumbs(b); b.now++; }
