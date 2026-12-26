// The Evidence Ledger and Discovery Atlas rooms of the Odin notebook, over MCP.
package orraenix_rooms

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"

MAX_REQUEST :: 256 * 1024
VERSION :: "0.1.0"
PROTOCOLS := [?]string{"2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"}
TOOLS := #load("../../../program-infrastructure/orraenix-rooms-v01/tools.json", string)
USAGE :: "usage: orraenix-rooms-odin serve|setup|revisions|export|import <store folder>"

read_all :: proc() -> []u8 {
	data: [dynamic]u8
	buf: [64 * 1024]u8
	for {
		n, err := os.read(os.stdin, buf[:])
		append(&data, ..buf[:n])
		if err != nil || n == 0 do return data[:]
	}
}

print :: proc(s: string) {
	bytes := transmute([]u8)s
	for len(bytes) > 0 {
		n, err := os.write(os.stdout, bytes)
		if err != nil do os.exit(3)
		bytes = bytes[n:]
	}
}

print_json :: proc(v: json.Value) {
	b := strings.builder_make()
	write_json(&b, v)
	strings.write_byte(&b, '\n')
	print(strings.to_string(b))
}

tool_call :: proc(root: string, params: json.Object) -> (text: string, bad: bool) {
	name := str(params, "name")
	room: ^Room
	for &r in spec.rooms do if r.tool == name do room = &r
	if room == nil do return "INVALID: unknown tool", true
	args, is_object := params["arguments"].(json.Object)
	if !is_object && !json_null(params["arguments"]) do return "INVALID: arguments must be an object", true
	rooms, err := rooms_open(root)
	if err != nil do return err.(string), true
	defer rooms_close(&rooms)
	out, failed := call(&rooms, room, args)
	if failed != nil do return failed.(string), true
	b := strings.builder_make()
	write_json(&b, out)
	return strings.to_string(b), false
}

// One request line in, one answer line out. A notification has no answer.
respond :: proc(root: string, line: []u8) -> string {
	b := strings.builder_make()
	v, err := json.parse(line, .JSON, true)
	if err != nil do return `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"invalid JSON"}}` + "\n"
	request, _ := v.(json.Object)
	id, has_id := request["id"]
	if !has_id do return ""
	strings.write_string(&b, `{"jsonrpc":"2.0","id":`)
	write_json(&b, id)
	params, _ := request["params"].(json.Object)
	switch str(request, "method") {
	case "initialize":
		version := str(params, "protocolVersion")
		if !among(version, PROTOCOLS[:]) do version = PROTOCOLS[0]
		fmt.sbprintf(&b, `,"result":{{"protocolVersion":"%s","capabilities":{{"tools":{{"listChanged":false}}}},"serverInfo":{{"name":"orraenix-rooms-odin","version":"%s"}}}}`, version, VERSION)
	case "ping":
		strings.write_string(&b, `,"result":{}`)
	case "tools/list":
		strings.write_string(&b, `,"result":`)
		strings.write_string(&b, strings.trim_space(TOOLS))
	case "tools/call":
		text, bad := tool_call(root, params)
		strings.write_string(&b, `,"result":{"content":[{"type":"text","text":`)
		quote(&b, text)
		strings.write_string(&b, `}],"isError":true}` if bad else `}],"isError":false}`)
	case "":
		strings.write_string(&b, `,"error":{"code":-32600,"message":"invalid request"}`)
	case:
		strings.write_string(&b, `,"error":{"code":-32601,"message":"method unavailable"}`)
	}
	strings.write_string(&b, "}\n")
	return strings.to_string(b)
}

serve :: proc(root: string) {
	pending := make([]u8, MAX_REQUEST)
	have := 0
	arena: virtual.Arena
	if virtual.arena_init_growing(&arena) != nil do os.exit(3)
	for {
		// Nothing outlives a call: the store is opened and closed inside it.
		end := -1
		for c, i in pending[:have] do if c == '\n' {
			end = i
			break
		}
		if end < 0 {
			if have == len(pending) {
				fmt.eprintln("request too large")
				os.exit(3)
			}
			n, err := os.read(os.stdin, pending[have:])
			if err != nil || n == 0 do return
			have += n
			continue
		}
		if line := strings.trim_space(string(pending[:end])); line != "" {
			context.allocator = virtual.arena_allocator(&arena)
			context.temp_allocator = context.allocator
			print(respond(root, transmute([]u8)line))
			virtual.arena_free_all(&arena)
		}
		copy(pending, pending[end + 1:have])
		have -= end + 1
	}
}

one_action :: proc(action, root: string) -> Err {
	input := ""
	if action == "export" || action == "import" do input = string(read_all())
	rooms := rooms_open(root) or_return
	defer rooms_close(&rooms)
	switch action {
	case "setup":
		print_json(setup(&rooms) or_return)
	case "revisions":
		b := strings.builder_make()
		for v in revisions(&rooms) or_return do fmt.sbprintf(&b, "%s\n", v.revision)
		print(strings.to_string(b))
	case "export":
		for row in export(&rooms, strings.fields(input)) or_return do print_json(row)
	case "import":
		lines: [dynamic]json.Object
		for line in strings.split_lines(input) {
			if line == "" do continue
			v, err := json.parse_string(line, .JSON, true)
			o, ok := v.(json.Object)
			if err != nil || !ok do return "a line is not JSON"
			append(&lines, o)
		}
		print_json(import_lines(&rooms, lines[:]) or_return)
	case:
		return USAGE
	}
	return nil
}

main :: proc() {
	if !load_spec() {
		fmt.eprintln("the room definition is not usable")
		os.exit(2)
	}
	if len(os.args) != 3 {
		fmt.eprintln(USAGE)
		os.exit(2)
	}
	if os.args[1] == "serve" {
		serve(os.args[2])
		return
	}
	if err := one_action(os.args[1], os.args[2]); err != nil {
		fmt.eprintln(err)
		os.exit(2)
	}
}
