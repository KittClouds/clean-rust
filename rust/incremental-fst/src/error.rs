use std::fmt;

/// Every fallible operation in this crate returns one of these.
#[derive(Debug)]
#[non_exhaustive]
pub enum IncrementalFstError {
    /// The underlying `fst` crate rejected a build or a read.
    Fst(fst::Error),
    /// A file could not be opened, mapped, or written.
    Io(std::io::Error),
    /// The options carried an initial buffer of the other kind: a `CompactArenaMap`
    /// given to a set constructor, or a `CompactArenaSet` given to a map constructor.
    WrongBufferKind,
}

impl fmt::Display for IncrementalFstError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            IncrementalFstError::Fst(e) => write!(f, "FST operation failed: {e}"),
            IncrementalFstError::Io(e) => write!(f, "IO error: {e}"),
            IncrementalFstError::WrongBufferKind => f.write_str(
                "initial buffer is the wrong kind: a set takes CompactArenaSet, a map takes CompactArenaMap",
            ),
        }
    }
}

impl std::error::Error for IncrementalFstError {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            IncrementalFstError::Fst(e) => Some(e),
            IncrementalFstError::Io(e) => Some(e),
            IncrementalFstError::WrongBufferKind => None,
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

/// Shorthand for a result carrying [`IncrementalFstError`].
pub type Result<T> = std::result::Result<T, IncrementalFstError>;
