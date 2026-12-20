"""
FPI-00 Stage 0B.2B-III-T0 · Gates 00-02:
  - Gate 00: Principal checkpoint & implementation SHA-256 verification +
             forensic reconciliation of Stage 0B.2B-II-S failed setup count (6 vs 3)
             with measured vs estimated CPU kept strictly separate (no predecessor rerun).
  - Gate 01: Compatible computational host parameter/ABI/frame receipts.
  - Gate 02: Locked deterministic construction of Pair Class A (Compatible same-op, distinct history)
             and Pair Class B (Incompatible diff-op, matched frame & geometry, bidirectional),
             across BOTH Canonical K-Space and Coordinate-Normalized G1-Space (incl. strict
             TUNE->TUNE novel strata for both donor & recipient), ZERO DEV_CONFIRM rules touched.
"""
from __future__ import annotations

import hashlib
import json
import os
import pickle
import sys
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
import torch  # noqa: E402

torch.set_num_threads(2)

SCRIPT_DIR = Path(__file__).resolve().parent
EXP_TP_DIR = SCRIPT_DIR.parent
REPO_ROOT = EXP_TP_DIR.parent.parent
EXP_CM_DIR = REPO_ROOT / "experiments" / "fpi-00-compositional-pilot-0b2bicm-v01"
EXP_BG_DIR = REPO_ROOT / "experiments" / "fpi-00-coordinate-bridge-0b2big-v01"
EXP_SEP_DIR = REPO_ROOT / "experiments" / "fpi-00-functional-separation-0b2biis-v01"
BG_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-coordinate-bridge-0b2big-v01")
TP_CACHE_DIR = Path(r"D:\codex-runs\fpi-00-transplantation-0b2biii-v01")
TP_CACHE_DIR.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-adaptive-frontier-0a3t-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquired-functionality-0b2-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-witness-0b2bi-v01" / "scripts"))
sys.path.insert(0, str(REPO_ROOT / "experiments" / "fpi-00-acquisition-pilot-0b2bip-v01" / "scripts"))
sys.path.insert(0, str(EXP_CM_DIR / "scripts"))
sys.path.insert(0, str(EXP_BG_DIR / "scripts"))
sys.path.insert(0, str(EXP_SEP_DIR / "scripts"))
sys.path.insert(0, str(SCRIPT_DIR))

from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, _RULE_TO_IDX, eval_affine  # noqa: E402
from comp_pilot_models import CompositionalPlasticCTM  # noqa: E402
from coord_bridge_adapter import (  # noqa: E402
    forward_coeffs_x_to_u,
    gf3_rank,
    select_frame_lex_canonical,
    transform_x_to_u,
)
from tp_watchdog import TransplantWatchdog  # noqa: E402

SEEDS = (20261204, 20261205)
CANONICAL_5 = ((0, 0, 0, 0), (1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1))


def _sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as fh:
        while chunk := fh.read(65536):
            h.update(chunk)
    return h.hexdigest()


def _build_episode_dict(
    ep_id: str,
    rule_idx_x: int,
    rule_idx_u: int,
    supp_pts_x: Sequence[Tuple[int, int, int, int]],
    qry_pts_x: Sequence[Tuple[int, int, int, int]],
    frame: Dict[str, Any],
    *,
    is_g1: bool,
    partition_u: str,
) -> Dict[str, Any]:
    rx = ALL_RULES[rule_idx_x]
    ru = ALL_RULES[rule_idx_u]
    supp_x = [(tuple(pt), int(eval_affine(rx, pt))) for pt in supp_pts_x]
    if is_g1:
        supp_u = [(transform_x_to_u(pt, frame), y) for pt, y in supp_x]
        qry_u = [transform_x_to_u(q, frame) for q in qry_pts_x]
        # Verify exact modular parity on every query & support point!
        for x, y in supp_x:
            assert eval_affine(ru, transform_x_to_u(x, frame)) == y
        qry_y = [int(eval_affine(rx, q)) for q in qry_pts_x]
        for q, qy in zip(qry_pts_x, qry_y):
            assert eval_affine(ru, transform_x_to_u(q, frame)) == qy
    else:
        supp_u = list(supp_x)
        qry_u = list(qry_pts_x)
        qry_y = [int(eval_affine(rx, q)) for q in qry_pts_x]

    return {
        "ep_id": ep_id,
        "k_supp": len(supp_u),
        "k_qry": len(qry_u),
        "orig_rule_idx": int(rule_idx_x),
        "rule_idx": int(rule_idx_u),
        "partition_u": partition_u,
        "supp_xy": supp_u,
        "orig_supp_xy": supp_x,
        "qry_pts": qry_u,
        "orig_qry_pts": list(qry_pts_x),
        "qry_tgts": qry_y,
        "_frame": frame,
    }


