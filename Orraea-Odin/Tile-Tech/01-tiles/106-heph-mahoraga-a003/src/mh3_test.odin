package heph_mahoraga_a003

import "core:testing"

@(test)
test_four_theoretical_laws :: proc(t: ^testing.T) {
	// L1 Two-Speed Lazy Walshveil must beat naive serial C4 on H1_AMBUSH & H3_CTX
	h1_0, h1_1, h3_0, h3_1: u64
	for s := u32(1); s <= 32; s += 1 {
		h1_0 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 0, core_id = 0, noise_id = 0, habitat = 1, seed = s * 97, ticks = 128}).correct_all)
		h1_1 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 1, core_id = 0, noise_id = 0, habitat = 1, seed = s * 97, ticks = 128}).correct_all)
		h3_0 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 0, core_id = 0, noise_id = 0, habitat = 3, seed = s * 97, ticks = 128}).correct_all)
		h3_1 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 1, core_id = 0, noise_id = 0, habitat = 3, seed = s * 97, ticks = 128}).correct_all)
	}
	testing.expect(t, h1_1 > h1_0, "L1 two-speed must beat naive serial C4 on H1")
	testing.expect(t, h3_1 > h3_0, "L1 two-speed must beat naive serial C4 on H3")

	// L3 Event-Triggered Variable-Lag Shadow Forking must beat binary {0,4} on H6_VARIABLE_LAG_SHIFT
	h6_0, h6_1, forks: u64
	for s := u32(1); s <= 32; s += 1 {
		h6_0 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 1, core_id = 0, noise_id = 0, habitat = 6, seed = s * 131, ticks = 128}).correct_all)
		r1 := mh3_run_episode_cpu(Mh3_Task_32{law_mask = 5, core_id = 0, noise_id = 0, habitat = 6, seed = s * 131, ticks = 128})
		h6_1 += u64(r1.correct_all)
		forks += u64(r1.fork_events)
	}
	testing.expect(t, forks > 0, "L3 must trigger shadow forks on H6")
	testing.expect(t, h6_1 > h6_0, "L3 variable-lag shadow forking must beat binary {0,4} on H6")

	// L4 Obstruction-Driven Quotient Refinement must crush fixed ctx3 on H7_HIDDEN_PARITY_SPLIT
	h7_0, h7_1: u64
	for s := u32(1); s <= 32; s += 1 {
		h7_0 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 1, core_id = 0, noise_id = 0, habitat = 7, seed = s * 193, ticks = 128}).correct_all)
		h7_1 += u64(mh3_run_episode_cpu(Mh3_Task_32{law_mask = 9, core_id = 0, noise_id = 0, habitat = 7, seed = s * 193, ticks = 128}).correct_all)
	}
	testing.expect(t, h7_1 > h7_0, "L4 quotient refinement must beat fixed ctx3 on H7_HIDDEN_PARITY_SPLIT")
}
