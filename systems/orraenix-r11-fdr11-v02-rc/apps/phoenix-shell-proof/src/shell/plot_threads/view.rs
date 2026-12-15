use super::*;
use crate::shell::{
    drawer::{ACCENT, ACCENT_DIM},
    BORDER, TEXT, TEXT_MUTED,
};
use gpui::{div, px, rgb, Div, ElementId, SharedString};
use gpui_component::{
    button::{Button, ButtonVariants},
    input::Input,
    Disableable, Sizable, StyledExt,
};
use phoenix_app_core::plot_threads::{PlotActivity, ThreadActivity, ThreadWarning};
use phoenix_workspace::ThreadStatus;

const PANEL: u32 = 0x181e1c;
const AMBER: u32 = 0xf0b45d;
const VIOLET: u32 = 0xb9a7ff;
const PAGE: usize = 12;

impl PhoenixShell {
    pub(in crate::shell) fn render_plot_threads(&self, cx: &mut Context<Self>) -> Div {
        let root = div()
            .flex()
            .flex_1()
            .min_h_0()
            .min_w_0()
            .flex_col()
            .bg(rgb(0x111514));
        let Some(snapshot) = self.kernel_snapshot() else {
            return root;
        };
        let state = &self.plot_threads;
        let ledger = match &state.ledger {
            Ok(ledger) => ledger,
            Err(error) => return root.child(muted(error.clone())),
        };
        let Some(activity) = state.activity(&snapshot, state.suggestions) else {
            return root.child(
                div()
                    .p_4()
                    .child(muted("Open a saved note to view its plot threads.")),
            );
        };
        let book = activity.book;
        let note = snapshot
            .workspace
            .entry(activity.document)
            .map(|row| row.name.as_str())
            .unwrap_or("Saved note");
        let rows: Vec<_> = ledger.for_book(book).collect();
        let page = state.page.min(rows.len().saturating_sub(1) / PAGE);
        let mut header = div()
            .p_3()
            .border_b_1()
            .border_color(rgb(BORDER))
            .flex()
            .flex_col()
            .gap_2()
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_3()
                    .child(
                        div()
                            .flex_1()
                            .min_w_0()
                            .child(
                                div()
                                    .text_lg()
                                    .font_semibold()
                                    .text_color(rgb(TEXT))
                                    .child("Plot threads"),
                            )
                            .child(muted(format!("Activity in {note}"))),
                    )
                    .child(
                        action(
                            "plot-suggestions",
                            if state.suggestions {
                                "Hide suggestions"
                            } else {
                                "Show suggestions"
                            },
                        )
                        .disabled(
                            !activity.suggestions_available || self.editor.read(cx).is_dirty(),
                        )
                        .on_click(cx.listener(|shell, _, _, cx| {
                            shell.plot_threads.suggestions = !shell.plot_threads.suggestions;
                            cx.notify();
                        })),
                    ),
            );
        if !rows.is_empty() {
            let gap = ledger.gap(book);
            header = header.child(
                div()
                    .flex()
                    .flex_wrap()
                    .items_center()
                    .gap_2()
                    .child(muted(format!("Warn after {gap} untouched chapters")))
                    .child(div().w(px(58.)).child(Input::new(&state.gap).small()))
                    .child(action("plot-save-gap", "Set gap").on_click(cx.listener(
                        move |shell, _, _, cx| {
                            if let Ok(gap) = shell.plot_threads.gap.read(cx).value().trim().parse()
                            {
                                shell.apply_plot_action(book, PlotThreadAction::Gap(gap), cx);
                            } else {
                                shell.plot_threads.notice =
                                    Some("Enter a chapter count from 1 to 99.".into());
                                cx.notify();
                            }
                        },
                    ))),
            );
        }
        let dirty = self.editor.read(cx).is_dirty();
        let mut body = div()
            .id("plot-thread-body")
            .flex_1()
            .min_h_0()
            .overflow_y_scroll()
            .p_3()
            .flex()
            .flex_col()
            .gap_2();
        if let Some(notice) = &state.notice {
            body = body.child(div().text_sm().text_color(rgb(AMBER)).child(notice.clone()));
        }
        if dirty {
            body = body.child(muted(
                "Activity reflects the saved note. Save to check the current draft.",
            ));
        }
        if let Some(draft) = &state.draft {
            body = body.child(self.render_plot_draft(&snapshot, &rows, book, draft, cx));
        } else if rows.is_empty() {
            body = body.child(card().child(muted(
                "Select prose in the editor and choose Start thread here.",
            )));
        }
        for (thread, row) in rows
            .iter()
            .zip(&activity.threads)
            .skip(page * PAGE)
            .take(PAGE)
        {
            body = body.child(self.render_thread(thread, row, &activity, &snapshot, cx));
        }
        if rows.len() > PAGE {
            body = body.child(
                div()
                    .flex()
                    .items_center()
                    .gap_2()
                    .child(
                        action("plot-prev", "Previous")
                            .disabled(page == 0)
                            .on_click(cx.listener(move |shell, _, _, cx| {
                                shell.plot_threads.page = page.saturating_sub(1);
                                cx.notify();
                            })),
                    )
                    .child(
                        action("plot-next", "Next")
                            .disabled((page + 1) * PAGE >= rows.len())
                            .on_click(cx.listener(move |shell, _, _, cx| {
                                shell.plot_threads.page = page + 1;
                                cx.notify();
                            })),
                    ),
            );
        }
        root.child(header).child(body)
    }

    fn render_plot_draft(
        &self,
        snapshot: &KernelSnapshot,
        rows: &[&PlotThread],
        book: StoryBookId,
        draft: &Draft,
        cx: &mut Context<Self>,
    ) -> Div {
        let state = &self.plot_threads;
        let mut panel = card();
        let mut ready = true;
        match draft {
            Draft::Source {
                token,
                range,
                add,
                kind,
            } => {
                let quote = snapshot
                    .active_document_lease
                    .as_ref()
                    .filter(|lease| lease.token() == *token)
                    .and_then(|lease| lease.content.get(range.clone()));
                ready = quote.is_some();
                panel = panel.child(label(if *add {
                    "Add evidence to thread"
                } else {
                    "Start a plot thread"
                }));
                if *add {
                    ready &= rows.iter().any(|thread| Some(thread.id) == state.selected);
                    panel = panel
                        .child(div().flex().flex_wrap().gap_1().children(
                            rows.iter().enumerate().map(|(position, thread)| {
                                let id = thread.id;
                                let button = action(("plot-target", id), thread.title.clone());
                                button
                                    .when(state.selected == Some(id), |button| button.primary())
                                    .on_click(cx.listener(move |shell, _, _, cx| {
                                        shell.plot_threads.selected = Some(id);
                                        shell.plot_threads.page = position / PAGE;
                                        cx.notify();
                                    }))
                            }),
                        ))
                        .child(
                            div().flex().gap_2().children(
                                [AnchorKind::Development, AnchorKind::Payoff]
                                    .into_iter()
                                    .map(|value| {
                                        action(("plot-role", value as usize), anchor_name(value))
                                            .when(*kind == value, |button| button.primary())
                                            .on_click(cx.listener(move |shell, _, _, cx| {
                                                if let Some(Draft::Source { kind, .. }) =
                                                    &mut shell.plot_threads.draft
                                                {
                                                    *kind = value;
                                                }
                                                cx.notify();
                                            }))
                                    }),
                            ),
                        );
                    if rows.is_empty() {
                        panel = panel.child(muted("Start a thread in this book first."));
                    }
                } else {
                    panel = panel.child(Input::new(&state.title).small());
                }
                panel = panel.child(muted(
                    quote
                        .unwrap_or("The selection changed. Choose it again.")
                        .to_owned(),
                ));
            }
            Draft::Details { entities, .. } => {
                panel = panel
                    .child(label("Edit thread"))
                    .child(Input::new(&state.title).small())
                    .child(Input::new(&state.notes))
                    .child(label("Linked entities"))
                    .child(muted(
                        "Link two or more entities to review possible activity.",
                    ))
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .gap_1()
                            .children(entities.iter().map(|&id| {
                                let entity = snapshot
                                    .entity_registry
                                    .entities()
                                    .iter()
                                    .find(|row| row.id == id);
                                action(
                                    ("plot-remove-entity", id),
                                    format!(
                                        "{} ×",
                                        entity
                                            .map(|row| row.label.as_str())
                                            .unwrap_or("Archived entity")
                                    ),
                                )
                                .on_click(cx.listener(
                                    move |shell, _, _, cx| {
                                        if let Some(Draft::Details { entities, .. }) =
                                            &mut shell.plot_threads.draft
                                        {
                                            entities.retain(|&value| value != id);
                                        }
                                        cx.notify();
                                    },
                                ))
                            })),
                    )
                    .child(Input::new(&state.entity_query).small());
                let query = state.entity_query.read(cx).value().trim().to_lowercase();
                if !query.is_empty() {
                    panel = panel.child(
                        div().flex().flex_wrap().gap_1().children(
                            snapshot
                                .entity_registry
                                .entities()
                                .iter()
                                .filter(|entity| {
                                    !entities.contains(&entity.id)
                                        && entity.label.to_lowercase().contains(&query)
                                })
                                .take(12)
                                .map(|entity| {
                                    let id = entity.id;
                                    action(("plot-add-entity", id), entity.label.clone()).on_click(
                                        cx.listener(move |shell, _, _, cx| {
                                            if let Some(Draft::Details { entities, .. }) =
                                                &mut shell.plot_threads.draft
                                            {
                                                if !entities.contains(&id) && entities.len() < 128 {
                                                    entities.push(id);
                                                }
                                            }
                                            cx.notify();
                                        }),
                                    )
                                }),
                        ),
                    );
                }
            }
        }
        panel.child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .child(
                    Button::new("plot-save-draft")
                        .label("Save")
                        .small()
                        .primary()
                        .disabled(!ready)
                        .on_click(
                            cx.listener(move |shell, _, _, cx| shell.save_plot_draft(book, cx)),
                        ),
                )
                .child(action("plot-cancel-draft", "Cancel").on_click(cx.listener(
                    |shell, _, _, cx| {
                        shell.plot_threads.draft = None;
                        cx.notify();
                    },
                ))),
        )
    }

    fn render_thread(
        &self,
        thread: &PlotThread,
        row: &ThreadActivity,
        activity: &PlotActivity,
        snapshot: &KernelSnapshot,
        cx: &mut Context<Self>,
    ) -> Div {
        let id = thread.id;
        let selected = self.plot_threads.selected == Some(id);
        let book = activity.book;
        let mut panel = card()
            .child(
                div()
                    .flex()
                    .items_center()
                    .gap_2()
                    .child(div().flex_1().min_w_0().child(label(thread.title.clone())))
                    .child(muted(status_name(thread.status)))
                    .child(
                        action(
                            ("plot-detail", id),
                            if selected { "Collapse" } else { "Inspect" },
                        )
                        .on_click(cx.listener(move |shell, _, _, cx| {
                            shell.plot_threads.selected = if shell.plot_threads.selected == Some(id)
                            {
                                None
                            } else {
                                Some(id)
                            };
                            cx.notify();
                        })),
                    ),
            )
            .child(
                div()
                    .id(("plot-timeline", id))
                    .w_full()
                    .overflow_x_scroll()
                    .flex()
                    .gap_1()
                    .children(
                        activity
                            .chapters
                            .iter()
                            .enumerate()
                            .map(|(index, chapter)| {
                                let mark = row
                                    .marks
                                    .binary_search_by_key(&index, |mark| mark.chapter)
                                    .ok()
                                    .map(|i| &row.marks[i]);
                                let confirmed = mark.map_or([0; 3], |mark| mark.confirmed);
                                let text = confirmed
                                    .into_iter()
                                    .zip(["Setup", "Development", "Payoff"])
                                    .filter(|(count, _)| *count > 0)
                                    .map(|(_, label)| label)
                                    .collect::<Vec<_>>()
                                    .join(" · ");
                                let suggested = mark.is_some_and(|mark| mark.suggestion.is_some());
                                div()
                                    .flex_shrink_0()
                                    .min_w(px(92.))
                                    .px_2()
                                    .py_1()
                                    .rounded_md()
                                    .bg(rgb(if text.is_empty() {
                                        0x202524
                                    } else {
                                        ACCENT_DIM
                                    }))
                                    .child(
                                        div()
                                            .text_xs()
                                            .max_w(px(180.))
                                            .truncate()
                                            .text_color(rgb(TEXT))
                                            .child(chapter.title.clone()),
                                    )
                                    .children((!text.is_empty()).then(|| {
                                        div().text_xs().text_color(rgb(ACCENT)).child(text)
                                    }))
                                    .children(suggested.then(|| {
                                        div().text_xs().text_color(rgb(VIOLET)).child("Suggestion")
                                    }))
                            }),
                    ),
            );
        for &warning in &row.warnings {
            panel = panel.child(
                div()
                    .text_xs()
                    .text_color(rgb(AMBER))
                    .child(warning_text(warning)),
            );
        }
        if !selected {
            return panel;
        }
        if !thread.notes.is_empty() {
            panel = panel.child(muted(thread.notes.clone()));
        }
        let editor = thread.clone();
        panel = panel.child(
            div()
                .flex()
                .flex_wrap()
                .gap_1()
                .child(
                    action(("plot-edit", id), "Edit details").on_click(cx.listener(
                        move |shell, _, window, cx| {
                            shell.edit_plot_thread(editor.clone(), window, cx);
                        },
                    )),
                )
                .children(
                    [
                        ThreadStatus::Open,
                        ThreadStatus::Resolved,
                        ThreadStatus::Dropped,
                    ]
                    .into_iter()
                    .filter(|status| *status != thread.status)
                    .map(|status| {
                        action(
                            ("plot-status", id * 3 + status as u64),
                            match status {
                                ThreadStatus::Open => "Reopen",
                                ThreadStatus::Resolved => "Resolve thread",
                                ThreadStatus::Dropped => "Drop thread",
                            },
                        )
                        .on_click(cx.listener(move |shell, _, _, cx| {
                            shell.apply_plot_action(
                                book,
                                PlotThreadAction::Status { id, status },
                                cx,
                            )
                        }))
                    }),
                ),
        );
        for (index, anchor) in thread.anchors.iter().enumerate() {
            let source = anchor.clone();
            let note = snapshot
                .workspace
                .entry(anchor.source.document())
                .map(|entry| entry.name.as_str())
                .unwrap_or("Archived source");
            panel = panel.child(
                div()
                    .pl_2()
                    .border_l_2()
                    .border_color(rgb(ACCENT_DIM))
                    .child(
                        div()
                            .flex()
                            .items_center()
                            .gap_2()
                            .child(
                                div()
                                    .flex_1()
                                    .min_w_0()
                                    .child(muted(format!("{} · {note}", anchor_name(anchor.kind)))),
                            )
                            .child(
                                action(
                                    ElementId::Name(format!("plot-open-{id}-{index}").into()),
                                    "Open source",
                                )
                                .on_click(cx.listener(
                                    move |shell, _, window, cx| {
                                        shell.jump_plot_anchor(book, &source, window, cx);
                                    },
                                )),
                            ),
                    )
                    .child(label(anchor.source.quote().to_owned())),
            );
        }
        if self.plot_threads.suggestions && !self.editor.read(cx).is_dirty() {
            if let Some(lease) = &snapshot.active_document_lease {
                panel = panel.children(row.marks.iter().filter_map(|mark| {
                    let evidence = mark.suggestion?;
                    let quote = evidence.quote(lease)?.to_owned();
                    Some(
                        div()
                            .pl_2()
                            .border_l_2()
                            .border_color(rgb(VIOLET))
                            .child(
                                div()
                                    .flex()
                                    .items_center()
                                    .gap_2()
                                    .child(
                                        div()
                                            .flex_1()
                                            .min_w_0()
                                            .text_xs()
                                            .text_color(rgb(VIOLET))
                                            .child("Suggested · linked entities share a sentence"),
                                    )
                                    .child(
                                        action(
                                            ElementId::Name(
                                                format!("plot-suggest-{id}-{}", mark.chapter)
                                                    .into(),
                                            ),
                                            "Open source",
                                        )
                                        .on_click(
                                            cx.listener(move |shell, _, window, cx| {
                                                shell.jump_plot_evidence(evidence, window, cx)
                                            }),
                                        ),
                                    ),
                            )
                            .child(label(quote)),
                    )
                }));
            }
        }
        panel
    }

    pub(in crate::shell) fn render_plot_warnings(&self, cx: &mut Context<Self>) -> Option<Div> {
        let snapshot = self.kernel_snapshot()?;
        let activity = self.plot_threads.activity(&snapshot, false)?;
        let ledger = self.plot_threads.ledger.as_ref().ok()?;
        let rows: Vec<_> = ledger
            .for_book(activity.book)
            .zip(&activity.threads)
            .enumerate()
            .filter(|(_, (_, row))| !row.warnings.is_empty())
            .collect();
        if rows.is_empty() {
            return None;
        }
        Some(
            card()
                .child(label("Plot thread warnings"))
                .children(rows.into_iter().map(|(position, (thread, row))| {
                    let id = thread.id;
                    div()
                        .flex()
                        .items_center()
                        .gap_3()
                        .child(
                            div()
                                .flex_1()
                                .min_w_0()
                                .child(label(thread.title.clone()))
                                .children(
                                    row.warnings.iter().copied().map(warning_text).map(muted),
                                ),
                        )
                        .child(action(("plot-warning-open", id), "Open thread").on_click(
                            cx.listener(move |shell, _, window, cx| {
                                shell.plot_threads.selected = Some(id);
                                shell.plot_threads.page = position / PAGE;
                                shell.select_drawer_tab(DrawerTab::PlotThreads, window, cx);
                            }),
                        ))
                })),
        )
    }
}