def _build_canonical_K_pairs(tune_rules: List[int], rng: np.random.Generator) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]]]:
    """
    Pair_K_Compat (54 pairs = 27 DEV_TUNE rules x 2 geometries):
      Same DEV_TUNE rule, canonical frame, distinct 3 redundant points + distinct permutation order.
    Pair_K_Incompat (54 bidirectional pairs = 27 undirected pairs across all 27 DEV_TUNE rules):
      Two distinct DEV_TUNE rules (shift +11 & +17 cyclic in sorted tune_rules), matched canonical basis,
      distinct redundant sets + orders, common 16 queries with >=8 disagreement queries!
    """
    ident_frame = {"policy": "Identity_K", "anchor_t": (0, 0, 0, 0), "basis_support_pts": list(CANONICAL_5), "B": np.eye(4, dtype=np.int64), "B_inv": np.eye(4, dtype=np.int64)}
    non_canon = [x for x in ALL_INPUTS if x not in CANONICAL_5]

    compat_pairs: List[Dict[str, Any]] = []
    p_idx = 0
    for rep in range(2):
        for r_idx in tune_rules:
            perm_pool = rng.permutation(len(non_canon))
            extra_D = [non_canon[int(i)] for i in perm_pool[:3]]
            extra_R = [non_canon[int(i)] for i in perm_pool[3:6]]
            rem = [non_canon[int(i)] for i in perm_pool[6:22]]
            supp_D = list(CANONICAL_5) + extra_D
            supp_R = list(CANONICAL_5) + extra_R
            supp_D = [supp_D[int(j)] for j in rng.permutation(8)]
            supp_R = [supp_R[int(j)] for j in rng.permutation(8)]
            assert set(supp_D) != set(supp_R)
            assert set(rem).isdisjoint(set(supp_D) | set(supp_R))

            d_ep = _build_episode_dict(f"PK_C_{p_idx}_D", r_idx, r_idx, supp_D, rem, ident_frame, is_g1=False, partition_u="DEV_TUNE")
            r_ep = _build_episode_dict(f"PK_C_{p_idx}_R", r_idx, r_idx, supp_R, rem, ident_frame, is_g1=False, partition_u="DEV_TUNE")
            compat_pairs.append({"pair_id": f"PK_Compat_{p_idx}", "pair_class": "A_Compatible", "space": "K", "stratum": "K_TUNE", "rule_D_x": r_idx, "rule_R_x": r_idx, "rule_D_u": r_idx, "rule_R_u": r_idx, "donor": d_ep, "recipient": r_ep, "disagree_mask": [False] * 16, "n_disagree": 0})
            p_idx += 1

    incompat_pairs: List[Dict[str, Any]] = []
    ip_idx = 0
    n_t = len(tune_rules)
    # 27 undirected edges -> 54 bidirectional pairs covering all 27 DEV_TUNE rules symmetrically!
    for i in range(n_t):
        rA = tune_rules[i]
        rB = tune_rules[(i + 7) % n_t]
        assert rA != rB
        for attempt in range(50):
            perm_pool = rng.permutation(len(non_canon))
            extra_1 = [non_canon[int(k)] for k in perm_pool[:3]]
            extra_2 = [non_canon[int(k)] for k in perm_pool[3:6]]
            qry = [non_canon[int(k)] for k in perm_pool[6:22]]
            s1 = [ (list(CANONICAL_5) + extra_1)[int(j)] for j in rng.permutation(8) ]
            s2 = [ (list(CANONICAL_5) + extra_2)[int(j)] for j in rng.permutation(8) ]
            dis = [eval_affine(ALL_RULES[rA], q) != eval_affine(ALL_RULES[rB], q) for q in qry]
            if sum(dis) >= 8:
                break
        assert sum(dis) >= 8
        for dir_tag, rD, rR, sD, sR in (("fwd", rA, rB, s1, s2), ("rev", rB, rA, s2, s1)):
            d_ep = _build_episode_dict(f"PK_I_{ip_idx}_{dir_tag}_D", rD, rD, sD, qry, ident_frame, is_g1=False, partition_u="DEV_TUNE")
            r_ep = _build_episode_dict(f"PK_I_{ip_idx}_{dir_tag}_R", rR, rR, sR, qry, ident_frame, is_g1=False, partition_u="DEV_TUNE")
            dis_dir = [int(dy) != int(ry) for dy, ry in zip(d_ep["qry_tgts"], r_ep["qry_tgts"])]
            assert set(qry).isdisjoint(set(sD) | set(sR))
            incompat_pairs.append({"pair_id": f"PK_Incompat_{ip_idx}_{dir_tag}", "pair_class": "B_Incompatible", "space": "K", "stratum": "K_TUNE", "direction": dir_tag, "rule_D_x": rD, "rule_R_x": rR, "rule_D_u": rD, "rule_R_u": rR, "donor": d_ep, "recipient": r_ep, "disagree_mask": dis_dir, "n_disagree": sum(dis_dir)})
        ip_idx += 1

    return compat_pairs, incompat_pairs


