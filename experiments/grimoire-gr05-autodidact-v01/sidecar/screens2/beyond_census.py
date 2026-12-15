"""Post-freeze exploratory arm (NOT among frozen predictions F1-F17): can experience-derived generalised laws go
beyond the depth-7 census when the learner's own improver reaches deeper than the census?

Arms: census7, census8 (matched census depth 8), au-census with improver depth 6/8/9. Stage exposed or fresh.
    python -B sidecar/screens2/beyond_census.py <stage> <receipt.json>
"""
import json, pathlib, sys, time
HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path[:0] = [str(HERE / "ad"), str(HERE / "ad2"), str(HERE / "screens2")]
import dev_screen as ds  # noqa: E402
from learner import MODES, Learner, Oracle2, develop  # noqa: E402


def main(stage, out, n=None):
    if n:
        ds.HIST_N = int(n)
    base = ds.BASES[stage]
    oracle = Oracle2()
    tset = ds.tests(base)
    rows = {}
    for h in ds.HISTORIES:
        ht = ds.history(h, base)
        for name, mode, depth in [("census7", "census7", 6), ("census8", "census8", 6), ("au-census/imp6", "au-census", 6),
                                  ("au-census/imp8", "au-census", 8), ("au-census/imp9", "au-census", 9),
                                  ("au-cond-census/imp8", "au-census", 8)]:
            m = ds.mode_of(mode)
            if name.startswith("au-cond-census"):
                from learner import Mode
                m = Mode("au-cond-census", bootstrap=7, experience="au", gen="shape", cond=True)
            L = Learner(m, seed=base, improver_depth=depth)
            t0 = time.perf_counter()
            develop(L, ht, oracle, (ds.HIST_N,))
            ev = ds.evaluate_all(L, tset, oracle)
            ab = ds.evaluate_all(ds.ablated(L), tset, oracle)["_pooled"] if any(x["family"].startswith("experience") for x in L.laws) else None
            rows[f"{h}/{name}"] = {"library": L.snapshot(), "acq": L.acq.as_dict(), "acq_seconds": round(L.t_acq, 3),
                                   "pooled": ev["_pooled"], "census_only_pooled": None if ab is None else ab,
                                   "stats": L.stats, "wall": round(time.perf_counter() - t0, 2)}
            print(h, name, rows[f"{h}/{name}"]["pooled"]["minimal_rate"], "wrong", ev["_pooled"]["wrong"], "laws", L.snapshot()["laws"],
                  "gaps", L.stats["gaps"], "acq.con", L.acq.constructions, flush=True)
    pathlib.Path(out).write_text(json.dumps({"stage": stage, "history_size": ds.HIST_N, "exploratory": True, "rows": rows}, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
