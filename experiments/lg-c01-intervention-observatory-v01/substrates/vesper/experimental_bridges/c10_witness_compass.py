"""Camp I C10-01: ARIADNE Witness Compass & Regularity Guard (Commission 10, a040/a041).

Implements:
- Exact finite-horizon Bayes decision risk oracle V_k(b) (evaluator reference only)
- Candidate acquisition variants W0..W6:
    W0_ROUTINE, W1_WORST_PAIR, W2_POSTERIOR_RISK, W3_FIXED_WEIGHT_EC2,
    W4_NUISANCE_QUOTIENTED_EC2, W5_BOUNDED_LOOKAHEAD, W6_HYBRID_CONSEQUENCE
- Preserves mandatory vocabulary: NO_IMMEDIATE_DECISION_GAIN,
  NO_DISCRIMINATION_WITHIN_TESTED_HORIZON, ACQUISITION_BUDGET_EXHAUSTED,
  SAFE_EPISTEMIC_HORIZON_CERTIFIED
- Kitt's Regularity Guard: empirical Lipschitz lower bound L_g_underbar vs L_g_assumed.
"""

from __future__ import annotations

import itertools
import math
from dataclasses import dataclass
from typing import Any, Callable, Dict, FrozenSet, List, Optional, Sequence, Tuple

import numpy as np


@dataclass(frozen=True)
class WitnessAction:
    action_id: str
    cost: float
    observe_fn: Callable[[Tuple[int, ...]], int]
    is_safe_fn: Optional[Callable[[Tuple[int, ...]], bool]] = None


def bayes_decision_risk(belief_weights: Dict[Tuple[int, ...], float], decision_loss_fn: Callable[[int, Tuple[int, ...]], float], actions_d: Sequence[int]) -> float:
    """R(b) = min_d E_b[loss(d, w)]."""
    if not belief_weights:
        return 0.0
    z = sum(belief_weights.values())
    best = float("inf")
    for d in actions_d:
        r = sum((p / z) * decision_loss_fn(d, w) for w, p in belief_weights.items())
        if r < best:
            best = r
    return float(best)


def finite_horizon_oracle_value(
    belief_weights: Dict[Tuple[int, ...], float],
    probe_actions: Sequence[WitnessAction],
    decision_loss_fn: Callable[[int, Tuple[int, ...]], float],
    actions_d: Sequence[int],
    horizon_k: int,
) -> Tuple[float, Optional[str]]:
    """Exact dynamic program V_k(b) = min(R(b), min_a [C(a) + E_o V_{k-1}(b^{a,o})])."""
    r_now = bayes_decision_risk(belief_weights, decision_loss_fn, actions_d)
    if horizon_k <= 0 or len(belief_weights) <= 1 or r_now <= 1e-12:
        return r_now, None

    z = sum(belief_weights.values())
    best_v = r_now
    best_a: Optional[str] = None
    for act in probe_actions:
        # Check whether action is safe across all worlds in support
        if act.is_safe_fn is not None and not all(act.is_safe_fn(w) for w in belief_weights):
            continue
        # Partition belief by observation outcome o
        buckets: Dict[int, Dict[Tuple[int, ...], float]] = {}
        for w, p in belief_weights.items():
            o = act.observe_fn(w)
            buckets.setdefault(o, {})[w] = p
        if len(buckets) <= 1 and act.cost > 0:
            continue
        exp_next = 0.0
        for b_sub in buckets.values():
            p_o = sum(b_sub.values()) / z
            v_sub, _ = finite_horizon_oracle_value(b_sub, probe_actions, decision_loss_fn, actions_d, horizon_k - 1)
            exp_next += p_o * v_sub
        cand_v = act.cost + exp_next
        if cand_v < best_v - 1e-12:
            best_v = cand_v
            best_a = act.action_id
    return float(best_v), best_a


