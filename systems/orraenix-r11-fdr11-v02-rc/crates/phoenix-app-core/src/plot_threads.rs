use crate::{
    appearances::AppearanceKey, continuity::Evidence, KernelError, KernelSnapshot, PhoenixKernel,
};
use hashbrown::{HashMap, HashSet};
use phoenix_graph_generation_v2::{
    CanonicalEntityBindingRecord, ChapterRecord, MentionRecord, PageKind, SentenceRecord,
};
use phoenix_workspace::{
    open_document, AnchorKind, DocumentLease, DocumentLeaseToken, EntryId, PlotThread,
    PlotThreadAction, PlotThreads, StoryBookId, StoryEvidenceAnchor, StoryEvidenceResolution,
    ThreadAnchor, ThreadStatus, WorkspaceError,
};
use std::ops::Range;

pub fn anchor_evidence(
    anchor: &ThreadAnchor,
    book: StoryBookId,
    lease: &DocumentLease,
) -> Option<Evidence> {
    let range = match anchor.resolve(book, lease) {
        StoryEvidenceResolution::Exact(range) | StoryEvidenceResolution::Relocated(range) => range,
        _ => return None,
    };
    Some(Evidence {
        lease: lease.token(),
        start: range.start.try_into().ok()?,
        end: range.end.try_into().ok()?,
    })
}

impl PhoenixKernel {
    pub fn capture_plot_anchor(
        &self,
        token: DocumentLeaseToken,
        range: Range<usize>,
        kind: AnchorKind,
    ) -> Result<ThreadAnchor, KernelError> {
        let snapshot = self.snapshot()?;
        if snapshot
            .active_document_lease
            .as_ref()
            .map(|lease| lease.token())
            != Some(token)
        {
            return Err(WorkspaceError::InvalidPlotThread(
                "the selected note changed. Select the evidence again",
            )
            .into());
        }
        if range.end.saturating_sub(range.start) > 4096 {
            return Err(
                WorkspaceError::InvalidPlotThread("select no more than 4,096 bytes").into(),
            );
        }
        let scope = self
            .story_scope(token.entry_id)?
            .ok_or(WorkspaceError::InvalidPlotThread(
                "open a note to attach thread evidence",
            ))?;
        let lease = open_document(self.workspace_path(), &snapshot.workspace, token.entry_id)?;
        if lease.token() != token {
            return Err(WorkspaceError::InvalidPlotThread(
                "the saved note changed. Select the evidence again",
            )
            .into());
        }
        let source = StoryEvidenceAnchor::capture(scope, &lease, range)
            .ok_or(WorkspaceError::InvalidPlotThread("select valid saved text"))?;
        Ok(ThreadAnchor { kind, source })
    }

    pub fn update_plot_threads(
        &self,
        book: StoryBookId,
        expected: u64,
        action: PlotThreadAction,
    ) -> Result<(PlotThreads, Option<u64>), KernelError> {
        let snapshot = self.snapshot()?;
        if snapshot.workspace.story_book_for(snapshot.active_entry) != Some(book) {
            return Err(
                WorkspaceError::InvalidPlotThread("open a note in the thread's book").into(),
            );
        }
        if let PlotThreadAction::Add { anchor, .. } | PlotThreadAction::Start { anchor, .. } =
            &action
        {
            let lease = snapshot.active_document_lease.as_deref().ok_or(
                WorkspaceError::InvalidPlotThread("open a saved note to attach evidence"),
            )?;
            if snapshot.workspace.story_book_for(anchor.source.document()) != Some(book)
                || !matches!(
                    anchor.resolve(book, lease),
                    StoryEvidenceResolution::Exact(_)
                )
                || open_document(self.workspace_path(), &snapshot.workspace, lease.entry_id)?
                    .token()
                    != lease.token()
            {
                return Err(WorkspaceError::InvalidPlotThread(
                    "the source changed. Select the evidence again",
                )
                .into());
            }
        }
        Ok(PlotThreads::update_owned(
            self.workspace_writer(),
            book,
            expected,
            action,
        )?)
    }
}

