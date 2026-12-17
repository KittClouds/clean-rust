//! A0: Alex-equivalent native lexical reference.
//!
//! This is a faithful port of the R05 `phoenix-alex` lexicon semantics --
//! normalization, stop-word exclusion, derived short forms, explicit-over-
//! derived authority, ambiguity, whole-word boundaries, leftmost-longest
//! scanning and the proper-name capitalization gate -- implemented on the
//! dependency-free automaton in [`crate::ac`].
//!
//! It is deliberately not a dependency on `phoenix-alex`: Alex stays frozen and
//! unmodified. Behavioral equivalence is asserted by exact hit-count parity on
//! the pinned Shortrun workload plus hit-level reference parity on fixtures.

use std::collections::BTreeMap;

use crate::ac::{select_leftmost_longest, AhoCorasick};
use crate::normalize::{
    canonicalize, identity_tokens, normalize, source_char_end, starts_upper, strip_possessive,
};
use crate::sha256;

pub const MAX_ENTRIES: usize = 100_000;
pub const MAX_ALIASES: usize = 64;
const MAX_SURFACE_BYTES: usize = 512;
const MAX_SURFACE_TOKENS: usize = 6;

/// Entity kinds and discriminants mirror `phoenix-scene-contract::EntityKind`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum EntityKind {
    Character = 1,
    Location = 2,
    Npc = 3,
    Faction = 4,
    Event = 5,
    Concept = 6,
    Network = 7,
    Creature = 8,
    Custom = 255,
}

impl EntityKind {
    pub fn parse(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "character" => Self::Character,
            "location" => Self::Location,
            "npc" => Self::Npc,
            "faction" => Self::Faction,
            "event" => Self::Event,
            "concept" => Self::Concept,
            "network" => Self::Network,
            "creature" => Self::Creature,
            _ => Self::Custom,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Character => "character",
            Self::Location => "location",
            Self::Npc => "npc",
            Self::Faction => "faction",
            Self::Event => "event",
            Self::Concept => "concept",
            Self::Network => "network",
            Self::Creature => "creature",
            Self::Custom => "custom",
        }
    }

    fn proper_name(self) -> bool {
        matches!(
            self,
            Self::Character
                | Self::Npc
                | Self::Location
                | Self::Faction
                | Self::Network
                | Self::Creature
        )
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Entry {
    pub id: u64,
    pub label: String,
    pub aliases: Vec<String>,
    pub kind: EntityKind,
}

/// How a surface reached the lexicon, strongest first.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum SurfaceSource {
    Label = 0,
    Alias = 1,
    Derived = 2,
}

impl SurfaceSource {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Label => "label",
            Self::Alias => "alias",
            Self::Derived => "derived",
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Resolution {
    Unique(u64),
    /// Sorted, deduplicated entity ids sharing the surface at equal authority.
    Ambiguous(Vec<u64>),
}

impl Resolution {
    pub fn unique(&self) -> Option<u64> {
        match self {
            Self::Unique(id) => Some(*id),
            Self::Ambiguous(_) => None,
        }
    }

