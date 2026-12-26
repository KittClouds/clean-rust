package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import bnd "../src"

build_cold_fixture :: proc() -> (m: bnd.Bnd_Mother_64, r: bnd.Bnd_Receipt_64, ss: bnd.Bnd_Sampler_State_64, snap: [8]u64) {
	m = bnd.bnd_make_mother()
	r = bnd.Bnd_Receipt_64{
		magic_ver = bnd.BND_MAGIC, belnap = bnd.BND_BELNAP_TRUE, prec_profile = u8(bnd.Bnd_Prec_Profile.Q16_CERT),
		sample_mode = u8(bnd.Bnd_Sample_Mode.CERTIFIED_APPROXIMATE),
		flags = bnd.BND_FLAG_ZERO_FLOAT | bnd.BND_FLAG_KERDOCK_OK | bnd.BND_FLAG_HDC_SET_OK | bnd.BND_FLAG_PROB_CERT | bnd.BND_FLAG_CROWN_OK,
		ocellus_slots = 0, kerdock_pairs = 130816, kerdock_fails = 0,
		radix_tests = 2000, radix_fails = 0, nucleus_disc = 336, hdc_perm_fails = 0,
		prng_state = 0x2026_1222_0606_0001,
	}
	r.checksum_crc32 = bnd.bnd_crc32_bytes(([^]u8)(&r)[:36])
	ss = bnd.Bnd_Sampler_State_64{
		prng_s0 = 0x1234_5678_9ABC_DEF0, prng_s1 = 0xFEDC_BA98_7654_3210,
		mode = u8(bnd.Bnd_Sample_Mode.TOP_P), prec_profile = u8(bnd.Bnd_Prec_Profile.Q32_RESCUE),
		inv_temp_q16 = bnd.BND_Q16_ONE, top_k = 32, top_p_q16 = 58982, eps_num = 1, eps_den = 10000,
		draws_total = 1000, rejects_tot = 3, omitted_u = 1, retained_s = 65536,
	}
	for i in 0 ..< 8 { snap[i] = 0xB0D1_0000_0000_0000 + u64(i * 257) }
	return
}

// Shell-sort exact Top-r magnitude sum reference for RADIX-CROWN parity
ref_top_r_sum :: proc(y: ^[bnd.BND_DIM]i32, mask: bnd.Bnd_Vec, r: int) -> u128 {
	vals: [bnd.BND_DIM]u32
	n := 0
	for j in 0 ..< bnd.BND_DIM {
		if ((mask[j >> 6] >> uint(j & 63)) & 1) != 0 {
			vals[n] = bnd.bnd_abs_i32_exact(y[j])
			n += 1
		}
	}
	// Shell sort descending
	gap := n >> 1
	for gap > 0 {
		for i in gap ..< n {
			v := vals[i]; j := i
			for j >= gap && vals[j - gap] < v { vals[j] = vals[j - gap]; j -= gap }
			vals[j] = v
		}
		gap >>= 1
	}
	lim := min(r, n)
	acc: u128 = 0
	for i in 0 ..< lim { acc += u128(vals[i]) }
	return acc
}

