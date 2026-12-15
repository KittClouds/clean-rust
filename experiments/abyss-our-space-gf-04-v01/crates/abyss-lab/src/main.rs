use abyss_lab::{
    render_census_json, render_exact_control_json, render_fixture_bundle_json, verify_populations,
};
use std::{fs, path::Path, process::ExitCode};

fn write_result(directory: &Path, name: &str, content: String) -> Result<(), std::io::Error> {
    fs::write(directory.join(name), content)
}

fn run_all(directory: &Path) -> Result<ExitCode, std::io::Error> {
    fs::create_dir_all(directory)?;
    write_result(
        directory,
        "GF00-SYNTHETIC-CENSUS-V01.json",
        render_census_json(),
    )?;
    write_result(
        directory,
        "GF00-POPULATION-FIXTURES-V01.json",
        render_fixture_bundle_json(),
    )?;
    let (pairs, mismatches, edges) = verify_populations();
    let status = if mismatches == 0 { "pass" } else { "fail" };
    let receipt = format!(
        "{{\"schema\":\"abyss.gf01.reference-receipt.v1\",\"pairs_checked\":{},\"mismatches\":{},\"edges_examined\":{},\"status\":\"{}\"}}\n",
        pairs, mismatches, edges, status
    );
    write_result(directory, "GF01-REFERENCE-RECEIPT-V01.json", receipt)?;
    write_result(
        directory,
        "GF01-EXACT-DYADIC-CONTROLS-V01.json",
        render_exact_control_json(),
    )?;
    println!(
        "wrote four deterministic result files to {}",
        directory.display()
    );
    Ok(if mismatches == 0 {
        ExitCode::SUCCESS
    } else {
        ExitCode::from(1)
    })
}

fn main() -> ExitCode {
    let mut args = std::env::args().skip(1);
    match args.next().as_deref() {
        Some("all") => {
            let Some(directory) = args.next() else {
                eprintln!("usage: abyss-lab all <result-directory>");
                return ExitCode::from(2);
            };
            match run_all(Path::new(&directory)) {
                Ok(code) => code,
                Err(error) => {
                    eprintln!("could not write bounded results: {error}");
                    ExitCode::from(1)
                }
            }
        }
        Some("census") => {
            println!("{}", render_census_json());
            ExitCode::SUCCESS
        }
        Some("fixtures") => {
            println!("{}", render_fixture_bundle_json());
            ExitCode::SUCCESS
        }
        Some("verify") => {
            let (pairs, mismatches, edges) = verify_populations();
            println!(
                "{{\"schema\":\"abyss.gf01.reference-receipt.v1\",\"pairs_checked\":{},\"mismatches\":{},\"edges_examined\":{},\"status\":\"{}\"}}",
                pairs, mismatches, edges, if mismatches == 0 { "pass" } else { "fail" }
            );
            if mismatches == 0 {
                ExitCode::SUCCESS
            } else {
                ExitCode::from(1)
            }
        }
        Some("exact") => {
            println!("{}", render_exact_control_json());
            ExitCode::SUCCESS
        }
        _ => {
            eprintln!("usage: abyss-lab <all <result-directory>|census|fixtures|verify|exact>");
            ExitCode::from(2)
        }
    }
}
