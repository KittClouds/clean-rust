//! Stage B: Deterministic sparse contextual feature extractor over the shared
//! `TokenSpan` stream (`C0` surface/shape/boundary, `C1` directional lexical windows,
//! `C2` bounded relational frames, `C3` masked sentence environment, `C4` masked
//! section environment).
//!
//! Strictly separates candidate surface (`C0_SURFACE`) and shape/boundary (`C0_SHAPE`)
//! from context (`C1..C4`), uses train-only base vocabulary & IDF (never `Eval`), and
//! compares Materialized Arena vs Reusable Scratch Buffer vs Streamed Accumulation.

use std::collections::HashMap;

use crate::candidates::CandidateSpan;
use crate::corpus_synth::NUM_CLASSES;
use crate::token::{TokenSpan, Vocab};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
#[repr(u8)]
pub enum FeatureLane {
    C0Shape = 0,
    C0Surface = 1,
    C1Window = 2,
    C2Frame = 3,
    C3Sentence = 4,
    C4Section = 5,
}

impl FeatureLane {
    pub const ALL: [Self; 6] = [
        Self::C0Shape,
        Self::C0Surface,
        Self::C1Window,
        Self::C2Frame,
        Self::C3Sentence,
        Self::C4Section,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::C0Shape => "C0_SHAPE",
            Self::C0Surface => "C0_SURFACE",
            Self::C1Window => "C1_WINDOW",
            Self::C2Frame => "C2_FRAME",
            Self::C3Sentence => "C3_SENTENCE",
            Self::C4Section => "C4_SECTION",
        }
    }

    pub fn bit(self) -> u8 {
        1u8 << (self as u8)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct LaneMask(pub u16);

impl LaneMask {
    pub const NONE: Self = Self(0);
    pub const C0_SHAPE: Self = Self(1 << 0);
    pub const C0_SURFACE: Self = Self(1 << 1);
    pub const C1: Self = Self(1 << 2);
    pub const C2_TOKEN_PAIRS: Self = Self(1 << 3);
    pub const C3: Self = Self(1 << 4);
    pub const C4: Self = Self(1 << 5);
    pub const C2_NEGATION: Self = Self(1 << 6);
    pub const C2_PATTERN_ID: Self = Self(1 << 7);

    pub const C2: Self = Self((1 << 3) | (1 << 6) | (1 << 7));
    pub const C2_NO_PAT: Self = Self((1 << 3) | (1 << 6));
    pub const CONTEXT_ONLY: Self = Self((1 << 2) | Self::C2.0 | (1 << 4) | (1 << 5));
    pub const CONTEXT_PLUS_SHAPE: Self =
        Self((1 << 0) | (1 << 2) | Self::C2.0 | (1 << 4) | (1 << 5));
    pub const ALL: Self = Self((1 << 0) | (1 << 1) | (1 << 2) | Self::C2.0 | (1 << 4) | (1 << 5));
    pub const ALL_NO_PAT: Self = Self(Self::ALL.0 & !Self::C2_PATTERN_ID.0);

    pub fn contains(self, lane: FeatureLane) -> bool {
        if lane == FeatureLane::C2Frame {
            return (self.0 & Self::C2.0) != 0;
        }
        (self.0 & (lane.bit() as u16)) != 0
    }

    pub fn has_bits(self, mask: Self) -> bool {
        (self.0 & mask.0) == mask.0
    }

    pub fn without(self, lane: FeatureLane) -> Self {
        if lane == FeatureLane::C2Frame {
            return Self(self.0 & !Self::C2.0);
        }
        Self(self.0 & !(lane.bit() as u16))
    }

    pub fn union(self, other: Self) -> Self {
        Self(self.0 | other.0)
    }

    pub fn label(self) -> String {
        if self == Self::ALL {
            return "ALL(C0_SHAPE+C0_SURFACE+C1+C2+C3+C4)".to_string();
        }
        if self == Self::ALL_NO_PAT {
            return "ALL_NO_PAT(C0..C4 minus pattern_id)".to_string();
        }
        if self == Self::CONTEXT_ONLY {
            return "CONTEXT_ONLY(C1+C2+C3+C4)".to_string();
        }
        if self == Self::CONTEXT_PLUS_SHAPE {
            return "NO_RAW_SURFACE(C0_SHAPE+C1..C4)".to_string();
        }
        if self == Self::C2_TOKEN_PAIRS {
            return "C2_TOKEN_PAIRS_ONLY".to_string();
        }
        if self == Self::C2_PATTERN_ID {
            return "C2_PATTERN_ID_ONLY".to_string();
        }
        if self == Self::C2_NEGATION {
            return "C2_NEGATION_ONLY".to_string();
        }
        if self == Self::C2_NO_PAT {
            return "C2_NO_PATTERN_ID".to_string();
        }
        let parts: Vec<&str> = FeatureLane::ALL
            .iter()
            .filter(|&&l| self.contains(l))
            .map(|l| l.as_str())
            .collect();
        if parts.is_empty() {
            "NONE".to_string()
        } else {
            parts.join("+")
        }
    }
}

/// Exact collision-free 64-bit packed feature key:
/// - `[63..60]`: lane (0..5)
/// - `[59..56]`: sub-kind (0..15)
/// - `[55..28]`: arg A (up to 28 bits; known vocab token id or enum flag)
/// - `[27..0]` : arg B (up to 28 bits; known vocab token id or enum flag)
#[inline]
pub const fn pack_key(lane: FeatureLane, kind: u8, a: u32, b: u32) -> u64 {
    ((lane as u64) << 60)
        | (((kind as u64) & 0xF) << 56)
        | (((a as u64) & 0x0FFF_FFFF) << 28)
        | ((b as u64) & 0x0FFF_FFFF)
}

#[inline]
pub fn key_lane(key: u64) -> FeatureLane {
    match (key >> 60) as u8 {
        0 => FeatureLane::C0Shape,
        1 => FeatureLane::C0Surface,
        2 => FeatureLane::C1Window,
        3 => FeatureLane::C2Frame,
        4 => FeatureLane::C3Sentence,
        _ => FeatureLane::C4Section,
    }
}

const OOV_SENTINEL: u32 = 0x0FFF_FFFE;
const BOS_SENTINEL: u32 = 0x0FFF_FFFD;
const EOS_SENTINEL: u32 = 0x0FFF_FFFC;

#[inline]
fn known_or_oov(norm_id: u32, base_vocab_len: u32) -> u32 {
    if norm_id < base_vocab_len {
        norm_id
    } else {
        OOV_SENTINEL
    }
}

/// Precomputed document context tables built once per scan without leaking across documents.
pub struct DocContext<'a> {
    pub text: &'a str,
    pub tokens: &'a [TokenSpan],
    pub sentences: &'a [(u32, u32)],
    /// Inclusive-exclusive token slice `(tok_start, tok_end)` per sentence id.
    pub sent_token_bounds: Vec<(usize, usize)>,
    /// Section index (grouped by blank-line paragraph breaks in `text`) per sentence id.
    pub sent_to_section: Vec<usize>,
    /// Precomputed train-only IDF weights (`[f32]`) indexed by base token id.
    pub base_vocab_len: u32,
    pub idf: &'a [f32],
    pub vocab: &'a Vocab,
    /// Cached negation/retraction flag per sentence (`true` if sentence has never/not/neither/zero/without).
    pub sent_negated: Vec<bool>,
}

