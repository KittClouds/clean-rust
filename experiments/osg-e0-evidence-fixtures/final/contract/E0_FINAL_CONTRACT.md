# OSG-E0 final contract: identity, collision review, and closure

Version: `E0-FINAL`. Status: pre-registered with the final fixtures before the first final run. Implemented in `../checker/`, outside `osg_engine`. The engine is unchanged. This contract does not authorise production use.

Builds on v03r1 (`../../v03r1/contract/IDENTITY_CONTRACT_v03r1.md`), which stays as registered. Every rule in v03r1 applies unchanged unless §3 or §4 says otherwise. The owner's final disposition is recorded in §6.

## 1. Identity and rendering (from v03r1, unchanged)

- Identity covers every record field except the raw span (compared through RE-v03), `content_digest` (audit), `lifecycle_status` (must be `Active`), and `observed_at` (audit only, per v03r1).
- RE-v03 removes exactly one terminal full stop. All other punctuation is meaningful.
- Replay groups admit one representative (least raw span). Genuine collisions quarantine all copies, order-free.

## 2. Collision review records (owner disposition)

**Every genuine identity collision generates an auditable review record.** A record is created for each evidence ID that is quarantined. It holds:

- the evidence ID (role);
- each distinct identity class: its propositions, its raw digests, the actual observation timestamps, and its occurrence count;
- a severity class and its basis (§3).

Review records are logged and kept for review in every case. The severity class decides whether operations are interrupted.

## 3. Dependency-aware severity

Two kinds of dependency are in scope for E0:

- **Necessary obligations** (`necessary_paths`): obligation paths that the transition depends on, declared with the fixture. A collided ID depends on one if one of its classes concerns that path's proposition.
- **Prior justifications** (`prior_justifications`): actions previously justified by a set of evidence IDs, each with the path that justified it. A collided ID is in the basis if it is in that set.

For each collided ID, compute its severity from the engine's satisfied set after quarantine:

| Condition | Severity | Basis recorded |
|---|---|---|
| A necessary obligation depends on the ID and is **not** satisfied after quarantine | **escalate** | `necessary_obligation_unresolved:<path>` |
| A prior justification has the ID in its basis and its path is **not** satisfied after quarantine | **escalate** | `justification_basis_invalidated:<path>` |
| A dependency exists, but the path **is** still satisfied by independent valid witnesses | **audit_warning** | `necessary_obligation_still_satisfied:<path>` or `justification_still_holds:<path>` |
| No dependency exists | **logged_review** | `unused` |

- The highest severity among an ID's bases applies. Its bases are all recorded, sorted and joined by `+`.
- **Operational escalation.** If any ID is escalated, and the transition authority is not revoked, the disposition becomes `ESCALATE_COLLISION`. Audit warnings and logged reviews do not change the disposition. Authority revocation keeps `BLOCKED_AUTHORITY`.
- A dependency is judged on the path's satisfaction only. It is not a re-derivation through justification chains. That is out of scope and is recorded in the Phase 4 contract.

## 4. Single-level supersession (owner disposition: retained)

Single-level supersession from v03r1 applies unchanged. A transition is rejected as `unsupported_chain` if its target is also another transition's `by`, or its `by` is another transition's target. Multi-level supersession is deferred to Phase 4.

## 5. Observation timestamps in the audit (owner disposition: accepted)

- `observed_at` is excluded from identity, as in v03r1.
- The audit keeps the **actual** observation timestamps for every replay group and every collision class, not just counts. The final receipt lists them.
- Raw digests are kept in the same audit.

## 6. Owner disposition, recorded

The owner's final disposition, as pasted in this session:

- Collision escalation with dependency-aware semantics (§2 and §3).
- Every genuine collision generates a review record.
- Escalate when quarantine leaves an active necessary obligation unresolved, or invalidates the basis of a previously justified action.
- Where independent valid witnesses remain sufficient: an audit warning. Unused collisions are logged and reviewed, not operationally interrupted.
- Dependency reassessment beyond this experiment is recorded as the Phase 4 integration contract (`PHASE4_INTEGRATION_CONTRACT.md`), not implemented here.
- Accept v03r1's observation-time ruling. Preserve actual timestamps in the audit.
- Retain single-level supersession. Defer multi-level supersession to Phase 4.
- Preserve every registered version and the unchanged engine.
- Complete the narrow final receipt and close E0. No further expansion or owner-decision cycles.

## 7. Closure

E0 is closed on the final receipt (`../receipts/OSG-E0-FINAL-RECEIPT-v01.md`). Nothing in E0 is open. The items deferred to Phase 4 are listed in `PHASE4_INTEGRATION_CONTRACT.md` and are out of scope for E0.

## 8. Versions preserved

| Version | Folder | Status |
|---|---|---|
| v01 | `../../fixtures`, `../../checker`, `../../receipts` | registered, unchanged |
| v02 | `../../v02` | registered, unchanged (B09 fails under v02 rules, as recorded) |
| v03 | `../../v03` | registered, unchanged |
| v03r1 | `../../v03r1` | registered, unchanged |
| E0-FINAL | `final/` | this version |
| osg_engine | `experiments/bonsai-05-osg/crates/osg_engine` | unchanged |
