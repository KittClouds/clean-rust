//! Native exact recognition and shared source preparation (PH-02, PH-03D).
//!
//! Uses [`crate::unicode`] for both historical `AlexV1` and PH-03 `UnicodeV3` normalization,
//! keeps a stack-buffered pure-ASCII zero-heap fast path (`<= 4 KiB`), and lazily builds shared
//! [`PreparedTokens`] only when structural or composed recognition requests tokenization.

use crate::eyes::{PreparedTokens, StructuralVocabulary};
use crate::generation::{
    finalize_refs_digest, hash_surface_refs_slot, xor_u64x4, FnvMap, LexicalGeneration,
    SurfaceIdLookup, SurfaceRef, SurfaceRefIndex,
};
use crate::identity::IdentityRef;
use crate::lexicon::ResolutionStatus;
use crate::profile::{AdmissionPolicy, BoundaryPolicy, LexicalProfile, NormalizationPolicy};
use crate::unicode::{
    admit_generalized_surface, boundary_ok, canonicalize_ascii_stack,
    canonicalize_with_offsets_for_policy, generate_auto_aliases_for_policy,
    normalize_raw_for_policy, STACK_CANON_CAP,
};
use dragonfly_aho::{Budget, Control, Match};
use dragonfly_alex::{scope_matches, LexiconInput, ScopeKey, SurfaceSource};
use std::collections::{BTreeMap, HashMap};
use std::fmt;
use std::sync::OnceLock;

/// Frozen resource bounds (amendment section 7). A bound reached is reported, never silently
/// truncated.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct AcquisitionBudget {
    pub max_source_bytes: usize,
    pub max_literal_occurrences: usize,
    pub max_candidates: usize,
}

impl AcquisitionBudget {
    pub const FROZEN: AcquisitionBudget = AcquisitionBudget {
        max_source_bytes: 65_536,
        max_literal_occurrences: 4_096,
        max_candidates: 16_384,
    };
}

/// Digest algorithm declared on bound sources (`PH-03D` sec 17, `PH-04C` sec 13).
/// BLAKE3 recognition bindings and SHA-256 Memory Ascent persistence payload digests stay distinct.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum DigestAlgorithm {
    Blake3,
    Sha256,
}

/// How the caller relates the text to a Memory Ascent source.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SourceBinding {
    /// Arbitrary text. Results are an unbound lexical query.
    Unbound,
    /// A bound source. The BLAKE3 digest is verified before acquisition.
    Bound {
        resource: String,
        revision: String,
        content_digest: [u8; 32],
    },
}

impl SourceBinding {
    pub fn digest_algorithm(&self) -> Option<DigestAlgorithm> {
        match self {
            SourceBinding::Unbound => None,
            SourceBinding::Bound { .. } => Some(DigestAlgorithm::Blake3),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum RecognitionError {
    SourceTooLarge { bytes: usize, max: usize },
    SourceDigestMismatch { resource: String },
    MalformedReference(String),
    Scan(String),
    Coordinates { canonical: (usize, usize) },
}

impl fmt::Display for RecognitionError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            RecognitionError::SourceTooLarge { bytes, max } => {
                write!(f, "source of {bytes} bytes exceeds the {max}-byte bound")
            }
            RecognitionError::SourceDigestMismatch { resource } => {
                write!(f, "bound source {resource:?} does not match its digest")
            }
            RecognitionError::MalformedReference(r) => write!(f, "malformed reference {r:?}"),
            RecognitionError::Scan(e) => write!(f, "scan: {e}"),
            RecognitionError::Coordinates { canonical } => {
                write!(
                    f,
                    "canonical span {canonical:?} does not map to a source interval"
                )
            }
        }
    }
}

impl std::error::Error for RecognitionError {}

const STACK_HITS_CAP: usize = 64;
const STACK_SELECT_CAP: usize = 64;

/// Shared prepared source: original text, normalized form, original-byte coordinate offsets,
/// verified binding, and lazy structural tokens (computed only if requested and reused thereafter).
#[derive(Clone, Debug)]
pub struct PreparedSource {
    original: String,
    canonical: String,
    offsets: Vec<usize>,
    normalization: NormalizationPolicy,
    binding: SourceBinding,
    tokens: OnceLock<([u8; 32], PreparedTokens)>,
}

impl PartialEq for PreparedSource {
    fn eq(&self, other: &Self) -> bool {
        self.original == other.original
            && self.canonical == other.canonical
            && self.offsets == other.offsets
            && self.normalization == other.normalization
            && self.binding == other.binding
    }
}

impl Eq for PreparedSource {}

impl PreparedSource {
    /// Legacy PH-02 constructor (`AlexV1`).
    pub fn prepare(text: &str) -> Self {
        Self::prepare_with(text, NormalizationPolicy::AlexV1)
    }

