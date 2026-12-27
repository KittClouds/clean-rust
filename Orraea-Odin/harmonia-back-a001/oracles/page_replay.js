// The page's own rules live judged lives again: the same reason, the same friends, the same number of questions, the same words.
// node page_replay.js PAGE LIVES.csv [part/parts]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const album = JSON.parse(page.match(/const ALBUM = (\[.*?\])/)[1].replace(/'/g, '"'))
const { liveBack, TILES } = vm.runInThisContext(`(() => {${rules}\nreturn { liveBack, TILES } })()`)
const text = fs.readFileSync(__dirname + '/../cli/worlds.odin', 'utf8'), worlds = {} // the list of worlds is read from the library itself
for (const m of text.matchAll(/\{"([^"]+)", \.(\w+), \{"", (\d+), (\d+), (\d+), (\d+), (\w+), (\d+)\}, \{(?:\.(\w+), \.(\w+))?\}\}/g))
  worlds[m[1].replace(/,/g, '')] = { weather: { noise: +m[3], stay: +m[4], gusts: +m[5], broken: +m[6], voices: +m[8] }, harms: [m[9] || 'NONE', m[10] || 'NONE'] }
const [head, ...rows] = fs.readFileSync(process.argv[3], 'utf8').trim().split('\n').map(l => l.split(','))
const lives = rows.map((r, i) => ({ seed: (+process.argv[5] || 93000000) + i, ...Object.fromEntries(head.map((k, j) => [k, r[j]])) })).filter(r => TILES[r.tile])
const [part, parts] = (process.argv[4] || '0/1').split('/').map(Number), WAYS = { BACK: [['BEAT', 'PICTURES'], 16], BACK_8: [['BEAT', 'PICTURES'], 8], NO_WAY_BACK: [['BEAT', 'PICTURES'], 16, true], ALONE: [[], 16] }
let done = 0, wrong = 0
lives.forEach((r, k) => {
  if (k % parts !== part) return
  const w = worlds[r.world]
  for (const way in WAYS) {
    if (r[way + '_wears'] === undefined || process.argv[6] && process.argv[6] !== way) continue
    const job = liveBack(r.tile, w.weather, w.harms, r.seed, album, ...WAYS[way])
    let s = job.next(); while (!s.done) s = job.next()
    const v = s.value, f = v.idea, wears = v.byPicture ? 'names' : [...f.glasses, ...f.order ? ['sorted'] : []].join(' ') || 'none', called = ['BEAT', 'PICTURES'].filter(c => v.called.includes(c)).join('+') || '-'
    const said = [v.right, v.who, v.asked, v.reason, v.needs || '-', called, wears].join(), want = ['', '_who', '_asked', '_why', '_needs', '_called', '_wears'].map(c => r[way + c]).join()
    done++
    if (said !== want) { wrong++; if (wrong < 6) console.log(r.tile, r.world, r.life, way, '\n  page   ', said, '\n  library', want) }
  }
})
console.log(`PAGE lives ${done} differences ${wrong}`)
process.exit(wrong ? 1 : 0)
