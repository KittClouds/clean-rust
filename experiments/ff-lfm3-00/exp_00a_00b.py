"""Experiments 00A & 00B: Causal feature surface, role binding, semantic reversals, and UB-14/27 probes."""
import hashlib
import re
import time
from collections import Counter, defaultdict

import numpy as np

from common import (
    ARTIFACTS_DIR,
    classification_metrics,
    ensure_dirs,
    eval_linear_probe,
    fit_linear_probe,
    write_json,
)
from extractor import CHECKPOINT_NAMES, LFM3Extractor
from worlds_00ab import (
    LABELS,
    _render_world,
    apply_operator,
    compile_question,
    generate_00ab_dataset,
    make_prompt_formats,
    normalize_roles,
    select_item_conditioned,
)


def _hash_tfidf_features(texts: list[str], dim: int = 2048, idf: np.ndarray | None = None):
    """Deterministic hashed word (1,2) + char_wb (3,5) TF-IDF features (zero external deps)."""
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
        tf = Counter(tokens)
        for tok, cnt in tf.items():
            h = int.from_bytes(hashlib.blake2b(tok.encode("utf-8"), digest_size=8).digest(), "big")
            col = h % dim
            sign = 1.0 if ((h >> 63) & 1) == 0 else -1.0
            counts[row_i, col] += sign * (1.0 + np.log(cnt))
    if idf is None:
        df = np.sum(counts != 0, axis=0)
        idf = np.log((1.0 + len(texts)) / (1.0 + df)) + 1.0
    mat = counts * idf
    norms = np.linalg.norm(mat, axis=1, keepdims=True)
    mat = np.divide(mat, np.maximum(norms, 1e-12))
    return mat, idf


def _lexical_heuristic_predict(rows: list[dict]) -> np.ndarray:
    """Simple bag-of-words/overlap heuristic: checks entity co-occurrence in holds + completeness."""
    preds = []
    for r in rows:
        cq = compile_question(r["question"])
        subj, item = cq["subject"], cq["item"]
        obs = r["observation_text"]
        # Naive bag-of-words check (ignores directional role order: checks if both entities appear in same sentence)
        sents = obs.split(". ")
        cooccur = any(("hold" in s or "possession" in s) and subj in s and item in s for s in sents)
        complete = any(
            (s.startswith("Location and possession records") or s.startswith("The complete location/holder"))
            and (item in s or subj in s)
            for s in sents
        )
        base_pred = 0 if cooccur else (1 if complete else 2)
        if cq["operator_id"] == "NOT":
            base_pred = 1 if base_pred == 0 else (0 if base_pred == 1 else 2)
        preds.append(base_pred)
    return np.asarray(preds, dtype=np.int64)


def _extract_catalog(ext: LFM3Extractor, entries: list[tuple[str, dict[str, tuple[int, int]]]], batch_size: int = 8):
    """Deduplicate identical (text, span_dict) prompts before LFM3 forward passes."""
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
                if k in unique_spans[uid]:
                    assert unique_spans[uid][k] == v
                else:
                    unique_spans[uid][k] = v
        entry_uids.append(text_to_uid[text])

    res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=batch_size, max_tokens=1024)
    return res, np.asarray(entry_uids, dtype=np.int64), len(unique_texts)


