//! Durable SQLite WAL storage for `kammi-link-v01` Milestone L0:
//! - Server-owned agent registry
//! - Synthetic L0 messages with idempotency_key + short-window content-hash retry dedup
//! - OAuth 2.1 DCR clients, single-use S256 authorization codes, hashed bearer/refresh tokens
//! - Durable L0 audit receipts (including unauthorized-action denials)

use chrono::Utc;
use kammi_link_core::{
    is_local_only_scope, parse_scopes, sha256_hex, validate_redirect_uri, verify_pkce_s256, AgentProfile, AgentRole,
    AuditReceiptRecord, AuthenticatedCaller, PostTestMessageInput, PostTestMessageResult,
    ProviderSurface, TestMessageRecord,
};
use rusqlite::{params, Connection, OptionalExtension};
use std::path::Path;
use std::sync::{Arc, Mutex};
use thiserror::Error;
use uuid::Uuid;

#[derive(Debug, Error)]
pub enum BoardStoreError {
    #[error("sqlite error: {0}")]
    Sqlite(#[from] rusqlite::Error),
    #[error("invalid input: {0}")]
    InvalidInput(String),
    #[error("not found: {0}")]
    NotFound(String),
    #[error("unauthorized: {0}")]
    Unauthorized(String),
    #[error("forbidden: {0}")]
    Forbidden(String),
}

#[derive(Clone, Debug)]
pub struct OAuthClientRecord {
    pub client_id: String,
    pub client_name: String,
    pub redirect_uris: Vec<String>,
    pub token_endpoint_auth_method: String,
    pub has_secret: bool,
    pub created_at_utc: String,
}

#[derive(Clone, Debug)]
pub struct AuthCodeSummary {
    pub client_id: String,
    pub redirect_uri: String,
    pub agent_id: String,
    pub scopes: Vec<String>,
    pub expires_at_epoch: i64,
}

#[derive(Clone, Debug)]
pub struct IssuedTokenPair {
    pub access_token: String,
    pub refresh_token: String,
    pub connection_id: String,
    pub agent_id: String,
    pub scopes: Vec<String>,
    pub expires_in: i64,
}

#[derive(Clone)]
pub struct BoardStore {
    conn: Arc<Mutex<Connection>>,
}

impl BoardStore {
    pub fn open(db_path: &Path) -> Result<Self, BoardStoreError> {
        if let Some(parent) = db_path.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|e| BoardStoreError::InvalidInput(format!("create_dir_all: {e}")))?;
            }
        }
        let conn = Connection::open(db_path)?;
        conn.execute_batch(
            "
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = FULL;
            PRAGMA foreign_keys = ON;
            PRAGMA busy_timeout = 5000;

            CREATE TABLE IF NOT EXISTS agents (
                agent_id TEXT PRIMARY KEY,
                display_name TEXT NOT NULL,
                role TEXT NOT NULL,
                provider TEXT NOT NULL,
                allowed_scopes_json TEXT NOT NULL,
                model_identity TEXT NOT NULL,
                disabled INTEGER NOT NULL DEFAULT 0,
                created_at_utc TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS l0_messages (
                sequence INTEGER PRIMARY KEY AUTOINCREMENT,
                message_id TEXT NOT NULL UNIQUE,
                sender_connection_id TEXT NOT NULL,
                sender_agent_id TEXT NOT NULL,
                sender_role TEXT NOT NULL,
                sender_provider TEXT NOT NULL,
                recipient_agent_id TEXT,
                channel TEXT NOT NULL,
                body TEXT NOT NULL,
                idempotency_key TEXT,
                content_sha256 TEXT NOT NULL,
                receipt_sha256 TEXT NOT NULL,
                created_at_epoch INTEGER NOT NULL,
                created_at_utc TEXT NOT NULL
            );

            CREATE UNIQUE INDEX IF NOT EXISTS idx_l0_msg_idem
                ON l0_messages(sender_connection_id, idempotency_key)
                WHERE idempotency_key IS NOT NULL;

            CREATE INDEX IF NOT EXISTS idx_l0_msg_dedup
                ON l0_messages(sender_connection_id, channel, content_sha256, created_at_epoch);

            CREATE TABLE IF NOT EXISTS oauth_clients (
                client_id TEXT PRIMARY KEY,
                client_secret_sha256 TEXT,
                client_name TEXT NOT NULL,
                redirect_uris_json TEXT NOT NULL,
                token_endpoint_auth_method TEXT NOT NULL,
                created_at_utc TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS oauth_auth_codes (
                code_sha256 TEXT PRIMARY KEY,
                client_id TEXT NOT NULL,
                redirect_uri TEXT NOT NULL,
                code_challenge TEXT NOT NULL,
                code_challenge_method TEXT NOT NULL,
                scope TEXT NOT NULL,
                agent_id TEXT NOT NULL,
                expires_at_epoch INTEGER NOT NULL,
                consumed INTEGER NOT NULL DEFAULT 0,
                created_at_utc TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS auth_tokens (
                connection_id TEXT PRIMARY KEY,
                access_token_sha256 TEXT NOT NULL UNIQUE,
                refresh_token_sha256 TEXT UNIQUE,
                client_id TEXT,
                agent_id TEXT NOT NULL,
                scopes_json TEXT NOT NULL,
                transport_hint TEXT NOT NULL,
                expires_at_epoch INTEGER,
                revoked INTEGER NOT NULL DEFAULT 0,
                created_at_utc TEXT NOT NULL,
                last_used_at_utc TEXT
            );

            CREATE TABLE IF NOT EXISTS audit_receipts (
                receipt_id TEXT PRIMARY KEY,
                event_kind TEXT NOT NULL,
                connection_id TEXT NOT NULL,
                agent_id TEXT NOT NULL,
                provider TEXT NOT NULL,
                allowed INTEGER NOT NULL,
                detail TEXT NOT NULL,
                receipt_sha256 TEXT NOT NULL,
                created_at_utc TEXT NOT NULL
            );
            ",
        )?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
        })
    }

    pub fn open_in_memory() -> Result<Self, BoardStoreError> {
        let conn = Connection::open_in_memory()?;
        conn.execute_batch(
            "
            PRAGMA foreign_keys = ON;
            CREATE TABLE agents (
                agent_id TEXT PRIMARY KEY, display_name TEXT NOT NULL, role TEXT NOT NULL,
                provider TEXT NOT NULL, allowed_scopes_json TEXT NOT NULL, model_identity TEXT NOT NULL,
                disabled INTEGER NOT NULL DEFAULT 0, created_at_utc TEXT NOT NULL
            );
            CREATE TABLE l0_messages (
                sequence INTEGER PRIMARY KEY AUTOINCREMENT, message_id TEXT NOT NULL UNIQUE,
                sender_connection_id TEXT NOT NULL, sender_agent_id TEXT NOT NULL, sender_role TEXT NOT NULL,
                sender_provider TEXT NOT NULL, recipient_agent_id TEXT, channel TEXT NOT NULL,
                body TEXT NOT NULL, idempotency_key TEXT, content_sha256 TEXT NOT NULL,
                receipt_sha256 TEXT NOT NULL, created_at_epoch INTEGER NOT NULL, created_at_utc TEXT NOT NULL
            );
            CREATE UNIQUE INDEX idx_l0_msg_idem ON l0_messages(sender_connection_id, idempotency_key) WHERE idempotency_key IS NOT NULL;
            CREATE INDEX idx_l0_msg_dedup ON l0_messages(sender_connection_id, channel, content_sha256, created_at_epoch);
            CREATE TABLE oauth_clients (
                client_id TEXT PRIMARY KEY, client_secret_sha256 TEXT, client_name TEXT NOT NULL,
                redirect_uris_json TEXT NOT NULL, token_endpoint_auth_method TEXT NOT NULL, created_at_utc TEXT NOT NULL
            );
            CREATE TABLE oauth_auth_codes (
                code_sha256 TEXT PRIMARY KEY, client_id TEXT NOT NULL, redirect_uri TEXT NOT NULL,
                code_challenge TEXT NOT NULL, code_challenge_method TEXT NOT NULL, scope TEXT NOT NULL,
                agent_id TEXT NOT NULL, expires_at_epoch INTEGER NOT NULL, consumed INTEGER NOT NULL DEFAULT 0,
                created_at_utc TEXT NOT NULL
            );
            CREATE TABLE auth_tokens (
                connection_id TEXT PRIMARY KEY, access_token_sha256 TEXT NOT NULL UNIQUE,
                refresh_token_sha256 TEXT UNIQUE, client_id TEXT, agent_id TEXT NOT NULL,
                scopes_json TEXT NOT NULL, transport_hint TEXT NOT NULL, expires_at_epoch INTEGER,
                revoked INTEGER NOT NULL DEFAULT 0, created_at_utc TEXT NOT NULL, last_used_at_utc TEXT
            );
            CREATE TABLE audit_receipts (
                receipt_id TEXT PRIMARY KEY, event_kind TEXT NOT NULL, connection_id TEXT NOT NULL,
                agent_id TEXT NOT NULL, provider TEXT NOT NULL, allowed INTEGER NOT NULL,
                detail TEXT NOT NULL, receipt_sha256 TEXT NOT NULL, created_at_utc TEXT NOT NULL
            );
            ",
        )?;
        Ok(Self {
            conn: Arc::new(Mutex::new(conn)),
        })
    }

    pub fn upsert_agent(&self, profile: &AgentProfile) -> Result<(), BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        let scopes_json = serde_json::to_string(&profile.allowed_scopes)
            .map_err(|e| BoardStoreError::InvalidInput(e.to_string()))?;
        let now = Utc::now().to_rfc3339();
        conn.execute(
            "INSERT INTO agents (agent_id, display_name, role, provider, allowed_scopes_json, model_identity, disabled, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT(agent_id) DO UPDATE SET
                display_name = excluded.display_name,
                role = excluded.role,
                provider = excluded.provider,
                allowed_scopes_json = excluded.allowed_scopes_json,
                model_identity = excluded.model_identity,
                disabled = excluded.disabled",
            params![
                profile.agent_id,
                profile.display_name,
                profile.role.as_str(),
                profile.provider.as_str(),
                scopes_json,
                profile.model_identity,
                if profile.disabled { 1 } else { 0 },
                now,
            ],
        )?;
        Ok(())
    }

    pub fn seed_default_l0_agents(&self) -> Result<(), BoardStoreError> {
        let defaults = vec![
            AgentProfile {
                agent_id: "scientist_1_chatgpt".into(),
                display_name: "Scientist 1 (ChatGPT)".into(),
                role: AgentRole::Scientist,
                provider: ProviderSurface::ChatGpt,
                allowed_scopes: vec![
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                    "pager:request".into(),
                    "pager:read".into(),
                    "pager:cancel".into(),
                ],
                model_identity: "consumer_chatgpt_unknown".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "scientist_2_gemini".into(),
                display_name: "Scientist 2 (Gemini)".into(),
                role: AgentRole::Scientist,
                provider: ProviderSurface::GeminiApp,
                allowed_scopes: vec![
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                    "pager:request".into(),
                    "pager:read".into(),
                    "pager:cancel".into(),
                ],
                model_identity: "consumer_gemini_unknown".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "writer_foxglove".into(),
                display_name: "Writer (Foxglove Wing)".into(),
                role: AgentRole::Scientist,
                provider: ProviderSurface::ChatGpt,
                allowed_scopes: vec!["foxglove:read".into(), "foxglove:write".into()],
                model_identity: "creative_writer_agent".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "owner".into(),
                display_name: "Owner (Mansion Authority)".into(),
                role: AgentRole::Owner,
                provider: ProviderSurface::OwnerControl,
                allowed_scopes: vec![
                    "board:read".into(),
                    "board:write".into(),
                    "board:admin".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                    "notebook:admin".into(),
                    "foxglove:read".into(),
                    "foxglove:write".into(),
                    "foxglove:sealed".into(),
                ],
                model_identity: "owner_authority".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "codex".into(),
                display_name: "Codex (Engineering)".into(),
                role: AgentRole::Engineer,
                provider: ProviderSurface::Codex,
                allowed_scopes: vec![
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                    "pager:request".into(),
                    "pager:read".into(),
                    "pager:cancel".into(),
                ],
                model_identity: "codex_local_client".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "codex_pager_worker".into(),
                display_name: "Codex Pager Worker (P0 Read-Only)".into(),
                role: AgentRole::Engineer,
                provider: ProviderSurface::Codex,
                allowed_scopes: vec!["pager:worker".into()],
                model_identity: "codex_pager_worker_local".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "antigravity".into(),
                display_name: "Antigravity (Engineering)".into(),
                role: AgentRole::Engineer,
                provider: ProviderSurface::Antigravity,
                allowed_scopes: vec![
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                ],
                model_identity: "antigravity_local_client".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "chief_kammi".into(),
                display_name: "Chief Kammi (Coordinator)".into(),
                role: AgentRole::Coordinator,
                provider: ProviderSurface::KammiCoordinator,
                allowed_scopes: vec![
                    "board:read".into(),
                    "board:write".into(),
                    "notebook:read".into(),
                    "notebook:write".into(),
                ],
                model_identity: "kammi_coordinator".into(),
                disabled: false,
            },
            AgentProfile {
                agent_id: "l0_readonly_probe".into(),
                display_name: "Read-Only Negative Probe".into(),
                role: AgentRole::ReaderProbe,
                provider: ProviderSurface::LoopbackTest,
                allowed_scopes: vec!["board:read".into()],
                model_identity: "readonly_probe".into(),
                disabled: false,
            },
        ];
        for p in &defaults {
            self.upsert_agent(p)?;
        }
        Ok(())
    }

    pub fn list_agents(&self) -> Result<Vec<AgentProfile>, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT agent_id, display_name, role, provider, allowed_scopes_json, model_identity, disabled
             FROM agents ORDER BY agent_id",
        )?;
        let rows = stmt.query_map([], |row| {
            let role_s: String = row.get(2)?;
            let prov_s: String = row.get(3)?;
            let scopes_s: String = row.get(4)?;
            let disabled_i: i64 = row.get(6)?;
            Ok(AgentProfile {
                agent_id: row.get(0)?,
                display_name: row.get(1)?,
                role: AgentRole::parse(&role_s).unwrap_or(AgentRole::ReaderProbe),
                provider: ProviderSurface::parse(&prov_s).unwrap_or(ProviderSurface::LoopbackTest),
                allowed_scopes: serde_json::from_str(&scopes_s).unwrap_or_default(),
                model_identity: row.get(5)?,
                disabled: disabled_i != 0,
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn get_agent(&self, agent_id: &str) -> Result<Option<AgentProfile>, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        conn.query_row(
            "SELECT agent_id, display_name, role, provider, allowed_scopes_json, model_identity, disabled
             FROM agents WHERE agent_id = ?1",
            params![agent_id.trim()],
            |row| {
                let role_s: String = row.get(2)?;
                let prov_s: String = row.get(3)?;
                let scopes_s: String = row.get(4)?;
                let disabled_i: i64 = row.get(6)?;
                Ok(AgentProfile {
                    agent_id: row.get(0)?,
                    display_name: row.get(1)?,
                    role: AgentRole::parse(&role_s).unwrap_or(AgentRole::ReaderProbe),
                    provider: ProviderSurface::parse(&prov_s).unwrap_or(ProviderSurface::LoopbackTest),
                    allowed_scopes: serde_json::from_str(&scopes_s).unwrap_or_default(),
                    model_identity: row.get(5)?,
                    disabled: disabled_i != 0,
                })
            },
        )
        .optional()
        .map_err(BoardStoreError::from)
    }

    /// Registers an OAuth 2.1 Dynamic Client (RFC 7591) with validated redirect URIs.
    pub fn register_oauth_client(
        &self,
        client_name: &str,
        raw_redirect_uris: &[String],
        auth_method: Option<&str>,
    ) -> Result<(OAuthClientRecord, Option<String>), BoardStoreError> {
        if raw_redirect_uris.is_empty() {
            return Err(BoardStoreError::InvalidInput(
                "redirect_uris cannot be empty".into(),
            ));
        }
        let mut validated = Vec::with_capacity(raw_redirect_uris.len());
        for uri in raw_redirect_uris {
            validated.push(validate_redirect_uri(uri).map_err(BoardStoreError::InvalidInput)?);
        }
        let method = match auth_method.unwrap_or("none") {
            "none" | "client_secret_post" | "client_secret_basic" => {
                auth_method.unwrap_or("none").to_string()
            }
            other => {
                return Err(BoardStoreError::InvalidInput(format!(
                    "unsupported token_endpoint_auth_method '{other}'"
                )));
            }
        };
        let client_id = format!("klc_{}", Uuid::new_v4().simple());
        let plain_secret = if method == "none" {
            None
        } else {
            Some(format!(
                "kls_{}{}",
                Uuid::new_v4().simple(),
                Uuid::new_v4().simple()
            ))
        };
        let secret_hash = plain_secret.as_deref().map(|s| sha256_hex(s.as_bytes()));
        let now = Utc::now().to_rfc3339();
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO oauth_clients (client_id, client_secret_sha256, client_name, redirect_uris_json, token_endpoint_auth_method, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![
                client_id,
                secret_hash,
                client_name.trim(),
                serde_json::to_string(&validated).map_err(|e| BoardStoreError::InvalidInput(e.to_string()))?,
                method,
                now,
            ],
        )?;
        Ok((
            OAuthClientRecord {
                client_id,
                client_name: client_name.trim().to_string(),
                redirect_uris: validated,
                token_endpoint_auth_method: method,
                has_secret: plain_secret.is_some(),
                created_at_utc: now,
            },
            plain_secret,
        ))
    }

    pub fn get_oauth_client(
        &self,
        client_id: &str,
    ) -> Result<Option<OAuthClientRecord>, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        conn.query_row(
            "SELECT client_id, client_secret_sha256, client_name, redirect_uris_json, token_endpoint_auth_method, created_at_utc
             FROM oauth_clients WHERE client_id = ?1",
            params![client_id.trim()],
            |row| {
                let secret_hash: Option<String> = row.get(1)?;
                let redir_s: String = row.get(3)?;
                Ok(OAuthClientRecord {
                    client_id: row.get(0)?,
                    client_name: row.get(2)?,
                    redirect_uris: serde_json::from_str(&redir_s).unwrap_or_default(),
                    token_endpoint_auth_method: row.get(4)?,
                    has_secret: secret_hash.is_some(),
                    created_at_utc: row.get(5)?,
                })
            },
        )
        .optional()
        .map_err(BoardStoreError::from)
    }

    pub fn issue_authorization_code(
        &self,
        client_id: &str,
        redirect_uri: &str,
        code_challenge: &str,
        code_challenge_method: &str,
        requested_scope: &str,
        agent_id: &str,
    ) -> Result<String, BoardStoreError> {
        if code_challenge_method != "S256" {
            return Err(BoardStoreError::InvalidInput(
                "only PKCE code_challenge_method=S256 is permitted".into(),
            ));
        }
        if code_challenge.trim().len() < 43 {
            return Err(BoardStoreError::InvalidInput(
                "invalid S256 code_challenge".into(),
            ));
        }
        let client = self
            .get_oauth_client(client_id)?
            .ok_or_else(|| BoardStoreError::Unauthorized("unknown client_id".into()))?;
        let norm_redir =
            validate_redirect_uri(redirect_uri).map_err(BoardStoreError::InvalidInput)?;
        if !client.redirect_uris.iter().any(|u| u == &norm_redir) {
            return Err(BoardStoreError::InvalidInput(
                "redirect_uri does not match registered client redirect_uris".into(),
            ));
        }
        let agent = self.get_agent(agent_id)?.ok_or_else(|| {
            BoardStoreError::InvalidInput(format!("unknown agent_id '{agent_id}'"))
        })?;
        if agent.disabled {
            return Err(BoardStoreError::Forbidden(format!(
                "agent '{agent_id}' is disabled"
            )));
        }

        let requested = parse_scopes(requested_scope);
        // Local-only administrative scopes (e.g. `library:admin`) are carried solely by
        // gateway-bootstrapped loopback tokens and are never issued through OAuth.
        if let Some(s) = requested.iter().find(|s| is_local_only_scope(s)) {
            return Err(BoardStoreError::Forbidden(format!(
                "scope '{s}' is local-only and cannot be granted via OAuth"
            )));
        }
        let granted: Vec<String> = if requested.is_empty() {
            agent.allowed_scopes.clone()
        } else {
            // Intersect requested scopes with agent.allowed_scopes (RFC 6749 §3.3),
            // ignoring benign OIDC/client hints like `openid`/`offline_access` while
            // still rejecting an explicit request for a disallowed board scope (e.g. `board:write` on a read-only agent).
            for s in &requested {
                if (s.starts_with("board:")
                    || s.starts_with("notebook:")
                    || s.starts_with("foxglove:"))
                    && !agent.allowed_scopes.iter().any(|a| a == s)
                {
                    return Err(BoardStoreError::Forbidden(format!(
                        "agent '{}' is not permitted scope '{}'",
                        agent.agent_id, s
                    )));
                }
            }
            let intersected: Vec<String> = requested
                .into_iter()
                .filter(|s| agent.allowed_scopes.iter().any(|a| a == s))
                .collect();
            if intersected.is_empty() {
                agent.allowed_scopes.clone()
            } else {
                intersected
            }
        };
        let granted: Vec<String> = granted
            .into_iter()
            .filter(|s| !is_local_only_scope(s))
            .collect();
        if granted.is_empty() {
            return Err(BoardStoreError::Forbidden(format!(
                "agent '{}' has no OAuth-grantable scopes",
                agent.agent_id
            )));
        }

        let raw_code = format!(
            "klcode_{}{}",
            Uuid::new_v4().simple(),
            Uuid::new_v4().simple()
        );
        let code_hash = sha256_hex(raw_code.as_bytes());
        let now_epoch = Utc::now().timestamp();
        let now_utc = Utc::now().to_rfc3339();
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO oauth_auth_codes (code_sha256, client_id, redirect_uri, code_challenge, code_challenge_method, scope, agent_id, expires_at_epoch, consumed, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0, ?9)",
            params![
                code_hash,
                client.client_id,
                norm_redir,
                code_challenge.trim(),
                "S256",
                granted.join(" "),
                agent.agent_id,
                now_epoch + 300,
                now_utc,
            ],
        )?;
        Ok(raw_code)
    }

    pub fn exchange_authorization_code(
        &self,
        raw_code: &str,
        client_id: &str,
        client_secret: Option<&str>,
        redirect_uri: &str,
        code_verifier: &str,
    ) -> Result<IssuedTokenPair, BoardStoreError> {
        let code_hash = sha256_hex(raw_code.trim().as_bytes());
        let norm_redir =
            validate_redirect_uri(redirect_uri).map_err(BoardStoreError::InvalidInput)?;
        let now_epoch = Utc::now().timestamp();

        let (
            stored_client_id,
            stored_redir,
            challenge,
            scope_str,
            agent_id,
            expires_at,
            consumed,
            secret_hash,
            auth_method,
        ) = {
            let conn = self.conn.lock().unwrap();
            conn
                .query_row(
                    "SELECT c.client_id, c.redirect_uri, c.code_challenge, c.scope, c.agent_id, c.expires_at_epoch, c.consumed, oc.client_secret_sha256, oc.token_endpoint_auth_method
                     FROM oauth_auth_codes c
                     JOIN oauth_clients oc ON oc.client_id = c.client_id
                     WHERE c.code_sha256 = ?1",
                    params![code_hash],
                    |r| {
                        Ok((
                            r.get::<_, String>(0)?,
                            r.get::<_, String>(1)?,
                            r.get::<_, String>(2)?,
                            r.get::<_, String>(3)?,
                            r.get::<_, String>(4)?,
                            r.get::<_, i64>(5)?,
                            r.get::<_, i64>(6)?,
                            r.get::<_, Option<String>>(7)?,
                            r.get::<_, String>(8)?,
                        ))
                    },
                )
                .optional()?
                .ok_or_else(|| BoardStoreError::Unauthorized("invalid authorization code".into()))?
        };

        if consumed != 0 {
            return Err(BoardStoreError::Unauthorized(
                "authorization code already consumed".into(),
            ));
        }
        if now_epoch > expires_at {
            return Err(BoardStoreError::Unauthorized(
                "authorization code expired".into(),
            ));
        }
        if stored_client_id != client_id.trim() {
            return Err(BoardStoreError::Unauthorized("client_id mismatch".into()));
        }
        if stored_redir != norm_redir {
            return Err(BoardStoreError::Unauthorized(
                "redirect_uri mismatch".into(),
            ));
        }
        if auth_method != "none" {
            let expected_hash = secret_hash.as_deref().unwrap_or_default();
            let provided_hash = sha256_hex(client_secret.unwrap_or("").as_bytes());
            if expected_hash.is_empty() || expected_hash != provided_hash {
                return Err(BoardStoreError::Unauthorized(
                    "invalid client_secret".into(),
                ));
            }
        }
        verify_pkce_s256(code_verifier, &challenge).map_err(BoardStoreError::Unauthorized)?;

        let scopes = parse_scopes(&scope_str);
        let connection_id = format!("conn_{}", Uuid::new_v4().simple());
        let access_token = format!(
            "klat_{}{}",
            Uuid::new_v4().simple(),
            Uuid::new_v4().simple()
        );
        let refresh_token = format!(
            "klrt_{}{}",
            Uuid::new_v4().simple(),
            Uuid::new_v4().simple()
        );
        let expires_in = 3600_i64;
        let now_utc = Utc::now().to_rfc3339();

        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        let updated = tx.execute(
            "UPDATE oauth_auth_codes SET consumed = 1 WHERE code_sha256 = ?1 AND consumed = 0",
            params![code_hash],
        )?;
        if updated != 1 {
            return Err(BoardStoreError::Unauthorized(
                "authorization code already consumed".into(),
            ));
        }
        tx.execute(
            "INSERT INTO auth_tokens (connection_id, access_token_sha256, refresh_token_sha256, client_id, agent_id, scopes_json, transport_hint, expires_at_epoch, revoked, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0, ?9)",
            params![
                connection_id,
                sha256_hex(access_token.as_bytes()),
                sha256_hex(refresh_token.as_bytes()),
                stored_client_id,
                agent_id,
                serde_json::to_string(&scopes).unwrap_or_else(|_| "[]".into()),
                "oauth2_http",
                now_epoch + expires_in,
                now_utc,
            ],
        )?;
        tx.commit()?;

        Ok(IssuedTokenPair {
            access_token,
            refresh_token,
            connection_id,
            agent_id,
            scopes,
            expires_in,
        })
    }

    pub fn exchange_refresh_token(
        &self,
        raw_refresh_token: &str,
        client_id: &str,
        client_secret: Option<&str>,
    ) -> Result<IssuedTokenPair, BoardStoreError> {
        let rt_hash = sha256_hex(raw_refresh_token.trim().as_bytes());
        let now_epoch = Utc::now().timestamp();

        let (
            old_conn_id,
            stored_client_id,
            agent_id,
            scopes_json,
            revoked,
            secret_hash,
            auth_method,
        ) = {
            let conn = self.conn.lock().unwrap();
            conn.query_row(
                "SELECT t.connection_id, t.client_id, t.agent_id, t.scopes_json, t.revoked, oc.client_secret_sha256, oc.token_endpoint_auth_method
                 FROM auth_tokens t
                 LEFT JOIN oauth_clients oc ON oc.client_id = t.client_id
                 WHERE t.refresh_token_sha256 = ?1",
                params![rt_hash],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, Option<String>>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, i64>(4)?,
                        r.get::<_, Option<String>>(5)?,
                        r.get::<_, Option<String>>(6)?,
                    ))
                },
            )
            .optional()?
            .ok_or_else(|| BoardStoreError::Unauthorized("invalid refresh_token".into()))?
        };
        if revoked != 0 {
            return Err(BoardStoreError::Unauthorized(
                "refresh_token revoked".into(),
            ));
        }
        if stored_client_id.as_deref() != Some(client_id.trim()) {
            return Err(BoardStoreError::Unauthorized(
                "client_id mismatch on refresh".into(),
            ));
        }
        if auth_method.as_deref().unwrap_or("none") != "none" {
            let expected_hash = secret_hash.as_deref().unwrap_or_default();
            let provided_hash = sha256_hex(client_secret.unwrap_or("").as_bytes());
            if expected_hash.is_empty() || expected_hash != provided_hash {
                return Err(BoardStoreError::Unauthorized(
                    "invalid client_secret".into(),
                ));
            }
        }

        let scopes: Vec<String> = serde_json::from_str(&scopes_json).unwrap_or_default();
        let new_conn_id = format!("conn_{}", Uuid::new_v4().simple());
        let access_token = format!(
            "klat_{}{}",
            Uuid::new_v4().simple(),
            Uuid::new_v4().simple()
        );
        let refresh_token = format!(
            "klrt_{}{}",
            Uuid::new_v4().simple(),
            Uuid::new_v4().simple()
        );
        let expires_in = 3600_i64;
        let now_utc = Utc::now().to_rfc3339();

        let mut conn = self.conn.lock().unwrap();
        let tx = conn.transaction()?;
        tx.execute(
            "UPDATE auth_tokens SET revoked = 1 WHERE connection_id = ?1",
            params![old_conn_id],
        )?;
        tx.execute(
            "INSERT INTO auth_tokens (connection_id, access_token_sha256, refresh_token_sha256, client_id, agent_id, scopes_json, transport_hint, expires_at_epoch, revoked, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0, ?9)",
            params![
                new_conn_id,
                sha256_hex(access_token.as_bytes()),
                sha256_hex(refresh_token.as_bytes()),
                client_id.trim(),
                agent_id,
                scopes_json,
                "oauth2_http",
                now_epoch + expires_in,
                now_utc,
            ],
        )?;
        tx.commit()?;

        Ok(IssuedTokenPair {
            access_token,
            refresh_token,
            connection_id: new_conn_id,
            agent_id,
            scopes,
            expires_in,
        })
    }

    /// Registers a pre-hashed static scoped credential (used for Codex, Antigravity, Chief Kammi, or L0 probes).
    /// Idempotent by `connection_id`: updates token hash if `connection_id` already exists.
    pub fn upsert_scoped_token(
        &self,
        connection_id: &str,
        raw_token: &str,
        agent_id: &str,
        scopes: &[String],
        transport_hint: &str,
    ) -> Result<(), BoardStoreError> {
        let agent = self.get_agent(agent_id)?.ok_or_else(|| {
            BoardStoreError::InvalidInput(format!("unknown agent_id '{agent_id}'"))
        })?;
        for s in scopes {
            if !agent.allowed_scopes.iter().any(|a| a == s) {
                return Err(BoardStoreError::Forbidden(format!(
                    "agent '{}' cannot hold scope '{}'",
                    agent.agent_id, s
                )));
            }
        }
        let conn = self.conn.lock().unwrap();
        let now = Utc::now().to_rfc3339();
        conn.execute(
            "INSERT INTO auth_tokens (connection_id, access_token_sha256, refresh_token_sha256, client_id, agent_id, scopes_json, transport_hint, expires_at_epoch, revoked, created_at_utc)
             VALUES (?1, ?2, NULL, NULL, ?3, ?4, ?5, NULL, 0, ?6)
             ON CONFLICT(connection_id) DO UPDATE SET
                access_token_sha256 = excluded.access_token_sha256,
                agent_id = excluded.agent_id,
                scopes_json = excluded.scopes_json,
                transport_hint = excluded.transport_hint,
                revoked = 0",
            params![
                connection_id.trim(),
                sha256_hex(raw_token.trim().as_bytes()),
                agent.agent_id,
                serde_json::to_string(scopes).unwrap_or_else(|_| "[]".into()),
                transport_hint.trim(),
                now,
            ],
        )?;
        Ok(())
    }

    pub fn revoke_token(&self, raw_token: &str) -> Result<bool, BoardStoreError> {
        let hash = sha256_hex(raw_token.trim().as_bytes());
        let conn = self.conn.lock().unwrap();
        let rows = conn.execute(
            "UPDATE auth_tokens SET revoked = 1 WHERE access_token_sha256 = ?1 OR refresh_token_sha256 = ?1",
            params![hash],
        )?;
        Ok(rows > 0)
    }

    pub fn authenticate_bearer(
        &self,
        raw_token: &str,
    ) -> Result<AuthenticatedCaller, BoardStoreError> {
        let trimmed = raw_token.trim();
        if trimmed.is_empty() {
            return Err(BoardStoreError::Unauthorized("empty bearer token".into()));
        }
        let hash = sha256_hex(trimmed.as_bytes());
        let now_epoch = Utc::now().timestamp();
        let now_utc = Utc::now().to_rfc3339();
        let conn = self.conn.lock().unwrap();
        let row = conn
            .query_row(
                "SELECT t.connection_id, t.agent_id, t.scopes_json, t.transport_hint, t.expires_at_epoch, t.revoked,
                        a.display_name, a.role, a.provider, a.model_identity, a.disabled
                 FROM auth_tokens t
                 JOIN agents a ON a.agent_id = t.agent_id
                 WHERE t.access_token_sha256 = ?1",
                params![hash],
                |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, Option<i64>>(4)?,
                        r.get::<_, i64>(5)?,
                        r.get::<_, String>(6)?,
                        r.get::<_, String>(7)?,
                        r.get::<_, String>(8)?,
                        r.get::<_, String>(9)?,
                        r.get::<_, i64>(10)?,
                    ))
                },
            )
            .optional()?
            .ok_or_else(|| BoardStoreError::Unauthorized("invalid bearer token".into()))?;

        if row.5 != 0 {
            return Err(BoardStoreError::Unauthorized(
                "token has been revoked".into(),
            ));
        }
        if row.10 != 0 {
            return Err(BoardStoreError::Forbidden(
                "agent identity is disabled".into(),
            ));
        }
        if let Some(exp) = row.4 {
            if now_epoch > exp {
                return Err(BoardStoreError::Unauthorized("access token expired".into()));
            }
        }
        let _ = conn.execute(
            "UPDATE auth_tokens SET last_used_at_utc = ?2 WHERE connection_id = ?1",
            params![row.0, now_utc],
        );
        Ok(AuthenticatedCaller {
            connection_id: row.0,
            agent_id: row.1,
            display_name: row.6,
            role: AgentRole::parse(&row.7).unwrap_or(AgentRole::ReaderProbe),
            provider: ProviderSurface::parse(&row.8).unwrap_or(ProviderSurface::LoopbackTest),
            scopes: serde_json::from_str(&row.2).unwrap_or_default(),
            model_identity: row.9,
            transport: row.3,
        })
    }

    pub fn post_test_message(
        &self,
        caller: &AuthenticatedCaller,
        input: PostTestMessageInput,
    ) -> Result<PostTestMessageResult, BoardStoreError> {
        if let Some(ref spoofed) = input.sender_agent_id {
            if spoofed.trim() != caller.agent_id {
                return Err(BoardStoreError::Forbidden(format!(
                    "identity impersonation denied: token belongs to '{}', cannot claim sender_agent_id '{}'",
                    caller.agent_id, spoofed
                )));
            }
        }
        if !caller.has_scope(kammi_link_core::SCOPE_BOARD_WRITE) {
            self.record_audit(
                "l0_post_denied",
                caller,
                false,
                "missing scope 'board:write'",
            )?;
            return Err(BoardStoreError::Forbidden(
                "capability denied: caller lacks 'board:write' scope".into(),
            ));
        }

        let body = input.body.trim().to_string();
        if body.is_empty() || body.len() > 4000 {
            return Err(BoardStoreError::InvalidInput(
                "body must be 1..=4000 characters".into(),
            ));
        }
        let channel = input
            .channel
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("l0-smoke")
            .to_string();
        if channel.len() > 64
            || !channel
                .bytes()
                .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
        {
            return Err(BoardStoreError::InvalidInput(
                "channel must be 1..=64 ASCII alphanumeric, '-', or '_' characters".into(),
            ));
        }
        let recipient = input
            .recipient_agent_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string);
        let idem_key = input
            .idempotency_key
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(ToString::to_string);

        let content_sha256 = sha256_hex(body.as_bytes());
        let now_epoch = Utc::now().timestamp();

        let conn = self.conn.lock().unwrap();
        if let Some(ref k) = idem_key {
            if let Some(existing) = conn
                .query_row(
                    "SELECT sequence, message_id, sender_connection_id, sender_agent_id, sender_role, sender_provider, recipient_agent_id, channel, body, idempotency_key, content_sha256, receipt_sha256, created_at_utc
                     FROM l0_messages WHERE sender_connection_id = ?1 AND idempotency_key = ?2",
                    params![caller.connection_id, k],
                    row_to_message,
                )
                .optional()?
            {
                return Ok(PostTestMessageResult {
                    message: existing,
                    idempotent_replay: true,
                });
            }
        }

        // Server-side 30s retry dedup for LLM clients that omit or drop idempotency_key on timeout retry.
        if idem_key.is_none() {
            if let Some(existing) = conn
                .query_row(
                    "SELECT sequence, message_id, sender_connection_id, sender_agent_id, sender_role, sender_provider, recipient_agent_id, channel, body, idempotency_key, content_sha256, receipt_sha256, created_at_utc
                     FROM l0_messages
                     WHERE sender_connection_id = ?1 AND channel = ?2 AND content_sha256 = ?3 AND created_at_epoch >= ?4
                     ORDER BY sequence DESC LIMIT 1",
                    params![caller.connection_id, channel, content_sha256, now_epoch - 30],
                    row_to_message,
                )
                .optional()?
            {
                return Ok(PostTestMessageResult {
                    message: existing,
                    idempotent_replay: true,
                });
            }
        }

        let message_id = format!("msg_{}", Uuid::new_v4().simple());
        let now_utc = Utc::now().to_rfc3339();
        let receipt_preimage = format!(
            "kammi-link-l0|{}|{}|{}|{}|{}|{}",
            message_id, caller.connection_id, caller.agent_id, channel, content_sha256, now_utc
        );
        let receipt_sha256 = sha256_hex(receipt_preimage.as_bytes());

        conn.execute(
            "INSERT INTO l0_messages (message_id, sender_connection_id, sender_agent_id, sender_role, sender_provider, recipient_agent_id, channel, body, idempotency_key, content_sha256, receipt_sha256, created_at_epoch, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)",
            params![
                message_id,
                caller.connection_id,
                caller.agent_id,
                caller.role.as_str(),
                caller.provider.as_str(),
                recipient,
                channel,
                body,
                idem_key,
                content_sha256,
                receipt_sha256,
                now_epoch,
                now_utc,
            ],
        )?;
        let seq = conn.last_insert_rowid();
        let record = TestMessageRecord {
            message_id,
            sequence: seq,
            sender_connection_id: caller.connection_id.clone(),
            sender_agent_id: caller.agent_id.clone(),
            sender_role: caller.role,
            sender_provider: caller.provider,
            recipient_agent_id: recipient,
            channel,
            body,
            idempotency_key: idem_key,
            content_sha256,
            receipt_sha256: receipt_sha256.clone(),
            created_at_utc: now_utc,
        };
        drop(conn);

        self.record_audit(
            "l0_post_ok",
            caller,
            true,
            &format!(
                "seq={} msg={} receipt={}",
                record.sequence, record.message_id, record.receipt_sha256
            ),
        )?;
        Ok(PostTestMessageResult {
            message: record,
            idempotent_replay: false,
        })
    }

    pub fn read_test_messages(
        &self,
        caller: &AuthenticatedCaller,
        channel: Option<&str>,
        after_sequence: Option<i64>,
        limit: usize,
    ) -> Result<Vec<TestMessageRecord>, BoardStoreError> {
        if !caller.has_scope(kammi_link_core::SCOPE_BOARD_READ) {
            self.record_audit(
                "l0_read_denied",
                caller,
                false,
                "missing scope 'board:read'",
            )?;
            return Err(BoardStoreError::Forbidden(
                "capability denied: caller lacks 'board:read' scope".into(),
            ));
        }
        let clamped_limit = limit.clamp(1, 100) as i64;
        let after_seq = after_sequence.unwrap_or(0);
        let chan = channel.map(str::trim).filter(|s| !s.is_empty());

        let conn = self.conn.lock().unwrap();
        let mut out = Vec::new();
        if let Some(ch) = chan {
            let mut stmt = conn.prepare(
                "SELECT sequence, message_id, sender_connection_id, sender_agent_id, sender_role, sender_provider, recipient_agent_id, channel, body, idempotency_key, content_sha256, receipt_sha256, created_at_utc
                 FROM l0_messages WHERE channel = ?1 AND sequence > ?2 ORDER BY sequence ASC LIMIT ?3",
            )?;
            let rows = stmt.query_map(params![ch, after_seq, clamped_limit], row_to_message)?;
            for r in rows {
                out.push(r?);
            }
        } else {
            let mut stmt = conn.prepare(
                "SELECT sequence, message_id, sender_connection_id, sender_agent_id, sender_role, sender_provider, recipient_agent_id, channel, body, idempotency_key, content_sha256, receipt_sha256, created_at_utc
                 FROM l0_messages WHERE sequence > ?1 ORDER BY sequence ASC LIMIT ?2",
            )?;
            let rows = stmt.query_map(params![after_seq, clamped_limit], row_to_message)?;
            for r in rows {
                out.push(r?);
            }
        }
        drop(conn);
        self.record_audit(
            "l0_read_ok",
            caller,
            true,
            &format!("returned={}", out.len()),
        )?;
        Ok(out)
    }

    pub fn message_count(&self) -> Result<i64, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        let count: i64 = conn.query_row("SELECT COUNT(*) FROM l0_messages", [], |r| r.get(0))?;
        Ok(count)
    }

    pub fn latest_sequence(&self) -> Result<i64, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        let seq: i64 = conn.query_row(
            "SELECT COALESCE(MAX(sequence), 0) FROM l0_messages",
            [],
            |r| r.get(0),
        )?;
        Ok(seq)
    }

    pub fn export_all_messages(&self) -> Result<Vec<TestMessageRecord>, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT sequence, message_id, sender_connection_id, sender_agent_id, sender_role, sender_provider, recipient_agent_id, channel, body, idempotency_key, content_sha256, receipt_sha256, created_at_utc
             FROM l0_messages ORDER BY sequence ASC",
        )?;
        let rows = stmt.query_map([], row_to_message)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }

    pub fn record_audit(
        &self,
        event_kind: &str,
        caller: &AuthenticatedCaller,
        allowed: bool,
        detail: &str,
    ) -> Result<AuditReceiptRecord, BoardStoreError> {
        let receipt_id = format!("rcpt_{}", Uuid::new_v4().simple());
        let now_utc = Utc::now().to_rfc3339();
        let receipt_sha256 = sha256_hex(
            format!(
                "kammi-link-audit|{}|{}|{}|{}|{}|{}",
                receipt_id, event_kind, caller.connection_id, caller.agent_id, allowed, now_utc
            )
            .as_bytes(),
        );
        let conn = self.conn.lock().unwrap();
        conn.execute(
            "INSERT INTO audit_receipts (receipt_id, event_kind, connection_id, agent_id, provider, allowed, detail, receipt_sha256, created_at_utc)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            params![
                receipt_id,
                event_kind,
                caller.connection_id,
                caller.agent_id,
                caller.provider.as_str(),
                if allowed { 1 } else { 0 },
                detail,
                receipt_sha256,
                now_utc,
            ],
        )?;
        Ok(AuditReceiptRecord {
            receipt_id,
            event_kind: event_kind.into(),
            connection_id: caller.connection_id.clone(),
            agent_id: caller.agent_id.clone(),
            provider: caller.provider,
            allowed,
            detail: detail.into(),
            receipt_sha256,
            created_at_utc: now_utc,
        })
    }

    pub fn list_audit_receipts(
        &self,
        limit: usize,
    ) -> Result<Vec<AuditReceiptRecord>, BoardStoreError> {
        let conn = self.conn.lock().unwrap();
        let mut stmt = conn.prepare(
            "SELECT receipt_id, event_kind, connection_id, agent_id, provider, allowed, detail, receipt_sha256, created_at_utc
             FROM audit_receipts ORDER BY rowid DESC LIMIT ?1",
        )?;
        let rows = stmt.query_map(params![limit.clamp(1, 200) as i64], |r| {
            let prov_s: String = r.get(4)?;
            let allowed_i: i64 = r.get(5)?;
            Ok(AuditReceiptRecord {
                receipt_id: r.get(0)?,
                event_kind: r.get(1)?,
                connection_id: r.get(2)?,
                agent_id: r.get(3)?,
                provider: ProviderSurface::parse(&prov_s).unwrap_or(ProviderSurface::LoopbackTest),
                allowed: allowed_i != 0,
                detail: r.get(6)?,
                receipt_sha256: r.get(7)?,
                created_at_utc: r.get(8)?,
            })
        })?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r?);
        }
        Ok(out)
    }
}

