//! ORBITAL · FUSION I core native operators and acquisition contracts.

pub mod adaptive_energy;
pub mod anchored_projective;
pub mod cooperation;
pub mod final_aperture;
pub mod warped_query;

use thiserror::Error;

#[derive(Debug, Error)]
pub enum FusionError {
    #[error("dimension mismatch: expected {expected}, got {got}")]
    DimMismatch { expected: usize, got: usize },
    #[error("invalid index or parameter: {0}")]
    InvalidInput(String),
    #[error("unsupported acquisition provider: {0}")]
    UnsupportedProvider(String),
    #[error("turboquant error: {0}")]
    TurboQuant(#[from] phoenix_turboquant::TurboQuantError),
}

pub type Result<T> = std::result::Result<T, FusionError>;
