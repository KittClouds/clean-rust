"""Clean-room independent verifier for aether-mnemosyne-a001 (AM-G0..AM-G5)."""
import csv
import json
import pathlib
import sys

tgt = pathlib.Path(sys.argv[1])
rec = json.loads(tgt.joinpath("GATE-RECEIPT.json").read_text(encoding="utf-8"))
cap_rows = list(csv.DictReader(tgt.joinpath("AM-A001-CAPACITY.csv").open(encoding="utf-8")))
spec_rows = list(csv.DictReader(tgt.joinpath("AM-A001-SPECTRAL.csv").open(encoding="utf-8")))
rec_rows = list(csv.DictReader(tgt.joinpath("AM-A001-RECURRENT.csv").open(encoding="utf-8")))

abi = rec["abi_bytes"]
g1 = rec["am_g1_foem"]
g2 = rec["am_g2_spectral"]
g3 = rec["am_g3_s4a"]
g4 = rec["am_g4_s4b"]
g5 = rec["am_g5_lattice"]

checks = {
    "am_g0_abi_and_core_budget": (
        abi["region64"] == 64 and abi["factor32"] == 32 and abi["receipt64"] == 64
        and abi["fast_op16"] == 16 and abi["mother64"] == 64
        and abi["core_bytes"] <= 32768 and abi["ocellus_slots_allocated"] == 0
    ),
    "am_g1_delta_overwrite_ge_96pct_no_overflow": (
        g1["overflow"] is False
        and g1["overwrite_del_hits"] * 100 >= g1["overwrite_total"] * 96
        and g1["overwrite_heb_hits"] * 100 < g1["overwrite_total"] * 60
        and len(cap_rows) == 6
    ),
    "am_g2_fwht_exact_and_struct_ge_80pct": (
        g2["fwht_mismatches"] == 0 and g2["max_abs_diag"] <= 32767
        and g2["struct_s3"] * 100 >= g2["struct_total"] * 80
        and g2["struct_s3"] > g2["struct_s1p"]
        and g2["struct_s3"] > g2["struct_s0"]
        and len(spec_rows) == 2
    ),
    "am_g2_random_neg_ctrl_dense_beats_diag": (
        g2["rand_s1p"] > g2["rand_s3"]
        and g2["struct_coh_q8"] > g2["rand_coh_q8"]
    ),
    "am_g3_s4a_256_of_256_zero_norm_viols": (
        g3["ops_recovered"] == 4 and g3["s4_exact"] == 256 and g3["comp_total"] == 256
        and g3["s0_exact"] == 0 and g3["norm_viols"] == 0 and g3["ops_bytes"] == 64
    ),
    "am_g4_s4b_dual_and_tri_hop_witness_incl_ho128": (
        g4["s0_hop3_ok"] == 0 and g4["ungov_bogus_abst"] == 0
        and g4["gov_bogus_abst"] >= 126
        and g4["tri_valid_ok"] >= 122 and g4["tri_bogus_abst"] >= 126
        and g4["ho_tri_valid_ok"] * 100 >= g4["ho_total"] * 95
        and g4["ho_tri_bogus_abs"] * 100 >= g4["ho_total"] * 98
        and len(rec_rows) == 6
    ),
    "am_g5_lattice_zero_stale_zero_dormant_zero_echo_zero_norm": (
        g5["seeds"] == 32 and g5["axon_ops_sent"] == 128
        and g5["dormant_region_bytes"] == 0
        and g5["stale_leaked"] == 0 and g5["stale_rejected"] == 32
        and g5["echo_poisons_blocked"] == 32 and g5["dup_suppressed"] == 128
        and g5["norm_viols"] == 0 and g5["ops_applied_ok"] == 128
    ),
}

out = {
    "checks": checks,
    "passed": sum(1 for v in checks.values() if v),
    "total": len(checks),
    "mismatches": sum(1 for v in checks.values() if not v),
}
print(json.dumps(out, indent=2))
sys.exit(0 if out["mismatches"] == 0 else 1)
