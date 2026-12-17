use std::ops::Range;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use gpui::{
    div, prelude::*, px, rgb, Context, Entity, FontWeight, HighlightStyle, SharedString,
    StyledText, Task, Timer, Window,
};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::input::{Input, InputEvent, InputState};
use gpui_component::scroll::ScrollableElement;
use gpui_component::{Disableable, Sizable};
use phoenix_app_core::workspace_search::{
    SearchKind, SearchScope, WorkspaceSearchHit, WorkspaceSearchIndex,
};
use phoenix_workspace::{open_document, DocumentLeaseToken};

use super::{view::SHELL_HEADER_HEIGHT, PhoenixShell, BORDER, DANGER, TEXT, TEXT_MUTED};

const ACCENT: u32 = 0x57e2bb;
const PANEL: u32 = 0x121917;
const CARD: u32 = 0x161f1c;
const CARD_HOVER: u32 = 0x1c2d27;
const DEBOUNCE: Duration = Duration::from_millis(140);

type IndexSlot = Arc<Mutex<Option<(IndexKey, WorkspaceSearchIndex)>>>;

#[derive(Clone, Copy, Eq, PartialEq)]
struct IndexKey {
    kernel_revision: u64,
    scope: SearchScope,
}

#[derive(Default)]
enum SearchResults {
    #[default]
    Empty,
    Pending,
    Found(Vec<WorkspaceSearchHit>),
    Failed(String),
}

pub(super) struct SearchPanel {
    pub(super) open: bool,
    input: Entity<InputState>,
    this_note: bool,
    results: SearchResults,
    notice: Option<SharedString>,
    cache: IndexSlot,
    task: Option<Task<()>>,
}

impl SearchPanel {
    pub(super) fn new(window: &mut Window, cx: &mut Context<PhoenixShell>) -> Self {
        let input =
            cx.new(|cx| InputState::new(window, cx).placeholder("Title, chapter, or phrase"));
        cx.subscribe(&input, |shell, _, event: &InputEvent, cx| {
            if matches!(event, InputEvent::Change) {
                shell.refresh_workspace_search(cx);
            }
        })
        .detach();
        Self {
            open: false,
            input,
            this_note: false,
            results: SearchResults::Empty,
            notice: None,
            cache: Arc::default(),
            task: None,
        }
    }
}

impl PhoenixShell {
    pub(super) fn open_workspace_search(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        self.left_open = true;
        self.hall.open = false;
        self.search.open = true;
        self.search
            .input
            .update(cx, |input, cx| input.focus(window, cx));
        self.refresh_workspace_search(cx);
    }

    pub(super) fn show_workspace_files(&mut self, cx: &mut Context<Self>) {
        if !self.commit_dirty_editor_before_selection(cx) {
            return;
        }
        self.left_open = true;
        self.hall.open = false;
        self.close_foundry_modes();
        self.search.open = false;
        self.search.task = None;
        cx.notify();
    }

    pub(super) fn refresh_workspace_search(&mut self, cx: &mut Context<Self>) {
        let panel = &mut self.search;
        if !panel.open || !self.left_open {
            return;
        }
        panel.task = None;
        panel.notice = None;
        let value = panel.input.read(cx).value();
        let query = value.trim();
        if query.is_empty() {
            panel.results = SearchResults::Empty;
            cx.notify();
            return;
        }
        let Some(snapshot) = self.kernel_snapshot() else {
            self.search.results = SearchResults::Failed("Workspace unavailable.".into());
            cx.notify();
            return;
        };
        let key = IndexKey {
            kernel_revision: snapshot.revision,
            scope: if self.search.this_note {
                self.editor_document
                    .map_or(SearchScope::Workspace, SearchScope::Note)
            } else {
                SearchScope::Workspace
            },
        };
        if key.scope == SearchScope::Workspace {
            self.search.this_note = false;
        }
        let query = query.to_owned();
        let workspace = snapshot.workspace;
        let path = self.kernel.workspace_path().to_owned();
        let index = Arc::clone(&self.search.cache);
        let background = cx.background_executor().clone();
        self.search.results = SearchResults::Pending;
        self.search.task = Some(cx.spawn(async move |shell, cx| {
            Timer::after(DEBOUNCE).await;
            let result = background
                .spawn(async move {
                    let mut cache = index
                        .lock()
                        .map_err(|_| "Search index unavailable.".to_string())?;
                    if let Some((cached, engine)) = cache.as_mut() {
                        if *cached == key {
                            return engine.search(&query).map_err(|error| error.to_string());
                        }
                    }
                    let mut engine = WorkspaceSearchIndex::build(&path, &workspace, key.scope)
                        .map_err(|error| error.to_string())?;
                    let result = engine.search(&query).map_err(|error| error.to_string());
                    *cache = Some((key, engine));
                    result
                })
                .await;
            let _ = shell.update(cx, |shell, cx| {
                shell.search.results = match result {
                    Ok(hits) => SearchResults::Found(hits),
                    Err(error) => SearchResults::Failed(error),
                };
                cx.notify();
            });
        }));
        cx.notify();
    }

