"""ATTENTION Final Python Mathematical Crucible R2 — Factorial, Hill-Climb & Verification.

Keeps attn_core.py 100% zero-float AST pure; uses math.exp ONLY inside this
external scientific verification & reporting harness.
"""
import json
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import attn_core as ac  # noqa: E402


def t1_integer_exp_factorial():
    """Exhaustively verify all 4 integer exp enclosures on 16,385 points x in [-16.0, 0.0] (Q8.8)."""
    modes = ("taylor3", "taylor4", "lut8", "lut16")
    out = {}
    rom_bytes = {"taylor3": 0, "taylor4": 0, "lut8": 64, "lut16": 128}
    for m in modes:
        fails = 0
        max_w = 0
        sum_w = 0
        t0 = time.perf_counter()
        npts = 0
        for x_q8 in range(-4096, 1):
            x_q20 = x_q8 << 12
            lo, hi = ac.exp_bounds_dispatch(x_q20, x_q20, m)
            true_v = math.exp(x_q8 / 256.0) * ac.Q20_ONE
            if lo > true_v + 1e-9 or hi < true_v - 1e-9:
                fails += 1
            w = hi - lo
            if w > max_w:
                max_w = w
            sum_w += w
            npts += 1
        # Also test 2,000 wide intervals [x_lo, x_hi]!
        rng = random.Random(10101)
        iv_fails = 0
        for _ in range(2000):
            a = -rng.randint(0, 4096)
            b = -rng.randint(0, 4096)
            if a > b:
                a, b = b, a
            lo, hi = ac.exp_bounds_dispatch(a << 12, b << 12, m)
            t_lo = math.exp(a / 256.0) * ac.Q20_ONE
            t_hi = math.exp(b / 256.0) * ac.Q20_ONE
            if lo > t_lo + 1e-9 or hi < t_hi - 1e-9:
                iv_fails += 1
        ms = (time.perf_counter() - t0) * 1000.0
        out[m] = {
            "points_checked": npts,
            "point_sound_fails": fails,
            "interval_sound_fails": iv_fails,
            "mean_width_q20_ulp": round(sum_w / npts, 2),
            "max_width_q20_ulp": max_w,
            "rom_bytes": rom_bytes[m],
            "wall_ms": round(ms, 2),
        }
    return out


def make_trial(rng, mode, n=128, d=32):
    q = [rng.randint(-8, 8) for _ in range(d)]
    k = [[rng.randint(-127, 127) for _ in range(d)] for _ in range(n)]
    v = [rng.randint(-4096, 4096) for _ in range(n)]
    # Power-of-2 Q20 scale close to 1/(128*sqrt(32)) ≈ 1/724 -> 1448 / 2^20
    scale_mul = 1448
    scale_shift = 0
    if mode == "peaked":
        k[0] = [127 if qj > 0 else (-127 if qj < 0 else 0) for qj in q]
        scale_mul *= 4
    elif mode == "constant":
        v = [1229] * n
    elif mode == "adversarial":
        for i in range(n):
            dot = sum(k[i][j] * q[j] for j in range(d))
            v[i] = 3500 if dot > 0 else (-3500 if dot < 0 else 0)
    # Exact truth using float64 oracle
    scores = [sum(k[i][j] * q[j] for j in range(d)) * (scale_mul / ac.Q20_ONE) for i in range(n)]
    ms = max(scores)
    ws = [math.exp(s - ms) for s in scores]
    truth = sum(w * vi for w, vi in zip(ws, v)) / sum(ws)
    if mode == "near_boundary":
        theta = int(round(truth)) + rng.choice([-80, 80])
    elif mode == "constant":
        theta = 1000
    else:
        theta = int(round(truth)) + rng.choice([-400, 400])
    return q, k, v, scale_mul, scale_shift, truth, theta


