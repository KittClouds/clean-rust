"""LFM3-specific probe: distance-dependent binding across local conv/sliding vs global attention layers."""
import random
import time

import numpy as np

from common import (
    ARTIFACTS_DIR,
    classification_metrics,
    ensure_dirs,
    eval_linear_probe,
    fit_linear_probe,
    stable_seed,
    write_json,
)
from extractor import CHECKPOINT_NAMES, LFM3Extractor
from worlds_00ab import (
    NAMES_TRAIN,
    _render_world,
    generate_00ab_dataset,
    make_prompt_formats,
    normalize_roles,
)

# Neutral filler sentences completely disjoint from entity names, HOLDS, and completeness keywords.
_FILLER_TEMPLATES = [
    "Routine log entry {i}: corridor panel {a} recorded normal temperature.",
    "Facility audit note {i}: badge reader {b} passed scheduled calibration.",
    "Maintenance memo {i}: transit door {a} remained sealed during shift check.",
    "Archive tag {i}: backup generator {b} stayed idle at nominal voltage.",
    "Telemetry summary {i}: external sensor {a} reported steady ambient pressure.",
    "Inspection bulletin {i}: loading dock {b} cleared evening safety check.",
]


def _make_filler_block(n_sentences: int, seed: int) -> str:
    rng = random.Random(seed)
    sents = []
    for k in range(n_sentences):
        tmpl = _FILLER_TEMPLATES[k % len(_FILLER_TEMPLATES)]
        a = f"Sector{rng.randint(100, 999)}"
        b = f"Bay{rng.randint(100, 999)}"
        sents.append(tmpl.format(i=k + 1, a=a, b=b))
    return " ".join(sents)


def _calibrate_filler_count(tokenizer, sample_obs: str, sample_q: str, target_min: int, target_max: int) -> int:
    for n in range(0, 60):
        filler = _make_filler_block(n, seed=42)
        obs = f"{sample_obs} {filler}".strip() if filler else sample_obs
        toks = len(tokenizer(f"Observation: {obs}\nQuestion: {sample_q}\nAnswer:", add_special_tokens=True)["input_ids"])
        if target_min <= toks <= target_max:
            return n
    raise RuntimeError(f"Could not calibrate filler count into [{target_min}, {target_max}]")


def _extract_dedup(ext: LFM3Extractor, texts_and_spans: list[tuple[str, dict[str, tuple[int, int]]]], batch_size: int = 8):
    unique_texts = []
    unique_spans = []
    idx_map = {}
    uids = []
    for text, spans in texts_and_spans:
        if text not in idx_map:
            idx_map[text] = len(unique_texts)
            unique_texts.append(text)
            unique_spans.append(dict(spans))
        uids.append(idx_map[text])
    res = ext.extract_unique(unique_texts, span_dicts=unique_spans, batch_size=batch_size, max_tokens=1024)
    return res, np.asarray(uids, dtype=np.int64), len(unique_texts)