    pub fn ids(&self) -> Vec<u64> {
        match self {
            Self::Unique(id) => vec![*id],
            Self::Ambiguous(ids) => ids.clone(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Hit {
    pub start: u32,
    pub end: u32,
    pub resolution: Resolution,
    pub source: SurfaceSource,
}

#[derive(Debug)]
pub enum AlexError {
    TooManyEntries,
    InvalidEntry(u64),
}

impl std::fmt::Display for AlexError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::TooManyEntries => write!(f, "lexicon entry limit exceeded"),
            Self::InvalidEntry(id) => write!(f, "invalid lexicon entry {id}"),
        }
    }
}

impl std::error::Error for AlexError {}

struct Surface {
    resolution: Resolution,
    source: SurfaceSource,
    /// Proper-name surfaces only match text that starts with a capital.
    needs_capital: bool,
}

pub struct Lexicon {
    patterns: Vec<String>,
    surfaces: Vec<Surface>,
    by_surface: BTreeMap<String, usize>,
    matcher: Option<AhoCorasick>,
    fingerprint: [u8; 32],
    entries: usize,
}

/// How much work A0 performed. Reported so a fast but empty recognizer cannot
/// masquerade as a success.
#[derive(Clone, Copy, Debug, Default)]
pub struct ScanStats {
    /// Raw automaton occurrences before leftmost-longest selection.
    pub raw_matches: u64,
    /// Occurrences surviving leftmost-longest selection.
    pub selected: u64,
    /// Selected spans rejected by the left/right whole-word boundary test.
    pub boundary_rejected: u64,
    /// Selected spans rejected by the proper-name capitalization gate.
    pub capital_rejected: u64,
    /// Emitted hits (boundary- and capital-clean), including ambiguous.
    pub hits: u64,
    pub ambiguous_hits: u64,
    pub unique_hits: u64,
    /// Hits with explicit (label or alias) authority.
    pub explicit_hits: u64,
    /// Explicit, capitalized, uniquely resolved hits -- the probe's filter.
    pub explicit_capitalized_unique: u64,
    /// Explicit, capitalized hits regardless of ambiguity.
    pub explicit_capitalized: u64,
}

impl Lexicon {
    pub fn build(entries: &[Entry]) -> Result<Self, AlexError> {
        if entries.len() > MAX_ENTRIES {
            return Err(AlexError::TooManyEntries);
        }
        let mut ordered = entries.iter().collect::<Vec<_>>();
        ordered.sort_unstable_by_key(|e| e.id);
        let mut hasher = sha256::Hasher::new();
        hasher.update(b"dv00a.alex-equivalent.lexicon/v1\0");
        let mut table: BTreeMap<String, (SurfaceSource, Vec<u64>, bool)> = BTreeMap::new();
        let mut seen_ids = std::collections::BTreeSet::new();
        for entry in &ordered {
            if entry.id == 0
                || entry.label.trim().is_empty()
                || entry.label.len() > MAX_SURFACE_BYTES
                || entry.aliases.len() > MAX_ALIASES
                || entry.aliases.iter().any(|a| a.len() > MAX_SURFACE_BYTES)
            {
                return Err(AlexError::InvalidEntry(entry.id));
            }
            if !seen_ids.insert(entry.id) {
                return Err(AlexError::InvalidEntry(entry.id));
            }
            hasher.update(&entry.id.to_le_bytes());
            hasher.update(&[entry.kind as u8]);
            for text in std::iter::once(&entry.label).chain(&entry.aliases) {
                hasher.update(&(text.len() as u32).to_le_bytes());
                hasher.update(text.as_bytes());
            }
            let proper = entry.kind.proper_name();
            let explicit = std::iter::once((entry.label.as_str(), SurfaceSource::Label)).chain(
                entry
                    .aliases
                    .iter()
                    .map(|a| (a.as_str(), SurfaceSource::Alias)),
            );
            let mut surfaces = explicit
                .map(|(text, source)| (normalize(text), source, starts_upper(text)))
                .collect::<Vec<_>>();
            surfaces.extend(
                derived_aliases(&normalize(&entry.label), entry.kind)
                    .into_iter()
                    .map(|s| (s, SurfaceSource::Derived, true)),
            );
            for (surface, source, capitalized) in surfaces {
                let tokens = identity_tokens(&surface);
                if tokens.is_empty()
                    || tokens.len() > MAX_SURFACE_TOKENS
                    || surface.chars().filter(|c| c.is_alphanumeric()).count() < 2
                {
                    continue;
                }
                let needs_capital = proper && capitalized;
                let slot = table
                    .entry(surface)
                    .or_insert((source, Vec::new(), needs_capital));
                if source < slot.0 {
                    *slot = (source, Vec::new(), needs_capital);
                }
                if source == slot.0 {
                    slot.1.push(entry.id);
                    slot.2 &= needs_capital;
                }
            }
        }
        let mut patterns = Vec::with_capacity(table.len());
        let mut surfaces = Vec::with_capacity(table.len());
        let mut by_surface = BTreeMap::new();
        for (surface, (source, mut ids, needs_capital)) in table {
            ids.sort_unstable();
            ids.dedup();
            let resolution = if ids.len() == 1 {
                Resolution::Unique(ids[0])
            } else {
                Resolution::Ambiguous(ids)
            };
            by_surface.insert(surface.clone(), surfaces.len());
            patterns.push(surface);
            surfaces.push(Surface {
                resolution,
                source,
                needs_capital,
            });
        }
        let matcher = if patterns.is_empty() {
            None
        } else {
            Some(AhoCorasick::build(&patterns))
        };
        Ok(Self {
            patterns,
            surfaces,
            by_surface,
            matcher,
            fingerprint: hasher.finalize(),
            entries: ordered.len(),
        })
    }

    pub fn fingerprint_hex(&self) -> String {
        sha256::hex(&self.fingerprint)
    }