def _sample_lex_anchored_geometry(rng: np.random.Generator) -> Tuple[Dict[str, Any], List[Tuple[int, int, int, int]], List[Tuple[int, int, int, int]], List[Tuple[int, int, int, int]]]:
    """
    Construct TWO distinct 8-point support sets (S_D, S_R) sharing the EXACT SAME public label-free
    G1_lex_canonical frame fr, by keeping all redundant extra points lexicographically AFTER basis_pts[4],
    plus 16 common query points disjoint from S_D U S_R.
    """
    while True:
        # Pick 5 anchor/basis points from ALL_INPUTS[:54] so >= 27 points remain lex strictly above pts[4]
        pts = sorted([ALL_INPUTS[int(i)] for i in rng.choice(54, size=5, replace=False)])
        # Quick rank check: diffs relative to pts[0] must have rank 4 over GF(3)
        t_v = np.array(pts[0], dtype=np.int64)
        diffs = np.array([(np.array(p, dtype=np.int64) - t_v) % 3 for p in pts[1:]], dtype=np.int64)
        if gf3_rank(diffs) != 4:
            continue
        max_idx = ALL_INPUTS.index(pts[-1])
        tail = ALL_INPUTS[max_idx + 1 :]
        if len(tail) < 22:
            continue
        perm = rng.permutation(len(tail))
        extra_D = [tail[int(k)] for k in perm[:3]]
        extra_R = [tail[int(k)] for k in perm[3:6]]
        qry = [tail[int(k)] for k in perm[6:22]]

        sD = [ (pts + extra_D)[int(j)] for j in rng.permutation(8) ]
        sR = [ (pts + extra_R)[int(j)] for j in rng.permutation(8) ]
        fr_D = select_frame_lex_canonical(sD)
        fr_R = select_frame_lex_canonical(sR)
        assert fr_D["anchor_t"] == fr_R["anchor_t"] == pts[0]
        assert np.array_equal(fr_D["B_inv"], fr_R["B_inv"])
        assert set(qry).isdisjoint(set(sD) | set(sR))
        return fr_D, sD, sR, qry


