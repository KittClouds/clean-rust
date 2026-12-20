//! Stage M3/M4 Representational Refinements & Bounded Local Overlap Index (`C0..C4 + C5`).
//!
//! Preserves exact parent `C0..C4` packed keys (`Lane 0..5`) untouched and adds strictly
//! bounded generalization features under `Lane 6` (`C5` & invariant/affix/backoff channels)
//! alongside bounded `O(N L^2)` sorted local candidate-overlap indexing.

use crate::candidates::CandidateSpan;
use crate::features::{emit_candidate_features, pack_key, DocContext, FeatureLane, LaneMask};
use crate::token::{SHAPE_ALL_UPPER, SHAPE_HAS_DIGIT, SHAPE_UPPER_START};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ExtFeatureConfig {
    pub case_invariant_shape: bool,
    pub char_affixes: bool,
    pub context_backoff: bool,
    pub mask_surface_identity: bool,
    pub mask_orthography: bool,
    pub boundary_relations_c5: bool,
}

impl ExtFeatureConfig {
    pub const PARENT_EXACT: Self = Self {
        case_invariant_shape: false,
        char_affixes: false,
        context_backoff: false,
        mask_surface_identity: false,
        mask_orthography: false,
        boundary_relations_c5: false,
    };

    pub const GENERALIZED_FULL: Self = Self {
        case_invariant_shape: true,
        char_affixes: true,
        context_backoff: true,
        mask_surface_identity: false,
        mask_orthography: false,
        boundary_relations_c5: true,
    };

    pub const INVARIANT_MASKED_SURFACE: Self = Self {
        case_invariant_shape: true,
        char_affixes: true,
        context_backoff: true,
        mask_surface_identity: true,
        mask_orthography: false,
        boundary_relations_c5: true,
    };

    pub const INVARIANT_MASKED_ORTHO: Self = Self {
        case_invariant_shape: true,
        char_affixes: true,
        context_backoff: true,
        mask_surface_identity: false,
        mask_orthography: true,
        boundary_relations_c5: true,
    };
}

/// Lane 6 packed key helper for generalized/boundary extensions without colliding with `C0..C4` (`0..=5`).
#[inline]
pub const fn pack_ext_key(kind: u8, a: u32, b: u32) -> u64 {
    (6u64 << 60)
        | (((kind as u64) & 0xF) << 56)
        | (((a as u64) & 0x0FFF_FFFF) << 28)
        | ((b as u64) & 0x0FFF_FFFF)
}

#[inline]
fn hash_bytes_24(b: &[u8]) -> u32 {
    let mut h: u32 = 0x811c_9dc5;
    for &byte in b {
        h ^= byte.to_ascii_lowercase() as u32;
        h = h.wrapping_mul(0x0100_0193);
    }
    h & 0x00FF_FFFF
}

/// Bounded local candidate overlap index (`O(N L^2)` scan over sorted start offsets; never all-pairs).
pub struct LocalCandidateIndex {
    pub overlap_siblings: Vec<u16>,
    pub contained_by_longer: Vec<u16>,
    pub contains_shorter: Vec<u16>,
    pub shares_start_longer: Vec<u16>,
    pub shares_end_longer: Vec<u16>,
    pub total_pairs_evaluated: usize,
    pub total_overlapping_pairs: usize,
    pub max_local_overlap: usize,
}

