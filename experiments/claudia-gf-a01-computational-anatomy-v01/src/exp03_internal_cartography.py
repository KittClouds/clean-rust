r"""Expedition 03: Semantic Accessibility, Causal Seam Interventions, & Collective Functional Geometry.

Studies four primary GF lineages cleanly on CPU (2 threads):
  - E1_TPToRGCN (hierarchical TP -> R-GCN)
  - E4_CoupledRecurrent (bidirectional coupled loop)
  - RGCNv3 (pure R-GCN lineage)
  - TPv3 (pure TP lineage)

Parts:
  A. Semantic Accessibility (TRAIN_fit -> TRAIN_val -> held-out DEV_IN):
     Lightweight Linear & 1-hidden-layer MLP probes + raw-input baseline + shuffled-label control.
  B. Causal Seam Interventions on B4_REVISION DEV_IN counterfactual pairs:
     6 isolated arms (original, native_seam_swap, sham_identity, off_target_swap,
     norm_matched_random, gf_oracle_reference) across E1 pre-R-GCN TP seam, E1 converged (h,E) seam,
     and E4 TP-readout vs R-GCN-readout seams.
  C. Collective Functional Geometry (§9.4 Protected Nullspace Projection):
     r_j = (I - J_P^+ J_P) g_j on E1 tp_node/edge and converged (h, E) seams + finite-step nonlinear verification.

Outputs:
  - D:\codex-runs\claudia-gf-a01-computational-anatomy-v01\probes\probes_results.json & probe_weights.pt
  - D:\codex-runs\claudia-gf-a01-computational-anatomy-v01\interventions\interventions_results.json
  - SEMANTIC-ACCESSIBILITY-ATLAS.md
  - CAUSAL-COMPUTATIONAL-SEAM-ATLAS.md
"""
from __future__ import annotations

import copy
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
import torch.nn as nn  # noqa: E402
import torch.nn.functional as F  # noqa: E402

GF_SRC = rg.GF_ROOT / "src"
if str(GF_SRC) not in sys.path:
    sys.path.insert(0, str(GF_SRC))

from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from curriculum import gf_oracle as oracle  # noqa: E402
from models import rgcn_lineage as rl  # noqa: E402
from models import tp_lineage as tl  # noqa: E402
import train_utils as tu  # noqa: E402

from exp00_lab_setup import safe_load_checkpoint, _build_gf_model  # noqa: E402


B1_CELL_POL = {
    "COMPLETE_PRESENT": 0,
    "INCOMPLETE_PRESENT": 0,
    "COMPLETE_NEGATED": 1,
    "INCOMPLETE_NEGATED": 1,
    "COMPLETE_ABSENT": 2,
    "INCOMPLETE_ABSENT": 2,
    "COMPLETE_CONFLICTING": 3,
    "INCOMPLETE_CONFLICTING": 3,
}


def build_raw_query_features(items: List[dict]) -> np.ndarray:
    """Public raw-token 1-hop summary baseline for each query across all items [N_q, 18]."""
    feats = []
    for it in items:
        tok = it["tok"]
        q = it["q"]
        n_tok = len(tok)
        pol_perm_true = float(((tok[:, 0] == abi.KIND_INDEX["POLICY"]) & (tok[:, 8] > 0.5)).sum()) if n_tok else 0.0
        n_facts = float((tok[:, 0] == abi.KIND_INDEX["FACT"]).sum()) if n_tok else 0.0
        n_slots = float((tok[:, 0] == abi.KIND_INDEX["SLOT"]).sum()) if n_tok else 0.0
        n_gates = float((tok[:, 0] == abi.KIND_INDEX["GATE"]).sum()) if n_tok else 0.0

        # Pre-index facts & slots by endpoints for exact raw query matching
        fact_pos = tok[tok[:, 0] == abi.KIND_INDEX["FACT"]] if n_tok else np.zeros((0, 9))
        slot_pos = tok[tok[:, 0] == abi.KIND_INDEX["SLOT"]] if n_tok else np.zeros((0, 9))

        for qi in range(len(q)):
            pred_id = int(q[qi, 0])
            aux_id = int(q[qi, 1])
            u, v = int(q[qi, 2]), int(q[qi, 3])
            vec = np.zeros(18, dtype=np.float32)
            if 0 <= pred_id < 9:
                vec[pred_id] = 1.0
            # Direct predicate + endpoint matches in raw facts
            if len(fact_pos):
                m_f = (fact_pos[:, 1] == pred_id) & (fact_pos[:, 4] == u) & (fact_pos[:, 5] == v)
                if pred_id == 0:
                    m_f = m_f & (fact_pos[:, 2] == aux_id)
                n_pos = float((m_f & (fact_pos[:, 3] == abi.POL_POS)).sum())
                n_neg = float((m_f & (fact_pos[:, 3] == abi.POL_NEG)).sum())
                vec[9] = n_pos
                vec[10] = n_neg
                vec[11] = float(n_pos > 0 and n_neg > 0)
            if len(slot_pos):
                # Either exact pair or entity-involved slot match
                m_s = (slot_pos[:, 4] == u) & ((slot_pos[:, 5] == v) | (slot_pos[:, 5] < 0))
                vec[12] = float(m_s.sum())
            vec[13] = float(v >= 0)
            vec[14] = n_facts / 32.0
            vec[15] = n_slots / 32.0
            vec[16] = n_gates / 16.0
            vec[17] = pol_perm_true / 12.0
            feats.append(vec)
    return np.stack(feats, axis=0)


