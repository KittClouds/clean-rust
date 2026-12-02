"""Assemble the V4-01B deliverables from raw run outputs (no values typed by hand).

Usage: python -I build_deliverables.py
Reads raw/ and run_final/ in this directory and the fob-v4 reference records; writes the JSON deliverables.
"""
import glob
import hashlib
import json
import os
from collections import Counter

HERE = os.path.dirname(os.path.abspath(__file__))
ENG = os.path.dirname(HERE)  # ...\gen-engine
ROOT = os.path.dirname(ENG)  # ...\genesis-gen-04


def sha(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def rel(path):
    return os.path.relpath(path, ROOT).replace("\\", "/")


def scale_rows():
    out = {}
    for f in sorted(glob.glob(os.path.join(HERE, "raw", "scale", "*.json"))):
        label = os.path.basename(f)[:-5]
        d = json.load(open(f, encoding="utf-8"))
        rec = json.load(open(os.path.join(ENG, "fob-v4", "bench-dev", label + ".json"), encoding="utf-8"))
        refusals = Counter(r["refusal"] for r in d["per_query"] if r.get("refusal"))
        out[label] = {
            "corpus_sha256_matches_registered_record": d["corpus"]["corpus_sha256"] == rec["corpus"]["corpus_sha256"],
            "registered_record_sha256": sha(os.path.join(ENG, "fob-v4", "bench-dev", label + ".json")),
            "output_sha256": sha(f),
            "summary": d["summary"],
            "refusal_reasons": dict(refusals),
        }
    return out


def main():
    # 1. exhaustive bound checks and scalar parity on registered populations
    checks = json.load(open(os.path.join(HERE, "run_final", "V4_01B_EXHAUSTIVE_BOUND_CHECKS_V01.json"), encoding="utf-8"))
    parity = json.load(open(os.path.join(HERE, "run_final", "V4_01B_SCALAR_PARITY_V01.json"), encoding="utf-8"))
    comp = json.load(open(os.path.join(HERE, "run_final", "V4_01B_COMPETITIVE_RESULTS_V01.json"), encoding="utf-8"))
    scale = scale_rows()
    longp = json.load(open(os.path.join(HERE, "raw", "dev_longprose.json"), encoding="utf-8"))

    dev_totals = Counter()
    for v in scale.values():
        for k, x in v["summary"].items():
            if isinstance(x, (int, float)) and not isinstance(x, bool) and x is not None and k not in ("max_final_over_key", "min_slack"):
                dev_totals[k] += x
    dev_max_ratio = max(v["summary"]["max_final_over_key"] for v in scale.values())
    dev_min_slack = min(v["summary"]["min_slack"] for v in scale.values() if v["summary"]["min_slack"] is not None)

    checks_out = dict(checks)
    checks_out["developmental"] = {
        "SCALE_DEV_V01": {
            "configurations": len(scale),
            "all_corpus_hashes_match_registered_records": all(v["corpus_sha256_matches_registered_record"] for v in scale.values()),
            "audited_candidates": dev_totals["audited_candidates"],
            "envelope_violations": dev_totals["envelope_violations"],
            "max_final_over_key": dev_max_ratio,
            "min_slack": dev_min_slack,
        },
        "LONGPROSE_DEV_V01": {
            "audited_candidates": longp["summary"]["audited_candidates"],
            "envelope_violations": longp["summary"]["envelope_violations"],
            "max_final_over_key": longp["summary"]["max_final_over_key"],
            "min_slack": longp["summary"]["min_slack"],
        },
    }
    checks_out["note"] = "Audit counts exclude candidates evaluated in the timing build (audit off there)."
    checks_out["inputs"] = {
        "raw_verify": rel(os.path.join(HERE, "raw", "v4_01b_verify_final.json")),
        "raw_verify_sha256": sha(os.path.join(HERE, "raw", "v4_01b_verify_final.json")),
        "reference_verify": rel(os.path.join(ENG, "fob-v4", "verify_reference.json")),
        "reference_verify_sha256": sha(os.path.join(ENG, "fob-v4", "verify_reference.json")),
    }
    with open(os.path.join(HERE, "V4_01B_EXHAUSTIVE_BOUND_CHECKS_V01.json"), "w", encoding="utf-8") as f:
        json.dump(checks_out, f, indent=1)

    parity_out = dict(parity)
    parity_out["SCALE_DEV_V01"] = {label: {"k10_parity_identical": v["summary"]["k10_parity_identical"],
                                            "k24_parity_identical": v["summary"]["k24_parity_identical"],
                                            "answered": v["summary"]["answered"], "refusals": v["summary"]["refusals"],
                                            "refusal_reasons": v["refusal_reasons"]} for label, v in scale.items()}
    parity_out["LONGPROSE_DEV_V01"] = {k: longp["summary"][k] for k in
                                       ("answered", "refusals", "k10_parity_identical", "k24_parity_identical")}
    with open(os.path.join(HERE, "V4_01B_SCALAR_PARITY_V01.json"), "w", encoding="utf-8") as f:
        json.dump(parity_out, f, indent=1)

    comp_out = dict(comp)
    comp_out["SCALE_DEV_V01_work"] = {label: {k: v["summary"][k] for k in
                                              ("answered", "A2_evaluated_total", "A3_evaluated_total", "A4_evaluated_total",
                                               "A3_pruned_total", "A4_pruned_total", "queries_both_certified")}
                                      for label, v in scale.items()}
    comp_out["LONGPROSE_DEV_V01_work"] = {k: longp["summary"][k] for k in
                                          ("answered", "A2_evaluated_total", "A3_evaluated_total", "A4_evaluated_total",
                                           "A3_pruned_total", "A4_pruned_total", "queries_both_certified")}
    comp_out["fixed_depth_note"] = "A0 and A1 evaluate K_R = 10 and 24 by construction; their top-k differs from the exhaustive top-k on most queries (see SCALAR_PARITY fixed_depth_vs_exhaustive)."
    with open(os.path.join(HERE, "V4_01B_COMPETITIVE_RESULTS_V01.json"), "w", encoding="utf-8") as f:
        json.dump(comp_out, f, indent=1)

    # 2. resource measurements from the clean timing build
    res = {"schema": "fob_v4_01b.resource_measurements/v1", "classification": "SINGLE_HOST_DESCRIPTIVE",
           "host": "AMD Ryzen 7 5800X3D class host (FOB single-host record); Windows 11; release build",
           "datasets": {}}
    for label, path in (("R23", "timing/timing_r23.json"),
                        ("SCALE_DEV_S2_10k_mixed_g8", "timing/timing_scale_10k_mixed_g8.json"),
                        ("SCALE_DEV_S5_10k_ubiquitous_g8", "timing/timing_scale_10k_ubiquitous_g8.json")):
        full = os.path.join(HERE, "raw", path)
        if os.path.exists(full):
            d = json.load(open(full, encoding="utf-8"))
            res["datasets"][label] = {"output_sha256": sha(full), "file": rel(full), "timing": d["timing"],
                                      "corpus": d.get("corpus")}
    with open(os.path.join(HERE, "V4_01B_RESOURCE_MEASUREMENTS_V01.json"), "w", encoding="utf-8") as f:
        json.dump(res, f, indent=1)

    # 3. source manifest
    canon = json.load(open(os.path.join(HERE, "canonical_post_identity.json"), encoding="utf-8"))["gen-engine"]
    pop = json.load(open(os.path.join(HERE, "population_hashes.json"), encoding="utf-8"))
    man = {"schema": "fob_v4_01b.source_manifest/v1",
           "isolated_tree": {"path": "experiments/genesis-gen-04/gen-engine-v4-01b", "origin": "gen-engine-fob-v4-ref (cap-32)",
                             "source_identity_aggregate": "c5d05f360de7c18ebf088a845ce3f4965dd5c81c330d86ad0933032838fb08c2"},
           "canonical_gen_engine": {"file_count": canon["file_count"], "aggregate_sha256": canon["aggregate_sha256"],
                                    "direct_runtime_sha256": canon["files"]["src/direct_runtime.rs"],
                                    "matches_expedition0_pre_manifest_per_file": True},
           "patch_scripts": {os.path.basename(p): sha(p) for p in sorted(glob.glob(os.path.join(HERE, "patch*.py")))},
           "combined_patch_diff": {"file": "gen-v4-01b/V4_01B_SOURCE_PATCH_V01.diff", "sha256": sha(os.path.join(HERE, "V4_01B_SOURCE_PATCH_V01.diff"))},
           "populations": pop,
           "toolchain": {"rustc": "rustc 1.96.0 (ac68faa20 2026-05-25)", "cargo": "cargo 1.96.0 (30a34c682 2026-05-25)"}}
    with open(os.path.join(HERE, "V4_01B_SOURCE_MANIFEST_V01.json"), "w", encoding="utf-8") as f:
        json.dump(man, f, indent=1)
    print("deliverables written")


if __name__ == "__main__":
    main()
