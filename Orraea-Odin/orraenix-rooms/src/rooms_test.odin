// What the program check cannot reach from outside: a cited record that its owner withdrew.
// Everything else is in program-infrastructure/orraenix-rooms-v01/check.py, which runs both programs.
package orraenix_rooms

import "core:encoding/json"
import "core:mem/virtual"
import "core:os"
import "core:testing"
import om "../../orraea-memory/src"

note :: proc(r: ^Rooms, state: om.Lifecycle, revision, previous: string) -> om.Memory_Error {
	records := [1]om.Record_Mutation{{
		key = {NOTEBOOK, "some-run"}, revision_id = revision,
		expected_current_revision_id = previous, has_expected_current = previous != "",
		format_id = "text/utf-8", schema_id = "test/v1", payload = transmute([]u8)revision,
		envelope = {
			schema_version = 1, lifecycle = state, access_tier = .Domain_Shared, owner_principal_id = OWNER, title = "Some\nrun",
			authority_rationale = "wrong input", has_authority_rationale = previous != "",
			family_data = {family = .Collaborative, kind_label = "notebook_entry", author_id = OWNER},
		},
	}}
	_, e := om.publish(r.store, ACTOR, om.Typed_Change_Set{commit_id = revision, idempotency_key = revision, records = records[:]})
	return e
}

@(test)
a_discovery_outlives_a_withdrawn_record :: proc(t: ^testing.T) {
	arena: virtual.Arena
	testing.expect(t, virtual.arena_init_growing(&arena) == nil)
	defer virtual.arena_destroy(&arena)
	context.allocator = virtual.arena_allocator(&arena)
	testing.expect(t, load_spec())
	root, _ := os.make_directory_temp("", "rooms-*", context.allocator)
	defer os.remove_all(root)
	r, err := rooms_open(root)
	testing.expect(t, err == nil)
	defer rooms_close(&r)
	testing.expect_value(t, note(&r, .Proposed, "r1", ""), om.Memory_Error.None)

	ask :: proc(r: ^Rooms, text: string) -> (json.Object, Err) {
		v, _ := json.parse_string(text, .JSON, true)
		return call(r, room_named("discovery-atlas"), v.(json.Object))
	}
	_, err = ask(&r, `{"action":"add","id":"kept","entry":{"title":"t","author":"a","kind":"limit","status":"open","statement":"s","novelty":"unassessed","limits":"l","review":"none","evidence":[{"local_id":"some-run","finding":"f"}]}}`)
	testing.expect_value(t, err, nil)
	READ :: `{"action":"read","id":"kept"}`
	before, _ := ask(&r, READ)
	testing.expect_value(t, str(before["evidence_now"].(json.Array)[0].(json.Object), "state"), "current")
	testing.expect_value(t, str(before["entry"].(json.Object)["evidence"].(json.Array)[0].(json.Object), "title"), "Some run")

	testing.expect_value(t, note(&r, .Withdrawn, "r2", "r1"), om.Memory_Error.None)
	after, _ := ask(&r, READ)
	testing.expect_value(t, str(after["evidence_now"].(json.Array)[0].(json.Object), "state"), "retired")
	testing.expect_value(t, str(after, "sha256"), str(before, "sha256"))
}
