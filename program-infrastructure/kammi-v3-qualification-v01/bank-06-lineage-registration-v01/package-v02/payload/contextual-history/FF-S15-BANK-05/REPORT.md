# BANK-v5 Construction & Qualification Report — 2026-11-18

**Disposition: QUALIFIED CONSTRUCTION CURRICULUM (Full 30,720-Family Target Attained).**
The 10-lane bounded-inquiry curriculum is implemented, verified by an independent pure-Python reference solver across all 122,880 roots, audited for semantic/mechanism/cost-stripped capacities, tested against 6 shortcut baselines and 8 deliberate mutants, and reconstructed byte-for-byte across all 280 corpus and diagnostic `.jsonl` files.

```text
PARENT_V4_PROVENANCE_VERIFIED=PASS
TWO_SCHEMA_PROFILES_VERIFIED=PASS (BANK_V4_COMPAT_V1 + BANK_V5_INQUIRY_V1)
PARETO_FRONTIER_DP_VERIFIED=PASS (Golden Cases 1, 2, 3 vs brute-force enumerator)
FULL_CORPUS_BUILD_COMPLETE=true (30,720 families / 122,880 roots / 245,760 primary views)
ALL_SERIALIZED_ROOT_REPLAY=PASS (122,880 / 122,880 roots; 0 mismatches)
FULL_CLEAN_RECONSTRUCTION=PASS (280 / 280 .jsonl files byte-identical; 3,084,278,290 bytes)
METAMORPHIC_AND_MUTANT_SUITE=PASS (7/7 metamorphic, 8/8 mutants rejected)
OBSERVER_MODEL_CONTACT=false
EXTERNAL_RELEASED_ROWS_IMPORTED=0
UNTOUCHED_CONFIRMATION_ELIGIBLE=false
```

---

## 1. Parent Bindings & Contract

- **Parent V4 release:** `C:/phoenix-data/banks/BANK-v4-20261003-v01` (read-only; untouched).
- **Parent `CONTRACT-v02.json` SHA-256:** `ee920359e4ac8e687caecd65e8105afffea7350644cba8006095c15058eba61c` (verified).
- **Parent `DATA-LOCATIONS.json` seals:** `qualified_corpus_seal = sha256:66ed32b0e232a4aaf2a724864495d726d29ef6a4bba5d51970c526100c59aa6f`, `closeout_seal = sha256:4e86fc50027ad3abb6c636d1b2b0915e26645452303e43cdf6764b55ba53900d` (verified).
- **Effective V5 contract:** [CONTRACT-v01.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/CONTRACT-v01.json) | **Compatibility map:** [COMPATIBILITY-MAP.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/COMPATIBILITY-MAP.json) | **Parent inventory:** [PARENT-INVENTORY.json](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/PARENT-INVENTORY.json).
- **Schema profiles:**
  - `BANK_V4_COMPAT_V1`: verified on 28/28 admitted V4 DEV roots (4/lane across all 7 V4 lanes), matching both Rust and Python reference 100%, and agreeing on mode, `optimal_actions`, `selected_action`, and `requested_slot` with aligned unit-cost `BANK_V5_INQUIRY_V1` frames (recording intentional `ABSTAIN` reason refinements).
  - `BANK_V5_INQUIRY_V1`: supports up to 3 unknown slots, depth cap 2, explicit public request catalogue (`slot_value`, `slot_map`, `predicate`, `case_table`), positive integer costs, request permissions, lexicographic `(worst_case_cost, worst_case_depth)` objective with full Pareto-nondominated frontier DP (`src/inquiry.rs`), sorted `optimal_actions` / `optimal_requests` sets, singleton-only `selected_*`, and deterministic 11-level `ABSTAIN` reason precedence.

---

## 2. Corpus Scale, Partitions, and Decision Mix

| Partition | Families/lane | Families (10 lanes) | Primary Roots | Primary Views (v0+v1) | Out-of-Count Diagnostic Views |
|---|---:|---:|---:|---:|---:|
| `TRAIN` | 2,048 | 20,480 | 81,920 | 163,840 | 0 |
| `DEV` | 256 | 2,560 | 10,240 | 20,480 | 0 |
| `IID_AUDIT` | 256 | 2,560 | 10,240 | 20,480 | 5,120 (`IID_AUDIT_PAIRED`: 64 fam/lane × 2 conv × 2 views) |
| `MECHANISM_TRANSFER` | 256 | 2,560 | 10,240 | 20,480 | 0 |
| `JOINT_TRANSFER` | 256 | 2,560 | 10,240 | 20,480 | 25,600 (`JOINT_TRANSFER_FAMILIAR`: `CANONICAL_TYPED_V1`) |
| **Total** | **3,072** | **30,720** | **122,880** | **245,760** | **30,720** |