def extract_query_seams(items: List[dict], models_map: dict, batch_size: int = 32) -> dict:
    """Extract aligned per-query latent seams across E1, E4, RGCNv3, TPv3."""
    gen_seed = tu.EVAL_SEED
    out_vecs: Dict[str, List[np.ndarray]] = defaultdict(list)

    # Metadata targets aligned per query
    y_status, y_mod, y_b1_comp, y_b1_pol, y_b3_depth = [], [], [], [], []
    mod_to_id = {m: i for i, m in enumerate(abi.MODULES)}

    for it in items:
        mod_id = mod_to_id.get(it["module"], -1)
        for qi, qm in enumerate(it["q_meta"]):
            y_status.append(int(it["y_q"][qi]))
            y_mod.append(mod_id)
            b1c = qm.get("b1_cell", "NONE")
            if it["module"] == "B1_COMPLETENESS" and b1c in B1_CELL_POL:
                y_b1_comp.append(0 if b1c.startswith("COMPLETE_") else 1)
                y_b1_pol.append(B1_CELL_POL[b1c])
            else:
                y_b1_comp.append(-1)
                y_b1_pol.append(-1)
            if it["module"] == "B3_DEPTH":
                d = int(qm.get("required_depth", 1))
                y_b3_depth.append(d - 1 if 1 <= d <= 3 else -1)
            else:
                y_b3_depth.append(-1)

    with torch.no_grad():
        for m_key in ("e1", "e4", "rgcn_v3", "tp_v3"):
            m = models_map[m_key].eval()
            gen = torch.Generator().manual_seed(gen_seed)
            for s in range(0, len(items), batch_size):
                sub = items[s : s + batch_size]
                b = abi.collate(sub, device="cpu", include_targets=False)
                ids = abi.make_ids(b, gen, device="cpu")
                B, Q = b["q"].shape[0], b["q"].shape[1]
                bi = torch.arange(B)[:, None]
                u = b["q"][..., 2].clamp_min(0)
                v_raw = b["q"][..., 3]
                v = torch.where(v_raw >= 0, v_raw, u)

                if m_key == "e1":
                    w = m.tp_core.prepare_world(b, ids)
                    T_r, T_c, M1_u = m.tp_core.compose_rounds(w, m.tp_rounds)
                    g = rl.build_epistemic_graph(b)
                    tp_node, tp_edge = m._unbind_tp_onto_graph(w, T_r, T_c, M1_u, g)
                    N = g["n_cur"]
                    tp_node_pad = torch.cat([tp_node, tp_node.new_zeros(B, rl.G_MAX, 67)], dim=1)
                    base = torch.cat([m.ent_bias[None].expand(B, N, -1), m.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
                    h0 = (base + m.node_in(torch.cat([g["nf"], tp_node_pad], dim=-1))) * g["node_mask"][..., None]
                    E0 = m.edge_in(torch.cat([g["e_ep"], tp_edge], dim=-1)) * g["pair_mask"][..., None]
                    h, E = h0, E0
                    for step_idx in range(m.eval_rounds):
                        h, E = m.layer(h, E, g, h0=h0, step_idx=step_idx)
                    E_gate = torch.einsum(
                        "bgs,bgd,bge->bsde",
                        g["rel"][:, N:, :N, rl.CH_EP["GS"]],
                        g["rel"][:, N:, :N, rl.CH_EP["GD"]],
                        m.e_gate_out(h[:, N:]),
                    )
                    qrep = m.q_readout(b, h, E, E_gate, g)

                    tp_pair = torch.cat([tp_node[bi, u], tp_node[bi, v], tp_edge[bi, u, v]], dim=-1)
                    h0_pair = torch.cat([h0[bi, u], h0[bi, v], E0[bi, u, v]], dim=-1)
                    hR_pair = torch.cat([h[bi, u], h[bi, v], E[bi, u, v]], dim=-1)
                    for r, it in enumerate(sub):
                        ql = len(it["q"])
                        out_vecs["e1_tp_pair"].append(tp_pair[r, :ql].numpy())
                        out_vecs["e1_rgcn_h0"].append(h0_pair[r, :ql].numpy())
                        out_vecs["e1_rgcn_hR"].append(hR_pair[r, :ql].numpy())
                        out_vecs["e1_q_readout"].append(qrep[r, :ql].numpy())

                elif m_key == "e4":
                    ws = m.encode_world(b, ids, rounds=m.eval_rounds)
                    w = ws["w"]
                    q = b["q"]
                    D = w["U"].shape[-1]
                    qx = torch.gather(w["U"], 1, u[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
                    qy = torch.gather(w["U"], 1, v_raw.clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
                    qf = m.tp_core.read_v2(qx[:, :, None], qy[:, :, None], w, ws["T_reach"], ws["T_cont"], ws["M1_up"])[:, :, 0]
                    q_tp = m.tp_qmlp(torch.cat([qf, m.tp_emb.qpred(q[..., 0].clamp_min(0)), m.tp_emb.qaux(q[..., 1].clamp_min(0))], dim=-1))
                    q_rg = m.rgcn_q_proj(m.rgcn_q_readout(b, ws["h"], ws["E"], ws["E_gate"], ws["g"]))
                    g_q = torch.sigmoid(m.q_gate(torch.cat([q_tp, q_rg, q_tp * q_rg], dim=-1)))
                    q_fused = m.q_norm(g_q * q_tp + (1.0 - g_q) * q_rg) * b["q_mask"][..., None]
                    for r, it in enumerate(sub):
                        ql = len(it["q"])
                        out_vecs["e4_tp_qf"].append(qf[r, :ql].numpy())
                        out_vecs["e4_q_tp"].append(q_tp[r, :ql].numpy())
                        out_vecs["e4_q_rg"].append(q_rg[r, :ql].numpy())
                        out_vecs["e4_q_fused"].append(q_fused[r, :ql].numpy())

                elif m_key == "rgcn_v3":
                    g = rl.build_epistemic_graph(b)
                    h0, E0 = m.init_state(g)
                    h, E = h0, E0
                    for step_idx in range(m.eval_rounds):
                        h, E = m.layer(h, E, g, h0=h0, step_idx=step_idx)
                    E_gate = m.gate_edge_tensor(h, g)
                    qrep = m.q_readout(b, h, E, E_gate, g)
                    h0_p = torch.cat([h0[bi, u], h0[bi, v], E0[bi, u, v]], dim=-1)
                    hR_p = torch.cat([h[bi, u], h[bi, v], E[bi, u, v]], dim=-1)
                    for r, it in enumerate(sub):
                        ql = len(it["q"])
                        out_vecs["rgcn3_h0"].append(h0_p[r, :ql].numpy())
                        out_vecs["rgcn3_hR"].append(hR_p[r, :ql].numpy())
                        out_vecs["rgcn3_q_readout"].append(qrep[r, :ql].numpy())

                elif m_key == "tp_v3":
                    w = m._prepare_world(b, ids)
                    T_r, T_c, M1_u = m._compose_rounds(w, m.eval_rounds)
                    q = b["q"]
                    U = w["U"]
                    D = U.shape[-1]
                    qx = torch.gather(U, 1, q[..., 2].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 2] >= 0)[..., None]
                    qy = torch.gather(U, 1, q[..., 3].clamp_min(0)[..., None].expand(-1, -1, D)) * (q[..., 3] >= 0)[..., None]
                    qf = m._read_v3(qx[:, :, None], qy[:, :, None], w, T_r, T_c, M1_u)[:, :, 0]
                    q_pred_e = m.emb.qpred(q[..., 0].clamp_min(0))
                    q_aux_e = m.emb.qaux(q[..., 1].clamp_min(0))
                    q_ctx = q_pred_e + q_aux_e
                    qf_gated = qf * torch.sigmoid(m.q_feat_gate(q_ctx))
                    qh = F.gelu(m.q_in(torch.cat([qf_gated, q_pred_e, q_aux_e], dim=-1)))
                    q_g, q_b = m.q_film(q_ctx).chunk(2, dim=-1)
                    qh = F.gelu(m.q_mid(qh * (1.0 + q_g) + q_b))
                    qrep = m.norm_q(m.q_out(qh) * b["q_mask"][..., None])
                    for r, it in enumerate(sub):
                        ql = len(it["q"])
                        out_vecs["tp3_qf"].append(qf[r, :ql].numpy())
                        out_vecs["tp3_q_readout"].append(qrep[r, :ql].numpy())

    seams = {k: np.concatenate(v, axis=0) for k, v in out_vecs.items()}
    seams["raw_q"] = build_raw_query_features(items)
    targets = {
        "status_all": np.array(y_status, dtype=np.int64),
        "b1_completeness": np.array(y_b1_comp, dtype=np.int64),
        "b1_polarity": np.array(y_b1_pol, dtype=np.int64),
        "b3_depth": np.array(y_b3_depth, dtype=np.int64),
    }
    return {"seams": seams, "targets": targets}


def fit_and_eval_probe(
    X_fit: np.ndarray,
    y_fit: np.ndarray,
    X_val: np.ndarray,
    y_val: np.ndarray,
    X_dev: np.ndarray,
    y_dev: np.ndarray,
    n_classes: int,
    *,
    kind: str = "linear",
    seed: int = 0,
    steps: int = 250,
    shuffle_labels: bool = False,
) -> dict:
    """Train a lightweight linear or 1-hidden-layer MLP probe strictly on TRAIN_fit, early-stop on TRAIN_val, eval on DEV_IN."""
    torch.manual_seed(seed)
    rng = np.random.default_rng(seed + 101)
    y_tr = y_fit.copy()
    if shuffle_labels:
        rng.shuffle(y_tr)

    # Standardize using TRAIN_fit stats only
    mu = X_fit.mean(axis=0, keepdims=True)
    sd = X_fit.std(axis=0, keepdims=True)
    sd = np.where(sd < 1e-5, 1.0, sd)

    xf = torch.from_numpy((X_fit - mu) / sd).float()
    xv = torch.from_numpy((X_val - mu) / sd).float()
    xd = torch.from_numpy((X_dev - mu) / sd).float()
    yf = torch.from_numpy(y_tr).long()
    yv = torch.from_numpy(y_val).long()
    yd = torch.from_numpy(y_dev).long()

    in_d = xf.shape[1]
    if kind == "linear":
        probe = nn.Linear(in_d, n_classes)
    else:
        probe = nn.Sequential(nn.Linear(in_d, 64), nn.GELU(), nn.Linear(64, n_classes))

    opt = torch.optim.AdamW(probe.parameters(), lr=1e-2 if kind == "linear" else 5e-3, weight_decay=1e-3)
    best_val = -1.0
    best_sd = None
    N = len(xf)
    bs = min(512, N)

    for st in range(steps):
        probe.train()
        if N > bs:
            perm = torch.randperm(N)[:bs]
            xb, yb = xf[perm], yf[perm]
        else:
            xb, yb = xf, yf
        opt.zero_grad()
        loss = F.cross_entropy(probe(xb), yb)
        loss.backward()
        opt.step()
        if (st + 1) % 25 == 0 or st == steps - 1:
            probe.eval()
            with torch.no_grad():
                vacc = float((probe(xv).argmax(-1) == yv).float().mean().item())
            if vacc >= best_val:
                best_val = vacc
                best_sd = {k: v.detach().clone() for k, v in probe.state_dict().items()}

    if best_sd is not None:
        probe.load_state_dict(best_sd)
    probe.eval()
    with torch.no_grad():
        dev_acc = float((probe(xd).argmax(-1) == yd).float().mean().item())
        val_acc = float((probe(xv).argmax(-1) == yv).float().mean().item())
        fit_acc = float((probe(xf).argmax(-1) == yf).float().mean().item())

    return {
        "fit_acc": round(fit_acc, 4),
        "val_acc": round(val_acc, 4),
        "dev_acc": round(dev_acc, 4),
        "state_dict": best_sd,
    }


def run_part_a_accessibility(models_map: dict) -> dict:
    train_all = curr.load_split("TRAIN")
    fit_all, val_all = tu.split_train_families(train_all, val_frac=0.1)
    fit_sub = tu.select_subset(fit_all, n_roots=2048)
    val_sub = tu.select_subset(val_all, n_roots=512)
    dev_in = curr.load_split("DEV_IN")

    ex_fit = extract_query_seams(fit_sub, models_map)
    ex_val = extract_query_seams(val_sub, models_map)
    ex_dev = extract_query_seams(dev_in, models_map)

    seam_keys = [
        "raw_q",
        "e1_tp_pair", "e1_rgcn_h0", "e1_rgcn_hR", "e1_q_readout",
        "e4_tp_qf", "e4_q_tp", "e4_q_rg", "e4_q_fused",
        "rgcn3_h0", "rgcn3_hR", "rgcn3_q_readout",
        "tp3_qf", "tp3_q_readout",
    ]
    tasks = [
        ("status_all", 3),
        ("b1_completeness", 2),
        ("b1_polarity", 4),
        ("b3_depth", 3),
    ]

    results = {
        "splits_info": {
            "train_fit_roots": len(fit_sub),
            "train_val_roots": len(val_sub),
            "dev_in_roots": len(dev_in),
            "family_disjoint_verified": len({i["family"] for i in fit_sub} & {i["family"] for i in val_sub}) == 0,
        },
        "tasks": {},
    }
    saved_weights = {}

    for t_name, n_cls in tasks:
        mf = ex_fit["targets"][t_name] >= 0
        mv = ex_val["targets"][t_name] >= 0
        md = ex_dev["targets"][t_name] >= 0
        yf = ex_fit["targets"][t_name][mf]
        yv = ex_val["targets"][t_name][mv]
        yd = ex_dev["targets"][t_name][md]
        # Majority baseline on DEV
        counts = np.bincount(yd, minlength=n_cls)
        maj_acc = float(counts.max() / counts.sum())

        t_res = {"n_fit": int(mf.sum()), "n_val": int(mv.sum()), "n_dev": int(md.sum()), "majority_dev_acc": round(maj_acc, 4), "seams": {}}
        for sk in seam_keys:
            Xf, Xv, Xd = ex_fit["seams"][sk][mf], ex_val["seams"][sk][mv], ex_dev["seams"][sk][md]
            r_lin = fit_and_eval_probe(Xf, yf, Xv, yv, Xd, yd, n_cls, kind="linear", seed=11)
            r_mlp = fit_and_eval_probe(Xf, yf, Xv, yv, Xd, yd, n_cls, kind="mlp", seed=22)
            r_shuf = fit_and_eval_probe(Xf, yf, Xv, yv, Xd, yd, n_cls, kind="linear", seed=33, shuffle_labels=True)
            t_res["seams"][sk] = {
                "dim": int(Xf.shape[1]),
                "linear_dev": r_lin["dev_acc"],
                "mlp_dev": r_mlp["dev_acc"],
                "shuffled_ctrl_dev": r_shuf["dev_acc"],
                "linear_val": r_lin["val_acc"],
            }
            saved_weights[f"{t_name}__{sk}__lin"] = r_lin["state_dict"]
            print(f"[Exp03 Probe] {t_name:16s} | {sk:16s} lin={r_lin['dev_acc']:.4f} mlp={r_mlp['dev_acc']:.4f} shuf={r_shuf['dev_acc']:.4f}", flush=True)
        results["tasks"][t_name] = t_res

    probe_dir = rg.A01_RUNS / "probes"
    probe_dir.mkdir(parents=True, exist_ok=True)
    (probe_dir / "probes_results.json").write_text(json.dumps(results, indent=2), encoding="utf-8")
    torch.save(saved_weights, probe_dir / "probe_weights.pt")
    return results


def _get_b4_counterfactual_pairs(dev_in: List[dict]) -> List[dict]:
    """Extract matched B4_REVISION counterfactual pairs with changed query indices and protected unrelated indices."""
    fams = defaultdict(list)
    for it in dev_in:
        if it["module"] == "B4_REVISION":
            fams[it["family"]].append(it)

    pairs = []
    for fam, pair in sorted(fams.items()):
        if len(pair) != 2:
            continue
        it0, it1 = pair[0], pair[1]
        if it0["n_ent"] != it1["n_ent"]:
            continue
        qi0 = {qid: i for i, qid in enumerate(it0["query_ids"])}
        qi1 = {qid: i for i, qid in enumerate(it1["query_ids"])}
        q_ch, q_un = [], []
        for qid in it0["query_ids"]:
            if qid not in qi1:
                continue
            i0, i1 = qi0[qid], qi1[qid]
            if int(it0["y_q"][i0]) != int(it1["y_q"][i1]):
                q_ch.append((i0, i1))
            else:
                q_un.append((i0, i1))
        ci0 = {cid: i for i, cid in enumerate(it0["cand_ids"])}
        ci1 = {cid: i for i, cid in enumerate(it1["cand_ids"])}
        c_un = []
        for cid in it0["cand_ids"]:
            if cid not in ci1:
                continue
            j0, j1 = ci0[cid], ci1[cid]
            yc0, yc1 = it0["y_clause"][j0], it1["y_clause"][j1]
            v = yc0 >= 0
            if ((yc0 == yc1) | ~v).all() and int(it0["y_perm"][j0]) == int(it1["y_perm"][j1]):
                c_un.append((j0, j1))
        if q_ch and q_un and c_un:
            pairs.append({
                "family": fam,
                "edit_cat": it0["root_meta"].get("b4_edit_category", "UNKNOWN"),
                "it0": it0,
                "it1": it1,
                "q_ch": q_ch,
                "q_un": q_un,
                "c_un": c_un,
            })
    return pairs


def _eval_e1_from_tp_seam(m, b, g, tp_node, tp_edge) -> dict:
    """Stateless pure downstream execution of E1 from (tp_node, tp_edge) through R-GCN -> readouts -> heads."""
    B, N = g["nf"].shape[0], g["n_cur"]
    tp_node_pad = torch.cat([tp_node, tp_node.new_zeros(B, rl.G_MAX, 67)], dim=1)
    base = torch.cat([m.ent_bias[None].expand(B, N, -1), m.gate_bias[None].expand(B, rl.G_MAX, -1)], dim=1)
    h0 = (base + m.node_in(torch.cat([g["nf"], tp_node_pad], dim=-1))) * g["node_mask"][..., None]
    E = m.edge_in(torch.cat([g["e_ep"], tp_edge], dim=-1)) * g["pair_mask"][..., None]
    h = h0
    for step_idx in range(m.eval_rounds):
        h, E = m.layer(h, E, g, h0=h0, step_idx=step_idx)
    return _eval_e1_from_hE(m, b, g, h, E)


def _eval_e1_from_hE(m, b, g, h, E) -> dict:
    N = g["n_cur"]
    E_gate = torch.einsum(
        "bgs,bgd,bge->bsde",
        g["rel"][:, N:, :N, rl.CH_EP["GS"]],
        g["rel"][:, N:, :N, rl.CH_EP["GD"]],
        m.e_gate_out(h[:, N:]),
    )
    cand = m.c_readout(b, h, E, E_gate, g)
    qrep = m.q_readout(b, h, E, E_gate, g)
    return m.heads(cand, qrep)


@torch.no_grad()
def run_part_b_interventions(models_map: dict, dev_in: List[dict]) -> dict:
    """Test causal controllability & protected preservation across 6 isolated arms per seam."""
    pairs = _get_b4_counterfactual_pairs(dev_in)
    # Use fact/gate/slot edits where query status actually changes cleanly
    gen = torch.Generator().manual_seed(tu.EVAL_SEED)
    m_e1 = models_map["e1"].eval()
    m_e4 = models_map["e4"].eval()

    arms_stats = defaultdict(lambda: defaultdict(lambda: [0, 0]))
    drift_stats = defaultdict(list)

    def _score_arm(locus: str, arm: str, out: dict, rec: dict, base_out: dict):
        q_ch_idx = [i0 for i0, _ in rec["q_ch"]]
        q_ch_y0 = [int(rec["it0"]["y_q"][i0]) for i0, _ in rec["q_ch"]]
        q_ch_y1 = [int(rec["it1"]["y_q"][i1]) for _, i1 in rec["q_ch"]]
        q_un_idx = [i0 for i0, _ in rec["q_un"]]
        q_un_y0 = [int(rec["it0"]["y_q"][i0]) for i0, _ in rec["q_un"]]
        c_un_idx = [j0 for j0, _ in rec["c_un"]]

        fq_p = out["fq"][0].argmax(-1).numpy()
        base_fq_p = base_out["fq"][0].argmax(-1).numpy()
        cl_p = out["clause"][0].argmax(-1).numpy()
        base_cl_p = base_out["clause"][0].argmax(-1).numpy()

        for k, y0, y1 in zip(q_ch_idx, q_ch_y0, q_ch_y1):
            arms_stats[locus][f"{arm}__tgt_match_y1"][0] += int(fq_p[k] == y1)
            arms_stats[locus][f"{arm}__tgt_match_y1"][1] += 1
            arms_stats[locus][f"{arm}__tgt_match_y0"][0] += int(fq_p[k] == y0)
            arms_stats[locus][f"{arm}__tgt_match_y0"][1] += 1
            arms_stats[locus][f"{arm}__tgt_flipped_from_base"][0] += int(fq_p[k] != base_fq_p[k])
            arms_stats[locus][f"{arm}__tgt_flipped_from_base"][1] += 1
        for k, yu in zip(q_un_idx, q_un_y0):
            arms_stats[locus][f"{arm}__prot_q_acc"][0] += int(fq_p[k] == yu)
            arms_stats[locus][f"{arm}__prot_q_acc"][1] += 1
            arms_stats[locus][f"{arm}__prot_q_same_base"][0] += int(fq_p[k] == base_fq_p[k])
            arms_stats[locus][f"{arm}__prot_q_same_base"][1] += 1
        for cj in c_un_idx:
            yc = rec["it0"]["y_clause"][cj]
            v = yc >= 0
            ok = bool(((cl_p[cj] == yc) | ~v).all())
            same = bool(((cl_p[cj] == base_cl_p[cj]) | ~v).all())
            arms_stats[locus][f"{arm}__prot_c_acc"][0] += int(ok)
            arms_stats[locus][f"{arm}__prot_c_acc"][1] += 1
            arms_stats[locus][f"{arm}__prot_c_same_base"][0] += int(same)
            arms_stats[locus][f"{arm}__prot_c_same_base"][1] += 1
        max_prot_drift = float((out["fq"][0, q_un_idx] - base_out["fq"][0, q_un_idx]).abs().max().item())
        drift_stats[f"{locus}__{arm}"].append(max_prot_drift)

    rng_np = np.random.default_rng(777)
    for idx_p, rec in enumerate(pairs):
        it0, it1 = rec["it0"], rec["it1"]
        b0 = abi.collate([it0], device="cpu", include_targets=False)
        b1 = abi.collate([it1], device="cpu", include_targets=False)
        # Paired identical ephemeral ID basis so entity k in it0 & it1 share identical random frame
        ids = abi.make_ids(b0, gen, device="cpu")

        # Identify unique endpoint entities (u, v) of target queries
        tgt_ents = set()
        tgt_pairs = set()
        for i0, _ in rec["q_ch"]:
            u = max(0, int(it0["q"][i0, 2]))
            v_r = int(it0["q"][i0, 3])
            v = v_r if v_r >= 0 else u
            tgt_ents.update([u, v])
            tgt_pairs.add((u, v))
            tgt_pairs.add((v, u))
        n_cur = int(it0["n_ent"])
        other_ents = [e for e in range(n_cur) if e not in tgt_ents]

        # ---- E1 execution & seams ----
        w0 = m_e1.tp_core.prepare_world(b0, ids)
        T_r0, T_c0, M1_u0 = m_e1.tp_core.compose_rounds(w0, m_e1.tp_rounds)
        g0 = rl.build_epistemic_graph(b0)
        tp_node0, tp_edge0 = m_e1._unbind_tp_onto_graph(w0, T_r0, T_c0, M1_u0, g0)

        w1 = m_e1.tp_core.prepare_world(b1, ids)
        T_r1, T_c1, M1_u1 = m_e1.tp_core.compose_rounds(w1, m_e1.tp_rounds)
        g1 = rl.build_epistemic_graph(b1)
        tp_node1, tp_edge1 = m_e1._unbind_tp_onto_graph(w1, T_r1, T_c1, M1_u1, g1)

        out0_e1 = _eval_e1_from_tp_seam(m_e1, b0, g0, tp_node0, tp_edge0)

        # Locus 1: E1 Pre-R-GCN TP pair/node seam
        tp_n_nat, tp_e_nat = tp_node0.clone(), tp_edge0.clone()
        for e in tgt_ents:
            tp_n_nat[0, e] = tp_node1[0, e]
        for u, v in tgt_pairs:
            tp_e_nat[0, u, v] = tp_edge1[0, u, v]
        out_nat = _eval_e1_from_tp_seam(m_e1, b0, g0, tp_n_nat, tp_e_nat)
        out_sham = _eval_e1_from_tp_seam(m_e1, b0, g0, tp_node0.clone(), tp_edge0.clone())

        # Off-target swap
        tp_n_off, tp_e_off = tp_node0.clone(), tp_edge0.clone()
        if len(other_ents) >= 2:
            oa, ob = other_ents[0], other_ents[1]
            for e in tgt_ents:
                tp_n_off[0, e] = tp_node1[0, oa]
            for u, v in tgt_pairs:
                tp_e_off[0, u, v] = tp_edge1[0, oa, ob]
        out_off = _eval_e1_from_tp_seam(m_e1, b0, g0, tp_n_off, tp_e_off)

        # Norm-matched random perturbation on exact same slices
        tp_n_rnd, tp_e_rnd = tp_node0.clone(), tp_edge0.clone()
        delta_n = (tp_n_nat - tp_node0).norm()
        delta_e = (tp_e_nat - tp_edge0).norm()
        rn = torch.randn_like(tp_n_rnd)
        re = torch.randn_like(tp_e_rnd)
        mask_n = torch.zeros_like(tp_n_rnd)
        mask_e = torch.zeros_like(tp_e_rnd)
        for e in tgt_ents:
            mask_n[0, e] = 1.0
        for u, v in tgt_pairs:
            mask_e[0, u, v] = 1.0
        rn = rn * mask_n
        re = re * mask_e
        if rn.norm() > 1e-8 and delta_n > 0:
            tp_n_rnd = tp_n_rnd + rn * (delta_n / rn.norm())
        if re.norm() > 1e-8 and delta_e > 0:
            tp_e_rnd = tp_e_rnd + re * (delta_e / re.norm())
        out_rnd = _eval_e1_from_tp_seam(m_e1, b0, g0, tp_n_rnd, tp_e_rnd)

        # Oracle reference evaluation on it1
        orc1 = oracle.evaluate_tokenized_item(it1)
        out_orc = {
            "fq": torch.nn.functional.one_hot(torch.from_numpy(orc1["y_q"]).long(), num_classes=3).float()[None] * 20.0 - 10.0,
            "clause": torch.nn.functional.one_hot(torch.from_numpy(np.clip(orc1["y_clause"], 0, 3)).long(), num_classes=4).float()[None] * 20.0 - 10.0,
        }

        for arm_name, o in [
            ("original", out0_e1),
            ("native_seam_swap", out_nat),
            ("sham_identity", out_sham),
            ("off_target_swap", out_off),
            ("norm_matched_random", out_rnd),
            ("gf_oracle_reference", out_orc),
        ]:
            _score_arm("E1_tp_seam", arm_name, o, rec, out0_e1)

        # Locus 2: E1 Converged R-GCN (h, E) pair seam
        def _run_to_hE(b_cur, g_cur, tpn, tpe):
            N_c = g_cur["n_cur"]
            tp_pad = torch.cat([tpn, tpn.new_zeros(1, rl.G_MAX, 67)], dim=1)
            base = torch.cat([m_e1.ent_bias[None].expand(1, N_c, -1), m_e1.gate_bias[None].expand(1, rl.G_MAX, -1)], dim=1)
            h0_c = (base + m_e1.node_in(torch.cat([g_cur["nf"], tp_pad], dim=-1))) * g_cur["node_mask"][..., None]
            E_c = m_e1.edge_in(torch.cat([g_cur["e_ep"], tpe], dim=-1)) * g_cur["pair_mask"][..., None]
            h_c = h0_c
            for si in range(m_e1.eval_rounds):
                h_c, E_c = m_e1.layer(h_c, E_c, g_cur, h0=h0_c, step_idx=si)
            return h_c, E_c

        h0_e1, E0_e1 = _run_to_hE(b0, g0, tp_node0, tp_edge0)
        h1_e1, E1_e1 = _run_to_hE(b1, g1, tp_node1, tp_edge1)

        h_nat, E_nat = h0_e1.clone(), E0_e1.clone()
        for e in tgt_ents:
            h_nat[0, e] = h1_e1[0, e]
        for u, v in tgt_pairs:
            E_nat[0, u, v] = E1_e1[0, u, v]
        out_h_nat = _eval_e1_from_hE(m_e1, b0, g0, h_nat, E_nat)
        out_h_sham = _eval_e1_from_hE(m_e1, b0, g0, h0_e1.clone(), E0_e1.clone())

        h_rnd, E_rnd = h0_e1.clone(), E0_e1.clone()
        mh = torch.zeros_like(h_rnd)
        me = torch.zeros_like(E_rnd)
        for e in tgt_ents:
            mh[0, e] = 1.0
        for u, v in tgt_pairs:
            me[0, u, v] = 1.0
        rh = torch.randn_like(h_rnd) * mh
        re2 = torch.randn_like(E_rnd) * me
        if rh.norm() > 1e-8:
            h_rnd = h_rnd + rh * ((h_nat - h0_e1).norm() / rh.norm())
        if re2.norm() > 1e-8:
            E_rnd = E_rnd + re2 * ((E_nat - E0_e1).norm() / re2.norm())
        out_h_rnd = _eval_e1_from_hE(m_e1, b0, g0, h_rnd, E_rnd)
        h_off, E_off = h0_e1.clone(), E0_e1.clone()
        if len(other_ents) >= 2:
            oa, ob = other_ents[0], other_ents[1]
            for e in tgt_ents:
                h_off[0, e] = h1_e1[0, oa]
            for u, v in tgt_pairs:
                E_off[0, u, v] = E1_e1[0, oa, ob]
        out_h_off = _eval_e1_from_hE(m_e1, b0, g0, h_off, E_off)

        for arm_name, o in [
            ("original", out0_e1),
            ("native_seam_swap", out_h_nat),
            ("sham_identity", out_h_sham),
            ("off_target_swap", out_h_off),
            ("norm_matched_random", out_h_rnd),
            ("gf_oracle_reference", out_orc),
        ]:
            _score_arm("E1_hR_seam", arm_name, o, rec, out0_e1)

        # ---- Locus 3 & 4: E4 Stream Separation (TP-readout stream vs R-GCN stream on q_ch) ----
        ws0 = m_e4.encode_world(b0, ids, rounds=m_e4.eval_rounds)
        ws1 = m_e4.encode_world(b1, ids, rounds=m_e4.eval_rounds)
        c0 = m_e4.query_candidates(b0, ws0)
        q0_base = m_e4.query_fact_queries(b0, ws0)
        out0_e4 = m_e4.heads(c0, q0_base)

        # Decompose E4 query stream cleanly into TP vs R-GCN
        def _e4_streams(b_c, ws_c):
            w_c = ws_c["w"]
            q_c = b_c["q"]
            D_c = w_c["U"].shape[-1]
            qx = torch.gather(w_c["U"], 1, q_c[..., 2].clamp_min(0)[..., None].expand(-1, -1, D_c)) * (q_c[..., 2] >= 0)[..., None]
            qy = torch.gather(w_c["U"], 1, q_c[..., 3].clamp_min(0)[..., None].expand(-1, -1, D_c)) * (q_c[..., 3] >= 0)[..., None]
            qf = m_e4.tp_core.read_v2(qx[:, :, None], qy[:, :, None], w_c, ws_c["T_reach"], ws_c["T_cont"], ws_c["M1_up"])[:, :, 0]
            q_tp = m_e4.tp_qmlp(torch.cat([qf, m_e4.tp_emb.qpred(q_c[..., 0].clamp_min(0)), m_e4.tp_emb.qaux(q_c[..., 1].clamp_min(0))], dim=-1))
            q_rg = m_e4.rgcn_q_proj(m_e4.rgcn_q_readout(b_c, ws_c["h"], ws_c["E"], ws_c["E_gate"], ws_c["g"]))
            return q_tp, q_rg

        q_tp0, q_rg0 = _e4_streams(b0, ws0)
        q_tp1, q_rg1 = _e4_streams(b1, ws1)

        def _e4_fuse(q_t, q_r):
            gq = torch.sigmoid(m_e4.q_gate(torch.cat([q_t, q_r, q_t * q_r], dim=-1)))
            qf = m_e4.q_norm(gq * q_t + (1.0 - gq) * q_r) * b0["q_mask"][..., None]
            return m_e4.heads(c0, qf)

        # TP-only swap on q_ch vs RGCN-only swap on q_ch vs Both-stream swap on q_ch
        q_tp_nat = q_tp0.clone()
        q_rg_nat = q_rg0.clone()
        for i0, i1 in rec["q_ch"]:
            q_tp_nat[0, i0] = q_tp1[0, i1]
            q_rg_nat[0, i0] = q_rg1[0, i1]
        out_e4_tp = _e4_fuse(q_tp_nat, q_rg0)
        out_e4_rg = _e4_fuse(q_tp0, q_rg_nat)
        out_e4_both = _e4_fuse(q_tp_nat, q_rg_nat)
        out_e4_sham = _e4_fuse(q_tp0.clone(), q_rg0.clone())

        # Off-target q_un swap
        i_un_0, i_un_1 = rec["q_un"][0]
        q_tp_off, q_rg_off = q_tp0.clone(), q_rg0.clone()
        for i0, _ in rec["q_ch"]:
            q_tp_off[0, i0] = q_tp1[0, i_un_1]
            q_rg_off[0, i0] = q_rg1[0, i_un_1]
        out_e4_off = _e4_fuse(q_tp_off, q_rg_off)

        # Norm-matched random on both streams
        mq = torch.zeros_like(q_tp0)
        for i0, _ in rec["q_ch"]:
            mq[0, i0] = 1.0
        rt, rr = torch.randn_like(q_tp0) * mq, torch.randn_like(q_rg0) * mq
        q_tp_rnd = q_tp0 + rt * ((q_tp_nat - q_tp0).norm() / rt.norm().clamp_min(1e-8))
        q_rg_rnd = q_rg0 + rr * ((q_rg_nat - q_rg0).norm() / rr.norm().clamp_min(1e-8))
        out_e4_rnd = _e4_fuse(q_tp_rnd, q_rg_rnd)

        for arm_name, o in [
            ("original", out0_e4),
            ("native_tp_stream_swap", out_e4_tp),
            ("native_rgcn_stream_swap", out_e4_rg),
            ("native_both_stream_swap", out_e4_both),
            ("sham_identity", out_e4_sham),
            ("off_target_swap", out_e4_off),
            ("norm_matched_random", out_e4_rnd),
            ("gf_oracle_reference", out_orc),
        ]:
            _score_arm("E4_stream_sep", arm_name, o, rec, out0_e4)

    summary = {"n_pairs": len(pairs), "loci": {}}
    for locus, stats_d in arms_stats.items():
        arms_out = {}
        # Group by arm prefix
        arm_names = sorted({k.split("__")[0] for k in stats_d})
        for arm in arm_names:
            arms_out[arm] = {
                m_k.split("__", 1)[1]: round(v[0] / v[1], 4) if v[1] > 0 else None
                for m_k, v in stats_d.items()
                if m_k.startswith(f"{arm}__")
            }
            arms_out[arm]["mean_max_prot_logit_drift"] = round(float(np.mean(drift_stats[f"{locus}__{arm}"])), 5)
        summary["loci"][locus] = arms_out
        print(f"[Exp03 Int {locus}] nat_y1={arms_out.get('native_seam_swap', arms_out.get('native_both_stream_swap', {})).get('tgt_match_y1')} prot_q={arms_out.get('native_seam_swap', arms_out.get('native_both_stream_swap', {})).get('prot_q_acc')}", flush=True)
    return summary


def run_part_c_nullspace_geometry(models_map: dict, dev_in: List[dict]) -> dict:
    """Compute bounded Jacobian nullspace r_j = (I - J_P^+ J_P) g_j and verify finite-step nonlinear steering (§9.4)."""
    pairs = _get_b4_counterfactual_pairs(dev_in)[:48]
    m_e1 = models_map["e1"].eval()
    # Temporarily ensure no weight grads accumulate; only z leaf tensor needs grad
    for p in m_e1.parameters():
        p.requires_grad_(False)

    gen = torch.Generator().manual_seed(tu.EVAL_SEED)
    retained_ratios = []
    sv_top1 = []
    sv_min = []
    step_results = defaultdict(lambda: defaultdict(lambda: [0, 0]))
    step_drifts = defaultdict(list)

    for rec in pairs:
        it0, it1 = rec["it0"], rec["it1"]
        b0 = abi.collate([it0], device="cpu", include_targets=False)
        ids = abi.make_ids(b0, gen, device="cpu")
        q_idx, q1_idx = rec["q_ch"][0]
        y0 = int(it0["y_q"][q_idx])
        y1 = int(it1["y_q"][q1_idx])
        if y0 == y1:
            continue
        q_un_idx = [i0 for i0, _ in rec["q_un"]]
        c_un_idx = [j0 for j0, _ in rec["c_un"][:4]]  # cap 4 unrelated candidates per root

        with torch.no_grad():
            w0 = m_e1.tp_core.prepare_world(b0, ids)
            T_r0, T_c0, M1_u0 = m_e1.tp_core.compose_rounds(w0, m_e1.tp_rounds)
            g0 = rl.build_epistemic_graph(b0)
            tp_node0, tp_edge0 = m_e1._unbind_tp_onto_graph(w0, T_r0, T_c0, M1_u0, g0)
            N_c = g0["n_cur"]
            tp_pad = torch.cat([tp_node0, tp_node0.new_zeros(1, rl.G_MAX, 67)], dim=1)
            base = torch.cat([m_e1.ent_bias[None].expand(1, N_c, -1), m_e1.gate_bias[None].expand(1, rl.G_MAX, -1)], dim=1)
            h0_c = (base + m_e1.node_in(torch.cat([g0["nf"], tp_pad], dim=-1))) * g0["node_mask"][..., None]
            E_c = m_e1.edge_in(torch.cat([g0["e_ep"], tp_edge0], dim=-1)) * g0["pair_mask"][..., None]
            h_c = h0_c
            for si in range(m_e1.eval_rounds):
                h_c, E_c = m_e1.layer(h_c, E_c, g0, h0=h0_c, step_idx=si)
            E_gate0 = torch.einsum(
                "bgs,bgd,bge->bsde",
                g0["rel"][:, N_c:, :N_c, rl.CH_EP["GS"]],
                g0["rel"][:, N_c:, :N_c, rl.CH_EP["GD"]],
                m_e1.e_gate_out(h_c[:, N_c:]),
            )
            cand0 = m_e1.c_readout(b0, h_c, E_c, E_gate0, g0)
            qrep0 = m_e1.q_readout(b0, h_c, E_c, E_gate0, g0)

        # Seam vector z = E_c[0, u, v] + E_c[0, v, u] + h_c[0, u] + h_c[0, v] -> represented via local perturbation delta on (h_u, h_v, E_uv)
        u = max(0, int(it0["q"][q_idx, 2]))
        v_r = int(it0["q"][q_idx, 3])
        v = v_r if v_r >= 0 else u

        # Parameterize exact perturbation vector z_delta of dim (2*d + 2*d_e = 352) over target pair (u, v)
        d, de = m_e1.d, m_e1.d_e
        z_delta = torch.zeros(2 * d + 2 * de, requires_grad=True)

        def _forward_with_delta(zd):
            h_mod = h_c.clone()
            E_mod = E_c.clone()
            h_mod[0, u] = h_mod[0, u] + zd[:d]
            if v != u:
                h_mod[0, v] = h_mod[0, v] + zd[d : 2 * d]
            E_mod[0, u, v] = E_mod[0, u, v] + zd[2 * d : 2 * d + de]
            if v != u:
                E_mod[0, v, u] = E_mod[0, v, u] + zd[2 * d + de :]
            out = _eval_e1_from_hE(m_e1, b0, g0, h_mod, E_mod)
            return out

        out_g = _forward_with_delta(z_delta)
        tgt_margin = out_g["fq"][0, q_idx, y1] - out_g["fq"][0, q_idx, y0]
        g_j = torch.autograd.grad(tgt_margin, z_delta, retain_graph=True)[0].detach()

        # Build Protected Jacobian rows across unrelated queries & candidates (selected non-zero margin logits)
        prot_scalars = []
        for qi in q_un_idx[:8]:
            yu = int(it0["y_q"][qi])
            other = (yu + 1) % 3
            prot_scalars.append(out_g["fq"][0, qi, yu] - out_g["fq"][0, qi, other])
        for ci in c_un_idx[:2]:
            prot_scalars.append(out_g["perm"][0, ci, int(it0["y_perm"][ci])])

        J_rows = []
        for idx_s, sc in enumerate(prot_scalars):
            grad_row = torch.autograd.grad(sc, z_delta, retain_graph=(idx_s < len(prot_scalars) - 1))[0].detach()
            J_rows.append(grad_row)
        J_P = torch.stack(J_rows, dim=0)  # [M_prot, 352]

        # SVD pseudoinverse projection: r_j = (I - J_P^+ J_P) g_j
        U_svd, S_svd, Vh_svd = torch.linalg.svd(J_P, full_matrices=False)
        thresh = 1e-4 * S_svd[0].clamp_min(1e-8)
        rank_mask = S_svd > thresh
        V_eff = Vh_svd[rank_mask]  # [rank, 352]
        proj = V_eff.T @ (V_eff @ g_j)
        r_j = g_j - proj

        g_norm = float(g_j.norm().item())
        r_norm = float(r_j.norm().item())
        if g_norm < 1e-8:
            continue
        retained_ratios.append(r_norm / g_norm)
        sv_top1.append(float(S_svd[0].item()))
        sv_min.append(float(S_svd[-1].item()))

        dir_null = r_j / max(r_norm, 1e-8)
        dir_uncon = g_j / g_norm

        with torch.no_grad():
            base_fq = out_g["fq"][0].detach()
            for mode_name, d_vec in [("nullspace_rj", dir_null), ("unconstrained_gj", dir_uncon)]:
                for alpha in (2.0, 5.0, 10.0):
                    out_s = _forward_with_delta(alpha * d_vec)
                    fq_p = out_s["fq"][0].argmax(-1)
                    step_results[f"{mode_name}_a{alpha:.0f}"]["tgt_flip_y1"][0] += int(int(fq_p[q_idx].item()) == y1)
                    step_results[f"{mode_name}_a{alpha:.0f}"]["tgt_flip_y1"][1] += 1
                    prot_ok = sum(int(int(fq_p[qi].item()) == int(it0["y_q"][qi])) for qi in q_un_idx)
                    step_results[f"{mode_name}_a{alpha:.0f}"]["prot_q_acc"][0] += prot_ok
                    step_results[f"{mode_name}_a{alpha:.0f}"]["prot_q_acc"][1] += len(q_un_idx)
                    drift = float((out_s["fq"][0, q_un_idx] - base_fq[q_un_idx]).abs().max().item())
                    step_drifts[f"{mode_name}_a{alpha:.0f}"].append(drift)

    for p in m_e1.parameters():
        p.requires_grad_(True)

    summary = {
        "n_roots_tested": len(retained_ratios),
        "retained_norm_ratio_mean": round(float(np.mean(retained_ratios)), 4),
        "retained_norm_ratio_min": round(float(np.min(retained_ratios)), 4),
        "retained_norm_ratio_p50": round(float(np.median(retained_ratios)), 4),
        "sv_top1_mean": round(float(np.mean(sv_top1)), 4),
        "sv_min_mean": round(float(np.mean(sv_min)), 6),
        "finite_step_verification": {
            k: {
                mk: round(mv[0] / mv[1], 4) if mv[1] > 0 else None
                for mk, mv in v.items()
            } | {"mean_max_prot_logit_drift": round(float(np.mean(step_drifts[k])), 5)}
            for k, v in sorted(step_results.items())
        },
    }
    print(f"[Exp03 Geom] ratio_mean={summary['retained_norm_ratio_mean']:.4f} | null_a10={summary['finite_step_verification']['nullspace_rj_a10']} vs uncon_a10={summary['finite_step_verification']['unconstrained_gj_a10']}", flush=True)
    return summary


def write_accessibility_md(res: dict, gen_utc: str) -> str:
    si = res["splits_info"]
    lines = [
        "# SEMANTIC-ACCESSIBILITY-ATLAS · `CLAUDIA-GF-A01`",
        "",
        f"**Generated UTC:** {gen_utc}  ",
        f"**Probe Training Protocol:** Fitted strictly on family-disjoint `TRAIN_fit` (`{si['train_fit_roots']}` roots), early-stopped on `TRAIN_val` (`{si['train_val_roots']}` roots), evaluated held-out on `DEV_IN` (`{si['dev_in_roots']}` roots). Overlap = `0` families (`verified={si['family_disjoint_verified']}`).",
        "**Evidence Hierarchy Caveat:** Linear/MLP probe accuracy measures **representational accessibility**, NOT causal control (`CA03 != CA04`).",
        "",
    ]
    for t_name, t_blk in res["tasks"].items():
        lines += [
            "---",
            "",
            f"## Task: `{t_name}` (`n_fit={t_blk['n_fit']}`, `n_val={t_blk['n_val']}`, `n_dev={t_blk['n_dev']}`, Majority Baseline = `{t_blk['majority_dev_acc']:.4f}`)",
            "",
            "| Seam Location | Dim | Linear `DEV` | MLP `DEV` | Shuffled-Label `DEV` | `Linear - Raw` |",
            "|---|---:|---:|---:|---:|---:|",
        ]
        raw_lin = t_blk["seams"]["raw_q"]["linear_dev"]
        for sk, sv in t_blk["seams"].items():
            lines.append(
                f"| `{sk}` | {sv['dim']} | {sv['linear_dev']:.4f} | {sv['mlp_dev']:.4f} | {sv['shuffled_ctrl_dev']:.4f} | {sv['linear_dev'] - raw_lin:+.4f} |"
            )
        lines.append("")
    return "\n".join(lines)


def write_causal_md(int_res: dict, geom_res: dict, gen_utc: str) -> str:
    lines = [
        "# CAUSAL-COMPUTATIONAL-SEAM-ATLAS · `CLAUDIA-GF-A01`",
        "",
        f"**Generated UTC:** {gen_utc}  ",
        "**Protocol (`NC-A01` Compliant):** Stateless isolated clones per arm on `B4_REVISION` `DEV_IN` counterfactual pairs (`n_pairs={n}`).".format(n=int_res["n_pairs"]),
        "",
        "---",
        "",
        "## 1. Controlled Counterfactual Seam Interventions (6+ Arms)",
        "",
    ]
    for locus, arms in int_res["loci"].items():
        lines += [
            f"### Locus: `{locus}`",
            "",
            "| Arm | Target Match Counterfactual `y1` | Target Match Orig `y0` | Target Flipped | Protected Q Acc | Protected Q Unchanged | Protected Cand Acc | Mean Max Prot Drift |",
            "|---|---:|---:|---:|---:|---:|---:|---:|",
        ]
        for arm, av in arms.items():
            def f(k):
                return "—" if av.get(k) is None else f"{av[k]:.4f}"
            lines.append(
                f"| `{arm}` | {f('tgt_match_y1')} | {f('tgt_match_y0')} | {f('tgt_flipped_from_base')} | "
                f"{f('prot_q_acc')} | {f('prot_q_same_base')} | {f('prot_c_acc')} | {av['mean_max_prot_logit_drift']:.5f} |"
            )
        lines.append("")

    lines += [
        "---",
        "",
        "## 2. Collective Functional Geometry (§9.4 Protected Nullspace Projection on `E1` Pair `(h, E)` Seam)",
        "",
        f"- **Roots Tested:** `{geom_res['n_roots_tested']}`",
        f"- **Retained Orthogonal Fraction `||r_j|| / ||g_j||`:** Mean = `{geom_res['retained_norm_ratio_mean']:.4f}`, Median = `{geom_res['retained_norm_ratio_p50']:.4f}`, Min = `{geom_res['retained_norm_ratio_min']:.4f}`",
        f"- **Protected Jacobian Singular Values Mean:** `s_1 = {geom_res['sv_top1_mean']:.4f}`, `s_min = {geom_res['sv_min_mean']:.6f}`",
        "",
        "| Steering Arm (`alpha * u`) | Target Flip to `y1` | Protected Query Acc | Mean Max Prot Logit Drift |",
        "|---|---:|---:|---:|",
    ]
    for k, v in geom_res["finite_step_verification"].items():
        lines.append(f"| `{k}` | {v['tgt_flip_y1']:.4f} | {v['prot_q_acc']:.4f} | {v['mean_max_prot_logit_drift']:.5f} |")
    lines.append("")
    return "\n".join(lines)


def main():
    with rg.ResourceTelemetry(stage="Expedition_03", task="exp03_internal_cartography") as tel:
        ckpts = {
            "e1": ("e1_tp_to_rgcn", rg.GF_RUNS / "runs/hybrid_lineage/e1_tp_to_rgcn/full/e1_tp_to_rgcn_model.pt"),
            "e4": ("e4_coupled_recurrent", rg.GF_RUNS / "runs/hybrid_lineage/e4_coupled_recurrent/full/e4_coupled_recurrent_model.pt"),
            "rgcn_v3": ("rgcn_v3", rg.GF_RUNS / "runs/rgcn_lineage/rgcn_v3/rgcn_v3_model.pt"),
            "tp_v3": ("tp_v3", rg.GF_RUNS / "runs/tp_lineage/tp_v3/tp_v3_model.pt"),
        }
        models_map = {}
        for k, (m_name, p) in ckpts.items():
            ck = safe_load_checkpoint(p)
            m = _build_gf_model(m_name).eval()
            m.load_state_dict(ck["state_dict"], strict=True)
            models_map[k] = m

        acc_res = run_part_a_accessibility(models_map)
        dev_in = curr.load_split("DEV_IN")
        int_res = run_part_b_interventions(models_map, dev_in)
        geom_res = run_part_c_nullspace_geometry(models_map, dev_in)

        gen_utc = dt.datetime.now(dt.timezone.utc).isoformat()
        int_dir = rg.A01_RUNS / "interventions"
        int_dir.mkdir(parents=True, exist_ok=True)
        (int_dir / "interventions_results.json").write_text(json.dumps({"interventions": int_res, "geometry": geom_res}, indent=2), encoding="utf-8")

        (rg.A01_ROOT / "SEMANTIC-ACCESSIBILITY-ATLAS.md").write_text(write_accessibility_md(acc_res, gen_utc), encoding="utf-8")
        (rg.A01_ROOT / "CAUSAL-COMPUTATIONAL-SEAM-ATLAS.md").write_text(write_causal_md(int_res, geom_res, gen_utc), encoding="utf-8")

        rg.append_jsonl(
            rg.A01_ROOT / "EXPOSURE-LEDGER.jsonl",
            {
                "timestamp_utc": gen_utc,
                "stage": "Expedition_03",
                "task": "internal_cartography_probes_and_interventions",
                "splits_accessed": ["gf_curriculum:TRAIN (family-disjoint probe fit/val)", "gf_curriculum:DEV_IN (probe eval + counterfactual interventions + Jacobian)"],
                "models_studied": ["e1_tp_to_rgcn", "e4_coupled_recurrent", "rgcn_v3", "tp_v3"],
                "mode": "FROZEN_BASE_MODELS_DIAGNOSTIC_PROBES",
            },
        )
        rg.append_jsonl(
            rg.A01_ROOT / "DEVELOPMENT-ITERATIONS.jsonl",
            {
                "iteration": 3,
                "stage": "Expedition_03",
                "event": "internal_cartography_complete",
                "timestamp_utc": gen_utc,
                "details": "Ran TRAIN-fit->DEV_IN semantic probes (with raw & shuffled controls), 6-arm counterfactual seam interventions (E1 tp_seam, E1 hR_seam, E4 stream sep), and SVD nullspace steering verification.",
            },
        )


if __name__ == "__main__":
    main()
