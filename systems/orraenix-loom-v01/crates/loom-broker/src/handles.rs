use loom_sandbox::SandboxError;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::{BTreeMap, HashMap};
use std::time::{Duration, Instant};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PopulationHandleMeta {
    pub handle_id: String,
    pub kind: String,
    pub count: usize,
    pub pin_key: Option<String>,
    pub generation_pin: Option<String>,
    pub backing: &'static str,
}

#[derive(Debug, Clone)]
struct StoredHandle {
    owner_principal: String,
    owner_run_id: String,
    kind: String,
    items: Vec<Value>,
    pin_key: Option<String>,
    generation_pin: Option<String>,
    expires_at: Instant,
}

/// Server-side opaque population handle registry scoped by actor + active run + expiration + generation pin.
pub struct HandleRegistry {
    seq: u64,
    handles: HashMap<String, StoredHandle>,
}

impl Default for HandleRegistry {
    fn default() -> Self {
        Self::new()
    }
}

impl HandleRegistry {
    pub fn new() -> Self {
        Self {
            seq: 1,
            handles: HashMap::new(),
        }
    }

    pub fn active_count(&self) -> usize {
        self.handles.len()
    }

    pub fn pin_key_of(&self, handle_id: &str) -> Option<String> {
        self.handles.get(handle_id).and_then(|h| h.pin_key.clone())
    }

