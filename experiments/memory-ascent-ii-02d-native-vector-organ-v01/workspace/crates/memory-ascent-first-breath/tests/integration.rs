//! Acceptance invariants for the First Breath exercise, and a stdio smoke test for the gateway.

use std::collections::HashSet;
use std::io::{BufRead, BufReader, Write};
use std::path::Path;
use std::process::{Child, ChildStdin, ChildStdout, Command, Stdio};

use memory_ascent_bc1::{ChangeSet, Database, ResourceMutation, RevisionInput, RevisionRef};
use memory_ascent_first_breath::mcp::{PROTOCOL_VERSION, SERVER_NAME, TOOL_NAMES};
use memory_ascent_vector::wire::MAX_FRAME_BYTES;
use memory_ascent_vector::{
    build_generation, publish_generation, AcquisitionMode, AcquisitionRequest, GenerationInput,
    Metric, NativeVectorOrgan, Normalization, NumericalSpace, OccurrenceInput, Profile, ReadPolicy,
    Retention, Role,
};
use serde_json::{json, Value};

#[test]
fn exercise_invariants_hold_over_the_synthetic_corpus() {
    let dir = tempfile::tempdir().expect("temporary directory");
    let report =
        memory_ascent_first_breath::exercise::run(&dir.path().join("work")).expect("exercise runs");

    let cross = &report["cross_organ"];
    let topics = report["corpus"]["topics"].as_u64().expect("topics");
    assert_eq!(
        cross["lexical_seed_is_revision_a_only_topics"].as_u64(),
        Some(topics)
    );
    assert_eq!(
        cross["structural_reaches_b_and_c_topics"].as_u64(),
        Some(topics)
    );
    assert_eq!(
        cross["evidence_matches_stored_first_line"],
        cross["evidence_checked"]
    );
    assert_eq!(
        cross["lexical_numerical_bytes_agree"],
        cross["lexical_numerical_bytes_checked"]
    );
    assert_eq!(
        cross["lexical_numerical_bytes_checked"].as_u64(),
        Some(topics)
    );

    let permission = &report["permission"];
    assert_eq!(
        permission["numerical_denied_hits_returned"].as_u64(),
        Some(0)
    );
    assert_eq!(permission["numerical_resolve_refused"], Value::Bool(true));
    assert_eq!(
        permission["lexical_gate_refused_resolution_of_denied_revision"],
        Value::Bool(true)
    );
    assert_eq!(
        permission["consumer_denied_items_returned"].as_u64(),
        Some(0)
    );
    assert_eq!(
        permission["graph_denied_target"]["reaches_c_through_denied_b"],
        Value::Bool(false)
    );

    let supersession = &report["supersession"];
    assert_eq!(supersession["old_generation_state"], "Stale");
    assert_eq!(
        supersession["successor_b_resolves_to_second_revision"],
        Value::Bool(true)
    );
    assert_eq!(
        supersession["old_generation_historical_activation"],
        Value::Bool(true)
    );
    assert_eq!(
        supersession["successor_structural_walk"]["reaches_c_r1"],
        Value::Bool(false)
    );
    assert!(
        supersession["stale_refusal"]
            .as_str()
            .unwrap_or_default()
            .starts_with("STALE"),
        "a stale generation is refused under the current policy"
    );

    let lifecycle = &report["lifecycle"];
    assert_eq!(lifecycle["released"], Value::Bool(true));
    assert_eq!(lifecycle["database_changed_by_release"], Value::Bool(false));
    assert_eq!(lifecycle["integrity_check_passed"], Value::Bool(true));
    assert_eq!(lifecycle["restart_identical_hits"], Value::Bool(true));
    assert_eq!(lifecycle["reopened_successor_state"], "Current");
}

#[test]
fn standalone_consumer_passes_every_behaviour() {
    let dir = tempfile::tempdir().expect("temporary directory");
    let report = memory_ascent_first_breath::standalone::run(&dir.path().join("work"))
        .expect("consumer runs");
    assert_eq!(report["all_passed"], Value::Bool(true), "{report:#}");
}

