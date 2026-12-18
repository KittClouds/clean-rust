package orraea_recall

import "core:mem"
import "core:slice"
import "core:strings"
import om "../../orraea-memory/src"
import sy "../../syve/src"
import sw "../../syve-weave/src"
import fg "../../syve-forge/src"

ACL_BIT_SHARED    :: u64(1) << 0
ACL_BIT_SEALED    :: u64(1) << 1
ACL_PRIV_SLOT_MIN :: u8(2)
ACL_PRIV_SLOT_MAX :: u8(62)
ACL_BIT_OVERFLOW  :: u64(1) << 63

compute_doc_acl_u64 :: proc(
	dom_state: ^Domain_Recall_State,
	tier: om.Access_Tier,
	owner_principal_id: string,
) -> u64 {
	switch tier {
	case .Domain_Shared:
		return ACL_BIT_SHARED
	case .Sealed:
		return ACL_BIT_SEALED
	case .Private:
		slot, ok := dom_state.owner_acl_slots[owner_principal_id]
		if !ok {
			if dom_state.next_owner_slot < ACL_PRIV_SLOT_MIN {
				dom_state.next_owner_slot = ACL_PRIV_SLOT_MIN
			}
			if dom_state.next_owner_slot <= ACL_PRIV_SLOT_MAX {
				slot = dom_state.next_owner_slot
				dom_state.next_owner_slot += 1
			} else {
				slot = 63
			}
			dom_state.owner_acl_slots[strings.clone(owner_principal_id, dom_state.allocator)] = slot
		}
		return u64(1) << slot
	}
	return 0
}

compute_actor_acl_u64 :: proc(
	dom_state: ^Domain_Recall_State,
	principal_id: string,
	role: om.Member_Role,
) -> u64 {
	mask := ACL_BIT_SHARED
	if role == .Custodian {
		mask |= ACL_BIT_SEALED
	}
	if slot, ok := dom_state.owner_acl_slots[principal_id]; ok {
		mask |= (u64(1) << slot)
	}
	return mask
}

// ── Bitset Eligibility Helper ────────────────────────────────────────────────

bitset_ensure_zero :: proc(bs: ^[dynamic]u64, max_ext_id: u32) {
	words := int((max_ext_id >> 6) + 1)
	if cap(bs^) < words {
		resize(bs, words)
	} else {
		resize(bs, words)
	}
	for i in 0 ..< words do bs^[i] = 0
}

bitset_set :: #force_inline proc "contextless" (bs: []u64, id: u32) {
	w := int(id >> 6)
	if w < len(bs) {
		bs[w] |= (u64(1) << (id & 63))
	}
}

bitset_test :: #force_inline proc "contextless" (bs: []u64, id: u32) -> bool {
	if len(bs) == 0 do return true
	w := int(id >> 6)
	if w >= len(bs) do return false
	return (bs[w] & (u64(1) << (id & 63))) != 0
}

// ── Syve_Weave_Adapter (Ring 2 a020, Zero BM25, 94%-97% Block Skipping) ──────

Stored_Adapter_Doc :: struct {
	doc:       Lexical_Doc_Input,
	deleted:   bool,
}

Syve_Weave_Adapter :: struct {
	allocator:      mem.Allocator,
	name_str:       string,
	gen_id:         string,

	// Authoritative doc records indexed by ext_doc_id (grown on apply_delta)
	docs:           map[u32]Stored_Adapter_Doc,
	ordered_ids:    [dynamic]u32,
	tombstones:     [dynamic]u64,
	max_ext_doc_id: u32,

	// Frozen Ring 2 base index (immutable until compaction)
	has_base:       bool,
	base_idx:       sw.Weave_Index,
	base_doc_count: u32,

	// Fast O(delta) delta tier (avoiding full corpus rebuild on 1-doc mutations)
	has_delta:      bool,
	delta_idx:      sw.Weave_Index,
	delta_ids:      [dynamic]u32,
	delta_ws:       sw.Weave_Workspace,
	has_delta_ws:   bool,

	weights:        [sy.MAX_FIELDS]f32,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        sw.Coverage_Config,
}

