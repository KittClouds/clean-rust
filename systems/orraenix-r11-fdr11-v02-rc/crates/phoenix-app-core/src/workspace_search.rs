//! Read-only lexical search over the saved workspace, independent of graph and chat state.
use std::ops::Range;
use std::path::Path;
use std::sync::Arc;

use hashbrown::HashMap;
use phoenix_lexical_qps::{
    DocumentInput, FieldConfig, QpsBuilder, QpsConfig, QpsError, QpsIndex, SearchHit, SearchScratch,
};
use phoenix_workspace::{
    open_document, DocumentLease, DocumentLeaseToken, EntryId, EntryKind, WorkspaceDocument,
    WorkspaceError,
};

mod passages;
use passages::{Passages, Snippet};

const RESULT_LIMIT: usize = 24;
const MAX_QUERY_BYTES: usize = 512;
const MAX_WORKSPACE_BYTES: usize = 64 * 1024 * 1024;
const MAX_ROWS: usize = 100_000;
const FIELDS: [FieldConfig; 2] = [
    FieldConfig::new("title", 2.0, 0.3, 1.0),
    FieldConfig::new("passage", 1.0, 0.75, 0.0),
];

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SearchScope {
    Workspace,
    Note(EntryId),
}

#[derive(Clone, Debug)]
pub struct WorkspaceSearchHit {
    pub lease: DocumentLeaseToken,
    pub note: Arc<str>,
    pub path: Arc<str>,
    pub heading: Option<Arc<str>>,
    pub kind: SearchKind,
    pub source: Option<Range<u32>>,
    pub snippet: String,
    pub snippet_match: Option<Range<usize>>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum SearchKind {
    Note,
    Heading,
    Passage,
}

#[derive(Debug, thiserror::Error)]
pub enum WorkspaceSearchError {
    #[error(transparent)]
    Workspace(#[from] WorkspaceError),
    #[error(transparent)]
    Ranker(QpsError),
    #[error("Search is limited to 512 bytes and 32 words.")]
    QueryLimit,
    #[error("This scope exceeds the search index limit. Try searching the current note.")]
    IndexLimit,
}

impl From<QpsError> for WorkspaceSearchError {
    fn from(error: QpsError) -> Self {
        match error {
            QpsError::QueryTooLarge => Self::QueryLimit,
            error => Self::Ranker(error),
        }
    }
}

struct Note {
    lease: DocumentLease,
    name: Arc<str>,
    path: Arc<str>,
}

struct Row {
    note: usize,
    source: Option<Range<u32>>,
    kind: SearchKind,
    heading: Option<usize>,
}

pub struct WorkspaceSearchIndex {
    index: QpsIndex,
    notes: Box<[Note]>,
    headings: Box<[Arc<str>]>,
    rows: Box<[Row]>,
    exact_navigation: HashMap<String, Vec<usize>>,
    scratch: SearchScratch,
    hits: Vec<SearchHit>,
}

impl WorkspaceSearchIndex {
    pub fn build(
        workspace_path: &Path,
        workspace: &WorkspaceDocument,
        scope: SearchScope,
    ) -> Result<Self, WorkspaceSearchError> {
        let config = QpsConfig::default();
        let mut builder = QpsBuilder::new(FIELDS, config)?;
        let mut notes = Vec::new();
        let mut rows = Vec::new();
        let mut headings = Vec::new();
        let mut source_bytes = 0;
        let mut exact_navigation: HashMap<String, Vec<usize>> = HashMap::new();

        for entry in workspace.entries().iter().filter(|entry| {
            entry.kind == EntryKind::Note
                && (scope == SearchScope::Workspace || scope == SearchScope::Note(entry.id))
        }) {
            let lease = open_document(workspace_path, workspace, entry.id)?;
            source_bytes += lease.content.len();
            if source_bytes > MAX_WORKSPACE_BYTES {
                return Err(WorkspaceSearchError::IndexLimit);
            }
            let note = notes.len();
            add_navigation_label(&mut exact_navigation, &entry.name, rows.len());
            insert(
                &mut builder,
                &mut rows,
                Row {
                    note,
                    source: None,
                    kind: SearchKind::Note,
                    heading: None,
                },
                &[&entry.name, ""],
            )?;
            let mut heading = None;
            for passage in Passages::new(&lease.content) {
                let text = &lease.content[passage.bytes.clone()];
                let (kind, fields) = if passage.heading {
                    heading = Some(headings.len());
                    // Keep the breadcrumb compact even when a heading is unusually long.
                    headings.push(Arc::from(passages::shorten(text, 96)));
                    add_navigation_label(&mut exact_navigation, text, rows.len());
                    let without_markup = text.trim_start_matches('#').trim_start();
                    if let Some(title) = passages::chapter_title(without_markup) {
                        add_navigation_label(&mut exact_navigation, title, rows.len());
                    }
                    (SearchKind::Heading, [text, ""])
                } else {
                    (SearchKind::Passage, ["", text])
                };
                insert(
                    &mut builder,
                    &mut rows,
                    Row {
                        note,
                        source: Some(passage.bytes.start as u32..passage.bytes.end as u32),
                        kind,
                        heading,
                    },
                    &fields,
                )?;
            }
            notes.push(Note {
                lease,
                name: Arc::from(entry.name.as_str()),
                path: Arc::from(workspace.path_for(entry.id)?),
            });
        }
        let index = builder.build()?;
        Ok(Self {
            index,
            notes: notes.into_boxed_slice(),
            headings: headings.into_boxed_slice(),
            scratch: SearchScratch::with_document_capacity(rows.len(), config.maximum_query_groups),
            rows: rows.into_boxed_slice(),
            exact_navigation,
            hits: Vec::with_capacity(RESULT_LIMIT),
        })
    }

