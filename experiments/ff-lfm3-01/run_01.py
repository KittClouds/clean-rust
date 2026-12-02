"""FF-LFM3-01: Composed Interfaces (UB-09 + UB-12) versus Dual-Surface Readouts (L14 + L15)."""
import hashlib
import re
import time
from collections import Counter, defaultdict

import numpy as np

from common01 import (
    ARTIFACTS_DIR,
    CHECKPOINT_NAMES,
    LFM3Extractor,
    classification_metrics,
    ensure_01_dirs,
    eval_linear_probe,
    eval_mlp_probe,
    fit_linear_probe,
    fit_mlp_probe,
    unknown_precision_recall,
    write_json,
)
import worlds_00ab as w00
import worlds_01 as w01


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


def _build_all_splits():
    ds00 = w00.generate_00ab_dataset(n_train_families=180, n_eval_families=60)
    tr00 = [r for r in ds00 if r["split"] == "TRAIN"]
    ev00_raw = [r for r in ds00 if r["split"] == "EVAL"]
    ev00 = []
    for r in ev00_raw:
        if r["view"] == "negated_question":
            cq = w01.compile_question(r["question"])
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

    ds01 = w01.generate_01_dataset(n_train_families=180, n_eval_families=80)
    tr01 = [{**r, "operator_id": "IDENTITY"} for r in ds01 if r["split"] == "TRAIN"]
    ev01_raw = [r for r in ds01 if r["split"] == "EVAL"]
    ev01 = []
    for r in ev01_raw:
        if r["view"] == "fresh_unseen_grammar_neg":
            cq = w01.compile_question(r["question"])
            ev01.append(
                {
                    **r,
                    "view": "fresh_unseen_grammar_neg_ub07",
                    "question": cq["raw_canonical_preserving_style"],
                    "operator_id": cq["operator_id"],
                }
            )
        else:
            ev01.append({**r, "operator_id": "IDENTITY"})

    return tr00, ev00, tr01, ev01


def _score_arm(
    arm_spec: dict,
    fit_fn,
    eval_fn,
    tr_idx: list[int],
    y_tr: np.ndarray,
    eval_views: dict[str, list[int]],
    all_rows: list[dict],
    get_vec_fn,
):
    X_tr = get_vec_fn(arm_spec, tr_idx)
    model = fit_fn(X_tr, y_tr)

    view_metrics = {}
    preds_by_view = {}
    t_eval = 0.0
    for vname, idxs in eval_views.items():
        vrows = [all_rows[i] for i in idxs]
        vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
        X_ev = get_vec_fn(arm_spec, idxs)
        t0 = time.perf_counter()
        _, probs, _ = eval_fn(model, X_ev)
        t_eval += time.perf_counter() - t0
        # Apply UB-07 NOT operator per row when compiled from negated question.
        out_probs = np.array(probs, copy=True)
        for k, r in enumerate(vrows):
            if r.get("operator_id") == "NOT":
                out_probs[k] = w01.apply_operator(out_probs[k], "NOT")
        preds = out_probs.argmax(axis=1)
        preds_by_view[vname] = (vrows, vy, preds)
        m = classification_metrics(vy, preds, 3)
        m["unknown"] = unknown_precision_recall(vy, preds)
        view_metrics[vname] = m

    return model, view_metrics, preds_by_view, t_eval


def _family_metrics_01(preds_by_view: dict) -> dict:
    # Views in 01-EVAL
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
    core_ok = sum(
        all(by_fam[f]["fresh_base"]) and all(by_fam[f]["fresh_unseen_grammar"])
        for f in fams
    )
    rev_ok = sum(
        by_fam[f]["fresh_base"][0] == 1
        and all(by_fam[f]["fresh_swap_query"])
        and all(by_fam[f]["fresh_rev_trap"])
        and all(by_fam[f]["fresh_compound_rev_unseen"])
        for f in fams
    )
    full_ok = sum(
        all(ok for vlist in by_fam[f].values() for ok in vlist)
        for f in fams
    )
    return {
        "families": len(fams),
        "fam_base_plus_unseen_grammar_all6": int(core_ok),
        "fam_reversal_all4": int(rev_ok),
        "fam_full_all_views": int(full_ok),
        "overall_accuracy": float(np.mean(all_y == all_p)),
        "overall_unknown": unknown_precision_recall(all_y, all_p),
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
        "overall_unknown": unknown_precision_recall(all_y, all_p),
    }


