//! Protocol tests for the successor gateway.
//!
//! Each numerical answer is compared byte-for-byte with the answer the sibling
//! `memory-ascent-first-breath` server gives in-process, and each inherited answer
//! with the answer the BC1-03 port gives in-process. The gateway is a router, so
//! equality is the contract.

use std::{
    io::Write,
    path::{Path, PathBuf},
    process::{Command, ExitStatus, Stdio},
};

use memory_ascent_bc1_03::{
    AuthorizationPolicy, Database, McpServer as InheritedServer, WriteScope,
};
use memory_ascent_first_breath::mcp::McpServer as NumericalServer;
use memory_ascent_vector::NativeVectorOrgan;
use serde_json::{Value, json};
use tempfile::TempDir;

const GATEWAY: &str = env!("CARGO_BIN_EXE_bc1-03-numerical-gateway");
const INHERITED_TOOLS: [&str; 8] = [
    "resource_get",
    "revision_get",
    "payload_read",
    "relation_trace",
    "generation_inspect",
    "coordinate_resolve",
    "changeset_apply",
    "system_status",
];
const NUMERICAL_TOOLS: [&str; 6] = [
    "vector_describe",
    "vector_inspect",
    "vector_activate",
    "vector_search",
    "vector_resolve",
    "vector_release",
];

struct Stores {
    _dir: TempDir,
    database: PathBuf,
    numerical: PathBuf,
}

fn stores() -> Stores {
    let dir = TempDir::new().expect("temporary directory");
    let database = dir.path().join("bc1.sqlite");
    let numerical = dir.path().join("vector.sqlite");
    drop(Database::open(&database).expect("create BC1-03 store"));
    drop(NativeVectorOrgan::open(&numerical).expect("create numerical store"));
    Stores {
        _dir: dir,
        database,
        numerical,
    }
}

fn both_args(stores: &Stores) -> Vec<String> {
    vec![
        "--database".into(),
        path_text(&stores.database),
        "--numerical-store".into(),
        path_text(&stores.numerical),
    ]
}

fn path_text(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

fn initialize(id: u64) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id,
        "method": "initialize",
        "params": {
            "protocolVersion": "2025-11-25",
            "capabilities": {},
            "clientInfo": {"name": "composite-test", "version": "0"},
        },
    })
}

fn initialized() -> Value {
    json!({"jsonrpc": "2.0", "method": "notifications/initialized"})
}

fn call(id: u64, name: &str, arguments: Value) -> Value {
    json!({
        "jsonrpc": "2.0",
        "id": id,
        "method": "tools/call",
        "params": {"name": name, "arguments": arguments},
    })
}

fn tools_list(id: u64) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "method": "tools/list"})
}

fn bytes(frame: &Value) -> Vec<u8> {
    serde_json::to_vec(frame).expect("serialize frame")
}

fn lines(frames: &[Value]) -> Vec<u8> {
    let mut input = Vec::new();
    for frame in frames {
        input.extend_from_slice(&bytes(frame));
        input.push(b'\n');
    }
    input
}

struct Session {
    status: ExitStatus,
    stdout: Vec<Vec<u8>>,
    stderr: String,
}

fn run_raw(args: &[String], input: Vec<u8>) -> Session {
    let mut child = Command::new(GATEWAY)
        .args(args)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .expect("spawn successor gateway");
    {
        let mut stdin = child.stdin.take().expect("gateway stdin");
        stdin.write_all(&input).expect("write requests");
    }
    let output = child.wait_with_output().expect("gateway output");
    Session {
        status: output.status,
        stdout: output
            .stdout
            .split(|byte| *byte == b'\n')
            .filter(|line| !line.is_empty())
            .map(<[u8]>::to_vec)
            .collect(),
        stderr: String::from_utf8_lossy(&output.stderr).into_owned(),
    }
}

fn run(args: &[String], frames: &[Value]) -> Session {
    run_raw(args, lines(frames))
}

fn parse(line: &[u8]) -> Value {
    serde_json::from_slice(line).expect("response is JSON")
}

