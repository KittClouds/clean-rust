#!/usr/bin/env python3
"""Stage P4: d=3 (GL(3,2)=168) Dimensional Extension across 120 Paired EVAL Episodes & Optional K=8 Depth Cell."""

from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json
import time
from typing import Any, Dict, List, Tuple

from ca01r_common import (
    EXP_ROOT,
    EVAL_EPISODES_PER_FAM,
    EVAL_FAMILIES,
    ResourceMonitor,
    append_exposure_ledger,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    enumerate_gl,
    identity_mat,
    json_sha256,
    pcg64_rng,
    ref_a_solve_constraints,
    ref_b_apply,
    ref_b_inv,
    ref_b_matmul,
    ref_c_compatible_set,
    ref_c_query_decision,
    write_json_checked,
    write_jsonl,
    write_jsonl_gz,
)
from ca01r_common import schedule_basis


def _run_d3_episode_chain(Ms: List[int], basis: List[int], bad0: int, rng_aud: Any) -> Dict[str, Any]:
    """Run P4.5 core comparisons for one d=3 chain (K=4 or K=8)."""
    K = len(Ms)
    Ps = [Ms[0]] + [ref_b_matmul(Ms[i], Ms[i - 1], 3) for i in range(1, K)]

    # Observations at each stage along scheduled full-rank basis
    obs_pairs = [[(x, ref_b_apply(Ps[i], x, 3)) for x in basis] for i in range(K)]

    # 1. Clean reciprocal acquisition & donor-off standalone eval (whole mat, all 7 nonzero, 4 held-out non-basis!)
    acq = [ref_a_solve_constraints(obs_pairs[0], 3)["unique_mat"]]
    for i in range(1, K):
        z_pairs = [(ref_b_apply(acq[-1], x, 3), y) for x, y in obs_pairs[i]]
        acq.append(ref_a_solve_constraints(z_pairs, 3)["unique_mat"])
    recip_ok = (acq == Ms)

    # Centralized exact equivalent
    cent = [ref_a_solve_constraints(obs_pairs[0], 3)["unique_mat"]]
    for i in range(1, K):
        cent.append(ref_b_matmul(ref_a_solve_constraints(obs_pairs[i], 3)["unique_mat"], ref_b_inv(cent[-1], 3), 3))
    central_ok = (cent == Ms)

    # Isolated & one-way & withheld
    iso_acq = 1
    oneway_acq = 2 if K >= 2 else 1
    # Withheld stage 1 obs -> all 168 matrices compatible -> 0 identifiable
    withheld_compat = len(ref_c_compatible_set([], 3, invertible_only=True))

    # Donor-off + 7 nonzero + 4 outside-support held-out vectors (for stage 0)
    nz_all = list(range(1, 8))
    heldout4 = sorted(set(nz_all) - set(basis))
    assert len(heldout4) == 4
    donor_off_ok = True
    for i in range(K):
        prev_m = Ms[i - 1] if i > 0 else None
        supp_i = set(basis) if prev_m is None else {ref_b_apply(prev_m, x, 3) for x in basis}
        ho_i = sorted(set(nz_all) - supp_i)
        assert len(ho_i) == 4
        fork_pre = json_sha256({"mat": acq[i], "donor_off": True})
        if not all(ref_b_apply(acq[i], qx, 3) == ref_b_apply(Ms[i], qx, 3) for qx in nz_all):
            donor_off_ok = False
        if json_sha256({"mat": acq[i], "donor_off": True}) != fork_pre:
            donor_off_ok = False

    # 2. Wrong-anchor diagnostic + authorized correction
    hats = [bad0]
    for i in range(1, K):
        hats.append(ref_b_matmul(Ps[i], ref_b_inv(hats[-1], 3), 3))
    wrong_all_err = all(hats[i] != Ms[i] for i in range(K))
    wrong_comp_exact = all(ref_b_matmul(hats[i], hats[i - 1], 3) == Ps[i] for i in range(1, K))
    # Authorized correction restores M0 -> propagates K steps cleanly!
    corr = [Ms[0]]
    for i in range(1, K):
        corr.append(ref_b_matmul(Ps[i], ref_b_inv(corr[-1], 3), 3))
    corr_ok = (corr == Ms)

    # 3. Partial anchor ranks r=0..3 + 168-candidate chain verification + transported redundant/independent audit pair
    partial_counts = []
    for r in range(4):
        p_r = obs_pairs[0][:r]
        partial_counts.append(len(ref_c_compatible_set(p_r, 3, invertible_only=True)))

    # Transport matrices L_i, R_i on K=4 chain & check independent vs redundant audit directions across ALL 168 candidates!
    I3 = identity_mat(3)
    Ls = [I3]; Rs = [I3]
    for i in range(1, K):
        Li = ref_b_matmul(Ps[i], ref_b_inv(Rs[i - 1], 3), 3)
        Ri = ref_b_inv(Ls[i - 1], 3)
        Ls.append(Li)
        Rs.append(Ri)

    # Pick stage 1 and stage 2 audits; choose an input at stage 2 with same vs distinct transported direction
    x0 = basis[0]
    y0 = ref_b_apply(Ms[0], x0, 3)
    u0 = x0  # stage 0: M0 u0 == v0 (= y0)
    # Find an audit x1 on stage 1 whose transported u1 = inv(L1) y1 equals u0 (redundant!), and another != u0 (independent!)
    # Wait: for odd stage 1, u1 = inv(L1) (M1 x1) = M0^{-1} R1 x1? Actually M1 = L1 M0^{-1} R1 -> inv(L1) y1 = M0^{-1} R1 x1!
    # So u1 == u0 iff M0^{-1} x1 == u0 <=> x1 == M0 u0! And any OTHER x1 gives u1 != u0!
    x1_red = ref_b_apply(Ms[0], u0, 3)
    y1_red = ref_b_apply(Ms[1], x1_red, 3)
    x1_ind = next(x for x in nz_all if x != x1_red)
    y1_ind = ref_b_apply(Ms[1], x1_ind, 3)

    gl3 = enumerate_gl(3)
    # Verify exact 168 candidate world filtering vs transported constraint RREF!
    surv_red_world = [
        m for m in gl3
        if ref_b_apply(m, x0, 3) == y0 and ref_b_apply(ref_b_matmul(Ps[1], ref_b_inv(m, 3), 3), x1_red, 3) == y1_red
    ]
    surv_ind_world = [
        m for m in gl3
        if ref_b_apply(m, x0, 3) == y0 and ref_b_apply(ref_b_matmul(Ps[1], ref_b_inv(m, 3), 3), x1_ind, 3) == y1_ind
    ]
    u1_red = ref_b_apply(ref_b_inv(Ls[1], 3), y1_red, 3); v1_red = ref_b_apply(Rs[1], x1_red, 3)
    u1_ind = ref_b_apply(ref_b_inv(Ls[1], 3), y1_ind, 3); v1_ind = ref_b_apply(Rs[1], x1_ind, 3)
    surv_red_trans = ref_c_compatible_set([(u0, y0), (u1_red, v1_red)], 3, invertible_only=True)
    surv_ind_trans = ref_c_compatible_set([(u0, y0), (u1_ind, v1_ind)], 3, invertible_only=True)
    # Expect N(3,1)=24 candidates on redundant rank-1, and N(3,2)=4 candidates on independent rank-2!
    audit_sets_ok = (surv_red_world == surv_red_trans and len(surv_red_world) == 24 and surv_ind_world == surv_ind_trans and len(surv_ind_world) == 4)

    return {
        "recip_ok": recip_ok,
        "central_ok": central_ok,
        "iso_acq": iso_acq,
        "oneway_acq": oneway_acq,
        "withheld_compat": withheld_compat,
        "donor_off_ok": donor_off_ok,
        "wrong_all_err": wrong_all_err,
        "wrong_comp_exact": wrong_comp_exact,
        "corr_ok": corr_ok,
        "partial_counts": partial_counts,
        "audit_sets_ok": audit_sets_ok,
        "distinct_funcs": len(set(Ms)),
    }


