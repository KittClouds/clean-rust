use hashbrown::HashMap;
use memmap2::MmapOptions;
use sha2::{Digest as ShaDigest, Sha256};
use std::error::Error;
use std::fs::{self, File, OpenOptions};
use std::io::{self, Read};
use std::path::{Path, PathBuf};

type RunResult<T> = Result<T, Box<dyn Error + Send + Sync>>;
const MAX_SOURCE_BYTES: u64 = 16 * 1024 * 1024;

#[derive(Clone)]
pub(crate) struct FileRecord {
    pub(crate) path: PathBuf,
    pub(crate) relative_name: String,
    pub(crate) bytes: u64,
    pub(crate) blake3: [u8; 32],
}

pub(crate) struct Corpus {
    pub(crate) root: PathBuf,
    pub(crate) files: Vec<FileRecord>,
    pub(crate) bytes: u64,
    pub(crate) max_file_bytes: u64,
    pub(crate) manifest_sha256: String,
    pub(crate) duplicate_content_groups: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub(crate) enum Access {
    OwnedRead,
    ReadOnlyMmap,
}

pub(crate) fn with_source<T>(
    file: &FileRecord,
    access: Access,
    f: impl FnOnce(&[u8]) -> RunResult<T>,
) -> RunResult<T> {
    let handle = open_snapshot(&file.path)?;
    match access {
        Access::OwnedRead => {
            let mut bytes = Vec::new();
            bytes.try_reserve_exact(file.bytes as usize)?;
            let mut reader = handle;
            reader.read_to_end(&mut bytes)?;
            f(&bytes)
        }
        Access::ReadOnlyMmap => {
            if file.bytes == 0 {
                return f(&[]);
            }
            // On Windows, open_snapshot denies write/delete sharing, preventing
            // a concurrent writer from mutating bytes while the mapping is read.
            let mapping = unsafe { MmapOptions::new().map(&handle)? };
            f(&mapping)
        }
    }
}

fn open_snapshot(path: &Path) -> io::Result<File> {
    let mut options = OpenOptions::new();
    options.read(true);
    #[cfg(windows)]
    {
        use std::os::windows::fs::OpenOptionsExt;
        // FILE_SHARE_READ only: disallow new write/delete handles during read/map.
        options.share_mode(0x0000_0001);
    }
    options.open(path)
}

pub(crate) fn verify_content(file: &FileRecord, bytes: &[u8]) -> RunResult<()> {
    if bytes.len() as u64 != file.bytes {
        return Err(invalid(format!(
            "source length changed: {}",
            file.relative_name
        )));
    }
    if blake3::hash(bytes).as_bytes() != &file.blake3 {
        return Err(invalid(format!(
            "source content changed: {}",
            file.relative_name
        )));
    }
    Ok(())
}

pub(crate) fn freeze_corpus(root: &Path) -> RunResult<Corpus> {
    let root = root.canonicalize()?;
    if !root.is_dir() {
        return Err(invalid("corpus root is not a directory"));
    }
    let mut paths = Vec::new();
    for entry in fs::read_dir(&root)? {
        let entry = entry?;
        let path = entry.path();
        let file_type = entry.file_type()?;
        if path
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("txt"))
        {
            if !file_type.is_file() {
                return Err(invalid(format!(
                    "text input is not a regular file: {}",
                    path.display()
                )));
            }
            paths.push(path.clone());
        }
        if file_type.is_dir() {
            return Err(invalid(format!(
                "nested directory found; this run freezes immediate files only: {}",
                path.display()
            )));
        }
    }
    paths.sort_by(|left, right| left.file_name().cmp(&right.file_name()));
    if paths.is_empty() {
        return Err(invalid("corpus has no immediate .txt files"));
    }

    let mut records = Vec::with_capacity(paths.len());
    let mut total_bytes = 0_u64;
    let mut max_file_bytes = 0_u64;
    let mut duplicate_counts: HashMap<[u8; 32], u32> = HashMap::with_capacity(paths.len());
    let mut manifest = Sha256::new();
    manifest.update(b"phoenix-forge-lane-a/corpus-manifest/v1\0");
    for path in paths {
        let name = path
            .file_name()
            .and_then(|n| n.to_str())
            .ok_or_else(|| invalid("input file name is not Unicode"))?
            .to_owned();
        let mut handle = open_snapshot(&path)?;
        let file_len = handle.metadata()?.len();
        if file_len > MAX_SOURCE_BYTES {
            return Err(invalid(format!(
                "file exceeds Phoenix plain planner bound: {name}"
            )));
        }
        let mut bytes = Vec::new();
        bytes.try_reserve_exact(file_len as usize)?;
        handle.read_to_end(&mut bytes)?;
        if bytes.len() as u64 != file_len || bytes.is_empty() {
            return Err(invalid(format!("empty or changing source file: {name}")));
        }
        std::str::from_utf8(&bytes).map_err(|_| invalid(format!("source is not UTF-8: {name}")))?;
        let sha256: [u8; 32] = Sha256::digest(&bytes).into();
        let blake3 = *blake3::hash(&bytes).as_bytes();
        manifest.update((name.len() as u64).to_le_bytes());
        manifest.update(name.as_bytes());
        manifest.update((bytes.len() as u64).to_le_bytes());
        manifest.update(sha256);
        *duplicate_counts.entry(blake3).or_insert(0) += 1;
        total_bytes += bytes.len() as u64;
        max_file_bytes = max_file_bytes.max(bytes.len() as u64);
        records.push(FileRecord {
            path,
            relative_name: name,
            bytes: bytes.len() as u64,
            blake3,
        });
    }
    let duplicate_content_groups = duplicate_counts
        .values()
        .filter(|count| **count > 1)
        .count();
    Ok(Corpus {
        root,
        files: records,
        bytes: total_bytes,
        max_file_bytes,
        manifest_sha256: hex(&manifest.finalize()),
        duplicate_content_groups,
    })
}

pub(crate) fn verify_corpus_unchanged(corpus: &Corpus) -> RunResult<()> {
    let current = freeze_corpus(&corpus.root)?;
    if current.manifest_sha256 != corpus.manifest_sha256
        || current.files.len() != corpus.files.len()
        || current.bytes != corpus.bytes
    {
        return Err(invalid(
            "corpus file set or SHA-256 manifest changed during benchmark",
        ));
    }
    Ok(())
}

fn invalid(message: impl Into<String>) -> Box<dyn Error + Send + Sync> {
    Box::new(io::Error::new(io::ErrorKind::InvalidData, message.into()))
}

fn hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for byte in bytes {
        out.push(HEX[(byte >> 4) as usize] as char);
        out.push(HEX[(byte & 0x0f) as usize] as char);
    }
    out
}
