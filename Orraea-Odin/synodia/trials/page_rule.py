"""The rule inside the page against the library: both must give the same repair for every pattern of a 5 x 5 sheet and for
the kept healings of the larger ones. Usage: python -I -B page_rule.py RUN_DIR   (needs Node.js)"""
import json, subprocess, sys
from pathlib import Path
HERE = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE / "oracles"))
import verify_synodia as V

run = Path(sys.argv[1])
shots = (run / "synodia_shots.bin").read_bytes()
page = (HERE / "demo/synodia.html").read_text(encoding="utf-8")
rule = page[page.index("// RULE-BEGIN"):page.index("// RULE-END")]
jobs = [{"d": 5, "kind": 0, "seen": m, "lost": 0, "want": int.from_bytes(shots[m * 4:][:4], "little")} for m in range(4096)]
at = 32768
for gate, by, d, rounds, rate, whispers, _, base in V.plan():
    size = 2 * ((d * d + 7) // 8) if gate == 10 else (((d * d + (d * d - 1) // 2) * rounds if rounds else d * d) + 7) // 8
    data, at = shots[at:at + 40 * size], at + 40 * size
    if by != "union" or rounds or whispers: continue
    for shot in range(40):
        seed, fix = V.shot_seed(base, shot), int.from_bytes(data[shot * size:][:size], "little")
        for kind in (0, 1) if gate == 10 else (0,):
            _, edges, places = V.sheet(kind, d, 0)
            v = [V.below(seed, c, {5: 10000, 7: 20000, 10: 30000}[gate]) for c in range(d * d)]
            hits = sum(1 << c for c, x in enumerate(v) if (x < rate if gate != 10 else rate <= x < 3 * rate if kind else x < 2 * rate))
            lost = sum(1 << c for c, x in enumerate(v) if gate == 7 and x < 2 * rate)
            half = 8 * (size // 2)
            want = fix if gate != 10 else fix >> half if kind else fix & (1 << half) - 1
            jobs.append({"d": d, "kind": kind, "seen": V.seen(edges, places, hits), "lost": lost, "want": want})
bits = lambda v, n: "".join("1" if v >> i & 1 else "0" for i in range(n))
for j in jobs: j.update(seen=bits(j["seen"], (j["d"] ** 2 - 1) // 2), lost=bits(j["lost"], j["d"] ** 2), want=bits(j["want"], j["d"] ** 2))
tail = """
const jobs = JSON.parse(require("fs").readFileSync(0, "utf8")), arr = s => Uint8Array.from(s, Number)
let bad = 0
for (const j of jobs) { const g = graph(j.d, j.kind); if (Array.from(heal(g, arr(j.seen), arr(j.lost)).fix).join("") !== j.want) bad++ }
console.log(`PAGE_RULE REPAIRS=${jobs.length} DIFFERENT=${bad}`)
process.exit(bad ? 1 : 0)
"""
done = subprocess.run(["node", "-e", rule + tail], input=json.dumps(jobs), capture_output=True, text=True)
print((done.stdout + done.stderr).strip()[:600])
sys.exit(done.returncode)
