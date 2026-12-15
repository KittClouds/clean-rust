"""Expedition 03 (CS-03: TRAIN Behavioral Fingerprints + CS-04: Translation Ladder T0..T6)."""
from __future__ import annotations

import copy
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import a02_common as cm  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402


# ---------------------------------------------------------------------------
# CS-03: TRAIN-Only Behavioral & Counterfactual Channel Fingerprinting
# ---------------------------------------------------------------------------
def _build_train_fingerprint_pairs(train_fit: list, seed: int = 20261203) -> tuple[list, list]:
    """Select balanced TRAIN-fit families across B1..B4 and create matched counterfactual token edits."""
    by_mod = {}
    for mod in cm.abi.MODULES:
        cand = [it for it in train_fit if it["module"] == mod]
        by_mod[mod] = cand[:24]

    base_items = []
    for mod in cm.abi.MODULES:
        base_items.extend(by_mod[mod])

    # Build 32 matched counterfactual pairs (adding/flipping CONNECTED, BLOCKED, GATE, decoy entities)
    k_fact = cm.abi.KIND_INDEX["FACT"]
    p_conn = cm.abi.PRED_INDEX["CONNECTED"]
    p_cont = cm.abi.PRED_INDEX["CONTAINS"]
    p_blk = cm.abi.PRED_INDEX["BLOCKED"]
    rng = np.random.default_rng(seed)

    cf_base = []
    cf_edit = []
    for it in base_items[:32]:
        it_ed = copy.deepcopy(it)
        tok = it_ed["tok"].copy()
        edited = False
        # Try flipping BLOCKED polarity or turning CONNECTED -> BLOCKED or toggling GATE_EDGE
        for r in range(len(tok)):
            if tok[r, 0] == k_fact and tok[r, 1] in (p_conn, p_cont) and tok[r, 3] == cm.abi.POL_POS:
                # Flip POL_POS -> POL_NEG on this edge to probe blocked/absent path counterfactual
                tok[r, 3] = cm.abi.POL_NEG
                edited = True
                break
        if not edited:
            # Add two disconnected entities to probe invariance
            it_ed["n_ent"] = min(62, int(it_ed["n_ent"]) + 2)
        it_ed["tok"] = tok
        cf_base.append(it)
        cf_edit.append(it_ed)
    return base_items, cf_edit


@torch.no_grad()
def _collect_channel_blocks(comp: cm.UnifiedTPComposer, items: list, cf_edit: list, n_rounds: int,
                            batch_size: int = 32) -> dict:
    """Collect normalized per-channel observation matrices [M, 4] for reach & cont across primitives & seam."""
    gen = torch.Generator().manual_seed(9001)
    reach_blocks = {"s_r": [], "or_tot": [], "or_unblk": [], "r_max_out": []}
    cont_blocks = {"s_c": [], "oc_tot": [], "oc_unblk": [], "c_max_out": []}

    def _run_batch(batch_items):
        b = cm.abi.collate(batch_items, device="cpu", include_targets=False)
        ids = cm.abi.make_ids(b, gen, device="cpu")
        w = comp.prepare_world(b, ids)
        tr, tc, mu = comp.compose_rounds(w, n_rounds)
        g = cm.rl.build_epistemic_graph(b)
        tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
        pm = g["pair_mask"]
        em = g["ent_mask"]
        return {
            "s_r": te[..., 0:4][pm], "or_tot": te[..., 8:12][pm], "or_unblk": te[..., 12:16][pm],
            "r_max_out": tn[..., 59:63][em],
            "s_c": te[..., 4:8][pm], "oc_tot": te[..., 16:20][pm], "oc_unblk": te[..., 20:24][pm],
            "c_max_out": tn[..., 63:67][em],
        }

    for s in range(0, len(items), batch_size):
        res_b = _run_batch(items[s : s + batch_size])
        for k in reach_blocks:
            reach_blocks[k].append(res_b[k])
        for k in cont_blocks:
            cont_blocks[k].append(res_b[k])

    # Counterfactual deltas on the first 32 items (matched world ids)
    gen_cf = torch.Generator().manual_seed(9002)
    b_cb = cm.abi.collate(items[:32], device="cpu", include_targets=False)
    ids_cb = cm.abi.make_ids(b_cb, gen_cf, device="cpu")
    wb = comp.prepare_world(b_cb, ids_cb)
    trb, tcb, mub = comp.compose_rounds(wb, n_rounds)
    gb = cm.rl.build_epistemic_graph(b_cb)
    tnb, teb = cm.recompute_seam_derived(wb, trb, tcb, mub, gb)

    b_ce = cm.abi.collate(cf_edit, device="cpu", include_targets=False)
    ids_ce = torch.zeros_like(ids_cb)
    ids_ce[:, : b_cb["n_ent"].max(), :] = ids_cb[:, : b_cb["n_ent"].max(), :]
    # For expanded disconnected entities, use matching orthogonal complement if needed
    gen_extra = torch.Generator().manual_seed(9002)
    ids_ce = cm.abi.make_ids(b_ce, gen_extra, device="cpu")
    ids_ce[:, : ids_cb.shape[1], :] = ids_cb
    we = comp.prepare_world(b_ce, ids_ce)
    tre, tce, mue = comp.compose_rounds(we, n_rounds)
    ge = cm.rl.build_epistemic_graph(b_ce)
    tne, tee = cm.recompute_seam_derived(we, tre, tce, mue, ge)
    N = min(gb["n_cur"], ge["n_cur"])
    pm_cf = gb["pair_mask"][:, :N, :N] & ge["pair_mask"][:, :N, :N]
    em_cf = gb["ent_mask"][:, :N] & ge["ent_mask"][:, :N]
    reach_blocks["cf_s_r_delta"] = [(tee[:, :N, :N, 0:4] - teb[:, :N, :N, 0:4])[pm_cf]]
    reach_blocks["cf_rmax_delta"] = [(tne[:, :N, 59:63] - tnb[:, :N, 59:63])[em_cf]]
    cont_blocks["cf_s_c_delta"] = [(tee[:, :N, :N, 4:8] - teb[:, :N, :N, 4:8])[pm_cf]]
    cont_blocks["cf_cmax_delta"] = [(tne[:, :N, 63:67] - tnb[:, :N, 63:67])[em_cf]]

    return {
        "reach": {k: torch.cat(v, dim=0) for k, v in reach_blocks.items()},
        "cont": {k: torch.cat(v, dim=0) for k, v in cont_blocks.items()},
    }


