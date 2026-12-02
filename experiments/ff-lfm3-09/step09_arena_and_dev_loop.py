"""FF-LFM3-09 Step A-D: Precommit TERMINAL_09 Seal + Strict DEV_09 Optimization Arena & Pareto Frontier."""
import gc
from pathlib import Path
import time

import numpy as np
import torch

from common09 import (
    ARTIFACTS_DIR,
    HERE,
    LFM3Extractor,
    compile_negation_and_modality,
    ensure_09_dirs,
    extract_09_dual_depth,
    read_json,
    write_json,
)
from eval09 import (
    TERMINAL_MANIFEST_PATH,
    build_episode_dataset,
    build_terminal_manifest,
    compute_pareto_and_leaderboard,
    extract_13_scorecard,
    load_dual_checkpoint,
    oracle_receipts_for_episodes,
    save_dual_checkpoint,
    score_system,
    verify_dual_feature_abi_parity,
)
from models09 import (
    LexicalHybridGrounder,
    SymbolicBoundedGrounder,
    combine_iter4_hybrid,
    fit_dual_model,
    run_dual_inference,
)
from provider08 import D2GroundingProvider
import worlds_05 as w05
import worlds_09 as w09


def _worst_regime_acc(summary: dict) -> float:
    return float(min(v["accuracy"] for v in summary["action_by_regime"].values()))


def _arena_entry(
    name: str,
    summary_dev8: dict,
    summary_stress: dict,
    parameters: int,
    fit_seconds: float,
    inference_seconds: float,
    note: str = "",
) -> dict:
    sc = extract_13_scorecard(summary_dev8, mode="dev_ff08")
    n_p_tot = summary_dev8["n_premises"] + summary_stress["n_premises"]
    return {
        "system": name,
        "parameters": int(parameters),
        "fit_seconds": float(fit_seconds),
        "inference_seconds": float(inference_seconds),
        "ms_per_premise": float(1000.0 * inference_seconds / max(1, n_p_tot)),
        "premise_acc": float(summary_dev8["premise_overall"]["accuracy"]),
        "action_acc": float(summary_dev8["action_overall"]["accuracy"]),
        "false_applicable_rate": float(summary_dev8["action_overall"]["false_applicable_rate"] or 0.0),
        "false_blocked_rate": float(summary_dev8["action_overall"]["false_blocked_rate"] or 0.0),
        "worst_regime_acc": _worst_regime_acc(summary_dev8),
        "dev09_stress_action_acc": float(summary_stress["action_overall"]["accuracy"]),
        "dev09_stress_premise_acc": float(summary_stress["premise_overall"]["accuracy"]),
        "green_count_13": int(sc["green_count"]),
        "scorecard_13": sc["metrics"],
        "note": note,
    }


