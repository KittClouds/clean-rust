"""Shared evaluation, Feature-ABI parity, manifest sealing, checkpointing, Pareto frontier, and error anatomy for FF-LFM3-09."""
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import time

import numpy as np
import torch

from common09 import (
    ACTION_LABELS,
    ARTIFACTS_DIR,
    PREMISE_LABELS,
    classification_metrics,
    compile_negation_and_modality,
    extract_09_dual_depth,
)
from models09 import (
    DualDepthCoordArbiter,
    OrderedPredVoiceArbiter,
    QueryAnchoredAntisymArbiter,
    run_dual_inference,
)
from provider08 import PremiseReceipt, decide_applicability
import run_05bc as r05
import worlds_05 as w05
import worlds_09 as w09


TERMINAL_MANIFEST_PATH = ARTIFACTS_DIR / "terminal09_manifest.json"

FF08_BASELINE_13 = {
    "premise_acc": 0.768,
    "action_acc": 0.756,
    "APPLICABLE_rec": 0.404,
    "BLOCKED_rec": 0.771,
    "UNKNOWN_rec": 0.936,
    "false_APP": 0.009,
    "false_BLK": 0.116,
    "known": 0.930,
    "heldout": 0.853,
    "multiword": 0.770,
    "negated_in_env": 0.504,
    "negated_stress": 0.721,
    "p_8": 0.687,
}

# Target thresholds defining GREEN operational capability on the 13 FF08 red/yellow indicators
GREEN_TARGETS_13 = {
    "premise_acc": (">=", 0.92),
    "action_acc": (">=", 0.90),
    "APPLICABLE_rec": (">=", 0.85),
    "BLOCKED_rec": (">=", 0.85),
    "UNKNOWN_rec": (">=", 0.90),
    "false_APP": ("<=", 0.015),
    "false_BLK": ("<=", 0.030),
    "known": (">=", 0.95),
    "heldout": (">=", 0.90),
    "multiword": (">=", 0.90),
    "negated_in_env": (">=", 0.90),
    "negated_stress": (">=", 0.90),
    "p_8": (">=", 0.88),
}


def build_episode_dataset(
    episodes: list[dict],
    use_norm_compiler: bool = True,
    raw_operator_fallback: bool = False,
) -> tuple[list[dict], list[dict], list[dict], list[tuple[int, int]], list[dict], np.ndarray]:
    """
    Build deduplicated item-conditioned premise prompts for episodes.
    Strictly separates `eval_metas` (with gold labels/entities for scoring ONLY) from
    `inf_metas` (zero gold leakage: only raw_question, normalized_question, compiled operator_id).
    """
    built_items: list[dict] = []
    eval_metas: list[dict] = []
    inf_metas: list[dict] = []
    ep_prem_slices: list[tuple[int, int]] = []
    unique_items: list[dict] = []
    t2u: dict[str, int] = {}
    row_uids: list[int] = []

    for e in episodes:
        st = len(eval_metas)
        for p in e["premises"]:
            q_raw = p["question"]
            cm = compile_negation_and_modality(q_raw)
            op = p["operator_id"] if raw_operator_fallback else cm["operator_id"]
            q_use = cm["normalized_question"] if use_norm_compiler else q_raw
            sel = w09.select_item_conditioned_09(e["observation_text"], q_raw)
            built = w05.build_prompt_with_sentence_spans(sel, q_use)
            built["question_raw"] = q_raw
            built["question"] = q_use
            built["operator_id"] = op

            txt = built["text"]
            if txt not in t2u:
                t2u[txt] = len(unique_items)
                unique_items.append(built)
            row_uids.append(t2u[txt])
            built_items.append(built)

            eval_metas.append(
                {
                    **p,
                    "raw_question": q_raw,
                    "normalized_question": cm["normalized_question"],
                    "operator_id": op,
                    "grammar_regime": e["grammar_regime"],
                    "p_count": e["p_count"],
                    "structure": e["structure"],
                    "episode_id": e["episode_id"],
                    "family_id": e["family_id"],
                }
            )
            inf_metas.append(
                {
                    "premise_idx": int(p["premise_idx"]),
                    "question": q_use,
                    "raw_question": q_raw,
                    "normalized_question": cm["normalized_question"],
                    "operator_id": op,
                }
            )
        ep_prem_slices.append((st, len(eval_metas)))

    return built_items, eval_metas, inf_metas, ep_prem_slices, unique_items, np.asarray(row_uids, dtype=np.int64)


