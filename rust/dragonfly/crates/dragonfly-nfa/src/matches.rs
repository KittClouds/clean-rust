//! Caller-owned match output: candidate evidence with intervals and captures.

use crate::pattern::RuleId;

/// A captured token span with its source byte interval.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct CaptureSpan {
    /// First captured token index (inclusive).
    pub token_start: u32,
    /// Token index after the last captured token (exclusive).
    pub token_end: u32,
    /// Source byte start.
    pub byte_start: u32,
    /// Source byte end.
    pub byte_end: u32,
}

/// Which scan limit stopped recognition early.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Limit {
    /// Too many active configurations at one position.
    ActiveConfigurations,
    /// Too many instruction dispatches in the scan.
    Work,
    /// Too many materialized matches.
    Matches,
}

/// Completeness of a scan.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    /// Every region was fully explored.
    Complete,
    /// Recognition stopped at a limit; the matches held are a strict subset.
    Incomplete(Limit),
}

#[derive(Clone, Copy, Debug)]
pub(crate) struct Record {
    pub(crate) rule: RuleId,
    pub(crate) region: u32,
    pub(crate) token_start: u32,
    pub(crate) token_end: u32,
    pub(crate) byte_start: u32,
    pub(crate) byte_end: u32,
    pub(crate) cap_offset: u32,
    pub(crate) cap_len: u32,
}

/// Caller-owned match buffer. Reuse it across scans to avoid allocation.
#[derive(Debug)]
pub struct Matches {
    pub(crate) records: Vec<Record>,
    pub(crate) spans: Vec<Option<CaptureSpan>>,
    pub(crate) status: Status,
    pub(crate) normalization: u32,
    pub(crate) generation: u64,
}

/// A borrowed view of one match.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MatchView<'a> {
    /// Rule identifier.
    pub rule: RuleId,
    /// Region index in the prepared input.
    pub region: u32,
    /// First token index (inclusive).
    pub token_start: u32,
    /// Token index after the last token (exclusive).
    pub token_end: u32,
    /// Source byte start of the first token.
    pub byte_start: u32,
    /// Source byte end of the last token.
    pub byte_end: u32,
    /// One entry per capture slot of the rule; `None` when unset.
    pub captures: &'a [Option<CaptureSpan>],
}

impl Matches {
    /// Creates an empty buffer.
    pub fn new() -> Self {
        Self {
            records: Vec::new(),
            spans: Vec::new(),
            status: Status::Complete,
            normalization: 0,
            generation: 0,
        }
    }

    /// Clears results and keeps capacity.
    pub(crate) fn clear(&mut self) {
        self.records.clear();
        self.spans.clear();
        self.status = Status::Complete;
    }

    /// Sets the final status and sorts matches into the contract order:
    /// token start, token end, rule identifier, then captures.
    pub(crate) fn finish(&mut self, status: Status) {
        self.status = status;
        let Matches { records, spans, .. } = self;
        records.sort_unstable_by(|a, b| {
            (a.token_start, a.token_end, a.rule)
                .cmp(&(b.token_start, b.token_end, b.rule))
                .then_with(|| {
                    let left = &spans[a.cap_offset as usize..(a.cap_offset + a.cap_len) as usize];
                    let right = &spans[b.cap_offset as usize..(b.cap_offset + b.cap_len) as usize];
                    left.cmp(right)
                })
        });
    }

    /// Number of matches held.
    pub fn len(&self) -> usize {
        self.records.len()
    }

    /// Whether no matches are held.
    pub fn is_empty(&self) -> bool {
        self.records.is_empty()
    }

    /// Completeness of the last scan.
    pub fn status(&self) -> Status {
        self.status
    }

    /// Normalization identifier of the last scan's input.
    pub fn normalization(&self) -> u32 {
        self.normalization
    }

    /// Generation of the last scan's input.
    pub fn generation(&self) -> u64 {
        self.generation
    }

    /// Iterates matches in the contract order.
    pub fn iter(&self) -> impl Iterator<Item = MatchView<'_>> + '_ {
        self.records.iter().map(move |record| MatchView {
            rule: record.rule,
            region: record.region,
            token_start: record.token_start,
            token_end: record.token_end,
            byte_start: record.byte_start,
            byte_end: record.byte_end,
            captures: &self.spans
                [record.cap_offset as usize..(record.cap_offset + record.cap_len) as usize],
        })
    }
}

impl Default for Matches {
    fn default() -> Self {
        Self::new()
    }
}
