"""AD-DF-03 experiment core: populations at an ambient vocabulary, arms, paired scoring, causal replay, snapshots.

Scoring (frozen in the contract): for comparator B, paired mean of size(B output) - size(experience output) over all
assigned targets; positive favours experience. Unsound arms are flagged and excluded from advantage claims. The unit of
replication is the independent history.
"""
import json
import os
import random
import statistics
import sys
import time
import pathlib

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

import gen2  # noqa: E402
from gen2 import FAMILIES3, family_population, mixed_population  # noqa: E402
from learner3 import BUDGET_KEYS, M3, Learner3, normalize_traced  # noqa: E402
from pattern import Cost, normalize2  # noqa: E402
from support import LocalSupport, evaluator_equivalent  # noqa: E402
from terms import size  # noqa: E402
import proc  # noqa: E402

HISTORY_KINDS = {"abs": ("abs",), "dist": ("dist",), "dem": ("dem",), "mixed": ("abs", "dist", "dem", "neutral")}
HIST_LO, HIST_HI = 8, 10
TEST_LO, TEST_HI = 8, 12
SNAP_POINTS = (30, 60, 120, 240, 480)
_SUPPORT = {}


def get_support():
    if "s" not in _SUPPORT:
        t0 = time.process_time()
        _SUPPORT["s"] = LocalSupport(8)
        _SUPPORT["build_seconds"] = time.process_time() - t0
    return _SUPPORT["s"]


def configure(V):
    """Ambient vocabulary V. Class-uniqueness inside a population uses ambient-independent local class keys."""
    gen2.configure(V)
    sup = get_support()
    gen2._SIG = sup.class_key


GAPRICH_FAMILIES = ("rand4", "neutral", "repeat", "dist", "mislead")
NATURAL_FAMILIES = ("rand4", "neutral", "repeat")


def gap_rich(seed, n, support, families=GAPRICH_FAMILIES, lo=HIST_LO, hi=HIST_HI):
    """Curriculum filter (generator side): tasks whose census normal form a local exact lookup can still shrink.
    Used for histories only; never for the main test denominator."""
    from learner3 import Learner3 as _L
    base_l = _L(M3["census"], support)
    rng = random.Random(seed)
    seen, out, tries = set(), [], 0
    while len(out) < n and tries < 150_000:
        tries += 1
        f = families[tries % len(families)]
        t = gen2.make_task(rng, f, lo, hi)
        k = support.class_key(t)
        if k in seen:
            continue
        a = normalize2(t, base_l.idx, Cost())
        if support.improve(a) is None:
            continue
        seen.add(k)
        out.append(t)
    return out, tries


def resistant_family(seed, count, support, family):
    """Generator-side census-resistant targets of one family (reported separately, never a main denominator)."""
    from learner3 import Learner3 as _L
    base_l = _L(M3["census"], support)
    rng = random.Random(seed)
    seen, out, tries = set(), [], 0
    while len(out) < count and tries < 200_000:
        tries += 1
        t = gen2.make_task(rng, family, TEST_LO, TEST_HI)
        a = normalize2(t, base_l.idx, Cost())
        if support.improve(a) is None:
            continue
        k = support.class_key(t)
        if k in seen:
            continue
        seen.add(k)
        out.append(t)
    return out


def make_history(kind, seed, n):
    if kind.startswith("gr:"):
        return gap_rich(seed, n, get_support(), families=(kind[3:],))[0]
    if kind == "gaprich":
        return gap_rich(seed, n, get_support())[0]
    if kind == "natural":
        return mixed_population(NATURAL_FAMILIES, seed, n, HIST_LO, HIST_HI)
    fams = HISTORY_KINDS[kind]
    if len(fams) > 1:
        return mixed_population(fams, seed, n, HIST_LO, HIST_HI)
    return family_population(fams[0], seed, n, HIST_LO, HIST_HI)[0]


def make_tests(base, per_family=40, families=FAMILIES3):
    out = {}
    for i, f in enumerate(families):
        out[f] = family_population(f, base + 10 * i, per_family, TEST_LO, TEST_HI)[0]
    return out