def main():
    ensure_01_dirs()
    tr00, ev00, tr01, ev01 = _build_all_splits()
    all_rows = tr00 + ev00 + tr01 + ev01

    n_tr00 = len(tr00)
    n_ev00 = len(ev00)
    n_tr01 = len(tr01)

    tr00_idx = list(range(0, n_tr00))
    ev00_views = defaultdict(list)
    for i in range(n_tr00, n_tr00 + n_ev00):
        ev00_views[all_rows[i]["view"]].append(i)

    tr01_idx = list(range(n_tr00 + n_ev00, n_tr00 + n_ev00 + n_tr01))
    ev01_views = defaultdict(list)
    for i in range(n_tr00 + n_ev00 + n_tr01, len(all_rows)):
        ev01_views[all_rows[i]["view"]].append(i)

    # Build deduplicated prompt catalog across the 3 deterministic preprocessing variants:
    # - role_only: UB-12 without UB-09 filtering
    # - item_only: UB-09 filtering without UB-12 role anchoring
    # - composed:  UB-09 filtering + UB-12 role anchoring
    prep_texts = {"role_only": [], "item_only": [], "composed": []}
    entries_by_prep = {"role_only": [], "item_only": [], "composed": []}

    for r in all_rows:
        obs, q = r["observation_text"], r["question"]

        r_obs, r_q = w01.normalize_roles(obs, q, strip_non_holds=False)
        r_fmt = w00.make_prompt_formats(r_obs, r_q)
        prep_texts["role_only"].append(r_fmt["E_first_text"])
        entries_by_prep["role_only"].append((r_fmt["E_first_text"], {"q": r_fmt["E_first_q_span"]}))

        i_obs = w01.select_item_conditioned(obs, q)
        i_fmt = w00.make_prompt_formats(i_obs, q)
        prep_texts["item_only"].append(i_fmt["E_first_text"])
        entries_by_prep["item_only"].append((i_fmt["E_first_text"], {"q": i_fmt["E_first_q_span"]}))

        c_obs, c_q = w01.normalize_roles(obs, q, strip_non_holds=True)
        c_fmt = w00.make_prompt_formats(c_obs, c_q)
        prep_texts["composed"].append(c_fmt["E_first_text"])
        entries_by_prep["composed"].append((c_fmt["E_first_text"], {"q": c_fmt["E_first_q_span"]}))

    # Extract each preprocessing stream separately so extraction timing/cost per surface is exact!
    ext = LFM3Extractor(device="cuda")
    extracted = {}
    extract_costs = {}
    for pkey in ("role_only", "item_only", "composed"):
        unique_texts = []
        unique_spans = []
        t2u = {}
        row_uids = []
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
            "extract_seconds": res["extract_seconds"],
            "peak_cuda_bytes": res["peak_cuda_bytes"],
        }
        print(
            f"EXTRACTED_{pkey.upper()} unique={len(unique_texts)} med_tok={extract_costs[pkey]['median_tokens']:.0f} "
            f"sec={res['extract_seconds']:.2f}",
            flush=True,
        )

    def _get_surface(pkey: str, surface: str, ckpt_name: str, row_indices: list[int]) -> np.ndarray:
        res, uids = extracted[pkey]
        u = uids[row_indices]
        c_i = CHECKPOINT_NAMES.index(ckpt_name)
        if surface == "final":
            return res["final_token"][u, c_i, :]
        if surface == "qspan":
            return res["spans"]["q"][u, c_i, :]
        raise ValueError(surface)

    def _get_arm_vec(arm_spec: dict, row_indices: list[int]) -> np.ndarray:
        parts = [_get_surface(p, s, c, row_indices) for p, s, c in arm_spec["surfaces"]]
        return parts[0] if len(parts) == 1 else np.concatenate(parts, axis=1)

    arms = {
        "R0_role_L14_final": {
            "surfaces": [("role_only", "final", "L14_conv")],
            "forwards_per_query": 1,
            "preprocessing": "UB-12 only",
        },
        "A_item_L15_qspan": {
            "surfaces": [("item_only", "qspan", "L15_global")],
            "forwards_per_query": 1,
            "preprocessing": "UB-09 only",
        },
        "B_composed_L15_qspan": {
            "surfaces": [("composed", "qspan", "L15_global")],
            "forwards_per_query": 1,
            "preprocessing": "UB-09 + UB-12",
        },
        "B_composed_L14_final": {
            "surfaces": [("composed", "final", "L14_conv")],
            "forwards_per_query": 1,
            "preprocessing": "UB-09 + UB-12",
        },
        "B_composed_L15_final": {
            "surfaces": [("composed", "final", "L15_global")],
            "forwards_per_query": 1,
            "preprocessing": "UB-09 + UB-12",
        },
        "B_composed_final_norm_ctrl": {
            "surfaces": [("composed", "qspan", "final_norm")],
            "forwards_per_query": 1,
            "preprocessing": "UB-09 + UB-12",
        },
        "C_dual_inputs_L14r_L15i": {
            "surfaces": [("role_only", "final", "L14_conv"), ("item_only", "qspan", "L15_global")],
            "forwards_per_query": 2,
            "preprocessing": "UB-12 + UB-09 (2 forwards)",
        },
        "C_dual_depth_same_input": {
            "surfaces": [("composed", "final", "L14_conv"), ("composed", "qspan", "L15_global")],
            "forwards_per_query": 1,
            "preprocessing": "UB-09 + UB-12 (1 forward, 2 depths)",
        },
        "C_dual_final_norm_ctrl": {
            "surfaces": [("role_only", "final", "final_norm"), ("item_only", "qspan", "final_norm")],
            "forwards_per_query": 2,
            "preprocessing": "UB-12 + UB-09 (2 forwards, final_norm)",
        },
    }

    y_tr00 = np.asarray([all_rows[i]["label"] for i in tr00_idx], dtype=np.int64)
    y_tr01 = np.asarray([all_rows[i]["label"] for i in tr01_idx], dtype=np.int64)

    # Stage 1: Zero-shot transfer of FF-LFM3-00 heads (trained strictly on tr00) -> ev01 & ev00.
    stage1 = {}
    for arm_name, spec in arms.items():
        _, vm00, pbv00, _ = _score_arm(
            spec,
            lambda X, y: fit_linear_probe(X, y, c_reg=1.0),
            eval_linear_probe,
            tr00_idx,
            y_tr00,
            ev00_views,
            all_rows,
            _get_arm_vec,
        )
        m, vm01, pbv01, t_ev01 = _score_arm(
            spec,
            lambda X, y: fit_linear_probe(X, y, c_reg=1.0),
            eval_linear_probe,
            tr00_idx,
            y_tr00,
            ev01_views,
            all_rows,
            _get_arm_vec,
        )
        stage1[arm_name] = {
            "parameters": m["parameters"],
            "train_acc_00": m["train_acc"],
            "fit_seconds": m["fit_seconds"],
            "eval_seconds_01": t_ev01,
            "forwards_per_query": spec["forwards_per_query"],
            "preprocessing": spec["preprocessing"],
            "ff00_views": vm00,
            "ff00_family": _family_metrics_00(pbv00),
            "ff01_views": vm01,
            "ff01_family": _family_metrics_01(pbv01),
        }

    # Stage 2: Fresh FF-LFM3-01 teaching (trained strictly on tr01) -> ev01 + regression check on ev00.
    stage2_linear = {}
    for arm_name, spec in arms.items():
        m, vm01, pbv01, t_ev01 = _score_arm(
            spec,
            lambda X, y: fit_linear_probe(X, y, c_reg=1.0),
            eval_linear_probe,
            tr01_idx,
            y_tr01,
            ev01_views,
            all_rows,
            _get_arm_vec,
        )
        _, vm00, pbv00, _ = _score_arm(
            spec,
            lambda X, y: fit_linear_probe(X, y, c_reg=1.0),
            eval_linear_probe,
            tr01_idx,
            y_tr01,
            ev00_views,
            all_rows,
            _get_arm_vec,
        )
        stage2_linear[arm_name] = {
            "parameters": m["parameters"],
            "train_acc_01": m["train_acc"],
            "fit_seconds": m["fit_seconds"],
            "eval_seconds_01": t_ev01,
            "forwards_per_query": spec["forwards_per_query"],
            "preprocessing": spec["preprocessing"],
            "ff01_views": vm01,
            "ff01_family": _family_metrics_01(pbv01),
            "ff00_regression_views": vm00,
            "ff00_regression_family": _family_metrics_00(pbv00),
        }

    # Stage 2 compact 64-unit MLP comparison on key arms.
    mlp_arms = [
        "A_item_L15_qspan",
        "B_composed_L15_qspan",
        "B_composed_L14_final",
        "C_dual_inputs_L14r_L15i",
        "C_dual_depth_same_input",
    ]
    stage2_mlp = {}
    for arm_name in mlp_arms:
        spec = arms[arm_name]
        m, vm01, pbv01, t_ev01 = _score_arm(
            spec,
            lambda X, y: fit_mlp_probe(X, y, hidden=64, steps=800, seed=20261117),
            eval_mlp_probe,
            tr01_idx,
            y_tr01,
            ev01_views,
            all_rows,
            _get_arm_vec,
        )
        _, vm00, pbv00, _ = _score_arm(
            spec,
            lambda X, y: fit_mlp_probe(X, y, hidden=64, steps=800, seed=20261117),
            eval_mlp_probe,
            tr01_idx,
            y_tr01,
            ev00_views,
            all_rows,
            _get_arm_vec,
        )
        stage2_mlp[arm_name] = {
            "parameters": m["parameters"],
            "train_acc_01": m["train_acc"],
            "fit_seconds": m["fit_seconds"],
            "eval_seconds_01": t_ev01,
            "ff01_views": vm01,
            "ff01_family": _family_metrics_01(pbv01),
            "ff00_regression_views": vm00,
            "ff00_regression_family": _family_metrics_00(pbv00),
        }

    # Cheap baselines trained on tr01 -> evaluated on ev01 and ev00:
    # 1) Symbolic full grammar (ceiling) & TRAIN-only grammar (returns PARSE_FAILURE -> wrong)
    baselines = {"symbolic_full_grammar": {"ff01_views": {}, "ff00_views": {}}, "symbolic_train_only_grammar": {"ff01_views": {}, "ff00_views": {}}}
    for label_split, views_dict in [("ff01_views", ev01_views), ("ff00_views", ev00_views)]:
        pbv_full, pbv_tr = {}, {}
        for vname, idxs in views_dict.items():
            vrows = [all_rows[i] for i in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            p_full = np.asarray([w01.symbolic_parser_predict(r["observation_text"], r["question"], False) for r in vrows], dtype=np.int64)
            p_tr_raw = [w01.symbolic_parser_predict(r["observation_text"], r["question"], True) for r in vrows]
            for k, r in enumerate(vrows):
                if r.get("operator_id") == "NOT":
                    p_full[k] = 1 if p_full[k] == 0 else (0 if p_full[k] == 1 else 2)
                    if p_tr_raw[k] >= 0:
                        p_tr_raw[k] = 1 if p_tr_raw[k] == 0 else (0 if p_tr_raw[k] == 1 else 2)
            p_tr = np.asarray(p_tr_raw, dtype=np.int64)
            # Count PARSE_FAILURE (-1) explicitly and mark incorrect in accuracy.
            parse_fails = int(np.sum(p_tr < 0))
            p_tr_safe = np.where(p_tr < 0, (vy + 1) % 3, p_tr)
            baselines["symbolic_full_grammar"][label_split][vname] = classification_metrics(vy, p_full, 3)
            m_tr = classification_metrics(vy, p_tr_safe, 3)
            m_tr["parse_failures"] = parse_fails
            baselines["symbolic_train_only_grammar"][label_split][vname] = m_tr
            pbv_full[vname] = (vrows, vy, p_full)
            pbv_tr[vname] = (vrows, vy, p_tr_safe)
        if label_split == "ff01_views":
            baselines["symbolic_full_grammar"]["ff01_family"] = _family_metrics_01(pbv_full)
            baselines["symbolic_train_only_grammar"]["ff01_family"] = _family_metrics_01(pbv_tr)

    # 2) TF-IDF linear & TF-IDF MLP on BOTH raw text and UB-09+UB-12 preprocessed text!
    raw_texts = [f"Observation: {r['observation_text']}\nQuestion: {r['question']}" for r in all_rows]
    comp_texts = prep_texts["composed"]
    for t_name, t_corpus in [("tfidf_raw", raw_texts), ("tfidf_ub09_ub12", comp_texts)]:
        X_tr_t, idf = _hash_tfidf([t_corpus[i] for i in tr01_idx], dim=2048)
        for model_kind, f_fn, e_fn in [
            ("linear", lambda X, y: fit_linear_probe(X, y, c_reg=1.0), eval_linear_probe),
            ("mlp", lambda X, y: fit_mlp_probe(X, y, hidden=64, steps=800, seed=20261117), eval_mlp_probe),
        ]:
            bkey = f"{t_name}_{model_kind}"
            m = f_fn(X_tr_t, y_tr01)
            vm01, pbv01 = {}, {}
            for vname, idxs in ev01_views.items():
                vrows = [all_rows[i] for i in idxs]
                vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
                X_ev_t, _ = _hash_tfidf([t_corpus[i] for i in idxs], dim=2048, idf=idf)
                _, probs, _ = e_fn(m, X_ev_t)
                for k, r in enumerate(vrows):
                    if r.get("operator_id") == "NOT":
                        probs[k] = w01.apply_operator(probs[k], "NOT")
                preds = probs.argmax(axis=1)
                pbv01[vname] = (vrows, vy, preds)
                cm = classification_metrics(vy, preds, 3)
                cm["unknown"] = unknown_precision_recall(vy, preds)
                vm01[vname] = cm
            baselines[bkey] = {
                "parameters": m["parameters"],
                "train_acc_01": m["train_acc"],
                "ff01_views": vm01,
                "ff01_family": _family_metrics_01(pbv01),
            }

    out = {
        "counts": {
            "ff00_train": len(tr00_idx),
            "ff00_eval": len(ev00),
            "ff01_train_families": 180,
            "ff01_train_cases": len(tr01_idx),
            "ff01_eval_families": 80,
            "ff01_eval_view_counts": {k: len(v) for k, v in ev01_views.items()},
        },
        "extraction_costs": extract_costs,
        "stage1_zeroshot_from_00": stage1,
        "stage2_fresh_teaching_linear": stage2_linear,
        "stage2_fresh_teaching_mlp": stage2_mlp,
        "baselines": baselines,
    }
    write_json(ARTIFACTS_DIR / "results_01.json", out)

    print("\n=== STAGE 1: ZERO-SHOT FROM FF-LFM3-00 -> FRESH FF-LFM3-01 (80 families) ===")
    for name, res_a in stage1.items():
        v = res_a["ff01_views"]
        f = res_a["ff01_family"]
        print(
            f"  {name:28s} | base={v['fresh_base']['accuracy']:.1%} swap={v['fresh_swap_query']['accuracy']:.1%} "
            f"rev={v['fresh_rev_trap']['accuracy']:.1%} unseenG={v['fresh_unseen_grammar']['accuracy']:.1%} "
            f"compRev={v['fresh_compound_rev_unseen']['accuracy']:.1%} | UNK_P/R={f['overall_unknown']['precision']:.2f}/{f['overall_unknown']['recall']:.2f} "
            f"| fam_full={f['fam_full_all_views']}/80"
        )

    print("\n=== STAGE 2: FRESH FF-LFM3-01 TEACHING (LINEAR) ===")
    for name, res_a in stage2_linear.items():
        v = res_a["ff01_views"]
        f = res_a["ff01_family"]
        r00 = res_a["ff00_regression_family"]
        print(
            f"  {name:28s} | base={v['fresh_base']['accuracy']:.1%} swap={v['fresh_swap_query']['accuracy']:.1%} "
            f"rev={v['fresh_rev_trap']['accuracy']:.1%} unseenG={v['fresh_unseen_grammar']['accuracy']:.1%} "
            f"compRev={v['fresh_compound_rev_unseen']['accuracy']:.1%} | fam_full={f['fam_full_all_views']}/80 "
            f"| FF00_reg={r00['overall_accuracy']:.1%} (swap={r00['role_swap_paired_all3']}/60)"
        )

    print("\n=== STAGE 2: FRESH FF-LFM3-01 TEACHING (64-MLP) & BASELINES ===")
    for name, res_a in stage2_mlp.items():
        v = res_a["ff01_views"]
        f = res_a["ff01_family"]
        r00 = res_a["ff00_regression_family"]
        print(
            f"  MLP {name:24s} | unseenG={v['fresh_unseen_grammar']['accuracy']:.1%} "
            f"compRev={v['fresh_compound_rev_unseen']['accuracy']:.1%} | fam_full={f['fam_full_all_views']}/80 "
            f"| FF00_reg={r00['overall_accuracy']:.1%}"
        )
    for bname in ("symbolic_full_grammar", "symbolic_train_only_grammar", "tfidf_raw_linear", "tfidf_raw_mlp", "tfidf_ub09_ub12_linear", "tfidf_ub09_ub12_mlp"):
        b = baselines[bname]
        v = b["ff01_views"]
        f = b["ff01_family"]
        print(
            f"  BASE {bname:23s} | base={v['fresh_base']['accuracy']:.1%} unseenG={v['fresh_unseen_grammar']['accuracy']:.1%} "
            f"compRev={v['fresh_compound_rev_unseen']['accuracy']:.1%} | fam_full={f['fam_full_all_views']}/80"
        )
    print("RESULTS_01_WRITTEN")


if __name__ == "__main__":
    main()
