package main

import "core:fmt"
import "core:os"
import "core:time"
import cx "chrysalis_x:."

N_50K    :: 50_000
SCALE_200K :: 200_000
SCALE_1M :: 1_000_000

Rng :: struct { state: u64 }

rng_next :: #force_inline proc "contextless" (rng: ^Rng) -> u64 {
	x := rng.state
	x = x ~ (x << 13)
	x = x ~ (x >> 7)
	x = x ~ (x << 17)
	rng.state = x
	return x
}

key_pool_u64 :: proc(count: int) -> [dynamic][8]rune {
	keys := make([dynamic][8]rune, count)
	for id in 0..<count {
		v := u64(id)
		for i in 0..<8 {
			keys[id][i] = rune((v >> u64(i * 8)) & 0xFF)
		}
	}
	return keys
}

build_art_u64 :: proc(keys: [][8]rune, map_mode: bool) -> cx.Chrysalis_ART {
	tree := cx.art_init()
	tx := cx.art_txn_begin(&tree)
	for i in 0..<len(keys) {
		val := u64(i) * 3 + 7 if map_mode else u64(i)
		cx.art_txn_insert(&tx, keys[i][:], val)
	}
	cx.art_txn_commit(&tx)
	return tree
}

emit_core :: proc(engine, scenario: string, elapsed_ns: i64, count, checksum, final_len, rebuilds: u64) {
	fmt.printf("engine=%s scenario=%s elapsed_ns=%d count=%d checksum=%d final_len=%d rebuilds=%d\n",
		engine, scenario, elapsed_ns, count, checksum, final_len, rebuilds)
}

run_build :: proc() {
	keys := key_pool_u64(N_50K)
	defer delete(keys)
	t0 := time.tick_now()
	tree := build_art_u64(keys[:], false)
	elapsed := i64(time.tick_since(t0))
	snap := cx.snapshot_acquire(&tree, 0)
	defer {
		cx.snapshot_release(&tree, snap)
		cx.art_destroy(&tree)
	}
	emit_core("chrysalis_x", "build", elapsed, N_50K, 0, tree.key_count, 1)
}

run_lookup :: proc() {
	keys := key_pool_u64(N_50K * 2)
	defer delete(keys)
	tree := build_art_u64(keys[:N_50K], false)
	snap := cx.snapshot_acquire(&tree, 0)
	defer {
		cx.snapshot_release(&tree, snap)
		cx.art_destroy(&tree)
	}
	rng := Rng{state = 0x9e37_79b9_7f4a_7c15}
	hits := u64(0)
	t0 := time.tick_now()
	for _ in 0..<500_000 {
		k := &keys[int(rng_next(&rng) % u64(len(keys)))]
		if _, ok := cx.art_get_ref(snap.root, k[:]); ok {
			hits += 1
		}
	}
	elapsed := i64(time.tick_since(t0))
	emit_core("chrysalis_x", "lookup", elapsed, 500_000, hits, tree.key_count, 1)
}

run_map_lookup :: proc() {
	keys := key_pool_u64(N_50K)
	defer delete(keys)
	tree := build_art_u64(keys[:], true)
	snap := cx.snapshot_acquire(&tree, 0)
	defer {
		cx.snapshot_release(&tree, snap)
		cx.art_destroy(&tree)
	}
	rng := Rng{state = 0xa076_1d64_78bd_642f}
	checksum := u64(0)
	t0 := time.tick_now()
	for _ in 0..<500_000 {
		k := &keys[int(rng_next(&rng) % u64(len(keys)))]
		if val, ok := cx.art_get_ref(snap.root, k[:]); ok {
			checksum += val
		}
	}
	elapsed := i64(time.tick_since(t0))
	emit_core("chrysalis_x", "map_lookup", elapsed, 500_000, checksum, tree.key_count, 1)
}

