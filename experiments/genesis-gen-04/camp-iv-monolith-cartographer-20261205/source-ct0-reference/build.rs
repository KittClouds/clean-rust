use std::fs;
use std::io::{self, Read};
use std::path::{Path, PathBuf};

use sha2::{Digest, Sha256};

fn sha256_file(path: &Path) -> io::Result<String> {
    let mut file = fs::File::open(path)?;
    let mut hash = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let read = file.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hash.update(&buffer[..read]);
    }
    Ok(format!("{:x}", hash.finalize()))
}

fn collect_files(dir: &Path, files: &mut Vec<PathBuf>) -> io::Result<()> {
    println!("cargo:rerun-if-changed={}", dir.display());
    for entry in fs::read_dir(dir)? {
        let entry = entry?;
        let path = entry.path();
        let kind = entry.file_type()?;
        if kind.is_dir() {
            collect_files(&path, files)?;
        } else if kind.is_file() {
            files.push(path);
        }
    }
    Ok(())
}

fn source_files(root: &Path) -> io::Result<Vec<PathBuf>> {
    let mut files = Vec::new();
    collect_files(&root.join("src"), &mut files)?;
    files.push(root.join("build.rs"));
    files.sort_by(|left, right| {
        left.strip_prefix(root)
            .unwrap()
            .cmp(right.strip_prefix(root).unwrap())
    });
    Ok(files)
}

fn source_tree_identity(root: &Path, files: &[PathBuf]) -> io::Result<String> {
    let mut tree_hash = Sha256::new();
    let mut buffer = [0u8; 64 * 1024];
    for path in files {
        let relative = path
            .strip_prefix(root)
            .expect("source file is under the crate root")
            .to_string_lossy()
            .replace('\\', "/");
        let relative_bytes = relative.as_bytes();
        tree_hash.update((relative_bytes.len() as u64).to_le_bytes());
        tree_hash.update(relative_bytes);

        let mut file = fs::File::open(path)?;
        let byte_length = file.metadata()?.len();
        tree_hash.update(byte_length.to_le_bytes());
        loop {
            let read = file.read(&mut buffer)?;
            if read == 0 {
                break;
            }
            tree_hash.update(&buffer[..read]);
        }
    }

    Ok(format!("{:x}", tree_hash.finalize()))
}

fn main() {
    let root =
        PathBuf::from(std::env::var_os("CARGO_MANIFEST_DIR").expect("Cargo sets manifest dir"));
    let manifest = root.join("Cargo.toml");
    let lockfile = root.join("Cargo.lock");

    println!("cargo:rerun-if-changed={}", manifest.display());
    println!("cargo:rerun-if-changed={}", lockfile.display());
    let files = source_files(&root).expect("enumerate crate source tree");
    for path in &files {
        println!("cargo:rerun-if-changed={}", path.display());
    }

    let manifest_sha256 = sha256_file(&manifest).expect("hash Cargo.toml");
    let lockfile_sha256 = sha256_file(&lockfile).expect("hash Cargo.lock");
    let source_tree_sha256 = source_tree_identity(&root, &files).expect("hash crate source tree");

    println!("cargo:rustc-env=PHOENIX_BUILD_MANIFEST_SHA256={manifest_sha256}");
    println!("cargo:rustc-env=PHOENIX_BUILD_LOCKFILE_SHA256={lockfile_sha256}");
    println!("cargo:rustc-env=PHOENIX_BUILD_SOURCE_TREE_SHA256={source_tree_sha256}");
    println!(
        "cargo:rustc-env=PHOENIX_BUILD_SOURCE_FILE_COUNT={}",
        files.len()
    );
}
