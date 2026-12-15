use super::*;

pub(super) fn lab_client_config(action: &LabAction) -> McpClientConfig {
    let mut config = McpClientConfig::default();
    if matches!(action, LabAction::FetchResearchGraph) {
        config.max_result_bytes = RESEARCH_GRAPH_MAX_RESULT_BYTES;
    }
    config
}

pub(super) async fn execute_lab_action(action: LabAction) -> LabResultPayload {
    let is_research_graph = matches!(action, LabAction::FetchResearchGraph);
    let wrap_err = |msg: String| -> LabResultPayload {
        if is_research_graph {
            let access_denied = super::orraenix::is_access_denied_error(&msg);
            LabResultPayload::ResearchGraphError {
                message: msg,
                access_denied,
            }
        } else {
            LabResultPayload::Error(msg)
        }
    };
    if super::orraenix::enabled() {
        static WORKER: tokio::sync::Semaphore = tokio::sync::Semaphore::const_new(1);
        let Ok(permit) = WORKER.acquire().await else {
            return wrap_err("ORRÆA worker is unavailable".into());
        };
        return match tokio::task::spawn_blocking(move || {
            let _permit = permit;
            super::orraenix::execute(action)
        })
        .await
        {
            Ok(Ok(result)) => result,
            Ok(Err(error)) => wrap_err(error.to_string()),
            Err(_) => wrap_err("ORRÆA worker was interrupted".into()),
        };
    }
    let mcp = match McpClient::new(lab_client_config(&action)) {
        Ok(c) => c,
        Err(e) => return wrap_err(e.to_string()),
    };
    // The authenticated tool call is the availability check. A busy health
    // report must not preempt an otherwise valid Library request.
    match action {
        LabAction::Workbench(_) => LabResultPayload::Error("ORRÆA workspace is unavailable".into()),
        LabAction::SearchLibrary { query } => {
            let trimmed = query.trim();
            if trimmed.is_empty() {
                return execute_pain_signals(&mcp).await;
            }
            let out = match mcp
                .call_tool_for_model(
                    "library_search",
                    json!({ "query": trimmed, "source": "all", "limit": LIBRARY_SEARCH_LIMIT }),
                )
                .await
            {
                Ok(out) => out,
                Err(err) => return LabResultPayload::Error(err.to_string()),
            };
            let val = match parse_mcp_result_value(&out, "Library search") {
                Ok(value) => value,
                Err(message) => return LabResultPayload::Error(message),
            };
            let Some(v3_raw) = val.get("v3_research_records") else {
                return LabResultPayload::Error(
                    "Library search response did not contain V3 research records".into(),
                );
            };
            let Some(artifacts_raw) = val.get("artifact_hits") else {
                return LabResultPayload::Error(
                    "Library search response did not contain artifact results".into(),
                );
            };
            LabResultPayload::Search(LabSearchSnapshot {
                query: trimmed.to_string(),
                v3_records: parse_v3_records(Some(v3_raw)),
                artifacts: parse_artifact_hits(Some(artifacts_raw)),
                latency_ms: out.latency_ms,
            })
        }
        LabAction::FetchPainSignals => execute_pain_signals(&mcp).await,
        LabAction::FetchResearchGraph => execute_fetch_research_graph(&mcp).await,
        LabAction::FetchMansionDesk { domain, query } => {
            execute_fetch_mansion_desk(&mcp, &domain, query.as_deref()).await
        }
        LabAction::SaveMansionCheckpoint {
            domain,
            title,
            body,
        } => execute_save_mansion_checkpoint(&mcp, &domain, &title, &body).await,
        LabAction::ReadArtifact { artifact_id, title } => {
            match mcp
                .call_tool_for_model(
                    "library_read_artifact",
                    json!({ "artifact_id": artifact_id, "offset": 0, "length": 16384 }),
                )
                .await
            {
                Ok(out) => {
                    let val: Value = serde_json::from_str(&out.result_text).unwrap_or(Value::Null);
                    if out.is_error {
                        return LabResultPayload::Error(out.result_text);
                    }
                    LabResultPayload::Artifact(LabArtifactContent {
                        artifact_id: val
                            .get("artifact_id")
                            .and_then(Value::as_str)
                            .unwrap_or(&artifact_id)
                            .to_string(),
                        title: val
                            .get("title")
                            .and_then(Value::as_str)
                            .unwrap_or(&title)
                            .to_string(),
                        rel_path: val
                            .get("rel_path")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string(),
                        sha256: val
                            .get("sha256")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string(),
                        exposure_status: val
                            .get("exposure_status")
                            .and_then(Value::as_str)
                            .unwrap_or("DEV_OPEN")
                            .to_string(),
                        total_bytes: val.get("total_bytes").and_then(Value::as_u64).unwrap_or(0),
                        returned_bytes: val
                            .get("returned_bytes")
                            .and_then(Value::as_u64)
                            .unwrap_or(0) as usize,
                        content: val
                            .get("content")
                            .and_then(Value::as_str)
                            .unwrap_or(&out.result_text)
                            .to_string(),
                    })
                }
                Err(e) => LabResultPayload::Error(e.to_string()),
            }
        }
        LabAction::RefreshBoard => {
            let board_res = match mcp
                .call_lab_board_read(json!({ "action": "inbox", "limit": 30 }))
                .await
            {
                Ok(out) => Ok(out),
                Err(_) => {
                    mcp.call_tool_for_model("board_read_test_messages", json!({ "limit": 30 }))
                        .await
                }
            };
            match board_res {
                Ok(out) => {
                    let val: Value = serde_json::from_str(&out.result_text).unwrap_or(Value::Null);
                    let messages = val
                        .get("messages")
                        .and_then(Value::as_array)
                        .map(|arr| {
                            arr.iter()
                                .map(|m| LabBoardMessage {
                                    sequence: m
                                        .get("sequence")
                                        .and_then(Value::as_i64)
                                        .unwrap_or(0),
                                    sender_agent_id: m
                                        .get("sender_agent_id")
                                        .and_then(Value::as_str)
                                        .unwrap_or("unknown")
                                        .to_string(),
                                    recipient_agent_id: m
                                        .get("recipient_agent_id")
                                        .and_then(Value::as_str)
                                        .map(ToString::to_string),
                                    channel: m
                                        .get("channel")
                                        .and_then(Value::as_str)
                                        .unwrap_or("general")
                                        .to_string(),
                                    message_kind: m
                                        .get("message_kind")
                                        .and_then(Value::as_str)
                                        .unwrap_or("discussion")
                                        .to_string(),
                                    review_verdict: m
                                        .get("review_verdict")
                                        .and_then(Value::as_str)
                                        .map(ToString::to_string),
                                    subject: m
                                        .get("subject")
                                        .and_then(Value::as_str)
                                        .map(ToString::to_string),
                                    attached_refs: m
                                        .get("attached_refs")
                                        .and_then(Value::as_array)
                                        .map(|refs| {
                                            refs.iter()
                                                .filter_map(Value::as_str)
                                                .map(ToString::to_string)
                                                .collect()
                                        })
                                        .unwrap_or_default(),
                                    body: m
                                        .get("body")
                                        .and_then(Value::as_str)
                                        .unwrap_or("")
                                        .to_string(),
                                    created_at_utc: m
                                        .get("created_at_utc")
                                        .and_then(Value::as_str)
                                        .unwrap_or("")
                                        .to_string(),
                                })
                                .collect()
                        })
                        .unwrap_or_default();
                    LabResultPayload::Board(messages)
                }
                Err(e) => LabResultPayload::Error(e.to_string()),
            }
        }
    }
}

