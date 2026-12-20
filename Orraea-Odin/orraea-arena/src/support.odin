package orraea_arena

import "core:fmt"
import "core:c"
import "core:os"
import "core:strings"
import "core:time"
import om "../../orraea-memory/src"
import rr "../../orraea-recall/src"
import kv "../../kitsune-vault/src"

Arena_Store :: struct {
	root:  string,
	store: ^om.Memory_Store,
	actor: om.Request_Actor,
}

arena_store_open :: proc(tag, domain_id: string, kind: om.Domain_Kind, owner: string, inline_threshold_bytes: u64 = 512) -> (Arena_Store, bool) {
	root := fmt.aprintf("C:\\orraea-arena-target\\state-%s-%d", tag, time.to_unix_nanoseconds(time.now()), allocator = context.allocator)
	if os.exists(root) do _ = os.remove_all(root)
	if os.make_directory_all(root) != nil {
		delete(root)
		return {}, false
	}
	store, err := arena_store_init(root, domain_id, kind, owner, inline_threshold_bytes)
	delete(root)
	return store, err == .None
}

arena_store_open_empty :: proc(tag, actor_domain, actor_principal: string, inline_threshold_bytes: u64 = 0) -> (Arena_Store, bool) {
	root := fmt.aprintf("C:\\orraea-arena-target\\empty-%s-%d", tag, time.to_unix_nanoseconds(time.now()), allocator = context.allocator)
	if os.exists(root) do _ = os.remove_all(root)
	cfg := rr.recommended_recall_memory_config(root)
	cfg.inline_threshold_bytes = inline_threshold_bytes
	store, err := om.memory_open(cfg)
	if err != .None || store == nil {
		_ = os.remove_all(root)
		delete(root)
		return {}, false
	}
	out := Arena_Store{root = strings.clone(root, context.allocator), store = store,
		actor = om.Request_Actor{principal_id = strings.clone(actor_principal, context.allocator), domain_id = strings.clone(actor_domain, context.allocator)}}
	delete(root)
	return out, true
}

arena_store_init :: proc(root, domain_id: string, kind: om.Domain_Kind, owner: string, inline_threshold_bytes: u64 = 512) -> (Arena_Store, om.Memory_Error) {
	cfg := rr.recommended_recall_memory_config(root)
	cfg.inline_threshold_bytes = inline_threshold_bytes
	store, err := om.memory_open(cfg)
	if err != .None || store == nil {
		_ = os.remove_all(root)
		return {}, err
	}
	_, derr := om.create_domain(store, om.Domain_Definition{
		domain_id = domain_id,
		kind = kind,
		display_name = domain_id,
		isolation = .Shared_Database,
		policy_version = 1,
		owner_principal_id = owner,
		owner_kind = .Human,
		idempotency_key = fmt.tprintf("dom-%s", domain_id),
		commit_id = fmt.tprintf("dom-%s", domain_id),
	})
	if derr != .None {
		om.memory_close(store)
		_ = os.remove_all(root)
		return {}, derr
	}
	return Arena_Store{
		root = strings.clone(root, context.allocator),
		store = store,
		actor = om.Request_Actor{
			principal_id = strings.clone(owner, context.allocator),
			domain_id = strings.clone(domain_id, context.allocator),
		},
	}, .None
}

