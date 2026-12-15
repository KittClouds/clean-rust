"""
FPI-00 Stage 0B.2B-III-H1 · Gates 05-07:
  - Builds canonical (Pop_K_Canon: 27 DEV_TUNE x 8 = 216 histories),
    strict coordinate-assisted G1 (Pop_G_Coord: 24 candidates/rule -> DEV_TUNE->DEV_TUNE only),
    and separate arbitrary rank-4 correlated diagnostic (Pop_Arb_Rank4: 54 histories).
  - Enforces prefix rank=4 (exact 3^(5-4)=3 compatible rules, 27 det / 54 unres on 81 domain),
    resolving suffix rank=5 (resolves at suffix idx 0 -> step t=4, rank 4->5),
    redundant suffix rank=4 (unchanged rank=4, 4 distinct lawful points),
    disjoint 16-query common bank (8 prefix-determined + 8 newly-resolved/unresolved).
  - Computes exact public-information GF(3) uniform posteriors across all 243 rules at H0..H4.
  - Strictly excludes DEV_CONFIRM (54 rules), DEV_PREFLIGHT (27), and TRAIN (135).
"""
from __future__ import annotations

import hashlib
import json
import pickle
import sys
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

import numpy as np

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

from h1_core import (  # noqa: E402
    EXP_H1_DIR,
    H1_CACHE_DIR,
    H1Watchdog,
    exact_gf3_public_posterior,
    gf3_rref_rank,
)
from fpi_0a3t_env import configure_cpu_process, sample_process_tree_rss_mib  # noqa: E402
from e2op_pilot_env import load_permitted_rule_splits  # noqa: E402
from ternary_affine_witness import ALL_INPUTS, ALL_RULES, _RULE_TO_IDX, eval_affine  # noqa: E402
from coord_bridge_adapter import forward_coeffs_x_to_u, gf3_inv_nxn, gf3_rank, transform_u_to_x, transform_x_to_u  # noqa: E402

E_BASIS = [(1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)]
ZERO4 = (0, 0, 0, 0)


def _add3(a: Sequence[int], b: Sequence[int], ca: int = 1, cb: int = 1) -> Tuple[int, int, int, int]:
    return tuple((ca * a[k] + cb * b[k]) % 3 for k in range(4))  # type: ignore[return-value]


def _build_u_geometry(missing_coord: int, rng: np.random.Generator) -> Dict[str, Any]:
    """
    Construct one exact canonical prefix (rank 4, {0, e_i, e_j, e_k}),
    resolving suffix (4 distinct points incl e_m at suffix pos 0 -> rank 5),
    redundant suffix (4 distinct points inside {0, e_i, e_j, e_k} span -> rank 4),
    and 16 disjoint common queries (exact 8 determined x_m==0 + 8 unresolved x_m!=0).
    """
    present = [c for c in range(4) if c != missing_coord]
    ei, ej, ek = E_BASIS[present[0]], E_BASIS[present[1]], E_BASIS[present[2]]
    em = E_BASIS[missing_coord]

    # Prefix: 4 points in exact rank-4 subspace (missing e_m)
    prefix_u = [ZERO4, ei, ej, ek]
    rng.shuffle(prefix_u[1:])  # randomize presentation order of the 3 units (anchor 0 first, or shuffle all 4 carefully)
    # Keep 0 or shuffled unit order; 0+3 units in shuffled order always gives rank 4!
    perm_idx = rng.permutation(4).tolist()
    prefix_u = [prefix_u[k] for k in perm_idx]

    # Resolving suffix: FIRST point is e_m (resolves ambiguity immediately at t=4!), next 3 distinct in full span
    res_pool_rest = [
        _add3(em, ei, 1, 1),
        _add3(em, ZERO4, 2, 0),
        _add3(em, ej, 1, 1),
        _add3(em, ek, 1, 1),
        _add3(em, ei, 2, 1),
        _add3(em, ej, 1, 2),
    ]
    rng.shuffle(res_pool_rest)
    res_suffix_u = [em] + res_pool_rest[:3]

    # Redundant suffix: 4 distinct points strictly in x_m == 0 plane disjoint from prefix
    red_pool = [
        _add3(ei, ej, 1, 1),
        _add3(ej, ek, 1, 1),
        _add3(ei, ek, 1, 1),
        _add3(ei, ZERO4, 2, 0),
        _add3(ej, ZERO4, 2, 0),
        _add3(ek, ZERO4, 2, 0),
        _add3(_add3(ei, ej), ek, 1, 1),
    ]
    rng.shuffle(red_pool)
    red_suffix_u = red_pool[:4]

    used = set(prefix_u) | set(res_suffix_u) | set(red_suffix_u)
    assert len(used) == 12, "Expected 12 distinct support points across prefix + res + red"

    # Common 16 disjoint queries: 8 in x_m==0 (initially determined) + 8 in x_m!=0 (newly resolved in res, unresolved in red)
    det_cands = [pt for pt in ALL_INPUTS if pt[missing_coord] == 0 and pt not in used]
    unres_cands = [pt for pt in ALL_INPUTS if pt[missing_coord] != 0 and pt not in used]
    assert len(det_cands) >= 8 and len(unres_cands) >= 8
    rng.shuffle(det_cands)
    rng.shuffle(unres_cands)
    qry_u = det_cands[:8] + unres_cands[:8]
    q_strat_labels = ["initially_determined"] * 8 + ["initially_unresolved"] * 8
    return {
        "missing_coord": missing_coord,
        "prefix_u": prefix_u,
        "res_suffix_u": res_suffix_u,
        "red_suffix_u": red_suffix_u,
        "qry_u": qry_u,
        "qry_stratum": q_strat_labels,
    }


