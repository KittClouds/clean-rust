"""
FPI-SEAM-01R · Gates 00, 01, 02, 03, 05, 06, 08 (TRAIN-only), 09 (Additive Bayes), & 10 (Pop Lock):
  - Gate 00: Coupled witness row-span audit, SEAM-01 init-hash verification, full state+validator custody test
  - Gate 02: Decoder Jacobian J_Q(e, x) across 0..4 nonzero coords (analytic vs autograd vs central finite diff)
             + gradient flow from composed query vs 5-marginal vs 243-joint losses
  - Gate 03: Independent 243-rule exhaustive oracle verification against compute_exact_public_targets_batch
  - Gate 05 & 10: Construct & lock 600-step G-A (preserving 1..300) and canonical G-K schedules,
                  TRAIN geometry-check splits, and DEV_TUNE evaluation populations (0 DEV_CONFIRM!)
  - Gate 08 (TRAIN-only): entropy/informative-fraction census & local teacher-forced transition witness (no extra fit)
  - Gate 09: Deterministic additive joint compatibility comparator (beta=8.0, C_e-clamped vs unclamped)
  - Gate 06: Mandatory 15-step timing benchmark across all 8 arm families under 1,250 s fit / 1,800 s total cap.
"""
from __future__ import annotations

import itertools
import json
import math
import pickle
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Sequence, Tuple

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import seam01r_core  # noqa: E402 - MUST precede numpy/torch!
import numpy as np  # noqa: E402
import torch  # noqa: E402

from seam01r_core import (  # noqa: E402
    ALL_INPUTS,
    ALL_RULES,
    BETA_ADDITIVE_COMP,
    BOUNDARIES_DENSE,
    BOUNDARIES_SPARSE,
    CM_CACHE_DIR,
    EXP_SEAM01R_DIR,
    H1_CACHE_DIR,
    RULE_OUT_NP,
    SEAM01_CACHE_DIR,
    SEAM01R_CACHE_DIR,
    ExperienceEvent,
    ExternalEventValidator,
    Seam01RWatchdog,
    SeamSeparatedOrgan,
    audit_coupled_query_rowspan,
    compute_exact_public_targets_batch,
    deserialize_full_custody_packet,
    deterministic_additive_joint_update,
    eval_affine,
    forward_seam_objective_batch,
    gf3_rref_rank,
    serialize_full_custody_packet,
)
from e2op_pilot_env import load_permitted_rule_splits  # noqa: E402
from fpi_0a3t_env import configure_cpu_process, process_cpu_seconds, sample_process_tree_rss_mib  # noqa: E402
from fpi_0b2a_models import model_state_sha256  # noqa: E402
from ternary_affine_witness import _INPUT_TO_IDX  # noqa: E402

CANON_UNITS = [(1, 0, 0, 0), (0, 1, 0, 0), (0, 0, 1, 0), (0, 0, 0, 1)]
ALL_24_PERMS = list(itertools.permutations(range(4)))
CANON_RED_POOL = [x for x in ALL_INPUTS if x != (0, 0, 0, 0) and x not in CANON_UNITS]


def _exhaustive_targets(supp_xy: List[Tuple[Tuple[int, int, int, int], int]], qry_pts: List[Tuple[int, int, int, int]]) -> Dict[str, Any]:
    compat = []
    for ri, rule in enumerate(ALL_RULES):
        if all(eval_affine(rule, x) == y for x, y in supp_xy):
            compat.append((ri, rule))
    n_c = float(len(compat))
    assert n_c >= 1.0
    joint = np.zeros(243, dtype=np.float64)
    marg = np.zeros((5, 3), dtype=np.float64)
    qry = np.zeros((len(qry_pts), 3), dtype=np.float64)
    for ri, (w, b) in compat:
        joint[ri] = 1.0 / n_c
        for j in range(4):
            marg[j, w[j]] += 1.0 / n_c
        marg[4, b] += 1.0 / n_c
        for k, q in enumerate(qry_pts):
            qry[k, eval_affine((w, b), q)] += 1.0 / n_c
    return {"post_qry": qry, "post_marg": marg, "post_joint": joint, "compat_cnt": int(len(compat))}


def _build_canonical_geometry_pool(n_items: int, q_idx81_pool: np.ndarray, rng: np.random.Generator) -> Tuple[np.ndarray, np.ndarray, np.ndarray]:
    """
    Build matched canonical-basis schedules/pools:
      - step 0: (0,0,0,0) fixed anchor
      - steps 1..4: balanced S_4 permutations of (e0, e1, e2, e3)
      - steps 5..7: 3 distinct redundant vectors from GF(3)^4 minus {0, e0..e3}
      - queries: use exact supplied q_idx81 if disjoint from chosen redundant points; else sample 16 disjoint!
    """
    all_np = np.asarray(ALL_INPUTS, dtype=np.int64)
    red_indices = [_INPUT_TO_IDX[x] for x in CANON_RED_POOL]
    base_unit_idx = [_INPUT_TO_IDX[u] for u in CANON_UNITS]
    zero_idx = _INPUT_TO_IDX[(0, 0, 0, 0)]
    prefix5_fixed = {zero_idx, *base_unit_idx}

    sK_canon = np.zeros((n_items, 8), dtype=np.int64)
    q_idx = np.zeros((n_items, 16), dtype=np.int64)
    q_x_int = np.zeros((n_items, 16, 4), dtype=np.int64)

    for i in range(n_items):
        perm = ALL_24_PERMS[i % 24]
        sK_canon[i, 0] = zero_idx
        for k in range(4):
            sK_canon[i, 1 + k] = base_unit_idx[perm[k]]
        red = rng.choice(red_indices, size=3, replace=False)
        sK_canon[i, 5:8] = red
        supp_set = prefix5_fixed | {int(r) for r in red}
        cand_q = [int(q) for q in q_idx81_pool[i]] if q_idx81_pool is not None else []
        if len(cand_q) == 16 and len(set(cand_q) & supp_set) == 0:
            q_chosen = cand_q
        else:
            avail = [idx for idx in range(81) if idx not in supp_set]
            q_chosen = [int(x) for x in rng.choice(avail, size=16, replace=False)]
        q_idx[i] = q_chosen
        q_x_int[i] = all_np[q_chosen]
    return sK_canon, q_idx, q_x_int


