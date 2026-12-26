// The room definition and the one exact form an entry is stored in.
//
// rooms.json is shared with program-infrastructure/orraenix-rooms-v01, the
// ORRÆNIX side. Both must produce the same bytes for the same entry.
package orraenix_rooms

import "core:encoding/json"
import "core:fmt"
import "core:strings"
import om "../../orraea-memory/src"

LINE_MAX :: 300
TEXT_MAX :: 6000
RECORDS_MAX :: 12
FILES_MAX :: 32
BYTES_MAX :: i64(1) << 53
ID_MAX :: 80
OPEN :: "```orraenix-room\n"
CLOSE :: "\n```\n"
RECORD_KEYS := [?]string{"domain", "local_id", "revision_id", "title", "sha256", "finding"}
FILE_KEYS := [?]string{"path", "bytes", "sha256"}

// nil when it went well, otherwise what to tell the caller.
Err :: union {
	string,
}

Field_Type :: enum {
	Choice,
	Line,
	Text,
	Records,
	Files,
}

Field :: struct {
	name, label:  string,
	type:         Field_Type,
	required:     bool,
	values:       []string, // Choice
	unless:       string, // the field that decides whether this one is required
	unless_among: []string,
}

Room :: struct {
	tool, room, name, question, schema_id, summary, about: string,
	fields:                                                []Field,
}

Spec :: struct {
	rooms:         []Room,
	use:           string,
	payload_limit: int,
}

spec: Spec