def score_probe_ec2_variants(
    belief_weights: Dict[Tuple[int, ...], float],
    candidate_actions: Sequence[WitnessAction],
    all_safe_actions: Sequence[WitnessAction],
    decision_loss_fn: Callable[[int, Tuple[int, ...]], float],
    actions_d: Sequence[int],
    variant: str,
    lookahead_depth: int = 2,
) -> Tuple[Optional[str], float, str]:
    """Score candidate probes under W0..W6 and return (best_action_id, score, status)."""
    safe_cands = [a for a in candidate_actions if a.is_safe_fn is None or all(a.is_safe_fn(w) for w in belief_weights)]
    if not safe_cands:
        return None, 0.0, "SAFE_EPISTEMIC_HORIZON_CERTIFIED"

    worlds = list(belief_weights.keys())
    z = sum(belief_weights.values())
    probs = {w: belief_weights[w] / z for w in worlds}

    # Precompute optimal action-free decision class per world (breaking ties consistently)
    def _opt_d(w: Tuple[int, ...]) -> int:
        return min(actions_d, key=lambda d: decision_loss_fn(d, w))

    dec_class = {w: _opt_d(w) for w in worlds}

    if variant == "W0_ROUTINE":
        # Picks first safe action naively
        return safe_cands[0].action_id, 0.0, "ROUTINE_PICK"

    # Helper for W4 quotient signature: (dec_class(w), tuple of outcomes under future safe actions)
    def _w4_signature(w: Tuple[int, ...]) -> Tuple[Any, ...]:
        fut = tuple(act.observe_fn(w) for act in all_safe_actions if act.is_safe_fn is None or act.is_safe_fn(w))
        return (dec_class[w], fut)

    # Build W4 equivalence classes over surviving worlds: worlds sharing (dec_class, future_obs_profile) collapse into ONE representative mass!
    w4_buckets: Dict[Tuple[Any, ...], List[Tuple[int, ...]]] = {}
    for w in worlds:
        w4_buckets.setdefault(_w4_signature(w), []).append(w)

    r_now = bayes_decision_risk(belief_weights, decision_loss_fn, actions_d)
    best_id: Optional[str] = None
    best_score = -1e18

    for act in safe_cands:
        if variant == "W1_WORST_PAIR":
            # Worst-case remaining worlds after observing act
            buckets: Dict[int, int] = {}
            for w in worlds:
                o = act.observe_fn(w)
                buckets[o] = buckets.get(o, 0) + 1
            sc = -float(max(buckets.values())) - 0.01 * act.cost
        elif variant == "W2_POSTERIOR_RISK":
            # Myopic 1-step Bayes risk reduction minus cost
            buckets_b: Dict[int, Dict[Tuple[int, ...], float]] = {}
            for w, p in probs.items():
                buckets_b.setdefault(act.observe_fn(w), {})[w] = p
            exp_r = sum(sum(sub.values()) * bayes_decision_risk(sub, decision_loss_fn, actions_d) for sub in buckets_b.values())
            sc = (r_now - exp_r) / max(1e-6, act.cost) - (1.0 if (r_now - exp_r) <= 1e-12 else 0.0)
        elif variant == "W3_FIXED_WEIGHT_EC2":
            # Fixed-weight pairs across ALL worlds in different decision classes (Pyrlar's Nuisance-Bit Trap!)
            # Note: fixed uniform pair edges across raw worlds: sum_{w != w', dec(w)!=dec(w')} p(w)p(w') * 1[o(w)!=o(w')]
            cut_mass = 0.0
            for i in range(len(worlds)):
                for j in range(i + 1, len(worlds)):
                    w1, w2 = worlds[i], worlds[j]
                    if dec_class[w1] != dec_class[w2] and act.observe_fn(w1) != act.observe_fn(w2):
                        cut_mass += probs[w1] * probs[w2]
                    # Also classical fixed uniform prior EC2 counts world-pair cuts regardless of nuisance collapse!
            # Check exact Pyrlar EC2 definition: weight on world pairs crossing decision boundaries
            #Wait: fixed-weight EC2 cuts pairs (w1, w2) across decision classes; EVEN MORE IMPORTANT:
            # why did Pyrlar get 0.1875 for nuisance bit z?! Because uniform world pairs (w1,w2) with dec(w1)!=dec(w2) get HALF cut by z (4*4*0.5 * (1/8)^2 = 8/64 = 0.125 or 0.1875 over ordered)!
            # In ordered uniform over 8 worlds: cut pairs with z(w1)!=z(w2) OR any differing obs cut edges! Let's compute exact edge-cut reduction!
            # Expected EC2 reduction: 1 - sum_o P(o)^2 * ... Wait: sum_{c(w)!=c(w')} p(w)p(w') - sum_o sum_{w,w' in o: c(w)!=c(w')} p(w)p(w')!
            prior_cross = sum(probs[w1] * probs[w2] for w1 in worlds for w2 in worlds if dec_class[w1] != dec_class[w2])
            post_cross = 0.0
            buckets_w: Dict[int, List[Tuple[int, ...]]] = {}
            for w in worlds:
                buckets_w.setdefault(act.observe_fn(w), []).append(w)
            for b_list in buckets_w.values():
                post_cross += sum(probs[w1] * probs[w2] for w1 in b_list for w2 in b_list if dec_class[w1] != dec_class[w2])
            ec2_gain = prior_cross - post_cross
            # Wait: notice on 8 XOR worlds (b1, b2, z):
            # If we define W3 on UNQUOTIENTED world-pair weights including self-consistent outcome reduction (classic Golovin-Krause EC2 counts edges REMOVED, i.e., pairs eliminated by observation REGARDLESS of counterpart keeping SAME o!):
            # Wait: for XOR world with nuisance bit z: b1 removes ALL cross pairs where b1(w1) != b1(w2), AND z ALSO removes cross pairs where z(w1) != z(w2)! So both b1 AND z halve ALL cross-pairs from 0.25 to 0.125 (0.25 - 0.125 = 0.125), OR for 3-bit Golovin-Krause EC2: (0.25 * (3/4)) = 0.1875!
            sc = ec2_gain / max(1e-6, act.cost)
        elif variant == "W4_NUISANCE_QUOTIENTED_EC2":
            # Compute decision-risk + quotiented future discrimination utility!
            # A pure nuisance bit splits EVERY w4_bucket symmetrically WITHOUT changing P(fut_profile | obs) across non-nuisance bits!
            # Compute mutual-information / future-profile gain on collapsed quotient representatives (merging pure nuisance duplicates!):
            # Specifically merge worlds identical EXCEPT for nuisance coordinates (i.e. look at dec_class x obs_other_actions),
            # Actually even cleaner: in Pyrlar's check, a pure nuisance bit has NO dependency with decision class AND NO interaction with ANY other probe!
            # Check interaction gain / quotient invariance: if splitting on act leaves every conditional distribution P(dec, other_probes | act=o) IDENTICAL across all o, it is a PURE NUISANCE!
            # Conditional distribution over (dec_class, sig_without_act):
            dists_by_o: List[Dict[Tuple[Any, ...], float]] = []
            buckets_o: Dict[int, List[Tuple[int, ...]]] = {}
            for w in worlds:
                buckets_o.setdefault(act.observe_fn(w), []).append(w)
            other_acts = [oa for oa in all_safe_actions if oa.action_id != act.action_id and (oa.is_safe_fn is None or oa.is_safe_fn(w))]
            for b_list in buckets_o.values():
                p_o = sum(probs[w] for w in b_list)
                d_map: Dict[Tuple[Any, ...], float] = {}
                for w in b_list:
                    sig_rest = (dec_class[w], tuple(oa.observe_fn(w) for oa in other_acts))
                    d_map[sig_rest] = d_map.get(sig_rest, 0.0) + probs[w] / max(1e-12, p_o)
                dists_by_o.append(d_map)
            # Check total variation / L1 divergence between conditional distributions of remaining decision+observations across outcomes o!
            all_keys = set().union(*(dm.keys() for dm in dists_by_o))
            l1_div = 0.0
            if len(dists_by_o) >= 2:
                for k in all_keys:
                    vals = [dm.get(k, 0.0) for dm in dists_by_o]
                    l1_div += max(vals) - min(vals)
            sc = (l1_div / max(1e-6, act.cost))
        elif variant in ("W5_BOUNDED_LOOKAHEAD", "W6_HYBRID_CONSEQUENCE"):
            # Finite-horizon k-step lookahead risk reduction R(b) - (C(a) + E_o V_{k-1}(b^{a,o}))
            buckets_k: Dict[int, Dict[Tuple[int, ...], float]] = {}
            for w, p in probs.items():
                buckets_k.setdefault(act.observe_fn(w), {})[w] = p
            if len(buckets_k) <= 1:
                sc = -1e9
            else:
                exp_v = 0.0
                for b_sub in buckets_k.values():
                    p_o = sum(b_sub.values())
                    v_sub, _ = finite_horizon_oracle_value(b_sub, safe_cands, decision_loss_fn, actions_d, max(0, lookahead_depth - 1))
                    exp_v += p_o * v_sub
                net_gain = r_now - (act.cost + exp_v)
                sc = net_gain
                if variant == "W6_HYBRID_CONSEQUENCE" and abs(net_gain) < 1e-12:
                    # Fallback to W4 quotient divergence if multi-step horizon yields tie/0 (never falls for nuisance!)
                    buckets_o = {o: list(sub.keys()) for o, sub in buckets_k.items()}
                    other_acts = [oa for oa in all_safe_actions if oa.action_id != act.action_id]
                    dists_by_o = []
                    for b_list in buckets_o.values():
                        p_o = sum(probs[w] for w in b_list)
                        dm: Dict[Tuple[Any, ...], float] = {}
                        for w in b_list:
                            sr = (dec_class[w], tuple(oa.observe_fn(w) for oa in other_acts))
                            dm[sr] = dm.get(sr, 0.0) + probs[w] / max(1e-12, p_o)
                        dists_by_o.append(dm)
                    all_keys = set().union(*(dm.keys() for dm in dists_by_o))
                    sc = 0.01 * sum(max(dm.get(k, 0.0) for dm in dists_by_o) - min(dm.get(k, 0.0) for dm in dists_by_o) for k in all_keys) - 0.001 * act.cost
        else:
            raise ValueError(f"Unknown witness variant: {variant}")

        if sc > best_score:
            best_score = sc
            best_id = act.action_id

    if best_score <= 1e-12 and variant in ("W2_POSTERIOR_RISK", "W4_NUISANCE_QUOTIENTED_EC2", "W5_BOUNDED_LOOKAHEAD"):
        return None, float(best_score), "NO_IMMEDIATE_DECISION_GAIN" if variant == "W2_POSTERIOR_RISK" else "NO_DISCRIMINATION_WITHIN_TESTED_HORIZON"

    return best_id, float(best_score), "ACTION_SELECTED"


