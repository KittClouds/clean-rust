//! Compact exact-record sidecars for the isolated IG-01M A003 diagnostic build.
//!
//! Reference streams are written once by R0. P1/P2 streams are compared record-by-record
//! against that frozen stream; the digest is an integrity check, not a substitute for comparison.

use sha2::{Digest, Sha256};
use std::fs::{self, File, OpenOptions};
use std::io::{self, BufReader, BufWriter, Read, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

const MAGIC: &[u8; 8] = b"IG01MA03";
const VERSION: u8 = 2;
const HEADER_BYTES: u64 = 115;
const STATUS_OFFSET: u64 = 10;
const COUNT_OFFSET: u64 = 75;
const MAX_RECORD_BYTES: u32 = 64 * 1024 * 1024;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
#[repr(u8)]
pub enum StreamKind {
    Postings = 1,
    Occurrences = 2,
    P2Headers = 3,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum StreamRole {
    WriteReference,
    WriteStandalone,
    CompareReference,
}

#[derive(Clone, Debug)]
pub struct StreamReceipt {
    pub path: String,
    pub role: StreamRole,
    pub kind: StreamKind,
    pub source_sha256: String,
    pub record_count: u64,
    pub data_bytes: u64,
    pub records_sha256: String,
    pub exact_match: Option<bool>,
    pub mismatch_count: u64,
    pub first_mismatch_record: Option<u64>,
}

enum Mode {
    WriteReference { writer: BufWriter<File>, partial_path: PathBuf },
    CompareReference { reader: BufReader<File>, expected_count: u64, expected_digest: [u8; 32] },
    WriteStandalone { writer: BufWriter<File>, partial_path: PathBuf },
}

/// Append-only exact-record stream. Reference publication uses a `.partial` file, a completed
/// header, flush/sync and rename. Comparison reads and compares every encoded record directly.
pub struct ExactRecordStream {
    final_path: PathBuf,
    kind: StreamKind,
    role: StreamRole,
    source_sha256: String,
    mode: Mode,
    count: u64,
    data_bytes: u64,
    digest: Sha256,
    compare_scratch: Vec<u8>,
    mismatch_count: u64,
    first_mismatch_record: Option<u64>,
}

impl ExactRecordStream {
    pub fn reference(path: impl AsRef<Path>, kind: StreamKind, source_sha256: &str) -> io::Result<Self> {
        Self::open_write(path.as_ref(), kind, source_sha256, true)
    }

    pub fn standalone(path: impl AsRef<Path>, kind: StreamKind, source_sha256: &str) -> io::Result<Self> {
        Self::open_write(path.as_ref(), kind, source_sha256, false)
    }

    fn open_write(path: &Path, kind: StreamKind, source_sha256: &str, reference: bool) -> io::Result<Self> {
        validate_sha256(source_sha256)?;
        if path.exists() {
            return Err(io::Error::new(io::ErrorKind::AlreadyExists, "refusing to overwrite an IG-01M stream"));
        }
        let partial_path = append_suffix(path, ".partial");
        let file = OpenOptions::new().write(true).create_new(true).open(&partial_path)?;
        let mut writer = BufWriter::new(file);
        write_header(&mut writer, kind, source_sha256, false, 0, &[0; 32])?;
        let mode = if reference {
            Mode::WriteReference { writer, partial_path }
        } else {
            Mode::WriteStandalone { writer, partial_path }
        };
        Ok(Self {
            final_path: path.to_path_buf(), kind,
            role: if reference { StreamRole::WriteReference } else { StreamRole::WriteStandalone },
            source_sha256: source_sha256.to_owned(), mode, count: 0, data_bytes: HEADER_BYTES,
            digest: Sha256::new(), compare_scratch: Vec::new(), mismatch_count: 0,
            first_mismatch_record: None,
        })
    }

    pub fn compare(path: impl AsRef<Path>, kind: StreamKind, source_sha256: &str) -> io::Result<Self> {
        validate_sha256(source_sha256)?;
        let path = path.as_ref();
        let mut reader = BufReader::new(File::open(path)?);
        let (complete, found_kind, found_source, expected_count, expected_digest) = read_header(&mut reader)?;
        if !complete || found_kind != kind || found_source != source_sha256 {
            return Err(io::Error::new(io::ErrorKind::InvalidData, "reference stream completion, kind, or source binding mismatch"));
        }
        Ok(Self {
            final_path: path.to_path_buf(), kind, role: StreamRole::CompareReference,
            source_sha256: source_sha256.to_owned(),
            mode: Mode::CompareReference { reader, expected_count, expected_digest },
            count: 0, data_bytes: HEADER_BYTES, digest: Sha256::new(),
            compare_scratch: Vec::new(), mismatch_count: 0, first_mismatch_record: None,
        })
    }

    /// Add one logical record. The record length and bytes are included in the integrity digest.
    pub fn push(&mut self, record: &[u8]) -> io::Result<()> {
        let len = u32::try_from(record.len()).map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "record exceeds u32 length"))?;
        if len > MAX_RECORD_BYTES {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "record exceeds the 64 MiB safety cap"));
        }
        let len_bytes = len.to_le_bytes();
        match &mut self.mode {
            Mode::WriteReference { writer, .. } | Mode::WriteStandalone { writer, .. } => {
                writer.write_all(&len_bytes)?;
                writer.write_all(record)?;
            }
            Mode::CompareReference { reader, .. } => {
                let mut expected_len_bytes = [0u8; 4];
                let prefix_offset = reader.stream_position()?;
                if let Err(error) = reader.read_exact(&mut expected_len_bytes) {
                    if error.kind() != io::ErrorKind::UnexpectedEof {
                        return Err(error);
                    }
                    let consumed_to = reader.stream_position()?;
                    if consumed_to != prefix_offset {
                        return Err(io::Error::new(
                            io::ErrorKind::InvalidData,
                            format!("truncated reference length at record {} offset {prefix_offset}", self.count),
                        ));
                    }
                    // A clean EOF means the current stream has an extra record. Keep consuming
                    // the current stream so the final receipt still records the mismatch.
                    self.record_mismatch();
                    self.digest.update(&len_bytes);
                    self.digest.update(record);
                    self.count = self.count.saturating_add(1);
                    self.data_bytes = self.data_bytes.saturating_add(4 + u64::from(len));
                    return Ok(());
                }
                let expected_len = u32::from_le_bytes(expected_len_bytes);
                if expected_len > MAX_RECORD_BYTES {
                    return Err(io::Error::new(
                        io::ErrorKind::InvalidData,
                        format!("reference record {} at offset {prefix_offset} declares {expected_len} bytes, exceeding safety cap {MAX_RECORD_BYTES}", self.count),
                    ));
                }
                self.compare_scratch.resize(expected_len as usize, 0);
                reader.read_exact(&mut self.compare_scratch)?;
                if expected_len != len || self.compare_scratch.as_slice() != record {
                    self.record_mismatch();
                }
                self.digest.update(&expected_len_bytes);
                self.digest.update(&self.compare_scratch);
                self.data_bytes = self.data_bytes.saturating_add(4 + u64::from(expected_len));
            }
        }
        if !matches!(&self.mode, Mode::CompareReference { .. }) {
            self.digest.update(&len_bytes);
            self.digest.update(record);
            self.data_bytes = self.data_bytes.saturating_add(4 + u64::from(len));
        }
        self.count = self.count.saturating_add(1);
        Ok(())
    }

    fn record_mismatch(&mut self) {
        self.mismatch_count = self.mismatch_count.saturating_add(1);
        self.first_mismatch_record.get_or_insert(self.count);
    }

    pub fn finish(mut self) -> io::Result<StreamReceipt> {
        let actual_digest: [u8; 32] = self.digest.finalize().into();
        let exact_match = match &mut self.mode {
            Mode::WriteReference { writer, partial_path } | Mode::WriteStandalone { writer, partial_path } => {
                writer.flush()?;
                writer.seek(SeekFrom::Start(STATUS_OFFSET))?;
                writer.write_all(&[1])?;
                writer.seek(SeekFrom::Start(COUNT_OFFSET))?;
                writer.write_all(&self.count.to_le_bytes())?;
                writer.write_all(&actual_digest)?;
                writer.flush()?;
                writer.get_ref().sync_all()?;
                fs::rename(partial_path, &self.final_path)?;
                None
            }
            Mode::CompareReference { reader, expected_count, expected_digest } => {
                let mut trailing = [0u8; 1];
                let has_trailing = reader.read(&mut trailing)? != 0;
                let count_ok = self.count == *expected_count;
                let digest_ok = actual_digest == *expected_digest;
                Some(count_ok && digest_ok && !has_trailing && self.mismatch_count == 0)
            }
        };
        Ok(StreamReceipt {
            path: self.final_path.to_string_lossy().into_owned(), role: self.role, kind: self.kind,
            source_sha256: self.source_sha256, record_count: self.count, data_bytes: self.data_bytes,
            records_sha256: hex_digest(actual_digest), exact_match, mismatch_count: self.mismatch_count,
            first_mismatch_record: self.first_mismatch_record,
        })
    }
}

