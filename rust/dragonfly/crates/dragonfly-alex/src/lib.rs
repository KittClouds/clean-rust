//! Alex-compatible surface adapter for the Dragonfly kernel (DA-04, profile `alex-surface-v1`).
//!
//! The adapter owns what the kernel does not: canonical text and source offsets, admission by
//! phrase key, the surface inventory and its phrase-key buckets, the scope post-filter applied
//! after arbitration, and the optional FNV-1a-64 identifier Alex uses for entity hits.
//!
//! Scope: the exact surface path of Alex (`Lexicon::build`, `Lexicon::scan`; contract sections 1
//! to 6). The cue path and its token-boundary filter (contract section 7) and the discovery
//! stop-word profile (`normalized_has_meaningful_token`, `is_stop_word_with_profile`) are not part
//! of this surface; they belong to the scanner and discovery paths and are not used by the
//! exact path.
//!
//! Source of every rule: `rust/phoenix/crates/phoenix-alex/src/normalize.rs` and `lib.rs`
//! (`LexiconBuilder::build`, `Lexicon::scan`, `scoped_bucket`, `surface_source_rank`) at the
//! consumer snapshot recorded in `experiments/dragonfly-aho-v01/contracts/`.

#![forbid(unsafe_code)]

use std::collections::BTreeMap;

use dragonfly_aho::{
    Automaton, Budget, BuildError, Completion, Control, Limits, Match, Pattern, Scratch, StopReason,
};

/// Normalization and admission profile. Any change to the rules below changes this identity.
pub const PROFILE: &str = "alex-surface-v1";

/// Maximum admitted phrase tokens (`MAX_PHRASE_TOKENS` in Alex).
pub const MAX_PHRASE_TOKENS: usize = 4;

/// Maximum admitted surface length in bytes. Alex admits any length (contract H-2); Dragonfly
/// refuses longer surfaces explicitly and reports them.
pub const MAX_SURFACE_BYTES: usize = 256;

/// Phrase token separator (`TOK_SEP` in Alex).
pub const TOK_SEP: char = '\u{0001}';

/// Alex `LEGACY_STOP_WORDS`, in source order. Admission and tokenization use this list only.
const LEGACY_STOP_WORDS: &[&str] = &[
    "mr", "mrs", "ms", "dr", "prof", "sir", "lady", "lord", "king", "queen", "the", "of", "and",
    "a", "an", "to", "in", "on", "for", "at", "by", "is", "it", "as", "be", "was", "are", "been",
    "with", "from", "into", "that", "this", "has", "have", "had", "his", "her", "its", "their",
    "chapter", "section", "profile", "profiles", "summary", "height", "species", "visuals", "vibe",
    "notes",
];

fn is_joiner(ch: char) -> bool {
    matches!(
        ch,
        '\'' | '\u{2019}'
            | '\u{2018}'
            | '-'
            | '\u{2013}'
            | '\u{2014}'
            | '\u{00B7}'
            | '.'
            | '_'
            | '/'
            | '#'
            | '&'
    )
}

fn lower_char(ch: char) -> char {
    match ch {
        '\u{2019}' | '\u{2018}' => '\'',
        '\u{2013}' | '\u{2014}' => '-',
        _ => ch.to_ascii_lowercase(),
    }
}

/// Alex `canonicalize_with_offsets`: canonical text and one source byte offset per canonical byte,
/// followed by a sentinel equal to the source length.
pub fn canonicalize_with_offsets(text: &str) -> (String, Vec<usize>) {
    let mut output = String::with_capacity(text.len());
    let mut offsets = Vec::with_capacity(text.len() + 1);
    let mut last_was_space = true;

    for (byte_offset, ch) in text.char_indices() {
        let mapped = lower_char(ch);
        if mapped.is_ascii_alphanumeric() || mapped.is_whitespace() || is_joiner(mapped) {
            if mapped.is_whitespace() {
                if !last_was_space {
                    output.push(' ');
                    offsets.push(byte_offset);
                    last_was_space = true;
                }
            } else {
                output.push(mapped);
                for _ in 0..mapped.len_utf8() {
                    offsets.push(byte_offset);
                }
                last_was_space = false;
            }
        } else if !last_was_space {
            output.push(' ');
            offsets.push(byte_offset);
            last_was_space = true;
        }
    }

    while output.ends_with(' ') {
        output.pop();
        offsets.pop();
    }

    offsets.push(text.len());
    (output, offsets)
}

