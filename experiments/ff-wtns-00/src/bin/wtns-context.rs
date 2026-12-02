use std::{env, fs, io, path::Path, process::ExitCode};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args_os().skip(1);
    let (Some(command), Some(path), None) = (args.next(), args.next(), args.next()) else {
        return Err("usage: wtns-context compare <request.json>".into());
    };
    if command != "compare" {
        return Err("usage: wtns-context compare <request.json>".into());
    }
    let path = Path::new(&path);
    let request = serde_json::from_slice(&fs::read(path)?)?;
    let result = wtns::compare_contextual(request, path.parent().unwrap_or(Path::new(".")))?;
    let mut stdout = io::stdout().lock();
    serde_json::to_writer_pretty(&mut stdout, &result)?;
    use io::Write;
    writeln!(stdout)?;
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("wtns-context: {error}");
            ExitCode::FAILURE
        }
    }
}