seed_rust_v1_bc1_fixture :: proc(root: string) -> bool {
	authority_dir := fmt.aprintf("%s\\authority", root, allocator = context.allocator)
	defer delete(authority_dir)
	if os.make_directory_all(authority_dir) != nil do return false
	db_path := fmt.aprintf("%s\\authority\\orraea_memory.sqlite", root, allocator = context.allocator)
	defer delete(db_path)
	cpath := strings.clone_to_cstring(db_path, context.allocator)
	defer delete(cpath)
	db: ^kv.SQLite3_DB = nil
	flags := c.int(kv.SQLITE_OPEN_READWRITE | kv.SQLITE_OPEN_CREATE | kv.SQLITE_OPEN_FULLMUTEX)
	if kv.sqlite3_open_v2(cpath, &db, flags, nil) != kv.SQLITE_OK || db == nil {
		if db != nil do kv.sqlite3_close_v2(db)
		return false
	}
	defer kv.sqlite3_close_v2(db)
	ddl: cstring = `
CREATE TABLE commit_log (commit_id TEXT PRIMARY KEY NOT NULL, idempotency_key TEXT NOT NULL UNIQUE, request_digest BLOB NOT NULL CHECK(length(request_digest) = 32), committed_unix_ms INTEGER NOT NULL CHECK(committed_unix_ms >= 0));
CREATE TABLE payload (payload_id INTEGER PRIMARY KEY, digest_algorithm TEXT NOT NULL CHECK(digest_algorithm = 'sha256'), digest BLOB NOT NULL CHECK(length(digest) = 32), byte_length INTEGER NOT NULL CHECK(byte_length >= 0), bytes BLOB NOT NULL, UNIQUE(digest_algorithm, digest), CHECK(byte_length = length(bytes)));
CREATE TABLE resource (resource_id TEXT PRIMARY KEY NOT NULL, current_revision_id TEXT NOT NULL);
CREATE TABLE revision (revision_id TEXT PRIMARY KEY NOT NULL, resource_id TEXT NOT NULL, payload_id INTEGER NOT NULL, format_id TEXT NOT NULL, schema_id TEXT NOT NULL, created_commit_id TEXT NOT NULL, created_unix_ms INTEGER NOT NULL CHECK(created_unix_ms >= 0), UNIQUE(resource_id, revision_id));
CREATE TABLE relation (relation_id TEXT PRIMARY KEY NOT NULL, relation_kind TEXT NOT NULL CHECK(relation_kind IN ('supersedes','depends_on','supports','contradicts')), from_resource_id TEXT NOT NULL, from_revision_id TEXT NOT NULL, to_resource_id TEXT NOT NULL, to_revision_id TEXT NOT NULL, created_commit_id TEXT NOT NULL, UNIQUE(relation_kind, from_resource_id, from_revision_id, to_resource_id, to_revision_id));
CREATE INDEX revision_by_resource ON revision(resource_id, created_unix_ms, revision_id);
CREATE INDEX relation_from ON relation(from_resource_id, from_revision_id, relation_kind, relation_id);
CREATE INDEX relation_to ON relation(to_resource_id, to_revision_id, relation_kind, relation_id);
CREATE TRIGGER payload_immutable_update BEFORE UPDATE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
CREATE TRIGGER payload_immutable_delete BEFORE DELETE ON payload BEGIN SELECT RAISE(ABORT, 'payload is immutable'); END;
CREATE TRIGGER revision_immutable_update BEFORE UPDATE ON revision BEGIN SELECT RAISE(ABORT, 'revision is immutable'); END;
CREATE TRIGGER revision_immutable_delete BEFORE DELETE ON revision BEGIN SELECT RAISE(ABORT, 'revision is immutable'); END;
CREATE TRIGGER relation_immutable_update BEFORE UPDATE ON relation BEGIN SELECT RAISE(ABORT, 'relation is immutable'); END;
CREATE TRIGGER relation_immutable_delete BEFORE DELETE ON relation BEGIN SELECT RAISE(ABORT, 'relation is immutable'); END;
CREATE TRIGGER commit_immutable_update BEFORE UPDATE ON commit_log BEGIN SELECT RAISE(ABORT, 'commit is immutable'); END;
CREATE TRIGGER commit_immutable_delete BEFORE DELETE ON commit_log BEGIN SELECT RAISE(ABORT, 'commit is immutable'); END;
PRAGMA user_version = 1;
`
	return kv.bc1_exec_sql(db, ddl) == .None
}

arena_store_close :: proc(s: ^Arena_Store) {
	if s == nil do return
	if s.store != nil {
		om.memory_close(s.store)
		s.store = nil
	}
	delete(s.actor.principal_id)
	delete(s.actor.domain_id)
	if len(s.root) > 0 {
		_ = os.remove_all(s.root)
		delete(s.root)
	}
	s^ = {}
}

