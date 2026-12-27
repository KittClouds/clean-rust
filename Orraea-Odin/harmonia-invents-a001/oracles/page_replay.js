// The page's own rules live judged lives again. They must come to the same glasses, the same shape, the same decision and the same answers.
// node page_replay.js PAGE LIVES.csv [part/parts] [every so many lives]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const album = JSON.parse(page.match(/const ALBUM = (\[.*?\])/)[1].replace(/'/g, '"'))
const { live, TILES } = vm.runInThisContext(`(() => {${rules}\nreturn { live, TILES } })()`)
const text = fs.readFileSync(__dirname + '/../cli/worlds.odin', 'utf8'), worlds = {} // the list of worlds is read from the library itself
for (const m of text.matchAll(/\{"([^"]+)", \.(\w+), \{"", (\d+), (\d+), (\d+), (\d+), (\w+), (\d+)\}, \{(?:\.(\w+), \.(\w+))?\}\}/g))
  worlds[m[1].replace(/,/g, '')] = { at: Object.keys(worlds).length, weather: { noise: +m[3], stay: +m[4], gusts: +m[5], broken: +m[6], voices: +m[8] }, harms: [m[9] || 'NONE', m[10] || 'NONE'] }
const [head, ...rows] = fs.readFileSync(process.argv[3], 'utf8').trim().split('\n').map(l => l.split(','))
const lives = rows.map((r, i) => ({ i, ...Object.fromEntries(head.map((k, j) => [k, r[j]])) }))
const [part, parts] = (process.argv[4] || '0/1').split('/').map(Number), every = Number(process.argv[5] || 1)
let done = 0, wrong = 0, at = 0
for (const r of lives) {
  if (!TILES[r.tile] || at++ % (parts * every) !== part * every) continue
  const w = worlds[r.world], way = ['ALBUM', 'BLOCKS', 'PAINTED'][done % 3], job = live(r.tile, w.weather, w.harms, 51000000 + r.i, way === 'BLOCKS' ? [] : album, way === 'PAINTED')
  let s = job.next(); while (!s.done) s = job.next()
  const v = s.value, o = v.shape, said = [v.alone, v.plain, +v.agreed, v.would, v.glasses.join(' ') || 'none', `t${o.turn}${o.mend ? 'M' : ''}.m${o.memory}.b${o.beat}.p${o.patience}.e${o.echo}`, v.looked].join()
  const want = [r.alone, r.organs, r[way + '_agreed'], r[way + '_would'], r[way + '_glasses'], r[way + '_shape'], r[way + '_looked']].join()
  done++
  if (said !== want) { wrong++; if (wrong < 6) console.log(r.tile, r.world, r.life, way, '\n  page   ', said, '\n  library', want) }
}
console.log(`PAGE lives ${done} differences ${wrong}`)
process.exit(wrong ? 1 : 0)
