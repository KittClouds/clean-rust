# Phoenix QPS RevC — Post-Merge Native Integration & 10% Organic Shadow Receipt (v1.4)

**Date:** 2026-11-23  
**Authorization Basis:** `NEON · Owner Decision · November 23, 2026` (`GATES_A_B_ACCEPTED / DEFAULT_OFF_STAGING_MERGE_GO / CONTROLLED_10_PERCENT_SHADOW_GO / GATE_C_USER_VISIBLE_HOLD`)  
**Prior Receipts Preserved Unchanged:**
- [PRE_CANARY_GATE_RECEIPT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/PRE_CANARY_GATE_RECEIPT.md) (`v1.2`, SHA-256 `d0e8d828ce76aa482ba66933bde703ba1fc84ad8eb1c5aed6cda16c89834f7b0` on disk)
- [PRE_CANARY_GATE_RECEIPT_v1_3.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/PRE_CANARY_GATE_RECEIPT_v1_3.md) (`v1.3`, SHA-256 `36de0c43dfbe68bcaf50100443502cabb71d1b3e0b710ed1bb78ae4ada54889d`)
- [GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/GATE_A_AND_B_COMPLETION_AMENDMENT_REPORT.md) (47-card independent review superseding the earlier automated-proxy diagnostic `27W / 13T / 7L`)

**Frozen Retrieval Candidate (Unchanged):** `It3_RevC_FastLazy_StrictRevC_T4IdfCov085` (`k_lock=8`, `scale=0.50`, `T4`: `l0_len < 10 || top1_idf_cov < 0.85`)  
**Incumbent Engine (Unchanged):** [phoenix-lexical-qps](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-lexical-qps/Cargo.toml) V2.01 (`git diff` empty across merge)  
**Merge Lineage:**
- Staging branch `neon/qps-revc-staging-gate-ab` commit: `39dec1cc67085bb7d4bc435e2402e2a909c6d381`
- `--no-ff` merge commit on `loopus-qwen35-08b-2026-10-02`: `6c0ae9e4926436db2b6044f172631852696df5a8`
- Production default: `QpsRevCStagingConfig::default()` keeps `staging_installed = false` and `initial_mode = QpsRevCStagingMode::DisabledIncumbentL0`

**Current Disposition:** `STAGING_MERGED_DEFAULT_OFF / CONTROLLED_10PCT_SHADOW_VERIFIED / ORGANIC_BLINDED_REVIEW_COMPLETE / GATE_C_USER_VISIBLE_HOLD`

---

## 1. Post-Merge Artifact & Provenance Registry (SHA-256)