main :: proc() {
	args := os.args
	if len(args) >= 4 && (args[1] == "--cold-write" || args[1] == "--cold-verify" || args[1] == "--cold-tamper") {
		hz, ok := strconv.parse_u64(args[3]); if !ok { os.exit(2) }
		m, r, ss, snap := build_cold_fixture()
		if args[1] == "--cold-write" {
			res := bnd.bnd_cold_write(args[2], &m, &r, &ss, &snap, u32(hz))
			if !res.ok { os.exit(3) }
			fmt.printf("COLD_WRITE_OK H=%d abi=0x%08x inc_w=%d digest=%s\n", res.horizon, res.envelope_abi, res.incarnation_written, string(res.digest_hex[:16]))
			os.exit(0)
		} else if args[1] == "--cold-verify" {
			res := bnd.bnd_cold_verify(args[2], &m, &r, &ss, &snap, u32(hz))
			if !res.ok { os.exit(4) }
			fmt.printf("COLD_VERIFY_OK H=%d inc_r=%d reopen_bytes=%d sha_checks=%d handles=%d digest=%s\n", res.horizon, res.incarnation_reopened, res.reopen_payload_bytes, res.reopen_payload_sha_checks, res.max_live_handles, string(res.digest_hex[:16]))
			os.exit(0)
		} else {
			bad_s := snap; bad_s[3] ~= 1
			res := bnd.bnd_cold_verify(args[2], &m, &r, &ss, &bad_s, u32(hz))
			if res.ok { os.exit(5) }
			fmt.printf("COLD_TAMPER_CAUGHT H=%d state_ok=%v\n", hz, res.state_ok)
			os.exit(0)
		}
	}

	out_dir := args[1] if len(args) >= 2 else "."
	if !os.exists(out_dir) { _ = os.make_directory_all(out_dir) }

	// ---- IO1: Exhaustive Kerdock verification (130,816 pairs!) + economics ----
	t_gen0 := time.now()
	gen := bnd.bnd_kerdock_build_gen()
	ns_gen_tbl := u64(time.duration_nanoseconds(time.since(t_gen0)))
	t_kv0 := time.now()
	k_pairs, k_fails, k_ortho_fails := bnd.bnd_kerdock_verify_all_pairs(&gen)
	ns_k_verify := u64(time.duration_nanoseconds(time.since(t_kv0)))
	is_prim := bnd.bnd_gf512_is_primitive()

	// IO1 economics: on-demand 1024 codewords vs cached coset masks + Walsh
	t_od0 := time.now(); sink_od: u64 = 0
	for a in u32(0) ..< 1024 {
		cw := bnd.bnd_kerdock_codeword(&gen, bnd.bnd_addr_pack(a & 511, a))
		sink_od ~= cw[0]
	}
	ns_ondemand := u64(time.duration_nanoseconds(time.since(t_od0)))
	cosets_cache := make([]bnd.Bnd_Vec, bnd.BND_COSETS); defer delete(cosets_cache)
	t_cc0 := time.now()
	for c in u32(0) ..< bnd.BND_COSETS { cosets_cache[c] = bnd.bnd_kerdock_coset_mask(&gen, c) }
	ns_cache_build := u64(time.duration_nanoseconds(time.since(t_cc0)))
	t_cw0 := time.now(); sink_cw: u64 = 0
	for a in u32(0) ..< 1024 {
		cw := bnd.bnd_vec_xor(cosets_cache[a & 511], bnd.bnd_walsh_mask(a))
		sink_cw ~= cw[0]
	}
	ns_cached_gen := u64(time.duration_nanoseconds(time.since(t_cw0)))

	// ---- IO2: Phantom correlation, 100 permutation tests, 120/120 positional retrieval ----
	rng := bnd.bnd_rng_seed(20261223)
	static_tie := bnd.bnd_rng_vec(&rng)
	perm_old := 0; perm_canon := 0; perm_fast := 0
	sum_dot_static: i64 = 0; sum_dot_canon: i64 = 0; sum_dot_fast: i64 = 0
	t_hdc_c0 := time.now()
	for _ in 0 ..< 100 {
		xs := [4]bnd.Bnd_Vec{bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng)}
		ys := [4]bnd.Bnd_Vec{xs[3], xs[2], xs[1], xs[0]}
		b_old_x := bnd.bnd_bundle_rotxor(xs[:])
		b_old_y := bnd.bnd_bundle_rotxor(ys[:])
		if !bnd.bnd_vec_eq(b_old_x, b_old_y) { perm_old += 1 }
		b_can_x := bnd.bnd_bundle_set_canonical(xs[:])
		b_can_y := bnd.bnd_bundle_set_canonical(ys[:])
		if !bnd.bnd_vec_eq(b_can_x, b_can_y) { perm_canon += 1 }
		b_fst_x := bnd.bnd_bundle_set_fast_comm(xs[:])
		b_fst_y := bnd.bnd_bundle_set_fast_comm(ys[:])
		if !bnd.bnd_vec_eq(b_fst_x, b_fst_y) { perm_fast += 1 }
		zs := [4]bnd.Bnd_Vec{bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng)}
		sum_dot_static += i64(bnd.bnd_dot_binary(bnd.bnd_bundle_static_tie(xs[:], static_tie), bnd.bnd_bundle_static_tie(zs[:], static_tie)))
		sum_dot_canon += i64(bnd.bnd_dot_binary(b_can_x, bnd.bnd_bundle_set_canonical(zs[:])))
		sum_dot_fast += i64(bnd.bnd_dot_binary(b_fst_x, bnd.bnd_bundle_set_fast_comm(zs[:])))
	}
	ns_hdc_100 := u64(time.duration_nanoseconds(time.since(t_hdc_c0)))
	// Benchmark canonical vs fast_comm individually
	bxs := [4]bnd.Bnd_Vec{bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng), bnd.bnd_rng_vec(&rng)}
	t_c2 := time.now(); sink_hc: u64 = 0
	for _ in 0 ..< 2000 { sink_hc ~= bnd.bnd_bundle_set_canonical(bxs[:])[0] }
	ns_canon_2k := u64(time.duration_nanoseconds(time.since(t_c2)))
	t_f2 := time.now(); sink_hf: u64 = 0
	for _ in 0 ..< 2000 { sink_hf ~= bnd.bnd_bundle_set_fast_comm(bxs[:])[0] }
	ns_fast_2k := u64(time.duration_nanoseconds(time.since(t_f2)))

	// Positional retrieval: 8 bundles x 15 slots = 120 retrievals from 64-symbol vocab!
	vocab: [64]bnd.Bnd_Vec
	for i in 0 ..< 64 { vocab[i] = bnd.bnd_rng_vec(&rng) }
	pos_ok := 0; pos_tot := 0; min_margin: i32 = 2000
	for _ in 0 ..< 8 {
		seq: [15]bnd.Bnd_Vec
		truth: [15]int
		for s in 0 ..< 15 {
			idx := int(bnd.bnd_rng_u64(&rng) % 64)
			truth[s] = idx; seq[s] = vocab[idx]
		}
		sb := bnd.bnd_bundle_sequence(seq[:])
		for s in 0 ..< 15 {
			got, bd, ru := bnd.bnd_retrieve_position(sb, s, vocab[:])
			if got == truth[s] { pos_ok += 1 }
			if bd - ru < min_margin { min_margin = bd - ru }
			pos_tot += 1
		}
	}

	// ---- IO3: Nucleus 33,280 tests, adversarial tail-mass, Lemire widths 2..10 + u64 ----
	nuc_disc: u32 = 0; nuc_tot: u32 = 0
	for n in u64(1) ..= 64 {
		for k in u32(1) ..= 16 {
			tp := k * 4096
			for pref in u64(1) ..= n {
				a := bnd.bnd_nucleus_reached_legacy_rounded(pref, n, tp)
				b := bnd.bnd_nucleus_reached_exact(pref, n, tp)
				if a != b { nuc_disc += 1 }
				nuc_tot += 1
			}
		}
	}
	w16 := bnd.bnd_exp2_neg_q16(16 << 16)
	w17 := bnd.bnd_exp2_neg_q16(17 << 16)
	u17 := bnd.bnd_tail_upper_bound(65536, 17, 16)
	u18 := bnd.bnd_tail_upper_bound(65536, 18, 16)
	u20 := bnd.bnd_tail_upper_bound(65536, 20, 16)
	u30 := bnd.bnd_tail_upper_bound(65536, 30, 16)
	admit17 := bnd.bnd_tail_mass_admitted(65536, u17, 1, 10000)
	admit30 := bnd.bnd_tail_mass_admitted(65536, u30, 1, 10000)
	// Q32 rescue at d=17 gives exact nonzero weight!
	w17_q32 := bnd.bnd_exp2_neg_q32(17 << 16)
	lem_tot, lem_fails := bnd.bnd_lemire_verify_widths_2_to_10()
	// Native u64 Lemire adversarial rejection count: bound = 2^63 + 1 (near worst case!)
	lrng := bnd.bnd_rng_seed(777)
	adv_draws: u64 = 0
	for _ in 0 ..< 10000 { _, dr, _ := bnd.bnd_lemire_nodiv(&lrng, (u64(1) << 63) + 1); adv_draws += dr }

	// ---- IO4: 2,000 RADIX-CROWN tests + real hierarchical Top-k pruning benchmark ----
	rc_fails: u32 = 0; rc_strict: u32 = 0
	slack_sum: u128 = 0; slack_max: u128 = 0
	dot_mm: u32 = 0
	for _ in 0 ..< 2000 {
		y: [bnd.BND_DIM]i32
		for j in 0 ..< bnd.BND_DIM { y[j] = bnd.bnd_rng_range_i32(&rng, -512, 512) }
		qp := bnd.bnd_prepare_query(&y)
		// Bit-sliced parity sample
		cw_s := bnd.bnd_rng_vec(&rng)
		if bnd.bnd_score_bitsliced_1024(&qp, cw_s) != bnd.bnd_score_scalar_1024(&y, cw_s) { dot_mm += 1 }
		m1 := bnd.bnd_rng_vec(&rng); m2 := bnd.bnd_rng_vec(&rng)
		mask: bnd.Bnd_Vec
		for w in 0 ..< bnd.BND_WORDS { mask[w] = m1[w] & m2[w] }
		r := u32(bnd.bnd_rng_range_i32(&rng, 0, 1025))
		got := bnd.bnd_radix_crown(mask, &qp, r)
		ref := ref_top_r_sum(&y, mask, int(r))
		if got != ref { rc_fails += 1 }
		bnd_g := bnd.bnd_bound_band_gain(&qp, mask, r)
		if got < bnd_g {
			rc_strict += 1
			sl := bnd_g - got
			slack_sum += sl
			if sl > slack_max { slack_max = sl }
		}
	}
	// Real hierarchical Top-1 cluster pruning test (32 clusters x 32 members = 1,024 candidates, 64 queries!)
	CLUSTERS :: 32
	MEMBERS :: 32
	centroids: [CLUSTERS]bnd.Bnd_Vec
	metas: [CLUSTERS]bnd.Bnd_Cluster_Meta
	all_mems := make([]bnd.Bnd_Vec, CLUSTERS * MEMBERS); defer delete(all_mems)
	for ci in 0 ..< CLUSTERS {
		cent := bnd.bnd_rng_vec(&rng)
		centroids[ci] = cent
		for mi in 0 ..< MEMBERS {
			mv := cent
			// Flip up to 24 coordinates restricted to a 96-coord block per cluster
			nflip := int(bnd.bnd_rng_range_i32(&rng, 0, 25))
			for _ in 0 ..< nflip {
				bit := ((ci * 31) + int(bnd.bnd_rng_u64(&rng) % 96)) & 1023
				mv[bit >> 6] ~= u64(1) << uint(bit & 63)
			}
			all_mems[ci * MEMBERS + mi] = mv
		}
		metas[ci] = bnd.bnd_build_cluster_meta(cent, all_mems[ci * MEMBERS : (ci + 1) * MEMBERS], 1)
	}
	meta_ok := true
	for ci in 0 ..< CLUSTERS {
		if !bnd.bnd_verify_cluster_meta(&metas[ci], all_mems[ci * MEMBERS : (ci + 1) * MEMBERS]) { meta_ok = false }
	}
	top1_mm := 0; invalid_prunes := 0
	pruned_c0 := 0; pruned_c1 := 0; pruned_c2 := 0; pruned_c3 := 0; scored_c4 := 0
	t_scan0 := time.now(); sink_sc: i64 = 0
	queries := make([][bnd.BND_DIM]i32, 64); defer delete(queries)
	exact_best := make([]i64, 64); defer delete(exact_best)
	exact_id := make([]u32, 64); defer delete(exact_id)
	for qi in 0 ..< 64 {
		for j in 0 ..< bnd.BND_DIM { queries[qi][j] = bnd.bnd_rng_range_i32(&rng, -256, 256) }
		// Make query aligned with cluster 0 centroid to exercise strong pruning
		if qi & 1 == 0 {
			for j in 0 ..< bnd.BND_DIM {
				sgn: i32 = -1 if ((centroids[qi % CLUSTERS][j >> 6] >> uint(j & 63)) & 1) != 0 else 1
				mag := bnd.bnd_rng_range_i32(&rng, 1, 200)
				queries[qi][j] = sgn * mag
			}
		}
		best_s: i64 = min(i64); best_i: u32 = max(u32)
		for gi in 0 ..< CLUSTERS * MEMBERS {
			sc := bnd.bnd_score_scalar_1024(&queries[qi], all_mems[gi])
			if sc > best_s || (sc == best_s && u32(gi) < best_i) { best_s = sc; best_i = u32(gi) }
		}
		exact_best[qi] = best_s; exact_id[qi] = best_i; sink_sc ~= best_s
	}
	ns_full_scan := u64(time.duration_nanoseconds(time.since(t_scan0)))

	t_hier0 := time.now()
	for qi in 0 ..< 64 {
		qp := bnd.bnd_prepare_query(&queries[qi])
		// Evaluate centroids first to seed threshold
		thr_s: i64 = min(i64); thr_i: u32 = max(u32)
		all_ones: bnd.Bnd_Vec
		for w in 0 ..< bnd.BND_WORDS { all_ones[w] = ~u64(0) }
		for ci in 0 ..< CLUSTERS {
			cs := bnd.bnd_score_bitsliced_1024(&qp, metas[ci].centroid)
			// Note: centroid is member 0? Not guaranteed; evaluate safely via exact cluster bound
			base := cs
			min_id := u32(ci * MEMBERS)
			g0 := bnd.bnd_bound_c0_gain(&qp, metas[ci].radius)
			if bnd.bnd_can_prune_cluster(bnd.bnd_upper_score(base, g0), thr_s, min_id, thr_i) { pruned_c0 += 1; continue }
			d_dir := bnd.bnd_eligible_mask(&qp, metas[ci].centroid, all_ones)
			g1 := bnd.bnd_bound_band_gain(&qp, d_dir, metas[ci].radius)
			if bnd.bnd_can_prune_cluster(bnd.bnd_upper_score(base, g1), thr_s, min_id, thr_i) { pruned_c1 += 1; continue }
			d_var := bnd.bnd_eligible_mask(&qp, metas[ci].centroid, metas[ci].var_mask)
			g2 := bnd.bnd_bound_band_gain(&qp, d_var, metas[ci].radius)
			if bnd.bnd_can_prune_cluster(bnd.bnd_upper_score(base, g2), thr_s, min_id, thr_i) { pruned_c2 += 1; continue }
			g3 := bnd.bnd_radix_crown(d_var, &qp, metas[ci].radius)
			ub3 := bnd.bnd_upper_score(base, g3)
			if bnd.bnd_can_prune_cluster(ub3, thr_s, min_id, thr_i) {
				if ci * MEMBERS <= int(exact_id[qi]) && int(exact_id[qi]) < (ci + 1) * MEMBERS { invalid_prunes += 1 }
				pruned_c3 += 1; continue
			}
			scored_c4 += 1
			for mi in 0 ..< MEMBERS {
				gid := u32(ci * MEMBERS + mi)
				sc := bnd.bnd_score_scalar_1024(&queries[qi], all_mems[gid])
				if sc > thr_s || (sc == thr_s && gid < thr_i) { thr_s = sc; thr_i = gid }
			}
		}
		if thr_s != exact_best[qi] || thr_i != exact_id[qi] { top1_mm += 1 }
	}
	ns_hier := u64(time.duration_nanoseconds(time.since(t_hier0)))

	// Write deterministic JSON receipt (NO wall-clock timings!)
	sb := strings.builder_make(); defer strings.builder_destroy(&sb)
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"schema\": \"boundary-a001-receipt-v1\",\n")
	strings.write_string(&sb, "  \"campaign\": \"boundary-a001\",\n")
	strings.write_string(&sb, "  \"authority\": \"proposed\",\n")
	strings.write_string(&sb, "  \"scientific_qualification\": \"HOLD\",\n")
	strings.write_string(&sb, "  \"review_kind\": \"ai_only_self_audit\",\n")
	strings.write_string(&sb, "  \"zero_float\": true,\n")
	strings.write_string(&sb, "  \"ocellus_slots_used\": 0,\n")
	fmt.sbprintf(&sb, "  \"io1_kerdock\": {{\"poly_hex\": \"0x%x\", \"is_primitive\": %v, \"gen_payload_bytes\": %d, \"pairs\": %d, \"fails\": %d, \"ortho_fails\": %d}},\n",
		bnd.BND_FIELD_POLY, is_prim, size_of(bnd.Bnd_Kerdock_Gen), k_pairs, k_fails, k_ortho_fails)
	fmt.sbprintf(&sb, "  \"io2_hdc\": {{\"perm_fail_rotxor\": %d, \"perm_fail_canonical\": %d, \"perm_fail_fast_comm\": %d, \"mean_dot_static_x10\": %d, \"mean_dot_canon_x10\": %d, \"mean_dot_fast_x10\": %d, \"pos_ret_ok\": %d, \"pos_ret_tot\": %d, \"pos_min_margin\": %d}},\n",
		perm_old, perm_canon, perm_fast, (sum_dot_static * 10) / 100, (sum_dot_canon * 10) / 100, (sum_dot_fast * 10) / 100, pos_ok, pos_tot, min_margin)
	fmt.sbprintf(&sb, "  \"io3_prob\": {{\"w16_q16\": %d, \"w17_q16\": %d, \"w17_q32\": %d, \"u17_q16\": %d, \"u18_q16\": %d, \"u20_q16\": %d, \"admit_d17_1bp\": %v, \"admit_d30_1bp\": %v, \"nucleus_disc\": %d, \"nucleus_total\": %d, \"lemire_bounds\": %d, \"lemire_fails\": %d, \"lemire_adv_draws_10k\": %d}},\n",
		w16, w17, w17_q32, u64(u17), u64(u18), u64(u20), admit17, admit30, nuc_disc, nuc_tot, lem_tot, lem_fails, adv_draws)
	fmt.sbprintf(&sb, "  \"io4_search\": {{\"dot_mm\": %d, \"radix_tests\": 2000, \"radix_fails\": %d, \"strict_over_band\": %d, \"mean_slack_x100\": %d, \"max_slack\": %d, \"meta_ok\": %v, \"top1_mm\": %d, \"invalid_prunes\": %d, \"c0\": %d, \"c1\": %d, \"c2\": %d, \"c3\": %d, \"c4\": %d}}\n",
		dot_mm, rc_fails, rc_strict, u64((slack_sum * 100) / 2000), u64(slack_max), meta_ok, top1_mm, invalid_prunes, pruned_c0, pruned_c1, pruned_c2, pruned_c3, scored_c4)
	strings.write_string(&sb, "}\n")
	_ = os.write_entire_file(fmt.tprintf("%s\\BND-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(sb))

	bsb := strings.builder_make(); defer strings.builder_destroy(&bsb)
	fmt.sbprintf(&bsb, "metric,count,elapsed_ns,sink\n")
	fmt.sbprintf(&bsb, "kerdock_gen_table,1,%d,%d\n", ns_gen_tbl, gen.h_mask[0] & 0xFFFF)
	fmt.sbprintf(&bsb, "kerdock_verify_all_pairs,%d,%d,%d\n", k_pairs, ns_k_verify, k_fails)
	fmt.sbprintf(&bsb, "kerdock_ondemand_1024,1024,%d,%d\n", ns_ondemand, sink_od & 0xFFFF)
	fmt.sbprintf(&bsb, "kerdock_cache_build_512,512,%d,%d\n", ns_cache_build, cosets_cache[1][0] & 0xFFFF)
	fmt.sbprintf(&bsb, "kerdock_cached_gen_1024,1024,%d,%d\n", ns_cached_gen, sink_cw & 0xFFFF)
	fmt.sbprintf(&bsb, "hdc_canon_2000,2000,%d,%d\n", ns_canon_2k, sink_hc & 0xFFFF)
	fmt.sbprintf(&bsb, "hdc_fast_comm_2000,2000,%d,%d\n", ns_fast_2k, sink_hf & 0xFFFF)
	fmt.sbprintf(&bsb, "hdc_100_perm_suite,100,%d,%d\n", ns_hdc_100, perm_canon)
	fmt.sbprintf(&bsb, "io4_full_scan_64q,64,%d,%d\n", ns_full_scan, sink_sc & 0xFFFF)
	fmt.sbprintf(&bsb, "io4_hier_cascade_64q,64,%d,%d\n", ns_hier, top1_mm)
	_ = os.write_entire_file(fmt.tprintf("%s\\BND-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bsb))

	fmt.printf("BND_A001_DONE kp=%d/%d(fail=%d,ortho=%d) perm=%d/%d/%d pos=%d/%d nuc=%d/%d lem=%d/%d rc=%d(strict=%d) top1_mm=%d inv=%d pr=%d/%d/%d/%d/%d\n",
		k_pairs, k_pairs, k_fails, k_ortho_fails, perm_old, perm_canon, perm_fast, pos_ok, pos_tot, nuc_disc, nuc_tot, lem_tot, lem_fails, rc_fails, rc_strict, top1_mm, invalid_prunes, pruned_c0, pruned_c1, pruned_c2, pruned_c3, scored_c4)
}