    pub fn row_count(&self) -> usize {
        self.rows.len()
    }

    pub fn search(&mut self, query: &str) -> Result<Vec<WorkspaceSearchHit>, WorkspaceSearchError> {
        if query.len() > MAX_QUERY_BYTES {
            return Err(WorkspaceSearchError::QueryLimit);
        }
        match self
            .index
            .search_into(query, RESULT_LIMIT, &mut self.scratch, &mut self.hits)
        {
            Ok(_) => {}
            Err(QpsError::EmptyQuery) => return Ok(Vec::new()),
            Err(error) => return Err(error.into()),
        }
        let terms: Vec<_> = passages::tokens(query)
            .map(|(term, _)| term.chars().flat_map(char::to_lowercase).collect())
            .collect();
        // Exact structural names are direct navigation targets. Preserve the
        // frozen QPS order among all other results.
        let exact = self
            .exact_navigation
            .get(&terms.join(" "))
            .map(Vec::as_slice)
            .unwrap_or_default();
        let ranked = self
            .hits
            .iter()
            .map(|hit| hit.external_id as usize)
            .filter(|row| exact.binary_search(row).is_err());
        Ok(exact
            .iter()
            .copied()
            .chain(ranked)
            .take(RESULT_LIMIT)
            .map(|row| {
                let row = &self.rows[row];
                let note = &self.notes[row.note];
                let text = match &row.source {
                    Some(range) => &note.lease.content[range.start as usize..range.end as usize],
                    None => &note.name,
                };
                let Snippet {
                    text,
                    matched,
                    source_match,
                } = Snippet::new(text, &terms);
                let source = row.source.clone().map(|range| {
                    source_match.map_or(range.clone(), |matched| {
                        range.start + matched.start as u32..range.start + matched.end as u32
                    })
                });
                WorkspaceSearchHit {
                    lease: note.lease.token(),
                    note: Arc::clone(&note.name),
                    path: Arc::clone(&note.path),
                    heading: row
                        .heading
                        .map(|heading| Arc::clone(&self.headings[heading])),
                    kind: row.kind,
                    source,
                    snippet: text,
                    snippet_match: matched,
                }
            })
            .collect())
    }
}

fn add_navigation_label(index: &mut HashMap<String, Vec<usize>>, label: &str, row: usize) {
    let mut key = String::with_capacity(label.len());
    for (term, _) in passages::tokens(label) {
        if !key.is_empty() {
            key.push(' ');
        }
        key.extend(term.chars().flat_map(char::to_lowercase));
    }
    if !key.is_empty() {
        index.entry(key).or_default().push(row);
    }
}

fn insert(
    builder: &mut QpsBuilder,
    rows: &mut Vec<Row>,
    row: Row,
    fields: &[&str],
) -> Result<(), WorkspaceSearchError> {
    if rows.len() == MAX_ROWS {
        return Err(WorkspaceSearchError::IndexLimit);
    }
    builder.insert(DocumentInput {
        external_id: rows.len() as u64,
        fields,
    })?;
    rows.push(row);
    Ok(())
}

#[cfg(test)]
mod tests;
