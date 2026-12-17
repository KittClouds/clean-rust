use super::{PhoenixShell, ATTENTION, BLUE, BORDER, CARD_BG, READY, TEXT, TEXT_MUTED};
use gpui::{div, prelude::*, rgb, Context, Div, ElementId, SharedString, Window};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::{Disableable, Sizable, StyledExt};
use phoenix_app_core::continuity::{
    ContinuityDismissal, ContinuityReview, ContinuityRule, Evidence, Finding, Reason, ScanKey,
};
use phoenix_app_core::KernelSnapshot;
use phoenix_workspace::StoryBookId;
use std::sync::Arc;

const PAGE: usize = 12;

#[derive(Default)]
pub(in crate::shell) struct ContinuityPanel {
    review: Option<ContinuityReview>,
    busy: bool,
    dismissed: bool,
    page: usize,
    notice: Option<(bool, SharedString)>,
}

impl PhoenixShell {
    fn scan_story_continuity(&mut self, window: &mut Window, cx: &mut Context<Self>) {
        if self.continuity.busy {
            return;
        }
        if self.editor.read(cx).is_dirty() {
            self.continuity.notice = Some((true, "Save the note before scanning.".into()));
            cx.notify();
            return;
        }
        let Some(token) = self.editor_lease.as_ref().map(|lease| lease.token()) else {
            return;
        };
        self.continuity.busy = true;
        self.continuity.notice = None;
        cx.notify();
        let kernel = Arc::clone(&self.kernel);
        let executor = cx.background_executor().clone();
        cx.spawn_in(window, async move |shell, cx| {
            let result = executor
                .spawn(async move { kernel.scan_continuity() })
                .await;
            let _ = shell.update(cx, |this, cx| {
                this.continuity.busy = false;
                match result {
                    Ok(review)
                        if review.scanned_note == token.entry_id
                            && review.source_token(token.entry_id) == Some(token) =>
                    {
                        this.continuity.review = Some(review);
                        this.continuity.page = 0;
                        this.continuity.dismissed = false;
                    }
                    Ok(_) => {
                        this.continuity.notice =
                            Some((true, "The note changed during the scan. Scan again.".into()))
                    }
                    Err(error) => this.continuity.notice = Some((true, error.to_string().into())),
                }
                cx.notify();
            });
        })
        .detach();
    }

    fn change_story_dismissal(
        &mut self,
        book: StoryBookId,
        key: ContinuityDismissal,
        hidden: bool,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        if self.continuity.busy {
            return;
        }
        self.continuity.busy = true;
        self.continuity.notice = None;
        cx.notify();
        let kernel = Arc::clone(&self.kernel);
        let executor = cx.background_executor().clone();
        cx.spawn_in(window, async move |shell, cx| {
            let result = executor
                .spawn(async move { kernel.set_continuity_dismissal(book, key, hidden) })
                .await;
            let _ = shell.update(cx, |this, cx| {
                this.continuity.busy = false;
                match result {
                    Ok(index) => {
                        if let Some(review) = &mut this.continuity.review {
                            if review.book == book {
                                review.decisions = index;
                                this.continuity.page = 0;
                                this.continuity.notice = Some((
                                    false,
                                    if hidden {
                                        "Dismissed".into()
                                    } else {
                                        "Restored".into()
                                    },
                                ));
                            }
                        }
                    }
                    Err(error) => this.continuity.notice = Some((true, error.to_string().into())),
                }
                cx.notify();
            });
        })
        .detach();
    }

    fn jump_continuity_evidence(
        &mut self,
        book: StoryBookId,
        evidence: Evidence,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) {
        let document = evidence.lease.entry_id;
        let in_scope = self.kernel_snapshot().is_some_and(|snapshot| {
            snapshot.workspace.story_book_for(document) == Some(book)
                && snapshot.workspace.story_book_for(snapshot.active_entry) == Some(book)
        });
        if !in_scope {
            self.continuity.notice = Some((true, "The source is outside the current book.".into()));
            cx.notify();
            return;
        }
        if self.editor_document != Some(document) {
            self.select_entry(document, cx);
        }
        self.reveal_story_editor(window, cx);
        let outcome = self.focus_saved_evidence(
            evidence.lease.entry_id.0,
            evidence.lease.revision.0,
            evidence.lease.content_hash.0,
            evidence.start..evidence.end,
            cx,
        );
        match outcome {
            Ok(()) => {
                self.continuity.notice = Some((false, "Source shown in the editor".into()));
            }
            Err(error) => {
                self.continuity.notice =
                    Some((true, format!("{error}. Save and scan again.").into()))
            }
        }
        cx.notify();
    }
}