fn warning_text(warning: ThreadWarning) -> String {
    match warning {
        ThreadWarning::Untouched(gap) => {
            format!("No confirmed activity in the last {gap} chapters of this note")
        }
        ThreadWarning::OpenAtSavedEnd => "Still open at the saved end of the book".into(),
    }
}
fn status_name(status: ThreadStatus) -> &'static str {
    match status {
        ThreadStatus::Open => "Open",
        ThreadStatus::Resolved => "Resolved",
        ThreadStatus::Dropped => "Dropped",
    }
}
fn anchor_name(kind: AnchorKind) -> &'static str {
    match kind {
        AnchorKind::Setup => "Setup",
        AnchorKind::Development => "Development",
        AnchorKind::Payoff => "Payoff",
    }
}
fn action(id: impl Into<ElementId>, title: impl Into<SharedString>) -> Button {
    Button::new(id).small().ghost().label(title)
}
fn card() -> Div {
    div()
        .p_3()
        .rounded_lg()
        .border_1()
        .border_color(rgb(BORDER))
        .bg(rgb(PANEL))
        .flex()
        .flex_col()
        .gap_2()
}
fn label(text: impl Into<SharedString>) -> Div {
    div().text_sm().text_color(rgb(TEXT)).child(text.into())
}
fn muted(text: impl Into<SharedString>) -> Div {
    div()
        .text_xs()
        .text_color(rgb(TEXT_MUTED))
        .child(text.into())
}
