package pharos_ingest_vault

import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:slice"
import "core:strings"
import "core:sync"
import ing "../src"
import kv "../../kitsune-vault/src"
import kt "../../kitsune-trace/src"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"
import grp "../../pharos-graph/src"
import df2 "../../dragonfly-spanner/src"

PHAROS_DERIVED_FILENAME    :: "pharos-graph.phgx"
PHAROS_META_FILENAME       :: "pharos-ingest.meta"
PHGX_DERIVED_SCHEMA_VER    :: u32(1)
META_DERIVED_SCHEMA_VER    :: u32(2)
META_PAYLOAD_MAGIC         :: [4]u8{'P', 'I', 'M', '1'}
ENTITY_REG_PAYLOAD_MAGIC   :: [4]u8{'P', 'E', 'R', '1'}

PHGX_MANIFEST_RESOURCE_KEY :: "pharos:derived:pharos-graph.phgx"
PHGX_MANIFEST_KIND         :: "phgx_manifest"
ENTITY_REG_RESOURCE_KEY    :: "pharos:authority:entity_registry"
ENTITY_REG_KIND            :: "entity_registry"
SOURCE_PART_KIND           :: "source_partition"
SOURCE_VAULT_ID            :: "pharos"

Reopen_Mode :: enum u8 {
	Fresh_Empty             = 0,
	Warm_Head_Match         = 1,
	Warm_Incremental_Replay = 2,
	Cold_Rebuild_Missing    = 3,
	Cold_Rebuild_Corrupt    = 4,
}

Bridge_Resolved_Span :: struct {
	binding_id: u64,
	role:       grp.Evidence_Role,
	handle:     sub.Text_Handle,
	status:     sub.Resolve_Status,
	text:       []u8,
}

Part_Commit_Meta :: struct {
	part_id:    u32,
	source_id:  u32,
	domain:     u8,
	scope_id:   u32,
	acl_mask:   u64,
	sub_rev_id: u32,
	exports:    []string,
	refs:       []string,
	targets:    []u32,
}

Vault_Bridge :: struct {
	vault:                   ^kv.Vault,
	owns_vault:              bool,
	coord:                   ^ing.Ingest_Coordinator,

	reopen_mode:             Reopen_Mode,
	reopen_replayed_commits: u32,
	reopen_reparsed_sources: u32,
	corrupt_wire_rejected:   bool,

	last_commit_id:          i64,
	last_vault_epoch:        i64,
	last_commit_seq:         u64,
	last_phgx_locator:       kv.Payload_Locator,

	sub_rev_to_bc1_rev:      map[sub.Rev_Id]i64,
	bc1_rev_to_sub_rev:      map[i64]sub.Rev_Id,
	part_to_res_key:         map[u32]string,
	res_key_to_part:         map[string]u32,

	// Staging context for Bedrock_Provider.commit_proc
	pending_src_muts:        []ing.Source_Mutation,
	pending_registry_dirty:  bool,
	pending_actor:           string,
	pending_op_id:           string,
	pending_summary:         string,
	suppress_bedrock_commit: bool,
	op_seq:                  u64,
}

// ── BC1 Commit ID Encoding ───────────────────────────────────────────────────

encode_bc1_commit_id :: proc "contextless" (
	commit_id:   i64,
	vault_epoch: i64,
	commit_seq:  u64,
	payload_id:  i64,
) -> [32]u8 {
	out: [32]u8
	c := u64(commit_id)
	e := u64(vault_epoch)
	s := commit_seq
	p := u64(payload_id)
	for i in 0 ..< 8 {
		out[i]      = u8(c >> u32(i * 8))
		out[8 + i]  = u8(e >> u32(i * 8))
		out[16 + i] = u8(s >> u32(i * 8))
		out[24 + i] = u8(p >> u32(i * 8))
	}
	return out
}

decode_bc1_commit_id :: proc "contextless" (id: [32]u8) -> (commit_id: i64, vault_epoch: i64, commit_seq: u64, payload_id: i64) {
	c, e, s, p: u64
	for i in 0 ..< 8 {
		c |= u64(id[i]) << u32(i * 8)
		e |= u64(id[8 + i]) << u32(i * 8)
		s |= u64(id[16 + i]) << u32(i * 8)
		p |= u64(id[24 + i]) << u32(i * 8)
	}
	return i64(c), i64(e), s, i64(p)
}

// ── Path & Atomic File Helpers ───────────────────────────────────────────────

bridge_derived_phgx_path :: proc(b: ^Vault_Bridge, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/%s", b.vault.derived_dir, PHAROS_DERIVED_FILENAME, allocator = allocator)
}

bridge_derived_meta_path :: proc(b: ^Vault_Bridge, allocator := context.allocator) -> string {
	return fmt.aprintf("%s/%s", b.vault.derived_dir, PHAROS_META_FILENAME, allocator = allocator)
}

@(private)
write_file_atomic :: proc(path: string, data: []u8) -> bool {
	tmp := fmt.aprintf("%s.tmp", path, allocator = context.allocator)
	defer delete(tmp)
	if os.write_entire_file(tmp, data) != nil {
		return false
	}
	if os.exists(path) {
		_ = os.remove(path)
	}
	if os.rename(tmp, path) != nil {
		// Fallback direct overwrite if rename fails
		_ = os.remove(tmp)
		return os.write_entire_file(path, data) == nil
	}
	return true
}

// ── Binary Buffer Reader / Writer ────────────────────────────────────────────

@(private)
bw_u8 :: proc(b: ^[dynamic]u8, v: u8) { append(b, v) }

@(private)
bw_u16 :: proc(b: ^[dynamic]u8, v: u16) {
	for s in 0 ..< 2 do append(b, u8(v >> u32(s * 8)))
}

@(private)
bw_u32 :: proc(b: ^[dynamic]u8, v: u32) {
	for s in 0 ..< 4 do append(b, u8(v >> u32(s * 8)))
}

@(private)
bw_u64 :: proc(b: ^[dynamic]u8, v: u64) {
	for s in 0 ..< 8 do append(b, u8(v >> u32(s * 8)))
}

@(private)
bw_i64 :: proc(b: ^[dynamic]u8, v: i64) {
	bw_u64(b, u64(v))
}

@(private)
bw_bytes :: proc(b: ^[dynamic]u8, s: []u8) {
	if len(s) > 0 do append(b, ..s)
}

@(private)
bw_str :: proc(b: ^[dynamic]u8, s: string) {
	bw_u32(b, u32(len(s)))
	if len(s) > 0 do append(b, ..transmute([]u8)s)
}

Buf_Reader :: struct {
	data: []u8,
	off:  int,
}

@(private)
br_read :: proc(r: ^Buf_Reader, n: int) -> ([]u8, bool) {
	if n < 0 || r.off + n > len(r.data) do return nil, false
	sl := r.data[r.off : r.off + n]
	r.off += n
	return sl, true
}

@(private)
br_u8 :: proc(r: ^Buf_Reader) -> (u8, bool) {
	sl, ok := br_read(r, 1)
	if !ok do return 0, false
	return sl[0], true
}

@(private)
br_u16 :: proc(r: ^Buf_Reader) -> (u16, bool) {
	sl, ok := br_read(r, 2)
	if !ok do return 0, false
	return u16(sl[0]) | (u16(sl[1]) << 8), true
}

@(private)
br_u32 :: proc(r: ^Buf_Reader) -> (u32, bool) {
	sl, ok := br_read(r, 4)
	if !ok do return 0, false
	v: u32
	for s in 0 ..< 4 do v |= u32(sl[s]) << u32(s * 8)
	return v, true
}

@(private)
br_u64 :: proc(r: ^Buf_Reader) -> (u64, bool) {
	sl, ok := br_read(r, 8)
	if !ok do return 0, false
	v: u64
	for s in 0 ..< 8 do v |= u64(sl[s]) << u32(s * 8)
	return v, true
}

@(private)
br_i64 :: proc(r: ^Buf_Reader) -> (i64, bool) {
	v, ok := br_u64(r)
	return i64(v), ok
}

@(private)
br_bytes32 :: proc(r: ^Buf_Reader) -> ([32]u8, bool) {
	out: [32]u8
	sl, ok := br_read(r, 32)
	if !ok do return out, false
	copy(out[:], sl)
	return out, true
}

@(private)
br_str :: proc(r: ^Buf_Reader, allocator := context.allocator) -> (string, bool) {
	n, ok := br_u32(r)
	if !ok do return "", false
	sl, ok2 := br_read(r, int(n))
	if !ok2 do return "", false
	return strings.clone(string(sl), allocator), true
}

// ── Entity Registry Binary Snapshot (for Authority Cold Rebuild) ─────────────

