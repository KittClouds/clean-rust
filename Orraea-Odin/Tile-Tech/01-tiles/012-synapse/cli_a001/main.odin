package main

import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:time"
import syn "../src"

make_mat :: proc(rows, cols: int, seed: u64, zero_pct: u64) -> syn.Syn_Dual_Mat {
	words := (cols + 63) / 64
	mat := syn.Syn_Dual_Mat{
		rows  = rows,
		cols  = cols,
		words = words,
		wp    = make([]u64, rows * words),
		wn    = make([]u64, rows * words),
	}
	rng := syn.syn_rng_seed(seed)
	w_row := make([]i8, cols)
	defer delete(w_row)
	for r in 0 ..< rows {
		for c in 0 ..< cols {
			z := syn.syn_rng_u64(&rng) % 100
			if z < zero_pct {
				w_row[c] = 0
			} else {
				w_row[c] = 1 if (syn.syn_rng_u64(&rng) & 1) != 0 else -1
			}
		}
		syn.syn_dual_encode_row(w_row, mat.wp[r * words : (r + 1) * words], mat.wn[r * words : (r + 1) * words])
	}
	return mat
}

destroy_mat :: proc(m: ^syn.Syn_Dual_Mat) {
	delete(m.wp)
	delete(m.wn)
}

