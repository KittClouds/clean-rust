package main

// Palindromia V2 & V3 Comprehensive Head-to-Head Confirmation & Boundary Suite vs Frozen V1!
// Pure deterministic integer execution; emits exact JSON report for dual-run SHA-256 & Python oracle verification.
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"
import pal "../../palindromia/src"
import p2 "../src"

rng_next :: #force_inline proc "contextless" (s: ^u64) -> u64 {
	s^ += 0x9E37_79B9_7F4A_7C15
	return pal.mix64(s^)
}

main :: proc() {
	t0 := time.now()
	out_path := "C:\\orraea-odin-target\\palindromia-a002\\palindromia_a002_run1.json"
	if len(os.args) >= 2 { out_path = os.args[1] }

	sb: strings.Builder
	strings.builder_init(&sb)
	defer strings.builder_destroy(&sb)

	fmt.println("=== PALINDROMIA V2 & V3 vs FROZEN V1 CONFIRMATION SUITE ===")
	strings.write_string(&sb, "{\n")
	strings.write_string(&sb, "  \"campaign\": \"palindromia-v2v3-v01\",\n")
	strings.write_string(&sb, "  \"attempt\": \"palindromia-a002\",\n")
	fmt.sbprintf(&sb, "  \"abi\": {{ \"planes16_bytes\": %d, \"planes32_bytes\": %d, \"breadcrumb6_bytes\": %d, \"breadcrumb12_32_bytes\": %d, \"lin_basis14_bytes\": %d, \"v1_codebook_bytes\": %d }},\n",
		size_of(pal.Planes), size_of(p2.Planes32), size_of(p2.Breadcrumb6), size_of(p2.Breadcrumb12_32),
		size_of([14]pal.Planes), pal.ORIGIN_COUNT * size_of(pal.Planes))

	// ---- CRUCIBLE 1: Keyed FEISTEL2X2 + Authenticated 8x8 Vault vs V1 Unauthenticated Codeword Swaps ----
	{
		seed := u64(900101)
		key := p2.Key256{0x0123_4567_89AB_CDEF, 0xFEDC_BA98_7654_3210, 0xA5A5_5A5A_1122_3344, 0x9988_7766_5544_3322}
		v1_swap_fooled, v2_valid_ok, v2_swap_caught, v2_wrong_key_caught, v2_rev_ok := 0, 0, 0, 0, 0
		trials :: 500
		for i in 0 ..< trials {
			// V1 unauthenticated codeword swap: take valid origin 6043, replace with valid origin 7045 -> V1 accepts!
			idx2 := u32(rng_next(&seed) % pal.ORIGIN_COUNT)
			cw1, _ := pal.encode_origin(idx2, .FEISTEL2X2, 16)
			r1 := pal.pal_verify_origin(cw1, pal.VAULT_4X4, pal.ORIGIN_MASS, .FEISTEL2X2, 16)
			if r1.status == .OK_ORIGIN_VALID { v1_swap_fooled += 1 }

			// V2 keyed authenticated 8x8 vault (4.29B messages!)
			payload := u32(rng_next(&seed))
			cw2 := p2.encode_auth_origin(payload, key, 16)
			vr := p2.verify_auth_origin(cw2, key, 16)
			if vr.status == .OK_AUTHENTICATED && vr.payload == payload { v2_valid_ok += 1 }

			// Valid-vault forged swap (vault_leak == 0, wrong tag!)
			forged_o := p2.pack_vault_8x8(u64(payload ~ u32(1 + (i & 31))) | (u64(vr.tag_got) << 32))
			forged_c := p2.evolve_keyed(forged_o, key, 0, 16)
			fvr := p2.verify_auth_origin(forged_c, key, 16)
			if fvr.status == .REFUSED_BAD_TAG && fvr.vault_leak == 0 { v2_swap_caught += 1 }

			// Wrong 1-bit key
			bk := key
			bk[i & 3] ~= u64(1) << uint(i & 63)
			if p2.verify_auth_origin(cw2, bk, 16).status != .OK_AUTHENTICATED { v2_wrong_key_caught += 1 }

			// 512-tick keyed reversibility
			if p2.reverse_keyed(p2.evolve_keyed(cw2, key, 16, 512), key, 528, 512) == cw2 { v2_rev_ok += 1 }
		}
		fmt.printf("1. Keyed Auth 8x8 Vault  | V1 swaps_fooled=%d/%d | V2 valid=%d/%d swaps_caught=%d/%d wrong_key_caught=%d/%d rev512=%d/%d\n",
			v1_swap_fooled, trials, v2_valid_ok, trials, v2_swap_caught, trials, v2_wrong_key_caught, trials, v2_rev_ok, trials)
		fmt.sbprintf(&sb, "  \"c1_keyed_auth_vault\": {{ \"trials\": %d, \"v1_swaps_fooled\": %d, \"v2_valid_ok\": %d, \"v2_swaps_caught\": %d, \"v2_wrong_key_caught\": %d, \"v2_rev512_ok\": %d }},\n",
			trials, v1_swap_fooled, v2_valid_ok, v2_swap_caught, v2_wrong_key_caught, v2_rev_ok)
	}

	// ---- CRUCIBLE 2: Mid-Flight Spacetime Fault Surgery (16x16, 6 B/tick: 1-bit, 2-bit, AND honest 3-bit boundary!) ----
	{
		seed := u64(900202)
		key := p2.Key256{0x1357_9BDF_2468_ACE0, 0xCAFE_BABE_DEAD_BEEF, 0x1111_2222_3333_4444, 0x5555_6666_7777_8888}
		horizon :: u32(16)
		trace: [horizon + 1]p2.Breadcrumb6
		ok1, ok2, ok2_via_1bit, ok3, v1_fail_1bit := 0, 0, 0, 0, 0
		sum_av1, max_av1, sum_av2, max_av2: u64
		trials :: 256
		for tr in 0 ..< trials {
			orig, _ := pal.origin_index_to_planes(u32(rng_next(&seed) % pal.ORIGIN_COUNT))
			clean_T := p2.evolve_with_breadcrumbs(orig, .FEISTEL2X2, false, key, horizon, trace[:])
			t_star := u32(rng_next(&seed) % u64(horizon))
			r0 := int(rng_next(&seed) & 15)
			c0 := int(rng_next(&seed) & 15)
			st := pal.evolve_planes(.FEISTEL2X2, orig, 0, t_star)
			m0 := pal.cell_mask(r0, c0)
			y1 := pal.evolve_planes(.FEISTEL2X2, pal.Planes{st[0] ~ m0[0], st[1] ~ m0[1], st[2] ~ m0[2], st[3] ~ m0[3]}, u64(t_star), horizon - t_star)
			av1 := u64(pal.distance(y1, clean_T))
			sum_av1 += av1
			if av1 > max_av1 { max_av1 = av1 }
			// Check if V1 radius=40 fails on this mid-flight avalanche (distance > 40)
			if av1 > u64(pal.FEISTEL_T16_RADIUS) { v1_fail_1bit += 1 }
			res1 := p2.spacetime_surgery(y1, .FEISTEL2X2, false, key, horizon, trace[:], pal.VAULT_4X4, true, pal.ORIGIN_MASS)
			if res1.status == .REPAIRED_1BIT && res1.origin == orig && res1.final_clean == clean_T { ok1 += 1 }

			// Simultaneous 2-bit mid-flight cosmic ray
			r1 := (r0 + (0 if tr % 3 == 1 else 1 + int(rng_next(&seed) % 15))) & 15
			c1 := (c0 + (0 if tr % 3 == 2 else 1 + int(rng_next(&seed) % 15))) & 15
			if r1 == r0 && c1 == c0 { c1 = (c0 + 1) & 15 }
			m1 := pal.cell_mask(r1, c1)
			y2 := pal.evolve_planes(.FEISTEL2X2, pal.Planes{st[0] ~ m0[0] ~ m1[0], st[1] ~ m0[1] ~ m1[1], st[2] ~ m0[2] ~ m1[2], st[3] ~ m0[3] ~ m1[3]}, u64(t_star), horizon - t_star)
			av2 := u64(pal.distance(y2, clean_T))
			sum_av2 += av2
			if av2 > max_av2 { max_av2 = av2 }
			res2 := p2.spacetime_surgery(y2, .FEISTEL2X2, false, key, horizon, trace[:], pal.VAULT_4X4, true, pal.ORIGIN_MASS)
			if (res2.status == .REPAIRED_2BIT || res2.status == .REPAIRED_1BIT) && res2.origin == orig && res2.final_clean == clean_T {
				ok2 += 1
				if res2.status == .REPAIRED_1BIT { ok2_via_1bit += 1 }
			}

			// Honest boundary stress: simultaneous 3-bit mid-flight cosmic ray (outside 2-bit design envelope -> expected refusal!)
			r2 := (r0 + 5) & 15
			c2 := (c0 + 7) & 15
			m2 := pal.cell_mask(r2, c2)
			y3 := pal.evolve_planes(.FEISTEL2X2, pal.Planes{st[0] ~ m0[0] ~ m1[0] ~ m2[0], st[1] ~ m0[1] ~ m1[1] ~ m2[1], st[2] ~ m0[2] ~ m1[2] ~ m2[2], st[3] ~ m0[3] ~ m1[3] ~ m2[3]}, u64(t_star), horizon - t_star)
			res3 := p2.spacetime_surgery(y3, .FEISTEL2X2, false, key, horizon, trace[:], pal.VAULT_4X4, true, pal.ORIGIN_MASS)
			if res3.origin == orig && (res3.status == .REPAIRED_1BIT || res3.status == .REPAIRED_2BIT) { ok3 += 1 }
		}
		fmt.printf("2. Spacetime Surgery 16x16| 1-bit=%d/%d (mean_av=%.1f max=%d; V1>r40=%d/%d) | 2-bit=%d/%d (1bit_collapse=%d, mean_av=%.1f) | 3-bit_limit=%d/%d\n",
			ok1, trials, f64(sum_av1)/f64(trials), max_av1, v1_fail_1bit, trials, ok2, trials, ok2_via_1bit, f64(sum_av2)/f64(trials), ok3, trials)
		fmt.sbprintf(&sb, "  \"c2_spacetime_surgery_16x16\": {{ \"trials\": %d, \"repaired_1bit\": %d, \"mean_avalanche_1bit\": %.2f, \"max_avalanche_1bit\": %d, \"v1_exceeds_r40\": %d, \"repaired_2bit\": %d, \"repaired_2bit_via_1bit_collapse\": %d, \"mean_avalanche_2bit\": %.2f, \"max_avalanche_2bit\": %d, \"boundary_3bit_repaired\": %d }},\n",
			trials, ok1, f64(sum_av1)/f64(trials), max_av1, v1_fail_1bit, ok2, ok2_via_1bit, f64(sum_av2)/f64(trials), max_av2, ok3)
	}

	// ---- CRUCIBLE 3: Light-Cone Factorized Retrodiction vs V1 (exact match n<=12 + 24 erased cells > V1 MAX_ERASED=14!) ----
	{
		seed := u64(900303)
		eq_ok, beyond_v1_refused, beyond_v2_solved := 0, 0, 0
		sum_v1_cost, sum_v2_cost: u64
		for _ in 0 ..< 64 {
			orig := p2.pack_vault_8x8(rng_next(&seed))
			mass := u16(pal.popcount(orig))
			seen := pal.evolve_planes(.BBM, orig, 0, 4)
			erased: pal.Planes
			for pal.popcount(erased) < 12 {
				m := pal.cell_mask(int(rng_next(&seed) & 15), int(rng_next(&seed) & 15))
				erased = {erased[0] | m[0], erased[1] | m[1], erased[2] | m[2], erased[3] | m[3]}
			}
			v1 := pal.pal_retrodict(seen, erased, pal.VAULT_8X8, mass, .BBM, 4)
			v2 := p2.pal_retrodict_lightcone(seen, erased, pal.VAULT_8X8, mass, .BBM, 4)
			sum_v1_cost += u64(v1.receipt.eval_cost)
			sum_v2_cost += u64(v2.eval_cost)
			if v2.fiber_count == u64(v1.receipt.fiber_count) && v2.status == v1.receipt.status && (v1.receipt.fiber_count != 1 || v2.origin == v1.origin) {
				eq_ok += 1
			}
		}
		// 64 trials of 24 erased cells (4 disjoint 2x3 patches outside VAULT_4X4 at horizon=2)
		sum_24_cost: u64
		origins_rc := [4][2]int{{5, 1}, {5, 9}, {12, 1}, {12, 9}}
		erased24: pal.Planes
		for o in origins_rc {
			for dr in 0 ..< 2 {
				for dc in 0 ..< 3 {
					m := pal.cell_mask(o[0] + dr, o[1] + dc)
					erased24 = {erased24[0] | m[0], erased24[1] | m[1], erased24[2] | m[2], erased24[3] | m[3]}
				}
			}
		}
		for _ in 0 ..< 64 {
			orig, _ := pal.origin_index_to_planes(u32(rng_next(&seed) % pal.ORIGIN_COUNT))
			seen := pal.evolve_planes(.FEISTEL2X2, orig, 0, 2)
			v1 := pal.pal_retrodict(seen, erased24, pal.VAULT_4X4, pal.ORIGIN_MASS, .FEISTEL2X2, 2)
			if (v1.receipt.flags & pal.FLAG_NOT_ENUMERATED) != 0 { beyond_v1_refused += 1 }
			v2 := p2.pal_retrodict_lightcone(seen, erased24, pal.VAULT_4X4, pal.ORIGIN_MASS, .FEISTEL2X2, 2)
			sum_24_cost += u64(v2.eval_cost)
			if v2.status == .OK_REVERSED && v2.origin == orig { beyond_v2_solved += 1 }
		}
		fmt.printf("3. LightCone Retrodiction| exact_vs_v1(n=12)=%d/64 | 24-erased: V1_refused=%d/64 -> V2_solved=%d/64 (mean_cost=%.0f vs brute 2^24*2=33.5M!)\n",
			eq_ok, beyond_v1_refused, beyond_v2_solved, f64(sum_24_cost)/64.0)
		fmt.sbprintf(&sb, "  \"c3_lightcone_retrodiction\": {{ \"exact_vs_v1_n12\": %d, \"v1_n12_mean_cost\": %.1f, \"v2_n12_mean_cost\": %.1f, \"erased24_v1_refused\": %d, \"erased24_v2_solved\": %d, \"erased24_v2_mean_cost\": %.1f }},\n",
			eq_ok, f64(sum_v1_cost)/64.0, f64(sum_v2_cost)/64.0, beyond_v1_refused, beyond_v2_solved, f64(sum_24_cost)/64.0)
	}

	// ---- CRUCIBLE 4: GF(2)-Linear Bijection (LIN2X2) + 448 B Evolved BCH Codec vs V1 402 KiB Codebook ----
	{
		seed := u64(900404)
		b16 := p2.lin_basis_build(.EXTENDED_BCH, 16)
		b24 := p2.lin_basis_build(.EXTENDED_BCH, 24)
		// Check Frobenius period boundary at T = 32!
		probe := pal.cell_mask(3, 5)
		frob_32_is_id := (p2.evolve_lin2x2(probe, 0, 32) == probe)
		ok_t16, ok_t24 := 0, 0
		trials :: 128
		for _ in 0 ..< trials {
			msg := u32(rng_next(&seed) & 0x3FFF)
			orig := pal.linear_codeword(.EXTENDED_BCH, msg)
			// T=16 repair at full radius (47 bits vs V1's 40 bits!)
			cw16 := p2.lin_encode14(&b16, msg)
			em: pal.Planes
			for pal.popcount(em) < int(b16.radius) {
				m := pal.cell_mask(int(rng_next(&seed) & 15), int(rng_next(&seed) & 15))
				em = {em[0] | m[0], em[1] | m[1], em[2] | m[2], em[3] | m[3]}
			}
			d16 := p2.lin_decode14_bounded(&b16, {cw16[0] ~ em[0], cw16[1] ~ em[1], cw16[2] ~ em[2], cw16[3] ~ em[3]}, b16.radius)
			if d16.status == .REPAIRED_WITHIN_RADIUS && d16.msg == msg && d16.origin == orig { ok_t16 += 1 }

			// T=24 repair at full radius (49 bits!)
			cw24 := p2.lin_encode14(&b24, msg)
			em2: pal.Planes
			for pal.popcount(em2) < int(b24.radius) {
				m := pal.cell_mask(int(rng_next(&seed) & 15), int(rng_next(&seed) & 15))
				em2 = {em2[0] | m[0], em2[1] | m[1], em2[2] | m[2], em2[3] | m[3]}
			}
			d24 := p2.lin_decode14_bounded(&b24, {cw24[0] ~ em2[0], cw24[1] ~ em2[1], cw24[2] ~ em2[2], cw24[3] ~ em2[3]}, b24.radius)
			if d24.status == .REPAIRED_WITHIN_RADIUS && d24.msg == msg && d24.origin == orig { ok_t24 += 1 }
		}
		fmt.printf("4. LIN2X2 + 448 B BCH    | T=16 d_min=%d (r=%d) repair=%d/%d | T=24 d_min=%d (r=%d) repair=%d/%d | Frobenius_T32_id=%v\n",
			b16.d_min, b16.radius, ok_t16, trials, b24.d_min, b24.radius, ok_t24, trials, frob_32_is_id)
		fmt.sbprintf(&sb, "  \"c4_lin2x2_bch_codec\": {{ \"t16_d_min\": %d, \"t16_radius\": %d, \"t16_repaired\": %d, \"t24_d_min\": %d, \"t24_radius\": %d, \"t24_repaired\": %d, \"trials\": %d, \"frobenius_t32_identity\": %v }},\n",
			b16.d_min, b16.radius, ok_t16, b24.d_min, b24.radius, ok_t24, trials, frob_32_is_id)
	}

	// ---- CRUCIBLE 5: V3 Native 32x32 Engine (Scalar Parity + 1,000-Tick Reversibility + 512-Bit Avalanche Surgery) ----
	{
		seed := u64(900505)
		key := p2.Key256{0xAAAA_BBBB_CCCC_DDDD, 0x1111_2222_3333_4444, 0x9999_8888_7777_6666, 0x5555_4444_3333_2222}
		scalar_checks, scalar_mismatches, rev1000_ok := 0, 0, 0
		for mode in p2.Rule_Mode_V3 {
			for _ in 0 ..< 8 {
				p: p2.Planes32
				for pl in 0 ..< 4 { for st in 0 ..< 4 { p[pl][st] = rng_next(&seed) } }
				g := p2.grid32_from_planes(p)
				for tick in u64(0) ..< 16 {
					p = p2.evolve_planes32(mode, p, tick, 1)
					g = p2.scalar_step32(mode, g, int(tick & 1))
					scalar_checks += 1
					if p != p2.grid32_to_planes(g) { scalar_mismatches += 1 }
				}
				if p2.reverse_planes32(mode, p2.evolve_planes32(mode, p, 0, 1000), 1000, 1000) == p { rev1000_ok += 1 }
			}
		}
		// 32x32 12 B/tick Spacetime Surgery (128 1-bit + 128 2-bit trials over horizon = 24 ticks!)
		horizon :: u32(24)
		trace: [horizon + 1]p2.Breadcrumb12_32
		s32_1ok, s32_2ok := 0, 0
		sum_av32, max_av32: u64
		for tr in 0 ..< 128 {
			orig: p2.Planes32
			for pl in 0 ..< 4 { orig[pl][0] = rng_next(&seed) }
			clean_T := p2.evolve32_with_breadcrumbs(orig, .FEISTEL2X2, true, key, horizon, trace[:])
			t_star := u32(rng_next(&seed) % u64(horizon))
			r0 := int(rng_next(&seed) & 31); c0 := int(rng_next(&seed) & 31)
			st := p2.evolve_keyed32(orig, key, 0, t_star)
			y1 := p2.evolve_keyed32(p2.flip_cell32(st, r0, c0), key, u64(t_star), horizon - t_star)
			av := u64(p2.distance32(y1, clean_T))
			sum_av32 += av; if av > max_av32 { max_av32 = av }
			r1s := p2.spacetime_surgery32(y1, .FEISTEL2X2, true, key, horizon, trace[:])
			if r1s.status == .REPAIRED_1BIT && r1s.origin == orig && r1s.final_clean == clean_T { s32_1ok += 1 }

			r1 := (r0 + 1 + int(rng_next(&seed) % 31)) & 31
			c1 := (c0 + 1 + int(rng_next(&seed) % 31)) & 31
			y2 := p2.evolve_keyed32(p2.flip_cell32(p2.flip_cell32(st, r0, c0), r1, c1), key, u64(t_star), horizon - t_star)
			r2s := p2.spacetime_surgery32(y2, .FEISTEL2X2, true, key, horizon, trace[:])
			if r2s.status == .REPAIRED_2BIT && r2s.origin == orig && r2s.final_clean == clean_T { s32_2ok += 1 }
		}
		fmt.printf("5. V3 32x32 Engine       | scalar_mismatches=%d/%d rev1000=%d/48 | 32x32 surgery: 1-bit=%d/128 2-bit=%d/128 (mean_av=%.1f max=%d)\n",
			scalar_mismatches, scalar_checks, rev1000_ok, s32_1ok, s32_2ok, f64(sum_av32)/128.0, max_av32)
		fmt.sbprintf(&sb, "  \"c5_v3_grid32_engine\": {{ \"scalar_checks\": %d, \"scalar_mismatches\": %d, \"rev1000_ok\": %d, \"surgery32_1bit_ok\": %d, \"surgery32_2bit_ok\": %d, \"mean_avalanche_32x32\": %.2f, \"max_avalanche_32x32\": %d }},\n",
			scalar_checks, scalar_mismatches, rev1000_ok, s32_1ok, s32_2ok, f64(sum_av32)/128.0, max_av32)
	}

	// ---- CRUCIBLE 6: V3 Counterfactual Light-Cone Patching on 32x32 (Bit-Exactness & Work Savings across T=2,4,6,8) ----
	{
		seed := u64(900606)
		horizons := [4]u32{2, 4, 6, 8}
		exact_ok, total_p := 0, 0
		strings.write_string(&sb, "  \"c6_v3_lightcone_patch32\": {\n")
		for hi in 0 ..< 4 {
			h := horizons[hi]
			sum_touched, sum_full: u64
			h_ok := 0
			for mode in p2.Rule_Mode_V3 {
				for _ in 0 ..< 4 {
					start: p2.Planes32
					for pl in 0 ..< 4 { for st in 0 ..< 4 { start[pl][st] = rng_next(&seed) } }
					clean_end := p2.evolve_planes32(mode, start, 0, h)
					delta := p2.cell_mask32(int(rng_next(&seed) & 31), int(rng_next(&seed) & 31))
					truth := p2.evolve_planes32(mode, p2.planes32_xor(start, delta), 0, h)
					pr := p2.lightcone_counterfactual_patch32(start, clean_end, delta, mode, 0, h)
					total_p += 1
					if pr.ok && pr.patched_end == truth && p2.popcount32(p2.planes32_andnot(pr.actual_diff, pr.final_cone)) == 0 {
						exact_ok += 1
						h_ok += 1
					}
					sum_touched += u64(pr.blocks_touched)
					sum_full += u64(pr.blocks_full)
				}
			}
			saved_pct := 100.0 * f64(sum_full - sum_touched) / f64(sum_full)
			fmt.printf("6. V3 LightCone Patch T=%d| exact=%d/24  blocks_saved=%.2f%% (touched=%d vs full=%d)\n",
				h, h_ok, saved_pct, sum_touched/24, sum_full/24)
			comma := "," if hi < 3 else ""
			fmt.sbprintf(&sb, "    \"T%d\": {{ \"exact\": %d, \"trials\": 24, \"mean_blocks_touched\": %.2f, \"full_blocks\": %d, \"blocks_saved_pct\": %.2f }}%s\n",
				h, h_ok, f64(sum_touched)/24.0, 256 * h, saved_pct, comma)
		}
		strings.write_string(&sb, "  },\n")
	}

	// ---- CRUCIBLE 7: V3 Self-Healing Reversible BBM Computer + 128-Tick Rolling 8-Cosmic-Ray Survival ----
	{
		seed := u64(900707)
		key := p2.Key256{0xFACE_B00C_1234_5678, 0x9ABC_DEF0_1122_3344, 0x5566_7788_99AA_BBCC, 0xDDEE_FF00_CAFE_BABE}
		bbm_raw_corrupt, bbm_healed_exact := 0, 0
		bbm_trials :: 256
		for tr in 0 ..< bbm_trials {
			m := u32(tr)
			a := [4]bool{(m & 1) != 0, (m & 2) != 0, (m & 4) != 0, (m & 8) != 0}
			b := [4]bool{((m >> 4) & 1) != 0, ((m >> 5) & 1) != 0, ((m >> 6) & 1) != 0, ((m >> 7) & 1) != 0}
			ft := u32(1 + (tr % int(p2.BBM_QUAD_TICKS - 1)))
			fcnt := 1 if (tr & 1) == 0 else 2
			r0 := int(rng_next(&seed) & 31); c0 := int(rng_next(&seed) & 31)
			r1 := (r0 + 1 + int(rng_next(&seed) % 31)) & 31
			c1 := (c0 + 1 + int(rng_next(&seed) % 31)) & 31
			res := p2.bbm_quad_run_under_cosmic_ray(a, b, ft, fcnt, {r0, r1}, {c0, c1})
			if !res.raw_outputs.clean { bbm_raw_corrupt += 1 }
			if res.logic_exact { bbm_healed_exact += 1 }
		}

		// Rolling 128-tick checkpointed self-healing under 8 sequential avalanching cosmic rays x 64 runs (= 512 sequential rays!)
		roll_exact, roll_healed_rays, roll_max_av := 0, 0, 0
		roll_runs :: 64
		for _ in 0 ..< roll_runs {
			start: p2.Planes32
			for pl in 0 ..< 4 { for st in 0 ..< 4 { start[pl][st] = rng_next(&seed) } }
			fo: [8]u32; fc: [8]u8; fr0, fc0, fr1, fc1: [8]u8
			for w in 0 ..< 8 {
				fo[w]  = u32(rng_next(&seed) % 16)
				fc[w]  = 1 if (w & 1) == 0 else 2
				fr0[w] = u8(rng_next(&seed) & 31); fc0[w] = u8(rng_next(&seed) & 31)
				fr1[w] = u8((int(fr0[w]) + 1 + int(rng_next(&seed) % 31)) & 31)
				fc1[w] = u8((int(fc0[w]) + 1 + int(rng_next(&seed) % 31)) & 31)
			}
			rr := p2.rolling_checkpointed_run32(start, .FEISTEL2X2, true, key, 8, 16, fo[:], fc[:], fr0[:], fc0[:], fr1[:], fc1[:])
			if rr.exact_end_match && rr.exact_rewind_t0 && rr.windows_failed == 0 { roll_exact += 1 }
			roll_healed_rays += int(rr.windows_healed)
			if int(rr.max_avalanche) > roll_max_av { roll_max_av = int(rr.max_avalanche) }
		}
		fmt.printf("7. V3 Self-Healing BBM   | 4-gate 12-rail: raw_corrupted=%d/%d -> healed_exact=%d/%d | 128t 8-ray rolling=%d/%d (%d/512 rays, max_av=%d)\n",
			bbm_raw_corrupt, bbm_trials, bbm_healed_exact, bbm_trials, roll_exact, roll_runs, roll_healed_rays, roll_max_av)
		fmt.sbprintf(&sb, "  \"c7_v3_self_healing_bbm_and_rolling\": {{ \"bbm_trials\": %d, \"bbm_raw_corrupted\": %d, \"bbm_healed_exact\": %d, \"rolling_runs\": %d, \"rolling_exact_128t\": %d, \"rolling_rays_healed\": %d, \"rolling_rays_total\": %d, \"rolling_max_avalanche\": %d }}\n",
			bbm_trials, bbm_raw_corrupt, bbm_healed_exact, roll_runs, roll_exact, roll_healed_rays, roll_runs * 8, roll_max_av)
	}

	strings.write_string(&sb, "}\n")
	werr := os.write_entire_file(out_path, transmute([]u8)strings.to_string(sb))
	if werr != nil {
		fmt.eprintf("ERROR writing %s: %v\n", out_path, werr)
		os.exit(1)
	}
	fmt.printf("\nWrote deterministic Palindromia V2/V3 JSON -> %s (elapsed: %.3f s)\n", out_path, time.duration_seconds(time.since(t0)))
}
