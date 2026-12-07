//! Prepared token input and its validation.

use crate::error::ScanError;
use crate::limits::ScanLimits;

/// One prepared lexical token. Identifiers and classes are supplied by the caller.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Token {
    /// Caller-defined token identifier.
    pub id: u32,
    /// Source byte start, inclusive.
    pub start: u32,
    /// Source byte end, exclusive.
    pub end: u32,
    /// Caller-supplied class bitset; bit `c` means class `c` (`0..64`).
    pub classes: u64,
}

/// A region as a half-open token range `[first, end)`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Region {
    /// First token index.
    pub first: u32,
    /// Token index after the last token.
    pub end: u32,
}

/// Prepared input: ordered tokens, a partition into regions, and evidence identity.
#[derive(Clone, Copy, Debug)]
pub struct PreparedInput<'a> {
    /// Ordered, non-overlapping tokens.
    pub tokens: &'a [Token],
    /// Non-empty, contiguous regions that partition `tokens`.
    pub regions: &'a [Region],
    /// Caller's normalization identifier, echoed to evidence.
    pub normalization: u32,
    /// Caller's generation, echoed to evidence.
    pub generation: u64,
}

pub(crate) fn validate(input: &PreparedInput<'_>, limits: &ScanLimits) -> Result<(), ScanError> {
    let count = input.tokens.len();
    if count > limits.max_input_tokens || count > u32::MAX as usize {
        return Err(ScanError::TooManyTokens {
            count,
            limit: limits.max_input_tokens,
        });
    }
    let mut previous_end = 0u32;
    for (index, token) in input.tokens.iter().enumerate() {
        if token.start > token.end {
            return Err(ScanError::InvalidToken { index });
        }
        if index > 0 && token.start < previous_end {
            return Err(ScanError::TokensOutOfOrder { index });
        }
        previous_end = token.end;
    }
    let mut expected_first = 0u32;
    for (index, region) in input.regions.iter().enumerate() {
        if region.first != expected_first || region.end <= region.first {
            return Err(ScanError::RegionsNotPartition { index });
        }
        expected_first = region.end;
    }
    if expected_first as usize != count {
        return Err(ScanError::RegionsNotPartition {
            index: input.regions.len(),
        });
    }
    Ok(())
}