async fn execute_pain_signals(mcp: &McpClient) -> LabResultPayload {
    match mcp
        .call_tool_for_model("library_find_pain_signals", json!({ "limit": 20 }))
        .await
    {
        Ok(out) => {
            let val: Value = serde_json::from_str(&out.result_text).unwrap_or(Value::Null);
            let signals = parse_v3_records(val.get("pain_signals").or_else(|| val.get("signals")));
            LabResultPayload::PainSignals(signals)
        }
        Err(e) => LabResultPayload::Error(e.to_string()),
    }
}

async fn execute_fetch_research_graph(mcp: &McpClient) -> LabResultPayload {
    let started = std::time::Instant::now();
    let v3_out = mcp
        .call_tool_for_model(
            "library_search",
            json!({ "query": "", "source": "v3", "limit": RESEARCH_GRAPH_V3_LIMIT }),
        )
        .await;
    let v3_nodes = match v3_out {
        Ok(out) => {
            match parse_graph_result_array(&out, &["v3_research_records"], "V3 research search") {
                Ok(nodes) => nodes,
                Err(message) => return LabResultPayload::Error(message),
            }
        }
        Err(e) => return LabResultPayload::Error(format!("V3 research query failed: {e}")),
    };

    let pain_out = match mcp
        .call_tool_for_model(
            "library_find_pain_signals",
            json!({ "limit": RESEARCH_GRAPH_PAIN_LIMIT }),
        )
        .await
    {
        Ok(out) => out,
        Err(err) => {
            return LabResultPayload::Error(format!("Pain signal query failed: {err}"));
        }
    };
    let pain_signals = match parse_graph_result_array(
        &pain_out,
        &["pain_signals", "signals"],
        "Pain signal query",
    ) {
        Ok(signals) => signals,
        Err(message) => return LabResultPayload::Error(message),
    };

    let mut lineage_batches = Vec::new();
    for node in v3_nodes.iter().take(6) {
        let Some(key) = node.get("key").and_then(Value::as_str) else {
            continue;
        };
        if !key.starts_with("research:") {
            continue;
        }
        let out = match mcp
            .call_tool_for_model(
                "library_trace_lineage",
                json!({ "key": key, "max_depth": 2 }),
            )
            .await
        {
            Ok(out) => out,
            Err(err) => {
                return LabResultPayload::Error(format!("V3 lineage lookup failed: {err}"));
            }
        };
        match parse_mcp_result_value(&out, "V3 lineage lookup") {
            Ok(value) => lineage_batches.push(value),
            Err(message) => return LabResultPayload::Error(message),
        }
    }

    let data = super::super::research_graph::build_research_graph_snapshot(
        &v3_nodes,
        &pain_signals,
        &lineage_batches,
        started.elapsed().as_millis() as u64,
    );
    if data.nodes.is_empty() {
        return LabResultPayload::Error(
            "Kammi V3 returned 0 research:* or pain nodes (is Kammi V3 on 4193 running?)".into(),
        );
    }
    LabResultPayload::ResearchGraph(data)
}

