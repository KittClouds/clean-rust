//! Live read-only parity check using the same defaults as Phoenix Native.
use phoenix_mcp_client::{McpClient, McpClientConfig};
use serde_json::{Value, json};

const KEY: &str = "research:phoenix-qps-revc-owner-closeout";
const EVIDENCE: &str = "32455ad7ec495b05aff938c3009fb7f10c964971b37d5997e866cecdc147acfd";

async fn tool(client: &McpClient, name: &str, arguments: Value) -> Value {
    let outcome = client
        .call_tool_for_model(name, arguments)
        .await
        .unwrap_or_else(|_| panic!("MCP request failed: {name}"));
    assert!(
        !outcome.is_error && !outcome.truncated,
        "incomplete tool result: {name}"
    );
    serde_json::from_str(&outcome.result_text)
        .unwrap_or_else(|_| panic!("invalid tool response JSON: {name}"))
}

#[tokio::main(flavor = "current_thread")]
async fn main() {
    let config = McpClientConfig::default();
    let client = McpClient::new(config.clone()).expect("valid Phoenix Library configuration");
    let identity = tool(&client, "connector_whoami", json!({})).await;
    assert_eq!(identity["agent_id"], "phoenix_native");
    assert_eq!(identity["authenticated"], true);
    let tools = client
        .discover_readonly_tools()
        .await
        .expect("live discovery");
    for required in [
        "library_search",
        "library_get_record",
        "library_read_artifact",
        "library_trace_lineage",
    ] {
        assert!(
            tools.iter().any(|available| available.name == required),
            "missing Library tool: {required}"
        );
    }
    let search = tool(
        &client,
        "library_search",
        json!({"query":"phoenix-qps-revc-owner-closeout","limit":5}),
    )
    .await;
    assert!(
        search["v3_research_count"]
            .as_u64()
            .is_some_and(|count| count > 0),
        "live search found no V3 result"
    );
    let reply = tool(&client, "library_get_record", json!({"key":KEY})).await;
    assert_eq!(reply["source"], "live_kammi_v3");
    let record = &reply["record"];
    assert_eq!(record["key"], KEY);
    assert_eq!(record["evidence_sha256"], EVIDENCE);
    let artifact_id = record["linked_artifact_id"]
        .as_str()
        .expect("linked artifact");
    let artifact = tool(
        &client,
        "library_read_artifact",
        json!({"artifact_id":artifact_id,"offset":0,"length":2048}),
    )
    .await;
    assert!(
        artifact.to_string().contains(EVIDENCE),
        "artifact digest differs from record"
    );
    println!(
        "{}",
        json!({
            "endpoint": config.endpoint,
            "agent_id": identity["agent_id"],
            "scopes": identity["scopes"],
            "record_key": KEY,
            "source": reply["source"],
            "artifact_id": artifact_id,
            "evidence_sha256": EVIDENCE,
            "search_v3_records": search["v3_research_count"],
        })
    );
}
