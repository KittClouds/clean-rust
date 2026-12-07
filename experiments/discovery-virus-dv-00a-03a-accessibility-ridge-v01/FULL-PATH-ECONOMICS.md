# Full-Path Computational Economics (`Stage G` Resource Frontier)

**Campaign:** `discovery-virus-dv-00a-03a-accessibility-ridge-v01`  
**Receipts:** `RESOURCE-FRONTIER.json`, `STAGE-D-FRONTIER.json`, `GATE-DISPOSITION.json`

## 1. Measurement Discipline & Timing Isolation Classification

- **Protocol:** `3` fresh worker child processes × `5` warmups × `30` measured repetitions = `90` observations per `(workload, arm)` cell (`88` total cells across `W0..W10` × `8` arms), executed in per-process deterministic randomized treatment order on CPU-only single-threaded paths.
- **Timing Path Contract:** Every combined arm includes UTF-8 input (`normalize::canonicalize_tokens`) -> shared tokenization -> lexical recognition (`A0`) -> compiled contextual matching (`A1`) -> active `DV-00A.3a` candidate proposer(s) -> deduplication -> downstream `A3_LOGISTIC` feature extraction & classification (for discriminating arms) -> materialized output reconciliation (`candidates` + `outputs` verified `100%` deterministic across `90/90` runs).
- **Continuous CPU Telemetry (`GetSystemTimes`, `33` windows):**
  - `min_pct`: **`0.00%`**
  - `median_pct`: **`26.83%`** (`26.8273%`)
  - `mean_pct`: **`30.91%`** (`30.9092%`)
  - `max_pct`: **`56.25%`**
- **Honest Isolation Classification:** **`PROVISIONAL_PARTIAL_ISOLATION`**. Because background host CPU activity exceeded quiet-host isolation ceilings, all latency numbers carry this classification and must not be promoted as clean dedicated-hardware SLAs.

## 2. Primary Shortrun Benchmark (`W1_shortrun`: `159,398 B`, `26,179` Tokens, `1,364` Lexical Hits)

Peak Process Working Set observed on `W1_shortrun`: **`24,723,456 B`** (`~23.58 MiB`). `100%` deterministic across all `8` arms (`90/90` runs per arm).

| Arm | Outputs | Candidates | `p50` (ms) | `p95` (ms) | `max` (ms) | Allocs (1-scan) | Allocated Bytes | Shortrun Gate (`<=50` / `<=100` ms) |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| `P0_A1_COMBINED_R05` | `3,909` | `2,622` | `6.9192` | `7.5771` | `8.2930` | `9,669` | `3,089,516` | Reference (`A0+A1`) |
| `P0_A3_LOGISTIC_COMBINED_R05` | `3,909` | `3,787` | `14.7616` | `16.3479` | `18.6391` | `9,672` | `3,229,959` | Reference (`P0+A3`) |
| `P1.0_EXHAUSTIVE_1_6_ONLY` | `125,664` | `125,664` | `6.5785` | `8.3704` | `10.1092` | `9,634` | `2,888,752` | Proposer-only (`no A3`) |
| `P2_BF4_GATED_COMBINED` | `5,238` | `5,116` | `22.8556` | `24.7060` | `27.8753` | `27,480` | `5,063,926` | **PASS** |
| `P1.1_BF5_CHEAP_COMBINED` | `12,175` | `12,053` | `34.7379` | `45.3830` | `110.2853` | `27,460` | `6,378,563` | **PASS** |
| `P6_UNION_B01_COMBINED` | `9,920` | `9,798` | `35.8798` | `39.2306` | `42.9022` | `29,606` | `8,289,376` | **PASS** |
| **`P6_UNION_B02_COMBINED`** | **`14,294`** | **`14,172`** | **`42.6601`** | **`46.0014`** | **`47.4000`** | **`29,631`** | **`9,266,834`** | **PASS (`AR-G6` Operating Point)** |
| `P6_UNION_B03_COMBINED` | `35,342` | `35,220` | `81.4734` | `91.1610` | `93.9753` | `32,867` | `16,520,758` | **EXCEEDS `50 ms` `p50` (`+148%` candidate density vs `B02`)** |

