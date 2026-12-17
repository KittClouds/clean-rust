mod composer;
mod suggestions;

use super::{
    kind_label, scope_label, Composer, DraftSource, FACT_KEYS, PAGE_SIZE, ROSTER_PAGE_SIZE,
};
use crate::shell::{drawer::ACCENT, PhoenixShell, BORDER, TEXT, TEXT_MUTED};
use gpui::{div, prelude::*, px, rgb, AnyElement, Context, Div, SharedString, Window};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::input::Input;
use gpui_component::{Disableable, Sizable, StyledExt};
use phoenix_app_core::KernelSnapshot;
use phoenix_workspace::{EntryId, StoryBible, StoryBookId, StoryEvidenceResolution};

const BACKGROUND: u32 = 0x111415;
const PANEL: u32 = 0x181c1d;
const SELECTED: u32 = 0x1a2c28;

impl PhoenixShell {
    pub(in crate::shell) fn render_story(
        &self,
        window: &mut Window,
        cx: &mut Context<Self>,
    ) -> impl IntoElement {
        let active = self.bible.active;
        let tab = |label: &'static str, bible: bool, cx: &mut Context<Self>| {
            Button::new(label)
                .label(label)
                .small()
                .when(active != bible, |button| button.ghost())
                .on_click(cx.listener(move |this, _, _, cx| {
                    this.bible.active = bible;
                    cx.notify();
                }))
        };
        div()
            .flex_1()
            .min_h_0()
            .min_w_0()
            .flex()
            .flex_col()
            .bg(rgb(BACKGROUND))
            .child(
                div()
                    .flex()
                    .flex_shrink_0()
                    .items_center()
                    .gap_1()
                    .px_3()
                    .py_1()
                    .border_b_1()
                    .border_color(rgb(BORDER))
                    .child(tab("Appearances", false, cx))
                    .child(tab("Bible", true, cx)),
            )
            .child(if active {
                self.render_bible(cx).into_any_element()
            } else {
                self.render_appearances(window, cx).into_any_element()
            })
    }

    fn render_bible(&self, cx: &mut Context<Self>) -> Div {
        let root = div()
            .flex_1()
            .min_h_0()
            .min_w_0()
            .flex()
            .bg(rgb(BACKGROUND));
        let Some(snapshot) = self.kernel_snapshot() else {
            return root.child(empty("Open a note or Hall chapter to see its Bible."));
        };
        let document = self
            .editor_document
            .or_else(|| self.hall.active.as_ref().map(|h| h.reader_entry_id()));
        let Some(document) = document else {
            return root.child(empty("Open a note or Hall chapter to see its Bible."));
        };
        let book = self
            .hall
            .active
            .as_ref()
            .map(|h| h.story_book_id())
            .or_else(|| snapshot.workspace.story_book_for(document));
        let Some(book) = book else {
            return root.child(empty("Open a note or Hall chapter to see its Bible."));
        };
        let bible = match &snapshot.story_bible {
            Ok(bible) => bible,
            Err(error) => return root.child(empty(error.to_string())),
        };
        let registry = &snapshot.entity_registry;
        let selected = self
            .bible
            .selected
            .map(|id| registry.resolve_identity(id).unwrap_or(id));
        let entity =
            selected.and_then(|id| registry.entities().iter().find(|entity| entity.id == id));
        let subject_detail = entity.and_then(|entity| {
            registry
                .entities()
                .iter()
                .any(|other| {
                    other.id != entity.id
                        && other.label == entity.label
                        && other.kind == entity.kind
                })
                .then(|| registry_identity_detail(entity.ner_mention_count, entity.id))
        });
        let draft = self
            .bible
            .composer
            .as_ref()
            .filter(|draft| draft.book == book && draft.document == document);

        let mut content = div()
            .id("bible-content")
            .flex_1()
            .min_w_0()
            .min_h_0()
            .overflow_y_scroll()
            .track_scroll(&self.bible.content_scroll)
            .px_4()
            .py_3()
            .child(
                div()
                    .flex()
                    .flex_wrap()
                    .items_center()
                    .justify_between()
                    .gap_2()
                    .child(
                        div()
                            .min_w_0()
                            .child(
                                div().text_lg().font_semibold().text_color(rgb(TEXT)).child(
                                    entity
                                        .map(|entity| SharedString::from(entity.label.clone()))
                                        .unwrap_or_else(|| {
                                            if selected.is_some() {
                                                "Removed entity".into()
                                            } else {
                                                "Story Bible".into()
                                            }
                                        }),
                                ),
                            )
                            .child(
                                div().text_xs().text_color(rgb(TEXT_MUTED)).child(
                                    match book {
                                        StoryBookId::Book(id) => snapshot
                                            .workspace
                                            .story_books()
                                            .iter()
                                            .find(|book| book.id == id)
                                            .map(|book| book.title.clone()),
                                        StoryBookId::SingleNote(id) => snapshot
                                            .workspace
                                            .entry(id)
                                            .map(|note| note.name.clone()),
                                    }
                                    .unwrap_or_else(|| "Current book".into()),
                                ),
                            ),
                    ),
            );
        if let Some((error, notice)) = &self.bible.notice {
            content = content.child(
                div()
                    .mt_2()
                    .text_sm()
                    .text_color(rgb(if *error { 0xffb6a7 } else { ACCENT }))
                    .child(notice.clone()),
            );
        }
        if let Some(draft) = draft {
            content = content.child(self.render_bible_composer(
                draft,
                entity,
                subject_detail.as_deref(),
                bible,
                &snapshot,
                cx,
            ));
        }
        if let Some(id) = selected {
            if entity.is_some() && draft.is_none() {
                content = content.child(self.render_entity_media(&snapshot, book, id, cx));
            }
            content =
                content.child(self.render_bible_facts(&snapshot, bible, book, document, id, cx));
            if entity.is_some() && draft.is_none() {
                content = content.children(self.render_bible_suggestions(&snapshot, id, cx));
            }
        } else if draft.is_none() {
            content = content.child(empty("Choose an entity to see its facts. To add one, select prose in the editor and choose Pin as fact."));
        }
        root.child(self.render_bible_roster(&snapshot, bible, book, selected, cx))
            .child(content)
    }

    fn render_bible_roster(
        &self,
        snapshot: &KernelSnapshot,
        bible: &StoryBible,
        book: StoryBookId,
        selected: Option<u64>,
        cx: &mut Context<Self>,
    ) -> Div {
        let registry = &snapshot.entity_registry;
        let mut counts = hashbrown::HashMap::<u64, usize>::new();
        for fact in bible.facts_in_book(book) {
            let id = registry
                .resolve_identity(fact.entity_id)
                .unwrap_or(fact.entity_id);
            *counts.entry(id).or_default() += 1;
        }
        let query = self.bible.search.read(cx).value().trim().to_lowercase();
        let mut rows: Vec<_> = registry
            .entities()
            .iter()
            .filter(|entity| {
                query.is_empty()
                    || entity.label.to_lowercase().contains(&query)
                    || entity
                        .aliases
                        .iter()
                        .any(|alias| alias.to_lowercase().contains(&query))
            })
            .map(|entity| {
                (
                    entity.id,
                    entity.label.as_str(),
                    entity.kind.label(),
                    counts.get(&entity.id).copied().unwrap_or_default(),
                    entity.ner_mention_count,
                )
            })
            .collect();
        let known: hashbrown::HashSet<_> =
            registry.entities().iter().map(|entity| entity.id).collect();
        let mut names = hashbrown::HashMap::<_, usize>::new();
        for &(_, label, kind, _, _) in &rows {
            *names.entry((label, kind)).or_default() += 1;
        }
        rows.extend(
            counts
                .iter()
                .filter(|(id, _)| !known.contains(*id))
                .filter(|(id, _)| {
                    query.is_empty()
                        || id.to_string().contains(&query)
                        || "removed entity".contains(&query)
                })
                .map(|(id, count)| (*id, "Removed entity", "Archived identity", *count, 0)),
        );
        rows.sort_unstable_by_key(|(id, label, _, count, mentions)| {
            (
                selected != Some(*id),
                *count == 0,
                *label,
                std::cmp::Reverse(*mentions),
                *id,
            )
        });
        let mut list = div()
            .id("bible-roster")
            .flex_1()
            .min_h_0()
            .overflow_y_scroll()
            .px_2()
            .children(rows.iter().take(self.bible.roster_limit).map(
                |&(id, label, kind, count, mentions)| {
                    let selected = selected == Some(id);
                    let detail = if kind == "Archived identity" {
                        format!("{kind} · {id}")
                    } else if names.get(&(label, kind)).is_some_and(|&count| count > 1) {
                        registry_identity_detail(mentions, id)
                    } else {
                        kind.to_owned()
                    };
                    div()
                        .id(("bible-entity", id))
                        .cursor_pointer()
                        .flex()
                        .items_center()
                        .gap_2()
                        .px_2()
                        .py_1()
                        .rounded_md()
                        .hover(|s| s.bg(rgb(PANEL)))
                        .when(selected, |row| row.bg(rgb(SELECTED)))
                        .child(
                            div()
                                .flex_1()
                                .min_w_0()
                                .child(
                                    div()
                                        .truncate()
                                        .text_sm()
                                        .text_color(rgb(if selected { ACCENT } else { TEXT }))
                                        .child(label.to_owned()),
                                )
                                .child(
                                    div()
                                        .truncate()
                                        .text_xs()
                                        .text_color(rgb(TEXT_MUTED))
                                        .child(detail),
                                ),
                        )
                        .when(count > 0, |row| {
                            row.child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(ACCENT))
                                    .child(count.to_string()),
                            )
                        })
                        .on_click(cx.listener(move |this, _, _, cx| {
                            this.bible.select(id);
                            cx.notify();
                        }))
                },
            ));
        if rows.is_empty() {
            list = list.child(empty(if query.is_empty() {
                "Tag an entity in the editor to start a Bible."
            } else {
                "No matching entities."
            }));
        }
        if rows.len() > self.bible.roster_limit {
            list = list.child(action("bible-more-entities", "More entities").on_click(
                cx.listener(|this, _, _, cx| {
                    this.bible.roster_limit += ROSTER_PAGE_SIZE;
                    cx.notify();
                }),
            ));
        }
        div()
            .w(px(175.))
            .max_w(px(220.))
            .flex_shrink_0()
            .min_h_0()
            .flex()
            .flex_col()
            .border_r_1()
            .border_color(rgb(BORDER))
            .child(
                div()
                    .px_2()
                    .py_2()
                    .child(Input::new(&self.bible.search).small()),
            )
            .child(list)
    }

    fn render_bible_facts(
        &self,
        snapshot: &KernelSnapshot,
        bible: &StoryBible,
        book: StoryBookId,
        document: EntryId,
        entity: u64,
        cx: &mut Context<Self>,
    ) -> Div {
        let fact_source = bible.facts_for(book, entity, &snapshot.entity_registry);
        let facts: Vec<_> = fact_source.collect();
        let mut superseded = hashbrown::HashMap::new();
        for fact in &facts {
            if let Some(previous) = fact.supersedes {
                superseded.insert(previous, fact.id);
            }
        }
        let mut section = div().mt_3().flex().flex_col().gap_2().child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .child(heading("Pinned facts"))
                .child(badge(facts.len().to_string())),
        );
        if facts.is_empty() {
            section = section.child(empty("Select prose in the editor and choose Pin as fact."));
        }
        for fact in facts.iter().rev().take(self.bible.fact_limit) {
            let source = fact.evidence.document();
            let source_title = snapshot
                .workspace
                .entry(source)
                .map_or("Removed note", |entry| entry.name.as_str());
            let source_book = snapshot.workspace.story_book_for(source);
            let context = if source_book != Some(fact.book) {
                "Outside this book"
            } else if let Some(lease) = self
                .editor_lease
                .as_deref()
                .filter(|lease| lease.entry_id == source)
            {
                if self.editor.read(cx).is_dirty() {
                    "Save note to check evidence"
                } else {
                    match self
                        .bible
                        .evidence_status(fact, lease, source_book, bible.revision())
                    {
                        StoryEvidenceResolution::Exact(_) => "Saved source",
                        StoryEvidenceResolution::Relocated(_) => "Evidence moved",
                        StoryEvidenceResolution::Ambiguous => "Ambiguous evidence",
                        StoryEvidenceResolution::Missing => "Evidence unavailable",
                        StoryEvidenceResolution::OutsideScope => "Outside this book",
                    }
                }
            } else {
                "Other note"
            };
            let jump = (*fact).clone();
            let edit = (*fact).clone();
            let id = fact.id;
            let expected = bible.revision();
            let supersession = superseded
                .get(&id)
                .map(|next| format!("Superseded by #{next}"))
                .or_else(|| fact.supersedes.map(|old| format!("Supersedes #{old}")));
            section = section.child(
                card()
                    .child(
                        div()
                            .flex()
                            .items_start()
                            .justify_between()
                            .gap_2()
                            .child(
                                div()
                                    .flex()
                                    .flex_wrap()
                                    .gap_2()
                                    .items_center()
                                    .child(
                                        div()
                                            .text_sm()
                                            .font_semibold()
                                            .text_color(rgb(TEXT))
                                            .child(fact.fields.key.clone()),
                                    )
                                    .child(badge(kind_label(fact.fields.kind)))
                                    .child(badge(scope_label(fact.fields.scope)))
                                    .children(supersession.map(badge)),
                            )
                            .child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(TEXT_MUTED))
                                    .child(format!("#{id}")),
                            ),
                    )
                    .child(
                        div()
                            .mt_1()
                            .text_sm()
                            .text_color(rgb(TEXT))
                            .child(fact.fields.value.clone()),
                    )
                    .child(quote(fact.evidence.quote()))
                    .child(
                        div()
                            .mt_2()
                            .flex()
                            .flex_wrap()
                            .items_center()
                            .justify_between()
                            .gap_2()
                            .child(
                                div()
                                    .text_xs()
                                    .text_color(rgb(TEXT_MUTED))
                                    .child(format!("{source_title} · {context}")),
                            )
                            .child(
                                div()
                                    .flex()
                                    .gap_1()
                                    .items_center()
                                    .child(
                                        action(("bible-jump", id), "Open source")
                                            .disabled(source_book != Some(fact.book))
                                            .on_click(cx.listener(move |this, _, window, cx| {
                                                this.jump_to_bible_evidence(&jump, window, cx)
                                            })),
                                    )
                                    .child(action(("bible-edit", id), "Edit").on_click(
                                        cx.listener(move |this, _, window, cx| {
                                            this.begin_bible_edit(document, &edit, window, cx)
                                        }),
                                    ))
                                    .child(
                                        action(
                                            ("bible-remove", id),
                                            if self.bible.remove_armed == Some(id) {
                                                "Confirm removal"
                                            } else {
                                                "Remove"
                                            },
                                        )
                                        .on_click(
                                            cx.listener(move |this, _, _, cx| {
                                                this.remove_bible_fact(document, id, expected, cx)
                                            }),
                                        ),
                                    ),
                            ),
                    ),
            );
        }
        if facts.len() > self.bible.fact_limit {
            section = section.child(action("bible-more-facts", "More facts").on_click(
                cx.listener(|this, _, _, cx| {
                    this.bible.fact_limit += PAGE_SIZE;
                    cx.notify();
                }),
            ));
        }
        section
    }

    pub(in crate::shell) fn registry_bible_summary(
        &self,
        entity: u64,
        cx: &mut Context<Self>,
    ) -> Option<AnyElement> {
        let document = self.editor_document?;
        let snapshot = self.kernel_snapshot()?;
        let book = snapshot.workspace.story_book_for(document)?;
        let bible = snapshot.story_bible.ok()?;
        let mut facts = bible.facts_for(book, entity, &snapshot.entity_registry);
        let first = facts.next();
        let count = first.is_some() as usize + facts.count();
        let summary = first
            .map(|fact| format!("{} · {}", fact.fields.key, fact.fields.value))
            .unwrap_or_else(|| "No pinned facts in this book".into());
        Some(
            div()
                .mt_3()
                .border_t_1()
                .border_color(rgb(BORDER))
                .pt_2()
                .flex()
                .items_center()
                .gap_2()
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .child(heading("Story Bible"))
                        .child(
                            div()
                                .text_xs()
                                .truncate()
                                .text_color(rgb(TEXT_MUTED))
                                .child(summary),
                        ),
                )
                .child(
                    action("registry-open-bible", "Open Bible")
                        .when(count > 0, |button| {
                            button.label(format!("Open Bible · {count}"))
                        })
                        .on_click(cx.listener(move |this, _, window, cx| {
                            this.entity_editor = None;
                            this.open_entity_bible(entity, window, cx);
                        })),
                )
                .into_any_element(),
        )
    }
}

