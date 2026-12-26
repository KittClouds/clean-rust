// The two rooms over one Odin notebook store.
package orraenix_rooms

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import win "core:sys/windows"
import om "../../orraea-memory/src"

NOTEBOOK :: "notebook"
OWNER :: "orraenix-odin-rooms"
ACTOR :: om.Request_Actor{OWNER, NOTEBOOK}
PAGE :: 1000
LOCK_WAIT_MS :: 10_000

Rooms :: struct {
	store: ^om.Memory_Store,
	lock:  win.HANDLE,
}

Loaded :: struct {
	record:   om.Stored_Record,
	entry:    json.Object,
	is_entry: bool,
}

Row :: struct {
	id, revision, title: string,
}

why :: proc(e: om.Memory_Error) -> Err {
	#partial switch e {
	case .None:
		return nil
	case .Stale_Revision:
		return "STALE_REVISION: someone revised this entry first; read it again"
	case .Resource_Already_Exists:
		return "ALREADY_EXISTS: that id is taken; read it, then revise it or choose another id"
	case .Sqlite_Failure, .Vault_Failure:
		return "UNAVAILABLE: the notebook store did not answer; send the same call again"
	case .Permission_Denied, .Typed_Record_Not_Found, .Revision_Not_Found, .Resource_Not_Found:
		return "NOT_FOUND: no such entry or revision here"
	}
	return "REFUSED: the notebook store did not accept this"
}

// The vault under the store keeps its write position in memory, so two programs
// must never have it open together. Each call holds this lock from open to close.
rooms_open :: proc(root: string) -> (r: Rooms, err: Err) {
	if e := os.make_directory_all(root); e != nil && !os.is_dir(root) do return {}, "the notebook folder could not be made"
	path := win.utf8_to_wstring(strings.concatenate({root, "\\rooms.lock"}))
	for waited := 0;; waited += 20 {
		r.lock = win.CreateFileW(path, win.GENERIC_READ | win.GENERIC_WRITE, 0, nil, win.OPEN_ALWAYS, win.FILE_ATTRIBUTE_NORMAL, nil)
		if r.lock != win.INVALID_HANDLE_VALUE do break
		if win.GetLastError() != win.ERROR_SHARING_VIOLATION || waited >= LOCK_WAIT_MS {
			return {}, "UNAVAILABLE: the notebook store is busy; send the same call again"
		}
		win.Sleep(20)
	}
	e: om.Memory_Error
	r.store, e = om.memory_open(om.DEFAULT_MEMORY_CONFIG(root))
	if e != .None {
		win.CloseHandle(r.lock)
		return {}, "UNAVAILABLE: the notebook store did not open"
	}
	if om.can_actor_write(r.store, ACTOR, NOTEBOOK) != .None {
		_, e = om.create_domain(r.store, om.Domain_Definition{
			domain_id = NOTEBOOK, kind = .Scientist_Notebook, display_name = "Notebook", isolation = .Shared_Database,
			policy_version = 1, owner_principal_id = OWNER, owner_kind = .Service,
			idempotency_key = "orraenix-rooms-notebook-v1", commit_id = "orraenix-rooms-notebook-v1",
		})
		if e != .None {
			rooms_close(&r)
			return {}, "DENIED: this store has a notebook that belongs to another identity"
		}
	}
	return
}

rooms_close :: proc(r: ^Rooms) {
	om.memory_close(r.store)
	win.CloseHandle(r.lock)
	r^ = {}
}

load :: proc(r: ^Rooms, room: ^Room, id, revision: string) -> (out: Loaded, err: Err) {
	key := om.Record_Key{NOTEBOOK, local_name(room, id)}
	record, e := om.read_record(r.store, ACTOR, om.Record_Ref{key, revision})
	if e != .None do return {}, why(e)
	out.record = record
	out.entry, out.is_entry = parse_entry(room, id, record.payload)
	return
}

