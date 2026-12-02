"""Phase A & B (without retraining): Evidence-Set Interference on Frozen LFM3 FF03 Heads."""
from collections import defaultdict

import numpy as np

from common04 import (
    ARTIFACTS_DIR,
    CHECKPOINT_NAMES,
    FF03_DIR,
    LFM3Extractor,
    classification_metrics,
    ensure_04_dirs,
    eval_linear_probe,
    fit_linear_probe,
    paired_family_bootstrap,
    read_json,
    unknown_precision_recall,
    write_json,
)
from run_03 import _hash_tfidf  # read-only reuse of TF-IDF helper
import worlds_00ab as w00
import worlds_03 as w03
import worlds_04 as w04


def _per_class_acc(y_true: np.ndarray, y_pred: np.ndarray) -> dict:
    out = {}
    for cid, cname in enumerate(w04.LABELS):
        m = y_true == cid
        if m.any():
            out[cname] = {
                "n": int(np.sum(m)),
                "acc": float(np.mean(y_pred[m] == cid)),
                "pred_sup": int(np.sum(y_pred[m] == 0)),
                "pred_cont": int(np.sum(y_pred[m] == 1)),
                "pred_unk": int(np.sum(y_pred[m] == 2)),
            }
    return out


def _eval_view(y_true: np.ndarray, y_pred: np.ndarray, tok_lens: list[int]) -> dict:
    cm = classification_metrics(y_true, y_pred, 3)
    cm["mean_tokens"] = float(np.mean(tok_lens))
    cm["max_tokens"] = int(np.max(tok_lens))
    cm["per_class"] = _per_class_acc(y_true, y_pred)
    cm["unknown"] = unknown_precision_recall(y_true, y_pred)
    return cm


def _paired_preservation(
    base_rows: list[dict],
    base_y: np.ndarray,
    base_p: np.ndarray,
    tgt_rows: list[dict],
    tgt_y: np.ndarray,
    tgt_p: np.ndarray,
) -> dict:
    b_map = {(r["family_id"], r["base_state"]): (int(yt), int(yp)) for r, yt, yp in zip(base_rows, base_y, base_p)}
    same_pred, both_exact, base_ok_tgt_ok = [], [], []
    by_class = defaultdict(list)
    for r, yt, yp in zip(tgt_rows, tgt_y, tgt_p):
        key = (r["family_id"], r["base_state"])
        bt, bp = b_map[key]
        assert bt == int(yt), f"Label mismatch in meaning-preserving pair {key}: {bt} vs {yt}"
        sp = int(int(yp) == bp)
        be = int(int(yp) == bp == int(yt))
        same_pred.append(sp)
        both_exact.append(be)
        by_class[bt].append((sp, be))
        if bp == bt:
            base_ok_tgt_ok.append(int(int(yp) == int(yt)))
    return {
        "n_pairs": len(same_pred),
        "pred_preserved_rate": float(np.mean(same_pred)),
        "exact_both_rate": float(np.mean(both_exact)),
        "cond_preserve_given_base_ok": float(np.mean(base_ok_tgt_ok)) if base_ok_tgt_ok else None,
        "by_true_class": {
            w04.LABELS[c]: {
                "n": len(vals),
                "pred_preserved": float(np.mean([v[0] for v in vals])),
                "exact_both": float(np.mean([v[1] for v in vals])),
            }
            for c, vals in sorted(by_class.items())
        },
    }


def _paired_truth_change(
    base_rows: list[dict],
    base_y: np.ndarray,
    base_p: np.ndarray,
    tgt_rows: list[dict],
    tgt_y: np.ndarray,
    tgt_p: np.ndarray,
) -> dict:
    b_map = {r["family_id"]: (int(yt), int(yp)) for r, yt, yp in zip(base_rows, base_y, base_p)}
    exact_pair, cond_tgt_given_base_unk, tgt_acc, changed_at_all = [], [], [], []
    for r, yt, yp in zip(tgt_rows, tgt_y, tgt_p):
        bt, bp = b_map[r["family_id"]]
        assert bt == 2 and int(yt) in (0, 1)
        exact_pair.append(int(bp == 2 and int(yp) == int(yt)))
        tgt_acc.append(int(int(yp) == int(yt)))
        changed_at_all.append(int(int(yp) != bp))
        if bp == 2:
            cond_tgt_given_base_unk.append(int(int(yp) == int(yt)))
    return {
        "n_pairs": len(exact_pair),
        "exact_pair_transition_rate": float(np.mean(exact_pair)),
        "target_acc": float(np.mean(tgt_acc)),
        "base_unk_rate": float(len(cond_tgt_given_base_unk) / len(exact_pair)),
        "cond_target_acc_given_base_unk": float(np.mean(cond_tgt_given_base_unk)) if cond_tgt_given_base_unk else None,
        "any_label_change_rate": float(np.mean(changed_at_all)),
    }


