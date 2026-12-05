"""Expedition 04 (CS-05: Dynamical Commutator, R=1..8 Trajectories, Invariance & Prospective DEV_FRESH)
and Expedition 05 (CS-06: Atlas Data Collection).
"""
from __future__ import annotations

import copy
import datetime as dt
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import a02_common as cm  # noqa: E402
import run_cs03_cs04 as cs34  # noqa: E402
import numpy as np  # noqa: E402
import torch  # noqa: E402
import torch.nn as nn  # noqa: E402
from curriculum import gf_abi as abi  # noqa: E402
from curriculum import gf_curriculum as curr  # noqa: E402
from curriculum import gf_oracle as oracle  # noqa: E402


# ---------------------------------------------------------------------------
# CS-05 §10.4: Prospective Structural Fresh-Family Generator
# ---------------------------------------------------------------------------
def _make_diamond_cycle_family(fam_idx: int, split: str, rng: np.random.Generator) -> list:
    roots = []
    for r_i, outcome in enumerate(("SATISFIED", "VIOLATED")):
        n_ent = int(rng.integers(14, 36))
        d = int(rng.integers(4, 8))  # d in 4..7
        inp = curr._make_empty_inp(n_ent, rng)
        perm = rng.permutation(n_ent).tolist()
        src, dst = perm[0], perm[d]
        mid_a = perm[1:d]
        # Branch 1: src -> mid_a[0] -> ... -> dst (diamond branch A)
        nodes_a = [src] + mid_a + [dst]
        # Branch 2: parallel diamond branch src -> extra -> ... -> dst
        need_b = d - 1
        extra = perm[d + 1 :]
        for i in range(len(nodes_a) - 1):
            u, v = nodes_a[i], nodes_a[i + 1]
            curr._add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
            if outcome == "VIOLATED" and i == len(nodes_a) // 2:
                curr._add_fact(inp, "BLOCKED", [u, v], "PRESENT_POS")
            else:
                curr._add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
            curr._add_slot(inp, ("OUT", "CONNECTED", u))
            curr._add_slot(inp, ("OUT", "BLOCKED", u))
        # Add cyclic back-edge mid_a[-1] -> mid_a[0] to stress bounded depth & cycle contraction
        if len(mid_a) >= 2:
            curr._add_fact(inp, "CONNECTED", [mid_a[-1], mid_a[0]], "PRESENT_POS")
            curr._add_fact(inp, "BLOCKED", [mid_a[-1], mid_a[0]], "PRESENT_NEG")
            curr._add_slot(inp, ("OUT", "CONNECTED", mid_a[-1]))
            curr._add_slot(inp, ("OUT", "BLOCKED", mid_a[-1]))
        # Parallel diamond branch
        if len(extra) >= need_b + 1:
            nodes_b = [src] + extra[:need_b] + [dst]
            for i in range(len(nodes_b) - 1):
                u, v = nodes_b[i], nodes_b[i + 1]
                curr._add_fact(inp, "CONNECTED", [u, v], "PRESENT_POS")
                if outcome == "VIOLATED" or i == len(nodes_b) - 2:
                    curr._add_fact(inp, "BLOCKED", [u, v], "PRESENT_POS")
                else:
                    curr._add_fact(inp, "BLOCKED", [u, v], "PRESENT_NEG")
                curr._add_slot(inp, ("OUT", "CONNECTED", u))
                curr._add_slot(inp, ("OUT", "BLOCKED", u))
        curr._add_slot(inp, ("OUT", "CONNECTED", dst))
        curr._add_slot(inp, ("OUT", "BLOCKED", dst))

        ag = extra[-1] if len(extra) > need_b + 1 else src
        curr._add_fact(inp, "AT", [ag, src], "PRESENT_POS")
        curr._add_slot(inp, ("OUT", "AT", ag))
        inp["fact_queries"].append({"id": "q_fresh_reach", "predicate": "REACHABLE", "args": [src, dst], "meta": {"module": "B3_DEPTH", "b3_kind": "DIAMOND_CYCLE", "required_depth": d}})
        inp["actions"].append({"id": "c_fresh_route", "type": "ROUTE", "args": {"agent": ag, "src": src, "dst": dst}, "meta": {"module": "B3_DEPTH", "b3_kind": "DIAMOND_CYCLE", "required_depth": d}})
        roots.append(curr._finalize_root(inp, "B3_DEPTH", split, f"fresh_diam_{fam_idx}", f"r{r_i}", {"fresh_struct": "DIAMOND_CYCLE", "n_ent": n_ent}))
    return roots


