# Generation rebuild parity V02

Disposition: **PASS_LOGICAL_CONTENT_ORDER_NONDETERMINISM**

The two isolated builds used the same 36,205-span corpus snapshot (`1ab93298116469c345da8ac4c9af013093d845f8eefedbb0f8547f73cadb54c5`).
The loaded graph records match exactly: 36,205 nodes, 1,718,558 typed edges (868,820 accepted), adjacency sets, counterevidence, all four indexes, and estimated graph memory (114,652,712 bytes).

The serialized graph files are both 292,465,817 bytes but have different SHA-256 digests. Canonical logical hashes show the difference is traversal/serialization order plus build timing, not a changed node or edge set. Ordered edge and adjacency hashes differ; their sorted-set hashes are identical.

The copied deployed gateway returned the same 8 exact hit rows, including rank and IEEE-754 score bits, for both generations; it reported the same TQ4 hybrid backend with no fallback. See the two query receipts for full results.

## Limits

This is a single one-span pair with existing embeddings reused, not the three-repeat workload or a full encoder rebuild. The native generation decoder is shared, while the canonical record comparison is independent of binary ordering. Both copied gateway runs recorded exit code 1 after returning the expected query response; the shutdown cause is unresolved.

Receipt: `receipts/GENERATION-REBUILD-PARITY-V02.json`.