    /// Prepares `text` once under `normalization` for reuse across any recognition mechanism.
    pub fn prepare_with(text: &str, normalization: NormalizationPolicy) -> Self {
        let (canonical, offsets) = canonicalize_with_offsets_for_policy(text, normalization);
        Self {
            original: text.to_owned(),
            canonical,
            offsets,
            normalization,
            binding: SourceBinding::Unbound,
            tokens: OnceLock::new(),
        }
    }

    /// Prepares and verifies a bound/unbound source under `profile` and `budget`.
    pub fn prepare_checked(
        text: &str,
        profile: &LexicalProfile,
        binding: SourceBinding,
        budget: AcquisitionBudget,
    ) -> Result<Self, RecognitionError> {
        check_source_envelope_and_digest(text, &binding, budget)?;
        let (canonical, offsets) =
            canonicalize_with_offsets_for_policy(text, profile.normalization_policy);
        Ok(Self {
            original: text.to_owned(),
            canonical,
            offsets,
            normalization: profile.normalization_policy,
            binding,
            tokens: OnceLock::new(),
        })
    }

    pub fn original(&self) -> &str {
        &self.original
    }

    pub fn canonical(&self) -> &str {
        &self.canonical
    }

    pub fn normalization(&self) -> NormalizationPolicy {
        self.normalization
    }

    pub fn binding(&self) -> &SourceBinding {
        &self.binding
    }

    pub fn tokens_initialized(&self) -> bool {
        self.tokens.get().is_some()
    }

    /// Returns cached shared tokens or builds them once on demand.
    pub fn get_or_init_tokens(
        &self,
        vocab: &StructuralVocabulary,
        exact_evidence: Option<&Evidence>,
    ) -> &PreparedTokens {
        let vd = vocab.digest();
        let (_, pt) = self
            .tokens
            .get_or_init(|| (vd, PreparedTokens::build(self, vocab, exact_evidence)));
        pt
    }

    /// Returns `(tokens, freshly_built)` under `vocab`.
    pub(crate) fn get_or_init_tokens_tracked(
        &self,
        vocab: &StructuralVocabulary,
        exact_evidence: Option<&Evidence>,
    ) -> (&PreparedTokens, bool) {
        let had = self.tokens.get().is_some();
        let pt = self.get_or_init_tokens(vocab, exact_evidence);
        (pt, !had)
    }

    /// The original interval `[start, end)` of a canonical interval, if valid UTF-8 boundaries.
    pub fn source_interval(&self, start: usize, end: usize) -> Option<(usize, usize)> {
        source_interval_usize(&self.original, &self.offsets, start, end)
    }
}

#[inline]
pub(crate) fn check_source_envelope_and_digest(
    text: &str,
    binding: &SourceBinding,
    budget: AcquisitionBudget,
) -> Result<(), RecognitionError> {
    if text.len() > budget.max_source_bytes {
        return Err(RecognitionError::SourceTooLarge {
            bytes: text.len(),
            max: budget.max_source_bytes,
        });
    }
    if let SourceBinding::Bound {
        resource,
        content_digest,
        ..
    } = binding
    {
        if blake3::hash(text.as_bytes()).as_bytes() != content_digest {
            return Err(RecognitionError::SourceDigestMismatch {
                resource: resource.clone(),
            });
        }
    }
    Ok(())
}

#[inline]
fn source_interval_usize(
    original: &str,
    offsets: &[usize],
    start: usize,
    end: usize,
) -> Option<(usize, usize)> {
    let a = *offsets.get(start)?;
    let b = *offsets.get(end)?;
    if a <= b && original.is_char_boundary(a) && original.is_char_boundary(b) {
        Some((a, b))
    } else {
        None
    }
}

#[inline]
fn source_interval_u32_ascii(offsets: &[u32], start: usize, end: usize) -> Option<(usize, usize)> {
    let a = *offsets.get(start)? as usize;
    let b = *offsets.get(end)? as usize;
    if a <= b {
        Some((a, b))
    } else {
        None
    }
}

/// Whether a candidate may be selected, and if not, why.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum Eligibility {
    Eligible,
    ScopeExcluded,
    BoundaryExcluded,
}

/// One identity associated with one literal occurrence.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Candidate {
    pub identity: IdentityRef,
    pub surface_id: u64,
    pub role: SurfaceSource,
    pub canonical_span: (usize, usize),
    pub source_span: (usize, usize),
    pub eligibility: Eligibility,
}

/// Why acquisition is incomplete. An incomplete result is never evidence of absence.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IncompleteReason {
    LiteralOccurrences,
    Candidates,
}

/// Recognition evidence. Immutable and bound to the generation that produced it.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Evidence {
    pub generation_digest: [u8; 32],
    pub publication: u64,
    pub profile_digest: [u8; 32],
    pub binding: SourceBinding,
    pub source_bytes: usize,
    pub occurrences: usize,
    pub completion: Option<IncompleteReason>,
    pub candidates: Vec<Candidate>,
}

