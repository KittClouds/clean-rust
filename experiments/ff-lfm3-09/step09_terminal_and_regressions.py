"""FF-LFM3-09 Final Untouched Terminal Pass (5,520 eps) + Historical Regressions (FF02..FF07)."""
from collections import defaultdict
import gc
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
    paired_family_bootstrap,
    read_json,
    write_json,
)
from eval09 import (
    TERMINAL_MANIFEST_PATH,
    build_episode_dataset,
    build_error_anatomy,
    build_terminal_manifest,
    compute_pareto_and_leaderboard,
    extract_13_scorecard,
    load_dual_checkpoint,
    oracle_receipts_for_episodes,
    score_system,
)
from models09 import (
    LexicalHybridGrounder,
    SymbolicBoundedGrounder,
    combine_iter4_hybrid,
    run_dual_inference,
)
from provider08 import D2GroundingProvider
from run_03 import _family_summary as _family_summary_03
import worlds_02 as w02
import worlds_03 as w03
import worlds_05 as w05
import worlds_06 as w06
import worlds_07 as w07
import worlds_09 as w09


def _worst_regime(summary: dict) -> float:
    return float(min(v["accuracy"] for v in summary["action_by_regime"].values()))


def _term_entry(
    name: str,
    summary: dict,
    parameters: int,
    fit_seconds: float,
    inference_seconds: float,
    note: str = "",
) -> dict:
    sc = extract_13_scorecard(summary, mode="term09")
    n_p = summary["n_premises"]
    return {
        "system": name,
        "parameters": int(parameters),
        "fit_seconds": float(fit_seconds),
        "inference_seconds": float(inference_seconds),
        "ms_per_premise": float(1000.0 * inference_seconds / max(1, n_p)),
        "premise_acc": float(summary["premise_overall"]["accuracy"]),
        "action_acc": float(summary["action_overall"]["accuracy"]),
        "false_applicable_rate": float(summary["action_overall"]["false_applicable_rate"] or 0.0),
        "false_blocked_rate": float(summary["action_overall"]["false_blocked_rate"] or 0.0),
        "worst_regime_acc": _worst_regime(summary),
        "compound_stress_acc": float(summary["action_by_regime"].get("compound_all_stress_09", {}).get("accuracy", 0.0)),
        "green_count_13": int(sc["green_count"]),
        "scorecard_13": sc["metrics"],
        "note": note,
    }


def _fvec(pbv: dict, fams: list[str], vlist: list[str]) -> list[int]:
    return [
        int(all(int(pbv[v][1][i] == pbv[v][2][i]) for v in vlist for i, r in enumerate(pbv[v][0]) if r["family_id"] == f))
        for f in fams
    ]


def _pbv_from_preds(drows: list[dict], preds: np.ndarray) -> dict:
    by_v = defaultdict(list)
    for i, r in enumerate(drows):
        by_v[r["view"]].append(i)
    pbv = {}
    for vn, idxs in by_v.items():
        ia = np.asarray(idxs, dtype=np.int64)
        pbv[vn] = ([drows[i] for i in idxs], np.asarray([drows[i]["label"] for i in idxs], dtype=np.int64), preds[ia])
    return pbv


