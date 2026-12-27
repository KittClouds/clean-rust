package ten_tile_drive_a001

import "core:testing"

@(test)
test_t1_three_minds_live :: proc(t: ^testing.T) {
	rep := run_t1_three_minds()
	testing.expect(t, rep.gw_v3_on_acc_a1_pm >= 900, "Glasswing-V3 A1 accuracy too low")
	testing.expect(t, rep.gw_v3_on_resurr_pm > rep.gw_v3_off_resurr_pm, "Glasswing-V3 Vault ON must beat Vault OFF on resurrection")
	testing.expect_value(t, rep.pw_bent_clean_err, u32(0))
	testing.expect_value(t, rep.pw_bent_poison_err, u32(0))
	testing.expect(t, rep.mim_on_pw_sure && rep.mim_on_pw_mistakes == 0, "Mimesis must reverse-engineer Phantomwing cleanly")
	testing.expect(t, rep.mim_on_gw_sure_wires == 2 && rep.mim_on_gw_mistakes == 0, "Mimesis must reverse-engineer Glasswing-V3 readout cleanly")
	free_all(context.temp_allocator)
}

@(test)
test_t2_rhythm_and_arena_live :: proc(t: ^testing.T) {
	rep := run_t2_rhythm_and_arena()
	testing.expect(t, rep.bl_plain_periodic_pm >= 650, "Blastema plain periodic accuracy too low")
	testing.expect(t, rep.bl_symph_periodic_pm >= 650, "Blastema x Symphonia accuracy too low")
	testing.expect(t, rep.pr2_champ_pm > rep.pr2_cheap_pm, "Proteus-a002 champion must beat A1 cheap")
	testing.expect(t, rep.pr2_champ_pm > rep.pr2_rand_pm, "Proteus-a002 champion must beat A5 random")
	free_all(context.temp_allocator)
}

@(test)
test_t3_tissue_and_ygg_live :: proc(t: ^testing.T) {
	rep := run_t3_tissue_and_ygg()
	testing.expect_value(t, rep.sc_max_lerr, i64(0))
	testing.expect_value(t, rep.sc_neg_clamps, u32(0))
	testing.expect_value(t, rep.sc_stress_ovf, u32(0))
	testing.expect_value(t, rep.sc_wave_leaks, u64(0))
	testing.expect(t, rep.sc_m6_rev_cycle, "Stem-Cell M6 must complete full reversible cycle")
	testing.expect(t, rep.sc_g3_m6_coop > rep.sc_g3_m3_coop, "Stem-Cell M6 must beat irreversible M3 on graded coop")
	testing.expect_value(t, rep.ygg_aegis_3flip_pm, u32(1000))
	testing.expect_value(t, rep.ygg_tmr_3flip_pm, u32(0))
	testing.expect(t, rep.ygg_chain_ok, "Yggdrasil receipt chain must verify exact")
	free_all(context.temp_allocator)
}

@(test)
test_t4_cbwa_live :: proc(t: ^testing.T) {
	rep := run_t4_cbwa()
	testing.expect_value(t, rep.cbwa_pm5_models, u64(16))
	testing.expect_value(t, rep.cbwa_pm6_models, u64(0))
	testing.expect(t, !rep.cbwa_pm6_xor_sat, "Peres-Mermin 6-eq system must be GF(2) UNSAT")
	testing.expect_value(t, rep.cbwa_bound_worlds, u64(2))
	testing.expect_value(t, rep.cbwa_nuis_projected, u64(2))
	testing.expect(t, rep.all_ok, "CBWA-V2 audit must pass")
	free_all(context.temp_allocator)
}
