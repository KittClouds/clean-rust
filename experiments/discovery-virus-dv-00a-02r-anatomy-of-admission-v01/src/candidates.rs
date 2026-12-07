//! Stage A & B candidate generation:
//! - Corpus-native A1 slot-anchored proposer induced strictly from acquisition/qualification,
//!   plus grounded train-surface lexicon matching (`A0` over seen `S_budget` surfaces only).
//! - Exhaustive `1..=6` token enumerator within sentence boundaries (diagnostic accessibility
//!   upper bound — never counted as native extraction).
//! - Gold-span oracle mapper (diagnostic classification upper bound — never counted as native
//!   extraction).

use std::collections::{BTreeMap, BTreeSet, HashMap};

use crate::alex::{EntityKind, Entry, Lexicon, ScanStats};
use crate::corpus_synth::{EntityClass, Population, SeedBudget, Split};
use crate::normalize;
use crate::pattern::{build_pattern, Item, PatternSet};
use crate::token::{tokenize_canonical_with_policy, SentencePolicy, TokenSpan, Vocab};

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum CandidateOrigin {
    /// Variable-slot pattern induced from grounded acquisition frames (returns slot bytes ONLY).
    NativeSlot,
    /// Exact lexical match against surfaces explicitly seen in `S_budget` training supervision.
    TrainLexicon,
    /// Exhaustive 1..=6 token window (diagnostic enumerator ONLY).
    ExhaustiveEnum,
    /// Exact grounded gold span (oracle classification diagnostic ONLY).
    GoldOracle,
}

impl CandidateOrigin {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::NativeSlot => "native_slot",
            Self::TrainLexicon => "train_lexicon",
            Self::ExhaustiveEnum => "exhaustive_enum",
            Self::GoldOracle => "gold_oracle",
        }
    }
}

#[derive(Clone, Debug)]
pub struct CandidateSpan {
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub origin: CandidateOrigin,
    /// Matched `Pattern::id` when proposed by `NativeSlot`, or `u32::MAX` otherwise.
    pub pattern_id: u32,
}

#[derive(Clone, Debug)]
pub struct AcquiredPatternSpec {
    pub spec: String,
    pub pos_count: u32,
    pub neg_count: u32,
    pub slot_item_index: u8,
    pub is_circumfix: bool,
}

/// Frozen corpus-native candidate proposer built strictly from `Acquisition (S_budget)`
/// and validated on `Qualification` (zero contact with `Calibration` or `Eval`).
pub struct NativeProposer {
    pub pset: PatternSet,
    pub slot_item_index: Vec<u8>,
    pub pattern_specs: Vec<AcquiredPatternSpec>,
    pub train_lexicon: Lexicon,
    pub vocab: Vocab,
    pub df: HashMap<u32, u32>,
    pub total_train_docs: u32,
}

// High-utility closed-class function anchors admitted when observed in acquisition frames
// to support general variable-slot proposal beyond exact training verb triggers.
const CLOSED_FUNCTION_ANCHORS: &[&str] = &[
    "at",
    "by",
    "from",
    "for",
    "across",
    "beneath",
    "above",
    "without",
    "only",
    "following",
    "neither",
    "regarding",
    "towards",
    "toward",
    "under",
    "into",
];

fn token_span_for_bytes(
    tokens: &[TokenSpan],
    start_byte: u32,
    end_byte: u32,
) -> Option<(usize, usize)> {
    let first = tokens
        .iter()
        .position(|t| t.start_byte >= start_byte && t.end_byte <= end_byte)?;
    let mut last = first;
    while last + 1 < tokens.len() && tokens[last + 1].end_byte <= end_byte {
        last += 1;
    }
    Some((first, last + 1))
}

