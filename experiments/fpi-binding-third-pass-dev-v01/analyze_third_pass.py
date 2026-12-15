"""Summary, paired family bootstrap, and transformation anatomy for third pass."""
from __future__ import annotations

from collections import Counter, defaultdict
import json
from pathlib import Path

import numpy as np

RUN = Path("D:/codex-runs/fpi-binding-third-pass-dev-v01")
V03 = Path("D:/codex-runs/fpi-binding-transfer-dev-v03")
RES = RUN / "THIRD-PASS-MATCHED-RESULTS-V01-ATTEMPT03.json"
DIAG = RUN / "V03-DIAGNOSTICS-V01.json"
INTERVENTIONS = RUN / "RELATIONAL-INTERVENTIONS-V01.json"
SEEDS = ("20261202", "20261203")
LEGACY = ("R4", "Top1", "C", "D")
NEW = ("E0", "E1", "E2", "E3")
ARMS = LEGACY + NEW
BOOTSTRAPS = 10_000


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def transformed_edge(base_pair, child_pair, base_raw, child_raw):
    if base_pair is None or child_pair is None:
        return "unscorable_abstain"
    mapping = {base_raw["obs_ctx_str"]: child_raw["obs_ctx_str"],
        base_raw["obs_ent_str"]: child_raw["obs_ent_str"]}
    if len(mapping) != 2 or len(set(mapping.values())) != 2:
        return "unscorable_noninjective_mapping"
    child_text = child_raw.get("observation_text") or ""
    mapped = []
    for name in base_pair:
        value = mapping.get(name, name)
        if value not in (child_raw["obs_ctx_str"], child_raw["obs_ent_str"]) and value not in child_text:
            return "unscorable_partial_mapping"
        mapped.append(value)
    equivariant = tuple(mapped) == tuple(child_pair)
    base_correct = tuple(base_pair) == (base_raw["obs_ctx_str"], base_raw["obs_ent_str"])
    child_correct = tuple(child_pair) == (child_raw["obs_ctx_str"], child_raw["obs_ent_str"])
    if base_correct and child_correct and equivariant:
        return "correct_and_equivariant"
    if base_correct and child_correct:
        return "both_correct_but_not_equivariant"
    if equivariant:
        return "incorrect_but_equivariant"
    return "incorrect_and_not_equivariant"


def get_family_data(diagnostics, results):
    per_seed = {}
    raw_clusters = {}
    for seed in SEEDS:
        rows = diagnostics["splits"][f"{seed}/DEV_B_CONFIRM"]["row_records"]
        new_predictions = {arm: {r["id"]: r for r in results["results"][f"{seed}/{arm}/DEV_B_CONFIRM"]["predictions"]}
            for arm in NEW}
        data = {arm: defaultdict(list) for arm in ARMS}
        labels = {}
        for row in rows:
            if not row["role_scorable"]:
                continue
            family, item_id = row["family_id"], row["id"]
            raw_clusters[family] = row["raw"]["cluster_id"]
            labels.setdefault(family, []).append(row["role_variant"])
            for arm in LEGACY:
                data[arm][family].append(bool(row["prediction_correct"][arm]))
            for arm in NEW:
                pred = new_predictions[arm][item_id]
                data[arm][family].append(bool(pred["exact_ordered"]))
        per_seed[seed] = data
    complete = sorted(f for f in per_seed[SEEDS[0]]["R4"]
        if len(per_seed[SEEDS[0]]["R4"][f]) == 4)
    all_families = sorted(per_seed[SEEDS[0]]["R4"])
    return per_seed, raw_clusters, all_families, complete


def rate_for(family_data, selected, arm, metric):
    numer, denom = 0, 0
    for family in selected:
        values = family_data[arm].get(family, [])
        if metric == "row_exact":
            numer += sum(values)
            denom += len(values)
        else:
            if len(values) == 4:
                numer += int(all(values))
                denom += 1
    return numer / max(1, denom)


def bootstrap_weights(clusters, families, seed):
    cluster_to_indices = defaultdict(list)
    family_index = {family: i for i, family in enumerate(families)}
    for family in families:
        cluster_to_indices[clusters[family]].append(family_index[family])
    cluster_ids = sorted(cluster_to_indices)
    rng = np.random.default_rng(seed)
    weights = np.zeros((BOOTSTRAPS, len(families)), dtype=np.float32)
    for rep in range(BOOTSTRAPS):
        for cluster in rng.choice(cluster_ids, size=len(cluster_ids), replace=True):
            pool = cluster_to_indices[cluster]
            draw = rng.choice(pool, size=len(pool), replace=True)
            weights[rep] += np.bincount(draw, minlength=len(families))
    return weights, len(cluster_ids)


