package orraea_memory

import "core:c"
import "core:crypto/hash"
import "core:encoding/hex"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:sync"
import "core:time"
import "core:unicode/utf8"
import kv "../../kitsune-vault/src"
import ps "../../pharos-substrate/src"

// ── Time, Digest & Identity Helpers ───────────────────────────────────────────

now_unix_ms :: proc() -> u64 {
	ns := time.to_unix_nanoseconds(time.now())
	if ns <= 0 do return 0
	return u64(ns / 1_000_000)
}

sha256_bytes :: proc(data: []u8) -> [32]u8 {
	out: [32]u8
	hash.hash_bytes_to_buffer(.SHA256, data, out[:])
	return out
}

sha256_hex :: proc(data: []u8, allocator := context.allocator) -> string {
	d := sha256_bytes(data)
	return string(hex.encode(d[:], allocator))
}

blake3_hex :: proc(data: []u8, allocator := context.allocator) -> string {
	d := ps.blake3_hash(data)
	return string(hex.encode(d[:], allocator))
}

physical_id :: proc(k: Record_Key, allocator := context.allocator) -> string {
	return fmt.aprintf("%s::%s", k.domain_id, k.local_id, allocator = allocator)
}

split_physical :: proc(phys: string, allocator := context.allocator) -> (Record_Key, bool) {
	idx := strings.index(phys, "::")
	if idx <= 0 || idx + 2 >= len(phys) do return {}, false
	return Record_Key{
		domain_id = strings.clone(phys[:idx], allocator),
		local_id  = strings.clone(phys[idx + 2:], allocator),
	}, true
}

valid_id :: proc(s: string) -> bool {
	if len(s) == 0 || len(s) > MAX_ID_BYTES do return false
	for i := 0; i < len(s); i += 1 {
		if s[i] == 0 do return false
	}
	return true
}

valid_label :: proc(s: string) -> bool {
	if len(s) == 0 || len(s) > MAX_LABEL_BYTES do return false
	for i := 0; i < len(s); i += 1 {
		if s[i] == 0 do return false
	}
	return true
}

utf8_is_boundary_in_slice :: proc "contextless" (b: []u8, off: u64) -> bool {
	if off == 0 || off == u64(len(b)) do return true
	if off > u64(len(b)) do return false
	return (b[int(off)] & 0xC0) != 0x80
}

valid_hex_64 :: proc(s: string) -> bool {
	if len(s) != 64 do return false
	for i := 0; i < len(s); i += 1 {
		c := s[i]
		if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')) {
			return false
		}
	}
	return true
}

@(private)
put_len_bytes :: proc(ctx: ^hash.Context, data: []u8) {
	n := u64(len(data))
	be := [8]u8{
		u8(n >> 56), u8(n >> 48), u8(n >> 40), u8(n >> 32),
		u8(n >> 24), u8(n >> 16), u8(n >> 8), u8(n),
	}
	hash.update(ctx, be[:])
	if len(data) > 0 do hash.update(ctx, data)
}

@(private)
put_len_str :: #force_inline proc(ctx: ^hash.Context, s: string) {
	put_len_bytes(ctx, transmute([]u8)s)
}

@(private)
compute_change_request_digest :: proc(c: Typed_Change_Set) -> [32]u8 {
	ctx: hash.Context
	hash.init(&ctx, .SHA256)
	put_len_str(&ctx, "orraea-typed-change-v1")
	put_len_str(&ctx, c.commit_id)
	for r in c.records {
		put_len_str(&ctx, r.key.domain_id)
		put_len_str(&ctx, r.key.local_id)
		put_len_str(&ctx, r.revision_id)
		if r.has_expected_current {
			hash.update(&ctx, []u8{1})
			put_len_str(&ctx, r.expected_current_revision_id)
		} else {
			hash.update(&ctx, []u8{0})
		}
		put_len_str(&ctx, r.format_id)
		put_len_str(&ctx, r.schema_id)
		put_len_bytes(&ctx, r.payload)
		env_json := encode_record_envelope_json(r.envelope, context.allocator)
		put_len_str(&ctx, env_json)
		delete(env_json)
		for sb in r.source_bindings {
			put_len_str(&ctx, sb.binding_id)
			put_len_str(&ctx, sb.occurrence_id)
			put_len_str(&ctx, sb.source.key.domain_id)
			put_len_str(&ctx, sb.source.key.local_id)
			put_len_str(&ctx, sb.source.revision_id)
			rng := fmt.aprintf("%d:%d:%d:%s", sb.byte_start, sb.byte_end, int(sb.coordinate_kind), sb.evidence_role)
			put_len_str(&ctx, rng)
			delete(rng)
		}
		for tc in r.temporal_coordinates {
			ts := fmt.aprintf("%s:%s:%s:%s", tc.coordinate_id, temporal_axis_str(tc.axis), tc.calendar_id, temporal_precision_str(tc.precision))
			put_len_str(&ctx, ts)
			delete(ts)
		}
	}
	for rel in c.relations {
		put_len_str(&ctx, rel.relation_id)
		put_len_str(&ctx, rel.relation_kind)
		put_len_str(&ctx, rel.from.key.domain_id)
		put_len_str(&ctx, rel.from.key.local_id)
		put_len_str(&ctx, rel.from.revision_id)
		put_len_str(&ctx, rel.to.key.domain_id)
		put_len_str(&ctx, rel.to.key.local_id)
		put_len_str(&ctx, rel.to.revision_id)
		put_len_str(&ctx, rel.rationale)
	}
	for g in c.cross_domain_grants {
		gs := fmt.aprintf("%s:%s:%s:%s:%s:%d:%s", g.grant_id, g.source_domain_id, g.target_domain_id, g.principal_id, cross_domain_perm_str(g.permission), 1 if g.active else 0, g.event_id)
		put_len_str(&ctx, gs)
		delete(gs)
	}
	for er in c.external_references {
		es := fmt.aprintf("%s:%s:%s:%s:%s:%s:%s:%s", er.reference_id, er.event_id, er.target.key.domain_id, er.target.key.local_id, er.target.revision_id, er.authorization_digest, er.resolver_id, ext_ref_state_str(er.state))
		put_len_str(&ctx, es)
		delete(es)
	}
	for lm in c.legacy_mappings {
		put_len_str(&ctx, lm.source_system)
		put_len_str(&ctx, lm.source_key)
		put_len_str(&ctx, lm.target.domain_id)
		put_len_str(&ctx, lm.target.local_id)
		put_len_str(&ctx, lm.status)
		put_len_str(&ctx, lm.rationale)
	}
	out: [32]u8
	hash.final(&ctx, out[:])
	return out
}

// ── Prepared Statement Cache ──────────────────────────────────────────────────

@(private)
stmt_prepare :: proc(db: ^kv.SQLite3_DB, sql: cstring) -> (^kv.SQLite3_Stmt, bool) {
	s: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, sql, -1, &s, nil) != kv.SQLITE_OK do return nil, false
	return s, true
}

@(private)
stmt_reset :: #force_inline proc(s: ^kv.SQLite3_Stmt) {
	if s != nil {
		kv.sqlite3_reset(s)
		kv.sqlite3_clear_bindings(s)
	}
}

@(private)
stmt_cache_init :: proc(db: ^kv.SQLite3_DB) -> (Stmt_Cache, bool) {
	sc: Stmt_Cache
	ok := true

	prepare_one := proc(db: ^kv.SQLite3_DB, dst: ^^kv.SQLite3_Stmt, sql: cstring, ok_flag: ^bool) {
		if !ok_flag^ do return
		s, s_ok := stmt_prepare(db, sql)
		if !s_ok {
			ok_flag^ = false
			return
		}
		dst^ = s
	}

	prepare_one(db, &sc.check_idempotency, "SELECT request_digest, committed_unix_ms, commit_id FROM commit_log WHERE idempotency_key=?1;", &ok)
	prepare_one(db, &sc.insert_commit_log, "INSERT INTO commit_log(commit_id, idempotency_key, request_digest, committed_unix_ms) VALUES(?1,?2,?3,?4);", &ok)
	prepare_one(db, &sc.get_resource_head, "SELECT current_revision_id FROM resource WHERE resource_id=?1;", &ok)
	prepare_one(db, &sc.lookup_payload_sha256, "SELECT payload_id, byte_length, blake3_root, storage_mode, bc0_pack_id, bc0_offset, bc0_frame_len, bc0_bao_id, bc0_bao_offset, vault_payload_id, bytes FROM payload WHERE digest_algorithm='sha256' AND digest=?1;", &ok)
	prepare_one(db, &sc.insert_payload_meta, "INSERT INTO payload(digest_algorithm, digest, blake3_root, byte_length, storage_mode, bc0_pack_id, bc0_offset, bc0_frame_len, bc0_bao_id, bc0_bao_offset, vault_payload_id, bytes) VALUES('sha256',?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11);", &ok)
	prepare_one(db, &sc.read_typed_meta, "SELECT domain_id, local_id, family, schema_version, lifecycle, access_tier, owner_principal_id, branch_id, title, family_data_json FROM typed_record WHERE resource_id=?1 AND revision_id=?2;", &ok)
	prepare_one(db, &sc.read_typed_access, "SELECT current.access_tier, current.owner_principal_id, historical.access_tier, historical.owner_principal_id FROM resource r JOIN typed_record current ON current.resource_id=r.resource_id AND current.revision_id=r.current_revision_id JOIN typed_record historical ON historical.resource_id=r.resource_id AND historical.revision_id=?2 WHERE r.resource_id=?1;", &ok)
	prepare_one(db, &sc.read_rev_payload_meta, "SELECT r.format_id, r.schema_id, r.created_commit_id, r.created_unix_ms, p.payload_id, p.digest, p.blake3_root, p.byte_length, p.storage_mode, p.bc0_pack_id, p.bc0_offset, p.bc0_frame_len, p.bc0_bao_id, p.bc0_bao_offset, p.vault_payload_id, p.bytes FROM revision r JOIN payload p ON p.payload_id=r.payload_id WHERE r.resource_id=?1 AND r.revision_id=?2;", &ok)
	prepare_one(db, &sc.active_member_role, "SELECT role, scopes_json FROM membership_event m WHERE domain_id=?1 AND principal_id=?2 AND event_seq=(SELECT max(x.event_seq) FROM membership_event x WHERE x.domain_id=m.domain_id AND x.principal_id=m.principal_id) AND active=1;", &ok)
	prepare_one(db, &sc.domain_kind_mode, "SELECT domain_kind, isolation_mode FROM domain WHERE domain_id=?1;", &ok)
	prepare_one(db, &sc.cross_domain_grant, "SELECT coalesce((SELECT active FROM cross_domain_grant_event WHERE source_domain_id=?1 AND target_domain_id=?2 AND principal_id=?3 AND permission=?4 ORDER BY event_seq DESC LIMIT 1), 0);", &ok)
	prepare_one(db, &sc.read_maintained, "SELECT artifact_key, domain_id, resource_id, revision_id, artifact_kind, maintenance_state, evidential_state, stale_reason, input_digest, access_tier, owner_principal_id, branch_id, holder_id, disclosure_ordinal, updated_unix_ms, commit_id FROM maintained_artifact_state WHERE domain_id=?1 AND artifact_key=?2;", &ok)

	if !ok {
		stmt_cache_destroy(&sc)
		return {}, false
	}
	return sc, true
}

@(private)
stmt_cache_destroy :: proc(sc: ^Stmt_Cache) {
	fin :: proc(s: ^^kv.SQLite3_Stmt) {
		if s^ != nil {
			kv.sqlite3_finalize(s^)
			s^ = nil
		}
	}
	fin(&sc.check_idempotency)
	fin(&sc.insert_commit_log)
	fin(&sc.get_resource_head)
	fin(&sc.lookup_payload_sha256)
	fin(&sc.insert_payload_meta)
	fin(&sc.read_typed_meta)
	fin(&sc.read_typed_access)
	fin(&sc.read_rev_payload_meta)
	fin(&sc.active_member_role)
	fin(&sc.domain_kind_mode)
	fin(&sc.cross_domain_grant)
	fin(&sc.read_maintained)
}

// ── In-Memory Flat Reverse Dependency Adjacency ───────────────────────────────

@(private)
cached_edge_destroy :: proc(e: ^Cached_Dep_Edge) {
	delete(e.edge_id)
	delete(e.domain_id)
	delete(e.dependent_kind)
	delete(e.dependent_phys)
	delete(e.dependent_domain)
	delete(e.dependent_local)
	delete(e.dependent_revision_id)
	delete(e.target_phys)
	delete(e.target_domain)
	delete(e.target_local)
	delete(e.target_revision_id)
	delete(e.target_domain_scope)
	delete(e.negative_predicate)
	delete(e.created_commit_id)
	e^ = {}
}

@(private)
rev_adj_destroy :: proc(idx: ^Reverse_Dep_Index) {
	for &e in idx.edges do cached_edge_destroy(&e)
	delete(idx.edges)
	for k, _ in idx.edge_id_to_idx do delete(k)
	delete(idx.edge_id_to_idx)
	for k, arr in idx.by_target_phys {
		delete(k)
		delete(arr)
	}
	delete(idx.by_target_phys)
	for k, arr in idx.by_dep_phys {
		delete(k)
		delete(arr)
	}
	delete(idx.by_dep_phys)
	for k, arr in idx.neg_by_scope {
		delete(k)
		delete(arr)
	}
	delete(idx.neg_by_scope)
	idx^ = {}
}

@(private)
rev_adj_add_edge :: proc(idx: ^Reverse_Dep_Index, rec: Dependency_Edge_Record) {
	dep_phys := physical_id(rec.dependent_key, context.allocator)
	tgt_phys := physical_id(rec.target_key, context.allocator) if rec.has_target_key else strings.clone("", context.allocator)

	// If existing edge_id was registered, deactivate old slot logically so replace behaves identically to SQLite INSERT OR REPLACE
	if old_i, exists := idx.edge_id_to_idx[rec.edge_id]; exists {
		idx.edges[old_i].active = false
	}

	ce := Cached_Dep_Edge{
		edge_id                 = strings.clone(rec.edge_id, context.allocator),
		domain_id               = strings.clone(rec.domain_id, context.allocator),
		dependent_kind          = strings.clone(rec.dependent_kind, context.allocator),
		dependent_phys          = dep_phys,
		dependent_domain        = strings.clone(rec.dependent_key.domain_id, context.allocator),
		dependent_local         = strings.clone(rec.dependent_key.local_id, context.allocator),
		dependent_revision_id   = strings.clone(rec.dependent_revision_id, context.allocator),
		dep_role                = rec.dep_role,
		pin_mode                = rec.pin_mode,
		target_phys             = tgt_phys,
		has_target_key          = rec.has_target_key,
		target_domain           = strings.clone(rec.target_key.domain_id, context.allocator) if rec.has_target_key else strings.clone("", context.allocator),
		target_local            = strings.clone(rec.target_key.local_id, context.allocator) if rec.has_target_key else strings.clone("", context.allocator),
		target_revision_id      = strings.clone(rec.target_revision_id, context.allocator) if rec.has_target_revision_id else strings.clone("", context.allocator),
		has_target_revision_id  = rec.has_target_revision_id,
		target_domain_scope     = strings.clone(rec.target_domain_scope, context.allocator) if rec.has_target_domain_scope else strings.clone("", context.allocator),
		has_target_domain_scope = rec.has_target_domain_scope,
		target_family           = rec.target_family,
		has_target_family       = rec.has_target_family,
		negative_predicate      = strings.clone(rec.negative_predicate, context.allocator) if rec.has_negative_predicate else strings.clone("", context.allocator),
		has_negative_predicate  = rec.has_negative_predicate,
		expected_absence_count  = rec.expected_absence_count,
		has_expected_absence    = rec.has_expected_absence,
		policy_version          = rec.policy_version,
		active                  = rec.active,
		created_commit_id       = strings.clone(rec.created_commit_id, context.allocator),
	}

	e_idx := len(idx.edges)
	append(&idx.edges, ce)
	if !(rec.edge_id in idx.edge_id_to_idx) {
		idx.edge_id_to_idx[strings.clone(rec.edge_id, context.allocator)] = e_idx
	} else {
		idx.edge_id_to_idx[rec.edge_id] = e_idx
	}

	if !rec.active do return

	if rec.has_target_key {
		tk_key := fmt.aprintf("%s|%s", rec.domain_id, tgt_phys, allocator = context.allocator)
		if arr, ok := idx.by_target_phys[tk_key]; ok {
			delete(tk_key)
			append(&arr, e_idx)
			// update map entry with resized dynamic array header
			// Look up existing key pointer
			for k, _ in idx.by_target_phys {
				if fmt.tprintf("%s|%s", rec.domain_id, tgt_phys) == k {
					idx.by_target_phys[k] = arr
					break
				}
			}
		} else {
			dyn := make([dynamic]int, 0, 4, context.allocator)
			append(&dyn, e_idx)
			idx.by_target_phys[tk_key] = dyn
		}
	}

	{
		dp_key := fmt.aprintf("%s|%s|%s", rec.domain_id, dep_phys, rec.dependent_revision_id, allocator = context.allocator)
		if arr, ok := idx.by_dep_phys[dp_key]; ok {
			delete(dp_key)
			append(&arr, e_idx)
			for k, _ in idx.by_dep_phys {
				if fmt.tprintf("%s|%s|%s", rec.domain_id, dep_phys, rec.dependent_revision_id) == k {
					idx.by_dep_phys[k] = arr
					break
				}
			}
		} else {
			dyn := make([dynamic]int, 0, 4, context.allocator)
			append(&dyn, e_idx)
			idx.by_dep_phys[dp_key] = dyn
		}
	}

	if rec.dep_role == .Negative_Absence && rec.has_target_domain_scope {
		sc_key := fmt.aprintf("%s|%s", rec.domain_id, rec.target_domain_scope, allocator = context.allocator)
		if arr, ok := idx.neg_by_scope[sc_key]; ok {
			delete(sc_key)
			append(&arr, e_idx)
			for k, _ in idx.neg_by_scope {
				if fmt.tprintf("%s|%s", rec.domain_id, rec.target_domain_scope) == k {
					idx.neg_by_scope[k] = arr
					break
				}
			}
		} else {
			dyn := make([dynamic]int, 0, 4, context.allocator)
			append(&dyn, e_idx)
			idx.neg_by_scope[sc_key] = dyn
		}
	}
}

@(private)
rev_adj_hydrate :: proc(s: ^Memory_Store) -> Memory_Error {
	rev_adj_destroy(&s.rev_adj)
	s.rev_adj = Reverse_Dep_Index{
		edges          = make([dynamic]Cached_Dep_Edge, 0, 64, context.allocator),
		edge_id_to_idx = make(map[string]int, 64, context.allocator),
		by_target_phys = make(map[string][dynamic]int, 64, context.allocator),
		by_dep_phys    = make(map[string][dynamic]int, 64, context.allocator),
		neg_by_scope   = make(map[string][dynamic]int, 16, context.allocator),
	}

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT edge_id, domain_id, dependent_kind, dependent_resource_id, dependent_revision_id, dep_role, pin_mode, target_resource_id, target_revision_id, target_domain_scope, target_family, negative_predicate, expected_absence_count, policy_version, active, created_commit_id FROM dependency_edge WHERE active=1;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)

	for {
		rc := kv.sqlite3_step(stmt)
		if rc == kv.SQLITE_DONE do break
		if rc != kv.SQLITE_ROW do return .Sqlite_Failure

		dom := kv.bc1_col_string(stmt, 1, context.allocator)
		dep_phys := kv.bc1_col_string(stmt, 3, context.allocator)
		dep_key, ok_dk := split_physical(dep_phys, context.allocator)
		delete(dep_phys)
		if !ok_dk {
			delete(dom)
			continue
		}

		role_s := kv.bc1_col_string(stmt, 5, context.allocator)
		role, _ := dep_role_parse(role_s)
		delete(role_s)

		pin_s := kv.bc1_col_string(stmt, 6, context.allocator)
		pin, _ := pin_mode_parse(pin_s)
		delete(pin_s)

		has_tgt := kv.sqlite3_column_type(stmt, 7) != 5
		tgt_key: Record_Key
		if has_tgt {
			tp := kv.bc1_col_string(stmt, 7, context.allocator)
			tk, ok_tk := split_physical(tp, context.allocator)
			delete(tp)
			if ok_tk {
				tgt_key = tk
			} else {
				has_tgt = false
			}
		}

		has_tr := kv.sqlite3_column_type(stmt, 8) != 5
		tr := kv.bc1_col_string(stmt, 8, context.allocator) if has_tr else ""

		has_sc := kv.sqlite3_column_type(stmt, 9) != 5
		sc := kv.bc1_col_string(stmt, 9, context.allocator) if has_sc else ""

		has_tf := kv.sqlite3_column_type(stmt, 10) != 5
		tf: Family
		if has_tf {
			tfs := kv.bc1_col_string(stmt, 10, context.allocator)
			parsed_tf, ok_tf := family_parse(tfs)
			delete(tfs)
			if ok_tf do tf = parsed_tf
			else do has_tf = false
		}

		has_np := kv.sqlite3_column_type(stmt, 11) != 5
		np := kv.bc1_col_string(stmt, 11, context.allocator) if has_np else ""

		has_eac := kv.sqlite3_column_type(stmt, 12) != 5
		eac := i64(kv.sqlite3_column_int64(stmt, 12)) if has_eac else 0

		rec := Dependency_Edge_Record{
			edge_id                 = kv.bc1_col_string(stmt, 0, context.allocator),
			domain_id               = dom,
			dependent_kind          = kv.bc1_col_string(stmt, 2, context.allocator),
			dependent_key           = dep_key,
			dependent_revision_id   = kv.bc1_col_string(stmt, 4, context.allocator),
			dep_role                = role,
			pin_mode                = pin,
			target_key              = tgt_key,
			has_target_key          = has_tgt,
			target_revision_id      = tr,
			has_target_revision_id  = has_tr,
			target_domain_scope     = sc,
			has_target_domain_scope = has_sc,
			target_family           = tf,
			has_target_family       = has_tf,
			negative_predicate      = np,
			has_negative_predicate  = has_np,
			expected_absence_count  = eac,
			has_expected_absence    = has_eac,
			policy_version          = i64(kv.sqlite3_column_int64(stmt, 13)),
			active                  = kv.sqlite3_column_int(stmt, 14) != 0,
			created_commit_id       = kv.bc1_col_string(stmt, 15, context.allocator),
		}
		rev_adj_add_edge(&s.rev_adj, rec)

		delete(rec.edge_id)
		delete(rec.domain_id)
		delete(rec.dependent_kind)
		record_key_destroy(&rec.dependent_key)
		delete(rec.dependent_revision_id)
		if has_tgt do record_key_destroy(&rec.target_key)
		if has_tr do delete(rec.target_revision_id)
		if has_sc do delete(rec.target_domain_scope)
		if has_np do delete(rec.negative_predicate)
		delete(rec.created_commit_id)
	}
	return .None
}

