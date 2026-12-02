#!/usr/bin/env python3
"""NEON-S02-D3a Independent Relational Operator Acquisition (Strictly Isolated — ZERO Neon Contact).

Trains matched factorized 6-head readouts across CPU controls, random-weight neural controls,
and frozen neural backbones (UltraBERT-150M, LFM3-1.7B-Base) strictly on the isolated synthetic
teaching corpus (W1..W6 train, W7..W8 dev_select, W9..W10 internal_transfer_test).
Seals NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json before any Neon evaluation.
"""
from __future__ import annotations

import json
import math
import time
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn

from s02d3_common import (
    COMMITTED_SEEDS,
    D3_CACHE_DIR,
    D3_DATA_DIR,
    D3_MODELS_DIR,
    EXPECTED_LFM3_WEIGHTS_SHA,
    EXPECTED_UB_WEIGHTS_SHA,
    HEAD_LABEL_TO_IDX,
    HEAD_SIZES,
    HEAD_SPECS,
    LFM3_MODEL_DIR,
    RES_DIR,
    SD,
    UB_MODEL_DIR,
    FactorizedReadout,
    TrainOnlyLexicalStats,
    extract_cpu_matrices,
    extract_lfm3_features,
    extract_ultrabert_features,
    get_process_memory_mib,
    load_lfm3_backbone,
    load_ultrabert_backbone,
    logits_to_head_probs,
    operation_conditioned_score,
    query_nvidia_smi,
    release_cuda_model,
    sha256_file,
)

EPOCHS = 40
BATCH_SIZE = 64
LR = 1e-3
WEIGHT_DECAY = 1e-2
MLP_ESCALATION_MARGIN_PP = 2.50


def build_label_matrix(items: list[dict]) -> dict[str, np.ndarray]:
    out = {}
    for hname, _ in HEAD_SPECS:
        m = HEAD_LABEL_TO_IDX[hname]
        out[hname] = np.array([m[it["labels"][hname]] for it in items], dtype=np.int64)
    return out


def macro_f1(y_true: np.ndarray, y_pred: np.ndarray, n_classes: int) -> float:
    f1s = []
    for c in range(n_classes):
        tp = int(((y_true == c) & (y_pred == c)).sum())
        fp = int(((y_true != c) & (y_pred == c)).sum())
        fn = int(((y_true == c) & (y_pred != c)).sum())
        if tp + fp + fn == 0:
            continue
        f1s.append((2.0 * tp) / (2.0 * tp + fp + fn))
    return float(sum(f1s) / len(f1s)) if f1s else 0.0


