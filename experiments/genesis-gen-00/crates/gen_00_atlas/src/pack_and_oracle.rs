//! Budgeted Evidence Packing, Corpus/Menu Oracle Feasibility, and Counterfactual Rescue Attribution.

use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

use crate::bm25_ref::tokenize_qps_exact;

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SpanWitness {
    pub passage_id: u64,
    pub start_byte: usize,
    pub end_byte: usize,
    #[serde(default)]
    pub requires_attachment: bool,
    #[serde(default)]
    pub obligation_tag: Option<String>,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SemanticFoil {
    pub passage_id: u64,
    pub foil_reason: String,
    #[serde(default)]
    pub stale_revision: bool,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct PassageRecord {
    pub id: u64,
    pub title: String,
    pub text: String,
    #[serde(default)]
    pub attachment_bytes: usize,
    #[serde(default)]
    pub validity_from_ms: Option<i64>,
    #[serde(default)]
    pub validity_to_ms: Option<i64>,
    #[serde(default)]
    pub revision_group: Option<String>,
    #[serde(default)]
    pub is_stale_revision: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct ArmPackResult {
    pub order: Vec<u64>,
    pub selected: Vec<u64>,
    pub packed_text: Vec<u64>,
    pub packed_attachments: Vec<u64>,
    pub used_bytes: usize,
    pub used_tokens: usize,
    pub complete: bool,
    pub matched_alternative_index: Option<usize>,
    pub n_foils_packed: usize,
    pub n_stale_packed: usize,
    pub stale_evidence_excluded: bool,
    pub cf_rank_rescue: bool,
    pub cf_pack_rescue: bool,
}

pub fn passage_tokens_count(p: &PassageRecord) -> usize {
    tokenize_qps_exact(&p.title).len() + tokenize_qps_exact(&p.text).len()
}

pub fn alternative_satisfied_by_ids(alts: &[Vec<SpanWitness>], ids: &[u64]) -> bool {
    alts.iter()
        .any(|alt| !alt.is_empty() && alt.iter().all(|w| ids.contains(&w.passage_id)))
}

/// Checks physical budget feasibility over a permitted ID universe (whole corpus OR returned menu)
/// under complete-alternative semantics, returning minimum feasible bytes across alternatives.
pub fn minimum_feasible_alt_bytes(
    alts: &[Vec<SpanWitness>],
    allowed_ids: Option<&HashSet<u64>>,
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
) -> Option<(usize, usize)> {
    let mut best: Option<(usize, usize)> = None;
    for alt in alts {
        if alt.is_empty() {
            continue;
        }
        let mut reqs: HashMap<u64, bool> = HashMap::with_capacity(alt.len());
        let mut ok = true;
        for w in alt {
            if let Some(allowed) = allowed_ids {
                if !allowed.contains(&w.passage_id) {
                    ok = false;
                    break;
                }
            }
            if !corpus.contains_key(&w.passage_id) {
                ok = false;
                break;
            }
            let e = reqs.entry(w.passage_id).or_insert(false);
            *e |= w.requires_attachment;
        }
        if !ok || reqs.len() > item_budget {
            continue;
        }
        let mut bytes_sum = 0_usize;
        let mut toks_sum = 0_usize;
        for (pid, req_att) in reqs {
            let p = corpus[&pid];
            bytes_sum = bytes_sum
                .saturating_add(p.text.len())
                .saturating_add(if req_att { p.attachment_bytes } else { 0 });
            toks_sum = toks_sum.saturating_add(tok_counts[&pid]);
        }
        if bytes_sum <= byte_budget && token_budget.is_none_or(|tb| toks_sum <= tb) {
            best = match best {
                None => Some((bytes_sum, toks_sum)),
                Some((bb, bt)) => Some(if bytes_sum < bb { (bytes_sum, toks_sum) } else { (bb, bt) }),
            };
        }
    }
    best
}

/// Exact deterministic greedy whole-passage text-first + attachment packer + counterfactuals.
#[allow(clippy::too_many_arguments)]
pub fn evaluate_arm_packing(
    order: &[u64],
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
    menu_fits_budget: bool,
) -> ArmPackResult {
    let selected: Vec<u64> = order.iter().copied().take(item_budget).collect();
    let mut rem_bytes = byte_budget;
    let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
    let mut packed_text = Vec::with_capacity(selected.len());
    let mut packed_attachments = Vec::new();
    let mut used_tokens = 0_usize;

    for &id in order {
        let p = corpus[&id];
        let pt = tok_counts[&id];
        if p.text.len() <= rem_bytes && pt <= rem_tokens {
            rem_bytes -= p.text.len();
            if token_budget.is_some() {
                rem_tokens -= pt;
            }
            used_tokens += pt;
            packed_text.push(id);
            if packed_text.len() == item_budget {
                break;
            }
        }
    }
    for &id in &packed_text {
        let cost = corpus[&id].attachment_bytes;
        if cost > 0 && cost <= rem_bytes {
            rem_bytes -= cost;
            packed_attachments.push(id);
        }
    }

    let mut matched_alt = None;
    for (idx, alt) in alts.iter().enumerate() {
        if !alt.is_empty()
            && alt.iter().all(|w| {
                packed_text.contains(&w.passage_id)
                    && (!w.requires_attachment || packed_attachments.contains(&w.passage_id))
            })
        {
            matched_alt = Some(idx);
            break;
        }
    }
    let complete = matched_alt.is_some();

    let foil_ids: HashSet<u64> = foils.iter().map(|f| f.passage_id).collect();
    let n_foils_packed = packed_text.iter().filter(|&&id| foil_ids.contains(&id)).count();
    let n_stale_packed = packed_text
        .iter()
        .filter(|&&id| {
            corpus[&id].is_stale_revision
                || foils.iter().any(|f| f.passage_id == id && f.stale_revision)
        })
        .count();

    // Counterfactual 1: Re-rank returned_menu under exact same greedy packer -> feasible iff menu_fits_budget
    let cf_rank_rescue = !complete && menu_fits_budget;

    // Counterfactual 2: Hold arm's selected[..item_budget] prefix fixed; test whether a witness-aware
    // non-greedy repack over `selected` delivers at least one complete alternative within budgets.
    let sel_set: HashSet<u64> = selected.iter().copied().collect();
    let cf_pack_rescue = if complete {
        false
    } else {
        minimum_feasible_alt_bytes(
            alts,
            Some(&sel_set),
            corpus,
            tok_counts,
            item_budget,
            byte_budget,
            token_budget,
        )
        .is_some()
    };

    ArmPackResult {
        order: order.to_vec(),
        selected,
        packed_text,
        packed_attachments,
        used_bytes: byte_budget - rem_bytes,
        used_tokens,
        complete,
        matched_alternative_index: matched_alt,
        n_foils_packed,
        n_stale_packed,
        stale_evidence_excluded: n_stale_packed == 0,
        cf_rank_rescue,
        cf_pack_rescue,
    }
}
