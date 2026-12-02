use genesis_gen04_descriptive_v01 as estimands;
use genesis_gen04_descriptive_v02_ai_track2::residual_atlas::{self, PrimaryFreezeReceipt};
use genesis_gen04_descriptive_v02_ai_track2::{alloc_audit::CountingAlloc, gates, runner};
use serde::Serialize;
use std::env;
use std::fs::OpenOptions;
use std::io::{self, Write};
use std::path::PathBuf;
use std::process::ExitCode;

#[global_allocator]
static GLOBAL: CountingAlloc = CountingAlloc;

#[derive(Serialize)]
struct ExecutionEnvelope<T> {
    schema: &'static str,
    grant_id: String,
    gate_receipt: gates::GateReceipt,
    prospective_inputs_opened_after_release_gate: bool,
    prospective_input_hashes_verified: bool,
    track1_input_sha256: String,
    track2_input_sha256: String,
    role_isolation_receipt_sha256: String,
    campaign: T,
}

#[derive(Serialize)]
struct SyntheticEnvelope<T> {
    schema: &'static str,
    disposition: &'static str,
    prospective_inputs_opened: bool,
    synthetic_fixture_only: bool,
    campaign: T,
}

fn arg(args: &[String], key: &str) -> anyhow::Result<PathBuf> {
    let i = args
        .iter()
        .position(|a| a == key)
        .ok_or_else(|| anyhow::anyhow!("MISSING_ARGUMENT:{key}"))?;
    let value = args
        .get(i + 1)
        .ok_or_else(|| anyhow::anyhow!("MISSING_ARGUMENT_VALUE:{key}"))?;
    Ok(PathBuf::from(value))
}

fn run_authorized(args: &[String]) -> anyhow::Result<()> {
    let lock_path = arg(args, "--lock")?;
    let grant_path = arg(args, "--grant")?;
    let protocol_path = arg(args, "--protocol")?;
    let source_manifest_path = arg(args, "--source-manifest")?;
    let role_isolation_receipt_path = arg(args, "--role-isolation-receipt")?;
    let forecast_receipt_path = arg(args, "--forecast-receipt")?;
    let preflight_receipt_path = arg(args, "--preflight-receipt")?;
    let track1_path = arg(args, "--track1")?;
    let track2_path = arg(args, "--track2")?;
    let output_path = arg(args, "--out")?;

    // This verifies the exact final lock, Owner grant, concurrence, executable,
    // protocol, source manifest and custody/preflight receipts before input bytes are read.
    let (lock, grant, gate_receipt) = gates::authorize_before_input_read(
        &lock_path,
        &grant_path,
        &protocol_path,
        &source_manifest_path,
        &role_isolation_receipt_path,
        &forecast_receipt_path,
        &preflight_receipt_path,
    )?;
    let output_path = gates::validate_private_output(&output_path, &grant)?;

    // The first prospective reads occur only after the exact binding gate succeeds.
    let track1_bytes = gates::read_bound_input(&track1_path, &lock.track1_input_sha256)?;
    let track2_bytes = gates::read_bound_input(&track2_path, &lock.track2_input_sha256)?;
    let track1: runner::Track1Bundle = serde_json::from_slice(&track1_bytes)?;
    let track2: genesis_gen04_descriptive_v02_ai_track2::track2::Track2Bundle =
        serde_json::from_slice(&track2_bytes)?;
    anyhow::ensure!(
        track2.role_isolation_receipt_sha256 == lock.role_isolation_receipt_sha256,
        "TRACK2_ROLE_ISOLATION_RECEIPT_DIFFERS_FROM_RELEASE_BINDING"
    );
    runner::verify_bundle_metadata(&track1, &track2)?;
    let campaign = runner::execute_descriptive(&track1, &track2)?;
    let envelope = ExecutionEnvelope {
        schema: "genesis_gen.gen04_descriptive_ai_track2_execution_receipt/v1",
        grant_id: grant.grant_id.clone(),
        gate_receipt,
        prospective_inputs_opened_after_release_gate: true,
        prospective_input_hashes_verified: true,
        track1_input_sha256: gates::sha256(&track1_bytes),
        track2_input_sha256: gates::sha256(&track2_bytes),
        role_isolation_receipt_sha256: lock.role_isolation_receipt_sha256.clone(),
        campaign,
    };
    let bytes = serde_json::to_vec_pretty(&envelope)?;
    let mut out = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(&output_path)?;
    out.write_all(&bytes)?;
    out.write_all(b"\n")?;
    out.sync_all()?;
    Ok(())
}

