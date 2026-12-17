//! The last pipeline run as a timeline: one segment per stage, sized by the
//! time it took, followed by what the run produced.

use super::runtime_inventory::format_duration;
use super::{kicker, AtlasControlSnapshot, BORDER, CARD_BG, READY, TEXT, TEXT_MUTED, WAITING};
use gpui::{div, prelude::*, px, relative, rgb, IntoElement};
use gpui_component::StyledExt;
use phoenix_app_core::{
    AtlasCapabilityCount, AtlasCapabilityState, AtlasRunReceiptV1, AtlasWorkDisposition,
};

/// Narrow stages still get a visible sliver.
const MIN_SEGMENT: f32 = 0.035;

#[derive(Clone, Copy, Debug, PartialEq)]
enum StageTime {
    Ran(u64),
    Reused,
    Skipped,
}

#[derive(Clone, Copy, Debug)]
struct Stage {
    label: &'static str,
    time: StageTime,
}

fn stages(run: &AtlasRunReceiptV1) -> Vec<Stage> {
    let analysis_reused = matches!(
        run.reuse.analysis,
        AtlasWorkDisposition::ReusedResident | AtlasWorkDisposition::ReusedDurable
    );
    let analysis = |count: AtlasCapabilityCount| match (count.state, count.count) {
        (AtlasCapabilityState::Produced, Some(micros)) if micros > 0 => StageTime::Ran(micros),
        _ if analysis_reused => StageTime::Reused,
        _ => StageTime::Skipped,
    };
    let timings = &run.timings;
    let mut stages = vec![
        Stage {
            label: "Structure",
            time: analysis(timings.chunker_micros),
        },
        Stage {
            label: "Entities",
            time: analysis(timings.dynamic_ner_micros),
        },
        Stage {
            label: "NLI load",
            time: analysis(timings.nli_load_micros),
        },
        Stage {
            label: "Relations",
            time: analysis(timings.nli_adjudication_micros),
        },
        Stage {
            label: "Compile",
            time: StageTime::Ran(timings.compiler_micros),
        },
        Stage {
            label: "Publish",
            time: StageTime::Ran(timings.publisher_micros),
        },
    ];
    let accounted: u64 = stages
        .iter()
        .map(|stage| match stage.time {
            StageTime::Ran(micros) => micros,
            _ => 0,
        })
        .sum();
    let other = timings.total_micros.saturating_sub(accounted);
    // Only name the remainder when it is large enough to matter.
    if other * 20 > timings.total_micros {
        stages.push(Stage {
            label: "Other",
            time: StageTime::Ran(other),
        });
    }
    stages
}

/// Each ran stage's share of the bar, with a floor so short stages stay
/// visible, renormalized to sum to one.
fn shares(stages: &[Stage]) -> Vec<f32> {
    let total: u64 = stages
        .iter()
        .map(|stage| match stage.time {
            StageTime::Ran(micros) => micros,
            _ => 0,
        })
        .sum();
    let raw: Vec<f32> = stages
        .iter()
        .map(|stage| match stage.time {
            StageTime::Ran(micros) if total > 0 => (micros as f32 / total as f32).max(MIN_SEGMENT),
            StageTime::Ran(_) => MIN_SEGMENT,
            _ => 0.0,
        })
        .collect();
    let sum: f32 = raw.iter().sum();
    raw.iter()
        .map(|share| if sum > 0.0 { share / sum } else { 0.0 })
        .collect()
}

