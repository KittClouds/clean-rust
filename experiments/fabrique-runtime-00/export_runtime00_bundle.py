"""Export frozen FF-LFM3-09 weights and F000 public-input feature packets for Fabrique Runtime 00 Rust/Python twins."""
import hashlib
import json
from pathlib import Path
import struct
import sys

import numpy as np
import torch

HERE = Path(__file__).resolve().parent
FF09_DIR = HERE.parent / "ff-lfm3-09"
ARTIFACTS_DIR = HERE / "artifacts"

if str(FF09_DIR) not in sys.path:
    sys.path.insert(0, str(FF09_DIR))

from common09 import ARTIFACTS_DIR as FF09_ARTIFACTS, LFM3Extractor, extract_09_dual_depth, read_json  # noqa: E402
from eval09 import build_episode_dataset, load_dual_checkpoint  # noqa: E402
import worlds_09 as w09  # noqa: E402


def _write_tensor(f, name: str, arr: np.ndarray):
    a = np.ascontiguousarray(arr, dtype=np.float32)
    nb = name.encode("utf-8")
    f.write(struct.pack("<I", len(nb)))
    f.write(nb)
    f.write(struct.pack("<I", a.ndim))
    for d in a.shape:
        f.write(struct.pack("<I", int(d)))
    f.write(a.tobytes(order="C"))
    return {"name": name, "shape": list(a.shape), "sha256": hashlib.sha256(a.tobytes(order="C")).hexdigest()}


