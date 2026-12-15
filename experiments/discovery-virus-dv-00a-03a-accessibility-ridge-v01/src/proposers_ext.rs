//! Stage B extended proposers:
//! - `P3`: Untyped `BILOU` sparse averaged-perceptron sequence recognizer (Greedy & Constrained DP).
//! - `P4`: Generalized Observation Geometry (`G0_LITERAL`, `G1_SHAPE`, `G2_ASSOCIATION`,
//!   `G3_HYBRID`, and mandatory frequency-matched `G_SHAM` control).
//! - `P5`: Bounded Boundary Repair (`expand ±1..2`, `contract 1`, `shift ±1`, `recombine endpoints`)
//!   scored by `BF3` compatibility with explicit non-recursive termination & nested preservation.
//! - `P6`: Complementary Proposal Union tracking origin bitmasks, exact span dedup, and `P0` retention.

use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::boundary_field::{
    AcqSurfaceStats, BfVariant, BoundaryDocCache, BoundaryFieldModel, TokenObs, MAX_SPAN_LEN,
};
use crate::candidates::{
    extract_native_candidates, CandidateOrigin, CandidateSpan, NativeProposer,
};
use crate::corpus_synth::{Population, SeedBudget};
use crate::token::{
    tokenize_with_policy, SentencePolicy, TokenSpan, Vocab, SHAPE_ALL_UPPER, SHAPE_HAS_DIGIT,
    SHAPE_UPPER_START,
};

// ---------------------------------------------------------------------------
// Origin flags for `P6` Complementary Union
// ---------------------------------------------------------------------------

pub const ORIG_P0_SLOT: u16 = 1 << 0;
pub const ORIG_P0_LEX: u16 = 1 << 1;
pub const ORIG_P2_BF: u16 = 1 << 2;
pub const ORIG_P3_BILOU: u16 = 1 << 3;
pub const ORIG_P4_SHAPE: u16 = 1 << 4;
pub const ORIG_P4_ASSOC: u16 = 1 << 5;
pub const ORIG_P5_REPAIR: u16 = 1 << 6;

#[derive(Clone, Debug)]
pub struct AnnotatedCandidate {
    pub span: CandidateSpan,
    pub origin_mask: u16,
    pub proposal_score: f32,
}

pub fn union_proposals(arms: &[(u16, Vec<(CandidateSpan, f32)>)]) -> Vec<AnnotatedCandidate> {
    let mut map: BTreeMap<(u32, u32), AnnotatedCandidate> = BTreeMap::new();
    for &(mask, ref list) in arms {
        for (c, score) in list {
            map.entry((c.start_byte, c.end_byte))
                .and_modify(|existing| {
                    existing.origin_mask |= mask;
                    if c.pattern_id != u32::MAX && existing.span.pattern_id == u32::MAX {
                        existing.span.pattern_id = c.pattern_id;
                        existing.span.origin = c.origin;
                    }
                    if *score > existing.proposal_score {
                        existing.proposal_score = *score;
                    }
                })
                .or_insert_with(|| AnnotatedCandidate {
                    span: c.clone(),
                    origin_mask: mask,
                    proposal_score: *score,
                });
        }
    }
    map.into_values().collect()
}

// ---------------------------------------------------------------------------
// P3: Untyped BILOU Sequence Recognizer (Greedy & Constrained DP)
// ---------------------------------------------------------------------------

pub const BILOU_B: usize = 0;
pub const BILOU_I: usize = 1;
pub const BILOU_L: usize = 2;
pub const BILOU_O: usize = 3;
pub const BILOU_U: usize = 4;
const BILOU_DIM: usize = 4096;

pub struct BilouModel {
    pub w: Vec<[f32; 5]>,
    pub trans: [[f64; 5]; 5],
    pub model_bytes: usize,
}

#[inline]
fn bilou_idx(salt: u64, v: u64) -> usize {
    let mut x = salt ^ v.wrapping_mul(0x9E37_79B9_7F4A_7C15);
    x ^= x >> 30;
    x = x.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x ^= x >> 27;
    (x as usize) & (BILOU_DIM - 1)
}