// ── Store Lifecycle: Open & Close ─────────────────────────────────────────────

memory_open :: proc(cfg: Memory_Config) -> (^Memory_Store, Memory_Error) {
	if len(cfg.store_root) == 0 do return nil, .Invalid_Input

	vcfg := kv.Vault_Config{
		store_root          = cfg.store_root,
		pack_target_bytes   = cfg.pack_target_bytes if cfg.pack_target_bytes > 0 else kv.DEFAULT_PACK_TARGET,
		cdc_threshold_bytes = cfg.cdc_threshold_bytes if cfg.cdc_threshold_bytes > 0 else kv.DEFAULT_CDC_THRESHOLD,
		sync_mode           = cfg.sync_mode,
		read_only_sealed    = cfg.read_only_sealed,
	}
	vault, v_err := kv.vault_open(vcfg)
	if v_err != .None || vault == nil do return nil, .Vault_Failure

	db_path := fmt.aprintf("%s/authority/orraea_memory.sqlite", strings.trim_right(cfg.store_root, "/\\"), allocator = context.allocator)
	cpath := strings.clone_to_cstring(db_path, context.allocator)
	defer delete(cpath)

	db: ^kv.SQLite3_DB = nil
	flags := c.int(kv.SQLITE_OPEN_READWRITE | kv.SQLITE_OPEN_CREATE | kv.SQLITE_OPEN_FULLMUTEX)
	if kv.sqlite3_open_v2(cpath, &db, flags, nil) != kv.SQLITE_OK || db == nil {
		if db != nil do kv.sqlite3_close_v2(db)
		kv.vault_close(vault)
		delete(db_path)
		return nil, .Sqlite_Failure
	}

	if err := configure_sqlite_connection(db, cfg.sync_mode); err != .None {
		kv.sqlite3_close_v2(db)
		kv.vault_close(vault)
		delete(db_path)
		return nil, err
	}
	if err := initialize_schema_v5(db); err != .None {
		kv.sqlite3_close_v2(db)
		kv.vault_close(vault)
		delete(db_path)
		return nil, err
	}
	if err := validate_schema_v5(db); err != .None {
		kv.sqlite3_close_v2(db)
		kv.vault_close(vault)
		delete(db_path)
		return nil, err
	}

	stmts, ok_sc := stmt_cache_init(db)
	if !ok_sc {
		kv.sqlite3_close_v2(db)
		kv.vault_close(vault)
		delete(db_path)
		return nil, .Sqlite_Failure
	}

	rsess, rs_err := kv.win_read_session_init()
	if rs_err != .None {
		stmt_cache_destroy(&stmts)
		kv.sqlite3_close_v2(db)
		kv.vault_close(vault)
		delete(db_path)
		return nil, .Vault_Failure
	}

	s := new(Memory_Store, context.allocator)
	s.cfg = cfg
	s.cfg.store_root = strings.clone(strings.trim_right(cfg.store_root, "/\\"), context.allocator)
	if s.cfg.pack_target_bytes == 0 do s.cfg.pack_target_bytes = kv.DEFAULT_PACK_TARGET
	if s.cfg.cdc_threshold_bytes == 0 do s.cfg.cdc_threshold_bytes = kv.DEFAULT_CDC_THRESHOLD
	s.db_path = db_path
	s.db = db
	s.vault = vault
	s.read_sess = rsess
	s.stmts = stmts
	s.scratch_buf = make([dynamic]u8, 0, 4096, context.allocator)

	if h_err := rev_adj_hydrate(s); h_err != .None {
		memory_close(s)
		return nil, h_err
	}
	return s, .None
}

memory_close :: proc(s: ^Memory_Store) {
	if s == nil do return
	rev_adj_destroy(&s.rev_adj)
	stmt_cache_destroy(&s.stmts)
	kv.win_read_session_destroy(&s.read_sess)
	if s.db != nil {
		kv.sqlite3_close_v2(s.db)
		s.db = nil
	}
	if s.vault != nil {
		kv.vault_close(s.vault)
		s.vault = nil
	}
	delete(s.cfg.store_root)
	delete(s.db_path)
	delete(s.scratch_buf)
	free(s)
}

// ── Access Control & Membership Enforcement ───────────────────────────────────

@(private)
validate_actor :: proc(a: Request_Actor) -> bool {
	return valid_id(a.principal_id) && valid_id(a.domain_id)
}

