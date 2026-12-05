"""Freeze exact FF-LFM3-05 System C weights cleanly prior to 06A/06B/06C evaluations."""
import numpy as np
import torch

from common06 import (
    ARTIFACTS_DIR,
    FF05_DIR,
    LFM3Extractor,
    ensure_06_dirs,
    read_json,
    write_json,
)
import run_05bc as r05
import worlds_03 as w03
import worlds_05 as w05


def main():
    ensure_06_dirs()
    train05 = w05.build_05_train_matched()
    ev03 = w03.generate_03c_eval(n_eval_families=80)

    all_rows = train05 + ev03
    built_items = [
        w05.build_prompt_with_sentence_spans(
            w05.select_item_conditioned_05(r["observation_text"], r["question"]),
            r["question"],
        )
        for r in all_rows
    ]
    unique_items, t2u, row_uids = [], {}, []
    for it in built_items:
        txt = it["text"]
        if txt not in t2u:
            t2u[txt] = len(unique_items)
            unique_items.append(it)
        row_uids.append(t2u[txt])
    row_uids_arr = np.asarray(row_uids, dtype=np.int64)

    ext = LFM3Extractor(device="cuda")
    feat = r05._extract_single_forward(ext, unique_items, batch_size=16)
    del ext
    torch.cuda.empty_cache()

    u_tr = row_uids_arr[: len(train05)]
    y_tr = np.asarray([r["label"] for r in train05], dtype=np.int64)
    bundle = r05._fit_factorized(feat, u_tr, y_tr, seed=20261117)

    # Verify exact parity against FF-LFM3-05 results_05bc.json on FF03.
    ref05 = read_json(FF05_DIR / "artifacts" / "results_05bc.json")
    ev03_views = {}
    for idx in range(len(train05), len(all_rows)):
        ev03_views.setdefault(all_rows[idx]["view"], []).append(idx)

    max_delta = 0.0
    ff03_accs = {}
    for vname, idxs in sorted(ev03_views.items()):
        u_v = row_uids_arr[idxs]
        _, probs, _, _ = r05._eval_factorized(bundle, feat, u_v)
        p_adj = np.array(probs, copy=True)
        for k, idx in enumerate(idxs):
            if all_rows[idx].get("operator_id") == "NOT":
                p_adj[k] = w03.apply_operator(p_adj[k], "NOT")
        vy = np.asarray([all_rows[idx]["label"] for idx in idxs], dtype=np.int64)
        acc = float(np.mean(p_adj.argmax(axis=1) == vy))
        ref_acc = ref05["systems"]["SystemC_Factorized"]["ff03_views"][vname]["accuracy"]
        ff03_accs[vname] = acc
        max_delta = max(max_delta, abs(acc - ref_acc))

    ckpt_path = ARTIFACTS_DIR / "frozen_ff05_systemc.pt"
    torch.save(
        {
            "state_dict": bundle["model"].state_dict(),
            "c_m": bundle["c_m"],
            "c_s": bundle["c_s"],
            "q_m": bundle["q_m"],
            "q_s": bundle["q_s"],
            "e_m": bundle["e_m"],
            "sym_bias_eval": 0.05,
            "parameters": bundle["parameters"],
            "fit_seconds": bundle["fit_seconds"],
            "ff03_parity_max_acc_delta": max_delta,
        },
        ckpt_path,
    )
    write_json(
        ARTIFACTS_DIR / "freeze_parity.json",
        {
            "ckpt_path": str(ckpt_path),
            "parameters": bundle["parameters"],
            "fit_seconds": bundle["fit_seconds"],
            "ff03_parity_max_acc_delta": max_delta,
            "ff03_views": ff03_accs,
        },
    )
    print(f"FROZEN_FF05_SAVED params={bundle['parameters']} fit={bundle['fit_seconds']:.2f}s ff03_parity_delta={max_delta:.6f}")


if __name__ == "__main__":
    main()