@(private)
encode_entity_registry :: proc(reg: ^eye.Authority_Registry, allocator := context.allocator) -> []u8 {
	buf := make([dynamic]u8, 0, 512, allocator)
	m := ENTITY_REG_PAYLOAD_MAGIC
	bw_bytes(&buf, m[:])
	bw_u32(&buf, u32(len(reg.entities)))
	for h in reg.entities {
		bw_u32(&buf, h.authority_ns)
		bw_u64(&buf, h.entity_id)
		bw_u64(&buf, h.acl_mask)
		bw_u16(&buf, u16(h.kind))
		bw_u8(&buf, 1 if h.quarantined else 0)
	}
	bw_u32(&buf, u32(len(reg.surfaces)))
	for s in reg.surfaces {
		bw_u32(&buf, u32(s.entity_slot))
		bw_str(&buf, string(s.pattern))
	}
	bw_u32(&buf, u32(len(reg.approx_anchors)))
	for a in reg.approx_anchors {
		slot := reg.anchor_slots[a.slot_off]
		key := string(reg.surface_arena[a.key_off : a.key_off + a.key_len])
		bw_u32(&buf, u32(slot))
		bw_str(&buf, key)
	}
	return buf[:]
}

@(private)
decode_entity_registry_into :: proc(data: []u8, coord: ^ing.Ingest_Coordinator) -> bool {
	r := Buf_Reader{data = data}
	magic, ok_m := br_read(&r, 4)
	em := ENTITY_REG_PAYLOAD_MAGIC
	if !ok_m || !slice.equal(magic, em[:]) do return false

	eye.registry_destroy(&coord.registry)
	coord.registry = eye.registry_init()

	ent_n, ok_en := br_u32(&r)
	if !ok_en do return false
	for _ in 0 ..< ent_n {
		ns, ok1 := br_u32(&r)
		eid, ok2 := br_u64(&r)
		acl, ok3 := br_u64(&r)
		knd, ok4 := br_u16(&r)
		q, ok5 := br_u8(&r)
		if !ok1 || !ok2 || !ok3 || !ok4 || !ok5 do return false
		_ = eye.registry_add_entity(&coord.registry, eye.Entity_Handle{
			authority_ns = ns,
			entity_id    = eid,
			acl_mask     = acl,
			kind         = eye.Entity_Kind(knd),
			quarantined  = q != 0,
		})
	}

	surf_n, ok_sn := br_u32(&r)
	if !ok_sn do return false
	for _ in 0 ..< surf_n {
		slot, ok1 := br_u32(&r)
		pat, ok2 := br_str(&r, context.temp_allocator)
		if !ok1 || !ok2 do return false
		_ = eye.registry_admit_surface(&coord.registry, eye.Entity_Slot(slot), pat, coord.profile)
	}

	anc_n, ok_an := br_u32(&r)
	if !ok_an do return false
	for _ in 0 ..< anc_n {
		slot, ok1 := br_u32(&r)
		key, ok2 := br_str(&r, context.temp_allocator)
		if !ok1 || !ok2 do return false
		_ = eye.registry_add_approx_anchor(&coord.registry, eye.Entity_Slot(slot), key, coord.profile)
	}

	next_gen, _, ok_g := eye.eyes_compile_or_reuse(&coord.registry, coord.profile, coord.rules[:], &coord.rule_arena, coord.scope_cfg, nil, coord.eyes_gen_id + 1)
	if ok_g {
		if coord.has_eyes_gen do eye.generation_destroy(&coord.eyes_gen)
		coord.eyes_gen = next_gen
		coord.has_eyes_gen = true
		coord.eyes_gen_id += 1
	}
	return true
}

// ── Coordinator Warm-State Metadata Serialization ────────────────────────────

@(private)
bw_u32_map :: proc(b: ^[dynamic]u8, m: map[$K][dynamic]u32) {
	bw_u32(b, u32(len(m)))
	for k, arr in m {
		when K == u32 {
			bw_u32(b, k)
		} else {
			bw_u64(b, k)
		}
		bw_u32(b, u32(len(arr)))
		for v in arr do bw_u32(b, v)
	}
}

@(private)
br_u32_map :: proc(r: ^Buf_Reader, m: ^map[$K][dynamic]u32) -> bool {
	cnt, ok := br_u32(r)
	if !ok do return false
	for _ in 0 ..< cnt {
		k: K
		when K == u32 {
			kv_u32, okk := br_u32(r)
			if !okk do return false
			k = kv_u32
		} else {
			kv_u64, okk := br_u64(r)
			if !okk do return false
			k = kv_u64
		}
		n, okn := br_u32(r)
		if !okn do return false
		arr := make([dynamic]u32, 0, max(4, int(n)))
		for _ in 0 ..< n {
			v, okv := br_u32(r)
			if !okv {
				delete(arr)
				return false
			}
			append(&arr, v)
		}
		m^[k] = arr
	}
	return true
}

@(private)
encode_warm_meta :: proc(b: ^Vault_Bridge, view_meta: ing.Coherent_Cohort_Pointer, allocator := context.allocator) -> []u8 {
	c := b.coord
	buf := make([dynamic]u8, 0, 4096, allocator)
	m := META_PAYLOAD_MAGIC
	bw_bytes(&buf, m[:])

	vm := view_meta
	bw_bytes(&buf, (^[size_of(ing.Coherent_Cohort_Pointer)]u8)(&vm)[:])

	bw_u64(&buf, c.cohort_seq)
	bw_u64(&buf, c.source_gen)
	bw_u64(&buf, c.substrate_gen)
	bw_u64(&buf, c.eyes_gen_id)
	bw_u64(&buf, c.graph_gen_id)
	bw_u64(&buf, c.permission_epoch)
	bw_u64(&buf, c.next_ev_id)
	bw_u32(&buf, u32(len(c.sources.revisions)))

	// Sub_Rev -> BC1_Rev mappings
	bw_u32(&buf, u32(len(b.sub_rev_to_bc1_rev)))
	for srev, brev in b.sub_rev_to_bc1_rev {
		bw_u32(&buf, u32(srev))
		bw_i64(&buf, brev)
	}

	// Part -> Resource Key mappings
	bw_u32(&buf, u32(len(b.part_to_res_key)))
	for pid, rkey in b.part_to_res_key {
		bw_u32(&buf, pid)
		bw_str(&buf, rkey)
	}

	// Ordered parts
	bw_u32(&buf, u32(len(c.ordered_parts)))
	for pid in c.ordered_parts do bw_u32(&buf, pid)

	// Partition Input States (no raw bytes, no substrate!)
	bw_u32(&buf, u32(len(c.part_states)))
	for pid, ps in c.part_states {
		bw_u32(&buf, pid)
		bw_u32(&buf, u32(ps.source_id))
		bw_u32(&buf, u32(ps.rev_id))
		bw_u8(&buf, u8(ps.domain))
		bw_u64(&buf, ps.acl_mask)
		bw_u32(&buf, ps.scope_id)

		bw_u32(&buf, u32(len(ps.export_keys)))
		for s in ps.export_keys do bw_str(&buf, s)
		bw_u32(&buf, u32(len(ps.ref_keys)))
		for s in ps.ref_keys do bw_str(&buf, s)
		bw_u32(&buf, u32(len(ps.outgoing_targets)))
		for t in ps.outgoing_targets do bw_u32(&buf, t)
	}

	// Fingerprints
	bw_u32(&buf, u32(len(c.fingerprints)))
	for pid, fp in c.fingerprints {
		bw_u32(&buf, pid)
		bw_u32(&buf, u32(fp.rev_id))
		cb := fp.content_blake3; tb := fp.token_blake3; eb := fp.export_blake3
		bw_bytes(&buf, cb[:])
		bw_bytes(&buf, tb[:])
		bw_bytes(&buf, eb[:])
		bw_u8(&buf, 1 if fp.had_zero_hits else 0)
		bw_u64(&buf, fp.footprint.reads)
		bw_u64(&buf, fp.footprint.writes)
		bw_u32(&buf, u32(len(fp.footprint.ext_reads)))
		for r in fp.footprint.ext_reads do bw_u64(&buf, r)
		bw_u32(&buf, u32(len(fp.footprint.ext_writes)))
		for w in fp.footprint.ext_writes do bw_u64(&buf, w)
	}

	// Dependency Index
	bw_u32_map(&buf, c.deps.reverse_part_deps)
	bw_u32_map(&buf, c.deps.forward_part_deps)
	bw_u32_map(&buf, c.deps.name_watchers)
	bw_u32(&buf, u32(len(c.deps.part_watched_names)))
	for pid, arr in c.deps.part_watched_names {
		bw_u32(&buf, pid)
		bw_u32(&buf, u32(len(arr)))
		for v in arr do bw_u64(&buf, v)
	}
	bw_u32(&buf, u32(len(c.deps.doc_token_bloom)))
	for pid, bl in c.deps.doc_token_bloom {
		bw_u32(&buf, pid)
		for w in bl do bw_u64(&buf, w)
	}
	bw_u32_map(&buf, c.deps.scope_watchers)
	bw_u32_map(&buf, c.deps.export_def_owners)

	// Entity registry
	reg_bytes := encode_entity_registry(&c.registry, context.temp_allocator)
	bw_u32(&buf, u32(len(reg_bytes)))
	bw_bytes(&buf, reg_bytes)

	return buf[:]
}

