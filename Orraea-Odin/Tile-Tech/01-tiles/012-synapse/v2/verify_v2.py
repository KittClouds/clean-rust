"""Clean-room verifier for SYNAPSE-Omega-v2 frontier gates."""
import json
import os
import sys


def main():
    d = json.load(open(os.path.join(sys.argv[1], "SYN-V2-RECEIPT.json"), encoding="utf-8"))
    checks = []
    mm = 0

    def chk(name, ok, detail=""):
        nonlocal mm
        checks.append({"check": name, "pass": bool(ok), "detail": detail})
        if not ok:
            mm += 1

    o1 = d["omega01_act_precision"]
    chk("omega01_act_weighted_beats_weight_only",
        o1["act_weighted_p2_bp"] < o1["weight_only_p2_bp"]
        and o1["act_weighted_outliers_caught"] > o1["weight_only_outliers_caught"],
        str(o1))

    o3 = d["omega03_06_int8_certs"]
    chk("omega03_rem_mask_sound_and_tighter",
        o3["rem_mask_flips"] == 0 and o3["rem_mask_sound_err"] == 0
        and o3["rem_mask_done"] < o3["active_static_done"],
        f"rem={o3['rem_mask_done']} vs static={o3['active_static_done']}")

    chk("omega06_naf_exact_and_sparser",
        o3["naf_rt_errs"] == 0 and o3["naf_adj_viols"] == 0
        and o3["naf_flips"] == 0 and o3["naf_sound_err"] == 0
        and o3["naf_bits_256"] < o3["tc_bits_256"],
        f"naf_done={o3['naf_done']} bits={o3['naf_bits_256']}/{o3['tc_bits_256']}")

    o4 = d["omega04_lif_recurrent"]
    chk("omega04_certified_lif_exact_trajectory",
        o4["cert_spike_mm"] == 0 and o4["cert_v_mm"] == 0
        and o4["cert_planes_done"] < o4["cert_planes_total"]
        and (o4["broken_spike_mm"] > 0 or o4["broken_v_mm"] > 0),
        str(o4))

    o5 = d["omega05_geometry_nmse_bp"]
    chk("omega05_unconfounded_geometry_present",
        len(o5["mixed"]) == 5 and len(o5["same"]) == 5, str(o5))

    out = {"schema": "synapse-v2-oracle-verify-v1", "passed": sum(1 for c in checks if c["pass"]),
           "total": len(checks), "mismatches": mm, "checks": checks}
    print(json.dumps(out, indent=2))
    if mm != 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