fn write_header<W: Write>(writer: &mut W, kind: StreamKind, source: &str, complete: bool, count: u64, digest: &[u8; 32]) -> io::Result<()> {
    writer.write_all(MAGIC)?;
    writer.write_all(&[VERSION, kind as u8, u8::from(complete)])?;
    writer.write_all(source.as_bytes())?;
    writer.write_all(&count.to_le_bytes())?;
    writer.write_all(digest)?;
    Ok(())
}

fn read_header<R: Read>(reader: &mut R) -> io::Result<(bool, StreamKind, String, u64, [u8; 32])> {
    let mut magic = [0u8; 8];
    reader.read_exact(&mut magic)?;
    if &magic != MAGIC { return Err(io::Error::new(io::ErrorKind::InvalidData, "bad IG-01M stream magic")); }
    let mut tags = [0u8; 3];
    reader.read_exact(&mut tags)?;
    if tags[0] != VERSION { return Err(io::Error::new(io::ErrorKind::InvalidData, "unsupported IG-01M stream version")); }
    let kind = match tags[1] {
        1 => StreamKind::Postings, 2 => StreamKind::Occurrences, 3 => StreamKind::P2Headers,
        _ => return Err(io::Error::new(io::ErrorKind::InvalidData, "unknown IG-01M stream kind")),
    };
    let mut source = [0u8; 64];
    reader.read_exact(&mut source)?;
    let source = String::from_utf8(source.to_vec()).map_err(|_| io::Error::new(io::ErrorKind::InvalidData, "source digest is not ASCII"))?;
    validate_sha256(&source)?;
    let mut count = [0u8; 8];
    reader.read_exact(&mut count)?;
    let mut digest = [0u8; 32];
    reader.read_exact(&mut digest)?;
    Ok((tags[2] == 1, kind, source, u64::from_le_bytes(count), digest))
}

