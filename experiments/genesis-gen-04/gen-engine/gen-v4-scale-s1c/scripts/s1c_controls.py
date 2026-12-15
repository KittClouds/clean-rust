#!/usr/bin/env python3
"""Controls (R23 titled, S01, LONGPROSE DEVELOPMENTAL_ONLY): parity across S1c builds, parity with S1b C0,
decomposition identities and group-class counts. Appends a 'controls' section to the verification artifact."""
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
import importlib.util
spec = importlib.util.spec_from_file_location("b", str(Path(__file__).parent / "s1c_build_artifacts.py"))
b = importlib.util.module_from_spec(spec); spec.loader.exec_module(b)
BASE = b.BASE; RAW = b.RAW; S1B = b.S1B_FINAL
ARMS = b.ARMS; KEYS = b.DIGEST_KEYS
res = {"schema": "genesis_v4_scale_s1c.controls/v1", "datasets": {}}
ok = True
for ds, s1b_name in [("r23", "r23_c0_rep1.json"), ("s01", "s01_c0.json"), ("longprose", "longprose_c0.json")]:
    docs = {bld: b.load(RAW / f"{ds}_{bld}.json") for bld in ["c0", "c1", "c2"]}
    entry = {"classification": docs["c0"]["meta"].get("classification", "EXPOSED_DESCRIPTIVE"), "arms": {}}
    s1b = b.load(S1B / s1b_name)
    for an in ARMS:
        ref = b.arm_of(docs["c0"], an)["counting_pass_rows"]
        e = {"parity_c1_vs_c0": 0, "parity_c2_vs_c0": 0, "rows": len(ref)}
        for bld in ["c1", "c2"]:
            rows = b.arm_of(docs[bld], an)["counting_pass_rows"]
            e[f"parity_{bld}_vs_c0"] = sum(1 for x, y in zip(ref, rows) if any(x[k] != y[k] for k in KEYS))
        s1b_rows = b.arm_of(s1b, an)["counting_pass_rows"]
        e["parity_vs_S1b_C0"] = sum(1 for x, y in zip(ref, s1b_rows) if any(x[k] != y[k] for k in KEYS))
        ct = b.counter_totals(docs["c2"], an)
        checked, fails = b.check_counter_identities(ct["per_query"], ct["s1b_counters"], None)
        e["identity_queries_checked"] = checked
        e["identity_failures"] = len(fails)
        e["identity_refused_excluded"] = list(b.check_counter_identities.last_refused)
        e["identity_failure_examples"] = fails[:5]
        e["mean_per_query"] = {k: round(v, 2) for k, v in ct["mean_per_query"].items() if "by_class" in k or k.startswith("elig.") or k in ("trav.active_group_width", "trav.winner_reset_bytes_logical")}
        c1 = b.arm_of(docs["c1"], an)
        if c1.get("s1c_eligibility_parts_us"):
            e["c1_identity_mismatch_samples"] = c1["s1c_eligibility_parts_us"]["identity_mismatch_samples_vs_s1b_stage"]
            e["c1_trav_negative_residual"] = c1["s1c_traversal_parts_us"]["negative_residual_samples"]
        if e["parity_c1_vs_c0"] or e["parity_c2_vs_c0"] or e["parity_vs_S1b_C0"] or e["identity_failures"]:
            ok = False
        entry["arms"][an] = e
    res["datasets"][ds] = entry
res["all_control_checks_passed"] = ok
v = json.loads((BASE / "V4_SCALE_S1C_VERIFICATION_V01.json").read_text(encoding="utf-8"))
v["controls"] = res
v["all_checks_passed"] = bool(v.get("all_checks_passed")) and ok
(BASE / "V4_SCALE_S1C_VERIFICATION_V01.json").write_text(json.dumps(v, indent=2), encoding="utf-8")
print("controls_passed", ok)
for ds in res["datasets"]:
    a = res["datasets"][ds]["arms"]["A2_exhaustive"]
    print(ds, {k: a[k] for k in ["rows", "parity_c1_vs_c0", "parity_c2_vs_c0", "parity_vs_S1b_C0", "identity_queries_checked", "identity_failures"]})
    print("   A2 mean/query:", a["mean_per_query"])
