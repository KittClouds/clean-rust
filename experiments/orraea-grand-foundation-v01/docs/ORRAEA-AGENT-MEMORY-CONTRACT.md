# ORRÆA · Agent & Personal Memory Contract

## 1. LLM-Free Native Persistence

`DomainKind::AgentMemory` provides complete deterministic retention for agents and users without requiring any external generative language model:
- **Raw Sources Preserved (`Family::Source`):** `Session`, `Message`, and `Attachment` payloads store verbatim UTF-8 or binary bytes. Partial or skipped extraction never discards underlying sources.
- **Preferences & Maintained Views (`Family::Organizational`):** Preferences and user/agent maintained pages (`MaintainedPage`, `KnowledgeView`, `Collection`) version via compare-and-swap so both current active state and full historical changes (`history`) remain recoverable.
- **Actions, Tools & Receipts (`Family::Experiential`, `Family::Operational`):** `ToolInvocation`, `Action`, `Outcome`, `Feedback`, `Checkpoint`, and `Receipt` trace execution cleanly.
- **Unresolved Obligations (`Family::Collaborative`, `Family::Continuity`):** Open tasks and obligations are preserved explicitly and protected against silent erasure.

## 2. Representation Independence

Resource creation does not mandate running neural inference, embeddings, or graph compilation on every payload. Derived `Family::Computational` and `Family::Observation` products bind optionally to raw source revisions via `source_binding` and `input_revisions`.

## 3. Chat Capsules (Addendum 01)

Agent continuity across temporary sessions uses `Family::Continuity` and `DatabaseContinuityExt` — see [`ORRAEA-CHAT-CAPSULE-CONTRACT.md`](./ORRAEA-CHAT-CAPSULE-CONTRACT.md).
