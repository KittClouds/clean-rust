# NEON-S02-D3a-v2 & Conditional `D3b` Closeout Report — Coordinated Relational Readout & Frozen Zero-Shot Neon Transfer

- **Stages:** `NEON-S02-D3a-v2` (2x2 Coordination Ablation + Separate Modality-Data Ablation + Length-Shift Audit) + Unlocked `NEON-S02-D3b-v2` (One Frozen Zero-Shot `body_only` Neon Transfer Pass)
- **Date:** `2026-11-24`
- **Immutable Parent Binding:** [NEON-S02-D3-CLOSEOUT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D3-CLOSEOUT-MANIFEST.json) (`SHA-256: 26f4cfe79c492103d0458352180431371cdfe25e408f35ccbc6d0fbda6fdbed4`)
- **Pre-Training Commitment Manifest:** [NEON-S02-D3a-V2-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D3a-V2-COMMITMENT-MANIFEST.json) (`SHA-256: 6ad965027523d3f77c40c260547305de01877ea86b49913a54adf0a67315c9c7`)
- **Frozen `D3a-v2` Readout Manifest:** [NEON-S02-D3a-V2-FROZEN-READOUT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/NEON-S02-D3a-V2-FROZEN-READOUT-MANIFEST.json)
- **Disposition:**
  `NEON_S02_D3A_V2_COMPLETE_G1_G4_PASSED_ON_W11_W12 / LOGICAL_CONSISTENCY_ISOLATED_AS_PRIMARY_COORDINATION_REPAIR / D3B_FROZEN_NEON_TRANSFER_EXECUTED_ONCE_BODY_ONLY / REAL_ZERO_SHOT_TRANSFER_OVER_RANDOM_CONFIRMED_PLUS_6_81PP / DEVELOPMENT_TARGET_83_1613_NOT_MET / INFERENCE_ECONOMICS_NOT_JUSTIFIED / FROZEN_CPU_STACK_RETAINED / BACKBONE_TRAINING_HOLD / S02_C_HOLD / FRESH_QUALIFICATION_HOLD / PHOENIX_INDEPENDENT`

---

## 1. Executive Summary Across the Six Frozen Fabrique Capability Stages

1. **Representation & Accessibility (`D3a-v2`, Fresh Unseen `W11–W12 / T_test_v2`):** **CONFIRMED.** Frozen `LFM3-1.7B-Base` (`0.5*(L14_full_attention + L15_conv)`, zero backbone weights updated) passed all four sealed gates (`G1–G4`) across all `8` `LFM3-Frozen` cells (`375/396 = 94.70%` compatibility accuracy, `+48.24 pp` over matched `LFM3-Random = 46.46%`), whereas **neither** `CPU-Combined` (best `18/36 = 50.0%` CF) **nor** `LFM3-Random` passed `G2`.
2. **Coordination & Consistency (`2x2` Factorial Isolation):** **CONFIRMED — MECHANISM ISOLATED.**
   - Adding **explicit operation-aware logical consistency (`V2-A -> V2-B`)** eliminated all cross-head logical inconsistencies (`24 -> 0` on `LFM3-Frozen`, `12 -> 0` on `CPU-Combined`), lifted `LFM3-Frozen` compatibility from `89.65%` to **`94.70%`** (`+22 gained / -2 lost`), and lifted `CPU-Combined` from `85.10%` to `88.13%` (`+12 / -0`, `CF 12/36 -> 18/36`).
   - Adding **learned two-stage axis conditioning alone (`V2-A -> V2-C`)** did **not** eliminate cross-head inconsistencies (`26` on `Data-Base`, `18` on `Data-ModBal`), slightly lowering `Data-Base` accuracy (`89.65% -> 88.13%`, `+4/-10`) while helping `Data-ModBal` (`88.13% -> 90.40%`, `+9/-0`).
   - Combining **both (`V2-D`)** achieved the highest counterfactual consistency of any arm on fresh `W11–W12`: **`35/36 (97.22%)`** (`F01 = 100.0%`, `F02 = 95.8%`, `F10 = 100.0%`, `0` inconsistencies, `+21/-1`).
