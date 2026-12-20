package pharos_eyes

import "core:slice"
import sub "../../pharos-substrate/src"
import df1 "../../dragonfly-x/src"
import df2 "../../dragonfly-spanner/src"
import cx  "../../chrysalis-x/src"

@(private)
fnv1a64_bytes :: proc "contextless" (seed: u64, data: []u8) -> u64 {
	h := seed
	for b in data {
		h ~= u64(b)
		h *= 1099511628211
	}
	return h
}

@(private)
pair_hash64 :: proc "contextless" (slot: Entity_Slot, data: []u8) -> u64 {
	h: u64 = 14695981039346656037
	s := u32(slot)
	for shift in 0 ..< 4 {
		h ~= u64((s >> u32(shift * 8)) & 0xFF)
		h *= 1099511628211
	}
	h ~= 0xFF
	h *= 1099511628211
	return fnv1a64_bytes(h, data)
}

@(private)
append_u8 :: proc(buf: ^[dynamic]u8, v: u8) {
	append(buf, v)
}

@(private)
append_u32_le :: proc(buf: ^[dynamic]u8, v: u32) {
	append(buf, u8(v), u8(v >> 8), u8(v >> 16), u8(v >> 24))
}

@(private)
append_u64_le :: proc(buf: ^[dynamic]u8, v: u64) {
	for sh in 0 ..< 8 {
		append(buf, u8(v >> u32(sh * 8)))
	}
}

@(private)
serialize_pat_node :: proc(buf: ^[dynamic]u8, arena: ^df2.Pattern_Arena, pid: df2.Pat_Id) {
	if pid == df2.PAT_INVALID || int(pid) >= len(arena.nodes) {
		append_u8(buf, 0xFF)
		return
	}
	n := arena.nodes[pid]
	append_u8(buf, u8(n.kind))
	append_u8(buf, n.u8_arg)
	append_u8(buf, u8(n.boundary))
	append_u32_le(buf, n.u32_arg)
	append_u32_le(buf, n.min_cnt)
	append_u32_le(buf, n.max_cnt)
	append_u64_le(buf, n.forbidden_classes)
	if n.kind == .Seq || n.kind == .Alt {
		append_u32_le(buf, n.items_len)
		if n.items_len > 0 {
			for item in arena.lists[n.items_off : n.items_off + n.items_len] {
				serialize_pat_node(buf, arena, item)
			}
		}
	} else {
		if n.child_a != df2.PAT_INVALID && (n.kind == .Optional || n.kind == .Repeat || n.kind == .Capture || n.kind == .Same_Scope || n.kind == .Unordered || n.kind == .Not_Contains || n.kind == .Bind) {
			serialize_pat_node(buf, arena, n.child_a)
		}
		if n.child_b != df2.PAT_INVALID && (n.kind == .Unordered || n.kind == .Not_Contains) {
			serialize_pat_node(buf, arena, n.child_b)
		}
	}
}

// ── Authority Registry Management ────────────────────────────────────────────

registry_init :: proc() -> Authority_Registry {
	return Authority_Registry{
		entities         = make([dynamic]Entity_Handle, 0, 64),
		alias_counts     = make([dynamic]u16, 0, 64),
		surfaces         = make([dynamic]Admitted_Surface, 0, 128),
		surface_arena    = make([dynamic]u8, 0, 4096),
		seen_entity_surf = make(map[u64]struct{}, 128),
		approx_anchors   = make([dynamic]Approx_Anchor, 0, 64),
		anchor_seen      = make(map[u64]u32, 64),
		anchor_slots     = make([dynamic]Entity_Slot, 0, 64),
	}
}

registry_destroy :: proc(reg: ^Authority_Registry) {
	if reg == nil do return
	delete(reg.entities)
	delete(reg.alias_counts)
	delete(reg.surfaces)
	delete(reg.surface_arena)
	delete(reg.seen_entity_surf)
	delete(reg.approx_anchors)
	delete(reg.anchor_seen)
	delete(reg.anchor_slots)
	reg^ = {}
}

