//! PH-03 Three Eyes: shared token preparation, Eye II (Thompson structural recognition),
//! Eye III (Levenshtein/OSA approximate recognition), selective cooperation, provenance, and
//! access-boundary enforcement (PH-03D through PH-03H).

use crate::generation::LexicalGeneration;
use crate::identity::IdentityRef;
use crate::recognition::{
    AcquisitionBudget, Candidate, Eligibility, Evidence, PreparedSource, Selection, SourceBinding,
};
use dragonfly_alex::{ScopeKey, SurfaceSource};
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::{
    ApproximateDictionary, Limits as ApproxLimits, Query as ApproxDictQuery, SnapshotId,
    Status as ApproxStatus,
};
use dragonfly_nfa::{
    CompileError as NfaCompileError, CompileLimits, Matches, Pattern, PreparedInput, Program,
    Region, Rule, ScanError as NfaScanError, ScanLimits, Scratch, Status as NfaStatus, Token,
};
use std::collections::{BTreeMap, BTreeSet};
use std::sync::Arc;
use std::time::Instant;

/// Reserved token id for out-of-vocabulary words in [`StructuralVocabulary`].
pub const UNKNOWN_TOKEN_ID: u32 = 0;

/// Built-in structural token class bits (`0..64`; bits `4..64` are available for domain callers).
pub const CLASS_EXACT_HIT: u8 = 0;
pub const CLASS_EXACT_ELIGIBLE: u8 = 1;
pub const CLASS_HAS_DIGIT: u8 = 2;
pub const CLASS_CAPITALIZED: u8 = 3;

/// Shared lazily-built token/region representation derived from [`PreparedSource`] (PH-03D sec 16).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PreparedTokens {
    pub tokens: Vec<Token>,
    pub regions: Vec<Region>,
    /// Canonical byte span `(start, end)` per token inside `PreparedSource::canonical()`.
    pub canonical_spans: Vec<(usize, usize)>,
}

impl PreparedTokens {
    /// Builds tokens and contiguous sentence/clause regions from `prepared`, resolving every
    /// token to exact original UTF-8 byte coordinates `[start, end)`.
    pub fn build(
        prepared: &PreparedSource,
        vocab: &StructuralVocabulary,
        exact_evidence: Option<&Evidence>,
    ) -> Self {
        let canon = prepared.canonical();
        let original = prepared.original();
        let mut tokens = Vec::new();
        let mut canonical_spans = Vec::new();
        let mut regions = Vec::new();

        // Collect canonical slices from exact evidence if supplied so CLASS_EXACT_HIT /
        // CLASS_EXACT_ELIGIBLE bits can be attached declaratively without re-scanning.
        let mut region_start = 0usize;
        let mut prev_orig_end: Option<usize> = None;
        let mut pending_period_break = false;

        let mut i = 0usize;
        let bytes = canon.as_bytes();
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
            let mut end = i;
            let raw_word = &canon[start..end];
            let mut ended_with_period = false;
            if vocab.lookup_id(raw_word) == UNKNOWN_TOKEN_ID
                && raw_word.len() > 1
                && raw_word.ends_with('.')
            {
                let trimmed = raw_word.trim_end_matches('.');
                if !trimmed.is_empty() {
                    end = start + trimmed.len();
                    ended_with_period = true;
                }
            }

            let Some((orig_start, orig_end)) = prepared.source_interval(start, end) else {
                continue;
            };

            // Determine whether a structural sentence/line boundary separates `prev_orig_end` and
            // `orig_start`.
            let gap_break = prev_orig_end.is_some_and(|prev_end| {
                prev_end <= orig_start && orig_start <= original.len() && {
                    let gap = &original[prev_end..orig_start];
                    gap.contains('\n')
                        || gap.contains('!')
                        || gap.contains('?')
                        || gap.contains(';')
                        || gap.contains('.')
                }
            });
            if (pending_period_break || gap_break) && tokens.len() > region_start {
                regions.push(Region {
                    first: region_start as u32,
                    end: tokens.len() as u32,
                });
                region_start = tokens.len();
            }
            pending_period_break = ended_with_period;

            let word = &canon[start..end];
            let id = vocab.lookup_id(word);
            let mut classes = vocab.lookup_classes(word);
            if word.chars().any(|c| c.is_ascii_digit()) {
                classes |= 1u64 << CLASS_HAS_DIGIT;
            }
            if original[orig_start..orig_end]
                .chars()
                .next()
                .is_some_and(char::is_uppercase)
            {
                classes |= 1u64 << CLASS_CAPITALIZED;
            }
            if let Some(ev) = exact_evidence {
                for cand in &ev.candidates {
                    // Token overlaps exact candidate if their source intervals overlap.
                    if cand.source_span.0 < orig_end && orig_start < cand.source_span.1 {
                        classes |= 1u64 << CLASS_EXACT_HIT;
                        if cand.eligibility == Eligibility::Eligible {
                            classes |= 1u64 << CLASS_EXACT_ELIGIBLE;
                        }
                    }
                }
            }

            tokens.push(Token {
                id,
                start: orig_start as u32,
                end: orig_end as u32,
                classes,
            });
            canonical_spans.push((start, end));
            prev_orig_end = Some(orig_end);
        }