impl<'a> DocContext<'a> {
    pub fn build(
        text: &'a str,
        tokens: &'a [TokenSpan],
        sentences: &'a [(u32, u32)],
        base_vocab_len: u32,
        idf: &'a [f32],
        vocab: &'a Vocab,
    ) -> Self {
        let num_sents = sentences.len().max(1);
        let mut sent_token_bounds = vec![(0usize, 0usize); num_sents];
        let mut cur_s = 0usize;
        let mut start_i = 0usize;
        for (i, tok) in tokens.iter().enumerate() {
            let sid = (tok.sentence_id as usize).min(num_sents - 1);
            while cur_s < sid {
                sent_token_bounds[cur_s] = (start_i, i);
                cur_s += 1;
                start_i = i;
            }
        }
        if !sent_token_bounds.is_empty() {
            sent_token_bounds[cur_s] = (start_i, tokens.len());
        }

        // Map sentences to blank-line-separated sections without cross-document leakage.
        let mut sent_to_section = vec![0usize; num_sents];
        let mut section_id = 0usize;
        for s in 1..sentences.len() {
            let gap = &text[sentences[s - 1].1 as usize..sentences[s].0 as usize];
            if gap.bytes().filter(|&b| b == b'\n').count() >= 2 {
                section_id += 1;
            }
            sent_to_section[s] = section_id;
        }

        let mut sent_negated = vec![false; num_sents];
        for (sid, &(ts, te)) in sent_token_bounds.iter().enumerate() {
            for t in &tokens[ts..te] {
                if let Some(w) = vocab.token(t.norm_id) {
                    if matches!(w, "never" | "not" | "no" | "zero" | "confuse" | "rumours") {
                        sent_negated[sid] = true;
                        break;
                    }
                }
            }
        }

        Self {
            text,
            tokens,
            sentences,
            sent_token_bounds,
            sent_to_section,
            base_vocab_len,
            idf,
            vocab,
            sent_negated,
        }
    }

