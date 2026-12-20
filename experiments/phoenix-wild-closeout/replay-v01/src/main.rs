use anyhow::{ensure, Context, Result};
use phoenix_wild_02::hunter_v2::{evaluate_v2, execute_hunter_v2, HunterV2Config, WorkspaceV2};
use phoenix_wild_02::schema::{
    validate_contract, SplitName, Track, Wild02QueryMeta, Wild02Regime, Wild02Split, Witnesses,
    Workload, BYTE_BUDGET, INTERNAL_POOL_CAP, ITEM_BUDGET, SHORTLIST_CAP,
};
use serde::{de::DeserializeOwned, Deserialize};
use serde_json::json;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Input {
    path: PathBuf,
    sha256: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Binding {
    workload: Input,
    witnesses: Input,
    split_manifest: Input,
    config: Input,
    query_metadata: Input,
}

#[derive(Deserialize)]
struct FrozenConfig {
    contract: String,
    frozen_primary_id: String,
    kleene_tau: f64,
    terminal_workload_sha256: String,
    terminal_witnesses_sha256: String,
}

#[derive(Deserialize)]
struct SplitManifest {
    splits: Vec<SplitRow>,
}

#[derive(Deserialize)]
struct SplitRow {
    split: String,
    seed: u64,
    passages: usize,
    queries: usize,
    ordinary_queries: usize,
    adversarial_queries: usize,
    workload_sha256: String,
    witnesses_sha256: String,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct QueryMetadata {
    query_id: String,
    track: Track,
    regime: String,
    subcase: String,
}

fn sha256(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

fn read_bound<T: DeserializeOwned>(input: &Input) -> Result<T> {
    let bytes =
        fs::read(&input.path).with_context(|| format!("Reading {}", input.path.display()))?;
    ensure!(sha256(&bytes) == input.sha256, "Input SHA-256 mismatch");
    Ok(serde_json::from_slice(&bytes)?)
}

fn metadata_for(
    workload: &Workload,
    rows: Vec<QueryMetadata>,
    split: &SplitRow,
) -> Result<BTreeMap<String, Wild02QueryMeta>> {
    let mut metadata = BTreeMap::new();
    let mut ordinary = 0;
    for row in rows {
        let regime = Wild02Regime::ALL
            .into_iter()
            .find(|regime| regime.code() == row.regime)
            .context("Unknown WILD-02 regime")?;
        ensure!(regime.track() == row.track, "Track and regime disagree");
        ordinary += usize::from(row.track == Track::Ordinary);
        let id = row.query_id;
        let value = Wild02QueryMeta {
            query_id: id.clone(),
            track: row.track,
            regime,
            subcase: row.subcase,
            template_id: String::new(),
            subject_entity: String::new(),
            object_entity: String::new(),
            org_namespace: String::new(),
            expected_valid_edges: 0,
        };
        ensure!(
            metadata.insert(id, value).is_none(),
            "Duplicate query metadata"
        );
    }
    ensure!(
        metadata.len() == workload.queries.len()
            && workload
                .queries
                .iter()
                .all(|query| metadata.contains_key(&query.id))
            && ordinary == split.ordinary_queries
            && metadata.len() - ordinary == split.adversarial_queries,
        "Query metadata coverage mismatch"
    );
    Ok(metadata)
}

fn write_new(path: &Path, value: &impl serde::Serialize) -> Result<()> {
    let mut output = BufWriter::new(File::options().create_new(true).write(true).open(path)?);
    serde_json::to_writer_pretty(&mut output, value)?;
    writeln!(output)?;
    output.flush()?;
    Ok(())
}

fn replay(binding_path: &Path, output: &Path) -> Result<()> {
    let binding_bytes = fs::read(binding_path)?;
    let binding: Binding = serde_json::from_slice(&binding_bytes)?;
    let workload: Workload = read_bound(&binding.workload)?;
    let witnesses: Witnesses = read_bound(&binding.witnesses)?;
    let config: FrozenConfig = read_bound(&binding.config)?;
    let manifest: SplitManifest = read_bound(&binding.split_manifest)?;
    let metadata = read_bound(&binding.query_metadata)?;
    let candidate = HunterV2Config::pcw_omega_v2();
    ensure!(
        config.contract == "phoenix.wild02.frozen-config/v1"
            && config.frozen_primary_id == candidate.id
            && config.kleene_tau == candidate.kleene_tau
            && config.terminal_workload_sha256 == binding.workload.sha256
            && config.terminal_witnesses_sha256 == binding.witnesses.sha256,
        "Frozen configuration identity mismatch"
    );
    let mut terminal = manifest
        .splits
        .iter()
        .filter(|row| row.split == "terminal_wild");
    let row = terminal.next().context("Missing terminal split identity")?;
    ensure!(
        terminal.next().is_none()
            && row.workload_sha256 == binding.workload.sha256
            && row.witnesses_sha256 == binding.witnesses.sha256
            && row.queries == workload.queries.len()
            && row.passages == workload.passages.len(),
        "Frozen split identity mismatch"
    );
    validate_contract(&workload, &witnesses)?;
    ensure!(
        workload.item_budget == ITEM_BUDGET
            && workload.byte_budget == BYTE_BUDGET
            && workload.shortlist_cap == SHORTLIST_CAP,
        "Workload budget differs from the frozen evaluator"
    );
    let query_meta = metadata_for(&workload, metadata, row)?;
    let split = Wild02Split {
        split: SplitName::Terminal,
        seed: row.seed,
        workload,
        witnesses,
        query_meta,
        gold_edges: Vec::new(),
        entity_vocab: Default::default(),
        template_vocab: Default::default(),
        source_vocab: Default::default(),
        family_vocab: Default::default(),
    };
    ensure!(!output.try_exists()?, "Replay destination already exists");
    let parent = output
        .parent()
        .filter(|path| !path.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    let parent = parent.canonicalize()?;
    let workspace = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../..")
        .canonicalize()?;
    ensure!(
        !parent.starts_with(workspace),
        "Use an output directory outside the source workspace"
    );
    let output = parent.join(
        output
            .file_name()
            .context("Replay destination requires a name")?,
    );
    fs::create_dir(&output)?;
    let workspace = WorkspaceV2::build(&split)?;
    let mut scratch = workspace.new_scratch();
    let mut hits = Vec::with_capacity(INTERNAL_POOL_CAP);
    let (metrics, decisions) = evaluate_v2(
        &workspace,
        &candidate.id,
        &candidate.description,
        0,
        |query, depth| {
            execute_hunter_v2(
                &candidate,
                &workspace,
                query,
                depth,
                &mut scratch,
                &mut hits,
            )
        },
    )?;
    let decisions_path = output.join("decisions.json");
    let metrics_path = output.join("metrics.json");
    write_new(&decisions_path, &decisions)?;
    write_new(&metrics_path, &metrics)?;
    write_new(
        &output.join("replay-receipt.json"),
        &json!({
            "schema": "phoenix.wild02.primary-replay.v1",
            "system": candidate.id,
            "split": split.split.as_str(),
            "historical_comparison_performed": false,
            "primary_depth": split.workload.primary_depth,
            "primary_records": decisions.len(),
            "binding_sha256": sha256(&binding_bytes),
            "input_sha256": {
                "workload": binding.workload.sha256,
                "witnesses": binding.witnesses.sha256,
                "split_manifest": binding.split_manifest.sha256,
                "config": binding.config.sha256,
                "query_metadata": binding.query_metadata.sha256,
            },
            "binary_sha256": sha256(&fs::read(std::env::current_exe()?)?),
            "decisions_sha256": sha256(&fs::read(decisions_path)?),
            "metrics_sha256": sha256(&fs::read(metrics_path)?),
        }),
    )
}

fn main() -> Result<()> {
    let mut args = std::env::args_os().skip(1);
    let binding = args
        .next()
        .context("Usage: wild02-preserved-replay BINDING OUTPUT")?;
    let output = args.next().context("Missing output directory")?;
    ensure!(args.next().is_none(), "Unexpected argument");
    replay(Path::new(&binding), Path::new(&output))
}
