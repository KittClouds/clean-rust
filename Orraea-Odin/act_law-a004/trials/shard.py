"""Runs trials/drawn.odin's program in parallel parts and adds up. python shard.py EXE JOBS MODE,LAWS,SEED,CASES ..."""
import concurrent.futures, re, subprocess, sys
exe, jobs = sys.argv[1], int(sys.argv[2])
STEP = 5
tasks = []
for spec in sys.argv[3:]:
    mode, n, seed, total = spec.split(",")
    tasks += [(spec, [exe, mode, n, seed, total, str(a), str(min(a + STEP, int(total)))]) for a in range(0, int(total), STEP)]
def run(t):
    r = subprocess.run(t[1], capture_output=True, text=True)
    if r.returncode or "=" not in r.stdout:
        sys.exit(f"FAILED {t}: {r.stdout}{r.stderr}")
    return t[0], r.stdout
sums = {}
with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
    for spec, out in pool.map(run, tasks):
        s = sums.setdefault(spec, {})
        for key, values in re.findall(r"(\w+)=([\d,]+)", out):
            v = [int(x) for x in values.split(",")]
            if key in ("laws", "seed"): continue
            s[key] = [max(s.get(key, [0])[0], v[0])] if key == "longest_ms" else [a + b for a, b in zip(s.get(key, [0] * len(v)), v)]
for spec, s in sums.items():
    n = s["cases"][0]
    line = f"{spec}: exact {s['exact'][0]} -> {s['exact'][1]} of {n} (made wrong: {s['broken'][0]}; wrong but fitting as well as the truth: {s['fits'][0]}); residual zero {s['zero'][0]} -> {s['zero'][1]}; within floor+64 {s['near'][0]} -> {s['near'][1]}; laws kept {s['kept'][0]} -> {s['kept'][1]}; "
    print(line + f"mean distance from the truth {s['off'][0] / n / 1000:.3f} -> {s['off'][1] / n / 1000:.3f}; ms per case {s['ms'][0] // n} -> {s['ms'][1] // n}, longest {s['longest_ms'][0]}")