def build_terminal_manifest(episodes: list[dict]) -> dict:
    """Create canonical SHA256 integrity seal over untouched TERMINAL_09 population."""
    canonical = []
    by_reg = defaultdict(int)
    by_p = defaultdict(int)
    n_prem = 0
    for e in episodes:
        by_reg[e["grammar_regime"]] += 1
        by_p[f"p={e['p_count']}"] += 1
        n_prem += len(e["premises"])
        canonical.append(
            {
                "episode_id": e["episode_id"],
                "family_id": e["family_id"],
                "grammar_regime": e["grammar_regime"],
                "structure": e["structure"],
                "p_count": e["p_count"],
                "observation_text": e["observation_text"],
                "action_label": e["action_label"],
                "premises": [
                    {
                        "premise_idx": p["premise_idx"],
                        "question": p["question"],
                        "label": p["label"],
                        "subject": p["subject"],
                        "item": p["item"],
                        "operator_id": p["operator_id"],
                    }
                    for p in e["premises"]
                ],
            }
        )
    blob = json.dumps(canonical, sort_keys=True, separators=(",", ":")).encode("utf-8")
    digest = hashlib.sha256(blob).hexdigest()
    return {
        "manifest_version": "ff-lfm3-09-terminal-v1",
        "n_episodes": len(episodes),
        "n_premises": n_prem,
        "n_families": len({e["family_id"] for e in episodes}),
        "by_regime": dict(sorted(by_reg.items())),
        "by_p_count": dict(sorted(by_p.items())),
        "sha256": digest,
    }


def save_dual_checkpoint(path: Path, bundle: dict) -> str:
    payload = {
        "model_kind": bundle["model_kind"],
        "state_dict": {k: v.detach().cpu() for k, v in bundle["model"].state_dict().items()},
        "stats": bundle["stats"],
        "parameters": int(bundle["parameters"]),
        "fit_seconds": float(bundle["fit_seconds"]),
        "extra_config": bundle.get("extra_config", {}),
    }
    torch.save(payload, path)
    return hashlib.sha256(path.read_bytes()).hexdigest()