3. **Length-Shift Audit (`384 -> 1024` Non-Neon Suite, `120` Long Items):** Registered `MAX_SEQ_LEN = 1024` eliminated all truncation (`120/120` truncated at `384` → `0/120` at `1024`), **while exposing a severe uniform mean-pooling dilution hazard** (`41.7% -> 45.0%` accuracy when `~480` tokens of boilerplate preamble surround a `~25`-token decisive clause).
4. **Frozen Zero-Shot Neon Transfer (`D3b`, `body_only` Primary, `MAX_SEQ_LEN = 1024`, `0/543` Truncations):**
   - Strictly honoring the precommitted `dev_select` (`W7–W8`) selection rule, **`Data-Base__LFM3-Frozen__V2-B`** unlocked `D3b` and was evaluated in **one frozen `body_only` pass** alongside its matched controls (`Data-Base__LFM3-Random__V2-B` and `Data-Base__CPU-Combined__V2-B`).
   - **Genuine zero-shot transfer occurred:** Over `B3 (78.36%)`, `Data-Base__LFM3-Frozen__V2-B` reached **`80.24%`** (`+1.88 pp [-0.95, +5.40]` vs `B3`; **`+6.81 pp [+2.73, +11.62]`** statistically significant over matched `LFM3-Random = 73.43%`; **`+2.20 pp [-0.81, +5.97]`** over `CPU-Combined = 78.04%`), **improved authentic-80** (`36.70% / 52.89%` vs `B3 = 34.82% / 51.58%`, whereas `CPU-Combined` crashed authentic-80 to `30.85% / 48.76%`), abstained on **`5/8` (`62.5%`)** unseen Neon open-direction opposing assertions (vs `1/8` random, `3/8` CPU), showed zero title-leakage inflation (`title_plus_body = 79.69%`, `-0.55 pp`), and preserved `4/4` operation-relevant contradictions and `0` identity violations. (On precommitted secondary sensitivity `beta = 0.25`, it reached **`81.01%`**, **`+2.65 pp [+0.44, +5.84]`** statistically significant over `B3`, with `auth80 = 37.65% / 54.28%`!)
   - **Developmental Target & Economics NOT MET (`Utility` Gate Failed):** `80.24%` missed the retained **`83.1613%`** target by **`-2.92 pp`** (`78.43%` over `B5`, `-4.73 pp`, with `-1.09 pp` `B5` authentic-80 subset regression), left `27/83` resolvable `P_q` inversions (`Q17` `1/1` unfixed), exhibited OOD overconfidence (`1.66%` candidate abstention), and cost **`372.25 ms` median GPU latency (`621.8 ms` p95, `3,377.8 MiB` VRAM, `197.5 ms / pp`, `1,793 MiB / pp`)** — **~`725×` slower than `B3` (`0.514 ms` CPU)** for `+0.37 pp` over `D2_DetRel_PureCues` (`79.87%` at `1.96 ms` CPU).

---

## 2. Parent Binding, `LFM3` Config Audit, & Fresh `W11–W12` Leakage Verification

- **Parent Integrity** ([s02d3a_v2_parent_and_lfm3_config_receipt.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_v2_parent_and_lfm3_config_receipt.json)): Bound to `NEON-S02-D3-CLOSEOUT-MANIFEST.json` (`SHA-256: 26f4cfe79c492103...`), all `S00`–`S02-D3` manifests intact (`0` mismatches), `PHOENIX_DIFF_COUNT = 0`, `42/42` Rust unit tests passing (`--offline`), `LFM3-1.7B-Base` weights byte-identical (`61a3f541d65b03a2...`).
- **Verified `LFM3-1.7B-Base` Layer Config:** `hidden_size = 2048`, `num_hidden_layers = 24`, `max_position_embeddings = 262,144`, extraction pair **`layer_14 = full_attention` (`hidden_states[15]`)** and **`layer_15 = conv` (`hidden_states[16]`)**.
- **Leakage Audit** ([s02d3a_v2_leakage_audit.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_v2_leakage_audit.json)): `W11_WaterTreatment` + `W12_SubseaTelecom` / `T_test_v2` (`396` items), separate `W1–W6` modality add-on (`144` items), and `384 -> 1024` length-shift suite (`120` items) all passed with `0` exact/5-gram hits vs Neon or `W1–W10`, `0` Neon terms, max Jaccard `(0.2083, 0.1515)`.