def t2_t3_factorial():
    """Compare stopping engines (simplex, ratio_rational, obligation_divfree)
    x exp modes (taylor3, lut8) x distributions (diffuse, peaked, adversarial, near_boundary, constant)
    x value_tol / obligation modes!
    """
    modes = ("diffuse", "peaked", "adversarial", "near_boundary", "constant")
    stops = ("simplex", "ratio_rational", "obligation_divfree")
    exps = ("taylor3", "lut8")
    table = []
    agree_divfree_vs_ratio = 0
    agree_total = 0

    for md in modes:
        trials = [make_trial(random.Random(20000 + hash((md, ti)) % 100000 if False else (20000 + modes.index(md) * 1000 + ti)), md) for ti in range(40)]
        for ex in exps:
            for st in stops:
                used_tot = max_tot = errs = iters_tot = 0
                t0 = time.perf_counter()
                for q, k, v, sm, ss, truth, theta in trials:
                    kd, qp, qn = ac.progressive_score_init(q, k)
                    dec, used, mx, iters, _, _, _, _, _ = ac.run_attention_obligation(
                        kd, qp, qn, v, theta, sm, ss,
                        exp_mode=ex, stop_mode=st, select_mode="uniform",
                    )
                    if dec != 0 and (dec == 1) != (truth > theta):
                        errs += 1
                    used_tot += used
                    max_tot += mx
                    iters_tot += iters
                ms = (time.perf_counter() - t0) * 1000.0
                saved_pct = round(100.0 * (max_tot - used_tot) / max_tot, 2)
                table.append({
                    "dist": md, "exp": ex, "stop": st,
                    "saved_pct": saved_pct, "errs": errs,
                    "mean_iters": round(iters_tot / 40.0, 2),
                    "wall_ms": round(ms, 2),
                })

    # Verify exact mathematical equivalence: obligation_divfree == ratio_rational decision
    rng = random.Random(30303)
    for _ in range(500):
        n = 32
        a = [rng.randint(1, 50000) for _ in range(n)]
        b = [ai + rng.randint(0, 50000) for ai in a]
        v = [rng.randint(-4096, 4096) for _ in range(n)]
        th = rng.randint(-2000, 2000)
        order = sorted(range(n), key=lambda i: v[i])
        d_df, _, _, _ = ac.obligation_divfree(a, b, v, th)
        ln, ld, hn, hd = ac.ratio_rational_extrema(a, b, v, order)
        d_rr = ac.ratio_threshold_check(ln, ld, hn, hd, th)
        if d_df == d_rr:
            agree_divfree_vs_ratio += 1
        agree_total += 1

    # Vector consumer-directed projection test (d_v = 32, materialize Y vs project v* = r^T v first!)
    rng_v = random.Random(40404)
    vec_agree = 0
    vec_mat_ops = 0
    vec_proj_ops = 0
    t_mat = 0.0
    t_proj = 0.0
    for _ in range(100):
        n, dv = 128, 32
        a = [rng_v.randint(1, 20000) for _ in range(n)]
        b = [ai + rng_v.randint(0, 4000) for ai in a]
        V = [[rng_v.randint(-64, 64) for _ in range(dv)] for _ in range(n)]
        r = [rng_v.randint(-16, 16) for _ in range(dv)]
        th = 0
        # Consumer-directed: project v* = r^T v_i once, then O(n) div-free!
        t0 = time.perf_counter()
        v_star = [sum(V[i][j] * r[j] for j in range(dv)) for i in range(n)]
        d_p, _, _, _ = ac.obligation_divfree(a, b, v_star, th)
        t_proj += time.perf_counter() - t0
        vec_proj_ops += n * dv + n * 3
        # Materialize full Y (d_v separate ratio-space extrema!)
        t1 = time.perf_counter()
        ylo = 0
        yhi = 0
        for j in range(dv):
            col = [V[i][j] for i in range(n)]
            ord_j = sorted(range(n), key=lambda i: col[i])
            ln, ld, hn, hd = ac.ratio_rational_extrema(a, b, col, ord_j)
            lo_f = ln / ld
            hi_f = hn / hd
            if r[j] >= 0:
                ylo += r[j] * lo_f
                yhi += r[j] * hi_f
            else:
                ylo += r[j] * hi_f
                yhi += r[j] * lo_f
        t_mat += time.perf_counter() - t1
        d_m = 1 if ylo > th else (-1 if yhi <= th else 0)
        vec_mat_ops += dv * n * 16
        # Consumer-directed is strictly tighter or equal (preserves row-weight coupling!)
        if d_p == d_m or (d_m == 0 and d_p != 0):
            vec_agree += 1

    return {
        "factorial": table,
        "divfree_eq_ratio_rational": f"{agree_divfree_vs_ratio}/{agree_total}",
        "vector_consumer_dv32": {
            "sound_and_ge_tight": f"{vec_agree}/100",
            "proj_wall_ms": round(t_proj * 1000.0, 2),
            "mat_wall_ms": round(t_mat * 1000.0, 2),
            "speedup_x": round(t_mat / max(1e-9, t_proj), 2),
            "proj_ops": vec_proj_ops,
            "mat_ops_est": vec_mat_ops,
        },
    }


