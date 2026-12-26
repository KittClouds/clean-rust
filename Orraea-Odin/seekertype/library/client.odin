package seeker_library

// Read-only access to the ORRÆNIX Library through the R02 Workbench adapter (AGENTS.md):
// a helper program that answers one JSON line per request. The adapter's identity could
// write notes elsewhere, so being read-only is this file's job: `send` is the only way
// out, and it passes nothing but four read calls on the `library` domain.

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:time"
import win "core:sys/windows"
import child "../child"

COMMAND :: `python -I -B "D:\orraenix-workbench-r02\workbench.py" "D:\orraenix-workbench-r02\orraenix-workspace.exe" "D:\orraenix-workbench-r02\website-agent.json"`
@(private) ADAPTER :: `D:\orraenix-workbench-r02\workbench.py`
@(private) DOMAIN :: "library"
@(private) REPLY_MAX :: 1 << 20
@(private) REQUEST_MAX :: 16 << 10

Fault :: enum u8 {
	None,
	Unavailable, // it would not start, or it died
	Timed_Out,
	Stopped,     // the caller gave up
	Bad_Reply,
	Refused,     // our own gate: never sent
	Denied,      // the Library has no such record, or won't show it
	Cut_Letter,  // a byte range split a character
}

Client :: struct {
	command:       string, // static
	start_timeout: time.Duration,
	call_timeout:  time.Duration,
	helper:        child.Child,
	to, from:      win.HANDLE,
	line:          [dynamic]u8,
	id:            i64,
	temp:          string, // owned: the adapter leaves files in its temp folder, so it gets its own
	runs:          Run_Titles,
	starts, calls: int,
	until:         time.Tick, // set by each search or opening: past this, no more waiting
}

client_init :: proc(c: ^Client, command := COMMAND, start_timeout := 15 * time.Second, call_timeout := 12 * time.Second) {
	c^ = {command = command, start_timeout = start_timeout, call_timeout = call_timeout}
}

client_destroy :: proc(c: ^Client) {
	client_stop(c)
	run_titles_destroy(&c.runs)
	delete(c.line)
	c^ = {}
}

client_running :: proc(c: ^Client) -> bool {
	return child.alive(&c.helper)
}

// Ends the helper program; the next request starts it again.
client_stop :: proc(c: ^Client) {
	if c.to != nil do win.CloseHandle(c.to) // end of input: it leaves by itself
	child.stop(&c.helper, 800)
	if c.from != nil do win.CloseHandle(c.from)
	c.to, c.from = nil, nil
	clear(&c.line)
	if cap(c.line) > 64 << 10 do shrink(&c.line, 0)
	if c.temp != "" {
		_ = os.remove_all(c.temp)
		delete(c.temp)
		c.temp = ""
	}
}

// ------------------------------------------------------------------ what may be sent

@(private)
only :: proc(o: json.Object, keys: ..string) -> bool {
	next: for k in o {
		for allowed in keys do if k == allowed do continue next
		return false
	}
	return true
}

@(private)
text_of :: proc(o: json.Object, key: string) -> string {
	s, _ := o[key].(json.String)
	return string(s)
}

@(private)
number_of :: proc(o: json.Object, key: string) -> int {
	n, _ := o[key].(json.Integer)
	return int(n)
}

