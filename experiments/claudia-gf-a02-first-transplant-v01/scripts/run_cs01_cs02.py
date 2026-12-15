"""Expedition 01 (CS-01: Structural Computation S0..S7) & Expedition 02 (CS-02: Independent TPv2/TPv3 Direct Transplant)."""
from __future__ import annotations

import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import a02_common as cm  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402


def _make_random_composer(seed: int) -> cm.UnifiedTPComposer:
    torch.manual_seed(seed)
    c = cm.UnifiedTPComposer(logit_scale=1.0, cap_step_base=0.5, cap_total_base=1.0, default_rounds=2)
    nn.init.constant_(c.reach_edge_net[-1].bias, 0.5)
    nn.init.constant_(c.cont_edge_net[-1].bias, 0.5)
    nn.init.constant_(c.gate_edge_net[-1].bias, 0.5)
    nn.init.constant_(c.upstream_net[-1].bias, 0.5)
    nn.init.constant_(c.raw_gamma_r, 1.4)
    nn.init.constant_(c.raw_gamma_c, 1.4)
    nn.init.constant_(c.raw_cap_step, 0.5)
    nn.init.constant_(c.raw_cap_total, 1.5)
    c.eval()
    return c


def _deterministic_public_tp_algebra(w: dict, n_rounds: int = 2) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """Parameter-free deterministic algebraic TP reachability & containment over raw public graph matrices."""
    U = w["U"]
    B, _, D = U.shape
    dev, dtype = U.device, U.dtype
    rel_pos, rel_neg, rel_slot = w["rel_pos"], w["rel_neg"], w["rel_slot"]
    blk_conn = ((rel_pos[..., cm.tl.CH_BLOCKED] > 0.5) & (rel_neg[..., cm.tl.CH_BLOCKED] < 0.5))
    adj_r = ((rel_pos[..., cm.tl.CH_CONNECTED] > 0.5) & (~blk_conn)).to(dtype)
    adj_c = (rel_pos[..., cm.tl.CH_CONTAINS] > 0.5).to(dtype)
    E_r_1 = torch.einsum("bie,bij,bjf->bef", U, adj_r, U)
    E_c_1 = torch.einsum("bie,bij,bjf->bef", U, adj_c, U)
    T_r = E_r_1.clone()
    T_c = E_c_1.clone()
    for _ in range(max(0, n_rounds - 1)):
        T_r = (E_r_1 + 0.5 * (T_r @ E_r_1)).clamp(-1.5, 1.5)
        T_c = (E_c_1 + 0.5 * (T_c @ E_c_1)).clamp(-1.5, 1.5)
    T_reach = T_r.unsqueeze(1).expand(-1, 4, -1, -1).contiguous()
    T_cont = T_c.unsqueeze(1).expand(-1, 4, -1, -1).contiguous()
    M1_up = torch.zeros(B, 12, D, device=dev, dtype=dtype)
    return T_reach, T_cont, M1_up


def _extract_split_metrics_and_ci(split_name: str, items: list, preds: list, diag: dict, ref_preds: list) -> dict:
    sc = cm.score_predictions(items, preds, diag)
    margin = 2.0 if split_name == "DEV_IN" else 1.0
    ci = cm.paired_family_bootstrap(items, preds, ref_preds, margin_pp=margin, n_boot=1000)
    b1 = sc.get("b1_completeness", {})
    b3 = sc.get("b3_depth", {})
    b4 = sc.get("b4_revision", {})
    return {
        "overall": sc["overall"],
        "by_module_root_exact": {m: round(sc["by_module"][m]["root_exact_all"], 4) for m in sc["by_module"]},
        "b1_unknown_acc": {k: v.get("clause_acc") for k, v in b1.get("by_cell", {}).items()} if isinstance(b1, dict) else {},
        "b3_by_depth_fq": {k: v.get("fq_acc") for k, v in b3.get("by_depth", {}).items()} if isinstance(b3, dict) else {},
        "b4_overall": b4.get("overall", {}) if isinstance(b4, dict) else {},
        "paired_ci_vs_native": ci,
        "ms_per_root": diag["ms_per_root"],
        "ties": diag["total_ties"],
    }