    pub fn entry_count(&self) -> usize {
        self.entries
    }

    pub fn surface_count(&self) -> usize {
        self.patterns.len()
    }

    pub fn surface_at(&self, index: usize) -> &str {
        &self.patterns[index]
    }

    /// `(surface, resolution, source, needs_capital)` for reference parity.
    pub fn surface_meta(&self, index: usize) -> (&str, &Resolution, SurfaceSource, bool) {
        let surface = &self.surfaces[index];
        (
            &self.patterns[index],
            &surface.resolution,
            surface.source,
            surface.needs_capital,
        )
    }

    pub fn automaton_nodes(&self) -> usize {
        self.matcher.as_ref().map_or(0, |m| m.node_count())
    }

    /// Materialized size of the compiled lexicon, in bytes (structural
    /// estimate: pattern bytes, surface records, automaton table).
    pub fn compiled_bytes(&self) -> usize {
        let pattern_bytes: usize = self.patterns.iter().map(|p| p.len()).sum();
        let surface_bytes = self.surfaces.len() * std::mem::size_of::<Surface>();
        let automaton_bytes = self.matcher.as_ref().map_or(0, |m| {
            m.node_count() * m.class_count() * 4 + m.node_count() * 8
        });
        pattern_bytes + surface_bytes + automaton_bytes
    }

    pub fn lookup(&self, surface: &str) -> Option<(&Resolution, SurfaceSource)> {
        let key = normalize(surface);
        let key = strip_possessive(&key);
        self.by_surface
            .get(key)
            .map(|&i| (&self.surfaces[i].resolution, self.surfaces[i].source))
    }

    /// Every whole-word lexicon surface in `text`, in order, non-overlapping
    /// (leftmost-longest). Ambiguous hits are included and marked.
    pub fn scan(&self, text: &str) -> Vec<Hit> {
        self.scan_with_stats(text, &mut ScanStats::default())
    }

    /// Pre-filter whole-word automaton spans before leftmost-longest selection
    /// and the proper-name capitalization gate. Used only for accessibility
    /// reporting outside the timed scan path.
    pub fn raw_boundary_spans(&self, text: &str) -> Vec<(u32, u32)> {
        let Some(matcher) = &self.matcher else {
            return Vec::new();
        };
        let (canon, offsets) = canonicalize(text);
        let bytes = canon.as_bytes();
        let mut spans = Vec::new();
        for m in matcher.find_all(bytes.as_ref()) {
            let (start, end) = (m.start as usize, m.end as usize);
            if m.start == m.end || !left_boundary(bytes, start) || !right_boundary(bytes, end) {
                continue;
            }
            let source_start = offsets[start];
            let source_end = source_char_end(text, offsets[end - 1]);
            spans.push((source_start, source_end));
        }
        spans.sort_unstable();
        spans.dedup();
        spans
    }

    pub fn scan_with_stats(&self, text: &str, stats: &mut ScanStats) -> Vec<Hit> {
        if self.matcher.is_none() {
            return Vec::new();
        }
        let (canon, offsets) = canonicalize(text);
        self.scan_canonical(text, &canon, &offsets, stats)
    }

