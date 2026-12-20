package chrysalis_x

import "core:math/bits"
import "core:slice"

SC_SHORT_MAX   :: 6
SC_MAX_KEY_LEN :: 64

SC_Match :: struct {
	entry_id: u32,
	dist:     u8,
	value:    u64,
}

Bucket_Slot :: struct {
	hash: u64, // 0 == empty
	head: u32, // 1-based index into companion nodes array
}

Bucket_Map :: struct {
	slots: []Bucket_Slot,
	count: int,
}

Posting_Node :: struct {
	mask:     u64,
	entry_id: u32,
	next:     u32, // 1-based index into companion nodes array
}

SC_Entry_Meta :: struct {
	slab_idx: u32,
	key_len:  u16,
	slot:     u8,
	alive:    bool,
}

SC_Len_Bucket :: struct {
	slabs:             [dynamic]^Slab_64,
	owners:            [dynamic][64]u32,
	left_exact:        Bucket_Map,
	left_exact_nodes:  [dynamic]Posting_Node,
	right_exact:       Bucket_Map,
	right_exact_nodes: [dynamic]Posting_Node,
	right_q1:          Bucket_Map,
	right_q1_nodes:    [dynamic]Posting_Node,
	right_q2:          Bucket_Map,
	right_q2_nodes:    [dynamic]Posting_Node,
}

Shifted_Cut_Index :: struct {
	buckets:          [SC_MAX_KEY_LEN + 1]SC_Len_Bucket,
	overflow_slabs:   [dynamic]^Slab_64,
	overflow_owners:  [dynamic][64]u32,
	exact_map:        Bucket_Map,
	exact_nodes:      [dynamic]Posting_Node,
	meta:             [dynamic]SC_Entry_Meta,
	seen_gen:         [dynamic]u32,
	cur_gen:          u32,
	live_count:       int,
	max_key_len:      int,
	slab_scratch:     [dynamic]Slab_Match,
}

// ---- Hash Helpers (Zero-Alloc Split Hashing) ----

sc_hash_init :: #force_inline proc "contextless" (total_len: int) -> u64 {
	return u64(0x9E37_79B9_7F4A_7C15) ~ (u64(total_len) * 0xBF58_476D_1CE4_E5B9)
}

sc_hash_feed :: #force_inline proc "contextless" (h: u64, r: rune) -> u64 {
	x := (h ~ u64(u32(r))) * 0x94D0_49BB_1331_11EB
	return x ~ (x >> 31)
}

sc_hash_finish :: #force_inline proc "contextless" (h: u64) -> u64 {
	x := h ~ (h >> 27)
	x *= 0x3C79_AC49_2BA7_B653
	x ~= x >> 33
	if x == 0 { x = 1 }
	return x
}

sc_hash_runes :: #force_inline proc "contextless" (rs: []rune) -> u64 {
	h := sc_hash_init(len(rs))
	for r in rs {
		h = sc_hash_feed(h, r)
	}
	return sc_hash_finish(h)
}

sc_hash_prefix_plus_one :: #force_inline proc "contextless" (prefix: []rune, tail_r: rune) -> u64 {
	h := sc_hash_init(len(prefix) + 1)
	for r in prefix {
		h = sc_hash_feed(h, r)
	}
	h = sc_hash_feed(h, tail_r)
	return sc_hash_finish(h)
}

sc_hash_one_plus_suffix :: #force_inline proc "contextless" (head_r: rune, suffix: []rune) -> u64 {
	h := sc_hash_init(1 + len(suffix))
	h = sc_hash_feed(h, head_r)
	for r in suffix {
		h = sc_hash_feed(h, r)
	}
	return sc_hash_finish(h)
}

// ---- Flat Open-Addressed Posting Map ----

bm_destroy :: proc(bm: ^Bucket_Map) {
	if bm.slots != nil {
		delete(bm.slots)
	}
	bm^ = {}
}

bm_rehash :: proc(bm: ^Bucket_Map, new_cap: int) {
	new_slots := make([]Bucket_Slot, new_cap)
	mask := u64(new_cap - 1)
	for s in bm.slots {
		if s.hash == 0 { continue }
		pos := int(s.hash & mask)
		for new_slots[pos].hash != 0 {
			pos = (pos + 1) & int(mask)
		}
		new_slots[pos] = s
	}
	if bm.slots != nil {
		delete(bm.slots)
	}
	bm.slots = new_slots
}

