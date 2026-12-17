"""Zero-value boundary (G3) and stopping-myopia witness (AE-04B/C), exact.

G3: noiseless, complete, identification of a hidden source index s in {0..n} with a
position-code design (query x returns digit x of s in base q). Adaptive optimum and best
fixed design must both equal 1 at budget h* = ceil(log_q(n+1)), so the feedback gap is 0.

Stop-myopia witness: the A2 fixture under a per-observation cost c. A one-step net-gain
greedy stopping rule takes A (gain 1/4 - c) and then stops, although B followed by C
reaches zero risk at cost 2c. The gap is reported under the cost contract only.
"""
from __future__ import annotations

import json
import math
import sys
from fractions import Fraction as F
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae04 import exact as X  # noqa: E402
from ae04.cost import greedy_stop_cost, optimal_cost_value  # noqa: E402
from verifier import enumerator as E  # noqa: E402

MAN = ROOT / "manifests"


def position_code(n, q):
    h = math.ceil(math.log(n + 1, q) - 1e-12)
    prior = tuple((s, F(1, n + 1)) for s in range(n + 1))
    actions = tuple(
        X.Action(f"Q{x}", (lambda x: (lambda s: {(s // q ** x) % q: F(1)}))(x)) for x in range(h)
    )
    return X.Problem(prior=prior, target=lambda s: s, actions=actions, budget=h), h


checks = []
g3 = []
for n, q in [(5, 2), (5, 3), (8, 2), (11, 3)]:
    prob, h = position_code(n, q)
    adaptive, _ = X.optimal_value(prob)
    names = [a.name for a in prob.actions]
    import itertools
    fixed = max(X.fixed_design_value(prob, seq) for k in range(0, h + 1)
                 for seq in itertools.permutations(names, k))
    # enumerator reference on the same fixture (independent path)
    spec = [{"name": a.name, "channel": a.channel} for a in prob.actions]
    en_adapt, _, count = E.optimal_by_enumeration(list(prob.prior), spec, prob.target, h)
    row = {"n": n, "q": q, "h_star": h, "adaptive_dp": str(adaptive), "fixed_dp": str(fixed),
           "adaptive_enum": str(en_adapt), "feedback_gap": str(adaptive - fixed), "policies_enumerated": count}
    g3.append(row)
    checks.append({"check": f"G3 n={n} q={q} feedback gap is zero", "match": adaptive - fixed == 0 and adaptive == 1,
                   "detail": row})
    checks.append({"check": f"G3 n={n} q={q} enumerator agrees with DP", "match": en_adapt == adaptive, "detail": {}})

# one fewer query cannot identify all hypotheses (exact, all deterministic fixed designs of length h-1)
for n, q in [(5, 3), (8, 2)]:
    prob, h = position_code(n, q)
    short = X.Problem(prior=prob.prior, target=prob.target, actions=prob.actions, budget=h - 1)
    best_short, _ = X.optimal_value(short)
    checks.append({"check": f"G3 n={n} q={q} budget h*-1 cannot reach accuracy 1", "match": best_short < 1,
                   "detail": {"best_short": str(best_short)}})

# stop-myopia witness on A2 (cost contract)
prior_a2 = tuple(((t, k), F(1, 4)) for t in (0, 1) for k in (0, 1))
spec_a2 = (
    ("A", lambda w: {w[0]: F(3, 4), 1 - w[0]: F(1, 4)}),
    ("B", lambda w: {w[1]: F(1)}),
    ("C", lambda w: {w[0] ^ w[1]: F(1)}),
)
witness = []
for c in [F(1, 20), F(1, 10), F(1, 5), F(1, 4)]:
    acts = tuple(X.Action(n_, ch, c) for n_, ch in spec_a2)
    prob = X.Problem(prior=prior_a2, target=lambda w: w[0], actions=acts, budget=3)
    jstar, _ = optimal_cost_value(prob)
    jg = greedy_stop_cost(prob)
    witness.append({"cost": str(c), "J_star": str(jstar), "J_greedy": str(jg), "cost_myopia": str(jg - jstar)})
checks.append({"check": "stop-myopia witness at c=1/20: greedy J = 1/4 + c = 3/10",
               "match": witness[0]["J_greedy"] == "3/10", "detail": witness[0]})
checks.append({"check": "stop-myopia witness at c=1/20: optimal J = 1/10 (B then C)",
               "match": witness[0]["J_star"] == "1/10", "detail": witness[0]})
checks.append({"check": "stop-myopia gap positive at c=1/20", "match": F(witness[0]["cost_myopia"]) > 0,
               "detail": {}})

summary = {
    "schema": "ae04.zero_value_and_stop_witness/1",
    "status": "verification_run",
    "authority": "proposed",
    "qualification": "HOLD",
    "g3_position_code": g3,
    "stop_myopia_witness_A2": witness,
    "checks": checks,
    "all_match": all(c["match"] for c in checks),
    "n_checks": len(checks),
    "n_mismatch": sum(1 for c in checks if not c["match"]),
}
(MAN / "ZERO-VALUE-AND-STOP-WITNESS.json").write_text(json.dumps(summary, indent=1, default=str), encoding="utf-8")
print("checks", len(checks), "mismatches", summary["n_mismatch"])
for row in g3:
    print(row)
print(witness)