def _build_G1_pairs(
    train_set: set[int],
    tune_set: set[int],
    rng: np.random.Generator,
) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]]]:
    """
    Build locked G1-space pairs covering ONLY authorized DEV_TRAIN | DEV_TUNE rules (ZERO DEV_CONFIRM):
      - Pair_G_Compat (54 pairs): 27 Novel (TUNE -> TUNE) + 27 Seen-Target (TUNE -> TRAIN).
      - Pair_G_Incompat (54 bidirectional pairs = 27 undirected):
          14 undirected (28 directed) strictly Novel (BOTH D & R are TUNE -> TUNE in both frames!)
          13 undirected (26 directed) orig TUNE & trans in TRAIN|TUNE!
    """
    auth_set = train_set | tune_set
    tune_list = sorted(tune_set)

    compat_novel: List[Dict[str, Any]] = []
    compat_train: List[Dict[str, Any]] = []
    incompat_novel: List[Dict[str, Any]] = []
    incompat_mixed: List[Dict[str, Any]] = []

    seen_compat_sig = set()
    seen_incompat_sig = set()

    for _ in range(5000):
        if len(compat_novel) >= 27 and len(compat_train) >= 27 and len(incompat_novel) >= 28 and len(incompat_mixed) >= 26:
            break
        fr, sD, sR, qry = _sample_lex_anchored_geometry(rng)
        tt = []
        tr = []
        for rx in tune_list:
            ru = _RULE_TO_IDX[forward_coeffs_x_to_u(ALL_RULES[rx], fr)]
            if ru in tune_set:
                tt.append((rx, ru))
            elif ru in train_set:
                tr.append((rx, ru))

        # Populate Compat Novel (TUNE -> TUNE)
        if tt and len(compat_novel) < 27:
            rx, ru = tt[int(rng.integers(0, len(tt)))]
            sig = (rx, fr["anchor_t"], tuple(fr["B_inv"].flatten().tolist()))
            if sig not in seen_compat_sig:
                seen_compat_sig.add(sig)
                pid = len(compat_novel)
                d_ep = _build_episode_dict(f"PG_CN_{pid}_D", rx, ru, sD, qry, fr, is_g1=True, partition_u="DEV_TUNE")
                r_ep = _build_episode_dict(f"PG_CN_{pid}_R", rx, ru, sR, qry, fr, is_g1=True, partition_u="DEV_TUNE")
                compat_novel.append({"pair_id": f"PG_Compat_Nov_{pid}", "pair_class": "A_Compatible", "space": "G1", "stratum": "G_Novel", "rule_D_x": rx, "rule_R_x": rx, "rule_D_u": ru, "rule_R_u": ru, "donor": d_ep, "recipient": r_ep, "disagree_mask": [False] * 16, "n_disagree": 0})
                continue

        # Populate Compat TRAIN (TUNE -> DEV_TRAIN)
        if tr and len(compat_train) < 27:
            rx, ru = tr[int(rng.integers(0, len(tr)))]
            pid = len(compat_train)
            d_ep = _build_episode_dict(f"PG_CT_{pid}_D", rx, ru, sD, qry, fr, is_g1=True, partition_u="DEV_TRAIN")
            r_ep = _build_episode_dict(f"PG_CT_{pid}_R", rx, ru, sR, qry, fr, is_g1=True, partition_u="DEV_TRAIN")
            compat_train.append({"pair_id": f"PG_Compat_Trn_{pid}", "pair_class": "A_Compatible", "space": "G1", "stratum": "G_Train", "rule_D_x": rx, "rule_R_x": rx, "rule_D_u": ru, "rule_R_u": ru, "donor": d_ep, "recipient": r_ep, "disagree_mask": [False] * 16, "n_disagree": 0})
            continue

        # Populate Incompat Novel (BOTH rules TUNE -> TUNE, >=8 disagreement queries)
        if len(tt) >= 2 and len(incompat_novel) < 28:
            iA, iB = rng.choice(len(tt), size=2, replace=False)
            rxA, ruA = tt[int(iA)]
            rxB, ruB = tt[int(iB)]
            dis = [eval_affine(ALL_RULES[rxA], q) != eval_affine(ALL_RULES[rxB], q) for q in qry]
            if sum(dis) >= 8:
                sig = (min(rxA, rxB), max(rxA, rxB), fr["anchor_t"])
                if sig not in seen_incompat_sig:
                    seen_incompat_sig.add(sig)
                    idx_u = len(incompat_novel) // 2
                    for dtag, rDx, rDu, rRx, rRu, s1, s2 in (("fwd", rxA, ruA, rxB, ruB, sD, sR), ("rev", rxB, ruB, rxA, ruA, sR, sD)):
                        d_ep = _build_episode_dict(f"PG_IN_{idx_u}_{dtag}_D", rDx, rDu, s1, qry, fr, is_g1=True, partition_u="DEV_TUNE")
                        r_ep = _build_episode_dict(f"PG_IN_{idx_u}_{dtag}_R", rRx, rRu, s2, qry, fr, is_g1=True, partition_u="DEV_TUNE")
                        dd = [int(dy) != int(ry) for dy, ry in zip(d_ep["qry_tgts"], r_ep["qry_tgts"])]
                        incompat_novel.append({"pair_id": f"PG_Incompat_Nov_{idx_u}_{dtag}", "pair_class": "B_Incompatible", "space": "G1", "stratum": "G_Novel", "direction": dtag, "rule_D_x": rDx, "rule_R_x": rRx, "rule_D_u": rDu, "rule_R_u": rRu, "donor": d_ep, "recipient": r_ep, "disagree_mask": dd, "n_disagree": sum(dd)})
                    continue

        # Populate Incompat Auth (orig in TUNE, trans in DEV_TRAIN|DEV_TUNE)
        both_auth = tt + tr
        if len(both_auth) >= 2 and len(incompat_mixed) < 26:
            iA, iB = rng.choice(len(both_auth), size=2, replace=False)
            rxA, ruA = both_auth[int(iA)]
            rxB, ruB = both_auth[int(iB)]
            pA = "DEV_TUNE" if ruA in tune_set else "DEV_TRAIN"
            pB = "DEV_TUNE" if ruB in tune_set else "DEV_TRAIN"
            dis = [eval_affine(ALL_RULES[rxA], q) != eval_affine(ALL_RULES[rxB], q) for q in qry]
            if sum(dis) >= 8:
                idx_u = len(incompat_mixed) // 2
                for dtag, rDx, rDu, pD, rRx, rRu, pR, s1, s2 in (("fwd", rxA, ruA, pA, rxB, ruB, pB, sD, sR), ("rev", rxB, ruB, pB, rxA, ruA, pA, sR, sD)):
                    d_ep = _build_episode_dict(f"PG_IM_{idx_u}_{dtag}_D", rDx, rDu, s1, qry, fr, is_g1=True, partition_u=pD)
                    r_ep = _build_episode_dict(f"PG_IM_{idx_u}_{dtag}_R", rRx, rRu, s2, qry, fr, is_g1=True, partition_u=pR)
                    dd = [int(dy) != int(ry) for dy, ry in zip(d_ep["qry_tgts"], r_ep["qry_tgts"])]
                    incompat_mixed.append({"pair_id": f"PG_Incompat_Auth_{idx_u}_{dtag}", "pair_class": "B_Incompatible", "space": "G1", "stratum": f"{pD}_to_{pR}", "direction": dtag, "rule_D_x": rDx, "rule_R_x": rRx, "rule_D_u": rDu, "rule_R_u": rRu, "donor": d_ep, "recipient": r_ep, "disagree_mask": dd, "n_disagree": sum(dd)})

    assert len(compat_novel) == 27 and len(compat_train) == 27
    assert len(incompat_novel) == 28 and len(incompat_mixed) == 26
    return compat_novel + compat_train, incompat_novel + incompat_mixed


