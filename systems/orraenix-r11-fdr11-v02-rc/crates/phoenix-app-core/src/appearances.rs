//! Character appearances in one verified document publication.

use crate::KernelSnapshot;
use hashbrown::{HashMap, HashSet};
use phoenix_graph_generation_v2::{
    effective_speakers, CanonicalEntityBindingRecord, ChapterRecord, EvidenceRecord, MentionRecord,
    PageKind, ParagraphRecord, SpeakerClass, SpeakerEvidence,
};
use phoenix_scene_contract::EntityKind;
use phoenix_workspace::{DocumentLease, DocumentLeaseToken, StoryBookId};
use std::sync::Arc;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct AppearanceKey {
    pub lease: DocumentLeaseToken,
    pub generation: [u8; 32],
    pub registry_revision: u64,
    pub book: StoryBookId,
    pub workspace_revision: u64,
}

impl AppearanceKey {
    pub fn from_snapshot(snapshot: &KernelSnapshot, lease: &DocumentLease) -> Option<Self> {
        if snapshot.active_document_lease.as_ref()?.token() != lease.token() {
            return None;
        }
        let header = snapshot.graph_generation_v2.as_ref()?.header();
        if header.native_document_id != lease.entry_id.0
            || header.document_revision != lease.revision.0
            || header.content_hash != lease.content_hash.0
        {
            return None;
        }
        Some(Self {
            lease: lease.token(),
            generation: header.generation_hash,
            registry_revision: snapshot.entity_registry.revision(),
            book: snapshot.workspace.story_book_for(lease.entry_id)?,
            workspace_revision: snapshot.workspace.revision(),
        })
    }
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd)]
pub enum AppearanceKind {
    Mention,
    Dialogue(SpeakerClass),
}

