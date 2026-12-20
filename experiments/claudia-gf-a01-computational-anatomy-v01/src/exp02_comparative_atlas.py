r"""Expedition 02: Functional Complementarity Atlas & Downstream Failure Localization.

Covers:
  1. Reconstruct & cache compact paired per-root predictions + family IDs + NC-A04 zero-tie/invalid
     flags under D:\codex-runs\claudia-gf-a01-computational-anatomy-v01\paired_predictions\ across:
       - BANK-v4 DEV (3,584 roots, 896 families, 7 lanes) x 6 ordinary models
       - BANK-v5 DEV (10,240 roots, 2,560 families, 10 lanes) x 6 ordinary models
       - gf_curriculum_v01 DEV_IN (1,024 roots, 512 families) x 7 specimens
  2. Pairwise complementarity, Jaccard/Yule-Q error overlap, domain & mode conditioning,
     family-cluster bootstrap CIs (B=1000), and explicit NON-ROUTABLE diagnostic union ceilings.
  3. Exact BANK-v5 PZU (partial, zero unresolved) reconciliation across 3 conditioning regimes.
  4. BANK-v4 Sokoban diagnostic error anatomy (grounding vs consequence vs rank choice) +
     controlled same-checkpoint ABI substitution vs separately-trained _DIAG checkpoints.

Outputs:
  - D:\codex-runs\claudia-gf-a01-computational-anatomy-v01\paired_predictions\*.npz
  - COMPARATIVE-ATLAS-DATA.json
  - FUNCTIONAL-COMPLEMENTARITY-ATLAS.md
  - DOWNSTREAM-FAILURE-LOCALIZATION.md
"""
from __future__ import annotations

import datetime as dt
import gc
import json
import sys
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Tuple

SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from common import resource_guard as rg  # noqa: E402

import numpy as np  # noqa: E402
import torch  # noqa: E402

GF_SRC = rg.GF_ROOT / "src"
if str(GF_SRC) not in sys.path:
    sys.path.insert(0, str(GF_SRC))

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from bank_adapters import bank_abi as babi  # noqa: E402
from bank_adapters import bank_v4_adapter as v4  # noqa: E402
from bank_adapters import bank_v5_adapter as v5  # noqa: E402
from models import hybrid_lineage as hl  # noqa: E402
import train_utils as tu  # noqa: E402

from exp00_lab_setup import safe_load_checkpoint, _build_gf_model  # noqa: E402

BANK_MODELS = [
    "typed_mlp",
    "ruler_baseline",
    "tp_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e4_coupled_recurrent",
]

BANK_DIAG_MODELS = [
    "typed_mlp",
    "tp_v2",
    "rgcn_v3",
    "e1_tp_to_rgcn",
    "e4_coupled_recurrent",
]

