//! Portable, query-sufficient IDX-P1 state for Refinery.
//!
//! This child module intentionally lives below `direct_runtime`: it can translate private kernel
//! records without making those records public or changing their query semantics. The wire form
//! stores logical fields, never Rust object layout. Map keys are sorted before serialization.

use hashbrown::HashMap;
use serde::{Deserialize, Serialize};

use super::{DenseHelper, DenseIndex, DensePos, DensePosting, DenseTemporal, HelperKind};
#[cfg(feature = "refinery_a1p")]
use super::impact_codec::{ImpactChannel, ImpactStore};
use crate::acq_v01::AcqV01Config;
use crate::engine::VariantConfig;
use crate::pos_store::{SpanIdx, SpanNs, NS_COUNT};

mod binary_v2;

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct DenseState {
    schema: String,
    external_ids: Vec<u64>,
    doc_text_bytes: Vec<u64>,
    doc_tok_counts: Vec<u64>,
    doc_att_bytes: Vec<u64>,
    doc_is_stale: Vec<bool>,
    lit_dict: Vec<(String, u32)>,
    lit_df: Vec<u32>,
    lit_postings: Vec<Vec<(u32, u32)>>,
    pos: PosState,
    alias_dict: Vec<(String, u32)>,
    alias_postings: Vec<Vec<(u32, u32)>>,
    morph_dict: Vec<(String, u32)>,
    morph_postings: Vec<Vec<(u32, u32)>>,
    helper_docs: Vec<Vec<(u16, u32, u16, u8)>>,
    temporal_docs: Vec<(Option<i64>, Option<i64>, Option<u32>)>,
    n_rev_groups: u64,
    text_stale_marker: Vec<bool>,
    stem_dict: Vec<(String, u32)>,
    stem_postings: Vec<Vec<(u32, u32)>>,
    compound_dict: Vec<(String, u32)>,
    compound_postings: Vec<Vec<(u32, u32)>>,
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct PosState {
    namespaces: [PosNamespaceState; NS_COUNT],
}

#[derive(Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
struct PosNamespaceState {
    offsets: Vec<u32>,
    directory: Vec<(u32, u32, u32)>,
    encoded_spans: Vec<u8>,
}

pub(super) fn encode(index: &DenseIndex) -> Result<Vec<u8>, serde_json::Error> {
    let state = state_from_index(index);
    serde_json::to_vec(&state)
}

pub(super) fn encode_binary_v2(index: &DenseIndex) -> Result<Vec<u8>, &'static str> {
    binary_v2::encode(&state_from_index(index))
}

fn state_from_index(index: &DenseIndex) -> DenseState {
    let state = DenseState {
        schema: "genesis.idx-p1-query-state/v1".to_owned(),
        external_ids: index.external_ids.clone(),
        doc_text_bytes: index.doc_text_bytes.iter().map(|&v| v as u64).collect(),
        doc_tok_counts: index.doc_tok_counts.iter().map(|&v| v as u64).collect(),
        doc_att_bytes: index.doc_att_bytes.iter().map(|&v| v as u64).collect(),
        doc_is_stale: index.doc_is_stale.clone(),
        lit_dict: sorted_map(&index.lit_dict),
        lit_df: index.lit_df.clone(),
        #[cfg(feature = "refinery_a1p")]
        lit_postings: postings_out(&index.lit_postings, 0, &index.impact_store),
        #[cfg(not(feature = "refinery_a1p"))]
        lit_postings: postings_out(&index.lit_postings),
        pos: pos_out(&index.pos),
        alias_dict: sorted_map(&index.alias_dict),
        #[cfg(feature = "refinery_a1p")]
        alias_postings: postings_out(&index.alias_postings, 1, &index.impact_store),
        #[cfg(not(feature = "refinery_a1p"))]
        alias_postings: postings_out(&index.alias_postings),
        morph_dict: sorted_map(&index.morph_dict),
        #[cfg(feature = "refinery_a1p")]
        morph_postings: postings_out(&index.morph_postings, 2, &index.impact_store),
        #[cfg(not(feature = "refinery_a1p"))]
        morph_postings: postings_out(&index.morph_postings),
        helper_docs: index
            .helper_docs
            .iter()
            .map(|rows| {
                rows.iter()
                    .map(|row| {
                        let kind = match row.kind {
                            HelperKind::AuxCopula => 0,
                            HelperKind::ByPrep => 1,
                        };
                        (row.field, row.pos, row.seg, kind)
                    })
                    .collect()
            })
            .collect(),
        temporal_docs: index
            .temporal_docs
            .iter()
            .map(|row| (row.valid_from, row.valid_to, row.rev_group_id))
            .collect(),
        n_rev_groups: index.n_rev_groups as u64,
        text_stale_marker: index.text_stale_marker.clone(),
        stem_dict: sorted_map(&index.stem_dict),
        #[cfg(feature = "refinery_a1p")]
        stem_postings: postings_out(&index.stem_postings, 3, &index.impact_store),
        #[cfg(not(feature = "refinery_a1p"))]
        stem_postings: postings_out(&index.stem_postings),
        compound_dict: sorted_map(&index.compound_dict),
        #[cfg(feature = "refinery_a1p")]
        compound_postings: postings_out(&index.compound_postings, 4, &index.impact_store),
        #[cfg(not(feature = "refinery_a1p"))]
        compound_postings: postings_out(&index.compound_postings),
    };
    state
}

