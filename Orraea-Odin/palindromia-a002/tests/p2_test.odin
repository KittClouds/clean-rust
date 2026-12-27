package palindromia_a002_tests

import "core:testing"
import pal "../../palindromia/src"
import p2 "../src"

@(private)
rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	return pal.mix64(s^)
}

@(test)
v2_keyed_bijection_and_auth_vault :: proc(t: ^testing.T) {
	key := p2.Key256{0x0123_4567_89AB_CDEF, 0xFEDC_BA98_7654_3210, 0xA5A5_5A5A_1122_3344, 0x9988_7766_5544_3322}
	seed := u64(2026122601)

	// 1. Exact 1,000-tick keyed reversibility across 20 random states
	for _ in 0 ..< 20 {
		x := pal.Planes{rng_next(&seed), rng_next(&seed), rng_next(&seed), rng_next(&seed)}
		y := p2.evolve_keyed(x, key, 0, 1000)
		back := p2.reverse_keyed(y, key, 1000, 1000)
		testing.expect_value(t, back, x)
	}

	// 2. Pack/unpack round-trip over 100 random 64-bit words
	for _ in 0 ..< 100 {
		w := rng_next(&seed)
		pk := p2.pack_vault_8x8(w)
		uw, ok := p2.unpack_vault_8x8(pk)
		testing.expect(t, ok, "pack/unpack failed")
		testing.expect_value(t, uw, w)
	}

	// 3. Authenticated 8x8 Vault: 100 valid payloads pass, 100 forged valid-vault swaps refused, 100 wrong-key refused!
	for i in u32(0) ..< 100 {
		payload := u32(rng_next(&seed))
		cw := p2.encode_auth_origin(payload, key, 16)
		vr := p2.verify_auth_origin(cw, key, 16)
		testing.expect_value(t, vr.status, p2.Auth_Status.OK_AUTHENTICATED)
		testing.expect_value(t, vr.payload, payload)

		// Forged valid-vault swap: valid 8x8 vault layout, wrong tag (would pass unauthenticated vault_leak == 0!)
		forged_orig := p2.pack_vault_8x8(u64(payload ~ 1) | (u64(vr.tag_got) << 32))
		forged_cw := p2.evolve_keyed(forged_orig, key, 0, 16)
		fvr := p2.verify_auth_origin(forged_cw, key, 16)
		testing.expect_value(t, fvr.status, p2.Auth_Status.REFUSED_BAD_TAG)
		testing.expect_value(t, fvr.vault_leak, u16(0))

		// 1-bit wrong key must refuse
		bad_key := key
		bad_key[i & 3] ~= u64(1) << (i & 63)
		kvr := p2.verify_auth_origin(cw, bad_key, 16)
		testing.expect(t, kvr.status != .OK_AUTHENTICATED, "wrong key falsely accepted")
	}
}

