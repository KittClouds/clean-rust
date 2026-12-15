//! Book identity and source evidence for story annotations.

use super::{DocumentLease, EntryId, EntryKind, WorkspaceDocument, WorkspaceError};
use hashbrown::HashSet;
use serde::{Deserialize, Serialize};
use std::ops::Range;

const CONTEXT_CHARS: usize = 32;

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum StoryBookId {
    SingleNote(EntryId),
    Book(u64),
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct StoryBook {
    pub id: u64,
    pub title: String,
    pub documents: Vec<EntryId>,
}

impl WorkspaceDocument {
    /// Existing workspaces start with an implicit book for each ungrouped note.
    pub fn story_book_for(&self, document: EntryId) -> Option<StoryBookId> {
        self.entry(document)
            .filter(|entry| entry.kind == EntryKind::Note)?;
        Some(
            self.story_books
                .iter()
                .find(|book| book.documents.contains(&document))
                .map_or(StoryBookId::SingleNote(document), |book| {
                    StoryBookId::Book(book.id)
                }),
        )
    }

    pub fn story_books(&self) -> &[StoryBook] {
        &self.story_books
    }

    pub fn story_documents(&self, book: StoryBookId) -> Option<&[EntryId]> {
        match book {
            StoryBookId::SingleNote(ref note) if self.story_book_for(*note) == Some(book) => {
                // Borrow the manifest's ID so the returned slice lives with the workspace.
                Some(std::slice::from_ref(&self.entry(*note)?.id))
            }
            StoryBookId::SingleNote(_) => None,
            StoryBookId::Book(id) => self
                .story_books
                .iter()
                .find(|book| book.id == id)
                .map(|book| book.documents.as_slice()),
        }
    }

    /// Saves explicit reading order through the same manifest transaction as note metadata.
    pub fn set_story_book(
        &mut self,
        expected_revision: u64,
        id: Option<u64>,
        title: &str,
        documents: Vec<EntryId>,
    ) -> Result<u64, WorkspaceError> {
        if expected_revision != self.revision() {
            return Err(WorkspaceError::StaleWorkspaceRevision {
                expected: expected_revision,
                actual: self.revision(),
            });
        }
        let title = super::validated_name(title)?.to_owned();
        let position = id
            .map(|id| {
                self.story_books
                    .iter()
                    .position(|book| book.id == id)
                    .ok_or(WorkspaceError::InvalidStoryBook("unknown book ID"))
            })
            .transpose()?;
        if self.story_books.len() >= super::MAX_ENTRIES && position.is_none() {
            return Err(WorkspaceError::InvalidStoryBook("book limit reached"));
        }
        let mut members = HashSet::with_capacity(documents.len().min(super::MAX_ENTRIES));
        if documents.len() > super::MAX_ENTRIES
            || documents.iter().any(|document| {
                !members.insert(*document)
                    || self
                        .entry(*document)
                        .is_none_or(|entry| entry.kind != EntryKind::Note)
            })
        {
            return Err(WorkspaceError::InvalidStoryBook(
                "expected unique, existing notes",
            ));
        }
        if self.story_books.iter().any(|book| {
            Some(book.id) != id && book.documents.iter().any(|note| members.contains(note))
        }) {
            return Err(WorkspaceError::InvalidStoryBook(
                "note already belongs to a book",
            ));
        }

        let id = id.unwrap_or(self.next_id);
        let next_id = if position.is_none() {
            self.next_id
                .checked_add(1)
                .ok_or(WorkspaceError::InvalidStoryBook("book IDs exhausted"))?
        } else {
            self.next_id
        };
        let book = StoryBook {
            id,
            title,
            documents,
        };
        self.bump_revision()?;
        self.next_id = next_id;
        if let Some(position) = position {
            self.story_books[position] = book;
        } else {
            self.story_books.push(book);
        }
        Ok(id)
    }

    pub(super) fn validate_story_books(&self) -> Result<(), WorkspaceError> {
        if self.story_books.is_empty() {
            return Ok(());
        }
        let mut ids = HashSet::new();
        let mut members = HashSet::new();
        let entries: HashSet<_> = self
            .entries
            .iter()
            .filter(|entry| entry.kind == EntryKind::Note)
            .map(|entry| entry.id)
            .collect();
        if self.story_books.len() > super::MAX_ENTRIES {
            return Err(WorkspaceError::InvalidStoryBook("book limit reached"));
        }
        for book in &self.story_books {
            super::validated_name(&book.title)?;
            if book.id < super::ROOT_ID.0
                || book.id >= self.next_id
                || !ids.insert(book.id)
                || book
                    .documents
                    .iter()
                    .any(|note| !entries.contains(note) || !members.insert(*note))
            {
                return Err(WorkspaceError::InvalidStoryBook(
                    "invalid book ID or membership",
                ));
            }
        }
        if self.entries.iter().any(|entry| ids.contains(&entry.id.0)) {
            return Err(WorkspaceError::InvalidStoryBook(
                "book ID collides with entry ID",
            ));
        }
        Ok(())
    }
}

/// The namespace is supplied by the owning workspace, never inferred from the quote.
#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct StoryScope {
    pub workspace: [u8; 32],
    pub book: StoryBookId,
}