pub(super) fn render(shell: &PhoenixShell, cx: &mut Context<PhoenixShell>) -> Div {
    let state = &shell.continuity;
    let snapshot = shell.kernel_snapshot();
    let dirty = shell.editor.read(cx).is_dirty();
    let active_note = snapshot
        .as_ref()
        .and_then(|snapshot| snapshot.active_document_lease.as_deref());
    let review = state
        .review
        .as_ref()
        .zip(snapshot.as_ref())
        .filter(|(review, snapshot)| {
            snapshot.workspace.story_book_for(snapshot.active_entry) == Some(review.book)
        });
    let stale = dirty || review.is_some_and(|(review, snapshot)| scan_is_stale(review, snapshot));
    let title = div()
        .w_full()
        .flex()
        .items_start()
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
                        .child("Continuity review"),
                )
                .child(muted(
                    "Compare source excerpts and review possible continuity issues.",
                )),
        )
        .child(
            Button::new("scan-continuity")
                .small()
                .primary()
                .label(if state.busy {
                    "Working…"
                } else if review.is_some() {
                    "Scan again"
                } else {
                    "Scan saved note"
                })
                .disabled(state.busy || active_note.is_none() || dirty)
                .on_click(
                    cx.listener(|this, _, window, cx| this.scan_story_continuity(window, cx)),
                ),
        );
    let mut body = div()
        .id("continuity-findings")
        .flex_1()
        .min_h_0()
        .overflow_y_scroll()
        .pr_1()
        .pb_3()
        .mt_2();
    if let Some((error, notice)) = &state.notice {
        body = body.child(
            div()
                .py_1()
                .text_sm()
                .text_color(rgb(if *error { ATTENTION } else { READY }))
                .child(notice.clone()),
        );
    }
    if dirty {
        body = body.child(muted("Save the open note to scan its current text."));
    }
    if let Some(warnings) = shell.render_plot_warnings(cx) {
        body = body.child(warnings);
    }
    if let Some((review, snapshot)) = review {
        body = body.child(results(shell, review, snapshot, stale, cx));
    } else if !state.busy {
        body = body.child(card().mt_2().child(muted(if active_note.is_some() {
            "Checks Bible facts and the published graph for the open note."
        } else {
            "Open a note to start a continuity review."
        })));
    }
    div()
        .flex_1()
        .min_h_0()
        .flex()
        .flex_col()
        .px_5()
        .pt_3()
        .child(title)
        .child(body)
}

fn scan_is_stale(review: &ContinuityReview, snapshot: &KernelSnapshot) -> bool {
    let Some(key) = ScanKey::from_snapshot(snapshot) else {
        return true;
    };
    let bound_note = review.source_token(snapshot.active_entry);
    let token = snapshot
        .active_document_lease
        .as_ref()
        .map(|lease| lease.token());
    (bound_note.is_some() && bound_note != token)
        || key.workspace_revision != review.search_key.workspace_revision
        || key.bible_revision != review.search_key.bible_revision
        || key.registry_revision != review.search_key.registry_revision
        || (snapshot.active_entry == review.scanned_note && key.graph != review.search_key.graph)
}

