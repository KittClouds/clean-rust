//! DV-RV-01 Exact Recognition Frontend & Integrated Operational Engine (`ExactFrontendWorkspace`).
//!
//! Eliminates redundant document canonicalization, tokenization, `BTreeMap` union allocations,
//! and unused `LocalCandidateIndex` construction while preserving 100% bit-identical tokens,
//! candidate byte/token intervals, `pattern_id`s, and `P6_UNION_B02` semantics.

use std::time::Instant;

use crate::alex::ScanStats;
use crate::boundary_field::BfVariant;
use crate::candidates::{match_slot_patterns, CandidateOrigin, CandidateSpan, NativeProposer};
use crate::features::DocContext;
use crate::frontier_and_eval::RidgeSystem;
use crate::head_abi::{ComposedCapsule, ExecutedSpan, HeadSpecificUniverse};
use crate::kernel::{
    execute_operational_prepared, KernelScratch, KernelTables, LookupBackend,
};
use crate::normalize::source_char_end;
use crate::proposers_ext::{
    repair_candidates_bounded, GeometryMode, ORIG_P0_LEX, ORIG_P0_SLOT, ORIG_P2_BF, ORIG_P4_ASSOC,
    ORIG_P4_SHAPE, ORIG_P5_REPAIR,
};
use crate::token::{shape_flags, SentencePolicy, TokenSpan, Vocab};

#[inline(always)]
fn is_joiner(ch: char) -> bool {
    matches!(ch, '\'' | '-' | '\u{00B7}' | '.' | '_' | '/' | '#' | '&')
}

#[inline(always)]
fn fold_char(ch: char) -> char {
    match ch {
        '\u{2019}' | '\u{2018}' => '\'',
        '\u{2013}' | '\u{2014}' => '-',
        _ => ch.to_ascii_lowercase(),
    }
}

#[inline(always)]
fn kept_char(ch: char) -> bool {
    ch.is_alphanumeric() || is_joiner(ch)
}

/// Canonicalize `text` into reusable `(canon, offsets)` buffers with 100% bit-parity
/// against `crate::normalize::canonicalize`.
pub fn canonicalize_into(text: &str, output: &mut String, offsets: &mut Vec<u32>) {
    output.clear();
    output.reserve(text.len());
    offsets.clear();
    offsets.reserve(text.len() + 1);
    let mut pending_space = false;
    for (at, ch) in text.char_indices() {
        let mapped = fold_char(ch);
        if kept_char(mapped) {
            if pending_space && !output.is_empty() {
                output.push(' ');
                offsets.push(at as u32);
            }
            pending_space = false;
            output.push(mapped);
            offsets.extend(std::iter::repeat_n(at as u32, mapped.len_utf8()));
        } else {
            pending_space = true;
        }
    }
    offsets.push(text.len() as u32);
}

/// Compute sentence ranges into reusable `ranges` buffer with 100% bit-parity
/// against `crate::token::sentence_ranges_with_policy`.
pub fn sentence_ranges_with_policy_into(
    text: &str,
    policy: SentencePolicy,
    ranges: &mut Vec<(u32, u32)>,
) {
    ranges.clear();
    let bytes = text.as_bytes();
    let mut start = 0usize;
    let mut i = 0usize;
    while i < bytes.len() {
        let b = bytes[i];
        if matches!(b, b'.' | b'!' | b'?') {
            let mut j = i + 1;
            while j < bytes.len() && matches!(bytes[j], b'.' | b'!' | b'?') {
                j += 1;
            }
            loop {
                if j >= bytes.len() {
                    break;
                }
                if matches!(bytes[j], b'"' | b'\'' | b')' | b']') {
                    j += 1;
                    continue;
                }
                if policy == SentencePolicy::UnicodeClosingQuotes {
                    if let Some(ch) = text.get(j..).and_then(|s| s.chars().next()) {
                        if matches!(ch, '\u{201D}' | '\u{2019}' | '\u{00BB}' | '\u{203A}') {
                            j += ch.len_utf8();
                            continue;
                        }
                    }
                }
                break;
            }
            if j >= bytes.len() || bytes[j].is_ascii_whitespace() {
                let end = j;
                if end > start {
                    ranges.push((start as u32, end as u32));
                }
                start = end;
                i = j;
                continue;
            }
        }
        if b == b'\n' {
            let mut j = i + 1;
            let mut newlines = 1usize;
            while j < bytes.len() && matches!(bytes[j], b'\n' | b'\r' | b' ' | b'\t') {
                if bytes[j] == b'\n' {
                    newlines += 1;
                }
                j += 1;
            }
            if newlines >= 2 || j >= bytes.len() {
                let end = i;
                if end > start {
                    ranges.push((start as u32, end as u32));
                }
                start = j;
                i = j;
                continue;
            }
        }
        i += 1;
    }
    if start < text.len() {
        ranges.push((start as u32, text.len() as u32));
    }
}