@(private)
clone_lexical_doc_input :: proc(d: Lexical_Doc_Input, alloc: mem.Allocator) -> Lexical_Doc_Input {
	return Lexical_Doc_Input{
		ext_doc_id         = d.ext_doc_id,
		key                = om.Record_Key{
			domain_id = strings.clone(d.key.domain_id, alloc),
			local_id  = strings.clone(d.key.local_id, alloc),
		},
		revision_id        = strings.clone(d.revision_id, alloc),
		is_current         = d.is_current,
		family             = d.family,
		lifecycle          = d.lifecycle,
		access_tier        = d.access_tier,
		owner_principal_id = strings.clone(d.owner_principal_id, alloc),
		branch_id          = clone_optional_str(d.has_branch_id, d.branch_id, alloc),
		has_branch_id      = d.has_branch_id,
		holder_id          = clone_optional_str(d.has_holder_id, d.holder_id, alloc),
		has_holder_id      = d.has_holder_id,
		is_world_truth     = d.is_world_truth,
		disclosure_ordinal = d.disclosure_ordinal,
		has_disclosure_ord = d.has_disclosure_ord,
		temporal_min       = d.temporal_min,
		has_temporal_min   = d.has_temporal_min,
		temporal_max       = d.temporal_max,
		has_temporal_max   = d.has_temporal_max,
		resolution         = d.resolution,
		span               = d.span,
		title              = strings.clone(d.title, alloc),
		sig_heading        = strings.clone(d.sig_heading, alloc),
		contextual_keys    = strings.clone(d.contextual_keys, alloc),
		body_text          = strings.clone(d.body_text, alloc),
		speaker_or_author  = clone_optional_str(d.has_speaker, d.speaker_or_author, alloc),
		has_speaker        = d.has_speaker,
		acl_u64            = d.acl_u64,
	}
}

@(private)
destroy_lexical_doc_input :: proc(d: ^Lexical_Doc_Input, alloc: mem.Allocator) {
	if d == nil do return
	om.record_key_destroy(&d.key, alloc)
	delete(d.revision_id, alloc)
	delete(d.owner_principal_id, alloc)
	if d.has_branch_id do delete(d.branch_id, alloc)
	if d.has_holder_id do delete(d.holder_id, alloc)
	delete(d.title, alloc)
	delete(d.sig_heading, alloc)
	delete(d.contextual_keys, alloc)
	delete(d.body_text, alloc)
	if d.has_speaker do delete(d.speaker_or_author, alloc)
	d^ = {}
}

syve_weave_adapter_create :: proc(gen_id: string = "syve-weave-r2-e-zfbxq-ridf", allocator := context.allocator) -> ^Syve_Weave_Adapter {
	ad := new(Syve_Weave_Adapter, allocator)
	ad^ = Syve_Weave_Adapter{
		allocator   = allocator,
		name_str    = strings.clone("syve-weave-a020-R2_E_ZFBXQ_RIDF", allocator),
		gen_id      = strings.clone(gen_id, allocator),
		docs        = make(map[u32]Stored_Adapter_Doc, 256, allocator),
		ordered_ids = make([dynamic]u32, 0, 256, allocator),
		tombstones  = make([dynamic]u64, 16, allocator),
		delta_ids   = make([dynamic]u32, 0, 32, allocator),
		weights     = [sy.MAX_FIELDS]f32{2.0, 1.5, 2.0, 1.0}, // title, heading, contextual_keys, body
		scorer      = .ZF_BXQ_Plus,
		cov_cfg     = sw.COV_RIDF_LIN,
	}
	return ad
}

syve_weave_adapter_destroy :: proc(ad: ^Syve_Weave_Adapter) {
	if ad == nil do return
	alloc := ad.allocator
	if ad.has_base do sw.weave_index_destroy(&ad.base_idx)
	if ad.has_delta do sw.weave_index_destroy(&ad.delta_idx)
	if ad.has_delta_ws do sw.weave_workspace_destroy(&ad.delta_ws)
	for _, &sd in ad.docs {
		destroy_lexical_doc_input(&sd.doc, alloc)
	}
	delete(ad.docs)
	delete(ad.ordered_ids)
	delete(ad.tombstones)
	delete(ad.delta_ids)
	delete(ad.name_str, alloc)
	delete(ad.gen_id, alloc)
	free(ad, alloc)
}