def run_regressions(ext: LFM3Extractor, bundles: dict, frozen_cfg: dict) -> dict:
    """Evaluate frozen FF09 heads across all prior FF02..FF07 historical regression suites."""
    ev07 = w07.generate_07_prospective_eval(n_families=60)
    ev06a = w06.generate_06a_prospective(n_families=60)
    ev06c = w06.generate_06c_role_stress(n_families=60)
    ev05 = w05.generate_05c_eval(n_families=60)
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = [
        (
            lambda cq: {**r, "view": "eval_unseen_passive_neg_ub07", "question": cq["raw_canonical_preserving_style"], "operator_id": cq["operator_id"]}
        )(w03.compile_question(r["question"]))
        if r["view"] == "eval_unseen_passive_neg"
        else {**r, "operator_id": "IDENTITY"}
        for r in ev02_raw
    ]

    datasets = [("ev07", ev07), ("ev06a", ev06a), ("ev06c", ev06c), ("ev05", ev05), ("ev03", ev03), ("ev02", ev02)]
    all_rows, slices = [], {}
    for dname, drows in datasets:
        st = len(all_rows)
        all_rows.extend(drows)
        slices[dname] = (st, len(all_rows), drows)

    unique_items, t2u, row_uids = [], {}, []
    inf_metas = []
    for idx, r in enumerate(all_rows):
        sel = w07.select_item_conditioned_07(r["observation_text"], r["question"]) if r.get("filter_mode", "ub09") == "ub09" else r["observation_text"]
        cm = compile_negation_and_modality(r["question"])
        qn = cm["normalized_question"]
        op = cm["operator_id"] if cm["operator_id"] != "IDENTITY" else r.get("operator_id", "IDENTITY")
        b = w05.build_prompt_with_sentence_spans(sel, qn)
        b["question_raw"] = r["question"]
        b["question"] = qn
        b["operator_id"] = op
        txt = b["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(b)
        row_uids.append(t2u[txt])
        inf_metas.append({"premise_idx": idx, "question": qn, "raw_question": r["question"], "operator_id": op})
    u_all = np.asarray(row_uids, dtype=np.int64)

    feat_reg = extract_09_dual_depth(ext, unique_items, batch_size=16, max_span_words=4)
    print(f"[REGRESSIONS] extracted {len(unique_items)} unique prompts in {feat_reg['extract_seconds']:.1f}s", flush=True)

    fams07 = sorted({r["family_id"] for r in ev07})
    fams06a = sorted({r["family_id"] for r in ev06a})
    fams06c = sorted({r["family_id"] for r in ev06c})
    fams05 = sorted({r["family_id"] for r in ev05})
    ev03_groups = {
        "fam_active_swap_and_rev": ["eval03_active_base", "eval03_active_swap_query", "eval03_active_rev_trap"],
        "fam_unseen_entrust_all": ["eval03_unseen_entrust", "eval03_unseen_entrust_swap_query", "eval03_unseen_entrust_rev_trap", "eval03_unseen_entrust_neg_ub07"],
    }
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": ["eval_active_rev_trap", "eval_active_swap_query", "eval_unseen_passive_rev_custody", "eval_unseen_passive_rev_ledger", "eval_unseen_passive_neg_ub07"],
    }

    res_cache = {}
    for kname in ("Iter2_DualDepth_D2Plus", "Iter3_QueryAnchored_Antisym", "Iter4_OrderedPredVoice"):
        res_cache[kname] = run_dual_inference(bundles[kname], feat_reg, unique_items, inf_metas, u_all, chunk_size=256, device_str="cuda")

    res_cache["Iter4_Hybrid_Full"] = combine_iter4_hybrid(
        res_cache["Iter3_QueryAnchored_Antisym"], res_cache["Iter4_OrderedPredVoice"], inf_metas, selective_verify=False
    )
    res_cache["Iter4_Hybrid_Verified"] = combine_iter4_hybrid(
        res_cache["Iter3_QueryAnchored_Antisym"],
        res_cache["Iter4_OrderedPredVoice"],
        inf_metas,
        selective_verify=True,
        tau_dir=float(frozen_cfg["best_verified_tau_dir"]),
        tau_q_ent=float(frozen_cfg["best_verified_tau_q_ent"]),
    )

    out_reg = {}
    for sname, res in res_cache.items():
        preds = np.asarray([r.state_id for r in res["receipts"]], dtype=np.int64)
        ys = np.asarray([r["label"] for r in all_rows], dtype=np.int64)
        pbv_by_ds = {}
        acc_by_ds = {}
        for dname, drows in datasets:
            st, en, _ = slices[dname]
            pbv_by_ds[dname] = _pbv_from_preds(drows, preds[st:en])
            acc_by_ds[dname] = float(np.mean(preds[st:en] == ys[st:en]))

        pb07, pb06a, pb06c, pb05 = pbv_by_ds["ev07"], pbv_by_ds["ev06a"], pbv_by_ds["ev06c"], pbv_by_ds["ev05"]
        f03, g03 = _family_summary_03(pbv_by_ds["ev03"], ev03_groups)
        f02, g02 = _family_summary_03(pbv_by_ds["ev02"], ev02_groups)
        reg_fam = {
            "ev07_act_k1_to_k10": int(sum(_fvec(pb07, fams07, ["eval07_active_k1", "eval07_active_k3", "eval07_active_k5", "eval07_active_k6", "eval07_active_k8", "eval07_active_k10"]))),
            "ev07_trap_digit_all": int(sum(_fvec(pb07, fams07, ["eval07_trap_digit_k1", "eval07_trap_digit_k6"]))),
            "ev07_multiword_trap_all": int(sum(_fvec(pb07, fams07, ["eval07_multiword_trap_k1", "eval07_multiword_trap_k5"]))),
            "ev07_mods_all": int(sum(_fvec(pb07, fams07, ["eval07_mod_prefix_k1", "eval07_mod_prefix_k5", "eval07_mod_suffix_k1", "eval07_mod_suffix_k5", "eval07_mod_both_k1", "eval07_mod_both_k5"]))),
            "ev07_unseen_grammars_all": int(sum(_fvec(pb07, fams07, ["eval07_unseen07_administers_k1", "eval07_unseen07_administers_k5", "eval07_unseen07_manages_k1", "eval07_unseen07_manages_k5", "eval07_unseen07_entrusted_seal_k1", "eval07_unseen07_entrusted_seal_k5", "eval07_unseen07_safeguarded_k1", "eval07_unseen07_safeguarded_k5", "eval07_unseen07_oversight_k1", "eval07_unseen07_oversight_k5"]))),
            "ev07_qpre_all": int(sum(_fvec(pb07, fams07, ["eval07_qpre_sealed_k1", "eval07_qpre_sealed_k5", "eval07_qpre_whether_k1", "eval07_qpre_whether_k5", "eval07_qpre_two_ents_k1", "eval07_qpre_two_ents_k5", "eval07_qpre_two_ents_neg_k1", "eval07_qpre_two_ents_neg_k5"]))),
            "ev07_swaps_all": int(sum(_fvec(pb07, fams07, ["eval07_swap_mod_both_k1", "eval07_swap_mod_both_k5", "eval07_swap_safeguarded_k1", "eval07_swap_safeguarded_k5"]))),
            "ff06a_act_k1_to_k10": int(sum(_fvec(pb06a, fams06a, ["ladder06_active_k1", "ladder06_active_k3", "ladder06_active_k5", "ladder06_active_k6", "ladder06_active_k8", "ladder06_active_k10"]))),
            "ff06a_guards_all": int(sum(_fvec(pb06a, fams06a, ["unseen06_guards_k1", "unseen06_guards_k5", "unseen06_guards_k6", "unseen06_guards_k8"]))),
            "ff06a_steward_all": int(sum(_fvec(pb06a, fams06a, ["unseen06_steward_k1", "unseen06_steward_k5", "unseen06_steward_k6", "unseen06_steward_k8"]))),
            "ff06a_lodged_all": int(sum(_fvec(pb06a, fams06a, ["unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_lodged_k6", "unseen06_lodged_k8"]))),
            "ff06c_all_stress": int(sum(_fvec(pb06c, fams06c, sorted(pb06c.keys())))),
            "ff05_act_all_k1_to_k8": int(sum(_fvec(pb05, fams05, ["ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k4", "ladder_active_k5", "ladder_active_k8"]))),
            "ff03_full": int(sum(g03["fam_full"])),
            "ff02_full": int(sum(g02["fam_full"])),
        }
        out_reg[sname] = {"row_accuracy_by_dataset": acc_by_ds, "family_complete": reg_fam, "ff03_detail": f03, "ff02_detail": f02}

    del feat_reg
    gc.collect()
    return out_reg