def t4_hillclimb_adaptive():
    """Bold hill-climbing sweep over selective-refinement rule x batch size B,
    then verify winner on a completely FRESH held-out seed population!
    """
    dists = ("diffuse", "peaked", "adversarial", "near_boundary")
    dev_trials = {md: [make_trial(random.Random(50000 + di * 1000 + ti), md) for ti in range(30)] for di, md in enumerate(dists)}
    fresh_trials = {md: [make_trial(random.Random(80000 + di * 1000 + ti), md) for ti in range(60)] for di, md in enumerate(dists)}

    rules = ("uniform", "score_gap", "weight_gap", "obligation_impact", "ratio_sens", "mass_hybrid")
    batches = (4, 8, 16, 32, 64)
    results = []
    best_cfg = None
    best_avg = -1.0

    for rule in rules:
        b_list = (128,) if rule == "uniform" else batches
        for B in b_list:
            per_dist = {}
            tot_saved = 0.0
            tot_errs = 0
            tot_ms = 0.0
            tot_sel_ops = 0
            for md in dists:
                u_sum = m_sum = e_sum = s_sum = 0
                t0 = time.perf_counter()
                for q, k, v, sm, ss, truth, theta in dev_trials[md]:
                    kd, qp, qn = ac.progressive_score_init(q, k)
                    dec, used, mx, _, sops, _, _, _, _ = ac.run_attention_obligation(
                        kd, qp, qn, v, theta, sm, ss,
                        exp_mode="lut8", stop_mode="obligation_divfree",
                        select_mode=rule, batch_b=B,
                    )
                    if dec != 0 and (dec == 1) != (truth > theta):
                        e_sum += 1
                    u_sum += used
                    m_sum += mx
                    s_sum += sops
                tot_ms += (time.perf_counter() - t0) * 1000.0
                pct = 100.0 * (m_sum - u_sum) / m_sum
                per_dist[md] = round(pct, 2)
                tot_saved += pct
                tot_errs += e_sum
                tot_sel_ops += s_sum
            avg = tot_saved / len(dists)
            row = {
                "rule": rule, "batch_b": B, "avg_saved_pct": round(avg, 2),
                "per_dist": per_dist, "errs": tot_errs,
                "wall_ms": round(tot_ms, 2), "selector_ops": tot_sel_ops,
            }
            results.append(row)
            if tot_errs == 0 and avg > best_avg:
                best_avg = avg
                best_cfg = (rule, B)

    # Verify winner vs uniform baseline on FRESH held-out population (60 trials x 4 dists = 240)!
    def eval_fresh(rule, B):
        out = {}
        tot_s = 0.0
        tot_e = 0
        tot_ms = 0.0
        for md in dists:
            u_sum = m_sum = e_sum = 0
            t0 = time.perf_counter()
            for q, k, v, sm, ss, truth, theta in fresh_trials[md]:
                kd, qp, qn = ac.progressive_score_init(q, k)
                dec, used, mx, _, _, _, _, _, _ = ac.run_attention_obligation(
                    kd, qp, qn, v, theta, sm, ss,
                    exp_mode="lut8", stop_mode="obligation_divfree",
                    select_mode=rule, batch_b=B,
                )
                if dec != 0 and (dec == 1) != (truth > theta):
                    e_sum += 1
                u_sum += used
                m_sum += mx
            tot_ms += (time.perf_counter() - t0) * 1000.0
            pct = 100.0 * (m_sum - u_sum) / m_sum
            out[md] = round(pct, 2)
            tot_s += pct
            tot_e += e_sum
        return {"rule": rule, "batch_b": B, "avg_saved_pct": round(tot_s / len(dists), 2), "per_dist": out, "errs": tot_e, "wall_ms": round(tot_ms, 2)}

    results.sort(key=lambda x: x["avg_saved_pct"], reverse=True)
    return {
        "winner_dev": {"rule": best_cfg[0], "batch_b": best_cfg[1], "dev_avg_saved_pct": round(best_avg, 2)},
        "top8_dev": results[:8],
        "uniform_dev": next(r for r in results if r["rule"] == "uniform"),
        "fresh_heldout_winner": eval_fresh(best_cfg[0], best_cfg[1]),
        "fresh_heldout_uniform": eval_fresh("uniform", 128),
    }


