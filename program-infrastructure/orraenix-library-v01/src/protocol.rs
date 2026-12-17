use super::*;
use std::io::{BufRead, Read, Write};

const MAX_REQUEST: usize = 262_144;
const MAX_RESPONSE: usize = 12 * 1024 * 1024;
const R03_TOOLS: &[&str] = &[
    "recall",
    "graph_explore",
    "evidence_collect",
    "connection_propose",
    "numerical_search",
];

// Arguments are validated by the native request decoders as well as the host scope checks.
const TOOLS: &[(&str, &str, &[&str])] = &[
    (
        "research_publish",
        "Publish proposed research records through native transactions",
        &["domain", "request"],
    ),
    (
        "legacy_resolve",
        "Resolve an authorized legacy identity mapping",
        &["domain", "source_system", "source_key"],
    ),
    (
        "document_patch",
        "Append or replace a UTF-8 interval against an expected revision",
        &[
            "domain",
            "local_id",
            "expected_revision",
            "operation_id",
            "text",
        ],
    ),
    (
        "evidence_list",
        "List authorized source bindings for a pinned record",
        &["domain", "reference"],
    ),
    (
        "workspace_discover",
        "List authorized workspace domains",
        &[],
    ),
    (
        "archive_search",
        "Search one or more authorized archives",
        &["domains", "query"],
    ),
    (
        "recall",
        "Run native Recall with explicitly selected acquisition lanes",
        &["domains", "query", "lanes"],
    ),
    (
        "lexical_lookup",
        "Look up an exact Chrysalis key on a pinned snapshot and return authorized current source references",
        &["domain", "generation", "snapshot_sha256", "key"],
    ),
    (
        "numerical_search",
        "Run one bounded First Breath search, resolve authorized source intervals and release the activation",
        &["domain", "generation", "query", "top_k", "mode"],
    ),
    ("records_list", "List bounded records", &["domain"]),
    (
        "record_current",
        "Inspect the current record by local identity",
        &["domain", "local_id"],
    ),
    (
        "record_inspect",
        "Inspect a pinned resource revision",
        &["domain", "reference"],
    ),
    (
        "record_history",
        "List visible revision identities",
        &["domain", "local_id"],
    ),
    (
        "revision_compare",
        "Compare two pinned revisions",
        &["domain", "older", "newer"],
    ),
    (
        "source_read",
        "Read an authorized exact byte interval",
        &["domain", "reference", "length"],
    ),
    (
        "evidence_read",
        "Resolve an exact supporting span",
        &["domain", "reference", "binding_id"],
    ),
    (
        "research_graph",
        "Project bounded recorded relations and ancestry",
        &["domain"],
    ),
    (
        "graph_explore",
        "Explore recorded relations with explicit direction and work limits",
        &[
            "domain",
            "roots",
            "direction",
            "hops",
            "max_nodes",
            "max_edges",
        ],
    ),
    (
        "graph_snapshot",
        "Fetch a revision-pinned, compact graph snapshot of authorized recorded relations",
        &["domains"],
    ),
    (
        "evidence_collect",
        "Acquire a bounded batch of exact source-bound evidence spans",
        &["domain", "items", "max_bytes"],
    ),
    (
        "project_orientation",
        "Read a current maintained project view",
        &["domain", "local_id"],
    ),
    ("lifeboat_list", "Discover project capsules", &["domain"]),
    (
        "lifeboat_read",
        "Inspect an exact capsule revision",
        &["domain", "reference"],
    ),
    (
        "lifeboat_resume",
        "Acquire a bounded capsule resume package",
        &["domain", "request"],
    ),
    (
        "lifeboat_create",
        "Create an authored capsule",
        &["domain", "request"],
    ),
    (
        "lifeboat_update",
        "Revise a capsule with a compare-and-swap request",
        &["domain", "request"],
    ),
    (
        "lifeboat_checkpoint",
        "Commit a capsule checkpoint",
        &["domain", "request"],
    ),
    (
        "lifeboat_prune",
        "Apply curator-directed pruning",
        &["domain", "request"],
    ),
    ("lifeboat_fork", "Fork a capsule", &["domain", "request"]),
    (
        "lifeboat_merge",
        "Apply an explicit selective capsule merge",
        &["domain", "request"],
    ),
    (
        "lifeboat_archive",
        "Archive a capsule",
        &["domain", "request"],
    ),
    (
        "capability_find",
        "Discover native capabilities",
        &["domain", "query"],
    ),
    (
        "capability_check",
        "Check a capability, schema and inputs",
        &["domain", "reference", "schema_tag"],
    ),
    (
        "procedure_read",
        "Inspect a registered procedure",
        &["domain", "local_id"],
    ),
    (
        "capability_invoke",
        "Invoke an admitted native capability",
        &["domain", "request"],
    ),
    (
        "task_read",
        "Inspect a native task or obligation",
        &["domain", "local_id"],
    ),
    (
        "claim_inspect",
        "Inspect an existing claim and its justification",
        &["domain", "reference"],
    ),
    ("maintenance_list", "List maintenance jobs", &["domain"]),
    (
        "maintenance_tick",
        "Exercise bounded native maintenance",
        &["domain"],
    ),
    (
        "representations",
        "List native representation generations",
        &["domain"],
    ),
    (
        "view_refresh",
        "Refresh a maintained view against its expected revision",
        &["domain", "local_id", "expected_revision", "operation_id"],
    ),
    (
        "foxglove_perspective",
        "Read a branch-qualified, authorized narrative projection",
        &["domain", "branch"],
    ),
    (
        "document_publish",
        "Create or revise a Notebook document. For proposed Library metadata, use library_registration=true, shared=true, title 'Library registration', local_id 'library-request-' plus operation_id, text JSON {campaign,attempt,status,sources:[{local_id,revision_id}]}. Use 1-15 current shared Notebook sources. Status completed, failed, partial, null, aborted or superseded. Retry identical request for verified receipt.",
        &["domain", "title", "local_id", "operation_id", "text"],
    ),
    (
        "connection_propose",
        "Publish an evidence-bound scientist proposal in the Notebook; never promotes canonical knowledge",
        &["domain", "request"],
    ),
    (
        "working_observation",
        "Publish a working observation",
        &["domain", "title", "local_id", "operation_id", "text"],
    ),
    (
        "annotation_publish",
        "Publish a separately authored annotation",
        &[
            "domain",
            "title",
            "local_id",
            "operation_id",
            "text",
            "target",
        ],
    ),
    (
        "agent_message",
        "Retain an agent message as exact source",
        &["domain", "title", "local_id", "operation_id", "text"],
    ),
];

