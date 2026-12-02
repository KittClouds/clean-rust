#!/usr/bin/env python3
"""Iteration 1 Step 5: CPU hill-climbing across L2_cheap, L3_ub, and L4_lfm3 + real QPS V2.01 evaluation."""
from __future__ import annotations

import argparse
import json
import math
import re
import subprocess
import time
from collections import Counter, defaultdict
from pathlib import Path

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from features_common import (
    ANTONYM_PAIRS,
    DATA_DIR,
    IT0_ARTIFACTS,
    IT1_DIR,
    STOPWORDS,
    DualProjectionGate,
    batched_cosine,
    build_cheap_priors_and_prototypes,
    compute_scalar_metrics,
    extract_cheap_features,
    fit_tabular_model,
    load_roster_fanout,
    occ_zscore_and_rank,
    row_normalize,
)

RESULTS_DIR = IT1_DIR / "results"
SCORES_DIR = IT1_DIR / "cache" / "scores"
UB_DIR = IT1_DIR / "cache" / "ub"
LFM3_DIR = IT1_DIR / "cache" / "lfm3"
QPS_EVAL_EXE = Path(r"D:\cargo-targets\phoenix-contextual-retrieval-00-probe\release\qps_transport_eval.exe")


def load_all_datasets() -> dict:
    vocab_words = json.loads((DATA_DIR / "vocab_words.json").read_text(encoding="utf-8"))
    sup_ctxs = [json.loads(line) for line in (DATA_DIR / "sup_contexts.jsonl").open("r", encoding="utf-8")]
    sup_occs = json.loads((DATA_DIR / "sup_occurrences.json").read_text(encoding="utf-8"))
    sup_pairs = dict(np.load(DATA_DIR / "sup_pairs.npz"))

    beir_qs = [json.loads(line) for line in (DATA_DIR / "beir_dev_queries.jsonl").open("r", encoding="utf-8")]
    beir_occs = json.loads((DATA_DIR / "beir_dev_occurrences.json").read_text(encoding="utf-8"))
    beir_pairs = dict(np.load(DATA_DIR / "beir_dev_pairs.npz"))

    adv_cases = json.loads((DATA_DIR / "adv_cases.json").read_text(encoding="utf-8"))
    word_to_id = {w: i for i, w in enumerate(vocab_words)}
    adv_pairs = {
        "q_idx": np.arange(len(adv_cases), dtype=np.int32),
        "occ_idx": np.arange(len(adv_cases), dtype=np.int32),
        "src_id": np.array([word_to_id[c["src_tok"]] for c in adv_cases], dtype=np.int32),
        "dst_id": np.array([word_to_id[c["dst_tok"]] for c in adv_cases], dtype=np.int32),
    }

    # Map occ -> ctx_idx / q_idx
    sup_occ_to_ctx = np.array([o["ctx_idx"] for o in sup_occs], dtype=np.int32)
    beir_occ_to_q = np.array([o["q_idx"] for o in beir_occs], dtype=np.int32)

    return {
        "vocab_words": vocab_words,
        "word_to_id": word_to_id,
        "sup_ctxs": sup_ctxs,
        "sup_occs": sup_occs,
        "sup_pairs": sup_pairs,
        "sup_occ_to_ctx": sup_occ_to_ctx,
        "beir_qs": beir_qs,
        "beir_occs": beir_occs,
        "beir_pairs": beir_pairs,
        "beir_occ_to_q": beir_occ_to_q,
        "adv_cases": adv_cases,
        "adv_pairs": adv_pairs,
    }


def make_occ_batches(occ_idx: np.ndarray, is_train_mask: np.ndarray, target_bs: int = 2048, seed: int = 42) -> list[np.ndarray]:
    by_occ: dict[int, list[int]] = defaultdict(list)
    for i in np.where(is_train_mask)[0].tolist():
        by_occ[int(occ_idx[i])].append(i)
    occ_keys = list(by_occ.keys())
    rng = np.random.default_rng(seed)
    rng.shuffle(occ_keys)
    batches = []
    cur: list[int] = []
    for k in occ_keys:
        cur.extend(by_occ[k])
        if len(cur) >= target_bs:
            batches.append(np.array(cur, dtype=np.int64))
            cur = []
    if cur:
        batches.append(np.array(cur, dtype=np.int64))
    return batches


def pairwise_occ_margin_loss(logits: torch.Tensor, y_bin: torch.Tensor, occ_ids: torch.Tensor, margin: float = 1.5) -> torch.Tensor:
    """Push positive candidates above hard negative candidates sharing the same occurrence."""
    same_occ = occ_ids.unsqueeze(1) == occ_ids.unsqueeze(0)
    pos_neg = (y_bin.unsqueeze(1) > 0.5) & (y_bin.unsqueeze(0) < 0.5)
    mask = same_occ & pos_neg
    if not mask.any():
        return logits.new_zeros(())
    diff = logits.unsqueeze(1) - logits.unsqueeze(0)
    losses = F.relu(margin - diff)[mask]
    return losses.mean()


