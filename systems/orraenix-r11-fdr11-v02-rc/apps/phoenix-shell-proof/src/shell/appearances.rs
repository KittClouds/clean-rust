mod grid;

use super::{drawer::ACCENT, PhoenixShell, BORDER, SURFACE, TEXT, TEXT_MUTED};
use gpui::{div, prelude::*, px, rgb, Context, IntoElement, SharedString, Window};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::{Disableable, Sizable, StyledExt};
use phoenix_app_core::appearances::{Appearance, AppearanceIndex, AppearanceKey, AppearanceKind};
use phoenix_workspace::{DocumentLeaseToken, EntryId};
use std::cell::RefCell;
use std::sync::Arc;
use velotype::EditorSourceLocation;

const MAX_COLUMNS: usize = 6;
const CHARACTER_WIDTH: f32 = 128.;
const CELL_WIDTH: f32 = 75.;
const CONTEXT_WIDTH: f32 = 295.;
const EXCERPTS_PER_PAGE: usize = 10;

#[derive(Default)]
pub(super) struct AppearancePanel {
    location: Option<(EntryId, EditorSourceLocation)>,
    cache: RefCell<AppearanceCache>,
    chapter_page: usize,
    cell: Option<(AppearanceKey, u64, usize)>,
    excerpt_page: usize,
    whole_note: Option<EntryId>,
    notice: Option<SharedString>,
}

#[derive(Default)]
struct AppearanceCache {
    index: Option<(AppearanceKey, Option<Arc<AppearanceIndex>>)>,
    editor_match: Option<(DocumentLeaseToken, u64, bool, bool)>,
}

impl AppearancePanel {
    pub(super) fn set_location(&mut self, note: Option<EntryId>, location: EditorSourceLocation) {
        if self.location.as_ref().map(|(note, _)| *note) != note {
            self.chapter_page = 0;
            self.cell = None;
            self.excerpt_page = 0;
            self.notice = None;
        }
        self.location = note.map(|note| (note, location));
    }
}