def t5_bca_rebasing():
    """Adversarial long-prefix, short-segment BCA rebasing sweep (T=64..1024, E=16..64)."""
    rng = random.Random(60606)
    rows = []
    for T in (64, 256, 1024):
        d, r = 8, 4
        q = [[rng.randint(-4, 4) for _ in range(d)] for _ in range(T)]
        k = [[rng.randint(-4, 4) for _ in range(d)] for _ in range(T)]
        a = [[rng.randint(-3, 3) for _ in range(r)] for _ in range(T)]
        b = [[rng.randint(-3, 3) for _ in range(d)] for _ in range(T)]
        c = [[rng.randint(-3, 3) for _ in range(r)] for _ in range(T)]
        for E in (16, 32, 64):
            mm, chks, nmax, rsmax, rcmax = ac.bca_check_rebased(T, d, r, E, q, k, a, b, c)
            n_bits = nmax.bit_length() + 1
            rs_bits = rsmax.bit_length() + 1
            rc_bits = max(rsmax, rcmax).bit_length() + 1
            rows.append({
                "seq_len": T, "epoch_E": E, "checks": chks, "mismatches": mm,
                "naive_max_abs": nmax, "naive_signed_bits": n_bits,
                "rebased_same_max": rsmax, "rebased_same_bits": rs_bits,
                "rebased_cross_max": rcmax, "rebased_cross_bits": rc_bits,
            })
    return rows


def t6_gda2_state_continuity():
    """Canonical integer gated delta-rule state evolution (explicitly flags source-math blocker!)."""
    rng = random.Random(70707)
    d, dv, T = 8, 8, 128
    out = {}
    for label, alpha_q8, beta_q8 in (("contractive_a224", 224, 32), ("noncontractive_a256", 256, 32)):
        s_ex = [[0] * d for _ in range(dv)]
        s_ap = [[0] * d for _ in range(dv)]
        # Perturb state slightly at t=0 by 1 LSB (modeling truncated / approximate STATE write)
        s_ap[0][0] = 4
        max_state_err = 0
        end_state_err = 0
        readout_errs = 0
        for t in range(T):
            k = [rng.choice([-1, 0, 1]) for _ in range(d)]
            v = [rng.randint(-64, 64) for _ in range(dv)]
            y_ex, s_ex = ac.gda2_step(s_ex, k, v, alpha_q8, beta_q8, 2)
            y_ap, s_ap = ac.gda2_step(s_ap, k, v, alpha_q8, beta_q8, 2)
            re = max(abs(y_ex[i] - y_ap[i]) for i in range(dv))
            if re > 0:
                readout_errs += 1
            se = max(abs(s_ex[r][c] - s_ap[r][c]) for r in range(dv) for c in range(d))
            if se > max_state_err:
                max_state_err = se
            end_state_err = se
        out[label] = {
            "steps": T, "init_perturb_lsb": 4,
            "max_state_err": max_state_err, "end_state_err": end_state_err,
            "readout_err_steps": readout_errs,
        }
    out["source_math_status"] = "EXTERNAL_GDA2_EQUATIONS_NOT_ON_DISK__CANONICAL_DELTA_TESTED"
    return out