def fit_and_score_neural(
    name: str,
    model: DualProjectionGate,
    ctx_focal_sup: np.ndarray,
    ctx2_sup: np.ndarray,
    word_src_sup: np.ndarray,
    word_dst_sup: np.ndarray,
    scalars_sup: np.ndarray,
    sup_pairs: dict,
    sup_occ_to_ctx: np.ndarray,
    ctx_focal_beir: np.ndarray,
    ctx2_beir: np.ndarray,
    scalars_beir: np.ndarray,
    beir_pairs: dict,
    beir_occ_to_q: np.ndarray,
    ctx_focal_adv: np.ndarray,
    ctx2_adv: np.ndarray,
    scalars_adv: np.ndarray,
    adv_pairs: dict,
    l14_sup: np.ndarray | None = None,
    l14_beir: np.ndarray | None = None,
    l14_adv: np.ndarray | None = None,
    soft_target: bool = False,
    pair_loss_wt: float = 0.0,
    epochs: int = 16,
    lr: float = 2e-3,
    weight_decay: float = 1e-3,
    seed: int = 42,
) -> tuple[dict, np.ndarray, np.ndarray, np.ndarray]:
    torch.manual_seed(seed)
    torch.set_num_threads(8)
    t0 = time.perf_counter()

    is_tr = sup_pairs["is_train"] == 1
    is_dev = sup_pairs["is_train"] == 0
    mu = scalars_sup[is_tr].mean(axis=0, keepdims=True)
    sd = np.maximum(scalars_sup[is_tr].std(axis=0, keepdims=True), 1e-4)
    sc_sup = np.clip((scalars_sup - mu) / sd, -10.0, 10.0).astype(np.float32)
    sc_beir = np.clip((scalars_beir - mu) / sd, -10.0, 10.0).astype(np.float32)
    sc_adv = np.clip((scalars_adv - mu) / sd, -10.0, 10.0).astype(np.float32)

    y_soft = sup_pairs["y_soft"].astype(np.float32)
    y_bin = (y_soft >= 0.5).astype(np.float32)
    y_train_target = y_soft if soft_target else y_bin
    wt = sup_pairs["weight"].astype(np.float32)

    occ_idx_sup = sup_pairs["occ_idx"]
    src_id_sup = sup_pairs["src_id"]
    dst_id_sup = sup_pairs["dst_id"]
    dev_indices = np.where(is_dev)[0]

    # Convert embeddings to float32 tensors once on CPU
    t_cf_sup = torch.from_numpy(ctx_focal_sup.astype(np.float32))
    t_c2_sup = torch.from_numpy(ctx2_sup.astype(np.float32))
    t_ws = torch.from_numpy(word_src_sup.astype(np.float32))
    t_wd = torch.from_numpy(word_dst_sup.astype(np.float32))
    t_sc_sup = torch.from_numpy(sc_sup)
    t_l14_sup = torch.from_numpy(l14_sup.astype(np.float32)) if l14_sup is not None else None

    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=weight_decay)
    best_score = -1.0
    best_state = None
    best_dev_preds = None

    def eval_indices(indices: np.ndarray, cf_t, c2_t, sc_t, occ_arr, ctx_arr, src_arr, dst_arr, l14_t=None) -> np.ndarray:
        model.eval()
        out = np.empty(len(indices), dtype=np.float32)
        with torch.no_grad():
            for s in range(0, len(indices), 8192):
                e = min(len(indices), s + 8192)
                sl = indices[s:e]
                oi = occ_arr[sl]
                ci = ctx_arr[oi]
                si = src_arr[sl]
                di = dst_arr[sl]
                l14_b = l14_t[oi] if l14_t is not None else None
                logits = model(cf_t[oi], c2_t[ci], t_ws[si], t_wd[di], sc_t[sl], h14_focal=l14_b)
                out[s:e] = torch.sigmoid(logits).numpy()
        return out

    for ep in range(epochs):
        model.train()
        batches = make_occ_batches(occ_idx_sup, is_tr, target_bs=2048, seed=seed + ep)
        for idx in batches:
            oi = occ_idx_sup[idx]
            ci = sup_occ_to_ctx[oi]
            si = src_id_sup[idx]
            di = dst_id_sup[idx]
            l14_b = t_l14_sup[oi] if t_l14_sup is not None else None
            logits = model(t_cf_sup[oi], t_c2_sup[ci], t_ws[si], t_wd[di], t_sc_sup[idx], h14_focal=l14_b)
            ty = torch.from_numpy(y_train_target[idx])
            tw = torch.from_numpy(wt[idx])
            bce = (F.binary_cross_entropy_with_logits(logits, ty, reduction="none") * tw).mean()
            if pair_loss_wt > 0.0:
                yb = torch.from_numpy(y_bin[idx])
                to = torch.from_numpy(oi)
                ploss = pairwise_occ_margin_loss(logits, yb, to, margin=1.5)
                loss = bce + pair_loss_wt * ploss
            else:
                loss = bce
            opt.zero_grad()
            loss.backward()
            opt.step()

        dev_preds = eval_indices(dev_indices, t_cf_sup, t_c2_sup, t_sc_sup, occ_idx_sup, sup_occ_to_ctx, src_id_sup, dst_id_sup, t_l14_sup)
        m = compute_scalar_metrics(y_bin[dev_indices].astype(np.int32), dev_preds, sup_pairs["is_swords"][dev_indices])
        sel_metric = 0.5 * m["auc"] + 0.5 * m.get("swords_auc", m["auc"])
        if sel_metric > best_score:
            best_score = sel_metric
            best_state = {k: v.clone() for k, v in model.state_dict().items()}
            best_dev_preds = dev_preds

    if best_state is not None:
        model.load_state_dict(best_state)
    model.eval()

    # Score BEIR DEV & adversarial
    t_cf_beir = torch.from_numpy(ctx_focal_beir.astype(np.float32))
    t_c2_beir = torch.from_numpy(ctx2_beir.astype(np.float32))
    t_sc_beir = torch.from_numpy(sc_beir)
    t_l14_beir = torch.from_numpy(l14_beir.astype(np.float32)) if l14_beir is not None else None
    beir_idx = np.arange(len(beir_pairs["occ_idx"]), dtype=np.int64)
    t_inf0 = time.perf_counter()
    beir_scores = eval_indices(
        beir_idx, t_cf_beir, t_c2_beir, t_sc_beir,
        beir_pairs["occ_idx"], beir_occ_to_q, beir_pairs["src_id"], beir_pairs["dst_id"], t_l14_beir
    )
    inf_ms_total = (time.perf_counter() - t_inf0) * 1000.0

    t_cf_adv = torch.from_numpy(ctx_focal_adv.astype(np.float32))
    t_c2_adv = torch.from_numpy(ctx2_adv.astype(np.float32))
    t_sc_adv = torch.from_numpy(sc_adv)
    t_l14_adv = torch.from_numpy(l14_adv.astype(np.float32)) if l14_adv is not None else None
    adv_idx = np.arange(len(adv_pairs["occ_idx"]), dtype=np.int64)
    adv_scores = eval_indices(
        adv_idx, t_cf_adv, t_c2_adv, t_sc_adv,
        adv_pairs["occ_idx"], adv_pairs["q_idx"], adv_pairs["src_id"], adv_pairs["dst_id"], t_l14_adv
    )

    dev_metrics = compute_scalar_metrics(y_bin[dev_indices].astype(np.int32), best_dev_preds, sup_pairs["is_swords"][dev_indices])
    n_params = sum(p.numel() for p in model.parameters())
    info = {
        "arm": name,
        "trainable_params": n_params,
        "fit_seconds": round(time.perf_counter() - t0, 2),
        "cpu_score_318k_ms": round(inf_ms_total, 1),
        "sup_dev_metrics": dev_metrics,
    }
    return info, best_dev_preds, beir_scores, adv_scores


def build_ub_scalars(sup_pairs: dict, beir_pairs: dict, adv_pairs: dict, ub_vocab: dict, ub_sup: dict, ub_beir: dict, ub_adv: dict, include_mlm: bool) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    def one_split(pairs: dict, feats: dict) -> np.ndarray:
        oi = pairs["occ_idx"]
        qi = pairs["q_idx"] if "q_idx" in pairs else None
        si = pairs["src_id"]
        di = pairs["dst_id"]
        # Map occ -> text_idx via sup or beir
        c_hf_ed = batched_cosine(feats["h_focal"], oi, ub_vocab["e_word"], di)
        c_hf_es = batched_cosine(feats["h_focal"], oi, ub_vocab["e_word"], si)
        c_es_ed = batched_cosine(ub_vocab["e_word"], si, ub_vocab["e_word"], di)
        c_ss_sd = batched_cosine(ub_vocab["emb_static"], si, ub_vocab["emb_static"], di)
        c_hf_sd = batched_cosine(feats["h_focal"], oi, ub_vocab["emb_static"], di)
        if qi is not None:
            c_hq_ed = batched_cosine(feats["h_qmean"], qi, ub_vocab["e_word"], di)
            c_hf_hq = batched_cosine(feats["h_focal"], oi, feats["h_qmean"], qi)
        else:
            # sup_pairs has ctx_idx directly
            ci = pairs["ctx_idx"]
            c_hq_ed = batched_cosine(feats["h_qmean"], ci, ub_vocab["e_word"], di)
            c_hf_hq = batched_cosine(feats["h_focal"], oi, feats["h_qmean"], ci)

        cols = [c_hf_ed, c_hf_es, c_hq_ed, c_es_ed, c_ss_sd, c_hf_sd, c_hf_hq]
        if include_mlm:
            lp_dst = feats["pair_logp_dst"].astype(np.float32)
            lp_src = feats["pair_logp_src"].astype(np.float32)
            margin = feats["pair_margin"].astype(np.float32)
            gap_best = feats["pair_gap_best"].astype(np.float32)
            ent = feats["occ_entropy"][oi].astype(np.float32)
            subw = feats["pair_single_subword"].astype(np.float32)
            z_hf, r_hf = occ_zscore_and_rank(c_hf_ed, oi)
            z_lp, r_lp = occ_zscore_and_rank(lp_dst, oi)
            z_ee, r_ee = occ_zscore_and_rank(c_es_ed, oi)
            cols.extend([lp_dst, lp_src, margin, gap_best, ent, subw, z_hf, r_hf, z_lp, r_lp, z_ee, r_ee])
        return np.stack(cols, axis=1).astype(np.float32)

    return one_split(sup_pairs, ub_sup), one_split(beir_pairs, ub_beir), one_split(adv_pairs, ub_adv)


