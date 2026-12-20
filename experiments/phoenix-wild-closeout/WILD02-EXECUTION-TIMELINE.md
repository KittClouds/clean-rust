# Phoenix WILD-02: Original Execution Timeline

**Classification:** `Terminal exposure confirmed before later changes`  
**Investigation Scope:** Read-only historical reconstruction of `experiments/phoenix-wild-02/` across session Steps `286–631` (`2026-11-17T22:14:08Z` to `2026-11-17T22:50:25Z`), surviving background task logs (`tasks/task-298.log` through `tasks/task-605.log`), Cargo build fingerprints, and Library preservation receipts captured at `2026-11-18T01:14:13.441862+00:00`.  
**Companion Files:** [`wild02-execution-timeline.json`](wild02-execution-timeline.json) | [`WILD02-EXPOSURE-ASSESSMENT.md`](WILD02-EXPOSURE-ASSESSMENT.md)

---

## Executive Chronology Anchors (Items 1–7)

| Milestone | Prompt Item | UTC Timestamp | Primary Evidence | Split Scope | Confidence |
| :--- | :---: | :--- | :--- | :---: | :---: |
| Mission start & plan handoff | — | `2026-11-17T22:14:08Z–22:14:09Z` | `transcript_full.jsonl` Steps `286–287` | None | High |
| `benchmark.rs` frozen (final bytes) | Pre-1 | `2026-11-17T22:28:28Z` | Step `395`, `sha256:a297ca5e...` (`109,651` B) | Source | High |
| First in-memory `terminal_wild` generation | 1a | `2026-11-17T22:29:19Z–22:29:36.742986Z` | Step `417–418`, `tasks/task-418.log` (`2/4` tests pass; `splits_are_valid_and_disjoint` ok) | In-memory both splits (no scoring) | High |
| First on-disk `terminal_*` & `split_manifest.json` write (`Run 0`, aborted Stage 6) | 1b | `2026-11-17T22:31:07Z–22:32:40.878872Z` | Step `452–453`, `tasks/task-453.log` (exit `101` panic at `src/hunter_v2.rs:1255:27`) | Both (`TERMINAL` unscored) | High |
| **First terminal scoring execution (`Run 1`)** | **2** | **`2026-11-17T22:33:18Z–22:34:18.391209Z`** | Step `469–470`, `tasks/task-470.log` (exit `0`) | **DEV + TERMINAL scored** | High |
| **First exposure of terminal-derived results (`Exposure 1`)** | **3** | **`2026-11-17T22:34:18Z–22:34:25Z`** | Steps `473–478` (`REPORT.md`, `graph_edge_audit.json`, `pareto.json` lines `1–800`) | **Terminal-derived exposed** | High |
| Post-Exposure-1 DEV-only diagnostics | 3 (DEV) | `2026-11-17T22:34:26Z–22:35:17Z` | Steps `479–480`, `486–487`, `492–493` (`error_anatomy.json["dev"]` only) | Development-only | High |
| **Post-exposure source edits — Batch 1** | **4a** | **`2026-11-17T22:36:53Z–22:39:09Z`** | Steps `507, 510, 524, 527, 535` (`discourse.rs`, `proof_graph.rs`, `lib.rs`, `hunter_v2.rs`) | Source edits | High |
| Build/test/clippy & **Run 2 terminal scoring** | **5a / 6a** | `2026-11-17T22:39:20Z–22:40:47.228988Z` | Step `538` clippy, `task-541`, **`task-545`** (exit `0`) | **DEV + TERMINAL re-scored** | High |
| **Second exposure of terminal-derived results (`Exposure 2`)** + DEV checks | 6a / 3b | `2026-11-17T22:40:54Z–22:46:53Z` | Steps `552–555` (`REPORT.md` `446ac5cc...`); DEV checks Steps `556, 562–563, 584, 586` | **Terminal-derived** then **DEV-only** | High |
| **Post-exposure source edits — Batch 2** | **4b** | **`2026-11-17T22:47:22Z–22:47:42Z`** | Steps `590, 594` (`discourse.rs`, `proof_graph.rs`, `hunter_v2.rs` reach final bytes) | Source edits | High |
| Final clippy, test, & **Run 3 final terminal scoring** | **5b / 6b** | `2026-11-17T22:47:56Z–22:49:24.613771Z` | Step `598` clippy, `task-601`, **`task-605`** (exit `0`) | **DEV + TERMINAL final** | High |
| Final reads & read-only `verify_wild02.py` | 4c / 5c | `2026-11-17T22:49:24Z–22:50:25Z` | Steps `608–616`, `625`, `627` (`PASS`), `629–631` | Both | High |
| Library preservation capture & seal | 7 | `2026-11-18T01:14:13.441862+00:00` | `ARCHIVE-MANIFEST.json`, `PHOENIX-WILD-01-02-RESTRICTED-v01.zip` (`95/95` match) | Preservation custody | High |