registry_add_entity :: proc(reg: ^Authority_Registry, handle: Entity_Handle) -> Entity_Slot {
	slot := Entity_Slot(len(reg.entities))
	append(&reg.entities, handle)
	append(&reg.alias_counts, 0)
	return slot
}

registry_update_entity_metadata :: proc(reg: ^Authority_Registry, slot: Entity_Slot, handle: Entity_Handle) -> bool {
	if int(slot) >= len(reg.entities) do return false
	reg.entities[slot] = handle
	return true
}

// Admit one exact surface pattern for an entity under explicit profile rules.
// Multiple entities may admit the same surface bytes (resolved cleanly in Eye I bucket pools).
registry_admit_surface :: proc(
	reg:     ^Authority_Registry,
	slot:    Entity_Slot,
	surface: string,
	profile: Norm_Profile = .Alex_Surface_V1,
) -> Surface_Refusal {
	if int(slot) >= len(reg.entities) {
		return .Entity_Not_Found
	}
	if reg.alias_counts[slot] >= MAX_ALIASES_PER_ENTITY {
		return .Too_Many_Aliases
	}
	if len(reg.surfaces) >= MAX_ADMITTED_KEYS {
		return .Store_Full
	}

	tmp_pat := make([dynamic]u8, 0, len(surface) + 8, context.temp_allocator)
	tmp_pk  := make([dynamic]u8, 0, len(surface) + 8, context.temp_allocator)
	ref := admit_surface(surface, profile, &tmp_pat, &tmp_pk)
	if ref != .None {
		return ref
	}

	key_h := pair_hash64(slot, tmp_pat[:])
	// Verify no collision duplicate for same (slot, pattern)
	if key_h in reg.seen_entity_surf {
		for existing in reg.surfaces {
			if existing.entity_slot == slot && slice.equal(existing.pattern, tmp_pat[:]) {
				return .Duplicate_Surface
			}
		}
	}
	reg.seen_entity_surf[key_h] = {}

	// Note: store slices via offsets by backing onto arena, keeping slice views updated only after no reallocation?
	// Wait: dynamic array surface_arena could reallocate! Store via raw offsets OR allocate final slices?
	// Better: store offsets inside pattern/phrase_key? No, `Admitted_Surface.pattern: []u8`!
	// If surface_arena grows, old `[]u8` pointers inside `reg.surfaces` would dangle if pointing into arena!
	// Wait: we MUST store exact offsets or avoid dangling slices! Look: if we reserve or store slice rebuilt on compile,
	// OR store `(off, len)` — wait: `Admitted_Surface` has `pattern: []u8, phrase_key: []u8`!
	// If `surface_arena` never moves OR we re-slice from `surface_arena`? Wait: if we store offsets in `anchor_slots`? No,
	// we can store pattern/phrase_key ONLY inside a chunked/non-moving buffer OR re-point slices whenever `surface_arena` reallocates, OR check `cap` before append and re-base!
	old_base := raw_data(reg.surface_arena)
	pat_off := len(reg.surface_arena)
	append(&reg.surface_arena, ..tmp_pat[:])
	pk_off := len(reg.surface_arena)
	append(&reg.surface_arena, ..tmp_pk[:])
	new_base := raw_data(reg.surface_arena)
	if old_base != nil && new_base != old_base {
		// Rebase existing pattern/phrase_key slices inside reg.surfaces
		delta := uintptr(new_base) - uintptr(old_base)
		for &s in reg.surfaces {
			if len(s.pattern) > 0 {
				p := uintptr(raw_data(s.pattern)) + delta
				s.pattern = (([^]u8)(p))[:len(s.pattern)]
			}
			if len(s.phrase_key) > 0 {
				pk := uintptr(raw_data(s.phrase_key)) + delta
				s.phrase_key = (([^]u8)(pk))[:len(s.phrase_key)]
			}
		}
	}

	append(&reg.surfaces, Admitted_Surface{
		entity_slot = slot,
		pattern     = reg.surface_arena[pat_off : pat_off + len(tmp_pat)],
		phrase_key  = reg.surface_arena[pk_off : pk_off + len(tmp_pk)],
		scope_id    = reg.entities[slot].scope_id,
	})
	reg.alias_counts[slot] += 1
	return .None
}

