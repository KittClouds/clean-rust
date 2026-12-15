#!/usr/bin/env python3
"""Write the reviewed GF-02 report set and content-hash manifests."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESULTS = ROOT / "results/gf02"
METRICS_PATH = RESULTS / "STRUCTURAL-ATLAS-METRICS-GF02-V02.json"
MANIFEST_PATH = ROOT / "SOURCE-MANIFEST-GF02-V02.json"
CAMPAIGN = "abyss-our-space-gf-02-v01"


def load(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def write_json(path: Path, value: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def record(path: Path) -> dict[str, object]:
    return {"path": path.relative_to(ROOT).as_posix(), "bytes": path.stat().st_size, "sha256": sha256(path)}


def md_table(headers: list[str], rows: list[list[object]]) -> str:
    out = ["| " + " | ".join(headers) + " |", "|" + "|".join("---" for _ in headers) + "|"]
    out.extend("| " + " | ".join(str(cell) for cell in row) + " |" for row in rows)
    return "\n".join(out)


def main() -> None:
    metrics = load(METRICS_PATH)
    population = load(RESULTS / "POPULATION-MANIFEST-GF02-V02.json")
    predecessor = load(ROOT / "SOURCE-MANIFEST-GF02-V01.json")
    source_v1 = load(ROOT / "SOURCE-MANIFEST-V01.json")
    roles = metrics["population_identity"]["roles"]
    parity = metrics["independent_parity"]
    candidates = metrics["candidate_cost_frontier"]
    endpoint = metrics["endpoint_factorization"]
    interval = metrics["interval_chain_frontier"]
    life = metrics["lifecycle_economics"]
    resource = metrics["resource_frontier"]
    witness = metrics["witness_economics"]
    forest = metrics["forest_sensitivity"]

    # Small, separately addressable sub-atlases retain the full fixture-level rows.
    write_json(RESULTS / "ENDPOINT-FACTORIZATION-ATLAS-GF02-V01.json", {
        "schema": "abyss.gf02.endpoint-factorization-atlas.v1",
        "forest_policy": endpoint["forest_policy"],
        "measurement_source": "results/gf02/STRUCTURAL-ATLAS-METRICS-GF02-V02.json",
        "by_shape": endpoint["by_shape"],
        "fixtures": endpoint["fixtures"],
    })
    write_json(RESULTS / "INTERVAL-CHAIN-FRONTIER-GF02-V01.json", {
        "schema": "abyss.gf02.interval-chain-frontier.v1",
        "population_manifest": "results/gf02/POPULATION-MANIFEST-GF02-V02.json",
        "by_shape": interval["by_shape"],
        "fixtures": interval["fixtures"],
    })
    admitted_forest = [row for row in forest["fixtures"] if row["admitted_policies"] == 4]
    nonzero_forest = [row for row in admitted_forest if row["index_bytes_relative_range"] > 0]
    write_json(RESULTS / "FOREST-SENSITIVITY-ATLAS-GF02-V01.json", {
        "schema": "abyss.gf02.forest-sensitivity-atlas.v1",
        "policy_set": ["LowestParentId", "HighestParentId", "LowestEdgeWeight", "HighestEdgeWeight"],
        "admitted_fixture_policy_groups": len(admitted_forest),
        "groups_with_nonzero_index_byte_range": len(nonzero_forest),
        "maximum_index_byte_relative_range": max((x["index_bytes_relative_range"] for x in admitted_forest), default=0),
        "resource_refusals": forest["resource_refusals"],
        "fixtures": forest["fixtures"],
    })
    write_json(RESULTS / "LIFECYCLE-ECONOMICS-GF02-V01.json", {
        "schema": "abyss.gf02.lifecycle-economics.v1",
        "population_scope": "DEV only; all mutation fixtures have 128 objects",
        "limitations": ["full rebuild fallback only", "no incremental propagation", "no generation-aware invalidation benchmark", "no lifecycle scaling beyond 128 objects"],
        **life,
    })
    write_json(RESULTS / "RESOURCE-FRONTIER-GF02-V01.json", {
        "schema": "abyss.gf02.resource-frontier.v1",
        "admission_limits": {
            "private_process_bytes": 2147483648,
            "graph_bytes": 536870912,
            "candidate_body_bytes": 536870912,
            "fixture_file_bytes": 536870912,
            "interval_and_chain_work_units": 100000000,
        },
        "monitored_roles": resource,
    })

    total_fixtures = sum(x["fixture_count"] for x in roles.values())
    total_objects = sum(x["objects"] for x in roles.values())
    total_edges = sum(x["typed_relations"] for x in roles.values())
    total_decisions = sum(parity[r]["decision_pairs"] for r in roles)
    total_enum_sources = sum(parity[r]["enumeration_sources"] for r in roles)
    distance_queries = metrics["distance_frontier"]["SparseL1"]["queries"]

    candidate_rows = []
    display_names = {
        "A0_CSR_BFS": "A0 CSR BFS (exact cyclic reference)",
        "A0_TOPO_FILTER": "A0 topological filter (DAG only)",
        "A2a_EDGE_INDEXED": "A2a edge indexed residual",
        "A2a_HEAD_GROUPED": "A2a head grouped residual",
        "A2a_TAIL_GROUPED": "A2a tail grouped residual",
        "A2a_ASYMMETRIC": "A2a asymmetric signatures",
        "A2b_INTERVAL": "A2b reachable interval unions",
        "A2c_CHAIN_SUFFIX": "A2c chain suffix",
        "A3_LCA": "A3 rooted forest LCA",
        "A3_SPARSE_L1": "A3 sparse weighted incidence",
    }
    for key, title in display_names.items():
        item = candidates[key]
        build = item["median_build_ns"]
        storage = item["median_retained_bytes"]
        q50 = item["median_query_p50_ns"]
        admission = item["fixture_admissions"]
        candidate_rows.append([
            title,
            f"{admission}/{total_fixtures}",
            "n/a" if build is None else f"{build:,.0f}",
            "n/a" if storage is None else f"{storage:,.0f}",
            "n/a" if q50 is None else f"{q50:,.0f}",
        ])

    resource_rows = []
    for role in ("DEV", "SELECT", "STRESS"):
        item = resource[role]
        resource_rows.append([
            role, item["fixtures"], f"{item['largest_fixture_bytes'] / 2**20:.2f}",
            f"{item['peak_private_bytes'] / 2**20:.1f}",
            f"{item['max_retained_generation_bytes'] / 2**20:.1f}", "2,048", "no",
        ])
    population_table = md_table(
        ["Role", "Fixtures", "Objects", "Typed relations", "Fixture bytes"],
        [[r, roles[r]["fixture_count"], f"{roles[r]['objects']:,}", f"{roles[r]['typed_relations']:,}", f"{roles[r]['fixture_bytes']:,}"] for r in ("DEV", "SELECT", "STRESS")],
    )

    hypothesis_rows = [
        ["H-II-01 endpoint grouping", "Supported within repeated-endpoint families", "High endpoint reuse strongly reduced group counts and saved measured index bytes on dense bipartite, endpoint-head/tail, narrow DAG and sparse DAG controls. Complete workload generalization remains open."],
        ["H-II-02 interval fragmentation", "Mixed; maximum row fragmentation is insufficient", "High/low controls had max row runs 137 vs 11, yet median interval storage was 41,888 vs 40,880 bytes. Narrow/sparse DAGs with much higher total runs per vertex also had much larger bodies."],
        ["H-II-03 chain decomposition", "Supported for narrow DAGs; rejected as universal body", "Narrow DAG median: 4 chains, 98,304 bytes versus 6,459,280 interval bytes. Star median chain body was 4,198,400 bytes versus 81,920 interval bytes; some chain arms were refused."],
        ["H-II-04 forest selection", "Mixed, bounded material sensitivity", f"Among {len(admitted_forest)} admitted fixture groups, {len(nonzero_forest)} varied in index bytes; maximum relative range {max((x['index_bytes_relative_range'] for x in admitted_forest), default=0):.1%}. Four stress policy arms refused at the 512 MiB candidate ceiling."],
        ["H-II-05 witness recovery", "Mixed by body", "All sampled index witnesses matched. Aggregate indexed/BFS elapsed ratio ranged from 0.194 for chain suffix to 1.411 for asymmetric signatures; all bodies delivered more source-ID bytes than BFS in this sample."],
        ["H-II-06 mutation direction", "Unresolved", "76 DEV n=128 full-rebuild fallback cases matched; no incremental alternatives, invalidation protocol, or larger lifecycle population were compared."],
        ["H-II-07 task-specific portfolio", "Unresolved", "Workload-specific winners are visible, but there was no portfolio selector, admission-cost model, or end-to-end application-cost comparison."],
    ]

    atlas = f"""# ABYSS Structural Atlas · GF-02 · v01

