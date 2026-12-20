package chrysalis_code

import "core:math/bits"
import "core:simd"

SLAB_CAP   :: 64
MAX_RADIUS :: 2

Policy :: enum u8 {
	Levenshtein = 0,
	Osa         = 1,
}

Code_Symbol_Input :: struct {
	sym_id:    u64,
	file_id:   u32,
	acl_mask:  u64, // 64-bit visibility/repo/worktree bitmap (must be non-zero for readable symbols)
	qualified: string,
}

// Cache-line-aligned summary header sits in the FIRST 64 bytes for 1-line ACL + hump + length pruning!
Code_Slab_64 :: struct #align(64) {
	// ---- First 64B Cache Line: Hot Pruning Summary ----
	acl_mask_or:   u64,
	char_mask_or:  u64,
	hump_mask_or:  u64,
	created_epoch: u64,
	canon_buf:     []u8, // Arena-owned packed canonical suffix bytes
	orig_buf:      []u8, // Arena-owned packed original cased qualified bytes

	// ---- Second Cache Line Metadata ----
	overflow_next: ^Code_Slab_64, // Chained slab if >64 symbols share identical canonical leaf
	used_canon:    u32,
	used_orig:     u32,
	prefix_len:    u16, // ART depth in canonical leaf bytes
	min_len:       u16,
	max_len:       u16,
	count:         u8,

	// ---- Transposed & Row-Wise Bit-Planes ----
	planes:        [SLAB_CAP]u64,
	row_masks:     [SLAB_CAP]u64,
	row_acls:      [SLAB_CAP]u64,
	row_humps:     [SLAB_CAP]u64,
	boundary_bits: [SLAB_CAP]u32,

	// ---- Symbol Identity & Payloads ----
	sym_ids:       [SLAB_CAP]u64,
	file_ids:      [SLAB_CAP]u32,
	canon_offs:    [SLAB_CAP]u32,
	orig_offs:     [SLAB_CAP]u32,
	canon_lens:    [SLAB_CAP]u16, // Full canonical leaf length (not just suffix)
	orig_lens:     [SLAB_CAP]u16,
	leaf_starts:   [SLAB_CAP]u16,
	sorted_order:  [SLAB_CAP]u8,
}

Hyyro_State :: struct {
	vp:      u64,
	vn:      u64,
	d0_prev: u64,
	pm_prev: u64,
	score:   u64,
}

Code_Query_Compiled :: struct {
	len:          u16,
	radius:       u8,
	policy:       Policy,
	unique_cnt:   u8,
	mask:         u64,
	hump_mask:    u64,
	top_bit:      u64,
	top_shift:    u64,
	ascii_peq:    [128]u32,
	unique_bytes: [MAX_QUERY_LEN]u8,
	canon_bytes:  [MAX_QUERY_LEN]u8,
}

code_query_compile :: proc "contextless" (q_canon: []u8, radius: u8, policy: Policy) -> (Code_Query_Compiled, bool) {
	if len(q_canon) > MAX_QUERY_LEN || radius > MAX_RADIUS {
		return {}, false
	}
	res: Code_Query_Compiled
	res.len = u16(len(q_canon))
	res.radius = radius
	res.policy = policy
	if len(q_canon) > 0 {
		res.top_shift = u64(len(q_canon) - 1)
		res.top_bit = u64(1) << res.top_shift
	}
	for b, idx in q_canon {
		res.canon_bytes[idx] = b
		bit_m := code_char_bit(b)
		res.mask |= bit_m
		res.hump_mask |= bit_m
		if b < 128 {
			if res.ascii_peq[b] == 0 {
				res.unique_bytes[res.unique_cnt] = b
				res.unique_cnt += 1
			}
			res.ascii_peq[b] |= u32(1) << uint(idx)
		}
	}
	return res, true
}

