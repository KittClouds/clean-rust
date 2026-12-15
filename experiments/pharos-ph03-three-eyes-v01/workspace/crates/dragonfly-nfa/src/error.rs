//! Typed refusals. No partial program or partial input is ever returned.

use crate::pattern::RuleId;
use core::fmt;

/// A refusal while compiling rules into a [`Program`](crate::Program).
#[derive(Clone, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum CompileError {
    /// More rules than the compile limit.
    TooManyRules {
        /// Rules supplied.
        count: usize,
        /// Compile limit.
        limit: usize,
    },
    /// Two rules share an identifier.
    DuplicateRule(RuleId),
    /// A class identifier is outside `0..64`.
    ClassOutOfRange {
        /// Offending rule.
        rule: RuleId,
        /// Offending class.
        class: u8,
    },
    /// A capture identifier is outside `0..8`.
    CaptureOutOfRange {
        /// Offending rule.
        rule: RuleId,
        /// Offending identifier.
        id: u8,
    },
    /// A capture identifier nests inside itself.
    NestedCapture {
        /// Offending rule.
        rule: RuleId,
        /// Offending identifier.
        id: u8,
    },
    /// An alternation has no branches.
    EmptyAlternation(RuleId),
    /// A repetition or gap has `min > max`.
    InvertedBounds(RuleId),
    /// A repetition or gap count exceeds the compile limit.
    RepetitionTooLarge {
        /// Offending rule.
        rule: RuleId,
        /// Requested count.
        count: u32,
        /// Compile limit.
        limit: u32,
    },
    /// The pattern nests deeper than the compile limit.
    PatternTooDeep {
        /// Offending rule.
        rule: RuleId,
        /// Compile limit.
        limit: u32,
    },
    /// The rule can match the empty token sequence.
    NullableRule(RuleId),
    /// The rule can consume more tokens than the match limit.
    MatchTooLong {
        /// Offending rule.
        rule: RuleId,
        /// Maximum consumed tokens of the rule.
        length: u64,
        /// Compile limit.
        limit: u32,
    },
    /// The packed program would exceed the instruction limit.
    ProgramTooLarge {
        /// Compile limit.
        limit: usize,
    },
    /// An internal invariant failed. Indicates a defect, never a data condition.
    Internal(&'static str),
}

impl fmt::Display for CompileError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for CompileError {}

/// A refusal of a prepared input. The scan does not run.
#[derive(Clone, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum ScanError {
    /// More tokens than the scan limit.
    TooManyTokens {
        /// Tokens supplied.
        count: usize,
        /// Scan limit.
        limit: usize,
    },
    /// A token has `start > end`.
    InvalidToken {
        /// Index of the token.
        index: usize,
    },
    /// A token starts before the previous token ends.
    TokensOutOfOrder {
        /// Index of the token.
        index: usize,
    },
    /// Regions are empty, unordered or do not partition the tokens.
    RegionsNotPartition {
        /// Index of the region at fault.
        index: usize,
    },
}

impl fmt::Display for ScanError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{self:?}")
    }
}

impl std::error::Error for ScanError {}
