use super::{HallBinding, HallState, MAX_LOCAL_DRAFT_BYTES};
use serde_json::Value;
use std::fs;
use std::path::PathBuf;
use uuid::Uuid;

struct Scratch(PathBuf);

impl Scratch {
    fn new() -> Self {
        let path = std::env::temp_dir().join(format!("phoenix-r08-recovery-{}", Uuid::new_v4()));
        fs::create_dir_all(&path).unwrap();
        Self(path)
    }
}

impl Drop for Scratch {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

fn state(root: PathBuf) -> HallState {
    HallState {
        open: false,
        catalog: Value::Null,
        selected_series: 0,
        selected_book: 0,
        active: None,
        history: Vec::new(),
        status: String::new(),
        recovery_root: root,
        recovery_task: None,
    }
}

fn binding() -> HallBinding {
    HallBinding {
        series_id: "series-test".into(),
        series_title: "Test series".into(),
        book_id: "book-a".into(),
        book_title: "Book A".into(),
        book_note_id: "note_book_a".into(),
        book_revision: 17,
        chapter_key: "A-001".into(),
        variant_index: 1,
        title: "Opening".into(),
        sha256: "source-digest-v1".into(),
        base_text: "source text".into(),
        draft_text: "first local draft".into(),
        crlf: false,
    }
}

#[test]
fn recovery_is_bound_to_revision_and_variant_and_kept_bounded() {
    let scratch = Scratch::new();
    let state = state(scratch.0.clone());
    let binding = binding();
    state.write_recovery(&binding).unwrap();
    assert_eq!(
        state.read_recovery(&binding).unwrap().as_deref(),
        Some("first local draft")
    );

    let mut stale_revision = binding.clone();
    stale_revision.book_revision += 1;
    assert!(state.read_recovery(&stale_revision).unwrap().is_none());
    let mut other_variant = binding.clone();
    other_variant.variant_index += 1;
    assert!(state.read_recovery(&other_variant).unwrap().is_none());

    for sequence in 0..3 {
        let mut next = binding.clone();
        next.draft_text = format!("draft {sequence}");
        state.write_recovery(&next).unwrap();
    }
    let prefix = HallState::recovery_prefix(&binding);
    let retained = fs::read_dir(&scratch.0)
        .unwrap()
        .filter_map(Result::ok)
        .filter(|entry| entry.file_name().to_string_lossy().starts_with(&prefix))
        .count();
    assert_eq!(retained, 2);

    let mut oversized = binding.clone();
    oversized.draft_text = "x".repeat(MAX_LOCAL_DRAFT_BYTES + 1);
    assert!(state.write_recovery(&oversized).is_err());
    state.remove_recovery(&binding);
    let remaining = fs::read_dir(&scratch.0).unwrap().count();
    assert_eq!(remaining, 0);
}


#[test]
fn hall_binding_reader_identity_is_deterministic_and_distinct() {
    let base = binding();
    assert_eq!(base.reader_entry_id(), binding().reader_entry_id());
    assert_eq!(base.reader_book_key(), binding().reader_book_key());
    assert_eq!(base.story_book_id(), binding().story_book_id());

    let mut other_chapter = binding();
    other_chapter.chapter_key = "A-002".into();
    assert_ne!(base.reader_entry_id(), other_chapter.reader_entry_id());
    assert_eq!(base.story_book_id(), other_chapter.story_book_id());

    let mut other_variant = binding();
    other_variant.variant_index = 2;
    assert_ne!(base.reader_entry_id(), other_variant.reader_entry_id());

    let mut other_book = binding();
    other_book.book_note_id = "note_book_b".into();
    assert_ne!(base.reader_entry_id(), other_book.reader_entry_id());
    assert_ne!(base.reader_book_key(), other_book.reader_book_key());
    assert_ne!(base.story_book_id(), other_book.story_book_id());

    let lease = base.reader_lease();
    assert_eq!(lease.entry_id, base.reader_entry_id());
    assert_eq!(lease.revision, phoenix_workspace::DocumentRevision(base.book_revision));
    assert_eq!(lease.content.as_ref(), base.base_text);
    assert_eq!(
        lease.content_hash,
        phoenix_workspace::ContentHash::of(base.base_text.as_bytes())
    );
}