/// Alex `normalize_raw`: the canonical text without offsets.
pub fn normalize_raw(text: &str) -> String {
    canonicalize_with_offsets(text).0
}

fn strip_possessive(token: &str) -> &str {
    token
        .strip_suffix("'s")
        .or_else(|| token.strip_suffix("s'"))
        .unwrap_or(token)
}

/// Alex `is_stop_word` (legacy list only).
pub fn is_stop_word(token: &str) -> bool {
    let token = strip_possessive(token.trim());
    !token.is_empty() && LEGACY_STOP_WORDS.contains(&token)
}

/// Alex `tokens_from_normalized`: the meaningful tokens of canonical text, in order.
pub fn tokens_from_normalized(normalized: &str) -> Vec<&str> {
    normalized
        .split_whitespace()
        .filter(|token| !token.is_empty() && !is_stop_word(token))
        .collect()
}

/// Why a surface is not admitted.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Refusal {
    /// The canonical text is empty (Alex `phrase_key` returns `None`).
    Empty,
    /// Every token is a stop word (Alex `phrase_key` returns `None`).
    NoMeaningfulToken,
    /// More than [`MAX_PHRASE_TOKENS`] meaningful tokens (Alex `phrase_key` returns `None`).
    TooManyTokens { tokens: usize },
    /// The canonical pattern is longer than [`MAX_SURFACE_BYTES`] (contract H-2).
    TooLong { bytes: usize },
}

/// Alex `phrase_key`, with the refusal reason made explicit.
pub fn phrase_key(surface: &str) -> Result<String, Refusal> {
    let normalized = normalize_raw(surface);
    if normalized.is_empty() {
        return Err(Refusal::Empty);
    }
    let tokens = tokens_from_normalized(&normalized);
    if tokens.is_empty() {
        return Err(Refusal::NoMeaningfulToken);
    }
    if tokens.len() > MAX_PHRASE_TOKENS {
        return Err(Refusal::TooManyTokens {
            tokens: tokens.len(),
        });
    }
    Ok(tokens.join(&TOK_SEP.to_string()))
}

/// An admitted surface: its automaton pattern and its phrase key.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Admitted {
    /// `normalize_raw(surface)`, stop words included, as in Alex `exact_surface_to_meta`.
    pub pattern: Vec<u8>,
    pub phrase_key: String,
}

/// Admits a surface: Alex admission (phrase key) plus the Dragonfly length bound.
pub fn admit(surface: &str) -> Result<Admitted, Refusal> {
    let phrase_key = phrase_key(surface)?;
    let pattern = normalize_raw(surface);
    if pattern.len() > MAX_SURFACE_BYTES {
        return Err(Refusal::TooLong {
            bytes: pattern.len(),
        });
    }
    Ok(Admitted {
        pattern: pattern.into_bytes(),
        phrase_key,
    })
}

/// Entity kinds (mirror of `phoenix_types::EntityKind`). Only some kinds generate aliases.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum EntityKind {
    Character,
    Location,
    Npc,
    Item,
    Faction,
    Organization,
    Event,
    Concept,
    Other,
}

/// Alex `generate_auto_aliases`. `None` is treated as [`EntityKind::Other`], as in Alex.
pub fn generate_auto_aliases(label: &str, kind: Option<EntityKind>) -> Vec<String> {
    let kind = kind.unwrap_or(EntityKind::Other);
    let normalized = normalize_raw(label);
    let tokens: Vec<String> = tokens_from_normalized(&normalized)
        .into_iter()
        .map(str::to_owned)
        .collect();
    if tokens.len() <= 1 {
        return Vec::new();
    }

    let first = tokens[0].clone();
    let last = tokens[tokens.len() - 1].clone();
    let mut aliases = Vec::new();

    if matches!(kind, EntityKind::Character | EntityKind::Npc) {
        if last.len() >= 3 {
            aliases.push(last.clone());
        }
        if tokens.len() >= 3 && first != last {
            aliases.push(format!("{first} {last}"));
        }
        if first.len() >= 4 && first != last {
            aliases.push(first.clone());
        }
    }

    if matches!(kind, EntityKind::Faction | EntityKind::Organization) {
        let acronym: String = tokens
            .iter()
            .filter_map(|token| token.chars().next())
            .collect();
        if (2..=5).contains(&acronym.len()) {
            aliases.push(acronym);
        }
        if last.len() >= 4 {
            aliases.push(last);
        }
    }

    if matches!(kind, EntityKind::Location) && first.len() >= 4 {
        aliases.push(first);
    }

    aliases.sort();
    aliases.dedup();
    aliases
}