@(test)
v2_spacetime_surgery_1bit_and_2bit_avalanches :: proc(t: ^testing.T) {
	key := p2.Key256{0x1357_9BDF_2468_ACE0, 0xCAFE_BABE_DEAD_BEEF, 0x1111_2222_3333_4444, 0x5555_6666_7777_8888}
	seed := u64(2026122602)
	horizon :: u32(16)
	trace: [horizon + 1]p2.Breadcrumb6

	// 1. 1-bit mid-flight cosmic rays across all ticks t* in 0..15 (both FEISTEL2X2 and FEISTEL2X2_KEYED)
	for trial in 0 ..< 48 {
		use_key := (trial & 1) == 1
		orig: pal.Planes
		vmask: pal.Planes
		check_mass := false
		mass: u16 = 0
		if use_key {
			orig = p2.pack_vault_8x8(rng_next(&seed))
			vmask = pal.VAULT_8X8
		} else {
			idx := u32(rng_next(&seed) % pal.ORIGIN_COUNT)
			orig, _ = pal.origin_index_to_planes(idx)
			vmask = pal.VAULT_4X4
			check_mass = true
			mass = pal.ORIGIN_MASS
		}
		clean_T := p2.evolve_with_breadcrumbs(orig, .FEISTEL2X2, use_key, key, horizon, trace[:])

		// Inject 1-bit cosmic ray at unknown tick t* and cell (r*, c*), then continue evolving to tick T!
		t_star := u32(trial % int(horizon))
		r_star := int(rng_next(&seed) & 15)
		c_star := int(rng_next(&seed) & 15)
		state_at_t := p2.evolve_keyed(orig, key, 0, t_star) if use_key else pal.evolve_planes(.FEISTEL2X2, orig, 0, t_star)
		m := pal.cell_mask(r_star, c_star)
		corrupted_t := pal.Planes{state_at_t[0] ~ m[0], state_at_t[1] ~ m[1], state_at_t[2] ~ m[2], state_at_t[3] ~ m[3]}
		y_T := p2.evolve_keyed(corrupted_t, key, u64(t_star), horizon - t_star) if use_key else pal.evolve_planes(.FEISTEL2X2, corrupted_t, u64(t_star), horizon - t_star)

		res := p2.spacetime_surgery(y_T, .FEISTEL2X2, use_key, key, horizon, trace[:], vmask, check_mass, mass)
		testing.expect_value(t, res.status, p2.Surgery_Status.REPAIRED_1BIT)
		testing.expect_value(t, res.origin, orig)
		testing.expect_value(t, res.final_clean, clean_T)
		// Fault tick is exact up to 1-bit corner-transport gauge equivalence (t* or t*+1 when 1-bit stays weight-1 for 1 step)
		testing.expectf(t, res.fault_tick >= t_star && res.fault_tick <= t_star + 1, "fault_tick=%d outside [%d,%d]", res.fault_tick, t_star, t_star + 1)
	}

	// 2. Simultaneous 2-bit mid-flight cosmic rays (covering distinct r/c, same row, AND same col!)
	for trial in 0 ..< 48 {
		orig := p2.pack_vault_8x8(rng_next(&seed))
		clean_T := p2.evolve_with_breadcrumbs(orig, .FEISTEL2X2, true, key, horizon, trace[:])
		t_star := u32(trial % int(horizon))
		r0 := int(rng_next(&seed) & 15)
		c0 := int(rng_next(&seed) & 15)
		r1, c1 := r0, c0
		switch trial % 3 {
		case 0: // distinct row & col
			r1 = (r0 + 1 + int(rng_next(&seed) % 15)) & 15
			c1 = (c0 + 1 + int(rng_next(&seed) % 15)) & 15
		case 1: // same row, distinct col
			c1 = (c0 + 1 + int(rng_next(&seed) % 15)) & 15
		case 2: // distinct row, same col
			r1 = (r0 + 1 + int(rng_next(&seed) % 15)) & 15
		}
		st := p2.evolve_keyed(orig, key, 0, t_star)
		m0 := pal.cell_mask(r0, c0)
		m1 := pal.cell_mask(r1, c1)
		corr := pal.Planes{st[0] ~ m0[0] ~ m1[0], st[1] ~ m0[1] ~ m1[1], st[2] ~ m0[2] ~ m1[2], st[3] ~ m0[3] ~ m1[3]}
		y_T := p2.evolve_keyed(corr, key, u64(t_star), horizon - t_star)

		res := p2.spacetime_surgery(y_T, .FEISTEL2X2, true, key, horizon, trace[:], pal.VAULT_8X8, false, 0)
		testing.expect_value(t, res.status, p2.Surgery_Status.REPAIRED_2BIT)
		testing.expect_value(t, res.origin, orig)
		testing.expect_value(t, res.final_clean, clean_T)
		testing.expectf(t, res.fault_tick >= t_star && res.fault_tick <= t_star + 1, "2bit fault_tick=%d outside [%d,%d]", res.fault_tick, t_star, t_star + 1)
	}
}

