use std::{
    fs,
    path::PathBuf,
    time::{Instant, SystemTime, UNIX_EPOCH},
};

use memory_ascent_bc1_03::{
    ByteInterval, CandidateSpec, ChangeSet, Database, OccurrenceIdentity, OwnedPayloadSnapshot,
    PayloadIdentity, PayloadRange, PopulationSnapshot, ReadMode, ResourceMutation, RevisionInput,
    RevisionRef, SyntheticOccurrence, build_candidate, publish_candidate, resolve_coordinates,
    serialize_population,
};
use serde_json::{Value, json};

const SIZES: [usize; 3] = [4 * 1024, 1024 * 1024, 16 * 1024 * 1024];
const MAPPING_COUNT: usize = 256;
const SCHEDULE_COUNT: usize = 64;
const SCHEDULE_REPEATS: usize = 3;
const JOB_LIMIT_BYTES: usize = 2 * 1024 * 1024 * 1024;

fn main() {
    let output = std::env::args_os()
        .nth(1)
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from("results/BC1-02-ECONOMICS.json"));
    let job = apply_process_group_limit();
    let memory_before = process_memory();
    let root = output
        .parent()
        .filter(|path| !path.as_os_str().is_empty())
        .unwrap_or_else(|| std::path::Path::new("."))
        .join("synthetic-fixtures")
        .join(format!(
            "bc1-02-economics-{}-{}",
            std::process::id(),
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap_or_default()
                .as_nanos()
        ));
    fs::create_dir_all(&root).expect("create isolated economics fixture");
    let mut cases = Vec::with_capacity(SIZES.len());
    for (index, size) in SIZES.into_iter().enumerate() {
        cases.push(run_size_case(&root, index, size));
    }
    let memory_after = process_memory();
    let result = json!({
        "identity": "MEMORY-ASCENT-BC1-02-ECONOMICS-V01",
        "created_unix_ms": now_ms(),
        "platform": std::env::consts::OS,
        "target_sizes_bytes": SIZES,
        "mapping_entries_per_generation": MAPPING_COUNT,
        "fixed_range_schedule_per_path_and_size": SCHEDULE_COUNT * SCHEDULE_REPEATS,
        "measurement_boundary": "wall-clock durations around the named operation; no physical disk I/O claim",
        "retained_fixture_root": root.to_string_lossy(),
        "process_group_limit": job,
        "process_memory_before_bytes": memory_before,
        "process_memory_after_bytes": memory_after,
        "peak_working_set_bytes": process_peak_working_set(),
        "cases": cases,
    });
    if let Some(parent) = output.parent() {
        fs::create_dir_all(parent).expect("create result directory");
    }
    fs::write(
        &output,
        serde_json::to_vec_pretty(&result).expect("serialize economics"),
    )
    .expect("write economics result");
    println!("{}", output.display());
    println!(
        "{}",
        serde_json::to_string(&json!({"cases":cases.len(), "job_limit":job})).unwrap()
    );
    drop(job);
}