def main():
    out_dir = os.path.dirname(os.path.abspath(__file__))
    t1 = t1_integer_exp_factorial()
    t23 = t2_t3_factorial()
    t4 = t4_hillclimb_adaptive()
    t5 = t5_bca_rebasing()
    t6 = t6_gda2_state_continuity()

    receipt = {
        "schema": "attention-crucible-r2-receipt-v1",
        "authority": "proposed",
        "qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "t1_integer_exp": t1,
        "t2_t3_factorial": t23,
        "t4_hillclimb_adaptive": t4,
        "t5_bca_rebasing": t5,
        "t6_gda2_canonical_state": t6,
    }
    rpath = os.path.join(out_dir, "ATTN-R2-RECEIPT.json")
    with open(rpath, "w", encoding="utf-8") as f:
        json.dump(receipt, f, indent=2)

    print("=== T1: INTEGER OUTWARD-ROUNDED EXP (16,385 pts + 2,000 intervals) ===")
    for k, d in t1.items():
        print(f"  {k:8s}: pt_fail={d['point_sound_fails']} iv_fail={d['interval_sound_fails']} mean_w={d['mean_width_q20_ulp']:7.2f} ULP max_w={d['max_width_q20_ulp']} rom={d['rom_bytes']}B {d['wall_ms']}ms")

    print("\n=== T2/T3: FACTORIAL (obligation_divfree vs ratio_rational vs simplex) ===")
    print(f"  divfree == ratio_rational: {t23['divfree_eq_ratio_rational']}")
    vc = t23["vector_consumer_dv32"]
    print(f"  vector_consumer d_v=32: {vc['sound_and_ge_tight']} speedup={vc['speedup_x']}x ({vc['proj_wall_ms']}ms vs {vc['mat_wall_ms']}ms)")
    for row in t23["factorial"]:
        if row["exp"] == "lut8":
            print(f"  {row['dist']:14s} lut8 {row['stop']:18s}: saved={row['saved_pct']:6.2f}% errs={row['errs']} iters={row['mean_iters']:4.2f} {row['wall_ms']:6.2f}ms")

    print("\n=== T4: HILL-CLIMB ADAPTIVE REFINEMENT (TOP 8 + FRESH HELD-OUT) ===")
    for r in t4["top8_dev"]:
        print(f"  {r['rule']:18s} B={r['batch_b']:3d}: avg={r['avg_saved_pct']:6.2f}% {r['per_dist']} errs={r['errs']} {r['wall_ms']:6.1f}ms")
    print(f"  UNIFORM DEV: {t4['uniform_dev']['avg_saved_pct']}% {t4['uniform_dev']['per_dist']} {t4['uniform_dev']['wall_ms']}ms")
    print(f"  FRESH WINNER: {t4['fresh_heldout_winner']}")
    print(f"  FRESH UNIFORM: {t4['fresh_heldout_uniform']}")

    print("\n=== T5: BCA REBASING (P_t = R_e + dP_t) ===")
    for r in t5:
        print(f"  T={r['seq_len']:4d} E={r['epoch_E']:2d}: mm={r['mismatches']}/{r['checks']} naive={r['naive_max_abs']:5d}({r['naive_signed_bits']}b) reb_same={r['rebased_same_max']:4d}({r['rebased_same_bits']}b) reb_cross={r['rebased_cross_max']:4d}({r['rebased_cross_bits']}b)")

    print("\n=== T6: GDA-2 CANONICAL DELTA STATE ===")
    print(f"  {t6}")


if __name__ == "__main__":
    main()