@(test)
v2_lightcone_retrodiction_exact_vs_v1_and_beyond_14 :: proc(t: ^testing.T) {
	seed := u64(2026122603)

	// 1. Exact agreement with frozen V1 pal_retrodict on 30 random n <= 12 erasure worlds (BBM, VAULT_8X8, horizon=4)
	for _ in 0 ..< 30 {
		orig := p2.pack_vault_8x8(rng_next(&seed))
		mass := u16(pal.popcount(orig))
		seen := pal.evolve_planes(.BBM, orig, 0, 4)
		erased: pal.Planes
		for pal.popcount(erased) < 10 {
			r := int(rng_next(&seed) & 15)
			c := int(rng_next(&seed) & 15)
			m := pal.cell_mask(r, c)
			erased = {erased[0] | m[0], erased[1] | m[1], erased[2] | m[2], erased[3] | m[3]}
		}
		v1 := pal.pal_retrodict(seen, erased, pal.VAULT_8X8, mass, .BBM, 4)
		v2 := p2.pal_retrodict_lightcone(seen, erased, pal.VAULT_8X8, mass, .BBM, 4)
		testing.expect_value(t, v2.fiber_count, u64(v1.receipt.fiber_count))
		testing.expect_value(t, v2.status, v1.receipt.status)
		if v1.receipt.fiber_count == 1 {
			testing.expect_value(t, v2.origin, v1.origin)
		}
	}

	// 2. Shatter V1's MAX_ERASED = 14 cliff: 24 erased cells across 4 disjoint 2x3 patches at horizon=2 (VAULT_4X4, FEISTEL2X2)!
	orig, _ := pal.origin_index_to_planes(u32(rng_next(&seed) % pal.ORIGIN_COUNT))
	mass := u16(pal.ORIGIN_MASS)
	seen := pal.evolve_planes(.FEISTEL2X2, orig, 0, 2)
	// Place 4 disjoint 2x3 patches outside VAULT_4X4 at (5,1), (5,9), (12,1), (12,9) = 24 erased cells (4 disjoint cones on 16x16 torus)!
	erased: pal.Planes
	origins_rc := [4][2]int{{5, 1}, {5, 9}, {12, 1}, {12, 9}}
	for o in origins_rc {
		for dr in 0 ..< 2 {
			for dc in 0 ..< 3 {
				m := pal.cell_mask(o[0] + dr, o[1] + dc)
				erased = {erased[0] | m[0], erased[1] | m[1], erased[2] | m[2], erased[3] | m[3]}
			}
		}
	}
	testing.expect_value(t, pal.popcount(erased), 24)
	v1_ref := pal.pal_retrodict(seen, erased, pal.VAULT_4X4, mass, .FEISTEL2X2, 2)
	testing.expect(t, (v1_ref.receipt.flags & pal.FLAG_NOT_ENUMERATED) != 0, "V1 should refuse > 14 erased")

	v2_res := p2.pal_retrodict_lightcone(seen, erased, pal.VAULT_4X4, mass, .FEISTEL2X2, 2)
	testing.expect_value(t, v2_res.components, 4)
	testing.expect_value(t, v2_res.max_comp_size, 6)
	testing.expect(t, v2_res.fiber_count >= 1, "true origin must survive")
	testing.expect_value(t, v2_res.status, pal.Palindromia_Status.OK_REVERSED)
	testing.expect_value(t, v2_res.origin, orig)
}

@(test)
v2_linear_bijection_and_448b_bch_codec :: proc(t: ^testing.T) {
	seed := u64(2026122604)

	// 1. Strict GF(2)-linearity + exact 1,000-tick reversibility
	for _ in 0 ..< 20 {
		x := pal.Planes{rng_next(&seed), rng_next(&seed), rng_next(&seed), rng_next(&seed)}
		y := pal.Planes{rng_next(&seed), rng_next(&seed), rng_next(&seed), rng_next(&seed)}
		xy := pal.Planes{x[0] ~ y[0], x[1] ~ y[1], x[2] ~ y[2], x[3] ~ y[3]}
		ex := p2.evolve_lin2x2(x, 0, 16)
		ey := p2.evolve_lin2x2(y, 0, 16)
		exy := p2.evolve_lin2x2(xy, 0, 16)
		testing.expect_value(t, exy, pal.Planes{ex[0] ~ ey[0], ex[1] ~ ey[1], ex[2] ~ ey[2], ex[3] ~ ey[3]})
		testing.expect_value(t, p2.reverse_lin2x2(p2.evolve_lin2x2(x, 0, 1000), 1000, 1000), x)
	}

	// 2. 448 B Evolved Extended-BCH basis exactness + bounded repair (919x smaller than V1's 402 KiB codebook!)
	basis := p2.lin_basis_build(.EXTENDED_BCH, 16)
	testing.expectf(t, basis.d_min >= 80, "expected strong evolved d_min >= 80, got %d", basis.d_min)
	for _ in 0 ..< 20 {
		msg := u32(rng_next(&seed) & 0x3FFF)
		orig := pal.linear_codeword(.EXTENDED_BCH, msg)
		cw := p2.lin_encode14(&basis, msg)
		testing.expect_value(t, cw, p2.evolve_lin2x2(orig, 0, 16))
		// Flip `basis.radius` random bits and verify 100% exact decode using ONLY the 448 B basis!
		err_mask: pal.Planes
		for pal.popcount(err_mask) < int(basis.radius) {
			m := pal.cell_mask(int(rng_next(&seed) & 15), int(rng_next(&seed) & 15))
			err_mask = {err_mask[0] | m[0], err_mask[1] | m[1], err_mask[2] | m[2], err_mask[3] | m[3]}
		}
		y := pal.Planes{cw[0] ~ err_mask[0], cw[1] ~ err_mask[1], cw[2] ~ err_mask[2], cw[3] ~ err_mask[3]}
		dec := p2.lin_decode14_bounded(&basis, y, basis.radius)
		testing.expect_value(t, dec.status, pal.Palindromia_Status.REPAIRED_WITHIN_RADIUS)
		testing.expect_value(t, dec.msg, msg)
		testing.expect_value(t, dec.origin, orig)
	}
}