**Decision:** execution complete through II-05; **scientific qualification: HOLD**. Owner authority was GF-02 only. No GF-03, semantic encoder, sealed holdout, or production integration was run.

## Expedition summary

All six camps completed to their authorized computational scope. The evaluation uses V02, a fresh, disjointly identified frozen DEV / SELECT / STRESS population. The preserved V01 generator output remains a failed population control because its `zero_weight_tree` branch accidentally emitted only positive weights. V02 corrected that fixture and supersedes V01 for evaluation; it does not erase V01.

{population_table}

Total: **{total_fixtures} fixtures, {total_objects:,} objects, {total_edges:,} typed relations**. Sizes include 128, 1,024, 4,096 and 16,384 objects where admitted by the frozen design. Population identity and per-fixture hashes are in [the V02 population manifest](../results/gf02/POPULATION-MANIFEST-GF02-V02.json).

## Camp disposition

{md_table(['Camp','Work completed','Disposition'], [
 ['II-00 · Descent','Pinned exact Notebook sources, reconciled GF-01, froze new populations, ran the GF-01 regression, and enforced resource admission.','Complete; V01 population defect preserved and superseded by V02.'],
 ['II-01 · The Forest','CSR BFS and batched traversal, topological filtering, rooted forest ancestry/LCA, integer interval and polynomial ancestry.','Exact on all independently checked rows; DAG-only bodies remain inapplicable to cyclic controls.'],
 ['II-02 · The Residual','Edge-indexed, head/tail grouped and asymmetric residuals; direct canonical reachable intervals; chain suffix bodies.','Exact where admitted; compactness depends on endpoint multiplicity and DAG geometry.'],
 ['II-03 · The Incidence','Sparse weighted incidence; LCA, weighted L1 and square-root-weight L2-squared distance.','Exact on admitted forests. Three zero-weight fixtures are pseudometric cases, not strict metrics.'],
 ['II-04 · The Living Structure','Append-only sink insertion, edge insertion/deletion, cycle-forming insertion, reconstruction; retained old/new generations charged.','Fallback full reconstruction matched on DEV n=128 only. Incremental update/invalidation remains untested.'],
 ['II-05 · The Frontier','Comparative admission, independent parity, witness samples, forest sensitivity, cost and negative-data accounting.','Complete as a bounded synthetic atlas; no body is admitted for production or general ABYSS use.'],
])}

## Correctness and contracts