impl LocalCandidateIndex {
    pub fn build(cands: &[CandidateSpan]) -> Self {
        let n = cands.len();
        let mut order: Vec<usize> = (0..n).collect();
        order.sort_unstable_by_key(|&i| (cands[i].start_byte, cands[i].end_byte));

        let mut overlap_siblings = vec![0u16; n];
        let mut contained_by_longer = vec![0u16; n];
        let mut contains_shorter = vec![0u16; n];
        let mut shares_start_longer = vec![0u16; n];
        let mut shares_end_longer = vec![0u16; n];
        let mut total_pairs_evaluated = 0usize;
        let mut total_overlapping_pairs = 0usize;

        for pos_a in 0..n {
            let ia = order[pos_a];
            let a = &cands[ia];
            for &ib in order.iter().take(n).skip(pos_a + 1) {
                let b = &cands[ib];
                if b.start_byte >= a.end_byte {
                    break; // sorted by start_byte => zero further overlaps!
                }
                total_pairs_evaluated += 1;
                if a.start_byte < b.end_byte && b.start_byte < a.end_byte {
                    total_overlapping_pairs += 1;
                    overlap_siblings[ia] = overlap_siblings[ia].saturating_add(1);
                    overlap_siblings[ib] = overlap_siblings[ib].saturating_add(1);
                    if a.start_byte <= b.start_byte && b.end_byte <= a.end_byte {
                        contains_shorter[ia] = contains_shorter[ia].saturating_add(1);
                        contained_by_longer[ib] = contained_by_longer[ib].saturating_add(1);
                        if a.start_byte == b.start_byte {
                            shares_start_longer[ib] = shares_start_longer[ib].saturating_add(1);
                        }
                        if a.end_byte == b.end_byte {
                            shares_end_longer[ib] = shares_end_longer[ib].saturating_add(1);
                        }
                    } else if b.start_byte <= a.start_byte && a.end_byte <= b.end_byte {
                        contains_shorter[ib] = contains_shorter[ib].saturating_add(1);
                        contained_by_longer[ia] = contained_by_longer[ia].saturating_add(1);
                        if b.start_byte == a.start_byte {
                            shares_start_longer[ia] = shares_start_longer[ia].saturating_add(1);
                        }
                        if b.end_byte == a.end_byte {
                            shares_end_longer[ia] = shares_end_longer[ia].saturating_add(1);
                        }
                    }
                }
            }
        }
        let max_local_overlap = overlap_siblings.iter().copied().max().unwrap_or(0) as usize;
        Self {
            overlap_siblings,
            contained_by_longer,
            contains_shorter,
            shares_start_longer,
            shares_end_longer,
            total_pairs_evaluated,
            total_overlapping_pairs,
            max_local_overlap,
        }
    }
}