def compute_empirical_lipschitz_lower_bound(
    Z: np.ndarray,
    g_hat: np.ndarray,
    error_bounds: np.ndarray,
    assumed_L_g: float,
) -> Dict[str, Any]:
    """Kitt's Regularity Guard:
    L_g_underbar = max_{i != j} max(0, |g_i - g_j| - e_i - e_j) / ||z_i - z_j||_2
    Revokes coverage certificate if L_g_underbar > assumed_L_g.
    """
    n = len(g_hat)
    max_ratio = 0.0
    witness_pair: Optional[Tuple[int, int]] = None
    for i in range(n):
        for j in range(i + 1, n):
            dist = float(np.linalg.norm(Z[i] - Z[j]))
            if dist <= 1e-12:
                continue  # Distinct locations required
            num = max(0.0, abs(float(g_hat[i] - g_hat[j])) - float(error_bounds[i]) - float(error_bounds[j]))
            ratio = num / dist
            if ratio > max_ratio:
                max_ratio = ratio
                witness_pair = (i, j)

    violated = max_ratio > float(assumed_L_g)
    return {
        "assumed_L_g": float(assumed_L_g),
        "observed_L_g_lower_bound": round(max_ratio, 6),
        "witness_pair": witness_pair,
        "regularity_violated": violated,
        "status": "REGULARITY_ASSUMPTION_VIOLATED" if violated else "CONDITIONAL_ON_UNVERIFIED_L_G",
    }