    /// Scan using a pre-canonicalized stream (`canon`, `offsets`) produced by
    /// `normalize::canonicalize(text)`. Used by `A1_COMBINED` so canonicalization
    /// runs once across both lexical matching and tokenization.
    pub fn scan_canonical(
        &self,
        text: &str,
        canon: &str,
        offsets: &[u32],
        stats: &mut ScanStats,
    ) -> Vec<Hit> {
        let Some(matcher) = &self.matcher else {
            return Vec::new();
        };
        let bytes = canon.as_bytes();
        let raw = matcher.find_all(bytes.as_ref());
        stats.raw_matches = raw.len() as u64;
        let selected = select_leftmost_longest(raw);
        stats.selected = selected.len() as u64;
        let mut hits = Vec::with_capacity(selected.len());
        for m in selected {
            let (start, end) = (m.start as usize, m.end as usize);
            if m.start == m.end || !left_boundary(bytes, start) || !right_boundary(bytes, end) {
                stats.boundary_rejected += 1;
                continue;
            }
            let surface = &self.surfaces[m.pattern as usize];
            let source_start = offsets[start];
            let source_end = source_char_end(text, offsets[end - 1]);
            if surface.needs_capital
                && !text[source_start as usize..]
                    .chars()
                    .next()
                    .is_some_and(char::is_uppercase)
            {
                stats.capital_rejected += 1;
                continue;
            }
            match surface.resolution {
                Resolution::Unique(_) => stats.unique_hits += 1,
                Resolution::Ambiguous(_) => stats.ambiguous_hits += 1,
            }
            if matches!(surface.source, SurfaceSource::Label | SurfaceSource::Alias) {
                stats.explicit_hits += 1;
                let capitalized = text[source_start as usize..]
                    .chars()
                    .next()
                    .is_some_and(char::is_uppercase);
                if capitalized {
                    stats.explicit_capitalized += 1;
                    if surface.resolution.unique().is_some() {
                        stats.explicit_capitalized_unique += 1;
                    }
                }
            }
            hits.push(Hit {
                start: source_start,
                end: source_end,
                resolution: surface.resolution.clone(),
                source: surface.source,
            });
        }
        stats.hits = hits.len() as u64;
        hits
    }
}

fn left_boundary(bytes: &[u8], start: usize) -> bool {
    start == 0 || bytes[start - 1] == b' '
}

/// Distinct entities in the probe's filter: an explicit label/alias surface,
/// capitalized at the source, with a unique resolution.
pub fn distinct_capitalized_unique(text: &str, hits: &[Hit]) -> usize {
    let mut ids = std::collections::BTreeSet::new();
    for hit in hits {
        if !matches!(hit.source, SurfaceSource::Label | SurfaceSource::Alias) {
            continue;
        }
        let capitalized = text[hit.start as usize..]
            .chars()
            .next()
            .is_some_and(char::is_uppercase);
        if let (true, Some(id)) = (capitalized, hit.resolution.unique()) {
            ids.insert(id);
        }
    }
    ids.len()
}

/// A match ends a word when the next canonical byte is a space, the end, a
/// sentence dot, or a possessive (`'s` / trailing `'`) -- never a hyphenated
/// or slashed continuation.
fn right_boundary(bytes: &[u8], end: usize) -> bool {
    match bytes.get(end) {
        None | Some(b' ') => true,
        Some(b'.') => matches!(bytes.get(end + 1), None | Some(b' ')),
        Some(b'\'') => match bytes.get(end + 1) {
            None | Some(b' ') => true,
            Some(b's') => matches!(bytes.get(end + 2), None | Some(b' ') | Some(b'.')),
            _ => false,
        },
        _ => false,
    }
}

/// Short forms people actually use: a character's first or last name, a
/// group's acronym or last word, a place's first word.
fn derived_aliases(normalized_label: &str, kind: EntityKind) -> Vec<String> {
    let tokens = identity_tokens(normalized_label);
    if tokens.len() <= 1 {
        return Vec::new();
    }
    let first = tokens[0];
    let last = tokens[tokens.len() - 1];
    let mut aliases = Vec::new();
    match kind {
        EntityKind::Character | EntityKind::Npc => {
            if last.len() >= 3 {
                aliases.push(last.to_owned());
            }
            if tokens.len() >= 3 {
                aliases.push(format!("{first} {last}"));
            }
            if first.len() >= 3 {
                aliases.push(first.to_owned());
            }
        }
        EntityKind::Faction | EntityKind::Network => {
            let acronym = tokens
                .iter()
                .filter_map(|t| t.chars().next())
                .collect::<String>();
            if (2..=5).contains(&acronym.len()) {
                aliases.push(acronym);
            }
            if last.len() >= 4 {
                aliases.push(last.to_owned());
            }
        }
        EntityKind::Location if first.len() >= 4 => aliases.push(first.to_owned()),
        _ => {}
    }
    aliases.retain(|a| a != normalized_label);
    aliases.sort();
    aliases.dedup();
    aliases
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry(id: u64, label: &str, aliases: &[&str], kind: EntityKind) -> Entry {
        Entry {
            id,
            label: label.into(),
            aliases: aliases.iter().map(|a| (*a).into()).collect(),
            kind,
        }
    }

    fn surfaces(lexicon: &Lexicon, text: &str) -> Vec<(String, Option<u64>)> {
        lexicon
            .scan(text)
            .into_iter()
            .map(|h| {
                (
                    text[h.start as usize..h.end as usize].to_owned(),
                    h.resolution.unique(),
                )
            })
            .collect()
    }

    #[test]
    fn aliases_bind_a_secret_identity_to_one_entity() {
        let lexicon = Lexicon::build(&[
            entry(1, "Ryan", &["Quicksave"], EntityKind::Character),
            entry(2, "Jamie", &["Zanbato"], EntityKind::Character),
        ])
        .unwrap();
        let text = "Quicksave waved. Ryan\u{2019}s grin widened while Zanbato and Jamie argued.";
        assert_eq!(
            surfaces(&lexicon, text),
            [
                ("Quicksave".into(), Some(1)),
                ("Ryan".into(), Some(1)),
                ("Zanbato".into(), Some(2)),
                ("Jamie".into(), Some(2)),
            ]
        );
    }

    #[test]
    fn explicit_surfaces_outrank_derived_short_forms() {
        let lexicon = Lexicon::build(&[
            entry(1, "Jamie", &[], EntityKind::Character),
            entry(2, "Jamie and Ki-jung", &[], EntityKind::Character),
            entry(3, "Enrique Manada", &[], EntityKind::Character),
        ])
        .unwrap();
        assert_eq!(
            surfaces(&lexicon, "Jamie met Manada. Jamie and Ki-jung left."),
            [
                ("Jamie".into(), Some(1)),
                ("Manada".into(), Some(3)),
                ("Jamie and Ki-jung".into(), Some(2)),
            ]
        );
    }

    #[test]
    fn shared_surfaces_stay_ambiguous() {
        let lexicon = Lexicon::build(&[
            entry(7, "Alex Mercer", &[], EntityKind::Character),
            entry(9, "Dana Mercer", &[], EntityKind::Character),
        ])
        .unwrap();
        let hits = lexicon.scan("Mercer shrugged.");
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].resolution, Resolution::Ambiguous(vec![7, 9]));
        assert!(hits[0].resolution.unique().is_none());
    }

