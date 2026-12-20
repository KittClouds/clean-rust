//! Stage B (`P1` Exhaustive + `P2` DV-BF Boundary Field `BF0..BF5`).
//!
//! Computes token-level observation vectors `psi(i)` and cumulative prefix-sum arrays `P(i)` in a
//! single linear O(N) pass so bounded internal compatibility `h(i, j)` evaluates via
//! `F(i, j) = P(j+1) - P(i)` in O(1) time across up to `M = L*N - L(L-1)/2` intervals.
//!
//! Zero mandatory capitalization rules, zero OOV exclusions, and zero `Eval` contact during fitting.

use std::collections::HashMap;

use crate::candidates::{CandidateOrigin, CandidateSpan};
use crate::corpus_synth::{Population, SeedBudget, Split};
use crate::normalize;
use crate::sha256;
use crate::token::{
    tokenize_with_policy, SentencePolicy, TokenSpan, Vocab, SHAPE_ALL_UPPER, SHAPE_HAS_DIGIT,
    SHAPE_HAS_LOWER, SHAPE_MIXED_CASE, SHAPE_UPPER_START,
};

pub const MAX_SPAN_LEN: usize = 6;
/// Fixed collision-bounded direct table size for fast O(1) per-token boundary scoring.
pub const BF_FEAT_TABLE_DIM: usize = 8192;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum BfVariant {
    Bf0Structural,
    Bf1StartEndOnly,
    Bf2PlusLength,
    Bf3PlusCohesion,
    Bf4GatedJoin,
    Bf5ExhaustiveCheap,
}

impl BfVariant {
    pub const ALL: [Self; 6] = [
        Self::Bf0Structural,
        Self::Bf1StartEndOnly,
        Self::Bf2PlusLength,
        Self::Bf3PlusCohesion,
        Self::Bf4GatedJoin,
        Self::Bf5ExhaustiveCheap,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Bf0Structural => "BF0_STRUCTURAL",
            Self::Bf1StartEndOnly => "BF1_START_END",
            Self::Bf2PlusLength => "BF2_PLUS_LENGTH",
            Self::Bf3PlusCohesion => "BF3_PLUS_COHESION",
            Self::Bf4GatedJoin => "BF4_GATED_JOIN",
            Self::Bf5ExhaustiveCheap => "BF5_EXHAUSTIVE_CHEAP",
        }
    }
}

#[derive(Clone, Copy, Debug, Default)]
pub struct TokenObs {
    pub shape: u8,
    pub len_bucket: u8,
    pub freq_bucket: u8,
    pub sent_pos: u8,   // 0=sent_start, 1=sent_second, 2=mid, 3=sent_last
    pub gap_before: u8, // delimiter flags immediately preceding token
    pub gap_after: u8,  // delimiter flags immediately following token
    pub lex_role: u8,   // 1=clause_func, 2=prep_rel, 3=det, 4=conj_verb, 0=other
    pub has_hyphen: bool,
    pub is_title_or_upper: bool,
    pub coh_left_q: u8, // quantized acquisition bigram cohesion [i-1, i]
}

#[derive(Clone, Copy, Debug, Default)]
pub struct PrefixStats {
    pub clause_func_cnt: u32,
    pub det_cnt: u32,
    pub gap_punct_break_cnt: u32,
    pub cap_or_oov_cnt: u32,
    pub hyphen_or_digit_cnt: u32,
    pub bigram_coh_sum: u32,
}

/// Shared precomputed token observations + prefix arrays for one document scan.
pub struct BoundaryDocCache {
    pub obs: Vec<TokenObs>,
    pub prefix: Vec<PrefixStats>,
    pub start_scores: Vec<f32>,
    pub end_scores: Vec<f32>,
}

const CLAUSE_FUNCS: &[&str] = &[
    "who",
    "which",
    "that",
    "where",
    "when",
    "while",
    "because",
    "although",
    "if",
    "was",
    "were",
    "is",
    "are",
    "be",
    "been",
    "being",
    "has",
    "have",
    "had",
    "did",
    "does",
    "do",
    "will",
    "would",
    "can",
    "could",
    "should",
    "may",
    "might",
    "said",
    "wrote",
    "noted",
    "warned",
    "reported",
    "stated",
    "announced",
    "testified",
    "adjourned",
    "commanded",
    "passed",
    "operated",
    "mapped",
];