def _compute_alignment_and_spectra(nat_fp: dict, don_fp: dict, rng_seed: int = 2026) -> dict:
    """Evaluate all 24 S4 permutations per sector (all 576 in S4xS4), singular spectra, and bootstrap stability."""
    def _sector_solve(nat_blocks: dict, don_blocks: dict) -> dict:
        # Pairwise normalized MSE cost matrix C[nat_ch, don_ch] across equal-weighted blocks
        C_raw = np.zeros((4, 4), dtype=np.float64)
        C_z = np.zeros((4, 4), dtype=np.float64)
        scales_pos = {}
        spectra = {}
        for bname, nf in nat_blocks.items():
            df = don_blocks[bname]
            n_rms = float(torch.sqrt((nf ** 2).mean()).clamp_min(1e-6).item())
            d_rms = float(torch.sqrt((df ** 2).mean()).clamp_min(1e-6).item())
            nf_n = (nf / n_rms).numpy()
            df_n = (df / n_rms).numpy()
            df_u = (df / d_rms).numpy()
            # Raw RMS-relative MSE cost + scale-invariant MSE cost
            for i in range(4):
                for j in range(4):
                    C_raw[i, j] += float(np.mean((nf_n[:, i] - df_n[:, j]) ** 2))
                    C_z[i, j] += float(np.mean((nf_n[:, i] - df_u[:, j]) ** 2))
            if bname in ("s_r", "s_c"):
                X = nf_n - nf_n.mean(0, keepdims=True)
                Xd = df_u - df_u.mean(0, keepdims=True)
                s_n = np.linalg.svd(X, compute_uv=False)
                s_d = np.linalg.svd(Xd, compute_uv=False)
                spectra[bname] = {
                    "native_sv": [round(float(x), 3) for x in s_n],
                    "donor_sv": [round(float(x), 3) for x in s_d],
                    "native_cond": round(float(s_n[0] / max(s_n[-1], 1e-9)), 3),
                    "donor_cond": round(float(s_d[0] / max(s_d[-1], 1e-9)), 3),
                }
        # Enumerate all 24 permutations under scale-invariant cost C_z (identifies permutation independent of norm scale)
        scores = []
        for perm in cm.S4_PERMS:
            # z_new[i] = z_donor[perm[i]] matches nat[i]
            cost_z = sum(C_z[i, perm[i]] for i in range(4))
            cost_raw = sum(C_raw[i, perm[i]] for i in range(4))
            scores.append({"perm": list(perm), "cost_scale_norm": float(cost_z), "cost_raw": float(cost_raw)})
        scores.sort(key=lambda x: x["cost_scale_norm"])
        best = scores[0]
        second = scores[1]

        # Bootstrap stability across blocks of observation indices (50 resamples)
        first_key = next(iter(nat_blocks.keys()))
        n_obs = len(nat_blocks[first_key])
        rng = np.random.default_rng(rng_seed)
        win_cnt = 0
        # Subsample 256 obs blocks per resample for fast exact stability estimation
        for _ in range(50):
            C_boot = np.zeros((4, 4), dtype=np.float64)
            for bname, nf in nat_blocks.items():
                df = don_blocks[bname]
                no = len(nf)
                pick = rng.integers(0, no, size=min(no, 2048))
                n_s = nf[pick].numpy()
                d_s = df[pick].numpy()
                n_s = n_s / max(float(np.sqrt((n_s ** 2).mean())), 1e-6)
                d_s = d_s / max(float(np.sqrt((d_s ** 2).mean())), 1e-6)
                for i in range(4):
                    for j in range(4):
                        C_boot[i, j] += float(np.mean((n_s[:, i] - d_s[:, j]) ** 2))
            b_best = min(cm.S4_PERMS, key=lambda p: sum(C_boot[i, p[i]] for i in range(4)))
            if list(b_best) == best["perm"]:
                win_cnt += 1

        # Compute optimal positive scaling a_c mapping df[:, best[c]] -> nf[:, c] on primitive state
        prim_key = "s_r" if "s_r" in nat_blocks else "s_c"
        n_prim = nat_blocks[prim_key].numpy()
        d_prim = don_blocks[prim_key].numpy()
        a_scales = []
        for c in range(4):
            dc = d_prim[:, best["perm"][c]]
            nc = n_prim[:, c]
            denom = float(np.dot(dc, dc)) + 1e-8
            a_c = float(np.clip(np.dot(nc, dc) / denom, 0.05, 5.0))
            a_scales.append(round(a_c, 6))

        return {
            "best_perm": best["perm"],
            "best_cost": round(best["cost_scale_norm"], 6),
            "second_best_perm": second["perm"],
            "second_best_cost": round(second["cost_scale_norm"], 6),
            "margin": round(second["cost_scale_norm"] - best["cost_scale_norm"], 6),
            "top5": [{"perm": x["perm"], "cost": round(x["cost_scale_norm"], 6)} for x in scores[:5]],
            "bootstrap_stability_frac": round(win_cnt / 50.0, 4),
            "primitive_pos_scale": a_scales,
            "spectra": spectra,
        }

    reach_res = _sector_solve(nat_fp["reach"], don_fp["reach"])
    cont_res = _sector_solve(nat_fp["cont"], don_fp["cont"])
    joint_best = reach_res["best_cost"] + cont_res["best_cost"]
    joint_margin = min(reach_res["margin"], cont_res["margin"])
    return {
        "reach": reach_res,
        "cont": cont_res,
        "joint_best_perm": {"pi_r": reach_res["best_perm"], "pi_c": cont_res["best_perm"]},
        "joint_cost": round(joint_best, 6),
        "joint_margin": round(joint_margin, 6),
        "identity_cost": round(
            next(x["cost"] for x in reach_res["top5"] if x["perm"] == [0, 1, 2, 3]) if [0, 1, 2, 3] in [y["perm"] for y in reach_res["top5"]] else -1.0,
            6,
        ),
    }


