# ABYSS Structural Atlas · GF-02 · v01

**Decision:** execution complete through II-05; **scientific qualification: HOLD**. Owner authority was GF-02 only. No GF-03, semantic encoder, sealed holdout, or production integration was run.

## Expedition summary

All six camps completed to their authorized computational scope. The evaluation uses V02, a fresh, disjointly identified frozen DEV / SELECT / STRESS population. The preserved V01 generator output remains a failed population control because its `zero_weight_tree` branch accidentally emitted only positive weights. V02 corrected that fixture and supersedes V01 for evaluation; it does not erase V01.

| Role | Fixtures | Objects | Typed relations | Fixture bytes |
|---|---|---|---|---|
| DEV | 39 | 117,248 | 230,814 | 3,703,008 |
| SELECT | 35 | 121,216 | 483,543 | 7,745,648 |
| STRESS | 31 | 158,464 | 4,749,659 | 76,002,480 |

Total: **105 fixtures, 396,928 objects, 5,464,016 typed relations**. Sizes include 128, 1,024, 4,096 and 16,384 objects where admitted by the frozen design. Population identity and per-fixture hashes are in [the V02 population manifest](../results/gf02/POPULATION-MANIFEST-GF02-V02.json).

## Camp disposition

| Camp | Work completed | Disposition |
|---|---|---|
| II-00 · Descent | Pinned exact Notebook sources, reconciled GF-01, froze new populations, ran the GF-01 regression, and enforced resource admission. | Complete; V01 population defect preserved and superseded by V02. |
| II-01 · The Forest | CSR BFS and batched traversal, topological filtering, rooted forest ancestry/LCA, integer interval and polynomial ancestry. | Exact on all independently checked rows; DAG-only bodies remain inapplicable to cyclic controls. |
| II-02 · The Residual | Edge-indexed, head/tail grouped and asymmetric residuals; direct canonical reachable intervals; chain suffix bodies. | Exact where admitted; compactness depends on endpoint multiplicity and DAG geometry. |
| II-03 · The Incidence | Sparse weighted incidence; LCA, weighted L1 and square-root-weight L2-squared distance. | Exact on admitted forests. Three zero-weight fixtures are pseudometric cases, not strict metrics. |
| II-04 · The Living Structure | Append-only sink insertion, edge insertion/deletion, cycle-forming insertion, reconstruction; retained old/new generations charged. | Fallback full reconstruction matched on DEV n=128 only. Incremental update/invalidation remains untested. |
| II-05 · The Frontier | Comparative admission, independent parity, witness samples, forest sensitivity, cost and negative-data accounting. | Complete as a bounded synthetic atlas; no body is admitted for production or general ABYSS use. |

## Correctness and contracts

The independent V02 Python control uses BFS, parent-walk ancestry, a weighted undirected tree-path oracle, and reconstructed Floyd-checked mutation families. The controls are a new reproducible reconstruction from pinned mathematical sources; the original named scratch scripts were not recovered.

- All three role receipts pass. Across roles: **557,440 decision pairs**, **420 enumeration sources**, and **326,272 weighted-distance queries per A3 metric**; zero decision, enumeration, distance, witness, typed-composition, or mutation mismatches in applicable rows.
- The inherited GF-01 reference regression matched the independent closure on 1,424 pairs; its exact-dyadic controls matched the independent Python oracle on all five cases. Batched traversal ran on all 105 fixtures with zero reported batch mismatches.
- DEV mutation controls cover **76 cases / 1,249,296 pair checks**, zero mismatch. SELECT and STRESS have no lifecycle cases.
- The three exact typed-bridge checks compare relation-1 reachability with explicitly authorized relation-1-plus-relation-2 composition. This does not authorize arbitrary typed connectivity.
- A0 BFS handles cycles. Topological, interval, residual and chain bodies require a DAG or an admissible forest projection; they are not silently substituted on cyclic inputs.
- Missing sources or permission remain unknown. Reachability is not evidence, entailment, authority, or permission. GF-01 exact numerical score arithmetic is a separate contract from structural graph operations.

See [GF-02 structural contract](../contracts/STRUCTURAL-CONTRACT-GF02-V01.md), [parity receipts](../results/gf02/), and the [independent metrics JSON](../results/gf02/STRUCTURAL-ATLAS-METRICS-GF02-V02.json).

## Comparative body frontier

Median construction and retained bytes are across admitted fixtures; median query p50 is a sampled operation. `12 ns` and `0 ns` values are quantized and should not be read as stable latency estimates.

