# PH-04 · Permission & Pre-Acquisition Isolation Contract

**Campaign:** `pharos-ph04-conservation-of-identity-v01`  
**Modules:** [source_provider.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/source_provider.rs), [recognition.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/recognition.rs), [conservation.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/src/conservation.rs)  
**Verification:** [conservation.rs](file:///C:/code%20land/clean-rust/experiments/pharos-ph04-conservation-of-identity-v01/workspace/crates/pharos-lexicon/tests/conservation.rs)

## 1. Pre-Acquisition & Multi-Stage Permission Revalidation
`SourceAccessContext` enforces explicit authorization at four defined pipeline points (`PermissionCheckStage`):
1. `BeforeEnumeration`: Denied resources are excluded from authorized head lookups (`occurrences_for_identities` marks `MultiSourceIncompleteReason::PermissionDenied` instead of claiming absence).
2. `BeforeRead`: Checked before calling `read_verified_revision` or `PreparedSource::prepare_checked`; denied resources produce **0** BC1 payload reads (`read_calls == 0` verified in tests).
3. `DuringAcquisition`: Revalidated after loading source bytes and before computing candidate interpretation/composition.
4. `BeforeReturn`: Final revalidation before returning resolved `ConservedAcquisitionResult`, `ReverseOccurrencesResult`, or `ThreeEyesResult` (historical reads under `AllowHistorical` still fail closed on current denial).

## 2. Pre-Budget, Pre-Selection Hidden Candidate Isolation
`recognition::recognise_prepared_filtered` filters against `allow_identity` & `allow_association` inside the scan/expansion loop **before**:
- incrementing visible literal occurrence counts (`budget.max_literal_occurrences`),
- consuming candidate slots (`budget.max_candidates`),
- running Stage 5 S-14 leftmost-longest span selection or canonical vs alias tie-breaking.

Accordingly, hidden identities cannot suppress visible shorter spans (`Harbor` under hidden `Secret Harbor`), cannot tie-break visible aliases (`Twin`), cannot exhaust public result budgets, cannot trigger `CLASS_EXACT_HIT` structural anchor activation, and do not leak counts or diagnostic provenance.

## 3. Cache Isolation & Scope Limitations
- Every `EphemeralOccurrenceCache` entry includes `access.context_digest()`; switching access policies produces an immediate cache miss and isolated evaluation without rebuilding Aho-Corasick automata.
- **Explicit Scope Boundary:** Verification exercises controlled fixture contexts (`ControlledAccessContext`) in unit/integration tests; no production OS/service authentication fabric or side-channel immunity beyond observed API outputs is claimed.
