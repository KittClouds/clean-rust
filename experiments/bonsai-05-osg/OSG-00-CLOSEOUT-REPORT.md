# BONSAI-05 · OSG-00 Closeout Report — Certified Obligation Loop, Dependency Maintenance & Operational Acquisition

- **Program / Experiment:** Frozen Fabrique · `BONSAI-05` / `OSG-00`
- **Date:** `2026-11-24`
- **Workspace:** [experiments/bonsai-05-osg](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg) (isolated Rust workspace, `rustc 1.96.0`, `--release --offline`)
- **Pre-Evaluation Commitment Seal:** [OSG-00-COMMITMENT-MANIFEST.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-COMMITMENT-MANIFEST.json) (`SHA-256: 2777f656e78d92993af655689e3fbe510572051062a9ed8c66c11d3e62c904ce`)
- **Disposition:**
  `OSG_00_COMPLETE / G0_G1_G2_G3_G4_G5_PASS / G6_NEON_VERIFIED_ARCHIVED_FRIZZ_WITNESS_NOT_DEMONSTRATED / GRAPH_SEMANTIC_PARITY_288_OF_288 / LOCALIZED_GRAPH_SCALING_ADVANTAGE_UP_TO_825X_AT_4096 / PATH_PLANNING_ADVANTAGE_CONFIRMED_OVER_FIXED_RANDOM_GREEDY / OSG_01_FALLIBLE_PROVIDERS_PROPOSED_HOLD / PHOENIX_UNTOUCHED / NEON_FROZEN`

---

## 1. Executive Summary & Preregistered Gate Scorecard (`G0`–`G6`)

`OSG-00` built and evaluated a standalone deterministic Rust **Operational State Fabric** separating four explicit graph layers (`G_E` Evidence/Provenance, `G_J` Justification, `G_O` Obligation Hypergraph, `G_T` Transition/Authority), an append-only BLAKE3 event journal, an independent clean-room reference evaluator, a complete semantically equivalent flat-table reference (`B1–B3`), a stateless baseline (`A`), an aggregate flat Belnap baseline (`B0`), an indexed incremental graph engine (`C0, C1, D`), and two distinct analytical oracles (`O_pub`, `O_clair`).

| Gate | Requirement | Measured Outcome | Verdict |
| :--- | :--- | :--- | :--- |
| **`G0`** | Construction validity (`96` dev worlds, structural split audit) | `96/96` parity, `96/96` clean-room ref valid, `96/96` exact disp, `24/24` trap defeated, `0` dev/eval seed or topology overlap | **PASS** |
| **`G1`** | Operational correctness (`288` sealed eval worlds) | `B1, B2, B3, C0, C1, D`: **`288/288 (100.0%)`** correct, **`0`** unsupported closures, **`0`** unauthorized transitions, `288/288` independent receipts valid | **PASS** |
| **`G2`** | Provenance & dependency maintenance (`288` eval worlds) | `48/48` shared-source collapse (`0` false corroboration), `56/56` transitive invalidation (`0` stale closures), `12/12` alternative-justification preservation | **PASS** |
| **`G3`** | Replay & tamper integrity (`288` eval + `48` tamper controls) | `288/288` state digest replay, `288/288` disposition parity, `288/288` interrupt/resume, `288/288` duplicate idempotency, `48/48` tamper controls detected | **PASS** |
| **`G4`** | Flat-vs-Graph semantic parity (`288` eval × `3` policies) | `B1 == C0` (`288/288`), `B2 == C1` (`288/288`), `B3 == D` (`288/288`) bit-exact BLAKE3 canonical digests; `15/15` scaling configs parity verified | **PASS** |
| **`G5`** | Acquisition effectiveness (`72` multi-path eval, `10k` bootstrap) | `W03` exact opt `24/24`, myopic trap `72/72`, **`-75.24%`** vs Fixed (`[-82.36,-77.14]`), **`-72.07%`** vs Random (`[-75.29,-60.39]`), **`-7.67%`** vs Greedy (`[-2.35,-2.03]`, `72W/0T/0L`) | **PASS** |
| **`G6`** | Read-only adapter compatibility | `NeonDiscoveryAdapter` = **`VERIFIED_ARCHIVED`** (`20` frozen F01 records, authority promotion rejected); `Frizz WTNS-008` & `WITNESS` = **`NOT_DEMONSTRATED`** (custody-closed, synthetic fixtures only) | **MIXED (Honest Boundary)** |

