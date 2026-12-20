# ABYSS · The Physical Eye · Expedition I

**Campaign:** `abyss-physical-eye-01-v01`  
**Scope:** PE-00 through PE-06, CPU-first synthetic native research  
**Execution authority:** Owner GO, within the supplied expedition contract  
**Scientific qualification:** **HOLD**  
**Scientific collaborator/tag:** Myne · @Kammaria · Abyss / Our Space

## Executive result

The expedition completed bounded synthetic controls and native runs through PE-06. The most useful result is a negative placement frontier and a bounded conditional-topology counterexample:

- On the matched 4,096-object cohort, the SELECT choice was identity placement. Mean page touches were 77.129 on SELECT and 77.165 on STRESS. Every evaluated learned layout increased SELECT and STRESS touches; relocation added 262,144 bytes and 32,768 bytes of placement metadata.
- In a four-world exact policy model, the fixed pairwise-optimal layout cost 10 expected byte-units per task, while joint placement and observation policy cost 8. Both unconditional pairwise-optimal placements missed the joint optimum. This is a bounded mathematical counterexample, not a scalable performance claim.
- All 576 integrated task requests across nine populations had zero mismatches for every applicable route. The runs covered 128, 1,024, 4,096 and 16,384 objects. Warm in-memory timing showed that direct unverified paths cost less than selected-authentication paths, but their integrity contracts differ; these are not like-for-like economic wins.
- Selected-record Merkle proofs passed candidate and independent verification. Unrelated corruption refused whole-payload verification while selected-record proofs remained valid against the pinned generation root. Whole-payload integrity and selected-record authenticity remain separate contracts.
- Actual 4,096-record in-memory repack and mutation retained three generations (786,432 payload bytes), copied 262,144 bytes at each transition, preserved every logical ID, and invalidated predecessor-generation proofs. Independent reconstruction had zero mismatches.
- Original mathematical archive replay is `UNAVAILABLE_EVIDENCE`: the expected 29,131-byte archive was not recovered. The eight requested R02 Notebook revisions were independently read back and their byte lengths and SHA-256 digests matched. Fresh controls are not labeled historical replay.

## Measurement boundary

The host was Windows 11 Pro, AMD Ryzen 7 5800X3D, 16 logical processors, 34,239,672,320 physical memory bytes, Rust/Cargo 1.96.0 and Python 3.13.15. At preflight, available memory was observed at 10,229,579,776 bytes, C: had 77,752,938,496 bytes free, D: had 230,669,332,480 bytes free, and G: had 245,760 bytes free. G: was labeled `GENIG01M_BUILD` and reserved for another campaign, so source stayed on C: and the isolated Cargo target was placed at `D:\abyss-physical-eye-01-target-20261213`.

The admitted bounds are recorded in `PE-03-RESOURCE-ADMISSION-V01.json`: 16,384 objects; 50,000 workload rows; 64 MiB per population file; 16 MiB per fixture; 256 MiB auxiliary state; 100,000 exact search states; 1,000,000 transitions; sampled process-tree working set 1.5 GiB; and one Cargo job. The PowerShell wrapper samples every 250 ms and kills above the threshold. It is not a hard OS memory cap. Two sub-second lifecycle/policy runs were too short for the sampler to observe a nonzero process-tree working set; those readings are unavailable, not zero-memory findings.

Synthetic numerical records were held in memory. Memory mapping was used to read the frozen workload manifests. No physical payload file was subjected to controlled-cold or storage-I/O measurement. No hardware performance counters or energy instrument were admitted. Do not interpret logical byte counts as physical storage traffic, or warm in-memory timing as cold storage performance.

## Inheritance, custody and populations

`PE-01-SOURCE-MANIFEST-V01.json` pins exact revisions and payload hashes for all eight requested R02 Notebook records. The original archive identity expected by the request is 29,131 bytes with SHA-256 `3a9bc3dc4d6b5cdfb18f43de53a6553c936474a42680364136b213da2428a328`. Workspace/profile recovery and the available R02 archive-search path yielded no archive. `PE-D04-HISTORICAL-REPLAY-DISPOSITION-V01.md` records that boundary.

`PE-02-POPULATION-MANIFEST-V01.json` preserves the three original synthetic populations (N=128, 1,024 and 4,096). `PE-02-POPULATION-MANIFEST-V02.json` freezes the same-size 4,096-object DEV_MATCHED, SELECT_MATCHED and STRESS_MATCHED cohorts and scale controls at 128, 1,024, 4,096 and 16,384. DEV_MATCHED alone trained layouts; SELECT_MATCHED chose a frozen layout; STRESS_MATCHED remained evaluation-only. Each population hash is checked at read time. The V02 parent hash matches V01.