// Admit one normalized anchor into Eye III (Chrysalis-X Shifted-Cut).
registry_add_approx_anchor :: proc(
	reg:     ^Authority_Registry,
	slot:    Entity_Slot,
	surface: string,
	profile: Norm_Profile = .Alex_Surface_V1,
) -> Surface_Refusal {
	if int(slot) >= len(reg.entities) {
		return .Entity_Not_Found
	}
	tmp_pat := make([dynamic]u8, 0, len(surface) + 8, context.temp_allocator)
	normalize_into(transmute([]u8)surface, profile, &tmp_pat)
	if len(tmp_pat) == 0 {
		return .Empty
	}
	if len(tmp_pat) > MAX_SURFACE_BYTES {
		return .Too_Long
	}

	pair_h := pair_hash64(slot, tmp_pat[:])
	if _, ok := reg.anchor_seen[pair_h]; ok {
		for a in reg.approx_anchors {
			existing := reg.surface_arena[a.key_off : a.key_off + a.key_len]
			if reg.anchor_slots[a.slot_off] == slot && slice.equal(existing, tmp_pat[:]) {
				return .Duplicate_Surface
			}
		}
	}

	old_base := raw_data(reg.surface_arena)
	key_off := u32(len(reg.surface_arena))
	append(&reg.surface_arena, ..tmp_pat[:])
	new_base := raw_data(reg.surface_arena)
	if old_base != nil && new_base != old_base {
		delta := uintptr(new_base) - uintptr(old_base)
		for &s in reg.surfaces {
			if len(s.pattern) > 0 {
				s.pattern = (([^]u8)(uintptr(raw_data(s.pattern)) + delta))[:len(s.pattern)]
			}
			if len(s.phrase_key) > 0 {
				s.phrase_key = (([^]u8)(uintptr(raw_data(s.phrase_key)) + delta))[:len(s.phrase_key)]
			}
		}
	}

	slot_idx := u32(len(reg.anchor_slots))
	append(&reg.anchor_slots, slot)
	anchor_idx := u32(len(reg.approx_anchors))
	append(&reg.approx_anchors, Approx_Anchor{
		key_off  = key_off,
		key_len  = u32(len(tmp_pat)),
		slot_off = slot_idx,
		slot_len = 1,
	})
	reg.anchor_seen[pair_h] = anchor_idx
	return .None
}

// ── Component BLAKE3 Digests ─────────────────────────────────────────────────

compute_component_digests :: proc(
	reg:       ^Authority_Registry,
	profile:   Norm_Profile,
	rules:     []df2.Rule,
	arena:     ^df2.Pattern_Arena,
	scope_cfg: df2.Scope_Config,
) -> (auth_d, lex_d, approx_d, rules_d: [32]u8) {
	buf := make([dynamic]u8, 0, 4096, context.temp_allocator)

	// 1. Authority metadata digest
	clear(&buf)
	append_u32_le(&buf, u32(len(reg.entities)))
	for h in reg.entities {
		append_u32_le(&buf, h.authority_ns)
		append_u32_le(&buf, h.scope_id)
		append_u64_le(&buf, h.entity_id)
		append_u64_le(&buf, h.acl_mask)
		append_u8(&buf, u8(h.kind))
		append_u8(&buf, u8(1 if h.quarantined else 0))
		append_u8(&buf, h.class_bit)
	}
	auth_d = sub.blake3_hash(buf[:])

	// 2. Lexicon (Eye I) digest
	clear(&buf)
	append_u8(&buf, u8(profile))
	append_u32_le(&buf, u32(len(reg.surfaces)))
	for s in reg.surfaces {
		append_u32_le(&buf, u32(s.entity_slot))
		append_u32_le(&buf, u32(len(s.pattern)))
		append(&buf, ..s.pattern)
		append_u32_le(&buf, u32(len(s.phrase_key)))
		append(&buf, ..s.phrase_key)
	}
	lex_d = sub.blake3_hash(buf[:])

	// 3. Approx (Eye III) digest
	clear(&buf)
	append_u8(&buf, u8(profile))
	append_u32_le(&buf, u32(len(reg.approx_anchors)))
	for a in reg.approx_anchors {
		append_u32_le(&buf, u32(reg.anchor_slots[a.slot_off]))
		append_u32_le(&buf, a.key_len)
		append(&buf, ..reg.surface_arena[a.key_off : a.key_off + a.key_len])
	}
	approx_d = sub.blake3_hash(buf[:])

	// 4. Rules (Eye II) digest
	clear(&buf)
	append_u8(&buf, u8(1 if scope_cfg.enabled else 0))
	append_u8(&buf, scope_cfg.open_class)
	append_u8(&buf, scope_cfg.close_class)
	append_u32_le(&buf, u32(len(rules)))
	if arena != nil {
		for r in rules {
			append_u32_le(&buf, r.id)
			serialize_pat_node(&buf, arena, r.pattern)
		}
	}
	rules_d = sub.blake3_hash(buf[:])
	return
}