/// Tokenize canonical stream into reusable `(tokens, ranges)` buffers with 100% bit-parity
/// against `crate::token::tokenize_canonical_with_policy`.
pub fn tokenize_canonical_into(
    text: &str,
    canon: &str,
    offsets: &[u32],
    vocab: &mut Vocab,
    policy: SentencePolicy,
    tokens: &mut Vec<TokenSpan>,
    ranges: &mut Vec<(u32, u32)>,
) {
    sentence_ranges_with_policy_into(text, policy, ranges);
    tokens.clear();
    tokens.reserve(canon.len() / 5 + 16);
    let bytes = canon.as_bytes();
    let mut i = 0usize;
    let mut sentence_cursor = 0usize;
    while i < bytes.len() {
        while i < bytes.len() && bytes[i] == b' ' {
            i += 1;
        }
        if i >= bytes.len() {
            break;
        }
        let start = i;
        while i < bytes.len() && bytes[i] != b' ' {
            i += 1;
        }
        let end = i;
        let raw = &canon[start..end];
        let source_start = offsets[start];
        while sentence_cursor + 1 < ranges.len() && ranges[sentence_cursor + 1].0 <= source_start {
            sentence_cursor += 1;
        }
        let sentence_id = sentence_cursor as u32;
        let full_source_end = source_char_end(text, offsets[end - 1]);
        let sentence_final = ranges
            .get(sentence_id as usize)
            .is_some_and(|&(_, range_end)| range_end == full_source_end);
        let mut identity_end = end;
        if sentence_final {
            while identity_end > start
                && matches!(canon.as_bytes()[identity_end - 1], b'.' | b'!' | b'?')
            {
                identity_end -= 1;
            }
        }
        let identity = if identity_end > start {
            &canon[start..identity_end]
        } else {
            raw
        };
        let source_end = if identity_end > start {
            source_char_end(text, offsets[identity_end - 1])
        } else {
            full_source_end
        };
        let norm_id = vocab.intern(identity);
        let surface = text
            .get(source_start as usize..source_end as usize)
            .unwrap_or(identity);
        let shape = shape_flags(surface);
        tokens.push(TokenSpan {
            start_byte: source_start,
            end_byte: source_end,
            norm_id,
            shape,
            sentence_id,
        });
    }
}

#[inline]
fn token_span_for_bytes_bsearch(
    tokens: &[TokenSpan],
    start_byte: u32,
    end_byte: u32,
) -> Option<(usize, usize)> {
    let first = tokens.partition_point(|t| t.start_byte < start_byte);
    if first >= tokens.len() || tokens[first].end_byte > end_byte {
        return None;
    }
    let mut last = first;
    while last + 1 < tokens.len() && tokens[last + 1].end_byte <= end_byte {
        last += 1;
    }
    Some((first, last + 1))
}

#[derive(Clone, Debug)]
struct UnionRawItem {
    seq: usize,
    span: CandidateSpan,
    mask: u16,
    score: f32,
}

/// Reusable scratch vectors for `DocContext` construction so `ExactFrontendWorkspace`
/// stays immutably borrowed while `DocContext` is active.
#[derive(Clone, Debug, Default)]
pub struct DocContextScratch {
    pub sent_token_bounds: Vec<(usize, usize)>,
    pub sent_to_section: Vec<usize>,
    pub sent_negated: Vec<bool>,
}

