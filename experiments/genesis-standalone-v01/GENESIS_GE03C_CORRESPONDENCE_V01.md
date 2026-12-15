# GENESIS GE-03C · Synthetic paired-fixture correspondence

**Date:** 2026-12-03 (local)  
**Status:** bounded development demonstration passed; production and live-corpus qualification remain open  
**Parent:** GE-03 V01, `research:run:genesis-standalone:20261203-ge03-composition-v01:a001`  
**Authorization:** Owner authorized Option A, a fresh synthetic Phoenix development fixture, after the R05 lease gate stopped before adapter implementation.

## Result

GE-03C now demonstrates an explicit, revision-bound round trip between a real Phoenix `DocumentLease`, Phoenix-produced structural records, and its verified structural graph generation. It connects frozen `genesis-core` retrieval, GE-01 byte-coordinate replay, the Phoenix structural source map, the GE-02 graph providers, and reverse source resolution without inferring identity from matching text or numeric IDs.

The fixture and code are for offline development only. No R05 or operational workspace document was read or modified. No production graph or bridge was changed. NER and NLI were `NotRun`; no semantic relationship claim was evaluated.

## Fixture and identity bindings

The test creates two synthetic Phoenix workspace documents with identical UTF-8 content but distinct workspace entry identities (`doc_id` 6 and 7), each at revision 1. The text includes two chapters, CRLF, multibyte `Café` and fox emoji, a paragraph aligned exactly with a single sentence, repeated searchable content, and overlapping dynamic chunks. Phoenix workspace commits and leases, `phoenix-chunker`, the structural substrate, and `phoenix-document-producer` generate the paired structural and graph data.

Both leases have byte length 9,747 and content BLAKE3 `845069318db6b6763d940286f16fb793fbe19fc5fb57503a4adc91ab69c04ff6`. The identical digest does not merge the documents: the namespace, document ID, revision, typed region identity, local graph ID and generation binding all remain part of correspondence.

| Binding | Document 6 | Document 7 |
|---|---|---|
| PGG2 SHA-256 | `6746f86ed9b188b7e344611cf7771248592f3f8614de40dffd7f4f5a3b551c0e` | `f139136b07f99c36c6a39c045b566d375c2af13474e03482e091691d4482ff89` |
| Generation BLAKE3 | `023165614e356f61851b34a1db3fdee3f53397d85534b37e48ecf4b8eff50fd0` | `a49c01da80349475c6d11172ba75afd26e77127d8f3b3a111bb60ed2f7b70c1f` |
| Source-coordinate hash | `261ab1497d791f6d2150ea2bf12033cea33b1087c35426e35b92d14f728691ef` | `90e1da538da3e0b6ea8fc8bdb1ae309689072c5aec540f227f34dfa630143cd1` |
| Structural page BLAKE3 | `b17652ed99786f525e1bf356b3a4e069a6c77aa356ee0a106ef98f3d274c047a` | `6b77d2e26f2c97a2ab97aef2a0808895eaa6f3d4f46a9acca55851e856aed31e` |
| Nodes / structural edges | 248 / 239 | 248 / 239 |
| Sidecar SHA-256 | `dcbfdc1571968fb868a631c8f140f19a03ed0c89bdbaed5833e10297b51a74b0` | `7b4412ead580e67c9c4b467f6c89586782b9d72cdebab22ead4c1548e73446f3` |

Each document has 2 chapters, 6 paragraphs, 205 sentences, and 26 dynamic chunks. The fixture manifest records counts and digests but not the source text. The synthetic source documents, `.pnss`, `.phxgg2`, `.gcsr`, and retrieval index remain local under `fixtures/ge03c/paired-r04/`.

## Implemented correspondence boundary

`crates/genesis-compose/src/correspondence.rs` now validates the lease, namespace, source revision and digest, producer receipt, typed structural pages, source-coordinate hashes, parent indices and ranges, and the PGG2 generation binding before it creates any mapping. The identity tuple keeps `StructuralRegionKind`, producer-issued region ID, byte range, source binding, namespace-qualified graph ID, and pinned graph generation together. Same-range paragraph and sentence records remain distinct.