## 3. Shortrun Stage-by-Stage Time Attribution & Prefix Reuse (`AR-H09`)

Measured via `RESOURCE-FRONTIER.json` `shortrun_stage_breakdown` (`26,179` tokens; length `<= 6` upper bound `157,059`; actual valid within-sentence intervals `125,664`):

| Pipeline Component | Measured Time (ms) | Notes |
|---|---:|---|
| `a0_canon_tokenize_ms` (`normalize` + tokenize + `A0`) | `5.9195` | Shared front-end floor |
| `bf5_prefix_sensing_ms` (`prepare_doc` `psi` + `125,664` interval prefix lookup) | `6.7135` | Allocates & computes per-token `psi(i)` and prefix tables (`P(i)`) |
| `naive_rescan_without_prefix_ms` (pure interval arithmetic without `prepare_doc`) | `0.2611` | Scanning only `125,664` valid token slices (`len <= 6`) is cheaper than dense per-token `psi` precomputation when token-slice loops fit L1 cache |
| `downstream_c0_c4_a3_disc_ms` (`B02` admitted `4,434` candidates) | `7.1168` | Dominant downstream cost scales directly with candidate count (`B03` `35,220` candidates drives `81.47 ms`) |

**Prefix Reuse Conclusion (`AR-H09 = PARTIALLY_SUPPORTED`):** Prefix sums (`F(i, j) = P(j + 1) - P(i)`) yield `O(1)` interval scoring complexity once prepared, yet `bf5_prefix_sensing_ms` (`6.7135 ms`, dominated by `prepare_doc` `psi` vector construction) exceeds `naive_rescan_without_prefix_ms` (`0.2611 ms`) on Shortrun `len <= 6`. Thus prefix reuse eliminates quadratic rescanning asymptotically but is NOT a latency win over tight `len <= 6` token-window arithmetic until `prepare_doc` is fused into the single tokenization pass or `L` grows.

## 4. Full Workload Scaling & Stress Matrix (`W0`–`W10`)

Values below list **`p50 / p95` (ms)** `[median_allocs, peak_WS_bytes]` across all `11` workloads and key arms (`P0_A3`, `BF4`, `BF5`, `P6_B01`, `P6_B02`, `P6_B03`):

