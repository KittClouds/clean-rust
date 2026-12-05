use super::{Atom, Facet, Predicate, QuestionFinding, Side, TraceSpan, documentary};
use crate::{
    markdown::{contains_phrase, heading},
    valid_atom,
};

pub(super) fn subject(question: &str, texts: [&str; 2]) -> Option<String> {
    let is_name = |part: &str| {
        part.chars().next().is_some_and(char::is_uppercase)
            && !matches!(
                part,
                "What"
                    | "Which"
                    | "Who"
                    | "When"
                    | "How"
                    | "Did"
                    | "Does"
                    | "Has"
                    | "Is"
                    | "Was"
                    | "Were"
                    | "Can"
                    | "The"
                    | "Before"
                    | "After"
                    | "Between"
                    | "And"
            )
    };
    let mut runs = Vec::new();
    let mut name = String::new();
    for part in question.split_whitespace().chain([""]) {
        let part = part
            .trim_matches(|c: char| !(c.is_alphanumeric() || "-_./".contains(c)))
            .trim_end_matches('.');
        if is_name(part) {
            if !name.is_empty() {
                name.push(' ');
            }
            name.push_str(part);
        } else if !name.is_empty() {
            runs.push(std::mem::take(&mut name));
        }
    }
    runs.retain(|name| valid_atom(name) && texts.iter().all(|text| contains_phrase(text, name)));
    runs.sort_by_cached_key(|name| {
        let in_titles = texts
            .iter()
            .filter(|text| {
                text.lines()
                    .take(15)
                    .filter_map(|line| heading(line.trim()))
                    .any(|(_, title)| contains_phrase(title, name))
            })
            .count();
        (
            std::cmp::Reverse(in_titles),
            std::cmp::Reverse(name.split_whitespace().count()),
        )
    });
    runs.into_iter().next()
}

pub(super) fn has(question: &str, keys: &[&str]) -> bool {
    keys.iter().any(|key| contains_phrase(question, key))
}

pub(super) fn asks_authority(question: &str) -> bool {
    has(
        question,
        &[
            "authority",
            "governs",
            "governing",
            "authorized",
            "authorised",
            "current",
            "effective",
            "deployment",
            "deployed",
            "promotion",
            "in force",
            "operative",
            "takes effect",
            "who approved",
        ],
    )
}

pub(super) fn broad(question: &str) -> bool {
    has(
        question,
        &[
            "changed",
            "change",
            "different",
            "difference",
            "scope",
            "limits",
            "limitations",
            "unchanged",
            "remained",
            "before and after",
            "what do the records establish",
        ],
    )
}

struct Dimension {
    facet: Facet,
    key: &'static str,
    label: &'static str,
    cues: &'static [&'static str],
    anchors: &'static [Predicate],
}

const DIMENSIONS: &[Dimension] = &[
    Dimension {
        facet: Facet::Implementation,
        key: "IMPLEMENTATION",
        label: "Implementation",
        cues: &["implementation", "producer", "capability", "implemented"],
        anchors: &[Predicate::FirstProducer, Predicate::ProducerPath],
    },
    Dimension {
        facet: Facet::DatasetReadiness,
        key: "DATASET_READINESS",
        label: "Dataset readiness",
        cues: &[
            "dataset",
            "census",
            "readiness",
            "data collection",
            "launch gate",
        ],
        anchors: &[Predicate::DatasetGate, Predicate::FutureCapture],
    },
    Dimension {
        facet: Facet::Prerequisites,
        key: "PREREQUISITES",
        label: "Prerequisite readiness",
        cues: &[
            "prerequisites",
            "prerequisite",
            "model contract",
            "artifact",
            "trainer",
        ],
        anchors: &[
            Predicate::PromotionPrerequisites,
            Predicate::ModelContract,
            Predicate::IsolatedTrainer,
        ],
    },
    Dimension {
        facet: Facet::Integration,
        key: "INTEGRATION",
        label: "Integration and workload scope",
        cues: &["integration", "workspace", "workload", "CPU inference"],
        anchors: &[
            Predicate::IntegrationBoundary,
            Predicate::Adoption,
            Predicate::WorkloadScope,
        ],
    },
    Dimension {
        facet: Facet::Construction,
        key: "CONSTRUCTION",
        label: "Construction disposition",
        cues: &["construction", "build", "curated", "bank status"],
        anchors: &[Predicate::ConstructionDisposition],
    },
    Dimension {
        facet: Facet::QualificationLimits,
        key: "QUALIFICATION_LIMITS",
        label: "Qualification limits",
        cues: &[
            "qualification",
            "confirmation",
            "support threshold",
            "independent verification",
        ],
        anchors: &[Predicate::ConstructionVisibility, Predicate::SupportQuota],
    },
];

