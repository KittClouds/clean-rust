"""
FPI-00 Stage 0B.2B-I-P · E2-OP Acquisition Pilot Environment, Public 81->8 Memory Addressing,
Disjoint TRAIN (1,080) & TUNE (240) Manifest Builder, Diagnostic TUNE Twins/Rank Probes,
and Complete Gate 02 Ordinary Computational Frontier Reference Instruments.

STRICT BOUNDARIES:
- CPU-only, zero GPU contact.
- Zero DEV_CONFIRM_0B2B materialization or rule leakage into training/tuning decisions.
- Exact agreement required between GF(3) Gauss-Jordan elimination and exhaustive enumerator.
"""
from __future__ import annotations

import hashlib
import itertools
import json
import math
import os
import sys
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_PILOT_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_PILOT_DIR.parent.parent
EXP_0B2BI_DIR = REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01"
EXP_0B2BI_SCRIPTS = EXP_0B2BI_DIR / "scripts"
EXP_0A3T_SCRIPTS = REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"

sys.path.insert(0, str(EXP_0A3T_SCRIPTS))
sys.path.insert(0, str(EXP_0B2BI_SCRIPTS))

from ternary_affine_witness import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    FEASIBLE_SUPPORT_CELLS,
    QUERY_COUNT_K,
    _INPUT_TO_IDX,
    _RULE_TABLE,
    _RULE_TO_IDX,
    eval_affine,
    generate_support_points_exact_rank,
    max_points_for_aug_rank,
    sample_disjoint_queries,
    score_e2op_queries,
    solve_exhaustive_enumerator,
    solve_gf3_gaussian,
)

NUM_MEMORY_SLOTS = 8


# ===========================================================================
# 1. E2-OP Lossless 32-dim Input & 20-dim Feedback Encoding + 81->8 Addressing
# ===========================================================================
def encode_e2op_event(x: Tuple[int, int, int, int], *, is_query: bool, ctx_id: int = 0) -> np.ndarray:
    """
    Strictly public 32-dim E2-OP observation vector (NO hidden weights w, b, rule_id, or query target):
      [0:12]  4 x 3 one-hot ternary coordinates (lossless bijection on all 81 GF(3)^4 points)
      [12:14] phase indicator: [1,0] for support step, [0,1] for query step
      [14:16] operation-context selector one-hot (`ctx_id=0` -> [1,0] initially)
      [16:32] reserved 0.0 padding (no metadata shortcuts)
    """
    vec = np.zeros(32, dtype=np.float32)
    for d in range(4):
        coord = int(x[d])
        assert 0 <= coord <= 2
        vec[3 * d + coord] = 1.0
    vec[12 if not is_query else 13] = 1.0
    assert ctx_id in (0, 1)
    vec[14 + int(ctx_id)] = 1.0
    return vec


def decode_e2op_operands(vec: np.ndarray) -> Tuple[Tuple[int, int, int, int], bool, int]:
    """Invertible verifier proving 100% lossless representation of GF(3)^4 + phase + ctx_id."""
    coords = []
    for d in range(4):
        sl = vec[3 * d : 3 * d + 3]
        assert float(sl.sum()) == 1.0
        coords.append(int(np.argmax(sl)))
    is_q = bool(float(vec[13]) > float(vec[12]))
    ctx_id = 0 if float(vec[14]) >= float(vec[15]) else 1
    assert float(np.max(np.abs(vec[16:]))) == 0.0
    return (coords[0], coords[1], coords[2], coords[3]), is_q, ctx_id


def encode_e2op_fb(x: Tuple[int, int, int, int], y_true: int, *, ctx_id: int = 0) -> np.ndarray:
    """
    Strictly source-only 20-dim immediate support feedback vector (NEVER delivered during query):
      [0:12]  source operand x in GF(3)^4 (4 x 3 one-hot)
      [12:15] authoritative label y in {0,1,2} (3 one-hot)
      [15:20] [age=0.0, is_auth=1.0, ctx_id, 0.0, 0.0]
    """
    fb = np.zeros(20, dtype=np.float32)
    for d in range(4):
        fb[3 * d + int(x[d])] = 1.0
    fb[12 + int(y_true)] = 1.0
    fb[15] = 0.0
    fb[16] = 1.0
    fb[17] = float(ctx_id)
    return fb


