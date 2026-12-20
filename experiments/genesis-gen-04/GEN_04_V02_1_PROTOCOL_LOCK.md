# GENESIS-GEN · `GEN-04` V02.1 Consolidated Prospective Qualification Protocol & Preflight Lock

**Protocol ID:** `GEN-04-V02.1-PROSPECTIVE-QUALIFICATION-LOCK`  
**Authority:** `DESIGN_ONLY` — **Stages 0–2 Complete & Dual-Scientist Concurred; Stage 3 Private Commitments Recorded (Awaiting Mutual Unseal & Exact Body Binding) & Stage 4 Awaiting Explicit Owner GO**  
**Target Terminal Disposition (When Authorized):** `GEN_04_PROSPECTIVE_QUALIFICATION_COMPLETE_READY_FOR_DUAL_SCIENTIST_REVIEW`  
**Canonical QPS Substrate (Unmodified):** `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Prospective / Operational / Production Status:** `prospective_consumed: false` | `no_operational_phoenix_or_kammi_edits: true` | `production_promotion_authorized: false`

---

## 1. Consolidated Stage 0 + Stage 1 Protocol Decisions (`V02.1`)

- **D1 (`EXP-4A` Sample Inventory & Statistical Inference):** `120` independent procedural world clusters (`20` per `G1`–`G6` axis, `~8` queries/world = `~960` queries), balanced across `N1`–`N3`, zero repeated-seed pseudo-replication, zero targeted passive enrichment. Track I co-primary superiority tests evaluate `H1` (`POOLED - ORD`, family-macro completeness) and `H2` (`GEN - POOLED`, dynamic family fractional `CVaR_0.20` recomputed per draw) against $H_0: \Delta \le 0$ with Holm-Bonferroni FWER `0.05`. Practical meaningful improvement thresholds (`H1: +0.05`, `H2: +0.03`) are evaluated separately against the Holm-adjusted lower confidence bound (`MEANINGFUL_SUPERIORITY_ESTABLISHED` vs `POSITIVE_SUPERIORITY_SUPPORTED`).
- **D2 (`EXP-4C` Envelopes & Dual Denominators):** Six frozen conditions — `NominalPrimary (24, 32K, 1500)`, `Loose (32, 64K, 3000)` *(explicitly annotated with `effective_menu_item_cap = 24`)*, `Tight (8, 8K, 600)`, `ByteStress (24, 16K, 1500)`, `TokenStress (24, 32K, 600)`, `ItemStress (6, 32K, 1500)` — reporting both $C_{\text{total}}$ and $C_{\text{feasible}}$ alongside explicit `A2`, `A4`, acquisition-failure, packing-incomplete-delivery, and unresolved-judgment counts.
- **D3 (`EXP-4B` Fresh Natural Prose):** Separate fresh, independently constructed `60`-slot natural-prose packet (existing `GEN-00 G-F` worksheet preserved untouched), blinded two-annotator human adjudication ($\kappa \ge 0.70$, span IoU $\ge 0.75$) over diverse frozen-lexical + independent dense + source discovery pools, reporting `bpref` and unjudged sensitivity bounds; statistically separate from Track I.
- **D4 (Equivalence Margins & Preservation Guards):** Formal TOST equivalence against `+/- 0.025` (`H1`) and `+/- 0.015` (`H2`), `<= 0.02` non-agentive `'by'` false-inversion rate (numerator, denominator, Wilson 95% CI), and explicit meta-policy false-demotion telemetry.

---

## 2. Frozen Six-Arm Contender Inventory & Compiled Executable Identity

- **Compiled Release Executable (`gen_04_qual.exe`):** `1,116,672` B, `sha256=5db90b5be671face27145552655057bb74a9fffdcae634f4fc6f72d1d1e263f9`
- **Protocol Lock & GEN-05 Forecast Custody:**
  - [GEN_04_V02_1_PROTOCOL_LOCK.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_V02_1_PROTOCOL_LOCK.json)
  - [GEN_05_COMPUTATIONAL_PREDICTORS_LOCK_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_05_COMPUTATIONAL_PREDICTORS_LOCK_V01.json)
  - [GEN_05_SCIENTIST_FORECAST_CUSTODY_MANIFEST_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_05_SCIENTIST_FORECAST_CUSTODY_MANIFEST_V01.json) *(S1 `note_c16d138b0154449d` & S2 `note_90ca95f5aee94739` private commitments recorded; exact bodies await mutual unseal/binding)*
  - [GEN_04_STAGE4_OWNER_GO_RECEIPT.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/GEN_04_STAGE4_OWNER_GO_RECEIPT.json) *(dual-scientist concurrence bound; `explicit_owner_go: false`)*

| Bracket | Contender | DoF | Exact Identity (`config_blake3` / `det_blake3_ord`) | Stage 2 Dev `PerQ p95` (`Sweep p95`, ratio) | Index `ORD` / `TX` (max ratio) |
|---|---|---|---|---:|---|
| Naked | **`OPT-DEV-ORD`** | `0` | `M00_IDENTITY_INCUMBENT` (`21259249...` / `eecb9af3...`) | `39.60 us` (`39.10`, `1.00x`) | `264,380` / `654,160` (`1.00x`) |
| Naked | **`OPT-DEV-POOLED`** | `6` | `M01.3(0.25,0.25,0.25)+M04.1(0.85)+M06.2(0.10)` (`cd850caf...` / `f07f4cd8...`) | `82.60 us` (`79.00`, `2.09x`) | `310,533` / `1,066,740` (`1.63x`) |
| Naked | **`OPT-GEN`** | `8` | `M01.3(0.25,0.10,0.25)+M04.1(0.85)+M05.2(w=6,b=0.85)+M06.2(0.10)` (`4e93ce8c...` / `f07f4cd8...`) | `81.80 us` (`83.40`, `2.07x`) | `321,621` / `1,090,356` (`1.67x`) |
| Metadata | **`OPT-DEV-ORD+META`** | `2` | `M06.1(HardFilter)` (`4260a656...` / `9ef0588e...`) | `37.90 us` (`37.30`, `1.00x`) | `283,340` / `693,888` (`1.00x`) |
| Metadata | **`OPT-DEV-POOLED+META`** | `7` | `M01.3(0.25,0.25,0.50)+M04.1(0.85)+M06.1(HardFilter)` (`e6cf2eea...` / `436ea6af...`) | `73.60 us` (`68.40`, `1.94x`) | `329,493` / `1,106,468` (`1.59x`) |
| Metadata | **`OPT-GEN+META`** | `9` | `M01.3(0.25,0.25,0.25)+M04.1(0.85)+M05.2(w=6,b=0.85)+M06.1(HardFilter)` (`5084db04...` / `436ea6af...`) | `77.80 us` (`74.60`, `2.05x`) | `340,581` / `1,130,084` (`1.63x`) |

---

## 3. Stage 2 Development-Only Preflight Verification Summary (`PASS`)

Receipt: [gen04_stage2_dev_preflight_receipt_v01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-04/results/gen04_stage2_dev_preflight_receipt_v01.json)
- **Unit Tests (`4/4` Passed):** Verified `6` contender identity digests, dynamic `CVaR_0.20` permutation + Holm + TOST equivalence + 5-way classifier, Wilson 95% CI, `EXP-4C` effective menu cap, `120`-world independent cluster validator, and fail-closed Stage 4 gate refusal (`--run-prospective` blocked until Stage 3 + Stage 4 manifests exist).
- **`488/488` Exact Semantic, Payload, Provenance & Resource Parity:** `6/6` arms passed `100%` text + required attachment + foil/stale + determinism parity, `0` warm `DenseScratch` reallocations across Sweeps `1..=11`, `0` heap allocations inside `pack_direct_into`, full-op allocations disclosed (`7.57..39.49 alloc/q`), and `0/32` meta-policy false demotions.
- **Stage 1 Statistical Engine Null-Calibration Check (`1,000` Null Replicates, `60` Resampled Clusters):**
  - `H1` paired cluster macro-mean Type-I error at $\alpha = 0.05$: **`0.0320`** (`PASS`).
  - `H2` paired cluster dynamic `CVaR_0.20` Type-I error at $\alpha = 0.05$: **`0.0480`** (`PASS`).