pub(super) fn decode(
    bytes: &[u8],
    cfg: VariantConfig,
    acq: Option<AcqV01Config>,
) -> Result<DenseIndex, StateError> {
    let state: DenseState = serde_json::from_slice(bytes).map_err(StateError::Json)?;
    decode_state(state, cfg, acq)
}

pub(super) fn decode_binary_v2(
    bytes: &[u8],
    cfg: VariantConfig,
    acq: Option<AcqV01Config>,
    budget: &mut crate::compiled_format::v2::DecodeBudget,
) -> Result<DenseIndex, StateError> {
    let state = binary_v2::decode(bytes, budget).map_err(StateError::Invalid)?;
    binary_v2::charge_runtime_materialization_estimate(&state, budget)
        .map_err(StateError::Invalid)?;
    decode_state(state, cfg, acq)
}

fn decode_state(
    state: DenseState,
    cfg: VariantConfig,
    acq: Option<AcqV01Config>,
) -> Result<DenseIndex, StateError> {
    if state.schema != "genesis.idx-p1-query-state/v1" {
        return Err(StateError::Invalid("unknown IDX-P1 query-state schema"));
    }
    let n_docs = state.external_ids.len();
    validate_state(&state, n_docs)?;
    let pos = pos_in(state.pos);
    #[cfg(feature = "refinery_a1p")]
    let (lit_postings, lit_impact_rows) = postings_in(state.lit_postings);
    #[cfg(not(feature = "refinery_a1p"))]
    let lit_postings = postings_in(state.lit_postings);
    #[cfg(feature = "refinery_a1p")]
    let (alias_postings, alias_impact_rows) = postings_in(state.alias_postings);
    #[cfg(not(feature = "refinery_a1p"))]
    let alias_postings = postings_in(state.alias_postings);
    #[cfg(feature = "refinery_a1p")]
    let (morph_postings, morph_impact_rows) = postings_in(state.morph_postings);
    #[cfg(not(feature = "refinery_a1p"))]
    let morph_postings = postings_in(state.morph_postings);
    #[cfg(feature = "refinery_a1p")]
    let (stem_postings, stem_impact_rows) = postings_in(state.stem_postings);
    #[cfg(not(feature = "refinery_a1p"))]
    let stem_postings = postings_in(state.stem_postings);
    #[cfg(feature = "refinery_a1p")]
    let (compound_postings, compound_impact_rows) = postings_in(state.compound_postings);
    #[cfg(not(feature = "refinery_a1p"))]
    let compound_postings = postings_in(state.compound_postings);
    #[cfg(feature = "refinery_a1p")]
    let impact_store = ImpactStore::new([
        ImpactChannel::from_rows(lit_impact_rows).map_err(|_| StateError::Invalid("invalid lexical impact data"))?,
        ImpactChannel::from_rows(alias_impact_rows).map_err(|_| StateError::Invalid("invalid alias impact data"))?,
        ImpactChannel::from_rows(morph_impact_rows).map_err(|_| StateError::Invalid("invalid morph impact data"))?,
        ImpactChannel::from_rows(stem_impact_rows).map_err(|_| StateError::Invalid("invalid stem impact data"))?,
        ImpactChannel::from_rows(compound_impact_rows).map_err(|_| StateError::Invalid("invalid compound impact data"))?,
    ]);
    Ok(DenseIndex {
        cfg,
        external_ids: state.external_ids,
        doc_text_bytes: usize_vec(state.doc_text_bytes)?,
        doc_tok_counts: usize_vec(state.doc_tok_counts)?,
        doc_att_bytes: usize_vec(state.doc_att_bytes)?,
        doc_is_stale: state.doc_is_stale,
        lit_dict: map_in(state.lit_dict)?,
        lit_df: state.lit_df,
        lit_postings,
        pos,
        alias_dict: map_in(state.alias_dict)?,
        alias_postings,
        morph_dict: map_in(state.morph_dict)?,
        morph_postings,
        helper_docs: helpers_in(state.helper_docs)?,
        temporal_docs: state
            .temporal_docs
            .into_iter()
            .map(|(valid_from, valid_to, rev_group_id)| DenseTemporal {
                valid_from,
                valid_to,
                rev_group_id,
            })
            .collect(),
        n_rev_groups: usize::try_from(state.n_rev_groups)
            .map_err(|_| StateError::Invalid("revision-group count overflow"))?,
        text_stale_marker: state.text_stale_marker,
        footprint: super::DenseFootprint {
            base_index_bytes: 0,
            alias_index_bytes: 0,
            morph_index_bytes: 0,
            helper_index_bytes: 0,
            temporal_meta_bytes: 0,
            stem_index_bytes: 0,
            compound_index_bytes: 0,
            entropy_index_bytes: 0,
            total_index_bytes: 0,
        },
        acq,
        v3: None,
        entropy: None,
        stem_dict: map_in(state.stem_dict)?,
        stem_postings,
        compound_dict: map_in(state.compound_dict)?,
        compound_postings,
        #[cfg(feature = "refinery_a1p")]
        impact_store,
    })
}

