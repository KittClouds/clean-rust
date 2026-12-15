# ORRÆA · Kammi Library V2 Inheritance

## 1. Inherited Responsibilities from Kammi V3 (`kammi-v3`)

From `program-infrastructure/kammi-v3/crates/kammi-v3-core` and `kammi-v3-graph`:
- **Namespace Firewall Separation:** Kammi V3 enforced `Namespace::{Research, Agent, Phoenix, Custody}` and `PrincipalRole::{Reader, Worker, Reviewer, Custody}` so workers can file `Proposed` research/agent records while only `Custody` promotes to `Verified`/`Governing`.
- **ORRÆA Library V2 Implementation:** Preserved natively via `DomainKind::ScientificLibrary`, `Family::Scientific` (`Campaign`, `Experiment`, `Run`, `Attempt`, `Qualification`, `NegativeResult`), `Family::Operational` (`Receipt`), `Family::Epistemic` (`Claim`), `Family::Custodial`, and `MemberRole::Custodian`.
- **Canonical Keys Without Collapse:** `legacy_identity` maps original Kammi keys (e.g. `research:run:*`) cleanly to `RecordKey`. Two runs with identical byte payloads deduplicate physically in `payload` while remaining strictly distinct `resource` and `typed_record` identities.
- **Negative Results & Pain Signals:** Negative/null experimental results are first-class `ScientificKind::NegativeResult` records; empirical failures link via `MemoryRelationInput` (`derived_from`, `pain_for`, `contradicts`, `supersedes`) with mandatory `rationale`.
- **Exact Evidence Citations:** Artifacts and receipts bind to claims/runs via `source_binding` (`Utf8Bytes` or `BinaryBytes`), verified at write time against immutable `payload` digests and UTF-8 scalar boundaries.

## 2. Clean Separation from Physical Legacy Storage

Whereas Kammi V3 relied on `mentedb-storage` / `mentedb-graph` + external JSON indexers (`kammi-live-library`), ORRÆA Library V2 anchors canonical metadata, immutable artifacts, authority transitions (`authority_history`), and provenance edges inside a single transactional SQLite store without duplicating live Library indices or altering live Kammi V3 databases.
