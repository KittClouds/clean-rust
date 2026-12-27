// node page_replay.js said.txt : the page's engine lives the same lives as the library and has to say the same words.
const fs = require('fs'), path = require('path'), read = p => fs.readFileSync(path.join(__dirname, p), 'utf8');
const src = read('../../bc-goldentimegel-a00/oracles/engine.js') + read('homes.js') + `
const mix = (a, b, c) => { let v = Math.imul(a, 2654435761) + Math.imul(b, 40503) + Math.imul(c, 7919) >>> 0; v ^= v >>> 15; v = Math.imul(v, 2246822519); v ^= v >>> 13; v = Math.imul(v, 3266489917); return (v ^ v >>> 16) >>> 0; };
const out = [], say = (...a) => out.push(a.join(' ')), N = 4096;
const tell = w => [...w.at].flatMap((a, i) => a >= 0 ? [i + ':' + a] : []).concat(w.thread.flatMap(t => ['/', ...t]));
for (let k = 0; k < 300; k++) {
  const z = Sheet(6), at = []; for (let j = 0; at.length < 8; j++) { const q = mix(j, k, 21) & 4095; if (q < z.n && !at.includes(q)) at.push(q); }
  const w = Web(z, at); w.thread = w.thread.map((_, i) => mix(i, k, 22) % 5 > 0 ? [i, i + 1 + mix(i, k, 23) % 7 & 7] : []); say('town', k, ...tell(w));
  let turns = 0; while (turn(w)) turns++; say('rest', k, turns, ...tell(w));
  const i = k & 7, rate = at.map((_, j) => j === i ? 0 : mix(j, k, 24) % (mix(j, k, 25) % 3 === 0 ? 400 : k % 3 > 0 ? 40 : 6)), { why, changed } = decide(w, i, rate); say('asked', k, i, why, +changed, ...rate, ...tell(w));
}
for (let life = 0; life < 8; life++) {
  const b = Body(6, { life: 1 }, 4, 256), st = []; for (let j = 0; st.length < 8; j++) { const q = mix(j, life, 3) & 4095; if (q < b.z.n && st.every(x => apart(b.z, x, q) >= 8)) st.push(q); }
  const w = Web(b.z, st), d = Ground(b), cell = st.map(Cell), all = (life & 3) === 3, birth = []; let home = 0, took = 0, busy = false, stale = false;
  for (let tick = 0; tick < 3000; tick++) {
    if (tick === 1500 && life & 1) { for (let p = 0; p < b.z.n; p++) { const x = (p & 63) - 32, y = (p >> 6) - 30; if (x * x + y * y <= 60) b.dead[p] = 1; } stale = true; }
    if ((tick & 3) === 0) {
      const i = tick >> 2 & 7, turn_ = tick >> 5; let to = i + 1 + mix(i, life, 5 + (turn_ / 25 | 0)) % 7 & 7;
      if (mix(turn_, i, life) % 100 < life * 14) to = i + 1 + mix(turn_, i, 9) % 7 & 7;
      if (life === 6 && turn_ % 9 !== i) to = -1;
      if (to >= 0) { const name = (tick >> 2) + 1; birth[name] = tick; send(b, st[i], st[to], name, name); }
      const young = wrote(cell[i], to); if (young && all) { letGo(w, i); busy = stale = true; }
      const { why, changed } = decide(w, i, rates(cell[i])); if (changed) busy = stale = true;
      if (changed || young) say('mind', life, tick, i, why, +young, roadLength(w));
    }
    if ((tick & 7) === 7) {
      for (let k = 0; busy && k < 4; k++) { busy = turn(w); stale = stale || busy; }
      if (stale && !busy) { lay(d, w); stale = false; let s = 0; for (const x of w.at) s = s * 257 + x + 1 & 0xFFFFFF; say('web', life, tick, s, roadLength(w)); }
    }
    live(b); tend(d);
    for (const x of b.reports) if (x.news === 'ARRIVED') { home++; took += b.now - birth[x.letter.name]; came(cell[st.indexOf(x.letter.to)], st.indexOf(x.letter.from)); }
  }
  let sum = 2166136261; for (let p = 0; p < N; p++) for (const v of [b.goo[p], b.thick[0][p], b.thick[1][p]]) sum = Math.imul(sum ^ v, 16777619);
  say('end', life, home, took, sum >>> 0, matter(b));
}
let different = 0; const n = Math.max(out.length, said.length); for (let i = 0; i < n; i++) if (out[i] !== said[i]) { if (different++ < 6) console.log('library:', said[i], '| page:', out[i]); }
console.log('page_replay: ' + n + ' lines, ' + different + ' different'); process.exitCode = different ? 1 : 0;
`;
new Function('said', 'console', 'process', src)(fs.readFileSync(process.argv[2], 'utf8').trim().split(/\r?\n/), console, process);
