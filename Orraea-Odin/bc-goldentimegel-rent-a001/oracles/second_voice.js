// node second_voice.js once|again <life> <seed> <file of the judging> <part> <parts>: lives the same life again with the JavaScript engines of camp
// three's page, for every <parts>th row, and compares every number. The dice, the world and the counting are written anew here from PLAN.md.
const fs = require('fs'), path = require('path'), read = p => fs.readFileSync(path.join(__dirname, p), 'utf8');
const [, , kind, LIFE, SEED, FILE, PART, PARTS] = process.argv;
const src = read('../../bc-goldentimegel-a00/oracles/engine.js') + read('../../bc-goldentimegel-a03/oracles/homes.js') + read('world.js') + `
const seed = Number(SEED) * 100000 + Number(LIFE) * 7919;
const RHYTHM = { never: 0, once: Infinity, if_messy: 1024, fade: 0 };
const lines = fs.readFileSync(FILE, 'utf8').trim().split(/\\r?\\n/), head = lines[0].split(','), children = {};
let rows = 0, numbers = 0, different = 0;
lines.slice(1).forEach((line, at) => {
  if (at % PARTS !== +PART) return;
  const v = line.split(','), [, body, roads, sky, mind, feet] = v, homes = body === 'HOMES', tidy = roads === 'tidy' || roads === 'own' && homes, kid = tidy ? 'tidy' : homes ? 'lot' : 'trodden';
  if (!children[kid]) { const w = World(kid !== 'trodden', kid === 'lot', seed); for (let t = 0; t < 8192; t++) { if (t === 6144) w.restless = false; day(w); } children[kid] = w; }
  const w = twin(children[kid]), b = w.b;
  shock(w, sky, seed); for (let t = 0; t < 192; t++) day(w);
  handOver(w, homes);
  let start = 0, m = matter(b), molts = 0; for (const q of b.thick) for (const x of q) start += x >= 13;
  const waiting = w.out.size; w.n = { sent: 0, came: 0, lost: 0, refused: 0, took: 0, least: 0 };
  if (mind === 'young') youngHead(w);
  const every = feet === 'young' ? Infinity : feet === 'old' ? 0 : feet in RHYTHM ? RHYTHM[feet] : +feet, bins = [];
  for (let t = 0; t < 16384; t++) {
    let now = every === Infinity ? t === 0 : every > 0 && t % every === 0;
    if (now && feet === 'if_messy') { let n = 0, idle = 0; for (const q of [0, 1]) for (let p = 0; p < 4096; p++) if (b.thick[q][p] >= 13) { n++; idle += b.life[q][p] === 0; } now = idle * 4 > n; }
    if (now) { molts++; youngFeet(w); }
    if (t % 256 === 0) w.tubes = w.late = w.built = 0;
    day(w);
    if (feet === 'fade') for (const q of [0, 1]) for (let p = 0; p < 4096; p++) if (b.life[q][p] === 0 && b.thick[q][p] >= 13) { b.thick[q][p]--; b.goo[p]++; }
    if (t % 256 === 255) bins.push(w.tubes, w.late, w.built);
  }
  const said = [start, w.n.sent + waiting, w.n.came, w.n.lost, w.n.refused, w.out.size, w.n.took, w.n.least, matter(b) - m, [...w.web.at].slice(8).filter(x => x >= 0).length, molts, ...bins];
  rows++; said.forEach((x, i) => { numbers++; if (x !== +v[i + 6]) { if (different++ < 5) console.log('DIFFERENT', v.slice(0, 6).join(' '), head[i + 6], v[i + 6], x); } });
  if (said.length !== v.length - 6) different++;
});
console.log('second_voice: ' + rows + ' rows, ' + numbers + ' numbers, ' + different + ' different'); process.exit(different > 0 || rows === 0 ? 1 : 0);`;
new Function('require', 'process', 'console', 'fs', 'LIFE', 'SEED', 'FILE', 'PART', 'PARTS', src)(require, process, console, fs, LIFE, SEED, FILE, +PART, +PARTS);
