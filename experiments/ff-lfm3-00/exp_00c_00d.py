"""Experiments 00C & 00D: Item-conditioned candidate competition and UB-48 moving-anchor teaching."""
import random
import time
from collections import defaultdict

import numpy as np
import torch
from torch import nn

from common import (
    ARTIFACTS_DIR,
    classification_metrics,
    ensure_dirs,
    eval_linear_probe,
    fit_linear_probe,
    stable_seed,
    write_json,
)
from extractor import CHECKPOINT_NAMES, LFM3Extractor

FORMS = ("original", "contains", "passive")
ANCHORS_TAUGHT = (0, 9, 80)
ANCHORS_HELDOUT = (17, 90)
ALL_ANCHORS = (0, 9, 80, 17, 90)
GOAL = 1

ROLE_NAMES = [
    "valid_outgoing",
    "reversed_terminal",
    "incoming_goal_trap",
    "entity0_decoy",
    "distractor",
]

# Disjoint non-anchor pools for TRAIN vs EVAL so no nuisance/target pair overlaps splits.
TRAIN_NON_ANCHOR_POOL = [2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16]
EVAL_NON_ANCHOR_POOL = [20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35]
assert set(TRAIN_NON_ANCHOR_POOL).isdisjoint(EVAL_NON_ANCHOR_POOL)
assert set(TRAIN_NON_ANCHOR_POOL).isdisjoint({0, 1, *ALL_ANCHORS})
assert set(EVAL_NON_ANCHOR_POOL).isdisjoint({0, 1, *ALL_ANCHORS})


def render_premise(a: int, b: int, form: str) -> str:
    if form == "original":
        return f"Entity{a} is immediately inside Entity{b}."
    if form == "contains":
        return f"Entity{b} immediately contains Entity{a}."
    if form == "passive":
        return f"Entity{a} is immediately contained by Entity{b}."
    raise ValueError(form)


def render_question(anchor: int) -> str:
    return f"Which premise gives the immediate container of Entity{anchor}? The goal is Entity{GOAL}."


def format_candidate(premise: str, question: str, order: str) -> str:
    if order == "P_first":
        return f"Premise: {premise}\nQuestion: {question}\nAnswer:"
    if order == "Q_first":
        return f"Question: {question}\nPremise: {premise}\nAnswer:"
    raise ValueError(order)