fn run_size_case(root: &std::path::Path, index: usize, size: usize) -> Value {
    let path = root.join(format!("case-{index}.sqlite"));
    let payload: Vec<u8> = (0..size).map(|position| (position % 251) as u8).collect();
    let open_start = Instant::now();
    let mut db = Database::open(&path).expect("open synthetic database");
    let open_and_schema_ns = elapsed_ns(open_start);
    let collection = RevisionRef::new("population", "population-r1");
    let source = RevisionRef::new("source", "source-r1");
    let population = PopulationSnapshot {
        format_version: 1,
        collection: collection.clone(),
        members: vec![source.clone()],
    };
    let change = ChangeSet {
        commit_id: "seed-commit".into(),
        idempotency_key: "seed-idempotency".into(),
        resources: vec![
            mutation(
                "source",
                "source-r1",
                payload.clone(),
                "application/octet-stream",
            ),
            mutation(
                "population",
                "population-r1",
                serialize_population(&population).unwrap(),
                "application/vnd.memory-ascent.population-snapshot.v1+json",
            ),
        ],
        relations: vec![],
    };
    let ingestion_start = Instant::now();
    db.apply_change(&change)
        .expect("ingest source and population");
    let ingestion_ns = elapsed_ns(ingestion_start);
    let repeated_start = Instant::now();
    let repeated = db
        .apply_change(&change)
        .expect("idempotent ingestion replay");
    let repeated_ingestion_ns = elapsed_ns(repeated_start);

    let occurrences = (0..MAPPING_COUNT)
        .map(|index| {
            let start = (index * 16) as u64;
            SyntheticOccurrence {
                occurrence: OccurrenceIdentity(format!("span-{index:04}")),
                occurrence_kind: "fixed-width-span".into(),
                source: source.clone(),
                interval: ByteInterval::new(start, start + 16).unwrap(),
                value: index as i64,
            }
        })
        .collect();
    let candidate_spec = CandidateSpec {
        generation: RevisionRef::new("generation", "generation-r1"),
        expected_generation: None,
        representation: RevisionRef::new("representation", "values-r1"),
        expected_representation: None,
        population: collection,
        producer_id: "bc1-02-economics".into(),
        configuration: PayloadIdentity([3; 32]),
        commit_id: "generation-commit".into(),
        idempotency_key: "generation-idempotency".into(),
        ordered_occurrences: occurrences,
    };
    let construct_start = Instant::now();
    let candidate = build_candidate(&db, candidate_spec).expect("build deterministic passport");
    let candidate_construction_ns = elapsed_ns(construct_start);
    let passport_bytes = serde_json::to_vec(candidate.passport()).unwrap().len();
    let publish_start = Instant::now();
    publish_candidate(&mut db, &candidate).expect("publish generation");
    let generation_publication_ns = elapsed_ns(publish_start);
    let coordinate_values_bytes = 10 + MAPPING_COUNT * 12;

    let ranges = access_schedule(size);
    let expected: Vec<Vec<u8>> = ranges
        .iter()
        .map(|range| payload[range.offset as usize..range.offset as usize + range.length].to_vec())
        .collect();

    let mut ordinary_ns = Vec::with_capacity(SCHEDULE_COUNT * SCHEDULE_REPEATS);
    let mut ordinary_first_access_ns = 0;
    let ordinary_sql_statements = 2 * SCHEDULE_COUNT * SCHEDULE_REPEATS;
    let mut ordinary_requested = 0_u64;
    for _ in 0..SCHEDULE_REPEATS {
        for (range, expected_bytes) in ranges.iter().zip(&expected) {
            let start = Instant::now();
            let bytes = db
                .read_payload_range(&source, *range)
                .expect("ordinary slice");
            let elapsed = elapsed_ns(start);
            if ordinary_ns.is_empty() {
                ordinary_first_access_ns = elapsed;
            }
            ordinary_ns.push(elapsed);
            assert_eq!(&bytes, expected_bytes);
            ordinary_requested += range.length as u64;
        }
    }

    let snapshot_first_start = Instant::now();
    let snapshot = OwnedPayloadSnapshot::open(&db, &source).expect("verified owned snapshot");
    let snapshot_first_access_ns = elapsed_ns(snapshot_first_start);
    let snapshot_retained_bytes = snapshot.len();
    assert_eq!(snapshot_retained_bytes, payload.len());
    let mut snapshot_ns = Vec::with_capacity(SCHEDULE_COUNT * SCHEDULE_REPEATS);
    for _ in 0..SCHEDULE_REPEATS {
        for (range, expected_bytes) in ranges.iter().zip(&expected) {
            let start = Instant::now();
            let bytes = snapshot.read_range(*range).expect("snapshot slice");
            snapshot_ns.push(elapsed_ns(start));
            assert_eq!(&bytes, expected_bytes);
        }
    }
    let snapshot_requested = ordinary_requested;

    let mut verified_batch_ns = Vec::with_capacity(SCHEDULE_REPEATS);
    let mut verified_outputs = Vec::with_capacity(SCHEDULE_COUNT * SCHEDULE_REPEATS);
    let mut verified_requested = 0_u64;
    let mut verified_bytes_hashed = 0_u64;
    let verified_sql_statements = SCHEDULE_REPEATS;
    for _ in 0..SCHEDULE_REPEATS {
        let start = Instant::now();
        let batch = db
            .read_verified_blob_ranges(&source, &ranges)
            .expect("full-digest verified BLOB batch");
        verified_batch_ns.push(elapsed_ns(start));
        assert_eq!(batch, expected);
        verified_requested += ranges.iter().map(|range| range.length as u64).sum::<u64>();
        verified_bytes_hashed += size as u64;
        verified_outputs.extend(batch);
    }

    let coordinate_batch: Vec<_> = (0..MAPPING_COUNT)
        .map(|ordinal| memory_ascent_bc1_03::Coordinate {
            generation: RevisionRef::new("generation", "generation-r1"),
            ordinal: memory_ascent_bc1_03::GenerationOrdinal(ordinal as u32),
        })
        .collect();
    let coordinate_resolve_start = Instant::now();
    let resolved = resolve_coordinates(&mut db, &coordinate_batch, ReadMode::RequireCurrent)
        .expect("bounded coordinate batch");
    let coordinate_resolve_ns = elapsed_ns(coordinate_resolve_start);
    assert_eq!(resolved.len(), MAPPING_COUNT);

    let footprint_before_checkpoint = db.persistent_footprint();
    db.checkpoint_full().expect("checkpoint before close");
    let footprint_after_checkpoint = db.persistent_footprint();
    let backup_path = root.join(format!("case-{index}-backup.sqlite"));
    let backup_start = Instant::now();
    db.create_backup(&backup_path)
        .expect("SQLite supported backup");
    let backup_ns = elapsed_ns(backup_start);
    drop(snapshot);
    drop(db);

    let reopen_start = Instant::now();
    let mut reopened = Database::open(&path).expect("reopen authoritative database");
    let reopen_ns = elapsed_ns(reopen_start);
    let reconstruction_start = Instant::now();
    let validity = memory_ascent_bc1_03::inspect_generation(
        &mut reopened,
        &RevisionRef::new("generation", "generation-r1"),
    )
    .expect("validate generation after reopen");
    let generation_reconstruction_ns = elapsed_ns(reconstruction_start);
    assert_eq!(validity.state, memory_ascent_bc1_03::ValidityState::Current);
    let restored_start = Instant::now();
    let mut restored = Database::open(&backup_path).expect("open restored backup");
    let restored_coordinate = resolve_coordinates(
        &mut restored,
        &coordinate_batch[..8],
        ReadMode::RequireCurrent,
    )
    .expect("resolve restored generation");
    let backup_restore_resolve_ns = elapsed_ns(restored_start);
    assert_eq!(restored_coordinate.len(), 8);
    let restored_bytes = fs::metadata(&backup_path).unwrap().len();
    let settings = reopened.effective_settings().unwrap();
    let integrity = reopened.integrity_check().unwrap();
    assert!(integrity.is_ok());
    let db_counts = reopened.counts().unwrap();
    let _ = verified_outputs;
    let _ = verified_requested;
    let _ = snapshot_requested;
    let _ = repeated;

    let operation_counts = json!({
        "ordinary_verified_contract": "bounded range and length checks; does not hash complete payload on each read",
        "ordinary_sql_statements_derived_from_call_graph": ordinary_sql_statements,
        "ordinary_hash_bytes": 0,
        "ordinary_materialized_result_bytes": ordinary_requested,
        "ordinary_application_copy_bytes": ordinary_requested,
        "ordinary_copied_output_bytes": ordinary_requested,
        "ordinary_requests": SCHEDULE_COUNT * SCHEDULE_REPEATS,
        "ordinary_first_range_latency_ns": ordinary_first_access_ns,
        "ordinary_total_sampled_latency_ns": ordinary_ns.iter().sum::<u128>(),
        "ordinary_repeated_range_latency_ns": summary(&ordinary_ns),
        "owned_snapshot_contract": "complete digest checked once when snapshot opens; later reads use owned immutable bytes",
        "snapshot_initial_sql_statements_derived_from_call_graph": 1,
        "snapshot_initial_hash_bytes": size,
        "snapshot_application_materialized_bytes": size as u64 + ordinary_requested,
        "snapshot_retained_bytes": snapshot_retained_bytes,
        "snapshot_result_copy_bytes": ordinary_requested,
        "snapshot_open_and_hash_latency_ns": snapshot_first_access_ns,
        "snapshot_total_open_plus_range_latency_ns": snapshot_first_access_ns + snapshot_ns.iter().sum::<u128>(),
        "snapshot_repeated_range_latency_ns": summary(&snapshot_ns),
        "verified_blob_contract": "complete payload digest checked for each batch in one deferred SQLite snapshot; output ranges bounded to 64 per batch",
        "verified_blob_sql_statements_derived_from_call_graph": verified_sql_statements,
        "verified_blob_hash_bytes": verified_bytes_hashed,
        "verified_blob_scratch_bytes": 65_536,
        "verified_blob_application_materialized_bytes": 65_536_u64 + verified_requested,
        "verified_blob_output_bytes": verified_requested,
        "verified_blob_batch_latency_ns": summary(&verified_batch_ns),
        "verified_blob_total_batch_latency_ns": verified_batch_ns.iter().sum::<u128>(),
        "verified_blob_amortized_latency_per_requested_range_ns": verified_batch_ns.iter().sum::<u128>() / (SCHEDULE_COUNT * SCHEDULE_REPEATS) as u128,
        "range_schedule": ranges.iter().map(|range| json!({"offset":range.offset,"length":range.length})).collect::<Vec<_>>(),
        "coordinate_batch_requests": coordinate_batch.len(),
        "coordinate_batch_result_bytes": resolved.iter().map(|row| row.bytes.len()).sum::<usize>(),
        "coordinate_batch_latency_ns": coordinate_resolve_ns,
        "allocations": {"status":"UNAVAILABLE", "reason":"allocator instrumentation is not part of BC1-02"},
    });
    json!({
        "payload_bytes": size,
        "build_and_schema_open_ns": open_and_schema_ns,
        "initial_ingestion_ns": ingestion_ns,
        "idempotent_repeat_ingestion_ns": repeated_ingestion_ns,
        "idempotent_replay_created_no_new_state": repeated.replayed,
        "mapping_entries": MAPPING_COUNT,
        "passport_bytes": passport_bytes,
        "packed_values_bytes": coordinate_values_bytes,
        "candidate_construction_and_validation_ns": candidate_construction_ns,
        "atomic_generation_publication_ns": generation_publication_ns,
        "access_paths": operation_counts,
        "reopen_ns": reopen_ns,
        "generation_validation_after_reopen_ns": generation_reconstruction_ns,
        "backup_creation_ns": backup_ns,
        "backup_restore_and_8_coordinate_resolution_ns": backup_restore_resolve_ns,
        "backup_database_bytes": restored_bytes,
        "database_bytes_before_checkpoint": footprint_before_checkpoint.database_bytes,
        "wal_bytes_before_checkpoint": footprint_before_checkpoint.wal_bytes,
        "database_bytes_after_checkpoint": footprint_after_checkpoint.database_bytes,
        "wal_bytes_after_checkpoint": footprint_after_checkpoint.wal_bytes,
        "final_counts": db_counts,
        "effective_sqlite_settings": settings,
        "integrity_check_passed": integrity.is_ok(),
        "working_set_at_case_end_bytes": process_memory(),
        "peak_working_set_at_case_end_bytes": process_peak_working_set(),
        "notes": ["Logical bytes requested are not physical disk I/O measurements.", "SQL statement counts are source-call-graph counts, not SQLite tracing instrumentation.", "Snapshot path materializes the full payload and retains it until dropped.", "Verified BLOB path hashes full payload for every batch; it is not semantically equivalent in verification timing to the ordinary un-hashed slice path."]
    })
}

