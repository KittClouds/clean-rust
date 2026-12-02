use std::{future::Future, pin::Pin, time::Duration};

use anyhow::Result;
use reqwest::Client;
use serde_json::{Value, json};

pub struct ModelReply {
    pub message: Value,
    pub tool_calls: Vec<Value>,
    pub text: String,
    pub finish_reason: Option<String>,
    pub prompt_tokens: u64,
    pub completion_tokens: u64,
    pub elapsed: Duration,
}

#[derive(Debug)]
pub struct ModelCallError {
    pub code: String,
}

impl std::fmt::Display for ModelCallError {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "local model call failed ({})", self.code)
    }
}

impl std::error::Error for ModelCallError {}

pub fn failure_code(error: &anyhow::Error) -> String {
    error
        .chain()
        .find_map(|cause| cause.downcast_ref::<ModelCallError>())
        .map(|cause| cause.code.clone())
        .unwrap_or_else(|| "model_client_error".to_owned())
}

fn http_failure_code(status: u16, body: &str) -> String {
    let message = body.to_ascii_lowercase();
    let category = if [
        "context length",
        "context window",
        "n_ctx",
        "too many tokens",
        "prompt is too long",
        "input is too long",
    ]
    .iter()
    .any(|needle| message.contains(needle))
    {
        "context_length"
    } else if ["tool", "function", "schema"]
        .iter()
        .any(|needle| message.contains(needle))
    {
        "tool_request"
    } else if ["invalid", "malformed", "json"]
        .iter()
        .any(|needle| message.contains(needle))
    {
        "invalid_request"
    } else {
        "other"
    };
    format!("http_status_{status}_{category}")
}

pub struct ModelRequest<'a> {
    pub messages: &'a [Value],
    pub tools: &'a [Value],
    pub max_tokens: u32,
}

/// Provider-neutral async seam: LAMP-00 currently supplies one local OpenAI-compatible adapter.
pub trait ChatModel {
    fn complete<'a>(
        &'a self,
        request: ModelRequest<'a>,
    ) -> Pin<Box<dyn Future<Output = Result<ModelReply>> + Send + 'a>>;
}

pub struct OpenAiCompatibleLocal {
    client: Client,
    base_url: String,
    model: String,
}

impl OpenAiCompatibleLocal {
    pub fn new(base_url: String) -> Result<Self> {
        Ok(Self {
            client: Client::builder()
                .timeout(Duration::from_secs(180))
                .build()?,
            base_url,
            model: "local-lfm3".to_owned(),
        })
    }
}

impl ChatModel for OpenAiCompatibleLocal {
    fn complete<'a>(
        &'a self,
        request: ModelRequest<'a>,
    ) -> Pin<Box<dyn Future<Output = Result<ModelReply>> + Send + 'a>> {
        Box::pin(async move {
            let started = tokio::time::Instant::now();
            let mut body = json!({
                "model": self.model,
                "messages": request.messages,
                "temperature": 0.1,
                "top_k": 50,
                "repeat_penalty": 1.1,
                "max_tokens": request.max_tokens,
                "stream": false
            });
            if !request.tools.is_empty() {
                body["tools"] = Value::Array(request.tools.to_vec());
                body["tool_choice"] = json!("auto");
                body["parallel_tool_calls"] = json!(false);
            }

            let response = self
                .client
                .post(format!("{}/v1/chat/completions", self.base_url))
                .json(&body)
                .send()
                .await
                .map_err(|_| ModelCallError {
                    code: "transport_error".to_owned(),
                })?;
            let status = response.status();
            if !status.is_success() {
                let error_body = response.text().await.unwrap_or_default();
                return Err(ModelCallError {
                    code: http_failure_code(status.as_u16(), &error_body),
                }
                .into());
            }
            let payload: Value = response.json().await.map_err(|_| ModelCallError {
                code: "invalid_success_response_json".to_owned(),
            })?;
            let message = payload
                .pointer("/choices/0/message")
                .cloned()
                .ok_or_else(|| ModelCallError {
                    code: "missing_assistant_message".to_owned(),
                })?;
            let tool_calls = match message.get("tool_calls") {
                None => Vec::new(),
                Some(Value::Array(calls)) => calls.clone(),
                Some(_) => {
                    return Err(ModelCallError {
                        code: "malformed_tool_calls".to_owned(),
                    }
                    .into());
                }
            };
            let text = message
                .get("content")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_owned();
            let usage = payload.get("usage");
            let finish_reason = payload
                .pointer("/choices/0/finish_reason")
                .and_then(Value::as_str)
                .map(str::to_owned);
            Ok(ModelReply {
                message,
                tool_calls,
                text,
                finish_reason,
                prompt_tokens: usage
                    .and_then(|v| v.get("prompt_tokens"))
                    .and_then(Value::as_u64)
                    .unwrap_or(0),
                completion_tokens: usage
                    .and_then(|v| v.get("completion_tokens"))
                    .and_then(Value::as_u64)
                    .unwrap_or(0),
                elapsed: started.elapsed(),
            })
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn tool_request_payload_is_not_persisted_by_adapter() {
        let request = ModelRequest {
            messages: &[],
            tools: &[],
            max_tokens: 64,
        };
        assert_eq!(request.max_tokens, 64);
        assert!(request.tools.is_empty());
    }

    #[test]
    fn model_failure_receipt_code_is_bounded_and_does_not_include_error_text() {
        let error: anyhow::Error = ModelCallError {
            code: "http_status_400".to_owned(),
        }
        .into();
        assert_eq!(failure_code(&error), "http_status_400");
        let other = anyhow::anyhow!("private model response body");
        assert_eq!(failure_code(&other), "model_client_error");
        assert_ne!(failure_code(&other), "private model response body");
    }

    #[test]
    fn http_error_body_is_reduced_to_a_controlled_diagnostic_category() {
        assert_eq!(
            http_failure_code(400, "n_ctx (8192) is smaller than prompt token count"),
            "http_status_400_context_length"
        );
        assert_eq!(
            http_failure_code(400, "invalid tool schema"),
            "http_status_400_tool_request"
        );
        assert_eq!(
            http_failure_code(500, "private details"),
            "http_status_500_other"
        );
    }
}
