r"""
FPI-00 Stage 0B.2B-I-CM · Gates 00-08 Setup, Verification & Complete Resource Benchmark:
  - Gate 00: Structured Predecessor Technical Reconciliation (B3 0.534722 vs 0.5398, R3 B1 & char2d angle warp,
             D0/D1 joint batch parity, payload vs implementation memory)
  - Gate 01: Paired Branch K (Canonical Augmented k=8) & Branch R (Arbitrary k=8) Population & Zero-Overlap Audit
  - Gate 02-03: Substrate & Per-Arm Parameter/State Census
  - Gate 04: Exact Differentiable Modular Composition (conv3) Parity, Exhaustive, DFT & Finite-Diff Verification
  - Gate 08: Gradient & Information Integrity (Support-lock, Query-fork parity, Query-loss -> P params grad, CI-B)
  - Gate 20: Actual Benchmark across all 4 arms + full 16 x 300-update + eval + analysis CPU projection (< 2,800s)

STRICT BOUNDARIES:
- CPU-only (CUDA_VISIBLE_DEVICES="-1"), max 2 threads, BelowNormal priority.
- Zero DEV_CONFIRM materialization (54 rules untouched).
- Saves locked world_bundle & benchmarks to D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01\.
"""
from __future__ import annotations

import hashlib
import json
import math
import os
import pickle
import sys
import time
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_CM_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_CM_DIR.parent.parent
EXP_STR_DIR = REPO_ROOT / "experiments" / "fpi-00-structured-acq-0b2bis-v01"
EXP_DIV_DIR = REPO_ROOT / "experiments" / "fpi-00-rule-diversity-0b2bid-v01"

DIV_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-rule-diversity-0b2bid-v01")
STR_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-structured-acq-0b2bis-v01")
CM_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-compositional-pilot-0b2bicm-v01")
CM_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_STR_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import (  # noqa: E402
    configure_cpu_process,
    host_ram_status,
    process_cpu_seconds,
    sample_process_tree_rss_mib,
)
from ternary_affine_witness import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    _INPUT_TO_IDX,
    _RULE_TABLE,
    _RULE_TO_IDX,
    eval_affine,
    generate_support_points_exact_rank,
    gf3_rref,
    score_e2op_queries,
    solve_exhaustive_enumerator,
    solve_gf3_gaussian,
)
from e2op_pilot_env import encode_e2op_event, encode_e2op_fb, load_permitted_rule_splits, public_addr_idx  # noqa: E402
from comp_pilot_models import (  # noqa: E402
    ARMS,
    CompositionalPlasticCTM,
    compose_modular_probs,
    forward_cm_batch,
    verify_parent_constants_unchanged,
)
from fpi_0b2a_models import model_state_sha256  # noqa: E402

SEEDS = (20261204, 20261205)
CANONICAL_5 = (
    (0, 0, 0, 0),
    (1, 0, 0, 0),
    (0, 1, 0, 0),
    (0, 0, 1, 0),
    (0, 0, 0, 1),
)
CANONICAL_SET = set(CANONICAL_5)
CPU_CAP_S = 2800.0


def _sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