run_stream :: proc() {
	keys := key_pool_u64(N_50K)
	defer delete(keys)
	tree := build_art_u64(keys[:], false)
	snap := cx.snapshot_acquire(&tree, 0)
	defer {
		cx.snapshot_release(&tree, snap)
		cx.art_destroy(&tree)
	}
	items := make([dynamic]cx.ART_KV, 0, N_50K)
	buf := make([dynamic]rune, 0, 16)
	defer {
		delete(buf)
		delete(items)
	}
	t0 := time.tick_now()
	cx.art_collect_sorted(snap.root, &items, &buf)
	checksum := u64(0)
	count := u64(len(items))
	for kv in items {
		for r in kv.key {
			checksum += u64(r)
		}
		delete(kv.key)
	}
	elapsed := i64(time.tick_since(t0))
	emit_core("chrysalis_x", "stream", elapsed, count, checksum, tree.key_count, 1)
}

run_scale200 :: proc() {
	keys := key_pool_u64(SCALE_200K)
	defer delete(keys)

	t_set0 := time.tick_now()
	set_tree := build_art_u64(keys[:], false)
	set_ns := i64(time.tick_since(t_set0))
	cx.art_destroy(&set_tree)

	t_map0 := time.tick_now()
	map_tree := build_art_u64(keys[:], true)
	map_ns := i64(time.tick_since(t_map0))
	snap := cx.snapshot_acquire(&map_tree, 0)
	checksum := u64(0)
	for id := 0; id < SCALE_200K; id += 997 {
		val, found := cx.art_get_ref(snap.root, keys[id][:])
		assert(found && val == u64(id)*3+7)
		checksum += val
	}
	cx.snapshot_release(&map_tree, snap)
	cx.art_destroy(&map_tree)

	total_ns := set_ns + map_ns
	fmt.printf("engine=chrysalis_x scenario=scale200 elapsed_ns=%d count=%d checksum=%d final_len=%d rebuilds=2 set_build_ns=%d map_build_ns=%d\n",
		total_ns, SCALE_200K * 2, checksum, SCALE_200K, set_ns, map_ns)
}

run_scale1m_exact :: proc(mode: string) {
	keys := key_pool_u64(SCALE_1M)
	defer delete(keys)
	rng := Rng{state = 0x1234_5678_9abc_def0}
	q_idxs := make([]int, 500_000)
	defer delete(q_idxs)
	for i in 0..<len(q_idxs) {
		q_idxs[i] = int(rng_next(&rng) % u64(SCALE_1M))
	}

	if mode == "art" {
		tb0 := time.tick_now()
		tree := build_art_u64(keys[:], true)
		build_ns := i64(time.tick_since(tb0))
		snap := cx.snapshot_acquire(&tree, 0)
		defer {
			cx.snapshot_release(&tree, snap)
			cx.art_destroy(&tree)
		}
		checksum := u64(0)
		tl0 := time.tick_now()
		for qi in q_idxs {
			if val, ok := cx.art_get_ref(snap.root, keys[qi][:]); ok {
				checksum += val
			}
		}
		lookup_ns := i64(time.tick_since(tl0))
		fmt.printf("engine=chrysalis_x_art scenario=scale1m_exact elapsed_ns=%d build_ns=%d count=500000 checksum=%d final_len=%d rebuilds=1\n",
			lookup_ns, build_ns, checksum, tree.key_count)
	} else {
		tb0 := time.tick_now()
		sc: cx.Shifted_Cut_Index
		cx.sc_init(&sc, SCALE_1M)
		defer cx.sc_destroy(&sc)
		for i in 0..<SCALE_1M {
			cx.sc_insert(&sc, keys[i][:], u64(i) * 3 + 7)
		}
		build_ns := i64(time.tick_since(tb0))
		checksum := u64(0)
		tl0 := time.tick_now()
		for qi in q_idxs {
			if val, ok := cx.sc_get(&sc, keys[qi][:]); ok {
				checksum += val
			}
		}
		lookup_ns := i64(time.tick_since(tl0))
		fmt.printf("engine=chrysalis_x_sc scenario=scale1m_exact elapsed_ns=%d build_ns=%d count=500000 checksum=%d final_len=%d rebuilds=0\n",
			lookup_ns, build_ns, checksum, sc.live_count)
	}
}

// ---- Fuzzy Dictionary Benchmarks (200K and 1M) ----