fn bilou_token_feats(
    tokens: &[TokenSpan],
    obs: &[TokenObs],
    i: usize,
    base_len: u32,
    buf: &mut Vec<usize>,
) {
    buf.clear();
    let o = obs[i];
    buf.push(bilou_idx(1, o.shape as u64));
    buf.push(bilou_idx(2, o.len_bucket as u64));
    buf.push(bilou_idx(3, o.freq_bucket as u64));
    buf.push(bilou_idx(4, o.gap_before as u64));
    buf.push(bilou_idx(5, o.gap_after as u64));
    buf.push(bilou_idx(6, o.lex_role as u64));
    if tokens[i].norm_id < base_len {
        buf.push(bilou_idx(7, tokens[i].norm_id as u64));
    }
    if i > 0 && tokens[i - 1].sentence_id == tokens[i].sentence_id {
        let lo = obs[i - 1];
        buf.push(bilou_idx(10, lo.shape as u64));
        buf.push(bilou_idx(11, lo.lex_role as u64));
        if tokens[i - 1].norm_id < base_len {
            buf.push(bilou_idx(12, tokens[i - 1].norm_id as u64));
        }
    } else {
        buf.push(bilou_idx(10, 999));
    }
    if i + 1 < tokens.len() && tokens[i + 1].sentence_id == tokens[i].sentence_id {
        let ro = obs[i + 1];
        buf.push(bilou_idx(20, ro.shape as u64));
        buf.push(bilou_idx(21, ro.lex_role as u64));
        if tokens[i + 1].norm_id < base_len {
            buf.push(bilou_idx(22, tokens[i + 1].norm_id as u64));
        }
    } else {
        buf.push(bilou_idx(20, 999));
    }
    buf.push(bilou_idx(30, ((o.shape as u64) << 8) | (o.lex_role as u64)));
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BilouDecodeMode {
    Greedy,
    ConstrainedDp,
}

impl BilouModel {
    pub fn train(
        pop: &Population,
        budget: SeedBudget,
        acq_stats: &AcqSurfaceStats,
        base_vocab: &Vocab,
        policy: SentencePolicy,
    ) -> (Self, usize) {
        let seed = pop.seed_set(budget);
        let mut by_doc: BTreeMap<usize, Vec<(usize, usize)>> = BTreeMap::new();
        for &(di, mi) in &seed.items {
            let doc = &pop.docs[di];
            let m = &doc.mentions[mi];
            if !m.label.is_entity() {
                continue;
            }
            let mut v = base_vocab.fork();
            let (toks, _) = tokenize_with_policy(&doc.text, &mut v, policy);
            if let Some(b) =
                crate::stage_a::token_bounds_for_mention(&toks, m.start_byte, m.end_byte)
            {
                by_doc.entry(di).or_default().push(b);
            }
        }

        // Track nested mentions skipped by flat BILOU tagging cleanly!
        let mut nested_gold_ignored_in_flat = 0usize;
        let mut cache = Vec::new();
        for (di, mut spans) in by_doc {
            let doc = &pop.docs[di];
            let mut v = base_vocab.fork();
            let (toks, _) = tokenize_with_policy(&doc.text, &mut v, policy);
            let (obs, _) = crate::boundary_field::build_token_obs_and_prefix(
                &doc.text, &toks, acq_stats, base_vocab,
            );
            spans.sort_unstable_by_key(|&(a, b)| (a, std::cmp::Reverse(b)));
            let mut tags = vec![BILOU_O; toks.len()];
            for (s, e) in spans {
                if tags[s..e].iter().any(|&t| t != BILOU_O) {
                    nested_gold_ignored_in_flat += 1;
                    continue;
                }
                if e - s == 1 {
                    tags[s] = BILOU_U;
                } else {
                    tags[s] = BILOU_B;
                    for item in tags.iter_mut().take(e - 1).skip(s + 1) {
                        *item = BILOU_I;
                    }
                    tags[e - 1] = BILOU_L;
                }
            }
            cache.push((toks, obs, tags));
        }

        let mut w = vec![[0.0f64; 5]; BILOU_DIM];
        let mut w_avg = vec![[0.0f64; 5]; BILOU_DIM];
        let mut fbuf = Vec::with_capacity(24);
        let mut steps = 0usize;

        for _ep in 0..8usize {
            for (toks, obs, tags) in &cache {
                for (i, &gold) in tags.iter().enumerate().take(toks.len()) {
                    bilou_token_feats(toks, obs, i, base_vocab.base_len(), &mut fbuf);
                    let mut scores = [0.0f64; 5];
                    for &fid in &fbuf {
                        for c in 0..5 {
                            scores[c] += w[fid][c];
                        }
                    }
                    let pred = scores
                        .iter()
                        .enumerate()
                        .max_by(|a, b| a.1.total_cmp(b.1))
                        .map_or(BILOU_O, |(c, _)| c);
                    if pred != gold {
                        for &fid in &fbuf {
                            w[fid][gold] += 1.0;
                            w[fid][pred] -= 1.0;
                        }
                    }
                    steps += 1;
                    for &fid in &fbuf {
                        for c in 0..5 {
                            w_avg[fid][c] += w[fid][c];
                        }
                    }
                }
            }
        }
        let inv = 1.0 / (steps.max(1) as f64);
        let weights: Vec<[f32; 5]> = w_avg
            .into_iter()
            .map(|r| {
                [
                    (r[0] * inv).clamp(-8.0, 8.0) as f32,
                    (r[1] * inv).clamp(-8.0, 8.0) as f32,
                    (r[2] * inv).clamp(-8.0, 8.0) as f32,
                    (r[3] * inv).clamp(-8.0, 8.0) as f32,
                    (r[4] * inv).clamp(-8.0, 8.0) as f32,
                ]
            })
            .collect();

        // Legal BILOU transition matrix.
        let mut trans = [[-1e6f64; 5]; 5];
        for prev in [BILOU_O, BILOU_L, BILOU_U] {
            trans[prev][BILOU_O] = 0.0;
            trans[prev][BILOU_B] = 0.0;
            trans[prev][BILOU_U] = 0.0;
        }
        for prev in [BILOU_B, BILOU_I] {
            trans[prev][BILOU_I] = 0.0;
            trans[prev][BILOU_L] = 0.0;
        }

        let model_bytes = weights.len() * 20 + 200;
        (
            Self {
                w: weights,
                trans,
                model_bytes,
            },
            nested_gold_ignored_in_flat,
        )
    }

    pub fn propose(
        &self,
        tokens: &[TokenSpan],
        obs: &[TokenObs],
        base_len: u32,
        mode: BilouDecodeMode,
    ) -> Vec<(CandidateSpan, f32)> {
        let n = tokens.len();
        if n == 0 {
            return Vec::new();
        }
        let mut emissions = vec![[0.0f64; 5]; n];
        let mut fbuf = Vec::with_capacity(24);
        for (i, em) in emissions.iter_mut().enumerate().take(n) {
            bilou_token_feats(tokens, obs, i, base_len, &mut fbuf);
            for &fid in &fbuf {
                for (c, slot) in em.iter_mut().enumerate() {
                    *slot += self.w[fid][c] as f64;
                }
            }
        }

        let tags: Vec<usize> = match mode {
            BilouDecodeMode::Greedy => emissions
                .iter()
                .map(|s| {
                    s.iter()
                        .enumerate()
                        .max_by(|a, b| a.1.total_cmp(b.1))
                        .map_or(BILOU_O, |(c, _)| c)
                })
                .collect(),
            BilouDecodeMode::ConstrainedDp => {
                let mut dp = vec![[-1e9f64; 5]; n];
                let mut back = vec![[BILOU_O; 5]; n];
                // Start of sentence can only begin O, B, or U.
                dp[0][BILOU_O] = emissions[0][BILOU_O];
                dp[0][BILOU_B] = emissions[0][BILOU_B];
                dp[0][BILOU_U] = emissions[0][BILOU_U];
                for i in 1..n {
                    let same_sent = tokens[i].sentence_id == tokens[i - 1].sentence_id;
                    for cur in 0..5 {
                        let mut best_v = -1e9f64;
                        let mut best_p = BILOU_O;
                        if !same_sent {
                            if cur == BILOU_I || cur == BILOU_L {
                                continue;
                            }
                            for prev in [BILOU_O, BILOU_L, BILOU_U] {
                                if dp[i - 1][prev] > best_v {
                                    best_v = dp[i - 1][prev];
                                    best_p = prev;
                                }
                            }
                        } else {
                            for (prev, &dp_val) in dp[i - 1].iter().enumerate() {
                                let v = dp_val + self.trans[prev][cur];
                                if v > best_v {
                                    best_v = v;
                                    best_p = prev;
                                }
                            }
                        }
                        dp[i][cur] = best_v + emissions[i][cur];
                        back[i][cur] = best_p;
                    }
                }
                let mut seq = vec![BILOU_O; n];
                let mut cur_tag = [BILOU_O, BILOU_L, BILOU_U]
                    .into_iter()
                    .max_by(|&a, &b| dp[n - 1][a].total_cmp(&dp[n - 1][b]))
                    .unwrap_or(BILOU_O);
                seq[n - 1] = cur_tag;
                for i in (1..n).rev() {
                    cur_tag = back[i][cur_tag];
                    seq[i - 1] = cur_tag;
                }
                seq
            }
        };

        let mut out = Vec::new();
        let mut i = 0usize;
        while i < n {
            match tags[i] {
                BILOU_U => {
                    let sc = (emissions[i][BILOU_U] - emissions[i][BILOU_O]) as f32;
                    out.push((
                        CandidateSpan {
                            start_byte: tokens[i].start_byte,
                            end_byte: tokens[i].end_byte,
                            tok_start: i as u32,
                            tok_end: (i + 1) as u32,
                            sentence_id: tokens[i].sentence_id,
                            origin: CandidateOrigin::NativeSlot,
                            pattern_id: u32::MAX,
                        },
                        sc,
                    ));
                    i += 1;
                }
                BILOU_B => {
                    let sid = tokens[i].sentence_id;
                    let mut j = i + 1;
                    while j < n
                        && tokens[j].sentence_id == sid
                        && (j - i) < MAX_SPAN_LEN
                        && tags[j] == BILOU_I
                    {
                        j += 1;
                    }
                    if j < n
                        && tokens[j].sentence_id == sid
                        && (j - i + 1) <= MAX_SPAN_LEN
                        && tags[j] == BILOU_L
                    {
                        let sc = ((emissions[i][BILOU_B] + emissions[j][BILOU_L]) * 0.5) as f32;
                        out.push((
                            CandidateSpan {
                                start_byte: tokens[i].start_byte,
                                end_byte: tokens[j].end_byte,
                                tok_start: i as u32,
                                tok_end: (j + 1) as u32,
                                sentence_id: sid,
                                origin: CandidateOrigin::NativeSlot,
                                pattern_id: u32::MAX,
                            },
                            sc,
                        ));
                        i = j + 1;
                    } else {
                        // Emit truncated close if greedy dropped `L`.
                        let end_idx = j - 1;
                        if end_idx > i {
                            out.push((
                                CandidateSpan {
                                    start_byte: tokens[i].start_byte,
                                    end_byte: tokens[end_idx].end_byte,
                                    tok_start: i as u32,
                                    tok_end: (end_idx + 1) as u32,
                                    sentence_id: sid,
                                    origin: CandidateOrigin::NativeSlot,
                                    pattern_id: u32::MAX,
                                },
                                0.0,
                            ));
                        }
                        i = j;
                    }
                }
                _ => i += 1,
            }
        }
        out
    }
}

// ---------------------------------------------------------------------------
// P4: Generalized Observation Geometry (`G0..G3`, `G_SHAM`)
// ---------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GeometryMode {
    G0Literal,
    G1Shape,
    G2Association,
    G3Hybrid,
    GSham,
}

