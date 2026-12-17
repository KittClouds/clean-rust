#[derive(Clone, Copy)]
pub(super) struct ReaderRestart {
    pub(super) document: phoenix_workspace::DocumentLeaseToken,
    pub(super) plain: bool,
    pub(super) segment: u32,
}

impl ReaderRestart {
    pub(super) fn for_document(
        self,
        document: phoenix_workspace::DocumentLeaseToken,
        plain: bool,
    ) -> Option<u32> {
        (self.document == document && self.plain == plain).then_some(self.segment)
    }
}

#[cfg(test)]
#[test]
fn voice_handoff_requires_the_same_saved_document_and_plan_mode() {
    use phoenix_workspace::{ContentHash, DocumentLeaseToken, DocumentRevision, EntryId};
    let saved = DocumentLeaseToken {
        entry_id: EntryId(7),
        revision: DocumentRevision(1),
        content_hash: ContentHash([23; 32]),
    };
    let handoff = ReaderRestart {
        document: saved,
        plain: false,
        segment: 7,
    };
    assert_eq!(handoff.for_document(saved, false), Some(7));
    assert_eq!(handoff.for_document(saved, true), None);
    assert_eq!(
        handoff.for_document(
            DocumentLeaseToken {
                entry_id: EntryId(6),
                ..saved
            },
            false
        ),
        None
    );
    assert_eq!(
        handoff.for_document(
            DocumentLeaseToken {
                revision: DocumentRevision(2),
                ..saved
            },
            false
        ),
        None
    );
}