// True for the opening handshake and for these reads of the `library` domain, with these
// arguments and no others.
allowed :: proc(line: string) -> bool {
	if len(line) > REQUEST_MAX || strings.index_any(line, "\r\n") >= 0 do return false
	val, err := json.parse(transmute([]u8)line, .JSON, true, context.temp_allocator)
	if err != nil do return false
	msg, is := val.(json.Object)
	if !is || !only(msg, "jsonrpc", "id", "method", "params") do return false
	params := msg["params"].(json.Object) or_return
	switch text_of(msg, "method") {
	case "initialize": return only(params, "protocolVersion")
	case "tools/call":
	case:              return false
	}
	if !only(params, "name", "arguments") do return false
	args := params["arguments"].(json.Object) or_return
	switch text_of(params, "name") {
	case "orraenix_archive_search":
		domains := args["domains"].(json.Array) or_return
		if len(domains) != 1 do return false
		d := domains[0].(json.String) or_return
		return string(d) == DOMAIN && only(args, "domains", "query", "limit", "include_context")
	case "orraenix_records_list":
		return text_of(args, "domain") == DOMAIN && only(args, "domain", "after_local_id", "limit")
	case "orraenix_record_current":
		return text_of(args, "domain") == DOMAIN && only(args, "domain", "local_id")
	case "orraenix_source_read":
		ref := args["reference"].(json.Object) or_return
		key := ref["key"].(json.Object) or_return
		return text_of(args, "domain") == DOMAIN && text_of(key, "domain_id") == DOMAIN &&
			only(args, "domain", "reference", "offset", "length") && only(ref, "key", "revision_id") && only(key, "domain_id", "local_id")
	}
	return false
}

// The only way to the adapter.
@(private)
send :: proc(c: ^Client, line: string) -> Fault {
	if !allowed(line) do return .Refused
	n: u32
	whole := strings.concatenate({line, "\n"}, context.temp_allocator)
	if c.to == nil || !win.WriteFile(c.to, raw_data(whole), u32(len(whole)), &n, nil) || int(n) != len(whole) do return .Unavailable
	return .None
}

// ------------------------------------------------------------------ the helper program

@(private)
environment :: proc(temp: string) -> []u16 {
	out := make([dynamic]u16, 0, 8192, context.temp_allocator)
	block := win.GetEnvironmentStringsW()
	defer win.FreeEnvironmentStringsW(block)
	p := cast([^]u16)block
	for p[0] != 0 {
		n := 0
		for p[n] != 0 do n += 1
		s, _ := win.utf16_to_utf8(p[:n], context.temp_allocator)
		up := strings.to_upper(s, context.temp_allocator)
		if !strings.has_prefix(up, "TEMP=") && !strings.has_prefix(up, "TMP=") {
			append(&out, ..p[:n])
			append(&out, 0)
		}
		p = p[n + 1:]
	}
	for k in ([]string{"TEMP=", "TMP="}) {
		append(&out, ..win.utf8_to_utf16(strings.concatenate({k, temp}, context.temp_allocator), context.temp_allocator))
		append(&out, 0)
	}
	append(&out, 0)
	return out[:]
}

@(private)
make_temp :: proc() -> string {
	base := os.get_env("TEMP", context.temp_allocator)
	if base == "" do return ""
	dir := fmt.aprintf("%s\\seekertype-library-%d-%d-%d", base, win.GetCurrentProcessId(), time.to_unix_nanoseconds(time.now()), sync.atomic_add(&temp_count, 1))
	if os.make_directory(dir) != nil {
		delete(dir)
		return ""
	}
	return dir
}
@(private) temp_count: i64

// Starts the helper program if it is not running. Every read does this by itself.
connect :: proc(c: ^Client, stop: ^bool) -> Fault {
	if child.alive(&c.helper) do return .None
	client_stop(c)
	if c.command == COMMAND && !os.exists(ADAPTER) do return .Unavailable
	if c.temp = make_temp(); c.temp == "" do return .Unavailable
	sa := win.SECURITY_ATTRIBUTES{nLength = size_of(win.SECURITY_ATTRIBUTES), bInheritHandle = true}
	its_in, its_out: win.HANDLE
	if !win.CreatePipe(&its_in, &c.to, &sa, 64 << 10) do return .Unavailable
	defer win.CloseHandle(its_in)
	if !win.CreatePipe(&c.from, &its_out, &sa, 64 << 10) {
		client_stop(c)
		return .Unavailable
	}
	defer win.CloseHandle(its_out) // ours must close, or its end would never be seen
	win.SetHandleInformation(c.to, win.HANDLE_FLAG_INHERIT, 0)
	win.SetHandleInformation(c.from, win.HANDLE_FLAG_INHERIT, 0)
	started: bool
	if c.helper, started = child.start(c.command, its_in, its_out, environment(c.temp)); !started {
		client_stop(c)
		return .Unavailable
	}
	c.starts += 1
	_, f := exchange(c, "initialize", `{"protocolVersion":"2025-06-18"}`, c.start_timeout, stop)
	if f != .None do client_stop(c)
	return f
}