impl Evidence {
    pub fn is_complete(&self) -> bool {
        self.completion.is_none()
    }
}

#[inline]
pub(crate) fn is_default_scope(scope: &ScopeKey) -> bool {
    scope.world_id.is_none()
        && scope.narrative_id.is_none()
        && scope.folder_id.is_none()
        && scope.folder_path.is_none()
}

#[inline]
fn scan_hits(
    automaton: &dragonfly_aho::Automaton,
    canonical: &[u8],
    limit: usize,
    stack_hits: &mut [(u32, u32, u32); STACK_HITS_CAP],
    heap_hits: &mut Vec<(u32, u32, u32)>,
) -> Result<(usize, bool, bool), RecognitionError> {
    let mut count = 0usize;
    let mut spilled = false;
    let mut literal_exceeded = false;
    automaton
        .overlapping(canonical, Budget::UNLIMITED, |m: Match| {
            if count >= limit {
                literal_exceeded = true;
                return Control::Stop;
            }
            if !spilled {
                if count < STACK_HITS_CAP {
                    stack_hits[count] = (m.start, m.end, m.id);
                    count += 1;
                    return Control::Continue;
                }
                heap_hits.reserve(STACK_HITS_CAP * 2);
                heap_hits.extend_from_slice(&stack_hits[..count]);
                spilled = true;
            }
            heap_hits.push((m.start, m.end, m.id));
            count += 1;
            Control::Continue
        })
        .map_err(|e| RecognitionError::Scan(format!("{e:?}")))?;
    Ok((count, spilled, literal_exceeded))
}

#[allow(clippy::too_many_arguments)]
fn expand_hits<F>(
    generation: &LexicalGeneration,
    canonical: &[u8],
    hits: &[(u32, u32, u32)],
    literal_exceeded: bool,
    request: &ScopeKey,
    binding: &SourceBinding,
    boundary: BoundaryPolicy,
    budget: AcquisitionBudget,
    source_bytes: usize,
    map_span: F,
) -> Result<Evidence, RecognitionError>
where
    F: Fn(usize, usize) -> Option<(usize, usize)>,
{
    let inventory = generation.inventory();
    let ref_index = generation.ref_index();
    let mut visible_occurrences = 0usize;
    let mut completion = literal_exceeded.then_some(IncompleteReason::LiteralOccurrences);
    let mut candidates = Vec::with_capacity(hits.len().min(budget.max_candidates));

    'occurrences: for &(start_u32, end_u32, id) in hits {
        let start = start_u32 as usize;
        let end = end_u32 as usize;
        let slot = (id as usize).wrapping_sub(1);
        let surface = inventory
            .surfaces
            .get(slot)
            .ok_or_else(|| RecognitionError::Scan(format!("kernel id {id} out of range")))?;
        let (r_start, r_end) = ref_index.slot_range(slot);
        if r_start == r_end {
            continue;
        }
        visible_occurrences += 1;
        let occurrence_ok = boundary_ok(canonical, start, end, boundary);
        let source_span = map_span(start, end).ok_or(RecognitionError::Coordinates {
            canonical: (start, end),
        })?;
        for r_idx in r_start..r_end {
            if candidates.len() >= budget.max_candidates {
                completion = Some(IncompleteReason::Candidates);
                break 'occurrences;
            }
            let sr = &ref_index.surface_refs[r_idx];
            let eligibility = if !occurrence_ok {
                Eligibility::BoundaryExcluded
            } else if ref_index.default_scope_flags[r_idx] != 0 || scope_matches(&sr.scope, request)
            {
                Eligibility::Eligible
            } else {
                Eligibility::ScopeExcluded
            };
            candidates.push(Candidate {
                identity: ref_index.decoded_identities[r_idx].clone(),
                surface_id: surface.surface_id,
                role: sr.source,
                canonical_span: (start, end),
                source_span,
                eligibility,
            });
        }
    }

    Ok(Evidence {
        generation_digest: generation.digest(),
        publication: generation.publication(),
        profile_digest: generation.profile_digest(),
        binding: binding.clone(),
        source_bytes,
        occurrences: visible_occurrences,
        completion,
        candidates,
    })
}

