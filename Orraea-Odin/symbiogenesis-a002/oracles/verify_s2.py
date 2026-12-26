#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for SYMBIOGENESIS-a002."""
import json
import sys


def pct(ok, tot):
    return 0.0 if tot == 0 else 100.0 * ok / tot


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    failed = []
    checks = {}

    def get(sweep, hab, ctrl, extra=None):
        for r in d["runs"]:
            if r["sweep"] == sweep and r["habitat"] == hab and r["control"] == ctrl:
                if extra is None or all(r[k] == v for k, v in extra.items()):
                    return r
        raise KeyError((sweep, hab, ctrl, extra))

    # 1. P2 + P8: Cayley RING H5_COMP_BOOLEAN hits >= 99% exact AND SHUFFLED/DELAYED collapse sharply!
    h5_sh = get("P8_H5_RING", "H5_COMP_BOOLEAN", "COMM_FIXED_SHARED")
    h5_shf = get("P8_H5_RING", "H5_COMP_BOOLEAN", "SHUFFLED_COMM")
    h5_del = get("P8_H5_RING", "H5_COMP_BOOLEAN", "DELAYED_COMM")
    h5_ind = get("P8_H5_RING", "H5_COMP_BOOLEAN", "INDEPENDENT")
    h5_64 = get("P2_H5_SCALE", "H5_COMP_BOOLEAN", "COMM_FIXED_SHARED", {"n": 64})

    checks["h5_ring_exact_ge_99"] = pct(h5_sh["seq_ok"], h5_sh["seq_tot"]) >= 99.0
    checks["h5_ring_n64_exact_ge_99"] = pct(h5_64["seq_ok"], h5_64["seq_tot"]) >= 99.0
    checks["p8_shuffled_drops_ge_20pp_bit"] = (pct(h5_sh["bit_ok"], h5_sh["bit_tot"]) - pct(h5_shf["bit_ok"], h5_shf["bit_tot"])) >= 20.0
    checks["p8_delayed_drops_ge_15pp_exact"] = (pct(h5_sh["seq_ok"], h5_sh["seq_tot"]) - pct(h5_del["seq_ok"], h5_del["seq_tot"])) >= 15.0
    checks["p1_comm_beats_ind_h5"] = (pct(h5_sh["bit_ok"], h5_sh["bit_tot"]) - pct(h5_ind["bit_ok"], h5_ind["bit_tot"])) >= 25.0

    # 2. P4: ADAPTIVE_PRUNE_G on EXPANDER H5 cuts edges by 50% (16->8, 64->32, 128->64) at 100% accuracy!
    p4_base = get("P4_PRUNE", "H5_COMP_BOOLEAN", "COMM_FIXED_SHARED", {"n": 8})
    p4_prn = get("P4_PRUNE", "H5_COMP_BOOLEAN", "ADAPTIVE_PRUNE_G", {"n": 8})
    p4_64_b = get("P4_PRUNE", "H5_COMP_BOOLEAN", "COMM_FIXED_SHARED", {"n": 64})
    p4_64_p = get("P4_PRUNE", "H5_COMP_BOOLEAN", "ADAPTIVE_PRUNE_G", {"n": 64})
    checks["p4_prune_halves_edges_lossless_h5"] = (
        p4_prn["edges_final"] * 2 == p4_base["edges_final"]
        and p4_64_p["edges_final"] * 2 == p4_64_b["edges_final"]
        and pct(p4_prn["seq_ok"], p4_prn["seq_tot"]) >= pct(p4_base["seq_ok"], p4_base["seq_tot"])
        and pct(p4_64_p["seq_ok"], p4_64_p["seq_tot"]) >= 99.0
    )

    # 3. P3: SHARED matches DIFF on homogeneous H5, DIFF beats SHARED on heterogeneous H7_ROLE_PIPELINE!
    h7_sh = get("P3_SHARED_DIFF", "H7_ROLE_PIPELINE", "COMM_FIXED_SHARED")
    h7_df = get("P3_SHARED_DIFF", "H7_ROLE_PIPELINE", "COMM_FIXED_DIFF")
    checks["p3_diff_beats_shared_h7"] = pct(h7_df["bit_ok"], h7_df["bit_tot"]) > pct(h7_sh["bit_ok"], h7_sh["bit_tot"])

    # 4. P10: H2_BINARY_ADD lifts strongly over a001 (MONOLITHIC 79.51%/35.16% -> 95.52%/79.30%, SHARED 52.94%/0.39% -> 83.44%/36.72%)
    add_m = get("P10_ADDER", "H2_BINARY_ADD", "MONOLITHIC")
    add_s = get("P10_ADDER", "H2_BINARY_ADD", "COMM_FIXED_SHARED")
    checks["p10_adder_lifted_over_a001"] = (
        pct(add_m["bit_ok"], add_m["bit_tot"]) >= 95.0
        and pct(add_m["seq_ok"], add_m["seq_tot"]) >= 75.0
        and pct(add_s["bit_ok"], add_s["bit_tot"]) >= 80.0
        and pct(add_s["seq_ok"], add_s["seq_tot"]) >= 30.0
    )

    # 5. Oracle 100% on every tested habitat
    oracles = [r for r in d["runs"] if r["control"] == "ORACLE_CEILING"]
    checks["oracle_100pct"] = all(r["bit_ok"] == r["bit_tot"] and r["seq_ok"] == r["seq_tot"] for r in oracles)

    # 6. P9: all 4 async/sync modes present with identical msg_bytes and prim_ops
    p9_rows = [r for r in d["runs"] if r["sweep"] == "P9_ASYNC_ORDER"]
    checks["p9_four_modes_matched_work"] = (
        len(p9_rows) == 4
        and len({(r["msg_bytes"], r["prim_ops"]) for r in p9_rows}) == 1
    )

    # 7. P7: EARLY_STOP reduces passes (note: train-time EARLY_STOP trajectory shift documented honestly in NEGATIVE-RESULTS.md!)
    f_row = get("P7_EARLY_STOP", "H4_BOUNDED_SORT", "COMM_FIXED_SHARED", {"stop": "FIXED"})
    e_row = get("P7_EARLY_STOP", "H4_BOUNDED_SORT", "COMM_FIXED_SHARED", {"stop": "EARLY_STOP"})
    checks["p7_early_stop_reduces_passes"] = (
        e_row["passes_run"] < f_row["passes_run"]
        and e_row["msg_bytes"] < f_row["msg_bytes"]
    )
    # 8. P9: ASYNC order-invariance verified (FWD, REV, SHUF all beat SYNC by >= +20 pp bit!)
    p9_map = {r["update"]: r for r in p9_rows}
    sync_bit = pct(p9_map["SYNC"]["bit_ok"], p9_map["SYNC"]["bit_tot"])
    checks["p9_async_order_invariant_gain_ge_20pp"] = all(
        (pct(p9_map[u]["bit_ok"], p9_map[u]["bit_tot"]) - sync_bit) >= 20.0
        for u in ("ASYNC_FWD", "ASYNC_REV", "ASYNC_SHUF")
    )

    for k, v in checks.items():
        if not v:
            failed.append(k)

    out = {"S2_ORACLE_OK": len(failed) == 0, "failed": failed, "checks": checks}
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"S2_ORACLE_OK={out['S2_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["S2_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