impl DocContextScratch {
    pub fn byte_size(&self) -> usize {
        self.sent_token_bounds.capacity() * std::mem::size_of::<(usize, usize)>()
            + self.sent_to_section.capacity() * std::mem::size_of::<usize>()
            + self.sent_negated.capacity()
    }
}

/// Reusable scratch workspace for exact recognition frontend (`canonicalize` + `tokenize` + `P6` + `DocContext`).
///
/// Key optimizations (all 100% bit-exact):
/// 1. Single canonicalize + tokenize pass per scan (eliminates the redundant pass inside `propose_p6_raw`).
/// 2. Reusable buffers across scans (`canon`, `offsets`, `sents`, `toks`, `p0_*`, `union_items`, `spans`, `DocContextScratch`).
/// 3. `O(log N)` binary search `token_span_for_bytes_bsearch` for `TrainLexicon` hits.
/// 4. Sort + linear fold over reusable `Vec<UnionRawItem>` instead of `BTreeMap` node allocations.
/// 5. Skips constructing unused `LocalCandidateIndex` in operational mode.
pub struct ExactFrontendWorkspace {
    pub canon: String,
    pub offsets: Vec<u32>,
    pub sents: Vec<(u32, u32)>,
    pub toks: Vec<TokenSpan>,
    p0_slot: Vec<(CandidateSpan, f32)>,
    p0_lex: Vec<(CandidateSpan, f32)>,
    seeds_for_repair: Vec<CandidateSpan>,
    union_items: Vec<UnionRawItem>,
    pub spans: Vec<CandidateSpan>,
}

impl Default for ExactFrontendWorkspace {
    fn default() -> Self {
        Self::new()
    }
}

impl ExactFrontendWorkspace {
    pub fn new() -> Self {
        Self {
            canon: String::new(),
            offsets: Vec::new(),
            sents: Vec::new(),
            toks: Vec::new(),
            p0_slot: Vec::new(),
            p0_lex: Vec::new(),
            seeds_for_repair: Vec::new(),
            union_items: Vec::new(),
            spans: Vec::new(),
        }
    }

    fn extract_p0_from_prepared(&mut self, proposer: &NativeProposer, text: &str) {
        let mut a0_stats = ScanStats::default();
        let lex_hits =
            proposer
                .train_lexicon
                .scan_canonical(text, &self.canon, &self.offsets, &mut a0_stats);

        let mut raw = match_slot_patterns(&proposer.pset, &proposer.slot_item_index, &self.toks);
        for hit in &lex_hits {
            if let Some((ts, te)) = token_span_for_bytes_bsearch(&self.toks, hit.start, hit.end) {
                raw.push(CandidateSpan {
                    start_byte: hit.start,
                    end_byte: hit.end,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: self.toks[ts].sentence_id,
                    origin: CandidateOrigin::TrainLexicon,
                    pattern_id: u32::MAX,
                });
            }
        }
        raw.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
        raw.dedup_by_key(|c| (c.start_byte, c.end_byte));

        self.p0_slot.clear();
        self.p0_lex.clear();
        self.seeds_for_repair.clear();
        for c in raw {
            match c.origin {
                CandidateOrigin::NativeSlot => self.p0_slot.push((c.clone(), 100.0f32)),
                CandidateOrigin::TrainLexicon => self.p0_lex.push((c.clone(), 100.0f32)),
                _ => {}
            }
            self.seeds_for_repair.push(c);
        }
    }