Dictionary_Data :: struct {
	all_runes: [dynamic]rune,
	offsets:   [dynamic]u32,
	lens:      [dynamic]u8,
	queries:   [dynamic][]rune,
	q_backing: [dynamic]rune,
}

gen_dictionary :: proc(n_keys: int, n_queries: int, seed: u64) -> Dictionary_Data {
	d: Dictionary_Data
	d.all_runes = make([dynamic]rune, 0, n_keys * 11)
	d.offsets = make([dynamic]u32, n_keys)
	d.lens = make([dynamic]u8, n_keys)
	d.queries = make([dynamic][]rune, 0, n_queries)
	d.q_backing = make([dynamic]rune, 0, n_queries * 14)

	rng := Rng{state = seed}
	seen := make(map[[16]u8]struct{}, n_keys)
	defer delete(seen)
	// Realistic lowercase vocabulary of n_keys DISTINCT keys, lengths 5..15
	i := 0
	for i < n_keys {
		L := 5 + int(rng_next(&rng) % 11) // 5..15 (includes L<=6 and L>=7!)
		k16: [16]u8
		k16[15] = u8(L)
		for j in 0..<L {
			k16[j] = u8('a' + (rng_next(&rng) % 26))
		}
		if k16 in seen { continue }
		seen[k16] = {}
		d.offsets[i] = u32(len(d.all_runes))
		d.lens[i] = u8(L)
		for j in 0..<L {
			append(&d.all_runes, rune(k16[j]))
		}
		i += 1
	}

	// Build queries: 70% corrupted corpus keys (0, 1, or 2 edits/swaps), 30% random non-hits
	qtmp := make([dynamic]rune, 0, 24)
	defer delete(qtmp)
	for qi in 0..<n_queries {
		q_start := len(d.q_backing)
		if (qi % 10) < 7 {
			src_idx := int(rng_next(&rng) % u64(n_keys))
			s_off := int(d.offsets[src_idx])
			s_len := int(d.lens[src_idx])
			clear(&qtmp)
			append(&qtmp, ..d.all_runes[s_off : s_off + s_len])
			edits := int(rng_next(&rng) % 3) // 0, 1, 2
			for _ in 0..<edits {
				kind := rng_next(&rng) % 4
				if kind == 0 && len(qtmp) > 0 {
					// substitute
					p := int(rng_next(&rng) % u64(len(qtmp)))
					qtmp[p] = rune('a' + (rng_next(&rng) % 26))
				} else if kind == 1 && len(qtmp) > 2 {
					// adjacent swap
					p := int(rng_next(&rng) % u64(len(qtmp) - 1))
					qtmp[p], qtmp[p + 1] = qtmp[p + 1], qtmp[p]
				} else if kind == 2 && len(qtmp) < 18 {
					// insert at random pos
					p := int(rng_next(&rng) % u64(len(qtmp) + 1))
					ch := rune('a' + (rng_next(&rng) % 26))
					resize(&qtmp, len(qtmp) + 1)
					for j := len(qtmp) - 1; j > p; j -= 1 { qtmp[j] = qtmp[j - 1] }
					qtmp[p] = ch
				} else if len(qtmp) > 3 {
					// delete at random pos
					p := int(rng_next(&rng) % u64(len(qtmp)))
					for j := p; j + 1 < len(qtmp); j += 1 { qtmp[j] = qtmp[j + 1] }
					resize(&qtmp, len(qtmp) - 1)
				}
			}
			for r in qtmp { append(&d.q_backing, r) }
		} else {
			L := 6 + int(rng_next(&rng) % 10)
			for _ in 0..<L {
				append(&d.q_backing, rune('a' + (rng_next(&rng) % 26)))
			}
		}
		append(&d.queries, d.q_backing[q_start : len(d.q_backing)])
	}
	return d
}

dict_destroy :: proc(d: ^Dictionary_Data) {
	delete(d.all_runes)
	delete(d.offsets)
	delete(d.lens)
	delete(d.queries)
	delete(d.q_backing)
}