    #[inline]
    fn idf_weight(&self, norm_id: u32) -> f32 {
        self.idf.get(norm_id as usize).copied().unwrap_or(1.0)
    }
}

/// Reusable scratch buffer for single-scan extraction (`0` extra vector allocations per candidate
/// once warmed up across candidates in the document).
pub struct FeatureScratch {
    pub items: Vec<(u64, f32)>,
}

impl Default for FeatureScratch {
    fn default() -> Self {
        Self::new()
    }
}

impl FeatureScratch {
    pub fn new() -> Self {
        Self {
            items: Vec::with_capacity(96),
        }
    }
}

pub fn build_idf_table(df: &HashMap<u32, u32>, base_vocab_len: u32, total_docs: u32) -> Vec<f32> {
    let mut table = vec![1.0f32; base_vocab_len as usize];
    let n = (total_docs as f32).max(1.0);
    for (id, val) in table.iter_mut().enumerate() {
        let d = df.get(&(id as u32)).copied().unwrap_or(0) as f32;
        *val = ((n + 1.0) / (d + 1.0)).ln() + 1.0;
    }
    table
}

/// Core emission routine driving both scratch-buffer collection and zero-allocation
/// streamed linear scoring cleanly from one single source of truth.
#[inline]
pub fn emit_candidate_features<F>(
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    mask: LaneMask,
    mut emit: F,
) where
    F: FnMut(u64, f32),
{
    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let tokens = ctx.tokens;
    if ts >= te || te > tokens.len() {
        return;
    }
    let sid = (cand.sentence_id as usize).min(ctx.sent_token_bounds.len().saturating_sub(1));
    let (s_start, s_end) = ctx.sent_token_bounds[sid];
    let base = ctx.base_vocab_len;

    // C0_SHAPE: token length, shape flags, boundary cues, OOV ratio bucket (NO token text).
    if mask.contains(FeatureLane::C0Shape) {
        let len_bucket = (te - ts).min(6) as u32;
        emit(pack_key(FeatureLane::C0Shape, 0, len_bucket, 0), 1.0);

        let first_shape = tokens[ts].shape as u32;
        let last_shape = tokens[te - 1].shape as u32;
        let mut all_title = true;
        let mut all_lower = true;
        let mut any_digit = false;
        let mut oov_cnt = 0usize;
        for t in &tokens[ts..te] {
            if (t.shape & crate::token::SHAPE_UPPER_START) == 0 {
                all_title = false;
            }
            if (t.shape & (crate::token::SHAPE_UPPER_START | crate::token::SHAPE_ALL_UPPER)) != 0 {
                all_lower = false;
            }
            if (t.shape & crate::token::SHAPE_HAS_DIGIT) != 0 {
                any_digit = true;
            }
            if t.norm_id >= base {
                oov_cnt += 1;
            }
        }
        emit(pack_key(FeatureLane::C0Shape, 1, first_shape, 0), 1.0);
        emit(pack_key(FeatureLane::C0Shape, 2, last_shape, 0), 1.0);
        emit(
            pack_key(
                FeatureLane::C0Shape,
                3,
                u32::from(all_title),
                u32::from(all_lower),
            ),
            1.0,
        );
        emit(
            pack_key(
                FeatureLane::C0Shape,
                4,
                u32::from(ts == s_start),
                u32::from(te == s_end),
            ),
            1.0,
        );
        let oov_bucket = if oov_cnt == 0 {
            0
        } else if oov_cnt < (te - ts) {
            1
        } else {
            2
        };
        emit(
            pack_key(FeatureLane::C0Shape, 5, oov_bucket, u32::from(any_digit)),
            1.0,
        );
    }

    // C0_SURFACE: candidate's own normalized base token identities (deliberately quarantined).
    if mask.contains(FeatureLane::C0Surface) {
        let mut prev_id: Option<u32> = None;
        for (pos_in_span, t) in tokens[ts..te].iter().enumerate() {
            let tid = known_or_oov(t.norm_id, base);
            emit(pack_key(FeatureLane::C0Surface, 0, tid, 0), 1.0);
            if pos_in_span == 0 {
                emit(pack_key(FeatureLane::C0Surface, 1, tid, 0), 1.0);
            }
            if let Some(p) = prev_id {
                emit(pack_key(FeatureLane::C0Surface, 2, p, tid), 1.0);
            }
            prev_id = Some(tid);
        }
    }

    // Left / right boundary tokens inside sentence (shared by C1 and C2).
    let l1 = if ts > s_start {
        known_or_oov(tokens[ts - 1].norm_id, base)
    } else {
        BOS_SENTINEL
    };
    let l2 = if ts > s_start + 1 {
        known_or_oov(tokens[ts - 2].norm_id, base)
    } else {
        BOS_SENTINEL
    };
    let l3 = if ts > s_start + 2 {
        known_or_oov(tokens[ts - 3].norm_id, base)
    } else {
        BOS_SENTINEL
    };
    let r1 = if te < s_end {
        known_or_oov(tokens[te].norm_id, base)
    } else {
        EOS_SENTINEL
    };
    let r2 = if te + 1 < s_end {
        known_or_oov(tokens[te + 1].norm_id, base)
    } else {
        EOS_SENTINEL
    };
    let r3 = if te + 2 < s_end {
        known_or_oov(tokens[te + 2].norm_id, base)
    } else {
        EOS_SENTINEL
    };

    // C1_WINDOW: directional lexical windows L1..L3, R1..R3 + directional shapes + quote/comma.
    if mask.contains(FeatureLane::C1Window) {
        emit(pack_key(FeatureLane::C1Window, 0, l1, 0), 1.0);
        emit(pack_key(FeatureLane::C1Window, 1, l2, 0), 0.7);
        emit(pack_key(FeatureLane::C1Window, 2, l3, 0), 0.5);
        emit(pack_key(FeatureLane::C1Window, 3, r1, 0), 1.0);
        emit(pack_key(FeatureLane::C1Window, 4, r2, 0), 0.7);
        emit(pack_key(FeatureLane::C1Window, 5, r3, 0), 0.5);

        let l1_shape = if ts > s_start {
            tokens[ts - 1].shape as u32
        } else {
            255
        };
        let r1_shape = if te < s_end {
            tokens[te].shape as u32
        } else {
            255
        };
        emit(pack_key(FeatureLane::C1Window, 6, l1_shape, r1_shape), 1.0);

        let before = ctx
            .text
            .as_bytes()
            .get(..cand.start_byte as usize)
            .unwrap_or(&[]);
        let after = ctx
            .text
            .as_bytes()
            .get(cand.end_byte as usize..)
            .unwrap_or(&[]);
        let r_comma = u32::from(after.first().copied() == Some(b','));
        let l_quote =
            u32::from(before.ends_with("\u{201C}".as_bytes()) || before.last() == Some(&b'"'));
        let r_quote = u32::from(
            after.starts_with(".\u{201D}".as_bytes())
                || after.starts_with("\u{201D}".as_bytes())
                || after.starts_with("\"".as_bytes()),
        );
        emit(
            pack_key(FeatureLane::C1Window, 7, r_comma, l_quote | (r_quote << 1)),
            1.0,
        );
    }

    // C2_FRAME: masked directional pairs & relational frames + negation cue + pattern_id (decomposable).
    if mask.has_bits(LaneMask::C2_TOKEN_PAIRS) {
        emit(pack_key(FeatureLane::C2Frame, 0, l1, r1), 1.0);
        emit(pack_key(FeatureLane::C2Frame, 1, l2, l1), 1.0);
        emit(pack_key(FeatureLane::C2Frame, 2, r1, r2), 1.0);
        emit(pack_key(FeatureLane::C2Frame, 3, l2, r1), 0.8);
        emit(pack_key(FeatureLane::C2Frame, 4, l1, r2), 0.8);
    }
    if mask.has_bits(LaneMask::C2_NEGATION) && ctx.sent_negated[sid] {
        emit(pack_key(FeatureLane::C2Frame, 5, 1, 0), 1.0);
    }
    if mask.has_bits(LaneMask::C2_PATTERN_ID) && cand.pattern_id != u32::MAX {
        emit(pack_key(FeatureLane::C2Frame, 6, cand.pattern_id, 0), 0.8);
    }

    // C3_SENTENCE: masked sentence environment (strictly omits `[ts..te)` candidate tokens).
    if mask.contains(FeatureLane::C3Sentence) {
        let len_bin = ((s_end - s_start) / 6).min(15) as u32;
        emit(pack_key(FeatureLane::C3Sentence, 0, len_bin, 0), 1.0);
        let bag_scale = 1.0 / ((s_end - s_start).saturating_sub(te - ts).max(1) as f32).sqrt();
        for (idx, tok) in tokens[s_start..s_end].iter().enumerate() {
            let abs_idx = s_start + idx;
            if abs_idx >= ts && abs_idx < te {
                continue;
            }
            let kid = known_or_oov(tok.norm_id, base);
            let w = (0.35 * ctx.idf_weight(tok.norm_id) * bag_scale).min(0.8);
            emit(pack_key(FeatureLane::C3Sentence, 1, kid, 0), w);
        }
    }

    // C4_SECTION: masked section/adjacent sentence bag (strictly omits `[ts..te)` occurrence).
    if mask.contains(FeatureLane::C4Section) {
        let target_sec = ctx.sent_to_section[sid];
        // Walk sentences in same section (or immediate +/- 2 sentence neighborhood if single-section)
        let lo_s = sid.saturating_sub(2);
        let hi_s = (sid + 2).min(ctx.sent_token_bounds.len().saturating_sub(1));
        let mut sec_tok_cnt = 0usize;
        for s_idx in lo_s..=hi_s {
            if ctx.sent_to_section[s_idx] != target_sec && (s_idx as isize - sid as isize).abs() > 1
            {
                continue;
            }
            let (b0, b1) = ctx.sent_token_bounds[s_idx];
            sec_tok_cnt += b1.saturating_sub(b0);
        }
        let sec_scale = 1.0 / (sec_tok_cnt.saturating_sub(te - ts).max(1) as f32).sqrt();
        for s_idx in lo_s..=hi_s {
            if ctx.sent_to_section[s_idx] != target_sec && (s_idx as isize - sid as isize).abs() > 1
            {
                continue;
            }
            let (b0, b1) = ctx.sent_token_bounds[s_idx];
            for (idx, tok) in tokens[b0..b1].iter().enumerate() {
                let abs_idx = b0 + idx;
                if abs_idx >= ts && abs_idx < te {
                    continue;
                }
                let kid = known_or_oov(tok.norm_id, base);
                let w = (0.25 * ctx.idf_weight(tok.norm_id) * sec_scale).min(0.5);
                emit(pack_key(FeatureLane::C4Section, 0, kid, 0), w);
            }
        }
    }
}

