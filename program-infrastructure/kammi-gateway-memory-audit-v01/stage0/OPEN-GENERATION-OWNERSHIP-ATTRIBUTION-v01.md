# Open-Generation Ownership Attribution · Stage 0

**Run:** `stage0-open-generation-attribution-20261202-r01`  
**Disposition:** `STAGE0_ACCOUNTING_GAP_RECONCILED__NO_SERVING_CHANGE`  
**Generation:** `live-20261202T075535193Z`  
**Manifest SHA-256:** `7c8692066f678a3e7b15a9c6fb5cf59f17ee31320c9479663bcb727730da3c0e`

## Scope and method

The exact generation named in the supplied inventory was opened in isolated, one-purpose probe processes. QPS and WILD-02 were measured separately, three process runs per loader. The probe used the dev profile, counted bytes requested through Rust's global allocator, sampled Windows Working Set and Private Bytes at phase boundaries, and reported container capacities without printing document content. No embedder or retrieval query was run. The live gateway and its generation were not touched.

The capacity subtotal is a source-structure estimate, not allocator truth: it includes reported collection capacities multiplied by element sizes and nested String/Vec capacities, but not HashMap control bytes, allocator metadata, or every alignment detail. The allocator counter is process-wide. Windows process high-water values include executable and dependency mappings.

## Finding 1: WILD-02's estimator omits most resident structures

The runtime reported `graph_estimated_bytes = 23,045,576 B` (`21.98 MiB`). A direct capacity subtotal for the live graph was `77,269,846 B` (`73.69 MiB`), or `3.35×` that estimate. This is not a Private Bytes attribution; it is a measurement of live collection capacities and nested owned payloads.

The graph estimator in `experiments/phoenix-wild-02/src/proof_graph.rs` currently counts only node **length**, all-edge **length**, and a fixed 64-byte estimate per index key:

```rust
let estimated_memory_bytes = nodes.len() * size_of::<NodeProfile>()
    + all_edges.len() * size_of::<TypedEdge>()
    + (code_to_nodes.len() + alias_to_nodes.len()
        + concept_to_nodes.len() + entity_to_nodes.len()) * 64;
```

It omits adjacency vectors, counterevidence, nested node/profile strings and collections, index values, hash-table capacity, and all spare vector capacity. For this exact generation, `all_edges` had `329,178` items in `599,168` slots. `TypedEdge` is 56 bytes: the unused slots alone account for `15,119,440 B` (`14.42 MiB`), with a 54.94% fill ratio. The direct graph subtotal also includes the reported capacities for adjacency, nodes, and graph indexes.

The broader WILD-02 runtime subtotal was `122,138,998 B` (`116.48 MiB`), versus `59,477,032 B` (`56.72 MiB`) in the supplied inventory: a `62,661,966 B` (`59.76 MiB`) undercount. This is principally an accounting correction, not evidence of a leak.

## Finding 2: QPS's stats estimate is also below retained allocation

QPS reported `estimated_bytes = 22,552,863 B` (`21.51 MiB`). After the feed was dropped, the process had `25,455,763 B` live requested bytes; subtracting the probe's `24,345 B` process baseline gives approximately `25,431,418 B` (`24.25 MiB`) attributable to the retained index. The difference is `2,878,555 B` (`2.75 MiB`). This is approximate because the allocator counter is process-wide and the estimate is not an allocator census.

Building the index while the decoded feed remained alive raised requested Rust heap to `111,361,822 B` (`106.20 MiB`) at the peak, while the final index plus feed was `33,357,070 B` (`31.81 MiB`). Dropping the feed reduced live requested heap by about `7.90 MB` decimal. QPS therefore has a real construction high-water, separate from its retained index size.

## Reconciled inventory

Replacing the supplied WILD-02 and QPS estimates with the direct WILD capacity subtotal and the measured QPS retained-allocation estimate changes the owned inventory from `108,671,415 B` (`103.64 MiB`) to approximately `174,211,936 B` (`166.14 MiB`). This is a Stage 0 accounting reconciliation; it does not explain all process Private Bytes and should not be described as proving allocator fragmentation.

## Repeated measurements

| Isolated loader | Stable values across 3 runs | Median process peak |
|---|---|---:|
| QPS | 9,957 docs; 33,726 terms; 111,361,822 B requested-heap peak; 25,431,418 B estimated retained index | Private `126,558,208 B`; Working Set `95,973,376 B` |
| WILD-02 | 116,602,840 B requested heap after persisted decode; 124,285,768 B after runtime conversion; 126,382,920 B peak; 122,138,998 B capacity subtotal | Private `153,587,712 B`; Working Set `203,575,296 B` |

WILD-02 runtime conversion added `7,682,928 B` net requested heap after decoding; its peak was `9,780,080 B` above the decoded state. After dropping the state, the process returned to approximately `24 KB` live requested bytes. There is no evidence of retained per-generation state in this isolated open/drop check.

## Next engineering candidate, not executed

The most concrete low-risk candidate is to address `all_edges` spare capacity or improve its capacity planning, then compare an isolated candidate against the unchanged baseline. The measurable upper bound from this vector alone is `14.42 MiB`; actual process savings may be lower because `shrink_to_fit` can create a temporary copy and does not cover the other omitted structures. Before any edit, freeze and record the required five-query baseline outputs and digests. Then make one change, compare exact retrieval output parity, and measure both open peak and steady residency.

The previously proposed Tier 1A refresh changes remain separate. This Stage 0 probe did not modify serving code, run the refresh loop, load ONNX, or exercise retrieval. No Tier 1 change is authorized by this receipt.

## Retention and source integrity

The probe emitted only counts, capacities, timings, and process/allocator measurements. It created no parsed-document output. The pre-existing scratch generation was read in place and remains on disk; it was not uploaded or deleted by this run.

The temporary probe source was removed from `kammi-hybrid-runtime/src/bin` after execution. `generation.rs` remains byte-identical at SHA-256 `CA5864C9591323DAE10F21670A243FFD347CEE01F895FDB545BDCC285822E6D1`; `binary_persist.rs` SHA-256 is `885D9120BE35768941381BB33188CAD7807E0AC1368884E0A350C4B042FEB28D`. The reusable diagnostic source is retained alongside this receipt.

## Registration

This Codex session exposes only the read-only Library connection; no Worker write tool is available here. The report and receipt are local artifacts and are not claimed as Library-registered. A dry-run-by-default metadata registration handoff is included as `Register-Stage0Attribution-v01.ps1`.
