mod agent;
mod mcp_http;
mod model;
mod oauth;
mod receipt;
mod runtime;

use std::path::PathBuf;

use anyhow::Result;
use clap::{Parser, ValueEnum};
use serde_json::json;

use crate::mcp_http::{LIBRARY_SEARCH_TOOL, McpClient, search_metadata_only};

#[derive(Clone, Copy, Debug, ValueEnum)]
enum Strategy {
    /// Let LFM3 choose and sequence only the connected read-only Library tools.
    Agent,
    /// Search once with the unchanged question, then ask LFM3 to synthesize.
    Direct,
    /// Try the unchanged query, then distinctive uppercase identifiers; inspect first hit.
    Deterministic,
}

#[derive(Debug, Parser)]
#[command(
    name = "lamplight-01",
    about = "Local, read-only Library exploration agent"
)]
struct Args {
    /// Run the one-time browser authorization for the local read-only probe.
    #[arg(long)]
    authorize: bool,

    /// Perform one authenticated Library search and print metadata only; do not start LFM3.
    #[arg(long, value_name = "QUERY")]
    search_only: Option<String>,

    /// Result window for one --search-only retrieval probe (1-100).
    #[arg(long, default_value_t = 10, value_parser = clap::value_parser!(usize), requires = "search_only")]
    search_limit: usize,

    /// Use the existing Library hybrid search for --search-only instead of lexical search.
    #[arg(long, requires = "search_only")]
    search_hybrid_only: bool,

    /// Read one research record and print field names and JSON types only.
    #[arg(long, value_name = "RESEARCH_KEY")]
    inspect_record_shape: Option<String>,

    /// Print only live MCP tool names and input parameter shapes.
    #[arg(long)]
    tool_schema_summary: bool,

    /// Research question. The question and retrieved text are never written to disk.
    question: Option<String>,

    #[arg(long, value_enum, default_value = "agent")]
    strategy: Strategy,

    #[arg(
        long,
        default_value = "D:\\phoenix-models\\lamplight-00\\runtime\\llama-server.exe"
    )]
    llama_server: PathBuf,

    #[arg(
        long,
        default_value = "D:\\phoenix-models\\lamplight-00\\models\\LFM3-1.7B-Q4_K_M.gguf"
    )]
    model: PathBuf,

    #[arg(
        long,
        default_value = "https://kammi-link.kittcloudworx.dpdns.org/mcp/library/v1"
    )]
    mcp_endpoint: String,

    #[arg(long)]
    auth_file: Option<PathBuf>,

    /// Keep Library search responses valid JSON while bounding their model context.
    #[arg(long)]
    compact_search_results: bool,

    /// Require the final answer to cite an observed evidence handle; allow one recovery turn.
    #[arg(long)]
    evidence_guard: bool,

    /// Bound each Library result and archive older tool payloads to prevent context overflow.
    #[arg(long)]
    context_budget: bool,

    /// Retry one verified read-only Library call after a transient transport failure.
    #[arg(long)]
    retry_read_transport: bool,

    /// Require observed D handles of the correct record or artifact kind for references.
    #[arg(long)]
    strict_evidence_handles: bool,

    /// Label research-record and artifact handles with separate R/A prefixes.
    #[arg(long)]
    typed_evidence_handles: bool,

    /// Make one tools-disabled synthesis call after the search-step budget is exhausted.
    #[arg(long)]
    finalize_on_step_limit: bool,

    #[arg(long, default_value_t = 4217)]
    port: u16,

    /// Keep CPU inference bounded; GPU layers are always set to zero in LAMP-00.
    #[arg(long, default_value_t = 6)]
    threads: usize,

    #[arg(long, default_value_t = 8)]
    max_steps: usize,

    #[arg(long, default_value = "experiments/lamplight-01/runs")]
    receipt_dir: PathBuf,
}

