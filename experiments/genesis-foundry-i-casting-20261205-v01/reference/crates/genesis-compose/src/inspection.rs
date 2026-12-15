use genesis_coordinates::{replay_query_anchors_bounded, RetrievalAnchor, RetrievedSource};
use genesis_core::SearchResponse;
use genesis_phoenix_adapter::{ContextualRegion, PhoenixSourceMap};
use genesis_types::{EvidenceSpanId, SourceBinding};
use phoenix_analysis_contract::PhoenixStructuralSubstrateV1;

use crate::CompositionError;
use crate::{MAX_INSPECTED_ANCHORS, MAX_INSPECTED_HITS};

/// Caller-owned source text and its already-produced Phoenix structure. Nothing is retained by
/// the inspector beyond exact byte bindings and compact contextual coordinates.
#[derive(Clone, Copy, Debug)]
pub struct SourceDocument<'a> {
    pub source: RetrievedSource<'a>,
    pub structure: &'a PhoenixStructuralSubstrateV1,
}

/// An exact tokenizer replay anchor mapped through Phoenix's existing sentence/paragraph spans.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct InspectedAnchor {
    pub id: EvidenceSpanId,
    pub source: SourceBinding,
    pub score_bits: u64,
    pub query_position: u32,
    pub token_position: u32,
    pub segment: u32,
    pub region: ContextualRegion,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct InspectedRetrieval {
    pub generation_sha256: [u8; 32],
    pub hit_count: usize,
    pub unanchored_hit_count: usize,
    pub anchors: Box<[InspectedAnchor]>,
}

/// Replay only selected retrieval hits. Source contexts must be supplied in the exact ranked-hit
/// order, preventing an accidental document/revision cross-bind. At most `max_anchors` are ever
/// retained; excess output returns an error and no partial inspection result.
pub fn inspect_search_response(
    response: &SearchResponse,
    sources: &[SourceDocument<'_>],
    query: &str,
    max_anchors: usize,
) -> Result<InspectedRetrieval, CompositionError> {
    if sources.len() != response.hits.len() {
        return Err(CompositionError::SourceContextCountMismatch);
    }
    if response.hits.len() > MAX_INSPECTED_HITS {
        return Err(CompositionError::HitBudgetExceeded(MAX_INSPECTED_HITS));
    }
    if max_anchors > MAX_INSPECTED_ANCHORS {
        return Err(CompositionError::AnchorBudgetTooLarge(
            MAX_INSPECTED_ANCHORS,
        ));
    }

    let mut anchors = Vec::with_capacity(max_anchors.min(4_096));
    let mut raw = Vec::<RetrievalAnchor>::with_capacity(128);
    let mut unanchored_hit_count = 0usize;
    for (candidate, context) in response.hits.iter().copied().zip(sources.iter().copied()) {
        let source_map = PhoenixSourceMap::open(context.structure, context.source)
            .map_err(CompositionError::SourceMap)?;
        let remaining = max_anchors.saturating_sub(anchors.len());
        let replay =
            replay_query_anchors_bounded(candidate, context.source, query, remaining, &mut raw)
                .map_err(CompositionError::Coordinates)?;
        if replay.truncated {
            return Err(CompositionError::AnchorBudgetExceeded(max_anchors));
        }
        if raw.is_empty() {
            unanchored_hit_count = unanchored_hit_count.saturating_add(1);
            continue;
        }

        for anchor in raw.iter().copied() {
            let region = source_map
                .map_anchor(anchor)
                .map_err(CompositionError::SourceMap)?;
            let next_id = u64::try_from(anchors.len())
                .ok()
                .and_then(|count| count.checked_add(1))
                .filter(|id| *id != 0)
                .ok_or(CompositionError::TooManyAnchors)?;
            anchors.push(InspectedAnchor {
                id: EvidenceSpanId(next_id),
                source: anchor.source,
                score_bits: candidate.score_bits,
                query_position: anchor.query_position,
                token_position: anchor.token_position,
                segment: anchor.segment,
                region,
            });
        }
    }

    Ok(InspectedRetrieval {
        generation_sha256: response.generation_sha256,
        hit_count: response.hits.len(),
        unanchored_hit_count,
        anchors: anchors.into_boxed_slice(),
    })
}
