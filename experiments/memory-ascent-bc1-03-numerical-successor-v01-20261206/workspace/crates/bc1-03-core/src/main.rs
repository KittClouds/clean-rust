use std::{
    fs,
    path::PathBuf,
    process::Command,
    time::{Instant, SystemTime, UNIX_EPOCH},
};

use memory_ascent_bc1_03::{
    ChangeSet, Database, PayloadRange, RelationInput, RelationKind, ResourceMutation,
    RevisionInput, RevisionRef,
};
use serde::Serialize;
use sha2::{Digest, Sha256};

#[derive(Serialize)]
struct Economics {
    study: &'static str,
    status: &'static str,
    run_id: String,
    machine: Machine,
    database_settings: memory_ascent_bc1_03::DatabaseSettings,
    corpus: Corpus,
    counts: memory_ascent_bc1_03::DatabaseCounts,
    timings: Timings,
    footprint_before_checkpoint: memory_ascent_bc1_03::PersistentFootprint,
    footprint_after_checkpoint: memory_ascent_bc1_03::PersistentFootprint,
    peak_process_memory: Option<ProcessMemory>,
    integrity: Integrity,
    boundaries: Vec<&'static str>,
}

#[derive(Serialize)]
struct Machine {
    os: &'static str,
    arch: &'static str,
    rustc: String,
    logical_threads: usize,
    processor: Option<String>,
}
#[derive(Serialize)]
struct Corpus {
    families: usize,
    resources: usize,
    history_revisions_before_final_cutover: usize,
    relations_before_final_cutover: usize,
    history_payload_bytes_before_final_cutover: u64,
    payload_rows_after_history_ingest: u64,
    history_commit_transactions: usize,
    synthetic_payload_sha256: String,
}
#[derive(Serialize)]
struct Timings {
    open_ms: f64,
    full_history_ingest_ms: f64,
    idempotent_replay_ms: f64,
    resource_lookup_p50_us: f64,
    resource_lookup_p95_us: f64,
    revision_lookup_p50_us: f64,
    revision_lookup_p95_us: f64,
    payload_range_4k_p50_us: f64,
    payload_range_4k_p95_us: f64,
    forward_relation_lookup_p50_us: f64,
    reverse_relation_lookup_p50_us: f64,
    atomic_publication_ms: f64,
    close_reopen_ms: f64,
    sqlite_backup_ms: f64,
    restore_open_integrity_ms: f64,
    integrity_check_ms: f64,
    full_checkpoint_ms: f64,
}
#[derive(Serialize)]
struct ProcessMemory {
    current_working_set_bytes: u64,
    peak_working_set_bytes: u64,
    peak_pagefile_bytes: u64,
}
#[derive(Serialize)]
struct Integrity {
    source_ok: bool,
    restored_ok: bool,
    restore_counts_match: bool,
    restored_large_payload_matches: bool,
}

fn main() -> anyhow_free::Result<()> {
    run().map_err(|error| {
        eprintln!("BC1-01 economics failed: {error}");
        error
    })
}

mod anyhow_free {
    pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;
}