head_of :: proc(r: ^Rooms, local_id: string) -> string {
	head, _ := om.resource_head_rev(r.store, om.Record_Key{NOTEBOOK, local_id})
	return head
}

// Every id in the room with its current revision, in order.
ids :: proc(r: ^Rooms, room: ^Room) -> (rows: []Row, err: Err) {
	out: [dynamic]Row
	prefix := strings.concatenate({room.room, "-"})
	after := prefix
	for {
		page, e := om.list_records_after(r.store, ACTOR, NOTEBOOK, false, .Source, false, "", true, after, PAGE)
		if e != .None do return nil, why(e)
		for row in page {
			if !strings.has_prefix(row.key.local_id, prefix) do return out[:], nil
			id := row.key.local_id[len(prefix):]
			if row.access_tier == .Domain_Shared && check_id(id) do append(&out, Row{id, row.revision_id, row.title})
			after = row.key.local_id
		}
		if len(page) < PAGE do return out[:], nil
	}
}

arg :: proc(args: json.Object, name: string) -> (string, Err) {
	v := args[name]
	if json_null(v) do return "", fmt.aprintf("INVALID: %s is needed", name)
	s, ok := v.(json.String)
	if !ok || s == "" || len(s) > 512 do return "", fmt.aprintf("INVALID: %s must be 1 to 512 bytes of text", name)
	return s, nil
}

limit_of :: proc(args: json.Object) -> (int, Err) {
	v := args["limit"]
	if json_null(v) do return 25, nil
	n, ok := v.(json.Integer)
	if !ok || n < 1 || n > 100 do return 0, "INVALID: limit must be 1 to 100"
	return int(n), nil
}

id_of :: proc(room: ^Room, args: json.Object) -> (id: string, err: Err) {
	id = arg(args, "id") or_return
	// Accept the full notebook name as well, since that is what other tools show.
	if named, short := split_id(id); named == room do id = short
	if !check_id(id) do return "", fmt.aprintf("INVALID: id must be 3 to %d lowercase letters, digits or hyphens", ID_MAX)
	return
}

call :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	for k in args {
		if !among(k, {"action", "id", "entry", "expected_revision", "revision", "query", "filter", "after", "limit"}) {
			return nil, fmt.aprintf("INVALID: there is no argument called %s", k)
		}
	}
	switch arg(args, "action") or_return {
	case "list":
		return list(r, room, args)
	case "search":
		return search(r, room, args)
	case "read":
		return read(r, room, args)
	case "history":
		return history(r, room, args)
	case "add":
		return add(r, room, args)
	case "revise":
		return revise(r, room, args)
	}
	return nil, "INVALID: action must be list, search, read, history, add or revise"
}

brief :: proc(room: ^Room, row: Row, loaded: Loaded) -> json.Object {
	o := make(json.Object)
	o["id"] = row.id
	o["revision_id"] = row.revision
	o["title"] = row.title
	if !loaded.is_entry {
		o["edited_outside_room"] = true
		return o
	}
	for name in ([]string{"kind", "status", "novelty"}) {
		if v, has := loaded.entry[name]; has do o[name] = v
	}
	whole := str(loaded.entry, room.summary)
	short := cut(whole, 240)
	o["summary"] = strings.concatenate({short, "…"}) if len(short) < len(whole) else whole
	return o
}

