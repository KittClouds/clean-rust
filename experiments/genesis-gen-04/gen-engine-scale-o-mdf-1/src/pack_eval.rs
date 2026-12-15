//! Shared Packet Types, Greedy & Cost-Normalized Packing (`M01.2`), IR Metrics, and Attribution.

use std::cmp::Ordering;

use hashbrown::{HashMap, HashSet};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct SpanWitness {
    pub passage_id: u64,
    pub start_byte: usize,
    pub end_byte: usize,
    #[serde(default)]
    pub requires_attachment: bool,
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

#[derive(Clone, Debug, Deserialize)]
pub struct AtlasPacket {
    pub schema: String,
    pub packet_id: String,
    pub exposure_status: String,
    pub depths: Vec<usize>,
    pub primary_depth: usize,
    pub item_budget: usize,
    pub byte_budget: usize,
    pub token_budget: Option<usize>,
    pub multi_field: bool,
    pub passages: Vec<PassageRecord>,
    pub queries: Vec<AtlasQuery>,
}

#[derive(Clone, Debug, Deserialize)]
pub struct AtlasQuery {
    pub query_id: String,
    pub axis: String,
    pub cell_id: String,
    pub novelty_tier: String,
    pub family_id: String,
    pub seed: u64,
    pub intended_property: String,
    #[serde(default)]
    pub pair_group_id: Option<String>,
    #[serde(default)]
    pub pair_contrast_type: Option<String>,
    #[serde(default)]
    pub sub_type: Option<String>,
    pub text: String,
    #[serde(default)]
    pub outcome_insufficient: bool,
    #[serde(default)]
    pub incomplete_gold: bool,
    #[serde(default)]
    pub is_matched_collision_case: bool,
    #[serde(default)]
    pub is_zero_overlap_control: bool,
    #[serde(default)]
    pub expected_status: Option<String>,
    #[serde(default)]
    pub sentinel_role: Option<String>,
    pub witness_alternatives: Vec<Vec<SpanWitness>>,
    #[serde(default)]
    pub semantic_foils: Vec<SemanticFoil>,
}

#[derive(Clone, Copy, Debug, Eq, Ord, PartialEq, PartialOrd, Serialize)]
pub enum PrimaryStatus {
    Complete,
    A1QueryAdmissionRejected,
    A2CorpusAbsentInsufficient,
    A3IncompleteGoldTruth,
    A4EvidenceBudgetInfeasible,
    P1LexicalObservabilityCeiling,
    P2RepresentationOrTokenizationFailure,
    P3AcquisitionOrCandidateRecallFailure,
    P4RankingFailure,
    P5PackingFailure,
}

#[derive(Clone, Debug, Serialize)]
pub struct ArmPackOutcome {
    pub order: Vec<u64>,
    pub packed_text: Vec<u64>,
    pub used_bytes: usize,
    pub used_tokens: usize,
    pub complete: bool,
    pub n_foils_packed: usize,
    pub n_stale_packed: usize,
    pub stale_evidence_excluded: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct QueryCaseMetrics {
    pub query_id: String,
    pub axis: String,
    pub cell_id: String,
    pub novelty_tier: String,
    pub family_id: String,
    pub pair_group_id: Option<String>,
    pub pair_contrast_type: Option<String>,
    pub sub_type: Option<String>,
    pub intended_property: String,
    pub expected_status: Option<String>,
    pub sentinel_role: Option<String>,
    pub primary_status: PrimaryStatus,
    pub complete: bool,
    pub complete_witness_set_acquired: bool,
    pub pool_complete_set_acquired: bool,
    pub recall_at_24: f64,
    pub ndcg_at_10: f64,
    pub mrr_at_10: f64,
    pub stale_evidence_excluded: bool,
    pub foil_packed: bool,
    pub top1_score: f64,
    pub score_gap_w_minus_f: Option<f64>,
    pub strict_rank_inversion: bool,
    pub exact_score_tie: bool,
    pub cf_pack_rescue: bool,
    pub cf_rank_rescue: bool,
}

#[derive(Clone, Debug)]
pub struct TokenOcc {
    pub token: String,
    pub position: u32,
    pub segment: u32,
}

pub fn tokenize_qps_exact(text: &str) -> Vec<TokenOcc> {
    let mut output = Vec::with_capacity(text.len() / 6);
    let mut token = String::with_capacity(24);
    let mut position = 0_u32;
    let mut segment = 0_u32;
    for ch in text.chars() {
        if ch.is_alphanumeric() || ch == '_' {
            token.extend(ch.to_lowercase());
            continue;
        }
        if !token.is_empty() {
            output.push(TokenOcc {
                token: std::mem::take(&mut token),
                position,
                segment,
            });
            position = position.saturating_add(1);
        }
        if matches!(ch, '.' | '!' | '?' | '\n' | '\r') {
            segment = segment.saturating_add(1);
        }
    }
    if !token.is_empty() {
        output.push(TokenOcc {
            token,
            position,
            segment,
        });
    }
    output
}

pub fn passage_tokens_count(p: &PassageRecord) -> usize {
    tokenize_qps_exact(&p.title).len() + tokenize_qps_exact(&p.text).len()
}

pub fn alternative_satisfied_by_ids(alts: &[Vec<SpanWitness>], ids: &[u64]) -> bool {
    alts.iter()
        .any(|alt| !alt.is_empty() && alt.iter().all(|w| ids.contains(&w.passage_id)))
}

pub fn minimum_feasible_alt(
    alts: &[Vec<SpanWitness>],
    allowed_ids: Option<&HashSet<u64>>,
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
) -> bool {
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
            *reqs.entry(w.passage_id).or_insert(false) |= w.requires_attachment;
        }
        if !ok || reqs.len() > item_budget {
            continue;
        }
        let mut bsum = 0_usize;
        let mut tsum = 0_usize;
        for (pid, req_att) in reqs {
            let p = corpus[&pid];
            bsum = bsum
                .saturating_add(p.text.len())
                .saturating_add(if req_att { p.attachment_bytes } else { 0 });
            tsum = tsum.saturating_add(tok_counts[&pid]);
        }
        if bsum <= byte_budget && token_budget.is_none_or(|tb| tsum <= tb) {
            return true;
        }
    }
    false
}

