//! B1: Target-blind operational situational evidence acquisition (AQ0-AQ7).
//!
//! HARD DATA-TYPE FIREWALL:
//! All structs and functions in this module accept ONLY target-blind `OperationalDocument`
//! observations (text, sentence/paragraph spans, section markers, native P6 candidates, and
//! frozen `DVRVGEN2` Pass-1 scores & feature digests). Gold spans, gold labels, gold coref
//! clusters, corpus/source labels, and evaluator masks are strictly absent from all types.

use std::collections::{BTreeMap, BTreeSet, HashSet};

use crate::corpus_synth::EntityClass;
use crate::kernel_m2::RecognitionDisposition;
use crate::token::TokenSpan;

/// Target-blind per-candidate record emitted strictly from P6 + frozen `DVRVGEN2` Pass 1.
#[derive(Clone, Debug, PartialEq)]
pub struct OperationalCandidate {
    pub cand_idx: usize,
    pub start_byte: u32,
    pub end_byte: u32,
    pub tok_start: u32,
    pub tok_end: u32,
    pub sentence_id: u32,
    pub paragraph_id: u32,
    pub section_id: u32,
    pub surface: String,
    pub p6_origin_mask: u16,
    pub p6_pattern_id: u32,
    // Frozen Pass-1 DVRVGEN2 outputs (immutable baseline)
    pub z_e: f64,
    pub q: f64,
    pub z_t: [f64; 4],
    pub r_probs: [f64; 4],
    pub z_u: f64,
    pub u: f64,
    pub best_type: EntityClass,
    pub best_type_prob: f64,
    pub second_type_prob: f64,
    pub admitted_pre_bc1: bool,
    pub bc1_suppressed: bool,
    pub admitted_post_bc1: bool,
    pub frozen_disposition: RecognitionDisposition,
    pub feature_digest_u64: u64,
    pub base_feat_count: u16,
    pub rf3_feat_count: u16,
    pub rf1_feat_count: u16,
}

impl OperationalCandidate {
    #[inline]
    pub fn tok_len(&self) -> u32 {
        self.tok_end.saturating_sub(self.tok_start)
    }

    #[inline]
    pub fn type_margin(&self) -> f64 {
        (self.best_type_prob - self.second_type_prob).max(0.0)
    }

    #[inline]
    pub fn overlaps(&self, other: &Self) -> bool {
        self.start_byte < other.end_byte && other.start_byte < self.end_byte
    }
}

/// Target-blind operational document. Contains ZERO gold, evaluator, or source-family fields.
#[derive(Clone, Debug)]
pub struct OperationalDocument {
    pub doc_id: String,
    pub generation_id: String,
    pub generation_sha256: String,
    pub text: String,
    pub sentence_spans: Vec<(u32, u32)>,
    pub paragraph_spans: Vec<(u32, u32)>,
    pub section_markers: Vec<u32>,
    pub tokens: Vec<TokenSpan>,
    pub candidates: Vec<OperationalCandidate>,
}

/// Stage B1 operational relationship rules (`AQ0..AQ7`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum AcquisitionRule {
    Aq0ExactSurface,
    Aq1CaseNormalized,
    Aq2ExplicitAlias,
    Aq3IntroDefinition,
    Aq4StructuralContainment,
    Aq5SuperEntityRelation,
    Aq6RepeatedContextualCompat,
    Aq7CompetingContradictory,
}

impl AcquisitionRule {
    pub const ALL: [Self; 8] = [
        Self::Aq0ExactSurface,
        Self::Aq1CaseNormalized,
        Self::Aq2ExplicitAlias,
        Self::Aq3IntroDefinition,
        Self::Aq4StructuralContainment,
        Self::Aq5SuperEntityRelation,
        Self::Aq6RepeatedContextualCompat,
        Self::Aq7CompetingContradictory,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Aq0ExactSurface => "AQ0_EXACT_SURFACE",
            Self::Aq1CaseNormalized => "AQ1_CASE_NORMALIZED",
            Self::Aq2ExplicitAlias => "AQ2_EXPLICIT_ALIAS",
            Self::Aq3IntroDefinition => "AQ3_INTRO_DEFINITION",
            Self::Aq4StructuralContainment => "AQ4_STRUCTURAL_CONTAINMENT",
            Self::Aq5SuperEntityRelation => "AQ5_SUPER_ENTITY_RELATION",
            Self::Aq6RepeatedContextualCompat => "AQ6_REPEATED_CONTEXTUAL_COMPAT",
            Self::Aq7CompetingContradictory => "AQ7_COMPETING_CONTRADICTORY",
        }
    }

    pub fn bit(self) -> u8 {
        1u8 << (self as u8)
    }
}

/// Origin category of an operational relationship.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RelationshipOrigin {
    ExactSurfaceMatch,
    CaseFoldedSurfaceMatch,
    ParentheticalAliasPattern,
    AcronymInitialismPattern,
    SurnameSuffixPattern,
    AppositiveCopularPattern,
    SpanContainmentGeometry,
    SuperEntityHeadCompatibility,
    ContextualWindowOverlap,
    FrozenPredictionConflictDetector,
}

impl RelationshipOrigin {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::ExactSurfaceMatch => "EXACT_SURFACE_MATCH",
            Self::CaseFoldedSurfaceMatch => "CASE_FOLDED_SURFACE_MATCH",
            Self::ParentheticalAliasPattern => "PARENTHETICAL_ALIAS_PATTERN",
            Self::AcronymInitialismPattern => "ACRONYM_INITIALISM_PATTERN",
            Self::SurnameSuffixPattern => "SURNAME_SUFFIX_PATTERN",
            Self::AppositiveCopularPattern => "APPOSITIVE_COPULAR_PATTERN",
            Self::SpanContainmentGeometry => "SPAN_CONTAINMENT_GEOMETRY",
            Self::SuperEntityHeadCompatibility => "SUPER_ENTITY_HEAD_COMPATIBILITY",
            Self::ContextualWindowOverlap => "CONTEXTUAL_WINDOW_OVERLAP",
            Self::FrozenPredictionConflictDetector => "FROZEN_PREDICTION_CONFLICT_DETECTOR",
        }
    }
}

/// Operational authority class (never gold/oracle).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum OperationalAuthorityClass {
    DeterministicExactSurface,
    DeterministicNormalizedSurface,
    DeterministicPatternAlias,
    DeterministicSyntacticCue,
    DeterministicSpanGeometry,
    DeterministicContextHeuristic,
    OperationalConflictSignal,
}

impl OperationalAuthorityClass {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::DeterministicExactSurface => "OP_DETERMINISTIC_EXACT_SURFACE",
            Self::DeterministicNormalizedSurface => "OP_DETERMINISTIC_NORMALIZED_SURFACE",
            Self::DeterministicPatternAlias => "OP_DETERMINISTIC_PATTERN_ALIAS",
            Self::DeterministicSyntacticCue => "OP_DETERMINISTIC_SYNTACTIC_CUE",
            Self::DeterministicSpanGeometry => "OP_DETERMINISTIC_SPAN_GEOMETRY",
            Self::DeterministicContextHeuristic => "OP_DETERMINISTIC_CONTEXT_HEURISTIC",
            Self::OperationalConflictSignal => "OP_CONFLICT_SIGNAL",
        }
    }
}

