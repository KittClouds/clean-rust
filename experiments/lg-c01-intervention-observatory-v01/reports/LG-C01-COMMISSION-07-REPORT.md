# Operation Looking Glass — LG-C01 Commission 07 Scientific & Engineering Report

- **Campaign:** `LG-C01` / The Intervention Observatory
- **Commission:** Commission 07 — *The Three Mountains: Evidence, Meaning and Discovery*
- **Expedition Lead:** Kitt | **Chief Engineer:** Maeris | **Scientific Concurrence:** Luz, Pylara, Pyrlar
- **Qualification & Boundaries:** **`HOLD`** (`proposed` research only; no full language-machine qualification, no unrestricted fusion, `AMPHORA-00` remains preserved and excluded).
- **Preservation:** Attempts `a001`–`a023` and retired `CHLADNI`/`AMPHORA` artifacts preserved byte-for-byte; Commission 07 uses attempts `a024`–`a027`.
- **Inherited Chapter XVI Notebook Revisions (`manifests/c07_inherited_records.json`):**
  - `looking-glass-c01-ch16-pylara-vinculum-verdict-v01`: `r-orraenix-0d8a27ca89581fe350770dcb93420514f41b490eb51692280f423637cd3590c4`
  - `looking-glass-c01-ch16-luz-witness-partitions-v01`: `r-orraenix-c6c7af60c8005249c0475d6ffb350b5403c1ced9ca7a83f694e157374d2ffea4`
  - `looking-glass-c01-ch16-prep-pragmatic-signaling-v01`: `r-orraenix-10a50bdc601660761e0e97a7a3ae7066462401d6bf904ba0dc700aaade2ad5bb`
- **Chapter XVI Bundle (`d:\1Download\looking_glass_ch16\lg_ch16`):** Executed all 4 scripts verbatim (`pylara_original.py`, `signaling_repair.py`, `probes.py`, `followup.py`) with **`4/4` exact stdout parity** against saved reference outputs.

---

## 1. Track A · `V5-R1` Grounded Consensus Repair (`attempt a024`) — PASS

Implemented `V5R1ConsensusEngine` (`velari/vinculum_r1.py`) tracking per-claim provenance (`observed`/`restated`/`inferred`/`imagined`), `origin_id`, `sensor_id`, `sensor_calibrated`, and recency (`c07_v5_r1_consensus_receipt.json`, CPU `0.1562 s`). Firewall checks confirmed `ImaginationAsEvidenceError` blocks imagined entries, restated origin cascades stay deduplicated at exact `0.9000` posterior (`vs 0.99999998` naive), and uncalibrated instrument disagreement produces `0` false lexical mutations.

| Population (40 worlds) | `1_NAIVE_CONSENSUS` Acc / Brier | `3_PROVENANCE_AWARE` Acc / Abst | `4_PROVENANCE + CAL_ANCHOR` Acc / Brier |
|---|---:|---:|---:|
| `1_correct_shared_beliefs` | 1.0000 / 0.00015 | 1.0000 / 0.0000 | **1.0000 / 0.00015** |
| `2_shared_delusion_40` | **0.0000** / 0.97576 | 0.0000 / **1.0000** *(0 false mut)* | **1.0000 / 0.00010** *(1 R2 check)* |
| `3_duplicated_evidence_cascade` | 0.8750 / 0.12500 | 0.8750 / 0.0000 | **0.8750 / 0.11000** |
| `4_correlated_shared_sensor_fault` | 0.0000 / 0.97576 | 0.0000 / **1.0000** | **1.0000 / 0.00250** |
| `5_delayed_observations` | 0.0000 / 0.81000 | **1.0000** / 0.0000 | **1.0000 / 0.01000** |
| `6_genuine_physical_law_change` | 0.0000 / 0.81000 | 0.0000 / **1.0000** | **1.0000 / 0.00010** |
| `7_calibrated_vs_uncalibrated_anchor` | 0.0000 / 0.97576 | 0.0000 / **1.0000** | **1.0000 / 0.00250** |

---

