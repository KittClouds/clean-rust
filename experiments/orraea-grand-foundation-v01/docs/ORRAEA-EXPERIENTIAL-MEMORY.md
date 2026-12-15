# ORRÆA · Experiential Memory Contract (`III-F`)

**Implementation:** [continuity.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/continuity.rs) (`experience_record`, `experience_inspect`, `ExperienceInput`, `ExperienceOutcomeClass`)

---

## 1. Non-Destructive Outcome & Failure Preservation

Experiential records persist under `FamilyData::Experiential` (`Action | ToolInvocation | Outcome | Feedback`, schema `orraea/experience-record/v1`):
- Captures explicit `ExperienceOutcomeClass`: `Succeeded`, `Partial`, `Failed`, `Denied`, `Abandoned`.
- Preserves raw execution trace references (`raw_trace_refs` linked with `derived_from`), task bindings (`task_ref`), related artifact links (`supports`), and verbatim `failure_or_warning_note`.
- Failed or negative outcomes are retained alongside successes (`Scenario G` verified in both contract tests and Arena receipt).
- Stored lessons stay `Lifecycle::Proposed`, preventing unverified experience logs from impersonating governing domain custody.
