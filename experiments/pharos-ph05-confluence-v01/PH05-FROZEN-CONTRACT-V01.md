# PH-05 · Frozen Contract: Confluence — Cross-Organ Computational Cooperation

**Directive:** `PHAROS-PH05-CONFLUENCE-V01` · **Campaign:** `pharos-ph05-confluence-v01`  
**Anchors:** `note_4f6e0c16257845e4`, `note_4b80857704b04d0d`  
**Predecessor:** `PHAROS_PH04_CONSERVATION_OF_IDENTITY_COMPLETE_SCOPED` (`Cargo.lock`: `f4ac671c...`)  
**Pinned Memory Ascent Lineage:** commit `04e983a7fe989b36f9fc3117d77bfcbd68e9ce24`, tag `memory-ascent-bc1-03-numerical-successor-v02`  
**Status:** Frozen prior to PH-05 implementation and prior to any timed execution.

---

## 1. Protected Boundaries & Native Isolation
- Zero edits to `rust/`, PH-01..PH-04, GENESIS, Graph, First Breath, or BC1 release sources.
- New Confluence crate (`pharos-confluence`) and harness (`ph05-screen`) live solely inside `experiments/pharos-ph05-confluence-v01/workspace` with `#![forbid(unsafe_code)]`.
- No MCP services, HTTP/RPC servers, UI layers, BC1 schema changes, or independent identity/graph authority writing.
- Discovery Virus omitted cleanly (`DiscoveryVirusLane::Omitted { reason }`) as no compatible BC1-03 interface is admitted (`HOLD`).

## 2. Common Computational Language & Shared Evidence Environment
- **Explicit Acquisition Obligations (`ObligationKind`):** `DirectLexical`, `RegisteredIdentity`, `IdentityConditionedSources`, `StructuralWitness`, `ApproximateLexical`, `NumericalNeighbor`, `RegisteredGraphTraversal`, `CompoundComposition`, tracking `Requested`, `Satisfied`, `PartiallySatisfied`, `Refused`, `NotAttempted`, `Remaining`.
- **Typed Inter-Organ Information:** `Witness` (source-bound observation), `RankedHint` (`HEURISTIC_RECRUITMENT` only), `CandidateSuperset` (`SOUND_WITHIN_DECLARED_OBLIGATION` with proof prerequisite), and `MechanismOutcome` (distinguishing `CompletedEmpty`, `Incomplete`, `Refused`, `Unavailable`, `NotRequested`, `SkippedUnderPolicy`).
- **No Fabricated Atomic Cross-Organ Lock:** `ConfluenceEnvironment` records separate organ pins (BC1 store instance/namespace/heads, `LexicalGeneration`, GENESIS `GenerationSpec`, `Graph` topology/authority digests, `NumericalSpaceId`/`GenerationId`/`RepresentationId`, permission context digest, `ReadPolicy`) and revalidates currentness before returning `RequireCurrent` results.
- **Coordinate Joining & Permission Boundary:** Never join across organs via ordinals or equal payload bytes alone. All evidence resolution goes through Confluence's permission- and currentness-gated wrapper (`resolve_verified_interval_authorized`); raw `SourceProvider` interval resolution stays internal.

## 3. Six Cooperative Circuits & Bounded Scheduler
- **Circuits I–VI:** `GENESIS -> Pharos`, `Pharos -> GENESIS` (+ batched `occurrences_for_identities`), `Pharos -> Graph -> Pharos` (outgoing-only explicit; successor head via BC1), `First Breath -> Pharos`, `Pharos/GENESIS -> First Breath` (post-filter/completeness preserved; `STRICT_INTEGRITY_RETAINED__OPTIMIZATION_DEFERRED` honored), and `CompoundEvidence`.
- **Selective Bounded Scheduler:** Request deduplication across full state key, cycle/depth/work limits, shared `PreparedSource` & `EphemeralOccurrenceCache` invalidation (including previously-empty sources), and zero cross-organ tax on direct exact-only calls.

## 4. Scientific Hypotheses (H1–H6) & Hard 900.0 s Timed Ceiling
- Hypotheses H1–H6 tested across Comparison Arms **A** (Single organ), **B** (Independent union), **C** (Fixed sequential), **D** (Selective typed cooperation), and **E** (Equal-information unified orchestration) with sham/shuffled hint ablations. Negative results against Arm E are preserved honestly (`SUPPORTED_WITHIN_SCOPE`, `NOT_SUPPORTED`, `INCONCLUSIVE`, `NOT_TESTED`).
- **Hard timed experimental ceiling:** **900.0 seconds** outer monotonic wall-clock time (`PH05-BUDGET-LEDGER-V01.json`), distinguishing native host memory working set / private bytes from the standalone `bc1-03-numerical-gateway` 256 MiB Job ceiling.
- **Terminal Dispositions:** `PHAROS_PH05_CONFLUENCE_COMPLETE`, `PHAROS_PH05_CONFLUENCE_COMPLETE_SCOPED`, or `PHAROS_PH05_CONFLUENCE_BLOCKED`.
