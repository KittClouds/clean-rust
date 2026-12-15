//! Native exact recognition (PH-02). Amendment sections 3, 5, 7 and 8.
//!
//! The stages are separate responsibilities:
//!
//! 1. Prepare the source (original bytes, canonical bytes, source coordinates).
//! 2. Acquire literal occurrences with the qualified overlapping scan, within a budget.
//! 3. Recover the identity associations of each occurrence from the generation's reference index.
//! 4. Evaluate the source boundary and the scope eligibility of every candidate. Nothing is
//!    discarded here: excluded candidates stay in the evidence.
//! 5. Select, only when asked, using lexical authority and identity resolution.
//!
//! Acquisition reads only the immutable generation. Resolution reads the authority mirror and is
//! performed by the lexicon, which checks that the mirror is coherent with the generation first.

use crate::generation::{
    finalize_refs_digest, hash_surface_refs_slot, xor_u64x4, FnvMap, LexicalGeneration,
    SurfaceIdLookup, SurfaceRef, SurfaceRefIndex,
};
use crate::identity::IdentityRef;
use crate::lexicon::ResolutionStatus;
use crate::profile::BoundaryPolicy;
use dragonfly_aho::{Budget, Control, Match};
use dragonfly_alex::{canonicalize_with_offsets, scope_matches, ScopeKey, SurfaceSource};
use std::collections::{BTreeMap, HashMap};
use std::fmt;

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

/// How the caller relates the text to a Memory Ascent source.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SourceBinding {
    /// Arbitrary text. Results are an unbound lexical query.
    Unbound,
    /// A bound source. The digest is verified before acquisition.
    Bound {
        resource: String,
        revision: String,
        content_digest: [u8; 32],
    },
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

/// Lookup table for pure-ASCII canonicalization matching `dragonfly_alex::canonicalize_with_offsets`
/// byte-for-byte. Entry value `0` means separator/whitespace; any non-zero value is the exact
/// emitted ASCII byte (lowercase alphanumeric or ASCII joiner).
const ASCII_CANON: [u8; 128] = {
    let mut table = [0u8; 128];
    let mut i = 0usize;
    while i < 128 {
        let b = i as u8;
        let out = if b.is_ascii_uppercase() {
            b + 32
        } else if b.is_ascii_lowercase()
            || b.is_ascii_digit()
            || matches!(b, b'\'' | b'-' | b'.' | b'_' | b'/' | b'#' | b'&')
        {
            b
        } else {
            0
        };
        table[i] = out;
        i += 1;
    }
    table
};

const STACK_CANON_CAP: usize = 4096;
const STACK_HITS_CAP: usize = 64;
const STACK_SELECT_CAP: usize = 64;

/// Fast stack-buffered ASCII canonicalization with `u32` offsets. Returns `Some(len)` on pure
/// ASCII input `<= STACK_CANON_CAP`, leaving `offsets[..=len]` filled; returns `None` if a
/// non-ASCII byte is seen or `text.len() > STACK_CANON_CAP`.
#[inline]
fn canonicalize_ascii_stack(
    bytes: &[u8],
    out: &mut [u8; STACK_CANON_CAP],
    offsets: &mut [u32; STACK_CANON_CAP + 1],
) -> Option<usize> {
    if bytes.len() > STACK_CANON_CAP {
        return None;
    }
    let mut len = 0usize;
    let mut last_was_space = true;
    for (idx, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            return None;
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            out[len] = mapped;
            offsets[len] = idx as u32;
            len += 1;
            last_was_space = false;
        } else if !last_was_space {
            out[len] = b' ';
            offsets[len] = idx as u32;
            len += 1;
            last_was_space = true;
        }
    }
    if last_was_space && len > 0 {
        len -= 1;
    }
    offsets[len] = bytes.len() as u32;
    Some(len)
}

/// Fast path for `dragonfly_alex::canonicalize_with_offsets` on ASCII text, falling back to
/// `dragonfly_alex::canonicalize_with_offsets` if any non-ASCII byte is present.
pub(crate) fn canonicalize_with_offsets_fast(text: &str) -> (String, Vec<usize>) {
    let bytes = text.as_bytes();
    let mut output: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut offsets: Vec<usize> = Vec::with_capacity(bytes.len() + 1);
    let mut last_was_space = true;

    for (idx, &b) in bytes.iter().enumerate() {
        if b >= 0x80 {
            return canonicalize_with_offsets(text);
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            output.push(mapped);
            offsets.push(idx);
            last_was_space = false;
        } else if !last_was_space {
            output.push(b' ');
            offsets.push(idx);
            last_was_space = true;
        }
    }

    if last_was_space && !output.is_empty() {
        output.pop();
        offsets.pop();
    }
    offsets.push(bytes.len());

    let canonical = String::from_utf8(output).expect("ASCII canonical output is valid UTF-8");
    (canonical, offsets)
}