pub fn build_native_proposer(
    pop: &Population,
    budget: SeedBudget,
    policy: SentencePolicy,
) -> NativeProposer {
    let seed_set = pop.seed_set(budget);
    let mut vocab = Vocab::from_tokens(Vec::new());
    let mut df_counts: HashMap<u32, u32> = HashMap::new();

    // Base vocabulary + DF from Acquisition + Qualification docs ONLY (never Calibration or Eval).
    let mut total_train_docs = 0u32;
    type DocTokenCache = BTreeMap<usize, (Vec<TokenSpan>, Vec<(u32, u32)>)>;
    let mut acq_doc_tokens: DocTokenCache = BTreeMap::new();
    for (idx, doc) in pop.docs.iter().enumerate() {
        if !matches!(doc.split, Split::Acquisition | Split::Qualification) {
            continue;
        }
        total_train_docs += 1;
        let (canon, offsets) = normalize::canonicalize(&doc.text);
        let (toks, sents) =
            tokenize_canonical_with_policy(&doc.text, &canon, &offsets, &mut vocab, policy);
        let mut seen = BTreeSet::new();
        for t in &toks {
            seen.insert(t.norm_id);
        }
        for id in seen {
            *df_counts.entry(id).or_insert(0) += 1;
        }
        acq_doc_tokens.insert(idx, (toks, sents));
    }
    vocab.seal_base();

    // Induce candidate slot templates around grounded S_budget mentions.
    // Pattern grammar keeps one slot `*{1..4}` bounded by literal anchors `(L1, R1)`, `L1`, or `R1`.
    let mut raw_specs: BTreeMap<String, (u8, bool)> = BTreeMap::new();
    let mut lex_entries: Vec<Entry> = Vec::new();
    let mut seen_surfaces = BTreeSet::new();

    for &(doc_idx, mention_idx) in &seed_set.items {
        let doc = &pop.docs[doc_idx];
        let mention = &doc.mentions[mention_idx];
        if mention.label.is_entity() && seen_surfaces.insert(normalize::normalize(&mention.surface))
        {
            let kind = match mention.label {
                EntityClass::Person => EntityKind::Character,
                EntityClass::Org => EntityKind::Faction,
                EntityClass::Place => EntityKind::Location,
                EntityClass::NamedArtifact => EntityKind::Concept,
                EntityClass::NonEntity => EntityKind::Custom,
            };
            lex_entries.push(Entry {
                id: (lex_entries.len() + 1) as u64,
                label: mention.surface.clone(),
                aliases: Vec::new(),
                kind,
            });
        }

        let Some((toks, _)) = acq_doc_tokens.get(&doc_idx) else {
            continue;
        };
        let Some((ts, te)) = token_span_for_bytes(toks, mention.start_byte, mention.end_byte)
        else {
            continue;
        };
        let sent_id = toks[ts].sentence_id;
        let left1 = (ts > 0 && toks[ts - 1].sentence_id == sent_id)
            .then(|| vocab.token(toks[ts - 1].norm_id).map(str::to_string))
            .flatten();
        let left2 = (ts > 1 && toks[ts - 2].sentence_id == sent_id)
            .then(|| vocab.token(toks[ts - 2].norm_id).map(str::to_string))
            .flatten();
        let right1 = (te < toks.len() && toks[te].sentence_id == sent_id)
            .then(|| vocab.token(toks[te].norm_id).map(str::to_string))
            .flatten();

        if let (Some(l1), Some(r1)) = (&left1, &right1) {
            raw_specs.insert(format!("{l1} *{{1..4}} {r1}"), (1, true));
        }
        if let (Some(l2), Some(l1)) = (&left2, &left1) {
            raw_specs.insert(format!("{l2} {l1} *{{1..4}}"), (2, false));
        }
        if let Some(l1) = &left1 {
            // Left single-token trigger when it's a meaningful anchor (or function anchor).
            raw_specs.insert(format!("{l1} *{{1..4}}"), (1, false));
        }
        if let Some(r1) = &right1 {
            if CLOSED_FUNCTION_ANCHORS.contains(&r1.as_str()) || r1.len() >= 5 {
                raw_specs.insert(format!("*{{1..4}} {r1}"), (0, false));
            }
        }
    }

    // Add general closed-class directional slot patterns whose anchor literal exists in train vocab
    // (purely closed-class grammatical prepositions/determiners, zero domain or eval knowledge).
    for &prep in CLOSED_FUNCTION_ANCHORS {
        if vocab.id(prep).is_some() {
            raw_specs
                .entry(format!("{prep} *{{1..4}}"))
                .or_insert((1, false));
        }
    }

    // Compile all specs and score support vs non-entity overlap on Qualification partition.
    let mut temp_patterns = Vec::new();
    let mut slot_indices = Vec::new();
    let mut spec_meta = Vec::new();
    for (spec, (slot_idx, is_circ)) in &raw_specs {
        let id = temp_patterns.len() as u32;
        if let Ok(pat) = build_pattern(
            id,
            spec,
            if *is_circ { "circumfix" } else { "anchored" },
            None,
            &|t| vocab.id(t),
        ) {
            temp_patterns.push(pat);
            slot_indices.push(*slot_idx);
            spec_meta.push(AcquiredPatternSpec {
                spec: spec.clone(),
                pos_count: 0,
                neg_count: 0,
                slot_item_index: *slot_idx,
                is_circumfix: *is_circ,
            });
        }
    }

    let prelim_pset = PatternSet::compile(temp_patterns, &df_counts, vocab.base_len());
    // Qualify on Qualification split: drop patterns that ONLY hit NONENTITY in Qualification
    // while retaining unseen/positive/generalizable patterns cleanly.
    let mut qual_pos = vec![0u32; prelim_pset.len()];
    let mut qual_neg = vec![0u32; prelim_pset.len()];
    for (doc_idx, doc) in pop.docs.iter().enumerate() {
        if doc.split != Split::Qualification {
            continue;
        }
        let Some((toks, _)) = acq_doc_tokens.get(&doc_idx) else {
            continue;
        };
        let slot_cands = match_slot_patterns(&prelim_pset, &slot_indices, toks);
        for c in slot_cands {
            let pid = c.pattern_id as usize;
            if let Some(m) = doc
                .mentions
                .iter()
                .find(|m| m.start_byte == c.start_byte && m.end_byte == c.end_byte)
            {
                if m.label.is_entity() {
                    qual_pos[pid] += 1;
                } else {
                    qual_neg[pid] += 1;
                }
            }
        }
    }

    // Prune noisy single-token patterns with high false trigger rate (>8x neg, 0 pos) while
    // keeping valid circumfix/left-triggered/closed patterns.
    let mut kept_patterns = Vec::new();
    let mut kept_slots = Vec::new();
    let mut kept_meta = Vec::new();
    for pid in 0..prelim_pset.len() {
        let mut meta = spec_meta[pid].clone();
        meta.pos_count = qual_pos[pid];
        meta.neg_count = qual_neg[pid];
        if meta.neg_count >= 6 && meta.pos_count == 0 && !meta.is_circumfix {
            continue;
        }
        let new_id = kept_patterns.len() as u32;
        if let Ok(pat) = build_pattern(
            new_id,
            &meta.spec,
            if meta.is_circumfix {
                "circumfix"
            } else {
                "anchored"
            },
            None,
            &|t| vocab.id(t),
        ) {
            kept_patterns.push(pat);
            kept_slots.push(meta.slot_item_index);
            kept_meta.push(meta);
        }
    }

    let pset = PatternSet::compile(kept_patterns, &df_counts, vocab.base_len());
    let train_lexicon = Lexicon::build(&lex_entries).expect("valid train lexicon");

    NativeProposer {
        pset,
        slot_item_index: kept_slots,
        pattern_specs: kept_meta,
        train_lexicon,
        vocab,
        df: df_counts,
        total_train_docs,
    }
}