syve_weave_adapter_vtable :: proc "contextless" () -> Lexical_Organ_VTable {
	return Lexical_Organ_VTable{
		name            = syve_adapter_name,
		generation_id   = syve_adapter_gen_id,
		apply_delta     = syve_adapter_apply_delta,
		query           = syve_adapter_query,
		reset_workspace = syve_adapter_reset_ws,
	}
}

syve_adapter_set_generation :: proc(ad: ^Syve_Weave_Adapter, gen_id: string) {
	if ad == nil do return
	delete(ad.gen_id, ad.allocator)
	ad.gen_id = strings.clone(gen_id, ad.allocator)
}

syve_adapter_name :: proc(ctx: rawptr) -> string {
	ad := (^Syve_Weave_Adapter)(ctx)
	return ad.name_str if ad != nil else "syve-weave"
}

syve_adapter_gen_id :: proc(ctx: rawptr) -> string {
	ad := (^Syve_Weave_Adapter)(ctx)
	return ad.gen_id if ad != nil else ""
}

syve_adapter_reset_ws :: proc(ctx: rawptr) {
	_ = ctx
}

@(private)
doc_to_weave_input :: proc(d: Lexical_Doc_Input) -> sw.Weave_Doc_Input {
	return sw.Weave_Doc_Input{
		ext_doc_id = d.ext_doc_id,
		acl_mask   = d.acl_u64 if d.acl_u64 != 0 else ACL_BIT_SHARED,
		fields     = [sy.MAX_FIELDS]string{
			d.title,
			d.sig_heading,
			d.contextual_keys,
			d.body_text,
		},
	}
}

@(private)
rebuild_base_from_live :: proc(ad: ^Syve_Weave_Adapter) {
	if ad.has_base {
		sw.weave_index_destroy(&ad.base_idx)
		ad.has_base = false
	}
	if ad.has_delta {
		sw.weave_index_destroy(&ad.delta_idx)
		ad.has_delta = false
	}
	clear(&ad.delta_ids)

	inputs := make([dynamic]sw.Weave_Doc_Input, 0, len(ad.ordered_ids), ad.allocator)
	defer delete(inputs)

	new_order := make([dynamic]u32, 0, len(ad.ordered_ids), ad.allocator)
	for id in ad.ordered_ids {
		if sd, ok := ad.docs[id]; ok && !sd.deleted {
			append(&inputs, doc_to_weave_input(sd.doc))
			append(&new_order, id)
		}
	}
	delete(ad.ordered_ids)
	ad.ordered_ids = new_order

	if len(inputs) > 0 {
		ad.base_idx = sw.weave_build_index(inputs[:], ad.weights, ad.scorer, sw.DEFAULT_WEAVE_BUILD_OPTIONS)
		ad.has_base = true
		ad.base_doc_count = u32(len(inputs))
	} else {
		ad.base_doc_count = 0
	}
	for &w in ad.tombstones do w = 0
}

@(private)
rebuild_delta_index :: proc(ad: ^Syve_Weave_Adapter) {
	if ad.has_delta {
		sw.weave_index_destroy(&ad.delta_idx)
		ad.has_delta = false
	}
	if len(ad.delta_ids) == 0 do return

	inputs := make([dynamic]sw.Weave_Doc_Input, 0, len(ad.delta_ids), ad.allocator)
	defer delete(inputs)
	for id in ad.delta_ids {
		if sd, ok := ad.docs[id]; ok && !sd.deleted {
			append(&inputs, doc_to_weave_input(sd.doc))
		}
	}
	if len(inputs) > 0 {
		ad.delta_idx = sw.weave_build_index(inputs[:], ad.weights, ad.scorer, sw.DEFAULT_WEAVE_BUILD_OPTIONS)
		ad.has_delta = true
		need_n := max(u32(64), u32(len(inputs)))
		if !ad.has_delta_ws || len(ad.delta_ws.doc_pos) < int(need_n) {
			if ad.has_delta_ws do sw.weave_workspace_destroy(&ad.delta_ws)
			ad.delta_ws = sw.weave_workspace_init(max(need_n, u32(256)), 1024, true)
			ad.has_delta_ws = true
		}
	}
}

