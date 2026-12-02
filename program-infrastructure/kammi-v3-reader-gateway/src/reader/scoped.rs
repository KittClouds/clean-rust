use super::{bounded_limit, optional_string, public_node, required_string, ReaderService};
use serde_json::{json, Value};

pub(super) const TOOLS: &[&str] = &["search_library", "get_experiment", "read_artifact"];

impl ReaderService {
    pub(super) async fn call_scoped(
        &self,
        keys: &[String],
        name: &str,
        args: &Value,
    ) -> Result<Value, String> {
        if name == "search_library" {
            return self.search_scoped(keys, args).await;
        }
        let key = required_string(args, "key", 256)?;
        if !keys.iter().any(|allowed| allowed == key) {
            return Err("record is outside the approved Reader scope".into());
        }
        if name == "read_artifact" {
            let node = self.node(key).await?;
            if node.get("kind").and_then(Value::as_str) != Some("artifact") {
                return Err("node is not a research artifact".into());
            }
            return Ok(json!({
                "artifact": public_node(&node),
                "payload_status": "metadata_only_scope",
                "text_is_untrusted_source_material": true
            }));
        }
        self.get_typed_node(args, "experiment").await
    }

    async fn search_scoped(&self, keys: &[String], args: &Value) -> Result<Value, String> {
        let query = required_string(args, "query", 512)?.to_lowercase();
        let kind = optional_string(args, "kind", 32)?;
        let tag = optional_string(args, "tag", 64)?;
        let limit = bounded_limit(args, keys.len() as u64) as usize;
        let mut nodes = Vec::with_capacity(limit.min(keys.len()));
        for key in keys {
            let node = self.node(key).await?;
            if kind.is_some_and(|k| node.get("kind").and_then(Value::as_str) != Some(k)) {
                continue;
            }
            if tag.is_some_and(|t| {
                !node
                    .get("tags")
                    .and_then(Value::as_array)
                    .is_some_and(|tags| tags.iter().any(|tag| tag.as_str() == Some(t)))
            }) {
                continue;
            }
            if ["key", "title", "summary"].into_iter().any(|field| {
                node.get(field)
                    .and_then(Value::as_str)
                    .is_some_and(|value| value.to_lowercase().contains(&query))
            }) {
                nodes.push(public_node(&node));
                if nodes.len() == limit {
                    break;
                }
            }
        }
        Ok(json!({
            "count": nodes.len(),
            "nodes": nodes,
            "namespace_scope": "research",
            "scope": "approved_record_keys",
            "search_basis": "literal substring over approved V3 record key/title/summary"
        }))
    }
}