# ---------------------------------------------------------------------------
# CS-04 Modules: Primitive Affine (T3), Ridge/Linear (T4), Bounded MLP Bridge (T5)
# ---------------------------------------------------------------------------
class BlockLinearSeamAdapter(nn.Module):
    """T4 block-linear seam translator: tp_node[39:67] (28->28) + tp_edge[0:26] (26->26) = 1,514 params."""

    def __init__(self):
        super().__init__()
        self.node_lin = nn.Linear(28, 28)
        self.edge_lin = nn.Linear(26, 26)
        with torch.no_grad():
            self.node_lin.weight.copy_(torch.eye(28))
            self.node_lin.bias.zero_()
            self.edge_lin.weight.copy_(torch.eye(26))
            self.edge_lin.bias.zero_()

    def forward(self, tn: torch.Tensor, te: torch.Tensor, g: dict) -> tuple[torch.Tensor, torch.Tensor]:
        tn_out = torch.cat([tn[..., :39], self.node_lin(tn[..., 39:67])], dim=-1) * g["ent_mask"][..., None].to(tn.dtype)
        te_out = self.edge_lin(te) * g["pair_mask"][..., None].to(te.dtype)
        return tn_out, te_out


class BoundedMLPSeamBridge(nn.Module):
    """T5 bounded learned bridge (<= 25k params; residual over T1 calibrated seam): 7,094 params."""

    def __init__(self, node_in_dim: int = 28, hidden: int = 64):
        super().__init__()
        self.node_net = nn.Sequential(nn.Linear(node_in_dim, hidden), nn.GELU(), nn.Linear(hidden, 28))
        self.edge_net = nn.Sequential(nn.Linear(26, hidden), nn.GELU(), nn.Linear(hidden, 26))
        self.node_in_dim = node_in_dim
        nn.init.zeros_(self.node_net[-1].weight)
        nn.init.zeros_(self.node_net[-1].bias)
        nn.init.zeros_(self.edge_net[-1].weight)
        nn.init.zeros_(self.edge_net[-1].bias)

    def forward(self, tn: torch.Tensor, te: torch.Tensor, g: dict) -> tuple[torch.Tensor, torch.Tensor]:
        if self.node_in_dim == 39:
            # Public-only bypass control: feed deterministic 0:39 -> predict 39:67; te_out from edge MLP + zero donor
            delta_n = self.node_net(tn[..., :39])
            base_n = torch.zeros_like(tn[..., 39:67])
            te_out = self.edge_net(torch.zeros_like(te)) * g["pair_mask"][..., None].to(te.dtype)
        else:
            delta_n = self.node_net(tn[..., 39:67])
            base_n = tn[..., 39:67]
            te_out = (te + self.edge_net(te)) * g["pair_mask"][..., None].to(te.dtype)
        tn_out = torch.cat([tn[..., :39], base_n + delta_n], dim=-1) * g["ent_mask"][..., None].to(tn.dtype)
        return tn_out, te_out