def main():
    ensure_04_dirs()
    arm_a1, _, arm_swap = w03.build_03b_train_arms()
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    ev04 = w04.generate_04_diag(n_families=60)

    train_specs = {
        "A1_reference": arm_a1,
        "Query_swap_paired": arm_swap,
    }
    all_rows = arm_a1 + arm_swap + ev03 + ev04
    n_a1, n_swp, n_ev03 = len(arm_a1), len(arm_swap), len(ev03)

    entries = []
    prompts = []
    for i, r in enumerate(all_rows):
        if i < n_a1 + n_swp + n_ev03:
            sel_obs = w03.select_item_conditioned(r["observation_text"], r["question"])
            fmt = w00.make_prompt_formats(sel_obs, r["question"])
            text, spans = fmt["E_first_text"], {"q": fmt["E_first_q_span"]}
        else:
            text, spans = w04.select_input_surface(r)
        prompts.append(text)
        entries.append((text, spans))

    # Deduplicate (text, q_span) cleanly (E_first and Q_first have different texts, so text key is unique).
    unique_texts, unique_spans, t2u, row_uids = [], [], {}, []
    for text, spans in entries:
        if text not in t2u:
            t2u[text] = len(unique_texts)
            unique_texts.append(text)
            unique_spans.append(dict(spans))
        row_uids.append(t2u[text])

    ext = LFM3Extractor(device="cuda")
    tok_lens_u = [len(ext.tokenize_with_offsets(t)[0]) for t in unique_texts]
    res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=8, max_tokens=1024)
    row_uids = np.asarray(row_uids, dtype=np.int64)
    print(
        f"EXTRACTED_04AB unique={len(unique_texts)} total_rows={len(all_rows)} "
        f"sec={res['extract_seconds']:.2f} max_tok={max(tok_lens_u)} peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    c_l14 = CHECKPOINT_NAMES.index("L14_conv")
    c_l15 = CHECKPOINT_NAMES.index("L15_global")

    def _dual_vec(idxs):
        u = row_uids[idxs]
        return np.concatenate([res["final_token"][u, c_l14, :], res["spans"]["q"][u, c_l15, :]], axis=1)

    train_idxs = {
        "A1_reference": list(range(0, n_a1)),
        "Query_swap_paired": list(range(n_a1, n_a1 + n_swp)),
    }
    ev03_views = defaultdict(list)
    for i in range(n_a1 + n_swp, n_a1 + n_swp + n_ev03):
        ev03_views[all_rows[i]["view"]].append(i)
    ev04_views = defaultdict(list)
    for i in range(n_a1 + n_swp + n_ev03, len(all_rows)):
        ev04_views[all_rows[i]["view"]].append(i)

    # Verify exact FF03 parity against saved ff-lfm3-03/artifacts/results_03.json.
    ref03 = read_json(FF03_DIR / "artifacts" / "results_03.json")

    heads_out = {}
    fam_vecs_04 = {}
    for arm_name, tr_idx in train_idxs.items():
        X_tr = _dual_vec(tr_idx)
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        model = fit_linear_probe(X_tr, y_tr, c_reg=1.0)

        # Parity check on FF03
        max_delta = 0.0
        for vname, idxs in ev03_views.items():
            X_v = _dual_vec(idxs)
            _, probs, _ = eval_linear_probe(model, X_v)
            p_adj = np.array(probs, copy=True)
            for k, idx in enumerate(idxs):
                if all_rows[idx].get("operator_id") == "NOT":
                    p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
            vy = np.asarray([all_rows[idx]["label"] for idx in idxs], dtype=np.int64)
            acc = float(np.mean(p_adj.argmax(axis=1) == vy))
            ref_acc = ref03["results"][arm_name]["dual_L14f_L15q"]["ff03_views"][vname]["accuracy"]
            max_delta = max(max_delta, abs(acc - ref_acc))

        # Evaluate all FF04 views
        view_metrics = {}
        pbv = {}
        for vname, idxs in sorted(ev04_views.items()):
            vrows = [all_rows[idx] for idx in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            X_v = _dual_vec(idxs)
            preds, _, _ = eval_linear_probe(model, X_v)
            v_toks = [tok_lens_u[row_uids[idx]] for idx in idxs]
            view_metrics[vname] = _eval_view(vy, preds, v_toks)
            pbv[vname] = (vrows, vy, preds)

        # Paired meaning-preserving transitions (vs K=1 clean active or entrust)
        preserving = {}
        b_act = pbv["ladder_active_k1"]
        for vname in (
            "ladder_active_k2",
            "ladder_active_k3",
            "ladder_active_k5",
            "ladder_active_k8",
            "ov_subj_only_k5",
            "ov_obj_only_k5",
            "ov_unrelated_ub09_k5",
            "ov_unrelated_raw_k5",
            "filler_nonholds_k5",
            "filler_nonholds_k8",
            "filler_inv_k8",
            "order_anchor_first_k5",
            "order_anchor_last_k5",
            "qfirst_active_k1",
        ):
            preserving[f"from_act_k1_to_{vname}"] = _paired_preservation(*b_act, *pbv[vname])
        b_ent = pbv["ladder_entrust_k1"]
        for vname in ("ladder_entrust_k3", "ladder_entrust_k5", "ladder_entrust_k8"):
            preserving[f"from_ent_k1_to_{vname}"] = _paired_preservation(*b_ent, *pbv[vname])

        # Paired meaning-changing transitions (UNKNOWN -> SUP / CONT)
        changing = {
            "low_unk_to_sup": _paired_truth_change(*pbv["mc_base_unk_low"], *pbv["mc_unk_to_sup_low"]),
            "low_unk_to_cont": _paired_truth_change(*pbv["mc_base_unk_low"], *pbv["mc_unk_to_cont_low"]),
            "high_unk_to_sup": _paired_truth_change(*pbv["mc_base_unk_high"], *pbv["mc_unk_to_sup_high"]),
            "high_unk_to_cont": _paired_truth_change(*pbv["mc_base_unk_high"], *pbv["mc_unk_to_cont_high"]),
        }

        # Family-level consistency across clean active ladder, unseen entrust ladder, and core UB-09 E_first suite.
        fams = sorted({r["family_id"] for r in ev04})
        fam_ok_act_ladder = []
        fam_ok_ent_ladder = []
        fam_ok_k3 = []
        fam_ok_k8 = []
        fam_ok_swap_act = []
        for f in fams:
            act_all = all(
                int(pbv[v][1][i] == pbv[v][2][i])
                for v in ("ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k5", "ladder_active_k8")
                for i, r in enumerate(pbv[v][0])
                if r["family_id"] == f
            )
            ent_all = all(
                int(pbv[v][1][i] == pbv[v][2][i])
                for v in ("ladder_entrust_k1", "ladder_entrust_k3", "ladder_entrust_k5", "ladder_entrust_k8")
                for i, r in enumerate(pbv[v][0])
                if r["family_id"] == f
            )
            k3_all = all(
                int(pbv["ladder_active_k3"][1][i] == pbv["ladder_active_k3"][2][i])
                for i, r in enumerate(pbv["ladder_active_k3"][0])
                if r["family_id"] == f
            )
            k8_all = all(
                int(pbv["ladder_active_k8"][1][i] == pbv["ladder_active_k8"][2][i])
                for i, r in enumerate(pbv["ladder_active_k8"][0])
                if r["family_id"] == f
            )
            swp_all = all(
                int(pbv[v][1][i] == pbv[v][2][i])
                for v in ("swap_query_active_k1", "swap_query_active_k3", "swap_query_active_k5", "swap_query_active_k8")
                for i, r in enumerate(pbv[v][0])
                if r["family_id"] == f
            )
            fam_ok_act_ladder.append(int(act_all))
            fam_ok_ent_ladder.append(int(ent_all))
            fam_ok_k3.append(int(k3_all))
            fam_ok_k8.append(int(k8_all))
            fam_ok_swap_act.append(int(swp_all))

        fam_vecs_04[arm_name] = {
            "act_ladder": fam_ok_act_ladder,
            "ent_ladder": fam_ok_ent_ladder,
            "k3": fam_ok_k3,
            "k8": fam_ok_k8,
            "swap_act": fam_ok_swap_act,
        }
        heads_out[arm_name] = {
            "ff03_parity_max_acc_delta": max_delta,
            "views": view_metrics,
            "meaning_preserving": preserving,
            "meaning_changing": changing,
            "family_consistency": {
                "n_families": len(fams),
                "active_ladder_all_k": int(sum(fam_ok_act_ladder)),
                "entrust_ladder_all_k": int(sum(fam_ok_ent_ladder)),
                "active_k3_all3": int(sum(fam_ok_k3)),
                "active_k8_all3": int(sum(fam_ok_k8)),
                "swap_active_all_k": int(sum(fam_ok_swap_act)),
            },
        }

    # Symbolic & TF-IDF baselines on FF04
    baselines = {}
    for sym_name, allowed in [("symbolic_full_grammar", "all"), ("symbolic_train_only_02", "train_only_02")]:
        bviews = {}
        for vname, idxs in sorted(ev04_views.items()):
            vrows = [all_rows[idx] for idx in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            preds = np.asarray([w03.symbolic_parser_predict(r["observation_text"], r["question"], allowed) for r in vrows], dtype=np.int64)
            fails = int(np.sum(preds < 0))
            preds_safe = np.where(preds < 0, (vy + 1) % 3, preds)
            m = classification_metrics(vy, preds_safe, 3)
            m["parse_failures"] = fails
            bviews[vname] = m
        baselines[sym_name] = {"views": bviews}

    for arm_name, tr_idx in train_idxs.items():
        X_tr_t, idf = _hash_tfidf([prompts[i] for i in tr_idx], dim=2048)
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        m_tf = fit_linear_probe(X_tr_t, y_tr, c_reg=1.0)
        bviews = {}
        for vname, idxs in sorted(ev04_views.items()):
            vrows = [all_rows[idx] for idx in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            X_v_t, _ = _hash_tfidf([prompts[i] for i in idxs], dim=2048, idf=idf)
            preds, _, _ = eval_linear_probe(m_tf, X_v_t)
            bviews[vname] = classification_metrics(vy, preds, 3)
        baselines[f"tfidf_{arm_name}"] = {"views": bviews}

    paired_cis = {
        key: paired_family_bootstrap(fam_vecs_04["Query_swap_paired"][key], fam_vecs_04["A1_reference"][key])
        for key in ("act_ladder", "ent_ladder", "k3", "k8", "swap_act")
    }

    out = {
        "counts": {
            "eval04_families": 60,
            "eval04_rows": len(ev04),
            "unique_extracted_texts": len(unique_texts),
            "extract_seconds": res["extract_seconds"],
            "peak_cuda_bytes": res["peak_cuda_bytes"],
            "max_tokens": int(max(tok_lens_u)),
        },
        "heads": heads_out,
        "paired_bootstrap_swap_vs_A1": paired_cis,
        "baselines": baselines,
    }
    write_json(ARTIFACTS_DIR / "results_04ab.json", out)

    print("\n=== FF-LFM3-04 PHASE A/B LADDER (Query_swap_paired vs A1_reference) ===")
    for arm_name in ("A1_reference", "Query_swap_paired"):
        h = heads_out[arm_name]
        vs = h["views"]
        print(f"\n[{arm_name}] parity_delta={h['ff03_parity_max_acc_delta']:.6f} fam={h['family_consistency']}")
        for vname in (
            "ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k5", "ladder_active_k8",
            "ladder_entrust_k1", "ladder_entrust_k3", "ladder_entrust_k5", "ladder_entrust_k8",
            "ov_subj_only_k5", "ov_obj_only_k5", "ov_unrelated_ub09_k5", "ov_unrelated_raw_k5",
            "filler_nonholds_k5", "filler_nonholds_k8", "filler_inv_k8",
            "order_anchor_first_k5", "order_anchor_last_k5",
            "swap_query_active_k1", "swap_query_active_k3", "swap_query_active_k5", "swap_query_active_k8",
            "swap_query_entrust_k1", "swap_query_entrust_k5",
            "qfirst_active_k1", "qfirst_active_k5",
        ):
            m = vs[vname]
            pc = m["per_class"]
            sup = f"{pc['SUPPORTED']['acc']:.1%}" if "SUPPORTED" in pc else "-"
            cnt = f"{pc['CONTRADICTED']['acc']:.1%}" if "CONTRADICTED" in pc else "-"
            unk = f"{pc['UNKNOWN']['acc']:.1%}" if "UNKNOWN" in pc else "-"
            print(f"  {vname:24s} | tok={m['mean_tokens']:5.1f} | acc={m['accuracy']:6.1%} | SUP={sup:6s} CONT={cnt:6s} UNK={unk:6s}")
        print("  Meaning-changing:", {k: (round(v["exact_pair_transition_rate"], 3), round(v["target_acc"], 3)) for k, v in h["meaning_changing"].items()})
    print("\nRESULTS_04AB_WRITTEN")


if __name__ == "__main__":
    main()
