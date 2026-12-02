# GEN-V4-SCALE-S0: state anatomy, liveness and metrology (findings)

**Status:** S0 complete within its evidence scope. Stop for Scientist 1 and Scientist 2 review. No implementation was started. S1 and S2 were not started.
**Authority:** research findings only. None of them grants implementation, promotion or production authority.
**Scope:** cap-32 reference (FOB), R23 (60 queries, 200 documents, titled), SCALE-DEV 10K mixed and ubiquitous (200 queries each, groups 8). SCALE 1K and the 100K timed regimes, S01, LONGPROSE, the full density and width matrix and the 1M regime were not run in S0. These gaps are listed in §8.

## 1. Headline findings

1. **The timing residual is an input difference, not a defect in the counters or the scheduler.** The R23 timing harness indexed documents with empty titles. The correctness verifier used the titles. Restoring the titles reproduces the verifier counts exactly, and the timing protocol replica reproduces the historical timing counts exactly on the title-stripped input (S0-A, 59 of 59 queries, all arms).
2. **The R23 latency results describe the title-stripped index.** Exactness and correctness results describe the titled corpus. Any R23 latency statement must name the index it used.
3. **Winner state is 93.6 % of the per-query workspace but only 16.8 % of total retained allocation at 100K.** At 100K the index retains 249.84 MB, the workspace 54.72 MB and the winner payload 51.20 MB (FOB record and S0 measurement). The index is 82.0 % of the total. The S0 measurement concerns the workspace only.
4. **The workspace memory is reproduced by direct allocation.** `DenseScratch::with_capacity(100000)` requests exactly 54,721,256 bytes under a counting allocator, equal to the sum of capacity times element size (difference 0).
5. **Winner state is written once per occupied slot in practice.** Winner writes divided by occupied slots is 1.005 on R23, 1.000 on SCALE mixed and 1.000 on SCALE ubiquitous. Replacements are rare: 179 on R23, 4 on SCALE mixed, 0 on SCALE ubiquitous. Equal-impact ties occurred 0 times.
6. **The additive path is not exercised by these regimes.** Additive groups: 0 in all three regimes. Any ordinal representation must therefore be fail-closed for additive groups, and the fallback is untested.
7. **Singleton groups carry most posting work.** Singleton share by group count: 0.39 (R23), 0.94 (SCALE mixed), 1.00 (SCALE ubiquitous). Share by posting work: 0.75, 1.00, 1.00.
8. **Touched fraction is high, so touched-only storage gives little saving here.** Touched fraction `T/N`: 0.87 (R23), 0.84 (SCALE mixed), 1.00 (SCALE ubiquitous).
9. **Acquisition retention is low on the scale regimes.** `A/E`: 1.00 (R23, cap not binding), 0.12 (SCALE mixed), 0.02 (SCALE ubiquitous).
10. **Posting lists are strictly increasing and unique** in every family and regime tested (0 violations).

## 2. Track results

### S0-A: measurement integrity: `TIMING_RESIDUAL_RECONCILED`

| Arm | Correctness (titled) | Timing (historical) | Residual | Cause |
|---|---:|---:|---:|---|
| A0 | 590 | 590 | 0 | none (depth 10 caps the count at 10 per query) |
| A1 | 1,414 | 1,401 | 13 | title input |
| A2 | 3,268 | 3,017 | 251 | title input |
| A3 | 1,452 | 1,466 | −14 | title input |
| A4 | 2,522 | 2,403 | 119 | title input |

Checks: observation and persistence (fresh versus persistent workspace) produce identical per-query results. The counter identities hold per query. The timing protocol replica reproduces the historical counts exactly on the title-stripped input. The correctness replica reproduces the verifier counts exactly on the titled input.

Artifacts: `V4_SCALE_S0_TIMING_IDENTITY_V01.json`, `V4_SCALE_S0_TIMING_RECONCILIATION_V01.json`, `V4_SCALE_S0_TIMING_PER_QUERY_V01.json`, `V4_SCALE_S0_TIMING_FINDINGS_V01.md`.

### S0-B: state anatomy and liveness: `STATE_ANATOMY_CHARACTERIZED`, `STATE_LIFETIME_CHARACTERIZED`

