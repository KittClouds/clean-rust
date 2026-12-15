use std::collections::HashSet;
use std::fs;
use std::path::Path;

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

pub const ACCESS_POLICY_REVISION: &str = "fob01-b1-access-policy-v1";
pub const MAX_STRUCTURED_SUMMARY_BYTES: usize = 4096;
pub const MAX_NARRATIVE_BYTES: usize = 120_000;

pub const BLOCKED_FILENAMES: &[&str] = &[
    "cargo.lock",
    "package-lock.json",
    "pnpm-lock.yaml",
    "yarn.lock",
    "tokens.json",
    "auth.json",
    "owner-hello-public.json",
    "settings.dpapi",
];

pub const BLOCKED_SECURITY_PATH_TOKENS: &[&str] = &[
    "secrets",
    "secret",
    "credential",
    "password",
    "private_key",
    "private-key",
    "id_rsa",
    "keystore",
    "cookies",
    ".dpapi",
    ".pem",
    ".key",
    ".env",
    "owner-hello",
    "tokens.json",
    "custody.token",
    "scorer.token",
    "worker.token",
    "reader.token",
    "antigravity.token",
    "owner_authorize",
    ".kammi-dev",
    "programdata/kammiv3",
    "programdata\\kammiv3",
    "d:/kammi-preservation",
    "d:\\kammi-preservation",
    "custody",
];

pub const PROTECTED_EVAL_PATH_TOKENS: &[&str] = &[
    "sealed",
    "confirmatory",
    "holdout",
    "stage-b",
    "stage_b",
    "stageb",
    "r3-",
    "r3_",
    "r3-selectivity",
    "synthetic-sealed-panel",
    "custody-v01",
    "custody-v02",
    "custody_v01",
    "custody_v02",
    "phase1-5-custody",
    "custody-cutover",
    "128-jev",
    "blind-key",
    "blind_key",
    "unblind",
    "protected-label",
    "protected_label",
    "frozen_judgment",
    "frozen-judgment",
    "protected-replay",
    "rev_c/cache/",
    "/input/raw/",
    "/fresh_run/",
    "/vendor/",
];

pub const NON_RESEARCH_DOC_PREFIXES: &[&str] = &[
    "reborn",
    "mother",
    "endrun",
    "midrun",
    "laterun",
    "shortrun",
    "results2",
    "overgear",
    "viewpoint",
    "tree logs",
    "volumeprofile",
    "gldr-",
    "timegraph",
    "trend",
    "sweep",
    "orderblock",
    "statetree",
    "luxalgo",
    "wpivots",
    "artemis_",
    "knn_",
    "machine_learning_",
    "observer-agent",
];

#[derive(Clone, Copy, Debug, Eq, PartialEq, Ord, PartialOrd, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum EligibilityCategory {
    AuthorizedNarrative,
    AuthorizedStructuredSummary,
    ExclSecurityAndAuthority,
    ExclProtectedAndConsumedEval,
    ExclSemanticContentIneligible,
    ExclUnsupportedFormatTelemetry,
    ExclExactDuplicateAlias,
}

impl EligibilityCategory {
    pub fn is_included(self) -> bool {
        matches!(
            self,
            Self::AuthorizedNarrative | Self::AuthorizedStructuredSummary
        )
    }

    pub fn bucket_label(self) -> &'static str {
        match self {
            Self::AuthorizedNarrative => "authorized_narrative",
            Self::AuthorizedStructuredSummary => "authorized_structured_summary",
            Self::ExclSecurityAndAuthority => "1_security_and_authority",
            Self::ExclProtectedAndConsumedEval => "2_protected_and_consumed_evaluation",
            Self::ExclSemanticContentIneligible => "3_semantic_content_ineligible",
            Self::ExclUnsupportedFormatTelemetry => "4_unsupported_format_and_telemetry",
            Self::ExclExactDuplicateAlias => "5_exact_duplicate_alias",
        }
    }
}

#[derive(Clone, Debug, Default, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct RevocationList {
    #[serde(default)]
    pub policy_revision: String,
    #[serde(default)]
    pub revoked_artifact_ids: HashSet<String>,
    #[serde(default)]
    pub revoked_sha256s: HashSet<String>,
    #[serde(default)]
    pub revoked_path_substrings: Vec<String>,
}