#[inline]
pub fn emit_extended_features<F>(
    ctx: &DocContext<'_>,
    cand: &CandidateSpan,
    base_mask: LaneMask,
    cfg: ExtFeatureConfig,
    local_idx: Option<&LocalCandidateIndex>,
    mut emit: F,
) where
    F: FnMut(u64, f32),
{
    let effective_mask = {
        let mut m = base_mask;
        if cfg.mask_surface_identity {
            m = m.without(FeatureLane::C0Surface);
        }
        m
    };

    if cfg.mask_orthography {
        // Mask out C0Shape raw capitalization signals cleanly while retaining structural features.
        let m_no_shape = effective_mask.without(FeatureLane::C0Shape);
        emit_candidate_features(ctx, cand, m_no_shape, &mut emit);
    } else {
        emit_candidate_features(ctx, cand, effective_mask, &mut emit);
    }

    let ts = cand.tok_start as usize;
    let te = cand.tok_end as usize;
    let tokens = ctx.tokens;
    if ts >= te || te > tokens.len() {
        return;
    }

    // Sub-kind 0: Case-invariant shape signature (replaces capital dependence with morphology/span geometry).
    if cfg.case_invariant_shape {
        let len_b = (te - ts).min(6) as u32;
        let has_hyphen =
            ctx.text.as_bytes()[cand.start_byte as usize..cand.end_byte as usize].contains(&b'-');
        let has_digit = tokens[ts..te]
            .iter()
            .any(|t| (t.shape & SHAPE_HAS_DIGIT) != 0);
        let first_len_b =
            ((tokens[ts].end_byte - tokens[ts].start_byte) as usize).clamp(1, 12) as u32 / 3;
        let last_len_b = ((tokens[te - 1].end_byte - tokens[te - 1].start_byte) as usize)
            .clamp(1, 12) as u32
            / 3;
        emit(
            pack_ext_key(
                0,
                len_b,
                (u32::from(has_hyphen) << 1) | u32::from(has_digit),
            ),
            1.0,
        );
        emit(pack_ext_key(1, first_len_b, last_len_b), 1.0);
        // Case-independent lowercased start/end enclosure quotes or brackets
        let enclosed_quotes = cand.start_byte > 0
            && ctx.text[..cand.start_byte as usize]
                .chars()
                .next_back()
                .is_some_and(|c| matches!(c, '"' | '\u{201C}' | '[' | '(' | '`'));
        emit(pack_ext_key(2, u32::from(enclosed_quotes), len_b), 1.0);
    }

    // Sub-kind 3..6: Lowercased character affixes (2-char & 3-char prefixes/suffixes; UTF-8 safe byte slices of ASCII lower).
    if cfg.char_affixes && !cfg.mask_surface_identity {
        let first_s = &ctx.text[tokens[ts].start_byte as usize..tokens[ts].end_byte as usize];
        let last_s =
            &ctx.text[tokens[te - 1].start_byte as usize..tokens[te - 1].end_byte as usize];
        let fb = first_s.as_bytes();
        let lb = last_s.as_bytes();
        if fb.len() >= 2 {
            emit(pack_ext_key(3, hash_bytes_24(&fb[..2]), 0), 0.7);
            if fb.len() >= 3 {
                emit(pack_ext_key(3, hash_bytes_24(&fb[..3]), 1), 0.8);
            }
        }
        if lb.len() >= 2 {
            emit(pack_ext_key(4, hash_bytes_24(&lb[lb.len() - 2..]), 0), 0.7);
            if lb.len() >= 3 {
                emit(pack_ext_key(4, hash_bytes_24(&lb[lb.len() - 3..]), 1), 0.8);
            }
        }
        // Internal lowercase token 2-char suffix (detects relational/functional span words vs proper endings)
        if te - ts >= 2 {
            let mid =
                &ctx.text[tokens[ts + 1].start_byte as usize..tokens[ts + 1].end_byte as usize];
            if let Some(mword) = mid.split_whitespace().next() {
                if !mword.is_empty() && mword.len() <= 4 {
                    emit(
                        pack_ext_key(5, hash_bytes_24(mword.as_bytes()), (te - ts) as u32),
                        0.8,
                    );
                }
            }
        }
    }

    // Sub-kind 7..9: Coarse directional context role/shape backoff (invariant to marker synonym shifts).
    if cfg.context_backoff {
        let sid = (cand.sentence_id as usize).min(ctx.sent_token_bounds.len().saturating_sub(1));
        let (s_start, s_end) = ctx.sent_token_bounds[sid];
        if ts > s_start {
            let prev = &tokens[ts - 1];
            let p_word = ctx.vocab.token(prev.norm_id).unwrap_or("<oov>");
            let p_role = role_bucket(p_word, prev.shape);
            emit(pack_ext_key(7, 0, p_role), 1.0);
            if ts >= s_start + 2 {
                let p2 = &tokens[ts - 2];
                let p2_role = role_bucket(ctx.vocab.token(p2.norm_id).unwrap_or("<oov>"), p2.shape);
                emit(pack_ext_key(7, 1, (p2_role << 4) | p_role), 0.8);
            }
        } else {
            emit(pack_ext_key(7, 2, 1), 1.0); // sentence-initial candidate
        }
        if te < s_end {
            let nxt = &tokens[te];
            let n_word = ctx.vocab.token(nxt.norm_id).unwrap_or("<oov>");
            let n_role = role_bucket(n_word, nxt.shape);
            emit(pack_ext_key(8, 0, n_role), 1.0);
        } else {
            emit(pack_ext_key(8, 2, 1), 1.0);
        }
        // Check delimiter between span & right neighbor (comma/colon/paren indicates appositive/nested cue)
        let right_gap = if te < tokens.len() && cand.end_byte <= tokens[te].start_byte {
            &ctx.text[cand.end_byte as usize..tokens[te].start_byte as usize]
        } else {
            ""
        };
        let has_delim = right_gap
            .bytes()
            .any(|b| matches!(b, b',' | b':' | b';' | b')' | b']'));
        emit(
            pack_ext_key(9, u32::from(has_delim), (te - ts).min(6) as u32),
            1.0,
        );
    }

    // Sub-kind 10..12: C5 local boundary-relationship lane (`LocalCandidateIndex`, zero all-pairs).
    if cfg.boundary_relations_c5 {
        if let Some(lidx) = local_idx {
            // Find candidate index inside matching start/end via local_idx vectors if aligned.
            // Note: caller supplies `cand.pattern_id` or we pass candidate position via wrapper,
            // OR caller encodes local index directly when calling `emit_c5_for_idx`.
            let _ = lidx;
        }
    }
    let _ = pack_key(FeatureLane::C0Shape, 0, 0, 0);
}

