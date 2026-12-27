// The page's own rules live the judged lives again, and must count the same words. node page_replay.js PAGE LIVES.csv [part/parts] [lives per world]
const fs = require('fs'), vm = require('vm')
const page = fs.readFileSync(process.argv[2], 'utf8'), rules = page.slice(page.indexOf('//<rules>'), page.indexOf('//</rules>'))
const { live, BEST, WAYS, matter } = vm.runInThisContext(`(() => {${rules}\nreturn { live, BEST, WAYS, matter } })()`)
const [head, ...rows] = fs.readFileSync(process.argv[3], 'utf8').trim().split(/\r?\n/).map(l => l.split(','))
const [part, parts] = (process.argv[4] || '0/1').split('/').map(Number), most = +(process.argv[5] || 1)
const lives = rows.map(r => Object.fromEntries(head.map((k, i) => [k, r[i]]))).filter(r => WAYS[r.way] && +r.seed % 1000 < most)
let done = 0, wrong = 0
lives.forEach((r, k) => {
  if (k % parts !== part) return
  let s, all
  for (s of live(r.world, { ...BEST, ...WAYS[r.way] }, +r.seed)) { all ??= matter(s.g); if (matter(s.g) !== all) s.r.lost = true }
  const said = [s.r.wanted, s.r.right, s.r.wrong, s.r.steps, s.r.least, s.g.healed, s.g.lost, !!s.r.lost].join(), want = [r.wanted, r.right, r.wrong, r.steps, r.least, r.healed, r.lost, false].join()
  done++; if (said !== want && ++wrong < 6) console.log(r.world, r.way, r.seed, '\n  page   ', said, '\n  library', want)
})
console.log(`PAGE lives ${done} differences ${wrong}`); process.exit(wrong ? 1 : 0)