hyyro_init :: #force_inline proc "contextless" (q_len: u16) -> Hyyro_State {
	return Hyyro_State{
		vp      = ~u64(0),
		vn      = 0,
		d0_prev = ~u64(0),
		pm_prev = 0,
		score   = u64(q_len),
	}
}

hyyro_step :: #force_inline proc "contextless" (st: ^Hyyro_State, q: ^Code_Query_Compiled, b: u8) {
	if q.len == 0 {
		st.score += 1
		return
	}
	pm := u64(q.ascii_peq[b]) if b < 128 else 0
	pm_e := pm
	if q.policy == .Osa {
		trans := ((~st.d0_prev & pm) << 1) & st.pm_prev
		pm_e |= trans
	}
	d0 := (((pm_e & st.vp) + st.vp) ~ st.vp) | pm_e | st.vn
	hp := st.vn | ~(d0 | st.vp)
	hn := d0 & st.vp

	st.score += ((hp >> q.top_shift) & 1) - ((hn >> q.top_shift) & 1)

	hp_s := (hp << 1) | 1
	hn_s := hn << 1
	st.vp = hn_s | ~(d0 | hp_s)
	st.vn = d0 & hp_s
	st.d0_prev = d0
	st.pm_prev = pm
}

hyyro_col_min :: #force_inline proc "contextless" (st: Hyyro_State, depth: u16, q_len: u16) -> u16 {
	if q_len == 0 { return depth }
	cur := int(depth)
	best := cur
	vp, vn := st.vp, st.vn
	for _ in 0..<int(q_len) {
		cur += int(vp & 1) - int(vn & 1)
		if cur < best { best = cur }
		vp >>= 1
		vn >>= 1
	}
	return u16(max(best, 0))
}

code_hyyro_batch4 :: proc "contextless" (
	q:          ^Code_Query_Compiled,
	init:       Hyyro_State,
	buf:        []u8,
	offsets:    [4]u32,
	suffix_len: int,
) -> [4]u8 {
	if q.len == 0 {
		sc := u8(min(u64(255), init.score + u64(suffix_len)))
		return [4]u8{sc, sc, sc, sc}
	}
	vp      := #simd[4]u64{init.vp,      init.vp,      init.vp,      init.vp}
	vn      := #simd[4]u64{init.vn,      init.vn,      init.vn,      init.vn}
	d0_prev := #simd[4]u64{init.d0_prev, init.d0_prev, init.d0_prev, init.d0_prev}
	pm_prev := #simd[4]u64{init.pm_prev, init.pm_prev, init.pm_prev, init.pm_prev}
	score   := #simd[4]u64{init.score,   init.score,   init.score,   init.score}

	ones      := #simd[4]u64{1, 1, 1, 1}
	top_shift := #simd[4]u64{q.top_shift, q.top_shift, q.top_shift, q.top_shift}
	is_osa    := q.policy == .Osa

	o0, o1, o2, o3 := int(offsets[0]), int(offsets[1]), int(offsets[2]), int(offsets[3])
	for step in 0..<suffix_len {
		b0 := buf[o0 + step]
		b1 := buf[o1 + step]
		b2 := buf[o2 + step]
		b3 := buf[o3 + step]
		pm := #simd[4]u64{
			u64(q.ascii_peq[b0]) if b0 < 128 else 0,
			u64(q.ascii_peq[b1]) if b1 < 128 else 0,
			u64(q.ascii_peq[b2]) if b2 < 128 else 0,
			u64(q.ascii_peq[b3]) if b3 < 128 else 0,
		}
		pm_e := pm
		if is_osa {
			trans := simd.shl(~d0_prev & pm, ones) & pm_prev
			pm_e = pm | trans
		}
		d0 := (((pm_e & vp) + vp) ~ vp) | pm_e | vn
		hp := vn | ~(d0 | vp)
		hn := d0 & vp
		score += (simd.shr(hp, top_shift) & ones) - (simd.shr(hn, top_shift) & ones)
		hp_s := simd.shl(hp, ones) | ones
		hn_s := simd.shl(hn, ones)
		vp = hn_s | ~(d0 | hp_s)
		vn = d0 & hp_s
		d0_prev = d0
		pm_prev = pm
	}
	return [4]u8{
		u8(simd.extract(score, 0)),
		u8(simd.extract(score, 1)),
		u8(simd.extract(score, 2)),
		u8(simd.extract(score, 3)),
	}
}