@(test)
v3_grid32_scalar_parity_reversibility_and_512bit_surgery :: proc(t: ^testing.T) {
	seed := u64(2026122605)
	key := p2.Key256{0xAAAA_BBBB_CCCC_DDDD, 0x1111_2222_3333_4444, 0x9999_8888_7777_6666, 0x5555_4444_3333_2222}

	// 1. Packed 32x32 engine vs independent 32x32 scalar byte-grid reference across ALL 6 rules x 24 ticks (0 mismatches!)
	for mode in p2.Rule_Mode_V3 {
		p: p2.Planes32
		for pl in 0 ..< 4 { for st in 0 ..< 4 { p[pl][st] = rng_next(&seed) } }
		g := p2.grid32_from_planes(p)
		for tick in u64(0) ..< 24 {
			p = p2.evolve_planes32(mode, p, tick, 1)
			g = p2.scalar_step32(mode, g, int(tick & 1))
			testing.expect_value(t, p, p2.grid32_to_planes(g))
		}
		// Exact 500-tick forward + 500-tick reverse identity!
		p500 := p2.evolve_planes32(mode, p, 0, 500)
		testing.expect_value(t, p2.reverse_planes32(mode, p500, 500, 500), p)
	}

	// 2. Keyed 32x32 FEISTEL2X2 exact 256-tick reversibility
	x32: p2.Planes32
	for pl in 0 ..< 4 { for st in 0 ..< 4 { x32[pl][st] = rng_next(&seed) } }
	testing.expect_value(t, p2.reverse_keyed32(p2.evolve_keyed32(x32, key, 0, 256), key, 256, 256), x32)

	// 3. 32x32 Spacetime Fault Surgery (12 B/tick): rescue 1-bit & 2-bit mid-flight cosmic rays avalanching across 1,024 cells!
	horizon :: u32(24)
	trace: [horizon + 1]p2.Breadcrumb12_32
	for trial in 0 ..< 24 {
		orig: p2.Planes32
		for pl in 0 ..< 4 { orig[pl][0] = rng_next(&seed) } // top 8x32 vault region
		clean_T := p2.evolve32_with_breadcrumbs(orig, .FEISTEL2X2, true, key, horizon, trace[:])
		t_star := u32(trial % int(horizon))
		r0 := int(rng_next(&seed) & 31)
		c0 := int(rng_next(&seed) & 31)
		st := p2.evolve_keyed32(orig, key, 0, t_star)
		st = p2.flip_cell32(st, r0, c0)
		want := p2.Surgery_Status.REPAIRED_1BIT
		if (trial & 1) == 1 {
			r1 := (r0 + 1 + int(rng_next(&seed) % 31)) & 31
			c1 := (c0 + 1 + int(rng_next(&seed) % 31)) & 31
			st = p2.flip_cell32(st, r1, c1)
			want = .REPAIRED_2BIT
		}
		y_T := p2.evolve_keyed32(st, key, u64(t_star), horizon - t_star)
		res := p2.spacetime_surgery32(y_T, .FEISTEL2X2, true, key, horizon, trace[:], false, {})
		testing.expect_value(t, res.status, want)
		testing.expect_value(t, res.origin, orig)
		testing.expect_value(t, res.final_clean, clean_T)
	}
}

