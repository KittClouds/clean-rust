//! Alex: the registry lexicon. It binds text to entities the registry already
//! knows — labels, user aliases and derived short forms — and nothing else.
//!
//! Alex never guesses. A surface that belongs to more than one entity at the
//! same authority is reported as ambiguous; callers that need an identity
//! (highlights, speaker bindings) must skip ambiguous hits. Explicit surfaces
//! (label or user alias) outrank derived ones, so a user alias always wins
//! over another entity's generated short form. The same entries always build
//! the same lexicon and the same fingerprint.

mod normalize;

use aho_corasick::{AhoCorasick, AhoCorasickBuilder, MatchKind};
use phoenix_scene_contract::EntityKind;
use std::collections::BTreeMap;

pub use normalize::{canonicalize, identity_tokens, normalize, strip_possessive};

pub const MAX_ENTRIES: usize = 100_000;
pub const MAX_ALIASES: usize = 64;
const MAX_SURFACE_BYTES: usize = 512;
const MAX_SURFACE_TOKENS: usize = 6;

/// One registry entity as Alex sees it.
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

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Resolution {
    Unique(u64),
    /// Sorted, deduplicated entity ids sharing the surface at equal authority.
    Ambiguous(Box<[u64]>),
}

impl Resolution {
    pub fn unique(&self) -> Option<u64> {
        match self {
            Self::Unique(id) => Some(*id),
            Self::Ambiguous(_) => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Hit {
    /// Byte range in the scanned text.
    pub start: u32,
    pub end: u32,
    pub resolution: Resolution,
    pub source: SurfaceSource,
}

#[derive(Debug)]
pub enum AlexError {
    TooManyEntries,
    InvalidEntry(u64),
    Matcher(String),
}

impl std::fmt::Display for AlexError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            Self::TooManyEntries => write!(f, "lexicon entry limit exceeded"),
            Self::InvalidEntry(id) => write!(f, "invalid lexicon entry {id}"),
            Self::Matcher(e) => write!(f, "lexicon matcher: {e}"),
        }
    }
}

impl std::error::Error for AlexError {}

struct Surface {
    resolution: Resolution,
    source: SurfaceSource,
    /// Proper-name surfaces only match text that starts with a capital, so
    /// "dad" in running prose does not bind the character "Dad".
    needs_capital: bool,
}

pub struct Lexicon {
    patterns: Vec<String>,
    surfaces: Vec<Surface>,
    by_surface: BTreeMap<String, usize>,
    matcher: Option<AhoCorasick>,
    fingerprint: [u8; 32],
    entries: usize,
    kinds: BTreeMap<u64, EntityKind>,
}

impl Lexicon {
    pub fn build(entries: &[Entry]) -> Result<Self, AlexError> {
        if entries.len() > MAX_ENTRIES {
            return Err(AlexError::TooManyEntries);
        }
        let mut ordered = entries.iter().collect::<Vec<_>>();
        ordered.sort_unstable_by_key(|e| e.id);
        let mut hasher = blake3::Hasher::new();
        hasher.update(b"phoenix.alex.lexicon/v1\0");
        // surface -> best source -> ids at that source
        let mut table: BTreeMap<String, (SurfaceSource, Vec<u64>, bool)> = BTreeMap::new();
        let mut kinds = BTreeMap::new();
        for entry in &ordered {
            if entry.id == 0
                || entry.label.trim().is_empty()
                || entry.label.len() > MAX_SURFACE_BYTES
                || entry.aliases.len() > MAX_ALIASES
                || entry.aliases.iter().any(|a| a.len() > MAX_SURFACE_BYTES)
            {
                return Err(AlexError::InvalidEntry(entry.id));
            }
            if kinds.insert(entry.id, entry.kind).is_some() {
                return Err(AlexError::InvalidEntry(entry.id));
            }
            hasher.update(&entry.id.to_le_bytes());
            hasher.update(&[entry.kind as u8]);
            for text in std::iter::once(&entry.label).chain(&entry.aliases) {
                hasher.update(&(text.len() as u32).to_le_bytes());
                hasher.update(text.as_bytes());
            }
            let proper = proper_name(entry.kind);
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
                Resolution::Ambiguous(ids.into_boxed_slice())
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
            Some(
                AhoCorasickBuilder::new()
                    .match_kind(MatchKind::LeftmostLongest)
                    .build(&patterns)
                    .map_err(|e| AlexError::Matcher(e.to_string()))?,
            )
        };
        Ok(Self {
            patterns,
            surfaces,
            by_surface,
            matcher,
            fingerprint: *hasher.finalize().as_bytes(),
            entries: ordered.len(),
            kinds,
        })
    }

    /// Identity of the entries this lexicon was built from.
    pub fn fingerprint(&self) -> [u8; 32] {
        self.fingerprint
    }

    pub fn kind(&self, id: u64) -> Option<EntityKind> {
        self.kinds.get(&id).copied()
    }

    pub fn entry_count(&self) -> usize {
        self.entries
    }

    pub fn surface_count(&self) -> usize {
        self.patterns.len()
    }

    /// Resolves a typed surface (e.g. an alias being entered) without scanning.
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
        let Some(matcher) = &self.matcher else {
            return Vec::new();
        };
        let (canon, offsets) = canonicalize(text);
        let bytes = canon.as_bytes();
        let mut hits = Vec::new();
        for m in matcher.find_iter(&canon) {
            let (start, end) = (m.start(), m.end());
            if !left_boundary(bytes, start) || !right_boundary(bytes, end) {
                continue;
            }
            let surface = &self.surfaces[m.pattern().as_usize()];
            let source_start = offsets[start];
            // End of the last matched canonical char in the source text.
            let source_end = source_char_end(text, offsets[end - 1]);
            if surface.needs_capital
                && !text[source_start as usize..]
                    .chars()
                    .next()
                    .is_some_and(char::is_uppercase)
            {
                continue;
            }
            hits.push(Hit {
                start: source_start,
                end: source_end,
                resolution: surface.resolution.clone(),
                source: surface.source,
            });
        }
        hits
    }
}

fn proper_name(kind: EntityKind) -> bool {
    matches!(
        kind,
        EntityKind::Character
            | EntityKind::Npc
            | EntityKind::Location
            | EntityKind::Faction
            | EntityKind::Network
            | EntityKind::Creature
    )
}

fn starts_upper(text: &str) -> bool {
    text.trim_start_matches(|c: char| !c.is_alphanumeric())
        .chars()
        .next()
        .is_some_and(char::is_uppercase)
}

fn left_boundary(bytes: &[u8], start: usize) -> bool {
    start == 0 || bytes[start - 1] == b' '
}

/// A match ends a word when the next canonical byte is a space, the end, a
/// sentence dot, or a possessive (`'s` / trailing `'`) — never a hyphenated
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

fn source_char_end(text: &str, start: u32) -> u32 {
    let at = start as usize;
    at as u32 + text[at..].chars().next().map_or(0, char::len_utf8) as u32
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
mod tests;