bm_insert_posting :: proc(bm: ^Bucket_Map, nodes: ^[dynamic]Posting_Node, key_hash: u64, full_mask: u64, entry_id: u32) {
	if len(bm.slots) == 0 {
		bm_rehash(bm, 16)
	} else if (bm.count + 1) * 10 >= len(bm.slots) * 7 {
		bm_rehash(bm, len(bm.slots) * 2)
	}
	mask := u64(len(bm.slots) - 1)
	pos := int(key_hash & mask)
	for {
		s := &bm.slots[pos]
		if s.hash == 0 {
			s.hash = key_hash
			bm.count += 1
			append(nodes, Posting_Node{mask = full_mask, entry_id = entry_id, next = 0})
			s.head = u32(len(nodes^))
			return
		}
		if s.hash == key_hash {
			append(nodes, Posting_Node{mask = full_mask, entry_id = entry_id, next = s.head})
			s.head = u32(len(nodes^))
			return
		}
		pos = (pos + 1) & int(mask)
	}
}

bm_find_head :: #force_inline proc "contextless" (bm: ^Bucket_Map, key_hash: u64) -> u32 {
	n := len(bm.slots)
	if n == 0 { return 0 }
	mask := u64(n - 1)
	pos := int(key_hash & mask)
	for {
		s := bm.slots[pos]
		if s.hash == 0 { return 0 }
		if s.hash == key_hash { return s.head }
		pos = (pos + 1) & int(mask)
	}
}

// ---- Lifecycle ----

sc_init :: proc(idx: ^Shifted_Cut_Index, initial_cap: int = 256) {
	idx^ = {}
	idx.meta = make([dynamic]SC_Entry_Meta, 0, initial_cap)
	idx.seen_gen = make([dynamic]u32, 0, initial_cap)
	idx.exact_nodes = make([dynamic]Posting_Node, 0, initial_cap)
	idx.slab_scratch = make([dynamic]Slab_Match, 0, 64)
	idx.overflow_slabs = make([dynamic]^Slab_64)
	idx.overflow_owners = make([dynamic][64]u32)
}

sc_destroy_slab_list :: proc(slabs: ^[dynamic]^Slab_64, owners: ^[dynamic][64]u32) {
	for s in slabs^ {
		if s != nil {
			if s.scalars != nil { delete(s.scalars) }
			free(s)
		}
	}
	delete(slabs^)
	delete(owners^)
}

sc_destroy :: proc(idx: ^Shifted_Cut_Index) {
	for L in 0..=SC_MAX_KEY_LEN {
		b := &idx.buckets[L]
		sc_destroy_slab_list(&b.slabs, &b.owners)
		bm_destroy(&b.left_exact)
		delete(b.left_exact_nodes)
		bm_destroy(&b.right_exact)
		delete(b.right_exact_nodes)
		bm_destroy(&b.right_q1)
		delete(b.right_q1_nodes)
		bm_destroy(&b.right_q2)
		delete(b.right_q2_nodes)
	}
	sc_destroy_slab_list(&idx.overflow_slabs, &idx.overflow_owners)
	bm_destroy(&idx.exact_map)
	delete(idx.exact_nodes)
	delete(idx.meta)
	delete(idx.seen_gen)
	delete(idx.slab_scratch)
	idx^ = {}
}

// ---- Exact Key Helpers ----

sc_get_slab_and_owners :: #force_inline proc(idx: ^Shifted_Cut_Index, m: SC_Entry_Meta) -> (^Slab_64, ^[64]u32) {
	if int(m.key_len) <= SC_MAX_KEY_LEN {
		b := &idx.buckets[m.key_len]
		return b.slabs[m.slab_idx], &b.owners[m.slab_idx]
	}
	return idx.overflow_slabs[m.slab_idx], &idx.overflow_owners[m.slab_idx]
}

