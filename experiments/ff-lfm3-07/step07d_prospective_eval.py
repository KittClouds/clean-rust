"""Phase D: Frozen Prospective Evaluation on EVAL_07_PROSPECTIVE and FF02/03/05/06 Regressions."""
from collections import defaultdict
import hashlib
import time

import numpy as np
import torch

from arbiter07 import CoordArbiter, eval_coord_arbiter
from common07 import (
    ARTIFACTS_DIR,
    FROZEN_06_CKPT,
    LFM3Extractor,
    classification_metrics,
    ensure_07_dirs,
    extract_07_features,
    paired_family_bootstrap,
    read_json,
    write_json,
)
from run_03 import _family_summary as _family_summary_03
import run_05bc as r05
from step06a_frozen_replication import eval_frozen_systemc, load_frozen_systemc
import worlds_02 as w02
import worlds_03 as w03
import worlds_05 as w05
import worlds_06 as w06
import worlds_07 as w07


def _load_ckpt_bundle(name: str) -> dict:
    path = ARTIFACTS_DIR / f"ckpt_{name}.pt"
    ck = torch.load(path, map_location="cpu", weights_only=False)
    model = CoordArbiter(hidden=len(ck["c_m"]), arch_mode=ck["arch_mode"], max_span_words=4)
    model.load_state_dict(ck["state_dict"])
    model.eval()
    return {
        "model": model,
        "c_m": ck["c_m"],
        "c_s": ck["c_s"],
        "q_m": ck["q_m"],
        "q_s": ck["q_s"],
        "arch_mode": ck["arch_mode"],
        "aux_span_weight": ck["aux_span_weight"],
        "parameters": int(ck["parameters"]),
        "fit_seconds": float(ck["fit_seconds"]),
    }


def _eval_ff05_baseline(bundle: dict, feat: dict, rows: list[dict], u_idxs: np.ndarray, anns: list[dict] | None) -> dict:
    from step07a_oracle_diagnosis import _eval_oracle_mode

    if anns is not None:
        t0 = time.perf_counter()
        # Use step07a baseline scorer when annotations are present, else eval_frozen_systemc
        res = _eval_oracle_mode(bundle, feat, rows, u_idxs, anns, "baseline")
        # Rebuild flat preds / probs per row in order using eval_frozen_systemc for pbv accuracy
        _, probs_raw, _, _ = eval_frozen_systemc(bundle, feat, u_idxs)
        p_adj = np.array(probs_raw, copy=True)
        for i, r in enumerate(rows):
            if r.get("operator_id") == "NOT":
                p_adj[i] = w03.apply_operator(p_adj[i], "NOT")
        preds = p_adj.argmax(axis=1)
        by_v = defaultdict(list)
        for i, r in enumerate(rows):
            by_v[r["view"]].append(i)
        pbv = {vn: ([rows[i] for i in idxs], np.asarray([rows[i]["label"] for i in idxs], dtype=np.int64), preds[np.asarray(idxs)]) for vn, idxs in by_v.items()}
        return {"eval_seconds": time.perf_counter() - t0, "probs": p_adj, "preds": preds, "views": res["views"], "pbv": pbv}

    t0 = time.perf_counter()
    _, probs_raw, _, _ = eval_frozen_systemc(bundle, feat, u_idxs)
    p_adj = np.array(probs_raw, copy=True)
    for i, r in enumerate(rows):
        if r.get("operator_id") == "NOT":
            p_adj[i] = w03.apply_operator(p_adj[i], "NOT")
    preds = p_adj.argmax(axis=1)
    by_v = defaultdict(list)
    for i, r in enumerate(rows):
        by_v[r["view"]].append(i)
    vm, pbv = {}, {}
    for vn, idxs in sorted(by_v.items()):
        vy = np.asarray([rows[i]["label"] for i in idxs], dtype=np.int64)
        vp = preds[np.asarray(idxs)]
        cm = classification_metrics(vy, vp, 3)
        cm["false_supported_rate"] = r05._false_supported_rate(vy, vp)
        vm[vn] = cm
        pbv[vn] = ([rows[i] for i in idxs], vy, vp)
    return {"eval_seconds": time.perf_counter() - t0, "probs": p_adj, "preds": preds, "views": vm, "pbv": pbv}


def _paired_pres(rows_a, y_a, p_a, rows_b, y_b, p_b):
    return r05._paired_preservation((rows_a, y_a, p_a), (rows_b, y_b, p_b)) if hasattr(r05, "_paired_preservation") else _paired_pres_local(rows_a, y_a, p_a, rows_b, y_b, p_b)


