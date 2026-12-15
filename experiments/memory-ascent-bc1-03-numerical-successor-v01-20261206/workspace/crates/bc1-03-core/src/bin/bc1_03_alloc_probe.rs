use std::{env, process::ExitCode};

use memory_ascent_bc1_03::{
    AuthorizationPolicy, Database, NativeOperation, PayloadReadMode, RequestedRange,
    ResolutionMode, RevisionRef, WriteScope, dispatch_native,
};
use serde_json::json;

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(message) => {
            eprintln!("allocation probe: {message}");
            ExitCode::FAILURE
        }
    }
}

fn run() -> Result<(), String> {
    let path = env::args_os()
        .nth(1)
        .ok_or("usage: bc1-03-alloc-probe <database-path>")?;
    let mut db = Database::open(path).map_err(|error| error.to_string())?;
    let scope = WriteScope {
        scope_id: String::new(),
        resource_prefix: String::new(),
    };
    let preexisting = memory_ascent_bc1_03::allocation::snapshot().requested_live_bytes;
    memory_ascent_bc1_03::allocation::reset_phase_counters();
    let mut rows: Vec<(&'static str, u64, u64, u64, u64, u64)> = Vec::with_capacity(5);
    let source = RevisionRef::new("fixture:binary-16m", "rev-binary-16m");
    let operations = [
        (
            "resource_get",
            NativeOperation::ResourceGet {
                resource_id: source.resource_id.clone(),
            },
        ),
        (
            "revision_get",
            NativeOperation::RevisionGet {
                reference: source.clone(),
            },
        ),
        (
            "range_4k",
            NativeOperation::PayloadRead {
                reference: source.clone(),
                mode: PayloadReadMode::OrdinaryRange,
                ranges: vec![RequestedRange {
                    offset: 0,
                    length: 4096,
                }],
            },
        ),
        (
            "range_verified",
            NativeOperation::PayloadRead {
                reference: source.clone(),
                mode: PayloadReadMode::VerifiedBlobBatch,
                ranges: vec![RequestedRange {
                    offset: 0,
                    length: 4096,
                }],
            },
        ),
        (
            "coordinate_64",
            NativeOperation::CoordinateResolve {
                generation: RevisionRef::new("fixture:generation-16m", "generation-16m-r1"),
                ordinals: (0..64).collect(),
                mode: ResolutionMode::CurrentOnly,
            },
        ),
    ];
    for (name, operation) in operations {
        let before = memory_ascent_bc1_03::allocation::snapshot();
        let result = dispatch_native(&mut db, AuthorizationPolicy::ReadOnly, &scope, operation)
            .map_err(|error| error.to_string())?;
        let after = memory_ascent_bc1_03::allocation::snapshot();
        rows.push((
            name,
            after.requested_live_bytes.saturating_sub(preexisting),
            after.peak_requested_live_bytes.saturating_sub(preexisting),
            after
                .cumulative_requested_bytes
                .saturating_sub(before.cumulative_requested_bytes),
            after
                .allocation_calls
                .saturating_sub(before.allocation_calls),
            after
                .deallocation_calls
                .saturating_sub(before.deallocation_calls),
        ));
        drop(result);
        memory_ascent_bc1_03::allocation::reset_phase_counters();
    }
    let report = rows.iter().map(|(name, live, peak, cumulative, allocs, frees)| json!({"operation":name,"requested_live_bytes_including_result":live,"peak_requested_live_bytes":peak,"cumulative_requested_bytes":cumulative,"allocation_calls":allocs,"deallocation_calls":frees})).collect::<Vec<_>>();
    println!(
        "{}",
        json!({"instrumentation":"global System allocator wrapper; requested sizes only; not OS commit","baseline_live_requested_bytes":preexisting,"phases":report})
    );
    Ok(())
}
