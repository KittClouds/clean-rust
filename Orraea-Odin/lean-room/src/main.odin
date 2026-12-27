// The Lean room: a sealed place where agents can run Lean 4, have proofs checked and look up Mathlib, over MCP.
package lean_room

import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"

MAX_REQUEST :: 2 * 1024 * 1024
VERSION :: "0.2.0"
PROTOCOLS := [?]string{"2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"}
TOOLS := #load("tool.json", string)

print :: proc(s: string) {
	bytes := transmute([]u8)s
	for len(bytes) > 0 {
		n, err := os.write(os.stdout, bytes)
		if err != nil do os.exit(3)
		bytes = bytes[n:]
	}
}

to_json :: proc(v: any) -> string {
	data, err := json.marshal(v, {}, context.allocator)
	if err != nil do return `null`
	return string(data)
}

tool_call :: proc(room: ^Room, params: json.Object) -> (text: string, bad: bool) {
	name, _ := params["name"].(json.String)
	args, is_object := params["arguments"].(json.Object)
	if !is_object do return "INVALID: arguments must be an object", true
	switch name {
	case "orraenix_lean":
		answer, err := visit(room, args)
		if err != nil do return err.(string), true
		return to_json(answer), false
	case "orraenix_lean_search":
		answer, err := search(room, args)
		if err != nil do return err.(string), true
		return to_json(answer), false
	}
	return "INVALID: unknown tool", true
}

// One request line in, one answer line out. A notification has no answer.
respond :: proc(room: ^Room, line: string) -> string {
	v, err := json.parse_string(line, .JSON, true)
	if err != nil do return `{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"invalid JSON"}}` + "\n"
	request, _ := v.(json.Object)
	id, has_id := request["id"]
	if !has_id do return ""
	b := strings.builder_make()
	fmt.sbprintf(&b, `{{"jsonrpc":"2.0","id":%s,`, to_json(id))
	params, _ := request["params"].(json.Object)
	method, _ := request["method"].(json.String)
	switch method {
	case "initialize":
		version, _ := params["protocolVersion"].(json.String)
		known := false
		for p in PROTOCOLS do known ||= p == version
		if !known do version = PROTOCOLS[0]
		fmt.sbprintf(&b, `"result":{{"protocolVersion":"%s","capabilities":{{"tools":{{"listChanged":false}}}},"serverInfo":{{"name":"orraenix-lean","version":"%s"}}}}`, version, VERSION)
	case "ping":
		strings.write_string(&b, `"result":{}`)
	case "tools/list":
		fmt.sbprintf(&b, `"result":%s`, strings.trim_space(TOOLS))
	case "tools/call":
		text, bad := tool_call(room, params)
		fmt.sbprintf(&b, `"result":{{"content":[{{"type":"text","text":%s}}],"isError":%v}}`, to_json(text), bad)
	case "":
		strings.write_string(&b, `"error":{"code":-32600,"message":"invalid request"}`)
	case:
		strings.write_string(&b, `"error":{"code":-32601,"message":"method unavailable"}`)
	}
	strings.write_string(&b, "}\n")
	return strings.to_string(b)
}

serve :: proc(room: ^Room) {
	pending := make([]u8, MAX_REQUEST)
	have := 0
	arena: virtual.Arena
	if virtual.arena_init_growing(&arena) != nil do os.exit(3)
	for {
		end := strings.index_byte(string(pending[:have]), '\n')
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
			print(respond(room, line))
			virtual.arena_free_all(&arena)
		}
		copy(pending, pending[end + 1:have])
		have -= end + 1
	}
}

main :: proc() {
	if len(os.args) != 3 || os.args[1] != "serve" {
		fmt.eprintln("usage: lean-room serve <install folder>")
		os.exit(2)
	}
	room, err := room_open(os.args[2])
	if err != nil {
		fmt.eprintln(err)
		os.exit(2)
	}
	serve(&room)
}
