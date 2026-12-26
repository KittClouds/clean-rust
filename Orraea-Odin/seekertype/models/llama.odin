package seeker_models

// Kammi's local model, run the way R08 runs it: the app owns a llama.cpp server on
// 127.0.0.1, started when first needed and stopped to give the GPU back. It is a separate
// process, so it never shares Vulkan with the reader voice. A job object ends it with the
// app, crash included. The prompt is raw text in the model's own chat format; the server
// keeps the last prompt's state, so a follow-up only reads what is new.

import "core:encoding/json"
import "core:fmt"
import "core:net"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:time"
import child "../child"

LLAMA_SERVERS := [?]string{
	`C:\seekertype-target\kammi\llama-b10982\llama-server.exe`,
	`D:\phoenix-runtimes\llama.cpp\b10982\runtime\llama-server.exe`,
}
LLAMA_MODELS := [?]string{
	`C:\seekertype-target\kammi\MiniCPM5-2B-Q8_0.gguf`,
	`D:\phoenix-models\candidates\minicpm5-2b\2079a22f3beaa4e306449978533478fe0522f4b3\MiniCPM5-2B-Q8_0.gguf`,
}
LLAMA_MODEL_NAME :: "MiniCPM5-2B"
LLAMA_CTX :: 16384
@(private = "file") STARTUP :: 180 * time.Second

Llama :: struct {
	server:  child.Child,
	port:    int,
	ok:      bool,
	error:   string, // static
	load_ms: f64,
}

Llama_Stats :: struct {
	prompt, cached, written: int, // tokens
	prompt_ms, written_ms:   f64,
	cut:                     bool, // ran out of room
}

// Return false to stop.
Llama_Text_Proc :: proc(ud: rawptr, text: string) -> bool

@(private = "file")
first_file :: proc(paths: []string) -> string {
	for p in paths do if os.exists(p) do return p
	return ""
}

llama_installed :: proc() -> bool {
	return first_file(LLAMA_SERVERS[:]) != "" && first_file(LLAMA_MODELS[:]) != ""
}

// Blocks until the model is ready, `stop` is set, or it fails.
llama_open :: proc(l: ^Llama, stop: ^bool) -> bool {
	t0 := time.tick_now()
	l^ = {}
	exe, model := first_file(LLAMA_SERVERS[:]), first_file(LLAMA_MODELS[:])
	if exe == "" || model == "" {
		l.error = exe == "" ? "The llama.cpp server is not on this machine." : "The MiniCPM5 model file is not on this machine."
		return false
	}
	// a free port, given back just before the server takes it
	probe, perr := net.listen_tcp({net.IP4_Loopback, 0})
	if perr != nil {
		l.error = "No local port was free for the model."
		return false
	}
	ep, _ := net.bound_endpoint(probe)
	net.close(probe)
	l.port = ep.port

	cmd := fmt.tprintf(`"%s" --model "%s" --host 127.0.0.1 --port %d --ctx-size %d --n-gpu-layers 99 --parallel 1 --flash-attn on --special --no-webui`, exe, model, l.port, LLAMA_CTX)
	started: bool
	if l.server, started = child.start(cmd); !started {
		l.error = "The local model could not start."
		return false
	}
	for time.tick_since(t0) < STARTUP {
		if sync.atomic_load(stop) {
			llama_close(l)
			return false
		}
		if !child.alive(&l.server) {
			llama_close(l)
			l.error = "The local model stopped while loading. The GPU may be full."
			return false
		}
		if healthy(l.port) {
			l.load_ms = time.duration_milliseconds(time.tick_since(t0))
			l.ok = true
			return true
		}
		time.sleep(100 * time.Millisecond)
	}
	llama_close(l)
	l.error = "The local model took too long to load."
	return false
}

llama_close :: proc(l: ^Llama) {
	child.stop(&l.server)
	l^ = {}
}

llama_alive :: proc(l: ^Llama) -> bool {
	return l.ok && child.alive(&l.server)
}