- Layouts, measured: `WinnerKind` 8 B (align 4); `DensePos` 8 B; `DensePosting` 8 B; `GroupItems` 136 B; `StageTelemetry` 512 B (ABI preserved); `DenseScratch` descriptor 6,288 B; `QueryWorkspace` 6,360 B.
- Per-document state: 35 B scalars plus 16 B × G winner payload, so 547 B per document at G = 32 [M, D].
- Winner writes occur only in the posting-traversal loop of `search_into_impl`. The group-local reset is a `fill` over the active group width `g`, not `G`.
- Winner reads occur after acquisition: `min_df_ratio` and entropy helpers (acquisition candidate construction), `tier2_backfill`, structural scoring and ordering, menu selection, packing, V3 delivery, and diagnostic extraction. Winner state is therefore not dead after structural scoring.
- Full per-variable table: `V4_SCALE_S0_STATE_LIVENESS_V01.json`; sites: `V4_SCALE_S0_STATE_SITES_V01.json` (585 sites, heuristic access classes, brace-depth scoping).

Method caveat: liveness is from a lexical scan with a documented stage mapping. Method-call and macro writes are detected by a mutator list. The site list is in the artifact for audit.

### S0-C: physical coordinates: `PHYSICAL_WORKLOAD_CHARACTERIZED` (partial regime coverage)

| Quantity (A2, exhaustive) | R23 | SCALE 10K mixed | SCALE 10K ubiquitous |
|---|---:|---:|---:|
| `T/N` (touched fraction) | 0.874 | 0.843 | 1.000 |
| `H/(T·g)` (occupied-slot fraction, active rows) | 0.183 | 0.258 | 0.672 |
| `W/P` (winner update rate) | 0.891 | 1.000 | 1.000 |
| `W/H` (updates per occupied slot) | 1.005 | 1.000 | 1.000 |
| `A/E` (acquisition retention) | 1.000 | 0.119 | 0.023 |
| `R/A` (structural fraction, exhaustive) | 1.000 | 1.000 | 1.000 |
| `F/R` (structural filter rate) | 0 (by construction) | 0 | 0 |
| active `g` (min, max, mean) | 7, 28, 18.8 | (see artifact) | (see artifact) |

The depth-limited arms have `R/A` equal to `10/A` (A0) and `24/A` (A1), with `R/A = 0.18` on R23 for A0 (see artifact).

Expansion histogram (R23, A2): `m = 0` 89 groups, `m = 1` 436, `m = 2` 549, `m = 3` 37, none above 3. SCALE mixed: `m = 1` 1,503, `m = 2` 93, `m = 3` 4. SCALE ubiquitous: `m = 1` 1,600 (all singleton).

Groups with zero configured expansions (`m = 0`) exist only on R23. Corpus-visible and contributing multiplicities are not separated by this probe. That is a limitation.

Retained-state growth (`s0c_highwater.json`, no shrink policy): R23 buffers do not grow (touched capacity 200, pool capacity 256). SCALE 10K mixed grows touched capacity 8,192 → 16,384 and pool candidate capacity 2,048 → 4,096 over 40 queries. SCALE ubiquitous grows pool candidate capacity to 16,384. Growth is by doubling, on demand, and is not reclaimed.

Behavioural parity of the instrument: observed and unobserved runs produce identical identities and score bits for every query and arm. The counters are measurement-only.

Artifacts: `V4_SCALE_S0_PHYSICAL_COORDINATES_V01.json`, `V4_SCALE_S0_EXPANSION_HISTOGRAM_V01.json`, `V4_SCALE_S0_HIGH_WATER_V01.json` (see §8: the high-water artifact name is the raw file `raw/s0c_highwater.json`; a summary artifact is not separately produced).

### S0-D: sub-stage metrology: `STAGE_METROLOGY` **not** established

- Two-stage split from the historical clean timing: acquisition versus menu-and-pack (difference of p50s). On R23 menu-and-pack is 25 % of A2 p50 (noisy; derived). On SCALE it is within noise (about 0 %).
- Acquisition sub-stages (posting traversal, accumulation, eligibility, structural scoring, sort) were **not measured**. They need new timers in the search core.
- Instrumentation overhead: **NOT_MEASURED**. Behavioural parity was verified; timing overhead was not.
- Hardware counters: **NOT_MEASURED**. Hardware context recorded: AMD Ryzen 7 5800X3D, 96 MiB L3, 512 KiB L2 per core (OS-reported total 4 MiB), 32 GB RAM.
- Per-candidate slopes (descriptive, from p50 differences): R23 0.87 to 1.21 µs per structural evaluation; SCALE mixed −0.09 to 1.24; SCALE ubiquitous 1.51 to 1.76. These are not a fitted cost model.
- Cold first query: 75 to 125 µs on R23 and 1.4 to 1.6 ms on SCALE, including first touch of the winner arrays. Method: fresh workspace created before timing; first query timed.

