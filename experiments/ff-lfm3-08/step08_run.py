"""FF-LFM3-08: Evidence-to-Applicability Composition Experiment Runner."""
from collections import defaultdict
import time

import numpy as np
import torch

from common08 import (
    ACTION_LABELS,
    ARTIFACTS_DIR,
    LFM3Extractor,
    PREMISE_LABELS,
    classification_metrics,
    ensure_08_dirs,
    extract_07_features,
    paired_family_bootstrap,
    write_json,
)
from provider08 import (
    D2GroundingProvider,
    LexicalGrounder,
    PremiseReceipt,
    decide_applicability,
    receipt_to_dict,
)
import run_05bc as r05
import worlds_05 as w05
import worlds_08 as w08


def _false_applicable_rate(y_act: np.ndarray, p_act: np.ndarray) -> float | None:
    """Rate at which non-APPLICABLE actions (BLOCKED or UNKNOWN) are wrongly predicted APPLICABLE (0)."""
    mask = (y_act == 1) | (y_act == 2)
    if not mask.any():
        return None
    return float(np.mean(p_act[mask] == 0))


def _false_blocked_rate(y_act: np.ndarray, p_act: np.ndarray) -> float | None:
    mask = (y_act == 0) | (y_act == 2)
    if not mask.any():
        return None
    return float(np.mean(p_act[mask] == 1))


def _auroc_err(err_labels: np.ndarray, scores: np.ndarray) -> float | None:
    if len(err_labels) == 0 or err_labels.min() == err_labels.max():
        return None
    return r05._auroc(err_labels, scores)