def _make_gated_decoy_family(fam_idx: int, split: str, rng: np.random.Generator) -> list:
    roots = []
    for r_i, outcome in enumerate(("SATISFIED", "VIOLATED")):
        n_ent = int(rng.integers(18, 42))
        d = int(rng.integers(4, 7))
        inp, src, dst = curr._build_b3_gated_reach(n_ent, d, outcome, rng)
        # Inject decoy unblocked partial chain + decoy CONTAINS edges on free nodes
        perm = rng.permutation(n_ent).tolist()
        for k in range(3):
            u, v = perm[k], perm[k + 1]
            if u != v and u not in (src, dst) and v not in (src, dst):
                curr._add_fact(inp, "CONTAINS", [u, v], "PRESENT_POS")
                curr._add_slot(inp, ("OUT", "CONTAINS", u))
        roots.append(curr._finalize_root(inp, "B3_DEPTH", split, f"fresh_gated_{fam_idx}", f"r{r_i}", {"fresh_struct": "GATED_DECOY", "n_ent": n_ent}))
    return roots


def _make_multi_interaction_family(fam_idx: int, split: str, rng: np.random.Generator) -> list:
    """Combined B1 absence/conflict + B2 repeated entity across J=4 roles + variable N distractors."""
    roots = []
    for r_i in range(2):
        n_ent = int(rng.integers(16, 44))
        inp = curr._make_empty_inp(n_ent, rng)
        perm = rng.permutation(n_ent).tolist()
        ag, obj, src, dst = perm[0], perm[1], perm[2], perm[3]
        # Make repeated entity src == dst if r_i == 1 to test repeated entity handling cleanly
        dst_use = src if r_i == 1 else dst
        curr._add_fact(inp, "AT", [ag, src], "PRESENT_POS")
        curr._add_fact(inp, "HOLDS", [ag, obj], "PRESENT_POS")
        curr._add_fact(inp, "CONNECTED", [src, dst_use], "PRESENT_POS")
        curr._add_fact(inp, "BLOCKED", [src, dst_use], "PRESENT_NEG")
        # Deliberate STATE conflict on perm[4], complete absence on perm[5]
        c_ent, a_ent = perm[4], perm[5]
        curr._add_fact(inp, "STATE", [c_ent, "openness", "open"], "PRESENT_POS")
        curr._add_fact(inp, "STATE", [c_ent, "openness", "open"], "PRESENT_NEG")
        curr._add_slot(inp, ("STATE", a_ent, "activation"))
        curr._add_slot(inp, ("OUT", "CONNECTED", src))
        curr._add_slot(inp, ("OUT", "BLOCKED", src))
        # Background graph clutter
        for k in range(6, min(n_ent - 1, 16)):
            curr._add_fact(inp, "CONNECTED", [perm[k], perm[k + 1]], "PRESENT_POS")
            curr._add_slot(inp, ("OUT", "CONNECTED", perm[k]))
        inp["fact_queries"].extend([
            {"id": "q_c", "predicate": "STATE", "args": [c_ent, "openness", "open"], "meta": {"module": "B1_COMPLETENESS"}},
            {"id": "q_a", "predicate": "STATE", "args": [a_ent, "activation", "active"], "meta": {"module": "B1_COMPLETENESS"}},
            {"id": "q_r", "predicate": "REACHABLE", "args": [src, dst_use], "meta": {"module": "B2_ROLE_BINDING"}},
        ])
        inp["actions"].append({"id": "c_move", "type": "MOVE", "args": {"agent": ag, "src": src, "dst": dst_use}, "meta": {"module": "B2_ROLE_BINDING"}})
        inp["actions"].append({"id": "c_open", "type": "OPEN", "args": {"agent": ag, "target": c_ent, "at": src}, "meta": {"module": "B1_COMPLETENESS"}})
        inp["actions"].append({"id": "c_xfer", "type": "TRANSFER", "args": {"from": ag, "to": ag if r_i == 1 else perm[6], "obj": obj, "at": src}, "meta": {"module": "B2_ROLE_BINDING"}})
        roots.append(curr._finalize_root(inp, "B2_ROLE_BINDING", split, f"fresh_multi_{fam_idx}", f"r{r_i}", {"fresh_struct": "MULTI_INTERACTION", "n_ent": n_ent}))
    return roots


