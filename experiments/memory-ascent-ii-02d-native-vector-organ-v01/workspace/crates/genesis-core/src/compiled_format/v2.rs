//! GNRF v2 portable section framing and checked little-endian codec primitives.

use std::fs::{self, OpenOptions};
use std::io::Write;
use std::ops::Range;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use sha2::{Digest, Sha256};

use crate::GenesisError;

pub(crate) const MAGIC: &[u8; 8] = b"GNRF0002";
pub(crate) const VERSION: u32 = 2;
pub(crate) const HEADER_BYTES: usize = 40;
pub(crate) const DIRECTORY_ENTRY_BYTES: usize = 72;
pub(crate) const SECTION_COUNT: usize = 2;
pub(crate) const DIRECTORY_BYTES: usize = DIRECTORY_ENTRY_BYTES * SECTION_COUNT;
pub(crate) const DATA_START: usize = HEADER_BYTES + DIRECTORY_BYTES;
pub(crate) const REQUIRED_CAPABILITIES: u64 = 1;
const METADATA_SECTION: u32 = 1;
const STATE_SECTION: u32 = 2;

#[derive(Clone, Copy, Debug)]
pub(crate) struct DecodeLimits {
    pub max_decoded_bytes: u64,
    pub max_records: u64,
    pub max_string_bytes: u64,
}

#[derive(Debug)]
pub(crate) struct DecodeBudget {
    limits: DecodeLimits,
    allocated_bytes: u64,
    records: u64,
}

impl DecodeBudget {
    pub fn new(limits: DecodeLimits) -> Self {
        Self {
            limits,
            allocated_bytes: 0,
            records: 0,
        }
    }

    pub fn charge<T>(&mut self, count: usize) -> Result<(), &'static str> {
        let bytes = (count as u64)
            .checked_mul(std::mem::size_of::<T>() as u64)
            .ok_or("decoded allocation arithmetic overflow")?;
        self.charge_bytes(bytes)
    }

    pub fn charge_bytes(&mut self, bytes: u64) -> Result<(), &'static str> {
        self.allocated_bytes = self
            .allocated_bytes
            .checked_add(bytes)
            .ok_or("decoded allocation arithmetic overflow")?;
        if self.allocated_bytes > self.limits.max_decoded_bytes {
            return Err("decoded state exceeds caller allocation limit");
        }
        Ok(())
    }

    fn count(&mut self, value: u64) -> Result<usize, &'static str> {
        self.records = self
            .records
            .checked_add(value)
            .ok_or("decoded record count overflow")?;
        if self.records > self.limits.max_records {
            return Err("decoded record count exceeds caller limit");
        }
        usize::try_from(value).map_err(|_| "decoded count does not fit this host")
    }

    fn string_len(&self, len: u32) -> Result<usize, &'static str> {
        if u64::from(len) > self.limits.max_string_bytes {
            return Err("string exceeds caller limit");
        }
        Ok(len as usize)
    }

}

pub(crate) struct Encoder {
    bytes: Vec<u8>,
}

impl Encoder {
    pub fn new() -> Self {
        Self { bytes: Vec::new() }
    }

    pub fn u8(&mut self, value: u8) {
        self.bytes.push(value);
    }

    pub fn u16(&mut self, value: u16) {
        self.bytes.extend_from_slice(&value.to_le_bytes());
    }

    pub fn u32(&mut self, value: u32) {
        self.bytes.extend_from_slice(&value.to_le_bytes());
    }

    pub fn u64(&mut self, value: u64) {
        self.bytes.extend_from_slice(&value.to_le_bytes());
    }

    pub fn i64(&mut self, value: i64) {
        self.bytes.extend_from_slice(&value.to_le_bytes());
    }

    pub fn count(&mut self, value: usize) {
        self.u64(value as u64);
    }

    pub fn raw(&mut self, value: &[u8]) {
        self.bytes.extend_from_slice(value);
    }

    pub fn string(&mut self, value: &str) -> Result<(), &'static str> {
        let len = u32::try_from(value.len()).map_err(|_| "string exceeds v2 length field")?;
        self.u32(len);
        self.raw(value.as_bytes());
        Ok(())
    }

    pub fn finish(self) -> Vec<u8> {
        self.bytes
    }
}

pub(crate) struct Decoder<'a> {
    bytes: &'a [u8],
    offset: usize,
    budget: &'a mut DecodeBudget,
}

impl<'a> Decoder<'a> {
    pub fn new(bytes: &'a [u8], budget: &'a mut DecodeBudget) -> Self {
        Self {
            bytes,
            offset: 0,
            budget,
        }
    }

