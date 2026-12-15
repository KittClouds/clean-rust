//! The review queue: every relation Phoenix proposed, with the sentence that
//! suggested it, the NLI verdict, and a one-click decision.
//!
//! Evidence comes first. A row reads as a question ("Is Ryan the same as
//! Quicksave?"), quotes the sentence it came from, and shows how sure the
//! checker was. Identity questions can be answered with a registry merge;
//! every decision is durable and nothing joins the graph until published.

use super::runtime::pill;
use super::timeline::group_thousands;
use super::{
    kicker, AtlasControlSnapshot, AtlasReviewSnapshot, PhoenixShell, ATTENTION, BLOCKED,
    BORDER, CARD_BG, READY, TEXT, TEXT_MUTED, WAITING,
};
use gpui::{div, prelude::*, px, relative, rgb, uniform_list, Context, Entity, IntoElement};
use gpui_component::button::{Button, ButtonVariants};
use gpui_component::{Disableable, Icon, Sizable, StyledExt};
use phoenix_app_core::{
    AtlasCandidateKind, AtlasDecisionAction, AtlasDecisionApplicability, AtlasNliVerdict,
    AtlasReviewCandidateState, AtlasReviewCandidateSummary, KernelCommand,
};
use std::sync::Arc;

const ROW_HEIGHT: f32 = 104.;

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub(in crate::shell) enum ReviewFilter {
    #[default]
    Open,
    Identity,
    Relations,
    Decided,
    Continuity,
}

impl ReviewFilter {
    const ALL: [Self; 5] = [Self::Open, Self::Identity, Self::Relations, Self::Decided, Self::Continuity];

    const fn label(self) -> &'static str {
        match self {
            Self::Open => "Waiting",
            Self::Identity => "Same entity?",
            Self::Relations => "Relations",
            Self::Decided => "Decided",
            Self::Continuity => "Continuity",
        }
    }

    fn matches(self, candidate: &AtlasReviewCandidateSummary) -> bool {
        let open = candidate.state == AtlasReviewCandidateState::Open;
        match self {
            Self::Open => open,
            Self::Identity => open && candidate.relation.is_identity(),
            Self::Relations => open && !candidate.relation.is_identity(),
            Self::Decided => !open,
            Self::Continuity => false,
        }
    }
}

/// Strongest supported evidence first, so the easy calls come up top.
fn rank(candidate: &AtlasReviewCandidateSummary) -> (u8, std::cmp::Reverse<u32>) {
    rank_key(candidate.verdict, candidate.confidence_millis)
}

fn rank_key(verdict: Option<AtlasNliVerdict>, confidence: u32) -> (u8, std::cmp::Reverse<u32>) {
    let order = match verdict {
        Some(AtlasNliVerdict::Supported) => 0,
        Some(AtlasNliVerdict::Unknown) | None => 1,
        Some(AtlasNliVerdict::Contradicted) => 2,
    };
    (order, std::cmp::Reverse(confidence))
}

pub(super) fn render(
    shell: &PhoenixShell,
    control: &AtlasControlSnapshot,
    review: Option<&AtlasReviewSnapshot>,
    cx: &mut Context<PhoenixShell>,
) -> gpui::AnyElement {
    let filter = shell.atlas_review_filter;
    let filters = review_filters(filter, review, cx);
    if filter == ReviewFilter::Continuity || review.is_none() {
        return div().size_full().min_h_0().flex().flex_col()
            .child(div().px_5().child(filters))
            .child(if filter == ReviewFilter::Continuity {
                super::continuity::render(shell, cx).into_any_element()
            } else {
                div().min_h_0().flex_1().child(empty_review(control)).into_any_element()
            })
            .into_any_element();
    }
    let review = review.expect("nonempty review");
    let mut visible: Vec<usize> = (0..review.candidates.len())
        .filter(|index| filter.matches(&review.candidates[*index]))
        .collect();
    visible.sort_by_key(|index| rank(&review.candidates[*index]));
    let visible: Arc<[usize]> = visible.into();
    let open = count(review, ReviewFilter::Open);
    let decided = count(review, ReviewFilter::Decided);

    let selected = shell.atlas_selected_candidate;
    let list_candidates = Arc::clone(&review.candidates);
    let list_order = Arc::clone(&visible);
    let list_shell = cx.entity().clone();
    let list = uniform_list(
        "atlas-review-candidates",
        list_order.len(),
        move |range, _, _| {
            range
                .map(|row| {
                    let candidate = &list_candidates[list_order[row]];
                    candidate_row(
                        row,
                        candidate,
                        selected == Some(candidate.candidate_id),
                        list_shell.clone(),
                    )
                })
                .collect::<Vec<_>>()
        },
    )
    .size_full();

    render_proposals(filters, list.into_any_element(), !visible.is_empty(), open, decided, filter, cx)
}