        if tokens.len() > region_start {
            regions.push(Region {
                first: region_start as u32,
                end: tokens.len() as u32,
            });
        }

        Self {
            tokens,
            regions,
            canonical_spans,
        }
    }
}

/// Deterministic structural token vocabulary mapping canonical word surfaces to dense `u32`
/// token identifiers and caller-declared `u64` class bitmasks.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct StructuralVocabulary {
    words: BTreeMap<String, (u32, u64)>,
    by_id: BTreeMap<u32, String>,
    next_id: u32,
}

impl StructuralVocabulary {
    pub fn new() -> Self {
        Self {
            words: BTreeMap::new(),
            by_id: BTreeMap::new(),
            next_id: 1,
        }
    }

    /// Registers or updates a canonical token string, returning its dense `u32` token id.
    pub fn define(&mut self, canonical_word: &str, classes: u64) -> u32 {
        if let Some((id, existing)) = self.words.get_mut(canonical_word) {
            *existing |= classes;
            return *id;
        }
        let id = self.next_id;
        self.next_id = self.next_id.checked_add(1).expect("vocabulary id overflow");
        self.words.insert(canonical_word.to_owned(), (id, classes));
        self.by_id.insert(id, canonical_word.to_owned());
        id
    }

    #[inline]
    pub fn word_for_id(&self, id: u32) -> Option<&str> {
        self.by_id.get(&id).map(String::as_str)
    }

    #[inline]
    pub fn lookup_id(&self, canonical_word: &str) -> u32 {
        self.words
            .get(canonical_word)
            .map_or(UNKNOWN_TOKEN_ID, |&(id, _)| id)
    }

    #[inline]
    pub fn lookup_classes(&self, canonical_word: &str) -> u64 {
        self.words.get(canonical_word).map_or(0, |&(_, c)| c)
    }

    pub fn token_count(&self) -> usize {
        self.words.len()
    }

    pub fn digest(&self) -> [u8; 32] {
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"pharos.structural-vocab/v1\0");
        hasher.update(&(self.words.len() as u64).to_le_bytes());
        for (word, (id, classes)) in &self.words {
            hasher.update(&(word.len() as u64).to_le_bytes());
            hasher.update(word.as_bytes());
            hasher.update(&id.to_le_bytes());
            hasher.update(&classes.to_le_bytes());
        }
        *hasher.finalize().as_bytes()
    }
}

/// Whether a Thompson rule has a proven mandatory literal token requirement (for complete
/// exact-guided structural skipping vs required general-region fallback).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MandatoryRequirement {
    /// Every accepting execution path of this rule consumes at least one of these literal token
    /// ids; skipping regions/documents containing none of them preserves 100% completeness.
    RequiredLiterals(Vec<u32>),
    /// The rule may match using `Class`, `Any`, or unconstrained alternatives; general scanning is
    /// required for completeness.
    Unconstrained,
}

/// Conservative static AST analysis of mandatory literal tokens in a `dragonfly_nfa::Pattern`.
pub fn analyze_mandatory_literals(pattern: &Pattern) -> MandatoryRequirement {
    match pattern {
        Pattern::Literal(id) => MandatoryRequirement::RequiredLiterals(vec![*id]),
        Pattern::Class(_) | Pattern::Any | Pattern::Gap { .. } | Pattern::Boundary(_) => {
            MandatoryRequirement::Unconstrained
        }
        Pattern::Optional(_) => MandatoryRequirement::Unconstrained,
        Pattern::Capture { body, .. } => analyze_mandatory_literals(body),
        Pattern::Repeat { body, min, .. } => {
            if *min == 0 {
                MandatoryRequirement::Unconstrained
            } else {
                analyze_mandatory_literals(body)
            }
        }
        Pattern::Seq(items) => {
            let mut acc: BTreeSet<u32> = BTreeSet::new();
            let mut any_required = false;
            for item in items {
                if let MandatoryRequirement::RequiredLiterals(ids) =
                    analyze_mandatory_literals(item)
                {
                    acc.extend(ids);
                    any_required = true;
                }
            }
            if any_required {
                MandatoryRequirement::RequiredLiterals(acc.into_iter().collect())
            } else {
                MandatoryRequirement::Unconstrained
            }
        }
        Pattern::Alt(branches) => {
            if branches.is_empty() {
                return MandatoryRequirement::Unconstrained;
            }
            let mut acc: BTreeSet<u32> = BTreeSet::new();
            for b in branches {
                match analyze_mandatory_literals(b) {
                    MandatoryRequirement::RequiredLiterals(ids) => acc.extend(ids),
                    MandatoryRequirement::Unconstrained => {
                        return MandatoryRequirement::Unconstrained;
                    }
                }
            }
            MandatoryRequirement::RequiredLiterals(acc.into_iter().collect())
        }
    }
}

