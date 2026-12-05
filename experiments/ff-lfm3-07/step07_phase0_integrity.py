"""Phase 0: Baseline integrity, FF02 26/80 vs 22/80 reconciliation, and FF07 eval freeze."""
from collections import defaultdict
import hashlib
import json

import numpy as np
import torch

from common07 import (
    ARTIFACTS_DIR,
    FF05_DIR,
    FROZEN_06_CKPT,
    LFM3Extractor,
    ensure_07_dirs,
    read_json,
    write_json,
)
from run_03 import _family_summary as _family_summary_03
import run_05bc as r05
from step06a_frozen_replication import eval_frozen_systemc, load_frozen_systemc
import worlds_02 as w02
import worlds_03 as w03
import worlds_05 as w05
import worlds_07 as w07


def _eval_ff02_with_bundle(bundle: dict, feat: dict, ev02: list[dict], u_ev02: np.ndarray) -> tuple[dict, dict, dict, dict]:
    by_v = defaultdict(list)
    for i, r in enumerate(ev02):
        by_v[r["view"]].append((r, int(u_ev02[i])))

    vm, pbv, per_row = {}, {}, {}
    ev02_groups = {
        "fam_unseen_passives_both": ["eval_unseen_passive_custody", "eval_unseen_passive_ledger"],
        "fam_reversal_all5": ["eval_active_rev_trap", "eval_active_swap_query", "eval_unseen_passive_rev_custody", "eval_unseen_passive_rev_ledger", "eval_unseen_passive_neg_ub07"],
    }
    for vname, pairs in sorted(by_v.items()):
        vrows = [p[0] for p in pairs]
        uv = np.asarray([p[1] for p in pairs], dtype=np.int64)
        _, probs, _, _ = eval_frozen_systemc({**bundle, "sym_bias_eval": bundle.get("sym_bias_eval", 0.05)}, feat, uv)
        p_adj = np.array(probs, copy=True)
        for k, r in enumerate(vrows):
            if r.get("operator_id") == "NOT":
                p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
        vy = np.asarray([r["label"] for r in vrows], dtype=np.int64)
        preds = p_adj.argmax(axis=1)
        pbv[vname] = (vrows, vy, preds)
        vm[vname] = {"accuracy": float(np.mean(preds == vy)), "n": len(vrows)}
        for r, yt, yp, pr in zip(vrows, vy, preds, p_adj):
            per_row[(vname, r["family_id"], r["case_id"])] = {
                "y": int(yt),
                "pred": int(yp),
                "p": [float(x) for x in pr],
            }
    fs, gv = _family_summary_03(pbv, ev02_groups)
    return vm, fs, gv, per_row


