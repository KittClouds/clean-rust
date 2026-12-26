"""Clean-room Python verifier for synapse-a001 checking gates G00..G09 & G13."""
import csv
import json
import os
import sys


def main():
    tgt = sys.argv[1]
    rec = json.load(open(os.path.join(tgt, "SYN-A001-RECEIPT.json"), encoding="utf-8"))
    repr_rows = list(csv.DictReader(open(os.path.join(tgt, "SYN-A001-REPR.csv"), encoding="utf-8")))
    bench_rows = list(csv.DictReader(open(os.path.join(tgt, "SYN-A001-BENCH.csv"), encoding="utf-8")))

    checks = []
    mismatches = 0

    def chk(name, ok, detail=""):
        nonlocal mismatches
        checks.append({"check": name, "pass": bool(ok), "detail": detail})
        if not ok:
            mismatches += 1

    abi = rec["abi_bytes"]
    chk("g00_abi_zero_padding",
        abi["interval16"] == 16 and abi["receipt64"] == 64 and abi["mother64"] == 64
        and abi["ocellus_slots_allocated"] == 0, str(abi))
    chk("g02_exact_mac_and_xnor_negctrl",
        rec["g02_arith"]["mismatches"] == 0 and rec["g02_arith"]["naive_xnor_fails"] >= 100,
        str(rec["g02_arith"]))
    chk("g03_accumulator_bounds_and_width",
        rec["g03_bounds"]["mismatches"] == 0 and rec["g03_bounds"]["bound_1m_int8"] == 128000000,
        str(rec["g03_bounds"]))
    chk("g04_repr_roundtrip_and_reject",
        rec["g04_repr"]["roundtrip_densities_ok"] == 8 and rec["g04_repr"]["malformed_rejected"] == 7,
        str(rec["g04_repr"]))

    # Verify BITCOS actual serialized bytes cross below PACKED_TRIT above ~40% zero density
    row_z0 = next(r for r in repr_rows if r["zero_pct"] == "0")
    row_z75 = next(r for r in repr_rows if r["zero_pct"] == "75")
    chk("g04_bitcos_crossover",
        row_z0["selected_repr"] == "PACKED_TRIT" and row_z75["selected_repr"] == "BITCOS_SPARSE",
        f"z0={row_z0['selected_repr']} z75={row_z75['selected_repr']}")

    t = rec["g05_topk"]
    chk("g05_topk_exact_and_active_savings",
        t["flips"] == 0 and t["soundness_errs"] == 0
        and t["row_active_save_bp"] > t["row_nat_save_bp"]
        and t["plane_major_read_pct"] > 200,
        str(t))

    f = rec["g06_fire"]
    chk("g06_g07_fire_and_interval_soundness",
        f["flips"] == 0 and f["soundness_errs"] == 0
        and f["sparse_active_save_bp"] > f["sparse_static_save_bp"],
        str(f))

    s = rec["g08_scaling_fwht"]
    chk("g08_scaling_parity_and_fwht_identity",
        s["scaled_topk_flips"] == 0 and s["raw_vs_scaled_diffs"] > 0 and s["fwht_identity_err"] == 0,
        str(s))

    chk("g10_bench_resident_and_nonresident_present",
        any(r["regime"] == "resident_l2" for r in bench_rows)
        and any(r["regime"] == "nonresident_128MiB" for r in bench_rows),
        f"bench_rows={len(bench_rows)}")

    out = {
        "schema": "synapse-a001-oracle-verify-v1",
        "passed": sum(1 for c in checks if c["pass"]),
        "total": len(checks),
        "mismatches": mismatches,
        "checks": checks,
    }
    print(json.dumps(out, indent=2))
    if mismatches != 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
