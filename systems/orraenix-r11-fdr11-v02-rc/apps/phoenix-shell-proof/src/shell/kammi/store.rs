use super::session::{KammiMessage, KammiRole, KammiSession, MessageState, ToolCallBadge};
use super::settings::KammiSettings;
use anyhow::{Context, Result};
use phoenix_kammi_store::{
    KammiThreadStore, McpToolReceipt, ProposalKind, ProposalStatus, StoredMessage, StoredThread,
    ThreadSearchHit, TypedProposal,
};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, VecDeque};
use std::path::{Path, PathBuf};

/// Kept as an exported soft constant for any callers referencing the legacy name;
/// SQLite storage no longer enforces a 32-session truncation ceiling.
#[allow(dead_code)]
pub(super) const MAX_SESSIONS: usize = 10_000;

#[derive(Serialize, Deserialize, Debug)]
pub struct KammiStoreV1 {
    pub format: String,
    pub settings: KammiSettings,
    pub selected_session: Option<u64>,
    pub sessions: Vec<KammiSession>,
}

impl Default for KammiStoreV1 {
    fn default() -> Self {
        Self {
            format: "kammi-v2-sqlite".to_string(),
            settings: KammiSettings::default(),
            selected_session: None,
            sessions: Vec::new(),
        }
    }
}

impl KammiStoreV1 {
    pub fn file_path(workspace_path: &Path) -> PathBuf {
        KammiThreadStore::db_path_for_workspace(workspace_path)
    }

    pub fn load(workspace_dir: &Path) -> Result<Option<Self>> {
        let db_path = Self::file_path(workspace_dir);
        let legacy_path = KammiThreadStore::legacy_v1_path_for_workspace(workspace_dir);
        if !db_path.exists() && !legacy_path.exists() {
            return Ok(None);
        }
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .with_context(|| format!("open SQLite Kammi store at {}", db_path.display()))?;
        let loaded = store
            .load_snapshot()
            .context("load SQLite Kammi snapshot")?;
        if loaded.settings_json.is_none()
            && loaded.active_thread.is_none()
            && loaded.history_threads.is_empty()
        {
            return Ok(None);
        }
        let settings: KammiSettings = match loaded.settings_json {
            Some(raw) => serde_json::from_str(&raw).unwrap_or_default(),
            None => KammiSettings::default(),
        };
        let mut badge_map: HashMap<(u64, u64), Vec<ToolCallBadge>> = HashMap::new();
        if let Ok(receipts) = store.recent_mcp_receipts(None, 200) {
            for r in receipts.into_iter().rev() {
                if let (Some(tid), Some(mid)) = (r.thread_id, r.message_id) {
                    let summary = r.error_text.clone().unwrap_or_else(|| {
                        if r.ok {
                            "ok".into()
                        } else {
                            "err".into()
                        }
                    });
                    badge_map
                        .entry((tid, mid))
                        .or_default()
                        .push(ToolCallBadge {
                            tool_name: r.tool_name,
                            ok: r.ok,
                            latency_ms: r.latency_ms,
                            summary,
                        });
                }
            }
        }

        let mut sessions = Vec::new();
        let mut selected_session = None;
        if let Some(active) = loaded.active_thread {
            selected_session = Some(active.id);
            sessions.push(from_stored_thread(active, &badge_map));
        }
        for hist in loaded.history_threads {
            sessions.push(from_stored_thread(hist, &badge_map));
        }
        Ok(Some(Self {
            format: "kammi-v2-sqlite".to_string(),
            settings,
            selected_session,
            sessions,
        }))
    }

    pub fn save(
        owner: &phoenix_workspace::WorkspaceWriteGuard,
        settings: &KammiSettings,
        active_session: &KammiSession,
        history: &VecDeque<KammiSession>,
    ) -> Result<()> {
        Self::save_at(owner.manifest(), settings, active_session, history)
    }