---

## Detailed Chronological Record (Items 1–7)

### 1. Initial Crate Construction & First Generation of `terminal_wild` and Its Manifest

1. **Mission Start (`2026-11-17T22:14:08Z–22:14:09Z`, Steps `286–287`):**  
   The WILD-02 prompt entered execution at Step `286` (`22:14:08Z`) and exited planning at Step `287` (`22:14:09Z`).
2. **Bootstrap & Offline Check (`2026-11-17T22:16:48Z–22:17:48.326689Z`, Steps `290–300`, `tasks/task-298.log`):**  
   Step `290` wrote `Cargo.toml` (`sha256:d398147a0f642e39284df1fe0f91b71443dec752247fe6305a41274367a2da08`, `690` B), path-bridge crate manifests under `crates/`, and initial `src/lib.rs` / `src/main.rs`. Step `297` (`22:17:12Z`) copied `phoenix-wild-01/Cargo.lock` (`sha256:a3cf97f7fffa048fd3219f5b5d635a0d6095ab579331d3a904846fb222bb146d`, `12,241` B) and ran `cargo check --offline -j 2`, finishing in `29.00s` (`task-298.log` `sha256:cee4d7849eb855376cae64003cda6f484c643cba6328f0211933ecc6d9aa4396`, `2,082` B).
3. **Core Implementation & Benchmark Freeze (`2026-11-17T22:17:57Z–22:28:41Z`, Steps `302–400`):**  
   All core modules (`schema.rs`, `autopsy.rs`, `benchmark.rs`, `discourse.rs`, `proof_graph.rs`, `hunter_v2.rs`, `campaign.rs`) were authored across Steps `302–327`. Context compaction occurred at Step `333` (`22:25:19Z`).  
   - Compile attempts failed in `task-352` (`22:26:21Z–22:26:47.222549Z`, `sha256:274362e0...`, 4 delimiter errors in `benchmark.rs`) and Step `365–366` (`22:27:22Z–22:27:25Z`, exit `1`).  
   - `src/benchmark.rs` received its final edit at **Step `395` (`2026-11-17T22:28:28Z`)**, locking its preserved hash **`sha256:a297ca5e943916f9fd7bf4bb52f91b037c23a3caf974d9d260b8272d93260fa8` (`109,651` B)** before any dataset split or campaign execution occurred. `src/schema.rs` (`22:17:57Z`), `src/main.rs` (`22:26:05Z`), `src/autopsy.rs` (`22:28:14Z`), and `src/campaign.rs` (`22:28:41Z`) were also final before `Run 0` and never modified again.
