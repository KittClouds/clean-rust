# KAMMI FRONTIER · FOB-01 Stage B3 Engineering & Retrieval Intelligence Report

**Disposition:** `FOB_01_B3_DEVELOPMENTAL_ATTRIBUTION_COMPLETE_NO_PROMOTION`  
**Parent Record:** `research:kammi-frontier-fob-01-b2-exec-v01`  
**B2 Reference Status:** Preserved immutable (`gen-0002-b2-binary`, live default gateway unchanged with `HYBRID_RUNTIME_DISABLED`)  
**H1 Confirmatory Status:** `ON_HOLD_UNCONSUMED_72_QUERY_PACKET`

---

## 1. B3.1 — Revision Identity Repair (`gen-0003-b3-revfix`)

Replaced campaign-wide basename grouping with canonical source-directory-scoped normalized revision families in `kammi_hybrid_runtime::b3_intelligence` (`parse_revision_identity_b3` and `apply_b3_revision_repair`), supporting dotted versions (`v1.1`, `v1.3`), ISO dates (`YYYY-MM-DD`, `YYYYMMDD`), compact timestamps (`YYYYMMDDTHHMMSSZ`), `rN` revisions, and ordered qualifiers (`draft < early < snapshot < revised/rev/updated < late < final`). Publication date is prioritized ahead of version tuple and qualifier rank, resolving the B1/B2 ordinal inversion on date+version families (`docs/horizon-1-reviewer-handoff`).

| Metric | Value | Requirement Status |
|---|---|---|
| Total authorized documents audited | `402` | Exact match to B2 |
| Directory-scoped multi-doc revision families | `13` | Verified |
| Preserved dotted-version families (`bonsai-05-osg`) | `9` | Preserved (`ordinal: 0 -> 1012 / 1032`) |
| Recovered `docs::day-07-research-state` early/late pair | `true` (`2609261002 superseded`, `2609261004 active`) | Verified |
| Ordered `docs::horizon-1-reviewer-handoff` family | `2611121002 < 2611122002 < 2611123002` (`v3 active`) | Verified |
| Accidental cross-directory merges | `0` (`8` collision clusters separated + `2` doc/ssa clusters) | Verified (`0`) |
| Family membership precision / recall | `1.0000` / `1.0000` | Verified (`1.0000`) |
| Unresolved conflicting families detected | `0` on clean corpus (`1` verified on tie unit test) | Verified |

**Storage Isolation:** Published cleanly to `%LOCALAPPDATA%\KammiHybridRuntime\fob01-b3\generations\gen-0003-b3-revfix` while leaving `fob01-b2` untouched.

---

## 2. Fresh DEV Cohort (`dev_queries_b3_fresh_dev.json`, `N = 20`)

Constructed `20` fresh DEV queries (`B3Q01..B3Q20`, `16` answerable across `explicit_version`, `historical_as_of`, `implicit_current_state`, `multi_hop_obligation`, `sufficiency_and_defeater`, `false_premise_refutation`, plus `4` insufficient/defeated-premise controls) using B2 spans with verified `0` overlap against the `136` previously used DEV spans (`H0`, `H0-SCALE`, `H1-C3`).

---

## 3. B3.2 — Temporal & Revision-Aware Retrieval vs Channel Baselines

