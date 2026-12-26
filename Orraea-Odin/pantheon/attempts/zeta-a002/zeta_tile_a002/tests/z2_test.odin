package zeta_tile_a002_tests

import "core:mem"
import "core:testing"
import z2 "../src"

@(test)
test_z07_character_all_variants_exact_parity :: proc(t: ^testing.T) {
	ct: z2.Char_Tables
	z2.char_tables_init(&ct)
	cache: [z2.CHAR_CACHE_LEN]z2.Char_FP_16
	z2.char_cache_init(&ct, &cache)

	// Exhaustive parity across [0..2048] + extreme edge u64 values!
	for n: u64 = 0; n <= 2048; n += 1 {
		v0 := z2.char_fp_v0_a001(n)
		v1 := z2.char_fp_v1_barrett_euler(n, &ct)
		v2 := z2.char_fp_v2_mont_euler(n, &ct)
		v3 := z2.char_fp_v3_barrett_lut(n, &ct)
		v4 := z2.char_fp_v4_batch4_lut(n, &ct)
		testing.expect_value(t, v1, v0)
		testing.expect_value(t, v2, v0)
		testing.expect_value(t, v3, v0)
		testing.expect_value(t, v4, v0)
		testing.expect_value(t, cache[n], v0)
	}
	edges := [?]u64{
		0, 1, 2, 3, 313, 317, 100489, 18480, 9239,
		1_000_000_007, 1_000_000_007 * 1_000_000_009,
		(u64(1) << 63) - 1, u64(1) << 63, max(u64) - 1, max(u64),
	}
	for e in edges {
		v0 := z2.char_fp_v0_a001(e)
		testing.expect_value(t, z2.char_fp_v1_barrett_euler(e, &ct), v0)
		testing.expect_value(t, z2.char_fp_v2_mont_euler(e, &ct), v0)
		testing.expect_value(t, z2.char_fp_v3_barrett_lut(e, &ct), v0)
		testing.expect_value(t, z2.char_fp_v4_batch4_lut(e, &ct), v0)
	}
	// Cached compose SWAR homomorphism check
	for a: u64 = 0; a < 60; a += 1 {
		for b: u64 = 0; b < 60; b += 1 {
			m := z2.char_fp_v5_cached_mul(a, b, &ct, &cache)
			d := z2.char_fp_v4_batch4_lut(a * b, &ct)
			testing.expect_value(t, m, d)
		}
	}
}

@(test)
test_z07_valuation_all_variants_exact_parity :: proc(t: ^testing.T) {
	vt: z2.Val_Tables
	z2.val_tables_init(&vt)

	for n: u64 = 0; n <= 4096; n += 1 {
		v0 := z2.val_vec_v0_a001(n)
		v1 := z2.val_vec_v1_barrett(n, &vt)
		v2 := z2.val_vec_v2_exact_inv(n, &vt)
		testing.expect(t, z2.val_vec_equal(v1, v0), "val v1 mismatch")
		testing.expect(t, z2.val_vec_equal(v2, v0), "val v2 exact_inv mismatch")
	}
	edges := [?]u64{
		0, 1, 2, 18480, 9239, 13188096, 1_000_000_007 * 1_000_000_009,
		u64(1) << 63, max(u64) - 58, max(u64) - 1, max(u64),
	}
	for e in edges {
		v0 := z2.val_vec_v0_a001(e)
		testing.expect(t, z2.val_vec_equal(z2.val_vec_v1_barrett(e, &vt), v0), "val edge v1")
		testing.expect(t, z2.val_vec_equal(z2.val_vec_v2_exact_inv(e, &vt), v0), "val edge v2")
	}
}

@(test)
test_z09_observer_scale_and_adversarial_refusal :: proc(t: ^testing.T) {
	ct: z2.Char_Tables
	vt: z2.Val_Tables
	ot: z2.Obs_Tables
	z2.char_tables_init(&ct)
	z2.val_tables_init(&vt)
	z2.obs_tables_init(&ot)

	// Dense [1..64] unique reconstruction across Cost_Aware, Info_Gain, Hierarchical, Adaptive_Bank
	n := 64
	origins := make([]u64, n)
	codes := make([]u8, z2.OBS_FEAT_COUNT * n)
	b_idx := make([]u32, n)
	defer delete(origins)
	defer delete(codes)
	defer delete(b_idx)
	for i := 0; i < n; i += 1 {
		origins[i] = u64(i + 1)
	}
	ws := z2.Obs_Workspace{n = n, origins = origins, feat_codes = codes, b_idx = b_idx}
	z2.obs_workspace_populate(&ws, &ct, &vt)

	for ti := 0; ti < n; ti += 1 {
		o_ig := z2.obs_run_query(&ws, &ot, &ct, &vt, ti, .Info_Gain, false, 0x100 + u64(ti))
		o_ca := z2.obs_run_query(&ws, &ot, &ct, &vt, ti, .Cost_Aware, true, 0x200 + u64(ti))
		o_hi := z2.obs_run_query(&ws, &ot, &ct, &vt, ti, .Hierarchical, true, 0x300 + u64(ti))
		o_ab := z2.obs_run_query(&ws, &ot, &ct, &vt, ti, .Adaptive_Bank, true, 0x400 + u64(ti))
		testing.expect_value(t, o_ig.remaining, u32(1))
		testing.expect_value(t, o_ca.remaining, u32(1))
		testing.expect_value(t, o_hi.remaining, u32(1))
		testing.expect_value(t, o_ab.remaining, u32(1))
		testing.expect(t, !o_ig.refused && !o_ca.refused, "must resolve dense [1..64]")
	}

	// Adversarial indistinguishable pairs: x and x * 317^2 MUST refuse!
	for i := 0; i < 32; i += 1 {
		x := u64(i + 1)
		origins[2 * i] = x
		origins[2 * i + 1] = x * 317 * 317
	}
	z2.obs_workspace_populate(&ws, &ct, &vt)
	for ti := 0; ti < 64; ti += 1 {
		o := z2.obs_run_query(&ws, &ot, &ct, &vt, ti, .Info_Gain, false, 0x999 + u64(ti))
		testing.expect_value(t, o.remaining, u32(2))
		testing.expect(t, o.refused, "indistinguishable 317^2 pair must refuse")
	}
}

