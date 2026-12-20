# ABYSS · The Wild Body · Bounded terminal atlas

**Campaign:** `abyss-wild-body-01-v01`  
**Contributors:** Myne · @Kammaria · Abyss / Our Space  
**Disposition:** partial bounded evidence; qualification HOLD

## Native result

On the frozen 24-note local mirror (69,553 payload bytes; 77,213 bytes including 7,660 framing bytes), Rust direct scan and hashbrown side-index lookup agreed on all 48 exact ID/title tasks: 48 matches, zero mismatches. The selected spans reference 139,106 logical payload bytes in total; per-task output copying was not timed.

The final release run reported 31 counterbalanced warm mapped samples per arm: direct header scan median 4,134 ns/task and p90 4,578 ns; hash index median 16 ns/task and p90 28 ns. One index-build observation was 13,500 ns, and estimated key/value bytes were 2,669 (excluding bucket slack, allocator metadata and shared record descriptors). This is a narrow lookup result; pack/index construction, physical storage traffic, cold reads, delivery, and full source validation are not in that comparison.

Exact payload-span/block intersections touched 151 blocks at 512 bytes, 19 at 4 KiB and 5 at 16 KiB. With setup-equivalent cost 0 or 128 bytes, 24 separate reads remain. At 4,096 or 16,384 bytes, the exact coalescer merges to one 76,860-byte span, adding 7,307 bytes and covering nearly the whole local pack. Setup values are model assumptions, not device calibration.

The local 24-leaf Merkle instrument passed 48 selected checks; the independent Python verifier passed all 24 proofs. Wrong generation, identity, revision, root, missing sibling, and selected-corruption controls refused. Unrelated corruption left selected-record authentication valid but changed the whole-image SHA-256. No R02 authority or whole-payload integrity guarantee follows.

A W3 one-byte mutation rewrote a full 77,213-byte local pack. The predecessor stayed unchanged and both generations (154,426 bytes) were retained. There was no concurrent publisher, interruption/recovery or reclamation test.

An exact W3 finite-world oracle (8 worlds, 3 binary observations, 2 equal-cost blocks) produced 12/8 adaptive cost when the root and common branch shared a block, versus 16/8 fixed acquisition. A different layout and an all-observations-required control both cost 16/8. Python independently matched the oracle. No real conditional path was measured.

## Empirical questions

- **WB-Q01 locality:** unavailable; no genuine retrieval traces or original physical placement.
- **WB-Q02 precision:** unavailable; no admitted numerical body or score-margin trace.
- **WB-Q03 candidates:** unavailable; no actual typed graph or relationship-filtered task. Exact ID/title tasks are excluded.
- **WB-Q04 revisions:** one changed document body was visible in 24 bounded histories (one line, +8 bytes); no task/certificate binding, so invalidation frequency is unresolved.
- **WB-Q05 authentication:** unavailable for genuine acquisition; only local selected-proof controls were run.
- **WB-Q06 conditional paths:** unavailable; no real path histories.

The complete cost ledger, question crosswalk, missing-evidence ledger, organ registry, integrated arm matrix and camp receipts are local companion artifacts. R02 views were bounded; no complete Notebook/Library census is claimed.
