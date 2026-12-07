# Negative Data & Honest Failure Ledger (`DV-WM-01C` · Phase III)

All negative, null, noisy, partial, and reclassified findings from `DV-WM-01C` are preserved verbatim without post-hoc selection.

## 1. Reclassified Phase B Causal Contract (`C0-B`)
- **Finding:** Phase B `ExecutionMode::CausalPrefixOnly` is **`PREFIX_FILTERED_OFFLINE`**, NOT true strict causal execution.
- **Evidence ([STRICT-CAUSAL-PREFIX-RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01c-integrity-and-economics-of-experience-v01/receipts/STRICT-CAUSAL-PREFIX-RECEIPT.json)):** Appending suffixes in `7/7` controlled perturbations and `20/20` natural-document midpoint truncations leaked future information into prefix decisions (`1` natural prefix disposition flip in `GUM_bio_bernoulli`, `15` natural score diffs, `3` prefix edge diffs) via doc-global `observe_document_regime` and doc-global `acquire_operational_relationships` (`cap-48`, `cap-576`, `AQ5 > 24`, `AQ6 te+2`).
- **Frozen `DVRVGEN2` Sensing Horizon:** Even with memory-layer leaks repaired to `0/7`, frozen `DVRVGEN2` retains `+2`-sentence `C4_SECTION` lookahead, `+1`-token `RF3` right-boundary lookahead, and doc-global `P5` `seeds_for_repair < 48` competition (`16` end-to-end score diffs on boundary sentences, `0` diffs on `sid <= k_P - 3`).