syve_adapter_apply_delta :: proc(ctx: rawptr, upserts: []Lexical_Doc_Input, deletes: []u64) -> Recall_Error {
	ad := (^Syve_Weave_Adapter)(ctx)
	if ad == nil do return .Organ_Error
	alloc := ad.allocator

	for del_u64 in deletes {
		did := u32(del_u64)
		if sd, ok := &ad.docs[did]; ok {
			if !sd.deleted {
				sd.deleted = true
				bitset_set(ad.tombstones[:], did)
			}
		}
	}

	need_full := !ad.has_base && len(ad.ordered_ids) == 0
	for up in upserts {
		if up.ext_doc_id > ad.max_ext_doc_id {
			ad.max_ext_doc_id = up.ext_doc_id
		}
		need_words := int((ad.max_ext_doc_id >> 6) + 1)
		if len(ad.tombstones) < need_words {
			old_len := len(ad.tombstones)
			resize(&ad.tombstones, need_words)
			for wi in old_len ..< need_words do ad.tombstones[wi] = 0
		}

		if existing, ok := &ad.docs[up.ext_doc_id]; ok {
			destroy_lexical_doc_input(&existing.doc, alloc)
			existing.doc = clone_lexical_doc_input(up, alloc)
			existing.deleted = false
		} else {
			ad.docs[up.ext_doc_id] = Stored_Adapter_Doc{
				doc     = clone_lexical_doc_input(up, alloc),
				deleted = false,
			}
			append(&ad.ordered_ids, up.ext_doc_id)
		}

		if !need_full {
			// Mark old slot tombstoned if in base, queue into delta tier
			bitset_set(ad.tombstones[:], up.ext_doc_id)
			found := false
			for d_id in ad.delta_ids {
				if d_id == up.ext_doc_id {
					found = true
					break
				}
			}
			if !found do append(&ad.delta_ids, up.ext_doc_id)
		}
	}

	// Cold build or periodic delta compaction into main base index
	if need_full || len(ad.delta_ids) > max(128, int(ad.base_doc_count) / 4) {
		rebuild_base_from_live(ad)
		return .None
	}

	if len(upserts) > 0 || len(deletes) > 0 {
		rebuild_delta_index(ad)
	}
	return .None
}

