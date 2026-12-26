#!/usr/bin/env python3
"""Independent Python 3 stdlib oracle for JANUS-A001."""
import json
import sys


def main():
    raw_path, out_path = sys.argv[1], sys.argv[2]
    with open(raw_path, "r", encoding="utf-8") as f:
        d = json.load(f)

    checks = {}
    checks["exact_sizes"] = (
        d["alphabet"] == 80
        and d["planes_bytes"] == 32
        and d["q3_tracker_bytes"] == 176
        and d["receipt_bytes"] == 64
    )
    amap = {r["arm"]: r for r in d["exp_a"]}
    checks["exp_a_mitm_100pct_vs_fwd_rev"] = (
        amap["JANUS_MITM"]["solved"] == amap["JANUS_MITM"]["trials"]
        and amap["JANUS_MITM"]["unseen_ok"] == amap["JANUS_MITM"]["unseen_tot"]
        and amap["JANUS_MITM"]["evals_sum"] <= 12800 * amap["JANUS_MITM"]["trials"]
        and amap["JANUS_MITM"]["solved"] > amap["FWD_ONLY_12800"]["solved"]
        and amap["JANUS_MITM"]["solved"] > amap["REV_ONLY_12800"]["solved"]
    )
    bmap = {(r["target_len"], r["arm"]): r for r in d["exp_b"]}
    checks["exp_b_grow_discovers_exact_len_and_beats_fixed2"] = (
        bmap[(2, "JANUS_GROW")]["growth_events"] == 0
        and bmap[(2, "JANUS_GROW")]["solved"] == 12
        and bmap[(3, "JANUS_GROW")]["solved"] == 12
        and bmap[(3, "JANUS_GROW")]["growth_events"] == 12
        and bmap[(4, "JANUS_GROW")]["solved"] == 12
        and bmap[(4, "JANUS_GROW")]["growth_events"] == 24
        and bmap[(4, "FIXED_2")]["solved"] == 0
    )
    cmap = {(r["faults"], r["arm"]): r for r in d["exp_c"]}
    checks["exp_c_shadow_repair_faster_than_relearn"] = (
        cmap[(1, "JANUS_SHADOW")]["repaired"] == 12
        and cmap[(1, "JANUS_SHADOW")]["loc_exact"] == 12
        and cmap[(1, "JANUS_SHADOW")]["evals_sum"] < cmap[(1, "RELEARN_ALL")]["evals_sum"]
        and cmap[(2, "JANUS_SHADOW")]["repaired"] == 12
        and cmap[(2, "JANUS_SHADOW")]["loc_exact"] == 12
        and cmap[(2, "JANUS_SHADOW")]["evals_sum"] < cmap[(2, "RELEARN_ALL")]["evals_sum"]
    )
    dmap = {r["trap"]: r for r in d["exp_d"]}
    checks["exp_d_traps_honest"] = (
        dmap["LOSSY_BOTTLENECK"]["zero_seam"] == 0
        and dmap["LOSSY_BOTTLENECK"]["min_seam_sum"] > 0
        and dmap["NOISE_8VOTE"]["exact_unseen"] == dmap["NOISE_8VOTE"]["unseen_tot"]
        and dmap["NOISE_8VOTE"]["exact_unseen"] > dmap["NOISE_1PAIR"]["exact_unseen"]
    )

    failed = [k for k, v in checks.items() if not v]
    out = {
        "JANUS_ORACLE_OK": len(failed) == 0,
        "failed": failed,
        "checks": checks,
        "gauge_trap_unseen_ok": dmap["GAUGE_AMBIGUITY"]["exact_unseen"],
        "gauge_trap_unseen_tot": dmap["GAUGE_AMBIGUITY"]["unseen_tot"],
        "gauge_trap_latent_match": dmap["GAUGE_AMBIGUITY"]["latent_match"],
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)
    print(json.dumps(out, indent=2))
    print(f"JANUS_ORACLE_OK={out['JANUS_ORACLE_OK']} failed={failed}")
    sys.exit(0 if out["JANUS_ORACLE_OK"] else 1)


if __name__ == "__main__":
    main()
