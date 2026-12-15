"""FF-LFM3-02: Canonicalization, Teaching Symmetry, and Cross-Depth Accessibility."""
import hashlib
import re
import time
from collections import Counter, defaultdict

import numpy as np

from common02 import (
    ARTIFACTS_DIR,
    CHECKPOINT_NAMES,
    LFM3Extractor,
    classification_metrics,
    ensure_02_dirs,
    eval_linear_probe,
    fit_linear_probe,
    unknown_precision_recall,
    write_json,
)
import worlds_00ab as w00
import worlds_02 as w02


def _hash_tfidf(texts: list[str], dim: int = 2048, idf: np.ndarray | None = None):
    counts = np.zeros((len(texts), dim), dtype=np.float64)
    for row_i, text in enumerate(texts):
        low = text.lower()
        words = re.findall(r"[a-z0-9]+", low)
        tokens = list(words)
        tokens.extend(f"{words[i]}_{words[i+1]}" for i in range(len(words) - 1))
        for w in words:
            padded = f"<{w}>"
            for n in (3, 4, 5):
                if len(padded) >= n:
                    tokens.extend(padded[j : j + n] for j in range(len(padded) - n + 1))
        for tok, cnt in Counter(tokens).items():
            h = int.from_bytes(hashlib.blake2b(tok.encode("utf-8"), digest_size=8).digest(), "big")
            col = h % dim
            sign = 1.0 if ((h >> 63) & 1) == 0 else -1.0
            counts[row_i, col] += sign * (1.0 + np.log(cnt))
    if idf is None:
        df = np.sum(counts != 0, axis=0)
        idf = np.log((1.0 + len(texts)) / (1.0 + df)) + 1.0
    mat = counts * idf
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    return np.divide(mat, np.maximum(norms, 1e-12)), idf


def _polarity_and_sufficiency(y_true: np.ndarray, y_pred: np.ndarray) -> dict:
    """Report polarity (SUPPORTED vs CONTRADICTED) separately from evidence sufficiency (UNKNOWN)."""
    known_mask = (y_true == 0) | (y_true == 1)
    supp_as_cont = int(np.sum((y_true == 0) & (y_pred == 1)))
    cont_as_supp = int(np.sum((y_true == 1) & (y_pred == 0)))
    known_exact = int(np.sum(y_true[known_mask] == y_pred[known_mask]))
    known_n = int(np.sum(known_mask))
    # Polarity-only accuracy among cases where prediction is also known (0/1) vs overall known truth:
    return {
        "known_n": known_n,
        "known_truth_exact_acc": float(known_exact / known_n) if known_n else None,
        "supported_as_contradicted": supp_as_cont,
        "contradicted_as_supported": cont_as_supp,
        "known_as_unknown": int(np.sum(known_mask & (y_pred == 2))),
        "unknown": unknown_precision_recall(y_true, y_pred),
    }


def _audit_02_splits(rows_by_split: dict[str, list[dict]], prep_prompts: dict[str, list[str]], all_rows: list[dict], split_slices: dict[str, tuple[int, int]]):
    out = {}
    for pkey in ("ub09_only", "ub09_ub12"):
        by_prompt = defaultdict(set)
        split_stats = {}
        prompts = prep_prompts[pkey]
        for sname, (lo, hi) in split_slices.items():
            pset = set()
            for idx in range(lo, hi):
                r = all_rows[idx]
                p = prompts[idx]
                pset.add(p)
                y = int(r["label"])
                head_y = (1 if y == 0 else (0 if y == 1 else 2)) if r.get("operator_id") == "NOT" else y
                by_prompt[p].add(head_y)
            split_stats[sname] = {
                "rows": hi - lo,
                "unique_prompts": len(pset),
                "diversity_ratio": len(pset) / (hi - lo),
            }
        collisions = sum(1 for targets in by_prompt.values() if len(targets) > 1)
        out[pkey] = {
            "total_unique": len(by_prompt),
            "neural_target_collisions": collisions,
            "by_split": split_stats,
        }
    return out