fn review_filters(
    filter: ReviewFilter, review: Option<&AtlasReviewSnapshot>, cx: &mut Context<PhoenixShell>,
) -> gpui::Div {
    let mut filters = div().mt_4().flex().flex_wrap().gap_2();
    for option in ReviewFilter::ALL {
        let selected = option == filter;
        filters = filters.child(
            div()
                .id(("atlas-review-filter", option as usize))
                .flex()
                .items_center()
                .gap_2()
                .px_3()
                .py_1()
                .rounded_full()
                .border_1()
                .cursor_pointer()
                .text_sm()
                .border_color(rgb(if selected { 0x2f6758 } else { BORDER }))
                .bg(rgb(if selected { 0x173b32 } else { CARD_BG }))
                .text_color(rgb(if selected { TEXT } else { TEXT_MUTED }))
                .hover(|chip| chip.text_color(rgb(TEXT)))
                .on_click(cx.listener(move |this, _, _, cx| {
                    this.atlas_review_filter = option;
                    cx.notify();
                }))
                .child(option.label())
                .children(review.filter(|_| option != ReviewFilter::Continuity).map(|review| {
                    div().text_xs().text_color(rgb(TEXT_MUTED))
                        .child(group_thousands(count(review, option) as u64))
                })),
        );
    }

    filters
}

fn render_proposals(
    filters: gpui::Div, list: gpui::AnyElement, has_visible: bool,
    open: usize, decided: usize, filter: ReviewFilter, cx: &mut Context<PhoenixShell>,
) -> gpui::AnyElement {
    div()
        .size_full()
        .min_w_0()
        .min_h_0()
        .flex()
        .flex_col()
        .p_5()
        .child(
            div()
                .flex()
                .items_start()
                .justify_between()
                .gap_4()
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .child(kicker("REVIEW", ATTENTION))
                        .child(
                            div()
                                .mt_1()
                                .text_2xl()
                                .font_semibold()
                                .text_color(rgb(TEXT))
                                .child(if open == 0 {
                                    "Nothing waiting".to_owned()
                                } else if open == 1 {
                                    "1 proposal waiting".to_owned()
                                } else {
                                    format!("{} proposals waiting", group_thousands(open as u64))
                                }),
                        )
                        .child(
                            div()
                                .mt_1()
                                .text_sm()
                                .text_color(rgb(TEXT_MUTED))
                                .child("Phoenix found these in the note. Nothing joins the graph until you decide and publish."),
                        ),
                )
                .child(
                    Button::new("publish-reviewed-decisions")
                        .label(if decided == 0 {
                            "Publish decisions".to_owned()
                        } else {
                            format!(
                                "Publish {} decision{}",
                                group_thousands(decided as u64),
                                if decided == 1 { "" } else { "s" }
                            )
                        })
                        .primary()
                        .disabled(decided == 0)
                        .on_click(cx.listener(|this, _, window, cx| {
                            this.dispatch_atlas_kernel_command(
                                KernelCommand::PublishReviewedDecisions,
                                "PUBLISHING REVIEWED DECISIONS",
                                window,
                                cx,
                            );
                        })),
                ),
        )
        .child(filters)
        .child(
            div()
                .mt_3()
                .min_h_0()
                .flex_1()
                .child(if !has_visible {
                    div()
                        .p_6()
                        .rounded_lg()
                        .border_1()
                        .border_color(rgb(BORDER))
                        .bg(rgb(CARD_BG))
                        .text_sm()
                        .text_color(rgb(TEXT_MUTED))
                        .child(match filter {
                            ReviewFilter::Decided => "No decisions yet.",
                            _ => "Nothing waiting here.",
                        })
                        .into_any_element()
                } else {
                    list
                }),
        )
        .child(
            div()
                .pt_2()
                .text_xs()
                .text_color(rgb(0x68736f))
                .child("Click a row to show its sentence in the note · A accept · R reject · D later · U undo · P publish"),
        )
        .into_any_element()
}