def _make_episode_record(
    *,
    ep_id: str,
    orig_rule_idx: int,
    rule_idx: int,
    is_g1: bool,
    frame_name: str,
    u_geom: Dict[str, Any],
    frame_info: Optional[Dict[str, Any]] = None,
    orig_prefix_x: Optional[List[Tuple[int, int, int, int]]] = None,
    orig_res_x: Optional[List[Tuple[int, int, int, int]]] = None,
    orig_red_x: Optional[List[Tuple[int, int, int, int]]] = None,
    orig_qry_x: Optional[List[Tuple[int, int, int, int]]] = None,
) -> Dict[str, Any]:
    rule_u = ALL_RULES[rule_idx]
    rule_orig = ALL_RULES[orig_rule_idx]

    pre_u = u_geom["prefix_u"]
    res_u = u_geom["res_suffix_u"]
    red_u = u_geom["red_suffix_u"]
    qry_u = u_geom["qry_u"]

    pre_xy = [(pt, int(eval_affine(rule_u, pt))) for pt in pre_u]
    res_xy = [(pt, int(eval_affine(rule_u, pt))) for pt in res_u]
    red_xy = [(pt, int(eval_affine(rule_u, pt))) for pt in red_u]
    qry_tgts = [int(eval_affine(rule_u, pt)) for pt in qry_u]

    if orig_prefix_x is not None:
        orig_pre_xy = [(pt, int(eval_affine(rule_orig, pt))) for pt in orig_prefix_x]
        orig_res_xy = [(pt, int(eval_affine(rule_orig, pt))) for pt in orig_res_x]
        orig_red_xy = [(pt, int(eval_affine(rule_orig, pt))) for pt in orig_red_x]
        # Verify exact algebraic label parity between orig_rule(x) and trans_rule(u)!
        for (_, yo), (_, yu) in zip(orig_pre_xy + orig_res_xy + orig_red_xy, pre_xy + res_xy + red_xy):
            assert yo == yu
        for xo, yq in zip(orig_qry_x, qry_tgts):
            assert int(eval_affine(rule_orig, xo)) == yq
    else:
        orig_pre_xy, orig_res_xy, orig_red_xy = pre_xy, res_xy, red_xy

    # Compute exact GF(3) uniform posteriors across H0 (prefix=4), H1..H4 for BOTH Resolving & Redundant!
    post_pre = exact_gf3_public_posterior(pre_xy, np.array(qry_u, dtype=np.int64))
    assert post_pre["rank"] == 4 and post_pre["n_compatible_rules"] == 3 and post_pre["det81_count"] == 27
    assert int(np.sum(post_pre["determined_mask"][:8])) == 8 and int(np.sum(post_pre["determined_mask"][8:])) == 0

    post_res_steps = []
    cur_res = list(pre_xy)
    for ev in res_xy:
        cur_res.append(ev)
        pr = exact_gf3_public_posterior(cur_res, np.array(qry_u, dtype=np.int64))
        post_res_steps.append(pr)
    assert post_res_steps[0]["rank"] == 5 and post_res_steps[3]["rank"] == 5
    assert int(np.sum(post_res_steps[3]["determined_mask"])) == 16 and post_res_steps[3]["det81_count"] == 81

    post_red_steps = []
    cur_red = list(pre_xy)
    for ev in red_xy:
        cur_red.append(ev)
        pd = exact_gf3_public_posterior(cur_red, np.array(qry_u, dtype=np.int64))
        assert pd["rank"] == 4 and pd["det81_count"] == 27
        post_red_steps.append(pd)
    assert int(np.sum(post_red_steps[3]["determined_mask"][:8])) == 8 and int(np.sum(post_red_steps[3]["determined_mask"][8:])) == 0

    return {
        "ep_id": ep_id,
        "orig_rule_idx": int(orig_rule_idx),
        "rule_idx": int(rule_idx),
        "is_g1": bool(is_g1),
        "frame_name": frame_name,
        "missing_coord": int(u_geom["missing_coord"]),
        "prefix_xy": pre_xy,
        "res_suffix_xy": res_xy,
        "red_suffix_xy": red_xy,
        "qry_pts": qry_u,
        "qry_tgts": qry_tgts,
        "qry_stratum": u_geom["qry_stratum"],
        "orig_prefix_xy": orig_pre_xy,
        "orig_res_suffix_xy": orig_res_xy,
        "orig_red_suffix_xy": orig_red_xy,
        "orig_qry_pts": orig_qry_x if orig_qry_x is not None else qry_u,
        "exact_posteriors": {
            "H0_prefix": post_pre,
            "res_steps": post_res_steps,
            "red_steps": post_red_steps,
        },
        "frame_disclosed_advance_geom": frame_info,
    }


