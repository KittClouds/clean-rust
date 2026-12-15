"""03B & 03C: Query-Conditioned Sufficiency Teaching vs Extra UNKNOWN Exposure on Frozen LFM3."""
import hashlib
import re
from collections import Counter, defaultdict

import numpy as np

from common03 import (
    ARTIFACTS_DIR,
    CHECKPOINT_NAMES,
    LFM3Extractor,
    classification_metrics,
    ensure_03_dirs,
    eval_linear_probe,
    fit_linear_probe,
    paired_family_bootstrap,
    unknown_precision_recall,
    write_json,
)
import worlds_00ab as w00
import worlds_02 as w02
import worlds_03 as w03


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
    known_mask = (y_true == 0) | (y_true == 1)
    known_n = int(np.sum(known_mask))
    known_exact = int(np.sum(y_true[known_mask] == y_pred[known_mask]))
    return {
        "known_n": known_n,
        "known_truth_exact_acc": float(known_exact / known_n) if known_n else None,
        "supported_as_contradicted": int(np.sum((y_true == 0) & (y_pred == 1))),
        "contradicted_as_supported": int(np.sum((y_true == 1) & (y_pred == 0))),
        "known_as_unknown": int(np.sum(known_mask & (y_pred == 2))),
        "unknown": unknown_precision_recall(y_true, y_pred),
    }


def _family_summary(preds_by_view: dict, view_groups: dict[str, list[str]]) -> tuple[dict, dict[str, list[int]]]:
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

    group_vecs = {}
    group_counts = {}
    for gname, vlist in view_groups.items():
        vec = [int(all(all(by_fam[f][v]) for v in vlist)) for f in fams]
        group_vecs[gname] = vec
        group_counts[gname] = int(sum(vec))

    full_vec = [int(all(ok for vlist in by_fam[f].values() for ok in vlist)) for f in fams]
    group_vecs["fam_full"] = full_vec
    group_counts["fam_full"] = int(sum(full_vec))

    return {
        "families": len(fams),
        **group_counts,
        "overall_accuracy": float(np.mean(all_y == all_p)),
        "polarity_and_sufficiency": _polarity_and_sufficiency(all_y, all_p),
    }, group_vecs