@(private)
clear_part_u32_map :: proc(m: ^map[u32][dynamic]u32) {
	for _, &a in m^ do delete(a)
	clear(m)
}

@(private)
clear_u64_u32_map :: proc(m: ^map[u64][dynamic]u32) {
	for _, &a in m^ do delete(a)
	clear(m)
}

@(private)
decode_warm_meta :: proc(b: ^Vault_Bridge, data: []u8) -> (view_meta: ing.Coherent_Cohort_Pointer, ok: bool) {
	c := b.coord
	r := Buf_Reader{data = data}
	magic, ok_m := br_read(&r, 4)
	mm := META_PAYLOAD_MAGIC
	if !ok_m || !slice.equal(magic, mm[:]) do return {}, false

	vm_bytes, ok_vm := br_read(&r, size_of(ing.Coherent_Cohort_Pointer))
	if !ok_vm do return {}, false
	mem.copy(&view_meta, raw_data(vm_bytes), size_of(ing.Coherent_Cohort_Pointer))

	ok1, ok2, ok3, ok4, ok5, ok6, ok7, ok8: bool
	c.cohort_seq, ok1       = br_u64(&r)
	c.source_gen, ok2       = br_u64(&r)
	c.substrate_gen, ok3    = br_u64(&r)
	c.eyes_gen_id, ok4      = br_u64(&r)
	c.graph_gen_id, ok5     = br_u64(&r)
	c.permission_epoch, ok6 = br_u64(&r)
	c.next_ev_id, ok7       = br_u64(&r)
	next_sub_rev: u32
	next_sub_rev, ok8       = br_u32(&r)
	if !ok1 || !ok2 || !ok3 || !ok4 || !ok5 || !ok6 || !ok7 || !ok8 do return {}, false

	if int(next_sub_rev) > len(c.sources.revisions) {
		resize(&c.sources.revisions, int(next_sub_rev))
	}

	// Sub_Rev -> BC1_Rev mappings
	clear(&b.sub_rev_to_bc1_rev)
	clear(&b.bc1_rev_to_sub_rev)
	m_cnt, ok_mc := br_u32(&r)
	if !ok_mc do return {}, false
	for _ in 0 ..< m_cnt {
		sr, oks := br_u32(&r)
		brv, okb := br_i64(&r)
		if !oks || !okb do return {}, false
		b.sub_rev_to_bc1_rev[sub.Rev_Id(sr)] = brv
		b.bc1_rev_to_sub_rev[brv] = sub.Rev_Id(sr)
	}

	// Part -> Res Key mappings
	for _, rk in b.part_to_res_key do delete(rk)
	clear(&b.part_to_res_key)
	clear(&b.res_key_to_part)
	rk_cnt, ok_rkc := br_u32(&r)
	if !ok_rkc do return {}, false
	for _ in 0 ..< rk_cnt {
		pid, okp := br_u32(&r)
		rk, okr := br_str(&r)
		if !okp || !okr {
			if len(rk) > 0 do delete(rk)
			return {}, false
		}
		b.part_to_res_key[pid] = rk
		b.res_key_to_part[rk] = pid
	}

	// Ordered parts
	clear(&c.ordered_parts)
	op_cnt, ok_op := br_u32(&r)
	if !ok_op do return {}, false
	for _ in 0 ..< op_cnt {
		pid, okp := br_u32(&r)
		if !okp do return {}, false
		append(&c.ordered_parts, pid)
	}

	// Partition Input States
	ps_cnt, ok_ps := br_u32(&r)
	if !ok_ps do return {}, false
	max_src_id := u32(0)
	for _ in 0 ..< ps_cnt {
		pid, okp := br_u32(&r)
		sid, oks := br_u32(&r)
		rid, okr := br_u32(&r)
		dom, okd := br_u8(&r)
		acl, oka := br_u64(&r)
		scp, oksc := br_u32(&r)
		if !okp || !oks || !okr || !okd || !oka || !oksc do return {}, false
		if sid > max_src_id do max_src_id = sid

		en, oken := br_u32(&r)
		if !oken do return {}, false
		ex_arr := make([dynamic]string, 0, int(en))
		for _ in 0 ..< en {
			s, oks1 := br_str(&r)
			if !oks1 {
				for e in ex_arr do delete(e)
				delete(ex_arr)
				return {}, false
			}
			append(&ex_arr, s)
		}

		rn, okrn := br_u32(&r)
		if !okrn {
			for e in ex_arr do delete(e)
			delete(ex_arr)
			return {}, false
		}
		ref_arr := make([dynamic]string, 0, int(rn))
		for _ in 0 ..< rn {
			s, oks1 := br_str(&r)
			if !oks1 {
				for e in ex_arr do delete(e); delete(ex_arr)
				for rf in ref_arr do delete(rf); delete(ref_arr)
				return {}, false
			}
			append(&ref_arr, s)
		}

		tn, oktn := br_u32(&r)
		if !oktn {
			for e in ex_arr do delete(e); delete(ex_arr)
			for rf in ref_arr do delete(rf); delete(ref_arr)
			return {}, false
		}
		tgt_arr := make([dynamic]u32, 0, int(tn))
		for _ in 0 ..< tn {
			tv, okt := br_u32(&r)
			if !okt {
				for e in ex_arr do delete(e); delete(ex_arr)
				for rf in ref_arr do delete(rf); delete(ref_arr)
				delete(tgt_arr)
				return {}, false
			}
			append(&tgt_arr, tv)
		}

		c.part_states[pid] = ing.Partition_Input_State{
			part_id          = pid,
			source_id        = sub.Source_Id(sid),
			rev_id           = sub.Rev_Id(rid),
			domain           = grp.Node_Domain(dom),
			acl_mask         = acl,
			scope_id         = scp,
			export_keys      = ex_arr,
			ref_keys         = ref_arr,
			outgoing_targets = tgt_arr,
			has_substrate    = false,
		}
	}
	if int(max_src_id) >= len(c.sources.current_by_src) {
		resize(&c.sources.current_by_src, int(max_src_id) + 1)
	}
	for _, ps in c.part_states {
		c.sources.current_by_src[ps.source_id] = ps.rev_id
	}

	// Fingerprints
	fp_cnt, ok_fp := br_u32(&r)
	if !ok_fp do return {}, false
	for _ in 0 ..< fp_cnt {
		pid, okp := br_u32(&r)
		rid, okr := br_u32(&r)
		cb, okc := br_bytes32(&r)
		tb, okt := br_bytes32(&r)
		eb, oke := br_bytes32(&r)
		hz, okh := br_u8(&r)
		fr, okfr := br_u64(&r)
		fw, okfw := br_u64(&r)
		ern, oker := br_u32(&r)
		if !okp || !okr || !okc || !okt || !oke || !okh || !okfr || !okfw || !oker do return {}, false

		er := make([]u64, int(ern), context.temp_allocator)
		for i in 0 ..< int(ern) {
			v, okv := br_u64(&r)
			if !okv do return {}, false
			er[i] = v
		}
		ewn, okew := br_u32(&r)
		if !okew do return {}, false
		ew := make([]u64, int(ewn), context.temp_allocator)
		for i in 0 ..< int(ewn) {
			v, okv := br_u64(&r)
			if !okv do return {}, false
			ew[i] = v
		}

		c.fingerprints[pid] = ing.Partition_Fingerprint{
			part_id        = pid,
			rev_id         = sub.Rev_Id(rid),
			content_blake3 = cb,
			token_blake3   = tb,
			export_blake3  = eb,
			had_zero_hits  = hz != 0,
			footprint      = kt.footprint_make(fr, fw, er, ew),
		}
	}

	// Dependency Index
	clear_part_u32_map(&c.deps.reverse_part_deps)
	clear_part_u32_map(&c.deps.forward_part_deps)
	clear_u64_u32_map(&c.deps.name_watchers)
	clear_u64_u32_map(&c.deps.scope_watchers)
	clear_u64_u32_map(&c.deps.export_def_owners)
	for _, &a in c.deps.part_watched_names do delete(a)
	clear(&c.deps.part_watched_names)
	clear(&c.deps.doc_token_bloom)

	if !br_u32_map(&r, &c.deps.reverse_part_deps) do return {}, false
	if !br_u32_map(&r, &c.deps.forward_part_deps) do return {}, false
	if !br_u32_map(&r, &c.deps.name_watchers) do return {}, false

	pwn_cnt, ok_pwn := br_u32(&r)
	if !ok_pwn do return {}, false
	for _ in 0 ..< pwn_cnt {
		pid, okp := br_u32(&r)
		n, okn := br_u32(&r)
		if !okp || !okn do return {}, false
		arr := make([dynamic]u64, 0, max(4, int(n)))
		for _ in 0 ..< n {
			v, okv := br_u64(&r)
			if !okv { delete(arr); return {}, false }
			append(&arr, v)
		}
		c.deps.part_watched_names[pid] = arr
	}

	bl_cnt, ok_bl := br_u32(&r)
	if !ok_bl do return {}, false
	for _ in 0 ..< bl_cnt {
		pid, okp := br_u32(&r)
		if !okp do return {}, false
		bl: [4]u64
		for i in 0 ..< 4 {
			w, okw := br_u64(&r)
			if !okw do return {}, false
			bl[i] = w
		}
		c.deps.doc_token_bloom[pid] = bl
	}

	if !br_u32_map(&r, &c.deps.scope_watchers) do return {}, false
	if !br_u32_map(&r, &c.deps.export_def_owners) do return {}, false

	reg_len, ok_rl := br_u32(&r)
	if !ok_rl do return {}, false
	reg_sl, ok_rs := br_read(&r, int(reg_len))
	if !ok_rs do return {}, false
	if !decode_entity_registry_into(reg_sl, c) do return {}, false

	return view_meta, true
}

