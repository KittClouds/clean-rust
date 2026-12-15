use std::{
    fs::File,
    io::Read,
    path::Path,
    time::{SystemTime, UNIX_EPOCH},
};

use anyhow::{Context, Result};
use serde::Serialize;
use sha2::{Digest, Sha256};

#[derive(Clone, Debug, Serialize)]
pub struct ToolEvent {
    pub tool: String,
    pub argument_sha256: String,
    pub result_sha256: Option<String>,
    pub result_bytes: usize,
    pub model_context_bytes: usize,
    pub transport_retries: u32,
    pub elapsed_ms: u128,
    pub status: String,
    pub failure_code: Option<String>,
}

#[derive(Clone, Debug, Serialize)]
pub struct RunReceipt {
    pub schema: &'static str,
    pub run_id: String,
    pub started_unix_ms: u128,
    pub question_sha256: String,
    pub strategy: String,
    pub search_result_compaction: bool,
    pub evidence_guard_enabled: bool,
    pub evidence_guard_retries: u32,
    pub context_budget_enabled: bool,
    pub retry_read_transport_enabled: bool,
    pub strict_evidence_handles_enabled: bool,
    pub strict_handle_blocks: u32,
    pub typed_evidence_handles_enabled: bool,
    pub finalize_on_step_limit_enabled: bool,
    pub transport_retries_total: u32,
    pub archived_tool_messages: u32,
    pub max_prompt_tokens_per_call: u64,
    pub failure_code: Option<String>,
    pub model_failure_code: Option<String>,
    pub last_model_finish_reason: Option<String>,
    pub model_id: String,
    pub model_sha256: String,
    pub system_prompt_sha256: String,
    pub runtime_version: String,
    pub runtime_exe_sha256: String,
    pub runtime_pid: Option<u32>,
    pub cpu_threads: usize,
    pub gpu_layers: usize,
    pub max_steps: usize,
    pub llama_context_tokens: u32,
    pub max_completion_tokens: u32,
    pub model_calls: u32,
    pub prompt_tokens: u64,
    pub completion_tokens: u64,
    pub model_elapsed_ms: u128,
    pub generation_tokens_per_second: f64,
    pub mcp_endpoint: String,
    pub mcp_agent_id: String,
    pub mcp_connection_id: String,
    pub mcp_scopes: Vec<String>,
    pub mcp_tool_names: Vec<String>,
    pub model_peak_working_set_bytes: Option<u64>,
    pub tool_events: Vec<ToolEvent>,
    pub evidence_handles: Vec<(String, String)>,
    pub final_answer_sha256: Option<String>,
    pub total_elapsed_ms: u128,
    pub status: String,
}

impl RunReceipt {
    pub fn now_ms() -> u128 {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_millis()
    }

    pub fn new(
        question: &str,
        strategy: &str,
        model_sha256: String,
        runtime_version: String,
        runtime_exe_sha256: String,
        cpu_threads: usize,
        max_steps: usize,
    ) -> Self {
        let now = Self::now_ms();
        Self {
            schema: "lamplight-run-metadata-v12",
            run_id: format!("lamp-{now}-{}", std::process::id()),
            started_unix_ms: now,
            question_sha256: sha256_bytes(question.as_bytes()),
            strategy: strategy.to_owned(),
            search_result_compaction: false,
            evidence_guard_enabled: false,
            evidence_guard_retries: 0,
            context_budget_enabled: false,
            retry_read_transport_enabled: false,
            strict_evidence_handles_enabled: false,
            strict_handle_blocks: 0,
            typed_evidence_handles_enabled: false,
            finalize_on_step_limit_enabled: false,
            transport_retries_total: 0,
            archived_tool_messages: 0,
            max_prompt_tokens_per_call: 0,
            failure_code: None,
            model_failure_code: None,
            last_model_finish_reason: None,
            model_id: "LiquidAI/LFM3-1.7B-Q4_K_M".to_owned(),
            model_sha256,
            system_prompt_sha256: String::new(),
            runtime_version,
            runtime_exe_sha256,
            runtime_pid: None,
            cpu_threads,
            gpu_layers: 0,
            max_steps,
            llama_context_tokens: 8192,
            max_completion_tokens: 384,
            model_calls: 0,
            prompt_tokens: 0,
            completion_tokens: 0,
            model_elapsed_ms: 0,
            generation_tokens_per_second: 0.0,
            mcp_endpoint: String::new(),
            mcp_agent_id: String::new(),
            mcp_connection_id: String::new(),
            mcp_scopes: Vec::new(),
            mcp_tool_names: Vec::new(),
            model_peak_working_set_bytes: None,
            tool_events: Vec::new(),
            evidence_handles: Vec::new(),
            final_answer_sha256: None,
            total_elapsed_ms: 0,
            status: "in_progress".to_owned(),
        }
    }
}

pub fn sha256_bytes(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}

pub fn sha256_file(path: &Path) -> Result<String> {
    let mut file = File::open(path).with_context(|| format!("open {}", path.display()))?;
    let mut hasher = Sha256::new();
    // Keep streaming I/O off the small Windows main-thread stack.
    let mut buffer = [0u8; 64 * 1024];
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        hasher.update(&buffer[..n]);
    }
    Ok(format!("{:x}", hasher.finalize()))
}

pub fn save_metadata_only(dir: &Path, receipt: &RunReceipt) -> Result<std::path::PathBuf> {
    std::fs::create_dir_all(dir)
        .with_context(|| format!("create receipt dir {}", dir.display()))?;
    let path = dir.join(format!("{}.json", receipt.run_id));
    let tmp = dir.join(format!("{}.json.tmp", receipt.run_id));
    let bytes = serde_json::to_vec_pretty(receipt)?;
    std::fs::write(&tmp, bytes)?;
    std::fs::rename(&tmp, &path).context("atomically publish metadata-only receipt")?;
    Ok(path)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn query_is_hashed_and_never_present_as_a_receipt_field() {
        let receipt = RunReceipt::new(
            "private question text",
            "agent",
            "model".into(),
            "runtime".into(),
            "exe".into(),
            6,
            8,
        );
        assert_eq!(
            receipt.question_sha256,
            sha256_bytes(b"private question text")
        );
        let encoded = serde_json::to_string(&receipt).unwrap();
        assert!(!encoded.contains("private question text"));
    }
}
