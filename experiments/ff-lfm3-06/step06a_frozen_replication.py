"""Phase 06A: Prospective Single-Pass Frozen Replication of FF-LFM3-05 System C."""
from collections import Counter, defaultdict
import time

import numpy as np
import torch

from common06 import (
    ARTIFACTS_DIR,
    LFM3Extractor,
    classification_metrics,
    ensure_06_dirs,
    unknown_precision_recall,
    write_json,
)
from run_04ab import _eval_view, _paired_preservation, _paired_truth_change
import run_05bc as r05
import worlds_03 as w03
import worlds_05 as w05
import worlds_06 as w06


def load_frozen_systemc(ckpt_path=None) -> dict:
    path = ckpt_path or (ARTIFACTS_DIR / "frozen_ff05_systemc.pt")
    blob = torch.load(path, map_location="cpu", weights_only=False)
    model = r05._FactorizedArbiter(hidden=len(blob["c_m"]))
    model.load_state_dict(blob["state_dict"], strict=True)
    model.eval()
    return {
        "model": model,
        "c_m": blob["c_m"],
        "c_s": blob["c_s"],
        "q_m": blob["q_m"],
        "q_s": blob["q_s"],
        "e_m": blob["e_m"],
        "sym_bias_eval": float(blob["sym_bias_eval"]),
        "parameters": int(blob["parameters"]),
    }


def eval_frozen_systemc(bundle: dict, feat: dict, u_idxs: np.ndarray) -> tuple[np.ndarray, np.ndarray, dict, float]:
    t0 = time.perf_counter()
    model = bundle["model"]
    c_m, c_s, q_m, q_s = bundle["c_m"], bundle["c_s"], bundle["q_m"], bundle["q_s"]
    e_m_t = torch.as_tensor(bundle["e_m"], dtype=torch.float32)
    sb = bundle["sym_bias_eval"]
    n = len(u_idxs)
    p_sup = np.zeros(n, dtype=np.float64)
    p_closed = np.zeros(n, dtype=np.float64)
    cand_logits_list: list[np.ndarray] = []

    with torch.inference_mode():
        for i, u in enumerate(u_idxs):
            w1 = torch.as_tensor(feat["c_w1"][u], dtype=torch.float32)
            w2 = torch.as_tensor(feat["c_w2"][u], dtype=torch.float32)
            ch = (
                torch.as_tensor((feat["c_l15"][u] - c_m) / c_s, dtype=torch.float32)
                if len(w1)
                else torch.zeros((0, len(c_m)), dtype=torch.float32)
            )
            inv_e = torch.as_tensor(feat["inv_embs"][u], dtype=torch.float32)
            q_e = torch.as_tensor(feat["q_embs"][u], dtype=torch.float32)
            qh = torch.as_tensor((feat["q_l15"][u] - q_m) / q_s, dtype=torch.float32)
            cl, cmp_l, _ = model.forward_one(w1, w2, ch, inv_e, q_e, qh, e_m_t, sym_bias=sb)
            p_closed[i] = float(torch.sigmoid(cmp_l).item())
            if len(cl) > 0:
                arr = cl.numpy().astype(np.float64)
                cand_logits_list.append(arr)
                p_sup[i] = 1.0 / (1.0 + np.exp(-float(np.max(arr))))
            else:
                cand_logits_list.append(np.zeros((0,), dtype=np.float64))

    probs = np.stack([p_sup, (1.0 - p_sup) * p_closed, (1.0 - p_sup) * (1.0 - p_closed)], axis=1)
    return probs.argmax(axis=1), probs, {"p_sup": p_sup, "p_closed": p_closed, "cand_logits": cand_logits_list}, time.perf_counter() - t0


def _decisive_idx_06(cand_sents: list[str], q: str) -> int | None:
    cq = w06.compile_question_06(q)
    target = (cq["subject"], cq["item"])
    for idx, sent in enumerate(cand_sents):
        pair = w06.extract_ground_truth_holds_role(sent)
        if pair == target:
            return idx
    return None


