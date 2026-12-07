use std::{env, process::ExitCode, time::Instant};

use memory_ascent_bc1_03::{
    AuthorizationPolicy, ChangeSet, Database, NativeOperation, PayloadReadMode, RelationDirection,
    RequestedRange, ResolutionMode, ResourceHeadExpectation, ResourceMutation, RevisionInput,
    RevisionRef, WriteScope, dispatch_native,
};
use serde_json::json;

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("native probe: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let mut args = env::args_os().skip(1);
    let path = args
        .next()
        .ok_or("usage: bc1-03-native-probe <database-path>")?;
    let run_index = args
        .next()
        .and_then(|value| value.into_string().ok())
        .and_then(|value| value.parse::<u8>().ok())
        .filter(|value| (1..=3).contains(value))
        .ok_or("native comparison requires a run index 1..=3")?;
    let mut db = Database::open(path).map_err(|e| e.to_string())?;
    let phase_resource = format!("fixture:phase-run-{run_index}");
    db.apply_change_with_read_set(
        &ChangeSet {
            commit_id: format!("phase-run-{run_index}-commit"),
            idempotency_key: format!("phase-run-{run_index}-key"),
            resources: vec![ResourceMutation {
                resource_id: phase_resource.clone(),
                expected_current: None,
                revision: RevisionInput {
                    revision_id: format!("phase-run-{run_index}-r1"),
                    format_id: "application/octet-stream".into(),
                    schema_id: "harness/v1".into(),
                    payload: b"go".to_vec(),
                },
            }],
            relations: vec![],
        },
        &[ResourceHeadExpectation::new(phase_resource, None::<String>)],
    )
    .map_err(|e| e.to_string())?;
    let scope = WriteScope {
        scope_id: String::new(),
        resource_prefix: String::new(),
    };
    let rows = [
        measure(
            &mut db,
            &scope,
            "resource_get",
            100,
            NativeOperation::ResourceGet {
                resource_id: "fixture:text-4k".into(),
            },
        )?,
        measure(
            &mut db,
            &scope,
            "revision_get",
            100,
            NativeOperation::RevisionGet {
                reference: RevisionRef::new("fixture:text-4k", "rev-text-4k"),
            },
        )?,
        measure(
            &mut db,
            &scope,
            "range_verified_16m",
            3,
            NativeOperation::PayloadRead {
                reference: RevisionRef::new("fixture:binary-16m", "rev-binary-16m"),
                mode: PayloadReadMode::VerifiedBlobBatch,
                ranges: vec![RequestedRange {
                    offset: 0,
                    length: 128 * 1024,
                }],
            },
        )?,
        measure(
            &mut db,
            &scope,
            "relation_trace",
            100,
            NativeOperation::RelationTrace {
                reference: RevisionRef::new("fixture:text-4k", "rev-text-4k"),
                direction: RelationDirection::Outgoing,
                limit: 32,
            },
        )?,
        measure(
            &mut db,
            &scope,
            "coordinate_resolve_64",
            3,
            NativeOperation::CoordinateResolve {
                generation: RevisionRef::new("fixture:generation-4k", "generation-4k-r1"),
                ordinals: (0..64).collect(),
                mode: ResolutionMode::CurrentOnly,
            },
        )?,
        measure(
            &mut db,
            &scope,
            "system_status",
            100,
            NativeOperation::SystemStatus,
        )?,
    ];
    println!(
        "{}",
        json!({"lane":"direct_native_dispatch","serialization":"excluded","database_open":"included before timed operations","operations":rows})
    );
    Ok(())
}

fn measure(
    db: &mut Database,
    scope: &WriteScope,
    name: &'static str,
    count: usize,
    operation: NativeOperation,
) -> Result<serde_json::Value, String> {
    let mut samples = Vec::with_capacity(count);
    for _ in 0..count {
        let started = Instant::now();
        let response = dispatch_native(db, AuthorizationPolicy::ReadOnly, scope, operation.clone())
            .map_err(|e| e.to_string())?;
        samples.push(started.elapsed().as_nanos());
        drop(response);
    }
    samples.sort_unstable();
    let median = samples[samples.len() / 2];
    let p95_index = ((samples.len() * 95).div_ceil(100))
        .saturating_sub(1)
        .min(samples.len() - 1);
    Ok(
        json!({"operation":name,"iterations":count,"p50_ns":median,"p95_ns":samples[p95_index],"min_ns":samples[0],"max_ns":samples[samples.len()-1]}),
    )
}