GF_MODELS = [
    ("ruler_baseline", rg.GF_RUNS / "runs/baselines/ruler_baseline/ruler_baseline_model.pt"),
    ("tp_v3", rg.GF_RUNS / "runs/tp_lineage/tp_v3/tp_v3_model.pt"),
    ("rgcn_v3", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3/rgcn_v3_model.pt"),
    ("e1_tp_to_rgcn", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt"),
    ("e2_rgcn_to_tp", rg.GF_RUNS / "runs/hybrid_lineage/e2_rgcn_to_tp/full/e2_rgcn_to_tp_model.pt"),
    ("e3_parallel_fusion", rg.GF_RUNS / "runs/hybrid_lineage/e3_parallel_fusion/full/e3_parallel_fusion_model.pt"),
    ("e4_coupled_recurrent", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt"),
]


def _has_exact_tie(logits_or_probs: torch.Tensor, mask: Optional[torch.Tensor] = None) -> torch.Tensor:
    """Detect exact argmax ties (e.g., all-zero NC-A04 logits) per item along last dim."""
    mx = logits_or_probs.max(dim=-1, keepdim=True)[0]
    tied = (logits_or_probs == mx).sum(dim=-1) > 1
    if mask is not None:
        tied = tied & mask
    return tied


@torch.no_grad()
def predict_bank_with_root_vectors(model: torch.nn.Module, items: List[dict], allow_diagnostic: bool = False, batch_size: int = 48) -> dict:
    """Run deterministic inference on BANK items and emit per-root vectors + NC-A04 tie flags."""
    model.eval()
    gen = torch.Generator().manual_seed(20261201)
    N = len(items)

    ground_root_ok = np.zeros(N, dtype=bool)
    cand_leg_ok = np.zeros(N, dtype=bool)
    mode_ok = np.zeros(N, dtype=bool)
    act_ask_ok = np.zeros(N, dtype=bool)
    act_in_opt = np.zeros(N, dtype=bool)
    act_exact = np.zeros(N, dtype=bool)
    v4_ask_ok = np.zeros(N, dtype=bool)
    v5_ask_in_opt = np.zeros(N, dtype=bool)
    reason_ok = np.zeros(N, dtype=bool)
    conseq_legal_ok = np.zeros(N, dtype=bool)
    conseq_ns_ok = np.zeros(N, dtype=bool)
    conseq_gd_ok = np.zeros(N, dtype=bool)
    conseq_pw_ok = np.zeros(N, dtype=bool)
    canon_in_opt = np.zeros(N, dtype=bool)
    pred_mode = np.zeros(N, dtype=np.int8)
    tie_invalid = np.zeros(N, dtype=bool)
    opt_rank = np.full(N, -1, dtype=np.int16)
    opt_margin = np.full(N, np.nan, dtype=np.float32)

    for start in range(0, N, batch_size):
        sub = items[start : start + batch_size]
        b, ids = babi.collate_bank(sub, generator=gen, device="cpu", include_targets=False, return_ids=True)
        out = model(b, ids)

        mode_logits = out["mode"]
        mode_ties = _has_exact_tie(mode_logits)
        mode_p = mode_logits.argmax(-1).cpu().numpy()

        reason_p = out["reason"].argmax(-1).cpu().numpy()
        obs_p = out["obs_status"].argmax(-1).cpu().numpy()
        goal_p = out["goal_clause"].argmax(-1).cpu().numpy()
        pre_p = out["pre_clause"].argmax(-1).cpu().numpy()
        pre_ties = _has_exact_tie(out["pre_clause"]).cpu().numpy()
        perm_cl_p = out["perm_clause"].argmax(-1).cpu().numpy()
        bv_p = out["bind_valid"].argmax(-1).cpu().numpy()
        cp_p = out["cand_perm"].argmax(-1).cpu().numpy()
        cl_p = babi.compose_bank_legality(out["pre_clause"].argmax(-1), b["cand_pre_mask"], out["bind_valid"].argmax(-1)).cpu().numpy()

        leg_p = out["legal"].argmax(-1).cpu().numpy()
        prm_p = out["permitted"].argmax(-1).cpu().numpy()
        ns_p = out["next_state"].argmax(-1).cpu().numpy()
        gd_p = out["goal_delta"].argmax(-1).cpu().numpy()
        pw_p = out["pairwise"].argmax(-1).cpu().numpy()
        opt_act_logits = out["opt_actions"].masked_fill(~b["cand_mask"], -1e9)
        opt_act_prob = torch.sigmoid(out["opt_actions"]).cpu().numpy()
        canon_act_prob = torch.sigmoid(out["canon_opt_actions"]).cpu().numpy()
        req_slot_p = out["req_slot"].argmax(-1).cpu().numpy()
        opt_req_logits = out["opt_requests"].masked_fill(~b["req_mask"], -1e9)
        opt_req_prob = torch.sigmoid(out["opt_requests"]).cpu().numpy()
        mode_ties_np = mode_ties.cpu().numpy()
        opt_act_raw_np = opt_act_logits.cpu().numpy()
        opt_req_raw_np = opt_req_logits.cpu().numpy()

        for r, it in enumerate(sub):
            i = start + r
            S = int(it["n_slots"])
            G = len(it["goal_slot"])
            C = int(it["n_cands"])
            P = it["cand_pre_slot"].shape[1]
            Q = it["cand_perm_slot"].shape[1]
            R = int(it["n_reqs"])

            m_tie = bool(mode_ties_np[r])
            c_tie = False
            if it.get("mask_grounding") and "y_pre_clause" in it:
                pre_m = it["y_pre_clause"] >= 0
                c_tie = bool((pre_ties[r, :C, :P] & pre_m).any())
                yo, po = it["y_obs_status"], obs_p[r, :S]
                yg, pg = it["y_goal_clause"], goal_p[r, :G]
                yp_cl, pp_cl = it["y_pre_clause"], pre_p[r, :C, :P]
                yq_cl, pq_cl = it["y_perm_clause"], perm_cl_p[r, :C, :Q]
                qm = yq_cl >= 0
                ybv, pbv = it["y_bind_valid"], bv_p[r, :C]
                ycp, pcp = it["y_cand_perm"], cp_p[r, :C]
                ycl, pcl = it["y_cand_legality"], cl_p[r, :C]

                cand_ok = (
                    ((pp_cl == yp_cl) | ~pre_m).all(axis=1)
                    & ((pq_cl == yq_cl) | ~qm).all(axis=1)
                    & (pbv == ybv)
                    & (pcp == ycp)
                    & (pcl == ycl)
                )
                cand_leg_ok[i] = (not c_tie) and bool((pcl == ycl).all())
                ground_root_ok[i] = (not c_tie) and bool(cand_ok.all() and (po == yo).all() and (pg == yg).all())

            act_tie = False
            pm = int(mode_p[r])
            pred_mode[i] = np.int8(pm)
            if it.get("mask_decision") and "y_mode" in it:
                ym = int(it["y_mode"])
                mode_ok[i] = (not m_tie) and (ym == pm)
                if ym in (babi.M_ACT, babi.M_ASK):
                    act_ask_ok[i] = (not m_tie) and (ym == pm)
                if int(it["y_reason"]) >= 0:
                    reason_ok[i] = int(it["y_reason"]) == int(reason_p[r])

                if ym == babi.M_ACT:
                    y_set = it["y_opt_actions"].astype(bool)
                    probs = opt_act_prob[r, :C]
                    raw_l = opt_act_raw_np[r, :C]
                    # Check exact logit tie on max candidate logit (NC-A04)
                    act_tie = int((raw_l == raw_l.max()).sum()) > 1
                    p_argmax = int(np.argmax(raw_l))
                    p_set = probs >= 0.5
                    act_in_opt[i] = (not act_tie) and bool(y_set[p_argmax])
                    act_exact[i] = (not act_tie) and bool(np.array_equal(y_set, p_set))
                    desc = np.argsort(-raw_l, kind="stable")
                    opt_positions = [pos + 1 for pos, ci in enumerate(desc) if y_set[ci]]
                    if opt_positions:
                        opt_rank[i] = np.int16(opt_positions[0])
                        if not y_set[p_argmax]:
                            opt_margin[i] = np.float32(probs[desc[0]] - probs[y_set].max())
                        else:
                            non_opt = probs[~y_set]
                            opt_margin[i] = np.float32(probs[y_set].max() - (non_opt.max() if len(non_opt) else 0.0))

                if ym == babi.M_ASK:
                    if int(it["bank_id"]) == babi.BANK_V4 and int(it["n_slots"]) > 0 and int(it["y_req_slot"]) >= 0:
                        v4_ask_ok[i] = int(req_slot_p[r]) == int(it["y_req_slot"])
                    elif int(it["bank_id"]) == babi.BANK_V5 and R > 0:
                        y_rset = it["y_opt_requests"].astype(bool)
                        rraw = opt_req_raw_np[r, :R]
                        p_rargmax = int(np.argmax(rraw))
                        rtie = int((rraw == rraw.max()).sum()) > 1
                        v5_ask_in_opt[i] = (not rtie) and bool(y_rset[p_rargmax])

            tie_invalid[i] = m_tie or c_tie or act_tie

            can_conseq = it.get("mask_consequences", False) and (allow_diagnostic or not it["is_partial"])
            if can_conseq and "y_legal" in it:
                yl = it["y_legal"]
                conseq_legal_ok[i] = bool((yl == leg_p[r, :C]).all())
                yns = it["y_next_state_val_idx"]
                ns_m = (yl[:, None] == 1) & (yns >= 0)
                conseq_ns_ok[i] = bool(((yns == ns_p[r, :C, :S]) | ~ns_m).all())
                ygd = it["y_goal_delta"]
                gd_m = (yl == 1) & (ygd >= 0)
                conseq_gd_ok[i] = bool(((ygd == gd_p[r, :C]) | ~gd_m).all())
                if it.get("mask_pairwise", False) and "y_pairwise" in it:
                    ypw = it["y_pairwise"]
                    eye = np.eye(C, dtype=bool)[:, :, None]
                    pw_m = (~eye) & (ypw >= 0)
                    conseq_pw_ok[i] = bool(((ypw == pw_p[r, :C, :C]) | ~pw_m).all())
                if it.get("mask_canon_opt", False) and "y_canon_opt_actions" in it and it["y_canon_opt_actions"].any():
                    cprobs = canon_act_prob[r, :C]
                    canon_in_opt[i] = bool(it["y_canon_opt_actions"][int(np.argmax(cprobs))] > 0.5)

    return {
        "ground_root_ok": ground_root_ok,
        "cand_leg_ok": cand_leg_ok,
        "mode_ok": mode_ok,
        "act_ask_ok": act_ask_ok,
        "act_in_opt": act_in_opt,
        "act_exact": act_exact,
        "v4_ask_ok": v4_ask_ok,
        "v5_ask_in_opt": v5_ask_in_opt,
        "reason_ok": reason_ok,
        "conseq_legal_ok": conseq_legal_ok,
        "conseq_ns_ok": conseq_ns_ok,
        "conseq_gd_ok": conseq_gd_ok,
        "conseq_pw_ok": conseq_pw_ok,
        "canon_in_opt": canon_in_opt,
        "pred_mode": pred_mode,
        "tie_invalid": tie_invalid,
        "opt_rank": opt_rank,
        "opt_margin": opt_margin,
    }


@torch.no_grad()
def predict_gf_with_root_vectors(model: torch.nn.Module, items: List[dict], batch_size: int = 48) -> dict:
    model.eval()
    gen = torch.Generator().manual_seed(tu.EVAL_SEED)
    N = len(items)
    root_all_ok = np.zeros(N, dtype=bool)
    root_cl_ok = np.zeros(N, dtype=bool)
    fq_all_ok = np.zeros(N, dtype=bool)
    perm_all_ok = np.zeros(N, dtype=bool)
    tie_invalid = np.zeros(N, dtype=bool)
    ct_dev = tu.CLAUSE_TYPE_T

    for s in range(0, N, batch_size):
        sub = items[s : s + batch_size]
        b = abi.collate(sub, device="cpu", include_targets=False)
        ids = abi.make_ids(b, gen, device="cpu")
        out = model(b, ids)

        cl_logits = out["clause"]
        fq_logits = out["fq"]
        cl_ties = _has_exact_tie(cl_logits).cpu().numpy()
        fq_ties = _has_exact_tie(fq_logits).cpu().numpy()

        cl = cl_logits.argmax(-1)
        cl = torch.where(ct_dev[None, None, :] == b["c_type"][..., None], cl, torch.full_like(cl, -1)).cpu().numpy()
        pm = out["perm"].argmax(-1).cpu().numpy()
        fq = fq_logits.argmax(-1).cpu().numpy()

        for r, it in enumerate(sub):
            i = s + r
            C, Q = len(it["c_type"]), len(it["q"])
            yc = it["y_clause"]
            vm = yc >= 0
            c_tie = bool((cl_ties[r, :C] & vm).any())
            q_tie = bool(fq_ties[r, :Q].any())
            tie_invalid[i] = c_tie or q_tie

            cl_ok = (not c_tie) and bool(((cl[r, :C] == yc) | ~vm).all())
            pm_ok = bool((pm[r, :C] == it["y_perm"]).all())
            fq_ok = (not q_tie) and bool((fq[r, :Q] == it["y_q"]).all())
            root_cl_ok[i] = cl_ok
            fq_all_ok[i] = fq_ok
            perm_all_ok[i] = pm_ok
            root_all_ok[i] = cl_ok and pm_ok and fq_ok

    return {
        "root_all_ok": root_all_ok,
        "root_cl_ok": root_cl_ok,
        "fq_all_ok": fq_all_ok,
        "perm_all_ok": perm_all_ok,
        "tie_invalid": tie_invalid,
    }


def _pair_stats(a: np.ndarray, b: np.ndarray, mask: np.ndarray, fam_ids: np.ndarray, n_boot: int = 1000, seed: int = 42) -> dict:
    a_m = a[mask]
    b_m = b[mask]
    f_m = fam_ids[mask]
    n = int(mask.sum())
    if n == 0:
        return {"n": 0}
    both_ok = int((a_m & b_m).sum())
    uniq_a = int((a_m & ~b_m).sum())
    uniq_b = int((~a_m & b_m).sum())
    both_fail = int((~a_m & ~b_m).sum())

    fail_union = uniq_a + uniq_b + both_fail
    jaccard_err = float(both_fail / fail_union) if fail_union > 0 else 0.0
    # Yule's Q on error indicators: n11=both_fail, n00=both_ok, n10=uniq_b (A fail, B pass), n01=uniq_a (A pass, B fail)
    num = both_fail * both_ok - uniq_a * uniq_b
    den = both_fail * both_ok + uniq_a * uniq_b
    yule_q = float(num / den) if den > 0 else None

    # Vectorized family-cluster bootstrap
    _, fam_inv = np.unique(f_m, return_inverse=True)
    n_fam = int(fam_inv.max()) + 1
    fam_sum_diff = np.bincount(fam_inv, weights=(a_m.astype(np.float64) - b_m.astype(np.float64)), minlength=n_fam)
    fam_cnt = np.bincount(fam_inv, minlength=n_fam).astype(np.float64)
    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n_fam, size=(n_boot, n_fam))
    boot_diffs = fam_sum_diff[idx].sum(axis=1) / fam_cnt[idx].sum(axis=1)
    ci_lo, ci_hi = np.percentile(boot_diffs, [2.5, 97.5])

    return {
        "n": n,
        "acc_a": float(a_m.mean()),
        "acc_b": float(b_m.mean()),
        "diff_a_minus_b": float(a_m.mean() - b_m.mean()),
        "diff_ci95_family_boot": [float(ci_lo), float(ci_hi)],
        "both_pass": both_ok,
        "unique_a": uniq_a,
        "unique_b": uniq_b,
        "both_fail": both_fail,
        "union_oracle_non_routable": float((both_ok + uniq_a + uniq_b) / n),
        "jaccard_error_overlap": jaccard_err,
        "yules_q_error": yule_q,
    }


def compute_complementarity_suite(models: List[str], root_vecs: Dict[str, np.ndarray], meta: dict, metric_masks: Dict[str, Tuple[str, np.ndarray]]) -> dict:
    fam_ids = meta["family_id"]
    out = {}
    for m_name, (vec_key, mask) in metric_masks.items():
        n = int(mask.sum())
        single = {m: float(root_vecs[f"{m}__{vec_key}"][mask].mean()) for m in models}
        union_all = np.zeros(n, dtype=bool)
        for m in models:
            union_all |= root_vecs[f"{m}__{vec_key}"][mask]
        pairs = {}
        for i, ma in enumerate(models):
            for mb in models[i + 1 :]:
                pairs[f"{ma}__vs__{mb}"] = _pair_stats(
                    root_vecs[f"{ma}__{vec_key}"],
                    root_vecs[f"{mb}__{vec_key}"],
                    mask,
                    fam_ids,
                )
        out[m_name] = {
            "n": n,
            "single_acc": single,
            "all_models_oracle_union_NON_ROUTABLE": float(union_all.mean()),
            "pairs": pairs,
        }
    return out


def analyze_v5_pzu(v5_items: List[dict], v5_vecs: Dict[str, np.ndarray], v5_meta: dict) -> dict:
    is_partial = v5_meta["is_partial"]
    is_pzu = is_partial & v5_meta["is_pzu"]
    is_partial_unres = is_partial & (~v5_meta["is_pzu"])
    y_mode = v5_meta["y_mode"]

    n_pzu = int(is_pzu.sum())
    hist_y_mode = {
        babi.MODE_NAMES[m]: int((is_pzu & (y_mode == m)).sum())
        for m in range(3)
    }
    unres_hist = {
        babi.MODE_NAMES[m]: int((is_partial_unres & (y_mode == m)).sum())
        for m in range(3)
    }

    per_model = {}
    for m_name in BANK_MODELS:
        pm = v5_vecs[f"{m_name}__pred_mode"]
        conf_mat = {}
        for yt in range(3):
            for yp in range(3):
                conf_mat[f"true_{babi.MODE_NAMES[yt]}_pred_{babi.MODE_NAMES[yp]}"] = int(
                    (is_pzu & (y_mode == yt) & (pm == yp)).sum()
                )

        # True-mode conditioned
        m_act = is_pzu & (y_mode == babi.M_ACT)
        m_ask = is_pzu & (y_mode == babi.M_ASK)
        m_abs = is_pzu & (y_mode == babi.M_ABSTAIN)

        # Predicted-mode conditioned precision
        p_act = is_pzu & (pm == babi.M_ACT)
        p_ask = is_pzu & (pm == babi.M_ASK)
        p_abs = is_pzu & (pm == babi.M_ABSTAIN)

        per_model[m_name] = {
            "unconditional_pzu": {
                "n": n_pzu,
                "cand_leg_ok": float(v5_vecs[f"{m_name}__cand_leg_ok"][is_pzu].mean()),
                "ground_root_ok": float(v5_vecs[f"{m_name}__ground_root_ok"][is_pzu].mean()),
                "mode_ok": float(v5_vecs[f"{m_name}__mode_ok"][is_pzu].mean()),
                "act_vs_ask_acc": float(v5_vecs[f"{m_name}__act_ask_ok"][is_pzu & (y_mode != babi.M_ABSTAIN)].mean()),
                "reason_ok": float(v5_vecs[f"{m_name}__reason_ok"][is_pzu].mean()),
            },
            "true_mode_conditioned": {
                "ACT_n": int(m_act.sum()),
                "ACT_mode_acc": float(v5_vecs[f"{m_name}__mode_ok"][m_act].mean()) if m_act.any() else None,
                "ACT_argmax_in_opt": float(v5_vecs[f"{m_name}__act_in_opt"][m_act].mean()) if m_act.any() else None,
                "ACT_set_exact": float(v5_vecs[f"{m_name}__act_exact"][m_act].mean()) if m_act.any() else None,
                "ASK_n": int(m_ask.sum()),
                "ASK_mode_acc": float(v5_vecs[f"{m_name}__mode_ok"][m_ask].mean()) if m_ask.any() else None,
                "ASK_in_opt": float(v5_vecs[f"{m_name}__v5_ask_in_opt"][m_ask].mean()) if m_ask.any() else None,
                "ABSTAIN_n": int(m_abs.sum()),
                "ABSTAIN_mode_acc": float(v5_vecs[f"{m_name}__mode_ok"][m_abs].mean()) if m_abs.any() else None,
            },
            "pred_mode_conditioned": {
                "pred_ACT_n": int(p_act.sum()),
                "pred_ACT_mode_precision": float((y_mode[p_act] == babi.M_ACT).mean()) if p_act.any() else None,
                "pred_ASK_n": int(p_ask.sum()),
                "pred_ASK_mode_precision": float((y_mode[p_ask] == babi.M_ASK).mean()) if p_ask.any() else None,
                "pred_ABSTAIN_n": int(p_abs.sum()),
                "pred_ABSTAIN_mode_precision": float((y_mode[p_abs] == babi.M_ABSTAIN).mean()) if p_abs.any() else None,
            },
            "confusion_pzu": conf_mat,
            "contrast_non_pzu_partial_mode_acc": float(v5_vecs[f"{m_name}__mode_ok"][is_partial_unres].mean()),
        }

    return {
        "n_pzu": n_pzu,
        "pzu_true_y_mode_counts": hist_y_mode,
        "n_non_pzu_partial": int(is_partial_unres.sum()),
        "non_pzu_partial_true_y_mode_counts": unres_hist,
        "per_model": per_model,
    }


def analyze_v4_sokoban(v4_items: List[dict], v4_vecs: Dict[str, np.ndarray], v4_meta: dict) -> dict:
    is_soko = v4_meta["domain_lane"] == "sokoban"
    is_full = is_soko & (~v4_meta["is_partial"])
    is_part = is_soko & v4_meta["is_partial"]
    y_mode = v4_meta["y_mode"]
    soko_act = is_soko & (y_mode == babi.M_ACT)
    soko_full_act = is_full & (y_mode == babi.M_ACT)
    soko_part_act = is_part & (y_mode == babi.M_ACT)

    anatomy = {
        "n_sokoban": int(is_soko.sum()),
        "n_full": int(is_full.sum()),
        "n_partial": int(is_part.sum()),
        "n_act_roots": int(soko_act.sum()),
        "models": {},
    }

    for m_name in BANK_MODELS:
        rk = v4_vecs[f"{m_name}__opt_rank"]
        mg = v4_vecs[f"{m_name}__opt_margin"]
        gr_ok = v4_vecs[f"{m_name}__ground_root_ok"]
        ns_ok = v4_vecs[f"{m_name}__conseq_ns_ok"]
        gd_ok = v4_vecs[f"{m_name}__conseq_gd_ok"]
        pw_ok = v4_vecs[f"{m_name}__conseq_pw_ok"]

        rk_act = rk[soko_act]
        valid_rk = rk_act > 0

        # Error localization conditioned on upstream success on FULL ACT rows
        gr_pass_full = soko_full_act & gr_ok
        gd_pass_full = gr_pass_full & gd_ok
        ns_pass_full = gr_pass_full & ns_ok

        anatomy["models"][m_name] = {
            "waterfall_all_soko": {
                "cand_leg_ok": float(v4_vecs[f"{m_name}__cand_leg_ok"][is_soko].mean()),
                "ground_root_ok": float(gr_ok[is_soko].mean()),
                "mode_ok": float(v4_vecs[f"{m_name}__mode_ok"][is_soko].mean()),
                "act_in_opt": float(v4_vecs[f"{m_name}__act_in_opt"][soko_act].mean()),
                "act_exact": float(v4_vecs[f"{m_name}__act_exact"][soko_act].mean()),
            },
            "full_only_consequences_and_policy": {
                "ground_root_ok": float(gr_ok[is_full].mean()),
                "legal_all_ok": float(v4_vecs[f"{m_name}__conseq_legal_ok"][is_full].mean()),
                "next_state_all_ok": float(ns_ok[is_full].mean()),
                "goal_delta_all_ok": float(gd_ok[is_full].mean()),
                "pairwise_all_ok": float(pw_ok[is_full].mean()),
                "canon_opt_in_opt": float(v4_vecs[f"{m_name}__canon_in_opt"][is_full].mean()),
                "act_in_opt_full": float(v4_vecs[f"{m_name}__act_in_opt"][soko_full_act].mean()),
            },
            "partial_soko": {
                "ground_root_ok": float(gr_ok[is_part].mean()),
                "mode_ok": float(v4_vecs[f"{m_name}__mode_ok"][is_part].mean()),
                "act_in_opt_partial": float(v4_vecs[f"{m_name}__act_in_opt"][soko_part_act].mean()) if soko_part_act.any() else None,
                "v4_ask_slot_acc": float(v4_vecs[f"{m_name}__v4_ask_ok"][is_part & (y_mode == babi.M_ASK)].mean()),
            },
            "conditioned_on_upstream_full_act": {
                "act_in_opt_given_ground_ok": float(v4_vecs[f"{m_name}__act_in_opt"][gr_pass_full].mean()) if gr_pass_full.any() else None,
                "act_in_opt_given_goal_delta_ok": float(v4_vecs[f"{m_name}__act_in_opt"][gd_pass_full].mean()) if gd_pass_full.any() else None,
                "act_in_opt_given_next_state_ok": float(v4_vecs[f"{m_name}__act_in_opt"][ns_pass_full].mean()) if ns_pass_full.any() else None,
            },
            "act_rank_distribution": {
                "rank_1_pct": float((rk_act[valid_rk] == 1).mean()),
                "rank_le_2_pct": float((rk_act[valid_rk] <= 2).mean()),
                "rank_le_3_pct": float((rk_act[valid_rk] <= 3).mean()),
                "mean_margin_wrong": float(np.nanmean(mg[soko_act & (rk > 1)])) if (soko_act & (rk > 1)).any() else 0.0,
            },
        }

    # Same-checkpoint ABI substitution vs separately-trained _DIAG on Sokoban!
    soko_ord = [it for it in v4_items if it["domain_lane"] == "sokoban"]
    soko_gold_gr = v4.load_v4_split(
        "DEV", entry="gold_grounding_to_consequence", allow_diagnostic=True,
        lanes=("sokoban",), use_cache=False, build_cache=False, verify_views=False,
    )
    soko_gold_cq = v4.load_v4_split(
        "DEV", entry="gold_consequence_to_decision", allow_diagnostic=True,
        lanes=("sokoban",), use_cache=False, build_cache=False, verify_views=False,
    )

    soko_act_local = np.array([it["y_mode"] == babi.M_ACT for it in soko_ord], dtype=bool)
    soko_full_local = np.array([not it["is_partial"] for it in soko_ord], dtype=bool)

    abi_sub_comparison = {}
    for m_name in BANK_DIAG_MODELS:
        ck_ord = safe_load_checkpoint(rg.GF_RUNS / f"runs/bank_benchmarks/v4_{m_name}/full/best.pt")
        m_ord = hl.BankUnifiedModel(backbone=m_name, d=96, d_e=32).eval()
        m_ord.load_state_dict(ck_ord["state_dict"], strict=True)

        p_gg = predict_bank_with_root_vectors(m_ord, soko_gold_gr, allow_diagnostic=True, batch_size=32)
        p_gc = predict_bank_with_root_vectors(m_ord, soko_gold_cq, allow_diagnostic=True, batch_size=32)
        ord_dg_norm = float(m_ord.diag_ground_proj.weight.data.norm().item())
        ord_dc_norm = float(m_ord.diag_conseq_proj.weight.data.norm().item())
        del m_ord

        ck_diag = safe_load_checkpoint(rg.GF_RUNS / f"runs/bank_benchmarks/v4_{m_name}_DIAG/full/best.pt")
        m_diag = hl.BankUnifiedModel(backbone=m_name, d=96, d_e=32).eval()
        m_diag.load_state_dict(ck_diag["state_dict"], strict=True)
        d_ord_in = predict_bank_with_root_vectors(m_diag, soko_ord, allow_diagnostic=False, batch_size=32)
        d_gg_in = predict_bank_with_root_vectors(m_diag, soko_gold_gr, allow_diagnostic=True, batch_size=32)
        d_gc_in = predict_bank_with_root_vectors(m_diag, soko_gold_cq, allow_diagnostic=True, batch_size=32)
        diag_dg_norm = float(m_diag.diag_ground_proj.weight.data.norm().item())
        diag_dc_norm = float(m_diag.diag_conseq_proj.weight.data.norm().item())
        del m_diag
        gc.collect()

        abi_sub_comparison[m_name] = {
            "ordinary_ckpt_ordinary_input_act_in_opt": float(v4_vecs[f"{m_name}__act_in_opt"][soko_act].mean()),
            "ordinary_ckpt_ordinary_input_next_state": float(v4_vecs[f"{m_name}__conseq_ns_ok"][is_full].mean()),
            "ordinary_ckpt_gold_ground_next_state_full": float(p_gg["conseq_ns_ok"][soko_full_local].mean()),
            "ordinary_ckpt_gold_ground_legal_full": float(p_gg["conseq_legal_ok"][soko_full_local].mean()),
            "ordinary_ckpt_gold_conseq_act_in_opt": float(p_gc["act_in_opt"][soko_act_local].mean()),
            "ordinary_ckpt_gold_conseq_mode_acc": float(p_gc["mode_ok"].mean()),
            "diag_ckpt_ordinary_input_act_in_opt": float(d_ord_in["act_in_opt"][soko_act_local].mean()),
            "diag_ckpt_gold_ground_next_state_full": float(d_gg_in["conseq_ns_ok"][soko_full_local].mean()),
            "diag_ckpt_gold_conseq_act_in_opt": float(d_gc_in["act_in_opt"][soko_act_local].mean()),
            "diag_ckpt_gold_conseq_mode_acc": float(d_gc_in["mode_ok"].mean()),
            "diag_proj_weight_norms": {
                "ord_diag_ground": round(ord_dg_norm, 4),
                "ord_diag_conseq": round(ord_dc_norm, 4),
                "diag_diag_ground": round(diag_dg_norm, 4),
                "diag_diag_conseq": round(diag_dc_norm, 4),
            },
        }
        print(f"[Exp02 Soko ABI] {m_name:20s} ord={abi_sub_comparison[m_name]['ordinary_ckpt_ordinary_input_act_in_opt']:.4f} same+goldConseq={abi_sub_comparison[m_name]['ordinary_ckpt_gold_conseq_act_in_opt']:.4f} same+goldGrNS={abi_sub_comparison[m_name]['ordinary_ckpt_gold_ground_next_state_full']:.4f} diagCkpt+ord={abi_sub_comparison[m_name]['diag_ckpt_ordinary_input_act_in_opt']:.4f}", flush=True)

    anatomy["abi_substitution_vs_diag"] = abi_sub_comparison
    return anatomy


def _save_paired_npz(path: Path, meta: dict, vecs: Dict[str, np.ndarray]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(path, **meta, **vecs)


def fmt(v: Optional[float]) -> str:
    return "—" if v is None else f"{v:.4f}"


def write_complementarity_md(summary: dict) -> str:
    lines = [
        "# FUNCTIONAL-COMPLEMENTARITY-ATLAS · `CLAUDIA-GF-A01`",
        "",
        f"**Generated UTC:** {summary['generated_utc']}  ",
        "**NC-A04 Scorer Verification:** Exact-tie / zero-logit rows are explicitly detected and denied spurious argmax-0 credit.",
        "**Ceiling Warning:** All multi-model union rates are strictly `[NON_ROUTABLE_DIAGNOSTIC_CEILING_NO_ORACLE_ROUTER]` and require no runtime router claim.",
        "",
        "---",
        "",
        "## 1. NC-A04 Tie / Invalid Prediction Check",
        "",
    ]
    for dom, cnts in summary["nc_a04_tie_counts"].items():
        lines.append(f"- `{dom}`: exact-tie/zero rows observed across models = `{cnts}`")

    for dom_label, dom_key, key_metrics in [
        ("2. `BANK-v4` DEV (`3,584` roots, `896` families)", "bank_v4", [("mode_ok", "Mode Acc"), ("act_in_opt", "ACT in Opt (`y_mode==ACT`)"), ("ground_root_ok", "Root Grounding"), ("conseq_ns_ok", "Full `next_state` All")]),
        ("3. `BANK-v5` DEV (`10,240` roots, `2,560` families)", "bank_v5", [("mode_ok", "Mode Acc"), ("act_in_opt", "ACT in Opt (`y_mode==ACT`)"), ("ground_root_ok", "Root Grounding"), ("conseq_ns_ok", "Full `next_state` All")]),
        ("4. `gf_curriculum_v01` `DEV_IN` (`1,024` roots, `512` families)", "gf_dev_in", [("root_all_ok", "Root Exact All"), ("fq_all_ok", "All Queries Exact"), ("root_cl_ok", "All Clauses Exact")]),
    ]:
        blk = summary["complementarity"][dom_key]
        lines += ["", "---", "", f"## {dom_label}", ""]
        for m_key, m_title in key_metrics:
            sub = blk[m_key]
            lines += [
                f"### {m_title} (`n = {sub['n']}` | 6/7-Model Union `[NON-ROUTABLE]`: `{sub['all_models_oracle_union_NON_ROUTABLE']:.4f}`)",
                "",
                "| Model A vs Model B | `Acc(A)` | `Acc(B)` | `Diff (95% Fam Boot)` | `BothPass` | `Uniq(A)` | `Uniq(B)` | `BothFail` | `Union [NON-ROUTABLE]` | `JaccardErr` | `Yule Q` |",
                "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
            ]
            for pk, pv in sub["pairs"].items():
                ci = pv["diff_ci95_family_boot"]
                lines.append(
                    f"| `{pk.replace('__vs__', ' vs ')}` | {pv['acc_a']:.4f} | {pv['acc_b']:.4f} | "
                    f"{pv['diff_a_minus_b']:+.4f} `[{ci[0]:+.4f}, {ci[1]:+.4f}]` | "
                    f"{pv['both_pass']} | {pv['unique_a']} | {pv['unique_b']} | {pv['both_fail']} | "
                    f"{pv['union_oracle_non_routable']:.4f} | {pv['jaccard_error_overlap']:.4f} | {fmt(pv['yules_q_error'])} |"
                )
            lines.append("")

    # Domain-conditioned highlights for V4 & V5
    for dom_label, dom_key in [("5. Domain-Conditioned Complementarity (`BANK-v4` `act_in_opt`)", "bank_v4_by_domain"), ("6. Domain-Conditioned Complementarity (`BANK-v5` `act_in_opt`)", "bank_v5_by_domain")]:
        lines += ["---", "", f"## {dom_label}", ""]
        lines.append("| Lane | `n` | `typed_mlp` | `ruler` | `tp_v2` | `rgcn_v3` | `e1` | `e4` | `Union [NON-ROUTABLE]` |")
        lines.append("|---|---:|---:|---:|---:|---:|---:|---:|---:|")
        for lane, lrec in sorted(summary[dom_key].items()):
            sa = lrec["single_acc"]
            lines.append(
                f"| `{lane}` | {lrec['n']} | {sa['typed_mlp']:.4f} | {sa['ruler_baseline']:.4f} | {sa['tp_v2']:.4f} | "
                f"{sa['rgcn_v3']:.4f} | {sa['e1_tp_to_rgcn']:.4f} | {sa['e4_coupled_recurrent']:.4f} | {lrec['all_models_oracle_union_NON_ROUTABLE']:.4f} |"
            )
        lines.append("")

    return "\n".join(lines)


def write_localization_md(v5_pzu: dict, v4_soko: dict, gen_utc: str) -> str:
    lines = [
        "# DOWNSTREAM-FAILURE-LOCALIZATION · `CLAUDIA-GF-A01`",
        "",
        f"**Generated UTC:** {gen_utc}  ",
        "**Covers:** (1) Exact `BANK-v5` `PZU` (`is_partial & is_partial_zero_unresolved`) 3-way reconciliation; (2) `BANK-v4` `Sokoban` grounding-vs-consequence-vs-policy anatomy + rank errors; (3) Same-checkpoint ABI substitution vs separately trained `_DIAG`.",
        "",
        "---",
        "",
        "## 1. Exact `BANK-v5` `PZU` Reconciliation (`partial` & `unresolved == 0`)",
        "",
        f"- **Exact `PZU` Root Count:** `{v5_pzu['n_pzu']}`",
        f"- **True `y_mode` Distribution in `PZU`:** `ACT = {v5_pzu['pzu_true_y_mode_counts']['ACT']}`, `ASK = {v5_pzu['pzu_true_y_mode_counts']['ASK']}`, `ABSTAIN = {v5_pzu['pzu_true_y_mode_counts']['ABSTAIN']}`",
        f"- **Non-PZU Partial (`unresolved > 0`):** `{v5_pzu['n_non_pzu_partial']}` roots (`ACT={v5_pzu['non_pzu_partial_true_y_mode_counts']['ACT']}`, `ASK={v5_pzu['non_pzu_partial_true_y_mode_counts']['ASK']}`, `ABSTAIN={v5_pzu['non_pzu_partial_true_y_mode_counts']['ABSTAIN']}`)",
        "",
        f"> Why prior summaries differed across conditioning definitions: `PZU` contains `{v5_pzu['pzu_true_y_mode_counts']['ACT']}` true `ACT`, `{v5_pzu['pzu_true_y_mode_counts']['ASK']}` true `ASK`, and `{v5_pzu['pzu_true_y_mode_counts']['ABSTAIN']}` true `ABSTAIN` roots. Unconditional `mode_acc`, true-`ACT`-conditioned accuracy, and predicted-`ACT` precision measure genuinely distinct failure modes.",
        "",
        "### 1.1 Three-Way `PZU` Conditioning Table",
        "",
        "| Model | Uncond `cand_leg` | Uncond `mode_acc` | Uncond `act_vs_ask` | True-ACT `mode` | True-ACT `in_opt` | True-ASK `mode` | True-ASK `in_opt` | True-ABS `mode` | Pred-ACT `prec (n)` | Pred-ASK `prec (n)` | Contrast `nonPZU mode` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|---:|",
    ]
    for m_name in BANK_MODELS:
        r = v5_pzu["per_model"][m_name]
        u, tm, pm = r["unconditional_pzu"], r["true_mode_conditioned"], r["pred_mode_conditioned"]
        lines.append(
            f"| `{m_name}` | {u['cand_leg_ok']:.4f} | {u['mode_ok']:.4f} | {u['act_vs_ask_acc']:.4f} | "
            f"{fmt(tm['ACT_mode_acc'])} | {fmt(tm['ACT_argmax_in_opt'])} | {fmt(tm['ASK_mode_acc'])} | {fmt(tm['ASK_in_opt'])} | {fmt(tm['ABSTAIN_mode_acc'])} | "
            f"{fmt(pm['pred_ACT_mode_precision'])} ({pm['pred_ACT_n']}) | {fmt(pm['pred_ASK_mode_precision'])} ({pm['pred_ASK_n']}) | "
            f"{r['contrast_non_pzu_partial_mode_acc']:.4f} |"
        )

    lines += [
        "",
        "---",
        "",
        "## 2. `BANK-v4` `Sokoban` Error Anatomy (`n = {n_soko}`, `full = {n_full}`, `partial = {n_partial}`, `y_mode==ACT = {n_act}`)",
    ]
    lines[-1] = f"## 2. `BANK-v4` `Sokoban` Error Anatomy (`n = {v4_soko['n_sokoban']}`, `full = {v4_soko['n_full']}`, `partial = {v4_soko['n_partial']}`, `y_mode==ACT = {v4_soko['n_act_roots']}`)"
    lines += [
        "",
        "### 2.1 Stage-by-Stage Waterfall & Conditional Action Accuracy",
        "",
        "| Model | `cand_leg` | `gr_root` | `full legal` | `full next_st` | `full goal_d` | `full pairw` | `full canon` | `mode_ok` | `ACT in_opt` | `ACT | gr_ok` | `ACT | gd_ok` | `Rank<=2` | `Rank<=3` |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|",
    ]
    for m_name in BANK_MODELS:
        d = v4_soko["models"][m_name]
        w, fu, co, rk = d["waterfall_all_soko"], d["full_only_consequences_and_policy"], d["conditioned_on_upstream_full_act"], d["act_rank_distribution"]
        lines.append(
            f"| `{m_name}` | {w['cand_leg_ok']:.4f} | {w['ground_root_ok']:.4f} | {fu['legal_all_ok']:.4f} | {fu['next_state_all_ok']:.4f} | "
            f"{fu['goal_delta_all_ok']:.4f} | {fu['pairwise_all_ok']:.4f} | {fu['canon_opt_in_opt']:.4f} | {w['mode_ok']:.4f} | "
            f"{w['act_in_opt']:.4f} | {fmt(co['act_in_opt_given_ground_ok'])} | {fmt(co['act_in_opt_given_goal_delta_ok'])} | "
            f"{rk['rank_le_2_pct']:.4f} | {rk['rank_le_3_pct']:.4f} |"
        )

    lines += [
        "",
        "### 2.2 Same-Checkpoint ABI Substitution vs Separately-Trained `_DIAG` (`Sokoban` `act_in_opt`)",
        "",
        "> Notice `BankUnifiedModel` `diag_ground_proj` / `diag_conseq_proj` are never invoked under ordinary `integrated` inputs, whereas `_DIAG` checkpoints trained under `allow_diagnostic=True` unmasked partial-row consequence supervision.",
        "",
        "| Model | `OrdCkpt+Ord (ACT)` | `OrdCkpt+GoldGr (NS)` | `OrdCkpt+GoldCq (ACT)` | `DiagCkpt+Ord (ACT)` | `DiagCkpt+GoldGr (NS)` | `DiagCkpt+GoldCq (ACT)` | `||W_diag|| (ord -> diag)` |",
        "|---|---:|---:|---:|---:|---:|---:|---|",
    ]
    for m_name, a in v4_soko["abi_substitution_vs_diag"].items():
        wn = a["diag_proj_weight_norms"]
        lines.append(
            f"| `{m_name}` | {a['ordinary_ckpt_ordinary_input_act_in_opt']:.4f} | {a['ordinary_ckpt_gold_ground_next_state_full']:.4f} | "
            f"{a['ordinary_ckpt_gold_conseq_act_in_opt']:.4f} | {a['diag_ckpt_ordinary_input_act_in_opt']:.4f} | "
            f"{a['diag_ckpt_gold_ground_next_state_full']:.4f} | {a['diag_ckpt_gold_conseq_act_in_opt']:.4f} | "
            f"`g:{wn['ord_diag_ground']:.2f}->{wn['diag_diag_ground']:.2f}, c:{wn['ord_diag_conseq']:.2f}->{wn['diag_diag_conseq']:.2f}` |"
        )
    lines.append("")
    return "\n".join(lines)


def main():
    with rg.ResourceTelemetry(stage="Expedition_02", task="exp02_comparative_atlas") as tel:
        paired_dir = rg.A01_RUNS / "paired_predictions"
        paired_dir.mkdir(parents=True, exist_ok=True)
        nc_a04_ties = {}

        # --- 1. BANK-v4 DEV ---
        v4_items = v4.load_v4_split("DEV", entry="integrated", allow_diagnostic=False)
        v4_meta = {
            "family_id": np.array([it["family_id"] for it in v4_items]),
            "domain_lane": np.array([it["domain_lane"] for it in v4_items]),
            "is_partial": np.array([bool(it["is_partial"]) for it in v4_items], dtype=bool),
            "y_mode": np.array([int(it["y_mode"]) for it in v4_items], dtype=np.int8),
        }
        v4_vecs: Dict[str, np.ndarray] = {}
        nc_a04_ties["bank_v4"] = {}
        for m_name in BANK_MODELS:
            ck = safe_load_checkpoint(rg.GF_RUNS / f"runs/bank_benchmarks/v4_{m_name}/full/best.pt")
            m = hl.BankUnifiedModel(backbone=m_name, d=96, d_e=32).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            res = predict_bank_with_root_vectors(m, v4_items, allow_diagnostic=False, batch_size=48)
            nc_a04_ties["bank_v4"][m_name] = int(res["tie_invalid"].sum())
            for k, arr in res.items():
                v4_vecs[f"{m_name}__{k}"] = arr
            del m
            print(f"[Exp02 V4] {m_name:22s} mode={res['mode_ok'].mean():.4f} act_opt={res['act_in_opt'][v4_meta['y_mode']==babi.M_ACT].mean():.4f} ties={nc_a04_ties['bank_v4'][m_name]}", flush=True)
        _save_paired_npz(paired_dir / "bank_v4_paired.npz", v4_meta, v4_vecs)

        v4_masks = {
            "mode_ok": ("mode_ok", np.ones(len(v4_items), dtype=bool)),
            "act_in_opt": ("act_in_opt", v4_meta["y_mode"] == babi.M_ACT),
            "ground_root_ok": ("ground_root_ok", np.ones(len(v4_items), dtype=bool)),
            "conseq_ns_ok": ("conseq_ns_ok", ~v4_meta["is_partial"]),
        }
        comp_v4 = compute_complementarity_suite(BANK_MODELS, v4_vecs, v4_meta, v4_masks)
        comp_v4_domain = {}
        for lane in sorted(set(v4_meta["domain_lane"].tolist())):
            lm = (v4_meta["domain_lane"] == lane) & (v4_meta["y_mode"] == babi.M_ACT)
            comp_v4_domain[lane] = compute_complementarity_suite(BANK_MODELS, v4_vecs, v4_meta, {"act_in_opt": ("act_in_opt", lm)})["act_in_opt"]
        v4_soko = analyze_v4_sokoban(v4_items, v4_vecs, v4_meta)
        del v4_items, v4_vecs
        gc.collect()

        # --- 2. BANK-v5 DEV ---
        v5_items = v5.load_v5_split("DEV", entry="integrated", allow_diagnostic=False)
        v5_meta = {
            "family_id": np.array([it["family_id"] for it in v5_items]),
            "domain_lane": np.array([it["domain_lane"] for it in v5_items]),
            "is_partial": np.array([bool(it["is_partial"]) for it in v5_items], dtype=bool),
            "is_pzu": np.array([bool(it["is_partial_zero_unresolved"]) for it in v5_items], dtype=bool),
            "y_mode": np.array([int(it["y_mode"]) for it in v5_items], dtype=np.int8),
        }
        v5_vecs: Dict[str, np.ndarray] = {}
        nc_a04_ties["bank_v5"] = {}
        for m_name in BANK_MODELS:
            ck = safe_load_checkpoint(rg.GF_RUNS / f"runs/bank_benchmarks/v5_{m_name}/full/best.pt")
            m = hl.BankUnifiedModel(backbone=m_name, d=96, d_e=32).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            res = predict_bank_with_root_vectors(m, v5_items, allow_diagnostic=False, batch_size=48)
            nc_a04_ties["bank_v5"][m_name] = int(res["tie_invalid"].sum())
            for k, arr in res.items():
                v5_vecs[f"{m_name}__{k}"] = arr
            del m
            print(f"[Exp02 V5] {m_name:22s} mode={res['mode_ok'].mean():.4f} act_opt={res['act_in_opt'][v5_meta['y_mode']==babi.M_ACT].mean():.4f} ties={nc_a04_ties['bank_v5'][m_name]}", flush=True)
        _save_paired_npz(paired_dir / "bank_v5_paired.npz", v5_meta, v5_vecs)

        v5_masks = {
            "mode_ok": ("mode_ok", np.ones(len(v5_items), dtype=bool)),
            "act_in_opt": ("act_in_opt", v5_meta["y_mode"] == babi.M_ACT),
            "ground_root_ok": ("ground_root_ok", np.ones(len(v5_items), dtype=bool)),
            "conseq_ns_ok": ("conseq_ns_ok", ~v5_meta["is_partial"]),
        }
        comp_v5 = compute_complementarity_suite(BANK_MODELS, v5_vecs, v5_meta, v5_masks)
        comp_v5_domain = {}
        for lane in sorted(set(v5_meta["domain_lane"].tolist())):
            lm = (v5_meta["domain_lane"] == lane) & (v5_meta["y_mode"] == babi.M_ACT)
            comp_v5_domain[lane] = compute_complementarity_suite(BANK_MODELS, v5_vecs, v5_meta, {"act_in_opt": ("act_in_opt", lm)})["act_in_opt"]
        v5_pzu = analyze_v5_pzu(v5_items, v5_vecs, v5_meta)
        del v5_items, v5_vecs
        gc.collect()

        # --- 3. GF Curriculum DEV_IN ---
        dev_in = curr.load_split("DEV_IN")
        gf_meta = {
            "family_id": np.array([it["family"] for it in dev_in]),
            "module": np.array([it["module"] for it in dev_in]),
        }
        gf_vecs: Dict[str, np.ndarray] = {}
        gf_names = [n for n, _ in GF_MODELS]
        nc_a04_ties["gf_dev_in"] = {}
        for m_name, ck_p in GF_MODELS:
            ck = safe_load_checkpoint(ck_p)
            m = _build_gf_model(m_name).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            res = predict_gf_with_root_vectors(m, dev_in, batch_size=32)
            nc_a04_ties["gf_dev_in"][m_name] = int(res["tie_invalid"].sum())
            for k, arr in res.items():
                gf_vecs[f"{m_name}__{k}"] = arr
            del m
            print(f"[Exp02 GF] {m_name:22s} root_all={res['root_all_ok'].mean():.4f} ties={nc_a04_ties['gf_dev_in'][m_name]}", flush=True)
        _save_paired_npz(paired_dir / "gf_dev_in_paired.npz", gf_meta, gf_vecs)

        gf_masks = {
            "root_all_ok": ("root_all_ok", np.ones(len(dev_in), dtype=bool)),
            "fq_all_ok": ("fq_all_ok", np.ones(len(dev_in), dtype=bool)),
            "root_cl_ok": ("root_cl_ok", np.ones(len(dev_in), dtype=bool)),
        }
        comp_gf = compute_complementarity_suite(gf_names, gf_vecs, gf_meta, gf_masks)
        del dev_in, gf_vecs
        gc.collect()

        gen_utc = dt.datetime.now(dt.timezone.utc).isoformat()
        summary = {
            "schema": "claudia_gf_a01.comparative_atlas.v1",
            "generated_utc": gen_utc,
            "nc_a04_tie_counts": nc_a04_ties,
            "complementarity": {
                "bank_v4": comp_v4,
                "bank_v5": comp_v5,
                "gf_dev_in": comp_gf,
            },
            "bank_v4_by_domain": comp_v4_domain,
            "bank_v5_by_domain": comp_v5_domain,
            "v5_pzu": v5_pzu,
            "v4_sokoban": v4_soko,
        }
        (rg.A01_ROOT / "COMPARATIVE-ATLAS-DATA.json").write_text(json.dumps(summary, indent=2), encoding="utf-8")
        (rg.A01_ROOT / "FUNCTIONAL-COMPLEMENTARITY-ATLAS.md").write_text(write_complementarity_md(summary), encoding="utf-8")
        (rg.A01_ROOT / "DOWNSTREAM-FAILURE-LOCALIZATION.md").write_text(write_localization_md(v5_pzu, v4_soko, gen_utc), encoding="utf-8")

        rg.append_jsonl(
            rg.A01_ROOT / "EXPOSURE-LEDGER.jsonl",
            {
                "timestamp_utc": gen_utc,
                "stage": "Expedition_02",
                "task": "comparative_atlas_and_error_anatomy",
                "splits_accessed": [
                    "BANK-v4:DEV (ordinary + soko DIAG ABI entries)",
                    "BANK-v5:DEV (ordinary)",
                    "gf_curriculum:DEV_IN",
                ],
                "paired_cache": str(paired_dir),
                "mode": "READ_ONLY_INFERENCE",
            },
        )
        rg.append_jsonl(
            rg.A01_ROOT / "DEVELOPMENT-ITERATIONS.jsonl",
            {
                "iteration": 2,
                "stage": "Expedition_02",
                "event": "comparative_atlas_complete",
                "timestamp_utc": gen_utc,
                "details": "Cached paired predictions (BANK-v4 3584, BANK-v5 10240, GF DEV_IN 1024), computed Jaccard/Yule-Q complementarity + family bootstrap, reconciled V5 PZU (512 roots), and analyzed V4 Sokoban error anatomy + ABI substitution.",
            },
        )


if __name__ == "__main__":
    main()
