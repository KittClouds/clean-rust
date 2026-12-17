# CHIASMA BCI-00 · Inheritance Reconciliation V01

**Campaign:** abyss-chiasma-bci-00-inheritance-v01  
**Disposition:** PARTIAL · SCIENTIFIC QUALIFICATION HOLD  
**Scope:** reconcile predecessor evidence, export five mathematical passes, and define the admission boundary.  
**Execution boundary:** no BCI-01 run, no native build or campaign test, no integration, and no predecessor source was modified.
**Scientific contribution:** Myne · @Kammaria · Abyss / Our Space

## Decision

The five CHIASMA BCI-01 mathematical-pass Notebook records are pinned and exported byte-for-byte into the portable archive. The stored-f32 mutation-bound issue is **not closed**: the shipped Living Eye receipt bounds the requested delta, and the V02 engineering packet needed to establish a correction was not located in the inspected local sources or exact Notebook identities. The scalar control in evidence/STORED-F32-BOUND-CONTROL-V01.json confirms the under-bound counterexample. Keep mutation-derived certificates unresolved or invalidated until a primary V02 packet and an independently checked post-store bound are supplied.

This is a completed reconciliation with an explicit evidence gap, not a qualification or engineering GO. The bounded BCI-00 verifier passed 51 checks covering pass payload hashes/lengths, exact ZIP member bytes, cited predecessor source hashes, the predecessor baseline hash manifest, logical acquisition-byte products, and the f32 under-bound inequality. It did not rebuild or run the predecessor campaign or any BCI-01 code; see results/BCI-00-VERIFICATION-RECEIPT-V01.json.

## Source custody and pass archive

Five current shared ORRÆNIX R02 records were read at exact revisions. Their exported UTF-8 payload byte lengths and SHA-256 values match the Notebook metadata, with **5/5 exact matches**:

| Pass | Notebook record | Revision | Payload SHA-256 |
|---|---|---|---|
| I · Overlapping Eye / receipt legality | abyss-chiasma-bci01-mathematical-pass-i-v01 | r-orraenix-4e6fc00f22b901c4ad096ceef1db59b5b1817ad19c2c9f3bee70853945e9a965 | 0d374ba65c91732fc8c24011a6d451f1263641a374f5290ba1c01888ed124d6b |
| II · Language of Sight / Ocular Hull | abyss-chiasma-bci01-mathematical-pass-ii-v01 | r-orraenix-357be0367535bedc90a6ce6be7159fe8ac3b5cb9e7fab669dbfcbe3a567bbaae | c4077d7b98ba7261536caca46f28ebd73b6843f101918adb186bfa1af352227e |
| III · Many-Eyed Body | abyss-chiasma-bci01-mathematical-pass-iii-v01 | r-orraenix-0c681b8cafa31f7af9a73b736b9f007af255f73a6b308063e5c11c978c7eeb71 | 16522886104da1685bf61f39d0cd246d8f88a0bf54e8dedc2336ab709b829644 |
| IV · Geometric Eye | abyss-chiasma-bci01-mathematical-pass-iv-v01 | r-orraenix-5e475899b5597bb3ce6cbcac83ab1dac9b67d1a083bcccf25e6ef92d1e53ff1d | f32e3a2fda02210c845aabfcc0a6c9ee059e47ddec9884549da05413a6e3d86d |
| V · Ocular Compiler | abyss-chiasma-bci01-mathematical-pass-v-v01 | r-orraenix-e4aae58b9f660eeb45f77062469b87a71251bc5a355c297fa74a038a9bb999a4 | 9ad71df3910fbb6851e01b99c8eb7c3c278e769d26bc6b6b65d8258118d4575c |

The bundle is a new portable export of these Notebook records. It is **not** the historical Physical Eye or Living Eye V01 archive, and does not claim to recover their original Python scripts/results. The ZIP includes the five payloads, MANIFEST.json, and README.txt; archive SHA-256: b7863ea1ff82243dfeb9e6b3c1481cbf0369f0ff81dc4bf5e8cd4d3e0a6becc4. Notebook records are references; the ZIP remains local binary custody.

## Living Eye V01 arithmetic reconciliation

The pinned local V01 obligation audit and its receipts say the shipped grow_expansion expression was not TwoSum and its exact-real reference discarded low-order terms. On the audit's exact-integer comparisons, the shipped path had:

- 9,682 / 10,380 pairs not correctly rounded; 7,640 / 10,380 outside its claimed ±2 ulp enclosure.
- 5,816 / 11,020 retained intervals not enclosing the exact value.
- 12 delivered exact scores not correctly rounded.
- 3,451 / 20,000 exact ties reported unequal and 4,341 / 20,000 one-ulp differences misordered.
- 18 / 18 delivered rankings still matched, and witness-path errors were zero. Thus ranking parity did not validate the shipped score/certificate claims.