// Read once, before any call. Everything here lives as long as the program.
load_spec :: proc() -> bool {
	root_v, err := json.parse(#load("../../../program-infrastructure/orraenix-rooms-v01/rooms.json"), .JSON, true)
	root, ok := root_v.(json.Object)
	if err != nil || !ok do return false
	list := root["rooms"].(json.Array) or_return
	spec.use = str(root, "use")
	spec.payload_limit = int(root["payload_limit"].(json.Integer) or_return)
	spec.rooms = make([]Room, len(list))
	for v, i in list {
		o := v.(json.Object) or_return
		fields := o["fields"].(json.Array) or_return
		r := Room{str(o, "tool"), str(o, "room"), str(o, "name"), str(o, "question"), str(o, "schema_id"), str(o, "summary"), str(o, "about"), make([]Field, len(fields))}
		for fv, j in fields {
			fo := fv.(json.Object) or_return
			f := Field{name = str(fo, "name"), label = str(fo, "label")}
			f.required, _ = fo["required"].(json.Boolean)
			switch str(fo, "type") {
			case "choice":
				f.type = .Choice
			case "line":
				f.type = .Line
			case "text":
				f.type = .Text
			case "records":
				f.type = .Records
			case "files":
				f.type = .Files
			case:
				return false
			}
			f.values = strs(fo["values"])
			if rule, has := fo["required_unless"].(json.Object); has {
				f.unless = str(rule, "field")
				f.unless_among = strs(rule["values"])
			}
			r.fields[j] = f
		}
		spec.rooms[i] = r
	}
	return len(spec.rooms) == 2
}

str :: proc(o: json.Object, key: string) -> string {
	s, _ := o[key].(json.String)
	return s
}

strs :: proc(v: json.Value) -> []string {
	list, _ := v.(json.Array)
	out := make([]string, len(list))
	for s, i in list do out[i], _ = s.(json.String)
	return out
}

among :: proc(s: string, list: []string) -> bool {
	for x in list do if x == s do return true
	return false
}

room_named :: proc(name: string) -> ^Room {
	for &r in spec.rooms do if r.room == name do return &r
	return nil
}

// A record in this notebook, seen as a room entry.
split_id :: proc(local_id: string) -> (room: ^Room, id: string) {
	for &r in spec.rooms {
		if strings.has_prefix(local_id, r.room) && strings.has_prefix(local_id[len(r.room):], "-") {
			return &r, local_id[len(r.room) + 1:]
		}
	}
	return nil, ""
}

local_name :: proc(room: ^Room, id: string) -> string {
	return strings.concatenate({room.room, "-", id})
}

revision_of :: proc(room: ^Room, local_id, previous: string, payload: []u8) -> string {
	joined := strings.join({"orraenix.room-revision/v1", room.room, local_id, previous, om.sha256_hex(payload)}, "\n")
	return strings.concatenate({"r-room-", om.sha256_hex(transmute([]u8)joined)})
}

check_id :: proc(id: string) -> bool {
	if len(id) < 3 || len(id) > ID_MAX || id[0] == '-' || id[len(id) - 1] == '-' do return false
	for i in 0 ..< len(id) {
		switch id[i] {
		case 'a' ..= 'z', '0' ..= '9', '-':
		case:
			return false
		}
	}
	return true
}

clean :: proc(name: string, value: json.Value, line: bool) -> (out: string, err: Err) {
	raw, ok := value.(json.String)
	if !ok do return "", fmt.aprintf("%s must be text", name)
	unified, _ := strings.replace_all(raw, "\r\n", "\n")
	s := strings.trim(unified, " \t\n")
	most := LINE_MAX if line else TEXT_MAX
	if len(s) > most do return "", fmt.aprintf("%s is %d bytes; the most is %d", name, len(s), most)
	for i in 0 ..< len(s) {
		c := s[i]
		if c == 0x7f || c < 0x20 && (line || c != '\n' && c != '\t') {
			return "", fmt.aprintf("%s has a character that is not allowed%s", name, " in one line" if line else "")
		}
	}
	return s, nil
}

is_digest :: proc(s: string) -> bool {
	if len(s) != 64 do return false
	for i in 0 ..< len(s) {
		switch s[i] {
		case '0' ..= '9', 'a' ..= 'f':
		case:
			return false
		}
	}
	return true
}

part :: proc(name: string, item: json.Object, key: string) -> (out: string, err: Err) {
	if key not_in item do return "", fmt.aprintf("%s needs %s", name, key)
	out = clean(fmt.aprintf("%s %s", name, key), item[key], true) or_return
	if out == "" do return "", fmt.aprintf("%s needs %s", name, key)
	return
}

items :: proc(f: Field, value: json.Value, most: int, keys: []string) -> (list: json.Array, err: Err) {
	ok: bool
	list, ok = value.(json.Array)
	if !ok do return nil, fmt.aprintf("%s must be a list", f.name)
	if len(list) > most do return nil, fmt.aprintf("%s has %d items; the most is %d", f.name, len(list), most)
	for v in list {
		item, is_object := v.(json.Object)
		if !is_object do return nil, fmt.aprintf("each item of %s must be an object", f.name)
		for k in item do if !among(k, keys) do return nil, fmt.aprintf("%s has no part called %s", f.name, k)
	}
	return
}

normalise_field :: proc(f: Field, value: json.Value) -> (out: json.Value, err: Err) {
	switch f.type {
	case .Choice:
		s, ok := value.(json.String)
		if !ok || !among(s, f.values) do return nil, fmt.aprintf("%s must be one of: %s", f.name, strings.join(f.values, ", "))
		return s, nil
	case .Line, .Text:
		return clean(f.name, value, f.type == .Line)
	case .Records:
		list := make(json.Array)
		for v in items(f, value, RECORDS_MAX, RECORD_KEYS[:]) or_return {
			o := make(json.Object)
			for key in RECORD_KEYS do o[key] = part(f.name, v.(json.Object), key) or_return
			if !is_digest(str(o, "sha256")) do return nil, fmt.aprintf("%s needs a sha256 of 64 lowercase hex characters", f.name)
			append(&list, o)
		}
		return list, nil
	case .Files:
		list := make(json.Array)
		for v in items(f, value, FILES_MAX, FILE_KEYS[:]) or_return {
			item := v.(json.Object)
			bytes, ok := item["bytes"].(json.Integer)
			if !ok || bytes < 0 || bytes > BYTES_MAX do return nil, fmt.aprintf("%s needs bytes as a whole number", f.name)
			o := make(json.Object)
			o["path"] = part(f.name, item, "path") or_return
			o["bytes"] = bytes
			if !is_digest(str(item, "sha256")) do return nil, fmt.aprintf("%s needs a sha256 of 64 lowercase hex characters", f.name)
			o["sha256"] = str(item, "sha256")
			append(&list, o)
		}
		return list, nil
	}
	return
}

is_empty :: proc(v: json.Value) -> bool {
	#partial switch x in v {
	case json.String:
		return x == ""
	case json.Array:
		return len(x) == 0
	}
	return v == nil
}

