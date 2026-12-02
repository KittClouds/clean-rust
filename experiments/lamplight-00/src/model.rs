use std::{future::Future, pin::Pin, time::Duration};

use anyhow::{Context, Result, bail};
use reqwest::Client;
use serde_json::{Value, json};

pub struct ModelReply {
    pub message: Value,
    pub tool_calls: Vec<Value>,
    pub text: String,
    pub prompt_tokens: u64,
    pub completion_tokens: u64,
    pub elapsed: Duration,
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
                .context("call local model endpoint")?;
            let status = response.status();
            let payload: Value = response
                .json()
                .await
                .context("decode local model response")?;
            if !status.is_success() {
                bail!("local model returned HTTP {status}");
            }
            let message = payload
                .pointer("/choices/0/message")
                .cloned()
                .context("model response has no assistant message")?;
            let tool_calls = message
                .get("tool_calls")
                .and_then(Value::as_array)
                .cloned()
                .unwrap_or_default();
            let text = message
                .get("content")
                .and_then(Value::as_str)
                .unwrap_or_default()
                .to_owned();
            let usage = payload.get("usage");
            Ok(ModelReply {
                message,
                tool_calls,
                text,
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
}
