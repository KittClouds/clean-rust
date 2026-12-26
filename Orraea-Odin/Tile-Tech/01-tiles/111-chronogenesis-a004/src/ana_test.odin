package chronogenesis_a004

// ============================================================================
// CHRONOGENESIS-A004 · ANAMORPHOSIS Pure-Integer Unit Tests
// ZERO floats, ZERO `do`, ZERO `/` or `%`!
// ============================================================================

import "core:testing"
import tw  "../../tilewires/src"
import hfm "../../heph-fano-mind-a001/src"

make_test_graph :: proc(geom: hfm.Geom_Kind) -> hfm.Wire_Graph_208 {
	chip := new(tw.TileChip)
	defer free(chip)
	org: hfm.Hfm_Mind_Organs
	cs := hfm.Conn_Spec{"CRC_D1_W1", 1, 1, 1}
	gr, _, _ := hfm.hfm_build_and_compile_graph(chip, &org, geom, cs)
	return gr
}

@(test)
test_ana_pct_exact :: proc(t: ^testing.T) {
	testing.expect_value(t, ana_pct_exact(0, 0), u32(0))
	testing.expect_value(t, ana_pct_exact(0, 100), u32(0))
	testing.expect_value(t, ana_pct_exact(50, 100), u32(50))
	testing.expect_value(t, ana_pct_exact(1, 3), u32(33))
	testing.expect_value(t, ana_pct_exact(2, 3), u32(66))
	testing.expect_value(t, ana_pct_exact(512, 512), u32(100))
	testing.expect_value(t, ana_pct_exact(65536, 65536), u32(100))
	testing.expect_value(t, ana_pct_exact(1234, 4096), u32(30))
}

@(test)
test_ana_conservation_all_archs_and_habs :: proc(t: ^testing.T) {
	g := make_test_graph(.G_CHAIN_7)
	viols: u32 = 0
	for a in u32(0) ..< ANA_NUM_ARCHS {
		for h in u32(0) ..< ANA_NUM_HABS {
			tk := Ana_Task_64{
				graph_idx  = 0,
				arch_kind  = a,
				res_regime = h & 3,
				habitat    = h,
				seed_env   = 0x1357_9BDF + h * 17,
				seed_lrn   = 0x2468_ACE0 + a * 31,
				ticks      = 512,
			}
			res := ana_run_episode_cpu(a * 100 + h, tk, &g)
			if (res.cons_viol_dig >> 31) != 0 {
				viols += 1
			}
		}
	}
	testing.expect_value(t, viols, u32(0))
}

@(test)
test_ana_determinism_and_forgery_fires :: proc(t: ^testing.T) {
	g := make_test_graph(.G_RING_BIDIR_7)
	tk := Ana_Task_64{
		graph_idx  = 1,
		arch_kind  = u32(Ana_Arch.A2_FIXED_STRONG),
		res_regime = u32(Ana_Regime.R3_ABUNDANT),
		habitat    = u32(Ana_Habitat.H8_SLOW_EROSION),
		seed_env   = 0x55AA_1234,
		seed_lrn   = 0x77BB_5678,
		ticks      = 512,
	}
	r1 := ana_run_episode_cpu(7, tk, &g)
	r2 := ana_run_episode_cpu(7, tk, &g)
	testing.expect_value(t, r1, r2)

	// Verify H8_SLOW_EROSION weight-5 forgery actually triggers false_resurrect under A2_FIXED_STRONG
	total_forgeries: u32 = 0
	for ep in u32(0) ..< 128 {
		tk_ep := tk
		tk_ep.seed_env = 0x55AA_1234 ~ (ep * 2654435761)
		res := ana_run_episode_cpu(ep, tk_ep, &g)
		total_forgeries += (res.legit_false_pk >> 24)
	}
	testing.expect(t, total_forgeries > 0)
}

@(test)
test_ana_mem_prog_eval_and_mutation :: proc(t: ^testing.T) {
	ops: u32 = 0
	// Valid 3-stage program: add f0, clamp f1, threshold f2
	p0 := u32(0x01) | (u32(0x0A) << 8) | (u32(0x13) << 16)
	v0 := ana_eval_mem_prog(p0, 12, -4, 16, 0, &ops)
	v1 := ana_eval_mem_prog(p0, 12, -4, 16, 0, &ops)
	testing.expect_value(t, v0, v1)
	testing.expect(t, ops == 18)

	rng := u32(0xCAFE_BABE)
	changed := 0
	cur := p0
	for _ in 0 ..< 16 {
		nxt := ana_mutate_mem_prog(cur, &rng)
		if nxt != cur { changed += 1 }
		cur = nxt
	}
	testing.expect(t, changed > 8)
}

@(test)
test_ana_env_stream_independence_and_tx :: proc(t: ^testing.T) {
	g := make_test_graph(.G_BUS_K7)
	// Same env, different learner seed -> exact same total_q for H2_CRYSTAL
	tk1 := Ana_Task_64{
		graph_idx = 4, arch_kind = u32(Ana_Arch.A11_JOINT_DEV_INH),
		res_regime = u32(Ana_Regime.R1_BALANCED), habitat = u32(Ana_Habitat.H2_CRYSTAL),
		seed_env = 0xDEAD_BEEF, seed_lrn = 101, ticks = 512,
	}
	tk2 := tk1
	tk2.seed_lrn = 202
	r1 := ana_run_episode_cpu(0, tk1, &g)
	r2 := ana_run_episode_cpu(0, tk2, &g)
	testing.expect_value(t, r1.total_q, r2.total_q)

	// Empirical transplant T8_COMPLETE_DEV_INH must produce no conservation violations
	tk_tx := tk1
	tk_tx.habitat = u32(Ana_Habitat.H6_STRANGER)
	tk_tx.sub_mode = u32(Ana_Tx.T8_COMPLETE_DEV_INH)
	tk_tx.tx_q_val = r1.out_recon_pk
	tk_tx.tx_recon = r1.out_recon_pk
	tk_tx.tx_policy = r1.out_policy_pk
	tk_tx.tx_prog = r1.out_prog_pk | 0x8000_0000
	rt := ana_run_episode_cpu(1, tk_tx, &g)
	testing.expect_value(t, rt.cons_viol_dig >> 31, u32(0))
}