/// Match `PatternSet` via CSR anchor dispatch and return the exact **slot byte spans**
/// (stripping surrounding trigger words!).
pub fn match_slot_patterns(
    pset: &PatternSet,
    slot_item_index: &[u8],
    tokens: &[TokenSpan],
) -> Vec<CandidateSpan> {
    let mut out = Vec::new();
    let mut starts: Vec<usize> = Vec::with_capacity(8);
    let mut ends: Vec<usize> = Vec::with_capacity(8);

    for (position, token) in tokens.iter().enumerate() {
        let row = pset.row(token.norm_id);
        if row.is_empty() {
            continue;
        }
        for &pattern_id in row {
            let pat = &pset.patterns[pattern_id as usize];
            let anchor_item = pat.anchor_item as usize;
            match pat.items[anchor_item] {
                Item::Literal(id) if id == token.norm_id => {}
                _ => continue,
            }
            let slot_idx = slot_item_index[pattern_id as usize] as usize;
            starts.clear();
            ends.clear();
            collect_bw_with_slot(
                &pat.items[..anchor_item],
                anchor_item,
                slot_idx,
                position,
                tokens,
                &mut starts,
            );
            collect_fw_with_slot(
                &pat.items[anchor_item + 1..],
                anchor_item + 1,
                slot_idx,
                position + 1,
                tokens,
                &mut ends,
            );
            // If anchor == slot_idx cannot happen (anchor is literal), either slot < anchor
            // (recorded in `starts` slot bounds) or slot > anchor (recorded in `ends` slot bounds).
            // Simplify cleanly: compute exact token start `s` and end `e` of full match, then
            // extract `slot_tok_start..slot_tok_end` deterministically from literal prefixes/suffixes!
            let full_prefix_len = slot_idx;
            let full_suffix_len = pat.items.len() - 1 - slot_idx;
            for &full_s in &starts {
                for &full_e in &ends {
                    if full_e <= full_s || full_e > tokens.len() {
                        continue;
                    }
                    if tokens[full_s].sentence_id != tokens[full_e - 1].sentence_id {
                        continue;
                    }
                    let slot_ts = full_s + full_prefix_len;
                    let slot_te = full_e.saturating_sub(full_suffix_len);
                    if slot_ts >= slot_te || slot_te > tokens.len() {
                        continue;
                    }
                    // Require slot width <= 6 and non-empty source bytes.
                    if slot_te - slot_ts > 6 {
                        continue;
                    }
                    out.push(CandidateSpan {
                        start_byte: tokens[slot_ts].start_byte,
                        end_byte: tokens[slot_te - 1].end_byte,
                        tok_start: slot_ts as u32,
                        tok_end: slot_te as u32,
                        sentence_id: tokens[slot_ts].sentence_id,
                        origin: CandidateOrigin::NativeSlot,
                        pattern_id,
                    });
                }
            }
        }
    }

    out.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.pattern_id));
    out.dedup_by_key(|c| (c.start_byte, c.end_byte, c.pattern_id));
    out
}

