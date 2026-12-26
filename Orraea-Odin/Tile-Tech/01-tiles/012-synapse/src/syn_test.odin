package synapse

import "core:mem"
import "core:testing"

@(test)
test_g00_abi_and_bounds :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Synapse_Interval_16) == 16 && align_of(Synapse_Interval_16) == 16, "Interval16 ABI")
	testing.expect(t, size_of(Synapse_Receipt_64) == 64 && align_of(Synapse_Receipt_64) == 64, "Receipt64 ABI")
	testing.expect(t, size_of(Synapse_Mother_64) == 64 && align_of(Synapse_Mother_64) == 64, "Mother64 ABI")
	rb, _, nb := syn_derive_bound(1_000_000, 8, 1, 1, 0)
	testing.expect(t, rb == 128_000_000 && nb == 32, "bound 1M x 128 fits i32")
	_, sb2, nb2 := syn_derive_bound(100_000_000, 8, 2, 1000, 500)
	testing.expect(t, sb2 == 25_600_000_000_500 && nb2 == 64, "scaled bound fits i64")
}

@(test)
test_g02_g03_arith_and_tmac_parity :: proc(t: ^testing.T) {
	K :: 256
	W :: 4
	rng := syn_rng_seed(11001)
	w: [K]i8
	x: [K]i8
	wp, wn, xp_sp, xn_sp: [W]u64
	planes: [8 * W]u64
	lut2: [(K / 2) * 16]i32
	lut4: [(K / 4) * 16]i32
	for _ in 0 ..< 128 {
		for j in 0 ..< K {
			w[j] = i8(int(syn_rng_u64(&rng) % 3) - 1)
			x[j] = i8(int(syn_rng_u64(&rng) & 15) - 8)
		}
		syn_dual_encode_row(w[:], wp[:], wn[:])
		syn_encode_twos_comp_planes(x[:], 4, W, planes[:])
		syn_tmac_build_lut_g2(x[:], lut2[:])
		syn_tmac_build_lut_g4_split(x[:], lut4[:])
		ref := syn_mac_scalar_i64(w[:], x[:])
		testing.expect(t, syn_mac_dual_bp_i64(wp[:], wn[:], planes[:], 4, W) == ref, "INT4 dual BP parity")
		testing.expect(t, syn_tmac_dot_g2(wp[:], wn[:], lut2[:], K) == ref, "T-MAC g2 parity")
		testing.expect(t, syn_tmac_dot_g4_split(wp[:], wn[:], lut4[:], K) == ref, "T-MAC g4 parity")
		testing.expect(t, syn_mac_chunked_safe_i128(w[:], x[:], 4) == i128(ref), "chunked i128 INT4")

		// INT8 parity
		for j in 0 ..< K { x[j] = i8(int(syn_rng_u64(&rng) & 255) - 128) }
		syn_encode_twos_comp_planes(x[:], 8, W, planes[:])
		ref8 := syn_mac_scalar_i64(w[:], x[:])
		testing.expect(t, syn_mac_dual_bp_i64(wp[:], wn[:], planes[:], 8, W) == ref8, "INT8 dual BP parity")

		// Ternary spike parity
		for j in 0 ..< K { x[j] = i8(int(syn_rng_u64(&rng) % 3) - 1) }
		syn_dual_encode_row(x[:], xp_sp[:], xn_sp[:])
		testing.expect(t, syn_mac_ternary_spike_bp(wp[:], wn[:], xp_sp[:], xn_sp[:]) == syn_mac_scalar_i64(w[:], x[:]), "ternary spike parity")
	}
	// Adversarial worst-case -128 * -1 across K=256
	for j in 0 ..< K { w[j] = -1; x[j] = -128 }
	syn_dual_encode_row(w[:], wp[:], wn[:])
	syn_encode_twos_comp_planes(x[:], 8, W, planes[:])
	testing.expect(t, syn_mac_dual_bp_i64(wp[:], wn[:], planes[:], 8, W) == 256 * 128, "adversarial -128 x -1")
	testing.expect(t, syn_mac_chunked_safe_i128(w[:], x[:], 8) == 256 * 128, "adversarial chunked")
}