async fn execute_fetch_mansion_desk(
    mcp: &McpClient,
    domain: &str,
    query: Option<&str>,
) -> LabResultPayload {
    let started = std::time::Instant::now();
    let resume_out = match mcp
        .call_tool_for_model(
            "notebook_read",
            json!({ "view": "resume", "domain": domain }),
        )
        .await
    {
        Ok(o) => o,
        Err(e) => return LabResultPayload::Error(format!("Desk resume failed: {e}")),
    };
    let resume_val = match parse_mcp_result_value(&resume_out, "Desk resume") {
        Ok(v) => v,
        Err(msg) => return LabResultPayload::Error(msg),
    };
    let checkpoints = parse_notebook_notes(resume_val.get("latest_checkpoints"));
    let open_items = parse_notebook_notes(resume_val.get("open_obligations_and_hypotheses"));
    let pending_designs = parse_notebook_notes(resume_val.get("pending_designs"));
    let shared_peer_findings = parse_notebook_notes(resume_val.get("shared_peer_findings"));
    let unread_board_count = resume_val
        .get("unread_board_summary")
        .and_then(|v| v.get("unread_count"))
        .and_then(Value::as_i64)
        .unwrap_or(0);

    let mut search_hits = Vec::new();
    if let Some(q) = query.map(str::trim).filter(|s| !s.is_empty()) {
        if let Ok(srch_out) = mcp
            .call_tool_for_model(
                "notebook_search",
                json!({ "domain": domain, "query": q, "limit": 10 }),
            )
            .await
        {
            if let Ok(sv) = parse_mcp_result_value(&srch_out, "Notebook search") {
                search_hits = parse_notebook_notes(sv.get("hits"));
            }
        }
    }

    let mut horizon_events = Vec::new();
    if let Ok(hor_out) = mcp
        .call_tool_for_model(
            "temporal_query",
            json!({ "view": "horizon", "domain": domain, "limit": 12 }),
        )
        .await
    {
        if let Ok(hv) = parse_mcp_result_value(&hor_out, "Temporal horizon") {
            if let Some(arr) = hv.get("events").and_then(Value::as_array) {
                horizon_events = arr
                    .iter()
                    .map(|e| LabHorizonEventSummary {
                        event_id: e
                            .get("event_id")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string(),
                        lane: e
                            .get("lane")
                            .and_then(Value::as_str)
                            .unwrap_or("general")
                            .to_string(),
                        title: e
                            .get("title")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string(),
                        event_state: e
                            .get("event_state")
                            .and_then(Value::as_str)
                            .unwrap_or("")
                            .to_string(),
                        computed_readiness: e
                            .get("computed_readiness")
                            .and_then(Value::as_str)
                            .unwrap_or("eligible")
                            .to_string(),
                        date_label: e
                            .get("date_label")
                            .and_then(Value::as_str)
                            .map(ToString::to_string),
                        chapter_ordinal: e.get("chapter_ordinal").and_then(Value::as_i64),
                    })
                    .collect();
            }
        }
    }

    LabResultPayload::Desk(LabDeskSnapshot {
        domain: domain.to_string(),
        checkpoints,
        open_items,
        pending_designs,
        shared_peer_findings,
        unread_board_count,
        search_hits,
        horizon_events,
        latency_ms: started.elapsed().as_millis() as u64,
    })
}

