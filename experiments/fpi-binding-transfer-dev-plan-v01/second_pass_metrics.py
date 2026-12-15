"""Family-aware FPI second-pass development metrics."""
from collections import Counter, defaultdict

import numpy as np


def family_summary(preds, labels):
    groups = defaultdict(list)
    for pred, label in zip(preds, labels, strict=True):
        if label["role_scorable"]:
            groups[label["family_id"]].append((pred["exact_ordered"], label["role_variant"]))
    target = {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}
    families = [rows for rows in groups.values() if {name for _, name in rows} == target]
    return {"four_variant_families": len(families),
        "all_four_ordered_correct": sum(all(ok for ok, _ in rows) for rows in families),
        "family_exact_counts": dict(Counter(sum(ok for ok, _ in rows) for rows in families))}


def permutation_null(pred_labels, true_labels, rows, repeats=1000, seed=44017):
    eligible = [i for i, label in enumerate(true_labels)
                if label["role_scorable"] and label["gold_ordered_label"] is not None]
    groups = defaultdict(list)
    for i in eligible:
        row, label = rows[i], true_labels[i]
        key = (row["slice"], row["cluster_id"],
               row["role_variant"] in ("MATCH", "SWAP"), label["gold_pair_rank"])
        groups[key].append(i)
    movable = [indices for indices in groups.values() if len(indices) > 1]
    observed = sum(pred_labels[i] == true_labels[i]["gold_ordered_label"] for i in eligible)
    rng = np.random.default_rng(seed)
    null = np.zeros(repeats, dtype=np.int32)
    for rep in range(repeats):
        targets = {i: true_labels[i]["gold_ordered_label"] for i in eligible}
        for indices in movable:
            directions = [targets[i] % 2 for i in indices]
            rng.shuffle(directions)
            for i, direction in zip(indices, directions, strict=True):
                targets[i] = (targets[i] // 2) * 2 + int(direction)
        null[rep] = sum(pred_labels[i] == targets[i] for i in eligible)
    return {"compatible_strata": len(groups), "permutable_strata": len(movable),
        "eligible": len(eligible), "observed_correct": int(observed),
        "null_mean_correct": float(null.mean()), "null_95pct": float(np.quantile(null, .95)),
        "empirical_upper_tail_p": float((1 + np.sum(null >= observed)) / (repeats + 1)),
        "permutations": repeats,
        "limitation": "Orientation labels are shuffled within fixed family, variant, and pair-rank strata; diagnostic null only."}


def paired_family_comparison(arm_eval, baseline, labels, baseline_key, seed):
    arm = {row["id"]: row for row in arm_eval["predictions"]}
    base = {row["id"]: row for row in baseline["rows"]}
    eligible = [label for label in labels if label["role_scorable"]
                and label["id"] in arm and label["id"] in base]
    groups = defaultdict(list)
    repaired = regressed = 0
    for label in eligible:
        a = bool(arm[label["id"]]["exact_ordered"])
        b = bool(base[label["id"]][baseline_key])
        groups[label["family_id"]].append((int(a), int(b)))
        repaired += int(a and not b)
        regressed += int(b and not a)
    values = list(groups.values())
    delta = [sum(a - b for a, b in rows) for rows in values]
    sizes = [len(rows) for rows in values]
    point = sum(delta) / max(1, sum(sizes))
    rng = np.random.default_rng(seed)
    draws = np.zeros(2000, dtype=np.float64)
    for i in range(len(draws)):
        chosen = rng.integers(0, len(values), size=len(values))
        den = sum(sizes[j] for j in chosen)
        draws[i] = sum(delta[j] for j in chosen) / max(1, den)
    return {"paired_rows": len(eligible), "families": len(values), "arm_minus_baseline": point,
        "family_cluster_bootstrap_95pct": [float(np.quantile(draws, .025)), float(np.quantile(draws, .975))],
        "repaired_rows": repaired, "regressed_rows": regressed,
        "baseline": baseline_key, "bootstrap_replicates": len(draws)}