#[derive(Clone, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct StoryEvidenceAnchor {
    scope: StoryScope,
    document: EntryId,
    revision: u64,
    content_hash: [u8; 32],
    range: Range<usize>,
    quote: String,
    prefix: String,
    suffix: String,
    context_was_unique: bool,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub enum StoryEvidenceResolution {
    Exact(Range<usize>),
    Relocated(Range<usize>),
    Ambiguous,
    Missing,
    OutsideScope,
}

impl StoryEvidenceAnchor {
    pub fn capture(scope: StoryScope, lease: &DocumentLease, range: Range<usize>) -> Option<Self> {
        let quote = lease
            .content
            .get(range.clone())
            .filter(|quote| !quote.trim().is_empty())?;
        let prefix_start = lease.content[..range.start]
            .char_indices()
            .rev()
            .nth(CONTEXT_CHARS - 1)
            .map_or(0, |(offset, _)| offset);
        let suffix_end = lease.content[range.end..]
            .char_indices()
            .nth(CONTEXT_CHARS)
            .map_or(lease.content.len(), |(offset, _)| range.end + offset);
        let prefix = &lease.content[prefix_start..range.start];
        let suffix = &lease.content[range.end..suffix_end];
        let context_was_unique = matches!(
            Self::find_context(&lease.content, quote, prefix, suffix),
            StoryEvidenceResolution::Relocated(ref found) if *found == range
        );
        Some(Self {
            scope,
            document: lease.entry_id,
            revision: lease.revision.0,
            content_hash: lease.content_hash.0,
            quote: quote.to_owned(),
            prefix: prefix.to_owned(),
            suffix: suffix.to_owned(),
            range,
            context_was_unique,
        })
    }

    pub(super) fn captured_scope(&self) -> StoryScope {
        self.scope
    }

    pub fn quote(&self) -> &str {
        &self.quote
    }

    pub fn document(&self) -> EntryId {
        self.document
    }

    /// Resolve against saved bytes. Only identical content can reuse the original offset.
    pub fn resolve(&self, scope: StoryScope, lease: &DocumentLease) -> StoryEvidenceResolution {
        use StoryEvidenceResolution::*;
        if self.scope != scope || self.document != lease.entry_id {
            return OutsideScope;
        }
        let text = &lease.content;
        if self.content_hash == lease.content_hash.0 {
            return if !self.quote.trim().is_empty()
                && text.get(self.range.clone()) == Some(&self.quote)
            {
                Exact(self.range.clone())
            } else {
                Missing
            };
        }
        if self.quote.trim().is_empty() || (self.prefix.is_empty() && self.suffix.is_empty()) {
            return Missing;
        }
        let result = Self::find_context(text, &self.quote, &self.prefix, &self.suffix);
        if !self.context_was_unique && matches!(result, Relocated(_)) {
            return Ambiguous;
        }
        result
    }