The independent V02 Python control uses BFS, parent-walk ancestry, a weighted undirected tree-path oracle, and reconstructed Floyd-checked mutation families. The controls are a new reproducible reconstruction from pinned mathematical sources; the original named scratch scripts were not recovered.

- All three role receipts pass. Across roles: **{total_decisions:,} decision pairs**, **{total_enum_sources} enumeration sources**, and **{distance_queries:,} weighted-distance queries per A3 metric**; zero decision, enumeration, distance, witness, typed-composition, or mutation mismatches in applicable rows.
- The inherited GF-01 reference regression matched the independent closure on 1,424 pairs; its exact-dyadic controls matched the independent Python oracle on all five cases. Batched traversal ran on all 105 fixtures with zero reported batch mismatches.
- DEV mutation controls cover **{life['cases']} cases / {life['independent_pairs']:,} pair checks**, zero mismatch. SELECT and STRESS have no lifecycle cases.
- The three exact typed-bridge checks compare relation-1 reachability with explicitly authorized relation-1-plus-relation-2 composition. This does not authorize arbitrary typed connectivity.
- A0 BFS handles cycles. Topological, interval, residual and chain bodies require a DAG or an admissible forest projection; they are not silently substituted on cyclic inputs.
- Missing sources or permission remain unknown. Reachability is not evidence, entailment, authority, or permission. GF-01 exact numerical score arithmetic is a separate contract from structural graph operations.

See [GF-02 structural contract](../contracts/STRUCTURAL-CONTRACT-GF02-V01.md), [parity receipts](../results/gf02/), and the [independent metrics JSON](../results/gf02/STRUCTURAL-ATLAS-METRICS-GF02-V02.json).

## Comparative body frontier

Median construction and retained bytes are across admitted fixtures; median query p50 is a sampled operation. `12 ns` and `0 ns` values are quantized and should not be read as stable latency estimates.

{md_table(['Body','Admitted','Median build ns','Median retained bytes','Median sampled query p50 ns'], candidate_rows)}

The CSR BFS is the universal exact decision reference for the tested cyclic and acyclic controls. Topological filtering adds no retained index in this implementation. A1 integer interval and polynomial ancestry are checked in the independent parity comparisons, but the run did not isolate their query timings from the shared forest structure; no separate latency winner is assigned to A1. A2b interval unions were directly built from graph traversal without dense closure. A2c is a specialized body for DAG reachability. A3 applies only to a rooted forest.

## Structural results

### Endpoint factorization

At median, the `endpoint_head` family has 256 residual edges and one residual head (`H/E = 1/256`): head grouping saved storage in all five fixtures; tail grouping did not. `endpoint_tail` reverses the pattern. Dense bipartite controls had a median 163,456 residual edges and both endpoint ratios near 0.00293; each grouping saved index bytes in five of six fixtures. Matching-residual controls had endpoint ratios of 1 and neither grouping saved bytes. Endpoint reuse predicts an opportunity; actual savings still depend on the complete encoding.

The [endpoint atlas](../results/gf02/ENDPOINT-FACTORIZATION-ATLAS-GF02-V01.json) preserves every DAG fixture row, exact endpoint counts, residual counts, and candidate storage sizes. Its `LowestParentId` forest policy is a control choice, not an optimum claim.

### Interval fragmentation and chains

On narrow DAGs, median interval storage was **6,459,280 bytes** (194.1 runs per vertex; 514 maximum runs in one row), while the chain-suffix body was **98,304 bytes** with four chains. The chain representation was about **98.5% smaller** by retained bytes on this family. On stars, median interval storage was 81,920 bytes versus 4,198,400 chain-suffix bytes, and three star chain builds were refused. Chain decomposition is a selective body.

`interval_high` and `interval_low` separate maximum row fragmentation from total body size: maximum row runs were 137 versus 11, but median storage was close (41,888 versus 40,880 bytes). The maximum row statistic alone did not predict full storage cost. The [interval and chain atlas](../results/gf02/INTERVAL-CHAIN-FRONTIER-GF02-V01.json) includes all rows and refusals.

### Forest choice and weighted incidence

Four forest policies were compared on **{len(admitted_forest)}** fixture groups, all with four policies admitted. **{len(nonzero_forest)}** groups changed retained index bytes; the largest relative range was **{max((x['index_bytes_relative_range'] for x in admitted_forest), default=0):.2%}**, on `narrow_dag-n16384`. The other admitted groups were byte-invariant in this measurement. Four STRESS policy arms were refused at the 512 MiB candidate ceiling; they are not parity failures. See [forest sensitivity](../results/gf02/FOREST-SENSITIVITY-ATLAS-GF02-V01.json).

Weighted incidence admitted on 55 tree-forest fixtures. Both sparse weighted L1 and square-root-weight L2-squared matched on 326,272 queries each. Fifty-two fixtures had strictly positive edge weights and strict metrics; the three V02 zero-weight fixtures induced pseudometrics. LCA and the sparse bodies have different storage/query costs; neither is a universal distance object. Cyclic and non-tree controls were inapplicable.

### Witness delivery

Candidate witness paths matched the independent edge replay for all admitted sampled rows. Sampled index recovery ranged from an aggregate 0.194 indexed/BFS elapsed ratio for chain suffix to 1.411 for asymmetric signatures. Asymmetric recovery was slower in aggregate and on 9 fixture rows. Other arms also had individual slower cases. Candidate paths carried more 32-bit source IDs than BFS in these samples, adding about 54–135 KiB by candidate aggregate. These byte counts exclude envelope/provenance framing, and each fixture used at most 128 sampled source/target pairs; no exhaustive witness claim follows.

### Lifecycle and reconstruction

