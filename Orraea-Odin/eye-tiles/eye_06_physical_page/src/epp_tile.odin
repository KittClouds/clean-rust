package eye_physical_page

import abi "../../../orraea-eyes/ocellus_abi"
import po "../../../orraea-eyes/physical_ocellus/src"

@(private="file")
epp_rng_u64 :: proc "contextless" (s: ^u64) -> u64 {
	x := s^
	x ~= x >> 12; x ~= x << 25; x ~= x >> 27
	s^ = x
	return x * 0x2545_F491_4F6C_DD1D
}

@(private="file")
epp_hex_to_32 :: proc "contextless" (h: string) -> (out: [32]u8) {
	hv :: proc "contextless" (c: u8) -> u8 {
		if c >= '0' && c <= '9' { return c - '0' }
		if c >= 'a' && c <= 'f' { return 10 + (c - 'a') }
		return 10 + (c - 'A')
	}
	for i in 0 ..< 32 {
		out[i] = (hv(h[i * 2]) << 4) | hv(h[i * 2 + 1])
	}
	return out
}

@(private="file")
epp_u64_le :: proc "contextless" (b: []u8) -> (v: u64) {
	for i in 0 ..< 8 { v |= u64(b[i]) << uint(i * 8) }
	return v
}

Epp_Outcome :: struct {
	mother:            Epp_Mother_64,
	receipt:           Epp_Receipt_64,
	state:             Epp_State_64,
	snap:              [8]u64,
	all_ok:            bool,
	donor_abi_ok:      bool,
	blake3_ok:         bool,
	merkle_ok:         bool,
	galois_ok:         bool,
	tile_ok:           bool,
	coalesce_ok:       bool,
	inf_refused:       bool,
	causal_refused:    bool,
	nb2_perm_ok:       bool,
	galois_fast_hits:  u32,
	galois_mismatches: u32,
	coalesce_blocked:  u32,
	cold_rehashes:     u64,
	probe_cost_billed: u32,
	merkle_root_hex:   [64]u8,
}