sc_slot_equals :: proc "contextless" (slab: ^Slab_64, slot: u8, key: []rune) -> bool {
	if int(slab.lens[slot]) != len(key) { return false }
	off := int(slab.offsets[slot])
	w := slab.width
	if w == .U8 {
		for r, i in key {
			if rune(slab.scalars[off + i]) != r { return false }
		}
		return true
	}
	for r, i in key {
		if slab_scalar_at(slab.scalars, w, off + i) != r { return false }
	}
	return true
}

sc_entry_key :: proc(idx: ^Shifted_Cut_Index, entry_id: u32, out: ^[dynamic]rune) {
	clear(out)
	m := idx.meta[entry_id]
	if !m.alive { return }
	slab, _ := sc_get_slab_and_owners(idx, m)
	off := int(slab.offsets[m.slot])
	n := int(slab.lens[m.slot])
	w := slab.width
	for i in 0..<n {
		append(out, slab_scalar_at(slab.scalars, w, off + i))
	}
}

sc_find_exact_entry :: proc(idx: ^Shifted_Cut_Index, key: []rune, key_hash: u64) -> (u32, bool) {
	head := bm_find_head(&idx.exact_map, key_hash)
	for head != 0 {
		node := idx.exact_nodes[head - 1]
		m := idx.meta[node.entry_id]
		if m.alive && int(m.key_len) == len(key) {
			slab, _ := sc_get_slab_and_owners(idx, m)
			if sc_slot_equals(slab, m.slot, key) {
				return node.entry_id, true
			}
		}
		head = node.next
	}
	return 0, false
}

sc_get :: proc(idx: ^Shifted_Cut_Index, key: []rune) -> (u64, bool) {
	h := sc_hash_runes(key)
	eid, ok := sc_find_exact_entry(idx, key, h)
	if !ok { return 0, false }
	m := idx.meta[eid]
	slab, _ := sc_get_slab_and_owners(idx, m)
	return slab.values[m.slot], true
}

// ---- Slab Allocation & Append ----

sc_append_to_slab_pool :: proc(
	slabs:     ^[dynamic]^Slab_64,
	owners:    ^[dynamic][64]u32,
	key:       []rune,
	val:       u64,
	full_mask: u64,
	entry_id:  u32,
) -> (slab_idx: u32, slot: u8) {
	req_w := min_scalar_width_for_runes(key)
	target_si := -1
	for i := len(slabs^) - 1; i >= 0; i -= 1 {
		s := slabs^[i]
		if s.count < SLAB_CAP && s.width == req_w {
			target_si = i
			break
		}
	}
	if target_si < 0 {
		s := new(Slab_64)
		s.width = req_w
		// Pre-allocate generous capacity for up to SLAB_CAP keys of length len(key)
		per_key := max(1, len(key))
		stride := 1 << uint(req_w)
		s.scalars = make([]u8, SLAB_CAP * per_key * stride)
		append(slabs, s)
		empty_owners: [64]u32
		append(owners, empty_owners)
		target_si = len(slabs^) - 1
	}

	s := slabs^[target_si]
	sl := s.count
	need_scalars := int(s.used_scalars) + len(key)
	stride := 1 << uint(s.width)
	if need_scalars * stride > len(s.scalars) {
		new_cap_bytes := max(need_scalars * stride * 2, len(s.scalars) * 2)
		grown := make([]u8, new_cap_bytes)
		copy(grown[:int(s.used_scalars)*stride], s.scalars[:int(s.used_scalars)*stride])
		delete(s.scalars)
		s.scalars = grown
	}

	start_off := s.used_scalars
	if len(key) > 0 {
		slab_write_scalars(s.scalars, s.width, start_off, key)
	}
	s.used_scalars += u32(len(key))
	s.offsets[sl] = start_off
	s.lens[sl] = u16(len(key))
	s.values[sl] = val
	slab_set_slot_plane(s, sl, full_mask)
	s.sorted_order[sl] = sl
	s.count += 1
	if s.count == 1 {
		s.min_len = u16(len(key))
		s.max_len = u16(len(key))
		s.char_mask_or = full_mask
	} else {
		if u16(len(key)) < s.min_len { s.min_len = u16(len(key)) }
		if u16(len(key)) > s.max_len { s.max_len = u16(len(key)) }
		s.char_mask_or |= full_mask
	}
	owners^[target_si][sl] = entry_id
	return u32(target_si), sl
}