---

## 3. `D3a-v2` 2x2 Coordination Ablation & Separate Modality-Data Ablation

Artifact: [s02d3a_v2_ablation_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3a_v2_ablation_results.json)

### 3.1 Historical `v1` Controls on Fresh Unseen `W11–W12 / T_test_v2`

| Historical Control (`v1` Ckpt) | `6-Head F1` | `z_compat` (`396`) | `G2` CF (`36`) | Cross-Head Incons | `F10` F1 |
| :--- | ---: | ---: | ---: | ---: | ---: |
| `V1-Hist CPU-Combined` | 84.38% | 345/396 (87.12%) | 13/36 (36.11%) | 7 | 100.0% |
| `V1-Hist LFM3-Frozen` | 91.91% | 340/396 (85.86%) | 28/36 (77.78%) | 26 | 100.0% |
| `V1-Hist LFM3-Random` | 38.04% | 129/396 (32.58%) | 0/36 (0.00%) | 21 | 26.4% |

### 3.2 Complete 2x2 Coordination Ablation on Fresh Unseen `W11–W12 / T_test_v2` (`Data-Base` vs Separate `Data-ModBal`)

Parameter counts per seed (strictly matched within substrate; `+768` params for `V2-C/D` axis inputs):
- `CPU-Combined` (`48d`): `17,300` (`V2-A/B`), `18,068` (`V2-C/D`)
- `LFM3-Frozen` / `LFM3-Random` (`8,192d`): `1,059,732` (`V2-A/B`), `1,060,500` (`V2-C/D`) (`0.06%` of `1.7B` backbone)

| Data | Substrate | Cell (Coup/Cons) | `dv6h` (`W7-8`) | `W9-10` CF | `W11-12` `6hF1` | `W11-12` `z_compat` | `W11-12` `G2` CF (`Seed ± SD`) | Incons | `F01 / F02 / F04 / F10` | `vs V2-A` (`+G/-L`) | `L384→1024` | Sealed Gate |
| :--- | :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- | ---: | ---: | :--- |
| **Base** | `CPU-Comb` | `V2-A` (N/N) | 89.94% | 21/36 | 84.05% | 337/396 (85.10%) | 12/36 (33.3% \| `50.9±24.9`) | 12 | `54.2 / 100 / 94.4 / 100` | base | `41.7→41.7` | FAIL (`G2`) |
| **Base** | `CPU-Comb` | `V2-B` (N/Y) | 90.23% | 21/36 | 84.64% | 349/396 (88.13%) | 18/36 (50.0% \| `59.3±19.3`) | **0** | `68.1 / 100 / 100 / 100` | **+12/-0** | `41.7→41.7` | FAIL (`G2`) |
| **Base** | `CPU-Comb` | `V2-C` (Y/N) | 90.38% | 21/36 | 84.47% | 344/396 (86.87%) | 14/36 (38.9% \| `44.4±4.5`) | 5 | `61.1 / 100 / 100 / 100` | +8/-1 | `41.7→41.7` | FAIL (`G2`) |
| **Base** | `CPU-Comb` | `V2-D` (Y/Y) | 90.67% | 21/36 | 84.72% | 349/396 (88.13%) | 18/36 (50.0% \| `53.7±5.2`) | **0** | `68.1 / 100 / 100 / 100` | **+13/-1** | `41.7→41.7` | FAIL (`G2`) |
| **Base** | `LFM3-Rand` | `V2-B` (N/Y) | — | — | 44.18% | 184/396 (46.46%) | 1/36 (2.78%) | 0 | `47.2 / 50.0 / 0.0 / 50.5` | +3/-0 | `47.5→47.5` | Control |
| **Base** | `LFM3-Rand` | `V2-D` (Y/Y) | — | — | 42.52% | 187/396 (47.22%) | 2/36 (5.56%) | 0 | `52.8 / 54.2 / 8.3 / 48.1` | +49/-43 | `43.3→41.7` | Control |
| **Base** | **`LFM3-Froz`** | `V2-A` (N/N) | 89.89% | 23/36 | 94.14% | 355/396 (89.65%) | 33/36 (91.7% \| `83.3±6.0`) | 24 | `97.2 / 95.8 / 75.0 / 100` | base | `39.2→41.7` | **PASS** |
| **Base** | **`LFM3-Froz`** | **`V2-B` (N/Y)*** | **91.10%** | **28/36** | **95.11%** | **375/396 (94.70%)** | **33/36 (91.7% \| `86.1±11.8`)** | **0** | `97.2 / 95.8 / 83.3 / 100` | **+22/-2** | `40.8→42.5` | **PASS ★** |
| **Base** | **`LFM3-Froz`** | `V2-C` (Y/N) | 89.02% | 18/36 | 93.11% | 349/396 (88.13%) | 29/36 (80.6% \| `79.6±1.3`) | 26 | `88.9 / 95.8 / 86.1 / 100` | +4/-10 | `40.8→43.3` | **PASS** |
| **Base** | **`LFM3-Froz`** | **`V2-D` (Y/Y)** | 90.35% | 24/36 | 94.41% | **375/396 (94.70%)** | **35/36 (97.2% \| `92.6±4.7`)** | **0** | **`100 / 95.8 / 88.9 / 100`** | **+21/-1** | `42.5→45.0` | **PASS** |
| **ModBal** | `CPU-Comb` | `V2-B / V2-D` | — | — | 81.3 / 82.4% | 86.4 / 86.9% | 18/36 (50.0%) | 0 | `66.7 / 100 / 88.9 / 100` | +10/-4 | `42.5→42.5` | FAIL (`G2`) |
| **ModBal** | `LFM3-Froz` | `V2-A / V2-B` | 90.79% | 26/36 | 93.1 / 94.0% | 88.1 / 93.4% | 32/36 → 33/36 (91.7%) | 23 → 0 | `98.6 / 91.7 / 88.9 / 95.7` | +22/-1 | `44.2→44.2` | **PASS** |
| **ModBal** | `LFM3-Froz` | `V2-C / V2-D` | 90.38% | 28/36 | 93.7 / 94.4% | 90.4 / 93.9% | 34/36 → 33/36 (91.7%) | 18 → 0 | `97.2 / 95.8 / 94.4 / 97.9` | +25/-2 | `45.8→47.5` | **PASS** |

