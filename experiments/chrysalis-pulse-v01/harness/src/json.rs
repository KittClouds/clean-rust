//! Minimal JSON writer. Values are rendered by the caller; this only escapes strings and joins
//! fields, so the harness needs no serialisation crate.

pub fn s(value: &str) -> String {
    let mut out = String::with_capacity(value.len() + 2);
    out.push('"');
    for ch in value.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out.push('"');
    out
}

pub fn obj(fields: &[(&str, String)]) -> String {
    let body: Vec<String> = fields
        .iter()
        .map(|(key, value)| format!("{}:{}", s(key), value))
        .collect();
    format!("{{{}}}", body.join(","))
}

pub fn arr(items: &[String]) -> String {
    format!("[{}]", items.join(","))
}

pub fn opt<T: ToString>(value: Option<T>) -> String {
    match value {
        Some(v) => v.to_string(),
        None => "null".to_string(),
    }
}