syve_adapter_query :: proc(
	ctx:      rawptr,
	ws_raw:   rawptr,
	q:        Lexical_Query,
	acl_mask: []u64,
	out:      ^[dynamic]Lexical_Hit,
) -> Recall_Error {
	ad := (^Syve_Weave_Adapter)(ctx)
	ws := (^Recall_Workspace)(ws_raw)
	if ad == nil || ws == nil || out == nil do return .Invalid_Request
	clear(out)

	lim := q.limit if q.limit > 0 else 64

	// Empty query fallback: return eligible docs in deterministic ID order
	if len(strings.trim_space(q.query_text)) == 0 {
		for id in ad.ordered_ids {
			sd, ok := ad.docs[id]
			if !ok || sd.deleted do continue
			if q.acl_u64 != 0 && (sd.doc.acl_u64 & q.acl_u64) == 0 do continue
			if !bitset_test(acl_mask, id) do continue
			rk := len(out^) + 1
			append(out, doc_to_hit(sd.doc, 1.0 / f64(rk), rk))
			if len(out^) >= lim do break
		}
		return .None
	}

	// Collect hits from base (skipping tombstones) + delta tier
	seen_in_delta := len(ad.delta_ids) > 0 && ad.has_delta
	k_fetch := min(max(lim * 4, 256), max(64, len(ad.ordered_ids)))

	if ad.has_base && ad.base_idx.core.num_docs > 0 {
		wws := workspace_ensure_weave(ws, max(ad.base_doc_count, ad.base_idx.core.num_docs), max(k_fetch, 1024))
		_, _ = sw.weave_search_text(&ad.base_idx, wws, q.query_text, q.acl_u64, k_fetch, ad.scorer, ad.cov_cfg, .Group_Adaptive, &ws.syve_hits)
		for hit in ws.syve_hits {
			// Skip if overwritten/deleted in tombstone bitset
			if int(hit.doc_id >> 6) < len(ad.tombstones) {
				if (ad.tombstones[hit.doc_id >> 6] & (u64(1) << (hit.doc_id & 63))) != 0 {
					continue
				}
			}
			if !bitset_test(acl_mask, hit.doc_id) do continue
			if sd, ok := ad.docs[hit.doc_id]; ok && !sd.deleted {
				append(out, doc_to_hit(sd.doc, f64(hit.score), 0))
			}
		}
	}

	if seen_in_delta && ad.has_delta_ws && ad.delta_idx.core.num_docs > 0 {
		_, _ = sw.weave_search_text(&ad.delta_idx, &ad.delta_ws, q.query_text, q.acl_u64, k_fetch, ad.scorer, ad.cov_cfg, .Group_TAAT, &ws.syve_hits)
		for hit in ws.syve_hits {
			if !bitset_test(acl_mask, hit.doc_id) do continue
			if sd, ok := ad.docs[hit.doc_id]; ok && !sd.deleted {
				// Avoid duplicate if somehow already added
				dup := false
				for existing in out^ {
					if existing.ext_doc_id == hit.doc_id {
						dup = true
						break
					}
				}
				if !dup {
					append(out, doc_to_hit(sd.doc, f64(hit.score), 0))
				}
			}
		}
	}

	if len(out^) > 0 {
		slice.sort_by(out^[:], proc(a, b: Lexical_Hit) -> bool {
			if a.score != b.score do return a.score > b.score
			if a.key.local_id != b.key.local_id do return a.key.local_id < b.key.local_id
			return a.span.start < b.span.start
		})
		if len(out^) > lim {
			resize(out, lim)
		}
		for &h, i in out^ {
			h.rank = i + 1
		}
	}
	return .None
}

@(private)
doc_to_hit :: #force_inline proc(d: Lexical_Doc_Input, score: f64, rank: int) -> Lexical_Hit {
	return Lexical_Hit{
		ext_doc_id    = d.ext_doc_id,
		key           = d.key,
		revision_id   = d.revision_id,
		is_current    = d.is_current,
		branch_id     = d.branch_id,
		has_branch_id = d.has_branch_id,
		family        = d.family,
		lifecycle     = d.lifecycle,
		resolution    = d.resolution,
		span          = d.span,
		title         = d.title,
		speaker       = d.speaker_or_author,
		has_speaker   = d.has_speaker,
		temporal_min  = d.temporal_min,
		has_tmin      = d.has_temporal_min,
		temporal_max  = d.temporal_max,
		has_tmax      = d.has_temporal_max,
		score         = score,
		rank          = rank,
	}
}

// ── Syve_Forge_Adapter (SYVF02 Zero-Parse + B4_P8 Parallel Cold Build) ───────

Syve_Forge_Adapter :: struct {
	allocator:      mem.Allocator,
	name_str:       string,
	gen_id:         string,
	workers:        int,

	docs:           map[u32]Stored_Adapter_Doc,
	ordered_ids:    [dynamic]u32,
	tombstones:     [dynamic]u64,
	max_ext_doc_id: u32,

	has_base:       bool,
	base_idx:       fg.Forge_Index,
	base_doc_count: u32,

	has_delta:      bool,
	delta_idx:      fg.Forge_Index,
	delta_ids:      [dynamic]u32,
	delta_ws:       sw.Weave_Workspace,
	has_delta_ws:   bool,

	weights:        [sy.MAX_FIELDS]f32,
	scorer:         sy.Scorer_Kind,
	cov_cfg:        sw.Coverage_Config,
}

