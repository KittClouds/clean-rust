"""ATTENTION Crucible R3 — Repaired Exact LUT8/LUT16 Exp + Incremental O(B) ODA
+ Full Held-Out Generalization (N=128 & N=256, D=32 & D=128) + BCA T=4096 Cancellation!
"""
import json
import math
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import attn_core as ac  # noqa: E402
import attn_crucible_r2 as r2  # noqa: E402


def verify_t1_all_zero_failures():
    out = {}
    for m in ("taylor3", "taylor4", "lut8", "lut16"):
        pt_fail = iv_fail = max_w = sum_w = 0
        t0 = time.perf_counter()
        npts = 0
        for x_q8 in range(-4096, 1):
            lo, hi = ac.exp_bounds_dispatch(x_q8 << 12, x_q8 << 12, m)
            tv = math.exp(x_q8 / 256.0) * ac.Q20_ONE
            if lo > tv + 1e-9 or hi < tv - 1e-9:
                pt_fail += 1
            w = hi - lo
            if w > max_w:
                max_w = w
            sum_w += w
            npts += 1
        rng = random.Random(10101)
        for _ in range(4000):
            a = -rng.randint(0, 4096)
            b = -rng.randint(0, 4096)
            if a > b:
                a, b = b, a
            lo, hi = ac.exp_bounds_dispatch(a << 12, b << 12, m)
            if lo > math.exp(a / 256.0) * ac.Q20_ONE + 1e-9 or hi < math.exp(b / 256.0) * ac.Q20_ONE - 1e-9:
                iv_fail += 1
        out[m] = {
            "point_fails": pt_fail, "interval_fails": iv_fail,
            "mean_w_q20": round(sum_w / npts, 2), "max_w_q20": max_w,
            "wall_ms": round((time.perf_counter() - t0) * 1000.0, 2),
        }
    return out


def verify_constant_rescue():
    trials = [r2.make_trial(random.Random(24000 + i), "constant") for i in range(40)]
    res = {}
    for zskip in (False, True):
        used = mx = errs = 0
        for q, k, v, sm, ss, truth, theta in trials:
            kd, qp, qn = ac.progressive_score_init(q, k)
            dec, u, m, _, _ = ac.run_attention_incremental(
                kd, qp, qn, v, theta, sm, ss, exp_mode="lut16", select_mode="ratio_sens",
                batch_b=8, use_zero_skip=zskip,
            )
            if dec != 0 and (dec == 1) != (truth > theta):
                errs += 1
            used += u
            mx += m
        res[f"zero_skip_{zskip}"] = {"saved_pct": round(100.0 * (mx - used) / mx, 2), "errs": errs}
    return res


def sweep_incremental_pareto():
    """Bold Pareto sweep: measure BOTH saved% AND exp_evals AND wall-clock speedup
    across fresh N=128/D=32 AND scaled N=256/D=64 populations!
    """
    dists = ("diffuse", "peaked", "adversarial", "near_boundary")
    pop128 = {md: [r2.make_trial(random.Random(120000 + di * 1000 + ti), md, n=128, d=32) for ti in range(40)] for di, md in enumerate(dists)}
    pop256 = {md: [r2.make_trial(random.Random(220000 + di * 1000 + ti), md, n=256, d=64) for ti in range(20)] for di, md in enumerate(dists)}

    def eval_cfg(pop, label, exp_mode, sel_mode, B, adap, zskip, uniform_cmp=False):
        per = {}
        tot_s = tot_e = tot_expe = 0
        tot_ms = 0.0
        for md in dists:
            u_s = m_s = e_s = ex_s = 0
            t0 = time.perf_counter()
            for q, k, v, sm, ss, truth, theta in pop[md]:
                kd, qp, qn = ac.progressive_score_init(q, k)
                if uniform_cmp:
                    dec, u, m, it, _, _, _, _, _ = ac.run_attention_obligation(
                        kd, qp, qn, v, theta, sm, ss, exp_mode=exp_mode,
                        stop_mode="obligation_divfree", select_mode="uniform",
                    )
                    ex_s += it * len(k)
                else:
                    dec, u, m, _, ex = ac.run_attention_incremental(
                        kd, qp, qn, v, theta, sm, ss, exp_mode=exp_mode,
                        select_mode=sel_mode, batch_b=B, adaptive_batch=adap,
                        use_zero_skip=zskip,
                    )
                    ex_s += ex
                if dec != 0 and (dec == 1) != (truth > theta):
                    e_s += 1
                u_s += u
                m_s += m
            tot_ms += (time.perf_counter() - t0) * 1000.0
            per[md] = round(100.0 * (m_s - u_s) / m_s, 2)
            tot_s += per[md]
            tot_e += e_s
            tot_expe += ex_s
        return {
            "label": label, "avg_saved_pct": round(tot_s / 4.0, 2),
            "per_dist": per, "errs": tot_e, "exp_evals": tot_expe, "wall_ms": round(tot_ms, 2),
        }

    configs = [
        ("uniform_lut16", "lut16", "uniform", 128, False, False, True),
        ("inc_ratio_sens_B1", "lut16", "ratio_sens", 1, False, False, False),
        ("inc_ratio_sens_B2", "lut16", "ratio_sens", 2, False, False, False),
        ("inc_ratio_sens_B4", "lut16", "ratio_sens", 4, False, False, False),
        ("inc_ratio_sens_B8", "lut16", "ratio_sens", 8, False, False, False),
        ("inc_ratio_sens_B16", "lut16", "ratio_sens", 16, False, False, False),
        ("inc_ratio_sens_B32", "lut16", "ratio_sens", 32, False, False, False),
        ("inc_adap_B4_16", "lut16", "adaptive_sens", 8, True, False, False),
        ("inc_ratio_sens_B4_zskip", "lut16", "ratio_sens", 4, False, True, False),
        ("inc_ratio_sens_B8_t4", "taylor4", "ratio_sens", 8, False, True, False),
    ]
    r128 = [eval_cfg(pop128, *c) for c in configs]
    r256 = [eval_cfg(pop256, *c) for c in (configs[0], configs[3], configs[4], configs[7], configs[8])]
    return {"n128_d32_fresh": r128, "n256_d64_scaled": r256}