epp_run_tile :: proc() -> (out: Epp_Outcome) {
	out.donor_abi_ok = size_of(abi.Ocellus_Receipt) == 64 &&
		align_of(abi.Ocellus_Receipt) == 64 &&
		size_of(po.Cell_Header) == 64 &&
		size_of(po.Galois_Page) == 1280 &&
		size_of(po.Fossil_Entry) == 64 &&
		size_of(po.Fossil_Bed) <= po.FOSSIL_MAX_BYTES &&
		u8(abi.Ocellus_Kind.Physical_Page) == EPP_OCELLUS_KIND

	cases: u32 = 0
	refusals: u32 = 0

	// 1. Official BLAKE3 spec vectors ("", "abc").
	empty: [0]u8
	h_e, ok_e := po.blake3_hash_chunk(empty[:])
	exp_e := epp_hex_to_32("af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
	abc := [3]u8{'a', 'b', 'c'}
	h_a, ok_a := po.blake3_hash_chunk(abc[:])
	exp_a := epp_hex_to_32("6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")
	out.blake3_ok = ok_e && po.digest_equal(h_e, exp_e) && ok_a && po.digest_equal(h_a, exp_a)
	cases += 1

	// 2. Merkle 256 multiproof + wire roundtrip + corruption refusals + Hot/Cold cache.
	seed_m := u64(135792468)
	payloads: [po.MERKLE_LEAVES][64]u8
	for i in 0 ..< po.MERKLE_LEAVES {
		for k in 0 ..< 64 { payloads[i][k] = u8(epp_rng_u64(&seed_m) & 0xFF) }
	}
	tree := new(po.Merkle_Tree_256); defer free(tree)
	mk_ok := po.merkle_build_256(tree, payloads[:], 1)
	root := po.merkle_root(tree)
	out.merkle_root_hex = epp_hex32(root)
	cmask: [4]u64
	po.mask256_set(&cmask, 3)
	po.mask256_set(&cmask, 42)
	cp, sa, ok_cp := po.merkle_build_multiproof(tree, cmask)
	wire: [po.MULTIPROOF_WIRE_MAX]u8
	wn, ok_w := po.multiproof_serialize(&cp, wire[:])
	rtp, ok_d := po.multiproof_deserialize(wire[:wn])
	ok_v, rh := po.merkle_verify_multiproof(root, &rtp, payloads[:])
	bad_pay := payloads; bad_pay[3][0] ~= 0x01
	v_flip, _ := po.merkle_verify_multiproof(root, &cp, bad_pay[:])
	cp_swap := cp; cp_swap.siblings[0], cp_swap.siblings[1] = cp_swap.siblings[1], cp_swap.siblings[0]
	v_swap, _ := po.merkle_verify_multiproof(root, &cp_swap, payloads[:])
	bad_root := root; bad_root[0] ~= 0x80
	v_root, _ := po.merkle_verify_multiproof(bad_root, &cp, payloads[:])
	_, ok_trunc := po.multiproof_deserialize(wire[:wn - 1])
	if !v_flip { refusals += 1 }
	if !v_swap { refusals += 1 }
	if !v_root { refusals += 1 }
	if !ok_trunc { refusals += 1 }

	ch := new(po.Verified_Chunk_Cache); defer free(ch)
	po.cache_init(ch, po.CACHE_SLOTS)
	_, h1 := po.cache_read_verified(ch, tree, payloads[:], 7, root)
	_, h2 := po.cache_read_verified(ch, tree, payloads[:], 7, root)
	tree.gen_id += 1
	_, h3 := po.cache_read_verified(ch, tree, payloads[:], 7, root)
	cc := new(po.Verified_Chunk_Cache); defer free(cc)
	po.cache_init(cc, 0)
	_, ch1 := po.cache_read_verified(cc, tree, payloads[:], 7, root)
	_, ch2 := po.cache_read_verified(cc, tree, payloads[:], 7, root)
	out.cold_rehashes = cc.rehashes
	out.merkle_ok = mk_ok && ok_cp && ok_w && ok_d && ok_v && rh == 1 + sa &&
		!v_flip && !v_swap && !v_root && !ok_trunc &&
		!h1 && h2 && !h3 && !ch1 && !ch2 && cc.rehashes == 16
	cases += 2

	// 3. Galois shell 200 edits vs full rebuild + SIMD header screen + fault cleaver error floor & subspace cap.
	seed_g := u64(0x55AA_1234_9876_FEDC)
	page: po.Galois_Page
	for i in 0 ..< po.PAGE_ROWS {
		page.rows_mask[i] = epp_rng_u64(&seed_g) & 0x00FF_FFFF
		page.rows_val[i] = i64(epp_rng_u64(&seed_g) % 100_000) - 50_000
		page.rows_len[i] = u16(epp_rng_u64(&seed_g) % 2000)
	}
	po.galois_full_rebuild(&page)
	fast_hits: u32 = 0
	g_mm: u32 = 0
	for _ in 0 ..< 200 {
		r := int(epp_rng_u64(&seed_g) % po.PAGE_ROWS)
		nm := epp_rng_u64(&seed_g) & 0x00FF_FFFF
		nv := i64(epp_rng_u64(&seed_g) % 100_000) - 50_000
		nl := u16(epp_rng_u64(&seed_g) % 2000)
		fp, ok_u := po.galois_update_row(&page, r, nm, nv, nl)
		if fp { fast_hits += 1 }
		chk := page; po.galois_full_rebuild(&chk)
		if !ok_u || !po.galois_headers_equal(page.header, chk.header) { g_mm += 1 }
	}
	hdrs: [64]po.Cell_Header
	for i in 0 ..< 64 { hdrs[i] = page.header }
	simd_ok := po.screen_cell_headers_simd(hdrs[:], 0x15, -50_000, 50_000) == po.screen_cell_headers_scalar(hdrs[:], 0x15, -50_000, 50_000)
	w_cap, w_ok := po.eval_tier_subspace_cap(.WARM_L3_FLAT, 0.25, 0.1)
	c_cap, c_ok := po.eval_tier_subspace_cap(.COLD_ARCHIVE_PAGE, 0.25, 0.1)
	fl, mid, ok_fl := po.shared_area_error_floor(1.0, 5.0)
	out.galois_fast_hits = fast_hits
	out.galois_mismatches = g_mm
	out.galois_ok = g_mm == 0 && fast_hits >= 180 && simd_ok &&
		w_ok && !w_cap.cap_enabled && c_ok && c_cap.cap_enabled &&
		ok_fl && max(abs(1.0 + mid), abs(5.0 + mid)) >= fl
	cases += 2

	// 4. Hypergraph tile (4x4 optimal) + 8-item parity (14/8=1.75).
	_, _, ts := po.grid_16x16_page_touches(.Tile_4x4)
	marg_eq := po.parity_marginals_identical()
	pcnt, opt_e, opt_o, common := po.parity_count_common_optima()
	init_p := [8]u8{0, 1, 2, 3, 4, 5, 6, 7}
	_, b4e, _, _, _ := po.hyperedge_local_swap_optimize(po.PARITY_EVEN_8[:], init_p)
	_, b4o, _, _, _ := po.hyperedge_local_swap_optimize(po.PARITY_ODD_8[:], init_p)
	out.tile_ok = ts == 8.0 && marg_eq && pcnt == 35 && opt_e == 14 && opt_o == 14 && common == 0 && b4e == 14 && b4o == 14
	cases += 2

	// 5. Authority-aware coalescing + break-even + fossil bed pin overflow refusal + EWMA A->B->A reactivation.
	seed_c := u64(24681357)
	runs: [po.MAX_COALESCE_K]po.Coalesce_Run
	c_mm := 0
	blk_tot: u32 = 0
	for _ in 0 ..< 100 {
		perm := epp_rng_u64(&seed_c) | 0x0001_0001_0001_0001
		blocks: [po.MAX_COALESCE_K]u16
		cnt := 0
		for bl := u16(0); bl < 64 && cnt < 8; bl += 1 {
			if ((perm >> u64(bl)) & 1) != 0 && (epp_rng_u64(&seed_c) % 3 == 0 || cnt == 0) {
				blocks[cnt] = bl; cnt += 1
			}
		}
		if cnt < 2 { continue }
		rc, cost, blk, ok_g := po.coalesce_authority_aware(blocks[:cnt], 4096, 16384, perm, runs[:])
		ref_cost, ok_r := po.coalesce_exhaustive_optimal_cost(blocks[:cnt], 4096, 16384, perm)
		if !ok_g || !ok_r || cost != ref_cost || rc == 0 { c_mm += 1 }
		blk_tot += u32(blk)
	}
	bed := new(po.Fossil_Bed); defer free(bed)
	po.fossil_bed_init(bed, 12345)
	for i in 0 ..< po.FOSSIL_PIN_CAP { _ = po.fossil_pin_add(bed, u64(1 + i), u64(i), 1, 10) }
	pin_ovf := !po.fossil_pin_add(bed, 9999, 0, 1, 10)
	if pin_ovf { refusals += 1 }
	rt: po.Rent_EWMA_Tracker
	po.rent_tracker_init(&rt, 64, 160, 96, 4)
	for tick in 0 ..< 20 {
		reg := u64(1 if (tick & 1) == 0 else 2)
		_, _ = po.rent_tracker_step(&rt, reg, reg * 100, 100)
	}
	flicker_sw := rt.switch_count
	for _ in 0 ..< 12 { _, _ = po.rent_tracker_step(&rt, 1, 0xA111, 256) }
	for _ in 0 ..< 12 { _, _ = po.rent_tracker_step(&rt, 2, 0xB222, 0) }
	react := false
	for _ in 0 ..< 12 { _, re := po.rent_tracker_step(&rt, 1, 0xA111, 0); if re { react = true } }
	out.coalesce_blocked = blk_tot
	out.coalesce_ok = c_mm == 0 && blk_tot > 0 &&
		po.break_even_eval(10_000, 5, 100, -1, 5000, 1000, 500).admit &&
		!po.break_even_eval(1000, 5, 10_000, -1, 100, 0, 0).admit &&
		pin_ovf && flicker_sw == 0 && react
	cases += 3

	// 6. Physical_Page 64 B Ocellus_Receipt (+Inf & causal refused, NB2-G1 tie, billed cost = 4104).
	c_ok_s := abi.Causal_Stamp{source_epoch = 3, available_epoch = 5, origin_root = 0xCAFE}
	c_bad := abi.Causal_Stamp{source_epoch = 9, available_epoch = 5, origin_root = 0xCAFE}
	pos_inf := transmute(f64)u64(0x7ff0_0000_0000_0000)
	_, ok_inf := po.emit_physical_receipt(1, 2, 0.0, pos_inf, c_ok_s, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	_, ok_cau := po.emit_physical_receipt(1, 2, 0.1, 0.2, c_bad, 0x1, .True, .Confirmed_Distinct, 4096, 8, 1)
	out.inf_refused = !ok_inf
	out.causal_refused = !ok_cau
	if out.inf_refused { refusals += 1 }
	if out.causal_refused { refusals += 1 }
	r1, ok1 := po.emit_physical_pair_receipt(11, 4.0, 4.0, 77, 4.0, 4.0, c_ok_s, 0, 4096, 8, 3)
	r2, ok2 := po.emit_physical_pair_receipt(4295, 4.0, 4.0, 4098, 4.0, 4.0, c_ok_s, 0, 4096, 8, 3)
	out.probe_cost_billed = r1.probe_cost
	out.nb2_perm_ok = ok1 && ok2 && r1.ocellus == .Physical_Page && r1.identity == .Confirmed_Tie &&
		r1.probe_cost == 4104 && abi.ocellus_epistemic_equal(r1, r2)

	out.all_ok = out.donor_abi_ok && out.blake3_ok && out.merkle_ok && out.galois_ok &&
		out.tile_ok && out.coalesce_ok && out.inf_refused && out.causal_refused && out.nb2_perm_ok

	flags := u32(0)
	if out.blake3_ok { flags |= EPP_FLAG_BLAKE3_OK }
	if out.merkle_ok { flags |= EPP_FLAG_MERKLE_OK }
	if out.galois_ok { flags |= EPP_FLAG_GALOIS_OK }
	if out.tile_ok { flags |= EPP_FLAG_TILE_OK }
	if out.coalesce_ok { flags |= EPP_FLAG_COALESCE_OK }
	if out.nb2_perm_ok && out.inf_refused && out.causal_refused { flags |= EPP_FLAG_NB2_OK }

	root_lo := epp_u64_le(root[:8])
	out.mother = epp_make_mother(flags)
	out.receipt = Epp_Receipt_64{
		magic_ver           = EPP_MAGIC,
		belnap              = EPP_BELNAP_TRUE if out.all_ok else EPP_BELNAP_FALSE,
		ocellus_kind        = EPP_OCELLUS_KIND,
		ocellus_slots_added = 0,
		donor_receipt_bytes = 64,
		cases_checked       = cases,
		refusals_verified   = refusals,
		galois_fast_hits    = fast_hits,
		galois_mismatches   = g_mm,
		tile_sum_4x4        = u32(ts),
		parity_opt_even     = u32(opt_e),
		parity_common_opt   = u32(common),
		coalesce_blocked    = blk_tot,
		ewma_flicker_sw     = u32(flicker_sw),
		blake3_ok           = 1 if out.blake3_ok else 0,
		merkle_ok           = 1 if out.merkle_ok else 0,
		aba_reactivated     = 1 if react else 0,
		all_ok              = 1 if out.all_ok else 0,
		probe_cost_billed   = r1.probe_cost,
		merkle_root_lo_u64  = root_lo,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = epp_crc32_bytes(raw_r[:60])

	out.state = Epp_State_64{
		step_clk            = u64(cases + refusals),
		flags               = flags,
		ocellus_kind        = EPP_OCELLUS_KIND,
		ocellus_slots_added = 0,
		all_ok              = 1 if out.all_ok else 0,
		checks_passed       = cases,
		refusals_seen       = refusals,
		last_digest_lo      = root_lo,
		last_digest_hi      = epp_u64_le(h_a[:8]) ~ u64(out.receipt.checksum_crc32),
		rng_state           = 0x4550_505F_3230_3236,
	}
	out.snap = [8]u64{
		root_lo,
		epp_u64_le(h_e[:8]),
		epp_u64_le(h_a[:8]),
		u64(fast_hits),
		u64(blk_tot),
		cc.rehashes,
		u64(r1.probe_cost),
		u64(out.receipt.checksum_crc32),
	}
	return out
}