def generate_fresh_split(split: str, n_families: int, seed: int) -> list:
    rng = np.random.default_rng(seed)
    items = []
    for f in range(n_families):
        kind = f % 3
        if kind == 0:
            items.extend(_make_diamond_cycle_family(f, split, rng))
        elif kind == 1:
            items.extend(_make_gated_decoy_family(f, split, rng))
        else:
            items.extend(_make_multi_interaction_family(f, split, rng))
    return items


# ---------------------------------------------------------------------------
# CS-05 §10.1: Dynamical Intertwining Commutator eps_dyn
# ---------------------------------------------------------------------------
@torch.no_grad()
def compute_dynamical_intertwining(
    comp_nat: cm.UnifiedTPComposer,
    comp_don: cm.UnifiedTPComposer,
    items: list,
    pi_r: list[int],
    pi_c: list[int],
    a_r: list[float],
    a_c: list[float],
    max_rounds: int = 6,
) -> dict:
    """Measure one-step commutator ||T F_D(s,x) - F_N(Ts, x)|| and cumulative trajectory drift across r=1..6."""
    gen = torch.Generator().manual_seed(cm.EVAL_SEED)
    b = cm.abi.collate(items[:32], device="cpu", include_targets=False)
    ids = cm.abi.make_ids(b, gen, device="cpu")
    wn = comp_nat.prepare_world(b, ids)
    wd = comp_don.prepare_world(b, ids)

    pr_t = torch.tensor(pi_r, dtype=torch.long)
    pc_t = torch.tensor(pi_c, dtype=torch.long)
    ar_t = torch.tensor(a_r, dtype=torch.float32).view(1, 4, 1, 1)
    ac_t = torch.tensor(a_c, dtype=torch.float32).view(1, 4, 1, 1)

    _, _, _, trace_n = comp_nat.compose_rounds(wn, max_rounds, return_trace=True)
    _, _, _, trace_d = comp_don.compose_rounds(wd, max_rounds, return_trace=True)

    # Initial s_0 = (0, 0, 0)
    per_step = {}
    for r_idx in range(max_rounds):
        sn_prev_tr = torch.zeros_like(trace_n[0]["T_reach"]) if r_idx == 0 else trace_n[r_idx - 1]["T_reach"]
        sn_prev_tc = torch.zeros_like(trace_n[0]["T_cont"]) if r_idx == 0 else trace_n[r_idx - 1]["T_cont"]
        sn_prev_mu = torch.zeros_like(trace_n[0]["M1_up"]) if r_idx == 0 else trace_n[r_idx - 1]["M1_up"]

        sd_prev_tr = torch.zeros_like(trace_d[0]["T_reach"]) if r_idx == 0 else trace_d[r_idx - 1]["T_reach"]
        sd_prev_tc = torch.zeros_like(trace_d[0]["T_cont"]) if r_idx == 0 else trace_d[r_idx - 1]["T_cont"]
        sd_prev_mu = torch.zeros_like(trace_d[0]["M1_up"]) if r_idx == 0 else trace_d[r_idx - 1]["M1_up"]

        fd_tr, fd_tc, _, _ = trace_d[r_idx]["T_reach"], trace_d[r_idx]["T_cont"], None, None
        fn_tr_cum = trace_n[r_idx]["T_reach"]
        fn_tc_cum = trace_n[r_idx]["T_cont"]

        def _rel_f(diff_t, ref_t):
            return round(float((torch.norm(diff_t) / torch.norm(ref_t).clamp_min(1e-6)).item()), 5)

        # T0 identity cumulative drift
        t0_drift_r = _rel_f(fd_tr - fn_tr_cum, fn_tr_cum)
        # T1 perm cumulative drift & one-step commutator starting from T_perm(sd_prev)
        t1_sd_prev_r = sd_prev_tr[:, pr_t]
        t1_sd_prev_c = sd_prev_tc[:, pc_t]
        fn_from_t1_r, fn_from_t1_c, _, _ = comp_nat.step_compose(wn, t1_sd_prev_r, t1_sd_prev_c, sd_prev_mu)
        t1_comm_r = _rel_f(fd_tr[:, pr_t] - fn_from_t1_r, fn_from_t1_r)
        t1_cum_r = _rel_f(fd_tr[:, pr_t] - fn_tr_cum, fn_tr_cum)
        # T2 perm + scale commutator
        t2_sd_prev_r = sd_prev_tr[:, pr_t] * ar_t
        t2_sd_prev_c = sd_prev_tc[:, pc_t] * ac_t
        fn_from_t2_r, fn_from_t2_c, _, _ = comp_nat.step_compose(wn, t2_sd_prev_r, t2_sd_prev_c, sd_prev_mu)
        t2_comm_r = _rel_f(fd_tr[:, pr_t] * ar_t - fn_from_t2_r, fn_from_t2_r)
        t2_cum_r = _rel_f(fd_tr[:, pr_t] * ar_t - fn_tr_cum, fn_tr_cum)
        t2_comm_c = _rel_f(fd_tc[:, pc_t] * ac_t - fn_from_t2_c, fn_from_t2_c)
        per_step[f"round_{r_idx + 1}"] = {
            "T0_cum_drift_r": t0_drift_r,
            "T1_one_step_comm_r": t1_comm_r,
            "T1_cum_drift_r": t1_cum_r,
            "T2_one_step_comm_r": t2_comm_r,
            "T2_cum_drift_r": t2_cum_r,
            "T2_one_step_comm_c": t2_comm_c,
        }
    return per_step