def main():
    ensure_03_dirs()
    arm_a1, arm_unk, arm_swap = w03.build_03b_train_arms()
    ev03 = w03.generate_03c_eval(n_eval_families=80)

    # FF-LFM3-02 EVAL for exact regression comparison against 49/80.
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = []
    for r in ev02_raw:
        if r["view"] == "eval_unseen_passive_neg":
            cq = w03.compile_question(r["question"])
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

    all_rows = arm_a1 + arm_unk + arm_swap + ev03 + ev02
    n1, n2, n3, n_ev03 = len(arm_a1), len(arm_unk), len(arm_swap), len(ev03)

    train_arms = {
        "A1_reference": list(range(0, n1)),
        "UNKNOWN_balanced": list(range(n1, n1 + n2)),
        "Query_swap_paired": list(range(n1 + n2, n1 + n2 + n3)),
    }

    ev03_views = defaultdict(list)
    for i in range(n1 + n2 + n3, n1 + n2 + n3 + n_ev03):
        ev03_views[all_rows[i]["view"]].append(i)

    ev02_views = defaultdict(list)
    for i in range(n1 + n2 + n3 + n_ev03, len(all_rows)):
        ev02_views[all_rows[i]["view"]].append(i)

    # Apply UB-09 item-conditioned filtering and extract with LFM3Extractor.
    prompts = []
    entries = []
    for r in all_rows:
        sel_obs = w03.select_item_conditioned(r["observation_text"], r["question"])
        fmt = w00.make_prompt_formats(sel_obs, r["question"])
        prompts.append(fmt["E_first_text"])
        entries.append((fmt["E_first_text"], {"q": fmt["E_first_q_span"]}))

    unique_texts, unique_spans, t2u, row_uids = [], [], {}, []
    for text, spans in entries:
        if text not in t2u:
            t2u[text] = len(unique_texts)
            unique_texts.append(text)
            unique_spans.append(dict(spans))
        row_uids.append(t2u[text])

    ext = LFM3Extractor(device="cuda")
    res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=8, max_tokens=1024)
    row_uids = np.asarray(row_uids, dtype=np.int64)
    print(
        f"EXTRACTED_03 unique={len(unique_texts)} total_rows={len(all_rows)} "
        f"sec={res['extract_seconds']:.2f} peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    def _vec(surfaces, idxs):
        u = row_uids[idxs]
        parts = []
        for surf, ckpt in surfaces:
            c_i = CHECKPOINT_NAMES.index(ckpt)
            parts.append(res["final_token"][u, c_i, :] if surf == "final" else res["spans"]["q"][u, c_i, :])
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=1)

    readouts = {
        "dual_L14f_L15q": [("final", "L14_conv"), ("qspan", "L15_global")],
        "single_L14f": [("final", "L14_conv")],
        "single_L15q": [("qspan", "L15_global")],
    }

    ev03_groups = {
        "fam_active_swap_and_rev": ["eval03_active_base", "eval03_active_swap_query", "eval03_active_rev_trap"],
        "fam_unseen_entrust_all": [
            "eval03_unseen_entrust",
            "eval03_unseen_entrust_swap_query",
            "eval03_unseen_entrust_rev_trap",
            "eval03_unseen_entrust_neg_ub07",
        ],
    }
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": [
            "eval_active_02",
            "eval_active_swap_query",
            "eval_active_rev_trap",
            "eval_unseen_passive_rev_custody",
            "eval_unseen_passive_rev_ledger",
        ],
    }

    results = {}
    fam_vecs_03 = {}
    fam_vecs_02 = {}

    for arm_name, tr_idx in train_arms.items():
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        results[arm_name] = {}
        fam_vecs_03[arm_name] = {}
        fam_vecs_02[arm_name] = {}

        for rname, surfs in readouts.items():
            probe = fit_linear_probe(_vec(surfs, tr_idx), y_tr, c_reg=1.0)

            def _eval(views_dict, groups_dict):
                vm, pbv = {}, {}
                for vname, idxs in views_dict.items():
                    vrows = [all_rows[i] for i in idxs]
                    vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
                    _, probs, _ = eval_linear_probe(probe, _vec(surfs, idxs))
                    out_probs = np.array(probs, copy=True)
                    for k, r in enumerate(vrows):
                        if r.get("operator_id") == "NOT":
                            out_probs[k] = w03.apply_operator(out_probs[k], "NOT")
                    preds = out_probs.argmax(axis=1)
                    pbv[vname] = (vrows, vy, preds)
                    m = classification_metrics(vy, preds, 3)
                    m["polarity_and_sufficiency"] = _polarity_and_sufficiency(vy, preds)
                    vm[vname] = m
                fam_sum, fvecs = _family_summary(pbv, groups_dict)
                return vm, fam_sum, fvecs

            vm03, fs03, fv03 = _eval(ev03_views, ev03_groups)
            vm02, fs02, fv02 = _eval(ev02_views, ev02_groups)
            fam_vecs_03[arm_name][rname] = fv03
            fam_vecs_02[arm_name][rname] = fv02

            # Combined query-swapped UNKNOWN recall across active + unseen_entrust
            sq_y = np.concatenate([
                np.asarray([all_rows[i]["label"] for i in ev03_views["eval03_active_swap_query"]]),
                np.asarray([all_rows[i]["label"] for i in ev03_views["eval03_unseen_entrust_swap_query"]]),
            ])
            # Recompute combined swap preds from vm03? Better: collect directly from _eval:
            # We can get them via confusion matrix sums from vm03!
            cm_act_sq = np.asarray(vm03["eval03_active_swap_query"]["confusion"])
            cm_ent_sq = np.asarray(vm03["eval03_unseen_entrust_swap_query"]["confusion"])
            cm_sq = cm_act_sq + cm_ent_sq
            unk_sq_rec = float(cm_sq[2, 2] / cm_sq[2].sum())
            unk_sq_prec = float(cm_sq[2, 2] / cm_sq[:, 2].sum()) if cm_sq[:, 2].sum() > 0 else 0.0

            results[arm_name][rname] = {
                "parameters": probe["parameters"],
                "train_counts": np.bincount(y_tr, minlength=3).tolist(),
                "train_acc": probe["train_acc"],
                "fit_seconds": probe["fit_seconds"],
                "combined_swap_unknown_recall": unk_sq_rec,
                "combined_swap_unknown_precision": unk_sq_prec,
                "ff03_views": vm03,
                "ff03_family": fs03,
                "ff02_regression_views": vm02,
                "ff02_regression_family": fs02,
            }

    # Paired bootstrap CIs for dual_L14f_L15q across the 3 teaching arms.
    paired_cis = {
        "ff03_full_swap_vs_A1": paired_family_bootstrap(
            fam_vecs_03["Query_swap_paired"]["dual_L14f_L15q"]["fam_full"],
            fam_vecs_03["A1_reference"]["dual_L14f_L15q"]["fam_full"],
        ),
        "ff03_full_swap_vs_UNKbal": paired_family_bootstrap(
            fam_vecs_03["Query_swap_paired"]["dual_L14f_L15q"]["fam_full"],
            fam_vecs_03["UNKNOWN_balanced"]["dual_L14f_L15q"]["fam_full"],
        ),
        "ff03_full_UNKbal_vs_A1": paired_family_bootstrap(
            fam_vecs_03["UNKNOWN_balanced"]["dual_L14f_L15q"]["fam_full"],
            fam_vecs_03["A1_reference"]["dual_L14f_L15q"]["fam_full"],
        ),
        "ff02_full_swap_vs_A1": paired_family_bootstrap(
            fam_vecs_02["Query_swap_paired"]["dual_L14f_L15q"]["fam_full"],
            fam_vecs_02["A1_reference"]["dual_L14f_L15q"]["fam_full"],
        ),
        "ff02_full_swap_vs_UNKbal": paired_family_bootstrap(
            fam_vecs_02["Query_swap_paired"]["dual_L14f_L15q"]["fam_full"],
            fam_vecs_02["UNKNOWN_balanced"]["dual_L14f_L15q"]["fam_full"],
        ),
    }

    # Symbolic & TF-IDF baselines on 03C.
    baselines = {}
    for sym_name, allowed in [("symbolic_full_grammar", "all"), ("symbolic_train_only_02", "train_only_02")]:
        vm03, pbv03 = {}, {}
        for vname, idxs in ev03_views.items():
            vrows = [all_rows[i] for i in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            raw_p = [w03.symbolic_parser_predict(r["observation_text"], r["question"], allowed) for r in vrows]
            for k, r in enumerate(vrows):
                if r.get("operator_id") == "NOT" and raw_p[k] >= 0:
                    raw_p[k] = 1 if raw_p[k] == 0 else (0 if raw_p[k] == 1 else 2)
            p_arr = np.asarray(raw_p, dtype=np.int64)
            fails = int(np.sum(p_arr < 0))
            p_safe = np.where(p_arr < 0, (vy + 1) % 3, p_arr)
            pbv03[vname] = (vrows, vy, p_safe)
            cm = classification_metrics(vy, p_safe, 3)
            cm["parse_failures"] = fails
            vm03[vname] = cm
        fs03, _ = _family_summary(pbv03, ev03_groups)
        baselines[sym_name] = {"ff03_views": vm03, "ff03_family": fs03}

    for arm_name, tr_idx in train_arms.items():
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        X_tr_t, idf = _hash_tfidf([prompts[i] for i in tr_idx], dim=2048)
        m = fit_linear_probe(X_tr_t, y_tr, c_reg=1.0)
        vm03, pbv03 = {}, {}
        for vname, idxs in ev03_views.items():
            vrows = [all_rows[i] for i in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            X_ev_t, _ = _hash_tfidf([prompts[i] for i in idxs], dim=2048, idf=idf)
            _, probs, _ = eval_linear_probe(m, X_ev_t)
            out_probs = np.array(probs, copy=True)
            for k, r in enumerate(vrows):
                if r.get("operator_id") == "NOT":
                    out_probs[k] = w03.apply_operator(out_probs[k], "NOT")
            preds = out_probs.argmax(axis=1)
            pbv03[vname] = (vrows, vy, preds)
            vm03[vname] = classification_metrics(vy, preds, 3)
        fs03, _ = _family_summary(pbv03, ev03_groups)
        baselines[f"tfidf_{arm_name}"] = {"ff03_views": vm03, "ff03_family": fs03}

    out = {
        "counts": {
            "unique_extracted_texts": len(unique_texts),
            "total_rows": len(all_rows),
            "extract_seconds": res["extract_seconds"],
            "peak_cuda_bytes": res["peak_cuda_bytes"],
            "eval03_families": 80,
            "eval02_families": 80,
        },
        "results": results,
        "paired_bootstrap_cis": paired_cis,
        "baselines": baselines,
    }
    write_json(ARTIFACTS_DIR / "results_03.json", out)

    print("\n=== 03B/03C PRIMARY: dual_L14f_L15q (UB-09 only, 4,096-d, 12,291p) ===")
    for arm_name in ("A1_reference", "UNKNOWN_balanced", "Query_swap_paired"):
        r = results[arm_name]["dual_L14f_L15q"]
        v3 = r["ff03_views"]
        f3 = r["ff03_family"]
        ps3 = f3["polarity_and_sufficiency"]
        f2 = r["ff02_regression_family"]
        v2 = r["ff02_regression_views"]
        print(
            f"  {arm_name:18s} | 03: act={v3['eval03_active_base']['accuracy']:.1%} actSwp={v3['eval03_active_swap_query']['accuracy']:.1%} "
            f"ent={v3['eval03_unseen_entrust']['accuracy']:.1%} entSwp={v3['eval03_unseen_entrust_swap_query']['accuracy']:.1%} "
            f"entRev={v3['eval03_unseen_entrust_rev_trap']['accuracy']:.1%} | swpUNK_R={r['combined_swap_unknown_recall']:.1%} "
            f"knownPol={ps3['known_truth_exact_acc']:.1%} | fam03={f3['fam_full']}/80 | "
            f"FF02: swap={v2['eval_active_swap_query']['accuracy']:.1%} fam02={f2['fam_full']}/80"
        )
    print("\n=== PAIRED FAMILY BOOTSTRAP CIs ===")
    for k, v in paired_cis.items():
        print(f"  {k:28s}: {v['a_pass']}/80 vs {v['b_pass']}/80 (diff={v['diff_prop']:+.3f}, CI95={v['ci95_diff']}, +only={v['a_only']}, -only={v['b_only']})")
    print("RESULTS_03_WRITTEN")


if __name__ == "__main__":
    main()
