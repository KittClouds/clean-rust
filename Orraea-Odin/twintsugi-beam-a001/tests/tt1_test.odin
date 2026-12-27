package tt1_tests

import "core:testing"
import tt  "../src"
import gmn "../../gmn-a001/src"

@(test)
test_twintsugi_1b_and_beamforming :: proc(t: ^testing.T) {
	rep := new(tt.Tt_Beam_Report); defer free(rep)
	m   := new(gmn.Gmn_Mesh); defer free(m)
	tt.run_twintsugi_beam_suite(rep, m)

	// Conservation
	testing.expect_value(t, rep.max_lerr, i64(0))
	testing.expect_value(t, rep.neg_clamps, u32(0))
	testing.expect_value(t, rep.t3_cap_drifts, u64(0))

	// T1: Exact 1-byte coding & thermostat proofs
	testing.expect_value(t, rep.t1_size_1b, u32(1))
	testing.expect_value(t, rep.t1_size_arr, u32(1))
	testing.expect_value(t, rep.t1_1b_heals_48, u32(48))
	testing.expect_value(t, rep.t1_1b_glitch_false, u32(0))
	testing.expect_value(t, rep.t1_1b_real_welds_8, u32(8))
	testing.expect_value(t, rep.t1_arr_heals_128, u32(128))
	testing.expect_value(t, rep.t1_arr_det2b_448, u32(448))

	// T2: Phased-array beamforming beats single-stealth & out-of-phase with ZERO scars!
	testing.expect_value(t, rep.t2_array_inphase_sc, u64(0))
	testing.expect(t, rep.t2_single_brute_sc > 0, "Brute single-port must scar")
	testing.expect(t, rep.t2_array_inphase_pk > rep.t2_single_stealth_pk, "In-phase 3-port must beat single-port stealth peak at equal E")
	testing.expect(t, rep.t2_array_inphase_pk > rep.t2_array_outphase_pk, "In-phase delays must beat out-of-phase negative control")

	// T3: Closed-loop 1-byte TwinTsugi_1B steering + glitch/radiation immunity + failover + CAP heal
	testing.expect_value(t, rep.t3_ph0_false_switches, u32(0))
	testing.expect(t, rep.t3_ph0_bitflips_healed >= 6, "Must heal radiation flips")
	testing.expect(t, rep.t3_ph1_steer_welded && rep.t3_ph1_target_f2_pk > 0, "Must re-steer to F2")
	testing.expect_value(t, rep.t3_ph1_off_f0_pk, u32(0))
	testing.expect(t, rep.t3_ph2_cut_detected && rep.t3_ph2_failover_pk > 0 && rep.t3_ph2_healed_edges >= 2, "Must fail over & heal F2 cuts")

	// T4: 8-byte SEC-DED sheet survives 1-bit + 2-bit burst attacks + cleanly steers!
	testing.expect_value(t, rep.t4_1b_healed, u32(36))
	testing.expect_value(t, rep.t4_2b_caught, u32(24))
	testing.expect_value(t, rep.t4_nbr_mended, u32(24))
	testing.expect_value(t, rep.t4_glitch_false_welds, u32(0))
	testing.expect(t, rep.t4_real_steer_ok && rep.t4_final_beam_state == 13, "Sheet must steer cleanly to 13")
}
