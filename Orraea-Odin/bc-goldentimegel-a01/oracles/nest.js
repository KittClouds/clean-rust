// Gels inside gels in JavaScript: the same steps as src/nest.odin and src/maps.odin, on top of base camp's engine.js. oracles/page_replay.js compares the two.
// The page does not have the cures by voting, so it may leave alone what the library heals.
function Nest(ks) {
  const t = { ks, layers: ks.length, total: 1 << 2 * ks.reduce((a, b) => a + b, 0), side: 1 << ks.reduce((a, b) => a + b, 0), book: [], shift: [], first: [], rungs: 2 };
  let at = 0;
  for (const k of ks) { const b = Book(k, true); t.book.push(b); t.shift.push(at); t.first.push(t.rungs); at += 2 * k; t.rungs += b.rungs - 2; }
  t.cells = new Uint32Array(t.rungs * t.total); t.lost = new Uint32Array(t.total);
  t.doubt = new Uint8Array(t.total); t.sure = new Uint8Array(t.total); t.tried = new Map();
  t.is = new Uint8Array(t.total); for (let p = 0; p < t.total; p++) t.is[p] = ks.every((k, i) => (p >> t.shift[i] & t.book[i].z.n) !== t.book[i].z.n) ? 1 : 0;
  t.starts = ks.map((k, i) => { const s = []; for (let p = 0; p < t.total; p++) if (t.is[p] && (p >> t.shift[i] & t.book[i].z.n) === 0) s.push(p); return s; });
  t.echo = ks.map((k, i) => [0, 1].map(from => { const b = t.book[i]; b.cells.fill(0); b.cells[from * b.z.n] = 1; settle(b); const e = []; for (let x = 2 * b.z.n; x < b.cells.length; x++) if (b.cells[x]) e.push([x / b.z.n | 0, x % b.z.n]); return e; }));
  return t;
}
const rowOf = (t, i, r) => r < 2 ? r : t.first[i] + r - 2;
function fetchFibre(t, i, p) { const b = t.book[i], n = b.z.n, s = t.shift[i]; for (let r = 0; r < b.rungs; r++) { const at = rowOf(t, i, r) * t.total + p; for (let x = 0; x < n; x++) b.cells[r * n + x] = t.cells[at + (x << s)]; } return b; }
function settleNest(t) {
  for (let i = 0; i < t.layers; i++) for (const p of t.starts[i]) {
    const b = fetchFibre(t, i, p), n = b.z.n; settle(b);
    for (let r = 2; r < b.rungs; r++) { const at = rowOf(t, i, r) * t.total + p; for (let x = 0; x < n; x++) t.cells[at + (x << t.shift[i])] = b.cells[r * n + x]; }
  }
}
function writeCell(t, p, moment, change) { // tells how many cells were touched
  t.cells[moment * t.total + p] ^= change; let touched = 1;
  for (let i = 0; i < t.layers; i++) {
    const n = t.book[i].z.n, s = t.shift[i], x = p >> s & n, start = p - (x << s);
    for (const [r, y] of t.echo[i][moment]) t.cells[rowOf(t, i, r) * t.total + start + ((x + y >= n ? x + y - n : x + y) << s)] ^= change;
    touched += t.echo[i][moment].length;
  }
  return touched;
}
function soundFibre(b) { const e = new Int32Array(6), n = b.z.n, c = b.cells; for (let j = 0; j < b.checks; j++) for (let p = 0; p < n; p++) { six(b, j, p, e); if (c[e[0]] ^ c[e[1]] ^ c[e[2]] ^ c[e[3]] ^ c[e[4]] ^ c[e[5]]) return false; } return true; }
function brokenNest(t) { let n = 0; for (let i = 0; i < t.layers; i++) for (const p of t.starts[i]) if (!soundFibre(fetchFibre(t, i, p))) n++; return n; }
// tell(layer, first place of the fibre, places in the order in which they came back) for every fibre that changed
function mendNest(t, tell = () => {}) {
  t.doubt.fill(0); t.sure.fill(0); t.tried.clear();
  const f = { whole: false, rounds: 0, alone: 0, helped: 0, left: 0, doubted: 0 }; let trust = false;
  for (;;) {
    let moved = false;
    for (let i = 0; i < t.layers; i++) for (const p of t.starts[i]) if (mendFibre(t, i, p, trust, f, tell)) moved = true;
    f.rounds++; f.left = f.doubted = 0;
    for (let p = 0; p < t.total; p++) { for (let l = t.lost[p]; l; l &= l - 1) f.left++; if (t.doubt[p]) f.doubted++; }
    if (!f.left && !f.doubted) { f.whole = !moved || brokenNest(t) === 0; if (f.whole || !moved) return f; }
    if (!moved) { if (trust) return f; trust = true; } else trust = false;
    if (f.rounds === 40) return f;
  }
}
function mendFibre(t, i, p, trust, f, tell) {
  const b = t.book[i], n = b.z.n, s = t.shift[i], all = (1 << b.rungs) - 1, bit = 1 << i;
  let some = false, none = true, vouched = true;
  for (let x = 0; x < n; x++) {
    const q = p + (x << s), l = t.lost[q]; let m = (l & 3 | l >>> t.first[i] << 2) & all, others = false;
    for (let j = 0; j < t.layers; j++) if (j !== i) { const o = q - ((q >> t.shift[j] & t.book[j].z.n) << t.shift[j]); if (!trust && t.doubt[o] >> j & 1) m |= 3; if (t.sure[o] >> j & 1) others = true; }
    if (!others || m & 3) vouched = false;
    b.lost[x] = m; if (m) some = true; if (m !== all) none = false;
  }
  if (none) return false;
  fetchFibre(t, i, p);
  if (!some && soundFibre(b)) { const was = t.doubt[p] & bit; t.doubt[p] &= ~bit; t.sure[p] |= bit; return was !== 0; }
  let look = vouched ? 7 : 3; for (let r = 0; r < b.rungs; r++) for (let x = 0; x < n; x++) { look = Math.imul(look ^ (b.lost[x] >>> r & 1 ? 0 : b.cells[r * n + x] + 1), 0x5bd1e995); look ^= look >>> 15; }
  const key = p * 4 + i; if (t.tried.get(key) === look) return false;
  let whole = vouched && follows(b, false), order = null;
  if (!whole) {
    const lost = b.lost.slice(), m = mend(b); whole = m.whole; order = m.order;
    if (!whole && vouched) { fetchFibre(t, i, p); whole = follows(b, true); }
    if (!whole) {
      t.tried.set(key, look); t.sure[p] &= ~bit;
      fetchFibre(t, i, p); b.lost.set(lost); for (let r = 0; r < b.rungs; r++) for (let x = 0; x < n; x++) if (lost[x] >>> r & 1) b.cells[r * n + x] = 0;
      globalLook(b); let wrong = false; for (let c = 0; !wrong && c < b.checks * n; c++) if (b.wrong[c] && b.missing[c] === 0) wrong = true;
      if (!wrong) { const g = { order: [], ends: [] }; grow(b, g); order = g.order; for (let c = 0; !wrong && c < b.checks * n; c++) if (b.wrong[c] && b.missing[c] === 0) wrong = true; }
      if (wrong) { const was = t.doubt[p] & bit; t.doubt[p] |= bit; return was === 0; }
    }
  }
  let moved = false;
  if (t.doubt[p] & bit) { moved = true; t.doubt[p] &= ~bit; }
  if (whole) { t.sure[p] |= bit; if (i === 0 && f.rounds === 0) f.alone++; else f.helped++; }
  for (let r = 0; r < b.rungs; r++) {
    const row = rowOf(t, i, r);
    for (let x = 0; x < n; x++) {
      const q = p + (x << s), c = row * t.total + q;
      if (b.lost[x] >>> r & 1) continue;
      const gone = t.lost[q] >>> row & 1;
      if (gone || t.cells[c] !== b.cells[r * n + x]) {
        if (!gone && r < 2) for (let j = 0; j < t.layers; j++) if (j !== i) t.sure[q - ((q >> t.shift[j] & t.book[j].z.n) << t.shift[j])] &= ~(1 << j);
        t.cells[c] = b.cells[r * n + x]; t.lost[q] &= ~(1 << row); moved = true;
      }
    }
  }
  if (moved) tell(i, p, order);
  return moved;
}
const globalLook = b => look(b); // inside mendFibre `look` is something else
function follows(b, anyway) {
  const n = b.z.n, was = b.cells.slice(); let there = 0, agree = 0;
  settle(b);
  for (let r = 2; r < b.rungs; r++) for (let x = 0; x < n; x++) if (!(b.lost[x] >>> r & 1)) { there++; if (b.cells[r * n + x] === was[r * n + x]) agree++; }
  if (2 * agree < there && !anyway) { b.cells.set(was); return false; }
  b.lost.fill(0); return true;
}