def main():
    ensure_dirs()
    dataset = generate_00ab_dataset(n_train_families=180, n_eval_families=60)
    train_base = [r for r in dataset if r["split"] == "TRAIN"]
    eval_base = [r for r in dataset if r["split"] == "EVAL" and r["view"] == "base"]
    eval_rev = [r for r in dataset if r["split"] == "EVAL" and r["view"] == "reversed_premise_trap"]

    # Also build TRAIN reversed-premise rows (same 180 TRAIN families, state=0) for direction probes.
    train_rev = []
    for r in train_base:
        if r["base_state"] == 0:
            rng = random.Random(stable_seed("ff_lfm3_00ab_entities", "TRAIN", r["family_idx"]))
            ents = rng.sample(NAMES_TRAIN, 6)
            seed = stable_seed("ff_lfm3_00ab_state", "TRAIN", r["family_idx"], 0)
            seed = (seed & ~1) | (r["family_idx"] % 2)
            rev = _render_world(ents, 0, seed, reversed_premise=True)
            train_rev.append(
                {
                    **rev,
                    "split": "TRAIN",
                    "view": "train_reversed_premise",
                    "family_id": r["family_id"],
                    "family_idx": r["family_idx"],
                    "base_state": 0,
                    "case_id": f"{r['family_id']}:dir_rev",
                }
            )

    ext = LFM3Extractor(device="cuda")

    # Calibrate filler sentence counts so total prompt token distances hit Near (~45), Mid (~185), Far (~385).
    sample_obs = train_base[0]["observation_text"]
    sample_q = train_base[0]["question"]
    n_mid = _calibrate_filler_count(ext.tokenizer, sample_obs, sample_q, 175, 210)
    n_far = _calibrate_filler_count(ext.tokenizer, sample_obs, sample_q, 370, 415)
    bucket_counts = {"near": 0, "mid": n_mid, "far": n_far}

    all_rows = train_base + train_rev + eval_base + eval_rev
    n_tr_base = len(train_base)
    n_tr_rev = len(train_rev)
    n_ev_base = len(eval_base)
    n_ev_rev = len(eval_rev)

    # Build prompts for raw and UB-12 role-anchored across the 3 distance buckets.
    entries = []
    entry_lookup = {}  # (row_idx, mode, bucket) -> entry_idx
    distance_stats = {mode: {b: [] for b in bucket_counts} for mode in ("raw", "role_anchored")}

    for r_idx, r in enumerate(all_rows):
        norm_obs, norm_q = normalize_roles(r["observation_text"], r["question"])
        for mode, (obs_core, q_core) in (("raw", (r["observation_text"], r["question"])), ("role_anchored", (norm_obs, norm_q))):
            for bucket, n_fill in bucket_counts.items():
                filler = _make_filler_block(
                    n_fill,
                    seed=stable_seed("ff_lfm3_dist_filler", r["case_id"], mode, bucket),
                )
                obs_full = f"{obs_core} {filler}" if filler else obs_core
                fmts = make_prompt_formats(obs_full, q_core)
                text = fmts["E_first_text"]
                q_span = fmts["E_first_q_span"]

                # Measure token separation from start of core observation to start of Question.
                ids, offsets, _ = ext.tokenize_with_offsets(text)
                q_start_char = q_span[0]
                q_tok_idx = next(i for i, (cs, ce) in enumerate(offsets) if ce > q_start_char and cs < q_span[1])
                distance_stats[mode][bucket].append(q_tok_idx)

                entry_lookup[(r_idx, mode, bucket)] = len(entries)
                entries.append((text, {"q": q_span}))

    res, uids, n_unique = _extract_dedup(ext, entries, batch_size=8)
    print(
        f"DISTANCE_EXTRACTED entries={len(entries)} unique={n_unique} "
        f"sec={res['extract_seconds']:.2f} peak_vram_gb={res['peak_cuda_bytes']/1024**3:.2f}",
        flush=True,
    )

    tr_base_idx = list(range(0, n_tr_base))
    tr_supp_idx = [i for i in tr_base_idx if all_rows[i]["base_state"] == 0]
    tr_rev_idx = list(range(n_tr_base, n_tr_base + n_tr_rev))
    ev_base_idx = list(range(n_tr_base + n_tr_rev, n_tr_base + n_tr_rev + n_ev_base))
    ev_supp_idx = [i for i in ev_base_idx if all_rows[i]["base_state"] == 0]
    ev_rev_idx = list(range(n_tr_base + n_tr_rev + n_ev_base, len(all_rows)))

    y_tr_3way = np.asarray([all_rows[i]["label"] for i in tr_base_idx], dtype=np.int64)
    y_ev_3way = np.asarray([all_rows[i]["label"] for i in ev_base_idx], dtype=np.int64)
    y_tr_dir = np.asarray([1] * len(tr_supp_idx) + [0] * len(tr_rev_idx), dtype=np.int64)
    y_ev_dir = np.asarray([1] * len(ev_supp_idx) + [0] * len(ev_rev_idx), dtype=np.int64)

    def _mat(row_idxs: list[int], mode: str, bucket: str, surface: str, ckpt_idx: int) -> np.ndarray:
        u = [uids[entry_lookup[(i, mode, bucket)]] for i in row_idxs]
        if surface == "final":
            return res["final_token"][u, ckpt_idx, :]
        if surface == "qspan":
            return res["spans"]["q"][u, ckpt_idx, :]
        raise ValueError(surface)

    results = {}
    for mode in ("raw", "role_anchored"):
        results[mode] = {}
        for surface in ("final", "qspan"):
            results[mode][surface] = {}
            for ckpt_idx, ckpt_name in enumerate(CHECKPOINT_NAMES):
                # 1) Zero-shot transfer: train at 'near', test on near/mid/far.
                p_near_3way = fit_linear_probe(_mat(tr_base_idx, mode, "near", surface, ckpt_idx), y_tr_3way, c_reg=1.0)
                p_near_dir = fit_linear_probe(
                    _mat(tr_supp_idx + tr_rev_idx, mode, "near", surface, ckpt_idx), y_tr_dir, c_reg=1.0
                )

                zeroshot_3way = {}
                zeroshot_dir = {}
                matched_3way = {}
                matched_dir = {}

                for bucket in ("near", "mid", "far"):
                    # Zero-shot from near
                    pred3_zs, _, _ = eval_linear_probe(p_near_3way, _mat(ev_base_idx, mode, bucket, surface, ckpt_idx))
                    zeroshot_3way[bucket] = classification_metrics(y_ev_3way, pred3_zs, 3)["accuracy"]

                    predd_zs, _, _ = eval_linear_probe(
                        p_near_dir, _mat(ev_supp_idx + ev_rev_idx, mode, bucket, surface, ckpt_idx)
                    )
                    zeroshot_dir[bucket] = float(np.mean(predd_zs == y_ev_dir))

                    # Distance-matched probe (train at same distance bucket)
                    if bucket == "near":
                        matched_3way[bucket] = zeroshot_3way[bucket]
                        matched_dir[bucket] = zeroshot_dir[bucket]
                    else:
                        p_b_3way = fit_linear_probe(
                            _mat(tr_base_idx, mode, bucket, surface, ckpt_idx), y_tr_3way, c_reg=1.0
                        )
                        pred3_m, _, _ = eval_linear_probe(p_b_3way, _mat(ev_base_idx, mode, bucket, surface, ckpt_idx))
                        matched_3way[bucket] = classification_metrics(y_ev_3way, pred3_m, 3)["accuracy"]

                        p_b_dir = fit_linear_probe(
                            _mat(tr_supp_idx + tr_rev_idx, mode, bucket, surface, ckpt_idx), y_tr_dir, c_reg=1.0
                        )
                        predd_m, _, _ = eval_linear_probe(
                            p_b_dir, _mat(ev_supp_idx + ev_rev_idx, mode, bucket, surface, ckpt_idx)
                        )
                        matched_dir[bucket] = float(np.mean(predd_m == y_ev_dir))

                results[mode][surface][ckpt_name] = {
                    "zeroshot_from_near_3way_acc": zeroshot_3way,
                    "zeroshot_from_near_direction_acc": zeroshot_dir,
                    "distance_matched_3way_acc": matched_3way,
                    "distance_matched_direction_acc": matched_dir,
                }

    dist_summary = {}
    for mode in ("raw", "role_anchored"):
        dist_summary[mode] = {}
        for b, vals in distance_stats[mode].items():
            arr = np.asarray(vals, dtype=np.int64)
            dist_summary[mode][b] = {
                "filler_sentences": bucket_counts[b],
                "min_tok_to_question": int(arr.min()),
                "median_tok_to_question": float(np.median(arr)),
                "max_tok_to_question": int(arr.max()),
            }

    out = {
        "sliding_window": 256,
        "conv_L_cache": 7,
        "distance_token_stats": dist_summary,
        "extraction": {
            "entries": len(entries),
            "unique_texts": n_unique,
            "extract_seconds": res["extract_seconds"],
            "peak_cuda_bytes": res["peak_cuda_bytes"],
        },
        "results": results,
    }
    write_json(ARTIFACTS_DIR / "results_distance.json", out)

    print("=== DISTANCE PROBE SUMMARY (raw vs role_anchored, qspan) ===")
    for mode in ("raw", "role_anchored"):
        print(f"-- {mode} (qspan) --")
        for ckpt_name in CHECKPOINT_NAMES:
            r = results[mode]["qspan"][ckpt_name]
            z3 = r["zeroshot_from_near_3way_acc"]
            zd = r["zeroshot_from_near_direction_acc"]
            md = r["distance_matched_direction_acc"]
            print(
                f"  {ckpt_name:11s} | 3way_ZS: N={z3['near']:.1%} M={z3['mid']:.1%} F={z3['far']:.1%} "
                f"| dir_ZS: N={zd['near']:.1%} M={zd['mid']:.1%} F={zd['far']:.1%} "
                f"| dir_matched: M={md['mid']:.1%} F={md['far']:.1%}"
            )
    print("RESULTS_DISTANCE_WRITTEN")


if __name__ == "__main__":
    main()