def _pair_census(pairs: List[Dict[str, Any]], label: str) -> Dict[str, Any]:
    return {
        "label": label,
        "n_pairs": len(pairs),
        "unique_orig_donor_rules": len({p["rule_D_x"] for p in pairs}),
        "unique_orig_recip_rules": len({p["rule_R_x"] for p in pairs}),
        "unique_u_donor_rules": len({p["rule_D_u"] for p in pairs}),
        "unique_u_recip_rules": len({p["rule_R_u"] for p in pairs}),
        "unique_geometries": len({(tuple(x for x, _ in p["donor"]["orig_supp_xy"]), tuple(x for x, _ in p["recipient"]["orig_supp_xy"])) for p in pairs}),
        "mean_disagree_queries": round(float(np.mean([p["n_disagree"] for p in pairs])), 3),
        "total_disagree_queries": int(sum(p["n_disagree"] for p in pairs)),
        "stratum_counts": dict(Counter(p["stratum"] for p in pairs)),
    }


def main() -> None:
    prio = configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = TransplantWatchdog(base_rss_mib=base_rss, poll_interval_s=0.25)

    # ------------------------------------------------------------------
    # Gate 00 & Gate 01: Checkpoint, Code & Predecessor Reconciliation
    # ------------------------------------------------------------------
    s0 = wd.start_phase("Gate00_02_Custody_And_Pair_Lock")

    sep_ckpt = json.loads((EXP_SEP_DIR / "FROZEN-CHECKPOINT-INTEGRITY.json").read_text(encoding="utf-8"))
    principal_ckpts = sep_ckpt["principal_K_M11"]

    host_specs: Dict[str, Any] = {}
    for fit_key, info in principal_ckpts.items():
        p = Path(info["path"])
        f_sha = _sha256_file(p)
        seed = int(fit_key.split("_s")[1].split("_")[0])
        m = CompositionalPlasticCTM("M11", seed=seed)
        m.load_state_dict(torch.load(p, map_location="cpu", weights_only=True))
        ms_sha = model_state_sha256(m)
        assert f_sha == info["file_sha256"] and ms_sha == info["model_state_sha256"]
        host_specs[fit_key] = {
            "path": str(p),
            "file_sha256": f_sha,
            "model_state_sha256": ms_sha,
            "verified_unchanged": True,
            "active_ctx": 0,
            "P_ctx0_shape": [16, 16],
            "P_ctx1_shape": [16, 16],
            "M_payload_shape": [8, 8],
            "M_meta_shape": [8, 4],
            "M_meta_initial_value": -1.0,
            "h_shape": [64],
            "C_omega_signature": "Linear(320, 15) -> view(5, 3) -> softmax",
            "param_census": m.parameter_census(),
        }

    governing_code_hashes = {
        "fpi_0b1_models.py": _sha256_file(REPO_ROOT / "experiments" / "fpi-00-plastic-interface-0b-v01" / "scripts" / "fpi_0b1_models.py"),
        "comp_pilot_models.py": _sha256_file(EXP_CM_DIR / "scripts" / "comp_pilot_models.py"),
        "coord_bridge_adapter.py": _sha256_file(EXP_BG_DIR / "scripts" / "coord_bridge_adapter.py"),
        "tp_watchdog.py": _sha256_file(SCRIPT_DIR / "tp_watchdog.py"),
    }

    # Exact forensic audit of Stage 0B.2B-II-S failed setup count (6 script failures + 1 print helper vs 3 recorded)
    sep_transcript_audit = {
        "ledger_0b2biis_claimed_failed_runs": 3,
        "ledger_0b2biis_estimated_failed_cpu_s": 2.0,
        "ledger_0b2biis_measured_clean_cpu_s": 17.2188,
        "ledger_0b2biis_reported_total_cpu_s": 19.2188,
        "actual_transcript_failed_invocations": {
            "failed_script_runs_run_0b2biis_gate00_02": 6,
            "failed_script_lines_and_wall_s": [
                {"transcript_line": 4088, "wall_s": 6, "error": "ModuleNotFoundError: No module named 'fpi_0b2a_models'"},
                {"transcript_line": 4092, "wall_s": 5, "error": "KeyError: 'confirm_rules'"},
                {"transcript_line": 4098, "wall_s": 5, "error": "KeyError: 'train_rules'"},
                {"transcript_line": 4111, "wall_s": 5, "error": "KeyError: 'DEV_CONFIRM_0B2B'"},
                {"transcript_line": 4117, "wall_s": 5, "error": "FileNotFoundError: COMPOSITIONAL-MATCHED-RESULTS.json"},
                {"transcript_line": 4127, "wall_s": 6, "error": "KeyError: 'K_M11_s20261204'"},
            ],
            "failed_postrun_inline_print_helper": {"count": 1, "transcript_line": 4144, "wall_s": 4, "error": "SyntaxError: unterminated string literal"},
            "total_failed_setup_wall_s": 32,
            "reconciled_finding": (
                "NEGATIVE-DATA-LEDGER.md and RESOURCE-LEDGER.jsonl undercounted 6 fail-fast setup runs of run_0b2biis_gate00_02.py as 3. "
                "Measured clean CPU remains 17.2188 s (0.7969 + 16.4219), separately distinguished from the estimated 2.0 CPU-s billed "
                "for failed pre-execution setup (actual torch import CPU over 6 fail-fast runs is ~2.0-3.6 CPU-s across 32 s wall). "
                "No predecessor scripts were rerun."
            ),
        },
        "current_stage_policy": "Stage 0B.2B-III-T0 logs exact measured CPU for EVERY command invocation, passing or failing.",
    }

    # ------------------------------------------------------------------
    # Gate 02: Locked Donor/Recipient Pair Construction
    # ------------------------------------------------------------------
    with open(BG_CACHE_DIR / "bg_world_bundle.pkl", "rb") as fh:
        bg_wb = pickle.load(fh)
    rs = bg_wb["rule_splits"]
    train_set = set(rs["DEV_TRAIN"])
    tune_set = set(rs["DEV_TUNE"])
    auth_set = train_set | tune_set
    sealed_set = set(rs["DEV_CONFIRM_SEALED"])
    preflight_set = set(rs["DEV_PREFLIGHT"])
    assert len(sealed_set) == 54

    rng = np.random.default_rng(20261355)
    pk_compat, pk_incompat = _build_canonical_K_pairs(sorted(tune_set), rng)
    pg_compat, pg_incompat = _build_G1_pairs(train_set, tune_set, rng)

    # Hard Firewall verification across ALL 216 pairs (432 instances): ZERO preflight/confirm in x OR u!
    all_pair_lists = (pk_compat, pk_incompat, pg_compat, pg_incompat)
    for plist in all_pair_lists:
        for p in plist:
            assert int(p["rule_D_x"]) in auth_set and int(p["rule_R_x"]) in auth_set
            assert int(p["rule_D_u"]) in auth_set and int(p["rule_R_u"]) in auth_set
            assert int(p["rule_D_u"]) not in sealed_set and int(p["rule_R_u"]) not in sealed_set
            assert int(p["rule_D_u"]) not in preflight_set and int(p["rule_R_u"]) not in preflight_set
            d_s = {tuple(x) for x, _ in p["donor"]["orig_supp_xy"]}
            r_s = {tuple(x) for x, _ in p["recipient"]["orig_supp_xy"]}
            q_s = set(p["donor"]["orig_qry_pts"])
            assert q_s == set(p["recipient"]["orig_qry_pts"])
            assert q_s.isdisjoint(d_s | r_s)
            if p["pair_class"] == "A_Compatible":
                assert p["rule_D_x"] == p["rule_R_x"] and p["rule_D_u"] == p["rule_R_u"]
            else:
                assert p["rule_D_x"] != p["rule_R_x"] and p["rule_D_u"] != p["rule_R_u"]

    pop_summary = {
        "historical_anchors_preserved": {"Pop_K": 108, "Pop_G": 79, "Pop_G_Novel": 18, "dev_confirm_sealed": 54},
        "constructed_diagnostic_pairs": {
            "Pair_K_Compat": _pair_census(pk_compat, "Canonical K Compatible (Same TUNE Op, Distinct History)"),
            "Pair_K_Incompat": _pair_census(pk_incompat, "Canonical K Incompatible (Diff TUNE Ops, Bidirectional)"),
            "Pair_G_Compat": _pair_census(pg_compat, "G1 Compatible (Same Op & G1 Frame, Distinct History)"),
            "Pair_G_Compat_Novel_Sub": _pair_census([p for p in pg_compat if p["stratum"] == "G_Novel"], "G1 Compatible Strict TUNE->TUNE Sub-cohort"),
            "Pair_G_Incompat": _pair_census(pg_incompat, "G1 Incompatible (Diff Ops, Same G1 Frame, Bidirectional)"),
            "Pair_G_Incompat_Novel_Sub": _pair_census([p for p in pg_incompat if p["stratum"] == "G_Novel"], "G1 Incompatible Strict Both-Unseen Sub-cohort"),
        },
        "total_constructed_pairs": 216,
        "total_episode_instances": 432,
        "dev_confirm_materialized": False,
    }

    e0 = wd.stop_phase("Gate00_02_Custody_And_Pair_Lock")

    with open(TP_CACHE_DIR / "tp_pair_bundle.pkl", "wb") as fh:
        pickle.dump({
            "host_specs": host_specs,
            "pk_compat": pk_compat,
            "pk_incompat": pk_incompat,
            "pg_compat": pg_compat,
            "pg_incompat": pg_incompat,
            "gates00_02_wd": wd.summary(),
        }, fh)

    (EXP_TP_DIR / "COMPATIBLE-HOST-AND-FRAME-RECEIPTS.json").write_text(
        json.dumps({"principal_hosts": host_specs, "governing_code_sha256": governing_code_hashes, "predecessor_0b2biis_setup_audit": sep_transcript_audit, "watchdog_gates00_02": wd.summary()}, indent=2),
        encoding="utf-8",
    )
    (EXP_TP_DIR / "DONOR-RECIPIENT-POPULATION-LOCK.json").write_text(
        json.dumps(pop_summary, indent=2),
        encoding="utf-8",
    )

    print(
        f"[Gates 00-02 COMPLETE] cpu={wd.max_cum_cpu_s:.4f}s avail={wd.min_avail_ram_mib:.2f}MiB samples={wd.sample_count}\n"
        f"  Pair counts: K_Compat={len(pk_compat)} K_Incompat={len(pk_incompat)} G_Compat={len(pg_compat)} (Nov=27) G_Incompat={len(pg_incompat)} (Nov=28)"
    )


if __name__ == "__main__":
    main()