    fn save_at(
        workspace_dir: &Path,
        settings: &KammiSettings,
        active_session: &KammiSession,
        history: &VecDeque<KammiSession>,
    ) -> Result<()> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for save")?;
        let settings_json = serde_json::to_string(settings)?;
        let active_stored = to_stored_thread(active_session);
        let history_stored: Vec<StoredThread> = history
            .iter()
            .filter(|s| s.id != active_session.id)
            .map(to_stored_thread)
            .collect();
        store
            .save_snapshot(&settings_json, &active_stored, &history_stored)
            .context("save Kammi threads to SQLite WAL")?;
        Ok(())
    }

    pub fn delete_session(workspace_dir: &Path, session_id: u64) -> Result<bool> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for delete")?;
        Ok(store.delete_thread(session_id)?)
    }

    pub fn search_messages(
        workspace_dir: &Path,
        query: &str,
        limit: usize,
    ) -> Result<Vec<ThreadSearchHit>> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for search")?;
        Ok(store.search_messages(query, limit)?)
    }

    pub fn record_mcp_receipt(workspace_dir: &Path, receipt: &McpToolReceipt) -> Result<()> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for receipt")?;
        store
            .record_mcp_receipt(receipt)
            .context("record MCP tool receipt")?;
        Ok(())
    }

    pub fn create_proposal(
        workspace_dir: &Path,
        kind: ProposalKind,
        target_ref: &str,
        payload_json: &str,
    ) -> Result<TypedProposal> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for proposal")?;
        Ok(store.create_proposal(kind, target_ref, payload_json)?)
    }

    pub fn decide_proposal(
        workspace_dir: &Path,
        proposal_id: &str,
        status: ProposalStatus,
    ) -> Result<bool> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for proposal decision")?;
        Ok(store.decide_proposal(proposal_id, status)?)
    }

    pub fn list_proposals(
        workspace_dir: &Path,
        status: Option<ProposalStatus>,
        limit: usize,
    ) -> Result<Vec<TypedProposal>> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for proposals")?;
        Ok(store.list_proposals(status, limit)?)
    }

    pub fn list_vault_policies(
        workspace_dir: &Path,
    ) -> Result<Vec<phoenix_kammi_store::VaultPolicy>> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for vault policies")?;
        Ok(store.list_vault_policies()?)
    }

    pub fn set_vault_policy(
        workspace_dir: &Path,
        policy: &phoenix_kammi_store::VaultPolicy,
    ) -> Result<()> {
        let store = KammiThreadStore::open_for_workspace(workspace_dir)
            .context("open SQLite Kammi store for vault policy write")?;
        Ok(store.set_vault_policy(policy)?)
    }
}

fn to_stored_thread(session: &KammiSession) -> StoredThread {
    StoredThread {
        id: session.id,
        title: session.title.clone(),
        created_at: session.created_at,
        pinned_entry_id: session.messages.iter().find_map(|m| m.doc_entry_id),
        messages: session.messages.iter().map(to_stored_message).collect(),
    }
}

fn to_stored_message(msg: &KammiMessage) -> StoredMessage {
    let role = match msg.role {
        KammiRole::User => "user",
        KammiRole::Assistant => "assistant",
        KammiRole::System => "system",
    };
    let state = match msg.state {
        MessageState::Complete => "complete",
        MessageState::Streaming => "streaming",
        MessageState::Interrupted => "interrupted",
        MessageState::Failed => "failed",
    };
    StoredMessage {
        id: msg.id,
        role: role.to_string(),
        content: msg.content.clone(),
        model: msg.model.clone(),
        state: state.to_string(),
        doc_entry_id: msg.doc_entry_id,
        doc_revision: msg.doc_revision,
        doc_content_hash: msg.doc_content_hash.clone(),
    }
}

fn from_stored_thread(
    thread: StoredThread,
    badge_map: &HashMap<(u64, u64), Vec<ToolCallBadge>>,
) -> KammiSession {
    let tid = thread.id;
    KammiSession {
        id: tid,
        title: thread.title,
        created_at: thread.created_at,
        messages: thread
            .messages
            .into_iter()
            .map(|m| from_stored_message(tid, m, badge_map))
            .collect(),
    }
}