const PREP_ANCHORS: &[&str] = &[
    "in",
    "on",
    "at",
    "by",
    "from",
    "for",
    "of",
    "with",
    "into",
    "under",
    "beneath",
    "above",
    "across",
    "toward",
    "towards",
    "near",
    "past",
    "inside",
    "outside",
    "against",
    "without",
    "alongside",
    "regarding",
    "concerning",
    "named",
    "called",
    "namely",
    "via",
];

const DETERMINERS: &[&str] = &[
    "the", "a", "an", "our", "their", "this", "these", "every", "each",
];

fn gap_flags(slice: &str) -> u8 {
    let mut f = 0u8;
    for ch in slice.chars() {
        match ch {
            '"' | '\'' | '\u{201C}' | '\u{201D}' | '\u{2018}' | '\u{2019}' | '`' => f |= 1 << 0,
            '(' | '[' => f |= 1 << 1,
            ')' | ']' => f |= 1 << 2,
            ',' | ';' | ':' => f |= 1 << 3,
            '-' | '\u{2014}' | '\u{2013}' => f |= 1 << 4,
            '\n' => f |= 1 << 5,
            _ => {}
        }
    }
    f
}

fn classify_role(norm_tok: &str) -> u8 {
    if CLAUSE_FUNCS.contains(&norm_tok) {
        1
    } else if PREP_ANCHORS.contains(&norm_tok) {
        2
    } else if DETERMINERS.contains(&norm_tok) {
        3
    } else if matches!(norm_tok, "and" | "or" | "nor" | "neither") {
        4
    } else {
        0
    }
}

/// Statistics learned STRICTLY from unlabeled `Split::Acquisition` documents.
pub struct AcqSurfaceStats {
    pub unigram_counts: HashMap<u32, u32>,
    pub bigram_coh: HashMap<u64, u8>,
    pub roles_by_id: HashMap<u32, u8>,
    pub assoc_class_by_id: HashMap<u32, u8>,
    pub sham_class_by_id: HashMap<u32, u8>,
    pub num_classes: usize,
    pub total_tokens: u64,
    pub table_bytes_estimate: usize,
}

impl AcqSurfaceStats {
    pub fn build_from_acquisition(
        pop: &Population,
        base_vocab: &Vocab,
        num_classes: usize,
    ) -> Self {
        let mut unigram_counts: HashMap<u32, u32> = HashMap::new();
        let mut bigram_counts: HashMap<u64, u32> = HashMap::new();
        let mut roles_by_id: HashMap<u32, u8> = HashMap::new();
        let mut left_sig: HashMap<u32, [u32; 8]> = HashMap::new();
        let mut right_sig: HashMap<u32, [u32; 8]> = HashMap::new();
        let mut total_tokens = 0u64;

        for doc in pop.docs.iter().filter(|d| d.split == Split::Acquisition) {
            let mut v = base_vocab.fork();
            let (toks, _) = tokenize_with_policy(&doc.text, &mut v, SentencePolicy::V02Ascii);
            for (idx, t) in toks.iter().enumerate() {
                if t.norm_id < base_vocab.base_len() {
                    total_tokens += 1;
                    *unigram_counts.entry(t.norm_id).or_insert(0) += 1;
                    if let std::collections::hash_map::Entry::Vacant(e) =
                        roles_by_id.entry(t.norm_id)
                    {
                        let surf = &doc.text[t.start_byte as usize..t.end_byte as usize];
                        let n = normalize::normalize(surf);
                        let r = classify_role(&n);
                        if r != 0 {
                            e.insert(r);
                        }
                    }
                    if idx > 0
                        && toks[idx - 1].sentence_id == t.sentence_id
                        && toks[idx - 1].norm_id < base_vocab.base_len()
                    {
                        let p = toks[idx - 1].norm_id;
                        let bk = ((p as u64) << 32) | (t.norm_id as u64);
                        *bigram_counts.entry(bk).or_insert(0) += 1;
                        left_sig.entry(t.norm_id).or_insert([0; 8])[(p as usize) & 7] += 1;
                        right_sig.entry(p).or_insert([0; 8])[(t.norm_id as usize) & 7] += 1;
                    }
                }
            }
        }

        // Quantized PMI cohesion in 0..=255 for observed acquisition bigrams.
        let mut bigram_coh = HashMap::new();
        let tot = total_tokens.max(1) as f64;
        for (bk, &bc) in &bigram_counts {
            if bc >= 2 {
                let a = (bk >> 32) as u32;
                let b = (*bk & 0xFFFF_FFFF) as u32;
                let ca = unigram_counts.get(&a).copied().unwrap_or(1) as f64;
                let cb = unigram_counts.get(&b).copied().unwrap_or(1) as f64;
                let pmi = ((bc as f64 * tot) / (ca * cb)).max(1.0).ln();
                let q = ((pmi / 8.0).clamp(0.0, 1.0) * 255.0).round() as u8;
                if q > 0 {
                    bigram_coh.insert(*bk, q);
                }
            }
        }

        // Distributional token-association class `0..num_classes` from normalized left/right
        // contextual signatures + frequency bucket (Turian-style corpus-derived clusters, acquisition-only).
        let mut assoc_class_by_id = HashMap::new();
        let mut freq_buckets: [Vec<u32>; 4] = Default::default();
        for (&tid, &cnt) in &unigram_counts {
            let fb = if cnt <= 3 {
                1usize
            } else if cnt <= 25 {
                2
            } else {
                3
            };
            freq_buckets[fb].push(tid);
            let lsig = left_sig.get(&tid).copied().unwrap_or([0; 8]);
            let rsig = right_sig.get(&tid).copied().unwrap_or([0; 8]);
            // Deterministic dominant contextual signature projection into `num_classes`.
            let lmax = lsig
                .iter()
                .enumerate()
                .max_by_key(|&(_, v)| *v)
                .map_or(0, |(i, _)| i);
            let rmax = rsig
                .iter()
                .enumerate()
                .max_by_key(|&(_, v)| *v)
                .map_or(0, |(i, _)| i);
            let role = roles_by_id.get(&tid).copied().unwrap_or(0) as usize;
            let cls = ((role * 13 + lmax * 5 + rmax + fb * 3) % num_classes.max(1)) as u8;
            assoc_class_by_id.insert(tid, cls);
        }

        // G_SHAM: frequency-matched shuffled class assignments (`splitmix64` PRNG).
        let mut sham_class_by_id = HashMap::new();
        let mut seed = 0x5A17_BEEF_9901u64;
        for bucket in freq_buckets.iter().skip(1) {
            let mut ids = bucket.clone();
            ids.sort_unstable();
            let mut classes: Vec<u8> = ids.iter().map(|id| assoc_class_by_id[id]).collect();
            for k in (1..classes.len()).rev() {
                seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1);
                let j = (seed >> 33) as usize % (k + 1);
                classes.swap(k, j);
            }
            for (id, c) in ids.into_iter().zip(classes) {
                sham_class_by_id.insert(id, c);
            }
        }

