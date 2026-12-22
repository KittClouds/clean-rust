import argparse
import json
import math
import pathlib
from fractions import Fraction
import mpmath

mpmath.mp.dps = 80
TROP_INF = 1 << 60


def trop_mul(a, b):
    out = [[TROP_INF] * 4 for _ in range(4)]
    for i in range(4):
        for k in range(4):
            aik = a[i][k]
            if aik >= TROP_INF:
                continue
            for j in range(4):
                bkj = b[k][j]
                if bkj >= TROP_INF:
                    continue
                s = aik + bkj
                if s > TROP_INF:
                    s = TROP_INF
                if s < out[i][j]:
                    out[i][j] = s
    return out


def chrono_mul(a, b):
    trans = [b["trans"][a["trans"][s]] for s in range(4)]
    haz = [a["haz"][s] | b["haz"][a["trans"][s]] for s in range(4)]
    return {
        "trop": trop_mul(a["trop"], b["trop"]),
        "trans": trans,
        "haz": haz,
        "w": a["w"] | b["w"],
        "c": a["c"] | b["c"],
        "ms": min(a["ms"], b["ms"]),
        "tc": a["tc"] + b["tc"],
        "fl": a["fl"] | b["fl"],
    }


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--candidate", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    data = json.loads(pathlib.Path(args.candidate).read_text(encoding="utf-8"))
    errors = []

    # 1. Check struct invariants
    st = data["structs"]
    if st["chrono_node_bytes"] != 192 or st["chrono_node_align"] != 64 or st["ocellus_receipt_bytes"] != 64:
        errors.append(f"Struct packing mismatch: {st}")

    # 2. FI-G1 · 80-dps mpmath Banach nonlinear fixed-point verification on all 200 exported samples
    g1 = data["fi_g1_banach"]
    if g1["viol_p0"] != 0 or g1["viol_p1"] != 0 or g1["viol_p2"] != 0:
        errors.append(f"Banach Odin self-check violations: {g1['viol_p0']}, {g1['viol_p1']}, {g1['viol_p2']}")
    if not (g1["cave_of_twins_same_base"] and g1["cave_of_twins_split"]):
        errors.append("Cave of Twins inertia split failed")

    banach_checked = 0
    max_ratio_p0 = 0.0
    max_ratio_p1 = 0.0
    for idx, s in enumerate(g1["samples"]):
        M = mpmath.matrix([[mpmath.mpf(repr(v)) for v in row] for row in s["M"]])
        B = mpmath.matrix([[mpmath.mpf(repr(v)) for v in row] for row in s["B"]])
        b = mpmath.matrix([mpmath.mpf(repr(v)) for v in s["b"]])
        alpha = mpmath.mpf(repr(s["alpha"]))
        x = mpmath.matrix([mpmath.mpf(repr(v)) for v in s["x1"]])
        # Solve exact nonlinear fixed point to 80 dps via Newton/contraction iterations
        for _ in range(120):
            Mx = M * x
            r = mpmath.matrix([b[i] - (Mx[i] + alpha * (x[i] ** 2) / (1 + x[i] ** 2)) for i in range(4)])
            step = B * r
            x = x + step
            if max(abs(step[i]) for i in range(4)) < mpmath.mpf("1e-70"):
                break
        res_check = M * x
        max_res = max(abs(b[i] - (res_check[i] + alpha * (x[i] ** 2) / (1 + x[i] ** 2))) for i in range(4))
        if max_res > mpmath.mpf("1e-60"):
            errors.append(f"Banach oracle failed to converge idx={idx} res={max_res}")
            continue
        x0 = mpmath.matrix([mpmath.mpf(repr(v)) for v in s["x0"]])
        x1 = mpmath.matrix([mpmath.mpf(repr(v)) for v in s["x1"]])
        err0 = max(abs(x[i] - x0[i]) for i in range(4))
        err1 = max(abs(x[i] - x1[i]) for i in range(4))
        rho0 = mpmath.mpf(repr(s["rho0"]))
        rho1 = mpmath.mpf(repr(s["rho1"]))
        if err0 > rho0:
            errors.append(f"Banach p0 violation idx={idx}: err={err0} > rho={rho0}")
        if err1 > rho1:
            errors.append(f"Banach p1 violation idx={idx}: err={err1} > rho={rho1}")
        if rho0 > 0:
            max_ratio_p0 = max(max_ratio_p0, float(err0 / rho0))
        if rho1 > 0:
            max_ratio_p1 = max(max_ratio_p1, float(err1 / rho1))
        banach_checked += 1

    # 3. FI-G2 · Chrono-Aegis summary invariants
    g2 = data["fi_g2_aegis"]
    if g2["scalar_simd_mismatches"] != 0 or g2["false_certs"] != 0 or not g2["razor_rejected"]:
        errors.append(f"Aegis check failed: {g2}")
    if g2["ray_errors"] != 0 or g2["segment_violations"] != 0 or g2["path_violations"] != 0:
        errors.append(f"Aegis ray/segment/path violations: {g2}")
    if g2["hit_boost"] < 3.0:
        errors.append(f"Aegis hit_boost < 3.0: {g2['hit_boost']}")

    # 4. FI-G3 · Independent linear replay of 60 Chrono-Rope slice queries
    g3 = data["fi_g3_rope"]
    leaves = g3["init_leaves"]
    rope_replayed = 0
    for chk in g3["init_slice_checks"]:
        acc = leaves[chk["l"]]
        for k in range(chk["l"] + 1, chk["r"]):
            acc = chrono_mul(acc, leaves[k])
        if acc != chk["res"]:
            errors.append(f"Rope linear replay mismatch [{chk['l']}, {chk['r']})")
        rope_replayed += 1
    if not (g3["old_root_immutable"] and g3["div_mismatches"] == 0 and g3["neg_toll_refused"] and g3["trop_sat_ok"] and g3["hazard_preserved"] and g3["frontier_rot_free_100"] and g3["lens_fence_fail_closed"]):
        errors.append("Rope safety invariants failed")

    # 5. FI-G4a · Fate-Cost exact integer oracle (250 races)
    g4 = data["fi_g4_fate_lyap_q40"]
    fate_checked = 0
    for idx, f in enumerate(g4["fate_samples"]):
        costs, rlo, rhi, t0 = f["costs"], f["r_lo"], f["r_hi"], f["t0"]
        min_c = min(costs)
        winners = [i for i, c in enumerate(costs) if c == min_c]
        if len(winners) > 1:
            if f["status"] != 1 or f["winner"] != -1 or int(f["next_change"]) != t0:
                errors.append(f"Fate tie mismatch idx={idx}")
        else:
            opt = winners[0]
            nc = None
            for k in range(len(costs)):
                if k == opt:
                    continue
                dc = costs[k] - costs[opt]
                dr = rhi[opt] - rlo[k]
                if dr > 0:
                    dt = (dc - 1) // dr + 1
                    cand = t0 + dt
                    if nc is None or cand < nc:
                        nc = cand
            exp_nc = (1 << 64) - 1 if nc is None else nc
            if f["status"] != 0 or f["winner"] != opt or int(f["next_change"]) != exp_nc:
                errors.append(f"Fate window mismatch idx={idx}: got={f} exp_nc={exp_nc}")
        fate_checked += 1

    # 6. FI-G4b · Lyapunov 80-dps mpmath oracle (150 regimes) + naive libm log comparison
    lyap_checked = 0
    lyap_max_bracket = 0
    naive_log_errors = 0
    for idx, c in enumerate(g4["lyapunov_cases"]):
        mL = mpmath.mpf(repr(c["L"]))
        md = mpmath.mpf(repr(c["d"]))
        me0 = mpmath.mpf(repr(c["e0"]))
        mg = mpmath.mpf(repr(c["gamma"]))

        def exact_ek(k):
            if mL == 1:
                return me0 + md * k
            return (mL ** k) * me0 + md * ((mL ** k - 1) / (mL - 1))

        st_c = c["status"]
        hs, hb = int(c["h_safe"]), int(c["h_break"])
        if st_c == 0:  # Infinite
            if exact_ek(10000) > mg:
                errors.append(f"Lyapunov UNSOUND infinite claim idx={idx}: {c}")
        elif st_c == 1:  # Finite
            if exact_ek(hs) > mg:
                errors.append(f"Lyapunov UNSOUND h_safe overestimate idx={idx}: {c}")
            if hb <= 10000 and exact_ek(hb) <= mg:
                errors.append(f"Lyapunov UNSOUND h_break underestimate idx={idx}: {c}")
            if hb <= 10000:
                lyap_max_bracket = max(lyap_max_bracket, hb - hs)
        else:
            errors.append(f"Unexpected Lyapunov status idx={idx}: {c}")

        # Diagnostic comparison: naive IEEE-754 floor(log/log) formula (for Hillclimb H6 rejected log!)
        L_f, d_f, e0_f, g_f = c["L"], c["d"], c["e0"], c["gamma"]
        if L_f > 1.0 and e0_f <= g_f:
            try:
                cc = d_f / (L_f - 1.0)
                h_naive = int(math.floor(math.log((g_f + cc) / (e0_f + cc)) / math.log(L_f)))
                if h_naive < 0 or h_naive > 10000000 or exact_ek(min(h_naive, 10000)) > mg:
                    naive_log_errors += 1
            except Exception:
                naive_log_errors += 1
        elif L_f < 1.0 and d_f / (1.0 - L_f) > g_f:
            einf = d_f / (1.0 - L_f)
            h_naive = int(math.floor(math.log((einf - g_f) / (einf - e0_f)) / math.log(L_f)))
            if exact_ek(min(max(0, h_naive), 10000)) > mg:
                naive_log_errors += 1
        lyap_checked += 1

    # 7. FI-G4c · 2,000 exact Fraction i128 -> Q40 checks
    if g4["q40_fast_vs_loop_mismatches"] != 0:
        errors.append(f"Q40 fast vs loop mismatches: {g4['q40_fast_vs_loop_mismatches']}")
    q40_checked = 0
    scale = 1 << 40
    for idx, q in enumerate(g4["q40_samples"]):
        num = int(q["num"])
        den = int(q["den"])
        lo = int(q["lo"])
        hi = int(q["hi"])
        exact = Fraction(num, den)
        if not (Fraction(lo, scale) <= exact <= Fraction(hi, scale)):
            errors.append(f"Q40 enclosure violation idx={idx}")
        if hi - lo > 1:
            errors.append(f"Q40 width > 1 ULP idx={idx}: {hi - lo}")
        q40_checked += 1

    # 8. FI-G5 · Spider dialect checks
    g5 = data["fi_g5_dialect"]
    if not (g5["inf_rejected"] and g5["belnap_contested"] and g5["nb2_g1_invariant"] and g5["ocellus_kind_ok"]):
        errors.append(f"Dialect check failed: {g5}")

    out = {
        "schema": "FIBER-OCELLUS-A001-ORACLE-VERIFY-V01",
        "pass": len(errors) == 0,
        "mismatch_count": len(errors),
        "errors": errors,
        "banach_samples_checked": banach_checked,
        "banach_max_err_over_rho_p0": max_ratio_p0,
        "banach_max_err_over_rho_p1": max_ratio_p1,
        "rope_slices_replayed": rope_replayed,
        "fate_races_checked": fate_checked,
        "lyapunov_cases_checked": lyap_checked,
        "lyapunov_max_bracket_ticks": lyap_max_bracket,
        "lyapunov_naive_log_overestimates_or_errors": naive_log_errors,
        "q40_samples_checked": q40_checked,
        "oracle": "Clean-room Python mpmath (80 dps) + exact Fraction + independent linear Tropical/(M,H) replay",
    }
    pathlib.Path(args.out).write_text(json.dumps(out, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(out, indent=2))
    if errors:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