fn results(
    shell: &PhoenixShell,
    review: &ContinuityReview,
    snapshot: &KernelSnapshot,
    stale: bool,
    cx: &mut Context<PhoenixShell>,
) -> Div {
    let state = &shell.continuity;
    let note_name = document_name(snapshot, review.scanned_note);
    let dismissed = review
        .findings
        .iter()
        .filter(|finding| review.decisions.finding_hidden(finding))
        .count();
    let open = review.findings.len() - dismissed;
    let count = if state.dismissed { dismissed } else { open };
    let pages = count.div_ceil(PAGE).max(1);
    let page = state.page.min(pages - 1);
    let disabled = stale || state.busy;
    let mode = |label: String, hidden, cx: &mut Context<PhoenixShell>| {
        Button::new(("continuity-mode", hidden as usize))
            .small()
            .label(label)
            .when(state.dismissed != hidden, |button| button.ghost())
            .on_click(cx.listener(move |this, _, _, cx| {
                this.continuity.dismissed = hidden;
                this.continuity.page = 0;
                cx.notify();
            }))
    };
    let mut list = div().flex().flex_col().gap_2().mt_2().child(
        div()
            .flex()
            .items_center()
            .flex_wrap()
            .gap_2()
            .child(mode(format!("Open · {open}"), false, cx))
            .child(mode(format!("Dismissed · {dismissed}"), true, cx))
            .child(muted(format!("Scanned {note_name}"))),
    );
    if stale {
        list = list.child(
            div()
                .text_sm()
                .text_color(rgb(ATTENTION))
                .child("The evidence changed. Scan again to act on these findings."),
        );
    }
    if !review.has_verified_graph {
        list = list.child(muted("Bible checked. Publish a graph for this note to check names, dialogue, and appearances."));
    }
    if review.unresolved_assertions > 0 {
        list = list.child(muted(format!(
            "{} assertions have unavailable or ambiguous evidence.",
            review.unresolved_assertions
        )));
    }
    for (index, finding) in review
        .findings
        .iter()
        .enumerate()
        .filter(|(_, finding)| review.decisions.finding_hidden(finding) == state.dismissed)
        .skip(page * PAGE)
        .take(PAGE)
    {
        list = list.child(finding_card(review, snapshot, finding, index, disabled, cx));
    }
    if count == 0 {
        list = list.child(card().child(muted(if state.dismissed {
            "No dismissed findings in this scan."
        } else {
            "No open findings in this scan."
        })));
    }
    if pages > 1 {
        list = list.child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .child(
                    action("continuity-prev", "Previous")
                        .disabled(page == 0)
                        .on_click(cx.listener(move |this, _, _, cx| {
                            this.continuity.page = page.saturating_sub(1);
                            cx.notify();
                        })),
                )
                .child(muted(format!("{} / {pages}", page + 1)))
                .child(
                    action("continuity-next", "Next")
                        .disabled(page + 1 == pages)
                        .on_click(cx.listener(move |this, _, _, cx| {
                            this.continuity.page = page + 1;
                            cx.notify();
                        })),
                ),
        );
    }
    if state.dismissed {
        let mut exceptions: Vec<_> = review.decisions.entity_dismissals().collect();
        exceptions.sort_unstable_by_key(|&(rule, id, key)| {
            let ContinuityDismissal::Entity { entity, .. } = key else {
                return (rule, id, 0);
            };
            (rule, id, entity)
        });
        if !exceptions.is_empty() {
            list =
                list.child(
                    card()
                        .child(div().text_sm().font_semibold().child("Entity exceptions"))
                        .children(exceptions.into_iter().enumerate().map(
                            |(i, (rule, id, key))| {
                                div()
                                    .flex()
                                    .items_center()
                                    .justify_between()
                                    .flex_wrap()
                                    .gap_2()
                                    .child(muted(format!(
                                        "{} · {}",
                                        entity_name(snapshot, id),
                                        rule_title(rule)
                                    )))
                                    .child(decision(
                                        ("continuity-restore-entity", i),
                                        "Restore rule",
                                        review.book,
                                        key,
                                        false,
                                        disabled,
                                        cx,
                                    ))
                            },
                        )),
                );
        }
    }
    list
}

fn finding_card(
    review: &ContinuityReview,
    snapshot: &KernelSnapshot,
    finding: &Finding,
    index: usize,
    disabled: bool,
    cx: &mut Context<PhoenixShell>,
) -> Div {
    let name = entity_name(snapshot, finding.entity);
    let rule = finding.reason.rule();
    let (description, a, b) = match &finding.reason {
        Reason::EndState { value } => (
            format!("{name} has attributed dialogue later in reading order than a pinned status of “{value}”."),
            "Pinned status".to_owned(), "Later dialogue".to_owned(),
        ),
        Reason::ConflictingFacts { key, a, b } => (
            format!("{name} has two whole-book assertions for {key}."),
            format!("First · {a}"), format!("Later · {b}"),
        ),
        Reason::NameVariant { other } => (
            "Two registry identities share a name or an ambiguous surface.".to_owned(),
            entity_caption(snapshot, finding.entity), entity_caption(snapshot, *other),
        ),
        Reason::LongAbsence { missed_chapters } => (
            format!("{name} has no published appearances across {missed_chapters} complete chapters before returning."),
            "Last appearance".to_owned(), "Return".to_owned(),
        ),
    };
    let mut actions = div().flex().items_center().flex_wrap().gap_2();
    if let Some(key) = review.decisions.finding_key(finding) {
        actions = actions.child(decision(
            ("continuity-restore-row", index),
            "Restore finding",
            review.book,
            key,
            false,
            disabled,
            cx,
        ));
    } else if review.decisions.finding_hidden(finding) {
        actions = actions.child(muted("Hidden by an entity exception."));
    } else {
        actions = actions.child(decision(
            ("continuity-dismiss-row", index),
            "Dismiss finding",
            review.book,
            ContinuityDismissal::Finding(finding.id),
            true,
            disabled,
            cx,
        ));
        for (slot, id) in std::iter::once(finding.entity)
            .chain(finding.reason.other_entity())
            .enumerate()
        {
            let label = if rule == ContinuityRule::EndState {
                format!("{name} can return")
            } else {
                let subject = if finding.reason.other_entity().is_some() {
                    entity_caption(snapshot, id)
                } else {
                    entity_name(snapshot, id).to_owned()
                };
                format!("Mute this rule for {subject}")
            };
            actions = actions.child(decision(
                ("continuity-mute-entity", index * 2 + slot),
                label,
                review.book,
                ContinuityDismissal::Entity { rule, entity: id },
                true,
                disabled,
                cx,
            ));
        }
    }
    card()
        .child(
            div()
                .text_sm()
                .font_semibold()
                .text_color(rgb(if rule == ContinuityRule::LongAbsence {
                    BLUE
                } else {
                    ATTENTION
                }))
                .child(rule_title(rule)),
        )
        .child(div().text_sm().text_color(rgb(TEXT)).child(description))
        .child(source_card(
            review,
            snapshot,
            finding.a,
            a,
            index * 2,
            disabled,
            cx,
        ))
        .child(source_card(
            review,
            snapshot,
            finding.b,
            b,
            index * 2 + 1,
            disabled,
            cx,
        ))
        .child(actions)
}