def _score_system(
    name: str,
    episodes: list[dict],
    prem_receipts: list[PremiseReceipt],
    ep_prem_slices: list[tuple[int, int]],
    prem_metas: list[dict],
    margin_gate: float = 0.0,
    entropy_gate: float | None = None,
) -> tuple[dict, dict[str, list[int]]]:
    """Score both premise-level grounding AND end-to-end deterministic action applicability."""
    # 1. Premise-level stats (including gated coercion if enabled)
    p_true = np.asarray([m["label"] for m in prem_metas], dtype=np.int64)
    p_pred_eff = []
    p_margins, p_qent, p_cent = [], [], []
    q_subj_hits, q_obj_hits = [], []

    by_prem_reg = defaultdict(list)
    for i, (r, meta) in enumerate(zip(prem_receipts, prem_metas)):
        eff_st = r.state_id
        if (margin_gate > 0.0 and r.margin < margin_gate) or (
            entropy_gate is not None and max(r.q_ptr_entropy, r.c_ptr_entropy_max) > entropy_gate
        ):
            eff_st = 2  # UNKNOWN
        p_pred_eff.append(eff_st)
        p_margins.append(r.margin)
        p_qent.append(r.q_ptr_entropy)
        p_cent.append(r.c_ptr_entropy_max)
        q_subj_hits.append(float(r.selected_q_subj.lower() == meta["subject"].lower()))
        q_obj_hits.append(float(r.selected_q_obj.lower() == meta["item"].lower()))
        by_prem_reg[meta["grammar_regime"]].append(i)

    p_pred_arr = np.asarray(p_pred_eff, dtype=np.int64)
    prem_cm = classification_metrics(p_true, p_pred_arr, 3)
    prem_cm["false_supported_rate"] = r05._false_supported_rate(p_true, p_pred_arr)
    prem_cm["q_subj_exact_acc"] = float(np.mean(q_subj_hits))
    prem_cm["q_obj_exact_acc"] = float(np.mean(q_obj_hits))

    prem_by_reg = {}
    for reg, idxs in sorted(by_prem_reg.items()):
        idx_a = np.asarray(idxs, dtype=np.int64)
        cm_r = classification_metrics(p_true[idx_a], p_pred_arr[idx_a], 3)
        cm_r["false_supported_rate"] = r05._false_supported_rate(p_true[idx_a], p_pred_arr[idx_a])
        cm_r["q_subj_exact_acc"] = float(np.mean([q_subj_hits[j] for j in idxs]))
        cm_r["q_obj_exact_acc"] = float(np.mean([q_obj_hits[j] for j in idxs]))
        prem_by_reg[reg] = cm_r

    # Error-detection signal (raw ungated errors vs -margin and pointer entropy)
    raw_errs = (np.asarray([r.state_id for r in prem_receipts], dtype=np.int64) != p_true).astype(np.int64)
    error_detection = {
        "raw_error_count": int(raw_errs.sum()),
        "neg_margin_auroc": _auroc_err(raw_errs, -np.asarray(p_margins)),
        "q_entropy_auroc": _auroc_err(raw_errs, np.asarray(p_qent)),
        "max_entropy_auroc": _auroc_err(raw_errs, np.maximum(np.asarray(p_qent), np.asarray(p_cent))),
    }

    # 2. Action-level deterministic composition
    act_true = np.asarray([e["action_label"] for e in episodes], dtype=np.int64)
    act_preds = []
    for st, en in ep_prem_slices:
        dec = decide_applicability(prem_receipts[st:en], margin_gate=margin_gate, entropy_gate=entropy_gate)
        act_preds.append(dec["decision_id"])
    act_pred_arr = np.asarray(act_preds, dtype=np.int64)

    act_overall = classification_metrics(act_true, act_pred_arr, 3)
    act_overall["false_applicable_rate"] = _false_applicable_rate(act_true, act_pred_arr)
    act_overall["false_blocked_rate"] = _false_blocked_rate(act_true, act_pred_arr)

    def _agg(group_fn):
        buckets = defaultdict(list)
        for i, e in enumerate(episodes):
            buckets[group_fn(e)].append(i)
        out = {}
        for k, idxs in sorted(buckets.items()):
            ia = np.asarray(idxs, dtype=np.int64)
            cm = classification_metrics(act_true[ia], act_pred_arr[ia], 3)
            cm["false_applicable_rate"] = _false_applicable_rate(act_true[ia], act_pred_arr[ia])
            cm["false_blocked_rate"] = _false_blocked_rate(act_true[ia], act_pred_arr[ia])
            # Also track matching premise accuracy inside this bucket for p_prem^P comparison!
            prem_idx_b = [j for ei in idxs for j in range(ep_prem_slices[ei][0], ep_prem_slices[ei][1])]
            pia = np.asarray(prem_idx_b, dtype=np.int64)
            p_acc_b = float(np.mean(p_pred_arr[pia] == p_true[pia]))
            cm["premise_acc"] = p_acc_b
            cm["independent_p_acc_pow_P"] = float(p_acc_b ** episodes[idxs[0]]["p_count"]) if len({episodes[ei]["p_count"] for ei in idxs}) == 1 else None
            out[str(k)] = cm
        return out

    fams = sorted({e["family_id"] for e in episodes})
    fam_vecs = {}
    for reg in ("known", "heldout", "multiword", "negated_in_env", "negated_stress_boundary"):
        fam_vecs[f"regime_{reg}"] = [
            int(all(int(act_true[i] == act_pred_arr[i]) for i, e in enumerate(episodes) if e["family_id"] == f and e["grammar_regime"] == reg))
            for f in fams
        ]
    fam_vecs["core_known_and_heldout"] = [
        int(all(int(act_true[i] == act_pred_arr[i]) for i, e in enumerate(episodes) if e["family_id"] == f and e["grammar_regime"] in ("known", "heldout")))
        for f in fams
    ]

    summary = {
        "system": name,
        "premise_overall": prem_cm,
        "premise_by_regime": prem_by_reg,
        "error_detection_auroc": error_detection,
        "action_overall": act_overall,
        "action_by_p_count": _agg(lambda e: f"p={e['p_count']}"),
        "action_by_regime": _agg(lambda e: e["grammar_regime"]),
        "action_by_structure": _agg(lambda e: e["structure"]),
        "action_by_regime_p": _agg(lambda e: f"{e['grammar_regime']}:p={e['p_count']}"),
        "complete_families": {k: int(sum(v)) for k, v in fam_vecs.items()},
    }
    return summary, fam_vecs