syve_forge_adapter_create :: proc(
	gen_id:    string = "syve-forge-syvf02-r2-e-zfbxq-ridf",
	workers:   int = 0,
	allocator := context.allocator,
) -> ^Syve_Forge_Adapter {
	ad := new(Syve_Forge_Adapter, allocator)
	ad^ = Syve_Forge_Adapter{
		allocator   = allocator,
		name_str    = strings.clone("syve-forge-syvf02-R2_E_ZFBXQ_RIDF", allocator),
		gen_id      = strings.clone(gen_id, allocator),
		workers     = workers,
		docs        = make(map[u32]Stored_Adapter_Doc, 256, allocator),
		ordered_ids = make([dynamic]u32, 0, 256, allocator),
		tombstones  = make([dynamic]u64, 16, allocator),
		delta_ids   = make([dynamic]u32, 0, 32, allocator),
		weights     = [sy.MAX_FIELDS]f32{2.0, 1.5, 2.0, 1.0},
		scorer      = .ZF_BXQ_Plus,
		cov_cfg     = sw.COV_RIDF_LIN,
	}
	return ad
}

syve_forge_adapter_destroy :: proc(ad: ^Syve_Forge_Adapter) {
	if ad == nil do return
	alloc := ad.allocator
	if ad.has_base do fg.forge_index_destroy(&ad.base_idx)
	if ad.has_delta do fg.forge_index_destroy(&ad.delta_idx)
	if ad.has_delta_ws do sw.weave_workspace_destroy(&ad.delta_ws)
	for _, &sd in ad.docs {
		destroy_lexical_doc_input(&sd.doc, alloc)
	}
	delete(ad.docs)
	delete(ad.ordered_ids)
	delete(ad.tombstones)
	delete(ad.delta_ids)
	delete(ad.name_str, alloc)
	delete(ad.gen_id, alloc)
	free(ad, alloc)
}

syve_forge_adapter_vtable :: proc "contextless" () -> Lexical_Organ_VTable {
	return Lexical_Organ_VTable{
		name            = syve_forge_adapter_name,
		generation_id   = syve_forge_adapter_gen_id,
		apply_delta     = syve_forge_adapter_apply_delta,
		query           = syve_forge_adapter_query,
		reset_workspace = syve_forge_adapter_reset_ws,
	}
}

syve_forge_adapter_set_generation :: proc(ad: ^Syve_Forge_Adapter, gen_id: string) {
	if ad == nil do return
	delete(ad.gen_id, ad.allocator)
	ad.gen_id = strings.clone(gen_id, ad.allocator)
}

syve_forge_adapter_name :: proc(ctx: rawptr) -> string {
	ad := (^Syve_Forge_Adapter)(ctx)
	return ad.name_str if ad != nil else "syve-forge-syvf02"
}

syve_forge_adapter_gen_id :: proc(ctx: rawptr) -> string {
	ad := (^Syve_Forge_Adapter)(ctx)
	return ad.gen_id if ad != nil else ""
}

syve_forge_adapter_reset_ws :: proc(ctx: rawptr) {
	_ = ctx
}

syve_forge_adapter_save_syvf02 :: proc(ad: ^Syve_Forge_Adapter, path: string) -> bool {
	if ad == nil || !ad.has_base do return false
	return fg.syvf02_save(&ad.base_idx, path, ad.workers)
}

syve_forge_adapter_open_syvf02 :: proc(ad: ^Syve_Forge_Adapter, path: string) -> fg.SYVF02_Error {
	if ad == nil do return .Io_Error
	fi, err := fg.syvf02_open(path, ad.workers)
	if err != .None do return err
	if ad.has_base do fg.forge_index_destroy(&ad.base_idx)
	ad.base_idx = fi
	ad.has_base = true
	ad.base_doc_count = fi.wi.core.num_docs
	return .None
}