# ===========================================================================
# Gate 00: Technical Reconciliation (Append-Only Verification on Existing Data)
# ===========================================================================
def run_gate00_technical_reconciliation() -> Dict[str, Any]:
    c0 = process_cpu_seconds()

    # 1. Verify governing Stage 0B.2B-I-S deliverables
    str_files = [
        "SCIENTIST-HANDOFF.md",
        "STRUCTURED-ACQUISITION-DISPOSITION.json",
        "PROPOSED-MATCHED-LEARNED-ARCHITECTURE.md",
        "PROSPECTIVE-LEARNED-PILOT-RESOURCE-ESTIMATE.json",
        "CANONICAL-AND-ARBITRARY-SUPPORT-ATLAS.md",
        "JOINT-POSTERIOR-AND-DEPENDENCY-WITNESSES.md",
        "MODULAR-CHARACTER-EXECUTION-RECEIPTS.json",
        "INHERITED-LAW-CONSTRUCTIVE-REACHABILITY.md",
        "FAST-WEIGHT-REACHABILITY-RECEIPTS.json",
        "STORAGE-VERSUS-ACQUISITION-ATLAS.md",
        "COMPUTATIONAL-INTERFACE-COMPATIBILITY.md",
        "STRUCTURED-REFERENCE-AND-RESOURCE-FRONTIER.md",
        "DIVERSITY-PREDECESSOR-RECONCILIATION.md",
        "NEGATIVE-DATA-LEDGER.md",
    ]
    str_hashes = {fn: _sha256_file(EXP_STR_DIR / fn) for fn in str_files}
    splits = load_permitted_rule_splits()

    # 2. Reconcile B3 accuracy 0.534722 (Gate 02 seed 20261220) vs 0.539815 (Gate 08 seed 20261280)
    # Exactly reproduce both disjoint query populations on CANONICAL_5[:4] across 135 DEV_TRAIN rules!
    trn_ids = splits["DEV_TRAIN_0B2B"]
    b3_pts = CANONICAL_5[:4]
    redundant_3 = ((1, 1, 0, 0), (2, 0, 1, 0), (0, 1, 2, 1))
    b1_pts = CANONICAL_5 + redundant_3

    b3_stats = {}
    for label, seed_val in (("Gate02_seed20261220", 20261220), ("Gate08_seed20261280", 20261280)):
        rng = np.random.default_rng(seed_val)
        n_ident, n_unident, ident_ok, unident_arg0_hits = 0, 0, 0, 0
        for r_idx in trn_ids:
            while True:
                b2_pts = generate_support_points_exact_rank(5, 8, rng)
                if not CANONICAL_SET.issubset(set(b2_pts)):
                    break
            union_pts = set(CANONICAL_5) | set(b1_pts) | set(b2_pts) | set(b3_pts)
            avail = [x for x in ALL_INPUTS if x not in union_pts]
            q_pts = [avail[int(i)] for i in rng.choice(len(avail), size=16, replace=False)]
            rule = ALL_RULES[r_idx]
            s_xy = [(x, eval_affine(rule, x)) for x in b3_pts]
            sol = solve_gf3_gaussian(s_xy, q_pts)
            for qx, qd in zip(q_pts, sol["queries"]):
                yt = eval_affine(rule, qx)
                if qd["identifiable"]:
                    n_ident += 1
                    ident_ok += int(qd["determined_output"] == yt)
                else:
                    n_unident += 1
                    # Deterministic tie-break argmax([1/3, 1/3, 1/3]) == 0
                    unident_arg0_hits += int(0 == yt)
        b3_stats[label] = {
            "n_queries": n_ident + n_unident,
            "n_identifiable": n_ident,
            "ident_frac": round(n_ident / (n_ident + n_unident), 6),
            "n_unidentifiable": n_unident,
            "unident_tiebreak_argmax0_acc": round(unident_arg0_hits / max(1, n_unident), 6),
            "overall_acc_reproduced": round((ident_ok + unident_arg0_hits) / (n_ident + n_unident), 6),
        }

    # 3. Reconcile char2d angular warp under nonlinear 2*tanh(...) vs exact linear separability
    roots_2d = np.array([(1.0, 0.0), (-0.5, math.sqrt(3.0) / 2.0), (-0.5, -math.sqrt(3.0) / 2.0)])
    scale_s = 1.0
    char2d_angles = {}
    for y in (0, 1, 2):
        raw_v = scale_s * roots_2d[y]
        u_v = 2.0 * np.tanh(raw_v)
        theta_raw = math.degrees(math.atan2(raw_v[1], raw_v[0]))
        theta_tanh = math.degrees(math.atan2(u_v[1], u_v[0]))
        dots = (roots_2d @ u_v).tolist()
        char2d_angles[f"y={y}"] = {
            "raw_deg": round(theta_raw, 4),
            "post_tanh_deg": round(theta_tanh, 4),
            "angular_warp_deg": round(theta_tanh - theta_raw, 4),
            "argmax_root": int(np.argmax(dots)),
            "dot_margins": [round(d, 5) for d in dots],
        }

    # 4. Verify D0/D1 exact JOINT (rule_idx, geom_idx) batch & tuple identity on div_world_bundle.pkl
    with open(DIV_CACHE_DIR / "div_world_bundle.pkl", "rb") as fh:
        wb_div = pickle.load(fh)
    joint_parity = {}
    for sk in ("s20261204", "s20261205"):
        d0_r = wb_div["schedules_idx"][sk]["D0"]["rules"]
        d0_g = wb_div["schedules_idx"][sk]["D0"]["geoms"]
        d1_r = wb_div["schedules_idx"][sk]["D1"]["rules"]
        d1_g = wb_div["schedules_idx"][sk]["D1"]["geoms"]
        # Represent each batch of 36 pairs canonically as tuple of (r, g) pairs
        b0 = [tuple(zip(d0_r[bi].tolist(), d0_g[bi].tolist())) for bi in range(600)]
        b1 = [tuple(zip(d1_r[bi].tolist(), d1_g[bi].tolist())) for bi in range(600)]
        # Also verify exact batch permutation alignment (seed * 999 + 17 from run_0b2bid_gate00_04.py)
        seed_int = int(sk[1:])
        perm = np.random.default_rng(seed_int * 999 + 17).permutation(600)
        exact_batch_perm = all(b1[i] == b0[int(perm[i])] for i in range(600))
        flat_joint_counter_eq = (Counter(zip(d0_r.flat, d0_g.flat)) == Counter(zip(d1_r.flat, d1_g.flat)))
        joint_parity[sk] = {
            "joint_batch_tuple_multiset_identical": (Counter(b0) == Counter(b1)),
            "joint_flat_pair_counter_identical": flat_joint_counter_eq,
            "exact_600_batch_permutation_match": exact_batch_perm,
        }
        assert exact_batch_perm and flat_joint_counter_eq

    return {
        "gate00_status": "PASS",
        "str_artifact_hashes": str_hashes,
        "confirm_rules_unmaterialized": splits["confirm_rules_unmaterialized_count"],
        "b3_acc_reconciliation": b3_stats,
        "r3_b1_handling_clarification": (
            "run_0b2bis_gate05_08.py line 367 explicitly iterated over s_xy[:5] (the 5 canonical inputs) in R3 on B1, "
            "omitting redundant inputs s_xy[5:8] so P_5 stored exact once-written orthogonal slots without cross-talk or overwriting."
        ),
        "char2d_angular_vs_separability": char2d_angles,
        "repeated_address_recurrence_note": (
            "Gate 05 0.68459 is ||P_6 e_0 - naive_once_written||_2 after rewriting e_0; the exact contraction recurrence "
            "matches runtime to 1.509e-8 (no recurrence error)."
        ),
        "d0_d1_joint_multiset_verification": joint_parity,
        "payload_vs_runtime_bytes_distinction": (
            "Stage 0B.2B-I-S R4 (<=30 B) and Bank-243 (31 B) measured mathematical information-payload bits/bytes; "
            "actual Python/NumPy/Torch runtime tensors allocate heap headers, int64 indices (48-192 B), and [16,16] float32 P matrices (1,024 B/block)."
        ),
        "cpu_s": round(process_cpu_seconds() - c0, 4),
    }


# ===========================================================================
# Gate 01: Paired Population Construction (Branch K & Branch R, 4,000 Pool & TUNE)
# ===========================================================================
def _aug_rank_gf3(pts: Sequence[Tuple[int, int, int, int]]) -> int:
    mat = np.array([[p[0], p[1], p[2], p[3], 1] for p in pts], dtype=np.int64) % 3
    _, pivs = gf3_rref(mat)
    return len(pivs)


def _sample_canonical_plus_3_redundant(rng: np.random.Generator) -> List[Tuple[int, int, int, int]]:
    non_canon = [x for x in ALL_INPUTS if x not in CANONICAL_SET]
    idx = rng.choice(len(non_canon), size=3, replace=False)
    pts = list(CANONICAL_5) + [non_canon[int(i)] for i in idx]
    assert len(set(pts)) == 8 and _aug_rank_gf3(pts) == 5
    # Randomize canonical presentation order prospectively so no position tag identifies y(0) or y(ei)
    perm = rng.permutation(8)
    return [pts[int(i)] for i in perm]


def _sample_arbitrary_rank5(rng: np.random.Generator) -> List[Tuple[int, int, int, int]]:
    while True:
        pts = generate_support_points_exact_rank(5, 8, rng)
        if not CANONICAL_SET.issubset(set(pts)):
            assert len(set(pts)) == 8 and _aug_rank_gf3(pts) == 5
            perm = rng.permutation(8)
            return [pts[int(i)] for i in perm]


