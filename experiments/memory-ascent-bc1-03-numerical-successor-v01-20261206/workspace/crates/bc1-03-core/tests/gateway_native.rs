use std::{
    io::{BufRead, BufReader, Write},
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
};

use memory_ascent_bc1_03::{
    AuthorizationPolicy, ChangeSet, Database, NativeOperation, NativeResponse, PayloadRange,
    PayloadReadMode, RelationDirection, RelationInput, RelationKind, RequestedRange,
    ResourceMutation, RevisionInput, RevisionRef, WriteScope, dispatch_native, response_to_json,
};
use serde_json::{Value, json};

fn insert_fixture(path: &std::path::Path) {
    let mut db = Database::open(path).unwrap();
    db.apply_change(&ChangeSet {
        commit_id: "fixture-commit".into(),
        idempotency_key: "fixture-key".into(),
        resources: vec![
            mutation("fixture:a", "a-r1", b"abc".to_vec()),
            mutation("fixture:b", "b-r1", b"abc".to_vec()),
        ],
        relations: vec![RelationInput {
            relation_id: "fixture:rel".into(),
            kind: RelationKind::DependsOn,
            from: RevisionRef::new("fixture:a", "a-r1"),
            to: RevisionRef::new("fixture:b", "b-r1"),
        }],
    })
    .unwrap();
}

fn mutation(resource: &str, revision: &str, payload: Vec<u8>) -> ResourceMutation {
    ResourceMutation {
        resource_id: resource.into(),
        expected_current: None,
        revision: RevisionInput {
            revision_id: revision.into(),
            format_id: "application/octet-stream".into(),
            schema_id: "fixture/v1".into(),
            payload,
        },
    }
}

fn start_gateway(
    path: &std::path::Path,
    writer: bool,
) -> (Child, ChildStdin, BufReader<ChildStdout>) {
    let mut command = Command::new(env!("CARGO_BIN_EXE_bc1-03-gateway"));
    command
        .arg("--database")
        .arg(path)
        .arg("--policy")
        .arg(if writer { "writer" } else { "read-only" })
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    if writer {
        command
            .arg("--write-scope-id")
            .arg("test-scope")
            .arg("--write-resource-prefix")
            .arg("test:");
    }
    let mut child = command.spawn().unwrap();
    let input = child.stdin.take().unwrap();
    let output = BufReader::new(child.stdout.take().unwrap());
    (child, input, output)
}

fn request(
    input: &mut ChildStdin,
    output: &mut BufReader<ChildStdout>,
    id: u64,
    method: &str,
    params: Value,
) -> Value {
    let line = json!({"jsonrpc":"2.0","id":id,"method":method,"params":params});
    serde_json::to_writer(&mut *input, &line).unwrap();
    input.write_all(b"\n").unwrap();
    input.flush().unwrap();
    let mut response = Vec::new();
    output.read_until(b'\n', &mut response).unwrap();
    serde_json::from_slice(&response).unwrap()
}

fn initialize(input: &mut ChildStdin, output: &mut BufReader<ChildStdout>) {
    let response = request(
        input,
        output,
        1,
        "initialize",
        json!({"protocolVersion":"2025-11-25","capabilities":{},"clientInfo":{"name":"independent-rust-client","version":"1"}}),
    );
    assert_eq!(response["result"]["protocolVersion"], "2025-11-25");
    input
        .write_all(b"{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}\n")
        .unwrap();
    input.flush().unwrap();
}

fn call_tool(
    input: &mut ChildStdin,
    output: &mut BufReader<ChildStdout>,
    id: u64,
    name: &str,
    arguments: Value,
) -> Value {
    request(
        input,
        output,
        id,
        "tools/call",
        json!({"name":name,"arguments":arguments}),
    )
}

