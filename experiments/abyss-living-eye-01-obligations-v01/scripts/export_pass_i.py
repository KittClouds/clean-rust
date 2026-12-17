"""Export the ORIGINAL Pass I population and its own conflict sets, using the archive script's own functions.

usage: python -I -B export_pass_i.py <replayed pass_i script> <out json>
"""
import importlib.util, json, random, sys
from pathlib import Path

spec = importlib.util.spec_from_file_location("pass_i", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)  # definitions only; main() is guarded
rng = random.Random(m.SEED)
out = []
for _ in range(m.TRIALS):  # the same draws, in the same order, as m.main()
    g = [rng.randrange(2) for _ in range(m.N)]
    T = [[rng.randrange(m.N) for _ in range(m.N)] for _ in range(m.A)]
    P = [[rng.randrange(2) for _ in range(m.N)] for _ in range(4)]
    partial = [[rng.randrange(2) for _ in range(m.N)] for _ in range(m.A)]
    R = {"opaque": [[0] * m.N for _ in range(m.A)], "partial": partial, "successor": T}
    out.append(dict(g=g, T=T, P=P, regimes={k: dict(R=v, levels=[sorted(e) for e in m.recurrence(g, T, v, m.DEPTH)]) for k, v in R.items()}))
means = {k: [sum(len(s["regimes"][k]["levels"][d]) for s in out) / m.TRIALS for d in range(5)] for k in ("opaque", "partial", "successor")}
assert means == {k: v["mean_conflicts_by_horizon"] for k, v in
                 json.loads(Path(sys.argv[1]).with_name("abyss_living_eye_pass_i_results.json").read_text())["results"].items()}
Path(sys.argv[2]).write_text(json.dumps(out))
print(means)
