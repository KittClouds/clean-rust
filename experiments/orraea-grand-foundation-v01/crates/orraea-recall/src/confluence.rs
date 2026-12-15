use std::collections::BTreeMap;

use orraea_foundation::{RecordRef, ResolutionKind};

use crate::contract::{
    AcquisitionObligation, AcquisitionOrgan, ObligationCoverage, OrganContribution,
    RecallCandidate,
};

#[derive(Clone, Debug)]
pub struct ConfluenceResult {
    pub ranked: Vec<RecallCandidate>,
    pub obligations: Vec<ObligationCoverage>,
}

/// Part II-C: Deterministic Reciprocal Rank Fusion (`1 / (k + rank)`),
/// candidate correspondence & deduplication preserving independent provenance without merging
/// equal-content distinct resources (`attempt-01` vs `attempt-02`), and obligation coverage.
pub fn fuse_and_reconcile(
    raw_candidates: Vec<RecallCandidate>,
    obligations: &[AcquisitionObligation],
    rrf_k: f64,
    max_total: usize,
) -> ConfluenceResult {
    let k = if rrf_k > 0.0 { rrf_k } else { 60.0 };

    // Key includes exact (domain, local_id, revision_id, resolution, span) so distinct resource
    // identities are NEVER merged even if their content digests match, while multiple organs
    // discovering the SAME witness accumulate provenance instead of multiplying confirmation!
    #[derive(Eq, Ord, PartialEq, PartialOrd)]
    struct CorrespKey {
        domain: String,
        local_id: String,
        revision_id: String,
        span_start: u64,
        span_end: u64,
    }

    let mut merged: BTreeMap<CorrespKey, RecallCandidate> = BTreeMap::new();
    for mut cand in raw_candidates {
        let (s0, s1) = cand.span.unwrap_or((0, 0));
        let ck = CorrespKey {
            domain: cand.key.domain_id.clone(),
            local_id: cand.key.local_id.clone(),
            revision_id: cand.revision_id.clone(),
            span_start: s0,
            span_end: s1,
        };
        let rrf_term = if cand.organ == AcquisitionOrgan::DirectRecord
            || cand.organ == AcquisitionOrgan::LifeboatCapsule
        {
            10.0 + 1.0 / (k + cand.raw_rank.max(1) as f64)
        } else {
            1.0 / (k + cand.raw_rank.max(1) as f64)
        };
        if let Some(existing) = merged.get_mut(&ck) {
            // Merge organ contribution ONLY if not already recorded for this organ+rank
            for contrib in cand.contributing_organs {
                if !existing
                    .contributing_organs
                    .iter()
                    .any(|e| e.organ == contrib.organ)
                {
                    existing.fused_rrf_score += 1.0 / (k + contrib.raw_rank.max(1) as f64);
                    existing.contributing_organs.push(contrib);
                }
            }
            for r in cand.relationships {
                if !existing.relationships.contains(&r) {
                    existing.relationships.push(r);
                }
            }
        } else {
            cand.fused_rrf_score = rrf_term;
            if cand.resolution == ResolutionKind::Record && s0 == 0 && s1 == 0 {
                cand.span = None;
            }
            merged.insert(ck, cand);
        }
    }

    let mut ranked: Vec<RecallCandidate> = merged.into_values().collect();
    ranked.sort_by(|a, b| {
        b.fused_rrf_score
            .total_cmp(&a.fused_rrf_score)
            .then_with(|| a.key.domain_id.cmp(&b.key.domain_id))
            .then_with(|| a.key.local_id.cmp(&b.key.local_id))
            .then_with(|| a.revision_id.cmp(&b.revision_id))
            .then_with(|| a.span.cmp(&b.span))
    });
    ranked.truncate(max_total.max(1));

    // Evaluate explicit compound acquisition obligations against ranked candidates.
    let obligation_cov: Vec<ObligationCoverage> = obligations
        .iter()
        .map(|ob| {
            let matching: Vec<RecordRef> = ranked
                .iter()
                .filter(|c| {
                    let fam_ok = ob.required_families.is_empty()
                        || ob.required_families.contains(&c.family);
                    let id_ok = ob.required_identities.is_empty()
                        || ob.required_identities.iter().any(|id| {
                            let low = id.to_lowercase();
                            c.title.to_lowercase().contains(&low)
                                || c.speaker_or_author
                                    .as_deref()
                                    .is_some_and(|s| s.to_lowercase().contains(&low))
                                || c.key.local_id.to_lowercase().contains(&low)
                        });
                    let temp_ok =
                        !ob.require_temporal || c.temporal_min.is_some() || c.temporal_max.is_some();
                    fam_ok && id_ok && temp_ok
                })
                .map(|c| RecordRef {
                    key: c.key.clone(),
                    revision_id: c.revision_id.clone(),
                })
                .collect();
            let satisfied = matching.len() >= ob.min_witnesses.max(1);
            ObligationCoverage {
                obligation_id: ob.obligation_id.clone(),
                description: ob.description.clone(),
                satisfied,
                witness_count: matching.len(),
                supporting_refs: matching,
            }
        })
        .collect();

    ConfluenceResult {
        ranked,
        obligations: obligation_cov,
    }
}

#[allow(dead_code)]
pub fn single_contribution(
    organ: AcquisitionOrgan,
    score: f64,
    rank: usize,
    generation_id: Option<String>,
    note: String,
) -> OrganContribution {
    OrganContribution {
        organ,
        raw_score: score,
        raw_rank: rank,
        generation_id,
        note,
    }
}
