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
            .map_err(|_| "cannot connect to loopback backend".to_string())?;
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
            return Err("loopback response exceeded its configured byte limit".into());
        }
        parse_response(&raw, max_body)
    })
    .await
    .map_err(|_| "loopback backend request timed out".to_string())?
}

fn parse_response(raw: &[u8], max_body: usize) -> Result<HttpResponse, String> {
    let split = raw
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .ok_or_else(|| "malformed loopback HTTP response".to_string())?;
    if split > MAX_HEADER_BYTES {
        return Err("loopback response headers exceeded limit".into());
    }
    let header_text = std::str::from_utf8(&raw[..split])
        .map_err(|_| "loopback response headers were not ASCII".to_string())?;
    let mut lines = header_text.split("\r\n");
    let status_line = lines
        .next()
        .ok_or_else(|| "missing HTTP status".to_string())?;
    let mut status_parts = status_line.split_ascii_whitespace();
    let version = status_parts.next();
    if version != Some("HTTP/1.1") && version != Some("HTTP/1.0") {
        return Err("unsupported loopback HTTP version".into());
    }
    let status = status_parts
        .next()
        .and_then(|s| s.parse::<u16>().ok())
        .ok_or_else(|| "invalid HTTP status".to_string())?;
    let mut headers = HashMap::new();
    for line in lines {
        let Some((name, value)) = line.split_once(':') else {
            return Err("malformed loopback HTTP header".into());
        };
        if name.is_empty()
            || name.trim() != name
            || !name.bytes().all(is_header_name_byte)
            || value
                .bytes()
                .any(|byte| (byte < b' ' && byte != b'\t') || byte == 0x7f)
        {
            return Err("malformed loopback HTTP header".into());
        }
        let name = name.to_ascii_lowercase();
        let value = value.trim().to_string();
        if headers.insert(name, value).is_some() {
            return Err("duplicate loopback HTTP response header".into());
        }
    }
    let body_raw = &raw[split + 4..];
    let transfer_encoding = headers.get("transfer-encoding");
    let content_length = headers.get("content-length");
    if transfer_encoding.is_some() && content_length.is_some() {
        return Err("loopback response ambiguously declared its body length".into());
    }
    let body = match transfer_encoding {
        Some(value) if value.eq_ignore_ascii_case("chunked") => decode_chunked(body_raw, max_body)?,
        Some(_) => return Err("unsupported loopback transfer encoding".into()),
        None => {
            let declared = content_length
                .ok_or_else(|| "loopback response omitted Content-Length".to_string())?
                .parse::<usize>()
                .map_err(|_| "invalid Content-Length".to_string())?;
            if declared > max_body || body_raw.len() != declared {
                return Err(
                    "loopback response length did not match its bounded declaration".into(),
                );
            }
            body_raw.to_vec()
        }
    };
    Ok(HttpResponse {
        status,
        headers,
        body,
    })
}

fn decode_chunked(raw: &[u8], max_body: usize) -> Result<Vec<u8>, String> {
    let mut remaining = raw;
    let mut output = Vec::with_capacity(raw.len().min(max_body));
    loop {
        let line_end = remaining
            .windows(2)
            .position(|w| w == b"\r\n")
            .ok_or_else(|| "malformed chunked response".to_string())?;
        let size_text = std::str::from_utf8(&remaining[..line_end])
            .map_err(|_| "invalid chunk size".to_string())?;
        let size = usize::from_str_radix(size_text.split(';').next().unwrap_or(""), 16)
            .map_err(|_| "invalid chunk size".to_string())?;
        remaining = &remaining[line_end + 2..];
        if size == 0 {
            if remaining == b"\r\n" {
                return Ok(output);
            }
            return Err("chunked response has unsupported trailers or trailing bytes".into());
        }
        if size > max_body.saturating_sub(output.len()) || remaining.len() < size + 2 {
            return Err("chunked response exceeded limit or was truncated".into());
        }
        output.extend_from_slice(&remaining[..size]);
        if &remaining[size..size + 2] != b"\r\n" {
            return Err("malformed chunk terminator".into());
        }
        remaining = &remaining[size + 2..];
    }
}

fn is_header_name_byte(byte: u8) -> bool {
    byte.is_ascii_alphanumeric() || b"!#$%&'*+-.^_`|~".contains(&byte)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_bounded_content_length_response() {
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
        let got = parse_response(&raw, 1024).unwrap();
        assert_eq!(got.status, 200);
        assert_eq!(got.body, body);
    }

    #[test]
    fn rejects_oversized_or_mismatched_response() {
        assert!(
            parse_response(b"HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\n123456789", 8).is_err()
        );
        assert!(parse_response(b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\n1", 8).is_err());
    }

    #[test]
    fn decodes_chunked_response_without_unbounded_growth() {
        let got = decode_chunked(b"4\r\ntest\r\n0\r\n\r\n", 8).unwrap();
        assert_eq!(got, b"test");
        assert!(decode_chunked(b"9\r\n123456789\r\n0\r\n\r\n", 8).is_err());
        assert!(decode_chunked(b"0\r\n\r\nignored", 8).is_err());
        assert!(decode_chunked(b"0\r\nX-Backend: value\r\n\r\n", 8).is_err());
    }

    #[test]
    fn rejects_ambiguous_and_unsupported_response_framing() {
        assert!(parse_response(
            b"HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Length: 0\r\n\r\n0\r\n\r\n",
            8
        )
        .is_err());
        assert!(parse_response(b"HTTP/1.1 200 OK\r\nTransfer-Encoding: gzip\r\n\r\n", 8).is_err());
        assert!(parse_response(b"HTTP/1.1 200 OK\r\n Content-Length: 0\r\n\r\n", 8).is_err());
    }
}
