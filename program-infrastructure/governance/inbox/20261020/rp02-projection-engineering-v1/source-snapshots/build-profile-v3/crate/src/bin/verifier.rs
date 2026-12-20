//! verifier ABS/synthetic-input SHA256_MANIFEST ABS/private-candidate
//! A trusted broker must verify its own immutable candidate and publish create-only afterward.
use std::path::Path;
use rp02_projection_synthetic::{cli_exit, install_bounded_panic_hook, io, output, Result};

fn operation() -> Result<()> {
    let args = io::positional_args(3)?;
    let root = io::ReadRoot::open(Path::new(&args[0]), Some(io::INPUT_ROOT_NAME))?;
    let bound = io::manifest(&root, &args[1])?;
    let packet = io::read_packet(Path::new(&args[2]))?;
    output::verify(&bound, &packet)
}

fn main() { install_bounded_panic_hook(); cli_exit(operation()); }