def paired_cluster_bootstrap(data, clusters, families, treated, control, metric, weights, n_clusters):
    family_index = {family: i for i, family in enumerate(families)}
    seed_effects, bootstrap_effects = [], []
    for s in SEEDS:
        t_num, c_num, den = [], [], []
        for family in families:
            i = family_index[family]
            t_values = data[s][treated].get(family, [])
            c_values = data[s][control].get(family, [])
            if metric == "row_exact":
                t_num.append(sum(t_values)); c_num.append(sum(c_values)); den.append(len(c_values))
            else:
                t_num.append(int(len(t_values) == 4 and all(t_values)))
                c_num.append(int(len(c_values) == 4 and all(c_values))); den.append(1)
        t_num, c_num, den = (np.asarray(x, dtype=np.float64) for x in (t_num, c_num, den))
        point_t = t_num.sum() / max(1, den.sum())
        point_c = c_num.sum() / max(1, den.sum())
        seed_effects.append(point_t - point_c)
        denom_boot = weights @ den
        t_rate = (weights @ t_num) / np.maximum(denom_boot, 1)
        c_rate = (weights @ c_num) / np.maximum(denom_boot, 1)
        bootstrap_effects.append(t_rate - c_rate)
    point = float(np.mean(seed_effects))
    samples = np.mean(np.stack(bootstrap_effects), axis=0)
    return {"metric": metric, "treated": treated, "control": control,
        "mean_seed_specific_paired_effect_pp": 100 * point,
        "seed_specific_effects_pp": {s: 100 * seed_effects[i] for i, s in enumerate(SEEDS)},
        "family_and_construction_cluster_bootstrap_95pct_pp":
            [100 * float(x) for x in np.percentile(samples, [2.5, 97.5])],
        "bootstrap_replicates": BOOTSTRAPS, "construction_clusters": n_clusters,
        "families_in_resample_frame": len(families),
        "resampling": "sample construction clusters with replacement, then families within each sampled cluster; carry both seeds and all family rows together"}


def summary_for(results, diagnostics, interventions):
    summaries = {}
    for seed in SEEDS:
        for arm in ARMS:
            if arm in LEGACY:
                q = diagnostics["splits"][f"{seed}/DEV_B_CONFIRM"]
                summary = {"rows_correct": q["totals"][arm]["correct"],
                    "rows_denominator": q["totals"][arm]["denominator"],
                    "complete_families_correct": q["complete_group_distributions"][arm]["all_four_correct"],
                    "complete_families_denominator": q["complete_group_distributions"][arm]["complete_four_variant_families"]}
            else:
                r = results["results"][f"{seed}/{arm}/DEV_B_CONFIRM"]
                summary = {"rows_correct": r["ordered_address"]["correct"],
                    "rows_denominator": r["ordered_address"]["denominator"],
                    "complete_families_correct": r["complete_families_correct"],
                    "complete_families_denominator": r["complete_four_variant_families"],
                    "pair_selection_correct": r["pair_selection"]["correct"],
                    "pair_selection_denominator": r["pair_selection"]["denominator"],
                    "orientation_correct_given_pair": r["pair_selection"]["conditional_orientation_correct"],
                    "orientation_denominator": r["pair_selection"]["conditional_orientation_denominator"],
                    "full_record_correct": r["full_record_correct"],
                    "full_record_denominator": r["full_record_denominator"],
                    "unresolved": r["unresolved"],
                    "calibration": {"log_loss": r["multiclass_log_loss"],
                        "log_loss_denominator": r["multiclass_score_denominator"],
                        "unavailable_target_rows": r["unavailable_target_rows"],
                        "brier": r["multiclass_brier"], "top_label_ece": r["top_label_ece"]}}
            summaries[f"{seed}/{arm}"] = summary
    for key, vals in summaries.items():
        vals["row_rate"] = vals["rows_correct"] / vals["rows_denominator"]
        vals["complete_family_rate"] = vals["complete_families_correct"] / vals["complete_families_denominator"]
    family_data, clusters, all_families, complete = get_family_data(diagnostics, results)
    comparisons = []
    comparison_pairs = [("E0", "R4"), ("E1", "R4"), ("E2", "R4"), ("E3", "R4"),
        ("E0", "C"), ("E0", "D"), ("E1", "E0"), ("E2", "E1"), ("E3", "E2")]
    row_weights, row_clusters = bootstrap_weights(clusters, all_families, 20261202)
    group_weights, group_clusters = bootstrap_weights(clusters, complete, 20261203)
    for candidate, reference in comparison_pairs:
        comparisons.append(paired_cluster_bootstrap(family_data, clusters, all_families,
            candidate, reference, "row_exact", row_weights, row_clusters))
        comparisons.append(paired_cluster_bootstrap(family_data, clusters, complete,
            candidate, reference, "complete_family", group_weights, group_clusters))
    return summaries, comparisons, family_data, clusters, all_families, complete


