"""WP-C / Stage 2-3 driver: developmental learner over chronological episodes, then frozen fresh evaluation.

    python -B sidecar/screens/development.py <receipt.json> <stage2|stage3>

Learner:
- C2 persistent exact semantic table (no rules). Exact: its answers are the oracle-minimal size.
- C3 the seven supplied textbook laws, applied by the normalizer (possession control).
- C4 self laws: the normalizer applies the learner's own acquired rules.
- C5 self laws + table: the persistent semantic table pruned by the same acquired rules; rebuilt on rule change.

Acquisition happens at experience checkpoints 24, 96, 192 (never before). Two sources:
- census (enumerative self-experience): unpruned census to depth K_LEARN, provenance "census";
- experience (gap experience): each target where the normalizer (C4) is not minimal and the learner's own exact
  search (C2) finds a smaller equal term yields the pair (target, exact answer). Provenance "experience".
  Gap pairs are the only experience used; target-only or already-minimal answers teach nothing.
Every rule is checked by the independent scalar evaluator before it is held.

Stage 2 (development): 3 histories of 192 ordinary tasks.
Stage 3 (fresh evaluation): 5 histories. After development the learner is frozen (no acquisition, no experience).
It is then evaluated on four fresh populations: familiar (ordinary), composed A, composed B, adverse.
Interventions on the frozen state: reset (all rules removed), ablate-experience (experience-family rules removed,
census-family kept), and a frozen-acquisition development variant (acquisition only at 24), evaluated on familiar.
"""
import json
import pathlib
import sys
import time

HERE = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE / "ad"))

from census import Census  # noqa: E402
from discovery import (  # noqa: E402
    C2Memo, C3Supplied, C4SelfLaws, C5SelfLawsTable, Ops, Oracle, acquire_mixed, solve_checked,
)
from gen import population  # noqa: E402
from terms import size  # noqa: E402

CHECKPOINTS = (24, 96, 192)
STAGE2_SEEDS = [2101, 2102, 2103]
STAGE3_HISTORY_SEEDS = [3001, 3002, 3003, 3004, 3005]
EVAL_KINDS = {"familiar": "ordinary", "composed_A": "composed", "composed_B": "composed", "adverse": "adverse"}


def eval_seeds(h):
    """Fresh evaluation populations per history. Distinct from every development stream."""
    base = 4000 + h * 10
    return {"familiar": base + 1, "composed_A": base + 2, "composed_B": base + 3, "adverse": base + 4}


class Learner:
    def __init__(self, oracle, acquire_at=CHECKPOINTS):
        self.oracle = oracle
        self.ws, self.sig = oracle.ws, oracle.sig
        self.acquire_at = set(acquire_at)
        self.acq = Census(4, semantic=False)
        self.acq_ops = Ops()
        self.rules = []
        self.rule_source = {}
        self.pairs = []
        self.c2 = C2Memo()
        self.c3 = C3Supplied()
        self.c4 = C4SelfLaws()
        self.c5 = C5SelfLawsTable()
        self.checkpoints = []
        self.gap_pairs_total = 0

    def set_rules(self, rules):
        if len(rules) != len(self.rules):
            self.rules = list(rules)
            self.c4.rules = list(rules)
            self.c5.rebuild(rules)

    def answer(self, t, arms):
        """Runs the requested arms on one target. Returns {arm: (record, ops, output_term_or_None)}."""
        out = {}
        oracle_size = self.oracle.min_size(t)
        arm_of = {"C2": self.c2, "C3": self.c3, "C4": self.c4, "C5": self.c5}
        for name in arms:
            ops = Ops()
            rec = solve_checked(arm_of[name], t, self.ws, self.sig, ops, oracle_size)
            term = rec.pop("out")
            out[name] = (rec, ops, term)
        return out

    def develop_task(self, t):
        res = self.answer(t, ("C2", "C3", "C4", "C5"))
        c4_rec, _c4_ops, c4_out = res["C4"]
        c2_rec, _c2_ops, c2_out = res["C2"]
        if c4_rec["status"] == "answered" and c2_rec["status"] == "answered" and c4_rec["correct"] and c2_rec["correct"]:
            if size(c4_out) > size(c2_out):
                self.pairs.append((t, c2_out))
                self.gap_pairs_total += 1
        return res

    def maybe_acquire(self, n):
        if n not in self.acquire_at:
            return
        before = len(self.rules)
        rules, diag = acquire_mixed(self.acq, self.pairs, self.rules, self.ws, self.sig, self.acq_ops,
                                    f"checkpoint-{n}", self.rule_source)
        self.set_rules(rules)
        self.checkpoints.append({"at": n, "rules_before": before, "rules_after": len(self.rules), **diag,
                                 "gap_pairs_cumulative": self.gap_pairs_total,
                                 "acquisition_ops_cumulative": self.acq_ops.as_dict()})


def summarize(records):
    answered = [r for r in records if r["status"] == "answered"]
    minimal = sum(1 for r in answered if r["minimal"])
    return {
        "targets": len(records),
        "answered": len(answered),
        "incomplete": len(records) - len(answered),
        "wrong": sum(1 for r in answered if not r["correct"]),
        "minimal": minimal,
        "minimal_rate": (minimal / len(answered)) if answered else None,
        "mean_excess_size": (sum(r["size"] - r["oracle"] for r in answered) / len(answered)) if answered else None,
    }


