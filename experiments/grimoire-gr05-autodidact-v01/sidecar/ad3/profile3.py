"""Profile exposed prefixes (30, 60, 120, optionally more) at an ambient vocabulary; interrupt/resume against replay.

    python -B sidecar/ad3/profile3.py <V> <kind> <seed> <horizon> <receipt.json> [--resume-test]
"""
import json
import pathlib
import sys
import time
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run3  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402


def main(V, kind, seed, horizon, out, resume_test):
    V, seed, horizon = int(V), int(seed), int(horizon)
    run3.configure(V)
    sup = run3.get_support()
    hist = run3.make_history(kind, seed, horizon)
    t0 = time.perf_counter()
    L = Learner3(M3["exp"], sup, seed=seed)
    pts = tuple(p for p in run3.SNAP_POINTS if p <= horizon) or (horizon,)
    with tempfile.TemporaryDirectory() as d:
        summ = run3.develop(L, hist, snap_dir=d, tag="prof", points=pts, t_start=t0)
        res = {"V": V, "kind": kind, "seed": seed, "horizon": horizon, "snapshots": summ,
               "support_counters": sup.counters, "support_build_seconds": run3._SUPPORT["build_seconds"],
               "census_acq": {k: v for k, v in L.acq.as_dict().items()}, "stats": L.stats, "digest": L.digest()}
        if resume_test:
            mid = max(p for p in pts if p < horizon) if len(pts) > 1 else pts[0]
            sup2 = run3.get_support()
            L2, extra = Learner3.load(pathlib.Path(d) / f"prof-n{mid}.pkl", sup2)
            run3.develop(L2, hist, start=mid, points=(), t_start=time.perf_counter())
            res["resume_test"] = {"resumed_from": mid, "uninterrupted_digest": L.digest(), "resumed_digest": L2.digest(),
                                  "digests_equal": L.digest() == L2.digest(),
                                  "acq_equal": L.acq.as_dict() == L2.acq.as_dict(), "gaps_equal": L.gaps == L2.gaps,
                                  "laws_equal": [(x["l"], x["r"]) for x in L.laws] == [(x["l"], x["r"]) for x in L2.laws],
                                  "stats_equal": L.stats == L2.stats}
    pathlib.Path(out).write_text(json.dumps(res, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    for n, r in summ.items():
        print(n, "laws", r["laws"], "gaps", r["gaps"], "cpu", r["cpu_seconds"], "elapsed", r["elapsed_seconds"], "rssMB", round(r["peak_rss_bytes"] / 1e6), "acq", r["acq"])
    if resume_test:
        print(res["resume_test"])


if __name__ == "__main__":
    a = sys.argv
    main(a[1], a[2], a[3], a[4], a[5], "--resume-test" in a)