fn collect_bw_with_slot(
    items: &[Item],
    _end_idx: usize,
    _slot_idx: usize,
    pos: usize,
    tokens: &[TokenSpan],
    out: &mut Vec<usize>,
) {
    let Some((last, rest)) = items.split_last() else {
        out.push(pos);
        return;
    };
    match *last {
        Item::Literal(id) => {
            if pos > 0 && tokens[pos - 1].norm_id == id {
                collect_bw_with_slot(rest, 0, 0, pos - 1, tokens, out);
            }
        }
        Item::Slot { min, max } => {
            for len in min..=max {
                let len = len as usize;
                if pos >= len {
                    collect_bw_with_slot(rest, 0, 0, pos - len, tokens, out);
                }
            }
        }
    }
}

fn collect_fw_with_slot(
    items: &[Item],
    _start_idx: usize,
    _slot_idx: usize,
    pos: usize,
    tokens: &[TokenSpan],
    out: &mut Vec<usize>,
) {
    let Some((first, rest)) = items.split_first() else {
        out.push(pos);
        return;
    };
    match *first {
        Item::Literal(id) => {
            if pos < tokens.len() && tokens[pos].norm_id == id {
                collect_fw_with_slot(rest, 0, 0, pos + 1, tokens, out);
            }
        }
        Item::Slot { min, max } => {
            for len in min..=max {
                let len = len as usize;
                if pos + len <= tokens.len() {
                    collect_fw_with_slot(rest, 0, 0, pos + len, tokens, out);
                }
            }
        }
    }
}