        let table_bytes_estimate =
            unigram_counts.len() * 12 + bigram_coh.len() * 16 + assoc_class_by_id.len() * 8;
        Self {
            unigram_counts,
            bigram_coh,
            roles_by_id,
            assoc_class_by_id,
            sham_class_by_id,
            num_classes,
            total_tokens,
            table_bytes_estimate,
        }
    }

    pub fn freq_bucket(&self, norm_id: u32) -> u8 {
        match self.unigram_counts.get(&norm_id).copied().unwrap_or(0) {
            0 => 0,
            1..=3 => 1,
            4..=25 => 2,
            _ => 3,
        }
    }
}

#[derive(Clone)]
pub struct BoundaryFieldModel {
    pub w_start: Vec<f32>,
    pub w_end: Vec<f32>,
    pub bias_start: f32,
    pub bias_end: f32,
    pub len_bias: [f32; MAX_SPAN_LEN + 1],
    pub w_internal_clause: f32,
    pub w_internal_det: f32,
    pub w_internal_punct_break: f32,
    pub w_internal_coh: f32,
    pub gated_start_thresh: f32,
    pub gated_end_thresh: f32,
    pub bf_weights_bytes: usize,
    pub feature_schema_sha256: String,
}

#[inline]
fn bf_idx(salt: u64, v: u64) -> usize {
    let mut x = salt ^ v.wrapping_mul(0x9E37_79B9_7F4A_7C15);
    x ^= x >> 30;
    x = x.wrapping_mul(0xBF58_476D_1CE4_E5B9);
    x ^= x >> 27;
    (x as usize) & (BF_FEAT_TABLE_DIM - 1)
}

