"""AD-DF-04 F2 diagnosis on exposed seeds: reproduces one rename-control seed of the AD-DF-03 code (frozen ad3 modules,
read only) and, for every target whose size differs between the 4-name and the renamed history, prints

  - the first learning step at which the two learners' law sets stop corresponding under the renaming;
  - the law-application traces of the mismatched target in both final libraries (exp and census arms).

    python -B sidecar/ad4/diagnose_f2.py <base> <seed> [<out.json>]

base is the stage base used by rename_control (exposed 9400). Nothing is written except the optional out.json.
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
from canon4 import canon_rule  # noqa: E402
from learner3 import M3, Learner3  # noqa: E402
from pattern import Cost, rebuild  # noqa: E402
from run3 import Library, flat, run_arm  # noqa: E402
from trace4 import _show, normalize_logged  # noqa: E402
from terms import size, substitute  # noqa: E402


def canonical_law_multiset(laws):
    """Renaming-invariant identity of the learner's laws: canonical forms, as a sorted list."""
    return sorted(repr(canon_rule(x["l"], x["r"])[0]) for x in laws)


def lockstep_first_divergence(hist, hist_r, sup, seed):
    """Learns both streams step by step; returns the first step where the canonical law sets differ, with the gap."""
    E = Learner3(M3["exp"], sup, seed=seed)
    R = Learner3(M3["exp"], sup, seed=seed)
    for n, (t, tr) in enumerate(zip(hist, hist_r), start=1):
        before_gaps = len(E.gaps), len(R.gaps)
        E.step(t)
        R.step(tr)
        a = canonical_law_multiset(E.laws)
        b = canonical_law_multiset(R.laws)
        if a != b:
            new_gaps = {"V4": E.gaps[before_gaps[0]:], "renamed": R.gaps[before_gaps[1]:]}
            return {"step": n, "task": _show(t), "task_renamed": _show(tr), "gaps_V4": len(E.gaps), "gaps_renamed": len(R.gaps),
                    "gap_steps_before": before_gaps, "laws_V4": len(E.laws), "laws_renamed": len(R.laws),
                    "gap_records_at_step": {k: [{"residual": g["residual"], "improved": g["improved"]} for g in v]
                                            for k, v in new_gaps.items()},
                    "only_V4": sorted(set(a) - set(b))[:5], "only_renamed": sorted(set(b) - set(a))[:5]}
    return None


def main(base, seed, out=None):
    run3.configure(4)
    sup = run3.get_support()
    tests = run3.make_tests(base, 30)
    res4 = run3.census_resistant(base + 99, 40, sup)
    hist = run3.make_history("gaprich", seed, 240)
    rng = random.Random(seed)
    names = rng.sample(range(12), 4)
    mp = {i: names[i] for i in range(4)}
    inv = {v: k for k, v in mp.items()}
    ren = lambda t: rebuild(t, mp)  # noqa: E731
    hist_r = [ren(t) for t in hist]
    tests_r = {f: [ren(t) for t in ts] for f, ts in tests.items()}
    res_r = [ren(t) for t in res4]
    divergence = lockstep_first_divergence(hist, hist_r, sup, seed)

    targets = flat(tests) + [("resistant", t) for t in res4]
    targets_r = flat(tests_r) + [("resistant", t) for t in res_r]
    arms = {}
    for tag, H, T in (("V4", hist, targets), ("V12-renamed", hist_r, targets_r)):
        E = Learner3(M3["exp"], sup, seed=seed)
        for t in H:
            E.step(t)
        C = Learner3(M3["census"], sup)
        arms[tag] = {"exp": Library(E.library(), sup), "census": Library(C.library(), sup), "targets": T,
                     "learner": E}
    mismatches = []
    per = {}
    for name in ("exp", "census"):
        s4 = run_arm(arms["V4"][name], targets)["sizes"]
        sr = run_arm(arms["V12-renamed"][name], targets_r)["sizes"]
        per[name] = (s4, sr)
    for i, (f, t) in enumerate(targets):
        if per["exp"][0][i] != per["exp"][1][i] or per["census"][0][i] != per["census"][1][i]:
            entry = {"index": i, "family": f, "target": _show(t), "target_renamed": _show(targets_r[i][1]),
                     "sizes_V4": {"exp": per["exp"][0][i], "census": per["census"][0][i]},
                     "sizes_renamed": {"exp": per["exp"][1][i], "census": per["census"][1][i]}}
            traces = {}
            for tag, T in (("V4", t), ("V12-renamed", targets_r[i][1])):
                for name in ("exp", "census"):
                    log = []
                    lib = arms[tag][name].learner
                    law_ids = {(x["l"], x["r"]): k for k, x in enumerate(lib.laws)}
                    normalize_logged(T, lib.idx, Cost(), log, law_ids)
                    traces[f"{tag}:{name}"] = log
            entry["traces"] = traces
            mismatches.append(entry)
    result = {"base": base, "seed": seed, "names_drawn": names, "lockstep_first_divergence": divergence,
              "mismatches": mismatches, "targets": len(targets)}
    if out:
        pathlib.Path(out).write_text(json.dumps(result, indent=1, default=str) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({k: v for k, v in result.items() if k != "mismatches"}, indent=1, default=str))
    for m in mismatches:
        print(json.dumps({k: v for k, v in m.items() if k != "traces"}, indent=1, default=str))
        for k, log in m["traces"].items():
            print(k, "applications:", len(log))
            for rec in log:
                print("   ", rec)
    return result


if __name__ == "__main__":
    main(int(sys.argv[1]), int(sys.argv[2]), sys.argv[3] if len(sys.argv) > 3 else None)
