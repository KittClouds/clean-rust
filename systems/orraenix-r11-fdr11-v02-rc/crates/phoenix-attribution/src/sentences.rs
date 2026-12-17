//! Narration sentences and words, by byte range within a paragraph.

const ABBREVIATIONS: &[&str] = &[
    "mr", "mrs", "ms", "dr", "prof", "st", "sr", "jr", "vs", "etc",
];

/// Sentence end positions (exclusive) inside `text[from..to]`.
fn boundaries(text: &str, from: usize, to: usize) -> Vec<usize> {
    let slice = &text[from..to];
    let mut out = Vec::new();
    let mut chars = slice.char_indices().peekable();
    while let Some((at, ch)) = chars.next() {
        if !matches!(ch, '.' | '!' | '?') {
            continue;
        }
        let next = chars.peek().map(|(_, c)| *c);
        if !next.is_none_or(char::is_whitespace) {
            continue;
        }
        if ch == '.' {
            let word = slice[..at]
                .rsplit(|c: char| !c.is_alphanumeric())
                .next()
                .unwrap_or("")
                .to_ascii_lowercase();
            if ABBREVIATIONS.contains(&word.as_str()) {
                continue;
            }
        }
        out.push(from + at + ch.len_utf8());
    }
    out
}

fn trimmed(text: &str, start: usize, end: usize) -> Option<(usize, usize)> {
    let slice = &text[start..end];
    let lead = slice.len() - slice.trim_start().len();
    let s = start + lead;
    let e = start + slice.trim_end().len();
    (s < e && text[s..e].chars().any(char::is_alphanumeric)).then_some((s, e))
}

/// The last sentence of the narration `text[from..to]`.
pub fn last(text: &str, from: usize, to: usize) -> Option<(usize, usize)> {
    let ends = boundaries(text, from, to);
    let start = ends
        .iter()
        .rev()
        .find(|&&e| text[e..to].chars().any(char::is_alphanumeric))
        .copied()
        .unwrap_or(from);
    trimmed(text, start, to)
}

/// The first sentence of the narration `text[from..to]`.
pub fn first(text: &str, from: usize, to: usize) -> Option<(usize, usize)> {
    let end = boundaries(text, from, to)
        .into_iter()
        .find(|&e| text[from..e].chars().any(char::is_alphanumeric))
        .unwrap_or(to);
    trimmed(text, from, end)
}

pub struct Word {
    pub start: usize,
    pub end: usize,
    pub lower: String,
}

/// Words (letters, digits, inner apostrophes and hyphens) in `text[from..to]`.
pub fn words(text: &str, from: usize, to: usize) -> Vec<Word> {
    let slice = &text[from..to];
    let mut out = Vec::new();
    let mut start = None;
    let inner = |c: char| c.is_alphanumeric() || matches!(c, '\'' | '\u{2019}' | '-');
    for (at, ch) in slice.char_indices() {
        match (inner(ch), start) {
            (true, None) if ch.is_alphanumeric() => start = Some(at),
            (false, Some(s)) => {
                push(&mut out, slice, from, s, at);
                start = None;
            }
            _ => {}
        }
    }
    if let Some(s) = start {
        push(&mut out, slice, from, s, slice.len());
    }
    out
}

fn push(out: &mut Vec<Word>, slice: &str, from: usize, s: usize, e: usize) {
    let word = slice[s..e].trim_end_matches(['\'', '\u{2019}', '-']);
    let e = s + word.len();
    let lower = word.to_lowercase();
    let lower = lower
        .strip_suffix("'s")
        .or_else(|| lower.strip_suffix("\u{2019}s"))
        .unwrap_or(&lower)
        .to_owned();
    out.push(Word {
        start: from + s,
        end: from + e,
        lower,
    });
}