fn count(review: &AtlasReviewSnapshot, filter: ReviewFilter) -> usize {
    review
        .candidates
        .iter()
        .filter(|candidate| filter.matches(candidate))
        .count()
}

fn empty_review(control: &AtlasControlSnapshot) -> impl IntoElement {
    let cold = !control.analysis_runtime.ready;
    div()
        .size_full()
        .flex()
        .items_center()
        .justify_center()
        .p_6()
        .child(
            div()
                .max_w(px(560.))
                .p_6()
                .rounded_lg()
                .border_1()
                .border_color(rgb(BORDER))
                .bg(rgb(CARD_BG))
                .child(kicker("REVIEW", TEXT_MUTED))
                .child(
                    div()
                        .mt_2()
                        .text_lg()
                        .font_semibold()
                        .text_color(rgb(TEXT))
                        .child("No proposals for this note yet"),
                )
                .child(
                    div()
                        .mt_2()
                        .text_sm()
                        .text_color(rgb(TEXT_MUTED))
                        .child(if cold {
                            "Warm the models on the Overview, then run the pipeline. Phoenix will list every relation it proposes here, with the sentence it came from."
                        } else {
                            "Run the pipeline on this note. Phoenix will list every relation it proposes here, with the sentence it came from."
                        }),
                ),
        )
}

fn question(candidate: &AtlasReviewCandidateSummary) -> String {
    let (left, right) = (&candidate.left_label, &candidate.right_label);
    match candidate.relation {
        AtlasCandidateKind::SameSurface | AtlasCandidateKind::Alias => {
            format!("Is {left} the same as {right}?")
        }
        AtlasCandidateKind::Coreference => format!("Does {right} refer to {left}?"),
        AtlasCandidateKind::Related => format!("{left} and {right} are related"),
    }
}

const fn kind_label(kind: AtlasCandidateKind) -> &'static str {
    match kind {
        AtlasCandidateKind::SameSurface => "Same name",
        AtlasCandidateKind::Alias => "Alias",
        AtlasCandidateKind::Coreference => "Reference",
        AtlasCandidateKind::Related => "Relation",
    }
}

fn verdict(candidate: &AtlasReviewCandidateSummary) -> (&'static str, u32) {
    match candidate.verdict {
        Some(AtlasNliVerdict::Supported) => ("Text supports it", READY),
        Some(AtlasNliVerdict::Contradicted) => ("Text contradicts it", BLOCKED),
        Some(AtlasNliVerdict::Unknown) => ("Text is unclear", ATTENTION),
        None => ("Not checked", WAITING),
    }
}