// ---- Slab Bit-Plane & ACL Operations ----

code_slab_set_plane :: proc "contextless" (slab: ^Code_Slab_64, slot: u8, new_mask: u64) {
	old_m := slab.row_masks[slot]
	bit := u64(1) << slot
	for m := old_m &~ new_mask; m != 0; m &= m - 1 {
		slab.planes[bits.trailing_zeros(m)] &~= bit
	}
	for m := new_mask &~ old_m; m != 0; m &= m - 1 {
		slab.planes[bits.trailing_zeros(m)] |= bit
	}
	slab.row_masks[slot] = new_mask
}

code_slab_recompute_summary :: proc "contextless" (slab: ^Code_Slab_64) {
	if slab.count == 0 {
		slab.min_len = 0
		slab.max_len = 0
		slab.char_mask_or = 0
		slab.acl_mask_or = 0
		slab.hump_mask_or = 0
		return
	}
	min_l := slab.canon_lens[0]
	max_l := slab.canon_lens[0]
	mor := slab.row_masks[0]
	aor := slab.row_acls[0]
	hor := slab.row_humps[0]
	for i in 1..<int(slab.count) {
		l := slab.canon_lens[i]
		if l < min_l { min_l = l }
		if l > max_l { max_l = l }
		mor |= slab.row_masks[i]
		aor |= slab.row_acls[i]
		hor |= slab.row_humps[i]
	}
	slab.min_len = min_l
	slab.max_len = max_l
	slab.char_mask_or = mor
	slab.acl_mask_or = aor
	slab.hump_mask_or = hor
}

code_slab_swap_remove :: proc "contextless" (slab: ^Code_Slab_64, idx: u8) {
	last := slab.count - 1
	old_m := slab.row_masks[idx]
	last_m := slab.row_masks[last]
	last_bit := u64(1) << last

	for m := last_m; m != 0; m &= m - 1 {
		slab.planes[bits.trailing_zeros(m)] &~= last_bit
	}
	if idx != last {
		idx_bit := u64(1) << idx
		for m := old_m &~ last_m; m != 0; m &= m - 1 {
			slab.planes[bits.trailing_zeros(m)] &~= idx_bit
		}
		for m := last_m &~ old_m; m != 0; m &= m - 1 {
			slab.planes[bits.trailing_zeros(m)] |= idx_bit
		}
		slab.row_masks[idx] = last_m
		slab.row_acls[idx] = slab.row_acls[last]
		slab.row_humps[idx] = slab.row_humps[last]
		slab.boundary_bits[idx] = slab.boundary_bits[last]
		slab.sym_ids[idx] = slab.sym_ids[last]
		slab.file_ids[idx] = slab.file_ids[last]
		slab.canon_offs[idx] = slab.canon_offs[last]
		slab.orig_offs[idx] = slab.orig_offs[last]
		slab.canon_lens[idx] = slab.canon_lens[last]
		slab.orig_lens[idx] = slab.orig_lens[last]
		slab.leaf_starts[idx] = slab.leaf_starts[last]
	}
	slab.row_masks[last] = 0
	slab.row_acls[last] = 0
	slab.row_humps[last] = 0
	slab.boundary_bits[last] = 0
	slab.sym_ids[last] = 0
	slab.file_ids[last] = 0
	slab.canon_offs[last] = 0
	slab.orig_offs[last] = 0
	slab.canon_lens[last] = 0
	slab.orig_lens[last] = 0
	slab.leaf_starts[last] = 0
	slab.count = last
	code_slab_recompute_summary(slab)
}

