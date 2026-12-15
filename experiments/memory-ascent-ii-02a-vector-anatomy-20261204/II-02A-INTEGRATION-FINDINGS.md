# Memory Ascent II-02A · Integration Findings

## Finding

TurboQuant can fit the Coordinate Foundry's identity model without turning quantized ordinals into persistent identities. The durable key should remain a Memory Ascent resource/revision and occurrence identity. A generation-local row number is only an address inside one immutable quantized generation.

The local `.phxe1` row record already carries a usable legacy bridge (`subject_id`, `source_id`, content hash, source byte interval, ordinal and dimension), while `.phxq1` carries ordered subject IDs plus artifact/generation/source-set/model/configuration hashes. Those hashes are consistency bindings, not signatures, authentication, permission or proof of semantic correctness. The current sidecar does not itself carry the full Memory Ascent resource/revision/typed-occurrence passport.

## Smallest persistence mapping

Continue with BC1-01's single SQLite database and its existing `payload`, `resource`, `revision`, `relation`, and `commit_log` responsibilities. Reuse the BC1-02 immutable representation-passport pattern; no reason for a second catalog, graph database, vector database, or new authoritative store was found in this bounded workload.

One published vector generation should bind:

- An immutable collection/membership revision and exact input source revisions.
- Embedding producer identity, model and asset hashes, preprocessing/pooling/normalization configuration, dimension, metric, query/document role and any chunker/tokenizer contract that affects the vector space.
- Typed source-occurrence identities and their exact source revisions plus byte intervals where applicable.
- Ordered generation-local ordinal-to-occurrence correspondence; reject duplicate ordinals, dangling members and wrong-source bindings.
- Immutable exact backing and quantized artifact payload revisions, exact payload hashes and declared supported operations.
- The quantizer, rotation, codebook and binary format identities needed to regenerate/interpret derived state, and explicit validity conditions.

Store these as ordinary immutable payload/revision resources, link them with version-bound relations, and publish the passport, representation, relationships, active head and commit receipt in one short SQLite transaction against expected generation and input-population revisions. Generate vectors and quantized bytes before the write transaction. Use BC1-02's stale/current/historical/unavailable/invalid distinctions. An ordinal must always be resolved with its generation identity.

Identical vector bytes or quantized codes may be content-deduplicated only under BC1-01's payload policy; this must not merge resource, revision, occurrence or generation identities. A content hash must not act as authorization.

## Access strategy and actual constraint

The existing implementation is file-backed. It maps and verifies all sections during open, and exact reranking expects the full dense exact vector slice. BC1's gateway stores payloads in SQLite and has mmap disabled; the current `VerifiedQuantizedIndex::open(path)` cannot directly consume a SQLite BLOB or a bounded reader. Thus the present mmap path cannot simply be pointed at the authoritative database payload without an adapter or a new access contract.

The 4,096 × 768 probe confirms a compact sidecar and useful AVX2 scan. It does not establish a large-corpus or SQLite page-cache design. For a first stored-generation prototype, preserve the exact authoritative BLOBs in SQLite and test either (a) a bounded owned immutable activation of the quantized sidecar, with typed exact-row acquisition for reranking, or (b) a rebuildable, non-authoritative file projection whose hash/revision is checked against SQLite at activation. Do not call the projection a second authority. Compare its full activation/copy/validation and cleanup costs against bounded SQLite BLOB reads before selecting it.

At 4,096 rows, the current `f32` vector slab is 12,582,912 bytes; the `.phxe1` page is 12,976,512 bytes. The 2-bit and 4-bit sidecars are 836,096 and 1,622,528 bytes. A 64-row shortlist at 768 `f32` coordinates is about 192 KiB before scratch/metadata, making selective exact fetch plausible, but the current rerank API does not implement it. That byte count is arithmetic from the tested geometry, not a measured SQLite-access result.

Every open hashes the complete mapped source sections and sidecar sections. This is a correctness feature and an activation cost. A future selective-access path must preserve a clear integrity contract: either verify an immutable snapshot once and pin it, or verify fetched exact ranges against a previously authenticated manifest plus per-range integrity data. Do not quietly compare an unchecked partial read with whole-artifact verification.

## Gateway/model boundary

No embedding model or inference provider is required for quantized search itself; this investigation deliberately used precomputed vectors. Keep model loading and embedding production out of the BC1-03 native gateway. No additional process is justified by these measurements alone. The vector generation can be an explicitly activated computational resource over the same SQLite authority, but its activation, ownership and memory lifetime need a measured II-02B design.

## Open design questions for a separately authorized successor

1. Can a small owned packed representation be read and verified from SQLite without a temporary file, while retaining fast packed scans?
2. Can exact reranking accept a candidate-row provider so only shortlisted vector ranges are acquired, without converting a selective operation into hundreds of tiny database calls?
3. What immutable snapshot/integrity policy permits safe reuse across query batches and after process restart?
4. Should Memory Ascent persist a canonical architecture-neutral vector/quantized format, or explicitly scope the current files to supported native targets?
5. What workload justifies 2-bit versus 4-bit, given that 2-bit's advantage is smaller storage and weaker raw ordering, while 4-bit improved fidelity in this probe?

These are successor questions, not work started by II-02A.