| Body | Admitted | Median build ns | Median retained bytes | Median sampled query p50 ns |
|---|---|---|---|---|
| A0 CSR BFS (exact cyclic reference) | 105/105 | 44,400 | 38,896 | 350 |
| A0 topological filter (DAG only) | 105/105 | 0 | 0 | 262 |
| A2a edge indexed residual | 101/105 | 117,200 | 154,368 | 12 |
| A2a head grouped residual | 102/105 | 121,800 | 152,574 | 12 |
| A2a tail grouped residual | 102/105 | 111,150 | 152,574 | 12 |
| A2a asymmetric signatures | 98/105 | 155,100 | 138,234 | 12 |
| A2b reachable interval unions | 102/105 | 269,350 | 42,376 | 12 |
| A2c chain suffix | 89/105 | 474,500 | 528,384 | 0 |
| A3 rooted forest LCA | 55/105 | 1,677,700 | 86,016 | 75 |
| A3 sparse weighted incidence | 55/105 | 1,677,700 | 106,644 | 37 |

The CSR BFS is the universal exact decision reference for the tested cyclic and acyclic controls. Topological filtering adds no retained index in this implementation. A1 integer interval and polynomial ancestry are checked in the independent parity comparisons, but the run did not isolate their query timings from the shared forest structure; no separate latency winner is assigned to A1. A2b interval unions were directly built from graph traversal without dense closure. A2c is a specialized body for DAG reachability. A3 applies only to a rooted forest.

## Structural results

### Endpoint factorization

At median, the `endpoint_head` family has 256 residual edges and one residual head (`H/E = 1/256`): head grouping saved storage in all five fixtures; tail grouping did not. `endpoint_tail` reverses the pattern. Dense bipartite controls had a median 163,456 residual edges and both endpoint ratios near 0.00293; each grouping saved index bytes in five of six fixtures. Matching-residual controls had endpoint ratios of 1 and neither grouping saved bytes. Endpoint reuse predicts an opportunity; actual savings still depend on the complete encoding.

The [endpoint atlas](../results/gf02/ENDPOINT-FACTORIZATION-ATLAS-GF02-V01.json) preserves every DAG fixture row, exact endpoint counts, residual counts, and candidate storage sizes. Its `LowestParentId` forest policy is a control choice, not an optimum claim.

### Interval fragmentation and chains

On narrow DAGs, median interval storage was **6,459,280 bytes** (194.1 runs per vertex; 514 maximum runs in one row), while the chain-suffix body was **98,304 bytes** with four chains. The chain representation was about **98.5% smaller** by retained bytes on this family. On stars, median interval storage was 81,920 bytes versus 4,198,400 chain-suffix bytes, and three star chain builds were refused. Chain decomposition is a selective body.

`interval_high` and `interval_low` separate maximum row fragmentation from total body size: maximum row runs were 137 versus 11, but median storage was close (41,888 versus 40,880 bytes). The maximum row statistic alone did not predict full storage cost. The [interval and chain atlas](../results/gf02/INTERVAL-CHAIN-FRONTIER-GF02-V01.json) includes all rows and refusals.

### Forest choice and weighted incidence

Four forest policies were compared on **101** fixture groups, all with four policies admitted. **14** groups changed retained index bytes; the largest relative range was **14.09%**, on `narrow_dag-n16384`. The other admitted groups were byte-invariant in this measurement. Four STRESS policy arms were refused at the 512 MiB candidate ceiling; they are not parity failures. See [forest sensitivity](../results/gf02/FOREST-SENSITIVITY-ATLAS-GF02-V01.json).

Weighted incidence admitted on 55 tree-forest fixtures. Both sparse weighted L1 and square-root-weight L2-squared matched on 326,272 queries each. Fifty-two fixtures had strictly positive edge weights and strict metrics; the three V02 zero-weight fixtures induced pseudometrics. LCA and the sparse bodies have different storage/query costs; neither is a universal distance object. Cyclic and non-tree controls were inapplicable.

### Witness delivery

Candidate witness paths matched the independent edge replay for all admitted sampled rows. Sampled index recovery ranged from an aggregate 0.194 indexed/BFS elapsed ratio for chain suffix to 1.411 for asymmetric signatures. Asymmetric recovery was slower in aggregate and on 9 fixture rows. Other arms also had individual slower cases. Candidate paths carried more 32-bit source IDs than BFS in these samples, adding about 54–135 KiB by candidate aggregate. These byte counts exclude envelope/provenance framing, and each fixture used at most 128 sampled source/target pairs; no exhaustive witness claim follows.

### Lifecycle and reconstruction

The DEV n=128 lifecycle arm checked 76 transformations over 1,249,296 source/target pairs. All five classes matched after full rebuild: append-only sink, existing-vertex edge insertion, edge deletion, cycle-forming insertion, and reconstruction. Median old/new retained generations were around 102–106 KiB for rebuild cases; the median two-generation overlap ranged from about 112 KiB to 212 KiB by scenario, with a maximum of 1,066,992 bytes. Cycle-forming edits were detected and rejected as tree updates. No incremental propagation, generation-aware invalidation, or lifecycle scaling beyond n=128 was tested. See [lifecycle economics](../results/gf02/LIFECYCLE-ECONOMICS-GF02-V01.json).

## Hypotheses