impl PhoenixShell {
    pub(super) fn render_appearances(
        &self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> impl IntoElement {
        let panel = &self.appearances;
        let root = div()
            .flex_1()
            .min_h_0()
            .min_w_0()
            .flex()
            .flex_col()
            .bg(rgb(0x121616));
        let Some(snapshot) = self.kernel_snapshot() else {
            return root.child(empty("Workspace unavailable"));
        };
        let Some(lease) = self.active_reader_lease() else {
            return root.child(empty("Open a note or Hall chapter to see character appearances."));
        };
        let Some(key) = AppearanceKey::from_snapshot(&snapshot, &lease) else {
            return root.child(empty(
                "Build the graph for this saved note to see character appearances.",
            ));
        };

        let mut cache = panel.cache.borrow_mut();
        if cache.index.as_ref().map(|(key, _)| *key) != Some(key) {
            cache.index = Some((key, AppearanceIndex::build(&snapshot, &lease).map(Arc::new)));
        }
        let Some(index) = cache.index.as_ref().and_then(|(_, index)| index.clone()) else {
            return root.child(empty("Appearance data is unavailable for this graph."));
        };
        let caret = panel.location.as_ref().and_then(|(note, location)| {
            let editor = self.editor.read(cx);
            if *note != lease.entry_id
                || location.revision != editor.document_revision()
                || editor.is_dirty()
            {
                return None;
            }
            let identity = (key.lease, location.revision, location.source_mode);
            if cache
                .editor_match
                .is_none_or(|(lease, revision, mode, _)| (lease, revision, mode) != identity)
            {
                cache.editor_match = Some((
                    identity.0,
                    identity.1,
                    identity.2,
                    editor.host_document_text(cx) == lease.content.as_ref(),
                ));
            }
            cache
                .editor_match
                .filter(|(_, _, _, matches)| *matches)
                .and_then(|_| location.caret)
                .filter(|&byte| lease.content.is_char_boundary(byte))
                .and_then(|byte| u32::try_from(byte).ok())
        });
        drop(cache);
        let whole = panel.whole_note == Some(lease.entry_id);
        let frontier = if whole { u32::MAX } else { caret.unwrap_or(0) };
        let note_name = snapshot
            .workspace
            .entry(lease.entry_id)
            .map(|note| note.name.as_str())
            .unwrap_or("Note");
        let width = super::layout::shell_width_budget(
            f32::from(window.viewport_size().width),
            self.left_open,
            self.right_open,
            self.left_sidebar_width,
            self.right_sidebar_width,
        )
        .center_width;
        let sidebar_width = CONTEXT_WIDTH.min(width * 0.43);
        let columns = (((width - sidebar_width - CHARACTER_WIDTH) / CELL_WIDTH) as usize)
            .clamp(1, MAX_COLUMNS);
        let pages = index.chapters.len().div_ceil(columns).max(1);
        let page = panel.chapter_page.min(pages - 1);
        let first = page * columns;
        let end = (first + columns).min(index.chapters.len());
        let chapter_count = index.chapters.len();
        let rows = index
            .characters
            .partition_point(|character| character.first < frontier);

        let book_navigation = snapshot
            .workspace
            .story_documents(key.book)
            .and_then(|documents| {
                let pos = documents.iter().position(|note| *note == lease.entry_id)?;
                (documents.len() > 1).then(|| {
                    let step = |label: &'static str, id: Option<&EntryId>| {
                        let id = id.copied();
                        Button::new(label)
                            .label(label)
                            .ghost()
                            .small()
                            .disabled(id.is_none())
                            .on_click(cx.listener(move |this, _, _, cx| {
                                if let Some(id) = id {
                                    this.select_entry(id, cx);
                                }
                            }))
                    };
                    div()
                        .flex()
                        .items_center()
                        .gap_1()
                        .child(step(
                            "Previous note",
                            pos.checked_sub(1).and_then(|prev| documents.get(prev)),
                        ))
                        .child(step("Next note", documents.get(pos + 1)))
                })
            });

        let header = div()
            .bg(rgb(0x1a211f))
            .flex()
            .items_center()
            .justify_between()
            .gap_2()
            .px_4()
            .py_3()
            .border_b_1()
            .border_color(rgb(BORDER))
            .child(
                div()
                    .min_w_0()
                    .flex_1()
                    .flex()
                    .flex_col()
                    .child(
                        div()
                            .text_size(px(17.))
                            .font_semibold()
                            .text_color(rgb(TEXT))
                            .child("Character appearances"),
                    )
                    .child(
                        div()
                            .text_xs()
                            .truncate()
                            .text_color(rgb(TEXT_MUTED))
                            .child(format!(
                                "{note_name}  /  {chapter_count} chapters  /  {rows} characters"
                            )),
                    ),
            )
            .children(book_navigation)
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_1()
                    .p_1()
                    .rounded_md()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(0x0f1313))
                    .children([(false, "To caret"), (true, "Whole note")].into_iter().map(
                        |(show_all, label)| {
                            Button::new(label)
                                .label(label)
                                .small()
                                .compact()
                                .ghost()
                                .when(whole == show_all, |button| {
                                    button.bg(rgb(0x203a34)).text_color(rgb(ACCENT))
                                })
                                .tooltip(if show_all {
                                    "Hide appearances after the caret"
                                } else {
                                    "Show all chapters and appearances"
                                })
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    this.appearances.whole_note =
                                        show_all.then_some(key.lease.entry_id);
                                    this.appearances.notice = None;
                                    cx.notify();
                                }))
                        },
                    )),
            );
        let selected = panel.cell.filter(|(bound, _, _)| *bound == key);
        let column_width =
            ((width - sidebar_width - CHARACTER_WIDTH - 4.) / (end - first).max(1) as f32).max(0.);
        let grid::GridElements {
            header: chapter_headers,
            list: table,
        } = grid::render_grid(
            Arc::clone(&index),
            grid::GridView {
                first,
                end,
                rows,
                frontier,
                active_chapter: caret.and_then(|byte| index.chapter_at(byte)),
                selected,
                column_width,
            },
            cx,
        );
        let paging = div()
            .flex()
            .items_center()
            .justify_between()
            .px_2()
            .py_1()
            .border_t_1()
            .border_color(rgb(BORDER))
            .child(grid::legend())
            .when(pages > 1, |paging| {
                paging.child(
                    div()
                        .flex()
                        .items_center()
                        .gap_1()
                        .child(
                            Button::new("appearance-prev-chapters")
                                .label("‹")
                                .small()
                                .ghost()
                                .disabled(page == 0)
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    this.appearances.chapter_page = page.saturating_sub(1);
                                    cx.notify();
                                })),
                        )
                        .child(div().text_xs().text_color(rgb(TEXT_MUTED)).child(format!(
                            "{}–{} of {chapter_count}",
                            first + 1,
                            end
                        )))
                        .child(
                            Button::new("appearance-next-chapters")
                                .label("›")
                                .small()
                                .ghost()
                                .disabled(page + 1 >= pages)
                                .on_click(cx.listener(move |this, _, _, cx| {
                                    this.appearances.chapter_page = page + 1;
                                    cx.notify();
                                })),
                        ),
                )
            });
        let detail = selected.and_then(|(_, entity, chapter)| {
            let name = index.character(entity)?;
            let chapter = index.chapters.get(chapter)?;
            let (mentions, dialogue) = name.in_chapter(chapter);
            let (m, d) = (count(mentions, frontier), count(dialogue, frontier));
            (m + d > 0).then(|| {
                let pages = (m + d).div_ceil(EXCERPTS_PER_PAGE);
                let page = panel.excerpt_page.min(pages - 1);
                let (mentions, dialogue) =
                    skip_appearances(&mentions[..m], &dialogue[..d], page * EXCERPTS_PER_PAGE);
                let entries = merge_appearances(mentions, dialogue).take(EXCERPTS_PER_PAGE);
                div()
                    .flex()
                    .flex_col()
                    .gap_2()
                    .child(
                        div()
                            .flex()
                            .justify_between()
                            .items_center()
                            .gap_1()
                            .child(
                                div()
                                    .min_w_0()
                                    .flex_1()
                                    .flex()
                                    .flex_col()
                                    .child(
                                        div()
                                            .font_semibold()
                                            .text_sm()
                                            .text_color(rgb(TEXT))
                                            .child(SharedString::new(Arc::clone(&name.label))),
                                    )
                                    .child(
                                        div()
                                            .text_xs()
                                            .text_color(rgb(TEXT_MUTED))
                                            .truncate()
                                            .child(SharedString::new(Arc::clone(&chapter.title))),
                                    ),
                            )
                            .child(
                                Button::new("appearance-close-excerpts")
                                    .label("×")
                                    .small()
                                    .ghost()
                                    .tooltip("Back to current paragraph")
                                    .on_click(cx.listener(|this, _, _, cx| {
                                        this.appearances.cell = None;
                                        cx.notify();
                                    })),
                            ),
                    )
                    .children(entries.map(|row| {
                        let start = row.start as usize;
                        let context_start = lease.content[..start]
                            .char_indices()
                            .rev()
                            .nth(12)
                            .map_or(0, |(offset, _)| offset)
                            .max(chapter.start as usize);
                        let limit = (frontier as usize).min(lease.content.len());
                        let prefix = &lease.content[context_start..start];
                        let line_start = prefix
                            .rfind('\n')
                            .map_or(context_start, |index| context_start + index + 1);
                        let line = lease.content[line_start..limit]
                            .lines()
                            .next()
                            .unwrap_or("");
                        let context = excerpt(line);
                        let card_width = (sidebar_width - 26.).max(1.);
                        let preview_width = (card_width - 44.).max(1.);
                        self.appearance_source_button(key, row, context.clone().into(), cx)
                            .h(px(55.))
                            .w(px(card_width))
                            .min_w_0()
                            .px_2()
                            .justify_start()
                            .overflow_hidden()
                            .border_1()
                            .border_color(rgb(0x2c3734))
                            .bg(rgb(0x202826))
                            .child(
                                div()
                                    .w(px(preview_width))
                                    .flex_shrink_0()
                                    .flex()
                                    .flex_col()
                                    .child(
                                        div()
                                            .text_xs()
                                            .text_color(rgb(grid::kind_color(row.kind)))
                                            .child(row.kind.label()),
                                    )
                                    .child(
                                        div()
                                            .w(px(preview_width))
                                            .text_xs()
                                            .text_color(rgb(TEXT))
                                            .line_clamp(2)
                                            .child(context),
                                    ),
                            )
                            .child(
                                div()
                                    .flex_shrink_0()
                                    .text_xs()
                                    .text_color(rgb(ACCENT))
                                    .child("↗"),
                            )
                    }))
                    .when(pages > 1, |panel| {
                        panel.child(
                            div()
                                .flex()
                                .gap_1()
                                .items_center()
                                .child(
                                    Button::new("appearance-prev-excerpts")
                                        .label("‹")
                                        .small()
                                        .ghost()
                                        .disabled(page == 0)
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            this.appearances.excerpt_page = page.saturating_sub(1);
                                            cx.notify();
                                        })),
                                )
                                .child(
                                    div()
                                        .text_xs()
                                        .text_color(rgb(TEXT_MUTED))
                                        .child(format!("{} / {pages}", page + 1)),
                                )
                                .child(
                                    Button::new("appearance-next-excerpts")
                                        .label("›")
                                        .small()
                                        .ghost()
                                        .disabled(page + 1 >= pages)
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            this.appearances.excerpt_page = page + 1;
                                            cx.notify();
                                        })),
                                ),
                        )
                    })
            })
        });
        let sidebar = div()
            .id("appearance-context")
            .w(px(sidebar_width))
            .flex_shrink_0()
            .h_full()
            .overflow_y_scroll()
            .p_3()
            .border_l_1()
            .border_color(rgb(BORDER))
            .bg(rgb(SURFACE))
            .child(match detail {
                Some(detail) => detail,
                None => self.appearance_paragraph(&index, caret, frontier, cx),
            });
        root.child(header)
            .child(
                div()
                    .flex()
                    .flex_1()
                    .min_h_0()
                    .min_w_0()
                    .child(
                        div()
                            .min_w_0()
                            .min_h_0()
                            .flex_1()
                            .flex()
                            .flex_col()
                            .child(chapter_headers)
                            .when(rows == 0, |grid| {
                                grid.child(empty(if index.characters.is_empty() {
                        "No character mentions or attributed dialogue in this publication."
                    } else if caret.is_none() {
                        "Caret unavailable for the saved revision. Choose Whole note to browse."
                    } else {
                        "Move the caret through the note, or choose Whole note."
                    }))
                            })
                            .when(rows > 0, |grid| grid.child(table))
                            .child(paging),
                    )
                    .child(sidebar),
            )
            .children(panel.notice.clone().map(|notice| {
                div()
                    .px_3()
                    .py_1()
                    .text_xs()
                    .text_color(rgb(0xe7a482))
                    .child(notice)
            }))
    }

    fn appearance_paragraph(
        &self,
        index: &AppearanceIndex,
        caret: Option<u32>,
        frontier: u32,
        cx: &mut Context<Self>,
    ) -> gpui::Div {
        let pane = div().flex().flex_col().gap_2().child(
            div()
                .text_sm()
                .font_semibold()
                .text_color(rgb(TEXT))
                .child("In this paragraph"),
        );
        let Some((start, end, rows)) = caret.and_then(|byte| index.paragraph_at(byte)) else {
            return pane.child(empty(if caret.is_none() {
                "Place the caret in the saved note. Save and rebuild after editing."
            } else {
                "Place the caret inside a paragraph."
            }));
        };
        let mut present = hashbrown::HashMap::<_, (Option<Appearance>, Option<Appearance>)>::new();
        for row in rows.iter().copied().take_while(|row| row.start < frontier) {
            let pair = present.entry(row.entity).or_default();
            match row.kind {
                AppearanceKind::Mention => {
                    pair.0.get_or_insert(row);
                }
                AppearanceKind::Dialogue(_) => {
                    pair.1.get_or_insert(row);
                }
            }
        }
        if present.is_empty() {
            return pane.child(empty("No appearances in this part of the paragraph."));
        }
        let mut present: Vec<_> = present.into_iter().collect();
        present.sort_unstable_by_key(|(id, (mention, dialogue))| {
            (
                mention
                    .iter()
                    .chain(dialogue.iter())
                    .map(|row| row.start)
                    .min(),
                *id,
            )
        });
        pane.children(present.into_iter().filter_map(|(id, (mention, dialogue))| {
            let character = index.character(id)?;
            let (last_mention, last_dialogue) = character.previous(start);
            let next = character.next(end).filter(|row| row.start < frontier);
            let jump = |prefix: &str, row: Appearance, cx: &mut Context<Self>| {
                let label = index.chapter_at(row.start).map_or_else(
                    || prefix.to_string(),
                    |i| format!("{prefix} · Ch. {}", i + 1),
                );
                self.appearance_link(index.key, row, label, cx)
            };
            Some(
                div()
                    .flex()
                    .flex_col()
                    .gap_1()
                    .pt_1()
                    .border_t_1()
                    .border_color(rgb(BORDER))
                    .child(
                        div()
                            .truncate()
                            .text_xs()
                            .font_semibold()
                            .text_color(rgb(ACCENT))
                            .child(SharedString::new(Arc::clone(&character.label))),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap_1()
                            .children(
                                mention.map(|row| {
                                    self.appearance_link(index.key, row, "Mentioned", cx)
                                }),
                            )
                            .children(dialogue.map(|row| {
                                self.appearance_link(index.key, row, row.kind.label(), cx)
                            })),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap_1()
                            .children(last_mention.map(|row| jump("Last mentioned", row, cx)))
                            .children(last_dialogue.map(|row| jump("Last dialogue", row, cx)))
                            .children(next.map(|row| jump("Next appearance", row, cx))),
                    ),
            )
        }))
    }

    fn appearance_link(
        &self,
        key: AppearanceKey,
        row: Appearance,
        label: impl Into<SharedString>,
        cx: &mut Context<Self>,
    ) -> Button {
        let label = label.into();
        self.appearance_source_button(key, row, label.clone(), cx)
            .label(label)
    }

    fn appearance_source_button(
        &self,
        key: AppearanceKey,
        row: Appearance,
        label: SharedString,
        cx: &mut Context<Self>,
    ) -> Button {
        Button::new((row.kind.label(), row.start as usize))
            .tooltip(label)
            .small()
            .ghost()
            .on_click(cx.listener(move |this, _, window, cx| {
                let current = this
                    .kernel_snapshot()
                    .zip(this.editor_lease.as_deref())
                    .and_then(|(snapshot, lease)| AppearanceKey::from_snapshot(&snapshot, &lease));
                if current != Some(key) {
                    this.appearances.notice =
                        Some("Appearance data changed. Select a fresh entry.".into());
                } else {
                    match this.focus_saved_evidence(
                        key.lease.entry_id.0,
                        key.lease.revision.0,
                        key.lease.content_hash.0,
                        row.start..row.end,
                        cx,
                    ) {
                        Ok(()) => {
                            this.appearances.notice = None;
                            this.reveal_story_editor(window, cx);
                        }
                        Err(reason) => this.appearances.notice = Some(reason.into()),
                    }
                }
                cx.notify();
            }))
    }
}

