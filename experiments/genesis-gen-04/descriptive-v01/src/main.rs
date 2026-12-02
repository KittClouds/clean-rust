use genesis_gen04_descriptive_v01::{analyze, synthetic_fixture};
use std::env;
use std::io::{self, Write};
use std::process::ExitCode;

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.as_slice() == ["--version"] {
        println!("genesis-gen04-descriptive-v01");
        return ExitCode::SUCCESS;
    }
    if args.as_slice() == ["--dev-synthetic-report"] {
        let report = match analyze(&synthetic_fixture()) {
            Ok(report) => report,
            Err(error) => {
                eprintln!("SYNTHETIC_REPORT_FAILED: {error}");
                return ExitCode::FAILURE;
            }
        };
        let stdout = io::stdout();
        let mut lock = stdout.lock();
        if let Err(error) = serde_json::to_writer_pretty(&mut lock, &report)
            .and_then(|()| lock.write_all(b"\n").map_err(serde_json::Error::io))
        {
            eprintln!("REPORT_WRITE_FAILED: {error}");
            return ExitCode::FAILURE;
        }
        return ExitCode::SUCCESS;
    }
    if args.as_slice() == ["--run-prospective"] {
        eprintln!("HARD_STOP: descriptive-v01 has no prospective loader; exact revised lock, dual-scientist concurrence, and separate owner release grant are required.");
        return ExitCode::from(2);
    }
    eprintln!(
        "This build supports only a synthetic reporting smoke. It has no prospective input loader."
    );
    eprintln!("Usage: genesis-gen04-descriptive-v01 --version | --dev-synthetic-report | --run-prospective");
    ExitCode::from(2)
}
