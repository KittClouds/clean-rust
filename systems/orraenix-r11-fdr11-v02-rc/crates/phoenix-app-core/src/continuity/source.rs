use super::*;
use crate::appearances::{AppearanceIndex, AppearanceKey};
use phoenix_alex::{Entry, Lexicon, Resolution};
use phoenix_graph_generation_v2::{
    CanonicalEntityBindingRecord, MentionRecord, PageKind, SentenceRecord,
};
use phoenix_workspace::{open_document, BibleFact, BibleKind, BibleScope, StoryEvidenceResolution};
use std::path::Path;

pub(super) struct ResolvedFact<'a> {
    pub id: u64,
    pub revision: u64,
    pub key: &'a str,
    pub value: &'a str,
    pub evidence: Evidence,
    pub document_order: usize,
    pub source_end: u32,
}

pub(super) struct NameEvidence {
    pub entity: u64,
    pub raw: Evidence,
    pub sentence: Evidence,
}

pub(super) fn scan(
    path: &Path,
    snapshot: &KernelSnapshot,
) -> Result<ContinuityReview, KernelError> {
    let active = snapshot
        .active_document_lease
        .as_ref()
        .ok_or(KernelError::ActiveEntryNotDocument(snapshot.active_entry))?;
    let book = snapshot
        .workspace
        .story_book_for(active.entry_id)
        .ok_or(KernelError::ActiveEntryNotDocument(active.entry_id))?;
    let order: HashMap<_, _> = snapshot
        .workspace
        .story_documents(book)
        .unwrap_or_default()
        .iter()
        .enumerate()
        .map(|(order, &id)| (id, order))
        .collect();
    let registry = &snapshot.entity_registry;
    let bible = snapshot
        .story_bible
        .as_ref()
        .map_err(|_| WorkspaceError::InvalidContinuity("repair the Bible before scanning"))?;
    let ledger = ContinuityDecisions::load(path)?;
    let decisions = DismissalIndex::build(&ledger, book, registry);
    let known: HashSet<_> = registry.entities().iter().map(|entity| entity.id).collect();

    let graph =
        AppearanceKey::from_snapshot(snapshot, active).and(snapshot.graph_generation_v2.as_deref());
    let presence = AppearanceIndex::build(snapshot, active);
    let sentences = graph
        .and_then(|graph| graph.typed_page::<SentenceRecord>(PageKind::Sentences).ok())
        .unwrap_or_default();
    let spans = SentenceSpans::new(sentences, active);
    let mut sources = HashMap::new();
    sources.insert(active.entry_id, Arc::clone(active));
    let mut unavailable = HashSet::new();
    let all: Vec<_> = bible.facts_in_book(book).collect();
    let superseded: HashSet<_> = all.iter().filter_map(|fact| fact.supersedes).collect();
    let mut facts: HashMap<u64, Vec<ResolvedFact<'_>>> = HashMap::new();
    let mut unresolved_assertions = 0;
    for fact in all {
        if fact.fields.kind != BibleKind::Established
            || fact.fields.scope != BibleScope::Book
            || superseded.contains(&fact.id)
        {
            continue;
        }
        let Some(entity) = registry
            .resolve_identity(fact.entity_id)
            .filter(|id| known.contains(id))
        else {
            continue;
        };
        let document = fact.evidence.document();
        if let Some(&document_order) = order.get(&document) {
            if !sources.contains_key(&document) && !unavailable.contains(&document) {
                match open_document(path, &snapshot.workspace, document) {
                    Ok(lease) => {
                        sources.insert(document, Arc::new(lease));
                    }
                    Err(_) => {
                        unavailable.insert(document);
                    }
                }
            }
            if let Some(source) = sources.get(&document) {
                if let Some(resolved) = resolve_fact(fact, source, book, document_order, &spans) {
                    facts.entry(entity).or_default().push(resolved);
                    continue;
                }
            }
        }
        unresolved_assertions += 1;
    }

    let mut names = Vec::new();
    if let Some(graph) = graph {
        let canonical: HashMap<_, _> = graph
            .typed_page::<CanonicalEntityBindingRecord>(PageKind::CanonicalEntityBindings)?
            .iter()
            .map(|binding| (binding.source_entity_id, binding.canonical_entity_id))
            .collect();
        let mut first: HashMap<u64, Evidence> = HashMap::new();
        let rows = graph.typed_page::<MentionRecord>(PageKind::Mentions)?;
        for row in rows {
            let source_id = canonical
                .get(&row.entity_id)
                .copied()
                .unwrap_or(row.entity_id);
            if let Some(id) = registry
                .resolve_identity(source_id)
                .filter(|id| known.contains(id))
            {
                choose_name_evidence(&mut first, id, active, row.start, row.end);
            }
        }
        for (mention, entity) in registry.active_mentions_for(active) {
            choose_name_evidence(&mut first, entity.id, active, mention.start, mention.end);
        }
        names.extend(first.into_iter().map(|(entity, raw)| NameEvidence {
            entity,
            raw,
            sentence: spans.expand(raw),
        }));
        names.sort_unstable_by_key(|row| row.entity);
    }
    let hits = if names.is_empty() {
        Vec::new()
    } else {
        let lexicon = Lexicon::build(
            &registry
                .entities()
                .iter()
                .map(|entity| Entry {
                    id: entity.id,
                    label: entity.label.clone(),
                    aliases: entity.aliases.clone(),
                    kind: entity.kind,
                })
                .collect::<Vec<_>>(),
        )
        .map_err(|error| KernelError::EntityHighlightIndex(error.to_string()))?;
        let mut ambiguous: HashSet<Box<[u64]>> = HashSet::new();
        for hit in lexicon.scan(&active.content) {
            if let Resolution::Ambiguous(ids) = hit.resolution {
                ambiguous.insert(ids);
            }
        }
        ambiguous.into_iter().collect()
    };
    let findings = rules::evaluate(
        &facts,
        registry,
        presence.as_ref(),
        &spans,
        order[&active.entry_id],
        &names,
        &hits,
    );
    Ok(ContinuityReview {
        book,
        scanned_note: active.entry_id,
        has_verified_graph: graph.is_some(),
        unresolved_assertions,
        findings: findings.into_boxed_slice(),
        decisions,
        sources,
        search_key: ScanKey::from_snapshot(snapshot)
            .ok_or(WorkspaceError::InvalidContinuity("scan authority changed"))?,
    })
}