list :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	most := limit_of(args) or_return
	filter: json.Object
	if v := args["filter"]; !json_null(v) {
		ok: bool
		filter, ok = v.(json.Object)
		if !ok do return nil, "INVALID: filter must be an object"
	}
	names: for name in filter {
		if name == "author" do continue
		for f in room.fields do if f.name == name && (f.type == .Choice || f.type == .Line) do continue names
		return nil, fmt.aprintf("INVALID: cannot filter on %s", name)
	}
	after := ""
	if !json_null(args["after"]) do after = arg(args, "after") or_return
	rows := make(json.Array)
	next: json.Value = json.Null{}
	scan: for row in ids(r, room) or_return {
		if row.id <= after do continue
		loaded := load(r, room, row.id, row.revision) or_return
		for name, wanted in filter {
			want, is_text := wanted.(json.String)
			if !is_text || !loaded.is_entry || name not_in loaded.entry || str(loaded.entry, name) != want do continue scan
		}
		if len(rows) == most {
			next = rows[most - 1].(json.Object)["id"]
			break
		}
		append(&rows, brief(room, row, loaded))
	}
	out = make(json.Object)
	out["room"] = room.name
	out["entries"] = rows
	out["next"] = next
	return
}

gather :: proc(b: ^strings.Builder, v: json.Value) {
	#partial switch x in v {
	case json.String:
		strings.write_byte(b, ' ')
		strings.write_string(b, x)
	case json.Array:
		for item in x do gather(b, item)
	case json.Object:
		for _, item in x do gather(b, item)
	}
}

search :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	Hit :: struct {
		found: int,
		row:   json.Object,
	}
	query := strings.to_lower(arg(args, "query") or_return)
	words := strings.fields(query)
	slice.sort(words)
	words = slice.unique(words)
	if len(words) == 0 do return nil, "INVALID: query is needed"
	most := limit_of(args) or_return
	hits: [dynamic]Hit
	for row in ids(r, room) or_return {
		loaded := load(r, room, row.id, row.revision) or_return
		b := strings.builder_make()
		fmt.sbprintf(&b, "%s %s", row.id, row.title)
		if loaded.is_entry do gather(&b, loaded.entry)
		else do strings.write_bytes(&b, loaded.record.payload)
		hay := strings.to_lower(strings.to_string(b))
		found := 0
		for w in words do if strings.contains(hay, w) do found += 1
		if found == 0 do continue
		o := brief(room, row, loaded)
		o["words_found"] = json.Integer(found)
		append(&hits, Hit{found, o})
	}
	slice.stable_sort_by(hits[:], proc(a, b: Hit) -> bool {return a.found > b.found})
	rows := make(json.Array)
	for h in hits[:min(len(hits), most)] do append(&rows, h.row)
	out = make(json.Object)
	out["room"] = room.name
	out["words"] = json.Integer(len(words))
	out["matches"] = json.Integer(len(hits))
	out["entries"] = rows
	return
}

read :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	id := id_of(room, args) or_return
	local_id := local_name(room, id)
	head := head_of(r, local_id)
	if head == "" do return nil, why(.Typed_Record_Not_Found)
	revision := head
	if !json_null(args["revision"]) do revision = arg(args, "revision") or_return
	loaded := load(r, room, id, revision) or_return
	out = make(json.Object)
	out["room"] = room.name
	out["id"] = id
	out["local_id"] = local_id
	out["revision_id"] = revision
	out["current_revision_id"] = head
	out["is_current"] = head == revision
	out["written_unix_ms"] = json.Integer(loaded.record.created_unix_ms)
	out["sha256"] = loaded.record.payload_digest
	out["authority"] = "proposed"
	if !loaded.is_entry {
		out["edited_outside_room"] = true
		out["text"] = string(loaded.record.payload)
		return
	}
	if cited, has := loaded.entry["evidence"].(json.Array); has {
		states := make(json.Array)
		for v in cited do append(&states, evidence_state(r, v.(json.Object)))
		out["evidence_now"] = states
	}
	if room.room == "evidence-ledger" do out["discoveries"] = discoveries_citing(r, local_id) or_return
	out["entry"] = loaded.entry
	return
}

