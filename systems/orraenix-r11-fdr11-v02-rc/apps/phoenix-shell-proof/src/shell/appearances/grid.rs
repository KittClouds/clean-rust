use super::{
    count, AppearanceIndex, AppearanceKey, AppearanceKind, PhoenixShell, ACCENT, BORDER,
    CHARACTER_WIDTH, TEXT, TEXT_MUTED,
};
use gpui::{div, prelude::*, px, rgb, uniform_list, AnyElement, Context, Div, SharedString};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::{Sizable, StyledExt};
use std::sync::Arc;

const MENTION: u32 = 0xb3c0bc;
const COLUMN_LINE: u32 = 0x29332f;

pub(super) struct GridView {
    pub first: usize,
    pub end: usize,
    pub rows: usize,
    pub frontier: u32,
    pub active_chapter: Option<usize>,
    pub selected: Option<(AppearanceKey, u64, usize)>,
    pub column_width: f32,
}

pub(super) struct GridElements {
    pub header: Div,
    pub list: AnyElement,
}

pub(super) fn render_grid(
    index: Arc<AppearanceIndex>,
    view: GridView,
    cx: &Context<PhoenixShell>,
) -> GridElements {
    let header = div()
        .w_full()
        .h(px(52.))
        .flex_shrink_0()
        .flex()
        .items_center()
        .bg(rgb(0x181f1d))
        .border_b_1()
        .border_color(rgb(BORDER))
        .child(
            name_column()
                .h_full()
                .flex()
                .items_center()
                .text_xs()
                .text_color(rgb(TEXT_MUTED))
                .child("Character"),
        )
        .children((view.first..view.end).map(|chapter| {
            let active = view.active_chapter == Some(chapter);
            let caption = &index.chapters[chapter];
            let title = (caption.start < view.frontier).then(|| {
                let title = caption
                    .title
                    .split_once(": ")
                    .filter(|(prefix, _)| prefix.starts_with("Chapter "))
                    .map_or(caption.title.as_ref(), |(_, title)| title);
                div()
                    .w(px((view.column_width - 18.).max(1.)))
                    .truncate()
                    .text_xs()
                    .text_color(rgb(if active { TEXT } else { TEXT_MUTED }))
                    .child(SharedString::new(title))
            });
            chapter_column(view.column_width)
                .flex()
                .flex_col()
                .justify_center()
                .items_start()
                .px_2()
                .gap_1()
                .when(active, |col| col.bg(rgb(0x21342e)))
                .child(
                    div()
                        .text_xs()
                        .font_semibold()
                        .text_color(rgb(if active { ACCENT } else { TEXT }))
                        .child(format!("Chapter {}", chapter + 1)),
                )
                .children(title)
        }));
    let shell = cx.entity();
    let list = uniform_list("appearance-rows", view.rows, move |range, _, _| {
        range
            .map(|row| {
                let character = &index.characters[row];
                let entity = character.id;
                let key = index.key;
                let selected = view.selected.is_some_and(|(_, id, _)| id == entity);
                div()
                    .w_full()
                    .h(px(34.))
                    .flex()
                    .items_center()
                    .bg(rgb(if row % 2 == 0 { 0x121816 } else { 0x151c1a }))
                    .border_b_1()
                    .border_color(rgb(0x222c28))
                    .child(
                        name_column()
                            .truncate()
                            .text_sm()
                            .text_color(rgb(if selected { ACCENT } else { TEXT }))
                            .child(SharedString::new(Arc::clone(&character.label))),
                    )
                    .children((view.first..view.end).map(|chapter| {
                        let (mentions, dialogue) = character.in_chapter(&index.chapters[chapter]);
                        let m = count(mentions, view.frontier);
                        let d = count(dialogue, view.frontier);
                        let active = view.selected == Some((key, entity, chapter));
                        let shell = shell.clone();
                        chapter_column(view.column_width)
                            .flex()
                            .items_center()
                            .justify_center()
                            .overflow_hidden()
                            .when(view.active_chapter == Some(chapter), |col| {
                                col.bg(rgb(0x192621))
                            })
                            .when(m + d == 0, |col| {
                                col.child(div().text_xs().text_color(rgb(0x65736e)).child("–"))
                            })
                            .when(m + d > 0, |col| {
                                col.child(
                                    Button::new(SharedString::from(format!(
                                        "appearance-{entity}-{chapter}"
                                    )))
                                    .small()
                                    .compact()
                                    .ghost()
                                    .tooltip(format!(
                                        "{m} mentions · {d} attributed dialogue spans"
                                    ))
                                    .when(active, |button| button.bg(rgb(0x244940)))
                                    .child(
                                        div()
                                            .flex()
                                            .items_center()
                                            .gap_2()
                                            .when(m > 0, |counts| {
                                                counts.child(marker(false, m.to_string()))
                                            })
                                            .when(d > 0, |counts| {
                                                counts.child(marker(true, d.to_string()))
                                            }),
                                    )
                                    .on_click(
                                        move |_, _, cx| {
                                            shell.update(cx, |this, cx| {
                                                this.appearances.cell =
                                                    Some((key, entity, chapter));
                                                this.appearances.excerpt_page = 0;
                                                this.appearances.notice = None;
                                                cx.notify();
                                            });
                                        },
                                    ),
                                )
                            })
                    }))
            })
            .collect()
    })
    .w_full()
    .min_w_0()
    .flex_1()
    .min_h_0()
    .into_any_element();
    GridElements { header, list }
}

pub(super) fn kind_color(kind: AppearanceKind) -> u32 {
    match kind {
        AppearanceKind::Mention => MENTION,
        AppearanceKind::Dialogue(_) => ACCENT,
    }
}

pub(super) fn legend() -> Div {
    div()
        .flex()
        .items_center()
        .gap_3()
        .px_2()
        .child(marker(false, "Mentions"))
        .child(marker(true, "Attributed dialogue"))
}

fn marker(dialogue: bool, label: impl Into<SharedString>) -> Div {
    let color = if dialogue { ACCENT } else { MENTION };
    div()
        .flex()
        .items_center()
        .gap_1()
        .child(
            div()
                .flex_shrink_0()
                .size(px(6.))
                .rounded_full()
                .border_1()
                .border_color(rgb(color))
                .when(dialogue, |dot| dot.bg(rgb(color))),
        )
        .child(div().text_xs().text_color(rgb(color)).child(label.into()))
}

fn name_column() -> Div {
    div().w(px(CHARACTER_WIDTH)).flex_shrink_0().px_3()
}

fn chapter_column(width: f32) -> Div {
    div()
        .w(px(width))
        .h_full()
        .flex_shrink_0()
        .min_w_0()
        .border_l_1()
        .border_color(rgb(COLUMN_LINE))
}
