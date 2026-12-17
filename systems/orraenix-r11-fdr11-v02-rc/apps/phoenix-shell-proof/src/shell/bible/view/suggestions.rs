use super::*;
use phoenix_app_core::{appearances::AppearanceKey, bible_suggestions};
use std::sync::Arc;

impl PhoenixShell {
    pub(super) fn render_bible_suggestions(
        &self,
        snapshot: &KernelSnapshot,
        entity: u64,
        cx: &mut Context<Self>,
    ) -> Option<Div> {
        if self.editor.read(cx).is_dirty() {
            return None;
        }
        let lease = self.editor_lease.as_deref()?;
        let key = AppearanceKey::from_snapshot(snapshot, lease)?;
        let mut cache = self.bible.suggestions.borrow_mut();
        if cache.key != Some((key, entity)) {
            cache.rows = bible_suggestions(snapshot, lease, entity)
                .unwrap_or_default()
                .into();
            cache.key = Some((key, entity));
        }
        let rows = Arc::clone(&cache.rows);
        drop(cache);
        if rows.is_empty() {
            return None;
        }
        let mut section = div()
            .mt_4()
            .pt_3()
            .border_t_1()
            .border_color(rgb(BORDER))
            .flex()
            .flex_col()
            .gap_2()
            .child(heading("Suggested · unconfirmed"))
            .child(
                div()
                    .text_xs()
                    .text_color(rgb(TEXT_MUTED))
                    .child("From the current note graph. Review the source before pinning."),
            );
        let token = lease.token();
        for (index, row) in rows.iter().enumerate().take(self.bible.suggestion_limit) {
            let text = lease.content.get(row.range.clone())?;
            let source = Arc::clone(&rows);
            let range = row.range.start as u32..row.range.end as u32;
            section = section.child(
                card()
                    .child(
                        div()
                            .flex()
                            .flex_wrap()
                            .items_center()
                            .justify_between()
                            .child(
                                div()
                                    .text_sm()
                                    .text_color(rgb(TEXT))
                                    .child(format!("{} · {}", row.key, row.value)),
                            )
                            .child(
                                action(("bible-suggestion-source", index), "Open source").on_click(
                                    cx.listener(move |this, _, window, cx| {
                                        match this.focus_saved_evidence(
                                            token.entry_id.0,
                                            token.revision.0,
                                            token.content_hash.0,
                                            range.clone(),
                                            cx,
                                        ) {
                                            Ok(()) => this.reveal_story_editor(window, cx),
                                            Err(error) => this.bible.notice(error, true, cx),
                                        }
                                    }),
                                ),
                            )
                            .child(action(("bible-suggest", index), "Review & pin").on_click(
                                cx.listener(move |this, _, window, cx| {
                                    let row = &source[index];
                                    this.begin_bible_suggestion(
                                        token,
                                        row.range.clone(),
                                        &row.key,
                                        &row.value,
                                        window,
                                        cx,
                                    );
                                }),
                            )),
                    )
                    .child(quote(text)),
            );
        }
        if rows.len() > self.bible.suggestion_limit {
            section = section.child(
                action("bible-more-suggestions", "More suggestions").on_click(cx.listener(
                    |this, _, _, cx| {
                        this.bible.suggestion_limit += PAGE_SIZE;
                        cx.notify();
                    },
                )),
            );
        }
        Some(section)
    }
}