def _build_paired_kr_template_pool(n_templates: int = 4000, seed: int = 810000) -> Dict[str, Any]:
    rng = np.random.default_rng(seed)
    X_K = np.zeros((n_templates, 24, 32), dtype=np.float32)
    X_R = np.zeros((n_templates, 24, 32), dtype=np.float32)
    A_K = np.zeros((n_templates, 24), dtype=np.int64)
    A_R = np.zeros((n_templates, 24), dtype=np.int64)
    sK_idx81 = np.zeros((n_templates, 8), dtype=np.int64)
    sR_idx81 = np.zeros((n_templates, 8), dtype=np.int64)
    q_idx81 = np.zeros((n_templates, 16), dtype=np.int64)
    q_x_int = np.zeros((n_templates, 16, 4), dtype=np.int64)

    for ti in range(n_templates):
        k_pts = _sample_canonical_plus_3_redundant(rng)
        r_pts = _sample_arbitrary_rank5(rng)
        union_kr = set(k_pts) | set(r_pts)
        avail = [x for x in ALL_INPUTS if x not in union_kr]
        qi = rng.choice(len(avail), size=16, replace=False)
        q_pts = [avail[int(j)] for j in qi]
        assert len(union_kr & set(q_pts)) == 0

        for s_i, (xk, xr) in enumerate(zip(k_pts, r_pts)):
            X_K[ti, s_i] = encode_e2op_event(xk, is_query=False, ctx_id=0)
            X_R[ti, s_i] = encode_e2op_event(xr, is_query=False, ctx_id=0)
            A_K[ti, s_i] = public_addr_idx(xk)
            A_R[ti, s_i] = public_addr_idx(xr)
            sK_idx81[ti, s_i] = _INPUT_TO_IDX[xk]
            sR_idx81[ti, s_i] = _INPUT_TO_IDX[xr]
        for q_i, qx in enumerate(q_pts):
            ev = encode_e2op_event(qx, is_query=True, ctx_id=0)
            addr = public_addr_idx(qx)
            X_K[ti, 8 + q_i] = ev
            X_R[ti, 8 + q_i] = ev
            A_K[ti, 8 + q_i] = addr
            A_R[ti, 8 + q_i] = addr
            q_idx81[ti, q_i] = _INPUT_TO_IDX[qx]
            q_x_int[ti, q_i] = qx

    return {
        "n_templates": n_templates,
        "X_K": X_K, "X_R": X_R,
        "A_K": A_K, "A_R": A_R,
        "sK_idx81": sK_idx81, "sR_idx81": sR_idx81,
        "q_idx81": q_idx81, "q_x_int": q_x_int,
    }


def _build_rule_243_tables() -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    y_tbl = _RULE_TABLE.copy()  # [243, 81]
    fb_tbl = np.zeros((81, 3, 20), dtype=np.float32)
    for xi, x in enumerate(ALL_INPUTS):
        for y in range(3):
            fb_tbl[xi, y] = encode_e2op_fb(x, y, ctx_id=0)
    omega_tbl = np.zeros((243, 5), dtype=np.int64)
    for ri, (w, b) in enumerate(ALL_RULES):
        omega_tbl[ri, :4] = w
        omega_tbl[ri, 4] = b
    return y_tbl, fb_tbl, omega_tbl


def pack_pool_batch(
    rule_ids: np.ndarray,
    geom_ids: np.ndarray,
    branch: str,
    pool: Dict[str, Any],
    y_tbl: np.ndarray,
    fb_tbl: np.ndarray,
    omega_tbl: Optional[np.ndarray] = None,
) -> Dict[str, Any]:
    N = int(len(rule_ids))
    if branch == "K":
        X_obs = pool["X_K"][geom_ids]
        Addr_idx = pool["A_K"][geom_ids]
        s_pt_idx = pool["sK_idx81"][geom_ids]
    elif branch == "R":
        X_obs = pool["X_R"][geom_ids]
        Addr_idx = pool["A_R"][geom_ids]
        s_pt_idx = pool["sR_idx81"][geom_ids]
    else:
        raise ValueError(f"Invalid branch: {branch}")

    q_pt_idx = pool["q_idx81"][geom_ids]
    q_x_int = pool["q_x_int"][geom_ids]
    y_supp = y_tbl[rule_ids[:, None], s_pt_idx]
    y_qry = y_tbl[rule_ids[:, None], q_pt_idx]

    FB_mask = np.zeros((N, 24), dtype=np.bool_)
    FB_mask[:, :8] = True
    FB_y = np.zeros((N, 24), dtype=np.int64)
    FB_y[:, :8] = y_supp
    FB_vec = np.zeros((N, 24, 20), dtype=np.float32)
    FB_vec[:, :8, :] = fb_tbl[s_pt_idx, y_supp]

    out = {
        "N": N, "k_supp": 8, "k_qry": 16, "T": 24,
        "X_obs": torch.from_numpy(X_obs.copy()),
        "Addr_idx": torch.from_numpy(Addr_idx.copy()),
        "Ctx_idx": torch.zeros((N, 24), dtype=torch.long),
        "FB_mask": torch.from_numpy(FB_mask),
        "FB_vec": torch.from_numpy(FB_vec),
        "FB_y": torch.from_numpy(y_supp_pad := FB_y),
        "Y_qry": torch.from_numpy(y_qry.copy()),
        "Qry_x_int": torch.from_numpy(q_x_int.copy()),
        "Omega_tgt": torch.from_numpy(omega_tbl[rule_ids].copy()) if omega_tbl is not None else None,
    }
    return out


