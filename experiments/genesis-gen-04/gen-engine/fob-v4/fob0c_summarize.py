"""FOB-0C SCALE-DEV summaries: baseline results, resource preflight and manifest (read-only over run JSON).
Writes bench-dev/SCALE_DEV_V01_BASELINE_RESULTS.json, bench-dev/SCALE_DEV_V01_RESOURCE_PREFLIGHT.json,
bench-dev/SCALE_DEV_V01_MANIFEST.json, bench-dev/SCALE_DEV_V01_GENERATOR_CONFIG.json.
"""
import hashlib
import json
from pathlib import Path

HERE = Path(__file__).resolve().parent
D = HERE / "bench-dev"
runs = {}
for p in sorted(D.glob("S*.json")):
    runs[p.stem] = json.loads(p.read_text(encoding="utf-8"))


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def rd(x, n=1):
    return None if x is None else round(x, n)


rows = []
for name, r in runs.items():
    if r.get("status") != "EXECUTED":
        rows.append({"run": name, "status": r.get("status"), "estimated_peak_mb": r.get("estimated_peak_mb"),
                     "ceiling_mb": r.get("ceiling_mb"), "reason": "preflight: estimate above declared ceiling"})
        continue
    c = r["corpus"]
    row = {"run": name, "status": "EXECUTED", "docs": c["docs"], "total_tokens": c["total_tokens"], "vocabulary": c["vocabulary_distinct_tokens"],
           "postings": c["postings_distinct_doc_term"], "regime": c["regime"], "burst_rate": c["burst_rate"], "identifier_rate": c["identifier_rate"],
           "query_groups": r["queries"]["groups"], "queries_executed": r["queries"]["executed"]}
    for arm in ["V3-A", "V3-AB"]:
        a = r["arms"][arm]
        if a.get("warm_p50_us") is None:
            row[arm] = {"index_build_ms": rd(a["index_build_ms"]), "index_retained_mb": rd(a["index_retained_bytes"] / 1e6, 2),
                        "index_build_peak_mb": rd(a["index_build_peak_bytes"] / 1e6, 2), "latency": "NOT MEASURED (queries not executed)",
                        "counts_status": a["counts"].get("status")}
            continue
        row[arm] = {"index_build_ms": round(a["index_build_ms"], 1),
                    "index_retained_mb": round(a["index_retained_bytes"] / 1e6, 2),
                    "index_build_peak_mb": round(a["index_build_peak_bytes"] / 1e6, 2),
                    "workspace_retained_mb": round(a["workspace_retained_bytes"] / 1e6, 2),
                    "warm_p50_us": round(a["warm_p50_us"], 1), "warm_p95_us": round(a["warm_p95_us"], 1), "warm_p99_us": round(a["warm_p99_us"], 1),
                    "cold_first_query_us": [round(x, 1) for x in a["cold_first_query_us"]]}
        cnt = a["counts"]
        if "touched_documents_total" in cnt:
            q = r["queries"]["count"]
            row[arm].update({"touched_fraction": round(cnt["touched_fraction_of_corpus"], 4),
                             "touched_per_query": round(cnt["touched_documents_total"] / q, 1),
                             "v3_eligible_per_query": round(cnt["v3_eligible_inventory_total"] / q, 1),
                             "structurally_scored_per_query": round(cnt["structurally_scored_total"] / q, 2),
                             "menu_items_per_query": round(cnt["menu_items_total"] / q, 2),
                             "delivered_items_per_query": round(cnt["delivered_items_total"] / q, 2),
                             "steady_alloc_calls_per_sweep": cnt["steady_calls_per_sweep"],
                             "steady_alloc_bytes_per_sweep": cnt["steady_bytes_per_sweep"]})
        else:
            row[arm]["counts_status"] = cnt.get("status")
    rows.append(row)

# Sanity checks on the baseline (correctness of the measurement, not retrieval quality)
checks = {}
for name, r in runs.items():
    if r.get("status") != "EXECUTED":
        continue
    q = r["queries"]["count"]
    a = r["arms"]["V3-A"]["counts"]
    b = r["arms"]["V3-AB"]["counts"]
    if "structurally_scored_total" in a:
        checks[name] = {"V3-A_scored_per_query_le_10": a["structurally_scored_total"] <= 10 * q,
                        "V3-AB_scored_per_query_le_24": b["structurally_scored_total"] <= 24 * q,
                        "menu_le_24_per_query": a["menu_items_total"] <= 24 * q and b["menu_items_total"] <= 24 * q,
                        "delivered_le_menu": a["delivered_items_total"] <= a["menu_items_total"] and b["delivered_items_total"] <= b["menu_items_total"]}

