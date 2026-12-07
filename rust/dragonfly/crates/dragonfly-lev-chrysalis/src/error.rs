//! Typed refusals and failures of the dictionary adapter.

use core::fmt;

use dragonfly_lev::LevError;
use incremental_fst::IncrementalFstError;

/// Every refusal and failure of the dictionary adapter.
#[derive(Debug)]
#[non_exhaustive]
pub enum DictError {
    /// A kernel refusal: `QueryTooLong`, `UnsupportedRadius`, `KeyTooLong` or `BatchTooLarge`.
    Lev(LevError),
    /// The Chrysalis store reported a failure.
    Store(IncrementalFstError),
    /// The traversal returned a key the kernel does not confirm. Unreachable by construction.
    /// It is reported rather than dropped, so that a violated invariant stays visible.
    Inconsistent,
}

impl From<LevError> for DictError {
    fn from(err: LevError) -> Self {
        Self::Lev(err)
    }
}

impl From<IncrementalFstError> for DictError {
    fn from(err: IncrementalFstError) -> Self {
        Self::Store(err)
    }
}

impl fmt::Display for DictError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Lev(err) => write!(f, "{err}"),
            Self::Store(err) => write!(f, "store failure: {err:?}"),
            Self::Inconsistent => {
                write!(f, "traversal returned a key the kernel does not confirm")
            }
        }
    }
}

impl std::error::Error for DictError {}
