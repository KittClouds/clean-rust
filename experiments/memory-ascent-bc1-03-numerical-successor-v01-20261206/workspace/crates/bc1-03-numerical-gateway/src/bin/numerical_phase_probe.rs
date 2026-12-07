//! Phase probe for the integrated numerical acquisition path.
//!
//! Runs the inherited II-02B population (4,096 rows, 768 dimensions, 16 queries) through the four
//! configurations the organ admits. Each query is answered by `acquire` and by `acquire_measured`,
//! and the two serialized answers are compared. The phase timings of the measured calls are reported
//! as percentiles. The same searches are then sent through the sibling MCP surface, so the protocol
//! envelope can be read against the organ's own total.
//!
//! Timings are single-host wall-clock readings on a shared machine. They describe where time goes.
//! They are not a performance acceptance and make no universal latency claim.

use std::{
    collections::HashSet,
    env, fs,
    path::{Path, PathBuf},
    process::ExitCode,
    time::{Duration, Instant},
};

use memory_ascent_bc1::{ChangeSet, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_first_breath::{
    inherited::{self, DIMENSION, ROWS, SOURCE_COUNT},
    mcp::McpServer,
};
use memory_ascent_vector::{
    AcquisitionMode, AcquisitionPhases, AcquisitionRequest, GenerationInput, Metric,
    NativeVectorOrgan, Normalization, NumericalSpace, OccurrenceInput, Profile, ReadPolicy,
    Retention, Role, build_generation, publish_generation,
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const TOP_K: usize = 10;
const DEPTH: usize = 64;
const REPEATS: usize = 5;
/// (configuration name, exact backing, bits per coordinate)
const CONFIGS: [(&str, bool, u8); 4] = [
    ("compressed-b2", false, 2),
    ("compressed-b4", false, 4),
    ("exact-b2", true, 2),
    ("exact-b4", true, 4),
];

struct Population<'a> {
    work: &'a Path,
    bytes: &'a [u8],
    spans: &'a [(u64, u64)],
    vectors: &'a [f32],
    queries: &'a [Vec<f32>],
}

#[derive(Default)]
struct PhaseSeries {
    total: Vec<u64>,
    metadata_integrity: Vec<u64>,
    currentness_read_set: Vec<u64>,
    search: Vec<u64>,
    refinement: Vec<u64>,
    permission_result: Vec<u64>,
}

impl PhaseSeries {
    fn push(&mut self, phases: AcquisitionPhases) {
        self.total.push(phases.total_ns);
        self.metadata_integrity.push(phases.metadata_integrity_ns);
        self.currentness_read_set
            .push(phases.currentness_read_set_ns);
        self.search.push(phases.search_ns);
        self.refinement.push(phases.refinement_ns);
        self.permission_result.push(phases.permission_result_ns);
    }

    fn summary(&self) -> Value {
        let total_mean = mean(&self.total).max(1.0);
        let phase = |values: &[u64]| {
            json!({
                "p50_us": micros(percentile(values, 0.5)),
                "p95_us": micros(percentile(values, 0.95)),
                "mean_us": mean(values) / 1000.0,
                "share_of_total_mean": mean(values) / total_mean,
            })
        };
        json!({
            "total": phase(&self.total),
            "metadata_integrity": phase(&self.metadata_integrity),
            "currentness_read_set": phase(&self.currentness_read_set),
            "search": phase(&self.search),
            "refinement": phase(&self.refinement),
            "permission_result": phase(&self.permission_result),
        })
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("numerical-phase-probe: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let mut work: Option<PathBuf> = None;
    let mut receipt: Option<PathBuf> = None;
    let mut args = env::args_os().skip(1);
    while let Some(argument) = args.next() {
        match argument.to_string_lossy().as_ref() {
            "--work" => {
                work = Some(PathBuf::from(
                    args.next().ok_or("--work requires a directory")?,
                ))
            }
            "--receipt" => {
                receipt = Some(PathBuf::from(
                    args.next().ok_or("--receipt requires a path")?,
                ))
            }
            other => return Err(format!("unknown argument: {other}")),
        }
    }
    let work = work.ok_or("--work is required")?;
    let receipt = receipt.ok_or("--receipt is required")?;
    fs::create_dir_all(work.join("scratch")).map_err(error_text)?;

    let bytes = inherited::source_bytes();
    let spans = inherited::intervals(&bytes);
    let vectors = inherited::vectors();
    let queries = inherited::queries();
    let population = Population {
        work: &work,
        bytes: &bytes,
        spans: &spans,
        vectors: &vectors,
        queries: &queries,
    };

    let mut configurations = Vec::new();
    for (name, exact, bits) in CONFIGS {
        let report = measure_config(&population, name, exact, bits)?;
        println!(
            "{name}: total p50 {:.1} us, mcp envelope p50 {:.1} us",
            report["modes"][0]["phases_us"]["total"]["p50_us"]
                .as_f64()
                .unwrap_or(0.0),
            report["mcp_surface"][0]["mcp_total_us"]["p50_us"]
                .as_f64()
                .unwrap_or(0.0),
        );
        configurations.push(report);
    }

    let document = json!({
        "receipt": "BC1-03-NUMERICAL-SUCCESSOR-PHASE-PROBE",
        "population": {
            "rows": ROWS,
            "dimension": DIMENSION,
            "sources": SOURCE_COUNT,
            "queries": queries.len(),
            "top_k": TOP_K,
            "depth": DEPTH,
        },
        "repeats_per_query": REPEATS,
        "host": "Windows 11 Pro build 26300, AMD Ryzen 7 5800X3D, shared with other processes, no Job object for this probe",
        "timing_scope": "per-phase wall-clock nanoseconds, reported in microseconds; a single run on one shared host",
        "phase_definitions": {
            "metadata_integrity": "passport, population and representation reads with digest and format checks",
            "currentness_read_set": "consumed source read-set, active pointer and the verdict",
            "search": "approximate scan, or the shortlist scan in refined mode",
            "refinement": "exact f32 rescoring of the shortlist; zero for approximate",
            "permission_result": "residual: permission filtering, hit construction and response assembly",
        },
        "configurations": configurations,
        "claims": [],
        "not_claimed": [
            "no universal latency figure",
            "no performance acceptance",
            "no change to the answer: every measured call is compared with acquire",
        ],
    });
    let text = serde_json::to_string_pretty(&document).map_err(error_text)?;
    fs::write(&receipt, format!("{text}\n")).map_err(error_text)?;
    println!("receipt written: {}", receipt.display());
    Ok(())
}

fn measure_config(
    population: &Population<'_>,
    name: &str,
    exact: bool,
    bits: u8,
) -> Result<Value, String> {
    let store = population.work.join(format!("{name}.sqlite"));
    let mut organ = NativeVectorOrgan::open(&store).map_err(error_text)?;
    let sources = create_sources(organ.database_mut(), population.bytes)?;
    let space = space_contract();
    let space_id = space.id().map_err(error_text)?;
    let input = GenerationInput {
        label: format!("phase-probe-{name}"),
        space,
        bits,
        retention: if exact {
            Retention::ExactBacked
        } else {
            Retention::CompressedOnly
        },
        occurrences: occurrences(&sources, population.spans),
        vectors: population.vectors.to_vec(),
    };
    let built = build_generation(organ.database(), &input, &population.work.join("scratch"))
        .map_err(error_text)?;
    let receipt = publish_generation(organ.database_mut(), &built).map_err(error_text)?;
    let generation: RevisionRef = receipt.generation.clone();
    let profile = if exact {
        Profile::Refined
    } else {
        Profile::Compact
    };
    organ
        .activate(&generation, profile, ReadPolicy::RequireCurrent)
        .map_err(error_text)?;
    let passport_space = organ
        .inspect(&generation)
        .map_err(error_text)?
        .passport
        .ok_or("the activated generation has no passport")?
        .space_id;

    let mut modes = vec![AcquisitionMode::Approximate];
    if exact {
        modes.push(AcquisitionMode::ShortlistExactRefined { depth: DEPTH });
    }

    let mut mode_reports = Vec::new();
    for mode in &modes {
        let mut series = PhaseSeries::default();
        let mut calls = 0_usize;
        let mut identical = 0_usize;
        for _ in 0..REPEATS {
            for query in population.queries {
                let request = AcquisitionRequest {
                    space: space_id,
                    query: query.clone(),
                    top_k: TOP_K,
                    mode: *mode,
                    policy: ReadPolicy::RequireCurrent,
                    denied_sources: HashSet::new(),
                };
                let plain = organ.acquire(&request).map_err(error_text)?;
                let (measured, phases) = organ.acquire_measured(&request).map_err(error_text)?;
                calls += 1;
                if serde_json::to_vec(&plain).map_err(error_text)?
                    == serde_json::to_vec(&measured).map_err(error_text)?
                {
                    identical += 1;
                }
                series.push(phases);
            }
        }
        if identical != calls {
            return Err(format!(
                "{name} {}: {} of {calls} measured answers differ from acquire",
                mode_name(*mode),
                calls - identical
            ));
        }
        mode_reports.push(json!({
            "mode": mode_name(*mode),
            "calls": calls,
            "answers_identical_to_acquire": identical,
            "phases_us": series.summary(),
        }));
    }

    // The same searches through the sibling MCP surface. The envelope is the surface's total
    // minus the organ's own total for the same query and mode.
    let mut server = McpServer::new(organ);
    server.process_frame(&frame_bytes(&json!({
        "jsonrpc": "2.0",
        "id": 1,
        "method": "initialize",
        "params": {
            "protocolVersion": "2025-11-25",
            "capabilities": {},
            "clientInfo": {"name": "numerical-phase-probe", "version": "0"},
        },
    })));
    server.process_frame(&frame_bytes(&json!({
        "jsonrpc": "2.0",
        "method": "notifications/initialized",
    })));
    let mut mcp_reports = Vec::new();
    for mode in &modes {
        let mut envelope = Vec::new();
        let mut errors = 0_usize;
        let mut request_id = 10_u64;
        for _ in 0..REPEATS {
            for query in population.queries {
                request_id += 1;
                let frame = search_frame(request_id, &passport_space, query, *mode);
                let started = Instant::now();
                let reply = server
                    .process_frame(&frame_bytes(&frame))
                    .ok_or("the MCP surface must answer a request")?;
                envelope.push(duration_ns(started.elapsed()));
                let value: Value = serde_json::from_slice(&reply).map_err(error_text)?;
                if value["result"]["isError"] != json!(false) {
                    errors += 1;
                }
            }
        }
        mcp_reports.push(json!({
            "mode": mode_name(*mode),
            "calls": envelope.len(),
            "tool_errors": errors,
            "mcp_total_us": stats(&envelope),
        }));
    }

    Ok(json!({
        "configuration": name,
        "exact_backing": exact,
        "bits": bits,
        "modes": mode_reports,
        "mcp_surface": mcp_reports,
    }))
}

fn mode_name(mode: AcquisitionMode) -> &'static str {
    match mode {
        AcquisitionMode::Approximate => "approximate",
        AcquisitionMode::ShortlistExactRefined { .. } => "shortlist_exact_refined",
    }
}

fn search_frame(id: u64, space_id: &str, query: &[f32], mode: AcquisitionMode) -> Value {
    let mut arguments = json!({
        "space_id": space_id,
        "query": query,
        "top_k": TOP_K,
        "policy": "require_current",
    });
    match mode {
        AcquisitionMode::Approximate => arguments["mode"] = json!("approximate"),
        AcquisitionMode::ShortlistExactRefined { depth } => {
            arguments["mode"] = json!("shortlist_exact_refined");
            arguments["depth"] = json!(depth);
        }
    }
    json!({
        "jsonrpc": "2.0",
        "id": id,
        "method": "tools/call",
        "params": {"name": "vector_search", "arguments": arguments},
    })
}

fn frame_bytes(value: &Value) -> Vec<u8> {
    serde_json::to_vec(value).unwrap_or_default()
}

fn create_sources(
    database: &mut memory_ascent_bc1::Database,
    bytes: &[u8],
) -> Result<Vec<RevisionRef>, String> {
    let mut references = Vec::with_capacity(SOURCE_COUNT);
    for index in 0..SOURCE_COUNT {
        let resource = format!("phase-probe:source-{index:04}");
        let revision = format!("{resource}:r1");
        let change = ChangeSet {
            commit_id: format!("{resource}:r1"),
            idempotency_key: format!("{resource}:r1:v1"),
            resources: vec![ResourceMutation {
                resource_id: resource.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: revision.clone(),
                    format_id: "text/utf-8".into(),
                    schema_id: "bc1-03-numerical-successor.phase-probe.source.v1".into(),
                    payload: bytes.to_vec(),
                },
            }],
            relations: Vec::new(),
        };
        database
            .apply_change(&change)
            .map_err(|error| format!("{error:?}"))?;
        references.push(RevisionRef::new(resource, revision));
    }
    Ok(references)
}

fn occurrences(sources: &[RevisionRef], spans: &[(u64, u64)]) -> Vec<OccurrenceInput> {
    (0..ROWS)
        .map(|row| OccurrenceInput {
            occurrence_id: format!("phase-probe-occ-{row:04}"),
            kind: "evidence_line".into(),
            source: sources[inherited::source_index(row)].clone(),
            start: spans[row].0,
            end: spans[row].1,
        })
        .collect()
}

fn space_contract() -> NumericalSpace {
    NumericalSpace {
        producer_id: "deterministic-synthetic-vector-generator/v1".into(),
        configuration_sha256: sha_hex(b"unit-f32-inner-product-d768"),
        dimension: DIMENSION as u32,
        metric: Metric::InnerProductF32,
        normalization: Normalization::UnitL2,
        role: Role::Symmetric,
    }
}

fn sha_hex(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn duration_ns(duration: Duration) -> u64 {
    u64::try_from(duration.as_nanos()).unwrap_or(u64::MAX)
}

fn micros(nanoseconds: u64) -> f64 {
    nanoseconds as f64 / 1000.0
}

fn mean(values: &[u64]) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    values.iter().map(|value| *value as f64).sum::<f64>() / values.len() as f64
}

fn percentile(values: &[u64], fraction: f64) -> u64 {
    if values.is_empty() {
        return 0;
    }
    let mut sorted = values.to_vec();
    sorted.sort_unstable();
    let index = ((sorted.len() - 1) as f64 * fraction).round() as usize;
    sorted[index]
}

fn stats(values: &[u64]) -> Value {
    json!({
        "p50_us": micros(percentile(values, 0.5)),
        "p95_us": micros(percentile(values, 0.95)),
        "mean_us": mean(values) / 1000.0,
    })
}

fn error_text(error: impl std::fmt::Display) -> String {
    error.to_string()
}
