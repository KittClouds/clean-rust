use crate::pack_eval::AtlasPacket;
use crate::runner::QueryCase;
use crate::track2_metrics::{bpref, calculate_agreement, ndcg, rate};
use anyhow::{ensure, Result};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, Deserialize)]
pub struct Track2Bundle {
    pub schema: String,
    pub packet: AtlasPacket,
    pub pooling_contract: PoolingContract,
    pub pool_members: Vec<Track2PoolMember>,
    pub judgments: Vec<Track2Judgment>,
    pub constructor_agent_id: String,
    pub annotator_a_agent_id: String,
    pub annotator_b_agent_id: String,
    pub adjudicator_agent_id: String,
    pub constructor_model_runtime: String,
    pub distinct_task_contexts: bool,
    pub annotations_frozen_before_outcome_disclosure: bool,
    pub construction_prompt_sha256: String,
    pub rubric_sha256: String,
    pub annotation_prompt_sha256: String,
    pub adjudication_prompt_sha256: String,
    pub randomization_contract_sha256: String,
    pub annotator_a_input_packet_sha256: String,
    pub annotator_b_input_packet_sha256: String,
    pub adjudicator_input_packet_sha256: String,
    pub annotator_a_model_runtime: String,
    pub annotator_b_model_runtime: String,
    pub adjudicator_model_runtime: String,
    pub role_isolation_receipt_sha256: String,
    pub adjudication_receipt_sha256: String,
}

