//! Surface normalization, ported faithfully from the R05 Alex behavioral
//! reference (`phoenix-alex/src/normalize.rs`, SHA-256 recorded in
//! `REFERENCE-INTEGRITY-RECEIPT.json`). Case, typographic apostrophes/dashes
//! and runs of punctuation fold away; every canonical byte keeps its source
//! byte offset. Alex itself remains frozen and unmodified.

const STOP_WORDS: &[&str] = &[
    "mr", "mrs", "ms", "dr", "prof", "sir", "lady", "lord", "king", "queen", "the", "of", "and",
    "a", "an", "to", "in", "on", "for", "at", "by", "is", "it", "as", "be", "was", "are", "been",
    "with", "from", "into", "that", "this", "has", "have", "had", "his", "her", "its", "their",
    "chapter", "section", "profile", "profiles", "summary", "height", "species", "visuals", "vibe",
    "notes",
];

fn is_joiner(ch: char) -> bool {
    matches!(ch, '\'' | '-' | '\u{00B7}' | '.' | '_' | '/' | '#' | '&')
}

fn fold(ch: char) -> char {
    match ch {
        '\u{2019}' | '\u{2018}' => '\'',
        '\u{2013}' | '\u{2014}' => '-',
        _ => ch.to_ascii_lowercase(),
    }
}

fn kept(ch: char) -> bool {
    ch.is_alphanumeric() || is_joiner(ch)
}

/// Lowercased surface with single spaces between kept runs.
pub fn normalize(text: &str) -> String {
    canonicalize(text).0
}

/// Canonical text plus, for each canonical byte, the source byte it came from
/// (and one trailing entry for the end of the source).
pub fn canonicalize(text: &str) -> (String, Vec<u32>) {
    let mut output = String::with_capacity(text.len());
    let mut offsets = Vec::with_capacity(text.len() + 1);
    let mut pending_space = false;
    for (at, ch) in text.char_indices() {
        let mapped = fold(ch);
        if kept(mapped) {
            if pending_space && !output.is_empty() {
                output.push(' ');
                offsets.push(at as u32);
            }
            pending_space = false;
            output.push(mapped);
            offsets.extend(std::iter::repeat_n(at as u32, mapped.len_utf8()));
        } else {
            pending_space = true;
        }
    }
    offsets.push(text.len() as u32);
    (output, offsets)
}

pub fn strip_possessive(token: &str) -> &str {
    token
        .strip_suffix("'s")
        .or_else(|| token.strip_suffix("s'"))
        .unwrap_or(token)
}

pub fn is_stop_word(token: &str) -> bool {
    STOP_WORDS.contains(&strip_possessive(token))
}

/// Tokens of a normalized surface that can carry identity.
pub fn identity_tokens(normalized: &str) -> Vec<&str> {
    normalized
        .split(' ')
        .map(|t| t.trim_matches(|c: char| is_joiner(c) && c != '\''))
        .filter(|t| !t.is_empty() && !is_stop_word(t))
        .collect()
}

/// End byte of the source scalar starting at `start`.
pub fn source_char_end(text: &str, start: u32) -> u32 {
    let at = start as usize;
    at as u32
        + text
            .get(at..)
            .and_then(|rest| rest.chars().next())
            .map_or(0, |c| c.len_utf8()) as u32
}

pub fn starts_upper(text: &str) -> bool {
    text.trim_start_matches(|c: char| !c.is_alphanumeric())
        .chars()
        .next()
        .is_some_and(char::is_uppercase)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn canonical_offsets_point_at_source_bytes() {
        let text = "\u{201c}Hi,\u{201d} said Ryan\u{2019}s  friend.";
        let (canon, offsets) = canonicalize(text);
        assert_eq!(canon, "hi said ryan's friend.");
        let at = canon.find("ryan").unwrap();
        assert_eq!(
            &text[offsets[at] as usize..offsets[at + 4] as usize],
            "Ryan"
        );
        assert_eq!(*offsets.last().unwrap() as usize, text.len());
    }

    #[test]
    fn identity_tokens_drop_honorifics_and_articles() {
        assert_eq!(identity_tokens(&normalize("Dr. Mercer")), ["mercer"]);
        assert_eq!(
            identity_tokens(&normalize("Jamie and Ki-jung")),
            ["jamie", "ki-jung"]
        );
        assert!(identity_tokens(&normalize("The")).is_empty());
    }
}