// Pre-retrieval ACL mask over 64 slots: 1-instruction early exit if slab has zero authorized symbols!
code_slab_acl_mask :: #force_inline proc "contextless" (slab: ^Code_Slab_64, principal_acl: u64) -> u64 {
	if slab.count == 0 || (slab.acl_mask_or & principal_acl) == 0 { return 0 }
	m := u64(0)
	n := int(slab.count)
	for i in 0..<n {
		if (slab.row_acls[i] & principal_acl) != 0 {
			m |= u64(1) << uint(i)
		}
	}
	return m
}

// ACL-first + thermometer bit-plane prefilter for fuzzy OSA/Levenshtein queries.
code_slab_prefilter_fuzzy :: proc "contextless" (slab: ^Code_Slab_64, q: ^Code_Query_Compiled, principal_acl: u64) -> u64 {
	if slab.count == 0 || (slab.acl_mask_or & principal_acl) == 0 { return 0 }
	q_len := int(q.len)
	k := int(q.radius)
	if int(slab.max_len) + k < q_len || int(slab.min_len) > q_len + k { return 0 }

	live := code_slab_acl_mask(slab, principal_acl)
	if live == 0 { return 0 }
	if q_len == 0 {
		surv := u64(0)
		for m := live; m != 0; m &= m - 1 {
			slot := u8(bits.trailing_zeros(m))
			if int(slab.canon_lens[slot]) <= k { surv |= u64(1) << slot }
		}
		return surv
	}

	k_fwd := k - max(0, int(slab.min_len) - q_len)
	if k_fwd < 0 { return 0 }
	if int(bits.count_ones(q.mask &~ slab.char_mask_or)) > k_fwd { return 0 }

	// Transposed thermometer filter over authorized `live` slots
	s0 := live
	s1 := u64(0)
	s2 := u64(0)
	for m := q.mask; m != 0; m &= m - 1 {
		miss := ~slab.planes[bits.trailing_zeros(m)]
		if k_fwd == 0 {
			s0 &= ~miss
		} else if k_fwd == 1 {
			c0 := s0 & miss
			s1 = (s1 & ~miss) | c0
			s0 &= ~miss
		} else {
			c1 := s1 & miss
			c0 := s0 & miss
			s2 = (s2 & ~miss) | c1
			s1 = (s1 & ~miss) | c0
			s0 &= ~miss
		}
	}
	cand := s0 | s1 | s2
	if cand == 0 { return 0 }

	filtered := cand
	for m := cand; m != 0; m &= m - 1 {
		slot := u8(bits.trailing_zeros(m))
		key_len := int(slab.canon_lens[slot])
		diff := key_len - q_len
		if diff > k || diff < -k {
			filtered &~= u64(1) << slot
			continue
		}
		k_rev := k - max(0, -diff)
		if int(bits.count_ones(slab.row_masks[slot] &~ q.mask)) > k_rev {
			filtered &~= u64(1) << slot
			continue
		}
		if key_len > int(slab.min_len) {
			k_fwd_ex := k - max(0, diff)
			if int(bits.count_ones(q.mask &~ slab.row_masks[slot])) > k_fwd_ex {
				filtered &~= u64(1) << slot
			}
		}
	}
	return filtered
}

// Total lexicographical ordering key: (canon_suffix, sym_id).
code_slab_cmp_slot :: proc "contextless" (slab: ^Code_Slab_64, slot: u8, suffix: []u8, sym_id: u64) -> int {
	a_len := int(slab.canon_lens[slot]) - int(slab.prefix_len)
	a_off := int(slab.canon_offs[slot])
	b_len := len(suffix)
	n := min(a_len, b_len)
	for i in 0..<n {
		ca := slab.canon_buf[a_off + i]
		cb := suffix[i]
		if ca < cb { return -1 }
		if ca > cb { return 1 }
	}
	if a_len < b_len { return -1 }
	if a_len > b_len { return 1 }
	if slab.sym_ids[slot] < sym_id { return -1 }
	if slab.sym_ids[slot] > sym_id { return 1 }
	return 0
}