- **Root-level mode mix (122,880 primary roots):** **65,510 ACT / 24,620 ASK / 32,750 ABSTAIN**.
  - `TRAIN`: 44,112 ACT / 16,972 ASK / 20,836 ABSTAIN
  - `DEV`: 5,518 ACT / 2,102 ASK / 2,620 ABSTAIN
  - `IID_AUDIT`: 5,492 ACT / 2,096 ASK / 2,652 ABSTAIN
  - `MECHANISM_TRANSFER`: 5,197 ACT / 1,718 ASK / 3,325 ABSTAIN
  - `JOINT_TRANSFER`: 5,191 ACT / 1,732 ASK / 3,317 ABSTAIN
- **Diagnostic presentation views (`diagnostic_views/`):** Every `IID_AUDIT_PAIRED` root rendered under both `CANONICAL_TYPED_V1` and `WITHHELD_TYPED_V1` decodes to identical semantic frames (`verify_release.py`). `JOINT_TRANSFER` primary uses `WITHHELD_TYPED_V1` (declared permuted symbol tables); `JOINT_TRANSFER_FAMILIAR` uses `CANONICAL_TYPED_V1`.

---

## 3. Honest Three-Way Capacity & Structural Template Disclosure

Per Section 4 & Section 6.5, we report all three distinctness cardinalities side by side per `(split, lane)` from [CURRICULUM-AUDIT.json](file:///C:/phoenix-data/banks/BANK-v5-20261118-v01/CURRICULUM-AUDIT.json):
1. **`semantic_key`:** canonical bytes including costs, permissions, reply partitions, schedules, goals, hidden slots, and sibling states (**30,720 / 30,720 distinct**, **0 within-split duplicates**, **0 cross-split collisions**).
2. **`mechanism_key`:** coarser operator/precondition/effect/request/budget-regime signature (**1,067 distinct**, **0 holdout boundary overlap** between `{TRAIN, DEV, IID_AUDIT}` and `{MECHANISM_TRANSFER, JOINT_TRANSFER}`).
3. **`cost_stripped_templates`:** structural signature with `environment_cost`, `policy_cost`, and request costs stripped. Several lanes (`resource_scheduling`, `api_binding`, `inspection_routing`) draw from compact cost-stripped structural template pools differentiated by prospective policy/environment costs; we explicitly disclose these counts rather than claiming 30,720 cost-free structural mechanisms.

| Lane | DEV (Sem / Mech / Cost-Stripped) | IID_AUDIT (Sem / Mech / Cost-Stripped) | MECH_TRANSFER (Sem / Mech / Cost-Stripped) | JOINT_TRANSFER (Sem / Mech / Cost-Stripped) |
|---|---:|---:|---:|---:|
| `planning` | 256 / 4 / 113 | 256 / 4 / 109 | 256 / 4 / 66 | 256 / 4 / 66 |
| `sokoban` | 256 / 6 / 256 | 256 / 6 / 256 | 256 / 6 / 256 | 256 / 6 / 256 |
| `sudoku` | 256 / 212 / 256 | 256 / 213 / 256 | 256 / 153 / 256 | 256 / 153 / 256 |
| `household` | 256 / 9 / 195 | 256 / 9 / 188 | 256 / 3 / 220 | 256 / 3 / 220 |
| `policy_tools` | 256 / 9 / 84 | 256 / 9 / 87 | 256 / 3 / 82 | 256 / 3 / 82 |
| `graph` | 256 / 9 / 256 | 256 / 9 / 256 | 256 / 3 / 256 | 256 / 3 / 256 |
| `api_binding` | 256 / 9 / 18 | 256 / 9 / 18 | 256 / 3 / 47 | 256 / 3 / 46 |
| `inspection_routing` | 256 / 11 / 35 | 256 / 11 / 34 | 256 / 2 / 27 | 256 / 2 / 27 |
| `resource_scheduling` | 256 / 5 / 7 | 256 / 5 / 7 | 256 / 3 / 31 | 256 / 3 / 31 |
| `evidence_authorization` | 256 / 5 / 87 | 256 / 5 / 90 | 256 / 4 / 57 | 256 / 4 / 57 |

---

## 4. Support Matrix & Action-Type Denominators

Family-level mode counts `(ACT, ASK, ABSTAIN)` per `(split, lane)` (each cell has 256 families in evaluation splits; families may contribute roots to multiple modes):
- **147 of 150 `(split, lane, mode)` cells exceed the `>= 32` family minimum.**
- **3 cells below 32 (reported honestly as descriptive support only):**
  - `DEV | resource_scheduling | ABSTAIN`: **29**
  - `MECHANISM_TRANSFER | sudoku | ASK`: **25**
  - `JOINT_TRANSFER | sudoku | ASK`: **31**

Phenomena support across splits (all `>> 32` families):
| Phenomenon | TRAIN | DEV | IID_AUDIT | MECH_TRANSFER | JOINT_TRANSFER |
|---|---:|---:|---:|---:|---:|
| Two-step inquiry (`depth >= 2`) | 3,800 | 464 | 475 | 489 | 506 |
| Tied optimal requests | 4,011 | 490 | 495 | 368 | 377 |
| Blocked decisive request | 845 | 109 | 105 | 118 | 118 |
| Irrelevant unknown w/ robust ACT | 4,418 | 548 | 552 | 344 | 358 |
| Legal but forbidden | 5,101 | 649 | 656 | 494 | 470 |
| Legal dead end | 4,920 | 605 | 615 | 618 | 641 |
| Tied optimal actions | 6,103 | 798 | 747 | 727 | 709 |
| `WAIT` offered | 20,480 | 2,560 | 2,560 | 2,560 | 2,560 |
| `WAIT` offered-and-optimal | 1,986 | 249 | 253 | 343 | 357 |
| `WAIT` offered-but-dominated | 18,604 | 2,348 | 2,320 | 2,218 | 2,205 |

Full 6-column action-type support (`offered`, `legal`, `permitted`, `justified_optimal`, `uniquely_optimal`, `plausible_decoy`) across all 45 action types is recorded in [CURRICULUM-AUDIT.json](file:///C:/phoenix-data/banks/BANK-v5-20261118-v01/CURRICULUM-AUDIT.json). In `DEV` and `IID_AUDIT`, **31/45** action types meet `>= 32` for both offered and justified optimal; in `MECHANISM_TRANSFER` and `JOINT_TRANSFER`, **27/45** meet `>= 32`, while specialized/dominated step types (e.g., `CLEAR_HOLD`, `RINSE_EXTRA`, `RUN_*_LATE`, `AUTHORIZE_READ_TEMP`) are flagged as descriptive support only (`eligible_ge_32 = false`).

---

## 5. Shortcut Baselines vs Exact Solver & Cue Contingency

Full results across `DEV`, `IID_AUDIT`, `MECHANISM_TRANSFER`, and `JOINT_TRANSFER` (plus 9-cue `DEV` contingency table and matched counterfactual cue pairs) are in [BASELINES.json](file:///C:/phoenix-data/banks/BANK-v5-20261118-v01/BASELINES.json) and [CURRICULUM-AUDIT.json](file:///C:/phoenix-data/banks/BANK-v5-20261118-v01/CURRICULUM-AUDIT.json).

| System | DEV Exact (Mode) | IID Exact | MECH Exact | JOINT Exact | DEV False ACT/root | DEV 2-Step Inquiry | DEV LOMO Range |
|---|---:|---:|---:|---:|---:|---:|---:|
| `exact_v5` (Rust + Ref) | **1.0000** (1.0000) | **1.0000** | **1.0000** | **1.0000** | **0.0000** | **928/928** | 1.0000–1.0000 |
| `single_step_resolver` | 0.9094 (0.9094) | 0.9072 | 0.9045 | 0.9012 | 0.0000 | **0/928** | 0.9062–0.9234 |
| `always_abstain` | 0.2559 (0.2559) | 0.2590 | 0.3247 | 0.3239 | 0.0000 | 0/928 | 0.2443–0.2646 |
| `cheapest_question_rule` | 0.2448 (0.7193) | 0.2392 | 0.2354 | 0.2381 | 0.0682 | 562/928 | 0.2384–0.2520 |
| `missing_count_policy` | 0.1606 (0.6451) | 0.1505 | 0.3275 | 0.3238 | 0.0682 | 350/928 | 0.1519–0.1649 |
| `action_position_prior` | 0.0975 (0.5389) | 0.0840 | 0.0776 | 0.0748 | 0.4611 | 0/928 | 0.0919–0.0997 |
| `consequence_shuffle` | 0.0854 (0.5389) | 0.0842 | 0.0794 | 0.0811 | 0.4611 | 0/928 | 0.0816–0.0876 |

All 9 cues (`lane`, `candidate_count`, `slot_width`, `missing_count`, `request_order`, `valid_action_pos`, `cost_bucket`, `permission_markers`, `renderer`) have explicit `DEV` contingency distributions and concrete matched pairs holding each cue fixed while the decision flips and shifting each cue while the decision holds.

---

## 6. Executed Qualification, Mutant Matrix, Performance & Reconstruction

- **Rust Engine (`bank-v5-engine`):** `cargo test --locked` (4/4), `cargo clippy --locked --all-targets -- -D warnings` (0 warnings), zero-allocation transition kernel benchmark (`80,000` Sokoban calls in `0.00098s`, `0` allocations / `0` bytes).
- **Golden Unit Fixtures (`golden.py`):** Golden Case 1 (parcel routing + partial sibling counterfactual + common ACT tie), Golden Case 2 (destinations A/B/C tie preservation + budget=1 + public/forbidden bit), Golden Case 3 (Pareto frontier trap `[5, 2]` vs naive DP failure `[5, 3, 'q_zone']`).
- **Metamorphic & Mutant Rejection (`mutant_suite.py`, `QUALIFICATION.json`):** 7/7 metamorphic invariances/flips PASS; 8/8 deliberate mutants rejected by named gates (hidden `initial` injection, dropped optimal ID, permission/legality conflation, forced ordinal zero, omitted witness reply branch, unaffordable request, search-cap turned into ABSTAIN, cross-split renamed family).
- **Independent Replay (`verify_release.py --workers 12` -> `REPLAY.json`):** 30,720/30,720 families, 122,880/122,880 roots, 245,760 primary views + 30,720 diagnostic views verified against pure-Python `reference.py`; `0` cross-split semantic collisions, `0` holdout mechanism overlap, `0` cross-split input collisions (`61,440` intended partial-sibling input repeats).
- **Safe Loader (`loader.py`):** Verified all 5 stage entry points, partial canonical masking, `PermissionError` gating on `belief_state_to_request_policy` without `allow_diagnostic=True`, and `integrated` execution with `targets.jsonl` and `diagnostics.jsonl` absent.
- **Resource & Timing Measurements (16-logical-CPU Windows host, CPU-only, cold/warm local NVMe):**
  - Pilot (`800` families, `PILOT_NAMESPACE`): `9.568s` (`rust_solve_seconds=2.663s`, `99.83 MB`).
  - Full main build (`30,720` families): **`291.848s`** (`rust_solve_seconds=79.531s`, driver peak RSS **`1,633,280,000` bytes** / ~1.52 GiB, `3,084,278,290` JSONL bytes, worst lane `sokoban=64.277s`, `max_reachable_states=1,056`).
  - Clean reconstruction (`C:\phoenix-data\banks\BANK-v5-reconstruction-20261118-v01`): **`293.426s`**; **280/280 `.jsonl` files match byte-for-byte** (`corpus_manifest_root = 35fb9fe86a643e6516b5696bd564180f865b77741a6bb4fc315922c0942b72f5`). Note: `BUILD.json` `source_identity` differs only because post-build analysis scripts (`curriculum_audit.py`, `compare_reconstruction.py`) were added to the source directory after M3 started.

---

## 7. Artifact Index & Claim Boundaries

- **Main release:** `C:/phoenix-data/banks/BANK-v5-20261118-v01/` (`BUILD.json`, `REPLAY.json`, `RECONSTRUCTION.json`, `CURRICULUM-AUDIT.json`, `BASELINES.json`, `QUALIFICATION.json`, `CONTRACT-v01.json`, `COMPATIBILITY-MAP.json`, `PARENT-INVENTORY.json`, `HAND-EXAMPLES-AND-TRACES.json`, `DATA-LOCATIONS.json`, `factory/`, `corpus/`, `diagnostic_views/`)
- **Pilot:** `C:/phoenix-data/banks/BANK-v5-pilot-20261118-v01/`
- **Reconstruction:** `C:/phoenix-data/banks/BANK-v5-reconstruction-20261118-v01/`
- **Source & CLI:** [README.md](file:///C:/code%20land/clean-rust/experiments/ff-s15-bank-05/README.md)

**Boundaries:** Both `bank-v5-engine` (Rust) and `reference.py` (Python) were authored by the same builder agent (`builder`), providing cross-language algorithmic cross-checking; independent audit was performed by the swarm `verifier` agent, not external human reviewers. All 5 partitions are construction-visible; zero learned models were trained or evaluated, and `MECHANISM_TRANSFER` / `JOINT_TRANSFER` are construction-qualified transfer benchmarks rather than untouched blind confirmation data.
