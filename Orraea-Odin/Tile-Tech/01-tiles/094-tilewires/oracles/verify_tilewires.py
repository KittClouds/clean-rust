#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for tilewires-a001."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    chips = {r["chip"]: r for r in d["chips"]}
    sc = d["seam_checks"]
    checks = {
        "exact_64b_packet_and_receipt": d["sizeof_packet_64"] == 64 and d["sizeof_receipt_64"] == 64,
        "all_four_chips_compile_and_deliver": (
            len(chips) == 4
            and all(c["drc_ok"] is True and c["drc_errors"] == 0 and c["delivered"] > 0 and c["refused_crc"] == 0 for c in chips.values())
        ),
        "drc_catches_zero_delay_loop_and_qst_domain": (
            sc["drc_loop_rejected"] is True and sc["drc_qst_quant_rejected"] is True
        ),
        "axon_dendrite_slot32_roundtrip": sc["dendrite_slot_roundtrip"] is True,
        "tubulina_all_four_seams_verified": (
            sc["tub_tau_quiesce_ok"] is True
            and sc["tub_catastrophe_detach_fence"] is True
            and sc["tub_1flip_rewind_ack"] is True
            and sc["tub_2same_refused_contested"] is True
        ),
        "quant_bridge_chip_carries_width2_quantum_wire": chips["QUANT_BRIDGE_CHIP"]["delivered"] >= 48,
    }
    failed = [k for k, v in checks.items() if not v]
    out = {"TW_ORACLE_OK": len(failed) == 0, "failed": failed, "checks": checks}
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"TW_ORACLE_OK={out['TW_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["TW_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
