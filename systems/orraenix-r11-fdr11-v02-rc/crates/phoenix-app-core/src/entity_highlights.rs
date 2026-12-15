use super::*;
use phoenix_alex::{Entry, Lexicon};
use phoenix_scene_contract::{AnchorCandidate, EntityFamily, MAX_DOCUMENT_ANCHORS};

/// Editor highlights from the registry lexicon (Alex): labels and aliases of
/// every registry entity. Surfaces shared by several entities are ambiguous
/// and never painted — paint must not invent an identity decision.
pub(super) struct EntityHighlightIndex {
    registry_revision: u64,
    lexicon: Lexicon,
    entities: hashbrown::HashMap<u64, PaintEntity>,
}

impl std::fmt::Debug for EntityHighlightIndex {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("EntityHighlightIndex")
            .field("registry_revision", &self.registry_revision)
            .field("surfaces", &self.lexicon.surface_count())
            .finish()
    }
}

#[derive(Debug)]
struct PaintEntity {
    entity_slot: u32,
    family: EntityFamily,
}

impl EntityHighlightIndex {
    pub(super) fn build(registry: &EntityRegistry) -> Result<Arc<Self>, KernelError> {
        let mut entries = Vec::with_capacity(registry.entities().len());
        let mut entities = hashbrown::HashMap::with_capacity(registry.entities().len());
        for (slot, entity) in registry.entities().iter().enumerate() {
            entries.push(Entry {
                id: entity.id,
                label: entity.label.clone(),
                aliases: entity.aliases.clone(),
                kind: entity.kind,
            });
            entities.insert(
                entity.id,
                PaintEntity {
                    entity_slot: u32::try_from(slot)
                        .map_err(|_| KernelError::AnalysisAuthorityMismatch)?,
                    family: entity.kind.family(),
                },
            );
        }
        let lexicon = Lexicon::build(&entries)
            .map_err(|error| KernelError::EntityHighlightIndex(error.to_string()))?;
        Ok(Arc::new(Self {
            registry_revision: registry.revision(),
            lexicon,
            entities,
        }))
    }

    pub(super) fn registry_revision(&self) -> u64 {
        self.registry_revision
    }

    pub(super) fn append_matches(
        &self,
        content: &str,
        reserved: &[(u32, u32)],
        candidates: &mut Vec<AnchorCandidate>,
    ) -> Result<(), KernelError> {
        let mut reserved_cursor = 0usize;
        for hit in self.lexicon.scan(content) {
            let Some(id) = hit.resolution.unique() else {
                continue;
            };
            let entity = self
                .entities
                .get(&id)
                .ok_or(KernelError::AnalysisAuthorityMismatch)?;
            while reserved_cursor < reserved.len() && reserved[reserved_cursor].1 <= hit.start {
                reserved_cursor += 1;
            }
            if reserved
                .get(reserved_cursor)
                .is_some_and(|(reserved_start, reserved_end)| {
                    *reserved_start < hit.end && hit.start < *reserved_end
                })
            {
                continue;
            }
            let next_count = candidates
                .len()
                .checked_add(1)
                .ok_or(KernelError::AnalysisAuthorityMismatch)?;
            if next_count > MAX_DOCUMENT_ANCHORS {
                return Err(phoenix_scene_contract::HighlightContractError::Oversized {
                    actual: next_count,
                    maximum: MAX_DOCUMENT_ANCHORS,
                }
                .into());
            }
            candidates.push(AnchorCandidate {
                start: hit.start,
                end: hit.end,
                node_id: id,
                entity_slot: entity.entity_slot,
                family: entity.family,
                surface: content[hit.start as usize..hit.end as usize].to_owned(),
            });
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use phoenix_scene_contract::EntityKind;
    use phoenix_workspace::{EntitySourceMask, NerEntityRecord};

    #[test]
    fn canonical_matches_are_leftmost_longest_and_token_bounded(
    ) -> Result<(), Box<dyn std::error::Error>> {
        let mut registry = EntityRegistry::empty();
        registry.publish_ner(
            1,
            &[
                record(1, "Ryan", EntityKind::Character),
                record(2, "New Rome", EntityKind::Location),
                record(3, "Rome", EntityKind::Location),
            ],
        )?;
        let index = EntityHighlightIndex::build(&registry)?;
        let mut candidates = Vec::new();
        index.append_matches(
            "Bryan met ryan in New Rome. Ryan left Rome.",
            &[],
            &mut candidates,
        )?;
        assert_eq!(
            candidates
                .iter()
                .map(|candidate| candidate.surface.as_str())
                .collect::<Vec<_>>(),
            ["New Rome", "Ryan", "Rome"]
        );
        Ok(())
    }

    #[test]
    fn duplicate_labels_do_not_invent_identity() -> Result<(), Box<dyn std::error::Error>> {
        let mut registry = EntityRegistry::empty();
        registry.publish_ner(
            1,
            &[
                record(1, "Alex", EntityKind::Character),
                record(2, "alex", EntityKind::Npc),
            ],
        )?;
        let index = EntityHighlightIndex::build(&registry)?;
        let mut candidates = Vec::new();
        index.append_matches("Alex arrived.", &[], &mut candidates)?;
        assert!(candidates.is_empty());
        Ok(())
    }

    #[test]
    fn aliases_paint_as_their_entity() -> Result<(), Box<dyn std::error::Error>> {
        let mut registry = EntityRegistry::empty();
        registry.publish_ner(
            1,
            &[
                record(1, "Ryan", EntityKind::Character),
                record(2, "Quicksave", EntityKind::Character),
            ],
        )?;
        registry.merge_entities(1, 2)?;
        let index = EntityHighlightIndex::build(&registry)?;
        let mut candidates = Vec::new();
        index.append_matches("Ryan drove in his Quicksave costume.", &[], &mut candidates)?;
        assert_eq!(
            candidates
                .iter()
                .map(|c| (c.surface.as_str(), c.node_id))
                .collect::<Vec<_>>(),
            [("Ryan", 1), ("Quicksave", 1)]
        );
        Ok(())
    }

    fn record(id: u64, label: &str, kind: EntityKind) -> NerEntityRecord {
        NerEntityRecord {
            stable_id: id,
            label: label.into(),
            kind,
            custom_kind: None,
            mention_count: 1,
        }
    }

    #[test]
    fn source_mask_remains_registry_authority() {
        assert!(!EntitySourceMask::NER.is_empty());
    }
}