/// Versioned declaration of one bounded Thompson structural rule.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StructuralRuleSpec {
    pub id: u32,
    pub version: u32,
    pub name: String,
    pub domain: String,
    pub pattern: Pattern,
    /// Optional capture slot ids whose captured spans may be investigated by Eye III when not
    /// already matched cleanly by Eye I.
    pub approx_capture_slots: Vec<u8>,
}

/// Compiled structural program set carried by a generation or organ without re-compiling on
/// unrelated metadata or lexical-alias mutations.
#[derive(Debug)]
pub struct StructuralProgramSet {
    pub(crate) vocabulary: Arc<StructuralVocabulary>,
    pub(crate) program: Arc<Program>,
    pub(crate) specs: Vec<StructuralRuleSpec>,
    pub(crate) mandatory: BTreeMap<u32, MandatoryRequirement>,
    pub(crate) by_id: BTreeMap<u32, usize>,
    pub(crate) digest: [u8; 32],
}

impl StructuralProgramSet {
    pub fn compile(
        vocabulary: Arc<StructuralVocabulary>,
        specs: Vec<StructuralRuleSpec>,
        limits: &CompileLimits,
    ) -> Result<Self, NfaCompileError> {
        let rules: Vec<Rule> = specs
            .iter()
            .map(|s| Rule::new(s.id, s.pattern.clone()))
            .collect();
        let program = Program::compile(&rules, limits)?;

        let mut mandatory = BTreeMap::new();
        let mut by_id = BTreeMap::new();
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"pharos.structural-program/v1\0");
        hasher.update(&vocabulary.digest());
        hasher.update(&(specs.len() as u64).to_le_bytes());

        for (idx, spec) in specs.iter().enumerate() {
            by_id.insert(spec.id, idx);
            let req = analyze_mandatory_literals(&spec.pattern);
            mandatory.insert(spec.id, req);
            hasher.update(&spec.id.to_le_bytes());
            hasher.update(&spec.version.to_le_bytes());
            hasher.update(&(spec.name.len() as u64).to_le_bytes());
            hasher.update(spec.name.as_bytes());
            hasher.update(&(spec.domain.len() as u64).to_le_bytes());
            hasher.update(spec.domain.as_bytes());
            let pat_dbg = format!("{:?}", spec.pattern);
            hasher.update(&(pat_dbg.len() as u64).to_le_bytes());
            hasher.update(pat_dbg.as_bytes());
        }
        let digest = *hasher.finalize().as_bytes();

        Ok(Self {
            vocabulary,
            program: Arc::new(program),
            specs,
            mandatory,
            by_id,
            digest,
        })
    }

    pub fn digest(&self) -> [u8; 32] {
        self.digest
    }

    pub fn rule_count(&self) -> usize {
        self.specs.len()
    }

    pub fn instruction_count(&self) -> usize {
        self.program.instruction_count()
    }

    pub fn packed_bytes(&self) -> usize {
        self.program.packed_bytes()
    }

    pub fn vocabulary(&self) -> &Arc<StructuralVocabulary> {
        &self.vocabulary
    }

    /// Returns `Some(missing_ids)` if every rule has a `RequiredLiterals` proof and NONE of those
    /// required literal words even appear in `canonical` (enabling zero-tokenization skipping!).
    pub fn can_skip_canonical(&self, canonical: &str) -> Option<Vec<u32>> {
        if self.specs.is_empty() {
            return Some(Vec::new());
        }
        let mut all_required = BTreeSet::new();
        for req in self.mandatory.values() {
            match req {
                MandatoryRequirement::RequiredLiterals(ids) => {
                    all_required.extend(ids.iter().copied())
                }
                MandatoryRequirement::Unconstrained => return None,
            }
        }
        if all_required.is_empty() {
            return None;
        }
        for &id in &all_required {
            let word = self.vocabulary.word_for_id(id)?;
            if canonical.contains(word) {
                return None;
            }
        }
        Some(all_required.into_iter().collect())
    }

    /// Returns `true` if every rule has a `RequiredLiterals` proof and NONE of those required
    /// literal token ids appear anywhere in `tokens`.
    pub fn can_skip_safely(&self, tokens: &[Token]) -> Option<Vec<u32>> {
        if self.specs.is_empty() {
            return Some(Vec::new());
        }
        let mut all_required = BTreeSet::new();
        for req in self.mandatory.values() {
            match req {
                MandatoryRequirement::RequiredLiterals(ids) => {
                    all_required.extend(ids.iter().copied())
                }
                MandatoryRequirement::Unconstrained => return None,
            }
        }
        if all_required.is_empty() {
            return None;
        }
        if tokens.iter().any(|t| all_required.contains(&t.id)) {
            None
        } else {
            Some(all_required.into_iter().collect())
        }
    }
}

