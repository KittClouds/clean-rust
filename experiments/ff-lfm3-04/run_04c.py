"""Phase C: Matched-budget Interference-Paired Teaching vs Query-Swap Reference on Frozen LFM3."""
from collections import defaultdict
import random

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
    stable_seed,
    unknown_precision_recall,
    write_json,
)
from run_03 import _family_summary as _family_summary_03, _hash_tfidf
from run_04ab import _eval_view, _paired_preservation, _paired_truth_change
import worlds_00ab as w00
import worlds_02 as w02
import worlds_03 as w03
import worlds_04 as w04


def build_04c_interference_arm() -> list[dict]:
    """Build matched 540-row TRAIN_INTERFERENCE_PAIRED (180/180/180, 270 active_02 / 270 passive_02)."""
    arm = []
    for fam_idx in range(180):
        fam_id = f"FF02_TRAIN:F{fam_idx:03d}"
        rng = random.Random(stable_seed("ff_lfm3_02_entities", "TRAIN", fam_idx))
        # First 6 names match FF02/FF03 family pick; extend to 20 from FRESH02_TRAIN_NAMES (36 names).
        base6 = rng.sample(w02.FRESH02_TRAIN_NAMES, 6)
        rem = [n for n in w02.FRESH02_TRAIN_NAMES if n not in base6]
        rng2 = random.Random(stable_seed("ff_lfm3_04c_ext", fam_idx))
        rng2.shuffle(rem)
        ents20 = base6 + rem[:14]
        subj, item = ents20[0], ents20[1]
        ds = ents20[2:10]
        us = ents20[10:20]

        bal_style = "active_02" if ((fam_idx // 2) % 2 == 0) else "passive_02"
        k1_mode = ("reversed", "subj", "obj")[fam_idx % 3]
        dstream = w04._distractor_sequence(subj, item, ds, k1_mode)

        def _push(tag, state_lbl, r, k_sz):
            arm.append(
                {
                    "split": "TRAIN_INTERFERENCE_PAIRED",
                    "view": f"train_{bal_style}",
                    "family_id": fam_id,
                    "family_idx": fam_idx,
                    "base_state": state_lbl,
                    "case_id": f"{fam_id}:int:{tag}",
                    "operator_id": "IDENTITY",
                    "k_size": k_sz,
                    **r,
                }
            )

        if fam_idx < 60:
            # Slice 1 (60 families = 180 rows): Preserved K=1..3 standard FF02/FF03 worlds.
            for state in range(3):
                seed = stable_seed("ff_lfm3_02_state", "TRAIN", fam_idx, state)
                if state == 0:
                    seed = (seed & ~1) | (fam_idx % 2)
                rev_in_train = (state in (1, 2)) and (fam_idx % 2 == 0)
                r = w03._render_train_case(base6, state, seed, bal_style, rev_premise=rev_in_train)
                _push(f"std{state}", state, r, -1)

        elif fam_idx < 120:
            # Slice 2 (60 families = 180 rows): Multi-K Query-Swap Counterfactual Pairs across K in {1, 3, 5, 8}.
            local_i = fam_idx - 60
            k_sz = (1, 3, 5, 8)[local_i % 4]
            if local_i < 30:
                # 30 answer-changing query-swap pairs on identical dense observation (SUP -> CONT or UNK), + fill class.
                comp_bit = local_i % 2
                s0 = stable_seed("ff04c_swp_chg", fam_idx, k_sz)
                # Ensure swapped query (item, subj) does NOT hold by omitting (item, subj) from dstream!
                safe_d = [p for p in dstream if p != (item, subj)][: max(0, k_sz - 1)]
                holds_sup = [(subj, item)] + safe_d
                r_sup = w04.render_04_world(subj, item, holds_sup, us, bool(comp_bit), bal_style, s0, swap_query=False)
                r_swp = w04.render_04_world(subj, item, holds_sup, us, bool(comp_bit), bal_style, s0, swap_query=True)
                assert r_sup["observation_text"] == r_swp["observation_text"] and r_sup["label"] == 0
                assert r_swp["label"] == (1 if comp_bit else 2)
                _push("swp_sup", 0, r_sup, len(holds_sup))
                _push("swp_opp", r_swp["label"], r_swp, len(holds_sup))
                fill_lbl = 2 if r_swp["label"] == 1 else 1
                holds_fill = dstream[: max(1, k_sz)]
                r_fill = w04.render_04_world(
                    subj, item, holds_fill, us, (fill_lbl == 1), bal_style,
                    stable_seed("ff04c_swp_fill", fam_idx, k_sz),
                )
                _push("swp_fill", fill_lbl, r_fill, len(holds_fill))
            else:
                # 30 answer-preserving query-swap pairs on identical dense CONT/UNK observation + 1 dense SUP.
                pres_lbl = 1 if (local_i % 2 == 0) else 2
                s_sup = stable_seed("ff04c_prs_sup", fam_idx, k_sz)
                holds_sup = [(subj, item)] + dstream[: max(0, k_sz - 1)]
                r_sup = w04.render_04_world(subj, item, holds_sup, us, ((local_i // 2) % 2 == 0), bal_style, s_sup)
                _push("prs_sup", 0, r_sup, len(holds_sup))

                safe_d = [p for p in dstream if p != (item, subj)][: max(1, min(k_sz, 7))]
                s_p = stable_seed("ff04c_prs_p", fam_idx, k_sz)
                r_p1 = w04.render_04_world(subj, item, safe_d, us, (pres_lbl == 1), bal_style, s_p, swap_query=False)
                r_p2 = w04.render_04_world(subj, item, safe_d, us, (pres_lbl == 1), bal_style, s_p, swap_query=True)
                assert r_p1["observation_text"] == r_p2["observation_text"] and r_p1["label"] == r_p2["label"] == pres_lbl
                _push("prs_1", pres_lbl, r_p1, len(safe_d))
                _push("prs_2", pres_lbl, r_p2, len(safe_d))

        else:
            # Slice 3 (60 families = 180 rows): Direct Mixed-Overlap Interference Counterfactuals (K in {3, 5, 8})
            # sharing identical distractor pools across SUP / CONT / UNK + inventory-padding exposure.
            local_i = fam_idx - 120
            k_sz = (3, 5, 8)[local_i % 3]
            extra_c = us[2:8] if (local_i % 4 == 3) else None
            # Paired exact-same distractors: add (subj, item) for SUP; omit (subj, item) for CONT (complete) and UNK (incomplete).
            base_d = dstream[: max(1, k_sz - 1)]
            sup_comp = (local_i % 2 == 0)
            s_c = stable_seed("ff04c_int", fam_idx, k_sz)
            r_sup = w04.render_04_world(subj, item, [(subj, item)] + base_d, us, sup_comp, bal_style, s_c, extra_complete=extra_c)
            r_cnt = w04.render_04_world(subj, item, dstream[:k_sz], us, True, bal_style, s_c + 1, extra_complete=extra_c)
            r_unk = w04.render_04_world(subj, item, dstream[:k_sz], us, False, bal_style, s_c + 2, extra_complete=extra_c)
            _push("int_sup", 0, r_sup, k_sz)
            _push("int_cnt", 1, r_cnt, k_sz)
            _push("int_unk", 2, r_unk, k_sz)

    assert len(arm) == 540
    assert [sum(r["label"] == c for r in arm) for c in range(3)] == [180, 180, 180]
    assert sum(r["view"] == "train_active_02" for r in arm) == 270
    assert sum(r["view"] == "train_passive_02" for r in arm) == 270
    return arm


def main():
    ensure_04_dirs()
    _, _, arm_swap = w03.build_03b_train_arms()
    arm_int = build_04c_interference_arm()

    ev04 = w04.generate_04_diag(n_families=60)
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = []
    for r in ev02_raw:
        if r["view"] == "eval_unseen_passive_neg":
            cq = w03.compile_question(r["question"])
            ev02.append({**r, "view": "eval_unseen_passive_neg_ub07", "question": cq["raw_canonical_preserving_style"], "operator_id": cq["operator_id"]})
        else:
            ev02.append({**r, "operator_id": "IDENTITY"})

    all_rows = arm_swap + arm_int + ev04 + ev03 + ev02
    n_swp, n_int, n_ev04, n_ev03 = len(arm_swap), len(arm_int), len(ev04), len(ev03)

    prompts, entries = [], []
    for i, r in enumerate(all_rows):
        if i < n_swp + n_int or i >= n_swp + n_int + n_ev04:
            sel_obs = w03.select_item_conditioned(r["observation_text"], r["question"])
            fmt = w00.make_prompt_formats(sel_obs, r["question"])
            text, spans = fmt["E_first_text"], {"q": fmt["E_first_q_span"]}
        else:
            text, spans = w04.select_input_surface(r)
        prompts.append(text)
        entries.append((text, spans))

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
        f"EXTRACTED_04C unique={len(unique_texts)} total_rows={len(all_rows)} "
        f"sec={res['extract_seconds']:.2f} max_tok={max(tok_lens_u)} peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    c_l14 = CHECKPOINT_NAMES.index("L14_conv")
    c_l15 = CHECKPOINT_NAMES.index("L15_global")

    def _dual_vec(idxs):
        u = row_uids[idxs]
        return np.concatenate([res["final_token"][u, c_l14, :], res["spans"]["q"][u, c_l15, :]], axis=1)

    train_arms = {
        "Query_swap_paired": list(range(0, n_swp)),
        "Interference_swap_paired": list(range(n_swp, n_swp + n_int)),
    }
    ev04_views, ev03_views, ev02_views = defaultdict(list), defaultdict(list), defaultdict(list)
    off = n_swp + n_int
    for i in range(off, off + n_ev04):
        ev04_views[all_rows[i]["view"]].append(i)
    for i in range(off + n_ev04, off + n_ev04 + n_ev03):
        ev03_views[all_rows[i]["view"]].append(i)
    for i in range(off + n_ev04 + n_ev03, len(all_rows)):
        ev02_views[all_rows[i]["view"]].append(i)

    ev03_groups = {
        "fam_active_swap_and_rev": ["eval03_active_base", "eval03_active_swap_query", "eval03_active_rev_trap"],
        "fam_unseen_entrust_all": [
            "eval03_unseen_entrust", "eval03_unseen_entrust_swap_query",
            "eval03_unseen_entrust_rev_trap", "eval03_unseen_entrust_neg_ub07",
        ],
    }
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": [
            "eval_active_rev_trap", "eval_active_swap_query",
            "eval_unseen_passive_rev_custody", "eval_unseen_passive_rev_ledger", "eval_unseen_passive_neg_ub07",
        ],
    }

    fams04 = sorted({r["family_id"] for r in ev04})
    arms_out, fam04_vecs, fam03_vecs, fam02_vecs = {}, {}, {}, {}

    for arm_name, tr_idx in train_arms.items():
        X_tr = _dual_vec(tr_idx)
        y_tr = np.asarray([all_rows[i]["label"] for i in tr_idx], dtype=np.int64)
        model = fit_linear_probe(X_tr, y_tr, c_reg=1.0)
        tr_preds, _, _ = eval_linear_probe(model, X_tr)

        # FF04 eval
        v04, pbv04 = {}, {}
        for vname, idxs in sorted(ev04_views.items()):
            vrows = [all_rows[idx] for idx in idxs]
            vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
            preds, _, _ = eval_linear_probe(model, _dual_vec(idxs))
            v_toks = [tok_lens_u[row_uids[idx]] for idx in idxs]
            v04[vname] = _eval_view(vy, preds, v_toks)
            pbv04[vname] = (vrows, vy, preds)

        preserving = {}
        for vname in (
            "ladder_active_k2", "ladder_active_k3", "ladder_active_k5", "ladder_active_k8",
            "ov_subj_only_k5", "ov_obj_only_k5", "ov_unrelated_ub09_k5", "filler_inv_k8",
        ):
            preserving[f"from_act_k1_to_{vname}"] = _paired_preservation(*pbv04["ladder_active_k1"], *pbv04[vname])
        for vname in ("ladder_entrust_k3", "ladder_entrust_k5", "ladder_entrust_k8"):
            preserving[f"from_ent_k1_to_{vname}"] = _paired_preservation(*pbv04["ladder_entrust_k1"], *pbv04[vname])

        changing = {
            "low_unk_to_sup": _paired_truth_change(*pbv04["mc_base_unk_low"], *pbv04["mc_unk_to_sup_low"]),
            "low_unk_to_cont": _paired_truth_change(*pbv04["mc_base_unk_low"], *pbv04["mc_unk_to_cont_low"]),
            "high_unk_to_sup": _paired_truth_change(*pbv04["mc_base_unk_high"], *pbv04["mc_unk_to_sup_high"]),
            "high_unk_to_cont": _paired_truth_change(*pbv04["mc_base_unk_high"], *pbv04["mc_unk_to_cont_high"]),
        }

        def _fvec(vlist):
            return [
                int(all(int(pbv04[v][1][i] == pbv04[v][2][i]) for v in vlist for i, r in enumerate(pbv04[v][0]) if r["family_id"] == f))
                for f in fams04
            ]

        fv04 = {
            "act_k1_to_k5": _fvec(["ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k5"]),
            "act_all_k1_to_k8": _fvec(["ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k5", "ladder_active_k8"]),
            "act_k5": _fvec(["ladder_active_k5"]),
            "act_k8": _fvec(["ladder_active_k8"]),
            "ent_all_k1_to_k8": _fvec(["ladder_entrust_k1", "ladder_entrust_k3", "ladder_entrust_k5", "ladder_entrust_k8"]),
            "ent_k5": _fvec(["ladder_entrust_k5"]),
            "ent_k8": _fvec(["ladder_entrust_k8"]),
        }
        fam04_vecs[arm_name] = fv04

        # FF03 & FF02 regression eval (with UB-07 NOT)
        def _eval_reg(views_map, groups_map):
            vm, pbv = {}, {}
            for vname, idxs in views_map.items():
                vrows = [all_rows[idx] for idx in idxs]
                vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
                _, probs, _ = eval_linear_probe(model, _dual_vec(idxs))
                p_adj = np.array(probs, copy=True)
                for k, r in enumerate(vrows):
                    if r.get("operator_id") == "NOT":
                        p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
                preds = p_adj.argmax(axis=1)
                pbv[vname] = (vrows, vy, preds)
                vm[vname] = classification_metrics(vy, preds, 3)
            fs, gv = _family_summary_03(pbv, groups_map)
            return vm, fs, gv

        v03, f03, g03 = _eval_reg(ev03_views, ev03_groups)
        v02, f02, g02 = _eval_reg(ev02_views, ev02_groups)
        fam03_vecs[arm_name] = g03["fam_full"]
        fam02_vecs[arm_name] = g02["fam_full"]

        arms_out[arm_name] = {
            "train_acc": float(np.mean(tr_preds == y_tr)),
            "train_counts": [int(np.sum(y_tr == c)) for c in range(3)],
            "parameters": int(model["parameters"]),
            "ff04_views": v04,
            "ff04_meaning_preserving": preserving,
            "ff04_meaning_changing": changing,
            "ff04_family_consistency": {k: int(sum(v)) for k, v in fv04.items()},
            "ff03_views": v03,
            "ff03_family": f03,
            "ff02_views": v02,
            "ff02_family": f02,
        }

    # TF-IDF control on Interference_swap_paired
    X_tf_tr, idf = _hash_tfidf([prompts[i] for i in train_arms["Interference_swap_paired"]], dim=2048)
    y_tf_tr = np.asarray([all_rows[i]["label"] for i in train_arms["Interference_swap_paired"]], dtype=np.int64)
    m_tf = fit_linear_probe(X_tf_tr, y_tf_tr, c_reg=1.0)
    tf_views = {}
    for vname in ("ladder_active_k1", "ladder_active_k3", "ladder_active_k5", "ladder_active_k8", "ladder_entrust_k5", "ladder_entrust_k8"):
        idxs = ev04_views[vname]
        vy = np.asarray([all_rows[idx]["label"] for idx in idxs], dtype=np.int64)
        X_ev_t, _ = _hash_tfidf([prompts[idx] for idx in idxs], dim=2048, idf=idf)
        preds, _, _ = eval_linear_probe(m_tf, X_ev_t)
        tf_views[vname] = classification_metrics(vy, preds, 3)

    cis = {
        f"ff04_{k}": paired_family_bootstrap(fam04_vecs["Interference_swap_paired"][k], fam04_vecs["Query_swap_paired"][k])
        for k in fam04_vecs["Interference_swap_paired"]
    }
    cis["ff03_regression"] = paired_family_bootstrap(fam03_vecs["Interference_swap_paired"], fam03_vecs["Query_swap_paired"])
    cis["ff02_regression"] = paired_family_bootstrap(fam02_vecs["Interference_swap_paired"], fam02_vecs["Query_swap_paired"])

    write_json(
        ARTIFACTS_DIR / "results_04c.json",
        {
            "counts": {
                "unique_extracted_texts": len(unique_texts),
                "total_rows": len(all_rows),
                "extract_seconds": res["extract_seconds"],
                "peak_cuda_bytes": res["peak_cuda_bytes"],
                "max_tokens": int(max(tok_lens_u)),
            },
            "arms": arms_out,
            "paired_bootstrap_cis": cis,
            "tfidf_interference_control": tf_views,
        },
    )

    print("\n=== PHASE C: Interference_swap_paired vs Query_swap_paired (540 rows, 12,291p) ===")
    for arm_name in ("Query_swap_paired", "Interference_swap_paired"):
        a = arms_out[arm_name]
        vs = a["ff04_views"]
        print(f"\n[{arm_name}] train_acc={a['train_acc']:.3f} fam04={a['ff04_family_consistency']} ff03={a['ff03_family']['fam_full']}/80 ff02={a['ff02_family']['fam_full']}/80")
        for vname in (
            "ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k5", "ladder_active_k8",
            "ladder_entrust_k1", "ladder_entrust_k3", "ladder_entrust_k5", "ladder_entrust_k8",
            "ov_subj_only_k5", "ov_obj_only_k5", "filler_inv_k8",
            "swap_query_active_k1", "swap_query_active_k3", "swap_query_entrust_k5",
        ):
            m = vs[vname]
            pc = m["per_class"]
            sup = f"{pc['SUPPORTED']['acc']:.1%}" if "SUPPORTED" in pc else "-"
            cnt = f"{pc['CONTRADICTED']['acc']:.1%}" if "CONTRADICTED" in pc else "-"
            unk = f"{pc['UNKNOWN']['acc']:.1%}" if "UNKNOWN" in pc else "-"
            print(f"  {vname:22s} | acc={m['accuracy']:6.1%} | SUP={sup:6s} CONT={cnt:6s} UNK={unk:6s}")
        print("  Meaning-changing:", {k: round(v["exact_pair_transition_rate"], 3) for k, v in a["ff04_meaning_changing"].items()})
    print("\n=== PAIRED CIs (Interference - Query_swap) ===")
    for k, c in cis.items():
        print(f"  {k:22s}: {c['a_pass']}/{c['n_families']} vs {c['b_pass']}/{c['n_families']} diff={c['diff_prop']:+.3f} CI95={c['ci95_diff']}")
    print("RESULTS_04C_WRITTEN")


if __name__ == "__main__":
    main()
