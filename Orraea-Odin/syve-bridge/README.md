# syve-bridge v0.3

Additive bridge package (`package syve_bridge`) that wires the frozen Ring 2 lexical core (`syve-weave` v0.1,
built on `syve` v1.3) to the Pharos source table and cohort publication.

**Status:** engineering v0.1, `proposed` / `HOLD`. Not a production freeze. Owner GO 2026-12-17 (Path 1B).

## Scope

- Creates: `src/bridge.odin`, `src/bridge_test.odin`, `README.md`, `scripts/receipt.py`, `SYVE-BRIDGE-RECEIPT.json`(+`.sha256`).
- Edits: none outside this directory.
- Read-only imports: `../../syve/src`, `../../syve-weave/src`, `../../pharos-substrate/src`, `../../pharos-ingest/src`.
- Out of scope: Ring 3 `syve-span` and Ring 4 `syve-resolve` (both parked on HOLD); persistence (`pharos-ingest/vault_bridge`);
  incremental posting updates; any `rust/` or `rust-native/` work.

## Contract

1. **Build model.** `bridge_build` indexes one published cohort into an immutable index. Each cohort publish is a full
   rebuild through `weave_build_index`. Queries run inside one acquired reader cohort (`ing.acquire_reader_cohort`);
   the index's `cohort_id` must equal `view.meta.cohort_id`, otherwise the query fails closed (`Cohort_Mismatch`).
2. **Documents.** The current, non-withdrawn revision of each source. Tokenisation happens entirely inside
   `syve-weave`; the bridge passes the body text as field 3 and empty strings as fields 0 to 2. Field weights are
   `{4.0, 2.0, 1.5, 1.0}`, the Ring 2 default.
3. **Profile.** `ZF_BXQ_Plus` scorer, `COV_RIDF_LIN` coverage, `Group_Adaptive` mode. This is the frozen Ring 2
   strongest-overall profile `R2_E_ZFBXQ_RIDF` (S01 nDCG@10 0.8034 in the Ring 4 run).
4. **Pre-retrieval ACL.** The principal mask is passed as `query_acl_mask` to `weave_search_text`. Syve's per-posting gate
   `(acl_mask & principal) != 0` runs before any candidate is scored. Principal `0` admits nothing.
5. **Output is snippet-free.** Each hit is a `Text_Handle{rev_id, 0, byte_len}`. Text never leaves the bridge.
6. **Read_Policy, enforced at query time against the live source table.**
   - `Require_Current`: superseded (`Stale`) and withdrawn revisions are dropped.
   - `Allow_Historical`: superseded revisions are returned with status `Stale`. Withdrawn revisions are always dropped.

## ACL semantics gate (passed before code, 2026-12-17)

| Package | Predicate | Result |
|---|---|---|
| `syve` (`scorers.odin:57,74`) | admit iff `(dh.acl_mask & query_acl_mask) != 0` | reference |
| `pharos-graph` (`traversal.odin:239,257,284`) | admit iff `(node/edge.acl_mask & principal_acl) != 0` | identical |
| `pharos-eyes` (`eyes_orchestrator.odin:220`) | deny iff `(h.acl_mask & principal_acl) == 0` | identical |
| `pharos-graph` edges (`traversal.odin:354,385,433`) | an edge also needs both endpoints authorised | stricter, only for graph traversal, not document admission |
| `pharos-ingest` `pipeline_apply.odin:433,465,493` | derived records take `a.acl & b.acl` | intersection; not relevant to document-level admission |

Conclusion: for document admission the predicate is the same in all packages. Edge and derived-record rules are
stricter and do not apply to v0.1.

## Known limits (v0.1)

- **Document ACL source.** The caller supplies `Bridge_Source{source_id, acl_mask}`. v0.2 cross-checks each document
  against its partition's graph node masks at build time (`bridge_build_checked`); see the v0.2 section below.
- **Full rebuild per cohort.** No incremental updates in v0.1. v0.2 measured the cost; v0.3 adds persistence and an
  experimental delta tier (see below).
- **Whole-document handles.** `Text_Handle` covers the full body in v0.1. v0.3 adds lazy paragraph handles (see below).
- **Pre-retrieval oracle.** The brute-force oracle ranks an all-admitting mask and post-filters. It checks the gate against
  the engine's own scores. It does not check the scorer itself, which is Ring 2's responsibility.