fn schema(required: &[&str]) -> Value {
    let mut props = serde_json::Map::new();
    for field in required {
        let shape = match *field {
            "domains" => {
                json!({"type":"array","items":{"type":"string"},"minItems":1,"maxItems":8})
            }
            "length" => json!({"type":"integer","minimum":0,"maximum":16384}),
            "request" | "reference" | "older" | "newer" | "target" => json!({"type":"object"}),
            "roots" | "items" | "lanes" => json!({"type":"array","minItems":1,"maxItems":32}),
            "hops" => json!({"type":"integer","minimum":0,"maximum":3}),
            "max_nodes" => json!({"type":"integer","minimum":1,"maximum":96}),
            "max_edges" => json!({"type":"integer","minimum":1,"maximum":384}),
            "max_bytes" => json!({"type":"integer","minimum":1,"maximum":16384}),
            "direction" => json!({"type":"string","enum":["both","outgoing","incoming"]}),
            _ => json!({"type":"string"}),
        };
        props.insert((*field).into(), shape);
    }
    if required.contains(&"text") && required.contains(&"title") && !required.contains(&"target"){
        props.insert("shared".into(),json!({"type":"boolean"}));
        props.insert("library_registration".into(),json!({"type":"boolean","description":"Explicit proposed metadata submission. Omit on ordinary notes."}));
    }
    json!({"type":"object","properties":props,"required":required,"additionalProperties":true})
}
fn rpc_err(id: Value, code: i32, message: &str) -> Value {
    json!({"jsonrpc":"2.0","id":id,"error":{"code":code,"message":message}})
}