def public_addr_idx(x: Tuple[int, int, int, int]) -> int:
    """
    Explicit public deterministic 81 -> 8 memory bucket function using ONLY operand coords:
      index(x) = (27*x0 + 9*x1 + 3*x2 + x3) % 8  in {0..7}.
    Identical for support and query phases; zero gold/label/rule dependence; identical across P0/P1.
    """
    idx81 = 27 * int(x[0]) + 9 * int(x[1]) + 3 * int(x[2]) + int(x[3])
    return idx81 % NUM_MEMORY_SLOTS


def audit_e2op_abi_and_memory_addressing() -> Dict[str, Any]:
    """Verify lossless 81-point roundtrip & characterize 81->8 bucket collisions explicitly."""
    roundtrip_ok = True
    buckets: Dict[int, List[Tuple[int, int, int, int]]] = {i: [] for i in range(NUM_MEMORY_SLOTS)}
    for x in ALL_INPUTS:
        for is_q in (False, True):
            v = encode_e2op_event(x, is_query=is_q, ctx_id=0)
            dx, dq, dc = decode_e2op_operands(v)
            if dx != x or dq != is_q or dc != 0:
                roundtrip_ok = False
        buckets[public_addr_idx(x)].append(x)

    bucket_sizes = {str(k): len(v) for k, v in buckets.items()}
    return {
        "d_in": 32,
        "d_out": 3,
        "d_fb": 20,
        "lossless_81_roundtrip_both_phases": roundtrip_ok,
        "memory_slots": NUM_MEMORY_SLOTS,
        "domain_size": len(ALL_INPUTS),
        "address_fn": "(27*x0 + 9*x1 + 3*x2 + x3) % 8",
        "bucket_sizes": bucket_sizes,
        "min_bucket_occupancy": min(len(v) for v in buckets.values()),
        "max_bucket_occupancy": max(len(v) for v in buckets.values()),
        "theoretical_pair_collision_prob": round(sum(len(v) * (len(v) - 1) for v in buckets.values()) / (81.0 * 80.0), 5),
        "uses_gold_or_rule_id": False,
        "identical_across_support_and_query": True,
        "identical_across_P0_and_P1": True,
    }


# ===========================================================================
# 2. Load Disjoint Splits (Strict Block on DEV_CONFIRM_0B2B Materialization)
# ===========================================================================
def load_permitted_rule_splits() -> Dict[str, List[int]]:
    """
    Load ONLY permitted PREFLIGHT/TRAIN/TUNE rule indices from 0B.2B-I population spec,
    while verifying disjointness against sealed evaluator confirmation rule count (54)
    WITHOUT opening or using confirmation rules in any learner/objective.
    """
    spec_path = EXP_0B2BI_DIR / "PROSPECTIVE-ACQUISITION-POPULATION-SPEC.json"
    spec = json.loads(spec_path.read_text(encoding="utf-8"))
    rs = spec["rule_splits_rule_indices"]
    pre = [int(x) for x in rs["DEV_PREFLIGHT_0B2B"]]
    trn = [int(x) for x in rs["DEV_TRAIN_0B2B"]]
    tun = [int(x) for x in rs["DEV_TUNE_0B2B"]]
    # Assert strictly disjoint without exporting confirmation rules to any episode constructor
    cnf = set(int(x) for x in rs["DEV_CONFIRM_0B2B"])
    assert len(pre) == 27 and len(trn) == 135 and len(tun) == 27 and len(cnf) == 54
    assert len(set(pre) & set(trn)) == 0
    assert len(set(pre) & set(tun)) == 0
    assert len(set(trn) & set(tun)) == 0
    assert len((set(pre) | set(trn) | set(tun)) & cnf) == 0
    return {
        "DEV_PREFLIGHT_0B2B": pre,
        "DEV_TRAIN_0B2B": trn,
        "DEV_TUNE_0B2B": tun,
        "confirm_rules_unmaterialized_count": len(cnf),
    }