def main():
    ensure_dirs()
    dataset = generate_00ab_dataset(n_train_families=180, n_eval_families=60)
    train_rows = [r for r in dataset if r["split"] == "TRAIN"]
    eval_rows = [r for r in dataset if r["split"] == "EVAL"]

    # Audit zero family or raw text overlap between TRAIN and EVAL.
    assert not ({r["family_id"] for r in train_rows} & {r["family_id"] for r in eval_rows})
    train_pairs = {(r["observation_text"], r["question"]) for r in train_rows}
    eval_base_pairs = {(r["observation_text"], r["question"]) for r in eval_rows if r["view"] == "base"}
    assert not (train_pairs & eval_base_pairs), "Exact text overlap between TRAIN and EVAL base"

    # Build UB-14/27 direction-probe TRAIN and EVAL rows (disjoint families).
    dir_train_rows = []
    for r in train_rows:
        if r["base_state"] == 0:
            dir_train_rows.append({**r, "dir_label": 1})
            # Render the reversed premise version for the exact same TRAIN family.
            import random
            from common import stable_seed
            from worlds_00ab import NAMES_TRAIN
            rng = random.Random(stable_seed("ff_lfm3_00ab_entities", "TRAIN", r["family_idx"]))
            ents = rng.sample(NAMES_TRAIN, 6)
            seed = stable_seed("ff_lfm3_00ab_state", "TRAIN", r["family_idx"], 0)
            seed = (seed & ~1) | (r["family_idx"] % 2)
            rev = _render_world(ents, 0, seed, reversed_premise=True)
            dir_train_rows.append(
                {
                    **rev,
                    "split": "TRAIN",
                    "view": "train_reversed_premise",
                    "family_id": r["family_id"],
                    "family_idx": r["family_idx"],
                    "base_state": 0,
                    "case_id": f"{r['family_id']}:dir_rev",
                    "dir_label": 0,
                }
            )

    dir_eval_rows = []
    for r in eval_rows:
        if r["view"] == "base" and r["base_state"] == 0:
            dir_eval_rows.append({**r, "dir_label": 1})
        elif r["view"] == "reversed_premise_trap":
            dir_eval_rows.append({**r, "dir_label": 0})

    # Prepare all views including UB-07 canonicalized negated_question rows.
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

    # Extra train rows for direction probe (the 180 reversed ones) plus main dataset plus ub07_neg.
    all_rows = train_rows + eval_rows + ub07_neg_rows + [r for r in dir_train_rows if r["dir_label"] == 0]

    # Precompute all derived text prompts per row.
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

    t_load0 = time.perf_counter()
    ext = LFM3Extractor(device="cuda")
    load_sec = time.perf_counter() - t_load0

    res, entry_uids, n_unique = _extract_catalog(ext, entries, batch_size=8)
    print(
        f"EXTRACTED_00AB total_entries={len(entries)} unique_texts={n_unique} "
        f"extract_sec={res['extract_seconds']:.2f} peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    def _get_matrix(row_indices: list[int], iface: str, ckpt_idx: int) -> np.ndarray:
        if iface == "Q_first_final":
            uids = [entry_uids[row_entry_idx[i]["Q_first"]] for i in row_indices]
            return res["final_token"][uids, ckpt_idx, :]
        if iface == "Q_first_espan":
            uids = [entry_uids[row_entry_idx[i]["Q_first"]] for i in row_indices]
            return res["spans"]["obs"][uids, ckpt_idx, :]
        if iface == "E_first_final":
            uids = [entry_uids[row_entry_idx[i]["E_first"]] for i in row_indices]
            return res["final_token"][uids, ckpt_idx, :]
        if iface == "E_first_qspan":
            uids = [entry_uids[row_entry_idx[i]["E_first"]] for i in row_indices]
            return res["spans"]["q"][uids, ckpt_idx, :]
        if iface == "E_first_item_cond_final":
            uids = [entry_uids[row_entry_idx[i]["E_first_item_cond"]] for i in row_indices]
            return res["final_token"][uids, ckpt_idx, :]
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

    interfaces = [
        "Q_first_final",
        "Q_first_espan",
        "E_first_final",
        "E_first_qspan",
        "E_first_item_cond_final",
        "E_first_item_cond_qspan",
        "E_first_role_anchored_final",
        "E_first_role_anchored_qspan",
    ]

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

    # Baselines: TF-IDF linear classifier and lexical overlap heuristic.
    train_texts_raw = [f"Observation: {r['observation_text']}\nQuestion: {r['question']}" for r in train_rows]
    X_tfidf_tr, idf = _hash_tfidf_features(train_texts_raw, dim=2048)
    tfidf_probe = fit_linear_probe(X_tfidf_tr, y_train, c_reg=1.0)
    baseline_results = {"tfidf_linear": {"train_acc": tfidf_probe["train_acc"], "views": {}}, "lexical_heuristic": {"views": {}}}
    for vname in views_order:
        idxs = eval_view_indices[vname]
        vrows = [all_rows[i] for i in idxs]
        vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
        vtexts = [f"Observation: {r['observation_text']}\nQuestion: {r['question']}" for r in vrows]
        X_v, _ = _hash_tfidf_features(vtexts, dim=2048, idf=idf)
        _, vprobs, _ = eval_linear_probe(tfidf_probe, X_v)
        if vname == "negated_question_ub07":
            vprobs = apply_operator(vprobs, "NOT")
        vpreds = vprobs.argmax(axis=1)
        baseline_results["tfidf_linear"]["views"][vname] = classification_metrics(vy, vpreds, 3)

        if vname != "negated_question_ub07":
            h_preds = _lexical_heuristic_predict(vrows)
            baseline_results["lexical_heuristic"]["views"][vname] = classification_metrics(vy, h_preds, 3)

    # Train and evaluate linear probes across all interfaces x 7 checkpoints.
    probe_results = {}
    counterexamples = {}
    for iface in interfaces:
        probe_results[iface] = {}
        for ckpt_idx, ckpt_name in enumerate(CHECKPOINT_NAMES):
            X_tr = _get_matrix(train_indices, iface, ckpt_idx)
            probe = fit_linear_probe(X_tr, y_train, c_reg=1.0)
            view_metrics = {}
            preds_by_view = {}
            for vname in views_order:
                idxs = eval_view_indices[vname]
                vrows = [all_rows[i] for i in idxs]
                vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
                X_ev = _get_matrix(idxs, iface, ckpt_idx)
                _, probs, _ = eval_linear_probe(probe, X_ev)
                if vname == "negated_question_ub07":
                    probs = apply_operator(probs, "NOT")
                preds = probs.argmax(axis=1)
                preds_by_view[vname] = (vrows, vy, preds)
                view_metrics[vname] = classification_metrics(vy, preds, 3)

            # Compute family-grouped paired metrics.
            base_rows, base_y, base_p = preds_by_view["base"]
            fam_base = defaultdict(list)
            base_supp_ok = {}
            for r, yt, yp in zip(base_rows, base_y, base_p):
                fam_base[r["family_id"]].append(int(yt == yp))
                if r["base_state"] == 0:
                    base_supp_ok[r["family_id"]] = (yt == yp)
            base_fam_pass = sum(all(v) for v in fam_base.values())

            sq_ok = {r["family_id"]: (yt == yp) for r, yt, yp in zip(*preds_by_view["swap_query"])}
            rev_ok = {r["family_id"]: (yt == yp) for r, yt, yp in zip(*preds_by_view["reversed_premise_trap"])}
            role_swap_all3 = sum(
                base_supp_ok[f] and sq_ok[f] and rev_ok[f] for f in sorted(base_supp_ok)
            )
            swap_plus_rev = sum(sq_ok[f] and rev_ok[f] for f in sorted(sq_ok))

            probe_results[iface][ckpt_name] = {
                "parameters": probe["parameters"],
                "train_acc": probe["train_acc"],
                "fit_seconds": probe["fit_seconds"],
                "lbfgs_iters": probe["lbfgs_iters"],
                "base_family_all3_correct": int(base_fam_pass),
                "base_family_total": len(fam_base),
                "role_swap_paired_all3_correct": int(role_swap_all3),
                "role_swap_both_swaps_correct": int(swap_plus_rev),
                "role_swap_family_total": len(base_supp_ok),
                "views": view_metrics,
            }

            if ckpt_name == "final_norm" and iface in (
                "Q_first_final",
                "E_first_final",
                "E_first_qspan",
                "E_first_role_anchored_qspan",
            ):
                ce_list = []
                for vname in ("swap_query", "reversed_premise_trap", "paraphrase", "negated_question"):
                    vrows, vy, preds = preds_by_view[vname]
                    for r, yt, yp in zip(vrows, vy, preds):
                        if yt != yp:
                            ce_list.append(
                                {
                                    "view": vname,
                                    "case_id": r["case_id"],
                                    "true_label": LABELS[int(yt)],
                                    "pred_label": LABELS[int(yp)],
                                    "question": r["question"],
                                    "observation_text": r["observation_text"],
                                }
                            )
                            break
                counterexamples[f"{iface}@{ckpt_name}"] = ce_list

    # UB-14/27 Diagnostic Probes (fit on TRAIN-only, evaluated on EVAL).
    # 1) Relational Direction Probe: SUPPORTED (A holds B -> 1) vs TRAIN reversed_premise (B holds A -> 0).
    train_supp_indices = [i for i in train_indices if all_rows[i]["base_state"] == 0]
    train_rev_indices = list(range(n_train + n_eval + n_ub07, len(all_rows)))
    assert len(train_supp_indices) == len(train_rev_indices) == 180
    dir_tr_idx = train_supp_indices + train_rev_indices
    y_dir_tr = np.asarray([1] * 180 + [0] * 180, dtype=np.int64)

    eval_supp_idx = [i for i in eval_view_indices["base"] if all_rows[i]["base_state"] == 0]
    eval_rev_idx = eval_view_indices["reversed_premise_trap"]
    dir_ev_idx = eval_supp_idx + eval_rev_idx
    y_dir_ev = np.asarray([1] * len(eval_supp_idx) + [0] * len(eval_rev_idx), dtype=np.int64)

    y_comp_tr = np.asarray([all_rows[i]["completeness_bit"] for i in train_indices], dtype=np.int64)

    diagnostic_probes = {"direction_probe": {}, "completeness_probe": {}}
    for iface in ("E_first_final", "E_first_qspan", "E_first_role_anchored_final", "E_first_role_anchored_qspan"):
        diagnostic_probes["direction_probe"][iface] = {}
        diagnostic_probes["completeness_probe"][iface] = {}
        for ckpt_idx, ckpt_name in enumerate(CHECKPOINT_NAMES):
            # Direction probe
            X_d_tr = _get_matrix(dir_tr_idx, iface, ckpt_idx)
            p_dir = fit_linear_probe(X_d_tr, y_dir_tr, c_reg=1.0)
            X_d_ev = _get_matrix(dir_ev_idx, iface, ckpt_idx)
            d_preds, _, _ = eval_linear_probe(p_dir, X_d_ev)
            diagnostic_probes["direction_probe"][iface][ckpt_name] = {
                "train_acc": p_dir["train_acc"],
                "eval_direction_acc": float(np.mean(d_preds == y_dir_ev)),
                "eval_forward_recall": float(np.mean(d_preds[:60] == 1)),
                "eval_reversed_recall": float(np.mean(d_preds[60:] == 0)),
            }

            # Completeness probe
            X_c_tr = _get_matrix(train_indices, iface, ckpt_idx)
            p_comp = fit_linear_probe(X_c_tr, y_comp_tr, c_reg=1.0)
            comp_views = {}
            for vname in ("base", "paraphrase", "unseen_names", "distractors", "swap_query", "reversed_premise_trap"):
                idxs = eval_view_indices[vname]
                yv_comp = np.asarray([all_rows[i]["completeness_bit"] for i in idxs], dtype=np.int64)
                X_c_ev = _get_matrix(idxs, iface, ckpt_idx)
                c_preds, _, _ = eval_linear_probe(p_comp, X_c_ev)
                comp_views[vname] = float(np.mean(c_preds == yv_comp))
            diagnostic_probes["completeness_probe"][iface][ckpt_name] = {
                "train_acc": p_comp["train_acc"],
                "views": comp_views,
            }

    output = {
        "counts": {
            "train_families": 180,
            "train_cases": n_train,
            "eval_families": 60,
            "eval_view_counts": {k: len(v) for k, v in eval_view_indices.items()},
            "total_prompt_entries": len(entries),
            "unique_extracted_texts": n_unique,
        },
        "extraction_cost": {
            "load_seconds": load_sec,
            "extract_seconds": res["extract_seconds"],
            "peak_cuda_bytes": res["peak_cuda_bytes"],
            "min_tokens": int(min(res["lengths"])),
            "max_tokens": int(max(res["lengths"])),
        },
        "baselines": baseline_results,
        "probes": probe_results,
        "diagnostic_probes": diagnostic_probes,
        "counterexamples": counterexamples,
    }
    write_json(ARTIFACTS_DIR / "results_00ab.json", output)

    # Print concise summary for terminal inspection.
    print("=== 00A/00B SUMMARY (final_norm) ===")
    for iface in interfaces:
        m = probe_results[iface]["final_norm"]
        v = m["views"]
        print(
            f"{iface:28s} | base={v['base']['accuracy']:.1%} (fam={m['base_family_all3_correct']}/60) "
            f"| swapQ={v['swap_query']['accuracy']:.1%} revP={v['reversed_premise_trap']['accuracy']:.1%} "
            f"| para={v['paraphrase']['accuracy']:.1%} unseen={v['unseen_names']['accuracy']:.1%} "
            f"| dist={v['distractors']['accuracy']:.1%} neg={v['negated_question']['accuracy']:.1%} "
            f"| neg+UB07={v['negated_question_ub07']['accuracy']:.1%}"
        )
    print("RESULTS_00AB_WRITTEN")


if __name__ == "__main__":
    main()