The DEV n=128 lifecycle arm checked 76 transformations over 1,249,296 source/target pairs. All five classes matched after full rebuild: append-only sink, existing-vertex edge insertion, edge deletion, cycle-forming insertion, and reconstruction. Median old/new retained generations were around 102–106 KiB for rebuild cases; the median two-generation overlap ranged from about 112 KiB to 212 KiB by scenario, with a maximum of 1,066,992 bytes. Cycle-forming edits were detected and rejected as tree updates. No incremental propagation, generation-aware invalidation, or lifecycle scaling beyond n=128 was tested. See [lifecycle economics](../results/gf02/LIFECYCLE-ECONOMICS-GF02-V01.json).

## Hypotheses

{md_table(['Hypothesis','Status','Evidence-bound interpretation'], hypothesis_rows)}

These statuses are observations over the synthetic controls and measured admission limits. They do not promote a hypothesis into a real-archive claim.

## Resource frontier

The per-process private-byte ceiling was 2 GiB; graph, candidate and fixture byte limits were 512 MiB; interval and chain work budgets were 100,000,000 units. Monitoring sampled each role at 20 ms. Build output was directed to `D:\\abyss-our-space-gf-02-target`; reserved `G:` was not used.

{md_table(['Role','Fixtures','Largest input MiB','Peak private MiB','Max retained generation MiB','Private cap MiB','Cap kill'], resource_rows)}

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
"""
    (ROOT / "reports/ABYSS-STRUCTURAL-ATLAS-V01.md").write_text(atlas, encoding="utf-8")

    contract = """# Structural contract · ABYSS GF-02 · v01

## Scope and identity

This contract governs only the standalone GF-02 synthetic structural experiment. It inherits GF-01's namespace-qualified object identities, immutable source snapshots, typed directed edges, explicit generations, exact-versus-unknown policy, and metadata-only boundary. Population identity is frozen by `results/gf02/POPULATION-MANIFEST-GF02-V02.json`; fixture hashes and role partitions are mandatory inputs to replay.

An object is identified by its fixture-local integer ID under the fixture's frozen identity base. A relation is a directed, typed edge carrying its synthetic source identity and weight. A candidate body must name its source snapshot, generation, graph projection, supported task, arithmetic, and resource envelope. A body from another generation cannot answer the task.

## Task contracts

1. **Reachability decision:** exact, directed, nonempty-path result unless a task explicitly requests reflexivity. A0 CSR BFS is the general cyclic reference. Topological order can reject impossible DAG orderings; it is not a cyclic-graph index.
2. **Enumeration:** return the exact reachable object set for the declared projection. A decision index alone does not imply enumeration or witness capability.
3. **Witness recovery:** return a source-edge sequence whose endpoints and direction replay against the exact frozen fixture and whose path establishes the requested reachability. Report edge/source IDs and delivery size; do not equate reachability with evidence or entailment.
4. **Forest ancestry:** tree interval/polynomial and LCA bodies require one rooted forest parent per non-root object. Multiparent or cyclic graphs are rejected or declared inapplicable.
5. **DAG bodies:** residual signatures, canonical reachable interval unions, and chain-suffix representations require a validated DAG projection and a single exact generation. Candidate construction must respect guarded byte/work limits and may refuse explicitly.
6. **Weighted distance:** the input must be an admitted undirected path in a rooted tree. Sparse weighted L1 and square-root-weight L2-squared are declared separately. Positive edge weights produce a strict metric on the tree; zero-weight edges produce a pseudometric. No distance is assigned to a non-tree graph by these bodies.
7. **Typed composition:** only the explicitly declared relation-type composition may be traversed. Unrestricted connectivity across types is outside this contract.

## Lifecycle

An edit creates a new immutable generation. Old-generation answers cannot be mixed with new-generation state. The GF-02 implementation demonstrates full-rebuild fallback and charges old/new overlap bytes. It does not define an incremental update algorithm or claim deletion/append asymmetry. Until incremental invalidation is separately implemented and verified, a changed source snapshot requires full reconstruction or an explicit refusal.

## Admission and correctness gates

- No structural or evidence-delivery mismatches are tolerated in an admitted arm.
- Every fixture is identity- and digest-checked before analysis. Independent parity is required for decisions, enumeration, weighted distances, witnesses, mutation fallback and typed composition where applicable.
- Candidate, graph and fixture storage ceilings are 512 MiB each; chain/interval work is bounded at 100,000,000 units; monitored process private memory is capped at 2 GiB for this campaign. A ceiling refusal is recorded as unavailable capacity, never as a negative scientific result.
- Cyclic graphs remain in A0 BFS coverage. DAG/forest-specific bodies do not silently approximate or cross graph domains.
- Missing authority, incomplete source information, or unobserved population members remain unknown. Synthetic parity does not prove complete ORRÆNIX census or scientific qualification.

## Admission statement

GF-02 supports a workload-specific experimental frontier only. It does not admit a universal structural body, production component, semantic interpretation, or GF-03 continuation. The result remains **HOLD** pending separate scientist review.
"""
    (ROOT / "contracts/STRUCTURAL-CONTRACT-GF02-V01.md").write_text(contract, encoding="utf-8")

    negative = """# GF-02 negative-data ledger · v02

Qualification remains **HOLD**. This ledger distinguishes failed engineering controls, resource refusals, inapplicable bodies, and unavailable information. None is converted into a scientific negative finding.