impl DenseIndex {
    pub(crate) fn to_refinery_binary_state_v2(&self) -> Result<Vec<u8>, &'static str> {
        encode_binary_v2(self)
    }

    pub(crate) fn from_refinery_binary_state_v2(
        bytes: &[u8],
        cfg: VariantConfig,
        acq: Option<AcqV01Config>,
        budget: &mut crate::compiled_format::v2::DecodeBudget,
    ) -> Result<Self, crate::GenesisError> {
        decode_binary_v2(bytes, cfg, acq, budget).map_err(|error| match error {
            StateError::Json(_) => crate::GenesisError::InvalidArtifact("unexpected JSON state error"),
            StateError::Invalid(message) => crate::GenesisError::InvalidArtifact(message),
        })
    }
}

#[derive(Debug)]
pub(crate) enum StateError {
    Json(serde_json::Error),
    Invalid(&'static str),
}

impl std::fmt::Display for StateError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::Json(error) => write!(f, "malformed compiled query state: {error}"),
            Self::Invalid(message) => write!(f, "invalid compiled query state: {message}"),
        }
    }
}

fn sorted_map(map: &HashMap<String, u32>) -> Vec<(String, u32)> {
    let mut rows: Vec<_> = map
        .iter()
        .map(|(key, &value)| (key.clone(), value))
        .collect();
    rows.sort_unstable_by(|a, b| a.0.cmp(&b.0));
    rows
}

fn map_in(rows: Vec<(String, u32)>) -> Result<HashMap<String, u32>, StateError> {
    let mut map = HashMap::with_capacity(rows.len());
    let mut previous: Option<String> = None;
    let mut ids = Vec::with_capacity(rows.len());
    for (key, id) in rows {
        if previous.as_ref().is_some_and(|p| p >= &key) {
            return Err(StateError::Invalid(
                "dictionary keys are not unique and sorted",
            ));
        }
        previous = Some(key.clone());
        ids.push(id);
        map.insert(key, id);
    }
    ids.sort_unstable();
    if ids.iter().enumerate().any(|(i, &id)| id as usize != i) {
        return Err(StateError::Invalid(
            "dictionary term ids are not contiguous",
        ));
    }
    Ok(map)
}

#[cfg(not(feature = "refinery_a1p"))]
fn postings_out(rows: &[Vec<DensePosting>]) -> Vec<Vec<(u32, u32)>> {
    rows.iter()
        .map(|list| list.iter().map(|p| (p.doc, p.impact.to_bits())).collect())
        .collect()
}

