use super::PhoenixShell;
use gpui::Context;
use phoenix_workspace::DocumentLease;
use std::ops::Range;

impl PhoenixShell {
    pub(super) fn focus_saved_evidence(
        &mut self,
        document: u64,
        revision: u64,
        hash: [u8; 32],
        range: Range<u32>,
        cx: &mut Context<Self>,
    ) -> Result<(), &'static str> {
        let lease = self
            .editor_lease
            .as_deref()
            .ok_or("No saved note is open")?;
        if self.editor_document != Some(lease.entry_id) {
            return Err("The editor has a different note open");
        }
        let range = checked_evidence_range(lease, document, revision, hash, range)?;
        let editor = self.editor.read(cx);
        // Markdown round trips can normalize text even if the next edit has not
        // occurred. Check the actual bytes once per explicit navigation.
        if editor.host_document_text(cx) != lease.content.as_ref() {
            return Err("Editor differs from saved evidence");
        }
        if !self
            .editor
            .update(cx, |editor, cx| editor.focus_source_range(range, cx))
        {
            return Err("Editor cannot focus this source range");
        }
        Ok(())
    }
}

fn checked_evidence_range(
    lease: &DocumentLease,
    document: u64,
    revision: u64,
    hash: [u8; 32],
    range: Range<u32>,
) -> Result<Range<usize>, &'static str> {
    if lease.entry_id.0 != document || lease.revision.0 != revision || lease.content_hash.0 != hash
    {
        return Err("Evidence belongs to a different saved note or revision");
    }
    let range = range.start as usize..range.end as usize;
    if range.is_empty() || lease.content.get(range.clone()).is_none() {
        return Err("Invalid evidence range");
    }
    Ok(range)
}

#[cfg(test)]
mod tests {
    use super::*;
    use phoenix_workspace::{ContentHash, DocumentRevision, EntryId};

    #[test]
    fn story_evidence_requires_the_exact_lease_and_utf8_range() {
        let lease = DocumentLease {
            entry_id: EntryId(3),
            revision: DocumentRevision(7),
            content_hash: ContentHash::of("évidence".as_bytes()),
            content: "évidence".into(),
        };
        let hash = lease.content_hash.0;
        assert_eq!(checked_evidence_range(&lease, 3, 7, hash, 0..2), Ok(0..2));
        assert!(checked_evidence_range(&lease, 3, 7, hash, 1..2).is_err());
        assert!(checked_evidence_range(&lease, 5, 7, hash, 0..2).is_err());
        assert!(checked_evidence_range(&lease, 3, 8, hash, 0..2).is_err());
        assert!(checked_evidence_range(&lease, 3, 7, [0; 32], 0..2).is_err());
    }
}
