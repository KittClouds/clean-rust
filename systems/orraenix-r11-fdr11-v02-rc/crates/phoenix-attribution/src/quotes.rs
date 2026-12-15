//! Quote spans inside one paragraph. Curly quotes pair by direction; straight
//! quotes toggle. A quote still open at the end of the paragraph runs to its
//! end and is marked unclosed (multi-paragraph speech).

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct QuoteSpan {
    /// Byte range within the paragraph, including the quotation marks.
    pub start: usize,
    pub end: usize,
    pub closed: bool,
}

const OPEN: char = '\u{201C}';
const CLOSE: char = '\u{201D}';

pub fn quote_spans(paragraph: &str) -> Vec<QuoteSpan> {
    let content_end = paragraph.trim_end_matches(['\n', '\r']).len();
    let mut spans = Vec::new();
    let mut open: Option<usize> = None;
    for (at, ch) in paragraph[..content_end].char_indices() {
        match (ch, open) {
            (OPEN, Some(start)) => {
                // A new opening mark while one is open: the earlier quote was
                // never closed; end it here rather than swallow the next one.
                spans.push(QuoteSpan {
                    start,
                    end: at,
                    closed: false,
                });
                open = Some(at);
            }
            (OPEN, None) | ('"', None) => open = Some(at),
            (CLOSE, Some(start)) | ('"', Some(start)) => {
                spans.push(QuoteSpan {
                    start,
                    end: at + ch.len_utf8(),
                    closed: true,
                });
                open = None;
            }
            _ => {}
        }
    }
    if let Some(start) = open {
        spans.push(QuoteSpan {
            start,
            end: content_end,
            closed: false,
        });
    }
    spans.retain(|s| s.end > s.start + 1);
    spans
}
