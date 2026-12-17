//! PH-05 Native First Breath Numerical Worker (`blake3 =1.8.2` isolated companion binary).
//!
//! Uses `memory_ascent_vector::wire::handle_frame` directly for `Describe`, `Inspect`, `Activate`,
//! `Release`, `Acquire`, and `Resolve`, plus an explicit `build_and_publish` helper for test/screen
//! setup against an isolated BC1 SQLite store.

use memory_ascent_bc1::RevisionRef;
use memory_ascent_vector::{
    build_generation, publish_generation, wire, GenerationInput, NativeVectorOrgan,
    NumericalSpace, OccurrenceInput, Retention,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::io::{self, BufRead, Write};
use std::path::PathBuf;

#[derive(Debug, Deserialize)]
struct BuildPublishPayload {
    label: String,
    space: NumericalSpace,
    bits: u8,
    retention: Retention,
    occurrences: Vec<OccurrenceWire>,
    vectors: Vec<f32>,
    scratch_dir: PathBuf,
}

#[derive(Debug, Deserialize)]
struct OccurrenceWire {
    occurrence_id: String,
    kind: String,
    source: RevisionRef,
    start: u64,
    end: u64,
}

fn main() {
    let mut args = std::env::args_os().skip(1);
    let mut store_path: Option<PathBuf> = None;
    while let Some(arg) = args.next() {
        if arg == "--store" {
            store_path = args.next().map(PathBuf::from);
        }
    }
    let Some(path) = store_path else {
        eprintln!("usage: ph05-numerical-worker --store <sqlite-path>");
        std::process::exit(2);
    };

    let mut organ = NativeVectorOrgan::open(&path).expect("failed to open NativeVectorOrgan store");
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line in stdin.lock().lines() {
        let line = match line {
            Ok(l) => l,
            Err(e) => {
                let err = json!({"ok": false, "error": {"code": "IO", "message": e.to_string()}});
                let _ = writeln!(out, "{err}");
                let _ = out.flush();
                break;
            }
        };
        if line.trim().is_empty() {
            continue;
        }
        if let Ok(val) = serde_json::from_str::<Value>(&line) {
            if val.get("op").and_then(Value::as_str) == Some("build_and_publish") {
                let reply = handle_build_and_publish(&mut organ, val);
                let _ = writeln!(out, "{reply}");
                let _ = out.flush();
                continue;
            }
            if val.get("op").and_then(Value::as_str) == Some("shutdown") {
                let _ = writeln!(out, "{{\"ok\":true,\"result\":{{\"shutdown\":true}}}}");
                let _ = out.flush();
                break;
            }
        }
        let response_bytes = wire::handle_frame(&mut organ, line.as_bytes());
        let _ = out.write_all(&response_bytes);
        let _ = writeln!(out);
        let _ = out.flush();
    }
}

fn handle_build_and_publish(organ: &mut NativeVectorOrgan, val: Value) -> Value {
    let parsed: Result<BuildPublishPayload, _> = serde_json::from_value(val);
    let payload = match parsed {
        Ok(p) => p,
        Err(e) => return json!({"ok": false, "error": {"code": "MALFORMED_REQUEST", "message": e.to_string()}}),
    };
    let space_id = match payload.space.id() {
        Ok(id) => id.to_hex(),
        Err(e) => return json!({"ok": false, "error": {"code": e.code(), "message": e.to_string()}}),
    };
    let occs = payload
        .occurrences
        .into_iter()
        .map(|o| OccurrenceInput {
            occurrence_id: o.occurrence_id,
            kind: o.kind,
            source: o.source,
            start: o.start,
            end: o.end,
        })
        .collect();
    let input = GenerationInput {
        label: payload.label,
        space: payload.space,
        bits: payload.bits,
        retention: payload.retention,
        occurrences: occs,
        vectors: payload.vectors,
    };
    let built = match build_generation(organ.database(), &input, &payload.scratch_dir) {
        Ok(b) => b,
        Err(e) => return json!({"ok": false, "error": {"code": e.code(), "message": e.to_string()}}),
    };
    let passport_id = built.passport.generation_id.clone();
    let repr_id = built.passport.quantized.representation_id.clone();
    let rows = built.passport.rows;
    let receipt = match publish_generation(organ.database_mut(), &built) {
        Ok(r) => r,
        Err(e) => return json!({"ok": false, "error": {"code": e.code(), "message": e.to_string()}}),
    };
    json!({
        "ok": true,
        "result": {
            "receipt": receipt,
            "generation_id": passport_id,
            "space_id": space_id,
            "representation_id": repr_id,
            "rows": rows
        }
    })
}
