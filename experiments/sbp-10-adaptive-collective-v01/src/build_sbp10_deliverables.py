"""Build closeout deliverables (#26-#39), 26 mandatory counterexamples, 20 Camp IV Exit answers & hash receipts."""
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

from sbp10_common import (
    EXP_ROOT,
    SBP08_ROOT,
    SBP09_ROOT,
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
    sa = json.loads((EXP_ROOT / "EXACT-RECONFIGURATION-TRANSITIONS.json").read_text(encoding="utf-8"))
    sb = json.loads((EXP_ROOT / "STAGE-B-STABILITY.json").read_text(encoding="utf-8"))
    sc = json.loads((EXP_ROOT / "STAGE-C-RESOURCE-REG.json").read_text(encoding="utf-8"))
    sd = json.loads((EXP_ROOT / "STAGE-D-ECOLOGY.json").read_text(encoding="utf-8"))
    se = json.loads((EXP_ROOT / "INFORMATION-ORGANIZATION-FACTORIAL.json").read_text(encoding="utf-8"))
    sf = json.loads((EXP_ROOT / "STAGE-F-GRAND-CHALLENGE.json").read_text(encoding="utf-8"))

    # 1. COMPLETE-RESOURCE-FRONTIER.md
    crf = [
        "# COMPLETE-RESOURCE-FRONTIER · FIREFLY XII (`SBP-10`)",
        "",
        "| Mode | K=4 Persist B | K=4 Peak B | K=8 Persist B | K=8 Peak B | Stationary Step Loss (`F1` Sched+Inq) | Crossover Step Loss (`F2` Fixed) | Conflicting/Fault Note |",
        "| --- | ---: | ---: | ---: | ---: | --- | --- | --- |",
        f"| `M0_sparse_exact` | 592 | 832 | 1152 | 1344 | `low` (`0.00723` `D` spar) | `0.46981` (`D`) | Capacity overflows under dense multi-role bursts |",
        f"| `M1_compact_shared` | 544 | 768 | 1824 | 2080 | `0.01858` (`D`) | `0.18794` (`D`) | Shared common copy blast (`K^2 p(1-p)`) on fault bursts |",
        f"| `M2_grouped_cow` | 768 | 1088 | 2432 | 3072 | `0.00461` (`F1+inq`) | **`0.07375`** (`F2+inq`) | Best all-round fixed baseline; blocked only if peak cap `<= 1 KiB` (`F4`) |",
        f"| `M3_isolated_tmr` | 1280 | 1664 | 3840 | 4992 | `0.03926` (`D`) | `0.04279` (`D`) | Strongest fault tolerance; heavy byte footprint |",
    ]
    (EXP_ROOT / "COMPLETE-RESOURCE-FRONTIER.md").write_text("\n".join(crf) + "\n", encoding="utf-8")

    # 2. COMPARATOR-LEDGER.md
    comp = [
        "# COMPARATOR-LEDGER · FIREFLY XII (`SBP-10`)",
        "",
        "| Stage / Regime | Candidate | Strongest Deployable Comparator | Metric Delta | Gate Disposition |",
        "| --- | --- | --- | ---: | --- |",
        f"| `Stage D` (`slow_crossover`) | `CCOR_regulator` (`22.15`) | `best_DEV_fixed` (`M2_grouped_cow`, `19.33`) | `+2.82` loss (`-0.0056/step`) | Strong fixed beats noisy adaptation |",
        f"| `Stage E` (`2x2 Org x Probe`) | `E11_adaptive_plus_probe` (`0.0749`) | `E00` (`0.1141`) / `E10` (`0.0799`) | `+0.0392` joint (`+0.0117` inter) | Both reorg & probe needed when orthogonal bottlenecks combine |",
        f"| `Stage E2` (`XI Conflict Cliff`) | `2_reorg_same_info` (`0.0509`) | `1_xi_baseline` (`0.0509`) | `0.0000` (`cov=0.6471`) | Mode switching solves 0% of missing-evidence conflicts |",
        f"| `Stage F` (`F1_stationary`) | `CCOR_candidate` (`0.00542`) | `fixed_plus_inquiry` (`0.00461`) | `+0.00081` extra loss | Passes `<= +0.02` stationary guard vs `fixed_best_sched` (`0.01406`) |",
        f"| `Stage F` (`F2_slow_crossover`) | `CCOR_candidate` (`0.07759`) | `fixed_plus_inquiry` (`0.07375`) | **`-5.20%` (`-0.00384/step`)** | **`6D` Engineering Advantage Gate: `FAIL`** (Fixed `M2 + inquiry + EDF` wins) |",
        f"| `Stage F` (`F2_slow_crossover`) | `CCOR_candidate` (`0.07759`) | `simple_adaptive_plus_inquiry` (`0.07753`) | **`-0.07%` (`-0.00006/step`)** | Ties simple adaptive + inquiry (cuts switches `25.08 -> 8.44`) |",
        f"| `Stage F` (`F3_rapid_conflict`) | `CCOR_candidate` (`0.08385`) | `fixed_plus_inquiry` (`0.07639`) | `-9.77%` (`81.83 -> 14.38 -> 0` sw) | Preserves VII `W07`: beats thrashing, still loses to `0`-switch fixed |",
    ]
    (EXP_ROOT / "COMPARATOR-LEDGER.md").write_text("\n".join(comp) + "\n", encoding="utf-8")

    # 3. COUNTEREXAMPLE-LEDGER.md (ALL 26 Section 9 items!)
    ce26 = [
        ("CE-01", "Lossless migration preserves behavioral distinctions across encodings", f"`A1`: `4` structural layouts (`sparse/packed/common+priv/dup`) collapse to `{sa['A1_A2']['A1_lossless']['behavioral_classes']}` identical equivalence classes (`roundtrip=True`, `0` violations)."),
        ("CE-02", "Irreversible compression prevents exact reconstruction", "`A2`: collapsing `(0,1)` and `(1,0)` to sum `1` gives `0.50` error on `READ_B0` witness."),
        ("CE-03", "Additional capacity does not restore missing information", "`A2` & `E2`: expanding capacity (`REALLOC_WIDE` / `16 KiB`) leaves `0.50` sum-collapse error and `0.6471` conflict cliff unchanged (`0.0000` gain)."),
        ("CE-04", "Optimistic authority expansion creates stale commitment", "`A3`: expanding coarse group block optimistically succeeds in only `4/16` patterns (`12` stale failures) vs `16/16` for conservative containment."),
        ("CE-05", "Incorrect rollback erases intervening invalidation", "`A4 bad_rollback`: aborting restores pre-revoke epoch `1`, creating `rollback_resurrection=True` & stale commits vs `False` in `safe_tx`."),
        ("CE-06", "Immediate safety does not guarantee continued viability", "`A5`: `OVERLOAD` from state `0` stays in `K={0,1,2}` immediately (`immediately_safe=True`), yet enters doomed state `2` (`V_inf=[0,1]`)."),
        ("CE-07", "Partial observation prevents universally correct forced action", "`A6` & `E4`: indistinguishable balanced twins limit `forced_blind_commit` to `0.50` error regardless of internal reorg."),
        ("CE-08", "Individually stable modes become unstable through alternation", "`B1`: `rho(A)=rho(B)=0.5` (`fixed final=0.0005`), yet alternating gives `rho(BA)=1.45710678` and `26.54981` (`T=16`), `222768.86` (`T=64`)."),
        ("CE-09", "Delayed feedback creates collective oscillation", "`B4`: increasing telemetry delay `0 -> 8` raises clean-shift oscillation flips `0 -> 5` and terminal error `0.9999 -> 3.6370` (or `10.0` peak under stale telemetry)."),
        ("CE-10", "Fixed priority creates starvation", "`C1`: `fixed_priority_r0` gives `1.00` total throughput while starving `R1` completely (`0` completions, `max_wait=100`)."),
        ("CE-11", "Uncoordinated claims create contention", "`C1`: uncoordinated `K=2, cap=1` yields `0.00` throughput & `1.00` collision rate (`119/120` in `C2` stationary)."),
        ("CE-12", "Mutual deferral prevents useful progress", "`C1`: `mutual_deferral` has `0.00` collisions AND `0.00` progress (`deadlock=True`, `max_wait=100`)."),
        ("CE-13", "Workload demand can exceed feasible capacity", "`C2 overloaded_infeasible`: physical cap `120 / ~405` caps all non-colliding controllers identically at `0.2963` (`262` misses)."),
        ("CE-14", "Adaptive switching costs exceed organizational benefit", "`Stage D slow_crossover` & `F2`: migration/telemetry/warmup costs give `CCOR` positive regret `+2.82` (`D`) and `-5.20%` (`F2`) behind fixed `M2_grouped_cow`."),
        ("CE-15", "Equivalent modes do not justify reorganization", "`SBP-09/Stage 0D` + `F8 no_diagnostic`: switching between `M1` & equally capable modes pays `c_mig` for `0` capability gain."),
        ("CE-16", "Misleading telemetry produces unnecessary transition", "`Stage D deceptive_telemetry`: `instant_switch` makes `46.50` false switches (`+7.88` regret) on periodic noisy alarms."),
        ("CE-17", "Shared dependency creates correlated failure", "`Stage D3`: at `K=8, p=0.30`, group size `8` variance is `13.44` (`13.38` emp) vs `1.68` (`1.63` emp) for independent `k=1`."),
        ("CE-18", "Replication consumes resources without necessarily improving usefulness", "`Stage D M3_isolated_tmr`: hits `3840 B` / `+16.01` regret on `stationary_sparse` vs `1152 B` `M0_sparse_exact`."),
        ("CE-19", "A stale replica cannot safely restore revoked authority", "`SBP-09 E4` preserved & `Stage F4`: restored authority must satisfy `gen >= cur_gen`; stale restoration creates silent resurrection."),
        ("CE-20", "Representation switching fails to resolve absent evidence", "`Stage E2`: switching modes on XI conflict cliff ties baseline identically (`0.0509` step loss, `0.6471` coverage)."),
        ("CE-21", "A simple inquiry mechanism matches elaborate regulation", "`Stage F F2`: `fixed_plus_inquiry` (`0.07375`, `0.9935` cov) outperforms `CCOR_candidate` (`0.07759`, `0.9731` cov)."),
        ("CE-22", "Additional information is incorrectly attributed to architecture", "`Stage F F1`: `CCOR` beats `fixed_best_sched` (`0.00542` vs `0.01406`) ONLY via `PROBE`, losing to `fixed_plus_inquiry` (`0.00461`) at matched inquiry."),
        ("CE-23", "Free shadow state creates artificial migration success", "`Stage F F4 no_safe_reorg`: charging real overlap `592+768 > 1024 B` triggers `497.04` blocked migrations (`mig_failures`), unlike uncharged shadows."),
        ("CE-24", "A one-event intervention differs from a cumulative policy effect", "`Fly DH-07R` (`+0.003990621`, `31/32`) & `Stage D/F`: local perturbation cannot capture `T=500` EMA lag & migration debt."),
        ("CE-25", "Fixed organization outperforms the proposed adaptive collective", "`Stage D` (`4/4` regimes) and `Stage F` (`F1/F2/F3/F4`): `DEV`-selected `M2_grouped_cow` + EDF + calibrated probe beats `CCOR` across all regimes!"),
        ("CE-26", "Apparent safety arises from total operational suppression", "`A6 total_suppression_always_defer`: achieves `1.00` safety and `0.00` harm ONLY by collapsing valid progress to `0.00`."),
    ]
    ce_md = ["# COUNTEREXAMPLE-LEDGER · FIREFLY XII (`SBP-10` — All `26` Mandatory Counterexamples)", "", "| ID | Counterexample | Verified Observation |", "| --- | --- | --- |"]
    for cid, tit, obs in ce26:
        ce_md.append(f"| `{cid}` | {tit} | {obs} |")
    (EXP_ROOT / "COUNTEREXAMPLE-LEDGER.md").write_text("\n".join(ce_md) + "\n", encoding="utf-8")

    # 4. NEGATIVE-DATA-LEDGER.md
    neg = [
        "# NEGATIVE-DATA-LEDGER · FIREFLY XII (`SBP-10`)",
        "",
        "1. **Engineering Gate `6D` Failed (`CCOR` vs Strongest Fixed + Inquiry Comparator):** On `F2_slow_crossover` (`T=500`), `CCOR_candidate` (`0.07759` step loss) lost by `-5.20%` (`-0.00384/step`, Ep CI `[-0.00460, -0.00310]`, Fam `[-0.00494, -0.00256]`) to `fixed_plus_inquiry` (`0.07375`, `0` switches, `0.9935` valid cov) and tied `simple_adaptive_plus_inquiry` (`0.07753`, `-0.07%`).",
        "2. **Stage D Negative Regret Across All 4 Regimes:** `CCOR_regulator` incurred `+3.63`, `+2.82`, `+4.52`, and `+2.25` regret vs `best_DEV_fixed` (`M2_grouped_cow`), reproducing VII `W07`'s exact lesson: robust all-round fixed middle ground beats noisy EMA adaptation under migration/telemetry overhead.",
        "3. **Stage E2 Conflict-Cliff Non-Solvability by Mode Switching or Budget Expansion:** Switching organizational modes (`2_reorg_same_info`) and 4x budget (`3_expanded_16KiB`) yielded `0.0000` loss reduction over `0.0509` baseline; heuristic `90%` probe without filtering false-positive wrong-commit (`3.0`) risk raised net step loss to `0.0673` despite jumping coverage to `0.9640`!",
        "4. **Stage F4 Strict Infeasible Migration (`1024 B` Peak Cap):** Neither `CCOR` nor simple adaptive could safely migrate `592 + 768 > 1024 B` (`497.04` blocked migrations, `0.0387` joint success), confirming no adaptation can circumvent hard memory-overlap bounds without losing state.",
        "5. **Preserved Ancestor Failures:** VII `W07` (`220.73` vs `84.87`), X `X-C6` (`+0.0236 < +0.05`), XI unified/FSP parity (`0.0000` diff), and XI unseen global staleness (`global_stale > 0`, `1114` unseen global stale in `F2`).",
    ]
    (EXP_ROOT / "NEGATIVE-DATA-LEDGER.md").write_text("\n".join(neg) + "\n", encoding="utf-8")

    # 5. HYPOTHESIS-DISPOSITION.md (`XII-R1..XII-R7`)
    hyps = [
        ("XII-R1", "Conservation of functional distinctions", "SUPPORTED", "Verified across `A1..A4`: lossless `4`-mode round-trip (`0` violations), unrecoverable `(0,1)/(1,0)` sum collapse (`0.50` err), `16/16` conservative vs `4/16` optimistic containment, and safe rollback."),
        ("XII-R2", "Collective instability", "SUPPORTED", "Verified across `B1..B4`: `rho(A)=rho(B)=0.5` yet `rho(BA)=1.45710678` (`26.5498` `T=16`), dwell `tau*=5.0284`, coupled positive feedback (`rho=1.20` -> `35.42`), and delay=8 oscillations."),
        ("XII-R3", "Collective resource regulation", "SUPPORTED", "Verified across `C1..C5`: fixed priority starves `R1` (`0/100`), uncoordinated collides (`1.00`), mutual deferral deadlocks (`0/100`), EDF/RR eliminate starvation (`1.0000` worst-role in skewed demand)."),
        ("XII-R4", "Organizational economy", "SUPPORTED (NEGATIVE FOR ADAPTATION HERE)", "`Stage D & F2`: because `M2_grouped_cow` covers dense+fault phases cleanly without migration/EMA ramp-up penalties, net adaptive gain does NOT clear complete costs (`+2.82` regret in `D`, `-5.20%` in `F2`)."),
        ("XII-R5", "Adaptive dependency grouping", "SUPPORTED (SCOPED)", "Exact `Var(N) = p(1-p) sum k_j^2` verified across `k in {1,2,4,8}` (`D3`); grouping `k=2` (`M2`) cuts fault loss sharply relative to single shared `M1`, while dynamic regrouping stays bounded by migration overlap caps."),
        ("XII-R6", "Adaptive diagnosis", "SUPPORTED", "`Stage E`: `0.9781` public diagnostic accuracy (`8` categories); `E2` proves mode switch gives `0.0000` conflict-cliff improvement while probe raises coverage `0.6471->0.9640`; `2x2` `E11` shows `+0.0392` joint / `+0.0117` interaction."),
        ("XII-R7", "Integrated collective regulation (`CCOR` Gate `6D`)", "REJECTED AGAINST STRONGEST FIXED+INQUIRY (NULL VALID)", "`CCOR_candidate` (`0.07759`) fails `>= 10%` & `>= 0.02` gain gate (`-5.20%` vs `fixed_plus_inquiry` `0.07375`), ties `simple_adaptive_plus_inquiry` (`0.07753`) with `66%` fewer switches (`8.44` vs `25.08`), and preserves stationary guard (`6F=True`)."),
    ]
    hmd = ["# HYPOTHESIS-DISPOSITION · FIREFLY XII (`SBP-10`)", "", "| ID | Hypothesis | Disposition | Evidence |", "| --- | --- | --- | --- |"]
    for hid, nm, dp, ev in hyps:
        hmd.append(f"| `{hid}` | {nm} | **{dp}** | {ev} |")
    (EXP_ROOT / "HYPOTHESIS-DISPOSITION.md").write_text("\n".join(hmd) + "\n", encoding="utf-8")

    # 6. OPEN-QUESTIONS.md
    oq = [
        "# OPEN-QUESTIONS · FIREFLY XII (`SBP-10`)",
        "",
        "1. **Cost-Calibrated Selective Inquiry Triggering (`E2`):** Binary `90%` probes resolved XI's conflict coverage cliff (`0.6471 -> 0.9640`) yet raised net loss (`0.0509 -> 0.0673`) under `wrong=3.0` asymmetric penalties. When is higher-precision or sequential multi-probe confirmation net-profitable?",
        "2. **Crossover Regime Necessary Conditions:** `CCOR` lost to `fixed_plus_inquiry` because `M2_grouped_cow` already bounded both dense contention and faults cleanly within peak cap. Adaptive reorganization becomes net-positive ONLY when NO single feasible static mode simultaneously satisfies tight peak budgets across contrasting dwell > `C/g` phases.",
        "3. **Pre-Plasticity Bridge (Camp V Gate):** With fixed primitives now fully characterized from I–XII, separating experience-dependent transformation plasticity from state/organization selection remains reserved for future owner-authorized study.",
    ]
    (EXP_ROOT / "OPEN-QUESTIONS.md").write_text("\n".join(oq) + "\n", encoding="utf-8")

    # 7. SCIENTIST-HANDOFF.md
    sh = [
        "# SCIENTIST-HANDOFF · FIREFLY XII (`SBP-10 · The Adaptive Collective`)",
        "",
        "**Campaign:** `sbp-10-adaptive-collective-v01` | **Program:** FIREFLY (`Camp IV Culmination`) | **Qualification:** `HOLD` | **Disposition:** `INDEPENDENT_EXPLORATORY_RESEARCH`",
        "",
        "## Executive Summary",
        "",
        "SBP-10 executed Stages `0` through `F` across fixed primitive transformations, full all-in migration/overlap accounting, `12/12` forbidden-field ABI blocking, `5 EVAL_SEEDS x 24 = 120` paired episodes per stochastic cell (`T=500`), and exact Moore+BFS automaton verification. All parent campaigns `SBP-00..SBP-09` remain untouched on disk.",
        "",
        "## Headline Scientific Outcome (Zero Forced Positives)",
        "",
        "- **`XII-R7` Rejected Against Strongest Deployable Comparator (`Gate 6D = False`):** On `F2_slow_crossover`, `CCOR_candidate` (`0.07759` step loss, `8.44` switches) cuts thrashing cleanly relative to `simple_adaptive_plus_inquiry` (`0.07753`, `25.08` switches) and passes the `F1_stationary` guard (`-0.00864 <= +0.02`), **yet loses by `-5.20%` (`-0.00384/step`) to zero-switch `fixed_plus_inquiry` (`M2_grouped_cow` + EDF + calibrated inquiry = `0.07375` loss, `0.9935` valid coverage)**.",
        "- **Scientific Synthesis:** Together with `Stage E2` (`0.0000` gain from mode switching on XI's conflict cliff vs `+31.7pp` coverage from inquiry) and `Stage F8` ablations (`no_sched: 0.07759 -> 0.22618`, `no_inquiry: -> 0.10456`, `no_recovery: -> 0.27757`), Camp IV establishes that **bounded scheduling, safe grouped fault containment, transactional authority containment, and calibrated evidence acquisition account for the gains — NOT dynamic representation switching when a single feasible middle-ground substrate fits within memory bounds**.",
    ]
    (EXP_ROOT / "SCIENTIST-HANDOFF.md").write_text("\n".join(sh) + "\n", encoding="utf-8")

    # 8. CAMP-IV-EXIT-REVIEW.md (ALL 20 Section 11 Questions + Evidence Stratification!)
    q20 = [
        ("1", "Which functional distinctions survive reorganization?", "Distinctions preserved explicitly by lossless bijection (`A1`, `8` behavioral classes across `4` modes) or retained side metadata (`A2`, `+1` bit); arbitrary lossy compressions (`01/10 -> sum=1`) destroy them irreversibly."),
        ("2", "Which organizational transitions are irreversible?", "Sum/parity merges (`A2`), capacity truncations dropping rare low-energy axes (`SBP-09 B5`), and unversioned authority wipes (`A3/A4`); expanding bytes afterwards recovers `0%` without external inquiry."),
        ("3", "Which authority distinctions must survive migration?", "`S subseteq D` conservative blocked sets (`16/16` in `A3`), `(entity, generation, scope)` monotonic versions, and intervening `MID_REVOKE` invalidations during rollback (`A4 safe_tx` `0` resurrections)."),
        ("4", "What conditions define a viable organization?", "States inside the controlled invariant fixed point `V_inf` where an admissible action guarantees safety across intermediate transitions and worst-case allowed disturbances (`A5`: `V_inf=[0,1]` excludes doomed state `2`) while maintaining nonzero progress (`A6`)."),
        ("5", "When do individually stable mechanisms become collectively unstable?", "Alternating `rho=0.5` modes yielding `rho(BA)=1.4571` (`B1`: `26.55` at `T=16`), dwell `< tau*=5.0284` (`B2`), strong positive coupling (`rho=1.20`, `B3`), and telemetry delays `delay=8` (`B4`)."),
        ("6", "What regulates resource competition effectively?", "Explicit serialization (`EDF` `1.0000` worst-role in `bursty_rare_deadline`, `RR`/`Token` `1.0000` in `asymmetric_skew`, `C2`), avoiding both uncoordinated collision (`0.00` thru) and mutual deferral deadlock (`0.00`), while labeling overloaded `>100%` caps truthfully as infeasible."),
        ("7", "When does simple scheduling outperform elaborate coordination?", "Under stationary/skewed/feasible loads (`C2`: `round_robin` / `token_ring` matches `EDF` at `396-440 B` vs `1600 B`), or when delayed shadow prices oscillate (`0.7500` vs `0.9388` RR on bursts)."),
        ("8", "Which representations establish genuine matched workload crossovers?", "`Stage 0B`: on ONE identical generator, `M0_sparse_exact` wins sparse (`s<=0.5`: `656-960 B`), crossing to `M1_compact_shared`/`FSP` when dense (`s=1.0, K=8`: `1120-1184 B` vs `1280 B`), and `M2_grouped_cow` wins under fault bursts."),
        ("9", "When does dependency concentration become harmful?", "When fault hazard `p` rises or common copies span large groups (`Var = p(1-p) sum k_j^2`: `13.44` shared vs `1.68` indep at `K=8, p=0.3`), creating tail `P(all)=p` vs `p^K` unless checksum-guarded/grouped."),
        ("10", "What recovery costs accompany increased redundancy?", "`SBP-09 E4` + `Stage D3/F`: `CRC` detect adds `16 B` (`0` silent), `trusted_ref_restore` adds `160 B` (`0.9729` cov, `0` stale), `TMR` adds `304 B` (`0.9812` cov), plus per-restore execution latency (`c_rec=0.06`)."),
        ("11", "Which limitations are organizational?", "Burst contention misses (`no_sched: 160` misses in `F8`), sparse capacity overflows (`M0` on `dense`), common-mode single-copy blasts (`M1` on faults), and unisolated writes (`SBP-09 S2`)."),
        ("12", "Which limitations require additional information?", "Indistinguishable public twins (`E4`: `0.50` floor), unseen off-lane revocations (`global_stale`: `1109-1142` in `F2`), and XI's conflict cliff (`E2`: reorg & `16 KiB` change nothing `0.0509 == 0.0509`)."),
        ("13", "Can a mechanism distinguish the two?", "Partially via public-only telemetry (`E1`: `0.9781` across `8` categories, `0.0219` unknown deferral), without exposing evaluator latent labels."),
        ("14", "When should organization remain unchanged?", "Whenever one feasible static mode (like `M2_grouped_cow` at `2 KiB` peak) already absorbs regime variation cleanly, under stationary workloads, rapid oscillations (`dwell < C/g`), deceptive alarms, or tight overlap caps (`F4`: `592+768 > 1024 B`)."),
        ("15", "When does adaptation produce measurable net benefit?", "`Stage E3`: when sparse->dense shift breaks fixed `M0` AND inquiry resolves ambiguity (`E11` `+0.0392` over `E00`, `+0.0117` synergy); otherwise NOT when `M2` is feasible (`Stage D` & `F2`)."),
        ("16", "Does the benefit survive the strongest simple comparator?", "**NO on Principal Stage F (`Gate 6D = False`):** `fixed_plus_inquiry` (`M2_grouped_cow` + EDF + probe = `0.07375`) beats `CCOR_candidate` (`0.07759`) by `+5.20%` (`0` migrations!)."),
        ("17", "Which failures remain unavoidable under the declared information contract?", "Unseen external off-lane revocations (`unseen_global_stale ~ 1109-1142` across `120` `T=500` episodes in `F2`) and Bayes error floor without paid external probes."),
        ("18", "Which prior FIREFLY findings remain independently supported?", "All Camp I–IV bounds (`Stage 0D`): VII `W07` thrash (`220.73` vs `84.87`) & `256/256` conservative conversion, X unified/typed parity, XI `compact_unified==FSP` parity, XI conflict-cliff non-organizational cause, and Fly cumulative vs local distinction."),
        ("19", "Which hypotheses failed or remain inconclusive?", "**Failed (`XII-R7` Gate `6D`)** and **bounded negative (`XII-R4`)**: dynamic `CCOR` switching did NOT clear net gain over `DEV`-selected `M2_grouped_cow + inquiry` under realistic migration/telemetry costs. Probe-precision threshold vs `3.0`-wrong risk remains open."),
        ("20", "What foundations are ready for future plasticity research?", "Frozen fixed-primitive contracts, dual-verified lossless/lossy migration invariants, `V_inf` viability guards, `2x2` org-vs-info factorial, and `5`-family cluster CIs — enabling future Camp V studies to isolate weight/transform changes cleanly without confounding organizational noise."),
    ]
    er = [
        "# CAMP-IV-EXIT-REVIEW · FIREFLY I–XII Closeout Proposal",
        "",
        "**Status:** Exploratory Closeout Review Prepared for Scientist 1 | **Qualification:** `HOLD` | **Auto-Promotion:** `FORBIDDEN`",
        "",
        "## Evidence Stratification",
        "- **Proved Conditional Math References:** `A1..A6` exact automata, `A3` `16/16` containment, `B1..B2` switched Lyapunov `tau*=5.0284`, `C3` KKT `lambda*=0.714286`, `D3` `Var(N)=p(1-p)sum k_j^2`, `E4` binary Bayes floor `0.50`.",
        "- **Independently Reproducible Empirical Evidence (`120` paired eps/cell across `5` fresh families):** `Stage C/D/E/F` benchmarks, `F8` ablations, sensitivity sweeps (`0.5x`/`2.0x`), and Stage `0` reconciliations.",
        "- **Failed Engineering Gates (Preserved):** `SBP-08 X-C6` (`+0.0236 < +0.05`) and **`SBP-10 Gate 6D` (`-5.20%` behind `fixed_plus_inquiry`)**.",
        "- **Unresolved / Deferred Beyond Camp IV:** Net-profitable inquiry precision vs asymmetric `3.0` error, adaptive vs fixed crossover under sub-`1 KiB` ultra-tight caps, and online transformation plasticity (Camp V).",
        "",
        "## 20 Camp IV Exit Questions & Verified Answers",
        "",
    ]
    for qid, qtxt, ans in q20:
        er.append(f"**Q{qid}. {qtxt}**  ")
        er.append(f"A{qid}. {ans}")
        er.append("")
    (EXP_ROOT / "CAMP-IV-EXIT-REVIEW.md").write_text("\n".join(er), encoding="utf-8")

    # 9. RESULTS.json
    res_json = {
        "campaign": "sbp-10-adaptive-collective-v01",
        "program": "FIREFLY",
        "camp": "Camp IV (Culmination)",
        "qualification": "HOLD",
        "disposition": "INDEPENDENT_EXPLORATORY_RESEARCH",
        "ts_utc": utc_now(),
        "stage0_pass": s0["stage0_pass"],
        "stagea_pass": sa["all_pass"],
        "stageb_rho_BA": sb["B1_B2"]["rho_BA_num"],
        "stageb_tau_star": sb["B1_B2"]["sufficient_dwell_tau_star"],
        "stagec_kkt_residual": sc["C3_KKT"]["max_KKT_residual"],
        "staged_best_dev_fixed": sd["best_dev_fixed"],
        "staged_slow_ccor_regret": sd["ecology_summary"]["slow_crossover"]["CCOR_regulator"]["regret_vs_best_fixed"],
        "stagee_diag_acc": se["E1_diagnosis"]["overall_acc"],
        "stagee_2x2_joint_gain": se["E3_E6_factorial"]["contrasts_loss_reduction"]["joint_effect_E00_minus_E11"]["mean"],
        "stagef_dev_best_fixed": sf["dev_best_fixed"],
        "stagef_ccor_f2_loss": sf["gc_summary"]["F2_slow_crossover"]["CCOR_candidate"]["mean_step_loss"],
        "stagef_fixed_inq_f2_loss": sf["gc_summary"]["F2_slow_crossover"]["fixed_plus_inquiry"]["mean_step_loss"],
        "stagef_gate_6d_pass": sf["gates"]["gate_6d_pass"],
        "stagef_gate_6f_stationary_pass": sf["gates"]["gate_6f_stationary_pass"],
        "counterexamples_count": len(ce26),
        "camp_iv_exit_questions": len(q20),
    }
    write_json_checked(EXP_ROOT / "RESULTS.json", res_json)

    # Record final ledgers BEFORE hashing into REPRODUCTION-RECEIPTS.json
    elapsed = time.perf_counter() - t0
    pycache_count = sum(1 for _ in EXP_ROOT.rglob("__pycache__"))
    sbp09_sha = file_sha256(SBP09_ROOT / "RESULTS.json") if (SBP09_ROOT / "RESULTS.json").exists() else None
    sbp08_sha = file_sha256(SBP08_ROOT / "RESULTS.json") if (SBP08_ROOT / "RESULTS.json").exists() else None
    append_resource_ledger("Deliverables", elapsed, {"pycache_count": pycache_count})
    append_dev_iteration("Deliverables", "Built all 39 SBP-10 deliverables, 26 counterexamples, 20 Camp IV Exit answers & hash inventory", f"COMPLETE in {elapsed:.3f}s")

    inv: Dict[str, Any] = {}
    for p in sorted(EXP_ROOT.rglob("*")):
        if p.is_file() and p.name != "REPRODUCTION-RECEIPTS.json":
            rel = str(p.relative_to(EXP_ROOT)).replace("\\", "/")
            inv[rel] = {"bytes": p.stat().st_size, "sha256": file_sha256(p)}

    receipts = {
        "campaign": "sbp-10-adaptive-collective-v01",
        "generated_utc": utc_now(),
        "python_version": platform.python_version(),
        "platform": platform.platform(),
        "env": env_info,
        "pycache_count": pycache_count,
        "parent_sbp09_results_sha256": sbp09_sha,
        "parent_sbp08_results_sha256": sbp08_sha,
        "file_count_excluding_self": len(inv),
        "files": inv,
    }
    write_json_checked(EXP_ROOT / "REPRODUCTION-RECEIPTS.json", receipts)
    print(json.dumps({"total_files": len(inv) + 1, "pycache_count": pycache_count, "sbp09_sha": sbp09_sha, "elapsed_s": round(elapsed, 4)}, indent=2))


if __name__ == "__main__":
    main()
