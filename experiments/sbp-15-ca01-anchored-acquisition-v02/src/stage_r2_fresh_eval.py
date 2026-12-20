#!/usr/bin/env python3
"""Stage R2: Fresh d=3 K=4 Acquisition Nonregression + Exhaustive 441,840 Audit Subsets (168-Bit Masks)."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json
import time
from typing import Any, Dict, List, Tuple

from ca01r_common import (
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    EXP_ROOT,
    ResourceMonitor,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    enumerate_gl,
    file_sha256,
    identity_mat,
    pcg64_rng,
    ref_b_apply,
    ref_b_inv,
    ref_b_matmul,
    schedule_basis,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)
from stage_p4_dim3 import _run_d3_episode_chain


def run_r2_fresh_eval() -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageR2_FreshEvalAndAudits").start()
    append_exposure_ledger("StageR2", "FRESH_D3_120_AND_441840_AUDITS", "EVAL", [s for _, s in EVAL_FAMILIES], "Running 120 fresh d=3 K=4 EVAL episodes (ca1r_p4_core_v02) + 441,840 audit subsets")

    gl3 = enumerate_gl(3)
    I3 = identity_mat(3)
    inv_t = {m: ref_b_inv(m, 3) for m in gl3}
    mul_t = {(a, b): ref_b_matmul(a, b, 3) for a in gl3 for b in gl3}
    app_t = {(m, x): ref_b_apply(m, x, 3) for m in gl3 for x in range(8)}
    gl3_idx = {m: idx for idx, m in enumerate(gl3)}

    # Precompute independent 168-bit transported-anchor masks for every M0 constraint (u, v): M0 u == v
    trans_single_lookup: Dict[Tuple[int, int], int] = {}
    for u in range(1, 8):
        for v in range(1, 8):
            msk = 0
            for idx, m in enumerate(gl3):
                if app_t[(m, u)] == v:
                    msk |= (1 << idx)
            trans_single_lookup[(u, v)] = msk

    tapes_rows: List[Dict[str, Any]] = []
    masks_rows: List[Dict[str, Any]] = []
    sched_rows: List[Dict[str, Any]] = []
    mismatch_rows: List[Dict[str, Any]] = []
    core_nonreg: List[Dict[str, Any]] = []

    # Totals across all 441,840 subsets
    s_tot = 0; s_rk1 = 0; s_mis = 0
    p_tot = 0; p_rk1 = 0; p_rk2 = 0; p_cross_red = 0; p_cross_ind = 0; p_within_ind = 0; p_mis = 0
    t_tot = 0; t_rk1 = 0; t_rk2 = 0; t_rk3 = 0; t_mis = 0
    span_commit_ok = 0; ambig_defer_ok = 0; zero_vec_ok = 0
    t_audit_start = time.perf_counter()

    def _subset_iter() -> Any:
        nonlocal s_tot, s_rk1, s_mis
        nonlocal p_tot, p_rk1, p_rk2, p_cross_red, p_cross_ind, p_within_ind, p_mis
        nonlocal t_tot, t_rk1, t_rk2, t_rk3, t_mis
        nonlocal span_commit_ok, ambig_defer_ok, zero_vec_ok

        ep_global = 0
        for fam, seed in EVAL_FAMILIES:
            fam_nonreg = []
            for ep in range(EVAL_EPISODES_PER_FAM):
                rng_t = pcg64_rng("EVAL", fam, seed, ep, "ca1r_p4_core_v02", "targets")
                rng_b = pcg64_rng("EVAL", fam, seed, ep, "ca1r_p4_core_v02", "basis")
                rng_w = pcg64_rng("EVAL", fam, seed, ep, "ca1r_p4_core_v02", "wrong_anchor")
                rng_a = pcg64_rng("EVAL", fam, seed, ep, "ca1r_p4_core_v02", "audit")

                Ms = [int(gl3[int(rng_t.integers(0, 168))]) for _ in range(4)]
                basis = schedule_basis(fam, 3, rng_b)
                bad0 = int([g for g in gl3 if g != Ms[0]][int(rng_w.integers(0, 167))])

                # 1) Fresh acquisition & correction nonregression using repaired stage_p4_dim3.py!
                nr = _run_d3_episode_chain(Ms, basis, bad0, rng_a)
                fam_nonreg.append(nr)
                core_nonreg.append(nr)

                Ps = [Ms[0]] + [mul_t[(Ms[i], Ms[i - 1])] for i in range(1, 4)]
                tapes_rows.append({"eid": ep_global, "family": fam, "seed": seed, "ep": ep, "Ms": Ms, "Ps": Ps, "basis": basis, "bad0": bad0})

                # 2) Independent Direct Reference: reconstruct all 168 chains from P1, P2, P3 WITHOUT touching L/R!
                cand_chains = []
                for m0_cand in gl3:
                    c1 = mul_t[(Ps[1], inv_t[m0_cand])]
                    c2 = mul_t[(Ps[2], inv_t[c1])]
                    c3 = mul_t[(Ps[3], inv_t[c2])]
                    cand_chains.append((m0_cand, c1, c2, c3))

                # Repaired Transport Reference (simultaneous previous-state L/R from public P1, P2, P3)
                Ls = [I3]; Rs = [I3]
                for i in range(1, 4):
                    Li = mul_t[(Ps[i], inv_t[Rs[i - 1]])]
                    Ri = inv_t[Ls[i - 1]]
                    Ls.append(Li); Rs.append(Ri)

                # Build 28 single-audit masks independently for BOTH references!
                direct_masks: List[int] = []
                trans_masks: List[int] = []
                u_dirs: List[int] = []
                stages_idx: List[int] = []
                xs_idx: List[int] = []
                ys_idx: List[int] = []
                ep_single_hex_d: List[str] = []
                ep_single_hex_t: List[str] = []

                for st in range(4):
                    for x in range(1, 8):
                        y = app_t[(Ms[st], x)]
                        # Direct Oracle mask over 168 reconstructed chains
                        dm = 0
                        for idx in range(168):
                            if app_t[(cand_chains[idx][st], x)] == y:
                                dm |= (1 << idx)
                        # Transported constraint mask via repaired L/R
                        if st % 2 == 0:
                            u = app_t[(Rs[st], x)]; v = app_t[(inv_t[Ls[st]], y)]
                        else:
                            u = app_t[(inv_t[Ls[st]], y)]; v = app_t[(Rs[st], x)]
                        tm = trans_single_lookup[(u, v)]

                        direct_masks.append(dm)
                        trans_masks.append(tm)
                        u_dirs.append(u)
                        stages_idx.append(st)
                        xs_idx.append(x)
                        ys_idx.append(y)
                        ep_single_hex_d.append(f"{dm:042x}")
                        ep_single_hex_t.append(f"{tm:042x}")

                        s_tot += 1
                        if dm == tm and dm.bit_count() == 24:
                            s_rk1 += 1
                        else:
                            s_mis += 1
                            mismatch_rows.append({"eid": ep_global, "size": 1, "idx": [len(direct_masks) - 1], "d_cnt": dm.bit_count(), "t_cnt": tm.bit_count()})

                masks_rows.append({"eid": ep_global, "family": fam, "direct_single_hex": ep_single_hex_d, "trans_single_hex": ep_single_hex_t, "u_dirs": u_dirs})

                # Commitment semantics test on episode (rank 0, 1, 2, 3, and zero input separately)
                true_bit = (1 << gl3_idx[Ms[0]])
                if app_t[(Ms[0], 0)] == 0:
                    zero_vec_ok += 1
                # Rank 1 commit on u_dirs[0] (all 24 agree), defer outside u_dirs[0]
                m_s0 = direct_masks[0]
                outs_in_span = {app_t[(gl3[idx], u_dirs[0])] for idx in range(168) if (m_s0 >> idx) & 1}
                out_vec = next(v for v in range(1, 8) if v != u_dirs[0])
                outs_out_span = {app_t[(gl3[idx], out_vec)] for idx in range(168) if (m_s0 >> idx) & 1}
                if len(outs_in_span) == 1:
                    span_commit_ok += 1
                if len(outs_out_span) > 1:
                    ambig_defer_ok += 1

                # 28 Singles yielded into raw gz + 378 Pairs + 3,276 Triples
                for a in range(28):
                    yield {"e": ep_global, "k": 1, "s": [a], "rk": 1, "n": direct_masks[a].bit_count(), "eq": int(direct_masks[a] == trans_masks[a])}

                for a in range(28):
                    dma, tma, ua, sa = direct_masks[a], trans_masks[a], u_dirs[a], stages_idx[a]
                    for b in range(a + 1, 28):
                        dm = dma & direct_masks[b]
                        tm = tma & trans_masks[b]
                        ub, sb = u_dirs[b], stages_idx[b]
                        rk = 1 if ua == ub else 2
                        p_tot += 1
                        if rk == 1:
                            p_rk1 += 1
                            exp_c = 24
                            if sa != sb:
                                p_cross_red += 1
                        else:
                            p_rk2 += 1
                            exp_c = 4
                            if sa != sb:
                                p_cross_ind += 1
                            else:
                                p_within_ind += 1
                        eq = (dm == tm and dm.bit_count() == exp_c and (dm & true_bit) != 0)
                        if not eq:
                            p_mis += 1
                            mismatch_rows.append({"eid": ep_global, "size": 2, "idx": [a, b], "rk": rk, "d_cnt": dm.bit_count(), "t_cnt": tm.bit_count()})
                        yield {"e": ep_global, "k": 2, "s": [a, b], "rk": rk, "n": dm.bit_count(), "eq": int(eq)}

                        dm_ab = dm; tm_ab = tm
                        for c in range(b + 1, 28):
                            dm3 = dm_ab & direct_masks[c]
                            tm3 = tm_ab & trans_masks[c]
                            uc = u_dirs[c]
                            if ua == ub == uc:
                                rk3 = 1; exp3 = 24; t_rk1 += 1
                            elif ua == ub or ua == uc or ub == uc or (ua ^ ub ^ uc) == 0:
                                rk3 = 2; exp3 = 4; t_rk2 += 1
                            else:
                                rk3 = 3; exp3 = 1; t_rk3 += 1
                            t_tot += 1
                            eq3 = (dm3 == tm3 and dm3.bit_count() == exp3 and (dm3 & true_bit) != 0)
                            if not eq3:
                                t_mis += 1
                                mismatch_rows.append({"eid": ep_global, "size": 3, "idx": [a, b, c], "rk": rk3, "d_cnt": dm3.bit_count(), "t_cnt": tm3.bit_count()})
                            yield {"e": ep_global, "k": 3, "s": [a, b, c], "rk": rk3, "n": dm3.bit_count(), "eq": int(eq3)}

                ep_global += 1

            sched_rows.append({
                "family": fam,
                "seed": seed,
                "episodes": len(fam_nonreg),
                "recip_exact": sum(1 for r in fam_nonreg if r["recip_ok"]),
                "central_exact": sum(1 for r in fam_nonreg if r["central_ok"]),
                "donor_off_exact": sum(1 for r in fam_nonreg if r["donor_off_ok"]),
                "wrong_all_err": sum(1 for r in fam_nonreg if r["wrong_all_err"]),
                "wrong_comp_exact": sum(1 for r in fam_nonreg if r["wrong_comp_exact"]),
                "corr_exact": sum(1 for r in fam_nonreg if r["corr_ok"]),
                "audit_sets_ok": sum(1 for r in fam_nonreg if r["audit_sets_ok"]),
                "mean_distinct_funcs": round(sum(r["distinct_funcs"] for r in fam_nonreg) / len(fam_nonreg), 4),
            })

    write_jsonl_gz(EXP_ROOT / "RAW-R2-ALL-441840-SUBSETS.jsonl.gz", _subset_iter())
    audit_elapsed = round(time.perf_counter() - t_audit_start, 3)

    write_jsonl(EXP_ROOT / "FRESH-EVALUATION-TAPES.jsonl", tapes_rows)
    write_jsonl(EXP_ROOT / "AUDIT-CANDIDATE-MASKS.jsonl", masks_rows)
    write_jsonl(EXP_ROOT / "AUDIT-CANDIDATE-SET-MISMATCH-LEDGER.jsonl", mismatch_rows)
    write_jsonl(EXP_ROOT / "STRUCTURAL-SCHEDULE-EVALUATION.jsonl", sched_rows)

    verifier_summary = {
        "episodes": 120,
        "total_subsets_verified": s_tot + p_tot + t_tot,
        "singles": {"total": s_tot, "rank1": s_rk1, "mismatches": s_mis},
        "pairs": {"total": p_tot, "rank1": p_rk1, "rank2": p_rk2, "cross_redundant": p_cross_red, "cross_independent": p_cross_ind, "within_independent": p_within_ind, "mismatches": p_mis},
        "triples": {"total": t_tot, "rank1": t_rk1, "rank2": t_rk2, "rank3": t_rk3, "mismatches": t_mis},
        "commitment_semantics": {"span_commit_ok": span_commit_ok, "ambig_defer_ok": ambig_defer_ok, "zero_vec_ok": zero_vec_ok},
        "audit_verifier_elapsed_s": audit_elapsed,
        "all_exact_match": bool(
            s_tot == 3360 and s_rk1 == 3360 and s_mis == 0
            and p_tot == 45360 and p_rk1 == 5040 and p_rk2 == 40320 and p_cross_red == 5040 and p_cross_ind == 30240 and p_within_ind == 10080 and p_mis == 0
            and t_tot == 393120 and t_rk1 == 3360 and t_rk2 == 174720 and t_rk3 == 215040 and t_mis == 0
            and span_commit_ok == 120 and ambig_defer_ok == 120 and zero_vec_ok == 120
        ),
    }
    write_json_checked(EXP_ROOT / "EXHAUSTIVE-GL3-AUDIT-COMPATIBILITY-VERIFIER.json", verifier_summary)

    write_json_checked(EXP_ROOT / "AUDIT-SUBSET-RECONSTRUCTION-RECEIPTS.json", {
        "tapes_file": "FRESH-EVALUATION-TAPES.jsonl",
        "tapes_sha256": file_sha256(EXP_ROOT / "FRESH-EVALUATION-TAPES.jsonl"),
        "single_masks_file": "AUDIT-CANDIDATE-MASKS.jsonl",
        "single_masks_sha256": file_sha256(EXP_ROOT / "AUDIT-CANDIDATE-MASKS.jsonl"),
        "all_441840_subsets_gz": "RAW-R2-ALL-441840-SUBSETS.jsonl.gz",
        "all_441840_subsets_gz_sha256": file_sha256(EXP_ROOT / "RAW-R2-ALL-441840-SUBSETS.jsonl.gz"),
        "reconstruction_law": "For any chain eid and pair (a, b) or triple (a, b, c), surviving 168-bit mask = direct_single_hex[a] & direct_single_hex[b] (& direct_single_hex[c]); transported rank = dim(span{u_dirs[idx]}) over GF(2)^3.",
        "verified_total_cases": s_tot + p_tot + t_tot,
        "zero_mismatches": (s_mis + p_mis + t_mis) == 0,
    })

    core_totals = {
        "recip_exact": sum(1 for r in core_nonreg if r["recip_ok"]),
        "central_exact": sum(1 for r in core_nonreg if r["central_ok"]),
        "donor_off_exact": sum(1 for r in core_nonreg if r["donor_off_ok"]),
        "wrong_all_err": sum(1 for r in core_nonreg if r["wrong_all_err"]),
        "wrong_comp_exact": sum(1 for r in core_nonreg if r["wrong_comp_exact"]),
        "corr_exact": sum(1 for r in core_nonreg if r["corr_ok"]),
        "audit_sets_ok": sum(1 for r in core_nonreg if r["audit_sets_ok"]),
        "partial_counts_ok": sum(1 for r in core_nonreg if r["partial_counts"] == [168, 24, 4, 1]),
        "mean_distinct_funcs": round(sum(r["distinct_funcs"] for r in core_nonreg) / len(core_nonreg), 4),
    }

    (EXP_ROOT / "FRESH-DIMENSIONAL-ACQUISITION-REGRESSION.md").write_text("\n".join([
        "# FRESH DIMENSIONAL ACQUISITION REGRESSION (`Stage R2 · 120 Fresh d=3 K=4 Chains`)", "",
        f"- **Fresh EVAL Population:** `120` independent `GL(3,2)^4` chains across `F1..F5` (`77101..81505`, `world=ca1r_p4_core_v02`).",
        f"- **Nonregression Metrics:** Reciprocal `{core_totals['recip_exact']}/120`, Centralized `{core_totals['central_exact']}/120`, Donor-Off `{core_totals['donor_off_exact']}/120`, Partial Ranks `[168,24,4,1]` `{core_totals['partial_counts_ok']}/120`, Wrong-Anchor `{core_totals['wrong_all_err']}/120` (composite exact `{core_totals['wrong_comp_exact']}/120`), Correction `{core_totals['corr_exact']}/120`, Repaired Audit Sets `{core_totals['audit_sets_ok']}/120` (up from `2/120` in broken v01!).",
        "",
        "| Family | Seed | Recip | Central | DonorOff | WrongErr | CorrOK | AuditSetsOK | MeanDistinct |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
        *[f"| {s['family']} | {s['seed']} | {s['recip_exact']}/24 | {s['central_exact']}/24 | {s['donor_off_exact']}/24 | {s['wrong_all_err']}/24 | {s['corr_exact']}/24 | {s['audit_sets_ok']}/24 | {s['mean_distinct_funcs']:.3f} |" for s in sched_rows],
    ]) + "\n", encoding="utf-8")

    (EXP_ROOT / "GL3-TRANSPORTED-AUDIT-RANK-ATLAS.md").write_text("\n".join([
        "# GL(3,2) TRANSPORTED AUDIT RANK ATLAS (`Stage R2 · 441,840 Exhaustive Subsets`)", "",
        f"- **Total Verified Subsets:** `{s_tot + p_tot + t_tot}` (`120 x 3,682`), **Total Candidate-Set Mismatches (Direct 168-Bit Mask vs Repaired Transport 168-Bit Mask):** **`{s_mis + p_mis + t_mis}`**.",
        "",
        "| Subset Size | Total Cases | Rank 1 (`N=24`) | Rank 2 (`N=4`) | Rank 3 (`N=1`) | Mismatches |",
        "|---|---:|---:|---:|---:|---:|",
        f"| Single (`28/chain`) | {s_tot} | {s_rk1} (`100.0%`) | 0 | 0 | `{s_mis}` |",
        f"| Pair (`378/chain`) | {p_tot} | {p_rk1} (`11.1%`) | {p_rk2} (`88.9%`) | 0 | `{p_mis}` |",
        f"| Triple (`3,276/chain`) | {t_tot} | {t_rk1} (`0.85%`) | {t_rk2} (`44.4%`) | {t_rk3} (`54.7%`) | `{t_mis}` |",
        "",
        f"- **Cross-Stage Pair Breakdown (`294/chain` = `{120*294}`):** `{p_cross_red}` redundant (`14.29%` = `1/7`), `{p_cross_ind}` independent; Within-stage (`84/chain` = `{p_within_ind}`): `100%` rank 2.",
        f"- **Three Distinct Audits Insight:** Even `3` distinct nonzero audits uniquely identify the collective anchor only `{t_rk3}/{t_tot}` (`54.7%`) of the time because collinear triples (`28`) and planar rank-2 triples (`1,456` per chain = `7*(C(12,3)-3*C(4,3))`) remain partially underdetermined by finite-field geometry.",
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageR2_FreshEvalAndAudits", elapsed, env, mon_info, {"audit_total": s_tot + p_tot + t_tot, "mismatches": s_mis + p_mis + t_mis, "nonreg_audit_sets": core_totals["audit_sets_ok"]})

    gate_r_c = bool(
        core_totals["recip_exact"] == 120 and core_totals["central_exact"] == 120
        and core_totals["donor_off_exact"] == 120 and core_totals["wrong_all_err"] == 120
        and core_totals["wrong_comp_exact"] == 120 and core_totals["corr_exact"] == 120
        and core_totals["partial_counts_ok"] == 120 and core_totals["audit_sets_ok"] == 120
    )
    gate_r_d = bool(verifier_summary["all_exact_match"])
    return {
        "stage": "StageR2",
        "env": env,
        "monitor": mon_info,
        "elapsed_s": round(elapsed, 4),
        "core_totals": core_totals,
        "schedules": sched_rows,
        "verifier": verifier_summary,
        "gate_r_c_pass": gate_r_c,
        "gate_r_d_pass": gate_r_d,
    }