4. **First In-Memory Generation of `terminal_wild` (`2026-11-17T22:29:19Z–22:29:36.742986Z`, Steps `417–418`, `tasks/task-418.log`):**  
   After `task-403` failed compilation (`Shape::Single`, `22:29:00Z`) and fixes at Steps `412–415`, `cargo test` in **`task-418`** executed all 4 unit tests (`task-418.log`, `sha256:3c2779a6ee24a0132080cac4a799bc12fabe6c4405999a0dbc4d2aed1d990b43`). `test tests::splits_are_valid_and_disjoint ... ok` ran `generate_all_wild02_splits()`, creating `train_wild`, `dev_wild`, and **`terminal_wild` (`seed: 6289642209574846467`, `835` passages, `270` queries, `54` families, `270` gold edges) in RAM only**, with zero disk export and zero evaluation scoring (`2 passed; 2 failed`).  
   - Unit test & Clippy stabilization followed: Step `427` (`22:29:46Z`) fixed the 2 failing tests -> `task-432` passed `4/4` (`22:30:01Z–22:30:16.855191Z`, `sha256:56c22bb0...`); Step `435` clippy failed (`22:30:16Z`, exit `1`, emitting doc URL referencing `rust-1.96.0`); Steps `441/444` fixed clippy lints; Step `446` clippy passed (`22:30:45Z–22:30:51Z`, exit `0`); `task-449` re-passed `4/4` tests (`22:30:51Z–22:31:06.918631Z`, `sha256:918840f2...`).
5. **First On-Disk `terminal_*` & `split_manifest.json` Generation — `Run 0` Aborted (`2026-11-17T22:31:07Z–22:32:40.878872Z`, Steps `452–453`, `tasks/task-453.log`):**  
   Command: `cargo run --release --offline -j 2 --manifest-path "c:\code land\clean-rust\experiments\phoenix-wild-02\Cargo.toml" -- run-campaign`.  
   Built initial release binary (`1m 18s`; later overwritten) and wrote `train_*`, `dev_*`, `terminal_workload.json`, `terminal_witnesses.json`, and `split_manifest.json` on disk (`src/campaign.rs` Stages `1–2`), then evaluated DEV (`Stage 6`) and **panicked at `src\hunter_v2.rs:1255:27` (`index out of bounds: the len is 0 but the index is 0`, exit code `101`)** before reaching Stage `7` (`frozen_wild02_config.json`) or **Stage `8` (`TERMINAL_WILD02`)**.  
   - Pre-Run-1 panic fix (prior to any terminal evaluation): Step `460` (`22:32:47Z`) edited `src/hunter_v2.rs` (`56c6fbad55bd` -> `31ccd1adcfc4`, `+15/-4` lines) to guard empty `lats` slices in `summarize_rows`, followed by plan review at Steps `463–466` (`22:32:52Z–22:32:59Z`).

---

### 2. First Terminal Scoring Execution (`Run 1`)

- **Invocation (`2026-11-17T22:33:18Z–22:34:18.391209Z`, Steps `469–470`, `tasks/task-470.log`):**  
  Command: `cargo run --release --offline -j 2 --manifest-path "c:\code land\clean-rust\experiments\phoenix-wild-02\Cargo.toml" -- run-campaign`.  
  Log: `tasks/task-470.log` (`334` B, `sha256:3326a45d7e3a0b033174625fc83db6b7df2cedff2768cb90fdaa2407dce35769`).  
  Rebuilt `phoenix-wild-02` (`release` profile in `35.26s`), regenerated synthetic splits identically on disk from unchanged `benchmark.rs`, ran DEV calibration/ablations and WILD-01 regression, wrote `frozen_wild02_config.json` (Stage `7`), **scored all 6 systems on `TERMINAL_WILD02` at depths `24` and `32` (Stage `8`)**, audited graph edges (Stage `9`), and wrote `leaderboard.json`, `pareto.json`, `error_anatomy.json`, and `REPORT.md` (Stage `10`). Exited `0`: `WILD-02 campaign completed cleanly`.

---

### 3. First Inspection of Terminal-Derived Results (`Exposure 1`) vs DEV Diagnostics

#### A. Terminal-Derived Exposures at Steps `473–478` (`2026-11-17T22:34:18Z–22:34:25Z`)

Immediately after `Run 1` exited, Step `473` issued five parallel `read_file` calls completed at `22:34:24Z–22:34:25Z`:

| Step | UTC Time | Path Inspected | Scope | Reconstructed Bytes & SHA-256 | Exposed Terminal-Derived Facts |
| :---: | :--- | :--- | :---: | :--- | :--- |
| `474` | `22:34:24Z` | `REPORT.md` (full, lines `1–151`) | Terminal + DEV | `14,358` B; `sha256:da2b1103a143a7e52de8c077d896dd9c5ce1aa3613efec3c6d8ce179a5069005` | Full `TERMINAL_WILD02` (`d=32` & `d=24`) metrics across all 6 systems and all 14 regimes (`Ord1..Ord8`, `Adv1..Adv6`) |
| `475` | `22:34:24Z` | `graph_edge_audit.json` (full, lines `1–214`) | Terminal + DEV | `5,293` B; `sha256:14a794cc201a46fbb9fb45a3708fec1a0fb12a7bc331ee0f985535bae6858f49` | `terminal_wild02` valid acceptance (`150/175`, `85.7%`) and spurious rejection (`70/95`, `73.7%`) counts |
| `476` | `22:34:24Z` | `artifacts/ablation_report.json` (full, lines `1–82`) | DEV-only | `2,261` B; `sha256:f0536b27d8429db33caf3f91512c3774ec053b85e0091b625047d36cebaef289` | `DEV_WILD02` ablations (`PCW_Omega_v2` `66.7%` all, `45.6%` adv, `45` FO) |
| `477` | `22:34:25Z` | `artifacts/wild01_regression.json` (full, lines `1–34`) | WILD-01 dev/term | `906` B; `sha256:5316df213e5e8c69ca17a59d17bc96236bb59f04da338e725b8997b8ab5cc135` | `PCW_Omega_v2` regression on WILD-01 (`wild01_dev` `78.8%` / `34` FO; `wild01_terminal` `75.0%` / `27` FO) |
| `478` | `22:34:25Z` | `pareto.json` (lines `1–800`) | Terminal + DEV | Slice `22,881` B; `sha256:fa6083bd3ca8ab8491752b0eeee627768cc08cd8631e6bba3de16e76da298063` | Exposed `dev_wild` rows plus `terminal_wild` Pareto rows for `all` and `ordinary` tracks (`d=24` and `d=32`) |

**Concrete Run 1 `TERMINAL_WILD02` figures exposed at Step `474`:**
- **`PCW_Omega_v2` (`d=32`):** All Complete `75.3%`, Ord Complete `91.4%`, Adv Complete `55.3%`, Offer Rate `61.5%`, All False Offers `37` (`13.70%`), Adv False Offers `28` (`18.67%`), Latency `1250.1 / 1863.4 / 1992.0 µs`. (`d=24`: Menu Avail `86.3%`, Complete `75.8%`, False Offers `34`.)
- **Per-Regime Breakdown on `TERMINAL_WILD02` (`d=32`, `PCW_Omega_v2` Comp (FO)):**
  - `Adv1_CrossNamespace_Chimera`: `4/10 (6)`
  - `Adv2_CodeFree_Alias_Paraphrase`: `0/25 (14)`
  - `Adv3_Bitemporal_Retroactive_Gap`: `15/15 (0)`
  - `Adv4_Quoted_Refutation_Cyclic`: `10/15 (5)`
  - `Adv5_Jointly_Inconsistent_Preconditions`: `8/10 (3)`
  - `Adv6_Counterevidence_Revocation_Trap`: `10/10 (0)`
  - `Ord3_Transition`: `10/15 (5)` | `Ord4_Synthesis`: `11/15 (4)` | `Ord1,2,5,6,7`: `15/15 (0)` | `Ord8`: `0/0 (0)`
- **`terminal_wild02` Edge Audit (Steps `474–475`):** `Valid Accepted = 150/175 (85.7%)`, `Spurious Rejected = 70/95 (73.7%)` (`SpuriousNamespaceCollision=25/50`, `SpuriousTemporalCoincidence=10/10`, `SpuriousCyclicOrUnratified=10/10`, `SpuriousIncompatiblePrecondition=25/25`).

#### B. DEV-Only Case & Error Anatomy Diagnostics After Exposure 1 (`2026-11-17T22:34:26Z–22:35:17Z`)