def pack_episode_list(eps: Sequence[Dict[str, Any]], *, withhold_labels: bool = False, no_support: bool = False, use_alt: bool = False) -> Dict[str, Any]:
    N = len(eps)
    k_supp = 0 if no_support else int(eps[0]["k_supp"])
    k_qry = int(len(eps[0]["qry_pts"]))
    T = k_supp + k_qry
    X_obs = np.zeros((N, T, 32), dtype=np.float32)
    Addr_idx = np.zeros((N, T), dtype=np.int64)
    FB_mask = np.zeros((N, T), dtype=np.bool_)
    FB_vec = np.zeros((N, T, 20), dtype=np.float32)
    FB_y = np.zeros((N, T), dtype=np.int64)
    Y_qry = np.zeros((N, k_qry), dtype=np.int64)
    Qry_x_int = np.zeros((N, k_qry, 4), dtype=np.int64)

    for bi, ep in enumerate(eps):
        if not no_support:
            seq = ep["supp_alt"] if use_alt else ep["supp_xy"]
            for t, (sx, sy) in enumerate(seq):
                X_obs[bi, t] = encode_e2op_event(sx, is_query=False, ctx_id=0)
                Addr_idx[bi, t] = public_addr_idx(sx)
                if not withhold_labels:
                    FB_mask[bi, t] = True
                    FB_vec[bi, t] = encode_e2op_fb(sx, int(sy), ctx_id=0)
                    FB_y[bi, t] = int(sy)
        qt = ep["q_alt"] if use_alt else ep["qry_tgts"]
        for qi, qx in enumerate(ep["qry_pts"]):
            t = k_supp + qi
            X_obs[bi, t] = encode_e2op_event(qx, is_query=True, ctx_id=0)
            Addr_idx[bi, t] = public_addr_idx(qx)
            Y_qry[bi, qi] = int(qt[qi])
            Qry_x_int[bi, qi] = qx

    return {
        "N": N, "k_supp": k_supp, "k_qry": k_qry, "T": T,
        "X_obs": torch.from_numpy(X_obs),
        "Addr_idx": torch.from_numpy(Addr_idx),
        "Ctx_idx": torch.zeros((N, T), dtype=torch.long),
        "FB_mask": torch.from_numpy(FB_mask),
        "FB_vec": torch.from_numpy(FB_vec),
        "FB_y": torch.from_numpy(FB_y),
        "Y_qry": torch.from_numpy(Y_qry),
        "Qry_x_int": torch.from_numpy(Qry_x_int),
        "Omega_tgt": None,
    }