| Workload | Bytes (`WS`) | `P0_A3` (`p50/p95`) | `BF4` (`p50/p95`) | `BF5` (`p50/p95`) | `P6_B01` (`p50/p95`) | **`P6_B02` (`p50/p95`)** | `P6_B03` (`p50/p95`) |
|---|---:|---:|---:|---:|---:|---:|---:|
| `W0_mechanical_offsets` | `157 B` (`21.86M`) | `0.013 / 0.015` | `0.021 / 0.023` | `0.026 / 0.035` | `0.033 / 0.060` | **`0.040 / 0.050`** | `0.043 / 0.057` |
| `W1_shortrun` | `159,398 B` (`24.72M`) | `14.76 / 16.35` | `22.86 / 24.71` | `34.74 / 45.38` | `35.88 / 39.23` | **`42.66 / 46.00`** | `81.47 / 91.16` |
| `W2_diverse_1x` | `159,398 B` (`21.64M`) | `18.84 / 23.98` | `23.83 / 39.21` | `31.72 / 37.22` | `35.91 / 43.40` | **`39.67 / 45.55`** | `51.56 / 64.20` |
| `W3_diverse_2x` | `318,796 B` (`27.35M`) | `36.27 / 39.87` | `45.91 / 57.99` | `62.00 / 97.86` | `69.25 / 79.84` | **`81.43 / 113.01`** | `105.39 / 120.38` |
| `W4_diverse_4x` | `637,592 B` (`38.62M`) | `81.06 / 112.91` | `99.02 / 150.09` | `127.59 / 137.63` | `151.15 / 235.34` | **`165.58 / 187.41`** | `210.77 / 244.17` |
| `W5_trigger_flood` | `159,398 B` (`21.93M`) | `31.17 / 44.76` | `33.96 / 37.87` | `36.36 / 43.82` | `47.14 / 53.61` | **`47.37 / 53.30`** | `51.42 / 57.42` |
| `W6_repeated_bucket` | `159,398 B` (`25.02M`) | `49.21 / 53.65` | `53.83 / 60.26` | `58.60 / 62.85` | `67.33 / 73.55` | **`69.21 / 73.37`** | `70.99 / 78.31` |
| `W7_long_sent_delimiter` | `159,398 B` (`24.12M`) | `33.50 / 35.01` | `64.52 / 67.75` | `111.26 / 117.00` | `89.77 / 95.72` | **`130.08 / 138.60`** | `200.59 / 211.36` |
| `W8_high_oov_first_contact` | `159,398 B` (`23.70M`) | `9.38 / 10.44` | `19.05 / 20.53` | `35.59 / 39.51` | `45.65 / 50.40` | **`53.36 / 57.95`** | `76.67 / 80.51` |
| `W9_entity_free_background` | `159,398 B` (`24.63M`) | `14.69 / 16.09` | `25.64 / 30.01` | `46.42 / 50.00` | `57.44 / 63.20` | **`66.58 / 71.37`** | `110.95 / 117.99` |
| `W10_nested_overlap_stress` | `159,398 B` (`26.65M`) | `3.20 / 4.10` | `45.06 / 48.56` | `86.58 / 89.72` | `91.32 / 98.99` | **`110.37 / 114.64`** | `159.75 / 169.13` |

## 5. Scaling Laws, Bottlenecks & Implications for Future `A5` Selectivity

1. **Clean Linear Size Scaling (`W2` -> `W3` -> `W4`):** Doubling bytes `159 KB -> 319 KB -> 638 KB` scales `P6_UNION_B02` `p50` nearly linearly (`39.67 ms -> 81.43 ms -> 165.58 ms`, `2.05x` and `2.03x` per `2x`), with memory working set rising smoothly (`21.64 MB -> 27.35 MB -> 38.62 MB`).
2. **Delimiter-Sparse & Dense Stress (`W6..W10`):**
   - `W7_long_sent_delimiter` (`22,842` candidates on `B02`) drives `P6_B02` to `130.08 ms` and `BF5` to `111.26 ms` because few sentence breaks maximize `len <= 6` intervals scored (`121,008` in `P1.0`), whereas `BF4` stays `64.52 ms` (`11,178` candidates).
   - `W9_entity_free_background` (`18,339` BF5 cands / `26,805` P6_B02 cands) and `W10_nested_overlap_stress` (`44,447` P6_B02 cands) exceed `50 ms` (`66.58 ms` and `110.37 ms`) purely because `BF5` + `G1_SHAPE` admit tens of thousands of candidate intervals on dense capitalized/background streams into full `C0..C4 + A3` downstream evaluation.
   - `W5_trigger_flood` hits a ceiling (`47.37 ms` at `B02`, `51.42 ms` at `B03`) cleanly within `~50 ms`.
3. **Engineering Actionable Insight:** `AR-G6` passes at **`P6_UNION_B02`** (`W1_shortrun p50 = 42.66 ms, p95 = 46.00 ms`, `W2_diverse_1x p50 = 39.67 ms, p95 = 45.55 ms`), whereas dense stress workloads (`W6..W10`) and high-budget `P6_B03` (`81.47 ms` Shortrun) directly quantify where future **`A5` selective downstream scheduling** or fused `psi` construction is needed if high-density streams must stay under `50 ms`.