def _paired_pres_local(ra, ya, pa, rb, yb, pb):
    n = len(ya)
    assert len(yb) == n
    both_ok = (ya == pa) & (yb == pb)
    pres = pa == pb
    return {
        "n_pairs": n,
        "exact_both_rate": float(np.mean(both_ok)),
        "pred_preserved_rate": float(np.mean(pres)),
        "cond_preserve_given_base_ok": float(np.mean(pres[ya == pa])) if (ya == pa).any() else 0.0,
    }


def _paired_change_local(ra, ya, pa, rb, yb, pb):
    return {"n_pairs": len(ya), "exact_pair_transition_rate": float(np.mean((ya == pa) & (yb == pb)))}


def _fvec(pbv: dict, fams: list[str], vlist: list[str]) -> list[int]:
    return [
        int(all(int(pbv[v][1][i] == pbv[v][2][i]) for v in vlist for i, r in enumerate(pbv[v][0]) if r["family_id"] == f))
        for f in fams
    ]


def main():
    ensure_07_dirs()

    # Verify frozen prospective manifest integrity
    manifest = read_json(ARTIFACTS_DIR / "eval07_prospective_manifest.json")
    ev07 = w07.generate_07_prospective_eval(n_families=60)
    hasher = hashlib.sha256()
    for r in ev07:
        hasher.update(f"{r['family_id']}|{r['view']}|{r['label']}|{r['observation_text']}|{r['question']}\n".encode("utf-8"))
    assert hasher.hexdigest() == manifest["sha256"], "Prospective eval manifest mismatch!"

    # Load prior regression datasets
    ev06a = w06.generate_06a_prospective(n_families=60)
    ev06c = w06.generate_06c_role_stress(n_families=60)
    ev05 = w05.generate_05c_eval(n_families=60)
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = [
        (
            lambda cq: {**r, "view": "eval_unseen_passive_neg_ub07", "question": cq["raw_canonical_preserving_style"], "operator_id": cq["operator_id"]}
        )(w03.compile_question(r["question"]))
        if r["view"] == "eval_unseen_passive_neg"
        else {**r, "operator_id": "IDENTITY"}
        for r in ev02_raw
    ]

    datasets = [("ev07", ev07, True), ("ev06a", ev06a, False), ("ev06c", ev06c, False), ("ev05", ev05, False), ("ev03", ev03, False), ("ev02", ev02, False)]
    all_rows = []
    slices = {}
    for dname, drows, _ in datasets:
        st = len(all_rows)
        all_rows.extend(drows)
        slices[dname] = (st, len(all_rows), drows)

    built_items, anns_ev07 = [], []
    for i, r in enumerate(all_rows):
        sel = w07.select_item_conditioned_07(r["observation_text"], r["question"]) if r.get("filter_mode", "ub09") == "ub09" else r["observation_text"]
        b = w05.build_prompt_with_sentence_spans(sel, r["question"])
        built_items.append(b)
        if i < slices["ev07"][1]:
            anns_ev07.append(w07.annotate_gold_spans(b, r["question"], max_span_words=4))

    unique_items, t2u, row_uids = [], {}, []
    for b in built_items:
        txt = b["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(b)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    feat = extract_07_features(ext, unique_items, batch_size=16, max_span_words=4, include_ff05_embs=True, include_cand_word_embs=False)
    del ext
    torch.cuda.empty_cache()

    bundle_a = load_frozen_systemc(FROZEN_06_CKPT)
    ckpt_names = [
        "ArmB_ExactID_Refit",
        "ArmC1_OrderedVoice_Weak",
        "ArmC1_OrderedVoice_AuxSpan",
        "ArmC2_DirectRole_Weak",
        "ArmC2_DirectRole_AuxSpan",
        "ArmD1_OrderedVoice_Weak",
        "ArmD1_OrderedVoice_AuxSpan",
        "ArmD2_DirectRole_Weak",
        "ArmD2_DirectRole_AuxSpan",
    ]
    systems = [("ArmA_FF05_Ref", "ff05", bundle_a)] + [(nm, "coord07", _load_ckpt_bundle(nm)) for nm in ckpt_names]

    fams07 = sorted({r["family_id"] for r in ev07})
    fams06a = sorted({r["family_id"] for r in ev06a})
    fams06c = sorted({r["family_id"] for r in ev06c})
    fams05 = sorted({r["family_id"] for r in ev05})
    ev03_groups = {
        "fam_active_swap_and_rev": ["eval03_active_base", "eval03_active_swap_query", "eval03_active_rev_trap"],
        "fam_unseen_entrust_all": ["eval03_unseen_entrust", "eval03_unseen_entrust_swap_query", "eval03_unseen_entrust_rev_trap", "eval03_unseen_entrust_neg_ub07"],
    }
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": ["eval_active_rev_trap", "eval_active_swap_query", "eval_unseen_passive_rev_custody", "eval_unseen_passive_rev_ledger", "eval_unseen_passive_neg_ub07"],
    }

    sys_results = {}
    fam_vecs_store = {}
    for sname, kind, bdl in systems:
        res_by_ds = {}
        for dname, _, need_ann in datasets:
            st, en, drows = slices[dname]
            u_sub = row_uids_arr[st:en]
            anns = anns_ev07 if need_ann else None
            if kind == "ff05":
                res_by_ds[dname] = _eval_ff05_baseline(bdl, feat, drows, u_sub, anns)
            else:
                res_by_ds[dname] = eval_coord_arbiter(bdl, feat, drows, u_sub, annotations=anns, hard_eval=True)

        pb07 = res_by_ds["ev07"]["pbv"]
        fv07 = {
            "ev07_act_k1_to_k10": _fvec(pb07, fams07, ["eval07_active_k1", "eval07_active_k3", "eval07_active_k5", "eval07_active_k6", "eval07_active_k8", "eval07_active_k10"]),
            "ev07_trap_digit_all": _fvec(pb07, fams07, ["eval07_trap_digit_k1", "eval07_trap_digit_k6"]),
            "ev07_multiword_trap_all": _fvec(pb07, fams07, ["eval07_multiword_trap_k1", "eval07_multiword_trap_k5"]),
            "ev07_mods_all": _fvec(pb07, fams07, ["eval07_mod_prefix_k1", "eval07_mod_prefix_k5", "eval07_mod_suffix_k1", "eval07_mod_suffix_k5", "eval07_mod_both_k1", "eval07_mod_both_k5"]),
            "ev07_unseen_grammars_all": _fvec(pb07, fams07, ["eval07_unseen07_administers_k1", "eval07_unseen07_administers_k5", "eval07_unseen07_manages_k1", "eval07_unseen07_manages_k5", "eval07_unseen07_entrusted_seal_k1", "eval07_unseen07_entrusted_seal_k5", "eval07_unseen07_safeguarded_k1", "eval07_unseen07_safeguarded_k5", "eval07_unseen07_oversight_k1", "eval07_unseen07_oversight_k5"]),
            "ev07_qpre_all": _fvec(pb07, fams07, ["eval07_qpre_sealed_k1", "eval07_qpre_sealed_k5", "eval07_qpre_whether_k1", "eval07_qpre_whether_k5", "eval07_qpre_two_ents_k1", "eval07_qpre_two_ents_k5", "eval07_qpre_two_ents_neg_k1", "eval07_qpre_two_ents_neg_k5"]),
            "ev07_swaps_all": _fvec(pb07, fams07, ["eval07_swap_mod_both_k1", "eval07_swap_mod_both_k5", "eval07_swap_safeguarded_k1", "eval07_swap_safeguarded_k5"]),
        }

        pres = {}
        for vname in ("eval07_active_k3", "eval07_active_k5", "eval07_active_k6", "eval07_active_k8", "eval07_active_k10", "eval07_order_first_k6", "eval07_order_last_k6", "eval07_filler_inv_k8"):
            pres[vname] = _paired_pres_local(*pb07["eval07_active_k1"], *pb07[vname])
        chg = {
            "low_unk_to_sup": _paired_change_local(*pb07["eval07_mc_base_unk_low"], *pb07["eval07_mc_unk_to_sup_low"]),
            "low_unk_to_cont": _paired_change_local(*pb07["eval07_mc_base_unk_low"], *pb07["eval07_mc_unk_to_cont_low"]),
            "high_unk_to_sup": _paired_change_local(*pb07["eval07_mc_base_unk_high"], *pb07["eval07_mc_unk_to_sup_high"]),
            "high_unk_to_cont": _paired_change_local(*pb07["eval07_mc_base_unk_high"], *pb07["eval07_mc_unk_to_cont_high"]),
        }

        # Regressions
        pb06a, pb06c, pb05 = res_by_ds["ev06a"]["pbv"], res_by_ds["ev06c"]["pbv"], res_by_ds["ev05"]["pbv"]
        f03, g03 = _family_summary_03(res_by_ds["ev03"]["pbv"], ev03_groups)
        f02, g02 = _family_summary_03(res_by_ds["ev02"]["pbv"], ev02_groups)
        reg_fams = {
            "ff06a_act_k1_to_k10": _fvec(pb06a, fams06a, ["ladder06_active_k1", "ladder06_active_k3", "ladder06_active_k5", "ladder06_active_k6", "ladder06_active_k8", "ladder06_active_k10"]),
            "ff06a_guards_all": _fvec(pb06a, fams06a, ["unseen06_guards_k1", "unseen06_guards_k5", "unseen06_guards_k6", "unseen06_guards_k8"]),
            "ff06a_steward_all": _fvec(pb06a, fams06a, ["unseen06_steward_k1", "unseen06_steward_k5", "unseen06_steward_k6", "unseen06_steward_k8"]),
            "ff06a_lodged_all": _fvec(pb06a, fams06a, ["unseen06_lodged_k1", "unseen06_lodged_k5", "unseen06_lodged_k6", "unseen06_lodged_k8"]),
            "ff06c_all_stress": _fvec(pb06c, fams06c, sorted(pb06c.keys())),
            "ff05_act_all_k1_to_k8": _fvec(pb05, fams05, ["ladder_active_k1", "ladder_active_k2", "ladder_active_k3", "ladder_active_k4", "ladder_active_k5", "ladder_active_k8"]),
            "ff03_full": g03["fam_full"],
            "ff02_full": g02["fam_full"],
        }

        all_fv = {**fv07, **reg_fams}
        fam_vecs_store[sname] = all_fv
        sys_results[sname] = {
            "parameters": int(bdl["parameters"]),
            "fit_seconds": float(bdl.get("fit_seconds", 0.0)),
            "inference_seconds_total": float(sum(res_by_ds[d]["eval_seconds"] for d in res_by_ds)),
            "inference_seconds_ev07": float(res_by_ds["ev07"]["eval_seconds"]),
            "ev07_views": res_by_ds["ev07"]["views"],
            "ev07_fam": {k: int(sum(v)) for k, v in fv07.items()},
            "ev07_meaning_preserving": pres,
            "ev07_meaning_changing": chg,
            "regression_fam": {k: int(sum(v)) for k, v in reg_fams.items()},
            "ff03_family": f03,
            "ff02_family": f02,
        }

    paired_vs_arma = {
        sname: {k: paired_family_bootstrap(fam_vecs_store[sname][k], fam_vecs_store["ArmA_FF05_Ref"][k]) for k in fam_vecs_store[sname]}
        for sname in fam_vecs_store
        if sname != "ArmA_FF05_Ref"
    }
    paired_aux_vs_weak = {
        "D1_Aux_minus_Weak": {k: paired_family_bootstrap(fam_vecs_store["ArmD1_OrderedVoice_AuxSpan"][k], fam_vecs_store["ArmD1_OrderedVoice_Weak"][k]) for k in fam_vecs_store["ArmD1_OrderedVoice_Weak"]},
        "D2_Aux_minus_Weak": {k: paired_family_bootstrap(fam_vecs_store["ArmD2_DirectRole_AuxSpan"][k], fam_vecs_store["ArmD2_DirectRole_Weak"][k]) for k in fam_vecs_store["ArmD2_DirectRole_Weak"]},
    }

    write_json(
        ARTIFACTS_DIR / "results_07d_prospective.json",
        {
            "counts": {
                "unique_extracted_texts": len(unique_items),
                "total_rows": len(all_rows),
                "extract_seconds": feat["extract_seconds"],
                "peak_cuda_bytes": feat["peak_cuda_bytes"],
                "max_tokens": int(max(feat["tok_lens"])),
            },
            "systems": sys_results,
            "paired_bootstrap_arm_minus_armA": paired_vs_arma,
            "paired_bootstrap_aux_minus_weak": paired_aux_vs_weak,
        },
    )

    print("\n=== FF-LFM3-07 PHASE D: FROZEN PROSPECTIVE EVALUATION (60 FAMILIES) & REGRESSIONS ===")
    for sname in sys_results:
        s = sys_results[sname]
        f7 = s["ev07_fam"]
        rf = s["regression_fam"]
        print(
            f"  {sname:27s} p={s['parameters']:5d} | act1..10={f7['ev07_act_k1_to_k10']:2d}/60 trap={f7['ev07_trap_digit_all']:2d}/60 "
            f"mw={f7['ev07_multiword_trap_all']:2d}/60 mod={f7['ev07_mods_all']:2d}/60 gram={f7['ev07_unseen_grammars_all']:2d}/60 "
            f"qpre={f7['ev07_qpre_all']:2d}/60 | 06C={rf['ff06c_all_stress']:2d}/60 FF03={rf['ff03_full']:2d}/80 FF02={rf['ff02_full']:2d}/80"
        )
    print("RESULTS_07D_WRITTEN")


if __name__ == "__main__":
    main()