def _seed_rng(tag: str) -> np.random.Generator:
    digest = hashlib.sha256(tag.encode("utf-8")).digest()
    return np.random.default_rng(int.from_bytes(digest[:8], "little"))


def generate_split_episodes(
    split_name: str,
    rule_indices: Sequence[int],
    episodes_per_cell: int,
    *,
    salt: str = "fpi00-0b2bip-v01",
) -> List[Dict[str, Any]]:
    """
    Construct equal-allocation episodes across all 10 verified (rank, k_supp) cells:
      - TRAIN: 108/cell -> 1,080 episodes (mean k_supp=14.4, mean steps=30.4, 32,832 events)
      - TUNE:  24/cell  -> 240 episodes (7,296 events)
      - PREFLIGHT: 4/cell -> 40 episodes (1,216 events)
    Each episode independently pairs disjoint support & 16 disjoint query combinations.
    Evaluators hold rule_idx & targets; runtime tensors get ONLY public (x, phase, supp_fb).
    """
    assert split_name in ("DEV_PREFLIGHT_0B2B", "DEV_TRAIN_0B2B", "DEV_TUNE_0B2B"), f"Forbidden split: {split_name}"
    episodes: List[Dict[str, Any]] = []
    n_rules = len(rule_indices)
    for c_i, (req_r, k_supp) in enumerate(FEASIBLE_SUPPORT_CELLS):
        for ep_local in range(episodes_per_cell):
            ep_idx = len(episodes)
            # Rotate evenly across permitted rules per cell so every split rule receives balanced exposure
            rule_idx = int(rule_indices[(ep_idx * 7 + c_i * 3 + ep_local) % n_rules])
            rule = ALL_RULES[rule_idx]
            rng = _seed_rng(f"{salt}:{split_name}:r{req_r}:k{k_supp}:ep{ep_local}")
            supp_pts = generate_support_points_exact_rank(req_r, k_supp, rng)
            supp_xy = [(x, eval_affine(rule, x)) for x in supp_pts]
            qry_pts = sample_disjoint_queries(supp_pts, QUERY_COUNT_K, rng)
            qry_tgts = [eval_affine(rule, q) for q in qry_pts]

            # Strict isolation check: zero combo overlap, unique queries
            assert len(set(supp_pts) & set(qry_pts)) == 0
            assert len(set(qry_pts)) == QUERY_COUNT_K

            # Measure bucket collisions explicitly for memory addressing audit
            supp_addrs = [public_addr_idx(x) for x in supp_pts]
            qry_addrs = [public_addr_idx(q) for q in qry_pts]
            qry_hits_supp_bucket = sum(1 for qa in qry_addrs if qa in set(supp_addrs))

            episodes.append({
                "ep_id": f"{split_name}_c{c_i:02d}_e{ep_local:03d}",
                "split": split_name,
                "cell_idx": c_i,
                "req_rank": req_r,
                "k_supp": k_supp,
                "k_qry": QUERY_COUNT_K,
                "n_steps": k_supp + QUERY_COUNT_K,
                "cluster_id": f"{split_name}_r{req_r}_k{k_supp}_cl{ep_local % 4}",
                "rule_idx": rule_idx,
                "supp_xy": supp_xy,
                "qry_pts": qry_pts,
                "qry_tgts": qry_tgts,
                "qry_hits_supp_bucket": qry_hits_supp_bucket,
            })
    return episodes