// Compare canonical suffix ONLY (ignoring sym_id) for prefix/exact lookups.
code_slab_cmp_suffix_only :: proc "contextless" (slab: ^Code_Slab_64, slot: u8, suffix: []u8) -> int {
	a_len := int(slab.canon_lens[slot]) - int(slab.prefix_len)
	a_off := int(slab.canon_offs[slot])
	b_len := len(suffix)
	n := min(a_len, b_len)
	for i in 0..<n {
		ca := slab.canon_buf[a_off + i]
		cb := suffix[i]
		if ca < cb { return -1 }
		if ca > cb { return 1 }
	}
	if a_len < b_len { return -1 }
	if a_len > b_len { return 1 }
	return 0
}

code_slab_orig_str :: #force_inline proc "contextless" (slab: ^Code_Slab_64, slot: u8) -> string {
	off := int(slab.orig_offs[slot])
	ln := int(slab.orig_lens[slot])
	return string(slab.orig_buf[off : off + ln])
}

code_slab_canon_suffix :: #force_inline proc "contextless" (slab: ^Code_Slab_64, slot: u8) -> []u8 {
	off := int(slab.canon_offs[slot])
	ln := int(slab.canon_lens[slot]) - int(slab.prefix_len)
	return slab.canon_buf[off : off + ln]
}

Code_Slab_Hit :: struct {
	slot: u8,
	dist: u8,
}

code_slab_eval_fuzzy :: proc(
	slab:          ^Code_Slab_64,
	q:             ^Code_Query_Compiled,
	init:          Hyyro_State,
	principal_acl: u64,
	out:           ^[dynamic]Code_Slab_Hit,
) {
	surv := code_slab_prefilter_fuzzy(slab, q, principal_acl)
	if surv == 0 { return }
	k := u8(q.radius)
	if q.len == 0 {
		for s := surv; s != 0; s &= s - 1 {
			slot := u8(bits.trailing_zeros(s))
			dist := u8(init.score + u64(slab.canon_lens[slot] - slab.prefix_len))
			if dist <= k { append(out, Code_Slab_Hit{slot = slot, dist = dist}) }
		}
		return
	}

	slots_buf: [64]u8
	scnt := 0
	for s := surv; s != 0; s &= s - 1 {
		slots_buf[scnt] = u8(bits.trailing_zeros(s))
		scnt += 1
	}

	handled: u64 = 0
	for i in 0..<scnt {
		if (handled & (u64(1) << uint(i))) != 0 { continue }
		target_suf := int(slab.canon_lens[slots_buf[i]] - slab.prefix_len)
		batch_slots: [4]u8
		batch_offs:  [4]u32
		bi := 0
		for j in i..<scnt {
			if (handled & (u64(1) << uint(j))) != 0 { continue }
			slot := slots_buf[j]
			if int(slab.canon_lens[slot] - slab.prefix_len) != target_suf { continue }
			handled |= u64(1) << uint(j)
			batch_slots[bi] = slot
			batch_offs[bi] = slab.canon_offs[slot]
			bi += 1
			if bi == 4 {
				scores := code_hyyro_batch4(q, init, slab.canon_buf, batch_offs, target_suf)
				for t in 0..<4 {
					if scores[t] <= k {
						append(out, Code_Slab_Hit{slot = batch_slots[t], dist = scores[t]})
					}
				}
				bi = 0
			}
		}
		for t in 0..<bi {
			slot := batch_slots[t]
			off := int(batch_offs[t])
			st := init
			for step in 0..<target_suf {
				hyyro_step(&st, q, slab.canon_buf[off + step])
			}
			if st.score <= u64(k) {
				append(out, Code_Slab_Hit{slot = slot, dist = u8(st.score)})
			}
		}
	}
}