arena_add_member :: proc(s: ^Arena_Store, principal: string, role: om.Member_Role, scopes: []string, tag: string) -> bool {
	if s == nil || s.store == nil do return false
	_, err := om.change_membership(s.store, s.actor, om.Membership_Change{
		event_id = fmt.tprintf("ev-%s-%s", tag, principal),
		domain_id = s.actor.domain_id,
		principal_id = principal,
		principal_kind = .Human,
		role = role,
		scopes = scopes,
		active = true,
		idempotency_key = fmt.tprintf("idem-%s-%s", tag, principal),
		commit_id = fmt.tprintf("commit-%s-%s", tag, principal),
	})
	return err == .None
}

arena_publish :: proc(
	s: ^Arena_Store,
	local_id, revision, expected_revision: string,
	family: om.Family,
	kind_label, lifecycle_name, access_name: string,
	title, payload, commit_id: string,
	fd: om.Family_Data = {},
	temporal_coordinates: []om.Temporal_Coordinate = nil,
) -> (om.Record_Ref, bool) {
	if s == nil || s.store == nil do return {}, false
	lifecycle := om.Lifecycle.Proposed
	if lifecycle_name == "working" do lifecycle = .Working
	if lifecycle_name == "withdrawn" do lifecycle = .Withdrawn
	tier := om.Access_Tier.Domain_Shared
	if access_name == "private" do tier = .Private
	if access_name == "sealed" do tier = .Sealed
	family_data := fd
	family_data.family = family
	family_data.kind_label = kind_label
	env := om.Record_Envelope{
		schema_version = 1,
		lifecycle = lifecycle,
		access_tier = tier,
		owner_principal_id = s.actor.principal_id,
		title = title,
		family_data = family_data,
	}
	if lifecycle == .Withdrawn {
		env.authority_rationale = "arena negative-result case"
		env.has_authority_rationale = true
	}
	mut := om.Record_Mutation{
		key = om.Record_Key{domain_id = s.actor.domain_id, local_id = local_id},
		revision_id = revision,
		expected_current_revision_id = expected_revision,
		has_expected_current = len(expected_revision) > 0,
		format_id = "text/utf-8",
		schema_id = "orraea/arena/v1",
		payload = transmute([]u8)payload,
		envelope = env,
		temporal_coordinates = temporal_coordinates,
	}
	muts := [1]om.Record_Mutation{mut}
	receipt, err := om.publish(s.store, s.actor, om.Typed_Change_Set{
		commit_id = commit_id,
		idempotency_key = commit_id,
		records = muts[:],
	})
	om.commit_receipt_destroy(&receipt)
	if err != .None do return {}, false
	return om.Record_Ref{key = om.Record_Key{domain_id = s.actor.domain_id, local_id = local_id}, revision_id = revision}, true
}

arena_publish_relation :: proc(s: ^Arena_Store, from, from_rev, to, to_rev, relation_kind, rationale, commit_id: string) -> bool {
	if s == nil || s.store == nil do return false
	rel := om.Memory_Relation_Input{
		relation_id = fmt.tprintf("rel-%s", commit_id),
		relation_kind = relation_kind,
		from = om.Record_Ref{key = om.Record_Key{s.actor.domain_id, from}, revision_id = from_rev},
		to = om.Record_Ref{key = om.Record_Key{s.actor.domain_id, to}, revision_id = to_rev},
		rationale = rationale,
	}
	receipt, err := om.publish(s.store, s.actor, om.Typed_Change_Set{
		commit_id = commit_id,
		idempotency_key = commit_id,
		relations = []om.Memory_Relation_Input{rel},
	})
	om.commit_receipt_destroy(&receipt)
	return err == .None
}

arena_engine_init :: proc(s: ^Arena_Store, provider: ^rr.Numerical_Plug_Provider = nil) -> ^rr.Recall_Engine {
	if s == nil || s.store == nil do return nil
	eng := rr.recall_engine_init(s.store)
	eng.plug = provider
	return eng
}