// ── Incremental Compile & Component Reuse ──────────────────────────────────────

@(private)
build_unicode_word_lut :: proc "contextless" () -> [256]u8 {
	lut: [256]u8
	for c in 0 ..< 256 {
		if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c >= 0x80 {
			lut[c] = 1
		}
	}
	return lut
}

@(private)
UNICODE_WORD_LUT := build_unicode_word_lut()

@(private)
eye1_lookup_or_intern :: proc(gen: ^Compiled_Generation, pat: []u8) -> (pat_id: u32, is_new: bool) {
	h := fnv1a64_bytes(14695981039346656037, pat)
	cur, ok := gen.eye1_hash_head[h]
	if ok {
		for cur >= 0 {
			off := gen.eye1_pat_offs[cur]
			plen := gen.eye1_pat_lens[cur]
			if slice.equal(gen.eye1_pat_arena[off : off + plen], pat) {
				return u32(cur), false
			}
			cur = gen.eye1_pat_next[cur]
		}
	}
	new_id := u32(len(gen.eye1_pat_offs))
	poff := u32(len(gen.eye1_pat_arena))
	append(&gen.eye1_pat_arena, ..pat)
	append(&gen.eye1_pat_offs, poff)
	append(&gen.eye1_pat_lens, u32(len(pat)))
	old_head := cur if ok else -1
	append(&gen.eye1_pat_next, old_head)
	gen.eye1_hash_head[h] = i32(new_id)
	return new_id, true
}

@(private)
eye1_move_from_prev :: proc(dst, src: ^Compiled_Generation) {
	dst.eye1 = src.eye1
	dst.eye1_buckets = src.eye1_buckets
	dst.eye1_slot_pool = src.eye1_slot_pool
	dst.eye1_delta = src.eye1_delta
	dst.eye1_surface_count = src.eye1_surface_count
	dst.eye1_reg_ptr = src.eye1_reg_ptr
	dst.eye1_pat_arena = src.eye1_pat_arena
	dst.eye1_pat_offs = src.eye1_pat_offs
	dst.eye1_pat_lens = src.eye1_pat_lens
	dst.eye1_pat_next = src.eye1_pat_next
	dst.eye1_hash_head = src.eye1_hash_head

	src.eye1 = {}
	src.eye1_buckets = nil
	src.eye1_slot_pool = nil
	src.eye1_delta = nil
	src.eye1_surface_count = 0
	src.eye1_reg_ptr = nil
	src.eye1_pat_arena = nil
	src.eye1_pat_offs = nil
	src.eye1_pat_lens = nil
	src.eye1_pat_next = nil
	src.eye1_hash_head = nil
	src.eye1_moved = true
}