@(private)
require_role :: proc(s: ^Memory_Store, principal_id: string, domain_id: string, allowed: []Member_Role) -> (Member_Role, Memory_Error) {
	stmt := s.stmts.active_member_role
	stmt_reset(stmt)
	defer stmt_reset(stmt)

	kv.bc1_bind_text(stmt, 1, domain_id)
	kv.bc1_bind_text(stmt, 2, principal_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW {
		return .Reader, .Permission_Denied
	}
	rs := kv.bc1_col_string(stmt, 0, context.allocator)
	defer delete(rs)
	role, ok := member_role_parse(rs)
	if !ok do return .Reader, .Permission_Denied

	for r in allowed {
		if r == role do return role, .None
	}
	return .Reader, .Permission_Denied
}

@(private)
require_scope :: proc(s: ^Memory_Store, principal_id: string, domain_id: string, action: string) -> Memory_Error {
	stmt := s.stmts.active_member_role
	stmt_reset(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	kv.bc1_bind_text(stmt, 2, principal_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW {
		stmt_reset(stmt)
		return .Permission_Denied
	}
	rs := kv.bc1_col_string(stmt, 0, context.allocator)
	scopes_json := kv.bc1_col_string(stmt, 1, context.allocator)
	stmt_reset(stmt)
	defer delete(rs)
	defer delete(scopes_json)

	if rs == "owner" || rs == "custodian" do return .None

	dstmt := s.stmts.domain_kind_mode
	stmt_reset(dstmt)
	kv.bc1_bind_text(dstmt, 1, domain_id)
	if kv.sqlite3_step(dstmt) != kv.SQLITE_ROW {
		stmt_reset(dstmt)
		return .Typed_Record_Not_Found
	}
	dk := kv.bc1_col_string(dstmt, 0, context.allocator)
	stmt_reset(dstmt)
	defer delete(dk)

	prefix := "record"
	switch dk {
	case "scientific_library": prefix = "library"
	case "scientist_notebook": prefix = "notebook"
	case "foxglove":           prefix = "foxglove"
	case "agent_memory":       prefix = "agent"
	}
	req1 := fmt.aprintf(`"%s:%s"`, prefix, action, allocator = context.allocator)
	req2 := fmt.aprintf(`"record:%s"`, action, allocator = context.allocator)
	defer delete(req1)
	defer delete(req2)

	if strings.contains(scopes_json, `"*"`) ||
		strings.contains(scopes_json, req1) ||
		strings.contains(scopes_json, req2) {
		return .None
	}
	return .Permission_Denied
}

@(private)
check_cross_domain_grant :: proc(s: ^Memory_Store, actor: Request_Actor, from_dom: string, to_dom: string, perm: string) -> Memory_Error {
	if from_dom != actor.domain_id do return .Permission_Denied
	read_roles := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	if _, err := require_role(s, actor.principal_id, from_dom, read_roles[:]); err != .None do return err
	if err := require_scope(s, actor.principal_id, from_dom, "read"); err != .None do return err

	stmt := s.stmts.cross_domain_grant
	stmt_reset(stmt)
	defer stmt_reset(stmt)
	kv.bc1_bind_text(stmt, 1, from_dom)
	kv.bc1_bind_text(stmt, 2, to_dom)
	kv.bc1_bind_text(stmt, 3, actor.principal_id)
	kv.bc1_bind_text(stmt, 4, perm)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return .Permission_Denied
	active := kv.sqlite3_column_int(stmt, 0)
	if active != 1 do return .Permission_Denied
	return .None
}

@(private)
authorize_read :: proc(s: ^Memory_Store, actor: Request_Actor, dom: string, tier: string, owner: string) -> Memory_Error {
	if actor.domain_id == dom {
		read_roles := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
		role, err := require_role(s, actor.principal_id, dom, read_roles[:])
		if err != .None do return err
		if serr := require_scope(s, actor.principal_id, dom, "read"); serr != .None do return serr

		switch tier {
		case "private":
			return .None if owner == actor.principal_id else .Permission_Denied
		case "domain_shared":
			return .None
		case "sealed":
			return .None if role == .Custodian else .Permission_Denied
		}
		return .Invalid_Input
	}
	if err := check_cross_domain_grant(s, actor, actor.domain_id, dom, "read_content"); err != .None {
		return err
	}
	if tier == "domain_shared" do return .None
	return .Permission_Denied
}

@(private)
authorize_read_for_key :: proc(s: ^Memory_Store, actor: Request_Actor, key: Record_Key, rev_id: string) -> Memory_Error {
	phys := physical_id(key, context.allocator)
	defer delete(phys)

	stmt := s.stmts.read_typed_access
	stmt_reset(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW {
		stmt_reset(stmt)
		return .Typed_Record_Not_Found
	}
	c_tier := kv.bc1_col_string(stmt, 0, context.allocator)
	c_owner := kv.bc1_col_string(stmt, 1, context.allocator)
	h_tier := kv.bc1_col_string(stmt, 2, context.allocator)
	h_owner := kv.bc1_col_string(stmt, 3, context.allocator)
	stmt_reset(stmt)
	defer {
		delete(c_tier); delete(c_owner); delete(h_tier); delete(h_owner)
	}

	if err := authorize_read(s, actor, key.domain_id, c_tier, c_owner); err != .None do return err
	if h_tier != c_tier || h_owner != c_owner {
		if err := authorize_read(s, actor, key.domain_id, h_tier, h_owner); err != .None do return err
	}
	return .None
}

@(private)
authorize_write_mutation :: proc(s: ^Memory_Store, actor: Request_Actor, r: Record_Mutation) -> Memory_Error {
	write_roles := [4]Member_Role{.Owner, .Custodian, .Editor, .Agent}
	role, rerr := require_role(s, actor.principal_id, r.key.domain_id, write_roles[:])
	if rerr != .None do return rerr
	if serr := require_scope(s, actor.principal_id, r.key.domain_id, "write"); serr != .None do return serr

	if r.envelope.owner_principal_id != actor.principal_id && role != .Owner && role != .Custodian {
		return .Permission_Denied
	}
	if r.envelope.access_tier == .Sealed {
		if role != .Custodian do return .Permission_Denied
		dstmt := s.stmts.domain_kind_mode
		stmt_reset(dstmt)
		kv.bc1_bind_text(dstmt, 1, r.key.domain_id)
		if kv.sqlite3_step(dstmt) != kv.SQLITE_ROW {
			stmt_reset(dstmt)
			return .Typed_Record_Not_Found
		}
		dk := kv.bc1_col_string(dstmt, 0, context.allocator)
		iso := kv.bc1_col_string(dstmt, 1, context.allocator)
		stmt_reset(dstmt)
		defer { delete(dk); delete(iso) }
		if dk == "foxglove" && iso != "dedicated_database" do return .Invalid_Input
	}

	prior_lc := ""
	has_prior_lc := false
	if r.has_expected_current {
		phys := physical_id(r.key, context.allocator)
		defer delete(phys)
		pstmt: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(s.db, "SELECT lifecycle FROM typed_record WHERE resource_id=?1 AND revision_id=?2;", -1, &pstmt, nil) == kv.SQLITE_OK {
			kv.bc1_bind_text(pstmt, 1, phys)
			kv.bc1_bind_text(pstmt, 2, r.expected_current_revision_id)
			if kv.sqlite3_step(pstmt) == kv.SQLITE_ROW {
				prior_lc = kv.bc1_col_string(pstmt, 0, context.allocator)
				has_prior_lc = true
			}
			kv.sqlite3_finalize(pstmt)
		}
	}
	defer if has_prior_lc do delete(prior_lc)

	auth_sensitive := (r.envelope.lifecycle == .Verified || r.envelope.lifecycle == .Governing) ||
		(has_prior_lc && (prior_lc == "verified" || prior_lc == "governing"))
	if auth_sensitive && role != .Custodian do return .Permission_Denied

	if r.envelope.has_authority_evidence {
		if !revision_exists_db(s.db, r.envelope.authority_evidence.key, r.envelope.authority_evidence.revision_id) {
			return .Typed_Record_Not_Found
		}
	}
	return .None
}

// ── Internal DB Helpers ───────────────────────────────────────────────────────

@(private)
revision_exists_db :: proc(db: ^kv.SQLite3_DB, key: Record_Key, rev_id: string) -> bool {
	phys := physical_id(key, context.allocator)
	defer delete(phys)
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "SELECT count(*) FROM revision WHERE resource_id=?1 AND revision_id=?2;", -1, &stmt, nil) != kv.SQLITE_OK {
		return false
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return false
	return kv.sqlite3_column_int64(stmt, 0) == 1
}

@(private)
replay_or_record_commit :: proc(s: ^Memory_Store, commit_id: string, idem_key: string, digest: [32]u8) -> (replayed: bool, committed_ms: u64, orig_commit_id: string, err: Memory_Error) {
	cstmt := s.stmts.check_idempotency
	stmt_reset(cstmt)
	kv.bc1_bind_text(cstmt, 1, idem_key)
	rc := kv.sqlite3_step(cstmt)
	if rc == kv.SQLITE_ROW {
		old_dig, ok_d := kv.bc1_col_blob_32(cstmt, 0)
		ts := u64(max(0, i64(kv.sqlite3_column_int64(cstmt, 1))))
		cid := kv.bc1_col_string(cstmt, 2, context.allocator)
		stmt_reset(cstmt)
		if !ok_d || old_dig != digest {
			delete(cid)
			return false, 0, "", .Idempotency_Conflict
		}
		return true, ts, cid, .None
	}
	stmt_reset(cstmt)
	if rc != kv.SQLITE_DONE do return false, 0, "", .Sqlite_Failure

	now_ms := now_unix_ms()
	istmt := s.stmts.insert_commit_log
	stmt_reset(istmt)
	defer stmt_reset(istmt)
	d := digest
	kv.bc1_bind_text(istmt, 1, commit_id)
	kv.bc1_bind_text(istmt, 2, idem_key)
	kv.bc1_bind_blob(istmt, 3, d[:])
	kv.sqlite3_bind_int64(istmt, 4, c.int64_t(now_ms))
	if kv.sqlite3_step(istmt) != kv.SQLITE_DONE do return false, 0, "", .Sqlite_Failure
	return false, now_ms, strings.clone(commit_id, context.allocator), .None
}

@(private)
ensure_principal_tx :: proc(db: ^kv.SQLite3_DB, pid: string, kind: Principal_Kind, commit_id: string) -> Memory_Error {
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "SELECT principal_kind FROM principal WHERE principal_id=?1;", -1, &stmt, nil) != kv.SQLITE_OK {
		return .Sqlite_Failure
	}
	kv.bc1_bind_text(stmt, 1, pid)
	rc := kv.sqlite3_step(stmt)
	if rc == kv.SQLITE_ROW {
		old_k := kv.bc1_col_string(stmt, 0, context.allocator)
		kv.sqlite3_finalize(stmt)
		defer delete(old_k)
		if old_k != principal_kind_str(kind) do return .Invalid_Input
		return .None
	}
	kv.sqlite3_finalize(stmt)

	ins: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "INSERT INTO principal(principal_id, principal_kind, created_commit_id) VALUES(?1,?2,?3);", -1, &ins, nil) != kv.SQLITE_OK {
		return .Sqlite_Failure
	}
	defer kv.sqlite3_finalize(ins)
	kv.bc1_bind_text(ins, 1, pid)
	kv.bc1_bind_text(ins, 2, principal_kind_str(kind))
	kv.bc1_bind_text(ins, 3, commit_id)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

@(private)
ensure_principal_if_missing :: proc(db: ^kv.SQLite3_DB, pid: string, commit_id: string) -> Memory_Error {
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(db, "SELECT 1 FROM principal WHERE principal_id=?1;", -1, &stmt, nil) != kv.SQLITE_OK {
		return .Sqlite_Failure
	}
	kv.bc1_bind_text(stmt, 1, pid)
	exists := kv.sqlite3_step(stmt) == kv.SQLITE_ROW
	kv.sqlite3_finalize(stmt)
	if exists do return .None
	return ensure_principal_tx(db, pid, .Agent, commit_id)
}

@(private)
ensure_commit_log_aux :: proc(s: ^Memory_Store, commit_id: string, idem_key: string, tag_bytes: []u8) -> Memory_Error {
	dig := sha256_bytes(tag_bytes)
	cstmt := s.stmts.check_idempotency
	stmt_reset(cstmt)
	kv.bc1_bind_text(cstmt, 1, idem_key)
	rc := kv.sqlite3_step(cstmt)
	if rc == kv.SQLITE_ROW {
		stmt_reset(cstmt)
		return .None
	}
	stmt_reset(cstmt)

	// Also avoid duplicate commit_id collisions cleanly
	chk: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, "SELECT 1 FROM commit_log WHERE commit_id=?1;", -1, &chk, nil) == kv.SQLITE_OK {
		kv.bc1_bind_text(chk, 1, commit_id)
		ex := kv.sqlite3_step(chk) == kv.SQLITE_ROW
		kv.sqlite3_finalize(chk)
		if ex do return .None
	}

	istmt := s.stmts.insert_commit_log
	stmt_reset(istmt)
	defer stmt_reset(istmt)
	kv.bc1_bind_text(istmt, 1, commit_id)
	kv.bc1_bind_text(istmt, 2, idem_key)
	kv.bc1_bind_blob(istmt, 3, dig[:])
	kv.sqlite3_bind_int64(istmt, 4, c.int64_t(now_unix_ms()))
	if kv.sqlite3_step(istmt) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

// ── Domain & Membership Governance ────────────────────────────────────────────

create_domain :: proc(s: ^Memory_Store, d: Domain_Definition) -> (replayed: bool, err: Memory_Error) {
	if s == nil || s.db == nil do return false, .Invalid_Input
	if !valid_id(d.domain_id) || !valid_id(d.owner_principal_id) || !valid_id(d.idempotency_key) || !valid_id(d.commit_id) {
		return false, .Invalid_Input
	}
	if strings.contains(d.domain_id, "::") || d.policy_version == 0 || len(strings.trim_space(d.display_name)) == 0 {
		return false, .Invalid_Input
	}

	dj := encode_domain_definition_json(d, context.allocator)
	defer delete(dj)
	dig := sha256_bytes(transmute([]u8)dj)

	sync.rw_mutex_guard(&s.rw_lock)
	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return false, .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	rep, _, orig_cid, rerr := replay_or_record_commit(s, d.commit_id, d.idempotency_key, dig)
	if len(orig_cid) > 0 do delete(orig_cid)
	if rerr != .None do return false, rerr
	if rep {
		_ = kv.bc1_exec_sql(s.db, "COMMIT;")
		tx_ok = true
		return true, .None
	}

	{
		chk: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(s.db, "SELECT 1 FROM domain WHERE domain_id=?1;", -1, &chk, nil) != kv.SQLITE_OK do return false, .Sqlite_Failure
		kv.bc1_bind_text(chk, 1, d.domain_id)
		ex := kv.sqlite3_step(chk) == kv.SQLITE_ROW
		kv.sqlite3_finalize(chk)
		if ex do return false, .Invalid_Input
	}

	dom_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM domain;")
	ded_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM domain WHERE isolation_mode='dedicated_database';")
	if dom_cnt > 0 && (ded_cnt > 0 || d.isolation == .Dedicated_Database) {
		return false, .Invalid_Input
	}

	if perr := ensure_principal_tx(s.db, d.owner_principal_id, d.owner_kind, d.commit_id); perr != .None {
		return false, perr
	}

	{
		ins: ^kv.SQLite3_Stmt
		sql: cstring = "INSERT INTO domain(domain_id, domain_kind, display_name, isolation_mode, policy_version, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return false, .Sqlite_Failure
		defer kv.sqlite3_finalize(ins)
		kv.bc1_bind_text(ins, 1, d.domain_id)
		kv.bc1_bind_text(ins, 2, domain_kind_str(d.kind))
		kv.bc1_bind_text(ins, 3, d.display_name)
		kv.bc1_bind_text(ins, 4, isolation_mode_str(d.isolation))
		kv.sqlite3_bind_int64(ins, 5, c.int64_t(d.policy_version))
		kv.bc1_bind_text(ins, 6, d.commit_id)
		if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return false, .Sqlite_Failure
	}
	{
		mins: ^kv.SQLite3_Stmt
		sql: cstring = "INSERT INTO membership_event(event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id) VALUES(?1,?2,?3,'owner','[\"*\"]',1,?3,?4);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &mins, nil) != kv.SQLITE_OK do return false, .Sqlite_Failure
		defer kv.sqlite3_finalize(mins)
		ev := fmt.aprintf("%s:owner", d.commit_id, allocator = context.allocator)
		defer delete(ev)
		kv.bc1_bind_text(mins, 1, ev)
		kv.bc1_bind_text(mins, 2, d.domain_id)
		kv.bc1_bind_text(mins, 3, d.owner_principal_id)
		kv.bc1_bind_text(mins, 4, d.commit_id)
		if kv.sqlite3_step(mins) != kv.SQLITE_DONE do return false, .Sqlite_Failure
	}

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None {
		return false, .Sqlite_Failure
	}
	tx_ok = true
	return false, .None
}

change_membership :: proc(s: ^Memory_Store, actor: Request_Actor, mc: Membership_Change) -> (replayed: bool, err: Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return false, .Invalid_Input
	if !valid_id(mc.event_id) || !valid_id(mc.principal_id) || !valid_id(mc.idempotency_key) || !valid_id(mc.commit_id) {
		return false, .Invalid_Input
	}

	mj := encode_membership_change_json(mc, context.allocator)
	defer delete(mj)
	dig := sha256_bytes(transmute([]u8)mj)

	sync.rw_mutex_guard(&s.rw_lock)
	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return false, .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	rep, _, orig_cid, rerr := replay_or_record_commit(s, mc.commit_id, mc.idempotency_key, dig)
	if len(orig_cid) > 0 do delete(orig_cid)
	if rerr != .None do return false, rerr
	if rep {
		_ = kv.bc1_exec_sql(s.db, "COMMIT;")
		tx_ok = true
		return true, .None
	}

	owner_roles := [1]Member_Role{.Owner}
	if _, aerr := require_role(s, actor.principal_id, mc.domain_id, owner_roles[:]); aerr != .None {
		return false, aerr
	}
	if perr := ensure_principal_tx(s.db, mc.principal_id, mc.principal_kind, mc.commit_id); perr != .None {
		return false, perr
	}
	if !mc.active && mc.role == .Owner {
		oc: ^kv.SQLite3_Stmt
		sql: cstring = "SELECT count(*) FROM membership_event m WHERE m.domain_id=?1 AND m.role='owner' AND m.active=1 AND m.event_seq=(SELECT max(x.event_seq) FROM membership_event x WHERE x.domain_id=m.domain_id AND x.principal_id=m.principal_id);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &oc, nil) != kv.SQLITE_OK do return false, .Sqlite_Failure
		kv.bc1_bind_text(oc, 1, mc.domain_id)
		cnt := i64(0)
		if kv.sqlite3_step(oc) == kv.SQLITE_ROW do cnt = i64(kv.sqlite3_column_int64(oc, 0))
		kv.sqlite3_finalize(oc)
		if cnt <= 1 do return false, .Invalid_Input
	}

	sb := strings.builder_make(0, 64, context.allocator)
	defer strings.builder_destroy(&sb)
	json_write_str_slice(&sb, mc.scopes)

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT INTO membership_event(event_id, domain_id, principal_id, role, scopes_json, active, actor_principal_id, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return false, .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)
	kv.bc1_bind_text(ins, 1, mc.event_id)
	kv.bc1_bind_text(ins, 2, mc.domain_id)
	kv.bc1_bind_text(ins, 3, mc.principal_id)
	kv.bc1_bind_text(ins, 4, member_role_str(mc.role))
	kv.bc1_bind_text(ins, 5, strings.to_string(sb))
	kv.sqlite3_bind_int(ins, 6, 1 if mc.active else 0)
	kv.bc1_bind_text(ins, 7, actor.principal_id)
	kv.bc1_bind_text(ins, 8, mc.commit_id)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return false, .Sqlite_Failure

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return false, .Sqlite_Failure
	tx_ok = true
	return false, .None
}

// ── Atomic Publish (Twin-Bedrock: BC0 Segments + BC1 25-Table Metadata) ───────

publish :: proc(s: ^Memory_Store, actor: Request_Actor, c: Typed_Change_Set) -> (Commit_Receipt, Memory_Error) {
	if s == nil || s.db == nil || s.vault == nil || !validate_actor(actor) do return {}, .Invalid_Input
	if !valid_id(c.commit_id) || !valid_id(c.idempotency_key) do return {}, .Invalid_Input
	if len(c.records) == 0 && len(c.relations) == 0 && len(c.cross_domain_grants) == 0 &&
		len(c.external_references) == 0 && len(c.legacy_mappings) == 0 {
		return {}, .Invalid_Input
	}

	// 1. Validate records & mutations upfront before touching BC0
	seen_res := make(map[string]struct{}, max(8, len(c.records)), context.allocator)
	defer { for k, _ in seen_res do delete(k); delete(seen_res) }
	seen_rev := make(map[string]struct{}, max(8, len(c.records)), context.allocator)
	defer { for k, _ in seen_rev do delete(k); delete(seen_rev) }

	for r in c.records {
		if !valid_id(r.key.domain_id) || !valid_id(r.key.local_id) || !valid_id(r.revision_id) ||
			!valid_id(r.envelope.owner_principal_id) || !valid_label(r.format_id) || !valid_label(r.schema_id) {
			return {}, .Invalid_Input
		}
		if strings.contains(r.key.domain_id, "::") || strings.contains(r.key.local_id, "::") ||
			r.envelope.schema_version != 1 || len(r.envelope.title) > 4096 {
			return {}, .Invalid_Input
		}
		if r.format_id == "text/utf-8" && !utf8.valid_string(string(r.payload)) {
			return {}, .Invalid_Stored_Utf8
		}
		if (r.envelope.lifecycle == .Verified || r.envelope.lifecycle == .Governing) && !r.envelope.has_authority_evidence {
			return {}, .Invalid_Input
		}
		if r.envelope.family_data.family == .Continuity && (r.envelope.lifecycle == .Verified || r.envelope.lifecycle == .Governing) {
			return {}, .Invalid_Input
		}
		if r.envelope.lifecycle == .Verified || r.envelope.lifecycle == .Governing ||
			r.envelope.lifecycle == .Withdrawn || r.envelope.lifecycle == .Superseded || r.envelope.lifecycle == .Rejected {
			if !r.envelope.has_authority_rationale || len(strings.trim_space(r.envelope.authority_rationale)) == 0 {
				return {}, .Invalid_Input
			}
		}
		phys := physical_id(r.key, context.allocator)
		if phys in seen_res {
			delete(phys)
			return {}, .Invalid_Input
		}
		seen_res[phys] = {}
		if r.revision_id in seen_rev do return {}, .Invalid_Input
		seen_rev[strings.clone(r.revision_id, context.allocator)] = {}

		seen_tc := make(map[string]struct{}, max(4, len(r.temporal_coordinates)), context.allocator)
		for tc in r.temporal_coordinates {
			if !valid_id(tc.coordinate_id) || len(tc.calendar_id) == 0 ||
				(tc.has_lower_bound && tc.has_upper_bound && tc.lower_bound > tc.upper_bound) ||
				(tc.precision == .Unknown && (!tc.has_unknown_reason || len(strings.trim_space(tc.unknown_reason)) == 0)) ||
				(tc.coordinate_id in seen_tc) {
				for k, _ in seen_tc do delete(k)
				delete(seen_tc)
				return {}, .Invalid_Input
			}
			seen_tc[strings.clone(tc.coordinate_id, context.allocator)] = {}
		}
		for k, _ in seen_tc do delete(k)
		delete(seen_tc)

		for sb in r.source_bindings {
			if !valid_id(sb.binding_id) || !valid_id(sb.occurrence_id) || sb.byte_start > sb.byte_end || len(sb.evidence_role) == 0 {
				return {}, .Invalid_Input
			}
		}
	}

	req_dig := compute_change_request_digest(c)

	sync.rw_mutex_guard(&s.rw_lock)

	// Fast idempotency replay check BEFORE writing BC0 frames
	{
		cstmt := s.stmts.check_idempotency
		stmt_reset(cstmt)
		kv.bc1_bind_text(cstmt, 1, c.idempotency_key)
		rc := kv.sqlite3_step(cstmt)
		if rc == kv.SQLITE_ROW {
			old_dig, ok_d := kv.bc1_col_blob_32(cstmt, 0)
			ts := u64(max(0, i64(kv.sqlite3_column_int64(cstmt, 1))))
			orig_cid := kv.bc1_col_string(cstmt, 2, context.allocator)
			stmt_reset(cstmt)
			if !ok_d || old_dig != req_dig {
				delete(orig_cid)
				return {}, .Idempotency_Conflict
			}
			delete(orig_cid)
			return Commit_Receipt{
				commit_id         = strings.clone(c.commit_id, context.allocator),
				idempotency_key   = strings.clone(c.idempotency_key, context.allocator),
				committed_unix_ms = ts,
				resources_changed = len(c.records),
				revisions_created = len(c.records),
				relations_created = len(c.relations),
				replayed          = true,
			}, .None
		}
		stmt_reset(cstmt)
	}

	// Pre-authorize all writes BEFORE writing BC0 frames (fail-closed!)
	for r in c.records {
		if aerr := authorize_write_mutation(s, actor, r); aerr != .None {
			return {}, aerr
		}
	}
	for g in c.cross_domain_grants {
		if g.source_domain_id != actor.domain_id || g.source_domain_id == g.target_domain_id || !valid_id(g.grant_id) {
			return {}, .Invalid_Input
		}
		owner_r := [1]Member_Role{.Owner}
		if _, err := require_role(s, actor.principal_id, g.source_domain_id, owner_r[:]); err != .None do return {}, err
		if _, err := require_role(s, actor.principal_id, g.target_domain_id, owner_r[:]); err != .None do return {}, err
	}
	for rel in c.relations {
		if !valid_id(rel.relation_id) || len(strings.trim_space(rel.relation_kind)) == 0 || len(rel.relation_kind) > 128 || len(strings.trim_space(rel.rationale)) == 0 {
			return {}, .Invalid_Input
		}
		if !valid_id(rel.from.revision_id) || !valid_id(rel.to.revision_id) do return {}, .Invalid_Input
		if err := authorize_reference_access(s, actor, rel.from.key.domain_id, rel.to.key.domain_id, "write_reference"); err != .None {
			return {}, err
		}
	}

	// 2. Stage new non-inline payloads into kitsune-vault BC0 (single batched Write-Before-Point commit)
	Staged_Payload :: struct {
		sha256:       [32]u8,
		blake3_root:  [32]u8,
		byte_len:     u64,
		mode:         Payload_Storage_Mode,
		existing_pid: i64,
		in_batch_idx: int, // if new, index into unique_new
	}
	New_Payload_Item :: struct {
		sha256:      [32]u8,
		blake3_root: [32]u8,
		bytes:       []u8,
		mode:        Payload_Storage_Mode,
		vault_idx:   int, // -1 if inline
		vpid:        i64,
		loc:         kv.Payload_Locator,
	}

	staged_p := make([]Staged_Payload, len(c.records), context.allocator)
	defer delete(staged_p)
	new_items := make([dynamic]New_Payload_Item, 0, len(c.records), context.allocator)
	defer delete(new_items)
	sha_to_new_idx := make(map[[32]u8]int, max(8, len(c.records)), context.allocator)
	defer delete(sha_to_new_idx)
	v_inputs := make([dynamic]kv.Commit_Input, 0, len(c.records), context.allocator)
	defer {
		for vi in v_inputs do delete(vi.resource_key)
		delete(v_inputs)
	}
	v_to_new := make([dynamic]int, 0, len(c.records), context.allocator)
	defer delete(v_to_new)

	for r, idx in c.records {
		sha := sha256_bytes(r.payload)
		b3 := ps.blake3_hash(r.payload)
		blen := u64(len(r.payload))

		// Check existing payload in BC1 or in current batch
		if ni, ok_ni := sha_to_new_idx[sha]; ok_ni {
			if u64(len(new_items[ni].bytes)) != blen || mem.compare(new_items[ni].bytes, r.payload) != 0 {
				return {}, .Payload_Digest_Collision
			}
			staged_p[idx] = Staged_Payload{
				sha256       = sha,
				blake3_root  = b3,
				byte_len     = blen,
				mode         = new_items[ni].mode,
				existing_pid = 0,
				in_batch_idx = ni,
			}
			continue
		}

		// Lookup in orraea_memory.sqlite payload table
		pstmt := s.stmts.lookup_payload_sha256
		stmt_reset(pstmt)
		kv.bc1_bind_blob(pstmt, 1, sha[:])
		prc := kv.sqlite3_step(pstmt)
		if prc == kv.SQLITE_ROW {
			ep_id := i64(kv.sqlite3_column_int64(pstmt, 0))
			ep_len := u64(kv.sqlite3_column_int64(pstmt, 1))
			ep_b3, ok_b3 := kv.bc1_col_blob_32(pstmt, 2)
			stmt_reset(pstmt)
			if !ok_b3 || ep_len != blen || ep_b3 != b3 {
				return {}, .Payload_Digest_Collision
			}
			staged_p[idx] = Staged_Payload{
				sha256       = sha,
				blake3_root  = b3,
				byte_len     = blen,
				existing_pid = ep_id,
				in_batch_idx = -1,
			}
			continue
		}
		stmt_reset(pstmt)

		// New unique payload: route to BC0 if > inline_threshold_bytes (when non-empty; or when threshold==0 and > 0)
		mode := Payload_Storage_Mode.Inline
		v_idx := -1
		if blen > 0 && blen > s.cfg.inline_threshold_bytes {
			mode = .BC0_FastCDC if blen > s.cfg.cdc_threshold_bytes else .BC0_Raw
			vkey := fmt.aprintf("%s::%s@%s", r.key.domain_id, r.key.local_id, r.revision_id, allocator = context.allocator)
			v_idx = len(v_inputs)
			append(&v_inputs, kv.Commit_Input{
				resource_key = vkey,
				vault_id     = r.key.domain_id,
				kind         = family_str(r.envelope.family_data.family),
				title        = r.envelope.title,
				bytes        = r.payload,
				digest_alg   = .Sha256,
				is_utf8_text = (r.format_id == "text/utf-8"),
			})
			append(&v_to_new, len(new_items))
		}
		ni := len(new_items)
		sha_to_new_idx[sha] = ni
		append(&new_items, New_Payload_Item{
			sha256      = sha,
			blake3_root = b3,
			bytes       = r.payload,
			mode        = mode,
			vault_idx   = v_idx,
		})
		staged_p[idx] = Staged_Payload{
			sha256       = sha,
			blake3_root  = b3,
			byte_len     = blen,
			mode         = mode,
			existing_pid = 0,
			in_batch_idx = ni,
		}
	}

	if len(v_inputs) > 0 {
		vrec, verr := kv.vault_commit(s.vault, v_inputs[:], nil, nil, actor.principal_id, c.idempotency_key, c.commit_id)
		if verr != .None do return {}, .Vault_Failure
		defer kv.commit_receipt_destroy(&vrec)

		for k in 0 ..< len(v_inputs) {
			ni := v_to_new[k]
			vpid := vrec.payload_ids[k]
			loc, found, lerr := kv.vault_lookup_payload_by_id(s.vault, vpid)
			if lerr != .None || !found do return {}, .Vault_Failure
			new_items[ni].vpid = vpid
			new_items[ni].loc = loc
		}
	}

	// 3. Begin Atomic SQLite Transaction in BC1 (25-table ORRÆA v5)
	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return {}, .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	rep, committed_ms, orig_cid, rerr := replay_or_record_commit(s, c.commit_id, c.idempotency_key, req_dig)
	if len(orig_cid) > 0 do delete(orig_cid)
	if rerr != .None do return {}, rerr
	if rep {
		_ = kv.bc1_exec_sql(s.db, "COMMIT;")
		tx_ok = true
		return Commit_Receipt{
			commit_id         = strings.clone(c.commit_id, context.allocator),
			idempotency_key   = strings.clone(c.idempotency_key, context.allocator),
			committed_unix_ms = committed_ms,
			resources_changed = len(c.records),
			revisions_created = len(c.records),
			relations_created = len(c.relations),
			replayed          = true,
		}, .None
	}

	// Insert new payload metadata rows into BC1
	new_pids := make([]i64, len(new_items), context.allocator)
	defer delete(new_pids)
	for &np, ni in new_items {
		istmt := s.stmts.insert_payload_meta
		stmt_reset(istmt)
		kv.bc1_bind_blob(istmt, 1, np.sha256[:])
		kv.bc1_bind_blob(istmt, 2, np.blake3_root[:])
		kv.sqlite3_bind_int64(istmt, 3, i64(len(np.bytes)))
		kv.sqlite3_bind_int(istmt, 4, i32(np.mode))
		kv.sqlite3_bind_int64(istmt, 5, i64(np.loc.pack_id))
		kv.sqlite3_bind_int64(istmt, 6, i64(np.loc.pack_offset))
		kv.sqlite3_bind_int64(istmt, 7, i64(np.loc.frame_length))
		kv.sqlite3_bind_int64(istmt, 8, i64(np.loc.bao_id))
		kv.sqlite3_bind_int64(istmt, 9, i64(np.loc.bao_offset))
		kv.sqlite3_bind_int64(istmt, 10, i64(np.vpid))
		if np.mode == .Inline {
			kv.bc1_bind_blob(istmt, 11, np.bytes)
		} else {
			kv.sqlite3_bind_null(istmt, 11)
		}
		if kv.sqlite3_step(istmt) != kv.SQLITE_DONE {
			stmt_reset(istmt)
			return {}, .Sqlite_Failure
		}
		stmt_reset(istmt)
		new_pids[ni] = i64(kv.sqlite3_last_insert_rowid(s.db))
	}

	// Insert resource, revision, typed_record, temporal_coordinate, source_binding, authority_history, capsule_index
	for r, idx in c.records {
		phys := physical_id(r.key, context.allocator)
		defer delete(phys)

		pid := staged_p[idx].existing_pid
		if pid == 0 do pid = new_pids[staged_p[idx].in_batch_idx]

		// CAS resource head check
		gstmt := s.stmts.get_resource_head
		stmt_reset(gstmt)
		kv.bc1_bind_text(gstmt, 1, phys)
		cur_rev := ""
		has_cur := false
		if kv.sqlite3_step(gstmt) == kv.SQLITE_ROW {
			cur_rev = kv.bc1_col_string(gstmt, 0, context.allocator)
			has_cur = true
		}
		stmt_reset(gstmt)
		defer if has_cur do delete(cur_rev)

		if !r.has_expected_current {
			if has_cur do return {}, .Resource_Already_Exists
			rins: ^kv.SQLite3_Stmt
			if kv.sqlite3_prepare_v2(s.db, "INSERT INTO resource(resource_id, current_revision_id) VALUES(?1,?2);", -1, &rins, nil) != kv.SQLITE_OK {
				return {}, .Sqlite_Failure
			}
			kv.bc1_bind_text(rins, 1, phys)
			kv.bc1_bind_text(rins, 2, r.revision_id)
			rc := kv.sqlite3_step(rins)
			kv.sqlite3_finalize(rins)
			if rc != kv.SQLITE_DONE do return {}, .Sqlite_Failure
		} else {
			if !has_cur || cur_rev != r.expected_current_revision_id {
				return {}, .Stale_Revision
			}
			rupd: ^kv.SQLite3_Stmt
			if kv.sqlite3_prepare_v2(s.db, "UPDATE resource SET current_revision_id=?1 WHERE resource_id=?2 AND current_revision_id=?3;", -1, &rupd, nil) != kv.SQLITE_OK {
				return {}, .Sqlite_Failure
			}
			kv.bc1_bind_text(rupd, 1, r.revision_id)
			kv.bc1_bind_text(rupd, 2, phys)
			kv.bc1_bind_text(rupd, 3, r.expected_current_revision_id)
			rc := kv.sqlite3_step(rupd)
			chg := kv.sqlite3_changes(s.db)
			kv.sqlite3_finalize(rupd)
			if rc != kv.SQLITE_DONE || chg != 1 do return {}, .Stale_Revision
		}

		// Revision insert
		{
			rvins: ^kv.SQLite3_Stmt
			sql: cstring = "INSERT INTO revision(revision_id, resource_id, payload_id, format_id, schema_id, created_commit_id, created_unix_ms) VALUES(?1,?2,?3,?4,?5,?6,?7);"
			if kv.sqlite3_prepare_v2(s.db, sql, -1, &rvins, nil) != kv.SQLITE_OK do return {}, .Sqlite_Failure
			kv.bc1_bind_text(rvins, 1, r.revision_id)
			kv.bc1_bind_text(rvins, 2, phys)
			kv.sqlite3_bind_int64(rvins, 3, i64(pid))
			kv.bc1_bind_text(rvins, 4, r.format_id)
			kv.bc1_bind_text(rvins, 5, r.schema_id)
			kv.bc1_bind_text(rvins, 6, c.commit_id)
			kv.sqlite3_bind_int64(rvins, 7, i64(committed_ms))
			rc := kv.sqlite3_step(rvins)
			kv.sqlite3_finalize(rvins)
			if rc != kv.SQLITE_DONE do return {}, .Revision_Already_Exists
		}

		// Typed record insert
		{
			env_json := encode_record_envelope_json(r.envelope, context.allocator)
			defer delete(env_json)
			tins: ^kv.SQLite3_Stmt
			sql: cstring = "INSERT INTO typed_record(resource_id, revision_id, domain_id, local_id, family, schema_version, record_kind, lifecycle, access_tier, owner_principal_id, branch_id, title, family_data_json, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14);"
			if kv.sqlite3_prepare_v2(s.db, sql, -1, &tins, nil) != kv.SQLITE_OK do return {}, .Sqlite_Failure
			kv.bc1_bind_text(tins, 1, phys)
			kv.bc1_bind_text(tins, 2, r.revision_id)
			kv.bc1_bind_text(tins, 3, r.key.domain_id)
			kv.bc1_bind_text(tins, 4, r.key.local_id)
			kv.bc1_bind_text(tins, 5, family_str(r.envelope.family_data.family))
			kv.sqlite3_bind_int64(tins, 6, i64(r.envelope.schema_version))
			kv.bc1_bind_text(tins, 7, r.envelope.family_data.kind_label)
			kv.bc1_bind_text(tins, 8, lifecycle_str(r.envelope.lifecycle))
			kv.bc1_bind_text(tins, 9, access_tier_str(r.envelope.access_tier))
			kv.bc1_bind_text(tins, 10, r.envelope.owner_principal_id)
			if r.envelope.has_branch_id {
				kv.bc1_bind_text(tins, 11, r.envelope.branch_id)
			} else {
				kv.sqlite3_bind_null(tins, 11)
			}
			kv.bc1_bind_text(tins, 12, r.envelope.title)
			kv.bc1_bind_text(tins, 13, env_json)
			kv.bc1_bind_text(tins, 14, c.commit_id)
			rc := kv.sqlite3_step(tins)
			kv.sqlite3_finalize(tins)
			if rc != kv.SQLITE_DONE do return {}, .Sqlite_Failure
		}

		// Temporal coordinates
		for tc in r.temporal_coordinates {
			tcins: ^kv.SQLite3_Stmt
			sql: cstring = "INSERT INTO temporal_coordinate(coordinate_id, resource_id, revision_id, axis, calendar_id, precision, lower_bound, upper_bound, value_label, unknown_reason, branch_id, disclosure_ordinal) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12);"
			if kv.sqlite3_prepare_v2(s.db, sql, -1, &tcins, nil) != kv.SQLITE_OK do return {}, .Sqlite_Failure
			kv.bc1_bind_text(tcins, 1, tc.coordinate_id)
			kv.bc1_bind_text(tcins, 2, phys)
			kv.bc1_bind_text(tcins, 3, r.revision_id)
			kv.bc1_bind_text(tcins, 4, temporal_axis_str(tc.axis))
			kv.bc1_bind_text(tcins, 5, tc.calendar_id)
			kv.bc1_bind_text(tcins, 6, temporal_precision_str(tc.precision))
			if tc.has_lower_bound do kv.sqlite3_bind_int64(tcins, 7, i64(tc.lower_bound))
			else do kv.sqlite3_bind_null(tcins, 7)
			if tc.has_upper_bound do kv.sqlite3_bind_int64(tcins, 8, i64(tc.upper_bound))
			else do kv.sqlite3_bind_null(tcins, 8)
			if tc.has_value_label do kv.bc1_bind_text(tcins, 9, tc.value_label)
			else do kv.sqlite3_bind_null(tcins, 9)
			if tc.has_unknown_reason do kv.bc1_bind_text(tcins, 10, tc.unknown_reason)
			else do kv.sqlite3_bind_null(tcins, 10)
			if tc.has_branch_id do kv.bc1_bind_text(tcins, 11, tc.branch_id)
			else do kv.sqlite3_bind_null(tcins, 11)
			if tc.has_disclosure_ord do kv.sqlite3_bind_int64(tcins, 12, i64(tc.disclosure_ordinal))
			else do kv.sqlite3_bind_null(tcins, 12)
			rc := kv.sqlite3_step(tcins)
			kv.sqlite3_finalize(tcins)
			if rc != kv.SQLITE_DONE do return {}, .Sqlite_Failure
		}

		// Source bindings (verify UTF-8 byte boundaries + ACLs)
		for sb in r.source_bindings {
			if err := insert_source_binding_tx(s, actor, r, phys, sb); err != .None do return {}, err
		}

		// Authority history transition
		if err := insert_authority_transition_tx(s, actor, c.commit_id, r, phys); err != .None do return {}, err

		// Capsule index if Continuity::Chat_Capsule
		if r.envelope.family_data.family == .Continuity && r.envelope.family_data.kind_label == "chat_capsule" && r.schema_id == CAPSULE_SCHEMA_ID {
			if err := insert_capsule_index_tx(s, c.commit_id, r, phys); err != .None do return {}, err
		}
	}

	// Cross-domain grants (inside TX before relation checks? Note grants committed above/here apply)
	for g in c.cross_domain_grants {
		gins: ^kv.SQLite3_Stmt
		sql: cstring = "INSERT INTO cross_domain_grant_event(grant_id, source_domain_id, target_domain_id, principal_id, permission, active, actor_principal_id, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &gins, nil) != kv.SQLITE_OK do return {}, .Sqlite_Failure
		kv.bc1_bind_text(gins, 1, g.grant_id)
		kv.bc1_bind_text(gins, 2, g.source_domain_id)
		kv.bc1_bind_text(gins, 3, g.target_domain_id)
		kv.bc1_bind_text(gins, 4, g.principal_id)
		kv.bc1_bind_text(gins, 5, cross_domain_perm_str(g.permission))
		kv.sqlite3_bind_int(gins, 6, 1 if g.active else 0)
		kv.bc1_bind_text(gins, 7, actor.principal_id)
		kv.bc1_bind_text(gins, 8, c.commit_id)
		rc := kv.sqlite3_step(gins)
		kv.sqlite3_finalize(gins)
		if rc != kv.SQLITE_DONE do return {}, .Sqlite_Failure
	}

	// External references
	for er in c.external_references {
		if err := insert_external_reference_tx(s, actor, c.commit_id, er); err != .None do return {}, err
	}

	// Memory relations
	for rel in c.relations {
		from_p := physical_id(rel.from.key, context.allocator)
		to_p := physical_id(rel.to.key, context.allocator)
		rins: ^kv.SQLite3_Stmt
		sql: cstring = "INSERT INTO memory_relation(relation_id, relation_kind, from_resource_id, from_revision_id, to_resource_id, to_revision_id, rationale, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &rins, nil) != kv.SQLITE_OK {
			delete(from_p); delete(to_p)
			return {}, .Sqlite_Failure
		}
		kv.bc1_bind_text(rins, 1, rel.relation_id)
		kv.bc1_bind_text(rins, 2, rel.relation_kind)
		kv.bc1_bind_text(rins, 3, from_p)
		kv.bc1_bind_text(rins, 4, rel.from.revision_id)
		kv.bc1_bind_text(rins, 5, to_p)
		kv.bc1_bind_text(rins, 6, rel.to.revision_id)
		kv.bc1_bind_text(rins, 7, rel.rationale)
		kv.bc1_bind_text(rins, 8, c.commit_id)
		rc := kv.sqlite3_step(rins)
		kv.sqlite3_finalize(rins)
		delete(from_p); delete(to_p)
		if rc != kv.SQLITE_DONE do return {}, .Revision_Not_Found
	}

	// Legacy mappings
	for lm in c.legacy_mappings {
		if !valid_id(lm.source_system) || !valid_id(lm.source_key) do return {}, .Invalid_Input
		if lm.target.domain_id != actor.domain_id do return {}, .Permission_Denied
		tp := physical_id(lm.target, context.allocator)
		lins: ^kv.SQLite3_Stmt
		sql: cstring = "INSERT INTO legacy_identity(source_system, source_key, resource_id, created_commit_id, mapping_status, rationale) VALUES(?1,?2,?3,?4,?5,?6);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &lins, nil) != kv.SQLITE_OK {
			delete(tp)
			return {}, .Sqlite_Failure
		}
		kv.bc1_bind_text(lins, 1, lm.source_system)
		kv.bc1_bind_text(lins, 2, lm.source_key)
		kv.bc1_bind_text(lins, 3, tp)
		kv.bc1_bind_text(lins, 4, c.commit_id)
		kv.bc1_bind_text(lins, 5, lm.status)
		kv.bc1_bind_text(lins, 6, lm.rationale)
		rc := kv.sqlite3_step(lins)
		kv.sqlite3_finalize(lins)
		delete(tp)
		if rc != kv.SQLITE_DONE do return {}, .Sqlite_Failure
	}

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return {}, .Sqlite_Failure
	tx_ok = true

	return Commit_Receipt{
		commit_id         = strings.clone(c.commit_id, context.allocator),
		idempotency_key   = strings.clone(c.idempotency_key, context.allocator),
		committed_unix_ms = committed_ms,
		resources_changed = len(c.records),
		revisions_created = len(c.records),
		relations_created = len(c.relations),
		replayed          = false,
	}, .None
}

@(private)
authorize_reference_access :: proc(s: ^Memory_Store, actor: Request_Actor, from_dom: string, to_dom: string, perm: string) -> Memory_Error {
	if from_dom == to_dom {
		rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
		if _, err := require_role(s, actor.principal_id, from_dom, rr[:]); err != .None do return err
		return require_scope(s, actor.principal_id, from_dom, "read")
	}
	return check_cross_domain_grant(s, actor, from_dom, to_dom, perm)
}

@(private)
insert_source_binding_tx :: proc(s: ^Memory_Store, actor: Request_Actor, target_mut: Record_Mutation, target_phys: string, b: Source_Binding) -> Memory_Error {
	if !valid_id(b.source.key.domain_id) || !valid_id(b.source.key.local_id) do return .Invalid_Input
	if err := authorize_reference_access(s, actor, target_mut.key.domain_id, b.source.key.domain_id, "read_content"); err != .None {
		return err
	}
	src_phys := physical_id(b.source.key, context.allocator)
	defer delete(src_phys)

	fmt_id, sch_id, cid, blen, mode, pack_id, pack_off, bao_id, bao_off, _, sha_dig, b3_root, inline_b, meta_err := load_rev_payload_locator(s, src_phys, b.source.revision_id)
	defer {
		delete(fmt_id); delete(sch_id); delete(cid)
		if inline_b != nil do delete(inline_b)
	}
	if meta_err != .None do return .Typed_Record_Not_Found
	if b.byte_end > blen do return .Range_Out_Of_Bounds

	if b.coordinate_kind == .Utf8_Bytes {
		if fmt_id != "text/utf-8" do return .Invalid_Utf8_Boundary
		ok_s, err_s := check_bc0_utf8_boundary(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, b.byte_start)
		if err_s != .None || !ok_s do return .Invalid_Utf8_Boundary
		ok_e, err_e := check_bc0_utf8_boundary(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, b.byte_end)
		if err_e != .None || !ok_e do return .Invalid_Utf8_Boundary
	}

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT INTO source_binding(binding_id, target_resource_id, target_revision_id, occurrence_id, source_resource_id, source_revision_id, byte_start, byte_end, coordinate_kind, evidence_role) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)
	kv.bc1_bind_text(ins, 1, b.binding_id)
	kv.bc1_bind_text(ins, 2, target_phys)
	kv.bc1_bind_text(ins, 3, target_mut.revision_id)
	kv.bc1_bind_text(ins, 4, b.occurrence_id)
	kv.bc1_bind_text(ins, 5, src_phys)
	kv.bc1_bind_text(ins, 6, b.source.revision_id)
	kv.sqlite3_bind_int64(ins, 7, c.int64_t(b.byte_start))
	kv.sqlite3_bind_int64(ins, 8, c.int64_t(b.byte_end))
	kv.bc1_bind_text(ins, 9, "binary_bytes" if b.coordinate_kind == .Binary_Bytes else "utf8_bytes")
	kv.bc1_bind_text(ins, 10, b.evidence_role)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

@(private)
insert_authority_transition_tx :: proc(s: ^Memory_Store, actor: Request_Actor, commit_id: string, r: Record_Mutation, phys: string) -> Memory_Error {
	prior_lc := ""
	has_prior := false
	if r.has_expected_current {
		st: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(s.db, "SELECT lifecycle FROM typed_record WHERE resource_id=?1 AND revision_id=?2;", -1, &st, nil) == kv.SQLITE_OK {
			kv.bc1_bind_text(st, 1, phys)
			kv.bc1_bind_text(st, 2, r.expected_current_revision_id)
			if kv.sqlite3_step(st) == kv.SQLITE_ROW {
				prior_lc = kv.bc1_col_string(st, 0, context.allocator)
				has_prior = true
			}
			kv.sqlite3_finalize(st)
		}
	}
	defer if has_prior do delete(prior_lc)

	next_lc := lifecycle_str(r.envelope.lifecycle)
	if (has_prior && prior_lc == next_lc) || (!has_prior && (r.envelope.lifecycle == .Working || r.envelope.lifecycle == .Proposed)) {
		return .None
	}
	if !r.envelope.has_authority_rationale || len(strings.trim_space(r.envelope.authority_rationale)) == 0 {
		return .None
	}

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT INTO authority_history(event_id, resource_id, revision_id, prior_state, next_state, actor_principal_id, evidence_resource_id, evidence_revision_id, rationale, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)
	ev_id := fmt.aprintf("%s:%s", commit_id, r.revision_id, allocator = context.allocator)
	defer delete(ev_id)
	kv.bc1_bind_text(ins, 1, ev_id)
	kv.bc1_bind_text(ins, 2, phys)
	kv.bc1_bind_text(ins, 3, r.revision_id)
	if has_prior do kv.bc1_bind_text(ins, 4, prior_lc)
	else do kv.sqlite3_bind_null(ins, 4)
	kv.bc1_bind_text(ins, 5, next_lc)
	kv.bc1_bind_text(ins, 6, actor.principal_id)
	if r.envelope.has_authority_evidence {
		ep := physical_id(r.envelope.authority_evidence.key, context.allocator)
		kv.bc1_bind_text(ins, 7, ep)
		kv.bc1_bind_text(ins, 8, r.envelope.authority_evidence.revision_id)
		delete(ep)
	} else {
		kv.sqlite3_bind_null(ins, 7)
		kv.sqlite3_bind_null(ins, 8)
	}
	kv.bc1_bind_text(ins, 9, r.envelope.authority_rationale)
	kv.bc1_bind_text(ins, 10, commit_id)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

@(private)
insert_capsule_index_tx :: proc(s: ^Memory_Store, commit_id: string, r: Record_Mutation, phys: string) -> Memory_Error {
	doc, ok := decode_capsule_document_json(r.payload, context.allocator)
	if !ok do return .Invalid_Input
	defer capsule_document_destroy(&doc)

	if !valid_id(doc.project_id) || !valid_id(doc.curator_principal_id) do return .Invalid_Input
	if perr := ensure_principal_if_missing(s.db, doc.curator_principal_id, commit_id); perr != .None do return perr

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT INTO capsule_index(resource_id, revision_id, domain_id, project_id, curator_principal_id, capsule_status, parent_resource_id, parent_revision_id, item_count, checkpoint_count, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)

	kv.bc1_bind_text(ins, 1, phys)
	kv.bc1_bind_text(ins, 2, r.revision_id)
	kv.bc1_bind_text(ins, 3, r.key.domain_id)
	kv.bc1_bind_text(ins, 4, doc.project_id)
	kv.bc1_bind_text(ins, 5, doc.curator_principal_id)
	kv.bc1_bind_text(ins, 6, capsule_status_str(doc.status))
	if doc.has_forked_from {
		pp := physical_id(doc.forked_from.capsule.key, context.allocator)
		kv.bc1_bind_text(ins, 7, pp)
		kv.bc1_bind_text(ins, 8, doc.forked_from.capsule.revision_id)
		delete(pp)
	} else {
		kv.sqlite3_bind_null(ins, 7)
		kv.sqlite3_bind_null(ins, 8)
	}
	kv.sqlite3_bind_int64(ins, 9, c.int64_t(len(doc.items)))
	kv.sqlite3_bind_int64(ins, 10, c.int64_t(len(doc.checkpoints)))
	kv.bc1_bind_text(ins, 11, commit_id)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure

	for sess in doc.attached_sessions {
		if !valid_id(sess.session_id) || !valid_id(sess.principal_id) do return .Invalid_Input
		if serr := ensure_principal_if_missing(s.db, sess.principal_id, commit_id); serr != .None do return serr
		brow := fmt.aprintf("%s::%s::%s", phys, r.revision_id, sess.session_id, allocator = context.allocator)
		defer delete(brow)

		sins: ^kv.SQLite3_Stmt
		ssql: cstring = "INSERT INTO capsule_session_binding(binding_row_id, capsule_resource_id, capsule_revision_id, session_id, principal_id, conversation_label, state, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8);"
		if kv.sqlite3_prepare_v2(s.db, ssql, -1, &sins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
		kv.bc1_bind_text(sins, 1, brow)
		kv.bc1_bind_text(sins, 2, phys)
		kv.bc1_bind_text(sins, 3, r.revision_id)
		kv.bc1_bind_text(sins, 4, sess.session_id)
		kv.bc1_bind_text(sins, 5, sess.principal_id)
		kv.bc1_bind_text(sins, 6, sess.conversation_label)
		kv.bc1_bind_text(sins, 7, session_state_str(sess.state))
		kv.bc1_bind_text(sins, 8, commit_id)
		rc := kv.sqlite3_step(sins)
		kv.sqlite3_finalize(sins)
		if rc != kv.SQLITE_DONE do return .Sqlite_Failure
	}
	return .None
}

@(private)
insert_external_reference_tx :: proc(s: ^Memory_Store, actor: Request_Actor, commit_id: string, er: External_Reference_Input) -> Memory_Error {
	if !valid_id(er.reference_id) || !valid_id(er.event_id) || !valid_id(er.target.key.domain_id) ||
		!valid_id(er.target.key.local_id) || !valid_id(er.target.revision_id) || !valid_id(er.resolver_id) {
		return .Invalid_Input
	}
	if er.from.key.domain_id != actor.domain_id || er.target.key.domain_id == actor.domain_id ||
		er.authorization_receipt.key.domain_id != actor.domain_id || !valid_hex_64(er.authorization_digest) {
		return .Invalid_Input
	}
	roles := [2]Member_Role{.Owner, .Custodian}
	role, rerr := require_role(s, actor.principal_id, actor.domain_id, roles[:])
	if rerr != .None do return rerr
	if serr := require_scope(s, actor.principal_id, actor.domain_id, "write"); serr != .None do return serr
	if !revision_exists_db(s.db, er.from.key, er.from.revision_id) do return .Typed_Record_Not_Found
	if !revision_exists_db(s.db, er.authorization_receipt.key, er.authorization_receipt.revision_id) do return .Typed_Record_Not_Found

	ap := physical_id(er.authorization_receipt.key, context.allocator)
	defer delete(ap)
	ast: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, "SELECT family, lifecycle FROM typed_record WHERE resource_id=?1 AND revision_id=?2;", -1, &ast, nil) != kv.SQLITE_OK {
		return .Sqlite_Failure
	}
	kv.bc1_bind_text(ast, 1, ap)
	kv.bc1_bind_text(ast, 2, er.authorization_receipt.revision_id)
	if kv.sqlite3_step(ast) != kv.SQLITE_ROW {
		kv.sqlite3_finalize(ast)
		return .Typed_Record_Not_Found
	}
	rfam := kv.bc1_col_string(ast, 0, context.allocator)
	rlc := kv.bc1_col_string(ast, 1, context.allocator)
	kv.sqlite3_finalize(ast)
	defer { delete(rfam); delete(rlc) }

	if er.state == .Authorized && (role != .Custodian || rlc != "governing" || (rfam != "governance" && rfam != "custodial")) {
		return .Permission_Denied
	}

	fp := physical_id(er.from.key, context.allocator)
	tp := physical_id(er.target.key, context.allocator)
	defer { delete(fp); delete(tp) }

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT INTO external_reference(reference_id, event_id, from_resource_id, from_revision_id, target_domain_id, target_resource_id, target_revision_id, permission, authorization_resource_id, authorization_revision_id, authorization_digest, resolver_id, state, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)
	ldig := strings.to_lower(er.authorization_digest, context.allocator)
	defer delete(ldig)
	kv.bc1_bind_text(ins, 1, er.reference_id)
	kv.bc1_bind_text(ins, 2, er.event_id)
	kv.bc1_bind_text(ins, 3, fp)
	kv.bc1_bind_text(ins, 4, er.from.revision_id)
	kv.bc1_bind_text(ins, 5, er.target.key.domain_id)
	kv.bc1_bind_text(ins, 6, tp)
	kv.bc1_bind_text(ins, 7, er.target.revision_id)
	kv.bc1_bind_text(ins, 8, cross_domain_perm_str(er.permission))
	kv.bc1_bind_text(ins, 9, ap)
	kv.bc1_bind_text(ins, 10, er.authorization_receipt.revision_id)
	kv.bc1_bind_text(ins, 11, ldig)
	kv.bc1_bind_text(ins, 12, er.resolver_id)
	kv.bc1_bind_text(ins, 13, ext_ref_state_str(er.state))
	kv.bc1_bind_text(ins, 14, commit_id)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

// ── BC0 Payload Locators & Lock-Free Positional OVERLAPPED ReadFile ───────────

@(private)
load_rev_payload_locator :: proc(
	s: ^Memory_Store,
	phys: string,
	rev_id: string,
	allocator := context.allocator,
) -> (
	format_id: string,
	schema_id: string,
	commit_id: string,
	byte_len: u64,
	mode: Payload_Storage_Mode,
	pack_id: u32,
	pack_offset: u64,
	bao_id: u32,
	bao_offset: u64,
	created_ms: u64,
	sha_dig: [32]u8,
	b3_root: [32]u8,
	inline_bytes: []u8,
	err: Memory_Error,
) {
	stmt := s.stmts.read_rev_payload_meta
	stmt_reset(stmt)
	defer stmt_reset(stmt)

	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return "", "", "", 0, .Inline, 0, 0, 0, 0, 0, {}, {}, nil, .Typed_Record_Not_Found

	format_id = kv.bc1_col_string(stmt, 0, allocator)
	schema_id = kv.bc1_col_string(stmt, 1, allocator)
	commit_id = kv.bc1_col_string(stmt, 2, allocator)
	created_ms = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 3))))

	ok_s, ok_b3 := false, false
	sha_dig, ok_s = kv.bc1_col_blob_32(stmt, 5)
	b3_root, ok_b3 = kv.bc1_col_blob_32(stmt, 6)
	if !ok_s || !ok_b3 {
		delete(format_id, allocator); delete(schema_id, allocator); delete(commit_id, allocator)
		return "", "", "", 0, .Inline, 0, 0, 0, 0, 0, {}, {}, nil, .Typed_Record_Integrity
	}

	byte_len = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 7))))
	mode = Payload_Storage_Mode(kv.sqlite3_column_int(stmt, 8))
	pack_id = u32(kv.sqlite3_column_int64(stmt, 9))
	pack_offset = u64(kv.sqlite3_column_int64(stmt, 10))
	bao_id = u32(kv.sqlite3_column_int64(stmt, 12))
	bao_offset = u64(kv.sqlite3_column_int64(stmt, 13))

	if mode == .Inline {
		nb := int(kv.sqlite3_column_bytes(stmt, 15))
		ptr := kv.sqlite3_column_blob(stmt, 15)
		inline_bytes = make([]u8, nb, allocator)
		if nb > 0 && ptr != nil do copy(inline_bytes, ([^]u8)(ptr)[:nb])
	}
	return format_id, schema_id, commit_id, byte_len, mode, pack_id, pack_offset, bao_id, bao_offset, created_ms, sha_dig, b3_root, inline_bytes, .None
}

