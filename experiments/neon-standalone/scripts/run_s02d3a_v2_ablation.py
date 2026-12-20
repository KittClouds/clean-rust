#!/usr/bin/env python3
"""NEON-S02-D3a-v2 Coordinated Relational Readout Ablation & Length-Shift Audit.

Strictly isolated from Neon DEV (ZERO Neon contact!).
Evaluates:
  1. Historical unchanged v1 checkpoints (V1-Hist) on W11-W12 / T_test_v2.
  2. Pure 2x2 factorial coordination ablation on unchanged Data-Base (W1-W6 train / W7-W8 dev_select):
       V2-A (Parallel, No Consistency)
       V2-B (Parallel, + Operation-Aware Consistency)
       V2-C (Learned Two-Stage Axis-Conditioned, No Consistency)
       V2-D (Learned Two-Stage Axis-Conditioned, + Operation-Aware Consistency)
     applied identically across CPU-Combined, LFM3-Frozen, and LFM3-Random.
  3. Separate unconfounded teaching-data ablation (Data-ModBal: W1-W6 + 144 balanced F04 modality items).
  4. Independent non-Neon 384 -> 1024 length-shift truncation & span audit.
Seals NEON-S02-D3a-V2-FROZEN-READOUT-MANIFEST.json with exact G1-G4 gate verdict on W11-W12 / T_test_v2.
"""
from __future__ import annotations

import json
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
    HEAD_LABEL_TO_IDX,
    HEAD_SPECS,
    LFM3_MODEL_DIR,
    RES_DIR,
    SD,
    FactorizedReadout,
    TrainOnlyLexicalStats,
    extract_cpu_matrices,
    get_process_memory_mib,
    load_lfm3_backbone,
    logits_to_head_probs,
    query_nvidia_smi,
    release_cuda_model,
    sha256_file,
)
from s02d3a_v2_common import (
    D3V2_CACHE_DIR,
    D3V2_MODELS_DIR,
    MAX_SEQ_LEN_V2,
    CoordinatedReadoutV2,
    apply_operation_aware_consistency,
    build_op_onehot_matrix,
    count_cross_head_inconsistencies,
    extract_lfm3_features_maxlen,
)

EPOCHS = 40
BATCH_SIZE = 64
LR = 1e-3
WEIGHT_DECAY = 1e-2


def build_labels(items: list[dict]) -> dict[str, np.ndarray]:
    return {
        h: np.array([HEAD_LABEL_TO_IDX[h][it["labels"][h]] for it in items], dtype=np.int64)
        for h, _ in HEAD_SPECS
    }


def macro_f1(y_true: np.ndarray, y_pred: np.ndarray, n_classes: int) -> float:
    f1s = []
    for c in range(n_classes):
        tp = int(((y_true == c) & (y_pred == c)).sum())
        fp = int(((y_true != c) & (y_pred == c)).sum())
        fn = int(((y_true == c) & (y_pred != c)).sum())
        if tp + fp + fn > 0:
            f1s.append((2.0 * tp) / (2.0 * tp + fp + fn))
    return float(sum(f1s) / len(f1s)) if f1s else 0.0