/// Operational relationship edge derived strictly from `OperationalDocument`.
#[derive(Clone, Debug, PartialEq)]
pub struct OperationalRelationship {
    pub rel_id: u64,
    pub source_cand_idx: usize,
    pub target_cand_idx: usize,
    pub rule: AcquisitionRule,
    pub origin: RelationshipOrigin,
    pub authority_class: OperationalAuthorityClass,
    pub derivation_rule: &'static str,
    /// Bounded heuristic strength in `[0.0, 1.0]` (explicitly NOT a calibrated probability).
    pub strength: f64,
    pub sentence_distance: usize,
    pub paragraph_distance: usize,
    pub causal_for_target: bool,
    pub binding_key: String,
}

/// Configuration selecting which `AQ0..AQ7` rules are active.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AcquisitionConfig {
    pub aq0_exact: bool,
    pub aq1_case: bool,
    pub aq2_alias: bool,
    pub aq3_intro: bool,
    pub aq4_containment: bool,
    pub aq5_super_entity: bool,
    pub aq6_context_compat: bool,
    pub aq7_competing: bool,
}

impl AcquisitionConfig {
    pub const NONE: Self = Self {
        aq0_exact: false,
        aq1_case: false,
        aq2_alias: false,
        aq3_intro: false,
        aq4_containment: false,
        aq5_super_entity: false,
        aq6_context_compat: false,
        aq7_competing: false,
    };

    pub const AQ0_ONLY: Self = Self {
        aq0_exact: true,
        ..Self::NONE
    };

    pub const AQ0_TO_AQ1: Self = Self {
        aq0_exact: true,
        aq1_case: true,
        ..Self::NONE
    };

    pub const AQ0_TO_AQ3: Self = Self {
        aq0_exact: true,
        aq1_case: true,
        aq2_alias: true,
        aq3_intro: true,
        ..Self::NONE
    };

    pub const AQ0_TO_AQ5: Self = Self {
        aq0_exact: true,
        aq1_case: true,
        aq2_alias: true,
        aq3_intro: true,
        aq4_containment: true,
        aq5_super_entity: true,
        ..Self::NONE
    };

    pub const ALL: Self = Self {
        aq0_exact: true,
        aq1_case: true,
        aq2_alias: true,
        aq3_intro: true,
        aq4_containment: true,
        aq5_super_entity: true,
        aq6_context_compat: true,
        aq7_competing: true,
    };

    pub fn up_to(max_rule: AcquisitionRule) -> Self {
        let mut cfg = Self::NONE;
        if max_rule >= AcquisitionRule::Aq0ExactSurface {
            cfg.aq0_exact = true;
        }
        if max_rule >= AcquisitionRule::Aq1CaseNormalized {
            cfg.aq1_case = true;
        }
        if max_rule >= AcquisitionRule::Aq2ExplicitAlias {
            cfg.aq2_alias = true;
        }
        if max_rule >= AcquisitionRule::Aq3IntroDefinition {
            cfg.aq3_intro = true;
        }
        if max_rule >= AcquisitionRule::Aq4StructuralContainment {
            cfg.aq4_containment = true;
        }
        if max_rule >= AcquisitionRule::Aq5SuperEntityRelation {
            cfg.aq5_super_entity = true;
        }
        if max_rule >= AcquisitionRule::Aq6RepeatedContextualCompat {
            cfg.aq6_context_compat = true;
        }
        if max_rule >= AcquisitionRule::Aq7CompetingContradictory {
            cfg.aq7_competing = true;
        }
        cfg
    }

    #[inline]
    pub fn is_enabled(&self, rule: AcquisitionRule) -> bool {
        match rule {
            AcquisitionRule::Aq0ExactSurface => self.aq0_exact,
            AcquisitionRule::Aq1CaseNormalized => self.aq1_case,
            AcquisitionRule::Aq2ExplicitAlias => self.aq2_alias,
            AcquisitionRule::Aq3IntroDefinition => self.aq3_intro,
            AcquisitionRule::Aq4StructuralContainment => self.aq4_containment,
            AcquisitionRule::Aq5SuperEntityRelation => self.aq5_super_entity,
            AcquisitionRule::Aq6RepeatedContextualCompat => self.aq6_context_compat,
            AcquisitionRule::Aq7CompetingContradictory => self.aq7_competing,
        }
    }

    pub fn label(&self) -> String {
        let mut parts = Vec::new();
        for r in AcquisitionRule::ALL {
            if self.is_enabled(r) {
                parts.push(match r {
                    AcquisitionRule::Aq0ExactSurface => "AQ0",
                    AcquisitionRule::Aq1CaseNormalized => "AQ1",
                    AcquisitionRule::Aq2ExplicitAlias => "AQ2",
                    AcquisitionRule::Aq3IntroDefinition => "AQ3",
                    AcquisitionRule::Aq4StructuralContainment => "AQ4",
                    AcquisitionRule::Aq5SuperEntityRelation => "AQ5",
                    AcquisitionRule::Aq6RepeatedContextualCompat => "AQ6",
                    AcquisitionRule::Aq7CompetingContradictory => "AQ7",
                });
            }
        }
        if parts.is_empty() {
            "AQ_NONE".to_string()
        } else {
            parts.join("+")
        }
    }
}

#[derive(Clone, Debug, Default)]
pub struct AcquisitionReport {
    pub total_candidates: usize,
    pub total_relationships: usize,
    pub counts_by_rule: [usize; 8],
    pub causal_relationships: usize,
    pub non_overlapping_relationships: usize,
}

#[inline]
fn is_stopword_lower(s: &str) -> bool {
    matches!(
        s,
        "the"
            | "a"
            | "an"
            | "of"
            | "in"
            | "on"
            | "at"
            | "to"
            | "for"
            | "by"
            | "with"
            | "from"
            | "and"
            | "or"
            | "but"
            | "is"
            | "was"
            | "are"
            | "were"
            | "be"
            | "been"
            | "being"
            | "it"
            | "its"
            | "he"
            | "him"
            | "his"
            | "she"
            | "her"
            | "hers"
            | "they"
            | "them"
            | "their"
            | "theirs"
            | "we"
            | "us"
            | "our"
            | "you"
            | "your"
            | "i"
            | "me"
            | "my"
            | "this"
            | "that"
            | "these"
            | "those"
            | "who"
            | "whom"
            | "whose"
            | "which"
            | "what"
            | "where"
            | "when"
            | "why"
            | "how"
            | "as"
            | "not"
            | "no"
            | "if"
            | "so"
            | "than"
            | "then"
            | "there"
            | "here"
            | "all"
            | "some"
            | "any"
            | "one"
            | "two"
            | "three"
            | "also"
            | "such"
            | "other"
            | "more"
            | "most"
            | "many"
            | "much"
            | "very"
            | "can"
            | "may"
            | "will"
            | "would"
            | "could"
            | "should"
            | "has"
            | "have"
            | "had"
            | "do"
            | "does"
            | "did"
    )
}

#[inline]
fn is_title_or_hon(w_lower: &str) -> bool {
    matches!(
        w_lower.trim_end_matches('.'),
        "dr" | "mr" | "mrs" | "ms" | "prof" | "sir" | "rev" | "gen" | "col" | "lt" | "capt" | "sgt" | "pres" | "president" | "sen" | "rep" | "gov" | "king" | "queen" | "prince" | "princess" | "lord" | "lady" | "st"
    )
}