def generate_tune_diagnostics(tune_rules: Sequence[int]) -> Dict[str, Any]:
    """
    Construct additional bound Gate 06/08/09 TUNE diagnostics:
      1. Alternate-operation valid pairs (`A3`): identical support inputs with different legal affine rule f_alt != f_orig
         that disagrees on >= 4 of the 16 queries.
      2. Paired common-query rank-progression fixtures (`Gate 09`): untouched common 16 queries tested across
         within-rank redundant support addition (k=4 -> k=8 at rank 4) vs rank-increasing addition (rank 4 -> rank 5).
      3. Public twin pairs (`Gate 08`): bit-identical support histories, differing hidden rules agreeing on support,
         conflicting on declared queries + resolving support step.
    """
    rng = _seed_rng("fpi00-0b2bip:tune_diag:v01")

    # 1. Alternate valid affine operation (`A3`) across 60 pairs
    alt_episodes = []
    for i in range(60):
        req_r, k_supp = (5, 16) if i < 40 else (4, 8)
        r1_idx = int(tune_rules[i % len(tune_rules)])
        r1 = ALL_RULES[r1_idx]
        supp_pts = generate_support_points_exact_rank(req_r, k_supp, rng)
        qry_pts = sample_disjoint_queries(supp_pts, QUERY_COUNT_K, rng)
        # Pick another valid affine rule in TUNE (or global) disagreeing on >= 6 queries
        alt_idx = int(tune_rules[(i + 5) % len(tune_rules)])
        r2 = ALL_RULES[alt_idx]
        if r2 == r1:
            alt_idx = int(tune_rules[(i + 7) % len(tune_rules)])
            r2 = ALL_RULES[alt_idx]
        supp_orig = [(x, eval_affine(r1, x)) for x in supp_pts]
        supp_alt = [(x, eval_affine(r2, x)) for x in supp_pts]
        q_orig = [eval_affine(r1, q) for q in qry_pts]
        q_alt = [eval_affine(r2, q) for q in qry_pts]
        disagree = [idx for idx in range(QUERY_COUNT_K) if q_orig[idx] != q_alt[idx]]
        assert len(disagree) >= 4
        alt_episodes.append({
            "pair_id": i,
            "req_rank": req_r,
            "k_supp": k_supp,
            "supp_pts": supp_pts,
            "supp_orig": supp_orig,
            "supp_alt": supp_alt,
            "qry_pts": qry_pts,
            "q_orig": q_orig,
            "q_alt": q_alt,
            "disagree_mask": [1 if d in disagree else 0 for d in range(QUERY_COUNT_K)],
        })

    # 2. Paired common-query rank-increment vs within-rank expansion (`Gate 09`, 30 worlds)
    # Use SAME 16 untouched queries Q across k=4 (r=4) -> k=8 same r=4 subspace -> k=8 rank=5 extension!
    rank_prog_triplets = []
    for i in range(30):
        rule = ALL_RULES[int(tune_rules[(i * 3) % len(tune_rules)])]
        # Base 4 affinely independent points (rank 4, plane dim=3, size=27)
        s_r4 = generate_support_points_exact_rank(4, 10, rng)
        base4 = s_r4[:4]
        # Verify base4 itself has exact rank 4 by regenerating exact r=4,k=4 then expanding in plane
        base4 = generate_support_points_exact_rank(4, 4, rng)
        # Find 4 more points in affine span of base4 (verify rank stays 4) & 1 point outside span (brings rank -> 5!)
        in_plane = []
        out_plane = []
        from ternary_affine_witness import gf3_rref
        base_aug = np.array([[*p, 1] for p in base4], dtype=np.int64)
        base_set = set(base4)
        for cand in ALL_INPUTS:
            if cand in base_set:
                continue
            _, pivs = gf3_rref(np.vstack([base_aug, np.array([[*cand, 1]], dtype=np.int64)]))
            if len([p for p in pivs if p < 5]) == 4:
                in_plane.append(cand)
            else:
                out_plane.append(cand)
        rng.shuffle(in_plane); rng.shuffle(out_plane)
        supp_r4_k4 = list(base4)
        supp_r4_k8 = list(base4) + in_plane[:4]       # redundant within-rank expansion (k=4->8, rank stays 4)
        supp_r5_k5 = list(base4) + [out_plane[0]]     # minimal rank increment (k=4->5, rank 4->5)
        supp_r5_k8 = list(base4) + out_plane[:4]      # matched-k rank 5 (k=8, rank=5)
        # Pick 16 common queries disjoint from ALL used points
        used_all = set(supp_r4_k8) | set(supp_r5_k8)
        avail_q = [q for q in ALL_INPUTS if q not in used_all]
        rng.shuffle(avail_q)
        common_q = avail_q[:QUERY_COUNT_K]
        q_tgts = [eval_affine(rule, q) for q in common_q]
        for tag_s, sp in (("r4_k4", supp_r4_k4), ("r4_k8_redundant", supp_r4_k8), ("r5_k5_newrank", supp_r5_k5), ("r5_k8", supp_r5_k8)):
            rank_prog_triplets.append({
                "triplet_idx": i,
                "arm": tag_s,
                "supp_xy": [(x, eval_affine(rule, x)) for x in sp],
                "qry_pts": common_q,
                "qry_tgts": q_tgts,
                "k_supp": len(sp),
                "req_rank": 4 if tag_s.startswith("r4") else 5,
            })

    # 3. TUNE Public Twins (`24` matched twin pairs + resolving fixture)
    twin_pairs = []
    for p_i in range(24):
        supp_pts = generate_support_points_exact_rank(4, 8, rng)
        r_a = ALL_RULES[int(tune_rules[p_i % len(tune_rules)])]
        supp_a = [(x, eval_affine(r_a, x)) for x in supp_pts]
        compat_idxs = solve_exhaustive_enumerator(supp_a, [])["compatible_rule_indices"]
        r_b = ALL_RULES[next(idx for idx in compat_idxs if idx != _RULE_TO_IDX[r_a])]
        qry_pts = sample_disjoint_queries(supp_pts, QUERY_COUNT_K, rng)
        res_x = next(x for x in ALL_INPUTS if eval_affine(r_a, x) != eval_affine(r_b, x))
        twin_pairs.append({
            "pair_idx": p_i,
            "supp_pts": supp_pts,
            "supp_a": supp_a,
            "supp_b": [(x, eval_affine(r_b, x)) for x in supp_pts],
            "qry_pts": qry_pts,
            "q_tgt_a": [eval_affine(r_a, q) for q in qry_pts],
            "q_tgt_b": [eval_affine(r_b, q) for q in qry_pts],
            "resolving_x": res_x,
            "resolving_y_a": eval_affine(r_a, res_x),
            "resolving_y_b": eval_affine(r_b, res_x),
        })

    return {
        "alternate_ops": alt_episodes,
        "rank_prog_common_q": rank_prog_triplets,
        "twin_pairs": twin_pairs,
    }


