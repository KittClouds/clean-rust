package pharos_ingest

import "core:slice"
import kt  "../../kitsune-trace/src"
import sub "../../pharos-substrate/src"
import eye "../../pharos-eyes/src"

@(private)
fnv1a64_raw :: proc "contextless" (seed: u64, data: []u8) -> u64 {
	h := seed
	for b in data {
		h ~= u64(b)
		h *= 1099511628211
	}
	return h
}

@(private)
hash_norm_name :: proc(name: string, tmp: ^[dynamic]u8) -> u64 {
	eye.normalize_into(transmute([]u8)name, .Alex_Surface_V1, tmp)
	if len(tmp^) == 0 do return 0
	return fnv1a64_raw(14695981039346656037, tmp^[:])
}

@(private)
bloom_set_token :: #force_inline proc "contextless" (b: ^[4]u64, tok_id: u32) {
	b1 := tok_id & 255
	b2 := ((tok_id ~ (tok_id >> 16)) * 2654435761) & 255
	b^[b1 >> 6] |= u64(1) << (b1 & 63)
	b^[b2 >> 6] |= u64(1) << (b2 & 63)
}

@(private)
bloom_contains_all :: #force_inline proc "contextless" (doc_b, query_b: [4]u64) -> bool {
	return ((doc_b[0] & query_b[0]) == query_b[0]) &&
	       ((doc_b[1] & query_b[1]) == query_b[1]) &&
	       ((doc_b[2] & query_b[2]) == query_b[2]) &&
	       ((doc_b[3] & query_b[3]) == query_b[3])
}

// Compute 256-bit normalized token bloom + BLAKE3 digest of token ID stream
@(private)
compute_tokens_digest_and_bloom :: proc(
	prep: ^eye.Prepared_Source,
	hash_buf: ^[dynamic]u8,
) -> (tok_digest: [32]u8, bloom: [4]u64) {
	clear(hash_buf)
	for t in prep.tokens {
		bloom_set_token(&bloom, t.tok.id)
		id := t.tok.id
		append(hash_buf, u8(id), u8(id >> 8), u8(id >> 16), u8(id >> 24))
	}
	tok_digest = sub.blake3_hash(hash_buf^[:])
	return
}

// Compute export signature + metadata BLAKE3 digest (changes -> Export_Or_Alias)
@(private)
compute_exports_digest :: proc(
	export_names: []string,
	acl_mask:     u64,
	scope_id:     u32,
	domain:       u8,
	hash_buf:     ^[dynamic]u8,
) -> [32]u8 {
	clear(hash_buf)
	append(hash_buf, domain)
	for sh in 0 ..< 4 {
		append(hash_buf, u8(scope_id >> u32(sh * 8)))
	}
	for sh in 0 ..< 8 {
		append(hash_buf, u8(acl_mask >> u32(sh * 8)))
	}
	// Hash normalized names in sorted canonical order so export permutation isn't noisy
	cnt := len(export_names)
	if cnt > 0 {
		hashes := make([]u64, cnt, context.temp_allocator)
		norm_buf := make([dynamic]u8, 0, 64, context.temp_allocator)
		for en, i in export_names {
			hashes[i] = hash_norm_name(en, &norm_buf)
		}
		slice.sort(hashes)
		for h in hashes {
			for sh in 0 ..< 8 {
				append(hash_buf, u8(h >> u32(sh * 8)))
			}
		}
	}
	return sub.blake3_hash(hash_buf^[:])
}

// Build a surface's bloom mask (all non-stop tokens or all tokens in normalized surface)
@(private)
compute_surface_bloom :: proc(surface: string, profile: eye.Norm_Profile, prep_tmp: ^eye.Prepared_Source) -> [4]u64 {
	eye.prepare_source(prep_tmp, 1, 0, transmute([]u8)surface, profile, nil)
	b: [4]u64
	for t in prep_tmp.tokens {
		bloom_set_token(&b, t.tok.id)
	}
	return b
}

// ── Dependency Watcher Management ────────────────────────────────────────────