#[inline]
fn is_generic_org_or_loc_head(w_lower: &str) -> bool {
    matches!(
        w_lower.trim_end_matches('.'),
        "inc"
            | "corp"
            | "ltd"
            | "llc"
            | "co"
            | "plc"
            | "company"
            | "corporation"
            | "university"
            | "college"
            | "institute"
            | "school"
            | "bank"
            | "group"
            | "party"
            | "ministry"
            | "department"
            | "office"
            | "agency"
            | "board"
            | "committee"
            | "commission"
            | "association"
            | "foundation"
            | "society"
            | "city"
            | "town"
            | "village"
            | "county"
            | "state"
            | "province"
            | "country"
            | "republic"
            | "kingdom"
            | "island"
            | "islands"
            | "river"
            | "lake"
            | "mountain"
            | "mount"
            | "street"
            | "road"
            | "avenue"
            | "park"
            | "station"
            | "airport"
            | "war"
            | "act"
            | "law"
            | "treaty"
            | "award"
            | "prize"
            | "cup"
            | "league"
            | "team"
            | "club"
            | "day"
            | "year"
            | "century"
    )
}

#[inline]
fn is_eligible_surface(surface: &str) -> bool {
    let trimmed = surface.trim();
    if trimmed.len() < 2 {
        return false;
    }
    if !trimmed.chars().any(|c| c.is_alphanumeric()) {
        return false;
    }
    let lower = trimmed.to_ascii_lowercase();
    if !is_stopword_lower(&lower) {
        return true;
    }
    // Allow genuine all-uppercase acronym shapes such as "WHO", "US", "IT" while still
    // blocking all-uppercase common function words in headings ("THE", "AND", "FOR", ...).
    trimmed.chars().all(|c| c.is_ascii_uppercase())
        && !matches!(
            lower.as_str(),
            "the"
                | "and"
                | "for"
                | "are"
                | "was"
                | "were"
                | "not"
                | "but"
                | "with"
                | "from"
                | "this"
                | "that"
                | "these"
                | "those"
                | "all"
                | "any"
                | "some"
                | "can"
                | "may"
                | "will"
                | "has"
                | "have"
                | "had"
                | "one"
                | "two"
                | "three"
                | "you"
                | "our"
                | "her"
                | "his"
                | "she"
                | "they"
                | "them"
                | "their"
        )
}

#[inline]
fn is_capitalized_surface(s: &str) -> bool {
    s.chars()
        .find(|c| c.is_alphabetic())
        .is_some_and(|c| c.is_uppercase())
}

#[inline]
fn is_acronym_shape(s: &str) -> bool {
    let clean: String = s.chars().filter(|c| c.is_alphanumeric()).collect();
    if !(2..=10).contains(&clean.len()) {
        return false;
    }
    let upper_cnt = clean.chars().filter(|c| c.is_uppercase()).count();
    let alpha_cnt = clean.chars().filter(|c| c.is_alphabetic()).count();
    alpha_cnt >= 2 && upper_cnt == alpha_cnt
}

fn words_initials_match_acronym(long_surface: &str, short_acronym: &str) -> bool {
    let acro: Vec<char> = short_acronym
        .chars()
        .filter(|c| c.is_alphanumeric())
        .map(|c| c.to_ascii_uppercase())
        .collect();
    if acro.len() < 2 || acro.len() > 10 {
        return false;
    }
    let words: Vec<&str> = long_surface
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .collect();
    if words.len() < 2 {
        return false;
    }

    // All words initials
    let all_init: Vec<char> = words
        .iter()
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    if all_init == acro {
        return true;
    }

    // Content words initials (skipping minor stopwords)
    let content_init: Vec<char> = words
        .iter()
        .filter(|w| !matches!(w.to_ascii_lowercase().as_str(), "of" | "the" | "and" | "for" | "in" | "on" | "at" | "to" | "by"))
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    if content_init == acro {
        return true;
    }

    // Prefix of content initials if acronym is >= 3 chars
    if acro.len() >= 3 && content_init.len() >= acro.len() && content_init[..acro.len()] == acro[..] {
        return true;
    }
    false
}

/// Deterministic surname / multi-word name tail extraction (returns canonical key if eligible).
pub fn extract_surname_alias(surface: &str) -> Option<String> {
    let words: Vec<&str> = surface
        .split_whitespace()
        .map(|w| w.trim_matches(|c: char| !c.is_alphanumeric() && c != '-' && c != '\''))
        .filter(|w| !w.is_empty())
        .collect();
    if words.len() < 2 || words.len() > 5 {
        return None;
    }
    // Check leading words are capitalized or title/initial (and not containing "of"/"the"/digits)
    if words.iter().any(|w| {
        let wl = w.to_ascii_lowercase();
        matches!(wl.as_str(), "of" | "the" | "and" | "for" | "in" | "at" | "de" | "la")
            || w.chars().any(|c| c.is_ascii_digit())
    }) {
        return None;
    }
    let first_ok = is_capitalized_surface(words[0]) || is_title_or_hon(&words[0].to_ascii_lowercase());
    if !first_ok {
        return None;
    }
    // Check all remaining words are capitalized (e.g. "John F. Kennedy", "Dr. Elena Vance")
    for w in &words[1..] {
        if !is_capitalized_surface(w) {
            return None;
        }
    }
    let last = words[words.len() - 1];
    let last_lower = last.to_ascii_lowercase();
    if last.len() < 3 || is_stopword_lower(&last_lower) || is_generic_org_or_loc_head(&last_lower) {
        return None;
    }
    Some(last_lower)
}

/// Extract normalized operational key for surface-based matching (`AQ0` or `AQ1`).
#[inline]
pub fn canonical_surface_key(surface: &str) -> String {
    surface.trim().to_ascii_lowercase()
}

/// Acquire target-blind operational relationships (`AQ0..AQ7`) strictly from `OperationalDocument`.
pub fn acquire_operational_relationships(
    doc: &OperationalDocument,
    cfg: &AcquisitionConfig,
) -> (Vec<OperationalRelationship>, AcquisitionReport) {
    acquire_relationships_impl(doc, cfg, None)
}

/// Fast operational relationship acquisition strictly equivalent for `ExactWitnessRegister`:
/// - Prunes `AQ4_SPAN_CONTAINMENT` (never corroborated inside `ExactWitnessRegister`)
/// - Prunes edges whose `source_cand_idx` cannot be anchored as a frozen Pass-1 witness (`!admitted_post_bc1 || q < min_witness_q || NonEntity/EntityTypeUnknown`)
/// Preserves 100% bit-exact output for every candidate (including admission-rescue targets).
pub fn acquire_witness_relationships_fast(
    doc: &OperationalDocument,
    cfg: &AcquisitionConfig,
    min_witness_q: f64,
    include_rejected_targets: bool,
) -> (Vec<OperationalRelationship>, AcquisitionReport) {
    acquire_relationships_impl(doc, cfg, Some((min_witness_q, include_rejected_targets)))
}

