# JEV-L1 Stage B: Unified Admission Packet (v01)

**Date:** 2026-11-22  
**Status:** PREPARATION COMPLETE — REQUESTING ONE STAGE B ADMISSION DECISION  
**Prior Stage:** Stage A officially closed (`STAGE_A_NATIVE_FEASIBILITY_PASS`, 38 distinct vectors / 76 physical evaluations).  
**Boundary Certification:** Zero development or held-out neighborhoods constructed; zero R3 evaluation panel rows or targets opened; zero checkpoint tensors loaded; all 128 held-out histories untouched and excluded.

---

## 1. Three Coordinated Packages (Assembled Together for One Admission Decision)

### Package 1: Checkpoint, Seed Split, & Frozen Backbone Identity

Resolved and independently hash-verified on disk by [resolve_stage_b_identities_v01.py](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package1_checkpoint_identity/resolve_stage_b_identities_v01.py) → [stage-b-checkpoint-and-backbone-binding-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package1_checkpoint_identity/stage-b-checkpoint-and-backbone-binding-v01.json) (SHA-256 `ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4`):

- **Metadata-only seed roster:** Verified all `192` unique balanced R3 seeds in `seed-manifest.json` against `r3-v03-run-contract.json` (`little-endian uint32` of `SHA256("jev-information-density-v08q-r3-selectivity-v03/balanced-history/{index}")[:4]`).
- **Normative v01 deterministic 64/128 split:** Sorted by `SHA256("JEV-L1-split-v01|" + decimal_seed)` ascending (tie-break by numeric seed):
  - **First 64 histories = Development** (`dev_rank 0` seed `199003454` through `dev_rank 63` seed `282685031`).
  - **Remaining 128 histories = Held-out** (excluded completely; only aggregate digest `held_out_seed_list_sha256: 7b35db3b0dd38aabae618cf6d6b9f37167ed6b814308acbcf7450dbb5d978cab` recorded; zero held-out checkpoint paths or hashes emitted; zero held-out files touched).
- **128 development step-120 checkpoints (`64 × {ONE_X, HALF}`):** Independently verified `training-seal-v01.json` (`b434f513...`, `entries_root_sha256: 8ebb5d9c...`) and hashed all `128` development checkpoint files on disk without loading tensors (`dev_checkpoints_root_sha256: 37e435579cae1c67768c4724679aa0a846cc35b7533bbc424c93bbbd6d1e19d8`).
- **Frozen LFM backbone & extractor:** Verified all 5 `lfm2.5-1.2b-base` files (revision `7453bca97ca1e67754c4035a4b4c584e1c9dd725`, `mean_full@16`, `BF16`→`FP32` 2048-d, `batch_size=1`, `padding=false`, independent repeat `max_abs_error <= 1e-5`), `extract_lfm.py` (`b8cd79a9...`), `extract_r3_confirmatory_features_v01.py` (`e99a2306...`), `probe.py` (`a3049d52...`), and host pinned runtime (`Python 3.13.15`, `torch 2.11.0+cu128`, `transformers 5.17.0`, `tokenizers 0.23.2`, `numpy 2.5.3`, `CUDA 12.8`, `NVIDIA GeForce RTX 3080`).

---

### Package 2: Scientific Population — 24-Identity Blinded Adjudication & 5-Field Freshness Exclusions

Prepared with **zero neighborhoods constructed** and **zero R3 panel rows opened**:

- **Prospective 24-identity catalog:** [candidate-catalog-proposal-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/candidate-catalog-proposal-v01.json) (`8886b335...`) proposes 6 identities per family across the 4 fixed R3 families (`exposure_control`, `respiratory_monitoring`, `salinity_control`, `vibration_monitoring`): 2 high-pole (`high_a` R3 baseline + `high_b` prospective alternate), 2 low-pole (`low_a` R3 baseline + `low_b` prospective alternate), and 2 fixed other-role candidates. All 24 IDs and 24 `"Name — Description."` texts are structurally distinct.
- **Independent blinded adjudication packet:** Generated shuffled, label-stripped [blinded-adjudication-form-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/blinded-adjudication-form-v01.json) (`12ff9b5a...`), separate answer key [blinded-adjudication-key-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/blinded-adjudication-key-v01.json) (`8b41cedd...`), and fail-closed verifier [verify_adjudication_v01.py](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/verify_adjudication_v01.py) (`5f91f5b1...`).
  - **Meaningful failure condition preserved:** If independent blinded adjudication rejects ANY proposed alternate on pole equivalence, fact-flip role reversal, or uniqueness, Stage B stops cleanly with **`CANDIDATE_IDENTITIES_UNAVAILABLE`** — no silent substitution of R3 labels or weakening of crossing.
