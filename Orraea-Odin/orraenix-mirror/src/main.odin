package orraenix_mirror

import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import om "../../orraea-memory/src"

MIRROR_OWNER :: "orraenix-mirror-service-v1"
MIRROR_SCHEMA :: "orraenix/mirrored-source-record-v1"

str_field :: proc(obj: json.Object, key: string, fallback: string = "") -> string {
	v, ok := obj[key]
	if !ok do return fallback
	s, is_string := v.(json.String)
	if !is_string do return fallback
	return string(s)
}

uint_field :: proc(obj: json.Object, key: string) -> (u64, bool) {
	v, ok := obj[key]
	if !ok do return 0, false
	i, is_int := v.(json.Integer)
	if !is_int || i < 0 do return 0, false
	return u64(i), true
}

bytes_equal :: proc(a, b: []u8) -> bool {
	if len(a) != len(b) do return false
	for i in 0 ..< len(a) {
		if a[i] != b[i] do return false
	}
	return true
}

safe_family :: proc(name: string) -> om.Family {
	f, ok := om.family_parse(name)
	if ok do return f
	return .Source
}

source_identity_digest :: proc(domain_id, local_id, revision_id: string) -> string {
	joined := make([]u8, len(domain_id) + len(local_id) + len(revision_id) + 2, context.allocator)
	defer delete(joined)
	offset := 0
	copy(joined[offset:], transmute([]u8)domain_id)
	offset += len(domain_id)
	joined[offset] = 0
	offset += 1
	copy(joined[offset:], transmute([]u8)local_id)
	offset += len(local_id)
	joined[offset] = 0
	offset += 1
	copy(joined[offset:], transmute([]u8)revision_id)
	return om.sha256_hex(joined)
}

ensure_domain :: proc(s: ^om.Memory_Store, domain_id: string, kind: om.Domain_Kind) -> bool {
	commit_id := fmt.aprintf("mirror-domain-%s-v1", domain_id, allocator = context.temp_allocator)
	defer delete(commit_id, context.temp_allocator)
	_, err := om.create_domain(s, om.Domain_Definition{
		domain_id          = domain_id,
		kind               = kind,
		display_name       = fmt.aprintf("ORRAENIX mirrored %s", domain_id, allocator = context.temp_allocator),
		isolation          = .Shared_Database,
		policy_version     = 1,
		owner_principal_id = MIRROR_OWNER,
		owner_kind         = .Service,
		idempotency_key    = commit_id,
		commit_id          = commit_id,
	})
	return err == .None
}

