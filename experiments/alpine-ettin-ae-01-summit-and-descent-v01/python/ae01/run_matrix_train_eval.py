"""A1/A2/A3 Multi-seed training and AE-DEV / AE-SELECT evaluation runner for AE-01.

Respects `contracts/RESOURCE-AND-CUSTODY-PLAN.json`:
- Never touches `confirm_custody` (`assert_non_confirm_path`).
- Saves checkpoints + AE_CAPSULE_V1 bundles to `D:\\Kinetic-Kammi\\Research-Banks\\AE-01\\checkpoints`.
- Supports resuming cleanly from saved checkpoints if re-invoked.
"""

from __future__ import annotations

import argparse
import copy
import hashlib
import json
import os
import random
import sys
import time
from dataclasses import asdict
from pathlib import Path
from typing import Any, Dict, List, Mapping, Optional, Sequence, Tuple

import torch

PKG_ROOT = Path(__file__).resolve().parent.parent
EXP_ROOT = PKG_ROOT.parent
BANK_ROOT = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-01")
CKPT_DIR = BANK_ROOT / "checkpoints"
POP_DIR = BANK_ROOT / "populations"

if str(PKG_ROOT) not in sys.path:
    sys.path.insert(0, str(PKG_ROOT))

from ae01.capsule_io import DEFAULT_DEV_HMAC_KEY, decode_capsule, write_capsule_file  # noqa: E402
from ae01.metrics_and_train import (  # noqa: E402
    TrainConfig,
    evaluate_specimen,
    get_peak_rss_mib,
    paired_episode_bootstrap,
    precollate_dataset,
    train_specimen,
)
from ae01.specimens import SpecimenConfig, build_specimen  # noqa: E402
from ae01.vocab_and_encoding import AE01Vocabulary, assert_non_confirm_path  # noqa: E402

PRIMARY_SEEDS = [20261207, 20261208, 20261209]