#[derive(Debug)]
pub struct ThreadChapter {
    pub title: String,
    start: u32,
    end: u32,
}

#[derive(Debug)]
pub struct ThreadMark {
    pub chapter: usize,
    pub confirmed: [usize; 3],
    pub suggestion: Option<Evidence>,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum ThreadWarning {
    Untouched(usize),
    OpenAtSavedEnd,
}

#[derive(Debug)]
pub struct ThreadActivity {
    pub id: u64,
    pub marks: Vec<ThreadMark>,
    pub warnings: Vec<ThreadWarning>,
}

#[derive(Debug)]
pub struct PlotActivity {
    pub book: StoryBookId,
    pub document: EntryId,
    pub has_chapters: bool,
    pub suggestions_available: bool,
    pub chapters: Vec<ThreadChapter>,
    pub threads: Vec<ThreadActivity>,
}

impl PlotActivity {
    pub fn build(
        snapshot: &KernelSnapshot,
        ledger: &PlotThreads,
        suggestions: bool,
    ) -> Option<Self> {
        let lease = snapshot.active_document_lease.as_deref()?;
        let book = snapshot.workspace.story_book_for(lease.entry_id)?;
        let graph = AppearanceKey::from_snapshot(snapshot, lease)
            .and(snapshot.graph_generation_v2.as_deref());
        let mut chapters = Vec::new();
        if let Some(graph) = graph {
            for row in graph.typed_page::<ChapterRecord>(PageKind::Chapters).ok()? {
                if row.start >= row.end
                    || lease
                        .content
                        .get(row.start as usize..row.end as usize)
                        .is_none()
                {
                    continue;
                }
                chapters.push(ThreadChapter {
                    title: graph
                        .resolve_string(row.title)
                        .ok()
                        .filter(|title| !title.trim().is_empty())
                        .map(str::to_owned)
                        .unwrap_or_else(|| format!("Chapter {}", row.ordinal + 1)),
                    start: row.start,
                    end: row.end,
                });
            }
        }
        chapters.sort_unstable_by_key(|chapter| chapter.start);
        let has_chapters = !chapters.is_empty();
        if !has_chapters {
            chapters.push(ThreadChapter {
                title: "Saved note".into(),
                start: 0,
                end: lease.content.len().try_into().ok()?,
            });
        }
        let is_book_end = snapshot.workspace.story_documents(book)?.last() == Some(&lease.entry_id);
        let rows: Vec<_> = ledger.for_book(book).collect();
        let mut by_thread = HashMap::new();
        let mut by_entity: HashMap<u64, Vec<usize>> = HashMap::new();
        for (index, thread) in rows.iter().enumerate() {
            if suggestions {
                let mut seen = HashSet::new();
                for entity in thread
                    .entities
                    .iter()
                    .filter_map(|&id| snapshot.entity_registry.resolve_identity(id))
                {
                    if seen.insert(entity) {
                        by_entity.entry(entity).or_default().push(index);
                    }
                }
            }
            let marks = confirmed_marks(thread, book, lease, &chapters);
            by_thread.insert(index, marks);
        }
        let suggestions_available = graph.is_some() && has_chapters;
        if let Some(graph) = graph.filter(|_| suggestions && has_chapters && !by_entity.is_empty())
        {
            add_suggestions(
                snapshot,
                lease,
                graph,
                &chapters,
                &by_entity,
                &mut by_thread,
            )?;
        }
        let threads = rows
            .into_iter()
            .enumerate()
            .map(|(index, thread)| {
                let mut marks = by_thread.remove(&index).unwrap_or_default();
                marks.sort_unstable_by_key(|mark| mark.chapter);
                let last = marks
                    .iter()
                    .rfind(|mark| mark.confirmed.iter().any(|&count| count != 0))
                    .map(|mark| mark.chapter);
                ThreadActivity {
                    id: thread.id,
                    marks,
                    warnings: warnings(
                        thread.status,
                        last,
                        chapters.len(),
                        has_chapters,
                        is_book_end && !lease.content.trim().is_empty(),
                        usize::from(ledger.gap(book)),
                    ),
                }
            })
            .collect();
        Some(Self {
            book,
            document: lease.entry_id,
            has_chapters,
            suggestions_available,
            chapters,
            threads,
        })
    }
}

fn chapter_at(chapters: &[ThreadChapter], byte: u32) -> Option<usize> {
    let index = chapters
        .partition_point(|row| row.start <= byte)
        .checked_sub(1)?;
    (byte < chapters[index].end).then_some(index)
}

fn confirmed_marks(
    thread: &PlotThread,
    book: StoryBookId,
    lease: &DocumentLease,
    chapters: &[ThreadChapter],
) -> Vec<ThreadMark> {
    let mut counts = std::collections::BTreeMap::<usize, [usize; 3]>::new();
    for anchor in &thread.anchors {
        if let Some(evidence) = anchor_evidence(anchor, book, lease) {
            if let Some(chapter) = chapter_at(chapters, evidence.start) {
                let kind = match anchor.kind {
                    AnchorKind::Setup => 0,
                    AnchorKind::Development => 1,
                    AnchorKind::Payoff => 2,
                };
                counts.entry(chapter).or_default()[kind] += 1;
            }
        }
    }
    counts
        .into_iter()
        .map(|(chapter, confirmed)| ThreadMark {
            chapter,
            confirmed,
            suggestion: None,
        })
        .collect()
}

fn warnings(
    status: ThreadStatus,
    last: Option<usize>,
    chapter_count: usize,
    has_chapters: bool,
    is_book_end: bool,
    threshold: usize,
) -> Vec<ThreadWarning> {
    if status != ThreadStatus::Open {
        return Vec::new();
    }
    let gap = last.map_or(0, |last| chapter_count.saturating_sub(last + 1));
    let mut warnings = Vec::new();
    if has_chapters && gap >= threshold {
        warnings.push(ThreadWarning::Untouched(gap));
    }
    if is_book_end {
        warnings.push(ThreadWarning::OpenAtSavedEnd);
    }
    warnings
}

fn add_suggestions(
    snapshot: &KernelSnapshot,
    lease: &DocumentLease,
    graph: &phoenix_graph_generation_v2::VerifiedGraphGenerationV2,
    chapters: &[ThreadChapter],
    by_entity: &HashMap<u64, Vec<usize>>,
    by_thread: &mut HashMap<usize, Vec<ThreadMark>>,
) -> Option<()> {
    let canonical: HashMap<_, _> = graph
        .typed_page::<CanonicalEntityBindingRecord>(PageKind::CanonicalEntityBindings)
        .ok()?
        .iter()
        .map(|row| (row.source_entity_id, row.canonical_entity_id))
        .collect();
    let sentences = graph
        .typed_page::<SentenceRecord>(PageKind::Sentences)
        .ok()?;
    let mut sentence_hits = Vec::new();
    for mention in graph.typed_page::<MentionRecord>(PageKind::Mentions).ok()? {
        let id = *canonical
            .get(&mention.entity_id)
            .unwrap_or(&mention.entity_id);
        let Some(id) = snapshot.entity_registry.resolve_identity(id) else {
            continue;
        };
        let Some(threads) = by_entity.get(&id) else {
            continue;
        };
        let Some(sentence) = sentences.get(mention.sentence_index as usize) else {
            continue;
        };
        if sentence.start <= mention.start
            && mention.end <= sentence.end
            && mention.start < mention.end
        {
            sentence_hits.extend(
                threads
                    .iter()
                    .map(|&thread| (thread, mention.sentence_index, id)),
            );
        }
    }
    sentence_hits.sort_unstable();
    sentence_hits.dedup();
    let mut seen = HashSet::new();
    for pair in sentence_hits.windows(2) {
        let [(thread, sentence, _), (other, other_sentence, _)] = pair else {
            continue;
        };
        if (thread, sentence) != (other, other_sentence) {
            continue;
        }
        let row = sentences[*sentence as usize];
        let Some(chapter) = chapter_at(chapters, row.start) else {
            continue;
        };
        let quote = lease.content.get(row.start as usize..row.end as usize);
        if !quote.is_some_and(|quote| !quote.trim().is_empty() && quote.len() <= 4096)
            || !seen.insert((*thread, chapter))
        {
            continue;
        }
        let evidence = Evidence {
            lease: lease.token(),
            start: row.start,
            end: row.end,
        };
        let marks = by_thread.entry(*thread).or_default();
        if let Some(mark) = marks.iter_mut().find(|mark| mark.chapter == chapter) {
            mark.suggestion = Some(evidence);
        } else {
            marks.push(ThreadMark {
                chapter,
                confirmed: [0; 3],
                suggestion: Some(evidence),
            });
        }
    }
    Some(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn authored_thread_reopens_with_its_source_and_rejects_a_stale_update(
    ) -> Result<(), Box<dyn std::error::Error>> {
        use crate::KernelCommand;
        let path = std::env::temp_dir()
            .join(format!("phoenix-plot-thread-test-{}", std::process::id()))
            .join("workspace.json");
        let kernel = PhoenixKernel::start(path.clone(), None)?;
        let note = EntryId(3);
        kernel.execute(KernelCommand::SelectEntry(note))?;
        let lease = kernel
            .snapshot()?
            .active_document_lease
            .ok_or("missing note")?;
        let content = "A brass key was left on the table.\n\nShe unlocked the door.";
        kernel.execute(KernelCommand::SaveDocument {
            lease: lease.token(),
            content: content.into(),
        })?;
        let lease = kernel
            .snapshot()?
            .active_document_lease
            .ok_or("missing note after save")?;
        let book = StoryBookId::SingleNote(note);
        let setup = kernel.capture_plot_anchor(lease.token(), 0..34, AnchorKind::Setup)?;
        let (_, id) = kernel.update_plot_threads(
            book,
            0,
            PlotThreadAction::Start {
                title: "The brass key".into(),
                anchor: setup,
            },
        )?;
        let id = id.ok_or("missing thread id")?;
        let start = content
            .find("She unlocked")
            .ok_or("missing payoff content")?;
        let payoff =
            kernel.capture_plot_anchor(lease.token(), start..content.len(), AnchorKind::Payoff)?;
        assert!(kernel
            .update_plot_threads(
                book,
                0,
                PlotThreadAction::Add {
                    id,
                    anchor: payoff.clone()
                }
            )
            .is_err());
        kernel.update_plot_threads(book, 1, PlotThreadAction::Add { id, anchor: payoff })?;
        kernel.shutdown()?;
        drop(kernel);
        let ledger = PlotThreads::load(&path)?;
        let thread = ledger
            .for_book(book)
            .next()
            .ok_or("missing thread after restart")?;
        assert_eq!(
            thread.anchors.iter().map(|a| a.kind).collect::<Vec<_>>(),
            [AnchorKind::Setup, AnchorKind::Payoff]
        );
        let reopened = PhoenixKernel::start(path.clone(), None)?;
        let snapshot = reopened.snapshot()?;
        let activity = PlotActivity::build(&snapshot, &ledger, false).ok_or("missing activity")?;
        assert_eq!(activity.threads[0].marks[0].confirmed, [1, 0, 1]);
        assert!(activity.threads[0].marks[0].suggestion.is_none());
        reopened.shutdown()?;
        drop(reopened);
        std::fs::remove_dir_all(path.parent().ok_or("temporary workspace missing parent")?)?;
        Ok(())
    }

    #[test]
    fn confirmed_activity_alone_can_clear_the_gap() {
        let original = warnings(ThreadStatus::Open, Some(0), 6, true, true, 5);
        assert_eq!(
            original,
            [ThreadWarning::Untouched(5), ThreadWarning::OpenAtSavedEnd]
        );
        assert_eq!(
            warnings(ThreadStatus::Open, Some(5), 6, true, true, 5),
            [ThreadWarning::OpenAtSavedEnd]
        );
        assert!(warnings(ThreadStatus::Resolved, Some(0), 6, true, true, 5).is_empty());
        assert!(warnings(ThreadStatus::Open, None, 6, true, false, 5).is_empty());
    }
}