All case-level and subcase-level failure lookups performed after `Exposure 1` targeted `DEV` only:
- **Step `479–480` (`22:34:26Z–22:34:31Z`):** `read_file` on `error_anatomy.json` lines `1–150` (`4,698` B slice inside top-level `dev` key).
- **Step `486–487` (`22:34:36Z–22:34:41Z`):** Inline Python queried `json.load(open(...'error_anatomy.json'))['dev']` (`Counter` of `PCW_Omega_v2` and `W1_Full_Omega` failures by `(regime, subcase, class)`).
- **Step `492–493` (`22:34:53Z–22:35:17Z`):** Inline Python queried `error_anatomy.json['dev']` for `V1_TypedEdgeGuard..V4_DiscourseAttribution`.
- **Protected terminal files never opened:** No command or `read_file` across `Steps 286–631` opened `artifacts/terminal_workload.json`, `artifacts/terminal_witnesses.json`, or `error_anatomy.json["terminal"]`.

---

### 4. Every Source and Script Edit After First Terminal Exposure

#### Batch 1 Source Edits (`2026-11-17T22:36:53Z–22:39:09Z`, Steps `507, 510, 524, 527, 535`)

| Step | UTC Time | File Modified | Before SHA-256 -> After SHA-256 | Byte / Line Delta | Semantic Change Summary |
| :---: | :--- | :--- | :--- | :--- | :--- |
| `507` | `22:36:53Z` | `src/discourse.rs` | `fe9248e8325e...` -> `d9d029ab609c...` | `18,270 -> 18,389` (`+119` B, `+17/-15`) | Split asserted clauses on `,` and `;` before computing 3-word concept n-grams |
| `507` | `22:36:53Z` | `src/proof_graph.rs` | `4f5002f8020f...` -> `9dc807215db2...` | `25,858 -> 27,693` (`+1,835` B, `+54/-16`) | Added corpus-level IDF filter on concept n-grams (`2 <= df <= max_concept_df`); raised `AliasBridge`/`ConceptBridge` weights (`0.35`/`0.32`); rebuilt bidirectional alias edges from declarations |
| `510` | `22:37:44Z` | `src/discourse.rs` | `d9d029ab609c...` -> `2f3db795ddf6...` | `18,389 -> 18,911` (`+522` B, `+32/-5`) | Added `RoleAssessment` struct returning explicit `aligned` flag |
| `510` | `22:37:44Z` | `src/lib.rs` | `f723ecbb6ded...` -> `63c381373409...` | `5,944 -> 5,948` (`+4` B, `+6/-5`) | Updated unit test call site for `RoleAssessment` (final preserved `lib.rs`) |
| `524` | `22:38:30Z` | `src/hunter_v2.rs` | `31ccd1adcfc4...` -> `0753b0657acc...` | `50,006 -> 50,254` (`+248` B, `+13/-8`) | Added `role_aligned: bool` on `CandInfo`; expanded code-free extra alias/concept QPS queries |
| `527` | `22:38:42Z` | `src/hunter_v2.rs` | `0753b0657acc...` -> `780d576a9968...` | `50,254 -> 51,411` (`+1,157` B, `+39/-9`) | Enforced `role_aligned` / `unaligned_binary` penalty & rejection; gated structural alias/concept links on code-free pairs; restricted replacement continuity `repls` to open intervals (`to_ms.is_none()`) |
| `535` | `22:39:09Z` | `src/proof_graph.rs` | `9dc807215db2...` -> `c40cb6091944...` | `27,693 -> 27,675` (`-18` B, `+2/-2`) | Required BOTH passages code-free for `ConceptBridge` edge creation |
| `535` | `22:39:09Z` | `src/hunter_v2.rs` | `780d576a9968...` -> `3dae6491b303...` | `51,411 -> 51,490` (`+79` B, `+1/-0`) | Excluded `CounterevidenceLink` from 2-hop graph score propagation |

#### Batch 2 Source Edits (`2026-11-17T22:47:22Z–22:47:42Z`, Steps `590, 594`)