// ── Bedrock_Provider Callbacks ───────────────────────────────────────────────

@(private)
encode_part_commit_meta :: proc(c: ^ing.Ingest_Coordinator, sm: ing.Source_Mutation) -> string {
	sub_rev := u32(0)
	if ps, ok := c.part_states[sm.part_id]; ok {
		sub_rev = u32(ps.rev_id)
	}
	m := Part_Commit_Meta{
		part_id    = sm.part_id,
		source_id  = u32(sm.source_id),
		domain     = u8(sm.domain),
		scope_id   = sm.scope_id,
		acl_mask   = sm.acl_mask,
		sub_rev_id = sub_rev,
		exports    = sm.export_names,
		refs       = sm.ref_names,
		targets    = sm.call_targets,
	}
	b, err := json.marshal(m, allocator = context.allocator)
	if err != nil do return strings.clone("{}")
	return string(b)
}

@(private)
bedrock_commit_proc :: proc(
	user:       rawptr,
	cohort:     ^ing.Coherent_Cohort_Pointer,
	phgx_bytes: []u8,
) -> ing.Bedrock_Commit_Result {
	b := (^Vault_Bridge)(user)
	if b == nil || b.vault == nil || b.coord == nil do return {ok = false}
	if b.suppress_bedrock_commit {
		return ing.Bedrock_Commit_Result{
			vault_epoch   = u64(b.vault.state.vault_epoch),
			bc1_commit_id = encode_bc1_commit_id(b.vault.state.latest_commit_id, b.vault.state.vault_epoch, b.vault.state.next_commit_seq - 1, b.last_phgx_locator.payload_id),
			ok            = true,
		}
	}

	c := b.coord
	// Collect changed/touched source mutations that actually exist in current commit batch
	inputs := make([dynamic]kv.Commit_Input, 0, len(b.pending_src_muts) + 2, context.allocator)
	defer delete(inputs)
	sub_revs := make([dynamic]sub.Rev_Id, 0, len(b.pending_src_muts), context.allocator)
	defer delete(sub_revs)
	part_ids := make([dynamic]u32, 0, len(b.pending_src_muts), context.allocator)
	defer delete(part_ids)
	alloc_strs := make([dynamic]string, 0, len(b.pending_src_muts) * 2 + 2, context.allocator)
	defer {
		for s in alloc_strs do delete(s)
		delete(alloc_strs)
	}

	changed_set := make(map[u32]struct{}, max(8, len(c.plan.directly_changed)), context.temp_allocator)
	for pid in c.plan.directly_changed {
		changed_set[pid] = {}
	}

	for sm in b.pending_src_muts {
		if !(sm.part_id in changed_set) do continue
		rkey: string
		if existing_rk, has_rk := b.part_to_res_key[sm.part_id]; has_rk {
			rkey = existing_rk
		} else {
			rkey = fmt.aprintf("part:%d", sm.part_id)
			append(&alloc_strs, rkey)
		}
		meta_str := encode_part_commit_meta(c, sm)
		append(&alloc_strs, meta_str)
		title := fmt.aprintf("Partition %d", sm.part_id)
		append(&alloc_strs, title)

		sub_rev := sub.Rev_Id(0)
		if ps, ok := c.part_states[sm.part_id]; ok {
			sub_rev = ps.rev_id
		}
		append(&sub_revs, sub_rev)
		append(&part_ids, sm.part_id)
		append(&inputs, kv.Commit_Input{
			resource_key  = rkey,
			vault_id      = SOURCE_VAULT_ID,
			kind          = SOURCE_PART_KIND,
			title         = title,
			bytes         = sm.raw_bytes,
			digest_alg    = .Blake3,
			acl_mask      = sm.acl_mask,
			metadata_json = meta_str,
			is_utf8_text  = true,
		})
	}

	reg_idx := -1
	reg_bytes: []u8 = nil
	defer if reg_bytes != nil do delete(reg_bytes)
	if b.pending_registry_dirty {
		reg_idx = len(inputs)
		reg_bytes = encode_entity_registry(&c.registry, context.allocator)
		append(&inputs, kv.Commit_Input{
			resource_key = ENTITY_REG_RESOURCE_KEY,
			vault_id     = SOURCE_VAULT_ID,
			kind         = ENTITY_REG_KIND,
			title        = "Authority Registry Snapshot",
			bytes        = reg_bytes,
			digest_alg   = .Blake3,
			acl_mask     = max(u64),
			is_utf8_text = false,
		})
	}

	// Commit PHGX01 metadata/wire snapshot alongside source mutations in the same atomic BC0+BC1 TX
	phgx_idx := len(inputs)
	phgx_meta := fmt.aprintf("{\"cohort_id\":%d,\"graph_gen\":%d,\"live_nodes\":%d,\"live_edges\":%d}",
		cohort.cohort_id, cohort.graph_gen, c.working_graph.live_nodes, c.working_graph.live_edges)
	append(&alloc_strs, phgx_meta)
	append(&inputs, kv.Commit_Input{
		resource_key  = PHGX_MANIFEST_RESOURCE_KEY,
		vault_id      = SOURCE_VAULT_ID,
		kind          = PHGX_MANIFEST_KIND,
		title         = "Pharos-Graph PHGX01 Snapshot",
		bytes         = phgx_bytes,
		digest_alg    = .Blake3,
		acl_mask      = max(u64),
		metadata_json = phgx_meta,
		is_utf8_text  = false,
	})

	// Dependency edges from commit -> PHGX01 derived cache
	dep_edges := make([dynamic]kv.Dependency_Edge_Input, 0, len(part_ids), context.temp_allocator)
	for inp_i in 0 ..< len(part_ids) {
		append(&dep_edges, kv.Dependency_Edge_Input{
			src_kind  = SOURCE_PART_KIND,
			src_id    = inputs[inp_i].resource_key,
			dst_kind  = PHGX_MANIFEST_KIND,
			dst_id    = PHGX_MANIFEST_RESOURCE_KEY,
			edge_kind = "projects_into",
		})
	}

	b.op_seq += 1
	op_id := b.pending_op_id
	if len(op_id) == 0 {
		op_id = fmt.aprintf("ingest-op-%d", b.op_seq)
		append(&alloc_strs, op_id)
	}
	actor := b.pending_actor if len(b.pending_actor) > 0 else "pharos-ingest"
	summary := b.pending_summary if len(b.pending_summary) > 0 else "pharos-ingest cohort commit"

	rec, v_err := kv.vault_commit(b.vault, inputs[:], nil, dep_edges[:], actor, op_id, summary)
	if v_err != .None {
		return ing.Bedrock_Commit_Result{ok = false}
	}
	defer kv.commit_receipt_destroy(&rec)

	// Record mappings for committed source revisions
	for i in 0 ..< len(sub_revs) {
		srev := sub_revs[i]
		brev := rec.revision_ids[i]
		pid  := part_ids[i]
		rkey := inputs[i].resource_key
		if srev != 0 {
			b.sub_rev_to_bc1_rev[srev] = brev
			b.bc1_rev_to_sub_rev[brev] = srev
		}
		if !(pid in b.part_to_res_key) {
			owned_rk := strings.clone(rkey)
			b.part_to_res_key[pid] = owned_rk
			b.res_key_to_part[owned_rk] = pid
		}
	}
	_ = reg_idx

	phgx_pid := rec.payload_ids[phgx_idx]
	phgx_loc, loc_ok, loc_err := kv.vault_lookup_payload_by_id(b.vault, phgx_pid)
	if loc_err == .None && loc_ok {
		b.last_phgx_locator = phgx_loc
	}

	b.last_commit_id = rec.commit_id
	b.last_vault_epoch = rec.vault_epoch
	b.last_commit_seq = rec.commit_seq

	bc1_id := encode_bc1_commit_id(rec.commit_id, rec.vault_epoch, rec.commit_seq, phgx_pid)
	return ing.Bedrock_Commit_Result{
		vault_epoch   = u64(rec.vault_epoch),
		bc1_commit_id = bc1_id,
		ok            = true,
	}
}

