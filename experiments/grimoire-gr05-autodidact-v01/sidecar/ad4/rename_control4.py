"""AD-DF-04 end-to-end renaming control, with a receipt that makes any mismatch diagnosable.

Same design as the AD-DF-03 control (identical histories and targets, the 4-name and the renamed copy), run on the
AD-DF-04 learner (every task enters on its renaming-class canonical form). Per seed the receipt keeps

  - the per-target sizes of every arm (exp and census) under both names, for all targets;
  - for every target whose sizes differ: the target and its renamed copy, and the full law-application trace of that
    target under both learners (rule, library index, term before and after, sizes);
  - the law-set digests of both learners and the first learning step at which their canonical law sets differ.

Exposed stage only. Fresh seeds are spent and this tool refuses them.

    python -B sidecar/ad4/rename_control4.py <receipt.json> [seeds=3]
"""
import json
import pathlib
import random
import sys

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3", "ad4"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import run3  # noqa: E402
from canon4 import canon_rule, to_canonical  # noqa: E402
from learner3 import M3  # noqa: E402
from learner4 import Answerer, Learner4  # noqa: E402
from pattern import Cost, rebuild  # noqa: E402
from run3 import flat  # noqa: E402
from support import evaluator_equivalent  # noqa: E402
from terms import size  # noqa: E402
from trace4 import _show, normalize_logged  # noqa: E402

BASE_EXPOSED = 9400
FAMILY_TESTS = 30
RESISTANT = 40
HORIZON = 240
RENAMES = 12
ARMS = ("exp", "census")


def canonical_law_multiset(laws):
    return sorted(repr(canon_rule(x["l"], x["r"])[0]) for x in laws)


def first_divergence(hist, hist_r, sup, seed):
    E, R = Learner4(M3["exp"], sup, seed=seed), Learner4(M3["exp"], sup, seed=seed)
    for n, (t, tr) in enumerate(zip(hist, hist_r), start=1):
        E.step(t)
        R.step(tr)
        if canonical_law_multiset(E.laws) != canonical_law_multiset(R.laws):
            return {"step": n, "task": _show(to_canonical(t)[0]), "laws_V4": len(E.laws), "laws_renamed": len(R.laws)}
    return None


def learners(hist, sup, seed):
    E = Learner4(M3["exp"], sup, seed=seed)
    for t in hist:
        E.step(t)
    C = Learner4(M3["census"], sup)
    return {"exp": Answerer(E.library(), sup, name="exp"), "census": Answerer(C.library(), sup, name="census")}


def sizes_of(arm, targets, rng_seed=1):
    import random as _r
    rng = _r.Random(rng_seed)
    out, unsound = [], 0
    for _f, t in targets:
        a = arm.answer(t)
        ok = evaluator_equivalent(t, a, rng, samples=64)
        if not ok:
            unsound += 1
        out.append(size(a) if ok else size(t))
    return out, unsound


def trace_of(arm, term):
    lib = arm.learner
    law_ids = {(x["l"], x["r"]): k for k, x in enumerate(lib.laws)}
    log = []
    normalize_logged(to_canonical(term)[0], lib.idx, Cost(), log, law_ids)
    return log


def run_seed(seed, sup):
    tests = run3.make_tests(BASE_EXPOSED, FAMILY_TESTS)
    res = run3.census_resistant(BASE_EXPOSED + 99, RESISTANT, sup)
    hist = run3.make_history("gaprich", seed, HORIZON)
    rng = random.Random(seed)
    names = rng.sample(range(RENAMES), 4)
    mp = {i: names[i] for i in range(4)}
    ren = lambda t: rebuild(t, mp)  # noqa: E731
    hist_r = [ren(t) for t in hist]
    targets = flat(tests) + [("resistant", t) for t in res]
    targets_r = [(f, ren(t)) for f, t in targets]

    A = learners(hist, sup, seed)
    B = learners(hist_r, sup, seed)
    sizes = {}
    unsound = {}
    for arm in ARMS:
        sizes[(arm, "V4")], unsound[(arm, "V4")] = sizes_of(A[arm], targets)
        sizes[(arm, "renamed")], unsound[(arm, "renamed")] = sizes_of(B[arm], targets_r)

    mismatches = []
    for i, (f, t) in enumerate(targets):
        if any(sizes[(arm, "V4")][i] != sizes[(arm, "renamed")][i] for arm in ARMS):
            traces = {}
            for arm in ARMS:
                traces[f"V4:{arm}"] = trace_of(A[arm], t)
                traces[f"renamed:{arm}"] = trace_of(B[arm], targets_r[i][1])
            mismatches.append({
                "index": i, "family": f, "target": _show(to_canonical(t)[0]), "target_renamed": _show(to_canonical(targets_r[i][1])[0]),
                "sizes": {f"{arm}:{tag}": sizes[(arm, tag)][i] for arm in ARMS for tag in ("V4", "renamed")},
                "traces": traces})

    row = {"seed": seed, "names_drawn": names, "targets": len(targets),
           "size_differences": {arm: sum(a != b for a, b in zip(sizes[(arm, "V4")], sizes[(arm, "renamed")])) for arm in ARMS},
           "unsound": {f"{arm}:{tag}": unsound[(arm, tag)] for arm in ARMS for tag in ("V4", "renamed")},
           "per_target_sizes": {f"{arm}:{tag}": sizes[(arm, tag)] for arm in ARMS for tag in ("V4", "renamed")},
           "laws": {"V4": len(A["exp"].learner.laws), "renamed": len(B["exp"].learner.laws)},
           "law_digest": {"V4": A["exp"].learner.digest() if hasattr(A["exp"].learner, "digest") else None,
                          "renamed": B["exp"].learner.digest() if hasattr(B["exp"].learner, "digest") else None},
           "first_divergence": first_divergence(hist, hist_r, sup, seed) if mismatches else None,
           "mismatches": mismatches}
    return row


def main(out, n):
    if pathlib.Path(out).exists():
        raise SystemExit(f"{out} exists; receipts are written once")
    run3.configure(4)
    sup = run3.get_support()
    rows = []
    for s in range(n):
        seed = BASE_EXPOSED + 10 + s
        row = run_seed(seed, sup)
        rows.append(row)
        print({k: row[k] for k in ("seed", "names_drawn", "size_differences")}, "mismatches", len(row["mismatches"]), flush=True)
    summary = {"seeds": n, "seeds_with_mismatch": sum(1 for r in rows if r["mismatches"]),
               "size_differences_total": {arm: sum(r["size_differences"][arm] for r in rows) for arm in ARMS}}
    pathlib.Path(out).write_text(json.dumps({"stage": "exposed", "base": BASE_EXPOSED, "horizon": HORIZON,
                                             "summary": summary, "rows": rows}, indent=1, default=str) + "\n",
                                 encoding="utf-8", newline="\n")
    print(summary, flush=True)


if __name__ == "__main__":
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) > 2 else 3)
