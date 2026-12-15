# Phase C Terminal Reconciliation & D0 Economic Identity (`DV-WM-01D`)

- **Receipt:** [POST-RESCUE-IDENTITY-RECEIPT.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-wm-01d-learning-to-exercise-experience-v01/receipts/POST-RESCUE-IDENTITY-RECEIPT.json)
- **Replay Receipt:** [PHASE-C-QUIET-HOST-REPLAY.json](file:///c:/code%20land/clean-rust/experiments/discovery-virus-wm-01d-learning-to-exercise-experience-v01/receipts/PHASE-C-QUIET-HOST-REPLAY.json)
- **Full Frontier Table:** [D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md](file:///c:/code%20land/clean-rust/experiments/discovery-virus-wm-01d-learning-to-exercise-experience-v01/reports/D0-FULL-PATH-ATTENTION-EXECUTION-FRONTIER.md)

## 1. D0.1 · Post-Rescue Cryptographic Binding
- **`parent_generation_id`:** `DVRVGEN2` (`877,755` B, `sha256=91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
- **`parent_source_tree_sha256` (`58` shared core `src` files):** `383dc0b0be059918932ae0629c96e3911bea8447d4a7bdcd80acdf2944a74d0a` (`inherited_src_bitwise_match = true`)
- **`consumer_source_tree_sha256`:** `14967f0c5dd3b3540683c339611134a8f76dbfec09b49507f030c274a596aec1`
- **`acquisition_policy_sha256`:** `a1db56d7e9324b112bca46b92e33d9341b1c17af8280b236b3dd417101b23898`
- **`recognition_policy_sha256`:** `6e4fc772f85ec0e99c120ca1a7a48a959d387f731678e7941411df8cfadaeea9`
- **`workload_manifest_sha256`:** `9e4a735c6a5a59725bf7ab2e8675f10eeeb4f0df5d2c1919ab26b05e04e838ee`
- **Single Verified Executable (`wm01d_d0_reconcile.exe`, `2,179,584` B):** `sha256=bc6e5b705015c09d46960f37406a927a894ae0ab7f0ab7db584e0d9e7f6c0c1c`
  - Verified **`0` disposition diffs** and **`0` prob diffs `> 1e-11`** across all `486` authorized docs (`245,935` P6 candidates, Offline & Causal) AND **`24/24` workloads** (`E2 == E3`, `C1_DD3_CAP3 == PB_FAST_E3_DR7` Offline & Causal).

## 2. D0.2 · Exact Denominator & Counter Accounting Reconciliation
- **`W1_shortrun` Span Cascade:**
  - `13,872` total `P6` candidate spans
  - -> `1,233` `admitted_pre_bc1` (`arena.candidates.len()`, `frozen`: `1,061` typed, `44` unknown, `105` OOO, `23` `BC1`-suppressed `NonEntity`)
  - -> `1,210` `admitted_post_bc1` (`1,233 - 23`, entering `lookup_attempts`; `post`: `1,069` typed, `36` unknown, `105` OOO = `1,210` `kept_outputs` with `is_admitted_entity() == true`).
- **Counter Overlap Identity (`lookup_attempts` vs `AT2`/`AT1`/`active`):**
  - `at1_empty_bucket_exits` increments in two places inside `demand_driven`: (a) early zero-posting check and (b) late post-examination empty-retained check (`examined > 0 && arena.retrieved.is_empty() && !has_aq7_conflict`), after which the caller ALSO increments `active_postings_lookups`.
  - Exact identity verified on `W1_shortrun` (`DD3_CAP3`): `1,210 = 375 (AT2) + 101 (AT1) + 820 (active) - 86 (late AT1/active overlap)`.
  - Exact identity on `486` docs (`DD3_CAP3`): `17,787 = 9,100 (AT2) + 4,517 (AT1) + 8,233 (active) - 4,063 (overlap)` (`60,631` postings examined); (`DD4`): `17,787 = 9,100 + 4,968 + 7,967 - 4,248` (`22,854` postings examined).

## 3. D0.5 · Post-Rescue Replay Under Actual Host Load (`PROVISIONAL_PARTIAL_ISOLATION`)
Desktop host background load remained elevated during replay (`median_cpu = 53.99%`; child samples `[47.20%, 53.99%, 64.25%]`, target `<= 15.0%`), so quiet-host economic qualification remains **`HOLD`**. Even under `54%` host load on the single verified post-C7 executable:
- `C1_DD3_CAP3_AT1_AT2_OFFLINE`: `49.021 ms p50` / `67.571 ms p95` (`45,157` allocs, `FastDoc+Reset = 0.733 ms < 2.0 ms`, `10/10` substage workloads `< 1.0 ms`).
- `C1_DD3_CAP3_AT1_AT2_CAUSAL`: `46.248 ms p50` / `56.489 ms p95`.
- `C1_DD4_AQ027_AT1_AT2_OFFLINE`: **`40.650 ms p50` / `52.723 ms p95`** (clears both `<=50/100 ms` and `<=45/55 ms` stretch targets even under `54%` load; `45,157` allocs).
- `PB_FAST_E3_DR7_OFFLINE`: `69.933 / 97.604 ms`; `C3_AT7_COMPOSITE_OFFLINE`: `70.486 / 107.896 ms` (`154,512` allocs).
