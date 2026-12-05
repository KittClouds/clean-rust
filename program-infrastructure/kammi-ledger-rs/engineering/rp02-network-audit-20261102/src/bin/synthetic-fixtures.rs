//! SOURCE-ONLY fixture authoring tool. Execution requires its own exact Chief grant.
//! synthetic-fixtures ABS/new-private-fixture-parent
//! Reads no document, CAS, environment credential or historical source.
#[path = "../../tests/common/mod.rs"]
mod common;

use std::{fs::{self, OpenOptions}, io::Write, path::Path};
use rp02_projection_synthetic::{canonical_bytes, cli_exit, install_bounded_panic_hook,
    io, model::{Identity, Refusal}, source_filename, Result};

fn new_file(path: &Path, bytes: &[u8]) -> Result<()> {
    let mut file = OpenOptions::new().write(true).create_new(true).open(path).map_err(|_| Refusal::IsolationFailure)?;
    file.write_all(bytes).and_then(|_| file.sync_all()).map_err(|_| Refusal::IsolationFailure)
}

fn operation() -> Result<()> {
    let args = io::positional_args(1)?;
    let root = Path::new(&args[0]);
    if !root.is_absolute() || root.file_name().is_none() { return Err(Refusal::IsolationFailure); }
    io::ReadRoot::open(root.parent().ok_or(Refusal::IsolationFailure)?, None)?;
    fs::create_dir(root).map_err(|_| Refusal::IsolationFailure)?;
    io::ReadRoot::open(root, None)?;
    let inputs = root.join(io::INPUT_ROOT_NAME);
    fs::create_dir(&inputs).map_err(|_| Refusal::IsolationFailure)?;
    let (manifest, sources) = common::fixture();
    let manifest = canonical_bytes(&manifest)?;
    let identity = Identity::of(&manifest);
    new_file(&inputs.join(io::MANIFEST_SLOT), &manifest)?;
    for (key, bytes) in sources { new_file(&inputs.join(source_filename(key)), &bytes)?; }
    new_file(&root.join("manifest-id.txt"), identity.0.to_string().as_bytes())
}

fn main() {
    install_bounded_panic_hook();
    match operation() {
        Ok(()) => { let _ = std::io::stdout().lock().write_all(b"SYNTHETIC_FIXTURES_CREATED\n"); }
        Err(code) => cli_exit(Err(code)),
    }
}