fn acquire_relationships_impl(
    doc: &OperationalDocument,
    cfg: &AcquisitionConfig,
    fast_filter: Option<(f64, bool)>,
) -> (Vec<OperationalRelationship>, AcquisitionReport) {
    let n = doc.candidates.len();
    let mut rels = Vec::new();
    let mut report = AcquisitionReport {
        total_candidates: n,
        ..Default::default()
    };
    if n == 0 {
        return (rels, report);
    }

    let is_valid_witness_src = |idx: usize| -> bool {
        let Some((min_q, _)) = fast_filter else {
            return true;
        };
        let sc = &doc.candidates[idx];
        sc.admitted_post_bc1
            && sc.q >= min_q
            && !matches!(
                sc.frozen_disposition,
                RecognitionDisposition::NonEntity
                    | RecognitionDisposition::EntityAdmissionUnresolved
                    | RecognitionDisposition::EntityTypeUnknown
            )
    };
    let is_eligible_target = |idx: usize| -> bool {
        match fast_filter {
            None | Some((_, true)) => true,
            Some((_, false)) => doc.candidates[idx].admitted_post_bc1,
        }
    };

    let mut seen_edges: HashSet<(usize, usize, u8)> = HashSet::with_capacity(n / 4 + 64);
    let mut next_id: u64 = 1;

    let mut push_edge = |src: usize,
                         tgt: usize,
                         rule: AcquisitionRule,
                         origin: RelationshipOrigin,
                         auth: OperationalAuthorityClass,
                         derivation_rule: &'static str,
                         strength: f64,
                         binding_key: String| {
        if src == tgt || !cfg.is_enabled(rule) || !is_valid_witness_src(src) {
            return;
        }
        if !seen_edges.insert((src, tgt, rule as u8)) {
            return;
        }
        let sc = &doc.candidates[src];
        let tc = &doc.candidates[tgt];
        let s_dist = (sc.sentence_id as isize - tc.sentence_id as isize).unsigned_abs();
        let p_dist = (sc.paragraph_id as isize - tc.paragraph_id as isize).unsigned_abs();
        let causal = sc.end_byte <= tc.start_byte && !sc.overlaps(tc);
        if causal {
            report.causal_relationships += 1;
        }
        if !sc.overlaps(tc) {
            report.non_overlapping_relationships += 1;
        }
        report.counts_by_rule[rule as usize] += 1;
        rels.push(OperationalRelationship {
            rel_id: next_id,
            source_cand_idx: src,
            target_cand_idx: tgt,
            rule,
            origin,
            authority_class: auth,
            derivation_rule,
            strength: strength.clamp(0.0, 1.0),
            sentence_distance: s_dist,
            paragraph_distance: p_dist,
            causal_for_target: causal,
            binding_key,
        });
        next_id += 1;
    };

    // Index eligible surfaces
    let mut exact_groups: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    let mut lower_groups: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    let mut acronyms: Vec<usize> = Vec::new();
    let mut multi_cap_phrases: Vec<usize> = Vec::new();
    let mut surname_to_full: BTreeMap<String, Vec<usize>> = BTreeMap::new();
    let mut single_cap_by_lower: BTreeMap<String, Vec<usize>> = BTreeMap::new();

    for (i, c) in doc.candidates.iter().enumerate() {
        if !is_eligible_target(i) && !is_valid_witness_src(i) {
            continue;
        }
        let surf = c.surface.trim();
        if !is_eligible_surface(surf) {
            continue;
        }
        exact_groups.entry(surf).or_default().push(i);
        let lower = surf.to_ascii_lowercase();
        lower_groups.entry(lower.clone()).or_default().push(i);

        if is_acronym_shape(surf) {
            acronyms.push(i);
        }
        if c.tok_len() >= 2 && is_capitalized_surface(surf) {
            multi_cap_phrases.push(i);
        }
        if let Some(sname) = extract_surname_alias(surf) {
            surname_to_full.entry(sname).or_default().push(i);
        }
        if c.tok_len() == 1 && is_capitalized_surface(surf) && surf.len() >= 3 {
            single_cap_by_lower.entry(lower).or_default().push(i);
        }
    }

    // AQ0: Exact surface
    if cfg.aq0_exact {
        for (surf, idxs) in &exact_groups {
            if idxs.len() < 2 {
                continue;
            }
            if fast_filter.is_some() && !idxs.iter().any(|&i| is_valid_witness_src(i)) {
                continue;
            }
            let all_pairs_limit = 48;
            let key = format!("aq0:{}", surf);
            if idxs.len() <= all_pairs_limit {
                for &src in idxs {
                    if !is_valid_witness_src(src) {
                        continue;
                    }
                    for &tgt in idxs {
                        if !is_eligible_target(tgt) {
                            continue;
                        }
                        if src != tgt && !doc.candidates[src].overlaps(&doc.candidates[tgt]) {
                            push_edge(
                                src,
                                tgt,
                                AcquisitionRule::Aq0ExactSurface,
                                RelationshipOrigin::ExactSurfaceMatch,
                                OperationalAuthorityClass::DeterministicExactSurface,
                                "AQ0_EXACT_BYTE_SURFACE",
                                1.0,
                                key.clone(),
                            );
                        }
                    }
                }
            } else {
                // Linear-bounded O(M log M) neighbor + anchor linking on high-repetition stress docs
                let elig_srcs: Vec<usize> = idxs
                    .iter()
                    .copied()
                    .filter(|&i| doc.candidates[i].admitted_post_bc1 && doc.candidates[i].q >= 0.24)
                    .collect();
                if elig_srcs.is_empty() {
                    continue;
                }
                let mut top_q = elig_srcs.clone();
                top_q.sort_by(|&a, &b| doc.candidates[b].q.total_cmp(&doc.candidates[a].q));
                top_q.truncate(6);
                for &tgt in idxs {
                    let pos = elig_srcs.partition_point(|&s| s < tgt);
                    let lo = pos.saturating_sub(12);
                    let hi = (pos + 12).min(elig_srcs.len());
                    for &src in elig_srcs[lo..hi].iter().chain(top_q.iter()) {
                        if src != tgt && !doc.candidates[src].overlaps(&doc.candidates[tgt]) {
                            push_edge(
                                src,
                                tgt,
                                AcquisitionRule::Aq0ExactSurface,
                                RelationshipOrigin::ExactSurfaceMatch,
                                OperationalAuthorityClass::DeterministicExactSurface,
                                "AQ0_EXACT_BYTE_SURFACE",
                                1.0,
                                key.clone(),
                            );
                        }
                    }
                }
            }
        }
    }

    // AQ1: Case-normalized surface (links case-variants not identical by AQ0, plus full lower group)
    if cfg.aq1_case {
        for (lower, idxs) in &lower_groups {
            if idxs.len() < 2 {
                continue;
            }
            if fast_filter.is_some() && !idxs.iter().any(|&i| is_valid_witness_src(i)) {
                continue;
            }
            let all_pairs_limit = 48;
            let key = format!("aq1:{}", lower);
            if idxs.len() <= all_pairs_limit {
                for &src in idxs {
                    if !is_valid_witness_src(src) {
                        continue;
                    }
                    for &tgt in idxs {
                        if !is_eligible_target(tgt) {
                            continue;
                        }
                        if src == tgt || doc.candidates[src].overlaps(&doc.candidates[tgt]) {
                            continue;
                        }
                        if doc.candidates[src].surface != doc.candidates[tgt].surface {
                            push_edge(
                                src,
                                tgt,
                                AcquisitionRule::Aq1CaseNormalized,
                                RelationshipOrigin::CaseFoldedSurfaceMatch,
                                OperationalAuthorityClass::DeterministicNormalizedSurface,
                                "AQ1_CASE_FOLDED_SURFACE",
                                0.94,
                                key.clone(),
                            );
                        }
                    }
                }
            } else {
                let elig_srcs: Vec<usize> = idxs
                    .iter()
                    .copied()
                    .filter(|&i| doc.candidates[i].admitted_post_bc1 && doc.candidates[i].q >= 0.24)
                    .collect();
                if elig_srcs.is_empty() {
                    continue;
                }
                let mut top_q = elig_srcs.clone();
                top_q.sort_by(|&a, &b| doc.candidates[b].q.total_cmp(&doc.candidates[a].q));
                top_q.truncate(6);
                for &tgt in idxs {
                    let pos = elig_srcs.partition_point(|&s| s < tgt);
                    let lo = pos.saturating_sub(12);
                    let hi = (pos + 12).min(elig_srcs.len());
                    for &src in elig_srcs[lo..hi].iter().chain(top_q.iter()) {
                        if src != tgt
                            && !doc.candidates[src].overlaps(&doc.candidates[tgt])
                            && doc.candidates[src].surface != doc.candidates[tgt].surface
                        {
                            push_edge(
                                src,
                                tgt,
                                AcquisitionRule::Aq1CaseNormalized,
                                RelationshipOrigin::CaseFoldedSurfaceMatch,
                                OperationalAuthorityClass::DeterministicNormalizedSurface,
                                "AQ1_CASE_FOLDED_SURFACE",
                                0.94,
                                key.clone(),
                            );
                        }
                    }
                }
            }
        }
    }

    // AQ2: Explicit abbreviation / parenthetical alias / acronym / surname-to-full-name
    if cfg.aq2_alias {
        // 2a. Parenthetical definition: "Long Form (SHORT)" in same sentence
        for i in 0..n {
            let ci = &doc.candidates[i];
            if !is_eligible_surface(&ci.surface) {
                continue;
            }
            for j in (i + 1)..n {
                let cj = &doc.candidates[j];
                if cj.sentence_id != ci.sentence_id {
                    if cj.start_byte > ci.end_byte + 16 {
                        break;
                    }
                    continue;
                }
                if cj.start_byte <= ci.end_byte || cj.start_byte > ci.end_byte + 6 {
                    continue;
                }
                let between = doc
                    .text
                    .get(ci.end_byte as usize..cj.start_byte as usize)
                    .unwrap_or("");
                let after = doc
                    .text
                    .get(cj.end_byte as usize..(cj.end_byte as usize + 4).min(doc.text.len()))
                    .unwrap_or("");
                let paren_open = between.trim();
                let paren_close = after.trim_start().starts_with(')');
                if (paren_open == "(" || paren_open == ", (" || paren_open == "- (") && paren_close {
                    let i_toks = ci.tok_len();
                    let j_toks = cj.tok_len();
                    let acro_ok = (i_toks >= 2 && words_initials_match_acronym(&ci.surface, &cj.surface))
                        || (j_toks <= 2 && is_acronym_shape(&cj.surface) && i_toks >= 2);
                    if acro_ok {
                        let key = format!("aq2_paren:{}", canonical_surface_key(&cj.surface));
                        push_edge(
                            i,
                            j,
                            AcquisitionRule::Aq2ExplicitAlias,
                            RelationshipOrigin::ParentheticalAliasPattern,
                            OperationalAuthorityClass::DeterministicPatternAlias,
                            "AQ2_PAREN_DEFINITION",
                            0.92,
                            key.clone(),
                        );
                        push_edge(
                            j,
                            i,
                            AcquisitionRule::Aq2ExplicitAlias,
                            RelationshipOrigin::ParentheticalAliasPattern,
                            OperationalAuthorityClass::DeterministicPatternAlias,
                            "AQ2_PAREN_DEFINITION",
                            0.92,
                            key,
                        );
                    }
                }
            }
        }

        // 2b. Document-wide acronym <-> multi-word capitalized form (surface-deduped + bounded on repetition)
        if !acronyms.is_empty() && !multi_cap_phrases.is_empty() {
            let mut acro_by_key: BTreeMap<String, Vec<usize>> = BTreeMap::new();
            for &ai in &acronyms {
                let k = canonical_surface_key(&doc.candidates[ai].surface);
                acro_by_key.entry(k).or_default().push(ai);
            }
            let mut long_by_key: BTreeMap<String, (&str, Vec<usize>)> = BTreeMap::new();
            for &li in &multi_cap_phrases {
                let s = doc.candidates[li].surface.as_str();
                let k = canonical_surface_key(s);
                long_by_key.entry(k).or_insert_with(|| (s, Vec::new())).1.push(li);
            }
            for (ak, a_idxs) in &acro_by_key {
                let sample_a = doc.candidates[a_idxs[0]].surface.as_str();
                let key = format!("aq2_acro:{}", ak);
                for (l_surf, l_idxs) in long_by_key.values() {
                    if !words_initials_match_acronym(l_surf, sample_a) {
                        continue;
                    }
                    if a_idxs.len() * l_idxs.len() <= 576 {
                        for &ai in a_idxs {
                            let ac = &doc.candidates[ai];
                            for &li in l_idxs {
                                if ai != li && !ac.overlaps(&doc.candidates[li]) {
                                    push_edge(
                                        li,
                                        ai,
                                        AcquisitionRule::Aq2ExplicitAlias,
                                        RelationshipOrigin::AcronymInitialismPattern,
                                        OperationalAuthorityClass::DeterministicPatternAlias,
                                        "AQ2_ACRONYM_INITIALISM",
                                        0.88,
                                        key.clone(),
                                    );
                                    push_edge(
                                        ai,
                                        li,
                                        AcquisitionRule::Aq2ExplicitAlias,
                                        RelationshipOrigin::AcronymInitialismPattern,
                                        OperationalAuthorityClass::DeterministicPatternAlias,
                                        "AQ2_ACRONYM_INITIALISM",
                                        0.88,
                                        key.clone(),
                                    );
                                }
                            }
                        }
                    } else {
                        let a_srcs: Vec<usize> = a_idxs
                            .iter()
                            .copied()
                            .filter(|&i| doc.candidates[i].admitted_post_bc1 && doc.candidates[i].q >= 0.24)
                            .collect();
                        let l_srcs: Vec<usize> = l_idxs
                            .iter()
                            .copied()
                            .filter(|&i| doc.candidates[i].admitted_post_bc1 && doc.candidates[i].q >= 0.24)
                            .collect();
                        for &ai in a_idxs {
                            let pos = l_srcs.partition_point(|&s| s < ai);
                            let lo = pos.saturating_sub(12);
                            let hi = (pos + 12).min(l_srcs.len());
                            for &li in l_srcs[lo..hi].iter().chain(l_srcs.iter().take(4)) {
                                if ai != li && !doc.candidates[ai].overlaps(&doc.candidates[li]) {
                                    push_edge(
                                        li,
                                        ai,
                                        AcquisitionRule::Aq2ExplicitAlias,
                                        RelationshipOrigin::AcronymInitialismPattern,
                                        OperationalAuthorityClass::DeterministicPatternAlias,
                                        "AQ2_ACRONYM_INITIALISM",
                                        0.88,
                                        key.clone(),
                                    );
                                }
                            }
                        }
                        for &li in l_idxs {
                            let pos = a_srcs.partition_point(|&s| s < li);
                            let lo = pos.saturating_sub(12);
                            let hi = (pos + 12).min(a_srcs.len());
                            for &ai in a_srcs[lo..hi].iter().chain(a_srcs.iter().take(4)) {
                                if ai != li && !doc.candidates[ai].overlaps(&doc.candidates[li]) {
                                    push_edge(
                                        ai,
                                        li,
                                        AcquisitionRule::Aq2ExplicitAlias,
                                        RelationshipOrigin::AcronymInitialismPattern,
                                        OperationalAuthorityClass::DeterministicPatternAlias,
                                        "AQ2_ACRONYM_INITIALISM",
                                        0.88,
                                        key.clone(),
                                    );
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2c. Deterministic surname <-> full-name (bounded on high-repetition docs)
        for (sname, full_idxs) in &surname_to_full {
            if let Some(short_idxs) = single_cap_by_lower.get(sname) {
                let key = format!("aq2_surname:{}", sname);
                if full_idxs.len() * short_idxs.len() <= 576 {
                    for &fi in full_idxs {
                        for &si in short_idxs {
                            if fi == si || doc.candidates[fi].overlaps(&doc.candidates[si]) {
                                continue;
                            }
                            push_edge(
                                fi,
                                si,
                                AcquisitionRule::Aq2ExplicitAlias,
                                RelationshipOrigin::SurnameSuffixPattern,
                                OperationalAuthorityClass::DeterministicPatternAlias,
                                "AQ2_SURNAME_TO_FULLNAME",
                                0.85,
                                key.clone(),
                            );
                            push_edge(
                                si,
                                fi,
                                AcquisitionRule::Aq2ExplicitAlias,
                                RelationshipOrigin::SurnameSuffixPattern,
                                OperationalAuthorityClass::DeterministicPatternAlias,
                                "AQ2_SURNAME_TO_FULLNAME",
                                0.80,
                                key.clone(),
                            );
                        }
                    }
                } else {
                    let f_srcs: Vec<usize> = full_idxs
                        .iter()
                        .copied()
                        .filter(|&i| doc.candidates[i].admitted_post_bc1 && doc.candidates[i].q >= 0.24)
                        .collect();
                    let s_srcs: Vec<usize> = short_idxs
                        .iter()
                        .copied()
                        .filter(|&i| doc.candidates[i].admitted_post_bc1 && doc.candidates[i].q >= 0.24)
                        .collect();
                    for &si in short_idxs {
                        let pos = f_srcs.partition_point(|&s| s < si);
                        let lo = pos.saturating_sub(12);
                        let hi = (pos + 12).min(f_srcs.len());
                        for &fi in f_srcs[lo..hi].iter().chain(f_srcs.iter().take(4)) {
                            if fi != si && !doc.candidates[fi].overlaps(&doc.candidates[si]) {
                                push_edge(
                                    fi,
                                    si,
                                    AcquisitionRule::Aq2ExplicitAlias,
                                    RelationshipOrigin::SurnameSuffixPattern,
                                    OperationalAuthorityClass::DeterministicPatternAlias,
                                    "AQ2_SURNAME_TO_FULLNAME",
                                    0.85,
                                    key.clone(),
                                );
                            }
                        }
                    }
                    for &fi in full_idxs {
                        let pos = s_srcs.partition_point(|&s| s < fi);
                        let lo = pos.saturating_sub(12);
                        let hi = (pos + 12).min(s_srcs.len());
                        for &si in s_srcs[lo..hi].iter().chain(s_srcs.iter().take(4)) {
                            if fi != si && !doc.candidates[fi].overlaps(&doc.candidates[si]) {
                                push_edge(
                                    si,
                                    fi,
                                    AcquisitionRule::Aq2ExplicitAlias,
                                    RelationshipOrigin::SurnameSuffixPattern,
                                    OperationalAuthorityClass::DeterministicPatternAlias,
                                    "AQ2_SURNAME_TO_FULLNAME",
                                    0.80,
                                    key.clone(),
                                );
                            }
                        }
                    }
                }
            }
        }
    }

    // AQ3: Introductory / appositive / copular pattern within same sentence
    if cfg.aq3_intro {
        for i in 0..n {
            if fast_filter.is_some() && !is_eligible_target(i) && !is_valid_witness_src(i) {
                continue;
            }
            let ci = &doc.candidates[i];
            if !is_eligible_surface(&ci.surface) {
                continue;
            }
            for j in (i + 1)..n {
                let cj = &doc.candidates[j];
                if cj.sentence_id != ci.sentence_id {
                    if cj.sentence_id > ci.sentence_id {
                        break;
                    }
                    continue;
                }
                if cj.start_byte <= ci.end_byte || cj.start_byte > ci.end_byte + 24 {
                    continue;
                }
                if fast_filter.is_some() && !is_eligible_target(j) && !is_valid_witness_src(j) {
                    continue;
                }
                let gap = doc
                    .text
                    .get(ci.end_byte as usize..cj.start_byte as usize)
                    .unwrap_or("")
                    .trim();
                let is_intro_cue = [
                    ",", ", a", ", an", ", the", "is a", "is an", "is the", "was a", "was an",
                    "was the", "known as", "also known as", "called", "named", "aka", "a.k.a.",
                    ", or", ":",
                ]
                .iter()
                .any(|pat| gap.eq_ignore_ascii_case(pat));
                if is_intro_cue
                    && is_eligible_surface(&cj.surface)
                    && (is_capitalized_surface(&ci.surface) || is_capitalized_surface(&cj.surface))
                {
                    let key = format!(
                        "aq3:{}:{}",
                        canonical_surface_key(&ci.surface),
                        canonical_surface_key(&cj.surface)
                    );
                    push_edge(
                        i,
                        j,
                        AcquisitionRule::Aq3IntroDefinition,
                        RelationshipOrigin::AppositiveCopularPattern,
                        OperationalAuthorityClass::DeterministicSyntacticCue,
                        "AQ3_APPOSITIVE_OR_COPULAR",
                        0.76,
                        key.clone(),
                    );
                    push_edge(
                        j,
                        i,
                        AcquisitionRule::Aq3IntroDefinition,
                        RelationshipOrigin::AppositiveCopularPattern,
                        OperationalAuthorityClass::DeterministicSyntacticCue,
                        "AQ3_APPOSITIVE_OR_COPULAR",
                        0.76,
                        key,
                    );
                }
            }
        }
    }

    // AQ4: Structural containment (recorded for geometry/exclusion awareness; skipped in fast exact-register mode)
    if cfg.aq4_containment && fast_filter.is_none() {
        for i in 0..n {
            let ci = &doc.candidates[i];
            let j_start = doc.candidates.partition_point(|c| c.start_byte < ci.start_byte);
            for j in j_start..n {
                if i == j {
                    continue;
                }
                let cj = &doc.candidates[j];
                if cj.start_byte > ci.end_byte {
                    break;
                }
                if ci.start_byte <= cj.start_byte
                    && cj.end_byte <= ci.end_byte
                    && (ci.start_byte, ci.end_byte) != (cj.start_byte, cj.end_byte)
                {
                    let key = format!("aq4:{}", canonical_surface_key(&ci.surface));
                    push_edge(
                        i,
                        j,
                        AcquisitionRule::Aq4StructuralContainment,
                        RelationshipOrigin::SpanContainmentGeometry,
                        OperationalAuthorityClass::DeterministicSpanGeometry,
                        "AQ4_SPAN_CONTAINMENT",
                        0.60,
                        key,
                    );
                }
            }
        }
    }

    // AQ5: Super-entity head / multi-token prefix-suffix compatibility (non-overlapping)
    if cfg.aq5_super_entity {
        let mut head_token_map: BTreeMap<String, Vec<usize>> = BTreeMap::new();
        let mut raw_head_counts: BTreeMap<String, usize> = BTreeMap::new();
        for (i, c) in doc.candidates.iter().enumerate() {
            let surf = doc
                .text
                .get(c.start_byte as usize..c.end_byte as usize)
                .unwrap_or(c.surface.as_str())
                .trim();
            if c.tok_len() >= 2 && is_capitalized_surface(surf) && is_eligible_surface(surf) {
                let toks: Vec<&str> = surf
                    .split_whitespace()
                    .map(|w| w.trim_matches(|ch: char| !ch.is_alphanumeric()))
                    .filter(|w| !w.is_empty())
                    .collect();
                if toks.len() >= 2 {
                    if let Some(&last) = toks.last() {
                        let ll = last.to_ascii_lowercase();
                        if last.len() >= 4 && !is_stopword_lower(&ll) && is_capitalized_surface(last) {
                            *raw_head_counts.entry(ll.clone()).or_insert(0) += 1;
                            if is_eligible_target(i) || is_valid_witness_src(i) {
                                head_token_map.entry(ll).or_default().push(i);
                            }
                        }
                    }
                    let first = toks[0];
                    let fl = first.to_ascii_lowercase();
                    if first.len() >= 4 && !is_stopword_lower(&fl) && is_capitalized_surface(first) {
                        *raw_head_counts.entry(fl.clone()).or_insert(0) += 1;
                        if is_eligible_target(i) || is_valid_witness_src(i) {
                            head_token_map.entry(fl).or_default().push(i);
                        }
                    }
                }
            }
        }
        for (head_w, idxs) in &head_token_map {
            let raw_cnt = raw_head_counts.get(head_w).copied().unwrap_or(idxs.len());
            if idxs.len() < 2 || raw_cnt > 24 {
                continue;
            }
            let key = format!("aq5_head:{}", head_w);
            for &a in idxs {
                for &b in idxs {
                    if a == b || doc.candidates[a].overlaps(&doc.candidates[b]) {
                        continue;
                    }
                    let la = canonical_surface_key(&doc.candidates[a].surface);
                    let lb = canonical_surface_key(&doc.candidates[b].surface);
                    if la == lb {
                        continue;
                    }
                    // Require at least 2 shared non-stopword tokens or one phrase contained as token-subsequence of the other
                    let ta: BTreeSet<&str> = la.split_whitespace().filter(|w| !is_stopword_lower(w)).collect();
                    let tb: BTreeSet<&str> = lb.split_whitespace().filter(|w| !is_stopword_lower(w)).collect();
                    let shared = ta.intersection(&tb).count();
                    if shared >= 2 || (shared >= 1 && (ta.is_subset(&tb) || tb.is_subset(&ta))) {
                        push_edge(
                            a,
                            b,
                            AcquisitionRule::Aq5SuperEntityRelation,
                            RelationshipOrigin::SuperEntityHeadCompatibility,
                            OperationalAuthorityClass::DeterministicSpanGeometry,
                            "AQ5_SUPER_ENTITY_SHARED_SUBPHRASE",
                            0.65,
                            key.clone(),
                        );
                    }
                }
            }
        }
    }

    // AQ6: Repeated contextual compatibility (non-overlapping capitalized/admitted spans sharing >= 2 non-stopword context tokens within +/-2 tokens)
    if cfg.aq6_context_compat && !doc.tokens.is_empty() {
        let mut cand_ctx: Vec<(usize, BTreeSet<u32>, u32)> = Vec::new();
        for (i, c) in doc.candidates.iter().enumerate() {
            let surf = doc
                .text
                .get(c.start_byte as usize..c.end_byte as usize)
                .unwrap_or(c.surface.as_str());
            if !c.admitted_post_bc1 && !is_capitalized_surface(surf) {
                continue;
            }
            if !is_eligible_surface(surf) {
                continue;
            }
            let ts = c.tok_start as usize;
            let te = c.tok_end as usize;
            if ts >= doc.tokens.len() || te > doc.tokens.len() || ts >= te {
                continue;
            }
            let mut ctx_ids = BTreeSet::new();
            for ti in ts.saturating_sub(2)..ts {
                ctx_ids.insert(doc.tokens[ti].norm_id);
            }
            for ti in te..(te + 2).min(doc.tokens.len()) {
                ctx_ids.insert(doc.tokens[ti].norm_id);
            }
            if ctx_ids.len() >= 2 {
                let head_norm = doc.tokens[te - 1].norm_id;
                cand_ctx.push((i, ctx_ids, head_norm));
            }
            if cand_ctx.len() >= 128 {
                break;
            }
        }
        // Bounded O(min(M, 128)^2) scan
        let cap_m = cand_ctx.len().min(128);
        for x in 0..cap_m {
            let (i, ref ci_ctx, hi) = cand_ctx[x];
            let s_i = doc
                .text
                .get(doc.candidates[i].start_byte as usize..doc.candidates[i].end_byte as usize)
                .unwrap_or(doc.candidates[i].surface.as_str());
            for y in (x + 1)..cap_m {
                let (j, ref cj_ctx, hj) = cand_ctx[y];
                if doc.candidates[i].overlaps(&doc.candidates[j]) {
                    continue;
                }
                if hi != hj && ci_ctx.intersection(cj_ctx).count() < 2 {
                    continue;
                }
                let s_j = doc
                    .text
                    .get(doc.candidates[j].start_byte as usize..doc.candidates[j].end_byte as usize)
                    .unwrap_or(doc.candidates[j].surface.as_str());
                if s_i.eq_ignore_ascii_case(s_j) {
                    continue;
                }
                if hi == hj && ci_ctx.intersection(cj_ctx).count() >= 1 {
                    let key = format!("aq6_ctx:{}", hi);
                    push_edge(
                        i,
                        j,
                        AcquisitionRule::Aq6RepeatedContextualCompat,
                        RelationshipOrigin::ContextualWindowOverlap,
                        OperationalAuthorityClass::DeterministicContextHeuristic,
                        "AQ6_SHARED_HEAD_AND_CONTEXT",
                        0.50,
                        key.clone(),
                    );
                    push_edge(
                        j,
                        i,
                        AcquisitionRule::Aq6RepeatedContextualCompat,
                        RelationshipOrigin::ContextualWindowOverlap,
                        OperationalAuthorityClass::DeterministicContextHeuristic,
                        "AQ6_SHARED_HEAD_AND_CONTEXT",
                        0.50,
                        key,
                    );
                }
            }
        }
    }

    // AQ7: Competing / contradictory association across linked candidates with conflicting frozen Pass-1 decisions
    drop(push_edge);
    if cfg.aq7_competing {
        let mut conflict_pairs: Vec<(usize, usize, String)> = Vec::new();
        for r in &rels {
            if !matches!(
                r.rule,
                AcquisitionRule::Aq0ExactSurface
                    | AcquisitionRule::Aq1CaseNormalized
                    | AcquisitionRule::Aq2ExplicitAlias
                    | AcquisitionRule::Aq3IntroDefinition
            ) {
                continue;
            }
            let sc = &doc.candidates[r.source_cand_idx];
            let tc = &doc.candidates[r.target_cand_idx];
            if !sc.admitted_post_bc1 || !tc.admitted_post_bc1 || sc.overlaps(tc) {
                continue;
            }
            let conflict = match (sc.frozen_disposition, tc.frozen_disposition) {
                (
                    RecognitionDisposition::EntityTyped(a),
                    RecognitionDisposition::EntityTyped(b),
                ) => a != b,
                (
                    RecognitionDisposition::EntityTyped(_),
                    RecognitionDisposition::EntityOutOfOntology,
                )
                | (
                    RecognitionDisposition::EntityOutOfOntology,
                    RecognitionDisposition::EntityTyped(_),
                ) => true,
                _ => false,
            };
            if conflict {
                conflict_pairs.push((r.source_cand_idx, r.target_cand_idx, r.binding_key.clone()));
            }
        }
        for (s, t, key) in conflict_pairs {
            let rule = AcquisitionRule::Aq7CompetingContradictory;
            if s != t && seen_edges.insert((s, t, rule as u8)) {
                let sc = &doc.candidates[s];
                let tc = &doc.candidates[t];
                let s_dist = (sc.sentence_id as isize - tc.sentence_id as isize).unsigned_abs();
                let p_dist = (sc.paragraph_id as isize - tc.paragraph_id as isize).unsigned_abs();
                let causal = sc.end_byte <= tc.start_byte && !sc.overlaps(tc);
                if causal {
                    report.causal_relationships += 1;
                }
                if !sc.overlaps(tc) {
                    report.non_overlapping_relationships += 1;
                }
                report.counts_by_rule[rule as usize] += 1;
                rels.push(OperationalRelationship {
                    rel_id: next_id,
                    source_cand_idx: s,
                    target_cand_idx: t,
                    rule,
                    origin: RelationshipOrigin::FrozenPredictionConflictDetector,
                    authority_class: OperationalAuthorityClass::OperationalConflictSignal,
                    derivation_rule: "AQ7_COMPETING_FROZEN_PREDICTION",
                    strength: 1.0,
                    sentence_distance: s_dist,
                    paragraph_distance: p_dist,
                    causal_for_target: causal,
                    binding_key: key,
                });
                next_id += 1;
            }
        }
    }

    report.total_relationships = rels.len();
    (rels, report)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn mk_cand(
        idx: usize,
        text: &str,
        needle: &str,
        occ: usize,
        sent_id: u32,
        disp: RecognitionDisposition,
    ) -> OperationalCandidate {
        let mut start = 0usize;
        let mut found = 0usize;
        for k in 0..=occ {
            let pos = text[start..].find(needle).expect("needle in text");
            found = start + pos;
            if k < occ {
                start = found + needle.len();
            }
        }
        let end = found + needle.len();
        let best_t = match disp {
            RecognitionDisposition::EntityTyped(c) => c,
            _ => EntityClass::Person,
        };
        OperationalCandidate {
            cand_idx: idx,
            start_byte: found as u32,
            end_byte: end as u32,
            tok_start: idx as u32 * 2,
            tok_end: idx as u32 * 2 + needle.split_whitespace().count() as u32,
            sentence_id: sent_id,
            paragraph_id: 0,
            section_id: 0,
            surface: needle.to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.5,
            q: 0.85,
            z_t: [0.5, 0.1, 0.1, 0.1],
            r_probs: [0.6, 0.15, 0.15, 0.1],
            z_u: 2.0,
            u: 0.9,
            best_type: best_t,
            best_type_prob: 0.6,
            second_type_prob: 0.15,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: disp,
            feature_digest_u64: idx as u64,
            base_feat_count: 10,
            rf3_feat_count: 1,
            rf1_feat_count: 2,
        }
    }

    #[test]
    fn acquires_aq0_through_aq7_without_gold_fields() {
        let text = "World Health Organization (WHO) met Dr. Elena Vance. Vance visited WHO. WHO, a UN agency, met Jordan. Jordan borders Syria.";
        let cands = vec![
            mk_cand(0, text, "World Health Organization", 0, 0, RecognitionDisposition::EntityTyped(EntityClass::Org)),
            mk_cand(1, text, "WHO", 0, 0, RecognitionDisposition::EntityTypeUnknown),
            mk_cand(2, text, "Dr. Elena Vance", 0, 0, RecognitionDisposition::EntityTyped(EntityClass::Person)),
            mk_cand(3, text, "Vance", 1, 1, RecognitionDisposition::EntityTypeUnknown),
            mk_cand(4, text, "WHO", 1, 1, RecognitionDisposition::EntityTypeUnknown),
            mk_cand(5, text, "WHO", 2, 2, RecognitionDisposition::EntityTypeUnknown),
            mk_cand(6, text, "UN agency", 0, 2, RecognitionDisposition::EntityTyped(EntityClass::Org)),
            mk_cand(7, text, "Jordan", 0, 2, RecognitionDisposition::EntityTyped(EntityClass::Person)),
            mk_cand(8, text, "Jordan", 1, 3, RecognitionDisposition::EntityTyped(EntityClass::Place)),
        ];
        let doc = OperationalDocument {
            doc_id: "opaque_doc_001".to_string(),
            generation_id: "DVRVGEN2".to_string(),
            generation_sha256: "test".to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 52), (53, 71), (72, 102), (103, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: cands,
        };
        let (rels, report) = acquire_operational_relationships(&doc, &AcquisitionConfig::ALL);
        assert!(report.counts_by_rule[AcquisitionRule::Aq0ExactSurface as usize] > 0, "aq0=0 rels={:?}", rels);
        assert!(report.counts_by_rule[AcquisitionRule::Aq2ExplicitAlias as usize] > 0, "aq2=0 rels={:?}", rels);
        assert!(report.counts_by_rule[AcquisitionRule::Aq3IntroDefinition as usize] > 0, "aq3=0 c5=({},{}), c6=({},{}) rels={:?}", doc.candidates[5].start_byte, doc.candidates[5].end_byte, doc.candidates[6].start_byte, doc.candidates[6].end_byte, rels);
        assert!(report.counts_by_rule[AcquisitionRule::Aq7CompetingContradictory as usize] > 0, "aq7=0 rels={:?}", rels);
        assert!(rels.iter().any(|r| r.derivation_rule == "AQ2_PAREN_DEFINITION"));
        assert!(rels.iter().any(|r| r.derivation_rule == "AQ2_SURNAME_TO_FULLNAME"));
        assert!(rels.iter().any(|r| r.derivation_rule == "AQ7_COMPETING_FROZEN_PREDICTION"));
    }
}