#[test]
fn gateway_answers_one_frame_per_line_and_refuses_oversized_frames() {
    let dir = tempfile::tempdir().expect("temporary directory");
    let store = dir.path().join("store.sqlite");
    drop(NativeVectorOrgan::open(&store).expect("create empty store"));

    let mut child = Command::new(env!("CARGO_BIN_EXE_first-breath-gateway"))
        .arg("--store")
        .arg(&store)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .expect("spawn gateway");
    let mut stdin = child.stdin.take().expect("gateway stdin");
    stdin
        .write_all(b"{\"op\":\"describe\"}\n")
        .expect("write describe");
    stdin.write_all(b"not json\n").expect("write malformed");
    let oversized = vec![b' '; MAX_FRAME_BYTES + 64];
    stdin.write_all(&oversized).expect("write oversized");
    stdin
        .write_all(b"\n{\"op\":\"release\"}\n")
        .expect("write release");
    drop(stdin);
    let output = child.wait_with_output().expect("gateway exits");
    assert!(output.status.success());

    let responses: Vec<Value> = std::str::from_utf8(&output.stdout)
        .expect("utf-8 responses")
        .lines()
        .map(|line| serde_json::from_str(line).expect("each response is one JSON object"))
        .collect();
    assert_eq!(responses.len(), 4, "one response per request line");
    assert_eq!(responses[0]["ok"], Value::Bool(true));
    assert_eq!(responses[1]["error"]["code"], "MALFORMED_REQUEST");
    assert_eq!(responses[2]["error"]["code"], "FRAME_TOO_LARGE");
    assert_eq!(responses[3]["ok"], Value::Bool(true));
    assert_eq!(responses[3]["result"]["released"], Value::Bool(false));
}

/// Rows, dimension and query of the MCP fixture. Synthetic geometry; no semantic claim.
const FIXTURE_ROWS: usize = 12;
const FIXTURE_DIMENSION: usize = 16;

fn check<T, E: std::fmt::Display>(result: Result<T, E>, what: &str) -> T {
    result.unwrap_or_else(|error| panic!("{what}: {error}"))
}

fn fixture_space() -> NumericalSpace {
    NumericalSpace {
        producer_id: "first-breath-mcp-fixture-v01".into(),
        configuration_sha256: "ab".repeat(32),
        dimension: FIXTURE_DIMENSION as u32,
        metric: Metric::InnerProductF32,
        normalization: Normalization::UnitL2,
        role: Role::Symmetric,
    }
}

/// Deterministic unit rows. Every row has a nonzero norm, so normalization is exact to f32 precision.
fn fixture_vectors() -> Vec<f32> {
    let mut out = Vec::with_capacity(FIXTURE_ROWS * FIXTURE_DIMENSION);
    for row in 0..FIXTURE_ROWS {
        let raw: Vec<f64> = (0..FIXTURE_DIMENSION)
            .map(|column| (((row * 37 + column * 11) % 23) as f64) - 10.5)
            .collect();
        let norm = raw.iter().map(|value| value * value).sum::<f64>().sqrt();
        out.extend(raw.iter().map(|value| (value / norm) as f32));
    }
    out
}

fn fixture_source(db: &mut Database, body: &str) -> RevisionRef {
    let resource = "mcp-fixture:source";
    let revision = "mcp-fixture:source:r1";
    let change = ChangeSet {
        commit_id: "mcp-fixture:source:r1".into(),
        idempotency_key: "mcp-fixture:source:r1:v1".into(),
        resources: vec![ResourceMutation {
            resource_id: resource.into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: revision.into(),
                format_id: "text/utf-8".into(),
                schema_id: "first-breath.mcp-fixture.source.v1".into(),
                payload: body.as_bytes().to_vec(),
            },
        }],
        relations: Vec::new(),
    };
    db.apply_change(&change)
        .unwrap_or_else(|error| panic!("apply fixture source: {error:?}"));
    RevisionRef::new(resource, revision)
}

/// Twelve spans of 24 bytes at a 40-byte stride, all inside one 760-byte source.
fn fixture_occurrences(source: &RevisionRef) -> Vec<OccurrenceInput> {
    (0..FIXTURE_ROWS)
        .map(|row| {
            let start = row as u64 * 40;
            OccurrenceInput {
                occurrence_id: format!("mcp-occ-{row:02}"),
                kind: "span".into(),
                source: source.clone(),
                start,
                end: start + 24,
            }
        })
        .collect()
}

fn hit_pairs(hits: &Value) -> Vec<(u32, u32)> {
    hits.as_array()
        .expect("hits are an array")
        .iter()
        .map(|hit| {
            (
                hit["ordinal"].as_u64().expect("ordinal is an integer") as u32,
                hit["score_bits"]
                    .as_u64()
                    .expect("score_bits is an integer") as u32,
            )
        })
        .collect()
}

/// One MCP server child over newline-delimited JSON-RPC on its standard streams.
struct McpChild {
    child: Child,
    stdin: ChildStdin,
    stdout: BufReader<ChildStdout>,
    next_id: u64,
}

impl McpChild {
    fn spawn(store: &Path) -> Self {
        let mut child = Command::new(env!("CARGO_BIN_EXE_first-breath-mcp"))
            .arg("--store")
            .arg(store)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .expect("spawn MCP server");
        let stdin = child.stdin.take().expect("MCP stdin");
        let stdout = BufReader::new(child.stdout.take().expect("MCP stdout"));
        Self {
            child,
            stdin,
            stdout,
            next_id: 1,
        }
    }