fn inherited_oracle(stores: &Stores) -> InheritedServer {
    InheritedServer::new(
        Database::open(&stores.database).expect("open BC1-03 store"),
        AuthorizationPolicy::ReadOnly,
        WriteScope {
            scope_id: String::new(),
            resource_prefix: String::new(),
        },
    )
}

fn numerical_oracle(stores: &Stores) -> NumericalServer {
    NumericalServer::new(NativeVectorOrgan::open(&stores.numerical).expect("open numerical store"))
}

fn tool_names(response: &Value) -> Vec<String> {
    let mut names: Vec<String> = response["result"]["tools"]
        .as_array()
        .expect("tools array")
        .iter()
        .map(|tool| tool["name"].as_str().expect("tool name").to_owned())
        .collect();
    names.sort();
    names
}

#[test]
fn initialize_reports_the_successor_identity_and_sends_no_reply_to_the_notification() {
    let stores = stores();
    let session = run(&both_args(&stores), &[initialize(1), initialized()]);
    assert!(session.status.success(), "stderr: {}", session.stderr);
    assert_eq!(session.stdout.len(), 1, "a notification receives no reply");
    let reply = parse(&session.stdout[0]);
    assert_eq!(reply["result"]["protocolVersion"], "2025-11-25");
    assert_eq!(
        reply["result"]["serverInfo"]["name"],
        "memory-ascent-bc1-03-numerical-gateway"
    );
    assert_eq!(reply["result"]["serverInfo"]["version"], "0.4.0");
}

#[test]
fn tools_list_merges_the_two_rosters_exactly_once_each() {
    let stores = stores();
    let session = run(
        &both_args(&stores),
        &[initialize(1), initialized(), tools_list(2)],
    );
    assert!(session.status.success(), "stderr: {}", session.stderr);
    let names = tool_names(&parse(&session.stdout[1]));
    let mut expected: Vec<String> = INHERITED_TOOLS
        .iter()
        .chain(NUMERICAL_TOOLS.iter())
        .map(|name| (*name).to_owned())
        .collect();
    expected.sort();
    assert_eq!(names, expected);
    assert_eq!(names.len(), 14);
}

#[test]
fn numerical_answers_are_byte_identical_to_the_sibling_server() {
    let stores = stores();
    let describe = call(2, "vector_describe", json!({}));
    let inspect = call(
        3,
        "vector_inspect",
        json!({"generation": {"resource_id": "absent", "revision_id": "absent:r1"}}),
    );
    let session = run(
        &both_args(&stores),
        &[
            initialize(1),
            initialized(),
            describe.clone(),
            inspect.clone(),
        ],
    );
    assert!(session.status.success(), "stderr: {}", session.stderr);

    let mut sibling = numerical_oracle(&stores);
    sibling.process_frame(&bytes(&initialize(1)));
    sibling.process_frame(&bytes(&initialized()));
    let expected_describe = sibling.process_frame(&bytes(&describe)).expect("reply");
    let expected_inspect = sibling.process_frame(&bytes(&inspect)).expect("reply");
    assert_eq!(session.stdout[1], expected_describe);
    assert_eq!(session.stdout[2], expected_inspect);
}

#[test]
fn inherited_answers_are_byte_identical_to_the_bc1_03_port() {
    let stores = stores();
    let status = call(2, "system_status", json!({}));
    let session = run(
        &both_args(&stores),
        &[initialize(1), initialized(), status.clone()],
    );
    assert!(session.status.success(), "stderr: {}", session.stderr);

    let mut inherited = inherited_oracle(&stores);
    inherited.process_frame(&bytes(&initialize(1)));
    inherited.process_frame(&bytes(&initialized()));
    let expected = inherited.process_frame(&bytes(&status)).expect("reply");
    assert_eq!(session.stdout[1], expected);
}