def _seam_channel_stats(tn: torch.Tensor, te: torch.Tensor, g: dict) -> dict:
    pm = g["pair_mask"][..., None].to(tn.dtype)
    em = g["ent_mask"][..., None].to(tn.dtype)
    def _s(x, m):
        n = float(m.sum().clamp_min(1.0).item()) * (x.shape[-1] / m.shape[-1])
        mean = float((x * m).sum().item() / n)
        std = float((((x - mean) ** 2 * m).sum().item() / n) ** 0.5)
        mx = float((x.abs() * m).max().item())
        return {"mean": round(mean, 4), "std": round(std, 4), "max_abs": round(mx, 4)}
    return {
        "tp_node_0_39": _s(tn[..., 0:39], em),
        "tp_node_39_59": _s(tn[..., 39:59], em),
        "r_max_out_59_63": _s(tn[..., 59:63], em),
        "c_max_out_63_67": _s(tn[..., 63:67], em),
        "s_r_0_4": _s(te[..., 0:4], pm),
        "s_c_4_8": _s(te[..., 4:8], pm),
        "or_tot_8_12": _s(te[..., 8:12], pm),
        "or_unblk_12_16": _s(te[..., 12:16], pm),
        "s_r_sat_24": _s(te[..., 24:25], pm),
    }