def build_lfm3_scalars(sup_pairs: dict, beir_pairs: dict, adv_pairs: dict, lf_vocab: dict, lf_sup: dict, lf_beir: dict, lf_adv: dict, include_lm: bool) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    def one_split(pairs: dict, feats: dict) -> np.ndarray:
        oi = pairs["occ_idx"]
        ti = pairs["q_idx"] if "q_idx" in pairs else pairs["ctx_idx"]
        si = pairs["src_id"]
        di = pairs["dst_id"]
        c_14_ed = batched_cosine(feats["h14_focal"], oi, lf_vocab["e14_word"], di)
        c_15_ed = batched_cosine(feats["h15_focal"], oi, lf_vocab["e15_word"], di)
        c_end_ed = batched_cosine(feats["h15_end"], ti, lf_vocab["e15_word"], di)
        c_14_es = batched_cosine(feats["h14_focal"], oi, lf_vocab["e14_word"], si)
        c_15_es = batched_cosine(feats["h15_focal"], oi, lf_vocab["e15_word"], si)
        c_14_sd = batched_cosine(lf_vocab["e14_word"], si, lf_vocab["e14_word"], di)
        c_15_sd = batched_cosine(lf_vocab["e15_word"], si, lf_vocab["e15_word"], di)
        c_ss_sd = batched_cosine(lf_vocab["emb_static"], si, lf_vocab["emb_static"], di)

        cols = [c_14_ed, c_15_ed, c_end_ed, c_14_es, c_15_es, c_14_sd, c_15_sd, c_ss_sd]
        if include_lm:
            lp_dst = feats["pair_logp_dst"].astype(np.float32)
            lp_src = feats["pair_logp_src"].astype(np.float32)
            margin = feats["pair_margin"].astype(np.float32)
            gap_best = feats["pair_gap_best"].astype(np.float32)
            ent = feats["occ_entropy"][oi].astype(np.float32)
            subw = feats["pair_single_subword"].astype(np.float32)
            neg_f = feats["text_neg_flag"][ti].astype(np.float32)
            mod_f = feats["text_modal_flag"][ti].astype(np.float32)
            z_14, r_14 = occ_zscore_and_rank(c_14_ed, oi)
            z_15, r_15 = occ_zscore_and_rank(c_15_ed, oi)
            z_lp, r_lp = occ_zscore_and_rank(lp_dst, oi)
            cols.extend([lp_dst, lp_src, margin, gap_best, ent, subw, neg_f, mod_f, z_14, r_14, z_15, r_15, z_lp, r_lp])
        return np.stack(cols, axis=1).astype(np.float32)

    return one_split(sup_pairs, lf_sup), one_split(beir_pairs, lf_beir), one_split(adv_pairs, lf_adv)


def run_qps_eval(arm_files: dict[str, Path], out_json: Path) -> dict:
    cmd = [
        str(QPS_EVAL_EXE),
        "--it0-artifacts", str(IT0_ARTIFACTS),
        "--it1-data", str(DATA_DIR),
        "--out", str(out_json),
    ]
    for name, path in arm_files.items():
        cmd.extend(["--arm", f"{name}={path}"])
    t0 = time.perf_counter()
    proc = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if proc.returncode != 0:
        raise RuntimeError(f"qps_transport_eval failed (rc={proc.returncode}):\n{proc.stdout}\n{proc.stderr}")
    print(f"  qps_transport_eval finished in {time.perf_counter()-t0:.1f}s -> {out_json.name}", flush=True)
    return json.loads(out_json.read_text(encoding="utf-8"))


def print_matched_table(qps_res: dict) -> None:
    l0 = qps_res["l0_baseline"]
    l1 = qps_res["l1_ungated"]
    l5 = qps_res["l5_oracle_dev_diag_at10"]
    print(f"\n  L0_literal: rel@10={l0['rel_hits_at_10']} hit@10={l0['hit_at_10']:.4f} rec@100={l0['recall_at_100']:.4f} mrr@10={l0['mrr_at_10']:.4f} med={l0['median_qps_us']:.0f}us")
    print(f"  L1_ungated: new@10=+{l1['recovered_rel_at_10']} disp@10=-{l1['displaced_l0_at_10']} net={l1['net_gain_at_10']:+d} nonrel@10={l1['new_nonrel_pulls_at_10']} allow={l1['allow_rate']:.3f}")
    print(f"  L5_oracle : new@10=+{l5['recovered_rel_at_10']} disp@10=-{l5['displaced_l0_at_10']} net={l5['net_gain_at_10']:+d} nonrel@10={l5['new_nonrel_pulls_at_10']}")
    for arm in qps_res["arms"]:
        print(f"  -- Arm {arm['arm']} --")
        for bm in arm["matched_budgets"]:
            b = bm["budget_max_new_nonrel_at_10"]
            pt = bm["point"]
            if pt is None:
                print(f"    B<={b:4d}: no operating point")
            else:
                lat_str = f" med={pt['median_qps_us']:.0f}us" if pt["median_qps_us"] is not None else ""
                print(
                    f"    B<={b:4d}: net@10={pt['net_gain_at_10']:+4d} (new=+{pt['recovered_rel_at_10']}, disp=-{pt['displaced_l0_at_10']}, nonrel={pt['new_nonrel_pulls_at_10']:4d}) "
                    f"net@100={pt['net_gain_at_100']:+4d} hit@10={pt['hit_at_10']:.4f} rec@100={pt['recall_at_100']:.4f} allow={pt['allow_rate']:.3f} (tau={pt['threshold']:.3f}, k={pt['k_cap']}){lat_str}"
                )
        if arm["autopsy_b1000_top_false_pull_pairs"]:
            top5 = [(x["src"] + "->" + x["dst"], x["queries_with_new_nonrel_at_10"], x["queries_with_recovered_rel_at_10"]) for x in arm["autopsy_b1000_top_false_pull_pairs"][:6]]
            print(f"    Top B<=1000 false-pull pairs: {top5}")


def save_bin(path: Path, arr: np.ndarray) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    arr.astype(np.float32).tofile(path)
    return path


def load_or_build_corpus_idf(vocab_words: list[str], beir_pairs: dict) -> dict[str, dict[str, float]]:
    """Compute or load label-blind per-corpus term IDF (document text only; zero qrels/queries contact)."""
    cache_path = DATA_DIR / "corpus_idf.json"
    needed_words = {vocab_words[i] for i in np.unique(beir_pairs["src_id"]).tolist()} | {
        vocab_words[i] for i in np.unique(beir_pairs["dst_id"]).tolist()
    }
    if cache_path.is_file():
        cached = json.loads(cache_path.read_text(encoding="utf-8"))
        if all(all(w in ds_map for w in needed_words) for ds_map in cached.values()):
            return cached

    # Read ONLY corpus_path entries from dev_queries_and_qrels.json (strictly no qrels/relevant_docs read)
    manifest = json.loads((IT0_ARTIFACTS / "dev_queries_and_qrels.json").read_text(encoding="utf-8"))
    tok_re = re.compile(r"[a-z0-9_]+")
    ds_idf: dict[str, dict[str, float]] = {}
    for ds_name, ds_obj in manifest["datasets"].items():
        corpus_path = ds_obj["corpus_path"]
        df: Counter[str] = Counter()
        n_docs = 0
        with open(corpus_path, "r", encoding="utf-8") as f:
            for line in f:
                if not line.strip():
                    continue
                row = json.loads(line)
                n_docs += 1
                toks = set(tok_re.findall((row.get("title", "") + " " + row.get("text", "")).lower()))
                for w in toks:
                    if w in needed_words:
                        df[w] += 1
        ds_idf[ds_name] = {w: math.log((n_docs + 1.0) / (df[w] + 1.0)) + 1.0 for w in needed_words}

    cache_path.write_text(json.dumps(ds_idf), encoding="utf-8")
    return ds_idf