// Check an entry whose record links are already pinned, and bring it to its stored form.
normalise :: proc(room: ^Room, input: json.Object) -> (out: json.Object, err: Err) {
	unknown: for k in input {
		if k == "title" || k == "author" do continue
		for f in room.fields do if f.name == k do continue unknown
		return nil, fmt.aprintf("the %s has no field called %s", room.name, k)
	}
	out = make(json.Object)
	for name in ([]string{"title", "author"}) {
		value := input[name] if name in input else json.Value(json.String(""))
		s := clean(name, value, true) or_return
		if s == "" do return nil, fmt.aprintf("%s is required", name)
		out[name] = s
	}
	for f in room.fields {
		value := input[f.name]
		if json_null(value) do continue
		v := normalise_field(f, value) or_return
		if !is_empty(v) do out[f.name] = v
	}
	for f in room.fields {
		if f.name in out do continue
		if f.required do return nil, fmt.aprintf("%s is required", f.name)
		if f.unless != "" && !among(str(out, f.unless), f.unless_among) {
			return nil, fmt.aprintf("%s is required when %s is %s", f.name, f.unless, str(out, f.unless))
		}
	}
	return
}

json_null :: proc(v: json.Value) -> bool {
	if v == nil do return true
	_, is_null := v.(json.Null)
	return is_null
}

quote :: proc(b: ^strings.Builder, s: string) {
	strings.write_byte(b, '"')
	for i in 0 ..< len(s) {
		switch c := s[i]; c {
		case '"':
			strings.write_string(b, `\"`)
		case '\\':
			strings.write_string(b, `\\`)
		case '\n':
			strings.write_string(b, `\n`)
		case '\t':
			strings.write_string(b, `\t`)
		case 0 ..< 0x20:
			fmt.sbprintf(b, `\u%04x`, c)
		case:
			strings.write_byte(b, c)
		}
	}
	strings.write_byte(b, '"')
}

write_items :: proc(b: ^strings.Builder, list: json.Array, keys: []string) {
	strings.write_byte(b, '[')
	for v, i in list {
		if i > 0 do strings.write_byte(b, ',')
		strings.write_byte(b, '{')
		for key, j in keys {
			if j > 0 do strings.write_byte(b, ',')
			quote(b, key)
			strings.write_byte(b, ':')
			write_json(b, v.(json.Object)[key])
		}
		strings.write_byte(b, '}')
	}
	strings.write_byte(b, ']')
}

// Any value, for answers. Entries use write_items so their parts keep a fixed order.
write_json :: proc(b: ^strings.Builder, v: json.Value) {
	switch x in v {
	case json.Null:
		strings.write_string(b, "null")
	case json.Integer:
		strings.write_i64(b, x)
	case json.Float:
		fmt.sbprint(b, x)
	case json.Boolean:
		strings.write_string(b, "true" if x else "false")
	case json.String:
		quote(b, x)
	case json.Array:
		strings.write_byte(b, '[')
		for item, i in x {
			if i > 0 do strings.write_byte(b, ',')
			write_json(b, item)
		}
		strings.write_byte(b, ']')
	case json.Object:
		strings.write_byte(b, '{')
		first := true
		for key, item in x {
			if !first do strings.write_byte(b, ',')
			first = false
			quote(b, key)
			strings.write_byte(b, ':')
			write_json(b, item)
		}
		strings.write_byte(b, '}')
	case:
		strings.write_string(b, "null")
	}
}

spaced :: proc(s: string) -> string {
	out, _ := strings.replace_all(s, "_", " ")
	return out
}