    /// Prepare normalized tokens, sentences, `P6_UNION_B02` candidate lattice (`self.spans`),
    /// and reusable `DocContext` vectors in one pass.
    pub fn prepare_document(
        &mut self,
        text: &str,
        sys: &RidgeSystem,
        policy: SentencePolicy,
        extra_cutoff: f32,
    ) {
        canonicalize_into(text, &mut self.canon, &mut self.offsets);
        let mut vocab = sys.proposer.vocab.fork();
        tokenize_canonical_into(
            text,
            &self.canon,
            &self.offsets,
            &mut vocab,
            policy,
            &mut self.toks,
            &mut self.sents,
        );

        self.extract_p0_from_prepared(&sys.proposer, text);

        // Pass `&sys.proposer.vocab` directly (propose_p6_raw used an untouched fork).
        let cache = sys.bf.prepare_doc(
            text,
            &self.toks,
            &sys.acq_stats,
            &sys.proposer.vocab,
            sys.proposer.vocab.base_len(),
        );

        let (bf5, _, _) = sys.bf.propose_scored(
            BfVariant::Bf5ExhaustiveCheap,
            &self.toks,
            &cache,
            -4.0,
            None,
        );
        for (c, _) in &bf5 {
            if self.seeds_for_repair.len() < 48 {
                self.seeds_for_repair.push(c.clone());
            }
        }

        let g1 = sys.geom.propose_geometry(
            GeometryMode::G1Shape,
            &sys.proposer,
            &sys.acq_stats,
            &sys.bf,
            text,
            &self.toks,
            &cache,
            policy,
        );
        let g2 = sys.geom.propose_geometry(
            GeometryMode::G2Association,
            &sys.proposer,
            &sys.acq_stats,
            &sys.bf,
            text,
            &self.toks,
            &cache,
            policy,
        );
        let (rep, _) = repair_candidates_bounded(
            &self.seeds_for_repair,
            &self.toks,
            &sys.bf,
            &cache,
            -1.8,
        );

        self.union_items.clear();
        let mut seq = 0usize;
        for (c, sc) in self.p0_slot.drain(..) {
            self.union_items.push(UnionRawItem {
                seq,
                span: c,
                mask: ORIG_P0_SLOT,
                score: sc,
            });
            seq += 1;
        }
        for (c, sc) in self.p0_lex.drain(..) {
            self.union_items.push(UnionRawItem {
                seq,
                span: c,
                mask: ORIG_P0_LEX,
                score: sc,
            });
            seq += 1;
        }
        for (c, sc) in bf5 {
            self.union_items.push(UnionRawItem {
                seq,
                span: c,
                mask: ORIG_P2_BF,
                score: sc,
            });
            seq += 1;
        }
        for (c, sc) in g1 {
            self.union_items.push(UnionRawItem {
                seq,
                span: c,
                mask: ORIG_P4_SHAPE,
                score: sc,
            });
            seq += 1;
        }
        for (c, sc) in g2 {
            self.union_items.push(UnionRawItem {
                seq,
                span: c,
                mask: ORIG_P4_ASSOC,
                score: sc,
            });
            seq += 1;
        }
        for (c, sc) in rep {
            self.union_items.push(UnionRawItem {
                seq,
                span: c,
                mask: ORIG_P5_REPAIR,
                score: sc,
            });
            seq += 1;
        }

        self.union_items
            .sort_unstable_by_key(|x| (x.span.start_byte, x.span.end_byte, x.seq));

        self.spans.clear();
        if !self.union_items.is_empty() {
            let mut acc_span = self.union_items[0].span.clone();
            let mut acc_mask = self.union_items[0].mask;
            let mut acc_score = self.union_items[0].score;

            for item in self.union_items.iter().skip(1) {
                if item.span.start_byte == acc_span.start_byte
                    && item.span.end_byte == acc_span.end_byte
                {
                    acc_mask |= item.mask;
                    if item.span.pattern_id != u32::MAX && acc_span.pattern_id == u32::MAX {
                        acc_span.pattern_id = item.span.pattern_id;
                        acc_span.origin = item.span.origin;
                    }
                    if item.score > acc_score {
                        acc_score = item.score;
                    }
                } else {
                    let is_p0 = (acc_mask & (ORIG_P0_SLOT | ORIG_P0_LEX)) != 0;
                    if is_p0 || acc_score >= extra_cutoff {
                        self.spans.push(acc_span);
                    }
                    acc_span = item.span.clone();
                    acc_mask = item.mask;
                    acc_score = item.score;
                }
            }
            let is_p0 = (acc_mask & (ORIG_P0_SLOT | ORIG_P0_LEX)) != 0;
            if is_p0 || acc_score >= extra_cutoff {
                self.spans.push(acc_span);
            }
        }
    }

