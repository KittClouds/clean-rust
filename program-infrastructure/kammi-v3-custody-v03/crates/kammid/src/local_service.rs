//! Optional Windows named-pipe entry point for local research contributors.

use anyhow::Result;
use kammi_v3_core::PrincipalRole;
use kammi_v3_mcp::{dispatch_rpc_as, AppState, JsonRpcRequest, JsonRpcResponse, Principal};
use serde_json::{json, Value};
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::Path;
use tokio::io::{AsyncBufRead, AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::task::JoinSet;

#[cfg(windows)]
use crate::local_permissions::{create_owner_pipe, inspect_client};

const LOCAL_RESEARCH_TOOLS: &[&str] = &[
    "connector_whoami",
    "graph_stats",
    "graph_verify_consistency",
    "graph_get_node",
    "graph_search_nodes",
    "graph_traverse",
    "research_register_run",
    "research_set_run_status",
    "research_register_artifact",
    "research_link_owned_records",
    "research_get_owned_run",
    "research_hash_artifact",
];
const ATTRIBUTION_RULES_VERSION: u32 = 1;

/// Stable, non-secret identifier for this local Library installation. It is provenance only;
/// Windows SID admission remains the authorization check.
pub fn load_or_create_installation_id(data_dir: &Path) -> Result<String> {
    fs::create_dir_all(data_dir)?;
    let path = data_dir.join("local-installation-id.txt");
    match fs::symlink_metadata(&path) {
        Ok(metadata) => {
            if metadata.file_type().is_symlink() || !metadata.is_file() {
                anyhow::bail!("local installation id must be a regular file");
            }
            let value = fs::read_to_string(&path)?.trim().to_ascii_lowercase();
            if !valid_installation_id(&value) {
                anyhow::bail!("local installation id has an invalid format");
            }
            Ok(value)
        }
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => {
            let value = uuid::Uuid::new_v4().simple().to_string();
            let mut file = match OpenOptions::new().write(true).create_new(true).open(&path) {
                Ok(file) => file,
                Err(error) if error.kind() == std::io::ErrorKind::AlreadyExists => {
                    return load_or_create_installation_id(data_dir);
                }
                Err(error) => return Err(error.into()),
            };
            file.write_all(value.as_bytes())?;
            file.sync_all()?;
            Ok(value)
        }
        Err(error) => Err(error.into()),
    }
}

fn valid_installation_id(value: &str) -> bool {
    value.len() == 32 && value.bytes().all(|byte| byte.is_ascii_hexdigit())
}

fn is_local_research_tool(name: &str) -> bool {
    LOCAL_RESEARCH_TOOLS.contains(&name)
}

#[cfg(windows)]
pub async fn serve(
    state: AppState,
    pipe_name: String,
    owner_sid: String,
    installation_id: String,
) -> Result<()> {
    let mut first = true;
    let mut clients = JoinSet::new();
    loop {
        if clients.len() >= 32 {
            if let Some(Err(error)) = clients.join_next().await {
                eprintln!("local Library client task failed: {error}");
            }
            continue;
        }
        let pipe = create_owner_pipe(&pipe_name, &owner_sid, first)?;
        first = false;
        tokio::select! {
            connected = pipe.connect() => connected?,
            result = clients.join_next(), if !clients.is_empty() => {
                if let Some(Err(error)) = result {
                    eprintln!("local Library client task failed: {error}");
                }
                continue;
            }
        }
        let state = state.clone();
        let owner_sid = owner_sid.clone();
        let installation_id = installation_id.clone();
        clients.spawn(async move {
            if let Err(error) = serve_client(pipe, state, owner_sid, installation_id).await {
                eprintln!("local Library client failed: {error:#}");
            }
        });
    }
}

#[cfg(not(windows))]
pub async fn serve(_: AppState, _: String, _: String, _: String) -> Result<()> {
    Err(anyhow::anyhow!(
        "the local owner pipe is supported only on Windows"
    ))
}

#[cfg(windows)]
async fn dispatch_local_line(
    state: &AppState,
    principal: &Principal,
    identity: &crate::local_permissions::ClientFingerprint,
    installation_id: &str,
    session_id: &str,
    connection_id: &str,
    line: &str,
) -> JsonRpcResponse {
    let request = match serde_json::from_str::<JsonRpcRequest>(line.trim()) {
        Ok(request) => request,
        Err(error) => return JsonRpcResponse::err(None, -32700, error.to_string()),
    };
    let mut request = request;
    if request.method == "tools/call" {
        let Some(name) = request.params.get("name").and_then(Value::as_str) else {
            return JsonRpcResponse::err(request.id, -32602, "missing params.name");
        };
        if !is_local_research_tool(name) {
            return JsonRpcResponse::err(
                request.id,
                -32003,
                format!("ACCESS_DENIED: local Library route does not expose '{name}'"),
            );
        }
        if name == "connector_whoami" {
            let result = json!({
                "authenticated": true,
                "agent_id": principal.actor_id,
                "role": "worker",
                "connection_id": connection_id,
                "session_id": session_id,
                "principal_sid": identity.sid,
                "installation_id": installation_id,
                "observed_app": identity.app_family,
                "attribution_basis": identity.attribution_basis,
                "confidence": identity.confidence,
                "immediate_process": identity.executable_name,
                "process_id": identity.pid,
                "image_sha256": identity.image_sha256,
                "app_build_fingerprint": identity.app_build_fingerprint,
                "process_chain": identity.process_chain,
                "permitted_scopes": ["research:read", "research:write"],
                "authority": "proposed_research_only",
                "rules_version": ATTRIBUTION_RULES_VERSION
            });
            return JsonRpcResponse::ok(
                request.id,
                json!({
                    "content": [{ "type": "text", "text": serde_json::to_string_pretty(&result).unwrap_or_default() }],
                    "structuredContent": result,
                    "isError": false
                }),
            );
        }
        if name == "research_register_run" {
            let args = request
                .params
                .get_mut("arguments")
                .and_then(Value::as_object_mut);
            let Some(args) = args else {
                return JsonRpcResponse::err(request.id, -32602, "missing tool arguments");
            };
            let provenance = args.entry("provenance").or_insert_with(|| json!({}));
            let Some(provenance) = provenance.as_object_mut() else {
                return JsonRpcResponse::err(request.id, -32602, "provenance must be an object");
            };
            if provenance.contains_key("registered_by") {
                return JsonRpcResponse::err(
                    request.id,
                    -32003,
                    "ACCESS_DENIED: registered_by is server-stamped",
                );
            }
            provenance.insert(
                "registered_by".into(),
                json!({
                    "principal": "local-owner",
                    "principal_sid": identity.sid,
                    "installation_id": installation_id,
                    "observed_app": identity.app_family,
                    "immediate_process": identity.executable_name,
                    "process_id": identity.pid,
                    "image_sha256": identity.image_sha256,
                    "app_build_fingerprint": identity.app_build_fingerprint,
                    "process_chain": identity.process_chain,
                    "attribution_basis": identity.attribution_basis,
                    "confidence": identity.confidence,
                    "session_id": session_id,
                    "connection_id": connection_id,
                    "rules_version": ATTRIBUTION_RULES_VERSION
                }),
            );
        }
    }

    let mut response = dispatch_rpc_as(state, principal, request).await;
    if response.id.is_some() {
        if let Some(result) = response.result.as_mut() {
            if result.get("tools").and_then(Value::as_array).is_some() {
                if let Some(tools) = result.get_mut("tools").and_then(Value::as_array_mut) {
                    tools.retain(|tool| {
                        tool.get("name")
                            .and_then(Value::as_str)
                            .is_some_and(is_local_research_tool)
                    });
                    tools.push(json!({
                        "name": "connector_whoami",
                        "description": "Return the daemon-authenticated local principal and its observed process attribution for this named-pipe connection.",
                        "inputSchema": { "type": "object", "properties": {} }
                    }));
                }
            }
        }
    }
    response
}

#[cfg(windows)]
async fn serve_client(
    pipe: tokio::net::windows::named_pipe::NamedPipeServer,
    state: AppState,
    owner_sid: String,
    installation_id: String,
) -> Result<()> {
    let mut reader = BufReader::new(pipe);
    let mut line = Vec::with_capacity(4096);
    // Windows binds pipe impersonation to the security context of a message already read.
    let first = tokio::time::timeout(
        std::time::Duration::from_secs(10),
        read_bounded_line(&mut reader, &mut line, 1_048_576),
    )
    .await??;
    if first.is_none() {
        return Ok(());
    }
    let identity = inspect_client(reader.get_ref(), &owner_sid)?;
    let principal = Principal {
        role: PrincipalRole::Worker,
        actor_id: "local-owner".into(),
        local_pipe: true,
    };
    let session_id = uuid::Uuid::new_v4().to_string();
    let connection_id = uuid::Uuid::new_v4().to_string();
    loop {
        let request = std::str::from_utf8(&line)
            .map_err(|error| anyhow::anyhow!("local MCP request is not UTF-8: {error}"))?;
        let expects_response = serde_json::from_str::<JsonRpcRequest>(request)
            .map(|request| request.id.is_some())
            .unwrap_or(true);
        let response = dispatch_local_line(
            &state,
            &principal,
            &identity,
            &installation_id,
            &session_id,
            &connection_id,
            request,
        )
        .await;
        if expects_response {
            let mut output = serde_json::to_vec(&response)?;
            output.push(b'\n');
            reader.get_mut().write_all(&output).await?;
            reader.get_mut().flush().await?;
        }
        if read_bounded_line(&mut reader, &mut line, 1_048_576)
            .await?
            .is_none()
        {
            return Ok(());
        }
    }
}

#[cfg(windows)]
async fn read_bounded_line<R: AsyncBufRead + Unpin>(
    reader: &mut R,
    line: &mut Vec<u8>,
    max_bytes: usize,
) -> std::io::Result<Option<usize>> {
    line.clear();
    loop {
        let available = reader.fill_buf().await?;
        if available.is_empty() {
            return if line.is_empty() {
                Ok(None)
            } else {
                Ok(Some(line.len()))
            };
        }
        let amount = available
            .iter()
            .position(|byte| *byte == b'\n')
            .map_or(available.len(), |position| position + 1);
        if line.len().saturating_add(amount) > max_bytes {
            return Err(std::io::Error::new(
                std::io::ErrorKind::InvalidData,
                "local MCP request exceeds 1 MiB limit",
            ));
        }
        let is_line_end = available[amount - 1] == b'\n';
        line.extend_from_slice(&available[..amount]);
        reader.consume(amount);
        if is_line_end {
            return Ok(Some(line.len()));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{is_local_research_tool, load_or_create_installation_id};
    use tempfile::TempDir;

    #[test]
    fn installation_id_is_stable_and_nonsecret() {
        let dir = TempDir::new().unwrap();
        let first = load_or_create_installation_id(dir.path()).unwrap();
        let second = load_or_create_installation_id(dir.path()).unwrap();
        assert_eq!(first, second);
        assert_eq!(first.len(), 32);
        assert!(first.bytes().all(|byte| byte.is_ascii_hexdigit()));
    }

    #[test]
    fn local_surface_excludes_generic_writes_and_authority_tools() {
        for allowed in [
            "connector_whoami",
            "graph_search_nodes",
            "graph_traverse",
            "research_register_run",
            "research_register_artifact",
            "research_get_owned_run",
        ] {
            assert!(
                is_local_research_tool(allowed),
                "{allowed} should be available"
            );
        }
        for denied in [
            "graph_upsert_node",
            "graph_supersede",
            "custody_issue_grant",
            "custody_promote_claim",
            "phoenix_publish",
            "research_register_external_artifact",
            "graph_shortest_path",
            "graph_contradictions",
            "graph_query_pain",
        ] {
            assert!(
                !is_local_research_tool(denied),
                "{denied} must stay unavailable"
            );
        }
    }
}
