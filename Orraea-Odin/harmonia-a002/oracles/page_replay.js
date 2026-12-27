// The page's own rules live judged lives again and must come to the same number of right answers and of questions to the spare copy.
// node page_replay.js PAGE LIVES.csv [lives of each pair] [part/parts] [first seed]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const TALES = {
  'from calm into broken rain': [{ noise: 4, stay: 30 }, { noise: 18, stay: 30, broken: 4 }, 900, 2048],
  'rain then a wrong plug then rain': [{ noise: 25, stay: 30 }, { noise: 8, stay: 30, turned: true }, 700, 1400],
  'a wrong plug put right': [{ noise: 10, stay: 30, turned: true }, { noise: 10, stay: 30 }, 1000, 2048],
}
const { live, TILES } = vm.runInThisContext(`((TALES) => {${rules}
  const live = (id, sky, seed, habits) => {
    const tale = TALES[sky]
    if (tale) SKIES[sky] = tale[0]
    const n = neighbour(id), spare = neighbour(id), s = skyStart(sky, n, seed), h = begin(habits)
    let hits = 0
    for (let t = 0; t < 2048; t++) {
      if (tale && t === tale[2]) skyTurns(s, tale[1], n)
      if (tale && t === tale[3]) skyTurns(s, tale[0], n)
      const w = blow(s, n)
      if (dueToFeel(h)) { for (const _ of feeling(h, spare)); setNext(h) }
      hearing(h, w.x); hits += together(h.shape, h.body, n, w.x).word === w.truth
    }
    return hits + ',' + spare.asked
  }
  return { live, TILES } })`)(TALES)
const lives = Number(process.argv[4] || 1), part = (process.argv[5] || '0/1').split('/').map(Number)
const [head, ...rows] = fs.readFileSync(process.argv[3], 'utf8').trim().split('\n').map(l => l.split(','))
const fixed = rows.map(r => Object.fromEntries(head.map((k, i) => [k, r[i]])))
const tiles = [...new Set(fixed.map(r => r.tile))], skies = [...new Set(fixed.map(r => r.sky))]
const WAYS = 'joined' in fixed[0] ? { joined: {}, whole: { speech: 0 } }
  : { whole: { speech: 0 }, sooner: { speech: 0, dreams: 0, court: 0 }, dreams: { speech: 0, court: 0 }, ill_dreams: { speech: 0, court: 0, ill: true }, ill_whole: { speech: 0, ill: true } }
let done = 0, wrong = 0, at = 0
for (const r of fixed) {
  if (!TILES[r.tile] || Number(r.life) >= lives || at++ % part[1] !== part[0]) continue
  const seed = Number(process.argv[6] || 27000000) + (tiles.indexOf(r.tile) * 100 + skies.indexOf(r.sky)) * 100 + Number(r.life)
  const way = Object.keys(WAYS)[(at + Number(r.life)) % 3 ? 0 : 1 + at % (Object.keys(WAYS).length - 1)]
  const said = live(r.tile, r.sky, seed, WAYS[way]), want = r[way] + ',' + r['asked_' + way]
  done++
  if (said !== want) { wrong++; if (wrong < 5) console.log(r.tile, r.sky, r.life, way, 'page', said, 'library', want) }
}
console.log(`PAGE lives ${done} differences ${wrong}`)
process.exit(wrong ? 1 : 0)