fn build_residual_atlas_command(args: &[String]) -> anyhow::Result<()> {
    let freeze_path = arg(args, "--freeze-receipt")?;
    let primary_path = arg(args, "--primary-report")?;
    let output_path = arg(args, "--out")?;
    let freeze_bytes = std::fs::read(&freeze_path)?;
    let freeze: PrimaryFreezeReceipt = serde_json::from_slice(&freeze_bytes)?;
    anyhow::ensure!(
        freeze.schema == "genesis_gen.gen04_primary_freeze_receipt/v1",
        "PRIMARY_FREEZE_RECEIPT_SCHEMA_MISMATCH"
    );
    anyhow::ensure!(
        freeze.status == "PRIMARY_PACKAGE_FROZEN" && freeze.primary_outcomes_unchanged,
        "PRIMARY_PACKAGE_NOT_FROZEN"
    );
    let private_root = PathBuf::from(&freeze.private_output_root);
    let primary_path = gates::validate_private_input_under_root(&primary_path, &private_root)?;
    let output_path = gates::validate_private_output_under_root(&output_path, &private_root)?;
    // Only after the freeze receipt is admitted do we read/hash and parse the primary outcome package.
    let primary_bytes = std::fs::read(&primary_path)?;
    let atlas = residual_atlas::build_atlas(&primary_bytes, &freeze_bytes)?;
    let bytes = serde_json::to_vec_pretty(&atlas)?;
    let mut out = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)?;
    out.write_all(&bytes)?;
    out.write_all(b"\n")?;
    out.sync_all()?;
    Ok(())
}

fn run_full_synthetic_command(args: &[String]) -> anyhow::Result<()> {
    let output_path = arg(args, "--out")?;
    anyhow::ensure!(
        output_path.is_absolute(),
        "SYNTHETIC_OUTPUT_PATH_MUST_BE_ABSOLUTE"
    );
    anyhow::ensure!(
        !output_path.exists(),
        "OUTPUT_ALREADY_EXISTS_REFUSE_OVERWRITE"
    );
    let (track1, track2) =
        genesis_gen04_descriptive_v02_ai_track2::synthetic::full_runner_fixture();
    let campaign = runner::execute_descriptive(&track1, &track2)?;
    anyhow::ensure!(
        !campaign.inferential_classifications_emitted,
        "SYNTHETIC_CAMPAIGN_EMITTED_INFERENCE"
    );
    let envelope = SyntheticEnvelope {
        schema: "genesis_gen.gen04_synthetic_development_report/v1",
        disposition: "SYNTHETIC_FIXTURE_ONLY_NOT_EVIDENCE_OF_GENERALIZATION",
        prospective_inputs_opened: false,
        synthetic_fixture_only: true,
        campaign,
    };
    let bytes = serde_json::to_vec_pretty(&envelope)?;
    let mut out = OpenOptions::new()
        .write(true)
        .create_new(true)
        .open(output_path)?;
    out.write_all(&bytes)?;
    out.write_all(b"\n")?;
    out.sync_all()?;
    Ok(())
}

fn write_json<T: Serialize>(value: &T) -> anyhow::Result<()> {
    let stdout = io::stdout();
    let mut lock = stdout.lock();
    serde_json::to_writer_pretty(&mut lock, value)?;
    lock.write_all(b"\n")?;
    Ok(())
}

fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    let result = if args.as_slice() == ["--version"] {
        println!("genesis-gen04-descriptive-v02-ai-track2");
        return ExitCode::SUCCESS;
    } else if args.as_slice() == ["--verify-frozen-arms"] {
        runner::verify_frozen_arms().and_then(|rows| write_json(&rows))
    } else if args.as_slice() == ["--dev-synthetic-report"] {
        estimands::analyze(&estimands::synthetic_fixture())
            .map_err(anyhow::Error::msg)
            .and_then(|report| write_json(&report))
    } else if args.first().is_some_and(|a| a == "--build-residual-atlas") {
        build_residual_atlas_command(&args)
    } else if args.first().is_some_and(|a| a == "--dev-full-synthetic") {
        run_full_synthetic_command(&args)
    } else if args.first().is_some_and(|a| a == "--run-prospective") {
        run_authorized(&args)
    } else {
        eprintln!("This build accepts only frozen-arm verification, a synthetic reporting smoke, or an exactly hash-bound authorized run.");
        eprintln!("Usage: --version | --verify-frozen-arms | --dev-synthetic-report | --dev-full-synthetic --out FILE | --build-residual-atlas --freeze-receipt FILE --primary-report FILE --out FILE | --run-prospective --lock FILE --grant FILE --protocol FILE --source-manifest FILE --role-isolation-receipt FILE --forecast-receipt FILE --preflight-receipt FILE --track1 FILE --track2 FILE --out FILE");
        return ExitCode::from(2);
    };
    match result {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("RUN_BLOCKED_OR_FAILED: {error:#}");
            ExitCode::from(2)
        }
    }
}