| Artifact | Path | SHA-256 Digest |
| :--- | :--- | :--- |
| Controlled 10% Organic Shadow Telemetry | [post_merge_10pct_organic_shadow_report.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/post_merge_10pct_organic_shadow_report.json) | `120c7ea822a2e7199853e889ed33a7cf4d25ad0006b47c2d72170d2e29bba2bb` |
| Arm-Stripped 15-Card Organic Blinded Packet | [post_merge_organic_blinded_packet.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/post_merge_organic_blinded_packet.json) | `2b81fd0a99434d8e2cafd5ab060060aa71bc7e93dba00b43394e0832ce0d6636` |
| Sealed Arm-Unblinding Key (Withheld Until Freeze) | [post_merge_organic_sealed_key.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/post_merge_organic_sealed_key.json) | `304fd293ba2f97e128cd5fe30a3c28694b54cd9e93c4267fae084ef010bd0bbd` |
| **Frozen Pre-Unblinding Organic Judgments** | [post_merge_organic_frozen_judgments.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/post_merge_organic_frozen_judgments.json) | `facea7944aa688c0313191564abfe3c045b8b147d9855d4c32d5efa988187e2a` |
| Unblinded Organic Relevance Report | [post_merge_organic_unblinded_report.json](file:///c:/code%20land/clean-rust/experiments/phoenix-qps-revc-integration/results/post_merge_organic_unblinded_report.json) | `48aaa9da6f76eb0da99e3067572bfaa34ddee82985f59c714a6a412852d11b49` |

---

## 2. Controlled 10% `ShadowOutOfBand` Execution Summary (Post-Merge)

Executed via live [DualFaceIngestionCoordinator](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-coordinator/src/coordinator.rs) configured with `QpsRevCStagingConfig::shadow_10pct_controlled()` (`staging_installed: true`, `ShadowOutOfBand`, `shadow_queue_capacity: 8`, `shadow_sample_denominator: 10`) in `--release` ([revc_staging_tests.rs](file:///c:/code%20land/clean-rust/phoenix-native/crates/phoenix-memory-coordinator/src/revc_staging_tests.rs)):

- **Organic Corpus & Traffic:** `200` ingested coordinator rows (`180` chunked workspace slices from `140` scanned repository files + `20` committed conversation turns) and `1,500` hash-permuted organic queries replayed live (`150` sampled = `10.0%` equitably across categories).
- **Trigger & Rank-Diff Prevalence over Sampled Organic Traffic (`N = 150`):**
  - `T4` trigger rate: **`121 / 150` (`80.67%`)**
  - `@8` invariance (`|L0| >= 8`): **`103 / 103` (`100.0%`)** (`148 / 150` overall; the `2` non-identical `@8` cases occurred only when `|L0| < 8`)
  - `@10` rank-diff prevalence: **`5 / 150` (`3.33%`)** (`145 / 150` identical at top-10)
  - `@20` rank-diff prevalence: **`9 / 150` (`6.00%`)** (`141 / 150` identical at top-20)
  - `@100` rank-diff prevalence: **`15 / 150` (`10.00%`)** (`135 / 150` identical at top-100)
  - By category: `natural_language` (`34` sampled, `19` triggered, `2` @10 / `6` @20 / `12` @100), `exact_identifier` (`28` sampled, `25` triggered, `1` @10 / `1` @20 / `1` @100), `technical_version` (`50` sampled, `47` triggered, `0` diffs), `negative_qualification` (`38` sampled, `30` triggered, `2` @10 / `2` @20 / `2` @100).
- **Authority, Isolation & Provenance Safety:**
  - Live `IncumbentL0` authority mismatches: **`0 / 1,500`** (`LexicalRecallPathId::PositionalV1` on every packet).
  - Organic replay shadow drops / isolated panics: **`0` shed / `0` errors** (`150 / 150` completed).
  - Stress burst verification: `shadow_max_inflight_observed = 8` (`<= 8` concurrency cap), `12` overload queue sheds, `10` injected shadow panics isolated with `0` live L0 impact.
  - Downstream `verify_context_item_provenance` across deduplicated top-8 hits: **`9,695` checks, `0` failures**, plus confirmed fail-closed refusal on `SourceHashMismatch` and `SourceMissing`.
- **Component & Joint E2E Latencies (`us`):**
  - Baseline `DisabledIncumbentL0`: `p50 = 81.90`, `p95 = 154.00`, `p99 = 211.90`, `mean = 85.46`
  - Live `ShadowOutOfBand` (10%): `p50 = 81.90`, `p95 = 150.70`, `p99 = 236.30`, `mean = 83.08`
  - Shadow worker `L0`: `p50 = 34.40`, `p95 = 178.10`, `p99 = 255.00`, `mean = 54.65`
  - Shadow worker `OptInRevC`: `p50 = 89.10`, `p95 = 320.40`, `p99 = 392.20`, `mean = 116.38`
  - Downstream context verification: `p50 = 98.70`, `p95 = 141.00`, `p99 = 206.60`, `mean = 89.30`
  - Measured joint E2E (`live recall + context verification`): `p50 = 187.80`, `p95 = 283.60`, `p99 = 375.50`, `mean = 174.11`

---

## 3. Separately Blinded Organic Relevance Review (`15` Rank-Diff Cards, Frozen Before Unblinding)

All `15` `@100` rank-diff cards (`ORG-CARD-001`..`ORG-CARD-015`) from the 10% organic sample were stripped of arm labels (`post_merge_organic_blinded_packet.json`) and reviewed by an isolated `research` subagent (`0c8d0cb1-eba5-44ce-a7b8-00f0abc0bd65`) forbidden from reading the sealed key or telemetry JSONs. Judgments were SHA-256 frozen (`facea7944aa688c0313191564abfe3c045b8b147d9855d4c32d5efa988187e2a`) prior to unblinding.

| Cutoff | Sampled Fraction Changing | Unchanged (Identical) | Direct Reviewer Preference (`RevC` W / T / L) | Graded DCG (`RevC` W / T / L) | Mean $\Delta$DCG (Diff Cards) | Net Relevant Hits ($\Delta$Rel / $\Delta$HighRel) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **`@10`** | `5 / 150` (`3.33%`) | `145 / 150` (`96.67%`) | `0 W / 3 T / 2 L` | `0 W / 3 T / 2 L` | `-0.118019` | `-2` / `0` |
| **`@20`** | `9 / 150` (`6.00%`) | `141 / 150` (`94.00%`) | `1 W / 5 T / 3 L` | `1 W / 5 T / 3 L` | `+0.022873` | `+1` / `0` |
| **`@100`** | `15 / 150` (`10.00%`) | `135 / 150` (`90.00%`) | `3 W / 9 T / 3 L` | `3 W / 9 T / 3 L` | `+0.000202` | `0` / `0` |

### Scientific Interpretation for Gate C Decision

1. **Zero live operational risk under 10% `ShadowOutOfBand`:** Live latency (`p50 = 81.90 us` vs. `81.90 us` baseline), concurrency isolation (`cap = 8`), panic catching, overload shedding, and fail-closed SHA-256 / BLAKE3 provenance verification all operate cleanly inside Phoenix Native.
2. **No Phoenix top-10 improvement claimed or observed:** Both the prior Gate B 47-card review (`0 W / 8 T / 2 L`, `-0.0337` at `@10`) and this post-merge organic 10% shadow sample (`0 W / 3 T / 2 L`, `-0.118019` at `@10`) show slight `@10` regression on the small fraction of queries whose slots 9–10 change (`3.33%–5.0%`), with flat `@100` preference (`3 W / 9 T / 3 L` in organic sample) and modest deep-recall gains in curated technical Gate B queries (`+0.0724` mean $\Delta$DCG@100). Because slots 1–8 are mathematically locked verbatim (`k_lock=8`), `OptInRevC` cannot improve top-8 hits and only modifies slots 9–100.
3. **Gate C Hold Maintained:** `DisabledIncumbentL0` remains the production default, and `Gate C` (`1%` user-visible canary) stays **ON HOLD** pending Owner review of these post-merge native integration and organic shadow findings.