/// Stages 1 to 4 over raw text: uses the zero-heap ASCII stack fast path when pure ASCII `<= 4 KiB`
/// (identical under both `AlexV1` and `UnicodeV3`), otherwise uses `generation.normalization_policy()`.
pub fn recognise(
    generation: &LexicalGeneration,
    text: &str,
    request: &ScopeKey,
    binding: &SourceBinding,
    boundary: BoundaryPolicy,
    budget: AcquisitionBudget,
) -> Result<Evidence, RecognitionError> {
    check_source_envelope_and_digest(text, binding, budget)?;

    let automaton = generation.automaton();
    let mut stack_hits = [(0u32, 0u32, 0u32); STACK_HITS_CAP];
    let mut heap_hits: Vec<(u32, u32, u32)> = Vec::new();

    if text.len() <= STACK_CANON_CAP {
        let mut stack_canon = [0u8; STACK_CANON_CAP];
        let mut stack_offsets = [0u32; STACK_CANON_CAP + 1];
        if let Some(canon_len) =
            canonicalize_ascii_stack(text.as_bytes(), &mut stack_canon, &mut stack_offsets)
        {
            let canonical = &stack_canon[..canon_len];
            let offsets = &stack_offsets[..=canon_len];
            let (count, spilled, literal_exceeded) = scan_hits(
                automaton,
                canonical,
                budget.max_literal_occurrences,
                &mut stack_hits,
                &mut heap_hits,
            )?;
            let hits = if spilled {
                heap_hits.as_slice()
            } else {
                &stack_hits[..count]
            };
            return expand_hits(
                generation,
                canonical,
                hits,
                literal_exceeded,
                request,
                binding,
                boundary,
                budget,
                text.len(),
                |s, e| source_interval_u32_ascii(offsets, s, e),
            );
        }
    }

    let (canonical_str, offsets) =
        canonicalize_with_offsets_for_policy(text, generation.normalization_policy());
    let canonical = canonical_str.as_bytes();
    let (count, spilled, literal_exceeded) = scan_hits(
        automaton,
        canonical,
        budget.max_literal_occurrences,
        &mut stack_hits,
        &mut heap_hits,
    )?;
    let hits = if spilled {
        heap_hits.as_slice()
    } else {
        &stack_hits[..count]
    };
    expand_hits(
        generation,
        canonical,
        hits,
        literal_exceeded,
        request,
        binding,
        boundary,
        budget,
        text.len(),
        |s, e| source_interval_usize(text, &offsets, s, e),
    )
}

/// Runs exact acquisition directly over an already-normalized [`PreparedSource`] (zero redundant
/// normalization in composed/shared-preparation paths).
pub fn recognise_prepared(
    generation: &LexicalGeneration,
    prepared: &PreparedSource,
    request: &ScopeKey,
    binding: &SourceBinding,
    boundary: BoundaryPolicy,
    budget: AcquisitionBudget,
) -> Result<Evidence, RecognitionError> {
    check_source_envelope_and_digest(prepared.original(), binding, budget)?;
    let automaton = generation.automaton();
    let mut stack_hits = [(0u32, 0u32, 0u32); STACK_HITS_CAP];
    let mut heap_hits: Vec<(u32, u32, u32)> = Vec::new();
    let canonical = prepared.canonical().as_bytes();
    let (count, spilled, literal_exceeded) = scan_hits(
        automaton,
        canonical,
        budget.max_literal_occurrences,
        &mut stack_hits,
        &mut heap_hits,
    )?;
    let hits = if spilled {
        heap_hits.as_slice()
    } else {
        &stack_hits[..count]
    };
    expand_hits(
        generation,
        canonical,
        hits,
        literal_exceeded,
        request,
        binding,
        boundary,
        budget,
        prepared.original().len(),
        |s, e| prepared.source_interval(s, e),
    )
}