| ID | Observation | Classification | Handling |
|---|---|---|---|
| ND-01 | V01's `zero_weight_tree` generator branch reused the positive-weight tree generator. V01 has no zero-weight edge. | Frozen-population construction defect | V01 files and manifest retained byte-for-byte. V02 generator fixed weights, assigned disjoint identities, and was frozen before replay. V02 is the evaluation population. |
| ND-02 | Initial V01 A3 parity reported finite cross-component forest distances. | Candidate correctness failure | A3 component labels added; cross-component query now returns no distance. V01 failed receipts remain. V02 independent distance parity has zero mismatches. |
| ND-03 | Early V02 verifier reported mismatches when an arm explicitly refused for resource/work limits. | Independent-checker classification defect | V03/V04 verifier parses refusal classes; refusals are counted separately from mismatches. Original checker receipts remain. |
| ND-04 | Chain and residual bodies requested more than the 512 MiB candidate ceiling or exceeded the 100M work budget on some frozen inputs. | Guarded resource refusal | No over-budget allocation was admitted. Refusals remain in run receipts and resource frontier; no parity failure is inferred. |
| ND-05 | Four STRESS forest-policy arms requested 4,293,246,976 bytes against the 536,870,912-byte candidate ceiling. | Forest-sensitivity capacity refusal | Those four arms are excluded from sensitivity conclusions; admitted policy groups remain independently checked. |
| ND-06 | V02 includes one true zero-weight tree fixture in each role. | Observed pseudometric control | Three rows have zero-weight edges; they are labelled pseudometric. Positive-weight tree rows are strict metrics. |
| ND-07 | Maximum interval row fragmentation differed sharply between `interval_high` and `interval_low`, while total interval bytes were similar. | Negative against a single-statistic predictor | Maximum runs per row is insufficient by itself; total structure and family shape remain relevant. |
| ND-08 | Asymmetric residual witness recovery was slower than BFS in aggregate and on nine fixture rows. | Candidate-level negative performance observation | No speed claim for this body; exact witness parity remains intact on sampled rows. |
| ND-09 | Candidate witness output carried additional source-ID bytes versus BFS in checked samples. | Evidence-delivery cost | Byte counts omit framing/provenance envelopes and are not total transport cost. |
| ND-10 | Only DEV n=128 lifecycle cases were exercised, using full rebuild fallback. | Missing experiment | No incremental mutation win/loss, larger-scale lifecycle result, or invalidation qualification is asserted. |
| ND-11 | ORRÆNIX archive search returned `partial_organ_unavailable` with two matching 65,536-byte views. | Incomplete source census | No complete ABYSS archive census is available; absent items remain unknown, not negative. |
| ND-12 | Named original Python control files were not found; controls were reconstructed from pinned mathematical sources and reported counts. | Provenance limitation | The reconstructed Python control is identified as new evidence, not original-script recovery. |
| ND-13 | Fixture size-limit rejection has a unit control; malformed/truncated/interrupted fixture loading was not exercised. | Loader coverage gap | No claim is made about partial-file recovery. |
| ND-14 | Point timings use eight repetitions and integer nanosecond quantization; no cold/warm isolation or production workload exists. | Measurement limitation | Ratios are descriptive only. Zero/12 ns samples cannot support stable latency conclusions. |
| ND-15 | Structural reachability and authorized typed composition were tested on synthetic fixtures only. | Scope boundary | No entailment, semantic authority, unrestricted type composition, production behavior, holdout, encoder or GF-03 claim follows. |
| ND-16 | Library connector capabilities exposed read-only search/read; no run-registration write tool was available in this session. | External write unavailable | Local registration proposal is prepared but unsubmitted. No Library run ID or readback is represented. |

## Retained failure evidence

- Population manifests V01 and V02; V01 is superseded for evaluation, not deleted.
- Early DEV/SELECT/STRESS attempt directories, initial A3 mismatch receipts and early verifier receipts.
- All V02 final run output, parity receipts and resource monitors.
- GF-02 source revision erratum and reconstructed Python-control receipts.

## Interpretation rule

“Refused,” “not a tree,” “partial source,” “not measured,” and “unknown” are distinct from “false.” Only zero-mismatch admitted parity rows support the stated finite correctness result.
"""
    (ROOT / "reports/NEGATIVE-DATA-LEDGER-GF02-V02.md").write_text(negative, encoding="utf-8")

    disposition = """# Scoped computational organ disposition · GF-02 · v01

**Disposition:** experimental and scope-limited. No production organ is admitted. Qualification remains **HOLD**.

| Organ / body | Keep in the research reference? | Evidence-bounded role | Boundary / admission condition |
|---|---|---|---|
| A0 CSR BFS | Yes | Exact baseline for cyclic and DAG reachability, enumeration and candidate comparison. | Retain as reference/fallback; always bind to frozen graph projection and generation. |
| A0 topological filter | Yes, as a cheap DAG precheck | May reject impossible orderings before traversal. | Must first establish DAG/topological validity; not a substitute for cycle-safe reachability. |
| A1 integer forest intervals | Yes, specialized | Compact ancestry body for validated rooted forests. | Reject multiparent/cyclic projections; verify source snapshot and forest policy. |
| A1 polynomial ancestry | Yes, specialized comparator | Independent mathematical shape for rooted ancestry. | No general DAG/cyclic admission; cost and arithmetic contract remain explicit. |
| A2a edge-indexed residual | Yes, comparison body | Direct representation for exact residual signatures. | Admit under memory gate; resource refusal on the largest dense fixture remains. |
| A2a head/tail grouped residual | Yes, conditional candidates | Favored when one endpoint group count is much smaller than residual-edge count. | Measure endpoint ratios and complete bytes; matching-residual families show no storage win. |
| A2a asymmetric signature | Research only, not default | Preserves asymmetric endpoint structure. | Witness aggregate was slower than BFS; reject default speed claims and require workload-specific evidence. |
| A2b reachable interval union | Yes, conditional candidate | Strong compactness on some synthetic families, including controls where total run count remains low. | Build work/storage gate; interval fragmentation and construction cost are workload-specific. |
| A2c chain suffix | Yes, narrow-DAG candidate | Very compact on the frozen narrow-DAG family. | Poor on stars; some construction refusals. Admit only after chain count, bytes and work estimates. |
| A3 rooted-forest LCA | Yes, tree-only comparator | Exact ancestry/path structure and weighted tree distance. | Require one rooted forest component map; disconnected components return no path. |
| A3 sparse weighted incidence | Yes, tree-only comparator | Exact weighted structural distance; handles strict metrics and pseudometrics as distinct classes. | Must report zero-weight edges; no use on arbitrary cyclic graphs. |
| Incremental mutation bodies | No admission yet | None beyond experimental target. | No implementation, invalidation, mixed-generation, or scale evidence. Use full rebuild or refuse after edits. |
| Task-specific portfolio selector | No admission yet | Candidate idea only. | No selection compiler or end-to-end cost accounting; requires separate evidence before use. |

