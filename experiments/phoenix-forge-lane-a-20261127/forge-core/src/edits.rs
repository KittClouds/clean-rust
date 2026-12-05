//! Deterministic synthetic revision builders for qualification.
//!
//! They operate on any revision's chapter regions; edits reuse only text
//! already present in the source (Enoch-only corpus rule).

use crate::revision::Revision;
use crate::structure::RegionKind;
use anyhow::{ensure, Context, Result};

pub struct Edits<'a> {
    s: &'a str,
    rev: &'a Revision,
    ch: Vec<usize>,
    nl: &'static str,
}

impl<'a> Edits<'a> {
    pub fn new(rev: &'a Revision) -> Self {
        let s: &str = &rev.source;
        Self {
            s,
            rev,
            ch: rev
                .regions
                .iter()
                .enumerate()
                .filter(|(_, r)| r.kind == RegionKind::ChapterBody)
                .map(|(i, _)| i)
                .collect(),
            nl: if s.contains("\r\n") { "\r\n" } else { "\n" },
        }
    }

    pub fn chapters(&self) -> usize {
        self.ch.len()
    }

    /// Region ordinal of chapter `c`.
    pub fn ordinal(&self, c: usize) -> usize {
        self.ch[c]
    }

    fn region(&self, c: usize) -> (usize, usize, usize) {
        let r = &self.rev.regions[self.ch[c]];
        (r.heading_start.expect("chapter heading"), r.start, r.end)
    }

    fn block(&self, c: usize) -> (usize, usize) {
        let (h, _, e) = self.region(c);
        (h, e)
    }

    fn middle_line_start(&self, c: usize) -> Result<usize> {
        let (_, start, end) = self.region(c);
        let starts: Vec<usize> = self.s[start..end]
            .match_indices('\n')
            .map(|(i, _)| start + i + 1)
            .filter(|&p| p < end)
            .collect();
        ensure!(!starts.is_empty(), "chapter has a single line");
        Ok(starts[starts.len() / 2])
    }

    pub fn substitute_char(&self, c: usize) -> Result<String> {
        let (_, start, end) = self.region(c);
        let b = self.s.as_bytes();
        let mid = start + (end - start) / 2;
        let at = (mid..end - 1)
            .find(|&i| b[i] == b'e' && b[i - 1].is_ascii_alphabetic() && b[i + 1].is_ascii_alphabetic())
            .context("no substitutable letter")?;
        Ok(format!("{}a{}", &self.s[..at], &self.s[at + 1..]))
    }

    pub fn insert_line(&self, c: usize) -> Result<String> {
        let (_, start, _) = self.region(c);
        let at = self.middle_line_start(c)?;
        let first_end = self.s[start..].find('\n').context("no line end")? + start + 1;
        Ok(format!("{}{}{}", &self.s[..at], &self.s[start..first_end], &self.s[at..]))
    }

    /// New chapter built from the second half of chapter `a` and first half of `b`.
    pub fn insert_new_chapter(&self, before: usize, a: usize, b: usize) -> Result<String> {
        let (_, _, ea) = self.region(a);
        let (_, sb, _) = self.region(b);
        let (ha, hb) = (self.middle_line_start(a)?, self.middle_line_start(b)?);
        let (h, _, _) = self.region(before);
        Ok(format!("{}Chapter 1{}{}{}{}", &self.s[..h], self.nl, &self.s[ha..ea], &self.s[sb..hb], &self.s[h..]))
    }

    pub fn insert_duplicate_chapter(&self, c: usize, before: usize) -> String {
        let (bh, be) = self.block(c);
        let (h, _, _) = self.region(before);
        format!("{}{}{}", &self.s[..h], &self.s[bh..be], &self.s[h..])
    }

    pub fn delete_chapter(&self, c: usize) -> String {
        let (bh, be) = self.block(c);
        format!("{}{}", &self.s[..bh], &self.s[be..])
    }

    /// Moves chapter `c` to just after chapter `after` (`after` > `c`).
    pub fn move_chapter(&self, c: usize, after: usize) -> String {
        let (bh, be) = self.block(c);
        let (_, ae) = self.block(after);
        assert!(ae > be);
        format!("{}{}{}{}", &self.s[..bh], &self.s[be..ae], &self.s[bh..be], &self.s[ae..])
    }

    pub fn split_chapter(&self, c: usize) -> Result<String> {
        let at = self.middle_line_start(c)?;
        Ok(format!("{}Chapter 99{}{}", &self.s[..at], self.nl, &self.s[at..]))
    }

    /// Removes chapter `c`'s heading so its body joins the previous chapter.
    pub fn merge_into_previous(&self, c: usize) -> Result<String> {
        ensure!(c > 0, "first chapter has no predecessor");
        let prev = &self.rev.regions[self.ch[c] - 1];
        let (h, body, _) = self.region(c);
        ensure!(prev.end == h, "predecessor is not a contiguous chapter body");
        Ok(format!("{}{}", &self.s[..h], &self.s[body..]))
    }

    /// First chapter index ≥ `from` whose predecessor region is a contiguous chapter.
    pub fn mergeable_from(&self, from: usize) -> Option<usize> {
        (from.max(1)..self.ch.len()).find(|&c| {
            let prev = &self.rev.regions[self.ch[c] - 1];
            prev.kind == RegionKind::ChapterBody && Some(prev.end) == self.rev.regions[self.ch[c]].heading_start
        })
    }

    /// Chapters whose content occurs more than once.
    pub fn duplicated_chapters(&self) -> Vec<usize> {
        (0..self.ch.len())
            .filter(|&c| {
                let sha = self.rev.regions[self.ch[c]].content_sha256;
                self.ch.iter().filter(|&&o| self.rev.regions[o].content_sha256 == sha).count() > 1
            })
            .collect()
    }

    /// Removes every copy of duplicated chapter content and reinserts a single
    /// copy before chapter `before` (no neighbour evidence survives).
    pub fn relocate_duplicates(&self, before: usize) -> Result<String> {
        let dups = self.duplicated_chapters();
        ensure!(dups.len() >= 2, "no duplicated chapter content");
        ensure!(!dups.contains(&before) && before > 0, "relocation target must be a distinct chapter");
        let (bh, be) = self.block(dups[0]);
        let copy = &self.s[bh..be];
        let (target, _, _) = self.region(before);
        let mut out = String::with_capacity(self.s.len());
        let mut cursor = 0;
        let mut cuts: Vec<(usize, usize)> = dups.iter().map(|&c| self.block(c)).collect();
        cuts.sort_unstable();
        let mut inserted = false;
        for (start, end) in cuts {
            if !inserted && target <= start {
                out.push_str(&self.s[cursor..target]);
                out.push_str(copy);
                cursor = target;
                inserted = true;
            }
            out.push_str(&self.s[cursor..start]);
            cursor = end;
        }
        if !inserted {
            out.push_str(&self.s[cursor..target.max(cursor)]);
            out.push_str(copy);
            cursor = target.max(cursor);
        }
        out.push_str(&self.s[cursor..]);
        Ok(out)
    }
}