## Independent parity and camp receipts

| Camp | Exit and evidence | Result / boundary |
|---|---|---|
| PE-00 · The Survey | Source manifest, V01/V02 population manifests, resource admission and historical replay disposition | Admission passed for bounded synthetic CPU work. Historical archive replay unavailable. No actual archive/embedding source admitted. |
| PE-01 · The Footprint | `PE-18-INDEPENDENT-PARITY-REPORT-V01.json`; Rust `tests/parity.rs` | Python independently checked 768 closure pairs and 17,160 record/block intersections. Rust closure matched a separate fixed-point implementation on 2,080 seed cases with zero mismatches. |
| PE-02 · The Seal | `src/auth.rs`, `src/reference.rs`, `PE-17-INTEGRATED-EXECUTION-RECEIPT-V01.json` | Python exhaustive coalescing parity covered 7,168 subset/price cases. Rust independently matched interval-partition costs on all 7,168 and checked misaligned footprint parity. Selected and multiproof corruption controls passed. |
| PE-03 · The Cartographer | `PE-10-PLACEMENT-ATLAS-V01.json`, Python/Rust parity controls | Exact N=8, capacity-4 partition enumeration covered all 35 partitions. Even/odd parity workloads had identical pair marginals and disjoint sets of four optimal partitions. SELECT chose identity; no prospective layout gain was observed. |
| PE-04 · The Living Landscape | `PE-18-INDEPENDENT-PARITY-REPORT-V01.json`, `PE-12-13-LIFECYCLE-RECEIPT-V01.json` | Python checked 80,325 Merkle frontier identities over 315 balanced hierarchies. Separate size-2 and size-4 optima shared no hierarchy among the frozen 96 workloads; 3 Pareto points remained. Lifecycle mutation/repack passed for the bounded in-memory generations. Concurrent publication, interrupted recovery and storage reclamation were not executed. |
| PE-05 · The Labyrinth | corrected `PE-14-15-16-CONDITIONAL-ATLAS-V02.json`; preserved failed V01 receipt | Six balanced placements were enumerated. Joint cost was 8 versus 10 byte-units fixed; both pairwise optima incurred positive joint regret. Missing lawful continuation now returns `UNRESOLVED_NO_LAWFUL_SUFFICIENT_OBSERVATION`. Exact result is limited to the four-world model. |
| PE-06 · The Reckoning | `PE-17-INTEGRATED-EXECUTION-RECEIPT-V01.json`; Criterion and DHAT evidence | Seven strategy routes, nine populations, 64 requests each, zero applicable output mismatches. Warm-batch median/p95 and cost vectors are retained. Full storage I/O, cold behavior and the Dynamic Eye ranking consumer were unavailable/out of scope. |

The final bounded Rust command `PE-TEST-V01-A010` passed 22 library tests and 13 integration/parity tests with zero failures. The independent hierarchy comparison covered all 65,535 nonempty selections of a 16-leaf tree. All failed compile/test attempts remain in `results/` with stdout, stderr and resource receipts; `PE-ATTEMPT-LEDGER-V01.json` records correction lineage.

## Acquisition, authentication and runtime economics

At N=4,096, the integrated synthetic source occupies 262,144 bytes and the selected 64-request batch requests about 1.0 MiB of logical records. For STRESS_MATCHED, the measured cost vectors were:

| Route | Integrity contract | Requested bytes | Verified bytes | Proof/copy bytes | Warm median / p95 for 64 requests |
|---|---|---:|---:|---:|---:|
| B0 | Whole payload | 16,777,216 | 16,777,216 | 0 | 14.13 / 14.78 ms |
| B1 | None | 997,376 | 0 | 0 | 1.81 / 1.98 ms |
| B2 | None | 1,059,840 | 0 | 0 | 2.75 / 3.22 ms |
| B2G | None | 1,059,840 | 0 | 0 | 2.75 / 2.98 ms |
| B3 | None, identity placement | 1,059,840 | 0 | 0 | 1.84 / 2.20 ms |
| B4 | Selected records | 1,059,840 | 1,059,840 | 1,082,184 | 4.46 / 4.92 ms |
| B4I | Selected records | 1,059,840 | 1,059,840 | 1,333,080 | 5.84 / 6.35 ms |

The B0 and B4 rows provide different integrity guarantees and cannot be compared as equal-contract competitors. B4/B4I both authenticate selected blocks and show shared multiproof economy relative to independent proofs in this fixture; they do not establish whole-payload integrity. B1/B2/B3 make no authenticity claim. Their lower runtimes do not qualify as a win over B4. Construction, placement and relocation remain separate cost territories.

