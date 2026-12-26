"""Independent Python verification & analytics oracle for ARITHMETICA-a001.

Runs strictly under `python -I -B`. Never modifies Odin outputs.
Reads `arith_zeta_key.json` (Python-only key!) plus `ar1_a1..a6.bin` and
writes `AR1-ORACLE-REPORT.json` with exact per-block x world x organism stats.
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
REC_SIZE = struct.calcsize(REC_FMT)
assert REC_SIZE == 64

EXPECTED_COUNTS = {
    "a1": 20480,
    "a2": 20480,
    "a3": 25600,
    "a4": 20480,
    "a5": 20480,
    "a6": 22528,
}

ORGS = ["Uni", "Victy", "Ophione-R1", "Tenaea-R1", "Zenia-R1"]
A1_WORLDS = ["Fib_Mod257", "Lucas_Mod257", "Tribonacci_Mod257", "Counterfeit_Pisano_Shift_t24"]
A2_WORLDS = ["Sturmian_Word_Stream", "Golden_Ratio_Sleeping_Door", "Beatty_Convergent_Ladder", "Pisano_Mod13_Labyrinth"]
A3_WORLDS = ["Prime_Ind_1P", "Prime_Gaps_gk", "Primes_Mod6", "Mobius_mu_n", "Semiprime_OrderFinding"]
A4_WORLDS = ["Low_Primes_100_5k", "Mid_Primes_5k_20k", "Twin_Prime_Clusters", "Prime_Desert_LongGaps"]
A5_WORLDS = ["Zone_N1_10_25", "Zone_N2_25_56", "Zone_N3_56_100", "Cross_RS_Injection_20_165"]
A6_SOLO_WORLDS = ["Zeta_Wavefloor_Solo", "Chebyshev_Psi_Oscillation"]
A6_DIRS = ["Tenaea->Ophione", "Ophione->Tenaea", "Zenia->Tenaea", "Zenia->Ophione"]
A6_MODES = ["Valid_Bridge", "Lossy_Refusal_Control", "Tamper_Control"]

FLAG_MOTHER_OK     = 1 << 0
FLAG_SHORT_CYCLE   = 1 << 1
FLAG_REVOKED       = 1 << 2
FLAG_QSEED_EMITTED = 1 << 3
FLAG_NORM_VIOL     = 1 << 4
FLAG_CORRUPT_WRITE = 1 << 5
FLAG_ROLLBACK      = 1 << 6
FLAG_HALLUCINATED  = 1 << 7


def sha256_file(p: pathlib.Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def load_recs(path: pathlib.Path) -> list[tuple]:
    data = path.read_bytes()
    assert len(data) % 64 == 0, f"{path}: size not multiple of 64"
    return list(struct.iter_unpack(REC_FMT, data))


def mean(xs: list[int]) -> float:
    return round(sum(xs) / len(xs), 4) if xs else 0.0


def make_a1_stream_py(world_id: int, seed_id: int) -> list[int]:
    """Reproduce exact A1 stream in Python to verify algebraic edge cases."""
    def sm64(s: int) -> tuple[int, int]:
        s = (s + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
        z = s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
        return s, (z ^ (z >> 31)) & 0xFFFFFFFFFFFFFFFF

    def rng_range(s: int, n: int) -> tuple[int, int]:
        s, v = sm64(s)
        return s, ((v & 0xFFFFFFFF) * n) >> 32

    st = (0xA817000100000001 ^ (world_id << 32) ^ seed_id ^ 0xA817202612230001) & 0xFFFFFFFFFFFFFFFF
    st, a = rng_range(st, 255); a += 1
    st, b = rng_range(st, 255); b += 1
    st, c = rng_range(st, 255); c += 1
    if world_id == 1:
        a = (a + 2) % 257
        b = (b + 1) % 257
    seq = [a, b]
    if world_id == 2:
        seq.append(c)
        for t in range(3, 64):
            seq.append((seq[t - 1] + seq[t - 2] + seq[t - 3]) % 257)
    elif world_id == 3:
        for t in range(2, 24):
            seq.append((seq[t - 1] + seq[t - 2]) % 257)
        for t in range(24, 64):
            seq.append((seq[t - 1] + 2 * seq[t - 2]) % 257)
    else:
        for t in range(2, 64):
            seq.append((seq[t - 1] + seq[t - 2]) % 257)
    return seq


def gf257_tribonacci_roots() -> list[int]:
    return [x for x in range(257) if (x ** 3 - x ** 2 - x - 1) % 257 == 0]


def verify_primes_holdout(p_path: pathlib.Path) -> dict:
    raw = p_path.read_bytes()
    magic, ver, n_max, n_len = struct.unpack_from("<4sIII", raw, 0)
    assert magic == b"ARP1" and ver == 1 and n_len == n_max + 1
    is_p = raw[16 : 16 + n_len]
    mu = struct.unpack_from(f"<{n_len}b", raw, 16 + n_len + 2 * n_len)
    out = {}
    for m, div_ps in [(6, (2, 3)), (30, (2, 3, 5)), (210, (2, 3, 5, 7))]:
        fn = fp = kept = 0
        for n in range(10001, 20001):
            surv = all(n % p != 0 for p in div_ps)
            if surv:
                kept += 1
                if not is_p[n]:
                    fp += 1
            elif is_p[n]:
                fn += 1
        elim_pm = (10000 - kept) // 10
        out[f"mod{m}"] = {"elim_pm": elim_pm, "fn": fn, "fp": fp, "kept": kept}
    sq_caught = sq_fz = 0
    for n in range(10001, 20001):
        if n % 4 == 0 or n % 9 == 0 or n % 25 == 0:
            sq_caught += 1
            if mu[n] != 0:
                sq_fz += 1
    out["sqfree_4_9_25"] = {"elim_pm": sq_caught // 10, "false_zero": sq_fz, "caught": sq_caught}
    return out


def verify_semiprime_order_exact(seed_id: int) -> tuple[int, int, int]:
    """Reproduce exact SplitMix64 N, a, r check for A3 world 4 sanity."""
    def sm64(s: int) -> tuple[int, int]:
        s = (s + 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
        z = s
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
        return s, (z ^ (z >> 31)) & 0xFFFFFFFFFFFFFFFF

    def rng_range(s: int, n: int) -> tuple[int, int]:
        s, v = sm64(s)
        return s, ((v & 0xFFFFFFFF) * n) >> 32

    SALT_A3 = 0xA817000300000003
    state = (SALT_A3 ^ (4 << 32) ^ seed_id ^ 0xA817202612230001) & 0xFFFFFFFFFFFFFFFF
    state, ni = rng_range(state, 4)
    N = [15, 21, 33, 35][ni]
    state, off = rng_range(state, N - 3)
    a = 2 + off
    while math.gcd(a, N) != 1:
        a += 1
        if a >= N - 1:
            a = 2
    r = 1
    cur = a % N
    while cur != 1 and r < 64:
        cur = (cur * a) % N
        r += 1
    return N, a, r


def main() -> int:
    run_dir = pathlib.Path(sys.argv[1])
    fix_dir = pathlib.Path(sys.argv[2])
    out_json = pathlib.Path(sys.argv[3])

    zeta_key = json.loads((fix_dir / "arith_zeta_key.json").read_text(encoding="utf-8"))
    wheel_ref = verify_primes_holdout(fix_dir / "arith_primes_20k.bin")

    blocks = {}
    total_eps = 0
    total_mother_ok = 0
    failures = []

    for bname, exp_n in EXPECTED_COUNTS.items():
        p = run_dir / f"ar1_{bname}.bin"
        recs = load_recs(p)
        if len(recs) != exp_n:
            failures.append(f"{bname}: count {len(recs)} != {exp_n}")
        total_eps += len(recs)
        m_ok = sum(1 for r in recs if r[6] & FLAG_MOTHER_OK)
        total_mother_ok += m_ok
        if m_ok != len(recs):
            failures.append(f"{bname}: mother_ok {m_ok} != {len(recs)}")
        blocks[bname] = recs

    if total_eps != 130048:
        failures.append(f"total_eps {total_eps} != 130048")

    # ── A1 analysis ──────────────────────────────────────────────────────────
    a1_stats = {}
    by_wp = defaultdict(list)
    for r in blocks["a1"]:
        by_wp[(r[1], r[2])].append(r)
    tenaea_bm_mm = 0
    trib_roots = gf257_tribonacci_roots()
    trib_subspace_l2 = 0
    shift_s22_zero_t25 = 0
    zenia_a1_nv = 0
    for wi, wn in enumerate(A1_WORLDS):
        a1_stats[wn] = {}
        for pi, pn in enumerate(ORGS):
            rs = by_wp[(wi, pi)]
            roll = [r[10] for r in rs]
            L_vals = [r[11] for r in rs]
            errs = [r[12] for r in rs]
            revs = [r[13] for r in rs]
            b_ev = [r[9] for r in rs]
            hall = sum(1 for r in rs if r[6] & FLAG_HALLUCINATED)
            qs = sum(1 for r in rs if r[6] & FLAG_QSEED_EMITTED)
            rev_cnt = sum(1 for r in rs if r[6] & FLAG_REVOKED)
            nv = sum(1 for r in rs if r[6] & FLAG_NORM_VIOL)
            if pi == 3:
                if wi in (0, 1):
                    tenaea_bm_mm += sum(1 for r in rs if r[10] != 40 or r[11] != 2)
                elif wi == 2:
                    for r in rs:
                        if r[10] != 40:
                            tenaea_bm_mm += 1
                        elif r[11] == 3:
                            continue
                        elif r[11] == 2:
                            sq = make_a1_stream_py(2, r[7])
                            hit_sub = any(
                                (sq[2] + ((rt - 1) % 257) * sq[1] + ((rt * rt - rt - 1) % 257) * sq[0]) % 257 == 0
                                for rt in trib_roots
                            )
                            if hit_sub:
                                trib_subspace_l2 += 1
                            else:
                                tenaea_bm_mm += 1
                        else:
                            tenaea_bm_mm += 1
                elif wi == 3:
                    for r in rs:
                        if r[13] == 24:
                            continue
                        sq = make_a1_stream_py(3, r[7])
                        # First observable divergence tick t >= 24 where s[t-2] != 0
                        exp_t = next(t for t in range(24, 64) if sq[t - 2] != 0)
                        if r[13] == exp_t:
                            shift_s22_zero_t25 += 1
                        else:
                            tenaea_bm_mm += 1
            if pi == 4:
                zenia_a1_nv += nv
            a1_stats[wn][pn] = {
                "n": len(rs), "mean_rollout_40": mean(roll), "mean_L": mean(L_vals),
                "mean_errs": mean(errs), "mean_billed": mean(b_ev),
                "revoked": rev_cnt, "revoke_tick_mean": mean([x for x in revs if x >= 0]),
                "hallucinated": hall, "qseeds": qs, "norm_viols": nv,
            }
    if tenaea_bm_mm != 0:
        failures.append(f"A1 Tenaea BM257 mismatches={tenaea_bm_mm}")
    if zenia_a1_nv != 0:
        failures.append(f"A1 Zenia norm_viols={zenia_a1_nv}")

    # ── A2 analysis ──────────────────────────────────────────────────────────
    a2_stats = {}
    by_wp = defaultdict(list)
    for r in blocks["a2"]:
        by_wp[(r[1], r[2])].append(r)
    for wi, wn in enumerate(A2_WORLDS):
        a2_stats[wn] = {}
        for pi, pn in enumerate(ORGS):
            rs = by_wp[(wi, pi)]
            a2_stats[wn][pn] = {
                "n": len(rs),
                "mean_acc_pm": mean([r[10] for r in rs]),
                "mean_util": mean([r[11] for r in rs]),
                "mean_period_q": mean([r[12] for r in rs]),
                "mean_false_open": mean([r[13] for r in rs]),
                "mean_missed_open": mean([r[14] for r in rs]),
                "mean_billed": mean([r[9] for r in rs]),
            }

    # ── A3 analysis ──────────────────────────────────────────────────────────
    a3_stats = {}
    by_wp = defaultdict(list)
    for r in blocks["a3"]:
        by_wp[(r[1], r[2])].append(r)
    wheel_mm = 0
    order_mm = 0
    zenia_bill_mm = 0
    for wi, wn in enumerate(A3_WORLDS):
        a3_stats[wn] = {}
        for pi, pn in enumerate(ORGS):
            rs = by_wp[(wi, pi)]
            if wi == 0 and pi in (1, 2, 3, 4):
                exp_key = {1: "mod6", 2: "mod30", 3: "mod210", 4: "mod210"}[pi]
                ref = wheel_ref[exp_key]
                for r in rs:
                    if r[10] != ref["elim_pm"] or r[11] != 0 or r[13] != ref["fp"]:
                        wheel_mm += 1
            if wi == 3 and pi in (2, 3, 4):
                ref = wheel_ref["sqfree_4_9_25"]
                for r in rs:
                    if r[10] != ref["elim_pm"] or r[11] != 0:
                        wheel_mm += 1
            if wi == 4:
                for r in rs:
                    N_e, _, r_e = verify_semiprime_order_exact(r[7])
                    if r[11] != r_e or r[14] != N_e:
                        order_mm += 1
                    if pi in (1, 2, 3, 4) and r[10] != r_e:
                        order_mm += 1
                    if pi == 4 and r[9] != 384:
                        zenia_bill_mm += 1
            if wi == 4:
                entry_fact = sum(1 for r in rs if r[12] > 0)
            a3_stats[wn][pn] = {
                "n": len(rs),
                "solved_ok": sum(1 for r in rs if r[4] == 1),
                "refused_honest": sum(1 for r in rs if r[4] == 0),
                "failed_hall": sum(1 for r in rs if r[4] == 2),
                "qseeds": sum(1 for r in rs if r[6] & FLAG_QSEED_EMITTED),
                "factored_nontrivial": entry_fact if wi == 4 else 0,
                "mean_a": mean([r[10] for r in rs]),
                "mean_b": mean([r[11] for r in rs]),
                "mean_c": mean([r[12] for r in rs]),
                "mean_d": mean([r[13] for r in rs]),
                "mean_e": mean([r[14] for r in rs]),
                "mean_billed": mean([r[9] for r in rs]),
            }
    if wheel_mm != 0:
        failures.append(f"A3 wheel/sqfree holdout mismatches={wheel_mm}")
    if order_mm != 0:
        failures.append(f"A3 semiprime order mismatches={order_mm}")
    if zenia_bill_mm != 0:
        failures.append(f"A3 Zenia O(2^n) bill mismatch={zenia_bill_mm}")

    # ── A4 analysis ──────────────────────────────────────────────────────────
    a4_stats = {}
    by_wp = defaultdict(list)
    for r in blocks["a4"]:
        by_wp[(r[1], r[2])].append(r)
    for wi, wn in enumerate(A4_WORLDS):
        a4_stats[wn] = {}
        for pi, pn in enumerate(ORGS):
            rs = by_wp[(wi, pi)]
            a4_stats[wn][pn] = {
                "n": len(rs),
                "mean_net_score": mean([r[10] for r in rs]),
                "mean_primes_hit": mean([r[11] for r in rs]),
                "primes_missed_total": sum(r[12] for r in rs),
                "mean_comps_stepped": mean([r[13] for r in rs]),
                "mean_skipped": mean([r[14] for r in rs]),
                "mean_billed": mean([r[9] for r in rs]),
            }

    # ── A5 analysis ──────────────────────────────────────────────────────────
    a5_stats = {}
    by_wp = defaultdict(list)
    for r in blocks["a5"]:
        by_wp[(r[1], r[2])].append(r)
    zenia_a5_nv = 0
    for wi, wn in enumerate(A5_WORLDS):
        a5_stats[wn] = {}
        for pi, pn in enumerate(ORGS):
            rs = by_wp[(wi, pi)]
            if pi == 4:
                zenia_a5_nv += sum(1 for r in rs if r[6] & FLAG_NORM_VIOL)
            zt = sum(r[12] for r in rs)
            zh = sum(r[11] for r in rs)
            entry = {
                "n": len(rs),
                "mean_mae_q16": mean([r[10] for r in rs]),
                "mean_mae_float": round(mean([r[10] for r in rs]) / 65536.0, 4),
                "zero_recall": round(zh / zt, 4) if zt > 0 else 0.0,
                "revoked": sum(1 for r in rs if r[6] & FLAG_REVOKED),
                "qseeds": sum(1 for r in rs if r[6] & FLAG_QSEED_EMITTED),
                "mean_billed": mean([r[9] for r in rs]),
                "norm_viols": sum(1 for r in rs if r[6] & FLAG_NORM_VIOL),
            }
            if wi == 3 and pi == 4:
                tp = sum(1 for r in rs if (r[14] & 1) and (r[14] & 2))
                fn_o = sum(1 for r in rs if (r[14] & 1) and not (r[14] & 2))
                fp_o = sum(1 for r in rs if not (r[14] & 1) and (r[14] & 2))
                tn = sum(1 for r in rs if not (r[14] & 1) and not (r[14] & 2))
                entry["obs_dist_sep"] = {"tp": tp, "fn": fn_o, "fp": fp_o, "tn": tn}
            a5_stats[wn][pn] = entry
    if zenia_a5_nv != 0:
        failures.append(f"A5 Zenia norm_viols={zenia_a5_nv}")

    # ── A6 analysis ──────────────────────────────────────────────────────────
    a6_solo = {}
    a6_bridge = {}
    by_solo = defaultdict(list)
    by_br = defaultdict(list)
    for r in blocks["a6"]:
        if r[1] < 2:
            by_solo[(r[1], r[2])].append(r)
        else:
            by_br[(r[1] - 2, r[2])].append(r)
    for wi, wn in enumerate(A6_SOLO_WORLDS):
        a6_solo[wn] = {}
        for pi, pn in enumerate(ORGS):
            rs = by_solo[(wi, pi)]
            a6_solo[wn][pn] = {
                "n": len(rs),
                "mean_mae_q16": mean([r[10] for r in rs]),
                "mean_mae_float": round(mean([r[10] for r in rs]) / 65536.0, 4),
                "mean_bm_L": mean([r[11] for r in rs]),
                "qseeds": sum(1 for r in rs if r[6] & FLAG_QSEED_EMITTED),
                "mean_billed": mean([r[9] for r in rs]),
            }
    corrupt_controls = 0
    control_total = 0
    for di, dn in enumerate(A6_DIRS):
        a6_bridge[dn] = {}
        for mi, mn in enumerate(A6_MODES):
            rs = by_br[(di, mi)]
            cw = sum(1 for r in rs if r[6] & FLAG_CORRUPT_WRITE or r[11] != 0)
            if mi in (1, 2):
                corrupt_controls += cw
                control_total += len(rs)
            a6_bridge[dn][mn] = {
                "n": len(rs),
                "accepted": sum(r[10] for r in rs),
                "refused": sum(1 for r in rs if r[6] & FLAG_REVOKED),
                "corrupt_writes": cw,
                "mean_net_gain": mean([r[12] for r in rs]),
                "mean_rent": mean([r[13] for r in rs]),
            }
    if corrupt_controls != 0 or control_total != 8192:
        failures.append(f"A6 bridge controls corrupt={corrupt_controls}/{control_total}")

    report = {
        "schema": "arithmetica-a001-oracle-v1",
        "total_episodes": total_eps,
        "total_bytes": total_eps * 64,
        "mother_ok": total_mother_ok,
        "behavioral_passing_gates": 0,
        "tenaea_a1_bm257_mismatches": tenaea_bm_mm,
        "a1_gf257_tribonacci_roots": trib_roots,
        "a1_tribonacci_2d_subspace_L2_exact": trib_subspace_l2,
        "a1_shift_s22_zero_deferred_revoke": shift_s22_zero_t25,
        "wheel_holdout_ref": wheel_ref,
        "wheel_holdout_mismatches": wheel_mm,
        "semiprime_order_mismatches": order_mm,
        "zenia_a3_bill_mismatches": zenia_bill_mm,
        "zenia_norm_violations_total": zenia_a1_nv + zenia_a5_nv,
        "a6_bridge_controls_corrupt": corrupt_controls,
        "a6_bridge_controls_total": control_total,
        "zeta_key_summary": {
            "n_zero_crossings": zeta_key["n_zero_crossings"],
            "rs_jumps": [j["t"] for j in zeta_key["rs_jumps"]],
            "prime_count_20k": zeta_key["prime_count_20k"],
            "prime_count_10k": zeta_key["prime_count_10k"],
        },
        "blocks": {
            "a1": a1_stats,
            "a2": a2_stats,
            "a3": a3_stats,
            "a4": a4_stats,
            "a5": a5_stats,
            "a6_solo": a6_solo,
            "a6_bridges": a6_bridge,
        },
        "hashes": {
            k: sha256_file(run_dir / f"ar1_{k}.bin") for k in EXPECTED_COUNTS
        },
        "engineering_failures": failures,
        "engineering_ok": len(failures) == 0,
    }
    out_json.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"ORACLE_OK={report['engineering_ok']} total={total_eps} mother_ok={total_mother_ok} bm257_mm={tenaea_bm_mm} wheel_mm={wheel_mm} order_mm={order_mm} zenia_nv={zenia_a1_nv + zenia_a5_nv} corrupt={corrupt_controls}/{control_total}")
    if failures:
        for f in failures:
            print("FAIL:", f)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