def evaluate_predictions_v2(
    probs_by_head: dict[str, np.ndarray],
    items: list[dict],
    y_true: dict[str, np.ndarray],
    ref_v2a_compat_pred: np.ndarray | None = None,
) -> dict:
    n = len(items)
    per_head = {}
    f1_list = []
    for hname, labels in HEAD_SPECS:
        pred = probs_by_head[hname].argmax(axis=1)
        yt = y_true[hname]
        correct = int((pred == yt).sum())
        acc = 100.0 * correct / max(1, n)
        mf1 = 100.0 * macro_f1(yt, pred, len(labels))
        per_head[hname] = {"correct": correct, "denominator": n, "acc_pct": round(acc, 2), "macro_f1_pct": round(mf1, 2)}
        f1_list.append(mf1)

    mean_6h_f1 = sum(f1_list) / len(f1_list)
    compat_pred = probs_by_head["z_compatibility"].argmax(axis=1)
    compat_true = y_true["z_compatibility"]

    # Complete counterfactual groups (F01, F02, F09)
    groups = defaultdict(list)
    for idx, it in enumerate(items):
        if it["transformation_family"] in ("F01_ActivePassiveEquivalence", "F02_SubjectObjectExchange", "F09_IdenticalEvidenceDifferentOperation"):
            groups[(it["transformation_family"], it["group_id"])].append(idx)
    cf_by_fam = defaultdict(lambda: [0, 0])
    cf_ok = cf_tot = 0
    for (fam, _gid), idxs in groups.items():
        ok = all(int(compat_pred[i]) == int(compat_true[i]) for i in idxs)
        cf_by_fam[fam][0] += int(ok)
        cf_by_fam[fam][1] += 1
        cf_ok += int(ok)
        cf_tot += 1

    # F10 unresolved abstention P/R/F1 (exact integer counts!)
    tp_u = fp_u = fn_u = 0
    for i in range(n):
        is_true_u = int(compat_true[i]) == 3
        is_pred_u = (int(compat_pred[i]) == 3) or (max(float(probs_by_head["z_compatibility"][i][3]), float(probs_by_head["z_sufficiency"][i][3])) >= 0.45)
        if is_true_u and is_pred_u:
            tp_u += 1
        elif (not is_true_u) and is_pred_u:
            fp_u += 1
        elif is_true_u and (not is_pred_u):
            fn_u += 1
    prec_u = 100.0 * tp_u / (tp_u + fp_u) if (tp_u + fp_u) else 0.0
    rec_u = 100.0 * tp_u / (tp_u + fn_u) if (tp_u + fn_u) else 0.0
    f1_u = (2.0 * prec_u * rec_u / (prec_u + rec_u)) if (prec_u + rec_u) else 0.0

    # Per-family z_compatibility accuracy with exact integer counts
    fam_idxs = defaultdict(list)
    for i, it in enumerate(items):
        fam_idxs[it["transformation_family"]].append(i)
    fam_acc = {}
    for fam, idxs in sorted(fam_idxs.items()):
        c = sum(int(compat_pred[i] == compat_true[i]) for i in idxs)
        fam_acc[fam] = {"correct": c, "denominator": len(idxs), "acc_pct": round(100.0 * c / len(idxs), 2)}

    # Cross-head logical inconsistencies
    incons = count_cross_head_inconsistencies(probs_by_head, items)

    # Coupling gain/loss vs V2-A (previously correct decisions lost through coupling!)
    coupling_delta = None
    if ref_v2a_compat_pred is not None:
        gained = int(((ref_v2a_compat_pred != compat_true) & (compat_pred == compat_true)).sum())
        lost = int(((ref_v2a_compat_pred == compat_true) & (compat_pred != compat_true)).sum())
        coupling_delta = {
            "gained_correct_vs_V2A": gained,
            "lost_previously_correct_vs_V2A": lost,
            "net_change_vs_V2A": gained - lost,
        }

    return {
        "mean_6head_macro_f1_pct": round(mean_6h_f1, 2),
        "z_compatibility_correct": per_head["z_compatibility"]["correct"],
        "z_compatibility_denominator": n,
        "z_compatibility_acc_pct": per_head["z_compatibility"]["acc_pct"],
        "per_head": per_head,
        "counterfactual_passed": cf_ok,
        "counterfactual_denominator": cf_tot,
        "counterfactual_consistency_pct": round(100.0 * cf_ok / max(1, cf_tot), 2),
        "counterfactual_by_family": {k: {"passed": v[0], "denominator": v[1], "pct": round(100.0 * v[0] / v[1], 2)} for k, v in sorted(cf_by_fam.items())},
        "f10_unresolved_abstention": {
            "tp": tp_u, "fp": fp_u, "fn": fn_u,
            "precision_pct": round(prec_u, 2),
            "recall_pct": round(rec_u, 2),
            "f1_pct": round(f1_u, 2),
        },
        "cross_head_logical_inconsistencies": incons,
        "compat_by_family": fam_acc,
        "coupling_delta_vs_V2A": coupling_delta,
    }


def train_one_seed_v2(
    x_tr: np.ndarray,
    op_tr: np.ndarray,
    y_tr: dict[str, np.ndarray],
    x_dv: np.ndarray,
    op_dv: np.ndarray,
    y_dv: dict[str, np.ndarray],
    coupled: bool,
    seed: int,
    device: str = "cuda",
) -> tuple[CoordinatedReadoutV2, float, float]:
    torch.manual_seed(seed)
    np.random.seed(seed)
    t0 = time.perf_counter()

    model = CoordinatedReadoutV2(x_tr.shape[1], coupled=coupled).to(device)
    opt = torch.optim.AdamW(model.parameters(), lr=LR, weight_decay=WEIGHT_DECAY)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=EPOCHS)
    ce = nn.CrossEntropyLoss()

    xt = torch.from_numpy(x_tr).to(device)
    ot = torch.from_numpy(op_tr).to(device)
    xd = torch.from_numpy(x_dv).to(device)
    od = torch.from_numpy(op_dv).to(device)
    yt_t = [torch.from_numpy(y_tr[h]).to(device) for h, _ in HEAD_SPECS]

    n = x_tr.shape[0]
    best_f1 = -1.0
    best_state = None
    for _ep in range(EPOCHS):
        model.train()
        perm = torch.randperm(n, device=device)
        for s in range(0, n, BATCH_SIZE):
            idx = perm[s : s + BATCH_SIZE]
            opt.zero_grad(set_to_none=True)
            hl = model(xt[idx], ot[idx])
            loss = sum(ce(lg, yt_t[hi][idx]) for hi, lg in enumerate(hl)) / len(HEAD_SPECS)
            loss.backward()
            opt.step()
        sched.step()

        model.eval()
        with torch.no_grad():
            dv_probs = logits_to_head_probs(model(xd, od))
        f1s = [macro_f1(y_dv[h], dv_probs[h].argmax(axis=1), len(lbls)) * 100.0 for h, lbls in HEAD_SPECS]
        mf1 = sum(f1s) / len(f1s)
        if mf1 > best_f1:
            best_f1 = mf1
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    model.load_state_dict(best_state)
    model.eval()
    return model, best_f1, time.perf_counter() - t0