pub(super) fn render_last_run(control: &AtlasControlSnapshot) -> impl IntoElement {
    let Some(run) = control.last_run.as_ref() else {
        return div()
            .mt_5()
            .child(kicker("LAST RUN", TEXT_MUTED))
            .child(
                div()
                    .mt_3()
                    .p_4()
                    .rounded_lg()
                    .border_1()
                    .border_color(rgb(BORDER))
                    .bg(rgb(CARD_BG))
                    .text_sm()
                    .text_color(rgb(TEXT_MUTED))
                    .child("No run yet for this workspace. Run the pipeline to see where the time goes."),
            )
            .into_any_element();
    };
    let stages = stages(run);
    let shares = shares(&stages);
    let reused: Vec<&'static str> = stages
        .iter()
        .filter(|stage| stage.time == StageTime::Reused)
        .map(|stage| stage.label)
        .collect();

    let mut bar = div().mt_3().w_full().h(px(12.)).flex().gap(px(2.));
    for (stage, share) in stages.iter().zip(&shares) {
        if *share > 0.0 {
            bar = bar.child(
                div()
                    .h_full()
                    .w(relative(*share))
                    .rounded_sm()
                    .bg(rgb(READY)),
            );
        } else if stage.time == StageTime::Reused {
            bar = bar.child(
                div()
                    .h_full()
                    .w(px(10.))
                    .flex_shrink_0()
                    .rounded_sm()
                    .border_1()
                    .border_color(rgb(WAITING)),
            );
        }
    }

    let mut legend = div().mt_3().flex().flex_wrap().gap_x_5().gap_y_2();
    for stage in &stages {
        let (value, tone) = match stage.time {
            StageTime::Ran(micros) => (format_duration(micros), TEXT),
            StageTime::Reused => ("reused".to_owned(), TEXT_MUTED),
            StageTime::Skipped => ("did not run".to_owned(), TEXT_MUTED),
        };
        legend = legend.child(
            div()
                .flex()
                .items_center()
                .gap_2()
                .text_sm()
                .child(
                    div()
                        .size(px(8.))
                        .rounded_sm()
                        .when(matches!(stage.time, StageTime::Ran(_)), |dot| {
                            dot.bg(rgb(READY))
                        })
                        .when(!matches!(stage.time, StageTime::Ran(_)), |dot| {
                            dot.border_1().border_color(rgb(WAITING))
                        }),
                )
                .child(div().text_color(rgb(TEXT_MUTED)).child(stage.label))
                .child(div().text_color(rgb(tone)).child(value)),
        );
    }

    let resources = &run.resources;
    let mut outputs = div().mt_4().flex().flex_wrap().gap_3();
    for (value, label) in [
        (Some(resources.canonical_entities), "entities"),
        (capability(resources.analysis_mentions), "mentions"),
        (capability(resources.nli_candidates), "relations checked"),
        (Some(resources.graph_nodes), "nodes"),
        (Some(resources.graph_edges), "edges"),
        (Some(run.graph_reviews.proposed_edges), "proposed edges"),
    ] {
        if let Some(value) = value {
            outputs = outputs.child(output(value, label));
        }
    }

    let summary = if reused.is_empty() {
        format!("{} total", format_duration(run.timings.total_micros))
    } else {
        format!(
            "{} total · analysis reused from the resident models",
            format_duration(run.timings.total_micros)
        )
    };
    div()
        .mt_5()
        .child(
            div()
                .flex()
                .items_baseline()
                .gap_3()
                .child(kicker("LAST RUN", TEXT_MUTED))
                .child(
                    div()
                        .text_sm()
                        .text_color(rgb(TEXT_MUTED))
                        .child(summary),
                ),
        )
        .child(
            div()
                .mt_3()
                .p_4()
                .rounded_lg()
                .border_1()
                .border_color(rgb(BORDER))
                .bg(rgb(CARD_BG))
                .child(bar)
                .child(legend)
                .child(outputs),
        )
        .into_any_element()
}

fn capability(count: AtlasCapabilityCount) -> Option<u64> {
    match count.state {
        AtlasCapabilityState::Produced => count.count,
        _ => None,
    }
}

fn output(value: u64, label: &'static str) -> impl IntoElement {
    div()
        .flex()
        .items_baseline()
        .gap_1()
        .px_3()
        .py_1()
        .rounded_md()
        .bg(rgb(0x1f2624))
        .child(
            div()
                .text_sm()
                .font_semibold()
                .text_color(rgb(TEXT))
                .child(group_thousands(value)),
        )
        .child(div().text_xs().text_color(rgb(TEXT_MUTED)).child(label))
}

pub(super) fn group_thousands(value: u64) -> String {
    let digits = value.to_string();
    let mut grouped = String::with_capacity(digits.len() + digits.len() / 3);
    for (index, digit) in digits.chars().enumerate() {
        if index > 0 && (digits.len() - index) % 3 == 0 {
            grouped.push(',');
        }
        grouped.push(digit);
    }
    grouped
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn shares_keep_short_stages_visible_and_sum_to_one() {
        let stages = [
            Stage {
                label: "a",
                time: StageTime::Ran(1),
            },
            Stage {
                label: "b",
                time: StageTime::Ran(1_000_000),
            },
            Stage {
                label: "c",
                time: StageTime::Reused,
            },
        ];
        let shares = shares(&stages);
        assert!(shares[0] > 0.02);
        assert_eq!(shares[2], 0.0);
        assert!((shares.iter().sum::<f32>() - 1.0).abs() < 1e-4);
    }

    #[test]
    fn thousands_are_grouped() {
        assert_eq!(group_thousands(3689), "3,689");
        assert_eq!(group_thousands(10_611), "10,611");
        assert_eq!(group_thousands(85), "85");
        assert_eq!(group_thousands(1_000_000), "1,000,000");
    }
}