@(private)
load_full_payload_verified :: proc(
	s: ^Memory_Store,
	mode: Payload_Storage_Mode,
	pack_id: u32,
	pack_offset: u64,
	bao_id: u32,
	bao_offset: u64,
	byte_len: u64,
	expected_sha: [32]u8,
	expected_b3: [32]u8,
	inline_bytes: []u8,
	allocator := context.allocator,
) -> ([]u8, Memory_Error) {
	if mode == .Inline {
		if u64(len(inline_bytes)) != byte_len do return nil, .Payload_Digest_Collision
		if sha256_bytes(inline_bytes) != expected_sha || ps.blake3_hash(inline_bytes) != expected_b3 {
			return nil, .Payload_Digest_Collision
		}
		out := make([]u8, len(inline_bytes), allocator)
		if len(inline_bytes) > 0 do copy(out, inline_bytes)
		return out, .None
	}

	if mode == .BC0_Raw {
		raw, r_err := kv.bc0_read_frame_overlapped(s.vault, pack_id, pack_offset, expected_b3, true, &s.read_sess, allocator)
		if r_err != .None do return nil, .Typed_Record_Integrity
		if u64(len(raw)) != byte_len || sha256_bytes(raw) != expected_sha {
			delete(raw, allocator)
			return nil, .Typed_Record_Integrity
		}
		return raw, .None
	}

	// FastCDC_Recipe: read recipe + full range via OVERLAPPED positional ReadFile + Bao verification
	recipe_raw, rr_err := kv.bc0_read_frame_overlapped(s.vault, pack_id, pack_offset, {}, true, &s.read_sess, context.allocator)
	if rr_err != .None do return nil, .Typed_Record_Integrity
	defer delete(recipe_raw)

	rhdr, entries, dec_err := kv.bc0_decode_recipe(recipe_raw)
	if dec_err != .None || rhdr.total_byte_len != byte_len || rhdr.blake3_root != expected_b3 {
		return nil, .Typed_Record_Integrity
	}
	out := make([]u8, int(byte_len), allocator)
	if byte_len > 0 {
		if sp_err := kv.bc0_read_recipe_span(s.vault, entries, 0, byte_len, &s.read_sess, out); sp_err != .None {
			delete(out, allocator)
			return nil, .Vault_Failure
		}
	}
	if ps.blake3_hash(out) != expected_b3 || sha256_bytes(out) != expected_sha {
		delete(out, allocator)
		return nil, .Typed_Record_Integrity
	}
	_ = bao_id; _ = bao_offset
	return out, .None
}