build_flat_slabs :: proc(d: ^Dictionary_Data) -> [dynamic]^cx.Slab_64 {
	n := len(d.lens)
	slabs := make([dynamic]^cx.Slab_64, 0, n / cx.SLAB_CAP + 1)
	cur: ^cx.Slab_64
	for i in 0..<n {
		if cur == nil || cur.count == cx.SLAB_CAP {
			if cur != nil { cx.slab_recompute_summary(cur) }
			cur = new(cx.Slab_64)
			cur.width = .U8
			cur.scalars = make([]u8, cx.SLAB_CAP * 16)
			append(&slabs, cur)
		}
		sl := cur.count
		s_off := int(d.offsets[i])
		s_len := int(d.lens[i])
		kr := d.all_runes[s_off : s_off + s_len]
		need := int(cur.used_scalars) + s_len
		if need > len(cur.scalars) {
			g := make([]u8, max(need * 2, len(cur.scalars) * 2))
			copy(g[:cur.used_scalars], cur.scalars[:cur.used_scalars])
			delete(cur.scalars)
			cur.scalars = g
		}
		off := cur.used_scalars
		cx.slab_write_scalars(cur.scalars, .U8, off, kr)
		cur.used_scalars += u32(s_len)
		cur.offsets[sl] = off
		cur.lens[sl] = u16(s_len)
		cur.values[sl] = u64(i + 1)
		cx.slab_set_slot_plane(cur, sl, cx.compute_runes_mask(kr))
		cur.count += 1
	}
	if cur != nil { cx.slab_recompute_summary(cur) }
	return slabs
}

destroy_flat_slabs :: proc(slabs: ^[dynamic]^cx.Slab_64) {
	for s in slabs^ {
		if s.scalars != nil { delete(s.scalars) }
		free(s)
	}
	delete(slabs^)
}

run_fuzzy_scenario :: proc(scenario, engine_mode: string, n_keys, n_queries: int, radius: u8, policy: cx.Policy, top_k: u32) {
	d := gen_dictionary(n_keys, n_queries, 0x7777_8888_9999_AAAA)
	defer dict_destroy(&d)

	hits := u64(0)
	checksum := u64(0)
	build_ns: i64
	query_ns: i64
	final_len := u64(n_keys)

	switch engine_mode {
	case "slab":
		tb0 := time.tick_now()
		slabs := build_flat_slabs(&d)
		build_ns = i64(time.tick_since(tb0))
		defer destroy_flat_slabs(&slabs)

		out := make([dynamic]cx.Slab_Match, 0, 64)
		defer delete(out)
		tq0 := time.tick_now()
		for q in d.queries {
			qc, ok := cx.query_compile(q, radius, policy)
			assert(ok)
			init_st := cx.hyyro_init(qc.len)
			if top_k == 0 {
				for s in slabs {
					clear(&out)
					cx.slab_eval_matches(s, &qc, init_st, &out)
					for sm in out {
						hits += 1
						checksum += u64(sm.dist) + 1
					}
				}
			} else {
				// Best-first top_k selection over all slabs for apples-to-apples parity
				best_cnt := u32(0)
				best_dists: [16]u8
				q_all := make([dynamic]cx.Slab_Match, 0, 64)
				for s in slabs {
					clear(&out)
					cx.slab_eval_matches(s, &qc, init_st, &out)
					for sm in out { append(&q_all, sm) }
				}
				// Find up to top_k minimal distance matches
				for want_d in u8(0)..=radius {
					for sm in q_all {
						if sm.dist == want_d {
							best_dists[best_cnt] = sm.dist
							best_cnt += 1
							if best_cnt == top_k { break }
						}
					}
					if best_cnt == top_k { break }
				}
				for bi in 0..<best_cnt {
					hits += 1
					checksum += u64(best_dists[bi]) + 1
				}
				delete(q_all)
			}
		}
		query_ns = i64(time.tick_since(tq0))

	case "art":
		tb0 := time.tick_now()
		tree := cx.art_init()
		tx := cx.art_txn_begin(&tree)
		for i in 0..<n_keys {
			s_off := int(d.offsets[i])
			s_len := int(d.lens[i])
			cx.art_txn_insert(&tx, d.all_runes[s_off : s_off + s_len], u64(i + 1))
		}
		cx.art_txn_commit(&tx)
		build_ns = i64(time.tick_since(tb0))
		snap := cx.snapshot_acquire(&tree, 0)
		defer {
			cx.snapshot_release(&tree, snap)
			cx.art_destroy(&tree)
		}
		final_len = tree.key_count
		it: cx.Wavefront_Iter
		first_q := true
		defer if !first_q { cx.wavefront_destroy(&it) }
		tq0 := time.tick_now()
		for q in d.queries {
			qc, ok := cx.query_compile(q, radius, policy)
			assert(ok)
			if first_q {
				cx.wavefront_init(&it, snap.root, qc, 0, top_k)
				first_q = false
			} else {
				cx.wavefront_reset(&it, snap.root, qc, 0, top_k)
			}
			for {
				m, mok := cx.wavefront_next(&it)
				if !mok { break }
				hits += 1
				checksum += u64(m.dist) + 1
			}
		}
		query_ns = i64(time.tick_since(tq0))

	case "sc":
		tb0 := time.tick_now()
		sc: cx.Shifted_Cut_Index
		cx.sc_init(&sc, n_keys)
		defer cx.sc_destroy(&sc)
		for i in 0..<n_keys {
			s_off := int(d.offsets[i])
			s_len := int(d.lens[i])
			cx.sc_insert(&sc, d.all_runes[s_off : s_off + s_len], u64(i + 1))
		}
		build_ns = i64(time.tick_since(tb0))
		final_len = u64(sc.live_count)

		out := make([dynamic]cx.SC_Match, 0, 64)
		defer delete(out)
		tq0 := time.tick_now()
		for q in d.queries {
			assert(cx.sc_query(&sc, q, radius, policy, &out))
			if top_k == 0 {
				for m in out {
					hits += 1
					checksum += u64(m.dist) + 1
				}
			} else {
				best_cnt := u32(0)
				for want_d in u8(0)..=radius {
					for m in out {
						if m.dist == want_d {
							hits += 1
							checksum += u64(m.dist) + 1
							best_cnt += 1
							if best_cnt == top_k { break }
						}
					}
					if best_cnt == top_k { break }
				}
			}
		}
		query_ns = i64(time.tick_since(tq0))

	case:
		fmt.eprintln("unknown mode:", engine_mode)
		os.exit(1)
	}

	fmt.printf("engine=%s scenario=%s elapsed_ns=%d build_ns=%d count=%d hits=%d checksum=%d final_len=%d rebuilds=0\n",
		engine_mode, scenario, query_ns, build_ns, len(d.queries), hits, checksum, final_len)
}