    fn find_context(
        text: &str,
        quote: &str,
        prefix: &str,
        suffix: &str,
    ) -> StoryEvidenceResolution {
        use StoryEvidenceResolution::{Ambiguous, Missing, Relocated};
        let mut found = None;
        let mut from = 0;
        // Consider overlaps too. Require surrounding context even for a unique quote.
        while let Some(relative) = text[from..].find(quote) {
            let start = from + relative;
            let end = start + quote.len();
            if text[..start].ends_with(prefix) && text[end..].starts_with(suffix) {
                if found.is_some() {
                    return Ambiguous;
                }
                found = Some(start..end);
            }
            from = start
                + text[start..]
                    .chars()
                    .next()
                    .expect("nonempty match")
                    .len_utf8();
        }
        found.map_or(Missing, Relocated)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{ContentHash, DocumentRevision, ROOT_ID};

    fn lease(document: u64, revision: u64, text: &str) -> DocumentLease {
        DocumentLease {
            entry_id: EntryId(document),
            revision: DocumentRevision(revision),
            content_hash: ContentHash::of(text.as_bytes()),
            content: text.into(),
        }
    }

    fn scope() -> StoryScope {
        StoryScope {
            workspace: [1; 32],
            book: StoryBookId::SingleNote(EntryId(3)),
        }
    }

    #[test]
    fn evidence_round_trip_rejects_wrong_scope_and_utf8_boundaries() {
        let original = lease(3, 1, "élan before");
        assert!(StoryEvidenceAnchor::capture(scope(), &original, 1..5).is_none());
        let anchor = StoryEvidenceAnchor::capture(scope(), &original, 0..5).unwrap();
        let json = serde_json::to_vec(&anchor).unwrap();
        let restored: StoryEvidenceAnchor = serde_json::from_slice(&json).unwrap();
        assert_eq!(restored.quote(), "élan");
        assert_eq!(
            restored.resolve(scope(), &original),
            StoryEvidenceResolution::Exact(0..5)
        );
        assert_eq!(
            restored.resolve(scope(), &lease(5, 1, "élan before")),
            StoryEvidenceResolution::OutsideScope
        );
        let other_workspace = StoryScope {
            workspace: [2; 32],
            ..scope()
        };
        assert_eq!(
            restored.resolve(other_workspace, &original),
            StoryEvidenceResolution::OutsideScope
        );
    }

    #[test]
    fn relocation_handles_duplicates_and_restored_bytes() {
        use StoryEvidenceResolution::*;
        let original =
            "The bell rang on the first platform. “Go.” Mara walked across the empty station.";
        let start = original.find("“Go.”").unwrap();
        let end = start + "“Go.”".len();
        let anchor =
            StoryEvidenceAnchor::capture(scope(), &lease(3, 1, original), start..end).unwrap();
        let header = "# Dawn\n\n";
        let moved = format!("{header}{original}");
        assert_eq!(
            anchor.resolve(scope(), &lease(3, 2, &moved)),
            Relocated(start + header.len()..end + header.len())
        );
        assert_eq!(
            anchor.resolve(scope(), &lease(3, 3, &format!("{original}\n\n{original}"))),
            Ambiguous
        );
        assert_eq!(
            anchor.resolve(scope(), &lease(3, 4, "The light went out. “Go.” Eli left.")),
            Missing
        );
        assert_eq!(
            anchor.resolve(scope(), &lease(3, 5, original)),
            Exact(start..end)
        );
    }

    #[test]
    fn deleting_one_original_duplicate_cannot_redirect_the_anchor() {
        let context =
            "The bell rang on the first platform. “Go.” Mara walked across the empty station.";
        let original = format!("{context}\n\n{context}");
        let start = original.rfind("“Go.”").unwrap();
        let anchor = StoryEvidenceAnchor::capture(
            scope(),
            &lease(3, 1, &original),
            start..start + "“Go.”".len(),
        )
        .unwrap();
        assert_eq!(
            anchor.resolve(scope(), &lease(3, 2, context)),
            StoryEvidenceResolution::Ambiguous
        );
    }

    #[test]
    fn old_workspace_uses_single_note_books_and_explicit_order_round_trips() {
        let mut workspace = WorkspaceDocument::seeded();
        let json = serde_json::to_string(&workspace).unwrap();
        assert!(!json.contains("story_books"));
        workspace = serde_json::from_str(&json).unwrap();
        assert_eq!(
            workspace.story_book_for(EntryId(3)),
            Some(StoryBookId::SingleNote(EntryId(3)))
        );
        assert_eq!(workspace.story_book_for(ROOT_ID), None);
        assert!(workspace
            .set_story_book(1, None, "Fog", vec![EntryId(3), EntryId(3)])
            .is_err());
        let order = vec![EntryId(5), EntryId(3)];
        let id = workspace
            .set_story_book(1, None, "Fog", order.clone())
            .unwrap();
        assert!(workspace
            .set_story_book(1, Some(id), "Rejected", order.clone())
            .is_err());
        assert!(workspace
            .set_story_book(2, None, "Overlap", vec![EntryId(3)])
            .is_err());
        let json = serde_json::to_vec(&workspace).unwrap();
        let mut reopened: WorkspaceDocument = serde_json::from_slice(&json).unwrap();
        reopened.validate().unwrap();
        assert_eq!(
            reopened.story_documents(StoryBookId::Book(id)),
            Some(order.as_slice())
        );
        reopened.delete(EntryId(5)).unwrap();
        assert_eq!(
            reopened.story_documents(StoryBookId::Book(id)),
            Some([EntryId(3)].as_slice())
        );
        reopened.validate().unwrap();
    }
}