#[cfg(feature = "refinery_a1p")]
fn postings_out(rows: &[Vec<DensePosting>], channel: usize, impacts: &ImpactStore) -> Vec<Vec<(u32, u32)>> {
    rows.iter().enumerate().map(|(term, list)| {
        list.iter().enumerate().map(|(ordinal, posting)| {
            let bits = impacts.decode(channel, term, ordinal, list.len())
                .expect("validated A1-P posting must encode its exact persistent f32 bits");
            (posting.doc, bits)
        }).collect()
    }).collect()
}

#[cfg(not(feature = "refinery_a1p"))]
fn postings_in(rows: Vec<Vec<(u32, u32)>>) -> Vec<Vec<DensePosting>> {
    rows.into_iter()
        .map(|list| {
            list.into_iter()
                .map(|(doc, bits)| DensePosting {
                    doc,
                    impact: f32::from_bits(bits),
                })
                .collect()
        })
        .collect()
}

#[cfg(feature = "refinery_a1p")]
fn postings_in(rows: Vec<Vec<(u32, u32)>>) -> (Vec<Vec<DensePosting>>, Vec<Vec<u32>>) {
    let mut impacts = Vec::with_capacity(rows.len());
    let postings = rows.into_iter().map(|list| {
        let mut term_impacts = Vec::with_capacity(list.len());
        let postings = list.into_iter().map(|(doc, bits)| {
            term_impacts.push(bits);
            DensePosting { doc }
        }).collect();
        impacts.push(term_impacts);
        postings
    }).collect();
    (postings, impacts)
}

fn pos_out(pos: &SpanIdx) -> PosState {
    PosState {
        namespaces: std::array::from_fn(|i| PosNamespaceState {
            offsets: pos.ns[i].off.clone(),
            directory: pos.ns[i].dir.clone(),
            encoded_spans: pos.ns[i].bytes.clone(),
        }),
    }
}

fn pos_in(pos: PosState) -> SpanIdx {
    SpanIdx {
        ns: pos.namespaces.map(|row| SpanNs {
            off: row.offsets,
            dir: row.directory,
            bytes: row.encoded_spans,
        }),
    }
}

fn helpers_in(rows: Vec<Vec<(u16, u32, u16, u8)>>) -> Result<Vec<Vec<DenseHelper>>, StateError> {
    rows.into_iter()
        .map(|list| {
            list.into_iter()
                .map(|(field, pos, seg, kind)| {
                    let kind = match kind {
                        0 => HelperKind::AuxCopula,
                        1 => HelperKind::ByPrep,
                        _ => return Err(StateError::Invalid("unknown helper kind")),
                    };
                    if field > 1 {
                        return Err(StateError::Invalid(
                            "helper field is outside the supported domain",
                        ));
                    }
                    Ok(DenseHelper {
                        field,
                        pos,
                        seg,
                        kind,
                    })
                })
                .collect()
        })
        .collect()
}

fn usize_vec(values: Vec<u64>) -> Result<Vec<usize>, StateError> {
    values
        .into_iter()
        .map(|value| {
            usize::try_from(value).map_err(|_| StateError::Invalid("host-sized counter overflow"))
        })
        .collect()
}

fn validate_state(state: &DenseState, n_docs: usize) -> Result<(), StateError> {
    for len in [
        state.doc_text_bytes.len(),
        state.doc_tok_counts.len(),
        state.doc_att_bytes.len(),
        state.doc_is_stale.len(),
        state.helper_docs.len(),
        state.temporal_docs.len(),
        state.text_stale_marker.len(),
    ] {
        if len != n_docs {
            return Err(StateError::Invalid(
                "per-document arrays have inconsistent lengths",
            ));
        }
    }
    if state.external_ids.windows(2).any(|w| w[0] >= w[1]) {
        return Err(StateError::Invalid(
            "external document ids are not strictly ordered",
        ));
    }
    validate_postings(&state.lit_dict, &state.lit_df, &state.lit_postings, n_docs)?;
    validate_postings(&state.alias_dict, &[], &state.alias_postings, n_docs)?;
    validate_postings(&state.morph_dict, &[], &state.morph_postings, n_docs)?;
    validate_postings(&state.stem_dict, &[], &state.stem_postings, n_docs)?;
    validate_postings(&state.compound_dict, &[], &state.compound_postings, n_docs)?;
    validate_positions(
        &state.pos,
        n_docs,
        [
            state.lit_dict.len(),
            state.alias_dict.len(),
            state.morph_dict.len(),
            state.stem_dict.len(),
            state.compound_dict.len(),
        ],
    )?;
    if state
        .helper_docs
        .iter()
        .flatten()
        .any(|(field, _, _, kind)| *field > 1 || *kind > 1)
    {
        return Err(StateError::Invalid(
            "helper record is outside the supported domain",
        ));
    }
    if state
        .temporal_docs
        .iter()
        .any(|(from, to, _)| from.zip(*to).is_some_and(|(a, b)| a > b))
    {
        return Err(StateError::Invalid("temporal interval is reversed"));
    }
    Ok(())
}