/// Captured structural slot preserving both token and original UTF-8 byte coordinates (including
/// empty zero-width captures).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct StructuralCapture {
    pub slot: u8,
    pub token_span: (u32, u32),
    pub source_span: (usize, usize),
}

/// One structural witness emitted by Thompson (`dragonfly-nfa`, Eye II).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StructuralWitness {
    pub rule_id: u32,
    pub rule_version: u32,
    pub rule_name: String,
    pub domain: String,
    pub region_index: u32,
    pub token_span: (u32, u32),
    pub source_span: (usize, usize),
    pub captures: Vec<Option<StructuralCapture>>,
    pub generation_digest: [u8; 32],
    pub profile_digest: [u8; 32],
    pub binding: SourceBinding,
    pub completion: NfaStatus,
}

/// Complete output of a structural acquisition pass.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct StructuralEvidence {
    pub generation_digest: [u8; 32],
    pub profile_digest: [u8; 32],
    pub program_digest: [u8; 32],
    pub binding: SourceBinding,
    pub regions_total: usize,
    pub regions_scanned: usize,
    pub completion: NfaStatus,
    pub witnesses: Vec<StructuralWitness>,
    pub currentness: Currentness,
}

/// Runs bounded structural recognition over shared `PreparedTokens`.
pub fn run_structural(
    generation: &LexicalGeneration,
    programs: &StructuralProgramSet,
    prepared: &PreparedSource,
    binding: &SourceBinding,
    exact_evidence: Option<&Evidence>,
    limits: &ScanLimits,
) -> Result<StructuralEvidence, NfaScanError> {
    let pt = prepared.get_or_init_tokens(&programs.vocabulary, exact_evidence);
    run_structural_over_regions(
        generation,
        programs,
        pt,
        None,
        binding,
        limits,
        Currentness::Current,
    )
}

pub(crate) fn run_structural_over_regions(
    generation: &LexicalGeneration,
    programs: &StructuralProgramSet,
    pt: &PreparedTokens,
    selected_regions: Option<&[usize]>,
    binding: &SourceBinding,
    limits: &ScanLimits,
    currentness: Currentness,
) -> Result<StructuralEvidence, NfaScanError> {
    let mut scratch = Scratch::new();
    let mut matches = Matches::new();
    let mut witnesses = Vec::new();
    let mut final_status = NfaStatus::Complete;
    let mut regions_scanned = 0usize;

    match selected_regions {
        None => {
            regions_scanned = pt.regions.len();
            let input = PreparedInput {
                tokens: &pt.tokens,
                regions: &pt.regions,
                normalization: 3,
                generation: generation.publication(),
            };
            programs
                .program
                .scan(&input, &mut scratch, limits, &mut matches)?;
            final_status = matches.status();
            collect_witnesses(
                generation,
                programs,
                &matches,
                binding,
                0,
                final_status,
                &mut witnesses,
            );
        }
        Some(indices) => {
            for &reg_idx in indices {
                let reg = pt.regions[reg_idx];
                let slice = &pt.tokens[reg.first as usize..reg.end as usize];
                let local_region = [Region {
                    first: 0,
                    end: slice.len() as u32,
                }];
                let input = PreparedInput {
                    tokens: slice,
                    regions: &local_region,
                    normalization: 3,
                    generation: generation.publication(),
                };
                programs
                    .program
                    .scan(&input, &mut scratch, limits, &mut matches)?;
                regions_scanned += 1;
                let st = matches.status();
                collect_witnesses(
                    generation,
                    programs,
                    &matches,
                    binding,
                    reg.first,
                    st,
                    &mut witnesses,
                );
                if st != NfaStatus::Complete {
                    final_status = st;
                    break;
                }
            }
        }
    }

    Ok(StructuralEvidence {
        generation_digest: generation.digest(),
        profile_digest: generation.profile_digest(),
        program_digest: programs.digest(),
        binding: binding.clone(),
        regions_total: pt.regions.len(),
        regions_scanned,
        completion: final_status,
        witnesses,
        currentness,
    })
}