## 2. Track B · Chamber 03 Semantic Spectrometer (`attempt a025`) — PASS

Implemented `SemanticSpectrometer` (`substrates/vesper/spectrometer.py`) separating candidate narrowing, adaptive probe discrimination, and mandatory full-signature validation across `N in {256, 1024, 4096}` (`c07_spectrometer_receipt.json`, CPU `4.7812 s`).

### 2.1 Synthetic 16-Response Paired Rare-Twin Ladder (`N = 256, 1024, 4096`)
- **Present-target retrieval:** `2_FIXED_FINGERPRINT_8` leaves rare twins ambiguous (`0.0000` unique, `1.0000` unresolved). With full validation, `1_EXHAUSTIVE`, `3_INDEXED_FINGERPRINT`, `4_RANDOM_WITNESS`, `5_ADAPTIVE_BALANCED_WITNESS`, and `6_GOAL_DIRECTED_WITNESS` all achieve **`1.0000`** (`0` false matches).
- **Computational cost asymmetry (Section 5 non-conflation rule):** At `N = 4096`, **`3_INDEXED_FINGERPRINT`** inspects **`668.0`** bits (`<0.1 ms` on VESPER archive) and `187`–`256` bits on synthetic twins, whereas `5_ADAPTIVE_BALANCED_WITNESS` and `6_GOAL_DIRECTED_WITNESS` inspect **`122,886.2` bits** (synthetic `4096`) and **`155,911.4` bits** (`25.78 ms` on VESPER `4096`) to evaluate split entropy across remaining candidates.
- **Absent-target premature-singleton trap (`64` absent targets per scale):** Unvalidated early greedy stopping produces **`64/64` false matches** at every scale (`256`, `1024`, `4096`); mandatory final validation rejects **`0/64`** false matches.

### 2.2 Actual `VESPER` Archive Controls (`N = 256, 1024, 4096`)
- Across all three archive scales, **`3_INDEXED_FINGERPRINT`** and **`6_GOAL_DIRECTED_WITNESS`** retrieved the exact paraphrase equivalence class (`paraphrase_retrieved_equiv_class: true`), separated homographs differing only at rare context `19` (`homograph_exact_goal302_only: true`), emitted **`UNRESOLVED_AMBIGUOUS`** when rare probe `19` was withheld, and cleanly updated stale signatures (`update_cost_ms ~ 0.0`).
- Contrast: `7_LEXICAL_MATCH_REF` failed paraphrases and homographs (`false`, `37/40` false matches on `N = 4096`).

---

## 3. Track C · Chamber 05 Open Lexicon (`attempt a026`) — PASS

Evaluated unsegmented anonymous character streams (`velari/open_lexicon.py`, `c07_open_lexicon_receipt.json`, CPU `0.8750 s`):

- **Stage C1 — Segmentation (`40` worlds × `20` evals = `800`/cell):**
  - `exhaustive_admissible_mixed` (`n = 4, 16, 64`): **`0` wrong** across all `2,400` predictions (`263`/`524`/`496` exact, preserving `537`/`276`/`304` `UNRESOLVED_AMBIGUOUS` under intrinsic ambiguity), outperforming `fixed_window2_acc` (`0.5387`/`0.5675`/`0.5663`).
  - `prefix_free_prior` (`n = 4, 16, 64`): `731/800` (`n=4`, `0` wrong) -> **`800/800` exact (`0` wrong, `0` unresolved)** at `n=16` and `n=64`.
- **Stage C2 — Active Boundary Clarification (`1,143` ambiguous multi-parse episodes):**
  - **Noiseless (`0` wrong across all budgets):** `outcome_gain` resolved **`462`** (`b=1`), **`856`** (`b=2`, `1.5958` Qs), and **`1,143/1,143`** (`b=8`, `1.9589` Qs), beating `parse_balanced` (`383`/`822`/`1,143`, `2.0157` Qs) and `random` (`134`/`347`/`1,143`, `3.5949` Qs).
  - **Degraded clarification controls (`300` episodes each):** `unavailable_channel` preserved **`300/300` unresolved (`0` wrong)**; `noisy_eta20_3vote` yielded `190` exact / `33` wrong / `77` unresolved at `4.77` Qs; **`misleading_contradiction_guarded`** produced **`263/300` wrong (`37` exact, `0` contradictions caught)** — preserved honestly as an architectural boundary showing consistent adversarial boundaries mimic valid alternative segmentations unless anchored to external consequence probes!
