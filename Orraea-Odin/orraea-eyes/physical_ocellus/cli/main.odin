package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import po "../src"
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

write_hex :: proc(b: ^strings.Builder, data: []u8) {
	digits := "0123456789abcdef"
	for v in data {
		strings.write_byte(b, digits[v >> 4])
		strings.write_byte(b, digits[v & 0xF])
	}
}

run_functional :: proc(out_path: string) -> int {
	b: strings.Builder
	strings.builder_init(&b, 0, 1 << 19)
	defer strings.builder_destroy(&b)

	strings.write_string(&b, "{\n")
	strings.write_string(&b, "  \"schema\": \"PHYSICAL-OCELLUS-A001-FUNCTIONAL-RECEIPT-V01\",\n")
	strings.write_string(&b, "  \"campaign\": \"ginger-kitsune-odin-lab-v01\",\n")
	strings.write_string(&b, "  \"attempt\": \"physical-ocellus-a001\",\n")
	strings.write_string(&b, "  \"ocellus_kind\": \"Physical_Page\",\n")
	strings.write_string(&b, "  \"ocellus_kind_id\": 6,\n")
	strings.write_string(&b, "  \"authority\": \"proposed\",\n")
	strings.write_string(&b, "  \"qualification\": \"HOLD\",\n")
	strings.write_string(&b, "  \"predecessor_abi_sha256\": \"7b82d1728c725ad6e62cedcd62208454f14d751a07af3cc8766099a192a492c7\",\n")

	fmt.sbprintf(&b,
		"  \"structs\": {{\"cell_header_bytes\": %d, \"galois_page_bytes\": %d, \"cache_slot_bytes\": %d, \"fossil_entry_bytes\": %d, \"fossil_bed_bytes\": %d, \"fossil_max_bytes\": %d, \"coalesce_run_bytes\": %d, \"ocellus_receipt_bytes\": %d}},\n",
		size_of(po.Cell_Header), size_of(po.Galois_Page), size_of(po.Cache_Slot),
		size_of(po.Fossil_Entry), size_of(po.Fossil_Bed), po.FOSSIL_MAX_BYTES,
		size_of(po.Coalesce_Run), size_of(abi.Ocellus_Receipt))

	// BLAKE3 official vectors for Python cross-check
	empty_b: [0]u8
	h0, _ := po.blake3_hash_chunk(empty_b[:])
	abc_b := [3]u8{'a', 'b', 'c'}
	h_abc, _ := po.blake3_hash_chunk(abc_b[:])
	seq128: [128]u8
	for i := 0; i < 128; i += 1 { seq128[i] = u8(i) }
	h_128, _ := po.blake3_hash_chunk(seq128[:])
	strings.write_string(&b, "  \"blake3_vectors\": {\"empty\": \"")
	write_hex(&b, h0[:])
	strings.write_string(&b, "\", \"abc\": \"")
	write_hex(&b, h_abc[:])
	strings.write_string(&b, "\", \"seq128\": \"")
	write_hex(&b, h_128[:])
	strings.write_string(&b, "\"},\n")

	// PO-G1 · Galois shell, SIMD screen, error floor & entropy
	seed_g := u64(0x55AA_1234_9876_FEDC)
	page: po.Galois_Page
	for i := 0; i < po.PAGE_ROWS; i += 1 {
		page.rows_mask[i] = rng_u64(&seed_g) & 0x00FF_FFFF
		page.rows_val[i] = i64(rng_u64(&seed_g) % 100_000) - 50_000
		page.rows_len[i] = u16(rng_u64(&seed_g) % 2000)
	}
	po.galois_full_rebuild(&page)
	fast_hits, g_mm := 0, 0
	for e := 0; e < 5000; e += 1 {
		r := int(rng_u64(&seed_g) % po.PAGE_ROWS)
		nm := rng_u64(&seed_g) & 0x00FF_FFFF
		nv := i64(rng_u64(&seed_g) % 100_000) - 50_000
		nl := u16(rng_u64(&seed_g) % 2000)
		fp, ok := po.galois_update_row(&page, r, nm, nv, nl)
		if fp { fast_hits += 1 }
		chk := page; po.galois_full_rebuild(&chk)
		if !ok || !po.galois_headers_equal(page.header, chk.header) { g_mm += 1 }
	}
	hdrs: [64]po.Cell_Header
	for i := 0; i < 64; i += 1 {
		hdrs[i].mask_or = rng_u64(&seed_g) & 0xFF
		hdrs[i].val_lo = i64(rng_u64(&seed_g) % 500)
		hdrs[i].val_hi = hdrs[i].val_lo + i64(rng_u64(&seed_g) % 500)
	}
	simd_match := po.screen_cell_headers_simd(hdrs[:], 0x15, 100, 400) == po.screen_cell_headers_scalar(hdrs[:], 0x15, 100, 400)
	w_cap, _ := po.eval_tier_subspace_cap(.WARM_L3_FLAT, 0.25, 0.1)
	c_cap, _ := po.eval_tier_subspace_cap(.COLD_ARCHIVE_PAGE, 0.25, 0.1)

	fl_viol := 0
	fl_samples: strings.Builder
	strings.builder_init(&fl_samples, 0, 1 << 14)
	defer strings.builder_destroy(&fl_samples)
	for i := 0; i < 10_000; i += 1 {
		s0 := rng_f64_range(&seed_g, -1000.0, 1000.0)
		s1 := rng_f64_range(&seed_g, -1000.0, 1000.0)
		fl, mid, ok_f := po.shared_area_error_floor(s0, s1)
		if !ok_f || max(abs(s0 + mid), abs(s1 + mid)) < fl { fl_viol += 1 }
		if i < 200 {
			if i > 0 { strings.write_byte(&fl_samples, ',') }
			fmt.sbprintf(&fl_samples, "{{\"s0\":%.17g,\"s1\":%.17g,\"fl\":%.17g,\"mid\":%.17g}}", s0, s1, fl, mid)
		}
	}
	ent_viol := 0
	max_ent_gap := 0.0
	for i := 0; i < 500; i += 1 {
		p_raw: [4]f64; ps := 0.0
		for c := 0; c < 4; c += 1 { p_raw[c] = 0.01 + rng_f64_unit(&seed_g); ps += p_raw[c] }
		for c := 0; c < 4; c += 1 { p_raw[c] /= ps }
		q_cond: [4][4]f64
		for c := 0; c < 4; c += 1 {
			qs := 0.0
			for j := 0; j < 4; j += 1 { q_cond[c][j] = 0.01 + rng_f64_unit(&seed_g); qs += q_cond[c][j] }
			for j := 0; j < 4; j += 1 { q_cond[c][j] /= qs }
		}
		_, _, _, gap, ok_d := po.direct_sum_entropy_decomp(p_raw[:], q_cond[:])
		if !ok_d || gap >= 1e-13 { ent_viol += 1 }
		if gap > max_ent_gap { max_ent_gap = gap }
	}
	fmt.sbprintf(&b,
		"  \"po_g1_galois\": {{\"edits\": 5000, \"fast_path_hits\": %d, \"fast_path_pct\": %.2f, \"header_mismatches\": %d, \"simd_screen_match\": %v, \"warm_cap_enabled\": %v, \"cold_cap_enabled\": %v, \"cold_cap_q16\": %d, \"error_floor_viol\": %d, \"entropy_viol\": %d, \"entropy_max_gap\": %.17g, \"error_floor_samples\": [%s]}},\n",
		fast_hits, f64(fast_hits) * 100.0 / 5000.0, g_mm, simd_match,
		w_cap.cap_enabled, c_cap.cap_enabled, c_cap.cap_q16,
		fl_viol, ent_viol, max_ent_gap, strings.to_string(fl_samples))

	// PO-G2 · 2D Product Tiles & 8-Item Parity + Multiscale Hyperedge Swap
	rr, rc, _ := po.grid_16x16_page_touches(.Row_Major)
	cr, cc, _ := po.grid_16x16_page_touches(.Col_Major)
	tr, tc, ts := po.grid_16x16_page_touches(.Tile_4x4)
	marg_eq := po.parity_marginals_identical()
	pcnt, opt_e, opt_o, common := po.parity_count_common_optima()
	init_p := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	b4_init_e, b2_init_e, sib_init_e := po.multiscale_eval_placement(po.PARITY_EVEN_8[:], init_p)
	pe, b4e, b2e, sibe, sw_e := po.hyperedge_local_swap_optimize(po.PARITY_EVEN_8[:], init_p)
	po_p, b4o, b2o, sibo, sw_o := po.hyperedge_local_swap_optimize(po.PARITY_ODD_8[:], init_p)
	_, _ = pe, po_p
	fmt.sbprintf(&b,
		"  \"po_g2_tiles_hypergraph\": {{\"row_major\": [%.1f, %.1f], \"col_major\": [%.1f, %.1f], \"tile_4x4\": [%.1f, %.1f], \"tile_sum\": %.1f, \"parity_marginals_identical\": %v, \"balanced_partitions\": %d, \"opt_even_touches\": %d, \"opt_odd_touches\": %d, \"common_optima\": %d, \"init_even_b4\": %d, \"init_even_b2\": %d, \"init_even_sib_bytes\": %d, \"opt_even_b4\": %d, \"opt_even_b2\": %d, \"opt_even_sib_bytes\": %d, \"opt_even_swaps\": %d, \"opt_odd_b4\": %d, \"opt_odd_b2\": %d, \"opt_odd_sib_bytes\": %d, \"opt_odd_swaps\": %d}},\n",
		rr, rc, cr, cc, tr, tc, ts, marg_eq, pcnt, opt_e, opt_o, common,
		b4_init_e, b2_init_e, sib_init_e, b4e, b2e, sibe, sw_e, b4o, b2o, sibo, sw_o)

	// PO-G3 · Multiscale Merkle Spine & Verified LRU Cache
	seed_m := u64(135792468)
	payloads: [po.MERKLE_LEAVES][64]u8
	for i := 0; i < po.MERKLE_LEAVES; i += 1 {
		for k := 0; k < 64; k += 1 { payloads[i][k] = u8(rng_u64(&seed_m) & 0xFF) }
	}
	tree := new(po.Merkle_Tree_256); defer free(tree)
	_ = po.merkle_build_256(tree, payloads[:], 1)
	root := po.merkle_root(tree)
	wire_buf: [po.MULTIPROOF_WIRE_MAX]u8
	occ_mm, ver_mm := 0, 0
	mp_samples: strings.Builder
	strings.builder_init(&mp_samples, 0, 1 << 14)
	defer strings.builder_destroy(&mp_samples)
	for tr_i := 0; tr_i < 1000; tr_i += 1 {
		mask: [4]u64
		tk := 1 + int(rng_u64(&seed_m) % 32)
		if tr_i == 0 { tk = 1 } else if tr_i == 1 { tk = 256 }
		if tk == 256 {
			mask = {max(u64), max(u64), max(u64), max(u64)}
		} else {
			pk := 0
			for pk < tk {
				ix := int(rng_u64(&seed_m) % po.MERKLE_LEAVES)
				if !po.mask256_get(mask, ix) { po.mask256_set(&mask, ix); pk += 1 }
			}
		}
		proof, sa, _ := po.merkle_build_multiproof(tree, mask)
		if int(proof.sib_count) != 2 + sa - int(proof.leaf_count) { occ_mm += 1 }
		if int(proof.internal_hash) != 1 + sa { occ_mm += 1 }
		wn, _ := po.multiproof_serialize(&proof, wire_buf[:])
		rtp, ok_d := po.multiproof_deserialize(wire_buf[:wn])
		ok_v, rh := po.merkle_verify_multiproof(root, &rtp, payloads[:])
		if !ok_d || !ok_v || rh != 1 + sa { ver_mm += 1 }
		if tr_i < 100 {
			if tr_i > 0 { strings.write_byte(&mp_samples, ',') }
			fmt.sbprintf(&mp_samples, "{{\"m\":[\"%d\",\"%d\",\"%d\",\"%d\"],\"k\":%d,\"p\":%d,\"hi\":%d,\"sa\":%d}}",
				mask[0], mask[1], mask[2], mask[3], proof.leaf_count, proof.sib_count, proof.internal_hash, sa)
		}
	}
	ch := new(po.Verified_Chunk_Cache); defer free(ch)
	po.cache_init(ch, po.CACHE_SLOTS)
	_, h1 := po.cache_read_verified(ch, tree, payloads[:], 7, root)
	_, h2 := po.cache_read_verified(ch, tree, payloads[:], 7, root)
	tree.gen_id += 1
	_, h3 := po.cache_read_verified(ch, tree, payloads[:], 7, root)
	cold_cache := new(po.Verified_Chunk_Cache); defer free(cold_cache)
	po.cache_init(cold_cache, 0)
	_, ch1 := po.cache_read_verified(cold_cache, tree, payloads[:], 7, root)
	_, ch2 := po.cache_read_verified(cold_cache, tree, payloads[:], 7, root)
	fmt.sbprintf(&b,
		"  \"po_g3_merkle\": {{\"multiproofs_checked\": 1000, \"occupancy_mismatches\": %d, \"verify_mismatches\": %d, \"hot_hit_1\": %v, \"hot_hit_2\": %v, \"gen_bump_hit\": %v, \"cold_hit_1\": %v, \"cold_hit_2\": %v, \"cold_rehashes\": %d, \"samples\": [%s]}},\n",
		occ_mm, ver_mm, h1, h2, h3, ch1, ch2, cold_cache.rehashes, strings.to_string(mp_samples))

	// PO-G4 · Authority Coalescer (export 200 cases for Python exhaustive oracle), Concave Envelope, Break-Even, Fossil Bed, EWMA
	seed_c := u64(24681357)
	c_mm, blk_tot := 0, 0
	runs: [po.MAX_COALESCE_K]po.Coalesce_Run
	coal_samples: strings.Builder
	strings.builder_init(&coal_samples, 0, 1 << 15)
	defer strings.builder_destroy(&coal_samples)
	exported_c := 0
	for tr_i := 0; tr_i < 1000; tr_i += 1 {
		perm := rng_u64(&seed_c) | 0x0001_0001_0001_0001
		k := 2 + int(rng_u64(&seed_c) % 9)
		blocks: [po.MAX_COALESCE_K]u16
		cnt := 0
		for bl := u16(0); bl < 64 && cnt < k; bl += 1 {
			if ((perm >> u64(bl)) & 1) != 0 && (rng_u64(&seed_c) % 3 == 0 || cnt == 0) {
				blocks[cnt] = bl; cnt += 1
			}
		}
		if cnt < 2 { continue }
		B := u64(4096)
		lam := u64(1 + (rng_u64(&seed_c) % 8)) * B
		rc, cost, blk, ok_g := po.coalesce_authority_aware(blocks[:cnt], B, lam, perm, runs[:])
		ref_cost, ok_r := po.coalesce_exhaustive_optimal_cost(blocks[:cnt], B, lam, perm)
		if !ok_g || !ok_r || cost != ref_cost || rc == 0 { c_mm += 1 }
		blk_tot += blk
		if exported_c < 200 {
			if exported_c > 0 { strings.write_byte(&coal_samples, ',') }
			strings.write_string(&coal_samples, "{\"blocks\":[")
			for j := 0; j < cnt; j += 1 { if j > 0 { strings.write_byte(&coal_samples, ',') }; fmt.sbprintf(&coal_samples, "%d", blocks[j]) }
			fmt.sbprintf(&coal_samples, "],\"perm\":\"%d\",\"B\":%d,\"lam\":%d,\"cost\":\"%d\",\"runs\":%d,\"blocked\":%d}}",
				perm, B, lam, cost, rc, blk)
			exported_c += 1
		}
	}
	bed := new(po.Fossil_Bed); defer free(bed)
	po.fossil_bed_init(bed, 12345)
	for i := 0; i < po.FOSSIL_PIN_CAP; i += 1 { _ = po.fossil_pin_add(bed, u64(1 + i), u64(i), 1, 10) }
	pin_ovf := !po.fossil_pin_add(bed, 9999, 0, 1, 10)
	rt: po.Rent_EWMA_Tracker
	po.rent_tracker_init(&rt, 64, 160, 96, 4)
	for tick := 0; tick < 20; tick += 1 {
		reg := u64(1 if (tick & 1) == 0 else 2)
		_, _ = po.rent_tracker_step(&rt, reg, reg * 100, 100)
	}
	flicker_sw := rt.switch_count
	flicker_blk := rt.thrash_blocked
	for tick := 0; tick < 12; tick += 1 { _, _ = po.rent_tracker_step(&rt, 1, 0xA111, 256) }
	for tick := 0; tick < 12; tick += 1 { _, _ = po.rent_tracker_step(&rt, 2, 0xB222, 0) }
	react := false
	for tick := 0; tick < 12; tick += 1 { _, re := po.rent_tracker_step(&rt, 1, 0xA111, 0); if re { react = true } }

	fmt.sbprintf(&b,
		"  \"po_g4_coalescer_regen\": {{\"coalesce_mismatches\": %d, \"illegal_gaps_blocked\": %d, \"be_pos_admit\": %v, \"be_neg_refused\": %v, \"be_low_h_refused\": %v, \"fossil_pin_overflow_refused\": %v, \"ewma_flicker_switches\": %d, \"ewma_flicker_blocked\": %d, \"ewma_aba_reactivated\": %v, \"coalesce_samples\": [%s]}},\n",
		c_mm, blk_tot,
		po.break_even_eval(10_000, 5, 100, -1, 5000, 1000, 500).admit,
		!po.break_even_eval(1000, 5, 10_000, -1, 100, 0, 0).admit,
		!po.break_even_eval(50, 5, 0, 0, 500, 0, 0).admit,
		pin_ovf, flicker_sw, flicker_blk, react, strings.to_string(coal_samples))

	// PO-G5 · Spider dialect
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	c_ok := abi.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = 0xCAFE}
	_, ok_inf := po.emit_physical_receipt(1, 2, 0.0, pos_inf, c_ok, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	r1, ok1 := po.emit_physical_pair_receipt(11, 4.0, 4.0, 77, 4.0, 4.0, c_ok, 0, 4096, 8, 3)
	r2, ok2 := po.emit_physical_pair_receipt(4096 + 199, 4.0, 4.0, 4096 + 2, 4.0, 4.0, c_ok, 0, 4096, 8, 3)
	fmt.sbprintf(&b,
		"  \"po_g5_dialect\": {{\"inf_rejected\": %v, \"belnap_contested\": %v, \"nb2_g1_invariant\": %v, \"ocellus_kind_ok\": %v, \"probe_cost_billed\": %d}}\n",
		!ok_inf, abi.belnap_join(.True, .False) == .Contested,
		ok1 && ok2 && abi.ocellus_epistemic_equal(r1, r2), r1.ocellus == .Physical_Page, r1.probe_cost)
	strings.write_string(&b, "}\n")

	if err := os.write_entire_file(out_path, transmute([]u8)strings.to_string(b)); err != nil {
		fmt.eprintln("Write failed:", out_path, err)
		return 1
	}
	return 0
}