/// Runs exact acquisition over `prepared` under an identity-visibility filter applied BEFORE
/// occurrence/candidate budget accounting, candidate ranking, and span selection (`PH-04E` sec 21).
pub fn recognise_prepared_filtered<F>(
    generation: &LexicalGeneration,
    prepared: &PreparedSource,
    request: &ScopeKey,
    binding: &SourceBinding,
    boundary: BoundaryPolicy,
    budget: AcquisitionBudget,
    allow_identity: F,
) -> Result<Evidence, RecognitionError>
where
    F: Fn(&IdentityRef) -> bool,
{
    check_source_envelope_and_digest(prepared.original(), binding, budget)?;
    let automaton = generation.automaton();
    let inventory = generation.inventory();
    let ref_index = generation.ref_index();
    let canonical = prepared.canonical().as_bytes();

    let mut visible_hits: Vec<(u32, u32, u32)> = Vec::new();
    let mut visible_occurrences = 0usize;
    let mut literal_exceeded = false;

    automaton
        .overlapping(canonical, Budget::UNLIMITED, |m: Match| {
            let slot = (m.id as usize).wrapping_sub(1);
            let (r_start, r_end) = ref_index.slot_range(slot);
            if r_start == r_end {
                return Control::Continue;
            }
            let has_visible =
                (r_start..r_end).any(|i| allow_identity(&ref_index.decoded_identities[i]));
            if !has_visible {
                return Control::Continue;
            }
            if visible_occurrences >= budget.max_literal_occurrences {
                literal_exceeded = true;
                return Control::Stop;
            }
            visible_occurrences += 1;
            visible_hits.push((m.start, m.end, m.id));
            Control::Continue
        })
        .map_err(|e| RecognitionError::Scan(format!("{e:?}")))?;

    let mut completion = literal_exceeded.then_some(IncompleteReason::LiteralOccurrences);
    let mut candidates = Vec::with_capacity(visible_hits.len().min(budget.max_candidates));

    'occurrences: for (start_u32, end_u32, id) in visible_hits {
        let start = start_u32 as usize;
        let end = end_u32 as usize;
        let slot = (id as usize).wrapping_sub(1);
        let surface = inventory
            .surfaces
            .get(slot)
            .ok_or_else(|| RecognitionError::Scan(format!("kernel id {id} out of range")))?;
        let (r_start, r_end) = ref_index.slot_range(slot);
        let occurrence_ok = boundary_ok(canonical, start, end, boundary);
        let source_span =
            prepared
                .source_interval(start, end)
                .ok_or(RecognitionError::Coordinates {
                    canonical: (start, end),
                })?;
        for r_idx in r_start..r_end {
            let identity = &ref_index.decoded_identities[r_idx];
            if !allow_identity(identity) {
                continue;
            }
            if candidates.len() >= budget.max_candidates {
                completion = Some(IncompleteReason::Candidates);
                break 'occurrences;
            }
            let sr = &ref_index.surface_refs[r_idx];
            let eligibility = if !occurrence_ok {
                Eligibility::BoundaryExcluded
            } else if ref_index.default_scope_flags[r_idx] != 0 || scope_matches(&sr.scope, request)
            {
                Eligibility::Eligible
            } else {
                Eligibility::ScopeExcluded
            };
            candidates.push(Candidate {
                identity: identity.clone(),
                surface_id: surface.surface_id,
                role: sr.source,
                canonical_span: (start, end),
                source_span,
                eligibility,
            });
        }
    }

    Ok(Evidence {
        generation_digest: generation.digest(),
        publication: generation.publication(),
        profile_digest: generation.profile_digest(),
        binding: binding.clone(),
        source_bytes: prepared.original().len(),
        occurrences: visible_occurrences,
        completion,
        candidates,
    })
}

/// Why a candidate was not selected.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Suppression {
    LexicalAuthority { stronger: SurfaceSource },
    Overlapped { by_span: (usize, usize) },
}

/// The outcome of one selected span.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SelectionOutcome {
    Unique {
        identity: IdentityRef,
        role: SurfaceSource,
        status: ResolutionStatus,
    },
    Ambiguous {
        identities: Vec<IdentityRef>,
        role: SurfaceSource,
    },
    Blocked {
        identity: IdentityRef,
        status: ResolutionStatus,
    },
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SelectedSpan {
    pub canonical_span: (usize, usize),
    pub source_span: (usize, usize),
    pub outcome: SelectionOutcome,
}

/// Selection over one evidence record.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Selection {
    pub complete: bool,
    pub spans: Vec<SelectedSpan>,
    pub suppressed: Vec<(Candidate, Suppression)>,
    pub excluded: Vec<Candidate>,
}

fn select_sorted<F>(
    evidence: &Evidence,
    eligible_idx: &mut [usize],
    excluded: Vec<Candidate>,
    resolve: F,
) -> Selection
where
    F: Fn(&IdentityRef) -> ResolutionStatus,
{
    eligible_idx.sort_unstable_by(|&ia, &ib| {
        let a = evidence.candidates[ia].canonical_span;
        let b = evidence.candidates[ib].canonical_span;
        a.0.cmp(&b.0).then(b.1.cmp(&a.1)).then(ia.cmp(&ib))
    });

    let mut spans = Vec::with_capacity(eligible_idx.len());
    let mut suppressed = Vec::new();
    let mut chosen: Option<(usize, usize)> = None;
    let mut i = 0usize;
    let n = eligible_idx.len();

    while i < n {
        let first = &evidence.candidates[eligible_idx[i]];
        let key = first.canonical_span;
        let mut j = i + 1;
        while j < n && evidence.candidates[eligible_idx[j]].canonical_span == key {
            j += 1;
        }
        let group = &eligible_idx[i..j];
        i = j;

        if let Some(cover) = chosen {
            if key.0 < cover.1 {
                for &idx in group {
                    suppressed.push((
                        evidence.candidates[idx].clone(),
                        Suppression::Overlapped { by_span: cover },
                    ));
                }
                continue;
            }
        }
        chosen = Some(key);

        if group.len() == 1 {
            let status = resolve(&first.identity);
            let identity = first.identity.clone();
            let outcome = match status {
                ResolutionStatus::Conflicted { .. }
                | ResolutionStatus::DanglingTarget { .. }
                | ResolutionStatus::Absent => SelectionOutcome::Blocked { identity, status },
                _ => SelectionOutcome::Unique {
                    identity,
                    role: first.role,
                    status,
                },
            };
            spans.push(SelectedSpan {
                canonical_span: key,
                source_span: first.source_span,
                outcome,
            });
            continue;
        }

        let best = group
            .iter()
            .map(|&idx| evidence.candidates[idx].role)
            .min()
            .expect("group is non-empty");
        let mut winners: Vec<IdentityRef> = Vec::with_capacity(group.len());
        for &idx in group {
            let c = &evidence.candidates[idx];
            if c.role == best {
                winners.push(c.identity.clone());
            } else {
                suppressed.push((c.clone(), Suppression::LexicalAuthority { stronger: best }));
            }
        }
        winners.sort();
        winners.dedup();

        let source_span = first.source_span;
        let outcome = if winners.len() == 1 {
            let identity = winners.into_iter().next().expect("one winner");
            let status = resolve(&identity);
            match status {
                ResolutionStatus::Conflicted { .. }
                | ResolutionStatus::DanglingTarget { .. }
                | ResolutionStatus::Absent => SelectionOutcome::Blocked { identity, status },
                _ => SelectionOutcome::Unique {
                    identity,
                    role: best,
                    status,
                },
            }
        } else {
            SelectionOutcome::Ambiguous {
                identities: winners,
                role: best,
            }
        };
        spans.push(SelectedSpan {
            canonical_span: key,
            source_span,
            outcome,
        });
    }

    Selection {
        complete: evidence.is_complete(),
        spans,
        suppressed,
        excluded,
    }
}