    /// Build a `DocContext` borrowing `self.toks` and `self.sents`, reusing `ctx_scratch` buffers.
    pub fn build_doc_context<'a>(
        &'a self,
        text: &'a str,
        sys: &'a RidgeSystem,
        ctx_scratch: &mut DocContextScratch,
    ) -> DocContext<'a> {
        let num_sents = self.sents.len().max(1);
        ctx_scratch.sent_token_bounds.clear();
        ctx_scratch.sent_token_bounds.resize(num_sents, (0usize, 0usize));
        let mut cur_s = 0usize;
        let mut start_i = 0usize;
        for (i, tok) in self.toks.iter().enumerate() {
            let sid = (tok.sentence_id as usize).min(num_sents - 1);
            while cur_s < sid {
                ctx_scratch.sent_token_bounds[cur_s] = (start_i, i);
                cur_s += 1;
                start_i = i;
            }
        }
        if !ctx_scratch.sent_token_bounds.is_empty() {
            ctx_scratch.sent_token_bounds[cur_s] = (start_i, self.toks.len());
        }

        ctx_scratch.sent_to_section.clear();
        ctx_scratch.sent_to_section.resize(num_sents, 0usize);
        let mut section_id = 0usize;
        for s in 1..self.sents.len() {
            let gap = &text[self.sents[s - 1].1 as usize..self.sents[s].0 as usize];
            if gap.bytes().filter(|&b| b == b'\n').count() >= 2 {
                section_id += 1;
            }
            ctx_scratch.sent_to_section[s] = section_id;
        }

        ctx_scratch.sent_negated.clear();
        ctx_scratch.sent_negated.resize(num_sents, false);
        let vocab = &sys.proposer.vocab;
        for (sid, &(ts, te)) in ctx_scratch.sent_token_bounds.iter().enumerate() {
            for t in &self.toks[ts..te] {
                if let Some(w) = vocab.token(t.norm_id) {
                    if matches!(w, "never" | "not" | "no" | "zero" | "confuse" | "rumours") {
                        ctx_scratch.sent_negated[sid] = true;
                        break;
                    }
                }
            }
        }

        DocContext {
            text,
            tokens: &self.toks,
            sentences: &self.sents,
            sent_token_bounds: std::mem::take(&mut ctx_scratch.sent_token_bounds),
            sent_to_section: std::mem::take(&mut ctx_scratch.sent_to_section),
            base_vocab_len: sys.proposer.vocab.base_len(),
            idf: &sys.idf,
            vocab,
            sent_negated: std::mem::take(&mut ctx_scratch.sent_negated),
        }
    }

    /// Reclaim `DocContext` vectors into `ctx_scratch` after a document scan.
    pub fn reclaim_doc_context(mut ctx: DocContext<'_>, ctx_scratch: &mut DocContextScratch) {
        ctx_scratch.sent_token_bounds = std::mem::take(&mut ctx.sent_token_bounds);
        ctx_scratch.sent_to_section = std::mem::take(&mut ctx.sent_to_section);
        ctx_scratch.sent_negated = std::mem::take(&mut ctx.sent_negated);
    }

    pub fn workspace_bytes(&self) -> usize {
        self.canon.capacity()
            + self.offsets.capacity() * 4
            + self.sents.capacity() * 8
            + self.toks.capacity() * std::mem::size_of::<TokenSpan>()
            + self.p0_slot.capacity() * std::mem::size_of::<(CandidateSpan, f32)>()
            + self.p0_lex.capacity() * std::mem::size_of::<(CandidateSpan, f32)>()
            + self.seeds_for_repair.capacity() * std::mem::size_of::<CandidateSpan>()
            + self.union_items.capacity() * std::mem::size_of::<UnionRawItem>()
            + self.spans.capacity() * std::mem::size_of::<CandidateSpan>()
    }
}