/// Fast path for `dragonfly_alex::normalize_raw` (no offset vector allocated).
pub(crate) fn normalize_raw_fast(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut output: Vec<u8> = Vec::with_capacity(bytes.len());
    let mut last_was_space = true;

    for &b in bytes {
        if b >= 0x80 {
            return dragonfly_alex::normalize_raw(text);
        }
        let mapped = ASCII_CANON[b as usize];
        if mapped != 0 {
            output.push(mapped);
            last_was_space = false;
        } else if !last_was_space {
            output.push(b' ');
            last_was_space = true;
        }
    }

    if last_was_space && !output.is_empty() {
        output.pop();
    }
    String::from_utf8(output).expect("ASCII canonical output is valid UTF-8")
}

/// The source, its canonical form and the coordinate map between them.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PreparedSource {
    original: String,
    canonical: String,
    /// One source byte offset per canonical byte, then a sentinel equal to the source length.
    offsets: Vec<usize>,
}

impl PreparedSource {
    pub fn prepare(text: &str) -> Self {
        let (canonical, offsets) = canonicalize_with_offsets_fast(text);
        Self {
            original: text.to_owned(),
            canonical,
            offsets,
        }
    }

    pub fn original(&self) -> &str {
        &self.original
    }

    pub fn canonical(&self) -> &str {
        &self.canonical
    }

    /// The original interval `[start, end)` of a canonical interval, if the coordinates are
    /// consistent and fall on character boundaries.
    pub fn source_interval(&self, start: usize, end: usize) -> Option<(usize, usize)> {
        source_interval_usize(&self.original, &self.offsets, start, end)
    }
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
        // Pure-ASCII text: every byte offset in `0..=text.len()` is a valid char boundary.
        Some((a, b))
    } else {
        None
    }
}

/// Whether a candidate may be selected, and if not, why. Both exclusions are retained.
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
    /// Lexical source role of this identity for this surface (recovered from the generation).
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

/// Recognition evidence. It is immutable and names the generation that produced it.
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
fn is_alnum(byte: u8) -> bool {
    byte.is_ascii_alphanumeric()
}

#[inline]
fn is_joiner_byte(byte: u8) -> bool {
    matches!(byte, b'\'' | b'-' | b'.' | b'_' | b'/' | b'#' | b'&')
}

/// Boundary check on canonical bytes. Non-ASCII bytes (outside the canonical alphabet) count as
/// boundaries; the amendment records that consequence.
#[inline]
fn boundary_ok(canonical: &[u8], start: usize, end: usize, policy: BoundaryPolicy) -> bool {
    if matches!(policy, BoundaryPolicy::None) {
        return true;
    }
    let before = if start == 0 {
        None
    } else {
        canonical.get(start - 1).copied()
    };
    let after = canonical.get(end).copied();
    let blocks = |b: Option<u8>| match (policy, b) {
        (_, None) | (BoundaryPolicy::None, _) => false,
        (BoundaryPolicy::TokenBoundary, Some(x)) => is_alnum(x),
        (BoundaryPolicy::StrictWord, Some(x)) => is_alnum(x) || is_joiner_byte(x),
    };
    !blocks(before) && !blocks(after)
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
    let inventory = generation.chrysalis().inventory();
    let ref_index = generation.ref_index();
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
        occurrences: hits.len(),
        completion,
        candidates,
    })
}

/// Stages 1 to 4: prepare, acquire, associate, and evaluate eligibility. Reads only `generation`.
pub fn recognise(
    generation: &LexicalGeneration,
    text: &str,
    request: &ScopeKey,
    binding: &SourceBinding,
    boundary: BoundaryPolicy,
    budget: AcquisitionBudget,
) -> Result<Evidence, RecognitionError> {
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

    let automaton = generation.chrysalis().automaton();
    let mut stack_hits = [(0u32, 0u32, 0u32); STACK_HITS_CAP];
    let mut heap_hits: Vec<(u32, u32, u32)> = Vec::new();

    // Zero-heap fast path for pure-ASCII documents <= 4 KiB.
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

    let (canonical_str, offsets) = canonicalize_with_offsets_fast(text);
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

/// Why a candidate was not selected.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Suppression {
    /// A stronger lexical role covers the same span.
    LexicalAuthority { stronger: SurfaceSource },
    /// The span overlaps a span already selected.
    Overlapped { by_span: (usize, usize) },
}

/// The outcome of one selected span.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum SelectionOutcome {
    /// One identity holds the strongest role on the span. `status` is its resolution.
    Unique {
        identity: IdentityRef,
        role: SurfaceSource,
        status: ResolutionStatus,
    },
    /// Several identities share the strongest role on the span. None is chosen.
    Ambiguous {
        identities: Vec<IdentityRef>,
        role: SurfaceSource,
    },
    /// The chosen identity's resolution blocks selection (conflicted, dangling or absent).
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
    /// Whether the evidence it was built from was complete. Selection over incomplete evidence
    /// is itself incomplete.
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

