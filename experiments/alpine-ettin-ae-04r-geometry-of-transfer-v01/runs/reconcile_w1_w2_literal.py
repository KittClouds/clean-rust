"""Reconciliation 01: literal W1 and W2 (AE-04R brief section 9), plus the engine-capability inspection.

The first AE-04R witness run (runs/witnesses_w1_w5.py) searched a family of identification problems for
numbers that matched the expected values. That is not the witness the brief defines: W1 and W2 are
capability-acquisition problems with constructive state transitions. This script implements them as
written, verifies each value by two independent code paths (backward recursion and exhaustive policy-tree
enumeration), and records why the predecessor engine cannot express them.
The earlier witness manifest is left unchanged.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import hashlib  # noqa: E402
import inspect  # noqa: E402
import json  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
PRED = ROOT.parent / "alpine-ettin-ae-04-geometry-of-foresight-v01"
MAN = ROOT / "manifests"
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(PRED))
from ae04 import exact as X  # noqa: E402
from ae04r import constructive as C  # noqa: E402


def s(x):
    return str(x)


# ---------- engine inspection (facts read from the predecessor source, plus a direct probe)
def inspect_engine():
    src_path = PRED / "ae04" / "exact.py"
    src = src_path.read_text(encoding="utf-8")
    ov = inspect.getsource(X.optimal_value)
    facts = {
        "fixed_latent_world": "prior is a fixed distribution over worlds; update() only conditions the joint on an observed outcome (Bayes), it never moves the world",
        "actions_at_most_once": "avail - {name} in optimal_value and greedy_policy_value: an action cannot be repeated" if "avail - {name}" in ov else "CHECK FAILED",
        "reward_is_terminal_accuracy": "terminal_accuracy(joint, target) is the only reward; there is no state-dependent acquired value",
        "no_transition_model": "Action has only `channel: world -> outcome distribution`; no successor-state field",
    }
    # Direct probe: one repeatable 'attempt' action with budget 2. The engine can use it once only, so the
    # second attempt (W1 step 3, 'retry A') and the second step of A (W2) are unreachable.
    probe = X.Problem(prior=((0, F(1, 2)), (1, F(1, 2))), target=lambda w: w,
                      actions=(X.Action("tryA", lambda w: {w: F(1)}),), budget=2)
    calls = []
    orig = X.update

    def counting_update(j, a, y):
        calls.append(a.name)
        return orig(j, a, y)

    X.update = counting_update
    try:
        X.optimal_value(probe)
    finally:
        X.update = orig
    max_uses_on_a_path = 1 if len(calls) == 2 else None  # one use, two outcomes => two update calls total
    return {"engine": "ae04.exact (AE-04 predecessor, read-only)",
            "source_sha256": hashlib.sha256(src_path.read_bytes()).hexdigest(),
            "supports_constructive_state_transitions": False,
            "facts": facts,
            "probe": {"setup": "single action 'tryA', budget 2", "update_calls": len(calls),
                      "max_uses_of_tryA_on_any_path": max_uses_on_a_path},
            "also_checked": "ae04r.tabular.build_table has the same structure (avail - {name}, terminal_accuracy reward)",
            "consequence": "Literal W1 and W2 are Implementation blocked in ae04.exact. They are implemented in ae04r/constructive.py, a separate minimal exact engine (repeatable actions, state transitions, state-dependent reward, shared hard budget)."}


# ---------- W1 literal
def w1():
    A = C.Component("A", 0, {"attempt": lambda x: ((F(1, 2), 1), (F(1, 2), x)) if x == 0 else ((F(1), 1),)},
                    lambda x: F(1) if x == 1 else F(0))
    B = C.Component("B", 0, {"acquire": lambda x: ((F(1), 1),)}, lambda x: F(2, 5) if x == 1 else F(0))
    cp = C.Composite([A, B])
    budget = 2
    fixed, alloc, fr = C.best_fixed_allocation(cp, budget)
    ol, ol_seq = C.best_open_loop(cp, budget)
    opt, _ = C.optimal(cp, budget)
    enum, n_pol, _ = C.best_by_enumeration(cp, budget)

    def brief_policy(state, left):
        a, b = state
        if left == 2:
            return (0, "attempt")
        if a == 1:
            return (1, "acquire") if b == 0 else None
        return (0, "attempt")

    stated = C.run_policy(cp, brief_policy, budget)
    expected = {"frontier_A": ["0", "1/2", "3/4"], "frontier_B": ["0", "2/5", "2/5"],
                "fixed": "9/10", "adaptive": "19/20", "delta": "1/20"}
    observed = {"frontier_A": [s(v) for v in fr[0]], "frontier_B": [s(v) for v in fr[1]],
                "fixed_allocation": s(fixed), "fixed_allocation_k": list(alloc),
                "best_open_loop_sequence_value": s(ol), "best_open_loop_sequence": [cp.label(a) for a in ol_seq],
                "adaptive_optimum_recursion": s(opt), "adaptive_optimum_policy_enumeration": s(enum),
                "policies_enumerated": n_pol, "stated_policy_value": s(stated), "delta": s(opt - fixed)}
    ok = (observed["frontier_A"] == expected["frontier_A"] and observed["frontier_B"] == expected["frontier_B"]
          and fixed == F(9, 10) and opt == F(19, 20) and enum == opt and stated == opt and ol == fixed)
    return {"id": "W1-literal", "definition": "brief section 9 W1: A succeeds w.p. 1/2 per attempt, success is permanent, value 1, repeats add nothing; B guaranteed in one experiment, value 0.4; shared hard budget 2",
            "expected": expected, "observed": observed,
            "independent_checks": ["backward recursion", "exhaustive policy-tree enumeration with forward evaluation", "the brief's stated policy evaluated directly", "fixed allocation from local frontiers and best open-loop sequence agree"],
            "status": "reproduced" if ok else "not_reproduced",
            "reading": "Exact local frontiers give 9/10; adaptive coordination over the shared budget gives 19/20. Local frontiers do not determine the optimal global adaptive allocation."}


# ---------- W2 literal
def w2():
    A = C.Component("A", 0, {"step": lambda x: ((F(1), min(x + 1, 2)),)}, lambda x: F(1) if x == 2 else F(0))
    B = C.Component("B", 0, {"act": lambda x: ((F(1), 1),)}, lambda x: F(2, 5) if x == 1 else F(0))
    cp = C.Composite([A, B])
    budget = 2
    g, trace = C.greedy_immediate(cp, budget)
    opt, _ = C.optimal(cp, budget)
    enum, n_pol, _ = C.best_by_enumeration(cp, budget)
    fr_a = C.local_frontier(A, budget)
    concave = all(fr_a[k + 1] - fr_a[k] <= fr_a[k] - fr_a[k - 1] for k in range(1, budget))
    ok = g == F(2, 5) and opt == 1 and enum == opt and trace[0]["chosen"] == "B.act"
    return {"id": "W2-literal", "definition": "brief section 9 W2: A needs two actions before yielding 1; B needs one action and yields 0.4; shared budget 2",
            "expected": {"greedy": "2/5", "optimal": "1"},
            "observed": {"greedy_immediate_reward": s(g), "greedy_trace": trace,
                         "optimal_recursion": s(opt), "optimal_policy_enumeration": s(enum), "policies_enumerated": n_pol,
                         "frontier_A": [s(v) for v in fr_a], "frontier_A_concave": concave},
            "greedy_definition": "at each step pick the action with the largest expected immediate reward gain; ties by declaration order (A before B)",
            "status": "reproduced" if ok else "not_reproduced",
            "reading": "Greedy takes B first (gain 2/5 versus 0) and cannot finish A. A's frontier 0, 0, 1 is not concave, so diminishing returns cannot be assumed."}


def main():
    out = {"schema": "ae04r.reconcile_w1_w2_literal/1", "authority": "proposed", "qualification": "HOLD",
           "supersedes_nothing": "manifests/ANALYTICAL-WITNESSES-AE04R.json is kept unchanged; its W1/W2 entries are reclassified in RECONCILIATION-AE04R-01.json",
           "engine_inspection": inspect_engine(), "witnesses": [w1(), w2()]}
    (MAN / "W1-W2-LITERAL.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print("engine constructive:", out["engine_inspection"]["supports_constructive_state_transitions"],
          out["engine_inspection"]["probe"])
    for w in out["witnesses"]:
        print(w["id"], w["status"], json.dumps({k: v for k, v in w["observed"].items() if k != "greedy_trace"}))


if __name__ == "__main__":
    main()