@(private)
read_line :: proc(c: ^Client, deadline: time.Tick, stop: ^bool) -> (line: string, f: Fault) {
	from := 0
	for {
		if i := strings.index_byte(string(c.line[from:]), '\n'); i >= 0 {
			line = strings.clone(string(c.line[:from + i]), context.temp_allocator)
			remove_range(&c.line, 0, from + i + 1)
			return line, .None
		}
		from = len(c.line)
		if from > REPLY_MAX do return "", .Bad_Reply
		live := child.alive(&c.helper) // before the look, so its last words are still read
		waiting: u32
		if !win.PeekNamedPipe(c.from, nil, 0, nil, &waiting, nil) do return "", .Unavailable // it ended
		if waiting == 0 {
			if !live do return "", .Unavailable
			if stop != nil && sync.atomic_load(stop) do return "", .Stopped
			if time.tick_diff(time.tick_now(), deadline) <= 0 do return "", .Timed_Out
			time.sleep(4 * time.Millisecond)
			continue
		}
		n := min(int(waiting), 64 << 10)
		resize(&c.line, from + n)
		got: u32
		if !win.ReadFile(c.from, raw_data(c.line[from:]), u32(n), &got, nil) do return "", .Unavailable
		resize(&c.line, from + int(got))
	}
}

// One request, one answer. Results live in the temporary allocator.
@(private)
exchange :: proc(c: ^Client, method, params: string, timeout: time.Duration, stop: ^bool) -> (result: json.Object, f: Fault) {
	c.id += 1
	send(c, fmt.tprintf(`{{"jsonrpc":"2.0","id":%d,"method":"%s","params":%s}}`, c.id, method, params)) or_return
	deadline := time.tick_add(time.tick_now(), timeout)
	if c.until != {} && time.tick_diff(c.until, deadline) > 0 do deadline = c.until
	line := read_line(c, deadline, stop) or_return
	val, err := json.parse(transmute([]u8)line, .JSON, true, context.temp_allocator)
	msg, is := val.(json.Object)
	if err != nil || !is || number_of(msg, "id") != int(c.id) do return nil, .Bad_Reply
	if e, bad := msg["error"].(json.Object); bad do return nil, number_of(e, "code") == -32000 ? .Unavailable : .Denied
	result, is = msg["result"].(json.Object)
	return result, is ? .None : .Bad_Reply
}

// Runs one read. After a fault that leaves the exchange out of step the helper is ended;
// the next request starts a fresh one.
@(private)
read :: proc(c: ^Client, tool, arguments: string, stop: ^bool) -> (val: json.Value, f: Fault) {
	params := fmt.tprintf(`{{"name":"orraenix_%s","arguments":%s}}`, tool, arguments)
	connect(c, stop) or_return
	c.calls += 1
	result, fault := exchange(c, "tools/call", params, c.call_timeout, stop)
	#partial switch fault {
	case .None, .Denied, .Refused:
	case:
		client_stop(c)
	}
	if fault != .None do return nil, fault
	list, _ := result["content"].(json.Array)
	if len(list) == 0 do return nil, .Bad_Reply
	first, is := list[0].(json.Object)
	if !is do return nil, .Bad_Reply
	text := text_of(first, "text")
	if failed, _ := result["isError"].(json.Boolean); bool(failed) do return nil, text == "INVALID_UTF8_BOUNDARY" ? .Cut_Letter : .Denied
	err: json.Error
	val, err = json.parse(transmute([]u8)text, .JSON, true, context.temp_allocator)
	return val, err == nil ? .None : .Bad_Reply
}

@(private)
quote :: proc(s: string) -> string {
	data, err := json.marshal(s, {}, context.temp_allocator)
	return err == nil ? string(data) : `""`
}