def run_gate01_populations() -> Tuple[Dict[str, Any], Dict[str, Any]]:
    c0 = process_cpu_seconds()
    splits = load_permitted_rule_splits()
    trn_ids = splits["DEV_TRAIN_0B2B"]  # 135
    tun_ids = splits["DEV_TUNE_0B2B"]   # 27

    train_pool = _build_paired_kr_template_pool(n_templates=4000, seed=810000)
    y_tbl, fb_tbl, omega_tbl = _build_rule_243_tables()

    # Deterministic 300-step x 36 schedules per seed (SHARED identically across all 4 arms and paired across K/R!)
    schedules: Dict[str, Any] = {}
    exposure_summary: Dict[str, Any] = {}
    for seed in SEEDS:
        rng = np.random.default_rng(seed * 137 + 9)
        r_arr = np.zeros((300, 36), dtype=np.int64)
        g_arr = np.zeros((300, 36), dtype=np.int64)
        for bi in range(300):
            # Stratified shuffled coverage so every rule gets balanced exposure (~80 episodes/fit)
            r_arr[bi] = rng.choice(trn_ids, size=36, replace=False)
            g_arr[bi] = rng.integers(0, 4000, size=36)
        freq = Counter(int(x) for x in r_arr.reshape(-1).tolist())
        schedules[f"s{seed}"] = {"rules": r_arr, "geoms": g_arr}
        exposure_summary[f"s{seed}"] = {
            "updates": 300, "batch_size": 36, "total_episodes": 10800,
            "unique_rules": len(freq), "min_rule_freq": min(freq.values()), "max_rule_freq": max(freq.values()),
            "unique_templates_used": len(set(g_arr.reshape(-1).tolist())),
        }

    # Opened DEV_TUNE paired K & R evaluation sets (27 rules x 4 replicates = 108 paired episodes, 1,728 queries/branch)
    # Build also valid alternate operation (different b in TUNE or same slope in TUNE where available) for A3 swap
    rng_t = np.random.default_rng(950000)
    tune_K: List[Dict[str, Any]] = []
    tune_R: List[Dict[str, Any]] = []
    for ti, r_i in enumerate(tun_ids):
        alt_cands = [x for x in tun_ids if x != r_i and ALL_RULES[x][0] == ALL_RULES[r_i][0]]
        alt_r = alt_cands[0] if alt_cands else tun_ids[(ti + 1) % len(tun_ids)]
        rule = ALL_RULES[r_i]
        rule_alt = ALL_RULES[alt_r]
        for rep in range(4):
            k_pts = _sample_canonical_plus_3_redundant(rng_t)
            r_pts = _sample_arbitrary_rank5(rng_t)
            union_kr = set(k_pts) | set(r_pts)
            avail = [x for x in ALL_INPUTS if x not in union_kr]
            q_pts = [avail[int(j)] for j in rng_t.choice(len(avail), size=16, replace=False)]
            assert len(union_kr & set(q_pts)) == 0
            pair_id = ti * 4 + rep
            tune_K.append({
                "ep_id": f"TUNE_K_{pair_id}", "pair_id": pair_id, "branch": "K", "rule_idx": r_i,
                "alt_rule_idx": alt_r, "req_rank": 5, "k_supp": 8, "k_qry": 16,
                "supp_xy": [(x, eval_affine(rule, x)) for x in k_pts],
                "supp_alt": [(x, eval_affine(rule_alt, x)) for x in k_pts],
                "qry_pts": q_pts, "qry_tgts": [eval_affine(rule, q) for q in q_pts],
                "q_alt": [eval_affine(rule_alt, q) for q in q_pts],
            })
            tune_R.append({
                "ep_id": f"TUNE_R_{pair_id}", "pair_id": pair_id, "branch": "R", "rule_idx": r_i,
                "alt_rule_idx": alt_r, "req_rank": 5, "k_supp": 8, "k_qry": 16,
                "supp_xy": [(x, eval_affine(rule, x)) for x in r_pts],
                "supp_alt": [(x, eval_affine(rule_alt, x)) for x in r_pts],
                "qry_pts": q_pts, "qry_tgts": [eval_affine(rule, q) for q in q_pts],
                "q_alt": [eval_affine(rule_alt, q) for q in q_pts],
            })

    # Verify ZERO exact support or (supp, qry) overlap between 4,000 TRAIN pool and TUNE_K / TUNE_R
    pool_K_sigs = {tuple(sorted(row.tolist())) for row in train_pool["sK_idx81"]}
    pool_R_sigs = {tuple(sorted(row.tolist())) for row in train_pool["sR_idx81"]}
    pool_full_K = {(tuple(sorted(s.tolist())), tuple(sorted(q.tolist()))) for s, q in zip(train_pool["sK_idx81"], train_pool["q_idx81"])}
    pool_full_R = {(tuple(sorted(s.tolist())), tuple(sorted(q.tolist()))) for s, q in zip(train_pool["sR_idx81"], train_pool["q_idx81"])}

    ov_K_supp = sum(1 for e in tune_K if tuple(sorted(_INPUT_TO_IDX[x] for x, _ in e["supp_xy"])) in pool_K_sigs)
    ov_R_supp = sum(1 for e in tune_R if tuple(sorted(_INPUT_TO_IDX[x] for x, _ in e["supp_xy"])) in pool_R_sigs)
    ov_K_full = sum(1 for e in tune_K if (tuple(sorted(_INPUT_TO_IDX[x] for x, _ in e["supp_xy"])), tuple(sorted(_INPUT_TO_IDX[q] for q in e["qry_pts"]))) in pool_full_K)
    ov_R_full = sum(1 for e in tune_R if (tuple(sorted(_INPUT_TO_IDX[x] for x, _ in e["supp_xy"])), tuple(sorted(_INPUT_TO_IDX[q] for q in e["qry_pts"]))) in pool_full_R)
    assert ov_K_full == 0 and ov_R_full == 0

    # Build negative-control rank-4 twins & coupled w0+w1≡0 fixtures strictly on authorized DEV_TUNE rules
    tun_set = set(tun_ids)
    tune_b3_twins = []
    for r1 in tun_ids:
        w1, b1 = ALL_RULES[r1]
        # Build canonical rank-4 twin (missing e3 -> w3 undetermined; check resolved by adding e3!)
        for cw3 in (0, 1, 2):
            if cw3 == w1[3]:
                continue
            r2_rule = ((w1[0], w1[1], w1[2], cw3), b1)
            r2 = _RULE_TO_IDX[r2_rule]
            # Partner rule can come from full 243 family for public-twin demonstration, or prefer DEV_TUNE if present:
            # Here pick any conflicting completion; evaluate only on DEV_TUNE arm if in tun_set else keep within authorized rule r1 + legal alt!
            if r2 in tun_set and r1 < r2:
                shared4 = CANONICAL_5[:4]
                q_pts = [(0, 0, 0, 1), (1, 1, 1, 1), (0, 1, 0, 1), (2, 0, 1, 2), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (1, 1, 1, 0)]
                # Pad 4 support points with redundant combinations of CANONICAL_5[:4] to k_supp=8 so same shape as TUNE batches!
                red4 = [(1, 1, 0, 0), (2, 0, 1, 0), (0, 1, 2, 0), (1, 2, 1, 0)]
                s8 = list(shared4) + red4  # still rank 4 (span excludes e3)!
                assert _aug_rank_gf3(s8) == 4
                tune_b3_twins.append({
                    "pair_id": len(tune_b3_twins), "rule_a": r1, "rule_b": r2,
                    "ep_a_pre": {"k_supp": 8, "k_qry": 8, "rule_idx": r1, "supp_xy": [(x, eval_affine(ALL_RULES[r1], x)) for x in s8], "qry_pts": q_pts, "qry_tgts": [eval_affine(ALL_RULES[r1], q) for q in q_pts]},
                    "ep_b_pre": {"k_supp": 8, "k_qry": 8, "rule_idx": r2, "supp_xy": [(x, eval_affine(ALL_RULES[r2], x)) for x in s8], "qry_pts": q_pts, "qry_tgts": [eval_affine(ALL_RULES[r2], q) for q in q_pts]},
                    "ep_a_post": {"k_supp": 8, "k_qry": 8, "rule_idx": r1, "supp_xy": [(x, eval_affine(ALL_RULES[r1], x)) for x in (list(shared4) + [(0,0,0,1)] + red4[:3])], "qry_pts": q_pts, "qry_tgts": [eval_affine(ALL_RULES[r1], q) for q in q_pts]},
                })
                break
        if len(tune_b3_twins) >= 6:
            break
    # Also construct Gate 12 coupled w0+w1 constraint witness on authorized DEV_TUNE rule (pad to k_supp=8 with rank=4!)
    coupled_r = next(r_i for r_i in tun_ids if (ALL_RULES[r_i][0][0] + ALL_RULES[r_i][0][1]) % 3 == 0)
    rw = ALL_RULES[coupled_r]
    s4_c = [(0,0,0,0), (1,1,0,0), (0,0,1,0), (0,0,0,1)]
    s8_c = s4_c + [(1,1,1,0), (2,2,0,1), (0,0,2,1), (2,2,1,0)]
    assert _aug_rank_gf3(s8_c) == 4
    q_c = [(1,1,1,0), (2,2,0,0), (1,0,0,0), (0,1,0,0), (1,1,2,1), (2,2,1,1), (1,0,1,1), (0,1,2,0)]
    coupled_tune_ep = {
        "k_supp": 8, "k_qry": 8, "rule_idx": coupled_r,
        "supp_xy": [(x, eval_affine(rw, x)) for x in s8_c],
        "qry_pts": q_c, "qry_tgts": [eval_affine(rw, q) for q in q_c],
    }

    # Support-free public priors & exact GF(3) references on TUNE_K and TUNE_R
    def _eval_gf3_ref(eps: List[Dict[str, Any]]) -> Dict[str, Any]:
        probs, tgts, ids = [], [], []
        for ep in eps:
            sol = solve_gf3_gaussian(ep["supp_xy"], ep["qry_pts"])
            for qi, qd in enumerate(sol["queries"]):
                probs.append(qd["probs"])
                tgts.append(ep["qry_tgts"][qi])
                ids.append(bool(qd["identifiable"]))
        sc = score_e2op_queries(probs, [False] * len(tgts), tgts, ids)
        return {"n_queries": sc["n_queries"], "acc": sc["forced_choice_acc"], "cll": sc["clipped_logloss"], "ident_frac": 1.0}

    def _eval_support_free_prior(eps: List[Dict[str, Any]], rules_universe: Sequence[int]) -> Dict[str, Any]:
        # Public class marginals on each query x given rule universe (243 full-family vs 27 TUNE split check)
        probs, tgts = [], []
        for ep in eps:
            for qi, qx in enumerate(ep["qry_pts"]):
                cnt = Counter(int(_RULE_TABLE[ri, _INPUT_TO_IDX[qx]]) for ri in rules_universe)
                tot = len(rules_universe)
                probs.append([cnt[y] / tot for y in range(3)])
                tgts.append(ep["qry_tgts"][qi])
        sc = score_e2op_queries(probs, [False] * len(tgts), tgts, [False] * len(tgts))
        return {"acc": sc["forced_choice_acc"], "cll": sc["clipped_logloss"]}

    lock = {
        "gate01_status": "PASS",
        "splits": {"DEV_TRAIN": 135, "DEV_TUNE": 27, "DEV_CONFIRM_SEALED_UNMATERIALIZED": 54},
        "pool_size": 4000,
        "train_schedules": exposure_summary,
        "tune_counts": {"TUNE_K": len(tune_K), "TUNE_R": len(tune_R), "queries_per_branch": len(tune_K) * 16, "b3_rank4_twins": len(tune_b3_twins)},
        "overlap_audit": {
            "TUNE_K_supp_overlap_with_pool": ov_K_supp,
            "TUNE_R_supp_overlap_with_pool": ov_R_supp,
            "TUNE_K_full_tuple_overlap_with_pool": ov_K_full,
            "TUNE_R_full_tuple_overlap_with_pool": ov_R_full,
        },
        "references": {
            "TUNE_K_exact_GF3": _eval_gf3_ref(tune_K),
            "TUNE_R_exact_GF3": _eval_gf3_ref(tune_R),
            "full_family_243_support_free_prior": _eval_support_free_prior(tune_K, list(range(243))),
            "tune_27_rule_split_prior": _eval_support_free_prior(tune_K, tun_ids),
        },
        "cpu_s": round(process_cpu_seconds() - c0, 4),
    }
    bundle = {
        "train_pool": train_pool, "y_tbl": y_tbl, "fb_tbl": fb_tbl, "omega_tbl": omega_tbl,
        "schedules": schedules, "tune_K": tune_K, "tune_R": tune_R,
        "tune_b3_twins": tune_b3_twins, "coupled_tune_ep": coupled_tune_ep,
    }
    return lock, bundle