fn collect_witnesses(
    generation: &LexicalGeneration,
    programs: &StructuralProgramSet,
    matches: &Matches,
    binding: &SourceBinding,
    tok_offset: u32,
    completion: NfaStatus,
    out: &mut Vec<StructuralWitness>,
) {
    for view in matches.iter() {
        let Some(&spec_idx) = programs.by_id.get(&view.rule.0) else {
            continue;
        };
        let spec = &programs.specs[spec_idx];
        let captures = view
            .captures
            .iter()
            .enumerate()
            .map(|(slot, cap)| {
                cap.map(|c| StructuralCapture {
                    slot: slot as u8,
                    token_span: (c.token_start + tok_offset, c.token_end + tok_offset),
                    source_span: (c.byte_start as usize, c.byte_end as usize),
                })
            })
            .collect();
        out.push(StructuralWitness {
            rule_id: spec.id,
            rule_version: spec.version,
            rule_name: spec.name.clone(),
            domain: spec.domain.clone(),
            region_index: view.region,
            token_span: (view.token_start + tok_offset, view.token_end + tok_offset),
            source_span: (view.byte_start as usize, view.byte_end as usize),
            captures,
            generation_digest: generation.digest(),
            profile_digest: generation.profile_digest(),
            binding: binding.clone(),
            completion,
        });
    }
}

// ============================================================================
// Eye III · Approximate Lexical Recognition (dragonfly-lev / dragonfly-lev-chrysalis)
// ============================================================================

/// Which admitted lexical population the approximate dictionary indexes.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ApproximatePopulation {
    /// Every canonical admitted literal surface in the generation (`<= 256` bytes), linked back to
    /// the generation's `SurfaceRefIndex` without duplicating identity truth.
    AdmittedSurfaces,
    /// Selective anchor tokens from `generation.anchors()`.
    Anchors,
}

/// First-use build metrics for lazy `ApproximateIndex` materialization (PH-03D rule 9: deferred
/// construction is always measured and reported separately).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ApproximateBuildMetrics {
    pub build_ns: u64,
    pub keys_indexed: usize,
    pub keys_excluded: usize,
}

/// Lazily initialized Chrysalis-FST approximate index attached to a [`LexicalGeneration`].
pub struct ApproximateIndex {
    dict: ApproximateDictionary,
    snapshot_id: SnapshotId,
    population: ApproximatePopulation,
    metrics: ApproximateBuildMetrics,
}

impl ApproximateIndex {
    pub(crate) fn build_from_generation(
        generation: &LexicalGeneration,
        population: ApproximatePopulation,
    ) -> Result<Self, String> {
        let t0 = Instant::now();
        let dict = ApproximateDictionary::new().map_err(|e| format!("{e:?}"))?;
        let mut entries: Vec<(&str, u64)> = Vec::new();
        let mut excluded = 0usize;

        match population {
            ApproximatePopulation::AdmittedSurfaces => {
                let inventory = generation.inventory();
                entries.reserve(inventory.surfaces.len());
                for surface in &inventory.surfaces {
                    match core::str::from_utf8(&surface.pattern) {
                        Ok(s) if s.len() <= dragonfly_lev_chrysalis::MAX_KEY_BYTES => {
                            entries.push((s, surface.surface_id));
                        }
                        _ => excluded += 1,
                    }
                }
            }
            ApproximatePopulation::Anchors => {
                let anchors = generation.anchors();
                entries.reserve(anchors.len());
                for (anchor, ids) in anchors {
                    if let Some(&first_id) = ids.first() {
                        if anchor.len() <= dragonfly_lev_chrysalis::MAX_KEY_BYTES {
                            entries.push((anchor.as_str(), first_id));
                        } else {
                            excluded += 1;
                        }
                    }
                }
            }
        }

        let keys_indexed = entries.len();
        if !entries.is_empty() {
            dict.insert_all(entries).map_err(|e| format!("{e:?}"))?;
            let _ = dict.force_rebuild().map_err(|e| format!("{e:?}"))?;
        }
        let snapshot_id = dict.snapshot().map_err(|e| format!("{e:?}"))?.id();
        let build_ns = t0.elapsed().as_nanos().min(u128::from(u64::MAX)) as u64;

        Ok(Self {
            dict,
            snapshot_id,
            population,
            metrics: ApproximateBuildMetrics {
                build_ns,
                keys_indexed,
                keys_excluded: excluded,
            },
        })
    }

    pub fn snapshot_id(&self) -> SnapshotId {
        self.snapshot_id
    }

    pub fn population(&self) -> ApproximatePopulation {
        self.population
    }

    pub fn build_metrics(&self) -> ApproximateBuildMetrics {
        self.metrics
    }

