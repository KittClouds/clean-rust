use super::{
    build_tone, kicker, AtlasControlSnapshot, PhoenixShell, ATTENTION, BLUE, BORDER, CARD_BG,
    READY, TEXT, TEXT_MUTED,
};
use gpui::{div, prelude::*, rgb, Context, IntoElement};
use gpui_component::scroll::ScrollableElement;
use gpui_component::StyledExt;

pub(super) fn render_full(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    cx: &mut Context<PhoenixShell>,
) -> gpui::AnyElement {
    div()
        .size_full()
        .min_w_0()
        .min_h_0()
        .overflow_y_scrollbar()
        .p_5()
        .child(super::runtime::render_status_strip(shell, control, cx))
        .child(super::runtime::render_runtime_section(shell, control, cx))
        .child(super::timeline::render_last_run(control))
        .child(div().mt_5().child(kicker("GRAPH", TEXT_MUTED)))
        .child(
            div()
                .mt_3()
                .grid()
                .grid_cols(3)
                .gap_3()
                .child(summary_card(
                    "SOURCE",
                    document_value(control),
                    format!("{} bytes", control.content_bytes),
                    READY,
                ))
                .child(summary_card(
                    "IDENTITIES",
                    control.canonical_entities.to_string(),
                    format!(
                        "{} user · {} NER",
                        control.user_entities, control.ner_entities
                    ),
                    BLUE,
                ))
                .child(summary_card(
                    "GRAPH",
                    format!("{} / {}", control.node_count, control.edge_count),
                    "nodes / edges".to_owned(),
                    build_tone(control.build_state),
                )),
        )
        .child(
            div()
                .mt_3()
                .grid()
                .grid_cols(3)
                .gap_3()
                .child(summary_card(
                    "PROPOSED EDGES",
                    control.graph_reviews.proposed_edges.to_string(),
                    "unconfirmed links in the graph".to_owned(),
                    if control.graph_reviews.proposed_edges > 0 {
                        ATTENTION
                    } else {
                        READY
                    },
                ))
                .child(summary_card(
                    "LIVE GENERATION",
                    control
                        .generation_id
                        .map(|generation| format!("G{generation}"))
                        .unwrap_or_else(|| "NONE".to_owned()),
                    if control.last_run_restored {
                        "restored durable receipt"
                    } else {
                        "current process authority"
                    }
                    .to_owned(),
                    BLUE,
                ))
                .child(summary_card(
                    "MEMORY AUTHORITY",
                    memory_hash(control),
                    format!(
                        "{} sources · {} indexed · queue {}",
                        control.memory.source_count,
                        control.memory.indexed_items,
                        control.memory.queue_high_water
                    ),
                    if control.memory.generation_hash.is_some() {
                        READY
                    } else {
                        ATTENTION
                    },
                )),
        )
        .child(
            div()
                .mt_3()
                .grid()
                .grid_cols(3)
                .gap_3()
                .child(summary_card(
                    "WORKSPACE",
                    shell.kernel.workspace_path().display().to_string(),
                    "Phoenix document and graph storage".to_owned(),
                    BLUE,
                ))
                .child(summary_card(
                    "KAMMI MODEL",
                    format!(
                        "{} · {}",
                        shell.kammi.settings.backend.label(),
                        shell.kammi.settings.active_model_label()
                    ),
                    "Conversation model provider; separate from Phoenix analysis".to_owned(),
                    BLUE,
                ))
                .child(summary_card(
                    "LIBRARY MCP",
                    phoenix_mcp_client::DEFAULT_MCP_ENDPOINT.to_owned(),
                    "Read-only Library tool endpoint".to_owned(),
                    READY,
                )),
        )
        .when_some(control.last_error.as_ref(), |page, error| {
            page.child(
                div()
                    .mt_3()
                    .p_4()
                    .rounded_lg()
                    .border_1()
                    .border_color(rgb(0x683e39))
                    .bg(rgb(0x251a18))
                    .child(kicker("WHY IT STOPPED", super::BLOCKED))
                    .child(
                        div()
                            .mt_2()
                            .text_sm()
                            .text_color(rgb(0xd7aaa5))
                            .child(error.to_string()),
                    ),
            )
        })
        .into_any_element()
}

fn memory_hash(control: &AtlasControlSnapshot) -> String {
    control
        .memory
        .generation_hash
        .map(|hash| {
            format!(
                "{:02x}{:02x}{:02x}{:02x}",
                hash[0], hash[1], hash[2], hash[3]
            )
        })
        .unwrap_or_else(|| "NONE".to_owned())
}

fn summary_card(label: &'static str, value: String, detail: String, tone: u32) -> impl IntoElement {
    div()
        .min_w_0()
        .p_4()
        .rounded_lg()
        .border_1()
        .border_color(rgb(BORDER))
        .bg(rgb(CARD_BG))
        .child(kicker(label, tone))
        .child(
            div()
                .mt_2()
                .truncate()
                .text_xl()
                .font_semibold()
                .text_color(rgb(TEXT))
                .child(value),
        )
        .child(
            div()
                .mt_1()
                .truncate()
                .text_xs()
                .text_color(rgb(TEXT_MUTED))
                .child(detail),
        )
}

fn document_value(control: &AtlasControlSnapshot) -> String {
    match (control.document_id, control.document_revision) {
        (Some(document), Some(revision)) => format!("Note {document} · r{revision}"),
        _ => "No active note".to_owned(),
    }
}
