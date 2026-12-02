"""Phases B & C: Train & evaluate minimal coordinate replacements on TRAIN_07 / DEV_07."""
from collections import defaultdict
import numpy as np
import torch

from arbiter07 import eval_coord_arbiter, fit_coord_arbiter
from common07 import (
    ARTIFACTS_DIR,
    FROZEN_06_CKPT,
    LFM3Extractor,
    ensure_07_dirs,
    extract_07_features,
    write_json,
)
from step06a_frozen_replication import eval_frozen_systemc, load_frozen_systemc
from step07a_oracle_diagnosis import _eval_oracle_mode
import worlds_03 as w03
import worlds_05 as w05
import worlds_07 as w07


def _save_bundle(name: str, bundle: dict):
    path = ARTIFACTS_DIR / f"ckpt_{name}.pt"
    torch.save(
        {
            "state_dict": bundle["model"].state_dict(),
            "c_m": bundle["c_m"],
            "c_s": bundle["c_s"],
            "q_m": bundle["q_m"],
            "q_s": bundle["q_s"],
            "arch_mode": bundle["arch_mode"],
            "aux_span_weight": bundle["aux_span_weight"],
            "parameters": bundle["parameters"],
            "fit_seconds": bundle["fit_seconds"],
        },
        path,
    )
    return str(path)


def main():
    ensure_07_dirs()
    train_rows = w07.build_07_train_worlds(n_families=180)
    dev_rows = w07.generate_07_dev_stress(n_families=40)

    all_rows = train_rows + dev_rows
    built_items, anns_all = [], []
    for r in all_rows:
        sel = w07.select_item_conditioned_07(r["observation_text"], r["question"]) if r.get("filter_mode", "ub09") == "ub09" else r["observation_text"]
        b = w05.build_prompt_with_sentence_spans(sel, r["question"])
        built_items.append(b)
        anns_all.append(w07.annotate_gold_spans(b, r["question"], max_span_words=4))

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

    n_tr = len(train_rows)
    u_tr = row_uids_arr[:n_tr]
    y_tr = np.asarray([r["label"] for r in train_rows], dtype=np.int64)
    ann_tr = anns_all[:n_tr]

    u_dev = row_uids_arr[n_tr:]
    ann_dev = anns_all[n_tr:]

    # Arm A: Unmodified frozen FF05 reference on DEV_07
    bundle_a = load_frozen_systemc(FROZEN_06_CKPT)
    res_a = _eval_oracle_mode(bundle_a, feat, dev_rows, u_dev, ann_dev, "baseline")
    res_b_fixed = _eval_oracle_mode(bundle_a, feat, dev_rows, u_dev, ann_dev, "fixed_exact_id")

    arms_spec = [
        ("ArmB_ExactID_Refit", "arm_b_exact_id", 0.0),
        ("ArmC1_OrderedVoice_Weak", "arm_c1_ordered_voice", 0.0),
        ("ArmC1_OrderedVoice_AuxSpan", "arm_c1_ordered_voice", 0.25),
        ("ArmC2_DirectRole_Weak", "arm_c2_direct_role", 0.0),
        ("ArmC2_DirectRole_AuxSpan", "arm_c2_direct_role", 0.25),
        ("ArmD1_OrderedVoice_Weak", "arm_d_ordered_voice", 0.0),
        ("ArmD1_OrderedVoice_AuxSpan", "arm_d_ordered_voice", 0.25),
        ("ArmD2_DirectRole_Weak", "arm_d_direct_role", 0.0),
        ("ArmD2_DirectRole_AuxSpan", "arm_d_direct_role", 0.25),
    ]

    arm_outputs = {
        "ArmA_FF05_Ref": {
            "parameters": int(bundle_a["parameters"]),
            "fit_seconds": 0.0,
            "arch_mode": "ff05_frozen_ref",
            "aux_span_weight": 0.0,
            "views": res_a["views"],
        },
        "ArmB_ExactID_NoRefit": {
            "parameters": int(bundle_a["parameters"]),
            "fit_seconds": 0.0,
            "arch_mode": "ff05_frozen_exact_id",
            "aux_span_weight": 0.0,
            "views": res_b_fixed["views"],
        },
    }

    for aname, arch, aux_w in arms_spec:
        bdl = fit_coord_arbiter(
            feat,
            u_tr,
            y_tr,
            arch_mode=arch,
            aux_span_weight=aux_w,
            annotations_tr=ann_tr if aux_w > 0.0 else None,
            epochs=240,
            seed=20261117,
            device_str="cuda",
        )
        ckpt_p = _save_bundle(aname, bdl)
        ev_res = eval_coord_arbiter(bdl, feat, dev_rows, u_dev, annotations=ann_dev, hard_eval=True)
        arm_outputs[aname] = {
            "parameters": bdl["parameters"],
            "fit_seconds": bdl["fit_seconds"],
            "arch_mode": arch,
            "aux_span_weight": aux_w,
            "ckpt_path": ckpt_p,
            "views": ev_res["views"],
        }

    write_json(
        ARTIFACTS_DIR / "results_07b_dev.json",
        {
            "train_rows": len(train_rows),
            "dev_rows": len(dev_rows),
            "unique_prompts": len(unique_items),
            "extract_seconds": feat["extract_seconds"],
            "peak_cuda_bytes": feat["peak_cuda_bytes"],
            "arms": arm_outputs,
        },
    )

    key_v = [
        "ladder06_active_k8", "ladder06_active_k10",
        "unseen06_guards_k5", "unseen06_steward_k5", "unseen06_lodged_k5", "unseen06_audit_k1",
        "stress06_prefix_k5", "stress06_suffix_k5", "stress06_both_k5", "stress06_q_preamble_k5",
        "dev07_multiword_k1",
    ]
    print("\n=== FF-LFM3-07 PHASES B & C: DEV_07 RESULTS ===")
    for aname in arm_outputs:
        d = arm_outputs[aname]
        vals = " ".join(f"{k.split('_')[-1] if 'stress' not in k else k.split('_')[1]+k.split('_')[-1]}={d['views'][k]['accuracy']*100:4.0f}%" for k in key_v)
        print(f"  {aname:27s} p={d['parameters']:5d} fit={d['fit_seconds']:4.1f}s | " + " | ".join(f"{k}={d['views'][k]['accuracy']*100:5.1f}%" for k in ("ladder06_active_k10", "unseen06_guards_k5", "unseen06_steward_k5", "unseen06_lodged_k5", "stress06_both_k5", "stress06_q_preamble_k5", "dev07_multiword_k1")))
    print("RESULTS_07B_WRITTEN")


if __name__ == "__main__":
    main()