@(private)
check_bc0_utf8_boundary :: proc(
	s: ^Memory_Store,
	mode: Payload_Storage_Mode,
	pack_id: u32,
	pack_offset: u64,
	bao_id: u32,
	bao_offset: u64,
	byte_len: u64,
	sha_dig: [32]u8,
	b3_root: [32]u8,
	inline_bytes: []u8,
	off: u64,
) -> (bool, Memory_Error) {
	if off > byte_len do return false, .Range_Out_Of_Bounds
	if off == 0 || off == byte_len do return true, .None
	if mode == .Inline do return utf8_is_boundary_in_slice(inline_bytes, off), .None

	sl, err := read_bc0_slice(s, mode, pack_id, pack_offset, bao_id, bao_offset, byte_len, sha_dig, b3_root, inline_bytes, off, 1, false, context.allocator)
	if err != .None do return false, err
	defer delete(sl)
	return len(sl) == 1 && (sl[0] & 0xC0) != 0x80, .None
}

@(private)
read_bc0_slice :: proc(
	s: ^Memory_Store,
	mode: Payload_Storage_Mode,
	pack_id: u32,
	pack_offset: u64,
	bao_id: u32,
	bao_offset: u64,
	byte_len: u64,
	expected_sha: [32]u8,
	expected_b3: [32]u8,
	inline_bytes: []u8,
	offset: u64,
	length: u64,
	verify_full: bool,
	allocator := context.allocator,
) -> ([]u8, Memory_Error) {
	if offset > byte_len || offset + length > byte_len do return nil, .Range_Out_Of_Bounds
	if length == 0 do return make([]u8, 0, allocator), .None

	if mode == .Inline {
		if verify_full && (sha256_bytes(inline_bytes) != expected_sha || ps.blake3_hash(inline_bytes) != expected_b3) {
			return nil, .Typed_Record_Integrity
		}
		out := make([]u8, int(length), allocator)
		copy(out, inline_bytes[int(offset) : int(offset + length)])
		return out, .None
	}

	if mode == .BC0_Raw {
		if verify_full {
			full, err := load_full_payload_verified(s, mode, pack_id, pack_offset, bao_id, bao_offset, byte_len, expected_sha, expected_b3, inline_bytes, context.allocator)
			if err != .None do return nil, err
			defer delete(full)
			out := make([]u8, int(length), allocator)
			copy(out, full[int(offset) : int(offset + length)])
			return out, .None
		}
		// Fast lock-free positional OVERLAPPED ReadFile on ONLY the requested slice
		h, h_err := kv.bc0_get_pack_reader(s.vault, pack_id)
		if h_err != .None do return nil, .Vault_Failure
		hdr: kv.Pack_Frame_Header
		hdr_b := (^[size_of(kv.Pack_Frame_Header)]u8)(&hdr)[:]
		if kv.win_read_positional(h, &s.read_sess, pack_offset, hdr_b) != .None do return nil, .Vault_Failure
		if hdr.magic != kv.KFRM_MAGIC || hdr.byte_len != byte_len || hdr.blake3_32 != expected_b3 {
			return nil, .Typed_Record_Integrity
		}
		out := make([]u8, int(length), allocator)
		if kv.win_read_positional(h, &s.read_sess, pack_offset + kv.FRAME_HEADER_SIZE + offset, out) != .None {
			delete(out, allocator)
			return nil, .Vault_Failure
		}
		return out, .None
	}

	// FastCDC_Recipe: read ONLY the overlapping 1 KiB Bao leaves + O(log N) Merkle proof!
	recipe_raw, rr_err := kv.bc0_read_frame_overlapped(s.vault, pack_id, pack_offset, {}, true, &s.read_sess, context.allocator)
	if rr_err != .None do return nil, .Typed_Record_Integrity
	defer delete(recipe_raw)

	rhdr, entries, dec_err := kv.bc0_decode_recipe(recipe_raw)
	if dec_err != .None || rhdr.total_byte_len != byte_len || rhdr.blake3_root != expected_b3 {
		return nil, .Typed_Record_Integrity
	}

	end_b := offset + length
	lo_chunk := offset / kv.BAO_LEAF_SIZE
	hi_chunk := (end_b - 1) / kv.BAO_LEAF_SIZE
	read_start := lo_chunk * kv.BAO_LEAF_SIZE
	read_end := min(byte_len, (hi_chunk + 1) * kv.BAO_LEAF_SIZE)
	leaf_buf := make([]u8, int(read_end - read_start), context.allocator)
	defer delete(leaf_buf)

	if kv.bc0_read_recipe_span(s.vault, entries, read_start, read_end, &s.read_sess, leaf_buf) != .None {
		return nil, .Vault_Failure
	}
	if verify_full {
		bao_h, b_err := kv.bc0_get_bao_reader(s.vault, bao_id)
		if b_err != .None do return nil, .Vault_Failure
		_, bv_err := kv.bao_verify_range(bao_h, &s.read_sess, bao_offset, byte_len, expected_b3, offset, end_b, leaf_buf)
		if bv_err != .None do return nil, .Typed_Record_Integrity
	}

	out := make([]u8, int(length), allocator)
	rel_s := int(offset - read_start)
	copy(out, leaf_buf[rel_s : rel_s + int(length)])
	return out, .None
}

// ── Record Read, List, Source Read, Evidence Read & Document Patch ────────────

read_record :: proc(s: ^Memory_Store, actor: Request_Actor, ref: Record_Ref, allocator := context.allocator) -> (Stored_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	return read_record_locked(s, actor, ref, allocator)
}

read_current :: proc(s: ^Memory_Store, actor: Request_Actor, key: Record_Key, allocator := context.allocator) -> (Stored_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	cur_rev, ok := get_current_rev_locked(s, key, context.allocator)
	if !ok do return {}, .Typed_Record_Not_Found
	defer delete(cur_rev)
	return read_record_locked(s, actor, Record_Ref{key = key, revision_id = cur_rev}, allocator)
}

@(private)
get_current_rev_locked :: proc(s: ^Memory_Store, key: Record_Key, allocator := context.allocator) -> (string, bool) {
	phys := physical_id(key, context.allocator)
	defer delete(phys)
	stmt := s.stmts.get_resource_head
	stmt_reset(stmt)
	defer stmt_reset(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW do return "", false
	return kv.bc1_col_string(stmt, 0, allocator), true
}

@(private)
read_record_locked :: proc(s: ^Memory_Store, actor: Request_Actor, ref: Record_Ref, allocator := context.allocator) -> (Stored_Record, Memory_Error) {
	phys := physical_id(ref.key, context.allocator)
	defer delete(phys)

	mstmt := s.stmts.read_typed_meta
	stmt_reset(mstmt)
	kv.bc1_bind_text(mstmt, 1, phys)
	kv.bc1_bind_text(mstmt, 2, ref.revision_id)
	if kv.sqlite3_step(mstmt) != kv.SQLITE_ROW {
		stmt_reset(mstmt)
		return {}, .Typed_Record_Not_Found
	}
	dom := kv.bc1_col_string(mstmt, 0, context.allocator)
	loc := kv.bc1_col_string(mstmt, 1, context.allocator)
	fam_s := kv.bc1_col_string(mstmt, 2, context.allocator)
	sv := u32(kv.sqlite3_column_int64(mstmt, 3))
	lc_s := kv.bc1_col_string(mstmt, 4, context.allocator)
	at_s := kv.bc1_col_string(mstmt, 5, context.allocator)
	owner := kv.bc1_col_string(mstmt, 6, context.allocator)
	has_br := kv.sqlite3_column_type(mstmt, 7) != 5
	br := kv.bc1_col_string(mstmt, 7, allocator) if has_br else ""
	title := kv.bc1_col_string(mstmt, 8, allocator)
	fd_json := kv.bc1_col_string(mstmt, 9, context.allocator)
	stmt_reset(mstmt)
	defer {
		delete(dom); delete(loc); delete(fam_s); delete(lc_s); delete(at_s); delete(owner); delete(fd_json)
	}

	if dom != ref.key.domain_id || loc != ref.key.local_id {
		if has_br do delete(br, allocator)
		delete(title, allocator)
		return {}, .Typed_Record_Integrity
	}
	if aerr := authorize_read_for_key(s, actor, ref.key, ref.revision_id); aerr != .None {
		if has_br do delete(br, allocator)
		delete(title, allocator)
		return {}, aerr
	}

	fam, ok_fam := family_parse(fam_s)
	lc, ok_lc := lifecycle_parse(lc_s)
	at, ok_at := access_tier_parse(at_s)
	env, ok_env := decode_record_envelope_json(fd_json, allocator)
	if !ok_fam || !ok_lc || !ok_at || !ok_env || env.family_data.family != fam || env.schema_version != sv || sv != 1 {
		if ok_env do record_envelope_destroy(&env, allocator)
		if has_br do delete(br, allocator)
		delete(title, allocator)
		return {}, .Typed_Record_Integrity
	}
	// Sync envelope top-level columns cleanly
	env.lifecycle = lc
	env.access_tier = at
	delete(env.title, allocator); env.title = title
	if env.has_branch_id do delete(env.branch_id, allocator)
	env.branch_id = br; env.has_branch_id = has_br

	fmt_id, sch_id, cid, blen, mode, pack_id, pack_off, bao_id, bao_off, created_ms, sha_dig, b3_root, inline_b, lerr := load_rev_payload_locator(s, phys, ref.revision_id, allocator)
	if lerr != .None {
		record_envelope_destroy(&env, allocator)
		return {}, lerr
	}
	defer if inline_b != nil do delete(inline_b, allocator)

	payload, perr := load_full_payload_verified(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, allocator)
	if perr != .None {
		delete(fmt_id, allocator); delete(sch_id, allocator); delete(cid, allocator)
		record_envelope_destroy(&env, allocator)
		return {}, perr
	}

	sha_s := sha_dig
	tcoords := load_temporal_coords(s.db, phys, ref.revision_id, allocator)
	sbinds := load_visible_bindings(s, actor, phys, ref.revision_id, allocator)
	erefs := load_external_references(s, actor, phys, ref.revision_id, allocator)

	return Stored_Record{
		key                  = Record_Key{domain_id = strings.clone(ref.key.domain_id, allocator), local_id = strings.clone(ref.key.local_id, allocator)},
		revision_id          = strings.clone(ref.revision_id, allocator),
		payload_digest       = string(hex.encode(sha_s[:], allocator)),
		payload              = payload,
		format_id            = fmt_id,
		schema_id            = sch_id,
		envelope             = env,
		created_commit_id    = cid,
		created_unix_ms      = created_ms,
		temporal_coordinates = tcoords,
		source_bindings      = sbinds,
		external_references  = erefs,
	}, .None
}

@(private)
load_temporal_coords :: proc(db: ^kv.SQLite3_DB, phys: string, rev_id: string, allocator := context.allocator) -> []Temporal_Coordinate {
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT coordinate_id, axis, calendar_id, precision, lower_bound, upper_bound, value_label, unknown_reason, branch_id, disclosure_ordinal FROM temporal_coordinate WHERE resource_id=?1 AND revision_id=?2 ORDER BY coordinate_id;"
	if kv.sqlite3_prepare_v2(db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)

	out := make([dynamic]Temporal_Coordinate, 0, 4, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		ax_s := kv.bc1_col_string(stmt, 1, context.allocator)
		pr_s := kv.bc1_col_string(stmt, 3, context.allocator)
		ax, _ := temporal_axis_parse(ax_s)
		pr, _ := temporal_precision_parse(pr_s)
		delete(ax_s); delete(pr_s)

		has_lb := kv.sqlite3_column_type(stmt, 4) != 5
		has_ub := kv.sqlite3_column_type(stmt, 5) != 5
		has_vl := kv.sqlite3_column_type(stmt, 6) != 5
		has_ur := kv.sqlite3_column_type(stmt, 7) != 5
		has_br := kv.sqlite3_column_type(stmt, 8) != 5
		has_do := kv.sqlite3_column_type(stmt, 9) != 5

		append(&out, Temporal_Coordinate{
			coordinate_id      = kv.bc1_col_string(stmt, 0, allocator),
			axis               = ax,
			calendar_id        = kv.bc1_col_string(stmt, 2, allocator),
			precision          = pr,
			lower_bound        = i64(kv.sqlite3_column_int64(stmt, 4)) if has_lb else 0,
			has_lower_bound    = has_lb,
			upper_bound        = i64(kv.sqlite3_column_int64(stmt, 5)) if has_ub else 0,
			has_upper_bound    = has_ub,
			value_label        = kv.bc1_col_string(stmt, 6, allocator) if has_vl else "",
			has_value_label    = has_vl,
			unknown_reason     = kv.bc1_col_string(stmt, 7, allocator) if has_ur else "",
			has_unknown_reason = has_ur,
			branch_id          = kv.bc1_col_string(stmt, 8, allocator) if has_br else "",
			has_branch_id      = has_br,
			disclosure_ordinal = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 9)))) if has_do else 0,
			has_disclosure_ord = has_do,
		})
	}
	return out[:]
}

@(private)
load_visible_bindings :: proc(s: ^Memory_Store, actor: Request_Actor, phys: string, rev_id: string, allocator := context.allocator) -> []Source_Binding {
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT binding_id, occurrence_id, source_resource_id, source_revision_id, byte_start, byte_end, coordinate_kind, evidence_role FROM source_binding WHERE target_resource_id=?1 AND target_revision_id=?2 ORDER BY binding_id;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)

	out := make([dynamic]Source_Binding, 0, 4, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		sp := kv.bc1_col_string(stmt, 2, context.allocator)
		sk, ok_sk := split_physical(sp, allocator)
		delete(sp)
		if !ok_sk do continue
		srev := kv.bc1_col_string(stmt, 3, allocator)
		if authorize_read_for_key(s, actor, sk, srev) != .None {
			record_key_destroy(&sk, allocator)
			delete(srev, allocator)
			continue
		}
		ck_s := kv.bc1_col_string(stmt, 6, context.allocator)
		ck := Source_Coordinate_Kind.Binary_Bytes if ck_s == "binary_bytes" else Source_Coordinate_Kind.Utf8_Bytes
		delete(ck_s)
		append(&out, Source_Binding{
			binding_id      = kv.bc1_col_string(stmt, 0, allocator),
			occurrence_id   = kv.bc1_col_string(stmt, 1, allocator),
			source          = Record_Ref{key = sk, revision_id = srev},
			byte_start      = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 4)))),
			byte_end        = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 5)))),
			coordinate_kind = ck,
			evidence_role   = kv.bc1_col_string(stmt, 7, allocator),
		})
	}
	return out[:]
}

@(private)
load_external_references :: proc(s: ^Memory_Store, actor: Request_Actor, phys: string, rev_id: string, allocator := context.allocator) -> []Stored_External_Reference {
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT e.reference_id, e.event_id, e.target_domain_id, e.target_resource_id, e.target_revision_id, e.permission, e.authorization_resource_id, e.authorization_revision_id, e.authorization_digest, e.resolver_id, e.state FROM external_reference e WHERE e.from_resource_id=?1 AND e.from_revision_id=?2 AND e.event_seq=(SELECT max(x.event_seq) FROM external_reference x WHERE x.reference_id=e.reference_id) ORDER BY e.reference_id;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, rev_id)

	out := make([dynamic]Stored_External_Reference, 0, 4, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		ap := kv.bc1_col_string(stmt, 6, context.allocator)
		ak, ok_ak := split_physical(ap, allocator)
		delete(ap)
		if !ok_ak do continue
		arev := kv.bc1_col_string(stmt, 7, allocator)
		if authorize_read_for_key(s, actor, ak, arev) != .None {
			record_key_destroy(&ak, allocator); delete(arev, allocator)
			continue
		}
		tp := kv.bc1_col_string(stmt, 3, context.allocator)
		tk, ok_tk := split_physical(tp, allocator)
		delete(tp)
		if !ok_tk {
			tk = Record_Key{domain_id = kv.bc1_col_string(stmt, 2, allocator), local_id = strings.clone("", allocator)}
		}
		ps_s := kv.bc1_col_string(stmt, 5, context.allocator)
		perm, _ := cross_domain_perm_parse(ps_s)
		delete(ps_s)
		ss_s := kv.bc1_col_string(stmt, 10, context.allocator)
		est, _ := ext_ref_state_parse(ss_s)
		delete(ss_s)

		append(&out, Stored_External_Reference{
			reference_id          = kv.bc1_col_string(stmt, 0, allocator),
			event_id              = kv.bc1_col_string(stmt, 1, allocator),
			target                = Record_Ref{key = tk, revision_id = kv.bc1_col_string(stmt, 4, allocator)},
			permission            = perm,
			authorization_receipt = Record_Ref{key = ak, revision_id = arev},
			authorization_digest  = kv.bc1_col_string(stmt, 8, allocator),
			resolver_id           = kv.bc1_col_string(stmt, 9, allocator),
			state                 = est,
		})
	}
	return out[:]
}

list_records :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	has_family: bool = false,
	family: Family = .Source,
	has_branch: bool = false,
	branch: string = "",
	limit: int = 1000,
	allocator := context.allocator,
) -> ([]Record_Summary, Memory_Error) {
	return list_records_after(s, actor, domain_id, has_family, family, has_branch, branch, false, "", limit, allocator)
}