// What a person reads in the notebook, then the exact entry on one line.
render :: proc(room: ^Room, id: string, entry: json.Object) -> []u8 {
	b := strings.builder_make()
	fmt.sbprintf(&b, "# %s\n\n%s · %s\n\n", str(entry, "title"), room.name, room.question)
	for f in room.fields {
		value := str(entry, f.name)
		if value == "" || (f.type != .Choice && f.type != .Line) do continue
		fmt.sbprintf(&b, "- %s: %s\n", f.label, spaced(value) if f.type == .Choice else value)
	}
	fmt.sbprintf(&b, "- Written by: %s\n- Authority: proposed\n", str(entry, "author"))
	for f in room.fields {
		value, has := entry[f.name]
		if !has || f.type == .Choice || f.type == .Line do continue
		fmt.sbprintf(&b, "\n## %s\n\n", f.label)
		if f.type == .Text {
			fmt.sbprintf(&b, "%s\n", value.(json.String))
			continue
		}
		for v in value.(json.Array) {
			r := v.(json.Object)
			if f.type == .Records {
				fmt.sbprintf(&b, "- %s (%s: %s at %s)\n", str(r, "finding"), str(r, "domain"), str(r, "local_id"), str(r, "revision_id"))
			} else {
				fmt.sbprintf(&b, "- %s (%d bytes, sha256 %s)\n", str(r, "path"), r["bytes"].(json.Integer), str(r, "sha256"))
			}
		}
	}
	strings.write_string(&b, "\n" + OPEN + `{"schema":`)
	quote(&b, room.schema_id)
	strings.write_string(&b, `,"id":`)
	quote(&b, id)
	for name in ([]string{"title", "author"}) {
		strings.write_byte(&b, ',')
		quote(&b, name)
		strings.write_byte(&b, ':')
		quote(&b, str(entry, name))
	}
	for f in room.fields {
		value, has := entry[f.name]
		if !has do continue
		strings.write_byte(&b, ',')
		quote(&b, f.name)
		strings.write_byte(&b, ':')
		#partial switch f.type {
		case .Records:
			write_items(&b, value.(json.Array), RECORD_KEYS[:])
		case .Files:
			write_items(&b, value.(json.Array), FILE_KEYS[:])
		case:
			quote(&b, value.(json.String))
		}
	}
	strings.write_string(&b, "}" + CLOSE)
	return b.buf[:]
}

// Read an entry back. ok is false when the text is no longer exactly what the room wrote.
parse_entry :: proc(room: ^Room, id: string, payload: []u8) -> (entry: json.Object, ok: bool) {
	body := string(payload)
	if !strings.has_suffix(body, CLOSE) do return
	body = body[:len(body) - len(CLOSE)]
	line := body[strings.last_index_byte(body, '\n') + 1:]
	raw_v, err := json.parse_string(line, .JSON, true)
	if err != nil do return
	raw := raw_v.(json.Object) or_return
	if str(raw, "schema") != room.schema_id || str(raw, "id") != id do return
	delete_key(&raw, "schema")
	delete_key(&raw, "id")
	found, bad := normalise(room, raw)
	if bad != nil || string(render(room, id, found)) != string(payload) do return
	return found, true
}

// A record title that fits on one line of an entry.
one_line :: proc(title: string) -> string {
	flat := transmute([]u8)strings.clone(title)
	for &c in flat do if c < 0x20 || c == 0x7f do c = ' '
	s := strings.trim(cut(string(flat), LINE_MAX), " ")
	return "untitled" if s == "" else s
}

// At most n bytes, never splitting a character.
cut :: proc(s: string, n: int) -> string {
	end := min(len(s), n)
	for end < len(s) && s[end] & 0xC0 == 0x80 do end -= 1
	return s[:end]
}

front_page :: proc(room: ^Room) -> []u8 {
	b := strings.builder_make()
	fmt.sbprintf(&b, "# %s\n\n%s\n\n%s\n\n## What an entry holds\n\n", room.name, room.question, room.about)
	for f in room.fields {
		fmt.sbprintf(&b, "- %s", f.label)
		if f.type == .Choice do fmt.sbprintf(&b, ": %s", spaced(strings.join(f.values, ", ")))
		strings.write_byte(&b, '\n')
	}
	fmt.sbprintf(&b, "\n## Adding to this room\n\nUse the tool %s. %s\n", room.tool, spec.use)
	return b.buf[:]
}
