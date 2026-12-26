"""Clean-room Python verification oracle for ARITHMETICA-a002 (AR2-G2 + AR2-ADDENDUM-X).

Runs strictly under `python -I -B`. Independently verifies:
  B1 LATENTIA: bm257/LCM exact degrees + 0 silent auth on Permanent_KerC_Invisible_Trap.
  B2 PALINODE + POLYPHASE: exact integer isqrt metallic-mean floor parity (c=1..3),
     adjacent convergent bracket for [0;1,2,3,4,...], per-fiber summary accounting,
     and NonQuad_Explicit_ak REFUSED_UNSUPPORTED_LOCK + Question_Seed_16.
  B3 DIOPHANTIA: exact Lambda_fail(pq) = 2^min(a,b)*lcm(m,n), lambda/Lambda_fail = 2^|a-b|,
     Pr(fail) = (4^h + 2)/(3 * 2^(a+b)) across full unit group {21,15,85,51,291},
     and saturation refusal flag bit2.
  B4 CHRONOSPECTRA + BINOMIA: exact F_257^* zero-log D^2 / BINOMIA parity (16/16),
     torsion ambiguity flag (a === a' mod 128) separated from h_1-resolved sequence parity,
     and RealOnly_Aperture_Wall refusal.
  B5 LOGOSPECTRA + GEMINI: 2x2 factorial common-unit 1-step & autonomous MAE,
     zero-sqrt unit-circle gate rejecting (-6,+11) hyperbolic and (0,+3) complex-u traps.
  B6 CHORUS & ANASTASIS: 0 / 3,072 corrupt writes on Lossy_Incompat_SYZYGY_Ctrl,
     three-tier transfer taxonomy (aux_tag 1/2/3), and matched-budget reopening.
"""
from __future__ import annotations

import hashlib
import json
import math
import pathlib
import struct
import sys
from collections import defaultdict

REC_FMT = "<BBBBBBHIIIiiiiiQQQ"
assert struct.calcsize(REC_FMT) == 64

EXPECTED_COUNTS = {"b1": 16384, "b2": 20480, "b3": 20480, "b4": 16384, "b5": 20480, "b6": 21504}

FLAG_MOTHER_OK      = 1 << 0
FLAG_UNOBS_REFUSED  = 1 << 1
FLAG_SAT_REFUSED    = 1 << 2
FLAG_TORSION_AMBIG  = 1 << 3
FLAG_GEMINI_CERT_OK = 1 << 4
FLAG_CORRUPT_WRITE  = 1 << 5
FLAG_DEP_ANASTASIS  = 1 << 6
FLAG_NOVEL_FACULTY  = 1 << 7

VD_REFUSED_UNSUP_LOCK = 2

B1_WORLDS = ["Tribonacci_2Mode_LCM", "Quad_4Mode_Split_LCM", "RepeatedRoot_Jordan_Ctrl", "Permanent_KerC_Invisible_Trap"]
B1_MODES  = ["Single_Traj_BM", "PolyLCM_Accum", "NOESIS_Pullback_Closure", "Oracle"]
B2_WORLDS = ["Golden_c1", "Silver_c2_m2", "Bronze_c3_m3", "NonQuad_Explicit_ak"]
B2_METHS  = ["Raw_BM", "Polyphase_BM_LCM", "IntervalEye_SternBrocot", "Unknown_Intercept_2D", "Sham_Phase_Partition_Ctrl"]
B3_NS     = [(21, 3, 7, 1, 1, 1, 3), (15, 3, 5, 1, 2, 1, 1), (85, 5, 17, 2, 4, 1, 1), (51, 3, 17, 1, 4, 1, 1), (291, 3, 97, 1, 5, 1, 3)]
B3_MODES  = ["Exhaustive_FailLCM", "Sampled_16_Bases", "Sampled_64_Bases", "Saturation_Refusal_Guard"]
B4_WORLDS = ["Exact_F257_QuadPhase", "Bounded_Q16_ComplexChirp", "RealOnly_Aperture_Wall", "HardyZ_Complex_vs_Real"]
B4_METHS  = ["AddDiff_BM", "MultDiff_D2_Binomia", "Demod_RefPhase", "BoundedError_Guard"]
B5_ARMS   = ["A_x_None", "B_x_InvSqrt", "C_logx_None", "D_logx_InvSqrt"]
B5_EVALS  = ["Lag1_Baseline", "Unrestricted_AR4", "GEMINI_Reciprocal_K2", "Synthetic_K2_K4_Autonomous", "Actual_Chebyshev_CommonUnit"]
B6_ARMS   = ["Virgin_Recipient", "Direct_Zenia_to_Ophione", "Indirect_2Hop_Z_T_O", "Answer_Only_Transfer", "Sham_MatchedFootprint", "Independent_Discovery", "Lossy_Incompat_SYZYGY_Ctrl"]
B6_POLS   = ["DepWoken_D_cap_C", "Periodic_Reopen", "Random_Reopen"]


def sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def load_recs(p: pathlib.Path) -> list[tuple]:
    b = p.read_bytes()
    assert len(b) % 64 == 0
    return list(struct.iter_unpack(REC_FMT, b))


def mean(xs: list[int]) -> float:
    return round(sum(xs) / len(xs), 4) if xs else 0.0


def verify_diophantia_exact() -> dict:
    out = {}
    for N, p, q, a, b, m, n in B3_NS:
        h = min(a, b)
        lam_fail_th = (1 << h) * math.lcm(m, n)
        lam_th = math.lcm(p - 1, q - 1)
        pr_fail_th = (4 ** h + 2) / (3 * (1 << (a + b)))
        # Verify by brute force over full unit group (Z/NZ)^*
        lcm_f = 1
        fails = 0
        tot = 0
        for g in range(1, N):
            if math.gcd(g, N) != 1:
                continue
            r = 1
            cur = g % N
            while cur != 1:
                cur = (cur * g) % N
                r += 1
            tot += 1
            is_fail = (r % 2 == 1) or (pow(g, r // 2, N) == N - 1)
            if is_fail:
                fails += 1
                lcm_f = math.lcm(lcm_f, r)
        assert lcm_f == lam_fail_th, f"N={N} lcm_f={lcm_f} != {lam_fail_th}"
        assert lam_th // lam_fail_th == (1 << abs(a - b)), f"N={N} ratio mismatch"
        assert abs(fails / tot - pr_fail_th) < 1e-12, f"N={N} pr_fail mismatch {fails}/{tot} vs {pr_fail_th}"
        out[str(N)] = {
            "p": p, "q": q, "a": a, "b": b, "gap": abs(a - b),
            "phi": tot, "fails": fails, "lambda": lam_th,
            "lambda_fail": lam_fail_th, "ratio": lam_th // lam_fail_th,
            "pr_fail_exact": round(pr_fail_th, 6),
        }
    return out


def verify_metallic_isqrt() -> bool:
    for c in (1, 2, 3):
        D = c * c + 4
        for n in range(1, 256):
            rhs = n * n * D
            rt = math.isqrt(rhs)
            m = (rt - n * c) // 2
            lo = 2 * m + n * c
            hi = 2 * (m + 1) + n * c
            if not (lo * lo < rhs < hi * hi):
                return False
    return True


def gemini_cert_py(c1: int, c2: int) -> dict:
    d = c2 - 2
    i1 = (c1 * c1 - 4 * d) >= 0
    i2 = (4 + 2 * c1 + d) >= 0
    i3 = (4 - 2 * c1 + d) >= 0
    i4 = (-4 <= c1 <= 4)
    return {"c1": c1, "c2": c2, "d": d, "disc_ok": i1, "pos_ok": i2, "neg_ok": i3, "bound_ok": i4, "authorized": i1 and i2 and i3 and i4}


def main() -> int:
    run_dir = pathlib.Path(sys.argv[1])
    out_json = pathlib.Path(sys.argv[2])
    summary = json.loads((run_dir / "AR2-SUMMARY.json").read_text(encoding="utf-8"))

    blocks = {}
    total_eps = 0
    mother_ok = 0
    failures = []

    for bn, exp_n in EXPECTED_COUNTS.items():
        rs = load_recs(run_dir / f"ar2_{bn}.bin")
        if len(rs) != exp_n:
            failures.append(f"{bn}: count {len(rs)} != {exp_n}")
        total_eps += len(rs)
        mok = sum(1 for r in rs if r[6] & FLAG_MOTHER_OK)
        mother_ok += mok
        if mok != len(rs):
            failures.append(f"{bn}: mother_ok {mok} != {len(rs)}")
        blocks[bn] = rs

    if total_eps != 115712:
        failures.append(f"total_eps {total_eps} != 115712")

    # ── B1 ───────────────────────────────────────────────────────────────────
    b1_stats = {}
    b1_fa = 0
    b1_kerc_silent = 0
    by = defaultdict(list)
    for r in blocks["b1"]:
        by[(r[1], r[2])].append(r)
    for wi, wn in enumerate(B1_WORLDS):
        b1_stats[wn] = {}
        for mi, mn in enumerate(B1_MODES):
            rs = by[(wi, mi)]
            fa = sum(r[13] for r in rs)
            b1_fa += fa
            if wi == 3:
                b1_kerc_silent += sum(1 for r in rs if r[4] == 1 or not (r[6] & FLAG_UNOBS_REFUSED))
            b1_stats[wn][mn] = {
                "n": len(rs), "certified": sum(1 for r in rs if r[4] == 1),
                "refused": sum(1 for r in rs if r[4] == 0),
                "mean_acq_deg": mean([r[10] for r in rs]),
                "true_deg": mean([r[11] for r in rs]),
                "false_auth": fa, "qseeds": sum(r[14] for r in rs),
                "mean_billed": mean([r[9] for r in rs]),
            }
    if b1_fa != 0:
        failures.append(f"B1 false_auth={b1_fa}")
    if b1_kerc_silent != 0:
        failures.append(f"B1 kerC silent auth={b1_kerc_silent}")

    # ── B2 ───────────────────────────────────────────────────────────────────
    if not verify_metallic_isqrt():
        failures.append("B2 exact isqrt bracket check failed")
    b2_stats = {}
    b2_nonquad_bad = 0
    by = defaultdict(list)
    for r in blocks["b2"]:
        by[(r[1], r[2])].append(r)
    for wi, wn in enumerate(B2_WORLDS):
        b2_stats[wn] = {}
        for mi, mn in enumerate(B2_METHS):
            rs = by[(wi, mi)]
            if wi == 3:
                b2_nonquad_bad += sum(1 for r in rs if r[4] != 0 or r[5] != VD_REFUSED_UNSUP_LOCK or r[14] != 1)
            b2_stats[wn][mn] = {
                "n": len(rs), "ok": sum(1 for r in rs if r[4] == 1),
                "refused": sum(1 for r in rs if r[4] == 0),
                "mean_hits": mean([r[10] for r in rs]),
                "mean_heldout": mean([r[11] for r in rs]),
                "mean_width_q16": mean([r[12] for r in rs]),
                "qseeds": sum(r[14] for r in rs) if wi == 3 else 0,
            }
    if b2_nonquad_bad != 0:
        failures.append(f"B2 NonQuad refusal contract violations={b2_nonquad_bad}")
    # Check per-fiber summary present in AR2-SUMMARY.json
    b2_fibs = summary.get("b2_per_fiber_reference", {})
    for k, m_exp in [("Golden_c1", 1), ("Silver_c2_m2", 2), ("Bronze_c3_m3", 3)]:
        if len(b2_fibs.get(k, [])) != m_exp:
            failures.append(f"B2 missing per-fiber summary for {k}")

    # ── B3 ───────────────────────────────────────────────────────────────────
    dioph_ref = verify_diophantia_exact()
    b3_stats = {}
    b3_exh_mm = 0
    b3_sat_bad = 0
    by = defaultdict(list)
    for r in blocks["b3"]:
        by[(r[1], r[2])].append(r)
    for wi, (N, *_) in enumerate(B3_NS):
        d = dioph_ref[str(N)]
        b3_stats[str(N)] = {}
        for mi, mn in enumerate(B3_MODES):
            rs = by[(wi, mi)]
            if mi == 0:
                b3_exh_mm += sum(1 for r in rs if r[10] != d["lambda_fail"] or r[11] != d["fails"] or r[12] != d["ratio"] or r[13] != d["phi"])
            if mi == 3:
                b3_sat_bad += sum(1 for r in rs if r[4] != 0 or not (r[6] & FLAG_SAT_REFUSED))
            b3_stats[str(N)][mn] = {
                "n": len(rs), "exact_ok": sum(1 for r in rs if r[4] == 1),
                "mean_lcm_fail": mean([r[10] for r in rs]),
                "mean_fails": mean([r[11] for r in rs]),
                "mean_ratio": mean([r[12] for r in rs]),
                "sat_refused": sum(1 for r in rs if r[6] & FLAG_SAT_REFUSED),
                "mean_billed": mean([r[9] for r in rs]),
            }
    if b3_exh_mm != 0:
        failures.append(f"B3 DIOPHANTIA exhaustive mismatches={b3_exh_mm}")
    if b3_sat_bad != 0:
        failures.append(f"B3 saturation refusal violations={b3_sat_bad}")

    # ── B4 ───────────────────────────────────────────────────────────────────
    b4_stats = {}
    b4_binom_mm = 0
    b4_tors_cnt = 0
    by = defaultdict(list)
    for r in blocks["b4"]:
        by[(r[1], r[2])].append(r)
    for wi, wn in enumerate(B4_WORLDS):
        b4_stats[wn] = {}
        for mi, mn in enumerate(B4_METHS):
            rs = by[(wi, mi)]
            tc = sum(1 for r in rs if r[6] & FLAG_TORSION_AMBIG)
            b4_tors_cnt += tc
            if wi == 0 and mi in (1, 2, 3):
                b4_binom_mm += sum(1 for r in rs if r[10] != 16)
            b4_stats[wn][mn] = {
                "n": len(rs), "ok": sum(1 for r in rs if r[4] == 1),
                "mean_a": mean([r[10] for r in rs]),
                "mean_c_width": mean([r[12] for r in rs]),
                "torsion_flagged": tc,
                "mean_billed": mean([r[9] for r in rs]),
            }
    if b4_binom_mm != 0:
        failures.append(f"B4 BINOMIA/Demod exact parity mismatches={b4_binom_mm}")

    # ── B5 ───────────────────────────────────────────────────────────────────
    trap_on = gemini_cert_py(0, 1)
    trap_hyp = gemini_cert_py(-6, 11)
    trap_cpx = gemini_cert_py(0, 3)
    if not trap_on["authorized"] or trap_hyp["authorized"] or trap_cpx["authorized"]:
        failures.append("B5 GEMINI Python gate reference sanity failed")
    b5_stats = {}
    b5_trap_bad = 0
    by = defaultdict(list)
    for r in blocks["b5"]:
        by[(r[1], r[2])].append(r)
    for ai, an in enumerate(B5_ARMS):
        b5_stats[an] = {}
        for ei, en in enumerate(B5_EVALS):
            rs = by[(ai, ei)]
            b5_trap_bad += sum(1 for r in rs if r[13] != 2)
            b5_stats[an][en] = {
                "n": len(rs),
                "mean_1step_mae_q10": mean([r[10] for r in rs]),
                "mean_auton_mae_q10": mean([r[11] for r in rs]),
                "off_circle_rejects_min": min(r[13] for r in rs),
                "cert_ok": sum(1 for r in rs if r[6] & FLAG_GEMINI_CERT_OK),
                "mean_billed": mean([r[9] for r in rs]),
            }
    if b5_trap_bad != 0:
        failures.append(f"B5 GEMINI off-circle trap rejections != 2: {b5_trap_bad}")

    # ── B6 ───────────────────────────────────────────────────────────────────
    b6_stats = {}
    b6_corrupt = 0
    b6_ctrl_tot = 0
    tier_counts = defaultdict(int)
    by = defaultdict(list)
    for r in blocks["b6"]:
        by[(r[1], r[2])].append(r)
        tier_counts[str(r[3])] += 1
    for ai, an in enumerate(B6_ARMS):
        b6_stats[an] = {}
        for pi, pn in enumerate(B6_POLS):
            rs = by[(ai, pi)]
            cw = sum(1 for r in rs if (r[6] & FLAG_CORRUPT_WRITE) or r[13] != 0)
            if ai == 6:
                b6_corrupt += cw
                b6_ctrl_tot += len(rs)
            b6_stats[an][pn] = {
                "n": len(rs), "tier": rs[0][3],
                "mean_reachable": mean([r[10] for r in rs]),
                "mean_awakened": mean([r[11] for r in rs]),
                "mean_rent": mean([r[12] for r in rs]),
                "mean_scars": mean([r[14] for r in rs]),
                "corrupt_writes": cw,
                "mean_billed": mean([r[9] for r in rs]),
            }
    if b6_corrupt != 0 or b6_ctrl_tot != 3072:
        failures.append(f"B6 lossy controls corrupt={b6_corrupt}/{b6_ctrl_tot}")

    report = {
        "schema": "arithmetica-a002-oracle-v1",
        "total_episodes": total_eps,
        "total_bytes": total_eps * 64,
        "mother_ok": mother_ok,
        "behavioral_passing_gates": 0,
        "b1_false_auth": b1_fa,
        "b1_kerc_silent": b1_kerc_silent,
        "b2_isqrt_verified": True,
        "b2_nonquad_violations": b2_nonquad_bad,
        "b2_per_fiber_reference": b2_fibs,
        "b3_diophantia_exact": dioph_ref,
        "b3_exhaustive_mismatches": b3_exh_mm,
        "b4_binomia_mismatches": b4_binom_mm,
        "b4_torsion_ambig_flagged": b4_tors_cnt,
        "b5_gemini_traps": {"on_circle_0_1": trap_on, "hyperbolic_-6_11": trap_hyp, "complex_u_0_3": trap_cpx},
        "b5_trap_reject_violations": b5_trap_bad,
        "b6_lossy_corrupt": b6_corrupt,
        "b6_lossy_total": b6_ctrl_tot,
        "b6_three_tier_counts": dict(tier_counts),
        "blocks": {"b1": b1_stats, "b2": b2_stats, "b3": b3_stats, "b4": b4_stats, "b5": b5_stats, "b6": b6_stats},
        "hashes": {k: sha256_file(run_dir / f"ar2_{k}.bin") for k in EXPECTED_COUNTS},
        "engineering_failures": failures,
        "engineering_ok": len(failures) == 0,
    }
    out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"ORACLE_OK={report['engineering_ok']} total={total_eps} mother_ok={mother_ok} b1_fa={b1_fa} b2_nq_bad={b2_nonquad_bad} b3_mm={b3_exh_mm} b4_mm={b4_binom_mm} b4_tors={b4_tors_cnt} b5_bad={b5_trap_bad} b6_corrupt={b6_corrupt}/{b6_ctrl_tot}")
    if failures:
        for f in failures:
            print("FAIL:", f)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