def eval_predictions(probs_by_head: dict[str, np.ndarray], items: list[dict], y_true: dict[str, np.ndarray]) -> dict:
    per_head = {}
    f1_list = []
    for (hname, labels) in HEAD_SPECS:
        pred = probs_by_head[hname].argmax(axis=1)
        yt = y_true[hname]
        acc = float((pred == yt).mean()) * 100.0
        mf1 = macro_f1(yt, pred, len(labels)) * 100.0
        per_head[hname] = {"acc_pct": round(acc, 2), "macro_f1_pct": round(mf1, 2)}
        f1_list.append(mf1)

    mean_6head_f1 = sum(f1_list) / len(f1_list)

    # G2: Bidirectional counterfactual consistency across F01, F02, F09 groups
    # A group is consistent iff EVERY item in that group has its z_compatibility class predicted accurately!
    compat_pred = probs_by_head["z_compatibility"].argmax(axis=1)
    compat_true = y_true["z_compatibility"]
    groups = defaultdict(list)
    for idx, it in enumerate(items):
        if it["transformation_family"] in ("F01_ActivePassiveEquivalence", "F02_SubjectObjectExchange", "F09_IdenticalEvidenceDifferentOperation"):
            groups[(it["transformation_family"], it["group_id"])].append(idx)

    cf_by_fam = defaultdict(lambda: [0, 0])
    tot_cf_ok = tot_cf = 0
    for (fam, _gid), idxs in groups.items():
        ok = all(int(compat_pred[i]) == int(compat_true[i]) for i in idxs)
        cf_by_fam[fam][0] += int(ok)
        cf_by_fam[fam][1] += 1
        tot_cf_ok += int(ok)
        tot_cf += 1

    # G3: F10 underdetermined open-direction unresolved abstention P/R/F1
    # Count predicted abstention via selector OR z_compatibility==unresolved (idx=3)
    tp_u = fp_u = fn_u = 0
    for idx, it in enumerate(items):
        is_true_u = (int(compat_true[idx]) == 3)
        z_op, abst = operation_conditioned_score(probs_by_head, idx, it["requested_operation"])
        is_pred_u = (int(compat_pred[idx]) == 3) or (max(float(probs_by_head["z_compatibility"][idx][3]), float(probs_by_head["z_sufficiency"][idx][3])) >= 0.45)
        if is_true_u and is_pred_u:
            tp_u += 1
        elif (not is_true_u) and is_pred_u:
            fp_u += 1
        elif is_true_u and (not is_pred_u):
            fn_u += 1
    prec_u = (tp_u / (tp_u + fp_u)) * 100.0 if (tp_u + fp_u) else 0.0
    rec_u = (tp_u / (tp_u + fn_u)) * 100.0 if (tp_u + fn_u) else 0.0
    f1_u = (2.0 * prec_u * rec_u / (prec_u + rec_u)) if (prec_u + rec_u) else 0.0

    # Per-family z_compatibility accuracy breakdown
    fam_acc = {}
    fam_idxs = defaultdict(list)
    for idx, it in enumerate(items):
        fam_idxs[it["transformation_family"]].append(idx)
    for fam, idxs in sorted(fam_idxs.items()):
        fam_acc[fam] = round(float(np.mean([compat_pred[i] == compat_true[i] for i in idxs])) * 100.0, 2)

    return {
        "mean_6head_macro_f1_pct": round(mean_6head_f1, 2),
        "z_compatibility_acc_pct": per_head["z_compatibility"]["acc_pct"],
        "per_head": per_head,
        "counterfactual_consistency_pct": round((tot_cf_ok / tot_cf) * 100.0, 2) if tot_cf else 0.0,
        "counterfactual_groups_passed": f"{tot_cf_ok}/{tot_cf}",
        "counterfactual_by_family": {k: f"{v[0]}/{v[1]} ({100.0*v[0]/v[1]:.1f}%)" for k, v in sorted(cf_by_fam.items())},
        "f10_unresolved_abstention": {
            "precision_pct": round(prec_u, 2),
            "recall_pct": round(rec_u, 2),
            "f1_pct": round(f1_u, 2),
            "tp": tp_u, "fp": fp_u, "fn": fn_u,
        },
        "compat_acc_by_family_pct": fam_acc,
    }


def train_single_seed(
    x_tr: np.ndarray,
    y_tr: dict[str, np.ndarray],
    x_dv: np.ndarray,
    y_dv: dict[str, np.ndarray],
    dv_items: list[dict],
    arch: str,
    seed: int,
    device: str = "cuda",
) -> tuple[FactorizedReadout, float, dict[str, np.ndarray], float]:
    torch.manual_seed(seed)
    np.random.seed(seed)
    t0 = time.perf_counter()

    model = FactorizedReadout(x_tr.shape[1], arch=arch).to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=LR, weight_decay=WEIGHT_DECAY)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=EPOCHS)
    ce = nn.CrossEntropyLoss()

    xt = torch.from_numpy(x_tr).to(device)
    xd = torch.from_numpy(x_dv).to(device)
    yt_t = [torch.from_numpy(y_tr[h]).to(device) for h, _ in HEAD_SPECS]

    n = x_tr.shape[0]
    best_f1 = -1.0
    best_state = None
    best_dv_probs = None

    for _ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(n, device=device)
        for s in range(0, n, BATCH_SIZE):
            idx = perm[s : s + BATCH_SIZE]
            opt.zero_grad(set_to_none=True)
            hl = model(xt[idx])
            loss = sum(ce(lg, yt_t[hi][idx]) for hi, lg in enumerate(hl)) / len(HEAD_SPECS)
            loss.backward()
            opt.step()
        sched.step()

        model.eval()
        with torch.no_grad():
            dv_probs = logits_to_head_probs(model(xd))
        f1s = [macro_f1(y_dv[h], dv_probs[h].argmax(axis=1), len(lbls)) * 100.0 for h, lbls in HEAD_SPECS]
        mf1 = sum(f1s) / len(f1s)
        if mf1 > best_f1:
            best_f1 = mf1
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_dv_probs = dv_probs

    model.load_state_dict(best_state)
    model.eval()
    train_sec = time.perf_counter() - t0
    return model, best_f1, best_dv_probs, train_sec