#[derive(Clone, Debug)]
pub struct OperationalOutput {
    pub spans: Vec<ExecutedSpan>,
    pub n_candidates: usize,
    pub fingerprint_u64: u64,
    pub stopped_by_bound: bool,
    pub elapsed_ms: f64,
    pub backend: LookupBackend,
    pub use_deferral: bool,
}

/// Integrated single-threaded CPU-only DV VII + DV-EK-01 exact recognition engine.
pub struct ExactRecognitionEngine {
    pub tables: KernelTables,
    pub frontend: ExactFrontendWorkspace,
    pub ctx_scratch: DocContextScratch,
    pub scratch: KernelScratch,
}

impl ExactRecognitionEngine {
    pub fn new(univ: &HeadSpecificUniverse, backend: LookupBackend) -> Self {
        Self {
            tables: KernelTables::build(univ, backend),
            frontend: ExactFrontendWorkspace::new(),
            ctx_scratch: DocContextScratch::default(),
            scratch: KernelScratch::new(),
        }
    }

    /// Execute `OperationalExact` on `text` with configurable ambiguity deferral
    /// (`true` = frozen DV VII policy; `false` = `OA10` comparator with identical weights).
    pub fn execute_operational(
        &mut self,
        text: &str,
        sys: &RidgeSystem,
        cap: &ComposedCapsule,
        use_deferral: bool,
        time_cap_ms: f64,
    ) -> OperationalOutput {
        let t0 = Instant::now();
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;

        self.frontend.prepare_document(text, sys, policy, p6_b02);
        let n_candidates = self.frontend.spans.len();
        if t0.elapsed().as_secs_f64() * 1000.0 >= time_cap_ms {
            return OperationalOutput {
                spans: Vec::new(),
                n_candidates,
                fingerprint_u64: 0,
                stopped_by_bound: true,
                elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
                backend: self.tables.backend,
                use_deferral,
            };
        }

        let ctx = self
            .frontend
            .build_doc_context(text, sys, &mut self.ctx_scratch);
        let (spans, n_cands, fp, stopped) = execute_operational_prepared(
            text,
            &ctx,
            &self.frontend.spans,
            cap,
            &self.tables,
            &mut self.scratch,
            use_deferral,
            time_cap_ms,
            t0,
        );
        ExactFrontendWorkspace::reclaim_doc_context(ctx, &mut self.ctx_scratch);

        OperationalOutput {
            spans,
            n_candidates: n_cands,
            fingerprint_u64: fp,
            stopped_by_bound: stopped,
            elapsed_ms: t0.elapsed().as_secs_f64() * 1000.0,
            backend: self.tables.backend,
            use_deferral,
        }
    }

    /// Drop-in parity signature matching `ComposedCapsule::execute_flat_deferred`
    /// using the capsule's frozen `cap.cfg.use_deferral`.
    pub fn execute_operational_tuple(
        &mut self,
        text: &str,
        sys: &RidgeSystem,
        cap: &ComposedCapsule,
        time_cap_ms: f64,
    ) -> (Vec<ExecutedSpan>, usize, u64, bool) {
        let out = self.execute_operational(text, sys, cap, cap.cfg.use_deferral, time_cap_ms);
        (
            out.spans,
            out.n_candidates,
            out.fingerprint_u64,
            out.stopped_by_bound,
        )
    }

