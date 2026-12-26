import json, os, sys
rec = json.load(open(os.path.join(sys.argv[1], "CB-A001-RECEIPT.json")))
rcp = rec["rcp_65537"]
sp = rec["sfwht_protected_3seeds"]
ec = rec["ecology"]
checks = {
    "rcp_65537_zero_errors": rcp["corrected_errs"] == 0,
    "rcp_max_steps_le_2": rcp["hgt2"] == 0,
    "sfwht_hits_1536": sp["hits"] == 1536,
    "ood_zero_fp": sp["ood_fp"] == 0,
    "id_zero_abstain": sp["id_abstain"] == 0,
    "shortlist_zero_miss": sp["shortlist_miss"] == 0,
    "assignments_3840_to_1536": sp["raw_assignments"] == 3840 and sp["assignments"] == 1536,
    "ecology_balanced_no_dead_full_parity": ec["bal_max"] < ec["unbal_max"] and ec["bal_dead"] == 0 and ec["unbal_dead"] == 8 and ec["family_parity"] == 1024,
    "zero_float_and_slots": rec["zero_float_native_core"] is True and rec["ocellus_slots_used"] == 0,
}
ok = all(checks.values())
print(json.dumps({"schema": "crossbar-a001-oracle-verify-v1", "overall_pass": ok, "passed": sum(checks.values()), "total": len(checks), "checks": checks}, indent=2))
sys.exit(0 if ok else 1)