list_records_after :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	domain_id: string,
	has_family: bool,
	family: Family,
	has_branch: bool,
	branch: string,
	has_after: bool,
	after_local_id: string,
	limit: int,
	allocator := context.allocator,
) -> ([]Record_Summary, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	if actor.domain_id != domain_id || limit <= 0 || limit > 10_000 do return nil, .Permission_Denied

	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	role, rerr := require_role(s, actor.principal_id, domain_id, rr[:])
	if rerr != .None do return nil, rerr
	if serr := require_scope(s, actor.principal_id, domain_id, "read"); serr != .None do return nil, serr

	is_custodian := c.int(1 if role == .Custodian else 0)
	sql_fam: cstring = "SELECT t.local_id, t.revision_id, t.family, t.lifecycle, t.access_tier, t.owner_principal_id, t.title, t.branch_id FROM typed_record t INDEXED BY typed_record_scope JOIN resource r ON r.resource_id=t.resource_id AND r.current_revision_id=t.revision_id WHERE t.domain_id=?1 AND t.family=?2 AND (?3 IS NULL OR t.branch_id=?3) AND (?4 IS NULL OR t.local_id > ?4) AND (t.access_tier='domain_shared' OR (t.access_tier='private' AND t.owner_principal_id=?5) OR (t.access_tier='sealed' AND ?6=1)) ORDER BY t.local_id LIMIT ?7;"
	sql_all: cstring = "SELECT t.local_id, t.revision_id, t.family, t.lifecycle, t.access_tier, t.owner_principal_id, t.title, t.branch_id FROM typed_record t JOIN resource r ON r.resource_id=t.resource_id AND r.current_revision_id=t.revision_id WHERE t.domain_id=?1 AND (?2 IS NULL OR t.family=?2) AND (?3 IS NULL OR t.branch_id=?3) AND (?4 IS NULL OR t.local_id > ?4) AND (t.access_tier='domain_shared' OR (t.access_tier='private' AND t.owner_principal_id=?5) OR (t.access_tier='sealed' AND ?6=1)) ORDER BY t.local_id LIMIT ?7;"

	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, sql_fam if has_family else sql_all, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)

	kv.bc1_bind_text(stmt, 1, domain_id)
	if has_family do kv.bc1_bind_text(stmt, 2, family_str(family))
	else do kv.sqlite3_bind_null(stmt, 2)
	if has_branch do kv.bc1_bind_text(stmt, 3, branch)
	else do kv.sqlite3_bind_null(stmt, 3)
	if has_after do kv.bc1_bind_text(stmt, 4, after_local_id)
	else do kv.sqlite3_bind_null(stmt, 4)
	kv.bc1_bind_text(stmt, 5, actor.principal_id)
	kv.sqlite3_bind_int(stmt, 6, is_custodian)
	kv.sqlite3_bind_int64(stmt, 7, c.int64_t(limit))

	out := make([dynamic]Record_Summary, 0, min(limit, 64), allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		tier_s := kv.bc1_col_string(stmt, 4, context.allocator)
		owner_s := kv.bc1_col_string(stmt, 5, context.allocator)
		aerr := authorize_read(s, actor, domain_id, tier_s, owner_s)
		delete(owner_s)
		if aerr == .Permission_Denied {
			delete(tier_s)
			continue
		}
		if aerr != .None {
			delete(tier_s)
			record_summaries_destroy(out[:], allocator)
			return nil, aerr
		}

		fam_s := kv.bc1_col_string(stmt, 2, context.allocator)
		lc_s := kv.bc1_col_string(stmt, 3, context.allocator)
		f, _ := family_parse(fam_s)
		l, _ := lifecycle_parse(lc_s)
		at, _ := access_tier_parse(tier_s)
		delete(fam_s); delete(lc_s); delete(tier_s)

		has_br := kv.sqlite3_column_type(stmt, 7) != 5
		br := kv.bc1_col_string(stmt, 7, allocator) if has_br else ""

		append(&out, Record_Summary{
			key           = Record_Key{domain_id = strings.clone(domain_id, allocator), local_id = kv.bc1_col_string(stmt, 0, allocator)},
			revision_id   = kv.bc1_col_string(stmt, 1, allocator),
			family        = f,
			lifecycle     = l,
			access_tier   = at,
			title         = kv.bc1_col_string(stmt, 6, allocator),
			branch_id     = br,
			has_branch_id = has_br,
		})
	}
	return out[:], .None
}

// Exact positional UTF-8 / binary byte slice read via BC0 OVERLAPPED ReadFile (never loads full SQLite BLOB!)
source_read :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	ref: Record_Ref,
	offset: u64,
	length: u64,
	require_utf8 := false,
	verify_full := true,
	allocator := context.allocator,
) -> ([]u8, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)

	if aerr := authorize_read_for_key(s, actor, ref.key, ref.revision_id); aerr != .None do return nil, aerr
	phys := physical_id(ref.key, context.allocator)
	defer delete(phys)

	fmt_id, sch_id, cid, blen, mode, pack_id, pack_off, bao_id, bao_off, _, sha_dig, b3_root, inline_b, lerr := load_rev_payload_locator(s, phys, ref.revision_id, context.allocator)
	defer { delete(fmt_id); delete(sch_id); delete(cid); if inline_b != nil do delete(inline_b) }
	if lerr != .None do return nil, lerr

	if require_utf8 && fmt_id != "text/utf-8" do return nil, .Not_Utf8_Text
	if offset > blen || offset + length > blen do return nil, .Range_Out_Of_Bounds

	if require_utf8 && (mode == .Inline || (verify_full && mode == .BC0_Raw)) {
		full, ferr := load_full_payload_verified(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, context.allocator)
		if ferr != .None do return nil, ferr
		defer delete(full)
		if !utf8_is_boundary_in_slice(full, offset) || !utf8_is_boundary_in_slice(full, offset + length) {
			return nil, .Invalid_Utf8_Boundary
		}
		out := make([]u8, int(length), allocator)
		if length > 0 do copy(out, full[int(offset) : int(offset + length)])
		if !utf8.valid_string(string(out)) {
			delete(out, allocator)
			return nil, .Invalid_Stored_Utf8
		}
		return out, .None
	}

	if require_utf8 {
		ok_s, err_s := check_bc0_utf8_boundary(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, offset)
		if err_s != .None || !ok_s do return nil, .Invalid_Utf8_Boundary
		ok_e, err_e := check_bc0_utf8_boundary(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, offset + length)
		if err_e != .None || !ok_e do return nil, .Invalid_Utf8_Boundary
	}

	slice, sl_err := read_bc0_slice(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, offset, length, verify_full, allocator)
	if sl_err != .None do return nil, sl_err
	if require_utf8 && !utf8.valid_string(string(slice)) {
		delete(slice, allocator)
		return nil, .Invalid_Stored_Utf8
	}
	return slice, .None
}

evidence_read :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	target: Record_Ref,
	binding_id: string,
	verify_full := true,
	allocator := context.allocator,
) -> ([]u8, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	if aerr := authorize_read_for_key(s, actor, target.key, target.revision_id); aerr != .None do return nil, aerr

	phys := physical_id(target.key, context.allocator)
	defer delete(phys)
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT source_resource_id, source_revision_id, byte_start, byte_end, coordinate_kind FROM source_binding WHERE binding_id=?1 AND target_resource_id=?2 AND target_revision_id=?3;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	kv.bc1_bind_text(stmt, 1, binding_id)
	kv.bc1_bind_text(stmt, 2, phys)
	kv.bc1_bind_text(stmt, 3, target.revision_id)
	if kv.sqlite3_step(stmt) != kv.SQLITE_ROW {
		kv.sqlite3_finalize(stmt)
		return nil, .Typed_Record_Not_Found
	}
	sp := kv.bc1_col_string(stmt, 0, context.allocator)
	srev := kv.bc1_col_string(stmt, 1, context.allocator)
	b_start := u64(max(0, i64(kv.sqlite3_column_int64(stmt, 2))))
	b_end := u64(max(0, i64(kv.sqlite3_column_int64(stmt, 3))))
	ck_s := kv.bc1_col_string(stmt, 4, context.allocator)
	kv.sqlite3_finalize(stmt)
	defer { delete(sp); delete(srev); delete(ck_s) }

	sk, ok_sk := split_physical(sp, context.allocator)
	if !ok_sk do return nil, .Typed_Record_Integrity
	defer record_key_destroy(&sk)
	if aerr := authorize_read_for_key(s, actor, sk, srev); aerr != .None do return nil, aerr

	fmt_id, sch_id, cid, blen, mode, pack_id, pack_off, bao_id, bao_off, _, sha_dig, b3_root, inline_b, lerr := load_rev_payload_locator(s, sp, srev, context.allocator)
	defer { delete(fmt_id); delete(sch_id); delete(cid); if inline_b != nil do delete(inline_b) }
	if lerr != .None do return nil, lerr

	if b_end < b_start || b_end > blen do return nil, .Range_Out_Of_Bounds
	is_utf8 := (ck_s == "utf8_bytes")
	if is_utf8 && fmt_id != "text/utf-8" do return nil, .Not_Utf8_Text
	return read_bc0_slice(s, mode, pack_id, pack_off, bao_id, bao_off, blen, sha_dig, b3_root, inline_b, b_start, b_end - b_start, verify_full, allocator)
}

// Atomic UTF-8 byte-interval replace/append against expected_current_revision_id
document_patch :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	key: Record_Key,
	expected_rev: string,
	new_rev: string,
	byte_start: u64,
	byte_end: u64,
	replacement: []u8,
	commit_id: string,
	idempotency_key: string,
) -> (Commit_Receipt, Memory_Error) {
	cur, rerr := read_record(s, actor, Record_Ref{key = key, revision_id = expected_rev}, context.allocator)
	if rerr != .None do return {}, rerr
	defer stored_record_destroy(&cur)

	if cur.format_id != "text/utf-8" do return {}, .Not_Utf8_Text
	if byte_start > byte_end || byte_end > u64(len(cur.payload)) do return {}, .Range_Out_Of_Bounds
	if !utf8_is_boundary_in_slice(cur.payload, byte_start) || !utf8_is_boundary_in_slice(cur.payload, byte_end) {
		return {}, .Invalid_Utf8_Boundary
	}
	if !utf8.valid_string(string(replacement)) do return {}, .Invalid_Stored_Utf8

	new_len := int(byte_start) + len(replacement) + (len(cur.payload) - int(byte_end))
	patched := make([]u8, new_len, context.allocator)
	defer delete(patched)
	if byte_start > 0 do copy(patched[:int(byte_start)], cur.payload[:int(byte_start)])
	if len(replacement) > 0 do copy(patched[int(byte_start):int(byte_start) + len(replacement)], replacement)
	if int(byte_end) < len(cur.payload) {
		copy(patched[int(byte_start) + len(replacement):], cur.payload[int(byte_end):])
	}

	mut := Record_Mutation{
		key                          = key,
		revision_id                  = new_rev,
		expected_current_revision_id = expected_rev,
		has_expected_current         = true,
		format_id                    = cur.format_id,
		schema_id                    = cur.schema_id,
		payload                      = patched,
		envelope                     = cur.envelope,
	}
	rel := Memory_Relation_Input{
		relation_id   = fmt.aprintf("patch:%s:%s", commit_id, new_rev, allocator = context.allocator),
		relation_kind = "supersedes",
		from          = Record_Ref{key = key, revision_id = new_rev},
		to            = Record_Ref{key = key, revision_id = expected_rev},
		rationale     = "atomic UTF-8 document_patch",
	}
	defer delete(rel.relation_id)

	return publish(s, actor, Typed_Change_Set{
		commit_id       = commit_id,
		idempotency_key = idempotency_key,
		records         = []Record_Mutation{mut},
		relations       = []Memory_Relation_Input{rel},
	})
}

record_history :: proc(s: ^Memory_Store, actor: Request_Actor, key: Record_Key, allocator := context.allocator) -> ([]string, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	phys := physical_id(key, context.allocator)
	defer delete(phys)

	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, "SELECT revision_id FROM typed_record WHERE resource_id=?1 ORDER BY rowid;", -1, &stmt, nil) != kv.SQLITE_OK {
		return nil, .Sqlite_Failure
	}
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)

	revs := make([dynamic]string, 0, 8, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		rv := kv.bc1_col_string(stmt, 0, allocator)
		aerr := authorize_read_for_key(s, actor, key, rv)
		if aerr == .None {
			append(&revs, rv)
		} else {
			delete(rv, allocator)
			if aerr != .Permission_Denied && aerr != .Typed_Record_Not_Found {
				str_slice_destroy(revs[:], allocator)
				return nil, aerr
			}
		}
	}
	if len(revs) == 0 {
		delete(revs)
		return nil, .Typed_Record_Not_Found
	}
	return revs[:], .None
}

revision_compare :: proc(s: ^Memory_Store, actor: Request_Actor, from_ref: Record_Ref, to_ref: Record_Ref, allocator := context.allocator) -> (Revision_Diff, Memory_Error) {
	a, e1 := read_record(s, actor, from_ref, context.allocator)
	if e1 != .None do return {}, e1
	defer stored_record_destroy(&a)
	b, e2 := read_record(s, actor, to_ref, context.allocator)
	if e2 != .None do return {}, e2
	defer stored_record_destroy(&b)

	min_len := min(len(a.payload), len(b.payload))
	cp := 0
	for cp < min_len && a.payload[cp] == b.payload[cp] do cp += 1

	return Revision_Diff{
		from_ref            = Record_Ref{key = Record_Key{strings.clone(from_ref.key.domain_id, allocator), strings.clone(from_ref.key.local_id, allocator)}, revision_id = strings.clone(from_ref.revision_id, allocator)},
		to_ref              = Record_Ref{key = Record_Key{strings.clone(to_ref.key.domain_id, allocator), strings.clone(to_ref.key.local_id, allocator)}, revision_id = strings.clone(to_ref.revision_id, allocator)},
		same_payload        = a.payload_digest == b.payload_digest && len(a.payload) == len(b.payload),
		from_len            = u64(len(a.payload)),
		to_len              = u64(len(b.payload)),
		from_digest         = strings.clone(a.payload_digest, allocator),
		to_digest           = strings.clone(b.payload_digest, allocator),
		from_lifecycle      = a.envelope.lifecycle,
		to_lifecycle        = b.envelope.lifecycle,
		common_prefix_bytes = cp,
	}, .None
}

legacy_target :: proc(s: ^Memory_Store, actor: Request_Actor, source_system: string, source_key: string, allocator := context.allocator) -> (Record_Key, bool, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, false, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)

	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, "SELECT resource_id FROM legacy_identity WHERE source_system=?1 AND source_key=?2;", -1, &stmt, nil) != kv.SQLITE_OK {
		return {}, false, .Sqlite_Failure
	}
	kv.bc1_bind_text(stmt, 1, source_system)
	kv.bc1_bind_text(stmt, 2, source_key)
	rc := kv.sqlite3_step(stmt)
	if rc != kv.SQLITE_ROW {
		kv.sqlite3_finalize(stmt)
		return {}, false, .None
	}
	phys := kv.bc1_col_string(stmt, 0, context.allocator)
	kv.sqlite3_finalize(stmt)
	defer delete(phys)

	rk, ok := split_physical(phys, allocator)
	if !ok do return {}, false, .Typed_Record_Integrity
	cur_rev, ok_cur := get_current_rev_locked(s, rk, context.allocator)
	if !ok_cur {
		record_key_destroy(&rk, allocator)
		return {}, false, .Typed_Record_Not_Found
	}
	defer delete(cur_rev)
	if aerr := authorize_read_for_key(s, actor, rk, cur_rev); aerr != .None {
		record_key_destroy(&rk, allocator)
		return {}, false, aerr
	}
	return rk, true, .None
}

relations_from_record :: proc(s: ^Memory_Store, actor: Request_Actor, from: Record_Ref, allocator := context.allocator) -> ([]Stored_Memory_Relation, Memory_Error) {
	return load_memory_relations(s, actor, from, true, allocator)
}

relations_to_record :: proc(s: ^Memory_Store, actor: Request_Actor, to: Record_Ref, allocator := context.allocator) -> ([]Stored_Memory_Relation, Memory_Error) {
	return load_memory_relations(s, actor, to, false, allocator)
}

@(private)
load_memory_relations :: proc(s: ^Memory_Store, actor: Request_Actor, ref: Record_Ref, forward: bool, allocator := context.allocator) -> ([]Stored_Memory_Relation, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	if aerr := authorize_read_for_key(s, actor, ref.key, ref.revision_id); aerr != .None do return nil, aerr

	phys := physical_id(ref.key, context.allocator)
	defer delete(phys)
	sql: cstring = "SELECT relation_id, relation_kind, from_resource_id, from_revision_id, to_resource_id, to_revision_id, rationale, created_commit_id FROM memory_relation WHERE from_resource_id=?1 AND from_revision_id=?2 ORDER BY relation_id;" if forward else "SELECT relation_id, relation_kind, from_resource_id, from_revision_id, to_resource_id, to_revision_id, rationale, created_commit_id FROM memory_relation WHERE to_resource_id=?1 AND to_revision_id=?2 ORDER BY relation_id;"
	stmt: ^kv.SQLite3_Stmt
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, ref.revision_id)

	out := make([dynamic]Stored_Memory_Relation, 0, 8, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		fp := kv.bc1_col_string(stmt, 2, context.allocator)
		tp := kv.bc1_col_string(stmt, 4, context.allocator)
		fk, ok_f := split_physical(fp, allocator)
		tk, ok_t := split_physical(tp, allocator)
		delete(fp); delete(tp)
		if !ok_f || !ok_t {
			if ok_f do record_key_destroy(&fk, allocator)
			if ok_t do record_key_destroy(&tk, allocator)
			continue
		}
		frev := kv.bc1_col_string(stmt, 3, allocator)
		trev := kv.bc1_col_string(stmt, 5, allocator)
		other_k := tk if forward else fk
		other_r := trev if forward else frev
		if authorize_read_for_key(s, actor, other_k, other_r) != .None {
			record_key_destroy(&fk, allocator); record_key_destroy(&tk, allocator)
			delete(frev, allocator); delete(trev, allocator)
			continue
		}
		append(&out, Stored_Memory_Relation{
			relation_id       = kv.bc1_col_string(stmt, 0, allocator),
			relation_kind     = kv.bc1_col_string(stmt, 1, allocator),
			from              = Record_Ref{key = fk, revision_id = frev},
			to                = Record_Ref{key = tk, revision_id = trev},
			rationale         = kv.bc1_col_string(stmt, 6, allocator),
			created_commit_id = kv.bc1_col_string(stmt, 7, allocator),
		})
	}
	return out[:], .None
}

stored_relations_destroy :: proc(rels: []Stored_Memory_Relation, allocator := context.allocator) {
	if rels == nil do return
	for &r in rels {
		delete(r.relation_id, allocator)
		delete(r.relation_kind, allocator)
		record_ref_destroy(&r.from, allocator)
		record_ref_destroy(&r.to, allocator)
		delete(r.rationale, allocator)
		delete(r.created_commit_id, allocator)
	}
	delete(rels, allocator)
}

authority_history :: proc(s: ^Memory_Store, actor: Request_Actor, ref: Record_Ref, allocator := context.allocator) -> ([]Authority_Event, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	if aerr := authorize_read_for_key(s, actor, ref.key, ref.revision_id); aerr != .None do return nil, aerr

	phys := physical_id(ref.key, context.allocator)
	defer delete(phys)
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT event_id, revision_id, prior_state, next_state, actor_principal_id, evidence_resource_id, evidence_revision_id, rationale, created_commit_id FROM authority_history WHERE resource_id=?1 AND revision_id=?2 ORDER BY created_commit_id;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, phys)
	kv.bc1_bind_text(stmt, 2, ref.revision_id)

	out := make([dynamic]Authority_Event, 0, 4, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		has_ps := kv.sqlite3_column_type(stmt, 2) != 5
		has_ev := kv.sqlite3_column_type(stmt, 5) != 5 && kv.sqlite3_column_type(stmt, 6) != 5
		ev_ref: Record_Ref
		if has_ev {
			ep := kv.bc1_col_string(stmt, 5, context.allocator)
			ek, ok_ek := split_physical(ep, allocator)
			delete(ep)
			if ok_ek {
				ev_ref = Record_Ref{key = ek, revision_id = kv.bc1_col_string(stmt, 6, allocator)}
			} else {
				has_ev = false
			}
		}
		append(&out, Authority_Event{
			event_id           = kv.bc1_col_string(stmt, 0, allocator),
			revision_id        = kv.bc1_col_string(stmt, 1, allocator),
			prior_state        = kv.bc1_col_string(stmt, 2, allocator) if has_ps else "",
			has_prior_state    = has_ps,
			next_state         = kv.bc1_col_string(stmt, 3, allocator),
			actor_principal_id = kv.bc1_col_string(stmt, 4, allocator),
			evidence           = ev_ref,
			has_evidence       = has_ev,
			rationale          = kv.bc1_col_string(stmt, 7, allocator),
			created_commit_id  = kv.bc1_col_string(stmt, 8, allocator),
		})
	}
	return out[:], .None
}

inspect_record :: proc(s: ^Memory_Store, actor: Request_Actor, ref: Record_Ref, allocator := context.allocator) -> (Record_Inspection, Memory_Error) {
	rec, err := read_record(s, actor, ref, allocator)
	if err != .None do return {}, err
	defer stored_record_destroy(&rec, allocator)

	cur_rev := ""
	{
		sync.rw_mutex_shared_guard(&s.rw_lock)
		cr, ok := get_current_rev_locked(s, ref.key, allocator)
		if !ok do return {}, .Typed_Record_Not_Found
		cur_rev = cr
	}
	ah, _ := authority_history(s, actor, ref, allocator)
	rels, _ := relations_from_record(s, actor, ref, context.allocator)
	rel_cnt := len(rels)
	stored_relations_destroy(rels)

	tcs := rec.temporal_coordinates
	rec.temporal_coordinates = nil
	ext_cnt := len(rec.external_references)

	return Record_Inspection{
		key                      = Record_Key{strings.clone(rec.key.domain_id, allocator), strings.clone(rec.key.local_id, allocator)},
		revision_id              = strings.clone(rec.revision_id, allocator),
		current_revision_id      = cur_rev,
		is_current               = (cur_rev == ref.revision_id),
		family                   = rec.envelope.family_data.family,
		record_kind              = strings.clone(rec.envelope.family_data.kind_label, allocator),
		lifecycle                = rec.envelope.lifecycle,
		access_tier              = rec.envelope.access_tier,
		owner_principal_id       = strings.clone(rec.envelope.owner_principal_id, allocator),
		branch_id                = strings.clone(rec.envelope.branch_id, allocator) if rec.envelope.has_branch_id else "",
		has_branch_id            = rec.envelope.has_branch_id,
		title                    = strings.clone(rec.envelope.title, allocator),
		payload_digest           = strings.clone(rec.payload_digest, allocator),
		payload_length           = u64(len(rec.payload)),
		created_commit_id        = strings.clone(rec.created_commit_id, allocator),
		created_unix_ms          = rec.created_unix_ms,
		temporal_coordinates     = tcs,
		authority_history        = ah,
		outgoing_relation_count  = rel_cnt,
		external_reference_count = ext_cnt,
	}, .None
}

memory_counts :: proc(s: ^Memory_Store) -> (Database_Counts, Memory_Error) {
	if s == nil || s.db == nil do return {}, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	r_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM resource;")
	rv_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM revision;")
	p_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM payload;")
	rel_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM relation;")
	c_cnt, _ := db_query_i64(s.db, "SELECT count(*) FROM commit_log;")
	return Database_Counts{
		resources = u64(max(0, r_cnt)),
		revisions = u64(max(0, rv_cnt)),
		payloads  = u64(max(0, p_cnt)),
		relations = u64(max(0, rel_cnt)),
		commits   = u64(max(0, c_cnt)),
	}, .None
}