## Tests (`odin test`, `-o:speed -microarch:native -vet -vet-packages:syve_bridge`, bounds checks on)

- **V1 cohort acquire/release parity** (real `pharos-ingest` pipeline): a cohort-bound query equals a query on an
  independently built index; a mismatched cohort fails closed; `active_readers` balances after release.
- **V2 stale and withdrawn policy**: `Require_Current` drops superseded and withdrawn revisions; `Allow_Historical` labels
  superseded revisions `Stale` and never returns withdrawn ones.
- **V3 ACL fuzz vs brute-force oracle**: 200 queries × 6 principals against 500 sources; 0 leaks, 0 mismatches.
- **V4 zero warm query allocations**: `mem.Tracking_Allocator` count across 50 warm queries.
- **V5 mutation sensitivity**: with the ACL bit inverted in the index, the leak detector fires.

## v0.2 (a002): graph-node ACL cross-check and rebuild cost

- **Seam.** `Graph_Node` carries `acl_mask` and `owner_part` but no `source_id`. A source's nodes are those whose
  `owner_part` is the source's partition id, so the caller supplies `[]Source_Partition` (from the same mutations).
  The graph mask of a document is the intersection of its live nodes' masks; registry entity nodes are ignored.
- **`bridge_build_checked`** rejects the whole build (`.Acl_Graph_Mismatch`, no index) if any caller ACL grants a bit
  the graph mask does not (`.Subset`) or differs from it (`.Strict_Equal`). `Ungraphed_Policy` decides documents with
  no live node (`.Allow_Caller_Acl` or `.Deny_Fail_Closed`); both are counted in `Bridge_Build_Stats`.
- **Rebuild cost** (checked build p50): 1K 120 ms, 10K 1,127 ms, 50K 5,097 ms. 50 ms is crossed at about 420 documents.
- **Tests V6-V8**: graph/caller parity, stale-caller revocation fails closed, ungraphed accounting.

## v0.3 (a003): SYVF01 persistence, lifecycle admission, lazy spans, experimental delta tier

- **SYVF01** (`src/persist.odin`) mirrors PHGX01: 64-byte-aligned header, descriptor table and sections, a BLAKE3 digest
  per section and a generation hash over header and table. Every byte is either hashed or required to be zero. The
  checked open also validates counts, term block ranges, block headers and namespace pairs. Output is deterministic.
- **Warm open** is zero-copy for every array: the file is read once into a 64-byte-aligned buffer and the index slices it.
  `ns_term_map`, the one map on the query path, is rebuilt from a sorted pair section; the build-time maps
  (`ext_to_int`, `term_hash_map`) stay empty on an opened index. So open is not parse-free: the map rebuild and BLAKE3
  verification are its main costs.
- **Admission** (`bridge_open_or_rebuild`) serves a file only if it verifies, its stamp `(bc1_commit_id, vault_epoch,
  generation_id)` and input digest (BLAKE3 over admitted source id, ACL, revision digest and length) match, its ACL
  options match, and the graph ACL cross-check passes again. Revision ids are rebound to the current table. Otherwise it
  rebuilds and replaces the file atomically (write tmp, sync, rename). A refused build serves nothing and leaves the file.
- **Lazy span handles** (`src/spans.odin`, `bridge_query_spans`): ranking is unchanged; each final top-k hit is parsed
  with `pharos-substrate` and its best paragraph (information mass of covered query groups, same namespaces as Ring 2)
  becomes `hit.span`. No span postings are indexed.
- **EXPERIMENTAL delta tier** (`src/tiered.odin`), off by default: base plus one delta rebuilt per edit batch, explicit
  tombstones, full merge above a ratio or on a permission-epoch change. Edits apply in about 0.4-11 ms instead of a full
  rebuild, but rankings drift from a full rebuild because delta and base use separate term statistics. Do not use it
  where results must equal a full rebuild.
- **Tests V9-V14**: round-trip parity and determinism, corruption fails closed, lifecycle admission (including a
  simulated restart), span handles, zero warm span allocations, delta-tier safety.