run_bench :: proc(mode: string, iters: int) -> int {
	page: po.Galois_Page
	for i := 0; i < po.PAGE_ROWS; i += 1 {
		page.rows_mask[i] = u64(1) << u64(i & 15)
		page.rows_val[i] = i64(i * 10)
		page.rows_len[i] = u16(100 + i)
	}
	po.galois_full_rebuild(&page)
	hdrs: [64]po.Cell_Header
	for i := 0; i < 64; i += 1 { hdrs[i] = page.header }

	payloads: [po.MERKLE_LEAVES][64]u8
	for i := 0; i < po.MERKLE_LEAVES; i += 1 { payloads[i][0] = u8(i) }
	tree := new(po.Merkle_Tree_256); defer free(tree)
	_ = po.merkle_build_256(tree, payloads[:], 1)
	root := po.merkle_root(tree)
	ch := new(po.Verified_Chunk_Cache); defer free(ch)
	po.cache_init(ch, po.CACHE_SLOTS)
	cc := new(po.Verified_Chunk_Cache); defer free(cc)
	po.cache_init(cc, 0)
	blocks := [8]u16{0, 2, 5, 9, 15, 22, 30, 41}
	runs: [8]po.Coalesce_Run

	samples := make([]f64, iters); defer delete(samples)
	sink := u64(0)
	ops := 256
	if mode == "MERKLE_COLD_0" || mode == "MERKLE_HOT_64" { ops = 64 }
	for it := 0; it < iters; it += 1 {
		t0 := time.tick_now()
		switch mode {
		case "GALOIS_O1":
			for k := 0; k < ops; k += 1 {
				_, _ = po.galois_update_row(&page, k & 63, u64(1) << u64(k & 7), i64(200 + (k & 31)), u16(120 + (k & 15)))
				sink += page.header.mask_or
			}
		case "GALOIS_RESCAN":
			for k := 0; k < ops; k += 1 {
				po.galois_full_rebuild(&page)
				sink += page.header.mask_or
			}
		case "HEADER_SCREEN_SCALAR":
			for k := 0; k < ops; k += 1 {
				sink += u64(po.screen_cell_headers_scalar(hdrs[:], 1, 0, 500))
			}
		case "HEADER_SCREEN_SIMD":
			for k := 0; k < ops; k += 1 {
				sink += u64(po.screen_cell_headers_simd(hdrs[:], 1, 0, 500))
			}
		case "MERKLE_COLD_0":
			for k := 0; k < ops; k += 1 {
				ok, _ := po.cache_read_verified(cc, tree, payloads[:], u32(k & 63), root)
				if ok { sink += 1 }
			}
		case "MERKLE_HOT_64":
			for k := 0; k < ops; k += 1 {
				ok, _ := po.cache_read_verified(ch, tree, payloads[:], u32(k & 63), root)
				if ok { sink += 1 }
			}
		case "COALESCE_AUTH":
			for k := 0; k < ops; k += 1 {
				_, cost, _, _ := po.coalesce_authority_aware(blocks[:], 4096, 8192, max(u64), runs[:])
				sink += u64(cost)
			}
		case:
			fmt.eprintln("Unknown mode:", mode)
			return 1
		}
		samples[it] = f64(time.duration_nanoseconds(time.tick_since(t0))) / 1000.0
	}
	for i := 1; i < iters; i += 1 {
		key := samples[i]; j := i - 1
		for j >= 0 && samples[j] > key { samples[j + 1] = samples[j]; j -= 1 }
		samples[j + 1] = key
	}
	fmt.printf("{{\"mode\":\"%s\",\"iters\":%d,\"ops_per_iter\":%d,\"p50_us\":%.4f,\"p95_us\":%.4f,\"p99_us\":%.4f,\"sink\":%d}}\n",
		mode, iters, ops, samples[iters / 2], samples[(iters * 95) / 100], samples[(iters * 99) / 100], sink)
	return 0
}

main :: proc() {
	if len(os.args) == 3 && os.args[1] == "--functional" {
		os.exit(run_functional(os.args[2]))
	}
	if len(os.args) == 4 && os.args[1] == "--bench" {
		iters, ok := strconv.parse_int(os.args[3])
		if !ok || iters < 10 { fmt.eprintln("Invalid iters"); os.exit(1) }
		os.exit(run_bench(os.args[2], iters))
	}
	fmt.eprintln("Usage: physical_ocellus --functional <out_json> | --bench <mode> <iters>")
	os.exit(1)
}