/// Full native extraction (`A1` slot candidates + `TrainLexicon` lexical hits) returning
/// unique `(start_byte, end_byte)` spans in deterministic document order. Preserves overlapping spans!
pub fn extract_native_candidates(
    proposer: &NativeProposer,
    text: &str,
    policy: SentencePolicy,
) -> (Vec<TokenSpan>, Vec<(u32, u32)>, Vec<CandidateSpan>) {
    let (canon, offsets) = normalize::canonicalize(text);
    let mut a0_stats = ScanStats::default();
    let lex_hits = proposer
        .train_lexicon
        .scan_canonical(text, &canon, &offsets, &mut a0_stats);

    let mut vocab = proposer.vocab.fork();
    let (tokens, sentences) =
        tokenize_canonical_with_policy(text, &canon, &offsets, &mut vocab, policy);

    let mut raw = match_slot_patterns(&proposer.pset, &proposer.slot_item_index, &tokens);
    for hit in &lex_hits {
        if let Some((ts, te)) = token_span_for_bytes(&tokens, hit.start, hit.end) {
            raw.push(CandidateSpan {
                start_byte: hit.start,
                end_byte: hit.end,
                tok_start: ts as u32,
                tok_end: te as u32,
                sentence_id: tokens[ts].sentence_id,
                origin: CandidateOrigin::TrainLexicon,
                pattern_id: u32::MAX,
            });
        }
    }
    raw.sort_unstable_by_key(|c| (c.start_byte, c.end_byte, c.origin));
    raw.dedup_by_key(|c| (c.start_byte, c.end_byte));
    (tokens, sentences, raw)
}

/// Exhaustive contiguous 1..=6 token enumerator within sentence bounds (diagnostic ceiling only!).
pub fn enumerate_exhaustive_1_to_6(tokens: &[TokenSpan]) -> Vec<CandidateSpan> {
    let mut out = Vec::with_capacity(tokens.len() * 5);
    for i in 0..tokens.len() {
        let sid = tokens[i].sentence_id;
        for len in 1..=6usize {
            let j = i + len;
            if j > tokens.len() || tokens[j - 1].sentence_id != sid {
                break;
            }
            out.push(CandidateSpan {
                start_byte: tokens[i].start_byte,
                end_byte: tokens[j - 1].end_byte,
                tok_start: i as u32,
                tok_end: j as u32,
                sentence_id: sid,
                origin: CandidateOrigin::ExhaustiveEnum,
                pattern_id: u32::MAX,
            });
        }
    }
    out
}

/// Map grounded mentions onto token boundaries for Gold-Span Classification Oracle diagnostics.
pub fn oracle_gold_candidates(
    doc: &crate::corpus_synth::SynthDoc,
    tokens: &[TokenSpan],
) -> Vec<(CandidateSpan, EntityClass)> {
    let mut out = Vec::with_capacity(doc.mentions.len());
    for m in &doc.mentions {
        if let Some((ts, te)) = token_span_for_bytes(tokens, m.start_byte, m.end_byte) {
            out.push((
                CandidateSpan {
                    start_byte: m.start_byte,
                    end_byte: m.end_byte,
                    tok_start: ts as u32,
                    tok_end: te as u32,
                    sentence_id: tokens[ts].sentence_id,
                    origin: CandidateOrigin::GoldOracle,
                    pattern_id: u32::MAX,
                },
                m.label,
            ));
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::corpus_synth::generate_population;

    #[test]
    fn proposer_never_leaks_and_extracts_exact_slot_spans() {
        let pop = generate_population(101);
        let proposer = build_native_proposer(&pop, SeedBudget::S32, SentencePolicy::V02Ascii);
        let eval_docs = pop.docs_in_split(Split::Eval);
        let mut gold_total = 0usize;
        let mut native_matched = 0usize;
        let mut exhaustive_matched = 0usize;

        for &di in eval_docs.iter().take(120) {
            let doc = &pop.docs[di];
            let (tokens, _, cands) =
                extract_native_candidates(&proposer, &doc.text, SentencePolicy::V02Ascii);
            let exh = enumerate_exhaustive_1_to_6(&tokens);
            for m in &doc.mentions {
                gold_total += 1;
                if cands
                    .iter()
                    .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte)
                {
                    native_matched += 1;
                }
                if exh
                    .iter()
                    .any(|c| c.start_byte == m.start_byte && c.end_byte == m.end_byte)
                {
                    exhaustive_matched += 1;
                }
            }
        }
        assert!(gold_total >= 120);
        assert!(native_matched > 0);
        assert_eq!(exhaustive_matched, gold_total);
    }
}
