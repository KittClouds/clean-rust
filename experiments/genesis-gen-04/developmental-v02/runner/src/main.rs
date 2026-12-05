use anyhow::{ensure, Context, Result};
use genesis_gen04_descriptive_v02_ai_track2::{
    alloc_audit::{self, AllocStats, CountingAlloc},
    runner, synthetic,
};
use serde::Serialize;
use sha2::{Digest, Sha256};
use std::env;
use std::fs::{self, OpenOptions};
use std::hint::black_box;
use std::io::Write;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

#[global_allocator]
static GLOBAL: CountingAlloc = CountingAlloc;

#[derive(Clone, Debug, Serialize)]
struct AllocationControl {
    schema: &'static str,
    allocation_positive_control: AllocStats,
    allocation_free_control: AllocStats,
    positive_control_passed: bool,
    free_control_passed: bool,
}

#[derive(Serialize)]
struct InputValidationReceipt {
    schema: &'static str,
    track1_input_path: String,
    track1_input_sha256: String,
    worlds: usize,
    queries: usize,
    passages: usize,
    contender_identity:
        Vec<genesis_gen04_descriptive_v02_ai_track2::frozen_arms::VerifiedContenderManifestRow>,
    inferential_classifications_emitted: bool,
}

#[derive(Serialize)]
struct DevelopmentalEnvelope<'a> {
    schema: &'static str,
    disposition: &'static str,
    run_id: &'a str,
    recorded_unix_ms: u128,
    track1_input_path: String,
    track1_input_sha256: String,
    executable_path: String,
    executable_sha256: String,
    track2_disposition: &'static str,
    allocation_instrumentation: AllocationControl,
    track1_descriptive:
        &'a genesis_gen04_descriptive_v02_ai_track2::estimands_v01::DescriptiveReport,
    track1_cases: &'a [runner::QueryCase],
    resource_telemetry: Vec<runner::ArmResourceTelemetry>,
    regime_summaries: Vec<genesis_gen04_descriptive_v02_ai_track2::reporting::RegimeSummary>,
    resource_gate_summaries:
        Vec<genesis_gen04_descriptive_v02_ai_track2::reporting::ResourceGateSummary>,
    semantic_guard_summaries:
        Vec<genesis_gen04_descriptive_v02_ai_track2::reporting::SemanticGuardSummary>,
    frozen_contender_identity:
        &'a [genesis_gen04_descriptive_v02_ai_track2::frozen_arms::VerifiedContenderManifestRow],
    inferential_classifications_emitted: bool,
}

fn gen04_root() -> Result<PathBuf> {
    Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(Path::parent)
        .context("developmental V02 runner must remain under experiments/genesis-gen-04")?
        .canonicalize()
        .context("canonicalize GEN-04 root")
}

fn approved_root(name: &str) -> Result<PathBuf> {
    let root = gen04_root()?;
    let path = root
        .join(name)
        .canonicalize()
        .with_context(|| format!("approved developmental directory is missing: {name}"))?;
    ensure!(
        path.starts_with(&root),
        "DEVELOPMENTAL_ROOT_ESCAPES_GEN04:{name}"
    );
    Ok(path)
}

fn approved_input(path: &Path) -> Result<PathBuf> {
    let root = approved_root("developmental-inputs")?;
    let input = path.canonicalize().context("canonicalize Track I input")?;
    ensure!(input.is_file(), "TRACK1_INPUT_NOT_A_FILE");
    ensure!(
        input.starts_with(&root),
        "TRACK1_INPUT_OUTSIDE_DEVELOPMENTAL_ROOT"
    );
    Ok(input)
}

