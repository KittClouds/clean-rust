package heph_mahoraga

import "core:testing"

@(test)
test_mahoraga_mechanism_separation :: proc(t: ^testing.T) {
	// 1. H1_AMBUSH_STORM: C1_JESTER_ECHO_V2 must survive ambushes & beat unshielded C0
	acc_c0: u64 = 0
	acc_c1: u64 = 0
	amb_c1: u64 = 0
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 1, seed = s * 97, ticks = 128})
		r1 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 1, d_mem = 1, e_noise = 0, habitat = 1, seed = s * 97, ticks = 128})
		acc_c0 += u64(r0.correct_all)
		acc_c1 += u64(r1.correct_all)
		amb_c1 += u64(r1.ambush_survived)
	}
	testing.expect(t, amb_c1 > 0, "C1 must survive ambush shocks")
	testing.expect(t, acc_c1 > acc_c0, "C1 Jester Echo V2 must outperform unshielded C0 on H1_AMBUSH_STORM")

	// 2. H2_COUNTERFACTUAL_RETRO: B1_JANUS_REWIND_MITM must beat B0_FORWARD_ONLY
	acc_b0: u64 = 0
	acc_b1: u64 = 0
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 2, seed = s * 131, ticks = 128})
		r1 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 1, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 2, seed = s * 131, ticks = 128})
		acc_b0 += u64(r0.correct_all)
		acc_b1 += u64(r1.correct_all)
	}
	testing.expect(t, acc_b1 > acc_b0, "B1 JANUS rewind must outperform forward-only B0 on delayed H2_COUNTERFACTUAL_RETRO")

	// 3. H3_CONTEXTUAL_PARADOX: C3_QUANTUM_MIND_CTX must split & crush C0
	acc_q0: u64 = 0
	acc_q3: u64 = 0
	splits_q3: u64 = 0
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 3, seed = s * 193, ticks = 128})
		r3 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 3, d_mem = 1, e_noise = 0, habitat = 3, seed = s * 193, ticks = 128})
		acc_q0 += u64(r0.correct_all)
		acc_q3 += u64(r3.correct_all)
		splits_q3 += u64(r3.ctx_splits)
	}
	testing.expect(t, splits_q3 == 32, "C3 Quantum Mind must detect contextual obstruction on all 32 seeds")
	testing.expect(t, acc_q3 > acc_q0, "C3 Quantum Mind must beat unsplit C0 on H3_CONTEXTUAL_PARADOX")

	// 4. H4_COMPOUND_ESCALATION: A3+D2 (CW+Nemesis+Morphogen) must beat A0+D0 (Static Copy)
	post_a0: u64 = 0
	post_a3: u64 = 0
	cross_a3: u64 = 0
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh_run_episode_cpu(Mh_Task_32{a_core = 0, b_temp = 0, c_shield = 0, d_mem = 0, e_noise = 0, habitat = 4, seed = s * 257, ticks = 128})
		r3 := mh_run_episode_cpu(Mh_Task_32{a_core = 3, b_temp = 0, c_shield = 0, d_mem = 2, e_noise = 0, habitat = 4, seed = s * 257, ticks = 128})
		post_a0 += u64(r0.correct_post)
		post_a3 += u64(r3.correct_post)
		cross_a3 += u64(r3.cross_hits)
	}
	testing.expect(t, cross_a3 > 0, "A3+D2 must activate Morphogen crossover / Nemesis synthesis on H4")
	testing.expect(t, post_a3 > post_a0, "A3+D2 must beat static A0+D0 on H4_COMPOUND_ESCALATION post-escalation")

	// 5. H5_PURE_NOISE_TRAP: C2_LIQUITSUGI_VISC must thrash far less than C0_NO_SHIELD
	sw_c0: u64 = 0
	sw_c2: u64 = 0
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 5, seed = s * 313, ticks = 128})
		r2 := mh_run_episode_cpu(Mh_Task_32{a_core = 1, b_temp = 0, c_shield = 2, d_mem = 1, e_noise = 0, habitat = 5, seed = s * 313, ticks = 128})
		sw_c0 += u64(r0.switches)
		sw_c2 += u64(r2.switches)
	}
	testing.expect(t, sw_c2 < sw_c0, "C2 Liquitsugi viscosity must cut false switches on H5_PURE_NOISE_TRAP")
}