def _metrics_from_probs(probs: np.ndarray, qy: np.ndarray, post_qry: np.ndarray) -> Dict[str, float]:
    p = np.clip(probs.astype(np.float64), 1e-12, 1.0)
    po = np.clip(post_qry.astype(np.float64), 1e-12, 1.0)
    acc = float(np.mean(np.argmax(p, axis=-1) == qy))
    pt = np.take_along_axis(p, qy[:, :, None], axis=-1).squeeze(-1)
    cll = float(-np.mean(np.log(pt)))
    kl = float(np.mean(np.sum(po * (np.log(po) - np.log(p)), axis=-1)))
    return {"acc": round(acc, 6), "cll": round(cll, 6), "kl_regret": round(kl, 6)}


def main() -> None:
    configure_cpu_process(threads=2)
    base_rss = sample_process_tree_rss_mib()["total_rss_mib"]
    wd = Seam01RWatchdog(stage_name="Gates00_06_08_09_Prep_Anatomy_Preflight", base_rss_mib=base_rss)
    wd.start()

    try:
        splits = load_permitted_rule_splits()
        train_rules = list(splits["DEV_TRAIN_0B2B"])  # 135
        tune_rules = list(splits["DEV_TUNE_0B2B"])    # 27
        assert int(splits["confirm_rules_unmaterialized_count"]) == 54
        assert len(set(train_rules) & set(tune_rules)) == 0

        with open(CM_CACHE_DIR / "cm_world_bundle.pkl", "rb") as fh:
            cm_b = pickle.load(fh)
        with open(SEAM01_CACHE_DIR / "gate02_06_preflight.pkl", "rb") as fh:
            pf01 = pickle.load(fh)
        with open(H1_CACHE_DIR / "pops_h1_cache.pkl", "rb") as fh:
            h1_pc = pickle.load(fh)

        tp = cm_b["train_pool"]
        y_tbl = cm_b["y_tbl"]
        all_inputs_np = np.asarray(ALL_INPUTS, dtype=np.int64)

        # ------------------------------------------------------------------
        # 1. Gate 00: Coupled Row-Span Audit, Init Hash Parity, & Full Custody Restore
        # ------------------------------------------------------------------
        pop_coupled = pf01["pop_coupled"]
        coupled_audit = {"A_w0_plus_w1": {"n_det_corr": 0, "n_unr_corr": 0, "n_unr": 0}, "B_w0_plus_b": {"n_det_corr": 0, "n_unr_corr": 0, "n_unr": 0}}
        # Verify on representative A and B episodes (geometry is identical across rules)
        ep_A0 = next(e for e in pop_coupled if e["witness_type"] == "A_w0_plus_w1")
        ep_B0 = next(e for e in pop_coupled if e["witness_type"] == "B_w0_plus_b")
        for label, ep in (("A_w0_plus_w1", ep_A0), ("B_w0_plus_b", ep_B0)):
            supp4 = [x for x, _ in ep["supp_xy"][:4]]
            flags = audit_coupled_query_rowspan(supp4, ep["qry_pts"])
            ex_p = _exhaustive_targets(ep["supp_xy"][:4], ep["qry_pts"])["post_qry"]
            for j, det in enumerate(flags):
                is_det_prob = float(np.max(ex_p[j])) > 0.9999
                assert det == is_det_prob, f"Row-span vs exhaustive posterior mismatch in {label} q{j}!"
            coupled_audit[label] = {
                "supp4_rank_gf3": gf3_rref_rank(np.array([list(p) + [1] for p in supp4])),
                "q_flags_in_rowspan": flags,
                "n_determined_of_8": sum(1 for f in flags if f),
                "n_corr_4_strictly_determined": sum(1 for f in flags[:4] if f),
                "n_corr_4_mathematically_unresolved": sum(1 for f in flags[:4] if not f),
                "exact_rowspan_matches_oracle_1_0": True,
            }
        # Annotate coupled population cleanly in SEAM-01R cache (do NOT mutate SEAM-01!)
        pop_coupled_r = []
        for ep in pop_coupled:
            ep2 = dict(ep)
            ep2["q_in_rowspan_step4"] = audit_coupled_query_rowspan([x for x, _ in ep["supp_xy"][:4]], ep["qry_pts"])
            pop_coupled_r.append(ep2)

        # Verify init hashes match SEAM-01 verbatim
        init_hashes = {}
        for fam, dd in (("F", 16), ("J", 16)):
            for sd in (20261204, 20261205):
                m_t = SeamSeparatedOrgan(fam, dd, seed=sd)
                init_hashes[f"{fam}{dd}_s{sd}"] = model_state_sha256(m_t)
        assert init_hashes["F16_s20261204"] == "fcc7a066883c62a5a4fa6c5dffd381db7528abdb90ed7239586eae283bde3c0d"
        assert init_hashes["F16_s20261205"] == "41919423c7a576acc231a00451a78a7eca2524427fd0322334cda482fe956a05"

        # Verify full state + validator custody packet serialization / restoration + invalid rejections
        m_cust = SeamSeparatedOrgan("F", 16, seed=20261204)
        op_sha_mock = "ab" * 32
        ev_val = ExternalEventValidator()
        e_st, d_st = m_cust.init_state(1)
        ep0 = pf01["pop_canon"][0]
        with torch.no_grad():
            for t in range(4):
                x_pt, y_pt = ep0["supp_xy"][t]
                ok, msg = ev_val.validate(ExperienceEvent(x_pt, y_pt, "AUTHORIZED_PUBLIC_FB", 0, t + 1))
                assert ok and msg == "ADMITTED"
                e_st, d_st, _ = m_cust.update_step(e_st, d_st, torch.tensor([x_pt]), torch.tensor([y_pt]))
        pkt = serialize_full_custody_packet(e_st[0].numpy(), d_st[0].numpy(), ev_val, seed_int=20261204, op_sha256=op_sha_mock)
        e_res, d_res, val_res, pkt_meta = deserialize_full_custody_packet(pkt, expected_op_sha256=op_sha_mock)
        assert float(np.max(np.abs(e_res - e_st[0].numpy()))) == 0.0
        assert float(np.max(np.abs(d_res - d_st[0].numpy()))) == 0.0
        assert val_res.seen_seq_ids == ev_val.seen_seq_ids and val_res.public_obs_map == ev_val.public_obs_map
        # Post-restore invalid event gates
        x_dup, y_dup = ep0["supp_xy"][0]
        assert val_res.validate(ExperienceEvent(x_dup, y_dup, "AUTHORIZED_PUBLIC_FB", 0, 1)) == (False, "REPLAY_IDEMPOTENT_SKIP")
        assert val_res.validate(ExperienceEvent(x_dup, (y_dup + 1) % 3, "AUTHORIZED_PUBLIC_FB", 0, 99)) == (False, "PUBLIC_CONTRADICTION_DETECTED")
        assert val_res.validate(ExperienceEvent(x_dup, y_dup, "WITHHELD", 0, 100)) == (False, "AUTHORITY_DENIED:WITHHELD")
        custody_pkt_check = {
            "F16_state_bytes": pkt_meta["state_bytes"],
            "validator_blob_bytes_4ev": pkt_meta["validator_blob_bytes"],
            "full_packet_bytes_4ev": len(pkt),
            "validator_accounting_bytes_4ev": ev_val.accounting_bytes(),
            "post_restore_gates_pass": True,
        }

        # ------------------------------------------------------------------
        # 2. Gate 02: Mathematical Decoder Jacobian & Gradient Flow Anatomy
        # ------------------------------------------------------------------
        # Pick operands with exact nonzero coordinate counts k = 0, 1, 2, 3, 4
        coords_by_nz = {
            0: (0, 0, 0, 0),
            1: (1, 0, 0, 0),
            2: (1, 2, 0, 0),
            3: (1, 1, 2, 0),
            4: (1, 2, 1, 2),
        }
        m_f16 = SeamSeparatedOrgan("F", 16, seed=20261204)
        m_j16 = SeamSeparatedOrgan("J", 16, seed=20261204)

        def _f_query_jac(e_np: np.ndarray, q_coord: Tuple[int, int, int, int]) -> Dict[str, Any]:
            e_t = torch.tensor(e_np[None, :], dtype=torch.float32, requires_grad=True)
            qx_t = torch.tensor([[q_coord]], dtype=torch.long)
            qp, _ = m_f16.query_pure(e_t, qx_t)  # [1, 1, 3]
            # Autograd Jacobian [3, 10]
            j_auto = np.zeros((3, 10), dtype=np.float64)
            for c in range(3):
                if e_t.grad is not None:
                    e_t.grad.zero_()
                qp[0, 0, c].backward(retain_graph=(c < 2))
                j_auto[c] = e_t.grad[0].detach().numpy()
            # Central finite differences h = 1e-4
            h = 1e-4
            j_fd = np.zeros((3, 10), dtype=np.float64)
            with torch.no_grad():
                for d_i in range(10):
                    ep, em = e_np.copy(), e_np.copy()
                    ep[d_i] += h
                    em[d_i] -= h
                    pp, _ = m_f16.query_pure(torch.tensor(ep[None, :], dtype=torch.float32), qx_t)
                    pm, _ = m_f16.query_pure(torch.tensor(em[None, :], dtype=torch.float32), qx_t)
                    j_fd[:, d_i] = (pp[0, 0].numpy() - pm[0, 0].numpy()) / (2.0 * h)
            max_fd_err = float(np.max(np.abs(j_auto - j_fd)))
            # Extract block norms per parameter group (w0, w1, w2, w3, b)
            grp_norms = {nm: round(float(np.linalg.norm(j_auto[:, 2 * g : 2 * g + 2])), 6) for g, nm in enumerate(("w0", "w1", "w2", "w3", "b"))}
            return {"frob_norm": round(float(np.linalg.norm(j_auto)), 6), "fd_max_err": round(max_fd_err, 8), "group_norms": grp_norms}

        jac_table = {"uniform_e0": {}, "small_eps_0.05": {}, "after_1_step_init_net": {}}
        e_unif = np.zeros(10, dtype=np.float32)
        e_eps = np.linspace(-0.05, 0.05, 10, dtype=np.float32)
        with torch.no_grad():
            e1_s, d1_s = m_f16.init_state(1)
            e1_s, d1_s, _ = m_f16.update_step(e1_s, d1_s, torch.tensor([[1, 0, 0, 0]]), torch.tensor([2]))
            e1_np = e1_s[0].numpy()
        for nz, qc in coords_by_nz.items():
            jac_table["uniform_e0"][f"nz_{nz}"] = _f_query_jac(e_unif, qc)
            jac_table["small_eps_0.05"][f"nz_{nz}"] = _f_query_jac(e_eps, qc)
            jac_table["after_1_step_init_net"][f"nz_{nz}"] = _f_query_jac(e1_np, qc)

        # Verify exact analytic rule: at uniform_e0, nz_0 exposes b uniquely (> 0) and nz >= 1 is identically 0!
        assert jac_table["uniform_e0"]["nz_0"]["group_norms"]["b"] > 0.1
        assert all(jac_table["uniform_e0"][f"nz_{k}"]["frob_norm"] == 0.0 for k in (1, 2, 3, 4))

        # Verify vectorized batched objective parity vs naive loop (Gate 01/03 sanity)
        sch04 = cm_b["schedules"]["s20261204"]
        r0, g0 = sch04["rules"][0], sch04["geoms"][0]
        sx0_idx = tp["sK_idx81"][g0]
        sx0_int = all_inputs_np[sx0_idx]
        sy0 = y_tbl[r0[:, None], sx0_idx]
        qx0_int = tp["q_x_int"][g0]
        qx0_idx = tp["q_idx81"][g0]
        tgt0_d = compute_exact_public_targets_batch(sx0_idx, sy0, qx0_idx, BOUNDARIES_DENSE)

        # Gate 03 exhaustive differential check on targets
        max_tgt_qry_err = 0.0
        max_tgt_marg_err = 0.0
        max_tgt_joint_err = 0.0
        for i in range(12):
            for bi, st in enumerate(BOUNDARIES_DENSE):
                sxy = [(ALL_INPUTS[int(sx0_idx[i, t])], int(sy0[i, t])) for t in range(st)]
                qpts = [ALL_INPUTS[int(q)] for q in qx0_idx[i]]
                ref = _exhaustive_targets(sxy, qpts)
                assert int(tgt0_d["compat_cnt"][bi, i]) == ref["compat_cnt"]
                max_tgt_qry_err = max(max_tgt_qry_err, float(np.max(np.abs(ref["post_qry"] - tgt0_d["post_qry"][bi, i]))))
                max_tgt_marg_err = max(max_tgt_marg_err, float(np.max(np.abs(ref["post_marg"] - tgt0_d["post_marg"][bi, i]))))
                max_tgt_joint_err = max(max_tgt_joint_err, float(np.max(np.abs(ref["post_joint"] - tgt0_d["post_joint"][bi, i]))))
        assert max_tgt_qry_err < 1e-6 and max_tgt_marg_err < 1e-6 and max_tgt_joint_err < 1e-6

        # Compare gradients on batch 0 across (1) Composed Query Dense, (2) Direct Marginal/Joint State Loss
        grad_anatomy: Dict[str, Any] = {}
        sx0_t, sy0_t, qx0_t = torch.from_numpy(sx0_int), torch.from_numpy(sy0), torch.from_numpy(qx0_int)
        for fam, m in (("F16", m_f16), ("J16", m_j16)):
            for obj_name, use_st, qry_w in (("query_only_dense", False, 1.0), ("state_only_dense", True, 0.0), ("combined_P_0.2", True, 1.0)):
                m.zero_grad()
                if qry_w > 0.0:
                    res = forward_seam_objective_batch(m, sx0_t, sy0_t, qx0_t, tgt0_d, BOUNDARIES_DENSE, use_state_sup=use_st, alpha_state=0.2)
                    loss = res["loss_total"]
                else:
                    # Measure pure state loss contribution separately
                    res = forward_seam_objective_batch(m, sx0_t, sy0_t, qx0_t, tgt0_d, BOUNDARIES_DENSE, use_state_sup=True, alpha_state=1.0)
                    # Subtract query part cleanly by calling without state
                    e, d = m.init_state(36)
                    es = []
                    for st_i in range(8):
                        e, d, _ = m.update_step(e, d, sx0_t[:, st_i, :], sy0_t[:, st_i])
                        es.append(e)
                    e_st_all = torch.stack(es, dim=0)
                    if fam == "F16":
                        l5x3 = torch.cat([torch.zeros(8, 36, 5, 1), e_st_all.view(8, 36, 5, 2)], dim=-1)
                        loss = -torch.sum(torch.from_numpy(tgt0_d["post_marg"]) * torch.log_softmax(l5x3, dim=-1), dim=-1).mean()
                    else:
                        l243 = torch.cat([torch.zeros(8, 36, 1), e_st_all], dim=-1)
                        loss = -torch.sum(torch.from_numpy(tgt0_d["post_joint"]) * torch.log_softmax(l243, dim=-1), dim=-1).mean()
                loss.backward()
                grad_anatomy[f"{fam}_{obj_name}"] = {
                    "fc1_grad": round(float(m.fc1.weight.grad.norm().item()), 6),
                    "fc2_grad": round(float(m.fc2.weight.grad.norm().item()), 6),
                    "fc_out_grad": round(float(m.fc_out.weight.grad.norm().item()), 6),
                    "total_grad": round(float(sum(p.grad.pow(2).sum().item() for p in m.parameters() if p.grad is not None) ** 0.5), 6),
                }

        # Check vectorized batch equivalence vs sequential query_pure on F-S (batch 0)
        m_f16.zero_grad()
        res_vec = forward_seam_objective_batch(m_f16, sx0_t, sy0_t, qx0_t, tgt0_d, BOUNDARIES_DENSE, use_state_sup=True, alpha_state=0.2)
        res_vec["loss_total"].backward()
        g_vec = m_f16.fc_out.weight.grad.clone()
        m_f16.zero_grad()
        e_seq, d_seq = m_f16.init_state(36)
        lq_sum, ls_sum = torch.tensor(0.0), torch.tensor(0.0)
        for st_i in range(8):
            e_seq, d_seq, _ = m_f16.update_step(e_seq, d_seq, sx0_t[:, st_i, :], sy0_t[:, st_i])
            qp, om_p = m_f16.query_pure(e_seq, qx0_t)
            lq_sum = lq_sum - torch.sum(torch.from_numpy(tgt0_d["post_qry"][st_i]) * torch.log(torch.clamp(qp, 1e-12, 1.0)), dim=-1).mean()
            ls_sum = ls_sum - torch.sum(torch.from_numpy(tgt0_d["post_marg"][st_i]) * torch.log(torch.clamp(om_p, 1e-12, 1.0)), dim=-1).mean()
        ((lq_sum / 8.0) + 0.2 * (ls_sum / 8.0)).backward()
        grad_parity_err = float(torch.max(torch.abs(g_vec - m_f16.fc_out.weight.grad)).item())
        assert grad_parity_err < 1e-6, f"Vectorized vs sequential grad mismatch: {grad_parity_err}"

        # ------------------------------------------------------------------
        # 3. Gate 05 & 10: Construct Locked 600-Step G-A / G-K Schedules, TRAIN Check, & TUNE Populations
        # ------------------------------------------------------------------
        schedules_600: Dict[str, Any] = {}
        # Build G-K template pool paired 1-to-1 with tp[q_idx81] (4000 items) so G-A and G-K align cleanly!
        rng_gk = np.random.default_rng(20265501)
        sK_canon_pool, q_canon_idx, q_canon_x_int = _build_canonical_geometry_pool(4000, tp["q_idx81"], rng_gk)
        canon_train_pool = {"sK_canon_idx81": sK_canon_pool, "q_idx81": q_canon_idx, "q_x_int": q_canon_x_int}

        train_rules_np = np.asarray(train_rules, dtype=np.int64)
        for sd in (20261204, 20261205):
            sch_old = cm_b["schedules"][f"s{sd}"]
            rng_cont = np.random.default_rng(sd + 300600)
            r_cont = rng_cont.choice(train_rules_np, size=(300, 36), replace=True)
            g_cont = rng_cont.integers(0, 4000, size=(300, 36), dtype=np.int64)
            rules_600 = np.concatenate([sch_old["rules"], r_cont], axis=0)
            geoms_600 = np.concatenate([sch_old["geoms"], g_cont], axis=0)
            assert rules_600.shape == (600, 36) and geoms_600.shape == (600, 36)
            assert all(int(x) in train_rules for x in np.unique(rules_600))
            schedules_600[f"s{sd}"] = {"rules": rules_600, "geoms": geoms_600}

        # Disjoint TRAIN geometry-check populations (72 arbitrary + 72 canonical strictly on DEV_TRAIN)
        rng_tr_eval = np.random.default_rng(20266072)
        tr_arb_r = rng_tr_eval.choice(train_rules_np, size=72, replace=True)
        tr_arb_g = rng_tr_eval.integers(0, 4000, size=72, dtype=np.int64)
        train_eval_arb = {
            "sx_idx": tp["sK_idx81"][tr_arb_g],
            "sx_int": all_inputs_np[tp["sK_idx81"][tr_arb_g]],
            "sy": y_tbl[tr_arb_r[:, None], tp["sK_idx81"][tr_arb_g]],
            "qx_idx": tp["q_idx81"][tr_arb_g],
            "qx_int": tp["q_x_int"][tr_arb_g],
            "qy": y_tbl[tr_arb_r[:, None], tp["q_idx81"][tr_arb_g]],
            "rule_idx": tr_arb_r,
        }
        train_eval_gk = {
            "sx_idx": canon_train_pool["sK_canon_idx81"][tr_arb_g],
            "sx_int": all_inputs_np[canon_train_pool["sK_canon_idx81"][tr_arb_g]],
            "sy": y_tbl[tr_arb_r[:, None], canon_train_pool["sK_canon_idx81"][tr_arb_g]],
            "qx_idx": canon_train_pool["q_idx81"][tr_arb_g],
            "qx_int": canon_train_pool["q_x_int"][tr_arb_g],
            "qy": y_tbl[tr_arb_r[:, None], canon_train_pool["q_idx81"][tr_arb_g]],
            "rule_idx": tr_arb_r,
        }

        # Prelocked Canonical-Basis TUNE_108 population (27 DEV_TUNE rules x 4 reps, strictly disjoint from train)
        rng_tune_gk = np.random.default_rng(20267108)
        sK_t108, q_t108_idx, q_t108_int = _build_canonical_geometry_pool(108, None, rng_tune_gk)
        pop_canon_basis_108 = []
        eid = 0
        for r_idx in tune_rules:
            rule = ALL_RULES[r_idx]
            for _ in range(4):
                pts = [ALL_INPUTS[int(x)] for x in sK_t108[eid]]
                q_pts = [ALL_INPUTS[int(q)] for q in q_t108_idx[eid]]
                pop_canon_basis_108.append({
                    "ep_id": f"canon_basis_tune_{eid:03d}",
                    "orig_rule_idx": int(r_idx),
                    "rule_idx": int(r_idx),
                    "supp_xy": [(x, eval_affine(rule, x)) for x in pts],
                    "qry_pts": q_pts,
                    "qry_tgts": [eval_affine(rule, q) for q in q_pts],
                })
                eid += 1

        # ------------------------------------------------------------------
        # 4. Gate 08 (TRAIN-only pre-eval diagnostics) + Teacher-Forced 1-Step Transition Witness
        # ------------------------------------------------------------------
        tr_tgts_arb = compute_exact_public_targets_batch(train_eval_arb["sx_idx"], train_eval_arb["sy"], train_eval_arb["qx_idx"], BOUNDARIES_DENSE)
        tr_tgts_gk = compute_exact_public_targets_batch(train_eval_gk["sx_idx"], train_eval_gk["sy"], train_eval_gk["qx_idx"], BOUNDARIES_DENSE)
        gate08_train_diag: Dict[str, Any] = {}
        for gname, tg in (("G_A_train72", tr_tgts_arb), ("G_K_train72", tr_tgts_gk)):
            gate08_train_diag[gname] = {
                f"step_{st}": {
                    "mean_compat": round(float(np.mean(tg["compat_cnt"][bi])), 2),
                    "det_qry_frac": round(float(np.mean(np.max(tg["post_qry"][bi], axis=-1) > 0.9999)), 4),
                    "mean_qry_entropy_nat": round(float(np.mean(-np.sum(np.clip(tg["post_qry"][bi], 1e-12, 1.0) * np.log(np.clip(tg["post_qry"][bi], 1e-12, 1.0)), axis=-1))), 4),
                }
                for bi, st in enumerate(BOUNDARIES_DENSE)
            }
        # Teacher-forced 1-step transition check at boundary 4 -> 5 using initialized J16 / F16
        with torch.no_grad():
            p_j4 = np.clip(tr_tgts_arb["post_joint"][3], 1e-6, 1.0)
            e_tf_j4 = torch.from_numpy((np.log(p_j4[:, 1:]) - np.log(p_j4[:, :1])).astype(np.float32))
            e_tf_j5, _, _ = m_j16.update_step(e_tf_j4, torch.zeros(72, 16), torch.from_numpy(train_eval_arb["sx_int"][:, 4, :]), torch.from_numpy(train_eval_arb["sy"][:, 4]))
            q_tf_j4, _ = m_j16.query_pure(e_tf_j4, torch.from_numpy(train_eval_arb["qx_int"]))
            q_tf_j5, _ = m_j16.query_pure(e_tf_j5, torch.from_numpy(train_eval_arb["qx_int"]))
            gate08_train_diag["teacher_forced_init_J16_step4_to_5"] = {
                "oracle_at_step4_acc": _metrics_from_probs(q_tf_j4.numpy(), train_eval_arb["qy"], tr_tgts_arb["post_qry"][3])["acc"],
                "after_1step_untrained_J16_acc": _metrics_from_probs(q_tf_j5.numpy(), train_eval_arb["qy"], tr_tgts_arb["post_qry"][4])["acc"],
                "after_1step_untrained_J16_kl": _metrics_from_probs(q_tf_j5.numpy(), train_eval_arb["qy"], tr_tgts_arb["post_qry"][4])["kl_regret"],
            }

        # ------------------------------------------------------------------
        # 5. Gate 09: Deterministic Additive Joint Comparator (beta = 8.0)
        # ------------------------------------------------------------------
        # Build quick arrays for Fresh_Canon_Full_108 & Canon_Basis_TUNE_108
        def _arr_short(eps):
            N = len(eps)
            sx_i = np.array([[_INPUT_TO_IDX[x] for x, _ in e["supp_xy"]] for e in eps], dtype=np.int64)
            sy = np.array([[y for _, y in e["supp_xy"]] for e in eps], dtype=np.int64)
            qx_i = np.array([[_INPUT_TO_IDX[q] for q in e["qry_pts"]] for e in eps], dtype=np.int64)
            qy = np.array([e["qry_tgts"] for e in eps], dtype=np.int64)
            return sx_i, sy, qx_i, qy

        gate09_additive: Dict[str, Any] = {}
        for pname, eps in (("Fresh_Canon_Full_108", pf01["pop_canon"]), ("Canon_Basis_TUNE_108", pop_canon_basis_108)):
            sxi, syy, qxi, qyy = _arr_short(eps)
            tg_p = compute_exact_public_targets_batch(sxi, syy, qxi, (4, 8))
            add_cl = deterministic_additive_joint_update(sxi, syy, qxi, boundaries=(4, 8), beta=BETA_ADDITIVE_COMP, apply_bound=True)
            add_un = deterministic_additive_joint_update(sxi, syy, qxi, boundaries=(4, 8), beta=BETA_ADDITIVE_COMP, apply_bound=False)
            gate09_additive[pname] = {
                "beta": BETA_ADDITIVE_COMP,
                "C_e": add_cl["C_e"],
                "max_e_norm_seen": add_cl["max_e_norm_seen"],
                "clip_hits": add_cl["clip_hits"],
                "step4": _metrics_from_probs(add_cl["probs_by_b"][4], qyy, tg_p["post_qry"][0]),
                "step8": _metrics_from_probs(add_cl["probs_by_b"][8], qyy, tg_p["post_qry"][1]),
                "bound_altered_prob_max_diff": round(float(np.max(np.abs(add_cl["probs_by_b"][8] - add_un["probs_by_b"][8]))), 8),
            }

        # ------------------------------------------------------------------
        # 6. Gate 06: Mandatory 15-Step Timing Preflight Across All 8 Arms (16 Fits Projection)
        # ------------------------------------------------------------------
        arm_specs = [
            ("F-S", "F", 16, BOUNDARIES_SPARSE, False, "G-A"),
            ("F-D", "F", 16, BOUNDARIES_DENSE, False, "G-A"),
            ("F-P", "F", 16, BOUNDARIES_DENSE, True, "G-A"),
            ("J-S", "J", 16, BOUNDARIES_SPARSE, False, "G-A"),
            ("J-D", "J", 16, BOUNDARIES_DENSE, False, "G-A"),
            ("J-P", "J", 16, BOUNDARIES_DENSE, True, "G-A"),
            ("F-KD", "F", 16, BOUNDARIES_DENSE, False, "G-K"),
            ("F-KP", "F", 16, BOUNDARIES_DENSE, True, "G-K"),
        ]
        preflight: Dict[str, Any] = {}
        proj_total_16fits = 0.0
        for arm_name, fam, dd, bounds, use_st, geom in arm_specs:
            mod = SeamSeparatedOrgan(fam, dd, seed=20261204)
            opt = torch.optim.AdamW(mod.parameters(), lr=3e-3, weight_decay=1e-4)
            mod.train()
            r_mat = schedules_600["s20261204"]["rules"]
            g_mat = schedules_600["s20261204"]["geoms"]
            c0 = process_cpu_seconds()
            t0 = time.perf_counter()
            for bi in range(15):
                r_b, g_b = r_mat[bi], g_mat[bi]
                if geom == "G-A":
                    sxi = tp["sK_idx81"][g_b]
                    qxi, qxt = tp["q_idx81"][g_b], tp["q_x_int"][g_b]
                else:
                    sxi = canon_train_pool["sK_canon_idx81"][g_b]
                    qxi, qxt = canon_train_pool["q_idx81"][g_b], canon_train_pool["q_x_int"][g_b]
                sxt = all_inputs_np[sxi]
                syb = y_tbl[r_b[:, None], sxi]
                tg_b = compute_exact_public_targets_batch(sxi, syb, qxi, bounds)
                opt.zero_grad()
                out = forward_seam_objective_batch(mod, torch.from_numpy(sxt), torch.from_numpy(syb), torch.from_numpy(qxt), tg_b, bounds, use_state_sup=use_st)
                out["loss_total"].backward()
                torch.nn.utils.clip_grad_norm_(mod.parameters(), 2.0)
                opt.step()
            cpu15 = max(0.0, process_cpu_seconds() - c0)
            wall15 = time.perf_counter() - t0
            proj_2fits = cpu15 * (600.0 / 15.0) * 2.0
            proj_total_16fits += proj_2fits
            preflight[arm_name] = {
                "steps_benchmarked": 15,
                "cpu_15_steps_s": round(cpu15, 4),
                "wall_15_steps_s": round(wall15, 4),
                "proj_2fits_600steps_cpu_s": round(proj_2fits, 2),
            }

        feasible = proj_total_16fits <= 1250.0
        led = wd.finish(status="succeeded")

        # Save outputs
        (EXP_SEAM01R_DIR / "PUBLIC-POSTERIOR-TARGET-VERIFICATION.json").write_text(json.dumps({
            "run_id": "FPI-SEAM-01R-ACQ-V01",
            "max_err_qry": max_tgt_qry_err,
            "max_err_marg": max_tgt_marg_err,
            "max_err_joint": max_tgt_joint_err,
            "vector_vs_seq_grad_max_err": grad_parity_err,
            "coupled_witness_rowspan_audit": coupled_audit,
            "custody_packet_and_validator_test": custody_pkt_check,
            "init_state_sha256_verified": init_hashes,
        }, indent=2), encoding="utf-8")

        (EXP_SEAM01R_DIR / "TRAINING-GEOMETRY-AND-POPULATION-LOCK.json").write_text(json.dumps({
            "run_id": "FPI-SEAM-01R-ACQ-V01",
            "dev_confirm_54_unmaterialized_untouched": True,
            "train_rules": len(train_rules),
            "tune_rules": len(tune_rules),
            "schedules_600_steps": {"seeds": [20261204, 20261205], "first_300_matches_seam01_exactly": True},
            "opened_tune_populations": {
                "Fresh_Canon_Full_108": len(pf01["pop_canon"]),
                "Fresh_Coord_G1_108": len(pf01["pop_g1"]),
                "PartialRank_Stratified_162": len(pf01["pop_part"]),
                "Coupled_Witness_AB_54": len(pop_coupled_r),
                "Canon_Basis_TUNE_108": len(pop_canon_basis_108),
                "Hist_tune_K_108": len(cm_b["tune_K"]),
                "Secondary_H1_Pop_K": len(h1_pc["pop_K"]),
                "Secondary_H1_Pop_G": len(h1_pc["pop_G"]),
            },
            "gate08_train_only_diagnostics": gate08_train_diag,
            "gate09_deterministic_additive_beta8": gate09_additive,
            "preflight_16fits_benchmark": preflight,
            "projected_16fits_total_cpu_s": round(proj_total_16fits, 2),
            "feasible_within_1250s_fit_budget": feasible,
            "ledger_entry": led,
        }, indent=2), encoding="utf-8")

        md_anat = [
            "# Decoder & Gradient Anatomy (`FPI-SEAM-01R`, `Gates 02 & 08 TRAIN-Only`)",
            "",
            f"- **Finite-Difference Verification:** Autograd vs central finite difference (`h=1e-4`) max error `<= {max(v['fd_max_err'] for g in jac_table.values() for v in g.values()):.8f}` across all operand supports (`0..4` nonzero coords).",
            "- **Uniform `e = 0` Asymmetric Mechanism:** Only `nz = 0` (`x = (0,0,0,0)`) exposes intercept `b` directly (`J_Q` Frobenius norm `> 0`); any `nz >= 1` operand annihilates first derivatives identically (`0.0`) because at least two uniform factors enter `conv3`.",
            "",
            "| State Regime | `nz=0` Frob (`b` blk) | `nz=1` Frob | `nz=2` Frob | `nz=3` Frob | `nz=4` Frob |",
            "|---|---:|---:|---:|---:|---:|",
        ]
        for reg_name in ("uniform_e0", "small_eps_0.05", "after_1_step_init_net"):
            r = jac_table[reg_name]
            md_anat.append(f"| `{reg_name}` | `{r['nz_0']['frob_norm']} ({r['nz_0']['group_norms']['b']})` | `{r['nz_1']['frob_norm']}` | `{r['nz_2']['frob_norm']}` | `{r['nz_3']['frob_norm']}` | `{r['nz_4']['frob_norm']}` |")
        md_anat.extend([
            "",
            "## Initial Network Gradient Norms Across Losses (`batch=36`, `G-A` step 0)",
            "| Arm + Objective | `fc1_grad` | `fc2_grad` | `fc_out_grad` | `total_grad` |",
            "|---|---:|---:|---:|---:|",
        ])
        for k, v in grad_anatomy.items():
            md_anat.append(f"| `{k}` | `{v['fc1_grad']}` | `{v['fc2_grad']}` | `{v['fc_out_grad']}` | `{v['total_grad']}` |")
        md_anat.extend([
            "",
            f"- **Gate 08 Teacher-Forced Transition (`init J16` at exact step-4 Bayesian state):** Step-4 oracle acc = `{gate08_train_diag['teacher_forced_init_J16_step4_to_5']['oracle_at_step4_acc']}`, after 1 untrained step = `{gate08_train_diag['teacher_forced_init_J16_step4_to_5']['after_1step_untrained_J16_acc']}` (`kl_regret = {gate08_train_diag['teacher_forced_init_J16_step4_to_5']['after_1step_untrained_J16_kl']}`).",
            f"- **Gate 09 Deterministic Additive Joint Baseline (`beta=8.0`, `C_e={gate09_additive['Fresh_Canon_Full_108']['C_e']}`):** `Fresh_Canon_Full_108` step-8 acc = `{gate09_additive['Fresh_Canon_Full_108']['step8']['acc']}` (`cll={gate09_additive['Fresh_Canon_Full_108']['step8']['cll']}`), `Canon_Basis_TUNE_108` step-8 acc = `{gate09_additive['Canon_Basis_TUNE_108']['step8']['acc']}`, clip hits = `{gate09_additive['Fresh_Canon_Full_108']['clip_hits']}`.",
        ])
        (EXP_SEAM01R_DIR / "GRADIENT-AND-DECODER-ANATOMY.md").write_text("\n".join(md_anat) + "\n", encoding="utf-8")

        with open(SEAM01R_CACHE_DIR / "prep_01r_cache.pkl", "wb") as fh:
            pickle.dump({
                "train_rules": train_rules,
                "tune_rules": tune_rules,
                "schedules_600": schedules_600,
                "canon_train_pool": canon_train_pool,
                "train_eval_arb": train_eval_arb,
                "train_eval_gk": train_eval_gk,
                "pop_canon": pf01["pop_canon"],
                "pop_g1": pf01["pop_g1"],
                "pop_part": pf01["pop_part"],
                "pop_coupled_r": pop_coupled_r,
                "pop_canon_basis_108": pop_canon_basis_108,
                "pop_hist_tune_K": cm_b["tune_K"],
                "preflight": preflight,
                "proj_total_16fits": proj_total_16fits,
                "feasible": feasible,
                "jac_table": jac_table,
                "grad_anatomy": grad_anatomy,
            }, fh, protocol=pickle.HIGHEST_PROTOCOL)

        print("FPI-SEAM-01R PREP & PREFLIGHT COMPLETE:", json.dumps({
            "projected_16fits_cpu_s": round(proj_total_16fits, 2),
            "feasible_within_1250s": feasible,
            "preflight_per_arm": {k: v["proj_2fits_600steps_cpu_s"] for k, v in preflight.items()},
            "coupled_A_det_of_4corr": coupled_audit["A_w0_plus_w1"]["n_corr_4_strictly_determined"],
            "coupled_B_det_of_4corr": coupled_audit["B_w0_plus_b"]["n_corr_4_strictly_determined"],
            "gate09_canon_acc8": gate09_additive["Fresh_Canon_Full_108"]["step8"]["acc"],
            "cum_cpu_s": led["cum_cpu_s"],
        }, indent=2))
    except Exception as exc:
        wd.finish(status="failed", error_msg=str(exc))
        raise


if __name__ == "__main__":
    main()
