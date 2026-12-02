use std::{
    env, fs,
    io::{self, Write},
    path::Path,
    process::ExitCode,
};
use wtns_verify::{Request, authority::Trust, strict_json, verify};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args_os().skip(1);
    let (Some(command), Some(request)) = (args.next(), args.next()) else {
        return Err(
            "usage: wtns-verify-hardened verify <request.json> [trusted-issuers.json trusted-sha256]".into(),
        );
    };
    if command != "verify" {
        return Err("expected verify".into());
    }
    let path = Path::new(&request);
    let input: Request = strict_json::parse(&fs::read(path)?)?;
    let trust: Option<Trust> = args
        .next()
        .map(|name| {
            let expected = args
                .next()
                .and_then(|t| t.into_string().ok())
                .ok_or("trusted registry requires an out-of-band digest")?;
            let bytes = fs::read(name)?;
            if wtns_verify::source::digest(&bytes) != expected {
                return Err("trusted registry digest mismatch".into());
            }
            Ok::<_, Box<dyn std::error::Error>>(strict_json::parse(&bytes)?)
        })
        .transpose()?;
    if args.next().is_some() {
        return Err("unexpected argument".into());
    }
    let value = verify(
        input,
        path.parent().unwrap_or_else(|| Path::new(".")),
        trust.as_ref(),
    )?;
    let mut out = io::stdout().lock();
    serde_json::to_writer_pretty(&mut out, &value)?;
    writeln!(out)?;
    Ok(())
}

fn main() -> ExitCode {
    if let Err(error) = run() {
        eprintln!("wtns-verify-hardened: {error}");
        ExitCode::FAILURE
    } else {
        ExitCode::SUCCESS
    }
}
