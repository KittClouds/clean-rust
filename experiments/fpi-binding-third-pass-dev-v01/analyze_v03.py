"""Family, transformation, reader-complementarity, and menu analysis for opened V03."""
from __future__ import annotations

import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path

RUN = Path("D:/codex-runs/fpi-binding-transfer-dev-v03")
V04 = Path("D:/codex-runs/fpi-00-frozen-plastic-interface-v04")
VARIANTS = {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}


def read_json(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def read_jsonl(path: Path):
    return [json.loads(line) for line in path.read_text(encoding="utf-8").splitlines() if line]


def native_pair(menu):
    native = menu["native_r4"]
    if not native["observed_valid_pair"]:
        return None
    return (native["observed_context_text"], native["observed_entity_text"])


def menu_top1_pair(menu):
    if not menu["candidates"]:
        return None
    candidate = menu["candidates"][0]
    a, b = candidate["span_1_token_text"], candidate["span_2_token_text"]
    return (a, b) if candidate["initial_context_span"] == 1 else (b, a)


def reader_pair(menu, prediction):
    cls = int(prediction["class"])
    if cls == 10:
        return None
    rank, orientation = cls // 2 + 1, cls % 2
    candidate = next((c for c in menu["candidates"] if c["rank"] == rank), None)
    if candidate is None:
        return None
    a, b = candidate["span_1_token_text"], candidate["span_2_token_text"]
    return (a, b) if orientation == 0 else (b, a)


def candidate_decomposition(menu, label):
    if not label["role_scorable"]:
        return None
    gold_a, gold_b = tuple(label["gold_context_span"]), tuple(label["gold_entity_span"])
    endpoints = []
    pairs = []
    for candidate in menu["candidates"]:
        a = tuple(candidate["span_1_word_inclusive"])
        b = tuple(candidate["span_2_word_inclusive"])
        endpoints.extend((a, b))
        pairs.append(tuple(sorted((a, b))))
    pair_in_menu = tuple(sorted((gold_a, gold_b))) in pairs
    return {
        "gold_context_operand_present": gold_a in endpoints,
        "gold_entity_operand_present": gold_b in endpoints,
        "both_operands_present": gold_a in endpoints and gold_b in endpoints,
        "gold_unordered_pair_in_menu": pair_in_menu,
        "both_orientations_available": pair_in_menu,
        "gold_pair_global_rank": label["gold_pair_rank"],
        "candidate_count": len(menu["candidates"]),
    }


def reader_pair_metrics(menu, label, prediction):
    if not label["role_scorable"]:
        return {"committed": int(int(prediction["class"]) != 10), "exact": None,
            "pair_correct": None, "orientation_correct_given_pair": None}
    cls = int(prediction["class"])
    if cls == 10:
        return {"committed": 0, "exact": 0, "pair_correct": 0,
            "orientation_correct_given_pair": None}
    rank, orientation = cls // 2 + 1, cls % 2
    candidate = next((c for c in menu["candidates"] if c["rank"] == rank), None)
    if candidate is None:
        return {"committed": 1, "exact": 0, "pair_correct": 0,
            "orientation_correct_given_pair": None}
    selected = (tuple(candidate["span_1_word_inclusive"]), tuple(candidate["span_2_word_inclusive"]))
    gold_ctx, gold_ent = tuple(label["gold_context_span"]), tuple(label["gold_entity_span"])
    pair_ok = set(selected) == {gold_ctx, gold_ent}
    if pair_ok:
        # orientation 0 assigns menu span 1 to context; orientation 1 reverses it.
        expected = 0 if selected[0] == gold_ctx else 1
        orient_ok = orientation == expected
    else:
        orient_ok = None
    return {"committed": 1, "exact": int(pair_ok and orient_ok),
        "pair_correct": int(pair_ok), "orientation_correct_given_pair": orient_ok,
        "selected_rank": rank, "gold_rank": label["gold_pair_rank"]}


def family_distribution(rows, correctness, key):
    groups = defaultdict(list)
    for row in rows:
        if row["role_scorable"]:
            groups[row["family_id"]].append((row["role_variant"], bool(correctness[row["id"]])))
    complete = {family: values for family, values in groups.items()
        if len(values) == 4 and {v for v, _ in values} == VARIANTS}
    dist = Counter(sum(int(ok) for _, ok in values) for values in complete.values())
    incomplete = {family: [(variant, ok) for variant, ok in values]
        for family, values in groups.items() if family not in complete}
    return {"name": key, "role_scorable_families": len(groups),
        "complete_four_variant_families": len(complete),
        "complete_group_correct_count_distribution": {str(i): dist.get(i, 0) for i in range(5)},
        "all_four_correct": dist.get(4, 0), "incomplete_family_count": len(incomplete),
        "incomplete_role_rows": sum(len(v) for v in incomplete.values()),
        "incomplete_family_details": {k: v for k, v in incomplete.items()}}


def transform_edge(base_pred, child_pred, base_raw, child_raw):
    if base_pred is None or child_pred is None:
        return "unscorable_abstain"
    mapping = {base_raw["obs_ctx_str"]: child_raw["obs_ctx_str"],
        base_raw["obs_ent_str"]: child_raw["obs_ent_str"]}
    if len(mapping) != 2 or len(set(mapping.values())) != 2:
        return "unscorable_noninjective_mapping"
    if base_pred[0] not in mapping or base_pred[1] not in mapping:
        return "unscorable_partial_mapping"
    equivariant = (mapping[base_pred[0]], mapping[base_pred[1]]) == child_pred
    base_correct = base_pred == (base_raw["obs_ctx_str"], base_raw["obs_ent_str"])
    child_correct = child_pred == (child_raw["obs_ctx_str"], child_raw["obs_ent_str"])
    if base_correct and child_correct and equivariant:
        return "correct_and_equivariant"
    if base_correct and child_correct:
        return "both_correct_but_not_equivariant"
    if equivariant:
        return "incorrect_but_equivariant"
    return "incorrect_and_not_equivariant"


def analyze_split(result, seed, split):
    entry = result["seed_results"][seed]
    block = entry["splits"][split]
    menus = read_jsonl(Path(block["files"]["menu"]))
    labels = read_jsonl(Path(block["files"]["labels"]))
    raw_path = V04 / "stage0a2r_corpus" / f"{split.lower()}.jsonl"
    raw_rows = read_jsonl(raw_path)
    raw_by_id = {row["prompt_id"]: row for row in raw_rows}
    menu_by_id = {row["id"]: row for row in menus}
    label_by_id = {row["id"]: row for row in labels}
    base_rows = {row["id"]: row for row in entry["baseline"][split]["rows"]}
    prediction_by_arm = {arm: {p["id"]: p for p in data["evaluation"][split]["predictions"]}
        for arm, data in entry["readers"].items()}
    row_records = []
    menu_counts = Counter()
    for label in labels:
        item_id = label["id"]
        menu, raw = menu_by_id[item_id], raw_by_id[item_id]
        if label["role_scorable"]:
            decomp = candidate_decomposition(menu, label)
            for k in ("gold_context_operand_present", "gold_entity_operand_present",
                "both_operands_present", "gold_unordered_pair_in_menu"):
                menu_counts[k] += int(decomp[k])
            menu_counts["rows"] += 1
            for arm in ("independent_C", "joint_D"):
                pm = reader_pair_metrics(menu, label, prediction_by_arm[arm][item_id])
                for metric in ("committed", "exact", "pair_correct"):
                    menu_counts[f"{arm}_{metric}"] += pm[metric]
                if pm["orientation_correct_given_pair"] is not None:
                    menu_counts[f"{arm}_orientation_conditional_den"] += 1
                    menu_counts[f"{arm}_orientation_conditional_correct"] += int(pm["orientation_correct_given_pair"])
        else:
            decomp = None
        # The native baseline stores role-scorable rows only; unresolved cases
        # remain in the proposal predictions for the false-resolution audit.
        baseline_row = base_rows.get(item_id)
        prediction_rows = {
            "R4": bool(baseline_row["native_exact"]) if baseline_row and label["role_scorable"] else None,
            "Top1": bool(baseline_row["top1_exact"]) if baseline_row and label["role_scorable"] else None,
            "C": bool(prediction_by_arm["independent_C"][item_id]["exact_ordered"]) if label["role_scorable"] else None,
            "D": bool(prediction_by_arm["joint_D"][item_id]["exact_ordered"]) if label["role_scorable"] else None,
        }
        row_records.append({"id": item_id, "family_id": label["family_id"],
            "role_variant": label["role_variant"], "role_scorable": bool(label["role_scorable"]),
            "unresolved_kind": label["unresolved_kind"], "gold_class": label["gold_ordered_label"],
            "gold_pair_rank": label["gold_pair_rank"], "candidate": decomp,
            "prediction_correct": prediction_rows,
            "prediction_pairs": {
                "R4": native_pair(menu), "Top1": menu_top1_pair(menu),
                "C": reader_pair(menu, prediction_by_arm["independent_C"][item_id]),
                "D": reader_pair(menu, prediction_by_arm["joint_D"][item_id]),
            },
            "full_record": {
                "R4": bool(menu["native_r4"]["observed_valid_pair"] and
                    baseline_row["native_exact"]) if baseline_row and label["role_scorable"] else None,
                "C": bool(prediction_by_arm["independent_C"][item_id]["full_record_exact"]) if label["role_scorable"] else None,
                "D": bool(prediction_by_arm["joint_D"][item_id]["full_record_exact"]) if label["role_scorable"] else None,
            },
            "raw": raw})

    role_rows = [r for r in row_records if r["role_scorable"]]
    correctness = {name: {r["id"]: bool(r["prediction_correct"][name]) for r in role_rows}
        for name in ("R4", "Top1", "C", "D")}
    group_dist = {name: family_distribution(labels, correctness[name], name)
        for name in ("R4", "Top1", "C", "D")}
    patterns = Counter("".join(str(int(r["prediction_correct"][k])) for k in ("R4", "C", "D"))
        for r in role_rows)
    complementarity = {"rows": len(role_rows), "R4_C_D_pattern_order": ["R4", "C", "D"],
        "patterns": dict(sorted(patterns.items())),
        "oracle_union_R4_C_D": sum(any(r["prediction_correct"][k] for k in ("R4", "C", "D")) for r in role_rows),
        "all_three_correct": patterns.get("111", 0),
        "all_three_wrong": patterns.get("000", 0)}

    # The four variants are direct, constructed counterfactual transformations.
    family_rows = defaultdict(dict)
    for row in row_records:
        if row["role_scorable"] and row["role_variant"] in VARIANTS:
            family_rows[row["family_id"]][row["role_variant"]] = row
    transformation = {}
    transition_totals = {name: Counter() for name in ("R4", "Top1", "C", "D")}
    eligible_families = 0
    for family, variants in family_rows.items():
        if set(variants) != VARIANTS:
            continue
        eligible_families += 1
        base = variants["MATCH"]
        for variant in ("SWAP", "MISMATCH_CTX", "MISMATCH_ENT"):
            child = variants[variant]
            for reader in ("R4", "Top1", "C", "D"):
                category = transform_edge(base["prediction_pairs"][reader],
                    child["prediction_pairs"][reader], base["raw"], child["raw"])
                transition_totals[reader][f"{variant}/{category}"] += 1
    transformation = {reader: {"edges": sum(counter.values()), "counts": dict(counter),
        "categories": ["correct_and_equivariant", "both_correct_but_not_equivariant",
            "incorrect_but_equivariant", "incorrect_and_not_equivariant",
            "unscorable_abstain", "unscorable_partial_mapping", "unscorable_noninjective_mapping"]}
        for reader, counter in transition_totals.items()}

    unresolved = {}
    for arm in ("independent_C", "joint_D"):
        by_kind = defaultdict(Counter)
        predictions = prediction_by_arm[arm]
        for label in labels:
            if label["unresolved_target"]:
                kind = label["unresolved_kind"] or "UNSPECIFIED"
                abstained = bool(predictions[label["id"]]["abstained"])
                by_kind[kind]["n"] += 1
                by_kind[kind]["correct_abstain"] += int(abstained)
                by_kind[kind]["false_resolution"] += int(not abstained)
        unresolved[arm] = {kind: dict(counts) for kind, counts in by_kind.items()}

    totals = {name: {"correct": sum(bool(r["prediction_correct"][name]) for r in role_rows),
        "denominator": len(role_rows), "full_record_correct": sum(bool(r["full_record"].get(name, False)) for r in role_rows)}
        for name in ("R4", "Top1", "C", "D")}
    return {"seed": seed, "split": split, "row_counts": {
        "all": len(row_records), "role_scorable": len(role_rows),
        "unresolved": len(row_records) - len(role_rows),
        "family_rows_in_complete_groups": eligible_families * 4,
        "role_scorable_rows_outside_complete_groups": len(role_rows) - eligible_families * 4,
    }, "totals": totals, "complete_group_distributions": group_dist,
        "menu_decomposition": dict(menu_counts), "reader_complementarity": complementarity,
        "transformation_consistency": {"complete_families": eligible_families,
            "per_reader": transformation}, "unresolved": unresolved,
        "row_records": row_records}


def main(output_path: Path):
    result = read_json(RUN / "second-pass-v03.json")
    reports = {}
    for seed in sorted(result["seed_results"], key=int):
        reports[f"{seed}/DEV_B_TUNE"] = analyze_split(result, seed, "DEV_B_TUNE")
        reports[f"{seed}/DEV_B_CONFIRM"] = analyze_split(result, seed, "DEV_B_CONFIRM")
    payload = {"identity": "FPI_BINDING_THIRD_PASS_DEV_V01_V03_DIAGNOSTICS",
        "classification": "opened_development_analysis_no_fit", "splits": reports,
        "limitations": ["CONFIRM is opened V04 development evidence.",
            "Two model seeds do not estimate training-run variability.",
            "Transformation mappings are construction-derived from pinned TRAIN/TUNE/CONFIRM records.",
            "The analysis does not grant gold-dependent routing or operational use."]}
    output_path.parent.mkdir(parents=True, exist_ok=True)
    with output_path.open("x", encoding="utf-8") as f:
        json.dump(payload, f, indent=2, ensure_ascii=False)
        f.write("\n")
    return payload


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    main(args.output)