fn approved_output(path: &Path) -> Result<PathBuf> {
    let root = approved_root("developmental-results")?;
    let parent = path
        .parent()
        .context("output path must include a parent directory")?
        .canonicalize()
        .context("canonicalize output directory")?;
    ensure!(
        parent.starts_with(&root),
        "OUTPUT_OUTSIDE_DEVELOPMENTAL_ROOT"
    );
    let file_name = path.file_name().context("output filename is required")?;
    ensure!(
        file_name != "." && file_name != "..",
        "INVALID_OUTPUT_FILENAME"
    );
    let output = parent.join(file_name);
    ensure!(
        output.starts_with(&root),
        "OUTPUT_OUTSIDE_DEVELOPMENTAL_ROOT"
    );
    ensure!(!output.exists(), "OUTPUT_ALREADY_EXISTS_REFUSE_OVERWRITE");
    Ok(output)
}

fn sha256(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn arg(args: &[String], key: &str) -> Result<PathBuf> {
    let index = args
        .iter()
        .position(|value| value == key)
        .ok_or_else(|| anyhow::anyhow!("MISSING_ARGUMENT:{key}"))?;
    args.get(index + 1)
        .map(PathBuf::from)
        .ok_or_else(|| anyhow::anyhow!("MISSING_ARGUMENT_VALUE:{key}"))
}

fn allocation_control() -> Result<AllocationControl> {
    let (free_value, free) = alloc_audit::with_alloc_audit(|| black_box(17usize.wrapping_mul(31)));
    ensure!(free_value == 527, "ALLOCATION_FREE_CONTROL_VALUE_MISMATCH");
    let (positive_value, positive) = alloc_audit::with_alloc_audit(|| {
        let mut values = Vec::with_capacity(19);
        values.push(0x51A7u64);
        black_box(values)
    });
    ensure!(
        positive_value.as_slice() == [0x51A7],
        "ALLOCATION_POSITIVE_CONTROL_VALUE_MISMATCH"
    );
    let positive_passed = positive.alloc_calls > 0 && positive.allocated_bytes > 0;
    let free_passed = free.alloc_calls == 0 && free.realloc_calls == 0 && free.allocated_bytes == 0;
    ensure!(positive_passed, "ALLOCATION_POSITIVE_CONTROL_NOT_OBSERVED");
    ensure!(free_passed, "ALLOCATION_FREE_CONTROL_FALSE_POSITIVE");
    Ok(AllocationControl {
        schema: "genesis_gen.allocation_instrumentation_control/v1",
        allocation_positive_control: positive,
        allocation_free_control: free,
        positive_control_passed: positive_passed,
        free_control_passed: free_passed,
    })
}

fn validate_input(args: &[String]) -> Result<()> {
    let input_path = approved_input(&arg(args, "--track1")?)?;
    let input_bytes = fs::read(&input_path).context("read developmental Track I bundle")?;
    let input_sha256 = sha256(&input_bytes);
    let track1: runner::Track1Bundle =
        serde_json::from_slice(&input_bytes).context("parse developmental Track I bundle")?;
    let (_, synthetic_track2) = synthetic::full_runner_fixture();
    runner::verify_bundle_metadata(&track1, &synthetic_track2)?;
    let receipt = InputValidationReceipt {
        schema: "genesis_gen.gen04_dev_v02_input_validation/v1",
        track1_input_path: input_path.to_string_lossy().into_owned(),
        track1_input_sha256: input_sha256,
        worlds: track1.worlds.len(),
        queries: track1
            .worlds
            .iter()
            .map(|world| world.packet.queries.len())
            .sum(),
        passages: track1
            .worlds
            .iter()
            .map(|world| world.packet.passages.len())
            .sum(),
        contender_identity: runner::verify_frozen_arms()?,
        inferential_classifications_emitted: false,
    };
    println!("{}", serde_json::to_string_pretty(&receipt)?);
    Ok(())
}

fn run(args: &[String]) -> Result<()> {
    let input_path = approved_input(&arg(args, "--track1")?)?;
    let output_path = approved_output(&arg(args, "--out")?)?;
    let run_id = args
        .iter()
        .position(|value| value == "--run-id")
        .and_then(|index| args.get(index + 1))
        .context("MISSING_ARGUMENT:--run-id")?;
    ensure!(
        !run_id.is_empty()
            && run_id
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'),
        "INVALID_RUN_ID"
    );

    let instrumentation = allocation_control()?;
    let input_bytes = fs::read(&input_path).context("read developmental Track I bundle")?;
    let input_sha256 = sha256(&input_bytes);
    let track1: runner::Track1Bundle =
        serde_json::from_slice(&input_bytes).context("parse developmental Track I bundle")?;
    let (_, synthetic_track2) = synthetic::full_runner_fixture();
    let campaign = runner::execute_descriptive(&track1, &synthetic_track2)?;
    ensure!(
        !campaign.inferential_classifications_emitted,
        "INFERENTIAL_CLASSIFICATION_EMITTED"
    );

    let executable_path = env::current_exe().context("resolve executable path")?;
    let executable_bytes = fs::read(&executable_path).context("read own executable for hash")?;
    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .context("system clock is before UNIX epoch")?
        .as_millis();
    let report = DevelopmentalEnvelope {
        schema: "genesis_gen.gen04_developmental_v02_report/v1",
        disposition: "DEVELOPMENTAL_SYNTHETIC_KNOWN_EXPOSURE_NOT_INDEPENDENT_QUALIFICATION",
        run_id,
        recorded_unix_ms: now_ms,
        track1_input_path: input_path.to_string_lossy().into_owned(),
        track1_input_sha256: input_sha256,
        executable_path: executable_path.to_string_lossy().into_owned(),
        executable_sha256: sha256(&executable_bytes),
        track2_disposition: "DEFERRED; shared core synthetic fixture used internally and all Track II outputs excluded",
        allocation_instrumentation: instrumentation,
        track1_descriptive: &campaign.track1_descriptive,
        track1_cases: &campaign.track1_cases,
        resource_telemetry: campaign.resource_telemetry.iter().filter(|row| row.track == "TRACK_I").cloned().collect(),
        regime_summaries: campaign.regime_summaries.iter().filter(|row| row.track == "TRACK_I").cloned().collect(),
        resource_gate_summaries: campaign.resource_gate_summaries.iter().filter(|row| row.track == "TRACK_I").cloned().collect(),
        semantic_guard_summaries: campaign.semantic_guard_summaries.iter().filter(|row| row.track == "TRACK_I").cloned().collect(),
        frozen_contender_identity: &campaign.frozen_contender_identity,
        inferential_classifications_emitted: false,
    };
    let bytes = serde_json::to_vec_pretty(&report)?;
    let mut output = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&output_path)
        .context("create developmental report without overwrite")?;
    output.write_all(&bytes)?;
    output.write_all(b"\n")?;
    output.sync_all()?;
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    let result = if args.as_slice() == ["--version"] {
        println!("genesis-gen04-developmental-v02-runner");
        return;
    } else if args.as_slice() == ["--verify-frozen-arms"] {
        runner::verify_frozen_arms().and_then(|rows| {
            println!("{}", serde_json::to_string_pretty(&rows)?);
            Ok(())
        })
    } else if args.as_slice() == ["--verify-allocation-controls"] {
        allocation_control().and_then(|receipt| {
            println!("{}", serde_json::to_string_pretty(&receipt)?);
            Ok(())
        })
    } else if args
        .first()
        .is_some_and(|value| value == "--validate-track1")
    {
        validate_input(&args)
    } else if args
        .first()
        .is_some_and(|value| value == "--run-track1-developmental")
    {
        run(&args)
    } else {
        Err(anyhow::anyhow!("Usage: --version | --verify-frozen-arms | --verify-allocation-controls | --validate-track1 --track1 FILE | --run-track1-developmental --run-id ID --track1 FILE --out FILE"))
    };
    if let Err(error) = result {
        eprintln!("DEVELOPMENTAL_V02_RUN_BLOCKED_OR_FAILED: {error:#}");
        std::process::exit(2);
    }
}
