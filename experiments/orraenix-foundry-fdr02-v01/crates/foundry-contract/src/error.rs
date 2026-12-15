use thiserror::Error;

#[derive(Debug, Error)]
pub enum SourceError {
    #[error("access denied for principal '{principal}' on scope '{scope}'")]
    AccessDenied { principal: String, scope: String },
    #[error("access scope revoked for principal '{principal}' on scope '{scope}'")]
    AccessRevoked { principal: String, scope: String },
    #[error("historical source unavailable: {0}")]
    Unavailable(String),
    #[error("content integrity verification failed for {0}")]
    IntegrityFailure(String),
    #[error("invalid source request: {0}")]
    InvalidRequest(String),
    #[error("worktree or generation not found: {0}")]
    NotFound(String),
    #[error("storage error: {0}")]
    Storage(String),
    #[error("git error: {0}")]
    Git(String),
    #[error("io error: {0}")]
    Io(#[from] std::io::Error),
}