## 2. Omitted Deterministic Residual Family: `C4_F1_EXPLICIT_APPOSITIVE_INTRO` (`Stage C4`)
- **Outcome:** **OMITTED (negative/neutral)** on `DA-REG (326)`.
- **Evidence ([RESIDUAL-RELATIONSHIP-ACQUISITION-ATLAS.md](file:///C:/code%20land/clean-rust/experiments/discovery-virus-wm-01c-integrity-and-economics-of-experience-v01/reports/RESIDUAL-RELATIONSHIP-ACQUISITION-ATLAS.md)):** Generated `1,478` extra edges (`41` touching `DD4`-unbridged errors), shifting `DA-REG` Joint F1 by only `+0.003 pp` (`29.758% -> 29.761%`, `95% CI [-0.023, +0.031]`) while increasing damage `D` by **`+11`** (`59 -> 70`) and lowering net utility `(r-l)-(a-f)` from **`+217` to `+210`**. Combining `C4_F1 + C4_F2` also degraded net utility (`+216 < +220`). Meanwhile, `819 / 1,675` (`48.9%`) frozen errors had zero deterministic bridge from `DD4`, `F1`, or `F2`.

## 3. Limited Utility & Risk of Changed-Policy Stopping (`AT3`, `AT5`, `AT7`, `Stage C3/C6`)
- **`AT3_AMBIGUITY_ROUTING`:** Regressed `DA-REG` Joint F1 by **`-0.044 pp`** (`95% CI [-0.081, -0.014]`, `R_F1 = +0.044 pp` regret), losing `6` rescues (`133 -> 127`) without reducing `D` (`63 -> 63`) -> **rejected**.
- **`AT5_CONTRADICTION_OVERRIDE_WC_NC38`:** Passed all `5/5` controlled fixtures, but confirmed two operational costs:
  1. Honest harm control `WC_NC38_RISK_05`: two unanimous wrong anchors overwrote a confident correct target (`g = 0.869`) when unprotected by lossless `AT2`.
  2. Natural corpus yield/cost: on `DA-REG (326)`, `5,481` high-confidence probes yielded `+0.044 pp` (`7` overrides); on `DA-SELECT (160)`, `1,279` high-confidence probes yielded only **`1` override and `+0.000 pp` net gain** (`35.39% -> 35.39%`, `+67%` queries vs `AT2`).
- **`AT7_COMPOSITE_CONTROLLER` Mixed Generalization & Controller Overhead:** Screened well on `DA-REG` (`29.85%`, `+0.96 pp`, `78.8%` query savings, though `D` rose `63 -> 67`), yet on single-pass `DA-SELECT` (`EXPOSED_DEVELOPMENTAL_SELECT`) scored slightly *below* exact `AT2` (`35.36%` vs `35.39%`, `R_F1 = +0.032 pp` regret) and worse than zero-copy narrow `DD4` (`35.42%, D=15`). Furthermore, because the prototype `AttentionController` executes over owned `OperationalDocument` (`build_fast_operational_doc`), `C3_AT7_COMPOSITE_OFFLINE` missed the `< 50/100 ms` `W1_shortrun` target (**`53.877 ms p50` / `62.789 ms p95`**, `153,963` allocs) whereas zero-copy `C1_DD3` and `C1_DD4` cleared both original and stretch targets.

## 4. Naive Scope Reset & Corruption Vulnerabilities (`Stage C2`)
- **`GLOBAL_RESET_ON_SECTION` Destroyed Legitimate Recall:** On `DA-REG (326)` Offline, hard section resets eliminated **`75%` of useful rescues** (`133 -> 33`, Joint F1 collapsing `+0.85 pp -> +0.16 pp`, `29.05%`) while firing `0` resets against within-section homonymy (`IE11`).
- **Misleading-Confidence Corruption Uncontained Beyond Threshold:** At `35%` `MISLEADING_CONFIDENCE` corruption on `DA-REG 60`, even `DR7_SP7_RG3_PROVENANCE` suffered `D_prop = 55` and net negative `-0.50 pp` Offline (`-0.17 pp` Causal) because corrupted high-confidence anchors clustered on deferred targets where `SP7` preservation does not apply. On controlled fixtures (`40` docs), `35%` `INCORRECT_VALUES` cut rescue yield `120 -> 63` (`141` abstentions).

## 5. Boundary Caps, Fast-Mode Quirk, and Overflow Limits (`C0`, `C6`, `C7`)
- **Unrestricted `CAP0` vs Bounded `CAP1` Diverge Sharply Above Cap:** Zero diffs across `486` natural docs under `CAP0` (48/576), but **`48` decision diffs** on synthetic near-cap (`>48`, `>576`) fixtures. Additionally, removing ALL 4 caps including `AQ5=24` and `AQ6=128` (`DD3_CAP2`) created `26` natural disposition diffs (`35.43%`, `D=22`).
- **Phase B `fast_mode` vs `execute_document_lifecycle` Discrepancy (Caught in `WC-NC09`):** `acquire_witness_relationships_fast` excluded `!admitted_post_bc1` spans before measuring `>48`, causing `W1_shortrun` `"Len"` (`raw_cnt=61`, `adm_cnt=38`) to cross the cap-48 threshold cleanly in `execute_document_lifecycle` (`0.003422`) vs unpruned in `execute_document_lifecycle_fast` (`0.003491`).
- **`CompactKeyBucket` Inline Overflow on Extreme Stress Workloads:** Under `R=4` inline capacity `[CompactWitnessSlot; 4]`, extreme >8-witness stress docs `W10_nested_overlap_stress` and `W7B_EK01_ENTITY_RUNON_25K` hit overflow capacity, whereas `DD4` and `W1_shortrun` `DD3` kept `0` extra steady-state heap allocations.
- **Associative Damage Unsolved:** `AM3_D128` (`16,672 B` live) and `AM3_D1024` (`131,360 B` live) still incur `4.62x–7.37x` higher damage `D` than exact `DR7` / `DD4`. `AM6` remains parked.

## 6. Benchmark Host Isolation Condition (`Stage C6`)
- Child `seed=101` achieved strict quiet isolation (`12.2% <= 15%`), while user desktop background load persisted during children `202` (`37.5%`) and `303` (`24.4%`), yielding overall `PROVISIONAL_PARTIAL_ISOLATION` (median `24.4%` CPU). No unrelated processes were modified. Economic claims are therefore reported honestly with this explicit provisional caveat.
