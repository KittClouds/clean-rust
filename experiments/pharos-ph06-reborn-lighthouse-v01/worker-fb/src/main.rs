//! PH-05 Native First Breath Numerical Worker (`blake3 =1.8.2` isolated companion binary).
//!
//! Uses `memory_ascent_vector::wire::handle_frame` directly for `Describe`, `Inspect`, `Activate`,
//! `Release`, `Acquire`, and `Resolve`, plus an explicit `build_and_publish` helper for test/screen
//! setup against an isolated BC1 SQLite store.

use memory_ascent_bc1::RevisionRef;
use memory_ascent_vector::{
    build_generation, publish_generation, wire, GenerationInput, NativeVectorOrgan, NumericalSpace,
    OccurrenceInput, Retention,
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

fn read_bounded_frame<R: BufRead>(
    reader: &mut R,
    max_bytes: usize,
) -> io::Result<Option<Result<Vec<u8>, usize>>> {
    let mut buf = Vec::new();
    let mut total_len = 0usize;
    let mut oversized = false;

    loop {
        let available = match reader.fill_buf() {
            Ok([]) => {
                if total_len == 0 {
                    return Ok(None);
                }
                if oversized {
                    return Ok(Some(Err(total_len)));
                }
                return Ok(Some(Ok(buf)));
            }
            Ok(bytes) => bytes,
            Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
            Err(e) => return Err(e),
        };

        let newline_pos = available.iter().position(|&b| b == b'\n');
        let slice_end = newline_pos.unwrap_or(available.len());
        total_len = total_len.saturating_add(slice_end);

        if !oversized {
            if total_len > max_bytes {
                oversized = true;
                buf.clear();
                buf.shrink_to_fit();
            } else {
                buf.extend_from_slice(&available[..slice_end]);
            }
        }

        let consumed = newline_pos.map_or(available.len(), |p| p + 1);
        reader.consume(consumed);

        if newline_pos.is_some() {
            if oversized {
                return Ok(Some(Err(total_len)));
            }
            return Ok(Some(Ok(buf)));
        }
    }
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
    let mut reader = io::BufReader::new(stdin.lock());
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    loop {
        let frame = match read_bounded_frame(&mut reader, wire::MAX_FRAME_BYTES) {
            Ok(None) => break,
            Ok(Some(Ok(bytes))) => bytes,
            Ok(Some(Err(len))) => {
                let err = json!({
                    "ok": false,
                    "error": {
                        "code": "FRAME_TOO_LARGE",
                        "message": format!("frame of {len} bytes exceeds the {}-byte bound", wire::MAX_FRAME_BYTES)
                    }
                });
                let _ = writeln!(out, "{err}");
                let _ = out.flush();
                continue;
            }
            Err(e) => {
                let err = json!({"ok": false, "error": {"code": "IO", "message": e.to_string()}});
                let _ = writeln!(out, "{err}");
                let _ = out.flush();
                break;
            }
        };
        let trimmed_len = frame
            .iter()
            .position(|b| !b.is_ascii_whitespace())
            .map_or(0, |_| frame.len());
        if trimmed_len == 0 {
            continue;
        }
        let line_bytes = match frame.last() {
            Some(b'\r') => &frame[..frame.len() - 1],
            _ => &frame[..],
        };
        if let Ok(val) = serde_json::from_slice::<Value>(line_bytes) {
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
        let response_bytes = wire::handle_frame(&mut organ, line_bytes);
        let _ = out.write_all(&response_bytes);
        let _ = writeln!(out);
        let _ = out.flush();
    }
}

fn handle_build_and_publish(organ: &mut NativeVectorOrgan, val: Value) -> Value {
    let parsed: Result<BuildPublishPayload, _> = serde_json::from_value(val);
    let payload = match parsed {
        Ok(p) => p,
        Err(e) => {
            return json!({"ok": false, "error": {"code": "MALFORMED_REQUEST", "message": e.to_string()}})
        }
    };
    let space_id = match payload.space.id() {
        Ok(id) => id.to_hex(),
        Err(e) => {
            return json!({"ok": false, "error": {"code": e.code(), "message": e.to_string()}})
        }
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
        Err(e) => {
            return json!({"ok": false, "error": {"code": e.code(), "message": e.to_string()}})
        }
    };
    let passport_id = built.passport.generation_id.clone();
    let repr_id = built.passport.quantized.representation_id.clone();
    let rows = built.passport.rows;
    let receipt = match publish_generation(organ.database_mut(), &built) {
        Ok(r) => r,
        Err(e) => {
            return json!({"ok": false, "error": {"code": e.code(), "message": e.to_string()}})
        }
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn read_bounded_frame_accepts_valid_and_rejects_oversized_cleanly() {
        let valid = b"{\"op\":\"describe\"}\n";
        let mut big = vec![b'x'; 256];
        big.push(b'\n');
        let tail = b"{\"op\":\"release\"}\n";
        let mut combined = Vec::new();
        combined.extend_from_slice(valid);
        combined.extend_from_slice(&big);
        combined.extend_from_slice(tail);

        let mut cur = io::BufReader::with_capacity(64, io::Cursor::new(combined));
        let first = read_bounded_frame(&mut cur, 128).unwrap().unwrap().unwrap();
        assert_eq!(first, br#"{"op":"describe"}"#);

        let second = read_bounded_frame(&mut cur, 128).unwrap().unwrap();
        assert_eq!(second, Err(256));

        let third = read_bounded_frame(&mut cur, 128).unwrap().unwrap().unwrap();
        assert_eq!(third, br#"{"op":"release"}"#);

        assert!(read_bounded_frame(&mut cur, 128).unwrap().is_none());
    }
}
