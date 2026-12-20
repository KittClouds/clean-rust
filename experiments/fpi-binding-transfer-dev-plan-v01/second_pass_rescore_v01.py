"""Integrity and corrected orientation-null rescore for FPI second-pass v03."""
from collections import Counter, defaultdict
import hashlib
import json
from pathlib import Path

import numpy as np

TARGET_VARIANTS = {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}


def sha_file(path):
    h = hashlib.sha256()
    with Path(path).open("rb") as f:
        for block in iter(lambda: f.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def contains_gold_key(value):
    if isinstance(value, dict):
        return any("gold" in str(key).lower() or contains_gold_key(child)
                   for key, child in value.items())
    if isinstance(value, list):
        return any(contains_gold_key(child) for child in value)
    return False


def token_byte_offsets(text, words):
    offsets = []
    cursor = 0
    for word in words:
        position = text.find(word, cursor)
        if position < 0:
            raise ValueError(f"token not found in pinned source: {word!r}")
        end = position + len(word)
        offsets.append((len(text[:position].encode("utf-8")),
            len(text[:end].encode("utf-8"))))
        cursor = end
    return offsets


def read_jsonl(path):
    return [json.loads(row) for row in Path(path).read_text(encoding="utf-8").splitlines() if row]


def orientation_null(predictions, labels, menus, mode, repeats=2000, seed=77103):
    eligible = [i for i, label in enumerate(labels)
                if label["role_scorable"] and label["gold_ordered_label"] is not None]
    groups = defaultdict(list)
    for i in eligible:
        row, label = menus[i], labels[i]
        rank = label["gold_ordered_label"] // 2
        if mode == "within_family":
            key = (label["family_id"], label["slice"], rank)
        elif mode == "compatible_construction_stratum":
            key = (row["cluster_id"], label["slice"], label["menu_candidate_count"], rank)
        elif mode == "cross_cluster_slice_rank":
            key = (label["slice"], label["menu_candidate_count"], rank)
        else:
            raise ValueError(f"unknown orientation-null mode: {mode}")
        groups[key].append(i)
    groups = [ix for ix in groups.values() if len({labels[i]["gold_ordered_label"] % 2 for i in ix}) > 1]
    observed = sum(predictions[i]["class"] == labels[i]["gold_ordered_label"] for i in eligible)
    rng, null = np.random.default_rng(seed), np.zeros(repeats, dtype=np.int32)
    for rep in range(repeats):
        target = {i: labels[i]["gold_ordered_label"] for i in eligible}
        for ix in groups:
            dirs = [target[i] % 2 for i in ix]
            rng.shuffle(dirs)
            for i, direction in zip(ix, dirs, strict=True):
                target[i] = (target[i] // 2) * 2 + int(direction)
        null[rep] = sum(predictions[i]["class"] == target[i] for i in eligible)
    changed_groups = sum(len(ix) > 1 for ix in groups)
    return {"mode": mode, "eligible": len(eligible), "permutable_groups": changed_groups,
        "permutable_rows": sum(len(ix) for ix in groups), "observed_correct": int(observed),
        "null_mean_correct": float(null.mean()), "null_95pct": float(np.quantile(null, .95)),
        "null_2_5pct": float(np.quantile(null, .025)),
        "empirical_upper_tail_p": float((1 + np.sum(null >= observed)) / (repeats + 1)),
        "permutations": repeats}


def family_complete(pred_by_id, labels):
    grouped = defaultdict(list)
    for label in labels:
        if label["role_scorable"]:
            grouped[label["family_id"]].append(label)
    rows = []
    invalid = 0
    for family, members in grouped.items():
        variants = [m["role_variant"] for m in members]
        if set(variants) != TARGET_VARIANTS or len(members) != 4:
            invalid += 1
            continue
        if any(m["id"] not in pred_by_id for m in members):
            invalid += 1
            continue
        rows.append((family, all(bool(pred_by_id[m["id"]]) for m in members)))
    return rows, {"role_scorable_families": len(grouped), "incomplete_or_duplicate_groups": invalid}


def paired_group_delta(left, right, seed, repeats=2000):
    lmap, rmap = dict(left), dict(right)
    keys = sorted(set(lmap) & set(rmap))
    if not keys:
        return {"families": 0, "left_minus_right": None, "left_only_complete": 0,
            "right_only_complete": 0, "family_bootstrap_95pct": None,
            "bootstrap_replicates": 0}
    delta = np.asarray([int(lmap[k]) - int(rmap[k]) for k in keys], dtype=np.float64)
    rng = np.random.default_rng(seed)
    draws = np.asarray([delta[rng.integers(0, len(delta), size=len(delta))].mean()
                        for _ in range(repeats)])
    return {"families": len(keys), "left_minus_right": float(delta.mean()),
        "left_only_complete": int(np.sum((delta > 0))), "right_only_complete": int(np.sum((delta < 0))),
        "family_bootstrap_95pct": [float(np.quantile(draws, .025)), float(np.quantile(draws, .975))],
        "bootstrap_replicates": repeats}


def paired_row_delta(left_rows, right_rows, labels, seed, repeats=2000):
    left = {row["id"]: bool(row["exact_ordered"]) for row in left_rows}
    right = {row["id"]: bool(row["exact_ordered"]) for row in right_rows}
    groups = defaultdict(list)
    repaired = regressed = 0
    for label in labels:
        if not label["role_scorable"]:
            continue
        item_id = label["id"]
        if item_id not in left or item_id not in right:
            continue
        a, b = left[item_id], right[item_id]
        groups[label["family_id"]].append((int(a), int(b)))
        repaired += int(a and not b)
        regressed += int(b and not a)
    if not groups:
        return {"rows": 0, "families": 0, "left_minus_right_pp": None,
            "repaired_rows": 0, "regressed_rows": 0, "family_bootstrap_95pct_pp": None}
    values = list(groups.values())
    delta = np.asarray([sum(a - b for a, b in rows) for rows in values], dtype=np.float64)
    sizes = np.asarray([len(rows) for rows in values], dtype=np.float64)
    point = float(delta.sum() / sizes.sum())
    rng = np.random.default_rng(seed)
    draws = np.empty(repeats, dtype=np.float64)
    for i in range(repeats):
        selected = rng.integers(0, len(values), size=len(values))
        draws[i] = delta[selected].sum() / sizes[selected].sum()
    return {"rows": int(sizes.sum()), "families": len(values),
        "left_minus_right_pp": point * 100.0, "repaired_rows": repaired,
        "regressed_rows": regressed,
        "family_bootstrap_95pct_pp": [float(np.quantile(draws, .025) * 100.0),
            float(np.quantile(draws, .975) * 100.0)], "bootstrap_replicates": repeats}


def paired_group_delta_across_seeds(left_by_seed, right_by_seed, seed, repeats=2000):
    shared = set.intersection(*(set(x) for x in left_by_seed + right_by_seed))
    keys = sorted(shared)
    if not keys:
        return {"families": 0, "mean_seed_effect_pp": None, "family_bootstrap_95pct_pp": None}
    seed_effects = []
    family_delta = np.zeros(len(keys), dtype=np.float64)
    for left, right in zip(left_by_seed, right_by_seed, strict=True):
        values = np.asarray([int(left[k]) - int(right[k]) for k in keys], dtype=np.float64)
        seed_effects.append(float(values.mean() * 100.0))
        family_delta += values / len(left_by_seed)
    rng = np.random.default_rng(seed)
    draws = np.asarray([family_delta[rng.integers(0, len(keys), size=len(keys))].mean()
        for _ in range(repeats)])
    return {"families": len(keys), "seed_specific_effects_pp": seed_effects,
        "mean_seed_effect_pp": float(np.mean(seed_effects)),
        "family_bootstrap_95pct_pp": [float(np.quantile(draws, .025) * 100.0),
            float(np.quantile(draws, .975) * 100.0)], "bootstrap_replicates": repeats}


def paired_row_delta_across_seeds(left_rows_by_seed, right_rows_by_seed, labels_by_seed, seed,
                                  repeats=2000):
    seed_families = []
    for left_rows, right_rows, labels in zip(left_rows_by_seed, right_rows_by_seed,
            labels_by_seed, strict=True):
        left = {row["id"]: bool(row["exact_ordered"]) for row in left_rows}
        right = {row["id"]: bool(row["exact_ordered"]) for row in right_rows}
        grouped = defaultdict(list)
        for label in labels:
            if label["role_scorable"] and label["id"] in left and label["id"] in right:
                grouped[label["family_id"]].append((int(left[label["id"]]), int(right[label["id"]])))
        seed_families.append(grouped)
    keys = sorted(set.intersection(*(set(groups) for groups in seed_families)))
    if not keys:
        return {"families": 0, "mean_seed_effect_pp": None, "family_bootstrap_95pct_pp": None}
    seed_effects = []
    for groups in seed_families:
        numerator = sum(sum(a - b for a, b in groups[k]) for k in keys)
        denominator = sum(len(groups[k]) for k in keys)
        seed_effects.append(100.0 * numerator / denominator)
    rng = np.random.default_rng(seed)
    draws = np.empty(repeats, dtype=np.float64)
    for rep in range(repeats):
        selected = rng.integers(0, len(keys), size=len(keys))
        effects = []
        for groups in seed_families:
            numerator = sum(sum(a - b for a, b in groups[keys[i]]) for i in selected)
            denominator = sum(len(groups[keys[i]]) for i in selected)
            effects.append(100.0 * numerator / denominator)
        draws[rep] = float(np.mean(effects))
    return {"families": len(keys), "seed_specific_effects_pp": seed_effects,
        "mean_seed_effect_pp": float(np.mean(seed_effects)),
        "family_bootstrap_95pct_pp": [float(np.quantile(draws, .025)),
            float(np.quantile(draws, .975))], "bootstrap_replicates": repeats}


def audit_split(block):
    menus = read_jsonl(block["files"]["menu"])
    labels = read_jsonl(block["files"]["labels"])
    sources = read_jsonl(block["files"]["sources"])
    source_map = {row["source_id"]: row for row in sources}
    byte_spans = candidates = menu_errors = source_errors = 0
    gold_span_checks = gold_span_errors = 0
    source_duplicate_ids = len(source_map) != len(sources)
    for menu, label, source in zip(menus, labels, sources, strict=True):
        if menu["id"] != label["id"] or menu["source_row_index"] != label["source_row_index"]:
            menu_errors += 1
        if menu["id"] != source["source_id"] or menu["source_row_index"] != source["source_row_index"]:
            source_errors += 1
        if contains_gold_key(menu):
            menu_errors += 1
        text = source["observation_utf8"]
        if source["observation_sha256"] != menu["source_pin"]["observation_sha256"]:
            source_errors += 1
        if source["query_sha256"] != menu["source_pin"]["query_sha256"]:
            source_errors += 1
        if text is None:
            if menu["candidates"]:
                source_errors += 1
            continue
        data = text.encode("utf-8")
        if hashlib.sha256(data).hexdigest() != source["observation_sha256"]:
            source_errors += 1
        query_data = source["query_utf8"].encode("utf-8")
        if hashlib.sha256(query_data).hexdigest() != source["query_sha256"]:
            source_errors += 1
        if len(menu["candidates"]) > 5:
            menu_errors += 1
        try:
            offsets = token_byte_offsets(text, menu["observation_word_tokens"])
        except ValueError:
            offsets = []
            source_errors += 1
        seen_pairs = set()
        for rank, candidate in enumerate(menu["candidates"], 1):
            candidates += 1
            if candidate["rank"] != rank:
                menu_errors += 1
            if candidate["source_text_sha256"] != source["observation_sha256"]:
                source_errors += 1
            pair_key = tuple(sorted((tuple(candidate["span_1_word_inclusive"]),
                                     tuple(candidate["span_2_word_inclusive"]))))
            if pair_key in seen_pairs:
                menu_errors += 1
            seen_pairs.add(pair_key)
            for field in ("span_1", "span_2"):
                start, end = candidate[f"{field}_byte_half_open"]
                if not (0 <= start < end <= len(data)):
                    source_errors += 1
                    continue
                actual = data[start:end].decode("utf-8")
                if actual != candidate[f"{field}_text"]:
                    source_errors += 1
                byte_spans += 1
            a, b = candidate["span_1_word_inclusive"], candidate["span_2_word_inclusive"]
            if not (a[1] < b[0] or b[1] < a[0]):
                menu_errors += 1
            a_bytes, b_bytes = candidate["span_1_byte_half_open"], candidate["span_2_byte_half_open"]
            if not (a_bytes[1] <= b_bytes[0] or b_bytes[1] <= a_bytes[0]):
                source_errors += 1
            if offsets:
                for span, byte_span in ((a, a_bytes), (b, b_bytes)):
                    if span[0] < 0 or span[1] < span[0] or span[1] >= len(offsets):
                        source_errors += 1
                    elif byte_span != [offsets[span[0]][0], offsets[span[1]][1]]:
                        source_errors += 1
        for field in ("gold_context_span", "gold_entity_span"):
            span = label[field]
            if span is None:
                continue
            gold_span_checks += 1
            try:
                start, end = span
                words = menu["observation_word_tokens"]
                if start < 0 or end < start or end >= len(words):
                    raise ValueError("gold token span out of range")
                target_text = " ".join(words[start:end + 1])
                if not target_text:
                    raise ValueError("empty gold span")
                if not offsets or end >= len(offsets):
                    raise ValueError("gold span has no source-byte mapping")
                byte_start, byte_end = offsets[start][0], offsets[end][1]
                if not data[byte_start:byte_end].decode("utf-8"):
                    raise ValueError("gold source-byte span is empty")
            except (ValueError, TypeError, IndexError):
                gold_span_errors += 1
    return {"rows": len(menus), "candidate_pairs": candidates, "byte_spans_verified": byte_spans,
        "source_errors": source_errors, "menu_contract_errors": menu_errors,
        "gold_sidecar_rows": len(labels), "source_rows": len(sources),
        "source_duplicate_ids": source_duplicate_ids, "gold_token_span_checks": gold_span_checks,
        "gold_token_span_errors": gold_span_errors}


def audit_oof(block):
    menus = read_jsonl(block["files"]["menu"])
    labels = read_jsonl(block["files"]["labels"])
    folds = block["folds"]
    seen = Counter(f for fold in folds for f in fold["heldout_families"])
    labels_by_family = Counter(label["family_id"] for label in labels)
    model_for_family = {f: fold["r4_state_sha256"] for fold in folds for f in fold["heldout_families"]}
    mismatches = sum(menu["r4_state_sha256"] != model_for_family.get(label["family_id"])
                     for menu, label in zip(menus, labels, strict=True))
    heldout_count_mismatches = sum(
        fold["heldout_rows"] != sum(labels_by_family[f] for f in fold["heldout_families"])
        or fold["heldout_source_rows"] != fold["heldout_rows"] for fold in folds)
    fit_partition_mismatches = sum(fold["fit_rows"] + fold["heldout_rows"] != len(labels) for fold in folds)
    return {"fold_count": len(folds), "families": len(seen), "family_held_out_once": all(n == 1 for n in seen.values()),
        "rows": len(labels), "r4_fold_identity_mismatches": mismatches,
        "heldout_rows_per_fold": [fold["heldout_rows"] for fold in folds],
        "heldout_count_mismatches": heldout_count_mismatches,
        "fit_plus_heldout_count_mismatches": fit_partition_mismatches}


def run(result_path: Path, output_path: Path):
    result = json.loads(result_path.read_text(encoding="utf-8"))
    effect = {"dataset_audit": {}, "corrected_orientation_nulls": {}, "four_variant_groups": {},
        "four_variant_group_audits": {}, "row_level_scores": {}}
    integrity = {"result_sha256": sha_file(result_path), "input_manifest": {}, "weights": [],
        "splits": {}, "derived_files": [], "input_shards": [], "analysis_code": [],
        "source_index": {}, "dataset_pin_match": False}
    manifest = result["input_manifest"]
    manifest_path = Path(manifest["path"])
    integrity["input_manifest"] = {"path": str(manifest_path), "sha256": sha_file(manifest_path),
        "matches_result": sha_file(manifest_path) == manifest["sha256"]}
    manifest_data = json.loads(manifest_path.read_text(encoding="utf-8"))
    integrity["dataset_pin_match"] = result["dataset_pins"] == manifest_data["dataset_pins"]
    for shard in manifest_data["dataset_pins"]["feature_shards"]:
        path = Path(shard["path"])
        actual = sha_file(path)
        integrity["input_shards"].append({"shard_id": shard["shard_id"], "path": str(path),
            "expected_bytes": shard["bytes"], "actual_bytes": path.stat().st_size,
            "expected_sha256": shard["sha256"], "actual_sha256": actual,
            "verified": actual == shard["sha256"] and path.stat().st_size == shard["bytes"]})
    for path_text, expected in manifest_data["dataset_pins"]["analysis_code_sha256"].items():
        path = Path(path_text)
        actual = sha_file(path)
        integrity["analysis_code"].append({"path": str(path), "expected_sha256": expected,
            "actual_sha256": actual, "verified": actual == expected})
    run_root = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
    index_path = run_root / "stage0a2r_token_shards/public_token_index.json"
    worker_path = Path("experiments/fpi-00-frozen-plastic-interface-v04/scripts/fpi_v04_risc_worker.py")
    index_hash, worker_hash = sha_file(index_path), sha_file(worker_path)
    integrity["source_index"] = {"index_path": str(index_path), "index_sha256": index_hash,
        "index_verified": index_hash == manifest_data["dataset_pins"]["public_token_index_sha256"],
        "worker_path": str(worker_path.resolve()), "worker_sha256": worker_hash,
        "worker_verified": worker_hash == manifest_data["dataset_pins"]["worker_sha256"]}
    for seed, entry in result["seed_results"].items():
        for tag in ("r4_weight_file",):
            receipt = entry[tag]
            integrity["weights"].append({**receipt, "verified": sha_file(receipt["path"]) == receipt["sha256"]})
        for fold in entry["splits"]["DEV_B_TRAIN"]["folds"]:
            receipt = fold["weight_file"]
            integrity["weights"].append({**receipt, "verified": sha_file(receipt["path"]) == receipt["sha256"]})
        for arm, arm_data in entry["readers"].items():
            receipt = arm_data["weight_file"]
            integrity["weights"].append({**receipt, "verified": sha_file(receipt["path"]) == receipt["sha256"]})
        for split, block in entry["splits"].items():
            expected_split_hash = result["dataset_pins"]["corpus_split_sha256"].get(split)
            if split.startswith("DEV_B_") and block.get("source_split_sha256") != expected_split_hash:
                integrity["splits"][f"{seed}/{split}/split_pin_mismatch"] = True
            for file_key, path_text in block["files"].items():
                path = Path(path_text)
                integrity["derived_files"].append({"seed": seed, "split": split, "kind": file_key,
                    "path": str(path), "bytes": path.stat().st_size, "sha256": sha_file(path)})
            if split == "DEV_B_TRAIN":
                integrity["splits"][f"{seed}/{split}/oof"] = audit_oof(block)
            else:
                integrity["splits"][f"{seed}/{split}"] = audit_split(block)
        for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
            block = entry["splits"][split]
            labels = read_jsonl(block["files"]["labels"])
            menus = read_jsonl(block["files"]["menu"])
            effect["dataset_audit"][f"{seed}/{split}"] = audit_split(block)
            for arm, arm_data in entry["readers"].items():
                ev = arm_data["evaluation"][split]
                key = f"{seed}/{split}/{arm}"
                effect["corrected_orientation_nulls"][key] = {
                    mode: orientation_null(ev["predictions"], labels, menus, mode)
                    for mode in ("within_family", "compatible_construction_stratum",
                        "cross_cluster_slice_rank")}
                predictions = {p["id"]: p["exact_ordered"] for p in ev["predictions"]}
                groups, group_audit = family_complete(predictions, labels)
                effect["four_variant_groups"][key] = groups
                effect["four_variant_group_audits"][key] = group_audit
            base_rows = entry["baseline"][split]["rows"]
            for baseline_key, name in (("native_exact", "native_r4"), ("top1_exact", "menu_top1")):
                pred = {row["id"]: row[baseline_key] for row in base_rows}
                group_key = f"{seed}/{split}/{name}"
                groups, group_audit = family_complete(pred, labels)
                effect["four_variant_groups"][group_key] = groups
                effect["four_variant_group_audits"][group_key] = group_audit
            effect["row_level_scores"][f"{seed}/{split}"] = {
                "role_scorable_rows": sum(bool(label["role_scorable"]) for label in labels),
                "gold_pair_in_top5": sum(bool(label["gold_pair_in_menu"]) for label in labels
                    if label["role_scorable"]),
                "native_r4": entry["baseline"][split]["native_r4"],
                "menu_top1": entry["baseline"][split]["menu_top1_r4_orientation"],
                "readers": {arm: {key: value for key, value in arm_data["evaluation"][split].items()
                    if key not in ("predictions", "permutation_null")}
                    for arm, arm_data in entry["readers"].items()},
                "training_targets": entry["training_targets"]}
    group_deltas = {}
    row_deltas = {}
    for seed, entry in result["seed_results"].items():
        for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
            labels = read_jsonl(entry["splits"][split]["files"]["labels"])
            c_rows = entry["readers"]["independent_C"]["evaluation"][split]["predictions"]
            d_rows = entry["readers"]["joint_D"]["evaluation"][split]["predictions"]
            base_rows = entry["baseline"][split]["rows"]
            native_rows = [{"id": row["id"], "exact_ordered": row["native_exact"]} for row in base_rows]
            top1_rows = [{"id": row["id"], "exact_ordered": row["top1_exact"]} for row in base_rows]
            for left_name, left_rows in (("independent_C", c_rows), ("joint_D", d_rows)):
                for right_name, right_rows in (("native_r4", native_rows), ("menu_top1", top1_rows)):
                    key = f"{seed}/{split}/{left_name}_vs_{right_name}"
                    row_deltas[key] = paired_row_delta(left_rows, right_rows, labels,
                        int(seed) + len(split) + len(left_name) + len(right_name))
            for left, right in (("independent_C", "native_r4"), ("joint_D", "native_r4"),
                                ("independent_C", "menu_top1"), ("joint_D", "menu_top1"),
                                ("joint_D", "independent_C")):
                lkey, rkey = f"{seed}/{split}/{left}", f"{seed}/{split}/{right}"
                group_deltas[f"{seed}/{split}/{left}_vs_{right}"] = paired_group_delta(
                    effect["four_variant_groups"][lkey], effect["four_variant_groups"][rkey],
                    int(seed) + len(split) + len(left))
    across_seed_deltas = {}
    seeds = sorted(result["seed_results"], key=int)
    for split in ("DEV_B_TUNE", "DEV_B_CONFIRM"):
        group_comparisons = (("independent_C", "native_r4"), ("joint_D", "native_r4"),
            ("independent_C", "menu_top1"), ("joint_D", "menu_top1"),
            ("joint_D", "independent_C"))
        for left, right in group_comparisons:
            left_maps = [dict(effect["four_variant_groups"][f"{seed}/{split}/{left}"]) for seed in seeds]
            right_maps = [dict(effect["four_variant_groups"][f"{seed}/{split}/{right}"]) for seed in seeds]
            key = f"{split}/{left}_vs_{right}"
            across_seed_deltas["complete_four_variant/" + key] = paired_group_delta_across_seeds(
                left_maps, right_maps, 99001 + len(key))
        row_comparisons = (("independent_C", "native_r4"), ("joint_D", "native_r4"),
            ("independent_C", "menu_top1"), ("joint_D", "menu_top1"))
        for left, right in row_comparisons:
            left_rows, right_rows, labels_by_seed = [], [], []
            for seed in seeds:
                entry = result["seed_results"][seed]
                left_rows.append(entry["readers"][left]["evaluation"][split]["predictions"])
                if right in ("native_r4", "menu_top1"):
                    key_name = "native_exact" if right == "native_r4" else "top1_exact"
                    right_rows.append([{"id": row["id"], "exact_ordered": row[key_name]}
                        for row in entry["baseline"][split]["rows"]])
                else:
                    right_rows.append(entry["readers"][right]["evaluation"][split]["predictions"])
                labels_by_seed.append(read_jsonl(entry["splits"][split]["files"]["labels"]))
            key = f"{split}/{left}_vs_{right}"
            across_seed_deltas["row_exact/" + key] = paired_row_delta_across_seeds(
                left_rows, right_rows, labels_by_seed, 99203 + len(key))
    original_training_targets = {seed: result["seed_results"][seed]["training_targets"]
        for seed in result["seed_results"]}
    split_pass = all(not key.endswith("split_pin_mismatch") and
        (value.get("source_errors", 0) == 0 and value.get("menu_contract_errors", 0) == 0
            and value.get("gold_token_span_errors", 0) == 0
            and not value.get("source_duplicate_ids", False)
            and not value.get("row_count_mismatch", False)
            if "source_errors" in value else value.get("family_held_out_once", False)
                and value.get("r4_fold_identity_mismatches", -1) == 0
                and value.get("heldout_count_mismatches", -1) == 0
                and value.get("fit_plus_heldout_count_mismatches", -1) == 0)
        for key, value in integrity["splits"].items())
    integrity["audit_pass"] = bool(integrity["input_manifest"]["matches_result"]
        and integrity["dataset_pin_match"] and all(x["verified"] for x in integrity["weights"])
        and all(x["verified"] for x in integrity["input_shards"])
        and all(x["verified"] for x in integrity["analysis_code"])
        and integrity["source_index"]["index_verified"] and integrity["source_index"]["worker_verified"]
        and split_pass)
    output = {"identity": "FPI_BINDING_SECOND_PASS_DEV_V03_RESCORE_V03",
        "classification": "opened_development_rescore_no_model_changes",
        "original_result": str(result_path), "integrity": integrity,
        "rescore_script_sha256": sha_file(Path(__file__).resolve()),
        "corrections": ["Original orientation null conditioned on role_variant and was degenerate; do not interpret it.",
            "Family- and cluster-preserving nulls have no permutable orientation groups on this dataset; report them as non-identifiable, not as successful null tests.",
            "The coarse slice/rank null shuffles orientation across clusters and is only a broad shortcut diagnostic.",
            "Source-byte validity and semantic correctness remain separate.",
            "OOF training menus used family-held-out models with normalization fit inside each fold."],
        "corrected_orientation_nulls": effect["corrected_orientation_nulls"],
        "dataset_audit": effect["dataset_audit"],
        "four_variant_group_membership": {k: {"families": len(v), "all_four_correct": sum(bool(x[1]) for x in v)}
            for k, v in effect["four_variant_groups"].items()},
        "four_variant_group_audits": effect["four_variant_group_audits"],
        "row_level_scores": effect["row_level_scores"],
        "paired_row_level_deltas": row_deltas,
        "paired_four_variant_group_deltas": group_deltas,
        "paired_two_seed_cluster_deltas": across_seed_deltas,
        "training_target_counts": original_training_targets,
        "configuration_erratum": "The v03 configuration lists ROLE_DELETION_CTRL under training_unresolved, but both fitted seeds have exactly 552 training rows and target counts {0:320, 1:160, 10:72}; unresolved training labels were NO_OBSERVATION:48 and REPEATED_ID:24. ROLE_DELETION_CTRL appears only among the 24 CONFIRM unresolved cases per seed and was not a training target."}
    with output_path.open("x", encoding="utf-8") as f:
        json.dump(output, f, indent=2, ensure_ascii=False)
        f.write("\n")
    return output


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("result", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print(json.dumps(run(args.result, args.output), indent=2, ensure_ascii=False))