#[inline]
fn collect_pos_feats(
    tokens: &[TokenSpan],
    obs: &[TokenObs],
    i: usize,
    base_len: u32,
    buf: &mut Vec<usize>,
) {
    buf.clear();
    let o = obs[i];
    buf.push(bf_idx(1, o.shape as u64));
    buf.push(bf_idx(2, o.len_bucket as u64));
    buf.push(bf_idx(3, o.freq_bucket as u64));
    buf.push(bf_idx(4, o.sent_pos as u64));
    buf.push(bf_idx(5, o.gap_before as u64));
    buf.push(bf_idx(6, o.gap_after as u64));
    buf.push(bf_idx(7, o.lex_role as u64));
    buf.push(bf_idx(8, if o.has_hyphen { 1 } else { 0 }));
    if tokens[i].norm_id < base_len {
        buf.push(bf_idx(9, tokens[i].norm_id as u64));
    }

    // Immediate left context (same sentence).
    if i > 0 && tokens[i - 1].sentence_id == tokens[i].sentence_id {
        let lo = obs[i - 1];
        buf.push(bf_idx(10, lo.shape as u64));
        buf.push(bf_idx(11, lo.lex_role as u64));
        buf.push(bf_idx(12, lo.gap_after as u64));
        if tokens[i - 1].norm_id < base_len {
            buf.push(bf_idx(13, tokens[i - 1].norm_id as u64));
        }
        if i > 1 && tokens[i - 2].sentence_id == tokens[i].sentence_id {
            let lo2 = obs[i - 2];
            buf.push(bf_idx(14, lo2.lex_role as u64));
            if tokens[i - 2].norm_id < base_len {
                buf.push(bf_idx(15, tokens[i - 2].norm_id as u64));
            }
        }
    } else {
        buf.push(bf_idx(10, 999));
    }

    // Immediate right context (same sentence).
    if i + 1 < tokens.len() && tokens[i + 1].sentence_id == tokens[i].sentence_id {
        let ro = obs[i + 1];
        buf.push(bf_idx(20, ro.shape as u64));
        buf.push(bf_idx(21, ro.lex_role as u64));
        buf.push(bf_idx(22, ro.gap_before as u64));
        if tokens[i + 1].norm_id < base_len {
            buf.push(bf_idx(23, tokens[i + 1].norm_id as u64));
        }
        if i + 2 < tokens.len() && tokens[i + 2].sentence_id == tokens[i].sentence_id {
            let ro2 = obs[i + 2];
            buf.push(bf_idx(24, ro2.lex_role as u64));
            if tokens[i + 2].norm_id < base_len {
                buf.push(bf_idx(25, tokens[i + 2].norm_id as u64));
            }
        }
    } else {
        buf.push(bf_idx(20, 999));
    }

    // Joint shape x role / delimiter interactions.
    buf.push(bf_idx(30, ((o.shape as u64) << 8) | (o.freq_bucket as u64)));
    buf.push(bf_idx(
        31,
        ((o.gap_before as u64) << 8) | (o.gap_after as u64),
    ));
}