/// Stage 5. Ineligible candidates are removed before overlap arbitration, so a longer excluded
/// occurrence does not erase a shorter eligible one. Overlap is leftmost-longest over the
/// eligible candidates. Within a span, lower role rank wins; equal-rank distinct identities are
/// reported as ambiguous, never ordered by insertion.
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

/// Returns whether an `EntityKind` can generate auto-aliases in `dragonfly_alex`.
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

/// Fast admission of one surface matching `dragonfly_alex::admit` (pattern + validity check only;
/// avoids double-normalizing and avoids allocating the `phrase_key` string).
fn admit_pattern_fast(surface: &str) -> Option<Vec<u8>> {
    let normalized = normalize_raw_fast(surface);
    if normalized.is_empty() || normalized.len() > dragonfly_alex::MAX_SURFACE_BYTES {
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

/// Fast equivalent of `dragonfly_alex::plan_entry` returning `(pattern, source)` pairs without
/// redundant `normalize_raw` passes or `phrase_key` allocations.
pub(crate) fn plan_surfaces_fast(
    label: &str,
    aliases: &[String],
    alias_limit: usize,
    kind: Option<dragonfly_alex::EntityKind>,
) -> Vec<(Vec<u8>, SurfaceSource)> {
    let mut out = Vec::with_capacity(1 + aliases.len().min(alias_limit));
    if let Some(pat) = admit_pattern_fast(label) {
        out.push((pat, SurfaceSource::Canonical));
    }
    for alias in aliases.iter().take(alias_limit) {
        if let Some(pat) = admit_pattern_fast(alias) {
            out.push((pat, SurfaceSource::Alias));
        }
    }
    if kind_generates_auto_aliases(kind) {
        for auto in dragonfly_alex::generate_auto_aliases(label, kind) {
            if let Some(pat) = admit_pattern_fast(&auto) {
                out.push((pat, SurfaceSource::AutoAlias));
            }
        }
    }
    out
}

/// Exact zero-`plan_entry` `SurfaceRefIndex` builder for inventories where:
/// 1. Every authority entry has no aliases and no auto-alias-generating `kind`, AND
/// 2. Every phrase-key bucket is owned by exactly one surface.
///
/// Under those conditions, every `(entity_id, scope)` entry in a bucket belongs to that bucket's
/// sole surface with `SurfaceSource::Canonical`, already sorted and deduplicated by
/// `dragonfly_alex::Inventory::build`. Returns `None` if any bucket has multiple surfaces or an
/// entry fails identity decoding, signaling fallback to `build_ref_index_planned`.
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

/// General `SurfaceRefIndex` builder for arbitrary lexicons (aliases, auto-aliases, shared phrase
/// keys) using an FNV-1a pattern lookup table and zero `BTreeMap` allocations.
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

/// Derives the surface-reference index of a generation from the mirror's admitted inputs. Each
/// input is admitted with the same `plan_entry` the store applies, so the index agrees with the
/// store by construction, and `verify` rederives it to prove that.
pub(crate) fn derive_refs(
    inventory: &dragonfly_alex::Inventory,
    inputs: &[dragonfly_alex::LexiconInput],
) -> BTreeMap<u64, Vec<SurfaceRef>> {
    let mut out: BTreeMap<u64, Vec<SurfaceRef>> = BTreeMap::new();
    for input in inputs {
        let (planned, _refused) = dragonfly_alex::plan_entry(input);
        for p in planned {
            if let Ok(index) = inventory
                .surfaces
                .binary_search_by(|s| s.pattern.as_slice().cmp(p.pattern.as_slice()))
            {
                out.entry(inventory.surfaces[index].surface_id)
                    .or_default()
                    .push(SurfaceRef {
                        entity_id: input.entity_id.clone(),
                        scope: input.scope.clone(),
                        source: p.source,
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
                canonicalize_with_offsets_fast(text),
                canonicalize_with_offsets(text),
                "mismatch on {text:?}"
            );
            assert_eq!(
                normalize_raw_fast(text),
                dragonfly_alex::normalize_raw(text),
                "normalize mismatch on {text:?}"
            );
            if text.is_ascii() && text.len() <= STACK_CANON_CAP {
                let mut sc = [0u8; STACK_CANON_CAP];
                let mut so = [0u32; STACK_CANON_CAP + 1];
                let len = canonicalize_ascii_stack(text.as_bytes(), &mut sc, &mut so).unwrap();
                let (exp_s, exp_o) = canonicalize_with_offsets(text);
                assert_eq!(&sc[..len], exp_s.as_bytes());
                let got_o: Vec<usize> = so[..=len].iter().map(|&x| x as usize).collect();
                assert_eq!(got_o, exp_o);
            }
        }
    }
}
