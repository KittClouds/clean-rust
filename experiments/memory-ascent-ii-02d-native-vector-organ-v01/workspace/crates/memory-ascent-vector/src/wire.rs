//! Bounded JSON frame surface for the organ.
//!
//! One frame is one request object, with an `op` field selecting the operation. Frames above
//! `MAX_FRAME_BYTES` are refused before parsing. Every response is one JSON object, either
//! `{"ok": true, "result": ...}` or `{"ok": false, "error": {"code", "message"}}`. Responses are
//! bounded by the envelope: `top_k` is at most `MAX_TOP_K`, and no original vector or full source
//! payload is ever returned.

use std::collections::HashSet;

use memory_ascent_bc1::RevisionRef;
use serde::Deserialize;
use serde_json::{json, Value};

use crate::acquire::{AcquisitionMode, AcquisitionRequest};
use crate::admission;
use crate::error::Result;
use crate::identity::{parse_hex32, NumericalSpaceId};
use crate::organ::{NativeVectorOrgan, Profile, ReadPolicy};

/// Maximum accepted request frame, in bytes. Chosen so one query of the qualified dimension fits
/// with headroom, and no unbounded input is ever parsed.
pub const MAX_FRAME_BYTES: usize = 1 << 20;

/// Maximum response, in bytes. Equal to the inherited BC1 gateway's response limit, so the native
/// surface never returns more than the gateway it sits beside.
pub const MAX_RESPONSE_BYTES: usize = 1 << 20;

fn default_policy() -> ReadPolicy {
    ReadPolicy::RequireCurrent
}

#[derive(Debug, Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
pub enum WireRequest {
    Describe,
    Inspect {
        generation: RevisionRef,
    },
    Activate {
        generation: RevisionRef,
        profile: Profile,
        #[serde(default = "default_policy")]
        policy: ReadPolicy,
    },
    Release,
    Acquire {
        space_id: String,
        query: Vec<f32>,
        top_k: usize,
        /// `"approximate"` or `"shortlist_exact_refined"`.
        mode: String,
        #[serde(default)]
        depth: Option<usize>,
        #[serde(default = "default_policy")]
        policy: ReadPolicy,
        #[serde(default)]
        denied_sources: Vec<RevisionRef>,
    },
    Resolve {
        generation: RevisionRef,
        ordinal: u32,
        #[serde(default = "default_policy")]
        policy: ReadPolicy,
        #[serde(default)]
        denied_sources: Vec<RevisionRef>,
    },
}

/// Handles one request frame and returns one response object, serialized.
pub fn handle_frame(organ: &mut NativeVectorOrgan, frame: &[u8]) -> Vec<u8> {
    let response = if frame.len() > MAX_FRAME_BYTES {
        failure(
            "FRAME_TOO_LARGE",
            format!(
                "frame of {} bytes exceeds the {MAX_FRAME_BYTES}-byte bound",
                frame.len()
            ),
        )
    } else {
        match serde_json::from_slice::<WireRequest>(frame) {
            Err(error) => failure("MALFORMED_REQUEST", error.to_string()),
            Ok(request) => match dispatch(organ, request) {
                Ok(result) => json!({"ok": true, "result": result}),
                Err(error) => failure(error.code(), error.to_string()),
            },
        }
    };
    encode_response(response)
}

/// Serializes one response, replacing any response above `MAX_RESPONSE_BYTES` with a structured refusal.
pub(crate) fn encode_response(response: Value) -> Vec<u8> {
    let bytes = serde_json::to_vec(&response).unwrap_or_default();
    if bytes.len() > MAX_RESPONSE_BYTES {
        let refusal = failure(
            "RESPONSE_TOO_LARGE",
            format!(
                "response of {} bytes exceeds the {MAX_RESPONSE_BYTES}-byte bound",
                bytes.len()
            ),
        );
        return serde_json::to_vec(&refusal).unwrap_or_default();
    }
    bytes
}

fn failure(code: &str, message: impl Into<String>) -> Value {
    json!({"ok": false, "error": {"code": code, "message": message.into()}})
}

fn dispatch(organ: &mut NativeVectorOrgan, request: WireRequest) -> Result<Value> {
    Ok(match request {
        WireRequest::Describe => serde_json::to_value(organ.describe())?,
        WireRequest::Inspect { generation } => serde_json::to_value(organ.inspect(&generation)?)?,
        WireRequest::Activate {
            generation,
            profile,
            policy,
        } => serde_json::to_value(organ.activate(&generation, profile, policy)?)?,
        WireRequest::Release => serde_json::to_value(organ.release())?,
        WireRequest::Acquire {
            space_id,
            query,
            top_k,
            mode,
            depth,
            policy,
            denied_sources,
        } => {
            let mode = match (mode.as_str(), depth) {
                ("approximate", None) => AcquisitionMode::Approximate,
                ("approximate", Some(_)) => {
                    return Err(admission::refuse(
                        "depth is not valid for approximate acquisition",
                    ));
                }
                ("shortlist_exact_refined", Some(depth)) => {
                    AcquisitionMode::ShortlistExactRefined { depth }
                }
                ("shortlist_exact_refined", None) => {
                    return Err(admission::refuse(
                        "shortlist_exact_refined requires a depth",
                    ));
                }
                (other, _) => {
                    return Err(admission::refuse(format!(
                        "unknown acquisition mode {other}"
                    )));
                }
            };
            let request = AcquisitionRequest {
                space: NumericalSpaceId(parse_hex32(&space_id)?),
                query,
                top_k,
                mode,
                policy,
                denied_sources: denied_sources.into_iter().collect(),
            };
            serde_json::to_value(organ.acquire(&request)?)?
        }
        WireRequest::Resolve {
            generation,
            ordinal,
            policy,
            denied_sources,
        } => {
            let denied: HashSet<RevisionRef> = denied_sources.into_iter().collect();
            serde_json::to_value(organ.resolve(&generation, ordinal, policy, &denied)?)?
        }
    })
}