def export_weights():
    ARTIFACTS_DIR.mkdir(parents=True, exist_ok=True)
    fc = read_json(FF09_ARTIFACTS / "frozen_config.json")
    ck_v = torch.load(FF09_ARTIFACTS / "ckpt_Iter4_OrderedPredVoice.pt", map_location="cpu", weights_only=False)
    ck_3 = torch.load(FF09_ARTIFACTS / "ckpt_Iter3_QueryAnchored_Antisym.pt", map_location="cpu", weights_only=False)

    w_path = ARTIFACTS_DIR / "runtime00_weights.bin"
    tensors_meta = []

    with w_path.open("wb") as f:
        f.write(b"FBRT00W1")
        f.write(
            struct.pack(
                "<IIIIffff",
                2048,
                4096,
                4,
                32,
                float(fc["best_verified_tau_dir"]),
                float(fc["best_verified_tau_q_ent"]),
                0.30,
                0.70,
            )
        )

        items: list[tuple[str, np.ndarray]] = []
        for prefix, ck in [("voice", ck_v), ("antisym", ck_3)]:
            for sk in ("c_m14", "c_s14", "c_m15", "c_s15", "q_m14", "q_s14", "q_m15", "q_s15"):
                items.append((f"{prefix}.stats.{sk}", ck["stats"][sk]))
            for k in sorted(ck["state_dict"].keys()):
                items.append((f"{prefix}.{k}", ck["state_dict"][k].detach().cpu().numpy()))

        f.write(struct.pack("<I", len(items)))
        for name, arr in items:
            tensors_meta.append(_write_tensor(f, name, arr))

    manifest = {
        "format": "FBRT00W1",
        "source_frozen_config": fc,
        "weights_bin_sha256": hashlib.sha256(w_path.read_bytes()).hexdigest(),
        "weights_bin_bytes": w_path.stat().st_size,
        "n_tensors": len(tensors_meta),
        "tensors": tensors_meta,
    }
    (ARTIFACTS_DIR / "runtime00_manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(f"Exported {w_path.name}: {w_path.stat().st_size} bytes, {len(tensors_meta)} tensors, sha256={manifest['weights_bin_sha256'][:16]}...")


def export_f000_benchmark_packets():
    """Export pure public-input + LFM3 dual-depth feature packets for FF09_TERM:F000 (138 episodes, 558 premises)."""
    f0_eps = [e for e in w09.generate_09_terminal_episodes(40) if e["family_id"] == "FF09_TERM:F000"]
    # Extract with compile_negation_and_modality normalized text cleanly matching FF09 Runtime ABI
    built_items, _, inf_metas, slices, uniq, uids = build_episode_dataset(f0_eps, use_norm_compiler=True, raw_operator_fallback=False)

    ext = LFM3Extractor(device="cuda")
    feat = extract_09_dual_depth(ext, uniq, batch_size=1, max_span_words=4)
    del ext
    torch.cuda.empty_cache()

    pkt_path = ARTIFACTS_DIR / "terminal09_f000_packets.bin"
    with pkt_path.open("wb") as f:
        f.write(b"FBRT00P1")
        f.write(struct.pack("<III", len(f0_eps), len(inf_metas), int(feat["hidden"])))

        for ei, (ep, (st, en)) in enumerate(zip(f0_eps, slices)):
            eid_b = ep["episode_id"].encode("utf-8")
            f.write(struct.pack("<II", len(eid_b), en - st))
            f.write(eid_b)

            for gi in range(st, en):
                u = int(uids[gi])
                meta = inf_metas[gi]
                b_item = built_items[gi]
                # Public text ONLY: raw_question + filtered sel_obs (never gold labels/entities!)
                q_b = meta["raw_question"].encode("utf-8")
                sel_obs = " ".join([*b_item["cand_sentences"], b_item["inv_sentence"], b_item["clo_sentence"]])
                sel_b = sel_obs.encode("utf-8")

                q14 = np.ascontiguousarray(feat["q_l14_words"][u], dtype=np.float32)
                q15 = np.ascontiguousarray(feat["q_l15_words"][u], dtype=np.float32)
                inv_h = np.ascontiguousarray(feat["inv_hits"][u], dtype=np.float32)
                wq = int(q14.shape[0])
                sq = int(inv_h.shape[0])
                nc = int(b_item["n_candidates"])

                f.write(struct.pack("<IIIIII", int(meta["premise_idx"]), len(q_b), len(sel_b), wq, sq, nc))
                f.write(q_b)
                f.write(sel_b)
                f.write(q14.tobytes(order="C"))
                f.write(q15.tobytes(order="C"))
                f.write(inv_h.tobytes(order="C"))

                for j in range(nc):
                    c14 = np.ascontiguousarray(feat["c_l14_words"][u][j], dtype=np.float32)
                    c15 = np.ascontiguousarray(feat["c_l15_words"][u][j], dtype=np.float32)
                    eqm = np.ascontiguousarray(feat["eq_mats"][u][j], dtype=np.float32)
                    wc = int(c14.shape[0])
                    sc = int(eqm.shape[0])
                    assert eqm.shape == (sc, sq)
                    f.write(struct.pack("<II", wc, sc))
                    f.write(c14.tobytes(order="C"))
                    f.write(c15.tobytes(order="C"))
                    f.write(eqm.tobytes(order="C"))

    # Also export public JSONL inputs + separated ground-truth reference JSON for verification ONLY
    in_rows, gt_rows = [], []
    for ep in f0_eps:
        in_rows.append(
            {
                "episode_id": ep["episode_id"],
                "grammar_regime": ep["grammar_regime"],
                "p_count": ep["p_count"],
                "premises": [{"premise_idx": p["premise_idx"], "question": p["question"]} for p in ep["premises"]],
            }
        )
        gt_rows.append(
            {
                "episode_id": ep["episode_id"],
                "action_state": ep["action_state"],
                "action_label": ep["action_label"],
                "premises": [
                    {"premise_idx": p["premise_idx"], "label": p["label"], "subject": p["subject"], "item": p["item"], "operator_id": p["operator_id"]}
                    for p in ep["premises"]
                ],
            }
        )
    (ARTIFACTS_DIR / "terminal09_f000_public_inputs.json").write_text(json.dumps(in_rows, indent=2) + "\n", encoding="utf-8")
    (ARTIFACTS_DIR / "terminal09_f000_eval_labels.json").write_text(json.dumps(gt_rows, indent=2) + "\n", encoding="utf-8")
    print(f"Exported {pkt_path.name}: {pkt_path.stat().st_size} bytes ({len(f0_eps)} episodes, {len(inf_metas)} premises, max_diffs parity ready)")


if __name__ == "__main__":
    export_weights()
    export_f000_benchmark_packets()