impl AppearanceKind {
    pub fn label(self) -> &'static str {
        match self {
            Self::Mention => "Mention",
            Self::Dialogue(SpeakerClass::Assigned) => "Assigned dialogue",
            Self::Dialogue(SpeakerClass::Direct) => "Direct attribution",
            Self::Dialogue(SpeakerClass::ActionBeat) => "Dialogue from action beat",
            Self::Dialogue(SpeakerClass::CarryForward) => "Dialogue from prior turn",
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct Appearance {
    pub entity: u64,
    pub start: u32,
    pub end: u32,
    pub kind: AppearanceKind,
}

#[derive(Debug)]
pub struct AppearanceChapter {
    pub title: Arc<str>,
    pub start: u32,
    pub end: u32,
}

#[derive(Debug)]
pub struct CharacterAppearances {
    pub id: u64,
    pub label: Arc<str>,
    pub first: u32,
    mentions: Box<[Appearance]>,
    dialogue: Box<[Appearance]>,
}

impl CharacterAppearances {
    pub(crate) fn mentions(&self) -> &[Appearance] {
        &self.mentions
    }

    pub fn dialogue(&self) -> &[Appearance] {
        &self.dialogue
    }

    pub fn in_chapter(&self, chapter: &AppearanceChapter) -> (&[Appearance], &[Appearance]) {
        (
            in_range(&self.mentions, chapter.start, chapter.end),
            in_range(&self.dialogue, chapter.start, chapter.end),
        )
    }

    pub fn previous(&self, before: u32) -> (Option<Appearance>, Option<Appearance>) {
        let last = |rows: &[Appearance]| {
            let i = rows.partition_point(|row| row.start < before);
            i.checked_sub(1).map(|i| rows[i])
        };
        (last(&self.mentions), last(&self.dialogue))
    }

    pub fn next(&self, after: u32) -> Option<Appearance> {
        let first = |rows: &[Appearance]| {
            rows.get(rows.partition_point(|row| row.start < after))
                .copied()
        };
        first(&self.mentions)
            .into_iter()
            .chain(first(&self.dialogue))
            .min_by_key(|row| (row.start, row.kind))
    }
}

fn in_range(rows: &[Appearance], start: u32, end: u32) -> &[Appearance] {
    let first = rows.partition_point(|row| row.start < start);
    let last = rows.partition_point(|row| row.start < end);
    &rows[first..last]
}

#[derive(Debug)]
pub struct AppearanceIndex {
    pub key: AppearanceKey,
    pub chapters: Box<[AppearanceChapter]>,
    /// Ordered by first appearance, so revealing through the caret is a prefix.
    pub characters: Box<[CharacterAppearances]>,
    paragraphs: Box<[(u32, u32)]>,
    by_position: Box<[Appearance]>,
    by_entity: HashMap<u64, usize>,
}

impl AppearanceIndex {
    #[cfg(test)]
    pub(crate) fn continuity_fixture(key: AppearanceKey, chapters: Vec<AppearanceChapter>, mentions: &[Appearance], dialogue: &[Appearance]) -> Self {
        Self {
            key,
            chapters: chapters.into_boxed_slice(),
            characters: Box::new([CharacterAppearances {
                id: 1, label: "Mara".into(), first: 0,
                mentions: mentions.into(), dialogue: dialogue.into(),
            }]),
            paragraphs: Box::new([]), by_position: Box::new([]),
            by_entity: HashMap::from_iter([(1, 0)]),
        }
    }

    pub fn build(snapshot: &KernelSnapshot, lease: &DocumentLease) -> Option<Self> {
        let key = AppearanceKey::from_snapshot(snapshot, lease)?;
        let graph = snapshot.graph_generation_v2.as_ref()?;
        let registry = &snapshot.entity_registry;
        let bindings = graph
            .typed_page::<CanonicalEntityBindingRecord>(PageKind::CanonicalEntityBindings)
            .ok()?;
        let canonical: HashMap<_, _> = bindings
            .iter()
            .map(|binding| (binding.source_entity_id, binding.canonical_entity_id))
            .collect();
        let resolve =
            |entity| registry.resolve_identity(*canonical.get(&entity).unwrap_or(&entity));
        let labels: HashMap<_, _> = registry
            .entities()
            .iter()
            .filter(|entity| {
                matches!(
                    entity.kind,
                    EntityKind::Character | EntityKind::Npc | EntityKind::Creature
                )
            })
            .map(|entity| (entity.id, entity.label.as_str()))
            .collect();
        let chapters = graph.typed_page::<ChapterRecord>(PageKind::Chapters).ok()?;
        let paragraphs = graph
            .typed_page::<ParagraphRecord>(PageKind::Paragraphs)
            .ok()?;
        let mut chapters: Vec<_> = chapters
            .iter()
            .filter(|chapter| valid_range(&lease.content, chapter.start, chapter.end))
            .map(|chapter| AppearanceChapter {
                title: graph
                    .resolve_string(chapter.title)
                    .ok()
                    .filter(|title| !title.trim().is_empty())
                    .map_or_else(
                        || format!("Chapter {}", chapter.ordinal + 1).into(),
                        Into::into,
                    ),
                start: chapter.start,
                end: chapter.end,
            })
            .collect();
        chapters.sort_unstable_by_key(|chapter| chapter.start);
        let mut paragraphs: Vec<_> = paragraphs
            .iter()
            .filter(|paragraph| valid_range(&lease.content, paragraph.start, paragraph.end))
            .map(|paragraph| (paragraph.start, paragraph.end))
            .collect();
        paragraphs.sort_unstable();
        let mentions = graph.typed_page::<MentionRecord>(PageKind::Mentions).ok()?;
        let evidence = graph
            .typed_page::<EvidenceRecord>(PageKind::Evidence)
            .ok()?;
        let rows = collect_appearances(mentions, evidence, &lease.content, resolve, &labels);
        let mut grouped: HashMap<_, (Vec<_>, Vec<_>)> = HashMap::new();
        for row in rows.iter().copied() {
            let (mentions, dialogue) = grouped.entry(row.entity).or_default();
            match row.kind {
                AppearanceKind::Mention => mentions.push(row),
                AppearanceKind::Dialogue(_) => dialogue.push(row),
            }
        }
        let mut characters: Vec<_> = grouped
            .into_iter()
            .map(|(id, (mentions, dialogue))| {
                let first = mentions
                    .first()
                    .into_iter()
                    .chain(dialogue.first())
                    .map(|row| row.start)
                    .min()
                    .expect("character has an appearance");
                CharacterAppearances {
                    id,
                    first,
                    label: labels[&id].into(),
                    mentions: mentions.into_boxed_slice(),
                    dialogue: dialogue.into_boxed_slice(),
                }
            })
            .collect();
        characters.sort_unstable_by_key(|character| (character.first, character.id));
        let by_entity = characters
            .iter()
            .enumerate()
            .map(|(index, row)| (row.id, index))
            .collect();
        Some(Self {
            key,
            chapters: chapters.into_boxed_slice(),
            characters: characters.into_boxed_slice(),
            paragraphs: paragraphs.into_boxed_slice(),
            by_position: rows.into_boxed_slice(),
            by_entity,
        })
    }

    pub fn character(&self, entity: u64) -> Option<&CharacterAppearances> {
        self.by_entity
            .get(&entity)
            .map(|&index| &self.characters[index])
    }

    pub fn chapter_at(&self, byte: u32) -> Option<usize> {
        let i = self
            .chapters
            .partition_point(|chapter| chapter.start <= byte)
            .checked_sub(1)?;
        (byte < self.chapters[i].end).then_some(i)
    }

    pub fn paragraph_at(&self, byte: u32) -> Option<(u32, u32, &[Appearance])> {
        let i = self
            .paragraphs
            .partition_point(|&(start, _)| start <= byte)
            .checked_sub(1)?;
        let (start, end) = self.paragraphs[i];
        // The caret may sit just past the paragraph's final character.
        (byte <= end).then(|| (start, end, in_range(&self.by_position, start, end)))
    }
}

fn valid_range(source: &str, start: u32, end: u32) -> bool {
    start < end && source.get(start as usize..end as usize).is_some()
}

fn collect_appearances(
    mentions: &[MentionRecord],
    evidence: &[EvidenceRecord],
    source: &str,
    resolve: impl Fn(u64) -> Option<u64>,
    labels: &HashMap<u64, &str>,
) -> Vec<Appearance> {
    let mut rows = Vec::with_capacity(mentions.len());
    for row in mentions {
        if let Some(entity) = resolve(row.entity_id).filter(|id| labels.contains_key(id)) {
            if valid_range(source, row.start, row.end) {
                rows.push(Appearance {
                    entity,
                    start: row.start,
                    end: row.end,
                    kind: AppearanceKind::Mention,
                });
            }
        }
    }

    let mut speakers = Vec::new();
    let mut classes = HashMap::new();
    let mut deleted = HashSet::new();
    for row in evidence {
        let Some(mut speaker) = SpeakerEvidence::from_record(row) else {
            continue;
        };
        if !valid_range(source, speaker.quote.0, speaker.quote.1) {
            continue;
        }
        if let Some(entity) = resolve(speaker.entity_id) {
            speaker.entity_id = entity;
        } else {
            // Keep withdrawn evidence in resolution so it cannot promote a weaker cue.
            deleted.insert(speaker.id);
        }
        classes.insert(speaker.id, speaker.class);
        speakers.push(speaker.to_record());
    }
    for winner in effective_speakers(&speakers) {
        if labels.contains_key(&winner.entity_id) && !deleted.contains(&winner.evidence_id) {
            rows.push(Appearance {
                entity: winner.entity_id,
                start: winner.quote.0,
                end: winner.quote.1,
                kind: AppearanceKind::Dialogue(classes[&winner.evidence_id]),
            });
        }
    }
    rows.sort_unstable_by_key(|row| (row.start, row.end, row.entity, row.kind));
    rows.dedup();
    rows
}

#[cfg(test)]
mod tests {
    use super::*;
    use bytemuck::Zeroable;
    use phoenix_graph_generation_v2::SpeakerSource;

    fn mention(entity_id: u64, start: u32, end: u32) -> MentionRecord {
        MentionRecord {
            entity_id,
            start,
            end,
            ..MentionRecord::zeroed()
        }
    }

    fn speech(id: u64, entity_id: u64, quote: (u32, u32), class: SpeakerClass) -> EvidenceRecord {
        SpeakerEvidence {
            id,
            entity_id,
            chunk_id: 0,
            quote,
            cue: None,
            source: if class == SpeakerClass::Assigned {
                SpeakerSource::User
            } else {
                SpeakerSource::Attribution
            },
            class,
            attribution_version: 1,
            base_flags: 0,
        }
        .to_record()
    }

    #[test]
    fn appearance_counts_fold_aliases_and_keep_speaker_authority() {
        use SpeakerClass::{Assigned, Direct};
        let text = "Éli Eli. Say it. Go now. Goodbye.";
        let rows = collect_appearances(
            &[
                mention(1, 0, 4),
                mention(3, 0, 4),
                mention(1, 5, 8),
                mention(1, 1, 4),
            ],
            &[
                speech(1, 1, (10, 17), Direct),
                speech(2, 3, (10, 17), Direct),
                speech(3, 1, (18, 25), Direct),
                speech(4, 2, (18, 25), Direct),
                speech(5, 1, (26, 33), Assigned),
                speech(6, 2, (26, 33), Direct),
                speech(7, 1, (0, 4), Direct),
                speech(8, 4, (0, 4), Assigned),
            ],
            text,
            |id| match id {
                3 => Some(1),
                4 => None,
                id => Some(id),
            },
            &HashMap::from([(1, "Eli"), (2, "Mara")]),
        );
        assert_eq!(
            rows.iter()
                .map(|row| (row.start, row.entity, row.kind))
                .collect::<Vec<_>>(),
            [
                (0, 1, AppearanceKind::Mention),
                (5, 1, AppearanceKind::Mention),
                (10, 1, AppearanceKind::Dialogue(Direct)),
                (26, 1, AppearanceKind::Dialogue(Assigned)),
            ]
        );
    }

    #[test]
    fn adjacent_chapters_and_paragraph_navigation_have_exact_boundaries() {
        let row = |start, kind| Appearance {
            entity: 7,
            start,
            end: start + 1,
            kind,
        };
        let earlier = row(4, AppearanceKind::Mention);
        let boundary = row(9, AppearanceKind::Dialogue(SpeakerClass::Direct));
        let later = row(13, AppearanceKind::Mention);
        let character = CharacterAppearances {
            id: 7,
            label: "Mara".into(),
            first: 4,
            mentions: vec![earlier, later].into_boxed_slice(),
            dialogue: vec![boundary].into_boxed_slice(),
        };
        let chapter = |start, end| AppearanceChapter {
            title: "Chapter".into(),
            start,
            end,
        };
        assert_eq!(
            character.in_chapter(&chapter(0, 9)),
            (&[earlier][..], &[][..])
        );
        assert_eq!(
            character.in_chapter(&chapter(9, 15)),
            (&[later][..], &[boundary][..])
        );
        assert_eq!(character.previous(4), (None, None));
        assert_eq!(character.previous(9), (Some(earlier), None));
        assert_eq!(character.previous(13), (Some(earlier), Some(boundary)));
        assert_eq!(character.next(9), Some(boundary));
        assert_eq!(character.next(14), None);
    }
}