/// Scope of an entry or a request (the four fields Alex `scope_matches` reads).
#[derive(Clone, Debug, Default, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct ScopeKey {
    pub world_id: Option<String>,
    pub narrative_id: Option<String>,
    pub folder_id: Option<String>,
    pub folder_path: Option<String>,
}

fn field_matches(entry: Option<&String>, request: Option<&String>) -> bool {
    match entry {
        None => true,
        Some(value) => request == Some(value),
    }
}

/// Alex `scope_matches(entry_scope, request_scope)`: field-wise. An entry field of `None` matches
/// any request; an entry field of `Some(v)` requires the request field to be `Some(v)`.
pub fn scope_matches(entry: &ScopeKey, request: &ScopeKey) -> bool {
    field_matches(entry.world_id.as_ref(), request.world_id.as_ref())
        && field_matches(entry.narrative_id.as_ref(), request.narrative_id.as_ref())
        && field_matches(entry.folder_id.as_ref(), request.folder_id.as_ref())
        && field_matches(entry.folder_path.as_ref(), request.folder_path.as_ref())
}

/// FNV-1a 64-bit hash (offset basis and prime of Alex `stable_hash`).
pub fn fnv1a64(bytes: &[u8]) -> u64 {
    let mut hash = 0xcbf2_9ce4_8422_2325u64;
    for byte in bytes {
        hash ^= u64::from(*byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// Alex's entity-hit identifier: FNV-1a-64 of the normalized matched text (contract H-7). It
/// is unchecked for collisions and is an adapter option, not a kernel property.
pub fn alex_pattern_id(matched_source: &str) -> u64 {
    fnv1a64(normalize_raw(matched_source).as_bytes())
}

/// Where a surface occurrence came from. Lower rank wins when one surface has several sources
/// (Alex `surface_source_rank`: Canonical 0 < Alias 1 < AutoAlias 2).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum SurfaceSource {
    Canonical,
    Alias,
    AutoAlias,
}

/// One lexicon entry as Alex receives it (`LexiconEntry` without its cue fields).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct LexiconInput {
    pub entity_id: String,
    pub label: String,
    pub aliases: Vec<String>,
    pub kind: Option<EntityKind>,
    pub scope: ScopeKey,
}

/// One candidate surface of one entry that Alex would admit.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PlannedSurface {
    pub pattern: Vec<u8>,
    pub phrase_key: String,
    pub source: SurfaceSource,
}

/// One candidate surface that Dragonfly refuses, with the reason. Alex skips these silently.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Refused {
    pub entity_id: String,
    pub surface: String,
    pub source: SurfaceSource,
    pub refusal: Refusal,
}

/// Candidate surfaces of one entry: canonical label, aliases, then auto-aliases, as in Alex
/// `LexiconBuilder::build`. Returns the admitted candidates and the refused ones.
pub fn plan_entry(input: &LexiconInput) -> (Vec<PlannedSurface>, Vec<Refused>) {
    let mut candidates: Vec<(String, SurfaceSource)> =
        vec![(input.label.clone(), SurfaceSource::Canonical)];
    candidates.extend(
        input
            .aliases
            .iter()
            .cloned()
            .map(|alias| (alias, SurfaceSource::Alias)),
    );
    candidates.extend(
        generate_auto_aliases(&input.label, input.kind)
            .into_iter()
            .map(|alias| (alias, SurfaceSource::AutoAlias)),
    );

    let mut planned = Vec::with_capacity(candidates.len());
    let mut refused = Vec::new();
    for (surface, source) in candidates {
        match admit(&surface) {
            Ok(Admitted {
                pattern,
                phrase_key,
            }) => planned.push(PlannedSurface {
                pattern,
                phrase_key,
                source,
            }),
            Err(refusal) => refused.push(Refused {
                entity_id: input.entity_id.clone(),
                surface,
                source,
                refusal,
            }),
        }
    }
    (planned, refused)
}

