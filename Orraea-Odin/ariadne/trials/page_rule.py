"""The rule inside the page against the library: whole worlds from their seeds, word for word, by instructions and with the page's
shortcut. Usage: python -I -B page_rule.py RUN_DIR   (needs Node.js)"""
import subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
page = (HERE / "demo/ariadne.html").read_text(encoding="utf-8")
rule = page[page.index("// RULE-BEGIN"):page.index("// RULE-END")]
tail = """
const want = JSON.parse(require("fs").readFileSync(0, "utf8"))
let bad = 0, n = 0
const same = (a, b) => { n++; if (a !== b) bad++ }
const words = name => Uint16Array.from(BODIES[name] || new Array(WORDS).fill(0))
BODIES.healer.forEach((v, k) => same(v, want.healer[k]))
for (const enemy of ["BLANK", "JUNK", "MAD", "CANCER"]) for (let at = 0; at < 84; at += 7) for (const fast of [true, false]) {
  const [d, seed, ...then] = want["page." + enemy].slice(at, at + 7)
  const w = create(d, words("healer"), seed)
  Object.assign(w, {fast, enemy: words(enemy.toLowerCase()), junk: enemy === "JUNK", rates: {cell: 3000, look: 3000, tile: 3000, wire: 3000}})
  for (let c = 0; c < d * d; c++) w.cells[0][c] = chance(w.dice, 20000)
  for (let k = 0; k < 3; k++) { for (let m = 0; m < 10; m++) moment(w); same(digest(w), then[k]) }
  same(finish(w), then[3])
  same(digest(w), then[4])
}
console.log(`PAGE_RULE COMPARED=${n} DIFFERENT=${bad}`)
process.exit(bad ? 1 : 0)
"""
done = subprocess.run(["node", "-e", rule + tail], input=(Path(sys.argv[1]) / "ariadne_run_raw.json").read_text(encoding="utf-8"), capture_output=True, text=True)
print((done.stdout + done.stderr).strip()[:600])
sys.exit(done.returncode)
