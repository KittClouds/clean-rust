"""GEN-V4-SCALE-S0-C: derive the physical workload coordinates and expansion histograms from the work-counter
probe output (raw/s0c_work_*.json, produced by gen-engine-scale-s0/src/bin/s0_work.rs).

Symbols (per query, per arm):
  N  documents in the index             G  allocated group capacity (32)     g  active query-group count
  P  posting entries visited            W  winner-state writes
  H  occupied document-group slots      T  unique touched documents
  E  eligible candidates before cap     A  acquired candidates after cap (admitted)
  R  structural evaluation attempts     F  structural filter exclusions

For this cap-32 reference tree F is 0 by construction: the structural loop has no exclusion branch
(the hard filter exists only in the V4-01B tree). R equals the number of structurally scored candidates
(candidate_count), which is A for exhaustive arms and min(A, K_R) for depth-limited arms.

Undefined ratios (zero denominators) are recorded as null, never zero.

Outputs (this directory):
  V4_SCALE_S0_PHYSICAL_COORDINATES_V01.json
  V4_SCALE_S0_EXPANSION_HISTOGRAM_V01.json

Usage: python -I s0c_analyze.py
"""
import datetime
import json
import os
import statistics

HERE = os.path.dirname(os.path.abspath(__file__))
RAW = os.path.join(HERE, "raw")
G_ALLOC = 32

DATASETS = [
    ("R23", "s0c_work_r23.json", 200),
    ("SCALE_10K_MIXED_G8", "s0c_work_10k_mixed_g8.json", 10000),
    ("SCALE_10K_UBIQUITOUS_G8", "s0c_work_10k_ubiquitous_g8.json", 10000),
]


def div(a, b):
    return None if not b else a / b


def summarize(vals):
    vals = [v for v in vals if v is not None]
    if not vals:
        return None
    s = sorted(vals)
    return {"n": len(s), "median": statistics.median(s), "p90": s[min(len(s) - 1, int(0.9 * (len(s) - 1) + 0.5))],
            "min": s[0], "max": s[-1]}


