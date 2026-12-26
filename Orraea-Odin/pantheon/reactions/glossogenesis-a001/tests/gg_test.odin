package glossogenesis_test

import "core:testing"
import gg "../src"

@(test)
test_codec_and_recursive_unroll_exact :: proc(t: ^testing.T) {
	// Build L_1 with binary leaky integrator F0(x,y) = (x + y) - (x >> 4)
	lang: gg.GG_Language
	p0 := gg.GG_Program{
		n = 3,
		steps = {
			{0, 0, 1, 0}, // t0 = s + a
			{8, 0, 0, 0}, // t1 = s >> 4
			{1, 11, 12, 0}, // t0 - t1
		},
	}
	code0 := gg.gg_encode(p0)
	d0, ok0 := gg.gg_decode(code0)
	testing.expect(t, ok0 && d0 == p0)

	prom0, op0 := gg.gg_promote_faculty(&lang, p0, 1, 0)
	testing.expect(t, prom0 && op0 == 9 && lang.facs[0].arity == 2 && lang.facs[0].prim_cost == 3)

	// Compose Gen-2 faculty: F1(x, y, z) = min(z, 0) + max(F0(x, y), x) [nest_depth = 2!]
	p1 := gg.GG_Program{
		n = 3,
		steps = {
			{op0, 0, 1, 0},  // t0 = F0(s, a)   (3 raw ops)
			{3, 2, 3, 0},    // t1 = min(b, 0)  (1 raw op)
			{0, 11, 12, 0},  // t0 + t1         (1 raw op -> total 5 raw ops!)
		},
	}
	raw: [gg.GG_MAX_UNROLLED]gg.GG_Raw_Op
	rl, mn, uok := gg.gg_unroll_program(&lang, p1, &raw)
	testing.expect(t, uok && rl == 5 && mn == 1)

	// Check semantic duplicate refusal!
	dup, _ := gg.gg_promote_faculty(&lang, p0, 1, 0)
	testing.expect(t, !dup)

	// Verify scalar unrolled execution matches hand math on sample inputs!
	s_out := gg.gg_eval_raw_scalar(raw[:rl], 16, 4, -3)
	// F0(16, 4) = (16+4) - (16>>4) = 20 - 1 = 19; min(-3, 0) = -3; 19 + (-3) = 16!
	testing.expect_value(t, s_out, i8(16))
}

@(test)
test_cbwa_language_crystal_and_14_donors :: proc(t: ^testing.T) {
	led: gg.GG_Donor_Ledger
	lang: gg.GG_Language; lang.gen = 2
	p0 := gg.GG_Program{n = 2, steps = {{0, 0, 1, 0}, {1, 11, 2, 0}, {}}}
	okp, _ := gg.gg_promote_faculty(&lang, p0, 1, 0)
	testing.expect(t, okp)
	cok, cb, _ := gg.gg_cbwa_seal_language(&lang, &led)
	testing.expect(t, cok && cb > 0 && led.cbwa_v2_calls == 3)

	// Verify all 12 arenas invoke live donors without crash or leak
	for ai in 0 ..< gg.GG_NUM_ARENAS {
		blks := gg.gg_build_blocks(gg.GG_Arena_Id(ai), .SEARCH, 1, &led)
		delete(blks)
	}
	testing.expect(t, led.walshveil_fwht > 0 && led.cap_frozen_ops > 0 && led.kintsugi_fano_ops > 0)
	testing.expect(t, led.palindromia_ops > 0 && led.qst_v3_steps > 0 && led.jester_v2_probes > 0)
	testing.expect(t, led.synapto_ops > 0 && led.janus_ops > 0 && led.glasswing_cusum > 0)
	testing.expect(t, led.axon_tile_ops > 0 && led.dendrite_axon_ops > 0 && led.credit_clamps > 0)
}
