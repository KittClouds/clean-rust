# GENESIS-GEN · GEN-04 Prospective Handoff Specification (`DESIGN_ONLY`)

**Status:** `DESIGN_ONLY` — **Awaiting Dual-Scientist Concurrence & Explicit Owner Authorization (`gen04_execution_authorized: false`)**  
**Canonical QPS Substrate (Unmodified):** `4daf48d04c9930255f2df05139f97343cc0c0f04`  
**Prospective / Custody / Production Gates:** `prospective_consumed: false` | `tuning_from_prospective_prohibited: true` | `operational_phoenix_and_kammi_unchanged: true` | `production_promotion_authorized: false`  
**Machine-Readable Freeze Manifest:** [GEN_04_PROSPECTIVE_HANDOFF_FREEZE_V01.json](file:///C:/code%20land/clean-rust/experiments/genesis-gen-03/GEN_04_PROSPECTIVE_HANDOFF_FREEZE_V01.json)

---

## 1. Frozen Terminal Identities, Semantic Configurations & Resource Contracts

### A. Primary Comparison Bracket (`NAKED_LEXICAL_POS`)

| Arm Role | Semantic Configuration Identity (`active_dof`) | `config_blake3` | `det_blake3_ord` | `GEN-03` Dev Reference (`DirectDenseScratch` `p95` & `IndexBytes`) |
|---|---|---|---|---|
| **Frozen Ancestor (`ARM_ANCESTOR_OPT_DEV_ORD`)** | `M00_IDENTITY_INCUMBENT` (`0` DoF) | `21259249298dbe6b7cad054569d06243f1ea0e7727c58383e5de8f7da5272e20` | `eecb9af3db1af0d930f6a37d41bb29e242716bb97ad65ab85db3ff8fbcbff15f` | `42.00 us` `PerQ` / `38.10 us` `Sweep` (`ORD=264,380 B`, `TX=654,160 B`, `G-E=1,118,175 B`) |
| **`GEN-03 OPT-DEV-POOLED` (`ARM_GEN03_OPT_DEV_POOLED`)** | `M01.3(l=0.25,a=0.25,b=0.25)+M04.1(q=0.85)+M06.2(f=0.10)` (`6` DoF) | `cd850caf13fe53fb3d43d825e496f9b0c4fe0090d4159d231714c0b375152d45` | `f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24` | `55.80 us` (`EXP-3B`) / `84.60 us` (`EXP-3A` 24-slot); `G-E comp=0.9375, CVaR=0.6566, passive=0.00` |
| **`GEN-03 OPT-GEN` (`ARM_GEN03_OPT_GEN`)** | `M01.3(l=0.25,a=0.10,b=0.25)+M04.1(q=0.85)+M05.2(w=6,b=0.85)+M06.2(f=0.10)` (`8` DoF) | `4e93ce8c128982cb0a29fe3d9b4e1d4a82ff06c13ec8cf3046ca8e5da2411311` | `f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24` | `74.20 us` (`EXP-3B`) / `81.90 us` (`EXP-3A` 24-slot); `ORD=321,621 B`, `TX=1,090,356 B`, `G-E=2,120,694 B`; `G-E comp=0.9375, CVaR=0.7008, passive=1.00` |

### B. Secondary Metadata Bracket (`OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`)
Preserved strictly inside its own information-matched bracket (never compared as an equal-information peer of `NAKED_LEXICAL_POS`):
- **`ARM_META_DEV_POOLED`:** `M01.3(l=0.25,a=0.25,b=0.50)+M04.1(q=0.85)+M06.1(HardFilter)` (`6` DoF, `config_blake3=e6cf2eea0d717d4874c5a31edf45f1bbafe09e845be6cb0e1c72af1aaedd2fdf`, `EXP-3B p95 = 52.40 us`).
- **`ARM_META_GEN`:** `M01.3(l=0.25,a=0.25,b=0.25)+M04.1(q=0.85)+M05.2(w=6,b=0.85)+M06.1(HardFilter)` (`8` DoF, `config_blake3=5084db045e32bdd970d4b97344e94f5992a604179eed7463e555814072afd414`, `EXP-3B p95 = 65.70 us`, `ORD=340,581 B`, `TX=1,130,084 B`, `G-E=2,140,038 B`).

### C. Explicitly Segregated Developmental Mechanism Probe
- **`PROBE_M03_1_PLUS_M01_2`:** `M03.1(tw=1.25,da=0.50)+M01.2(a=0.10,b=0.25)` (`4` DoF, `config_blake3=22746544cf7a95c201dd5fa5710afb93ce7b3e33b383da59d3bb30aa89a5cf84`, `EXP-3C p95 = 44.90 us`). Explicitly retained **solely** as an exploratory mechanistic ablation probe, **never** as an undeclared replacement for any frozen trajectory.

---

## 2. Equivalent Execution & Resource Measurement Boundaries
1. **Execution Path:** All arms (`ARM_ANCESTOR_OPT_DEV_ORD`, pooled, gen, `+META`, and probe) MUST run through the identical `DirectDenseScratch` (`DenseIndex` + resident `DenseScratch` + zero-alloc `pack_direct_into`) execution path.
2. **Warmup & Steady-State Invariant:** Perform a full-split `Sweep 0` warmup before capturing allocation snapshots or latency timings; verify `0` warm `DenseScratch` capacity reallocations across all `S = 11` measured cyclic-interleaved sweeps (`PerQ` + `Sweep-Level`).
3. **Complete-Operation Accounting & Ceilings:** Report full-operation `GlobalAlloc` counts/bytes alongside `pack_direct_into` zero-alloc checks, enforce unchanged `p95 <= 88.8 us` latency ceiling and `<= 2.0x` cumulative index-memory ceiling against frozen canonical QPS on `G-F`, and preserve strict separation of `SHA-256` vs. `BLAKE3-256` digest namespaces.

---

## 3. Pre-Registered Independent Prospective Evaluation & Statistical Comparison (`G-F`)
1. **Single-Shot Prospective Custody:** `PROSPECTIVE_QUAL_FROZEN` / Tier-2 `G-F` remains completely untouched and inaccessible until this protocol receives dual-scientist concurrence and explicit Owner GO. Zero parameter tuning, feature additions, or threshold adjustments may be performed from any prospective outcome.
2. **Co-Primary Hypotheses:**
   - **H1 (`GEN-03 OPT-DEV-POOLED` vs. `ARM_ANCESTOR_OPT_DEV_ORD`):** Evaluates generalization of the 3-op composition over canonical V2.01 on unseen `G-F` families across `macro_utility_E`, `fractional CVaR_0.20`, `complete_delivery_rate`, and `nDCG@10`.
   - **H2 (`GEN-03 OPT-GEN` vs. `GEN-03 OPT-DEV-POOLED`):** Tests whether execution-conditioned admission of `M05.2(w=6, b=0.85)` yields genuine prospective terminal superiority (particularly passive-voice sensitivity on unseen passive phrasings `was/were/been` without active/locative false positives) and improved `CVaR_0.20` while clearing all PF1/resource floors.
3. **Statistical Inference Plan:**
   - **Query-paired tests:** Two-sided exact McNemar test on paired binary completeness/foil outcomes; paired Wilcoxon signed-rank test on continuous `nDCG@10`.
   - **Family-clustered inference:** Exact/Monte-Carlo `10,000`-permutation paired sign-flip test over independent `G-F` families for `macro_utility_E` and family completeness; stratified paired family bootstrap (`95%` BCa intervals) for `fractional CVaR_0.20`.
   - **Multiplicity control:** Holm-Bonferroni step-down control at family-wise two-sided $\alpha = 0.05$ across co-primary endpoints; probe/subgroup contrasts reported strictly as exploratory secondary diagnostics.
4. **Hard Constraints Preserved:** No canonical QPS V2.01 edits; no operational Phoenix or Kammi Library modifications; no production promotion.
