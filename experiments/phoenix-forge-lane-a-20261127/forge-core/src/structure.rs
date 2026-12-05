//! Edit-tolerant structural segmentation.
//!
//! Regions are the unit of incremental work. A region is the preamble (text
//! before the first book heading) or one chapter body (the bytes after a
//! chapter heading line up to the next book/chapter heading or end of text).
//! Heading lines themselves are structural markers, not region content.
//!
//! Unlike the frozen Enoch reference parser, numbering contiguity and fixed
//! counts are not required, so inserted, deleted, moved, split, and merged
//! chapters segment cleanly. On the pristine source the output must equal the
//! reference parser's 26 content regions (checked by the FIC-01 runner).

use anyhow::{ensure, Result};

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u8)]
pub enum RegionKind {
    Preamble = 0,
    ChapterBody = 3,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct RegionSpan {
    pub start: usize,
    pub end: usize,
    pub kind: RegionKind,
    /// Byte offset of the heading line that opens this region, if any.
    pub heading_start: Option<usize>,
}

#[derive(Clone, Debug, Default)]
pub struct Segmentation {
    pub regions: Vec<RegionSpan>,
    pub book_headings: usize,
    pub chapter_headings: usize,
    /// Chapter headings followed immediately by another heading or EOF.
    pub empty_chapter_bodies: usize,
}

pub const SEGMENTATION_ID: &str = "forge.structure.book-chapter-lines/v1";

pub fn segment(source: &str) -> Result<Segmentation> {
    let mut out = Segmentation::default();
    let mut open: Option<(usize, usize)> = None; // (heading_start, body_start)
    let mut first_book: Option<usize> = None;
    let mut offset = 0usize;
    let close = |open: &mut Option<(usize, usize)>, end: usize, out: &mut Segmentation| {
        if let Some((heading_start, body_start)) = open.take() {
            if end > body_start {
                out.regions.push(RegionSpan {
                    start: body_start,
                    end,
                    kind: RegionKind::ChapterBody,
                    heading_start: Some(heading_start),
                });
            } else {
                out.empty_chapter_bodies += 1;
            }
        }
    };
    for raw in source.split_inclusive('\n') {
        let line = trim_line_ending(raw);
        let after = offset + raw.len();
        if is_book_heading(line) {
            close(&mut open, offset, &mut out);
            out.book_headings += 1;
            first_book.get_or_insert(offset);
        } else if is_chapter_heading(line) {
            close(&mut open, offset, &mut out);
            out.chapter_headings += 1;
            open = Some((offset, after));
        }
        offset = after;
    }
    close(&mut open, source.len(), &mut out);
    // Preamble: everything before the first book heading (or first chapter
    // heading when a revision has no book headings).
    let first_structural = first_book.or_else(|| out.regions.first().and_then(|r| r.heading_start));
    if let Some(boundary) = first_structural {
        if boundary > 0 {
            out.regions.insert(
                0,
                RegionSpan {
                    start: 0,
                    end: boundary,
                    kind: RegionKind::Preamble,
                    heading_start: None,
                },
            );
        }
    } else if !source.is_empty() {
        out.regions.push(RegionSpan {
            start: 0,
            end: source.len(),
            kind: RegionKind::Preamble,
            heading_start: None,
        });
    }
    for pair in out.regions.windows(2) {
        ensure!(pair[0].end <= pair[1].start, "regions overlap or are out of order");
    }
    for region in &out.regions {
        ensure!(
            source.get(region.start..region.end).is_some(),
            "region is not on UTF-8 boundaries"
        );
    }
    Ok(out)
}

pub fn is_book_heading(line: &str) -> bool {
    let Some(rest) = line.trim().strip_prefix("Book ") else {
        return false;
    };
    let Some((number, title)) = rest.split_once(':') else {
        return false;
    };
    !title.trim().is_empty() && number.trim().parse::<u32>().is_ok()
}

pub fn is_chapter_heading(line: &str) -> bool {
    line.trim()
        .strip_prefix("Chapter ")
        .is_some_and(|n| n.parse::<u32>().is_ok())
}

fn trim_line_ending(raw: &str) -> &str {
    let without_lf = raw.strip_suffix('\n').unwrap_or(raw);
    without_lf.strip_suffix('\r').unwrap_or(without_lf)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn segments_without_numbering_constraints() {
        let s = "Intro\nBook 1: A\nChapter 1\nOne.\nChapter 7\nSeven.\nBook 3: C\nChapter 1\nTail.";
        let seg = segment(s).unwrap();
        let bodies: Vec<&str> = seg.regions.iter().map(|r| &s[r.start..r.end]).collect();
        assert_eq!(bodies, vec!["Intro\n", "One.\n", "Seven.\n", "Tail."]);
        assert_eq!(seg.regions[0].kind, RegionKind::Preamble);
    }

    #[test]
    fn empty_bodies_are_counted_not_emitted() {
        let s = "Book 1: A\nChapter 1\nChapter 2\nText\n";
        let seg = segment(s).unwrap();
        assert_eq!(seg.empty_chapter_bodies, 1);
        assert_eq!(seg.regions.len(), 1);
    }

    #[test]
    fn prose_mentioning_chapter_is_content() {
        let s = "Book 1: A\nChapter 1\nThe chapter 11 discussion.\n";
        let seg = segment(s).unwrap();
        assert_eq!(seg.regions.len(), 1);
        assert!(s[seg.regions[0].start..seg.regions[0].end].contains("chapter 11"));
    }
}