@(private)
bedrock_resolve_proc :: proc(
	user:   rawptr,
	handle: sub.Text_Handle,
	policy: sub.Read_Policy,
) -> ([]u8, sub.Resolve_Status) {
	b := (^Vault_Bridge)(user)
	if b == nil || b.vault == nil do return nil, .Unbound

	bc1_rev, ok := b.sub_rev_to_bc1_rev[handle.rev_id]
	if !ok || bc1_rev <= 0 {
		return nil, .Unbound
	}
	return kv.vault_resolve_excerpt(
		b.vault,
		bc1_rev,
		u64(handle.start_byte),
		u64(handle.end_byte),
		policy,
		true,
	)
}

// ── Derived Cache Persistence & Stamp Synchronization ────────────────────────

@(private)
sync_cohort_stamp_from_vault :: proc(b: ^Vault_Bridge) {
	c := b.coord
	binding := kv.vault_derived_binding(b.vault)
	bc1_id := encode_bc1_commit_id(binding.bc1_commit_id, binding.vault_epoch, b.vault.state.next_commit_seq - 1, b.last_phgx_locator.payload_id)

	c.vault_epoch = u64(binding.vault_epoch)
	c.bc1_commit_id = bc1_id
	c.working_graph.vault_epoch = u64(binding.vault_epoch)
	c.working_graph.bc1_commit_id = bc1_id

	slot := sync.atomic_load(&c.active_ebr_slot)
	c.ebr_slots[slot].meta.vault_epoch = u64(binding.vault_epoch)
	c.ebr_slots[slot].meta.bc1_commit_id = bc1_id
	c.ebr_slots[slot].graph.vault_epoch = u64(binding.vault_epoch)
	c.ebr_slots[slot].graph.bc1_commit_id = bc1_id

	b.last_commit_id = binding.bc1_commit_id
	b.last_vault_epoch = binding.vault_epoch
}

bridge_persist_derived :: proc(b: ^Vault_Bridge) -> bool {
	if b == nil || b.vault == nil || b.coord == nil do return false
	view, st := ing.acquire_reader_cohort(b.coord, .Latest_Coherent)
	if st != .Ok || view == nil do return false
	defer ing.release_reader_cohort(view)

	// Serialize compacted PHGX01 wire from live cohort graph (ensure CSR offsets match node count even when 0 edges)
	phgx_wire: [dynamic]u8
	if len(view.graph.out_offsets) != len(view.graph.nodes) + 1 || len(view.graph.in_offsets) != len(view.graph.nodes) + 1 {
		tmp_g := ing.graph_clone(&view.graph)
		defer grp.graph_destroy(&tmp_g)
		grp.pharos_compact(&tmp_g)
		phgx_wire = grp.phgx_to_bytes(&tmp_g, view.meta.manifest_blake3)
	} else {
		phgx_wire = grp.phgx_to_bytes(&view.graph, view.meta.manifest_blake3)
	}
	defer delete(phgx_wire)

	binding := kv.vault_derived_binding(b.vault)
	hdr := kv.derived_header_make(.Pharos_Graph_Phgx, PHGX_DERIVED_SCHEMA_VER, binding, sub.blake3_hash(phgx_wire[:]))

	out_phgx := make([]u8, size_of(kv.Derived_Cache_Header) + len(phgx_wire))
	defer delete(out_phgx)
	mem.copy(raw_data(out_phgx), &hdr, size_of(kv.Derived_Cache_Header))
	copy(out_phgx[size_of(kv.Derived_Cache_Header):], phgx_wire[:])

	phgx_path := bridge_derived_phgx_path(b)
	defer delete(phgx_path)
	if !write_file_atomic(phgx_path, out_phgx) do return false

	// Persist companion warm-state coordinator metadata pinned to identical (bc1_commit_id, vault_epoch)
	meta_payload := encode_warm_meta(b, view.meta)
	defer delete(meta_payload)
	mhdr := kv.derived_header_make(.Pharos_Graph_Phgx, META_DERIVED_SCHEMA_VER, binding, sub.blake3_hash(meta_payload))

	out_meta := make([]u8, size_of(kv.Derived_Cache_Header) + len(meta_payload))
	defer delete(out_meta)
	mem.copy(raw_data(out_meta), &mhdr, size_of(kv.Derived_Cache_Header))
	copy(out_meta[size_of(kv.Derived_Cache_Header):], meta_payload)

	meta_path := bridge_derived_meta_path(b)
	defer delete(meta_path)
	return write_file_atomic(meta_path, out_meta)
}

// ── Reopen & Replay Logic (Gate I5 Cases a, b, c) ────────────────────────────

@(private)
parse_part_id_from_key :: proc(rkey: string) -> (u32, bool) {
	prefix :: "part:"
	if len(rkey) <= len(prefix) do return 0, false
	if rkey[:len(prefix)] != prefix do return 0, false
	val := u64(0)
	for i in len(prefix) ..< len(rkey) {
		ch := rkey[i]
		if ch < '0' || ch > '9' do return 0, false
		val = val * 10 + u64(ch - '0')
		if val > u64(max(u32)) do return 0, false
	}
	return u32(val), val > 0
}

@(private)
revision_to_source_mutation :: proc(
	b:        ^Vault_Bridge,
	rec:      kv.Committed_Revision_Record,
	raw_bytes: []u8,
	alloc_strs: ^[dynamic]string,
	alloc_tgts: ^[dynamic][]u32,
) -> ing.Source_Mutation {
	// 1. Try parsing Part_Commit_Meta from metadata_json
	parsed_ok := false
	meta: Part_Commit_Meta
	if len(rec.metadata_json) > 2 {
		if jerr := json.unmarshal(transmute([]u8)rec.metadata_json, &meta, allocator = context.temp_allocator); jerr == nil {
			if meta.part_id != 0 {
				parsed_ok = true
			}
		}
	}

	pid: u32 = 0
	if parsed_ok {
		pid = meta.part_id
	} else if mapped, has_m := b.res_key_to_part[rec.resource_key]; has_m {
		pid = mapped
	} else if kp, ok_kp := parse_part_id_from_key(rec.resource_key); ok_kp {
		pid = kp
	} else {
		pid = u32(rec.resource_id)
	}

	if !(pid in b.part_to_res_key) {
		owned_rk := strings.clone(rec.resource_key)
		b.part_to_res_key[pid] = owned_rk
		b.res_key_to_part[owned_rk] = pid
	}

	if parsed_ok {
		ex := make([]string, len(meta.exports), context.temp_allocator)
		for s, i in meta.exports {
			ex[i] = s
		}
		rf := make([]string, len(meta.refs), context.temp_allocator)
		for s, i in meta.refs {
			rf[i] = s
		}
		tg := make([]u32, len(meta.targets), context.temp_allocator)
		copy(tg, meta.targets)
		_ = alloc_strs
		_ = alloc_tgts
		return ing.Source_Mutation{
			part_id      = pid,
			source_id    = sub.Source_Id(meta.source_id if meta.source_id != 0 else pid),
			raw_bytes    = raw_bytes,
			domain       = grp.Node_Domain(meta.domain),
			acl_mask     = meta.acl_mask if meta.acl_mask != 0 else rec.acl_mask,
			scope_id     = meta.scope_id,
			export_names = ex,
			ref_names    = rf,
			call_targets = tg,
		}
	}

	// External direct vault_commit edit: inherit existing partition structural attributes if present!
	if prev_ps, has_prev := b.coord.part_states[pid]; has_prev {
		return ing.Source_Mutation{
			part_id      = pid,
			source_id    = prev_ps.source_id,
			raw_bytes    = raw_bytes,
			domain       = prev_ps.domain,
			acl_mask     = rec.acl_mask if rec.acl_mask != 0 else prev_ps.acl_mask,
			scope_id     = prev_ps.scope_id,
			export_names = prev_ps.export_keys[:],
			ref_names    = prev_ps.ref_keys[:],
			call_targets = prev_ps.outgoing_targets[:],
		}
	}

	return ing.Source_Mutation{
		part_id   = pid,
		source_id = sub.Source_Id(pid),
		raw_bytes = raw_bytes,
		domain    = .Narrative,
		acl_mask  = rec.acl_mask if rec.acl_mask != 0 else u64(1),
	}
}

