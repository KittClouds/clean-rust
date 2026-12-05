//! Separate synthetic signer principal ONLY; never grant this executable to the collector.
//! signer ABS/synthetic-input SHA256_MANIFEST ABS/private-draft ABS/synthetic-signing ABS/new-candidate
use std::path::Path;
use rp02_projection_synthetic::{cli_exit, install_bounded_panic_hook, io, model::Refusal, output, Result};

fn operation() -> Result<()> {
    let args = io::positional_args(5)?;
    let root = io::ReadRoot::open(Path::new(&args[0]), Some(io::INPUT_ROOT_NAME))?;
    let bound = io::manifest(&root, &args[1])?;
    let draft = io::read_draft(Path::new(&args[2]))?;
    let keys = io::ReadRoot::open(Path::new(&args[3]), Some(io::KEY_ROOT_NAME))?;
    keys.require_inventory(&["synthetic-ed25519-seed.bin".into()])?;
    let mut key_bytes = keys.read_slot("synthetic-ed25519-seed.bin", 32)?;
    let seed: [u8; 32] = key_bytes.as_slice().try_into().map_err(|_| Refusal::UnknownLayout)?;
    key_bytes.fill(0);
    let packet = output::sign_synthetic(&bound, draft, seed)?;
    io::stage_private(Path::new(&args[4]), &packet.entries())
}

fn main() { install_bounded_panic_hook(); cli_exit(operation()); }