    fn open_search_result(
        &mut self,
        token: DocumentLeaseToken,
        source: Option<Range<u32>>,
        window: &Window,
        cx: &mut Context<Self>,
    ) {
        if self.editor.read(cx).is_dirty() {
            self.search.notice = Some("Save the current note before opening a result.".into());
            cx.notify();
            return;
        }
        let current = self.kernel_snapshot().and_then(|snapshot| {
            open_document(
                self.kernel.workspace_path(),
                &snapshot.workspace,
                token.entry_id,
            )
            .ok()
        });
        if current.as_ref().map(|lease| lease.token()) != Some(token) {
            self.search.cache = Arc::default();
            self.refresh_workspace_search(cx);
            self.search.notice = Some("This result changed. Search refreshed.".into());
            cx.notify();
            return;
        }
        self.search.notice = None;
        if self.editor_document != Some(token.entry_id) {
            self.select_entry(token.entry_id, cx);
        }
        if self.editor_document != Some(token.entry_id) {
            self.search.notice = Some("Could not open the saved note.".into());
            cx.notify();
            return;
        }
        if self.reader.open {
            self.close_reader(cx);
        }
        self.reveal_story_editor(window, cx);
        if let Some(range) = source {
            if let Err(error) = self.focus_saved_evidence(
                token.entry_id.0,
                token.revision.0,
                token.content_hash.0,
                range,
                cx,
            ) {
                self.search.notice = Some(error.into());
            }
        }
        cx.notify();
    }