@(private)
forge_rebuild_base_from_live :: proc(ad: ^Syve_Forge_Adapter) {
	if ad.has_base {
		fg.forge_index_destroy(&ad.base_idx)
		ad.has_base = false
	}
	if ad.has_delta {
		fg.forge_index_destroy(&ad.delta_idx)
		ad.has_delta = false
	}
	clear(&ad.delta_ids)

	inputs := make([dynamic]sw.Weave_Doc_Input, 0, len(ad.ordered_ids), ad.allocator)
	defer delete(inputs)

	new_order := make([dynamic]u32, 0, len(ad.ordered_ids), ad.allocator)
	for id in ad.ordered_ids {
		if sd, ok := ad.docs[id]; ok && !sd.deleted {
			append(&inputs, doc_to_weave_input(sd.doc))
			append(&new_order, id)
		}
	}
	delete(ad.ordered_ids)
	ad.ordered_ids = new_order

	if len(inputs) > 0 {
		ad.base_idx, _ = fg.b4_build_index(inputs[:], ad.weights, ad.scorer, ad.workers, sw.DEFAULT_WEAVE_BUILD_OPTIONS)
		ad.has_base = true
		ad.base_doc_count = u32(len(inputs))
	} else {
		ad.base_doc_count = 0
	}
	for &w in ad.tombstones do w = 0
}

@(private)
forge_rebuild_delta_index :: proc(ad: ^Syve_Forge_Adapter) {
	if ad.has_delta {
		fg.forge_index_destroy(&ad.delta_idx)
		ad.has_delta = false
	}
	if len(ad.delta_ids) == 0 do return

	inputs := make([dynamic]sw.Weave_Doc_Input, 0, len(ad.delta_ids), ad.allocator)
	defer delete(inputs)
	for id in ad.delta_ids {
		if sd, ok := ad.docs[id]; ok && !sd.deleted {
			append(&inputs, doc_to_weave_input(sd.doc))
		}
	}
	if len(inputs) > 0 {
		ad.delta_idx, _ = fg.b4_build_index(inputs[:], ad.weights, ad.scorer, 1, sw.DEFAULT_WEAVE_BUILD_OPTIONS)
		ad.has_delta = true
		need_n := max(u32(64), u32(len(inputs)))
		if !ad.has_delta_ws || len(ad.delta_ws.doc_pos) < int(need_n) {
			if ad.has_delta_ws do sw.weave_workspace_destroy(&ad.delta_ws)
			ad.delta_ws = sw.weave_workspace_init(max(need_n, u32(256)), 1024, true)
			ad.has_delta_ws = true
		}
	}
}

syve_forge_adapter_apply_delta :: proc(ctx: rawptr, upserts: []Lexical_Doc_Input, deletes: []u64) -> Recall_Error {
	ad := (^Syve_Forge_Adapter)(ctx)
	if ad == nil do return .Organ_Error
	alloc := ad.allocator

	for del_u64 in deletes {
		did := u32(del_u64)
		if sd, ok := &ad.docs[did]; ok {
			if !sd.deleted {
				sd.deleted = true
				bitset_set(ad.tombstones[:], did)
			}
		}
	}

	need_full := !ad.has_base && len(ad.ordered_ids) == 0
	for up in upserts {
		if up.ext_doc_id > ad.max_ext_doc_id {
			ad.max_ext_doc_id = up.ext_doc_id
		}
		need_words := int((ad.max_ext_doc_id >> 6) + 1)
		if len(ad.tombstones) < need_words {
			old_len := len(ad.tombstones)
			resize(&ad.tombstones, need_words)
			for wi in old_len ..< need_words do ad.tombstones[wi] = 0
		}

		if existing, ok := &ad.docs[up.ext_doc_id]; ok {
			destroy_lexical_doc_input(&existing.doc, alloc)
			existing.doc = clone_lexical_doc_input(up, alloc)
			existing.deleted = false
		} else {
			ad.docs[up.ext_doc_id] = Stored_Adapter_Doc{
				doc     = clone_lexical_doc_input(up, alloc),
				deleted = false,
			}
			append(&ad.ordered_ids, up.ext_doc_id)
		}

		if !need_full {
			bitset_set(ad.tombstones[:], up.ext_doc_id)
			found := false
			for d_id in ad.delta_ids {
				if d_id == up.ext_doc_id {
					found = true
					break
				}
			}
			if !found do append(&ad.delta_ids, up.ext_doc_id)
		}
	}

	if need_full || len(ad.delta_ids) > max(128, int(ad.base_doc_count) / 4) {
		forge_rebuild_base_from_live(ad)
		return .None
	}

	if len(upserts) > 0 || len(deletes) > 0 {
		forge_rebuild_delta_index(ad)
	}
	return .None
}

