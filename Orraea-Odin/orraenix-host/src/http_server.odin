package orraenix_host

import "core:encoding/json"
import "core:fmt"
import "core:net"
import "core:strings"
import fsearch "../../foundry-search/src"

HTTP_MAX_HEADER_BYTES :: 16 * 1024
HTTP_MAX_BODY_BYTES   :: 256 * 1024

Http_Request :: struct {
	method:       string,
	path:         string,
	authorization:string,
	origin:       string,
	protocol:     string,
	body:         string,
}

@(private)
http_find :: proc(haystack, needle: string) -> int {
	if len(needle) == 0 || len(needle) > len(haystack) do return -1
	for i in 0..=len(haystack)-len(needle) {
		if haystack[i:i+len(needle)] == needle do return i
	}
	return -1
}

@(private)
http_trim :: proc(s: string) -> string {
	start, end := 0, len(s)
	for start < end && (s[start] == ' ' || s[start] == '\t' || s[start] == '\r' || s[start] == '\n') do start += 1
	for end > start && (s[end-1] == ' ' || s[end-1] == '\t' || s[end-1] == '\r' || s[end-1] == '\n') do end -= 1
	return s[start:end]
}

@(private)
http_equal_fold :: proc(a, b: string) -> bool {
	if len(a) != len(b) do return false
	for i in 0..<len(a) {
		x, y := a[i], b[i]
		if 'A' <= x && x <= 'Z' do x += 'a' - 'A'
		if 'A' <= y && y <= 'Z' do y += 'a' - 'A'
		if x != y do return false
	}
	return true
}

@(private)
http_parse_u32 :: proc(s: string) -> (value: int, ok: bool) {
	if len(s) == 0 do return 0, false
	for c in transmute([]u8)s {
		if c < '0' || c > '9' do return 0, false
		value = value*10 + int(c-'0')
		if value > HTTP_MAX_BODY_BYTES do return 0, false
	}
	return value, true
}

@(private)
http_header :: proc(headers: string, wanted: string) -> string {
	line_start := http_find(headers, "\r\n")
	if line_start < 0 do return ""
	line_start += 2
	for line_start < len(headers) {
		line_end := http_find(headers[line_start:], "\r\n")
		if line_end < 0 do line_end = len(headers)-line_start
		line := headers[line_start:line_start+line_end]
		colon := http_find(line, ":")
		if colon > 0 && http_equal_fold(http_trim(line[:colon]), wanted) {
			return http_trim(line[colon+1:])
		}
		if line_end == 0 do break
		line_start += line_end + 2
	}
	return ""
}

@(private)
http_read_request :: proc(sock: net.TCP_Socket, allocator := context.temp_allocator) -> (req: Http_Request, ok: bool, too_large: bool) {
	raw: [dynamic]u8
	raw.allocator = allocator
	buf: [8192]u8
	header_end := -1
	body_len := -1
	for {
		n, recv_err := net.recv_tcp(sock, buf[:])
		if recv_err != nil || n <= 0 do return {}, false, false
		if len(raw)+n > HTTP_MAX_HEADER_BYTES+HTTP_MAX_BODY_BYTES do return {}, false, true
		append(&raw, ..buf[:n])
		view := string(raw[:])
		if header_end < 0 {
			sep := http_find(view, "\r\n\r\n")
			if sep < 0 {
				if len(raw) > HTTP_MAX_HEADER_BYTES do return {}, false, true
				continue
			}
			header_end = sep + 4
			if header_end > HTTP_MAX_HEADER_BYTES do return {}, false, true
			headers := view[:header_end-2]
			cl := http_header(headers, "content-length")
			if len(cl) == 0 {
				body_len = 0
			} else {
				length_ok: bool
				body_len, length_ok = http_parse_u32(cl)
				if !length_ok do return {}, false, true
			}
		}
		if header_end >= 0 && body_len >= 0 && len(raw) >= header_end+body_len do break
	}

	view := string(raw[:])
	headers := view[:header_end-2]
	request_end := http_find(headers, "\r\n")
	if request_end < 0 do return {}, false, false
	request_line := headers[:request_end]
	sp1 := http_find(request_line, " ")
	if sp1 <= 0 do return {}, false, false
	sp2_rel := http_find(request_line[sp1+1:], " ")
	if sp2_rel <= 0 do return {}, false, false
	sp2 := sp1 + 1 + sp2_rel
	if request_line[sp2+1:] != "HTTP/1.1" && request_line[sp2+1:] != "HTTP/1.0" do return {}, false, false
	body_start := header_end
	body_end := body_start + body_len
	if body_end > len(raw) do return {}, false, false
	path := request_line[sp1+1:sp2]
	if q := http_find(path, "?"); q >= 0 do path = path[:q]
	return Http_Request{
		method        = request_line[:sp1],
		path          = path,
		authorization = http_header(headers, "authorization"),
		origin        = http_header(headers, "origin"),
		protocol      = http_header(headers, "mcp-protocol-version"),
		body          = view[body_start:body_end],
	}, true, false
}