@(test)
test_g04_repr_roundtrip_and_malformed :: proc(t: ^testing.T) {
	R :: 16; C :: 100
	w: [R * C]i8
	rng := syn_rng_seed(22001)
	for i in 0 ..< R * C {
		v := syn_rng_u64(&rng) % 10
		w[i] = 0 if v < 6 else (1 if v < 8 else -1)
	}
	for repr in Synapse_Repr {
		buf, _, _, ok := syn_encode_repr(repr, R, C, w[:])
		testing.expect(t, ok, "encode ok")
		defer delete(buf)
		dr, rr, cc, dec, err := syn_decode_repr(buf)
		testing.expect(t, err == .Ok && dr == repr && rr == R && cc == C, "decode ok")
		defer delete(dec)
		for i in 0 ..< R * C { testing.expect(t, dec[i] == w[i], "roundtrip byte exact") }
	}
	// Malformed rejection: bad magic, truncated, bad CRC, overlap bitplane, bad trit >= 243
	buf_bp, _, _, _ := syn_encode_repr(.DUAL_BITPLANE, R, C, w[:])
	defer delete(buf_bp)
	_, _, _, _, e_tr := syn_decode_repr(buf_bp[:8])
	testing.expect(t, e_tr == .Truncated, "reject truncated")
	bad_m := make([]u8, len(buf_bp)); defer delete(bad_m); copy(bad_m, buf_bp); bad_m[0] ~= 0xFF
	_, _, _, _, e_mg := syn_decode_repr(bad_m)
	testing.expect(t, e_mg == .Bad_Magic, "reject bad magic")
	bad_c := make([]u8, len(buf_bp)); defer delete(bad_c); copy(bad_c, buf_bp); bad_c[len(bad_c) - 1] ~= 1
	_, _, _, _, e_cr := syn_decode_repr(bad_c)
	testing.expect(t, e_cr == .Bad_CRC, "reject bad CRC")
	// Overlapping bitplanes with recomputed CRC
	ov := make([]u8, len(buf_bp)); defer delete(ov); copy(ov, buf_bp)
	ov[SYN_WIRE_HDR_BYTES] |= 1
	ov[SYN_WIRE_HDR_BYTES + ((C + 63) / 64) * 8] |= 1
	put := syn_crc32_bytes(ov[SYN_WIRE_HDR_BYTES:])
	ov[16] = u8(put); ov[17] = u8(put >> 8); ov[18] = u8(put >> 16); ov[19] = u8(put >> 24)
	_, _, _, _, e_ov := syn_decode_repr(ov)
	testing.expect(t, e_ov == .Overlap_Bitplane, "reject overlap bitplane")

	buf_tr, _, _, _ := syn_encode_repr(.PACKED_TRIT, R, C, w[:])
	defer delete(buf_tr)
	buf_tr[SYN_WIRE_HDR_BYTES] = 250
	tc := syn_crc32_bytes(buf_tr[SYN_WIRE_HDR_BYTES:])
	buf_tr[16] = u8(tc); buf_tr[17] = u8(tc >> 8); buf_tr[18] = u8(tc >> 16); buf_tr[19] = u8(tc >> 24)
	_, _, _, _, e_tb := syn_decode_repr(buf_tr)
	testing.expect(t, e_tb == .Bad_Trit_Byte, "reject trit >= 243")
}

@(test)
test_g05_g06_g07_g08_certs_and_zero_warm_alloc :: proc(t: ^testing.T) {
	R :: 64; K :: 128; W :: 2; KK :: 8
	mat: Syn_Dual_Mat
	mat.rows = R; mat.cols = K; mat.words = W
	mat.wp = make([]u64, R * W); defer delete(mat.wp)
	mat.wn = make([]u64, R * W); defer delete(mat.wn)
	rng := syn_rng_seed(33001)
	w_row: [K]i8
	for r in 0 ..< R {
		for j in 0 ..< K { w_row[j] = i8(int(syn_rng_u64(&rng) % 3) - 1) }
		syn_dual_encode_row(w_row[:], mat.wp[r * W : (r + 1) * W], mat.wn[r * W : (r + 1) * W])
	}
	x: [K]i8
	for j in 0 ..< K { x[j] = i8(int(syn_rng_u64(&rng) & 15) - 8) }
	planes: [4 * W]u64
	mask: [W]u64
	order: [R]int
	for r in 0 ..< R { order[r] = r }
	ref_sc: [R]i64
	ref_top: [KK]SYN_Score_Idx
	act_top: [KK]SYN_Score_Idx
	scales: [R]i64
	biases: [R]i64
	for r in 0 ..< R {
		scales[r] = i64((r % 9) - 4)
		if scales[r] == 0 { scales[r] = 1 }
		biases[r] = i64((r * 7) % 31) - 15
	}
	sc_top: [KK]SYN_Score_Idx
	thetas: [R]i64
	fires: [R]bool

	// Measure zero warm allocations across certified contracts!
	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	syn_encode_twos_comp_planes(x[:], 4, W, planes[:])
	syn_build_active_mask(planes[:], 4, W, mask[:])
	syn_topk_exact_ref(&mat, planes[:], 4, KK, order[:], ref_top[:], ref_sc[:])
	st := syn_topk_row_major(&mat, planes[:], mask[:], true, 4, KK, order[:], act_top[:], ref_sc[:])
	for r in 0 ..< R { thetas[r] = ref_sc[r] } // exact ties!
	fst := syn_fire_certified(&mat, planes[:], mask[:], true, 4, thetas[:], fires[:], ref_sc[:])
	_ = syn_topk_scaled_certified(&mat, planes[:], mask[:], 4, KK, scales[:], biases[:], 2, sc_top[:])
	context.allocator = orig

	testing.expect(t, track.total_allocation_count == 0, "0 warm allocs in certified hot path")
	testing.expect(t, st.soundness_errors == 0 && fst.soundness_errors == 0 && fst.flips == 0, "soundness & exact tie FIRE")
	for i in 0 ..< KK { testing.expect(t, act_top[i] == ref_top[i], "Top-8 exact parity") }
	// Verify heterogeneous scaled Top-8 matches exact scaled sort
	sref: [KK]SYN_Score_Idx
	scnt := 0
	for r in 0 ..< R {
		y := syn_round_rshift_sym(ref_sc[r] * scales[r] + biases[r], 2)
		syn_topk_insert(sref[:], &scnt, KK, y, r)
	}
	for i in 0 ..< KK { testing.expect(t, sc_top[i] == sref[i], "scaled Top-8 exact parity") }
	// Exact integer FWHT identity check
	v0 := [16]i64{3, -7, 1, 5, -2, 4, -8, 6, 0, 2, -3, 7, -1, 4, -5, 2}
	v1 := [16]i64{-1, 6, -4, 2, 5, -3, 1, -7, 4, -2, 3, -6, 7, 0, -2, 5}
	dot0: i64 = 0
	for i in 0 ..< 16 { dot0 += v0[i] * v1[i] }
	syn_fwht_exact_i64(v0[:]); syn_fwht_exact_i64(v1[:])
	dot1: i64 = 0
	for i in 0 ..< 16 { dot1 += v0[i] * v1[i] }
	testing.expect(t, dot1 == 16 * dot0, "exact FWHT identity (HS)^T(HS) = N I")
}