/// Stage 5 arbitration over eligible candidates (`S-14` conservative blocked span occupation).
pub fn select<F>(evidence: &Evidence, resolve: F) -> Selection
where
    F: Fn(&IdentityRef) -> ResolutionStatus,
{
    let mut excluded = Vec::new();
    if evidence.candidates.len() <= STACK_SELECT_CAP {
        let mut stack_idx = [0usize; STACK_SELECT_CAP];
        let mut count = 0usize;
        for (idx, c) in evidence.candidates.iter().enumerate() {
            match c.eligibility {
                Eligibility::Eligible => {
                    stack_idx[count] = idx;
                    count += 1;
                }
                _ => excluded.push(c.clone()),
            }
        }
        return select_sorted(evidence, &mut stack_idx[..count], excluded, resolve);
    }

    let mut eligible_idx: Vec<usize> = Vec::with_capacity(evidence.candidates.len());
    for (idx, c) in evidence.candidates.iter().enumerate() {
        match c.eligibility {
            Eligibility::Eligible => eligible_idx.push(idx),
            _ => excluded.push(c.clone()),
        }
    }
    select_sorted(evidence, &mut eligible_idx, excluded, resolve)
}

#[inline]
pub(crate) fn kind_generates_auto_aliases(kind: Option<dragonfly_alex::EntityKind>) -> bool {
    matches!(
        kind,
        Some(
            dragonfly_alex::EntityKind::Character
                | dragonfly_alex::EntityKind::Npc
                | dragonfly_alex::EntityKind::Faction
                | dragonfly_alex::EntityKind::Organization
                | dragonfly_alex::EntityKind::Location
        )
    )
}

fn admit_pattern_fast(surface: &str, profile: &LexicalProfile) -> Option<Vec<u8>> {
    match profile.admission {
        AdmissionPolicy::LegacyAlex4 => {
            let normalized = normalize_raw_for_policy(surface, profile.normalization_policy);
            if normalized.is_empty() || normalized.len() > profile.key_bytes {
                return None;
            }
            let mut meaningful = 0usize;
            for token in normalized.split_whitespace() {
                if !token.is_empty() && !dragonfly_alex::is_stop_word(token) {
                    meaningful += 1;
                    if meaningful > dragonfly_alex::MAX_PHRASE_TOKENS {
                        return None;
                    }
                }
            }
            if meaningful == 0 {
                return None;
            }
            Some(normalized.into_bytes())
        }
        AdmissionPolicy::Generalized => admit_generalized_surface(
            surface,
            profile.normalization_policy,
            profile.key_bytes,
            profile.phrase_token_limit,
        )
        .ok()
        .map(|adm| adm.pattern),
    }
}

/// Fast profile-aware surface planner returning `(pattern, source)` pairs.
pub(crate) fn plan_surfaces_fast(
    label: &str,
    aliases: &[String],
    profile: &LexicalProfile,
    kind: Option<dragonfly_alex::EntityKind>,
) -> Vec<(Vec<u8>, SurfaceSource)> {
    let mut out = Vec::with_capacity(1 + aliases.len().min(profile.alias_limit));
    if let Some(pat) = admit_pattern_fast(label, profile) {
        out.push((pat, SurfaceSource::Canonical));
    }
    for alias in aliases.iter().take(profile.alias_limit) {
        if let Some(pat) = admit_pattern_fast(alias, profile) {
            out.push((pat, SurfaceSource::Alias));
        }
    }
    if kind_generates_auto_aliases(kind) {
        for auto in generate_auto_aliases_for_policy(label, kind, profile.normalization_policy) {
            if let Some(pat) = admit_pattern_fast(&auto, profile) {
                out.push((pat, SurfaceSource::AutoAlias));
            }
        }
    }
    out
}

