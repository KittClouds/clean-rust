"""The rules inside the page against the library: the same mazes, the same chances, echoes run in full, the same currents, and the figures the page
shows. Usage: python -I -B page_rule.py RUN_DIR [--fill]   (needs Node.js). --fill first writes the figures of this run into the page."""
import json, subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
file = HERE / "demo/labyrinthia2.html"
text = (Path(sys.argv[1]) / "labyrinthia2_run_raw.json").read_text(encoding="utf-8")
raw, page = json.loads(text), file.read_text(encoding="utf-8")
def between(a, b): return page[page.index(a) + len(a):page.index(b)]
data = {}
for side in (8, 16, 32, 64, 128, 256):
    for loops in (0, 20, 35, 60, 100):
        k = f"g4.{side}.{loops}."
        if k + "mean" in raw:
            data[f"{side}.{loops}"] = {"plan": [raw[f"{k}plan{q}"] for q in range(3)], "mean": round(raw[k + "mean"] / 1000), "map": round(raw[k + "map"] / 1000), "best_on_foot": round(raw[k + "best_on_foot"] / 1000), "below_map": raw[k + "below_map"], "count": {64: 120, 128: 80, 256: 40}.get(side, 200)}
if "--fill" in sys.argv:
    lines = ",\n".join(f"  {json.dumps(k)}: {json.dumps(v)}" for k, v in data.items())
    page = page.replace(between("// DATA-BEGIN", "// DATA-END"), "\nconst DATA = {\n" + lines + "\n}\n")
    file.write_text(page, encoding="utf-8", newline="\n")
tail = """
const raw = JSON.parse(require("fs").readFileSync(0, "utf8")), M = (1n << 64n) - 1n
let bad = 0, n = 0
const same = (ok, what) => { n++; if (!ok) { bad++; if (bad < 6) console.log("DIFFERENT", what) } }
function dice(group, i) { // splitmix64, as in the library
  let s = (BigInt(raw.seed) << 32n) + (BigInt(group) << 20n) + BigInt(i) & M
  return k => {
    s = s + 0x9E3779B97F4A7C15n & M
    let z = (s ^ s >> 30n) * 0xBF58476D1CE4E5B9n & M
    z = (z ^ z >> 27n) * 0x94D049BB133111EBn & M
    return Number(((z ^ z >> 31n) >> 32n) * BigInt(k) >> 32n)
  }
}
const ONE = 2 ** 60, LOOPS = [0, 20, 35, 60, 100]
;[8, 16, 32, 64, 128].forEach((side, s) => (s < 3 ? LOOPS : LOOPS.slice(1)).forEach((loops, k) => {
  const key = `g4.${side}.${loops}.`, plan = [0, 1, 2].map(q => raw[key + "plan" + q])
  if (!plan[0]) return
  for (let i = 0; i < (side < 64 ? 8 : 2); i++) {
    const roll = dice(101 + 20 * s + 2 * k, i), open = dig(side, loops, roll), door = 1 + roll(side * side - 1), course = [0]
    let w = newWave(side, open, door, 3)
    for (let t = 1; t <= Math.max(...plan.map(p => p[0])); t++) { step(w); course[t] = chance(w, door) }
    plan.forEach(([t], q) => same(Math.abs(course[t] - raw[`${key}${i}.try${q}`] / ONE) < 1e-9, key + i))
    const want = raw[`${key}${i}.price`] / 1000, got = expected(plan, course)
    same(want > 1e8 && got > 1e8 || Math.abs(got / want - 1) < 1e-3, key + i + " price " + got + " " + want)
    if (side < 64) for (const [t, e] of plan.slice(0, 2)) { // a whole try, tick by tick as the page shows it
      w = newWave(side, open, door, 3)
      let j = 0
      for (; nextTick(t, e, j) !== "look"; j++) tick(w, nextTick(t, e, j))
      same(j + 1 === price(t, e) && Math.abs(chance(w, door) - afterEchoes(course[t], e)) < 1e-9, key + i + " try")
    }
    if (side < 64) {
      const way = mapWay(w.to, door, roll), seen = new Set()
      same(way[0] === 0 && way.at(-1) === door && way.every((c, j) => !j || [0, 1, 2, 3].some(d => w.to[4 * way[j - 1] + d] >> 2 === c && w.to[4 * way[j - 1] + d] >= 0)), "a way through doors")
    }
  }
  if (side < 64) { // the one with the map against the library's average, on the mazes that count
    let sum = 0
    for (let i = 0; i < 200; i++) {
      const roll = dice(101 + 20 * s + 2 * k, i), open = dig(side, loops, roll), door = 1 + roll(side * side - 1), to = newWave(side, open, door, 3).to
      for (let j = 0; j < 5; j++) sum += mapWay(to, door, roll).length - 1
    }
    same(Math.abs(sum / raw[key + "map"] - 1) < 0.08, key + "map " + sum / 1000)
  }
}))
for (let i = 0; i < 6; i++) { // the wave added up
  const roll = dice(7, i), open = dig(6, LOOPS[1 + i % 4], roll), w = newWave(6, open, 1 + roll(35), 2), sum = new Float64Array(144)
  for (let t = 0; t < 65536; t++) { step(w); w.x.forEach((v, q) => { sum[q] += v }) }
  same(raw[`g3.current.${i}`].every((v, q) => Math.abs(v * 65536 / ONE - sum[q]) < 1e-3), "current " + i)
}
console.log(`PAGE_RULE COMPARED=${n} DIFFERENT=${bad}`)
process.exit(bad ? 1 : 0)
"""
rule = between("// RULE-BEGIN", "// RULE-END")
done = subprocess.run(["node", "-e", rule + tail], input=text, capture_output=True, text=True, encoding="utf-8")
print((done.stdout + done.stderr).strip()[:900])
shown = json.loads(between("const DATA =", "// DATA-END")) if "--fill" in sys.argv else data
if shown != data: print("DIFFERENT figures in the page")
sys.exit(done.returncode or shown != data)
