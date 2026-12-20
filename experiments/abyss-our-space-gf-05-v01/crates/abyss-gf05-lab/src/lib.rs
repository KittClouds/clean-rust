pub mod authority;
pub mod generation;
pub mod graph;
pub mod persistence;
pub mod ranking;
pub mod runner;
pub mod storage;

pub const MAX_FIXTURE_BYTES: usize = 8 * 1024 * 1024;
pub const MAX_TOTAL_INPUT_BYTES: usize = 64 * 1024 * 1024;
pub const MAX_NODES: usize = 16_384;
pub const MAX_ALL_PAIRS_GRAPH_NODES: usize = 256;
pub const WORKING_SET_GUARD_BYTES: usize = 512 * 1024 * 1024;

pub fn read_limited(path: &std::path::Path, max_bytes: usize) -> Result<Vec<u8>, Error> {
    use std::io::Read;
    let mut file = std::fs::File::open(path).map_err(|e| Error::Io(e.to_string()))?;
    let expected = usize::try_from(file.metadata().map_err(|e| Error::Io(e.to_string()))?.len())
        .map_err(|_| Error::Limit("input size conversion"))?;
    if expected > max_bytes {
        return Err(Error::Limit("input file bytes"));
    }
    let read_cap = max_bytes.checked_add(1).ok_or(Error::Overflow)?;
    let mut bytes = Vec::new();
    bytes
        .try_reserve_exact(expected)
        .map_err(|_| Error::Limit("input allocation"))?;
    (&mut file)
        .take(read_cap as u64)
        .read_to_end(&mut bytes)
        .map_err(|e| Error::Io(e.to_string()))?;
    if bytes.len() > max_bytes {
        return Err(Error::Limit("input grew beyond byte guard"));
    }
    if bytes.len() != expected {
        return Err(Error::InvalidFixture(
            "input length changed during guarded read",
        ));
    }
    Ok(bytes)
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    Io(String),
    InvalidFixture(&'static str),
    Limit(&'static str),
    Overflow,
    Refused(&'static str),
    Integrity,
    StaleHead,
    InvalidAuthority,
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for Error {}