    fn take(&mut self, len: usize) -> Result<&'a [u8], &'static str> {
        let end = self
            .offset
            .checked_add(len)
            .ok_or("decoder offset overflow")?;
        let bytes = self
            .bytes
            .get(self.offset..end)
            .ok_or("truncated binary section")?;
        self.offset = end;
        Ok(bytes)
    }

    pub fn u8(&mut self) -> Result<u8, &'static str> {
        Ok(self.take(1)?[0])
    }

    pub fn u16(&mut self) -> Result<u16, &'static str> {
        Ok(u16::from_le_bytes(self.take(2)?.try_into().unwrap()))
    }

    pub fn u32(&mut self) -> Result<u32, &'static str> {
        Ok(u32::from_le_bytes(self.take(4)?.try_into().unwrap()))
    }

    pub fn u64(&mut self) -> Result<u64, &'static str> {
        Ok(u64::from_le_bytes(self.take(8)?.try_into().unwrap()))
    }

    pub fn i64(&mut self) -> Result<i64, &'static str> {
        Ok(i64::from_le_bytes(self.take(8)?.try_into().unwrap()))
    }

    pub fn raw(&mut self, len: usize) -> Result<&'a [u8], &'static str> {
        self.take(len)
    }

    pub fn count(&mut self) -> Result<usize, &'static str> {
        let value = self.u64()?;
        self.budget.count(value)
    }

    pub fn string(&mut self) -> Result<String, &'static str> {
        let wire_len = self.u32()?;
        let len = self.budget.string_len(wire_len)?;
        self.budget.charge::<String>(1)?;
        self.budget.charge_bytes(len as u64)?;
        let bytes = self.take(len)?;
        let value = std::str::from_utf8(bytes).map_err(|_| "binary string is not UTF-8")?;
        let mut result = String::new();
        result
            .try_reserve_exact(len)
            .map_err(|_| "string allocation refused")?;
        result.push_str(value);
        Ok(result)
    }

    pub fn vec<T>(&mut self, count: usize) -> Result<Vec<T>, &'static str> {
        self.budget.charge::<T>(count)?;
        let mut result = Vec::new();
        result
            .try_reserve_exact(count)
            .map_err(|_| "vector allocation refused")?;
        Ok(result)
    }

    pub fn charge<T>(&mut self, count: usize) -> Result<(), &'static str> {
        self.budget.charge::<T>(count)
    }

    pub fn bytes_vec(&mut self) -> Result<Vec<u8>, &'static str> {
        let count = self.count()?;
        self.budget.charge::<u8>(count)?;
        let input = self.take(count)?;
        let mut result = Vec::new();
        result
            .try_reserve_exact(count)
            .map_err(|_| "byte buffer allocation refused")?;
        result.extend_from_slice(input);
        Ok(result)
    }

    pub fn finish(self) -> Result<(), &'static str> {
        if self.offset == self.bytes.len() {
            Ok(())
        } else {
            Err("binary section has unaccounted trailing bytes")
        }
    }
}

#[derive(Clone, Debug)]
pub(crate) struct Sections {
    pub metadata: Range<usize>,
    pub state: Range<usize>,
    pub metadata_records: u64,
    pub state_records: u64,
}

pub(crate) fn encode_bytes(
    metadata: &[u8],
    metadata_records: u64,
    state: &[u8],
    state_records: u64,
    max_artifact_bytes: u64,
) -> Result<(Vec<u8>, u64), GenesisError> {
    let metadata_offset = align8(DATA_START as u64)?;
    let metadata_end = checked_end(metadata_offset, metadata.len() as u64)?;
    let state_offset = align8(metadata_end)?;
    let state_end = checked_end(state_offset, state.len() as u64)?;
    if state_end > max_artifact_bytes {
        return Err(GenesisError::InvalidArtifact(
            "GNRF v2 exceeds caller artifact admission limit",
        ));
    }
    let header = make_header(state_end)?;
    let mut directory = Vec::with_capacity(DIRECTORY_BYTES);
    push_entry(
        &mut directory,
        METADATA_SECTION,
        metadata_offset,
        metadata,
        metadata_records,
    );
    push_entry(
        &mut directory,
        STATE_SECTION,
        state_offset,
        state,
        state_records,
    );
    let total_len = usize::try_from(state_end)
        .map_err(|_| GenesisError::InvalidArtifact("GNRF v2 size does not fit host"))?;
    let mut out = Vec::with_capacity(total_len);
    out.extend_from_slice(&header);
    out.extend_from_slice(&directory);
    out.resize(metadata_offset as usize, 0);
    out.extend_from_slice(metadata);
    out.resize(state_offset as usize, 0);
    out.extend_from_slice(state);
    Ok((out, state_end))
}

