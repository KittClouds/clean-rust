use std::ops::Range;

use memchr::memchr_iter;

const MAX_PASSAGE_BYTES: usize = 2048;
const SNIPPET_CHARS: usize = 168;
const LEADING_CONTEXT_CHARS: usize = 44;

pub(super) struct Passage {
    pub bytes: Range<usize>,
    pub heading: bool,
}

pub(super) struct Passages<'a> {
    text: &'a str,
    cursor: usize,
    fence: Option<(u8, usize)>,
}

impl<'a> Passages<'a> {
    pub fn new(text: &'a str) -> Self {
        Self {
            text,
            cursor: 0,
            fence: None,
        }
    }
}

impl Iterator for Passages<'_> {
    type Item = Passage;

    fn next(&mut self) -> Option<Passage> {
        let remaining = &self.text[self.cursor..];
        self.cursor += remaining.len() - remaining.trim_start().len();
        let start = self.cursor;
        let mut limit = (start + MAX_PASSAGE_BYTES).min(self.text.len());
        while !self.text.is_char_boundary(limit) {
            limit -= 1;
        }
        for line in self.text[start..limit].split_inclusive('\n') {
            let partial = self.cursor + line.len() == limit
                && limit < self.text.len()
                && !line.ends_with('\n');
            if partial {
                if self.cursor == start {
                    self.cursor += split_long_line(line);
                }
                break;
            }
            let trimmed = line.trim();
            if trimmed.is_empty() {
                break;
            }
            let marker = fence_marker(trimmed);
            let heading = self.fence.is_none() && is_heading(trimmed);
            if (heading || marker.is_some()) && self.cursor != start {
                break;
            }

            self.cursor += line.len();
            if heading {
                return trimmed_passage(self.text, start..self.cursor, true);
            }
            if let Some((character, length)) = marker {
                match self.fence {
                    None => self.fence = marker,
                    Some((open, minimum))
                        if character == open
                            && length >= minimum
                            && trimmed[length..].trim().is_empty() =>
                    {
                        self.fence = None;
                    }
                    _ => {}
                }
                break;
            }
        }

        trimmed_passage(self.text, start..self.cursor, false)
    }
}

fn trimmed_passage(text: &str, bytes: Range<usize>, heading: bool) -> Option<Passage> {
    let untrimmed = &text[bytes.clone()];
    let without_indent = untrimmed.trim_start();
    let start = bytes.start + untrimmed.len() - without_indent.len();
    let content = without_indent.trim_end();
    (!content.is_empty()).then_some(Passage {
        bytes: start..start + content.len(),
        heading,
    })
}

fn fence_marker(line: &str) -> Option<(u8, usize)> {
    let first = *line.as_bytes().first()?;
    if first != b'~' && first != 96 {
        return None;
    }
    let length = line.bytes().take_while(|byte| *byte == first).count();
    (length >= 3).then_some((first, length))
}

fn is_heading(line: &str) -> bool {
    let hashes = line.bytes().take_while(|byte| *byte == b'#').count();
    if (1..=6).contains(&hashes) && line.as_bytes().get(hashes) == Some(&b' ') {
        return true;
    }
    chapter_title(line).is_some()
}

pub(super) fn chapter_title(line: &str) -> Option<&str> {
    if !line.get(..8)?.eq_ignore_ascii_case("chapter ") {
        return None;
    }
    let number = line[8..].bytes().take_while(u8::is_ascii_digit).count();
    let (prefix, title) = line.split_at(8 + number);
    if prefix.len() == 8 {
        return None;
    }
    title.strip_prefix(':').map(str::trim)
}

fn split_long_line(line: &str) -> usize {
    let end = line.len();
    // Use the byte search only to choose a nearby whitespace boundary.
    memchr_iter(b' ', &line.as_bytes()[end / 2..end])
        .next_back()
        .map_or(end, |space| end / 2 + space + 1)
}

pub(super) fn tokens(text: &str) -> impl Iterator<Item = (&str, Range<usize>)> {
    let mut remaining = text;
    std::iter::from_fn(move || {
        remaining = remaining.trim_start_matches(|ch: char| !is_word(ch));
        if remaining.is_empty() {
            return None;
        }
        let start = text.len() - remaining.len();
        let end = remaining
            .find(|ch: char| !is_word(ch))
            .unwrap_or(remaining.len());
        let (term, rest) = remaining.split_at(end);
        remaining = rest;
        Some((term, start..start + end))
    })
}

fn is_word(ch: char) -> bool {
    ch.is_alphanumeric() || ch == '_'
}

pub(super) fn shorten(text: &str, chars: usize) -> &str {
    let end = text
        .char_indices()
        .nth(chars)
        .map_or(text.len(), |(offset, _)| offset);
    &text[..end]
}

pub(super) struct Snippet {
    pub text: String,
    pub matched: Option<Range<usize>>,
    pub source_match: Option<Range<usize>>,
}

impl Snippet {
    pub fn new(text: &str, terms: &[String]) -> Self {
        let source_match = match_range(text, terms);
        let anchor = source_match.as_ref().map_or(0, |matched| matched.start);
        let start = text[..anchor]
            .char_indices()
            .rev()
            .nth(LEADING_CONTEXT_CHARS)
            .map_or(0, |(offset, _)| offset);
        let window = shorten(&text[start..], SNIPPET_CHARS);
        let start = start + window.len() - window.trim_start().len();
        let end = (start + window.trim_start().len()).min(text.len());
        let mut excerpt = String::with_capacity(end - start + 6);
        if start != 0 {
            excerpt.push('…');
        }
        let prefix = excerpt.len();
        excerpt.extend(
            text[start..end]
                .chars()
                .map(|ch| if ch.is_whitespace() { ' ' } else { ch }),
        );
        let matched = source_match
            .as_ref()
            .filter(|matched| matched.end <= end)
            .map(|matched| {
                let display_offset = |offset| {
                    prefix
                        + text[start..offset]
                            .chars()
                            .map(|ch| if ch.is_whitespace() { 1 } else { ch.len_utf8() })
                            .sum::<usize>()
                };
                display_offset(matched.start)..display_offset(matched.end)
            });
        if end < text.len() {
            excerpt.push('…');
        }
        Self {
            text: excerpt,
            matched,
            source_match,
        }
    }
}

fn match_range(text: &str, terms: &[String]) -> Option<Range<usize>> {
    let (first, rest) = terms.split_first()?;
    let mut fallback = None;
    let stream = tokens(text);
    for (word, range) in stream {
        if !matches_term(word, first) {
            if fallback.is_none() && rest.iter().any(|term| matches_term(word, term)) {
                fallback = Some(range);
            }
            continue;
        }
        let mut end = range.end;
        let mut following = tokens(&text[range.end..]);
        if rest.iter().all(|term| {
            following.next().is_some_and(|(word, next)| {
                end = range.end + next.end;
                matches_term(word, term)
            })
        }) {
            return Some(range.start..end);
        }
        fallback.get_or_insert(range);
    }
    fallback
}

fn matches_term(word: &str, term: &str) -> bool {
    word.eq_ignore_ascii_case(term)
        || (!word.is_ascii() && word.chars().flat_map(char::to_lowercase).eq(term.chars()))
}
