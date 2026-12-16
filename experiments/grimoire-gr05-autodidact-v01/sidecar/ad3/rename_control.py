"""End-to-end paired injective renaming control: identical trees at 4 names and at 12 names (random injection).
Learning and evaluation are repeated on the renamed history/tests; per-target output sizes must agree up to declared tie
effects (law choice can depend on name order through the deterministic essential-set ordering).

    python -B sidecar/ad3/rename_control.py <receipt.json>
"""
import json
import pathlib
import random
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run3  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402
from pattern import rebuild  # noqa: E402
from run3 import Library, flat, run_arm  # noqa: E402


BASES = {"exposed": 9400, "fresh": 5400}


def main(out, stage="exposed", n=3):
    b = BASES[stage]
    rows = []
    run3.configure(4)
    sup = run3.get_support()
    tests = run3.make_tests(b, 30)
    res4 = run3.census_resistant(b + 99, 40, sup)
    for s in range(n):
        seed = b + 10 + s
        hist = run3.make_history("gaprich", seed, 240)
        rng = random.Random(seed)
        names = rng.sample(range(12), 4)
        mp = {i: names[i] for i in range(4)}
        ren = lambda t: rebuild(t, mp)  # noqa: E731
        out_r = {}
        for tag, H, T, R in (("V4", hist, tests, res4), ("V12-renamed", [ren(t) for t in hist],
                                                          {f: [ren(t) for t in ts] for f, ts in tests.items()}, [ren(t) for t in res4])):
            E = Learner3(M3["exp"], sup, seed=seed)
            for t in H:
                E.step(t)
            C = Learner3(M3["census"], sup)
            per = {}
            for nm, L in (("exp", E), ("census", C)):
                a = run_arm(Library(L.library(), sup), flat(T))
                r = run_arm(Library(L.library(), sup), [("res", t) for t in R])
                per[nm] = {"main": a["sizes"], "resistant": r["sizes"], "unsound": a["unsound"] + r["unsound"]}
            out_r[tag] = {"per": per, "laws": len(E.laws), "digest": E.digest(), "gaps": len(E.gaps)}
        d = {k: sum(x != y for x, y in zip(out_r["V4"]["per"][k]["main"] + out_r["V4"]["per"][k]["resistant"],
                                          out_r["V12-renamed"]["per"][k]["main"] + out_r["V12-renamed"]["per"][k]["resistant"]))
             for k in ("exp", "census")}
        rows.append({"seed": seed, "targets": len(out_r["V4"]["per"]["exp"]["main"]) + len(out_r["V4"]["per"]["exp"]["resistant"]),
                     "size_differences": d, "laws": {t: out_r[t]["laws"] for t in out_r}, "gaps": {t: out_r[t]["gaps"] for t in out_r},
                     "unsound": {t: {k: out_r[t]["per"][k]["unsound"] for k in out_r[t]["per"]} for t in out_r}})
        print(rows[-1], flush=True)
    pathlib.Path(out).write_text(json.dumps({"rows": rows}, indent=1) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "exposed", int(sys.argv[3]) if len(sys.argv) > 3 else 3)
