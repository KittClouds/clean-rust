package hepar

import "core:testing"

@(test)
test_hpr_twins_and_thresholds :: proc(t: ^testing.T) {
	for seed in u64(70000) ..< 70128 {
		u := hpr_make_world(seed, .Useless)
		s := hpr_make_world(seed, .Spring)
		testing.expect(t, u.root == s.root && u.base == s.base, "twin anatomy mismatch")
		for k in 0 ..< 20 { testing.expect(t, u.tr[k].id == s.tr[k].id, "twin prefix mismatch") }
		du := hepar_run_policy(&u, .Direct); ds := hepar_run_policy(&s, .Direct)
		cu := hepar_run_policy(&u, .Cheap);  cs := hepar_run_policy(&s, .Cheap)
		su := hepar_run_policy(&u, .Shelf);  ss := hepar_run_policy(&s, .Shelf)
		testing.expect(t, du.retained == 0 && ds.retained == 0 && cu.retained == 1 && cs.retained == 1, "retention mismatch")
		testing.expect(t, du.cost == 588 && ds.cost == 190 && cu.cost == 218 && cs.cost == 1066 && su.cost == 264 && ss.cost == 210, "twin costs mismatch")
	}
	testing.expect(t, hepar_select_insurance_tier(5, 86) == .Recycle, "lo endpoint")
	testing.expect(t, hepar_select_insurance_tier(6, 86) == .Archive_Recipe, "mid low")
	testing.expect(t, hepar_select_insurance_tier(428, 451) == .Archive_Recipe, "hi endpoint")
	testing.expect(t, hepar_select_insurance_tier(429, 451) == .Pin_Active, "hi active")
}

@(test)
test_hpr_echo_matches_cheap :: proc(t: ^testing.T) {
	for kind in Hpr_World_Kind {
		for seed in u64(62000) ..< 62016 {
			w := hpr_make_world(seed, kind)
			eo := hepar_run_policy(&w, .Echo)
			co := hepar_run_policy(&w, .Cheap)
			testing.expect(t, eo.cost - co.cost == 18 && eo.retained == co.retained, "echo-cheap delta")
		}
	}
}

@(test)
test_hpr_3way_regen_parity :: proc(t: ^testing.T) {
	orig := hepar_parity3_lut256(1, 4, 6)
	perm := [8]u8{3, 7, 0, 5, 2, 6, 1, 4}
	target := hepar_lut256_permute_pins(orig, perm)
	// State archive without gauge tag fails under frame shift!
	testing.expect(t, !hepar_lut256_equal(orig, target), "frame shifted must differ")
	// Recipe archive mapped through gauge tag matches 256/256!
	rec_lut := hepar_parity3_lut256(perm[1], perm[4], perm[6])
	testing.expect(t, hepar_lut256_equal(rec_lut, target), "recipe gauge match")
	// Experience archive (16 samples) uniquely rediscovers shifted organ!
	rng := hpr_rng_seed(0x4850_5203)
	xs: [16]u8; ys: [16]u8
	for i in 0 ..< 16 {
		x := u8(hpr_rng_u64(&rng) & 0xFF)
		xs[i] = x
		ys[i] = u8((target[x >> 6] >> (x & 63)) & 1)
	}
	found, _, _, _, nm := hepar_regen_from_exp(xs[:], ys[:])
	testing.expect(t, nm == 1 && hepar_lut256_equal(found, target), "exp rediscovery")
}