fn registry_identity_detail(count: u32, id: u64) -> String {
    let unit = if count == 1 { "mention" } else { "mentions" };
    format!("{count} {unit} · {:05x}", id & 0xf_ffff)
}

fn action(id: impl Into<gpui::ElementId>, label: &'static str) -> Button {
    Button::new(id).label(label).small().ghost()
}

fn empty(text: impl Into<SharedString>) -> Div {
    div()
        .p_3()
        .text_sm()
        .text_color(rgb(TEXT_MUTED))
        .child(text.into())
}

fn heading(text: &'static str) -> Div {
    div()
        .text_sm()
        .font_semibold()
        .text_color(rgb(TEXT))
        .child(text)
}

fn badge(text: impl Into<SharedString>) -> Div {
    div()
        .px_2()
        .py(px(2.))
        .rounded_md()
        .bg(rgb(0x222a29))
        .text_xs()
        .text_color(rgb(0xb3c3bc))
        .child(text.into())
}

fn card() -> Div {
    div()
        .rounded_lg()
        .border_1()
        .border_color(rgb(BORDER))
        .bg(rgb(PANEL))
        .px_3()
        .py_2()
}

fn quote(text: &str) -> Div {
    div()
        .mt_2()
        .pl_2()
        .border_l_2()
        .border_color(rgb(0x36564b))
        .text_sm()
        .text_color(rgb(0xc2cfca))
        .child(text.to_owned())
}