mirror_one :: proc(s: ^om.Memory_Store, item: json.Object, payload_root: string) -> (unchanged, written: bool, err_text: string) {
	domain_id := str_field(item, "domain")
	if domain_id != "library" && domain_id != "notebook" do return false, false, "domain must be library or notebook"
	source_local_id := str_field(item, "source_local_id")
	source_revision_id := str_field(item, "source_revision_id")
	source_digest := str_field(item, "source_digest")
	payload_rel := str_field(item, "payload_file")
	title := str_field(item, "title", source_local_id)
	family_name := str_field(item, "family", "source")
	record_kind := str_field(item, "record_kind", "document")
	source_lifecycle := str_field(item, "lifecycle", "unknown")
	source_tier := str_field(item, "access_tier", "domain_shared")
	if len(source_local_id) == 0 || len(source_revision_id) == 0 || len(source_digest) != 64 || len(payload_rel) == 0 {
		return false, false, "missing source identity or digest"
	}
	if source_tier != "domain_shared" do return false, false, "refusing non-shared source record"

	payload_path := fmt.aprintf("%s\\%s", strings.trim_right(payload_root, "\\/"), payload_rel, allocator = context.temp_allocator)
	defer delete(payload_path, context.temp_allocator)
	payload, read_err := os.read_entire_file(payload_path, context.allocator)
	if read_err != nil do return false, false, "payload read failed"
	defer delete(payload)
	payload_length, has_payload_length := uint_field(item, "payload_length")
	if !has_payload_length || u64(len(payload)) != payload_length do return false, false, "payload length mismatch"
	actual_digest := om.sha256_hex(payload, context.temp_allocator)
	defer delete(actual_digest, context.temp_allocator)
	if actual_digest != source_digest do return false, false, "payload digest mismatch"

	identity := source_identity_digest(domain_id, source_local_id, source_revision_id)
	defer delete(identity)
	target_key := om.Record_Key{domain_id = domain_id, local_id = fmt.aprintf("mirror-%s", identity, allocator = context.temp_allocator)}
	defer delete(target_key.local_id, context.temp_allocator)
	target_revision := fmt.aprintf("r-mirror-%s", identity, allocator = context.temp_allocator)
	defer delete(target_revision, context.temp_allocator)
	target_ref := om.Record_Ref{key = target_key, revision_id = target_revision}

	if head, exists := om.resource_head_rev(s, target_key, context.temp_allocator); exists {
		defer delete(head, context.temp_allocator)
		if head != target_revision do return false, false, "target key exists with unexpected revision"
		prior, read_rec_err := om.read_record(s, om.Request_Actor{principal_id = MIRROR_OWNER, domain_id = domain_id}, target_ref, context.allocator)
		if read_rec_err != .None do return false, false, "existing target record failed readback"
		is_same := prior.payload_digest == source_digest && bytes_equal(prior.payload, payload)
		delete(prior.payload)
		om.record_envelope_destroy(&prior.envelope)
		if !is_same do return false, false, "immutable target content differs from pinned source"
		return true, false, ""
	}

	origin_uri := fmt.aprintf("orraenix://%s/%s@%s", domain_id, source_local_id, source_revision_id, allocator = context.temp_allocator)
	defer delete(origin_uri, context.temp_allocator)
	rationale := fmt.aprintf("Exact payload mirror; source lifecycle=%s; source owner=%s", source_lifecycle, str_field(item, "source_owner", "unavailable"), allocator = context.temp_allocator)
	defer delete(rationale, context.temp_allocator)
	format_id := "application/octet-stream"
	mutation := om.Record_Mutation{
		key          = target_key,
		revision_id  = target_revision,
		format_id    = format_id,
		schema_id    = MIRROR_SCHEMA,
		payload      = payload,
		envelope     = om.Record_Envelope{
			schema_version     = 1,
			lifecycle          = .Proposed,
			access_tier        = .Domain_Shared,
			owner_principal_id = MIRROR_OWNER,
			title              = title,
			family_data        = om.Family_Data{
				family           = safe_family(family_name),
				kind_label       = record_kind,
				rationale        = rationale,
				media_type       = format_id,
				external_key     = source_local_id,
				has_external_key = true,
				source_uri       = origin_uri,
				has_source_uri   = true,
				source_digest    = source_digest,
				has_source_digest = true,
			},
		},
	}
	commit_id := fmt.aprintf("mirror-commit-%s", identity, allocator = context.temp_allocator)
	defer delete(commit_id, context.temp_allocator)
	mutations := [1]om.Record_Mutation{mutation}
	_, pub_err := om.publish(s, om.Request_Actor{principal_id = MIRROR_OWNER, domain_id = domain_id}, om.Typed_Change_Set{
		commit_id       = commit_id,
		idempotency_key = commit_id,
		records         = mutations[:],
	})
	if pub_err != .None do return false, false, fmt.aprintf("Odin publish failed: %v", pub_err, allocator = context.temp_allocator)

	readback, back_err := om.read_record(s, om.Request_Actor{principal_id = MIRROR_OWNER, domain_id = domain_id}, target_ref, context.allocator)
	if back_err != .None do return false, false, "published record could not be read back"
	verified := readback.payload_digest == source_digest && bytes_equal(readback.payload, payload)
	delete(readback.payload)
	om.record_envelope_destroy(&readback.envelope)
	if !verified do return false, false, "exact byte/SHA readback failed"
	return false, true, ""
}

main :: proc() {
	if len(os.args) < 5 {
		fmt.eprintln("usage: orraenix-mirror apply <batch.json> <payload-root> <odin-store-root>")
		os.exit(2)
	}
	if os.args[1] != "apply" {
		fmt.eprintln("unsupported command")
		os.exit(2)
	}
	batch_path, payload_root, store_root := os.args[2], os.args[3], os.args[4]
	raw, read_err := os.read_entire_file(batch_path, context.allocator)
	if read_err != nil {
		fmt.eprintln("batch read failed")
		os.exit(2)
	}
	defer delete(raw)
	parsed, parse_err := json.parse(raw, .JSON, true, context.allocator)
	if parse_err != nil {
		fmt.eprintln("batch JSON invalid")
		os.exit(2)
	}
	defer json.destroy_value(parsed)
	root, is_object := parsed.(json.Object)
	if !is_object {
		fmt.eprintln("batch root must be object")
		os.exit(2)
	}
	version := str_field(root, "schema")
	if version != "orraenix.odin-mirror-batch/v1" {
		fmt.eprintln("unsupported batch schema")
		os.exit(2)
	}
	items_value, has_items := root["records"]
	items, is_array := items_value.(json.Array)
	if !has_items || !is_array {
		fmt.eprintln("batch records must be array")
		os.exit(2)
	}
	cfg := om.DEFAULT_MEMORY_CONFIG(store_root)
	s, open_err := om.memory_open(cfg)
	if open_err != .None || s == nil {
		fmt.eprintln("Odin mirror store open failed")
		os.exit(2)
	}
	defer om.memory_close(s)
	if !ensure_domain(s, "library", .Scientific_Library) || !ensure_domain(s, "notebook", .Scientist_Notebook) {
		fmt.eprintln("mirror domain initialization failed")
		os.exit(2)
	}
	imported := 0
	unchanged := 0
	for item_value in items {
		item, item_ok := item_value.(json.Object)
		if !item_ok {
			fmt.eprintln("batch item is not an object")
			os.exit(2)
		}
		same, new, item_err := mirror_one(s, item, payload_root)
		if len(item_err) > 0 {
			fmt.eprintln("mirror item rejected:", item_err)
			os.exit(3)
		}
		if same do unchanged += 1
		if new do imported += 1
	}
	fmt.printf("{{\"schema\":\"orraenix.odin-mirror-receipt/v1\",\"imported\":{},\"unchanged\":{},\"records\":{}}}\n", imported, unchanged, imported + unchanged)
}