// ---- Insert & Delete ----

sc_insert :: proc(idx: ^Shifted_Cut_Index, key: []rune, val: u64) -> (prev_val: u64, replaced: bool) {
	key_hash := sc_hash_runes(key)
	if eid, exists := sc_find_exact_entry(idx, key, key_hash); exists {
		m := idx.meta[eid]
		slab, _ := sc_get_slab_and_owners(idx, m)
		old := slab.values[m.slot]
		slab.values[m.slot] = val
		return old, true
	}

	eid := u32(len(idx.meta))
	full_mask := compute_runes_mask(key)
	L := len(key)

	slab_idx: u32
	slot: u8
	if L <= SC_MAX_KEY_LEN {
		b := &idx.buckets[L]
		slab_idx, slot = sc_append_to_slab_pool(&b.slabs, &b.owners, key, val, full_mask, eid)
	} else {
		slab_idx, slot = sc_append_to_slab_pool(&idx.overflow_slabs, &idx.overflow_owners, key, val, full_mask, eid)
	}

	append(&idx.meta, SC_Entry_Meta{
		slab_idx = slab_idx,
		key_len  = u16(L),
		slot     = slot,
		alive    = true,
	})
	append(&idx.seen_gen, 0)
	bm_insert_posting(&idx.exact_map, &idx.exact_nodes, key_hash, full_mask, eid)

	if L > SC_SHORT_MAX && L <= SC_MAX_KEY_LEN {
		b := &idx.buckets[L]
		m_L := L / 2
		r_L := L - m_L
		p_R := r_L / 2 // Guaranteed >= 2 for all L >= 7 (eliminates L=7 1-char bucket explosion!)

		lh := sc_hash_runes(key[0:m_L])
		rh := sc_hash_runes(key[m_L:L])
		q1h := sc_hash_runes(key[m_L : m_L + p_R])
		q2h := sc_hash_runes(key[m_L + p_R : L])

		bm_insert_posting(&b.left_exact, &b.left_exact_nodes, lh, full_mask, eid)
		bm_insert_posting(&b.right_exact, &b.right_exact_nodes, rh, full_mask, eid)
		bm_insert_posting(&b.right_q1, &b.right_q1_nodes, q1h, full_mask, eid)
		bm_insert_posting(&b.right_q2, &b.right_q2_nodes, q2h, full_mask, eid)
	}

	idx.live_count += 1
	if L > idx.max_key_len {
		idx.max_key_len = L
	}
	return 0, false
}

sc_delete :: proc(idx: ^Shifted_Cut_Index, key: []rune) -> (old_val: u64, removed: bool) {
	key_hash := sc_hash_runes(key)
	eid, exists := sc_find_exact_entry(idx, key, key_hash)
	if !exists { return 0, false }

	m := &idx.meta[eid]
	slab, owners := sc_get_slab_and_owners(idx, m^)
	slot := m.slot
	old_val = slab.values[slot]
	last := slab.count - 1

	slab_swap_remove_planes(slab, slot)
	if slot != last {
		moved_eid := owners[last]
		owners[slot] = moved_eid
		idx.meta[moved_eid].slot = slot
	}
	owners[last] = 0
	m.alive = false
	idx.live_count -= 1
	return old_val, true
}

// ---- Exact Candidate Distance Verification ----

sc_verify_entry_dist :: #force_inline proc "contextless" (
	idx:      ^Shifted_Cut_Index,
	entry_id: u32,
	L:        int,
	q:        ^Query_Compiled,
) -> (dist: u8, val: u64, ok: bool) {
	m := idx.meta[entry_id]
	slab := idx.buckets[L].slabs[m.slab_idx]
	slot := m.slot
	off := int(slab.offsets[slot])
	st := hyyro_init(q.len)
	if slab.width == .U8 {
		for step in 0..<L {
			hyyro_step(&st, q, rune(slab.scalars[off + step]))
		}
	} else {
		w := slab.width
		for step in 0..<L {
			hyyro_step(&st, q, slab_scalar_at(slab.scalars, w, off + step))
		}
	}
	if st.score <= u64(q.radius) {
		return u8(st.score), slab.values[slot], true
	}
	return 0, 0, false
}