pub(super) struct Selection {
    pub facet: Facet,
    pub key: &'static str,
    pub label: &'static str,
    pub reasons: Vec<&'static str>,
}

pub(super) fn discover(
    question: &str,
    atoms: &[Atom],
    spans: &[TraceSpan],
    manual: Option<&[Facet]>,
) -> Vec<Selection> {
    DIMENSIONS
        .iter()
        .filter_map(|dimension| {
            if let Some(manual) = manual {
                return manual.contains(&dimension.facet).then_some(Selection {
                    facet: dimension.facet,
                    key: dimension.key,
                    label: dimension.label,
                    reasons: vec!["caller_selected"],
                });
            }
            let mut candidates = atoms
                .iter()
                .filter(|a| dimension.anchors.contains(&a.predicate))
                .peekable();
            let anchored = candidates.peek().is_some();
            let explicit = has(question, dimension.cues);
            let heading_matches = spans.iter().any(|span| {
                span.reason == "section_heading"
                    && span
                        .evidence
                        .snippet
                        .as_deref()
                        .is_some_and(|line| has(line, dimension.cues))
            });
            if !anchored || !(explicit || broad(question) || heading_matches) {
                return None;
            }
            let changed = candidates.any(|atom| {
                atom.side == Side::After
                    && !atoms.iter().any(|old| {
                        old.side == Side::Before
                            && old.predicate == atom.predicate
                            && old.arguments == atom.arguments
                    })
            });
            let mut reasons = vec!["typed_source_assertion"];
            if explicit {
                reasons.push("question_terms");
            }
            if heading_matches {
                reasons.push("document_heading");
            }
            if changed {
                reasons.push("revision_delta");
            }
            Some(Selection {
                facet: dimension.facet,
                key: dimension.key,
                label: dimension.label,
                reasons,
            })
        })
        .collect()
}

pub(super) fn qualify(
    finding: &mut QuestionFinding,
    facet: Facet,
    atoms: &[Atom],
    records: &[documentary::Record],
) {
    let predicates: &[Predicate] = match facet {
        Facet::Implementation | Facet::DatasetReadiness => &[
            Predicate::FutureCapture,
            Predicate::DatasetGate,
            Predicate::RewardGate,
            Predicate::CandidateProjection,
            Predicate::PreferenceAuthority,
            Predicate::NoBackfill,
        ],
        Facet::Integration | Facet::Prerequisites => &[
            Predicate::WorkloadExclusion,
            Predicate::IntegrationBoundary,
            Predicate::FutureCandidate,
        ],
        Facet::Construction | Facet::QualificationLimits => &[
            Predicate::ConstructionVisibility,
            Predicate::VerificationAttribution,
            Predicate::CountedCapacity,
            Predicate::ActionSupport,
            Predicate::SupportQuota,
        ],
    };
    finding.adverse_evidence_refs.extend(
        atoms
            .iter()
            .filter(|a| predicates.contains(&a.predicate))
            .map(|a| a.evidence_span_id),
    );
    if matches!(facet, Facet::Construction | Facet::QualificationLimits) {
        finding.documentary_refs.extend(
            records
                .iter()
                .filter(|record| {
                    matches!(
                        record.kind,
                        documentary::Kind::Quota | documentary::Kind::FutureConfirmation
                    )
                })
                .map(|record| record.id),
        );
        finding.adverse_evidence_refs.extend(
            finding
                .documentary_refs
                .iter()
                .map(|id| records[*id].evidence_span_id),
        );
    }
    if facet == Facet::QualificationLimits && finding.outcome == "BOUNDED_BY_SOURCE" {
        let mut quotas = records
            .iter()
            .filter(|r| r.kind == documentary::Kind::Quota)
            .filter_map(documentary::Record::minimum_family_count);
        if let Some(first) = quotas.next()
            && quotas.all(|count| count == first)
        {
            finding.statement.push_str(&format!(
                " The documented minimum is {first} families as a construction quota. Statistical power is outside that quota's scope."
            ));
        }
        if let Some(confirmation) = records
            .iter()
            .find(|r| r.kind == documentary::Kind::FutureConfirmation)
        {
            finding.statement.push_str(&format!(
                " Future confirmation requires {}.",
                confirmation.value
            ));
        }
        if let Some(cells) = atoms
            .iter()
            .find(|a| a.side == Side::After && a.predicate == Predicate::CountedCapacity)
            && let Some((_, count)) = cells
                .arguments
                .iter()
                .find(|(key, _)| *key == "below_minimum_cells")
        {
            finding.statement.push_str(&format!(
                " The report identifies {count} cells below the minimum."
            ));
        }
    }
}