generation_destroy :: proc(gen: ^Compiled_Generation) {
	if gen == nil do return
	if len(gen.entities) > 0 {
		delete(gen.entities)
	}
	if !gen.eye1_moved {
		df1.automaton_destroy(&gen.eye1)
		if gen.eye1_delta != nil {
			df1.dyn_destroy(gen.eye1_delta)
			free(gen.eye1_delta)
		}
		delete(gen.eye1_buckets)
		delete(gen.eye1_slot_pool)
		delete(gen.eye1_pat_arena)
		delete(gen.eye1_pat_offs)
		delete(gen.eye1_pat_lens)
		delete(gen.eye1_pat_next)
		delete(gen.eye1_hash_head)
	}
	if !gen.eye2_moved {
		df2.program_destroy(&gen.eye2)
	}
	if len(gen.rule_arena_owned.nodes) > 0 || len(gen.rule_arena_owned.lists) > 0 {
		df2.pat_arena_destroy(&gen.rule_arena_owned)
	}
	if !gen.eye3_moved {
		cx.sc_destroy(&gen.eye3)
		if len(gen.eye3_buckets) > 0 do delete(gen.eye3_buckets)
		if len(gen.eye3_slot_pool) > 0 do delete(gen.eye3_slot_pool)
		if len(gen.eye3_str_off) > 0 do delete(gen.eye3_str_off)
		if len(gen.eye3_str_len) > 0 do delete(gen.eye3_str_len)
		if len(gen.eye3_str_arena) > 0 do delete(gen.eye3_str_arena)
	}
	gen^ = {}
}