pub fn build_token_obs_and_prefix(
    text: &str,
    tokens: &[TokenSpan],
    stats: &AcqSurfaceStats,
    vocab: &Vocab,
) -> (Vec<TokenObs>, Vec<PrefixStats>) {
    let n = tokens.len();
    let mut obs = Vec::with_capacity(n);
    let mut prefix = Vec::with_capacity(n + 1);
    let mut acc = PrefixStats::default();
    prefix.push(acc);

    let bytes_len = text.len();
    for i in 0..n {
        let t = tokens[i];
        let surf = &text[t.start_byte as usize..t.end_byte as usize];
        let ch_len = surf.chars().count();
        let len_bucket = match ch_len {
            0..=1 => 0,
            2 => 1,
            3..=4 => 2,
            5..=8 => 3,
            _ => 4,
        };
        let has_hyphen = surf.contains('-') || surf.contains('_') || surf.contains('\u{2019}');
        let is_title_or_upper = (t.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER)) != 0;
        let freq_bucket = stats.freq_bucket(t.norm_id);

        let lex_role = if let Some(&r) = stats.roles_by_id.get(&t.norm_id) {
            r
        } else if (t.shape & SHAPE_HAS_LOWER) != 0 && (t.shape & SHAPE_UPPER_START) == 0 {
            let norm_str = vocab
                .token(t.norm_id)
                .map(|s| s.to_string())
                .unwrap_or_else(|| normalize::normalize(surf));
            classify_role(&norm_str)
        } else {
            0
        };

        let sent_pos = if i == 0 || tokens[i - 1].sentence_id != t.sentence_id {
            0
        } else if i + 1 == n || tokens[i + 1].sentence_id != t.sentence_id {
            3
        } else if i >= 2 && tokens[i - 2].sentence_id != t.sentence_id {
            1
        } else {
            2
        };

        let gap_before = if i > 0 && tokens[i - 1].sentence_id == t.sentence_id {
            let a = tokens[i - 1].end_byte as usize;
            let b = t.start_byte as usize;
            gap_flags(text.get(a..b).unwrap_or(""))
        } else {
            let mut lo = (t.start_byte as usize).saturating_sub(4);
            while lo > 0 && !text.is_char_boundary(lo) {
                lo -= 1;
            }
            gap_flags(text.get(lo..t.start_byte as usize).unwrap_or(""))
        };

        let gap_after = if i + 1 < n && tokens[i + 1].sentence_id == t.sentence_id {
            let a = t.end_byte as usize;
            let b = tokens[i + 1].start_byte as usize;
            gap_flags(text.get(a..b).unwrap_or(""))
        } else {
            let mut hi = (t.end_byte as usize + 4).min(bytes_len);
            while hi < bytes_len && !text.is_char_boundary(hi) {
                hi += 1;
            }
            gap_flags(text.get(t.end_byte as usize..hi).unwrap_or(""))
        };

        let coh_left_q = if i > 0 && tokens[i - 1].sentence_id == t.sentence_id {
            let bk = ((tokens[i - 1].norm_id as u64) << 32) | (t.norm_id as u64);
            stats.bigram_coh.get(&bk).copied().unwrap_or(0)
        } else {
            0
        };

        let tobs = TokenObs {
            shape: t.shape,
            len_bucket,
            freq_bucket,
            sent_pos,
            gap_before,
            gap_after,
            lex_role,
            has_hyphen,
            is_title_or_upper,
            coh_left_q,
        };
        obs.push(tobs);

        if lex_role == 1 || lex_role == 4 {
            acc.clause_func_cnt += 1;
        }
        if lex_role == 3 {
            acc.det_cnt += 1;
        }
        if i > 0
            && tokens[i - 1].sentence_id == t.sentence_id
            && (gap_before & ((1 << 3) | (1 << 5) | (1 << 0))) != 0
        {
            acc.gap_punct_break_cnt += 1;
        }
        if is_title_or_upper || freq_bucket <= 1 {
            acc.cap_or_oov_cnt += 1;
        }
        if has_hyphen || (t.shape & SHAPE_HAS_DIGIT) != 0 {
            acc.hyphen_or_digit_cnt += 1;
        }
        acc.bigram_coh_sum += coh_left_q as u32;
        prefix.push(acc);
    }

    (obs, prefix)
}

impl BoundaryFieldModel {
    pub fn train(
        pop: &Population,
        budget: SeedBudget,
        acq_stats: &AcqSurfaceStats,
        base_vocab: &Vocab,
        policy: SentencePolicy,
    ) -> Self {
        let mut w_s_avg = vec![0.0f64; BF_FEAT_TABLE_DIM];
        let mut w_e_avg = vec![0.0f64; BF_FEAT_TABLE_DIM];
        let mut w_s = vec![0.0f64; BF_FEAT_TABLE_DIM];
        let mut w_e = vec![0.0f64; BF_FEAT_TABLE_DIM];
        let mut b_s = 0.0f64;
        let mut b_s_avg = 0.0f64;
        let mut b_e = 0.0f64;
        let mut b_e_avg = 0.0f64;
        let mut len_hist_pos = [0usize; MAX_SPAN_LEN + 1];
        let mut len_hist_tot = [0usize; MAX_SPAN_LEN + 1];

        let seed = pop.seed_set(budget);
        let mut doc_starts_ends: HashMap<usize, (Vec<usize>, Vec<usize>)> = HashMap::new();
        for &(di, mi) in &seed.items {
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
                let entry = doc_starts_ends.entry(di).or_default();
                entry.0.push(ts);
                entry.1.push(te - 1);
                let l = (te - ts).min(MAX_SPAN_LEN);
                len_hist_pos[l] += 1;
            }
        }

        let mut doc_keys: Vec<usize> = doc_starts_ends.keys().copied().collect();
        doc_keys.sort_unstable();

        // Pre-cache doc token obs cleanly for seeded acquisition training epochs.
        let mut samples = Vec::new();
        for di in doc_keys {
            let doc = &pop.docs[di];
            let mut v = base_vocab.fork();
            let (toks, _) = tokenize_with_policy(&doc.text, &mut v, policy);
            let (obs, _) = build_token_obs_and_prefix(&doc.text, &toks, acq_stats, base_vocab);
            let (starts, ends) = &doc_starts_ends[&di];
            samples.push((toks, obs, starts.clone(), ends.clone()));
            let tot = len_hist_pos.iter().sum::<usize>().max(1);
            for slot in len_hist_tot.iter_mut().take(MAX_SPAN_LEN + 1).skip(1) {
                *slot += tot;
            }
        }