*\*`Data-Base__LFM3-Frozen__V2-B` won the precommitted `dev_select` (`W7–W8`) selection rule (`91.10%` 6-head macro-F1), unlocking `D3b`.*
*Separate `Data-ModBal` effect: Adding `144` `W1–W6` modality items improved `F04` compatibility (`75.0% -> 80.6%` `V2-A`, `88.9% -> 94.4%` `V2-D`) while slightly lowering aggregate `W11–W12` `6hF1` (`95.11% -> 94.04%`) and `F10` (`100.0% -> 95.7%`).*

---

## 4. Unlocked Conditional `D3b` Frozen Zero-Shot Neon Transfer Results (`body_only` Primary)

Artifact: [s02d3b_v2_neon_transfer_results.json](file:///c:/code%20land/clean-rust/experiments/neon-standalone/results/s02d3b_v2_neon_transfer_results.json)

### 4.1 Pre-Scoring Neon Truncation & Span Audit (`543` Frozen Pairs, `MAX_SEQ_LEN = 1024`)
- `query_truncated_count = 0`, `doc_truncated_count_body_only = 0`, `doc_truncated_count_title_plus_body = 0`
- `min_doc_span_tokens_body_only = 21`, `max_raw_tokens_observed_body_only = 366` (`376` with title)

### 4.2 Primary `body_only` Ranking Outcomes (`beta = 0.50` Committed Primary; `beta = 0.25` Logged Sensitivity)

| Arm (`body_only`, `beta = 0.50`) | Norm DCG@10 (`95% CI`) | `Δ` vs Base (`95% CI`) | `orig11 / rem29` | `P_q` Resolvable (`83`) / `RR` (`1`) / `Und` (`15`) | Auth80 (`Contrib / Sub-nDCG`) | Ctrl70 (`Contrib / Sub`) | `RelContr` | Abst / `Open8` / `pwPres` / `qUnch` | Target `83.16%` |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- | :--- |
| **`B3_RRF_3Way` (Frozen CPU Ref)** | `78.36%` | base | — | `28/83` \| `1/1` \| `12/15` | `34.82% / 51.58%` | — | `4/4` | — | Ref |
| **`B5_DetLexStruct` (Frozen CPU Ref)** | `77.96%` | base | — | `31/83` \| `1/1` \| `12/15` | `38.39% / 56.39%` | — | `4/4` | — | Ref |
| `D2_DetRel_PureCues_Over_B3` (CPU) | `79.87%` | `+1.51 pp [-0.17,+4.35]` | — | `23/83` \| `1/1` \| `12/15` | `35.09% / 51.49%` | — | `4/4` | `77.7%` cand abst | Ref |
| `D2_DetRel_Blend_Over_B5` (CPU, `AMD-12`) | `78.25%` | `+0.29 pp` | — | `28/83` \| `1/1` \| `12/15` | `39.44% / 57.99%` | — | `4/4` | — | Ref |
| **`LFM3-Frozen V2-B` over `B3`** | **`80.24%`** `[73.8,86.6]` | **`+1.88 pp`** `[-0.95,+5.40]` | `71.97 / 83.38` | `27/83` \| `1/1` \| `12/15` | **`36.70% / 52.89%`** | `79.72% / 88.07%` | `4/4` | `1.7%` \| **`5/8`** \| `91.1%` \| `9/40` | **MISS** (`-2.92`) |
| `LFM3-Random V2-B` over `B3` | `73.43%` `[66.1,81.0]` | `-4.93 pp` `[-8.35,-1.89]` | `63.75 / 77.11` | `30/83` \| `1/1` \| `13/15` | `36.62% / 49.17%` | `71.47% / 84.51%` | `4/4` | `16.9%` \| `1/8` \| `84.8%` \| `4/40` | MISS |
| `CPU-Combined V2-B` over `B3` | `78.04%` `[71.6,84.3]` | `-0.32 pp` `[-2.40,+1.53]` | `70.80 / 80.78` | `25/83` \| `1/1` \| `12/15` | `30.85% / 48.76%` | `81.03% / 86.25%` | `4/4` | `1.1%` \| `3/8` \| `89.3%` \| `5/40` | MISS |
| **`LFM3-Frozen V2-B` over `B5`** | **`78.43%`** `[71.9,84.6]` | `+0.47 pp` `[-0.39,+1.49]` | — | `34/83` \| `1/1` \| `12/15` | `38.19% / 55.30%` | — | `4/4` | `1.7%` \| `5/8` \| `87.7%` \| `7/40` | **MISS** (`-4.73`) |
| `LFM3-Random V2-B` over `B5` | `77.97%` | `+0.01 pp` `[-1.81,+2.02]` | — | `31/83` \| `1/1` \| `12/15` | `36.74% / 53.15%` | — | `4/4` | `16.9%` \| `1/8` \| `83.9%` \| `4/40` | MISS |
| `CPU-Combined V2-B` over `B5` | `77.86%` | `-0.10 pp` `[-1.92,+1.98]` | `73.51 / 79.51` | `37/83` \| `1/1` \| `12/15` | `30.46% / 54.32%` | `81.19% / 84.76%` | `4/4` | `1.1%` \| `3/8` \| `82.7%` \| `3/40` | MISS |
| *Diag (`beta=0.25`): `LFM3-Froz` over `B3`* | *`81.01%`* `[74.7,87.2]` | *`+2.65 pp`* `[+0.44,+5.84]` | — | — | *`37.65% / 54.28%`* | — | — | *logged sensitivity only* | *MISS (`-2.15`)* |

- **Paired Zero-Shot Control Comparisons (`body_only`, `beta = 0.50`):**
  - Over `B3`: `LFM3-Frozen - LFM3-Random` = **`+6.81 pp [+2.73, +11.62]`** (CI excludes zero!); `LFM3-Frozen - CPU-Combined` = **`+2.20 pp [-0.81, +5.97]`**.
  - Over `B5`: `LFM3-Frozen - LFM3-Random` = `+0.47 pp [-1.90, +2.72]`; `LFM3-Frozen - CPU-Combined` = `+0.57 pp [-1.70, +2.56]`.
- **Title-Leakage Diagnostic (`title_plus_body - body_only`, over `B3`):** `LFM3-Frozen`: `79.69% - 80.24% = -0.55 pp` (zero title-leakage advantage); `LFM3-Random`: `+0.41 pp`; `CPU-Combined`: `-0.08 pp`.
- **Safety Invariants:** `0` new hard-identity violations, `0` unauthorized eligibility promotions, `4/4` operation-relevant contradictions preserved in top-10 across all arms.

### 4.3 Complete Executable Inference Economics (`AMD-13`)

| Arm | Device | Backbone + Readout Params (`3`-seed) | Joint Per-Query Median / p95 | Unbatched Per-Cand Med | Joint E2E over `B3` | Peak GPU VRAM (`Alloc / Res`) | Incremental Cost per pp (`B3`) |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `B3_RRF_3Way` | CPU | `0` | `0.0177 ms` | — | `0.514 ms` | `0 MiB` | baseline |
| `D2_DetRel_PureCues` | CPU | `0` | `1.447 ms` | — | `1.961 ms` | `0 MiB` | `0.96 ms / pp` (`+1.51 pp`) |
| `CPU-Combined V2-B` | CPU | `0 + 51,900` | `32.90 ms / 53.64 ms` | `2.42 ms` | `33.41 ms` | `0 MiB` | negative gain (`-0.32 pp`) |
| **`LFM3-Frozen V2-B`** | **RTX 3080 + CPU** | **`1.7B + 3,179,196`** | **`372.25 ms / 621.81 ms`** | **`98.59 ms`** | **`372.76 ms`** | **`3,377.8 / 4,380 MiB`** | **`197.5 ms / pp`, `1,793 MiB / pp`** |
| `LFM3-Random V2-B` | RTX 3080 + CPU | `1.7B + 3,179,196` | `379.37 ms / 614.84 ms` | `92.70 ms` | `379.88 ms` | `3,378.6 / 6,696 MiB` | negative gain (`-4.93 pp`) |

- Fixed Windows RSS: `D3a-v2` `480.9 MiB` start → `1,751.0 MiB` end (`4,589.3 MiB` peak); `D3b-v2` `482.4 MiB` start → `870.8 MiB` end (`4,068.3 MiB` peak).

---

## 5. Final Scientific Conclusion & Stop Boundary

`NEON-S02-D3a-v2` + `D3b-v2` cleanly resolved the entire Frozen Fabrique hypothesis on Neon DEV:

1. **Frozen `LFM3-1.7B-Base` (`L14_full_attention + L15_conv`) genuinely supports coordinated, transferable relational observation** — passing all sealed `G1–G4` gates on fresh unseen `W11–W12 / T_test_v2` (`94.70%` compat, `33/36` `V2-B` / `35/36` `V2-D` CF, `0` inconsistencies), transferring positively zero-shot to `body_only` Neon DEV (`80.24%` primary / `81.01%` `beta=0.25`, **`+6.81 pp [+2.73, +11.62]`** over `LFM3-Random`, `+2.20 pp` over learned CPU control, `+1.88 pp` authentic-80 gain over `B3`, `5/8` open-direction abstention, zero title-leakage gain).
2. **Explicit operation-aware logical consistency (`V2-B`/`V2-D`) is the decisive coordination mechanism**, reducing cross-head inconsistencies `24 -> 0` with minimal loss (`+22/-2` `V2-B`, `+21/-1` `V2-D`), while learned two-stage conditioning alone (`V2-C`) leaves `18–26` inconsistencies unresolved.
3. **Downstream Neon promotion is NOT justified:** `80.24%` misses the `83.1613%` target (`-2.92 pp`), `P_q` resolvable inversions remain `27/83`, uniform mean-pooling suffers severe dilution on long technical passages (verified on the non-Neon length-shift suite), OOD calibration yields only `1.66%` abstention, and `372.3 ms` / `3.38 GB` VRAM (`197.5 ms / pp`) is not competitive with the sub-millisecond frozen deterministic CPU stack (`B3 = 0.514 ms`, `D2_DetRel_PureCues = 1.96 ms`).

Stopped cleanly at `NEON-S02-D3a-v2 / D3b-v2` closeout. Zero Neon retraining, zero backbone fine-tuning, zero `S02-C`, zero fresh qualification, and zero Phoenix modification.