def _family_metrics_02(preds_by_view: dict) -> dict:
    by_fam = defaultdict(lambda: defaultdict(list))
    all_y, all_p = [], []
    for vname, (vrows, vy, preds) in preds_by_view.items():
        all_y.append(vy)
        all_p.append(preds)
        for r, yt, yp in zip(vrows, vy, preds):
            by_fam[r["family_id"]][vname].append(int(yt == yp))

    all_y = np.concatenate(all_y)
    all_p = np.concatenate(all_p)
    fams = sorted(by_fam)

    active_plus_unseen = sum(
        all(by_fam[f]["eval_active_02"])
        and all(by_fam[f]["eval_unseen_passive_custody"])
        and all(by_fam[f]["eval_unseen_passive_ledger"])
        for f in fams
    )
    unseen_passives_only = sum(
        all(by_fam[f]["eval_unseen_passive_custody"])
        and all(by_fam[f]["eval_unseen_passive_ledger"])
        for f in fams
    )
    reversal_all = sum(
        by_fam[f]["eval_active_02"][0] == 1
        and all(by_fam[f]["eval_active_swap_query"])
        and all(by_fam[f]["eval_active_rev_trap"])
        and all(by_fam[f]["eval_unseen_passive_rev_custody"])
        and all(by_fam[f]["eval_unseen_passive_rev_ledger"])
        for f in fams
    )
    full_all = sum(
        all(ok for vlist in by_fam[f].values() for ok in vlist)
        for f in fams
    )
    pol_suf = _polarity_and_sufficiency(all_y, all_p)
    return {
        "families": len(fams),
        "fam_active_plus_unseen_passives": int(active_plus_unseen),
        "fam_unseen_passives_both": int(unseen_passives_only),
        "fam_reversal_all5": int(reversal_all),
        "fam_full_all_views": int(full_all),
        "overall_accuracy": float(np.mean(all_y == all_p)),
        "polarity_and_sufficiency": pol_suf,
    }


def _family_metrics_00(preds_by_view: dict) -> dict:
    by_fam = defaultdict(lambda: defaultdict(list))
    all_y, all_p = [], []
    for vname, (vrows, vy, preds) in preds_by_view.items():
        all_y.append(vy)
        all_p.append(preds)
        for r, yt, yp in zip(vrows, vy, preds):
            by_fam[r["family_id"]][vname].append(int(yt == yp))
    all_y = np.concatenate(all_y)
    all_p = np.concatenate(all_p)
    fams = sorted(by_fam)
    role_ok = sum(
        by_fam[f]["base"][0] == 1
        and all(by_fam[f]["swap_query"])
        and all(by_fam[f]["reversed_premise_trap"])
        for f in fams
    )
    return {
        "families": len(fams),
        "role_swap_paired_all3": int(role_ok),
        "overall_accuracy": float(np.mean(all_y == all_p)),
    }