pub(crate) fn write_new(
    path: &Path,
    metadata: &[u8],
    metadata_records: u64,
    state: &[u8],
    state_records: u64,
    max_artifact_bytes: u64,
) -> Result<u64, GenesisError> {
    let metadata_offset = align8(DATA_START as u64)?;
    let metadata_end = checked_end(metadata_offset, metadata.len() as u64)?;
    let state_offset = align8(metadata_end)?;
    let state_end = checked_end(state_offset, state.len() as u64)?;
    if state_end > max_artifact_bytes {
        return Err(GenesisError::InvalidArtifact(
            "GNRF v2 exceeds caller artifact admission limit",
        ));
    }
    let header = make_header(state_end)?;
    let mut directory = Vec::with_capacity(DIRECTORY_BYTES);
    push_entry(
        &mut directory,
        METADATA_SECTION,
        metadata_offset,
        metadata,
        metadata_records,
    );
    push_entry(
        &mut directory,
        STATE_SECTION,
        state_offset,
        state,
        state_records,
    );

    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    // Bytes go to a uniquely named staging file in the destination directory. Only a complete,
    // synced staging file is linked into place, and hard_link refuses to replace an existing
    // destination. A crash therefore leaves at most a staging file, never a truncated artifact.
    let staging = staging_path(path)?;
    let mut file = OpenOptions::new().write(true).create_new(true).open(&staging)?;
    let written = (|| -> std::io::Result<()> {
        stage(WriteStage::Header)?;
        file.write_all(&header)?;
        stage(WriteStage::Directory)?;
        file.write_all(&directory)?;
        stage(WriteStage::Padding)?;
        write_padding(&mut file, DATA_START as u64, metadata_offset)?;
        stage(WriteStage::Metadata)?;
        file.write_all(metadata)?;
        stage(WriteStage::Padding)?;
        write_padding(&mut file, metadata_end, state_offset)?;
        stage(WriteStage::State)?;
        file.write_all(state)?;
        stage(WriteStage::Sync)?;
        file.sync_all()
    })();
    drop(file);
    let finalized = written.and_then(|()| fs::hard_link(&staging, path));
    let _ = fs::remove_file(&staging);
    finalized.map_err(GenesisError::Io)?;
    Ok(state_end)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum WriteStage {
    Header,
    Directory,
    Padding,
    Metadata,
    State,
    Sync,
}

#[cfg(test)]
thread_local! {
    static ARMED_FAULT: std::cell::Cell<Option<WriteStage>> = const { std::cell::Cell::new(None) };
}

#[cfg(test)]
fn inject_write_fault(at: WriteStage) {
    ARMED_FAULT.with(|armed| armed.set(Some(at)));
}

#[cfg(test)]
fn stage(at: WriteStage) -> std::io::Result<()> {
    if ARMED_FAULT.with(|armed| armed.get()) == Some(at) {
        ARMED_FAULT.with(|armed| armed.set(None));
        return Err(std::io::Error::new(
            std::io::ErrorKind::Other,
            format!("injected write fault at {at:?}"),
        ));
    }
    Ok(())
}

#[cfg(not(test))]
fn stage(_at: WriteStage) -> std::io::Result<()> {
    Ok(())
}

fn staging_path(path: &Path) -> Result<PathBuf, GenesisError> {
    let name = path
        .file_name()
        .ok_or(GenesisError::InvalidArtifact("GNRF v2 destination has no file name"))?;
    let nonce = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_nanos())
        .unwrap_or(0);
    let mut staged = name.to_os_string();
    staged.push(format!(".staging-{}-{nonce}", std::process::id()));
    Ok(path.with_file_name(staged))
}

