package msig_tests

import "core:testing"
import ms "../src"

@(test)
test_exact_energy_conservation_and_controls :: proc(t: ^testing.T) {
	rep := new(ms.Msig_Report); defer free(rep)
	rep^ = ms.run_mycelium_signal_a001()

	testing.expect_value(t, rep.max_lerr, i64(0))
	testing.expect_value(t, rep.neg_clamps, u32(0))
	testing.expect_value(t, rep.n_s1, 315)
	testing.expect_value(t, rep.n_s2, 23)
	testing.expect_value(t, rep.n_s3, 20)
	testing.expect_value(t, rep.n_s4, 24)
	testing.expect_value(t, rep.n_s5a, 64)
	testing.expect_value(t, rep.n_s5b, 12)
	testing.expect_value(t, rep.n_s5c, 6)

	// Negative control: frozen cold K=4 at d=16, s_u=4, A=128 must be DEADZONE
	found_cold_dead := false
	for i := 0; i < rep.n_s1; i += 1 {
		r := rep.s1[i]
		if r.sub == 0 && r.d == 16 && r.s_u == 4 && r.amp == 128 {
			found_cold_dead = (r.regime == .DEADZONE && r.e_rx == 0)
		}
	}
	testing.expect(t, found_cold_dead, "Cold K=4 d=16 s_u=4 A=128 must be DEADZONE")

	// Silent-rest fairness: every warm S4 pass must start after rest_ok == true
	for i := 0; i < rep.n_s4; i += 1 {
		if rep.s4[i].warm {
			testing.expect(t, rep.s4[i].rest_ok, "Warm S4 pass must satisfy silent rest wave_sum==0")
		}
	}
	// Matched-u_max stealth slice (cap_252 == true) must never exceed peak_u 252
	for i := 0; i < rep.n_s2; i += 1 {
		r := rep.s2[i]
		if r.cap_252 {
			testing.expect(t, r.peak_u <= 252, "Cap-252 stealth waveform must never exceed 252")
			testing.expect_value(t, r.d_meas, u64(0))
		}
	}
}