| Step | UTC Time | File Modified | Before SHA-256 -> After SHA-256 | Byte / Line Delta | Semantic Change Summary |
| :---: | :--- | :--- | :--- | :--- | :--- |
| `590` | `22:47:22Z` | `src/discourse.rs` | `2f3db795ddf6...` -> `0156cce7cb7d...` | `18,911 -> 18,656` (`-255` B, `+2/-14`) | Narrowed revocation notice matcher to explicit `"security bulletin"` / `"nullifies "` signals (final preserved `discourse.rs`) |
| `590` | `22:47:22Z` | `src/proof_graph.rs` | `c40cb6091944...` -> `9a223e43fc1c...` | `27,675 -> 28,426` (`+751` B, `+15/-0`) | Added header/meta stop-words and pre-colon fallback parser (e.g. `"Prior <domain> rule:"`) for domain signature extraction (final preserved `proof_graph.rs`) |
| `590` | `22:47:22Z` | `src/hunter_v2.rs` | `3dae6491b303...` -> `e63e74b9d459...` | `51,490 -> 53,792` (`+2,302` B, `+56/-11`) | Deduplicated hop-1 and hop-2 sets (`HashSet`), added `/tiers/` mid-tier `concept_ngrams` probe queries for 3-hop `Shape::Other` chains, weighted hop-2 `ConceptBridge` at `0.90` |
| `594` | `22:47:42Z` | `src/hunter_v2.rs` | `e63e74b9d459...` -> `7d57bf37f0aa...` | `53,792 -> 54,071` (`+279` B, `+15/-7`) | Prevented open superseding passages from firing `is_prior_bounded`, required shared entity/alias for `temporal_link`, removed `chosen.is_empty()` padding when `use_set_cover` is enabled (final preserved `hunter_v2.rs`) |

#### Post-Run-3 Audit Script Creation (`2026-11-17T22:49:57Z`, Step `625`)

- `verify_wild02.py` written (`None` -> `sha256:6d350db4442dc18ccdf3e59d7e6d3d840f7b6e5a37d6f26f759af8668a01ec1c`, `12,668` B, read-only audit verifier).

*(Full exact SHA-256 lineage verified by script replay against `ARCHIVE-MANIFEST.json` — `14/14` files + `verify_wild02.py` match disk `True`.)*

---

### 5 & 6. Subsequent Builds, Tests, Additional Terminal Evaluations, and Exposures

#### Cycle 2: Post-Batch-1 Verification, Run 2 Terminal Evaluation, and Exposure 2

1. **Clippy & Unit Tests (`2026-11-17T22:39:20Z–22:39:48.692391Z`, Step `538`, `tasks/task-541.log`):**  
   - Step `538`: Sync `cargo clippy --offline -j 2 --no-deps -p phoenix-wild-02 --all-targets -- -D warnings` passed in `2.03s` (exit `0`; no task log file generated).  
   - `task-541` (`22:39:29Z–22:39:48.692391Z`, `sha256:451d4732d6f24cef01ce5807cc3fd9118fc31959d74d16942f48e9ab4b3cb44b`, `1,018` B): `cargo test` passed `4/4` tests (`9.00s`).
2. **Second Terminal Scoring Execution — `Run 2` (`2026-11-17T22:39:48Z–22:40:47.228988Z`, Steps `544–545`, `tasks/task-545.log`):**  
   - Command: `cargo run --release --offline -j 2 --manifest-path "c:\code land\clean-rust\experiments\phoenix-wild-02\Cargo.toml" -- run-campaign`.  
   - Log: `tasks/task-545.log` (`334` B, `sha256:459bb23619f313838ef958c2f726da24532171a932733deae0f85df86df2a1b6`).  
   - Rebuilt `phoenix-wild-02` (`release` profile in `37.76s`; binary later overwritten by Run 3), re-executed Stages `1–10`, and **re-scored `TERMINAL_WILD02` across all 6 systems**. Exited `0`.