pub(crate) fn validate(
    bytes: &[u8],
    max_artifact_bytes: u64,
    max_section_bytes: u64,
) -> Result<Sections, GenesisError> {
    let file_len = u64::try_from(bytes.len())
        .map_err(|_| GenesisError::InvalidArtifact("GNRF v2 file length overflow"))?;
    if file_len > max_artifact_bytes || bytes.len() < DATA_START {
        return Err(GenesisError::InvalidArtifact(
            "GNRF v2 artifact is outside caller admission bounds",
        ));
    }
    if bytes.get(..8) != Some(MAGIC.as_slice()) {
        return Err(GenesisError::InvalidArtifact("bad GNRF v2 magic"));
    }
    if read_u32(bytes, 8)? != VERSION
        || read_u32(bytes, 12)? as usize != HEADER_BYTES
        || read_u64(bytes, 16)? != file_len
        || read_u32(bytes, 24)? as usize != SECTION_COUNT
        || read_u32(bytes, 28)? as usize != DIRECTORY_ENTRY_BYTES
        || read_u64(bytes, 32)? != REQUIRED_CAPABILITIES
    {
        return Err(GenesisError::InvalidArtifact(
            "unsupported or malformed GNRF v2 header",
        ));
    }
    let mut entries = Vec::with_capacity(SECTION_COUNT);
    for i in 0..SECTION_COUNT {
        let base = HEADER_BYTES + i * DIRECTORY_ENTRY_BYTES;
        let id = read_u32(bytes, base)?;
        let flags = read_u32(bytes, base + 4)?;
        let offset = read_u64(bytes, base + 8)?;
        let len = read_u64(bytes, base + 16)?;
        let records = read_u64(bytes, base + 24)?;
        let record_width = read_u32(bytes, base + 32)?;
        let reserved = read_u32(bytes, base + 36)?;
        let digest: [u8; 32] = bytes
            .get(base + 40..base + 72)
            .ok_or(GenesisError::InvalidArtifact("truncated section directory"))?
            .try_into()
            .unwrap();
        if id != (i as u32 + 1) || flags != 0 || record_width != 0 || reserved != 0 {
            return Err(GenesisError::InvalidArtifact(
                "unknown, duplicate or unsupported GNRF v2 section entry",
            ));
        }
        if len > max_section_bytes {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 section exceeds caller limit",
            ));
        }
        let start = usize::try_from(offset)
            .map_err(|_| GenesisError::InvalidArtifact("section offset does not fit host"))?;
        let len_usize = usize::try_from(len)
            .map_err(|_| GenesisError::InvalidArtifact("section length does not fit host"))?;
        let end = start
            .checked_add(len_usize)
            .ok_or(GenesisError::InvalidArtifact("section range overflow"))?;
        if offset % 8 != 0 || start < DATA_START || end > bytes.len() {
            return Err(GenesisError::InvalidArtifact(
                "GNRF v2 section range is invalid",
            ));
        }
        let payload = &bytes[start..end];
        if <[u8; 32]>::from(Sha256::digest(payload)) != digest {
            return Err(GenesisError::IntegrityMismatch("GNRF v2 section"));
        }
        entries.push((id, start, end, records));
    }
    if entries[0].1 != align8(DATA_START as u64)? as usize
        || entries[0].2 > entries[1].1
        || entries[1].1 != align8(entries[0].2 as u64)? as usize
        || entries[1].2 != bytes.len()
    {
        return Err(GenesisError::InvalidArtifact(
            "GNRF v2 sections overlap or leave unaccounted bytes",
        ));
    }
    if bytes[DATA_START..entries[0].1]
        .iter()
        .chain(bytes[entries[0].2..entries[1].1].iter())
        .any(|byte| *byte != 0)
    {
        return Err(GenesisError::InvalidArtifact(
            "GNRF v2 padding is not canonical zero fill",
        ));
    }
    Ok(Sections {
        metadata: entries[0].1..entries[0].2,
        state: entries[1].1..entries[1].2,
        metadata_records: entries[0].3,
        state_records: entries[1].3,
    })
}

fn make_header(total_len: u64) -> Result<Vec<u8>, GenesisError> {
    let mut header = Vec::with_capacity(HEADER_BYTES);
    header.extend_from_slice(MAGIC);
    header.extend_from_slice(&VERSION.to_le_bytes());
    header.extend_from_slice(&(HEADER_BYTES as u32).to_le_bytes());
    header.extend_from_slice(&total_len.to_le_bytes());
    header.extend_from_slice(&(SECTION_COUNT as u32).to_le_bytes());
    header.extend_from_slice(&(DIRECTORY_ENTRY_BYTES as u32).to_le_bytes());
    header.extend_from_slice(&REQUIRED_CAPABILITIES.to_le_bytes());
    if header.len() != HEADER_BYTES {
        return Err(GenesisError::InvalidArtifact("internal GNRF v2 header size"));
    }
    Ok(header)
}