def main():
    ensure_07_dirs()

    # 1. Verify frozen checkpoint from FF06 & FF03 parity
    bundle_06 = load_frozen_systemc(FROZEN_06_CKPT)
    ref05 = read_json(FF05_DIR / "artifacts" / "results_05bc.json")

    train05 = w05.build_05_train_matched()
    ev05 = w05.generate_05c_eval(n_families=60)
    ev03 = w03.generate_03c_eval(n_eval_families=80)
    _, _, ev02_raw = w02.generate_02_dataset(n_train_families=180, n_eval_families=80)
    ev02 = []
    for r in ev02_raw:
        if r["view"] == "eval_unseen_passive_neg":
            cq = w03.compile_question(r["question"])
            ev02.append({**r, "view": "eval_unseen_passive_neg_ub07", "question": cq["raw_canonical_preserving_style"], "operator_id": cq["operator_id"]})
        else:
            ev02.append({**r, "operator_id": "IDENTITY"})

    def _build_unique(rows):
        items, t2u, uids = [], {}, []
        for r in rows:
            mode = r.get("filter_mode", "ub09")
            sel = w05.select_item_conditioned_05(r["observation_text"], r["question"]) if mode == "ub09" else r["observation_text"]
            b = w05.build_prompt_with_sentence_spans(sel, r["question"])
            txt = b["text"]
            if txt not in t2u:
                t2u[txt] = len(items)
                items.append(b)
            uids.append(t2u[txt])
        return items, np.asarray(uids, dtype=np.int64)

    # Compare Extraction Set A: [train05 + ev05 + ev03 + ev02] (exact FF05 run_05bc composition & fit)
    # vs Frozen_06 checkpoint evaluated on Extraction Set A vs Extraction Set B: [ev02 alone]
    rows_full05 = train05 + ev05 + ev03 + ev02
    u_items_full05, uids_full05 = _build_unique(rows_full05)
    u_items_ev02_only, uids_ev02_only = _build_unique(ev02)

    ext = LFM3Extractor(device="cuda")
    feat_full05 = r05._extract_single_forward(ext, u_items_full05, batch_size=16)
    feat_ev02_only = r05._extract_single_forward(ext, u_items_ev02_only, batch_size=16)
    del ext
    torch.cuda.empty_cache()

    n_tr, n_05, n_03 = len(train05), len(ev05), len(ev03)
    u_tr_full = uids_full05[:n_tr]
    y_tr = np.asarray([r["label"] for r in train05], dtype=np.int64)
    bundle_repro_05 = r05._fit_factorized(feat_full05, u_tr_full, y_tr, seed=20261117)

    # FF03 parity check for both bundles
    ev03_views = defaultdict(list)
    for idx in range(n_tr + n_05, n_tr + n_05 + n_03):
        ev03_views[rows_full05[idx]["view"]].append(idx)
    ff03_delta_frozen06 = 0.0
    ff03_delta_repro05 = 0.0
    for vn, idxs in ev03_views.items():
        u_v = uids_full05[idxs]
        vy = np.asarray([rows_full05[i]["label"] for i in idxs], dtype=np.int64)
        for bdl, is_06 in [(bundle_06, True), (bundle_repro_05, False)]:
            _, pr, _, _ = eval_frozen_systemc({**bdl, "sym_bias_eval": bdl.get("sym_bias_eval", 0.05)}, feat_full05, u_v)
            pa = np.array(pr, copy=True)
            for k, i in enumerate(idxs):
                if rows_full05[i].get("operator_id") == "NOT":
                    pa[k] = w03.apply_operator(pa[k], "NOT")
            acc = float(np.mean(pa.argmax(axis=1) == vy))
            ref_acc = ref05["systems"]["SystemC_Factorized"]["ff03_views"][vn]["accuracy"]
            if is_06:
                ff03_delta_frozen06 = max(ff03_delta_frozen06, abs(acc - ref_acc))
            else:
                ff03_delta_repro05 = max(ff03_delta_repro05, abs(acc - ref_acc))

    u_ev02_in_full = uids_full05[n_tr + n_05 + n_03 :]
    vm_repro05, fs_repro05, gv_repro05, row_repro05 = _eval_ff02_with_bundle(bundle_repro_05, feat_full05, ev02, u_ev02_in_full)
    vm_f06_on_full, fs_f06_on_full, gv_f06_on_full, row_f06_full = _eval_ff02_with_bundle(bundle_06, feat_full05, ev02, u_ev02_in_full)
    vm_f06_on_only, fs_f06_on_only, gv_f06_on_only, row_f06_only = _eval_ff02_with_bundle(bundle_06, feat_ev02_only, ev02, uids_ev02_only)

    # Compare trained parameter norms & weight deltas between bundle_06 (fit on train05+ev03) and bundle_repro_05 (fit on train05+ev05+ev03+ev02)
    sd06 = bundle_06["model"].state_dict()
    sd05 = bundle_repro_05["model"].state_dict()
    weight_diffs = {k: float((sd06[k] - sd05[k]).abs().max().item()) for k in sd06}
    stat_diffs = {
        "c_m_max_diff": float(np.max(np.abs(bundle_06["c_m"] - bundle_repro_05["c_m"]))),
        "c_s_max_diff": float(np.max(np.abs(bundle_06["c_s"] - bundle_repro_05["c_s"]))),
        "q_m_max_diff": float(np.max(np.abs(bundle_06["q_m"] - bundle_repro_05["q_m"]))),
    }

    # Pinpoint families differing between row_repro05 and row_f06_only
    fams02 = sorted({r["family_id"] for r in ev02})
    diff_fams = []
    for i, fid in enumerate(fams02):
        pass_r05 = int(gv_repro05["fam_full"][i])
        pass_f06 = int(gv_f06_on_only["fam_full"][i])
        if pass_r05 != pass_f06:
            failing_views = []
            for key, rec in sorted(row_f06_only.items()):
                if key[1] == fid and rec["pred"] != row_repro05[key]["pred"]:
                    failing_views.append({"view": key[0], "state": key[2], "y": rec["y"], "pred_f06": rec["pred"], "pred_r05": row_repro05[key]["pred"], "p_f06": rec["p"], "p_r05": row_repro05[key]["p"]})
            diff_fams.append({"family_id": fid, "pass_repro05": pass_r05, "pass_f06": pass_f06, "deltas": failing_views})

    # Also freeze FF07 prospective evaluation manifest right now BEFORE Phase B/C training!
    ev07_prosp = w07.generate_07_prospective_eval(n_families=60)
    ev07_view_counts = defaultdict(int)
    hasher = hashlib.sha256()
    for r in ev07_prosp:
        ev07_view_counts[r["view"]] += 1
        hasher.update(f"{r['family_id']}|{r['view']}|{r['label']}|{r['observation_text']}|{r['question']}\n".encode("utf-8"))
    eval07_manifest = {
        "n_families": len({r["family_id"] for r in ev07_prosp}),
        "n_rows": len(ev07_prosp),
        "n_views": len(ev07_view_counts),
        "view_counts": dict(sorted(ev07_view_counts.items())),
        "sha256": hasher.hexdigest(),
    }
    write_json(ARTIFACTS_DIR / "eval07_prospective_manifest.json", eval07_manifest)

    report = {
        "frozen_ckpt": str(FROZEN_06_CKPT),
        "ff03_parity_delta_frozen06": ff03_delta_frozen06,
        "ff03_parity_delta_repro05": ff03_delta_repro05,
        "ff02_repro05_on_full05_batch": {"family": fs_repro05, "views": vm_repro05},
        "ff02_frozen06_on_full05_batch": {"family": fs_f06_on_full, "views": vm_f06_on_full},
        "ff02_frozen06_on_ev02_only_batch": {"family": fs_f06_on_only, "views": vm_f06_on_only},
        "weight_max_diffs_06_vs_05": weight_diffs,
        "norm_stat_diffs_06_vs_05": stat_diffs,
        "differing_families_repro05_vs_f06": diff_fams,
        "eval07_prospective_frozen_manifest": eval07_manifest,
    }
    write_json(ARTIFACTS_DIR / "results_07_phase0.json", report)

    print(f"PHASE0 FF03 deltas: frozen06={ff03_delta_frozen06:.6f} repro05={ff03_delta_repro05:.6f}")
    print(f"PHASE0 FF02 fam_full: repro05_full={fs_repro05['fam_full']}/80 | f06_full={fs_f06_on_full['fam_full']}/80 | f06_ev02only={fs_f06_on_only['fam_full']}/80")
    print(f"PHASE0 norm/weight diffs: stats={stat_diffs} weights={weight_diffs}")
    print(f"PHASE0 diff families count: {len(diff_fams)} -> {[d['family_id'] for d in diff_fams]}")
    print(f"EVAL07_FROZEN: families={eval07_manifest['n_families']} rows={eval07_manifest['n_rows']} views={eval07_manifest['n_views']} sha256={eval07_manifest['sha256'][:16]}")


if __name__ == "__main__":
    main()