impl RevocationList {
    pub fn load_or_empty(path: &Path) -> Result<Self> {
        let meta = match fs::metadata(path) {
            Ok(m) => m,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                return Ok(Self {
                    policy_revision: ACCESS_POLICY_REVISION.to_string(),
                    ..Self::default()
                });
            }
            Err(e) => {
                anyhow::bail!("revocation policy '{}' inaccessible: {e}", path.display());
            }
        };
        if !meta.is_file() {
            anyhow::bail!("revocation policy '{}' is not a regular file", path.display());
        }
        let raw = fs::read(path).with_context(|| format!("read {}", path.display()))?;
        let trimmed = raw.strip_prefix(&[0xEF, 0xBB, 0xBF]).unwrap_or(&raw);
        let text = std::str::from_utf8(trimmed)
            .with_context(|| format!("revocation policy '{}' is not valid UTF-8", path.display()))?;
        if text.trim().is_empty() {
            anyhow::bail!("revocation policy '{}' is empty or truncated", path.display());
        }
        let val: serde_json::Value = serde_json::from_str(text)
            .with_context(|| format!("parse revocations {}", path.display()))?;
        let obj = val.as_object().ok_or_else(|| {
            anyhow::anyhow!("revocation policy '{}' must be a JSON object", path.display())
        })?;
        let has_known_key = [
            "policy_revision",
            "revoked_artifact_ids",
            "revoked_sha256s",
            "revoked_path_substrings",
        ]
        .iter()
        .any(|k| obj.contains_key(*k));
        if !has_known_key {
            anyhow::bail!(
                "revocation policy '{}' contains no recognized policy fields",
                path.display()
            );
        }
        let mut parsed: Self = serde_json::from_value(val)
            .with_context(|| format!("validate revocation schema {}", path.display()))?;
        if parsed.policy_revision.is_empty() {
            parsed.policy_revision = ACCESS_POLICY_REVISION.to_string();
        }
        Ok(parsed)
    }

    pub fn save_atomic(&self, path: &Path) -> Result<()> {
        if let Some(parent) = path.parent() {
            fs::create_dir_all(parent)?;
        }
        let tmp = path.with_extension(format!("json.tmp.{}", std::process::id()));
        let bytes = serde_json::to_vec_pretty(self)?;
        fs::write(&tmp, bytes)?;
        if path.exists() {
            fs::remove_file(path)?;
        }
        fs::rename(&tmp, path)?;
        Ok(())
    }

    pub fn check_revoked(
        &self,
        artifact_id: Option<&str>,
        sha256: &str,
        source_uri: &str,
    ) -> Option<&'static str> {
        if let Some(aid) = artifact_id {
            if self.revoked_artifact_ids.contains(aid) {
                return Some("revoked_artifact_id");
            }
        }
        let sha_low = sha256.trim().to_ascii_lowercase();
        if !sha_low.is_empty() && self.revoked_sha256s.contains(&sha_low) {
            return Some("revoked_sha256");
        }
        let uri_low = source_uri.replace('\\', "/").to_ascii_lowercase();
        for pat in &self.revoked_path_substrings {
            let p = pat.trim().replace('\\', "/").to_ascii_lowercase();
            if !p.is_empty() && uri_low.contains(&p) {
                return Some("revoked_path_substring");
            }
        }
        None
    }
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct AccessPolicy {
    pub policy_revision: String,
    pub exclude_self_experiment: bool,
}

impl Default for AccessPolicy {
    fn default() -> Self {
        Self {
            policy_revision: ACCESS_POLICY_REVISION.to_string(),
            exclude_self_experiment: true,
        }
    }
}

pub fn check_content_secrets(text: &str) -> Option<&'static str> {
    if text.contains("-----BEGIN PRIVATE KEY-----")
        || text.contains("-----BEGIN RSA PRIVATE KEY-----")
        || text.contains("-----BEGIN EC PRIVATE KEY-----")
    {
        return Some("pem_private_key_header");
    }
    if text.contains("Authorization: Bearer ") {
        for line in text.lines() {
            if let Some(idx) = line.find("Authorization: Bearer ") {
                let tail = line[idx + "Authorization: Bearer ".len()..].trim();
                let tok = tail.split_whitespace().next().unwrap_or("");
                if tok.len() >= 24
                    && !tok.starts_with('<')
                    && !tok.starts_with("${")
                    && tok.chars().all(|c| c.is_ascii_alphanumeric() || matches!(c, '_' | '-' | '.'))
                {
                    return Some("literal_bearer_token");
                }
            }
        }
    }
    for prefix in ["sk-live-", "ghp_", "AIzaSy", "xoxb-", "kammi_secret_"] {
        if text.contains(prefix) {
            return Some("literal_api_secret_prefix");
        }
    }
    None
}

fn is_doc_about_custody_architecture(rel_low: &str) -> bool {
    rel_low.contains("zero-elevation-custody")
        || rel_low.contains("custody-intake")
        || rel_low.contains("custody-vocabulary")
        || rel_low.contains("live-custody-disposition")
        || rel_low.contains("owner-closeout")
}