fn resolve_fact<'a>(
    fact: &'a BibleFact,
    lease: &DocumentLease,
    book: StoryBookId,
    document_order: usize,
    spans: &SentenceSpans,
) -> Option<ResolvedFact<'a>> {
    let range = match fact.resolve_evidence(Some(book), lease) {
        StoryEvidenceResolution::Exact(range) | StoryEvidenceResolution::Relocated(range) => range,
        _ => return None,
    };
    let raw = from_range(
        lease,
        u32::try_from(range.start).ok()?,
        u32::try_from(range.end).ok()?,
    )?;
    Some(ResolvedFact {
        id: fact.id,
        revision: fact.revision,
        key: &fact.fields.key,
        value: &fact.fields.value,
        evidence: spans.expand(raw),
        document_order,
        source_end: raw.end,
    })
}

fn choose_name_evidence(
    first: &mut HashMap<u64, Evidence>,
    id: u64,
    lease: &DocumentLease,
    start: u32,
    end: u32,
) {
    if let Some(evidence) = from_range(lease, start, end) {
        first
            .entry(id)
            .and_modify(|prior| {
                if (start, end) < (prior.start, prior.end) {
                    *prior = evidence;
                }
            })
            .or_insert(evidence);
    }
}

pub(super) fn from_range(lease: &DocumentLease, start: u32, end: u32) -> Option<Evidence> {
    let evidence = Evidence {
        lease: lease.token(),
        start,
        end,
    };
    evidence
        .quote(lease)
        .filter(|quote| start < end && !quote.trim().is_empty())?;
    Some(evidence)
}

pub(super) struct SentenceSpans<'a> {
    pub lease: &'a DocumentLease,
    ranges: Vec<(u32, u32)>,
}

impl<'a> SentenceSpans<'a> {
    pub fn new(sentences: &[SentenceRecord], lease: &'a DocumentLease) -> Self {
        let mut ranges: Vec<_> = sentences
            .iter()
            .filter(|row| {
                row.end.saturating_sub(row.start) <= 4096
                    && from_range(lease, row.start, row.end).is_some()
            })
            .map(|row| (row.start, row.end))
            .collect();
        ranges.sort_unstable();
        Self { lease, ranges }
    }

    // A published sentence can start in a Markdown fence or run across a
    // paragraph break. Keep the source witness within its paragraph where possible.
    fn bound_context(&self, evidence: Evidence, start: u32, end: u32) -> Evidence {
        use memchr::memmem::{find, rfind};
        let text = self.lease.content.as_bytes();
        let before = &text[start as usize..evidence.start as usize];
        let after = &text[evidence.end as usize..end as usize];
        let breaks: [&[u8]; 2] = [b"\n\n", b"\r\n\r\n"];
        let left = breaks
            .iter()
            .filter_map(|pattern| rfind(before, pattern).map(|offset| offset + pattern.len()))
            .max()
            .unwrap_or(0);
        let right = breaks
            .iter()
            .filter_map(|pattern| find(after, pattern))
            .min()
            .unwrap_or(after.len());
        Evidence {
            start: start + left as u32,
            end: evidence.end + right as u32,
            ..evidence
        }
    }

    pub fn expand(&self, evidence: Evidence) -> Evidence {
        if self.lease.token() != evidence.lease {
            return evidence;
        }
        self.ranges
            .partition_point(|&(start, _)| start <= evidence.start)
            .checked_sub(1)
            .map(|i| self.ranges[i])
            .filter(|&(_, end)| evidence.end <= end)
            .map_or(evidence, |(start, end)| {
                self.bound_context(evidence, start, end)
            })
    }
}