The local corrected-fork receipt reports zero arithmetic, interval, score-rounding, and witness mismatches on those same audit checks. Cold restart is a separate correction: the arithmetic-only fork remained record-identical in 7 / 18 and byte-identical in 0 / 18; the float_roundtrip fork reached 18 / 18 for both. The local original-hashes-before manifest matches the inspected original LE01 and LE05 source hashes; the original predecessor files remain unchanged. These are predecessor audit results and local source checks; BCI-00 did not rebuild or rerun that campaign.

## Stored-f32 mutation-bound obligation

The V01 source at src/le05_inhabited_eye.rs converts each supplied delta to f64, sums its absolute value outward, and passes that requested-delta allowance to the retained anchor. The obligation report explicitly says the two edited rows in its fixture passed but that this does not prove the general case. The local original and corrected LE05 files are byte-identical (SHA-256 c713d1f9a0b63f2828842b6778628f6a3536ed1f1b31d005470cc92c715081c6), so the correction fork did not close this obligation.

The isolated scalar control stores f32(1 + f32(9e-8)). The old value is 1.0; the new stored value is 1.0000001192092896; the exact realized change is 1/8388608 = 1.1920928955078125e-7. The stored request is 9.000000034120603e-8. With query coordinate q=1, the score change exceeds the requested-delta bound. A separate 1e-8 control rounds to no stored change. Therefore the receipt must bind a conservative bound on **new stored value minus prior stored value**, not on the requested edit.

A future implementation may establish this with pre/post stored f32 bit patterns bound to source generation and row, exact or rigorously outward-rounded per-coordinate differences, an outward-rounded query-weighted sum, dimension/finiteness/overflow checks, and atomic invalidation/refusal on missing or stale evidence. For f32 query values, promote exactly to f64 and round each nonnegative difference/product/sum outward; an independent dyadic oracle should verify the implementation. This is a contract for future admission, not evidence that V02 implements it.

## Acquisition and observation claim reconciliation

The 2026-12-14 local LE05 rerun receipt covers 865 rows, 768 dimensions, 552 edges, 12 queries and six steps; reported parity mismatches: 0. It records:

| Instrument | Structural acquisitions | Exact-score vector acquisitions | Logical vector payload |
|---|---:|---:|---:|
| Fresh exact | 5,190 | 134 | 411,648 B |
| Structural-first | 1,743 | 30 | 92,160 B (derived) |
| Coupled | 997 | 867 | 2,663,424 B |

The vector-byte figures are the recorded counts multiplied by 3,072 logical bytes per exact vector; BCI-00 independently checks those products. They are logical payload accounting, **not measured physical I/O**. Coupled has fewer structural acquisitions than Fresh but over six times the exact-score vector acquisitions and bytes. These results do not support a blanket selective-acquisition savings claim.

The predecessor audit also finds the shipped Pass III CoupledIntObserver uses a different selection policy from the original mathematical instrument; its acquisition totals are therefore not a like-for-like comparison. A native TQ4 enclosure receipt shows 0 / 10,380 interval violations on this cohort, but median width 0.3444 and median-query rows not excluded from top-10: 865 / 865. Validity on that cohort did not yield useful pruning. None of these results establishes cold storage traffic, hardware-independent economics, or the V02 design.

## V02 packet search and exact boundary

Exact Notebook identity lookups for abyss-living-eye-v02-engineering-packet-v01 and abyss-living-eye-02-engineering-packet-v01 returned unavailable. The bounded Notebook listing and lexical searches did not expose a matching V02 engineering packet; lexical search reported partial results. Targeted local file-name searches under the Living Eye V01, obligations V01, Physical Eye V01, Downloads, Desktop, and supplied attachment directories found no V02 packet; the only matching local name was the V01 obligations helper scripts/packet.py. This is a bounded search result, **not proof that no packet exists elsewhere**.

### Safe to carry into a later engineering review

- The exact five pinned CHIASMA mathematical-pass payloads in the archive.
- The Living Eye V01 and obligations-audit artifacts as historical controls, with their own source hashes and limitations.
- The derived mutation invariant: receipts must bound realized stored changes; otherwise mutation-dependent numerical certificates remain unresolved/invalidated.
- The reported acquisition counters only with their original cohort, query, policy, and logical-byte boundaries.

### Still required before relying on a Living Eye V02 implementation

- The complete V02 engineering packet with stable identity, revision, hashes, source, tests, and execution receipts.
- A V02 mutation receipt that binds the pre/post stored f32 state and proves the realized-change bound for all admitted edits, including rounding-to-zero, upward rounding, cancellation, nonfinite/overflow refusal, and generation mismatch controls.
- Independent arithmetic/reference parity for the V02 code and explicit cold-restart identity evidence.
- Matched acquisition comparisons using identical policy, task/output contract, source generation, and cost boundary; distinguish logical acquisition from bytes actually read.
- Independent scientist review before any qualification or admission decision.

**BCI-00 result:** PARTIAL; source export complete, predecessor arithmetic/acquisition claims reconciled to local receipts, V02 and stored-f32 implementation evidence unavailable/open. **Scientific qualification: HOLD.** No BCI-01 work or integration was started.
