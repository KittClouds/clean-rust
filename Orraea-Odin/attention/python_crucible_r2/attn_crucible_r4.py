"""ATTENTION Crucible R4 — Final Pareto Lock (B=32/64 + zskip + taylor4)
+ End-to-End Vector Consumer-Directed Attention (d_v=32, zero Y materialization!).
"""
import json
import os
import random
import sys
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import attn_core as ac  # noqa: E402
import attn_crucible_r2 as r2  # noqa: E402


def main():
    out_dir = os.path.dirname(os.path.abspath(__file__))
    dists = ("diffuse", "peaked", "adversarial", "near_boundary")
    pop128 = {md: [r2.make_trial(random.Random(320000 + di * 1000 + ti), md, n=128, d=32) for ti in range(40)] for di, md in enumerate(dists)}
    pop256 = {md: [r2.make_trial(random.Random(420000 + di * 1000 + ti), md, n=256, d=64) for ti in range(30)] for di, md in enumerate(dists)}

    def eval_set(pop, label, exp_mode, B, zskip, uniform=False):
        per = {}
        ts = te = tex = 0
        tms = 0.0
        for md in dists:
            u_s = m_s = e_s = ex_s = 0
            t0 = time.perf_counter()
            for q, k, v, sm, ss, truth, theta in pop[md]:
                kd, qp, qn = ac.progressive_score_init(q, k)
                if uniform:
                    dec, u, m, it, _, _, _, _, _ = ac.run_attention_obligation(
                        kd, qp, qn, v, theta, sm, ss, exp_mode=exp_mode,
                        stop_mode="obligation_divfree", select_mode="uniform",
                    )
                    ex_s += it * len(k)
                else:
                    dec, u, m, _, ex = ac.run_attention_incremental(
                        kd, qp, qn, v, theta, sm, ss, exp_mode=exp_mode,
                        select_mode="ratio_sens", batch_b=B, use_zero_skip=zskip,
                    )
                    ex_s += ex
                if dec != 0 and (dec == 1) != (truth > theta):
                    e_s += 1
                u_s += u
                m_s += m
            tms += (time.perf_counter() - t0) * 1000.0
            per[md] = round(100.0 * (m_s - u_s) / m_s, 2)
            ts += per[md]
            te += e_s
            tex += ex_s
        return {"label": label, "avg_saved_pct": round(ts / 4.0, 2), "per_dist": per, "errs": te, "exp_evals": tex, "wall_ms": round(tms, 2)}

    cfgs = [
        ("uniform_lut16", "lut16", 128, False, True),
        ("ratio_sens_B16_t4_z", "taylor4", 16, True, False),
        ("ratio_sens_B32_t4_z", "taylor4", 32, True, False),
        ("ratio_sens_B32_l16_z", "lut16", 32, True, False),
        ("ratio_sens_B64_t4_z", "taylor4", 64, True, False),
        ("ratio_sens_B8_t4_z", "taylor4", 8, True, False),
    ]
    r128 = [eval_set(pop128, *c) for c in cfgs]
    r256 = [eval_set(pop256, *c) for c in cfgs]

    # Re-verify divfree == ratio_rational equivalence after all-same-sign rescue!
    rng = random.Random(30303)
    eq_cnt = 0
    for _ in range(1000):
        n = 32
        a = [rng.randint(0, 50000) for _ in range(n)]
        b = [ai + rng.randint(1, 50000) for ai in a]
        v = [rng.randint(-4096, 4096) for _ in range(n)]
        th = rng.randint(-5000, 5000) # includes all-positive and all-nonpos cases!
        order = sorted(range(n), key=lambda i: v[i])
        d_df, _, _, _ = ac.obligation_divfree(a, b, v, th)
        ln, ld, hn, hd = ac.ratio_rational_extrema(a, b, v, order)
        d_rr = ac.ratio_threshold_check(ln, ld, hn, hd, th)
        if d_df == d_rr:
            eq_cnt += 1

    # End-to-end vector consumer-directed attention (N=128, D=32, D_v=32, zero Y materialization!)
    rng_v = random.Random(88888)
    vec_errs = 0
    vec_u_tot = vec_m_tot = 0
    for ti in range(40):
        q, k, _, sm, ss, _, _ = r2.make_trial(rng_v, "diffuse", n=128, d=32)
        V = [[rng_v.randint(-64, 64) for _ in range(32)] for _ in range(128)]
        rv = [rng_v.randint(-8, 8) for _ in range(32)]
        v_star = [sum(V[i][j] * rv[j] for j in range(32)) for i in range(128)]
        kd, qp, qn = ac.progressive_score_init(q, k)
        dec, u, m, _, _ = ac.run_attention_incremental(
            kd, qp, qn, v_star, 0, sm, ss, exp_mode="taylor4",
            select_mode="ratio_sens", batch_b=32, use_zero_skip=True,
        )
        # Exact float check
        import math
        sc = [sum(k[i][j] * q[j] for j in range(32)) * (sm / ac.Q20_ONE) for i in range(128)]
        ms = max(sc)
        ws = [math.exp(s - ms) for s in sc]
        z_true = sum(w * vs for w, vs in zip(ws, v_star)) / sum(ws)
        if dec != 0 and (dec == 1) != (z_true > 0):
            vec_errs += 1
        vec_u_tot += u
        vec_m_tot += m

    out = {
        "schema": "attention-crucible-r4-receipt-v1",
        "authority": "proposed",
        "qualification": "HOLD",
        "n128_d32": r128,
        "n256_d64": r256,
        "divfree_eq_ratio_rational_incl_samesign": f"{eq_cnt}/1000",
        "vec_consumer_e2e_dv32": {
            "trials": 40, "errs": vec_errs,
            "saved_pct": round(100.0 * (vec_m_tot - vec_u_tot) / vec_m_tot, 2),
        },
    }
    with open(os.path.join(out_dir, "ATTN-R4-RECEIPT.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=2)

    print("=== R4 N=128 D=32 FRESH (160 trials) ===")
    for r in r128:
        print(f"  {r['label']:22s}: saved={r['avg_saved_pct']:6.2f}% {r['per_dist']} errs={r['errs']} exp={r['exp_evals']:6d} {r['wall_ms']:7.1f}ms")
    print("\n=== R4 N=256 D=64 FRESH (120 trials) ===")
    for r in r256:
        print(f"  {r['label']:22s}: saved={r['avg_saved_pct']:6.2f}% {r['per_dist']} errs={r['errs']} exp={r['exp_evals']:6d} {r['wall_ms']:7.1f}ms")
    print(f"\n  divfree == ratio_rational (incl same-sign): {eq_cnt}/1000")
    print(f"  vec_consumer_e2e_dv32: {out['vec_consumer_e2e_dv32']}")


if __name__ == "__main__":
    main()
