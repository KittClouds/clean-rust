// The page's own rules live the judged lives again and must come to the same number of right answers, the same shape at the
// end and the same count of rests. node page_replay.js PAGE LIVES.csv [lives of each pair]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const { live, TILES } = vm.runInThisContext(`(() => {${rules}
  const live = (id, sky, seed, lead) => {
    const n = neighbour(id), spare = neighbour(id), s = skyStart(sky, n, seed)
    let shape = REST, body = bodyStart(), x = [], hits = 0
    for (let t = 0; t < 2048; t++) {
      if (x.length === RECORD) { ({ shape, body } = grow(spare, { x }, lead)); x = [] }
      const w = blow(s, n); x.push(w.x); hits += together(shape, body, n, w.x).word === w.truth
    }
    return hits + ',t' + shape.turn + (shape.mend ? 'M' : '') + '.m' + shape.memory + '.b' + shape.beat + '.p' + shape.patience + '.e' + shape.echo
  }
  return { live, TILES } })()`)
const lives = Number(process.argv[4] || 2), part = (process.argv[5] || '0/1').split('/').map(Number)
const rows = fs.readFileSync(process.argv[3], 'utf8').trim().split('\n').slice(1).map(l => l.split(','))
const tiles = [...new Set(rows.map(r => r[0]))], skies = [...new Set(rows.map(r => r[1]))]
let done = 0, wrong = 0, at = 0
for (const r of rows) {
  if (!TILES[r[0]] || Number(r[2]) >= lives || at++ % part[1] !== part[0]) continue
  const seed = 26122600 + (tiles.indexOf(r[0]) * 100 + skies.indexOf(r[1])) * 100 + Number(r[2])
  for (const [lead, hits, shape] of [[0, 6, 12], [1, 7, 13]]) {
    if (lead === 1 && Number(r[2]) > 0) continue
    const said = live(r[0], r[1], seed, lead); done++
    if (said !== r[hits] + ',' + r[shape]) { wrong++; if (wrong < 5) console.log(r[0], r[1], r[2], lead, 'page', said, 'library', r[hits], r[shape]) }
  }
}
console.log(`PAGE lives ${done} differences ${wrong}`)
process.exit(wrong ? 1 : 0)