def census_resistant(base, count, support):
    """Generator-side: random terms whose census normal form a local exact lookup can still beat. Reported separately."""
    base_l = Learner3(M3["census"], support)
    rng = random.Random(base)
    seen, out = set(), []
    tries = 0
    while len(out) < count and tries < 20000:
        tries += 1
        t = gen2.make_task(rng, "rand4", TEST_LO, TEST_HI)
        a = normalize2(t, base_l.idx, Cost())
        if support.improve(a) is None:
            continue
        k = support.class_key(t)
        if k in seen:
            continue
        seen.add(k)
        out.append(t)
    return out


def flat(tests):
    return [(f, t) for f, ts in tests.items() for t in ts]


# ---- execution arms ------------------------------------------------------------------------------------------------
class Library:
    """Execution-time library arm: normalise with a fixed library; optionally spend the local improver at inference."""

    def __init__(self, learner, support, inference=False, name=None):
        self.learner, self.support, self.inference = learner, support, inference
        self.name = name or learner.name
        self.cost = Cost()
        self.cpu = 0.0

    def answer(self, t):
        t0 = time.perf_counter()
        a = normalize2(t, self.learner.idx, self.cost)
        if self.inference:
            for _ in range(4):
                b = self.support.improve(a, self.cost)
                if b is None:
                    break
                a = normalize2(b, self.learner.idx, self.cost)
        self.cpu += time.perf_counter() - t0
        return a


def run_arm(arm, targets, rng_seed=1):
    rng = random.Random(rng_seed)
    sizes, sound, per_family = [], 0, {}
    for f, t in targets:
        a = arm.answer(t)
        ok = evaluator_equivalent(t, a, rng, samples=64)
        sound += ok
        s = size(a) if ok else size(t)         # unsound answers are replaced by the unchanged input and flagged
        sizes.append(s)
        per_family.setdefault(f, []).append(s)
    return {"sizes": sizes, "sound": sound, "targets": len(targets), "unsound": len(targets) - sound,
            "mean_size": sum(sizes) / len(sizes), "run_cost": arm.cost.as_dict(), "run_cpu": round(arm.cpu, 4),
            "per_family": {f: round(sum(v) / len(v), 3) for f, v in per_family.items()}}


def paired(b, e, targets):
    d = [sb - se for sb, se in zip(b["sizes"], e["sizes"])]
    by = {}
    for (f, _t), x in zip(targets, d):
        by.setdefault(f, []).append(x)
    return {"mean": sum(d) / len(d), "gains": sum(x > 0 for x in d), "regressions": sum(x < 0 for x in d),
            "ties": sum(x == 0 for x in d), "per_family": {f: round(sum(v) / len(v), 3) for f, v in by.items()}}


def append_row(path, row):
    """Durable per-unit record, so an interrupted or capped run keeps what it finished."""
    with open(path, "a", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(row, default=str) + "\n")
        f.flush()
        os.fsync(f.fileno())


# ---- development ---------------------------------------------------------------------------------------------------
def develop(learner, tasks, start=0, snap_dir=None, tag="", points=SNAP_POINTS, t_start=None, extra=None):
    """Feeds tasks[start:] one by one; atomic snapshots at the declared points. Returns snapshot summaries."""
    t_start = t_start or time.perf_counter()
    summ = {}
    for n in range(start + 1, len(tasks) + 1):
        learner.step(tasks[n - 1])
        if n in points:
            row = {"tasks": n, "laws": len(learner.laws), "gaps": len(learner.gaps), "acq": learner.acq.as_dict(),
                   "cpu_acq": round(learner.cpu_acq, 3), **proc.stats(t_start), "stopped_by_budget": learner.stopped_by_budget,
                   "digest": learner.digest()}
            summ[n] = row
            if snap_dir:
                learner.save(pathlib.Path(snap_dir) / f"{tag}-n{n}.pkl", extra={"summary": row, **(extra or {})})
    return summ


def budget_of(learner):
    return {k: getattr(learner.acq, k) for k in BUDGET_KEYS}


def second_generation(learner):
    """Law ids adopted from gaps whose residual was shaped by an earlier learned (non-census) law."""
    census_n = len(learner.census_laws())
    ids = {}
    for i, x in enumerate(learner.laws):
        if x["family"] == "census":
            continue
        parents = x["lineage"].get("parent_rewrites_of_gap", [])
        ids[i] = any(p >= census_n for p in parents)
    return ids
