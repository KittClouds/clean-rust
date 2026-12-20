"""AD-DF-03 history-exchange contrast on equal acquisition budgets.

Two learners with identical machinery, starting census and learning budget receive different gap-rich histories
(A = dist-structured, B = rand4-structured). Examination families H_A (dist) and H_B (rand4) are census-resistant sets
reported separately from the main denominator. The offline learner receives the same budget on a generic independent
stream. D = M(K_A,H_A) - M(K_B,H_A) + M(K_B,H_B) - M(K_A,H_B), where M is the mean node reduction relative to the census.

    python -B sidecar/ad3/contrast3.py <stage> <receipt.json> [--V 4,12] [--seeds 8]
"""
import json
import pathlib
import sys
import time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run3  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402
from run3 import Library, run_arm  # noqa: E402

BASES = {"exposed": 9800, "fresh": 5800}
BUDGET = {"candidates": 400, "checks": 60000, "lookups": 1000}
HORIZON, EXAM_N = 480, 60
FAM_A, FAM_B = "dist", "rand4"


def learn(kind, seed, sup, name, stream_n=HORIZON):
    L = Learner3(M3["exp"], sup, seed=seed, budget=dict(BUDGET), name=name)
    for t in run3.make_history(kind, seed, stream_n):
        L.step(t)
        if L.stopped_by_budget:
            break
    return L


def main(stage, out, Vs, nseeds):
    base = BASES[stage]
    rows = []
    target = pathlib.Path(out)
    snap_dir = target.parent / (target.stem + ".snapshots")
    partial = target.parent / (target.stem + ".partial.jsonl")
    if target.exists():
        raise SystemExit(f"{target} exists; receipts are written once")
    snap_dir.mkdir()  # fails if an earlier attempt left one
    open(partial, "x").close()
    for V in Vs:
        run3.configure(V)
        sup = run3.get_support()
        HA = [(FAM_A, t) for t in run3.resistant_family(base + 100 * V + 1, EXAM_N, sup, FAM_A)]
        HB = [(FAM_B, t) for t in run3.resistant_family(base + 100 * V + 2, EXAM_N, sup, FAM_B)]
        main_t = run3.flat(run3.make_tests(base + 100 * V + 3, 30))
        for s in range(nseeds):
            t0 = time.perf_counter()
            seed = base + 1000 * V + s
            C = Learner3(M3["census"], sup, name="census")
            KA = learn("gr:" + FAM_A, seed, sup, "K_A")
            KB = learn("gr:" + FAM_B, seed + 500, sup, "K_B")
            KO = learn("gaprich", seed + 900, sup, "K_O(generic offline)")
            for nm, L in (("K_A", KA), ("K_B", KB), ("K_O", KO)):
                L.save(snap_dir / f"V{V}-{seed}-{nm}-final.pkl", extra={"V": V, "seed": seed, "arm": nm})
            M = {}
            for nm, L in (("census", C), ("K_A", KA), ("K_B", KB), ("K_O", KO)):
                lib = Library(L.library(), sup, name=nm)
                M[nm] = {"H_A": run_arm(lib, HA)["mean_size"], "H_B": run_arm(lib, HB)["mean_size"],
                         "main": run_arm(lib, main_t)["mean_size"]}
            red = {k: {h: M["census"][h] - v[h] for h in v} for k, v in M.items()}
            D = (red["K_A"]["H_A"] - red["K_B"]["H_A"]) + (red["K_B"]["H_B"] - red["K_A"]["H_B"])
            D_vs_generic = (red["K_A"]["H_A"] - red["K_O"]["H_A"]) + (red["K_B"]["H_B"] - red["K_O"]["H_B"])
            rows.append({"V": V, "seed": seed, "reduction_vs_census": red, "D": D, "D_vs_generic_offline": D_vs_generic,
                         "learning": {n: {"laws": len(L.laws) - len(L.census_laws()), "gaps": len(L.gaps), "tasks": L.tasks_seen,
                                          "stopped": L.stopped_by_budget, "acq": L.acq.as_dict()} for n, L in (("K_A", KA), ("K_B", KB), ("K_O", KO))},
                         "seconds": round(time.perf_counter() - t0, 1)})
            run3.append_row(partial, rows[-1])
            print(f"V{V} seed {seed} D={D:.3f} D_vs_generic={D_vs_generic:.3f} K_A/H_A={red['K_A']['H_A']:.2f} K_B/H_A={red['K_B']['H_A']:.2f} "
                  f"K_B/H_B={red['K_B']['H_B']:.2f} K_A/H_B={red['K_A']['H_B']:.2f} K_O={red['K_O']['H_A']:.2f}/{red['K_O']['H_B']:.2f}", flush=True)
    pathlib.Path(out).write_text(json.dumps({"stage": stage, "budget": BUDGET, "horizon": HORIZON, "exam_n": EXAM_N, "families": [FAM_A, FAM_B],
                                              "rows": rows}, indent=1) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    a = sys.argv

    def opt(n, d):
        return a[a.index(n) + 1] if n in a else d

    main(a[1], a[2], [int(x) for x in opt("--V", "4,12").split(",")], int(opt("--seeds", 8)))
