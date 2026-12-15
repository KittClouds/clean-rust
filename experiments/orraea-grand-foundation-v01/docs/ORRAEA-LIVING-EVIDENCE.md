# ORRÆA · Living Evidence Architecture (`III-C`)

**Implementation:** [evidence.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/evidence.rs)

---

## 1. Four-State Evidential Model (`EvidentialState`)

Every maintained `Epistemic::Claim` (`orraea/living-claim/v1`) computes its live evidential status strictly from inspectable active `Supports` and `Opposes` justification groups (`OR`-of-`AND`):

| `EvidentialState` | Meaning |
|---|---|
| `Supported` | At least one active `Supports` justification group has all premises and negative checks satisfied, and zero `Opposes` groups hold |
| `Refuted` | Zero active `Supports` groups hold, and at least one active `Opposes` group holds |
| `BothSupportedAndRefuted` | Both an active `Supports` group and an active `Opposes` group hold (explicit conflict preserved!) |
| `Unknown` | Neither support nor opposition is currently established (e.g., withdrawn premise, unresolved dependency, invalidated negative check) |

---

## 2. Core Operations & Safety Rules

- `publish_claim`: Registers an initial claim node and its `maintained_artifact_state` row (`EvidentialState::Unknown`).
- `evidence_attach`: Attaches a conjunct group (`premises`, `cited_claims`, `negative_deps`) after checking `claim_reaches_target` so cyclic claim chains are rejected with `MindError::JustificationCycle`.
- `retract_evidence`: Publishes a `Lifecycle::Withdrawn` revision on an upstream premise while leaving raw historical bytes intact, then runs `revalidate_affected_closure`.
- `claim_read` / `claim_read_immutable` / `claim_history` / `justification_inspect` / `dependency_inspect`: Full provenance readback.
- **Raw source integrity**: Retracting an observation or derived premise never mutates or deletes underlying `Source` payload bytes in SQLite.