fn source_card(
    review: &ContinuityReview,
    snapshot: &KernelSnapshot,
    evidence: Evidence,
    title: String,
    index: usize,
    disabled: bool,
    cx: &mut Context<PhoenixShell>,
) -> Div {
    let book = review.book;
    div()
        .pl_2()
        .border_l_2()
        .border_color(rgb(0x36564b))
        .child(
            div()
                .flex()
                .items_start()
                .justify_between()
                .gap_2()
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .text_xs()
                        .text_color(rgb(TEXT_MUTED))
                        .child(format!(
                            "{title} · {}",
                            document_name(snapshot, evidence.lease.entry_id)
                        )),
                )
                .child(
                    action(("continuity-source", index), "Open source")
                        .disabled(disabled)
                        .on_click(cx.listener(move |shell, _, window, cx| {
                            shell.jump_continuity_evidence(book, evidence, window, cx)
                        })),
                ),
        )
        .child(
            div().text_sm().text_color(rgb(TEXT)).child(
                review
                    .quote(evidence)
                    .unwrap_or("Source unavailable")
                    .to_owned(),
            ),
        )
}

#[allow(clippy::too_many_arguments)]
fn decision(
    id: impl Into<ElementId>,
    title: impl Into<SharedString>,
    book: StoryBookId,
    key: ContinuityDismissal,
    hidden: bool,
    disabled: bool,
    cx: &mut Context<PhoenixShell>,
) -> Button {
    action(id, title)
        .disabled(disabled)
        .on_click(cx.listener(move |shell, _, window, cx| {
            shell.change_story_dismissal(book, key, hidden, window, cx)
        }))
}

fn rule_title(rule: ContinuityRule) -> &'static str {
    match rule {
        ContinuityRule::EndState => "Dialogue after an end state",
        ContinuityRule::ConflictingFacts => "Different pinned values",
        ContinuityRule::NameVariant => "Possible name variant",
        ContinuityRule::LongAbsence => "Long absence",
    }
}

fn entity_caption(snapshot: &KernelSnapshot, id: u64) -> String {
    format!("{} · {:05x}", entity_name(snapshot, id), id & 0xf_ffff)
}

fn entity_name(snapshot: &KernelSnapshot, id: u64) -> &str {
    snapshot
        .entity_registry
        .entities()
        .iter()
        .find(|entity| entity.id == id)
        .map_or("Removed entity", |entity| entity.label.as_str())
}

fn document_name(snapshot: &KernelSnapshot, id: phoenix_workspace::EntryId) -> &str {
    snapshot
        .workspace
        .entry(id)
        .map_or("Removed note", |note| note.name.as_str())
}

fn action(id: impl Into<ElementId>, title: impl Into<SharedString>) -> Button {
    Button::new(id).label(title).small().ghost()
}

fn muted(text: impl Into<SharedString>) -> Div {
    div()
        .text_sm()
        .text_color(rgb(TEXT_MUTED))
        .child(text.into())
}

fn card() -> Div {
    div()
        .p_3()
        .rounded_lg()
        .border_1()
        .border_color(rgb(BORDER))
        .bg(rgb(CARD_BG))
        .flex()
        .flex_col()
        .gap_2()
}
