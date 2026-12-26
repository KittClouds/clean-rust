"""Clean-room verifier for ACT-Omega-v2 frontier gates (incl. 64B 32-seg SiLU check!)."""
import json
import math
import os
import struct
import sys


def main():
    tgt = sys.argv[1]
    d = json.load(open(os.path.join(tgt, "ACT-V2-RECEIPT.json"), encoding="utf-8"))
    s32 = struct.unpack("<65536i", open(os.path.join(tgt, "silu32seg_65536.bin"), "rb").read())
    s32_max = 0
    for i in range(65536):
        xf = (i - 32768) / 256.0
        rs = round(256.0 * (xf / (1.0 + math.exp(-xf)) if xf >= -40.0 else 0.0))
        e = abs(s32[i] - rs)
        if e > s32_max:
            s32_max = e

    checks = []
    mm = 0

    def chk(name, ok, detail=""):
        nonlocal mm
        checks.append({"check": name, "pass": bool(ok), "detail": detail})
        if not ok:
            mm += 1

    o1 = d["omega01_pds"]
    chk("omega01_pds_improves_over_base_and_preserves_64",
        o1["opt_sum"] <= o1["pass2_sum"] < o1["base_sum"] and o1["opt"][3] == o1["base"][3],
        str(o1))
    o2 = d["omega02_marginal"]
    chk("omega02_marginal_exact64_zero_errs",
        o2["exact64_errs"] == 0 and o2["max_width"][3] == 0, str(o2))
    o3 = d["omega03_relational"]
    chk("omega03_relational_self_gate_nonneg_and_tighter",
        o3["self_gate_neg_viols"] == 0 and o3["joint_widths"][0] < o3["box_widths"][0],
        str(o3))
    o4 = d["omega04_oda"]
    chk("omega04_oda_zero_mm_and_beats_uniform",
        sum(o4["large_margin_mm"]) == 0 and sum(o4["near_boundary_mm"]) == 0 and sum(o4["random_mm"]) == 0
        and o4["large_margin_used"][3] < o4["large_margin_used"][0],
        str(o4))
    o5 = d["omega05_group_scale"]
    chk("omega05_group_scale_beats_global",
        o5["group_scaled_abs_err"] < o5["global_abs_err"], str(o5))
    chk("omega06_silu32seg_max_ulp", s32_max <= 3, f"silu32seg_max_ulp={s32_max}")

    out = {"schema": "act-v2-oracle-verify-v1", "passed": sum(1 for c in checks if c["pass"]),
           "total": len(checks), "mismatches": mm, "silu32seg_max_ulp": s32_max, "checks": checks}
    print(json.dumps(out, indent=2))
    if mm != 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