@(private)
http_send :: proc(sock: net.TCP_Socket, status: int, reason, content_type, body: string) -> bool {
	response := fmt.tprintf(
		"HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n%s",
		status, reason, content_type, len(body), body,
	)
	_, send_err := net.send_tcp(sock, transmute([]u8)response)
	return send_err == nil
}

@(private)
http_origin_allowed :: proc(origin: string) -> bool {
	if len(origin) == 0 do return true
	return origin == "https://lab.kittcloudworx.dpdns.org" ||
		origin == "http://127.0.0.1" || origin == "http://localhost"
}

@(private)
http_bearer_token :: proc(value: string) -> string {
	if len(value) < 8 do return ""
	if !http_equal_fold(value[:7], "Bearer ") do return ""
	return http_trim(value[7:])
}

@(private)
http_jsonrpc_is_notification :: proc(body: string) -> (notification: bool, method: string) {
	value, err := json.parse(transmute([]u8)body, .JSON, true, context.temp_allocator)
	if err != .None do return false, ""
	obj, is_obj := value.(json.Object)
	if !is_obj do return false, ""
	_, has_id := obj["id"]
	method = ""
	if m, found := obj["method"]; found {
		if s, is_string := m.(json.String); is_string do method = s
	}
	return !has_id && strings.has_prefix(method, "notifications/"), method
}

@(private)
http_protocol_supported :: proc(version: string) -> bool {
	if len(version) == 0 do return true
	return version == "2025-11-25" || version == "2025-03-26" || version == "2024-11-05"
}

@(private)
http_handle_client :: proc(host: ^Orraenix_Host, sock: net.TCP_Socket) {
	defer net.close(sock)
	defer free_all(context.temp_allocator)
	req, ok, too_large := http_read_request(sock)
	if too_large {
		_ = http_send(sock, 413, "Payload Too Large", "application/json", `{"error":"request exceeds configured bound"}`)
		return
	}
	if !ok {
		_ = http_send(sock, 400, "Bad Request", "application/json", `{"error":"invalid HTTP request"}`)
		return
	}
	if !http_origin_allowed(req.origin) {
		_ = http_send(sock, 403, "Forbidden", "application/json", `{"error":"origin denied"}`)
		return
	}
	token := http_bearer_token(req.authorization)
	if len(token) == 0 {
		_ = http_send(sock, 401, "Unauthorized", "application/json", `{"error":"authentication required"}`)
		return
	}
	if _, authenticated := fsearch.host_token_authenticate(&host.foundry.registry, token); !authenticated {
		_ = http_send(sock, 401, "Unauthorized", "application/json", `{"error":"invalid bearer token"}`)
		return
	}

	if req.path == "/health" && req.method == "GET" {
		_ = http_send(sock, 200, "OK", "application/json", `{"status":"ok","server":"orraenix-host","transport":"mcp-streamable-http"}`)
		return
	}
	if req.path != "/mcp" {
		_ = http_send(sock, 404, "Not Found", "application/json", `{"error":"route not found"}`)
		return
	}
	if req.method == "GET" {
		_ = http_send(sock, 405, "Method Not Allowed", "application/json", `{"error":"server does not offer an SSE stream"}`)
		return
	}
	if req.method != "POST" {
		_ = http_send(sock, 405, "Method Not Allowed", "application/json", `{"error":"POST required"}`)
		return
	}
	if !http_protocol_supported(req.protocol) {
		_ = http_send(sock, 400, "Bad Request", "application/json", `{"error":"unsupported MCP protocol version"}`)
		return
	}
	is_notification, notification_method := http_jsonrpc_is_notification(req.body)
	if is_notification && notification_method == "notifications/initialized" {
		_ = http_send(sock, 202, "Accepted", "application/json", "")
		return
	}
	if is_notification {
		_ = http_send(sock, 202, "Accepted", "application/json", "")
		return
	}
	response := mcp_dispatch(host, token, req.body, context.temp_allocator)
	defer delete(response, context.temp_allocator)
	if len(response) == 0 {
		_ = http_send(sock, 202, "Accepted", "application/json", "")
		return
	}
	_ = http_send(sock, 200, "OK", "application/json", response)
}

// Stateless Streamable HTTP endpoint: POST carries one JSON-RPC message; GET /mcp
// returns 405 because this host does not publish unsolicited server events.
orraenix_host_http_serve :: proc(host: ^Orraenix_Host, bind_endpoint: string) -> bool {
	if host == nil do return false
	ep, parsed := net.parse_endpoint(bind_endpoint)
	if !parsed do return false
	listener, listen_err := net.listen_tcp(ep, 64)
	if listen_err != nil do return false
	defer net.close(listener)
	fmt.println("orraenix-host listening on", bind_endpoint)
	for {
		client, _, accept_err := net.accept_tcp(listener)
		if accept_err != nil do continue
		http_handle_client(host, client)
	}
	return true
}