- **5-field freshness exclusion plan & target-free builder:** [freshness-exclusion-authority-plan-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/freshness-exclusion-authority-plan-v01.json) (`61f61ec8...`) and [build_l1_exclusion_sets_v01.py](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/build_l1_exclusion_sets_v01.py) (`ba8c144d...`) bind:
  - Sealed R3 base exclusion payload (`e206a995...`, covering all R3 training + E1 + E1 2,000-neighborhood denylist + P-R2 + Q + Q-R1 + Q-R2 + R3 calibration panel), and
  - Target-free `r3-panel-inference-manifest.jsonl` (`debe6ac5...`, hash read strictly from `r3-panel-seal-v01.json` without opening the panel), scanned bytewise on ONLY the 5 allowlisted identity fields (`world_id`, `root_id`, `episode_id`, `full_rendered_input_hash`, `selector_input_hash`) after Stage B admission. `r3-panel-targets-v01.jsonl` is permanently excluded.
- **Development population specification (unexecuted until admission):** Partition `jev_l1_dev_v01`, `640` fresh neighborhoods (`4` families × `2` directions × `4` crossed pairings × `20` neighborhoods = `1,280` views), constructed ONLY after (1) Stage B Chief admission, (2) blinded adjudication PASS, and (3) L1 exclusion set seal.

---

### Package 3: Executable Instrument, Target-Free Sealing, Independent Replay, & GPU Qualification

Built and qualified on the host RTX 3080 (`cuda`, `allow_tf32_matmul = False`, `cudnn_benchmark = False`) using purely synthetic tensors:

- **Core Stage B instrument & target-free sealer:** [stage_b_instrument_v01.py](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_instrument_v01.py) (`842d04f7...`) — enforces 16-vector/cell accounting (`1,310,720` cap), unmodified `CompatibilityHead` parity (`atol=1e-5`, `rtol=1e-5`), 4-candidate ordered join guard, native alignment gate (`≥112/128`, fail-soft `UNALIGNED`), FP64 SVD PCA (`<=1e-8`), top-16 mask ranking, fixed `PCG64(20261112 / 20261113)` controls, 99th-pct/±10% functional validity detector, raw-logit midpoint check (`<=1e-5`), and SHA-256 `prediction-seal-v01.json` written & fsynced before any target file path exists.
- **Post-seal analyzer & independent replay verifier:** [stage_b_analyze_and_replay_v01.py](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage_b_analyze_and_replay_v01.py) (`d9eab67b...`) — validates prediction seal SHA-256 before target join, enforces `|D - (W + (B_full - A_full)/2)| <= 4e-5` per neighborhood and per history, computes exact order-statistic intervals, and independently replays every per-history scalar directly from raw logits (`max_diff <= 1e-7`).
- **GPU/Resource & synthetic self-test receipt:** [stage-b-resource-and-selftest-qualification-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package3_executable_instrument/stage-b-resource-and-selftest-qualification-v01.json) (`1b43dc9c...`) — **`STAGE_B_INSTRUMENT_SELFTEST_PASS`**:
  - `max_parity_abs_1x = 0.0`, `max_parity_abs_half = 0.0` (RTX 3080 CUDA FP32, TF32 off)
  - `max_raw_midpoint_abs = 1.1176e-8` (tol `1e-5`)
  - `max_cell_contrast_identity_residual = 1.6764e-8`, `max_history_contrast_identity_residual = 4.3772e-9` (tol `4e-5`)
  - Independent replay: **`STAGE_B_INDEPENDENT_REPLAY_PASS`** (`max_abs_diff = 0.0`)
  - All 4 negative checks passed (`tampered_prediction_seal_rejected`, `swapped_donor_candidate_key_rejected`, `permuted_activations_marked_UNALIGNED`, `incomplete_adjudication_fails_CANDIDATE_IDENTITIES_UNAVAILABLE`).
  - **Measured host operational check:** `D:` has **`539.41 GiB` free** (≫ `10 GiB` scratch cap). Host RTX 3080 currently has **`6.371 GiB` free VRAM** (`5.44 GiB` currently occupied by other host processes) — below v03's **`≥8.5 GiB` free VRAM admission floor**. Freeing GPU memory prior to Stage B launch is an explicit pre-launch admission check enforced at execution start.

---

## 2. Exact All-In v02 Head-Vector Budget Ledger