def load_dual_checkpoint(path: Path) -> dict:
    ck = torch.load(path, map_location="cpu", weights_only=False)
    kind = ck["model_kind"]
    d2 = 2 * len(ck["stats"]["c_m15"])
    if kind == "dual_d2":
        model = DualDepthCoordArbiter(d2=d2, max_span_words=4)
    elif kind == "query_anchored":
        model = QueryAnchoredAntisymArbiter(d2=d2, rank=32, max_span_words=4)
    elif kind == "ordered_voice":
        model = OrderedPredVoiceArbiter(d2=d2, rank=32, max_span_words=4)
    else:
        raise ValueError(f"Unknown model_kind in checkpoint: {kind}")
    model.load_state_dict(ck["state_dict"], strict=True)
    model.eval()
    return {
        "model": model,
        "model_kind": kind,
        "stats": ck["stats"],
        "parameters": int(ck["parameters"]),
        "fit_seconds": float(ck["fit_seconds"]),
        "extra_config": ck.get("extra_config", {}),
        "checkpoint_sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def verify_dual_feature_abi_parity(ext, bundle: dict, sentinel_items: list[dict]) -> dict:
    """Verify dual-depth L14+L15 extraction & model parity between batch_size=1 and batch_size=16."""
    f1 = extract_09_dual_depth(ext, sentinel_items, batch_size=1, max_span_words=4)
    f16 = extract_09_dual_depth(ext, sentinel_items, batch_size=16, max_span_words=4)

    max_q14, max_q15, max_c14, max_c15 = 0.0, 0.0, 0.0, 0.0
    for i in range(len(sentinel_items)):
        max_q14 = max(max_q14, float(np.max(np.abs(f1["q_l14_words"][i] - f16["q_l14_words"][i]))))
        max_q15 = max(max_q15, float(np.max(np.abs(f1["q_l15_words"][i] - f16["q_l15_words"][i]))))
        for a, b in zip(f1["c_l14_words"][i], f16["c_l14_words"][i]):
            max_c14 = max(max_c14, float(np.max(np.abs(a - b))))
        for a, b in zip(f1["c_l15_words"][i], f16["c_l15_words"][i]):
            max_c15 = max(max_c15, float(np.max(np.abs(a - b))))

    u = np.arange(len(sentinel_items), dtype=np.int64)
    inf_metas = [
        {
            "premise_idx": i,
            "question": it["question"],
            "raw_question": it["question_raw"],
            "operator_id": it.get("operator_id", "IDENTITY"),
        }
        for i, it in enumerate(sentinel_items)
    ]
    r1 = run_dual_inference(bundle, f1, sentinel_items, inf_metas, u, chunk_size=32, device_str="cpu")["receipts"]
    r16 = run_dual_inference(bundle, f16, sentinel_items, inf_metas, u, chunk_size=32, device_str="cpu")["receipts"]

    max_pdiff = 0.0
    flips = 0
    for a, b in zip(r1, r16):
        max_pdiff = max(max_pdiff, max(abs(pa - pb) for pa, pb in zip(a.probs, b.probs)))
        if a.state != b.state:
            flips += 1

    return {
        "n_sentinels": len(sentinel_items),
        "vocab_size": int(ext.tokenizer.vocab_size),
        "surfaces": ["L14_conv", "L15_global"],
        "max_span_words": 4,
        "max_q_l14_diff": max_q14,
        "max_q_l15_diff": max_q15,
        "max_c_l14_diff": max_c14,
        "max_c_l15_diff": max_c15,
        "max_prob_diff": max_pdiff,
        "decision_flips": flips,
        "abi_passed": bool(flips == 0 and max(max_q14, max_q15, max_c14, max_c15) < 5e-2),
    }


def oracle_receipts_for_episodes(episodes: list[dict], ep_prem_slices: list[tuple[int, int]], eval_metas: list[dict]) -> list[PremiseReceipt]:
    receipts: list[PremiseReceipt] = []
    for e, (st, en) in zip(episodes, ep_prem_slices):
        for j in range(st, en):
            meta = eval_metas[j]
            st_id = w09.symbolic_parser_predict_09(e["observation_text"], meta["raw_question"])
            pr = [0.0, 0.0, 0.0]
            pr[st_id] = 1.0
            receipts.append(
                PremiseReceipt(
                    premise_idx=int(meta["premise_idx"]),
                    question_text=meta["raw_question"],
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
    return receipts


def _false_applicable_rate(y_act: np.ndarray, p_act: np.ndarray) -> float | None:
    mask = (y_act == 1) | (y_act == 2)
    return None if not mask.any() else float(np.mean(p_act[mask] == 0))


def _false_blocked_rate(y_act: np.ndarray, p_act: np.ndarray) -> float | None:
    mask = (y_act == 0) | (y_act == 2)
    return None if not mask.any() else float(np.mean(p_act[mask] == 1))


def _auroc_err(err_labels: np.ndarray, scores: np.ndarray) -> float | None:
    if len(err_labels) == 0 or err_labels.min() == err_labels.max():
        return None
    return r05._auroc(err_labels, scores)


def score_system(
    name: str,
    episodes: list[dict],
    prem_receipts: list[PremiseReceipt],
    ep_prem_slices: list[tuple[int, int]],
    eval_metas: list[dict],
    margin_gate: float = 0.0,
    entropy_gate: float | None = None,
) -> tuple[dict, dict[str, list[int]], np.ndarray]:
    """Score premise-level grounding & deterministic episode action applicability."""
    p_true = np.asarray([m["label"] for m in eval_metas], dtype=np.int64)
    p_pred_eff = []
    p_margins, p_qent, p_cent = [], [], []
    q_subj_hits, q_obj_hits = [], []
    by_prem_reg = defaultdict(list)

    for i, (r, meta) in enumerate(zip(prem_receipts, eval_metas)):
        eff_st = r.state_id
        if (margin_gate > 0.0 and r.margin < margin_gate) or (
            entropy_gate is not None and max(r.q_ptr_entropy, r.c_ptr_entropy_max) > entropy_gate
        ):
            eff_st = 2
        p_pred_eff.append(eff_st)
        p_margins.append(r.margin)
        p_qent.append(r.q_ptr_entropy)
        p_cent.append(r.c_ptr_entropy_max)
        q_subj_hits.append(float(r.selected_q_subj.strip(" ,.:;?").lower() == meta["subject"].lower()))
        q_obj_hits.append(float(r.selected_q_obj.strip(" ,.:;?").lower() == meta["item"].lower()))
        by_prem_reg[meta["grammar_regime"]].append(i)

    p_pred_arr = np.asarray(p_pred_eff, dtype=np.int64)
    prem_cm = classification_metrics(p_true, p_pred_arr, 3)
    prem_cm["false_supported_rate"] = r05._false_supported_rate(p_true, p_pred_arr)
    prem_cm["q_subj_exact_acc"] = float(np.mean(q_subj_hits))
    prem_cm["q_obj_exact_acc"] = float(np.mean(q_obj_hits))

    prem_by_reg = {}
    for reg, idxs in sorted(by_prem_reg.items()):
        ia = np.asarray(idxs, dtype=np.int64)
        cm_r = classification_metrics(p_true[ia], p_pred_arr[ia], 3)
        cm_r["false_supported_rate"] = r05._false_supported_rate(p_true[ia], p_pred_arr[ia])
        cm_r["q_subj_exact_acc"] = float(np.mean([q_subj_hits[j] for j in idxs]))
        cm_r["q_obj_exact_acc"] = float(np.mean([q_obj_hits[j] for j in idxs]))
        prem_by_reg[reg] = cm_r

    raw_errs = (np.asarray([r.state_id for r in prem_receipts], dtype=np.int64) != p_true).astype(np.int64)
    error_detection = {
        "raw_error_count": int(raw_errs.sum()),
        "neg_margin_auroc": _auroc_err(raw_errs, -np.asarray(p_margins)),
        "q_entropy_auroc": _auroc_err(raw_errs, np.asarray(p_qent)),
        "max_entropy_auroc": _auroc_err(raw_errs, np.maximum(np.asarray(p_qent), np.asarray(p_cent))),
    }

    act_true = np.asarray([e["action_label"] for e in episodes], dtype=np.int64)
    act_preds = [decide_applicability(prem_receipts[st:en], margin_gate=margin_gate, entropy_gate=entropy_gate)["decision_id"] for st, en in ep_prem_slices]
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
            prem_idx_b = [j for ei in idxs for j in range(ep_prem_slices[ei][0], ep_prem_slices[ei][1])]
            pia = np.asarray(prem_idx_b, dtype=np.int64)
            p_acc_b = float(np.mean(p_pred_arr[pia] == p_true[pia]))
            cm["premise_acc"] = p_acc_b
            out[str(k)] = cm
        return out

    fams = sorted({e["family_id"] for e in episodes})
    regimes_present = sorted({e["grammar_regime"] for e in episodes})
    fam_vecs = {}
    for reg in regimes_present:
        fam_vecs[f"regime_{reg}"] = [
            int(all(int(act_true[i] == act_pred_arr[i]) for i, e in enumerate(episodes) if e["family_id"] == f and e["grammar_regime"] == reg))
            for f in fams
        ]
    fam_vecs["all_regimes_complete"] = [
        int(all(int(act_true[i] == act_pred_arr[i]) for i, e in enumerate(episodes) if e["family_id"] == f))
        for f in fams
    ]

    summary = {
        "system": name,
        "n_episodes": len(episodes),
        "n_premises": len(eval_metas),
        "premise_overall": prem_cm,
        "premise_by_regime": prem_by_reg,
        "error_detection_auroc": error_detection,
        "action_overall": act_overall,
        "action_by_p_count": _agg(lambda e: f"p={e['p_count']}"),
        "action_by_regime": _agg(lambda e: e["grammar_regime"]),
        "action_by_structure": _agg(lambda e: e["structure"]),
        "complete_families": {k: int(sum(v)) for k, v in fam_vecs.items()},
    }
    return summary, fam_vecs, act_pred_arr


def _get_recall(cm: dict, cls_idx: int) -> float:
    r = cm["per_class_recall"][cls_idx]
    return 0.0 if r is None else float(r)


def extract_13_scorecard(summary: dict, mode: str = "dev_ff08") -> dict:
    """Compute all 13 FF08 red-to-green metrics & pass/fail against targets."""
    act = summary["action_overall"]
    by_reg = summary["action_by_regime"]
    by_p = summary["action_by_p_count"]

    if mode == "term09":
        reg_map = {
            "known": "known",
            "heldout": "heldout_09",
            "multiword": "multiword_09",
            "negated_in_env": "negated_in_env_09",
            "negated_stress": "negated_stress_09",
        }
    else:
        reg_map = {
            "known": "known",
            "heldout": "heldout",
            "multiword": "multiword",
            "negated_in_env": "negated_in_env",
            "negated_stress": "negated_stress_boundary",
        }

    vals = {
        "premise_acc": float(summary["premise_overall"]["accuracy"]),
        "action_acc": float(act["accuracy"]),
        "APPLICABLE_rec": _get_recall(act, 0),
        "BLOCKED_rec": _get_recall(act, 1),
        "UNKNOWN_rec": _get_recall(act, 2),
        "false_APP": float(act["false_applicable_rate"] or 0.0),
        "false_BLK": float(act["false_blocked_rate"] or 0.0),
        "known": float(by_reg[reg_map["known"]]["accuracy"]),
        "heldout": float(by_reg[reg_map["heldout"]]["accuracy"]),
        "multiword": float(by_reg[reg_map["multiword"]]["accuracy"]),
        "negated_in_env": float(by_reg[reg_map["negated_in_env"]]["accuracy"]),
        "negated_stress": float(by_reg[reg_map["negated_stress"]]["accuracy"]),
        "p_8": float(by_p["p=8"]["accuracy"]),
    }

    card = {}
    green = 0
    for k, v in vals.items():
        op, thr = GREEN_TARGETS_13[k]
        ok = (v >= thr) if op == ">=" else (v <= thr)
        if ok:
            green += 1
        card[k] = {
            "value": v,
            "ff08_baseline": FF08_BASELINE_13[k],
            "delta_vs_ff08": v - FF08_BASELINE_13[k],
            "target": f"{op} {thr:.3f}",
            "green": bool(ok),
        }
    return {"metrics": card, "green_count": green, "total": len(vals)}


def compute_pareto_and_leaderboard(entries: list[dict]) -> tuple[list[dict], list[dict]]:
    """
    Compute non-dominated Pareto frontier among deployable candidates (excluding ExactOracleRule reference) over:
      maximize action_acc, minimize false_blocked_rate, minimize false_applicable_rate,
      minimize parameters, minimize inference_seconds
    """
    n = len(entries)
    for i in range(n):
        a = entries[i]
        if a["system"] == "ExactOracleRule":
            a["pareto_optimal"] = False
            a["dominated_by"] = []
            continue
        dominated_by = []
        for j in range(n):
            if i == j or entries[j]["system"] == "ExactOracleRule":
                continue
            b = entries[j]
            # Does b dominate a on all 5 objectives (and strictly better on at least one)?
            ge_all = (
                b["action_acc"] >= a["action_acc"] - 1e-6
                and b["false_blocked_rate"] <= a["false_blocked_rate"] + 1e-6
                and b["false_applicable_rate"] <= a["false_applicable_rate"] + 1e-6
                and b["parameters"] <= a["parameters"]
                and b["inference_seconds"] <= a["inference_seconds"] + 0.05
            )
            gt_any = (
                b["action_acc"] > a["action_acc"] + 1e-4
                or b["false_blocked_rate"] < a["false_blocked_rate"] - 1e-4
                or b["false_applicable_rate"] < a["false_applicable_rate"] - 1e-4
                or b["parameters"] < a["parameters"]
                or b["inference_seconds"] < a["inference_seconds"] - 0.1
            )
            if ge_all and gt_any:
                dominated_by.append(b["system"])
        a["pareto_optimal"] = len(dominated_by) == 0
        a["dominated_by"] = dominated_by

    pareto = [dict(e) for e in entries if e["pareto_optimal"]]
    pareto.sort(key=lambda x: (-x["action_acc"], x["false_blocked_rate"], x["parameters"]))
    leaderboard = sorted(
        [dict(e) for e in entries],
        key=lambda x: (
            not (x["false_applicable_rate"] <= 0.015),
            -x["action_acc"],
            x["false_blocked_rate"],
            -x["worst_regime_acc"],
        ),
    )
    return pareto, leaderboard


def build_error_anatomy(
    episodes: list[dict],
    ep_prem_slices: list[tuple[int, int]],
    eval_metas: list[dict],
    receipts: list[PremiseReceipt],
    act_preds: np.ndarray,
) -> dict:
    """Detailed anatomy of unresolved premise and action errors without tuning or filtering."""
    prem_buckets = defaultdict(int)
    prem_by_reg = defaultdict(lambda: defaultdict(int))
    act_buckets = defaultdict(int)
    act_by_reg = defaultdict(lambda: defaultdict(int))
    examples = []

    for ei, (e, (st, en)) in enumerate(zip(episodes, ep_prem_slices)):
        yt_a = int(e["action_label"])
        yp_a = int(act_preds[ei])
        reg = e["grammar_regime"]

        if yp_a != yt_a:
            if yp_a == 0:
                ab = "false_applicable"
            elif yp_a == 1:
                ab = "false_blocked"
            else:
                ab = "deferred_to_unknown_or_false_unknown"
            act_buckets[ab] += 1
            act_by_reg[reg][ab] += 1

        ep_wrong_prems = []
        for gi in range(st, en):
            m = eval_metas[gi]
            r = receipts[gi]
            yt = int(m["label"])
            yp = int(r.state_id)
            if yp == yt:
                continue

            q_ok = (
                r.selected_q_subj.strip(" ,.:;?").lower() == m["subject"].lower()
                and r.selected_q_obj.strip(" ,.:;?").lower() == m["item"].lower()
            )
            if r.envelope_warnings:
                cat = f"verified_defer:{','.join(sorted(set(r.envelope_warnings)))}"
            elif not q_ok:
                cat = "q_span_wrong"
            elif yt == 2 and yp != 2:
                cat = "unknown_under_abstain"
            elif yt != 2 and yp == 2:
                cat = "false_abstain_to_unknown"
            else:
                cat = f"polarity_flip_{PREMISE_LABELS[yt]}_to_{PREMISE_LABELS[yp]}"
            prem_buckets[cat] += 1
            prem_by_reg[reg][cat] += 1
            ep_wrong_prems.append(
                {
                    "premise_idx": int(m["premise_idx"]),
                    "question": m["raw_question"],
                    "operator_id": m["operator_id"],
                    "gold_subject": m["subject"],
                    "gold_item": m["item"],
                    "pred_q_subj": r.selected_q_subj,
                    "pred_q_obj": r.selected_q_obj,
                    "gold_state": PREMISE_LABELS[yt],
                    "pred_state": r.state,
                    "margin": round(r.margin, 4),
                    "q_ptr_entropy": round(r.q_ptr_entropy, 4),
                    "warnings": list(r.envelope_warnings),
                    "category": cat,
                }
            )

        if yp_a != yt_a and len(examples) < 15:
            examples.append(
                {
                    "episode_id": e["episode_id"],
                    "grammar_regime": reg,
                    "structure": e["structure"],
                    "p_count": e["p_count"],
                    "true_action": ACTION_LABELS[yt_a],
                    "pred_action": ACTION_LABELS[yp_a],
                    "wrong_premises": ep_wrong_prems,
                }
            )

    return {
        "n_episodes": len(episodes),
        "n_action_errors": int(sum(act_buckets.values())),
        "action_error_buckets": dict(sorted(act_buckets.items(), key=lambda kv: -kv[1])),
        "action_error_by_regime": {k: dict(v) for k, v in sorted(act_by_reg.items())},
        "n_premises": len(eval_metas),
        "n_premise_errors": int(sum(prem_buckets.values())),
        "premise_error_buckets": dict(sorted(prem_buckets.items(), key=lambda kv: -kv[1])),
        "premise_error_by_regime": {k: dict(v) for k, v in sorted(prem_by_reg.items())},
        "sample_error_episodes": examples,
    }