fn mutation(resource: &str, revision: &str, payload: Vec<u8>, format: &str) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: format.into(),
            schema_id: "bc1-02-economics/v1".into(),
            payload,
        },
    }
}

fn access_schedule(size: usize) -> Vec<PayloadRange> {
    let mut ranges = Vec::with_capacity(SCHEDULE_COUNT);
    ranges.push(PayloadRange {
        offset: 0,
        length: 16.min(size),
    });
    ranges.push(PayloadRange {
        offset: 0,
        length: 0,
    });
    ranges.push(PayloadRange {
        offset: 0,
        length: 4096.min(size),
    });
    for index in 3..SCHEDULE_COUNT {
        let last_start = size.saturating_sub(64);
        let offset = ((index * 7_919) % (last_start.max(1))) as u64;
        ranges.push(PayloadRange {
            offset,
            length: 64.min(size.saturating_sub(offset as usize)),
        });
    }
    ranges
}

fn summary(samples: &[u128]) -> Value {
    let mut sorted = samples.to_vec();
    sorted.sort_unstable();
    let percentile = |numerator: usize, denominator: usize| -> u128 {
        let index = (sorted.len().saturating_sub(1) * numerator).div_ceil(denominator);
        sorted[index.min(sorted.len().saturating_sub(1))]
    };
    json!({
        "samples": sorted.len(),
        "median_ns": percentile(50, 100),
        "p95_ns": percentile(95, 100),
        "min_ns": sorted.first().copied().unwrap_or(0),
        "max_ns": sorted.last().copied().unwrap_or(0),
    })
}

