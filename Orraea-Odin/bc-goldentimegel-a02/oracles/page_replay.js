// node page_replay.js said.txt : the page's engine lives the same lives as the library and has to say the same words, tick by tick.
const fs = require('fs'), path = require('path'), read = p => fs.readFileSync(path.join(__dirname, p), 'utf8');
const src = read('../../bc-goldentimegel-a00/oracles/engine.js') + read('../../bc-goldentimegel-a01/oracles/nest.js') + read('dream.js') + `
const mix = (a, b, c) => { let v = Math.imul(a, 2654435761) + Math.imul(b, 40503) + Math.imul(c, 7919) >>> 0; v ^= v >>> 15; v = Math.imul(v, 2246822519); v ^= v >>> 13; v = Math.imul(v, 3266489917); return (v ^ v >>> 16) >>> 0; };
const out = [], say = (...a) => out.push(a.join(' '));
for (let x = 0; x < 256; x++) { const [v, sure] = homeWord(x); say('home', x, v, +sure, tellHome(x, 5), tellHome(x, v)); }
for (let life = 0; life < 4; life++) {
  const t = Nest([3, 3]), b = Body(6, {}, 4, 256), d = Dreamer(t, b);
  for (let p = 0; p < 4096; p++) { if (!t.is[p]) { b.dead[d.flat[p]] = 1; b.goo[d.flat[p]] = 0; continue; } t.cells[p] = mix(p, life, 1) & ~3; t.cells[4096 + p] = mix(p, life, 2); }
  settleNest(t); note(d);
  const st = []; for (let j = 0; st.length < 6; j++) { const q = mix(j, life, 3) & 4095; if (!b.dead[q] && !st.includes(q)) st.push(q); }
  const who = new Uint8Array(64), dice = { s: BigInt(life + 77) }, birth = []; let old = null, now = null, home = 0;
  for (let tick = 0; tick < 3584; tick++) {
    const night = tick / 512 | 0, phase = tick % 512;
    if (night > 1 && phase === 0) { const n = fallAsleep(d, (life & 1) === 1, life < 2 ? 10 : 28, dice, who); let lo = 0, hi = 0, s = 0; for (let i = 0; i < 64; i++) if (who[i]) { if (i < 32) lo |= 1 << i; else hi |= 1 << i - 32; } for (const x of d.homes) s = s * 257 + x & 0xFFFFFF; say('sleep', life, night, n, lo >>> 0, hi >>> 0, s); forget(d, who); }
    if (phase === 384) now = { bound: 0, ticks: 0, least: 0 };
    if (phase === 511) { if (night > 1) { const whole = recall(d), good = better(now, old); if (good) { note(d); old = now; } else putBack(d); say('wake', life, night, +whole, +good, now.bound, now.ticks, now.least, home, bound(b), brokenNest(t)); } else { note(d); old = now; } }
    if (tick % 5 === 0) { const i = tick / 5 % 6, k = (i + 1 + (tick / 30 & 1) * (night > 3 ? 1 : 0)) % 6, name = tick / 5 + 1; birth[name] = tick; send(b, st[i], st[k], name, name); }
    live(b); listen(d); if (tick % WINDOW === WINDOW - 1) speak(d);
    for (const x of b.reports) if (x.news === 'ARRIVED') { home++; if (phase >= 384) { now.ticks += b.now - birth[x.letter.name]; now.least += apart(b.z, x.letter.from, x.letter.to); } }
    if (tick % 16 === 0 && phase >= 384) now.bound += bound(b);
  }
  let sum = 2166136261; for (let p = 0; p < 4096; p++) for (const v of [b.goo[p], b.thick[0][p], b.thick[1][p], t.cells[p]]) sum = Math.imul(sum ^ v, 16777619);
  say('end', life, sum >>> 0, matter(b));
}
let different = 0; const n = Math.max(out.length, said.length); for (let i = 0; i < n; i++) if (out[i] !== said[i]) { if (different++ < 6) console.log('library:', said[i], '| page:', out[i]); }
console.log('page_replay: ' + n + ' lines, ' + different + ' different'); process.exitCode = different ? 1 : 0;
`;
new Function('said', 'console', 'process', src)(fs.readFileSync(process.argv[2], 'utf8').trim().split(/\r?\n/), console, process);
