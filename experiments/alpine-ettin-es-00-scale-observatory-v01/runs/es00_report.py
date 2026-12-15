"""ES-00 report tables: generates the atlas markdown tables and frontier JSON from raw/analysis.json.

Narrative interpretation lives in docs/*.md sections written after reading these tables; this script only renders numbers,
so every table can be regenerated from raw data.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402

GEN = ROOT / "docs" / "generated"


def fmt(x, nd=3):
    if x is None:
        return "—"
    if isinstance(x, bool):
        return "yes" if x else "no"
    if isinstance(x, float):
        if x != 0 and (abs(x) < 1e-3 or abs(x) >= 1e5):
            return f"{x:.2e}"
        return f"{x:.{nd}f}"
    return str(x)


def table(rows, cols, headers=None):
    h = headers or cols
    out = ["| " + " | ".join(h) + " |", "|" + "---|" * len(h)]
    for r in rows:
        out.append("| " + " | ".join(fmt(r.get(c)) for c in cols) + " |")
    return "\n".join(out)


def stops_md(stops):
    rows = []
    for s in stops:
        fs = s["first_stop"]
        rows.append({"ladder": s["ladder"], "last_ok": s["last_ok"], "first_stop": fs["point"] if fs else None,
                     "outcome": fs["outcome"] if fs else "complete", "not_executed": ",".join(map(str, s["not_executed"])) or None})
    return table(rows, ["ladder", "last_ok", "first_stop", "outcome", "not_executed"])


def main():
    A = json.loads((paths.RAW / "analysis.json").read_text(encoding="utf-8"))
    GEN.mkdir(parents=True, exist_ok=True)
    md = {}
    # B
    rows = []
    for k, byn in A["B_cells"].items():
        eps, pol, seed = k.split("|")
        for n, v in sorted(byn.items(), key=lambda kv: int(kv[0])):
            rows.append({"eps": eps[3:], "policy": pol, "seed": seed, "n": int(n), **v})
    rows.sort(key=lambda r: (r["eps"], r["n"], r["policy"], r["seed"]))
    md["B"] = "## Per-cell outcomes (60 tasks per cell)\n\n" + table(rows, ["eps", "n", "policy", "seed", "solved_rate", "false_claim_rate", "mean_obs",
                                                                              "plan_s_per_decision_median", "cell_peak_commit_mib"]) + \
        "\n\n## Ladder stops\n\n" + stops_md(A["B_stops"])
    # C
    md["C"] = "## Hypothesis-space ladder (20 tasks per cell, random inputs)\n\n" + table(
        A["C_rows"], ["family", "eps", "n", "H", "max_factored_vs_joint", "joint_identified", "factored_identified",
                      "factored_false_identification", "factored_map_in_family", "brier_joint", "brier_factored",
                      "update_s_joint_per_obs_median", "update_s_factored_per_obs_median", "joint_bytes_logical", "cell_peak_commit_mib"]) + \
        "\n\n## Sparse banks\n\n" + table([{"family": r["family"], "eps": r["eps"], "n": r["n"], "H": r["H"],
                                             **{f"{f}_{k}": r[f"bank_{f}"][k] for f in ("0.01", "0.1") for k in ("size", "coverage", "identified", "false_identification")}}
                                            for r in A["C_rows"]],
                                           ["family", "eps", "n", "H", "0.01_size", "0.01_coverage", "0.01_identified", "0.01_false_identification",
                                            "0.1_size", "0.1_coverage", "0.1_identified", "0.1_false_identification"]) + \
        "\n\n## Ladder stops\n\n" + stops_md(A["C_stops"])
    # D
    md["D"] = "## Pure scoring cost per decision (K = 2, explicit pools)\n\n" + table(
        A["D_scoring"], ["n", "pool", "exhaustive_median_s", "r32_median_s", "ca_median_s", "ca_evaluated_median",
                         "r32_best_fraction_of_exhaustive", "ca_best_fraction_of_exhaustive", "pool_bytes", "cell_peak_commit_mib"])
    rows = []
    for k, byn in A["D_cells"].items():
        pol, seed = k.split("|")
        for n, v in sorted(byn.items(), key=lambda kv: int(kv[0])):
            rows.append({"policy": pol, "seed": seed, "n": int(n), "pool": 2 ** int(n), **v})
    rows.sort(key=lambda r: (r["n"], r["policy"], r["seed"]))
    md["D"] += "\n\n## Acquisition by pool size (30 tasks per cell)\n\n" + table(
        rows, ["n", "pool", "policy", "seed", "solved_rate", "mean_obs", "plan_s_per_decision_median", "plan_s_per_task_median", "cell_peak_commit_mib"]) + \
        "\n\n## Ladder stops\n\n" + stops_md(A["D_stops"])
    # E
    md["E"] = "## Planning horizon (M = 8 worlds, 5 instances per cell)\n\n" + table(
        sorted(A["E_rows"], key=lambda r: (r["A"], r["h"], r["planner"])),
        ["A", "h", "planner", "plan_s_median", "expanded_edges_median", "memo_entries_median", "table_entries_median",
         "nominal_unmerged_tree", "regret_mean", "regret_max", "regret_reference", "cell_peak_commit_mib"]) + \
        "\n\n## Ladder stops\n\n" + stops_md(A["E_stops"])
    # F
    md["F"] = "## Component ladder\n\n" + table(sorted(A["F_rows"], key=lambda r: (r["objective"], r["B"], r["method"], r["m"])),
                                                ["objective", "B", "method", "m", "value", "plan_s", "memo", "joint_worlds", "parity_m2", "cell_peak_commit_mib"]) + \
        "\n\n## C0 coordination penalty (separate budgets of 1)\n\n" + table(A["F_C0_penalty"], ["m", "local_s", "joint_s", "equal", "ratio_joint_over_local"]) + \
        "\n\n## Bounds\n\n" + table(A["F_bounds"], ["objective", "B", "m", "exact_source", "V", "L_frontier", "U_lagrangian", "L_le_V", "U_ge_V",
                                                    "frontier_regret", "bound_gap_U_minus_V", "certified_gap_U_minus_L", "factored_equals_joint"]) + \
        f"\n\nFalse certificates: {A['F_false_certificates']}\n\n## Ladder stops\n\n" + stops_md(A["F_stops"])
    # G
    md["G"] = "## Coupling geometry (binary components, B = 2)\n\n" + table(
        A.get("G_rows", []), ["kind", "m", "edges", "max_degree", "density", "treewidth", "exact_s", "exact_memo", "factored_s",
                              "factored_regret_f", "factored_misestimate_f", "factored_policy_eval_s"]) + \
        f"\n\nSpearman rank correlation of log exact time with candidate predictors: {json.dumps(A.get('G_cost_predictors_spearman'))}\n\n" + \
        "## Ladder stops\n\n" + stops_md(A.get("G_stops", []))
    # H
    md["H"] = "## Persistent inventory\n\n" + table(A.get("H_rows", []), [
        "R", "ordinary_entries", "canonical_entries", "canonical_duplicates_at_build", "build_canonical_s", "canonicalise_at_build_s",
        "retained_bytes_canonical", "lookup_ord_median_us", "lookup_can_median_us", "hit_rate_ordinary", "hit_rate_canonical",
        "stream_total_s_ordinary", "stream_total_s_canonical", "stream_total_s_cold_only_estimate", "serialise_s", "disk_bytes",
        "restore_s", "restore_ok", "restore_sample", "generation_bump_refused", "cell_peak_commit_mib"]) + \
        "\n\n## Ladder stops\n\n" + stops_md(A.get("H_stops", []))
    # I
    md["I"] = "## Constructive transition engine\n\n" + table(A.get("I_rows", []), [
        "axis", "m", "d", "k", "B", "nominal_states", "memo_states", "dp_s", "nominal_unmerged_tree", "adaptive_gain_f", "greedy_regret_f",
        "dp_equals_enumeration", "enumeration_policies", "enumeration_s", "cell_peak_commit_mib"]) + \
        "\n\n## Ladder stops\n\n" + stops_md(A.get("I_stops", []))
    for k, v in md.items():
        (GEN / f"{k}.md").write_text(v + "\n", encoding="utf-8")
    print("generated", list(md))


if __name__ == "__main__":
    main()
