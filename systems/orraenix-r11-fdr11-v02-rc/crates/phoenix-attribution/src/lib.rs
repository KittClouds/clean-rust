//! Speaker attribution: which already-known entity owns each quoted utterance.
//!
//! Alex supplies identity; this layer never invents one. Each quote is decided
//! from the narration sentence directly before or after it, in its paragraph:
//!
//! - `Direct`: a tag attached to the quote with a named speaker before the
//!   speech verb ("Ryan said,") or, when the verb opens the clause right
//!   after a quote, after it ("said Ryan").
//! - `ActionBeat`: a sentence that begins with a named speaker and names no
//!   other character. Before a quote it is strong ("Ryan leaned in. “…”");
//!   after a quote it counts only as the whole narration between two quotes,
//!   and never when the subject is thinking or perceiving (a reaction).
//! - `CarryForward`: a quote with no evidence of its own takes its paragraph's
//!   single speaker when the narration between names no other character, and
//!   a quote left open at a paragraph end continues into the next paragraph.
//!
//! A tag whose speaker Alex cannot name ("he said", "the man asked", an
//! ambiguous name) blocks every weaker inference for that quote. More than one
//! candidate is `Ambiguous`; no evidence is `Unresolved`. Callers bind a voice
//! only for resolved speakers; everything else is read by the narrator.

mod quotes;
mod sentences;

use phoenix_alex::{Hit, Lexicon, Resolution};
use phoenix_scene_contract::EntityKind;

pub use quotes::{quote_spans, QuoteSpan};

/// Bumped whenever the rules change, so stored bindings can be invalidated.
pub const ATTRIBUTION_VERSION: u32 = 1;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Attribution {
    Direct(u64),
    ActionBeat(u64),
    CarryForward(u64),
    Ambiguous(Box<[u64]>),
    Unresolved,
}