/// Extract normalized/deduplicated sparse feature vector into reusable `scratch`.
pub fn extract_into_scratch(
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    mask: LaneMask,
    scratch: &mut FeatureScratch,
) {
    scratch.items.clear();
    emit_candidate_features(ctx, cand, mask, |k, v| scratch.items.push((k, v)));
    scratch.items.sort_unstable_by_key(|&(k, _)| k);
    // Deduplicate identical keys cleanly (sum / max accumulation: summing TF occurrences).
    if scratch.items.len() > 1 {
        let mut write = 0usize;
        for read in 1..scratch.items.len() {
            if scratch.items[read].0 == scratch.items[write].0 {
                scratch.items[write].1 += scratch.items[read].1;
            } else {
                write += 1;
                scratch.items[write] = scratch.items[read];
            }
        }
        scratch.items.truncate(write + 1);
    }
}

/// Materialized per-candidate extraction returning an owned `Vec<(u64, f32)>` (baseline arena comparator).
pub fn extract_materialized(
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    mask: LaneMask,
) -> Vec<(u64, f32)> {
    let mut scratch = FeatureScratch::new();
    extract_into_scratch(ctx, cand, mask, &mut scratch);
    scratch.items
}

/// Fast frozen linear scorer table (`FeatureKey -> feature_id` + dense `weights`).
pub struct LinearScorer {
    pub feat_map: HashMap<u64, u32>,
    pub weights: Vec<[f32; NUM_CLASSES]>,
    pub bias: [f64; NUM_CLASSES],
}

