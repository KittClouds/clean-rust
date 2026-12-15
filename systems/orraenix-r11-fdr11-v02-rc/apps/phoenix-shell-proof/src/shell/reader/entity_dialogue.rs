use super::worker::entity_cast::LinkedDialogue;

pub(super) fn linked_dialogue(
    snapshot: &phoenix_app_core::KernelSnapshot,
    lease: &phoenix_workspace::DocumentLease,
    explicit_book: Option<phoenix_workspace::StoryBookId>,
    workspace: &std::path::Path,
) -> Vec<LinkedDialogue> {
    use phoenix_app_core::appearances::AppearanceIndex;
    use phoenix_reader_session::ByteRange;
    use phoenix_workspace::EntityMedia;
    let Some(book) = explicit_book.or_else(|| snapshot.workspace.story_book_for(lease.entry_id)) else {
        return Vec::new();
    };
    let Ok(media) = EntityMedia::load(workspace) else {
        return Vec::new();
    };
    let registry = &snapshot.entity_registry;
    let voices = media.voices_for_book(book, registry);
    if voices.is_empty() {
        return Vec::new();
    }
    let Some(index) = AppearanceIndex::build(snapshot, lease) else {
        return Vec::new();
    };
    let mut dialogue = Vec::new();
    for character in index.characters.iter() {
        if let Some(&voice) = voices.get(&character.id) {
            let character_name = registry
                .entities()
                .iter()
                .find(|row| row.id == character.id)
                .map(|row| row.label.clone());
            dialogue.extend(character.dialogue().iter().map(|span| LinkedDialogue {
                range: ByteRange {
                    start: span.start,
                    end: span.end,
                },
                entity: character.id,
                voice,
                character_name: character_name.clone(),
            }));
        }
    }
    dialogue.sort_unstable_by_key(|row| (row.range.start, row.range.end));
    dialogue
}