def sum_ops(records):
    tot = Ops()
    for r in records:
        tot.constructions += r["ops"]["constructions"]
        tot.matches += r["ops"]["matches"]
        tot.checks += r["ops"]["checks"]
    return tot.as_dict()


def develop_history(oracle, seed, acquire_at=CHECKPOINTS):
    targets, dup, _attempts = population("ordinary", seed, 192, 6, 9)
    learner = Learner(oracle, acquire_at)
    per_arm = {n: [] for n in ("C2", "C3", "C4", "C5")}
    curve = []
    window_start = 0
    for n, t in enumerate(targets, start=1):
        res = learner.develop_task(t)
        for name, (rec, ops, _term) in res.items():
            per_arm[name].append({**rec, "ops": ops.as_dict()})
        learner.maybe_acquire(n)
        if n in CHECKPOINTS:
            # window = tasks since the previous checkpoint: the answers that the next acquisition learns from
            curve.append({"after_task": n, "rules": len(learner.rules), "window": [window_start + 1, n],
                          "summary": {name: summarize(per_arm[name][window_start:n]) for name in per_arm}})
            window_start = n
    return {
        "seed": seed,
        "targets": len(targets),
        "duplicates_removed": dup,
        "acquire_at": sorted(acquire_at),
        "checkpoints": learner.checkpoints,
        "learning_curve": curve,
        "development_summary": {name: summarize(per_arm[name]) for name in per_arm},
        "development_ops": {name: sum_ops(per_arm[name]) for name in per_arm},
        "acquisition_ops": learner.acq_ops.as_dict(),
        "gap_pairs": learner.gap_pairs_total,
    }, learner


def evaluate_frozen(learner, targets, arms):
    """Frozen evaluation with the learner's own state. No acquisition, no experience update."""
    records = {name: [] for name in arms}
    for t in targets:
        res = learner.answer(t, arms)
        for name, (rec, ops, _term) in res.items():
            records[name].append({**rec, "ops": ops.as_dict()})
    return records


def evaluate_intervention(oracle, learner, targets, rules):
    """Fresh C4/C5 built on a rule subset (intervention). Tables start empty, so rebuild cost is charged."""
    from discovery import C4SelfLaws as NewC4
    from discovery import C5SelfLawsTable as NewC5
    c4, c5 = NewC4(), NewC5()
    c4.rules = list(rules)
    c5.rebuild(list(rules))
    records = {"C4": [], "C5": []}
    for t in targets:
        oracle_size = oracle.min_size(t)
        for name, arm in (("C4", c4), ("C5", c5)):
            ops = Ops()
            rec = solve_checked(arm, t, learner.ws, learner.sig, ops, oracle_size)
            rec.pop("out")
            records[name].append({**rec, "ops": ops.as_dict()})
    return {name: {"summary": summarize(v), "ops": sum_ops(v), "rules": len(rules)} for name, v in records.items()}


def main(argv):
    out_path, stage = argv[1], argv[2]
    oracle = Oracle()
    started = time.perf_counter()
    result = {"stage": stage,
              "declared": {"CHECKPOINTS": list(CHECKPOINTS), "K_LEARN": 7, "C1_CAP": 20000, "ORACLE_DEPTH": 9,
                           "gap_rule": "experience pair when C4 output is larger than the exact C2 answer",
                           "redex_guard": "census only; experience rules admitted with redex left sides"}}
    if stage == "stage2":
        result["histories"] = []
        for seed in STAGE2_SEEDS:
            dev, _learner = develop_history(oracle, seed)
            result["histories"].append({"seed": seed, "development": dev})
    elif stage == "stage3":
        result["histories"] = []
        for h_index, seed in enumerate(STAGE3_HISTORY_SEEDS, start=1):
            dev, learner = develop_history(oracle, seed)
            frozen_dev, frozen_learner = develop_history(oracle, seed, acquire_at=(24,))
            ev = {}
            seeds = eval_seeds(h_index)
            for pop_name, kind in EVAL_KINDS.items():
                targets, dup, _attempts = population(kind, seeds[pop_name], 192, 6, 9)
                assert all(size(t) <= 9 for t in targets)
                main_rec = evaluate_frozen(learner, targets, ("C2", "C3", "C4", "C5"))
                ev[pop_name] = {
                    "seed": seeds[pop_name], "kind": kind, "targets": len(targets), "duplicates_removed": dup,
                    "arms": {k: summarize(v) for k, v in main_rec.items()},
                    "ops": {k: sum_ops(v) for k, v in main_rec.items()},
                }
                if pop_name == "familiar":
                    fr = evaluate_frozen(frozen_learner, targets, ("C4", "C5"))
                    ev[pop_name]["frozen_acquisition_variant"] = {k: summarize(v) for k, v in fr.items()}
                    ev[pop_name]["intervention_reset"] = evaluate_intervention(oracle, learner, targets, [])
                    ev[pop_name]["intervention_ablate_experience"] = evaluate_intervention(
                        oracle, learner, targets,
                        [r for r in learner.rules if learner.rule_source.get(r) == "census"])
            result["histories"].append({"history": h_index, "seed": seed, "development": dev,
                                        "frozen_acquisition_development": frozen_dev, "evaluation": ev})
    else:
        raise SystemExit("stage must be stage2 or stage3")
    result["elapsed_seconds_not_a_result"] = round(time.perf_counter() - started, 2)
    pathlib.Path(out_path).write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8", newline="\n")
    print("wrote", out_path, "elapsed", result["elapsed_seconds_not_a_result"])


if __name__ == "__main__":
    main(sys.argv)
