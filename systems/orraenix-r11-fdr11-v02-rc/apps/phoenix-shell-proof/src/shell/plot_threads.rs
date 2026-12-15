mod view;

use super::{drawer::DrawerTab, PhoenixShell};
use gpui::{prelude::*, Context, Entity, Window};
use gpui_component::input::InputState;
use phoenix_app_core::{
    appearances::AppearanceKey,
    plot_threads::{anchor_evidence, PlotActivity},
    KernelSnapshot,
};
use phoenix_workspace::{
    AnchorKind, DocumentLeaseToken, PlotThread, PlotThreadAction, PlotThreads, StoryBookId,
    ThreadAnchor,
};
use std::{cell::RefCell, ops::Range, path::Path, sync::Arc};

#[derive(Clone, Copy, Eq, PartialEq)]
struct CacheKey {
    token: DocumentLeaseToken,
    workspace: u64,
    registry: u64,
    graph: Option<[u8; 32]>,
    ledger: u64,
    suggestions: bool,
}

enum Draft {
    Source {
        token: DocumentLeaseToken,
        range: Range<usize>,
        add: bool,
        kind: AnchorKind,
    },
    Details {
        id: u64,
        entities: Vec<u64>,
    },
}

pub(super) struct PlotThreadPanel {
    ledger: Result<PlotThreads, String>,
    cache: RefCell<Option<(CacheKey, Arc<PlotActivity>)>>,
    selected: Option<u64>,
    draft: Option<Draft>,
    notice: Option<String>,
    suggestions: bool,
    page: usize,
    title: Entity<InputState>,
    notes: Entity<InputState>,
    entity_query: Entity<InputState>,
    gap: Entity<InputState>,
}

impl PlotThreadPanel {
    pub(super) fn new(
        workspace: &Path,
        window: &mut Window,
        cx: &mut Context<PhoenixShell>,
    ) -> Self {
        let panel = Self {
            ledger: PlotThreads::load(workspace).map_err(|err| err.to_string()),
            cache: RefCell::new(None),
            selected: None,
            draft: None,
            notice: None,
            suggestions: false,
            page: 0,
            title: cx.new(|cx| InputState::new(window, cx).placeholder("Thread title")),
            notes: cx.new(|cx| {
                InputState::new(window, cx)
                    .placeholder("Author notes")
                    .multi_line(true)
                    .rows(2)
            }),
            entity_query: cx.new(|cx| InputState::new(window, cx).placeholder("Find an entity")),
            gap: cx.new(|cx| InputState::new(window, cx).placeholder("5")),
        };
        cx.observe(&panel.entity_query, |_, _, cx| cx.notify())
            .detach();
        panel
    }

    fn activity(&self, snapshot: &KernelSnapshot, suggestions: bool) -> Option<Arc<PlotActivity>> {
        let lease = snapshot.active_document_lease.as_deref()?;
        let ledger = self.ledger.as_ref().ok()?;
        let key = CacheKey {
            token: lease.token(),
            workspace: snapshot.workspace.revision(),
            registry: snapshot.entity_registry.revision(),
            graph: AppearanceKey::from_snapshot(snapshot, lease).map(|key| key.generation),
            ledger: ledger.revision,
            suggestions,
        };
        let mut cache = self.cache.borrow_mut();
        if let Some((cached_key, activity)) = cache.as_ref() {
            if *cached_key == key {
                return Some(activity.clone());
            }
        }
        let activity = Arc::new(PlotActivity::build(snapshot, ledger, suggestions)?);
        *cache = Some((key, activity.clone()));
        Some(activity)
    }
}

impl PhoenixShell {
    pub(super) fn begin_plot_anchor(
        &mut self,
        range: Range<usize>,
        revision: u64,
        add: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.plot_threads.draft = None;
        self.plot_threads.notice = None;
        if !self.drawer_layout.is_open() {
            self.toggle_drawer(cx);
        }
        self.select_drawer_tab(DrawerTab::PlotThreads, window, cx);
        self.reveal_story_editor(window, cx);
        let editor = self.editor.read(cx);
        let selection_valid =
            editor.document_revision() == revision && !range.is_empty() && range.len() <= 4096;
        let Some(token) = self
            .editor_lease
            .as_ref()
            .map(|lease| lease.token())
            .filter(|token| Some(token.entry_id) == self.editor_document)
            .filter(|_| {
                selection_valid
                    && !editor.is_dirty()
                    && self.editor_lease.as_ref().is_some_and(|lease| {
                        editor.host_document_text(cx) == lease.content.as_ref()
                    })
            })
        else {
            self.plot_threads.notice =
                Some("Save the note and select up to 4,096 bytes of source text.".into());
            cx.notify();
            return;
        };
        self.plot_threads.draft = Some(Draft::Source {
            token,
            range,
            add,
            kind: if add {
                AnchorKind::Development
            } else {
                AnchorKind::Setup
            },
        });
        self.plot_threads
            .title
            .update(cx, |input, cx| input.set_value("", window, cx));
        cx.notify();
    }

