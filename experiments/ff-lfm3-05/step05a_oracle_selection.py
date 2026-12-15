"""Phase A: Oracle Evidence-Selection Diagnosis on FF-LFM3-03 Query_swap_paired Head (Zero Retraining)."""
from collections import defaultdict

import numpy as np

from common05 import (
    ARTIFACTS_DIR,
    CHECKPOINT_NAMES,
    FF03_DIR,
    LFM3Extractor,
    classification_metrics,
    ensure_05_dirs,
    eval_linear_probe,
    fit_linear_probe,
    read_json,
    unknown_precision_recall,
    write_json,
)
import worlds_00ab as w00
import worlds_03 as w03
import worlds_04 as w04
import worlds_05 as w05


def main():
    ensure_05_dirs()
    _, _, arm_swap = w03.build_03b_train_arms()
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    ev05a = w05.generate_05a_oracle_diag(n_families=60)

    # Expand each Phase A row across 5 isolation modes: full_ub09 + 4 diagnostic oracle reductions.
    modes = ("full_ub09", "minimal", "keep_one_nondecisive", "drop_obj_distractors", "drop_subj_distractors")
    eval_entries = []
    for r in ev05a:
        for mode in modes:
            if mode == "full_ub09":
                sel_obs = w05.select_item_conditioned_05(r["observation_text"], r["question"])
            else:
                sel_obs = w05.oracle_reduce_observation(r["observation_text"], r["question"], mode)
            fmt = w00.make_prompt_formats(sel_obs, r["question"])
            eval_entries.append((r, mode, fmt["E_first_text"], fmt["E_first_q_span"]))

    # Prepare texts for FF03 train + FF03 parity + FF05 Phase A.
    texts_spans = []
    tr_idx = list(range(len(arm_swap)))
    for r in arm_swap:
        sel = w03.select_item_conditioned(r["observation_text"], r["question"])
        fmt = w00.make_prompt_formats(sel, r["question"])
        texts_spans.append((fmt["E_first_text"], {"q": fmt["E_first_q_span"]}))

    ev03_start = len(texts_spans)
    for r in ev03:
        sel = w03.select_item_conditioned(r["observation_text"], r["question"])
        fmt = w00.make_prompt_formats(sel, r["question"])
        texts_spans.append((fmt["E_first_text"], {"q": fmt["E_first_q_span"]}))

    ev05_start = len(texts_spans)
    for _, _, txt, qsp in eval_entries:
        texts_spans.append((txt, {"q": qsp}))

    unique_texts, unique_spans, t2u, row_uids = [], [], {}, []
    for txt, sps in texts_spans:
        if txt not in t2u:
            t2u[txt] = len(unique_texts)
            unique_texts.append(txt)
            unique_spans.append(dict(sps))
        row_uids.append(t2u[txt])

    ext = LFM3Extractor(device="cuda")
    res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=8, max_tokens=1024)
    row_uids = np.asarray(row_uids, dtype=np.int64)
    print(
        f"EXTRACTED_05A unique={len(unique_texts)} total_rows={len(texts_spans)} "
        f"sec={res['extract_seconds']:.2f} peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    c_l14 = CHECKPOINT_NAMES.index("L14_conv")
    c_l15 = CHECKPOINT_NAMES.index("L15_global")

    def _vec(idxs):
        u = row_uids[idxs]
        return np.concatenate([res["final_token"][u, c_l14, :], res["spans"]["q"][u, c_l15, :]], axis=1)

    X_tr = _vec(tr_idx)
    y_tr = np.asarray([r["label"] for r in arm_swap], dtype=np.int64)
    model = fit_linear_probe(X_tr, y_tr, c_reg=1.0)

    # Parity check against FF03 Query_swap_paired.
    ref03 = read_json(FF03_DIR / "artifacts" / "results_03.json")
    ev03_by_v = defaultdict(list)
    for i, r in enumerate(ev03):
        ev03_by_v[r["view"]].append((ev03_start + i, r))
    max_delta = 0.0
    for vname, pairs in ev03_by_v.items():
        idxs = [p[0] for p in pairs]
        _, probs, _ = eval_linear_probe(model, _vec(idxs))
        p_adj = np.array(probs, copy=True)
        for k, (_, r) in enumerate(pairs):
            if r.get("operator_id") == "NOT":
                p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
        vy = np.asarray([p[1]["label"] for p in pairs], dtype=np.int64)
        acc = float(np.mean(p_adj.argmax(axis=1) == vy))
        max_delta = max(max_delta, abs(acc - ref03["results"]["Query_swap_paired"]["dual_L14f_L15q"]["ff03_views"][vname]["accuracy"]))

    # Score Phase A evaluations
    all_ev05_idxs = list(range(ev05_start, len(texts_spans)))
    preds_all, _, _ = eval_linear_probe(model, _vec(all_ev05_idxs))

    grouped = defaultdict(list)
    for idx_in_ev, (r, mode, _, _) in enumerate(eval_entries):
        grouped[(r["style"], r["k_size"], mode)].append((r, int(preds_all[idx_in_ev])))

    summary = {}
    paired_preservation = {}
    for style in ("active_02", "entrust"):
        for k_sz in (3, 5, 8):
            full_map = {
                (r["family_id"], r["base_state"]): (r["label"], p)
                for r, p in grouped[(style, k_sz, "full_ub09")]
            }
            for mode in modes:
                items = grouped[(style, k_sz, mode)]
                vy = np.asarray([r["label"] for r, _ in items], dtype=np.int64)
                vp = np.asarray([p for _, p in items], dtype=np.int64)
                cm = classification_metrics(vy, vp, 3)
                per_cls = {}
                for cid, cname in enumerate(w05.LABELS):
                    m = vy == cid
                    per_cls[cname] = float(np.mean(vp[m] == cid))
                unk_m = unknown_precision_recall(vy, vp)
                # Family consistency (all 3 classes right)
                by_fam = defaultdict(list)
                same_as_full, both_ok_vs_full, recovered_from_full_err = [], [], []
                for r, p in items:
                    by_fam[r["family_id"]].append(int(r["label"] == p))
                    if mode != "full_ub09":
                        ft, fp = full_map[(r["family_id"], r["base_state"])]
                        same_as_full.append(int(p == fp))
                        both_ok_vs_full.append(int(p == r["label"] and fp == ft))
                        if fp != ft:
                            recovered_from_full_err.append(int(p == r["label"]))
                fam_pass = int(sum(all(v) for v in by_fam.values()))
                key = f"{style}_k{k_sz}_{mode}"
                summary[key] = {
                    "accuracy": cm["accuracy"],
                    "per_class_acc": per_cls,
                    "unknown": unk_m,
                    "fam_pass": fam_pass,
                    "n_families": len(by_fam),
                }
                if mode != "full_ub09":
                    paired_preservation[key] = {
                        "n": len(same_as_full),
                        "recovered_when_full_wrong": float(np.mean(recovered_from_full_err)) if recovered_from_full_err else None,
                        "n_full_errors": len(recovered_from_full_err),
                        "exact_oracle_acc_when_full_right": float(sum(both_ok_vs_full) / max(1, len(same_as_full) - len(recovered_from_full_err))),
                    }

    write_json(
        ARTIFACTS_DIR / "results_05a.json",
        {
            "ff03_parity_max_acc_delta": max_delta,
            "summary": summary,
            "recovery_vs_full": paired_preservation,
        },
    )

    print(f"\n=== FF-LFM3-05 PHASE A: ORACLE SELECTION DIAGNOSIS (parity_delta={max_delta:.6f}) ===")
    for style in ("active_02", "entrust"):
        for k_sz in (3, 5, 8):
            print(f"\n[{style} K={k_sz}]")
            for mode in modes:
                s = summary[f"{style}_k{k_sz}_{mode}"]
                pc = s["per_class_acc"]
                rec = paired_preservation.get(f"{style}_k{k_sz}_{mode}", {}).get("recovered_when_full_wrong")
                rec_s = f"{rec:.1%}" if rec is not None else "-"
                print(
                    f"  {mode:22s} | acc={s['accuracy']:6.1%} | SUP={pc['SUPPORTED']:6.1%} "
                    f"CONT={pc['CONTRADICTED']:6.1%} UNK={pc['UNKNOWN']:6.1%} | fam={s['fam_pass']:2d}/60 | rec_err={rec_s}"
                )
    print("\nRESULTS_05A_WRITTEN")


if __name__ == "__main__":
    main()