// ---- Two maps ----
const UNHEARD = 1 << 30;
function besideNest(t, p, way) {
  let q = p;
  for (let i = 0; i < t.layers; i++) {
    const z = t.book[i].z, c = p >> t.shift[i] & z.n, d = beside(z, c, way);
    if (d >= 0) return q + (d - c << t.shift[i]);
    const e = way === 0 ? c - (z.side - 1) : way === 2 ? c + (z.side - 1) : way === 1 ? c & z.side - 1 : c | z.side - 1 << z.k;
    q += e - c << t.shift[i];
  }
  return -1;
}
function xy(t, p) { let x = 0, y = 0; for (let i = t.layers - 1; i >= 0; i--) { const z = t.book[i].z, c = p >> t.shift[i] & z.n; x = x << z.k | c & z.side - 1; y = y << z.k | c >> z.k; } return [x, y]; }
function spot(t, x, y) { let p = 0; for (let i = 0; i < t.layers; i++) { const z = t.book[i].z; p |= ((y & z.side - 1) << z.k | x & z.side - 1) << t.shift[i]; x >>= z.k; y >>= z.k; } return p; }
function Rooms(t) { const m = { t, small: t.book[0].z.n + 1, dead: new Uint8Array(t.total), room: new Int32Array(t.total).fill(-1), queue: new Int32Array(t.total), from: new Int32Array(t.book[0].z.n + 1) }; for (let p = 0; p < t.total; p++) if (!t.is[p]) m.dead[p] = 1; return m; }
function lookRound(m, gel) {
  const z = m.t.book[0].z, Q = m.queue;
  for (let p = gel; p < gel + m.small; p++) m.room[p] = -1;
  for (let first = gel; first < gel + m.small; first++) {
    if (m.dead[first] || m.room[first] >= 0) continue;
    m.room[first] = first; Q[0] = first; let tail = 1;
    for (let head = 0; head < tail; head++) for (let w = 0; w < 4; w++) { const d = beside(z, Q[head] - gel, w); if (d >= 0 && !m.dead[gel + d] && m.room[gel + d] < 0) { m.room[gel + d] = first; Q[tail++] = gel + d; } }
  }
}
function callRooms(m, goal, far) {
  far.fill(UNHEARD); if (m.dead[goal]) return 0;
  const z = m.t.book[0].z, Q = m.queue; far[m.room[goal]] = 0; Q[0] = m.room[goal]; let tail = 1;
  for (let head = 0; head < tail; head++) {
    const r = Q[head], gel = r & ~(m.small - 1);
    for (let w = 0; w < 4; w++) for (let i = 0; i < z.side; i++) {
      const p = gel + (w === 0 ? i << z.k | z.side - 1 : w === 2 ? i << z.k : w === 1 ? z.side - 1 << z.k | i : i);
      if (m.room[p] !== r) continue;
      const q = besideNest(m.t, p, w); if (q < 0 || m.dead[q] || far[m.room[q]] !== UNHEARD) continue;
      far[m.room[q]] = far[r] + 1; Q[tail++] = m.room[q];
    }
  }
  return tail;
}
function plan(m, far, from, goal) { // [what, places]
  if (from === goal) return ['ARRIVED', []];
  if (m.dead[from] || far[m.room[from]] === UNHEARD) return ['NO_WAY', []];
  const t = m.t, z = t.book[0].z, gel = from & ~(m.small - 1), here = far[m.room[from]], F = m.from.fill(-1), Q = m.queue, [gx, gy] = xy(t, goal);
  F[from - gel] = from - gel; Q[0] = from - gel; let best = UNHEARD, last = -1, door = -1, level = 0, end = 1, tail = 1;
  search: for (let head = 0; head < tail; head++) {
    if (head === end) { level++; end = tail; }
    const c = Q[head]; if (here === 0 && gel + c === goal) { last = c; break search; }
    for (let w = 0; w < 4; w++) {
      const d = beside(z, c, w);
      if (d >= 0) { if (!m.dead[gel + d] && F[d] < 0) { F[d] = c; Q[tail++] = d; } continue; }
      if (here === 0) continue;
      const q = besideNest(t, gel + c, w); if (q < 0 || m.dead[q] || far[m.room[q]] >= here) continue;
      const [x, y] = xy(t, q), price = level + 1 + Math.abs(x - gx) + Math.abs(y - gy); if (price < best) { best = price; last = c; door = q; }
    }
  }
  const path = []; for (let c = last; c !== from - gel; c = F[c]) path.push(gel + c); path.reverse(); if (door >= 0) path.push(door);
  return ['STEP', path];
}
