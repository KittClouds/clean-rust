# ORRÆA · Mental Atlas Maintained Knowledge Views (`III-D`)

**Implementation:** [atlas.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-mind/src/atlas.rs), [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs)

---

## 1. Domain View Templates (`ViewDomainTemplate`)

The Mental Atlas maintains versioned, source-linked `OrganizationalKind::KnowledgeView` artifacts (`orraea/knowledge-view/v1`) across all ORRÆA application domains:

- `ScientificLibraryCampaign { campaign_id }`
- `ScientistNotebookWorkspace { author_filter }`
- `FoxglovePerspectiveView { branch_id, holder_id, max_disclosure_ordinal, include_world_truth }` (executes through `orraea-recall` `OutputProfile::FoxglovePerspective` boundaries)
- `AgentMemoryProfile { include_historical }`
- `LifeboatProjectView { project_id }`

## 2. Security & Boundary Isolation

- **Zero Private Leakage:** Views authored with `audience_access_tier == AccessTier::DomainShared` filter out every candidate record whose `access_tier != AccessTier::DomainShared` before digest computation, snippet construction, or dependency linking.
- **Recall Awareness:** [weaver.rs](file:///C:/code%20land/orraea-grand-foundation-v01/experiments/orraea-grand-foundation-v01/crates/orraea-recall/src/weaver.rs) inspects `maintained_artifact_state` whenever retrieving a `KnowledgeView`:
  - Non-current views are excluded fail-closed under `AccessPolicy::CurrentOnly`.
  - When a `Current` `KnowledgeView` is placed in `ContextBlock`s (outside `OutputProfile::Inspection`), covered member revisions are deduplicated from trailing raw blocks to conserve context budget.
  - Because `LongMemEval-S` contains zero `orraea/knowledge-view/v1` records, all Block II recall metrics remain bit-identical.
