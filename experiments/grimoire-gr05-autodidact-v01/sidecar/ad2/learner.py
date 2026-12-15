"""AD-DF-02 event-driven developmental learner and its acquisition modes.

Information boundary
- public task input: the target t;
- participant-computed exact improvement: the learner's own bounded search (Improver), whose every operation is
  charged to acquisition; it is exact only for subterms whose class has a representative within its table depth;
- evaluator-only: the oracle minimum, read only by `score` to judge answers, never by any learner method.

Execution (answer) uses the law library only; it never calls the Improver. Acquisition is triggered by an
improvement gap, not by a checkpoint. Checkpoints only take immutable snapshots for measurement.
"""
import hashlib
import json
import random
import time

from census import Census, check, learn as census_learn
from terms import ATOM, binop, fmt, neg, size

from au import generalizations, independent_recheck, instance_recovers, universe, verify
from cond import learn_conditions, make_guarded, normalize_cond
from pattern import Cost, canonical, index_rules, normalize2, shrinking

ORACLE_DEPTH = 12
IMPROVER_DEPTH = 6


class Oracle2:
    """Exact minimal sizes to ORACLE_DEPTH. Evaluator-only; built once."""

    def __init__(self):
        self.census = Census(4, semantic=True)
        self.census.extend_to(ORACLE_DEPTH)
        self.sig = self.census.signature
        self.ws = self.census.ws
        self.constructions = self.census.total_constructed()

    def min_size(self, t):
        hit = self.census.best.get(self.sig(t))
        return None if hit is None else size(hit)


class Improver:
    """The learner's own bounded exact improvement search: a semantic table to `depth`, applied bottom-up (peephole).
    Exact for any subterm whose four-valued class has a representative of size <= depth. Charged to acquisition."""

    def __init__(self, depth=IMPROVER_DEPTH):
        self.depth = depth
        self.table = Census(4, semantic=True)
        self.built = False

    def improve(self, a, cost):
        if not self.built:
            cost.constructions += self.table.extend_to(self.depth)
            self.built = True
        sig, best = self.table.signature, self.table.best

        def go(t):
            if t[0] == ATOM:
                return t
            t2 = neg(go(t[1])) if t[0] == 1 else binop(t[0], go(t[1]), go(t[2]))
            cost.lookups += 1
            cost.sig_evals += 1
            b = best.get(sig(t2))
            return b if (b is not None and size(b) < size(t2)) else t2

        out = go(a)
        return out if size(out) < size(a) else None


class Mode:
    def __init__(self, name, bootstrap=None, experience=None, gen="shape", theta=1, pair="residual",
                 multirep=False, verify_universal=True, cond=False):
        self.name, self.bootstrap, self.experience, self.gen = name, bootstrap, experience, gen
        self.theta, self.pair, self.multirep, self.verify_universal, self.cond = theta, pair, multirep, verify_universal, cond

    def as_dict(self):
        return dict(self.__dict__)


MODES = {m.name: m for m in [
    Mode("census7", bootstrap=7),
    Mode("census7+whole", bootstrap=7, experience="whole", pair="raw"),
    Mode("whole", experience="whole", pair="raw"),
    Mode("au-shape", experience="au", gen="shape"),
    Mode("au-typed", experience="au", gen="typed"),
    Mode("au-shape-rec2", experience="au", gen="shape", theta=2),
    Mode("au-census", bootstrap=7, experience="au", gen="shape"),
    Mode("au-multirep", experience="au", gen="shape", multirep=True),
    Mode("au-cond", experience="au", gen="shape", cond=True),
    Mode("au-raw", experience="au", gen="shape", pair="raw"),
    Mode("au-unverified", experience="au", gen="shape", verify_universal=False),
    Mode("none"),
]}


def text(t):
    return fmt(t)


