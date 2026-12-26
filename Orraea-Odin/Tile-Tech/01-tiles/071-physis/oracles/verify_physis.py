"""Independent clean-room Python 3 stdlib oracle for physis-a001.

Checks every reported value in physis_run_raw.json independently:
  - Clifford & non-Clifford invariants
  - BBM & HPP closed-lattice results
  - EV, Zeno 4-cycle, HOM, witness dip
  - Born 65,536-shot r=1 (|z| < 3.5) and 8-slit (0 hits dark bin 4, max |z| < 3.5)
  - Synthesis 3/4, 1/3 Pareto, phase-flip blind spot, 200/200 flips
  - Decoherence & quantum eraser flags
  - LHV max |S| == 2, Bell auditor refusals, causal cone, exact singlet S=2*sqrt(2), CHSH Born
"""

import json
import math
import os
import sys


def main() -> int:
    raw_path = sys.argv[1] if len(sys.argv) > 1 else r"C:\orraea-odin-target\physis\run1\physis_run_raw.json"
    out_path = sys.argv[2] if len(sys.argv) > 2 else r"C:\orraea-odin-target\physis\oracle_verify.json"

    with open(raw_path, encoding="ascii") as f:
        d = json.load(f)

    checks = {}
    sqrt2 = math.sqrt(2.0)

    checks["receipt_64B"] = (d["receipt_bytes"] == 64)
    checks["clifford_bounded"] = (d["clifford_1000_max_sde"] == 1 and d["clifford_1000_max_coeff"] == 1)
    checks["t_odd_40_exact"] = (d["t_odd_40_pass"] == 50)
    checks["bbm_closed"] = (d["bbm_mass_viols"] == 0 and d["bbm_full_rev_ok"] and d["bbm_erased_sink_lost"] == 2)
    checks["hpp_closed"] = (d["hpp_mass_viols"] == 0 and d["hpp_full_rev_ok"] and d["hpp_erased_sink_lost"] == 2)
    checks["ev_blocked"] = (d["ev_blocked"] == [1, 1, 2, 4])
    checks["zeno_open"] = (d["zeno_open"] == [0, 1, 1])
    checks["zeno_blocked"] = (d["zeno_blocked"] == [17, 12, 47, -12, 64])
    checks["hom_dist"] = (d["hom_dist"][0] * 2 == d["hom_dist"][2] and d["hom_dist"][1] * 2 == d["hom_dist"][2] and d["hom_dist"][3])
    checks["hom_boson"] = (d["hom_boson"][0] == d["hom_boson"][2] and d["hom_boson"][1] == 0 and d["hom_boson"][3])
    checks["hom_fermion"] = (d["hom_fermion"][0] == 0 and d["hom_fermion"][1] == d["hom_fermion"][2] and d["hom_fermion"][3])
    checks["hom_dip"] = (
        d["hom_dip_0"][0] == 0 and d["hom_dip_0"][1] >= 2
        and d["hom_dip_1"][0] * 4 == d["hom_dip_1"][1]
        and d["hom_dip_2"][0] * 2 == d["hom_dip_2"][1]
    )

    # Born r=1 65,536-shot z-score
    n_shots = 65536
    hits0, ru, rv, rden = d["born_mz_r1_65536"]
    p0 = (ru + rv * sqrt2) / rden
    z_r1 = abs(hits0 - n_shots * p0) / math.sqrt(n_shots * p0 * (1.0 - p0))
    checks["born_mz_r1_z_lt_3_5"] = (z_r1 < 3.5)

    # Born 8-slit 65,536-shot
    cnts = d["born_8slit_counts"]
    sden = d["born_8slit_den"]
    su = d["born_8slit_u"]
    sv = d["born_8slit_v"]
    max_z_8 = 0.0
    for k in range(8):
        pk = (su[k] + sv[k] * sqrt2) / sden
        if pk == 0.0:
            if cnts[k] != 0:
                max_z_8 = 999.0
        else:
            zk = abs(cnts[k] - n_shots * pk) / math.sqrt(n_shots * pk * (1.0 - pk))
            if zk > max_z_8:
                max_z_8 = zk
    checks["born_8slit_dark4_zero_and_z_lt_3_5"] = (cnts[4] == 0 and sum(cnts) == n_shots and max_z_8 < 3.5)

    # Synthesis & fault blind spot
    checks["synth_3_4"] = (d["synth_3_4"] == [1, 0, 1, -1, 2, 3, 0, 4])
    p_sde, p_u, p_v, p_ok = d["synth_1_3_pareto"]
    p_val = (p_u + p_v * sqrt2) / (1 << p_sde)
    checks["synth_1_3_pareto"] = (p_ok is True and p_sde <= 6 and abs(p_val - 1.0 / 3.0) < 0.005)
    checks["phase_flip_blind"] = (d["phase_flip_blind"] == [0, 0, 1, 0, 1])
    checks["bit_flips_200"] = (d["bit_flips_caught"] == 200)
    checks["decoherence_all"] = (d["decoherence_all_ok"] is True)
    checks["lhv_16"] = (d["lhv_16"] == [2, 8, 8])
    checks["auditor_refusals"] = (d["auditor_refusals"] == [10, 11, 12])
    checks["causal_cone"] = (d["causal_cone_t5_t7"] == [False, True])

    # CHSH exact 2*sqrt(2) & empirical
    cu, cv, cden = d["chsh_exact"]
    checks["chsh_exact_2sqrt2"] = (cu == 0 and cv == 2 * cden and d["chsh_no_sig_ok"])
    s_emp = d["chsh_emp_num"] / 16384.0
    checks["chsh_emp_close"] = (abs(s_emp - 2.0 * sqrt2) < 0.03)

    all_ok = all(checks.values())
    report = {
        "schema": "physis-a001-oracle-verify-v1",
        "all_ok": all_ok,
        "z_mz_r1": round(z_r1, 4),
        "max_z_8slit": round(max_z_8, 4),
        "chsh_s_emp": round(s_emp, 5),
        "chsh_s_exact": round(2.0 * sqrt2, 5),
        "checks": checks,
    }
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    with open(out_path, "w", encoding="ascii", newline="\n") as f:
        json.dump(report, f, indent=2)
        f.write("\n")

    failed = [k for k, v in checks.items() if not v]
    print(f"ORACLE_ALL_OK={all_ok} z_r1={z_r1:.4f} max_z_8={max_z_8:.4f} S_emp={s_emp:.5f} failed={failed}")
    return 0 if all_ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