@(test)
v3_lightcone_counterfactual_patch_bit_exact :: proc(t: ^testing.T) {
	seed := u64(2026122606)
	for mode in p2.Rule_Mode_V3 {
		start: p2.Planes32
		for pl in 0 ..< 4 { for st in 0 ..< 4 { start[pl][st] = rng_next(&seed) } }
		steps :: u32(4)
		clean_end := p2.evolve_planes32(mode, start, 0, steps)
		delta := p2.cell_mask32(int(rng_next(&seed) & 31), int(rng_next(&seed) & 31))
		// Full-grid ground truth
		full_mut_end := p2.evolve_planes32(mode, p2.planes32_xor(start, delta), 0, steps)
		// Local sparse-block light-cone patch!
		pr := p2.lightcone_counterfactual_patch32(start, clean_end, delta, mode, 0, steps)
		testing.expect(t, pr.ok, "patch failed")
		testing.expect_value(t, pr.patched_end, full_mut_end)
		// Verify causal bound: actual_diff is a strict subset of final_cone, and sparse blocks << full grid!
		testing.expect_value(t, p2.popcount32(p2.planes32_andnot(pr.actual_diff, pr.final_cone)), 0)
		testing.expectf(t, pr.blocks_touched < pr.blocks_full / 4, "expected >75%% block savings at 4 ticks, got %d/%d", pr.blocks_touched, pr.blocks_full)
	}
}

@(test)
v3_self_healing_32x32_quad_bbm_computer :: proc(t: ^testing.T) {
	seed := u64(2026122607)
	// Test all 16 combinations of 4 parallel BBM reversible gates under 1-bit & 2-bit mid-flight cosmic rays!
	for mask in u32(0) ..< 16 {
		a := [4]bool{(mask & 1) != 0, (mask & 2) != 0, (mask & 4) != 0, (mask & 8) != 0}
		b := [4]bool{((mask >> 1) & 1) != 0, ((mask >> 2) & 1) != 0, ((mask >> 3) & 1) != 0, (mask & 1) != 0}
		ft := u32(1 + (mask % (p2.BBM_QUAD_TICKS - 1)))
		fcnt := 1 if (mask & 1) == 0 else 2
		r0 := int(rng_next(&seed) & 31)
		c0 := int(rng_next(&seed) & 31)
		r1 := (r0 + 3) & 31
		c1 := (c0 + 5) & 31
		res := p2.bbm_quad_run_under_cosmic_ray(a, b, ft, fcnt, {r0, r1}, {c0, c1})
		testing.expect(t, res.logic_exact, "self-healing 32x32 BBM computer failed exact 12-rail logic recovery")
		testing.expect(t, !res.raw_outputs.clean, "unhealed cosmic ray should have corrupted raw BBM outputs")
	}
}

@(test)
v3_rolling_checkpointed_8_sequential_cosmic_rays :: proc(t: ^testing.T) {
	seed := u64(2026122608)
	key := p2.Key256{0xFACE_B00C_1234_5678, 0x9ABC_DEF0_1122_3344, 0x5566_7788_99AA_BBCC, 0xDDEE_FF00_CAFE_BABE}
	start: p2.Planes32
	for pl in 0 ..< 4 { for st in 0 ..< 4 { start[pl][st] = rng_next(&seed) } }
	// 8 consecutive 16-tick windows (= 128 ticks!) with 8 sequential 1-bit & 2-bit cosmic rays (1 per window)!
	fo:  [8]u32
	fc:  [8]u8
	fr0, fc0, fr1, fc1: [8]u8
	for w in 0 ..< 8 {
		fo[w]  = u32(w * 2) % 16
		fc[w]  = 1 if (w & 1) == 0 else 2
		fr0[w] = u8(rng_next(&seed) & 31)
		fc0[w] = u8(rng_next(&seed) & 31)
		fr1[w] = u8((int(fr0[w]) + 1 + int(rng_next(&seed) % 31)) & 31)
		fc1[w] = u8((int(fc0[w]) + 1 + int(rng_next(&seed) % 31)) & 31)
	}
	rr := p2.rolling_checkpointed_run32(start, .FEISTEL2X2, true, key, 8, 16, fo[:], fc[:], fr0[:], fc0[:], fr1[:], fc1[:])
	testing.expect_value(t, rr.windows_healed, u32(8))
	testing.expect_value(t, rr.windows_failed, u32(0))
	testing.expect(t, rr.exact_end_match, "128-tick rolling self-healing final state mismatch")
	testing.expect(t, rr.exact_rewind_t0, "128-tick rolling self-healing exact rewind to t=0 failed")
	testing.expectf(t, rr.max_avalanche >= 200, "expected large 32x32 avalanche >= 200 bits, got %d", rr.max_avalanche)
}