def main():
    ensure_08_dirs()
    d2_provider = D2GroundingProvider()

    episodes = w08.generate_08_action_episodes(n_families=40)
    built_items, prem_metas, ep_prem_slices = [], [], []
    for e in episodes:
        st = len(prem_metas)
        for p in e["premises"]:
            sel = w08.select_item_conditioned_08(e["observation_text"], p["question"])
            built = w05.build_prompt_with_sentence_spans(sel, p["question"])
            built["question_raw"] = p["question"]
            built["operator_id"] = p["operator_id"]
            built_items.append(built)
            prem_metas.append({**p, "grammar_regime": e["grammar_regime"], "p_count": e["p_count"]})
        ep_prem_slices.append((st, len(prem_metas)))

    unique_items, t2u, row_uids = [], {}, []
    for b in built_items:
        txt = b["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(b)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    # 1. Runtime Feature-ABI parity test on 24 mixed-length sentinels
    sentinel_idxs = np.linspace(0, len(unique_items) - 1, 24, dtype=int).tolist()
    sentinels = [unique_items[i] for i in sentinel_idxs]
    abi_report = d2_provider.verify_feature_abi_parity(ext, sentinels)
    assert abi_report["abi_passed"], f"Feature-ABI parity failed: {abi_report}"
    print(
        f"FEATURE_ABI_OK sentinels={abi_report['n_sentinels']} max_q_diff={abi_report['max_q_l15_diff']:.2e} "
        f"max_c_diff={abi_report['max_c_l15_diff']:.2e} flips={abi_report['decision_flips']}"
    )

    # 2. Single-pass frozen LFM3 extraction for all unique premises
    feat = extract_07_features(ext, unique_items, batch_size=16, max_span_words=4, include_ff05_embs=False)
    del ext
    torch.cuda.empty_cache()

    # 3. Grounding comparators
    t0 = time.perf_counter()
    d2_receipts = d2_provider.ground_premises(feat, unique_items, prem_metas, row_uids_arr, chunk_size=512)
    d2_inf_sec = time.perf_counter() - t0

    lex = LexicalGrounder(dim=1024)
    lex.fit_on_train07(max_span_words=4)
    lex_receipts, lex_inf_sec = lex.ground_premises(built_items, prem_metas, max_span_words=4)

    # Symbolic Oracle rule baseline (deterministic ceiling on cleanly parsed facts)
    ora_receipts = []
    for i, (e, (st, en)) in enumerate(zip(episodes, ep_prem_slices)):
        for j in range(st, en):
            meta = prem_metas[j]
            st_id = w08.symbolic_parser_predict_08(e["observation_text"], meta["question"])
            pr = [0.0, 0.0, 0.0]
            pr[st_id] = 1.0
            ora_receipts.append(
                PremiseReceipt(
                    premise_idx=meta["premise_idx"],
                    question_text=meta["question"],
                    operator_id=meta["operator_id"],
                    state=PREMISE_LABELS[st_id],
                    state_id=st_id,
                    probs=pr,
                    margin=1.0,
                    q_ptr_entropy=0.0,
                    c_ptr_entropy_max=0.0,
                    selected_q_subj=meta["subject"],
                    selected_q_obj=meta["item"],
                    in_inventory={"subj": st_id != 2, "obj": st_id != 2},
                    matched_evidence=[],
                    envelope_warnings=[],
                )
            )

    sys_ora, fv_ora = _score_system("ExactOracleRule", episodes, ora_receipts, ep_prem_slices, prem_metas)
    sys_lex, fv_lex = _score_system("LexicalGrounder", episodes, lex_receipts, ep_prem_slices, prem_metas)
    sys_d2, fv_d2 = _score_system("FF07_D2_Frozen", episodes, d2_receipts, ep_prem_slices, prem_metas, margin_gate=0.0, entropy_gate=None)
    sys_d2_g, fv_d2_g = _score_system("FF07_D2_EntropyGated", episodes, d2_receipts, ep_prem_slices, prem_metas, margin_gate=0.45, entropy_gate=0.35)

    for s, p, fi, inf_s in [
        (sys_ora, 0, 0.0, 0.0),
        (sys_lex, lex.parameters, lex.fit_seconds, lex_inf_sec),
        (sys_d2, d2_provider.parameters, 0.0, d2_inf_sec),
        (sys_d2_g, d2_provider.parameters, 0.0, d2_inf_sec),
    ]:
        s["parameters"] = p
        s["fit_seconds"] = fi
        s["inference_seconds"] = inf_s

    paired_d2_vs_lex = {k: paired_family_bootstrap(fv_d2[k], fv_lex[k]) for k in fv_d2}
    paired_gated_vs_raw = {k: paired_family_bootstrap(fv_d2_g[k], fv_d2[k]) for k in fv_d2}

    # Save sample receipts (10 diverse episodes) to verify provenance format
    sample_receipts = []
    for ei in [0, 3, 25, 115, 230, 345]:
        if ei < len(episodes):
            st, en = ep_prem_slices[ei]
            dec = decide_applicability(d2_receipts[st:en])
            sample_receipts.append(
                {
                    "episode_id": episodes[ei]["episode_id"],
                    "true_action": episodes[ei]["action_state"],
                    "predicted_action": dec["decision"],
                    "receipts": [receipt_to_dict(r) for r in d2_receipts[st:en]],
                }
            )

    write_json(
        ARTIFACTS_DIR / "results_08.json",
        {
            "counts": {
                "n_families": 40,
                "n_episodes": len(episodes),
                "n_premises": len(prem_metas),
                "unique_extracted_prompts": len(unique_items),
                "extract_seconds": feat["extract_seconds"],
                "peak_cuda_bytes": feat["peak_cuda_bytes"],
                "max_tokens": int(max(feat["tok_lens"])),
            },
            "feature_abi_parity": abi_report,
            "systems": {
                "ExactOracleRule": sys_ora,
                "LexicalGrounder": sys_lex,
                "FF07_D2_Frozen": sys_d2,
                "FF07_D2_EntropyGated": sys_d2_g,
            },
            "paired_bootstrap_d2_minus_lex": paired_d2_vs_lex,
            "paired_bootstrap_gated_minus_d2": paired_gated_vs_raw,
            "sample_receipts": sample_receipts,
        },
    )

    print("\n=== FF-LFM3-08: EVIDENCE-TO-APPLICABILITY COMPOSITION ===")
    for s in (sys_ora, sys_lex, sys_d2, sys_d2_g):
        pa = s["premise_overall"]
        ao = s["action_overall"]
        print(
            f"  {s['system']:21s} | prem={pa['accuracy']*100:5.1f}% fSUP={pa['false_supported_rate']*100:4.1f}% | "
            f"ACT={ao['accuracy']*100:5.1f}% falseAPP={ao['false_applicable_rate']*100:4.1f}% falseBLK={ao['false_blocked_rate']*100:4.1f}% | "
            f"known={s['action_by_regime']['known']['accuracy']*100:5.1f}% heldout={s['action_by_regime']['heldout']['accuracy']*100:5.1f}% "
            f"mw={s['action_by_regime']['multiword']['accuracy']*100:5.1f}% negIn={s['action_by_regime']['negated_in_env']['accuracy']*100:5.1f}% "
            f"negStr={s['action_by_regime']['negated_stress_boundary']['accuracy']*100:5.1f}%"
        )
    print("RESULTS_08_WRITTEN")


if __name__ == "__main__":
    main()