    pub fn dictionary(&self) -> &ApproximateDictionary {
        &self.dict
    }
}

/// Request specification for one approximate lexical query.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ApproximateQuerySpec {
    pub query_text: String,
    pub source_span: Option<(usize, usize)>,
    pub policy: Policy,
    pub radius: Radius,
    pub limits: ApproxLimits,
    pub scope: ScopeKey,
}

/// One competing approximate match candidate, preserving every associated identity reference and
/// its scope eligibility without collapsing tied distances.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ApproximateCandidate {
    pub key: String,
    pub surface_id: u64,
    pub distance: u8,
    pub identities: Vec<(IdentityRef, SurfaceSource, Eligibility)>,
}

/// Explicit per-phase accounting for one approximate query (`PH-03F` sec 25).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ApproximateAccounting {
    pub work_limit: u64,
    pub result_limit: usize,
    pub fst_matches_returned: usize,
    pub keys_with_refs: usize,
    pub candidates_emitted: usize,
    /// Inherited FST mutation-buffer enumeration and pre-cap materialization are always disclosed.
    pub dirty_buffer_unbounded_disclosure: bool,
}

/// Approximate recognition evidence for one query, with tied candidates preserved.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ApproximateEvidence {
    pub query_text: String,
    pub query_source_span: Option<(usize, usize)>,
    pub policy: Policy,
    pub radius: Radius,
    pub profile_digest: [u8; 32],
    pub generation_digest: [u8; 32],
    pub publication: u64,
    pub dictionary_generation: SnapshotId,
    pub population: ApproximatePopulation,
    pub candidates: Vec<ApproximateCandidate>,
    pub status: ApproxStatus,
    pub accounting: ApproximateAccounting,
    pub currentness: Currentness,
}

/// Queries Eye III over the lazy `ApproximateIndex` of `generation`. Preserves equal-distance ties.
pub fn run_approximate(
    generation: &LexicalGeneration,
    spec: &ApproximateQuerySpec,
    population: ApproximatePopulation,
    access: &dyn AccessPolicy,
) -> Result<(ApproximateEvidence, ApproximateBuildMetrics, bool), String> {
    let was_cached = generation.approximate_initialized();
    let idx = generation.get_or_init_approximate(population)?;
    let normalized = crate::unicode::normalize_raw_for_policy(
        &spec.query_text,
        generation.normalization_policy(),
    );
    let answer = idx
        .dict
        .search(
            ApproxDictQuery {
                text: &normalized,
                policy: spec.policy,
                radius: spec.radius,
            },
            spec.limits,
        )
        .map_err(|e| format!("{e:?}"))?;

    let fst_matches_returned = answer.matches.len();
    let mut keys_with_refs = 0usize;
    let mut candidates = Vec::new();
    let mut total_id_refs = 0usize;

    for m in answer.matches {
        let mut id_refs = Vec::new();
        match idx.population {
            ApproximatePopulation::AdmittedSurfaces => {
                let srefs = generation.refs_of(m.value);
                if !srefs.is_empty() {
                    keys_with_refs += 1;
                }
                for sr in srefs {
                    let Ok(id) = IdentityRef::decode(&sr.entity_id) else {
                        continue;
                    };
                    if !access.allow_identity(&id, &sr.scope) {
                        continue;
                    }
                    let elig = if dragonfly_alex::scope_matches(&sr.scope, &spec.scope) {
                        Eligibility::Eligible
                    } else {
                        Eligibility::ScopeExcluded
                    };
                    id_refs.push((id, sr.source, elig));
                }
            }
            ApproximatePopulation::Anchors => {
                if let Some(surface_ids) = generation.anchors().get(&m.key) {
                    for &sid in surface_ids {
                        let srefs = generation.refs_of(sid);
                        for sr in srefs {
                            let Ok(id) = IdentityRef::decode(&sr.entity_id) else {
                                continue;
                            };
                            if !access.allow_identity(&id, &sr.scope) {
                                continue;
                            }
                            let elig = if dragonfly_alex::scope_matches(&sr.scope, &spec.scope) {
                                Eligibility::Eligible
                            } else {
                                Eligibility::ScopeExcluded
                            };
                            id_refs.push((id, sr.source, elig));
                        }
                    }
                    if !id_refs.is_empty() {
                        keys_with_refs += 1;
                    }
                }
            }
        }
        if !id_refs.is_empty() {
            total_id_refs += id_refs.len();
            candidates.push(ApproximateCandidate {
                key: m.key,
                surface_id: m.value,
                distance: m.distance,
                identities: id_refs,
            });
        }
    }

    // Sort deterministically by `(distance, key)` preserving every competing candidate tie.
    candidates.sort_by(|a, b| a.distance.cmp(&b.distance).then_with(|| a.key.cmp(&b.key)));

    let evidence = ApproximateEvidence {
        query_text: spec.query_text.clone(),
        query_source_span: spec.source_span,
        policy: spec.policy,
        radius: spec.radius,
        profile_digest: generation.profile_digest(),
        generation_digest: generation.digest(),
        publication: generation.publication(),
        dictionary_generation: idx.snapshot_id,
        population: idx.population,
        candidates,
        status: answer.status,
        accounting: ApproximateAccounting {
            work_limit: spec.limits.work,
            result_limit: spec.limits.results,
            fst_matches_returned,
            keys_with_refs,
            candidates_emitted: total_id_refs,
            dirty_buffer_unbounded_disclosure: true,
        },
        currentness: Currentness::Current,
    };

    Ok((evidence, idx.metrics, !was_cached))
}