// What has become of a cited record since it was cited. The entry keeps its own copy of the finding.
evidence_state :: proc(r: ^Rooms, cited: json.Object) -> json.Object {
	out := make(json.Object)
	local_id := str(cited, "local_id")
	out["local_id"] = local_id
	out["state"] = "not_readable_here"
	if str(cited, "domain") != NOTEBOOK do return out
	head := head_of(r, local_id)
	if head == "" do return out
	now, e := om.inspect_record(r.store, ACTOR, om.Record_Ref{{NOTEBOOK, local_id}, head})
	if e != .None do return out
	retired := now.lifecycle == .Withdrawn || now.lifecycle == .Superseded || now.lifecycle == .Rejected
	if room, id := split_id(local_id); room != nil {
		if loaded, bad := load(r, room, id, head); bad == nil && loaded.is_entry {
			status := str(loaded.entry, "status")
			retired |= status == "superseded" || status == "withdrawn"
		}
	}
	out["state"] = "retired" if retired else "revised" if head != str(cited, "revision_id") else "current"
	out["current_revision_id"] = head
	return out
}

discoveries_citing :: proc(r: ^Rooms, local_id: string) -> (out: json.Array, err: Err) {
	atlas := room_named("discovery-atlas")
	out = make(json.Array)
	for row in ids(r, atlas) or_return {
		loaded := load(r, atlas, row.id, row.revision) or_return
		cited, _ := loaded.entry["evidence"].(json.Array)
		for v in cited {
			if e := v.(json.Object); str(e, "local_id") == local_id && str(e, "domain") == NOTEBOOK {
				append(&out, brief(atlas, row, loaded))
				break
			}
		}
	}
	return
}

history :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	id := id_of(room, args) or_return
	revisions, e := om.record_history(r.store, ACTOR, om.Record_Key{NOTEBOOK, local_name(room, id)})
	if e != .None do return nil, why(e)
	rows := make(json.Array)
	for revision in revisions {
		loaded := load(r, room, id, revision) or_return
		o := brief(room, Row{id, revision, loaded.record.envelope.title}, loaded)
		o["written_unix_ms"] = json.Integer(loaded.record.created_unix_ms)
		if loaded.is_entry do o["author"] = loaded.entry["author"]
		append(&rows, o)
	}
	out = make(json.Object)
	out["room"] = room.name
	out["id"] = id
	out["revisions"] = rows
	return
}

copy_object :: proc(o: json.Object) -> json.Object {
	out := make(json.Object)
	for k, v in o do out[k] = v
	return out
}

// Pin every cited record to an exact revision and keep its title and hash.
// A link the entry already had keeps its copy, even when the record is gone.
pin :: proc(r: ^Rooms, input: ^json.Object, base: json.Object) -> Err {
	given, has := input["evidence"].(json.Array)
	if !has do return nil
	kept, _ := base["evidence"].(json.Array)
	pinned := make(json.Array)
	next: for v in given {
		o, is_object := v.(json.Object)
		if !is_object {
			append(&pinned, v)
			continue
		}
		item := copy_object(o)
		domain := str(item, "domain") if str(item, "domain") != "" else NOTEBOOK
		local_id := str(item, "local_id")
		if local_id == "" do return "INVALID: evidence needs local_id"
		revision := str(item, "revision_id")
		for kv in kept {
			k := kv.(json.Object)
			if str(k, "domain") != domain || str(k, "local_id") != local_id || str(k, "revision_id") != revision do continue
			for name in ([]string{"domain", "title", "sha256"}) do item[name] = k[name]
			append(&pinned, item)
			continue next
		}
		if domain != NOTEBOOK do return "INVALID: evidence added on the Odin side must be a record in the Odin notebook"
		missing := fmt.aprintf("NOT_FOUND: evidence %s is not a shared %s record", local_id, domain)
		if revision == "" do revision = head_of(r, local_id)
		if revision == "" do return missing
		found, e := om.inspect_record(r.store, ACTOR, om.Record_Ref{{NOTEBOOK, local_id}, revision})
		if e != .None || found.access_tier != .Domain_Shared do return missing
		item["domain"] = domain
		item["revision_id"] = revision
		item["title"] = one_line(found.title)
		item["sha256"] = found.payload_digest
		append(&pinned, item)
	}
	input["evidence"] = pinned
	return nil
}