/// Exact zero-`plan_entry` `SurfaceRefIndex` builder when all entries are simple and every
/// bucket owns one unique surface.
pub(crate) fn try_build_ref_index_from_buckets(
    inventory: &dragonfly_alex::Inventory,
) -> Option<SurfaceRefIndex> {
    let n_surfaces = inventory.surfaces.len();
    let n_buckets = inventory.buckets.len();
    if n_surfaces != n_buckets {
        return None;
    }
    let mut seen_bucket = vec![0u8; n_buckets];
    for s in &inventory.surfaces {
        let b = s.bucket as usize;
        if seen_bucket[b] != 0 {
            return None;
        }
        seen_bucket[b] = 1;
    }

    let total_refs: usize = inventory.buckets.iter().map(|b| b.entries.len()).sum();
    let mut offsets: Vec<u32> = Vec::with_capacity(n_surfaces + 1);
    let mut surface_refs: Vec<SurfaceRef> = Vec::with_capacity(total_refs);
    let mut decoded_identities: Vec<IdentityRef> = Vec::with_capacity(total_refs);
    let mut default_scope_flags: Vec<u8> = Vec::with_capacity(total_refs);
    let mut xor_acc = [0u64; 4];
    let mut scratch = Vec::with_capacity(128);
    let mut non_empty = 0usize;

    offsets.push(0);
    for s in &inventory.surfaces {
        let start = surface_refs.len();
        let bucket = &inventory.buckets[s.bucket as usize];
        for e in &bucket.entries {
            let identity = IdentityRef::decode(&e.entity_id).ok()?;
            let def_flag = u8::from(is_default_scope(&e.scope));
            surface_refs.push(SurfaceRef {
                entity_id: e.entity_id.clone(),
                scope: e.scope.clone(),
                source: SurfaceSource::Canonical,
            });
            decoded_identities.push(identity);
            default_scope_flags.push(def_flag);
        }
        let end = surface_refs.len();
        if start < end {
            xor_u64x4(
                &mut xor_acc,
                hash_surface_refs_slot(s.surface_id, &surface_refs[start..end], &mut scratch),
            );
            non_empty += 1;
        }
        offsets.push(end as u32);
    }

    let refs_digest = finalize_refs_digest(non_empty, xor_acc);
    let id_lookup = SurfaceIdLookup::from_inventory(inventory);
    Some(SurfaceRefIndex {
        offsets,
        surface_refs,
        decoded_identities,
        default_scope_flags,
        id_lookup,
        refs_digest,
    })
}

/// General `SurfaceRefIndex` builder for arbitrary lexicons.
pub(crate) fn build_ref_index_planned<'a, I>(
    inventory: &dragonfly_alex::Inventory,
    entries: I,
) -> SurfaceRefIndex
where
    I: IntoIterator<
        Item = (
            &'a IdentityRef,
            &'a str,
            &'a ScopeKey,
            &'a [(Vec<u8>, SurfaceSource)],
        ),
    >,
{
    let n_surfaces = inventory.surfaces.len();
    let mut pattern_to_slot: FnvMap<&[u8], u32> =
        HashMap::with_capacity_and_hasher(n_surfaces, Default::default());
    for (slot, s) in inventory.surfaces.iter().enumerate() {
        pattern_to_slot.insert(s.pattern.as_slice(), slot as u32);
    }

    let mut per_slot: Vec<Vec<(SurfaceRef, IdentityRef, u8)>> = vec![Vec::new(); n_surfaces];
    let mut total_refs = 0usize;

    for (identity, encoded_id, scope, planned) in entries {
        let def_flag = u8::from(is_default_scope(scope));
        for (pattern, source) in planned {
            if let Some(&slot) = pattern_to_slot.get(pattern.as_slice()) {
                per_slot[slot as usize].push((
                    SurfaceRef {
                        entity_id: encoded_id.to_owned(),
                        scope: scope.clone(),
                        source: *source,
                    },
                    identity.clone(),
                    def_flag,
                ));
                total_refs += 1;
            }
        }
    }

    let mut offsets: Vec<u32> = Vec::with_capacity(n_surfaces + 1);
    let mut surface_refs: Vec<SurfaceRef> = Vec::with_capacity(total_refs);
    let mut decoded_identities: Vec<IdentityRef> = Vec::with_capacity(total_refs);
    let mut default_scope_flags: Vec<u8> = Vec::with_capacity(total_refs);
    let mut xor_acc = [0u64; 4];
    let mut scratch = Vec::with_capacity(128);
    let mut non_empty = 0usize;

    offsets.push(0);
    for (slot, mut bucket) in per_slot.into_iter().enumerate() {
        if bucket.len() > 1 {
            bucket.sort_by(|a, b| a.0.cmp(&b.0));
            bucket.dedup_by(|a, b| a.0 == b.0);
        }
        let start = surface_refs.len();
        for (sr, identity, def_flag) in bucket {
            surface_refs.push(sr);
            decoded_identities.push(identity);
            default_scope_flags.push(def_flag);
        }
        let end = surface_refs.len();
        if start < end {
            xor_u64x4(
                &mut xor_acc,
                hash_surface_refs_slot(
                    inventory.surfaces[slot].surface_id,
                    &surface_refs[start..end],
                    &mut scratch,
                ),
            );
            non_empty += 1;
        }
        offsets.push(end as u32);
    }

    let refs_digest = finalize_refs_digest(non_empty, xor_acc);
    let id_lookup = SurfaceIdLookup::from_inventory(inventory);
    SurfaceRefIndex {
        offsets,
        surface_refs,
        decoded_identities,
        default_scope_flags,
        id_lookup,
        refs_digest,
    }
}

