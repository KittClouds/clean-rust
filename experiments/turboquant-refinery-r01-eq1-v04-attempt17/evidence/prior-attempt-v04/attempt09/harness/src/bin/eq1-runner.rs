use std::io::{self, BufRead, Write};
use std::path::PathBuf;
use std::time::Instant;

use anyhow::{bail, Result};
use turboquant_r01_eq1_harness::fixtures::{self, Geometry};
use turboquant_r01_eq1_harness::{
    bench, encode, fingerprint, make_pool, verify, Treatment,
};

fn main() -> Result<()> {
    let mut args = std::env::args().skip(1);
    match args.next().as_deref() {
        Some("fixtures") => {
            let output = required_path(args.next(), "fixture output path")?;
            verify::freeze_fixture_manifest(&output)?;
            eprintln!("fixture manifest written: {}", output.display());
        }
        Some("verify") => {
            let output = required_path(args.next(), "verification output path")?;
            verify::run_verification(&output)?;
            eprintln!("verification passed: {}", output.display());
        }
        Some("timing") => {
            let manifest = required_path(args.next(), "fixture manifest")?;
            let output = required_path(args.next(), "timing output path")?;
            let extended = args.next().as_deref() == Some("--extended");
            let count = bench::run_timing(&manifest, &output, extended)?;
            eprintln!("timing records written: {count}");
        }
        Some("lifecycle") => {
            let manifest = required_path(args.next(), "fixture manifest")?;
            let output = required_path(args.next(), "lifecycle output path")?;
            let artifacts = required_path(args.next(), "artifact output directory")?;
            let count = turboquant_r01_eq1_harness::lifecycle::run_lifecycle(
                &manifest, &output, &artifacts,
            )?;
            eprintln!("lifecycle records written: {count}");
        }
        Some("phases") => {
            let manifest = required_path(args.next(), "fixture manifest")?;
            let output = required_path(args.next(), "phase output path")?;
            let count = turboquant_r01_eq1_harness::phases::run_phase_profile(
                &manifest, &output,
            )?;
            eprintln!("phase records written: {count}");
        }
        Some("memory") => run_memory(args.collect())?,
        _ => bail!("usage: eq1-runner <fixtures|verify|timing|lifecycle|phases|memory> ..."),
    }
    Ok(())
}

fn run_memory(args: Vec<String>) -> Result<()> {
    if args.len() != 6 {
        bail!("usage: eq1-runner memory <fixture-manifest> <baseline|direct> <rows> <bits> <workers> <geometry>");
    }
    let manifest = verify::load_fixture_manifest(PathBuf::from(&args[0]).as_path())?;
    let treatment = match args[1].as_str() {
        "baseline" => Treatment::Baseline,
        "direct" => Treatment::Direct,
        _ => bail!("unknown treatment"),
    };
    let rows = args[2].parse::<usize>()?;
    let bits = args[3].parse::<u8>()?;
    let workers = args[4].parse::<usize>()?;
    let geometry = parse_geometry(&args[5])?;
    let vectors = verify::fixture_input(&manifest, geometry, rows)?;
    let input_hash = fixtures::hash_vectors(&vectors);
    let pool = make_pool(workers)?;
    pool.install(|| rayon::current_num_threads());

    println!("READY");
    io::stdout().flush()?;
    let mut command = String::new();
    io::stdin().lock().read_line(&mut command)?;
    if command.trim() != "GO" {
        bail!("memory sample not released with GO");
    }
    let (result, elapsed) = pool.install(|| {
        let start = Instant::now();
        let result = encode(treatment, &vectors, rows, 768, bits);
        (result, start.elapsed())
    });
    let encoded = result?;
    let output = fingerprint(treatment, &encoded);
    let value = serde_json::json!({
        "schema": "tq-eq1-process-memory-sample/v1",
        "treatment": treatment.id(),
        "geometry": geometry.id(),
        "rows": rows,
        "dimension": 768,
        "bits": bits,
        "workers": workers,
        "input_blake3": input_hash,
        "elapsed_ns": elapsed.as_nanos(),
        "output": output,
    });
    println!("{}", serde_json::to_string(&value)?);
    Ok(())
}

fn parse_geometry(value: &str) -> Result<Geometry> {
    match value {
        "isotropic" => Ok(Geometry::Isotropic),
        "clustered" => Ok(Geometry::Clustered),
        "anisotropic" => Ok(Geometry::Anisotropic),
        "near_tied" => Ok(Geometry::NearTied),
        _ => bail!("unknown geometry: {value}"),
    }
}

fn required_path(value: Option<String>, name: &str) -> Result<PathBuf> {
    value.map(PathBuf::from).ok_or_else(|| anyhow::anyhow!("missing {name}"))
}
