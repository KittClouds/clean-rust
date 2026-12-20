use std::{env, fs, io, path::Path, process::ExitCode};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let args: Vec<_> = env::args_os().skip(1).collect();
    if args.len() != 2 || args[0] != "compare" {
        return Err("usage: wtns-markdown compare <request.json>".into());
    }
    let path = Path::new(&args[1]);
    let request = serde_json::from_slice(&fs::read(path)?)?;
    let result = wtns::compare_markdown(request, path.parent().unwrap_or(Path::new(".")))?;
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
            eprintln!("wtns-markdown: {error}");
            ExitCode::FAILURE
        }
    }
}
