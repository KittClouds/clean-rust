#[cfg(test)]
mod tests;

use crate::{
    checked_revision, read_state, receipt, write_state, CommandReceipt, KernelError, KernelOutcome,
    KernelShared,
};
use phoenix_workspace::{
    open_document, BibleFields, DocumentLeaseToken, EntryId, StoryBible, StoryEvidenceAnchor,
    StoryScope, WorkspaceError, MAX_BIBLE_QUOTE,
};
use std::{ops::Range, sync::Arc};

#[derive(Debug)]
pub struct PinBibleFact {
    pub lease: DocumentLeaseToken,
    pub expected: u64,
    pub range: Range<usize>,
    pub entity_id: u64,
    pub fields: BibleFields,
    pub supersedes: Option<u64>,
}

#[derive(Debug)]
pub struct EditBibleFact {
    pub document: EntryId,
    pub expected: u64,
    pub id: u64,
    pub fields: BibleFields,
}

pub(super) enum Change {
    Pin(PinBibleFact),
    Edit(EditBibleFact),
    Remove {
        document: EntryId,
        expected: u64,
        id: u64,
    },
}

pub(super) fn apply(
    shared: &KernelShared,
    sequence: u64,
    change: Change,
) -> Result<CommandReceipt, KernelError> {
    let (document, expected) = match &change {
        Change::Pin(request) => (request.lease.entry_id, request.expected),
        Change::Edit(request) => (request.document, request.expected),
        Change::Remove {
            document, expected, ..
        } => (*document, *expected),
    };
    let (workspace, registry) = {
        let state = read_state(shared)?;
        if state.active_entry != document {
            return Err(KernelError::DocumentLeaseNotActive);
        }
        if let Change::Pin(request) = &change {
            if state
                .active_document_lease
                .as_ref()
                .map(|lease| lease.token())
                != Some(request.lease)
            {
                return Err(KernelError::DocumentLeaseNotActive);
            }
        }
        (
            Arc::clone(&state.workspace),
            Arc::clone(&state.entity_registry),
        )
    };
    let book = workspace
        .story_book_for(document)
        .ok_or(KernelError::ActiveEntryNotDocument(document))?;
    let result = StoryBible::update_owned(&shared.workspace_owner, expected, |bible| match change {
        Change::Pin(request) => {
            if request.range.len() > MAX_BIBLE_QUOTE {
                return Err(WorkspaceError::InvalidBible(
                    "select up to 4,096 bytes of evidence",
                ));
            }
            let lease = open_document(&shared.workspace_path, &workspace, document)?;
            if lease.token() != request.lease {
                return Err(WorkspaceError::StaleDocumentLease {
                    entry: document,
                    expected: request.lease.revision.0,
                    actual: lease.revision.0,
                });
            }
            let scope = StoryScope {
                workspace: *blake3::hash(shared.workspace_path.to_string_lossy().as_bytes())
                    .as_bytes(),
                book,
            };
            let evidence = StoryEvidenceAnchor::capture(scope, &lease, request.range).ok_or(
                WorkspaceError::InvalidBible("selection is empty or outside saved text"),
            )?;
            bible.pin(
                &registry,
                request.entity_id,
                request.fields,
                evidence,
                request.supersedes,
            )
        }
        Change::Edit(request) => bible.edit(book, request.id, request.fields),
        Change::Remove { id, .. } => bible.remove(book, id),
    });
    let (bible, id) = match result {
        Ok(result) => result,
        Err(error @ WorkspaceError::StaleBible { .. }) => {
            write_state(shared)?.story_bible = load(&shared.workspace_path);
            return Err(error.into());
        }
        Err(error) => return Err(error.into()),
    };
    let mut state = write_state(shared)?;
    state.story_bible = Ok(Arc::new(bible));
    state.revision = checked_revision(state.revision)?;
    Ok(receipt(
        sequence,
        state.revision,
        KernelOutcome::BibleFactSaved(id),
    ))
}

/// Keyword-derived material for manual review in the current saved note.
#[derive(Debug)]
pub struct BibleSuggestion {
    pub range: Range<usize>,
    pub key: Box<str>,
    pub value: Box<str>,
}

pub fn suggestions(
    snapshot: &crate::KernelSnapshot,
    lease: &phoenix_workspace::DocumentLease,
    entity: u64,
) -> Option<Vec<BibleSuggestion>> {
    use hashbrown::{HashMap, HashSet};
    use phoenix_graph_generation_v2::{
        CandidateEvidenceBindingRecord, CanonicalEntityBindingRecord, EvidenceRecord,
        MemoryStateCandidateRecord, PageKind,
    };

    crate::appearances::AppearanceKey::from_snapshot(snapshot, lease)?;
    let graph = snapshot.graph_generation_v2.as_ref()?;
    let registry = &snapshot.entity_registry;
    let canonical: HashMap<_, _> = graph
        .typed_page::<CanonicalEntityBindingRecord>(PageKind::CanonicalEntityBindings)
        .ok()?
        .iter()
        .map(|row| (row.source_entity_id, row.canonical_entity_id))
        .collect();
    let resolve = |id| registry.resolve_identity(canonical.get(&id).copied().unwrap_or(id));
    let evidence: HashMap<_, _> = graph
        .typed_page::<EvidenceRecord>(PageKind::Evidence)
        .ok()?
        .iter()
        .map(|row| (row.id, row))
        .collect();
    let bindings = graph
        .typed_page::<CandidateEvidenceBindingRecord>(PageKind::CandidateEvidenceBindings)
        .ok()?;
    let mut seen = HashSet::new();
    let mut suggestions = Vec::new();
    for row in graph
        .typed_page::<MemoryStateCandidateRecord>(PageKind::MemoryStateCandidates)
        .ok()?
    {
        if resolve(row.subject_id) != Some(entity) {
            continue;
        }
        let start = row.evidence_start as usize;
        let end = start.checked_add(row.evidence_count as usize)?;
        let Some(span) = bindings
            .get(start..end)?
            .iter()
            .filter(|binding| binding.candidate_id == row.candidate_id)
            .filter_map(|binding| evidence.get(&binding.evidence_id))
            .filter(|item| resolve(item.entity_id) == Some(entity))
            .find(|item| {
                let range = item.start as usize..item.end as usize;
                range.len() <= MAX_BIBLE_QUOTE
                    && lease
                        .content
                        .get(range)
                        .is_some_and(|text| !text.trim().is_empty())
            })
        else {
            continue;
        };
        let key = graph.resolve_string(row.key).ok()?;
        let value = graph.resolve_string(row.value).ok()?;
        if key.trim().is_empty()
            || value.trim().is_empty()
            || !seen.insert((span.start, span.end, key, value))
        {
            continue;
        }
        suggestions.push(BibleSuggestion {
            range: span.start as usize..span.end as usize,
            key: key.into(),
            value: value.into(),
        });
    }
    suggestions.sort_unstable_by(|a, b| {
        (a.range.start, a.range.end, &a.key, &a.value).cmp(&(
            b.range.start,
            b.range.end,
            &b.key,
            &b.value,
        ))
    });
    Some(suggestions)
}

pub(super) fn load(path: &std::path::Path) -> Result<Arc<StoryBible>, Arc<str>> {
    StoryBible::load(path)
        .map(Arc::new)
        .map_err(|err| Arc::from(err.to_string()))
}