    fn write_line(&mut self, line: &[u8]) {
        self.stdin.write_all(line).expect("write request");
        self.stdin.write_all(b"\n").expect("write newline");
        self.stdin.flush().expect("flush request");
    }

    fn notify(&mut self, method: &str) {
        let frame = json!({"jsonrpc": "2.0", "method": method});
        self.write_line(&serde_json::to_vec(&frame).expect("serialize notification"));
    }

    fn read_response(&mut self) -> Value {
        let mut line = String::new();
        let read = self.stdout.read_line(&mut line).expect("read response");
        assert!(read > 0, "MCP server closed its stdout");
        serde_json::from_str(line.trim_end()).expect("response is one JSON object")
    }

    fn request(&mut self, method: &str, params: Value) -> Value {
        let id = self.next_id;
        self.next_id += 1;
        let frame = json!({"jsonrpc": "2.0", "id": id, "method": method, "params": params});
        self.write_line(&serde_json::to_vec(&frame).expect("serialize request"));
        let response = self.read_response();
        assert_eq!(response["id"], json!(id), "response id matches its request");
        response
    }

    /// Calls a tool and returns its result object. A JSON-RPC error here is a test failure.
    fn call_tool(&mut self, name: &str, arguments: Value) -> Value {
        let response = self.request("tools/call", json!({"name": name, "arguments": arguments}));
        assert!(
            response.get("error").is_none(),
            "tools/call is answered as a result, not a JSON-RPC error: {response}"
        );
        response["result"].clone()
    }

    fn finish(self) {
        let McpChild {
            mut child,
            stdin,
            stdout,
            ..
        } = self;
        drop(stdin);
        drop(stdout);
        let status = child.wait().expect("MCP server exits");
        assert!(
            status.success(),
            "MCP server exits cleanly once stdin closes: {status}"
        );
    }
}

