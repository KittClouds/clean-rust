use std::{env, fs, io, path::Path, process::ExitCode};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args_os().skip(1);
    let (Some(command), Some(file), None) = (args.next(), args.next(), args.next()) else {
        return Err("usage: wtns-scope compare <scoped-request.json>".into());
    };
    if command != "compare" {
        return Err("usage: wtns-scope compare <scoped-request.json>".into());
    }
    let path = Path::new(&file);
    let request = serde_json::from_slice(&fs::read(path)?)?;
    let output = wtns::compare_scoped(request, path.parent().unwrap_or(Path::new(".")))?;
    let mut stdout = io::stdout().lock();
    serde_json::to_writer_pretty(&mut stdout, &output)?;
    use io::Write;
    writeln!(stdout)?;
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("wtns-scope: {error}");
            ExitCode::FAILURE
        }
    }
}