fn count(rows: &[Appearance], frontier: u32) -> usize {
    rows.partition_point(|row| row.start < frontier)
}

/// Locate the page in the two sorted lanes without walking earlier occurrences.
fn skip_appearances<'a>(
    mentions: &'a [Appearance],
    dialogue: &'a [Appearance],
    skip: usize,
) -> (&'a [Appearance], &'a [Appearance]) {
    let mut lo = skip.saturating_sub(dialogue.len());
    let mut hi = skip.min(mentions.len());
    while lo < hi {
        let m = lo + (hi - lo) / 2;
        let d = skip - m;
        if mentions[m].start <= dialogue[d - 1].start {
            lo = m + 1;
        } else {
            hi = m;
        }
    }
    (&mentions[lo..], &dialogue[skip - lo..])
}

fn merge_appearances<'a>(
    mut mentions: &'a [Appearance],
    mut dialogue: &'a [Appearance],
) -> impl Iterator<Item = Appearance> + 'a {
    std::iter::from_fn(move || {
        let lane = match (mentions.first(), dialogue.first()) {
            (Some(a), Some(b)) if a.start <= b.start => &mut mentions,
            (_, Some(_)) => &mut dialogue,
            (Some(_), None) => &mut mentions,
            (None, None) => return None,
        };
        let (first, rest) = lane.split_first()?;
        *lane = rest;
        Some(*first)
    })
}

fn excerpt(quote: &str) -> String {
    const LIMIT: usize = 62;
    let mut chars = quote
        .split_whitespace()
        .flat_map(|word| word.chars().chain(std::iter::once(' ')));
    let mut snippet: String = chars.by_ref().take(LIMIT).collect();
    snippet.truncate(snippet.trim_end().len());
    if chars.any(|ch| !ch.is_whitespace()) {
        snippet.push('…');
    }
    snippet
}

fn empty(message: &'static str) -> gpui::Div {
    div()
        .px_2()
        .py_2()
        .text_xs()
        .text_color(rgb(TEXT_MUTED))
        .child(message)
}
