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

use crate::generation::LexicalGeneration;
use crate::identity::IdentityRef;
use crate::lexicon::ResolutionStatus;
use crate::profile::BoundaryPolicy;
use dragonfly_aho::{Budget, Control, Match};
use dragonfly_alex::{canonicalize_with_offsets, scope_matches, ScopeKey, SurfaceSource};
use std::collections::{BTreeMap, BTreeSet};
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
        let (canonical, offsets) = canonicalize_with_offsets(text);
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
        let a = *self.offsets.get(start)?;
        let b = *self.offsets.get(end)?;
        if a <= b && self.original.is_char_boundary(a) && self.original.is_char_boundary(b) {
            Some((a, b))
        } else {
            None
        }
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

fn is_alnum(byte: u8) -> bool {
    byte.is_ascii_alphanumeric()
}

fn is_joiner_byte(byte: u8) -> bool {
    matches!(byte, b'\'' | b'-' | b'.' | b'_' | b'/' | b'#' | b'&')
}

/// Boundary check on canonical bytes. Non-ASCII bytes (outside the canonical alphabet) count as
/// boundaries; the amendment records that consequence.
fn boundary_ok(canonical: &[u8], start: usize, end: usize, policy: BoundaryPolicy) -> bool {
    let before = if start == 0 {
        None
    } else {
        canonical.get(start - 1).copied()
    };
    let after = canonical.get(end).copied();
    let blocks = |b: Option<u8>| match (policy, b) {
        (_, None) => false,
        (BoundaryPolicy::None, _) => false,
        (BoundaryPolicy::TokenBoundary, Some(x)) => is_alnum(x),
        (BoundaryPolicy::StrictWord, Some(x)) => is_alnum(x) || is_joiner_byte(x),
    };
    !blocks(before) && !blocks(after)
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

    let prepared = PreparedSource::prepare(text);
    let chrysalis = generation.chrysalis();
    let inventory = chrysalis.inventory();
    let canonical = prepared.canonical().as_bytes();

    // Stage 2: literal occurrences. The scan delivers in end-ascending, length-descending order.
    // The callback stops as soon as one occurrence beyond the bound is seen.
    let limit = budget.max_literal_occurrences;
    let mut hits: Vec<(usize, usize, u32)> = Vec::new();
    let mut literal_exceeded = false;
    chrysalis
        .automaton()
        .overlapping(canonical, Budget::UNLIMITED, |m: Match| {
            if hits.len() >= limit {
                literal_exceeded = true;
                return Control::Stop;
            }
            hits.push((m.start as usize, m.end as usize, m.id));
            Control::Continue
        })
        .map_err(|e| RecognitionError::Scan(format!("{e:?}")))?;

    // Stages 3 and 4: associations and eligibility. Expansion stops at the candidate bound.
    let mut completion = literal_exceeded.then_some(IncompleteReason::LiteralOccurrences);
    let mut candidates = Vec::new();
    'occurrences: for &(start, end, id) in &hits {
        let surface = inventory
            .surfaces
            .get((id as usize).wrapping_sub(1))
            .ok_or_else(|| RecognitionError::Scan(format!("kernel id {id} out of range")))?;
        let occurrence_ok = boundary_ok(canonical, start, end, boundary);
        for reference in generation.refs_of(surface.surface_id) {
            if candidates.len() >= budget.max_candidates {
                completion = Some(IncompleteReason::Candidates);
                break 'occurrences;
            }
            let identity = IdentityRef::decode(&reference.entity_id)
                .map_err(|_| RecognitionError::MalformedReference(reference.entity_id.clone()))?;
            let source_span =
                prepared
                    .source_interval(start, end)
                    .ok_or(RecognitionError::Coordinates {
                        canonical: (start, end),
                    })?;
            let eligibility = if !occurrence_ok {
                Eligibility::BoundaryExcluded
            } else if !scope_matches(&reference.scope, request) {
                Eligibility::ScopeExcluded
            } else {
                Eligibility::Eligible
            };
            candidates.push(Candidate {
                identity,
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
    let mut groups: BTreeMap<(usize, usize), Vec<&Candidate>> = BTreeMap::new();
    for c in &evidence.candidates {
        match c.eligibility {
            Eligibility::Eligible => groups.entry(c.canonical_span).or_default().push(c),
            _ => excluded.push(c.clone()),
        }
    }
    let mut keys: Vec<(usize, usize)> = groups.keys().copied().collect();
    keys.sort_by(|a, b| a.0.cmp(&b.0).then(b.1.cmp(&a.1)));

    let mut spans = Vec::new();
    let mut suppressed = Vec::new();
    let mut chosen: Option<(usize, usize)> = None;
    for key in keys {
        let group = &groups[&key];
        if let Some(cover) = chosen {
            if key.0 < cover.1 {
                for c in group {
                    suppressed.push(((*c).clone(), Suppression::Overlapped { by_span: cover }));
                }
                continue;
            }
        }
        chosen = Some(key);
        let best = group
            .iter()
            .map(|c| c.role)
            .min()
            .expect("group is non-empty");
        let mut winners: BTreeSet<IdentityRef> = BTreeSet::new();
        for c in group {
            if c.role == best {
                winners.insert(c.identity.clone());
            } else {
                suppressed.push((
                    (*c).clone(),
                    Suppression::LexicalAuthority { stronger: best },
                ));
            }
        }
        let source_span = group[0].source_span;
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
                identities: winners.into_iter().collect(),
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

/// Derives the surface-reference index of a generation from the mirror's admitted inputs. Each
/// input is admitted with the same `plan_entry` the store applies, so the index agrees with the
/// store by construction, and `verify` rederives it to prove that.
pub(crate) fn derive_refs(
    inventory: &dragonfly_alex::Inventory,
    inputs: &[dragonfly_alex::LexiconInput],
) -> BTreeMap<u64, Vec<crate::generation::SurfaceRef>> {
    use crate::generation::SurfaceRef;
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
