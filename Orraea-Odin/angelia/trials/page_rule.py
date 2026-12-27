"""The rule inside the page against the library, for every colour, damage, reading and note. Usage: python -I -B page_rule.py RUN_DIR   (needs Node.js)"""
import subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
page = (HERE / "demo/angelia.html").read_text(encoding="utf-8")
rule = page[page.index("// RULE-BEGIN"):page.index("// RULE-END")]
tail = """
const want = JSON.parse(require("fs").readFileSync(0, "utf8"))
let bad = 0, n = 0
const same = (a, b) => { n++; if (a !== b) bad++ }
// Runs f once for every way its coins can fall, with the chance of that way.
function ways(f) {
  const out = [], go = path => {
    let k = 0, p = 1, open = false
    const r = f(w => {
      const all = [w[0][0] + w[1][0], w[0][1] + w[1][1]], share = w[k < path.length ? path[k] : 0].map((v, i) => v)
      if (k >= path.length) { if (!open) { open = true; go([...path, 0]); go([...path, 1]) } return 0 }
      const v = path[k++]
      p *= (w[v][0] + w[v][1] * Math.SQRT2) / (all[0] + all[1] * Math.SQRT2)
      return v
    })
    if (!open && p > 0) out.push([r, p])
  }
  go([])
  return out
}
for (let c = 0; c < 10; c++) for (let hit = 0; hit < 4; hit++) {
  const w = ways(coin => teleport(c, hit, coin))
  same(w.length, 4)
  for (const [r, p] of w) { same(p, 0.25); for (let seen = 0; seen < 4; seen++) same(r.friend[seen], want.page_teleport[c * 64 + hit * 16 + r.note * 4 + seen]) }
}
for (let m = 0; m < 4; m++) for (let hit = 0; hit < 4; hit++) for (const thief of [true, false]) {
  const t = {}
  for (const [r, p] of ways(coin => coding(m, hit, thief, coin))) { const k = (thief ? r.saw : 2) * 4 + r.got; t[k] = (t[k] || 0) + p }
  for (let k = thief ? 0 : 8; k < (thief ? 8 : 12); k++) same((t[k] || 0) * 4, want.page_coding[m * 48 + hit * 12 + k])
}
console.log(`PAGE_RULE COMPARED=${n} DIFFERENT=${bad}`)
process.exit(bad ? 1 : 0)
"""
done = subprocess.run(["node", "-e", rule + tail], input=(Path(sys.argv[1]) / "angelia_run_raw.json").read_text(encoding="utf-8"), capture_output=True, text=True)
print((done.stdout + done.stderr).strip()[:600])
sys.exit(done.returncode)