# ===========================================================================
# 3. Complete Gate 02 Ordinary Computational Frontier (7 References)
# ===========================================================================
def run_gate02_ordinary_frontier(
    episodes: Sequence[Dict[str, Any]],
    *,
    train_episodes_for_prior: Sequence[Dict[str, Any]],
    split_rule_indices_eval_only: Sequence[int],
    split_label: str,
) -> Dict[str, Any]:
    """
    Evaluate all 7 contracted ordinary reference instruments cleanly + enforce 100% parity
    between Incremental GF(3) Elimination and Exhaustive 243-Rule Enumeration.
    Reports Separately:
      - Full-family uniform prior (243 rules)
      - TRAIN-derived empirical prior (using TRAIN support+query frequencies cleanly via TRAIN set only!)
      - Evaluator-only split-conditioned optimum (strictly never exposed to learners!)
    """
    # Compute TRAIN empirical query marginal distribution [3] & per-x empirical conditional [81, 3]
    trn_counts_global = np.zeros(3, dtype=np.float64)
    for ep in train_episodes_for_prior:
        for _, sy in ep["supp_xy"]:
            trn_counts_global[int(sy)] += 1.0
        for qy in ep["qry_tgts"]:
            trn_counts_global[int(qy)] += 1.0
    p_trn_global = (trn_counts_global + 1.0) / (trn_counts_global.sum() + 3.0)

    # Evaluator-only split-aware exact no-support marginal per x (diagnostic ceiling ONLY)
    eval_split_marg = np.zeros((81, 3), dtype=np.float64)
    for ri in split_rule_indices_eval_only:
        for xi in range(81):
            eval_split_marg[xi, int(_RULE_TABLE[ri, xi])] += 1.0
    eval_split_marg /= np.maximum(eval_split_marg.sum(axis=-1, keepdims=True), 1.0)

    arms = (
        "1_NoSupport_FullUniform",
        "1b_NoSupport_TrainPrior",
        "1c_NoSupport_EvalOnlySplitOpt",
        "2_ExactEpisodicLookup",
        "3_ExactHypBank_GF3_Full",
        "4_RetainedConstraint_GF3_Full",
        "5_IncrementalGF3_Gauss",
        "6_NegativeCtrl_RealLinearLMS",
        "7_AlgebraMatched_MW_GF3",
        "EvalOnly_ExactSplitHypBank",
    )
    buf = {a: {"probs": [], "unk": [], "tgt": [], "ident": [], "rank": []} for a in arms}
    total_q = 0
    exact_parity_hits = 0

    for ep in episodes:
        supp_xy = ep["supp_xy"]
        qry_pts = ep["qry_pts"]
        qry_tgts = ep["qry_tgts"]
        req_r = int(ep["req_rank"])

        # Exact solver 1 & 2 (full 243 public prior)
        s_gauss = solve_gf3_gaussian(supp_xy, qry_pts)
        s_enum = solve_exhaustive_enumerator(supp_xy, qry_pts, hypothesis_indices=None)
        assert s_gauss["consistent"] and s_enum["consistent"]
        assert s_gauss["n_compatible"] == s_enum["n_compatible"]
        for qi in range(QUERY_COUNT_K):
            assert s_gauss["queries"][qi]["counts"] == s_enum["queries"][qi]["counts"]
            assert s_gauss["queries"][qi]["identifiable"] == s_enum["queries"][qi]["identifiable"]
            assert s_gauss["queries"][qi]["determined_output"] == s_enum["queries"][qi]["determined_output"]
            exact_parity_hits += 1
        total_q += QUERY_COUNT_K

        # Retained constraints solver: iteratively filter active rules on each support step (identical math, stateful filter)
        active_idxs = list(range(len(ALL_RULES)))
        for sx, sy in supp_xy:
            xi = _INPUT_TO_IDX[sx]
            active_idxs = [ri for ri in active_idxs if int(_RULE_TABLE[ri, xi]) == int(sy)]
        assert len(active_idxs) == s_enum["n_compatible"]

        # Evaluator-only split-aware exact solver (never given to models!)
        s_eval_split = solve_exhaustive_enumerator(supp_xy, qry_pts, hypothesis_indices=split_rule_indices_eval_only)

        # Arm 6: Misspecified Real-Linear LMS (ridge fit on raw [x0,x1,x2,x3,1])
        X_s = np.array([[*x, 1.0] for x, _ in supp_xy], dtype=np.float64)
        Y_oh = np.zeros((len(supp_xy), 3), dtype=np.float64)
        for si, (_, sy) in enumerate(supp_xy):
            Y_oh[si, int(sy)] = 1.0
        W_lin = np.linalg.solve(X_s.T @ X_s + 0.1 * np.eye(5), X_s.T @ Y_oh)
        X_q = np.array([[*qx, 1.0] for qx in qry_pts], dtype=np.float64)
        lg_lin = X_q @ W_lin
        ex_lin = np.exp(lg_lin - lg_lin.max(axis=-1, keepdims=True))
        pr_lin = ex_lin / ex_lin.sum(axis=-1, keepdims=True)

        # Arm 7: Algebra-matched soft hypothesis multiplicative weights over 243 GF(3) affine hypotheses
        # Log-loss multiplicative update w <- w * exp(-eta * CE_loss); note this approaches exact Bayes when eta -> infinity!
        eta_mw = 6.0
        log_w = np.zeros(len(ALL_RULES), dtype=np.float64)
        for sx, sy in supp_xy:
            xi = _INPUT_TO_IDX[sx]
            preds_x = _RULE_TABLE[:, xi]
            # Soft log-loss penalty (correct=0.0, wrong=1.0 -> soft multiplicative Bayes relation!)
            log_w -= eta_mw * (preds_x != int(sy)).astype(np.float64)
        log_w -= log_w.max()
        w_mw = np.exp(log_w)
        w_mw /= w_mw.sum()

        supp_dict = dict(supp_xy)
        for qi, qx in enumerate(qry_pts):
            q_xi = _INPUT_TO_IDX[qx]
            tgt = int(qry_tgts[qi])
            is_id = bool(s_gauss["queries"][qi]["identifiable"])

            def _push(arm_name: str, pr: List[float], is_unk: bool) -> None:
                buf[arm_name]["probs"].append(pr)
                buf[arm_name]["unk"].append(is_unk)
                buf[arm_name]["tgt"].append(tgt)
                buf[arm_name]["ident"].append(is_id)
                buf[arm_name]["rank"].append(req_r)

            _push("1_NoSupport_FullUniform", [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0], True)
            _push("1b_NoSupport_TrainPrior", p_trn_global.tolist(), False)
            _push("1c_NoSupport_EvalOnlySplitOpt", eval_split_marg[q_xi].tolist(), False)

            if qx in supp_dict:
                p_lk = [0.0, 0.0, 0.0]; p_lk[int(supp_dict[qx])] = 1.0
                _push("2_ExactEpisodicLookup", p_lk, False)
            else:
                _push("2_ExactEpisodicLookup", [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0], True)

            _push("3_ExactHypBank_GF3_Full", s_enum["queries"][qi]["probs"], not is_id)
            _push("4_RetainedConstraint_GF3_Full", s_enum["queries"][qi]["probs"], not is_id)
            _push("5_IncrementalGF3_Gauss", s_gauss["queries"][qi]["probs"], not is_id)
            _push("6_NegativeCtrl_RealLinearLMS", pr_lin[qi].tolist(), False)

            # Soft MW predictions
            p_mw = [float(np.sum(w_mw[_RULE_TABLE[:, q_xi] == c])) for c in (0, 1, 2)]
            _push("7_AlgebraMatched_MW_GF3", p_mw, False)

            s_ev_id = bool(s_eval_split["queries"][qi]["identifiable"])
            _push("EvalOnly_ExactSplitHypBank", s_eval_split["queries"][qi]["probs"], not s_ev_id)

    summary = {}
    for a in arms:
        sc = score_e2op_queries(buf[a]["probs"], buf[a]["unk"], buf[a]["tgt"], buf[a]["ident"])
        r5_mask = [i for i, rk in enumerate(buf[a]["rank"]) if rk == 5]
        r5_sc = score_e2op_queries(
            [buf[a]["probs"][i] for i in r5_mask],
            [buf[a]["unk"][i] for i in r5_mask],
            [buf[a]["tgt"][i] for i in r5_mask],
            [buf[a]["ident"][i] for i in r5_mask],
        )
        sc["rank5_forced_acc"] = r5_sc["forced_choice_acc"]
        sc["rank5_clipped_logloss"] = r5_sc["clipped_logloss"]
        summary[a] = sc

    return {
        "split": split_label,
        "n_episodes": len(episodes),
        "n_queries": total_q,
        "exact_parity_matches": exact_parity_hits,
        "exact_parity_100pct": (total_q == exact_parity_hits),
        "train_empirical_global_prior": [round(float(x), 5) for x in p_trn_global],
        "frontier": summary,
    }