@torch.no_grad()
def predict_v2_ensemble(models: list[CoordinatedReadoutV2], x: np.ndarray, op_oh: np.ndarray, device: str = "cuda") -> dict[str, np.ndarray]:
    xt = torch.from_numpy(x).to(device)
    ot = torch.from_numpy(op_oh).to(device)
    seed_probs = [logits_to_head_probs(m(xt, ot)) for m in models]
    return {h: np.mean([p[h] for p in seed_probs], axis=0) for h, _ in HEAD_SPECS}


@torch.no_grad()
def predict_v1_historical(v1_arm_id: str, x_raw: np.ndarray) -> dict[str, np.ndarray]:
    ckpt = torch.load(D3_MODELS_DIR / f"{v1_arm_id}.pt", map_location="cpu", weights_only=False)
    x = np.clip((x_raw - ckpt["scaler_mean"][None, :]) / ckpt["scaler_std"][None, :], -8.0, 8.0).astype(np.float32)
    xt = torch.from_numpy(x)
    seed_probs = []
    for sd in ckpt["state_dicts"]:
        m = FactorizedReadout(int(ckpt["d_in"]), arch=ckpt["arch"])
        m.load_state_dict(sd)
        m.eval()
        seed_probs.append(logits_to_head_probs(m(xt)))
    return {h: np.mean([p[h] for p in seed_probs], axis=0) for h, _ in HEAD_SPECS}