add :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	id := id_of(room, args) or_return
	given, ok := args["entry"].(json.Object)
	if !ok do return nil, "INVALID: entry is needed"
	input := copy_object(given)
	if bad := pin(r, &input, nil); bad != nil do return nil, bad
	entry, bad := normalise(room, input)
	if bad != nil do return nil, fmt.aprintf("INVALID: %s", bad)
	ensure_front_page(r, room) or_return
	return store(r, room, id, "", entry)
}

revise :: proc(r: ^Rooms, room: ^Room, args: json.Object) -> (out: json.Object, err: Err) {
	id := id_of(room, args) or_return
	expected := arg(args, "expected_revision") or_return
	changes, ok := args["entry"].(json.Object)
	if !ok do return nil, "INVALID: entry is needed"
	if "author" not_in changes do return nil, "INVALID: author is needed: who is writing this version"
	base := load(r, room, id, expected) or_return
	if base.record.envelope.owner_principal_id != OWNER {
		return nil, "DENIED: this entry belongs to another identity; add your own and cite it"
	}
	merged := copy_object(base.entry)
	for k, v in changes do merged[k] = v
	if bad := pin(r, &merged, base.entry); bad != nil do return nil, bad
	entry, bad := normalise(room, merged)
	if bad != nil {
		return nil, fmt.aprintf("INVALID: %s%s", bad, "" if base.is_entry else " (this text was edited outside the room, so send the whole entry)")
	}
	if base.is_entry && string(render(room, id, entry)) == string(base.record.payload) {
		return nil, "INVALID: the entry already says exactly this"
	}
	return store(r, room, id, expected, entry)
}

store :: proc(r: ^Rooms, room: ^Room, id, previous: string, entry: json.Object) -> (out: json.Object, err: Err) {
	payload := render(room, id, entry)
	if len(payload) > spec.payload_limit {
		return nil, fmt.aprintf("INVALID: the stored entry would be %d bytes; the most is %d", len(payload), spec.payload_limit)
	}
	local_id := local_name(room, id)
	title := fmt.aprintf("%s · %s", room.name, str(entry, "title"))
	revision, replayed := publish(r, room, local_id, previous, title, room.schema_id, payload) or_return
	back := load(r, room, id, revision) or_return
	if string(back.record.payload) != string(payload) || !back.is_entry {
		return nil, "UNVERIFIED: the stored entry did not read back the same"
	}
	out = make(json.Object)
	out["room"] = room.name
	out["id"] = id
	out["local_id"] = local_id
	out["revision_id"] = revision
	out["current_revision_id"] = head_of(r, local_id)
	out["commit_id"] = back.record.created_commit_id
	out["sha256"] = back.record.payload_digest
	out["read_back"] = true
	out["replayed"] = replayed
	out["authority"] = "proposed"
	return
}

publish :: proc(r: ^Rooms, room: ^Room, local_id, previous, title, schema: string, payload: []u8) -> (revision: string, replayed: bool, err: Err) {
	revision = revision_of(room, local_id, previous, payload)
	records := [1]om.Record_Mutation{{
		key = {NOTEBOOK, local_id},
		revision_id = revision,
		expected_current_revision_id = previous,
		has_expected_current = previous != "",
		format_id = "text/utf-8",
		schema_id = schema,
		payload = payload,
		envelope = {
			schema_version = 1,
			lifecycle = .Proposed,
			access_tier = .Domain_Shared,
			owner_principal_id = OWNER,
			title = title,
			family_data = {family = .Collaborative, kind_label = "notebook_entry", author_id = OWNER},
		},
	}}
	receipt, e := om.publish(r.store, ACTOR, om.Typed_Change_Set{
		commit_id = strings.concatenate({"c-", revision}), idempotency_key = revision, records = records[:],
	})
	return revision, receipt.replayed, why(e)
}

