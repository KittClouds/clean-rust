"""AD-DF-03 learner: residual experience with a local-support exact improver, ambient-independent.

Differences from the AD-DF-02 learner (which is imported and reused, not modified):
- the improver is `LocalSupport` (exact within size 8 for any ambient vocabulary; all operations charged to acquisition);
- gaps are built from a *traced* normal form, recording the parent rewrite ids; a `gap_uses_learned` switch builds later
  gaps with the starting census only (acquisition-time causality test) while the learned laws still enter the library;
- a learning budget caps counted operations (candidates, checks, lookups); learning stops, never silently, when reached;
- atomic, resumable snapshots (pickle written to a temp file then renamed) hold everything needed to continue: laws with
  lineage, gaps (raw and residual terms, parent rewrite ids), the candidate pool with counterexamples, rejected records,
  counters, cumulative CPU and the random state.
"""
import os
import pickle
import random
import sys
import time
import pathlib

HERE = pathlib.Path(__file__).resolve().parents[1]
for sub in ("ad", "ad2", "ad3"):
    p = str(HERE / sub)
    if p not in sys.path:
        sys.path.insert(0, p)

from census import Census, learn as census_learn  # noqa: E402
from terms import ATOM, NOT, binop, fmt, neg, size, substitute  # noqa: E402

import learner as L2  # noqa: E402
from au import generalizations  # noqa: E402
from learner import MODES, Learner, Mode  # noqa: E402
from pattern import Cost, index_rules, matches2  # noqa: E402
from support import LocalSupport  # noqa: E402

M3 = {m.name: m for m in [
    Mode("census", bootstrap=7),
    Mode("exp", bootstrap=7, experience="au", gen="shape"),                    # census + residual experience (E1)
    Mode("exp-whole", bootstrap=7, experience="whole", pair="raw"),            # diagnostic: whole-pair lifting
    Mode("exp-raw", bootstrap=7, experience="au", gen="shape", pair="raw"),    # diagnostic: raw-pair learning
    Mode("exp-nocensus", experience="au", gen="shape"),                        # diagnostic: no starting census
    Mode("exp-guarded", bootstrap=7, experience="au", gen="shape", cond=True),  # separate: guarded laws
    Mode("exp-rec2", bootstrap=7, experience="au", gen="shape", theta=2),
]}

BUDGET_KEYS = ("candidates", "checks", "lookups")


def normalize_traced(t, idx, ids, cost, fired):
    if t[0] == ATOM:
        return t
    if t[0] == NOT:
        t = neg(normalize_traced(t[1], idx, ids, cost, fired))
    else:
        t = binop(t[0], normalize_traced(t[1], idx, ids, cost, fired), normalize_traced(t[2], idx, ids, cost, fired))
    for l, r in idx.get(t[0], ()):
        if size(l) > size(t):
            continue
        cost.matches += 1
        for env in matches2(l, t, {}):
            fired.append(ids[(l, r)])
            return normalize_traced(substitute(r, env), idx, ids, cost, fired)
    return t


