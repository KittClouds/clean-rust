# ORRÆA · Foxglove V2 Inheritance

## 1. Inherited Narrative & Epistemic Contracts

From `kammi-notebook-store/src/schema.rs` (`epistemic_assertions`, `foxglove_entity_profiles`, `foxglove_assets`, `foxglove_spatial_nodes`, `foxglove_mythography`, `connecting_gallery_links`, `temporal_events`):
- Strict separation between creative worlds and scientific domains (`DomainKind::Foxglove`).
- **Dedicated DB Enforcement:** Selecting `AccessTier::Sealed` inside `DomainKind::Foxglove` enforces `IsolationMode::DedicatedDatabase` (`create_domain` refuses co-locating other domains inside a dedicated Foxglove database).

## 2. Six Epistemic Layers & Progressive Disclosure

Supported via `Family::Narrative`, `Family::Epistemic`, `Family::Spatial`, and `DatabaseMemoryExt::foxglove_perspective`:
1. `world_truth` (restricted to domain `Owner` / `Custodian`)
2. `holder_knowledge` (qualified by `holder_id` + `branch_id` + optional chapter bound)
3. `holder_belief` (qualified by `holder_id` + `branch_id`, independent of `world_truth`)
4. `reader_disclosed` (strictly filtered by `disclosure_chapter <= requested_chapter` / `narrative_as_of`)
5. `author_working` (author drafts & abandoned alternate concepts)
6. `external_source` (external mythology & reference sources)

Branching timelines (`branch_id` + `alternate_of`) prevent disclosures or world-truth facts from later chapters or alternate branches leaking into an earlier reader or character perspective.

## 3. Connecting Gallery Cross-Domain References

Inherited from `connecting_gallery_links` via two mechanisms:
- **Shared DB Mode:** explicit active `CrossDomainGrantChange` + `MemoryRelationInput`.
- **Dedicated DB Mode:** immutable, custodian-authorized, revocable `external_reference` records binding remote target identity and authorization receipt digest without ever merging databases by default or bypassing ACLs.