// ============================================================================
// Cooperation, Access Boundary, Currentness & Receipts (PH-03G, PH-03H)
// ============================================================================

/// Currentness state of evidence relative to Pharos's live mirror and external authorities.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Currentness {
    Current,
    Historical,
    ExternallySuperseded {
        authority: String,
        pinned_revision: u64,
        actual_revision: u64,
    },
    Unverified,
}

/// Access boundary policy evaluated before exposing sources, evidence, or counts (`PH-03H`).
pub trait AccessPolicy {
    fn allow_source(&self, binding: &SourceBinding) -> bool;
    fn allow_identity(&self, identity: &IdentityRef, scope: &ScopeKey) -> bool;
}

/// Default permissive policy (no filtering).
#[derive(Clone, Copy, Debug, Default)]
pub struct PermissiveAccess;

impl AccessPolicy for PermissiveAccess {
    fn allow_source(&self, _binding: &SourceBinding) -> bool {
        true
    }

    fn allow_identity(&self, _identity: &IdentityRef, _scope: &ScopeKey) -> bool {
        true
    }
}

/// Access-control status of a returned evidence envelope.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AccessState {
    Authorized,
    Filtered,
    SourceDenied,
}

/// How Eye I (`Exact`) recruits Eye II (`Structural`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum ExactToStructuralPolicy {
    Disabled,
    /// Only skips structural scanning when every rule proves a mandatory literal anchor and zero
    /// matching anchor tokens occur; otherwise runs the general structural scan (complete).
    MandatoryAnchorProofOrFallback,
    /// Selective heuristic: restricts Thompson strictly to regions overlapping Exact hits
    /// (explicitly marked as `HeuristicPartial` in the recruitment receipt, never complete!).
    HeuristicExactRegionsOnly,
}

/// How Eye II (`Structural`) recruits Eye III (`Approximate`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum StructuralToApproxPolicy {
    Disabled,
    /// Queries Eye III on structural capture spans (`approx_capture_slots`) not already covered by
    /// an exact match.
    UnmatchedCaptures {
        policy: Policy,
        radius: Radius,
        limits: ApproxLimits,
    },
}

/// Policy configuring selective cooperation across all three eyes.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CooperationPolicy {
    pub enable_exact: bool,
    pub enable_structural: bool,
    pub enable_approximate: bool,
    pub exact_to_structural: ExactToStructuralPolicy,
    pub structural_to_approx: StructuralToApproxPolicy,
    pub approx_population: ApproximatePopulation,
    pub exact_budget: AcquisitionBudget,
    pub structural_limits: ScanLimits,
    pub record_receipt: bool,
}

impl Default for CooperationPolicy {
    fn default() -> Self {
        Self {
            enable_exact: true,
            enable_structural: false,
            enable_approximate: false,
            exact_to_structural: ExactToStructuralPolicy::Disabled,
            structural_to_approx: StructuralToApproxPolicy::Disabled,
            approx_population: ApproximatePopulation::AdmittedSurfaces,
            exact_budget: AcquisitionBudget::FROZEN,
            structural_limits: ScanLimits::default(),
            record_receipt: false,
        }
    }
}

/// Independently recruitable operation modes (`PH-03G` sec 27).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AcquisitionMode {
    Exact,
    Structural,
    Approximate(Vec<ApproximateQuerySpec>),
    Composed(CooperationPolicy),
    /// Diagnostic mode: runs every enabled eye independently without skipping, alongside a
    /// full recruitment receipt for equivalence auditing.
    Diagnostic(CooperationPolicy),
}