fn decided_label(candidate: &AtlasReviewCandidateSummary) -> Option<(&'static str, u32)> {
    let identity = candidate.relation.is_identity();
    let label = match candidate.state {
        AtlasReviewCandidateState::Open => return None,
        AtlasReviewCandidateState::Accepted if identity => ("Same entity", READY),
        AtlasReviewCandidateState::Accepted => ("Accepted", READY),
        AtlasReviewCandidateState::Rejected if identity => ("Kept apart", BLOCKED),
        AtlasReviewCandidateState::Rejected => ("Rejected", BLOCKED),
        AtlasReviewCandidateState::Deferred => ("Later", WAITING),
    };
    Some(match candidate.applicability {
        AtlasDecisionApplicability::Superseded => ("Superseded", ATTENTION),
        _ => label,
    })
}

fn candidate_row(
    row: usize,
    candidate: &AtlasReviewCandidateSummary,
    selected: bool,
    shell: Entity<PhoenixShell>,
) -> impl IntoElement {
    let candidate_id = candidate.candidate_id;
    let select_shell = shell.clone();
    let (verdict_label, verdict_tone) = verdict(candidate);
    let confidence = candidate.confidence_millis.min(1_000) as f32 / 1_000.;
    let evidence = candidate.premise.trim().replace(['\n', '\r'], " ");
    div()
        .id(("atlas-review-row", row))
        .w_full()
        .h(px(ROW_HEIGHT))
        .pb_2()
        .child(
            div()
                .id(("atlas-review-card", row))
                .size_full()
                .flex()
                .items_center()
                .gap_4()
                .px_4()
                .rounded_lg()
                .border_1()
                .border_color(rgb(if selected { 0x438a76 } else { BORDER }))
                .bg(rgb(if selected { 0x173029 } else { CARD_BG }))
                .cursor_pointer()
                .hover(|row| row.bg(rgb(0x1c2522)))
                .on_click(move |_, window, cx| {
                    select_shell.update(cx, |this, cx| {
                        this.select_atlas_candidate(candidate_id, window, cx);
                    });
                })
                .child(
                    div()
                        .size(px(30.))
                        .flex_shrink_0()
                        .rounded_md()
                        .flex()
                        .items_center()
                        .justify_center()
                        .bg(rgb(0x222a27))
                        .child(
                            Icon::empty()
                                .path(if candidate.relation.is_identity() {
                                    "icons/user.svg"
                                } else {
                                    "icons/atlas-graph.svg"
                                })
                                .size(px(16.))
                                .text_color(rgb(TEXT_MUTED)),
                        ),
                )
                .child(
                    div()
                        .flex_1()
                        .min_w_0()
                        .flex()
                        .flex_col()
                        .gap_1()
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .gap_2()
                                .child(
                                    div()
                                        .min_w_0()
                                        .truncate()
                                        .font_semibold()
                                        .text_color(rgb(TEXT))
                                        .child(question(candidate)),
                                )
                                .child(
                                    div()
                                        .flex_shrink_0()
                                        .text_xs()
                                        .text_color(rgb(TEXT_MUTED))
                                        .child(kind_label(candidate.relation)),
                                ),
                        )
                        .child(
                            div()
                                .truncate()
                                .text_sm()
                                .italic()
                                .text_color(rgb(0xaab5b1))
                                .child(format!("“{evidence}”")),
                        )
                        .child(
                            div()
                                .flex()
                                .items_center()
                                .gap_2()
                                .text_xs()
                                .child(
                                    div()
                                        .w(px(64.))
                                        .h(px(4.))
                                        .rounded_full()
                                        .bg(rgb(0x2a3230))
                                        .child(
                                            div()
                                                .h_full()
                                                .w(relative(confidence))
                                                .rounded_full()
                                                .bg(rgb(verdict_tone)),
                                        ),
                                )
                                .child(
                                    div()
                                        .text_color(rgb(verdict_tone))
                                        .child(verdict_label),
                                )
                                .when(candidate.verdict.is_some(), |line| {
                                    line.child(div().text_color(rgb(TEXT_MUTED)).child(format!(
                                        "{:.0}% sure",
                                        confidence * 100.
                                    )))
                                }),
                        ),
                )
                .child(actions(row, candidate, shell)),
        )
}