def _random_gl4_gf3(rng: np.random.Generator) -> np.ndarray:
    while True:
        M = rng.integers(0, 3, size=(4, 4), dtype=np.int64)
        if gf3_rank(M) == 4 and not np.array_equal(M, np.eye(4, dtype=np.int64)):
            return M


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    with open(H1_CACHE_DIR / "gates01_04_cache.pkl", "rb") as fh:
        g01 = pickle.load(fh)
    prior_cpu = float(g01["receipts"]["watchdog_phase"]["cum_cpu_s"])
    wd = H1Watchdog(base_rss_mib=base_rss, prior_cpu_s=prior_cpu, poll_interval_s=0.25)
    wd.start_phase("Gates05_07_Populations_And_Posterior")

    splits = load_permitted_rule_splits()
    tune_rules = sorted(int(r) for r in splits["DEV_TUNE_0B2B"])
    tune_set = set(tune_rules)
    train_set = set(int(r) for r in splits["DEV_TRAIN_0B2B"])
    preflight_set = set(int(r) for r in splits["DEV_PREFLIGHT_0B2B"])
    all_permitted = tune_set | train_set | preflight_set
    assert len(tune_rules) == 27 and len(all_permitted) == 189
    assert (243 - len(all_permitted)) == 54  # 54 DEV_CONFIRM sealed rules untouched!

    rng = np.random.default_rng(20263501)

    # 1. Pop_K_Canon: 27 DEV_TUNE rules x 8 histories = 216 paired episodes (counterbalanced missing_coord 0..3 x 2)
    pop_K: List[Dict[str, Any]] = []
    for ri in tune_rules:
        for h_i in range(8):
            mc = h_i % 4
            ug = _build_u_geometry(mc, rng)
            pop_K.append(_make_episode_record(
                ep_id=f"H1_K_r{ri:03d}_h{h_i}",
                orig_rule_idx=ri,
                rule_idx=ri,
                is_g1=False,
                frame_name="K",
                u_geom=ug,
            ))

    # 2. Pop_G_Coord: 24 candidates/rule over 27 DEV_TUNE rules = 648 candidates -> strict DEV_TUNE->DEV_TUNE admission
    # Uses public fixed basis transform x = B u + t (B non-identity GL(4, F_3), t in F_3^4),
    # disclosed explicitly as fixed advance public operand geometry bridging Resolving & Redundant cleanly.
    pop_G: List[Dict[str, Any]] = []
    excl_counts = Counter()
    for ri in tune_rules:
        orig_rule = ALL_RULES[ri]
        for c_i in range(24):
            mc = c_i % 4
            ug = _build_u_geometry(mc, rng)
            B = _random_gl4_gf3(rng)
            B_inv = gf3_inv_nxn(B)
            t_arr = rng.integers(0, 3, size=4, dtype=np.int64)
            fr = {"policy": "G1_fixed_advance_public_frame", "anchor_t": tuple(int(v) for v in t_arr), "B": B, "B_inv": B_inv}
            trans_w, trans_b = forward_coeffs_x_to_u(orig_rule, fr)
            trans_ri = int(_RULE_TO_IDX[(trans_w, trans_b)])
            if trans_ri in train_set:
                excl_counts["EXCLUDED_IN_TRAIN"] += 1
                continue
            if trans_ri in preflight_set:
                excl_counts["EXCLUDED_IN_DEV_PREFLIGHT"] += 1
                continue
            if trans_ri not in tune_set:
                excl_counts["EXCLUDED_DEV_CONFIRM_SEALED"] += 1
                continue
            # Admitted strict DEV_TUNE -> DEV_TUNE!
            orig_pre = [transform_u_to_x(pt, fr) for pt in ug["prefix_u"]]
            orig_res = [transform_u_to_x(pt, fr) for pt in ug["res_suffix_u"]]
            orig_red = [transform_u_to_x(pt, fr) for pt in ug["red_suffix_u"]]
            orig_qry = [transform_u_to_x(pt, fr) for pt in ug["qry_u"]]
            pop_G.append(_make_episode_record(
                ep_id=f"H1_G_r{ri:03d}_c{c_i:02d}",
                orig_rule_idx=ri,
                rule_idx=trans_ri,
                is_g1=True,
                frame_name="G1",
                u_geom=ug,
                frame_info={"anchor_t": fr["anchor_t"], "B": B.tolist()},
                orig_prefix_x=orig_pre,
                orig_res_x=orig_res,
                orig_red_x=orig_red,
                orig_qry_x=orig_qry,
            ))

    # 3. Arbitrary Rank-4 Correlated Diagnostic (Section 9.6): 27 DEV_TUNE x 2 = 54 episodes
    # Prefix = {0, e0, e1, e0+e1+e2+e3} -> correlated unknown (w2, w3)! (w2+w3 known, diff unknown)
    pop_arb: List[Dict[str, Any]] = []
    for ri in tune_rules:
        rule_u = ALL_RULES[ri]
        for a_i in range(2):
            pre_u = [ZERO4, E_BASIS[0], E_BASIS[1], (1, 1, 1, 1)]
            # Resolving: add e2 (breaks w2+w3 correlation -> rank 5!) + 3 distinct
            res_u = [E_BASIS[2], (0, 0, 2, 0), (1, 0, 1, 0), (0, 1, 0, 1)]
            # Redundant: points inside span{e0, e1, (1,1,1,1)} so rank stays 4: e.g. e0+e1, 2*e0, 2*e1, (0,0,1,1)
            red_u = [(1, 1, 0, 0), (2, 0, 0, 0), (0, 2, 0, 0), (0, 0, 1, 1)]
            used = set(pre_u) | set(res_u) | set(red_u)
            det_c = [pt for pt in ALL_INPUTS if pt[2] == pt[3] and pt not in used]
            unres_c = [pt for pt in ALL_INPUTS if pt[2] != pt[3] and pt not in used]
            rng.shuffle(det_c)
            rng.shuffle(unres_c)
            qry_u = det_c[:8] + unres_c[:8]
            pre_xy = [(pt, int(eval_affine(rule_u, pt))) for pt in pre_u]
            res_xy = [(pt, int(eval_affine(rule_u, pt))) for pt in res_u]
            red_xy = [(pt, int(eval_affine(rule_u, pt))) for pt in red_u]
            qry_tgts = [int(eval_affine(rule_u, pt)) for pt in qry_u]
            p_pre = exact_gf3_public_posterior(pre_xy, np.array(qry_u, dtype=np.int64))
            p_res = exact_gf3_public_posterior(pre_xy + res_xy, np.array(qry_u, dtype=np.int64))
            p_red = exact_gf3_public_posterior(pre_xy + red_xy, np.array(qry_u, dtype=np.int64))
            assert p_pre["rank"] == 4 and p_res["rank"] == 5 and p_red["rank"] == 4
            pop_arb.append({
                "ep_id": f"H1_ARB_r{ri:03d}_a{a_i}",
                "orig_rule_idx": ri,
                "rule_idx": ri,
                "is_g1": False,
                "frame_name": "K_arb_rank4",
                "prefix_xy": pre_xy,
                "res_suffix_xy": res_xy,
                "red_suffix_xy": red_xy,
                "qry_pts": qry_u,
                "qry_tgts": qry_tgts,
                "qry_stratum": ["initially_determined"] * 8 + ["initially_unresolved"] * 8,
                "exact_posteriors": {"H0_prefix": p_pre, "H4_res": p_res, "H4_red": p_red},
            })

    # Verify firewall: 0 rules outside DEV_TUNE across ALL populations!
    used_rules = (
        {e["rule_idx"] for e in pop_K}
        | {e["orig_rule_idx"] for e in pop_G}
        | {e["rule_idx"] for e in pop_G}
        | {e["rule_idx"] for e in pop_arb}
    )
    assert used_rules <= tune_set and len(used_rules & (all_permitted - tune_set)) == 0

    end_wd = wd.stop_phase("Gates05_07_Populations_And_Posterior")

    pop_lock = {
        "run_id": "FPI-00-0B2BIII-H1-CONTINUATION-V01",
        "dev_confirm_rules_sealed": 54,
        "dev_confirm_materialized": False,
        "train_preflight_rule_overlap": 0,
        "Pop_K_Canon": {
            "n_episodes": len(pop_K),
            "n_unique_rules": len({e["rule_idx"] for e in pop_K}),
            "missing_coord_balance": dict(sorted(Counter(e["missing_coord"] for e in pop_K).items())),
            "prefix_rank": 4,
            "resolving_final_rank": 5,
            "redundant_final_rank": 4,
            "queries_per_ep": 16,
            "query_stratification": "8 initially_determined + 8 initially_unresolved",
        },
        "Pop_G_Coord_Novel": {
            "candidate_geometries_screened": 27 * 24,
            "admitted_strict_DEV_TUNE_to_DEV_TUNE": len(pop_G),
            "unique_orig_rules": len({e["orig_rule_idx"] for e in pop_G}),
            "unique_trans_rules": len({e["rule_idx"] for e in pop_G}),
            "missing_coord_balance": dict(sorted(Counter(e["missing_coord"] for e in pop_G).items())),
            "exclusions": dict(excl_counts),
            "streaming_disclosure": "Fixed G1 frame built from public advance operand basis (no labels) kept constant across Resolving & Redundant.",
        },
        "Pop_Arb_Rank4_Diagnostic": {
            "n_episodes": len(pop_arb),
            "n_unique_rules": len({e["rule_idx"] for e in pop_arb}),
            "note": "Reported separately from Pop_K_Canon & Pop_G_Coord_Novel (coupled w2,w3 posterior).",
        },
        "watchdog_phase": end_wd,
    }
    with open(EXP_H1_DIR / "CONTINUATION-POPULATION-LOCK.json", "w", encoding="utf-8") as fh:
        json.dump(pop_lock, fh, indent=2)
    with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "wb") as fh:
        pickle.dump({"pop_K": pop_K, "pop_G": pop_G, "pop_arb": pop_arb, "pop_lock": pop_lock}, fh)

    print("GATES 05-07 PASS:", json.dumps({
        "Pop_K": pop_lock["Pop_K_Canon"]["n_episodes"],
        "Pop_G": pop_lock["Pop_G_Coord_Novel"]["admitted_strict_DEV_TUNE_to_DEV_TUNE"],
        "Pop_G_orig_trans_rules": [pop_lock["Pop_G_Coord_Novel"]["unique_orig_rules"], pop_lock["Pop_G_Coord_Novel"]["unique_trans_rules"]],
        "Pop_G_missing_balance": pop_lock["Pop_G_Coord_Novel"]["missing_coord_balance"],
        "Pop_Arb": pop_lock["Pop_Arb_Rank4_Diagnostic"]["n_episodes"],
        "cum_cpu_s": end_wd["cum_cpu_s"],
    }, indent=2))


if __name__ == "__main__":
    main()
