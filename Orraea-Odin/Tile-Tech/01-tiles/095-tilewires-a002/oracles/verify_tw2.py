#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for tilewires-a002."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, encoding="utf-8") as f:
        d = json.load(f)

    chips = {c["chip"]: c for c in d["chips"]}
    ep = d["endpoint_bytes"]
    chk = d["checks"]
    cp = d["causal_probe"]

    checks = {
        "schema_v1_and_five_chips": (
            d.get("schema") == "tilewires-a002-raw-v1"
            and len(d["chips"]) == 5
            and all(c["drc_ok"] and c["drc_errors"] == 0 and c["delivered"] > 0 and c["refused_crc"] == 0 for c in d["chips"])
        ),
        "all_eight_endpoints_leaner_than_a001": (
            all(ep[k] < ep["monolithic_a001"] for k in ("cap", "walsh", "holo", "qst", "holotsugi", "palindromia", "tubulina", "physis"))
            and ep["holotsugi"] <= 128 and ep["palindromia"] <= 128 and ep["physis"] <= 192
        ),
        "standalone_parity_all_donors": (
            chk["cap_parity"] and chk["walsh_parity"] and chk["holo_parity"]
            and chk["qst_parity"] and chk["physis_parity"] and chk["pal_rewind"]
        ),
        "honest_failure_and_control_acks": (
            chk["holotsugi_honest"] and chk["tub_refuse_bad_q"] and chk["ctl_honest"]
        ),
        "measurement_boundary_and_quant_drc": (
            chk["drc_unmeasured_rej"] and chk["drc_qst_rej"] and chk["drc_ht_rej"]
            and chk["drc_loop_rej"] and chk["drc_port_factor_rej"]
        ),
        "native_ablations_and_lean_anatomy": (
            chk["ablate_freeze_ok"] and chk["ablate_sever_ok"] and chk["ablate_organ_ok"]
            and ep["anatomy_bytes"] < 2048 and ep["anatomy_bytes"] * 100 < ep["tilechip_bytes"]
        ),
        "causal_quant_phase_drives_downstream_cap": (
            chk["causal_quant_to_cap"]
            and cp["r0_tip_len"] != cp["r4_tip_len"]
            and cp["r0_cap_pred"] != cp["r4_cap_pred"]
            and chips["QUANT_MEASURE_R4"]["refused_fence"] == 0
        ),
        "fano_neuro_7_and_serpent_spider_active": (
            chips["FANO_NEURO_7"]["tiles"] == 7 and chips["FANO_NEURO_7"]["wires"] == 14
            and chips["SERPENT_CELL_4"]["wires"] == 5 and chips["SPIDER_CELL_4"]["wires"] == 12
        ),
    }

    failed = [k for k, v in checks.items() if not v]
    res = {"TW2_ORACLE_OK": len(failed) == 0, "failed": failed, "checks": checks}
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(res, f, indent=2)
        f.write("\n")
    print(json.dumps(res, indent=2))
    print(f"TW2_ORACLE_OK={res['TW2_ORACLE_OK']} failed={failed}")
    if failed:
        sys.exit(1)


if __name__ == "__main__":
    main()