        let mut fbuf = Vec::with_capacity(32);
        let mut steps = 0usize;
        let total_steps = (samples.len() * 6).max(1) as f64;
        for _epoch in 0..6usize {
            for (toks, obs, starts, ends) in &samples {
                for i in 0..toks.len() {
                    let y_s = starts.contains(&i);
                    let y_e = ends.contains(&i);
                    // Balance dense background tokens deterministically (keep all positives + ~1/3 negatives).
                    if !y_s && !y_e && (i % 3 != 0) {
                        continue;
                    }
                    collect_pos_feats(toks, obs, i, base_vocab.base_len(), &mut fbuf);
                    let ps: f64 = b_s + fbuf.iter().map(|&idx| w_s[idx]).sum::<f64>();
                    let pe: f64 = b_e + fbuf.iter().map(|&idx| w_e[idx]).sum::<f64>();
                    let prob_s = 1.0 / (1.0 + (-ps.clamp(-12.0, 12.0)).exp());
                    let prob_e = 1.0 / (1.0 + (-pe.clamp(-12.0, 12.0)).exp());

                    let gs = if y_s { 1.0 } else { 0.0 } - prob_s;
                    let ge = if y_e { 1.0 } else { 0.0 } - prob_e;
                    let lr = 0.22;
                    let l2 = 1e-4;
                    b_s += lr * gs;
                    b_e += lr * ge;
                    b_s_avg += b_s;
                    b_e_avg += b_e;
                    for &idx in &fbuf {
                        w_s[idx] = w_s[idx] * (1.0 - lr * l2) + lr * gs;
                        w_e[idx] = w_e[idx] * (1.0 - lr * l2) + lr * ge;
                        w_s_avg[idx] += w_s[idx];
                        w_e_avg[idx] += w_e[idx];
                    }
                    steps += 1;
                }
            }
        }
        let inv = 1.0 / (steps.max(1) as f64);
        let _ = total_steps;
        let w_start: Vec<f32> = w_s_avg
            .into_iter()
            .map(|v| (v * inv).clamp(-6.0, 6.0) as f32)
            .collect();
        let w_end: Vec<f32> = w_e_avg
            .into_iter()
            .map(|v| (v * inv).clamp(-6.0, 6.0) as f32)
            .collect();

        // Empirical log-length preference from grounded S_budget spans (smoothed).
        let pos_sum: f64 = len_hist_pos[1..=MAX_SPAN_LEN].iter().sum::<usize>() as f64 + 6.0;
        let mut len_bias = [0.0f32; MAX_SPAN_LEN + 1];
        for (l, item) in len_bias.iter_mut().enumerate().skip(1) {
            let p = (len_hist_pos[l] as f64 + 1.0) / pos_sum;
            *item = (p.ln() * 0.35 + 0.85) as f32;
        }

        let mut h = sha256::Hasher::new();
        for v in &w_start {
            h.update(&v.to_le_bytes());
        }
        for v in &w_end {
            h.update(&v.to_le_bytes());
        }
        let feature_schema_sha256 = sha256::hex(&h.finalize());
        let bf_weights_bytes = (w_start.len() + w_end.len()) * 4 + 48;