fn run() -> anyhow_free::Result<()> {
    let out_dir = output_dir()?;
    fs::create_dir_all(&out_dir)?;
    let database_path = out_dir.join("bedrock.sqlite");
    if database_path.exists() {
        return Err("output already contains bedrock.sqlite; use a new run directory".into());
    }
    let backup_path = out_dir.join("supported-backup.sqlite");

    let start = Instant::now();
    let mut db = Database::open(&database_path)?;
    let open_ms = elapsed_ms(start);
    let settings = db.effective_settings()?;
    let (corpus, replay_change, full_history_ingest_ms) = populate(&mut db)?;

    let replay_start = Instant::now();
    let replay = db.apply_change(&replay_change)?;
    let idempotent_replay_ms = elapsed_ms(replay_start);
    if !replay.replayed {
        return Err("same idempotency request was not reported as a replay".into());
    }

    let references: Vec<_> = (0..64)
        .map(|family| {
            RevisionRef::new(
                format!("family-{family:03}"),
                format!("family-{family:03}-r3"),
            )
        })
        .collect();
    let resource_lookup = measure(101, || {
        let found = db
            .get_resource("family-032")?
            .ok_or("missing benchmark resource")?;
        if found.current_revision_id != "family-032-r3" {
            return Err("wrong resource head".into());
        }
        Ok(())
    })?;
    let revision_lookup = measure(101, || {
        let found = db.get_revision(&references[32])?;
        if found.payload.is_empty() {
            return Err("empty ordinary revision".into());
        }
        Ok(())
    })?;
    let large_ref = RevisionRef::new("large-payload", "large-payload-r1");
    let byte_range = PayloadRange {
        offset: 64_000,
        length: 4_096,
    };
    let range = measure(101, || {
        let bytes = db.read_payload_range(&large_ref, byte_range)?;
        if bytes.len() != byte_range.length {
            return Err("short bounded payload read".into());
        }
        Ok(())
    })?;
    let forward = measure(101, || {
        let relations = db.relations_from(&references[32])?;
        if relations.len() != 2 {
            return Err(format!(
                "expected two forward relationships, got {}",
                relations.len()
            )
            .into());
        }
        Ok(())
    })?;
    let reverse = measure(101, || {
        let relations = db.relations_to(&references[32])?;
        if relations.is_empty() {
            return Err("expected reverse dependency".into());
        }
        Ok(())
    })?;

    let cutover = ChangeSet {
        commit_id: "economics-final-cutover".into(),
        idempotency_key: "economics-final-cutover-key".into(),
        resources: vec![ResourceMutation {
            resource_id: "family-000".into(),
            expected_current: Some(RevisionRef::new("family-000", "family-000-r3")),
            revision: RevisionInput {
                revision_id: "family-000-r4".into(),
                format_id: "text/utf-8".into(),
                schema_id: "fixture/v1".into(),
                payload: b"# Family 0\r\nRevision 4 is the current head.\r\n".to_vec(),
            },
        }],
        relations: vec![RelationInput {
            relation_id: "family-000-r4-supersedes-r3".into(),
            kind: RelationKind::Supersedes,
            from: RevisionRef::new("family-000", "family-000-r4"),
            to: RevisionRef::new("family-000", "family-000-r3"),
        }],
    };
    let cutover_start = Instant::now();
    let cutover_receipt = db.apply_change(&cutover)?;
    let atomic_publication_ms = elapsed_ms(cutover_start);
    if cutover_receipt.revisions_created != 1 || cutover_receipt.relations_created != 1 {
        return Err("atomic publication receipt counts disagree".into());
    }

    let footprint_before_checkpoint = db.persistent_footprint();
    let integrity_start = Instant::now();
    let source_integrity = db.integrity_check()?;
    let integrity_check_ms = elapsed_ms(integrity_start);
    let source_ok = source_integrity.is_ok();
    if !source_ok {
        return Err(format!("integrity check failed: {source_integrity:?}").into());
    }

    let reopen_start = Instant::now();
    drop(db);
    let db = Database::open(&database_path)?;
    let close_reopen_ms = elapsed_ms(reopen_start);
    if db
        .get_resource("family-000")?
        .ok_or("lost resource after reopen")?
        .current_revision_id
        != "family-000-r4"
    {
        return Err("current head changed over reopen".into());
    }

    let backup_start = Instant::now();
    db.create_backup(&backup_path)?;
    let sqlite_backup_ms = elapsed_ms(backup_start);
    let restore_start = Instant::now();
    let restored = Database::open(&backup_path)?;
    let restored_integrity = restored.integrity_check()?;
    let restore_open_integrity_ms = elapsed_ms(restore_start);
    let restored_ok = restored_integrity.is_ok();
    let restore_counts_match = restored.counts()? == db.counts()?;
    let restored_large_payload_matches =
        restored.get_revision(&large_ref)?.payload.len() == 1_048_576;
    if !restored_ok || !restore_counts_match || !restored_large_payload_matches {
        return Err("supported backup restore did not preserve expected state".into());
    }

    let checkpoint_start = Instant::now();
    db.checkpoint_full()?;
    let full_checkpoint_ms = elapsed_ms(checkpoint_start);
    let footprint_after_checkpoint = db.persistent_footprint();
    let counts = db.counts()?;
    let memory = process_memory();
    let processor = std::env::var("PROCESSOR_IDENTIFIER").ok();
    let rustc = Command::new("rustc")
        .arg("--version")
        .output()
        .ok()
        .filter(|output| output.status.success())
        .map(|output| String::from_utf8_lossy(&output.stdout).trim().to_owned())
        .unwrap_or_else(|| "unavailable".into());
    let run_id = out_dir
        .file_name()
        .and_then(|name| name.to_str())
        .unwrap_or("bc1-run")
        .to_owned();
    let report = Economics {
        study: "THE MEMORY ASCENT · BC1-01 · IDENTITY AND PERSISTENCE",
        status: "DEVELOPMENT MEASUREMENT; GATES ARE REPORTED SEPARATELY",
        run_id,
        machine: Machine {
            os: std::env::consts::OS,
            arch: std::env::consts::ARCH,
            rustc,
            logical_threads: std::thread::available_parallelism()
                .map(|count| count.get())
                .unwrap_or(1),
            processor,
        },
        database_settings: settings,
        corpus,
        counts,
        timings: Timings {
            open_ms,
            full_history_ingest_ms,
            idempotent_replay_ms,
            resource_lookup_p50_us: resource_lookup.0,
            resource_lookup_p95_us: resource_lookup.1,
            revision_lookup_p50_us: revision_lookup.0,
            revision_lookup_p95_us: revision_lookup.1,
            payload_range_4k_p50_us: range.0,
            payload_range_4k_p95_us: range.1,
            forward_relation_lookup_p50_us: forward.0,
            reverse_relation_lookup_p50_us: reverse.0,
            atomic_publication_ms,
            close_reopen_ms,
            sqlite_backup_ms,
            restore_open_integrity_ms,
            integrity_check_ms,
            full_checkpoint_ms,
        },
        footprint_before_checkpoint,
        footprint_after_checkpoint,
        peak_process_memory: memory,
        integrity: Integrity {
            source_ok,
            restored_ok,
            restore_counts_match,
            restored_large_payload_matches,
        },
        boundaries: vec![
            "Single generated workload and one execution; timings are descriptive, not a statistical comparison.",
            "UTF-8/text and binary fixtures are local synthetic data; no legacy corpus was ingested.",
            "Peak process working set is OS process high-water and includes harness/runtime overhead.",
            "No power-loss claim, production authorization, external MCP, or retrieval qualification.",
        ],
    };
    // The corpus duration is measured around only the population transactions above.
    let json = serde_json::to_vec_pretty(&report)?;
    fs::write(out_dir.join("BC1-01-ECONOMICS.json"), &json)?;
    fs::write(
        out_dir.join("BC1-01-ECONOMICS.sha256"),
        format!("{}  BC1-01-ECONOMICS.json\n", hex_sha256(&json)),
    )?;
    println!("RESULT_DIR={}", out_dir.display());
    println!("REPORT_SHA256={}", hex_sha256(&json));
    println!("{}", String::from_utf8_lossy(&json));
    Ok(())
}

