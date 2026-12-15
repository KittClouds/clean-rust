"""Diagnostic: error overlap and complementarity between role-anchored and item-conditioned 00A/00B probes.

Reproduces the exact deterministic prompt catalog and TRAIN-fitted LBFGS probes from exp_00a_00b.py
with no new model fitting or hyperparameter changes, verifies exact match against results_00ab.json,
and computes 2x2 paired contingency tables, error confusion breakdowns, and training-free fusion checks.
"""
from collections import Counter, defaultdict

import numpy as np

from common import ARTIFACTS_DIR, ensure_dirs, eval_linear_probe, fit_linear_probe, read_json, write_json
from extractor import CHECKPOINT_NAMES, LFM3Extractor
from worlds_00ab import (
    LABELS,
    apply_operator,
    compile_question,
    generate_00ab_dataset,
    make_prompt_formats,
    normalize_roles,
    select_item_conditioned,
)


def main():
    ensure_dirs()
    stored = read_json(ARTIFACTS_DIR / "results_00ab.json")

    dataset = generate_00ab_dataset(n_train_families=180, n_eval_families=60)
    train_rows = [r for r in dataset if r["split"] == "TRAIN"]
    eval_rows = [r for r in dataset if r["split"] == "EVAL"]

    ub07_neg_rows = []
    for r in eval_rows:
        if r["view"] == "negated_question":
            cq = compile_question(r["question"])
            ub07_neg_rows.append(
                {
                    **r,
                    "view": "negated_question_ub07",
                    "question": cq["canonical_question"],
                    "operator_id": cq["operator_id"],
                }
            )

    all_rows = train_rows + eval_rows + ub07_neg_rows

    # Reconstruct the exact prompt catalog order used in exp_00a_00b.py for bit-identical batching.
    entries = []
    row_entry_idx = {}
    for idx, r in enumerate(all_rows):
        obs, q = r["observation_text"], r["question"]
        fmts = make_prompt_formats(obs, q)
        sel_obs = select_item_conditioned(obs, q)
        sel_fmts = make_prompt_formats(sel_obs, q)
        norm_obs, norm_q = normalize_roles(obs, q)
        norm_fmts = make_prompt_formats(norm_obs, norm_q)
        row_entry_idx[idx] = {
            "Q_first": len(entries),
            "E_first": len(entries) + 1,
            "E_first_item_cond": len(entries) + 2,
            "E_first_role_anchored": len(entries) + 3,
        }
        entries.append((fmts["Q_first_text"], {"obs": fmts["Q_first_obs_span"]}))
        entries.append((fmts["E_first_text"], {"q": fmts["E_first_q_span"]}))
        entries.append((sel_fmts["E_first_text"], {"q": sel_fmts["E_first_q_span"]}))
        entries.append((norm_fmts["E_first_text"], {"q": norm_fmts["E_first_q_span"]}))

    # Deduplicate using the exact same order.
    unique_texts = []
    unique_spans = []
    text_to_uid = {}
    entry_uids = []
    for text, spans in entries:
        if text not in text_to_uid:
            text_to_uid[text] = len(unique_texts)
            unique_texts.append(text)
            unique_spans.append(dict(spans))
        else:
            uid = text_to_uid[text]
            for k, v in spans.items():
                unique_spans[uid].setdefault(k, v)
        entry_uids.append(text_to_uid[text])

    ext = LFM3Extractor(device="cuda")
    res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=8, max_tokens=1024)
    entry_uids = np.asarray(entry_uids, dtype=np.int64)

    def _get_matrix(row_indices: list[int], iface: str, ckpt_name: str) -> np.ndarray:
        ckpt_idx = CHECKPOINT_NAMES.index(ckpt_name)
        if iface == "E_first_qspan":
            uids = [entry_uids[row_entry_idx[i]["E_first"]] for i in row_indices]
            return res["spans"]["q"][uids, ckpt_idx, :]
        if iface == "E_first_item_cond_qspan":
            uids = [entry_uids[row_entry_idx[i]["E_first_item_cond"]] for i in row_indices]
            return res["spans"]["q"][uids, ckpt_idx, :]
        if iface == "E_first_role_anchored_final":
            uids = [entry_uids[row_entry_idx[i]["E_first_role_anchored"]] for i in row_indices]
            return res["final_token"][uids, ckpt_idx, :]
        if iface == "E_first_role_anchored_qspan":
            uids = [entry_uids[row_entry_idx[i]["E_first_role_anchored"]] for i in row_indices]
            return res["spans"]["q"][uids, ckpt_idx, :]
        raise ValueError(iface)

    n_train = len(train_rows)
    n_eval = len(eval_rows)
    n_ub07 = len(ub07_neg_rows)
    train_indices = list(range(0, n_train))
    y_train = np.asarray([r["label"] for r in train_rows], dtype=np.int64)

    views_order = [
        "base",
        "swap_query",
        "reversed_premise_trap",
        "paraphrase",
        "unseen_names",
        "distractors",
        "negated_question",
        "negated_question_ub07",
    ]
    eval_view_indices = defaultdict(list)
    for idx in range(n_train, n_train + n_eval):
        eval_view_indices[all_rows[idx]["view"]].append(idx)
    for idx in range(n_train + n_eval, n_train + n_eval + n_ub07):
        eval_view_indices["negated_question_ub07"].append(idx)

    # Target observers to compare.
    targets = [
        ("role_L14_final", "E_first_role_anchored_final", "L14_conv"),
        ("role_L07_qspan", "E_first_role_anchored_qspan", "L07_global"),
        ("role_L15_qspan", "E_first_role_anchored_qspan", "L15_global"),
        ("item_L15_qspan", "E_first_item_cond_qspan", "L15_global"),
        ("item_L14_qspan", "E_first_item_cond_qspan", "L14_conv"),
        ("raw_L15_qspan", "E_first_qspan", "L15_global"),
    ]

    preds_store = {}
    probs_store = {}
    logits_store = {}
    parity_checks = {}
    error_profiles = {}

    for tag, iface, ckpt_name in targets:
        X_tr = _get_matrix(train_indices, iface, ckpt_name)
        probe = fit_linear_probe(X_tr, y_train, c_reg=1.0)
        preds_store[tag] = {}
        probs_store[tag] = {}
        logits_store[tag] = {}
        error_profiles[tag] = {}
        max_delta = 0.0
        for vname in views_order:
            idxs = eval_view_indices[vname]
            vrows = [all_rows[i] for i in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            X_ev = _get_matrix(idxs, iface, ckpt_name)
            _, probs, logits = eval_linear_probe(probe, X_ev)
            if vname == "negated_question_ub07":
                probs = apply_operator(probs, "NOT")
                logits = apply_operator(logits, "NOT")
            preds = probs.argmax(axis=1)
            acc = float(np.mean(preds == vy))
            stored_acc = stored["probes"][iface][ckpt_name]["views"][vname]["accuracy"]
            max_delta = max(max_delta, abs(acc - stored_acc))

            preds_store[tag][vname] = (vrows, vy, preds)
            probs_store[tag][vname] = probs
            logits_store[tag][vname] = logits

            err_cats = Counter()
            err_fams = []
            for r, yt, yp in zip(vrows, vy, preds):
                if yt != yp:
                    err_cats[f"{LABELS[int(yt)]}->{LABELS[int(yp)]}"] += 1
                    err_fams.append(r["family_id"])
            error_profiles[tag][vname] = {
                "errors": int(np.sum(preds != vy)),
                "n": len(vy),
                "acc": acc,
                "confusion_errors": dict(err_cats),
                "error_families": sorted(set(err_fams)),
            }
        parity_checks[tag] = {"max_acc_delta_vs_results_00ab": max_delta}

    def _pair_comparison(tag_a: str, tag_b: str):
        comp = {}
        for vname in views_order:
            vrows, vy, pa = preds_store[tag_a][vname]
            _, _, pb = preds_store[tag_b][vname]
            ok_a = (pa == vy)
            ok_b = (pb == vy)
            both_ok = int(np.sum(ok_a & ok_b))
            a_only = int(np.sum(ok_a & (~ok_b)))
            b_only = int(np.sum((~ok_a) & ok_b))
            both_wrong = int(np.sum((~ok_a) & (~ok_b)))
            err_union = a_only + b_only + both_wrong
            jaccard = float(both_wrong / err_union) if err_union > 0 else None

            # Training-free equal-weight probability & logit average (no fitting!).
            avg_prob_preds = (0.5 * probs_store[tag_a][vname] + 0.5 * probs_store[tag_b][vname]).argmax(axis=1)
            avg_logit_preds = (0.5 * logits_store[tag_a][vname] + 0.5 * logits_store[tag_b][vname]).argmax(axis=1)

            comp[vname] = {
                "n": len(vy),
                "acc_a": float(np.mean(ok_a)),
                "acc_b": float(np.mean(ok_b)),
                "oracle_union_acc": float((both_ok + a_only + b_only) / len(vy)),
                "equal_prob_avg_acc": float(np.mean(avg_prob_preds == vy)),
                "equal_logit_avg_acc": float(np.mean(avg_logit_preds == vy)),
                "both_correct": both_ok,
                "a_only_correct": a_only,
                "b_only_correct": b_only,
                "both_wrong": both_wrong,
                "error_jaccard": jaccard,
                "disagreement_count": a_only + b_only,
                "a_only_families": [r["family_id"] for r, oa, ob in zip(vrows, ok_a, ok_b) if oa and not ob],
                "b_only_families": [r["family_id"] for r, oa, ob in zip(vrows, ok_a, ok_b) if ob and not oa],
                "both_wrong_families": [r["family_id"] for r, oa, ob in zip(vrows, ok_a, ok_b) if (not oa) and (not ob)],
            }
        # Overall across semantic shift views (excluding base and negated_question raw, including neg_ub07).
        shift_views = ["swap_query", "reversed_premise_trap", "paraphrase", "unseen_names", "distractors", "negated_question_ub07"]
        tot = sum(comp[v]["n"] for v in shift_views)
        tot_both = sum(comp[v]["both_correct"] for v in shift_views)
        tot_ao = sum(comp[v]["a_only_correct"] for v in shift_views)
        tot_bo = sum(comp[v]["b_only_correct"] for v in shift_views)
        tot_bw = sum(comp[v]["both_wrong"] for v in shift_views)
        tot_prob = sum(int(round(comp[v]["equal_prob_avg_acc"] * comp[v]["n"])) for v in shift_views)
        tot_logit = sum(int(round(comp[v]["equal_logit_avg_acc"] * comp[v]["n"])) for v in shift_views)
        comp["_aggregate_shifts"] = {
            "n": tot,
            "acc_a": (tot_both + tot_ao) / tot,
            "acc_b": (tot_both + tot_bo) / tot,
            "oracle_union_acc": (tot_both + tot_ao + tot_bo) / tot,
            "equal_prob_avg_acc": tot_prob / tot,
            "equal_logit_avg_acc": tot_logit / tot,
            "both_correct": tot_both,
            "a_only_correct": tot_ao,
            "b_only_correct": tot_bo,
            "both_wrong": tot_bw,
            "error_jaccard": tot_bw / (tot_ao + tot_bo + tot_bw) if (tot_ao + tot_bo + tot_bw) else None,
        }
        return comp

    pairs = {
        "role_L14_final__vs__item_L15_qspan": _pair_comparison("role_L14_final", "item_L15_qspan"),
        "role_L07_qspan__vs__item_L15_qspan": _pair_comparison("role_L07_qspan", "item_L15_qspan"),
        "role_L15_qspan__vs__item_L15_qspan": _pair_comparison("role_L15_qspan", "item_L15_qspan"),
        "role_L14_final__vs__role_L07_qspan": _pair_comparison("role_L14_final", "role_L07_qspan"),
    }

    out = {
        "parity_checks": parity_checks,
        "error_profiles": error_profiles,
        "pairwise_overlap": pairs,
    }
    write_json(ARTIFACTS_DIR / "error_overlap_00ab.json", out)

    print("PARITY:", parity_checks)
    for pname, comp in pairs.items():
        print(f"\n=== {pname} ===")
        for vname in [*views_order, "_aggregate_shifts"]:
            c = comp[vname]
            j_str = f"{c['error_jaccard']:.2f}" if c["error_jaccard"] is not None else "n/a"
            print(
                f"  {vname:22s} | A={c['acc_a']:.1%} B={c['acc_b']:.1%} "
                f"| both_ok={c['both_correct']:3d} A_only={c['a_only_correct']:3d} "
                f"B_only={c['b_only_correct']:3d} both_err={c['both_wrong']:3d} (J={j_str}) "
                f"| union={c['oracle_union_acc']:.1%} prob_avg={c['equal_prob_avg_acc']:.1%} logit_avg={c['equal_logit_avg_acc']:.1%}"
            )


if __name__ == "__main__":
    main()
