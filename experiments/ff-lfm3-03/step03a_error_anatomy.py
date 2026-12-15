"""03A: Error anatomy of A1's 19 query-swapped UNKNOWN errors + paired family CI on 49/80 vs 43/80."""
from collections import Counter, defaultdict

import numpy as np

from common03 import (
    ARTIFACTS_DIR,
    CHECKPOINT_NAMES,
    FF02_DIR,
    LFM3Extractor,
    ensure_03_dirs,
    eval_linear_probe,
    fit_linear_probe,
    paired_family_bootstrap,
    read_json,
    write_json,
)
import worlds_00ab as w00
import worlds_02 as w02

LABELS = w00.LABELS


def main():
    ensure_03_dirs()
    stored02 = read_json(FF02_DIR / "artifacts" / "results_02.json")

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

    # Reconstruct exact same prompt order as run_02.py for bit-exact reproduction of A1.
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
    tr_bal_idx = list(range(n_act, n_act + n_bal))
    ev02_idx = list(range(n_act + n_bal, n_act + n_bal + n_ev02))

    entries = []
    for r in all_rows:
        i_obs = w02.select_item_conditioned(r["observation_text"], r["question"])
        i_fmt = w00.make_prompt_formats(i_obs, r["question"])
        entries.append((i_fmt["E_first_text"], {"q": i_fmt["E_first_q_span"]}))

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

    def _vec(surfaces, row_indices):
        u = row_uids[row_indices]
        parts = []
        for surf, ckpt in surfaces:
            c_i = CHECKPOINT_NAMES.index(ckpt)
            parts.append(res["final_token"][u, c_i, :] if surf == "final" else res["spans"]["q"][u, c_i, :])
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=1)

    y_tr = np.asarray([all_rows[i]["label"] for i in tr_bal_idx], dtype=np.int64)

    models = {
        "dual_L14f_L15q": [("final", "L14_conv"), ("qspan", "L15_global")],
        "single_L14f": [("final", "L14_conv")],
        "single_L15q": [("qspan", "L15_global")],
    }

    fam_full_vecs = {}
    parity = {}
    swap_query_anatomy = None
    rev_ledger_anatomy = None

    for mname, surfs in models.items():
        probe = fit_linear_probe(_vec(surfs, tr_bal_idx), y_tr, c_reg=1.0)
        X_ev = _vec(surfs, ev02_idx)
        _, probs, logits = eval_linear_probe(probe, X_ev)
        out_probs = np.array(probs, copy=True)
        for k, idx in enumerate(ev02_idx):
            if all_rows[idx].get("operator_id") == "NOT":
                out_probs[k] = w02.apply_operator(out_probs[k], "NOT")
        preds = out_probs.argmax(axis=1)

        by_fam = defaultdict(list)
        by_view = defaultdict(list)
        for k, idx in enumerate(ev02_idx):
            r = all_rows[idx]
            ok = int(int(preds[k]) == int(r["label"]))
            by_fam[r["family_id"]].append(ok)
            by_view[r["view"]].append((r, int(preds[k]), out_probs[k].tolist(), logits[k].tolist()))

        fams = sorted(by_fam)
        fam_full_vecs[mname] = [int(all(by_fam[f])) for f in fams]

        # Parity check vs stored FF02 results
        max_delta = 0.0
        for vname, lst in by_view.items():
            acc = float(np.mean([int(p == r["label"]) for r, p, _, _ in lst]))
            stored_acc = stored02["factorial_results"]["A1_ub09_balanced"][mname]["ff02_views"][vname]["accuracy"]
            max_delta = max(max_delta, abs(acc - stored_acc))
        parity[mname] = {
            "fam_full": int(sum(fam_full_vecs[mname])),
            "max_acc_delta_vs_results_02": max_delta,
        }

        if mname == "dual_L14f_L15q":
            # Detailed anatomy of eval_active_swap_query and eval_unseen_passive_rev_ledger
            def _anatomy(view_key):
                rows_v = by_view[view_key]
                err_rows = []
                ok_rows = []
                factor_counts = Counter()
                for r, p, pr, lg in rows_v:
                    sel_obs = w02.select_item_conditioned(r["observation_text"], r["question"])
                    n_holds_sents = sel_obs.count(" holds ") + sel_obs.count(" under the control of ") + sel_obs.count(" custody by ")
                    has_extra_holds = n_holds_sents > 1
                    truth_str = LABELS[int(r["label"])]
                    pred_str = LABELS[p]
                    is_ok = (p == int(r["label"]))
                    factor_counts[f"truth={truth_str}|extra_holds={has_extra_holds}|pred={pred_str}"] += 1
                    rec = {
                        "case_id": r["case_id"],
                        "true_label": truth_str,
                        "pred_label": pred_str,
                        "has_extra_holds_distractors": has_extra_holds,
                        "holds_fact_count_after_ub09": n_holds_sents,
                        "probs": [round(x, 4) for x in pr],
                        "selected_obs": sel_obs,
                        "question": r["question"],
                    }
                    if is_ok:
                        ok_rows.append(rec)
                    else:
                        err_rows.append(rec)
                return {
                    "total": len(rows_v),
                    "errors": len(err_rows),
                    "factor_breakdown": dict(sorted(factor_counts.items())),
                    "sample_errors": err_rows[:6],
                }

            swap_query_anatomy = _anatomy("eval_active_swap_query")
            rev_ledger_anatomy = _anatomy("eval_unseen_passive_rev_ledger")

    paired_dual_vs_l14 = paired_family_bootstrap(fam_full_vecs["dual_L14f_L15q"], fam_full_vecs["single_L14f"])
    paired_dual_vs_l15 = paired_family_bootstrap(fam_full_vecs["dual_L14f_L15q"], fam_full_vecs["single_L15q"])

    out = {
        "parity": parity,
        "paired_ci_dual_vs_single_L14f": paired_dual_vs_l14,
        "paired_ci_dual_vs_single_L15q": paired_dual_vs_l15,
        "swap_query_anatomy": swap_query_anatomy,
        "rev_ledger_anatomy": rev_ledger_anatomy,
    }
    write_json(ARTIFACTS_DIR / "error_anatomy_03a.json", out)

    print("PARITY:", parity)
    print("PAIRED CI dual vs L14f:", paired_dual_vs_l14)
    print("PAIRED CI dual vs L15q:", paired_dual_vs_l15)
    print("SWAP QUERY ANATOMY:", swap_query_anatomy["errors"], swap_query_anatomy["factor_breakdown"])
    print("REV LEDGER ANATOMY:", rev_ledger_anatomy["errors"], rev_ledger_anatomy["factor_breakdown"])
    print("ERROR_ANATOMY_03A_WRITTEN")


if __name__ == "__main__":
    main()