fn populate(db: &mut Database) -> Result<(Corpus, ChangeSet, f64), Box<dyn std::error::Error>> {
    const FAMILIES: usize = 64;
    let start = Instant::now();
    let mut hasher = Sha256::new();
    let mut total_bytes = 0_u64;
    let mut initial = Vec::with_capacity(FAMILIES + 5);
    let mut first_payload = Vec::new();
    for family in 0..FAMILIES {
        let payload =
            format!("# Family {family}\r\nRevision 0 establishes the synthetic baseline.\r\n")
                .into_bytes();
        if family == 0 {
            first_payload.clone_from(&payload);
        }
        absorb_record(&mut hasher, &mut total_bytes, family, 0, &payload);
        initial.push(ResourceMutation {
            resource_id: format!("family-{family:03}"),
            expected_current: None,
            revision: RevisionInput {
                revision_id: format!("family-{family:03}-r0"),
                format_id: "text/utf-8".into(),
                schema_id: "fixture/v1".into(),
                payload,
            },
        });
    }
    let shared_copy = first_payload.clone();
    for (resource, revision, format, payload) in [
        (
            "same-content-copy",
            "same-content-copy-r1",
            "text/utf-8",
            shared_copy,
        ),
        (
            "empty-payload",
            "empty-payload-r1",
            "application/octet-stream",
            Vec::new(),
        ),
        (
            "all-bytes",
            "all-bytes-r1",
            "application/octet-stream",
            (0_u16..=255).map(|value| value as u8).collect(),
        ),
        (
            "unicode-crlf",
            "unicode-crlf-r1",
            "text/utf-8",
            "Élodie\r\n山田 🦊\0".as_bytes().to_vec(),
        ),
        (
            "large-payload",
            "large-payload-r1",
            "application/octet-stream",
            (0..1_048_576).map(|value| value as u8).collect(),
        ),
    ] {
        absorb_named_record(&mut hasher, &mut total_bytes, resource, revision, &payload);
        initial.push(ResourceMutation {
            resource_id: resource.into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: revision.into(),
                format_id: format.into(),
                schema_id: "fixture/v1".into(),
                payload,
            },
        });
    }
    db.apply_change(&ChangeSet {
        commit_id: "corpus-initial".into(),
        idempotency_key: "corpus-initial-key".into(),
        resources: initial,
        relations: vec![],
    })?;

    let mut revisions = FAMILIES;
    let mut relations = Vec::with_capacity(FAMILIES * 3 + FAMILIES - 1);
    let mut replay_change = ChangeSet {
        commit_id: String::new(),
        idempotency_key: String::new(),
        resources: vec![],
        relations: vec![],
    };
    for revision in 1..=3 {
        let mut updates = Vec::with_capacity(FAMILIES);
        let mut edges = Vec::with_capacity(FAMILIES);
        for family in 0..FAMILIES {
            let resource = format!("family-{family:03}");
            let prior = format!("family-{family:03}-r{}", revision - 1);
            let next = format!("family-{family:03}-r{revision}");
            let payload = format!(
                "# Family {family}\r\nRevision {revision} changes one registered field.\r\n"
            )
            .into_bytes();
            absorb_record(&mut hasher, &mut total_bytes, family, revision, &payload);
            updates.push(ResourceMutation {
                resource_id: resource.clone(),
                expected_current: Some(RevisionRef::new(&resource, &prior)),
                revision: RevisionInput {
                    revision_id: next.clone(),
                    format_id: "text/utf-8".into(),
                    schema_id: "fixture/v1".into(),
                    payload,
                },
            });
            edges.push(RelationInput {
                relation_id: format!("{next}-supersedes-{prior}"),
                kind: RelationKind::Supersedes,
                from: RevisionRef::new(&resource, &next),
                to: RevisionRef::new(&resource, &prior),
            });
        }
        let commit_id = format!("corpus-revision-{revision}");
        let idempotency_key = format!("corpus-revision-key-{revision}");
        replay_change = ChangeSet {
            commit_id: commit_id.clone(),
            idempotency_key: idempotency_key.clone(),
            resources: updates,
            relations: edges.clone(),
        };
        db.apply_change(&replay_change)?;
        revisions += FAMILIES;
        relations.extend(edges);
    }
    let mut dependency_edges = Vec::with_capacity(FAMILIES - 1);
    for family in 1..FAMILIES {
        let from = format!("family-{family:03}-r3");
        let to = format!("family-{:03}-r3", family - 1);
        dependency_edges.push(RelationInput {
            relation_id: format!("{from}-depends-on-{to}"),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new(format!("family-{family:03}"), &from),
            to: RevisionRef::new(format!("family-{:03}", family - 1), &to),
        });
    }
    let dependency_change = ChangeSet {
        commit_id: "corpus-dependencies".into(),
        idempotency_key: "corpus-dependencies-key".into(),
        resources: vec![],
        relations: dependency_edges.clone(),
    };
    db.apply_change(&dependency_change)?;
    relations.extend(dependency_edges);

    let full_history_ingest_ms = elapsed_ms(start);
    let digest = hasher.finalize();
    let corpus = Corpus {
        families: FAMILIES,
        resources: FAMILIES + 5,
        history_revisions_before_final_cutover: revisions + 5,
        relations_before_final_cutover: relations.len(),
        history_payload_bytes_before_final_cutover: total_bytes,
        payload_rows_after_history_ingest: db.counts()?.payloads,
        history_commit_transactions: 5,
        synthetic_payload_sha256: hex_sha256(&digest),
    };
    Ok((corpus, replay_change, full_history_ingest_ms))
}

