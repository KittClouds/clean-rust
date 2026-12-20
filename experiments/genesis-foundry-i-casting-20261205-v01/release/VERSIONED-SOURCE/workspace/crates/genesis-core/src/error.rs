use std::fmt;

#[derive(Debug)]
pub enum GenesisError {
    Io(std::io::Error),
    Json(serde_json::Error),
    InvalidArtifact(&'static str),
    IntegrityMismatch(&'static str),
    DuplicateDocumentId(u64),
    SourceTooLarge { doc_id: u64, bytes: usize },
    EmptyCandidateBudget,
    Kernel(&'static str),
    CompiledIdentityMismatch(&'static str),
}

impl fmt::Display for GenesisError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Io(error) => write!(f, "artifact I/O: {error}"),
            Self::Json(error) => write!(f, "artifact payload: {error}"),
            Self::InvalidArtifact(message) => write!(f, "invalid GENESIS artifact: {message}"),
            Self::IntegrityMismatch(message) => write!(f, "GENESIS integrity mismatch: {message}"),
            Self::DuplicateDocumentId(id) => write!(f, "duplicate document id {id}"),
            Self::SourceTooLarge { doc_id, bytes } => {
                write!(
                    f,
                    "document {doc_id} has {bytes} source bytes; limit is u32::MAX"
                )
            }
            Self::EmptyCandidateBudget => write!(f, "candidate limit must be greater than zero"),
            Self::Kernel(message) => write!(f, "retrieval kernel: {message}"),
            Self::CompiledIdentityMismatch(message) => {
                write!(f, "compiled generation identity mismatch: {message}")
            }
        }
    }
}

impl std::error::Error for GenesisError {}

impl From<std::io::Error> for GenesisError {
    fn from(value: std::io::Error) -> Self {
        Self::Io(value)
    }
}

impl From<serde_json::Error> for GenesisError {
    fn from(value: serde_json::Error) -> Self {
        Self::Json(value)
    }
}