    pub(super) fn render_workspace_search(&self, cx: &mut Context<Self>) -> impl IntoElement {
        let results = &self.search.results;
        let caption: SharedString = match results {
            SearchResults::Empty => "Search indexes saved notes.".into(),
            SearchResults::Pending => "Searching…".into(),
            SearchResults::Found(hits) if hits.is_empty() => "No matching saved text.".into(),
            SearchResults::Found(hits) if hits.len() == 1 => "1 result".into(),
            SearchResults::Found(hits) => format!("{} results", hits.len()).into(),
            SearchResults::Failed(error) => error.clone().into(),
        };
        let mut list = div()
            .flex_1()
            .min_h_0()
            .overflow_y_scrollbar()
            .px_3()
            .pb_3();
        if let SearchResults::Found(hits) = results {
            for (index, hit) in hits.iter().enumerate() {
                list = list.child(self.render_search_result(index, hit, cx));
            }
        }
        div()
            .w_full()
            .min_w_0()
            .flex_1()
            .min_h_0()
            .flex()
            .flex_col()
            .overflow_hidden()
            .border_r_1()
            .border_color(rgb(BORDER))
            .bg(rgb(PANEL))
            .child(
                div()
                    .h(px(SHELL_HEADER_HEIGHT))
                    .flex_shrink_0()
                    .flex()
                    .items_center()
                    .justify_between()
                    .border_b_1()
                    .border_color(rgb(BORDER))
                    .px_3()
                    .child(
                        div()
                            .text_sm()
                            .font_weight(FontWeight::SEMIBOLD)
                            .text_color(rgb(TEXT))
                            .child("Search"),
                    )
                    .child(
                        Button::new("search-return-files")
                            .label("Files")
                            .small()
                            .ghost()
                            .on_click(
                                cx.listener(|shell, _, _, cx| shell.show_workspace_files(cx)),
                            ),
                    ),
            )
            .child(
                div()
                    .px_3()
                    .pt_3()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child(Input::new(&self.search.input).small())
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_1()
                            .child(
                                Button::new("search-scope-workspace")
                                    .label("Workspace")
                                    .small()
                                    .ghost()
                                    .when(!self.search.this_note, |button| button.primary())
                                    .on_click(cx.listener(|shell, _, _, cx| {
                                        shell.search.this_note = false;
                                        shell.refresh_workspace_search(cx);
                                    })),
                            )
                            .child(
                                Button::new("search-scope-note")
                                    .label("This note")
                                    .small()
                                    .ghost()
                                    .disabled(self.editor_document.is_none())
                                    .when(self.search.this_note, |button| button.primary())
                                    .on_click(cx.listener(|shell, _, _, cx| {
                                        shell.search.this_note = true;
                                        shell.refresh_workspace_search(cx);
                                    })),
                            ),
                    ),
            )
            .child(
                div()
                    .px_3()
                    .py_2()
                    .text_xs()
                    .text_color(rgb(if matches!(results, SearchResults::Failed(_)) {
                        DANGER
                    } else {
                        TEXT_MUTED
                    }))
                    .child(caption),
            )
            .when_some(self.search.notice.clone(), |panel, notice| {
                panel.child(
                    div()
                        .mx_3()
                        .mb_2()
                        .rounded_md()
                        .bg(rgb(CARD))
                        .p_2()
                        .text_xs()
                        .text_color(rgb(ACCENT))
                        .child(notice),
                )
            })
            .child(list)
    }

    fn render_search_result(
        &self,
        index: usize,
        hit: &WorkspaceSearchHit,
        cx: &mut Context<Self>,
    ) -> impl IntoElement {
        let token = hit.lease;
        let source = hit.source.clone();
        let kind = match hit.kind {
            SearchKind::Note => "Note",
            SearchKind::Heading => "Heading",
            SearchKind::Passage => "Passage",
        };
        let location: SharedString = match (&hit.heading, hit.kind) {
            (Some(heading), SearchKind::Passage) => {
                format!("{} · {}", hit.note, heading.trim_start_matches('#').trim()).into()
            }
            (_, SearchKind::Heading | SearchKind::Passage) => hit.note.to_string().into(),
            (_, SearchKind::Note) => hit
                .path
                .rsplit_once(" / ")
                .map_or("", |(folder, _)| folder)
                .to_owned()
                .into(),
        };
        let snippet = StyledText::new(hit.snippet.clone()).with_highlights(
            hit.snippet_match.clone().map(|range| {
                (
                    range,
                    HighlightStyle {
                        color: Some(rgb(ACCENT).into()),
                        font_weight: Some(FontWeight::SEMIBOLD),
                        ..Default::default()
                    },
                )
            }),
        );
        div()
            .id(("workspace-search-result", index))
            .w_full()
            .min_w_0()
            .mb_2()
            .p_2()
            .rounded_md()
            .border_1()
            .border_color(rgb(BORDER))
            .bg(rgb(CARD))
            .hover(|card| card.bg(rgb(CARD_HOVER)))
            .cursor_pointer()
            .on_click(cx.listener(move |shell, _, window, cx| {
                shell.open_search_result(token, source.clone(), window, cx);
            }))
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_2()
                    .text_xs()
                    .child(div().flex_shrink_0().text_color(rgb(ACCENT)).child(kind))
                    .child(
                        div()
                            .min_w_0()
                            .truncate()
                            .text_color(rgb(0xa8b6b0))
                            .child(location),
                    ),
            )
            .child(
                div()
                    .mt_1()
                    .text_sm()
                    .line_height(px(19.))
                    .text_color(rgb(TEXT))
                    .child(snippet),
            )
    }

    pub(super) fn workspace_search_button(
        &self,
        collapsed: bool,
        cx: &mut Context<Self>,
    ) -> Button {
        Button::new(if collapsed {
            "rail-search"
        } else {
            "workspace-start-search"
        })
        .label(if collapsed { "S" } else { "Search" })
        .tooltip("Search saved notes")
        .small()
        .ghost()
        .on_click(cx.listener(|shell, _, window, cx| shell.open_workspace_search(window, cx)))
    }
}
