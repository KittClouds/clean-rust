use std::collections::HashMap;
use std::net::SocketAddr;
use std::time::Duration;
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::TcpStream;
use tokio::time::timeout;

pub const MAX_HTTP_RESPONSE_BYTES: usize = 2 * 1024 * 1024;
const MAX_HEADER_BYTES: usize = 32 * 1024;

pub struct HttpResponse {
    pub status: u16,
    pub headers: HashMap<String, String>,
    pub body: Vec<u8>,
}

pub async fn request(
    addr: SocketAddr,
    head: &str,
    body: &[u8],
    max_body: usize,
) -> Result<HttpResponse, String> {
    timeout(Duration::from_secs(10), async move {
        let mut stream = TcpStream::connect(addr)
            .await
            .map_err(|_| "cannot connect to loopback V3 service".to_string())?;
        stream
            .write_all(head.as_bytes())
            .await
            .map_err(|_| "failed writing loopback request headers".to_string())?;
        stream
            .write_all(body)
            .await
            .map_err(|_| "failed writing loopback request body".to_string())?;
        stream
            .flush()
            .await
            .map_err(|_| "failed flushing loopback request".to_string())?;
        let cap = MAX_HEADER_BYTES.saturating_add(max_body).saturating_add(1);
        let mut raw = Vec::with_capacity(16 * 1024);
        stream
            .take(cap as u64)
            .read_to_end(&mut raw)
            .await
            .map_err(|_| "failed reading loopback response".to_string())?;
        if raw.len() > cap.saturating_sub(1) {
            return Err("loopback response exceeded its configured limit".into());
        }
        parse_response(&raw, max_body)
    })
    .await
    .map_err(|_| "loopback V3 request timed out".to_string())?
}

fn parse_response(raw: &[u8], max_body: usize) -> Result<HttpResponse, String> {
    let split = raw
        .windows(4)
        .position(|window| window == b"\r\n\r\n")
        .ok_or_else(|| "malformed loopback HTTP response".to_string())?;
    if split > MAX_HEADER_BYTES {
        return Err("loopback response headers exceeded limit".into());
    }
    let head = std::str::from_utf8(&raw[..split])
        .map_err(|_| "loopback response headers were not ASCII".to_string())?;
    let mut lines = head.split("\r\n");
    let mut status_parts = lines
        .next()
        .ok_or_else(|| "missing HTTP status".to_string())?
        .split_ascii_whitespace();
    if !matches!(status_parts.next(), Some("HTTP/1.1" | "HTTP/1.0")) {
        return Err("unsupported loopback HTTP version".into());
    }
    let status = status_parts
        .next()
        .and_then(|value| value.parse::<u16>().ok())
        .ok_or_else(|| "invalid HTTP status".to_string())?;
    let mut headers = HashMap::new();
    for line in lines {
        let (name, value) = line
            .split_once(':')
            .ok_or_else(|| "malformed loopback HTTP header".to_string())?;
        if name.is_empty() || name.trim() != name {
            return Err("malformed loopback HTTP header".into());
        }
        let key = name.to_ascii_lowercase();
        if headers.insert(key, value.trim().to_string()).is_some() {
            return Err("duplicate loopback HTTP response header".into());
        }
    }
    if headers.contains_key("transfer-encoding") {
        return Err("chunked upstream responses are not accepted".into());
    }
    let content_length = headers
        .get("content-length")
        .ok_or_else(|| "upstream response omitted Content-Length".to_string())?
        .parse::<usize>()
        .map_err(|_| "invalid upstream Content-Length".to_string())?;
    let response_body = &raw[split + 4..];
    if content_length > max_body || response_body.len() != content_length {
        return Err("upstream response body length was invalid".into());
    }
    Ok(HttpResponse {
        status,
        headers,
        body: response_body.to_vec(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_only_bounded_content_length_responses() {
        let body = br#"{"ok":true}"#;
        let raw = [
            format!(
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                body.len()
            )
            .as_bytes(),
            body,
        ]
        .concat();
        assert_eq!(parse_response(&raw, 64).unwrap().body, body);
        assert!(parse_response(&raw, 4).is_err());
        assert!(parse_response(
            b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n",
            64
        )
        .is_err());
    }
}
