use super::*;
use phoenix_workspace::{BibleKind, BibleScope, RegistryEntity};

impl PhoenixShell {
    pub(super) fn render_bible_composer(
        &self,
        draft: &Composer,
        subject: Option<&RegistryEntity>,
        subject_detail: Option<&str>,
        bible: &StoryBible,
        snapshot: &KernelSnapshot,
        cx: &mut Context<Self>,
    ) -> Div {
        let (editing, evidence, suggestion) = match &draft.source {
            DraftSource::Pin {
                quote,
                from_suggestion,
                ..
            } => (false, quote, *from_suggestion),
            DraftSource::Edit { quote, .. } => (true, quote, false),
        };
        let form = card()
            .mt_3()
            .border_color(rgb(0x36564b))
            .child(
                div()
                    .flex()
                    .flex_wrap()
                    .justify_between()
                    .items_center()
                    .gap_2()
                    .child(
                        div()
                            .child(heading(if editing { "Edit fact" } else { "Pin a fact" }))
                            .child(
                                div().text_xs().text_color(rgb(TEXT_MUTED)).child(
                                    subject
                                        .map(|entity| {
                                            if let Some(detail) = subject_detail {
                                                format!("For {} · {detail}", entity.label)
                                            } else {
                                                format!("For {}", entity.label)
                                            }
                                        })
                                        .unwrap_or_else(|| {
                                            if editing {
                                                "For removed entity".into()
                                            } else {
                                                "Choose an entity from the list".into()
                                            }
                                        }),
                                ),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .gap_1()
                            .items_center()
                            .child(action("bible-cancel", "Cancel").on_click(cx.listener(
                                |this, _, _, cx| {
                                    this.bible.composer = None;
                                    this.bible.notice = None;
                                    cx.notify();
                                },
                            )))
                            .child(
                                Button::new("bible-submit")
                                    .small()
                                    .primary()
                                    .label(if editing { "Save changes" } else { "Pin fact" })
                                    .disabled(!editing && subject.is_none())
                                    .on_click(cx.listener(|this, _, _, cx| this.submit_bible(cx))),
                            ),
                    ),
            )
            .when(suggestion, |card| {
                card.child(
                    div()
                        .mt_2()
                        .text_xs()
                        .text_color(rgb(0xdac796))
                        .child("Suggested wording. Verify it against the source before pinning."),
                )
            })
            .child(
                div()
                    .mt_2()
                    .flex()
                    .flex_wrap()
                    .items_center()
                    .gap_1()
                    .children(FACT_KEYS.into_iter().map(|key| {
                        action(key, key).on_click(cx.listener(move |this, _, window, cx| {
                            this.bible
                                .key
                                .update(cx, |input, cx| input.set_value(key, window, cx));
                            if let Some(draft) = &mut this.bible.composer {
                                if matches!(draft.source, DraftSource::Pin { .. }) {
                                    draft.supersedes = None;
                                }
                            }
                            cx.notify();
                        }))
                    })),
            )
            .child(div().mt_1().child(Input::new(&self.bible.key).small()))
            .child(div().mt_2().child(Input::new(&self.bible.value).small()))
            .child(
                div()
                    .mt_2()
                    .flex()
                    .flex_wrap()
                    .gap_y_1()
                    .gap_x_3()
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .items_center()
                            .gap_1()
                            .child(badge("Assertion"))
                            .children(
                                [
                                    BibleKind::Established,
                                    BibleKind::Belief,
                                    BibleKind::Rumor,
                                    BibleKind::AuthorNote,
                                ]
                                .into_iter()
                                .map(|kind| {
                                    let label = kind_label(kind);
                                    Button::new(label)
                                        .small()
                                        .label(label)
                                        .when(kind != draft.kind, |button| button.ghost())
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            if let Some(draft) = &mut this.bible.composer {
                                                draft.kind = kind;
                                                cx.notify();
                                            }
                                        }))
                                }),
                            ),
                    )
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .items_center()
                            .gap_1()
                            .child(badge("Scope"))
                            .children([BibleScope::Book, BibleScope::Passage].into_iter().map(
                                |scope| {
                                    let label = scope_label(scope);
                                    Button::new(label)
                                        .small()
                                        .label(label)
                                        .when(scope != draft.scope, |button| button.ghost())
                                        .on_click(cx.listener(move |this, _, _, cx| {
                                            if let Some(draft) = &mut this.bible.composer {
                                                if draft.scope != scope
                                                    && matches!(
                                                        draft.source,
                                                        DraftSource::Pin { .. }
                                                    )
                                                {
                                                    draft.supersedes = None;
                                                }
                                                draft.scope = scope;
                                                cx.notify();
                                            }
                                        }))
                                },
                            )),
                    ),
            )
            .child(quote(evidence));
        if let Some(subject) = subject.filter(|_| !editing && draft.scope == BibleScope::Book) {
            if bible
                .facts_for(draft.book, subject.id, &snapshot.entity_registry)
                .next()
                .is_some()
            {
                return form
                    .child(self.render_bible_supersession(draft, subject.id, bible, snapshot, cx));
            }
        }
        form
    }

    fn render_bible_supersession(
        &self,
        draft: &Composer,
        entity: u64,
        bible: &StoryBible,
        snapshot: &KernelSnapshot,
        cx: &mut Context<Self>,
    ) -> Div {
        let mut row = div().mt_2().child(
            action(
                "bible-history",
                if draft.show_history {
                    "Close earlier assertions"
                } else {
                    "Supersede an earlier assertion"
                },
            )
            .on_click(cx.listener(|this, _, _, cx| {
                if let Some(draft) = &mut this.bible.composer {
                    draft.show_history = !draft.show_history;
                    cx.notify();
                }
            })),
        );
        if let Some(id) = draft.supersedes {
            row = row.child(badge(format!("Supersedes #{id}")));
        }
        if !draft.show_history {
            return row;
        }
        let key = self.bible.key.read(cx).value();
        let mut matches = bible
            .facts_for(draft.book, entity, &snapshot.entity_registry)
            .filter(|fact| {
                fact.fields.scope == draft.scope && fact.fields.key.eq_ignore_ascii_case(key.trim())
            })
            .peekable();
        if matches.peek().is_none() {
            return row.child(empty("Enter the same key as the earlier assertion."));
        }
        row.child(
            div()
                .id("bible-earlier-assertions")
                .max_h(px(150.))
                .overflow_y_scroll()
                .flex()
                .flex_col()
                .child(
                    action("bible-no-predecessor", "Keep assertions separate").on_click(
                        cx.listener(|this, _, _, cx| {
                            if let Some(draft) = &mut this.bible.composer {
                                draft.supersedes = None;
                                draft.show_history = false;
                                cx.notify();
                            }
                        }),
                    ),
                )
                .children(matches.map(|fact| {
                    let id = fact.id;
                    div()
                        .id(("bible-predecessor", id))
                        .cursor_pointer()
                        .hover(|row| row.bg(rgb(SELECTED)))
                        .px_2()
                        .py_1()
                        .text_sm()
                        .child(format!("#{id} · {}", fact.fields.value))
                        .on_click(cx.listener(move |this, _, _, cx| {
                            if let Some(draft) = &mut this.bible.composer {
                                draft.supersedes = Some(id);
                                draft.show_history = false;
                                cx.notify();
                            }
                        }))
                })),
        )
    }
}