fn has_consumed_eval_campaign_or_path(cl: &str, rl: &str) -> bool {
    if cl.starts_with("e012")
        || cl.starts_with("ff-")
        || cl.starts_with("fas-")
        || cl.starts_with("jev-")
        || cl.starts_with("wtns")
    {
        return true;
    }
    for tok in [
        "e012",
        "ff-",
        "fas-",
        "jev-",
        "wtns-004",
        "wtns-005",
        "wtns-006",
        "wtns-007",
        "wtns-008",
        "wtns004",
        "wtns005",
        "wtns006",
        "wtns007",
        "wtns008",
        "flight-01",
        "flight01",
        "beir",
    ] {
        if rl.contains(&format!("/{tok}"))
            || rl.starts_with(tok)
            || cl == tok
            || cl.ends_with(&format!("-{tok}"))
        {
            return true;
        }
    }
    if cl.contains("phoenix-wild-")
        && (rl.contains("artifacts/")
            || rl.contains("queries")
            || rl.contains("qrel")
            || rl.contains("panel"))
    {
        return true;
    }
    PROTECTED_EVAL_PATH_TOKENS.iter().any(|t| rl.contains(t))
}

impl AccessPolicy {
    pub fn classify_library_row(
        &self,
        root_label: &str,
        rel_path: &str,
        abs_path: &str,
        campaign: &str,
        ext: &str,
        byte_len: usize,
        exposure_status: &str,
        repo_root: &Path,
        revocations: &RevocationList,
        artifact_id: &str,
        sha256: &str,
    ) -> (EligibilityCategory, String) {
        let rl = rel_path.replace('\\', "/").to_ascii_lowercase();
        let al = abs_path.replace('\\', "/").to_ascii_lowercase();
        let cl = campaign.trim().to_ascii_lowercase();
        let el = ext.trim().trim_start_matches('.').to_ascii_lowercase();
        let bn = Path::new(&rl)
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or("")
            .to_ascii_lowercase();

        // 1. Security, authority, outside-repo, or dynamic revocation
        if let Some(reason) = revocations.check_revoked(Some(artifact_id), sha256, &rl) {
            return (
                EligibilityCategory::ExclSecurityAndAuthority,
                format!("Dynamically revoked: {reason}"),
            );
        }
        if exposure_status != "DEV_OPEN" {
            return (
                EligibilityCategory::ExclSecurityAndAuthority,
                format!("Non-open exposure_status={exposure_status}"),
            );
        }
        if BLOCKED_FILENAMES.contains(&bn.as_str()) {
            return (
                EligibilityCategory::ExclSecurityAndAuthority,
                format!("Blocked credential/lock filename '{bn}'"),
            );
        }
        let sec_hit = BLOCKED_SECURITY_PATH_TOKENS
            .iter()
            .any(|tok| rl.contains(tok) || al.contains(tok));
        if sec_hit && !is_doc_about_custody_architecture(&rl) {
            return (
                EligibilityCategory::ExclSecurityAndAuthority,
                "Security, credential, preservation, or custody path excluded.".into(),
            );
        }
        let abs_clean = abs_path.strip_prefix(r"\\?\").unwrap_or(abs_path);
        let inside_repo = Path::new(abs_clean)
            .canonicalize()
            .ok()
            .and_then(|p| repo_root.canonicalize().ok().map(|r| p.starts_with(r)))
            .unwrap_or(false);
        if !inside_repo {
            return (
                EligibilityCategory::ExclSecurityAndAuthority,
                "Artifact resolved outside authorized clean-rust repository root.".into(),
            );
        }

        // 2. Protected & consumed evaluation exclusions
        if has_consumed_eval_campaign_or_path(&cl, &rl) {
            return (
                EligibilityCategory::ExclProtectedAndConsumedEval,
                "Consumed or protected evaluation partition (BEIR, WILD, Flight-01, E012, FF, FAS, JEV, WTNS, Stage-B, R3, holdout, sealed).".into(),
            );
        }
        if rl.contains("phoenix-hybrid-01/queries/")
            || rl.contains("phoenix-hybrid-01/corpus/")
            || rl.contains("phoenix-hybrid-01/indexes/")
        {
            return (
                EligibilityCategory::ExclProtectedAndConsumedEval,
                "H1 dev/confirmatory queries, raw corpus snapshots, and index binaries excluded.".into(),
            );
        }
        if self.exclude_self_experiment
            && (cl == "phoenix-hybrid-01"
                || rl.contains("phoenix-hybrid-01/")
                || rl.starts_with("fob-01/")
                || rl.contains("fob_01_kammi_hybrid_runtime_proposal"))
        {
            return (
                EligibilityCategory::ExclProtectedAndConsumedEval,
                "Avoid circular self-ingestion of phoenix-hybrid-01 / fob-01 reports.".into(),
            );
        }

        // 4. Unsupported formats and telemetry triage (checked before structured/prose size triage)
        if !matches!(el.as_str(), "md" | "txt" | "json" | "toml" | "yaml" | "yml") {
            return (
                EligibilityCategory::ExclUnsupportedFormatTelemetry,
                format!("Extension .{el} excluded from semantic index (remains available in raw FTS5 if allowed)."),
            );
        }
        if matches!(
            cl.as_str(),
            "drosophila-heresy" | "fly-reach-03" | "fly-drop-00" | "fly-pheno-00"
        ) || rl.contains("/.deps/")
            || rl.contains("/trials/")
            || rl.contains("/shards/")
            || rl.contains("/raw/")
            || rl.contains("/events/")
            || rl.contains("/telemetry/")
            || rl.contains("/cache/")
        {
            return (
                EligibilityCategory::ExclUnsupportedFormatTelemetry,
                "Raw telemetry/shard/cache stream excluded from semantic index (available via Library FTS5).".into(),
            );
        }

        // 3. Semantic-index content eligibility triage
        if root_label == "docs"
            && (NON_RESEARCH_DOC_PREFIXES.iter().any(|p| bn.starts_with(p))
                || rl.contains("a story/")
                || bn.contains("jev-")
                || bn.contains("e012-"))
        {
            return (
                EligibilityCategory::ExclSemanticContentIneligible,
                "Non-research fiction/trading note/sealed-ref doc in docs/.".into(),
            );
        }
        if bn.starts_with("train-log") || bn == "cargo.toml" || bn.contains("checkpoint-hashes") {
            return (
                EligibilityCategory::ExclSemanticContentIneligible,
                "Boilerplate Cargo.toml, hash dump, or raw train-log excluded.".into(),
            );
        }
        if matches!(el.as_str(), "json" | "toml" | "yaml" | "yml") {
            if byte_len > MAX_STRUCTURED_SUMMARY_BYTES {
                return (
                    EligibilityCategory::ExclSemanticContentIneligible,
                    format!("Structured file {byte_len} B > {MAX_STRUCTURED_SUMMARY_BYTES} B limit."),
                );
            }
            if !["disposition", "closeout", "receipt", "summary", "contract", "context", "addendum"]
                .iter()
                .any(|k| bn.contains(k))
            {
                return (
                    EligibilityCategory::ExclSemanticContentIneligible,
                    "Structured file not matching summary/disposition/contract allowlist.".into(),
                );
            }
            return (
                EligibilityCategory::AuthorizedStructuredSummary,
                "Tier 2 curated summary/disposition/contract manifest.".into(),
            );
        }
        if byte_len > MAX_NARRATIVE_BYTES {
            return (
                EligibilityCategory::ExclSemanticContentIneligible,
                format!("Narrative file {byte_len} B > {MAX_NARRATIVE_BYTES} B limit."),
            );
        }

        (
            EligibilityCategory::AuthorizedNarrative,
            "Tier 1 narrative research/architecture markdown or text.".into(),
        )
    }

    /// Revalidate read-time eligibility before evidence leaves the runtime.
    pub fn revalidate_at_read(
        &self,
        revocations: &RevocationList,
        artifact_id: Option<&str>,
        sha256: &str,
        source_uri: &str,
        exposure_status: &str,
        namespace: &str,
        text: &str,
    ) -> std::result::Result<(), String> {
        if let Some(reason) = revocations.check_revoked(artifact_id, sha256, source_uri) {
            return Err(format!("revocation:{reason}"));
        }
        if exposure_status != "DEV_OPEN" {
            return Err(format!("exposure_status:{exposure_status}"));
        }
        let ns_low = namespace.trim().to_ascii_lowercase();
        if ns_low == "custody" || ns_low.starts_with("custody:") || ns_low == "phoenix" {
            return Err(format!("forbidden_namespace:{namespace}"));
        }
        let rl = source_uri.replace('\\', "/").to_ascii_lowercase();
        let sec_hit = BLOCKED_SECURITY_PATH_TOKENS
            .iter()
            .any(|tok| rl.contains(tok));
        if sec_hit && !is_doc_about_custody_architecture(&rl) {
            return Err("blocked_security_path".into());
        }
        if PROTECTED_EVAL_PATH_TOKENS.iter().any(|t| rl.contains(t)) {
            return Err("blocked_protected_eval_path".into());
        }
        if let Some(secret_kind) = check_content_secrets(text) {
            return Err(format!("content_secret:{secret_kind}"));
        }
        Ok(())
    }
}
