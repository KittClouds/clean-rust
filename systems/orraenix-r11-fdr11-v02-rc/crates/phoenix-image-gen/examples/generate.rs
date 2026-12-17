//! Runs one generation through the same code path Phoenix will use, with no UI.
//!
//! generate --runtime <sd-cli.exe> --models <dir> --out <file.png> --prompt "..."
//!          [--seed N] [--steps N] [--size N] [--encoder cpu|gpu]
//!          [--verify full|size] [--cancel-after-secs N]
//!          [--free-ram-mib N] [--free-vram-mib N]
use phoenix_image_gen::{
    start, verify_models, EncoderPlacement, HashMode, JobOutcome, Runtime, Settings, PINS,
};
use std::path::PathBuf;
use std::time::{Duration, Instant};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    let mut runtime = None;
    let mut models = None;
    let mut out = None;
    let mut settings = Settings::default();
    let mut verify = HashMode::SizeOnly;
    let mut cancel_after: Option<u64> = None;
    let mut free_ram = 16_000_u64;
    let mut free_vram = 10_000_u64;
    while let Some(flag) = args.next() {
        let mut value = || args.next().ok_or_else(|| format!("{flag} needs a value"));
        match flag.as_str() {
            "--runtime" => runtime = Some(PathBuf::from(value()?)),
            "--models" => models = Some(PathBuf::from(value()?)),
            "--out" => out = Some(PathBuf::from(value()?)),
            "--prompt" => settings.prompt = value()?,
            "--seed" => settings.seed = value()?.parse()?,
            "--steps" => settings.steps = value()?.parse()?,
            "--size" => {
                let size: u32 = value()?.parse()?;
                settings.width = size;
                settings.height = size;
            }
            "--encoder" => {
                settings.encoder = match value()?.as_str() {
                    "cpu" => EncoderPlacement::Cpu,
                    "gpu" => EncoderPlacement::Gpu,
                    other => return Err(format!("unknown encoder {other}").into()),
                }
            }
            "--verify" => {
                verify = match value()?.as_str() {
                    "full" => HashMode::Full,
                    "size" => HashMode::SizeOnly,
                    other => return Err(format!("unknown verify mode {other}").into()),
                }
            }
            "--cancel-after-secs" => cancel_after = Some(value()?.parse()?),
            "--free-ram-mib" => free_ram = value()?.parse()?,
            "--free-vram-mib" => free_vram = value()?.parse()?,
            other => return Err(format!("unknown argument {other}").into()),
        }
    }
    let runtime = Runtime {
        sd_cli: runtime.ok_or("--runtime is required")?,
        model_dir: models.clone().unwrap_or_default(),
    };
    let out = out.ok_or("--out is required")?;

    let started = Instant::now();
    let verified = verify_models(&runtime.model_dir, &PINS, verify)?;
    println!(
        "models: {} files verified ({:?}) in {:.1}s",
        verified.files.len(),
        verified.state,
        started.elapsed().as_secs_f32()
    );

    let mut job = start(&runtime, &verified, &settings, &out, free_ram, free_vram)?;
    println!("started: seed {} {}x{} {} steps, encoder {:?}", settings.seed, settings.width, settings.height, settings.steps, settings.encoder);
    let job_started = Instant::now();
    let mut cancelled = false;
    loop {
        for reading in job.progress() {
            println!("  step {}/{} {:.2}s/step", reading.step, reading.total, reading.seconds_per_step);
        }
        if let Some(limit) = cancel_after {
            if !cancelled && job_started.elapsed() >= Duration::from_secs(limit) {
                println!("cancelling after {:.1}s", job_started.elapsed().as_secs_f32());
                job.cancel()?;
                cancelled = true;
            }
        }
        if job.finished() {
            break;
        }
        std::thread::sleep(Duration::from_millis(250));
    }
    for reading in job.progress() {
        println!("  step {}/{} {:.2}s/step", reading.step, reading.total, reading.seconds_per_step);
    }

    match job.wait()? {
        JobOutcome::Completed(receipt) => {
            println!("completed in {} ms", receipt.elapsed_ms);
            println!("output: {} ({} bytes, {}x{})", receipt.output.file, receipt.output.bytes, receipt.output.width, receipt.output.height);
            println!("receipt: {}", out.with_extension("json").display());
        }
        JobOutcome::Cancelled => println!("cancelled; partial output removed"),
        JobOutcome::Failed { code, tail } => {
            println!("failed (exit {code:?})");
            for line in tail {
                println!("  | {line}");
            }
            return Err("generation failed".into());
        }
    }
    Ok(())
}