## Selection rule for the next scientific review

Treat each body as a task-specific proposal with explicit graph class, requested output (decision / enumeration / witness / distance), generation, resource ceiling, and evidence-delivery requirement. Keep A0 as correctness anchor. Select a compressed body only after its actual required task has independent parity and its complete cost fits the measured workload. Do not infer qualification from a winning synthetic family.

No claim here authorizes external data traversal, real-archive admission, Notebook authority, production integration, or GF-03.
"""
    (ROOT / "reports/SCOPED-ORGAN-DISPOSITION-GF02-V01.md").write_text(disposition, encoding="utf-8")

    handoff = """# Scientist handoff · ABYSS GF-02 · v01

**Review requested:** scientist review of the bounded GF-02 structural atlas. **Scientific qualification: HOLD.** Execution authority covered all six Dive II camps and ends at II-05.

## Decision and result

GF-02 completed on V02 synthetic DEV/SELECT/STRESS populations: 105 fixtures, 396,928 objects, and 5,464,016 typed relations through 16,384-object scale. All three independent role receipts pass with zero mismatches in applicable reachability decisions, enumeration, weighted distance, sampled witness replay, typed composition, and DEV mutation fallback. The 2 GiB process cap was not reached. Explicit candidate/work refusals are preserved.

There is no universal winner. Endpoint grouping reduces measured residual storage where endpoints repeat. Interval unions remain compact on some families; chain suffixes are exceptional on narrow DAGs but poor on stars. Forest policy changes bytes materially in a minority of admitted families. Sampled indexed witness recovery is exact, but its aggregate economics range from faster than BFS to slower than BFS, and evidence bytes increase. Lifecycle parity covers full rebuild fallback on DEV n=128 only.

## Review focus

1. Are the admission boundaries in the structural contract sufficient for each task type?
2. Is the mixed H-II-02 finding appropriately limited to total intervals and the tested controls?
3. Should chain suffix remain a narrow-DAG candidate given its star cost and resource refusals?
4. Does the H-II-05 evidence-byte increase alter the definition of a useful witness body once provenance envelopes are included?
5. Which independent lifecycle design would be worth a separate authorized experiment for H-II-06?
6. Is a portfolio selector sufficiently motivated to design H-II-07, given there is no end-to-end task cost yet?

## Evidence pointers

- [ABYSS Structural Atlas](ABYSS-STRUCTURAL-ATLAS-V01.md)
- [GF-02 structural contract](../contracts/STRUCTURAL-CONTRACT-GF02-V01.md)
- [V02 population manifest](../results/gf02/POPULATION-MANIFEST-GF02-V02.json)
- [DEV parity](../results/gf02/INDEPENDENT-PARITY-RECEIPT-DEV-V06.json), [SELECT parity](../results/gf02/INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json), [STRESS parity](../results/gf02/INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json)
- [Negative-data ledger](NEGATIVE-DATA-LEDGER-GF02-V02.md) and [organ disposition](SCOPED-ORGAN-DISPOSITION-GF02-V01.md)
- [ORRÆNIX census check](../results/gf02/ORRAENIX-READONLY-CENSUS-CHECK-V01.json): partial view only, not a real archive census
- [Library registration proposal](../results/gf02/LIBRARY-REGISTRATION-PROPOSAL-GF02-V01.json): prepared locally, not submitted; no registered ID or readback

## Boundaries

The Python controls were reconstructed from exact pinned derivations because the original named control files were unavailable. V01 zero-weight fixture error and earlier A3/checker failures remain preserved. No semantic encoder, sealed holdout, production integration, or GF-03 execution occurred. The evidence is synthetic and does not qualify a complete ORRÆNIX population.

**Terminal request:** review this evidence and determine any later scientific admission separately. This handoff does not authorize a new experiment or promote HOLD.
"""
    (ROOT / "reports/SCIENTIST-HANDOFF-GF02-V01.md").write_text(handoff, encoding="utf-8")

    census = {
        "schema": "abyss.gf02.orraenix-readonly-census-check.v1",
        "query": {"tool": "orraenix_archive_search", "domains": ["library"], "query": "ABYSS"},
        "observed_completeness": "partial_organ_unavailable",
        "numerical_configured": False,
        "numerical_connect_failed": False,
        "matching_views": [
            {"title": "laterun.md", "payload_length": 65536, "revision_id": "r-doc-1db03a7fc59dd4e46a63166902c39404", "payload_digest": "35b891477bc5640bda4a461fc1552fe667d3c1b17cf2b2ca965022bbf5095ce3", "lifecycle": "proposed"},
            {"title": "viewpoint2.md", "payload_length": 65536, "revision_id": "r-doc-03bd2b2d4c07b69462bc6646225550ee", "payload_digest": "3e20a4b1ef57c79b7f78b55f50775f0a8cc9ae25c9fe25262c8d26cd8655e928", "lifecycle": "proposed"},
        ],
        "conclusion": "Available ORRÆNIX search views are incomplete and do not supply a complete ABYSS archive census. This is missing information, not a negative scientific finding.",
        "claim_boundary": "No corpus size, completeness, or absence claim beyond this read response.",
    }
    write_json(RESULTS / "ORRAENIX-READONLY-CENSUS-CHECK-V01.json", census)

    registration_status = """# GF-02 Library registration status · v01

