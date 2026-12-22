package wavefront_ocellus

import "core:math"
import "core:mem"
import "core:slice"
import "core:sync"
import "core:testing"
import "core:thread"
import abi "../../ocellus_abi"

// Deterministic SplitMix64 PRNG for tests (zero clock / nondeterminism).
Test_Rng :: struct {
	s: u64,
}

trng_next :: proc(r: ^Test_Rng) -> u64 {
	r.s += 0x9E37_79B9_7F4A_7C15
	z := r.s
	z = (z ~ (z >> 30)) * 0xBF58_476D_1CE4_E5B9
	z = (z ~ (z >> 27)) * 0x94D0_49BB_1331_11EB
	return z ~ (z >> 31)
}

str_to_runes :: proc(s: string) -> []rune {
	out := make([dynamic]rune, 0, len(s))
	for r in s { append(&out, r) }
	return out[:]
}

runes_bytes_key :: proc(rs: []rune) -> string {
	b := make([]u8, len(rs) * 4)
	for r, i in rs {
		u := u32(r)
		b[i * 4 + 0] = u8(u)
		b[i * 4 + 1] = u8(u >> 8)
		b[i * 4 + 2] = u8(u >> 16)
		b[i * 4 + 3] = u8(u >> 24)
	}
	return string(b)
}

@(test)
test_struct_sizes_and_lut_injectivity :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Hyyro_State) == 40)
	testing.expect(t, align_of(Slab_64) == 64)
	testing.expect(t, size_of(Slab_64) == 2048)
	testing.expect(t, size_of(abi.Ocellus_Receipt) == 64)
	testing.expect(t, align_of(abi.Ocellus_Receipt) == 64)

	seen_mask := u64(0)
	alphabet := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"
	testing.expect(t, len(alphabet) == 64)
	for i in 0 ..< len(alphabet) {
		bit := scalar_hash_bit(rune(alphabet[i]))
		testing.expect(t, (seen_mask & bit) == 0)
		seen_mask |= bit
	}
	testing.expect(t, seen_mask == ~u64(0))
}

@(test)
test_osa_oracle_100k_pairs_and_prefix_resume :: proc(t: ^testing.T) {
	// Explicit canonical restricted OSA check: d_OSA("ca", "abc") == 3 (NOT 2!).
	q_ca := str_to_runes("ca"); defer delete(q_ca)
	k_abc := str_to_runes("abc"); defer delete(k_abc)
	k_ac := str_to_runes("ac"); defer delete(k_ac)
	testing.expect(t, dp_distance_oracle(q_ca, k_abc, .Osa) == 3)
	testing.expect(t, dp_distance_oracle(q_ca, k_ac, .Osa) == 1)

	qc_ca, ok_ca := query_compile(q_ca, 2, .Osa)
	testing.expect(t, ok_ca)
	st := hyyro_init(qc_ca.len)
	for r in k_abc { hyyro_osa_step(&st, &qc_ca, r) }
	testing.expect(t, st.score == 3)

	st_ac := hyyro_init(qc_ca.len)
	for r in k_ac { hyyro_osa_step(&st_ac, &qc_ca, r) }
	testing.expect(t, st_ac.score == 1)

	// Hand-picked adversarial restricted-OSA cases
	pairs := [][2]string{
		{"", ""},
		{"", "abc"},
		{"abc", ""},
		{"ab", "ba"},
		{"ca", "abc"},
		{"abc", "ca"},
		{"abc", "bca"},
		{"abcd", "badc"},
		{"abab", "baba"},
		{"aa", "aa"},
		{"aab", "aba"},
		{"aabb", "bbaa"},
		{"αβγ", "αγβ"},
		{"🦀🚀✨", "🚀🦀✨"},
	}
	for p in pairs {
		a := str_to_runes(p[0]); b := str_to_runes(p[1])
		exp := dp_distance_oracle(a, b, .Osa)
		qc, qok := query_compile(a, 2, .Osa)
		testing.expect(t, qok)
		s := hyyro_init(qc.len)
		for r, idx in b {
			lb := hyyro_col_min(s, u16(idx), qc.len)
			testing.expectf(t, int(lb) <= exp, "col_min=%d > d_OSA=%d for %q/%q depth=%d", lb, exp, p[0], p[1], idx)
			hyyro_osa_step(&s, &qc, r)
		}
		testing.expectf(t, int(s.score) == exp, "score=%d != d_OSA=%d for %q/%q", s.score, exp, p[0], p[1])
		delete(a); delete(b)
	}

	// 100,000 random (query, key) pairs across lengths 0..32, radii {0, 1, 2}, U8/U16/U32.
	rng := Test_Rng{s = 0x2026_1220_0000_0001}
	qbuf: [MAX_QUERY_SCALARS]rune
	kbuf: [MAX_QUERY_SCALARS]rune
	u8_alpha := [6]rune{'a', 'b', 'c', 'd', 'e', 'f'}
	u16_alpha := [6]rune{'a', 'b', 0x03B1, 0x03B2, 0x4E2D, 0x00E9}
	u32_alpha := [6]rune{'a', 'b', 0x03B1, 0x1F980, 0x1F680, 0x1F525}

	// Fast stack-allocated 2D DP buffer for 100k pairs (0 heap allocs).
	dp_stack: [33 * 33]int
	dp_fast :: proc "contextless" (a, b: []rune, dp: []int) -> int {
		m := len(a)
		n := len(b)
		if m == 0 { return n }
		if n == 0 { return m }
		stride := n + 1
		for i in 0 ..= m { dp[i * stride] = i }
		for j in 0 ..= n { dp[j] = j }
		for i in 1 ..= m {
			ai := a[i - 1]
			for j in 1 ..= n {
				bj := b[j - 1]
				cost := 0 if ai == bj else 1
				best := dp[(i - 1) * stride + j] + 1
				ins := dp[i * stride + (j - 1)] + 1
				sub := dp[(i - 1) * stride + (j - 1)] + cost
				if ins < best { best = ins }
				if sub < best { best = sub }
				if i > 1 && j > 1 && ai == b[j - 2] && a[i - 2] == bj {
					tr := dp[(i - 2) * stride + (j - 2)] + 1
					if tr < best { best = tr }
				}
				dp[i * stride + j] = best
			}
		}
		return dp[m * stride + n]
	}

	batch_bytes: [4 * 32 * 4]u8
	for iter in 0 ..< 100_000 {
		qlen := int(trng_next(&rng) % 33)
		klen := int(trng_next(&rng) % 33)
		rad := u8(trng_next(&rng) % 3)
		w_kind := Scalar_Width(iter % 3)
		alpha: [6]rune
		switch w_kind {
		case .U8:  alpha = u8_alpha
		case .U16: alpha = u16_alpha
		case .U32: alpha = u32_alpha
		}
		for i in 0 ..< qlen { qbuf[i] = alpha[trng_next(&rng) % 6] }
		for j in 0 ..< klen { kbuf[j] = alpha[trng_next(&rng) % 6] }
		q := qbuf[:qlen]
		k := kbuf[:klen]

		exp := dp_fast(q, k, dp_stack[:])
		qc, qok := query_compile(q, rad, .Osa)
		testing.expect(t, qok)

		// Verify scalar hyyro_osa_step + hyyro_col_min admissibility at every depth 0..=L.
		s := hyyro_init(qc.len)
		for d in 0 ..= klen {
			lb := hyyro_col_min(s, u16(d), qc.len)
			if int(lb) > exp {
				testing.expectf(t, false, "iter=%d col_min=%d > exp=%d at d=%d", iter, lb, exp, d)
				return
			}
			// Check prefix-resume equivalence on every 100th pair (covers 1,000 * avg 16 = 16,000 split points!).
			if iter % 100 == 0 {
				s_res := s
				for rem in d ..< klen {
					hyyro_osa_step(&s_res, &qc, k[rem])
				}
				if int(s_res.score) != exp {
					testing.expectf(t, false, "prefix-resume mismatch iter=%d d=%d got=%d exp=%d", iter, d, s_res.score, exp)
					return
				}
			}
			if d < klen {
				hyyro_osa_step(&s, &qc, k[d])
			}
		}
		if int(s.score) != exp {
			testing.expectf(t, false, "iter=%d score=%d != exp=%d (w=%v qlen=%d klen=%d)", iter, s.score, exp, w_kind, qlen, klen)
			return
		}

		// Verify 4-way #simd[4]u64 hyyro_osa_batch4 on every 20th pair for U8/U16/U32.
		if iter % 20 == 0 {
			offs := [4]u32{0, 32, 64, 96}
			for lane in 0 ..< 4 {
				slab_write_scalars(batch_bytes[:], w_kind, offs[lane], k)
			}
			scores := hyyro_osa_batch4(&qc, hyyro_init(qc.len), w_kind, batch_bytes[:], offs, klen)
			exp_u8 := u8(min(exp, 255))
			for lane in 0 ..< 4 {
				if scores[lane] != exp_u8 {
					testing.expectf(t, false, "batch4 mismatch iter=%d w=%v lane=%d got=%d exp=%d", iter, w_kind, lane, scores[lane], exp_u8)
					return
				}
			}
		}
	}
}