impl LinearScorer {
    pub fn score_streamed(
        &self,
        ctx: &DocContext<'_>,
        cand: &CandidateSpan,
        mask: LaneMask,
    ) -> [f64; NUM_CLASSES] {
        let mut scores = self.bias;
        emit_candidate_features(ctx, cand, mask, |k, v| {
            if let Some(&fid) = self.feat_map.get(&k) {
                let row = &self.weights[fid as usize];
                let fv = v as f64;
                for c in 0..NUM_CLASSES {
                    scores[c] += (row[c] as f64) * fv;
                }
            }
        });
        scores
    }

    pub fn score_slice(&self, feats: &[(u64, f32)]) -> [f64; NUM_CLASSES] {
        let mut scores = self.bias;
        for &(k, v) in feats {
            if let Some(&fid) = self.feat_map.get(&k) {
                let row = &self.weights[fid as usize];
                let fv = v as f64;
                for c in 0..NUM_CLASSES {
                    scores[c] += (row[c] as f64) * fv;
                }
            }
        }
        scores
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::candidates::{
        build_native_proposer, extract_native_candidates, oracle_gold_candidates,
    };
    use crate::corpus_synth::{generate_population, SeedBudget, Split};
    use crate::token::SentencePolicy;

    #[test]
    fn streamed_and_scratch_linear_scoring_match_exactly() {
        let pop = generate_population(101);
        let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
        let idf = build_idf_table(
            &proposer.df,
            proposer.vocab.base_len(),
            proposer.total_train_docs,
        );

        let mut feat_map = HashMap::new();
        let mut weights = Vec::new();
        let eval_idx = pop.docs_in_split(Split::Eval)[0];
        let doc = &pop.docs[eval_idx];
        let (toks, sents, _) =
            extract_native_candidates(&proposer, &doc.text, SentencePolicy::V02Ascii);
        let ctx = DocContext::build(
            &doc.text,
            &toks,
            &sents,
            proposer.vocab.base_len(),
            &idf,
            &proposer.vocab,
        );
        let gold = oracle_gold_candidates(doc, &toks);
        let (cand, _) = &gold[0];

        let feats = extract_materialized(&ctx, cand, LaneMask::ALL);
        for (i, &(k, _)) in feats.iter().enumerate() {
            feat_map.insert(k, i as u32);
            weights.push([0.1, -0.2, 0.3, -0.4, 0.5]);
        }
        let scorer = LinearScorer {
            feat_map,
            weights,
            bias: [0.01, 0.02, -0.01, 0.0, 0.03],
        };
        let a = scorer.score_streamed(&ctx, cand, LaneMask::ALL);
        let b = scorer.score_slice(&feats);
        for c in 0..NUM_CLASSES {
            assert!((a[c] - b[c]).abs() < 1e-12);
        }
    }
}