def main() -> None:
    rt = cm.ResourceTracker("Expedition_04_05", "cs05_dynamics_devfresh")
    out_dir = cm.RUN_ROOT / "cs05"
    out_dir.mkdir(parents=True, exist_ok=True)

    models = cm.load_custody_models()
    e1 = models["e1_model"]
    comp_e1 = models["comp_e1"]
    comp_v2 = models["comp_v2"]
    comp_v3 = models["comp_v3"]

    cs34_state = torch.load(cm.RUN_ROOT / "cs03_cs04" / "cs03_cs04_state.pt", map_location="cpu", weights_only=False)
    aligns = cs34_state["alignments"]
    saved_ads = cs34_state["adapters"]

    dev_in = cm.curr.load_split("DEV_IN")
    dev_depth = cm.curr.load_split("DEV_EXTRAP_DEPTH")
    native_refs = torch.load(cm.RUN_ROOT / "gate_cs00" / "native_e1_dev_refs.pt", map_location="cpu", weights_only=False)

    # 1. CS-05 §10.1: Dynamical Intertwining Residuals (TP_v2 vs E1, TP_v3 vs E1)
    dyn_comms = {}
    for dtag, d_comp in (("TPV2_R6", comp_v2), ("TPV3_R6", comp_v3)):
        al = aligns[dtag]
        dyn_comms[dtag] = compute_dynamical_intertwining(
            comp_e1, d_comp, dev_in,
            al["reach"]["best_perm"], al["cont"]["best_perm"],
            al["reach"]["primitive_pos_scale"], al["cont"]["primitive_pos_scale"],
            max_rounds=6,
        )

    # 2. CS-05 §10.2: Trajectory & Recurrence Horizon Sweep on DEV_EXTRAP_DEPTH (d=5..6)
    rec_sweep = {}
    for r_rec in (1, 2, 4, 6, 8):
        def _nat_r(b, ids, rr=r_rec):
            w = comp_e1.prepare_world(b, ids)
            tr, tc, mu = comp_e1.compose_rounds(w, 2)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te, rounds=rr)

        p, d, _ = cm.predict_from_forward(dev_depth, _nat_r)
        rec_sweep[f"E1_native_Rdon2_Rrec{r_rec}"] = cm.score_predictions(dev_depth, p, d)["overall"]["root_exact_all"]

    # Sweep R_donor in (2, 6, 8) at R_rec=6 for T2 & T5 of TPv2 and TPv3 on DEV_EXTRAP_DEPTH
    for dtag, d_comp in (("TPV2", comp_v2), ("TPV3", comp_v3)):
        al = aligns[f"{dtag}_R6"]
        pr, pc = al["reach"]["best_perm"], al["cont"]["best_perm"]
        pr_t, pc_t = torch.tensor(pr, dtype=torch.long), torch.tensor(pc, dtype=torch.long)
        ar = torch.tensor(al["reach"]["primitive_pos_scale"], dtype=torch.float32).view(1, 4, 1, 1)
        ac = torch.tensor(al["cont"]["primitive_pos_scale"], dtype=torch.float32).view(1, 4, 1, 1)
        ad_t5 = cs34.BoundedMLPSeamBridge(28, 64)
        ad_t5.load_state_dict(saved_ads[f"{dtag}_R6_T5_mlp"])
        ad_t5.eval()

        for rd in (2, 6, 8):
            def _t2_rd(b, ids, co=d_comp, nr=rd, prt=pr_t, pct=pc_t, a_r=ar, a_c=ac):
                w = co.prepare_world(b, ids)
                tr, tc, mu = co.compose_rounds(w, nr)
                g = cm.rl.build_epistemic_graph(b)
                tn, te = cm.recompute_seam_derived(w, tr[:, prt] * a_r, tc[:, pct] * a_c, mu, g)
                return cm.run_e1_recipient_from_seam(e1, b, g, tn, te, rounds=6)

            p2, d2, _ = cm.predict_from_forward(dev_depth, _t2_rd)
            rec_sweep[f"{dtag}_T2_Rdon{rd}_Rrec6"] = cm.score_predictions(dev_depth, p2, d2)["overall"]["root_exact_all"]

            def _t5_rd(b, ids, co=d_comp, nr=rd, p_r=pr, p_c=pc, ad=ad_t5):
                w = co.prepare_world(b, ids)
                tr, tc, mu = co.compose_rounds(w, nr)
                g = cm.rl.build_epistemic_graph(b)
                tn, te = cm.recompute_seam_derived(w, tr, tc, mu, g)
                tn, te = cm.gather_seam_channels(tn, te, p_r, p_c)
                tn_a, te_a = ad(tn, te, g)
                return cm.run_e1_recipient_from_seam(e1, b, g, tn_a, te_a, rounds=6)

            p5, d5, _ = cm.predict_from_forward(dev_depth, _t5_rd)
            rec_sweep[f"{dtag}_T5_Rdon{rd}_Rrec6"] = cm.score_predictions(dev_depth, p5, d5)["overall"]["root_exact_all"]

    # 3. CS-05 §10.3: Disconnected-Entity Distractor Invariance (+4 isolated entities on 64 DEV_IN roots)
    sub_inv = dev_in[:64]
    sub_inv_plus4 = []
    for it in sub_inv:
        it2 = copy.deepcopy(it)
        it2["n_ent"] = min(63, int(it2["n_ent"]) + 4)
        sub_inv_plus4.append(it2)

    distractor_inv = {}

    def _run_arms_for_inv():
        al2, al3 = aligns["TPV2_R6"], aligns["TPV3_R6"]
        ad2_t5 = cs34.BoundedMLPSeamBridge(28, 64); ad2_t5.load_state_dict(saved_ads["TPV2_R6_T5_mlp"]); ad2_t5.eval()
        ad3_t5 = cs34.BoundedMLPSeamBridge(28, 64); ad3_t5.load_state_dict(saved_ads["TPV3_R6_T5_mlp"]); ad3_t5.eval()
        return {
            "S0_native": lambda b, ids: cm.run_e1_recipient_from_seam(e1, b, cm.rl.build_epistemic_graph(b), *cm.recompute_seam_derived(comp_e1.prepare_world(b, ids), *comp_e1.compose_rounds(comp_e1.prepare_world(b, ids), 2), cm.rl.build_epistemic_graph(b))),
            "TPV2_R6_T2": lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *cm.recompute_seam_derived(w, comp_v2.compose_rounds(w, 6)[0][:, torch.tensor(al2["reach"]["best_perm"])] * torch.tensor(al2["reach"]["primitive_pos_scale"]).view(1,4,1,1), comp_v2.compose_rounds(w, 6)[1][:, torch.tensor(al2["cont"]["best_perm"])] * torch.tensor(al2["cont"]["primitive_pos_scale"]).view(1,4,1,1), comp_v2.compose_rounds(w, 6)[2], g)))(comp_v2.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)),
            "TPV3_R6_T2": lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *cm.recompute_seam_derived(w, comp_v3.compose_rounds(w, 6)[0][:, torch.tensor(al3["reach"]["best_perm"])] * torch.tensor(al3["reach"]["primitive_pos_scale"]).view(1,4,1,1), comp_v3.compose_rounds(w, 6)[1][:, torch.tensor(al3["cont"]["best_perm"])] * torch.tensor(al3["cont"]["primitive_pos_scale"]).view(1,4,1,1), comp_v3.compose_rounds(w, 6)[2], g)))(comp_v3.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)),
            "TPV2_R6_T5": lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *ad2_t5(*cm.gather_seam_channels(*cm.recompute_seam_derived(w, *comp_v2.compose_rounds(w, 6), g), al2["reach"]["best_perm"], al2["cont"]["best_perm"]), g)))(comp_v2.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)),
            "TPV3_R6_T5": lambda b, ids: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *ad3_t5(*cm.gather_seam_channels(*cm.recompute_seam_derived(w, *comp_v3.compose_rounds(w, 6), g), al3["reach"]["best_perm"], al3["cont"]["best_perm"]), g)))(comp_v3.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)),
        }

    # Test with shared U on base vs +4 entities cleanly
    gen_inv = torch.Generator().manual_seed(cm.EVAL_SEED)
    b_base = cm.abi.collate(sub_inv[:32], device="cpu", include_targets=False)
    ids_base = cm.abi.make_ids(b_base, gen_inv, device="cpu")
    b_plus4 = cm.abi.collate(sub_inv_plus4[:32], device="cpu", include_targets=False)
    ids_plus4 = cm.abi.make_ids(b_plus4, torch.Generator().manual_seed(cm.EVAL_SEED + 77), device="cpu")
    ids_plus4[:, : ids_base.shape[1], :] = ids_base
    for aname, fn in _run_arms_for_inv().items():
        with torch.no_grad():
            o1 = fn(b_base, ids_base)
            o2 = fn(b_plus4, ids_plus4)
            mx = cm.max_logit_diff(
                [{k: o1[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}],
                [{k: o2[k].numpy() for k in ("clause", "perm", "fq", "q_conflict", "c_conflict")}],
            )
            flips = int((o1["fq"].argmax(-1) != o2["fq"].argmax(-1)).sum().item() + (o1["clause"].argmax(-1) != o2["clause"].argmax(-1)).sum().item())
        distractor_inv[aname] = {"plus4_distractor_max_logit_diff": round(mx, 6), "plus4_arg_flips": flips}

    # 4. CS-05 §10.4: Generate & Evaluate Locked Prospective Fresh Structural Families (DEV_FRESH)
    fresh_tune = generate_fresh_split("FRESH_DEV_TUNE", n_families=32, seed=2026120501)
    dev_fresh = generate_fresh_split("DEV_FRESH", n_families=128, seed=2026120502)
    fresh_dir = out_dir / "fresh_families"
    fresh_dir.mkdir(parents=True, exist_ok=True)
    torch.save({"FRESH_DEV_TUNE": fresh_tune, "DEV_FRESH": dev_fresh}, fresh_dir / "fresh_splits.pt")

    # Record exposure ledger strictly honoring FRESH-DEVELOPMENTAL-FAMILY-CONTRACT.md
    exp_entry = {
        "timestamp_utc": dt.datetime.now(dt.timezone.utc).isoformat(),
        "split": "DEV_FRESH",
        "n_families": 128,
        "n_roots": len(dev_fresh),
        "seed": 2026120502,
        "exposure_status": "UNTOUCHED_SINGLE_EVALUATION_ON_FROZEN_ARTIFACTS",
        "structures": ["DIAMOND_CYCLE_d4_7", "GATED_DECOY_d4_6", "MULTI_INTERACTION_J4_N16_44"],
    }
    cm.tu.append_jsonl(cm.RUN_ROOT / "EXPOSURE-LEDGER.jsonl", exp_entry)

    # Evaluate frozen native S0 and key arms ONCE untouched on DEV_FRESH
    p_fresh_s0, d_fresh_s0, _ = cm.predict_from_forward(dev_fresh, lambda b, ids: e1(b, ids))
    sc_fresh_s0 = cm.score_predictions(dev_fresh, p_fresh_s0, d_fresh_s0)

    fresh_eval = {
        "S0_native": {
            "overall": sc_fresh_s0["overall"],
            "by_module_root_exact": {m: round(sc_fresh_s0["by_module"][m]["root_exact_all"], 4) for m in sc_fresh_s0["by_module"]},
            "ms_per_root": d_fresh_s0["ms_per_root"],
        }
    }

    # Build clean evaluation forward wrappers for frozen CS-04 configurations on DEV_FRESH
    def _eval_fresh(label: str, fwd_fn) -> None:
        pf, df, _ = cm.predict_from_forward(dev_fresh, fwd_fn)
        scf = cm.score_predictions(dev_fresh, pf, df)
        cif = cm.paired_family_bootstrap(dev_fresh, pf, p_fresh_s0, margin_pp=2.0, n_boot=1000)
        fresh_eval[label] = {
            "overall": scf["overall"],
            "by_module_root_exact": {m: round(scf["by_module"][m]["root_exact_all"], 4) for m in scf["by_module"]},
            "paired_ci_vs_native": cif,
            "ms_per_root": df["ms_per_root"],
            "ties": df["total_ties"],
        }
        print(f"  DEV_FRESH {label:28s}: root_exact_all={scf['overall']['root_exact_all']:.4f} fq={scf['overall']['fq_acc']:.4f} delta_pp={cif['delta_pp']}")

    # S1 zero & full TPv2 / TPv3 native standalone comparators
    _eval_fresh("S1_zero_seam", lambda b, ids: (lambda g: cm.run_e1_recipient_from_seam(e1, b, g, torch.zeros(g["nf"].shape[0], g["n_cur"], 67), torch.zeros(g["nf"].shape[0], g["n_cur"], g["n_cur"], 26)))(cm.rl.build_epistemic_graph(b)))
    _eval_fresh("TPV2_standalone_R6", lambda b, ids: models["tpv2_full"](b, ids))
    _eval_fresh("TPV3_standalone_R6", lambda b, ids: models["tpv3_full"](b, ids))

    for dtag, d_comp in (("TPV2_R6", comp_v2), ("TPV3_R6", comp_v3)):
        al = aligns[dtag]
        pr, pc = al["reach"]["best_perm"], al["cont"]["best_perm"]
        pr_t, pc_t = torch.tensor(pr, dtype=torch.long), torch.tensor(pc, dtype=torch.long)
        ar = torch.tensor(al["reach"]["primitive_pos_scale"], dtype=torch.float32).view(1, 4, 1, 1)
        ac = torch.tensor(al["cont"]["primitive_pos_scale"], dtype=torch.float32).view(1, 4, 1, 1)

        _eval_fresh(f"{dtag}_T0_identity", lambda b, ids, co=d_comp: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *cm.recompute_seam_derived(w, *co.compose_rounds(w, 6), g)))(co.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)))
        _eval_fresh(f"{dtag}_T1_perm", lambda b, ids, co=d_comp, p_r=pr, p_c=pc: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *cm.gather_seam_channels(*cm.recompute_seam_derived(w, *co.compose_rounds(w, 6), g), p_r, p_c)))(co.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)))
        def _t2_fresh(b, ids, co=d_comp, prt=pr_t, pct=pc_t, a_r=ar, a_c=ac):
            w = co.prepare_world(b, ids)
            tr, tc, mu = co.compose_rounds(w, 6)
            g = cm.rl.build_epistemic_graph(b)
            tn, te = cm.recompute_seam_derived(w, tr[:, prt] * a_r, tc[:, pct] * a_c, mu, g)
            return cm.run_e1_recipient_from_seam(e1, b, g, tn, te)

        _eval_fresh(f"{dtag}_T2_perm_scale", _t2_fresh)

        ad4_r = cs34.BlockLinearSeamAdapter(); ad4_r.load_state_dict(saved_ads[f"{dtag}_T4_ridge"]); ad4_r.eval()
        _eval_fresh(f"{dtag}_T4_ridge", lambda b, ids, co=d_comp, p_r=pr, p_c=pc, ad=ad4_r: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *ad(*cm.gather_seam_channels(*cm.recompute_seam_derived(w, *co.compose_rounds(w, 6), g), p_r, p_c), g)))(co.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)))

        ad5 = cs34.BoundedMLPSeamBridge(28, 64); ad5.load_state_dict(saved_ads[f"{dtag}_T5_mlp"]); ad5.eval()
        _eval_fresh(f"{dtag}_T5_mlp", lambda b, ids, co=d_comp, p_r=pr, p_c=pc, ad=ad5: (lambda w, g: cm.run_e1_recipient_from_seam(e1, b, g, *ad(*cm.gather_seam_channels(*cm.recompute_seam_derived(w, *co.compose_rounds(w, 6), g), p_r, p_c), g)))(co.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)))

        e1_loc = copy.deepcopy(e1)
        e1_loc.node_in.load_state_dict(saved_ads[f"{dtag}_T6_e1_local"]["node_in"])
        e1_loc.edge_in.load_state_dict(saved_ads[f"{dtag}_T6_e1_local"]["edge_in"])
        e1_loc.eval()
        _eval_fresh(f"{dtag}_T6_local", lambda b, ids, co=d_comp, p_r=pr, p_c=pc, rec=e1_loc: (lambda w, g: cm.run_e1_recipient_from_seam(rec, b, g, *cm.gather_seam_channels(*cm.recompute_seam_derived(w, *co.compose_rounds(w, 6), g), p_r, p_c)))(co.prepare_world(b, ids), cm.rl.build_epistemic_graph(b)))

    # Public-only T5 control on DEV_FRESH
    ad_pub = cs34.BoundedMLPSeamBridge(39, 64); ad_pub.load_state_dict(saved_ads["CTRL_PublicOnly_T5"]); ad_pub.eval()
    def _pub_fresh(b, ids):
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
        tn_a, te_a = ad_pub(tn, torch.zeros(B, N, N, 26), g)
        return cm.run_e1_recipient_from_seam(e1, b, g, tn_a, te_a)

    _eval_fresh("CTRL_PublicOnly_T5_mlp", _pub_fresh)

    res_rec = rt.finish({"fresh_roots": len(dev_fresh)})
    out_payload = {
        "dynamical_intertwining": dyn_comms,
        "recurrence_horizon_sweep_depth5_6": rec_sweep,
        "disconnected_entity_plus4_invariance": distractor_inv,
        "dev_fresh_results": fresh_eval,
        "resource": res_rec,
    }
    (out_dir / "cs05_results.json").write_text(json.dumps(out_payload, indent=2), encoding="utf-8")
    print("CS05 DONE | cpu_s:", res_rec["cpu_s"], "| peak_rss_mib:", res_rec["peak_rss_mib"])


if __name__ == "__main__":
    main()