fn from_stored_message(
    thread_id: u64,
    msg: StoredMessage,
    badge_map: &HashMap<(u64, u64), Vec<ToolCallBadge>>,
) -> KammiMessage {
    let role = match msg.role.as_str() {
        "assistant" => KammiRole::Assistant,
        "system" => KammiRole::System,
        _ => KammiRole::User,
    };
    let state = match msg.state.as_str() {
        "streaming" => MessageState::Streaming,
        "interrupted" => MessageState::Interrupted,
        "failed" => MessageState::Failed,
        _ => MessageState::Complete,
    };
    let tool_badges = badge_map
        .get(&(thread_id, msg.id))
        .cloned()
        .unwrap_or_default();
    KammiMessage {
        id: msg.id,
        role,
        content: msg.content,
        model: msg.model,
        state,
        document_target: None,
        doc_entry_id: msg.doc_entry_id,
        doc_revision: msg.doc_revision,
        doc_content_hash: msg.doc_content_hash,
        tool_badges,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn sqlite_store_is_a_sibling_of_the_workspace_manifest() {
        let workspace = Path::new(r"C:\Users\test\Phoenix\workspace-v1.json");
        assert_eq!(
            KammiStoreV1::file_path(workspace),
            Path::new(r"C:\Users\test\Phoenix\workspace-v1.kammi-v2.sqlite")
        );
    }

    #[test]
    fn save_load_search_and_unlimited_sessions_round_trip() {
        let nonce = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .expect("system clock")
            .as_nanos();
        let root = std::env::temp_dir().join(format!(
            "phoenix-kammi-sqlite-{}-{nonce}",
            std::process::id()
        ));
        fs::create_dir_all(&root).expect("create test directory");
        let workspace = root.join("workspace-v1.json");
        fs::write(&workspace, b"{}").expect("write workspace fixture");

        let mut settings = KammiSettings::default();
        settings
            .select_or_add_model("google/gemini-3.6-flash")
            .expect("valid model");
        settings.reasoning = super::super::settings::ReasoningLevel::High;

        let mut active = KammiSession::new(50);
        active.messages.push(KammiMessage {
            id: 51,
            role: KammiRole::User,
            content: "Check BANK-07-P0 counterfactual calibration".into(),
            model: None,
            state: MessageState::Complete,
            document_target: None,
            doc_entry_id: Some(2),
            doc_revision: Some(9),
            doc_content_hash: Some("deadbeef".into()),
            tool_badges: Vec::new(),
        });

        let mut history = VecDeque::new();
        for i in 1..=40u64 {
            history.push_back(KammiSession::new(i));
        }

        KammiStoreV1::save_at(&workspace, &settings, &active, &history).expect("save Kammi store");
        let loaded = KammiStoreV1::load(&workspace)
            .expect("load Kammi store")
            .expect("stored payload");

        assert_eq!(loaded.settings, settings);
        assert_eq!(loaded.selected_session, Some(50));
        assert_eq!(loaded.sessions.len(), 41);
        assert_eq!(loaded.sessions[0].messages[0].doc_revision, Some(9));

        let hits = KammiStoreV1::search_messages(&workspace, "BANK-07-P0 calibration", 5)
            .expect("FTS5 search");
        assert_eq!(hits.len(), 1);
        assert_eq!(hits[0].thread_id, 50);

        assert!(KammiStoreV1::delete_session(&workspace, 1).expect("delete session"));
        let after_del = KammiStoreV1::load(&workspace).unwrap().unwrap();
        assert_eq!(after_del.sessions.len(), 40);

        KammiStoreV1::record_mcp_receipt(
            &workspace,
            &McpToolReceipt {
                receipt_id: "rcpt_hydrate_1".into(),
                thread_id: Some(50),
                message_id: Some(51),
                server_id: "kammi-link-local".into(),
                tool_name: "library_search".into(),
                args_json: r#"{"query":"BANK-07-P0"}"#.into(),
                args_sha256: "00".repeat(32),
                result_sha256: Some("11".repeat(32)),
                allowed: true,
                ok: true,
                error_text: None,
                latency_ms: 19,
                created_at_ms: 1_700_000_000_000,
            },
        )
        .unwrap();

        let rehydrated = KammiStoreV1::load(&workspace).unwrap().unwrap();
        assert_eq!(rehydrated.sessions[0].messages[0].tool_badges.len(), 1);
        assert_eq!(
            rehydrated.sessions[0].messages[0].tool_badges[0].tool_name,
            "library_search"
        );

        let prop = KammiStoreV1::create_proposal(
            &workspace,
            ProposalKind::ResearchNote,
            "phoenix:entry:3",
            r#"{"excerpt":"Phase 3 proposal test"}"#,
        )
        .unwrap();
        assert!(KammiStoreV1::decide_proposal(
            &workspace,
            &prop.proposal_id,
            ProposalStatus::Approved
        )
        .unwrap());
        assert_eq!(
            KammiStoreV1::list_proposals(&workspace, Some(ProposalStatus::Approved), 10)
                .unwrap()
                .len(),
            1
        );

        let _ = fs::remove_dir_all(root);
    }
}