@(private)
hydrate_sources_for_potential_dependents :: proc(b: ^Vault_Bridge, muts: []ing.Source_Mutation) {
	// If any incoming mutation changes exports or is new, ensure reverse/name watchers have raw bytes in Source_Table
	// if they weren't loaded during warm reopen.
	c := b.coord
	need_pids := make(map[u32]struct{}, 16, context.temp_allocator)
	mut_pids := make(map[u32]struct{}, len(muts), context.temp_allocator)
	for sm in muts do mut_pids[sm.part_id] = {}

	for sm in muts {
		if rev_deps, rok := c.deps.reverse_part_deps[sm.part_id]; rok {
			for dpid in rev_deps {
				if !(dpid in mut_pids) do need_pids[dpid] = {}
			}
		}
	}

	for dpid in need_pids {
		ps, has_ps := &c.part_states[dpid]
		if !has_ps || ps.rev_id == 0 do continue
		if _, has_bytes := sub.source_get_bytes(&c.sources, ps.rev_id); has_bytes do continue
		bc1_rev, has_b := b.sub_rev_to_bc1_rev[ps.rev_id]
		if !has_b do continue
		raw, rst := kv.vault_read_full(b.vault, bc1_rev, .Allow_Historical, true)
		if rst != .Ok do continue
		defer delete(raw)
		off := u64(len(c.sources.blob_arena))
		append(&c.sources.blob_arena, ..raw)
		if int(ps.rev_id) < len(c.sources.revisions) {
			c.sources.revisions[ps.rev_id] = sub.Source_Revision{
				source_id     = ps.source_id,
				rev_id        = ps.rev_id,
				blake3_digest = sub.blake3_hash(raw),
				byte_len      = u32(len(raw)),
				is_current    = true,
				data_off      = off,
			}
		}
	}
}

@(private)
cold_rebuild_from_authority :: proc(b: ^Vault_Bridge) -> kv.Vault_Error {
	c := b.coord
	recs, err := kv.vault_list_current_resources(b.vault, context.allocator)
	if err != .None do return err
	defer kv.committed_revision_records_destroy(recs)

	if len(recs) == 0 {
		return .None
	}

	b.suppress_bedrock_commit = true
	defer { b.suppress_bedrock_commit = false }

	muts := make([dynamic]ing.Source_Mutation, 0, len(recs), context.allocator)
	defer delete(muts)
	raw_bufs := make([dynamic][]u8, 0, len(recs), context.allocator)
	defer {
		for rb in raw_bufs do delete(rb)
		delete(raw_bufs)
	}
	bc1_revs := make([dynamic]i64, 0, len(recs), context.allocator)
	defer delete(bc1_revs)
	ent_muts := make([dynamic]ing.Entity_Mutation, 0, 16, context.allocator)
	defer {
		for em in ent_muts {
			delete(em.canonical_name)
			for al in em.aliases do delete(al)
			delete(em.aliases)
		}
		delete(ent_muts)
	}
	alloc_strs := make([dynamic]string, 0, 16, context.temp_allocator)
	alloc_tgts := make([dynamic][]u32, 0, 16, context.temp_allocator)

	for rec in recs {
		if rec.kind == PHGX_MANIFEST_KIND || rec.resource_key == PHGX_MANIFEST_RESOURCE_KEY {
			continue
		}
		if rec.kind == ENTITY_REG_KIND || rec.resource_key == ENTITY_REG_RESOURCE_KEY {
			reg_raw, r_st := kv.vault_read_full(b.vault, rec.revision_id, .Require_Current, true)
			if r_st != .Ok do return .Digest_Mismatch
			defer delete(reg_raw)
			if !decode_entity_registry_into(reg_raw, c) do return .Corrupt_Frame_Magic
			// Extract Entity_Mutations so ingest_apply_mutations compiles Eyes & syncs entity nodes to working_graph!
			for eh, slot_i in c.registry.entities {
				slot := eye.Entity_Slot(slot_i)
				surfs := make([dynamic]string, 0, 4, context.temp_allocator)
				for s in c.registry.surfaces {
					if s.entity_slot == slot {
						append(&surfs, strings.clone(string(s.pattern)))
					}
				}
				has_approx := false
				for a in c.registry.approx_anchors {
					if c.registry.anchor_slots[a.slot_off] == slot {
						has_approx = true
						break
					}
				}
				canon := ""
				var_aliases: []string = nil
				if len(surfs) > 0 {
					canon = surfs[0]
					if len(surfs) > 1 {
						var_aliases = slice.clone(surfs[1:])
					}
				}
				append(&ent_muts, ing.Entity_Mutation{
					handle         = eh,
					canonical_name = canon,
					aliases        = var_aliases,
					add_approx     = has_approx,
				})
			}
			// Reset registry before passing ent_muts so ingest_apply_mutations populates slots cleanly without duplicates
			eye.registry_destroy(&c.registry)
			c.registry = eye.registry_init()
			continue
		}
		raw, r_st := kv.vault_read_full(b.vault, rec.revision_id, .Require_Current, true)
		if r_st != .Ok do return .Digest_Mismatch
		append(&raw_bufs, raw)
		append(&bc1_revs, rec.revision_id)
		sm := revision_to_source_mutation(b, rec, raw, &alloc_strs, &alloc_tgts)
		append(&muts, sm)
		b.reopen_reparsed_sources += 1
	}

	if len(muts) > 0 || len(ent_muts) > 0 {
		_, aerr := ing.ingest_apply_mutations(c, muts[:], nil, ent_muts[:])
		if aerr != .Ok do return .Io_Read_Failed
		for sm, i in muts {
			if ps, ok := c.part_states[sm.part_id]; ok {
				b.sub_rev_to_bc1_rev[ps.rev_id] = bc1_revs[i]
				b.bc1_rev_to_sub_rev[bc1_revs[i]] = ps.rev_id
			}
		}
	}

	sync_cohort_stamp_from_vault(b)
	_ = bridge_persist_derived(b)
	return .None
}