#[inline]
pub fn emit_c5_boundary_features<F>(
    lidx: &LocalCandidateIndex,
    cand_idx: usize,
    cand: &CandidateSpan,
    mut emit: F,
) where
    F: FnMut(u64, f32),
{
    if cand_idx >= lidx.overlap_siblings.len() {
        return;
    }
    let ov = lidx.overlap_siblings[cand_idx].min(6) as u32;
    let wrapped = (lidx.contained_by_longer[cand_idx] > 0) as u32;
    let wraps = (lidx.contains_shorter[cand_idx] > 0) as u32;
    let sh_start = (lidx.shares_start_longer[cand_idx] > 0) as u32;
    let sh_end = (lidx.shares_end_longer[cand_idx] > 0) as u32;
    let len_b = (cand.tok_end.saturating_sub(cand.tok_start)).min(6);
    emit(pack_ext_key(10, ov, len_b), 1.0);
    emit(pack_ext_key(11, wrapped, wraps), 1.0);
    emit(pack_ext_key(12, sh_start, sh_end), 1.0);
}

#[inline]
fn role_bucket(lower_word: &str, shape: u8) -> u32 {
    if matches!(
        lower_word,
        "in" | "at" | "from" | "to" | "toward" | "near" | "inside" | "across" | "via"
    ) {
        return 1; // spatial/locative preposition
    }
    if matches!(
        lower_word,
        "named" | "called" | "known" | "dubbed" | "labeled" | "alias" | "of" | "by"
    ) {
        return 2; // naming/attribution marker
    }
    if matches!(
        lower_word,
        "said"
            | "warned"
            | "reported"
            | "signed"
            | "testified"
            | "confirmed"
            | "led"
            | "ran"
            | "transferred"
    ) {
        return 3; // agent/person action cue
    }
    if matches!(
        lower_word,
        "group"
            | "board"
            | "guild"
            | "council"
            | "committee"
            | "division"
            | "corp"
            | "agency"
            | "team"
            | "company"
    ) {
        return 4; // organization frame cue
    }
    if matches!(
        lower_word,
        "device"
            | "tool"
            | "system"
            | "module"
            | "vessel"
            | "unit"
            | "engine"
            | "valve"
            | "instrument"
    ) {
        return 5; // artifact cue
    }
    if matches!(
        lower_word,
        "a" | "an" | "the" | "some" | "any" | "no" | "never" | "not"
    ) {
        return 6; // determiner / negation (common-noun signal!)
    }
    if (shape & SHAPE_UPPER_START) != 0 || (shape & SHAPE_ALL_UPPER) != 0 {
        return 7; // capitalized neighbor
    }
    8
}