/// Greedy whole-passage text-first + attachment packer (Incumbent & M01.1).
pub fn pack_greedy(
    order: &[u64],
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
) -> ArmPackOutcome {
    let mut rem_bytes = byte_budget;
    let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
    let mut packed_text = Vec::new();
    let mut packed_att = Vec::new();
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
            packed_att.push(id);
        }
    }
    finalize_pack(
        order,
        packed_text,
        packed_att,
        byte_budget - rem_bytes,
        used_tokens,
        alts,
        foils,
        corpus,
    )
}

/// M01.2 Locked Cost-Normalized Marginal Coverage-Density Packing over fixed returned_menu.
pub fn pack_cost_normalized_density(
    menu_order: &[u64],
    menu_scores: &HashMap<u64, f64>,
    menu_group_strengths: &HashMap<u64, Vec<f32>>,
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    item_budget: usize,
    byte_budget: usize,
    token_budget: Option<usize>,
    alpha: f64,
    beta: f64,
) -> ArmPackOutcome {
    let eps = 1e-9_f64;
    let max_score = menu_order
        .iter()
        .filter_map(|id| menu_scores.get(id))
        .fold(0.0_f64, |a, &b| a.max(b));
    let n_groups = menu_order
        .first()
        .and_then(|id| menu_group_strengths.get(id))
        .map_or(0, Vec::len);

    // Total obtainable group mass inside returned_menu
    let mut menu_max_g = vec![0.0_f32; n_groups];
    for id in menu_order {
        if let Some(gv) = menu_group_strengths.get(id) {
            for (g, &val) in gv.iter().enumerate() {
                if val > menu_max_g[g] {
                    menu_max_g[g] = val;
                }
            }
        }
    }
    let m_menu: f64 = menu_max_g.iter().map(|&x| f64::from(x)).sum();

    let mut rem_bytes = byte_budget;
    let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
    let tok_denom = token_budget.unwrap_or(1500).max(1) as f64;
    let byte_denom = byte_budget.max(1) as f64;
    let mut cur_packed_g = vec![0.0_f32; n_groups];
    let mut remaining: Vec<u64> = menu_order.to_vec();
    let mut packed_text = Vec::new();
    let mut packed_att = Vec::new();
    let mut used_tokens = 0_usize;

    while packed_text.len() < item_budget && !remaining.is_empty() {
        let mut best_pos = None;
        let mut best_obj = f64::NEG_INFINITY;
        let mut best_v2 = f64::NEG_INFINITY;
        let mut best_id = u64::MAX;

        for (idx, &cand_id) in remaining.iter().enumerate() {
            let p = corpus[&cand_id];
            let pt = tok_counts[&cand_id];
            if p.text.len() > rem_bytes || pt > rem_tokens {
                continue;
            }
            let marg = if m_menu <= eps {
                0.0
            } else if let Some(gv) = menu_group_strengths.get(&cand_id) {
                let gain: f64 = gv
                    .iter()
                    .enumerate()
                    .map(|(g, &v)| f64::from((v - cur_packed_g[g]).max(0.0)))
                    .sum();
                gain / m_menu
            } else {
                0.0
            };
            let sc = menu_scores.get(&cand_id).copied().unwrap_or(0.0);
            let rel_norm = if max_score <= eps {
                0.0
            } else {
                sc / (max_score + eps)
            };
            let cost_norm =
                ((pt as f64 / tok_denom) + beta * (p.text.len() as f64 / byte_denom)).max(1e-4);
            let obj = (marg + alpha * rel_norm) / cost_norm;
            let cmp = obj
                .total_cmp(&best_obj)
                .then_with(|| sc.total_cmp(&best_v2))
                .then_with(|| best_id.cmp(&cand_id));
            if best_pos.is_none() || cmp == Ordering::Greater {
                best_pos = Some(idx);
                best_obj = obj;
                best_v2 = sc;
                best_id = cand_id;
            }
        }
        let Some(pos) = best_pos else {
            break;
        };
        let chosen = remaining.remove(pos);
        let p = corpus[&chosen];
        let pt = tok_counts[&chosen];
        rem_bytes -= p.text.len();
        if token_budget.is_some() {
            rem_tokens -= pt;
        }
        used_tokens += pt;
        packed_text.push(chosen);
        if let Some(gv) = menu_group_strengths.get(&chosen) {
            for (g, &v) in gv.iter().enumerate() {
                if v > cur_packed_g[g] {
                    cur_packed_g[g] = v;
                }
            }
        }
    }
    for &id in &packed_text {
        let cost = corpus[&id].attachment_bytes;
        if cost > 0 && cost <= rem_bytes {
            rem_bytes -= cost;
            packed_att.push(id);
        }
    }
    finalize_pack(
        menu_order,
        packed_text,
        packed_att,
        byte_budget - rem_bytes,
        used_tokens,
        alts,
        foils,
        corpus,
    )
}

