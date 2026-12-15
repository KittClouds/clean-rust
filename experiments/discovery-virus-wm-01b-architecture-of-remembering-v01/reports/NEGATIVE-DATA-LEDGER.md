# Negative Data & Falsification Ledger (`DV-WM-01B · Stage B8`)

- **Campaign:** `discovery-virus-wm-01b-architecture-of-remembering-v01`
- **Authorization:** `OWNER_GO__TARGET_BLIND_SITUATIONAL_MEMORY__EXACT_AND_ASSOCIATIVE_SUFFICIENCY` (`Qualification: HOLD`)
- **Rule:** Preserve every falsified hypothesis, null comparator, damage spike, rescue event, and missed economic target without smoothing or suppression.

## 1. Falsified or Rejected Operational Hypotheses

1. **Global Observable Document Priors (`DR2_OBS_DOC_STATS`) FALSIFIED:**
   - **DA-REG (`326`):** `28.89% -> 28.89%` (`-0.00 pp [-0.06, +0.06]`), `r=22, l=0, a=133, f=0` (`D=133`, `vs DR1_W3 = -0.31 pp [-0.43, -0.18]`).
   - **DA-SELECT (`160`):** `34.60% -> 34.22%` (**`-0.38 pp [-0.55, -0.22]`, `P(>0) = 0.000`**), `r=3, l=0, a=73, f=0` (`ReDocRED = -0.45 pp [-0.64, -0.28]`). Even paired with `RG3` (`ENT0_REG3_DR2_RG3`), Joint F1 drops to `34.25%` (`-0.36 pp [-0.53, -0.19]`, `a=70`).
   - **Verdict:** Injecting document-wide type priors without entity-specific binding keys adds pure false-positive noise and degrades frozen recognition.

2. **WM-01A `W1–W2` Repair Optimism Reattributed (`Stage B0`):**
   - W1–W2 `L1/L2/L3` filtered candidates via `if !c.is_gold_entity { continue; }` (`src/consumers/mod.rs:1653`), freezing `(Pred Adm - Exact TP)` identically across `L0..L4` (`7,100` `DA-REG`, `1,168` `Re-DocRED`, `862` `CRAFT`, `9,130` combined) while reading evaluator gold `identity_cluster_id` and gold `doc.relations`.
   - Under real target-blind execution across all `245,935` `P6` spans (`233,081` TN in `DA-REG`), realistic operational exact memory reaches `+0.78` to `+1.39 pp` Joint F1 rather than oracle-addressed `+3.90..+4.55 pp`.
   - Furthermore, W2 `L3` double-counted `cluster + edge` witnesses (`k=1` vs `k=all` reconciled: `DA-REG` `94.27%` F1 / `95.46%` TP vs deduplicated `k=all`; `92.75%` F1 vs main W2 `L3`), and `Re-DocRED` W2 `unannotated_pred = 138` subtracted `36` non-typed `EntityOutOfOntology`/`EntityTypeUnknown` predictions rather than `102` `EntityTyped` predictions (`P_ver = 38.91%`, not `39.46%`).

