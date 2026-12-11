use std::fmt;

/// Every fallible operation in this crate returns one of these.
///
/// An error from a mutating call means the mutation did not take effect: the engine rolls
/// back its buffer change before returning.
#[derive(Debug)]
#[non_exhaustive]
pub enum IncrementalFstError {
    /// The underlying `fst` crate rejected a build or a read.
    Fst(fst::Error),
    /// A file could not be opened, read, mapped, or written.
    Io(std::io::Error),
    /// The options carried an initial buffer of the other kind: a `CompactArenaMap`
    /// given to a set constructor, or a `CompactArenaSet` given to a map constructor.
    WrongBufferKind,
    /// A supplied mutation buffer violates a structural invariant. The reason is a fixed
    /// description. No partially validated state is admitted.
    MalformedBuffer(&'static str),
    /// A mutation would address the arena beyond what the `u32` offsets can represent.
    ArenaLimitExceeded {
        /// Arena length the mutation would have required.
        requested: usize,
        /// The largest arena length the representation supports.
        limit: usize,
    },
    /// A configuration value cannot describe a rebuild policy. The reason is a fixed
    /// description. The container is not created.
    InvalidConfig(&'static str),
}

impl fmt::Display for IncrementalFstError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            IncrementalFstError::Fst(e) => write!(f, "FST operation failed: {e}"),
            IncrementalFstError::Io(e) => write!(f, "IO error: {e}"),
            IncrementalFstError::WrongBufferKind => f.write_str(
                "initial buffer is the wrong kind: a set takes CompactArenaSet, a map takes CompactArenaMap",
            ),
            IncrementalFstError::MalformedBuffer(reason) => {
                write!(f, "malformed mutation buffer: {reason}")
            }
            IncrementalFstError::ArenaLimitExceeded { requested, limit } => write!(
                f,
                "arena would need {requested} bytes, above the {limit}-byte u32 addressing limit"
            ),
            IncrementalFstError::InvalidConfig(reason) => {
                write!(f, "invalid configuration: {reason}")
            }
        }
    }
}

impl std::error::Error for IncrementalFstError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            IncrementalFstError::Fst(e) => Some(e),
            IncrementalFstError::Io(e) => Some(e),
            IncrementalFstError::WrongBufferKind
            | IncrementalFstError::MalformedBuffer(_)
            | IncrementalFstError::ArenaLimitExceeded { .. }
            | IncrementalFstError::InvalidConfig(_) => None,
        }
    }
}

impl From<fst::Error> for IncrementalFstError {
    fn from(value: fst::Error) -> Self {
        IncrementalFstError::Fst(value)
    }
}

impl From<std::io::Error> for IncrementalFstError {
    fn from(value: std::io::Error) -> Self {
        IncrementalFstError::Io(value)
    }
}

/// Internal signal from an arena that cannot grow past its limit. In production the limit is
/// the `u32` addressing limit.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct ArenaLimit {
    pub(crate) requested: usize,
    pub(crate) limit: usize,
}

impl From<ArenaLimit> for IncrementalFstError {
    fn from(value: ArenaLimit) -> Self {
        IncrementalFstError::ArenaLimitExceeded {
            requested: value.requested,
            limit: value.limit,
        }
    }
}

/// Shorthand for a result carrying [`IncrementalFstError`].
pub type Result<T> = std::result::Result<T, IncrementalFstError>;
