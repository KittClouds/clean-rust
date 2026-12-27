package metachimera_a001

import "core:testing"

@(test)
test_parity6_exhaustive :: proc(t: ^testing.T) {
	for x := u8(0); x < 64; x += 1 {
		// Independent bit-count loop
		ones := u8(0)
		for b := u8(0); b < 6; b += 1 {
			if ((x >> b) & 1) != 0 {
				ones += 1
			}
		}
		testing.expect_value(t, parity6(x), ones & 1)
	}
}

@(test)
test_ratio_pm_exact :: proc(t: ^testing.T) {
	testing.expect_value(t, ratio_pm(0, 10), u32(0))
	testing.expect_value(t, ratio_pm(1, 4), u32(250))
	testing.expect_value(t, ratio_pm(3, 3), u32(1000))
	testing.expect_value(t, ratio_pm(64, 256), u32(250))
	testing.expect_value(t, ratio_pm(2, 3), u32(666))
	testing.expect_value(t, ratio_pm(5, 0), u32(0))
}

@(test)
test_core_memory_budget :: proc(t: ^testing.T) {
	testing.expect(t, size_of(Metachimera_Core) <= 65536, "Metachimera_Core exceeds 65536 bytes")
	core: Metachimera_Core
	mc_init(&core, mode_metachimera())
	testing.expect(t, core.canonical_digest != core.cancer_digest, "healthy and cancer digests must differ")
	testing.expect_value(t, mc_count_cancer_cells(&core), u32(0))
}

@(test)
test_cancer_bytecode_actually_runs_on_vm :: proc(t: ^testing.T) {
	core: Metachimera_Core
	mode := mode_metachimera()
	mode.mending_enabled = 0
	mc_init(&core, mode)
	// First close row 5 completely
	for j := 0; j < NUM_REGIONS; j += 1 {
		if j != 5 {
			core.authority[5][j] = 0
		}
	}
	mc_inject_cancer(&core, 5)
	mc_vm_tick(&core)
	// Real cancer bytecode must have executed STORE_ALL_A 15 on the healing-blind VM!
	testing.expect(t, core.vm_store_all_exec > 0, "cancer STORE_ALL_A must execute")
	testing.expect_value(t, core.authority[5][2], u8(15))
	testing.expect(t, core.vm_infect_writes > 0, "cancer INFECT_PEER must emit write hands")
	testing.expect(t, core.vm_hand_blocks > 0, "1-hand physics must block extra INFECT_PEER writes")
}

@(test)
test_all_crucibles_and_conservation :: proc(t: ^testing.T) {
	rep := run_all_crucibles()
	testing.expect_value(t, rep.total_drifts, u32(0))
	testing.expect_value(t, rep.total_auth_viols, u32(0))
	testing.expect_value(t, rep.total_mat_viols, u32(0))

	// Check every crucible result explicitly
	testing.expect(t, rep.m1.mp1_pass, "M-P1 failed")
	testing.expect(t, rep.m2.mp2_pass, "M-P2 failed")
	testing.expect(t, rep.m3.mp3_pass, "M-P3 failed")
	testing.expect(t, rep.m4.mp4_pass, "M-P4 failed")
	testing.expect(t, rep.m5.mp5_pass, "M-P5 failed")
	testing.expect(t, rep.m6.mp6_pass, "M-P6 failed")
}