All seven paths returned the same selected output hash on every applicable route. A direct exact scalar path remains the useful no-authentication reference. Gap coalescing increased planning time over direct indexed execution at these in-memory scales; its exact cost optimum is only under the stated serial, constant-bandwidth and fixed-setup assumptions.

Criterion used 10 samples, 200 ms warmup and 200 ms measurement per hot-path case. Median slope estimates were: closure chain N=4,096, 56.04 µs; gap coalescing 1,024 blocks, 4.07 µs; scalar dot product 4,096 terms, 3.62 µs; SIMD-lane dot product 4,096 terms, 2.25 µs; and workload touch 4,096 requests, 62.75 µs. The SIMD lane path was about 1.6× faster in this single admitted host/run; no cross-machine conclusion follows. Criterion's raw samples and estimates are copied to `results/criterion-V01/`.

The combined DHAT profile measured 524,800 allocated bytes over 12,294 allocation blocks, a 507,900-byte sampled heap maximum and zero bytes retained at exit. The profile includes graph/workload construction, closure and page-touch work; it is not a per-organ allocation attribution. Raw profile: `results/PE-ALLOCATION-DHAT-V01.json`.

## Placement, hierarchy and mutation

The matched layout study trained on 1,408 DEV requests. A separate 128-row sample was used for matched-row construction comparisons and 256 local-swap proposals. The SELECT choice was identity (77.129 mean page touches); STRESS identity was 77.165. Natural-budget whole-request order reached 78.619 SELECT touches; matched-row whole-request order 84.148; pairwise natural 106.255; pairwise matched-row 86.151; random 115.367; synthetic semantic order 79.518; and bounded local repair 78.790. Every relocation candidate moved 262,144 bytes and retained 32,768 bytes of order/page mapping. Construction time and relocation time are separate. These results do not justify specialization for this cohort.

For the aligned 16×16 grid with 16 cells per page, row order costs one page per row and 16 per column; column order reverses those costs. Among the five aligned rectangular page tilings whose height×width is 16, equal read/update weights uniquely minimize at 4×4 tiles with four page touches for either direction (total 8). This is an exact result within that tiling class, not an unrestricted partition optimum. The independent control report states the scope.

The lifecycle receipt preserves canonical IDs across generations 1, 2 and 3. A full layout repack moved 262,144 bytes; a single-record mutation rebuilt/copy-accounted another 262,144 bytes. Retaining source, repacked and mutated generations held 786,432 payload bytes. Both predecessor proofs failed under the new generation; the fresh proof passed. Independent logical reconstruction mismatches: zero. This is a bounded in-memory instrument, not crash-safe concurrent publication or storage reclamation evidence.

## Hypothesis crosswalk

| Hypothesis | Disposition | Basis and limit |
|---|---|---|
| H-PE-01 · Acquisition closure | `SUPPORTED_WITHIN_FROZEN_SCOPE` | Dependency closure was explicitly enumerated and independently checked; logical request size alone does not expose shared dependencies. Synthetic graphs only. |
| H-PE-02 · Physical granularity | `PARTIALLY_SUPPORTED` | Costs depend on physical block/page layout; coalescing was exact under its model. It increased warm planning/runtime in tested cases; no real storage traffic was measured. |
| H-PE-03 · Authentication topology | `PARTIALLY_SUPPORTED` | Selected block proofs reduce shared proof siblings and independently verify. Whole-payload integrity remains a distinct global scan contract; measured costs are host/synthetic-bound. |
| H-PE-04 · Workload-induced placement | `NOT_SUPPORTED` | Identity won SELECT and all learned/random layouts were worse on SELECT/STRESS. The synthetic workload family and one cohort do not establish a universal negative. |
| H-PE-05 · Conflicting geometries | `SUPPORTED_WITHIN_FROZEN_SCOPE` | Independent hierarchy-level minima were incompatible; row/column objectives selected different layouts; equal-weight 4×4 tiling minimized the aligned rectangular class. Lifecycle economics remain bounded. |
| H-PE-06 · Conditional topology | `SUPPORTED_WITHIN_FROZEN_SCOPE` | An exact finite-world counterexample shows pairwise co-access optimal layouts can miss the joint placement-policy optimum. One four-world model; no scalable advantage claim. |
| H-PE-07 · Complete economics | `UNRESOLVED` | No positive complete lifecycle frontier was established under a common integrity contract and actual storage economics. Measured host times cannot stand in for physical I/O, maintenance or a production lifetime. |

## Negative-data ledger