    pub fn active_scratch_bytes(&self) -> usize {
        self.frontend.workspace_bytes()
            + self.ctx_scratch.byte_size()
            + self.scratch.scratch_bytes()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;
    use std::path::Path;

    use crate::consumer_l0::{NaturalDoc, NaturalObs};
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::head_abi::HeadSpecificConfig;
    use crate::normalize;
    use crate::stage_l1_access::PrecomputedNaturalDoc;
    use crate::token::tokenize_canonical_with_policy;

    #[test]
    fn exact_frontend_workspace_matches_reference_tokens_and_p6_spans_bit_for_bit() {
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);
        let policy = SentencePolicy::UnicodeClosingQuotes;
        let p6_b02 = sys.p6_thresholds[1].1;

        let unicode_doc = concat!(
            "\u{201C}Inspector Elena Vance,\u{201D} said Dr. Marcus Chen at Northbridge Tower.\n\n",
            "Zurich Bank & Kyoto Observatory reviewed caf\u{00E9} r\u{00E9}sum\u{00E9} records ",
            "without confusing Harbor Basin Authority\u{2014}or Sofia Alvarez\u{2019}s notes in Geneva."
        );
        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        let mut docs = vec![unicode_doc.to_string()];
        if shortrun_path.exists() {
            docs.push(std::fs::read_to_string(shortrun_path).unwrap());
        }

        let mut ws = ExactFrontendWorkspace::new();
        for doc in &docs {
            let (ref_canon, ref_offsets) = normalize::canonicalize(doc);
            let mut v = sys.proposer.vocab.fork();
            let (ref_toks, ref_sents) =
                tokenize_canonical_with_policy(doc, &ref_canon, &ref_offsets, &mut v, policy);
            let ref_raw = sys.propose_p6_raw(doc, &ref_toks, policy, -4.0, true, true, true);
            let (ref_kept, _) = sys.apply_p0_preserving_cutoff(ref_raw, p6_b02);
            let ref_spans: Vec<CandidateSpan> = ref_kept.into_iter().map(|c| c.span).collect();

            ws.prepare_document(doc, &sys, policy, p6_b02);

            assert_eq!(ws.canon, ref_canon);
            assert_eq!(ws.offsets, ref_offsets);
            assert_eq!(ws.sents, ref_sents);
            assert_eq!(ws.toks.len(), ref_toks.len());
            for (a, b) in ws.toks.iter().zip(ref_toks.iter()) {
                assert_eq!(a.start_byte, b.start_byte);
                assert_eq!(a.end_byte, b.end_byte);
                assert_eq!(a.norm_id, b.norm_id);
                assert_eq!(a.shape, b.shape);
                assert_eq!(a.sentence_id, b.sentence_id);
            }
            assert_eq!(ws.spans.len(), ref_spans.len());
            for (a, b) in ws.spans.iter().zip(ref_spans.iter()) {
                assert_eq!(a.start_byte, b.start_byte);
                assert_eq!(a.end_byte, b.end_byte);
                assert_eq!(a.tok_start, b.tok_start);
                assert_eq!(a.tok_end, b.tok_end);
                assert_eq!(a.sentence_id, b.sentence_id);
                assert_eq!(a.origin, b.origin);
                assert_eq!(a.pattern_id, b.pattern_id);
            }
        }
    }

