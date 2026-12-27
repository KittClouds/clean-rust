// node oracles/page_replay.js <what speak.exe said>. Runs the engine out of the finished page and compares every line it can say as well.
const fs = require('fs'), path = require('path');
const page = fs.readFileSync(path.join(__dirname, '../demo/goldentimegel.html'), 'utf8');
const engine = page.split('/*ENGINE*/')[1].split('/*END OF ENGINE*/')[0];
if (engine.trim().replace(/\r/g, '') !== fs.readFileSync(path.join(__dirname, 'engine.js'), 'utf8').trim().replace(/\r/g, '')) throw Error('the page has another engine');
const G = new Function(engine + '\nreturn {Sheet,Book,settle,mend,fares,questions,think,takeHand,beside,Body,send,live,tear,close,matter};')();
let seed = 0; const roll = () => seed = Math.imul(seed, 1664525) + 1013904223 >>> 0, below = n => (roll() >>> 8) % n;
const said = fs.readFileSync(process.argv[2], 'utf8').trim().split(/\r?\n/).filter(l => !l.startsWith('shadow')), mine = [];
const say = (...a) => mine.push(a.join(' '));
let h; const hash = v => { h = Math.imul(h ^ v, 16777619) >>> 0; };
for (const full of [0, 1]) for (const k of [5, 6]) {
  const b = G.Book(k, full === 1), n = b.z.n, side = 1 << (k - 1), sum = () => { h = 1; for (const c of b.cells) hash(c); return h; };
  seed = k; for (let i = 0; i < 2 * n; i++) b.cells[i] = roll();
  G.settle(b); const keep = b.cells.slice(); say('settle', k, full, sum());
  for (let run = 0; run < 4; run++) {
    b.cells.set(keep); const corner = below(n);
    for (let p = 0; p < n; p++) {
      b.lost[p] = 0; const m = b.z.side - 1;
      if ((run & 1) === 0 && (p - corner & m) < side && ((p >> k) - (corner >> k) & m) < side) b.lost[p] = 2 ** b.rungs - 1;
      if (run > 0) for (let r = 0; r < b.rungs; r++) if (below(100) < [0, 15, 1, 40][run]) b.cells[r * n + p] ^= roll();
    }
    if (run === 0) { G.fares(b); h = 1; for (let p = 0; p < n; p++) { const a = G.questions(b, p, 1024); hash(a ? a.length : -1); hash(b.fare[p]); } say('ask', k, full, h); }
    const f = G.mend(b); say('mend', k, full, run, +f.whole, f.doubted, sum());
  }
}
for (let run = 0; run < 300; run++) {
  const z = G.Sheet(5); seed = run; const dead = new Uint8Array(1024);
  for (let i = 0; i < 1024; i++) dead[i] = below(100) < 25 + run % 14;
  const from = below(z.n), to = below(z.n); dead[from] = dead[to] = 0; dead[z.n] = 1;
  for (const left of [0, 1]) {
    const w = { at: from, to, mode: 0, head: 0, turns: 0 }; let steps = 0, what, way; h = 1;
    for (;;) { [what, way] = G.think(z, dead, w, 0); if (what === 'WALL') [what, way] = G.takeHand(z, dead, w, left === 1); if (what !== 'STEP') break; w.at = G.beside(z, w.at, way); w.head = way; hash(way); steps++; }
    say('walk', run, left, +(what === 'ARRIVED'), steps, h, what === 'NO_WAY' ? w.turns : 0);
  }
}
for (let run = 0; run < 4; run++) {
  const k = run < 3 ? 5 : 6, n = 1 << 2 * k, b = G.Body(k, { tubes: run !== 1 }, run === 2 ? 2 : 5, 200), all = G.matter(b), news = { ARRIVED: 0, NO_WAY: 0, FELL_IN: 0 }, goal = []; let shut = 0, open = [];
  seed = 100 + run; for (let i = 0; i < 6; i++) goal.push(below(n - 1));
  for (let t = 0; t < 2000; t++) {
    if (t % 40 === 10) { const at = below(n - 1), r = below(6); G.tear(b, at, r); open.push([at, r, t + 90]); }
    while (open.length && open[0][2] === t) { G.close(b, open[0][0], open[0][1]); open.shift(); }
    if (t % 3 === 0) { const from = below(n - 1), to = goal[below(6)]; G.send(b, from, to, t + 1, t); }
    G.live(b); for (const r of b.reports) { news[r.news]++; shut += r.shutIn ? 1 : 0; }
    if (t % 100 !== 99) continue;
    if (G.matter(b) !== all) throw Error('a crumb is gone');
    h = 1; for (let p = 0; p < n; p++) { hash(b.goo[p]); for (let w = 0; w < 2; w++) { hash(b.thick[w][p]); hash(b.life[w][p]); } hash(b.hungry[p]); }
    for (const l of b.letters) if (l) for (const v of [l.at, l.to, l.mode, l.head, l.best, l.met, l.first, l.name, l.rest, l.steps, l.trail, l.heard, l.weather]) hash(v);
    say('body', run, t, h, news.ARRIVED, news.NO_WAY, news.FELL_IN, shut);
  }
}
let bad = said.length === mine.length ? 0 : 1, other = 0;
said.forEach((l, i) => { if (l.endsWith('other')) { other++; return; } if (l !== mine[i] && bad++ < 5) console.log('Odin:', l, '| page:', mine[i]); });
console.log(`page_replay: ${said.length} lines, ${other} healed by a cure the page does not have, ${bad} different`);
process.exit(bad ? 1 : 0);