Disposition: `HARDWARE_ATTRIBUTION_UNRESOLVED`. `STAGE_METROLOGY_ESTABLISHED` is **not** claimed.

### S0-E: realization proofs: design only

- **O1 (ordinal encoding):** proved for non-additive groups, with a fail-closed fallback. Winner bytes fall from 16 B to 5 B per slot. At 100K and G = 32 the workspace falls from 54.7 MB to 19.5 MB (derived). Computational effect not measured. Open: exceptional values, mixed groups in real corpora, group-table lifetime through every consumer.
- **W1 (active width):** saves 11.7 % at g = 28 only if capacity is set to the workload maximum (derived). Requires a supported-width contract.
- **W2, W3 (touched-only):** little or no saving in the tested regimes (T/N ≥ 0.84). Low yield.
- **O2 (late materialization):** exact under the sorted-unique posting lemma. Cost unmeasured.
- **GAM-Exact:** does not reduce persistent winner state alone, because later stages read earlier groups' winners. GAM-SingleAdd excluded.
- **Singleton fast path:** proof conditions in §5.2 of the proofs. Cost unmeasured. Not free: first-touch resets remain.
- **Min-df fold:** conditions stated; storage 4 B per document; no implementation.
- **Q1/Q2 (bounded selection):** proved for a strict total order over distinct document ids. Open: full-inventory metadata, and a separate contract for ranks beyond `K_A`. Sort share unmeasured.
- **Windowed traversal:** per-document update order preserved (proved). Open: Tier-2 two-stream reduction and the `rev_max` pre-pass. Window residency unmeasured.

Artifacts: `V4_SCALE_S0_REALIZATION_PROOFS_V01.md`, `V4_SCALE_S0_REALIZATION_CONTRACTS_V01.json`, `V4_SCALE_S0_WINDOW_MEMORY_MODEL_V01.json`, `V4_SCALE_S0_OBSERVATION_CONTRACT_V01.md`.

## 3. Opportunity matrix (summary)

Full matrix: `V4_SCALE_S0_OPPORTUNITY_MATRIX_V01.json`. Ranking is by evidence, not by projected memory.

| Mechanism | Feasibility | Proof status | Exploration | Qualification |
|---|---|---|---|---|
| O1 ordinal | feasible, fail-closed | non-additive proved | mechanism characterized | NOT TESTED |
| W1 active width | feasible as capacity | layout equivalence | mechanism characterized | NOT TESTED |
| W2 touched-only | feasible; low yield in tested regimes | layout equivalence | characterized (negative in tested regimes) | NOT TESTED |
| W3 combined | inherits W1 and W2 | composed | preliminary | NOT TESTED |
| O2 late materialization | feasible with lookup | sorted-unique lemma | preliminary | NOT TESTED |
| GAM-Exact | feasible; no state reduction alone | same update sequence | preliminary | NOT TESTED |
| Singleton path | feasible under conditions | open branches | characterized (coverage) | NOT TESTED |
| Min-df fold | feasible | conditions stated | preliminary | NOT TESTED |
| Q1 partial selection | feasible | strict-order proved; open metadata | preliminary | NOT TESTED |
| Q2 bounded heap | feasible | as Q1 | preliminary | NOT TESTED |
| Windowed traversal | feasible in principle | per-document order proved; Tier-2 open | preliminary | NOT TESTED |
| Future lossless index | not assessed | not attempted | unexplored | NOT TESTED |

**Qualification is `NOT TESTED` for every mechanism.** No mechanism was qualified or failed in S0. Exploration status does not imply qualification.

## 4. Verification

- Golden parity (S0 tree build): 7,120 checked, 0 mismatches.
- Unit and gate tests (S0 tree): lib 31, acq gates 11, entropy gates 5, historical parity 1, V3 math gates 6, all passed. The historical 7,200/7,200 assertion count was not recounted.
- Observation parity: observed and unobserved runs identical on R23, all arms, 59 of 59 queries.
- Cross-tree: S0 snapshot digests equal the V4-01B verifier snapshots (score bits) on R23, all arms, 59 of 59 queries.
- Canonical `gen-engine/` unchanged: aggregate `d206894787…`, 25 files.
- Firewall: original `gate4/`, G0-T2, sealed populations, custody and credential material not opened. R23 (exposed frozen set) and synthetic generators used.