# Preflight: the generator's estimate versus measured retention (calibration record).
pre = []
for name, r in runs.items():
    if r.get("status") != "EXECUTED":
        pre.append({"run": name, "decision": "SKIPPED_RESOURCE", "estimated_peak_mb": r.get("estimated_peak_mb"), "ceiling_mb": r.get("ceiling_mb")})
        continue
    tokens = r["corpus"]["total_tokens"]
    docs = r["corpus"]["docs"]
    meas = r["arms"]["V3-AB"]["index_retained_bytes"] / 1e6
    pre.append({"run": name, "decision": "EXECUTED", "docs": docs, "total_tokens": tokens,
                "estimate_formula_mb": r["preflight"]["estimated_peak_mb"], "measured_index_retained_mb": round(meas, 1),
                "measured_build_peak_mb": round(r["arms"]["V3-AB"]["index_build_peak_bytes"] / 1e6, 1),
                "bytes_per_token_retained": round(r["arms"]["V3-AB"]["index_retained_bytes"] / tokens, 2)})
calibration = {"observed_bytes_per_token_retained": [p["bytes_per_token_retained"] for p in pre if "bytes_per_token_retained" in p],
               "note": "The in-generator formula (2.5 x 8 bytes per token plus 512 per document and 9 bytes per token) is a conservative pre-gate that over-predicts the retained index. It gated the 100K x 512 and 1M configurations as skipped; the 1M analytic estimate would require about 2.4 GB under that formula and is not executed."}

generator = {"schema": "fob_v4.scale_dev_generator/v1", "source": "fob-v4/fob0c_scale.rs", "source_sha256": sha(HERE / "fob0c_scale.rs"),
             "seed_policy": "fixed per run (see run JSON corpus.seed)", "vocabulary_size": 50000,
             "regimes": {"mixed": "log-uniform over [1, V]", "ubiquitous": "log-uniform over [1, 100]", "moderate": "log-uniform over [100, 5000]", "rare": "uniform over [5000, V]"},
             "bursts": "with probability burst_rate, one term repeated 4 times", "identifiers": "with probability identifier_rate, one compound token c<d>-<n>",
             "queries": "groups sampled from a random document's words (non-OOV by construction)",
             "execution_limit": "groups > 32 are generated and preserved but not executed (cap-32 reference)"}

manifest = {"schema": "fob_v4.scale_dev_manifest/v1", "developmental_only": True, "classification": "DEVELOPMENTAL_ONLY, not V4-FRONTIER",
            "generator": generator, "runs": {n: {"sha256": sha(D / f"{n}.json"), "status": r.get("status")} for n, r in runs.items()},
            "no_retrieval_quality_claims": True}
baseline = {"schema": "fob_v4.scale_dev_baseline/v1", "rows": rows, "sanity_checks": checks,
            "measurement_notes": ["latency and allocation use the instrumented build with the sink disabled; counts use the sink",
                                  "single host (AMD Ryzen 7 5800X3D, 16 logical processors, 31.9 GB installed, 3.9 GB free at start)",
                                  "warm latency pooled over 800 samples for 10K/100K runs (200 queries, 4 sweeps)"]}

(D / "SCALE_DEV_V01_BASELINE_RESULTS.json").write_text(json.dumps(baseline, indent=1), encoding="utf-8", newline="\n")
(D / "SCALE_DEV_V01_RESOURCE_PREFLIGHT.json").write_text(json.dumps({"schema": "fob_v4.scale_dev_preflight/v1", "host": "single host, 31.9 GB installed",
                                                                    "declared_ceiling": "2000 MB per configuration (1000 MB for the 100K x 512 attempt)",
                                                                    "decisions": pre, "calibration": calibration}, indent=1), encoding="utf-8", newline="\n")
(D / "SCALE_DEV_V01_GENERATOR_CONFIG.json").write_text(json.dumps(generator, indent=1), encoding="utf-8", newline="\n")
(D / "SCALE_DEV_V01_MANIFEST.json").write_text(json.dumps(manifest, indent=1), encoding="utf-8", newline="\n")
print("rows", len(rows), "executed", sum(1 for r in rows if r.get("status") == "EXECUTED"))
for r in rows:
    if r.get("status") == "EXECUTED":
        print(r["run"], r["docs"], r["total_tokens"], "V3-AB p50", r["V3-AB"].get("warm_p50_us"), "retained MB", r["V3-AB"].get("index_retained_mb"), "touched", r["V3-AB"].get("touched_fraction"))
    else:
        print(r["run"], r["status"], r.get("estimated_peak_mb"))
print("checks ok:", all(all(v.values()) for v in checks.values()))
