// The page's own rules live judged lives again: the same idea, the same number of questions, the same decision, the same answers.
// node page_replay.js PAGE LIVES.csv SHY.csv [part/parts]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const album = JSON.parse(page.match(/const ALBUM = (\[.*?\])/)[1].replace(/'/g, '"'))
const { live, TILES } = vm.runInThisContext(`(() => {${rules}\nreturn { live, TILES } })()`)
const text = fs.readFileSync(__dirname + '/../cli/worlds.odin', 'utf8'), worlds = {} // the list of worlds is read from the library itself
for (const m of text.matchAll(/\{"([^"]+)", \.(\w+), \{"", (\d+), (\d+), (\d+), (\d+), (\w+), (\d+)\}, \{(?:\.(\w+), \.(\w+))?\}\}/g))
  worlds[m[1].replace(/,/g, '')] = { weather: { noise: +m[3], stay: +m[4], gusts: +m[5], broken: +m[6], voices: +m[8] }, harms: [m[9] || 'NONE', m[10] || 'NONE'] }
const read = (f, seed, tile) => { const [head, ...rows] = fs.readFileSync(f, 'utf8').trim().split('\n').map(l => l.split(',')); return rows.map((r, i) => ({ seed: seed + i, tile, ...Object.fromEntries(head.map((k, j) => [k, r[j]])) })) }
const lives = [...read(process.argv[3], 85000000).filter(r => TILES[r.tile]), ...read(process.argv[4], 87000000, 'SHY_BOX').filter(r => r.words === '128' && r.reach === '2')]
const [part, parts] = (process.argv[5] || '0/1').split('/').map(Number)
let done = 0, wrong = 0
lives.forEach((r, k) => {
  if (k % parts !== part || process.argv[6] && r.tile !== process.argv[6]) return // one tile only
  const w = worlds[r.world]
  for (const [way, sure] of [['TRIO', false], ['SURE', true]]) {
    const job = live(r.tile, w.weather, w.harms, r.seed, album, { ferryman: true, prismatic: true, sure })
    let s = job.next(); while (!s.done) s = job.next()
    const v = s.value, f = v.idea, idea = [...f.glasses, ...f.order ? ['sorted'] : []].join(' ') || 'none'
    const said = [v.plain, v.agreed ? v.would : v.plain, +v.agreed, v.asked, idea].join(), want = [r.organs, r[way], r[way + '_new'], r[way + '_asked'], r[way + '_idea']].join()
    done++
    if (said !== want) { wrong++; if (wrong < 6) console.log(r.tile, r.world, r.life, way, '\n  page   ', said, '\n  library', want) }
  }
})
console.log(`PAGE lives ${done} differences ${wrong}`)
process.exit(wrong ? 1 : 0)
