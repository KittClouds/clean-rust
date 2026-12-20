"""DEV-only topology calibration plus held-out selector diagnostics."""
from __future__ import annotations

import json
import math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RUN = ROOT / "results/gf05-native-fresh-v01-a005"
GRAPH = json.loads((RUN / "GF05-STRUCTURAL-REPAIR-RAW-V01.json").read_text())


def fit_line(rows: list[dict], feature: str, target: str) -> tuple[float, float]:
    xs = [float(r[feature]) for r in rows]
    ys = [float(r[target]) for r in rows]
    xm = sum(xs) / len(xs)
    ym = sum(ys) / len(ys)
    denom = sum((x - xm) ** 2 for x in xs)
    slope = 0.0 if denom == 0 else sum((x - xm) * (y - ym) for x, y in zip(xs, ys)) / denom
    return ym - slope * xm, slope


def errors(rows: list[dict], feature: str, target: str, model: tuple[float, float]) -> dict:
    intercept, slope = model
    residuals = [float(r[target]) - (intercept + slope * float(r[feature])) for r in rows]
    return {
        "n": len(rows),
        "mae": sum(abs(x) for x in residuals) / max(1, len(residuals)),
        "rmse": math.sqrt(sum(x * x for x in residuals) / max(1, len(residuals))),
    }


checks = GRAPH["checks"]
dev = [r for r in checks if r["role"] == "DEV"]
features = {
    "edit_count_constant_one": lambda r: 1,
    "ancestor_rows": lambda r: r["ancestor_rows"],
    "ancestor_times_descendant_pairs": lambda r: r["affected_region_pairs"],
    "tight_rows": lambda r: r["tight_rows"],
    "graph_density_ppm": lambda r: r["graph_density_ppm"],
}
for row in checks:
    for name, derive in features.items():
        row[name] = derive(row)

topology = {}
for name, _ in features.items():
    model = fit_line(dev, name, "actual_changed_rows")
    topology[name] = {
        "train_population": "DEV only",
        "intercept": model[0],
        "slope": model[1],
        "evaluation": {
            role: errors([r for r in checks if r["role"] == role], name, "actual_changed_rows", model)
            for role in ("DEV", "SELECT", "STRESS")
        },
        "mean_feature_acquisition_ns": {
            role: sum(r["feature_acquisition_ns"] for r in checks if r["role"] == role)
            / max(1, sum(r["role"] == role for r in checks))
            for role in ("DEV", "SELECT", "STRESS")
        },
    }

# Fit the deterministic bounded selector on DEV only. Features are available
# from the retained reachability body; unknown/incomplete inputs select rebuild.
for row in checks:
    row["vertices_squared"] = row["vertices"] * row["vertices"]
    row["candidate_complete_ns"] = (
        row["candidate_maintenance_ns"]
        + row["feature_acquisition_ns"]
        + row["parity_verification_ns"]
    )
repair_model = fit_line(dev, "affected_region_pairs", "candidate_complete_ns")
rebuild_model = fit_line(dev, "vertices_squared", "reference_reconstruction_ns")

selector = {"train_population": "DEV only", "unknown_or_incomplete": "full reconstruction", "evaluations": {}}
for role in ("DEV", "SELECT", "STRESS"):
    group = [r for r in checks if r["role"] == role]
    regret = 0.0
    chosen = {"repair": 0, "reconstruction": 0}
    chosen_total = 0.0
    oracle_total = 0.0
    for row in group:
        predicted_repair = repair_model[0] + repair_model[1] * row["affected_region_pairs"] + row["feature_acquisition_ns"]
        predicted_full = rebuild_model[0] + rebuild_model[1] * row["vertices_squared"]
        decision = "repair" if predicted_repair < predicted_full else "reconstruction"
        chosen[decision] += 1
        repair_actual = row["candidate_complete_ns"]
        full_actual = row["reference_reconstruction_ns"]
        selected_actual = repair_actual if decision == "repair" else full_actual
        chosen_total += selected_actual
        oracle_total += min(repair_actual, full_actual)
        regret += selected_actual - min(repair_actual, full_actual)
    selector["evaluations"][role] = {
        "cases": len(group),
        "selected": chosen,
        "chosen_measured_ns": chosen_total,
        "retrospective_best_measured_ns": oracle_total,
        "regret_ns": regret,
        "regret_is_diagnostic_not_executable_oracle": True,
    }

selector["models"] = {
    "selective_repair_ns_from_affected_region_pairs": {"intercept": repair_model[0], "slope": repair_model[1]},
    "full_reconstruction_ns_from_vertex_pairs": {"intercept": rebuild_model[0], "slope": rebuild_model[1]},
}
selector["limits"] = [
    "Synthetic DEV calibration only; SELECT and STRESS were not used to fit coefficients.",
    "Measured nanoseconds are single-run host observations, not a latency distribution.",
    "No production proof checker or bounded selector integration was implemented; admission remains unresolved.",
    "Feature acquisition is charged; OS process memory cap and physical I/O were not measured.",
]

out = {
    "schema": "abyss.gf05.topology-selector-analysis.v1",
    "topology_predictors": topology,
    "repair_cost_selector": selector,
}
(RUN / "GF05-TOPOLOGY-SELECTOR-ANALYSIS-V01.json").write_text(json.dumps(out, indent=2) + "\n")
print(json.dumps({"topology_models": len(topology), "selector_roles": list(selector["evaluations"]), "checks": len(checks)}))