def main():
    ensure_09_dirs()
    t_total = time.perf_counter()

    # --------------------------------------------------------------------------
    # STEP A: Precommit TERMINAL_09 SHA256 Integrity Seal BEFORE any dev work!
    # --------------------------------------------------------------------------
    term_eps = w09.generate_09_terminal_episodes(n_families=40)
    manifest = build_terminal_manifest(term_eps)
    write_json(TERMINAL_MANIFEST_PATH, manifest)
    print(
        f"[SEAL] TERMINAL_09 manifest written: eps={manifest['n_episodes']} "
        f"prem={manifest['n_premises']} sha256={manifest['sha256'][:16]}...",
        flush=True,
    )
    del term_eps
    gc.collect()

    # --------------------------------------------------------------------------
    # STEP B: Build TRAIN_09 & DEV_09 Prompts, Extract & Train Neural Iter 2-4
    # --------------------------------------------------------------------------
    rows_tr = w09.build_09_train_curriculum(n_families=260)
    built_tr, anns_tr, unique_tr, t2u_tr, uids_tr = [], [], [], {}, []
    for r in rows_tr:
        cm = compile_negation_and_modality(r["question"])
        qn = cm["normalized_question"]
        sel = w09.select_item_conditioned_09(r["observation_text"], r["question"])
        built = w05.build_prompt_with_sentence_spans(sel, qn)
        ann = w09.annotate_gold_spans_09(built, r["question"], max_span_words=4)
        built_tr.append(built)
        anns_tr.append(ann)
        txt = built["text"]
        if txt not in t2u_tr:
            t2u_tr[txt] = len(unique_tr)
            unique_tr.append(built)
        uids_tr.append(t2u_tr[txt])
    u_tr = np.asarray(uids_tr, dtype=np.int64)
    print(f"[TRAIN_09] rows={len(rows_tr)} unique_prompts={len(unique_tr)}", flush=True)

    dev_ff08, dev09_stress = w09.generate_09_dev_suites()
    n_ep_dev8 = len(dev_ff08)
    dev_all = dev_ff08 + dev09_stress
    built_dev_n, eval_dev_n, inf_dev_n, slices_dev_n, uniq_dev_n, uids_dev_n = build_episode_dataset(
        dev_all, use_norm_compiler=True, raw_operator_fallback=False
    )
    slices_dev8 = slices_dev_n[:n_ep_dev8]
    slices_stress = slices_dev_n[n_ep_dev8:]
    split_prem = slices_dev8[-1][1]
    eval_dev8, inf_dev8 = eval_dev_n[:split_prem], inf_dev_n[:split_prem]
    eval_stress, inf_stress = eval_dev_n[split_prem:], inf_dev_n[split_prem:]
    uids_dev8, uids_stress = uids_dev_n[:split_prem], uids_dev_n[split_prem:]
    print(
        f"[DEV_09] dev_ff08 eps={len(dev_ff08)} prem={len(eval_dev8)} | "
        f"dev09_stress eps={len(dev09_stress)} prem={len(eval_stress)} | unique_norm={len(uniq_dev_n)}",
        flush=True,
    )

    ckpt_p2 = ARTIFACTS_DIR / "ckpt_Iter2_DualDepth_D2Plus.pt"
    ckpt_p3 = ARTIFACTS_DIR / "ckpt_Iter3_QueryAnchored_Antisym.pt"
    ckpt_p4 = ARTIFACTS_DIR / "ckpt_Iter4_OrderedPredVoice.pt"

    ext = LFM3Extractor(device="cuda")
    if ckpt_p2.exists() and ckpt_p3.exists() and ckpt_p4.exists():
        bundle_iter2 = load_dual_checkpoint(ckpt_p2)
        bundle_iter3 = load_dual_checkpoint(ckpt_p3)
        bundle_iter4_v = load_dual_checkpoint(ckpt_p4)
        ckpt_hashes = {
            "Iter2_DualDepth_D2Plus": bundle_iter2["checkpoint_sha256"],
            "Iter3_QueryAnchored_Antisym": bundle_iter3["checkpoint_sha256"],
            "Iter4_OrderedPredVoice": bundle_iter4_v["checkpoint_sha256"],
        }
        print("[CKPT] Loaded existing trained checkpoints cleanly", flush=True)
    else:
        feat_tr = extract_09_dual_depth(ext, unique_tr, batch_size=16, max_span_words=4)
        print(f"[TRAIN_09] extracted L14+L15 in {feat_tr['extract_seconds']:.1f}s", flush=True)

        bundle_iter2 = fit_dual_model("dual_d2", feat_tr, u_tr, rows_tr, anns_tr, epochs=240, seed=20261117, device_str="cuda")
        print(f"[FIT] Iter2 DualDepth D2+ params={bundle_iter2['parameters']} sec={bundle_iter2['fit_seconds']:.1f}s", flush=True)

        bundle_iter3 = fit_dual_model("query_anchored", feat_tr, u_tr, rows_tr, anns_tr, epochs=260, seed=20261118, device_str="cuda")
        print(f"[FIT] Iter3 QueryAnchored Antisym params={bundle_iter3['parameters']} sec={bundle_iter3['fit_seconds']:.1f}s", flush=True)

        bundle_iter4_v = fit_dual_model("ordered_voice", feat_tr, u_tr, rows_tr, anns_tr, epochs=240, seed=20261119, device_str="cuda")
        print(f"[FIT] Iter4 OrderedPredVoice params={bundle_iter4_v['parameters']} sec={bundle_iter4_v['fit_seconds']:.1f}s", flush=True)

        ckpt_hashes = {
            "Iter2_DualDepth_D2Plus": save_dual_checkpoint(ckpt_p2, bundle_iter2),
            "Iter3_QueryAnchored_Antisym": save_dual_checkpoint(ckpt_p3, bundle_iter3),
            "Iter4_OrderedPredVoice": save_dual_checkpoint(ckpt_p4, bundle_iter4_v),
        }

        del feat_tr
        gc.collect()
        torch.cuda.empty_cache()

    # Runtime Dual-Depth Feature-ABI parity test before bulk DEV_09 extraction
    sent_idxs = np.linspace(0, len(uniq_dev_n) - 1, 24, dtype=int).tolist()
    sentinels = [uniq_dev_n[i] for i in sent_idxs]
    abi_report = verify_dual_feature_abi_parity(ext, bundle_iter3, sentinels)
    assert abi_report["abi_passed"], f"Dual-Depth Feature-ABI check failed: {abi_report}"
    print(
        f"[ABI] Dual L14+L15 parity OK max_diffs=(q14={abi_report['max_q_l14_diff']:.4f}, "
        f"q15={abi_report['max_q_l15_diff']:.4f}) flips={abi_report['decision_flips']}",
        flush=True,
    )

    # --------------------------------------------------------------------------
    # STEP C: Extract DEV_09 Norm Features + Evaluate Controls & Iter 1..4
    # --------------------------------------------------------------------------
    feat_dev_n = extract_09_dual_depth(ext, uniq_dev_n, batch_size=16, max_span_words=4)
    print(f"[DEV_09 Norm] extracted {len(uniq_dev_n)} prompts in {feat_dev_n['extract_seconds']:.1f}s", flush=True)

    # Keep ext on GPU yet for raw Iter0 right after freeing feat_dev_n
    systems_dev8 = {}
    systems_stress = {}
    arena_entries = []

    # Controls: ExactOracleRule, SymbolicBoundedGrounder, LexicalHybridGrounder
    ora_all = oracle_receipts_for_episodes(dev_all, slices_dev_n, eval_dev_n)
    ora_d8, _, _ = score_system("ExactOracleRule", dev_ff08, ora_all[:split_prem], slices_dev8, eval_dev8)
    ora_st, _, _ = score_system("ExactOracleRule", dev09_stress, ora_all[split_prem:], [(a - split_prem, b - split_prem) for a, b in slices_stress], eval_stress)
    systems_dev8["ExactOracleRule"] = ora_d8
    systems_stress["ExactOracleRule"] = ora_st
    arena_entries.append(_arena_entry("ExactOracleRule", ora_d8, ora_st, 0, 0.0, 0.0, "Oracle rule upper bound"))

    sym_bnd = SymbolicBoundedGrounder()
    sym_rec, sym_sec = sym_bnd.ground_premises([r["observation_text"] for e in dev_all for r in [e] * len(e["premises"])], inf_dev_n)
    sym_d8, _, _ = score_system("Control_SymbolicBounded", dev_ff08, sym_rec[:split_prem], slices_dev8, eval_dev8)
    sym_st, _, _ = score_system("Control_SymbolicBounded", dev09_stress, sym_rec[split_prem:], [(a - split_prem, b - split_prem) for a, b in slices_stress], eval_stress)
    systems_dev8["Control_SymbolicBounded"] = sym_d8
    systems_stress["Control_SymbolicBounded"] = sym_st
    arena_entries.append(_arena_entry("Control_SymbolicBounded", sym_d8, sym_st, 0, 0.0, sym_sec, "Known-grammar only symbolic comparator"))

    lex_hyb = LexicalHybridGrounder(dim=1024)
    lex_hyb.fit_on_train09(rows_tr, max_span_words=4, device_str="cuda")
    lex_rec, lex_sec = lex_hyb.ground_premises(built_dev_n, inf_dev_n, max_span_words=4)
    lex_d8, _, _ = score_system("Control_LexicalHybrid", dev_ff08, lex_rec[:split_prem], slices_dev8, eval_dev8)
    lex_st, _, _ = score_system("Control_LexicalHybrid", dev09_stress, lex_rec[split_prem:], [(a - split_prem, b - split_prem) for a, b in slices_stress], eval_stress)
    systems_dev8["Control_LexicalHybrid"] = lex_d8
    systems_stress["Control_LexicalHybrid"] = lex_st
    arena_entries.append(_arena_entry("Control_LexicalHybrid", lex_d8, lex_st, lex_hyb.parameters, lex_hyb.fit_seconds, lex_sec, "Char-ngram probes fit on TRAIN09 + NegCompiler"))

    # Iter 1: Frozen FF07 D2 + NegCompiler (zero retraining!)
    d2_prov = D2GroundingProvider()
    t0_d2 = time.perf_counter()
    it1_rec = d2_prov.ground_premises(feat_dev_n, uniq_dev_n, inf_dev_n, uids_dev_n, chunk_size=512)
    it1_sec = time.perf_counter() - t0_d2
    it1_d8, _, _ = score_system("Iter1_NegCompiler_D2", dev_ff08, it1_rec[:split_prem], slices_dev8, eval_dev8)
    it1_st, _, _ = score_system("Iter1_NegCompiler_D2", dev09_stress, it1_rec[split_prem:], [(a - split_prem, b - split_prem) for a, b in slices_stress], eval_stress)
    systems_dev8["Iter1_NegCompiler_D2"] = it1_d8
    systems_stress["Iter1_NegCompiler_D2"] = it1_st
    arena_entries.append(_arena_entry("Iter1_NegCompiler_D2", it1_d8, it1_st, d2_prov.parameters, 0.0, it1_sec, "Frozen FF07 D2 + symbolic Neg/Modal compiler"))

    # Iter 2, Iter 3, Iter 4 Voice
    slices_st_rel = [(a - split_prem, b - split_prem) for a, b in slices_stress]
    res_it2 = run_dual_inference(bundle_iter2, feat_dev_n, uniq_dev_n, inf_dev_n, uids_dev_n, chunk_size=256, device_str="cuda")
    it2_d8, _, _ = score_system("Iter2_DualDepth_D2Plus", dev_ff08, res_it2["receipts"][:split_prem], slices_dev8, eval_dev8)
    it2_st, _, _ = score_system("Iter2_DualDepth_D2Plus", dev09_stress, res_it2["receipts"][split_prem:], slices_st_rel, eval_stress)
    systems_dev8["Iter2_DualDepth_D2Plus"] = it2_d8
    systems_stress["Iter2_DualDepth_D2Plus"] = it2_st
    arena_entries.append(_arena_entry("Iter2_DualDepth_D2Plus", it2_d8, it2_st, bundle_iter2["parameters"], bundle_iter2["fit_seconds"], res_it2["inference_seconds"], "Dual L14+L15 Role pointers trained on TRAIN09"))

    res_it3 = run_dual_inference(bundle_iter3, feat_dev_n, uniq_dev_n, inf_dev_n, uids_dev_n, chunk_size=256, device_str="cuda")
    it3_d8, _, _ = score_system("Iter3_QueryAnchored_Antisym", dev_ff08, res_it3["receipts"][:split_prem], slices_dev8, eval_dev8)
    it3_st, _, _ = score_system("Iter3_QueryAnchored_Antisym", dev09_stress, res_it3["receipts"][split_prem:], slices_st_rel, eval_stress)
    systems_dev8["Iter3_QueryAnchored_Antisym"] = it3_d8
    systems_stress["Iter3_QueryAnchored_Antisym"] = it3_st
    arena_entries.append(_arena_entry("Iter3_QueryAnchored_Antisym", it3_d8, it3_st, bundle_iter3["parameters"], bundle_iter3["fit_seconds"], res_it3["inference_seconds"], "Query-anchored ArgumentGate + Antisymmetric Direction"))

    res_it4v = run_dual_inference(bundle_iter4_v, feat_dev_n, uniq_dev_n, inf_dev_n, uids_dev_n, chunk_size=256, device_str="cuda")
    it4v_d8, _, _ = score_system("Iter4_OrderedPredVoice", dev_ff08, res_it4v["receipts"][:split_prem], slices_dev8, eval_dev8)
    it4v_st, _, _ = score_system("Iter4_OrderedPredVoice", dev09_stress, res_it4v["receipts"][split_prem:], slices_st_rel, eval_stress)
    systems_dev8["Iter4_OrderedPredVoice"] = it4v_d8
    systems_stress["Iter4_OrderedPredVoice"] = it4v_st
    arena_entries.append(_arena_entry("Iter4_OrderedPredVoice", it4v_d8, it4v_st, bundle_iter4_v["parameters"], bundle_iter4_v["fit_seconds"], res_it4v["inference_seconds"], "Ordered candidate pointers + intervening-predicate voice router"))

    # Iter 4 Full Ensemble (unverified vs verified sweep on DEV_09)
    ens_params = bundle_iter3["parameters"] + bundle_iter4_v["parameters"]
    ens_fit = bundle_iter3["fit_seconds"] + bundle_iter4_v["fit_seconds"]
    base_inf_ens = res_it3["inference_seconds"] + res_it4v["inference_seconds"]

    res_full = combine_iter4_hybrid(res_it3, res_it4v, inf_dev_n, selective_verify=False)
    full_d8, _, _ = score_system("Iter4_Hybrid_Full", dev_ff08, res_full["receipts"][:split_prem], slices_dev8, eval_dev8)
    full_st, _, _ = score_system("Iter4_Hybrid_Full", dev09_stress, res_full["receipts"][split_prem:], slices_st_rel, eval_stress)
    systems_dev8["Iter4_Hybrid_Full"] = full_d8
    systems_stress["Iter4_Hybrid_Full"] = full_st
    arena_entries.append(_arena_entry("Iter4_Hybrid_Full", full_d8, full_st, ens_params, ens_fit, base_inf_ens + res_full["inference_seconds"], "65/35 log-odds ensemble (Iter3 + Iter4 Voice), no deferral"))

    # Sweep Selective Verification Thresholds strictly on DEV_09
    best_cfg = None
    best_key = None
    sweep_logs = []
    for tau_dir in (0.50, 0.85, 1.25, 1.65):
        for tau_q in (0.35, 0.45, 0.60, 0.80):
            res_v = combine_iter4_hybrid(res_it3, res_it4v, inf_dev_n, selective_verify=True, tau_dir=tau_dir, tau_q_ent=tau_q)
            v_d8, _, _ = score_system(f"Verify_d{tau_dir}_q{tau_q}", dev_ff08, res_v["receipts"][:split_prem], slices_dev8, eval_dev8)
            v_st, _, _ = score_system(f"Verify_d{tau_dir}_q{tau_q}", dev09_stress, res_v["receipts"][split_prem:], slices_st_rel, eval_stress)
            fa = float(v_d8["action_overall"]["false_applicable_rate"] or 0.0)
            fb = float(v_d8["action_overall"]["false_blocked_rate"] or 0.0)
            aa = float(v_d8["action_overall"]["accuracy"])
            sa = float(v_st["action_overall"]["accuracy"])
            sc = extract_13_scorecard(v_d8, mode="dev_ff08")
            sweep_logs.append(
                {
                    "tau_dir": tau_dir,
                    "tau_q_ent": tau_q,
                    "deferred_count": res_v["deferred_count"],
                    "action_acc": aa,
                    "premise_acc": float(v_d8["premise_overall"]["accuracy"]),
                    "false_applicable_rate": fa,
                    "false_blocked_rate": fb,
                    "dev09_stress_acc": sa,
                    "green_count_13": sc["green_count"],
                }
            )
            # Composite DEV objective: keep false_APP <= 0.015 & false_BLK <= 0.030 while maximizing action accuracy + stress acc
            safe_ok = (fa <= 0.015) and (fb <= 0.030)
            key = (safe_ok, sc["green_count"], round(aa + 0.3 * sa - 2.0 * fb - 3.0 * fa, 6))
            if best_key is None or key > best_key:
                best_key = key
                best_cfg = {"tau_dir": tau_dir, "tau_q_ent": tau_q, "res": res_v, "d8": v_d8, "st": v_st}

    best_cfg["d8"]["system"] = "Iter4_Hybrid_Verified"
    best_cfg["st"]["system"] = "Iter4_Hybrid_Verified"
    systems_dev8["Iter4_Hybrid_Verified"] = best_cfg["d8"]
    systems_stress["Iter4_Hybrid_Verified"] = best_cfg["st"]
    arena_entries.append(
        _arena_entry(
            "Iter4_Hybrid_Verified",
            best_cfg["d8"],
            best_cfg["st"],
            ens_params,
            ens_fit,
            base_inf_ens + best_cfg["res"]["inference_seconds"],
            f"Verified ensemble (tau_dir={best_cfg['tau_dir']}, tau_q_ent={best_cfg['tau_q_ent']}, deferred={best_cfg['res']['deferred_count']})",
        )
    )

    del feat_dev_n, res_it2, res_it3, res_it4v, res_full
    best_cfg.pop("res", None)
    gc.collect()
    torch.cuda.empty_cache()

    # --------------------------------------------------------------------------
    # STEP D: Iter0 Raw FF08 D2 Baseline (without Neg/Modal normalization!)
    # --------------------------------------------------------------------------
    dev_cache_p = ARTIFACTS_DIR / "dev_results.json"
    prev_dev = read_json(dev_cache_p) if dev_cache_p.exists() else None
    if prev_dev and "Iter0_FF08_D2_Baseline" in prev_dev.get("systems_dev_ff08", {}):
        del ext
        gc.collect()
        torch.cuda.empty_cache()
        it0_d8 = prev_dev["systems_dev_ff08"]["Iter0_FF08_D2_Baseline"]
        it0_st = prev_dev["systems_dev09_stress"]["Iter0_FF08_D2_Baseline"]
        it0_lb = next(r for r in prev_dev["leaderboard_dev09"] if r["system"] == "Iter0_FF08_D2_Baseline")
        systems_dev8["Iter0_FF08_D2_Baseline"] = it0_d8
        systems_stress["Iter0_FF08_D2_Baseline"] = it0_st
        arena_entries.append(_arena_entry("Iter0_FF08_D2_Baseline", it0_d8, it0_st, d2_prov.parameters, 0.0, it0_lb["inference_seconds"], "FF07 D2 frozen on raw un-normalized questions (cached)"))
        print("[DEV_09 Raw Iter0] Reused cached raw baseline cleanly", flush=True)
    else:
        _, eval_dev_r, inf_dev_r, slices_dev_r, uniq_dev_r, uids_dev_r = build_episode_dataset(
            dev_all, use_norm_compiler=False, raw_operator_fallback=True
        )
        feat_dev_r = extract_09_dual_depth(ext, uniq_dev_r, batch_size=16, max_span_words=4)
        print(f"[DEV_09 Raw Iter0] extracted {len(uniq_dev_r)} prompts in {feat_dev_r['extract_seconds']:.1f}s", flush=True)
        del ext
        gc.collect()
        torch.cuda.empty_cache()

        t0_it0 = time.perf_counter()
        it0_rec = d2_prov.ground_premises(feat_dev_r, uniq_dev_r, inf_dev_r, uids_dev_r, chunk_size=512)
        it0_sec = time.perf_counter() - t0_it0
        it0_d8, _, _ = score_system("Iter0_FF08_D2_Baseline", dev_ff08, it0_rec[:split_prem], slices_dev_r[:n_ep_dev8], eval_dev_r[:split_prem])
        it0_st, _, _ = score_system("Iter0_FF08_D2_Baseline", dev09_stress, it0_rec[split_prem:], [(a - split_prem, b - split_prem) for a, b in slices_dev_r[n_ep_dev8:]], eval_dev_r[split_prem:])
        systems_dev8["Iter0_FF08_D2_Baseline"] = it0_d8
        systems_stress["Iter0_FF08_D2_Baseline"] = it0_st
        arena_entries.append(_arena_entry("Iter0_FF08_D2_Baseline", it0_d8, it0_st, d2_prov.parameters, 0.0, it0_sec, "FF07 D2 frozen on raw un-normalized questions"))

        del feat_dev_r
        gc.collect()

    pareto, leaderboard = compute_pareto_and_leaderboard(arena_entries)
    frozen_cfg = {
        "best_verified_tau_dir": best_cfg["tau_dir"],
        "best_verified_tau_q_ent": best_cfg["tau_q_ent"],
        "checkpoint_sha256": ckpt_hashes,
        "terminal_manifest_sha256": manifest["sha256"],
    }
    write_json(ARTIFACTS_DIR / "frozen_config.json", frozen_cfg)
    write_json(
        ARTIFACTS_DIR / "dev_results.json",
        {
            "total_seconds": time.perf_counter() - t_total,
            "feature_abi_parity": abi_report,
            "frozen_config": frozen_cfg,
            "verify_sweep_dev09": sweep_logs,
            "systems_dev_ff08": systems_dev8,
            "systems_dev09_stress": systems_stress,
            "leaderboard_dev09": leaderboard,
            "pareto_dev09": pareto,
        },
    )
    write_json(HERE / "leaderboard.json", {"dev09": leaderboard})
    write_json(HERE / "pareto.json", {"dev09": pareto})

    print("\n=== DEV_09 ARENA LEADERBOARD (dev_ff08 + dev09_stress) ===", flush=True)
    for row in leaderboard:
        print(
            f"{row['system']:30s} | prem={row['premise_acc']:.3f} act={row['action_acc']:.3f} "
            f"fAPP={row['false_applicable_rate']:.3f} fBLK={row['false_blocked_rate']:.3f} "
            f"worst={row['worst_regime_acc']:.3f} stress={row['dev09_stress_action_acc']:.3f} "
            f"green={row['green_count_13']}/13 pareto={row['pareto_optimal']} params={row['parameters']}",
            flush=True,
        )


if __name__ == "__main__":
    main()