impl GeometryMode {
    pub const ALL: [Self; 5] = [
        Self::G0Literal,
        Self::G1Shape,
        Self::G2Association,
        Self::G3Hybrid,
        Self::GSham,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::G0Literal => "G0_LITERAL",
            Self::G1Shape => "G1_SHAPE",
            Self::G2Association => "G2_ASSOCIATION",
            Self::G3Hybrid => "G3_HYBRID",
            Self::GSham => "G_SHAM",
        }
    }
}

pub struct GeometryProposer {
    /// Pair of left/right association classes observed bracketing grounded entities (`(left_cls, right_cls)`).
    pub circumfix_classes: BTreeSet<(u8, u8)>,
    pub left_classes: BTreeSet<u8>,
    pub right_classes: BTreeSet<u8>,
    pub sham_circumfix_classes: BTreeSet<(u8, u8)>,
    pub sham_left_classes: BTreeSet<u8>,
    pub sham_right_classes: BTreeSet<u8>,
    pub literal_class_collisions: usize,
    pub table_bytes: usize,
}

impl GeometryProposer {
    pub fn train(
        pop: &Population,
        budget: SeedBudget,
        acq_stats: &AcqSurfaceStats,
        base_vocab: &Vocab,
        policy: SentencePolicy,
    ) -> Self {
        let mut circumfix_classes = BTreeSet::new();
        let mut left_classes = BTreeSet::new();
        let mut right_classes = BTreeSet::new();
        let mut sham_circumfix_classes = BTreeSet::new();
        let mut sham_left_classes = BTreeSet::new();
        let mut sham_right_classes = BTreeSet::new();

        for &(di, mi) in &pop.seed_set(budget).items {
            let doc = &pop.docs[di];
            let m = &doc.mentions[mi];
            if !m.label.is_entity() {
                continue;
            }
            let mut v = base_vocab.fork();
            let (toks, _) = tokenize_with_policy(&doc.text, &mut v, policy);
            if let Some((ts, te)) =
                crate::stage_a::token_bounds_for_mention(&toks, m.start_byte, m.end_byte)
            {
                let sid = toks[ts].sentence_id;
                let lc = if ts > 0 && toks[ts - 1].sentence_id == sid {
                    acq_stats
                        .assoc_class_by_id
                        .get(&toks[ts - 1].norm_id)
                        .copied()
                } else {
                    None
                };
                let rc = if te < toks.len() && toks[te].sentence_id == sid {
                    acq_stats.assoc_class_by_id.get(&toks[te].norm_id).copied()
                } else {
                    None
                };
                if let Some(c) = lc {
                    left_classes.insert(c);
                }
                if let Some(c) = rc {
                    right_classes.insert(c);
                }
                if let (Some(l), Some(r)) = (lc, rc) {
                    circumfix_classes.insert((l, r));
                }

                let slc = if ts > 0 && toks[ts - 1].sentence_id == sid {
                    acq_stats
                        .sham_class_by_id
                        .get(&toks[ts - 1].norm_id)
                        .copied()
                } else {
                    None
                };
                let src = if te < toks.len() && toks[te].sentence_id == sid {
                    acq_stats.sham_class_by_id.get(&toks[te].norm_id).copied()
                } else {
                    None
                };
                if let Some(c) = slc {
                    sham_left_classes.insert(c);
                }
                if let Some(c) = src {
                    sham_right_classes.insert(c);
                }
                if let (Some(l), Some(r)) = (slc, src) {
                    sham_circumfix_classes.insert((l, r));
                }
            }
        }

        // Measure abstraction collisions: how many distinct acquisition vocabulary tokens collapse per class.
        let mut distinct_per_cls: BTreeMap<u8, usize> = BTreeMap::new();
        for &cls in acq_stats.assoc_class_by_id.values() {
            *distinct_per_cls.entry(cls).or_insert(0) += 1;
        }
        let literal_class_collisions = distinct_per_cls
            .values()
            .filter(|&&c| c > 1)
            .map(|&c| c - 1)
            .sum();

        let table_bytes = acq_stats.table_bytes_estimate
            + (circumfix_classes.len() * 2 + left_classes.len() + right_classes.len());

        Self {
            circumfix_classes,
            left_classes,
            right_classes,
            sham_circumfix_classes,
            sham_left_classes,
            sham_right_classes,
            literal_class_collisions,
            table_bytes,
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn propose_geometry(
        &self,
        mode: GeometryMode,
        proposer: &NativeProposer,
        acq_stats: &AcqSurfaceStats,
        bf: &BoundaryFieldModel,
        doc_text: &str,
        tokens: &[TokenSpan],
        cache: &BoundaryDocCache,
        policy: SentencePolicy,
    ) -> Vec<(CandidateSpan, f32)> {
        let mut out: Vec<(CandidateSpan, f32)> = Vec::new();
        if matches!(mode, GeometryMode::G0Literal | GeometryMode::G3Hybrid) {
            let (_, _, nat) = extract_native_candidates(proposer, doc_text, policy);
            for c in nat {
                out.push((c, 2.0));
            }
        }
        if matches!(mode, GeometryMode::G1Shape | GeometryMode::G3Hybrid) {
            self.emit_g1_shape(tokens, &cache.obs, bf, cache, &mut out);
        }
        if matches!(mode, GeometryMode::G2Association | GeometryMode::G3Hybrid) {
            self.emit_assoc_patterns(
                tokens,
                cache,
                bf,
                &acq_stats.assoc_class_by_id,
                &self.circumfix_classes,
                &self.left_classes,
                &self.right_classes,
                &mut out,
            );
        }
        if mode == GeometryMode::GSham {
            self.emit_assoc_patterns(
                tokens,
                cache,
                bf,
                &acq_stats.sham_class_by_id,
                &self.sham_circumfix_classes,
                &self.sham_left_classes,
                &self.sham_right_classes,
                &mut out,
            );
        }

        out.sort_unstable_by_key(|(c, _)| (c.start_byte, c.end_byte));
        out.dedup_by_key(|(c, _)| (c.start_byte, c.end_byte));
        out
    }

    fn emit_g1_shape(
        &self,
        tokens: &[TokenSpan],
        obs: &[TokenObs],
        bf: &BoundaryFieldModel,
        cache: &BoundaryDocCache,
        out: &mut Vec<(CandidateSpan, f32)>,
    ) {
        let n = tokens.len();
        for i in 0..n {
            let oi = obs[i];
            let sid = tokens[i].sentence_id;
            // 1) Delimiter-enclosed phrases (`"..."`, `(...)`, `[...]`, `` `...` ``, `, ...,`) up to length 6.
            if (oi.gap_before & ((1 << 0) | (1 << 1) | (1 << 3))) != 0 {
                let open_mask = oi.gap_before;
                for len in 1..=MAX_SPAN_LEN {
                    let j = i + len - 1;
                    if j >= n || tokens[j].sentence_id != sid {
                        break;
                    }
                    let oj = obs[j];
                    let enclosed = ((open_mask & (1 << 0)) != 0 && (oj.gap_after & (1 << 0)) != 0)
                        || ((open_mask & (1 << 1)) != 0 && (oj.gap_after & (1 << 2)) != 0)
                        || ((open_mask & (1 << 3)) != 0
                            && (oj.gap_after & (1 << 3)) != 0
                            && len <= 4);
                    if enclosed {
                        let sc = bf.score_interval(BfVariant::Bf3PlusCohesion, cache, i, j) + 1.1;
                        if sc >= -2.5 {
                            out.push((
                                CandidateSpan {
                                    start_byte: tokens[i].start_byte,
                                    end_byte: tokens[j].end_byte,
                                    tok_start: i as u32,
                                    tok_end: (j + 1) as u32,
                                    sentence_id: sid,
                                    origin: CandidateOrigin::NativeSlot,
                                    pattern_id: u32::MAX,
                                },
                                sc,
                            ));
                        }
                    }
                }
            }
            // 2) Orthographic / compound / hyphen / digit / capitalized chunks without hard-banning lowercase prepositional slots.
            let structural_start =
                (oi.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER | SHAPE_HAS_DIGIT)) != 0
                    || oi.has_hyphen
                    || (i > 0
                        && tokens[i - 1].sentence_id == sid
                        && obs[i - 1].lex_role == 2
                        && oi.lex_role != 3);
            if structural_start {
                for len in 1..=4usize {
                    let j = i + len - 1;
                    if j >= n || tokens[j].sentence_id != sid {
                        break;
                    }
                    let oj = obs[j];
                    let valid_end =
                        (oj.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER | SHAPE_HAS_DIGIT)) != 0
                            || oj.has_hyphen
                            || (oi.lex_role == 0
                                && oj.lex_role == 0
                                && len <= 3
                                && oi.freq_bucket <= 2);
                    if valid_end {
                        let sc = bf.score_interval(BfVariant::Bf0Structural, cache, i, j);
                        if sc >= 0.45 {
                            out.push((
                                CandidateSpan {
                                    start_byte: tokens[i].start_byte,
                                    end_byte: tokens[j].end_byte,
                                    tok_start: i as u32,
                                    tok_end: (j + 1) as u32,
                                    sentence_id: sid,
                                    origin: CandidateOrigin::NativeSlot,
                                    pattern_id: u32::MAX,
                                },
                                sc,
                            ));
                        }
                    }
                }
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn emit_assoc_patterns(
        &self,
        tokens: &[TokenSpan],
        cache: &BoundaryDocCache,
        bf: &BoundaryFieldModel,
        cls_map: &HashMap<u32, u8>,
        circ: &BTreeSet<(u8, u8)>,
        lefts: &BTreeSet<u8>,
        rights: &BTreeSet<u8>,
        out: &mut Vec<(CandidateSpan, f32)>,
    ) {
        let n = tokens.len();
        for i in 0..n {
            let sid = tokens[i].sentence_id;
            let lc = if i > 0 && tokens[i - 1].sentence_id == sid {
                cls_map.get(&tokens[i - 1].norm_id).copied()
            } else {
                None
            };
            let left_match = lc.is_some_and(|c| lefts.contains(&c));
            for len in 1..=MAX_SPAN_LEN {
                let j = i + len - 1;
                if j >= n || tokens[j].sentence_id != sid {
                    break;
                }
                let rc = if j + 1 < n && tokens[j + 1].sentence_id == sid {
                    cls_map.get(&tokens[j + 1].norm_id).copied()
                } else {
                    None
                };
                let circumfix_hit = match (lc, rc) {
                    (Some(l), Some(r)) => circ.contains(&(l, r)),
                    _ => false,
                };
                let right_match = rc.is_some_and(|c| rights.contains(&c));
                if circumfix_hit || ((left_match || right_match) && len <= 4) {
                    let base = bf.score_interval(BfVariant::Bf3PlusCohesion, cache, i, j);
                    let bonus = if circumfix_hit { 0.85 } else { 0.0 };
                    let gate = if circumfix_hit { -2.2 } else { -0.45 };
                    if base + bonus >= gate {
                        out.push((
                            CandidateSpan {
                                start_byte: tokens[i].start_byte,
                                end_byte: tokens[j].end_byte,
                                tok_start: i as u32,
                                tok_end: (j + 1) as u32,
                                sentence_id: sid,
                                origin: CandidateOrigin::NativeSlot,
                                pattern_id: u32::MAX,
                            },
                            base + bonus,
                        ));
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------------------
// P5: Bounded Boundary Repair (Shen et al. 2021 inspired, non-recursive)
// ---------------------------------------------------------------------------

#[derive(Default, Clone, Debug)]
pub struct RepairStats {
    pub seed_count: usize,
    pub repaired_generated: usize,
    pub duplicates_dropped: usize,
}

pub fn repair_candidates_bounded(
    seeds: &[CandidateSpan],
    tokens: &[TokenSpan],
    bf: &BoundaryFieldModel,
    cache: &BoundaryDocCache,
    score_cutoff: f32,
) -> (Vec<(CandidateSpan, f32)>, RepairStats) {
    let mut stats = RepairStats {
        seed_count: seeds.len(),
        ..RepairStats::default()
    };
    let n = tokens.len();
    let mut existing: BTreeSet<(u32, u32)> =
        seeds.iter().map(|s| (s.start_byte, s.end_byte)).collect();
    let mut repaired: Vec<(CandidateSpan, f32)> = Vec::new();

    // Collect candidate start/end token endpoints inside each sentence for endpoint recombination.
    let mut starts_by_sent: HashMap<u32, Vec<usize>> = HashMap::new();
    let mut ends_by_sent: HashMap<u32, Vec<usize>> = HashMap::new();
    for s in seeds {
        let ts = s.tok_start as usize;
        let te = s.tok_end as usize;
        if ts < n && te > ts && te <= n {
            starts_by_sent.entry(s.sentence_id).or_default().push(ts);
            ends_by_sent.entry(s.sentence_id).or_default().push(te - 1);
        }
    }

    let try_push = |i: usize,
                    j_incl: usize,
                    existing: &mut BTreeSet<(u32, u32)>,
                    repaired: &mut Vec<(CandidateSpan, f32)>,
                    stats: &mut RepairStats| {
        if i > j_incl || j_incl >= n || tokens[i].sentence_id != tokens[j_incl].sentence_id {
            return;
        }
        let len = j_incl - i + 1;
        if !(1..=MAX_SPAN_LEN).contains(&len) {
            return;
        }
        let sc = bf.score_interval(BfVariant::Bf3PlusCohesion, cache, i, j_incl);
        if sc < score_cutoff {
            return;
        }
        let sb = tokens[i].start_byte;
        let eb = tokens[j_incl].end_byte;
        if existing.insert((sb, eb)) {
            stats.repaired_generated += 1;
            repaired.push((
                CandidateSpan {
                    start_byte: sb,
                    end_byte: eb,
                    tok_start: i as u32,
                    tok_end: (j_incl + 1) as u32,
                    sentence_id: tokens[i].sentence_id,
                    origin: CandidateOrigin::NativeSlot,
                    pattern_id: u32::MAX,
                },
                sc,
            ));
        } else {
            stats.duplicates_dropped += 1;
        }
    };

    for s in seeds {
        let i = s.tok_start as usize;
        let j_incl = (s.tok_end as usize).saturating_sub(1);
        if i >= n || j_incl >= n || i > j_incl {
            continue;
        }
        // Bounded expand left 1..2, expand right 1..2
        if i >= 1 {
            try_push(i - 1, j_incl, &mut existing, &mut repaired, &mut stats);
        }
        if i >= 2 {
            try_push(i - 2, j_incl, &mut existing, &mut repaired, &mut stats);
        }
        try_push(i, j_incl + 1, &mut existing, &mut repaired, &mut stats);
        try_push(i, j_incl + 2, &mut existing, &mut repaired, &mut stats);
        // Bounded contract left 1 / contract right 1
        if i < j_incl {
            try_push(i + 1, j_incl, &mut existing, &mut repaired, &mut stats);
            try_push(i, j_incl - 1, &mut existing, &mut repaired, &mut stats);
        }
        // Bounded shift ±1
        if i >= 1 && j_incl >= 1 {
            try_push(i - 1, j_incl - 1, &mut existing, &mut repaired, &mut stats);
        }
        try_push(i + 1, j_incl + 1, &mut existing, &mut repaired, &mut stats);
    }

    // Recombine observed compatible start and end endpoints within same sentence (`1..=6` tokens).
    for (sid, mut starts) in starts_by_sent {
        if let Some(mut ends) = ends_by_sent.remove(&sid) {
            starts.sort_unstable();
            starts.dedup();
            ends.sort_unstable();
            ends.dedup();
            for &si in &starts {
                let e_idx = ends.partition_point(|&ej| ej < si);
                for &ej in &ends[e_idx..] {
                    if ej - si + 1 > MAX_SPAN_LEN {
                        break;
                    }
                    try_push(si, ej, &mut existing, &mut repaired, &mut stats);
                }
            }
        }
    }

    (repaired, stats)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::candidates::build_native_proposer;
    use crate::corpus_synth::{generate_population, Split};

    #[test]
    fn union_retains_all_p0_candidates_and_pattern_ids() {
        let p0 = vec![(
            CandidateSpan {
                start_byte: 10,
                end_byte: 25,
                tok_start: 2,
                tok_end: 4,
                sentence_id: 0,
                origin: CandidateOrigin::NativeSlot,
                pattern_id: 7,
            },
            1.0,
        )];
        let bf = vec![
            (
                CandidateSpan {
                    start_byte: 10,
                    end_byte: 25,
                    tok_start: 2,
                    tok_end: 4,
                    sentence_id: 0,
                    origin: CandidateOrigin::NativeSlot,
                    pattern_id: u32::MAX,
                },
                3.5,
            ),
            (
                CandidateSpan {
                    start_byte: 30,
                    end_byte: 45,
                    tok_start: 5,
                    tok_end: 7,
                    sentence_id: 0,
                    origin: CandidateOrigin::NativeSlot,
                    pattern_id: u32::MAX,
                },
                2.5,
            ),
        ];
        let u = union_proposals(&[(ORIG_P0_SLOT, p0), (ORIG_P2_BF, bf)]);
        assert_eq!(u.len(), 2);
        assert_eq!(u[0].span.pattern_id, 7);
        assert_eq!(u[0].origin_mask, ORIG_P0_SLOT | ORIG_P2_BF);
        assert_eq!(u[1].origin_mask, ORIG_P2_BF);
    }

    #[test]
    fn bilou_dp_decodes_valid_spans() {
        let pop = generate_population(101);
        let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
        let acq = AcqSurfaceStats::build_from_acquisition(&pop, &proposer.vocab, 32);
        let (bilou, _) = BilouModel::train(
            &pop,
            SeedBudget::S32,
            &acq,
            &proposer.vocab,
            SentencePolicy::V02Ascii,
        );
        let doc = &pop.docs[pop.docs_in_split(Split::Eval)[0]];
        let mut v = proposer.vocab.fork();
        let (toks, _) = tokenize_with_policy(&doc.text, &mut v, SentencePolicy::V02Ascii);
        let (obs, _) =
            crate::boundary_field::build_token_obs_and_prefix(&doc.text, &toks, &acq, &v);
        let res = bilou.propose(
            &toks,
            &obs,
            proposer.vocab.base_len(),
            BilouDecodeMode::ConstrainedDp,
        );
        assert!(!res.is_empty());
    }
}