memory_integrity_check :: proc(s: ^Memory_Store) -> (Integrity_Report, Memory_Error) {
	if s == nil || s.db == nil do return {}, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)

	msg, ok_m := db_query_str(s.db, "PRAGMA integrity_check;", context.allocator)
	defer if ok_m do delete(msg)

	fk_cnt := 0
	{
		st: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(s.db, "PRAGMA foreign_key_check;", -1, &st, nil) == kv.SQLITE_OK {
			for kv.sqlite3_step(st) == kv.SQLITE_ROW do fk_cnt += 1
			kv.sqlite3_finalize(st)
		}
	}

	head_bad, _ := db_query_i64(s.db, "SELECT count(*) FROM resource r LEFT JOIN revision v ON v.resource_id=r.resource_id AND v.revision_id=r.current_revision_id WHERE v.revision_id IS NULL;")
	ver, _ := db_query_i64(s.db, "PRAGMA user_version;")

	// Verify every payload row against inline or BC0 bytes
	pay_bad := 0
	{
		st: ^kv.SQLite3_Stmt
		sql: cstring = "SELECT digest, blake3_root, byte_length, storage_mode, bc0_pack_id, bc0_offset, bc0_bao_id, bc0_bao_offset, bytes FROM payload ORDER BY payload_id;"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &st, nil) == kv.SQLITE_OK {
			for kv.sqlite3_step(st) == kv.SQLITE_ROW {
				sha, ok_s := kv.bc1_col_blob_32(st, 0)
				b3, ok_b := kv.bc1_col_blob_32(st, 1)
				blen := u64(max(0, i64(kv.sqlite3_column_int64(st, 2))))
				mode := Payload_Storage_Mode(kv.sqlite3_column_int(st, 3))
				pid := u32(kv.sqlite3_column_int64(st, 4))
				poff := u64(kv.sqlite3_column_int64(st, 5))
				bid := u32(kv.sqlite3_column_int64(st, 6))
				boff := u64(kv.sqlite3_column_int64(st, 7))
				var_b: []u8 = nil
				if mode == .Inline {
					nb := int(kv.sqlite3_column_bytes(st, 8))
					ptr := kv.sqlite3_column_blob(st, 8)
					var_b = make([]u8, nb, context.allocator)
					if nb > 0 && ptr != nil do copy(var_b, ([^]u8)(ptr)[:nb])
				}
				if !ok_s || !ok_b {
					pay_bad += 1
				} else {
					loaded, lerr := load_full_payload_verified(s, mode, pid, poff, bid, boff, blen, sha, b3, var_b, context.allocator)
					if lerr != .None {
						pay_bad += 1
					} else {
						delete(loaded)
					}
				}
				if var_b != nil do delete(var_b)
			}
			kv.sqlite3_finalize(st)
		}
	}

	return Integrity_Report{
		sqlite_ok                 = ok_m && msg == "ok",
		foreign_key_violations    = fk_cnt,
		payload_digest_mismatches = pay_bad,
		invalid_resource_heads    = int(max(0, head_bad)),
		schema_version            = ver,
	}, .None
}

// ── Derived Representation Generation Pointers (No Vector BLOBs in SQLite) ─────

representation_register_generation :: proc(s: ^Memory_Store, actor: Request_Actor, gen: Representation_Generation) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	if !valid_id(gen.generation_id) || !valid_id(gen.producer_id) || !valid_id(gen.created_commit_id) do return .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, gen.domain_id); err != .None do return err

	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	idem := fmt.aprintf("rep:%s", gen.generation_id, allocator = context.allocator)
	defer delete(idem)
	if err := ensure_commit_log_aux(s, gen.created_commit_id, idem, transmute([]u8)gen.generation_id); err != .None do return err

	kind_str := "lexical_context"
	switch gen.representation_kind {
	case .Lexical_Context:   kind_str = "lexical_context"
	case .Numerical_TQ4:     kind_str = "numerical_tq4"
	case .Structural_Region: kind_str = "structural_region"
	case .Graph_Projection:  kind_str = "graph_projection"
	}
	st_str := "active"
	switch gen.status {
	case .Active:  st_str = "active"
	case .Stale:   st_str = "stale"
	case .Retired: st_str = "retired"
	case .Failed:  st_str = "failed"
	}

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT OR REPLACE INTO representation_generation(generation_id, domain_id, producer_id, representation_kind, configuration_digest, model_identity_json, status, source_count, entry_count, byte_size, failure_reason, created_commit_id, last_verified_unix_ms) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)
	kv.bc1_bind_text(ins, 1, gen.generation_id)
	kv.bc1_bind_text(ins, 2, gen.domain_id)
	kv.bc1_bind_text(ins, 3, gen.producer_id)
	kv.bc1_bind_text(ins, 4, kind_str)
	kv.bc1_bind_text(ins, 5, gen.configuration_digest)
	kv.bc1_bind_text(ins, 6, gen.model_identity_json)
	kv.bc1_bind_text(ins, 7, st_str)
	kv.sqlite3_bind_int64(ins, 8, c.int64_t(gen.source_count))
	kv.sqlite3_bind_int64(ins, 9, c.int64_t(gen.entry_count))
	kv.sqlite3_bind_int64(ins, 10, c.int64_t(gen.byte_size))
	if gen.has_failure_reason do kv.bc1_bind_text(ins, 11, gen.failure_reason)
	else do kv.sqlite3_bind_null(ins, 11)
	kv.bc1_bind_text(ins, 12, gen.created_commit_id)
	kv.sqlite3_bind_int64(ins, 13, c.int64_t(gen.last_verified_unix_ms))
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return .Sqlite_Failure
	tx_ok = true
	return .None
}

// ── Living Mind Storage Layer (DatabaseMindExt + Flat Reverse_Dep_Index) ─────

can_actor_write :: proc(s: ^Memory_Store, actor: Request_Actor, domain_id: string) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	wr := [4]Member_Role{.Owner, .Custodian, .Editor, .Agent}
	if _, err := require_role(s, actor.principal_id, domain_id, wr[:]); err != .None do return err
	return require_scope(s, actor.principal_id, domain_id, "write")
}

@(private)
authorize_artifact_visibility :: proc "contextless" (role: Member_Role, actor: Request_Actor, tier: Access_Tier, owner: string) -> bool {
	switch tier {
	case .Domain_Shared: return true
	case .Private:       return owner == actor.principal_id
	case .Sealed:        return role == .Custodian
	}
	return false
}

register_dependency_edges :: proc(s: ^Memory_Store, actor: Request_Actor, edges: []Dependency_Edge_Record) -> Memory_Error {
	if len(edges) == 0 do return .None
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, actor.domain_id); err != .None do return err

	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	for e in edges {
		if e.domain_id != actor.domain_id || e.dependent_key.domain_id != actor.domain_id do return .Permission_Denied
		if e.has_target_key && e.target_key.domain_id != actor.domain_id do return .Permission_Denied

		idem := fmt.aprintf("dep:%s", e.edge_id, allocator = context.allocator)
		err_cl := ensure_commit_log_aux(s, e.created_commit_id, idem, transmute([]u8)e.edge_id)
		delete(idem)
		if err_cl != .None do return err_cl

		dp := physical_id(e.dependent_key, context.allocator)
		tp := physical_id(e.target_key, context.allocator) if e.has_target_key else ""
		defer { delete(dp); if len(tp) > 0 do delete(tp) }

		stmt: ^kv.SQLite3_Stmt
		sql: cstring = "INSERT OR REPLACE INTO dependency_edge(edge_id, domain_id, dependent_kind, dependent_resource_id, dependent_revision_id, dep_role, pin_mode, target_resource_id, target_revision_id, target_domain_scope, target_family, negative_predicate, expected_absence_count, policy_version, active, created_commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16);"
		if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
		kv.bc1_bind_text(stmt, 1, e.edge_id)
		kv.bc1_bind_text(stmt, 2, e.domain_id)
		kv.bc1_bind_text(stmt, 3, e.dependent_kind)
		kv.bc1_bind_text(stmt, 4, dp)
		kv.bc1_bind_text(stmt, 5, e.dependent_revision_id)
		kv.bc1_bind_text(stmt, 6, dep_role_str(e.dep_role))
		kv.bc1_bind_text(stmt, 7, pin_mode_str(e.pin_mode))
		if e.has_target_key do kv.bc1_bind_text(stmt, 8, tp)
		else do kv.sqlite3_bind_null(stmt, 8)
		if e.has_target_revision_id do kv.bc1_bind_text(stmt, 9, e.target_revision_id)
		else do kv.sqlite3_bind_null(stmt, 9)
		if e.has_target_domain_scope do kv.bc1_bind_text(stmt, 10, e.target_domain_scope)
		else do kv.sqlite3_bind_null(stmt, 10)
		if e.has_target_family do kv.bc1_bind_text(stmt, 11, family_str(e.target_family))
		else do kv.sqlite3_bind_null(stmt, 11)
		if e.has_negative_predicate do kv.bc1_bind_text(stmt, 12, e.negative_predicate)
		else do kv.sqlite3_bind_null(stmt, 12)
		if e.has_expected_absence do kv.sqlite3_bind_int64(stmt, 13, c.int64_t(e.expected_absence_count))
		else do kv.sqlite3_bind_null(stmt, 13)
		kv.sqlite3_bind_int64(stmt, 14, c.int64_t(e.policy_version))
		kv.sqlite3_bind_int(stmt, 15, 1 if e.active else 0)
		kv.bc1_bind_text(stmt, 16, e.created_commit_id)
		rc := kv.sqlite3_step(stmt)
		kv.sqlite3_finalize(stmt)
		if rc != kv.SQLITE_DONE do return .Sqlite_Failure
	}

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return .Sqlite_Failure
	tx_ok = true

	// Update flat in-memory reverse dependency adjacency transactionally
	for e in edges {
		rev_adj_add_edge(&s.rev_adj, e)
	}
	return .None
}

deactivate_dependency_edges_for_dependent :: proc(s: ^Memory_Store, actor: Request_Actor, dep_ref: Record_Ref) -> (int, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return 0, .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, dep_ref.key.domain_id); err != .None do return 0, err

	dp := physical_id(dep_ref.key, context.allocator)
	defer delete(dp)
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "UPDATE dependency_edge SET active=0 WHERE domain_id=?1 AND dependent_resource_id=?2 AND dependent_revision_id=?3;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return 0, .Sqlite_Failure
	kv.bc1_bind_text(stmt, 1, dep_ref.key.domain_id)
	kv.bc1_bind_text(stmt, 2, dp)
	kv.bc1_bind_text(stmt, 3, dep_ref.revision_id)
	rc := kv.sqlite3_step(stmt)
	chg := int(kv.sqlite3_changes(s.db))
	kv.sqlite3_finalize(stmt)
	if rc != kv.SQLITE_DONE do return 0, .Sqlite_Failure

	// Deactivate in flat Reverse_Dep_Index
	dp_key := fmt.aprintf("%s|%s|%s", dep_ref.key.domain_id, dp, dep_ref.revision_id, allocator = context.allocator)
	defer delete(dp_key)
	if arr, ok := s.rev_adj.by_dep_phys[dp_key]; ok {
		for eidx in arr {
			s.rev_adj.edges[eidx].active = false
		}
	}
	return chg, .None
}

@(private)
cached_edge_to_record :: proc(e: Cached_Dep_Edge, allocator := context.allocator) -> Dependency_Edge_Record {
	return Dependency_Edge_Record{
		edge_id                 = strings.clone(e.edge_id, allocator),
		domain_id               = strings.clone(e.domain_id, allocator),
		dependent_kind          = strings.clone(e.dependent_kind, allocator),
		dependent_key           = Record_Key{strings.clone(e.dependent_domain, allocator), strings.clone(e.dependent_local, allocator)},
		dependent_revision_id   = strings.clone(e.dependent_revision_id, allocator),
		dep_role                = e.dep_role,
		pin_mode                = e.pin_mode,
		target_key              = Record_Key{strings.clone(e.target_domain, allocator), strings.clone(e.target_local, allocator)} if e.has_target_key else Record_Key{},
		has_target_key          = e.has_target_key,
		target_revision_id      = strings.clone(e.target_revision_id, allocator) if e.has_target_revision_id else "",
		has_target_revision_id  = e.has_target_revision_id,
		target_domain_scope     = strings.clone(e.target_domain_scope, allocator) if e.has_target_domain_scope else "",
		has_target_domain_scope = e.has_target_domain_scope,
		target_family           = e.target_family,
		has_target_family       = e.has_target_family,
		negative_predicate      = strings.clone(e.negative_predicate, allocator) if e.has_negative_predicate else "",
		has_negative_predicate  = e.has_negative_predicate,
		expected_absence_count  = e.expected_absence_count,
		has_expected_absence    = e.has_expected_absence,
		policy_version          = e.policy_version,
		active                  = e.active,
		created_commit_id       = strings.clone(e.created_commit_id, allocator),
	}
}

dep_edges_destroy :: proc(edges: []Dependency_Edge_Record, allocator := context.allocator) {
	if edges == nil do return
	for &e in edges {
		delete(e.edge_id, allocator)
		delete(e.domain_id, allocator)
		delete(e.dependent_kind, allocator)
		record_key_destroy(&e.dependent_key, allocator)
		delete(e.dependent_revision_id, allocator)
		record_key_destroy(&e.target_key, allocator)
		delete(e.target_revision_id, allocator)
		delete(e.target_domain_scope, allocator)
		delete(e.negative_predicate, allocator)
		delete(e.created_commit_id, allocator)
	}
	delete(edges, allocator)
}

@(private)
edge_visible_to_actor :: proc(s: ^Memory_Store, actor: Request_Actor, e: Cached_Dep_Edge) -> bool {
	if authorize_read_for_key(s, actor, Record_Key{e.dependent_domain, e.dependent_local}, e.dependent_revision_id) != .None {
		return false
	}
	if e.has_target_key {
		trev := e.target_revision_id
		alloc_rev := false
		if !e.has_target_revision_id {
			if cr, ok := get_current_rev_locked(s, Record_Key{e.target_domain, e.target_local}, context.allocator); ok {
				trev = cr
				alloc_rev = true
			}
		}
		if len(trev) > 0 {
			ok := authorize_read_for_key(s, actor, Record_Key{e.target_domain, e.target_local}, trev) == .None
			if alloc_rev do delete(trev)
			if !ok do return false
		}
	}
	return true
}

list_reverse_dependents :: proc(s: ^Memory_Store, actor: Request_Actor, target: Record_Key, allocator := context.allocator) -> ([]Dependency_Edge_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	if _, err := require_role(s, actor.principal_id, target.domain_id, rr[:]); err != .None do return nil, err
	if serr := require_scope(s, actor.principal_id, target.domain_id, "read"); serr != .None do return nil, serr

	tp := physical_id(target, context.allocator)
	tk_key := fmt.aprintf("%s|%s", target.domain_id, tp, allocator = context.allocator)
	defer { delete(tp); delete(tk_key) }

	out := make([dynamic]Dependency_Edge_Record, 0, 8, allocator)
	if idxs, ok := s.rev_adj.by_target_phys[tk_key]; ok {
		for eidx in idxs {
			ce := s.rev_adj.edges[eidx]
			if !ce.active do continue
			if !edge_visible_to_actor(s, actor, ce) do continue
			append(&out, cached_edge_to_record(ce, allocator))
		}
	}
	return out[:], .None
}

list_negative_dependencies_for_scope :: proc(s: ^Memory_Store, actor: Request_Actor, domain_id: string, scope_tag: string, allocator := context.allocator) -> ([]Dependency_Edge_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	if _, err := require_role(s, actor.principal_id, domain_id, rr[:]); err != .None do return nil, err
	if serr := require_scope(s, actor.principal_id, domain_id, "read"); serr != .None do return nil, serr

	sc_key := fmt.aprintf("%s|%s", domain_id, scope_tag, allocator = context.allocator)
	defer delete(sc_key)
	out := make([dynamic]Dependency_Edge_Record, 0, 4, allocator)
	if idxs, ok := s.rev_adj.neg_by_scope[sc_key]; ok {
		for eidx in idxs {
			ce := s.rev_adj.edges[eidx]
			if !ce.active || ce.dep_role != .Negative_Absence do continue
			if !edge_visible_to_actor(s, actor, ce) do continue
			append(&out, cached_edge_to_record(ce, allocator))
		}
	}
	return out[:], .None
}

list_dependencies_of :: proc(s: ^Memory_Store, actor: Request_Actor, dep_ref: Record_Ref, allocator := context.allocator) -> ([]Dependency_Edge_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	if _, err := require_role(s, actor.principal_id, dep_ref.key.domain_id, rr[:]); err != .None do return nil, err
	if serr := require_scope(s, actor.principal_id, dep_ref.key.domain_id, "read"); serr != .None do return nil, serr

	dp := physical_id(dep_ref.key, context.allocator)
	dp_key := fmt.aprintf("%s|%s|%s", dep_ref.key.domain_id, dp, dep_ref.revision_id, allocator = context.allocator)
	defer { delete(dp); delete(dp_key) }

	out := make([dynamic]Dependency_Edge_Record, 0, 8, allocator)
	if idxs, ok := s.rev_adj.by_dep_phys[dp_key]; ok {
		for eidx in idxs {
			ce := s.rev_adj.edges[eidx]
			if !ce.active do continue
			if !edge_visible_to_actor(s, actor, ce) do continue
			append(&out, cached_edge_to_record(ce, allocator))
		}
	}
	return out[:], .None
}

upsert_maintained_artifacts_batch :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	recs: []Maintained_Artifact_Record,
) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	if len(recs) == 0 do return .None
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, recs[0].domain_id); err != .None do return err

	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	if err := ensure_commit_log_aux(s, recs[0].commit_id, recs[0].commit_id, transmute([]u8)string("batch")); err != .None do return err

	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT OR REPLACE INTO maintained_artifact_state(artifact_key, domain_id, resource_id, revision_id, artifact_kind, maintenance_state, evidential_state, stale_reason, input_digest, access_tier, owner_principal_id, branch_id, holder_id, disclosure_ordinal, updated_unix_ms, commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)

	now := now_unix_ms()
	for rec in recs {
		rp := physical_id(rec.key, context.allocator)
		kv.sqlite3_reset(ins)
		kv.sqlite3_clear_bindings(ins)
		kv.bc1_bind_text(ins, 1, rec.artifact_key)
		kv.bc1_bind_text(ins, 2, rec.domain_id)
		kv.bc1_bind_text(ins, 3, rp)
		kv.bc1_bind_text(ins, 4, rec.revision_id)
		kv.bc1_bind_text(ins, 5, rec.artifact_kind)
		kv.bc1_bind_text(ins, 6, maintenance_state_str(rec.maintenance_state))
		if rec.has_evidential_state do kv.bc1_bind_text(ins, 7, evidential_state_str(rec.evidential_state))
		else do kv.sqlite3_bind_null(ins, 7)
		if rec.has_stale_reason do kv.bc1_bind_text(ins, 8, rec.stale_reason)
		else do kv.sqlite3_bind_null(ins, 8)
		kv.bc1_bind_text(ins, 9, rec.input_digest)
		kv.bc1_bind_text(ins, 10, access_tier_str(rec.access_tier))
		kv.bc1_bind_text(ins, 11, rec.owner_principal_id)
		if rec.has_branch_id do kv.bc1_bind_text(ins, 12, rec.branch_id)
		else do kv.sqlite3_bind_null(ins, 12)
		if rec.has_holder_id do kv.bc1_bind_text(ins, 13, rec.holder_id)
		else do kv.sqlite3_bind_null(ins, 13)
		if rec.has_disclosure_ord do kv.sqlite3_bind_int64(ins, 14, c.int64_t(rec.disclosure_ordinal))
		else do kv.sqlite3_bind_null(ins, 14)
		kv.sqlite3_bind_int64(ins, 15, c.int64_t(max(rec.updated_unix_ms, now)))
		kv.bc1_bind_text(ins, 16, recs[0].commit_id)
		rc := kv.sqlite3_step(ins)
		delete(rp)
		if rc != kv.SQLITE_DONE do return .Sqlite_Failure
	}

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return .Sqlite_Failure
	tx_ok = true
	return .None
}

resource_head_rev :: proc(s: ^Memory_Store, key: Record_Key, allocator := context.allocator) -> (string, bool) {
	if s == nil || s.db == nil do return "", false
	sync.rw_mutex_shared_guard(&s.rw_lock)
	return get_current_rev_locked(s, key, allocator)
}