@(private = "file")
healthy :: proc(port: int) -> bool {
	s, err := net.dial_tcp(net.IP4_Loopback, port)
	if err != nil do return false
	defer net.close(s)
	_ = net.set_option(s, .Receive_Timeout, time.Second)
	if _, e := net.send_tcp(s, transmute([]u8)string("GET /health HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: close\r\n\r\n")); e != nil do return false
	buf: [64]u8
	n, e := net.recv_tcp(s, buf[:])
	return e == nil && strings.has_prefix(string(buf[:n]), "HTTP/1.1 200")
}

// Continues `prompt`, handing over text as it is written, until the model ends its answer
// or finishes a tool call (the closing tag is included). `stop` may be set from any thread.
llama_complete :: proc(l: ^Llama, prompt: string, max_tokens: int, stop: ^bool, on_text: Llama_Text_Proc, ud: rawptr) -> (st: Llama_Stats, ok: bool) {
	if !llama_alive(l) do return
	Req :: struct {
		prompt:       string,
		n_predict:    int,
		temperature:  f32,
		stream:       bool,
		cache_prompt: bool,
		stop:         []string,
	}
	body, jerr := json.marshal(Req{prompt, max_tokens, 0.3, true, true, {"</function>", "<|im_end|>"}}, {}, context.temp_allocator)
	if jerr != nil do return
	s, derr := net.dial_tcp(net.IP4_Loopback, l.port)
	if derr != nil do return
	defer net.close(s) // closing early also ends the server's work
	_ = net.set_option(s, .Receive_Timeout, 200 * time.Millisecond) // so `stop` is seen while it reads
	head := fmt.tprintf("POST /completion HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n", len(body))
	if _, e := net.send_tcp(s, transmute([]u8)head); e != nil do return
	if _, e := net.send_tcp(s, body); e != nil do return

	raw := make([dynamic]u8, 0, 4096) // bytes received, not yet used
	defer delete(raw)
	text := make([dynamic]u8, 0, 4096) // de-chunked, not yet used
	defer delete(text)
	in_body := false
	buf: [4096]u8
	for {
		if sync.atomic_load(stop) do return st, false
		n, e := net.recv_tcp(s, buf[:])
		#partial switch e {
		case .None:
		case .Timeout, .Would_Block:
			if !llama_alive(l) do return
			continue
		case:
			return
		}
		if n == 0 do return // closed before the final event
		append(&raw, ..buf[:n])
		if !in_body {
			h := strings.index(string(raw[:]), "\r\n\r\n")
			if h < 0 do continue
			if !strings.has_prefix(string(raw[:]), "HTTP/1.1 200") do return
			remove_range(&raw, 0, h + 4)
			in_body = true
		}
		// chunked transfer: size in hex, CRLF, bytes, CRLF
		for {
			nl := strings.index(string(raw[:]), "\r\n")
			if nl < 0 do break
			size, good := strconv.parse_int(string(raw[:nl]), 16)
			if !good do return
			if len(raw) < nl + 2 + size + 2 do break
			append(&text, ..raw[nl + 2:nl + 2 + size])
			remove_range(&raw, 0, nl + 2 + size + 2)
			if size == 0 do break
		}
		for {
			end := strings.index(string(text[:]), "\n\n")
			if end < 0 do break
			line := strings.trim_prefix(string(text[:end]), "data: ")
			Event :: struct {
				content:       string,
				stop:          bool,
				stop_type:     string,
				stopping_word: string,
				truncated:     bool,
				tokens_cached: int,
				timings:       struct {
					prompt_n, predicted_n, cache_n: int,
					prompt_ms, predicted_ms: f64,
				},
			}
			ev: Event
			if json.unmarshal(transmute([]u8)line, &ev, allocator = context.temp_allocator) != nil do return
			remove_range(&text, 0, end + 2)
			if ev.content != "" && !on_text(ud, ev.content) do return st, false
			if ev.stop {
				if ev.stopping_word == "</function>" do on_text(ud, ev.stopping_word)
				st = Llama_Stats{ev.timings.prompt_n, ev.timings.cache_n, ev.timings.predicted_n, ev.timings.prompt_ms, ev.timings.predicted_ms, ev.stop_type == "limit"}
				return st, true
			}
		}
	}
}