// The note that names the room and says how to use it.
ensure_front_page :: proc(r: ^Rooms, room: ^Room) -> (made: bool, err: Err) {
	if head_of(r, room.room) != "" do return
	publish(r, room, room.room, "", room.name, "orraenix/room/v1", front_page(room)) or_return
	return true, nil
}

// Make both front pages, or bring them up to the present definition.
setup :: proc(r: ^Rooms) -> (out: json.Array, err: Err) {
	out = make(json.Array)
	for &room in spec.rooms {
		made := ensure_front_page(r, &room) or_return
		state := "made" if made else "unchanged"
		head := head_of(r, room.room)
		now, e := om.read_record(r.store, ACTOR, om.Record_Ref{{NOTEBOOK, room.room}, head})
		if e != .None do return nil, why(e)
		if page := front_page(&room); string(now.payload) != string(page) {
			publish(r, &room, room.room, head, room.name, "orraenix/room/v1", page) or_return
			state = "updated"
		}
		o := make(json.Object)
		o["room"] = room.name
		o["local_id"] = room.room
		o["front_page"] = state
		append(&out, o)
	}
	return
}

// Carrying entries between this notebook and the ORRÆNIX one.

Revision :: struct {
	room:                         ^Room,
	id, previous, revision: string,
}

// Every revision the room itself wrote, oldest first within an entry.
revisions :: proc(r: ^Rooms) -> (out: [dynamic]Revision, err: Err) {
	for &room in spec.rooms {
		for row in ids(r, &room) or_return {
			all, e := om.record_history(r.store, ACTOR, om.Record_Key{NOTEBOOK, local_name(&room, row.id)})
			if e != .None do return nil, why(e)
			previous := ""
			for revision in all {
				if strings.has_prefix(revision, "r-room-") do append(&out, Revision{&room, row.id, previous, revision})
				previous = revision
			}
		}
	}
	return
}

export :: proc(r: ^Rooms, wanted: []string) -> (out: json.Array, err: Err) {
	out = make(json.Array)
	want := make(map[string]bool)
	for w in wanted do want[w] = true
	for v in revisions(r) or_return {
		if v.revision not_in want do continue
		loaded := load(r, v.room, v.id, v.revision) or_return
		if !loaded.is_entry do continue
		o := make(json.Object)
		o["room"] = v.room.room
		o["local_id"] = local_name(v.room, v.id)
		o["previous"] = v.previous
		o["revision_id"] = v.revision
		o["payload"] = string(loaded.record.payload)
		append(&out, o)
	}
	return
}

// Take in revisions from the other notebook. Nothing is overwritten: a different
// history is reported and left alone on both sides.
import_lines :: proc(r: ^Rooms, lines: []json.Object) -> (out: json.Object, err: Err) {
	added, present := 0, 0
	differs := make(json.Array)
	for line in lines {
		local_id, previous, revision := str(line, "local_id"), str(line, "previous"), str(line, "revision_id")
		payload := transmute([]u8)str(line, "payload")
		room, id := split_id(local_id)
		if room == nil || room.room != str(line, "room") || !check_id(id) do return nil, "INVALID: name outside the room"
		entry, ok := parse_entry(room, id, payload)
		if !ok do return nil, "INVALID: not an entry this room wrote"
		if revision_of(room, local_id, previous, payload) != revision do return nil, "INVALID: the revision does not match its content"
		if _, missing := load(r, room, id, revision); missing == nil {
			present += 1
		} else if head_of(r, local_id) == previous {
			ensure_front_page(r, room) or_return
			store(r, room, id, previous, entry) or_return
			added += 1
		} else {
			o := make(json.Object)
			o["local_id"] = local_id
			o["revision_id"] = revision
			append(&differs, o)
		}
	}
	out = make(json.Object)
	out["added"] = json.Integer(added)
	out["present"] = json.Integer(present)
	out["differs"] = differs
	return
}