- **Stages C3 & C4 (`40` worlds each):** Unseen synonym for existing op **`40/40` exact**; novel 2-step composite held provisional (`40/40 PROVISIONAL_COMPOSITE_HOLD`); out-of-family operation (`S ^ 7`) emptied candidate set and flagged **`40/40 MODEL_INADEQUATE_EMPTY_CANDIDATES` (`0` silent closest wrong guesses)**.

---

## 4. Shared Witness-Selection & Track D Confirmation (`attempt a027`) — PASS

- **Shared Witness Abstraction (`velari/witness_selector.py`, `60` heterogeneous-cost worlds):** `CANDIDATE_COUNT_BALANCED` spent `10.467` cost (`1.467` probes) splitting nuisance details on expensive `cost=10.0` probes, whereas `CONSEQUENCE_COST_NORMALIZED` achieved `1.000` resolved rate at **`1.000` cost (`1.000` probe)**.
- **Frozen Section 8 Fresh Confirmation (`seed_base=1150000`, `40` worlds/cell, `c07_confirmation_receipt.json`, CPU `0.4375 s`):**
  1. `1_common_source_duplication`: `NAIVE` `0.9999999768` vs `PROVENANCE_AWARE` **`0.9000`**.
  2. `2_shared_sensor_corruption`: `PROV_ONLY` `40/40` abstained vs `PROV + CALIBRATED_ANCHOR` **`40/40`** exact.
  3. `3_absent_archive_targets_N1024`: unvalidated `40/40` FP vs validated **`0/40` FP**.
  4. `4_rare_semantic_twins_N1024`: `fixed8` `0/40` vs validated goal witness **`40/40`**.
  5. `5_ambiguous_seg_complete_vocab`: `40/40` unresolved without boundary -> **`40/40`** resolved with 1 boundary query.
  6. `6_unknown_primitive_meanings`: **`40/40 MODEL_INADEQUATE_EMPTY_CANDIDATES`**, `0` wrong.
  7. `7_incorrect_clarification_negative_control`: **`40/40`** steered to wrong valid parse under consistent adversarial boundaries (negative boundary preserved).

---

## 5. Cumulative Resource Ledger (`a001`–`a027`)

| Scope | Attempt | Cap (h) | CPU (s) | CPU (h) | Peak RSS (GiB) | Min Free RAM (GiB) |
|---|---|---:|---:|---:|---:|---:|
| Inherited Prior (`a001`–`a023`) | `a001`–`a023` | — | — | `2.265183` | — | — |
| Track A: `V5-R1` Consensus | `a024` | 0.150 | 0.1562 s | `0.000043` | 0.0349 | 12.9829 |
| Track B: Ch. 03 Spectrometer | `a025` | 0.300 | 4.7812 s | `0.001328` | 0.0445 | 12.9709 |
| Track C: Ch. 05 Open Lexicon | `a026` | 0.300 | 0.8750 s | `0.000243` | 0.0458 | 12.9141 |
| Track D: Witness & Confirmation | `a027` | 0.100 | 0.4375 s | `0.000122` | 0.0420 | 12.8876 |
| **Commission 07 Total** (`a024`–`a027`) | `a024`–`a027` | **0.850** | **6.2499 s** | **`0.001736`** | **0.0458** | **12.8876** |
| **Cumulative `LG-C01`** (`a001`–`a027`) | `a001`–`a027` | **4.000** | — | **`2.266919`** | **0.0458** | **12.8876** |

- **Remaining Reserve:** **`1.733081 CPU core-hours`** (`>> 0.884817 h` protected minimum reserve). Qualification remains **`HOLD`**.