fn push_entry(
    directory: &mut Vec<u8>,
    id: u32,
    offset: u64,
    payload: &[u8],
    records: u64,
) {
    directory.extend_from_slice(&id.to_le_bytes());
    directory.extend_from_slice(&0u32.to_le_bytes());
    directory.extend_from_slice(&offset.to_le_bytes());
    directory.extend_from_slice(&(payload.len() as u64).to_le_bytes());
    directory.extend_from_slice(&records.to_le_bytes());
    directory.extend_from_slice(&0u32.to_le_bytes());
    directory.extend_from_slice(&0u32.to_le_bytes());
    directory.extend_from_slice(&<[u8; 32]>::from(Sha256::digest(payload)));
}

fn write_padding(file: &mut impl Write, from: u64, to: u64) -> std::io::Result<()> {
    if to > from {
        file.write_all(&[0; 8][..(to - from) as usize])?;
    }
    Ok(())
}

fn checked_end(start: u64, len: u64) -> Result<u64, GenesisError> {
    start
        .checked_add(len)
        .ok_or(GenesisError::InvalidArtifact("GNRF v2 section range overflow"))
}

fn align8(value: u64) -> Result<u64, GenesisError> {
    value
        .checked_add(7)
        .map(|v| v & !7)
        .ok_or(GenesisError::InvalidArtifact("GNRF v2 alignment overflow"))
}

fn read_u32(bytes: &[u8], at: usize) -> Result<u32, GenesisError> {
    Ok(u32::from_le_bytes(
        bytes
            .get(at..at + 4)
            .ok_or(GenesisError::InvalidArtifact("truncated GNRF v2 header"))?
            .try_into()
            .unwrap(),
    ))
}

fn read_u64(bytes: &[u8], at: usize) -> Result<u64, GenesisError> {
    Ok(u64::from_le_bytes(
        bytes
            .get(at..at + 8)
            .ok_or(GenesisError::InvalidArtifact("truncated GNRF v2 header"))?
            .try_into()
            .unwrap(),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sectioned_format_round_trips_and_rejects_bad_framing() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("small.gnrf");
        let meta = b"meta";
        let state = b"state bytes";
        let len = write_new(&path, meta, 1, state, 3, 1024).unwrap();
        let bytes = fs::read(path).unwrap();
        assert_eq!(len as usize, bytes.len());
        let sections = validate(&bytes, 1024, 512).unwrap();
        assert_eq!(&bytes[sections.metadata], meta);
        assert_eq!(&bytes[sections.state], state);
        assert_eq!((sections.metadata_records, sections.state_records), (1, 3));

        let mut bad = bytes.clone();
        bad[8] = 3;
        assert!(validate(&bad, 1024, 512).is_err());
        assert!(validate(&bytes[..bytes.len() - 1], 1024, 512).is_err());
        let mut trailing = bytes.clone();
        trailing.push(0);
        assert!(validate(&trailing, 1024, 512).is_err());
        let mut duplicate = bytes.clone();
        duplicate[HEADER_BYTES] = 2;
        assert!(validate(&duplicate, 1024, 512).is_err());
        let mut overlap = bytes;
        let state_offset = HEADER_BYTES + DIRECTORY_ENTRY_BYTES + 8;
        overlap[state_offset..state_offset + 8]
            .copy_from_slice(&(DATA_START as u64).to_le_bytes());
        assert!(validate(&overlap, 1024, 512).is_err());
    }

    #[test]
    fn write_new_faults_at_every_stage_leave_no_artifact_or_staging_debris() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("faulted.gnrf");
        for stage_at in [
            WriteStage::Header,
            WriteStage::Directory,
            WriteStage::Padding,
            WriteStage::Metadata,
            WriteStage::State,
            WriteStage::Sync,
        ] {
            inject_write_fault(stage_at);
            let result = write_new(&path, b"meta", 1, b"state bytes", 3, 1024);
            assert!(result.is_err(), "fault {stage_at:?} did not fail the write");
            assert!(!path.exists(), "fault {stage_at:?} left a destination artifact");
            assert_eq!(
                fs::read_dir(dir.path()).unwrap().count(),
                0,
                "fault {stage_at:?} left staging debris"
            );
        }
        // With no fault armed, the same destination is written and admitted normally.
        write_new(&path, b"meta", 1, b"state bytes", 3, 1024).unwrap();
        assert!(validate(&fs::read(&path).unwrap(), 1024, 512).is_ok());
    }

    #[test]
    fn write_new_never_replaces_a_preexisting_destination() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("existing.gnrf");
        fs::write(&path, b"prior artifact").unwrap();
        assert!(write_new(&path, b"meta", 1, b"state bytes", 3, 1024).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"prior artifact");
        assert_eq!(
            fs::read_dir(dir.path()).unwrap().count(),
            1,
            "a refused write left staging debris beside the preexisting destination"
        );
    }
}