fn elapsed_ns(start: Instant) -> u128 {
    start.elapsed().as_nanos()
}

fn now_ms() -> u128 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis()
}

#[cfg(windows)]
fn process_memory() -> Option<u64> {
    use std::ffi::c_void;
    #[repr(C)]
    struct Counters {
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
    }
    #[link(name = "psapi")]
    unsafe extern "system" {
        fn GetProcessMemoryInfo(process: *mut c_void, counters: *mut Counters, size: u32) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
    }
    let mut counters = Counters {
        cb: std::mem::size_of::<Counters>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
    };
    let ok = unsafe { GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, counters.cb) };
    (ok != 0).then_some(counters.working_set_size as u64)
}

#[cfg(not(windows))]
fn process_memory() -> Option<u64> {
    None
}

#[cfg(windows)]
fn process_peak_working_set() -> Option<u64> {
    use std::ffi::c_void;
    #[repr(C)]
    struct Counters {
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
    }
    #[link(name = "psapi")]
    unsafe extern "system" {
        fn GetProcessMemoryInfo(process: *mut c_void, counters: *mut Counters, size: u32) -> i32;
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn GetCurrentProcess() -> *mut c_void;
    }
    let mut counters = Counters {
        cb: std::mem::size_of::<Counters>() as u32,
        page_fault_count: 0,
        peak_working_set_size: 0,
        working_set_size: 0,
        quota_peak_paged_pool_usage: 0,
        quota_paged_pool_usage: 0,
        quota_peak_non_paged_pool_usage: 0,
        quota_non_paged_pool_usage: 0,
        pagefile_usage: 0,
        peak_pagefile_usage: 0,
    };
    let ok = unsafe { GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, counters.cb) };
    (ok != 0).then_some(counters.peak_working_set_size as u64)
}

