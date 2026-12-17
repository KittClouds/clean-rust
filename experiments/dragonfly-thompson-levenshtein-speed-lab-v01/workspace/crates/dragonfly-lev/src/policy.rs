//! Distance policies, the radius, the frozen envelope and typed refusals.

use core::fmt;

/// Maximum query length in Unicode scalar values (DL-00 section 11).
pub const MAX_QUERY_SCALARS: usize = 32;

/// Maximum edit radius (DL-00 section 11).
pub const MAX_RADIUS: u8 = 2;

/// Band width at the maximum radius: `2 * MAX_RADIUS + 1`.
pub const BAND_WIDTH: usize = 2 * MAX_RADIUS as usize + 1;

/// The two named distance policies. They are never used interchangeably.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
#[non_exhaustive]
pub enum Policy {
    /// Insertion, deletion and substitution, each costing one.
    Levenshtein,
    /// Optimal String Alignment: the above plus restricted adjacent transposition.
    /// This is not unrestricted Damerau–Levenshtein: no substring is edited twice.
    Osa,
}

/// An edit radius in `0..=MAX_RADIUS`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct Radius(u8);

impl Radius {
    /// Exact matching.
    pub const ZERO: Radius = Radius(0);
    /// One edit.
    pub const ONE: Radius = Radius(1);
    /// Two edits.
    pub const TWO: Radius = Radius(2);

    /// Accepts `k` only inside `0..=MAX_RADIUS`.
    pub fn new(k: u8) -> Result<Self, LevError> {
        if k <= MAX_RADIUS {
            Ok(Radius(k))
        } else {
            Err(LevError::UnsupportedRadius(k))
        }
    }

    /// The numeric radius.
    pub fn get(self) -> u8 {
        self.0
    }
}

/// Typed refusals. Nothing is silently dropped.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[non_exhaustive]
pub enum LevError {
    /// The query has more scalar values than the envelope allows.
    QueryTooLong {
        /// Scalar values supplied.
        scalars: usize,
        /// The envelope limit.
        limit: usize,
    },
    /// The radius is outside `0..=MAX_RADIUS`.
    UnsupportedRadius(u8),
    /// A dictionary key exceeds the envelope byte limit (raised by the adapter).
    KeyTooLong {
        /// Bytes supplied.
        bytes: usize,
        /// The envelope limit.
        limit: usize,
    },
    /// A batch carries more queries than the envelope allows (raised by the adapter).
    BatchTooLarge {
        /// Queries supplied.
        queries: usize,
        /// The envelope limit.
        limit: usize,
    },
    /// The legacy compatibility profile does not admit this input. The reason is named.
    Unsupported(&'static str),
}

impl fmt::Display for LevError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::QueryTooLong { scalars, limit } => {
                write!(f, "query has {scalars} scalar values; the limit is {limit}")
            }
            Self::UnsupportedRadius(k) => {
                write!(f, "edit radius {k} is outside 0..={MAX_RADIUS}")
            }
            Self::KeyTooLong { bytes, limit } => {
                write!(f, "key has {bytes} bytes; the limit is {limit}")
            }
            Self::BatchTooLarge { queries, limit } => {
                write!(f, "batch has {queries} queries; the limit is {limit}")
            }
            Self::Unsupported(reason) => write!(f, "unsupported by this profile: {reason}"),
        }
    }
}

impl std::error::Error for LevError {}