def transformations(diagnostics, results):
    out = {}
    for seed in SEEDS:
        rows = diagnostics["splits"][f"{seed}/DEV_B_CONFIRM"]["row_records"]
        new_pred = {arm: {r["id"]: r for r in results["results"][f"{seed}/{arm}/DEV_B_CONFIRM"]["predictions"]}
            for arm in NEW}
        by_family = defaultdict(dict)
        for row in rows:
            if row["role_scorable"]:
                by_family[row["family_id"]][row["role_variant"]] = row
        totals = {arm: Counter() for arm in ARMS}
        fam_n = 0
        for variants in by_family.values():
            if set(variants) != {"MATCH", "SWAP", "MISMATCH_CTX", "MISMATCH_ENT"}:
                continue
            fam_n += 1
            base = variants["MATCH"]
            for variant in ("SWAP", "MISMATCH_CTX", "MISMATCH_ENT"):
                child = variants[variant]
                for arm in ARMS:
                    if arm in NEW:
                        bp = new_pred[arm][base["id"]]["predicted_pair"]
                        cp = new_pred[arm][child["id"]]["predicted_pair"]
                    else:
                        bp = base["prediction_pairs"][arm]
                        cp = child["prediction_pairs"][arm]
                    bp = tuple(bp) if bp is not None else None
                    cp = tuple(cp) if cp is not None else None
                    category = transformed_edge(bp, cp, base["raw"], child["raw"])
                    totals[arm][f"{variant}/{category}"] += 1
        out[seed] = {"complete_families": fam_n,
            "per_reader": {arm: {"edges": sum(c.values()), "counts": dict(c),
                "correct_and_equivariant": sum(v for k, v in c.items() if k.endswith("/correct_and_equivariant")),
                "equivariant_any_correctness": sum(v for k, v in c.items() if k.endswith("/correct_and_equivariant") or k.endswith("/incorrect_but_equivariant"))}
                for arm, c in totals.items()}}
    return out


def main():
    results, diagnostics = load(RES), load(DIAG)
    interventions = load(INTERVENTIONS)
    summaries, comparisons, family_data, clusters, all_families, complete = summary_for(results, diagnostics, interventions)
    out = {"identity": "FPI_BINDING_THIRD_PASS_ANALYSIS_V01",
        "classification": "opened V04 development analysis only",
        "primary_endpoint_summaries": summaries,
        "paired_comparisons": comparisons,
        "transformation_consistency": transformations(diagnostics, results),
        "family_frame": {"role_scorable_family_count": len(all_families),
            "complete_four_variant_families": len(complete),
            "role_scorable_rows_in_complete_families": sum(len(family_data[SEEDS[0]]["R4"][f]) for f in complete),
            "role_scorable_rows_outside_complete_families": sum(len(family_data[SEEDS[0]]["R4"][f]) for f in all_families if f not in complete),
            "incomplete_family_count": len(all_families) - len(complete),
            "construction_cluster_counts": dict(Counter(clusters[f] for f in all_families))},
        "limitations": ["CONFIRM is previously opened V04 development material, not fresh qualification.",
            "The family-cluster interval has only five construction clusters and two model seeds; interpret it as bounded uncertainty, not population-wide certainty.",
            "Sixteen of 556 role-scorable CONFIRM rows have the gold pair outside the fixed five-candidate menu; they count as errors in exact binding but are omitted from proper multiclass loss/Brier because no target class exists.",
            "Oracle union and interventions are analytical diagnostics only; no gold-dependent routing is used."]}
    path = RUN / "THIRD-PASS-ANALYSIS-V01-ATTEMPT03.json"
    with path.open("x", encoding="utf-8") as stream:
        json.dump(out, stream, indent=2, ensure_ascii=False)
        stream.write("\n")
    print(json.dumps({"path": str(path), "row_families": out["family_frame"],
        "intervals": [x for x in comparisons if x["metric"] == "complete_family" and x["control"] in ("R4", "C", "D", "E0", "E1", "E2", "E3")],
        "transformation": out["transformation_consistency"]}, indent=2))


if __name__ == "__main__":
    main()