    fn edit_plot_thread(
        &mut self,
        thread: PlotThread,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        self.plot_threads.draft = Some(Draft::Details {
            id: thread.id,
            entities: thread.entities,
        });
        self.plot_threads
            .title
            .update(cx, |input, cx| input.set_value(thread.title, window, cx));
        self.plot_threads
            .notes
            .update(cx, |input, cx| input.set_value(thread.notes, window, cx));
        self.plot_threads
            .entity_query
            .update(cx, |input, cx| input.set_value("", window, cx));
        self.plot_threads.notice = None;
        cx.notify();
    }

    fn save_plot_draft(&mut self, book: StoryBookId, cx: &mut Context<Self>) {
        let Some(draft) = &self.plot_threads.draft else {
            return;
        };
        let title = self.plot_threads.title.read(cx).value().to_string();
        let action = match draft {
            Draft::Source {
                token,
                range,
                add,
                kind,
            } => {
                if self.editor.read(cx).is_dirty() {
                    self.plot_threads.notice =
                        Some("The source changed. Save it and select the excerpt again.".into());
                    cx.notify();
                    return;
                }
                match self
                    .kernel
                    .capture_plot_anchor(*token, range.clone(), *kind)
                {
                    Ok(anchor) if *add => {
                        let Some(id) = self.plot_threads.selected else {
                            return;
                        };
                        PlotThreadAction::Add { id, anchor }
                    }
                    Ok(anchor) => PlotThreadAction::Start { title, anchor },
                    Err(error) => {
                        self.plot_threads.notice = Some(error.to_string());
                        cx.notify();
                        return;
                    }
                }
            }
            Draft::Details { id, entities } => PlotThreadAction::Edit {
                id: *id,
                title,
                notes: self.plot_threads.notes.read(cx).value().to_string(),
                entities: entities.clone(),
            },
        };
        self.apply_plot_action(book, action, cx);
    }

    fn apply_plot_action(
        &mut self,
        book: StoryBookId,
        action: PlotThreadAction,
        cx: &mut Context<Self>,
    ) {
        let Ok(ledger) = &self.plot_threads.ledger else {
            return;
        };
        match self
            .kernel
            .update_plot_threads(book, ledger.revision, action)
        {
            Ok((ledger, selected)) => {
                self.plot_threads.ledger = Ok(ledger);
                if let Some(id) = selected {
                    self.plot_threads.selected = Some(id);
                }
                self.plot_threads.draft = None;
                self.plot_threads.notice = None;
            }
            Err(err) => {
                self.plot_threads.ledger =
                    PlotThreads::load(self.kernel.workspace_path()).map_err(|err| err.to_string());
                self.plot_threads.notice = Some(err.to_string());
            }
        }
        cx.notify();
    }

    fn jump_plot_anchor(
        &mut self,
        book: StoryBookId,
        anchor: &ThreadAnchor,
        window: &Window,
        cx: &mut Context<Self>,
    ) {
        let document = anchor.source.document();
        if !self
            .kernel_snapshot()
            .is_some_and(|snapshot| snapshot.workspace.story_book_for(document) == Some(book))
        {
            self.plot_threads.notice = Some("The original source is outside this book.".into());
            cx.notify();
            return;
        }
        if self.editor_document != Some(document) {
            self.select_entry(document, cx);
        }
        let bound = self
            .editor_lease
            .as_ref()
            .and_then(|lease| anchor_evidence(anchor, book, lease));
        if let Some(evidence) = bound {
            self.jump_plot_evidence(evidence, window, cx);
        } else {
            self.plot_threads.notice =
                Some("The stored excerpt could not be matched uniquely to the saved note.".into());
            cx.notify();
        }
    }

    fn jump_plot_evidence(
        &mut self,
        evidence: phoenix_app_core::continuity::Evidence,
        window: &Window,
        cx: &mut Context<Self>,
    ) {
        self.reveal_story_editor(window, cx);
        self.plot_threads.notice = self
            .focus_saved_evidence(
                evidence.lease.entry_id.0,
                evidence.lease.revision.0,
                evidence.lease.content_hash.0,
                evidence.start..evidence.end,
                cx,
            )
            .err()
            .map(str::to_owned);
        cx.notify();
    }
}