@(test)
test_slab_swap_remove_planes_10k_ops :: proc(t: ^testing.T) {
	slab: Slab_64
	rng := Test_Rng{s = 0x51AB_6400_CAFE_BABE}

	for step in 0 ..< 10_000 {
		do_insert := slab.count == 0 || (slab.count < SLAB_CAP && (trng_next(&rng) % 10) < 6)
		if do_insert {
			slot := slab.count
			klen := u16(1 + (trng_next(&rng) % 12))
			mask := u64(0)
			for _ in 0 ..< int(klen) {
				ch := rune('A' + (trng_next(&rng) % 62))
				mask |= scalar_hash_bit(ch)
			}
			slab.lens[slot] = klen
			slab.values[slot] = u64(step + 1)
			slab.offsets[slot] = u32(slot)
			slab_set_slot_plane(&slab, slot, mask)
			slab.count += 1
			slab_recompute_summary(&slab)
		} else {
			idx := u8(trng_next(&rng) % u64(slab.count))
			slab_swap_remove_planes(&slab, idx)
		}

		// Verify exact transpose bit-plane invariant across all 64 bits and exact summaries!
		live_mask := ~u64(0) if slab.count == 64 else (u64(1) << slab.count) - 1
		e_min := u16(0xffff)
		e_max := u16(0)
		e_mor := u64(0)
		for s in 0 ..< int(slab.count) {
			if slab.lens[s] < e_min { e_min = slab.lens[s] }
			if slab.lens[s] > e_max { e_max = slab.lens[s] }
			e_mor |= slab.row_masks[s]
		}
		if slab.count == 0 {
			e_min = 0
		}
		testing.expect(t, slab.min_len == e_min && slab.max_len == e_max && slab.char_mask_or == e_mor)
		for b in 0 ..< 64 {
			expected_plane := u64(0)
			bit := u64(1) << uint(b)
			for s in 0 ..< int(slab.count) {
				if (slab.row_masks[s] & bit) != 0 {
					expected_plane |= u64(1) << uint(s)
				}
			}
			testing.expect(t, (slab.planes[b] & live_mask) == expected_plane)
			testing.expect(t, (slab.planes[b] &~ live_mask) == 0)
		}
	}
}