The local **metadata-only proposed registration package** is prepared at `results/gf02/LIBRARY-REGISTRATION-PROPOSAL-GF02-V01.json` with a hash inventory for the intended evidence artifacts.

It was not submitted. The connected Kinetic Kammi Lab Library and permanent Library tool surfaces available in this session expose search/read operations; no run-registration write operation was exposed. A capability search for a Library run-registration route returned no matching route. Therefore this package has no registered Library identity, no server commit, and no Library readback. The proposed stable key is a local proposal identifier only.

Do not cite the proposal as registered evidence. Qualification remains **HOLD**.
"""
    (ROOT / "reports/LIBRARY-REGISTRATION-STATUS-GF02-V01.md").write_text(registration_status, encoding="utf-8")

    # The main atlas is created here after the derived documents and sub-atlases.
    atlas_path = ROOT / "reports/ABYSS-STRUCTURAL-ATLAS-V01.md"
    atlas_path.write_text(atlas, encoding="utf-8")

    # Build a bounded source/evidence hash inventory; population manifest carries all 105 fixture hashes.
    source_roots = [ROOT / "crates/abyss-structural/src", ROOT / "crates/abyss-lab/src"]
    source_files: set[Path] = set()
    for base in source_roots:
        source_files.update(p for p in base.rglob("*") if p.is_file())
    exact_paths = [
        "Cargo.toml", "Cargo.lock", ".cargo/config.toml",
        "tools/freeze_gf02_populations_v02.py", "tools/freeze_gf02_populations.py",
        "tools/run_gf02_monitored.ps1", "tools/verify_gf02_results_v04.py",
        "tools/summarize_gf02_atlas.py", "tools/finalize_gf02_atlas.py",
        "SOURCE-MANIFEST-V01.json", "SOURCE-MANIFEST-GF02-V01.json",
        "SOURCE-MANIFEST-GF02-V02.json", "results/gf02/POPULATION-MANIFEST-GF02-V01.json",
        "results/gf02/POPULATION-MANIFEST-GF02-V02.json", "results/gf02/STRUCTURAL-ATLAS-METRICS-GF02-V01.json",
        "results/gf02/STRUCTURAL-ATLAS-METRICS-GF02-V02.json", "results/gf02/ENDPOINT-FACTORIZATION-ATLAS-GF02-V01.json",
        "results/gf02/INTERVAL-CHAIN-FRONTIER-GF02-V01.json", "results/gf02/FOREST-SENSITIVITY-ATLAS-GF02-V01.json",
        "results/gf02/LIFECYCLE-ECONOMICS-GF02-V01.json", "results/gf02/RESOURCE-FRONTIER-GF02-V01.json",
        "results/gf02/ORRAENIX-READONLY-CENSUS-CHECK-V01.json",
        "reports/ABYSS-STRUCTURAL-ATLAS-V01.md", "contracts/STRUCTURAL-CONTRACT-GF02-V01.md",
        "reports/NEGATIVE-DATA-LEDGER-GF02-V02.md", "reports/SCOPED-ORGAN-DISPOSITION-GF02-V01.md",
        "reports/SCIENTIST-HANDOFF-GF02-V01.md", "reports/LIBRARY-REGISTRATION-STATUS-GF02-V01.md",
        "reports/GF02-SOURCE-REVISION-ERRATUM-V01.md",
        "results/gf02/INDEPENDENT-PARITY-RECEIPT-DEV-V06.json", "results/gf02/INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json",
        "results/gf02/INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json", "results/gf02/DEV-RESOURCE-MONITOR-V06.json",
        "results/gf02/SELECT-RESOURCE-MONITOR-V04.json", "results/gf02/STRESS-RESOURCE-MONITOR-V04.json",
        "results/gf02/gf01-regression/GF01-REFERENCE-RECEIPT-V01.json",
        "results/gf02/gf01-regression/GF01-INDEPENDENT-DYADIC-RECEIPT-V01.json",
        "results/gf02/gf01-regression/GF01-EXACT-DYADIC-CONTROLS-V01.json",
    ]
    source_files.update(ROOT / rel for rel in exact_paths)
    for role, attempt, _resource_name, _receipt_name in [
        ("DEV", "DEV-A05", "DEV-RESOURCE-MONITOR-V06.json", "INDEPENDENT-PARITY-RECEIPT-DEV-V06.json"),
        ("SELECT", "SELECT-A04", "SELECT-RESOURCE-MONITOR-V04.json", "INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json"),
        ("STRESS", "STRESS-A04", "STRESS-RESOURCE-MONITOR-V04.json", "INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json"),
    ]:
        source_files.update(p for p in (RESULTS / "attempts" / attempt).glob("*") if p.is_file())
    inventory = [record(p) for p in sorted(source_files) if p.is_file() and p != MANIFEST_PATH]

    manifest_v2 = {
        "schema": "abyss.gf02.source-manifest.v2",
        "campaign": CAMPAIGN,
        "execution_authority": "OWNER GO · ABYSS · DIVE II · GF-02 · all six camps",
        "scientific_qualification": "HOLD",
        "inherited_gf01": {
            "workspace": "C:\\code land\\clean-rust\\experiments\\abyss-our-space-gf-01-v01",
            "source_manifest": "SOURCE-MANIFEST-V01.json",
            "sha256": source_v1["source_manifest_sha256"] if "source_manifest_sha256" in source_v1 else sha256(ROOT / "SOURCE-MANIFEST-V01.json"),
            "regression_receipt": "results/gf02/gf01-regression/GF01-REFERENCE-RECEIPT-V01.json",
            "handling": "preserved unchanged; GF-02 extends the standalone workspace",
        },
        "mathematical_sources": predecessor["notebook_sources"],
        "direct_user_attachment": predecessor["direct_user_attachment"],
        "source_revision_erratum": predecessor["revision_erratum"],
        "python_controls": predecessor["python_control_recovery"],
        "population": {
            "manifest": "results/gf02/POPULATION-MANIFEST-GF02-V02.json",
            "sha256": sha256(RESULTS / "POPULATION-MANIFEST-GF02-V02.json"),
            "fixture_count": population["fixture_count"],
            "fixture_bytes": population["total_bytes"],
            "frozen_before_replay_candidate_evaluation": population["frozen_before_replay_candidate_evaluation"],
            "supersedes_for_evaluation": population["supersedes_for_evaluation"],
            "fixture_hashes": "All per-fixture SHA-256 values are recorded in the population manifest.",
        },
        "attempts": metrics["attempts"],
        "independent_parity_receipts": [
            "results/gf02/INDEPENDENT-PARITY-RECEIPT-DEV-V06.json",
            "results/gf02/INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json",
            "results/gf02/INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json",
        ],
        "source_and_evidence_hashes": inventory,
        "hash_scope_note": "This manifest omits itself, the separately derived Library registration proposal, and the final inventory file to avoid self-referential hashes. The proposal binds this manifest SHA-256; the final inventory hashes both.",
        "external_registration": "prepared locally, not submitted; no Library write route or readback was available",
    }
    write_json(MANIFEST_PATH, manifest_v2)

    proposal_artifacts = [
        "SOURCE-MANIFEST-GF02-V02.json", "results/gf02/POPULATION-MANIFEST-GF02-V02.json",
        "results/gf02/STRUCTURAL-ATLAS-METRICS-GF02-V02.json", "results/gf02/ENDPOINT-FACTORIZATION-ATLAS-GF02-V01.json",
        "results/gf02/INTERVAL-CHAIN-FRONTIER-GF02-V01.json", "results/gf02/FOREST-SENSITIVITY-ATLAS-GF02-V01.json",
        "results/gf02/LIFECYCLE-ECONOMICS-GF02-V01.json", "results/gf02/RESOURCE-FRONTIER-GF02-V01.json",
        "results/gf02/ORRAENIX-READONLY-CENSUS-CHECK-V01.json",
        "results/gf02/INDEPENDENT-PARITY-RECEIPT-DEV-V06.json", "results/gf02/INDEPENDENT-PARITY-RECEIPT-SELECT-V05.json",
        "results/gf02/INDEPENDENT-PARITY-RECEIPT-STRESS-V05.json", "results/gf02/DEV-RESOURCE-MONITOR-V06.json",
        "results/gf02/SELECT-RESOURCE-MONITOR-V04.json", "results/gf02/STRESS-RESOURCE-MONITOR-V04.json",
        "reports/ABYSS-STRUCTURAL-ATLAS-V01.md", "contracts/STRUCTURAL-CONTRACT-GF02-V01.md",
        "reports/NEGATIVE-DATA-LEDGER-GF02-V02.md", "reports/SCOPED-ORGAN-DISPOSITION-GF02-V01.md",
        "reports/SCIENTIST-HANDOFF-GF02-V01.md", "reports/LIBRARY-REGISTRATION-STATUS-GF02-V01.md",
    ]
    proposal = {
        "schema": "abyss.gf02.library-registration-proposal.v1",
        "status": "prepared_not_submitted",
        "registration_type": "metadata-only proposed evidence",
        "proposed_local_key": "research:run:abyss-our-space-gf-02:gf02-20261211:a001",
        "key_status": "proposal label only; no Library key has been assigned",
        "campaign": CAMPAIGN,
        "qualification": "HOLD",
        "source_manifest": {"path": "SOURCE-MANIFEST-GF02-V02.json", "sha256": sha256(MANIFEST_PATH)},
        "artifacts": [record(ROOT / rel) for rel in proposal_artifacts],
        "submission_boundary": "No connected Library run-registration write operation was exposed in this session; no external write was attempted.",
    }
    proposal_path = RESULTS / "LIBRARY-REGISTRATION-PROPOSAL-GF02-V01.json"
    write_json(proposal_path, proposal)

    final_files = set(source_files)
    final_files.update([MANIFEST_PATH, proposal_path])
    final_inventory = [record(p) for p in sorted(final_files) if p.is_file()]
    write_json(RESULTS / "DELIVERABLE-SHA256-INVENTORY-GF02-V01.json", {
        "schema": "abyss.gf02.deliverable-sha256-inventory.v1",
        "campaign": CAMPAIGN,
        "count": len(final_inventory),
        "entries": final_inventory,
        "self_hash_note": "This inventory omits itself.",
    })

    print(json.dumps({
        "source_manifest": str(MANIFEST_PATH),
        "source_hashes": len(inventory),
        "proposal_artifacts": len(proposal["artifacts"]),
        "deliverable_hashes": len(final_inventory),
        "atlas": str(atlas_path),
        "qualification": "HOLD",
    }, indent=2))


if __name__ == "__main__":
    main()
