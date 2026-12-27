// The page's own rules live judged lives again: the same idea, the same number of questions, the same decision, the same answers.
// node page_replay.js PAGE LIVES.csv [part/parts] [every so many lives]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const album = JSON.parse(page.match(/const ALBUM = (\[.*?\])/)[1].replace(/'/g, '"'))
const { live, TILES } = vm.runInThisContext(`(() => {${rules}\nreturn { live, TILES } })()`)
const text = fs.readFileSync(__dirname + '/../cli/worlds.odin', 'utf8'), worlds = {} // the list of worlds is read from the library itself
for (const m of text.matchAll(/\{"([^"]+)", \.(\w+), \{"", (\d+), (\d+), (\d+), (\d+), (\w+), (\d+)\}, \{(?:\.(\w+), \.(\w+))?\}\}/g))
  worlds[m[1].replace(/,/g, '')] = { weather: { noise: +m[3], stay: +m[4], gusts: +m[5], broken: +m[6], voices: +m[8] }, harms: [m[9] || 'NONE', m[10] || 'NONE'] }
const [head, ...rows] = fs.readFileSync(process.argv[3], 'utf8').trim().split('\n').map(l => l.split(','))
const lives = rows.map((r, i) => ({ i, ...Object.fromEntries(head.map((k, j) => [k, r[j]])) }))
const [part, parts] = (process.argv[4] || '0/1').split('/').map(Number), every = Number(process.argv[5] || 1)
const WAYS = { INVENTS: {}, RF: { ferryman: true }, RP: { prismatic: true }, RFP: { ferryman: true, prismatic: true } }
let done = 0, wrong = 0, at = 0
for (const r of lives) {
  if (!TILES[r.tile] || at++ % (parts * every) !== part * every) continue
  const w = worlds[r.world]
  for (const [way, who] of Object.entries(WAYS)) {
    const job = live(r.tile, w.weather, w.harms, 83000000 + r.i, album, who)
    let s = job.next(); while (!s.done) s = job.next()
    const v = s.value, f = v.idea, idea = [...f.glasses, ...f.order ? ['sorted'] : []].join(' ') || 'none'
    const said = [v.bare, v.plain, v.agreed ? v.would : v.plain, +v.agreed, v.asked, idea].join(), want = [r.alone, r.organs, r[way], r[way + '_new'], r[way + '_asked'], r[way + '_idea']].join()
    done++
    if (said !== want) { wrong++; if (wrong < 6) console.log(r.tile, r.world, r.life, way, '\n  page   ', said, '\n  library', want) }
  }
}
console.log(`PAGE lives ${done} differences ${wrong}`)
process.exit(wrong ? 1 : 0)