#[test]
fn requests_before_the_handshake_are_refused_by_each_authority_as_it_refuses_alone() {
    let stores = stores();
    let numerical_call = call(1, "vector_describe", json!({}));
    let inherited_call = call(2, "system_status", json!({}));
    let session = run(
        &both_args(&stores),
        &[numerical_call.clone(), inherited_call.clone()],
    );
    assert!(session.status.success(), "stderr: {}", session.stderr);

    let mut sibling = numerical_oracle(&stores);
    let expected_numerical = sibling
        .process_frame(&bytes(&numerical_call))
        .expect("reply");
    let mut inherited = inherited_oracle(&stores);
    let expected_inherited = inherited
        .process_frame(&bytes(&inherited_call))
        .expect("reply");
    assert_eq!(session.stdout[0], expected_numerical);
    assert_eq!(session.stdout[1], expected_inherited);
    assert_eq!(parse(&session.stdout[0])["error"]["code"], -32002);
}

#[test]
fn without_a_numerical_store_only_the_inherited_roster_is_offered() {
    let stores = stores();
    let args = vec!["--database".to_owned(), path_text(&stores.database)];
    let describe = call(3, "vector_describe", json!({}));
    let session = run(
        &args,
        &[
            initialize(1),
            initialized(),
            tools_list(2),
            describe.clone(),
        ],
    );
    assert!(session.status.success(), "stderr: {}", session.stderr);

    let names = tool_names(&parse(&session.stdout[1]));
    let mut expected: Vec<String> = INHERITED_TOOLS
        .iter()
        .map(|name| (*name).to_owned())
        .collect();
    expected.sort();
    assert_eq!(names, expected);

    let mut inherited = inherited_oracle(&stores);
    inherited.process_frame(&bytes(&initialize(1)));
    inherited.process_frame(&bytes(&initialized()));
    let expected_refusal = inherited.process_frame(&bytes(&describe)).expect("reply");
    assert_eq!(session.stdout[2], expected_refusal);
    assert!(parse(&session.stdout[2]).get("error").is_some());
}

#[test]
fn an_oversized_frame_is_discarded_and_the_session_continues() {
    let stores = stores();
    let mut input = vec![b'a'; 1024 * 1024 + 16];
    input.push(b'\n');
    input.extend_from_slice(&lines(&[initialize(1)]));
    let session = run_raw(&both_args(&stores), input);
    assert!(session.status.success(), "stderr: {}", session.stderr);
    let refusal = parse(&session.stdout[0]);
    assert_eq!(refusal["error"]["code"], -32600);
    assert!(
        refusal["error"]["message"]
            .as_str()
            .unwrap_or_default()
            .contains("frame discarded")
    );
    assert_eq!(
        parse(&session.stdout[1])["result"]["serverInfo"]["version"],
        "0.4.0"
    );
}

#[test]
fn an_unterminated_final_frame_closes_the_transport_with_a_structured_error() {
    let stores = stores();
    let mut input = lines(&[initialize(1)]);
    input.extend_from_slice(b"{\"jsonrpc\":\"2.0\"");
    let session = run_raw(&both_args(&stores), input);
    assert!(session.status.success(), "stderr: {}", session.stderr);
    assert_eq!(session.stdout.len(), 2);
    assert_eq!(parse(&session.stdout[1])["error"]["code"], -32600);
}

#[test]
fn a_numerical_store_that_does_not_exist_is_refused_and_never_created() {
    let stores = stores();
    let missing = stores._dir.path().join("never-created.sqlite");
    let args = vec![
        "--database".to_owned(),
        path_text(&stores.database),
        "--numerical-store".to_owned(),
        path_text(&missing),
    ];
    let session = run_raw(&args, Vec::new());
    assert!(!session.status.success());
    assert!(
        session.stderr.contains("must already exist"),
        "stderr: {}",
        session.stderr
    );
    assert!(
        !missing.exists(),
        "the gateway must not create the numerical store"
    );
}

#[test]
fn a_missing_database_argument_is_refused() {
    let session = run_raw(&[], Vec::new());
    assert!(!session.status.success());
    assert!(
        session.stderr.contains("--database is required"),
        "stderr: {}",
        session.stderr
    );
}