#[tokio::main]
async fn main() -> Result<()> {
    let args = Args::parse();
    let auth_file = args.auth_file.unwrap_or_else(oauth::default_token_path);
    if args.authorize {
        oauth::authorize(&args.mcp_endpoint, &auth_file).await?;
        return Ok(());
    }
    if args.tool_schema_summary {
        let reader = McpClient::connect(&args.mcp_endpoint, &auth_file).await?;
        println!(
            "{}",
            serde_json::to_string_pretty(&tool_schema_summary(&reader.tools()))?
        );
        return Ok(());
    }
    if let Some(query) = args.search_only {
        if args.search_limit == 0 || args.search_limit > 100 {
            anyhow::bail!("search limit must be between 1 and 100")
        }
        let mut reader = McpClient::connect(&args.mcp_endpoint, &auth_file).await?;
        let tool = if args.search_hybrid_only {
            "library_search_hybrid_exp"
        } else {
            LIBRARY_SEARCH_TOOL
        };
        let result = reader
            .call(tool, json!({"query":query,"limit":args.search_limit}))
            .await?;
        if result.is_error {
            anyhow::bail!("Library search returned a tool error")
        }
        let metadata = search_metadata_only(&result.text)?;
        println!("{}", serde_json::to_string_pretty(&metadata)?);
        return Ok(());
    }
    if let Some(key) = args.inspect_record_shape {
        let mut reader = McpClient::connect(&args.mcp_endpoint, &auth_file).await?;
        let result = reader
            .call("library_get_record", json!({"key": key}))
            .await?;
        if result.is_error {
            anyhow::bail!("Library record lookup returned a tool error")
        }
        let shape = record_shape_metadata(&result.text)?;
        println!("{}", serde_json::to_string_pretty(&shape)?);
        return Ok(());
    }
    let question = args.question.ok_or_else(|| {
        anyhow::anyhow!("provide a research question, or use --authorize to connect the read-only Library identity")
    })?;
    agent::run(agent::RunConfig {
        question,
        strategy: match args.strategy {
            Strategy::Agent => agent::Strategy::Agent,
            Strategy::Direct => agent::Strategy::Direct,
            Strategy::Deterministic => agent::Strategy::Deterministic,
        },
        llama_server: args.llama_server,
        model: args.model,
        mcp_endpoint: args.mcp_endpoint,
        auth_file,
        port: args.port,
        threads: args.threads,
        max_steps: args.max_steps,
        compact_search_results: args.compact_search_results,
        evidence_guard: args.evidence_guard,
        context_budget: args.context_budget,
        retry_read_transport: args.retry_read_transport,
        strict_evidence_handles: args.strict_evidence_handles,
        typed_evidence_handles: args.typed_evidence_handles,
        finalize_on_step_limit: args.finalize_on_step_limit,
        receipt_dir: args.receipt_dir,
    })
    .await
}

fn record_shape_metadata(result_text: &str) -> anyhow::Result<serde_json::Value> {
    use serde_json::{Map, Value, json};

    let result: Value = serde_json::from_str(result_text)?;
    let mut fields = Map::new();
    if let Some(object) = result.as_object() {
        for (name, value) in object {
            let field = match value {
                Value::Object(children) => json!({
                    "type": "object",
                    "keys": children.keys().cloned().collect::<Vec<_>>()
                }),
                Value::Array(items) => json!({"type": "array", "length": items.len()}),
                Value::String(_) => json!({"type": "string"}),
                Value::Number(_) => json!({"type": "number"}),
                Value::Bool(_) => json!({"type": "boolean"}),
                Value::Null => json!({"type": "null"}),
            };
            fields.insert(name.clone(), field);
        }
    }
    Ok(Value::Object(fields))
}

fn tool_schema_summary(tools: &[serde_json::Value]) -> serde_json::Value {
    use serde_json::{Map, Value, json};

    let summaries = tools
        .iter()
        .filter_map(|tool| {
            let function = tool.get("function")?;
            let name = function.get("name")?.as_str()?;
            let required = function
                .pointer("/parameters/required")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            let properties = function
                .pointer("/parameters/properties")
                .and_then(Value::as_object)
                .map(|properties| {
                    properties
                        .iter()
                        .map(|(name, schema)| {
                            let mut summary = Map::new();
                            if let Some(value) = schema.get("type") {
                                summary.insert("type".to_owned(), value.clone());
                            }
                            if let Some(value) =
                                schema.get("items").and_then(|items| items.get("type"))
                            {
                                summary.insert("item_type".to_owned(), value.clone());
                            }
                            (name.clone(), Value::Object(summary))
                        })
                        .collect::<Map<String, Value>>()
                })
                .unwrap_or_default();
            Some(json!({
                "name": name,
                "required": required,
                "properties": properties
            }))
        })
        .collect::<Vec<_>>();
    json!({"tools": summaries, "descriptions_included": false})
}

#[cfg(test)]
mod tests {
    use super::{record_shape_metadata, tool_schema_summary};

    #[test]
    fn record_shape_reports_field_names_without_values() {
        let shape = record_shape_metadata(
            r#"{"node":{"key":"research:private","title":"private title"},"text":"private body"}"#,
        )
        .unwrap();
        let encoded = shape.to_string();
        assert!(encoded.contains("node"));
        assert!(encoded.contains("key"));
        assert!(!encoded.contains("research:private"));
        assert!(!encoded.contains("private title"));
        assert!(!encoded.contains("private body"));
    }

    #[test]
    fn tool_schema_summary_keeps_parameter_shapes_without_descriptions() {
        let summary = tool_schema_summary(&[serde_json::json!({
            "function": {
                "name":"library_get_record",
                "description":"private description text",
                "parameters": {
                    "type":"object",
                    "required":["key"],
                    "properties":{"key":{"type":"string","description":"private field hint"}}
                }
            }
        })]);
        let encoded = summary.to_string();
        assert!(encoded.contains("library_get_record"));
        assert!(encoded.contains("key"));
        assert!(!encoded.contains("private description text"));
        assert!(!encoded.contains("private field hint"));
        assert_eq!(summary["descriptions_included"], false);
    }
}
