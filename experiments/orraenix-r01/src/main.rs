use orraenix_workspace::{HostConfig, Workspace, fixture, protocol};
use std::{io, path::PathBuf};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    let mode = args
        .next()
        .ok_or("use serve <host-config> or fixture <new-directory>")?;
    let path = PathBuf::from(args.next().ok_or("path required")?);
    if args.next().is_some() {
        return Err("unexpected argument".into());
    }
    match mode.to_str() {
        Some("serve") => {
            let cfg: HostConfig = serde_json::from_slice(&std::fs::read(path)?)?;
            let mut workspace = Workspace::open(cfg)?;
            protocol::serve(&mut workspace, io::stdin().lock(), io::stdout().lock())?;
        }
        Some("fixture") => fixture::create_with_numerical_pipe(
            &path,
            std::env::var("ORRAENIX_FIXTURE_NUMERICAL_PIPE").ok(),
        )?,
        _ => return Err("unknown mode".into()),
    }
    Ok(())
}
fn main() {
    if let Err(e) = run() {
        eprintln!("{e}");
        std::process::exit(1);
    }
}