fn row_to_message(row: &rusqlite::Row<'_>) -> rusqlite::Result<TestMessageRecord> {
    let role_s: String = row.get(4)?;
    let prov_s: String = row.get(5)?;
    Ok(TestMessageRecord {
        sequence: row.get(0)?,
        message_id: row.get(1)?,
        sender_connection_id: row.get(2)?,
        sender_agent_id: row.get(3)?,
        sender_role: AgentRole::parse(&role_s).unwrap_or(AgentRole::ReaderProbe),
        sender_provider: ProviderSurface::parse(&prov_s).unwrap_or(ProviderSurface::LoopbackTest),
        recipient_agent_id: row.get(6)?,
        channel: row.get(7)?,
        body: row.get(8)?,
        idempotency_key: row.get(9)?,
        content_sha256: row.get(10)?,
        receipt_sha256: row.get(11)?,
        created_at_utc: row.get(12)?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::engine::general_purpose::URL_SAFE_NO_PAD;
    use base64::Engine;
    use sha2::{Digest, Sha256};

    #[test]
    fn oauth_never_grants_local_only_library_admin_scope() {
        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();
        store
            .upsert_agent(&AgentProfile {
                agent_id: "kammi_library_admin".into(),
                display_name: "admin".into(),
                role: AgentRole::Owner,
                provider: ProviderSurface::OwnerControl,
                allowed_scopes: vec!["library:admin".into()],
                model_identity: "test".into(),
                disabled: false,
            })
            .unwrap();
        // the bootstrap path may still mint the local token
        store
            .upsert_scoped_token(
                "conn_local_library_admin",
                "tok_admin_local",
                "kammi_library_admin",
                &["library:admin".into()],
                "http",
            )
            .unwrap();
        let (client, _) = store
            .register_oauth_client("Probe", &["https://probe.example/cb".into()], Some("none"))
            .unwrap();
        let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(b"verifier-verifier-verifier-verifier-1234567"));
        for requested in ["library:admin", "", "library:admin board:read"] {
            let err = store
                .issue_authorization_code(
                    &client.client_id,
                    "https://probe.example/cb",
                    &challenge,
                    "S256",
                    requested,
                    "kammi_library_admin",
                )
                .unwrap_err();
            assert!(matches!(err, BoardStoreError::Forbidden(_)), "requested={requested:?}");
        }
    }

    #[test]
    fn oauth_dcr_pkce_s256_and_dedup_roundtrip() {
        let store = BoardStore::open_in_memory().unwrap();
        store.seed_default_l0_agents().unwrap();

        let (client, _) = store
            .register_oauth_client(
                "Gemini Test App",
                &["https://gemini.google.com/callback".into()],
                Some("none"),
            )
            .unwrap();
        let verifier = "v1_super_secret_pkce_verifier_string_with_enough_entropy_123456";
        let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
        let code = store
            .issue_authorization_code(
                &client.client_id,
                "https://gemini.google.com/callback",
                &challenge,
                "S256",
                "board:read board:write",
                "scientist_2_gemini",
            )
            .unwrap();

        let pair = store
            .exchange_authorization_code(
                &code,
                &client.client_id,
                None,
                "https://gemini.google.com/callback",
                verifier,
            )
            .unwrap();
        // Single-use code replay must fail
        assert!(store
            .exchange_authorization_code(
                &code,
                &client.client_id,
                None,
                "https://gemini.google.com/callback",
                verifier,
            )
            .is_err());

        let caller = store.authenticate_bearer(&pair.access_token).unwrap();
        assert_eq!(caller.agent_id, "scientist_2_gemini");

        // Spoofed sender_agent_id must fail
        let spoof = store.post_test_message(
            &caller,
            PostTestMessageInput {
                body: "hello".into(),
                recipient_agent_id: None,
                channel: None,
                idempotency_key: None,
                sender_agent_id: Some("scientist_1_chatgpt".into()),
            },
        );
        assert!(spoof.is_err());

        // Idempotent post + content dedup
        let r1 = store
            .post_test_message(
                &caller,
                PostTestMessageInput {
                    body: "Gemini L0 ping".into(),
                    recipient_agent_id: Some("scientist_1_chatgpt".into()),
                    channel: Some("l0-smoke".into()),
                    idempotency_key: Some("k1".into()),
                    sender_agent_id: None,
                },
            )
            .unwrap();
        assert!(!r1.idempotent_replay);

        let r2 = store
            .post_test_message(
                &caller,
                PostTestMessageInput {
                    body: "Gemini L0 ping".into(),
                    recipient_agent_id: Some("scientist_1_chatgpt".into()),
                    channel: Some("l0-smoke".into()),
                    idempotency_key: Some("k1".into()),
                    sender_agent_id: None,
                },
            )
            .unwrap();
        assert!(r2.idempotent_replay);
        assert_eq!(r1.message.message_id, r2.message.message_id);
    }
}