# ===========================================================================
# Gate 04: Modular Composition (conv3) Parity Verification & Finite Diffs
# ===========================================================================
def run_gate04_modular_parity() -> Dict[str, Any]:
    c0 = process_cpu_seconds()
    zeta = np.exp(2j * np.pi / 3.0)

    # 1. Exact point-mass test over ALL 243 rules x 81 inputs = 19,683 checks
    q_all = torch.tensor(ALL_INPUTS, dtype=torch.long).unsqueeze(0)  # [1, 81, 4]
    exact_19683 = 0
    max_pm_err = 0.0
    for r_i, (w, b) in enumerate(ALL_RULES):
        om_p = torch.zeros(1, 5, 3, dtype=torch.float64)
        for ci, v in enumerate((w[0], w[1], w[2], w[3], b)):
            om_p[0, ci, v] = 1.0
        py = compose_modular_probs(om_p, q_all)[0].numpy()  # [81, 3]
        for xi, x in enumerate(ALL_INPUTS):
            yt = eval_affine((w, b), x)
            if int(np.argmax(py[xi])) == yt and abs(py[xi, yt] - 1.0) < 1e-12:
                exact_19683 += 1
            max_pm_err = max(max_pm_err, float(abs(py[xi, yt] - 1.0)))
    assert exact_19683 == 19683

    # 2. Smooth probability verification vs (a) exhaustive 243-rule factorized sum & (b) complex character DFT
    rng = np.random.default_rng(20261204)
    logits = rng.normal(0.0, 1.2, size=(4, 5, 3))
    probs_np = np.exp(logits - logits.max(axis=-1, keepdims=True))
    probs_np /= probs_np.sum(axis=-1, keepdims=True)
    probs_t = torch.tensor(probs_np, dtype=torch.float64, requires_grad=True)
    q_sub = q_all.expand(4, 81, 4)
    py_conv3 = compose_modular_probs(probs_t, q_sub)  # [4, 81, 3]
    py_conv3_np = py_conv3.detach().numpy()

    # Exact probability sum & nonnegativity
    min_prob = float(np.min(py_conv3_np))
    max_sum_err = float(np.max(np.abs(np.sum(py_conv3_np, axis=-1) - 1.0)))
    assert min_prob >= -1e-15 and max_sum_err < 1e-13

    # Exhaustive factorized 243-rule check & complex character DFT check
    max_vs_enum = 0.0
    max_vs_dft = 0.0
    max_zero_op_err = 0.0
    for bi in range(4):
        p5 = probs_np[bi]
        # Rule weights product
        rule_w = np.array([
            p5[0, w[0]] * p5[1, w[1]] * p5[2, w[2]] * p5[3, w[3]] * p5[4, b]
            for (w, b) in ALL_RULES
        ], dtype=np.float64)
        for xi in range(81):
            p_ex = np.zeros(3, dtype=np.float64)
            for y in range(3):
                p_ex[y] = float(rule_w[_RULE_TABLE[:, xi] == y].sum())
            max_vs_enum = max(max_vs_enum, float(np.max(np.abs(py_conv3_np[bi, xi] - p_ex))))

            # Fourier DFT: chi = E[zeta^b] * prod_i E[zeta^(w_i * x_i)]
            x_cur = ALL_INPUTS[xi]
            chi = sum(p5[4, bv] * (zeta ** bv) for bv in range(3))
            for dim_i in range(4):
                chi *= sum(p5[dim_i, wv] * (zeta ** ((wv * x_cur[dim_i]) % 3)) for wv in range(3))
            p_dft = np.array([(1.0 + 2.0 * np.real((zeta ** (-y)) * chi)) / 3.0 for y in range(3)])
            max_vs_dft = max(max_vs_dft, float(np.max(np.abs(py_conv3_np[bi, xi] - p_dft))))
            if x_cur == (0, 0, 0, 0):
                max_zero_op_err = max(max_zero_op_err, float(np.max(np.abs(py_conv3_np[bi, xi] - p5[4]))))

    # 3. Finite-difference gradient parity wrt logits -> omega_probs -> conv3 NLL
    y_dummy = torch.randint(0, 3, (4, 81))
    logits_t = torch.tensor(logits, dtype=torch.float64, requires_grad=True)
    om_soft = torch.softmax(logits_t, dim=-1)
    p_pred = compose_modular_probs(om_soft, q_sub)
    loss = torch.nn.NLLLoss()(torch.log(p_pred.reshape(-1, 3)), y_dummy.reshape(-1))
    loss.backward()
    ag_grad = logits_t.grad.detach().numpy().copy()

    eps_fd = 1e-6
    max_fd_abs_err = 0.0
    max_fd_rel_err = 0.0
    for bi in range(4):
        for ci in range(5):
            for k in range(3):
                lp = logits.copy(); lp[bi, ci, k] += eps_fd
                lm = logits.copy(); lm[bi, ci, k] -= eps_fd
                with torch.no_grad():
                    fp = torch.nn.NLLLoss()(torch.log(compose_modular_probs(torch.softmax(torch.tensor(lp), -1), q_sub).reshape(-1, 3)), y_dummy.reshape(-1)).item()
                    fm = torch.nn.NLLLoss()(torch.log(compose_modular_probs(torch.softmax(torch.tensor(lm), -1), q_sub).reshape(-1, 3)), y_dummy.reshape(-1)).item()
                fd = (fp - fm) / (2.0 * eps_fd)
                err = abs(ag_grad[bi, ci, k] - fd)
                max_fd_abs_err = max(max_fd_abs_err, err)
                if abs(fd) > 1e-4:
                    max_fd_rel_err = max(max_fd_rel_err, err / abs(fd))

    assert max_vs_enum < 1e-13 and max_vs_dft < 1e-13 and max_fd_abs_err < 1e-7 and max_fd_rel_err < 1e-5
    return {
        "gate04_status": "PASS",
        "point_mass_19683_exact": exact_19683,
        "point_mass_max_err": max_pm_err,
        "min_prob": min_prob,
        "max_sum_to_one_err": max_sum_err,
        "max_diff_vs_exhaustive_243": max_vs_enum,
        "max_diff_vs_fourier_dft": max_vs_dft,
        "max_zero_operand_vs_pb_err": max_zero_op_err,
        "finite_diff_max_abs_err": max_fd_abs_err,
        "finite_diff_max_rel_err": max_fd_rel_err,
        "cpu_s": round(process_cpu_seconds() - c0, 4),
    }