/// One reference of a surface: an entry that carries it, with the source of that occurrence.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Ref {
    pub entity_id: String,
    pub scope: ScopeKey,
    pub source: SurfaceSource,
}

/// One scoped entity reference inside a phrase-key bucket.
#[derive(Clone, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub struct Entry {
    pub entity_id: String,
    pub scope: ScopeKey,
}

/// A surface with its identity and all of its references. This is the unit a store persists.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SurfaceRecord {
    pub surface_id: u64,
    pub pattern: Vec<u8>,
    pub phrase_key: String,
    pub refs: Vec<Ref>,
}

/// One phrase-key bucket: the entries of every surface that shares the phrase key (Alex
/// `buckets`). Entries are sorted and unique.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Bucket {
    pub phrase_key: String,
    pub entries: Vec<Entry>,
}

/// One automaton pattern. Its kernel identifier is its index in [`Inventory::surfaces`] plus one.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Surface {
    pub surface_id: u64,
    pub pattern: Vec<u8>,
    /// The lowest-rank source among the references.
    pub source: SurfaceSource,
    pub bucket: u32,
}

/// Errors building an inventory.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum InventoryError {
    DuplicatePattern(Vec<u8>),
    DuplicateSurfaceId(u64),
    NoReferences(Vec<u8>),
}

/// The compiled lexical inventory: surfaces in pattern order plus their buckets.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Inventory {
    pub surfaces: Vec<Surface>,
    pub buckets: Vec<Bucket>,
}

impl Inventory {
    /// Builds the inventory from surface records. Patterns must be unique and surface ids must be
    /// unique. Surfaces are ordered by pattern bytes; buckets are created in that order.
    pub fn build(records: &[SurfaceRecord]) -> Result<Inventory, InventoryError> {
        let mut sorted: Vec<&SurfaceRecord> = records.iter().collect();
        sorted.sort_by(|left, right| left.pattern.cmp(&right.pattern));
        for pair in sorted.windows(2) {
            if pair[0].pattern == pair[1].pattern {
                return Err(InventoryError::DuplicatePattern(pair[0].pattern.clone()));
            }
        }
        let mut ids: Vec<u64> = sorted.iter().map(|record| record.surface_id).collect();
        ids.sort_unstable();
        for pair in ids.windows(2) {
            if pair[0] == pair[1] {
                return Err(InventoryError::DuplicateSurfaceId(pair[0]));
            }
        }

        let mut bucket_of: BTreeMap<&str, u32> = BTreeMap::new();
        let mut buckets: Vec<Bucket> = Vec::new();
        let mut surfaces = Vec::with_capacity(sorted.len());
        for record in sorted {
            let Some(source) = record.refs.iter().map(|reference| reference.source).min() else {
                return Err(InventoryError::NoReferences(record.pattern.clone()));
            };
            let index = match bucket_of.get(record.phrase_key.as_str()) {
                Some(index) => *index,
                None => {
                    let index = buckets.len() as u32;
                    buckets.push(Bucket {
                        phrase_key: record.phrase_key.clone(),
                        entries: Vec::new(),
                    });
                    bucket_of.insert(record.phrase_key.as_str(), index);
                    index
                }
            };
            buckets[index as usize]
                .entries
                .extend(record.refs.iter().map(|reference| Entry {
                    entity_id: reference.entity_id.clone(),
                    scope: reference.scope.clone(),
                }));
            surfaces.push(Surface {
                surface_id: record.surface_id,
                pattern: record.pattern.clone(),
                source,
                bucket: index,
            });
        }
        for bucket in &mut buckets {
            bucket.entries.sort();
            bucket.entries.dedup();
        }
        Ok(Inventory { surfaces, buckets })
    }

