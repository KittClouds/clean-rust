use anyhow::{bail, ensure, Context, Result};
use serde::Serialize;
use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::os::windows::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use uuid::Uuid;

const REPARSE_POINT: u32 = 0x400;
const OPEN_REPARSE_POINT: u32 = 0x0020_0000;
const CHUNK: usize = 128 * 1024;

pub(super) fn plain(path: &Path, directory: bool) -> Result<fs::Metadata> {
    let meta = fs::symlink_metadata(path).with_context(|| format!("inspect {}", path.display()))?;
    ensure!(
        meta.file_attributes() & REPARSE_POINT == 0
            && if directory {
                meta.is_dir()
            } else {
                meta.is_file()
            },
        "unexpected file type or reparse point at {}",
        path.display(),
    );
    Ok(meta)
}

pub(super) fn exists(path: &Path) -> Result<bool> {
    match fs::symlink_metadata(path) {
        Ok(_) => Ok(true),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(false),
        Err(error) => Err(error).with_context(|| format!("inspect {}", path.display())),
    }
}

pub(super) fn relative(input: &str) -> Result<PathBuf> {
    ensure!(
        !input.is_empty() && input.len() <= 1024,
        "invalid relative path length"
    );
    let mut result = PathBuf::new();
    for name in input.split('/') {
        let device = name
            .split('.')
            .next()
            .unwrap_or_default()
            .to_ascii_uppercase();
        let dos_device = matches!(device.as_str(), "CON" | "PRN" | "AUX" | "NUL")
            || (device.len() == 4
                && (device.starts_with("COM") || device.starts_with("LPT"))
                && device.as_bytes()[3].is_ascii_digit());
        ensure!(
            !name.is_empty()
                && name.encode_utf16().count() <= 255
                && !name.ends_with(['.', ' '])
                && !dos_device
                && !name
                    .chars()
                    .any(|ch| ch.is_control() || r#"/\<>:"|?*"#.contains(ch)),
            "invalid recovery path component {name:?}"
        );
        result.push(name);
    }
    Ok(result)
}

pub(super) fn anchored(root: &Path, relative_path: &str) -> Result<PathBuf> {
    let relative = relative(relative_path)?;
    let mut path = root.to_path_buf();
    let mut components = relative.iter().peekable();
    while let Some(component) = components.next() {
        path.push(component);
        plain(&path, components.peek().is_some())?;
    }
    Ok(path)
}

pub(super) fn open_regular(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .share_mode(1)
        .custom_flags(OPEN_REPARSE_POINT)
        .open(path)
        .with_context(|| format!("read {}", path.display()))?;
    let metadata = file.metadata()?;
    ensure!(
        metadata.is_file() && metadata.file_attributes() & REPARSE_POINT == 0,
        "recovery input is a reparse point or special file: {}",
        path.display()
    );
    Ok(file)
}

pub(super) fn copy_hash(
    source: &Path,
    destination: Option<&Path>,
    buffer: &mut [u8],
) -> Result<(u64, [u8; 32])> {
    let mut source = open_regular(source)?;
    let expected = source.metadata()?.len();
    let mut output = destination
        .map(|path| {
            fs::create_dir_all(path.parent().context("backup file has no parent")?)?;
            OpenOptions::new()
                .write(true)
                .create_new(true)
                .open(path)
                .with_context(|| format!("create {}", path.display()))
        })
        .transpose()?;
    let mut hasher = blake3::Hasher::new();
    let mut total = 0_u64;
    loop {
        let count = source.read(buffer)?;
        if count == 0 {
            break;
        }
        let bytes = &buffer[..count];
        hasher.update(bytes);
        if let Some(file) = &mut output {
            file.write_all(bytes)?;
        }
        total = total
            .checked_add(count as u64)
            .context("backup length overflow")?;
    }
    ensure!(
        total == expected,
        "recovery source length changed during copy"
    );
    if let Some(file) = output {
        file.sync_all()?;
    }
    Ok((total, *hasher.finalize().as_bytes()))
}

pub(super) fn buffer() -> Box<[u8]> {
    vec![0; CHUNK].into_boxed_slice()
}

pub(super) fn read_bounded(path: &Path, limit: u64) -> Result<Vec<u8>> {
    let file = open_regular(path)?;
    ensure!(
        file.metadata()?.len() <= limit,
        "recovery metadata exceeds size bound"
    );
    let mut bytes = Vec::new();
    file.take(limit + 1).read_to_end(&mut bytes)?;
    ensure!(
        bytes.len() as u64 <= limit,
        "recovery metadata exceeds size bound"
    );
    Ok(bytes)
}

pub(super) fn write_json(path: &Path, value: &impl Serialize) -> Result<(u64, [u8; 32])> {
    let bytes = serde_json::to_vec_pretty(value)?;
    let mut file = OpenOptions::new().write(true).create_new(true).open(path)?;
    file.write_all(&bytes)?;
    file.sync_all()?;
    Ok((bytes.len() as u64, *blake3::hash(&bytes).as_bytes()))
}

pub(super) fn require_disjoint_destination(destination: &Path, source: &Path) -> Result<()> {
    let parent = destination
        .parent()
        .filter(|path| !path.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let parent = fs::canonicalize(parent)?;
    ensure!(
        !parent.starts_with(source),
        "destination must be outside the source storage"
    );
    Ok(())
}

pub(super) fn stage(destination: &Path) -> Result<(PathBuf, PathBuf)> {
    let basename = destination
        .file_name()
        .context("destination has no filename")?;
    let parent = destination
        .parent()
        .filter(|path| !path.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    // Require an existing non-reparse destination parent. Stage locally on
    // the destination volume so final publication is a single rename.
    plain(parent, true)?;
    let parent = fs::canonicalize(parent)?;
    let destination = parent.join(basename);
    if exists(&destination)? {
        bail!("destination already exists: {}", destination.display());
    }
    let pending = parent.join(format!("phoenix-recovery-{}.pending", Uuid::new_v4()));
    fs::create_dir(&pending)?;
    Ok((pending, destination))
}

pub(super) fn publish(pending: &Path, destination: &Path) -> Result<()> {
    ensure!(!exists(destination)?, "recovery destination already exists");
    fs::rename(pending, destination).with_context(|| {
        format!(
            "publish recovery from {} to {}",
            pending.display(),
            destination.display()
        )
    })
}