class Learner:
    def __init__(self, mode, seed=0, matched_depth=None, improver_depth=IMPROVER_DEPTH):
        self.mode = mode
        self.laws = []          # dicts: l, r, family, lineage
        self.glaws = []         # guarded laws (no universal authority)
        self.idx = index_rules([])
        self.gaps = []          # immutable gap records
        self.pool = {}          # canonical key -> candidate record
        self.rejected = {}      # canonical key -> counterexamples / condition outcome
        self.improver = Improver(improver_depth)
        self.acq, self.run = Cost(), Cost()
        self.t_acq = self.t_run = 0.0
        self.rng = random.Random(seed)
        self.tasks_seen = 0
        self.stats = {"no_improvement": 0, "gaps": 0, "candidates_valid": 0, "candidates_invalid": 0,
                      "censored": 0, "adopted": 0, "subsumed": 0, "recheck_failed": 0, "unverified_adopted": 0,
                      "guarded_adopted": 0}
        depth = matched_depth if matched_depth is not None else mode.bootstrap
        if depth:
            self._census_bootstrap(depth)

    # ---- library ----
    def _rebuild(self):
        self.idx = index_rules([(x["l"], x["r"]) for x in self.laws])

    def _census_bootstrap(self, depth):
        t0 = time.process_time()
        c = Census(4, semantic=False)
        self.acq.constructions += c.extend_to(depth)
        rules, diag, added, _ = census_learn(c.levels, c.ws, key=c.signature, source="census")
        self.acq.checks += diag["scalar_checks"]
        for l, r, _src in added:
            self.laws.append({"l": l, "r": r, "family": "census", "lineage": {"census_depth": depth}})
        self._rebuild()
        self.t_acq += time.process_time() - t0

    def snapshot(self):
        keys = sorted(f"{text(x['l'])} -> {text(x['r'])}" for x in self.laws)
        return {"laws": len(self.laws), "guarded": len(self.glaws),
                "digest": hashlib.sha256("\n".join(keys).encode()).hexdigest()[:16],
                "families": _count(x["family"] for x in self.laws)}

    # ---- execution ----
    def answer(self, t):
        t0 = time.process_time()
        if self.glaws:
            applied = []
            a = normalize_cond(t, self.idx, [g for g in self.glaws], self.run, applied)
        else:
            a = normalize2(t, self.idx, self.run)
        self.t_run += time.process_time() - t0
        return a

    # ---- acquisition ----
    def learn_from(self, t, a):
        m = self.mode
        if m.experience is None:
            return
        t0 = time.process_time()
        self.tasks_seen += 1
        imp = self.improver.improve(a, self.acq)
        if imp is None:
            self.stats["no_improvement"] += 1
            self.t_acq += time.process_time() - t0
            return
        uws, _ = universe()
        self.acq.checks += len(uws)
        if not check(a, imp, uws):
            raise AssertionError("improver returned an inequivalent term")
        gid = len(self.gaps)
        self.gaps.append({"id": gid, "task": text(t), "answer": text(a), "improved": text(imp), "at_task": self.tasks_seen})
        self.stats["gaps"] += 1
        reps_l = [t] if m.pair == "raw" else [a]
        if m.multirep and a != t:
            reps_l = [a, t]
        touched = []
        for l in reps_l:
            for L, R, info in generalizations(l, imp, "whole" if m.experience == "whole" else m.gen, self.acq):
                key = (L, R)
                rec = self.pool.get(key)
                if rec is None:
                    rec = self._evaluate_candidate(L, R, l, imp, info, gid)
                    self.pool[key] = rec
                rec["support"].add(gid)
                touched.append(key)
        self._adopt(touched, gid)
        self.t_acq += time.process_time() - t0

    def _evaluate_candidate(self, L, R, l, r, info, gid):
        rec = {"status": None, "support": set(), "adopted": False, "info": info, "first_gap": gid}
        if not instance_recovers(L, R, l, r):
            rec["status"] = "no-instance-recovery"
            return rec
        if not self.mode.verify_universal:
            rec["status"] = "unverified"
            return rec
        v = verify(L, R, self.acq)
        if v["status"] == "censored":
            self.stats["censored"] += 1
            rec["status"] = "censored"
        elif v["status"] == "valid":
            ok, why = independent_recheck(L, R, self.acq, self.rng, samples=4)
            if ok:
                rec["status"] = "valid"
                self.stats["candidates_valid"] += 1
            else:
                rec["status"] = "recheck-failed"
                self.stats["recheck_failed"] += 1
        else:
            rec["status"] = "invalid"
            rec["counterexamples"] = v["counterexamples"]
            self.stats["candidates_invalid"] += 1
            self.rejected[(L, R)] = {"counterexamples": v["counterexamples"], "equal_worlds": v["equal_worlds"],
                                     "worlds": v["worlds"], "first_gap": gid}
            if self.mode.cond and v["k"] <= 4 and len(self.glaws) < 400:
                self._condition(L, R, v)
        return rec

    def _condition(self, L, R, v):
        cond = learn_conditions(L, R, v["eq_mask"], self.acq)
        if cond.get("status") != "ok":
            return
        for g in ("G1", "G2"):  # counterexample-only grammars; G3 reads the domain and is never adopted
            c = cond[g]
            if c.get("admissible"):
                self.glaws.append(make_guarded(L, R, g, c["bits"]))
                self.stats["guarded_adopted"] += 1
                self.rejected[(L, R)]["guard"] = {"grammar": g, "coverage": c["coverage"], "worlds": c["guard_worlds"]}
                return

    def _adopt(self, touched, gid):
        m = self.mode
        order = sorted(set(touched), key=lambda k: (size(k[0]), size(k[1]), k))
        for key in order:
            rec = self.pool[key]
            if rec["adopted"] or rec["status"] not in ("valid", "unverified") or len(rec["support"]) < m.theta:
                continue
            L, R = key
            if not shrinking(L, R):
                continue
            nf = normalize2(L, self.idx, self.acq)
            if size(nf) <= size(R):
                rec["adopted"] = True
                self.stats["subsumed"] += 1
                continue
            self.laws.append({"l": L, "r": R, "family": f"experience-{m.name}",
                              "lineage": {"gaps": sorted(rec["support"]), "first_gap": rec["first_gap"], **rec["info"],
                                          "residual_pair": m.pair == "residual", "status": rec["status"],
                                          "adopted_at_gap": gid}})
            if rec["status"] == "unverified":
                self.stats["unverified_adopted"] += 1
            rec["adopted"] = True
            self.stats["adopted"] += 1
            self._rebuild()


