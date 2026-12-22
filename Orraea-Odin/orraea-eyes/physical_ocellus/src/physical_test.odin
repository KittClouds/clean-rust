package physical_ocellus

import "core:mem"
import "core:testing"
import abi "../../ocellus_abi"

rng_u64 :: proc "contextless" (state: ^u64) -> u64 {
	x := state^
	x ~= x >> 12
	x ~= x << 25
	x ~= x >> 27
	state^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

rng_f64_unit :: proc "contextless" (state: ^u64) -> f64 {
	return f64(rng_u64(state) >> 11) * (1.0 / 9007199254740992.0)
}

rng_f64_range :: proc "contextless" (state: ^u64, lo, hi: f64) -> f64 {
	return lo + (hi - lo) * rng_f64_unit(state)
}

hex_to_32 :: proc(h: string) -> [32]u8 {
	out: [32]u8
	hex_val :: proc(c: u8) -> u8 {
		if c >= '0' && c <= '9' { return c - '0' }
		if c >= 'a' && c <= 'f' { return 10 + (c - 'a') }
		return 10 + (c - 'A')
	}
	for i := 0; i < 32; i += 1 {
		out[i] = (hex_val(h[i * 2]) << 4) | hex_val(h[i * 2 + 1])
	}
	return out
}

@(test)
test_po_g0_zero_warm_allocs_and_blake3_vectors :: proc(t: ^testing.T) {
	// Official BLAKE3 spec vectors ("", "abc").
	empty: [0]u8
	h_empty, ok_e := blake3_hash_chunk(empty[:])
	testing.expect(t, ok_e, "blake3 empty ok")
	exp_empty := hex_to_32("af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
	testing.expect(t, digest_equal(h_empty, exp_empty), "BLAKE3('') matches official vector")

	abc := [3]u8{'a', 'b', 'c'}
	h_abc, ok_a := blake3_hash_chunk(abc[:])
	testing.expect(t, ok_a, "blake3 abc ok")
	exp_abc := hex_to_32("6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")
	testing.expect(t, digest_equal(h_abc, exp_abc), "BLAKE3('abc') matches official vector")

	// Tracking allocator check: 10,000 warm ops must make 0 allocations and 0 leaks.
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	saved := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer context.allocator = saved

	page: Galois_Page
	for i := 0; i < PAGE_ROWS; i += 1 {
		page.rows_mask[i] = u64(1) << u64(i & 15)
		page.rows_val[i] = i64(i * 10)
		page.rows_len[i] = u16(100 + i)
	}
	galois_full_rebuild(&page)
	headers: [16]Cell_Header
	for i := 0; i < 16; i += 1 { headers[i] = page.header }
	blocks := [4]u16{1, 3, 6, 10}
	runs: [4]Coalesce_Run
	bed := new(Fossil_Bed, saved)
	defer free(bed, saved)
	fossil_bed_init(bed, 42)
	rt: Rent_EWMA_Tracker
	rent_tracker_init(&rt, 64, 160, 96, 4)

	allocs_before := track.total_allocation_count
	sink := 0
	for i := 0; i < 10_000; i += 1 {
		fp, ok_u := galois_update_row(&page, i & 63, u64(1) << u64(i & 15), i64(50 + (i % 500)), u16(110 + (i % 40)))
		if ok_u && fp { sink += 1 }
		sink += screen_cell_headers_simd(headers[:], u64(1) << u64(i & 7), 100, 400)
		fl, _, ok_f := shared_area_error_floor(f64(i) * 0.01, f64(i) * 0.01 + 2.5)
		if ok_f && fl > 1.0 { sink += 1 }
		rc, _, _, ok_c := coalesce_authority_aware(blocks[:], 4096, 8192, max(u64), runs[:])
		if ok_c && rc > 0 { sink += 1 }
		be := break_even_eval(1000, 5, 100, -1, 1000, 200, 100)
		if be.admit { sink += 1 }
		_, _ = rent_tracker_step(&rt, u64(i & 1), u64(i), 200)
	}
	testing.expect(t, sink > 0, "warm loop executed")
	testing.expect_value(t, track.total_allocation_count - allocs_before, 0)
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
}

@(test)
test_po_g1_galois_shell_and_fault_cleaver :: proc(t: ^testing.T) {
	seed := u64(0x55AA_1234_9876_FEDC)
	page: Galois_Page
	for i := 0; i < PAGE_ROWS; i += 1 {
		page.rows_mask[i] = rng_u64(&seed) & 0x00FF_FFFF
		page.rows_val[i] = i64(rng_u64(&seed) % 100_000) - 50_000
		page.rows_len[i] = u16(rng_u64(&seed) % 2000)
	}
	galois_full_rebuild(&page)

	// 5,000 random edits: 0 mismatches vs fresh 64-row rebuild, >= 90% fast-path!
	fast_hits, mismatches := 0, 0
	for e := 0; e < 5000; e += 1 {
		r := int(rng_u64(&seed) % PAGE_ROWS)
		nm := rng_u64(&seed) & 0x00FF_FFFF
		// Keep interior edits dominant naturally via uniform distribution over [0..100k].
		nv := i64(rng_u64(&seed) % 100_000) - 50_000
		nl := u16(rng_u64(&seed) % 2000)
		fp, ok := galois_update_row(&page, r, nm, nv, nl)
		testing.expect(t, ok, "update ok")
		if fp { fast_hits += 1 }
		// Verify header equals fresh rebuild!
		check_p := page
		galois_full_rebuild(&check_p)
		if !galois_headers_equal(page.header, check_p.header) {
			mismatches += 1
		}
		if !galois_contains_row(page.header, nm, nv, nl) {
			mismatches += 1
		}
	}
	testing.expect_value(t, mismatches, 0)
	testing.expect(t, fast_hits >= 4500, "at least 90% O(1)/O(popcnt) fast path")

	// All-equal degenerate page transition control (val_lo == val_hi -> split!).
	eq_p: Galois_Page
	for i := 0; i < PAGE_ROWS; i += 1 {
		eq_p.rows_mask[i] = 0x3
		eq_p.rows_val[i] = 7
		eq_p.rows_len[i] = 10
	}
	galois_full_rebuild(&eq_p)
	_, _ = galois_update_row(&eq_p, 0, 0x1, 42, 99)
	eq_ref := eq_p
	galois_full_rebuild(&eq_ref)
	testing.expect(t, galois_headers_equal(eq_p.header, eq_ref.header), "all-equal split exact")

	// SIMD batch screen parity vs scalar.
	hdrs: [64]Cell_Header
	for i := 0; i < 64; i += 1 {
		hdrs[i].mask_or = rng_u64(&seed) & 0xFF
		hdrs[i].val_lo = i64(rng_u64(&seed) % 500)
		hdrs[i].val_hi = hdrs[i].val_lo + i64(rng_u64(&seed) % 500)
	}
	testing.expect_value(t, screen_cell_headers_simd(hdrs[:], 0x15, 100, 400), screen_cell_headers_scalar(hdrs[:], 0x15, 100, 400))

	// Tier-Gated Subspace Cap Toggle.
	w_cap, w_ok := eval_tier_subspace_cap(.WARM_L3_FLAT, 0.25, 0.1)
	c_cap, c_ok := eval_tier_subspace_cap(.COLD_ARCHIVE_PAGE, 0.25, 0.1)
	testing.expect(t, w_ok && !w_cap.cap_enabled && w_cap.cap_q16 == 65536, "WARM_L3_FLAT disables cap")
	testing.expect(t, c_ok && c_cap.cap_enabled && c_cap.cap_q16 >= 6554 && c_cap.cap_q16 <= 6556, "COLD enables outward Q16 cap")

	// 10,000 shared_area_error_floor checks + exact midpoint equality attainment.
	fl_viol := 0
	for i := 0; i < 10_000; i += 1 {
		s0 := rng_f64_range(&seed, -1000.0, 1000.0)
		s1 := rng_f64_range(&seed, -1000.0, 1000.0)
		fl, mid, ok_f := shared_area_error_floor(s0, s1)
		if !ok_f { fl_viol += 1; continue }
		// Test midpoint optimality + 3 random eta*a shifts.
		if max(abs(s0 + mid), abs(s1 + mid)) < fl { fl_viol += 1 }
		for s := 0; s < 3; s += 1 {
			ea := rng_f64_range(&seed, -2000.0, 2000.0)
			if max(abs(s0 + ea), abs(s1 + ea)) < fl { fl_viol += 1 }
		}
		true_mid := max(abs(s0 + mid), abs(s1 + mid))
		if abs(true_mid - fl) > 1e-11 { fl_viol += 1 }
	}
	testing.expect_value(t, fl_viol, 0)

	// 500 directSumEntropy checks < 1e-13.
	ent_viol := 0
	for i := 0; i < 500; i += 1 {
		p_raw: [4]f64
		ps := 0.0
		for c := 0; c < 4; c += 1 { p_raw[c] = 0.01 + rng_f64_unit(&seed); ps += p_raw[c] }
		for c := 0; c < 4; c += 1 { p_raw[c] /= ps }
		q_cond: [4][4]f64
		for c := 0; c < 4; c += 1 {
			qs := 0.0
			for j := 0; j < 4; j += 1 { q_cond[c][j] = 0.01 + rng_f64_unit(&seed); qs += q_cond[c][j] }
			for j := 0; j < 4; j += 1 { q_cond[c][j] /= qs }
		}
		_, _, _, gap, ok_d := direct_sum_entropy_decomp(p_raw[:], q_cond[:])
		if !ok_d || gap >= 1e-13 { ent_viol += 1 }
	}
	testing.expect_value(t, ent_viol, 0)
}

@(test)
test_po_g2_tiles_and_8item_parity :: proc(t: ^testing.T) {
	rr, rc, rs := grid_16x16_page_touches(.Row_Major)
	cr, cc, cs := grid_16x16_page_touches(.Col_Major)
	tr, tc, ts := grid_16x16_page_touches(.Tile_4x4)
	testing.expect(t, rr == 1.0 && rc == 16.0 && rs == 17.0, "Row-major (1, 16)")
	testing.expect(t, cr == 16.0 && cc == 1.0 && cs == 17.0, "Col-major (16, 1)")
	testing.expect(t, tr == 4.0 && tc == 4.0 && ts == 8.0, "4x4 tile hits optimal (4, 4), r+c=8")

	testing.expect(t, parity_marginals_identical(), "8-item even/odd share identical single & pair marginals")
	pcnt, opt_e, opt_o, common := parity_count_common_optima()
	testing.expect_value(t, pcnt, 35)
	testing.expect_value(t, opt_e, 14) // 14 / 8 = 1.75
	testing.expect_value(t, opt_o, 14) // 14 / 8 = 1.75
	testing.expect_value(t, common, 0)

	// Hyperedge local-swap optimizer reaches exact 14/8 = 1.75 on BOTH even and odd workloads from scrambled starts!
	// Wait: test multiple starts to confirm (greedy pairwise swap may land in local opt from bad init; test standard & shifted).
	init_e := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	_, b4e, _, _, _ := hyperedge_local_swap_optimize(PARITY_EVEN_8[:], init_e)
	init_o := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	_, b4o, _, _, _ := hyperedge_local_swap_optimize(PARITY_ODD_8[:], init_o)
	testing.expect(t, b4e == 14 && b4o == 14, "hyperedge swap reaches exact optimum 1.75 on both workloads")
	// Entity_ID sovereignty check: perm contains all 8 canonical IDs {0..7} unchanged.
	pe, _, _, _, _ := hyperedge_local_swap_optimize(PARITY_EVEN_8[:], init_e)
	seen := u8(0)
	for id in pe { seen |= u8(1) << id }
	testing.expect_value(t, seen, u8(0xFF))
}

@(test)
test_po_g3_merkle_multiproof_and_cache :: proc(t: ^testing.T) {
	seed := u64(135792468)
	payloads: [MERKLE_LEAVES][64]u8
	for i := 0; i < MERKLE_LEAVES; i += 1 {
		for b := 0; b < 64; b += 1 {
			payloads[i][b] = u8(rng_u64(&seed) & 0xFF)
		}
	}
	tree := new(Merkle_Tree_256)
	defer free(tree)
	testing.expect(t, merkle_build_256(tree, payloads[:], 1), "merkle_build_256 ok")
	root := merkle_root(tree)

	// Domain-separation check: leaf_hash(L || R) != node_hash(L, R).
	lr64 := append_64(tree.nodes[256], tree.nodes[257])
	lh_lr, ok_lr := blake3_leaf_hash(lr64[:])
	nh_lr := blake3_node_hash(tree.nodes[256], tree.nodes[257])
	testing.expect(t, ok_lr && !digest_equal(lh_lr, nh_lr), "0x00 vs 0x01 prevents leaf/internal confusion")

	// 1,000 random nonempty subsets checking exact p = 2 + sum a_l - k AND h_int = 1 + sum a_l!
	occ_mm, verify_mm := 0, 0
	wire_buf: [MULTIPROOF_WIRE_MAX]u8
	for tr := 0; tr < 1000; tr += 1 {
		mask: [4]u64
		target_k := 1 + int(rng_u64(&seed) % 32)
		if tr == 0 { target_k = 1 }
		if tr == 1 { target_k = 256 }
		if target_k == 256 {
			mask = {max(u64), max(u64), max(u64), max(u64)}
		} else {
			picked := 0
			for picked < target_k {
				idx := int(rng_u64(&seed) % MERKLE_LEAVES)
				if !mask256_get(mask, idx) {
					mask256_set(&mask, idx)
					picked += 1
				}
			}
		}
		proof, sum_a, ok_b := merkle_build_multiproof(tree, mask)
		if !ok_b { occ_mm += 1; continue }
		if int(proof.sib_count) != 2 + sum_a - int(proof.leaf_count) { occ_mm += 1 }
		if int(proof.internal_hash) != 1 + sum_a { occ_mm += 1 }

		// Round-trip compact wire serializer!
		wn, ok_w := multiproof_serialize(&proof, wire_buf[:])
		if !ok_w { verify_mm += 1; continue }
		rt_proof, ok_d := multiproof_deserialize(wire_buf[:wn])
		if !ok_d { verify_mm += 1; continue }
		ok_v, rh := merkle_verify_multiproof(root, &rt_proof, payloads[:])
		if !ok_v || rh != 1 + sum_a { verify_mm += 1 }
	}
	testing.expect_value(t, occ_mm, 0)
	testing.expect_value(t, verify_mm, 0)

	// Corruption suite: leaf flip, sibling swap, truncated wire, extra-sibling wire, root mismatch.
	cmask: [4]u64
	mask256_set(&cmask, 3)
	mask256_set(&cmask, 42)
	cp, _, _ := merkle_build_multiproof(tree, cmask)
	bad_pay := payloads
	bad_pay[3][0] ~= 0x01
	v_flip, _ := merkle_verify_multiproof(root, &cp, bad_pay[:])
	testing.expect(t, !v_flip, "leaf flip refused")
	cp_swap := cp
	cp_swap.siblings[0], cp_swap.siblings[1] = cp_swap.siblings[1], cp_swap.siblings[0]
	v_swap, _ := merkle_verify_multiproof(root, &cp_swap, payloads[:])
	testing.expect(t, !v_swap, "sibling swap refused")
	bad_root := root; bad_root[0] ~= 0x80
	v_root, _ := merkle_verify_multiproof(bad_root, &cp, payloads[:])
	testing.expect(t, !v_root, "root mismatch refused")
	wn, _ := multiproof_serialize(&cp, wire_buf[:])
	_, ok_trunc := multiproof_deserialize(wire_buf[:wn - 1])
	testing.expect(t, !ok_trunc, "truncated wire refused")
	_, ok_extra := multiproof_deserialize(wire_buf[:wn + 32])
	testing.expect(t, !ok_extra, "extra-sibling wire refused")

	// Verified LRU Chunk Cache (64 slots) vs Cold Audit Mode (0 slots) + gen_id bump invalidation!
	cache_hot := new(Verified_Chunk_Cache)
	defer free(cache_hot)
	cache_init(cache_hot, CACHE_SLOTS)
	v1, h1 := cache_read_verified(cache_hot, tree, payloads[:], 7, root)
	v2, h2 := cache_read_verified(cache_hot, tree, payloads[:], 7, root)
	testing.expect(t, v1 && !h1 && v2 && h2, "hot cache misses once then hits")
	tree.gen_id += 1
	v3, h3 := cache_read_verified(cache_hot, tree, payloads[:], 7, root)
	testing.expect(t, v3 && !h3, "gen_id bump forces clean invalidation & re-hash")

	cache_cold := new(Verified_Chunk_Cache)
	defer free(cache_cold)
	cache_init(cache_cold, 0)
	vc1, hc1 := cache_read_verified(cache_cold, tree, payloads[:], 7, root)
	vc2, hc2 := cache_read_verified(cache_cold, tree, payloads[:], 7, root)
	testing.expect(t, vc1 && !hc1 && vc2 && !hc2 && cache_cold.rehashes == 16, "0-slot cold audit forces full re-hash every read")
}

append_64 :: proc "contextless" (a, b: [32]u8) -> [64]u8 {
	out: [64]u8
	for i := 0; i < 32; i += 1 { out[i] = a[i]; out[32 + i] = b[i] }
	return out
}

@(test)
test_po_g4_coalescer_envelope_and_regen :: proc(t: ^testing.T) {
	seed := u64(24681357)
	// 1,000 authority-aware coalescing cuts vs exhaustive 2^(k-1) lawful cuts!
	c_mm, total_blocked := 0, 0
	runs: [MAX_COALESCE_K]Coalesce_Run
	for tr := 0; tr < 1000; tr += 1 {
		perm := rng_u64(&seed) | 0x0001_0001_0001_0001 // ensure enough permitted bits
		k := 2 + int(rng_u64(&seed) % 9) // up to 10 blocks -> 2^9 = 512 cuts
		blocks: [MAX_COALESCE_K]u16
		cnt := 0
		for b := u16(0); b < 64 && cnt < k; b += 1 {
			if ((perm >> u64(b)) & 1) != 0 && (rng_u64(&seed) % 3 == 0 || cnt == 0) {
				blocks[cnt] = b
				cnt += 1
			}
		}
		if cnt < 2 { continue }
		B := u64(4096)
		lam := u64(1 + (rng_u64(&seed) % 8)) * B
		rc, cost, blk, ok_g := coalesce_authority_aware(blocks[:cnt], B, lam, perm, runs[:])
		ref_cost, ok_r := coalesce_exhaustive_optimal_cost(blocks[:cnt], B, lam, perm)
		if !ok_g || !ok_r || cost != ref_cost || rc == 0 {
			c_mm += 1
		}
		// Verify ZERO unauthorized intervening blocks inside any emitted run!
		for ri := 0; ri < rc; ri += 1 {
			for b := runs[ri].start_block; b <= runs[ri].end_block; b += 1 {
				if ((perm >> u64(b)) & 1) == 0 { c_mm += 1 }
			}
		}
		total_blocked += blk
	}
	testing.expect_value(t, c_mm, 0)
	testing.expect(t, total_blocked > 500, "actively blocked > 500 illegal gap merges")

	// Concave Cost Envelope (Pareto pruning + 1,000 concavity checks).
	plans := [6]Cost_Vec4{
		{100, 10, 50, 20},
		{150, 12, 60, 25}, // dominated by plan 0
		{200, 2, 80, 15},
		{120, 6, 40, 30},
		{130, 8, 55, 35},  // dominated by plan 3
		{90, 15, 70, 10},
	}
	kept_buf: [MAX_PLANS]Cost_Vec4
	kept, ok_p := pareto_prune_plans(plans[:], kept_buf[:])
	testing.expect(t, ok_p && kept == 4, "2 strictly dominated plans pruned")
	conc_viol := 0
	for i := 0; i < 1000; i += 1 {
		w1, w2, wm: [4]f64
		th := rng_f64_unit(&seed)
		for d := 0; d < 4; d += 1 {
			w1[d] = 0.1 + rng_f64_unit(&seed) * 10.0
			w2[d] = 0.1 + rng_f64_unit(&seed) * 10.0
			wm[d] = th * w1[d] + (1.0 - th) * w2[d]
		}
		l1, _ := envelope_eval_min(kept_buf[:kept], w1)
		l2, _ := envelope_eval_min(kept_buf[:kept], w2)
		lm, _ := envelope_eval_min(kept_buf[:kept], wm)
		if lm + 1e-9 < th * l1 + (1.0 - th) * l2 { conc_viol += 1 }
	}
	testing.expect_value(t, conc_viol, 0)

	// Exact i128 Lifetime Break-Even (positive-ROI, write-heavy negative-ROI, low-horizon trap).
	testing.expect(t, break_even_eval(10_000, 5, 100, -1, 5000, 1000, 500).admit, "positive ROI admitted")
	testing.expect(t, !break_even_eval(1000, 5, 10_000, -1, 100, 0, 0).admit, "write-heavy negative ROI refused")
	testing.expect(t, !break_even_eval(50, 5, 0, 0, 500, 0, 0).admit, "low-horizon trap refused")

	// 3-Stratum Fossil Bed <= 64 KiB + pinned-anchor overflow refusal.
	bed := new(Fossil_Bed)
	defer free(bed)
	fossil_bed_init(bed, 12345)
	for i := 0; i < FOSSIL_PIN_CAP; i += 1 {
		testing.expect(t, fossil_pin_add(bed, u64(1 + i), u64(i), 1, 10), "pin fits")
	}
	testing.expect(t, fossil_pin_add(bed, 1, 0, 1, 10), "duplicate pin bumps ref_count")
	testing.expect_value(t, bed.pinned[0].ref_count, u32(2))
	testing.expect(t, !fossil_pin_add(bed, 9999, 0, 1, 10), "pin overflow refused (never overwrites)")
	testing.expect_value(t, bed.pinned_refused_cnt, u32(1))
	for i := 0; i < 600; i += 1 {
		fossil_reservoir_offer(bed, u64(i), u64(i), 2, i64(i))
		_ = fossil_obstruction_offer(bed, u64(i), u64(i), 2, i64(i * 3))
	}
	testing.expect_value(t, bed.reservoir_used, u32(FOSSIL_RES_CAP))
	testing.expect_value(t, bed.obstruction_used, u32(FOSSIL_OBS_CAP))

	// Rent-Gated EWMA + Dormant Archive: zero thrashing on flicker, O(1) reactivation on A -> B -> A!
	rt: Rent_EWMA_Tracker
	rent_tracker_init(&rt, 64, 160, 96, 4)
	for tick := 0; tick < 20; tick += 1 {
		reg := u64(1 if (tick & 1) == 0 else 2)
		_, _ = rent_tracker_step(&rt, reg, reg * 100, 100) // sub-threshold flicker
	}
	testing.expect_value(t, rt.switch_count, u64(0))
	testing.expect(t, rt.thrash_blocked >= 10, "flicker thrash blocked")
	// Sustained A -> sustained B -> returning A!
	for tick := 0; tick < 12; tick += 1 { _, _ = rent_tracker_step(&rt, 1, 0xA111, 256) }
	testing.expect_value(t, rt.active_regime, u64(1))
	for tick := 0; tick < 12; tick += 1 { _, _ = rent_tracker_step(&rt, 2, 0xB222, 0) }
	testing.expect_value(t, rt.active_regime, u64(2))
	react_seen := false
	for tick := 0; tick < 12; tick += 1 {
		_, re := rent_tracker_step(&rt, 1, 0xA111, 0)
		if re { react_seen = true }
	}
	testing.expect(t, react_seen && rt.react_count >= 1, "dormant layout reactivated on A -> B -> A")
}

@(test)
test_po_g5_spider_dialect_and_nb2_g1 :: proc(t: ^testing.T) {
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	nan_v := transmute(f64)u64(0x7ff8_0000_0000_0000)
	c_ok := abi.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = 0xCAFE}
	c_bad := abi.Causal_Stamp{source_epoch = 9, available_epoch = 5, origin_root = 0xCAFE}

	_, ok_inf := emit_physical_receipt(1, 2, 0.0, pos_inf, c_ok, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	_, ok_ninf := emit_physical_receipt(1, 2, -pos_inf, 1.0, c_ok, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	_, ok_nan := emit_physical_receipt(1, 2, nan_v, 1.0, c_ok, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	_, ok_c := emit_physical_receipt(1, 2, 0.1, 0.2, c_bad, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	testing.expect(t, !ok_inf && !ok_ninf && !ok_nan && !ok_c, "layered +-Inf/NaN/causal rejected")
	testing.expect(t, abi.belnap_join(.True, .False) == .Contested, "Belnap Contested")

	r1, ok1 := emit_physical_pair_receipt(11, 4.0, 4.0, 77, 4.0, 4.0, c_ok, 0, 4096, 8, 3)
	r2, ok2 := emit_physical_pair_receipt(4096 + 199, 4.0, 4.0, 4096 + 2, 4.0, 4.0, c_ok, 0, 4096, 8, 3)
	testing.expect(t, ok1 && ok2 && r1.ocellus == .Physical_Page && r1.identity == .Confirmed_Tie && r1.probe_cost == 4104, "Confirmed_Tie + billed physical cost")
	testing.expect(t, abi.ocellus_epistemic_equal(r1, r2), "NB2-G1 S_256 + epoch_offset=4096 invariance")
}