    #[test]
    fn exact_recognition_engine_matches_hashmap_ref_zero_diff() {
        let pop = generate_population(101);
        let sys = RidgeSystem::build(&pop, SeedBudget::S32);

        let pre_docs: Vec<PrecomputedNaturalDoc> = pop
            .docs
            .iter()
            .take(12)
            .map(|doc| {
                let obs = doc
                    .mentions
                    .iter()
                    .enumerate()
                    .map(|(mi, m)| NaturalObs {
                        observation_id: format!("obs_{}_{}", doc.doc_id, mi),
                        start_byte: m.start_byte,
                        end_byte: m.end_byte,
                        native_label: m.label.as_str().to_string(),
                        mapped_type: if m.label.is_entity() {
                            Some(m.label)
                        } else {
                            None
                        },
                        entity_target: Some(m.label.is_entity()),
                        entity_supervision_available: true,
                        type_supervision_available: m.label.is_entity(),
                        ontology_supported: Some(m.label.is_entity()),
                        annotation_authority: "SYNTH".to_string(),
                        coverage_status: "EXACT".to_string(),
                        native_scope_status: "IN_TASK".to_string(),
                        mention_kind: "NAMED".to_string(),
                        nesting_depth: 0,
                    })
                    .collect();
                let nat = NaturalDoc {
                    document_id: doc.doc_id.clone(),
                    document_content_sha256: String::new(),
                    text: doc.text.clone(),
                    coordinate_origin: "UTF8".to_string(),
                    source_coordinate_origin: "UTF8".to_string(),
                    annotation_contract_id: "TEST".to_string(),
                    source_annotation_contract_id: "TEST".to_string(),
                    source_id: "SYNTH".to_string(),
                    genre: "SYNTH".to_string(),
                    reconciled_license: "CC0".to_string(),
                    license_use_tier: "DEV".to_string(),
                    partition: "acquisition".to_string(),
                    root_id: doc.root_id.clone(),
                    source_token_count: 0,
                    observations: obs,
                    boundary_relations: Vec::new(),
                };
                PrecomputedNaturalDoc::build(nat, &sys)
            })
            .collect();
        let univ = HeadSpecificUniverse::build_from_acq_docs(&pre_docs, &sys, 2);
        let mut w_e = vec![0.0f32; univ.dim_adm(true)];
        for (i, w) in w_e.iter_mut().enumerate() {
            *w = (((i as i32 * 29) % 97) - 48) as f32 * 0.015;
        }
        let mut w_t = vec![[0.0f32; 4]; univ.dim_typ(true)];
        for (i, row) in w_t.iter_mut().enumerate() {
            for (c, cell) in row.iter_mut().enumerate() {
                *cell = ((((i * 13 + c * 19) as i32) % 83) - 41) as f32 * 0.012;
            }
        }
        let w_u = vec![0.01f32; univ.dim_onto(false)];
        let cap = ComposedCapsule {
            name: "RECOG_PARITY".to_string(),
            cfg: HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: univ.dim_base,
            dim_adm: univ.dim_adm(true),
            dim_typ: univ.dim_typ(true),
            dim_onto: univ.dim_onto(false),
            w_e,
            b_e: -0.25,
            w_t,
            b_t: [0.02, -0.01, 0.04, -0.05],
            w_u,
            b_u: 0.35,
            cal_scale: 1.05,
            cal_shift: -0.05,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        };

        let mut hm_base = HashMap::new();
        for (i, &k) in univ.base_keys.iter().enumerate() {
            hm_base.insert(k, i as u32);
        }
        let mut hm_rf3 = HashMap::new();
        for (i, &k) in univ.rf3_keys.iter().enumerate() {
            hm_rf3.insert(k, (univ.dim_base + i) as u32);
        }
        let mut hm_rf1 = HashMap::new();
        for (i, &k) in univ.rf1_keys.iter().enumerate() {
            hm_rf1.insert(k, (univ.dim_base + i) as u32);
        }

        let shortrun_path = Path::new(r"C:\code land\clean-rust\docs\shortrun.md");
        let text = if shortrun_path.exists() {
            std::fs::read_to_string(shortrun_path).unwrap()
        } else {
            "Inspector Elena Vance met Dr. Marcus Chen at Zurich Bank.".to_string()
        };

        let (ref_outs, ref_cands, ref_fp, _) =
            cap.execute_hashmap_undeferred_ref(&text, &sys, &hm_base, &hm_rf3, &hm_rf1, 30_000.0);

        for backend in LookupBackend::ALL {
            let mut engine = ExactRecognitionEngine::new(&univ, backend);
            let (outs, cands, fp, stp) =
                engine.execute_operational_tuple(&text, &sys, &cap, 30_000.0);
            assert!(!stp);
            assert_eq!(cands, ref_cands);
            assert_eq!(fp, ref_fp);
            assert_eq!(outs.len(), ref_outs.len());
            for (a, b) in outs.iter().zip(ref_outs.iter()) {
                assert_eq!(a.start_byte, b.start_byte);
                assert_eq!(a.end_byte, b.end_byte);
                assert_eq!(a.disposition, b.disposition);
                assert_eq!(a.q.to_bits(), b.q.to_bits());
                assert_eq!(a.u.to_bits(), b.u.to_bits());
                assert_eq!(a.best_tp.to_bits(), b.best_tp.to_bits());
            }
        }
    }
}