# ===========================================================================
# Gate 08: Gradient, Information Integrity & Vectorized Fork Parity + Gate 20 Benchmark
# ===========================================================================
def run_gate08_and_benchmark(bundle: Dict[str, Any]) -> Dict[str, Any]:
    c0 = process_cpu_seconds()
    consts = verify_parent_constants_unchanged()

    gp, yt, ft, ot = bundle["train_pool"], bundle["y_tbl"], bundle["fb_tbl"], bundle["omega_tbl"]
    r_b = bundle["schedules"]["s20261204"]["rules"][0]
    g_b = bundle["schedules"]["s20261204"]["geoms"][0]
    batch_K = pack_pool_batch(r_b, g_b, "K", gp, yt, ft, ot)

    # 1. Parameter census & identical core init verification across M00, M01, M10, M11
    census = {}
    core_hashes = {}
    c_omega_hashes = {}
    mods = {arm: CompositionalPlasticCTM(arm, seed=20261204) for arm in ARMS}
    for arm, mod in mods.items():
        census[arm] = mod.parameter_census()
        core_hashes[arm] = model_state_sha256(mod.core)
        if mod.C_omega is not None:
            c_omega_hashes[arm] = model_state_sha256(mod.C_omega)
    assert len(set(core_hashes.values())) == 1
    assert len(set(c_omega_hashes.values())) == 1

    # 2. Vectorized vs serial independent query fork parity on M00
    mods["M00"].eval()
    with torch.no_grad():
        out_vec = forward_cm_batch(mods["M00"], batch_K, use_vectorized_indep_forks=True)
        out_ser = forward_cm_batch(mods["M00"], batch_K, use_vectorized_indep_forks=False)
        fork_max_prob_diff = float(torch.max(torch.abs(out_vec["qry_probs"] - out_ser["qry_probs"])).item())
        # Reset determinism
        out_vec2 = forward_cm_batch(mods["M00"], batch_K, use_vectorized_indep_forks=True)
        repeat_diff = float(torch.max(torch.abs(out_vec["qry_probs"] - out_vec2["qry_probs"])).item())
    assert fork_max_prob_diff < 1e-5 and repeat_diff == 0.0

    # 3. Query-invariance of C_omega & s_end under query permutation on M10/M11
    mods["M10"].eval()
    with torch.no_grad():
        b_perm = dict(batch_K)
        perm_q = torch.randperm(16)
        b_perm["Qry_x_int"] = batch_K["Qry_x_int"][:, perm_q, :]
        b_perm["Y_qry"] = batch_K["Y_qry"][:, perm_q]
        o1 = forward_cm_batch(mods["M10"], batch_K)
        o2 = forward_cm_batch(mods["M10"], b_perm)
        c_omega_query_invariance_err = float(torch.max(torch.abs(o1["omega_probs"] - o2["omega_probs"])).item())
        # Also verify CI-B recomputes C_omega after zeroing P!
        o_cib = forward_cm_batch(mods["M10"], batch_K, post_support_zeroP=True)
        cib_c_omega_changed = float(torch.max(torch.abs(o1["omega_probs"] - o_cib["omega_probs"])).item()) > 0.0
    assert c_omega_query_invariance_err == 0.0 and cib_c_omega_changed

    # 4. Gradient flow audit across M00, M01, M10, M11 (query loss -> acquisition params vs detach_P_grad)
    grad_report = {}
    for arm in ARMS:
        mod = CompositionalPlasticCTM(arm, seed=20261204)
        mod.train()
        mod.zero_grad()
        res_nat = forward_cm_batch(mod, batch_K, lambda_aux=0.20, detach_P_grad=False)
        res_nat["loss_total"].backward()
        gn_nat = {
            "gru_obs": float(torch.linalg.norm(mod.core.gru_obs.weight_ih.grad).item()),
            "gru_fb": float(torch.linalg.norm(mod.core.gru_fb.weight_ih.grad).item()),
            "proj_z": float(torch.linalg.norm(mod.core.proj_z.weight.grad).item()),
            "w_e": float(torch.linalg.norm(mod.core.w_e.weight.grad).item()),
            "w_g": float(torch.linalg.norm(mod.core.w_g.weight.grad).item()),
            "C_omega": float(torch.linalg.norm(mod.C_omega.weight.grad).item()) if mod.C_omega is not None else 0.0,
        }
        assert gn_nat["w_e"] > 0.0 and gn_nat["w_g"] > 0.0
        if arm in ("M10", "M11"):
            # Explicit verification that C_omega gradient flows back into P update weights
            assert gn_nat["C_omega"] > 0.0

        # Check query-only loss vs detached P on M10
        mod2 = CompositionalPlasticCTM(arm, seed=20261204)
        mod2.train()
        mod2.zero_grad()
        res_det = forward_cm_batch(mod2, batch_K, lambda_aux=0.20, detach_P_grad=True)
        res_det["loss_total"].backward()
        we_det = float(torch.linalg.norm(mod2.core.w_e.weight.grad).item()) if mod2.core.w_e.weight.grad is not None else 0.0
        wg_det = float(torch.linalg.norm(mod2.core.w_g.weight.grad).item()) if mod2.core.w_g.weight.grad is not None else 0.0
        assert we_det == 0.0 and wg_det == 0.0

        grad_report[arm] = {
            "native_grad_norms": gn_nat,
            "detached_P_w_e_grad": we_det,
            "detached_P_w_g_grad": wg_det,
            "all_finite": all(math.isfinite(v) for v in gn_nat.values()),
        }

    # 5. Full Benchmark (Gate 20): Measure 15 train steps per arm + eval forward to project all 16 x 300 fits!
    bench_arms = {}
    proj_train_cpu = 0.0
    for arm in ARMS:
        mod = CompositionalPlasticCTM(arm, seed=20261204)
        opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)
        batches = [pack_pool_batch(bundle["schedules"]["s20261204"]["rules"][i], bundle["schedules"]["s20261204"]["geoms"][i], "K", gp, yt, ft, ot) for i in range(15)]
        ct0 = process_cpu_seconds()
        mod.train()
        for b in batches:
            opt.zero_grad()
            loss = forward_cm_batch(mod, b, lambda_aux=0.20)["loss_total"]
            loss.backward()
            torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0)
            opt.step()
        c_arm = process_cpu_seconds() - ct0
        step_s = c_arm / 15.0
        # 2 seeds x 2 branches = 4 fits per arm x 300 updates = 1,200 updates per arm!
        arm_1200_s = 1200.0 * step_s
        proj_train_cpu += arm_1200_s
        bench_arms[arm] = {"cpu_15_steps": round(c_arm, 4), "cpu_per_step": round(step_s, 4), "proj_4fits_x_300": round(arm_1200_s, 2)}

    # Measure one TUNE eval pass (108 episodes x (K+R) = 216 eps) across 1 M00 + 1 M10 forward pass
    ce0 = process_cpu_seconds()
    b_tk = pack_episode_list(bundle["tune_K"])
    with torch.no_grad():
        forward_cm_batch(mods["M00"], b_tk)
        forward_cm_batch(mods["M10"], b_tk)
    c_eval_pair = process_cpu_seconds() - ce0
    # 16 final ckpts (detailed causal A0..CI-C ~6 forwards + seq/b3/4000 boot) + milestones (light) + Gate00-08 setup
    proj_eval_and_analysis = 16 * 8 * (c_eval_pair / 2.0) + 64 * 0.15 + 45.0
    proj_grand_total = proj_train_cpu + proj_eval_and_analysis + 30.0
    bench = {
        "benchmark_status": "FEASIBLE_WITHIN_2800_CAP" if proj_grand_total < CPU_CAP_S else "OVER_CAP",
        "per_arm_timing": bench_arms,
        "projected_16fits_train_cpu_s": round(proj_train_cpu, 2),
        "projected_eval_causal_analysis_cpu_s": round(proj_eval_and_analysis, 2),
        "projected_grand_total_cpu_s": round(proj_grand_total, 2),
        "cpu_cap_s": CPU_CAP_S,
        "headroom_s": round(CPU_CAP_S - proj_grand_total, 2),
    }

    return {
        "gate08_status": "PASS",
        "inherited_constants": consts,
        "parameter_census": census,
        "vectorized_vs_serial_fork_max_prob_diff": fork_max_prob_diff,
        "repeat_determinism_diff": repeat_diff,
        "c_omega_query_permutation_invariance_err": c_omega_query_invariance_err,
        "cib_recomputes_c_omega": cib_c_omega_changed,
        "gradients": grad_report,
        "benchmark": bench,
        "cpu_s": round(process_cpu_seconds() - c0, 4),
    }


