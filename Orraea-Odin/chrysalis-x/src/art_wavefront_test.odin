package chrysalis_x

import "core:slice"
import "core:sync"
import "core:testing"
import "core:thread"

to_runes :: proc(s: string) -> []rune {
	out := make([]rune, len(s))
	i := 0
	for r in s {
		out[i] = r
		i += 1
	}
	// Shrink exact rune count if multi-byte UTF-8 existed
	if i == len(out) { return out }
	exact := make([]rune, i)
	copy(exact, out[:i])
	delete(out)
	return exact
}

runes_key_from_str :: proc(rs: ^[dynamic]rune, s: string) -> []rune {
	clear(rs)
	for r in s { append(rs, r) }
	return rs[:]
}

verify_all_node_summaries :: proc(t: ^testing.T, ref: Node_Ref, cur_prefix: ^[dynamic]rune) -> (min_l: u16, max_l: u16, mor: u64, ok: bool) {
	if ref == 0 { return 0, 0, 0, false }
	if node_is_leaf(ref) {
		slab := as_leaf(ref)
		if slab.count == 0 { return 0, 0, 0, false }
		e_min := u16(0xffff)
		e_max := u16(0)
		e_mor := u64(0)
		tmp := make([dynamic]rune, 0, 32)
		defer delete(tmp)
		for i in 0..<int(slab.count) {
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
	for i in 0..<int(h.prefix_len) {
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

	check_child :: proc(t: ^testing.T, edge: rune, ch: Node_Ref, cur_prefix: ^[dynamic]rune, has_any: ^bool, e_min, e_max: ^u16, e_mor: ^u64) {
		append(cur_prefix, edge)
		cmn, cmx, cmor, cok := verify_all_node_summaries(t, ch, cur_prefix)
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
		for i in 0..<int(n.child_count) { check_child(t, n.keys[i], n.children[i], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
	case .Node16:
		n := (^Node16)(h)
		for i in 0..<int(n.child_count) { check_child(t, n.keys[i], n.children[i], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
	case .Node48:
		n := (^Node48)(h)
		for b in 0..<256 {
			s := n.index[b]
			if s != 0xff { check_child(t, rune(b), n.children[s], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
		}
	case .Node256:
		n := (^Node256)(h)
		for b in 0..<256 {
			if n.children[b] != 0 { check_child(t, rune(b), n.children[b], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
		}
	case .Node_Wide:
		n := (^Node_Wide)(h)
		for i in 0..<int(n.child_count) { check_child(t, n.keys[i], n.children[i], cur_prefix, &has_any, &e_min, &e_max, &e_mor) }
	case .Leaf_Slab:
	}

	resize(cur_prefix, base)
	testing.expect(t, has_any)
	testing.expectf(t, h.min_len == e_min && h.max_len == e_max && h.char_mask_or == e_mor,
		"summary mismatch on kind=%v pfx_len=%d has_term=%v: got (%d,%d,0x%x) expected (%d,%d,0x%x)",
		h.kind, h.prefix_len, h.has_terminal, h.min_len, h.max_len, h.char_mask_or, e_min, e_max, e_mor)
	return e_min, e_max, e_mor, has_any
}

@(test)
test_art_wavefront_ordering_truncation_and_oracle_parity :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)

	// Populate rich dictionary exercising prefix compression, terminal internal nodes,
	// Node4->Node16->Node48->Node256->Node_Wide promotions, and multi-slab splits.
	dict_keys := make([dynamic][]rune)
	dict_vals := make([dynamic]u64)
	defer {
		for k in dict_keys { delete(k) }
		delete(dict_keys); delete(dict_vals)
	}

	rng := KRng{s = 0xa076_1d64_78bd_642f}
	seen := make(map[string]bool)
	defer delete(seen)

	tx := art_txn_begin(&tree)
	add_word :: proc(tx: ^ART_Txn, dk: ^[dynamic][]rune, dv: ^[dynamic]u64, seen: ^map[string]bool, rs: []rune) {
		// Encode unique key string for seen dedup
		enc := make([]u8, len(rs) * 4)
		for r, i in rs {
			u := u32(r)
			enc[i*4] = u8(u); enc[i*4+1] = u8(u>>8); enc[i*4+2] = u8(u>>16); enc[i*4+3] = u8(u>>24)
		}
		s := string(enc)
		if seen^[s] {
			delete(enc)
			return
		}
		seen^[s] = true
		val := u64(len(dk^)) + 100
		kc := make([]rune, len(rs))
		copy(kc, rs)
		append(dk, kc)
		append(dv, val)
		art_txn_insert(tx, kc, val)
		delete(enc)
	}

	// Add explicit prefix + terminal traps (tests Catch #6 & #8!)
	tmp_r := make([dynamic]rune)
	defer delete(tmp_r)
	explicit := []string{
		"", "a", "ab", "abc", "abcd", "abce", "xabce", "dragonfly", "drgaonfly", "dragonfy", "dragon",
		"supercalifragilistic", "supercalifragilistic2", "αβγ", "αβδ", "🦀",
	}
	for s in explicit {
		add_word(&tx, &dict_keys, &dict_vals, &seen, runes_key_from_str(&tmp_r, s))
	}
	// Add 260 distinct single-byte prefixes to force Node256 + >256 wide/Unicode to force Node_Wide
	for b in 0..<260 {
		rs := []rune{rune('p'), rune(b), rune('q')}
		add_word(&tx, &dict_keys, &dict_vals, &seen, rs)
	}
	// Add 500 random keys from small alphabet so radius-2 matches densely
	for _ in 0..<500 {
		ln := 1 + int(krng_next(&rng) % 10)
		clear(&tmp_r)
		for _ in 0..<ln {
			append(&tmp_r, rune('a' + (krng_next(&rng) % 5)))
		}
		add_word(&tx, &dict_keys, &dict_vals, &seen, tmp_r[:])
	}
	art_txn_commit(&tx)

	// Run 50 queries across both policies, radii 0..2, empty query, and caps!
	queries := [dynamic][]rune{}
	defer { for q in queries { delete(q) }; delete(queries) }
	for s in ([]string{"", "ab", "abcd", "dragonfly", "supercalifragilistic", "αβγ"}) {
		append(&queries, to_runes(s))
	}
	for _ in 0..<44 {
		ln := int(krng_next(&rng) % 9)
		q := make([]rune, ln)
		for i in 0..<ln { q[i] = rune('a' + (krng_next(&rng) % 5)) }
		append(&queries, q)
	}

	for q in queries {
		for policy in ([]Policy{.Osa, .Levenshtein}) {
			qc, ok := query_compile(q, 2, policy)
			testing.expect(t, ok)

			// Exhaustive oracle
			oracle := make(map[u64]u8)
			defer delete(oracle)
			for dk, i in dict_keys {
				d := DP_Oracle(q, dk, policy)
				if d <= 2 {
					oracle[dict_vals[i]] = u8(d)
				}
			}

			it: Wavefront_Iter
			wavefront_init(&it, tree.root, qc)
			got := make(map[u64]u8)
			defer delete(got)
			prev_d := u8(0)
			for {
				m, has := wavefront_next(&it)
				if !has { break }
				testing.expectf(t, prev_d <= m.dist, "wavefront emitted out of distance order: prev=%d cur=%d", prev_d, m.dist)
				prev_d = m.dist
				got[m.value] = m.dist
			}
			testing.expect(t, it.status == .Complete)
			wavefront_destroy(&it)

			testing.expectf(t, len(got) == len(oracle), "parity count mismatch: got=%d oracle=%d", len(got), len(oracle))
			for val, dist in oracle {
				gd, gok := got[val]
				testing.expect(t, gok && gd == dist)
			}

			// Verify Limits.results truncation preserves minimum distances first!
			if len(oracle) >= 3 {
				it_cap: Wavefront_Iter
				wavefront_init(&it_cap, tree.root, qc, 0, 2)
				capped := make([dynamic]Wavefront_Match)
				defer delete(capped)
				for {
					m, has := wavefront_next(&it_cap)
					if !has { break }
					append(&capped, m)
				}
				// Next call hits results limit
				_, extra := wavefront_next(&it_cap)
				testing.expect(t, !extra && len(capped) == 2 && it_cap.status == .Incomplete_Results)
				testing.expect(t, capped[0].dist <= capped[1].dist)
				wavefront_destroy(&it_cap)
			}
		}
	}
}

@(test)
test_art_summary_delete_soundness_10000_ops :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)

	rng := KRng{s = 0xd1b5_4a32_d192_ed03}
	// Pool of 250 short keys so inserts, overwrites, deletes, and node collapses happen frequently
	pool := make([dynamic][]rune, 250)
	defer { for k in pool { delete(k) }; delete(pool) }
	for i in 0..<250 {
		ln := 1 + int(krng_next(&rng) % 7)
		if i < 10 { ln = i % 4 } // includes len 0, 1, 2, 3 terminal prefixes!
		k := make([]rune, ln)
		for j in 0..<ln { k[j] = rune('a' + (krng_next(&rng) % 4)) }
		pool[i] = k
	}

	oracle := make(map[int]u64) // canonical unique key via pool map? wait: pool could have duplicates -> dedup via byte key!
	delete(oracle)
	str_oracle := make(map[string]u64)
	defer {
		for k, _ in str_oracle { delete(k) }
		delete(str_oracle)
	}

	pool_strs := make([]string, len(pool))
	defer { for s in pool_strs { delete(s) }; delete(pool_strs) }
	for rs, i in pool {
		buf := make([]u8, len(rs))
		for r, j in rs { buf[j] = u8(r) }
		pool_strs[i] = string(buf)
	}

	pfx_check := make([dynamic]rune)
	defer delete(pfx_check)

	for step in 0..<10_000 {
		idx := int(krng_next(&rng) % u64(len(pool)))
		key := pool[idx]
		skey := pool_strs[idx]
		op := krng_next(&rng) % 10
		if op < 6 {
			val := u64(step + 1)
			art_insert(&tree, key, val)
			if !(skey in str_oracle) {
				str_oracle[string(slice.clone(transmute([]u8)skey))] = val
			} else {
				str_oracle[skey] = val
			}
		} else {
			deleted := art_delete(&tree, key)
			if skey in str_oracle {
				testing.expect(t, deleted)
				// remove & free key string
				for k, _ in str_oracle {
					if k == skey {
						delete_key(&str_oracle, k)
						delete(k)
						break
					}
				}
			} else {
				testing.expect(t, !deleted)
			}
		}
		testing.expect(t, tree.key_count == u64(len(str_oracle)))

		// Verify exact summary soundness & zero stale-mask every 50 ops + final state
		if step % 50 == 0 || step == 9_999 {
			if tree.root != 0 {
				clear(&pfx_check)
				_, _, _, ok_s := verify_all_node_summaries(t, tree.root, &pfx_check)
				testing.expect(t, ok_s)
			}
			// Also check a radius-2 Wavefront match against oracle!
			q := []rune{'a', 'b', 'c'}
			qc, _ := query_compile(q, 2, .Osa)
			expected_cnt := 0
			for ks, _ in str_oracle {
				kr := to_runes(ks)
				if DP_Oracle(q, kr, .Osa) <= 2 { expected_cnt += 1 }
				delete(kr)
			}
			it: Wavefront_Iter
			wavefront_init(&it, tree.root, qc)
			got_cnt := 0
			for {
				_, has := wavefront_next(&it)
				if !has { break }
				got_cnt += 1
			}
			wavefront_destroy(&it)
			testing.expectf(t, got_cnt == expected_cnt, "step=%d wavefront count %d != oracle %d", step, got_cnt, expected_cnt)
		}
	}
}

ART_Reader_Ctx :: struct {
	tree:        ^Chrysalis_ART,
	slot:        int,
	barrier:     ^sync.Barrier,
	fixed_count: int,
	failed:      bool,
}

art_reader_worker :: proc(w: ^thread.Thread) {
	ctx := cast(^ART_Reader_Ctx)w.data
	sync.barrier_wait(ctx.barrier)
	tmp := make([dynamic]rune, 0, 16)
	defer delete(tmp)
	for _ in 0..<2_048 {
		snap := snapshot_acquire(ctx.tree, ctx.slot)
		for i in 0..<ctx.fixed_count {
			clear(&tmp)
			append(&tmp, rune('f'), rune('i'), rune('x'), rune('a' + (i / 26)), rune('a' + (i % 26)))
			v, ok := art_get_ref(snap.root, tmp[:])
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
test_art_ebr_concurrency_rollback_diff_and_wire :: proc(t: ^testing.T) {
	tree := art_init()
	defer art_destroy(&tree)

	FIXED :: 48
	tmp := make([dynamic]rune, 0, 16)
	defer delete(tmp)

	tx0 := art_txn_begin(&tree)
	for i in 0..<FIXED {
		clear(&tmp)
		append(&tmp, rune('f'), rune('i'), rune('x'), rune('a' + (i / 26)), rune('a' + (i % 26)))
		art_txn_insert(&tx0, tmp[:], u64(i + 1))
	}
	art_txn_commit(&tx0)

	// 1. Verify uncommitted rollback reclaims 100% of transaction arena bytes/chunks immediately!
	alloc_before := tree.cur_arena.total_allocated
	tx_rb := art_txn_begin(&tree)
	for i in 0..<200 {
		clear(&tmp)
		append(&tmp, rune('t'), rune('m'), rune('p'), rune('a' + (i / 26)), rune('a' + (i % 26)))
		art_txn_insert(&tx_rb, tmp[:], u64(i + 999))
	}
	art_txn_rollback(&tx_rb)
	testing.expect(t, tree.cur_arena.total_allocated == alloc_before && tree.key_count == FIXED)

	// Capture Epoch A via reader slot 0 for Diff verification later
	snap_a := snapshot_acquire(&tree, 0)

	// 2. Spawn 4 concurrent readers pinning EBR snapshots across repeated writes + rollbacks
	barrier: sync.Barrier
	sync.barrier_init(&barrier, 5)
	ctxs: [4]ART_Reader_Ctx
	workers: [4]^thread.Thread
	for i in 0..<4 {
		ctxs[i] = ART_Reader_Ctx{tree = &tree, slot = i + 1, barrier = &barrier, fixed_count = FIXED}
		workers[i] = thread.create(art_reader_worker)
		workers[i].data = rawptr(&ctxs[i])
		thread.start(workers[i])
	}
	sync.barrier_wait(&barrier)
	for batch in 0..<40 {
		tx := art_txn_begin(&tree)
		for j in 0..<8 {
			id := batch * 8 + j
			clear(&tmp)
			append(&tmp, rune('d'), rune('y'), rune('n'), rune('a' + (id / 26)), rune('a' + (id % 26)))
			art_txn_insert(&tx, tmp[:], u64(id + 5000))
		}
		if batch % 4 == 3 {
			art_txn_rollback(&tx)
		} else {
			art_txn_commit(&tx)
		}
	}
	for i in 0..<4 {
		thread.join(workers[i])
		thread.destroy(workers[i])
		testing.expect(t, !ctxs[i].failed)
	}

	// Update 2 keys from FIXED & insert a new key to exercise Update + Insert in Diff (keep fixed unmodified ones untouched)
	tx_up := art_txn_begin(&tree)
	k_mod := []rune{'f', 'i', 'x', 'a', 'b'}
	art_txn_insert(&tx_up, k_mod, 777777)
	art_txn_commit(&tx_up)

	snap_b := snapshot_acquire(&tree, 1)

	// 3. O(Δ log N) Diff_Iter replay check: apply diff(snap_a, snap_b) to A's map -> exact equality with B!
	skipped := 0
	diffs := art_diff(snap_a.root, snap_b.root, &skipped)
	defer diff_destroy(diffs)
	testing.expect(t, len(diffs) > 0)

	// Replay onto oracle map
	to_str :: proc(rs: []rune) -> string {
		b := make([]u8, len(rs) * 4)
		for r, i in rs { u := u32(r); b[i*4]=u8(u); b[i*4+1]=u8(u>>8); b[i*4+2]=u8(u>>16); b[i*4+3]=u8(u>>24) }
		return string(b)
	}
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
	for kv in kva { map_a[to_str(kv.key)] = kv.value }
	for kv in kvb { map_b[to_str(kv.key)] = kv.value }

	for d in diffs {
		sk := to_str(d.key)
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

	// 4. Checked Wire Snapshot round-trip & tamper rejection
	wire := art_wire_encode(snap_b.root)
	defer delete(wire)
	restored, ok_w := art_wire_decode_checked(wire)
	testing.expect(t, ok_w && restored.key_count == tree.key_count)
	defer art_destroy(&restored)
	for kv in kvb {
		rv, rok := art_get_ref(restored.root, kv.key)
		testing.expect(t, rok && rv == kv.value)
	}
	wire[len(wire) - 10] ~= 0x40
	bad_tree, bad_ok := art_wire_decode_checked(wire)
	testing.expect(t, !bad_ok)
	art_destroy(&bad_tree)

	snapshot_release(&tree, snap_a)
	snapshot_release(&tree, snap_b)
}
