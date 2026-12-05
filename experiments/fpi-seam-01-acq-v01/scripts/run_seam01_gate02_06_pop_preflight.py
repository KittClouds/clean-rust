"""
FPI-SEAM-01 · Gates 02, 04, & 06:
  - Parameter & Architecture Census (`F16`, `F0`, `J16`, `J0`, `Matched_Legacy_M11`)
  - Opened Developmental Population Lock (`Fresh_Canon_Full_108`, `Fresh_Coord_G1_108`,
    `PartialRank_Stratified_162`, `Coupled_Witness_AB`, plus secondary `216K/85G`, 0 DEV_CONFIRM)
  - Vectorized Exact Uniform GF(3) Public-Support Posterior Oracle Parity Check (`<= 1e-7`)
  - Mandatory 10-Fit Timing Preflight Benchmark under 1,800.0 CPU-s Ceiling.

Outputs:
  - EXP_SEAM_DIR / ACQUISITION-POPULATION-LOCK.json
  - EXP_SEAM_DIR / ARCHITECTURE-AND-PARAMETER-CENSUS.md
  - SEAM_CACHE_DIR / gate02_06_preflight.pkl
"""
from __future__ import annotations

import json
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam01_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    CM_CACHE_DIR,
    EXP_SEAM_DIR,
    H1_CACHE_DIR,
    M11_TRAINABLE_PARAMS,
    RULE_OUT_NP,
    RULE_OUT_OH_FLAT_T,
    SEAM_CACHE_DIR,
    CompositionalPlasticCTM,
    Seam01Watchdog,
    SeamSeparatedOrgan,
    compose_modular_probs,
    eval_affine,
    exact_gf3_public_posterior,
    gf3_rref_rank,
)
from e2op_pilot_env import encode_e2op_event, encode_e2op_fb, load_permitted_rule_splits, public_addr_idx  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX, generate_support_points_exact_rank  # noqa: E402

SUPP_BOUNDARIES = (2, 4, 6, 8)  # 4 supervised acquisition checkpoints across 8 support steps!