@(private)
try_warm_reopen :: proc(b: ^Vault_Bridge) -> (handled: bool, err: kv.Vault_Error) {
	c := b.coord
	binding := kv.vault_derived_binding(b.vault)
	if binding.bc1_commit_id == 0 {
		b.reopen_mode = .Fresh_Empty
		return true, .None
	}

	phgx_path := bridge_derived_phgx_path(b)
	defer delete(phgx_path)
	meta_path := bridge_derived_meta_path(b)
	defer delete(meta_path)

	if !os.exists(phgx_path) {
		b.reopen_mode = .Cold_Rebuild_Missing
		return false, .None
	}

	phgx_file, read_err := os.read_entire_file(phgx_path, context.allocator)
	if read_err != nil {
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}
	defer delete(phgx_file)

	if len(phgx_file) < size_of(kv.Derived_Cache_Header) + size_of(grp.PHGX_Header) {
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	hdr: kv.Derived_Cache_Header
	mem.copy(&hdr, raw_data(phgx_file), size_of(kv.Derived_Cache_Header))
	phgx_wire := phgx_file[size_of(kv.Derived_Cache_Header):]

	if hdr.magic != kv.DERIVED_MAGIC ||
	   hdr.kind != u32(kv.Derived_Cache_Kind.Pharos_Graph_Phgx) ||
	   hdr.schema_version != PHGX_DERIVED_SCHEMA_VER ||
	   hdr.vault_epoch != binding.vault_epoch ||
	   hdr.bc1_commit_id <= 0 ||
	   hdr.bc1_commit_id > binding.bc1_commit_id ||
	   sub.blake3_hash(phgx_wire) != hdr.payload_blake3 {
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	loaded_graph, phgx_err := grp.phgx_from_bytes_checked(phgx_wire)
	if phgx_err != .None {
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	// Verify PHGX_Header inside wire also matches Derived_Cache_Header (bc1_commit_id, vault_epoch)
	wire_cid, wire_ep, _, _ := decode_bc1_commit_id(loaded_graph.bc1_commit_id)
	if wire_cid != hdr.bc1_commit_id || wire_ep != hdr.vault_epoch || loaded_graph.vault_epoch != u64(hdr.vault_epoch) {
		grp.graph_destroy(&loaded_graph)
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	// Load companion warm-state metadata (required for incremental replay, also verified)
	if !os.exists(meta_path) {
		grp.graph_destroy(&loaded_graph)
		b.reopen_mode = .Cold_Rebuild_Missing
		return false, .None
	}
	meta_file, mread_err := os.read_entire_file(meta_path, context.allocator)
	if mread_err != nil {
		grp.graph_destroy(&loaded_graph)
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}
	defer delete(meta_file)

	if len(meta_file) < size_of(kv.Derived_Cache_Header) + 4 {
		grp.graph_destroy(&loaded_graph)
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	mhdr: kv.Derived_Cache_Header
	mem.copy(&mhdr, raw_data(meta_file), size_of(kv.Derived_Cache_Header))
	meta_payload := meta_file[size_of(kv.Derived_Cache_Header):]
	if mhdr.magic != kv.DERIVED_MAGIC ||
	   mhdr.schema_version != META_DERIVED_SCHEMA_VER ||
	   mhdr.bc1_commit_id != hdr.bc1_commit_id ||
	   mhdr.vault_epoch != hdr.vault_epoch ||
	   sub.blake3_hash(meta_payload) != mhdr.payload_blake3 {
		grp.graph_destroy(&loaded_graph)
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	view_meta, meta_ok := decode_warm_meta(b, meta_payload)
	if !meta_ok {
		grp.graph_destroy(&loaded_graph)
		b.corrupt_wire_rejected = true
		b.reopen_mode = .Cold_Rebuild_Corrupt
		return false, .None
	}

	// Install loaded graph cleanly into working_graph and active EBR slot 0 (0 source reparses!)
	grp.graph_destroy(&c.working_graph)
	c.working_graph = loaded_graph
	c.vault_epoch = loaded_graph.vault_epoch
	c.bc1_commit_id = loaded_graph.bc1_commit_id
	c.env_digest = loaded_graph.env_digest

	grp.graph_destroy(&c.ebr_slots[0].graph)
	c.ebr_slots[0].graph = ing.graph_clone(&c.working_graph)
	c.ebr_slots[0].meta = view_meta
	c.ebr_slots[0].retired = false
	sync.atomic_store(&c.active_ebr_slot, i32(0))
	b.last_commit_id = hdr.bc1_commit_id
	b.last_vault_epoch = hdr.vault_epoch

	// Case 2(a): Derived cache matches BC1 head -> 0 source reparses, 0 replays!
	if hdr.bc1_commit_id == binding.bc1_commit_id {
		b.reopen_mode = .Warm_Head_Match
		return true, .None
	}

	// Case 2(b): BC1 is ahead by N commits -> replay ONLY revisions committed since hdr.bc1_commit_id!
	delta_recs, d_err := kv.vault_list_revisions_since(b.vault, hdr.bc1_commit_id, false, context.allocator)
	if d_err != .None {
		return false, d_err
	}
	defer kv.committed_revision_records_destroy(delta_recs)

	b.suppress_bedrock_commit = true
	defer { b.suppress_bedrock_commit = false }

	muts := make([dynamic]ing.Source_Mutation, 0, len(delta_recs), context.allocator)
	defer delete(muts)
	raw_bufs := make([dynamic][]u8, 0, len(delta_recs), context.allocator)
	defer {
		for rb in raw_bufs do delete(rb)
		delete(raw_bufs)
	}
	bc1_revs := make([dynamic]i64, 0, len(delta_recs), context.allocator)
	defer delete(bc1_revs)
	alloc_strs := make([dynamic]string, 0, 16, context.temp_allocator)
	alloc_tgts := make([dynamic][]u32, 0, 16, context.temp_allocator)

	for rec in delta_recs {
		if rec.kind == PHGX_MANIFEST_KIND || rec.resource_key == PHGX_MANIFEST_RESOURCE_KEY {
			continue
		}
		if rec.kind == ENTITY_REG_KIND || rec.resource_key == ENTITY_REG_RESOURCE_KEY {
			reg_raw, r_st := kv.vault_read_full(b.vault, rec.revision_id, .Allow_Historical, true)
			if r_st != .Ok do return false, .Digest_Mismatch
			defer delete(reg_raw)
			_ = decode_entity_registry_into(reg_raw, c)
			b.reopen_replayed_commits += 1
			continue
		}
		pol: sub.Read_Policy = .Require_Current if rec.is_current else .Allow_Historical
		raw, r_st := kv.vault_read_full(b.vault, rec.revision_id, pol, true)
		if r_st != .Ok do return false, .Digest_Mismatch
		append(&raw_bufs, raw)
		append(&bc1_revs, rec.revision_id)
		sm := revision_to_source_mutation(b, rec, raw, &alloc_strs, &alloc_tgts)
		append(&muts, sm)
		b.reopen_replayed_commits += 1
		b.reopen_reparsed_sources += 1
	}

	if len(muts) > 0 {
		hydrate_sources_for_potential_dependents(b, muts[:])
		_, aerr := ing.ingest_apply_mutations(c, muts[:])
		if aerr != .Ok do return false, .Io_Read_Failed
		for sm, i in muts {
			if ps, ok := c.part_states[sm.part_id]; ok {
				b.sub_rev_to_bc1_rev[ps.rev_id] = bc1_revs[i]
				b.bc1_rev_to_sub_rev[bc1_revs[i]] = ps.rev_id
			}
		}
	}

	sync_cohort_stamp_from_vault(b)
	_ = bridge_persist_derived(b)
	b.reopen_mode = .Warm_Incremental_Replay
	return true, .None
}

// ── Public Bridge Lifecycle & Operations ─────────────────────────────────────

bridge_attach :: proc(
	v:         ^kv.Vault,
	owns_vault: bool = false,
	profile:   eye.Norm_Profile = .Pharos_Unicode_V3,
	rules:     []df2.Rule = nil,
	arena:     ^df2.Pattern_Arena = nil,
	scope_cfg: df2.Scope_Config = {},
) -> (^Vault_Bridge, kv.Vault_Error) {
	if v == nil do return nil, .Invalid_Argument

	b := new(Vault_Bridge)
	b.vault = v
	b.owns_vault = owns_vault
	b.sub_rev_to_bc1_rev = make(map[sub.Rev_Id]i64, 128)
	b.bc1_rev_to_sub_rev = make(map[i64]sub.Rev_Id, 128)
	b.part_to_res_key = make(map[u32]string, 128)
	b.res_key_to_part = make(map[string]u32, 128)

	bedrock := ing.Bedrock_Provider{
		user_data    = b,
		commit_proc  = bedrock_commit_proc,
		resolve_proc = bedrock_resolve_proc,
	}
	b.coord = ing.ingest_init(profile, rules, arena, scope_cfg, bedrock)

	handled, werr := try_warm_reopen(b)
	if werr != .None {
		bridge_destroy(b)
		return nil, werr
	}
	if !handled {
		cerr := cold_rebuild_from_authority(b)
		if cerr != .None {
			bridge_destroy(b)
			return nil, cerr
		}
	}
	return b, .None
}

bridge_open :: proc(
	cfg:       kv.Vault_Config,
	profile:   eye.Norm_Profile = .Pharos_Unicode_V3,
	rules:     []df2.Rule = nil,
	arena:     ^df2.Pattern_Arena = nil,
	scope_cfg: df2.Scope_Config = {},
) -> (^Vault_Bridge, kv.Vault_Error) {
	v, verr := kv.vault_open(cfg)
	if verr != .None do return nil, verr

	b, berr := bridge_attach(v, true, profile, rules, arena, scope_cfg)
	if berr != .None {
		kv.vault_close(v)
		return nil, berr
	}
	return b, .None
}

bridge_destroy :: proc(b: ^Vault_Bridge) {
	if b == nil do return
	if b.coord != nil {
		ing.ingest_destroy(b.coord)
		b.coord = nil
	}
	delete(b.sub_rev_to_bc1_rev)
	delete(b.bc1_rev_to_sub_rev)
	for _, rk in b.part_to_res_key do delete(rk)
	delete(b.part_to_res_key)
	delete(b.res_key_to_part)
	if b.owns_vault && b.vault != nil {
		kv.vault_close(b.vault)
		b.vault = nil
	}
	free(b)
}

bridge_apply_mutations :: proc(
	b:            ^Vault_Bridge,
	src_muts:     []ing.Source_Mutation = nil,
	alias_muts:   []ing.Alias_Mutation = nil,
	entity_muts:  []ing.Entity_Mutation = nil,
	env_changed:  bool = false,
	perm_bump:    bool = false,
	proposals:    []ing.External_Proposal = nil,
	decisions:    []ing.Durable_Decision = nil,
	fault:        ing.Publication_Fault = .None,
	published_ms: u64 = 0,
	actor:        string = "pharos-ingest",
	operation_id: string = "",
	summary:      string = "",
) -> (ing.Invalidation_Plan, ing.Pipeline_State_Error) {
	if b == nil || b.coord == nil do return {}, .Fault_Aborted

	b.pending_src_muts = src_muts
	b.pending_registry_dirty = len(entity_muts) > 0 || len(alias_muts) > 0
	b.pending_actor = actor
	b.pending_op_id = operation_id
	b.pending_summary = summary
	defer {
		b.pending_src_muts = nil
		b.pending_registry_dirty = false
		b.pending_actor = ""
		b.pending_op_id = ""
		b.pending_summary = ""
	}

	plan, err := ing.ingest_apply_mutations(
		b.coord, src_muts, alias_muts, entity_muts, env_changed, perm_bump,
		proposals, decisions, fault, published_ms,
	)
	if err == .Ok && len(b.coord.pinned_history) > 0 && fault != .Crash_After_Commit_Before_Watermark {
		_ = bridge_persist_derived(b)
	}
	return plan, err
}

// ── End-to-End Excerpt Resolution via Pharos-Graph -> Bedrock -> Kitsune-Vault ──

bridge_resolve_handle :: proc(
	b:      ^Vault_Bridge,
	handle: sub.Text_Handle,
	policy: sub.Read_Policy = .Require_Current,
) -> ([]u8, sub.Resolve_Status) {
	if b == nil || b.coord == nil || b.coord.bedrock.resolve_proc == nil {
		return nil, .Unbound
	}
	return b.coord.bedrock.resolve_proc(b.coord.bedrock.user_data, handle, policy)
}

bridge_resolved_spans_destroy :: proc(spans: []Bridge_Resolved_Span) {
	if spans == nil do return
	for s in spans {
		if s.text != nil do delete(s.text)
	}
	delete(spans)
}

bridge_resolve_edge_evidence :: proc(
	b:         ^Vault_Bridge,
	g:         ^grp.Pharos_Graph,
	eref:      grp.Edge_Ref,
	policy:    sub.Read_Policy = .Require_Current,
	allocator := context.allocator,
) -> ([]Bridge_Resolved_Span, bool) {
	if b == nil || g == nil do return nil, false
	ce: grp.CSR_Edge
	if eref.is_delta {
		if int(eref.id) >= len(g.delta_edges) do return nil, false
		ce = g.delta_edges[eref.id].edge
	} else {
		if int(eref.id) >= len(g.out_edges) do return nil, false
		ce = g.out_edges[eref.id]
	}
	if ce.ev_off == grp.NONE_U32 do return nil, true

	out := make([dynamic]Bridge_Resolved_Span, 0, 4, allocator)
	if (ce.flags & grp.EDGE_FLAG_MULTI_EV) == 0 {
		if int(ce.ev_off) < len(g.bindings) {
			bind := g.bindings[ce.ev_off]
			txt, st := bridge_resolve_handle(b, bind.handle, policy)
			append(&out, Bridge_Resolved_Span{
				binding_id = bind.binding_id,
				role       = bind.role,
				handle     = bind.handle,
				status     = st,
				text       = txt,
			})
		}
		return out[:], true
	}

	if int(ce.ev_off) < len(g.edge_ev_spans) {
		sp := g.edge_ev_spans[ce.ev_off]
		end := int(sp.offset) + int(sp.length)
		if end <= len(g.ev_links) {
			for bi in g.ev_links[sp.offset : end] {
				if int(bi) >= len(g.bindings) do continue
				bind := g.bindings[bi]
				txt, st := bridge_resolve_handle(b, bind.handle, policy)
				append(&out, Bridge_Resolved_Span{
					binding_id = bind.binding_id,
					role       = bind.role,
					handle     = bind.handle,
					status     = st,
					text       = txt,
				})
			}
		}
	}
	return out[:], true
}

bridge_resolve_node_evidence :: proc(
	b:         ^Vault_Bridge,
	g:         ^grp.Pharos_Graph,
	node_idx:  u32,
	policy:    sub.Read_Policy = .Require_Current,
	allocator := context.allocator,
) -> ([]Bridge_Resolved_Span, bool) {
	if b == nil || g == nil || int(node_idx) >= len(g.nodes) do return nil, false
	nd := g.nodes[node_idx]
	if nd.ev_len == 0 do return nil, true
	end := int(nd.ev_off) + int(nd.ev_len)
	if end > len(g.ev_links) do return nil, false

	out := make([dynamic]Bridge_Resolved_Span, 0, int(nd.ev_len), allocator)
	for bi in g.ev_links[nd.ev_off : end] {
		if int(bi) >= len(g.bindings) do continue
		bind := g.bindings[bi]
		txt, st := bridge_resolve_handle(b, bind.handle, policy)
		append(&out, Bridge_Resolved_Span{
			binding_id = bind.binding_id,
			role       = bind.role,
			handle     = bind.handle,
			status     = st,
			text       = txt,
		})
	}
	return out[:], true
}

// ── Parity Digests (Node / Edge / Hash Verification) ─────────────────────────

bridge_cohort_graph_digest :: proc(g: ^grp.Pharos_Graph) -> u64 {
	sc := grp.traversal_scratch_init(len(g.nodes) + 8, 2048); defer grp.traversal_scratch_destroy(&sc)
	res := grp.traversal_result_init(); defer grp.traversal_result_destroy(&res)

	mix :: #force_inline proc "contextless" (h, v: u64) -> u64 {
		return (h ~ v) * 1099511628211
	}
	h: u64 = 14695981039346656037
	h = mix(h, u64(g.live_nodes))
	h = mix(h, u64(g.live_edges))

	sids := make([dynamic]u64, 0, len(g.nodes), context.temp_allocator)
	for nd, idx in g.nodes {
		if !grp.node_is_dead(g, u32(idx)) {
			append(&sids, nd.stable_id)
		}
	}
	slice.sort(sids[:])

	for sid in sids {
		idx := g.stable_to_idx[sid]
		nd := g.nodes[idx]
		h = mix(h, sid)
		h = mix(h, nd.acl_mask)
		h = mix(h, u64(nd.flags))
		q := grp.get_string(g, nd.qualified)
		if len(q) > 0 {
			for inc_cand in ([2]bool{false, true}) {
				grp.pharos_call_graph(g, &sc, &res, q, .Outgoing, 1, 500, max(u64), inc_cand)
				h = mix(h, u64(len(res.edges)))
				for e in res.edges {
					h = mix(h, e.src_stable_id)
					h = mix(h, e.dst_stable_id)
					h = mix(h, u64(e.kind))
					h = mix(h, u64(e.certainty))
					h = mix(h, u64(e.flags))
				}
			}
		}
	}
	return h
}

bridge_canonical_graph_blake3 :: proc(g: ^grp.Pharos_Graph) -> [32]u8 {
	buf := make([dynamic]u8, 0, 4096, context.temp_allocator)
	bw_u32(&buf, g.live_nodes)
	bw_u32(&buf, g.live_edges)

	Node_Item :: struct {
		sid: u64,
		idx: u32,
	}
	nodes := make([dynamic]Node_Item, 0, len(g.nodes), context.temp_allocator)
	for nd, idx in g.nodes {
		if !grp.node_is_dead(g, u32(idx)) {
			append(&nodes, Node_Item{sid = nd.stable_id, idx = u32(idx)})
		}
	}
	slice.sort_by(nodes[:], proc(a, b: Node_Item) -> bool { return a.sid < b.sid })
	for it in nodes {
		nd := g.nodes[it.idx]
		bw_u64(&buf, nd.stable_id)
		bw_u64(&buf, nd.acl_mask)
		bw_u16(&buf, nd.kind)
		bw_u8(&buf, u8(nd.domain))
		bw_u8(&buf, nd.flags)
		bw_str(&buf, grp.get_string(g, nd.name))
		bw_str(&buf, grp.get_string(g, nd.qualified))
	}

	Edge_Item :: struct {
		src_sid:   u64,
		dst_sid:   u64,
		acl_mask:  u64,
		kind:      u16,
		certainty: u8,
		flags:     u8,
	}
	edges := make([dynamic]Edge_Item, 0, int(g.live_edges) + 8, context.temp_allocator)

	base_n := max(0, len(g.out_offsets) - 1)
	for u in 0 ..< base_n {
		if grp.node_is_dead(g, u32(u)) do continue
		su := g.nodes[u]
		for eid in g.out_offsets[u] ..< g.out_offsets[u + 1] {
			if grp.bitset_get(g.base_edge_dead[:], eid) do continue
			ce := g.out_edges[eid]
			if grp.node_is_dead(g, ce.target) do continue
			dv := g.nodes[ce.target]
			append(&edges, Edge_Item{
				src_sid   = su.stable_id,
				dst_sid   = dv.stable_id,
				acl_mask  = ce.acl_mask,
				kind      = ce.kind,
				certainty = u8(ce.certainty),
				flags     = ce.flags & ~grp.EDGE_FLAG_MULTI_EV,
			})
		}
	}
	for de, deid in g.delta_edges {
		if grp.bitset_get(g.delta_edge_dead[:], u32(deid)) do continue
		if grp.node_is_dead(g, de.src) || grp.node_is_dead(g, de.edge.target) do continue
		su := g.nodes[de.src]
		dv := g.nodes[de.edge.target]
		append(&edges, Edge_Item{
			src_sid   = su.stable_id,
			dst_sid   = dv.stable_id,
			acl_mask  = de.edge.acl_mask,
			kind      = de.edge.kind,
			certainty = u8(de.edge.certainty),
			flags     = de.edge.flags & ~grp.EDGE_FLAG_MULTI_EV,
		})
	}

	slice.sort_by(edges[:], proc(a, b: Edge_Item) -> bool {
		if a.src_sid != b.src_sid do return a.src_sid < b.src_sid
		if a.dst_sid != b.dst_sid do return a.dst_sid < b.dst_sid
		if a.kind != b.kind do return a.kind < b.kind
		if a.certainty != b.certainty do return a.certainty < b.certainty
		if a.flags != b.flags do return a.flags < b.flags
		return a.acl_mask < b.acl_mask
	})
	for e in edges {
		bw_u64(&buf, e.src_sid)
		bw_u64(&buf, e.dst_sid)
		bw_u64(&buf, e.acl_mask)
		bw_u16(&buf, e.kind)
		bw_u8(&buf, e.certainty)
		bw_u8(&buf, e.flags)
	}
	return sub.blake3_hash(buf[:])
}