| Hypothesis | Status | Evidence-bound interpretation |
|---|---|---|
| H-II-01 endpoint grouping | Supported within repeated-endpoint families | High endpoint reuse strongly reduced group counts and saved measured index bytes on dense bipartite, endpoint-head/tail, narrow DAG and sparse DAG controls. Complete workload generalization remains open. |
| H-II-02 interval fragmentation | Mixed; maximum row fragmentation is insufficient | High/low controls had max row runs 137 vs 11, yet median interval storage was 41,888 vs 40,880 bytes. Narrow/sparse DAGs with much higher total runs per vertex also had much larger bodies. |
| H-II-03 chain decomposition | Supported for narrow DAGs; rejected as universal body | Narrow DAG median: 4 chains, 98,304 bytes versus 6,459,280 interval bytes. Star median chain body was 4,198,400 bytes versus 81,920 interval bytes; some chain arms were refused. |
| H-II-04 forest selection | Mixed, bounded material sensitivity | Among 101 admitted fixture groups, 14 varied in index bytes; maximum relative range 14.1%. Four stress policy arms refused at the 512 MiB candidate ceiling. |
| H-II-05 witness recovery | Mixed by body | All sampled index witnesses matched. Aggregate indexed/BFS elapsed ratio ranged from 0.194 for chain suffix to 1.411 for asymmetric signatures; all bodies delivered more source-ID bytes than BFS in this sample. |
| H-II-06 mutation direction | Unresolved | 76 DEV n=128 full-rebuild fallback cases matched; no incremental alternatives, invalidation protocol, or larger lifecycle population were compared. |
| H-II-07 task-specific portfolio | Unresolved | Workload-specific winners are visible, but there was no portfolio selector, admission-cost model, or end-to-end application-cost comparison. |

These statuses are observations over the synthetic controls and measured admission limits. They do not promote a hypothesis into a real-archive claim.

## Resource frontier

The per-process private-byte ceiling was 2 GiB; graph, candidate and fixture byte limits were 512 MiB; interval and chain work budgets were 100,000,000 units. Monitoring sampled each role at 20 ms. Build output was directed to `D:\abyss-our-space-gf-02-target`; reserved `G:` was not used.

| Role | Fixtures | Largest input MiB | Peak private MiB | Max retained generation MiB | Private cap MiB | Cap kill |
|---|---|---|---|---|---|---|
| DEV | 39 | 1.00 | 886.3 | 346.0 | 2,048 | no |
| SELECT | 35 | 4.00 | 332.1 | 328.9 | 2,048 | no |
| STRESS | 31 | 64.00 | 978.2 | 480.1 | 2,048 | no |

No monitored process hit the 2 GiB cap. Several candidate builds refused before allocation or work-budget exhaustion. The largest notable forest sensitivity request was 4,293,246,976 bytes versus the 536,870,912-byte candidate limit. The refusals and per-role monitor JSON remain in the [resource frontier](../results/gf02/RESOURCE-FRONTIER-GF02-V01.json).

## Evidence limits and terminal state

- The ORRÆNIX library search returned `partial_organ_unavailable`; two matching 65,536-byte views are visible. It does not establish a complete real archive census. The separate [read-only census check](../results/gf02/ORRAENIX-READONLY-CENSUS-CHECK-V01.json) records this boundary.
- V01's zero-weight population generator error, the initial disconnected-component A3 mismatch, and early checker/refusal-classification defects remain preserved in their original attempts. V02 repaired the population identity and the evaluation code path; earlier evidence was not overwritten.
- Malformed or interrupted fixture-file loading was not exercised. The size-cap rejection has a unit control; this does not qualify partial-file recovery.
- Timings used eight repetitions per fixture and integer nanosecond output; no controlled cold/warm cache split, thermal control, Criterion distribution, or production workload was run. No universal speed win is claimed.
- No semantic encoder, sealed holdout, production integration, or GF-03 was accessed. No independent family or real archive population was created.

**Terminal:** stop after II-05 for scientist review. **Scientific qualification remains HOLD.** The registration proposal is prepared locally but unsubmitted: the connected Library route exposes read-only search/read and did not expose a run-registration write operation, so there is no registered ID or Library readback to report.

## Artifact map

- [GF-02 source manifest](../SOURCE-MANIFEST-GF02-V02.json) and [V02 population manifest](../results/gf02/POPULATION-MANIFEST-GF02-V02.json)
- [Independent parity receipts](../results/gf02/INDEPENDENT-PARITY-RECEIPT-DEV-V06.json), [SELECT](../results/gf02/INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json), [STRESS](../results/gf02/INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json)
- [Proposed Library registration envelope](../results/gf02/LIBRARY-REGISTRATION-PROPOSAL-GF02-V01.json) and [status](LIBRARY-REGISTRATION-STATUS-GF02-V01.md)
- [Negative-data ledger](NEGATIVE-DATA-LEDGER-GF02-V02.md), [organ disposition](SCOPED-ORGAN-DISPOSITION-GF02-V01.md), [scientist handoff](SCIENTIST-HANDOFF-GF02-V01.md)