fn validate_sha256(value: &str) -> io::Result<()> {
    if value.len() != 64 || !value.bytes().all(|b| b.is_ascii_hexdigit()) {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "source identity must be a 64-character SHA-256"));
    }
    Ok(())
}

fn append_suffix(path: &Path, suffix: &str) -> PathBuf {
    let mut value = path.as_os_str().to_os_string();
    value.push(suffix);
    PathBuf::from(value)
}

fn hex_digest(bytes: [u8; 32]) -> String {
    let mut out = String::with_capacity(64);
    for byte in bytes { use std::fmt::Write as _; let _ = write!(out, "{byte:02x}"); }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::tempdir;

    #[test]
    fn record_stream_reopens_and_compares_every_record() {
        let temp = tempdir().unwrap();
        let path = temp.path().join("reference.bin");
        let source = "a".repeat(64);
        let mut writer = ExactRecordStream::reference(&path, StreamKind::Occurrences, &source).unwrap();
        writer.push(&[0x20, 1, 2, 3]).unwrap();
        writer.push(&[0x21, 4, 5, 6, 7]).unwrap();
        let written = writer.finish().unwrap();
        assert_eq!(written.exact_match, None);

        let mut comparator = ExactRecordStream::compare(&path, StreamKind::Occurrences, &source).unwrap();
        comparator.push(&[0x20, 1, 2, 3]).unwrap();
        comparator.push(&[0x21, 4, 5, 6, 7]).unwrap();
        let compared = comparator.finish().unwrap();
        assert_eq!(compared.exact_match, Some(true));
        assert_eq!(compared.record_count, 2);

        let mut mismatch = ExactRecordStream::compare(&path, StreamKind::Occurrences, &source).unwrap();
        mismatch.push(&[0x20, 1, 2, 3]).unwrap();
        mismatch.push(&[0x21, 4, 5, 6, 8]).unwrap();
        let failed = mismatch.finish().unwrap();
        assert_eq!(failed.exact_match, Some(false));
        assert_eq!(failed.first_mismatch_record, Some(1));
    }

    #[test]
    fn comparison_rejects_partial_length_prefix_without_misreporting_unsafe_length() {
        let temp = tempdir().unwrap();
        let path = temp.path().join("truncated-reference.bin");
        let source = "b".repeat(64);
        let mut writer = ExactRecordStream::reference(&path, StreamKind::Postings, &source).unwrap();
        writer.push(&[0x10, 1, 2, 3]).unwrap();
        writer.push(&[0x11, 4, 5, 6]).unwrap();
        writer.finish().unwrap();

        // Keep the complete first record and only two bytes of the second length prefix.
        let file = OpenOptions::new().write(true).open(&path).unwrap();
        file.set_len(HEADER_BYTES + 4 + 4 + 2).unwrap();
        drop(file);

        let mut comparator = ExactRecordStream::compare(&path, StreamKind::Postings, &source).unwrap();
        comparator.push(&[0x10, 1, 2, 3]).unwrap();
        let error = comparator.push(&[0x11, 4, 5, 6]).unwrap_err();
        assert_eq!(error.kind(), io::ErrorKind::InvalidData);
        assert!(error.to_string().contains("truncated reference length at record 1"));
        assert!(!error.to_string().contains("safety cap"));
    }
}