fn validate_postings(
    dictionary: &[(String, u32)],
    df: &[u32],
    postings: &[Vec<(u32, u32)>],
    n_docs: usize,
) -> Result<(), StateError> {
    if dictionary.len() != postings.len() || (!df.is_empty() && df.len() != postings.len()) {
        return Err(StateError::Invalid(
            "dictionary, df, and posting counts disagree",
        ));
    }
    let mut ids = Vec::with_capacity(dictionary.len());
    let mut prev: Option<&str> = None;
    for (key, id) in dictionary {
        if prev.is_some_and(|p| p >= key.as_str()) {
            return Err(StateError::Invalid(
                "dictionary keys are not unique and sorted",
            ));
        }
        prev = Some(key);
        ids.push(*id as usize);
    }
    ids.sort_unstable();
    if ids.iter().enumerate().any(|(i, &id)| id != i) {
        return Err(StateError::Invalid(
            "dictionary term ids are not contiguous",
        ));
    }
    for list in postings {
        if list.windows(2).any(|w| w[0].0 >= w[1].0) {
            return Err(StateError::Invalid(
                "posting document ids are not strictly ordered",
            ));
        }
        if list
            .iter()
            .any(|(doc, bits)| *doc as usize >= n_docs || !f32::from_bits(*bits).is_finite())
        {
            return Err(StateError::Invalid("posting document or impact is invalid"));
        }
    }
    Ok(())
}

fn validate_positions(
    pos: &PosState,
    n_docs: usize,
    term_counts: [usize; NS_COUNT],
) -> Result<(), StateError> {
    for (ns_index, ns) in pos.namespaces.iter().enumerate() {
        if term_counts[ns_index] == 0
            && ns.offsets == [0]
            && ns.directory.is_empty()
            && ns.encoded_spans.is_empty()
        {
            continue;
        }
        if ns.offsets.len() != n_docs + 1 || ns.offsets.first() != Some(&0) {
            return Err(StateError::Invalid(
                "positional document offsets have invalid length or origin",
            ));
        }
        if ns
            .offsets
            .windows(2)
            .any(|w| w[0] > w[1] || w[1] as usize > ns.directory.len())
            || ns.offsets.last().copied().unwrap_or_default() as usize != ns.directory.len()
        {
            return Err(StateError::Invalid(
                "positional document offsets are out of range",
            ));
        }
        let mut previous_start = None;
        for doc in 0..n_docs {
            let lo = ns.offsets[doc] as usize;
            let hi = ns.offsets[doc + 1] as usize;
            let mut prior_term = None;
            for k in lo..hi {
                let (term, start, count) = ns.directory[k];
                if term as usize >= term_counts[ns_index] || prior_term.is_some_and(|p| p >= term) {
                    return Err(StateError::Invalid(
                        "positional term ids are invalid or unordered",
                    ));
                }
                prior_term = Some(term);
                let start = start as usize;
                if previous_start.is_some_and(|p| p >= start)
                    || start >= ns.encoded_spans.len()
                    || count == 0
                {
                    return Err(StateError::Invalid(
                        "positional span offset or count is invalid",
                    ));
                }
                previous_start = Some(start);
                let end = ns
                    .directory
                    .get(k + 1)
                    .map(|row| row.1 as usize)
                    .unwrap_or(ns.encoded_spans.len());
                if end <= start || end > ns.encoded_spans.len() {
                    return Err(StateError::Invalid("positional span range is invalid"));
                }
                let mut decoded = Vec::<DensePos>::new();
                crate::pos_store::decode_span(&ns.encoded_spans[start..end], count, &mut decoded)
                    .map_err(|_| StateError::Invalid("positional span encoding is invalid"))?;
            }
        }
        if ns.directory.is_empty() != ns.encoded_spans.is_empty() {
            return Err(StateError::Invalid(
                "positional directory and encoded data disagree",
            ));
        }
    }
    Ok(())
}