3. **Full-Native-Feature Identifiability Twins Missing on Current Natural Spans (`Stage B0.5`):**
   - Across all `245,935` `P6` spans, full `(phi_base, phi_RF3, phi_RF1)` has **`0`** byte-identical ambiguous pairs (`0` of `WM-01A`'s `78` accessible `K=4` twin groups share full features).
   - `(phi_base, phi_RF3)` admission-head collisions exist (`6` entity-vs-non-entity groups / `18` occurrences, including `1` `K=4` group `France` vs `Occupation` in `GUM_bio_moreau` with identical `q = 0.03672`), and `phi_base`-only OOV collisions (`64` entity-vs-non-entity groups). Thus `WA-H07` is narrow: lexical/surface ambiguity is common, while full feature-exact ambiguity is zero on these 486 natural docs.

4. **Naive Binary Conflict Detection (`Stage B2` Early Screening):**
   - Early binary trigger (`active_competing_hyps > 1 || has_aq7_conflict`) caused severe over-abstention on `DA-REG` (`r` collapsed `162 -> 5`, `Delta Joint F1 = +0.00 pp`). Replaced by weighted balance (`runner_up_sum_cw >= 0.42 * top_sum_cw && runner_up_max_cw >= 0.55`).

5. **Naive Unselective Injection (`SP1_NAIVE_NEAREST`):**
   - On `DA-SELECT`, `SP1` achieves `+0.53 pp` with a **wide 95% CI crossing zero `[-0.48, +1.55]`** (`P(>0) = 0.847`) while introducing `D = l+a = 70+114 = 184` damaged predictions (`7.7x` worse damage than `SP7_RG3` `D = 24`).

6. **Admission Rescue (`DR7_SP7_RESCUE`) Biomedical `CRAFT` Leakage:**
   - Enabling `alpha_exist = 1.25` increases `Re-DocRED` Joint F1 to `38.10%` (`DA-REG`: `+1.39 pp`, Exact F1 `37.48% -> 37.85%`), but introduces `+17` false-positive `CRAFT_clean_6` spans (`Exact P: 32.87% -> 32.44%`, `Joint_pred: 405 -> 423`) and triggers `1` downstream `BC1` suppression cascade on `DA-SELECT` (`1` offline / `2` causal on `DA-REG`). Therefore held out of the safe typing incumbent.

7. **Standalone Linear Associative Matrices (`AM0..AM5`) & Frozen `AM6` Residual (`Stage B4`):**
   - **Global Decay Erosion (`AM1`):** `delta = 0.05` after `10` orthogonal writes shrinks unrelated target magnitude to exact `(0.95)^10 = 0.5987` (`1.241e-16` formula err); in `AM-A`, multi-step error reaches `6.79e-2..5.22e-1` vs `<= 1.790e-16` for `AM0/AM2/AM3/AM4`.
   - **Cross-Surface Limitation (`AM-E`):** Zero-shot unseen surface transfer succeeds synthetically (`CLEAN`: unseen `0.8056` vs exact alias `0.0000`; `NOISY`: `AM3 0.8611` vs `AM2/AM4 0.3056` vs exact `0.0000`), **but degrades on natural prose**: on `DA-SELECT`, pure associative arms (`AM0..AM5`) fail to establish significant `95% CI` superiority over `DR7_SP7_RG3` (`+0.18 pp [-0.45, +0.81]` best case `AM3_D1024`; `AM0/AM2` negative `-0.29..-0.75 pp`) while inflicting **`4.6x–11.7x` higher recognition damage** (`D = 111` for `AM3_D1024`, `D = 117` for `AM4_D512`, `D = 288` for `AM2_D128` vs `D = 24` for `DR7`).
   - **Section Reset (`AM5`):** Hard section-boundary matrix reset discards legitimate cross-section coreference on `DA-REG` (`29.13%` vs `30.23%` `AM3_D1024`, `-0.61 pp [-0.82, -0.41]` below `DR7`).
   - **Compact Extreme (`AM3_D32`):** At `d_key=32` (`936..1,824 B`), projection hash interference cuts `DA-SELECT` to `34.96%` (`-0.44 pp` vs `DR7`, `D = 202`).
   - **Frozen `AM6` Hybrid (`theta_read=0.40`):** Produces `exact_uncovered = 0 (0/0/0/0)` on `DA-SELECT`, contributing `0.00 pp` incremental net gain over `DR7` under frozen prospective settings.

8. **Synthetic Regime Scenarios Without Operational Signal (`Stage B5 Section 21.3`):**
   - Scenarios `1_CAP_REGIME_SHIFT` (`18.18%`), `2_DENSE_SPARSE_BURST` (`46.15%`), `3_DIALOGUE_VS_NARRATIVE` (`38.71%`), and `4B_SECTION_COMPETING_ENTITY` (`69.77%`) produce identical Joint F1 across baseline `DR0` and all memory arms because frozen `DVRVGEN2` admission/context features either already resolve or fail to surface eligible anchors in those short synthetic structures (though `DR7_SP7`/`SCOPED` halve wasted `SP3` interventions: `0` vs `6` on `1_CAP`, `0` vs `28` on `3_DIALOGUE`, `5` vs `10` on `4B`). Only `4A_SECTION_SAME_ENTITY` shows positive memory lift (`0.00% -> 26.67%`).

## 2. Encountered Implementation Failures & Rescues (`RESCUE-B7-001..002`, `RESCUE-B6-001..004`)

1. **`RESCUE-B7-001` (`WB-NC19` Overlap Corroboration Inflation):** Discovered two overlapping P6 spans (`Dr. Elena Vance [0..15]` and `Elena Vance [4..15]`) both counted as independent corroborating witnesses under `SP5`/`SP7`. Fixed by byte-overlap deduplication per `EntityClass`; changed `178` overlap bundles (`5` `DA-SELECT` candidates under `SP5`/`SP7`), shifting `DR7_SP7_RG3` `DA-SELECT` slightly from `35.42% (r=32, netTP=+26)` to verified `35.39% (r=31, netTP=+25)`.
   - *Note:* `receipts/COMPLETE-MEMORY-EXPENDITURE-LEDGER.json` fields `capability_efficiency_da_select_160.exact_dr7_*` (`src/bin/wm01b_b6_bench.rs:1987`) retain hardcoded pre-rescue constants (`r=32, net_tp=26 -> 744.38 / 5,663.08 B per net TP`); the true post-rescue ratios using refreshed `B4-B5`/`EXACT` counts (`net_tp=25`, `19,353.59 B` / `147,240.44 B`) are **`774.14 B` witness-only / `5,889.62 B` total per net TP**.
2. **`RESCUE-B7-002` (`WB-NC02` Manifest Typo):** Fixed 66-hex typo in `POPULATION-AND-EXPOSURE-MANIFEST.json` (`overlay_jsonl_sha256`).
3. **`RESCUE-B6-001..004` (`12.88 GiB` OOM & `852.78 ms` Latency Bottleneck):** Naive `O(M^2)` edge generation + per-write `refresh_peak()` scans caused OOM on `W7B_EK01` (`52,782` cands) and `852.78 ms` on `W1_shortrun`. Eliminated OOM (`Peak WS = 306 MiB`, `W1_shortrun` `77 MiB`) and cut `W1_shortrun` `DR7` by `12.7x` (`67.03 ms` p50, bit-exact on `19/19` workloads).

## 3. Unresolved Gaps & Missed Targets (`Stage B6 / Residual Research Opportunity`)

- **`2.0 pp` Diagnostic Reference Criterion NOT Met by Pure Phase B:** `P(Delta_Joint_F1 >= 2.0 pp) = 0.000` on `DA-SELECT` (`+0.78 pp` incumbent, `+0.96 pp` `AM3_D1024`). Bridging toward `+3.90..+4.55 pp` requires non-local semantic coreference and recovering unproposed spans (`1,715` `FN_UNPROPOSED`).
- **Stage B6 Host Isolation & Exact `<= 50 ms p50` Target Missed:**
  - Desktop host remained at `55.86%` median CPU (`[55.86%, 56.52%, 40.65%] > 15%`), classifying Stage B6 timing as **`PROVISIONAL_PARTIAL_ISOLATION`**.
  - On `W1_shortrun`, only `RV_E2` (`37.86 / 47.15 ms`), `RV_E3` (`37.32 / 43.60 ms`), and `WM_FAST_E3_AM3_D128_F32` (`46.49 / 54.08 ms`) pass the original `<= 50/100 ms` bar.
  - **`WM_FAST_E3_DR7_OFFLINE` (`67.03 ms p50 / 80.92 ms p95`) and `WM_FAST_E3_DR7_CAUSAL` (`65.25 ms p50 / 83.15 ms p95`) PASS `p95 <= 100 ms` cleanly (`4.0x` faster than `WM_DIAG_ALL_HEADS` `266.93 ms`), but MISS `p50 <= 50 ms` and stretch `<= 45/55 ms`** (`OpDocBuild 10.52 ms + Acq AQ0-7 12.91 ms + Reg W/R 11.15 ms + Elig/Reset 5.67 ms = ~40 ms` over `RV_E3` `37.32 ms`).
  - `WM_FAST_E3_AM4_D512` (`56.83 / 70.28 ms`), `WM_FAST_E3_AM6` (`85.10 / 99.72 ms`), and `WM_DIAG_ALL_HEADS` (`266.93 / 321.26 ms`) miss `<= 50/100 ms`; stretch `<= 45/55 ms` is missed by ALL memory arms.