fn absorb_record(
    hash: &mut Sha256,
    bytes_total: &mut u64,
    family: usize,
    revision: usize,
    payload: &[u8],
) {
    absorb_named_record(
        hash,
        bytes_total,
        &format!("family-{family:03}"),
        &format!("family-{family:03}-r{revision}"),
        payload,
    );
}

fn absorb_named_record(
    hash: &mut Sha256,
    bytes_total: &mut u64,
    resource: &str,
    revision: &str,
    payload: &[u8],
) {
    for bytes in [resource.as_bytes(), revision.as_bytes(), payload] {
        hash.update((bytes.len() as u64).to_be_bytes());
        hash.update(bytes);
    }
    *bytes_total += payload.len() as u64;
}

fn output_dir() -> Result<PathBuf, Box<dyn std::error::Error>> {
    let mut args = std::env::args_os().skip(1);
    if let Some(path) = args.next() {
        if args.next().is_some() {
            return Err("expected at most one output directory".into());
        }
        return Ok(PathBuf::from(path));
    }
    let stamp = SystemTime::now().duration_since(UNIX_EPOCH)?.as_secs();
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("results")
        .join(format!("bc1-run-{stamp}"));
    if let Some(parent) = root.parent() {
        fs::create_dir_all(parent)?;
    }
    fs::create_dir(&root)?;
    Ok(root)
}

