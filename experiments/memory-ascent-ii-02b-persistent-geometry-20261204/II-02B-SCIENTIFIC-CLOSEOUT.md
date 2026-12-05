# II-02B · Scientific Closeout

**Measured candidate:** `II-02B-DEV-V05`  
**Disposition:** `II_02B_PERSISTENT_GEOMETRY_COMPLETE__READY_FOR_SCIENTIFIC_REVIEW`

## Finding

The existing SQLite resource/revision/relationship/commit substrate can retain, publish, reopen, retire, restore, and computationally activate TurboQuant generations without a schema extension or another persistent service. P1 establishes the simplest functioning integration: native PHXEM001 and PHXTQ001 payloads remain authoritative in SQLite; the current quantized generation reopens and produces the same candidate and exact-rerank outputs as the mapped reference.

P2 is also correct on this bounded fixture, and it proves the exact kernel can operate on a bounded candidate-local slab rather than owning the complete exact vector population during the P2 phase. This was corrected and explicitly measured in V05: the fixture holds only a digest/count oracle, P0 mappings are released before P1, and P1 full exact owners are dropped before P2. The process-level working-set sample remains a whole-run measure and is not a heap-only estimate of the P2 phase.

P2's integrity-preserving selective reads are expensive because each range batch rehashes the entire exact payload. It returns 25% of the dense vector bytes but spends roughly 19–21 ms per query on verified exact acquisition. Do not promote it as a latency improvement. P1 has higher activation cost than P0 in this sample but is simple, durable, and bit-exact. For this 4,096 × 768 fixture, retain P1 as the reference integration and P2 as a memory-oriented option whose current integrity/read economics do not justify default use.

## Evidence and limits

- V05 release run: exit 0; executable SHA-256 `0CAAB9FBEC6E9CCBB15D9EA3C13169A4EE1169CC1E12553A19D63B32E9D56C97`; 2,647,040 bytes.
- 10/10 publication/lifecycle controls passed; all interruption controls passed; backup restore reactivated the 4-bit generation, resolved an ordinal to its pinned source revision, and matched the exact payload digest.
- Successor suite: 3 integration tests, 8 adapter unit tests, 1 owned-activation integration test passed; warning-free workspace Clippy.
- Inherited BC1-02 suite: 16 tests passed (7 correspondence, 3 interruption/recovery, 6 persistence). First invocation omitted its required fault-injection feature and failed to launch its child; rerun with the documented feature passed.
- Sampled whole-process peak working set: 81,870,848 bytes, sampled at 5 ms; main process only, not private committed memory, heap peak, or child-process aggregate.
- SQLite final snapshot: 71 resources, 72 revisions, 9 payloads, 200 relations, 3 commits; DB/backup each 18,157,568 bytes; WAL 0 and SHM 32,768 bytes at observation.
- No model, gateway, production data, production install, or GENESIS was started or modified.

All vectors, sources, queries, and results are deterministic synthetic fixtures. No result establishes semantic retrieval quality, real embedding performance, production suitability, universal format portability, power-loss recovery, access-control qualification, or scale beyond the tested population. The two fitted/physical widths and 16 queries per width are an engineering probe, not a broad statistical performance qualification.

## Recommendation and stop boundary

Accept the persistent geometry integration for scientific review. Preserve P1 as the minimum useful persistent vector path. Preserve P2's candidate-local memory behavior and its measured full-rehash cost as a negative economic result. Improving selective integrity would require a separately justified integrity design; this directive does not commission one. Stop here. Do not begin II-02C or II-02D, add a retrieval engine, or connect the gateway.