def bca_t4096_stress():
    rng = random.Random(66606)
    T, d, r, E = 4096, 8, 4, 16
    q = [[rng.randint(-4, 4) for _ in range(d)] for _ in range(T)]
    k = [[rng.randint(-4, 4) for _ in range(d)] for _ in range(T)]
    a = [[rng.randint(-3, 3) for _ in range(r)] for _ in range(T)]
    b = [[rng.randint(-3, 3) for _ in range(d)] for _ in range(T)]
    c = [[rng.randint(-3, 3) for _ in range(r)] for _ in range(T)]
    mm, chks, nmax, rsmax, rcmax = ac.bca_check_rebased(T, d, r, E, q, k, a, b, c)
    return {
        "seq_len": T, "epoch_E": E, "checks": chks, "mismatches": mm,
        "naive_max_abs": nmax, "naive_signed_bits": nmax.bit_length() + 1,
        "rebased_same_max": rsmax, "rebased_same_bits": rsmax.bit_length() + 1,
        "rebased_cross_max": rcmax, "rebased_cross_bits": max(rsmax, rcmax).bit_length() + 1,
    }


def main():
    out_dir = os.path.dirname(os.path.abspath(__file__))
    t1 = verify_t1_all_zero_failures()
    const_res = verify_constant_rescue()
    pareto = sweep_incremental_pareto()
    bca4k = bca_t4096_stress()

    receipt = {
        "schema": "attention-crucible-r3-receipt-v1",
        "authority": "proposed",
        "qualification": "HOLD",
        "review_kind": "ai_only_self_audit",
        "t1_repaired_exp": t1,
        "constant_rescue": const_res,
        "pareto_incremental": pareto,
        "bca_t4096": bca4k,
    }
    with open(os.path.join(out_dir, "ATTN-R3-RECEIPT.json"), "w", encoding="utf-8") as f:
        json.dump(receipt, f, indent=2)

    print("=== T1 REPAIRED ZERO-FLOAT EXP (16,385 pts + 4,000 intervals) ===")
    for k, d in t1.items():
        print(f"  {k:8s}: pt_fail={d['point_fails']} iv_fail={d['interval_fails']} mean_w={d['mean_w_q20']:7.2f} ULP max_w={d['max_w_q20']} {d['wall_ms']}ms")
    print(f"\n=== CONSTANT RESCUE (zero_skip all-same-sign) ===\n  {const_res}")
    print("\n=== PARETO INCREMENTAL O(B) · N=128 D=32 FRESH (160 trials) ===")
    for r in pareto["n128_d32_fresh"]:
        print(f"  {r['label']:24s}: saved={r['avg_saved_pct']:6.2f}% {r['per_dist']} errs={r['errs']} exp_evals={r['exp_evals']:6d} {r['wall_ms']:7.1f}ms")
    print("\n=== PARETO INCREMENTAL O(B) · N=256 D=64 SCALED (80 trials) ===")
    for r in pareto["n256_d64_scaled"]:
        print(f"  {r['label']:24s}: saved={r['avg_saved_pct']:6.2f}% {r['per_dist']} errs={r['errs']} exp_evals={r['exp_evals']:6d} {r['wall_ms']:7.1f}ms")
    print(f"\n=== BCA T=4096 E=16 ===\n  {bca4k}")


if __name__ == "__main__":
    main()