#[cfg(not(windows))]
fn process_peak_working_set() -> Option<u64> {
    None
}

#[cfg(windows)]
fn apply_process_group_limit() -> Value {
    use std::ffi::c_void;
    #[repr(C)]
    struct BasicLimitInformation {
        per_process_user_time_limit: i64,
        per_job_user_time_limit: i64,
        limit_flags: u32,
        minimum_working_set_size: usize,
        maximum_working_set_size: usize,
        active_process_limit: u32,
        affinity: usize,
        priority_class: u32,
        scheduling_class: u32,
    }
    #[repr(C)]
    struct IoCounters {
        read_operation_count: u64,
        write_operation_count: u64,
        other_operation_count: u64,
        read_transfer_count: u64,
        write_transfer_count: u64,
        other_transfer_count: u64,
    }
    #[repr(C)]
    struct ExtendedLimitInformation {
        basic_limit_information: BasicLimitInformation,
        io_info: IoCounters,
        process_memory_limit: usize,
        job_memory_limit: usize,
        peak_process_memory_used: usize,
        peak_job_memory_used: usize,
    }
    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn CreateJobObjectW(attributes: *mut c_void, name: *const u16) -> *mut c_void;
        fn SetInformationJobObject(
            job: *mut c_void,
            class: u32,
            info: *mut c_void,
            size: u32,
        ) -> i32;
        fn AssignProcessToJobObject(job: *mut c_void, process: *mut c_void) -> i32;
        fn GetCurrentProcess() -> *mut c_void;
        fn CloseHandle(handle: *mut c_void) -> i32;
    }
    struct Job(*mut c_void);
    impl Drop for Job {
        fn drop(&mut self) {
            unsafe {
                CloseHandle(self.0);
            }
        }
    }
    let handle = unsafe { CreateJobObjectW(std::ptr::null_mut(), [0_u16].as_ptr()) };
    if handle.is_null() {
        return json!({"mode":"OBSERVATIONAL", "limit_bytes":JOB_LIMIT_BYTES, "reason":"CreateJobObjectW failed"});
    }
    let job = Job(handle);
    let mut info = ExtendedLimitInformation {
        basic_limit_information: BasicLimitInformation {
            per_process_user_time_limit: 0,
            per_job_user_time_limit: 0,
            limit_flags: 0x100 | 0x200,
            minimum_working_set_size: 0,
            maximum_working_set_size: 0,
            active_process_limit: 0,
            affinity: 0,
            priority_class: 0,
            scheduling_class: 0,
        },
        io_info: IoCounters {
            read_operation_count: 0,
            write_operation_count: 0,
            other_operation_count: 0,
            read_transfer_count: 0,
            write_transfer_count: 0,
            other_transfer_count: 0,
        },
        process_memory_limit: JOB_LIMIT_BYTES,
        job_memory_limit: JOB_LIMIT_BYTES,
        peak_process_memory_used: 0,
        peak_job_memory_used: 0,
    };
    let set = unsafe {
        SetInformationJobObject(
            job.0,
            9,
            (&mut info as *mut ExtendedLimitInformation).cast(),
            std::mem::size_of::<ExtendedLimitInformation>() as u32,
        )
    };
    let assigned = set != 0 && unsafe { AssignProcessToJobObject(job.0, GetCurrentProcess()) } != 0;
    if assigned {
        std::mem::forget(job);
        json!({"mode":"HARD_WINDOWS_JOB_OBJECT", "limit_bytes":JOB_LIMIT_BYTES, "scope":"benchmark process and assigned descendants"})
    } else {
        json!({"mode":"OBSERVATIONAL", "limit_bytes":JOB_LIMIT_BYTES, "reason":"Windows Job Object limit or assignment was unavailable"})
    }
}

#[cfg(not(windows))]
fn apply_process_group_limit() -> Value {
    json!({"mode":"OBSERVATIONAL", "limit_bytes":JOB_LIMIT_BYTES, "reason":"Windows Job Objects unavailable on this platform"})
}