3. **Second Terminal Exposure — `Exposure 2` (`2026-11-17T22:40:54Z–22:41:10Z`, Steps `552–555`):**  
   After automated plan review (`Steps 549–550`), `read_file` opened:  
   - **Step `553` (`22:41:09Z`):** Run 2 `REPORT.md` (`14,345` B, reconstructed `sha256:446ac5cc9ea34b29c5459384d41d9d7453fc587152ee89d2c568a39821c74a9e`). Revealed `TERMINAL_WILD02` (`d=32`) `PCW_Omega_v2` jumping to **86.8% All Complete**, **100.0% Ordinary**, **70.6% Adversarial**, **15 False Offers**, with **`Adv1` `10/10 (0)`, `Adv4` `15/15 (0)`, `Adv5` `10/10 (0)`, `Ord3` `15/15 (0)`, `Ord4` `15/15 (0)`, `terminal_wild02` valid edge acceptance `175/175 (100.0%)`**, while **`Adv2_CodeFree_Alias_Paraphrase` remained `0/25 (15 FO)`**.  
   - **Steps `554–555` (`22:41:09Z–22:41:10Z`):** Run 2 `ablation_report.json` (`2,239` B, `sha256:0a981361...`, DEV-only) and `wild01_regression.json` (`929` B, `sha256:b900de76...`, WILD-01 regression).
4. **DEV-Only Follow-Up Diagnostics (`2026-11-17T22:41:11Z–22:46:53Z`, Steps `556–587`):**  
   - Step `556–557`: `error_anatomy.json['dev']` showed remaining DEV failures confined to `adv2_code_free_alias_transition` (`12`), `adv2_code_free_concept_synthesis` (`8`), and `ord_transition` (`3`).  
   - Step `563`: `read_file` on `artifacts/split_manifest.json` (`1,460` B, `sha256:0c1173884183967584a54f55e960bed78f8588b81f35a40b41a64f6a8dccecc7`, matches final disk).  
   - Steps `584–587`: Inspected DEV workload/witness passage examples (`artifacts/dev_workload.json`, `artifacts/dev_witnesses.json`, plus DEV concept phrase document frequencies); earlier Steps `560/564` errored on wrong `dev_wild02_*` filenames.

#### Cycle 3: Post-Batch-2 Verification, Final Run 3 Evaluation, and Final Reads

1. **Final Clippy & Unit Tests (`2026-11-17T22:47:56Z–22:48:24.003089Z`, Step `598`, `tasks/task-601.log`):**  
   - Step `598`: Sync `cargo clippy` passed in `1.89s` (exit `0`).  
   - `task-601` (`22:48:04Z–22:48:24.003089Z`, `sha256:2cadb540473e17fe0c6d5f655d0e3ebcdc6938e2634583db9a6785453830c654`, `1,018` B): `cargo test` passed `4/4` (`9.54s`). Produced final debug test binaries (`target/debug/deps/phoenix_wild_02-68ed3e2cd79f4b57.exe`, `sha256:4da4d05f...`, mtime `22:48:11.750836Z`) and `target/.rustc_info.json` (`1,112` B, `sha256:488a5f644f796ffe407e539dc0f5adc051f1b0070e6f1adf688d910f64afbd57`, mtime `22:48:13.793306Z`).
2. **Third & Final Terminal Scoring Execution — `Run 3` (`2026-11-17T22:48:24Z–22:49:24.613771Z`, Steps `604–605`, `tasks/task-605.log`):**  
   - Command: `cargo run --release --offline -j 2 --manifest-path "c:\code land\clean-rust\experiments\phoenix-wild-02\Cargo.toml" -- run-campaign`.  
   - Log: `tasks/task-605.log` (`334` B, `sha256:44e4af7fa32e496a941c950d9c688f9c484f0efbe2cdfbf3fde42761964d4e84`).  
   - Built final `target/release/phoenix-wild-02.exe` (`1,874,432` B, mtime `22:49:08.355775Z`, `sha256:6c54aba54485d974679cb1bce360b58413b96f7cfbefcc1623445a61d3a00453`) in `38.65s`; wrote final artifacts (`22:49:10Z–22:49:24Z`). Exited `0`.  
   - **`TERMINAL_WILD02` (`d=32`) Final `PCW_Omega_v2`:** All Complete `92.1%`, Ord Complete `100.0%`, Adv Complete `82.4%`, Offer Rate `70.4%`, All False Offers `15` (`5.56%`), Adv False Offers `15` (`10.00%`), `Adv2` `10/25 (15 FO)`, `d=24` Menu Avail `99.5%` / Complete `91.6%` / FO `15`.
