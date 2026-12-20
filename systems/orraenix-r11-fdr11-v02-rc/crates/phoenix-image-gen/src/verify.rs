use crate::ModelState;
use sha2::{Digest, Sha256};
use std::fs::File;
use std::io::{self, Read};
use std::path::{Path, PathBuf};

/// One pinned model file.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Pin {
    pub role: &'static str,
    pub file: &'static str,
    pub size: u64,
    /// Lowercase hex SHA-256 of the published file.
    pub sha256: &'static str,
    /// Repository the file was taken from, for the receipt.
    pub source: &'static str,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum HashMode {
    /// Presence and exact size only. Cheap enough to run before every job.
    SizeOnly,
    /// Presence, size and full SHA-256. Reads every byte once (about 10 GB).
    Full,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VerifiedFile {
    pub role: &'static str,
    pub path: PathBuf,
    pub sha256: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct VerifiedModels {
    pub files: Vec<VerifiedFile>,
    pub state: ModelState,
}

#[derive(Debug, thiserror::Error)]
pub enum ModelError {
    #[error("model file missing: {0}")]
    Missing(PathBuf),
    #[error("{file}: expected {expected} bytes, found {actual}")]
    WrongSize {
        file: PathBuf,
        expected: u64,
        actual: u64,
    },
    #[error("{file}: SHA-256 does not match the pinned value")]
    HashMismatch { file: PathBuf },
    #[error("reading {path}: {source}")]
    Io {
        path: PathBuf,
        #[source]
        source: io::Error,
    },
}

/// Checks every pin against `model_dir`. Stops at the first problem so the UI
/// can name exactly one file to fix.
pub fn verify_models(
    model_dir: &Path,
    pins: &[Pin],
    mode: HashMode,
) -> Result<VerifiedModels, ModelError> {
    let mut files = Vec::with_capacity(pins.len());
    for pin in pins {
        let path = model_dir.join(pin.file);
        let metadata = std::fs::metadata(&path).map_err(|source| match source.kind() {
            io::ErrorKind::NotFound => ModelError::Missing(path.clone()),
            _ => ModelError::Io {
                path: path.clone(),
                source,
            },
        })?;
        if metadata.len() != pin.size {
            return Err(ModelError::WrongSize {
                file: path,
                expected: pin.size,
                actual: metadata.len(),
            });
        }
        let sha256 = match mode {
            HashMode::SizeOnly => None,
            HashMode::Full => {
                let digest = sha256_file(&path)?;
                if digest != pin.sha256 {
                    return Err(ModelError::HashMismatch { file: path });
                }
                Some(digest)
            }
        };
        files.push(VerifiedFile {
            role: pin.role,
            path,
            sha256,
        });
    }
    let state = match mode {
        HashMode::SizeOnly => ModelState::Verified,
        HashMode::Full => ModelState::Pinned,
    };
    Ok(VerifiedModels { files, state })
}

fn sha256_file(path: &Path) -> Result<String, ModelError> {
    let io_err = |source| ModelError::Io {
        path: path.to_path_buf(),
        source,
    };
    let mut file = File::open(path).map_err(io_err)?;
    let mut hasher = Sha256::new();
    let mut buffer = vec![0_u8; 1 << 20];
    loop {
        let read = file.read(&mut buffer).map_err(io_err)?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
    }
    Ok(hex(&hasher.finalize()))
}

fn hex(bytes: &[u8]) -> String {
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    const HELLO_SHA256: &str = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824";

    fn temp_dir(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("phoenix-image-gen-{name}-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn full_check_accepts_matching_bytes_and_rejects_others() {
        let dir = temp_dir("verify");
        std::fs::write(dir.join("hello.bin"), b"hello").unwrap();
        let pin = Pin {
            role: "test",
            file: "hello.bin",
            size: 5,
            sha256: HELLO_SHA256,
            source: "test",
        };
        let ok = verify_models(&dir, &[pin], HashMode::Full).unwrap();
        assert_eq!(ok.state, ModelState::Pinned);
        assert_eq!(ok.files[0].sha256.as_deref(), Some(HELLO_SHA256));

        let wrong = Pin {
            sha256: "0000000000000000000000000000000000000000000000000000000000000000",
            ..pin
        };
        assert!(matches!(
            verify_models(&dir, &[wrong], HashMode::Full),
            Err(ModelError::HashMismatch { .. })
        ));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn size_check_names_missing_and_short_files() {
        let dir = temp_dir("size");
        let pin = Pin {
            role: "test",
            file: "absent.bin",
            size: 5,
            sha256: HELLO_SHA256,
            source: "test",
        };
        assert!(matches!(
            verify_models(&dir, &[pin], HashMode::SizeOnly),
            Err(ModelError::Missing(_))
        ));
        std::fs::write(dir.join("absent.bin"), b"hi").unwrap();
        assert!(matches!(
            verify_models(&dir, &[pin], HashMode::SizeOnly),
            Err(ModelError::WrongSize { expected: 5, actual: 2, .. })
        ));
        let _ = std::fs::remove_dir_all(&dir);
    }
}
