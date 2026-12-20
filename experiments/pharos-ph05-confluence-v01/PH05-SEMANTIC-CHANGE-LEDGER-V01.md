# PH-05 · Semantic & Structural Change Ledger

**Campaign:** `pharos-ph05-confluence-v01`  
**Baseline:** `PHAROS_PH04_CONSERVATION_OF_IDENTITY_COMPLETE_SCOPED`

---

## 1. Protected Baselines Left Untouched (`0` Diff)

Verified via `git diff --stat`: zero files modified in:
- `rust/` (all Dragonfly & Chrysalis crates)
- `experiments/pharos-ph01*` .. `experiments/pharos-ph04*`
- `experiments/memory-ascent-bc1-02*`, `experiments/memory-ascent-bc1-03*`, `experiments/memory-ascent-ii-02d*`

---

## 2. Additive Changes Inside PH-05 Isolated Workspace Only

1. **`workspace/crates/pharos-lexicon/src/conservation.rs` & `identity.rs` (copied inside PH-05):**
   - Derived `PartialOrd, Ord` on `ReadPolicy` (`conservation.rs`) so `RequestDedupKey` maintains canonical deterministic `Ord`.
   - Exposed `pub fn encode(&self) -> String` on `IdentityRef` (`identity.rs`) for deduplication key serialization.
   - No breaking semantic changes; all 82 inherited PH-04 tests pass (`0` failures).
2. **New Crate `workspace/crates/pharos-confluence`:**
   - Added typed obligation/evidence contracts (`ObligationKind`, `ObligationStatus`, `RankedHint`, `CandidateSuperset`, `MechanismOutcome`, `ConfluenceWitness`, `CoordinateRelation`, `ComposedEvidenceItem`).
   - Added non-locking cross-organ pin & revalidation (`ConfluenceEnvironment`, `resolve_verified_interval_authorized`).
   - Added Circuits 0–VI (`circuits.rs`), bounded deduplicating scheduler across Arms A–E (`scheduler.rs`), and isolated worker bridge (`numerical_bridge.rs`).
3. **New Isolation Binary `worker-fb` (`ph05-numerical-worker.exe`):**
   - Wraps protected `memory_ascent_vector::wire::handle_frame` over stdin/stdout JSON frames so protected `blake3 = "=1.8.2"` never conflicts with `dragonfly-chrysalis`'s protected `blake3 = "=1.8.9"`.
4. **New Harness `workspace/harnesses/ph05-screen`:**
   - Implements all 7 Section 50 evaluation cases under one 900.0 s outer monotonic wall clock with OS process memory reporting.

---

## 3. Non-Promoted Semantic & Architectural Scope Notes

- Discovery Virus remains omitted (`DiscoveryVirusLane::Omitted`).
- In `Circuit III` (`circuit_pharos_graph_to_pharos`), when an authorized graph target carries no registered Pharos identity, Confluence emits a verified BC1 source-bound witness (`OrganId::MemoryAscentGraph`, `observed_identity: None`) rather than dropping the reachable document or fabricating an identity.
- Registry & workspace artifacts carry `authority_status: "proposed"`; no production deployment, release tag, or custody promotion is authorized.