        Self {
            w_start,
            w_end,
            bias_start: (b_s_avg * inv) as f32,
            bias_end: (b_e_avg * inv) as f32,
            len_bias,
            w_internal_clause: -2.4,
            w_internal_det: -1.1,
            w_internal_punct_break: -2.6,
            w_internal_coh: 0.008,
            gated_start_thresh: -2.6,
            gated_end_thresh: -2.6,
            bf_weights_bytes,
            feature_schema_sha256,
        }
    }

    pub fn prepare_doc(
        &self,
        text: &str,
        tokens: &[TokenSpan],
        acq_stats: &AcqSurfaceStats,
        vocab: &Vocab,
        base_len: u32,
    ) -> BoundaryDocCache {
        let (obs, prefix) = build_token_obs_and_prefix(text, tokens, acq_stats, vocab);
        let n = tokens.len();
        let mut start_scores = vec![0.0f32; n];
        let mut end_scores = vec![0.0f32; n];
        let mut fbuf = Vec::with_capacity(32);

        for i in 0..n {
            collect_pos_feats(tokens, &obs, i, base_len, &mut fbuf);
            let mut s = self.bias_start;
            let mut e = self.bias_end;
            for &idx in &fbuf {
                s += self.w_start[idx];
                e += self.w_end[idx];
            }
            start_scores[i] = s;
            end_scores[i] = e;
        }

        BoundaryDocCache {
            obs,
            prefix,
            start_scores,
            end_scores,
        }
    }

    /// Constant-time O(1) internal segment score `S(i, j)` via cumulative prefix differences
    /// `F(i, j) = P(j+1) - P(i)`. `i` and `j` are inclusive token indices (`i <= j`).
    #[inline]
    pub fn score_interval(
        &self,
        variant: BfVariant,
        cache: &BoundaryDocCache,
        i: usize,
        j: usize,
    ) -> f32 {
        let len = (j - i + 1).min(MAX_SPAN_LEN);
        if variant == BfVariant::Bf0Structural {
            return self.score_bf0_structural(cache, i, j);
        }
        let mut s = cache.start_scores[i] + cache.end_scores[j];
        if matches!(
            variant,
            BfVariant::Bf2PlusLength
                | BfVariant::Bf3PlusCohesion
                | BfVariant::Bf4GatedJoin
                | BfVariant::Bf5ExhaustiveCheap
        ) {
            s += self.len_bias[len];
        }
        if matches!(
            variant,
            BfVariant::Bf3PlusCohesion | BfVariant::Bf4GatedJoin | BfVariant::Bf5ExhaustiveCheap
        ) {
            // F(i, j) = P(j+1) - P(i)
            let p_lo = &cache.prefix[i];
            let p_hi = &cache.prefix[j + 1];
            let clause_cnt = p_hi.clause_func_cnt - p_lo.clause_func_cnt;
            let det_cnt = p_hi.det_cnt - p_lo.det_cnt;
            let gap_breaks =
                (p_hi.gap_punct_break_cnt - cache.prefix[i + 1].gap_punct_break_cnt) as f32;
            let coh_sum = (p_hi.bigram_coh_sum - cache.prefix[i + 1].bigram_coh_sum) as f32;
            s += clause_cnt as f32 * self.w_internal_clause;
            s += det_cnt as f32 * self.w_internal_det;
            s += gap_breaks * self.w_internal_punct_break;
            s += coh_sum * self.w_internal_coh;
            // Mild preference if span ends cleanly on an acquisition-rare or non-determiner token.
            if cache.obs[j].lex_role == 3 || cache.obs[i].lex_role == 1 {
                s -= 1.25;
            }
        }
        s
    }

    #[inline]
    fn score_bf0_structural(&self, cache: &BoundaryDocCache, i: usize, j: usize) -> f32 {
        let oi = cache.obs[i];
        let oj = cache.obs[j];
        let len = j - i + 1;
        let p_lo = &cache.prefix[i];
        let p_hi = &cache.prefix[j + 1];

        let mut s = 0.0f32;
        if oi.is_title_or_upper {
            s += 0.95;
        }
        if oj.is_title_or_upper {
            s += 0.95;
        }
        if oi.freq_bucket == 0 || oj.freq_bucket == 0 {
            s += 0.65;
        }
        if (oi.shape & (SHAPE_HAS_DIGIT | SHAPE_MIXED_CASE | SHAPE_ALL_UPPER)) != 0
            || oi.has_hyphen
            || oj.has_hyphen
            || (oj.shape & SHAPE_HAS_DIGIT) != 0
        {
            s += 1.05;
        }
        // Quote/paren/bracket/backtick enclosure!
        if (oi.gap_before & ((1 << 0) | (1 << 1))) != 0
            && (oj.gap_after & ((1 << 0) | (1 << 2))) != 0
        {
            s += 1.85;
        }
        // Preceded by preposition or followed by relative/appositive cue, without hard capitalization!
        if oi.lex_role == 2 || oj.lex_role == 1 {
            s -= 1.6;
        }
        let gap_breaks = p_hi.gap_punct_break_cnt - cache.prefix[i + 1].gap_punct_break_cnt;
        let clauses = p_hi.clause_func_cnt - p_lo.clause_func_cnt;
        if gap_breaks > 0 {
            s -= 2.4 * gap_breaks as f32;
        }
        if clauses > 0 {
            s -= 2.2 * clauses as f32;
        }
        if len >= 2 && (p_hi.cap_or_oov_cnt - p_lo.cap_or_oov_cnt) as usize == len {
            s += 0.8;
        }
        if len == 2 && (oi.gap_before & (1 << 3)) != 0 && (oj.gap_after & (1 << 3)) != 0 {
            s += 0.9; // appositive `, Span ,`
        }
        // Lowercase phrases preceded by prepositions or closed quotes stay admissible.
        if (oi.gap_before & (1 << 0)) != 0 && (oi.shape & SHAPE_HAS_LOWER) != 0 {
            s += 0.5;
        }
        s - (len as f32 - 2.0).abs() * 0.12
    }

    pub fn propose_scored(
        &self,
        variant: BfVariant,
        tokens: &[TokenSpan],
        cache: &BoundaryDocCache,
        score_threshold: f32,
        max_candidates_cap: Option<usize>,
    ) -> (Vec<(CandidateSpan, f32)>, usize, usize) {
        let n = tokens.len();
        let mut raw: Vec<(CandidateSpan, f32)> = Vec::new();
        let mut eval_count = 0usize;

        if variant == BfVariant::Bf4GatedJoin {
            let mut active_starts = Vec::new();
            let mut active_ends = Vec::new();
            for idx in 0..n {
                if cache.start_scores[idx] >= self.gated_start_thresh {
                    active_starts.push(idx);
                }
                if cache.end_scores[idx] >= self.gated_end_thresh {
                    active_ends.push(idx);
                }
            }
            for &i in &active_starts {
                let sid = tokens[i].sentence_id;
                let e_start = active_ends.partition_point(|&j| j < i);
                for &j in &active_ends[e_start..] {
                    if j - i + 1 > MAX_SPAN_LEN || tokens[j].sentence_id != sid {
                        break;
                    }
                    eval_count += 1;
                    let sc = self.score_interval(variant, cache, i, j);
                    if sc >= score_threshold {
                        raw.push((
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
        } else {
            for i in 0..n {
                let sid = tokens[i].sentence_id;
                let max_j = (i + MAX_SPAN_LEN).min(n);
                for j in i..max_j {
                    if tokens[j].sentence_id != sid {
                        break;
                    }
                    eval_count += 1;
                    let sc = self.score_interval(variant, cache, i, j);
                    if sc >= score_threshold {
                        raw.push((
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

        let mut deferred = 0usize;
        if let Some(cap) = max_candidates_cap {
            if raw.len() > cap {
                raw.sort_unstable_by(|a, b| {
                    b.1.total_cmp(&a.1)
                        .then_with(|| a.0.start_byte.cmp(&b.0.start_byte))
                        .then_with(|| a.0.end_byte.cmp(&b.0.end_byte))
                });
                deferred = raw.len() - cap;
                raw.truncate(cap);
            }
        }
        raw.sort_unstable_by_key(|(c, _)| (c.start_byte, c.end_byte));
        (raw, eval_count, deferred)
    }
}

#[inline]
pub fn theoretical_interval_upper_bound(n: usize, max_len: usize) -> usize {
    if n < max_len {
        return n * (n + 1) / 2;
    }
    max_len * n - (max_len * (max_len - 1)) / 2
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::corpus_synth::generate_population;

    #[test]
    fn upper_bound_formula_matches_shortrun_math_26179_6() {
        assert_eq!(theoretical_interval_upper_bound(26_179, 6), 157_059);
    }

    #[test]
    fn bf_trains_and_scores_prefix_consistently() {
        let pop = generate_population(101);
        let mut vocab = Vocab::from_tokens(Vec::new());
        for d in pop
            .docs
            .iter()
            .filter(|d| matches!(d.split, Split::Acquisition | Split::Qualification))
        {
            let _ = tokenize_with_policy(&d.text, &mut vocab, SentencePolicy::V02Ascii);
        }
        vocab.seal_base();
        let acq = AcqSurfaceStats::build_from_acquisition(&pop, &vocab, 32);
        let bf = BoundaryFieldModel::train(
            &pop,
            SeedBudget::S32,
            &acq,
            &vocab,
            SentencePolicy::V02Ascii,
        );

        let eval_doc = &pop.docs[pop.docs_in_split(Split::Eval)[0]];
        let mut v = vocab.fork();
        let (toks, _) = tokenize_with_policy(&eval_doc.text, &mut v, SentencePolicy::V02Ascii);
        let cache = bf.prepare_doc(&eval_doc.text, &toks, &acq, &v, vocab.base_len());
        let (gated, _, _) = bf.propose_scored(BfVariant::Bf4GatedJoin, &toks, &cache, -2.0, None);
        let (exh, evals, _) =
            bf.propose_scored(BfVariant::Bf5ExhaustiveCheap, &toks, &cache, -2.0, None);
        assert!(evals <= theoretical_interval_upper_bound(toks.len(), 6));
        assert!(exh.len() >= gated.len());
    }
}
