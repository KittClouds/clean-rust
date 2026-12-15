use thiserror::Error;

/// Typed refusal and failure categories for the native vector organ.
///
/// Every refusal is explicit. The organ never falls back from refined to approximate
/// acquisition, never silently normalizes inputs and never widens a permission.
#[derive(Debug, Error)]
pub enum OrganError {
    #[error("admission refused: {0}")]
    Admission(String),
    #[error("incompatible numerical space: {0}")]
    IncompatibleSpace(String),
    #[error("generation is not readable under the requested policy: {0}")]
    NotReadable(String),
    #[error("exact backing is unavailable for generation {0}")]
    ExactBackingUnavailable(String),
    #[error("refined acquisition requires a refined activation; the active profile is {0}")]
    RefinementNotActivated(String),
    #[error("no generation is activated")]
    NotActivated,
    #[error("permission denied for the requested source revision")]
    PermissionDenied,
    #[error("representation binding mismatch: {0}")]
    BindingMismatch(String),
    #[error("publication refused: {0}")]
    PublicationRefused(String),
    #[error("source unavailable: {0}")]
    SourceUnavailable(String),
    #[error("ordinal {0} is not present in the generation")]
    OrdinalNotFound(u32),
    #[error("integrity check failed: {0}")]
    Integrity(String),
    #[error("database: {0}")]
    Database(#[from] memory_ascent_bc1::DatabaseError),
    #[error("numerical engine: {0}")]
    Engine(#[from] phoenix_turboquant_owned::TurboQuantError),
    #[error("exact page: {0}")]
    ExactPage(#[from] phoenix_memory_embeddings::EmbeddingPageError),
    #[error("io: {0}")]
    Io(#[from] std::io::Error),
    #[error("serialization: {0}")]
    Serde(#[from] serde_json::Error),
}

impl OrganError {
    /// Stable machine-readable code used by the bounded wire surface.
    pub fn code(&self) -> &'static str {
        match self {
            Self::Admission(_) => "ADMISSION_REFUSED",
            Self::IncompatibleSpace(_) => "INCOMPATIBLE_NUMERICAL_SPACE",
            Self::NotReadable(_) => "GENERATION_NOT_READABLE",
            Self::ExactBackingUnavailable(_) => "EXACT_BACKING_UNAVAILABLE",
            Self::RefinementNotActivated(_) => "REFINEMENT_NOT_ACTIVATED",
            Self::NotActivated => "NOT_ACTIVATED",
            Self::PermissionDenied => "PERMISSION_DENIED",
            Self::BindingMismatch(_) => "REPRESENTATION_BINDING_MISMATCH",
            Self::PublicationRefused(_) => "PUBLICATION_REFUSED",
            Self::SourceUnavailable(_) => "SOURCE_UNAVAILABLE",
            Self::OrdinalNotFound(_) => "ORDINAL_NOT_FOUND",
            Self::Integrity(_) => "INTEGRITY_FAILED",
            Self::Database(_) => "DATABASE_ERROR",
            Self::Engine(_) => "NUMERICAL_ENGINE_ERROR",
            Self::ExactPage(_) => "EXACT_PAGE_ERROR",
            Self::Io(_) => "IO_ERROR",
            Self::Serde(_) => "SERIALIZATION_ERROR",
        }
    }
}

pub type Result<T> = std::result::Result<T, OrganError>;