def main():
    ensure_09_dirs()
    t0 = time.perf_counter()

    # 1. Verify sealed TERMINAL_09 manifest SHA256 before loading/evaluating
    manifest = read_json(TERMINAL_MANIFEST_PATH)
    term_eps = w09.generate_09_terminal_episodes(n_families=40)
    recomputed = build_terminal_manifest(term_eps)
    assert recomputed["sha256"] == manifest["sha256"], (
        f"TERMINAL_09 integrity seal broken! expected={manifest['sha256']} got={recomputed['sha256']}"
    )
    print(f"[SEAL VERIFIED] TERMINAL_09 eps={len(term_eps)} sha256={manifest['sha256'][:16]}...", flush=True)

    # 2. Load frozen checkpoints & frozen config strictly from DEV_09
    frozen_cfg = read_json(ARTIFACTS_DIR / "frozen_config.json")
    bundles = {
        "Iter2_DualDepth_D2Plus": load_dual_checkpoint(ARTIFACTS_DIR / "ckpt_Iter2_DualDepth_D2Plus.pt"),
        "Iter3_QueryAnchored_Antisym": load_dual_checkpoint(ARTIFACTS_DIR / "ckpt_Iter3_QueryAnchored_Antisym.pt"),
        "Iter4_OrderedPredVoice": load_dual_checkpoint(ARTIFACTS_DIR / "ckpt_Iter4_OrderedPredVoice.pt"),
    }
    for nm, bdl in bundles.items():
        assert bdl["checkpoint_sha256"] == frozen_cfg["checkpoint_sha256"][nm], f"Checkpoint mismatch for {nm}"
    d2_prov = D2GroundingProvider()

    # 3. Single untouched TERMINAL_09 pass (Norm Compiler path)
    built_tn, eval_tn, inf_tn, slices_tn, uniq_tn, uids_tn = build_episode_dataset(
        term_eps, use_norm_compiler=True, raw_operator_fallback=False
    )
    print(f"[TERM_09 Norm] eps={len(term_eps)} prem={len(eval_tn)} unique={len(uniq_tn)}", flush=True)

    ext = LFM3Extractor(device="cuda")
    feat_tn = extract_09_dual_depth(ext, uniq_tn, batch_size=16, max_span_words=4)
    print(f"[TERM_09 Norm] extracted in {feat_tn['extract_seconds']:.1f}s", flush=True)

    systems_term = {}
    fam_vecs_term = {}
    term_entries = []
    act_preds_store = {}
    receipts_store = {}

    def _rec(name, receipts, params, fit_s, inf_s, note):
        s, fv, ap = score_system(name, term_eps, receipts, slices_tn, eval_tn)
        systems_term[name] = s
        fam_vecs_term[name] = fv
        act_preds_store[name] = ap
        receipts_store[name] = receipts
        term_entries.append(_term_entry(name, s, params, fit_s, inf_s, note))

    ora_rec = oracle_receipts_for_episodes(term_eps, slices_tn, eval_tn)
    _rec("ExactOracleRule", ora_rec, 0, 0.0, 0.0, "Exact oracle upper bound")

    sym_bnd = SymbolicBoundedGrounder()
    sym_rec, sym_sec = sym_bnd.ground_premises([e["observation_text"] for e in term_eps for _ in e["premises"]], inf_tn)
    _rec("Control_SymbolicBounded", sym_rec, 0, 0.0, sym_sec, "Known-grammar only symbolic comparator")

    rows_tr = w09.build_09_train_curriculum(n_families=260)
    lex_hyb = LexicalHybridGrounder(dim=1024)
    lex_hyb.fit_on_train09(rows_tr, max_span_words=4, device_str="cuda")
    lex_rec, lex_sec = lex_hyb.ground_premises(built_tn, inf_tn, max_span_words=4)
    _rec("Control_LexicalHybrid", lex_rec, lex_hyb.parameters, lex_hyb.fit_seconds, lex_sec, "Lexical probe fit on TRAIN09 + NegCompiler")

    t_d2 = time.perf_counter()
    it1_rec = d2_prov.ground_premises(feat_tn, uniq_tn, inf_tn, uids_tn, chunk_size=512)
    _rec("Iter1_NegCompiler_D2", it1_rec, d2_prov.parameters, 0.0, time.perf_counter() - t_d2, "Frozen FF07 D2 + NegCompiler")

    res_it2 = run_dual_inference(bundles["Iter2_DualDepth_D2Plus"], feat_tn, uniq_tn, inf_tn, uids_tn, chunk_size=256, device_str="cuda")
    _rec("Iter2_DualDepth_D2Plus", res_it2["receipts"], bundles["Iter2_DualDepth_D2Plus"]["parameters"], bundles["Iter2_DualDepth_D2Plus"]["fit_seconds"], res_it2["inference_seconds"], "Dual L14+L15 Role pointers")

    res_it3 = run_dual_inference(bundles["Iter3_QueryAnchored_Antisym"], feat_tn, uniq_tn, inf_tn, uids_tn, chunk_size=256, device_str="cuda")
    _rec("Iter3_QueryAnchored_Antisym", res_it3["receipts"], bundles["Iter3_QueryAnchored_Antisym"]["parameters"], bundles["Iter3_QueryAnchored_Antisym"]["fit_seconds"], res_it3["inference_seconds"], "Query-anchored ArgumentGate + Antisymmetric Direction")

    res_it4v = run_dual_inference(bundles["Iter4_OrderedPredVoice"], feat_tn, uniq_tn, inf_tn, uids_tn, chunk_size=256, device_str="cuda")
    _rec("Iter4_OrderedPredVoice", res_it4v["receipts"], bundles["Iter4_OrderedPredVoice"]["parameters"], bundles["Iter4_OrderedPredVoice"]["fit_seconds"], res_it4v["inference_seconds"], "Ordered candidate pointers + intervening-predicate voice router")

    ens_params = bundles["Iter3_QueryAnchored_Antisym"]["parameters"] + bundles["Iter4_OrderedPredVoice"]["parameters"]
    ens_fit = bundles["Iter3_QueryAnchored_Antisym"]["fit_seconds"] + bundles["Iter4_OrderedPredVoice"]["fit_seconds"]
    ens_base_inf = res_it3["inference_seconds"] + res_it4v["inference_seconds"]

    res_full = combine_iter4_hybrid(res_it3, res_it4v, inf_tn, selective_verify=False)
    _rec("Iter4_Hybrid_Full", res_full["receipts"], ens_params, ens_fit, ens_base_inf + res_full["inference_seconds"], "65/35 log-odds ensemble, no deferral")

    tau_d = float(frozen_cfg["best_verified_tau_dir"])
    tau_q = float(frozen_cfg["best_verified_tau_q_ent"])
    res_ver = combine_iter4_hybrid(res_it3, res_it4v, inf_tn, selective_verify=True, tau_dir=tau_d, tau_q_ent=tau_q)
    _rec("Iter4_Hybrid_Verified", res_ver["receipts"], ens_params, ens_fit, ens_base_inf + res_ver["inference_seconds"], f"Verified ensemble (frozen tau_dir={tau_d}, tau_q_ent={tau_q}, deferred={res_ver['deferred_count']})")

    del feat_tn
    gc.collect()
    torch.cuda.empty_cache()

    # 4. Raw Iter0 FF08 Baseline on TERMINAL_09 (free after scoring)
    _, eval_tr, inf_tr, slices_tr, uniq_tr, uids_tr = build_episode_dataset(
        term_eps, use_norm_compiler=False, raw_operator_fallback=True
    )
    feat_tr = extract_09_dual_depth(ext, uniq_tr, batch_size=16, max_span_words=4)
    print(f"[TERM_09 Raw Iter0] extracted {len(uniq_tr)} prompts in {feat_tr['extract_seconds']:.1f}s", flush=True)
    t_it0 = time.perf_counter()
    it0_rec = d2_prov.ground_premises(feat_tr, uniq_tr, inf_tr, uids_tr, chunk_size=512)
    it0_sec = time.perf_counter() - t_it0
    s0, fv0, ap0 = score_system("Iter0_FF08_D2_Baseline", term_eps, it0_rec, slices_tr, eval_tr)
    systems_term["Iter0_FF08_D2_Baseline"] = s0
    fam_vecs_term["Iter0_FF08_D2_Baseline"] = fv0
    act_preds_store["Iter0_FF08_D2_Baseline"] = ap0
    receipts_store["Iter0_FF08_D2_Baseline"] = it0_rec
    term_entries.append(_term_entry("Iter0_FF08_D2_Baseline", s0, d2_prov.parameters, 0.0, it0_sec, "FF07 D2 frozen on raw un-normalized questions"))

    del feat_tr
    gc.collect()
    torch.cuda.empty_cache()

    # 5. Historical Regressions (FF02, FF03, FF05, FF06A, FF06C, FF07 EVAL_07_PROSPECTIVE)
    regressions = run_regressions(ext, bundles, frozen_cfg)
    del ext
    gc.collect()
    torch.cuda.empty_cache()

    # 6. Paired family bootstrap & Error Anatomy & Consolidated Outputs
    paired_term = {}
    for cmp_name in ("Iter1_NegCompiler_D2", "Iter2_DualDepth_D2Plus", "Iter3_QueryAnchored_Antisym", "Iter4_OrderedPredVoice", "Iter4_Hybrid_Full", "Iter4_Hybrid_Verified"):
        paired_term[f"{cmp_name}_minus_Iter0"] = {
            k: paired_family_bootstrap(fam_vecs_term[cmp_name][k], fam_vecs_term["Iter0_FF08_D2_Baseline"][k])
            for k in fam_vecs_term["Iter0_FF08_D2_Baseline"]
        }
    paired_term["Iter4_Hybrid_Full_minus_LexicalHybrid"] = {
        k: paired_family_bootstrap(fam_vecs_term["Iter4_Hybrid_Full"][k], fam_vecs_term["Control_LexicalHybrid"][k])
        for k in fam_vecs_term["Control_LexicalHybrid"]
    }
    paired_term["Iter4_Hybrid_Verified_minus_LexicalHybrid"] = {
        k: paired_family_bootstrap(fam_vecs_term["Iter4_Hybrid_Verified"][k], fam_vecs_term["Control_LexicalHybrid"][k])
        for k in fam_vecs_term["Control_LexicalHybrid"]
    }

    error_anatomy = {
        "terminal09_errors": {
            sname: build_error_anatomy(term_eps, slices_tn, eval_tn, receipts_store[sname], act_preds_store[sname])
            for sname in ("Iter0_FF08_D2_Baseline", "Iter3_QueryAnchored_Antisym", "Iter4_Hybrid_Full", "Iter4_Hybrid_Verified")
        }
    }

    pareto_term, leaderboard_term = compute_pareto_and_leaderboard(term_entries)
    dev_results = read_json(ARTIFACTS_DIR / "dev_results.json")
    pareto_dev09, leaderboard_dev09 = compute_pareto_and_leaderboard(dev_results["leaderboard_dev09"])

    leaderboard_doc = {"dev09": leaderboard_dev09, "terminal09": leaderboard_term}
    pareto_doc = {"dev09": pareto_dev09, "terminal09": pareto_term}
    consolidated = {
        "manifest": manifest,
        "frozen_config": frozen_cfg,
        "feature_abi_parity": dev_results["feature_abi_parity"],
        "dev09": {
            "systems_dev_ff08": dev_results["systems_dev_ff08"],
            "systems_dev09_stress": dev_results["systems_dev09_stress"],
            "verify_sweep_dev09": dev_results["verify_sweep_dev09"],
        },
        "terminal09": {
            "systems": systems_term,
            "paired_bootstrap": paired_term,
            "deferred_count_verified": int(res_ver["deferred_count"]),
        },
        "regressions_ff02_to_ff07": regressions,
        "total_terminal_seconds": time.perf_counter() - t0,
    }

    for out_dir in (HERE, ARTIFACTS_DIR):
        write_json(out_dir / "results.json", consolidated)
        write_json(out_dir / "leaderboard.json", leaderboard_doc)
        write_json(out_dir / "pareto.json", pareto_doc)
        write_json(out_dir / "error_anatomy.json", error_anatomy)

    print("\n=== UNTOUCHED TERMINAL_09 LEADERBOARD (5,520 EPISODES) ===", flush=True)
    for row in leaderboard_term:
        print(
            f"{row['system']:30s} | prem={row['premise_acc']:.3f} act={row['action_acc']:.3f} "
            f"fAPP={row['false_applicable_rate']:.3f} fBLK={row['false_blocked_rate']:.3f} "
            f"worst={row['worst_regime_acc']:.3f} comp={row['compound_stress_acc']:.3f} "
            f"green={row['green_count_13']}/13 pareto={row['pareto_optimal']}",
            flush=True,
        )


if __name__ == "__main__":
    main()