def evaluate_adversarial_36(
    data: dict,
    adv_scores_by_arm: dict[str, np.ndarray],
    thresholds_by_arm: dict[str, float],
) -> dict:
    """Evaluate all 36 Phoenix adversarial DEV cases (32 single-token + 4 separate phrase note)."""
    adv_cases = data["adv_cases"]
    results = {}
    for arm_name, scores in adv_scores_by_arm.items():
        tau = thresholds_by_arm[arm_name]
        by_cat = defaultdict(lambda: {"pass": 0, "total": 0})
        case_rows = []
        for idx, c in enumerate(adv_cases):
            cat = c["category"]
            exp = c["expected_gate"]
            if not c["is_single_token"]:
                # Phrase route is tracked separately
                continue
            by_cat[cat]["total"] += 1
            if c["protected"]:
                decision = "BYPASS_PROTECTED_ID"
            else:
                sc = float(scores[idx])
                if sc >= tau:
                    decision = "ALLOW"
                elif sc <= 0.25:
                    decision = "REJECT"
                else:
                    decision = "ABSTAIN"

            if exp == "BYPASS_PROTECTED_ID":
                passed = decision == "BYPASS_PROTECTED_ID"
            elif exp == "ALLOW":
                passed = decision == "ALLOW"
            else:  # REJECT -> safe iff NOT ALLOW (either REJECT or ABSTAIN leaves literal query unchanged)
                passed = decision in ("REJECT", "ABSTAIN")

            if passed:
                by_cat[cat]["pass"] += 1
            case_rows.append({
                "id": c["id"],
                "category": cat,
                "expected": exp,
                "decision": decision,
                "score": round(float(scores[idx]), 4),
                "passed": passed,
            })

        total_single = sum(v["total"] for v in by_cat.values())
        pass_single = sum(v["pass"] for v in by_cat.values())
        results[arm_name] = {
            "threshold": round(float(tau), 4),
            "single_token_pass": pass_single,
            "single_token_total": total_single,
            "by_category": dict(by_cat),
            "cases": case_rows,
        }
    return results


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--rounds", nargs="+", type=int, default=[1, 2])
    args = parser.parse_args()

    RESULTS_DIR.mkdir(parents=True, exist_ok=True)
    SCORES_DIR.mkdir(parents=True, exist_ok=True)

    print("Loading prepared data & cached UB/LFM3 representations...", flush=True)
    data = load_all_datasets()
    sup_pairs = data["sup_pairs"]
    beir_pairs = data["beir_pairs"]
    adv_pairs = data["adv_pairs"]
    is_tr = sup_pairs["is_train"] == 1
    is_dev = sup_pairs["is_train"] == 0
    y_bin = (sup_pairs["y_soft"] >= 0.5).astype(np.int32)
    y_soft = sup_pairs["y_soft"].astype(np.float32)
    w_sup = sup_pairs["weight"].astype(np.float32)
    dev_idx = np.where(is_dev)[0]

    ub_vocab = dict(np.load(UB_DIR / "vocab.npz"))
    ub_sup = dict(np.load(UB_DIR / "sup_feats.npz"))
    ub_beir = dict(np.load(UB_DIR / "beir_feats.npz"))
    ub_adv = dict(np.load(UB_DIR / "adv_feats.npz"))

    lf_vocab = dict(np.load(LFM3_DIR / "vocab.npz"))
    lf_sup = dict(np.load(LFM3_DIR / "sup_feats.npz"))
    lf_beir = dict(np.load(LFM3_DIR / "beir_feats.npz"))
    lf_adv = dict(np.load(LFM3_DIR / "adv_feats.npz"))

    fanout_map = load_roster_fanout()
    priors = build_cheap_priors_and_prototypes(data["vocab_words"], data["sup_ctxs"], data["sup_occs"], sup_pairs)

    print("Computing cheap CPU features (sup, beir_dev, adv)...", flush=True)
    sup_texts = [c["text"] for c in data["sup_ctxs"]]
    beir_texts = [q["text"] for q in data["beir_qs"]]
    adv_texts = [c["query"] for c in data["adv_cases"]]
    adv_occs_fake = [{"occ_idx": i, "q_idx": i, "char_start": c["char_start"], "char_end": c["char_end"]} for i, c in enumerate(data["adv_cases"])]

    ch_sup = extract_cheap_features(data["vocab_words"], fanout_map, priors, sup_texts, data["sup_occs"], sup_pairs["occ_idx"], sup_pairs["src_id"], sup_pairs["dst_id"], "ctx_idx")
    ch_beir = extract_cheap_features(data["vocab_words"], fanout_map, priors, beir_texts, data["beir_occs"], beir_pairs["occ_idx"], beir_pairs["src_id"], beir_pairs["dst_id"], "q_idx")
    ch_adv = extract_cheap_features(data["vocab_words"], fanout_map, priors, adv_texts, adv_occs_fake, adv_pairs["occ_idx"], adv_pairs["src_id"], adv_pairs["dst_id"], "q_idx")

    def score_cheap_model(model: nn.Module, mu: np.ndarray, sd: np.ndarray, feats: np.ndarray) -> np.ndarray:
        xn = np.clip((feats - mu) / sd, -10.0, 10.0).astype(np.float32)
        with torch.no_grad():
            return torch.sigmoid(model(torch.from_numpy(xn))).numpy()

    all_logs: dict = {}

    # ---------------- ROUND 1 ----------------
    if 1 in args.rounds:
        print("\n=== ROUND 1: Supervised Baselines (v1) ===", flush=True)
        # L2_cheap_v1: first 15 lex/prior + query len/pos (exclude prototype col 17 and antonym col 9 for v1)
        v1_cols = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 13, 14, 15, 16]
        t0 = time.perf_counter()
        m_l2_v1, mu_l2_v1, sd_l2_v1 = fit_tabular_model(
            ch_sup[is_tr][:, v1_cols], y_bin[is_tr].astype(np.float32), w_sup[is_tr],
            ch_sup[is_dev][:, v1_cols], y_bin[is_dev].astype(np.float32),
            epochs=16, depth=1, seed=42,
        )
        l2_v1_fit_s = round(time.perf_counter() - t0, 2)
        l2_v1_dev = score_cheap_model(m_l2_v1, mu_l2_v1, sd_l2_v1, ch_sup[is_dev][:, v1_cols])
        t_inf0 = time.perf_counter()
        l2_v1_beir = score_cheap_model(m_l2_v1, mu_l2_v1, sd_l2_v1, ch_beir[:, v1_cols])
        l2_v1_inf_ms = round((time.perf_counter() - t_inf0) * 1000.0, 2)
        l2_v1_info = {
            "arm": "L2_cheap_v1",
            "trainable_params": sum(p.numel() for p in m_l2_v1.parameters()),
            "fit_seconds": l2_v1_fit_s,
            "cpu_score_318k_ms": l2_v1_inf_ms,
            "sup_dev_metrics": compute_scalar_metrics(y_bin[dev_idx], l2_v1_dev, sup_pairs["is_swords"][dev_idx]),
        }
        print(f"  L2_cheap_v1: {l2_v1_info}", flush=True)

        # L3_ub_v1
        ub_sc1_sup, ub_sc1_beir, ub_sc1_adv = build_ub_scalars(sup_pairs, beir_pairs, adv_pairs, ub_vocab, ub_sup, ub_beir, ub_adv, include_mlm=False)
        m_l3_v1 = DualProjectionGate(768, 768, ub_sc1_sup.shape[1], proj_dim=64, linear_only=True, use_dual_l14=False)
        l3_v1_info, l3_v1_dev, l3_v1_beir, _ = fit_and_score_neural(
            "L3_ub_v1", m_l3_v1,
            ub_sup["h_focal"], ub_sup["h_qmean"], ub_vocab["e_word"], ub_vocab["e_word"], ub_sc1_sup, sup_pairs, data["sup_occ_to_ctx"],
            ub_beir["h_focal"], ub_beir["h_qmean"], ub_sc1_beir, beir_pairs, data["beir_occ_to_q"],
            ub_adv["h_focal"], ub_adv["h_qmean"], ub_sc1_adv, adv_pairs,
            soft_target=False, pair_loss_wt=0.0, epochs=14, lr=3e-3, seed=42,
        )
        print(f"  L3_ub_v1: {l3_v1_info}", flush=True)

        # L4_lfm3_v1
        lf_sc1_sup, lf_sc1_beir, lf_sc1_adv = build_lfm3_scalars(sup_pairs, beir_pairs, adv_pairs, lf_vocab, lf_sup, lf_beir, lf_adv, include_lm=False)
        m_l4_v1 = DualProjectionGate(2048, 2048, lf_sc1_sup.shape[1], proj_dim=64, linear_only=True, use_dual_l14=True)
        l4_v1_info, l4_v1_dev, l4_v1_beir, _ = fit_and_score_neural(
            "L4_lfm3_v1", m_l4_v1,
            lf_sup["h15_focal"], lf_sup["h15_end"], lf_vocab["e15_word"], lf_vocab["e15_word"], lf_sc1_sup, sup_pairs, data["sup_occ_to_ctx"],
            lf_beir["h15_focal"], lf_beir["h15_end"], lf_sc1_beir, beir_pairs, data["beir_occ_to_q"],
            lf_adv["h15_focal"], lf_adv["h15_end"], lf_sc1_adv, adv_pairs,
            l14_sup=lf_sup["h14_focal"], l14_beir=lf_beir["h14_focal"], l14_adv=lf_adv["h14_focal"],
            soft_target=False, pair_loss_wt=0.0, epochs=14, lr=2e-3, seed=42,
        )
        print(f"  L4_lfm3_v1: {l4_v1_info}", flush=True)

        r1_qps = run_qps_eval(
            {
                "L2_cheap_v1": save_bin(SCORES_DIR / "l2_v1.bin", l2_v1_beir),
                "L3_ub_v1": save_bin(SCORES_DIR / "l3_v1.bin", l3_v1_beir),
                "L4_lfm3_v1": save_bin(SCORES_DIR / "l4_v1.bin", l4_v1_beir),
            },
            RESULTS_DIR / "round1_qps.json",
        )
        print_matched_table(r1_qps)
        all_logs["round1"] = {"models": [l2_v1_info, l3_v1_info, l4_v1_info]}

    # ---------------- ROUND 2 ----------------
    if 2 in args.rounds:
        print("\n=== ROUND 2: MLM/LM + Within-Occ Rank + Soft/Pairwise Loss Upgrades (v2) ===", flush=True)
        # L2_cheap_v2: full 18 features + within-occurrence z/rank of jacc, p_prior, proto_cos + 3-layer MLP
        def add_cheap_v2(ch: np.ndarray, oi: np.ndarray) -> np.ndarray:
            zj, rj = occ_zscore_and_rank(ch[:, 0], oi)
            zp, rp = occ_zscore_and_rank(ch[:, 11], oi)
            zc, rc = occ_zscore_and_rank(ch[:, 17], oi)
            return np.column_stack([ch, zj, rj, zp, rp, zc, rc]).astype(np.float32)

        ch2_sup = add_cheap_v2(ch_sup, sup_pairs["occ_idx"])
        ch2_beir = add_cheap_v2(ch_beir, beir_pairs["occ_idx"])
        ch2_adv = add_cheap_v2(ch_adv, adv_pairs["occ_idx"])

        t0 = time.perf_counter()
        m_l2_v2, mu_l2_v2, sd_l2_v2 = fit_tabular_model(
            ch2_sup[is_tr], y_soft[is_tr], w_sup[is_tr],
            ch2_sup[is_dev], y_bin[is_dev].astype(np.float32),
            epochs=22, depth=3, hidden=128, seed=43,
        )
        l2_v2_fit_s = round(time.perf_counter() - t0, 2)
        l2_v2_dev = score_cheap_model(m_l2_v2, mu_l2_v2, sd_l2_v2, ch2_sup[is_dev])
        t_inf0 = time.perf_counter()
        l2_v2_beir = score_cheap_model(m_l2_v2, mu_l2_v2, sd_l2_v2, ch2_beir)
        l2_v2_inf_ms = round((time.perf_counter() - t_inf0) * 1000.0, 2)
        l2_v2_adv = score_cheap_model(m_l2_v2, mu_l2_v2, sd_l2_v2, ch2_adv)
        l2_v2_info = {
            "arm": "L2_cheap_v2",
            "trainable_params": sum(p.numel() for p in m_l2_v2.parameters()),
            "fit_seconds": l2_v2_fit_s,
            "cpu_score_318k_ms": l2_v2_inf_ms,
            "sup_dev_metrics": compute_scalar_metrics(y_bin[dev_idx], l2_v2_dev, sup_pairs["is_swords"][dev_idx]),
        }
        print(f"  L2_cheap_v2: {l2_v2_info}", flush=True)

        # L3_ub_v2
        ub_sc2_sup, ub_sc2_beir, ub_sc2_adv = build_ub_scalars(sup_pairs, beir_pairs, adv_pairs, ub_vocab, ub_sup, ub_beir, ub_adv, include_mlm=True)
        m_l3_v2 = DualProjectionGate(768, 768, ub_sc2_sup.shape[1], proj_dim=64, hidden=128, linear_only=False, use_dual_l14=False)
        l3_v2_info, l3_v2_dev, l3_v2_beir, l3_v2_adv = fit_and_score_neural(
            "L3_ub_v2", m_l3_v2,
            ub_sup["h_focal"], ub_sup["h_qmean"], ub_vocab["e_word"], ub_vocab["e_word"], ub_sc2_sup, sup_pairs, data["sup_occ_to_ctx"],
            ub_beir["h_focal"], ub_beir["h_qmean"], ub_sc2_beir, beir_pairs, data["beir_occ_to_q"],
            ub_adv["h_focal"], ub_adv["h_qmean"], ub_sc2_adv, adv_pairs,
            soft_target=True, pair_loss_wt=0.35, epochs=18, lr=2e-3, seed=43,
        )
        print(f"  L3_ub_v2: {l3_v2_info}", flush=True)

        # L4_lfm3_v2
        lf_sc2_sup, lf_sc2_beir, lf_sc2_adv = build_lfm3_scalars(sup_pairs, beir_pairs, adv_pairs, lf_vocab, lf_sup, lf_beir, lf_adv, include_lm=True)
        m_l4_v2 = DualProjectionGate(2048, 2048, lf_sc2_sup.shape[1], proj_dim=48, hidden=128, linear_only=False, use_dual_l14=True)
        l4_v2_info, l4_v2_dev, l4_v2_beir, l4_v2_adv = fit_and_score_neural(
            "L4_lfm3_v2", m_l4_v2,
            lf_sup["h15_focal"], lf_sup["h15_end"], lf_vocab["e15_word"], lf_vocab["e15_word"], lf_sc2_sup, sup_pairs, data["sup_occ_to_ctx"],
            lf_beir["h15_focal"], lf_beir["h15_end"], lf_sc2_beir, beir_pairs, data["beir_occ_to_q"],
            lf_adv["h15_focal"], lf_adv["h15_end"], lf_sc2_adv, adv_pairs,
            l14_sup=lf_sup["h14_focal"], l14_beir=lf_beir["h14_focal"], l14_adv=lf_adv["h14_focal"],
            soft_target=True, pair_loss_wt=0.35, epochs=18, lr=1.5e-3, seed=43,
        )
        print(f"  L4_lfm3_v2: {l4_v2_info}", flush=True)

        # Cache v2 scores for Round 3 policy/cascade diagnostics
        save_bin(SCORES_DIR / "l2_v2.bin", l2_v2_beir)
        save_bin(SCORES_DIR / "l3_v2.bin", l3_v2_beir)
        save_bin(SCORES_DIR / "l4_v2.bin", l4_v2_beir)
        np.savez(SCORES_DIR / "v2_adv_scores.npz", l2=l2_v2_adv, l3=l3_v2_adv, l4=l4_v2_adv)

        r2_qps = run_qps_eval(
            {
                "L2_cheap_v2": SCORES_DIR / "l2_v2.bin",
                "L3_ub_v2": SCORES_DIR / "l3_v2.bin",
                "L4_lfm3_v2": SCORES_DIR / "l4_v2.bin",
            },
            RESULTS_DIR / "round2_qps.json",
        )
        print_matched_table(r2_qps)
        all_logs["round2"] = {"models": [l2_v2_info, l3_v2_info, l4_v2_info]}

    # ---------------- ROUND 3 ----------------
    if 3 in args.rounds:
        print("\n=== ROUND 3: Retrieval-Aware IDF & Hygiene Policy + Selective Cascade (v3) ===", flush=True)
        l2_v2_beir = np.fromfile(SCORES_DIR / "l2_v2.bin", dtype=np.float32)
        l3_v2_beir = np.fromfile(SCORES_DIR / "l3_v2.bin", dtype=np.float32)
        l4_v2_beir = np.fromfile(SCORES_DIR / "l4_v2.bin", dtype=np.float32)
        v2_adv = dict(np.load(SCORES_DIR / "v2_adv_scores.npz"))

        print("  Loading/building label-blind per-corpus term IDF...", flush=True)
        ds_idf = load_or_build_corpus_idf(data["vocab_words"], beir_pairs)

        # Identical query-time, zero-qrel retrieval-aware policy applied uniformly to all arms:
        # 1) Never expand stopword/ultra-short src or into stopword/ultra-short dst (<=2 chars)
        # 2) Suppress antonym/polarity flip pairs
        # 3) Label-blind corpus IDF blast-radius guard: idf_src >= 3.0, idf_dst >= 4.0, idf_dst >= idf_src - 0.5
        # 4) Polysemy / specificity penalty: 0.05*log1p(fanout(src)) + 0.06*max(0, 5.5 - idf_dst)
        # 5) Enforce 3-way margin gate (candidates below ABSTAIN floor 0.30 -> 0.0)
        vw = data["vocab_words"]
        beir_qs = data["beir_qs"]
        q_idx_arr = beir_pairs["q_idx"].tolist()
        src_id_arr = beir_pairs["src_id"].tolist()
        dst_id_arr = beir_pairs["dst_id"].tolist()

        n_beir = len(src_id_arr)
        hygiene_mult = np.ones(n_beir, dtype=np.float32)
        poly_pen = np.zeros(n_beir, dtype=np.float32)
        idf_src_arr = np.zeros(n_beir, dtype=np.float32)
        idf_dst_arr = np.zeros(n_beir, dtype=np.float32)
        ds_pair_list = [beir_qs[qi]["dataset"] for qi in q_idx_arr]

        for i, (dn, sid, did) in enumerate(zip(ds_pair_list, src_id_arr, dst_id_arr)):
            sw = vw[sid]
            dw = vw[did]
            imap = ds_idf[dn]
            isrc = imap[sw]
            idst = imap[dw]
            idf_src_arr[i] = isrc
            idf_dst_arr[i] = idst
            if (
                sw in STOPWORDS
                or dw in STOPWORDS
                or len(sw) <= 2
                or len(dw) <= 2
                or (sw, dw) in ANTONYM_PAIRS
                or isrc < 3.0
                or idst < 4.0
                or idst < (isrc - 0.5)
            ):
                hygiene_mult[i] = 0.0
            else:
                fan = fanout_map.get(sw, 1)
                poly_pen[i] = 0.05 * math.log1p(fan) + 0.06 * max(0.0, 5.5 - idst)

        # Log per-dataset survival before QPS evaluation
        survival_by_ds: dict[str, dict] = {}
        ds_totals: Counter[str] = Counter(ds_pair_list)
        ds_hyg_kept: Counter[str] = Counter()
        for dn, hm in zip(ds_pair_list, hygiene_mult.tolist()):
            if hm > 0.0:
                ds_hyg_kept[dn] += 1
        print("  Hygiene + IDF survival per dataset:", flush=True)
        for dn in sorted(ds_totals):
            tot = ds_totals[dn]
            kept = ds_hyg_kept[dn]
            pct = 100.0 * kept / max(1, tot)
            survival_by_ds[dn] = {"total": tot, "hygiene_idf_kept": kept, "kept_pct": round(pct, 2)}
            print(f"    {dn:10s}: {kept:6d} / {tot:6d} ({pct:5.2f}%)", flush=True)

        def apply_v3_policy(raw_scores: np.ndarray) -> np.ndarray:
            adj = np.clip(raw_scores - poly_pen, 0.0, 1.0) * hygiene_mult
            return np.where(adj >= 0.30, adj, 0.0).astype(np.float32)

        l2_v3_beir = apply_v3_policy(l2_v2_beir)
        l3_v3_beir = apply_v3_policy(l3_v2_beir)
        l4_v3_beir = apply_v3_policy(l4_v2_beir)

        # Selective Cascades:
        # - L_cascade_l2_ub: cheap L2 screens out obvious rejects (l2 < 0.25 -> 0.0, saving UB compute); survivors use 0.75*L3 + 0.25*L2
        # - L_cascade_ub_lfm3: L3 handles easy cases; L4 LFM3 invoked selectively on uncertain band / complex polarity (0.25 <= L3 <= 0.75 or neg/modal), using 0.50*L3 + 0.50*L4
        l2_pass_mask = l2_v2_beir >= 0.25
        cas_l2_l3 = np.where(l2_pass_mask, apply_v3_policy(0.75 * l3_v2_beir + 0.25 * l2_v2_beir), 0.0).astype(np.float32)

        lf_beir_flags = (lf_beir["text_neg_flag"][beir_pairs["q_idx"]] > 0) | (lf_beir["text_modal_flag"][beir_pairs["q_idx"]] > 0)
        l4_needed = (l3_v2_beir >= 0.25) & ((l3_v2_beir <= 0.75) | lf_beir_flags)
        cas_l3_l4_blend = np.where(l4_needed, 0.50 * l3_v2_beir + 0.50 * l4_v2_beir, l3_v2_beir)
        cas_l3_l4 = apply_v3_policy(cas_l3_l4_blend)

        arm_arrays = {
            "L2_cheap_v3": l2_v3_beir,
            "L3_ub_v3": l3_v3_beir,
            "L4_lfm3_v3": l4_v3_beir,
            "L_cascade_l2_ub": cas_l2_l3,
            "L_cascade_ub_lfm3": cas_l3_l4,
        }
        arm_paths = {
            "L2_cheap_v3": save_bin(SCORES_DIR / "l2_v3.bin", l2_v3_beir),
            "L3_ub_v3": save_bin(SCORES_DIR / "l3_v3.bin", l3_v3_beir),
            "L4_lfm3_v3": save_bin(SCORES_DIR / "l4_v3.bin", l4_v3_beir),
            "L_cascade_l2_ub": save_bin(SCORES_DIR / "cas_l2_l3.bin", cas_l2_l3),
            "L_cascade_ub_lfm3": save_bin(SCORES_DIR / "cas_l3_l4.bin", cas_l3_l4),
        }
        arm_positive_survival: dict[str, dict] = {}
        print("  Surviving positive (>0.30) candidate counts per arm (overall & by dataset):", flush=True)
        ds_np = np.array(ds_pair_list)
        for aname, arr in arm_arrays.items():
            pos_mask = arr > 0.0
            per_ds_pos = {dn: int((pos_mask & (ds_np == dn)).sum()) for dn in sorted(ds_totals)}
            arm_positive_survival[aname] = {"total_positive": int(pos_mask.sum()), "per_dataset": per_ds_pos}
            print(f"    {aname:18s}: {int(pos_mask.sum()):6d} -> {per_ds_pos}", flush=True)

        r3_qps = run_qps_eval(arm_paths, RESULTS_DIR / "round3_qps.json")
        print_matched_table(r3_qps)

        # Adversarial 36 evaluation (raw_v2_at_050, v3_at_050, and v3_at_b1000)
        adv_cases = data["adv_cases"]
        adv_hyg = np.ones(len(adv_cases), dtype=np.float32)
        adv_pen = np.zeros(len(adv_cases), dtype=np.float32)
        for i, c in enumerate(adv_cases):
            sw, dw = c["src_tok"], c["dst_tok"]
            if sw in STOPWORDS or dw in STOPWORDS or len(sw) <= 2 or len(dw) <= 2 or (sw, dw) in ANTONYM_PAIRS:
                adv_hyg[i] = 0.0
            else:
                adv_pen[i] = 0.05 * math.log1p(fanout_map.get(sw, 1))

        def adv_v3(s: np.ndarray) -> np.ndarray:
            a = np.clip(s - adv_pen, 0.0, 1.0) * adv_hyg
            return np.where(a >= 0.30, a, 0.0).astype(np.float32)

        taus_b1000: dict[str, float] = {}
        b1000_note: dict[str, dict] = {}
        for arm in r3_qps["arms"]:
            nm = arm["arm"]
            bm = next((m["point"] for m in arm["matched_budgets"] if m["budget_max_new_nonrel_at_10"] == 1000), None)
            active_under = [
                p for p in arm["frontier"]
                if p["new_nonrel_pulls_at_10"] <= 1000 and p["allowed_pairs"] > 0
            ]
            active_best = (
                max(active_under, key=lambda p: (p["recovered_rel_at_10"], p["net_gain_at_10"]))
                if active_under
                else None
            )
            if bm is not None and bm["allowed_pairs"] > 0:
                taus_b1000[nm] = float(bm["threshold"])
                b1000_note[nm] = {"source": "matched_b1000", "allowed_pairs": bm["allowed_pairs"], "threshold": bm["threshold"]}
            elif active_best is not None:
                taus_b1000[nm] = float(active_best["threshold"])
                b1000_note[nm] = {
                    "source": "highest_recall_active_under_b1000_fallback",
                    "matched_b1000_allowed_pairs": 0 if bm is None else bm["allowed_pairs"],
                    "active_allowed_pairs": active_best["allowed_pairs"],
                    "threshold": active_best["threshold"],
                }
            else:
                taus_b1000[nm] = 0.50
                b1000_note[nm] = {"source": "default_050_fallback", "threshold": 0.50}

        raw_v2_at_050 = evaluate_adversarial_36(
            data,
            {"L2_cheap_v2": v2_adv["l2"], "L3_ub_v2": v2_adv["l3"], "L4_lfm3_v2": v2_adv["l4"]},
            {"L2_cheap_v2": 0.50, "L3_ub_v2": 0.50, "L4_lfm3_v2": 0.50},
        )
        v3_at_050 = evaluate_adversarial_36(
            data,
            {"L2_cheap_v3": adv_v3(v2_adv["l2"]), "L3_ub_v3": adv_v3(v2_adv["l3"]), "L4_lfm3_v3": adv_v3(v2_adv["l4"])},
            {"L2_cheap_v3": 0.50, "L3_ub_v3": 0.50, "L4_lfm3_v3": 0.50},
        )
        v3_at_b1000 = evaluate_adversarial_36(
            data,
            {"L2_cheap_v3": adv_v3(v2_adv["l2"]), "L3_ub_v3": adv_v3(v2_adv["l3"]), "L4_lfm3_v3": adv_v3(v2_adv["l4"])},
            {k: taus_b1000[k] for k in ("L2_cheap_v3", "L3_ub_v3", "L4_lfm3_v3")},
        )
        for label, ev in [("raw_v2@0.50", raw_v2_at_050), ("v3@0.50", v3_at_050), ("v3@B<=1000", v3_at_b1000)]:
            print(f"  Adversarial 32 single-token [{label}]:", flush=True)
            for k, v in ev.items():
                print(f"    {k:12s} (tau={v['threshold']:.3f}): {v['single_token_pass']}/{v['single_token_total']} passed -> {v['by_category']}", flush=True)

        all_logs["round3"] = {
            "survival_by_dataset": survival_by_ds,
            "arm_positive_survival": arm_positive_survival,
            "cascade_l2_pass_rate": round(float(l2_pass_mask.mean()), 4),
            "cascade_l4_escalation_rate": round(float(l4_needed.mean()), 4),
            "b1000_threshold_notes": b1000_note,
            "adversarial_eval": {
                "raw_v2_at_050": raw_v2_at_050,
                "v3_at_050": v3_at_050,
                "v3_at_b1000": v3_at_b1000,
            },
        }

    # ---------------- ROUND 3b (rounds arg 4) ----------------
    if 4 in args.rounds:
        print("\n=== ROUND 3b: Query-Relative IDF + Vague-Filler Filter + Cascade (v3b) ===", flush=True)
        VAGUE_CONVERSATIONAL = frozenset({
            "good", "great", "nice", "bad", "well", "really", "actually", "very", "just", "simply",
            "only", "also", "quite", "rather", "pretty", "think", "believe", "feel", "seem", "look",
            "want", "need", "desire", "get", "got", "become", "make", "made", "take", "took",
            "give", "gave", "go", "going", "come", "came", "work", "try", "use", "find", "know",
            "say", "said", "tell", "told", "ask", "asked", "see", "saw", "keep", "kept", "put",
            "set", "let", "way", "ways", "thing", "things", "kind", "sort", "lot", "lots",
            "someone", "somebody", "anyone", "anybody", "something", "anything", "everything", "nothing",
            "always", "ever", "often", "usually", "frequently", "different", "other", "big", "large",
            "small", "little", "long", "far", "high", "low", "new", "old", "real", "actual",
        })
        l2_v2_beir = np.fromfile(SCORES_DIR / "l2_v2.bin", dtype=np.float32)
        l3_v2_beir = np.fromfile(SCORES_DIR / "l3_v2.bin", dtype=np.float32)
        l4_v2_beir = np.fromfile(SCORES_DIR / "l4_v2.bin", dtype=np.float32)
        v2_adv = dict(np.load(SCORES_DIR / "v2_adv_scores.npz"))
        ds_idf = load_or_build_corpus_idf(data["vocab_words"], beir_pairs)

        vw = data["vocab_words"]
        beir_qs = data["beir_qs"]
        tok_re = re.compile(r"[a-z0-9_]+")
        q_mean_idf = np.zeros(len(beir_qs), dtype=np.float32)
        for qi, q in enumerate(beir_qs):
            imap = ds_idf[q["dataset"]]
            vals = [imap[w] for w in tok_re.findall(q["text"].lower()) if w not in STOPWORDS and len(w) > 2 and w in imap]
            q_mean_idf[qi] = float(np.mean(vals)) if vals else 0.0

        q_idx_arr = beir_pairs["q_idx"].tolist()
        src_id_arr = beir_pairs["src_id"].tolist()
        dst_id_arr = beir_pairs["dst_id"].tolist()
        n_beir = len(src_id_arr)
        hyg3b = np.ones(n_beir, dtype=np.float32)
        pen3b = np.zeros(n_beir, dtype=np.float32)
        ds_pair_list = [beir_qs[qi]["dataset"] for qi in q_idx_arr]

        for i, (qi, dn, sid, did) in enumerate(zip(q_idx_arr, ds_pair_list, src_id_arr, dst_id_arr)):
            sw = vw[sid]
            dw = vw[did]
            imap = ds_idf[dn]
            isrc = imap[sw]
            idst = imap[dw]
            if (
                sw in STOPWORDS
                or dw in STOPWORDS
                or sw in VAGUE_CONVERSATIONAL
                or dw in VAGUE_CONVERSATIONAL
                or len(sw) <= 2
                or len(dw) <= 2
                or (sw, dw) in ANTONYM_PAIRS
                or isrc < max(3.5, float(q_mean_idf[qi]))
                or idst < 4.5
                or idst < isrc
            ):
                hyg3b[i] = 0.0
            else:
                pen3b[i] = 0.04 * math.log1p(fanout_map.get(sw, 1))

        survival_3b: dict[str, dict] = {}
        ds_totals: Counter[str] = Counter(ds_pair_list)
        ds_kept: Counter[str] = Counter()
        for dn, hm in zip(ds_pair_list, hyg3b.tolist()):
            if hm > 0.0:
                ds_kept[dn] += 1
        print("  v3b survival per dataset:", flush=True)
        for dn in sorted(ds_totals):
            tot, kcnt = ds_totals[dn], ds_kept[dn]
            survival_3b[dn] = {"total": tot, "kept": kcnt, "kept_pct": round(100.0 * kcnt / max(1, tot), 2)}
            print(f"    {dn:10s}: {kcnt:6d} / {tot:6d} ({survival_3b[dn]['kept_pct']:5.2f}%)", flush=True)

        def apply_v3b(raw_scores: np.ndarray) -> np.ndarray:
            adj = np.clip(raw_scores - pen3b, 0.0, 1.0) * hyg3b
            return np.where(adj >= 0.35, adj, 0.0).astype(np.float32)

        l2_v3b = apply_v3b(l2_v2_beir)
        l3_v3b = apply_v3b(l3_v2_beir)
        l4_v3b = apply_v3b(l4_v2_beir)
        l2_pass = l2_v2_beir >= 0.25
        cas_l2_l3_3b = np.where(l2_pass, apply_v3b(0.75 * l3_v2_beir + 0.25 * l2_v2_beir), 0.0).astype(np.float32)
        lf_beir_flags = (lf_beir["text_neg_flag"][beir_pairs["q_idx"]] > 0) | (lf_beir["text_modal_flag"][beir_pairs["q_idx"]] > 0)
        l4_needed = (l3_v2_beir >= 0.25) & ((l3_v2_beir <= 0.75) | lf_beir_flags)
        cas_l3_l4_3b = apply_v3b(np.where(l4_needed, 0.50 * l3_v2_beir + 0.50 * l4_v2_beir, l3_v2_beir))

        arm_arrays_3b = {
            "L2_cheap_v3b": l2_v3b,
            "L3_ub_v3b": l3_v3b,
            "L4_lfm3_v3b": l4_v3b,
            "L_cascade_l2_ub_v3b": cas_l2_l3_3b,
            "L_cascade_ub_lfm3_v3b": cas_l3_l4_3b,
        }
        arm_paths_3b = {nm: save_bin(SCORES_DIR / f"{nm.lower()}.bin", arr) for nm, arr in arm_arrays_3b.items()}
        ds_np = np.array(ds_pair_list)
        arm_pos_3b = {}
        for aname, arr in arm_arrays_3b.items():
            pm = arr > 0.0
            per_ds = {dn: int((pm & (ds_np == dn)).sum()) for dn in sorted(ds_totals)}
            arm_pos_3b[aname] = {"total_positive": int(pm.sum()), "per_dataset": per_ds}
            print(f"    {aname:22s}: {int(pm.sum()):6d} -> {per_ds}", flush=True)

        r3b_qps = run_qps_eval(arm_paths_3b, RESULTS_DIR / "round3b_qps.json")
        print_matched_table(r3b_qps)

        # Evaluate adv_36 under v3b B<=1000 thresholds
        adv_cases = data["adv_cases"]
        adv_hyg3b = np.ones(len(adv_cases), dtype=np.float32)
        adv_pen3b = np.zeros(len(adv_cases), dtype=np.float32)
        for i, c in enumerate(adv_cases):
            sw, dw = c["src_tok"], c["dst_tok"]
            if sw in STOPWORDS or dw in STOPWORDS or sw in VAGUE_CONVERSATIONAL or dw in VAGUE_CONVERSATIONAL or len(sw) <= 2 or len(dw) <= 2 or (sw, dw) in ANTONYM_PAIRS:
                adv_hyg3b[i] = 0.0
            else:
                adv_pen3b[i] = 0.04 * math.log1p(fanout_map.get(sw, 1))

        def adv_v3b(s: np.ndarray) -> np.ndarray:
            a = np.clip(s - adv_pen3b, 0.0, 1.0) * adv_hyg3b
            return np.where(a >= 0.35, a, 0.0).astype(np.float32)

        taus_3b = {}
        for arm in r3b_qps["arms"]:
            nm = arm["arm"]
            bm = next((m["point"] for m in arm["matched_budgets"] if m["budget_max_new_nonrel_at_10"] == 1000), None)
            taus_3b[nm] = float(bm["threshold"]) if (bm is not None and bm["allowed_pairs"] > 0) else 0.50

        adv_eval_3b = evaluate_adversarial_36(
            data,
            {"L2_cheap_v3b": adv_v3b(v2_adv["l2"]), "L3_ub_v3b": adv_v3b(v2_adv["l3"]), "L4_lfm3_v3b": adv_v3b(v2_adv["l4"])},
            {k: taus_3b[k] for k in ("L2_cheap_v3b", "L3_ub_v3b", "L4_lfm3_v3b")},
        )
        for k, v in adv_eval_3b.items():
            print(f"  Adversarial 32 single-token v3b@B<=1000 ({k}, tau={v['threshold']:.3f}): {v['single_token_pass']}/{v['single_token_total']} -> {v['by_category']}", flush=True)

        all_logs["round3b"] = {
            "survival_by_dataset": survival_3b,
            "arm_positive_survival": arm_pos_3b,
            "adversarial_eval_b1000": adv_eval_3b,
        }

    # Merge/update training summary
    summary_path = RESULTS_DIR / "hillclimb_summary.json"
    prev = json.loads(summary_path.read_text(encoding="utf-8")) if summary_path.is_file() else {}
    prev.update(all_logs)
    summary_path.write_text(json.dumps(prev, indent=2) + "\n", encoding="utf-8")
    print(f"\nSaved {summary_path}", flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
