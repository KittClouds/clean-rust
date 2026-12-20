use crate::pack_eval::AtlasPacket;
use crate::runner::QueryCase;
use anyhow::{ensure, Result};
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, BTreeSet};

#[derive(Clone, Debug, Deserialize)]
pub struct Track2Bundle {
    pub schema: String,
    pub packet: AtlasPacket,
    pub pooling_contract: PoolingContract,
    pub pool_members: Vec<Track2PoolMember>,
    pub judgments: Vec<Track2Judgment>,
    pub annotator_a_id: String,
    pub annotator_b_id: String,
    pub third_reviewer_id: Option<String>,
    pub independent_blinded_human_adjudication: bool,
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
    pub annotator_a: CandidateLabel,
    pub annotator_b: CandidateLabel,
    pub adjudicated: Option<CandidateLabel>,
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
pub struct HumanRankingMetrics {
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
pub struct Track2Qualification {
    pub packet_id: String,
    pub slot_count: usize,
    pub family_count: usize,
    pub independent_blinded_human_adjudication: bool,
    pub annotator_a_id: String,
    pub annotator_b_id: String,
    pub third_reviewer_id: Option<String>,
    pub pooling_contract_version: String,
    pub pool_top_k: usize,
    pub pooling_frozen_before_outcome_disclosure: bool,
    pub pool_source_coverage: Vec<String>,
    pub pooled_candidate_count: usize,
    pub unique_pooled_passage_count: usize,
    pub unjudged_slot_count: usize,
    pub unresolved_judgment_count: usize,
    pub relevance_grade_kappa: Option<f64>,
    pub mean_span_iou: Option<f64>,
    pub facet_agreement: Vec<ConfusionMatrix>,
    pub adjudication_receipt_sha256: String,
    pub agreement_gate_pass: bool,
}

pub fn qualify_and_annotate(
    bundle: &Track2Bundle,
    cases: &mut [QueryCase],
) -> Result<Track2Qualification> {
    validate_bundle(bundle)?;
    let (facet_agreement, span_iou) = calculate_agreement(bundle)?;
    let relevance_kappa = facet_agreement
        .iter()
        .find(|x| x.facet == "relevance_grade")
        .and_then(|x| x.cohen_kappa);
    let agreement_gate_pass =
        relevance_kappa.is_some_and(|x| x >= 0.70) && span_iou.is_some_and(|x| x >= 0.75);
    ensure!(agreement_gate_pass, "TRACK2_HUMAN_AGREEMENT_GATE_FAILED");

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
        case.human_ranking = Some(HumanRankingMetrics {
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
    Ok(Track2Qualification {
        packet_id: bundle.packet.packet_id.clone(),
        slot_count: bundle.packet.queries.len(),
        family_count: bundle
            .packet
            .queries
            .iter()
            .map(|q| q.family_id.as_str())
            .collect::<BTreeSet<_>>()
            .len(),
        independent_blinded_human_adjudication: bundle.independent_blinded_human_adjudication,
        annotator_a_id: bundle.annotator_a_id.clone(),
        annotator_b_id: bundle.annotator_b_id.clone(),
        third_reviewer_id: bundle.third_reviewer_id.clone(),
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
        relevance_grade_kappa: relevance_kappa,
        mean_span_iou: span_iou,
        facet_agreement,
        adjudication_receipt_sha256: bundle.adjudication_receipt_sha256.clone(),
        agreement_gate_pass,
    })
}

pub fn validate_bundle(bundle: &Track2Bundle) -> Result<()> {
    ensure!(
        bundle.schema == "genesis_gen.gen04_track2_human_bundle/v2",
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
        bundle.independent_blinded_human_adjudication,
        "TRACK2_HUMAN_BLINDING_NOT_ATTESTED"
    );
    ensure!(
        !bundle.annotator_a_id.is_empty()
            && !bundle.annotator_b_id.is_empty()
            && bundle.annotator_a_id != bundle.annotator_b_id,
        "TRACK2_ANNOTATOR_INDEPENDENCE_UNBOUND"
    );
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
        for label in [&row.annotator_a, &row.annotator_b]
            .into_iter()
            .chain(row.adjudicated.iter())
        {
            ensure!(label.relevance_grade <= 2, "TRACK2_GRADE_OUT_OF_RANGE");
            ensure!(
                label.relevance_grade == 0 || !label.spans.is_empty(),
                "TRACK2_RELEVANT_LABEL_WITHOUT_SPAN:{}",
                row.passage_id
            );
            for span in &label.spans {
                let text = passage_by_id[&row.passage_id];
                ensure!(
                    span.start_byte < span.end_byte && span.end_byte <= text.len(),
                    "TRACK2_SPAN_OUT_OF_BOUNDS:{}",
                    row.passage_id
                );
                ensure!(
                    text.is_char_boundary(span.start_byte) && text.is_char_boundary(span.end_byte),
                    "TRACK2_SPAN_NOT_UTF8_BOUNDARY:{}",
                    row.passage_id
                );
            }
        }
        if row.annotator_a != row.annotator_b {
            ensure!(
                row.adjudicated.is_some(),
                "TRACK2_DISAGREEMENT_NOT_ADJUDICATED:{}",
                row.passage_id
            );
            let third_reviewer = bundle
                .third_reviewer_id
                .as_deref()
                .filter(|id| !id.is_empty());
            ensure!(
                third_reviewer.is_some_and(|id| {
                    id != bundle.annotator_a_id && id != bundle.annotator_b_id
                }),
                "TRACK2_THIRD_REVIEWER_NOT_INDEPENDENT:{}",
                row.passage_id
            );
        }
    }
    ensure!(
        bundle.adjudication_receipt_sha256.len() == 64,
        "TRACK2_ADJUDICATION_RECEIPT_UNBOUND"
    );
    Ok(())
}

fn resolved_label(row: &Track2Judgment) -> Option<CandidateLabel> {
    if let Some(label) = &row.adjudicated {
        Some(label.clone())
    } else if row.annotator_a == row.annotator_b {
        Some(row.annotator_a.clone())
    } else {
        None
    }
}

fn calculate_agreement(bundle: &Track2Bundle) -> Result<(Vec<ConfusionMatrix>, Option<f64>)> {
    let mut facets = Vec::new();
    facets.push(categorical_agreement(
        "relevance_grade",
        bundle.judgments.iter().map(|j| {
            (
                j.annotator_a.relevance_grade.to_string(),
                j.annotator_b.relevance_grade.to_string(),
            )
        }),
    ));
    facets.push(categorical_agreement(
        "outcome_insufficient",
        bundle.judgments.iter().map(|j| {
            (
                j.annotator_a.outcome_insufficient.to_string(),
                j.annotator_b.outcome_insufficient.to_string(),
            )
        }),
    ));
    facets.push(categorical_agreement(
        "ambiguous",
        bundle.judgments.iter().map(|j| {
            (
                j.annotator_a.ambiguous.to_string(),
                j.annotator_b.ambiguous.to_string(),
            )
        }),
    ));
    facets.push(categorical_agreement(
        "requires_attachment",
        bundle.judgments.iter().map(|j| {
            (
                j.annotator_a.requires_attachment.to_string(),
                j.annotator_b.requires_attachment.to_string(),
            )
        }),
    ));
    facets.push(categorical_agreement(
        "temporal_validity",
        bundle.judgments.iter().map(|j| {
            (
                j.annotator_a.temporal_validity.clone(),
                j.annotator_b.temporal_validity.clone(),
            )
        }),
    ));
    let mut ious = Vec::new();
    for j in &bundle.judgments {
        if j.annotator_a.relevance_grade > 0 || j.annotator_b.relevance_grade > 0 {
            ious.push(span_iou(&j.annotator_a.spans, &j.annotator_b.spans));
        }
    }
    let mean_iou = (!ious.is_empty()).then(|| ious.iter().sum::<f64>() / ious.len() as f64);
    Ok((facets, mean_iou))
}

fn categorical_agreement<I>(facet: &str, pairs: I) -> ConfusionMatrix
where
    I: Iterator<Item = (String, String)>,
{
    let rows: Vec<(String, String)> = pairs.collect();
    let categories: BTreeSet<String> = rows
        .iter()
        .flat_map(|(a, b)| [a.clone(), b.clone()])
        .collect();
    let categories: Vec<String> = categories.into_iter().collect();
    let indexes: BTreeMap<&str, usize> = categories
        .iter()
        .enumerate()
        .map(|(i, x)| (x.as_str(), i))
        .collect();
    let mut cells = vec![vec![0usize; categories.len()]; categories.len()];
    for (a, b) in &rows {
        cells[indexes[a.as_str()]][indexes[b.as_str()]] += 1;
    }
    let n = rows.len();
    let kappa = if n == 0 {
        None
    } else {
        let po = (0..categories.len()).map(|i| cells[i][i]).sum::<usize>() as f64 / n as f64;
        let mut pe = 0.0;
        for i in 0..categories.len() {
            let row = cells[i].iter().sum::<usize>() as f64 / n as f64;
            let col = cells.iter().map(|r| r[i]).sum::<usize>() as f64 / n as f64;
            pe += row * col;
        }
        Some(if (1.0 - pe).abs() < 1e-12 {
            if (1.0 - po).abs() < 1e-12 {
                1.0
            } else {
                0.0
            }
        } else {
            (po - pe) / (1.0 - pe)
        })
    };
    ConfusionMatrix {
        facet: facet.into(),
        categories,
        cells,
        n,
        cohen_kappa: kappa,
    }
}

fn span_iou(a: &[Span], b: &[Span]) -> f64 {
    let aa = merge_spans(a);
    let bb = merge_spans(b);
    let union = aa.iter().map(|s| s.end_byte - s.start_byte).sum::<usize>()
        + bb.iter().map(|s| s.end_byte - s.start_byte).sum::<usize>()
        - intersection_len(&aa, &bb);
    if union == 0 {
        1.0
    } else {
        intersection_len(&aa, &bb) as f64 / union as f64
    }
}

fn merge_spans(spans: &[Span]) -> Vec<Span> {
    let mut sorted = spans.to_vec();
    sorted.sort_by_key(|s| (s.start_byte, s.end_byte));
    let mut out: Vec<Span> = Vec::with_capacity(sorted.len());
    for s in sorted {
        if let Some(last) = out.last_mut() {
            if s.start_byte <= last.end_byte {
                last.end_byte = last.end_byte.max(s.end_byte);
                continue;
            }
        }
        out.push(s);
    }
    out
}

fn intersection_len(a: &[Span], b: &[Span]) -> usize {
    let (mut i, mut j, mut total) = (0, 0, 0);
    while i < a.len() && j < b.len() {
        total += a[i]
            .end_byte
            .min(b[j].end_byte)
            .saturating_sub(a[i].start_byte.max(b[j].start_byte));
        if a[i].end_byte <= b[j].end_byte {
            i += 1;
        } else {
            j += 1;
        }
    }
    total
}

fn rate(numerator: usize, denominator: usize) -> f64 {
    if denominator == 0 {
        0.0
    } else {
        numerator as f64 / denominator as f64
    }
}

fn gain(grade: u8) -> f64 {
    (2f64).powi(grade as i32) - 1.0
}

fn ndcg(ranked: &[u64], pool: &BTreeSet<u64>, grades: &BTreeMap<u64, u8>, k: usize) -> Option<f64> {
    if ranked.is_empty() || pool.is_empty() {
        return None;
    }
    let dcg = ranked
        .iter()
        .take(k)
        .enumerate()
        .map(|(i, id)| gain(*grades.get(id).unwrap_or(&0)) / ((i + 2) as f64).log2())
        .sum::<f64>();
    let mut ideal: Vec<f64> = pool
        .iter()
        .map(|id| gain(*grades.get(id).unwrap_or(&0)))
        .collect();
    ideal.sort_by(|a, b| b.total_cmp(a));
    let idcg = ideal
        .into_iter()
        .take(k)
        .enumerate()
        .map(|(i, g)| g / ((i + 2) as f64).log2())
        .sum::<f64>();
    Some(if idcg == 0.0 { 0.0 } else { dcg / idcg })
}

fn bpref(
    ranked: &[u64],
    judgments: &BTreeMap<(String, u64), Option<CandidateLabel>>,
    query_id: &str,
) -> Option<f64> {
    let relevant = judgments
        .iter()
        .filter(|((q, _), v)| q == query_id && v.as_ref().is_some_and(|x| x.relevance_grade > 0))
        .count();
    let nonrelevant = judgments
        .iter()
        .filter(|((q, _), v)| q == query_id && v.as_ref().is_some_and(|x| x.relevance_grade == 0))
        .count();
    let cap = relevant.min(nonrelevant);
    if relevant == 0 || cap == 0 {
        return None;
    }
    let mut nonrel_before = 0usize;
    let mut scored = 0.0;
    let mut seen = BTreeSet::new();
    for id in ranked {
        if !seen.insert(*id) {
            continue;
        }
        match judgments
            .get(&(query_id.to_string(), *id))
            .and_then(|x| x.as_ref())
        {
            Some(label) if label.relevance_grade > 0 => {
                scored += 1.0 - (nonrel_before.min(cap) as f64 / cap as f64)
            }
            Some(_) => nonrel_before += 1,
            None => {}
        }
    }
    Some(scored / relevant as f64)
}