pub fn serve(
    workspace: &mut crate::outbox::Session,
    mut reader: impl BufRead,
    mut writer: impl Write,
) -> std::io::Result<()> {
    let mut line = Vec::new();
    let mut initialized = false;
    loop {
        line.clear();
        if reader
            .by_ref()
            .take((MAX_REQUEST + 1) as u64)
            .read_until(b'\n', &mut line)?
            == 0
        {
            return Ok(());
        }
        if line.len() > MAX_REQUEST {
            return Err(std::io::Error::new(
                std::io::ErrorKind::InvalidData,
                "request too large",
            ));
        }
        let response = match serde_json::from_slice::<Value>(&line) {
            Ok(request) => dispatch(workspace, &request, &mut initialized),
            Err(_) => Some(rpc_err(Value::Null, -32700, "invalid JSON")),
        };
        if let Some(response) = response {
            let mut data = serde_json::to_vec(&response)?;
            if data.len() > MAX_RESPONSE {
                data = serde_json::to_vec(&rpc_err(
                    response["id"].clone(),
                    -32002,
                    "response budget exceeded",
                ))?;
            }
            writer.write_all(&data)?;
            writer.write_all(b"\n")?;
            writer.flush()?;
        }
    }
}

fn dispatch(workspace: &mut crate::outbox::Session, r: &Value, initialized: &mut bool) -> Option<Value> {
    if r["jsonrpc"] != "2.0" || !r["method"].is_string() {
        return Some(rpc_err(r["id"].clone(), -32600, "invalid request"));
    }
    let method = r["method"].as_str()?;
    let id = r.get("id")?.clone();
    let p = &r["params"];
    let result = match method {
        "initialize" => {
            *initialized = true;
            json!({"protocolVersion":"2024-11-05","serverInfo":{"name":"orraenix-workspace","version":"0.1.0"},
                "capabilities":{"tools":{"listChanged":false}}})
        }
        "ping" => json!({}),
        _ if !*initialized => {
            return Some(rpc_err(
                id,
                -32000,
                "initialize the workspace session first",
            ));
        }
        "tools/list" => json!({"tools":TOOLS.iter().filter(|(n,_,_)|
            (*n != "lexical_lookup" || workspace.lexical)
                && (workspace.r03 || !R03_TOOLS.contains(n))).map(|(n,d,r)|
            json!({"name":n,"description":d,"inputSchema":schema(r)})).collect::<Vec<_>>() }),
        "tools/call" => {
            let name = p["name"].as_str().unwrap_or_default();
            let Some((_, _, required)) = TOOLS.iter().find(|(n, _, _)| *n == name) else {
                return Some(rpc_err(id, -32602, "unknown tool"));
            };
            if R03_TOOLS.contains(&name) && !workspace.r03 {
                return Some(rpc_err(
                    id,
                    -32602,
                    "R03 instruments are not enabled for this host",
                ));
            }
            let empty = json!({});
            let args = p.get("arguments").unwrap_or(&empty);
            if required.iter().any(|key| args.get(*key).is_none()) {
                return Some(rpc_err(id, -32602, "missing required argument"));
            }
            let mut answer = workspace.call(name, args);
            // Re-enter the same native idempotency check. Never generate a new key.
            if matches!(name, "document_publish"|"document_patch"|"working_observation"|"annotation_publish")
                && args["operation_id"].is_string()
                && answer.as_ref().err().is_some_and(|e|safe_error(e.as_ref())=="RESOURCE_UNAVAILABLE_OR_DENIED") {
                answer=workspace.call(name,args);
            }
            match answer {
                Ok(data) => {
                    // Text JSON supports existing MCP clients using the 2024-11-05 protocol.
                    json!({"content":[{"type":"text","text":data.to_string()}],"isError":false})
                }
                Err(error) => {
                    json!({"content":[{"type":"text","text":safe_error(error.as_ref())}],"isError":true})
                }
            }
        }
        _ => return Some(rpc_err(id, -32601, "method unavailable")),
    };
    Some(json!({"jsonrpc":"2.0","id":id,"result":result}))
}

fn safe_error(error: &(dyn std::error::Error + 'static)) -> String {
    let mut cause = Some(error);
    while let Some(e) = cause {
        if let Some(d) = e.downcast_ref::<DatabaseError>() {
            return match d {
                DatabaseError::StaleRevision { .. } => "STALE_REVISION",
                DatabaseError::IdempotencyConflict(_) => "IDEMPOTENCY_CONFLICT",
                DatabaseError::InvalidUtf8Boundary => "INVALID_UTF8_BOUNDARY",
                DatabaseError::RangeOutOfBounds => "RANGE_OUT_OF_BOUNDS",
                _ => "RESOURCE_UNAVAILABLE_OR_DENIED",
            }
            .into();
        }
        cause = e.source();
    }
    "REQUEST_UNAVAILABLE_OR_INVALID".into()
}
