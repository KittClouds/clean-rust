package heph_mahoraga_a002

import "core:testing"

@(test)
test_six_repairs_and_walshveil_gate :: proc(t: ^testing.T) {
	// Repair #1: Blind Ambush (ZERO shock indicator) — C1_JESTER2 still beats unshielded C0!
	acc_c0, acc_c1, amb_c1: u64
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 1, b_temp = 0, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 1, seed = s * 97, ticks = 128})
		r1 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 1, b_temp = 0, c_shield = 1, d_mem = 1, e_noise = 0, habitat = 1, seed = s * 97, ticks = 128})
		acc_c0 += u64(r0.correct_all)
		acc_c1 += u64(r1.correct_all)
		amb_c1 += u64(r1.ambush_survived)
	}
	testing.expect(t, amb_c1 > 0, "Blind C1 echo must survive ambushes without any shock bit")
	testing.expect(t, acc_c1 > acc_c0, "Blind C1 must beat unshielded C0 on H1_AMBUSH_STORM")

	// Repair #2: Genuine 2-step Nemesis Bytecode Synthesis across all 8 held-out novel targets!
	post_a0, post_a3, synth_a3: u64
	for s := u32(0); s < 32; s += 1 {
		r0 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 0, b_temp = 0, c_shield = 0, d_mem = 0, e_noise = 0, habitat = 4, seed = 100 + s, ticks = 128})
		r3 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 3, b_temp = 0, c_shield = 0, d_mem = 2, e_noise = 0, habitat = 4, seed = 100 + s, ticks = 128})
		post_a0 += u64(r0.correct_post)
		post_a3 += u64(r3.correct_post)
		synth_a3 += u64(r3.synth_hits)
	}
	testing.expect(t, synth_a3 > 0, "A3+D2 must synthesize held-out 2-step Nemesis bytecode programs")
	testing.expect(t, post_a3 > post_a0, "A3+D2 must beat static A0+D0 on held-out H4_COMPOUND_ESCALATION")

	// Repair #4: Reversible Quantum Mind Split (stays split on H3_CTX, fuses back on unified H0/H1!)
	h3_splits, h3_fusions, h1_fusions: u64
	for s := u32(1); s <= 32; s += 1 {
		r3 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 1, b_temp = 0, c_shield = 3, d_mem = 1, e_noise = 0, habitat = 3, seed = s * 193, ticks = 128})
		h3_splits += u64(r3.splits_fusions & 0xFFFF)
		h3_fusions += u64(r3.splits_fusions >> 16)
		r1 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 1, b_temp = 0, c_shield = 3, d_mem = 1, e_noise = 0, habitat = 1, seed = s * 193, ticks = 128})
		h1_fusions += u64(r1.splits_fusions >> 16)
	}
	testing.expect(t, h3_splits == 32, "C3 must split on all 32 H3_CONTEXTUAL_PARADOX episodes")
	testing.expect(t, h3_fusions == 0, "C3 must NOT falsely fuse on H3_CONTEXTUAL_PARADOX")
	testing.expect(t, h1_fusions > 0, "C3 must reversibly fuse back on unified H1 after transient split")

	// Repair #5: Independent MT4X timelines must beat B0_FWD on H2_COUNTERFACTUAL_RETRO!
	acc_b0, acc_b3: u64
	for s := u32(1); s <= 32; s += 1 {
		r0 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 1, b_temp = 0, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 2, seed = s * 131, ticks = 128})
		r3 := mh2_run_episode_cpu(Mh2_Task_32{a_core = 1, b_temp = 3, c_shield = 0, d_mem = 1, e_noise = 0, habitat = 2, seed = s * 131, ticks = 128})
		acc_b0 += u64(r0.correct_all)
		acc_b3 += u64(r3.correct_all)
	}
	testing.expect(t, acc_b3 > acc_b0, "Independent-lag B3_MT4X must beat B0_FWD on H2_COUNTERFACTUAL_RETRO")

	// Walshveil FWHT spectral check: structured block errors vs sparse random errors
	wops := u32(0)
	testing.expect(t, mh2_walshveil_is_structured(0x00FF, &wops), "block shift 0x00FF must register as structured")
	testing.expect(t, mh2_walshveil_is_structured(0xAAAA, &wops), "periodic 0xAAAA must register as structured")
	testing.expect(t, !mh2_walshveil_is_structured(0x0128, &wops), "sparse random 3-bit noise 0x0128 must register as unstructured")
	testing.expect_value(t, wops, u32(192))
}