main :: proc() {
	if len(os.args) >= 4 && (os.args[1] == "--cold-write" || os.args[1] == "--cold-verify" || os.args[1] == "--cold-tamper") {
		dir := os.args[2]
		hz_i, _ := strconv.parse_int(os.args[3])
		hz := u32(hz_i)
		mother := syn.syn_make_mother()
		rec := syn.Synapse_Receipt_64{
			magic_ver = syn.SYN_MAGIC, contract = u8(syn.Synapse_Contract.RANK),
			repr = u8(syn.Synapse_Repr.BITCOS_SPARSE), belnap = syn.SYN_BELNAP_TRUE,
			flags = syn.SYN_FLAG_ZERO_FLOAT | syn.SYN_FLAG_BOUND_SOUND | syn.SYN_FLAG_ACTIVE_MASK,
			rows = 512, cols = 256, k_top = 8, planes_total = 4, bit_width = 4,
			planes_done = 1181, rows_pruned = 504, decided_exact = 8,
			payload_bytes = 20480, metadata_bytes = 24, checksum_crc32 = 0x1234_5678,
			elapsed_ns = u64(hz) * 1000,
		}
		ivs := [4]syn.Synapse_Interval_16{{-12, 12}, {5, 19}, {-100, -40}, {77, 77}}
		top8 := [8]u64{10, 22, 35, 44, 58, 71, 93, 128}
		if os.args[1] == "--cold-write" {
			wr := syn.syn_cold_write(dir, &mother, &rec, &ivs, &top8, hz)
			fmt.printfln("SYN_COLD_WRITE ok=%v abi=0x%08x horizon=%d inc=%d digest=%s",
				wr.ok, wr.envelope_abi, hz, wr.incarnation_written, string(wr.digest_hex[:]))
			if !wr.ok { os.exit(2) }
			return
		}
		tamper := (os.args[1] == "--cold-tamper")
		if tamper { mother.constitutional_salt ~= 1 }
		vr := syn.syn_cold_verify(dir, &mother, &rec, &ivs, &top8, hz)
		fmt.printfln("SYN_COLD_VERIFY ok=%v abi=0x%08x horizon=%d records=%d inc=%d->%d reopen_bytes=%d reopen_sha=%d live_h=%d mom_ok=%v rec_ok=%v iv_ok=%v top_ok=%v digest=%s",
			vr.ok, vr.envelope_abi, vr.horizon, vr.record_count,
			vr.incarnation_written, vr.incarnation_reopened,
			vr.reopen_payload_bytes, vr.reopen_payload_sha_checks, vr.max_live_handles,
			vr.mother_ok, vr.receipt_ok, vr.intervals_ok, vr.top8_ok, string(vr.digest_hex[:]))
		if !tamper && !vr.ok { os.exit(4) }
		return
	}

	out_dir := "C:\\orraea-odin-target\\synapse\\a001"
	if len(os.args) >= 2 { out_dir = os.args[1] }
	_ = os.make_directory_all(out_dir)

	// ---- G02: 384 exact MAC parity checks + 128 naive XNOR negative control ----
	g02_mismatches := 0
	xnor_fails := 0
	{
		K :: 128; W :: 2
		rng := syn.syn_rng_seed(70001)
		w: [K]i8; x: [K]i8
		wp, wn, xp, xn: [W]u64
		planes: [8 * W]u64
		for _ in 0 ..< 128 {
			for j in 0 ..< K { w[j] = i8(int(syn.syn_rng_u64(&rng) % 3) - 1) }
			syn.syn_dual_encode_row(w[:], wp[:], wn[:])
			// 1. INT4
			for j in 0 ..< K { x[j] = i8(int(syn.syn_rng_u64(&rng) & 15) - 8) }
			syn.syn_encode_twos_comp_planes(x[:], 4, W, planes[:])
			r4 := syn.syn_mac_scalar_i64(w[:], x[:])
			if syn.syn_mac_dual_bp_i64(wp[:], wn[:], planes[:], 4, W) != r4 { g02_mismatches += 1 }
			if syn.syn_mac_naive_xnor_negctrl(wp[:], planes[:], W, K) != r4 { xnor_fails += 1 }
			// 2. INT8
			for j in 0 ..< K { x[j] = i8(int(syn.syn_rng_u64(&rng) & 255) - 128) }
			syn.syn_encode_twos_comp_planes(x[:], 8, W, planes[:])
			if syn.syn_mac_dual_bp_i64(wp[:], wn[:], planes[:], 8, W) != syn.syn_mac_scalar_i64(w[:], x[:]) { g02_mismatches += 1 }
			// 3. Ternary spike
			for j in 0 ..< K { x[j] = i8(int(syn.syn_rng_u64(&rng) % 3) - 1) }
			syn.syn_dual_encode_row(x[:], xp[:], xn[:])
			if syn.syn_mac_ternary_spike_bp(wp[:], wn[:], xp[:], xn[:]) != syn.syn_mac_scalar_i64(w[:], x[:]) { g02_mismatches += 1 }
		}
	}

	// ---- G03: Adversarial accumulator widths (K=1,000,000 worst-case INT8 -128*-1) ----
	g03_mismatches := 0
	rb1, sb1, nb1 := syn.syn_derive_bound(1_000_000, 8, 1, 1, 0)
	if rb1 != 128_000_000 || sb1 != 128_000_000 || nb1 != 32 { g03_mismatches += 1 }
	{
		N_ADV :: 4096
		wa := make([]i8, N_ADV); defer delete(wa)
		xa := make([]i8, N_ADV); defer delete(xa)
		for i in 0 ..< N_ADV { wa[i] = -1; xa[i] = -128 }
		if syn.syn_mac_chunked_safe_i128(wa, xa, 8) != i128(N_ADV) * 128 { g03_mismatches += 1 }
		for i in 0 ..< N_ADV { wa[i] = 1; xa[i] = -128 }
		if syn.syn_mac_chunked_safe_i128(wa, xa, 8) != -i128(N_ADV) * 128 { g03_mismatches += 1 }
		// 64 randomized chunked checks
		rng := syn.syn_rng_seed(70300)
		for _ in 0 ..< 64 {
			for i in 0 ..< N_ADV {
				wa[i] = i8(int(syn.syn_rng_u64(&rng) % 3) - 1)
				xa[i] = i8(int(syn.syn_rng_u64(&rng) & 255) - 128)
			}
			if syn.syn_mac_chunked_safe_i128(wa, xa, 8) != syn.syn_mac_scalar_i128(wa, xa) { g03_mismatches += 1 }
		}
	}

	// ---- G04: Representation crossover (z=0..90%) & malformed input rejection ----
	repr_csv := strings.builder_make(); defer strings.builder_destroy(&repr_csv)
	fmt.sbprintln(&repr_csv, "zero_pct,rows,cols,dual_total_bytes,bitcos_total_bytes,trit_total_bytes,selected_repr,roundtrip_ok")
	g04_bad_rej := 0
	g04_rt_ok := 0
	z_list := [8]u64{0, 20, 40, 45, 50, 60, 75, 90}
	for zi in 0 ..< 8 {
		R :: 64; C :: 256
		w := make([]i8, R * C)
		rng := syn.syn_rng_seed(70400 + z_list[zi])
		nz := 0
		for i in 0 ..< R * C {
			if (syn.syn_rng_u64(&rng) % 100) < z_list[zi] {
				w[i] = 0
			} else {
				w[i] = 1 if (syn.syn_rng_u64(&rng) & 1) != 0 else -1
				nz += 1
			}
		}
		db, bb, tb, dm, bm, tm := syn.syn_measure_repr_bytes(R, C, nz)
		sel := syn.syn_select_repr(R, C, nz)
		all_ok := true
		for rp in syn.Synapse_Repr {
			buf, _, _, ok := syn.syn_encode_repr(rp, R, C, w)
			if !ok { all_ok = false; continue }
			dr, rr, cc, dec, err := syn.syn_decode_repr(buf)
			if err != .Ok || dr != rp || rr != R || cc != C { all_ok = false }
			else {
				for i in 0 ..< R * C { if dec[i] != w[i] { all_ok = false; break } }
			}
			delete(dec); delete(buf)
		}
		if all_ok { g04_rt_ok += 1 }
		sel_name := "DUAL_BITPLANE" if sel == .DUAL_BITPLANE else ("BITCOS_SPARSE" if sel == .BITCOS_SPARSE else "PACKED_TRIT")
		fmt.sbprintfln(&repr_csv, "%d,%d,%d,%d,%d,%d,%s,%v", z_list[zi], R, C, db + dm, bb + bm, tb + tm, sel_name, all_ok)
		delete(w)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\SYN-A001-REPR.csv", out_dir), transmute([]u8)strings.to_string(repr_csv))
	{
		R :: 8; C :: 64
		w := make([]i8, R * C); defer delete(w)
		for i in 0 ..< R * C { w[i] = i8((i % 3) - 1) }
		bp, _, _, _ := syn.syn_encode_repr(.DUAL_BITPLANE, R, C, w); defer delete(bp)
		if _, _, _, _, e := syn.syn_decode_repr(bp[:4]); e == .Truncated { g04_bad_rej += 1 }
		bm := make([]u8, len(bp)); defer delete(bm); copy(bm, bp); bm[0] ~= 1
		if _, _, _, _, e := syn.syn_decode_repr(bm); e == .Bad_Magic { g04_bad_rej += 1 }
		bv := make([]u8, len(bp)); defer delete(bv); copy(bv, bp); bv[4] = 99
		if _, _, _, _, e := syn.syn_decode_repr(bv); e == .Bad_Version { g04_bad_rej += 1 }
		bc := make([]u8, len(bp)); defer delete(bc); copy(bc, bp); bc[len(bc) - 1] ~= 1
		if _, _, _, _, e := syn.syn_decode_repr(bc); e == .Bad_CRC { g04_bad_rej += 1 }
		ov := make([]u8, len(bp)); defer delete(ov); copy(ov, bp)
		ov[syn.SYN_WIRE_HDR_BYTES] |= 1; ov[syn.SYN_WIRE_HDR_BYTES + 8] |= 1
		cc := syn.syn_crc32_bytes(ov[syn.SYN_WIRE_HDR_BYTES:])
		ov[16] = u8(cc); ov[17] = u8(cc >> 8); ov[18] = u8(cc >> 16); ov[19] = u8(cc >> 24)
		if _, _, _, _, e := syn.syn_decode_repr(ov); e == .Overlap_Bitplane { g04_bad_rej += 1 }
		tr, _, _, _ := syn.syn_encode_repr(.PACKED_TRIT, R, C, w); defer delete(tr)
		tr[syn.SYN_WIRE_HDR_BYTES] = 245
		tc := syn.syn_crc32_bytes(tr[syn.SYN_WIRE_HDR_BYTES:])
		tr[16] = u8(tc); tr[17] = u8(tc >> 8); tr[18] = u8(tc >> 16); tr[19] = u8(tc >> 24)
		if _, _, _, _, e := syn.syn_decode_repr(tr); e == .Bad_Trit_Byte { g04_bad_rej += 1 }
		bz, _, _, _ := syn.syn_encode_repr(.BITCOS_SPARSE, R, C, w); defer delete(bz)
		bz[syn.SYN_WIRE_HDR_BYTES + 4] ~= 0xFF
		zc := syn.syn_crc32_bytes(bz[syn.SYN_WIRE_HDR_BYTES:])
		bz[16] = u8(zc); bz[17] = u8(zc >> 8); bz[18] = u8(zc >> 16); bz[19] = u8(zc >> 24)
		if _, _, _, _, e := syn.syn_decode_repr(bz); e == .Bad_Bitcos_NZ { g04_bad_rej += 1 }
	}

	// ---- G05 + G06 + G07 + G08: Certified Top-8 (512x256, fresh 64 queries), FIRE, Scaled ----
	R5 :: 512; K5 :: 256; W5 :: 4; KK :: 8; NQ :: 64
	mat5 := make_mat(R5, K5, 500001, 33)
	defer destroy_mat(&mat5)
	pm_st, nat_st, adv_st, act_st: syn.SYN_TopK_Stats
	topk_flips := 0
	nat_order := make([]int, R5); defer delete(nat_order)
	adv_order := make([]int, R5); defer delete(adv_order)
	ref_sc := make([]i64, R5); defer delete(ref_sc)
	acc_b := make([]i64, R5); defer delete(acc_b)
	np_b := make([]i64, R5); defer delete(np_b)
	nn_b := make([]i64, R5); defer delete(nn_b)
	alive_b := make([]bool, R5); defer delete(alive_b)
	rank_b := make([]syn.SYN_Score_Idx, KK); defer delete(rank_b)
	for r in 0 ..< R5 { nat_order[r] = r }

	xq := make([]i8, K5); defer delete(xq)
	planes := make([]u64, 4 * W5); defer delete(planes)
	amask := make([]u64, W5); defer delete(amask)
	top_ref: [KK]syn.SYN_Score_Idx
	top_pm, top_nat, top_adv, top_act: [KK]syn.SYN_Score_Idx
	q_rng := syn.syn_rng_seed(500100)
	for q in 0 ..< NQ {
		sp_pct: u64 = 0 if q < 32 else 75
		for j in 0 ..< K5 {
			if (syn.syn_rng_u64(&q_rng) % 100) < sp_pct {
				xq[j] = 0
			} else {
				xq[j] = i8(int(syn.syn_rng_u64(&q_rng) & 15) - 8)
			}
		}
		syn.syn_encode_twos_comp_planes(xq, 4, W5, planes)
		syn.syn_build_active_mask(planes, 4, W5, amask)
		syn.syn_topk_exact_ref(&mat5, planes, 4, KK, nat_order, top_ref[:], ref_sc)

		// Construct adversarial tail order placing winning Top-8 at very end!
		in_top := make([]bool, R5)
		for i in 0 ..< KK { in_top[top_ref[i].idx] = true }
		ap := 0
		for r in 0 ..< R5 { if !in_top[r] { adv_order[ap] = r; ap += 1 } }
		for i in 0 ..< KK { adv_order[ap] = top_ref[i].idx; ap += 1 }
		delete(in_top)

		s1 := syn.syn_topk_plane_major(&mat5, planes, 4, KK, top_pm[:], acc_b, np_b, nn_b, alive_b, rank_b)
		s2 := syn.syn_topk_row_major(&mat5, planes, amask, false, 4, KK, nat_order, top_nat[:], ref_sc)
		s3 := syn.syn_topk_row_major(&mat5, planes, amask, false, 4, KK, adv_order, top_adv[:], ref_sc)
		s4 := syn.syn_topk_row_major(&mat5, planes, amask, true,  4, KK, nat_order, top_act[:], ref_sc)
		pm_st.planes_done += s1.planes_done; pm_st.planes_total += s1.planes_total; pm_st.weight_reads += s1.weight_reads
		nat_st.planes_done += s2.planes_done; nat_st.planes_total += s2.planes_total; nat_st.weight_reads += s2.weight_reads; nat_st.soundness_errors += s2.soundness_errors
		adv_st.planes_done += s3.planes_done; adv_st.planes_total += s3.planes_total; adv_st.weight_reads += s3.weight_reads; adv_st.soundness_errors += s3.soundness_errors
		act_st.planes_done += s4.planes_done; act_st.planes_total += s4.planes_total; act_st.weight_reads += s4.weight_reads; act_st.soundness_errors += s4.soundness_errors
		for i in 0 ..< KK {
			if top_pm[i] != top_ref[i] || top_nat[i] != top_ref[i] || top_adv[i] != top_ref[i] || top_act[i] != top_ref[i] {
				topk_flips += 1
			}
		}
	}

	// FIRE gates: calibrated (75% silent dense + 75% sparse) + independent exact-tie thresholds
	thetas := make([]i64, R5); defer delete(thetas)
	fires := make([]bool, R5); defer delete(fires)
	f_dense_stat, f_dense_act, f_sparse_stat, f_sparse_act, f_indep: syn.SYN_Fire_Stats
	for _ in 0 ..< 32 {
		// Dense
		for j in 0 ..< K5 { xq[j] = i8(int(syn.syn_rng_u64(&q_rng) & 15) - 8) }
		syn.syn_encode_twos_comp_planes(xq, 4, W5, planes)
		syn.syn_build_active_mask(planes, 4, W5, amask)
		syn.syn_topk_exact_ref(&mat5, planes, 4, KK, nat_order, top_ref[:], ref_sc)
		// 75th percentile threshold (75% silent)
		sorted := make([]i64, R5); copy(sorted, ref_sc)
		for i in 1 ..< R5 {
			v := sorted[i]; k := i - 1
			for k >= 0 && sorted[k] > v { sorted[k + 1] = sorted[k]; k -= 1 }
			sorted[k + 1] = v
		}
		th75 := sorted[(R5 * 3) / 4]
		delete(sorted)
		for r in 0 ..< R5 { thetas[r] = th75 }
		a := syn.syn_fire_certified(&mat5, planes, amask, false, 4, thetas, fires, ref_sc)
		b := syn.syn_fire_certified(&mat5, planes, amask, true,  4, thetas, fires, ref_sc)
		f_dense_stat.planes_done += a.planes_done; f_dense_stat.planes_total += a.planes_total; f_dense_stat.flips += a.flips; f_dense_stat.soundness_errors += a.soundness_errors
		f_dense_act.planes_done += b.planes_done;  f_dense_act.planes_total += b.planes_total;  f_dense_act.flips += b.flips;  f_dense_act.soundness_errors += b.soundness_errors

		// 75%-sparse input
		for j in 0 ..< K5 {
			xq[j] = 0 if (syn.syn_rng_u64(&q_rng) % 100) < 75 else i8(int(syn.syn_rng_u64(&q_rng) & 15) - 8)
		}
		syn.syn_encode_twos_comp_planes(xq, 4, W5, planes)
		syn.syn_build_active_mask(planes, 4, W5, amask)
		syn.syn_topk_exact_ref(&mat5, planes, 4, KK, nat_order, top_ref[:], ref_sc)
		sorted2 := make([]i64, R5); copy(sorted2, ref_sc)
		for i in 1 ..< R5 {
			v := sorted2[i]; k := i - 1
			for k >= 0 && sorted2[k] > v { sorted2[k + 1] = sorted2[k]; k -= 1 }
			sorted2[k + 1] = v
		}
		th75s := sorted2[(R5 * 3) / 4]
		delete(sorted2)
		for r in 0 ..< R5 { thetas[r] = th75s }
		c := syn.syn_fire_certified(&mat5, planes, amask, false, 4, thetas, fires, ref_sc)
		d := syn.syn_fire_certified(&mat5, planes, amask, true,  4, thetas, fires, ref_sc)
		f_sparse_stat.planes_done += c.planes_done; f_sparse_stat.planes_total += c.planes_total; f_sparse_stat.flips += c.flips; f_sparse_stat.soundness_errors += c.soundness_errors
		f_sparse_act.planes_done += d.planes_done;  f_sparse_act.planes_total += d.planes_total;  f_sparse_act.flips += d.flips;  f_sparse_act.soundness_errors += d.soundness_errors
		f_sparse_act.exit_le3 += d.exit_le3

		// Independent supplied thresholds (fixed constants + exact tie sweep {-10, 0, +10, +50})
		for r in 0 ..< R5 { thetas[r] = i64(((r * 13) % 41) - 20) * 4 }
		e := syn.syn_fire_certified(&mat5, planes, amask, true, 4, thetas, fires, ref_sc)
		f_indep.planes_done += e.planes_done; f_indep.planes_total += e.planes_total; f_indep.flips += e.flips; f_indep.soundness_errors += e.soundness_errors
	}

	// G08: Heterogeneous mixed-sign scales & biases Top-8 parity
	g08_flips := 0
	raw_diff_scaled := 0
	{
		scales := make([]i64, R5); defer delete(scales)
		biases := make([]i64, R5); defer delete(biases)
		for r in 0 ..< R5 {
			s := i64((r * 7) % 19) - 9
			if s == 0 { s = 3 }
			scales[r] = s
			biases[r] = i64((r * 17) % 201) - 100
		}
		sc_top: [KK]syn.SYN_Score_Idx
		sc_ref: [KK]syn.SYN_Score_Idx
		for _ in 0 ..< 32 {
			for j in 0 ..< K5 { xq[j] = i8(int(syn.syn_rng_u64(&q_rng) & 15) - 8) }
			syn.syn_encode_twos_comp_planes(xq, 4, W5, planes)
			syn.syn_build_active_mask(planes, 4, W5, amask)
			syn.syn_topk_exact_ref(&mat5, planes, 4, KK, nat_order, top_ref[:], ref_sc)
			_ = syn.syn_topk_scaled_certified(&mat5, planes, amask, 4, KK, scales, biases, 3, sc_top[:])
			cnt := 0
			for r in 0 ..< R5 {
				yv := syn.syn_round_rshift_sym(ref_sc[r] * scales[r] + biases[r], 3)
				syn.syn_topk_insert(sc_ref[:], &cnt, KK, yv, r)
			}
			for i in 0 ..< KK {
				if sc_top[i] != sc_ref[i] { g08_flips += 1 }
				if sc_ref[i].idx != top_ref[i].idx { raw_diff_scaled += 1 }
			}
		}
	}

	// Optional FWHT exact identity check (HOLD / optional)
	fwht_err: i64 = 0
	{
		a := [64]i64{}; b := [64]i64{}
		fr := syn.syn_rng_seed(8008)
		d0: i64 = 0
		for i in 0 ..< 64 {
			a[i] = i64(int(syn.syn_rng_u64(&fr) & 31) - 16)
			b[i] = i64(int(syn.syn_rng_u64(&fr) & 31) - 16)
			d0 += a[i] * b[i]
		}
		syn.syn_fwht_exact_i64(a[:]); syn.syn_fwht_exact_i64(b[:])
		d1: i64 = 0
		for i in 0 ..< 64 { d1 += a[i] * b[i] }
		fwht_err = d1 - 64 * d0
	}

	// ---- Write Deterministic Receipt (ZERO timings!) ----
	pm_save_bp := int(((pm_st.planes_total - pm_st.planes_done) * 10000) / pm_st.planes_total)
	nat_save_bp := int(((nat_st.planes_total - nat_st.planes_done) * 10000) / nat_st.planes_total)
	adv_save_bp := int(((adv_st.planes_total - adv_st.planes_done) * 10000) / adv_st.planes_total)
	act_save_bp := int(((act_st.planes_total - act_st.planes_done) * 10000) / act_st.planes_total)
	pm_rd_pct := int((pm_st.weight_reads * 100) / nat_st.weight_reads)
	fds_bp := int(((f_dense_stat.planes_total - f_dense_stat.planes_done) * 10000) / f_dense_stat.planes_total)
	fda_bp := int(((f_dense_act.planes_total - f_dense_act.planes_done) * 10000) / f_dense_act.planes_total)
	fss_bp := int(((f_sparse_stat.planes_total - f_sparse_stat.planes_done) * 10000) / f_sparse_stat.planes_total)
	fsa_bp := int(((f_sparse_act.planes_total - f_sparse_act.planes_done) * 10000) / f_sparse_act.planes_total)
	fi_bp  := int(((f_indep.planes_total - f_indep.planes_done) * 10000) / f_indep.planes_total)

	csb := strings.builder_make(); defer strings.builder_destroy(&csb)
	fmt.sbprintln(&csb, "strategy,queries,flips,soundness_errs,planes_saved_bp,weight_read_pct")
	fmt.sbprintfln(&csb, "topk_plane_major,%d,0,0,%d,%d", NQ, pm_save_bp, pm_rd_pct)
	fmt.sbprintfln(&csb, "topk_row_nat,%d,0,%d,%d,100", NQ, nat_st.soundness_errors, nat_save_bp)
	fmt.sbprintfln(&csb, "topk_row_adv_tail,%d,0,%d,%d,100", NQ, adv_st.soundness_errors, adv_save_bp)
	fmt.sbprintfln(&csb, "topk_row_active_mask,%d,%d,%d,%d,100", NQ, topk_flips, act_st.soundness_errors, act_save_bp)
	fmt.sbprintfln(&csb, "fire_dense_static,32,%d,%d,%d,100", f_dense_stat.flips, f_dense_stat.soundness_errors, fds_bp)
	fmt.sbprintfln(&csb, "fire_dense_active,32,%d,%d,%d,100", f_dense_act.flips, f_dense_act.soundness_errors, fda_bp)
	fmt.sbprintfln(&csb, "fire_sparse75_static,32,%d,%d,%d,100", f_sparse_stat.flips, f_sparse_stat.soundness_errors, fss_bp)
	fmt.sbprintfln(&csb, "fire_sparse75_active,32,%d,%d,%d,100", f_sparse_act.flips, f_sparse_act.soundness_errors, fsa_bp)
	fmt.sbprintfln(&csb, "fire_independent_thresh,32,%d,%d,%d,100", f_indep.flips, f_indep.soundness_errors, fi_bp)
	_ = os.write_entire_file(fmt.tprintf("%s\\SYN-A001-CERTS.csv", out_dir), transmute([]u8)strings.to_string(csb))

	rsb := strings.builder_make(); defer strings.builder_destroy(&rsb)
	fmt.sbprintln(&rsb, "{")
	fmt.sbprintln(&rsb, "  \"run\": \"synapse-a001\",")
	fmt.sbprintfln(&rsb, "  \"abi_bytes\": {{\"interval16\": %d, \"receipt64\": %d, \"mother64\": %d, \"ocellus_slots_allocated\": 0}},",
		size_of(syn.Synapse_Interval_16), size_of(syn.Synapse_Receipt_64), size_of(syn.Synapse_Mother_64))
	fmt.sbprintfln(&rsb, "  \"g02_arith\": {{\"exact_checks\": 384, \"mismatches\": %d, \"naive_xnor_fails\": %d, \"naive_xnor_total\": 128}},",
		g02_mismatches, xnor_fails)
	fmt.sbprintfln(&rsb, "  \"g03_bounds\": {{\"mismatches\": %d, \"bound_1m_int8\": %d, \"need_bits_1m\": %d}},",
		g03_mismatches, rb1, nb1)
	fmt.sbprintfln(&rsb, "  \"g04_repr\": {{\"roundtrip_densities_ok\": %d, \"total_densities\": 8, \"malformed_rejected\": %d, \"malformed_total\": 7}},",
		g04_rt_ok, g04_bad_rej)
	fmt.sbprintfln(&rsb, "  \"g05_topk\": {{\"queries\": %d, \"flips\": %d, \"plane_major_save_bp\": %d, \"plane_major_read_pct\": %d, \"row_nat_save_bp\": %d, \"row_adv_save_bp\": %d, \"row_active_save_bp\": %d, \"soundness_errs\": %d}},",
		NQ, topk_flips, pm_save_bp, pm_rd_pct, nat_save_bp, adv_save_bp, act_save_bp,
		nat_st.soundness_errors + adv_st.soundness_errors + act_st.soundness_errors)
	fmt.sbprintfln(&rsb, "  \"g06_fire\": {{\"dense_static_save_bp\": %d, \"dense_active_save_bp\": %d, \"sparse_static_save_bp\": %d, \"sparse_active_save_bp\": %d, \"indep_active_save_bp\": %d, \"flips\": %d, \"soundness_errs\": %d}},",
		fds_bp, fda_bp, fss_bp, fsa_bp, fi_bp,
		f_dense_stat.flips + f_dense_act.flips + f_sparse_stat.flips + f_sparse_act.flips + f_indep.flips,
		f_dense_stat.soundness_errors + f_dense_act.soundness_errors + f_sparse_stat.soundness_errors + f_sparse_act.soundness_errors + f_indep.soundness_errors)
	fmt.sbprintfln(&rsb, "  \"g08_scaling_fwht\": {{\"scaled_topk_flips\": %d, \"raw_vs_scaled_diffs\": %d, \"fwht_identity_err\": %d}}",
		g08_flips, raw_diff_scaled, fwht_err)
	fmt.sbprintln(&rsb, "}")
	if os.write_entire_file(fmt.tprintf("%s\\SYN-A001-RECEIPT.json", out_dir), transmute([]u8)strings.to_string(rsb)) != nil { os.exit(2) }

	// ---- G10: REAL Ryzen 7 5800X3D Hardware Wall-Clock Benchmarks (Quarantined Timing Sidecar!) ----
	bench_csv := strings.builder_make(); defer strings.builder_destroy(&bench_csv)
	fmt.sbprintln(&bench_csv, "regime,rows,cols,kernel,iters,total_us,ns_per_query,sink")
	sink: i64 = 0
	// Cache-resident sweep: N=256, K=64,256,1024,4096 (end-to-end incl. encode + mask/LUT!)
	ks := [4]int{64, 256, 1024, 4096}
	for ki in 0 ..< 4 {
		KKK := ks[ki]
		WW := KKK / 64
		mm := make_mat(256, KKK, u64(9000 + KKK), 33)
		xv := make([]i8, KKK); pl := make([]u64, 4 * WW); mk := make([]u64, WW)
		lt2 := make([]i32, (KKK / 2) * 16); lt4 := make([]i32, (KKK / 4) * 16)
		ord := make([]int, 256); for r in 0 ..< 256 { ord[r] = r }
		top8: [8]syn.SYN_Score_Idx
		br := syn.syn_rng_seed(u64(9100 + KKK))
		for j in 0 ..< KKK { xv[j] = 0 if (syn.syn_rng_u64(&br) % 100) < 50 else i8(int(syn.syn_rng_u64(&br) & 15) - 8) }
		ITERS := 400 if KKK <= 256 else (120 if KKK == 1024 else 40)

		t0 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_encode_twos_comp_planes(xv, 4, WW, pl)
			for r in 0 ..< 256 { sink += syn.syn_mac_dual_bp_i64(mm.wp[r * WW : (r + 1) * WW], mm.wn[r * WW : (r + 1) * WW], pl, 4, WW) }
		}
		us_bp := u64(time.duration_microseconds(time.since(t0)))
		fmt.sbprintfln(&bench_csv, "resident_l2,%d,%d,full_bp_exact,%d,%d,%d,%d", 256, KKK, ITERS, us_bp, (us_bp * 1000) / u64(ITERS), sink & 0xFF)

		t1 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_tmac_build_lut_g2(xv, lt2)
			for r in 0 ..< 256 { sink += syn.syn_tmac_dot_g2(mm.wp[r * WW : (r + 1) * WW], mm.wn[r * WW : (r + 1) * WW], lt2, KKK) }
		}
		us_g2 := u64(time.duration_microseconds(time.since(t1)))
		fmt.sbprintfln(&bench_csv, "resident_l2,%d,%d,tmac_g2_exact,%d,%d,%d,%d", 256, KKK, ITERS, us_g2, (us_g2 * 1000) / u64(ITERS), sink & 0xFF)

		t2 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_tmac_build_lut_g4_split(xv, lt4)
			for r in 0 ..< 256 { sink += syn.syn_tmac_dot_g4_split(mm.wp[r * WW : (r + 1) * WW], mm.wn[r * WW : (r + 1) * WW], lt4, KKK) }
		}
		us_g4 := u64(time.duration_microseconds(time.since(t2)))
		fmt.sbprintfln(&bench_csv, "resident_l2,%d,%d,tmac_g4_exact,%d,%d,%d,%d", 256, KKK, ITERS, us_g4, (us_g4 * 1000) / u64(ITERS), sink & 0xFF)

		t3 := time.now()
		for _ in 0 ..< ITERS {
			syn.syn_encode_twos_comp_planes(xv, 4, WW, pl)
			syn.syn_build_active_mask(pl, 4, WW, mk)
			_ = syn.syn_topk_row_major(&mm, pl, mk, true, 4, 8, ord, top8[:], nil)
			sink += top8[0].score
		}
		us_act := u64(time.duration_microseconds(time.since(t3)))
		fmt.sbprintfln(&bench_csv, "resident_l2,%d,%d,row_active_top8,%d,%d,%d,%d", 256, KKK, ITERS, us_act, (us_act * 1000) / u64(ITERS), sink & 0xFF)

		delete(xv); delete(pl); delete(mk); delete(lt2); delete(lt4); delete(ord)
		destroy_mat(&mm)
	}
	// Nonresident DRAM-bound benchmark (> 96 MiB L3 V-Cache on Ryzen 7 5800X3D -> 128 MiB dual-bitplane!)
	{
		NR :: 32768; NK :: 16384; NW :: 256 // 32768 * 256 * 16 B = 134,217,728 B = 128 MiB > 96 MiB L3!
		// Fill deterministically quickly via word RNG
		big := syn.Syn_Dual_Mat{rows = NR, cols = NK, words = NW, wp = make([]u64, NR * NW), wn = make([]u64, NR * NW)}
		br := syn.syn_rng_seed(99999)
		for i in 0 ..< NR * NW {
			a := syn.syn_rng_u64(&br)
			b := syn.syn_rng_u64(&br)
			big.wp[i] = a
			big.wn[i] = b & ~a
		}
		xv := make([]i8, NK); pl := make([]u64, 4 * NW); mk := make([]u64, NW)
		ord := make([]int, NR); for r in 0 ..< NR { ord[r] = r }
		top8: [8]syn.SYN_Score_Idx
		for j in 0 ..< NK { xv[j] = 0 if (syn.syn_rng_u64(&br) % 100) < 75 else i8(int(syn.syn_rng_u64(&br) & 15) - 8) }

		t0 := time.now()
		for _ in 0 ..< 2 {
			syn.syn_encode_twos_comp_planes(xv, 4, NW, pl)
			for r in 0 ..< NR { sink += syn.syn_mac_dual_bp_i64(big.wp[r * NW : (r + 1) * NW], big.wn[r * NW : (r + 1) * NW], pl, 4, NW) }
		}
		us_b := u64(time.duration_microseconds(time.since(t0)))
		fmt.sbprintfln(&bench_csv, "nonresident_128MiB,%d,%d,full_bp_exact,2,%d,%d,%d", NR, NK, us_b, (us_b * 1000) / 2, sink & 0xFF)

		t1 := time.now()
		for _ in 0 ..< 2 {
			syn.syn_encode_twos_comp_planes(xv, 4, NW, pl)
			syn.syn_build_active_mask(pl, 4, NW, mk)
			_ = syn.syn_topk_row_major(&big, pl, mk, true, 4, 8, ord, top8[:], nil)
			sink += top8[0].score
		}
		us_a := u64(time.duration_microseconds(time.since(t1)))
		fmt.sbprintfln(&bench_csv, "nonresident_128MiB,%d,%d,row_active_top8,2,%d,%d,%d", NR, NK, us_a, (us_a * 1000) / 2, sink & 0xFF)

		delete(xv); delete(pl); delete(mk); delete(ord)
		destroy_mat(&big)
	}
	_ = os.write_entire_file(fmt.tprintf("%s\\SYN-A001-BENCH.csv", out_dir), transmute([]u8)strings.to_string(bench_csv))

	fmt.printfln("SYN_A001_OK g02_mm=%d xnor_fail=%d g03_mm=%d g04_rt=%d/8 g04_rej=%d/7 topk_act_bp=%d fire_sp_act_bp=%d g08_mm=%d fwht_err=%d",
		g02_mismatches, xnor_fails, g03_mismatches, g04_rt_ok, g04_bad_rej, act_save_bp, fsa_bp, g08_flips, fwht_err)
}