def _fit_ridge_teacher(comp_d: cm.UnifiedTPComposer, comp_nat: cm.UnifiedTPComposer, train_items: list,
                       pi_r: list[int], pi_c: list[int], rounds_d: int) -> BlockLinearSeamAdapter:
    """Closed-form L2-regularized teacher-state seam regression on TRAIN probes only (zero task labels)."""
    gen = torch.Generator().manual_seed(4444)
    Xn, Yn, Xe, Ye = [], [], [], []
    with torch.no_grad():
        for s in range(0, min(len(train_items), 192), 32):
            b = cm.abi.collate(train_items[s : s + 32], device="cpu", include_targets=False)
            ids = cm.abi.make_ids(b, gen, device="cpu")
            wn = comp_nat.prepare_world(b, ids)
            trn, tcn, mun = comp_nat.compose_rounds(wn, 2)
            g = cm.rl.build_epistemic_graph(b)
            tnn, ten = cm.recompute_seam_derived(wn, trn, tcn, mun, g)

            wd = comp_d.prepare_world(b, ids)
            trd, tcd, mud = comp_d.compose_rounds(wd, rounds_d)
            tnd, ted = cm.recompute_seam_derived(wd, trd, tcd, mud, g)
            tnd_p, ted_p = cm.gather_seam_channels(tnd, ted, pi_r, pi_c)
            em, pm = g["ent_mask"], g["pair_mask"]
            Xn.append(tnd_p[..., 39:67][em])
            Yn.append(tnn[..., 39:67][em])
            Xe.append(ted_p[pm])
            Ye.append(ten[pm])

    def _solve_ridge(X: torch.Tensor, Y: torch.Tensor, lam: float = 1e-2):
        X1 = torch.cat([X, torch.ones(X.shape[0], 1)], dim=1)
        XtX = X1.t() @ X1 + lam * torch.eye(X1.shape[1])
        XtX[-1, -1] -= lam
        W_aug = torch.linalg.solve(XtX, X1.t() @ Y)
        return W_aug[:-1].t().contiguous(), W_aug[-1].contiguous()

    ad = BlockLinearSeamAdapter()
    with torch.no_grad():
        wn_w, wn_b = _solve_ridge(torch.cat(Xn), torch.cat(Yn))
        we_w, we_b = _solve_ridge(torch.cat(Xe), torch.cat(Ye))
        ad.node_lin.weight.copy_(wn_w)
        ad.node_lin.bias.copy_(wn_b)
        ad.edge_lin.weight.copy_(we_w)
        ad.edge_lin.bias.copy_(we_b)
    ad.eval()
    return ad