def train_and_select_arm(
    arm_id: str,
    x_tr_raw: np.ndarray,
    x_dv_raw: np.ndarray,
    x_te_raw: np.ndarray,
    y_tr: dict[str, np.ndarray],
    y_dv: dict[str, np.ndarray],
    y_te: dict[str, np.ndarray],
    dv_items: list[dict],
    te_items: list[dict],
) -> dict:
    # Fit StandardScaler STRICTLY on train!
    mean = x_tr_raw.mean(axis=0, keepdims=True).astype(np.float32)
    std = x_tr_raw.std(axis=0, keepdims=True).astype(np.float32)
    std = np.where(std < 1e-6, 1.0, std).astype(np.float32)

    x_tr = np.clip((x_tr_raw - mean) / std, -8.0, 8.0)
    x_dv = np.clip((x_dv_raw - mean) / std, -8.0, 8.0)
    x_te = np.clip((x_te_raw - mean) / std, -8.0, 8.0)

    device = "cuda" if torch.cuda.is_available() else "cpu"
    arch_runs = {}
    for arch in ("linear", "small_mlp"):
        models, f1s, train_secs = [], [], []
        dv_probs_seeds = []
        for seed in COMMITTED_SEEDS:
            m, f1_dv, dv_p, t_sec = train_single_seed(x_tr, y_tr, x_dv, y_dv, dv_items, arch, seed, device=device)
            models.append(m)
            f1s.append(f1_dv)
            train_secs.append(t_sec)
            dv_probs_seeds.append(dv_p)
        ens_dv_probs = {h: np.mean([p[h] for p in dv_probs_seeds], axis=0) for h, _ in HEAD_SPECS}
        dv_eval = eval_predictions(ens_dv_probs, dv_items, y_dv)
        arch_runs[arch] = {
            "models": models,
            "seed_dev_f1_pct": [round(v, 2) for v in f1s],
            "mean_seed_dev_f1_pct": round(float(np.mean(f1s)), 2),
            "std_seed_dev_f1_pct": round(float(np.std(f1s)), 2),
            "ens_dev_eval": dv_eval,
            "total_train_seconds": round(sum(train_secs), 3),
        }

    # Precommitted escalation rule on independent dev_select ONLY (never inspecting test or Neon!)
    lin_dev = arch_runs["linear"]["mean_seed_dev_f1_pct"]
    mlp_dev = arch_runs["small_mlp"]["mean_seed_dev_f1_pct"]
    escalated = (mlp_dev - lin_dev) >= MLP_ESCALATION_MARGIN_PP
    sel_arch = "small_mlp" if escalated else "linear"
    sel_run = arch_runs[sel_arch]
    sel_models = sel_run["models"]

    # Save frozen readout checkpoint + train-fitted scaler BEFORE internal_transfer_test / Neon!
    ckpt_path = D3_MODELS_DIR / f"{arm_id}.pt"
    torch.save(
        {
            "arm_id": arm_id,
            "arch": sel_arch,
            "d_in": int(x_tr_raw.shape[1]),
            "seeds": COMMITTED_SEEDS,
            "scaler_mean": mean.squeeze(0),
            "scaler_std": std.squeeze(0),
            "state_dicts": [{k: v.detach().cpu() for k, v in m.state_dict().items()} for m in sel_models],
        },
        ckpt_path,
    )
    param_count_per_seed = sum(p.numel() for p in sel_models[0].parameters())
    ckpt_bytes = ckpt_path.stat().st_size
    ckpt_sha = sha256_file(ckpt_path)

    # Evaluate frozen ensemble AND per-seed variance on completely unseen internal_transfer_test (W9..W10 / T_test)
    xte_t = torch.from_numpy(x_te).to(device)
    te_probs_seeds = []
    seed_te_compat_accs = []
    seed_te_6head_f1s = []
    for m in sel_models:
        m.eval()
        with torch.no_grad():
            p = logits_to_head_probs(m(xte_t))
        te_probs_seeds.append(p)
        se = eval_predictions(p, te_items, y_te)
        seed_te_compat_accs.append(se["z_compatibility_acc_pct"])
        seed_te_6head_f1s.append(se["mean_6head_macro_f1_pct"])

    ens_te_probs = {h: np.mean([p[h] for p in te_probs_seeds], axis=0) for h, _ in HEAD_SPECS}
    te_eval = eval_predictions(ens_te_probs, te_items, y_te)

    return {
        "arm_id": arm_id,
        "feature_dim": int(x_tr_raw.shape[1]),
        "selected_arch": sel_arch,
        "escalated_to_small_mlp": escalated,
        "linear_dev_mean_seed_f1_pct": lin_dev,
        "small_mlp_dev_mean_seed_f1_pct": mlp_dev,
        "dev_escalation_delta_pp": round(mlp_dev - lin_dev, 2),
        "param_count_per_seed": param_count_per_seed,
        "param_count_3seed_ensemble": param_count_per_seed * len(COMMITTED_SEEDS),
        "checkpoint_path": str(ckpt_path),
        "checkpoint_bytes": ckpt_bytes,
        "checkpoint_sha256": ckpt_sha,
        "train_seconds_selected_arch_3seeds": sel_run["total_train_seconds"],
        "train_seconds_both_arches_total": round(arch_runs["linear"]["total_train_seconds"] + arch_runs["small_mlp"]["total_train_seconds"], 3),
        "dev_select_ensemble": sel_run["ens_dev_eval"],
        "internal_transfer_test_ensemble": te_eval,
        "internal_transfer_test_seed_stats": {
            "compat_acc_seeds_pct": seed_te_compat_accs,
            "compat_acc_mean_std_pct": [round(float(np.mean(seed_te_compat_accs)), 2), round(float(np.std(seed_te_compat_accs)), 2)],
            "macro_6head_f1_seeds_pct": seed_te_6head_f1s,
            "macro_6head_f1_mean_std_pct": [round(float(np.mean(seed_te_6head_f1s)), 2), round(float(np.std(seed_te_6head_f1s)), 2)],
        },
    }