| Bucket | Four-Candidate Head Vectors | Status |
|---|---:|---|
| Stage A synthetic feasibility (`attempt-01` 38 + `attempt-02` 38) | `76` | Spent (Stage A closed) |
| Stage B Package 3 self-test attempt-01 (Pass 1 before `>=128`-row PCA guard) | `32` | Spent (preserved in ledger) |
| Stage B Package 3 passing self-test (`2 × 5 × 2 × 16` on RTX 3080) | `320` | Spent (verified) |
| **Cumulative Synthetic Fixture Vectors Spent** | **`428`** | **of `4,096` allowance (`3,668` reserve remaining)** |
| Stage B development matrix (`64 × 640 × 2 × 16`, primary + parity) | `1,310,720` | Planned (pending Stage B admission) |
| Held-out stage (`128 × 640 × 2 × 16`) | `2,621,440` | Strictly reserved & untouched |
| **Total Projected vs. v02 All-In Ceiling** | **`3,932,588` / `3,936,256`** | **Compliant (`3,668` fixture reserve intact)** |

---

## 3. Complete Artifact Manifest (Package 1–3)

| Package | File | Bytes | SHA-256 |
|---|---|---:|---|
| Pkg 1 | `package1_checkpoint_identity/resolve_stage_b_identities_v01.py` | 12,860 | `fbc741f8110033ae5409cad1577622cd79e1ea3b1bb267d509c3a2562ff16f5c` |
| Pkg 1 | `package1_checkpoint_identity/stage-b-checkpoint-and-backbone-binding-v01.json` | 77,994 | `ffde7d51610275c925e0014eeb06f4d720309683cc6360c037df2069e78e4fb4` |
| Pkg 2 | `package2_scientific_population/candidate-catalog-proposal-v01.json` | 11,083 | `8886b33510bf9458fcb88976598f0e5622572ac26ce1def638af205f4bc72887` |
| Pkg 2 | `package2_scientific_population/blinded-adjudication-form-v01.json` | 10,748 | `12ff9b5a64ba8b53df80c1a3b7e4d35b79a02c5d2f939fac98a8a562c37fd2e7` |
| Pkg 2 | `package2_scientific_population/blinded-adjudication-key-v01.json` | 9,811 | `8b41cedd199a3b92ddab4794b7d5b75e80877e15dd516457d863432749166d8a` |
| Pkg 2 | `package2_scientific_population/verify_adjudication_v01.py` | 8,849 | `5f91f5b199eb29a24c8096b74b3404e9f53b49007c2bbe34edb2de233ee34dc6` |
| Pkg 2 | `package2_scientific_population/build_l1_exclusion_sets_v01.py` | 8,370 | `ba8c144dc0458d49725edc35aa627477409d714ac0962fc65b866b22154a758a` |
| Pkg 2 | `package2_scientific_population/freshness-exclusion-authority-plan-v01.json` | 3,255 | `61f61ec856294d451b5b3c5eda2d95e13b2681b841f507b70f94890dd79e8b03` |
| Pkg 3 | `package3_executable_instrument/stage_b_instrument_v01.py` | 25,597 | `842d04f74d93686e52cc59beef0b26f8a38cc2d3c8668084a713590581fcd6d0` |
| Pkg 3 | `package3_executable_instrument/stage_b_analyze_and_replay_v01.py` | 11,813 | `d9eab67bc416ea12b20da98a4cc3649f2878ac69048ed20042532f75fc4e500a` |
| Pkg 3 | `package3_executable_instrument/qualify_stage_b_resources_and_selftest_v01.py` | 10,887 | `a78a50f12f3eb2e06f99fe481484e02bf0ddc4021523eb23684314798c9ce1cb` |
| Pkg 3 | `package3_executable_instrument/stage-b-resource-and-selftest-qualification-v01.json` | 2,394 | `1b43dc9cf665ab32a7ffc0c7e30f3a1b2d0b16bf413b8e92c07293995621f54b` |

*(All paths under `C:\code land\clean-rust\experiments\jev-l1-stage-b-prep-v01\`.)*

---

## 4. Requested Single Stage B Admission Decision

1. **Complete independent blinded adjudication** of [blinded-adjudication-form-v01.json](file:///C:/code%20land/clean-rust/experiments/jev-l1-stage-b-prep-v01/package2_scientific_population/blinded-adjudication-form-v01.json) (verify with `verify_adjudication_v01.py`; stop with `CANDIDATE_IDENTITIES_UNAVAILABLE` if any alternate fails).
2. **Issue ONE Stage B development admission grant** binding Packages 1–3 above (authorizing execution of the L1 exclusion builder, construction of the 640 fresh development neighborhoods, frozen LFM extraction + repeat check, target-free 1,310,720-vector evaluation + seal, and single post-seal development analysis & independent replay, with **≥8.5 GiB free RTX 3080 VRAM verified at launch**).
3. **Preserve held-out separation:** All 128 held-out histories remain strictly unopened and excluded from Stage B. Development findings inform mechanism feasibility and selection only; confirmatory localization belongs exclusively to the separately admitted held-out stage.