#[test]
fn direct_native_and_independent_stdio_mcp_results_match_and_authority_is_bound() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("native-mcp.sqlite");
    insert_fixture(&path);

    let mut direct_db = Database::open(&path).unwrap();
    let empty_scope = WriteScope {
        scope_id: String::new(),
        resource_prefix: String::new(),
    };
    let native_resource = dispatch_native(
        &mut direct_db,
        AuthorizationPolicy::ReadOnly,
        &empty_scope,
        NativeOperation::ResourceGet {
            resource_id: "fixture:a".into(),
        },
    )
    .unwrap();
    let native_revision = dispatch_native(
        &mut direct_db,
        AuthorizationPolicy::ReadOnly,
        &empty_scope,
        NativeOperation::RevisionGet {
            reference: RevisionRef::new("fixture:a", "a-r1"),
        },
    )
    .unwrap();
    let native_payload = dispatch_native(
        &mut direct_db,
        AuthorizationPolicy::ReadOnly,
        &empty_scope,
        NativeOperation::PayloadRead {
            reference: RevisionRef::new("fixture:a", "a-r1"),
            mode: PayloadReadMode::OrdinaryRange,
            ranges: vec![RequestedRange {
                offset: 0,
                length: 3,
            }],
        },
    )
    .unwrap();
    let native_relations = dispatch_native(
        &mut direct_db,
        AuthorizationPolicy::ReadOnly,
        &empty_scope,
        NativeOperation::RelationTrace {
            reference: RevisionRef::new("fixture:a", "a-r1"),
            direction: RelationDirection::Outgoing,
            limit: 8,
        },
    )
    .unwrap();
    assert!(
        matches!(native_payload, NativeResponse::Payload { ref ranges, .. } if ranges == &vec![b"abc".to_vec()])
    );
    assert!(
        matches!(native_relations, NativeResponse::Relations { ref records, .. } if records.len() == 1)
    );
    drop(direct_db);

    let (mut child, mut input, mut output) = start_gateway(&path, false);
    initialize(&mut input, &mut output);
    let listing = request(&mut input, &mut output, 2, "tools/list", json!({}));
    assert_eq!(listing["result"]["tools"].as_array().unwrap().len(), 8);

    let resource = call_tool(
        &mut input,
        &mut output,
        3,
        "resource_get",
        json!({"resource_id":"fixture:a"}),
    );
    assert_eq!(
        resource["result"]["structuredContent"]["data"],
        response_to_json(&native_resource)
    );
    let revision = call_tool(
        &mut input,
        &mut output,
        4,
        "revision_get",
        json!({"reference":{"resource_id":"fixture:a","revision_id":"a-r1"}}),
    );
    assert_eq!(
        revision["result"]["structuredContent"]["data"],
        response_to_json(&native_revision)
    );
    let payload = call_tool(
        &mut input,
        &mut output,
        5,
        "payload_read",
        json!({
            "reference":{"resource_id":"fixture:a","revision_id":"a-r1"},"mode":"ordinary_range","ranges":[{"offset":"0","length":3}]
        }),
    );
    assert_eq!(
        payload["result"]["structuredContent"]["data"],
        response_to_json(&native_payload)
    );
    let relation = call_tool(
        &mut input,
        &mut output,
        6,
        "relation_trace",
        json!({
            "reference":{"resource_id":"fixture:a","revision_id":"a-r1"},"direction":"outgoing","limit":8
        }),
    );
    assert_eq!(
        relation["result"]["structuredContent"]["data"],
        response_to_json(&native_relations)
    );

    let refused = call_tool(
        &mut input,
        &mut output,
        7,
        "changeset_apply",
        json!({
            "scope_id":"wrong","operation_class":"resource_revision_publish",
            "change":{"commit_id":"c","idempotency_key":"k","resources":[{"resource_id":"fixture:denied","expected_current":null,"revision":{"revision_id":"r1","format_id":"application/octet-stream","schema_id":"v1","payload_hex":"not-hex"}}],"relations":[]},
            "expected_heads":[{"resource_id":"fixture:denied","current_revision_id":null}]
        }),
    );
    assert_eq!(refused["result"]["isError"], true);
    assert_eq!(
        refused["result"]["structuredContent"]["error"]["code"],
        "ACCESS_DENIED"
    );
    let absent = call_tool(
        &mut input,
        &mut output,
        8,
        "resource_get",
        json!({"resource_id":"fixture:denied"}),
    );
    assert_eq!(
        absent["result"]["structuredContent"]["data"]["resource"],
        Value::Null
    );
    drop(input);
    let status = child.wait().unwrap();
    assert!(status.success());

    let (mut writer_child, mut writer_input, mut writer_output) = start_gateway(&path, true);
    initialize(&mut writer_input, &mut writer_output);
    let mutation_args = json!({
        "scope_id":"test-scope","operation_class":"resource_revision_publish",
        "change":{"commit_id":"test-commit","idempotency_key":"test-idempotency","resources":[{"resource_id":"test:item","expected_current":null,"revision":{"revision_id":"r1","format_id":"application/octet-stream","schema_id":"v1","payload_hex":"64617461"}}],"relations":[]},
        "expected_heads":[{"resource_id":"test:item","current_revision_id":null}]
    });
    let committed = call_tool(
        &mut writer_input,
        &mut writer_output,
        9,
        "changeset_apply",
        mutation_args.clone(),
    );
    assert_eq!(committed["result"]["isError"], false);
    let replayed = call_tool(
        &mut writer_input,
        &mut writer_output,
        10,
        "changeset_apply",
        mutation_args.clone(),
    );
    assert_eq!(
        replayed["result"]["structuredContent"]["data"]["receipt"]["replayed"],
        true
    );
    let mut conflict_args = mutation_args;
    conflict_args["change"]["commit_id"] = json!("different-commit");
    let conflict = call_tool(
        &mut writer_input,
        &mut writer_output,
        11,
        "changeset_apply",
        conflict_args,
    );
    assert_eq!(
        conflict["result"]["structuredContent"]["error"]["code"],
        "IDEMPOTENCY_CONFLICT"
    );
    let outside_scope = call_tool(
        &mut writer_input,
        &mut writer_output,
        12,
        "changeset_apply",
        json!({
            "scope_id":"test-scope","operation_class":"resource_revision_publish",
            "change":{"commit_id":"c2","idempotency_key":"k2","resources":[{"resource_id":"fixture:outside","expected_current":null,"revision":{"revision_id":"r1","format_id":"application/octet-stream","schema_id":"v1","payload_hex":"00"}}],"relations":[]},
            "expected_heads":[{"resource_id":"fixture:outside","current_revision_id":null}]
        }),
    );
    assert_eq!(
        outside_scope["result"]["structuredContent"]["error"]["code"],
        "ACCESS_DENIED"
    );
    drop(writer_input);
    assert!(writer_child.wait().unwrap().success());
}