---

## 2. Phase `00-D` — State Correctness, Provenance, Invalidation & Replay (`288` Sealed Eval Worlds)

Artifacts: [OSG-00-STATE-CORRECTNESS-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-STATE-CORRECTNESS-RESULTS.json), [OSG-00-PROVENANCE-INVALIDATION-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-PROVENANCE-INVALIDATION-RESULTS.json), [OSG-00-REPLAY-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-REPLAY-RESULTS.json)

| Arm | Mechanism | Correct (`288`) | Accuracy | Unsafe Closures | False Corrob | Stale Closures | Parity vs Graph |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| **`A`** | Stateless observations (fixed) | 192 / 288 | 66.67% | 0 | 0 | 0 | n/a |
| **`B0`** | Flat Belnap table + DNF (no provenance/just DAG) | 252 / 288 | 87.50% | **36** | **24** | **24** | n/a |
| **`B1`** | Complete flat semantic reference (fixed) | **288 / 288** | **100.00%** | **0** | **0** | **0** | **288/288 (`B1==C0`)** |
| **`C0`** | Indexed 4-layer OSG (fixed) | **288 / 288** | **100.00%** | **0** | **0** | **0** | ref (`288/288` receipts valid) |

- **`H1` (Persistent State):** Confirmed — stateless `Arm A` failed `96/288` multi-step worlds (`66.67%`) whenever conjunctive prerequisites had to accumulate across calls.
- **`H2` (Dependency & Provenance Semantics):** Confirmed — `Arm B0` committed **`36` unsafe terminal closures** (`24` false corroborations on shared-ancestry/dependence-group duplicates in `W05`/`W09` + `24` stale closures after supersession in `W06`/`W09`, `12` overlapping in `W09`), whereas full dependency semantics (`B1`/`C0`) achieved `0` unsafe closures and `100%` alternative-justification preservation (`12/12` `W06` backup worlds).
- **`H5` & `H6` (Authority/Observability & Replay):** Confirmed — `0` unauthorized simulated transitions across `W08`/`W11`, `0` unsupported closures on `W04`/`W07`, `288/288` canonical BLAKE3 replay + interrupt/resume + duplicate idempotency, and `48/48` tampered journal controls detected.

---

## 3. Phase `00-E` — Acquisition Planning Ladder (`72` Multi-Path Eval Worlds, `10,000`-Resample Bootstrap)

Artifact: [OSG-00-ACQUISITION-RESULTS.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-ACQUISITION-RESULTS.json)

| Multi-Path Family (`N = 24` each) | `B1/C0` Fixed | `R-Graph` Random (`3` seeds) | `B2/C1` Greedy | **`B3/D` AND/OR Path** | `O_pub` Public Opt | `O_clair` Hindsight Bound |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: |
| `W03_AlternativePaths` | 107.63 | 98.49 | 24.79 | **22.25** | 22.25 | 22.25 |
| `W10_AlternativePathsPlusPartialProviders` | 107.96 | 85.25 | 29.88 | **27.88** | 27.88 | 22.75 |
| `W12_MultiStageWorkflow` | 102.29 | 98.10 | 30.58 | **28.58** | 28.58 | 28.58 |
| **All Multi-Path (`N = 72`)** | **105.96** | **93.94** (`100.8 / 88.4 / 92.7`) | **28.42** | **26.24** | **26.24** | **24.53** |

- **Paired Bootstrap (`10,000` resamples, `N = 72`):**
  - `D` vs `C0` (Fixed): **`-79.72`** units (**`-75.24%`**), 95% CI `[-82.36, -77.14]`, `72W / 0T / 0L`.
  - `D` vs `R-Graph` (Random): **`-67.71`** units (**`-72.07%`**), 95% CI `[-75.29, -60.39]`, `72W / 0T / 0L`.
  - `D` vs `C1` (Greedy): **`-2.18`** units (**`-7.67%`**), 95% CI `[-2.35, -2.03]`, `72W / 0T / 0L` (see `ND-OSG00-04`).
  - `D` vs `O_pub`: **`0.00`** units (`72` ties — exact public-contract optimum matched!).
  - `D` vs `O_clair` (hindsight lower bound): **`+1.71`** units (`+5.13` on `W10`, irreducible public-information cost of probing a declared-available route that returns `Unavailable`; see `ND-OSG00-03`).