fn measure<F>(count: usize, mut operation: F) -> Result<(f64, f64), Box<dyn std::error::Error>>
where
    F: FnMut() -> Result<(), Box<dyn std::error::Error>>,
{
    let mut samples = Vec::with_capacity(count);
    for _ in 0..count {
        let start = Instant::now();
        operation()?;
        samples.push(start.elapsed().as_secs_f64() * 1e6);
    }
    samples.sort_by(f64::total_cmp);
    let quantile = |q: f64| samples[((samples.len() - 1) as f64 * q).round() as usize];
    Ok((quantile(0.50), quantile(0.95)))
}

fn elapsed_ms(start: Instant) -> f64 {
    start.elapsed().as_secs_f64() * 1000.0
}
fn hex_sha256(bytes: &[u8]) -> String {
    Sha256::digest(bytes)
        .iter()
        .map(|value| format!("{value:02x}"))
        .collect()
}

#[cfg(windows)]
fn process_memory() -> Option<ProcessMemory> {
    use std::ffi::c_void;
    #[repr(C)]
    struct CountersEx {
        cb: u32,
        page_fault_count: u32,
        peak_working_set_size: usize,
        working_set_size: usize,
        quota_peak_paged_pool_usage: usize,
        quota_paged_pool_usage: usize,
        quota_peak_non_paged_pool_usage: usize,
        quota_non_paged_pool_usage: usize,
        pagefile_usage: usize,
        peak_pagefile_usage: usize,
        private_usage: usize,
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
    }
    #[link(name = "psapi")]
    unsafe extern "system" {
        fn GetProcessMemoryInfo(process: *mut c_void, counters: *mut CountersEx, size: u32) -> i32;
    }
    let mut counters = CountersEx {
        cb: std::mem::size_of::<CountersEx>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
        private_usage: 0,
    };
    // SAFETY: GetCurrentProcess returns a pseudo-handle and `counters` is a correctly sized writable C struct.
    let size = counters.cb;
    let success = unsafe { GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, size) };
    (success != 0).then_some(ProcessMemory {
        current_working_set_bytes: counters.working_set_size as u64,
        peak_working_set_bytes: counters.peak_working_set_size as u64,
        peak_pagefile_bytes: counters.peak_pagefile_usage as u64,
    })
}

#[cfg(not(windows))]
fn process_memory() -> Option<ProcessMemory> {
    None
}