class Learner3(Learner):
    def __init__(self, mode, support, seed=0, gap_uses_learned=True, budget=None, name=None):
        self.law_ids = {}
        super().__init__(mode, seed=seed)
        self.name = name or mode.name
        self.support = support
        self.gap_uses_learned = gap_uses_learned
        self.budget = budget            # dict of caps over BUDGET_KEYS, or None
        self.stopped_by_budget = None
        self.law_ids = {(x["l"], x["r"]): i for i, x in enumerate(self.laws)}
        self._census_idx = index_rules([(x["l"], x["r"]) for x in self.laws if x["family"] == "census"])
        self.cpu_acq = 0.0
        self.support_base = dict(support.counters)

    # -- library -----------------------------------------------------------------------------
    def _rebuild(self):
        super()._rebuild()
        for i, x in enumerate(self.laws):
            self.law_ids.setdefault((x["l"], x["r"]), i)

    def census_laws(self):
        return [x for x in self.laws if x["family"] == "census"]

    def library(self, drop=lambda x: False):
        """A fresh no-learning learner holding the (filtered) library, for execution-time evaluation."""
        e = Learner3(M3["census"].__class__("lib"), self.support, name="lib")
        e.laws = [dict(x) for x in self.laws if not drop(x)]
        e.glaws = list(self.glaws)
        e._rebuild()
        return e

    # -- acquisition -------------------------------------------------------------------------
    def over_budget(self):
        if self.budget is None:
            return False
        for k in BUDGET_KEYS:
            if getattr(self.acq, k) >= self.budget[k]:
                self.stopped_by_budget = k
                return True
        return False

    def step(self, t):
        """One experience: build the gap (if any) and acquire from it. Execution never calls the improver."""
        if self.mode.experience is None or self.stopped_by_budget:
            return None
        if self.over_budget():
            return None
        t0 = time.perf_counter()
        fired = []
        if self.gap_uses_learned:
            a = normalize_traced(t, self.idx, self.law_ids, self.acq, fired)
        else:
            a = normalize_traced(t, self._census_idx, self.law_ids, self.acq, fired)
        self.tasks_seen += 1
        imp = self.support.improve(a, self.acq)
        if imp is None:
            self.stats["no_improvement"] += 1
            self.cpu_acq += time.perf_counter() - t0
            self.t_acq = self.cpu_acq
            return None
        gid = len(self.gaps)
        self.gaps.append({"id": gid, "at_task": self.tasks_seen, "raw": fmt(t), "residual": fmt(a), "improved": fmt(imp),
                          "parent_rewrites": sorted(set(fired)), "raw_size": size(t), "residual_size": size(a),
                          "improved_size": size(imp)})
        self.stats["gaps"] += 1
        m = self.mode
        reps = [t] if m.pair == "raw" else [a]
        touched = []
        for l in reps:
            for Lh, Rh, info in generalizations(l, imp, "whole" if m.experience == "whole" else m.gen, self.acq):
                key = (Lh, Rh)
                rec = self.pool.get(key)
                if rec is None:
                    rec = self._evaluate_candidate(Lh, Rh, l, imp, info, gid)
                    self.pool[key] = rec
                rec["support"].add(gid)
                touched.append(key)
        n0 = len(self.laws)
        self._adopt(touched, gid)
        for x in self.laws[n0:]:
            x["lineage"]["parent_rewrites_of_gap"] = self.gaps[gid]["parent_rewrites"]
        self.cpu_acq += time.perf_counter() - t0
        self.t_acq = self.cpu_acq
        return gid

    # -- snapshots ---------------------------------------------------------------------------
    def state(self):
        return {"name": self.name, "mode": self.mode.as_dict(), "laws": self.laws, "glaws": self.glaws,
                "gaps": self.gaps, "pool": self.pool, "rejected": self.rejected, "stats": self.stats,
                "acq": self.acq.as_dict(), "run": self.run.as_dict(), "cpu_acq": self.cpu_acq,
                "tasks_seen": self.tasks_seen, "rng": self.rng.getstate(), "budget": self.budget,
                "stopped_by_budget": self.stopped_by_budget, "gap_uses_learned": self.gap_uses_learned,
                "support_counters": dict(self.support.counters), "support_base": self.support_base}

    def save(self, path, extra=None):
        data = self.state()
        data["extra"] = extra or {}
        tmp = str(path) + ".tmp"
        with open(tmp, "wb") as f:
            pickle.dump(data, f, protocol=4)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp, path)

    @classmethod
    def load(cls, path, support):
        with open(path, "rb") as f:
            d = pickle.load(f)
        mode = Mode(**{k: v for k, v in d["mode"].items()})
        self = cls(mode, support, gap_uses_learned=d["gap_uses_learned"], budget=d["budget"], name=d["name"])
        self.laws, self.glaws, self.gaps, self.pool, self.rejected = d["laws"], d["glaws"], d["gaps"], d["pool"], d["rejected"]
        self.stats = d["stats"]
        for k, v in d["acq"].items():
            setattr(self.acq, k, v)
        for k, v in d["run"].items():
            setattr(self.run, k, v)
        self.cpu_acq, self.tasks_seen = d["cpu_acq"], d["tasks_seen"]
        self.rng.setstate(d["rng"])
        self.stopped_by_budget = d["stopped_by_budget"]
        self.law_ids = {}
        self._rebuild()
        self.support.counters.update(d["support_counters"])
        return self, d["extra"]

    def digest(self):
        import hashlib
        keys = sorted(f"{fmt(x['l'])}->{fmt(x['r'])}" for x in self.laws)
        return hashlib.sha256("\n".join(keys).encode()).hexdigest()[:16]