def _count(it):
    out = {}
    for x in it:
        out[x] = out.get(x, 0) + 1
    return out


def score(learner, t, a, oracle, ws):
    """Evaluator-side scoring: equivalence by the scalar evaluator, minimality against the oracle."""
    ok = check(t, a, ws)
    return {"correct": ok, "minimal": ok and size(a) == oracle.min_size(t), "size": size(a), "oracle": oracle.min_size(t)}


def develop(learner, targets, oracle, snapshots=(), learn=True):
    """Prequential development: answer, score, then acquire from the experience. Returns online records and
    immutable snapshots taken at the given task counts (measurement only; they trigger nothing)."""
    records, snaps, last = [], {}, 0
    for n, t in enumerate(targets, start=1):
        a = learner.answer(t)
        records.append(score(learner, t, a, oracle, oracle.ws))
        if learn:
            learner.learn_from(t, a)
        if n in snapshots:
            snaps[n] = {**learner.snapshot(), "acq": learner.acq.as_dict(), "run": learner.run.as_dict(),
                        "acq_seconds": round(learner.t_acq, 3), "run_seconds": round(learner.t_run, 3),
                        "window": [last + 1, n], "window_minimal": _rate(records[last:n])}
            last = n
    return records, snaps


def _rate(recs):
    return sum(r["minimal"] for r in recs) / len(recs) if recs else None


def evaluate_frozen(learner, targets, oracle):
    """Frozen evaluation: library only, no acquisition, no improver."""
    recs = []
    before = learner.run.as_dict()
    for t in targets:
        a = learner.answer(t)
        recs.append(score(learner, t, a, oracle, oracle.ws))
    after = learner.run.as_dict()
    answered = len(recs)
    return {"targets": answered, "wrong": sum(not r["correct"] for r in recs),
            "minimal": sum(r["minimal"] for r in recs), "minimal_rate": _rate(recs),
            "mean_excess": sum(r["size"] - r["oracle"] for r in recs if r["correct"]) / max(1, answered),
            "run_cost": {k: after[k] - before[k] for k in after}}