async fn execute_save_mansion_checkpoint(
    mcp: &McpClient,
    domain: &str,
    title: &str,
    body: &str,
) -> LabResultPayload {
    match mcp
        .call_tool_explicit_user_action(
            "notebook_write",
            json!({
                "action": "checkpoint",
                "domain": domain,
                "title": title,
                "body": body,
                "access_tier": "domain_shared"
            }),
        )
        .await
    {
        Ok(out) => {
            if out.is_error {
                return LabResultPayload::Error(out.result_text);
            }
            execute_fetch_mansion_desk(mcp, domain, None).await
        }
        Err(e) => LabResultPayload::Error(format!("Checkpoint save failed: {e}")),
    }
}

pub(super) fn parse_notebook_notes(raw: Option<&Value>) -> Vec<LabNotebookNoteSummary> {
    raw.and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(|n| LabNotebookNoteSummary {
                    note_id: n
                        .get("note_id")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    domain: n
                        .get("domain")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    author_id: n
                        .get("author_id")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    revision: n.get("revision").and_then(Value::as_u64).unwrap_or(1),
                    note_type: n
                        .get("note_type")
                        .and_then(Value::as_str)
                        .unwrap_or("note")
                        .to_string(),
                    title: n
                        .get("title")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    status: n
                        .get("status")
                        .and_then(Value::as_str)
                        .unwrap_or("active")
                        .to_string(),
                    authority: n
                        .get("authority")
                        .and_then(Value::as_str)
                        .unwrap_or("working_note")
                        .to_string(),
                    snippet: n
                        .get("snippet")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                })
                .collect()
        })
        .unwrap_or_default()
}

pub(super) fn parse_graph_result_array(
    out: &McpToolOutcome,
    fields: &[&str],
    label: &str,
) -> Result<Vec<Value>, String> {
    let value = parse_mcp_result_value(out, label)?;
    fields
        .iter()
        .find_map(|field| value.get(*field).and_then(Value::as_array))
        .cloned()
        .ok_or_else(|| format!("{label} response did not contain the expected result array"))
}

pub(super) fn parse_mcp_result_value(out: &McpToolOutcome, label: &str) -> Result<Value, String> {
    if out.is_error {
        return Err(format!("{label} returned an MCP tool error"));
    }
    if out.truncated {
        return Err(format!("{label} exceeded its MCP result limit"));
    }
    serde_json::from_str(&out.result_text)
        .map_err(|_| format!("{label} returned invalid JSON instead of a usable result"))
}

pub(super) fn parse_v3_records(raw: Option<&Value>) -> Vec<LabV3RecordSummary> {
    raw.and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(|n| LabV3RecordSummary {
                    key: n
                        .get("key")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    kind: n
                        .get("kind")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    title: n
                        .get("title")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    authority_status: n
                        .get("authority_status")
                        .and_then(Value::as_str)
                        .unwrap_or("proposed")
                        .to_string(),
                    summary: n
                        .get("summary")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    evidence_sha256: n
                        .get("evidence_sha256")
                        .and_then(Value::as_str)
                        .map(ToString::to_string),
                    linked_artifact_id: n
                        .get("linked_artifact_id")
                        .and_then(Value::as_str)
                        .map(ToString::to_string),
                })
                .collect()
        })
        .unwrap_or_default()
}

pub(super) fn parse_artifact_hits(raw: Option<&Value>) -> Vec<LabArtifactSummary> {
    raw.and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .map(|a| LabArtifactSummary {
                    artifact_id: a
                        .get("artifact_id")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    campaign: a
                        .get("campaign")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    title: a
                        .get("title")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    rel_path: a
                        .get("rel_path")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    sha256: a
                        .get("sha256")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string(),
                    exposure_status: a
                        .get("exposure_status")
                        .and_then(Value::as_str)
                        .unwrap_or("DEV_OPEN")
                        .to_string(),
                })
                .collect()
        })
        .unwrap_or_default()
}