def main() -> None:
    rt = cm.ResourceTracker("Expedition_01_02", "cs01_structural_and_cs02_direct")
    out_dir = cm.RUN_ROOT / "cs01_cs02"
    out_dir.mkdir(parents=True, exist_ok=True)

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

    # Estimate native S0 per-channel stds on first 64 DEV_IN items (for magnitude-matched S4 controls)
    b0 = cm.abi.collate(dev_in[:32], device="cpu", include_targets=False)
    ids0 = cm.abi.make_ids(b0, torch.Generator().manual_seed(cm.EVAL_SEED), device="cpu")
    with torch.no_grad():
        w0 = comp_e1.prepare_world(b0, ids0)
        tr0, tc0, mu0 = comp_e1.compose_rounds(w0, 2)
        g0 = cm.rl.build_epistemic_graph(b0)
        tn0, te0 = cm.recompute_seam_derived(w0, tr0, tc0, mu0, g0)
    node_std = tn0.std(dim=(0, 1)).clamp_min(1e-4)
    edge_std = te0.std(dim=(0, 1, 2)).clamp_min(1e-4)

    # ------------------------------------------------------------------
    # CS-01: Structural Computation Ablation Matrix (S0 .. S7)
    # ------------------------------------------------------------------
    cs01_results = {}

    def _run_arm(arm_name: str, fwd_fn, run_splits=splits) -> dict:
        res = {}
        for sname, sitems in run_splits:
            preds, diag, _ = cm.predict_from_forward(sitems, fwd_fn)
            res[sname] = _extract_split_metrics_and_ci(sname, sitems, preds, diag, native_refs[sname]["preds"])
        return res

    # S0 native summary from Gate CS-00 ref
    cs01_results["S0_native"] = {
        sname: _extract_split_metrics_and_ci(sname, sitems, native_refs[sname]["preds"], native_refs[sname]["scores"]["diag"], native_refs[sname]["preds"])
        for sname, sitems in splits
    }

    # S1 Zero seam
    def _s1_zero(b, ids):
        g = cm.rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        return cm.run_e1_recipient_from_seam(e1, b, g, torch.zeros(B, N, 67), torch.zeros(B, N, N, 26))

    cs01_results["S1_zero_seam"] = _run_arm("S1_zero_seam", _s1_zero)

    # S2 Random ORG-01 across 5 seeds
    s2_seeds = []
    for sd in (101, 102, 103, 104, 105):
        c_rnd = _make_random_composer(sd)

        def _s2_fwd(b, ids, cm_obj=c_rnd):
            w = cm_obj.prepare_world(b, ids)
            tr, tc, mu = cm_obj.compose_rounds(w, 2)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

        s2_seeds.append({"seed": sd, "splits": _run_arm(f"S2_seed_{sd}", _s2_fwd)})
    cs01_results["S2_random_5seeds"] = {
        "seeds": s2_seeds,
        "summary": {
            sname: {
                "mean_root_exact_all": round(float(np.mean([x["splits"][sname]["overall"]["root_exact_all"] for x in s2_seeds])), 4),
                "min_root_exact_all": round(float(np.min([x["splits"][sname]["overall"]["root_exact_all"] for x in s2_seeds])), 4),
                "max_root_exact_all": round(float(np.max([x["splits"][sname]["overall"]["root_exact_all"] for x in s2_seeds])), 4),
            }
            for sname, _ in splits
        },
    }

    # S3a Deterministic 0:39 node channels only (zero 39:67 and tp_edge[0:26])
    def _s3a_det39(b, ids):
        w = comp_e1.prepare_world(b, ids)
        g = cm.rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        tn, _ = cm.recompute_seam_derived(w, torch.zeros(B, 4, 64, 64), torch.zeros(B, 4, 64, 64), torch.zeros(B, 12, 64), g)
        tn[:, :, 39:] = 0.0
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, torch.zeros(B, N, N, 26))

    cs01_results["S3a_det39_only"] = _run_arm("S3a_det39_only", _s3a_det39)

    # S3b Deterministic public TP algebra (zero neural weights; uniform unweighted matrix transitive projection)
    def _s3b_det_alg(b, ids):
        w = comp_e1.prepare_world(b, ids)
        tr, tc, mu = _deterministic_public_tp_algebra(w, 2)
        g = cm.rl.build_epistemic_graph(b)
        tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

    cs01_results["S3b_det_public_algebra"] = _run_arm("S3b_det_public_algebra", _s3b_det_alg)

    # S4 Structure-disrupted magnitude-matched Gaussian noise controls
    noise_gen = torch.Generator().manual_seed(777)

    def _s4_all_gauss(b, ids):
        g = cm.rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        tn = torch.randn(B, N, 67, generator=noise_gen) * node_std[None, None, :] * g["ent_mask"][..., None]
        te = torch.randn(B, N, N, 26, generator=noise_gen) * edge_std[None, None, None, :] * g["pair_mask"][..., None]
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

    def _s4_det39_plus_gauss(b, ids):
        w = comp_e1.prepare_world(b, ids)
        g = cm.rl.build_epistemic_graph(b)
        B, N = g["nf"].shape[0], g["n_cur"]
        tn, _ = cm.recompute_seam_derived(w, torch.zeros(B, 4, 64, 64), torch.zeros(B, 4, 64, 64), torch.zeros(B, 12, 64), g)
        tn[:, :, 39:] = torch.randn(B, N, 28, generator=noise_gen) * node_std[None, None, 39:] * g["ent_mask"][..., None]
        te = torch.randn(B, N, N, 26, generator=noise_gen) * edge_std[None, None, None, :] * g["pair_mask"][..., None]
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

    cs01_results["S4a_all_scrambled_mag_matched"] = _run_arm("S4a_all_scrambled_mag_matched", _s4_all_gauss)
    cs01_results["S4b_det39_plus_scrambled_rest"] = _run_arm("S4b_det39_plus_scrambled_rest", _s4_det39_plus_gauss)

    # S5 Preserve det 0:39 + pairwise 0:26; ablate learned node 39:67
    def _s5_no_learned_node(b, ids):
        w = comp_e1.prepare_world(b, ids)
        tr, tc, mu = comp_e1.compose_rounds(w, 2)
        g = cm.rl.build_epistemic_graph(b)
        tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
        tn[:, :, 39:67] = 0.0
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

    # S6 Preserve all tp_node[0:67]; zero pairwise tp_edge[0:26]
    def _s6_no_pairwise(b, ids):
        w = comp_e1.prepare_world(b, ids)
        tr, tc, mu = comp_e1.compose_rounds(w, 2)
        g = cm.rl.build_epistemic_graph(b)
        tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, torch.zeros_like(te))

    # S7 Coherent gate ablation: disable gate_edge_net & M1_up
    def _s7_no_gate_upstream(b, ids):
        w = comp_e1.prepare_world(b, ids)
        tr, tc, _ = comp_e1.compose_rounds(w, 2, zero_gate_edge=True)
        g = cm.rl.build_epistemic_graph(b)
        tn, te = cm.recompute_seam_derived(w, tr, tc, torch.zeros(b["tok_kind"].shape[0], 12, 64), g)
        return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

    cs01_results["S5_det39_and_pair26_ablate_node39_67"] = _run_arm("S5", _s5_no_learned_node)
    cs01_results["S6_node67_ablate_pair26"] = _run_arm("S6", _s6_no_pairwise)
    cs01_results["S7_gate_and_upstream_ablated"] = _run_arm("S7", _s7_no_gate_upstream)

    # ------------------------------------------------------------------
    # CS-02: Independent TPv2 & TPv3 Direct Frozen Transplantation (T0)
    # ------------------------------------------------------------------
    cs02_results = {}
    seam_stats = {"E1_native_R2": _seam_channel_stats(tn0, te0, g0)}

    for label, d_comp, rounds, diag_only in (
        ("DONOR_TPV2_R2_T0", comp_v2, 2, False),
        ("DONOR_TPV2_R6_T0", comp_v2, 6, False),
        ("DONOR_TPV3_R2_T0_native", comp_v3, 2, False),
        ("DONOR_TPV3_R6_T0_native", comp_v3, 6, False),
    ):
        with torch.no_grad():
            wd = d_comp.prepare_world(b0, ids0)
            trd, tcd, mud = d_comp.compose_rounds(wd, rounds)
            tnd, ted = cm.recompute_seam_derived(wd, trd, tcd, mud, g0)
            seam_stats[label] = _seam_channel_stats(tnd, ted, g0)

        def _t0_fwd(b, ids, c_obj=d_comp, nr=rounds):
            w = c_obj.prepare_world(b, ids)
            tr, tc, mu = c_obj.compose_rounds(w, nr)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

        cs02_results[label] = _run_arm(label, _t0_fwd)

    # Random permutation probes (DEV_IN, non-involutive 4-cycles to sample T0 sensitivity)
    for dtag, d_comp in (("TPV2_R6", comp_v2), ("TPV3_R6", comp_v3)):
        probes = []
        for ptag, pr, pc in (("probe_rot1", (1, 2, 3, 0), (2, 0, 1, 3)), ("probe_rot2", (3, 1, 0, 2), (1, 3, 2, 0))):
            def _probe_fwd(b, ids, c_obj=d_comp, p_r=pr, p_c=pc):
                w = c_obj.prepare_world(b, ids)
                tr, tc, mu = c_obj.compose_rounds(w, 6)
                g = cm.rl.build_epistemic_graph(b)
                tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
                tn_p, te_p = cm.gather_seam_channels(tn, te, p_r, p_c)
                return cm.run_e1_recipient_from_seam(e1, b, g, tn_p, te_p)

            preds, diag, _ = cm.predict_from_forward(dev_in, _probe_fwd)
            probes.append({
                "name": ptag, "pi_r": list(pr), "pi_c": list(pc),
                "DEV_IN": _extract_split_metrics_and_ci("DEV_IN", dev_in, preds, diag, native_refs["DEV_IN"]["preds"]),
            })
        cs02_results[f"RANDOM_PERM_PROBES_{dtag}"] = probes

    # Explicit Diagnostic Ablation (CS-02 §7.1: clamp TPv3 weights to 1x logits & E1/TPv2 caps — strictly diagnostic!)
    comp_v3_as_v2_diag = cm.UnifiedTPComposer(logit_scale=1.0, cap_step_base=0.5, cap_total_base=1.0, default_rounds=6)
    comp_v3_as_v2_diag.load_state_dict(comp_v3.state_dict(), strict=True)
    comp_v3_as_v2_diag.eval()
    for rounds in (2, 6):
        def _v3_diag(b, ids, nr=rounds):
            w = comp_v3_as_v2_diag.prepare_world(b, ids)
            tr, tc, mu = comp_v3_as_v2_diag.compose_rounds(w, nr)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

        cs02_results[f"DIAGNOSTIC_ONLY_TPV3_1xLogits_E1Caps_R{rounds}"] = _run_arm(f"v3_diag_R{rounds}", _v3_diag)

    res_rec = rt.finish({"cs01_arms": len(cs01_results), "cs02_arms": len(cs02_results)})
    payload = {
        "cs01_structural_computation": cs01_results,
        "cs02_direct_transplantation": cs02_results,
        "seam_channel_stats_b0": seam_stats,
        "resource": res_rec,
    }
    (out_dir / "cs01_cs02_results.json").write_text(json.dumps(payload, indent=2), encoding="utf-8")
    print("CS01_CS02 DONE | cpu_s:", res_rec["cpu_s"], "| peak_rss_mib:", res_rec["peak_rss_mib"])
    for k in ("S0_native", "S1_zero_seam", "S3a_det39_only", "S3b_det_public_algebra", "S4a_all_scrambled_mag_matched", "S4b_det39_plus_scrambled_rest", "S5_det39_and_pair26_ablate_node39_67", "S6_node67_ablate_pair26", "S7_gate_and_upstream_ablated"):
        print(f"  {k:38s}: IN={cs01_results[k]['DEV_IN']['overall']['root_exact_all']:.4f} D={cs01_results[k]['DEV_EXTRAP_DEPTH']['overall']['root_exact_all']:.4f} S={cs01_results[k]['DEV_EXTRAP_SIZE']['overall']['root_exact_all']:.4f}")
    print(f"  {'S2_random_5seeds_mean':38s}: IN={cs01_results['S2_random_5seeds']['summary']['DEV_IN']['mean_root_exact_all']:.4f} D={cs01_results['S2_random_5seeds']['summary']['DEV_EXTRAP_DEPTH']['mean_root_exact_all']:.4f} S={cs01_results['S2_random_5seeds']['summary']['DEV_EXTRAP_SIZE']['mean_root_exact_all']:.4f}")
    for k in ("DONOR_TPV2_R2_T0", "DONOR_TPV2_R6_T0", "DONOR_TPV3_R2_T0_native", "DONOR_TPV3_R6_T0_native", "DIAGNOSTIC_ONLY_TPV3_1xLogits_E1Caps_R2", "DIAGNOSTIC_ONLY_TPV3_1xLogits_E1Caps_R6"):
        print(f"  {k:38s}: IN={cs02_results[k]['DEV_IN']['overall']['root_exact_all']:.4f} D={cs02_results[k]['DEV_EXTRAP_DEPTH']['overall']['root_exact_all']:.4f} S={cs02_results[k]['DEV_EXTRAP_SIZE']['overall']['root_exact_all']:.4f} ms={cs02_results[k]['DEV_IN']['ms_per_root']:.2f}")


if __name__ == "__main__":
    main()