| Arm | nDCG@10 | Recall@10 | MRR@10 | Witness Disc@24 | Witness Deliv@1500 | Stale Rate | Defeater Recall | Warm Mean (ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| `qps_l0` | `0.4847` | `0.5938` | `0.5235` | `0.4375` | `0.2500` | `0.1250` | `0.6667` | `0.79` |
| `wild02` | `0.4028` | `0.5469` | `0.3995` | `0.6875` | `0.3125` | `0.1250` | `0.3333` | `34.83` |
| `R0_b2_baseline` | `0.5062` | `0.7188` | `0.4542` | `0.7500` | `0.3750` | `0.1250` | `0.3333` | `71.24` |
| `R1_rev_metadata_only` | `0.5062` | `0.7188` | `0.4542` | `0.7500` | `0.3750` | `0.1250` | `0.3333` | `72.13` |
| **`R2a_rev_aware_acquisition`** | **`0.5468`** | **`0.7604`** | **`0.5042`** | `0.7500` | **`0.5000`** | **`0.0625`** | `0.6667` | `106.87` |
| `R2_rev_aware_fusion` | `0.5339` | `0.7396` | `0.4958` | `0.7500` | `0.3750` | `0.1250` | `0.3333` | `72.25` |
| `R3_witness_pack_on_b2_pool` | `0.5062` | `0.7188` | `0.4542` | `0.7500` | `0.3125` | `0.1250` | `0.3333` | `82.34` |
| `R4_rev_plus_witness_pack` | `0.5339` | `0.7396` | `0.4958` | `0.7500` | `0.3125` | `0.0625` | `0.3333` | `83.76` |
| `R5_bounded_sufficiency_over_r4` | `0.5339` | `0.7396` | `0.4958` | `0.7500` | `0.3125` | `0.0625` | **`1.0000`** | `83.76 + 2212.02 NLI` |

### Per-Stratum Breakdown (Fresh DEV Answerable Strata)

1. **`implicit_current_state` (`n = 4`):**
   - `R0_b2_baseline`: `nDCG@10 = 0.6023`, `Disc = 1.000`, `Deliv@1500 = 0.500`, `StaleHits = 2`
   - `R2_rev_aware_fusion`: `nDCG@10 = 0.7131`, `Disc = 1.000`, `Deliv@1500 = 0.500`, `StaleHits = 1`
   - **`R2a_rev_aware_acquisition`**: **`nDCG@10 = 0.7539` (+0.1516), `Disc = 1.000`, `Deliv@1500 = 1.000` (4/4), `StaleHits = 0`**
2. **`explicit_version` (`n = 3`) & `historical_as_of` (`n = 3`):**
   - `explicit_version`: `nDCG@10 = 0.5146`, `Disc = 0.667`, `Deliv = 0.667` across `R0..R5`; `qps_l0` clean preservation `0.667` vs `0.333` on `R0/R2/R2a` (`1` wrong-version admission).
   - `historical_as_of`: `nDCG@10 = 0.6621`, `Disc = 0.667`, `Deliv = 0.667`, `StaleHits = 0` on `R0/R1/R2/R2a` (dropped to `0.333` under `R3/R4` witness packer).
3. **`multi_hop_obligation` (`n = 4`):**
   - **Critical bottleneck:** `Disc@24 = 0.750` across `R0..R5`, yet **`Deliv@1500 = 0.000`** (`0/4` complete witness sets fit inside 1,500 tokens!). On legacy `H0-SCALE` (`N=24` diagnostic), `R4` admitted slightly more spans (`8.54` vs `8.08` mean spans in 1,500 tokens), yet AST span length limits full multi-hop packing.
4. **`sufficiency_and_defeater` (`n = 1`):**
   - `R0`, `R2`, `R2a` missed packing the defeater inside 1,500 tokens (`Deliv = 0.000`), whereas `R3` & `R4` packed both (`Deliv = 1.000`).

---

## 4. B3.3 & B3.4 — Honest Attribution & Bounded Sufficiency Findings

- **B3.3 (`pack_evidence_witness_aware`):** Mixed / negative overall delivery delta when applied indiscriminately (`R3`: `0.375 -> 0.3125`; `R4`: `0.375 -> 0.3125`), despite cutting stale admissions in half on `R4` (`0.125 -> 0.0625`) and recovering the `sufficiency_and_defeater` pair (`0.0 -> 1.0`). Aggressive document-diversity weighting (`+0.45`) occasionally displaced second witness spans from the same authoritative document inside 1,500 tokens. Preserved honestly rather than tuning on test answers.
- **B3.4 (`R5_bounded_sufficiency_over_r4`) vs `H1-C3` Negative Reference:**
  - Failed `H1-C3` max-entailment rule remains unpromoted (`cohort_b_oos_accuracy = 0.750`, `false_sufficiency_rate = 0.4444`).
  - `R5` (obligation clause coverage + entity symbol anchor + bidirectional NLI contradiction/defeater gate) eliminated false sufficiency completely (**`false_sufficiency_rate = 0.0000`**, `0/4`, catching `B3Q19` trap at `max_contradiction = 0.9807` and `B3Q20` defeated premise at `0.8272`), lifting `defeater_recall` to **`1.000`**. However, conservative clause gating paired with incomplete `1,500`-token packing caused **`false_abstention_rate = 0.375`** (`sufficiency_accuracy = 0.700`), confirming witness delivery remains upstream-gated before H1 confirmation can resume.

---

## 5. Primary Run Artifacts

- [`FOB_01_B3_ATTRIBUTION_RECEIPT.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_B3_ATTRIBUTION_RECEIPT.json) (`124,337` bytes, SHA-256 `108f7b8eaeef9c8e9a25e9aa028d899531d635db278db2228db72005cfd094e5`)
- [`FOB_01_B3_PER_QUERY_COMPARISONS.json`](file:///C:/code%20land/clean-rust/docs/fob-01/FOB_01_B3_PER_QUERY_COMPARISONS.json) (`93,306` bytes, SHA-256 `ec9512ff94c8450ff6b1befeba931787d51420989cf420b5e5c8c75de599355e`)