def _train_seam_adapter_on_train(
    *,
    fit_items: list,
    val_items: list,
    e1: cm.hl.E1_TPToRGCN,
    comp_d: cm.UnifiedTPComposer | None,
    rounds_d: int,
    pi_r: list[int],
    pi_c: list[int],
    adapter: nn.Module | None,
    local_e1_tune: bool = False,
    public_only_e_ep: bool = False,
    steps: int = 450,
    batch_size: int = 32,
    lr: float = 2e-3,
    seed: int = 2026,
) -> tuple[nn.Module | None, cm.hl.E1_TPToRGCN, dict]:
    """Train adapter OR local E1.node_in/edge_in strictly on TRAIN_fit within <= 1,000 updates."""
    assert steps <= 1000
    e1_work = copy.deepcopy(e1)
    for p in e1_work.parameters():
        p.requires_grad_(False)
    params = []
    if local_e1_tune:
        for p in e1_work.node_in.parameters():
            p.requires_grad_(True)
            params.append(p)
        for p in e1_work.edge_in.parameters():
            p.requires_grad_(True)
            params.append(p)
    if adapter is not None:
        for p in adapter.parameters():
            p.requires_grad_(True)
            params.append(p)

    n_trainable = sum(p.numel() for p in params)
    cap = 50000 if local_e1_tune else 25000
    assert n_trainable <= cap, f"Param cap exceeded: {n_trainable} > {cap}"

    opt = torch.optim.AdamW(params, lr=lr, weight_decay=1e-4)
    sampler = cm.tu.FamilyBatchSampler(fit_items, batch_size=batch_size, seed=seed)
    gen = torch.Generator().manual_seed(seed + 19)
    t0 = time.perf_counter()

    def _run_fwd(b, ids, training: bool):
        with torch.no_grad():
            g = cm.rl.build_epistemic_graph(b)
            if comp_d is not None:
                wd = comp_d.prepare_world(b, ids)
                trd, tcd, mud = comp_d.compose_rounds(wd, rounds_d)
                tn, te = cm.recompute_seam_derived(wd, trd, tcd, mud, g)
                tn, te = cm.gather_seam_channels(tn, te, pi_r, pi_c)
            else:
                # Public-only / zero donor
                B, N = g["nf"].shape[0], g["n_cur"]
                wd = cm.tl._extract_epistemic_world(b, ids)
                # Build dummy deterministic 0:39 from world
                tr0 = torch.zeros(B, 4, 64, 64)
                tc0 = torch.zeros(B, 4, 64, 64)
                mu0 = torch.zeros(B, 12, 64)
                # Also supply empty gu_mask handling cleanly via dummy composer
                u_pos = torch.einsum("bnd,bkd->bnk", wd["U"][:, :N], wd["M1_pos"])
                u_neg = torch.einsum("bnd,bkd->bnk", wd["U"][:, :N], wd["M1_neg"])
                u_slot = torch.einsum("bnd,bkd->bnk", wd["U"][:, :N], wd["M1_slot"])
                u_goal = torch.einsum("bnd,bkd->bnk", wd["U"][:, :N], wd["M1_goal"])
                u_conf, u_ca = cm.tl._unary_conflict_and_comp_abs(u_pos, u_neg, u_slot)
                tn = torch.zeros(B, N, 67)
                tn[..., :35] = torch.cat([u_pos, u_neg, u_slot, u_goal, u_conf, u_ca], dim=-1) * g["ent_mask"][..., None]
                te = torch.zeros(B, N, N, 26)
        if adapter is not None:
            tn_in, te_in = adapter(tn, te, g)
        else:
            tn_in, te_in = tn, te
        return cm.run_e1_recipient_from_seam(e1_work, b, g, tn_in, te_in)

    best_val = -1.0
    best_ad_sd = copy.deepcopy(adapter.state_dict()) if adapter is not None else None
    best_e1_sd = copy.deepcopy(e1_work.state_dict())
    losses = []

    for step in range(1, steps + 1):
        if adapter is not None:
            adapter.train()
        e1_work.train() if local_e1_tune else e1_work.eval()
        idx = sampler.draw_batch_indices()
        b = cm.abi.collate([fit_items[k] for k in idx], device="cpu", include_targets=True)
        ids = cm.abi.make_ids(b, gen, device="cpu")
        out = _run_fwd(b, ids, training=True)
        loss, _ = cm.abi.gf_loss_fn(out, b)
        opt.zero_grad(set_to_none=True)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(params, 1.0)
        opt.step()
        losses.append(float(loss.item()))

        if step in (steps // 2, steps):
            if adapter is not None:
                adapter.eval()
            e1_work.eval()
            vp, _, _ = cm.predict_from_forward(val_items[:128], lambda vb, vids: _run_fwd(vb, vids, False))
            vsc = cm.score_predictions(val_items[:128], vp)
            vre = vsc["overall"]["root_exact_all"]
            if vre >= best_val:
                best_val = vre
                if adapter is not None:
                    best_ad_sd = copy.deepcopy(adapter.state_dict())
                best_e1_sd = copy.deepcopy(e1_work.state_dict())

    if adapter is not None and best_ad_sd is not None:
        adapter.load_state_dict(best_ad_sd)
        adapter.eval()
    e1_work.load_state_dict(best_e1_sd)
    e1_work.eval()
    return adapter, e1_work, {
        "trainable_params": n_trainable,
        "updates": steps,
        "train_time_s": round(time.perf_counter() - t0, 2),
        "final_loss": round(float(np.mean(losses[-10:])), 4),
        "best_train_val_root_exact": round(best_val, 4),
    }


def main() -> None:
    rt = cm.ResourceTracker("Expedition_03", "cs03_fingerprints_and_cs04_ladder")
    out_dir = cm.RUN_ROOT / "cs03_cs04"
    out_dir.mkdir(parents=True, exist_ok=True)

    train_items = cm.curr.load_split("TRAIN")
    train_fit, train_val = cm.tu.split_train_families(train_items, val_frac=0.1)
    dev_in = cm.curr.load_split("DEV_IN")
    dev_depth = cm.curr.load_split("DEV_EXTRAP_DEPTH")
    dev_size = cm.curr.load_split("DEV_EXTRAP_SIZE")
    splits = [("DEV_IN", dev_in), ("DEV_EXTRAP_DEPTH", dev_depth), ("DEV_EXTRAP_SIZE", dev_size)]

    native_refs = torch.load(cm.RUN_ROOT / "gate_cs00" / "native_e1_dev_refs.pt", map_location="cpu", weights_only=False)
    models = cm.load_custody_models()
    e1 = models["e1_model"]
    comp_e1 = models["comp_e1"]
    comp_v2 = models["comp_v2"]
    comp_v3 = models["comp_v3"]

    # ------------------------------------------------------------------
    # 1. CS-03 TRAIN-only Fingerprinting (zero DEV contact!)
    # ------------------------------------------------------------------
    fp_base, fp_cf = _build_train_fingerprint_pairs(train_fit)
    nat_fp_r2 = _collect_channel_blocks(comp_e1, fp_base, fp_cf, n_rounds=2)

    cs03_align = {}
    for dtag, d_comp, rnd in (("TPV2_R2", comp_v2, 2), ("TPV2_R6", comp_v2, 6), ("TPV3_R2", comp_v3, 2), ("TPV3_R6", comp_v3, 6)):
        don_fp = _collect_channel_blocks(d_comp, fp_base, fp_cf, n_rounds=rnd)
        cs03_align[dtag] = _compute_alignment_and_spectra(nat_fp_r2, don_fp)
        print(f"CS03 {dtag}: best=({cs03_align[dtag]['reach']['best_perm']}, {cs03_align[dtag]['cont']['best_perm']}) "
              f"margins=({cs03_align[dtag]['reach']['margin']:.4f}, {cs03_align[dtag]['cont']['margin']:.4f}) "
              f"boot=({cs03_align[dtag]['reach']['bootstrap_stability_frac']}, {cs03_align[dtag]['cont']['bootstrap_stability_frac']})")

    # Save fingerprint summary artifacts in A02 root
    fp_summary = {
        "schema": "claudia_gf_a02_cs.alignment_candidates.v1",
        "firewall": "Fitted strictly on balanced TRAIN_fit families (96 base + 32 counterfactual edits); ZERO DEV selection.",
        "alignments": cs03_align,
    }
    (cm.A02_ROOT / "ALIGNMENT-CANDIDATES.json").write_text(json.dumps(fp_summary, indent=2), encoding="utf-8")

    # ------------------------------------------------------------------
    # 2. CS-04 Translation Ladder T1..T6
    # ------------------------------------------------------------------
    cs04_results = {}
    saved_adapters = {}

    def _eval_and_pack(arm_label: str, fwd_fn, fit_meta: dict) -> dict:
        res = {"meta": fit_meta, "splits": {}}
        for sname, sitems in splits:
            preds, diag, _ = cm.predict_from_forward(sitems, fwd_fn)
            sc = cm.score_predictions(sitems, preds, diag)
            margin = 2.0 if sname == "DEV_IN" else 1.0
            ci = cm.paired_family_bootstrap(sitems, preds, native_refs[sname]["preds"], margin_pp=margin, n_boot=1000)
            res["splits"][sname] = {
                "overall": sc["overall"],
                "by_module_root_exact": {m: round(sc["by_module"][m]["root_exact_all"], 4) for m in sc["by_module"]},
                "paired_ci_vs_native": ci,
                "ms_per_root": diag["ms_per_root"],
                "ties": diag["total_ties"],
            }
        print(f"  {arm_label:38s}: IN={res['splits']['DEV_IN']['overall']['root_exact_all']:.4f} "
              f"D={res['splits']['DEV_EXTRAP_DEPTH']['overall']['root_exact_all']:.4f} "
              f"S={res['splits']['DEV_EXTRAP_SIZE']['overall']['root_exact_all']:.4f} params={fit_meta.get('trainable_params', 0)}")
        return res

    # Run T1, T2, T3, T4 (repr & task), T5, T6 for TPv2 R6 and TPv3 R6 (and T1/T2 for R2)
    for dtag, d_comp, rnd in (("TPV2_R6", comp_v2, 6), ("TPV3_R6", comp_v3, 6), ("TPV2_R2", comp_v2, 2), ("TPV3_R2", comp_v3, 2)):
        al = cs03_align[dtag]
        pr, pc = al["reach"]["best_perm"], al["cont"]["best_perm"]
        ar = torch.tensor(al["reach"]["primitive_pos_scale"], dtype=torch.float32).view(1, 4, 1, 1)
        ac = torch.tensor(al["cont"]["primitive_pos_scale"], dtype=torch.float32).view(1, 4, 1, 1)

        # T1: Coherent permutation only
        def _t1_fwd(b, ids, co=d_comp, nr=rnd, p_r=pr, p_c=pc):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, nr)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            tnp, tep = cm.gather_seam_channels(tn, te, p_r, p_c)
            return cm.run_e1_recipient_from_seam(e1, b, g, tnp, tep)

        cs04_results[f"{dtag}_T1_perm"] = _eval_and_pack(f"{dtag}_T1_perm", _t1_fwd, {"interface": "T1", "discrete_choices": 2, "trainable_params": 0})

        # T2: Permutation + positive primitive state scaling + exact derived recomputation
        pr_t, pc_t = torch.tensor(pr, dtype=torch.long), torch.tensor(pc, dtype=torch.long)

        def _t2_fwd(b, ids, co=d_comp, nr=rnd, prt=pr_t, pct=pc_t, a_r=ar, a_c=ac):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, nr)
            tr_cal = tr[:, prt] * a_r
            tc_cal = tc[:, pct] * a_c
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr_cal, tc_cal, mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

        cs04_results[f"{dtag}_T2_perm_prim_scale"] = _eval_and_pack(f"{dtag}_T2_perm_prim_scale", _t2_fwd, {
            "interface": "T2", "discrete_choices": 2, "scales_fitted_on_train": 8, "trainable_params": 0,
            "a_r": al["reach"]["primitive_pos_scale"], "a_c": al["cont"]["primitive_pos_scale"],
        })

        if rnd != 6:
            continue

        # Contrast for §9.1 / Q11: Unconstrained feature-level positive scaling (scales each seam slice independently)
        # Fit simple per-channel std ratios on TRAIN probes (reach/cont edges & max_out without derived recomputation)
        std_ratios_e = torch.ones(26)
        std_ratios_n = torch.ones(28)
        with torch.no_grad():
            g0 = cm.rl.build_epistemic_graph(cm.abi.collate(fp_base[:32], device="cpu", include_targets=False))
            b_u = cm.abi.collate(fp_base[:32], device="cpu", include_targets=False)
            ids_u = cm.abi.make_ids(b_u, torch.Generator().manual_seed(555), device="cpu")
            wn = comp_e1.prepare_world(b_u, ids_u)
            trn, tcn, mun = comp_e1.compose_rounds(wn, 2)
            tnn, ten = cm.recompute_seam_derived(wn, trn, tcn, mun, g0)
            wd = d_comp.prepare_world(b_u, ids_u)
            trd, tcd, mud = d_comp.compose_rounds(wd, 6)
            tnd, ted = cm.recompute_seam_derived(wd, trd, tcd, mud, g0)
            tnd, ted = cm.gather_seam_channels(tnd, ted, pr, pc)
            std_ratios_n = (tnn[..., 39:67].std(dim=(0, 1)) / tnd[..., 39:67].std(dim=(0, 1)).clamp_min(1e-5)).clamp(0.1, 5.0)
            std_ratios_e = (ten.std(dim=(0, 1, 2)) / ted.std(dim=(0, 1, 2)).clamp_min(1e-5)).clamp(0.1, 5.0)

        def _t3_unconstrained(b, ids, co=d_comp, p_r=pr, p_c=pc, sr_n=std_ratios_n, sr_e=std_ratios_e):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, 6)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            tn, te = cm.gather_seam_channels(tn, te, p_r, p_c)
            tn_out = torch.cat([tn[..., :39], tn[..., 39:67] * sr_n[None, None, :]], dim=-1) * g["ent_mask"][..., None]
            te_out = te * sr_e[None, None, None, :] * g["pair_mask"][..., None]
            return cm.run_e1_recipient_from_seam(e1, b, g, tn_out, te_out)

        cs04_results[f"{dtag}_T3_unconstrained_feat_scale"] = _eval_and_pack(
            f"{dtag}_T3_unconstrained", _t3_unconstrained, {"interface": "T3_unconstrained", "scales_fitted_on_train": 54, "trainable_params": 0}
        )

        # T4_repr: Closed-form ridge regression matching native E1 seam on TRAIN (zero task labels!)
        ad_ridge = _fit_ridge_teacher(d_comp, comp_e1, train_fit, pr, pc, 6)
        saved_adapters[f"{dtag}_T4_ridge"] = ad_ridge.state_dict()

        def _t4_ridge_fwd(b, ids, co=d_comp, p_r=pr, p_c=pc, ad=ad_ridge):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, 6)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            tn, te = cm.gather_seam_channels(tn, te, p_r, p_c)
            tn_a, te_a = ad(tn, te, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn_a, te_a)

        cs04_results[f"{dtag}_T4_ridge_teacher"] = _eval_and_pack(
            f"{dtag}_T4_ridge_teacher", _t4_ridge_fwd, {"interface": "T4_repr", "trainable_params": sum(p.numel() for p in ad_ridge.parameters())}
        )

        # T4_task: Bounded linear seam adapter trained with task loss (<= 25k, 450 updates)
        ad_t4, _, m_t4 = _train_seam_adapter_on_train(
            fit_items=train_fit, val_items=train_val, e1=e1, comp_d=d_comp, rounds_d=6,
            pi_r=pr, pi_c=pc, adapter=BlockLinearSeamAdapter(), steps=450, lr=2e-3, seed=11,
        )
        saved_adapters[f"{dtag}_T4_task"] = ad_t4.state_dict()

        def _t4_task_fwd(b, ids, co=d_comp, p_r=pr, p_c=pc, ad=ad_t4):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, 6)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            tn, te = cm.gather_seam_channels(tn, te, p_r, p_c)
            tn_a, te_a = ad(tn, te, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn_a, te_a)

        cs04_results[f"{dtag}_T4_task_linear"] = _eval_and_pack(f"{dtag}_T4_task_linear", _t4_task_fwd, {**m_t4, "interface": "T4_task"})

        # T5: Bounded nonlinear MLP bridge (7,094 params <= 25k, 450 updates on TRAIN_fit)
        ad_t5, _, m_t5 = _train_seam_adapter_on_train(
            fit_items=train_fit, val_items=train_val, e1=e1, comp_d=d_comp, rounds_d=6,
            pi_r=pr, pi_c=pc, adapter=BoundedMLPSeamBridge(28, 64), steps=450, lr=2e-3, seed=22,
        )
        saved_adapters[f"{dtag}_T5_mlp"] = ad_t5.state_dict()

        def _t5_fwd(b, ids, co=d_comp, p_r=pr, p_c=pc, ad=ad_t5):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, 6)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            tn, te = cm.gather_seam_channels(tn, te, p_r, p_c)
            tn_a, te_a = ad(tn, te, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn_a, te_a)

        cs04_results[f"{dtag}_T5_mlp_bridge"] = _eval_and_pack(f"{dtag}_T5_mlp_bridge", _t5_fwd, {**m_t5, "interface": "T5_mlp"})

        # T6: Local recipient-interface adaptation (E1.node_in & E1.edge_in = 17,040 params <= 50k, 450 updates)
        _, e1_t6, m_t6 = _train_seam_adapter_on_train(
            fit_items=train_fit, val_items=train_val, e1=e1, comp_d=d_comp, rounds_d=6,
            pi_r=pr, pi_c=pc, adapter=None, local_e1_tune=True, steps=450, lr=1e-3, seed=33,
        )
        saved_adapters[f"{dtag}_T6_e1_local"] = {"node_in": e1_t6.node_in.state_dict(), "edge_in": e1_t6.edge_in.state_dict()}

        def _t6_fwd(b, ids, co=d_comp, p_r=pr, p_c=pc, rec=e1_t6):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, 6)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            tn, te = cm.gather_seam_channels(tn, te, p_r, p_c)
            return cm.run_e1_recipient_from_seam(rec, b, g, tn, te)

        cs04_results[f"{dtag}_T6_local_interface"] = _eval_and_pack(f"{dtag}_T6_local", _t6_fwd, {**m_t6, "interface": "T6_local"})

    # Required §9.2 Controls: Native-donor T5, Random-donor T5, Public-only T5, Random-donor T6
    # 1. Native E1 donor + T5
    ad_nat_t5, _, m_nat_t5 = _train_seam_adapter_on_train(
        fit_items=train_fit, val_items=train_val, e1=e1, comp_d=comp_e1, rounds_d=2,
        pi_r=[0, 1, 2, 3], pi_c=[0, 1, 2, 3], adapter=BoundedMLPSeamBridge(28, 64), steps=450, lr=2e-3, seed=44,
    )
    cs04_results["CTRL_NativeE1_T5_mlp"] = _eval_and_pack(
        "CTRL_NativeE1_T5",
        lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *ad_nat_t5(*cm.recompute_seam_derived(w, *comp_e1.compose_rounds(w, 2), g), g)))(
            comp_e1.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)
        ),
        {**m_nat_t5, "interface": "T5_native_ctrl"},
    )

    # 2. Random donor (seed 101) + T5
    torch.manual_seed(101)
    comp_rnd = cm.UnifiedTPComposer(logit_scale=1.0, cap_step_base=0.5, cap_total_base=1.0, default_rounds=2)
    nn.init.constant_(comp_rnd.reach_edge_net[-1].bias, 0.5)
    nn.init.constant_(comp_rnd.cont_edge_net[-1].bias, 0.5)
    nn.init.constant_(comp_rnd.gate_edge_net[-1].bias, 0.5)
    nn.init.constant_(comp_rnd.upstream_net[-1].bias, 0.5)
    comp_rnd.eval()
    ad_rnd_t5, _, m_rnd_t5 = _train_seam_adapter_on_train(
        fit_items=train_fit, val_items=train_val, e1=e1, comp_d=comp_rnd, rounds_d=2,
        pi_r=[0, 1, 2, 3], pi_c=[0, 1, 2, 3], adapter=BoundedMLPSeamBridge(28, 64), steps=450, lr=2e-3, seed=55,
    )
    saved_adapters["CTRL_Random_T5"] = ad_rnd_t5.state_dict()
    cs04_results["CTRL_RandomDonor_T5_mlp"] = _eval_and_pack(
        "CTRL_RandomDonor_T5",
        lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *ad_rnd_t5(*cm.recompute_seam_derived(w, *comp_rnd.compose_rounds(w, 2), g), g)))(
            comp_rnd.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)
        ),
        {**m_rnd_t5, "interface": "T5_random_ctrl"},
    )

    # 3. Public-only T5 (reads ONLY deterministic tp_node[0:39] + zeros on 39:67 & edge!)
    ad_pub_t5, _, m_pub_t5 = _train_seam_adapter_on_train(
        fit_items=train_fit, val_items=train_val, e1=e1, comp_d=None, rounds_d=0,
        pi_r=[0, 1, 2, 3], pi_c=[0, 1, 2, 3], adapter=BoundedMLPSeamBridge(39, 64), steps=450, lr=2e-3, seed=66,
    )
    saved_adapters["CTRL_PublicOnly_T5"] = ad_pub_t5.state_dict()

    def _pub_t5_fwd(b, ids):
        w = cm.tl._extract_epistemic_world(b, ids)
        g = cm.rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        U = w["U"][:, :N]
        u_pos = torch.einsum("bnd,bkd->bnk", U, w["M1_pos"])
        u_neg = torch.einsum("bnd,bkd->bnk", U, w["M1_neg"])
        u_slot = torch.einsum("bnd,bkd->bnk", U, w["M1_slot"])
        u_goal = torch.einsum("bnd,bkd->bnk", U, w["M1_goal"])
        u_conf, u_ca = cm.tl._unary_conflict_and_comp_abs(u_pos, u_neg, u_slot)
        tn = torch.zeros(B, N, 67)
        tn[..., :35] = torch.cat([u_pos, u_neg, u_slot, u_goal, u_conf, u_ca], dim=-1) * g["ent_mask"][..., None]
        tn_a, te_a = ad_pub_t5(tn, torch.zeros(B, N, N, 26), g)
        return cm.run_e1_recipient_from_seam(e1, b, g, tn_a, te_a)

    cs04_results["CTRL_PublicOnly_T5_mlp"] = _eval_and_pack("CTRL_PublicOnly_T5", _pub_t5_fwd, {**m_pub_t5, "interface": "T5_public_ctrl"})

    # 4. Random donor + T6 local adaptation control
    _, e1_rnd_t6, m_rnd_t6 = _train_seam_adapter_on_train(
        fit_items=train_fit, val_items=train_val, e1=e1, comp_d=comp_rnd, rounds_d=2,
        pi_r=[0, 1, 2, 3], pi_c=[0, 1, 2, 3], adapter=None, local_e1_tune=True, steps=450, lr=1e-3, seed=77,
    )
    cs04_results["CTRL_RandomDonor_T6_local"] = _eval_and_pack(
        "CTRL_RandomDonor_T6",
        lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1_rnd_t6, b, g, *cm.recompute_seam_derived(w, *comp_rnd.compose_rounds(w, 2), g)))(
            comp_rnd.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)
        ),
        {**m_rnd_t6, "interface": "T6_random_ctrl"},
    )

    torch.save({
        "alignments": cs03_align,
        "adapters": saved_adapters,
    }, out_dir / "cs03_cs04_state.pt")

    res_rec = rt.finish({"arms": len(cs04_results)})
    out_json = {"cs03_fingerprints": cs03_align, "cs04_ladder": cs04_results, "resource": res_rec}
    (out_dir / "cs03_cs04_results.json").write_text(json.dumps(out_json, indent=2), encoding="utf-8")
    print("CS03_CS04 DONE | cpu_s:", res_rec["cpu_s"], "| peak_rss_mib:", res_rec["peak_rss_mib"])


if __name__ == "__main__":
    main()