/// Distinct, non-inflating mechanism provenance attached to compound witnesses.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum WitnessProvenance {
    Exact {
        surface_id: u64,
        identity: IdentityRef,
        role: SurfaceSource,
        source_span: (usize, usize),
    },
    Structural {
        rule_id: u32,
        rule_version: u32,
        rule_name: String,
        token_span: (u32, u32),
        source_span: (usize, usize),
        captures: Vec<Option<StructuralCapture>>,
    },
    Approximate {
        query_span: (usize, usize),
        candidate_key: String,
        distance: u8,
        policy: Policy,
        radius: Radius,
        identities: Vec<(IdentityRef, SurfaceSource, Eligibility)>,
    },
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum CompoundWitnessKind {
    ExactStructuralJoin,
    StructureGuidedApproximate,
}

/// Compound witness preserving exact provenance of each contributing eye without score collapse.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct CompoundWitness {
    pub kind: CompoundWitnessKind,
    pub primary_span: (usize, usize),
    pub provenance: Vec<WitnessProvenance>,
    pub completion_complete: bool,
}

/// Explicit per-mechanism activation/skip status (`PH-03G` sec 31 & `PH-03H` sec 35).
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum MechanismDecision {
    Activated {
        reason: String,
    },
    SkippedByPolicy {
        reason: String,
    },
    HeuristicNarrowed {
        reason: String,
        regions_visited: usize,
        regions_total: usize,
    },
    NotRequested,
}

/// Optional diagnostic receipt explaining recruitment decisions, populations, budgets, and reuse.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct RecruitmentReceipt {
    pub exact: MechanismDecision,
    pub structural: MechanismDecision,
    pub approximate: MechanismDecision,
    pub structural_regions_considered: usize,
    pub approximate_queries_issued: usize,
    pub approximate_first_use_build: Option<ApproximateBuildMetrics>,
    pub tokenized_freshly: bool,
    pub generation_digest: [u8; 32],
    pub complete_semantics: bool,
}

/// Unified Three Eyes output envelope (distinguishing completion, currentness, access, and
/// separate mechanism payloads without lossy coercion).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ThreeEyesResult {
    pub generation_digest: [u8; 32],
    pub profile_digest: [u8; 32],
    pub access_state: AccessState,
    pub currentness: Currentness,
    pub exact: Option<Evidence>,
    pub exact_selection: Option<Selection>,
    pub structural: Option<StructuralEvidence>,
    pub approximate: Vec<ApproximateEvidence>,
    pub compound: Vec<CompoundWitness>,
    pub receipt: Option<RecruitmentReceipt>,
}

/// Filters `evidence` at the return boundary so denied identities leak neither candidates nor counts.
pub(crate) fn redact_exact_evidence(
    mut evidence: Evidence,
    access: &dyn AccessPolicy,
    request: &ScopeKey,
) -> (Evidence, bool) {
    let before = evidence.candidates.len();
    let mut kept_spans = BTreeSet::new();
    let mut filtered = Vec::with_capacity(before);
    for c in evidence.candidates {
        if access.allow_identity(&c.identity, request) {
            kept_spans.insert((c.canonical_span, c.surface_id));
            filtered.push(c);
        }
    }
    let redacted = filtered.len() != before;
    evidence.candidates = filtered;
    if redacted {
        evidence.occurrences = kept_spans.len();
    }
    (evidence, redacted)
}

/// Composes Eye I exact spans and Eye II structural witnesses externally (`PH-03E` sec 20)
/// whenever a witness overlaps or neighbors an exact eligible candidate within the same region.
pub(crate) fn compose_exact_structural(
    exact: &Evidence,
    structural: &StructuralEvidence,
) -> Vec<CompoundWitness> {
    let mut out = Vec::new();
    for w in &structural.witnesses {
        let mut joined: Vec<&Candidate> = exact
            .candidates
            .iter()
            .filter(|c| {
                c.eligibility == Eligibility::Eligible
                    && c.source_span.0 < w.source_span.1
                    && w.source_span.0 < c.source_span.1
            })
            .collect();
        if joined.is_empty() {
            continue;
        }
        joined.sort_by_key(|c| (c.source_span, c.surface_id));
        let mut provenance = Vec::with_capacity(1 + joined.len());
        provenance.push(WitnessProvenance::Structural {
            rule_id: w.rule_id,
            rule_version: w.rule_version,
            rule_name: w.rule_name.clone(),
            token_span: w.token_span,
            source_span: w.source_span,
            captures: w.captures.clone(),
        });
        for c in joined {
            provenance.push(WitnessProvenance::Exact {
                surface_id: c.surface_id,
                identity: c.identity.clone(),
                role: c.role,
                source_span: c.source_span,
            });
        }
        out.push(CompoundWitness {
            kind: CompoundWitnessKind::ExactStructuralJoin,
            primary_span: w.source_span,
            provenance,
            completion_complete: exact.is_complete() && w.completion == NfaStatus::Complete,
        });
    }
    out
}