    /// Reference compile from lexicon entries, with the Alex grouping rules. Surface ids are
    /// assigned by pattern order (1-based). These ids are a reference assignment only: a store
    /// supplies stable ids. Returns the refused candidates alongside the inventory.
    pub fn from_inputs(
        inputs: &[LexiconInput],
    ) -> Result<(Inventory, Vec<Refused>), InventoryError> {
        let mut by_pattern: BTreeMap<Vec<u8>, (String, Vec<Ref>)> = BTreeMap::new();
        let mut refused = Vec::new();
        for input in inputs {
            let (planned, rejected) = plan_entry(input);
            refused.extend(rejected);
            for PlannedSurface {
                pattern,
                phrase_key,
                source,
            } in planned
            {
                by_pattern
                    .entry(pattern)
                    .or_insert_with(|| (phrase_key, Vec::new()))
                    .1
                    .push(Ref {
                        entity_id: input.entity_id.clone(),
                        scope: input.scope.clone(),
                        source,
                    });
            }
        }
        let records: Vec<SurfaceRecord> = by_pattern
            .into_iter()
            .enumerate()
            .map(|(index, (pattern, (phrase_key, refs)))| SurfaceRecord {
                surface_id: index as u64 + 1,
                pattern,
                phrase_key,
                refs,
            })
            .collect();
        Ok((Inventory::build(&records)?, refused))
    }
}

/// Compiles the automaton for an inventory under the kernel's qualified envelope.
/// Surface `i` has kernel identifier `i + 1`.
pub fn compile(inventory: &Inventory) -> Result<Automaton, BuildError> {
    compile_with(inventory, Limits::ENVELOPE)
}

/// Compiles the automaton for an inventory under explicit kernel limits.
pub fn compile_with(inventory: &Inventory, limits: Limits) -> Result<Automaton, BuildError> {
    let patterns: Vec<Pattern<'_>> = inventory
        .surfaces
        .iter()
        .enumerate()
        .map(|(index, surface)| Pattern {
            bytes: &surface.pattern,
            id: index as u32 + 1,
        })
        .collect();
    Automaton::build(&patterns, limits)
}

/// Which identifier a match reports.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum IdMode {
    /// The stable surface identifier.
    Stable,
    /// Alex's FNV-1a-64 of the normalized matched source text (contract H-7).
    AlexFnv,
}

/// One recognized, in-scope surface occurrence (Alex `KnownMatch`, without the surface text).
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct KnownMatch {
    /// Source byte span `[start, end)`.
    pub source_span: (usize, usize),
    /// Canonical byte span `[start, end)`.
    pub canonical_span: (u32, u32),
    pub kind: SurfaceSource,
    pub surface_id: u64,
    pub pattern_id: u64,
    /// Entity identifiers of the bucket whose scope matched the request, in ascending order.
    /// Alex reports them in input order; the adapter reports them sorted (contract H-9).
    pub entity_ids: Vec<String>,
}

/// Errors from a scan. Reported, never hidden.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ScanError {
    Kernel(dragonfly_aho::ScanError),
    /// The kernel stopped before completion. Cannot occur with an unlimited budget and a
    /// continuing callback; reported rather than presented as a complete scan.
    Incomplete(StopReason),
    /// A canonical boundary did not map to a character boundary of the source text.
    OffsetNotBoundary {
        canonical: (u32, u32),
    },
}

fn source_span(text: &str, offsets: &[usize], start: usize, end: usize) -> Option<(usize, usize)> {
    let a = *offsets.get(start)?;
    let b = *offsets.get(end)?;
    if a <= b && text.is_char_boundary(a) && text.is_char_boundary(b) {
        Some((a, b))
    } else {
        None
    }
}

