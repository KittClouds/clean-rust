package mirrorveil_v2

import "core:testing"
import pal "../../palindromia/src"
import jn  "../../janus/src"

@(test)
test_invertible_bases_and_bridges :: proc(t: ^testing.T) {
	xs := [4]i32{5, -3, 3, -5}
	for bi in 0..<int(Mv2_Basis.COUNT) {
		b := Mv2_Basis(bi)
		y := mv2_block_fwd(b, xs)
		rx, ok := mv2_block_inv(b, y)
		testing.expect(t, ok, "basis inverse must be exact")
		testing.expect_value(t, rx, xs)
	}
	// Check PARALLAX H2_SPLIT exact inverse on even-sum vector
	p2 := par_fwd(.O6_H2_SPLIT, xs)
	r2 := par_inv_round(.O6_H2_SPLIT, p2)
	testing.expect_value(t, r2, xs)

	// Check every TRANSMUTATIO bridge is strictly bijective!
	rng := u64(0x1234_5678_9ABC_DEF0)
	orig: pal.Planes = jn.j_rand_planes(&rng)
	for mi in 0..<int(Trn_Bridge.COUNT) {
		mb := Trn_Bridge(mi)
		fwd := trn_bridge_fwd(mb, orig)
		bak := trn_bridge_inv(mb, fwd)
		testing.expect_value(t, bak, orig)
	}
}

@(test)
test_causal_audit_and_five_reactions :: proc(t: ^testing.T) {
	aud := mv2_run_causal_audit(0)
	testing.expect(t, aud.c0110_omega_sum > aud.c0100_omega_sum, "0110 must admit more clean entries")
	// Normalized against zero baseline: 0110 predicts WALSH space far better than zero (and 0100),
	// while degrading RAW space above zero baseline!
	testing.expect(t, aud.c0110_walsh_un_ae < aud.zero_walsh_un_ae, "0110 laws must beat zero in Walsh space")
	testing.expect(t, aud.c0110_walsh_un_ae < aud.c0100_walsh_un_ae, "0110 must beat 0100 in Walsh space")
	testing.expect(t, aud.c0110_raw_un_ae > aud.zero_raw_un_ae, "0110 must be worse than zero in raw space")

	epi, r1 := mv2_run_epistemogenesis(aud.origin_root)
	// W4_INSUFF_DATA diagnostic arm (index 4*3+2 = 14) must ask for data instead of growing!
	testing.expect_value(t, epi[4 * 3 + 2].asked_data_cnt, u32(MV2_SEEDS))
	testing.expect_value(t, epi[4 * 3 + 2].grew_cnt, u32(0))

	trn, r4 := mv2_run_transmutatio(r1)
	// Unbridgeable negative control (index 3+2 = 5) must have 0 false accepts!
	testing.expect_value(t, trn[3 + 2].false_accepts, u32(0))
	testing.expect(t, trn[2].solved == MV2_SEEDS, "JANUS bidir must solve all bridgeable seeds")

	spec, _, _, _, r5 := mv2_run_spectrogenesis(r4)
	testing.expect(t, spec[2].organs_periodic > spec[1].organs_periodic, "SPECTROGENESIS must target periodic keys better than scalar")
	testing.expect(t, spec[2].organs_noisy_waste < spec[1].organs_noisy_waste, "SPECTROGENESIS must waste fewer organs on white noise")
	testing.expect(t, r5 != 0, "receipt chain root must be nonzero")
}