syve_forge_adapter_query :: proc(
	ctx:      rawptr,
	ws_raw:   rawptr,
	q:        Lexical_Query,
	acl_mask: []u64,
	out:      ^[dynamic]Lexical_Hit,
) -> Recall_Error {
	ad := (^Syve_Forge_Adapter)(ctx)
	ws := (^Recall_Workspace)(ws_raw)
	if ad == nil || ws == nil || out == nil do return .Invalid_Request
	clear(out)

	lim := q.limit if q.limit > 0 else 64

	if len(strings.trim_space(q.query_text)) == 0 {
		for id in ad.ordered_ids {
			sd, ok := ad.docs[id]
			if !ok || sd.deleted do continue
			if q.acl_u64 != 0 && (sd.doc.acl_u64 & q.acl_u64) == 0 do continue
			if !bitset_test(acl_mask, id) do continue
			rk := len(out^) + 1
			append(out, doc_to_hit(sd.doc, 1.0 / f64(rk), rk))
			if len(out^) >= lim do break
		}
		return .None
	}

	seen_in_delta := len(ad.delta_ids) > 0 && ad.has_delta
	k_mult := 16 if len(acl_mask) > 0 else 4
	k_fetch := min(max(lim * k_mult, 256), max(64, len(ad.ordered_ids)))

	if ad.has_base && ad.base_idx.wi.core.num_docs > 0 {
		wws := workspace_ensure_weave(ws, max(ad.base_doc_count, ad.base_idx.wi.core.num_docs), max(k_fetch, 1024))
		_, _ = fg.forge_search_text(&ad.base_idx, wws, q.query_text, q.acl_u64, k_fetch, ad.scorer, ad.cov_cfg, .Group_Adaptive, &ws.syve_hits)
		for hit in ws.syve_hits {
			if int(hit.doc_id >> 6) < len(ad.tombstones) {
				if (ad.tombstones[hit.doc_id >> 6] & (u64(1) << (hit.doc_id & 63))) != 0 {
					continue
				}
			}
			if !bitset_test(acl_mask, hit.doc_id) do continue
			if sd, ok := ad.docs[hit.doc_id]; ok && !sd.deleted {
				append(out, doc_to_hit(sd.doc, f64(hit.score), 0))
			}
		}
	}

	if seen_in_delta && ad.has_delta_ws && ad.delta_idx.wi.core.num_docs > 0 {
		_, _ = fg.forge_search_text(&ad.delta_idx, &ad.delta_ws, q.query_text, q.acl_u64, k_fetch, ad.scorer, ad.cov_cfg, .Group_TAAT, &ws.syve_hits)
		for hit in ws.syve_hits {
			if !bitset_test(acl_mask, hit.doc_id) do continue
			if sd, ok := ad.docs[hit.doc_id]; ok && !sd.deleted {
				dup := false
				for existing in out^ {
					if existing.ext_doc_id == hit.doc_id {
						dup = true
						break
					}
				}
				if !dup {
					append(out, doc_to_hit(sd.doc, f64(hit.score), 0))
				}
			}
		}
	}

	if len(out^) > 0 {
		slice.sort_by(out^[:], proc(a, b: Lexical_Hit) -> bool {
			if a.score != b.score do return a.score > b.score
			if a.key.local_id != b.key.local_id do return a.key.local_id < b.key.local_id
			return a.span.start < b.span.start
		})
		if len(out^) > lim {
			resize(out, lim)
		}
		for &h, i in out^ {
			h.rank = i + 1
		}
	}
	return .None
}
