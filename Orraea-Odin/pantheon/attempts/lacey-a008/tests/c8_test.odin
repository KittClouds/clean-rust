package lacey_a008_tests

import "core:testing"
import c8 "../src"

@(test)
test_23_donors_and_lst_a003_native :: proc(t: ^testing.T) {
	cnt, ok := c8.verify_all_23_donors()
	testing.expect_value(t, cnt, 23)
	testing.expect(t, ok, "all 23 live frozen Odin donors must verify")

	// Verify real LST-a003 native wrapper executes cleanly across OFF vs SELECTIVE
	cfg := c8.Env_Cfg_C8{id = 1, family = .Periodic, n_ticks = 256, dwell = 64, fb_rel_pct = 95, locality_k = 0, c_dmg = 4, c_delay = 1, c_repair = 2}
	m_off := c8.eval_lst_native(cfg, 42, .OFF)
	m_sel := c8.eval_lst_native(cfg, 42, .SELECTIVE)
	testing.expect_value(t, m_off.donor_calls, i64(256))
	testing.expect_value(t, m_sel.donor_calls, i64(256))
	testing.expect_value(t, m_off.persist_b, i64(640))
}

@(test)
test_ce_m6_06_soma2_all_modes_repaired :: proc(t: ^testing.T) {
	d := u64(1 << 10)
	testing.expect(t, c8.soma2_collateral_mask(d, .Global_1, 0) != 0, "Global_1")
	testing.expect(t, c8.soma2_collateral_mask(d, .Random_L, 0) != 0, "Random_L")
	testing.expect(t, c8.soma2_collateral_mask(d, .Contig_L, 0) != 0, "Contig_L")
	testing.expect(t, c8.soma2_collateral_mask(d, .Chrono_L, 0) != 0, "Chrono_L")
	testing.expect(t, c8.soma2_collateral_mask(d, .Dep_L, 0) != 0, "Dep_L")
	testing.expect(t, c8.soma2_collateral_mask(d, .Credit_L, 0) != 0, "Credit_L")
	testing.expect(t, c8.soma2_collateral_mask(d, .Multi_Region, 0) != 0, "Multi_Region")
	testing.expect_value(t, c8.soma2_collateral_mask(d, .Evid_Directed, 0), u64(0))
	testing.expect_value(t, c8.soma2_collateral_mask(d, .Oracle_Exact, 0), u64(0))
}

@(test)
test_c12_four_mid_state_checkpoints :: proc(t: ^testing.T) {
	cfg := c8.Env_Cfg_C8{id = 9, family = .Mixed, n_ticks = 512, dwell = 80, fb_rel_pct = 90, locality_k = 1, c_dmg = 4, c_delay = 1, c_repair = 2}
	sp := c8.Spec_C8{id = 99, melt_p = .Conseq_Aware, soma_m = .Evid_Directed, visc_m = .Multi_Axis_5, visc_c = .PI_Bounded, cryst_p = .Adaptive_Combo, remelt_m = .Sparse_Rev_Q4, conseq_p = .Local_Cost_Tbl, thaw_th = 2, cryst_age_th = 8, q_cap = 4, visc_init = 128, donor_mask = c8.EL_FORAGE | c8.EL_HOMEOSTASIS | c8.EL_WALSHVEIL}
	full := c8.eval_cryo(&sp, cfg, 0xC120_0001)

	st: c8.Cryo_State
	c8.cryo_init(&st, &sp, cfg, 0xC120_0001)
	// Checkpoint 1: crystallized start
	c8.cryo_run_range(&st, &sp, 64); ck1 := st
	// Checkpoint 2: mid-thaw/pending mod
	c8.cryo_run_range(&ck1, &sp, 180); ck2 := ck1
	// Checkpoint 3: mid-regulation
	c8.cryo_run_range(&ck2, &sp, 320); ck3 := ck2
	// Checkpoint 4: late state
	c8.cryo_run_range(&ck3, &sp, 512)
	testing.expect_value(t, ck3.mv.err_total, full.err_total)
	testing.expect_value(t, ck3.mv.auth_mods, full.auth_mods)
	testing.expect_value(t, ck3.mv.behav_hash, full.behav_hash)
	testing.expect_value(t, ck3.mv.overflow_flags, u32(0))
}
