use crate::track2::{CandidateLabel, ConfusionMatrix, Span, Track2Bundle};
use anyhow::Result;
use std::collections::{BTreeMap, BTreeSet};

pub(crate) fn calculate_agreement(
    bundle: &Track2Bundle,
) -> Result<(Vec<ConfusionMatrix>, Option<f64>)> {
    let mut facets = Vec::new();
    facets.push(categorical_agreement(
        "relevance_grade",
        bundle.judgments.iter().filter_map(|j| {
            let (a, b) = (j.annotator_a.label.as_ref()?, j.annotator_b.label.as_ref()?);
            Some((a.relevance_grade.to_string(), b.relevance_grade.to_string()))
        }),
    ));
    facets.push(categorical_agreement(
        "outcome_insufficient",
        bundle.judgments.iter().filter_map(|j| {
            let (a, b) = (j.annotator_a.label.as_ref()?, j.annotator_b.label.as_ref()?);
            Some((
                a.outcome_insufficient.to_string(),
                b.outcome_insufficient.to_string(),
            ))
        }),
    ));
    facets.push(categorical_agreement(
        "ambiguous",
        bundle.judgments.iter().filter_map(|j| {
            let (a, b) = (j.annotator_a.label.as_ref()?, j.annotator_b.label.as_ref()?);
            Some((a.ambiguous.to_string(), b.ambiguous.to_string()))
        }),
    ));
    facets.push(categorical_agreement(
        "requires_attachment",
        bundle.judgments.iter().filter_map(|j| {
            let (a, b) = (j.annotator_a.label.as_ref()?, j.annotator_b.label.as_ref()?);
            Some((
                a.requires_attachment.to_string(),
                b.requires_attachment.to_string(),
            ))
        }),
    ));
    facets.push(categorical_agreement(
        "temporal_validity",
        bundle.judgments.iter().filter_map(|j| {
            let (a, b) = (j.annotator_a.label.as_ref()?, j.annotator_b.label.as_ref()?);
            Some((a.temporal_validity.clone(), b.temporal_validity.clone()))
        }),
    ));
    let mut ious = Vec::new();
    for j in &bundle.judgments {
        if let (Some(a), Some(b)) = (&j.annotator_a.label, &j.annotator_b.label) {
            if a.relevance_grade == 0 && b.relevance_grade == 0 {
                continue;
            }
            ious.push(span_iou(&a.spans, &b.spans));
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

pub(crate) fn rate(numerator: usize, denominator: usize) -> f64 {
    if denominator == 0 {
        0.0
    } else {
        numerator as f64 / denominator as f64
    }
}

fn gain(grade: u8) -> f64 {
    (2f64).powi(grade as i32) - 1.0
}

pub(crate) fn ndcg(
    ranked: &[u64],
    pool: &BTreeSet<u64>,
    grades: &BTreeMap<u64, u8>,
    k: usize,
) -> Option<f64> {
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

pub(crate) fn bpref(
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
