"""Family-held-out candidate menus for FPI second-pass TRAIN rows."""
from collections import Counter, defaultdict
import gc
import hashlib
import json
from pathlib import Path

import numpy as np
def make_oof_train(worker, rows, shards, parent_seed, cache_dir,
                   split_sha, make_split, save_weights, read_jsonl, write_jsonl,
                   state_sha, menu_k=5, folds=5):
    """Create one source-family-disjoint candidate prediction per TRAIN row."""
    n = len(rows)
    by_family = defaultdict(list)
    for index, row in enumerate(rows):
        by_family[row["family_id"]].append(index)
    families = sorted(by_family)
    rng = np.random.default_rng(parent_seed + 771)
    rng.shuffle(families)
    family_fold = {family: i % folds for i, family in enumerate(families)}
    feature_shape = (n, menu_k, 5, 4096)
    aggregate_feature_path = cache_dir / "dev_b_train-oof-features.f16"
    aggregate_features = np.memmap(aggregate_feature_path, dtype=np.float16, mode="w+", shape=feature_shape)
    aggregate_features[:] = 0
    aggregate_menu = [None] * n
    aggregate_labels = [None] * n
    aggregate_sources = [None] * n
    rank_counts, family_counts, span_checks = Counter(), defaultdict(Counter), Counter()
    unresolved_counts, fold_receipts = Counter(), []
    total_budget_pairs = 0

    for fold in range(folds):
        held = [i for family in families if family_fold[family] == fold for i in by_family[family]]
        fit = [i for family in families if family_fold[family] != fold for i in by_family[family]]
        held.sort(); fit.sort()
        fit_rows = [rows[i] for i in fit]
        held_rows = [rows[i] for i in held]
        fold_stats = worker.compute_train_stats(fit_rows, shards, depth_mode="dual")
        fit_bt = worker.pack_rows_tensors(fit_rows, shards, fold_stats, include_supervision=True)
        fold_seed = parent_seed + 1000 * (fold + 1)
        model, params = worker.fit_risc_arm("R4", "dual", fold_seed, fit_bt, epochs=120)
        model_sha = state_sha(model)
        fold_dir = cache_dir / f"train-fold-{fold:02d}"
        fold_dir.mkdir(exist_ok=False)
        weight_receipt = save_weights(fold_dir / f"r4-oof-seed{fold_seed}.pt", model)
        held_bt = worker.pack_rows_tensors(held_rows, shards, fold_stats, include_supervision=False)
        report = make_split(worker, model, "DEV_B_TRAIN", fold_stats, fold_dir,
            {"DEV_B_TRAIN": split_sha}, preloaded=(held_rows, held_bt, shards),
            row_indices=held, artifact_key="train-oof")
        feature_view = np.memmap(report["files"]["features"], dtype=np.float16, mode="r",
                                 shape=tuple(report["feature_shape"]))
        aggregate_features[held] = feature_view
        del feature_view
        for kind, target in (("menu", aggregate_menu), ("labels", aggregate_labels), ("sources", aggregate_sources)):
            part = read_jsonl(Path(report["files"][kind]))
            for item in part:
                target[item["source_row_index"]] = item
        rank_counts.update(report["candidate_rank"])
        span_checks.update(report["source_span_checks"])
        unresolved_counts.update(report["unresolved_targets"])
        total_budget_pairs += report["candidate_budget_accounting"]["pairs_retained_by_nonoverlap"]
        for cluster, counts in report["family_rank_counts"].items():
            family_counts[cluster].update(counts)
        fold_receipts.append({"fold": fold, "fit_rows": len(fit), "heldout_rows": len(held),
            "heldout_families": sorted({rows[i]["family_id"] for i in held}),
            "r4_seed": fold_seed, "r4_state_sha256": model_sha, "r4_parameters": params,
            "weight_file": weight_receipt, "menu_sha256": report["candidate_menu_sha256"],
            "heldout_source_rows": report["rows"]})
        del model, fit_bt, held_bt, held_rows, fit_rows, fold_stats, report
        gc.collect()

    aggregate_features.flush()
    del aggregate_features
    if any(item is None for item in aggregate_menu + aggregate_labels + aggregate_sources):
        raise AssertionError("OOF family folds did not cover every TRAIN row exactly once")
    menu_path = cache_dir / "dev_b_train-oof-menu.jsonl"
    labels_path = cache_dir / "dev_b_train-oof-labels.jsonl"
    sources_path = cache_dir / "dev_b_train-oof-sources.jsonl"
    write_jsonl(menu_path, aggregate_menu)
    write_jsonl(labels_path, aggregate_labels)
    write_jsonl(sources_path, aggregate_sources)
    replay = hashlib.sha256()
    for row in aggregate_menu:
        replay.update(json.dumps(row, ensure_ascii=False, sort_keys=True,
            separators=(",", ":")).encode("utf-8"))
    return {
        "rows": n, "role_scorable": sum(row["role_scorable"] for row in aggregate_labels),
        "unresolved_targets": dict(unresolved_counts), "candidate_rank": dict(rank_counts),
        "gold_pair_rank_1": sum(row["gold_pair_rank"] == 1 for row in aggregate_labels if row["role_scorable"]),
        "source_span_checks": dict(span_checks),
        "candidate_budget_accounting": {"pairs_retained_by_nonoverlap": total_budget_pairs,
            "five_pair_budget": menu_k, "menu_rows": n},
        "candidate_menu_sha256": replay.hexdigest(),
        "family_rank_counts": {key: dict(value) for key, value in family_counts.items()},
        "feature_shape": list(feature_shape),
        "files": {"features": str(aggregate_feature_path), "menu": str(menu_path),
            "labels": str(labels_path), "sources": str(sources_path)},
        "source_split_sha256": split_sha, "menu_generation": "five-fold source-family OOF",
        "folds": fold_receipts,
    }