3. **Final Inspections & Read-Only Audit Script (`2026-11-17T22:49:24Z–22:50:25Z`, Steps `608–631`):**  
   - Steps `608–616, 629–630` read final `REPORT.md`, `ablation_report.json`, `wild01_regression.json`, `graph_edge_audit.json`, `frozen_wild02_config.json`, `edge_verifier_weights.json` (all reconstructed hashes match final preserved disk bit-for-bit), plus slices of `wild01_four_false_offers_autopsy.json` (lines `1–300`) and `leaderboard.json` (lines `1–90`, `dev_wild`).  
   - Step `627–628` (`22:50:16Z–22:50:21Z`): `python "c:\code land\clean-rust\experiments\phoenix-wild-02\verify_wild02.py"` exited `0` (`PASS`).

---

### 7. Final Frozen Artifact State & Relationship to Preserved Library Archive

- **Preservation Snapshot (`2026-11-18T01:14:13.441862+00:00`):**  
  Library seal `sha256:0ff2705c1578cd0d92e4f93fa4fa20532e4e057e05e809c3154ff98f07a9b260` (event `sha256:16d01491...`) captured `95` files (`8,622,978` B) in [`PHOENIX-WILD-01-02-RESTRICTED-v01.zip`](PHOENIX-WILD-01-02-RESTRICTED-v01.zip) (`sha256:7bdb6ee5ab12bd4fee10f45b56e20baa21bc6904780550e940c9a06ff4bdf2db`) and [`ARCHIVE-MANIFEST.json`](ARCHIVE-MANIFEST.json) (`sha256:89cd5c9d5c3516565ad7c78515dc543288c688b1983cce41050d3195eb0440a9`) at `git_head: 5954cb8604af44b94ac88e2e59035679e22ee4b4`.
- **100% Bit-for-Bit Binding:**  
  All `95` members listed in `ARCHIVE-MANIFEST.json` — including all `phoenix-wild-02` source files, `Cargo.toml`/`Cargo.lock`, `verify_wild02.py`, regenerated splits (`terminal_workload.json` `sha256:5547597b...`, `terminal_witnesses.json` `sha256:196d4c1f...`, `split_manifest.json` `sha256:0c117388...`), final outputs (`REPORT.md` `sha256:e41fdff4...`, `leaderboard.json` `sha256:6176a775...`, `pareto.json` `sha256:fd7fd21e...`, `error_anatomy.json` `sha256:8778ad40...`, `graph_edge_audit.json` `sha256:bec972a5...`), and `target/release/phoenix-wild-02.exe` (`sha256:6c54aba5...`) — match the Run 3 / Step `627` post-Run-3 state byte-for-byte.
- **Unrecoverable Overwritten Records (Preserved Honest Gaps):**  
  - Release binaries compiled in `Run 0` (`task-453`), `Run 1` (`task-470`), and `Run 2` (`task-545`) were overwritten in place by `Run 3` (`task-605`).  
  - Intermediate `leaderboard.json`, `error_anatomy.json`, `frozen_wild02_config.json`, and `edge_verifier_weights.json` from `Run 1` and `Run 2` (as well as `Run 2` `graph_edge_audit.json`/`pareto.json` and `Run 1` `pareto.json` lines `801+`) were overwritten before preservation.  
  - Synchronous `cargo clippy` invocations (`Steps 435, 446, 538, 598`) and failed sync test `Step 365` have transcript logs rather than `tasks/task-*.log` files.