def load_jsonl(path: Path) -> List[Dict[str, Any]]:
    assert_non_confirm_path(path)
    with open(path, "r", encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


def build_run_catalog(phase: str) -> List[Dict[str, Any]]:
    runs: List[Dict[str, Any]] = []
    if phase in ("primary", "all"):
        primary_specs = [
            ("S1_MLP", "STANDARD", 64, 1, "soft_sink", "none", "D0_RAW"),
            ("S1_GRU", "STANDARD", 64, 4, "soft_sink", "none", "D0_RAW"),
            ("S2_CMM", "STANDARD", 64, 4, "soft_sink", "none", "D0_RAW"),
            ("S3_FPI", "S3-ADAPTIVE", 64, 4, "soft_sink", "none", "D0_RAW"),
            ("S3_FPI", "S3-GUARDED", 64, 4, "soft_sink", "none", "D0_RAW"),
            ("S3_SEAM", "STANDARD", 64, 4, "soft_sink", "none", "D0_RAW"),
            ("S4_PLASTIC_CTM", "S4-ADAPTIVE", 64, 4, "soft_sink", "none", "D0_RAW"),
            ("S4_PLASTIC_CTM", "S4-GUARDED", 64, 4, "soft_sink", "none", "D0_RAW"),
        ]
        for fam, ctrl, w, t, sink, smode, dmode in primary_specs:
            for seed in PRIMARY_SEEDS:
                runs.append({
                    "run_id": f"{fam}__{ctrl}__W{w}_T{t}__{sink}__{smode}__{dmode}__s{seed}",
                    "group": "primary_3seed",
                    "family": fam,
                    "control": ctrl,
                    "width": w,
                    "T_ticks": t,
                    "sink_mode": sink,
                    "structural_mode": smode,
                    "diagnostic_mode": dmode,
                    "seed": seed,
                })

    if phase in ("controls", "all"):
        ctrl_specs = [
            # Within-family matched controls
            ("S2_CMM", "S2-MDISABLED", 64, 4, "soft_sink", "none", "D0_RAW", "within_control"),
            ("S2_CMM", "S2-FIXED", 64, 4, "soft_sink", "none", "D0_RAW", "within_control"),
            ("S2_CMM", "STANDARD", 64, 4, "explicit_noop", "none", "D0_RAW", "sink_control"),
            ("S3_FPI", "S3-FIXED", 64, 4, "soft_sink", "none", "D0_RAW", "within_control"),
            ("S3_FPI", "S3-ZERO", 64, 4, "soft_sink", "none", "D0_RAW", "within_control"),
            ("S4_PLASTIC_CTM", "S4-FIXED", 64, 4, "soft_sink", "none", "D0_RAW", "within_control"),
            ("S4_PLASTIC_CTM", "S4-NOSYNC", 64, 4, "soft_sink", "none", "D0_RAW", "within_control"),
            # Capacity ladder W32
            ("S1_GRU", "STANDARD", 32, 4, "soft_sink", "none", "D0_RAW", "capacity_w32"),
            ("S2_CMM", "STANDARD", 32, 4, "soft_sink", "none", "D0_RAW", "capacity_w32"),
            ("S3_FPI", "S3-GUARDED", 32, 4, "soft_sink", "none", "D0_RAW", "capacity_w32"),
            ("S4_PLASTIC_CTM", "S4-GUARDED", 32, 4, "soft_sink", "none", "D0_RAW", "capacity_w32"),
            # Tick depth ladder T in {1, 2, 8}
            ("S2_CMM", "STANDARD", 64, 1, "soft_sink", "none", "D0_RAW", "tick_ladder"),
            ("S2_CMM", "STANDARD", 64, 8, "soft_sink", "none", "D0_RAW", "tick_ladder"),
            ("S3_FPI", "S3-GUARDED", 64, 1, "soft_sink", "none", "D0_RAW", "tick_ladder"),
            ("S3_FPI", "S3-GUARDED", 64, 8, "soft_sink", "none", "D0_RAW", "tick_ladder"),
            ("S4_PLASTIC_CTM", "S4-GUARDED", 64, 1, "soft_sink", "none", "D0_RAW", "tick_ladder"),
            ("S4_PLASTIC_CTM", "S4-GUARDED", 64, 8, "soft_sink", "none", "D0_RAW", "tick_ladder"),
            # Targeted structural rescue + typed-hybrid D3 comparator
            ("S1_GRU", "STANDARD", 64, 4, "soft_sink", "typed_role_slots", "D0_RAW", "structural_rescue"),
            ("S2_CMM", "STANDARD", 64, 4, "soft_sink", "typed_role_slots", "D0_RAW", "structural_rescue"),
            ("S3_SEAM", "STANDARD", 64, 4, "soft_sink", "typed_role_slots", "D0_RAW", "structural_rescue"),
            ("S4_PLASTIC_CTM", "S4-GUARDED", 64, 4, "soft_sink", "typed_role_slots", "D0_RAW", "structural_rescue"),
            ("S2_CMM", "STANDARD", 64, 4, "soft_sink", "bilinear_interaction", "D0_RAW", "structural_rescue"),
            ("S2_CMM", "STANDARD", 64, 4, "soft_sink", "tp_binding", "D0_RAW", "structural_rescue"),
            ("S2_CMM", "STANDARD", 64, 4, "soft_sink", "none", "D3_TYPED_AST", "typed_hybrid_d3"),
            ("S3_FPI", "S3-GUARDED", 64, 4, "soft_sink", "none", "D3_TYPED_AST", "typed_hybrid_d3"),
        ]
        seed = PRIMARY_SEEDS[0]
        for fam, ctrl, w, t, sink, smode, dmode, grp in ctrl_specs:
            runs.append({
                "run_id": f"{fam}__{ctrl}__W{w}_T{t}__{sink}__{smode}__{dmode}__s{seed}",
                "group": grp,
                "family": fam,
                "control": ctrl,
                "width": w,
                "T_ticks": t,
                "sink_mode": sink,
                "structural_mode": smode,
                "diagnostic_mode": dmode,
                "seed": seed,
            })
    return runs


def make_support_control_episodes(
    episodes: Sequence[Mapping[str, Any]], variant: str, seed: int = 1337
) -> List[Dict[str, Any]]:
    rng = random.Random(seed)
    out: List[Dict[str, Any]] = []
    # Collect donor final_obs from other episodes for shuffled_correspondence
    donor_finals = [
        [ev.get("final_obs") for ev in ep.get("support_events", [])]
        for ep in episodes
    ]
    for i, ep in enumerate(episodes):
        ep_c = copy.deepcopy(dict(ep))
        sups = ep_c.get("support_events", [])
        if variant == "empty_support":
            ep_c["support_events"] = []
        elif variant == "withheld_feedback":
            for ev in sups:
                ev["source_authority"] = "WITHHELD"
                ev["final_obs"] = None
        elif variant == "shuffled_correspondence":
            donor = donor_finals[(i + 7) % len(donor_finals)]
            for idx, ev in enumerate(sups):
                if donor:
                    ev["final_obs"] = donor[idx % len(donor)]
        elif variant == "shuffled_arrival":
            idxs = list(range(len(sups)))
            rng.shuffle(idxs)
            ep_c["support_events"] = [sups[j] for j in idxs]
        out.append(ep_c)
    return out


def make_prefix_episodes(episodes: Sequence[Mapping[str, Any]], k: int) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    for ep in episodes:
        ep_c = copy.deepcopy(dict(ep))
        ep_c["support_events"] = list(ep_c.get("support_events", []))[:k]
        out.append(ep_c)
    return out


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--phase", choices=["primary", "controls", "all"], default="primary")
    parser.add_argument("--epochs", type=int, default=20)
    parser.add_argument("--batch-size", type=int, default=256)
    parser.add_argument("--lr", type=float, default=3e-3)
    args = parser.parse_args()

    CKPT_DIR.mkdir(parents=True, exist_ok=True)
    device = "cuda" if torch.cuda.is_available() else "cpu"
    vocab = AE01Vocabulary()

    train_eps = load_jsonl(POP_DIR / "ae_train.jsonl")
    dev_eps = load_jsonl(POP_DIR / "ae_dev.jsonl")
    sel_eps = load_jsonl(POP_DIR / "ae_select.jsonl")

    # Precollate D0_RAW & D3_TYPED_AST training & eval batches
    pre_cache: Dict[str, Dict[str, Any]] = {
        "D0_RAW": {
            "train": precollate_dataset(train_eps, vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
            "dev": precollate_dataset(dev_eps, vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
            "select": precollate_dataset(sel_eps, vocab=vocab, mode="D0_RAW", include_targets=True, device=device),
            "select_levels": {
                lvl: precollate_dataset(
                    [e for e in sel_eps if e["level"] == lvl], vocab=vocab, mode="D0_RAW", include_targets=True, device=device
                )
                for lvl in ("L0", "L1", "L2")
            },
            "select_empty": precollate_dataset(
                make_support_control_episodes(sel_eps, "empty_support"), vocab=vocab, mode="D0_RAW", include_targets=True, device=device
            ),
            "select_withheld": precollate_dataset(
                make_support_control_episodes(sel_eps, "withheld_feedback"), vocab=vocab, mode="D0_RAW", include_targets=True, device=device
            ),
            "select_shuffled_corr": precollate_dataset(
                make_support_control_episodes(sel_eps, "shuffled_correspondence"), vocab=vocab, mode="D0_RAW", include_targets=True, device=device
            ),
            "select_shuffled_arr": precollate_dataset(
                make_support_control_episodes(sel_eps, "shuffled_arrival"), vocab=vocab, mode="D0_RAW", include_targets=True, device=device
            ),
            "dev_prefix": {
                k: precollate_dataset(make_prefix_episodes(dev_eps, k), vocab=vocab, mode="D0_RAW", include_targets=True, device=device)
                for k in (0, 1, 2, 3, 4)
            },
        }
    }
    runs = build_run_catalog(args.phase)
    if any(r["diagnostic_mode"] == "D3_TYPED_AST" for r in runs):
        pre_cache["D3_TYPED_AST"] = {
            "train": precollate_dataset(train_eps, vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device),
            "dev": precollate_dataset(dev_eps, vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device),
            "select": precollate_dataset(sel_eps, vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device),
            "select_levels": {
                lvl: precollate_dataset(
                    [e for e in sel_eps if e["level"] == lvl], vocab=vocab, mode="D3_TYPED_AST", include_targets=True, device=device
                )
                for lvl in ("L0", "L1", "L2")
            },
        }

    records: List[Dict[str, Any]] = []
    select_per_ep_exact: Dict[str, List[float]] = {}

    for idx, spec in enumerate(runs, 1):
        run_id = spec["run_id"]
        meta_path = CKPT_DIR / f"{run_id}.meta.json"
        pt_path = CKPT_DIR / f"{run_id}.pt"
        cap_path = BANK_ROOT / "capsules" / f"{run_id}.aecap"
        cap_path.parent.mkdir(parents=True, exist_ok=True)

        cfg = SpecimenConfig(
            family=spec["family"],
            control=spec["control"],
            width=spec["width"],
            T_ticks=spec["T_ticks"],
            sink_mode=spec["sink_mode"],
            structural_mode=spec["structural_mode"],
            diagnostic_mode=spec["diagnostic_mode"],
        )
        dmode = spec["diagnostic_mode"]

        if meta_path.exists() and pt_path.exists():
            rec = json.loads(meta_path.read_text(encoding="utf-8"))
            model = build_specimen(cfg)
            model.load_state_dict(torch.load(pt_path, map_location=device, weights_only=True))
            model = model.to(device)
            _, exact_vec = evaluate_specimen(model, pre_cache[dmode]["select"], device=device)
            select_per_ep_exact[run_id] = exact_vec
            records.append(rec)
            print(f"[{idx}/{len(runs)}] RESUMED {run_id}: select_exact={rec['select']['world_exact_match']:.4f}")
            continue

        model = build_specimen(cfg)
        tc = TrainConfig(
            epochs=args.epochs,
            batch_size=args.batch_size,
            lr=args.lr,
            seed=spec["seed"],
            device=device,
        )
        t_stats = train_specimen(model, pre_cache[dmode]["train"], train_cfg=tc, mode=dmode)

        dev_m, _ = evaluate_specimen(model, pre_cache[dmode]["dev"], device=device)
        sel_m, sel_vec = evaluate_specimen(model, pre_cache[dmode]["select"], device=device)
        select_per_ep_exact[run_id] = sel_vec

        sel_by_level = {}
        for lvl, b_lvl in pre_cache[dmode]["select_levels"].items():
            lm, _ = evaluate_specimen(model, b_lvl, device=device)
            sel_by_level[lvl] = asdict(lm)

        sup_controls = {}
        acq_curve = {}
        if dmode == "D0_RAW":
            for cname, b_key in [
                ("empty_support", "select_empty"),
                ("withheld_feedback", "select_withheld"),
                ("shuffled_correspondence", "select_shuffled_corr"),
                ("shuffled_arrival", "select_shuffled_arr"),
            ]:
                cm, _ = evaluate_specimen(model, pre_cache["D0_RAW"][b_key], device=device)
                sup_controls[cname] = asdict(cm)
            for k, b_k in pre_cache["D0_RAW"]["dev_prefix"].items():
                km, _ = evaluate_specimen(model, b_k, device=device)
                acq_curve[f"k={k}"] = round(km.world_exact_match, 4)

        # Save weights and AE_CAPSULE_V1 bundle
        torch.save(model.state_dict(), pt_path)
        cap_bytes = model.extract_capsule(capability_id=run_id, parent_gen="ae01_train_v1")
        write_capsule_file(cap_path, cap_bytes)
        dec_cap = decode_capsule(cap_bytes, hmac_key=DEFAULT_DEV_HMAC_KEY, expected_parent_gen="ae01_train_v1")
        inspect_info = model.inspect_state()

        rec = {
            **spec,
            "checkpoint_pt": str(pt_path),
            "capsule_path": str(cap_path),
            "capsule_bytes": int(len(cap_bytes)),
            "capsule_payload_sha256": dec_cap.payload_sha256,
            "fixed_params_sha256": model.fixed_params_sha256(),
            "train_stats": asdict(t_stats),
            "state_accounting": inspect_info,
            "dev": asdict(dev_m),
            "select": asdict(sel_m),
            "select_by_level": sel_by_level,
            "support_controls": sup_controls,
            "dev_acquisition_curve": acq_curve,
        }
        meta_path.write_text(json.dumps(rec, indent=2), encoding="utf-8")
        records.append(rec)
        print(
            f"[{idx}/{len(runs)}] TRAINED {run_id}: wall={t_stats.wall_time_s:.1f}s "
            f"dev={dev_m.world_exact_match:.4f} sel={sel_m.world_exact_match:.4f} "
            f"(L0={sel_by_level['L0']['world_exact_match']:.3f}, "
            f"L1={sel_by_level['L1']['world_exact_match']:.3f}, "
            f"L2={sel_by_level['L2']['world_exact_match']:.3f}) "
            f"rel={sel_m.rel_tristate_acc:.3f} nll={sel_m.clipped_nll:.3f}"
        )

    # Compute paired 2000-resample bootstrap comparisons against S1_GRU anchor on AE-SELECT
    bootstraps: Dict[str, Any] = {}
    gru_anchor_id = "S1_GRU__STANDARD__W64_T4__soft_sink__none__D0_RAW__s20261207"
    if gru_anchor_id in select_per_ep_exact:
        base_vec = select_per_ep_exact[gru_anchor_id]
        for rid, vec in select_per_ep_exact.items():
            if rid != gru_anchor_id:
                bootstraps[f"{rid}__minus__{gru_anchor_id}"] = paired_episode_bootstrap(vec, base_vec, n_resamples=2000, seed=20261207)

    out_summary = {
        "schema": "alpine_ettin.ae01.matrix_eval/1",
        "phase": args.phase,
        "epochs": args.epochs,
        "batch_size": args.batch_size,
        "lr": args.lr,
        "n_runs": len(records),
        "peak_rss_mib": round(get_peak_rss_mib(), 2),
        "records": records,
        "select_paired_bootstrap_vs_s1_gru_s0": bootstraps,
    }
    out_file = EXP_ROOT / "manifests" / f"MATRIX-RESULTS-{args.phase.upper()}.json"
    out_file.write_text(json.dumps(out_summary, indent=2), encoding="utf-8")
    print(f"SAVED {out_file} ({len(records)} runs)")


if __name__ == "__main__":
    main()