    #[test]
    fn matches_whole_words_only() {
        let lexicon = Lexicon::build(&[
            entry(1, "Ryan", &[], EntityKind::Character),
            entry(2, "Jean", &[], EntityKind::Character),
        ])
        .unwrap();
        assert!(surfaces(&lexicon, "Bryant and Ryanair met Jean-Luc.").is_empty());
        assert_eq!(surfaces(&lexicon, "Ask Ryan.").len(), 1);
    }

    #[test]
    fn len_has_no_span_inside_challenge() {
        let lexicon = Lexicon::build(&[entry(1, "Len", &[], EntityKind::Character)]).unwrap();
        assert_eq!(
            surfaces(&lexicon, "The courier accepted the challenge. Len replied."),
            [("Len".into(), Some(1))],
        );
    }

    #[test]
    fn proper_names_need_a_capital_in_the_text() {
        let lexicon = Lexicon::build(&[
            entry(1, "Dad", &[], EntityKind::Character),
            entry(2, "mask", &[], EntityKind::Concept),
        ])
        .unwrap();
        assert_eq!(
            surfaces(
                &lexicon,
                "His dad laughed. Dad nodded behind the Mask and the mask."
            ),
            [
                ("Dad".into(), Some(1)),
                ("Mask".into(), Some(2)),
                ("mask".into(), Some(2)),
            ]
        );
    }

    #[test]
    fn lookup_and_fingerprint_are_deterministic() {
        let a = [
            entry(2, "Jamie", &["Zanbato"], EntityKind::Character),
            entry(1, "Ryan", &["Quicksave"], EntityKind::Character),
        ];
        let mut b = a.clone();
        b.reverse();
        let (x, y) = (Lexicon::build(&a).unwrap(), Lexicon::build(&b).unwrap());
        assert_eq!(x.fingerprint_hex(), y.fingerprint_hex());
        assert_eq!(x.lookup("quicksave's").unwrap().0.unique(), Some(1));
        assert!(x.lookup("nobody").is_none());
        let changed = Lexicon::build(&[entry(1, "Ryan", &[], EntityKind::Character)]).unwrap();
        assert_ne!(changed.fingerprint_hex(), x.fingerprint_hex());
    }

    #[test]
    fn byte_ranges_survive_multibyte_text() {
        let lexicon = Lexicon::build(&[entry(1, "Renesco", &[], EntityKind::Character)]).unwrap();
        let text = "\u{201c}Then you must be Renesco!\u{201d} Ryan said \u{2014} \u{201c}Renesco\u{2019}s bar.\u{201d}";
        let hits = lexicon.scan(text);
        assert_eq!(hits.len(), 2);
        for hit in hits {
            assert_eq!(&text[hit.start as usize..hit.end as usize], "Renesco");
        }
    }
}