fn actions(
    row: usize,
    candidate: &AtlasReviewCandidateSummary,
    shell: Entity<PhoenixShell>,
) -> impl IntoElement {
    let candidate_id = candidate.candidate_id;
    let head = candidate.expected_receipt_id;
    let decide = |id: &'static str, label: &'static str, action: AtlasDecisionAction| {
        let shell = shell.clone();
        Button::new((id, row))
            .label(label)
            .small()
            .ghost()
            .on_click(move |_, window, cx| {
                cx.stop_propagation();
                shell.update(cx, |this, cx| {
                    this.dispatch_review_action(candidate_id, head, action, window, cx);
                });
            })
    };
    let mut buttons = div().flex_shrink_0().flex().items_center().gap_1();
    if let Some((label, tone)) = decided_label(candidate) {
        return buttons
            .child(pill(label, tone))
            .child(
                decide("undo-review-action", "Undo", AtlasDecisionAction::Undo)
                    .disabled(head.is_none()),
            );
    }
    if candidate.relation.is_identity() {
        let (kept, absorbed) = (candidate.left_entity_id, candidate.right_entity_id);
        let kept_label = Arc::clone(&candidate.left_label);
        let absorbed_label = Arc::clone(&candidate.right_label);
        let merge_shell = shell.clone();
        buttons = buttons
            .child(decide(
                "accept-review",
                "Same entity",
                AtlasDecisionAction::Accept,
            ))
            .child(decide("reject-review", "Keep apart", AtlasDecisionAction::Reject))
            .child(
                Button::new(("merge-review", row))
                    .label("Merge")
                    .small()
                    .primary()
                    .on_click(move |_, window, cx| {
                        cx.stop_propagation();
                        merge_shell.update(cx, |this, cx| {
                            this.merge_review_entities(
                                kept,
                                absorbed,
                                &kept_label,
                                &absorbed_label,
                                window,
                                cx,
                            );
                        });
                    }),
            );
    } else {
        buttons = buttons
            .child(decide("accept-review", "Accept", AtlasDecisionAction::Accept))
            .child(decide("reject-review", "Reject", AtlasDecisionAction::Reject));
    }
    buttons
}

impl PhoenixShell {
    /// Folds `absorbed` into `kept` in the registry, the same fold the entity
    /// editor's "Also known as" field performs. The graph picks it up on the
    /// next run.
    fn merge_review_entities(
        &mut self,
        kept: u64,
        absorbed: u64,
        kept_label: &str,
        absorbed_label: &str,
        _window: &mut gpui::Window,
        cx: &mut Context<Self>,
    ) {
        self.status = match self
            .kernel
            .execute(KernelCommand::MergeRegistryEntities { kept, absorbed })
        {
            Ok(_) => format!(
                "MERGED {absorbed_label} INTO {kept_label} / RUN THE PIPELINE TO REBUILD"
            )
            .to_uppercase()
            .into(),
            Err(error) => format!("REGISTRY MERGE BLOCKED / {error}").into(),
        };
        cx.notify();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn supported_evidence_ranks_first_then_by_confidence() {
        let key = rank_key;
        assert!(key(Some(AtlasNliVerdict::Supported), 400) < key(None, 990));
        assert!(key(Some(AtlasNliVerdict::Supported), 900) < key(Some(AtlasNliVerdict::Supported), 400));
        assert!(key(Some(AtlasNliVerdict::Unknown), 10) < key(Some(AtlasNliVerdict::Contradicted), 990));
    }

    #[test]
    fn filters_split_waiting_work_by_kind() {
        assert_eq!(ReviewFilter::ALL.len(), 5);
        assert!(ReviewFilter::ALL.contains(&ReviewFilter::Continuity));
        assert!(AtlasCandidateKind::Alias.is_identity());
        assert!(!AtlasCandidateKind::Related.is_identity());
    }
}