| ID | Finding | State |
|---|---|---|
| N01 | SELECT chose identity over learned placement; each tested relocation increased page touches. | Observed adverse result |
| N02 | Uniform requests did not justify learned placement; identity remained lower cost in the matched SELECT result. | Observed within frozen cohort |
| N03 | Pairwise co-access and hyperedge layout methods missed the SELECT winner and carried construction/relocation cost. | Observed |
| N04 | Gap coalescing matched its exact additive-cost optimum but did not beat direct indexing in warm in-memory runtime. | Observed; physical I/O unavailable |
| N05 | Shared/individual proofs cost more CPU than unauthenticated direct reads, which carry weaker integrity guarantees. | Observed; not a like-contract comparison |
| N06 | Whole-payload hashing needs the full payload; unrelated corruption invalidates that contract while selected proofs can remain valid. | Observed, distinct contracts |
| N07 | Shifted priors changed the optimal conditional layout; the stale fixed layout had 2 byte-units expected regret. | Observed in finite toy model |
| N08 | Runtime adaptive selection took longer than compiled policy execution in the small model; construction/runtime are separate. | Observed, host/toy scope |
| N09 | A missing lawful observation originally surfaced as a masked overflow; correction now returns explicit unresolved. | Failed attempt preserved; corrected behavior verified |
| N10 | Original historical archive, real archive workload, cold storage, counters, energy, crash recovery, concurrent publication and reclamation were not available/executed. | Unperformed or unavailable, not negative findings |
| N11 | An early independent hierarchy-control implementation used incorrect parent-child links; its output was preserved, corrected, then 80,325 checks passed. | Failed reference attempt preserved |
| N12 | Several early Rust test/compile attempts failed on fixture, type and arithmetic-test issues; all logs are preserved and correction lineage is indexed. | Failed engineering attempts preserved |

## Computational organ disposition

| Organ | Disposition |
|---|---|
| `AcquisitionClosureCompiler` | Exact mathematical primitive; bounded native candidate, parity passed |
| `BlockFootprintLedger` | Exact mathematical primitive; misalignment/straddling parity passed |
| `GapCoalescer` | Exact under additive serial setup/transfer contract; adverse native runtime in measured memory cases |
| `PhysicalCostEnvelope` | Reference componentwise Pareto representation; incompatible units remain separate |
| `AuthenticationAperture` | Evaluated native candidate; selected-record contract only, whole payload remains separate |
| `AcquisitionHypergraph` | Workload representation reference; exact construction limited to small scope, heuristic candidate adverse |
| `PlacementCompiler` | Evaluated candidate family; identity is terminal winner in frozen cohort |
| `MultiScalePlacementAtlas` | Limited mathematical mechanism; hierarchy frontier parity passed, small Pareto example |
| `AuthenticationFootprintLedger` | Evaluated via B4/B4I proof byte ledgers; no whole-payload proof shortcut |
| `PlacementSurvivalLedger` | Limited in-memory drift/migration receipt; no crash or concurrent publication guarantees |
| `ConditionalAcquisitionGraph` | Exact bounded finite-world reference; four-world counterexample only |
| `JointPlacementPolicyOracle` | Exact bounded oracle; 6 placements, 3-state policy instances, not scalable |
| `DevelopmentalPolicyCompiler` | Limited candidate; compiled fixed-policy runtime measured, construction charged separately |
| `PhysicalObservationSelector` | Limited adaptive candidate; lawful-prefix behavior passed; slower than compiled in tiny model |
| `PhysicalExecutionTraceLedger` | Evaluated synthetic execution receipts; no production authority or physical storage trace |

## Terminal questions and stop

Reducing selected information lowers complete work only when acquisition dependencies, block expansion, setup, verification and result delivery remain below the direct route. Small logical selections can still touch nearly every page; the N=4,096 layout study reached 77 pages on average under identity.

Stable workload-induced topology did not save page touches in the frozen matched cohort. No benefit survived because none appeared on SELECT. No physical storage or production workload was measured.

Authenticated local acquisition may be an alternative only for a selected-record integrity contract with a trusted, generation-pinned root. It is not a substitute for current whole-payload integrity. Shared multiproofs had a smaller evidence footprint than separate proofs in the tested selection, but both added verification work.

Conditional path information can change optimal placement and observation policy jointly in an exact finite model. Unconditional pairwise co-access does not encode enough information to recover the joint optimum in the counterexample. Whether that effect amortizes at scale remains unresolved.

Expensive developmental planning can be shifted to a compiled policy, but construction must be charged. On this tiny model, compiled execution was faster than adaptive runtime selection; no scalable transfer is claimed. The only machine-specific performance comparison is the local SIMD result.

The atlas preserves exact controls, identity placement, direct execution and shared authentication as reference options. Do not promote any organ, qualify the science, integrate production systems, access protected data or begin a successor expedition under this GO. Stop after PE-06 for independent scientific review. Qualification remains **HOLD**.