Forward resolution returns explicit resolved, ambiguous, unresolved, or rejected outcomes. It does not treat text equality, content hashes across documents, or raw numeric graph IDs as sufficient identity. Reverse resolution slices the verified lease bytes directly at the verified half-open UTF-8 byte range; it does not re-chunk. It also checks the requested generation and asks a source-permission resolver immediately before returning bytes.

The topology oracle is in `crates/genesis-compose/src/correspondence/oracle.rs`. It independently rebuilds expected typed edges from Phoenix structural parent/child indices and compares them with the verified PGG2 provider topology. This checks producer output against the Phoenix substrate, beyond agreement between two traversal representations.

## End-to-end evidence

The primary test retrieves the unique synthetic term through the frozen `genesis-core` index, obtains exact byte anchors through the GE-01 replay inspection, resolves the anchor to the typed paragraph, traverses paragraph-to-sentence edges with canonical BFS, and reverse-resolves each discovered node to the exact slice of the leased UTF-8 source. The transient CSR and parent-bound mmap sidecar return the same completion status, edge count and ordered visits. The independent source-topology oracle reports an exact match over 239 structural edges.

All 11 negative controls pass:

1. Valid paired documents establish correspondence and round-trip source bytes.
2. Same-range paragraph and sentence identities remain distinct.
3. Identical content in different documents never cross-links.
4. Wrong namespace is rejected.
5. Wrong revision and source digest are rejected.
6. Wrong PGG2 generation is rejected during reverse resolution.
7. Overlapping chunks without a unique region ID remain ambiguous.
8. Missing mapping remains unresolved.
9. A structural-only generation without review pages reports authority as unavailable.
10. Revoked source-read permission blocks reverse source resolution.
11. A nonzero edge-budget cutoff reports incomplete traversal while preserving valid resolved visits.

Final verification on the latest code:

| Gate | Result |
|---|---|
| `cargo test --workspace` | 95 passed, 0 failed |
| Scoped `genesis-compose` Clippy with warnings denied | Passed |
| `verify-source-freeze.ps1` | 13/13 frozen modules byte-identical |
| `W1-H / IDX-P1` frozen goldens | 7,120 checked, 0 mismatches |
| `W1-E / IDX-P1` frozen goldens | 7,120 checked, 0 mismatches |
| Combined frozen goldens | 14,240 checked, 0 mismatches |

The build used the configured external target directory `D:/phoenix-target-overgraph/genesis-standalone-v01`.

## Attempt history

Every attempt is retained; the last run did not overwrite or erase earlier outcomes.

| Attempt | Status | Result and disposition |
|---|---|---|
| `a001` | failed | 9/11 passed. The first draft incorrectly treated producer publication metadata as review authority, and its missing-map test assumption did not account for the heading being part of the sentence. Both findings were corrected. |
| `a002` | succeeded | 11/11 passed under the then-current validation. Kept as an earlier success; it is superseded for final qualification by the later stricter validation attempt. |
| `a003` | failed | 0/11 passed after adding exact page-parent validation; a paragraph parent was read from the wrong source record. The validator lookup was corrected, and this failed receipt is preserved. |
| `a004` | succeeded | 11/11 passed on the final stricter validation. The full workspace, scoped Clippy, source freeze and both frozen golden profiles also passed against the resulting code. |

The preceding R05 lease-gate stop remains a separate failed run and remains unchanged. It was not converted into this synthetic-fixture result.

## Limits and next boundary

This demonstrates bounded source/graph correspondence for a synthetic Phoenix fixture and the tested structural producer contract. It does not establish general graph transfer, semantic correctness, relationship entailment, authority integration, live R05 coverage, production readiness, performance or memory ceilings, or an end-to-end zero-copy lifecycle. The structural generation contains no review-authority pages, so authority remains explicitly unavailable.

The core freeze and golden identities remain intact. The `genesis-inspect` CLI remains deferred. Stop here for the requested dual-scientist review before that CLI is started.

## Retention

The Library registration is metadata-only. It may include hashes, sizes, statuses, source paths, code and report references. It must not upload or retain the synthetic document text, parsed workspace documents, `.pnss`, `.phxgg2`/`.pgg2`, `.gcsr`, or `genesis-core.idx` payloads. The local synthetic source and graph artifacts stay in the development fixture folder.