#[derive(Clone, Debug, Deserialize)]
pub struct PoolingContract {
    pub version: String,
    pub top_k: usize,
    pub primary_depth: usize,
    pub freshly_constructed: bool,
    pub disjoint_from_gen00: bool,
    pub disjoint_from_track1: bool,
    pub frozen_before_outcome_disclosure: bool,
    pub candidate_sources: Vec<String>,
    pub annotation_budget_applied: bool,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Track2PoolMember {
    pub query_id: String,
    pub passage_id: u64,
    pub sources: Vec<String>,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
pub struct Span {
    pub start_byte: usize,
    pub end_byte: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize, PartialEq)]
pub struct CandidateLabel {
    pub relevance_grade: u8,
    pub outcome_insufficient: bool,
    pub ambiguous: bool,
    pub requires_attachment: bool,
    pub temporal_validity: String,
    pub spans: Vec<Span>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct Track2Judgment {
    pub query_id: String,
    pub passage_id: u64,
    pub annotator_a: AiAnnotation,
    pub annotator_b: AiAnnotation,
    pub adjudication: Option<AiAdjudication>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct AiAnnotation {
    /// `LABELED`, `REFUSED`, `MALFORMED`, or `UNJUDGED`.
    pub status: String,
    pub label: Option<CandidateLabel>,
    pub confidence: Option<f64>,
    pub uncertainty: String,
    pub raw_response: String,
    pub raw_response_sha256: String,
}

#[derive(Clone, Debug, Deserialize)]
pub struct AiAdjudication {
    /// `RESOLVED` or `UNRESOLVED`; agreement cases have no adjudication record.
    pub outcome: String,
    pub label: Option<CandidateLabel>,
    pub confidence: Option<f64>,
    pub uncertainty: String,
    pub raw_response: String,
    pub raw_response_sha256: String,
}

#[derive(Clone, Debug, Serialize)]
pub struct ConfusionMatrix {
    pub facet: String,
    pub categories: Vec<String>,
    pub cells: Vec<Vec<usize>>,
    pub n: usize,
    pub cohen_kappa: Option<f64>,
}

#[derive(Clone, Debug, Serialize)]
pub struct AiExploratoryRankingMetrics {
    pub judged_pool_items: usize,
    pub unjudged_returned_at_10: usize,
    pub unjudged_returned_at_24: usize,
    pub unjudged_rate_at_10: f64,
    pub unjudged_rate_at_24: f64,
    pub n_packed_unjudged: usize,
    pub unresolved_judgments_in_returned_menu: usize,
    pub bpref_judged_only: Option<f64>,
    pub ndcg10_pessimistic: Option<f64>,
    pub ndcg10_optimistic: Option<f64>,
    pub ndcg24_pessimistic: Option<f64>,
    pub ndcg24_optimistic: Option<f64>,
}

#[derive(Clone, Debug, Serialize)]
pub struct Track2AiExploratoryQualification {
    pub packet_id: String,
    pub slot_count: usize,
    pub family_count: usize,
    pub classification: &'static str,
    pub adjudication_is_human_validated: bool,
    pub constructor_agent_id: String,
    pub annotator_a_agent_id: String,
    pub annotator_b_agent_id: String,
    pub adjudicator_agent_id: String,
    pub distinct_task_contexts: bool,
    pub access_boundary_classification: &'static str,
    pub role_isolation_receipt_sha256: String,
    pub construction_prompt_sha256: String,
    pub rubric_sha256: String,
    pub annotation_prompt_sha256: String,
    pub adjudication_prompt_sha256: String,
    pub randomization_contract_sha256: String,
    pub annotator_a_input_packet_sha256: String,
    pub annotator_b_input_packet_sha256: String,
    pub adjudicator_input_packet_sha256: String,
    pub pooling_contract_version: String,
    pub pool_top_k: usize,
    pub pooling_frozen_before_outcome_disclosure: bool,
    pub pool_source_coverage: Vec<String>,
    pub pooled_candidate_count: usize,
    pub unique_pooled_passage_count: usize,
    pub unjudged_slot_count: usize,
    pub unresolved_judgment_count: usize,
    pub disagreement_count: usize,
    pub adjudication_resolved_count: usize,
    pub annotation_refusal_count: usize,
    pub annotation_malformed_count: usize,
    pub annotation_unjudged_count: usize,
    pub adjudication_unresolved_count: usize,
    pub adjudication_refusal_count: usize,
    pub adjudication_malformed_count: usize,
    pub relevance_grade_kappa: Option<f64>,
    pub mean_span_iou: Option<f64>,
    pub facet_agreement: Vec<ConfusionMatrix>,
    pub agreement_is_diagnostic_only: bool,
    pub uncertainty_annotation_count: usize,
    pub adjudication_receipt_sha256: String,
}

pub fn qualify_and_annotate(
    bundle: &Track2Bundle,
    cases: &mut [QueryCase],
) -> Result<Track2AiExploratoryQualification> {
    validate_bundle(bundle)?;
    let (facet_agreement, span_iou) = calculate_agreement(bundle)?;
    let relevance_kappa = facet_agreement
        .iter()
        .find(|x| x.facet == "relevance_grade")
        .and_then(|x| x.cohen_kappa);
    let judgment_map: BTreeMap<(String, u64), Option<CandidateLabel>> = bundle
        .judgments
        .iter()
        .map(|j| ((j.query_id.clone(), j.passage_id), resolved_label(j)))
        .collect();
    let mut pool_by_query = BTreeMap::<String, BTreeSet<u64>>::new();
    let mut pool_sources = BTreeSet::new();
    for m in &bundle.pool_members {
        pool_by_query
            .entry(m.query_id.clone())
            .or_default()
            .insert(m.passage_id);
        pool_sources.extend(m.sources.iter().cloned());
    }
    for case in cases.iter_mut() {
        let pool = pool_by_query
            .get(&case.query_id)
            .cloned()
            .unwrap_or_default();
        let mut unjudged10 = 0usize;
        let mut unjudged24 = 0usize;
        let mut unresolved = 0usize;
        for (i, id) in case.returned_menu_ids.iter().take(24).enumerate() {
            if !pool.contains(id) || !judgment_map.contains_key(&(case.query_id.clone(), *id)) {
                if i < 10 {
                    unjudged10 += 1;
                }
                unjudged24 += 1;
            } else if judgment_map[&(case.query_id.clone(), *id)].is_none() {
                unresolved += 1;
                if i < 10 {
                    unjudged10 += 1;
                }
                unjudged24 += 1;
            }
        }
        let judged_pool_items = pool
            .iter()
            .filter(|id| {
                judgment_map
                    .get(&(case.query_id.clone(), **id))
                    .is_some_and(Option::is_some)
            })
            .count();
        let ranked = &case.returned_menu_ids;
        let mut eval_universe = pool.clone();
        eval_universe.extend(ranked.iter().copied());
        let grades = |unjudged_grade: u8| -> BTreeMap<u64, u8> {
            eval_universe
                .iter()
                .map(|id| {
                    let grade = judgment_map
                        .get(&(case.query_id.clone(), *id))
                        .and_then(|x| x.as_ref())
                        .map_or(unjudged_grade, |label| label.relevance_grade);
                    (*id, grade)
                })
                .collect()
        };
        let low = grades(0);
        let high = grades(2);
        case.ai_exploratory_ranking = Some(AiExploratoryRankingMetrics {
            judged_pool_items,
            unjudged_returned_at_10: unjudged10,
            unjudged_returned_at_24: unjudged24,
            unjudged_rate_at_10: rate(unjudged10, ranked.len().min(10)),
            unjudged_rate_at_24: rate(unjudged24, ranked.len().min(24)),
            n_packed_unjudged: case
                .packed_passage_ids
                .iter()
                .filter(|id| {
                    !judgment_map
                        .get(&(case.query_id.clone(), **id))
                        .is_some_and(Option::is_some)
                })
                .count(),
            unresolved_judgments_in_returned_menu: unresolved,
            bpref_judged_only: bpref(ranked, &judgment_map, &case.query_id),
            ndcg10_pessimistic: ndcg(ranked, &eval_universe, &low, 10),
            ndcg10_optimistic: ndcg(ranked, &eval_universe, &high, 10),
            ndcg24_pessimistic: ndcg(ranked, &eval_universe, &low, 24),
            ndcg24_optimistic: ndcg(ranked, &eval_universe, &high, 24),
        });
    }

    let unresolved_judgment_count = bundle
        .judgments
        .iter()
        .filter(|j| resolved_label(j).is_none())
        .count();
    let unjudged_slot_count = pool_by_query.values().map(BTreeSet::len).sum::<usize>()
        - judgment_map.values().filter(|x| x.is_some()).count();
    let unique_pooled_passage_count = bundle
        .pool_members
        .iter()
        .map(|m| m.passage_id)
        .collect::<BTreeSet<_>>()
        .len();
    Ok(Track2AiExploratoryQualification {
        packet_id: bundle.packet.packet_id.clone(),
        slot_count: bundle.packet.queries.len(),
        family_count: bundle
            .packet
            .queries
            .iter()
            .map(|q| q.family_id.as_str())
            .collect::<BTreeSet<_>>()
            .len(),
        classification: "AI_ADJUDICATED_EXPLORATORY_NOT_HUMAN_VALIDATED",
        adjudication_is_human_validated: false,
        constructor_agent_id: bundle.constructor_agent_id.clone(),
        annotator_a_agent_id: bundle.annotator_a_agent_id.clone(),
        annotator_b_agent_id: bundle.annotator_b_agent_id.clone(),
        adjudicator_agent_id: bundle.adjudicator_agent_id.clone(),
        distinct_task_contexts: bundle.distinct_task_contexts,
        access_boundary_classification: "TASK_CONTEXT_PROCESS_ISOLATION_ONLY",
        role_isolation_receipt_sha256: bundle.role_isolation_receipt_sha256.clone(),
        construction_prompt_sha256: bundle.construction_prompt_sha256.clone(),
        rubric_sha256: bundle.rubric_sha256.clone(),
        annotation_prompt_sha256: bundle.annotation_prompt_sha256.clone(),
        adjudication_prompt_sha256: bundle.adjudication_prompt_sha256.clone(),
        randomization_contract_sha256: bundle.randomization_contract_sha256.clone(),
        annotator_a_input_packet_sha256: bundle.annotator_a_input_packet_sha256.clone(),
        annotator_b_input_packet_sha256: bundle.annotator_b_input_packet_sha256.clone(),
        adjudicator_input_packet_sha256: bundle.adjudicator_input_packet_sha256.clone(),
        pooling_contract_version: bundle.pooling_contract.version.clone(),
        pool_top_k: bundle.pooling_contract.top_k,
        pooling_frozen_before_outcome_disclosure: bundle
            .pooling_contract
            .frozen_before_outcome_disclosure,
        pool_source_coverage: pool_sources.into_iter().collect(),
        pooled_candidate_count: bundle.pool_members.len(),
        unique_pooled_passage_count,
        unjudged_slot_count,
        unresolved_judgment_count,
        disagreement_count: bundle
            .judgments
            .iter()
            .filter(|j| {
                j.annotator_a.status != "LABELED"
                    || j.annotator_b.status != "LABELED"
                    || j.annotator_a.label != j.annotator_b.label
            })
            .count(),
        adjudication_resolved_count: bundle
            .judgments
            .iter()
            .filter(|j| {
                j.adjudication
                    .as_ref()
                    .is_some_and(|a| a.outcome == "RESOLVED")
            })
            .count(),
        annotation_refusal_count: bundle
            .judgments
            .iter()
            .flat_map(|j| [&j.annotator_a, &j.annotator_b])
            .filter(|a| a.status == "REFUSED")
            .count(),
        annotation_malformed_count: bundle
            .judgments
            .iter()
            .flat_map(|j| [&j.annotator_a, &j.annotator_b])
            .filter(|a| a.status == "MALFORMED")
            .count(),
        annotation_unjudged_count: bundle
            .judgments
            .iter()
            .flat_map(|j| [&j.annotator_a, &j.annotator_b])
            .filter(|a| a.status == "UNJUDGED")
            .count(),
        adjudication_unresolved_count: bundle
            .judgments
            .iter()
            .filter(|j| {
                j.adjudication
                    .as_ref()
                    .is_some_and(|a| a.outcome == "UNRESOLVED")
            })
            .count(),
        adjudication_refusal_count: bundle
            .judgments
            .iter()
            .filter(|j| {
                j.adjudication
                    .as_ref()
                    .is_some_and(|a| a.outcome == "REFUSED")
            })
            .count(),
        adjudication_malformed_count: bundle
            .judgments
            .iter()
            .filter(|j| {
                j.adjudication
                    .as_ref()
                    .is_some_and(|a| a.outcome == "MALFORMED")
            })
            .count(),
        relevance_grade_kappa: relevance_kappa,
        mean_span_iou: span_iou,
        facet_agreement,
        agreement_is_diagnostic_only: true,
        uncertainty_annotation_count: bundle
            .judgments
            .iter()
            .filter(|j| {
                !j.annotator_a.uncertainty.trim().is_empty()
                    || !j.annotator_b.uncertainty.trim().is_empty()
                    || j.adjudication
                        .as_ref()
                        .is_some_and(|a| !a.uncertainty.trim().is_empty())
            })
            .count(),
        adjudication_receipt_sha256: bundle.adjudication_receipt_sha256.clone(),
    })
}

pub fn validate_bundle(bundle: &Track2Bundle) -> Result<()> {
    ensure!(
        bundle.schema == "genesis_gen.gen04_track2_ai_exploratory_bundle/v1",
        "TRACK2_SCHEMA_MISMATCH"
    );
    crate::packet_validation::validate_atlas_packet(&bundle.packet)?;
    ensure!(
        bundle.packet.queries.len() == 60,
        "TRACK2_SLOT_COUNT_NOT_60"
    );
    ensure!(
        bundle.packet.primary_depth == 24 && bundle.packet.depths.contains(&24),
        "TRACK2_PACKET_DEPTH_NOT_24"
    );
    ensure!(
        bundle.packet.item_budget == 24
            && bundle.packet.byte_budget == 32_768
            && bundle.packet.token_budget == Some(1_500),
        "TRACK2_BASE_BUDGET_MISMATCH"
    );
    ensure!(
        bundle.distinct_task_contexts,
        "TRACK2_AI_ROLE_CONTEXTS_NOT_DISTINCT"
    );
    let role_ids = [
        bundle.constructor_agent_id.as_str(),
        bundle.annotator_a_agent_id.as_str(),
        bundle.annotator_b_agent_id.as_str(),
        bundle.adjudicator_agent_id.as_str(),
    ];
    ensure!(
        role_ids.iter().all(|id| !id.trim().is_empty())
            && role_ids.iter().collect::<BTreeSet<_>>().len() == role_ids.len(),
        "TRACK2_AI_ROLE_IDENTITIES_NOT_DISTINCT"
    );
    ensure!(
        bundle.annotations_frozen_before_outcome_disclosure,
        "TRACK2_AI_ANNOTATIONS_NOT_FROZEN_BEFORE_OUTCOMES"
    );
    ensure!(
        is_sha256(&bundle.role_isolation_receipt_sha256),
        "TRACK2_AI_ROLE_ISOLATION_RECEIPT_UNBOUND"
    );
    for (name, hash) in [
        (
            "construction_prompt",
            bundle.construction_prompt_sha256.as_str(),
        ),
        ("rubric", bundle.rubric_sha256.as_str()),
        (
            "annotation_prompt",
            bundle.annotation_prompt_sha256.as_str(),
        ),
        (
            "adjudication_prompt",
            bundle.adjudication_prompt_sha256.as_str(),
        ),
        (
            "randomization_contract",
            bundle.randomization_contract_sha256.as_str(),
        ),
        (
            "annotator_a_input_packet",
            bundle.annotator_a_input_packet_sha256.as_str(),
        ),
        (
            "annotator_b_input_packet",
            bundle.annotator_b_input_packet_sha256.as_str(),
        ),
        (
            "adjudicator_input_packet",
            bundle.adjudicator_input_packet_sha256.as_str(),
        ),
    ] {
        ensure!(is_sha256(hash), "TRACK2_AI_{name}_HASH_INVALID");
    }
    for (name, runtime) in [
        ("constructor", bundle.constructor_model_runtime.as_str()),
        ("annotator_a", bundle.annotator_a_model_runtime.as_str()),
        ("annotator_b", bundle.annotator_b_model_runtime.as_str()),
        ("adjudicator", bundle.adjudicator_model_runtime.as_str()),
    ] {
        ensure!(
            !runtime.trim().is_empty(),
            "TRACK2_AI_{name}_RUNTIME_UNBOUND"
        );
    }
    ensure!(
        bundle.pooling_contract.top_k == 24
            && bundle.pooling_contract.primary_depth == 24
            && bundle.packet.primary_depth == 24,
        "TRACK2_POOLING_DEPTH_NOT_24"
    );
    ensure!(
        bundle.pooling_contract.freshly_constructed
            && bundle.pooling_contract.disjoint_from_gen00
            && bundle.pooling_contract.disjoint_from_track1,
        "TRACK2_INDEPENDENCE_NOT_BOUND"
    );
    ensure!(
        bundle.pooling_contract.frozen_before_outcome_disclosure,
        "TRACK2_POOLING_CONTRACT_NOT_FROZEN"
    );
    ensure!(
        bundle.pooling_contract.annotation_budget_applied,
        "TRACK2_POOLING_BUDGET_NOT_ATTESTED"
    );
    let required = [
        "OPT-DEV-ORD",
        "OPT-DEV-POOLED",
        "OPT-GEN",
        "OPT-DEV-ORD+META",
        "OPT-DEV-POOLED+META",
        "OPT-GEN+META",
        "independent_dense",
        "source_discovery",
    ];
    let listed: BTreeSet<&str> = bundle
        .pooling_contract
        .candidate_sources
        .iter()
        .map(String::as_str)
        .collect();
    for source in required {
        ensure!(
            listed.contains(source),
            "TRACK2_POOL_SOURCE_OMITTED:{source}"
        );
    }
    ensure!(
        bundle
            .packet
            .queries
            .iter()
            .map(|q| q.family_id.as_str())
            .collect::<BTreeSet<_>>()
            .len()
            == 6,
        "TRACK2_FAMILY_COUNT_NOT_6"
    );
    let family_counts =
        bundle
            .packet
            .queries
            .iter()
            .fold(BTreeMap::<&str, usize>::new(), |mut m, q| {
                *m.entry(q.family_id.as_str()).or_default() += 1;
                m
            });
    ensure!(
        family_counts.values().all(|&n| n == 10),
        "TRACK2_FAMILY_SLOT_COUNT_NOT_10"
    );
    let query_ids: BTreeSet<&str> = bundle
        .packet
        .queries
        .iter()
        .map(|q| q.query_id.as_str())
        .collect();
    ensure!(
        query_ids.len() == bundle.packet.queries.len(),
        "TRACK2_DUPLICATE_QUERY_ID"
    );
    let passage_by_id: BTreeMap<u64, &str> = bundle
        .packet
        .passages
        .iter()
        .map(|p| (p.id, p.text.as_str()))
        .collect();
    let mut pools = BTreeSet::new();
    for member in &bundle.pool_members {
        ensure!(
            query_ids.contains(member.query_id.as_str()),
            "TRACK2_POOL_UNKNOWN_QUERY:{}",
            member.query_id
        );
        ensure!(
            passage_by_id.contains_key(&member.passage_id),
            "TRACK2_POOL_UNKNOWN_PASSAGE:{}",
            member.passage_id
        );
        ensure!(
            !member.sources.is_empty(),
            "TRACK2_POOL_SOURCE_MISSING:{}",
            member.passage_id
        );
        for source in &member.sources {
            ensure!(
                listed.contains(source.as_str()),
                "TRACK2_POOL_SOURCE_NOT_REGISTERED:{source}"
            );
        }
        ensure!(
            pools.insert((member.query_id.as_str(), member.passage_id)),
            "TRACK2_DUPLICATE_POOL_MEMBER:{}:{}",
            member.query_id,
            member.passage_id
        );
    }
    for source in required {
        ensure!(
            bundle
                .pool_members
                .iter()
                .any(|m| m.sources.iter().any(|x| x == source)),
            "TRACK2_POOL_HAS_NO_CANDIDATES_FROM:{source}"
        );
    }
    let mut judgment_ids = BTreeSet::new();
    for row in &bundle.judgments {
        ensure!(
            query_ids.contains(row.query_id.as_str()),
            "TRACK2_JUDGMENT_UNKNOWN_QUERY:{}",
            row.query_id
        );
        ensure!(
            pools.contains(&(row.query_id.as_str(), row.passage_id)),
            "TRACK2_JUDGMENT_NOT_IN_FROZEN_POOL:{}",
            row.passage_id
        );
        ensure!(
            judgment_ids.insert((row.query_id.as_str(), row.passage_id)),
            "TRACK2_DUPLICATE_JUDGMENT:{}",
            row.passage_id
        );
        for annotation in [&row.annotator_a, &row.annotator_b] {
            ensure!(
                ["LABELED", "REFUSED", "MALFORMED", "UNJUDGED"]
                    .contains(&annotation.status.as_str()),
                "TRACK2_AI_ANNOTATION_STATUS_INVALID:{}",
                row.passage_id
            );
            ensure!(
                (annotation.status == "LABELED") == annotation.label.is_some(),
                "TRACK2_AI_ANNOTATION_LABEL_STATUS_MISMATCH:{}",
                row.passage_id
            );
            ensure!(
                annotation
                    .confidence
                    .map_or(true, |x| x.is_finite() && (0.0..=1.0).contains(&x)),
                "TRACK2_AI_CONFIDENCE_OUT_OF_RANGE"
            );
            ensure!(
                is_sha256(&annotation.raw_response_sha256)
                    && sha256_hex(annotation.raw_response.as_bytes())
                        == annotation.raw_response_sha256,
                "TRACK2_AI_RAW_ANNOTATION_HASH_MISMATCH:{}",
                row.passage_id
            );
            if let Some(label) = &annotation.label {
                validate_label(label, row.passage_id, passage_by_id[&row.passage_id])?;
            }
        }
        let agrees = row.annotator_a.status == "LABELED"
            && row.annotator_b.status == "LABELED"
            && row.annotator_a.label == row.annotator_b.label;
        let differs = !agrees;
        if differs {
            ensure!(
                row.adjudication.is_some(),
                "TRACK2_AI_DISAGREEMENT_STATUS_MISSING:{}",
                row.passage_id
            );
        } else {
            ensure!(
                row.adjudication.is_none(),
                "TRACK2_AI_AGREEMENT_MUST_RETAIN_UNADJUDICATED_LABELS:{}",
                row.passage_id
            );
        }
        if let Some(adjudication) = &row.adjudication {
            ensure!(
                ["RESOLVED", "UNRESOLVED", "REFUSED", "MALFORMED"]
                    .contains(&adjudication.outcome.as_str()),
                "TRACK2_AI_ADJUDICATION_OUTCOME_INVALID:{}",
                row.passage_id
            );
            ensure!(
                adjudication
                    .confidence
                    .map_or(true, |x| x.is_finite() && (0.0..=1.0).contains(&x)),
                "TRACK2_AI_ADJUDICATION_CONFIDENCE_OUT_OF_RANGE:{}",
                row.passage_id
            );
            ensure!(
                is_sha256(&adjudication.raw_response_sha256)
                    && sha256_hex(adjudication.raw_response.as_bytes())
                        == adjudication.raw_response_sha256,
                "TRACK2_AI_RAW_ADJUDICATION_HASH_MISMATCH:{}",
                row.passage_id
            );
            ensure!(
                (adjudication.outcome == "RESOLVED") == adjudication.label.is_some(),
                "TRACK2_AI_RESOLUTION_LABEL_MISMATCH:{}",
                row.passage_id
            );
            if let Some(label) = &adjudication.label {
                validate_label(label, row.passage_id, passage_by_id[&row.passage_id])?;
            }
        }
    }
    ensure!(
        is_sha256(&bundle.adjudication_receipt_sha256),
        "TRACK2_ADJUDICATION_RECEIPT_UNBOUND"
    );
    Ok(())
}

fn validate_label(label: &CandidateLabel, passage_id: u64, text: &str) -> Result<()> {
    ensure!(label.relevance_grade <= 2, "TRACK2_GRADE_OUT_OF_RANGE");
    ensure!(
        label.relevance_grade == 0 || !label.spans.is_empty(),
        "TRACK2_RELEVANT_LABEL_WITHOUT_SPAN:{}",
        passage_id
    );
    for span in &label.spans {
        ensure!(
            span.start_byte < span.end_byte && span.end_byte <= text.len(),
            "TRACK2_SPAN_OUT_OF_BOUNDS:{}",
            passage_id
        );
        ensure!(
            text.is_char_boundary(span.start_byte) && text.is_char_boundary(span.end_byte),
            "TRACK2_SPAN_NOT_UTF8_BOUNDARY:{}",
            passage_id
        );
    }
    Ok(())
}

fn is_sha256(value: &str) -> bool {
    value.len() == 64 && value.bytes().all(|b| b.is_ascii_hexdigit())
}

fn sha256_hex(bytes: &[u8]) -> String {
    let digest = Sha256::digest(bytes);
    digest.iter().map(|b| format!("{b:02x}")).collect()
}

fn resolved_label(row: &Track2Judgment) -> Option<CandidateLabel> {
    if row.annotator_a.status == "LABELED"
        && row.annotator_b.status == "LABELED"
        && row.annotator_a.label == row.annotator_b.label
    {
        row.annotator_a.label.clone()
    } else {
        row.adjudication
            .as_ref()
            .filter(|a| a.outcome == "RESOLVED")
            .and_then(|a| a.label.clone())
    }
}