def main():
    ensure_06_dirs()
    bundle = load_frozen_systemc()
    ev06a = w06.generate_06a_prospective(n_families=60)

    built_items, cand_sents_all = [], []
    for r in ev06a:
        mode = r.get("filter_mode", "ub09")
        sel = w06.select_item_conditioned_06(r["observation_text"], r["question"]) if mode == "ub09" else r["observation_text"]
        built = w05.build_prompt_with_sentence_spans(sel, r["question"])
        built_items.append(built)
        cand_sents_all.append(built["cand_sentences"])

    unique_items, t2u, row_uids = [], {}, []
    for it in built_items:
        txt = it["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(it)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    # Document BPE tokenization diversity across FRESH06_EVAL_NAMES
    name_bpe_lens = Counter(len(ext.tokenizer.encode(" " + nm, add_special_tokens=False)) for nm in w06.FRESH06_EVAL_NAMES)
    feat = r05._extract_single_forward(ext, unique_items, batch_size=16)
    del ext
    torch.cuda.empty_cache()
    print(
        f"EXTRACTED_06A unique={len(unique_items)} total_rows={len(ev06a)} "
        f"sec={feat['extract_seconds']:.2f} max_tok={max(feat['tok_lens'])} peak_vram_gb={feat['peak_cuda_bytes']/1024**3:.2f} "
        f"entity_bpe_lens={dict(sorted(name_bpe_lens.items()))}",
        flush=True,
    )

    ev_views = defaultdict(list)
    for i, r in enumerate(ev06a):
        ev_views[r["view"]].append(i)

    v06, pbv06 = {}, {}
    total_inf_sec = 0.0
    top1_hits, mrrs, edge_aurocs = [], [], []
    all_sup_y, all_sup_p, ns_y_closed, ns_p_closed = [], [], [], []
    k_infl = defaultdict(list)

    for vname, idxs in sorted(ev_views.items()):
        vrows = [ev06a[i] for i in idxs]
        vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
        preds, probs, aux, dt = eval_frozen_systemc(bundle, feat, row_uids_arr[idxs])
        total_inf_sec += dt
        v_toks = [feat["tok_lens"][row_uids_arr[i]] for i in idxs]
        m = _eval_view(vy, preds, v_toks)
        m["false_supported_rate"] = r05._false_supported_rate(vy, preds)
        v06[vname] = m
        pbv06[vname] = (vrows, vy, preds)

        all_sup_y.append((vy == 0).astype(np.int64))
        all_sup_p.append(aux["p_sup"])
        ns_m = (vy == 1) | (vy == 2)
        if ns_m.any():
            ns_y_closed.append((vy[ns_m] == 1).astype(np.int64))
            ns_p_closed.append(aux["p_closed"][ns_m])

        for loc_i, (r, yt, g_idx) in enumerate(zip(vrows, vy, idxs)):
            if yt in (1, 2) and vname.startswith("ladder06_active_k"):
                k_infl[int(r["k_size"])].append(float(aux["p_sup"][loc_i]))
            if yt == 0 and len(cand_sents_all[g_idx]) >= 2:
                gt_j = _decisive_idx_06(cand_sents_all[g_idx], r["question"])
                if gt_j is not None:
                    scores = aux["cand_logits"][loc_i]
                    top1_hits.append(int(int(np.argmax(scores)) == gt_j))
                    order = np.argsort(-scores)
                    rank = int(np.where(order == gt_j)[0][0]) + 1
                    mrrs.append(1.0 / rank)
                    pos_s = scores[gt_j]
                    neg_s = np.delete(scores, gt_j)
                    edge_aurocs.append(float((np.sum(pos_s > neg_s) + 0.5 * np.sum(pos_s == neg_s)) / len(neg_s)))

    preserving = {}
    for vname in (
        "ladder06_active_k3", "ladder06_active_k5", "ladder06_active_k6", "ladder06_active_k8", "ladder06_active_k10",
        "order06_anchor_first_k6", "order06_anchor_last_k6", "filler06_inv_k8", "ov06_unrelated_raw_k5",
    ):
        preserving[f"from_act_k1_to_{vname}"] = _paired_preservation(*pbv06["ladder06_active_k1"], *pbv06[vname])

    changing = {
        "low_unk_to_sup": _paired_truth_change(*pbv06["mc06_base_unk_low"], *pbv06["mc06_unk_to_sup_low"]),
        "low_unk_to_cont": _paired_truth_change(*pbv06["mc06_base_unk_low"], *pbv06["mc06_unk_to_cont_low"]),
        "high_unk_to_sup": _paired_truth_change(*pbv06["mc06_base_unk_high"], *pbv06["mc06_unk_to_sup_high"]),
        "high_unk_to_cont": _paired_truth_change(*pbv06["mc06_base_unk_high"], *pbv06["mc06_unk_to_cont_high"]),
    }

    fams = sorted({r["family_id"] for r in ev06a})

    def _fsum(vlist):
        return int(sum(all(int(pbv06[v][1][i] == pbv06[v][2][i]) for v in vlist for i, r in enumerate(pbv06[v][0]) if r["family_id"] == f) for f in fams))

    fam_consistency = {
        "n_families": len(fams),
        "act_k1_to_k8": _fsum(["ladder06_active_k1", "ladder06_active_k3", "ladder06_active_k5", "ladder06_active_k6", "ladder06_active_k8"]),
        "act_all_k1_to_k10": _fsum(["ladder06_active_k1", "ladder06_active_k3", "ladder06_active_k5", "ladder06_active_k6", "ladder06_active_k8", "ladder06_active_k10"]),
        "act_k6_unseen": _fsum(["ladder06_active_k6"]),
        "act_k10_unseen": _fsum(["ladder06_active_k10"]),
        "unseen06_guards_all": _fsum(["unseen06_guards_k1", "unseen06_guards_k5", "unseen06_guards_k6", "unseen06_guards_k8"]),
        "unseen06_steward_all": _fsum(["unseen06_steward_k1", "unseen06_steward_k5", "unseen06_steward_k6", "unseen06_steward_k8"]),
        "unseen06_lodged_all": _fsum(["unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_lodged_k6", "unseen06_lodged_k8"]),
        "unseen06_custody_all": _fsum(["unseen06_custody_k1", "unseen06_custody_k5"]),
        "unseen06_audit_all": _fsum(["unseen06_audit_k1", "unseen06_audit_k5"]),
        "swap06_all": _fsum(["swap06_active_k1", "swap06_active_k5", "swap06_active_k8", "swap06_active_k10", "swap06_steward_k1", "swap06_steward_k5", "swap06_lodged_k1", "swap06_lodged_k5"]),
    }

    # Symbolic baselines on 06A
    sym_full, sym_train02 = {}, {}
    for vname, idxs in sorted(ev_views.items()):
        vrows = [ev06a[i] for i in idxs]
        vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
        p_full = np.asarray([w06.symbolic_parser_predict_06(r["observation_text"], r["question"]) for r in vrows], dtype=np.int64)
        sym_full[vname] = classification_metrics(vy, p_full, 3)

        p_tr02 = []
        for r in vrows:
            try:
                p_tr02.append(w03.symbolic_parser_predict(r["observation_text"], r["question"], "train_only_02"))
            except ValueError:
                p_tr02.append(-1)
        p_tr02_arr = np.asarray(p_tr02, dtype=np.int64)
        fails = int(np.sum(p_tr02_arr < 0))
        m_t = classification_metrics(vy, np.where(p_tr02_arr < 0, (vy + 1) % 3, p_tr02_arr), 3)
        m_t["parse_failures"] = fails
        sym_train02[vname] = m_t

    all_sup_y_c, all_sup_p_c = np.concatenate(all_sup_y), np.concatenate(all_sup_p)
    ns_y_c, ns_p_c = np.concatenate(ns_y_closed), np.concatenate(ns_p_closed)
    mech = {
        "candidate_ranking_k>=2": {"n": len(top1_hits), "top1_acc": float(np.mean(top1_hits)), "mrr": float(np.mean(mrrs)), "mean_edge_auroc": float(np.mean(edge_aurocs))},
        "sup_auroc": r05._auroc(all_sup_y_c, all_sup_p_c),
        "abstention_auroc": r05._auroc(ns_y_c, ns_p_c),
        "abstention_acc_at_0.5": float(np.mean((ns_p_c >= 0.5).astype(np.int64) == ns_y_c)),
        "neg_p_sup_by_k": {
            str(k): {"mean_p_sup": float(np.mean(v)), "frac_gt_0.5": float(np.mean(np.asarray(v) >= 0.5))}
            for k, v in sorted(k_infl.items())
        },
    }

    write_json(
        ARTIFACTS_DIR / "results_06a.json",
        {
            "counts": {
                "eval06a_families": len(fams),
                "eval06a_rows": len(ev06a),
                "unique_extracted_texts": len(unique_items),
                "extract_seconds": feat["extract_seconds"],
                "inference_seconds": total_inf_sec,
                "peak_cuda_bytes": feat["peak_cuda_bytes"],
                "max_tokens": int(max(feat["tok_lens"])),
                "entity_bpe_token_lengths": {str(k): v for k, v in sorted(name_bpe_lens.items())},
            },
            "parameters": bundle["parameters"],
            "views": v06,
            "meaning_preserving": preserving,
            "meaning_changing": changing,
            "family_consistency": fam_consistency,
            "mechanistic": mech,
            "baselines": {"symbolic_full_grammar": sym_full, "symbolic_train_only_02": sym_train02},
        },
    )

    print("\n=== FF-LFM3-06 PHASE 06A: FROZEN PROSPECTIVE REPLICATION ===")
    print("fam06a:", fam_consistency)
    for vn in (
        "ladder06_active_k1", "ladder06_active_k3", "ladder06_active_k5", "ladder06_active_k6", "ladder06_active_k8", "ladder06_active_k10",
        "unseen06_guards_k1", "unseen06_guards_k5", "unseen06_guards_k6", "unseen06_guards_k8",
        "unseen06_steward_k1", "unseen06_steward_k5", "unseen06_steward_k6", "unseen06_steward_k8",
        "unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_lodged_k6", "unseen06_lodged_k8",
        "unseen06_custody_k1", "unseen06_custody_k5", "unseen06_audit_k1", "unseen06_audit_k5",
        "order06_anchor_first_k6", "order06_anchor_last_k6", "filler06_inv_k8", "ov06_unrelated_raw_k5",
        "swap06_active_k8", "swap06_active_k10", "swap06_steward_k5", "swap06_lodged_k5",
    ):
        m = v06[vn]
        pc = m["per_class"]
        sup = f"{pc['SUPPORTED']['acc']:.1%}" if "SUPPORTED" in pc else "-"
        cnt = f"{pc['CONTRADICTED']['acc']:.1%}" if "CONTRADICTED" in pc else "-"
        unk = f"{pc['UNKNOWN']['acc']:.1%}" if "UNKNOWN" in pc else "-"
        fs = f"{m['false_supported_rate']:.1%}" if m["false_supported_rate"] is not None else "-"
        print(f"  {vn:24s} | acc={m['accuracy']:6.1%} | SUP={sup:6s} CONT={cnt:6s} UNK={unk:6s} | falseSUP={fs}")
    print("Meaning-changing:", {k: round(v["exact_pair_transition_rate"], 3) for k, v in changing.items()})
    print("Mechanistic:", mech)
    print("RESULTS_06A_WRITTEN")


if __name__ == "__main__":
    main()