/// Rederives the surface-reference index for `verify()`.
pub(crate) fn derive_refs(
    inventory: &dragonfly_alex::Inventory,
    inputs: &[LexiconInput],
    profile: &LexicalProfile,
) -> BTreeMap<u64, Vec<SurfaceRef>> {
    let mut out: BTreeMap<u64, Vec<SurfaceRef>> = BTreeMap::new();
    for input in inputs {
        let planned = plan_surfaces_fast(&input.label, &input.aliases, profile, input.kind);
        for (pattern, source) in planned {
            if let Ok(index) = inventory
                .surfaces
                .binary_search_by(|s| s.pattern.as_slice().cmp(pattern.as_slice()))
            {
                out.entry(inventory.surfaces[index].surface_id)
                    .or_default()
                    .push(SurfaceRef {
                        entity_id: input.entity_id.clone(),
                        scope: input.scope.clone(),
                        source,
                    });
            }
        }
    }
    for refs in out.values_mut() {
        refs.sort();
        refs.dedup();
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fast_canonicalize_matches_dragonfly_alex_on_all_ascii_and_unicode() {
        use crate::unicode::canonicalize_alex_v1_with_offsets_fast;
        let all_ascii: String = (0u8..128u8).map(|b| b as char).collect();
        let cases = [
            "",
            "   ",
            "Hello, World!",
            "The Entity 000042 Archive held records.",
            "Harbor's Light -- A-B_C/D#E&F.G",
            "Café \u{2019}s \u{2014} résumé",
            "tab\there\nline\x0Bvtab\x0Cff\rcr",
            &all_ascii,
        ];
        for text in cases {
            assert_eq!(
                canonicalize_alex_v1_with_offsets_fast(text),
                dragonfly_alex::canonicalize_with_offsets(text),
                "mismatch on {text:?}"
            );
            assert_eq!(
                normalize_raw_for_policy(text, NormalizationPolicy::AlexV1),
                dragonfly_alex::normalize_raw(text),
                "normalize mismatch on {text:?}"
            );
            if text.is_ascii() && text.len() <= STACK_CANON_CAP {
                let mut sc = [0u8; STACK_CANON_CAP];
                let mut so = [0u32; STACK_CANON_CAP + 1];
                let len = canonicalize_ascii_stack(text.as_bytes(), &mut sc, &mut so).unwrap();
                let (exp_s, exp_o) = dragonfly_alex::canonicalize_with_offsets(text);
                assert_eq!(&sc[..len], exp_s.as_bytes());
                let got_o: Vec<usize> = so[..=len].iter().map(|&x| x as usize).collect();
                assert_eq!(got_o, exp_o);
                assert_eq!(
                    canonicalize_with_offsets_for_policy(text, NormalizationPolicy::UnicodeV3),
                    (exp_s, exp_o),
                    "ASCII fast path under UnicodeV3 must match AlexV1"
                );
            }
        }
    }

    #[test]
    fn unicode_v3_preserves_accented_letters_and_maps_offsets_back() {
        let text = "Café RÉSUMÉ İstanbul";
        let ps = PreparedSource::prepare_with(text, NormalizationPolicy::UnicodeV3);
        assert!(ps.canonical().starts_with("café résumé i"));
        // "Café" covers original bytes [0..5) ('é' is 2 bytes: 0..3 'Caf' + 3..5 'é')
        assert_eq!(ps.source_interval(0, 5), Some((0, 5)));
        assert_eq!(&ps.original()[0..5], "Café");
    }
}