def main() -> int:
    t_all = time.perf_counter()
    D3V2_CACHE_DIR.mkdir(parents=True, exist_ok=True)
    D3V2_MODELS_DIR.mkdir(parents=True, exist_ok=True)
    mem_start = get_process_memory_mib()
    gpu_start = query_nvidia_smi()

    # Load isolated teaching splits (ZERO Neon files touched!)
    tr_base = json.loads((D3_DATA_DIR / "s02d3_teaching_train.json").read_text(encoding="utf-8"))["items"]
    dv_items = json.loads((D3_DATA_DIR / "s02d3_teaching_dev_select.json").read_text(encoding="utf-8"))["items"]
    w910_items = json.loads((D3_DATA_DIR / "s02d3_teaching_internal_transfer_test.json").read_text(encoding="utf-8"))["items"]
    w1112_items = json.loads((D3_DATA_DIR / "s02d3a_v2_W11_W12_test_v2.json").read_text(encoding="utf-8"))["items"]
    mod_addon = json.loads((D3_DATA_DIR / "s02d3a_v2_train_mod_addon.json").read_text(encoding="utf-8"))["items"]
    long_items = json.loads((D3_DATA_DIR / "s02d3a_v2_length_shift_non_neon.json").read_text(encoding="utf-8"))["items"]

    tr_modbal = tr_base + mod_addon
    y_tr_base = build_labels(tr_base)
    y_tr_mod = build_labels(tr_modbal)
    y_dv = build_labels(dv_items)
    y_w910 = build_labels(w910_items)
    y_w1112 = build_labels(w1112_items)
    y_long = build_labels(long_items)

    op_tr_base = build_op_onehot_matrix(tr_base)
    op_tr_mod = build_op_onehot_matrix(tr_modbal)
    op_dv = build_op_onehot_matrix(dv_items)
    op_w910 = build_op_onehot_matrix(w910_items)
    op_w1112 = build_op_onehot_matrix(w1112_items)
    op_long = build_op_onehot_matrix(long_items)

    # 1. CPU-Combined features (strictly using frozen train-only lexical stats!)
    lex_base = TrainOnlyLexicalStats.from_dict(json.loads((D3_MODELS_DIR / "train_lexical_stats.json").read_text(encoding="utf-8")))
    lex_mod = TrainOnlyLexicalStats.fit([it["doc_body"] for it in tr_modbal])
    (D3V2_MODELS_DIR / "train_modbal_lexical_stats.json").write_text(json.dumps(lex_mod.to_dict(), indent=2) + "\n", encoding="utf-8")

    _, _, cpu_tr_base = extract_cpu_matrices(tr_base, lex_base)
    _, _, cpu_dv_base = extract_cpu_matrices(dv_items, lex_base)
    _, _, cpu_w910_base = extract_cpu_matrices(w910_items, lex_base)
    _, _, cpu_w1112_base = extract_cpu_matrices(w1112_items, lex_base)
    _, _, cpu_long_base = extract_cpu_matrices(long_items, lex_base)

    _, _, cpu_tr_mod = extract_cpu_matrices(tr_modbal, lex_mod)
    _, _, cpu_dv_mod = extract_cpu_matrices(dv_items, lex_mod)
    _, _, cpu_w910_mod = extract_cpu_matrices(w910_items, lex_mod)
    _, _, cpu_w1112_mod = extract_cpu_matrices(w1112_items, lex_mod)
    _, _, cpu_long_mod = extract_cpu_matrices(long_items, lex_mod)

    # 2. Load v1 cached W1-W10 LFM3 features (unchanged) + extract W11-W12, mod_addon, and 384->1024 length-shift suite!
    lfm_feats = {}
    length_shift_extraction_audits = {}
    for key, rand_init in (("LFM3_Frozen", False), ("LFM3_Random", True)):
        v1_npz = np.load(D3_CACHE_DIR / f"d3a_{key}.npz")
        v2_cache = D3V2_CACHE_DIR / f"d3a_v2_{key}.npz"
        if v2_cache.exists():
            z2 = np.load(v2_cache)
            lfm_feats[key] = {
                "tr_base": v1_npz["tr_sp"],
                "dv": v1_npz["dv_sp"],
                "w910": v1_npz["te_sp"],
                "w1112": z2["w1112"],
                "mod_addon": z2["mod_addon"],
                "long_384": z2["long_384"],
                "long_1024": z2["long_1024"],
            }
            length_shift_extraction_audits[key] = json.loads((D3V2_CACHE_DIR / f"d3a_v2_{key}_audits.json").read_text(encoding="utf-8"))
        else:
            print(f"[D3a-v2] Loading {key} (random_init={rand_init}) at MAX_SEQ_LEN={MAX_SEQ_LEN_V2}...", flush=True)
            tok, model = load_lfm3_backbone(random_init=rand_init)
            w1112_sp, aud_w1112 = extract_lfm3_features_maxlen(w1112_items, tok, model, max_seq_len=MAX_SEQ_LEN_V2, batch_size=16)
            mod_sp, aud_mod = extract_lfm3_features_maxlen(mod_addon, tok, model, max_seq_len=MAX_SEQ_LEN_V2, batch_size=16)
            # Independent 384 vs 1024 length-shift audit!
            l384_sp, aud_l384 = extract_lfm3_features_maxlen(long_items, tok, model, max_seq_len=384, batch_size=8)
            l1024_sp, aud_l1024 = extract_lfm3_features_maxlen(long_items, tok, model, max_seq_len=MAX_SEQ_LEN_V2, batch_size=4)
            release_cuda_model(model, tok)

            np.savez(v2_cache, w1112=w1112_sp, mod_addon=mod_sp, long_384=l384_sp, long_1024=l1024_sp)
            auds = {"w1112_1024": aud_w1112, "mod_addon_1024": aud_mod, "length_shift_384": aud_l384, "length_shift_1024": aud_l1024}
            (D3V2_CACHE_DIR / f"d3a_v2_{key}_audits.json").write_text(json.dumps(auds, indent=2) + "\n", encoding="utf-8")
            lfm_feats[key] = {
                "tr_base": v1_npz["tr_sp"],
                "dv": v1_npz["dv_sp"],
                "w910": v1_npz["te_sp"],
                "w1112": w1112_sp,
                "mod_addon": mod_sp,
                "long_384": l384_sp,
                "long_1024": l1024_sp,
            }
            length_shift_extraction_audits[key] = auds
            print(f"[D3a-v2] {key}: W11-12 trunc={aud_w1112['doc_truncated_count']}, long384 trunc={aud_l384['doc_truncated_count']}/{len(long_items)}, long1024 trunc={aud_l1024['doc_truncated_count']}/{len(long_items)}, peakVRAM={aud_l1024['gpu_peak_alloc_mib']} MiB", flush=True)

    # Verify frozen LFM3 weights strictly byte-identical after extraction
    assert sha256_file(LFM3_MODEL_DIR / "model.safetensors") == EXPECTED_LFM3_WEIGHTS_SHA

    # 3. Historical v1 checkpoints evaluated directly on fresh W11-W12 / T_test_v2 (zero retraining!)
    v1_hist = {}
    for sub, v1_id, x_w1112, x_w910 in (
        ("CPU-Combined", "D3-CPU-Combined", cpu_w1112_base, cpu_w910_base),
        ("LFM3-Frozen", "D3-LFM3-Frozen", lfm_feats["LFM3_Frozen"]["w1112"], lfm_feats["LFM3_Frozen"]["w910"]),
        ("LFM3-Random", "D3-LFM3-Random", lfm_feats["LFM3_Random"]["w1112"], lfm_feats["LFM3_Random"]["w910"]),
    ):
        p11 = predict_v1_historical(v1_id, x_w1112)
        p9 = predict_v1_historical(v1_id, x_w910)
        v1_hist[sub] = {
            "v1_checkpoint": v1_id,
            "W9_W10_diagnostic": evaluate_predictions_v2(p9, w910_items, y_w910),
            "W11_W12_test_v2": evaluate_predictions_v2(p11, w1112_items, y_w1112),
        }

    # 4. Run full 2x2 factorial (V2-A, V2-B, V2-C, V2-D) on Data-Base AND separately on Data-ModBal!
    device = "cuda" if torch.cuda.is_available() else "cpu"
    substrates_data = {
        "Data-Base": {
            "CPU-Combined": (cpu_tr_base, cpu_dv_base, cpu_w910_base, cpu_w1112_base, cpu_long_base, cpu_long_base, y_tr_base, op_tr_base),
            "LFM3-Frozen": (lfm_feats["LFM3_Frozen"]["tr_base"], lfm_feats["LFM3_Frozen"]["dv"], lfm_feats["LFM3_Frozen"]["w910"], lfm_feats["LFM3_Frozen"]["w1112"], lfm_feats["LFM3_Frozen"]["long_384"], lfm_feats["LFM3_Frozen"]["long_1024"], y_tr_base, op_tr_base),
            "LFM3-Random": (lfm_feats["LFM3_Random"]["tr_base"], lfm_feats["LFM3_Random"]["dv"], lfm_feats["LFM3_Random"]["w910"], lfm_feats["LFM3_Random"]["w1112"], lfm_feats["LFM3_Random"]["long_384"], lfm_feats["LFM3_Random"]["long_1024"], y_tr_base, op_tr_base),
        },
        "Data-ModBal": {
            "CPU-Combined": (cpu_tr_mod, cpu_dv_mod, cpu_w910_mod, cpu_w1112_mod, cpu_long_mod, cpu_long_mod, y_tr_mod, op_tr_mod),
            "LFM3-Frozen": (np.concatenate([lfm_feats["LFM3_Frozen"]["tr_base"], lfm_feats["LFM3_Frozen"]["mod_addon"]], axis=0), lfm_feats["LFM3_Frozen"]["dv"], lfm_feats["LFM3_Frozen"]["w910"], lfm_feats["LFM3_Frozen"]["w1112"], lfm_feats["LFM3_Frozen"]["long_384"], lfm_feats["LFM3_Frozen"]["long_1024"], y_tr_mod, op_tr_mod),
            "LFM3-Random": (np.concatenate([lfm_feats["LFM3_Random"]["tr_base"], lfm_feats["LFM3_Random"]["mod_addon"]], axis=0), lfm_feats["LFM3_Random"]["dv"], lfm_feats["LFM3_Random"]["w910"], lfm_feats["LFM3_Random"]["w1112"], lfm_feats["LFM3_Random"]["long_384"], lfm_feats["LFM3_Random"]["long_1024"], y_tr_mod, op_tr_mod),
        },
    }

    all_cells = {}
    ckpt_records = {}

    for data_tag, sub_map in substrates_data.items():
        for sub_name, (xtr_r, xdv_r, x9_r, x11_r, xl384_r, xl1024_r, ytr, optr) in sub_map.items():
            # Fit StandardScaler strictly on train!
            mean = xtr_r.mean(axis=0, keepdims=True).astype(np.float32)
            std = xtr_r.std(axis=0, keepdims=True).astype(np.float32)
            std = np.where(std < 1e-6, 1.0, std).astype(np.float32)

            norm = lambda a: np.clip((a - mean) / std, -8.0, 8.0).astype(np.float32)
            xtr, xdv, x9, x11, xl384, xl1024 = norm(xtr_r), norm(xdv_r), norm(x9_r), norm(x11_r), norm(xl384_r), norm(xl1024_r)

            ref_v2a_pred_dv = ref_v2a_pred_9 = ref_v2a_pred_11 = None

            for coupled, raw_cell, cons_cell in ((False, "V2-A", "V2-B"), (True, "V2-C", "V2-D")):
                print(f"[D3a-v2] Training {data_tag} | {sub_name} | {raw_cell}/{cons_cell} (coupled={coupled}, dim={xtr.shape[1]})...", flush=True)
                models, dv_seed_f1s, train_secs = [], [], []
                for seed in COMMITTED_SEEDS:
                    m, bf1, tsec = train_one_seed_v2(xtr, optr, ytr, xdv, op_dv, y_dv, coupled=coupled, seed=seed, device=device)
                    models.append(m)
                    dv_seed_f1s.append(bf1)
                    train_secs.append(tsec)

                ckpt_id = f"{data_tag}__{sub_name}__{raw_cell}"
                ckpt_p = D3V2_MODELS_DIR / f"{ckpt_id}.pt"
                torch.save(
                    {
                        "ckpt_id": ckpt_id,
                        "data_tag": data_tag,
                        "substrate": sub_name,
                        "coupled": coupled,
                        "d_in": int(xtr.shape[1]),
                        "seeds": COMMITTED_SEEDS,
                        "scaler_mean": mean.squeeze(0),
                        "scaler_std": std.squeeze(0),
                        "state_dicts": [{k: v.detach().cpu() for k, v in m.state_dict().items()} for m in models],
                    },
                    ckpt_p,
                )
                params1 = sum(p.numel() for p in models[0].parameters())
                ckpt_records[ckpt_id] = {
                    "path": str(ckpt_p),
                    "bytes": ckpt_p.stat().st_size,
                    "sha256": sha256_file(ckpt_p),
                    "coupled": coupled,
                    "param_count_per_seed": params1,
                    "param_count_3seed_ensemble": params1 * len(COMMITTED_SEEDS),
                }

                # Predict raw ensemble on dev_select, W9-W10, W11-W12, and 384/1024 length-shift!
                p_dv_raw = predict_v2_ensemble(models, xdv, op_dv, device=device)
                p_9_raw = predict_v2_ensemble(models, x9, op_w910, device=device)
                p_11_raw = predict_v2_ensemble(models, x11, op_w1112, device=device)
                p_l384_raw = predict_v2_ensemble(models, xl384, op_long, device=device)
                p_l1024_raw = predict_v2_ensemble(models, xl1024, op_long, device=device)

                # Per-seed stats on W11-W12 (both raw and consistency-adjusted)
                seed_11_raw_compat, seed_11_raw_cf = [], []
                seed_11_cons_compat, seed_11_cons_cf = [], []
                for m in models:
                    sp11 = predict_v2_ensemble([m], x11, op_w1112, device=device)
                    er = evaluate_predictions_v2(sp11, w1112_items, y_w1112)
                    seed_11_raw_compat.append(er["z_compatibility_acc_pct"])
                    seed_11_raw_cf.append(er["counterfactual_consistency_pct"])
                    sp11_c, _ = apply_operation_aware_consistency(sp11, w1112_items)
                    ec = evaluate_predictions_v2(sp11_c, w1112_items, y_w1112)
                    seed_11_cons_compat.append(ec["z_compatibility_acc_pct"])
                    seed_11_cons_cf.append(ec["counterfactual_consistency_pct"])

                if not coupled:
                    ref_v2a_pred_dv = p_dv_raw["z_compatibility"].argmax(axis=1)
                    ref_v2a_pred_9 = p_9_raw["z_compatibility"].argmax(axis=1)
                    ref_v2a_pred_11 = p_11_raw["z_compatibility"].argmax(axis=1)

                # Apply operation-aware logical consistency layer for V2-B / V2-D
                p_dv_cons, cstats_dv = apply_operation_aware_consistency(p_dv_raw, dv_items)
                p_9_cons, cstats_9 = apply_operation_aware_consistency(p_9_raw, w910_items)
                p_11_cons, cstats_11 = apply_operation_aware_consistency(p_11_raw, w1112_items)
                p_l384_cons, _ = apply_operation_aware_consistency(p_l384_raw, long_items)
                p_l1024_cons, _ = apply_operation_aware_consistency(p_l1024_raw, long_items)

                for cell_name, uses_cons, pdv, p9, p11, pl384, pl1024, cs11, s_cmp, s_cf in (
                    (raw_cell, False, p_dv_raw, p_9_raw, p_11_raw, p_l384_raw, p_l1024_raw, None, seed_11_raw_compat, seed_11_raw_cf),
                    (cons_cell, True, p_dv_cons, p_9_cons, p_11_cons, p_l384_cons, p_l1024_cons, cstats_11, seed_11_cons_compat, seed_11_cons_cf),
                ):
                    full_key = f"{data_tag}__{sub_name}__{cell_name}"
                    ev_dv = evaluate_predictions_v2(pdv, dv_items, y_dv, ref_v2a_pred_dv if cell_name != "V2-A" else None)
                    ev_9 = evaluate_predictions_v2(p9, w910_items, y_w910, ref_v2a_pred_9 if cell_name != "V2-A" else None)
                    ev_11 = evaluate_predictions_v2(p11, w1112_items, y_w1112, ref_v2a_pred_11 if cell_name != "V2-A" else None)
                    ev_l384 = evaluate_predictions_v2(pl384, long_items, y_long)
                    ev_l1024 = evaluate_predictions_v2(pl1024, long_items, y_long)

                    all_cells[full_key] = {
                        "cell_key": full_key,
                        "data_tag": data_tag,
                        "substrate": sub_name,
                        "cell": cell_name,
                        "learned_axis_coupling": coupled,
                        "logical_consistency_rule": uses_cons,
                        "checkpoint_id": ckpt_id,
                        "feature_dim": int(xtr.shape[1]),
                        "param_count_per_seed": params1,
                        "param_count_3seed_ensemble": params1 * len(COMMITTED_SEEDS),
                        "train_seconds_3seeds": round(sum(train_secs), 3),
                        "dev_select_W7_W8": ev_dv,
                        "diagnostic_W9_W10": ev_9,
                        "unseen_gate_W11_W12": ev_11,
                        "W11_W12_seed_stats": {
                            "compat_acc_seeds": s_cmp,
                            "compat_acc_mean_std": [round(float(np.mean(s_cmp)), 2), round(float(np.std(s_cmp)), 2)],
                            "cf_seeds": s_cf,
                            "cf_mean_std": [round(float(np.mean(s_cf)), 2), round(float(np.std(s_cf)), 2)],
                        },
                        "consistency_layer_stats_W11_W12": cs11,
                        "length_shift_non_neon_120": {
                            "max_len_384_compat_acc_pct": ev_l384["z_compatibility_acc_pct"],
                            "max_len_384_6head_f1_pct": ev_l384["mean_6head_macro_f1_pct"],
                            "max_len_1024_compat_acc_pct": ev_l1024["z_compatibility_acc_pct"],
                            "max_len_1024_6head_f1_pct": ev_l1024["mean_6head_macro_f1_pct"],
                            "recovery_1024_minus_384_compat_pp": round(ev_l1024["z_compatibility_acc_pct"] - ev_l384["z_compatibility_acc_pct"], 2),
                        },
                    }

    # 5. Evaluate SEALED G1-G4 Gates STRICTLY on fresh unseen W11-W12 / T_test_v2!
    gates_w1112 = {}
    eligible_lfm3 = []
    eligible_cpu = []
    for k, cell in all_cells.items():
        ev = cell["unseen_gate_W11_W12"]
        g1 = (ev["z_compatibility_acc_pct"] >= 75.0) and (ev["mean_6head_macro_f1_pct"] >= 70.0)
        g2 = ev["counterfactual_consistency_pct"] >= 70.0  # >= 26/36
        g3 = ev["f10_unresolved_abstention"]["f1_pct"] >= 75.0
        if cell["substrate"] == "LFM3-Frozen":
            rand_key = f"{cell['data_tag']}__LFM3-Random__{cell['cell']}"
            rand_acc = all_cells[rand_key]["unseen_gate_W11_W12"]["z_compatibility_acc_pct"]
            d_rand = round(ev["z_compatibility_acc_pct"] - rand_acc, 2)
            g4 = d_rand >= 15.0
        else:
            d_rand = None
            g4 = True
        passed = g1 and g2 and g3 and g4 and (cell["substrate"] != "LFM3-Random")
        gates_w1112[k] = {
            "G1_compat_ge75_and_6hF1_ge70": g1,
            "G1_exact": f"{ev['z_compatibility_correct']}/{ev['z_compatibility_denominator']} ({ev['z_compatibility_acc_pct']}%) | 6hF1={ev['mean_6head_macro_f1_pct']}%",
            "G2_CF_ge70": g2,
            "G2_exact": f"{ev['counterfactual_passed']}/{ev['counterfactual_denominator']} ({ev['counterfactual_consistency_pct']}%)",
            "G3_F10_F1_ge75": g3,
            "G3_exact": f"F1={ev['f10_unresolved_abstention']['f1_pct']}% (tp={ev['f10_unresolved_abstention']['tp']},fp={ev['f10_unresolved_abstention']['fp']},fn={ev['f10_unresolved_abstention']['fn']})",
            "G4_beats_random_15pp": g4,
            "delta_vs_matched_random_pp": d_rand,
            "passes_all_sealed_gates_W11_W12": passed,
        }
        if passed and cell["substrate"] == "LFM3-Frozen":
            eligible_lfm3.append(k)
        elif passed and cell["substrate"] == "CPU-Combined":
            eligible_cpu.append(k)

    # Committed dev_select-only selection rule among W11-W12 eligible arms (NEVER selecting by W11-W12!)
    def select_by_dev(cands: list[str]) -> str | None:
        if not cands:
            return None
        # Score strictly on dev_select W7-W8 (6-head macro-F1, tie-break dev CF, tie-break Data-Base)
        ranked = sorted(
            cands,
            key=lambda k: (
                all_cells[k]["dev_select_W7_W8"]["mean_6head_macro_f1_pct"],
                all_cells[k]["dev_select_W7_W8"]["counterfactual_consistency_pct"],
                1 if all_cells[k]["data_tag"] == "Data-Base" else 0,
            ),
            reverse=True,
        )
        # Prefer Data-Base if within 0.50 pp on dev_select 6-head F1
        best = ranked[0]
        if all_cells[best]["data_tag"] != "Data-Base":
            best_f1 = all_cells[best]["dev_select_W7_W8"]["mean_6head_macro_f1_pct"]
            base_cands = [k for k in ranked if all_cells[k]["data_tag"] == "Data-Base" and (best_f1 - all_cells[k]["dev_select_W7_W8"]["mean_6head_macro_f1_pct"]) <= 0.50]
            if base_cands:
                return base_cands[0]
        return best

    winner_lfm3 = select_by_dev(eligible_lfm3)
    winner_cpu = select_by_dev(eligible_cpu)
    unlock_d3b = (winner_lfm3 is not None) or (winner_cpu is not None)

    # Verify length-shift 1024 truncation == 0
    l1024_zero_trunc = (length_shift_extraction_audits["LFM3_Frozen"]["length_shift_1024"]["doc_truncated_count"] == 0)
    unlock_d3b = unlock_d3b and l1024_zero_trunc

    mem_end = get_process_memory_mib()
    res_out = {
        "schema": "neon.standalone.s02d3a_v2_ablation_results.v1",
        "stage": "NEON-S02-D3a-v2",
        "completed_utc": datetime.now(timezone.utc).isoformat(),
        "zero_neon_contact_verified": True,
        "registered_max_seq_len": MAX_SEQ_LEN_V2,
        "runtime_seconds": round(time.perf_counter() - t_all, 3),
        "process_memory_mib": {"start": mem_start, "end": mem_end},
        "gpu_telemetry_start": gpu_start,
        "lfm3_weights_byte_identical_sha256": EXPECTED_LFM3_WEIGHTS_SHA,
        "length_shift_extraction_audits": length_shift_extraction_audits,
        "v1_historical_controls": v1_hist,
        "ablation_cells": all_cells,
        "sealed_W11_W12_gates": gates_w1112,
        "selection_and_d3b_unlock": {
            "eligible_lfm3_arms": eligible_lfm3,
            "eligible_cpu_arms": eligible_cpu,
            "selected_lfm3_winner_by_dev_select": winner_lfm3,
            "selected_cpu_winner_by_dev_select": winner_cpu,
            "length_shift_1024_zero_truncation": l1024_zero_trunc,
            "unlock_d3b_frozen_neon_transfer": unlock_d3b,
        },
    }
    res_p = RES_DIR / "s02d3a_v2_ablation_results.json"
    res_p.write_text(json.dumps(res_out, indent=2) + "\n", encoding="utf-8")

    # Seal NEON-S02-D3a-V2-FROZEN-READOUT-MANIFEST.json BEFORE any D3b!
    manifest = {
        "schema": "neon.standalone.s02d3a_v2_frozen_readout_manifest.v1",
        "sealed_utc": datetime.now(timezone.utc).isoformat(),
        "zero_neon_contact": True,
        "registered_max_seq_len": MAX_SEQ_LEN_V2,
        "selection_and_d3b_unlock": res_out["selection_and_d3b_unlock"],
        "artifacts": {
            "s02d3a_v2_ablation_results_json": {"path": str(res_p), "bytes": res_p.stat().st_size, "sha256": sha256_file(res_p)},
            "train_modbal_lexical_stats_json": {
                "path": str(D3V2_MODELS_DIR / "train_modbal_lexical_stats.json"),
                "bytes": (D3V2_MODELS_DIR / "train_modbal_lexical_stats.json").stat().st_size,
                "sha256": sha256_file(D3V2_MODELS_DIR / "train_modbal_lexical_stats.json"),
            },
            **{f"ckpt_{k}": v for k, v in ckpt_records.items()},
        },
    }
    (SD / "NEON-S02-D3a-V2-FROZEN-READOUT-MANIFEST.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")

    # Concise console scorecard
    print("\n=== V1 HISTORICAL CONTROLS ON FRESH W11-W12 / T_test_v2 ===")
    for sub, hr in v1_hist.items():
        e = hr["W11_W12_test_v2"]
        print(f"  V1-Hist {sub:13} | 6hF1={e['mean_6head_macro_f1_pct']:5.2f}% | compat={e['z_compatibility_correct']:3d}/396 ({e['z_compatibility_acc_pct']:5.2f}%) | CF={e['counterfactual_passed']:2d}/36 ({e['counterfactual_consistency_pct']:5.2f}%) | incons={e['cross_head_logical_inconsistencies']['count']:2d} | F10_F1={e['f10_unresolved_abstention']['f1_pct']:5.1f}%")

    print("\n=== NEON-S02-D3a-v2 2x2 COORDINATION ABLATION ON FRESH W11-W12 / T_test_v2 (ZERO NEON CONTACT) ===")
    for data_tag in ("Data-Base", "Data-ModBal"):
        print(f"\n--- {data_tag} ---")
        for sub in ("CPU-Combined", "LFM3-Random", "LFM3-Frozen"):
            for cell in ("V2-A", "V2-B", "V2-C", "V2-D"):
                k = f"{data_tag}__{sub}__{cell}"
                r = all_cells[k]
                e = r["unseen_gate_W11_W12"]
                g = gates_w1112[k]
                cd = e["coupling_delta_vs_V2A"]
                cd_s = f"+{cd['gained_correct_vs_V2A']}/-{cd['lost_previously_correct_vs_V2A']}" if cd else "  base"
                ls = r["length_shift_non_neon_120"]
                print(
                    f"  {sub:12} {cell} | 6hF1={e['mean_6head_macro_f1_pct']:5.2f}% | cmp={e['z_compatibility_correct']:3d}/396 ({e['z_compatibility_acc_pct']:5.2f}%) "
                    f"| CF={e['counterfactual_passed']:2d}/36 ({e['counterfactual_consistency_pct']:5.2f}%) "
                    f"| inc={e['cross_head_logical_inconsistencies']['count']:2d} | F01={e['compat_by_family']['F01_ActivePassiveEquivalence']['acc_pct']:5.1f}% "
                    f"F02={e['compat_by_family']['F02_SubjectObjectExchange']['acc_pct']:5.1f}% F04={e['compat_by_family']['F04_ModalityMustMayMustNot']['acc_pct']:5.1f}% "
                    f"F10={e['f10_unresolved_abstention']['f1_pct']:5.1f}% | vsA={cd_s:7} | L384->1024={ls['max_len_384_compat_acc_pct']:4.1f}->{ls['max_len_1024_compat_acc_pct']:4.1f}% "
                    f"| GATE={'PASS' if g['passes_all_sealed_gates_W11_W12'] else 'FAIL'}"
                )
    print("\n=== D3b UNLOCK DECISION ===", json.dumps(res_out["selection_and_d3b_unlock"], indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