upsert_maintained_artifact_cas :: proc(
	s: ^Memory_Store,
	actor: Request_Actor,
	rec: Maintained_Artifact_Record,
	has_expected_prior: bool = false,
	expected_prior_digest: string = "",
) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, rec.domain_id); err != .None do return err

	if kv.bc1_exec_sql(s.db, "BEGIN IMMEDIATE;") != .None do return .Sqlite_Failure
	tx_ok := false
	defer if !tx_ok do _ = kv.bc1_exec_sql(s.db, "ROLLBACK;")

	if has_expected_prior {
		cs: ^kv.SQLite3_Stmt
		if kv.sqlite3_prepare_v2(s.db, "SELECT input_digest FROM maintained_artifact_state WHERE artifact_key=?1;", -1, &cs, nil) != kv.SQLITE_OK do return .Sqlite_Failure
		kv.bc1_bind_text(cs, 1, rec.artifact_key)
		cur_d := ""
		found := false
		if kv.sqlite3_step(cs) == kv.SQLITE_ROW {
			cur_d = kv.bc1_col_string(cs, 0, context.allocator)
			found = true
		}
		kv.sqlite3_finalize(cs)
		defer if found do delete(cur_d)
		if !found || cur_d != expected_prior_digest do return .Invalid_Input
	}

	idem := fmt.aprintf("maint:%s:%s", rec.artifact_key, rec.revision_id, allocator = context.allocator)
	defer delete(idem)
	if err := ensure_commit_log_aux(s, rec.commit_id, idem, transmute([]u8)rec.input_digest); err != .None do return err

	rp := physical_id(rec.key, context.allocator)
	defer delete(rp)
	ins: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT OR REPLACE INTO maintained_artifact_state(artifact_key, domain_id, resource_id, revision_id, artifact_kind, maintenance_state, evidential_state, stale_reason, input_digest, access_tier, owner_principal_id, branch_id, holder_id, disclosure_ordinal, updated_unix_ms, commit_id) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15,?16);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &ins, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(ins)

	kv.bc1_bind_text(ins, 1, rec.artifact_key)
	kv.bc1_bind_text(ins, 2, rec.domain_id)
	kv.bc1_bind_text(ins, 3, rp)
	kv.bc1_bind_text(ins, 4, rec.revision_id)
	kv.bc1_bind_text(ins, 5, rec.artifact_kind)
	kv.bc1_bind_text(ins, 6, maintenance_state_str(rec.maintenance_state))
	if rec.has_evidential_state do kv.bc1_bind_text(ins, 7, evidential_state_str(rec.evidential_state))
	else do kv.sqlite3_bind_null(ins, 7)
	if rec.has_stale_reason do kv.bc1_bind_text(ins, 8, rec.stale_reason)
	else do kv.sqlite3_bind_null(ins, 8)
	kv.bc1_bind_text(ins, 9, rec.input_digest)
	kv.bc1_bind_text(ins, 10, access_tier_str(rec.access_tier))
	kv.bc1_bind_text(ins, 11, rec.owner_principal_id)
	if rec.has_branch_id do kv.bc1_bind_text(ins, 12, rec.branch_id)
	else do kv.sqlite3_bind_null(ins, 12)
	if rec.has_holder_id do kv.bc1_bind_text(ins, 13, rec.holder_id)
	else do kv.sqlite3_bind_null(ins, 13)
	if rec.has_disclosure_ord do kv.sqlite3_bind_int64(ins, 14, c.int64_t(rec.disclosure_ordinal))
	else do kv.sqlite3_bind_null(ins, 14)
	kv.sqlite3_bind_int64(ins, 15, c.int64_t(max(rec.updated_unix_ms, now_unix_ms())))
	kv.bc1_bind_text(ins, 16, rec.commit_id)
	if kv.sqlite3_step(ins) != kv.SQLITE_DONE do return .Sqlite_Failure

	if kv.bc1_exec_sql(s.db, "COMMIT;") != .None do return .Sqlite_Failure
	tx_ok = true
	return .None
}

@(private)
row_to_maintained :: proc(stmt: ^kv.SQLite3_Stmt, allocator := context.allocator) -> (Maintained_Artifact_Record, bool) {
	dom := kv.bc1_col_string(stmt, 1, allocator)
	rp := kv.bc1_col_string(stmt, 2, context.allocator)
	rk, ok_rk := split_physical(rp, allocator)
	delete(rp)
	if !ok_rk {
		delete(dom, allocator)
		return {}, false
	}
	ms_s := kv.bc1_col_string(stmt, 5, context.allocator)
	ms, _ := maintenance_state_parse(ms_s)
	delete(ms_s)

	has_ev := kv.sqlite3_column_type(stmt, 6) != 5
	ev: Evidential_State
	if has_ev {
		es := kv.bc1_col_string(stmt, 6, context.allocator)
		ev, _ = evidential_state_parse(es)
		delete(es)
	}
	has_sr := kv.sqlite3_column_type(stmt, 7) != 5
	sr := kv.bc1_col_string(stmt, 7, allocator) if has_sr else ""

	at_s := kv.bc1_col_string(stmt, 9, context.allocator)
	at, _ := access_tier_parse(at_s)
	delete(at_s)

	has_br := kv.sqlite3_column_type(stmt, 11) != 5
	br := kv.bc1_col_string(stmt, 11, allocator) if has_br else ""
	has_hd := kv.sqlite3_column_type(stmt, 12) != 5
	hd := kv.bc1_col_string(stmt, 12, allocator) if has_hd else ""
	has_do := kv.sqlite3_column_type(stmt, 13) != 5
	do_v := u64(max(0, i64(kv.sqlite3_column_int64(stmt, 13)))) if has_do else 0

	return Maintained_Artifact_Record{
		artifact_key         = kv.bc1_col_string(stmt, 0, allocator),
		domain_id            = dom,
		key                  = rk,
		revision_id          = kv.bc1_col_string(stmt, 3, allocator),
		artifact_kind        = kv.bc1_col_string(stmt, 4, allocator),
		maintenance_state    = ms,
		evidential_state     = ev,
		has_evidential_state = has_ev,
		stale_reason         = sr,
		has_stale_reason     = has_sr,
		input_digest         = kv.bc1_col_string(stmt, 8, allocator),
		access_tier          = at,
		owner_principal_id   = kv.bc1_col_string(stmt, 10, allocator),
		branch_id            = br,
		has_branch_id        = has_br,
		holder_id            = hd,
		has_holder_id        = has_hd,
		disclosure_ordinal   = do_v,
		has_disclosure_ord   = has_do,
		updated_unix_ms      = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 14)))),
		commit_id            = kv.bc1_col_string(stmt, 15, allocator),
	}, true
}

maintained_artifact_destroy :: proc(m: ^Maintained_Artifact_Record, allocator := context.allocator) {
	delete(m.artifact_key, allocator)
	delete(m.domain_id, allocator)
	record_key_destroy(&m.key, allocator)
	delete(m.revision_id, allocator)
	delete(m.artifact_kind, allocator)
	delete(m.stale_reason, allocator)
	delete(m.input_digest, allocator)
	delete(m.owner_principal_id, allocator)
	delete(m.branch_id, allocator)
	delete(m.holder_id, allocator)
	delete(m.commit_id, allocator)
	m^ = {}
}

read_maintained_artifact :: proc(s: ^Memory_Store, actor: Request_Actor, domain_id: string, artifact_key: string, allocator := context.allocator) -> (Maintained_Artifact_Record, bool, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, false, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	role, rerr := require_role(s, actor.principal_id, domain_id, rr[:])
	if rerr != .None do return {}, false, rerr
	if serr := require_scope(s, actor.principal_id, domain_id, "read"); serr != .None do return {}, false, serr

	stmt := s.stmts.read_maintained
	stmt_reset(stmt)
	defer stmt_reset(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	kv.bc1_bind_text(stmt, 2, artifact_key)
	rc := kv.sqlite3_step(stmt)
	if rc == kv.SQLITE_DONE do return {}, false, .None
	if rc != kv.SQLITE_ROW do return {}, false, .Sqlite_Failure

	rec, ok := row_to_maintained(stmt, allocator)
	if !ok do return {}, false, .Typed_Record_Integrity
	if !authorize_artifact_visibility(role, actor, rec.access_tier, rec.owner_principal_id) {
		maintained_artifact_destroy(&rec, allocator)
		return {}, false, .Permission_Denied
	}
	return rec, true, .None
}

mark_maintained_state :: proc(s: ^Memory_Store, actor: Request_Actor, domain_id: string, artifact_key: string, state: Maintenance_State, has_reason := false, reason := "") -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, domain_id); err != .None do return err

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "UPDATE maintained_artifact_state SET maintenance_state=?1, stale_reason=?2, updated_unix_ms=?3 WHERE domain_id=?4 AND artifact_key=?5;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, maintenance_state_str(state))
	if has_reason do kv.bc1_bind_text(stmt, 2, reason)
	else do kv.sqlite3_bind_null(stmt, 2)
	kv.sqlite3_bind_int64(stmt, 3, c.int64_t(now_unix_ms()))
	kv.bc1_bind_text(stmt, 4, domain_id)
	kv.bc1_bind_text(stmt, 5, artifact_key)
	if kv.sqlite3_step(stmt) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

list_stale_maintained_artifacts :: proc(s: ^Memory_Store, actor: Request_Actor, domain_id: string, allocator := context.allocator) -> ([]Maintained_Artifact_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	role, rerr := require_role(s, actor.principal_id, domain_id, rr[:])
	if rerr != .None do return nil, rerr
	if serr := require_scope(s, actor.principal_id, domain_id, "read"); serr != .None do return nil, serr

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT artifact_key, domain_id, resource_id, revision_id, artifact_kind, maintenance_state, evidential_state, stale_reason, input_digest, access_tier, owner_principal_id, branch_id, holder_id, disclosure_ordinal, updated_unix_ms, commit_id FROM maintained_artifact_state WHERE domain_id=?1 AND maintenance_state IN ('stale','revalidation_required','unavailable') ORDER BY updated_unix_ms DESC, artifact_key ASC;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)

	out := make([dynamic]Maintained_Artifact_Record, 0, 8, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		rec, ok := row_to_maintained(stmt, allocator)
		if !ok do continue
		if authorize_artifact_visibility(role, actor, rec.access_tier, rec.owner_principal_id) {
			append(&out, rec)
		} else {
			maintained_artifact_destroy(&rec, allocator)
		}
	}
	return out[:], .None
}

upsert_maintenance_job :: proc(s: ^Memory_Store, actor: Request_Actor, job: Maintenance_Job_Record) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, job.domain_id); err != .None do return err

	tp := physical_id(job.trigger_key, context.allocator) if job.has_trigger_key else ""
	defer if len(tp) > 0 do delete(tp)

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT OR REPLACE INTO maintenance_job(job_id, domain_id, operation_kind, trigger_resource_id, trigger_revision_id, input_bindings_json, scope_json, status, attempt_count, idempotency_key, watermark_unix_ms, receipt_json, error_detail, created_unix_ms, updated_unix_ms) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14,?15);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, job.job_id)
	kv.bc1_bind_text(stmt, 2, job.domain_id)
	kv.bc1_bind_text(stmt, 3, job.operation_kind)
	if job.has_trigger_key do kv.bc1_bind_text(stmt, 4, tp)
	else do kv.sqlite3_bind_null(stmt, 4)
	if job.has_trigger_revision_id do kv.bc1_bind_text(stmt, 5, job.trigger_revision_id)
	else do kv.sqlite3_bind_null(stmt, 5)
	kv.bc1_bind_text(stmt, 6, job.input_bindings_json)
	kv.bc1_bind_text(stmt, 7, job.scope_json)
	kv.bc1_bind_text(stmt, 8, job_status_str(job.status))
	kv.sqlite3_bind_int64(stmt, 9, c.int64_t(job.attempt_count))
	kv.bc1_bind_text(stmt, 10, job.idempotency_key)
	kv.sqlite3_bind_int64(stmt, 11, c.int64_t(job.watermark_unix_ms))
	if job.has_receipt_json do kv.bc1_bind_text(stmt, 12, job.receipt_json)
	else do kv.sqlite3_bind_null(stmt, 12)
	if job.has_error_detail do kv.bc1_bind_text(stmt, 13, job.error_detail)
	else do kv.sqlite3_bind_null(stmt, 13)
	kv.sqlite3_bind_int64(stmt, 14, c.int64_t(job.created_unix_ms))
	kv.sqlite3_bind_int64(stmt, 15, c.int64_t(job.updated_unix_ms))
	if kv.sqlite3_step(stmt) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

list_maintenance_jobs :: proc(s: ^Memory_Store, actor: Request_Actor, domain_id: string, has_status := false, status: Maintenance_Job_Status = .Pending, allocator := context.allocator) -> ([]Maintenance_Job_Record, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return nil, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	if _, err := require_role(s, actor.principal_id, domain_id, rr[:]); err != .None do return nil, err
	if serr := require_scope(s, actor.principal_id, domain_id, "read"); serr != .None do return nil, serr

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT job_id, domain_id, operation_kind, trigger_resource_id, trigger_revision_id, input_bindings_json, scope_json, status, attempt_count, idempotency_key, watermark_unix_ms, receipt_json, error_detail, created_unix_ms, updated_unix_ms FROM maintenance_job WHERE domain_id=?1 AND (?2 IS NULL OR status=?2) ORDER BY created_unix_ms ASC, job_id ASC;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return nil, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, domain_id)
	if has_status do kv.bc1_bind_text(stmt, 2, job_status_str(status))
	else do kv.sqlite3_bind_null(stmt, 2)

	out := make([dynamic]Maintenance_Job_Record, 0, 8, allocator)
	for kv.sqlite3_step(stmt) == kv.SQLITE_ROW {
		has_tk := kv.sqlite3_column_type(stmt, 3) != 5
		tk: Record_Key
		if has_tk {
			tp := kv.bc1_col_string(stmt, 3, context.allocator)
			k, ok := split_physical(tp, allocator)
			delete(tp)
			if ok do tk = k
			else do has_tk = false
		}
		has_tr := kv.sqlite3_column_type(stmt, 4) != 5
		tr := kv.bc1_col_string(stmt, 4, allocator) if has_tr else ""
		st_s := kv.bc1_col_string(stmt, 7, context.allocator)
		jst, _ := job_status_parse(st_s)
		delete(st_s)
		has_rj := kv.sqlite3_column_type(stmt, 11) != 5
		rj := kv.bc1_col_string(stmt, 11, allocator) if has_rj else ""
		has_ed := kv.sqlite3_column_type(stmt, 12) != 5
		ed := kv.bc1_col_string(stmt, 12, allocator) if has_ed else ""

		append(&out, Maintenance_Job_Record{
			job_id                  = kv.bc1_col_string(stmt, 0, allocator),
			domain_id               = kv.bc1_col_string(stmt, 1, allocator),
			operation_kind          = kv.bc1_col_string(stmt, 2, allocator),
			trigger_key             = tk,
			has_trigger_key         = has_tk,
			trigger_revision_id     = tr,
			has_trigger_revision_id = has_tr,
			input_bindings_json     = kv.bc1_col_string(stmt, 5, allocator),
			scope_json              = kv.bc1_col_string(stmt, 6, allocator),
			status                  = jst,
			attempt_count           = u32(max(0, i64(kv.sqlite3_column_int64(stmt, 8)))),
			idempotency_key         = kv.bc1_col_string(stmt, 9, allocator),
			watermark_unix_ms       = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 10)))),
			receipt_json            = rj,
			has_receipt_json        = has_rj,
			error_detail            = ed,
			has_error_detail        = has_ed,
			created_unix_ms         = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 13)))),
			updated_unix_ms         = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 14)))),
		})
	}
	return out[:], .None
}

maintenance_jobs_destroy :: proc(jobs: []Maintenance_Job_Record, allocator := context.allocator) {
	if jobs == nil do return
	for &j in jobs {
		delete(j.job_id, allocator)
		delete(j.domain_id, allocator)
		delete(j.operation_kind, allocator)
		if j.has_trigger_key do record_key_destroy(&j.trigger_key, allocator)
		delete(j.trigger_revision_id, allocator)
		delete(j.input_bindings_json, allocator)
		delete(j.scope_json, allocator)
		delete(j.idempotency_key, allocator)
		delete(j.receipt_json, allocator)
		delete(j.error_detail, allocator)
	}
	delete(jobs, allocator)
}

record_functional_execution :: proc(s: ^Memory_Store, actor: Request_Actor, exec: Functional_Execution_Record) -> Memory_Error {
	if s == nil || s.db == nil || !validate_actor(actor) do return .Invalid_Input
	sync.rw_mutex_guard(&s.rw_lock)
	if err := can_actor_write(s, actor, exec.domain_id); err != .None do return err

	op := physical_id(exec.output_ref.key, context.allocator) if exec.has_output_ref else ""
	defer if len(op) > 0 do delete(op)

	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "INSERT OR REPLACE INTO functional_execution_receipt(execution_id, domain_id, capability_id, capability_version, implementation_id, input_digest, dependency_digest, reusable, side_effect_class, status, output_resource_id, output_revision_id, receipt_json, created_unix_ms) VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11,?12,?13,?14);"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, exec.execution_id)
	kv.bc1_bind_text(stmt, 2, exec.domain_id)
	kv.bc1_bind_text(stmt, 3, exec.capability_id)
	kv.bc1_bind_text(stmt, 4, exec.capability_version)
	kv.bc1_bind_text(stmt, 5, exec.implementation_id)
	kv.bc1_bind_text(stmt, 6, exec.input_digest)
	kv.bc1_bind_text(stmt, 7, exec.dependency_digest)
	kv.sqlite3_bind_int(stmt, 8, 1 if exec.reusable else 0)
	kv.bc1_bind_text(stmt, 9, side_effect_str(exec.side_effect_class))
	kv.bc1_bind_text(stmt, 10, exec_status_str(exec.status))
	if exec.has_output_ref {
		kv.bc1_bind_text(stmt, 11, op)
		kv.bc1_bind_text(stmt, 12, exec.output_ref.revision_id)
	} else {
		kv.sqlite3_bind_null(stmt, 11)
		kv.sqlite3_bind_null(stmt, 12)
	}
	kv.bc1_bind_text(stmt, 13, exec.receipt_json)
	kv.sqlite3_bind_int64(stmt, 14, c.int64_t(exec.created_unix_ms))
	if kv.sqlite3_step(stmt) != kv.SQLITE_DONE do return .Sqlite_Failure
	return .None
}

find_reusable_functional_execution :: proc(s: ^Memory_Store, actor: Request_Actor, q: Reusable_Execution_Query, allocator := context.allocator) -> (Functional_Execution_Record, bool, Memory_Error) {
	if s == nil || s.db == nil || !validate_actor(actor) do return {}, false, .Invalid_Input
	sync.rw_mutex_shared_guard(&s.rw_lock)
	rr := [5]Member_Role{.Owner, .Custodian, .Editor, .Reader, .Agent}
	role, rerr := require_role(s, actor.principal_id, q.domain_id, rr[:])
	if rerr != .None do return {}, false, rerr
	if serr := require_scope(s, actor.principal_id, q.domain_id, "read"); serr != .None do return {}, false, serr

	is_cust := c.int(1 if role == .Custodian else 0)
	stmt: ^kv.SQLite3_Stmt
	sql: cstring = "SELECT f.execution_id, f.domain_id, f.capability_id, f.capability_version, f.implementation_id, f.input_digest, f.dependency_digest, f.reusable, f.side_effect_class, f.status, f.output_resource_id, f.output_revision_id, f.receipt_json, f.created_unix_ms FROM functional_execution_receipt f LEFT JOIN typed_record out_tr ON out_tr.resource_id=f.output_resource_id AND out_tr.revision_id=f.output_revision_id WHERE f.domain_id=?1 AND f.capability_id=?2 AND f.capability_version=?3 AND f.implementation_id=?4 AND f.input_digest=?5 AND f.dependency_digest=?6 AND f.reusable=1 AND f.status='succeeded' AND (f.output_resource_id IS NULL OR (out_tr.access_tier='domain_shared' OR (out_tr.access_tier='private' AND out_tr.owner_principal_id=?7) OR (out_tr.access_tier='sealed' AND ?8=1))) ORDER BY f.created_unix_ms DESC LIMIT 1;"
	if kv.sqlite3_prepare_v2(s.db, sql, -1, &stmt, nil) != kv.SQLITE_OK do return {}, false, .Sqlite_Failure
	defer kv.sqlite3_finalize(stmt)
	kv.bc1_bind_text(stmt, 1, q.domain_id)
	kv.bc1_bind_text(stmt, 2, q.capability_id)
	kv.bc1_bind_text(stmt, 3, q.capability_version)
	kv.bc1_bind_text(stmt, 4, q.implementation_id)
	kv.bc1_bind_text(stmt, 5, q.input_digest)
	kv.bc1_bind_text(stmt, 6, q.dependency_digest)
	kv.bc1_bind_text(stmt, 7, actor.principal_id)
	kv.sqlite3_bind_int(stmt, 8, is_cust)

	rc := kv.sqlite3_step(stmt)
	if rc == kv.SQLITE_DONE do return {}, false, .None
	if rc != kv.SQLITE_ROW do return {}, false, .Sqlite_Failure

	sec_s := kv.bc1_col_string(stmt, 8, context.allocator)
	sec, _ := side_effect_parse(sec_s)
	delete(sec_s)
	st_s := kv.bc1_col_string(stmt, 9, context.allocator)
	st, _ := exec_status_parse(st_s)
	delete(st_s)

	has_out := kv.sqlite3_column_type(stmt, 10) != 5 && kv.sqlite3_column_type(stmt, 11) != 5
	out_ref: Record_Ref
	if has_out {
		op := kv.bc1_col_string(stmt, 10, context.allocator)
		ok, ok_ok := split_physical(op, allocator)
		delete(op)
		if ok_ok {
			out_ref = Record_Ref{key = ok, revision_id = kv.bc1_col_string(stmt, 11, allocator)}
		} else {
			has_out = false
		}
	}

	return Functional_Execution_Record{
		execution_id       = kv.bc1_col_string(stmt, 0, allocator),
		domain_id          = kv.bc1_col_string(stmt, 1, allocator),
		capability_id      = kv.bc1_col_string(stmt, 2, allocator),
		capability_version = kv.bc1_col_string(stmt, 3, allocator),
		implementation_id  = kv.bc1_col_string(stmt, 4, allocator),
		input_digest       = kv.bc1_col_string(stmt, 5, allocator),
		dependency_digest  = kv.bc1_col_string(stmt, 6, allocator),
		reusable           = kv.sqlite3_column_int(stmt, 7) == 1,
		side_effect_class  = sec,
		status             = st,
		output_ref         = out_ref,
		has_output_ref     = has_out,
		receipt_json       = kv.bc1_col_string(stmt, 12, allocator),
		created_unix_ms    = u64(max(0, i64(kv.sqlite3_column_int64(stmt, 13)))),
	}, true, .None
}

commit_receipt_destroy :: proc(r: ^Commit_Receipt, allocator := context.allocator) {
	if r == nil do return
	delete(r.commit_id, allocator)
	delete(r.idempotency_key, allocator)
	r^ = {}
}
