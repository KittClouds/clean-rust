"""The learner inside the page against the library: its tiles must answer like the real ones, and with enough pokes it must arrive at
the same masks, although it pokes in another order. Usage: python -I -B page_rule.py RUN_DIR   (needs Node.js)"""
import json, subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
page = (HERE / "demo/mimesis.html").read_text(encoding="utf-8")
rule = page[page.index("// RULE-BEGIN"):page.index("// RULE-END")]
tail = """
const want = JSON.parse(require("fs").readFileSync(0, "utf8"))
let bad = 0, n = 0
const same = (a, b) => { n++; if (a !== b) { bad++; if (bad < 5) console.log("different", a, b) } }
for (const [name, k] of [["sheet", 0], ["inspector", 2], ["healer", 22], ["listener", 29], ["scrambler", 26]]) {
  const tile = TILES[name]
  let z = tile.start, y
  for (const [x, truth] of want.answers[k]) { [z, y] = tile.step(z, BigInt("0x" + x)); same(y, BigInt("0x" + truth)) }
  for (const seed of name === "scrambler" ? [1] : [1, 2, 3]) {
    const m = study(tile, 0, seed)
    if (name === "scrambler") { same(m.sure, 0n); continue }
    same(face(m), BigInt("0x" + want.faces[k]))
    same(difference(tile, wear(m), 2000, seed), null)
  }
  // Too little practice: some difference is there to be found.
  const poor = study(tile, 6, 9)
  same(poor.pokes, 6)
  same(poor.sure, 0n)
  same(difference(tile, wear(poor), 4000, 3) === null, false)
}
console.log(`PAGE_RULE COMPARED=${n} DIFFERENT=${bad}`)
process.exit(bad ? 1 : 0)
"""
run = Path(sys.argv[1])
raw = json.loads((run / "mimesis_run_raw.json").read_text(encoding="utf-8"))
answers, k = {}, 0
for line in (run / "mimesis_masks.txt").read_text(encoding="utf-8").splitlines():
    if line.startswith("TILE "): k = int(line.split()[1])
    if line.startswith("A "): answers[k] = [p.split(":") for p in line.split()[1:]]
given = {"answers": answers, "faces": {i: raw[f"tile.{i}"][11] for i in answers}}
done = subprocess.run(["node", "-e", rule + tail], input=json.dumps(given), capture_output=True, text=True)
print((done.stdout + done.stderr).strip()[:900])
sys.exit(done.returncode)