verify_node_summaries :: proc(t: ^testing.T, ref: Node_Ref, cur_prefix: ^[dynamic]rune) -> (min_l: u16, max_l: u16, mor: u64, ok: bool) {
	if ref == 0 { return 0, 0, 0, false }
	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		if slab.count == 0 { return 0, 0, 0, false }
		e_min := u16(0xffff)
		e_max := u16(0)
		e_mor := u64(0)
		tmp := make([dynamic]rune, 0, 32)
		defer delete(tmp)
		for i in 0 ..< int(slab.count) {
			slot := u8(i)
			slab_extract_suffix(slab, slot, &tmp)
			fk := make([]rune, len(cur_prefix^) + len(tmp))
			copy(fk[:len(cur_prefix^)], cur_prefix[:])
			copy(fk[len(cur_prefix^):], tmp[:])
			m := compute_runes_mask(fk)
			testing.expect(t, slab.row_masks[slot] == m)
			testing.expect(t, int(slab.lens[slot]) == len(fk))
			if slab.lens[slot] < e_min { e_min = slab.lens[slot] }
			if slab.lens[slot] > e_max { e_max = slab.lens[slot] }
			e_mor |= m
			delete(fk)
		}
		testing.expect(t, slab.min_len == e_min && slab.max_len == e_max && slab.char_mask_or == e_mor)
		return e_min, e_max, e_mor, true
	}

	h := as_header(ref)
	base := len(cur_prefix^)
	for i in 0 ..< int(h.prefix_len) {
		append(cur_prefix, node_prefix_at(h, i))
	}
	has_any := false
	e_min := u16(0xffff)
	e_max := u16(0)
	e_mor := u64(0)
	if h.has_terminal {
		has_any = true
		e_min = u16(len(cur_prefix^))
		e_max = u16(len(cur_prefix^))
		e_mor = compute_runes_mask(cur_prefix[:])
	}
	check_ch :: proc(t: ^testing.T, edge: rune, ch: Node_Ref, cur_prefix: ^[dynamic]rune, has_any: ^bool, e_min, e_max: ^u16, e_mor: ^u64) {
		append(cur_prefix, edge)
		cmn, cmx, cmor, cok := verify_node_summaries(t, ch, cur_prefix)
		resize(cur_prefix, len(cur_prefix^) - 1)
		if !cok { return }
		if !has_any^ {
			has_any^ = true
			e_min^ = cmn
			e_max^ = cmx
			e_mor^ = cmor
		} else {
			if cmn < e_min^ { e_min^ = cmn }
			if cmx > e_max^ { e_max^ = cmx }
			e_mor^ |= cmor
		}
	}
	switch h.kind {
	case .Node4:
		n := (^Node4)(h)
		for i in 0 ..< int(n.child_count) { check_ch(t, n.keys[i], n.children[i], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
	case .Node16:
		n := (^Node16)(h)
		for i in 0 ..< int(n.child_count) { check_ch(t, n.keys[i], n.children[i], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
	case .Node48:
		n := (^Node48)(h)
		for b in 0 ..< 256 {
			s := n.index[b]
			if s != 0xff { check_ch(t, rune(b), n.children[s], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0 ..< 256 {
			if n.children[b] != 0 { check_ch(t, rune(b), n.children[b], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0 ..< int(n.child_count) { check_ch(t, n.keys[i], n.children[i], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
	case .Leaf_Slab:
	}
	resize(cur_prefix, base)
	testing.expect(t, has_any && h.min_len == e_min && h.max_len == e_max && h.char_mask_or == e_mor)
	return e_min, e_max, e_mor, has_any
}

@(test)
test_art_10k_summary_soundness_and_1k_wavefront_queries :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)
	scratch := wavefront_scratch_create(4096, 4096, SLAB_CAP, 0)
	defer wavefront_scratch_destroy(&scratch)

	rng := Test_Rng{s = 0xA871_2026_1220_0002}
	pool := make([][]rune, 260)
	defer { for k in pool { delete(k) }; delete(pool) }
	pool_bytes := make([]string, 260)
	defer { for s in pool_bytes { delete(s) }; delete(pool_bytes) }

	for i in 0 ..< 260 {
		ln: int
		if i < 6 {
			ln = i // Includes "", len 1..5 terminal traps.
		} else {
			ln = 1 + int(trng_next(&rng) % 7)
		}
		k := make([]rune, ln)
		for j in 0 ..< ln {
			if i >= 240 && j == 0 {
				k[j] = rune(0x03B1 + (i - 240)) // Exercise Node_Wide!
			} else {
				k[j] = rune('a' + (trng_next(&rng) % 4))
			}
		}
		pool[i] = k
		pool_bytes[i] = runes_bytes_key(k)
	}

	oracle := make(map[string]u64)
	defer { for k, _ in oracle { delete(k) }; delete(oracle) }
	pfx_chk := make([dynamic]rune)
	defer delete(pfx_chk)

	// 10,000 random ART insert/delete operations verifying exact summary soundness.
	for step in 0 ..< 10_000 {
		idx := int(trng_next(&rng) % u64(len(pool)))
		key := pool[idx]
		skey := pool_bytes[idx]
		if (trng_next(&rng) % 10) < 6 {
			val := u64(step + 1)
			art_insert(&tree, key, val)
			if !(skey in oracle) {
				oracle[string(slice.clone(transmute([]u8)skey))] = val
			} else {
				oracle[skey] = val
			}
		} else {
			deleted := art_delete(&tree, key)
			if skey in oracle {
				testing.expect(t, deleted)
				for k, _ in oracle {
					if k == skey { delete_key(&oracle, k); delete(k); break }
				}
			} else {
				testing.expect(t, !deleted)
			}
		}
		testing.expect(t, tree.key_count == u64(len(oracle)))
		if step % 100 == 0 || step == 9_999 {
			cur_root := Node_Ref(sync.atomic_load_explicit((^uintptr)(&tree.root), .Acquire))
			if cur_root != 0 {
				clear(&pfx_chk)
				_, _, _, ok_s := verify_node_summaries(t, cur_root, &pfx_chk)
				testing.expect(t, ok_s)
			}
		}
	}

	// Build rich dictionary covering Node4/16/48/256/Node_Wide and run 1,000 wavefront queries.
	dict_tree := art_init()
	defer art_destroy(&dict_tree)
	dkeys := make([dynamic][]rune)
	dvals := make([dynamic]u64)
	seen := make(map[string]bool)
	defer {
		for k in dkeys { delete(k) }
		delete(dkeys); delete(dvals)
		for k, _ in seen { delete(k) }
		delete(seen)
	}
	tx := art_txn_begin(&dict_tree)
	add_k :: proc(tx: ^ART_Txn, dk: ^[dynamic][]rune, dv: ^[dynamic]u64, seen: ^map[string]bool, rs: []rune) {
		sk := runes_bytes_key(rs)
		if seen^[sk] { delete(sk); return }
		seen^[sk] = true
		val := u64(len(dk^)) + 100
		kc := slice.clone(rs)
		append(dk, kc)
		append(dv, val)
		art_txn_insert(tx, kc, val)
	}
	for s in ([]string{"", "a", "ab", "abc", "abcd", "ca", "ac", "dragonfly", "drgaonfly", "αβγ", "αβδ", "🦀"}) {
		rk := str_to_runes(s)
		add_k(&tx, &dkeys, &dvals, &seen, rk)
		delete(rk)
	}
	for b in 0 ..< 260 {
		rk := []rune{'p', rune(b), 'q'}
		add_k(&tx, &dkeys, &dvals, &seen, rk)
	}
	qtmp := make([dynamic]rune)
	defer delete(qtmp)
	for _ in 0 ..< 400 {
		ln := 1 + int(trng_next(&rng) % 7)
		clear(&qtmp)
		for _ in 0 ..< ln { append(&qtmp, rune('a' + (trng_next(&rng) % 5))) }
		add_k(&tx, &dkeys, &dvals, &seen, qtmp[:])
	}
	art_txn_commit(&tx)

	qbuf: [10]rune
	it: Wavefront_Iter
	for qi in 0 ..< 1_000 {
		qlen := int(trng_next(&rng) % 8)
		rad := u8(trng_next(&rng) % 3)
		if qi == 0 {
			qbuf[0] = 'c'; qbuf[1] = 'a'; qlen = 2; rad = 2
		} else {
			for j in 0 ..< qlen { qbuf[j] = rune('a' + (trng_next(&rng) % 5)) }
		}
		q := qbuf[:qlen]
		qc, qok := query_compile(q, rad, .Osa)
		testing.expect(t, qok)

		// Exhaustive oracle
		exp_map := make(map[u64]u8)
		for dk, i in dkeys {
			d := dp_distance_oracle(q, dk, .Osa)
			if d <= int(rad) { exp_map[dvals[i]] = u8(d) }
		}

		wavefront_reset(&it, &scratch, dict_tree.root, qc)
		got_map := make(map[u64]u8)
		prev_d := u8(0)
		for {
			m, has := wavefront_next(&it)
			if !has { break }
			testing.expect(t, prev_d <= m.dist)
			prev_d = m.dist
			got_map[m.value] = m.dist
		}
		testing.expect(t, it.status == .Complete)
		testing.expect(t, len(got_map) == len(exp_map))
		testing.expect(t, wavefront_probe_cost(&it) == it.nodes_popped + it.slabs_verified)
		for v, d in exp_map {
			gd, gok := got_map[v]
			testing.expect(t, gok && gd == d)
		}

		// Test result_limit and work_limit truncation ordering every 10th query.
		if qi % 10 == 0 && len(exp_map) >= 3 {
			wavefront_reset(&it, &scratch, dict_tree.root, qc, 0, 2)
			pd := u8(0)
			cnt := 0
			for {
				m, has := wavefront_next(&it)
				if !has { break }
				testing.expect(t, pd <= m.dist)
				pd = m.dist
				cnt += 1
			}
			testing.expect(t, cnt == 2 && it.status == .Incomplete_Results)

			wavefront_reset(&it, &scratch, dict_tree.root, qc, 3, 0)
			pd = 0
			for {
				m, has := wavefront_next(&it)
				if !has { break }
				testing.expect(t, pd <= m.dist)
				pd = m.dist
			}
			testing.expect(t, it.status == .Incomplete_Work || it.status == .Complete)
		}
		delete(exp_map)
		delete(got_map)
	}
}

@(test)
test_zero_warm_query_allocations_10k :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)
	rng := Test_Rng{s = 0x0A11_0C00_2026_1220}
	tx := art_txn_begin(&tree)
	kbuf: [8]rune
	for i in 0 ..< 1_024 {
		kbuf[0] = rune('a' + (i % 8))
		kbuf[1] = rune('a' + ((i / 8) % 8))
		kbuf[2] = rune('a' + ((i / 64) % 16))
		kbuf[3] = rune('a' + (trng_next(&rng) % 8))
		kbuf[4] = rune('a' + (trng_next(&rng) % 8))
		art_txn_insert(&tx, kbuf[:5], u64(i + 1))
	}
	art_txn_commit(&tx)

	scratch := wavefront_scratch_create(4096, 4096, SLAB_CAP, 0)
	defer wavefront_scratch_destroy(&scratch)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)

	it: Wavefront_Iter
	total_hits := u64(0)
	qbuf := [5]rune{'a', 'b', 'c', 'd', 'e'}
	for qi in 0 ..< 10_000 {
		qbuf[0] = rune('a' + (qi % 8))
		qbuf[3] = rune('a' + ((qi / 8) % 8))
		qc, _ := query_compile(qbuf[:], u8(qi % 3), .Osa)
		wavefront_reset(&it, &scratch, tree.root, qc)
		for {
			m, has := wavefront_next(&it)
			if !has { break }
			total_hits += m.value
		}
		testing.expect(t, it.status == .Complete)
	}
	context.allocator = orig
	testing.expect(t, total_hits > 0)
	testing.expectf(t, track.total_allocation_count == 0 && track.total_memory_allocated == 0,
		"warm queries allocated %d times (%d B)!", track.total_allocation_count, track.total_memory_allocated)
}

@(test)
test_diff_iter_replay_and_subtree_skipping :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)
	tx0 := art_txn_begin(&tree)
	for i in 0 ..< 1_000 {
		k := [4]rune{rune('a' + (i / 100)), rune('a' + ((i / 10) % 10)), rune('a' + (i % 10)), 'x'}
		art_txn_insert(&tx0, k[:], u64(i + 1))
	}
	art_txn_commit(&tx0)
	snap_a := snapshot_acquire(&tree, 0)
	defer snapshot_release(&tree, snap_a)

	tx1 := art_txn_begin(&tree)
	// Update 2, delete 2, insert 3 in narrow branches (most subtrees unchanged!)
	k_upd1 := [4]rune{'a', 'a', 'a', 'x'}
	k_upd2 := [4]rune{'e', 'e', 'e', 'x'}
	k_del1 := [4]rune{'b', 'b', 'b', 'x'}
	k_del2 := [4]rune{'j', 'j', 'j', 'x'}
	k_ins1 := [4]rune{'a', 'a', 'a', 'y'}
	k_ins2 := [5]rune{'k', 'k', 'k', 'k', 'k'}
	k_ins3 := [3]rune{0x03B1, 0x03B2, 0x03B3}
	art_txn_insert(&tx1, k_upd1[:], 9001)
	art_txn_insert(&tx1, k_upd2[:], 9002)
	testing.expect(t, art_txn_delete(&tx1, k_del1[:]))
	testing.expect(t, art_txn_delete(&tx1, k_del2[:]))
	art_txn_insert(&tx1, k_ins1[:], 9003)
	art_txn_insert(&tx1, k_ins2[:], 9004)
	art_txn_insert(&tx1, k_ins3[:], 9005)
	art_txn_commit(&tx1)
	snap_b := snapshot_acquire(&tree, 1)
	defer snapshot_release(&tree, snap_b)

	skipped := 0
	diffs := art_diff(snap_a.root, snap_b.root, &skipped)
	defer diff_destroy(diffs)
	testing.expect(t, len(diffs) == 7)
	testing.expectf(t, skipped > 0, "expected O(1) skipped unchanged subtrees, got 0")

	// Replay diff onto map_a -> exact equality with map_b.
	map_a := make(map[string]u64)
	map_b := make(map[string]u64)
	defer {
		for k, _ in map_a { delete(k) }
		for k, _ in map_b { delete(k) }
		delete(map_a); delete(map_b)
	}
	kva := make([dynamic]ART_KV); kvb := make([dynamic]ART_KV); pbuf := make([dynamic]rune)
	defer {
		for kv in kva { delete(kv.key) }
		for kv in kvb { delete(kv.key) }
		delete(kva); delete(kvb); delete(pbuf)
	}
	art_collect_sorted(snap_a.root, &kva, &pbuf)
	clear(&pbuf)
	art_collect_sorted(snap_b.root, &kvb, &pbuf)
	for kv in kva { map_a[runes_bytes_key(kv.key)] = kv.value }
	for kv in kvb { map_b[runes_bytes_key(kv.key)] = kv.value }

	for d in diffs {
		sk := runes_bytes_key(d.key)
		switch d.op {
		case .Insert:
			map_a[sk] = d.new_val
		case .Update:
			testing.expect(t, map_a[sk] == d.old_val)
			map_a[sk] = d.new_val
			delete(sk)
		case .Delete:
			testing.expect(t, map_a[sk] == d.old_val)
			for k, _ in map_a {
				if k == sk { delete_key(&map_a, k); delete(k); break }
			}
			delete(sk)
		}
	}
	testing.expect(t, len(map_a) == len(map_b))
	for k, v in map_b {
		av, aok := map_a[k]
		testing.expect(t, aok && av == v)
	}
}

@(test)
test_flight_moments_blowup5_guard :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)
	scratch := wavefront_scratch_create(2048, 2048, SLAB_CAP, 0)
	defer wavefront_scratch_destroy(&scratch)

	// Populate keys at depths 1, 2, 3, and 6.
	tx0 := art_txn_begin(&tree)
	art_txn_insert(&tx0, []rune{'a'}, 1)
	art_txn_insert(&tx0, []rune{'a', 'b'}, 2)
	art_txn_insert(&tx0, []rune{'a', 'b', 'c'}, 3)
	art_txn_insert(&tx0, []rune{'a', 'b', 'c', 'd', 'e', 'f'}, 6)
	art_txn_commit(&tx0)
	snap_pre := snapshot_acquire(&tree, 0)
	pinned_se := sync.atomic_load_explicit(&tree.global_stat_ep, .Acquire)

	// Pending non-rebalancing local mutation at hop depth D = 5 ("abcdefg").
	pend: Pending_Mutation
	pend.active = true
	pend.hop_depth_d = 5
	pend.is_rebalancing = false
	pend.mutates_global_stat = false
	pend.path_prefix[0] = 'a'; pend.path_prefix[1] = 'b'; pend.path_prefix[2] = 'c'
	pend.path_prefix[3] = 'd'; pend.path_prefix[4] = 'e'
	pend.path_len = 5
	guard := Flight_Guard{pinned_stat_epoch = pinned_se, current_stat_epoch = pinned_se, pending = pend}

	q, _ := query_compile([]rune{'a', 'b'}, 2, .Osa)
	out_pre: [32]Wavefront_Match
	out_post: [32]Wavefront_Match

	// Allowed: k = 3 < D = 5 with pinned global_stat_epoch and non-rebalancing locality!
	r_ok := flight_moments_read_bounded(&tree, snap_pre, guard, q, 3, []rune{'a'}, &scratch, out_pre[:])
	testing.expect(t, r_ok.allowed && r_ok.bit_identical_guarantee && r_ok.reason == .Ok_Zero_Wait)

	// Fail-closed: k = 5 >= D = 5.
	r_d := flight_moments_read_bounded(&tree, snap_pre, guard, q, 5, []rune{'a'}, &scratch, out_pre[:])
	testing.expect(t, !r_d.allowed && r_d.reason == .Refused_Depth_At_Or_Beyond_D)

	// Fail-closed: rebalancing in flight.
	g_reb := guard; g_reb.pending.is_rebalancing = true
	r_reb := flight_moments_read_bounded(&tree, snap_pre, g_reb, q, 2, []rune{'a'}, &scratch, out_pre[:])
	testing.expect(t, !r_reb.allowed && r_reb.reason == .Refused_Rebalance_In_Flight)

	// Fail-closed: global-stat mutation flag.
	g_gsm := guard; g_gsm.pending.mutates_global_stat = true
	r_gsm := flight_moments_read_bounded(&tree, snap_pre, g_gsm, q, 2, []rune{'a'}, &scratch, out_pre[:])
	testing.expect(t, !r_gsm.allowed && r_gsm.reason == .Refused_Global_Stat_Mutation)

	// Commit mutation at depth 6 without bumping global_stat_ep -> pre and post k=3 reads are bit-identical!
	tx1 := art_txn_begin(&tree)
	art_txn_insert(&tx1, []rune{'a', 'b', 'c', 'd', 'e', 'g'}, 7)
	art_txn_commit(&tx1, false)
	snap_post := snapshot_acquire(&tree, 1)

	guard_done := Flight_Guard{pinned_stat_epoch = pinned_se, current_stat_epoch = pinned_se}
	r_post := flight_moments_read_bounded(&tree, snap_post, guard_done, q, 3, []rune{'a'}, &scratch, out_post[:])
	testing.expect(t, r_post.allowed && r_post.matches_emitted == r_ok.matches_emitted)
	for i in 0 ..< int(r_ok.matches_emitted) {
		testing.expect(t, out_pre[i] == out_post[i])
	}

	// Commit mutation that bumps global_stat_ep -> stale pinned_stat_epoch fails closed!
	tx2 := art_txn_begin(&tree)
	art_txn_insert(&tx2, []rune{'a', 'x'}, 99)
	art_txn_commit(&tx2, true)
	r_drift := flight_moments_read_bounded(&tree, snap_post, guard, q, 2, []rune{'a'}, &scratch, out_pre[:])
	testing.expect(t, !r_drift.allowed && r_drift.reason == .Refused_Global_Stat_Drift)

	snapshot_release(&tree, snap_pre)
	snapshot_release(&tree, snap_post)
}

@(test)
test_twocell_acl_blowup2_negative_control :: proc(t: ^testing.T) {
	// W0: permitted region P = 0x1 only.
	// W1: identical keys in P = 0x1 PLUS disconnected hidden key(s) in H = 0x2 altering root summary!
	w0 := art_init(); defer art_destroy(&w0)
	w1 := art_init(); defer art_destroy(&w1)
	REGION_P :: u32(0x1)
	REGION_H :: u32(0x2)

	tx0 := art_txn_begin(&w0)
	tx1 := art_txn_begin(&w1)
	for s in ([]string{"alpha", "alphe", "alphi", "bravo"}) {
		rk := str_to_runes(s)
		art_txn_insert_region(&tx0, rk, 10 + u64(len(s)), REGION_P)
		art_txn_insert_region(&tx1, rk, 10 + u64(len(s)), REGION_P)
		delete(rk)
	}
	// Hidden disconnected cell key in W1 only (changes root.char_mask_or and root.max_len!).
	hid := str_to_runes("vwxyz123")
	art_txn_insert_region(&tx1, hid, 999, REGION_H)
	delete(hid)
	art_txn_commit(&tx0)
	art_txn_commit(&tx1)

	sc0 := wavefront_scratch_create(1024, 1024, SLAB_CAP, 64)
	sc1 := wavefront_scratch_create(1024, 1024, SLAB_CAP, 64)
	defer { wavefront_scratch_destroy(&sc0); wavefront_scratch_destroy(&sc1) }

	// Query shares 0 bits with P (popcnt > radius=2), yet passes root summary in W1 because of hidden key!
	q_probe := str_to_runes("vwxyz12"); defer delete(q_probe)
	qc, _ := query_compile(q_probe, 2, .Osa)

	// 1. Negative control (unguarded): opening trajectory LEAKS hidden cell H!
	it0, it1: Wavefront_Iter
	wavefront_reset(&it0, &sc0, w0.root, qc, 0, 0, nil)
	for { _, has := wavefront_next(&it0); if !has { break } }
	wavefront_reset(&it1, &sc1, w1.root, qc, 0, 0, nil)
	for { _, has := wavefront_next(&it1); if !has { break } }
	// W0 prunes root immediately (0 slabs verified); W1 opens root slab because hidden key widened max_len/mask!
	testing.expect(t, it0.slabs_verified == 0 && it1.slabs_verified > 0)
	testing.expect(t, wavefront_probe_cost(&it0) != wavefront_probe_cost(&it1))

	// 2. Guarded TwoCell view: R ⊆ P_i blocks tainted shared root fail-closed BEFORE reading summary!
	view_ok := TwoCell_View{permitted_view_p = REGION_P, consult_region_r = REGION_P, hidden_cells = REGION_H, strict_acl = true}
	wavefront_reset(&it1, &sc1, w1.root, qc, 0, 0, &view_ok)
	_, has_g := wavefront_next(&it1)
	testing.expect(t, !has_g && it1.status == .Refused_Acl && it1.acl_blocked_nodes == 1 && it1.slabs_verified == 0)

	// 3. Guarded TwoCell view: illegal request R = P | H fails R ⊆ P_i immediately!
	view_bad := TwoCell_View{permitted_view_p = REGION_P, consult_region_r = REGION_P | REGION_H, hidden_cells = REGION_H, strict_acl = true}
	wavefront_reset(&it0, &sc0, w0.root, qc, 0, 0, &view_bad)
	testing.expect(t, it0.status == .Refused_Acl && it0.slabs_verified == 0)

	// 4. Clean pure P_i view in W0 succeeds with exact trace!
	wavefront_reset(&it0, &sc0, w0.root, qc, 0, 0, &view_ok)
	testing.expect(t, it0.status == .Complete && it0.consult_mask == REGION_P)
}

Ebr_Reader_Ctx :: struct {
	tree:        ^Wavefront_ART,
	slot:        int,
	barrier:     ^sync.Barrier,
	fixed_count: int,
	failed:      bool,
}

ebr_reader_proc :: proc(w: ^thread.Thread) {
	ctx := (^Ebr_Reader_Ctx)(w.data)
	sync.barrier_wait(ctx.barrier)
	kbuf: [5]rune
	kbuf[0] = 'f'; kbuf[1] = 'i'; kbuf[2] = 'x'
	for _ in 0 ..< 1_024 {
		snap := snapshot_acquire(ctx.tree, ctx.slot)
		for i in 0 ..< ctx.fixed_count {
			kbuf[3] = rune('a' + (i / 26))
			kbuf[4] = rune('a' + (i % 26))
			v, ok := art_get_ref(snap.root, kbuf[:])
			if !ok || v != u64(i + 1) {
				ctx.failed = true
				snapshot_release(ctx.tree, snap)
				return
			}
		}
		snapshot_release(ctx.tree, snap)
	}
}

@(test)
test_ebr_4_reader_stress_5_repeats_and_rollback :: proc(t: ^testing.T) {
	for repeat in 0 ..< 5 {
		tree := art_init()
		FIXED :: 48
		kbuf: [5]rune
		kbuf[0] = 'f'; kbuf[1] = 'i'; kbuf[2] = 'x'
		tx0 := art_txn_begin(&tree)
		for i in 0 ..< FIXED {
			kbuf[3] = rune('a' + (i / 26))
			kbuf[4] = rune('a' + (i % 26))
			art_txn_insert(&tx0, kbuf[:], u64(i + 1))
		}
		art_txn_commit(&tx0)

		// Verify genuine rollback arena reclamation (including chunk count + total_allocated + used bytes!).
		chunks_before := len(tree.cur_arena.chunks)
		alloc_before := tree.cur_arena.total_allocated
		used_before := epoch_arena_used_bytes(tree.cur_arena)
		tx_rb := art_txn_begin(&tree)
		tbuf: [5]rune
		tbuf[0] = 'r'; tbuf[1] = 'b'; tbuf[2] = 'k'
		for i in 0 ..< 400 {
			tbuf[3] = rune('a' + (i / 26))
			tbuf[4] = rune('a' + (i % 26))
			art_txn_insert(&tx_rb, tbuf[:], u64(9000 + i))
		}
		testing.expect(t, epoch_arena_used_bytes(tree.cur_arena) > used_before)
		art_txn_rollback(&tx_rb)
		testing.expect(t, len(tree.cur_arena.chunks) == chunks_before)
		testing.expect(t, tree.cur_arena.total_allocated == alloc_before)
		testing.expect(t, epoch_arena_used_bytes(tree.cur_arena) == used_before)
		testing.expect(t, tree.key_count == FIXED)

		// Spawn 4 concurrent EBR readers under continuous writes + rollbacks.
		barrier: sync.Barrier
		sync.barrier_init(&barrier, 5)
		ctxs: [4]Ebr_Reader_Ctx
		workers: [4]^thread.Thread
		for i in 0 ..< 4 {
			ctxs[i] = Ebr_Reader_Ctx{tree = &tree, slot = i + 1, barrier = &barrier, fixed_count = FIXED}
			workers[i] = thread.create(ebr_reader_proc)
			workers[i].data = rawptr(&ctxs[i])
			thread.start(workers[i])
		}
		sync.barrier_wait(&barrier)
		dbuf: [5]rune
		dbuf[0] = 'd'; dbuf[1] = 'y'; dbuf[2] = 'n'
		for batch in 0 ..< 40 {
			tx := art_txn_begin(&tree)
			for j in 0 ..< 12 {
				id := batch * 12 + j
				dbuf[3] = rune('a' + (id / 26))
				dbuf[4] = rune('a' + (id % 26))
				art_txn_insert(&tx, dbuf[:], u64(5000 + repeat * 1000 + id))
			}
			if batch % 3 == 2 {
				art_txn_rollback(&tx)
			} else {
				art_txn_commit(&tx)
			}
		}
		for i in 0 ..< 4 {
			thread.join(workers[i])
			thread.destroy(workers[i])
			testing.expectf(t, !ctxs[i].failed, "repeat=%d reader=%d observed torn read", repeat, i)
		}
		art_destroy(&tree)
	}
}

@(test)
test_ocellus_abi_nb2_g1_belnap_and_finite_guards :: proc(t: ^testing.T) {
	c0 := abi.Causal_Stamp{source_epoch = 10, available_epoch = 12, origin_root = 0xAA55}
	c_bad := abi.Causal_Stamp{source_epoch = 13, available_epoch = 12, origin_root = 0xAA55}

	it: Wavefront_Iter
	it.nodes_popped = 4
	it.slabs_verified = 3
	it.consult_mask = 0x5
	it.status = .Complete

	// Valid receipt bills probe_cost = nodes_popped + slabs_verified = 7.
	rec, ok := wavefront_emit_match_receipt(101, 0.0, 0.0, c0, &it)
	testing.expect(t, ok && rec.ocellus == .Wavefront_Art && rec.probe_cost == 7 && rec.consult_mask == 0x5)
	testing.expect(t, (rec.flags & abi.OCELLUS_FLAG_EXACT_ZERO) != 0)

	// Camp 5 First Light: NaN, +Inf, -Inf, inverted bounds, and causal violations refused fail-closed.
	_, ok_nan := wavefront_emit_match_receipt(101, math.nan_f64(), 1.0, c0, &it)
	_, ok_pinf := wavefront_emit_match_receipt(101, 0.0, math.inf_f64(1), c0, &it)
	_, ok_ninf := wavefront_emit_match_receipt(101, math.inf_f64(-1), 1.0, c0, &it)
	_, ok_inv := wavefront_emit_match_receipt(101, 2.0, 1.0, c0, &it)
	_, ok_caus := wavefront_emit_match_receipt(101, 1.0, 1.0, c_bad, &it)
	testing.expect(t, !ok_nan && !ok_pinf && !ok_ninf && !ok_inv && !ok_caus)

	// Belnap 4-valued join: True ⊔ False = Contested (absorbing).
	r_t, _ := abi.ocellus_make_receipt(.Wavefront_Art, 1, 0, 1.0, 1.0, c0, 0, .True, .Unresolved_Identity, .Iron_Exact, abi.Probe_Action{probe_cost = 1, consult_region_r = 1})
	r_f, _ := abi.ocellus_make_receipt(.Wavefront_Art, 1, 0, 1.0, 1.0, c0, 0x1234, .False, .Confirmed_Distinct, .Iron_Exact, abi.Probe_Action{probe_cost = 1, consult_region_r = 1})
	testing.expect(t, wavefront_join_belnap(r_t, r_f) == .Contested)
	r_c := wavefront_emit_contested_receipt(1, 12, 2, 1)
	testing.expect(t, r_c.belnap == .Contested && r_c.identity == .Refused_Fail_Closed)

	// NB2-G1: S_256 handle permutation + epoch_offset = 4096 invariance!
	EPOCH_OFFSET :: u64(4096)
	c_shift := abi.Causal_Stamp{
		source_epoch    = c0.source_epoch + EPOCH_OFFSET,
		available_epoch = c0.available_epoch + EPOCH_OFFSET,
		origin_root     = c0.origin_root,
	}
	perm: [256]u64
	for i in 0 ..< 256 {
		// Bijection mod 256: (i * 197 + 73) mod 256 (gcd(197, 256) == 1).
		perm[i] = u64((i * 197 + 73) & 255) + 10_000
	}
	for i in 0 ..< 256 {
		j := (i + 1) & 255
		// Equal OSA distances -> .Confirmed_Tie regardless of handle permutation!
		ra, oka := wavefront_compare_matches_epistemic(u64(i + 1), 1.0, 1.0, u64(j + 1), 1.0, 1.0, c0, 0, 7, 0x1)
		rb, okb := wavefront_compare_matches_epistemic(perm[i], 1.0, 1.0, perm[j], 1.0, 1.0, c_shift, 0, 7, 0x1)
		testing.expect(t, oka && okb)
		testing.expect(t, ra.identity == .Confirmed_Tie && rb.identity == .Confirmed_Tie)
		testing.expect(t, rb.available_epoch == ra.available_epoch + EPOCH_OFFSET)
		rb_unshifted := rb
		rb_unshifted.available_epoch -= EPOCH_OFFSET
		testing.expect(t, abi.ocellus_epistemic_equal(ra, rb_unshifted))

		// Strictly distinct distances with witness -> .Confirmed_Distinct invariant under S_256 + epoch_offset.
		da, okda := wavefront_compare_matches_epistemic(u64(i + 1), 0.0, 0.0, u64(j + 1), 2.0, 2.0, c0, 0xDEADBEEF, 7, 0x1)
		db, okdb := wavefront_compare_matches_epistemic(perm[i], 0.0, 0.0, perm[j], 2.0, 2.0, c_shift, 0xDEADBEEF, 7, 0x1)
		testing.expect(t, okda && okdb && da.identity == .Confirmed_Distinct && db.identity == .Confirmed_Distinct)
		db_unshifted := db
		db_unshifted.available_epoch -= EPOCH_OFFSET
		testing.expect(t, abi.ocellus_epistemic_equal(da, db_unshifted))
	}
}