/// Scans `text` with the exact Alex path: canonicalize, leftmost-longest arbitration over the
/// canonical bytes, then the scope post-filter. A match with no in-scope entry is dropped and
/// its span stays consumed, so an out-of-scope match shadows shorter in-scope ones (contract H-5).
pub fn scan(
    automaton: &Automaton,
    inventory: &Inventory,
    text: &str,
    request: &ScopeKey,
    mode: IdMode,
) -> Result<Vec<KnownMatch>, ScanError> {
    let (canonical, offsets) = canonicalize_with_offsets(text);
    let mut raw: Vec<Match> = Vec::new();
    let mut scratch = Scratch::new();
    let report = automaton
        .leftmost_longest(canonical.as_bytes(), &mut scratch, Budget::UNLIMITED, |m| {
            raw.push(m);
            Control::Continue
        })
        .map_err(ScanError::Kernel)?;
    if let Completion::Incomplete(reason) = report.completion {
        return Err(ScanError::Incomplete(reason));
    }

    let mut out = Vec::with_capacity(raw.len());
    for m in raw {
        let surface = &inventory.surfaces[(m.id - 1) as usize];
        let bucket = &inventory.buckets[surface.bucket as usize];
        let mut entity_ids: Vec<String> = bucket
            .entries
            .iter()
            .filter(|entry| scope_matches(&entry.scope, request))
            .map(|entry| entry.entity_id.clone())
            .collect();
        entity_ids.sort();
        if entity_ids.is_empty() {
            continue;
        }
        let (a, b) = source_span(text, &offsets, m.start as usize, m.end as usize).ok_or(
            ScanError::OffsetNotBoundary {
                canonical: (m.start, m.end),
            },
        )?;
        let pattern_id = match mode {
            IdMode::Stable => surface.surface_id,
            IdMode::AlexFnv => alex_pattern_id(&text[a..b]),
        };
        out.push(KnownMatch {
            source_span: (a, b),
            canonical_span: (m.start, m.end),
            kind: surface.source,
            surface_id: surface.surface_id,
            pattern_id,
            entity_ids,
        });
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use daachorse::{DoubleArrayAhoCorasickBuilder, MatchKind};
    use std::collections::BTreeSet;

    fn scope(world: Option<&str>) -> ScopeKey {
        ScopeKey {
            world_id: world.map(str::to_owned),
            ..ScopeKey::default()
        }
    }

    fn input(
        id: &str,
        label: &str,
        aliases: &[&str],
        kind: Option<EntityKind>,
        world: Option<&str>,
    ) -> LexiconInput {
        LexiconInput {
            entity_id: id.to_owned(),
            label: label.to_owned(),
            aliases: aliases.iter().map(|alias| (*alias).to_owned()).collect(),
            kind,
            scope: scope(world),
        }
    }

    #[test]
    fn canonical_text_and_offsets_follow_alex() {
        let (text, offsets) = canonicalize_with_offsets("a,b");
        assert_eq!(text, "a b");
        assert_eq!(offsets, vec![0, 1, 2, 3]);
        assert_eq!(
            normalize_raw("Bob\u{2019}s  Smith\u{00B7}Jr"),
            "bob's smith\u{00B7}jr"
        );
        assert_eq!(normalize_raw("  --leading"), "--leading");
        assert_eq!(normalize_raw("trail   "), "trail");
        assert_eq!(normalize_raw("Monkey D. Luffy"), "monkey d. luffy");
    }

    #[test]
    fn offsets_are_character_boundaries_or_the_sentinel() {
        let text = "\u{00C1}nna\u{00B7}\u{00DF} \u{65E5}\u{672C}!";
        let (canonical, offsets) = canonicalize_with_offsets(text);
        assert_eq!(offsets.len(), canonical.len() + 1);
        for &offset in &offsets {
            assert!(text.is_char_boundary(offset));
        }
    }

    #[test]
    fn admission_reports_each_refusal() {
        assert_eq!(admit("   ").unwrap_err(), Refusal::Empty);
        assert_eq!(admit("the and of").unwrap_err(), Refusal::NoMeaningfulToken);
        assert_eq!(
            admit("one two three four five").unwrap_err(),
            Refusal::TooManyTokens { tokens: 5 }
        );
        let admitted = admit("the smith").unwrap();
        assert_eq!(admitted.pattern, b"the smith".to_vec());
        assert_eq!(admitted.phrase_key, "smith");
        let long = "a".repeat(MAX_SURFACE_BYTES + 1);
        assert_eq!(
            admit(&long).unwrap_err(),
            Refusal::TooLong {
                bytes: MAX_SURFACE_BYTES + 1
            }
        );
    }

    #[test]
    fn auto_aliases_follow_the_kind_rules() {
        assert_eq!(
            generate_auto_aliases("Ann Marie Smith", Some(EntityKind::Character)),
            vec!["ann smith".to_owned(), "smith".to_owned()]
        );
        assert!(generate_auto_aliases("Smith", Some(EntityKind::Character)).is_empty());
        assert_eq!(
            generate_auto_aliases("Iron Dawn Guard", Some(EntityKind::Faction)),
            vec!["guard".to_owned(), "idg".to_owned()]
        );
        assert_eq!(
            generate_auto_aliases("Grand Line", Some(EntityKind::Location)),
            vec!["grand".to_owned()]
        );
        assert!(generate_auto_aliases("Grand Line", None).is_empty());
        let monkey = generate_auto_aliases("Monkey D. Luffy", Some(EntityKind::Npc));
        assert!(monkey.contains(&"luffy".to_owned()));
        assert!(monkey.contains(&"monkey luffy".to_owned()));
    }

    #[test]
    fn scope_fields_are_field_wise() {
        let request = ScopeKey {
            world_id: Some("w1".into()),
            folder_path: Some("/a".into()),
            ..ScopeKey::default()
        };
        assert!(scope_matches(&ScopeKey::default(), &request));
        assert!(scope_matches(&scope(Some("w1")), &request));
        assert!(!scope_matches(&scope(Some("w2")), &request));
        assert!(!scope_matches(&scope(Some("w1")), &ScopeKey::default()));
    }

    #[test]
    fn fnv_matches_published_vectors() {
        assert_eq!(fnv1a64(b""), 0xcbf2_9ce4_8422_2325);
        assert_eq!(fnv1a64(b"a"), 0xaf63_dc4c_8601_ec8c);
        assert_eq!(alex_pattern_id("The  Smith"), fnv1a64(b"the smith"));
    }

    #[test]
    fn plan_reports_refusals_instead_of_dropping_them() {
        let entry = input("e1", "the and of", &["", "Ember Gate"], None, None);
        let (planned, refused) = plan_entry(&entry);
        assert_eq!(planned.len(), 1);
        assert_eq!(planned[0].pattern, b"ember gate".to_vec());
        assert_eq!(refused.len(), 2);
        assert_eq!(refused[0].refusal, Refusal::NoMeaningfulToken);
        assert_eq!(refused[1].refusal, Refusal::Empty);
    }

    #[test]
    fn scan_applies_scope_after_arbitration_and_shadows() {
        let inputs = vec![
            input("e1", "Ann", &[], Some(EntityKind::Other), None),
            input(
                "e2",
                "Ann Smith",
                &[],
                Some(EntityKind::Character),
                Some("w2"),
            ),
        ];
        let (inventory, refused) = Inventory::from_inputs(&inputs).unwrap();
        assert!(refused.is_empty());
        let automaton = compile(&inventory).unwrap();

        // In w1 the longer out-of-scope "ann smith" shadows the in-scope "ann" alone.
        let hits = scan(
            &automaton,
            &inventory,
            "Ann Smith",
            &scope(Some("w1")),
            IdMode::Stable,
        )
        .unwrap();
        assert!(hits.is_empty());

        // In w2 the longer match is reported with its source span.
        let hits = scan(
            &automaton,
            &inventory,
            "Ann Smith",
            &scope(Some("w2")),
            IdMode::Stable,
        )
        .unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].source_span, (0, 9));
        assert_eq!(hits[0].kind, SurfaceSource::Canonical);
        assert_eq!(hits[0].entity_ids, vec!["e2".to_owned()]);

        // Alex identifier option.
        let hits = scan(
            &automaton,
            &inventory,
            "Ann Smith",
            &scope(Some("w2")),
            IdMode::AlexFnv,
        )
        .unwrap();
        assert_eq!(hits[0].pattern_id, alex_pattern_id("Ann Smith"));
    }

    #[test]
    fn scan_reports_each_in_scope_surface_with_its_source() {
        let inputs = vec![
            input("e1", "Ann", &[], Some(EntityKind::Other), None),
            input(
                "e2",
                "Ann Smith",
                &[],
                Some(EntityKind::Character),
                Some("w2"),
            ),
        ];
        let (inventory, _) = Inventory::from_inputs(&inputs).unwrap();
        let automaton = compile(&inventory).unwrap();
        let hits = scan(
            &automaton,
            &inventory,
            "Ann and Smith",
            &scope(Some("w2")),
            IdMode::Stable,
        )
        .unwrap();
        assert_eq!(hits.len(), 2);
        assert_eq!(hits[0].source_span, (0, 3));
        assert_eq!(hits[0].entity_ids, vec!["e1".to_owned()]);
        assert_eq!(hits[1].source_span, (8, 13));
        assert_eq!(hits[1].kind, SurfaceSource::AutoAlias);
        assert_eq!(hits[1].entity_ids, vec!["e2".to_owned()]);
        // Request w1 drops the w2-scoped "Smith"; "Ann" from the global entry still matches.
        let hits = scan(
            &automaton,
            &inventory,
            "Ann and Smith",
            &scope(Some("w1")),
            IdMode::Stable,
        )
        .unwrap();
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].entity_ids, vec!["e1".to_owned()]);
    }

    #[test]
    fn buckets_group_surfaces_by_phrase_key() {
        // "the smith" and "Smith" share the phrase key "smith", so one bucket holds both entries.
        let inputs = vec![
            input("e1", "The Smith", &[], Some(EntityKind::Other), None),
            input("e2", "Smith", &[], Some(EntityKind::Other), Some("w1")),
        ];
        let (inventory, _) = Inventory::from_inputs(&inputs).unwrap();
        let smith: Vec<&Bucket> = inventory
            .buckets
            .iter()
            .filter(|bucket| bucket.phrase_key == "smith")
            .collect();
        assert_eq!(smith.len(), 1);
        assert_eq!(smith[0].entries.len(), 2);
        let patterns: Vec<&[u8]> = inventory
            .surfaces
            .iter()
            .map(|surface| surface.pattern.as_slice())
            .collect();
        assert!(patterns.contains(&b"smith".as_slice()));
        assert!(patterns.contains(&b"the smith".as_slice()));
    }

    fn kernel_spans(patterns: &[Vec<u8>], haystack: &[u8]) -> Vec<(usize, usize, usize)> {
        let owned: Vec<Pattern<'_>> = patterns
            .iter()
            .enumerate()
            .map(|(index, bytes)| Pattern {
                bytes,
                id: index as u32 + 1,
            })
            .collect();
        let automaton = Automaton::build(&owned, Limits::ENVELOPE).unwrap();
        let mut out = Vec::new();
        let mut scratch = Scratch::new();
        automaton
            .leftmost_longest(haystack, &mut scratch, Budget::UNLIMITED, |m| {
                out.push((m.start as usize, m.end as usize, m.id as usize - 1));
                Control::Continue
            })
            .unwrap();
        out
    }

    fn brute_spans(patterns: &[Vec<u8>], haystack: &[u8]) -> Vec<(usize, usize, usize)> {
        let mut out = Vec::new();
        let mut at = 0;
        while at < haystack.len() {
            let mut best: Option<(usize, usize)> = None;
            for (index, pattern) in patterns.iter().enumerate() {
                if haystack[at..].starts_with(pattern) {
                    match best {
                        Some((_, len)) if len >= pattern.len() => {}
                        _ => best = Some((index, pattern.len())),
                    }
                }
            }
            match best {
                Some((index, len)) => {
                    out.push((at, at + len, index));
                    at += len;
                }
                None => at += 1,
            }
        }
        out
    }

    fn daachorse_spans(patterns: &[Vec<u8>], haystack: &[u8]) -> Vec<(usize, usize, usize)> {
        let matcher = DoubleArrayAhoCorasickBuilder::new()
            .match_kind(MatchKind::LeftmostLongest)
            .build(patterns)
            .unwrap();
        matcher
            .leftmost_find_iter(haystack)
            .map(|m| (m.start(), m.end(), m.value()))
            .collect()
    }

    #[test]
    fn kernel_matches_brute_force_and_daachorse_on_random_inputs() {
        // Deterministic xorshift; no external randomness.
        let mut state = 0x9E37_79B9_7F4A_7C15u64;
        let mut next = move |bound: u64| {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            state % bound
        };
        let alphabet = [b'a', b'b', b'c', b' '];
        for _ in 0..1500 {
            let count = 1 + next(6) as usize;
            let mut set = BTreeSet::new();
            while set.len() < count {
                let len = 1 + next(5) as usize;
                let pattern: Vec<u8> = (0..len).map(|_| alphabet[next(4) as usize]).collect();
                if pattern[0] != b' ' && pattern[len - 1] != b' ' {
                    set.insert(pattern);
                }
            }
            let patterns: Vec<Vec<u8>> = set.into_iter().collect();
            let hay_len = next(60) as usize;
            let haystack: Vec<u8> = (0..hay_len).map(|_| alphabet[next(4) as usize]).collect();

            let kernel = kernel_spans(&patterns, &haystack);
            assert_eq!(
                kernel,
                brute_spans(&patterns, &haystack),
                "kernel vs brute force"
            );
            assert_eq!(
                kernel,
                daachorse_spans(&patterns, &haystack),
                "kernel vs daachorse 0.4.1"
            );
        }
    }
}
