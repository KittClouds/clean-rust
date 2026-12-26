"""Clean-room external reference oracle for act-a001.
Uses math.exp / math.erf ONLY inside this external Python verification harness
to verify ALL 65,536 Q8.8 outputs emitted by the 100% zero-float Odin binary!
"""
import json
import math
import os
import struct
import sys


def main():
    tgt = sys.argv[1]
    rec = json.load(open(os.path.join(tgt, "ACT-A001-RECEIPT.json"), encoding="utf-8"))
    silu_vals = struct.unpack("<65536i", open(os.path.join(tgt, "silu_65536.bin"), "rb").read())
    gelu_vals = struct.unpack("<65536i", open(os.path.join(tgt, "gelu_65536.bin"), "rb").read())

    silu_max = gelu_max = silu_ssq = gelu_ssq = 0
    for i in range(65536):
        x = i - 32768
        xf = x / 256.0
        rs = round(256.0 * (xf / (1.0 + math.exp(-xf)) if xf >= -40.0 else 0.0))
        rg = round(256.0 * (0.5 * xf * (1.0 + math.erf(xf / math.sqrt(2.0)))))
        es = abs(silu_vals[i] - rs)
        eg = abs(gelu_vals[i] - rg)
        if es > silu_max:
            silu_max = es
        if eg > gelu_max:
            gelu_max = eg
        silu_ssq += es * es
        gelu_ssq += eg * eg

    checks = []
    mm = 0

    def chk(name, ok, detail=""):
        nonlocal mm
        checks.append({"check": name, "pass": bool(ok), "detail": detail})
        if not ok:
            mm += 1

    abi = rec["abi_bytes"]
    chk("g00_abi_zero_padding",
        abi["interval16"] == 16 and abi["receipt64"] == 64 and abi["mother64"] == 64
        and abi["pwl_rom"] == 32 and abi["ocellus_slots_allocated"] == 0, str(abi))
    chk("g03_g04_g05_silu_full_65536",
        silu_max <= 3 and silu_vals[32768] == 0 and silu_vals[0] == 0,
        f"max_ulp={silu_max} ssq={silu_ssq} zero={silu_vals[32768]}")
    chk("g03_g04_g05_gelu_full_65536",
        gelu_max <= 1 and gelu_vals[32768] == 0 and gelu_vals[0] == 0,
        f"max_ulp={gelu_max} ssq={gelu_ssq} zero={gelu_vals[32768]}")
    chk("g02_g06_scalar_and_flexpwl",
        rec["g02_g06_kernels"]["scalar_mismatches"] == 0 and rec["g02_g06_kernels"]["flex_silu_dict"] <= 16,
        str(rec["g02_g06_kernels"]))
    chk("g07_gated_full_width",
        rec["g07_gated"]["prod_errs"] == 0, str(rec["g07_gated"]))
    chk("g08_g09_grid_and_sobol",
        rec["g08_g09_streams"]["grid_mismatches"] == 0
        and rec["g08_g09_streams"]["sobol64_max_err"] < rec["g08_g09_streams"]["corr_negctrl_max_err"],
        str(rec["g08_g09_streams"]))
    chk("g10_dip_aware_vs_naive",
        rec["g10_intervals"]["dip_aware_fails"] == 0 and rec["g10_intervals"]["naive_endpoint_fails"] > 1000,
        str(rec["g10_intervals"]))
    c = rec["g13_composed"]
    chk("g13_composed_decision_parity",
        c["random_mm"] == 0 and c["canc_mm"] == 0 and c["large_margin_mm"] == 0
        and c["soundness_errs"] == 0 and c["large_margin_save_bp"] > 3000,
        str(c))
    chk("g14_wire_malformed_reject",
        rec["g14_wire_reject"]["rejected"] == 6, str(rec["g14_wire_reject"]))

    out = {"schema": "act-a001-oracle-verify-v1", "passed": sum(1 for c in checks if c["pass"]),
           "total": len(checks), "mismatches": mm, "checks": checks}
    print(json.dumps(out, indent=2))
    if mm != 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