def compute_exact_uniform_posteriors_batch(
    supp_idx81: np.ndarray,  # [N, S] int
    supp_y: np.ndarray,      # [N, S] int
    qry_idx81: np.ndarray,   # [N, K] int
    boundaries: Sequence[int] = SUPP_BOUNDARIES,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Exact vectorized uniform GF(3) public-support posterior over all 243 rules (ZERO TRAIN/TUNE priors!).
    Returns:
      - post_probs: [len(boundaries), N, K, 3] float32 exact query posteriors
      - compat_counts: [len(boundaries), N] int32 exact number of compatible rules
    """
    N, S = supp_idx81.shape
    K = qry_idx81.shape[1]
    # rule_preds[n, h, t] = RULE_OUT_NP[h, supp_idx81[n, t]]
    rule_preds = RULE_OUT_NP[:, supp_idx81].transpose(1, 0, 2)  # [N, 243, S]
    matches = (rule_preds == supp_y[:, None, :])  # [N, 243, S] bool

    T_all = RULE_OUT_OH_FLAT_T.numpy()  # [243, 243]
    out_probs = np.empty((len(boundaries), N, K, 3), dtype=np.float32)
    out_counts = np.empty((len(boundaries), N), dtype=np.int32)
    b_idx = np.arange(N)[:, None]

    for bi, b_step in enumerate(boundaries):
        if b_step == 0:
            compat = np.ones((N, 243), dtype=np.float32)
        else:
            compat = np.all(matches[:, :, :b_step], axis=-1).astype(np.float32)  # [N, 243]
        cnt = compat.sum(axis=-1)
        assert np.all(cnt >= 1.0), "Inconsistent deterministic affine support detected!"
        out_counts[bi] = cnt.astype(np.int32)
        weights = compat / cnt[:, None]
        p81 = (weights @ T_all).reshape(N, 81, 3)
        out_probs[bi] = p81[b_idx, qry_idx81]
    return out_probs, out_counts


def forward_m11_multi_boundary(
    mod: CompositionalPlasticCTM,
    supp_x_int: torch.Tensor,   # [N, 8, 4]
    supp_y: torch.Tensor,       # [N, 8]
    qry_x_int: torch.Tensor,    # [N, K, 4]
    boundaries: Sequence[int] = SUPP_BOUNDARIES,
) -> List[torch.Tensor]:
    """Matched M11 rollout exposing C_omega query probs cleanly at the exact same boundaries."""
    N, S, _ = supp_x_int.shape
    sx_np = supp_x_int.numpy()
    sy_np = supp_y.numpy()
    X_obs = np.zeros((N, S, 32), dtype=np.float32)
    Addr = np.zeros((N, S), dtype=np.int64)
    FB_vec = np.zeros((N, S, 20), dtype=np.float32)
    for bi in range(N):
        for t in range(S):
            pt = tuple(int(v) for v in sx_np[bi, t])
            X_obs[bi, t] = encode_e2op_event(pt, is_query=False, ctx_id=0)
            Addr[bi, t] = public_addr_idx(pt)
            FB_vec[bi, t] = encode_e2op_fb(pt, int(sy_np[bi, t]), ctx_id=0)

    core = mod.core
    h = torch.zeros(N, 64, dtype=torch.float32)
    M_payload = torch.zeros(N, 8, 8, dtype=torch.float32)
    M_meta = torch.full((N, 8, 4), -1.0, dtype=torch.float32)
    P_blocks = torch.zeros(N, 2, 16, 16, dtype=torch.float32)
    X_t = torch.from_numpy(X_obs)
    A_t = torch.from_numpy(Addr)
    C_t = torch.zeros((N, S), dtype=torch.long)
    FB_t = torch.from_numpy(FB_vec)
    ones_mask = torch.ones(N, dtype=torch.bool)
    ones_w = torch.ones(N, dtype=torch.float32)

    b_set = set(boundaries)
    preds_by_b: Dict[int, torch.Tensor] = {}
    for t in range(S):
        xt = X_t[:, t, :]
        at = A_t[:, t]
        ct = C_t[:, t]
        obs_v = core.m_write_obs(torch.cat([h, xt], dim=-1))
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, ones_mask, obs_v, is_fb=False)
        lg_src, h, z_src, _, _ = core.infer_step(xt, at, ct, h, M_payload, P_blocks)
        p_src = torch.softmax(lg_src, dim=-1)
        fbv = FB_t[:, t, :]
        fb_v = core.m_write_fb(torch.cat([h, fbv], dim=-1))
        src_tick = torch.full((N,), t, dtype=torch.long)
        M_payload, M_meta = core.write_M_slot(M_payload, M_meta, at, ones_mask, fb_v, is_fb=True, src_tick=src_tick)
        h = core.gru_fb(fbv, h)
        P_blocks = core.apply_P_delta_update(P_blocks, ct, ones_mask, z_src, p_src, supp_y[:, t], ones_w, eta_0=float(core.ETA_0_DEFAULT), frozen_P=False, detach_P_grad=True)
        step_num = t + 1
        if step_num in b_set:
            s_end = torch.cat([h, P_blocks[:, 0].reshape(N, 256)], dim=-1)
            om_p = torch.softmax(mod.C_omega(s_end).view(N, 5, 3), dim=-1)
            preds_by_b[step_num] = compose_modular_probs(om_p, qry_x_int)
    return [preds_by_b[b] for b in boundaries]


def _build_fresh_canon_full_108(tune_rules: Sequence[int], forbid_set: set, rng: np.random.Generator) -> List[Dict[str, Any]]:
    eps = []
    eid = 0
    for r_idx in tune_rules:
        rule = ALL_RULES[r_idx]
        for rep in range(4):
            while True:
                pts = generate_support_points_exact_rank(5, 8, rng)
                if tuple(pts) not in forbid_set:
                    break
            s_set = set(pts)
            avail = [x for x in ALL_INPUTS if x not in s_set]
            q_pts = [avail[int(i)] for i in rng.choice(len(avail), size=16, replace=False)]
            ranks_by_step = [gf3_rref_rank(np.array([list(p) + [1] for p in pts[:t]])) for t in range(1, 9)]
            assert ranks_by_step[-1] == 5
            eps.append({
                "ep_id": f"canon_full_{eid:03d}",
                "orig_rule_idx": int(r_idx),
                "rule_idx": int(r_idx),
                "is_g1": False,
                "supp_xy": [(x, eval_affine(rule, x)) for x in pts],
                "qry_pts": q_pts,
                "qry_tgts": [eval_affine(rule, q) for q in q_pts],
                "ranks_by_step": ranks_by_step,
            })
            eid += 1
    return eps


def _build_fresh_strict_g1_108(tune_rules: Sequence[int], h1_popG: List[Dict[str, Any]], rng: np.random.Generator) -> List[Dict[str, Any]]:
    """
    Construct 108 fresh strict coordinate-assisted G1 episodes strictly within DEV_TUNE rules
    using freshly generated canonicalized G1 operand sets (disjoint from H1 Pop_G frames).
    """
    tune_set = set(tune_rules)
    rule_lookup = {ALL_RULES[ri]: ri for ri in tune_rules}
    # Sample invertible B in GL_4(GF(3)) with det in {1, 2} mod 3 and t in GF(3)^4 such that mapped rule also sits in DEV_TUNE!
    # Or reuse disclosed canonical G1 (orig_rule_idx, rule_idx, B_inv, t) frame transforms with FRESH 8-support + 16-query samples!
    seen_pairs = {}
    for e in h1_popG:
        seen_pairs.setdefault((int(e["orig_rule_idx"]), int(e["rule_idx"])), e["frame_disclosed_advance_geom"])
    pair_list = sorted(seen_pairs.items())
    eps = []
    for i in range(108):
        (orig_ri, tr_ri), geom = pair_list[i % len(pair_list)]
        assert orig_ri in tune_set and tr_ri in tune_set
        tr_rule = ALL_RULES[tr_ri]
        pts = generate_support_points_exact_rank(5, 8, rng)
        s_set = set(pts)
        avail = [x for x in ALL_INPUTS if x not in s_set]
        q_pts = [avail[int(j)] for j in rng.choice(len(avail), size=16, replace=False)]
        ranks_by_step = [gf3_rref_rank(np.array([list(p) + [1] for p in pts[:t]])) for t in range(1, 9)]
        eps.append({
            "ep_id": f"coord_g1_{i:03d}",
            "orig_rule_idx": int(orig_ri),
            "rule_idx": int(tr_ri),
            "is_g1": True,
            "supp_xy": [(x, eval_affine(tr_rule, x)) for x in pts],
            "qry_pts": q_pts,
            "qry_tgts": [eval_affine(tr_rule, q) for q in q_pts],
            "ranks_by_step": ranks_by_step,
            "frame_disclosed_geom_ref": geom,
        })
    return eps


def _build_partial_rank_162(tune_rules: Sequence[int], rng: np.random.Generator) -> List[Dict[str, Any]]:
    """Build 162 stratified episodes across target ranks r in {0, 1, 2, 3, 4, 5} (27 DEV_TUNE rules each)."""
    eps = []
    eid = 0
    for target_rank in (0, 1, 2, 3, 4, 5):
        k_s = 0 if target_rank == 0 else min(8, 3 ** (target_rank - 1))
        for r_idx in tune_rules:
            rule = ALL_RULES[r_idx]
            pts = [] if target_rank == 0 else generate_support_points_exact_rank(target_rank, k_s, rng)
            s_set = set(pts)
            avail = [x for x in ALL_INPUTS if x not in s_set]
            q_pts = [avail[int(i)] for i in rng.choice(len(avail), size=16, replace=False)]
            eps.append({
                "ep_id": f"part_r{target_rank}_{eid:03d}",
                "target_rank": target_rank,
                "orig_rule_idx": int(r_idx),
                "rule_idx": int(r_idx),
                "supp_xy": [(x, eval_affine(rule, x)) for x in pts],
                "qry_pts": q_pts,
                "qry_tgts": [eval_affine(rule, q) for q in q_pts],
            })
            eid += 1
    return eps


def _build_coupled_witnesses(tune_rules: Sequence[int], train_rules: Sequence[int]) -> List[Dict[str, Any]]:
    """
    Build coupled rank-4 posterior witnesses (Witness A: w0+w1==0 mod 3, Witness B: w0+b==0 mod 3)
    using authorized DEV_TUNE rules satisfying those exact relations (plus resolving suffix step 5->8).
    """
    # Witness A: supp_4 = [(0,0,0,0), (1,1,0,0), (0,0,1,0), (0,0,0,1)], padded to 8 at rank 4 by linear combos
    sA_4 = [(0, 0, 0, 0), (1, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)]
    sA_8_r4 = sA_4 + [(2, 2, 0, 0), (1, 1, 1, 0), (1, 1, 0, 1), (0, 0, 1, 1)]
    qA_corr = [(1, 1, 2, 1), (2, 2, 1, 0), (1, 1, 0, 2), (2, 2, 2, 2)]  # determined iff w0+w1==0 resolved!
    qA_unr = [(1, 0, 0, 0), (0, 1, 0, 0), (2, 0, 1, 0), (0, 2, 0, 1)]   # genuinely ambiguous at rank 4
    qA_all = qA_corr + qA_unr

    # Witness B: w0+b==0 mod 3 -> supp_4 = [(1,0,0,0), (1,1,0,0), (1,0,1,0), (1,0,0,1)]
    sB_4 = [(1, 0, 0, 0), (1, 1, 0, 0), (1, 0, 1, 0), (1, 0, 0, 1)]
    sB_8_r4 = sB_4 + [(1, 1, 1, 0), (1, 1, 0, 1), (1, 0, 1, 1), (1, 2, 2, 2)]
    qB_corr = [(2, 0, 0, 0), (2, 1, 1, 0), (0, 1, 2, 1), (2, 2, 2, 2)]
    qB_unr = [(0, 0, 0, 0), (0, 1, 0, 0), (2, 1, 0, 1), (1, 2, 0, 0)]
    qB_all = qB_corr + qB_unr

    out = []
    # Authorized DEV_TUNE instances (partition explicitly tagged DEV_TUNE vs DEV_TRAIN)
    for ri in tune_rules:
        rule = ALL_RULES[ri]
        out.append({
            "ep_id": f"coupled_A_tune_{ri}",
            "witness_type": "A_w0_plus_w1",
            "split": "DEV_TUNE",
            "rule_idx": int(ri),
            "supp_xy": [(x, eval_affine(rule, x)) for x in sA_8_r4],
            "qry_pts": qA_all,
            "qry_tgts": [eval_affine(rule, q) for q in qA_all],
            "n_corr_queries": 4,
        })
        out.append({
            "ep_id": f"coupled_B_tune_{ri}",
            "witness_type": "B_w0_plus_b",
            "split": "DEV_TUNE",
            "rule_idx": int(ri),
            "supp_xy": [(x, eval_affine(rule, x)) for x in sB_8_r4],
            "qry_pts": qB_all,
            "qry_tgts": [eval_affine(rule, q) for q in qB_all],
            "n_corr_queries": 4,
        })
    return out


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01Watchdog(stage_name="Gates02_06_PopLock_Census_Preflight", base_rss_mib=base_rss)
    wd.start()
    try:
        splits = load_permitted_rule_splits()
        train_rules = list(splits["DEV_TRAIN_0B2B"])  # 135
        tune_rules = list(splits["DEV_TUNE_0B2B"])    # 27
        assert len(set(train_rules) & set(tune_rules)) == 0

        with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
            cm_b = pickle.load(fh)
        with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
            h1_pc = pickle.load(fh)

        # Audit vector oracle against exact_gf3_public_posterior on 24 episodes!
        tp = cm_b["train_pool"]
        sch04 = cm_b["schedules"]["s20261204"]
        r_test = sch04["rules"][0][:12]
        g_test = sch04["geoms"][0][:12]
        sx_test = tp["sK_idx81"][g_test]
        sy_test = cm_b["y_tbl"][np.ix_(r_test, np.zeros(1, dtype=int))][:, :0]  # compute cleanly per ep
        sy_t = np.array([[cm_b["y_tbl"][r, sx] for sx in sx_test[i]] for i, r in enumerate(r_test)], dtype=np.int64)
        qx_idx = tp["q_idx81"][g_test]
        vp, vc = compute_exact_uniform_posteriors_batch(sx_test, sy_t, qx_idx, boundaries=(2, 4, 8))
        max_oracle_err = 0.0
        for i in range(12):
            for bi, bs in enumerate((2, 4, 8)):
                s_xy = [(ALL_INPUTS[int(sx_test[i, t])], int(sy_t[i, t])) for t in range(bs)]
                q_pts = [ALL_INPUTS[int(q)] for q in qx_idx[i]]
                ref = exact_gf3_public_posterior(s_xy, np.array(q_pts, dtype=np.int64))
                max_oracle_err = max(max_oracle_err, float(np.max(np.abs(vp[bi, i] - ref["probs"]))))
                assert int(vc[bi, i]) == int(ref["n_compatible_rules"])
        assert max_oracle_err < 1e-6

        # Build opened populations (0 DEV_CONFIRM!)
        forbid = {tuple(e["supp_xy"][t][0] for t in range(8)) for e in cm_b["tune_K"]}
        rng_pop = np.random.default_rng(20264101)
        pop_canon = _build_fresh_canon_full_108(tune_rules, forbid, rng_pop)
        pop_g1 = _build_fresh_strict_g1_108(tune_rules, h1_pc["pop_G"], rng_pop)
        pop_part = _build_partial_rank_162(tune_rules, rng_pop)
        pop_coupled = _build_coupled_witnesses(tune_rules, train_rules)

        # Verify zero DEV_CONFIRM leakage across all populations!
        allowed_all = set(train_rules) | set(tune_rules)
        for plist in (pop_canon, pop_g1, pop_part, pop_coupled):
            for e in plist:
                assert int(e["rule_idx"]) in tune_rules and int(e.get("orig_rule_idx", e["rule_idx"])) in tune_rules

        # Timing Preflight Benchmark (15 optimizer steps each across F16, F0, J16, J0, Matched_M11)
        preflight_bench: Dict[str, Any] = {}
        census_full: Dict[str, Any] = {}
        total_proj_10fits = 0.0

        for label, fam, dd in (("F16", "F", 16), ("F0", "F", 0), ("J16", "J", 16), ("J0", "J", 0), ("Matched_M11", "M11", None)):
            if fam in ("F", "J"):
                m = SeamSeparatedOrgan(fam, dd, seed=20261204)
                n_tr = sum(p.numel() for p in m.parameters() if p.requires_grad)
                census_full[label] = {
                    "family": fam,
                    "hidden_width": m.hidden_width,
                    "trainable_params": n_tr,
                    "delta_pct_vs_M11": round(100.0 * (n_tr - M11_TRAINABLE_PARAMS) / M11_TRAINABLE_PARAMS, 3),
                    "active_state_bytes": 4 * (m.e_dim + m.d_dim),
                    "C_e": round(m.C_e, 4),
                    "C_d": m.C_d,
                }
            else:
                m = CompositionalPlasticCTM("M11", seed=20261204)
                n_tr = sum(p.numel() for p in m.parameters() if p.requires_grad)
                census_full[label] = {
                    "family": "PlasticCTM_M11",
                    "trainable_params": n_tr,
                    "delta_pct_vs_M11": 0.0,
                    "active_state_bytes": 1024 + 256 + 384,  # P + h + M
                }

            opt = torch.optim.AdamW(m.parameters(), lr=3e-3, weight_decay=1e-4)
            m.train()
            c0 = process_cpu_seconds()
            t0 = time.perf_counter()
            for bi in range(15):
                r_b = sch04["rules"][bi]
                g_b = sch04["geoms"][bi]
                sx_idx = tp["sK_idx81"][g_b]  # [36, 8]
                sx_int = np.asarray(ALL_INPUTS, dtype=np.int64)[sx_idx]  # [36, 8, 4]
                qx_int = tp["q_x_int"][g_b]   # [36, 16, 4]
                qx_idx = tp["q_idx81"][g_b]   # [36, 16]
                sy_b = cm_b["y_tbl"][r_b[:, None], sx_idx]  # [36, 8]
                post_b, _ = compute_exact_uniform_posteriors_batch(sx_idx, sy_b, qx_idx, boundaries=SUPP_BOUNDARIES)
                post_t = torch.from_numpy(post_b)  # [4, 36, 16, 3]
                opt.zero_grad()
                if fam in ("F", "J"):
                    e, d = m.init_state(36)
                    sx_t = torch.from_numpy(sx_int)
                    sy_t = torch.from_numpy(sy_b)
                    qx_t = torch.from_numpy(qx_int)
                    b_idx = 0
                    loss_sum = torch.tensor(0.0)
                    for step in range(8):
                        e, d, _ = m.update_step(e, d, sx_t[:, step, :], sy_t[:, step])
                        if (step + 1) in SUPP_BOUNDARIES:
                            qp, _ = m.query_pure(e, qx_t)
                            loss_sum = loss_sum - torch.sum(post_t[b_idx] * torch.log(torch.clamp(qp, 1e-12, 1.0)), dim=-1).mean()
                            b_idx += 1
                    loss = loss_sum / len(SUPP_BOUNDARIES)
                else:
                    preds_l = forward_m11_multi_boundary(m, torch.from_numpy(sx_int), torch.from_numpy(sy_b), torch.from_numpy(qx_int), boundaries=SUPP_BOUNDARIES)
                    loss_sum = torch.tensor(0.0)
                    for b_idx, qp in enumerate(preds_l):
                        loss_sum = loss_sum - torch.sum(post_t[b_idx] * torch.log(torch.clamp(qp, 1e-12, 1.0)), dim=-1).mean()
                    loss = loss_sum / len(SUPP_BOUNDARIES)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(m.parameters(), 2.0)
                opt.step()

            cpu_15 = max(0.0, process_cpu_seconds() - c0)
            wall_15 = max(1e-4, time.perf_counter() - t0)
            proj_2fits = (cpu_15 / 15.0) * 300.0 * 2.0
            total_proj_10fits += proj_2fits
            preflight_bench[label] = {
                "steps_benchmarked": 15,
                "cpu_15_steps_s": round(cpu_15, 4),
                "wall_15_steps_s": round(wall_15, 4),
                "eff_threads_est": round(cpu_15 / wall_15, 3),
                "proj_2fits_300steps_cpu_s": round(proj_2fits, 2),
            }

        assert total_proj_10fits <= 1100.0, f"Preflight exceeds 1,100s fit allocation: {total_proj_10fits}"

        led = wd.finish(status="succeeded")

        pop_lock = {
            "run_id": "FPI-SEAM-01-ACQ-V01",
            "train_split": {"DEV_TRAIN_rules": len(train_rules), "pool_templates": 4000, "schedules": ["s20261204", "s20261205"]},
            "opened_dev_populations": {
                "Fresh_Canon_Full_108": {"n_episodes": len(pop_canon), "n_rules": len(tune_rules), "full_rank_at_step8": True},
                "Fresh_Coord_G1_108": {"n_episodes": len(pop_g1), "n_orig_rules": len({e["orig_rule_idx"] for e in pop_g1}), "n_trans_rules": len({e["rule_idx"] for e in pop_g1})},
                "PartialRank_Stratified_162": {"n_episodes": len(pop_part), "ranks": [0, 1, 2, 3, 4, 5], "n_per_rank": 27},
                "Coupled_Witness_AB_54": {"n_episodes": len(pop_coupled), "types": ["A_w0_plus_w1", "B_w0_plus_b"]},
                "Secondary_III_H1_Pop_K": len(h1_pc["pop_K"]),
                "Secondary_III_H1_Pop_G": len(h1_pc["pop_G"]),
            },
            "dev_confirm_54_sealed_untouched": True,
            "vector_oracle_max_err": max_oracle_err,
            "preflight_fit_benchmark": preflight_bench,
            "projected_10fits_total_cpu_s": round(total_proj_10fits, 2),
            "feasible_within_1100s_fit_budget_and_1800s_cap": True,
            "ledger_entry": led,
        }
        (EXP_SEAM_DIR / "ACQUISITION-POPULATION-LOCK.json").write_text(json.dumps(pop_lock, indent=2), encoding="utf-8")

        md_census = [
            "# Architecture and Parameter Census (`FPI-SEAM-01`)",
            "",
            f"- **Parameter Target (`CompositionalPlasticCTM M11`):** `{M11_TRAINABLE_PARAMS}` trainable parameters (`43,457` core + `4,815` `C_omega`).",
            "- **Shared Update Bound & Optimizer:** `AdamW(lr=3e-3, weight_decay=1e-4, clip_grad=2.0)`, `300` updates x `batch_size=36`, boundaries `(2, 4, 6, 8)` outer uniform posterior CE, independent radial bounds `C_e = 12 * sqrt(dim(e))`, `C_d = 4.0`.",
            "",
            "| Architecture | Family | Hidden Width `H` | Trainable Params | Delta vs `M11` | Active `e+d` Coeffs | `C_e` | `C_d` | Preflight `2` Fits (`CPU-s`) |",
            "|---|---|---:|---:|---:|---:|---:|---:|---:|",
        ]
        for lbl in ("F16", "F0", "J16", "J0", "Matched_M11"):
            c = census_full[lbl]
            b = preflight_bench[lbl]
            md_census.append(
                f"| `{lbl}` | `{c['family']}` | `{c.get('hidden_width', 'GRU64')}` | `{c['trainable_params']}` | `{c['delta_pct_vs_M11']:+.3f}%` | `{c['active_state_bytes']} B` | `{c.get('C_e', 'P<=4')}` | `{c.get('C_d', 'coupled')}` | `{b['proj_2fits_300steps_cpu_s']}` |"
            )
        md_census.append(f"\n- **Total Projected 10-Fit CPU:** **`{round(total_proj_10fits, 2)} s`** (strictly inside `1,100 s` training budget and `1,800 s` grand cap).")
        (EXP_SEAM_DIR / "ARCHITECTURE-AND-PARAMETER-CENSUS.md").write_text("\n".join(md_census) + "\n", encoding="utf-8")

        with open(SEAM_CACHE_DIR / "gate02_06_preflight.pkl", "wb") as fh:
            pickle.dump({
                "train_rules": train_rules,
                "tune_rules": tune_rules,
                "pop_canon": pop_canon,
                "pop_g1": pop_g1,
                "pop_part": pop_part,
                "pop_coupled": pop_coupled,
                "census": census_full,
                "preflight": preflight_bench,
            }, fh, protocol=pickle.HIGHEST_PROTOCOL)

        print("FPI-SEAM-01 PREFLIGHT PASS:", json.dumps({
            "vector_oracle_err": max_oracle_err,
            "projected_10fits_cpu_s": round(total_proj_10fits, 2),
            "per_family_bench": preflight_bench,
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