def main():
    now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    coords = {"schema": "genesis_v4_scale_s0.physical_coordinates/v1", "generated_utc": now,
              "allocated_G": G_ALLOC, "F_note": "0 by construction in the cap-32 reference tree (no structural exclusion branch)",
              "regimes": {}}
    hist = {"schema": "genesis_v4_scale_s0.expansion_histogram/v1", "generated_utc": now,
            "definition": "expansion_hist[m] = number of query groups with m configured expansions (m = 10 includes >= 10)",
            "regimes": {}}
    for label, fname, n_docs in DATASETS:
        d = json.load(open(os.path.join(RAW, fname), encoding="utf-8"))
        coords["regimes"][label] = {"docs": n_docs, "source": "raw/" + fname, "arms": {}}
        hist["regimes"][label] = {"source": "raw/" + fname, "arms": {}}
        for arm in d["arms"]:
            name = arm["arm"]
            rows = [r for r in arm["rows"] if not r.get("refusal")]
            refused = [r["query_id"] for r in arm["rows"] if r.get("refusal")]
            tot = {k: 0 for k in ["P", "W", "H", "T", "E", "A", "R", "F", "groups", "singleton_groups",
                                  "singleton_posting_visits", "multi_groups", "multi_posting_visits",
                                  "additive_groups", "maxpool_groups", "additive_accumulations",
                                  "initial_max_assignments", "max_replacements", "equal_impact_ties",
                                  "quality_changing_replacements", "posting_length_changing_replacements"]}
            hist_tot = [0] * 11
            per_q = []
            g_vals = []
            for r in rows:
                c = r["counters"]
                g = r["group_count"]
                g_vals.append(g)
                E = r["inventory"]["eligible"]
                A = r["inventory"]["admitted"]
                T = r["inventory"]["touched"]
                tot["P"] += c["posting_visits"]
                tot["W"] += c["winner_updates"]
                tot["H"] += c["occupied_slots"]
                tot["T"] += T
                tot["E"] += E
                tot["A"] += A
                tot["R"] += r["candidate_count"]
                tot["F"] += 0
                for k in ["groups", "singleton_groups", "singleton_posting_visits", "multi_groups", "multi_posting_visits",
                          "additive_groups", "maxpool_groups", "additive_accumulations", "initial_max_assignments",
                          "max_replacements", "equal_impact_ties", "quality_changing_replacements",
                          "posting_length_changing_replacements"]:
                    tot[k] += c[k]
                for m, v in enumerate(c["expansion_hist"]):
                    hist_tot[m] += v
                per_q.append({
                    "query_id": r["query_id"], "g": g, "P": c["posting_visits"], "W": c["winner_updates"],
                    "H": c["occupied_slots"], "T": T, "E": E, "A": A, "R": r["candidate_count"],
                    "T_over_N": div(T, n_docs),
                    "H_over_T_times_g": div(c["occupied_slots"], T * g) if T and g else None,
                    "W_over_P": div(c["winner_updates"], c["posting_visits"]),
                    "W_over_H": div(c["winner_updates"], c["occupied_slots"]),
                    "A_over_E": div(A, E),
                    "R_over_A": div(r["candidate_count"], A),
                })
            # consistency checks
            checks = {
                "singleton_plus_multi_posting_equals_P": tot["singleton_posting_visits"] + tot["multi_posting_visits"] == tot["P"],
                "singleton_plus_multi_groups_equals_groups": tot["singleton_groups"] + tot["multi_groups"] == tot["groups"],
                "W_equals_additive_plus_max_writes": tot["W"] == tot["additive_accumulations"] + tot["initial_max_assignments"] + tot["max_replacements"],
            }
            coords["regimes"][label]["arms"][name] = {
                "queries_compared": len(rows),
                "queries_refused": refused,
                "totals": tot,
                "active_group_count": {"min": min(g_vals) if g_vals else None, "max": max(g_vals) if g_vals else None,
                                       "mean": (sum(g_vals) / len(g_vals)) if g_vals else None, "allocated_G": G_ALLOC},
                "derived_from_totals": {
                    "touched_fraction_T_over_N": div(tot["T"], n_docs * len(rows)),
                    "occupied_slot_fraction_H_over_Tg": div(tot["H"], sum(q["T"] * q["g"] for q in per_q)),
                    "winner_update_rate_W_over_P": div(tot["W"], tot["P"]),
                    "winner_updates_per_occupied_slot_W_over_H": div(tot["W"], tot["H"]),
                    "acquisition_retention_A_over_E": div(tot["A"], tot["E"]),
                    "structural_fraction_R_over_A": div(tot["R"], tot["A"]),
                    "structural_filter_rate_F_over_R": div(tot["F"], tot["R"]),
                    "singleton_group_fraction_by_group_count": div(tot["singleton_groups"], tot["groups"]),
                    "singleton_fraction_by_posting_work": div(tot["singleton_posting_visits"], tot["P"]),
                },
                "replacement_taxonomy": {
                    "initial_max_assignments": tot["initial_max_assignments"],
                    "max_replacements": tot["max_replacements"],
                    "additive_accumulations": tot["additive_accumulations"],
                    "equal_impact_ties_no_update": tot["equal_impact_ties"],
                    "quality_changing_replacements": tot["quality_changing_replacements"],
                    "posting_length_changing_replacements": tot["posting_length_changing_replacements"],
                },
                "per_query_distributions": {
                    k: summarize([q[k] for q in per_q]) for k in ["T_over_N", "H_over_T_times_g", "W_over_P", "W_over_H", "A_over_E", "R_over_A"]
                },
                "consistency_checks": checks,
            }
            hist["regimes"][label]["arms"][name] = {
                "expansion_hist_total": hist_tot,
                "groups_total": tot["groups"],
                "singleton_group_fraction": div(tot["singleton_groups"], tot["groups"]),
                "singleton_posting_work_fraction": div(tot["singleton_posting_visits"], tot["P"]),
                "additive_group_fraction": div(tot["additive_groups"], tot["groups"]),
                "maxpool_group_fraction": div(tot["maxpool_groups"], tot["groups"]),
            }
    coords["statement"] = ("Measured counters are from the diagnostic probe. Derived ratios are computed from totals. "
                           "Expansion multiplicity is the configured count per group. Corpus-visible and contributing "
                           "multiplicities are not separated by this probe.")
    with open(os.path.join(HERE, "V4_SCALE_S0_PHYSICAL_COORDINATES_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(coords, f, indent=2)
        f.write("\n")
    with open(os.path.join(HERE, "V4_SCALE_S0_EXPANSION_HISTOGRAM_V01.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(hist, f, indent=2)
        f.write("\n")
    for label in coords["regimes"]:
        a = coords["regimes"][label]["arms"]["A2_exhaustive"]
        print(label, json.dumps(a["derived_from_totals"]), a["consistency_checks"])


if __name__ == "__main__":
    main()