## 5. Corrections to earlier records

- The V01 Camp II audit stated that no retained-byte measurement existed. That was corrected in V02 (FOB record). The S0 workspace measurement now reproduces the FOB workspace figure directly.
- The earlier camp II statement that the timing residual was unexplained is superseded by S0-A (INPUT_DIFFERENCE). **Historical ledger footnote:** the Camp II audit V01 note `research:note:genesis-camp-ii-audit:v01:20261201T080000Z` is not overwritten; this finding supersedes its residual statement.
- Earlier "resource dominance" statements apply inside the workspace (winner payload is 93.6 % of it). At total retained allocation the index dominates (82.0 %).

## 6. Limitations

- Work-count regimes: R23 (titled), SCALE 10K mixed and ubiquitous (groups 8). No 1K, no 100K counted regime, no S01 run in S0.
- Latency: not re-measured in S0. Stage costs are historical, descriptive, single-host.
- Liveness: lexical scan; access classes heuristic; stage mapping documented.
- Expansion multiplicity: configured counts only.
- Window residency and hardware counters: not measured.

## 7. Terminal dispositions (directive §13)

| Disposition | Applies? | Basis |
|---|---|---|
| `STATE_ANATOMY_CHARACTERIZED` | yes | layouts, allocation, decomposition |
| `STATE_LIFETIME_CHARACTERIZED` | yes | liveness table and dependency graph (lexical scan) |
| `PHYSICAL_WORKLOAD_CHARACTERIZED` | yes, partial | three regimes, not the full matrix |
| `TIMING_RESIDUAL_RECONCILED` | yes | S0-A |
| `TIMING_RESIDUAL_PARTIAL` | no | |
| `TIMING_RESIDUAL_UNRESOLVED` | no | |
| `STAGE_METROLOGY_ESTABLISHED` | **no** | two-stage split only |
| `HARDWARE_ATTRIBUTION_UNRESOLVED` | yes | counters NOT_MEASURED |
| `ORDINAL_ENCODING_OPPORTUNITY_IDENTIFIED` | yes | proved for non-additive groups; fail-closed |
| `TEMPORAL_COMPRESSION_OPPORTUNITY_IDENTIFIED` | **no** | no independent temporal mechanism identified beyond winner liveness, which is not dead until packing |
| `BOUNDED_SELECTION_OPPORTUNITY_IDENTIFIED` | yes, candidate | `A/E` measured; sort cost not measured |
| `WINDOWED_REALIZATION_OPPORTUNITY_IDENTIFIED` | **no** | per-document order proved; Tier-2 and residency open; not yet a favourable opportunity |
| `OBSERVATION_CONTRACT_UNRESOLVED` | yes | §4 of the observation contract |
| `RESOURCE_LIMIT_IDENTIFIED` | yes | K_A = 150; g ≤ 28 observed (cap 32); 100K timed and 1M not run |
| `READY_FOR_S1_S2_SCIENTIFIC_REVIEW` | yes | stop point |

## 8. Gaps, not done

- Not run: S01 battery, LONGPROSE under the counters, 1K and 100K regimes (counts and timing), rare and moderate densities, the supported-width matrix beyond the synthetic queries, the 1M regime (analytical only), R23 timing re-run.
- Not measured: sub-stage time, instrumentation overhead, hardware counters, window residency.
- Not counted: the historical 7,200/7,200 parity assertion count.
- The high-water probe output is the raw file `raw/s0c_highwater.json`. A separate `V4_SCALE_S0_HIGH_WATER_V01.json` summary was not produced; the raw file is the artifact.
- The `V4_SCALE_S0_MEMORY_ACCOUNTING_V01.json` and `V4_SCALE_S0_ANATOMY_V01.json` are produced by `s0b_build_anatomy.py`.
- `V4_SCALE_S0_STATE_DEPENDENCY_GRAPH_V01.json` is produced.

## 9. Artifacts

Output directory: `experiments/genesis-gen-04/gen-engine/gen-v4-scale-s0/`. Raw measurements in `raw/`. Diagnostic patch in `diagnostics/`. Scripts reproduce the JSON artifacts. Receipt: `V4_SCALE_S0_RECEIPT_V01.json`. Source manifest: `V4_SCALE_S0_SOURCE_MANIFEST_V01.json`. Verification: `V4_SCALE_S0_VERIFICATION_V01.json`. Next-flight proposal: `V4_SCALE_S0_NEXT_FLIGHT_PROPOSAL_V01.md`.