#[allow(clippy::too_many_arguments)]
fn finalize_pack(
    order: &[u64],
    packed_text: Vec<u64>,
    packed_att: Vec<u64>,
    used_bytes: usize,
    used_tokens: usize,
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
) -> ArmPackOutcome {
    let complete = alts.iter().any(|alt| {
        !alt.is_empty()
            && alt.iter().all(|w| {
                packed_text.contains(&w.passage_id)
                    && (!w.requires_attachment || packed_att.contains(&w.passage_id))
            })
    });
    let foil_ids: HashSet<u64> = foils.iter().map(|f| f.passage_id).collect();
    let n_foils_packed = packed_text
        .iter()
        .filter(|&&id| foil_ids.contains(&id))
        .count();
    let n_stale_packed = packed_text
        .iter()
        .filter(|&&id| {
            corpus[&id].is_stale_revision
                || foils.iter().any(|f| f.passage_id == id && f.stale_revision)
        })
        .count();
    ArmPackOutcome {
        order: order.to_vec(),
        packed_text,
        used_bytes,
        used_tokens,
        complete,
        n_foils_packed,
        n_stale_packed,
        stale_evidence_excluded: n_stale_packed == 0,
    }
}

pub fn compute_ir(
    order: &[u64],
    pool_ids: &[u64],
    alts: &[Vec<SpanWitness>],
    depth_k: usize,
) -> (f64, bool, bool, f64, f64) {
    let mut all_rel: HashSet<u64> = HashSet::new();
    for alt in alts {
        for w in alt {
            all_rel.insert(w.passage_id);
        }
    }
    let top_n: Vec<u64> = order.iter().copied().take(depth_k).collect();
    let top_10: Vec<u64> = order.iter().copied().take(10).collect();

    let rec = if all_rel.is_empty() {
        0.0
    } else {
        top_n.iter().filter(|&&id| all_rel.contains(&id)).count() as f64 / all_rel.len() as f64
    };
    let cset = alternative_satisfied_by_ids(alts, &top_n);
    let pool_cset = alternative_satisfied_by_ids(alts, pool_ids);

    let dcg10: f64 = top_10
        .iter()
        .enumerate()
        .map(|(idx, id)| {
            if all_rel.contains(id) {
                1.0 / ((idx as f64) + 2.0).log2()
            } else {
                0.0
            }
        })
        .sum();
    let idcg10: f64 = (0..all_rel.len().min(10))
        .map(|idx| 1.0 / ((idx as f64) + 2.0).log2())
        .sum();
    let ndcg10 = if idcg10 > 0.0 { dcg10 / idcg10 } else { 0.0 };
    let mrr10 = top_10
        .iter()
        .position(|id| all_rel.contains(id))
        .map_or(0.0, |p| 1.0 / (p as f64 + 1.0));
    (rec, cset, pool_cset, ndcg10, mrr10)
}