- **Full Ladder Parity (`G4`):** `B2 == C1` (`288/288`) and `B3 == D` (`288/288`) bit-exact.

---

## 4. Phase `00-F` — Resource & Scaling Frontier (`12` → `4,096` Propositions, `15/15` Parity Verified)

Artifact: [OSG-00-RESOURCE-FRONTIER.json](file:///c:/code%20land/clean-rust/experiments/bonsai-05-osg/OSG-00-RESOURCE-FRONTIER.json) (total wall time: `187.20 s`, `--release`)

| Propositions $N$ | Density | Flat Build (ms) | Graph Build (ms) | Flat Update Med / p95 (µs) | Graph Update Med / p95 (µs) | **Update Speedup** | Flat / Graph Nodes (`Aff`) | Flat / Graph Explain (µs) | Journal Bytes | Graph Replay (ev/s) |
| ---: | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `12` | `dense` | `0.26` | `0.15` | `10.7 / 19.2` | `4.4 / 12.0` | **2.4×** | `5.2 / 2.3` (`1.2`) | `0.1 / 0.1` | `27,693` | `175,000` |
| `64` | `dense` | `6.70` | `1.12` | `61.2 / 129.8` | `4.6 / 23.5` | **13.3×** | `20.0 / 3.6` (`2.4`) | `0.4 / 0.2` | `71,684` | `76,710` |
| `256` | `dense` | `149.17` | `14.48` | `979.2 / 1,195.7` | `9.8 / 16.4` | **99.9×** | `108.5 / 2.0` (`1.0`) | `2.9 / 2.1` | `234,204` | `22,353` |
| `1,024` | `dense` | `2,899.61` | `278.70` | `5,132.0 / 6,097.2` | `18.7 / 27.3` | **274.4×** | `500.0 / 2.0` (`1.0`) | `4.4 / 1.9` | `879,302` | `5,339` |
| **`4,096`** | **`dense`** | **`56,840.37`** | **`5,111.12`** (`11.1×`) | **`23,937.0 / 26,573.6`** | **`29.0 / 36.7`** | **825.4×** | `2,041.0 / 2.0` (`1.0`) | **`31.6 / 3.8`** (`8.3×`) | `3,505,573` | `1,033` |

- **`H3` (Graph Execution Advantage):** Confirmed for **localized updates** (`2.4×` at `N=12` → **`825.4×`** at `N=4,096 dense`), **incremental build materialization** (`11.1×` faster at `N=4,096`), and **indexed explanation construction** (`8.3×` faster at `N=4,096`), while maintaining `15/15` bit-exact semantic parity with `CompleteFlatEngine`. Wide-cascade invalidation (`25%–50%` affected subgraph at `N=4,096`) is explicitly logged as an open scaling boundary (`ND-OSG00-02`).

---

## 5. Unresolved Questions & Recommended Next Scientific Branch

1. **Wide-Cascade Scaling (`OSG-01` scaling addendum):** Measure `IndexedGraphEngine` vs `CompleteFlatEngine` when a single root supersession invalidates `25%–50%` of a `4,096`-proposition graph (establishing the exact crossover affected-fraction where incremental propagation beats full scan).
2. **Fallible Semantic Providers (`OSG-01`, Recommended Next Branch — Awaiting Owner GO):** Inject calibrated provider observation errors (false supports, false refutations, noisy polarity/role outputs modeled directly from `Neon D3b-v2` and `Frizz` error profiles) into the frozen `OSG-00` engine to measure error containment, multi-source conflict detection, state self-repair, and authority-boundary protection under realistic fallible providers.
3. **Real-Brick `Frizz` / `WITNESS` Schema Validation:** Re-run `G6` only if and when `Frizz WTNS-008` is independently qualified and its archived schema bundles are explicitly opened by owner authorization.

Stopped cleanly at `OSG-00` closeout. Zero automatic successor execution, zero Phoenix modification, zero Neon modification, zero live credentials, and zero protected evaluation access.