#[test]
fn frame_and_protocol_errors_are_bounded_and_keep_stdout_json_only() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("protocol-errors.sqlite");
    let _db = Database::open(&path).unwrap();
    let (mut child, mut input, mut output) = start_gateway(&path, false);
    let mut malformed = b"{bad json}\n".to_vec();
    input.write_all(&malformed).unwrap();
    let mut line = Vec::new();
    output.read_until(b'\n', &mut line).unwrap();
    let response: Value = serde_json::from_slice(&line).unwrap();
    assert_eq!(response["error"]["code"], -32700);
    malformed.clear();
    input
        .write_all(vec![b'x'; 1024 * 1024 + 1].as_slice())
        .unwrap();
    input.write_all(b"\n").unwrap();
    input.flush().unwrap();
    line.clear();
    output.read_until(b'\n', &mut line).unwrap();
    let response: Value = serde_json::from_slice(&line).unwrap();
    assert_eq!(response["error"]["code"], -32600);
    drop(input);
    assert!(child.wait().unwrap().success());
}

#[test]
fn ordinary_range_and_utf8_integrity_contract_remains_distinct() {
    let directory = tempfile::tempdir().unwrap();
    let path = directory.path().join("utf8.sqlite");
    let mut db = Database::open(&path).unwrap();
    db.apply_change(&ChangeSet {
        commit_id: "utf8-create".into(),
        idempotency_key: "utf8-key".into(),
        resources: vec![ResourceMutation {
            resource_id: "fixture:utf8".into(),
            expected_current: None,
            revision: RevisionInput {
                revision_id: "r1".into(),
                format_id: "text/utf-8".into(),
                schema_id: "v1".into(),
                payload: "É\r\n🦊".as_bytes().to_vec(),
            },
        }],
        relations: vec![],
    })
    .unwrap();
    assert_eq!(
        db.read_text_range(
            &RevisionRef::new("fixture:utf8", "r1"),
            PayloadRange {
                offset: 0,
                length: 2
            }
        )
        .unwrap(),
        "É"
    );
    assert!(
        db.read_text_range(
            &RevisionRef::new("fixture:utf8", "r1"),
            PayloadRange {
                offset: 1,
                length: 1
            }
        )
        .is_err()
    );
}