#[test]
fn mcp_surface_answers_match_the_native_organ_bit_for_bit() {
    let dir = tempfile::tempdir().expect("temporary directory");
    let store = dir.path().join("store.sqlite");
    let body = "Fixture sentence for the MCP surface. ".repeat(20);
    let vectors = fixture_vectors();
    let query = vectors[2 * FIXTURE_DIMENSION..3 * FIXTURE_DIMENSION].to_vec();
    let space_id = check(fixture_space().id(), "space identity");
    let space_hex = space_id.to_hex();

    // Native answers come from an in-process organ. It is dropped before the server starts, so the
    // server opens the same store cold and activates the generation over its own connection.
    let (generation, native_approximate, native_refined, native_evidence) = {
        let mut organ = check(NativeVectorOrgan::open(&store), "open store");
        let source = fixture_source(organ.database_mut(), &body);
        let input = GenerationInput {
            label: "mcp-fixture".into(),
            space: fixture_space(),
            bits: 4,
            retention: Retention::ExactBacked,
            occurrences: fixture_occurrences(&source),
            vectors: vectors.clone(),
        };
        let built = check(
            build_generation(organ.database(), &input, &dir.path().join("scratch")),
            "build generation",
        );
        let receipt = check(
            publish_generation(organ.database_mut(), &built),
            "publish generation",
        );
        let generation = receipt.generation.clone();
        check(
            organ.activate(&generation, Profile::Refined, ReadPolicy::RequireCurrent),
            "activate in process",
        );
        let request = |mode: AcquisitionMode| AcquisitionRequest {
            space: space_id,
            query: query.clone(),
            top_k: 5,
            mode,
            policy: ReadPolicy::RequireCurrent,
            denied_sources: HashSet::new(),
        };
        let approximate = check(
            organ.acquire(&request(AcquisitionMode::Approximate)),
            "native approximate acquisition",
        );
        let refined = check(
            organ.acquire(&request(AcquisitionMode::ShortlistExactRefined {
                depth: 8,
            })),
            "native refined acquisition",
        );
        let resolved = check(
            organ.resolve(&generation, 2, ReadPolicy::RequireCurrent, &HashSet::new()),
            "native resolve",
        );
        (
            check(serde_json::to_value(&generation), "generation as JSON"),
            approximate
                .hits
                .iter()
                .map(|hit| (hit.ordinal, hit.score_bits))
                .collect::<Vec<_>>(),
            refined
                .hits
                .iter()
                .map(|hit| (hit.ordinal, hit.score_bits))
                .collect::<Vec<_>>(),
            resolved.evidence_sha256,
        )
    };
    assert_eq!(
        native_approximate.len(),
        5,
        "native approximate returns top_k hits"
    );
    assert_eq!(native_refined.len(), 5, "native refined returns top_k hits");

    let mut server = McpChild::spawn(&store);

    // Before the handshake, only initialize is answered. Anything else is refused.
    let early = server.request("tools/list", json!({}));
    assert_eq!(
        early["error"]["code"], -32002,
        "tools/list before initialize is refused"
    );

    let initialized = server.request(
        "initialize",
        json!({
            "protocolVersion": PROTOCOL_VERSION,
            "capabilities": {},
            "clientInfo": {"name": "first-breath-integration-test", "version": "0.0.0"}
        }),
    );
    assert_eq!(initialized["result"]["protocolVersion"], PROTOCOL_VERSION);
    assert_eq!(initialized["result"]["serverInfo"]["name"], SERVER_NAME);
    // The notification has no id and must produce no response. The next request's id check would
    // catch a stray reply.
    server.notify("notifications/initialized");

    let listed = server.request("tools/list", json!({}));
    let names: Vec<&str> = listed["result"]["tools"]
        .as_array()
        .expect("tool list is an array")
        .iter()
        .map(|tool| tool["name"].as_str().expect("tool name is a string"))
        .collect();
    assert_eq!(
        names,
        TOOL_NAMES.to_vec(),
        "the roster is exactly the six vector tools"
    );

    let described = server.call_tool("vector_describe", json!({}));
    assert_eq!(described["isError"], false);

    let before_activation = server.call_tool(
        "vector_search",
        json!({"space_id": space_hex, "query": query, "top_k": 5, "mode": "approximate"}),
    );
    assert_eq!(before_activation["isError"], true);
    assert_eq!(
        before_activation["structuredContent"]["error"]["code"],
        "NOT_ACTIVATED"
    );

    let activated = server.call_tool(
        "vector_activate",
        json!({"generation": generation, "profile": "refined", "policy": "require_current"}),
    );
    assert_eq!(activated["isError"], false, "{activated}");
    assert_eq!(activated["structuredContent"]["data"]["profile"], "refined");

    let inspected = server.call_tool("vector_inspect", json!({"generation": generation}));
    assert_eq!(inspected["structuredContent"]["data"]["state"], "CURRENT");

    let approximate = server.call_tool(
        "vector_search",
        json!({"space_id": space_hex, "query": query, "top_k": 5, "mode": "approximate"}),
    );
    assert_eq!(approximate["isError"], false, "{approximate}");
    assert_eq!(
        hit_pairs(&approximate["structuredContent"]["data"]["hits"]),
        native_approximate,
        "approximate hits match the native organ in ordinal and score bits"
    );

    let refined = server.call_tool(
        "vector_search",
        json!({
            "space_id": space_hex,
            "query": query,
            "top_k": 5,
            "mode": "shortlist_exact_refined",
            "depth": 8
        }),
    );
    assert_eq!(refined["isError"], false, "{refined}");
    assert_eq!(
        hit_pairs(&refined["structuredContent"]["data"]["hits"]),
        native_refined,
        "refined hits match the native organ in ordinal and score bits"
    );

    let resolved = server.call_tool(
        "vector_resolve",
        json!({"generation": generation, "ordinal": 2}),
    );
    assert_eq!(resolved["isError"], false, "{resolved}");
    assert_eq!(
        resolved["structuredContent"]["data"]["evidence_sha256"].as_str(),
        Some(native_evidence.as_str()),
        "resolved evidence digest matches the native organ"
    );

    // Refusals at the tool boundary. Each is a tool error, not a process failure.
    let unknown = server.call_tool("vector_drop", json!({}));
    assert_eq!(unknown["isError"], true);
    assert_eq!(
        unknown["structuredContent"]["error"]["code"],
        "INVALID_TOOL_CALL"
    );

    let smuggled_op = server.call_tool(
        "vector_search",
        json!({"op": "describe", "space_id": space_hex, "query": query, "top_k": 5, "mode": "approximate"}),
    );
    assert_eq!(smuggled_op["isError"], true);
    assert_eq!(
        smuggled_op["structuredContent"]["error"]["code"],
        "INVALID_TOOL_CALL"
    );

    let release_with_arguments = server.call_tool("vector_release", json!({"force": true}));
    assert_eq!(release_with_arguments["isError"], true);
    assert_eq!(
        release_with_arguments["structuredContent"]["error"]["code"],
        "INVALID_TOOL_CALL"
    );

    // An oversized line is refused as a JSON-RPC error with a null id, and the server keeps serving.
    server.write_line(&vec![b' '; MAX_FRAME_BYTES + 64]);
    let refused = server.read_response();
    assert_eq!(refused["id"], Value::Null);
    assert_eq!(refused["error"]["code"], -32600);
    let still_serving = server.request("ping", json!({}));
    assert!(
        still_serving["result"].is_object(),
        "ping answers after an oversized frame"
    );

    let released = server.call_tool("vector_release", json!({}));
    assert_eq!(released["isError"], false);
    assert_eq!(released["structuredContent"]["data"]["released"], true);
    assert_eq!(
        released["structuredContent"]["data"]["database_changed"],
        false
    );

    server.finish();
}
