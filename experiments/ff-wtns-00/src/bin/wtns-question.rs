use std::{env, fs, io, path::Path, process::ExitCode};

fn run() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = env::args_os().skip(1);
    let (Some(command), Some(file), None) = (args.next(), args.next(), args.next()) else {
        return Err("usage: wtns-question compare <question-request.json>".into());
    };
    if command != "compare" {
        return Err("usage: wtns-question compare <question-request.json>".into());
    }
    let path = Path::new(&file);
    let request = serde_json::from_slice(&fs::read(path)?)?;
    let result = wtns::compare_question(request, path.parent().unwrap_or(Path::new(".")))?;
    let mut stdout = io::stdout().lock();
    use io::Write;
    serde_json::to_writer_pretty(&mut stdout, &result)?;
    writeln!(stdout)?;
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("wtns-question: {error}");
            ExitCode::FAILURE
        }
    }
}