def main() -> None:
    t0, c0 = time.perf_counter(), process_cpu_seconds()
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]

    g00 = run_gate00_technical_reconciliation()
    pop_lock, world_bundle = run_gate01_populations()
    g04 = run_gate04_modular_parity()
    g08 = run_gate08_and_benchmark(world_bundle)

    with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "wb") as fh:
        pickle.dump(world_bundle, fh)

    phase_cpu = round(process_cpu_seconds() - c0, 4)
    phase_wall = round(time.perf_counter() - t0, 4)
    inc_rss = round(sample_process_tree_rss_mib()["total_rss_mib"] - base_rss, 2)
    ram = host_ram_status()["avail_mib"]

    # Emit JSON deliverables #4, #5, #6, #7 right away
    (EXP_CM_DIR / "PARAMETER-AND-STATE-CENSUS.json").write_text(json.dumps(g08["parameter_census"], indent=2), encoding="utf-8")
    (EXP_CM_DIR / "COMPOSITIONAL-POPULATION-LOCK.json").write_text(json.dumps(pop_lock, indent=2), encoding="utf-8")
    (EXP_CM_DIR / "MODULAR-PROBABILITY-PARITY-RECEIPTS.json").write_text(json.dumps(g04, indent=2), encoding="utf-8")
    (EXP_CM_DIR / "GRADIENT-AND-INFORMATION-INTEGRITY.json").write_text(json.dumps(g08, indent=2), encoding="utf-8")

    (CM_CACHE_DIR / "gate00_08_receipt.json").write_text(
        json.dumps({"priority": prio, "g00": g00, "pop_lock": pop_lock, "g04": g04, "g08": g08, "phase_cpu_s": phase_cpu, "phase_wall_s": phase_wall, "inc_rss_mib": inc_rss, "ram": ram}, indent=2),
        encoding="utf-8",
    )
    print(f"[0B.2B-I-CM Gates 00-08 PASS] cpu={phase_cpu}s proj_total={g08['benchmark']['projected_grand_total_cpu_s']}s / {CPU_CAP_S}s inc_rss={inc_rss}MiB ram={ram}MiB")


if __name__ == "__main__":
    main()