sc_scan_posting_chain :: proc(
	idx:   ^Shifted_Cut_Index,
	nodes: []Posting_Node,
	head:  u32,
	L:     int,
	k_rev: int,
	k_fwd: int,
	q:     ^Query_Compiled,
	out:   ^[dynamic]SC_Match,
) {
	cur := head
	cur_gen := idx.cur_gen
	for cur != 0 {
		node := nodes[cur - 1]
		cur = node.next
		eid := node.entry_id
		if idx.seen_gen[eid] == cur_gen { continue }
		idx.seen_gen[eid] = cur_gen
		if !idx.meta[eid].alive { continue }

		if int(bits.count_ones(node.mask &~ q.mask)) > k_rev { continue }
		if int(bits.count_ones(q.mask &~ node.mask)) > k_fwd { continue }

		if dist, val, ok := sc_verify_entry_dist(idx, eid, L, q); ok {
			append(out, SC_Match{entry_id = eid, dist = dist, value = val})
		}
	}
}

// ---- Query Entry Point ----

sc_query :: proc(
	idx:    ^Shifted_Cut_Index,
	q:      []rune,
	radius: u8,
	policy: Policy,
	out:    ^[dynamic]SC_Match,
) -> bool {
	clear(out)
	qc, compiled_ok := query_compile(q, radius, policy)
	if !compiled_ok { return false }

	q_len := len(q)
	k := int(radius)

	// Fast path for radius == 0: O(1) exact lookup
	if k == 0 {
		kh := sc_hash_runes(q)
		if eid, ok := sc_find_exact_entry(idx, q, kh); ok {
			m := idx.meta[eid]
			slab, _ := sc_get_slab_and_owners(idx, m)
			append(out, SC_Match{entry_id = eid, dist = 0, value = slab.values[m.slot]})
		}
		return true
	}

	// Empty query guard: only keys of length <= k can match (all <= 2 <= SC_SHORT_MAX)
	if q_len == 0 {
		max_short := min(SC_SHORT_MAX, k)
		for L in 0..=max_short {
			b := &idx.buckets[L]
			for s, si in b.slabs {
				if s.count == 0 { continue }
				owners := &b.owners[si]
				for slot in 0..<int(s.count) {
					eid := owners[slot]
					if idx.meta[eid].alive {
						append(out, SC_Match{entry_id = eid, dist = u8(L), value = s.values[slot]})
					}
				}
			}
		}
		return true
	}

	// 1. Short keys L <= 6 route straight to #1 Slab_64 kernels
	short_lo := max(0, q_len - k)
	short_hi := min(SC_SHORT_MAX, min(idx.max_key_len, q_len + k))
	init_st := hyyro_init(qc.len)
	for L in short_lo..=short_hi {
		b := &idx.buckets[L]
		for s, si in b.slabs {
			if s.count == 0 { continue }
			clear(&idx.slab_scratch)
			slab_eval_matches(s, &qc, init_st, &idx.slab_scratch)
			owners := &b.owners[si]
			for sm in idx.slab_scratch {
				eid := owners[sm.slot]
				if idx.meta[eid].alive {
					append(out, SC_Match{entry_id = eid, dist = sm.dist, value = sm.value})
				}
			}
		}
	}

	// 2. Shifted-Cut Half-Key Accelerator for L >= 7
	long_lo := max(SC_SHORT_MAX + 1, q_len - k)
	long_hi := min(SC_MAX_KEY_LEN, min(idx.max_key_len, q_len + k))
	if long_lo <= long_hi {
		idx.cur_gen += 1
		if idx.cur_gen == 0 {
			slice.fill(idx.seen_gen[:], 0)
			idx.cur_gen = 1
		}

		for L in long_lo..=long_hi {
			b := &idx.buckets[L]
			if len(b.slabs) == 0 { continue }

			k_rev := k - max(0, q_len - L)
			k_fwd := k - max(0, L - q_len)
			m_L := L / 2
			r_L := L - m_L
			p_R := r_L / 2
			q_R := r_L - p_R

			// (a) Standard e_L = 0
			if q_len >= m_L {
				lh := sc_hash_runes(q[0:m_L])
				if head := bm_find_head(&b.left_exact, lh); head != 0 {
					sc_scan_posting_chain(idx, b.left_exact_nodes[:], head, L, k_rev, k_fwd, &qc, out)
				}
			}

			// (b) Standard e_R = 0 (needed when k >= 1)
			if q_len >= r_L {
				rh := sc_hash_runes(q[q_len - r_L:q_len])
				if head := bm_find_head(&b.right_exact, rh); head != 0 {
					sc_scan_posting_chain(idx, b.right_exact_nodes[:], head, L, k_rev, k_fwd, &qc, out)
				}
			}

			// (c) Crossing swap across (m_L - 1, m_L) under .Osa: 1 + e_L + e_R <= k => min(e_L, e_R) == 0
			if policy == .Osa {
				// e_L == 0 crossing swap: j == m_L requires m_L < q_len
				if m_L >= 1 && m_L < q_len {
					lh_swap := sc_hash_prefix_plus_one(q[0:m_L - 1], q[m_L])
					if head := bm_find_head(&b.left_exact, lh_swap); head != 0 {
						sc_scan_posting_chain(idx, b.left_exact_nodes[:], head, L, k_rev, k_fwd, &qc, out)
					}
				}
				// e_R == 0 crossing swap: j == q_len - r_L requires j >= 1 && j < q_len
				j_swap := q_len - r_L
				if j_swap >= 1 && j_swap < q_len {
					rh_swap := sc_hash_one_plus_suffix(q[j_swap - 1], q[j_swap + 1:q_len])
					if head := bm_find_head(&b.right_exact, rh_swap); head != 0 {
						sc_scan_posting_chain(idx, b.right_exact_nodes[:], head, L, k_rev, k_fwd, &qc, out)
					}
				}
			}

			// (d) e_L == 1, e_R == 1 (only possible when k == 2): quarter-cut the longer half right(x) (r_L >= 4 => p_R >= 2, q_R >= 2)
			if k == 2 {
				j_min := max(0, m_L - 1)
				j_max := min(q_len, m_L + 1)
				need_q2 := false
				for j in j_min..=j_max {
					qr_len := q_len - j
					right_diff := qr_len - r_L
					if right_diff < -1 || right_diff > 1 { continue }

					q_right := q[j:q_len]
					if qr_len >= p_R {
						q1h := sc_hash_runes(q_right[0:p_R])
						if head := bm_find_head(&b.right_q1, q1h); head != 0 {
							sc_scan_posting_chain(idx, b.right_q1_nodes[:], head, L, k_rev, k_fwd, &qc, out)
						}
					}
					if qr_len >= q_R {
						need_q2 = true
					}
					if policy == .Osa && qr_len == r_L {
						// Single swap inside right_half crossing p_R-1..p_R (consumes the full e_R = 1 budget)
						q1_swap := sc_hash_prefix_plus_one(q_right[0:p_R - 1], q_right[p_R])
						if head := bm_find_head(&b.right_q1, q1_swap); head != 0 {
							sc_scan_posting_chain(idx, b.right_q1_nodes[:], head, L, k_rev, k_fwd, &qc, out)
						}
					}
				}
				// Hoisted out of j loop: q_right[qr_len - q_R : qr_len] == q[q_len - q_R : q_len] is invariant across j!
				if need_q2 {
					q2h := sc_hash_runes(q[q_len - q_R : q_len])
					if head := bm_find_head(&b.right_q2, q2h); head != 0 {
						sc_scan_posting_chain(idx, b.right_q2_nodes[:], head, L, k_rev, k_fwd, &qc, out)
					}
				}
			}
		}
	}

	// 3. Fallback for keys > SC_MAX_KEY_LEN (if any exist)
	if len(idx.overflow_slabs) > 0 && q_len + k > SC_MAX_KEY_LEN {
		for s, si in idx.overflow_slabs {
			if s.count == 0 { continue }
			clear(&idx.slab_scratch)
			slab_eval_matches(s, &qc, init_st, &idx.slab_scratch)
			owners := &idx.overflow_owners[si]
			for sm in idx.slab_scratch {
				eid := owners[sm.slot]
				if idx.meta[eid].alive {
					append(out, SC_Match{entry_id = eid, dist = sm.dist, value = sm.value})
				}
			}
		}
	}

	return true
}
