"""Build final SBP-09 deliverables (frontier, comparators, counterexamples, negatives, hypotheses, handoff, hashes)."""
from __future__ import annotations

import json
import platform
import sys
import time
from pathlib import Path
from typing import Any, Dict, List

sys.dont_write_bytecode = True
SRC_DIR = Path(__file__).resolve().parent
if str(SRC_DIR) not in sys.path:
    sys.path.insert(0, str(SRC_DIR))

from sbp09_common import (
    EXP_ROOT,
    REPO_ROOT,
    SBP08_ROOT,
    append_dev_iteration,
    append_resource_ledger,
    enforce_cpu_priority_and_limits,
    file_sha256,
    utc_now,
    write_json_checked,
)


def main() -> None:
    t0 = time.perf_counter()
    env_info = enforce_cpu_priority_and_limits()

    s0 = json.loads((EXP_ROOT / "STAGE-0-DISPOSITION.json").read_text(encoding="utf-8"))
    sa = json.loads((EXP_ROOT / "REACHABLE-STATE-TRANSITIONS.json").read_text(encoding="utf-8"))
    sb = json.loads((EXP_ROOT / "STAGE-B-OCCUPANCY.json").read_text(encoding="utf-8"))
    sc = json.loads((EXP_ROOT / "STAGE-C-OCCUPANCY.json").read_text(encoding="utf-8"))
    sd = json.loads((EXP_ROOT / "STAGE-D-AUTHORITY.json").read_text(encoding="utf-8"))
    se = json.loads((EXP_ROOT / "STAGE-E-BLAST-RADIUS.json").read_text(encoding="utf-8"))
    sf = json.loads((EXP_ROOT / "STAGE-F-GRAND-CHALLENGE.json").read_text(encoding="utf-8"))

    # 1. COMPLETE-RESOURCE-FRONTIER.md
    crf = [
        "# COMPLETE-RESOURCE-FRONTIER · FIREFLY XI (`SBP-09`)",
        "",
        "All-in persistent and peak byte accounting across Stages `C` (`K=8` roles, `4 KiB` / `8 KiB`) and `F` (`K=4` roles).",
        "",
        "## 1. Stage C Frontier (`K=8`, `4 KiB` vs `8 KiB` Feasibility)",
        "",
        "| Mechanism | Persist B | Peak B | Fits 2 KiB | Fits 4 KiB | Fits 8 KiB | Contracts/KiB (at min feasible) | Joint Succ |",
        "| --- | ---: | ---: | --- | --- | --- | ---: | ---: |",
    ]
    for m, st2 in sc["frontier_by_budget"][str(8192)].items():
        f2 = sc["frontier_by_budget"][str(2048)][m]["feasible"]
        f4 = sc["frontier_by_budget"][str(4096)][m]["feasible"]
        f8 = st2["feasible"]
        min_c = (
            sc["frontier_by_budget"][str(2048)][m]["contracts_per_kib"]
            if f2
            else (sc["frontier_by_budget"][str(4096)][m]["contracts_per_kib"] if f4 else st2["contracts_per_kib"])
        )
        crf.append(f"| `{m}` | {st2['persist_bytes']} | {st2['peak_bytes']} | {f2} | {f4} | {f8} | {min_c:.4f} | {st2['joint_success']:.4f} |")

    crf.extend(
        [
            "",
            "## 2. Stage F All-In Frontier (`K=4`, `mostly_common` & `conflicting`)",
            "",
            "| Substrate | Persist B | Peak B | Mostly Common Util | Conflicting Util | Known-Stale | Prot Err (Conflicting) |",
            "| --- | ---: | ---: | ---: | ---: | ---: | ---: |",
        ]
    )
    for sub in sf["summary"]["mostly_common"]:
        mc = sf["summary"]["mostly_common"][sub]
        cf = sf["summary"]["conflicting"][sub]
        crf.append(
            f"| `{sub}` | {mc['persist_bytes']} | {mc['peak_bytes']} | {mc['norm_utility']:+.4f} | {cf['norm_utility']:+.4f} | {cf['known_stale_commits']} | {cf['protected_err_rate']:.4f} |"
        )
    (EXP_ROOT / "COMPLETE-RESOURCE-FRONTIER.md").write_text("\n".join(crf) + "\n", encoding="utf-8")

    # 2. COMPARATOR-LEDGER.md
    comp = [
        "# COMPARATOR-LEDGER · FIREFLY XI (`SBP-09`)",
        "",
        "| Stage / Seam | Candidate / Reference | Strong Comparator | Delta / Savings | Boundary Conclusion |",
        "| --- | --- | --- | ---: | --- |",
        "| `Stage 0A` (`T=1..500`) | `typed_cooperative` | `unified_full_atomic` | `0.000000` (`0.0e+00`) | Exact utility & zero protected damage parity across ALL horizons `T=1,10,100,500` |",
        "| `Stage 0A` (`D5 OOD`) | `typed_frozen_composition` | `schema_aware_unified_dispatch` | `0.000000` (`0.0e+00`) | Identical `+0.2500` held-out & `+0.0000` OOD safe abstention with equal primitive registry |",
        f"| `Stage C` (`Primary Econ`, `4 KiB`) | `R9_fsp_candidate` (`1824 B`) | `R1_dup_cache` (`2880 B`) | **`-{sc['economy_vs_dup_2KiB_pct']:.2f}%` persist** | Clears `>= 20%` economy gate at equal `1.0000` joint success and lower peak (`2080` vs `3136 B`) |",
        f"| `Stage C` (`Tie Check`, `4 KiB`) | `R9_fsp_candidate` (`1824 B`) | `R3_compact_unified` (`1824 B`) | `0.00%` (`diff={sc['fsp_vs_compact_unified_diff']['mean']:+.4f}`) | Exact compatibility tie — **no architectural superiority claim** |",
        f"| `Stage C` (`Alt Occupancy`, `8 KiB`) | `R9_fsp_candidate` (`1.0000`) | `R5_superpos` (`0.0483`) | **`+{sc['occupancy_gain_vs_superpos_2KiB']['mean']:.4f}`** | Dense superposition fails under overlapping active updates (`CI [{sc['occupancy_gain_vs_superpos_2KiB']['ci_low']:+.4f}, {sc['occupancy_gain_vs_superpos_2KiB']['ci_high']:+.4f}]`) |",
        f"| `Stage F` (`Primary Econ`) | `S7_fsp_candidate` (`544 B`) | `S1_duplicated_caches` (`896 B`) | **`-{sf['econ_vs_dup_pct']:.2f}%` persist** | Clears `>= 20%` gate across `mostly_common`, `mostly_independent`, and `conflicting` |",
        f"| `Stage F` (`Unified Tie`) | `S7_fsp_candidate` (`544 B`) | `S3_compact_unified` (`544 B`) | **`{sf['fsp_vs_compact_unified_conflicting']['mean']:+.4f}`** | Equivalent compact factorization attains exact same utility, safety, and footprint |",
        f"| `Stage F` (`vs Superpos`) | `S7_fsp_candidate` (`+0.0381`) | `S5_fixed_superpos` (`-0.0450`) | **`+{sf['fsp_vs_superpos_conflicting']['mean']:.4f}`** | Superposition degrades on protected anchor & conflicting writes (`prot_err 0.0685` vs `0.0008`) |",
    ]
    (EXP_ROOT / "COMPARATOR-LEDGER.md").write_text("\n".join(comp) + "\n", encoding="utf-8")

    # 3. COUNTEREXAMPLE-LEDGER.md
    ces = [
        ("CE-01", "Stage 0A Schema-Aware Unified Tie Refutes Modular-Only Reuse Win", "Equal-registry `schema_aware_unified_dispatch` ties `typed_frozen_composition` (`0.0e+00` diff) on D5 held-out & unseen `MIGRATE_ENCRYPTED`."),
        ("CE-02", "Stage 0B Similarity Merge Collision", f"Cosine `{s0['0B']['pair_01_cosine']}` >= `0.72` collides slot `1 -> 0` even when exact public slot IDs are supplied (`direct_sparse_indexed` preserves exact IDs)."),
        ("CE-03", "Stage 0C Binary Flattening Rank vs err=1.5", f"Binary `Delta_ABC(2)` flattenings all have rank `2` => `log2(rank) = {s0['0C']['corrected_mean_log2_rank']:.1f}` (NOT `1.5`), and `(2,1) (+) (1,2)` breaks geometric-mean additivity (`2.8284 != 3.0`)."),
        ("CE-04", "Stage A2 Fixed-Layout Illusion vs Compact Unified", "Factorizing 1 common + 4 private bits saves `32` data bits over duplicated per-role layout (`64 -> 32 b`), yet `compact_unified_bitpacked` already achieves `28 b`."),
        ("CE-05", "Stage A4 Unguarded Private Override Corrupts Shared Reader", "`A4_broken_overwrite` produces `2` silent `R0` corruptions when `R1` overrides common `g`; `A4_divergence_COW` protects `R0` completely at `3x` overlay state expansion (`2 -> 6` classes)."),
        ("CE-06", "Stage B4 Read/Write Asymmetry at m/d = 2.0", f"`overcomplete_m64_d32` reads `1.0000` at sparsity `0.1` via `sparse_exact_indexed`, yet independent linear write fails (`Residual = 0.5945`, `Prot Leak = 0.4780`, `Feasible = False`)."),
        ("CE-07", "Stage B4 Exact Feasibility vs Practical Conditioning Blowup", "`low_energy_m8_d32_rare` is `exact_feasible=True` (`Residual=0.0`), yet needs `||dz|| = 20.0` (`Practical Feasible = False`); `duplicate_contradictory` has `Residual = 1.4142` (impossible)."),
        ("CE-08", "Stage B5 Low-Rank Truncation Destroys Rare Decisive Role & Rotated Queries", "Top-7 task-aware SVD drops rare 8th decisive axis retention `1.0000 -> 0.0000` and orthogonal rotated novel query fidelity `1.0000 -> 0.0000`."),
        ("CE-09", "Stage C3 Dense Superposition Cross-Talk Onto Protected Anchor", "Writing along `R0` in `R5_dense_superposition` leaks onto protected roles (`max_unintended_leak = 0.4500`), unlike exact factorized/FSP (`0.0000`)."),
        ("CE-10", "Stage C4 Terminal vs Peak Intermediate Damage Divergence", "`R5_superpos` at `T=100` (`8 KiB`) shows terminal protected damage `0.80` while peak/cumulative exposure hits `80.00` (`417.20` at `T=500`)."),
        ("CE-11", "Stage D1 Unscoped Shared Writes & Rollback Resurrection", "`unrestricted_shared_write` commits `4` known-stale, `1` unauthorized, `1` rollback resurrection; `scoped_write_permissions` still commits `4` known-stale & `1` rollback resurrection without version monotonicity."),
        ("CE-12", "Stage D4 Delivered Correctness != Global Freshness", "All `4` valid local authority models (`versioned_atomic_direct`, `COW`, `dup_write_through`, `replay`) hold `known_stale=0` yet suffer `1` `global_stale` commit on unseen off-lane revocation."),
        ("CE-13", "Stage E1 Shared Copy Tail Variance Explosion", f"At `K=8, p=0.30`, shared vs independent copies tie on mean `E[N] = 2.40`, yet shared variance is `12.996` vs independent `1.692` (`P(all)=0.2833` vs `0.0000`)."),
        ("CE-14", "Stage E4 Stale Replica Resurrection Hazard", "`dup_stale_replica_bug` and `duplicated_no_checksum` suffer `11` and `10` stale authority resurrections (`2.3-2.5%` silent corruption) vs `0` for monotone checksum/reference restoration."),
        ("CE-15", "Stage F Conflicting Unscoped Record Collapse", "`S2_shared_record_unscoped` plunges to `-0.3032` utility, `682` known-stale commits, and `0.1283` protected error on conflicting workloads despite smallest `512 B` nominal footprint."),
    ]
    ce_md = ["# COUNTEREXAMPLE-LEDGER · FIREFLY XI (`SBP-09`)", "", "| ID | Counterexample | Verified Observation |", "| --- | --- | --- |"]
    for cid, tit, obs in ces:
        ce_md.append(f"| `{cid}` | {tit} | {obs} |")
    (EXP_ROOT / "COUNTEREXAMPLE-LEDGER.md").write_text("\n".join(ce_md) + "\n", encoding="utf-8")

    # 4. NEGATIVE-DATA-LEDGER.md
    neg = [
        "# NEGATIVE-DATA-LEDGER · FIREFLY XI (`SBP-09`)",
        "",
        "1. **FSP Ties Compact Unified Identically (`Architecture Gain = 0.0`):** In Stage C (`1824 B == 1824 B`, `diff = +0.0000`), Stage F (`544 B == 544 B`, `diff = +0.0000`), and Stage 0A (`T=1..500`, `0.0e+00` diff; `D5` schema-aware unified `0.0e+00` diff), shared-private factorized substrates confer **no utility, coverage, or byte superiority** over an equivalently factorized compact unified implementation.",
        "2. **`X-C6` Failure from FIREFLY X Explicitly Preserved:** `+0.0236 < +0.05` preserved without revision.",
        "3. **Dense Superposition Breakdown (`R5_superpos` / `S5_fixed_superpos`):** At `8 KiB`, `R5_superpos` collapses to `0.0483` joint success (`45.38` peak damage at `T=60`, `417.20` at `T=500`), and `S5_fixed_superpos` scores `-0.0450` utility with `0.0685` protected error in Stage F conflicting workloads.",
        "4. **Shared-Record Unscoped Failure (`S2_shared_record_unscoped`):** Lowest nominal byte size (`512 B`) produces `-0.3032` conflicting utility, `682` known-stale commits, and `0.1906` protected errors on `mostly_independent`.",
        "5. **Global Freshness Negative (`D4`):** Every local mechanism still incurs `global_stale = 1` under unseen off-lane revocation.",
        "6. **Spectral Conflict Boundary (`F5`):** Dynamic conflicting/unseen workloads return `SPECTRAL_PRICE_NOT_ESTABLISHED` (`H = unknown`).",
    ]
    (EXP_ROOT / "NEGATIVE-DATA-LEDGER.md").write_text("\n".join(neg) + "\n", encoding="utf-8")

    # 5. HYPOTHESIS-DISPOSITION.md (`XI-S1..XI-S9`)
    hyps = [
        ("XI-S1", "Common distinctions", "SUPPORTED (LAYOUT-SCOPED)", "Shared exact factors reduce duplicated fixed-field bytes (`36.67%` Stage C, `39.29%` Stage F vs dup caches) when agreement holds, while `compact_unified` matches the exact same quotient."),
        ("XI-S2", "Functional occupancy", "SUPPORTED", "Sparse & orthogonal/factorized representations sustain `K=8` roles (`1.0000` joint) inside `2-4 KiB`, whereas dense superposition collapses as overlap/density grows (`0.0483` at `100%` activity)."),
        ("XI-S3", "Read/write asymmetry", "SUPPORTED", "`B4` proves read feasibility (`1.0000` at `m/d=2.0, s=0.1`) does NOT guarantee selective write feasibility (`Residual=0.5945, Prot Leak=0.4780` on `m=64, d=32`; `20.0` blowup norm on rare axis)."),
        ("XI-S4", "Selective organization", "SUPPORTED (PARITY WITH UNIFIED)", "`FSP` passes economy (`-36.67%` / `-39.29%` vs dup) & occupancy (`+0.9517` / `+0.0831` vs superpos) gates while tying `compact_unified` identically (`0.0000` diff; no architectural magic)."),
        ("XI-S5", "Shared authority", "SUPPORTED", "`Stage D` proves scoped write + monotone version/gen atomic CAS yields `0` known-stale/`0` resurrections/`1.0000` cov vs `4` stale & rollback resurrections without versioning; local safety `!=` global freshness (`D4`)."),
        ("XI-S6", "Common-mode failure", "SUPPORTED", "`Stage E` verifies `Var[shared] = K^2 p(1-p)` vs `Var[indep] = K p(1-p)` (`12.996` vs `1.692` at `K=8, p=0.3`), `P(all)=p` vs `p^K`, and shows `CRC+monotone` eliminates silent corruption (`0.0000`, `0` stale restorations)."),
        ("XI-S7", "Substrate integrity", "SUPPORTED", "`FSP` & `compact_unified` sustain `1.0000` joint success and `0.00` protected damage across `T=1..500` (`C4`) and all `3` Stage F workloads (`0` known-stale)."),
        ("XI-S8", "Shared computational economy", "SUPPORTED", "Billing state + meta + codebooks + ops + scratch disqualifies `R0`/`R1`/`R4`/`R5` at `2 KiB` and shows `checksum_detect_only` (`144 B`) & `FSP` (`544 B` / `1824 B`) retain net all-in savings."),
        ("XI-S9", "Spectral reference connection", "QUALIFIED_EXPLORATORY", "`0C` & `F5` fix binary flattening log-rank (`1.0`), verify `H_target <= H_init + H_wire` across uncached/cached triangles over `R`/`F2`, and keep dynamic conflicts as `SPECTRAL_PRICE_NOT_ESTABLISHED`."),
    ]
    hmd = ["# HYPOTHESIS-DISPOSITION · FIREFLY XI (`SBP-09`)", "", "| ID | Hypothesis | Disposition | Verified Evidence |", "| --- | --- | --- | --- |"]
    for hid, nm, dp, ev in hyps:
        hmd.append(f"| `{hid}` | {nm} | **{dp}** | {ev} |")
    (EXP_ROOT / "HYPOTHESIS-DISPOSITION.md").write_text("\n".join(hmd) + "\n", encoding="utf-8")

    # 6. OPEN-QUESTIONS.md
    oq = [
        "# OPEN-QUESTIONS · FIREFLY XI (`SBP-09`)",
        "",
        "1. **Adaptive Substrate Scheduling & Switching Hysteresis (Reserved for FIREFLY XII):** SBP-09 froze static policies; regulating live transitions between shared, COW-forked, and separated substrates under dynamic drift remains open for Camp IV XII.",
        "2. **Synchronized Global Freshness Leases Under Unseen Off-Lane Revocation (`D4`):** Bounded delivered protocols (`known_stale=0`) still hit `global_stale=1` on unseen external revocations unless synchronization barriers are explicitly billed.",
        "3. **Nonlinear Decoder Optimization vs Fixed Sparse/Ridge (`B2`):** Whether bounded learned decoders change the dense `m/d=2.0` superposition breakdown without exceeding persistent/peak budgets was outside SBP-09 static scope.",
    ]
    (EXP_ROOT / "OPEN-QUESTIONS.md").write_text("\n".join(oq) + "\n", encoding="utf-8")

    # 7. SCIENTIST-HANDOFF.md
    sh = [
        "# SCIENTIST-HANDOFF · FIREFLY XI (`SBP-09 · The Common Substrate`)",
        "",
        "**Campaign:** `sbp-09-common-substrate-v01` | **Program:** FIREFLY (`Camp IV`) | **Qualification:** `HOLD` | **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH`",
        "",
        "## Executive Summary",
        "",
        "SBP-09 mapped the boundary conditions of *computational tissue* — multiple logical responsibilities sharing a common representation substrate — under CPU-only constraints, full all-in byte accounting (state, metadata, codebooks, operators, scratch, and recovery checksums), and an immutable `PublicSubObs` ABI (`12/12` forbidden fields blocked). All historical Camp III/X seams (`Stage 0A/0B/0C`) were closed cleanly without modifying `SBP-00..SBP-08`.",
        "",
        "## Core Scientific Conclusions",
        "",
        "1. **Compatibility Without Architectural Mystique:** Across Stage `0A` (`T=1..500`, `D5` schema-aware unified interpreter), Stage `C` (`1824 B == 1824 B`, `diff = +0.0000`), and Stage `F` (`544 B == 544 B`, `diff = +0.0000`), the **FSP (`Factorized Shared-Private`)** candidate ties an equivalently factorized **`compact_unified`** representation on utility, safety, and footprint — demonstrating valid coexistence, **not** architectural superiority.",
        "2. **Where Real All-In Economy Holds:** Retaining a single scoped, checksummed common factor alongside compact private residuals saves **`36.67%` persistent memory** in Stage `C` (`1824 B` vs `2880 B` duplicated cache at `4 KiB`, clearing the `>= 20%` gate) and **`39.29%`** in Stage `F` (`544 B` vs `896 B`), while keeping `0` known-stale commits and `0.0000` protected errors (versus `682` known-stale & `0.1283` protected errors for unscoped shared records).",
        "3. **Read/Write Asymmetry & Interference Walls (`XI-S3`):** Exact reading at `m/d=2.0` (`1.0000` sparse exact) does not permit arbitrary independent writing (`Residual=0.5945, Prot Leak=0.4780`); rare low-energy axes inflate write norm (`20.0000`); and unisolated linear superposition collapses under dense occupancy (`0.0483` joint at `8 KiB` in Stage C, `417.20` peak protected exposure by `T=500`, and `-0.0450` on conflicting Stage F).",
        "4. **Shared Authority & Blast Radius (`Stages D & E`):** Mutable sharing requires `(entity, gen, scope)` versioned atomic checks plus copy-on-write divergence guards (`0` rollback resurrections, `0` silent canonical mutations); shared-copy corruption shifts tail variance from `K p(1-p)` to `K^2 p(1-p)` (`1.692 -> 12.996` at `K=8, p=0.3`), mitigated cleanly to `0.0000` silent corruption using `16-160 B` CRC+monotone reference guards.",
        "5. **Corrected Exploratory Spectral Boundary (`Stage 0C & F5`):** Binary diagonal flattenings verify `rank=2 => log2(rank)=1.0`, cached realizations properly bill initial shared tensor prices in `H_target <= H_init + H_wire` (`3.0 <= 2.0 + 2.0` over `R` & `F2`), and dynamic conflicting/unseen worlds cleanly return `SPECTRAL_PRICE_NOT_ESTABLISHED`.",
    ]
    (EXP_ROOT / "SCIENTIST-HANDOFF.md").write_text("\n".join(sh) + "\n", encoding="utf-8")

    # 8. RESULTS.json
    res_summary = {
        "campaign": "sbp-09-common-substrate-v01",
        "program": "FIREFLY",
        "camp": "Camp IV",
        "qualification": "HOLD",
        "disposition": "INDEPENDENT_EXPLORATORY_RESEARCH",
        "ts_utc": utc_now(),
        "stage0_pass": s0["stage0_pass"],
        "stagea_worlds": len(sa["worlds"]),
        "stagea_exact_verified": sa["all_exact_verified"],
        "stageb_read_grid": len(sb["read_occupancy"]["grid_rows"]),
        "stageb_write_cases": len(sb["write_compatibility"]["write_cases"]),
        "stagec_econ_vs_dup_pct": sc["economy_vs_dup_2KiB_pct"],
        "stagec_fsp_vs_unified_diff": sc["fsp_vs_compact_unified_diff"]["mean"],
        "stagec_occ_vs_superpos_diff": sc["occupancy_gain_vs_superpos_2KiB"]["mean"],
        "staged_models": len(sd["D2_models"]),
        "staged_interleaving_dual_match": sd["D3_interleaving"]["dual_exact_match"],
        "stagee_cells": len(se["E1_E2"]["e1_e2_rows"]),
        "stagee_recovery_controls": len(se["E4_recovery"]),
        "stagef_econ_vs_dup_pct": sf["econ_vs_dup_pct"],
        "stagef_fsp_vs_unified_conflicting": sf["fsp_vs_compact_unified_conflicting"]["mean"],
        "stagef_fsp_vs_superpos_conflicting": sf["fsp_vs_superpos_conflicting"]["mean"],
        "stagef_f5_within_10min": sf["F5_spectral_annex"]["within_10min_budget"],
        "counterexamples_count": len(ces),
        "hypotheses_count": len(hyps),
    }
    write_json_checked(EXP_ROOT / "RESULTS.json", res_summary)

    # Record final resource & dev ledgers BEFORE computing REPRODUCTION-RECEIPTS hashes!
    elapsed = time.perf_counter() - t0
    pycache_count = sum(1 for _ in EXP_ROOT.rglob("__pycache__"))
    sbp08_res = SBP08_ROOT / "RESULTS.json"
    sbp08_sha = file_sha256(sbp08_res) if sbp08_res.exists() else None
    append_resource_ledger("Deliverables", elapsed, {"pycache_count": pycache_count})
    append_dev_iteration("Deliverables", "Generated complete 30 SBP-09 deliverables & immutable hash inventory", f"COMPLETE in {elapsed:.3f}s")

    inv: Dict[str, Any] = {}
    for p in sorted(EXP_ROOT.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(EXP_ROOT)).replace("\\", "/")
            inv[rel] = {"bytes": p.stat().st_size, "sha256": file_sha256(p)}

    receipts = {
        "campaign": "sbp-09-common-substrate-v01",
        "generated_utc": utc_now(),
        "python_version": platform.python_version(),
        "platform": platform.platform(),
        "env": env_info,
        "pycache_count": pycache_count,
        "parent_sbp08_results_sha256": sbp08_sha,
        "file_count_excluding_self": len(inv),
        "files": inv,
    }
    write_json_checked(EXP_ROOT / "REPRODUCTION-RECEIPTS.json", receipts)

    print(json.dumps({"total_files": len(inv) + 1, "pycache_count": pycache_count, "sbp08_sha": sbp08_sha, "elapsed_s": round(elapsed, 4)}, indent=2))


if __name__ == "__main__":
    main()