    pub fn create(
        &mut self,
        principal: &str,
        run_id: &str,
        kind: &str,
        items: Vec<Value>,
        generation_pin: Option<String>,
        ttl: Duration,
    ) -> PopulationHandleMeta {
        self.create_with_pin_key(principal, run_id, kind, items, None, generation_pin, ttl)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn create_with_pin_key(
        &mut self,
        principal: &str,
        run_id: &str,
        kind: &str,
        items: Vec<Value>,
        pin_key: Option<String>,
        generation_pin: Option<String>,
        ttl: Duration,
    ) -> PopulationHandleMeta {
        let handle_id = format!("lh-{}-{}", run_id, self.seq);
        self.seq += 1;
        let count = items.len();
        self.handles.insert(
            handle_id.clone(),
            StoredHandle {
                owner_principal: principal.to_string(),
                owner_run_id: run_id.to_string(),
                kind: kind.to_string(),
                items,
                pin_key: pin_key.clone(),
                generation_pin: generation_pin.clone(),
                expires_at: Instant::now() + ttl,
            },
        );
        PopulationHandleMeta {
            handle_id,
            kind: kind.to_string(),
            count,
            pin_key,
            generation_pin,
            backing: "parsed_native_json_population",
        }
    }

    fn get_checked<'a>(
        &'a self,
        handle_id: &str,
        principal: &str,
        run_id: Option<&str>,
        current_pin: Option<&str>,
    ) -> Result<&'a StoredHandle, SandboxError> {
        let h = self
            .handles
            .get(handle_id)
            .ok_or_else(|| SandboxError::HostCallRejected("RESOURCE_UNAVAILABLE_OR_DENIED: unknown handle".into()))?;
        if h.owner_principal != principal {
            return Err(SandboxError::HostCallRejected(
                "RESOURCE_UNAVAILABLE_OR_DENIED: actor mismatch".into(),
            ));
        }
        if let Some(rid) = run_id {
            if h.owner_run_id != rid {
                return Err(SandboxError::HostCallRejected(
                    "RESOURCE_UNAVAILABLE_OR_DENIED: run mismatch".into(),
                ));
            }
        }
        if Instant::now() > h.expires_at {
            return Err(SandboxError::HostCallRejected("HANDLE_EXPIRED".into()));
        }
        if let (Some(h_pin), Some(live_pin)) = (h.generation_pin.as_deref(), current_pin) {
            if h_pin != live_pin {
                return Err(SandboxError::HostCallRejected(format!(
                    "GENERATION_STALE: handle pinned to {h_pin}, live head is {live_pin}"
                )));
            }
        }
        Ok(h)
    }

    pub fn filter(
        &mut self,
        handle_id: &str,
        principal: &str,
        run_id: &str,
        current_pin: Option<&str>,
        expr: &Value,
        ttl: Duration,
    ) -> Result<PopulationHandleMeta, SandboxError> {
        let src = self.get_checked(handle_id, principal, Some(run_id), current_pin)?.clone();
        let field = expr.get("field").and_then(Value::as_str).unwrap_or_default();
        let equals = expr.get("equals").filter(|v| !v.is_null());
        let contains = expr.get("contains").and_then(Value::as_str).map(str::to_ascii_lowercase);
        let min_num = expr.get("min").and_then(Value::as_f64);
        let max_num = expr.get("max").and_then(Value::as_f64);

        let filtered: Vec<Value> = src
            .items
            .into_iter()
            .filter(|item| {
                let target = if field.is_empty() {
                    Some(item)
                } else {
                    lookup_path(item, field)
                };
                let Some(val) = target else { return false };
                if let Some(eq) = equals {
                    if val != eq {
                        return false;
                    }
                }
                if let Some(ref sub) = contains {
                    let s = match val.as_str() {
                        Some(st) => st.to_ascii_lowercase(),
                        None => val.to_string().to_ascii_lowercase(),
                    };
                    if !s.contains(sub) {
                        return false;
                    }
                }
                if min_num.is_some() || max_num.is_some() {
                    let Some(n) = val.as_f64() else { return false };
                    if min_num.is_some_and(|m| n < m) || max_num.is_some_and(|m| n > m) {
                        return false;
                    }
                }
                true
            })
            .collect();

        Ok(self.create_with_pin_key(
            principal,
            run_id,
            &format!("{}:filtered", src.kind),
            filtered,
            src.pin_key,
            src.generation_pin,
            ttl,
        ))
    }

    pub fn top_k(
        &mut self,
        handle_id: &str,
        principal: &str,
        run_id: &str,
        current_pin: Option<&str>,
        k: usize,
        sort_by: &str,
        descending: bool,
        ttl: Duration,
    ) -> Result<PopulationHandleMeta, SandboxError> {
        let mut src = self.get_checked(handle_id, principal, Some(run_id), current_pin)?.clone();
        src.items.sort_by(|a, b| {
            let ka = sort_key(a, sort_by);
            let kb = sort_key(b, sort_by);
            let ord = ka.partial_cmp(&kb).unwrap_or(std::cmp::Ordering::Equal);
            let ord = if descending { ord.reverse() } else { ord };
            // Deterministic lexicographic tie-break by canonical JSON string
            ord.then_with(|| a.to_string().cmp(&b.to_string()))
        });
        src.items.truncate(k.min(src.items.len()));
        Ok(self.create_with_pin_key(
            principal,
            run_id,
            &format!("{}:top_{}", src.kind, k),
            src.items,
            src.pin_key,
            src.generation_pin,
            ttl,
        ))
    }

    pub fn take(
        &self,
        handle_id: &str,
        principal: &str,
        run_id: &str,
        current_pin: Option<&str>,
        limit: usize,
        offset: usize,
    ) -> Result<Value, SandboxError> {
        let src = self.get_checked(handle_id, principal, Some(run_id), current_pin)?;
        let capped_limit = limit.min(200);
        let slice: Vec<Value> = src
            .items
            .iter()
            .skip(offset)
            .take(capped_limit)
            .cloned()
            .collect();
        Ok(json!(slice))
    }

    pub fn release_run(&mut self, run_id: &str) -> usize {
        let before = self.handles.len();
        self.handles.retain(|_, h| h.owner_run_id != run_id);
        before - self.handles.len()
    }
}

fn lookup_path<'a>(val: &'a Value, path: &str) -> Option<&'a Value> {
    let mut cur = val;
    for part in path.split('.') {
        cur = cur.get(part)?;
    }
    Some(cur)
}

fn sort_key(val: &Value, field: &str) -> (u8, f64, String) {
    if let Some(v) = lookup_path(val, field) {
        if let Some(n) = v.as_f64() {
            return (0, n, String::new());
        }
        if let Some(s) = v.as_str() {
            return (1, 0.0, s.to_string());
        }
    }
    let _ = BTreeMap::<String, Value>::new;
    (2, 0.0, String::new())
}
