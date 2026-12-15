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

use crate::generation::{CompactRefs, DecodedSurfaceRef, LexicalGeneration, SurfaceRef};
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

    // Every byte pushed into `output` is guaranteed ASCII (< 0x80).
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
        source_interval_in(&self.original, &self.offsets, start, end)
    }
}

#[inline]
fn source_interval_in(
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

    let (canonical_str, offsets) = canonicalize_with_offsets_fast(text);
    let chrysalis = generation.chrysalis();
    let inventory = chrysalis.inventory();
    let canonical = canonical_str.as_bytes();

    // Stage 2: literal occurrences. The scan delivers in end-ascending, length-descending order.
    // The callback stops as soon as one occurrence beyond the bound is seen.
    let limit = budget.max_literal_occurrences;
    let mut hits: Vec<(u32, u32, u32)> = Vec::with_capacity(64.min(limit));
    let mut literal_exceeded = false;
    chrysalis
        .automaton()
        .overlapping(canonical, Budget::UNLIMITED, |m: Match| {
            if hits.len() >= limit {
                literal_exceeded = true;
                return Control::Stop;
            }
            hits.push((m.start, m.end, m.id));
            Control::Continue
        })
        .map_err(|e| RecognitionError::Scan(format!("{e:?}")))?;

    // Stages 3 and 4: associations and eligibility. Expansion stops at the candidate bound.
    let mut completion = literal_exceeded.then_some(IncompleteReason::LiteralOccurrences);
    let mut candidates = Vec::with_capacity(hits.len().min(budget.max_candidates));
    'occurrences: for &(start_u32, end_u32, id) in &hits {
        let start = start_u32 as usize;
        let end = end_u32 as usize;
        let slot = (id as usize).wrapping_sub(1);
        let surface = inventory
            .surfaces
            .get(slot)
            .ok_or_else(|| RecognitionError::Scan(format!("kernel id {id} out of range")))?;
        let refs = generation.compact_refs_at(slot);
        if refs.is_empty() {
            continue;
        }
        let occurrence_ok = boundary_ok(canonical, start, end, boundary);
        let source_span = source_interval_in(text, &offsets, start, end).ok_or(
            RecognitionError::Coordinates {
                canonical: (start, end),
            },
        )?;
        for reference in refs {
            if candidates.len() >= budget.max_candidates {
                completion = Some(IncompleteReason::Candidates);
                break 'occurrences;
            }
            let eligibility = if !occurrence_ok {
                Eligibility::BoundaryExcluded
            } else if reference.is_default_scope || scope_matches(&reference.scope, request) {
                Eligibility::Eligible
            } else {
                Eligibility::ScopeExcluded
            };
            candidates.push(Candidate {
                identity: reference.identity.clone(),
                surface_id: surface.surface_id,
                role: reference.source,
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
        source_bytes: text.len(),
        occurrences: hits.len(),
        completion,
        candidates,
    })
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

/// Stage 5. Ineligible candidates are removed before overlap arbitration, so a longer excluded
/// occurrence does not erase a shorter eligible one. Overlap is leftmost-longest over the
/// eligible candidates. Within a span, lower role rank wins; equal-rank distinct identities are
/// reported as ambiguous, never ordered by insertion.
pub fn select<F>(evidence: &Evidence, resolve: F) -> Selection
where
    F: Fn(&IdentityRef) -> ResolutionStatus,
{
    let mut excluded = Vec::new();
    let mut eligible_idx: Vec<usize> = Vec::with_capacity(evidence.candidates.len());
    for (idx, c) in evidence.candidates.iter().enumerate() {
        match c.eligibility {
            Eligibility::Eligible => eligible_idx.push(idx),
            _ => excluded.push(c.clone()),
        }
    }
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
            let identity = first.identity.clone();
            let status = resolve(&identity);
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
    if matches!(
        kind,
        Some(
            dragonfly_alex::EntityKind::Character
                | dragonfly_alex::EntityKind::Npc
                | dragonfly_alex::EntityKind::Faction
                | dragonfly_alex::EntityKind::Organization
                | dragonfly_alex::EntityKind::Location
        )
    ) {
        for auto in dragonfly_alex::generate_auto_aliases(label, kind) {
            if let Some(pat) = admit_pattern_fast(&auto) {
                out.push((pat, SurfaceSource::AutoAlias));
            }
        }
    }
    out
}

/// Builds both the `BTreeMap<surface_id, Vec<SurfaceRef>>` and the O(1) slot-indexed `CompactRefs`
/// CSR from pre-planned mirror entries using a `HashMap<&[u8], usize>` lookup table.
pub(crate) fn build_refs_and_compact<'a, I>(
    inventory: &dragonfly_alex::Inventory,
    entries: I,
) -> (BTreeMap<u64, Vec<SurfaceRef>>, CompactRefs)
where
    I: IntoIterator<Item = (&'a IdentityRef, &'a str, &'a ScopeKey, &'a [(Vec<u8>, SurfaceSource)])>,
{
    let n_surfaces = inventory.surfaces.len();
    let mut pattern_to_slot: HashMap<&[u8], usize> = HashMap::with_capacity(n_surfaces);
    for (slot, s) in inventory.surfaces.iter().enumerate() {
        pattern_to_slot.insert(s.pattern.as_slice(), slot);
    }

    let mut per_slot: Vec<Vec<(SurfaceRef, IdentityRef, bool)>> = vec![Vec::new(); n_surfaces];
    let mut total_refs = 0usize;

    for (identity, encoded_id, scope, planned) in entries {
        let default_scope = is_default_scope(scope);
        for (pattern, source) in planned {
            if let Some(&slot) = pattern_to_slot.get(pattern.as_slice()) {
                per_slot[slot].push((
                    SurfaceRef {
                        entity_id: encoded_id.to_owned(),
                        scope: scope.clone(),
                        source: *source,
                    },
                    identity.clone(),
                    default_scope,
                ));
                total_refs += 1;
            }
        }
    }

    let mut refs_map: BTreeMap<u64, Vec<SurfaceRef>> = BTreeMap::new();
    let mut offsets: Vec<u32> = Vec::with_capacity(n_surfaces + 1);
    let mut compact_entries: Vec<DecodedSurfaceRef> = Vec::with_capacity(total_refs);
    offsets.push(0);

    for (slot, mut bucket) in per_slot.into_iter().enumerate() {
        if bucket.len() > 1 {
            bucket.sort_by(|a, b| a.0.cmp(&b.0));
            bucket.dedup_by(|a, b| a.0 == b.0);
        }
        if !bucket.is_empty() {
            let mut list = Vec::with_capacity(bucket.len());
            for (sr, identity, default_scope) in bucket {
                compact_entries.push(DecodedSurfaceRef {
                    identity,
                    scope: sr.scope.clone(),
                    is_default_scope: default_scope,
                    source: sr.source,
                });
                list.push(sr);
            }
            refs_map.insert(inventory.surfaces[slot].surface_id, list);
        }
        offsets.push(compact_entries.len() as u32);
    }

    (
        refs_map,
        CompactRefs {
            offsets,
            entries: compact_entries,
        },
    )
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
        }
    }
}
