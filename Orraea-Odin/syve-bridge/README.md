# syve-bridge v0.1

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

- **Document ACL source.** The caller supplies `Bridge_Source{source_id, acl_mask}`. The bridge does not infer ACLs from
  graph nodes; they must come from the same `Source_Mutation` list that produced the revisions. Cross-checking against
  graph node masks is a follow-up.
- **Full rebuild per cohort.** No incremental updates. Build cost is not measured in v0.1; measure before any hot-path claim.
- **Whole-document handles.** `Text_Handle` covers the full body. Chunk or sentence handles (`Structural_Substrate`) are a follow-up.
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