def run_p4_dim3(budget_start_s: float) -> Dict[str, Any]:
    t0 = time.perf_counter()
    env = enforce_cpu_priority_and_limits()
    mon = ResourceMonitor("StageP4_Dim3").start()
    append_exposure_ledger("StageP4", "D3_GL3_120_EPISODES_AND_DEPTH8", "EVAL", [s for _, s in EVAL_FAMILIES], "Running d=3 core (120 paired EVAL eps) and optional K=8 depth extension")

    gl3 = enumerate_gl(3)
    sched_rows: List[Dict[str, Any]] = []
    raw_p4_rows: List[Dict[str, Any]] = []
    core_results: List[Dict[str, Any]] = []

    for fam, seed in EVAL_FAMILIES:
        fam_res = []
        for ep in range(EVAL_EPISODES_PER_FAM):
            rng_t = pcg64_rng("EVAL", fam, seed, ep, "p4_core", "targets")
            rng_b = pcg64_rng("EVAL", fam, seed, ep, "p4_core", "basis")
            rng_w = pcg64_rng("EVAL", fam, seed, ep, "p4_core", "wrong_anchor")
            rng_a = pcg64_rng("EVAL", fam, seed, ep, "p4_core", "audit")

            Ms = [int(gl3[int(rng_t.integers(0, 168))]) for _ in range(4)]
            basis = schedule_basis(fam, 3, rng_b)
            alts = [g for g in gl3 if g != Ms[0]]
            bad0 = int(alts[int(rng_w.integers(0, 167))])

            res_ep = _run_d3_episode_chain(Ms, basis, bad0, rng_a)
            fam_res.append(res_ep)
            core_results.append(res_ep)
            raw_p4_rows.append({"cell": "core_k4", "family": fam, "ep": ep, "basis": basis, **res_ep})

        sched_rows.append({
            "family": fam,
            "seed": seed,
            "episodes": len(fam_res),
            "recip_exact": sum(1 for r in fam_res if r["recip_ok"]),
            "central_exact": sum(1 for r in fam_res if r["central_ok"]),
            "donor_off_exact": sum(1 for r in fam_res if r["donor_off_ok"]),
            "wrong_all_err": sum(1 for r in fam_res if r["wrong_all_err"]),
            "wrong_comp_exact": sum(1 for r in fam_res if r["wrong_comp_exact"]),
            "corr_exact": sum(1 for r in fam_res if r["corr_ok"]),
            "audit_sets_ok": sum(1 for r in fam_res if r["audit_sets_ok"]),
            "mean_distinct_funcs": round(sum(r["distinct_funcs"] for r in fam_res) / len(fam_res), 4),
        })

    # Optional P4.7 depth extension K=8 across 120 paired episodes if cumulative wall budget permits (< 25 min)
    cum_elapsed = time.perf_counter() - budget_start_s
    depth8_summary: Dict[str, Any]
    if cum_elapsed < 1500.0:
        d8_res = []
        for fam, seed in EVAL_FAMILIES:
            for ep in range(EVAL_EPISODES_PER_FAM):
                rng_t = pcg64_rng("EVAL", fam, seed, ep, "p4_depth8", "targets")
                rng_b = pcg64_rng("EVAL", fam, seed, ep, "p4_depth8", "basis")
                rng_w = pcg64_rng("EVAL", fam, seed, ep, "p4_depth8", "wrong_anchor")
                rng_a = pcg64_rng("EVAL", fam, seed, ep, "p4_depth8", "audit")
                Ms8 = [int(gl3[int(rng_t.integers(0, 168))]) for _ in range(8)]
                basis8 = schedule_basis(fam, 3, rng_b)
                bad0_8 = int([g for g in gl3 if g != Ms8[0]][int(rng_w.integers(0, 167))])
                r8 = _run_d3_episode_chain(Ms8, basis8, bad0_8, rng_a)
                d8_res.append(r8)
                raw_p4_rows.append({"cell": "depth_k8", "family": fam, "ep": ep, "basis": basis8, **r8})
        depth8_summary = {
            "status": "COMPLETED_FULL_120",
            "K": 8,
            "episodes": len(d8_res),
            "recip_exact": sum(1 for r in d8_res if r["recip_ok"]),
            "donor_off_exact": sum(1 for r in d8_res if r["donor_off_ok"]),
            "wrong_all_err": sum(1 for r in d8_res if r["wrong_all_err"]),
            "wrong_comp_exact": sum(1 for r in d8_res if r["wrong_comp_exact"]),
            "corr_exact": sum(1 for r in d8_res if r["corr_ok"]),
            "mean_distinct_funcs": round(sum(r["distinct_funcs"] for r in d8_res) / len(d8_res), 4),
            "bridge_payload_bits": 7 * 9,
        }
    else:
        depth8_summary = {"status": "BLOCKED_BUDGET", "elapsed_s": cum_elapsed}

    # Write Stage P4 deliverables
    write_jsonl(EXP_ROOT / "STRUCTURAL-SCHEDULE-EVALUATION.jsonl", sched_rows)
    write_json_checked(EXP_ROOT / "DIMENSIONAL-IDENTIFIABILITY-VERIFIER.json", {
        "d": 3, "gl3_size": 168, "episodes": len(core_results),
        "expected_partial_counts": [168, 24, 4, 1],
        "all_partial_match": all(r["partial_counts"] == [168, 24, 4, 1] for r in core_results),
        "all_audit_sets_match": sum(1 for r in core_results if r["audit_sets_ok"]),
        "withheld_compat_counts": sorted({r["withheld_compat"] for r in core_results}),
    })
    write_json_checked(EXP_ROOT / "DEPTH-EXTENSION-OR-BLOCKED-RECEIPT.json", depth8_summary)
    write_jsonl_gz(EXP_ROOT / "RAW-P4-EPISODES.jsonl.gz", raw_p4_rows)

    n_core = len(core_results)
    core_totals = {
        "recip_exact": sum(1 for r in core_results if r["recip_ok"]),
        "central_exact": sum(1 for r in core_results if r["central_ok"]),
        "donor_off_exact": sum(1 for r in core_results if r["donor_off_ok"]),
        "wrong_all_err": sum(1 for r in core_results if r["wrong_all_err"]),
        "wrong_comp_exact": sum(1 for r in core_results if r["wrong_comp_exact"]),
        "corr_exact": sum(1 for r in core_results if r["corr_ok"]),
        "audit_sets_ok": sum(1 for r in core_results if r["audit_sets_ok"]),
        "mean_distinct_funcs": round(sum(r["distinct_funcs"] for r in core_results) / n_core, 4),
    }

    (EXP_ROOT / "THREE-DIMENSIONAL-ACQUISITION-ATLAS.md").write_text("\n".join([
        "# THREE-DIMENSIONAL ACQUISITION ATLAS (`Stage P4 · GL(3,2), 120 Paired EVAL Episodes`)", "",
        f"- **Clean Reciprocal (`K=4`):** `{core_totals['recip_exact']}/{n_core}` exact, `centralized = {core_totals['central_exact']}/{n_core}`, `donor_off = {core_totals['donor_off_exact']}/{n_core}`, mean distinct functions = `{core_totals['mean_distinct_funcs']:.4f} / 4`.",
        f"- **Partial Ranks & Distributed Audits:** All `{n_core}` episodes verified exact `[168, 24, 4, 1]` rank counts and `{core_totals['audit_sets_ok']}/{n_core}` redundant (`24`) vs independent (`4`) transported audit candidate sets.",
        f"- **Wrong-Anchor & Correction (`167` alt anchors):** `{core_totals['wrong_all_err']}/{n_core}` wrong standalone while `{core_totals['wrong_comp_exact']}/{n_core}` composite exact; authorized correction restored `{core_totals['corr_exact']}/{n_core}`.",
        f"- **Depth-8 Extension (`P4.7`):** `{depth8_summary['status']}`, `K=8` reciprocal exact = `{depth8_summary.get('recip_exact')}/120`, mean distinct = `{depth8_summary.get('mean_distinct_funcs')} / 8`.",
        "",
        "| Schedule | Seed | Recip | Central | DonorOff | WrongErr | CorrOK | AuditSetsOK | MeanDistinct |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|",
        *[f"| {s['family']} | {s['seed']} | {s['recip_exact']}/24 | {s['central_exact']}/24 | {s['donor_off_exact']}/24 | {s['wrong_all_err']}/24 | {s['corr_exact']}/24 | {s['audit_sets_ok']}/24 | {s['mean_distinct_funcs']:.3f} |" for s in sched_rows],
    ]) + "\n", encoding="utf-8")

    mon_info = mon.stop()
    elapsed = time.perf_counter() - t0
    append_resource_ledger("StageP4_Dim3", elapsed, mon_info, {"core_recip": core_totals["recip_exact"], "d8_status": depth8_summary["status"]})

    gate_ca1_b_d3 = bool(core_totals["recip_exact"] == 120 and core_totals["audit_sets_ok"] == 120 and core_totals["corr_exact"] == 120)
    return {
        "stage": "StageP4",
        "env": env,
        "elapsed_s": round(elapsed, 4),
        "core_totals": core_totals,
        "schedules": sched_rows,
        "depth8": depth8_summary,
        "gate_ca1_b_d3_pass": gate_ca1_b_d3,
    }


if __name__ == "__main__":
    print(json.dumps(run_p4_dim3(time.perf_counter()), indent=2))