@(private)
add_unique_u32 :: proc(arr: ^[dynamic]u32, val: u32) {
	for x in arr^ {
		if x == val do return
	}
	append(arr, val)
}

@(private)
remove_val_u32 :: proc(arr: ^[dynamic]u32, val: u32) {
	for x, i in arr^ {
		if x == val {
			unordered_remove(arr, i)
			return
		}
	}
}

@(private)
dep_index_init :: proc() -> Dependency_Index {
	return Dependency_Index{
		reverse_part_deps  = make(map[u32][dynamic]u32, 128),
		forward_part_deps  = make(map[u32][dynamic]u32, 128),
		name_watchers      = make(map[u64][dynamic]u32, 256),
		part_watched_names = make(map[u32][dynamic]u64, 128),
		doc_token_bloom    = make(map[u32][4]u64, 256),
		scope_watchers     = make(map[u64][dynamic]u32, 64),
		export_def_owners  = make(map[u64][dynamic]u32, 256),
	}
}

@(private)
dep_index_destroy :: proc(d: ^Dependency_Index) {
	for _, &a in d.reverse_part_deps do delete(a)
	for _, &a in d.forward_part_deps do delete(a)
	for _, &a in d.name_watchers do delete(a)
	for _, &a in d.part_watched_names do delete(a)
	for _, &a in d.scope_watchers do delete(a)
	for _, &a in d.export_def_owners do delete(a)
	delete(d.reverse_part_deps)
	delete(d.forward_part_deps)
	delete(d.name_watchers)
	delete(d.part_watched_names)
	delete(d.doc_token_bloom)
	delete(d.scope_watchers)
	delete(d.export_def_owners)
	d^ = {}
}

@(private)
dep_update_partition_watchers :: proc(
	d:            ^Dependency_Index,
	part_id:      u32,
	targets:      []u32,
	watched_names:[]string,
	export_names: []string,
	old_exports:  []string,
	scope_id:     u32,
	doc_bloom:    [4]u64,
) {
	// 1. Update positive reverse_part_deps
	if old_fwd, ok := &d.forward_part_deps[part_id]; ok {
		for tgt in old_fwd^ {
			if rev_arr, rok := &d.reverse_part_deps[tgt]; rok {
				remove_val_u32(rev_arr, part_id)
			}
		}
		clear(old_fwd)
	} else {
		d.forward_part_deps[part_id] = make([dynamic]u32, 0, max(4, len(targets)))
	}
	fwd_arr := &d.forward_part_deps[part_id]
	for tgt in targets {
		if tgt == part_id do continue
		add_unique_u32(fwd_arr, tgt)
		if !(tgt in d.reverse_part_deps) {
			d.reverse_part_deps[tgt] = make([dynamic]u32, 0, 8)
		}
		add_unique_u32(&d.reverse_part_deps[tgt], part_id)
	}

	// 2. Update negative/name watchers
	norm_tmp := make([dynamic]u8, 0, 64, context.temp_allocator)
	if old_wn, ok := &d.part_watched_names[part_id]; ok {
		for nh in old_wn^ {
			if nw, nok := &d.name_watchers[nh]; nok {
				remove_val_u32(nw, part_id)
			}
		}
		clear(old_wn)
	} else {
		d.part_watched_names[part_id] = make([dynamic]u64, 0, max(4, len(watched_names)))
	}
	wn_arr := &d.part_watched_names[part_id]
	for wname in watched_names {
		nh := hash_norm_name(wname, &norm_tmp)
		if nh == 0 do continue
		found := false
		for ex in wn_arr^ { if ex == nh { found = true; break } }
		if !found {
			append(wn_arr, nh)
			if !(nh in d.name_watchers) {
				d.name_watchers[nh] = make([dynamic]u32, 0, 8)
			}
			add_unique_u32(&d.name_watchers[nh], part_id)
		}
	}

	// 3. Update export_def_owners
	for oe in old_exports {
		nh := hash_norm_name(oe, &norm_tmp)
		if nh != 0 {
			if owners, ok := &d.export_def_owners[nh]; ok {
				remove_val_u32(owners, part_id)
			}
		}
	}
	for ne in export_names {
		nh := hash_norm_name(ne, &norm_tmp)
		if nh == 0 do continue
		if !(nh in d.export_def_owners) {
			d.export_def_owners[nh] = make([dynamic]u32, 0, 4)
		}
		add_unique_u32(&d.export_def_owners[nh], part_id)
	}

	// 4. Update scope watchers & token bloom
	d.doc_token_bloom[part_id] = doc_bloom
	if scope_id != 0 {
		sk := u64(scope_id)
		if !(sk in d.scope_watchers) {
			d.scope_watchers[sk] = make([dynamic]u32, 0, 8)
		}
		add_unique_u32(&d.scope_watchers[sk], part_id)
	}
}

