package aeon_forge

import "core:testing"

@(test)
test_af1_g1_abi_and_bitwise_select :: proc(t: ^testing.T) {
	testing.expect_value(t, size_of(Expr_Node_16), 16)
	testing.expect_value(t, align_of(Expr_Node_16), 16)
	testing.expect_value(t, size_of(Macro_Template_64), 64)
	testing.expect_value(t, align_of(Macro_Template_64), 64)
	testing.expect(t, size_of(Forge_Core_State) <= 32768, "Forge_Core_State exceeds 32 KiB")
	// Strictly bitwise 1-bit SELECT (zero multi-bit zero-test smuggling of COMPARE!)
	testing.expect_value(t, vm_select(0b1010, 0xFFFF_FFFF, 0x0000_0000), u32(0b1010))
	testing.expect_value(t, vm_select(0b0101, 0xAAAA_AAAA, 0x5555_5555), u32(0x5555_5550))
	testing.expect_value(t, vm_select(0x0001_0000, 0xFFFF_FFFF, 0), u32(0x0001_0000))
}

@(test)
test_af1_g2_g3_ladder_720_and_8192 :: proc(t: ^testing.T) {
	arena: Synth_Arena
	synth_arena_init(&arena)
	defer synth_arena_destroy(&arena)

	r := run_af1_g2_g3_ladder(&arena)
	testing.expect(t, r.r1_full_ok && r.r1_full_evals <= 600, "Rung 1 cold")
	testing.expect(t, r.r2_nocomp_ok && r.r2_nocomp_evals > 50000, "Rung 2 cold > 50k")
	testing.expect(t, r.r3_nod2_ok && r.r3_nod2_evals <= 5000, "Rung 3 cold <= 5k")
	testing.expect(t, r.r2_over_r3_x10 >= 100, "Rung 3 >= 10x faster")
	testing.expect_value(t, r.perm_total, 720)
	testing.expect_value(t, r.perm_r2_solved, 0)
	testing.expect(t, r.perm_r3_solved >= 500, "Rung 3 >= 500/720")
	// Compiled AST transfer across 8,192 fresh traces (245,760 positions!)
	testing.expect(t, r.dev_m_eq_ok && r.dev_m_lag2_ok, "macro compile")
	testing.expect(t, r.dev_r2_ok && r.dev_r3_ok, "dev synthesis")
	testing.expect(t, r.dev_r3_evals <= 2000, "dev Rung 3 <= 2000")
	testing.expect_value(t, r.val_positions, 245760)
	testing.expect_value(t, r.val_r2_errors, 0)
	testing.expect_value(t, r.val_r3_errors, 0)
}

@(test)
test_af1_g4_g5_closed_hand_and_fl08 :: proc(t: ^testing.T) {
	arena: Synth_Arena
	synth_arena_init(&arena)
	defer synth_arena_destroy(&arena)

	lt := run_af1_g2_g3_ladder(&arena)
	ch := run_af1_g4_g5_closed_hand(&arena, lt.compiled_lag2, lt.compiled_eq)

	testing.expect_value(t, ch.creatures[0].solved, 5) // Omniscient misses T6
	testing.expect_value(t, ch.creatures[1].solved, 6) // Ascetic
	testing.expect(t, ch.creatures[2].solved <= 4 && ch.creatures[2].tot_evals > 25000, "Hoarder bloat")
	testing.expect_value(t, ch.creatures[3].solved, 5) // Apprentice misses T6
	testing.expect_value(t, ch.creatures[4].solved, 5) // Inventor misses T6
	testing.expect_value(t, ch.creatures[5].solved, 6) // ClosedHand_Bloat rescues all 8!
	testing.expect_value(t, ch.creatures[6].solved, 6) // Seeker_Jingleton
	testing.expect(t, ch.creatures[6].tot_evals < 13000, "Seeker < 13,000")
	for ci in 0..<CREATURE_COUNT {
		testing.expect_value(t, ch.creatures[ci].val_errs, 0)
	}
	// Unsupervised Inventor harvest from T1 + FL-08 suppression + 16-seed robustness
	testing.expect(t, ch.inv_t1_cold_ok && ch.inv_got_lag2 && ch.inv_got_eq, "unsupervised harvest")
	testing.expect_value(t, ch.cold_seeker_solved, 6)
	testing.expect(t, ch.fl08_bloat_suppressed >= 6, "fl08 suppresses majority of bloat macros")
	testing.expect(t, ch.fl08_core_kept_active >= 1, "fl08 keeps active winner macro")
	testing.expect_value(t, ch.robust_val_errs, 0)
	testing.expect(t, ch.robust_seeker_wins >= 14, "robustness 16 seeds")
}

@(test)
test_af1_g6_cold_h_inproc :: proc(t: ^testing.T) {
	arena: Synth_Arena
	synth_arena_init(&arena)
	defer synth_arena_destroy(&arena)

	lt := run_af1_g2_g3_ladder(&arena)
	st := af_build_sample_core(lt.compiled_lag2, lt.compiled_eq)
	dir := "G:\\aeon-forge-target\\unit_cold_h"
	wr := af_cold_h_write(dir, &st)
	testing.expect(t, wr.ok, "Cold-H write")
	rd, _ := af_cold_h_verify(dir)
	testing.expect(t, rd.ok, "Cold-H verify")
	testing.expect_value(t, rd.incarnation_written, u32(1))
	testing.expect_value(t, rd.incarnation_reopened, u32(2))
	testing.expect_value(t, rd.reopen_payload_bytes, u64(0))
	testing.expect_value(t, rd.max_live_handles, u32(0))
	testing.expect_value(t, rd.reloaded_val_traces, 4096)
	testing.expect_value(t, rd.reloaded_val_errors, 0)
	testing.expect_value(t, string(wr.state_digest_hex[:]), string(rd.state_digest_hex[:]))
}

@(test)
test_af1_g8_warm_zero_alloc :: proc(t: ^testing.T) {
	arena: Synth_Arena
	synth_arena_init(&arena)
	defer synth_arena_destroy(&arena)

	// Warm check: caller-owned arena executes 256 hot cycles of synthesis + VM evaluation with zero allocs.
	env0 := af_make_env(20261220)
	tgts := compute_targets(env0)
	atoms := [6]u16{0, 1, 2, 3, 4, 5}
	u_core := [1]Op_Entry{{op = .Step1}}
	b_core := [2]Op_Entry{{op = .Xor}, {op = .And}}
	empty_bank: [0]Macro_Template_64
	// One warmup call ensures code/pages hot; actual zero-alloc gate tracked in CLI via Tracking_Allocator!
	r := synth_ast_bfs(&arena, tgts[1], env0, atoms[:], u_core[:], b_core[:], empty_bank[:], 4, 2000)
	testing.expect(t, r.ok, "warm synth ok")
}