eyes_compile_or_reuse :: proc(
	reg:            ^Authority_Registry,
	profile:        Norm_Profile,
	rules:          []df2.Rule,
	arena:          ^df2.Pattern_Arena,
	scope_cfg:      df2.Scope_Config = {},
	prev:           ^Compiled_Generation = nil,
	generation_id:  u64 = 1,
) -> (gen: Compiled_Generation, stats: Compile_Reuse_Stats, ok: bool) {
	auth_d, lex_d, approx_d, rules_d := compute_component_digests(reg, profile, rules, arena, scope_cfg)

	gen.generation_id = generation_id
	gen.profile = profile
	gen.authority_digest = auth_d
	gen.lexicon_digest = lex_d
	gen.approx_digest = approx_d
	gen.rules_digest = rules_d

	// Copy entity handles snapshot
	if len(reg.entities) > 0 {
		gen.entities = make([]Entity_Handle, len(reg.entities))
		copy(gen.entities, reg.entities[:])
	}

	// ── Eye I: Dragonfly-X Lexicon (Full Reuse or Incremental Bentley-Saxe Delta) ──
	can_delta_append := prev != nil && !prev.eye1_moved && prev.profile == profile &&
	                    prev.eye1_reg_ptr == reg && prev.eye1_surface_count > 0 &&
	                    len(reg.surfaces) > int(prev.eye1_surface_count) &&
	                    (len(reg.surfaces) - int(prev.eye1_surface_count)) <= 4096

	if prev != nil && !prev.eye1_moved && prev.profile == profile && prev.lexicon_digest == lex_d {
		eye1_move_from_prev(&gen, prev)
		stats.reused_eye1 = true
	} else if can_delta_append {
		prev_surf_n := int(prev.eye1_surface_count)
		eye1_move_from_prev(&gen, prev)
		if gen.eye1_delta == nil {
			opts := df1.DEFAULT_BUILD_OPTIONS
			opts.custom_word_lut = &UNICODE_WORD_LUT
			gen.eye1_delta = new(df1.Dynamic_Dragonfly)
			gen.eye1_delta^ = df1.dyn_init(df1.DEFAULT_LIMITS, opts)
		} else {
			gen.eye1_delta.opts.custom_word_lut = &UNICODE_WORD_LUT
		}

		for si in prev_surf_n ..< len(reg.surfaces) {
			s := reg.surfaces[si]
			pat_id, is_new := eye1_lookup_or_intern(&gen, s.pattern)
			if is_new {
				off := u32(len(gen.eye1_slot_pool))
				append(&gen.eye1_slot_pool, s.entity_slot)
				append(&gen.eye1_buckets, Surface_Bucket{off = off, len = 1})
				if berr := df1.dyn_insert(gen.eye1_delta, s.pattern, pat_id, .Both_Word); berr.status != .Ok {
					generation_destroy(&gen)
					return {}, {}, false
				}
			} else {
				// Copy bucket slice to tail + append extra Entity_Slot in O(bucket_len)
				old_b := gen.eye1_buckets[pat_id]
				new_off := u32(len(gen.eye1_slot_pool))
				for k in u32(0) ..< old_b.len {
					slot_v := gen.eye1_slot_pool[old_b.off + k]
					append(&gen.eye1_slot_pool, slot_v)
				}
				append(&gen.eye1_slot_pool, s.entity_slot)
				gen.eye1_buckets[pat_id] = Surface_Bucket{off = new_off, len = old_b.len + 1}
			}
		}
		if ferr := df1.dyn_flush_dirty(gen.eye1_delta); ferr.status != .Ok {
			generation_destroy(&gen)
			return {}, {}, false
		}
		gen.eye1_surface_count = u32(len(reg.surfaces))
		gen.eye1_reg_ptr = reg
	} else {
		n_surf := len(reg.surfaces)
		gen.eye1_reg_ptr = reg
		gen.eye1_surface_count = u32(n_surf)
		if n_surf > 0 {
			gen.eye1_pat_arena = make([dynamic]u8, 0, n_surf * 10)
			gen.eye1_pat_offs = make([dynamic]u32, 0, n_surf)
			gen.eye1_pat_lens = make([dynamic]u32, 0, n_surf)
			gen.eye1_pat_next = make([dynamic]i32, 0, n_surf)
			gen.eye1_hash_head = make(map[u64]i32, n_surf * 2)

			slot_head := make([dynamic]i32, 0, n_surf, context.temp_allocator)
			slot_cnt  := make([dynamic]u32, 0, n_surf, context.temp_allocator)
			slot_next := make([]i32, n_surf, context.temp_allocator)

			for s, si in reg.surfaces {
				pat_id, is_new := eye1_lookup_or_intern(&gen, s.pattern)
				if is_new {
					append(&slot_head, -1)
					append(&slot_cnt, 0)
				}
				slot_next[si] = slot_head[pat_id]
				slot_head[pat_id] = i32(si)
				slot_cnt[pat_id] += 1
			}

			n_uniq := len(gen.eye1_pat_offs)
			df1_pats := make([]df1.Pattern, n_uniq, context.temp_allocator)
			for i in 0 ..< n_uniq {
				off := gen.eye1_pat_offs[i]
				plen := gen.eye1_pat_lens[i]
				df1_pats[i] = df1.Pattern{
					bytes = gen.eye1_pat_arena[off : off + plen],
					id    = u32(i),
					rule  = .Both_Word,
				}
			}

			opts := df1.DEFAULT_BUILD_OPTIONS
			opts.custom_word_lut = &UNICODE_WORD_LUT
			aut, berr := df1.build_automaton(df1_pats, df1.DEFAULT_LIMITS, opts)
			if berr.status != .Ok {
				generation_destroy(&gen)
				return {}, {}, false
			}
			gen.eye1 = aut
			gen.eye1_buckets = make([dynamic]Surface_Bucket, n_uniq)
			gen.eye1_slot_pool = make([dynamic]Entity_Slot, n_surf)

			off: u32 = 0
			for i in 0 ..< n_uniq {
				cnt := slot_cnt[i]
				gen.eye1_buckets[i] = Surface_Bucket{off = off, len = cnt}
				// Preserve chronological insertion order per pattern
				write_idx := off + cnt
				cur := slot_head[i]
				for cur >= 0 {
					write_idx -= 1
					gen.eye1_slot_pool[write_idx] = reg.surfaces[cur].entity_slot
					cur = slot_next[cur]
				}
				off += cnt
			}
		}
	}

	// ── Eye II: Dragonfly-II-X Spanner ───────────────────────────────────
	if prev != nil && !prev.eye2_moved && prev.rules_digest == rules_d {
		gen.eye2 = prev.eye2
		prev.eye2 = {}
		prev.eye2_moved = true
		stats.reused_eye2 = true
	} else if len(rules) > 0 && arena != nil {
		prog, cerr := df2.compile_program(rules, arena, df2.DEFAULT_COMPILE_LIMITS, scope_cfg)
		if cerr.status != .Ok {
			generation_destroy(&gen)
			return {}, {}, false
		}
		gen.eye2 = prog
	}

	// ── Eye III: Chrysalis-X Shifted-Cut ─────────────────────────────────
	if prev != nil && !prev.eye3_moved && prev.profile == profile && prev.approx_digest == approx_d {
		gen.eye3 = prev.eye3
		gen.eye3_buckets = prev.eye3_buckets
		gen.eye3_slot_pool = prev.eye3_slot_pool
		gen.eye3_str_off = prev.eye3_str_off
		gen.eye3_str_len = prev.eye3_str_len
		gen.eye3_str_arena = prev.eye3_str_arena
		prev.eye3 = {}
		prev.eye3_buckets = nil
		prev.eye3_slot_pool = nil
		prev.eye3_str_off = nil
		prev.eye3_str_len = nil
		prev.eye3_str_arena = nil
		prev.eye3_moved = true
		stats.reused_eye3 = true
	} else {
		cx.sc_init(&gen.eye3, max(256, len(reg.approx_anchors) * 2))
		if len(reg.approx_anchors) > 0 {
			key_map := make(map[string]u32, len(reg.approx_anchors), context.temp_allocator)
			unique_keys := make([dynamic]string, 0, len(reg.approx_anchors), context.temp_allocator)
			Slot_List :: [dynamic]Entity_Slot
			slot_lists := make([dynamic]Slot_List, 0, len(reg.approx_anchors), context.temp_allocator)

			for a in reg.approx_anchors {
				k := string(reg.surface_arena[a.key_off : a.key_off + a.key_len])
				slot := reg.anchor_slots[a.slot_off]
				bidx, exists := key_map[k]
				if !exists {
					bidx = u32(len(unique_keys))
					key_map[k] = bidx
					append(&unique_keys, k)
					append(&slot_lists, make(Slot_List, 0, 2, context.temp_allocator))
				}
				append(&slot_lists[bidx], slot)
			}

			gen.eye3_buckets = make([]Surface_Bucket, len(unique_keys))
			gen.eye3_str_off = make([]u32, len(unique_keys))
			gen.eye3_str_len = make([]u16, len(unique_keys))

			total_slots := 0
			total_bytes := 0
			for uk, i in unique_keys {
				total_slots += len(slot_lists[i])
				total_bytes += len(uk)
			}
			gen.eye3_slot_pool = make([]Entity_Slot, total_slots)
			gen.eye3_str_arena = make([]u8, total_bytes)

			runes_buf := make([dynamic]rune, 0, 64, context.temp_allocator)
			s_off: u32 = 0
			b_off: u32 = 0
			for uk, i in unique_keys {
				clear(&runes_buf)
				for r in uk {
					append(&runes_buf, r)
				}
				_, _ = cx.sc_insert(&gen.eye3, runes_buf[:], u64(i))

				sl := slot_lists[i]
				gen.eye3_buckets[i] = Surface_Bucket{off = s_off, len = u32(len(sl))}
				copy(gen.eye3_slot_pool[s_off : s_off + u32(len(sl))], sl[:])
				s_off += u32(len(sl))

				gen.eye3_str_off[i] = b_off
				gen.eye3_str_len[i] = u16(len(uk))
				copy(gen.eye3_str_arena[b_off : b_off + u32(len(uk))], uk)
				b_off += u32(len(uk))
			}
		}
	}
	return gen, stats, true
}