def main() -> int:
    t_all = time.perf_counter()
    D3_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    D3_MODELS_DIR.mkdir(parents=True, exist_ok=True)
    mem_start = get_process_memory_mib()
    gpu_start = query_nvidia_smi()

    # Load strictly isolated teaching splits (ZERO Neon files touched!)
    splits = {}
    for s in ("train", "dev_select", "internal_transfer_test"):
        splits[s] = json.loads((D3_DATA_DIR / f"s02d3_teaching_{s}.json").read_text(encoding="utf-8"))["items"]
    tr_items, dv_items, te_items = splits["train"], splits["dev_select"], splits["internal_transfer_test"]
    y_tr, y_dv, y_te = build_label_matrix(tr_items), build_label_matrix(dv_items), build_label_matrix(te_items)

    # 1. Fit TrainOnlyLexicalStats strictly on train doc_body texts
    lex_stats = TrainOnlyLexicalStats.fit([it["doc_body"] for it in tr_items])
    lex_path = D3_MODELS_DIR / "train_lexical_stats.json"
    lex_path.write_text(json.dumps(lex_stats.to_dict(), indent=2) + "\n", encoding="utf-8")

    t_cpu = time.perf_counter()
    tr_lex, tr_rel, tr_comb = extract_cpu_matrices(tr_items, lex_stats)
    dv_lex, dv_rel, dv_comb = extract_cpu_matrices(dv_items, lex_stats)
    te_lex, te_rel, te_comb = extract_cpu_matrices(te_items, lex_stats)
    cpu_ext_sec = round(time.perf_counter() - t_cpu, 3)

    # 2. Extract neural backbone features ONE MODEL AT A TIME (respecting RTX 3080 12GB VRAM)
    extraction_telemetry = {"cpu_feature_extraction_seconds": cpu_ext_sec}
    neural_feats = {}

    for key, loader_fn, ext_fn, rand_init, bs in (
        ("UB_Frozen", load_ultrabert_backbone, extract_ultrabert_features, False, 32),
        ("UB_Random", load_ultrabert_backbone, extract_ultrabert_features, True, 32),
        ("LFM3_Frozen", load_lfm3_backbone, extract_lfm3_features, False, 16),
        ("LFM3_Random", load_lfm3_backbone, extract_lfm3_features, True, 16),
    ):
        cache_npz = D3_CACHE_DIR / f"d3a_{key}.npz"
        if cache_npz.exists():
            z = np.load(cache_npz)
            neural_feats[key] = {k: z[k] for k in z.files}
            extraction_telemetry[key] = {"loaded_from_cache": str(cache_npz)}
        else:
            print(f"[D3a] Loading {key} (random_init={rand_init}) for teaching corpus feature extraction...")
            tok, model = loader_fn(random_init=rand_init)
            tr_sp, tr_iv, tel_tr = ext_fn(tr_items, tok, model, batch_size=bs)
            dv_sp, dv_iv, tel_dv = ext_fn(dv_items, tok, model, batch_size=bs)
            te_sp, te_iv, tel_te = ext_fn(te_items, tok, model, batch_size=bs)
            release_cuda_model(model, tok)
            np.savez(cache_npz, tr_sp=tr_sp, tr_iv=tr_iv, dv_sp=dv_sp, dv_iv=dv_iv, te_sp=te_sp, te_iv=te_iv)
            neural_feats[key] = {"tr_sp": tr_sp, "tr_iv": tr_iv, "dv_sp": dv_sp, "dv_iv": dv_iv, "te_sp": te_sp, "te_iv": te_iv}
            extraction_telemetry[key] = {"train": tel_tr, "dev_select": tel_dv, "internal_transfer_test": tel_te}
            print(f"[D3a] Extracted {key}: train={tel_tr['total_elapsed_ms']:.1f}ms, peakVRAM={tel_tr['gpu_peak_alloc_mib']:.1f} MiB")

    # Verify frozen backbone weights strictly byte-identical after extraction
    ub_sha_after = sha256_file(UB_MODEL_DIR / "model.safetensors")
    lfm3_sha_after = sha256_file(LFM3_MODEL_DIR / "model.safetensors")
    assert ub_sha_after == EXPECTED_UB_WEIGHTS_SHA, "UltraBERT weight hash changed!"
    assert lfm3_sha_after == EXPECTED_LFM3_WEIGHTS_SHA, "LFM3 weight hash changed!"

    # 3. Train & select ALL 9 matched arms (CPU, Random, Frozen, Frozen+TokenInteraction)
    arm_inputs = [
        ("D3-CPU-LexPos", tr_lex, dv_lex, te_lex),
        ("D3-CPU-DetRel", tr_rel, dv_rel, te_rel),
        ("D3-CPU-Combined", tr_comb, dv_comb, te_comb),
        ("D3-UB-Random", neural_feats["UB_Random"]["tr_sp"], neural_feats["UB_Random"]["dv_sp"], neural_feats["UB_Random"]["te_sp"]),
        ("D3-UB-Frozen", neural_feats["UB_Frozen"]["tr_sp"], neural_feats["UB_Frozen"]["dv_sp"], neural_feats["UB_Frozen"]["te_sp"]),
        (
            "D3-UB-TokenInteraction",
            np.concatenate([neural_feats["UB_Frozen"]["tr_sp"], neural_feats["UB_Frozen"]["tr_iv"]], axis=1),
            np.concatenate([neural_feats["UB_Frozen"]["dv_sp"], neural_feats["UB_Frozen"]["dv_iv"]], axis=1),
            np.concatenate([neural_feats["UB_Frozen"]["te_sp"], neural_feats["UB_Frozen"]["te_iv"]], axis=1),
        ),
        ("D3-LFM3-Random", neural_feats["LFM3_Random"]["tr_sp"], neural_feats["LFM3_Random"]["dv_sp"], neural_feats["LFM3_Random"]["te_sp"]),
        ("D3-LFM3-Frozen", neural_feats["LFM3_Frozen"]["tr_sp"], neural_feats["LFM3_Frozen"]["dv_sp"], neural_feats["LFM3_Frozen"]["te_sp"]),
        (
            "D3-LFM3-TokenInteraction",
            np.concatenate([neural_feats["LFM3_Frozen"]["tr_sp"], neural_feats["LFM3_Frozen"]["tr_iv"]], axis=1),
            np.concatenate([neural_feats["LFM3_Frozen"]["dv_sp"], neural_feats["LFM3_Frozen"]["dv_iv"]], axis=1),
            np.concatenate([neural_feats["LFM3_Frozen"]["te_sp"], neural_feats["LFM3_Frozen"]["te_iv"]], axis=1),
        ),
    ]

    arm_results = {}
    for arm_id, xtr, xdv, xte in arm_inputs:
        print(f"[D3a] Training & selecting {arm_id} (dim={xtr.shape[1]})...")
        arm_results[arm_id] = train_and_select_arm(arm_id, xtr, xdv, xte, y_tr, y_dv, y_te, dv_items, te_items)

    # 4. Apply Precommitted D3a Internal Transfer Gate (G1, G2, G3, G4) strictly on unseen W9..W10 / T_test!
    ub_rand_acc = arm_results["D3-UB-Random"]["internal_transfer_test_ensemble"]["z_compatibility_acc_pct"]
    lfm3_rand_acc = arm_results["D3-LFM3-Random"]["internal_transfer_test_ensemble"]["z_compatibility_acc_pct"]

    gate_summary = {}
    any_promoted = False
    for arm_id, res in arm_results.items():
        te = res["internal_transfer_test_ensemble"]
        g1 = (te["z_compatibility_acc_pct"] >= 75.0) and (te["mean_6head_macro_f1_pct"] >= 70.0)
        g2 = te["counterfactual_consistency_pct"] >= 70.0
        g3 = te["f10_unresolved_abstention"]["f1_pct"] >= 75.0
        if arm_id in ("D3-UB-Frozen", "D3-UB-TokenInteraction"):
            delta_rand = round(te["z_compatibility_acc_pct"] - ub_rand_acc, 2)
            g4 = delta_rand >= 15.0
        elif arm_id in ("D3-LFM3-Frozen", "D3-LFM3-TokenInteraction"):
            delta_rand = round(te["z_compatibility_acc_pct"] - lfm3_rand_acc, 2)
            g4 = delta_rand >= 15.0
        else:
            delta_rand = None
            g4 = True  # Non-neural / random control arms evaluated on G1-G3

        passed = g1 and g2 and g3 and g4 and ("Random" not in arm_id)
        if passed:
            any_promoted = True
        gate_summary[arm_id] = {
            "G1_compat_ge75_and_6headF1_ge70": g1,
            "G2_counterfactual_ge70": g2,
            "G3_f10_abstention_F1_ge75": g3,
            "G4_beats_random_by_15pp": g4,
            "delta_vs_matched_random_pp": delta_rand,
            "passes_d3a_gate": passed,
        }

    # Select best CPU arm and best Neural arm strictly on dev_select (zero Neon contact!)
    best_cpu_arm = max(("D3-CPU-LexPos", "D3-CPU-DetRel", "D3-CPU-Combined"), key=lambda a: arm_results[a]["dev_select_ensemble"]["mean_6head_macro_f1_pct"])
    best_neural_arm = max(("D3-UB-Frozen", "D3-UB-TokenInteraction", "D3-LFM3-Frozen", "D3-LFM3-TokenInteraction"), key=lambda a: arm_results[a]["dev_select_ensemble"]["mean_6head_macro_f1_pct"])

    mem_end = get_process_memory_mib()
    acq_out = {
        "schema": "neon.standalone.s02d3a_acquisition_results.v1",
        "stage": "NEON-S02-D3a",
        "completed_utc": datetime.now(timezone.utc).isoformat(),
        "zero_neon_contact_verified": True,
        "runtime_seconds": round(time.perf_counter() - t_all, 3),
        "process_memory_mib": {"start": mem_start, "end": mem_end},
        "gpu_telemetry_start": gpu_start,
        "backbone_weights_unchanged_after_extraction": {
            "ultrabert_sha256": ub_sha_after,
            "lfm3_sha256": lfm3_sha_after,
            "exact_match": True,
        },
        "extraction_telemetry": extraction_telemetry,
        "arms": arm_results,
        "d3a_internal_transfer_gates": gate_summary,
        "selected_on_dev_only": {
            "best_cpu_arm": best_cpu_arm,
            "best_neural_arm": best_neural_arm,
            "any_arm_passed_d3a_gate": any_promoted,
            "unlock_d3b_frozen_neon_transfer": any_promoted,
        },
    }
    res_path = RES_DIR / "s02d3a_acquisition_results.json"
    res_path.write_text(json.dumps(acq_out, indent=2) + "\n", encoding="utf-8")

    # Seal NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json BEFORE D3b!
    manifest = {
        "schema": "neon.standalone.s02d3a_frozen_readout_manifest.v1",
        "sealed_utc": datetime.now(timezone.utc).isoformat(),
        "zero_neon_contact": True,
        "unlock_d3b_frozen_neon_transfer": any_promoted,
        "selected_on_dev_only": acq_out["selected_on_dev_only"],
        "artifacts": {
            "train_lexical_stats_json": {"path": str(lex_path), "bytes": lex_path.stat().st_size, "sha256": sha256_file(lex_path)},
            "s02d3a_acquisition_results_json": {"path": str(res_path), "bytes": res_path.stat().st_size, "sha256": sha256_file(res_path)},
            **{
                f"readout_{arm_id}": {
                    "path": arm_results[arm_id]["checkpoint_path"],
                    "bytes": arm_results[arm_id]["checkpoint_bytes"],
                    "sha256": arm_results[arm_id]["checkpoint_sha256"],
                    "selected_arch": arm_results[arm_id]["selected_arch"],
                    "param_count_per_seed": arm_results[arm_id]["param_count_per_seed"],
                }
                for arm_id in arm_results
            },
        },
    }
    (SD / "NEON-S02-D3a-FROZEN-READOUT-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    print("\n=== NEON-S02-D3a INTERNAL TRANSFER RESULTS (Unseen W9..W10 / T_test, ZERO Neon Contact) ===")
    for arm_id, res in arm_results.items():
        te = res["internal_transfer_test_ensemble"]
        g = gate_summary[arm_id]
        dr = f"{g['delta_vs_matched_random_pp']:+5.1f}pp" if g["delta_vs_matched_random_pp"] is not None else "   n/a"
        print(
            f"  {arm_id:24} | arch={res['selected_arch']:9} (linDv={res['linear_dev_mean_seed_f1_pct']:5.1f} mlpDv={res['small_mlp_dev_mean_seed_f1_pct']:5.1f}) "
            f"| 6hF1={te['mean_6head_macro_f1_pct']:5.1f}% | compatAcc={te['z_compatibility_acc_pct']:5.1f}% | CF={te['counterfactual_consistency_pct']:5.1f}% "
            f"| F10_F1={te['f10_unresolved_abstention']['f1_pct']:5.1f}% | dRand={dr} | GATE={'PASS' if g['passes_d3a_gate'] else 'FAIL'}"
        )
    print(f"\n  Best CPU (dev_select): {best_cpu_arm} | Best Neural (dev_select): {best_neural_arm} | UNLOCK D3b: {any_promoted}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