// ── Sound Invalidation Planner (0 Steady-State Allocs on No_Op / Hot Cycle) ──

@(private)
plan_clear :: proc(p: ^Invalidation_Plan) {
	clear(&p.directly_changed)
	clear(&p.dirty_partitions)
	clear(&p.tiers)
	p.positive_propagations = 0
	p.negative_propagations = 0
	p.empty_doc_alias_wakeups = 0
	p.whitespace_only_skipped = 0
	p.noop_skipped = 0
	p.untouched_partitions = 0
}

compute_invalidation_plan :: proc(
	coord:        ^Ingest_Coordinator,
	src_muts:     []Source_Mutation,
	alias_muts:   []Alias_Mutation,
	entity_muts:  []Entity_Mutation,
	env_changed:  bool,
) {
	plan_clear(&coord.plan)
	clear(&coord.direct_t_digs)
	clear(&coord.direct_blooms)
	clear(&coord.dirty_set_tmp)

	mark_dirty :: proc(coord: ^Ingest_Coordinator, pid: u32) -> bool {
		if pid in coord.dirty_set_tmp do return false
		coord.dirty_set_tmp[pid] = {}
		append(&coord.plan.dirty_partitions, pid)
		return true
	}

	if env_changed {
		for pid in coord.ordered_parts {
			append(&coord.plan.directly_changed, pid)
			append(&coord.plan.tiers, Change_Tier.Env_Changed)
			mark_dirty(coord, pid)
		}
		for sm in src_muts {
			if !(sm.part_id in coord.dirty_set_tmp) {
				append(&coord.plan.directly_changed, sm.part_id)
				append(&coord.plan.tiers, Change_Tier.Env_Changed)
				mark_dirty(coord, sm.part_id)
			}
		}
		slice.sort(coord.plan.dirty_partitions[:])
		return
	}

	hash_buf := coord.proj_str_buf
	norm_buf := coord.norm_tmp_buf

	// 1. Classify source mutations against stored Partition_Fingerprint
	for sm in src_muts {
		c_dig := sub.blake3_hash(sm.raw_bytes)
		prev_fp, has_prev_fp := coord.fingerprints[sm.part_id]
		prev_st, has_prev_st := coord.part_states[sm.part_id]

		e_dig := compute_exports_digest(sm.export_names, sm.acl_mask, sm.scope_id, u8(sm.domain), &hash_buf)

		if has_prev_fp && has_prev_st &&
		   prev_fp.content_blake3 == c_dig &&
		   prev_fp.export_blake3 == e_dig {
			coord.plan.noop_skipped += 1
			continue
		}

		// Tokenize once cleanly using reusable prep_tmp
		eye.prepare_source(&coord.prep_tmp, 1, 0, sm.raw_bytes, coord.profile, nil)
		t_dig, dbloom := compute_tokens_digest_and_bloom(&coord.prep_tmp, &hash_buf)

		tier: Change_Tier
		if has_prev_fp && has_prev_st &&
		   prev_fp.token_blake3 == t_dig &&
		   prev_fp.export_blake3 == e_dig {
			tier = .Whitespace_Offset_Only
			coord.plan.whitespace_only_skipped += 1
		} else if has_prev_fp && has_prev_st && prev_fp.export_blake3 == e_dig {
			tier = .Body_Local
		} else {
			tier = .Export_Or_Alias
		}

		append(&coord.plan.directly_changed, sm.part_id)
		append(&coord.plan.tiers, tier)
		append(&coord.direct_t_digs, t_dig)
		append(&coord.direct_blooms, dbloom)
		mark_dirty(coord, sm.part_id)

		if tier == .Export_Or_Alias {
			// Positive reverse watchers (causal isolation via kitsune-trace Footprint check when available)
			if rev_deps, rok := coord.deps.reverse_part_deps[sm.part_id]; rok {
				for dep_pid in rev_deps {
					// Check Footprint conflict when both have footprints (disjoint non-empty masks can isolate)
					isolated := false
					if dep_fp, dok := coord.fingerprints[dep_pid]; dok && has_prev_fp {
						if (prev_fp.footprint.writes != 0 || len(prev_fp.footprint.ext_writes) > 0) &&
						   (dep_fp.footprint.reads != 0 || len(dep_fp.footprint.ext_reads) > 0) {
							// Overlap check: does dep read any resource written by sm (or call target)?
							if (dep_fp.footprint.reads & prev_fp.footprint.writes) == 0 &&
							   !kt.ext_sorted_intersect(dep_fp.footprint.ext_reads, prev_fp.footprint.ext_writes) {
								// Note: explicit reverse_part_deps implies direct edge dependency; preserve if not isolated
								isolated = false
							}
						}
					}
					if !isolated && mark_dirty(coord, dep_pid) {
						coord.plan.positive_propagations += 1
					}
				}
			}

			// Negative + Name watchers on ALL old exports + new exports of sm.part_id
			if has_prev_st {
				for oe in prev_st.export_keys {
					nh := hash_norm_name(oe, &norm_buf)
					if nw, ok := coord.deps.name_watchers[nh]; ok {
						for wpid in nw {
							if mark_dirty(coord, wpid) {
								coord.plan.negative_propagations += 1
							}
						}
					}
				}
			}
			for ne in sm.export_names {
				nh := hash_norm_name(ne, &norm_buf)
				if nw, ok := coord.deps.name_watchers[nh]; ok {
					for wpid in nw {
						if mark_dirty(coord, wpid) {
							coord.plan.negative_propagations += 1
						}
					}
				}
			}
		}
	}
	coord.proj_str_buf = hash_buf
	coord.norm_tmp_buf = norm_buf

	// 2. Wake up watchers & empty documents containing newly registered aliases / entities
	wake_surface :: proc(coord: ^Ingest_Coordinator, surf: string, norm_buf: ^[dynamic]u8, mark_fn: proc(^Ingest_Coordinator, u32) -> bool) {
		nh := hash_norm_name(surf, norm_buf)
		if nw, ok := coord.deps.name_watchers[nh]; ok {
			for wpid in nw {
				if mark_fn(coord, wpid) {
					coord.plan.negative_propagations += 1
				}
			}
		}
		ab := compute_surface_bloom(surf, coord.profile, &coord.prep_tmp)
		if (ab[0] | ab[1] | ab[2] | ab[3]) == 0 do return
		for pid, dbloom in coord.deps.doc_token_bloom {
			if bloom_contains_all(dbloom, ab) {
				if mark_fn(coord, pid) {
					if fp, fpok := coord.fingerprints[pid]; fpok && fp.had_zero_hits {
						coord.plan.empty_doc_alias_wakeups += 1
					} else {
						coord.plan.negative_propagations += 1
					}
				}
			}
		}
	}

	for am in alias_muts {
		wake_surface(coord, am.surface, &norm_buf, mark_dirty)
	}
	for em in entity_muts {
		wake_surface(coord, em.canonical_name, &norm_buf, mark_dirty)
		for al in em.aliases {
			wake_surface(coord, al, &norm_buf, mark_dirty)
		}
	}

	// Count untouched partitions
	existing_dirty: u32 = 0
	for pid in coord.plan.dirty_partitions {
		if pid in coord.part_states do existing_dirty += 1
	}
	total_prev := u32(len(coord.part_states))
	if total_prev >= existing_dirty {
		coord.plan.untouched_partitions = total_prev - existing_dirty
	}
	slice.sort(coord.plan.dirty_partitions[:])
}