def build_menu_family(split: str, fam_idx: int, anchor: int, n_premises: int, condition: str):
    """Build one paired (CONTINUE, STOP) counterfactual family with trap, edit, and Entity0 decoy."""
    pool = TRAIN_NON_ANCHOR_POOL if split == "TRAIN" else EVAL_NON_ANCHOR_POOL
    rng = random.Random(stable_seed("ff_lfm3_00cd_fam", split, fam_idx, n_premises))

    other = rng.choice(pool)
    decoy_src = 0
    decoy_dst = rng.choice([x for x in pool if x != other])

    trap_slot = fam_idx % n_premises
    edit_slot = (trap_slot + 1 + (fam_idx // n_premises)) % n_premises
    if edit_slot == trap_slot:
        edit_slot = (edit_slot + 1) % n_premises

    decoy_slot = None
    if anchor != 0:
        decoy_slot = (edit_slot + 1 + (fam_idx % 3)) % n_premises
        while decoy_slot in (trap_slot, edit_slot):
            decoy_slot = (decoy_slot + 1) % n_premises

    # Distinct nuisance pairs from split pool (never touching anchor, 0, or 1).
    all_pairs = [(u, v) for u in pool for v in pool if u != v]
    rng.shuffle(all_pairs)

    if condition == "mixed":
        slot_forms = [FORMS[(fam_idx + s) % 3] for s in range(n_premises)]
        random.Random(stable_seed("ff_lfm3_00cd_forms", split, fam_idx, n_premises)).shuffle(slot_forms)
    else:
        assert condition in FORMS
        slot_forms = [condition] * n_premises

    menus = {}
    for state in ("CONTINUE", "STOP"):
        nuisance_iter = iter(all_pairs)
        candidates = []
        for s in range(n_premises):
            if s == trap_slot:
                a, b, role = GOAL, anchor, 2  # incoming_goal_trap
            elif s == edit_slot:
                if state == "CONTINUE":
                    a, b, role = anchor, other, 0  # valid_outgoing
                else:
                    a, b, role = other, anchor, 1  # reversed_terminal
            elif decoy_slot is not None and s == decoy_slot:
                a, b, role = decoy_src, decoy_dst, 3  # entity0_decoy
            else:
                a, b = next(nuisance_iter)
                role = 4  # distractor
            candidates.append(
                {
                    "slot": s,
                    "a": a,
                    "b": b,
                    "form": slot_forms[s],
                    "role": role,
                    "premise": render_premise(a, b, slot_forms[s]),
                }
            )
        target = edit_slot if state == "CONTINUE" else n_premises
        menus[state] = {
            "family_id": f"{split}:M{n_premises}:F{fam_idx:03d}:A{anchor}",
            "family_idx": fam_idx,
            "anchor": anchor,
            "n_premises": n_premises,
            "condition": condition,
            "state": state,
            "question": render_question(anchor),
            "candidates": candidates,
            "target": target,
            "edit_slot": edit_slot,
            "trap_slot": trap_slot,
            "decoy_slot": decoy_slot,
        }
    return menus


class LinearSelector(nn.Module):
    def __init__(self, dim: int = 2048):
        super().__init__()
        self.proj = nn.Linear(dim, 1)
        self.stop_bias = nn.Parameter(torch.zeros(()))

    def forward(self, x):
        return self.proj(x).squeeze(-1)


class MLPSelector(nn.Module):
    def __init__(self, dim: int = 2048, hidden: int = 64):
        super().__init__()
        self.net = nn.Sequential(
            nn.Linear(dim, hidden),
            nn.GELU(),
            nn.Dropout(0.1),
            nn.Linear(hidden, 1),
        )
        self.stop_bias = nn.Parameter(torch.zeros(()))

    def forward(self, x):
        return self.net(x).squeeze(-1)


def _train_selector_arm(
    arch: str,
    arm: str,
    train_menus_by_anchor_form: dict,
    feat_matrix: np.ndarray,
    updates: int = 1500,
    batch_menus: int = 32,
    seed: int = 20261116,
):
    """Train one selector arm under an exact matched update budget and TRAIN-only z-score scaler."""
    # Collect ONLY the feature IDs actually exposed during this arm's training for z-score scaling!
    exposed_anchors = (0,) if arm == "FIXED_ANCHOR" else ANCHORS_TAUGHT
    train_menus = []
    for a in exposed_anchors:
        for form in FORMS:
            train_menus.extend(train_menus_by_anchor_form[(a, form)])

    exposed_fids = sorted({c["fid"] for m in train_menus for c in m["candidates"]})
    raw_exposed = feat_matrix[exposed_fids].astype(np.float64)
    mean = raw_exposed.mean(axis=0, dtype=np.float64).astype(np.float32)
    std = np.maximum(raw_exposed.std(axis=0, dtype=np.float64), 1e-5).astype(np.float32)

    x_gpu = torch.as_tensor((feat_matrix - mean) / std, dtype=torch.float32, device="cuda")

    torch.manual_seed(seed)
    model = (LinearSelector() if arch == "linear" else MLPSelector()).to("cuda")
    n_params = sum(p.numel() for p in model.parameters())
    opt = torch.optim.AdamW(model.parameters(), lr=1e-3, weight_decay=1e-2)

    # Prebuild deterministic balanced batch schedule of (family_idx, state, form, anchor).
    rng = random.Random(stable_seed("ff_lfm3_00cd_sched", seed))
    all_pairs = []
    # Pair by (family_idx, state, form) across both arms so step count & family exposure match exactly!
    base_items = [(fam_i, state, form) for fam_i in range(240) for state in ("CONTINUE", "STOP") for form in FORMS]

    menu_fids = []
    menu_targets = []
    for step in range(updates):
        picks = rng.sample(base_items, batch_menus)
        fids_b = []
        tgts_b = []
        for fam_i, state, form in picks:
            if arm == "FIXED_ANCHOR":
                anchor = 0
            else:
                anchor = ANCHORS_TAUGHT[(fam_i + step) % len(ANCHORS_TAUGHT)]
            # Lookup corresponding menu (two states per family in list)
            state_idx = 0 if state == "CONTINUE" else 1
            m = train_menus_by_anchor_form[(anchor, form)][2 * fam_i + state_idx]
            assert m["family_idx"] == fam_i and m["state"] == state
            fids_b.append([c["fid"] for c in m["candidates"]])
            tgts_b.append(m["target"])
        menu_fids.append(fids_b)
        menu_targets.append(tgts_b)

    fids_tensor = torch.tensor(menu_fids, dtype=torch.long, device="cuda")
    tgts_tensor = torch.tensor(menu_targets, dtype=torch.long, device="cuda")

    t0 = time.perf_counter()
    model.train()
    last_loss = 0.0
    for step in range(updates):
        opt.zero_grad(set_to_none=True)
        b_fids = fids_tensor[step]  # (B, 12)
        b_x = x_gpu[b_fids.reshape(-1)]  # (B*12, 2048)
        scores = model(b_x).reshape(batch_menus, 12)
        logits = torch.cat([scores, model.stop_bias.expand(batch_menus, 1)], dim=1)
        loss = nn.functional.cross_entropy(logits, tgts_tensor[step])
        assert torch.isfinite(loss)
        loss.backward()
        opt.step()
        last_loss = float(loss.detach())
    torch.cuda.synchronize()
    train_seconds = time.perf_counter() - t0

    model.eval()
    return model, mean, std, {
        "arch": arch,
        "arm": arm,
        "parameters": n_params,
        "updates": updates,
        "batch_menus": batch_menus,
        "final_loss": last_loss,
        "train_seconds": train_seconds,
    }


def _evaluate_menus(model, mean: np.ndarray, std: np.ndarray, feat_matrix: np.ndarray, menus: list[dict]):
    """Evaluate ranking accuracy separately from STOP/CONTINUE switching and Entity0 decoy rate."""
    x_gpu = torch.as_tensor((feat_matrix - mean) / std, dtype=torch.float32, device="cuda")
    stop_val = float(model.stop_bias.detach().cpu())

    n_premises = menus[0]["n_premises"]
    fids = np.asarray([[c["fid"] for c in m["candidates"]] for m in menus], dtype=np.int64)
    with torch.inference_mode():
        flat_x = x_gpu[torch.as_tensor(fids.reshape(-1), dtype=torch.long, device="cuda")]
        cand_scores = model(flat_x).reshape(len(menus), n_premises).cpu().numpy()

    logits = np.concatenate([cand_scores, np.full((len(menus), 1), stop_val, dtype=np.float32)], axis=1)
    choices = logits.argmax(axis=1)

    by_family = defaultdict(dict)
    cont_rank_ok = 0
    cont_total = 0
    cont_full_ok = 0
    stop_full_ok = 0
    stop_total = 0
    decoy_picks = 0
    trap_picks = 0

    for m, sc, ch in zip(menus, cand_scores, choices):
        ch = int(ch)
        if m["state"] == "CONTINUE":
            cont_total += 1
            cont_rank_ok += int(int(np.argmax(sc)) == m["edit_slot"])
            cont_full_ok += int(ch == m["target"])
        else:
            stop_total += 1
            stop_full_ok += int(ch == m["target"])
        if m["decoy_slot"] is not None and ch == m["decoy_slot"]:
            decoy_picks += 1
        if ch == m["trap_slot"]:
            trap_picks += 1
        by_family[m["family_idx"]][m["state"]] = (ch == m["target"])

    paired_ok = sum(1 for v in by_family.values() if v.get("CONTINUE") and v.get("STOP"))
    n_fam = len(by_family)
    return {
        "families": n_fam,
        "paired_both_correct": int(paired_ok),
        "paired_rate": float(paired_ok / n_fam),
        "continue_ranking_acc": float(cont_rank_ok / cont_total),
        "continue_with_stop_acc": float(cont_full_ok / cont_total),
        "stop_acc": float(stop_full_ok / stop_total),
        "entity0_decoy_selections": int(decoy_picks),
        "goal_trap_selections": int(trap_picks),
    }


def main():
    ensure_dirs()

    # Build TRAIN families (240 families x 3 anchors x 3 forms x 2 states = 4,320 menus).
    train_menus_by_af = {}
    for a in ANCHORS_TAUGHT:
        for form in FORMS:
            lst = []
            for fam_i in range(240):
                ms = build_menu_family("TRAIN", fam_i, a, 12, form)
                lst.extend([ms["CONTINUE"], ms["STOP"]])
            train_menus_by_af[(a, form)] = lst

    # Build EVAL panels: 60 families x 5 anchors x {original M=12, mixed M=12, mixed M=24}.
    eval_panels = {}
    for a in ALL_ANCHORS:
        for cond, m_size in [("original", 12), ("mixed", 12), ("mixed_24", 24)]:
            real_cond = "mixed" if cond == "mixed_24" else cond
            lst = []
            for fam_i in range(60):
                ms = build_menu_family("EVAL", fam_i, a, m_size, real_cond)
                lst.extend([ms["CONTINUE"], ms["STOP"]])
            eval_panels[(a, cond)] = lst

    # Collect unique (premise, question) texts for BOTH P_first and Q_first.
    all_menus = [m for lst in train_menus_by_af.values() for m in lst] + [
        m for lst in eval_panels.values() for m in lst
    ]

    unique_texts = {}
    texts_list = []
    cand_text_ids = {"P_first": {}, "Q_first": {}}

    for order in ("P_first", "Q_first"):
        for m in all_menus:
            q = m["question"]
            for c in m["candidates"]:
                key = (c["premise"], q)
                if key not in cand_text_ids[order]:
                    prompt = format_candidate(c["premise"], q, order)
                    if prompt not in unique_texts:
                        unique_texts[prompt] = len(texts_list)
                        texts_list.append(prompt)
                    cand_text_ids[order][key] = unique_texts[prompt]

    ext = LFM3Extractor(device="cuda")
    res = ext.extract_unique(texts_list, batch_size=16, max_tokens=256)
    print(
        f"00CD_EXTRACTED unique_texts={len(texts_list)} extract_sec={res['extract_seconds']:.2f} "
        f"peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    # 00C: UB-14/27 5-role linear diagnostic probe comparing P_first vs Q_first across checkpoints.
    def _collect_role_samples(menus_list, order: str):
        # Deduplicate by (fid, role) so identical nuisance pairs don't skew class balance.
        seen = set()
        fids = []
        roles = []
        for m in menus_list:
            q = m["question"]
            for c in m["candidates"]:
                fid = cand_text_ids[order][(c["premise"], q)]
                if (fid, c["role"]) not in seen:
                    seen.add((fid, c["role"]))
                    fids.append(fid)
                    roles.append(c["role"])
        return np.asarray(fids, dtype=np.int64), np.asarray(roles, dtype=np.int64)

    train_all_menus = [m for lst in train_menus_by_af.values() for m in lst]
    eval_held_menus = [
        m for a in ANCHORS_HELDOUT for m in eval_panels[(a, "mixed")]
    ]
    eval_taught_menus = [
        m for a in ANCHORS_TAUGHT for m in eval_panels[(a, "mixed")]
    ]

    probe_00c = {}
    for order in ("P_first", "Q_first"):
        tr_fids, tr_roles = _collect_role_samples(train_all_menus, order)
        ev_t_fids, ev_t_roles = _collect_role_samples(eval_taught_menus, order)
        ev_h_fids, ev_h_roles = _collect_role_samples(eval_held_menus, order)
        probe_00c[order] = {}
        for ckpt_idx, ckpt_name in enumerate(CHECKPOINT_NAMES):
            c_i = CHECKPOINT_NAMES.index(ckpt_name)
            p5 = fit_linear_probe(res["final_token"][tr_fids, c_i, :], tr_roles, c_reg=1.0, balanced=True)
            pt, _, _ = eval_linear_probe(p5, res["final_token"][ev_t_fids, c_i, :])
            ph, _, _ = eval_linear_probe(p5, res["final_token"][ev_h_fids, c_i, :])
            probe_00c[order][ckpt_name] = {
                "train_n": int(len(tr_roles)),
                "train_acc": p5["train_acc"],
                "eval_taught_anchors_acc": classification_metrics(ev_t_roles, pt, 5)["accuracy"],
                "eval_heldout_anchors_acc": classification_metrics(ev_h_roles, ph, 5)["accuracy"],
                "eval_heldout_per_role_recall": classification_metrics(ev_h_roles, ph, 5)["per_class_recall"],
            }

    # Select final_norm (and also benchmark L15_global, which peaked on 00B paraphrase/semantic transfer).
    def _run_00d_for_layer(ckpt_name: str):
        c_idx = CHECKPOINT_NAMES.index(ckpt_name)
        layer_res = {}
        for order in ("P_first", "Q_first"):
            for m in all_menus:
                q = m["question"]
                for c in m["candidates"]:
                    c["fid"] = cand_text_ids[order][(c["premise"], q)]

            feat_mat = res["final_token"][:, c_idx, :]
            layer_res[order] = {}
            for arch in ("linear", "mlp"):
                layer_res[order][arch] = {}
                for arm in ("FIXED_ANCHOR", "MOVING_ANCHOR"):
                    model, mean, std, train_info = _train_selector_arm(
                        arch=arch,
                        arm=arm,
                        train_menus_by_anchor_form=train_menus_by_af,
                        feat_matrix=feat_mat,
                        updates=1500,
                        batch_menus=32,
                        seed=20261116,
                    )
                    panels_out = {}
                    for a in ALL_ANCHORS:
                        for cond in ("original", "mixed", "mixed_24"):
                            key = f"Entity{a}|{cond}"
                            panels_out[key] = _evaluate_menus(
                                model, mean, std, feat_mat, eval_panels[(a, cond)]
                            )
                    layer_res[order][arch][arm] = {
                        "train": train_info,
                        "panels": panels_out,
                    }
        return layer_res

    results_00d = _run_00d_for_layer("final_norm")
    results_00d_l15 = _run_00d_for_layer("L15_global")

    out = {
        "counts": {
            "train_families": 240,
            "eval_families_per_anchor": 60,
            "taught_anchors": list(ANCHORS_TAUGHT),
            "heldout_anchors": list(ANCHORS_HELDOUT),
            "unique_candidate_texts": len(texts_list),
            "extract_seconds": res["extract_seconds"],
            "peak_cuda_bytes": res["peak_cuda_bytes"],
        },
        "probe_00c_5role": probe_00c,
        "results_00d": results_00d,
        "results_00d_L15_global": results_00d_l15,
    }
    write_json(ARTIFACTS_DIR / "results_00cd.json", out)

    print("=== 00C 5-ROLE DIAGNOSTIC PROBE ===")
    for order in ("P_first", "Q_first"):
        for ckpt_name, v in probe_00c[order].items():
            print(
                f"  {order:7s} {ckpt_name:11s} | train={v['train_acc']:.1%} "
                f"taught={v['eval_taught_anchors_acc']:.1%} heldout={v['eval_heldout_anchors_acc']:.1%}"
            )
    print("=== 00D MOVING-ANCHOR VS FIXED-ANCHOR (mixed M=12 & M=24) ===")
    for order in ("P_first", "Q_first"):
        for arch in ("linear", "mlp"):
            for arm in ("FIXED_ANCHOR", "MOVING_ANCHOR"):
                p = results_00d[order][arch][arm]["panels"]
                e0 = p["Entity0|mixed"]
                e17 = p["Entity17|mixed"]
                e90 = p["Entity90|mixed"]
                e17_24 = p["Entity17|mixed_24"]
                print(
                    f"  {order:7s} {arch:6s} {arm:13s} | E0={e0['paired_both_correct']}/60 "
                    f"| E17={e17['paired_both_correct']}/60 (rank={e17['continue_ranking_acc']:.1%}, decoy={e17['entity0_decoy_selections']}) "
                    f"| E90={e90['paired_both_correct']}/60 (rank={e90['continue_ranking_acc']:.1%}, decoy={e90['entity0_decoy_selections']}) "
                    f"| E17_M24={e17_24['paired_both_correct']}/60"
                )
    print("RESULTS_00CD_WRITTEN")


if __name__ == "__main__":
    main()
