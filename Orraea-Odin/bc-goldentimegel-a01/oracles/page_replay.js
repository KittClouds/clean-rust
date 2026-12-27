// node page_replay.js said.txt : the page's engine does everything that the library said. It has no cure by voting, so where the library is whole and the page is not, that is counted apart.
const fs = require('fs'), path = require('path'), here = __dirname;
const src = fs.readFileSync(path.join(here, '../../bc-goldentimegel-a00/oracles/engine.js'), 'utf8') + fs.readFileSync(path.join(here, 'nest.js'), 'utf8') + `
const mix = (a, b, c) => { let v = Math.imul(a, 2654435761) + Math.imul(b, 40503) + Math.imul(c, 7919) >>> 0; v ^= v >>> 15; v = Math.imul(v, 2246822519); v ^= v >>> 13; v = Math.imul(v, 3266489917); return (v ^ v >>> 16) >>> 0; };
const sum = t => { let h = 2166136261; for (const c of t.cells) h = Math.imul(h ^ c, 16777619); return h >>> 0; };
let t, keep, rooms, far, last = '', different = 0, page = 0, lines = 0;
const same = (a, b, l) => { if (a.join(' ') !== b.join(' ')) { different++; console.log('DIFFERENT', l, '| page:', a.join(' ')); } };
for (const l of said) {
  const [what, ...v] = l.split(' ').map((x, i) => i ? +x : x); lines++;
  if (what === 'nest') { t = Nest(v.slice(1, 4).filter(x => x)); for (let r = 0; r < 2; r++) for (let p = 0; p < t.total; p++) if (t.is[p]) t.cells[r * t.total + p] = mix(p, r, v[0]); settleNest(t); same([t.rungs, sum(t)], v.slice(4), l); rooms = Rooms(t); far = new Int32Array(t.total); }
  if (what === 'written') { let n = 0; for (let i = 0; i < 60; i++) { const p = mix(i, 1, 11) & t.total - 1; if (t.is[p]) n += writeCell(t, p, i & 1, mix(i, 2, 12)); } same([n, sum(t)], v.slice(1), l); keep = t.cells.slice(); }
  if (what === 'heal') {
    const [, kind, much, whole, right, left] = v; t.cells.set(keep); t.lost.fill(0);
    for (let p = 0; p < t.total; p++) if (t.is[p]) for (let r = 0; r < t.rungs; r++) {
      const one = mix(p, r, 100 + kind * 10) % 1000 < much, gel = mix(p >> t.shift[1], 77, 100 + kind) % 1000 < much, c = r * t.total + p;
      if (kind === 0 && one || kind === 1 && gel) { t.lost[p] |= 1 << r; t.cells[c] = 0; } if (kind === 2 && one) t.cells[c] ^= (mix(p, r, 9) | 1); if (kind === 3 && gel) t.cells[c] = mix(p, r, 10);
    }
    const f = mendNest(t), ok = t.cells.every((c, i) => c === keep[i]);
    if (whole && !f.whole) page++; else if (f.whole && !whole) same(['whole'], ['not whole'], l); else if (kind < 2) same([+f.whole, +ok, f.left], [whole, right, left], l); else if (f.whole && !ok) same([1, 0], [whole, right], l);
    t.cells.set(keep); t.lost.fill(0);
  }
  if (what === 'way') {
    const [, percent, from, goal, there, steps, heard] = v, key = percent + ' ' + goal; let h;
    if (key !== last) { for (let p = 0; p < t.total; p++) rooms.dead[p] = !t.is[p] || mix(p, percent, 21) % 100 < percent ? 1 : 0; for (const s of t.starts[0]) lookRound(rooms, s); last = key; far.heard = callRooms(rooms, goal, far); }
    let at = from, n = 0, p; for (;;) { p = plan(rooms, far, at, goal); if (p[0] !== 'STEP') break; n += p[1].length; at = p[1][p[1].length - 1]; }
    same([+(p[0] === 'ARRIVED'), n, far.heard], [there, steps, heard], l);
  }
}
console.log('page_replay: ' + lines + ' lines, ' + page + ' healed by a cure the page does not have, ' + different + ' different'); process.exitCode = different ? 1 : 0;
`;
new Function('require', 'said', 'console', 'process', src)(require, fs.readFileSync(process.argv[2], 'utf8').trim().split(/\r?\n/), console, process);