def main():
    ensure_02_dirs()

    tr_act, tr_bal, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = []
    for r in ev02_raw:
        if r["view"] == "eval_unseen_passive_neg":
            cq = w02.compile_question(r["question"])
            ev02.append(
                {
                    **r,
                    "view": "eval_unseen_passive_neg_ub07",
                    "question": cq["raw_canonical_preserving_style"],
                    "operator_id": cq["operator_id"],
                }
            )
        else:
            ev02.append({**r, "operator_id": "IDENTITY"})

    # Load FF-LFM3-00 EVAL for regression diagnostics.
    ds00 = w00.generate_00ab_dataset(n_train_families=180, n_eval_families=60)
    ev00 = []
    for r in ds00:
        if r["split"] == "EVAL":
            if r["view"] == "negated_question":
                cq = w02.compile_question(r["question"])
                ev00.append(
                    {
                        **r,
                        "view": "negated_question_ub07",
                        "question": cq["raw_canonical_preserving_style"],
                        "operator_id": cq["operator_id"],
                    }
                )
            else:
                ev00.append({**r, "operator_id": "IDENTITY"})

    all_rows = tr_act + tr_bal + ev02 + ev00
    n_act, n_bal, n_ev02 = len(tr_act), len(tr_bal), len(ev02)
    split_slices = {
        "TRAIN_ACTIVE": (0, n_act),
        "TRAIN_BALANCED": (n_act, n_act + n_bal),
        "EVAL_02": (n_act + n_bal, n_act + n_bal + n_ev02),
        "EVAL_00_REG": (n_act + n_bal + n_ev02, len(all_rows)),
    }
    tr_act_idx = list(range(*split_slices["TRAIN_ACTIVE"]))
    tr_bal_idx = list(range(*split_slices["TRAIN_BALANCED"]))

    ev02_views = defaultdict(list)
    for i in range(*split_slices["EVAL_02"]):
        ev02_views[all_rows[i]["view"]].append(i)

    ev00_views = defaultdict(list)
    for i in range(*split_slices["EVAL_00_REG"]):
        ev00_views[all_rows[i]["view"]].append(i)

    # Preprocess all rows under UB-09 only vs UB-09 + UB-12.
    prep_prompts = {"ub09_only": [], "ub09_ub12": []}
    entries_by_prep = {"ub09_only": [], "ub09_ub12": []}

    for r in all_rows:
        obs, q = r["observation_text"], r["question"]

        i_obs = w02.select_item_conditioned(obs, q)
        i_fmt = w00.make_prompt_formats(i_obs, q)
        prep_prompts["ub09_only"].append(i_fmt["E_first_text"])
        entries_by_prep["ub09_only"].append((i_fmt["E_first_text"], {"q": i_fmt["E_first_q_span"]}))

        c_obs, c_q = w02.normalize_roles(obs, q, strip_non_holds=True)
        c_fmt = w00.make_prompt_formats(c_obs, c_q)
        prep_prompts["ub09_ub12"].append(c_fmt["E_first_text"])
        entries_by_prep["ub09_ub12"].append((c_fmt["E_first_text"], {"q": c_fmt["E_first_q_span"]}))

    collision_report = _audit_02_splits({}, prep_prompts, all_rows, split_slices)
    print("COLLISION AUDIT:", collision_report, flush=True)

    # Extract frozen LFM3 hidden states cleanly per preprocessing stream.
    ext = LFM3Extractor(device="cuda")
    extracted = {}
    extract_costs = {}
    for pkey in ("ub09_only", "ub09_ub12"):
        unique_texts, unique_spans, t2u, row_uids = [], [], {}, []
        for text, spans in entries_by_prep[pkey]:
            if text not in t2u:
                t2u[text] = len(unique_texts)
                unique_texts.append(text)
                unique_spans.append(dict(spans))
            row_uids.append(t2u[text])
        res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=8, max_tokens=1024)
        extracted[pkey] = (res, np.asarray(row_uids, dtype=np.int64))
        extract_costs[pkey] = {
            "total_rows": len(all_rows),
            "unique_texts": len(unique_texts),
            "min_tokens": int(min(res["lengths"])),
            "median_tokens": float(np.median(res["lengths"])),
            "max_tokens": int(max(res["lengths"])),
            "extract_seconds_dedup": res["extract_seconds"],
            "ms_per_unique_text": 1000.0 * res["extract_seconds"] / len(unique_texts),
            "peak_cuda_bytes": res["peak_cuda_bytes"],
        }
        print(
            f"EXTRACTED_{pkey.upper()} unique={len(unique_texts)} med_tok={extract_costs[pkey]['median_tokens']:.0f} "
            f"sec={res['extract_seconds']:.2f} ({extract_costs[pkey]['ms_per_unique_text']:.2f} ms/text)",
            flush=True,
        )

    def _vec(pkey: str, surfaces: list[tuple[str, str]], row_indices: list[int]) -> np.ndarray:
        res, uids = extracted[pkey]
        u = uids[row_indices]
        parts = []
        for surf, ckpt in surfaces:
            c_i = CHECKPOINT_NAMES.index(ckpt)
            if surf == "final":
                parts.append(res["final_token"][u, c_i, :])
            elif surf == "qspan":
                parts.append(res["spans"]["q"][u, c_i, :])
            else:
                raise ValueError(surf)
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=1)

    readouts = {
        "dual_L14f_L15q": [("final", "L14_conv"), ("qspan", "L15_global")],
        "single_L15q": [("qspan", "L15_global")],
        "single_L14f": [("final", "L14_conv")],
        "ctrl_same_depth_L15f_L15q": [("final", "L15_global"), ("qspan", "L15_global")],
        "ctrl_same_pos_L14q_L15q": [("qspan", "L14_conv"), ("qspan", "L15_global")],
        "ctrl_final_norm_q": [("qspan", "final_norm")],
    }

    conditions = [
        ("A0_ub09_active", "ub09_only", tr_act_idx),
        ("A1_ub09_balanced", "ub09_only", tr_bal_idx),
        ("B0_composed_active", "ub09_ub12", tr_act_idx),
        ("B1_composed_balanced", "ub09_ub12", tr_bal_idx),
    ]

    results = {}
    for cond_name, pkey, tr_idx in conditions:
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        results[cond_name] = {}
        for rname, surfs in readouts.items():
            X_tr = _vec(pkey, surfs, tr_idx)
            probe = fit_linear_probe(X_tr, y_tr, c_reg=1.0)

            def _eval_split(views_dict):
                vm, pbv = {}, {}
                for vname, idxs in views_dict.items():
                    vrows = [all_rows[i] for i in idxs]
                    vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
                    X_ev = _vec(pkey, surfs, idxs)
                    _, probs, _ = eval_linear_probe(probe, X_ev)
                    out_probs = np.array(probs, copy=True)
                    for k, r in enumerate(vrows):
                        if r.get("operator_id") == "NOT":
                            out_probs[k] = w02.apply_operator(out_probs[k], "NOT")
                    preds = out_probs.argmax(axis=1)
                    pbv[vname] = (vrows, vy, preds)
                    m = classification_metrics(vy, preds, 3)
                    m["polarity_and_sufficiency"] = _polarity_and_sufficiency(vy, preds)
                    vm[vname] = m
                return vm, pbv

            vm02, pbv02 = _eval_split(ev02_views)
            vm00, pbv00 = _eval_split(ev00_views)
            results[cond_name][rname] = {
                "parameters": probe["parameters"],
                "train_acc": probe["train_acc"],
                "fit_seconds": probe["fit_seconds"],
                "ff02_views": vm02,
                "ff02_family": _family_metrics_02(pbv02),
                "ff00_regression_views": vm00,
                "ff00_regression_family": _family_metrics_00(pbv00),
            }

    # Symbolic & TF-IDF baselines
    baselines = {}
    for sym_name, allowed in [
        ("symbolic_full_grammar", "all"),
        ("symbolic_train_active_only", "active_only"),
        ("symbolic_train_balanced", "active_and_taught_passive"),
    ]:
        vm02, pbv02 = {}, {}
        for vname, idxs in ev02_views.items():
            vrows = [all_rows[i] for i in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            raw_p = [w02.symbolic_parser_predict(r["observation_text"], r["question"], allowed) for r in vrows]
            for k, r in enumerate(vrows):
                if r.get("operator_id") == "NOT" and raw_p[k] >= 0:
                    raw_p[k] = 1 if raw_p[k] == 0 else (0 if raw_p[k] == 1 else 2)
            p_arr = np.asarray(raw_p, dtype=np.int64)
            fails = int(np.sum(p_arr < 0))
            p_safe = np.where(p_arr < 0, (vy + 1) % 3, p_arr)
            pbv02[vname] = (vrows, vy, p_safe)
            cm = classification_metrics(vy, p_safe, 3)
            cm["parse_failures"] = fails
            vm02[vname] = cm
        baselines[sym_name] = {
            "ff02_views": vm02,
            "ff02_family": _family_metrics_02(pbv02),
        }

    for cond_name, pkey, tr_idx in conditions:
        bkey = f"tfidf_{cond_name}"
        corpus = prep_prompts[pkey]
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        X_tr_t, idf = _hash_tfidf([corpus[i] for i in tr_idx], dim=2048)
        m = fit_linear_probe(X_tr_t, y_tr, c_reg=1.0)
        vm02, pbv02 = {}, {}
        for vname, idxs in ev02_views.items():
            vrows = [all_rows[i] for i in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            X_ev_t, _ = _hash_tfidf([corpus[i] for i in idxs], dim=2048, idf=idf)
            _, probs, _ = eval_linear_probe(m, X_ev_t)
            out_probs = np.array(probs, copy=True)
            for k, r in enumerate(vrows):
                if r.get("operator_id") == "NOT":
                    out_probs[k] = w02.apply_operator(out_probs[k], "NOT")
            preds = out_probs.argmax(axis=1)
            pbv02[vname] = (vrows, vy, preds)
            cm = classification_metrics(vy, preds, 3)
            cm["polarity_and_sufficiency"] = _polarity_and_sufficiency(vy, preds)
            vm02[vname] = cm
        baselines[bkey] = {
            "parameters": m["parameters"],
            "train_acc": m["train_acc"],
            "ff02_views": vm02,
            "ff02_family": _family_metrics_02(pbv02),
        }

    out = {
        "counts": {
            "train_families": 180,
            "train_cases_per_condition": 540,
            "eval_families": 80,
            "eval_view_counts": {k: len(v) for k, v in ev02_views.items()},
        },
        "collision_audit": collision_report,
        "extraction_costs": extract_costs,
        "factorial_results": results,
        "baselines": baselines,
    }
    write_json(ARTIFACTS_DIR / "results_02.json", out)

    print("\n=== PRIMARY 2x2 FACTORIAL: dual_L14f_L15q (4,096-d, 12,291 params) ===")
    for cond_name, _, _ in conditions:
        r = results[cond_name]["dual_L14f_L15q"]
        v = r["ff02_views"]
        f = r["ff02_family"]
        ps = f["polarity_and_sufficiency"]
        r00 = r["ff00_regression_family"]
        print(
            f"  {cond_name:22s} | act={v['eval_active_02']['accuracy']:.1%} tPas={v['eval_taught_passive_02']['accuracy']:.1%} "
            f"| unCust={v['eval_unseen_passive_custody']['accuracy']:.1%} unLedg={v['eval_unseen_passive_ledger']['accuracy']:.1%} "
            f"| swap={v['eval_active_swap_query']['accuracy']:.1%} actRev={v['eval_active_rev_trap']['accuracy']:.1%} "
            f"custRev={v['eval_unseen_passive_rev_custody']['accuracy']:.1%} ledgRev={v['eval_unseen_passive_rev_ledger']['accuracy']:.1%} "
            f"| knownPol={ps['known_truth_exact_acc']:.1%} UNK_P/R={ps['unknown']['precision']:.2f}/{ps['unknown']['recall']:.2f} "
            f"| fam_full={f['fam_full_all_views']}/80 | FF00={r00['overall_accuracy']:.1%} ({r00['role_swap_paired_all3']}/60)"
        )

    print("\n=== SINGLE-DEPTH & MATCHED-WIDTH CONTROLS (A1 vs B1) ===")
    for cond_name in ("A0_ub09_active", "A1_ub09_balanced", "B0_composed_active", "B1_composed_balanced"):
        print(f"-- {cond_name} --")
        for rname in readouts:
            r = results[cond_name][rname]
            v = r["ff02_views"]
            f = r["ff02_family"]
            print(
                f"  {rname:26s} ({r['parameters']:5d}p) | act={v['eval_active_02']['accuracy']:.1%} "
                f"tPas={v['eval_taught_passive_02']['accuracy']:.1%} unCust={v['eval_unseen_passive_custody']['accuracy']:.1%} "
                f"unLedg={v['eval_unseen_passive_ledger']['accuracy']:.1%} custRev={v['eval_unseen_passive_rev_custody']['accuracy']:.1%} "
                f"| fam_unseen={f['fam_unseen_passives_both']}/80 fam_rev={f['fam_reversal_all5']}/80 fam_full={f['fam_full_all_views']}/80"
            )

    print("\n=== TF-IDF & SYMBOLIC BASELINES ===")
    for bname, b in baselines.items():
        v = b["ff02_views"]
        f = b["ff02_family"]
        print(
            f"  {bname:28s} | act={v['eval_active_02']['accuracy']:.1%} tPas={v['eval_taught_passive_02']['accuracy']:.1%} "
            f"unCust={v['eval_unseen_passive_custody']['accuracy']:.1%} unLedg={v['eval_unseen_passive_ledger']['accuracy']:.1%} "
            f"custRev={v['eval_unseen_passive_rev_custody']['accuracy']:.1%} | fam_full={f['fam_full_all_views']}/80"
        )
    print("RESULTS_02_WRITTEN")


if __name__ == "__main__":
    main()