@(test)
test_z10_exterior_crt3_and_coldh_tamper :: proc(t: ^testing.T) {
	crt: z2.CRT_Tables
	z2.crt_tables_init(&crt)

	// Modular blind spot for 10^9+7 is CAUGHT by 3-prime CRT!
	mb: [6][6]i128
	mb[0][0] = 1_000_000_007
	mb[1][1] = 1
	res, any_nz := z2.det_crt3_witness(mb, 2, &crt)
	testing.expect_value(t, res[0], u64(0))
	testing.expect(t, res[1] != 0 && res[2] != 0 && any_nz, "CRT3 must catch mod 1e9+7 false zero")

	// Genuine i128 overflow guard: diag(10^11 x 4)
	mov: [6][6]i128
	v11: i128 = 100_000_000_000
	mov[0][0] = v11; mov[1][1] = v11; mov[2][2] = v11; mov[3][3] = v11
	bov := z2.bareiss_det_i128(mov, 4)
	testing.expect(t, !bov.ok && bov.overflow, "diag(10^11 x 4) must trigger overflow guard")

	// Cold-H seal + verify + tamper reject
	c := z2.ColdH_Contract{
		gen_id                  = 2,
		contract_tier           = z2.COLDH_TIER_CRYSTAL,
		capability_loss_mask    = 0,
		event_count             = 100,
		model_summary_digest    = {0 = 1, 1 = 2, 2 = 3},
		proof_frontier_digest   = {0 = 4, 1 = 5, 2 = 6},
		generation_state_digest = {0 = 7, 1 = 8, 2 = 9},
		declared_menu_digest    = {0 = 10, 1 = 11, 2 = 12},
		cold_history_digest     = {0 = 13, 1 = 14, 2 = 15},
	}
	pd: [32]u8
	pd[0] = 0xAA
	env, sv := z2.coldh_seal_crystal(c, 1, pd)
	testing.expect_value(t, sv, z2.ColdH_Verdict.Ok)
	testing.expect_value(t, z2.coldh_verify_crystal(&env, 1, pd), z2.ColdH_Verdict.Ok)
	// Flip 1 byte in cold_archive_digest => Digest_Mismatch!
	env.cold_archive_digest[5] ~= 1
	testing.expect_value(t, z2.coldh_verify_crystal(&env, 1, pd), z2.ColdH_Verdict.Digest_Mismatch)
}

@(test)
test_zero_warm_allocs_z2_hot_path :: proc(t: ^testing.T) {
	ct: z2.Char_Tables
	vt: z2.Val_Tables
	z2.char_tables_init(&ct)
	z2.val_tables_init(&vt)

	track: mem.Tracking_Allocator
	mem.tracking_allocator_init(&track, context.allocator)
	defer mem.tracking_allocator_destroy(&track)
	orig := context.allocator
	context.allocator = mem.tracking_allocator(&track)
	defer {
		context.allocator = orig
	}

	u := [4]i128{1, 2, 3, 5}
	vm := [4]i128{1, 2, 3, 102}
	acc := z2.char_fp_v4_batch4_lut(1, &ct)
	for i: u64 = 1; i <= 10000; i += 1 {
		fp := z2.char_fp_v4_batch4_lut(i, &ct)
		acc = z2.char_fp_mul(acc, fp)
		_ = z2.val_vec_v2_exact_inv(i, &vt)
		if (i & 31) == 0 {
			w, _ := z2.wedge2_d4(u, vm)
			_ = z2.wedge2_vp_max_minor(w, 97)
		}
	}
	_ = acc
	testing.expect_value(t, len(track.allocation_map), 0)
	testing.expect_value(t, len(track.bad_free_array), 0)
	testing.expect_value(t, track.total_allocation_count, 0)
}