main :: proc() {
	if len(os.args) < 2 {
		fmt.eprintln("usage: chrysalis-x-bench <scenario> [mode]")
		os.exit(1)
	}
	scn := os.args[1]
	mode := os.args[2] if len(os.args) >= 3 else "sc"
	switch scn {
	case "build":
		run_build()
	case "lookup":
		run_lookup()
	case "map_lookup":
		run_map_lookup()
	case "stream":
		run_stream()
	case "scale200":
		run_scale200()
	case "scale1m_exact":
		run_scale1m_exact(mode)
	case "fuzzy_200k_k1_all":
		run_fuzzy_scenario(scn, mode, 200_000, 200, 1, .Osa, 0)
	case "fuzzy_200k_k2_all":
		run_fuzzy_scenario(scn, mode, 200_000, 200, 2, .Osa, 0)
	case "fuzzy_200k_k2_top10":
		run_fuzzy_scenario(scn, mode, 200_000, 200, 2, .Osa, 10)
	case "fuzzy_200k_lev2_all":
		run_fuzzy_scenario(scn, mode, 200_000, 200, 2, .Levenshtein, 0)
	case "fuzzy_1m_k1_all":
		run_fuzzy_scenario(scn, mode, 1_000_000, 100, 1, .Osa, 0)
	case "fuzzy_1m_k2_all":
		run_fuzzy_scenario(scn, mode, 1_000_000, 100, 2, .Osa, 0)
	case "fuzzy_1m_k2_top10":
		run_fuzzy_scenario(scn, mode, 1_000_000, 100, 2, .Osa, 10)
	case:
		fmt.eprintln("unknown scenario:", scn)
		os.exit(1)
	}
}