impl Attribution {
    /// The speaker a voice may be bound to, if any.
    pub fn speaker(&self) -> Option<u64> {
        match self {
            Self::Direct(id) | Self::ActionBeat(id) | Self::CarryForward(id) => Some(*id),
            Self::Ambiguous(_) | Self::Unresolved => None,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Utterance {
    /// Byte range of the quote, including its quotation marks.
    pub start: u32,
    pub end: u32,
    pub attribution: Attribution,
    /// Byte range of the narration that decided a resolved speaker: the tag
    /// or beat sentence, or for a carry the evidence it inherited.
    pub evidence: Option<(u32, u32)>,
}

const SPEECH_VERBS: &[&str] = &[
    "said",
    "says",
    "say",
    "asked",
    "asks",
    "ask",
    "replied",
    "replies",
    "answered",
    "answers",
    "whispered",
    "whispers",
    "shouted",
    "shouts",
    "yelled",
    "yells",
    "muttered",
    "mutters",
    "murmured",
    "murmurs",
    "mumbled",
    "mumbles",
    "called",
    "calls",
    "cried",
    "cries",
    "exclaimed",
    "added",
    "adds",
    "continued",
    "continues",
    "insisted",
    "insists",
    "snapped",
    "snaps",
    "growled",
    "growls",
    "hissed",
    "hisses",
    "told",
    "tells",
    "retorted",
    "repeated",
    "admitted",
    "declared",
    "announced",
    "began",
    "interrupted",
    "protested",
    "grumbled",
    "groaned",
    "sighed",
    "laughed",
    "chuckled",
    "screamed",
    "roared",
    "barked",
    "pleaded",
    "begged",
    "demanded",
    "suggested",
    "explained",
    "warned",
    "promised",
    "joked",
    "teased",
    "stammered",
    "stuttered",
    "breathed",
    "wondered",
    "noted",
    "observed",
    "remarked",
    "responded",
    "addressed",
    "greeted",
    "corrected",
    "concluded",
    "agreed",
    "argued",
    "complained",
    "confessed",
    "mused",
    "quipped",
    "scoffed",
    "sneered",
    "spat",
    "ranted",
    "rasped",
    "snarled",
    "purred",
    "boomed",
    "drawled",
    "lied",
];

/// A mention after one of these describes someone ("the Genius said"); it
/// does not name them, even when the registry has an entity by that word.
const DETERMINERS: &[&str] = &[
    "the", "a", "an", "this", "that", "these", "those", "another", "some", "every", "each", "his",
    "her", "their", "its", "our", "my", "your",
];

/// Capitalized words that open ordinary clauses, never names.
const CLAUSE_OPENERS: &[&str] = &[
    "the", "a", "an", "he", "she", "they", "it", "i", "we", "you", "his", "her", "their", "its",
    "this", "that", "then", "but", "and", "so", "or", "yet", "one", "someone", "everyone",
    "nobody", "somebody", "there", "here", "what", "who", "when", "where", "why", "how", "if",
    "as", "with", "without", "after", "before", "while", "only", "even", "just", "no", "not", "my",
    "your", "our", "all", "both", "each",
];

fn is_speaker_kind(kind: EntityKind) -> bool {
    matches!(
        kind,
        EntityKind::Character | EntityKind::Npc | EntityKind::Creature
    )
}

/// Attributes every quote in `text`, in order.
pub fn attribute(text: &str, lexicon: &Lexicon) -> Vec<Utterance> {
    let hits = lexicon.scan(text);
    let mut out = Vec::new();
    let mut open_speaker: Option<(u64, Option<(u32, u32)>)> = None;
    let mut line_start = 0usize;
    for line in text.split_inclusive('\n') {
        let base = line_start;
        line_start += line.len();
        if line.trim().is_empty() {
            continue;
        }
        let spans = quote_spans(line);
        if spans.is_empty() {
            open_speaker = None;
            continue;
        }
        let paragraph = Paragraph {
            text: line,
            base,
            hits: hits_within(&hits, base, base + line.len()),
            lexicon,
        };
        let absolute = |range: Option<(usize, usize)>| {
            range.map(|(s, e)| ((base + s) as u32, (base + e) as u32))
        };
        let mut decided = paragraph
            .decide(&spans)
            .into_iter()
            .map(|(attribution, evidence)| (attribution, absolute(evidence)))
            .collect::<Vec<_>>();
        if let (Some(first), Some((id, evidence))) = (decided.first_mut(), open_speaker) {
            // The previous paragraph left a quote open and this one reopens
            // it: the same speech continues.
            if first.0 == Attribution::Unresolved && starts_with_quote(line) {
                *first = (Attribution::CarryForward(id), evidence);
            }
        }
        let trailing_open = spans.last().is_some_and(|s| !s.closed);
        open_speaker = if trailing_open {
            decided
                .last()
                .and_then(|(a, e)| a.speaker().map(|id| (id, *e)))
        } else {
            None
        };
        for (span, (attribution, evidence)) in spans.iter().zip(decided) {
            out.push(Utterance {
                start: (base + span.start) as u32,
                end: (base + span.end) as u32,
                attribution,
                evidence,
            });
        }
    }
    out
}

fn starts_with_quote(line: &str) -> bool {
    line.trim_start().starts_with(['\u{201C}', '"'])
}

fn hits_within(hits: &[Hit], start: usize, end: usize) -> &[Hit] {
    let from = hits.partition_point(|h| (h.start as usize) < start);
    let to = hits.partition_point(|h| (h.start as usize) < end);
    &hits[from..to]
}

struct Paragraph<'a> {
    text: &'a str,
    base: usize,
    hits: &'a [Hit],
    lexicon: &'a Lexicon,
}

impl Paragraph<'_> {
    /// One attribution per quote. A quote's own adjacent evidence decides
    /// it; a quote without evidence inherits the paragraph's single speaker
    /// only when the narration between them names no other character.
    fn decide(&self, spans: &[QuoteSpan]) -> Vec<(Attribution, Option<(usize, usize)>)> {
        let n = spans.len();
        // Gap k is the narration before quote k; gap n follows the last quote.
        let gap = |k: usize| {
            let start = if k == 0 { 0 } else { spans[k - 1].end };
            let end = if k == n {
                self.text.len()
            } else {
                spans[k].start
            };
            (start, end.max(start))
        };
        let mut own = Vec::with_capacity(n);
        for k in 0..n {
            let mut evidence = Evidence::default();
            let (from, to) = gap(k);
            if let Some(range) = sentences::last(self.text, from, to) {
                // "Ryan said, “…”" attaches a tag; "Kai sighed. “…”" is a
                // finished sentence, so it can only be a beat.
                let attached = !self.text[range.0..range.1].ends_with(['.', '!', '?']);
                // Between two quotes, a one-clause tag also directly follows
                // the previous quote ("“Run,” said Kai, “now.”").
                let follows_quote = k > 0 && sentences::first(self.text, from, to) == Some(range);
                self.collect(range, attached, follows_quote, true, &mut evidence);
            }
            let (from, to) = gap(k + 1);
            if let Some(range) = sentences::first(self.text, from, to) {
                // A beat after a quote is often the listener reacting. It
                // counts only when it is the whole narration between two
                // quotes ("“A.” Ryan joined his hands. “B.”").
                let sandwich = k + 1 < n && sentences::last(self.text, from, to) == Some(range);
                self.collect(range, true, true, sandwich, &mut evidence);
            }
            own.push(evidence.decide());
        }
        // A tag for a speaker we cannot name ("he said", "Psyshock ranted")
        // means someone else may own this paragraph: only direct tags bind.
        if own.iter().any(|(_, blocked, _)| *blocked) {
            for (attribution, _, evidence) in &mut own {
                if matches!(attribution, Attribution::ActionBeat(_)) {
                    *attribution = Attribution::Unresolved;
                    *evidence = None;
                }
            }
            return own.into_iter().map(|(a, _, e)| (a, e)).collect();
        }
        let mut speakers = own
            .iter()
            .filter_map(|(a, _, _)| a.speaker())
            .collect::<Vec<_>>();
        speakers.sort_unstable();
        speakers.dedup();
        let mut out = own
            .iter()
            .map(|(a, _, e)| (a.clone(), *e))
            .collect::<Vec<_>>();
        let [speaker] = speakers[..] else {
            return out;
        };
        for i in 0..n {
            if out[i].0 != Attribution::Unresolved || own[i].1 {
                continue;
            }
            let nearest = (0..n)
                .filter(|&j| own[j].0.speaker() == Some(speaker))
                .min_by_key(|&j| j.abs_diff(i));
            let Some(j) = nearest else { continue };
            let (lo, hi) = (i.min(j), i.max(j));
            let clean = (lo + 1..=hi).all(|k| {
                let (from, to) = gap(k);
                self.only_speaker_named(from, to, speaker)
            });
            if clean {
                out[i] = (Attribution::CarryForward(speaker), own[j].2);
            }
        }
        out
    }

    /// True when `text[from..to]` names no speaker-capable entity except `speaker`.
    fn only_speaker_named(&self, from: usize, to: usize, speaker: u64) -> bool {
        let (from, to) = ((self.base + from) as u32, (self.base + to) as u32);
        self.hits
            .iter()
            .filter(|h| h.start >= from && h.end <= to)
            .all(|h| match &h.resolution {
                Resolution::Unique(id) => {
                    *id == speaker || !self.lexicon.kind(*id).is_some_and(is_speaker_kind)
                }
                Resolution::Ambiguous(ids) => !ids
                    .iter()
                    .any(|id| self.lexicon.kind(*id).is_some_and(is_speaker_kind)),
            })
    }

    /// Reads one narration sentence (paragraph-relative byte range).
    fn collect(
        &self,
        (start, end): (usize, usize),
        attached: bool,
        after_quote: bool,
        beat_allowed: bool,
        evidence: &mut Evidence,
    ) {
        let Evidence {
            direct,
            beats,
            blocked,
        } = evidence;
        let (abs_start, abs_end) = (self.base + start, self.base + end);
        let hits = self
            .hits
            .iter()
            .filter(|h| h.start as usize >= abs_start && h.end as usize <= abs_end)
            .collect::<Vec<_>>();
        let speaker_hits = hits
            .iter()
            .copied()
            .filter(|h| match &h.resolution {
                Resolution::Unique(id) => self.lexicon.kind(*id).is_some_and(is_speaker_kind),
                Resolution::Ambiguous(ids) => ids
                    .iter()
                    .any(|id| self.lexicon.kind(*id).is_some_and(is_speaker_kind)),
            })
            .collect::<Vec<_>>();
        let words = sentences::words(self.text, start, end);
        // Direct: speech verb with the speaker right before or right after.
        for (i, word) in words.iter().enumerate() {
            if !attached || !SPEECH_VERBS.contains(&word.lower.as_str()) {
                continue;
            }
            let before = i.checked_sub(1).and_then(|j| {
                // Allow one adverb between subject and verb ("Ryan quickly said").
                self.speaker_ending_at(&speaker_hits, &words, j)
                    .or_else(|| {
                        (words[j].lower.ends_with("ly"))
                            .then(|| j.checked_sub(1))
                            .flatten()
                            .and_then(|k| self.speaker_ending_at(&speaker_hits, &words, k))
                    })
            });
            // "“…,” said Ryan": inverted only when the verb opens the clause
            // right after the quote, never "…asked Ryan" mid-clause.
            let inverted = after_quote && i == 0;
            let found = before.or_else(|| {
                words
                    .get(i + 1)
                    .filter(|_| inverted)
                    .and_then(|w| self.speaker_starting_at(&speaker_hits, w.start))
            });
            match found {
                Some(Some(id)) => direct.push((id, (start, end))),
                // Named but ambiguous: the verb has a speaker we cannot name.
                Some(None) => *blocked = true,
                // "he said", "the glass manipulator asked": the tag names a
                // speaker Alex does not know, so nothing nearby is proof.
                None => *blocked = true,
            }
        }
        // "“…,” Psyshock ranted": a capitalized name Alex does not know,
        // opening the clause after a quote, followed by a verb.
        if attached && after_quote {
            if let [first, second, ..] = words.as_slice() {
                let capitalized = self.text[first.start..]
                    .chars()
                    .next()
                    .is_some_and(char::is_uppercase);
                let known = hits
                    .iter()
                    .any(|h| h.start as usize == self.base + first.start);
                let verb =
                    SPEECH_VERBS.contains(&second.lower.as_str()) || second.lower.ends_with("ed");
                if capitalized && !known && verb && !CLAUSE_OPENERS.contains(&first.lower.as_str())
                {
                    *blocked = true;
                }
            }
        }
        // Action beat: the sentence opens with exactly one named speaker.
        if let Some(first) = words.first().filter(|_| beat_allowed) {
            if speaker_hits.len() == 1 {
                if let Some(Some(id)) = self.speaker_starting_at(&speaker_hits, first.start) {
                    let subject_end = speaker_hits[0].end as usize;
                    // After a quote, "Ryan never heard of that" is usually the
                    // listener's reaction, not the speaker's beat.
                    let reacting = after_quote
                        && words
                            .iter()
                            .skip_while(|w| self.base + w.start < subject_end)
                            .take(3)
                            .any(|w| COGNITION_VERBS.contains(&w.lower.as_str()));
                    if !reacting && !possessive_after(self.text, subject_end - self.base) {
                        beats.push((id, (start, end)));
                    }
                }
            }
        }
    }

    fn speaker_ending_at(
        &self,
        hits: &[&Hit],
        words: &[sentences::Word],
        j: usize,
    ) -> Option<Option<u64>> {
        let end = (self.base + words[j].end) as u32;
        hits.iter()
            .find(|h| h.end == end)
            .map(|h| self.unique_speaker(h))
    }

    fn speaker_starting_at(&self, hits: &[&Hit], start: usize) -> Option<Option<u64>> {
        let start = (self.base + start) as u32;
        hits.iter()
            .find(|h| h.start == start)
            .map(|h| self.unique_speaker(h))
    }

    fn unique_speaker(&self, hit: &Hit) -> Option<u64> {
        // Only whitespace may separate the determiner from the mention.
        let before = self.text[..hit.start as usize - self.base].trim_end();
        let described = before.ends_with(char::is_alphanumeric)
            && before
                .rsplit(|c: char| !c.is_alphanumeric())
                .next()
                .is_some_and(|w| DETERMINERS.contains(&w.to_lowercase().as_str()));
        if described {
            return None;
        }
        hit.resolution
            .unique()
            .filter(|id| self.lexicon.kind(*id).is_some_and(is_speaker_kind))
    }
}

#[derive(Default)]
struct Evidence {
    direct: Vec<(u64, (usize, usize))>,
    beats: Vec<(u64, (usize, usize))>,
    /// A tag names a speaker we cannot identify ("he said", an ambiguous name).
    blocked: bool,
}

impl Evidence {
    /// The quote's own attribution, and whether it may not inherit one.
    /// The quote's own attribution, whether it may not inherit one, and the
    /// narration range that decided it.
    fn decide(self) -> (Attribution, bool, Option<(usize, usize)>) {
        let ids = |records: &[(u64, (usize, usize))]| {
            let mut ids = records.iter().map(|(id, _)| *id).collect::<Vec<_>>();
            ids.sort_unstable();
            ids.dedup();
            ids
        };
        let (direct, beats) = (ids(&self.direct), ids(&self.beats));
        let range = |records: &[(u64, (usize, usize))], id: u64| {
            records.iter().find(|(i, _)| *i == id).map(|(_, r)| *r)
        };
        let (attribution, evidence) = match (direct.as_slice(), beats.as_slice()) {
            ([id], _) => (Attribution::Direct(*id), range(&self.direct, *id)),
            ([_, _, ..], _) => (Attribution::Ambiguous(direct.into_boxed_slice()), None),
            ([], _) if self.blocked => (Attribution::Unresolved, None),
            ([], [id]) => (Attribution::ActionBeat(*id), range(&self.beats, *id)),
            ([], [_, _, ..]) => (Attribution::Ambiguous(beats.into_boxed_slice()), None),
            ([], []) => (Attribution::Unresolved, None),
        };
        (attribution, self.blocked, evidence)
    }
}

const COGNITION_VERBS: &[&str] = &[
    "heard",
    "thought",
    "wondered",
    "knew",
    "realized",
    "realised",
    "noticed",
    "felt",
    "saw",
    "remembered",
    "suspected",
    "doubted",
    "guessed",
    "understood",
    "recognized",
    "recognised",
    "considered",
    "hoped",
    "feared",
    "figured",
    "imagined",
    "supposed",
    "assumed",
    "believed",
    "decided",
    "forgot",
    "learned",
    "listened",
    "watched",
];

fn possessive_after(text: &str, at: usize) -> bool {
    text[at..].starts_with("'s") || text[at..].starts_with("\u{2019}s")
}

#[cfg(test)]
mod tests;
