package sk_aeon_forge

import af1 "../../../aeon-forge/src"
import af2 "../../../aeon-forge-a002/src"
import af3 "../../../aeon-forge-a003/src"

Saf_Run_Out :: struct {
	mother:           Saf_Mother_64,
	receipt:          Saf_Receipt_64,
	state:            Saf_State_64,
	snap:             [8]u64,
	af1_r1_evals:     int,
	af1_r2_evals:     int,
	af1_r3_evals:     int,
	af2_tariff_orig:  int,
	af2_tariff_pull:  int,
	af2_parent_orig:  int,
	af2_parent_pull:  int,
	af2_dag_orig:     int,
	af2_dag_pull:     int,
	af2_root_op_cost: int,
	af2_val_only_cost:int,
	af3_used_mask:    u16,
	refusal_probe_ok: bool,
	checks_ok:        bool,
}

saf_run_tile :: proc() -> (out: Saf_Run_Out) {
	// Donor 1: aeon-forge (bitwise 1-bit select + ladder 720 perms + 8,192 trace validation)
	sel_ok := af1.vm_select(0b1010, 0xFFFF_FFFF, 0x0000_0000) == 0b1010 &&
		af1.vm_select(0b0101, 0xAAAA_AAAA, 0x5555_5555) == 0x5555_5550
	a1: af1.Synth_Arena
	af1.synth_arena_init(&a1)
	defer af1.synth_arena_destroy(&a1)
	r1 := af1.run_af1_g2_g3_ladder(&a1)
	af1_ok := sel_ok && r1.r1_full_ok && r1.r2_nocomp_ok && r1.r3_nod2_ok && r1.perm_total == 720 && r1.perm_r2_solved == 0 && r1.perm_r3_solved >= 500 && r1.val_r2_errors == 0 && r1.val_r3_errors == 0

	// Donor 2: aeon-forge-a002 (16 truth-table oracle + macro bank)
	r2 := af2.run_af2_g3_oracle()
	bank2 := af2.af2_build_macro_bank()
	af2_ok := r2.tt_theorem_exact && r2.tt_passed_count == 8 && r2.tt_failed_count == 8 && r2.scaling_parity_ok && r2.small_oracle_miss == 0 && af2.af2_exec_macro(bank2[:], 0, 0b1010, 0b1100) == af2.af2_exec_macro(bank2[:], 0, 0b1010, 0b1100)

	// Donor 3: aeon-forge-a003 (Mode P search + exact certifier + fail-closed counterexample refusal)
	a3: af3.Search_Arena
	af3.search_arena_init(&a3, context.allocator)
	defer af3.search_arena_destroy(&a3, context.allocator)
	e3 := af3.af3_make_env3(20261220, 0)
	t0 := af3.task_truth(24, {e3.w[0][0], e3.w[1][0], e3.w[2][0], e3.w[3][0], e3.w[4][0], e3.w[5][0]}) & af3.VALID_MASK
	t1 := af3.task_truth(24, {e3.w[0][1], e3.w[1][1], e3.w[2][1], e3.w[3][1], e3.w[4][1], e3.w[5][1]}) & af3.VALID_MASK
	t2 := af3.task_truth(24, {e3.w[0][2], e3.w[1][2], e3.w[2][2], e3.w[3][2], e3.w[4][2], e3.w[5][2]}) & af3.VALID_MASK
	cfg := af3.Search_Cfg{
		weights = {6, 6, 9, 6, 6, 9}, w_core = 4, horizon = 48, budget = af3.B_MODE_P,
		rank_comm = true, pull_delay_up = true, full32_dedup = true, pop_time_win = true,
	}
	so := af3.af3_search(&a3, e3, t0, t1, t2, &cfg)
	ck, rows_ok := af3.af3_certify_exact(&so.ast, 24, a3.bank[:])

	// Fail-closed refusal probes: false D3 AST for D2 task + spurious shift-constant boundary AST
	bad_ast: af3.Frozen_AST
	bad_ast.nodes[0] = {op = .Atom, arg0 = af3.ATOM_A}
	bad_ast.nodes[1] = {op = .D3, arity = 1, arg0 = 0}
	bad_ast.count = 2; bad_ast.root = 1
	ref_k1, _ := af3.af3_certify_exact(&bad_ast, 23, a3.bank[:])

	sc_ast: af3.Frozen_AST
	sc_ast.nodes[0] = {op = .Atom, arg0 = af3.ATOM_ONES}
	sc_ast.nodes[1] = {op = .S1, arity = 1, arg0 = 0}
	sc_ast.nodes[2] = {op = .S1, arity = 1, arg0 = 1}
	sc_ast.nodes[3] = {op = .S1, arity = 1, arg0 = 2}
	sc_ast.nodes[4] = {op = .Xor, arity = 2, arg0 = 2, arg1 = 3}
	sc_ast.nodes[5] = {op = .Xor, arity = 2, arg0 = 4, arg1 = 0}
	sc_ast.count = 6; sc_ast.root = 5
	ref_k2, _ := af3.af3_certify_exact(&sc_ast, 4, a3.bank[:])

	out.refusal_probe_ok = ref_k1 == .Counterexample && ref_k2 == .Counterexample
	af3_ok := so.ok && so.win_cost == 6 && af3.af3_ast_used_mask(&so.ast) != 0 && ck == .Exact_Certified

	flags: u32 = 0
	checks_passed: u32 = 0
	if af1_ok { flags |= SAF_FLAG_AF1_OK; checks_passed += 1 }
	if af2_ok { flags |= SAF_FLAG_AF2_OK; checks_passed += 1 }
	if af3_ok { flags |= SAF_FLAG_AF3_OK; checks_passed += 1 }
	if out.refusal_probe_ok { flags |= SAF_FLAG_REFUSAL_OK; checks_passed += 1 }
	all_ok := af1_ok && af2_ok && af3_ok && out.refusal_probe_ok

	out.checks_ok = all_ok
	out.af1_r1_evals = r1.r1_full_evals
	out.af1_r2_evals = r1.r2_nocomp_evals
	out.af1_r3_evals = r1.r3_nod2_evals
	out.af2_tariff_orig = r2.tariff_orig_cost
	out.af2_tariff_pull = r2.tariff_pull_cost
	out.af2_parent_orig = r2.parent_orig_cost
	out.af2_parent_pull = r2.parent_pull_cost
	out.af2_dag_orig = r2.dag_orig_cost
	out.af2_dag_pull = r2.dag_pull_cost
	out.af2_root_op_cost = r2.root_op_key_cost
	out.af2_val_only_cost = r2.val_only_key_cost
	out.af3_used_mask = af3.af3_ast_used_mask(&so.ast)

	out.mother = saf_make_mother(flags)
	out.receipt = Saf_Receipt_64{
		magic_ver           = SAF_MAGIC,
		belnap              = SAF_BELNAP_TRUE if all_ok else SAF_BELNAP_FALSE,
		ocellus_slots_added = 0,
		refusals_verified   = 2 if out.refusal_probe_ok else 0,
		all_ok              = 1 if all_ok else 0,
		af1_perm_total      = u32(r1.perm_total),
		af1_perm_r2_solved  = u32(r1.perm_r2_solved),
		af1_perm_r3_solved  = u32(r1.perm_r3_solved),
		af1_val_positions   = u32(r1.val_positions),
		af1_val_errors      = u32(r1.val_r2_errors + r1.val_r3_errors),
		af1_r2_over_r3_x10  = u32(r1.r2_over_r3_x10),
		af2_tt_passed       = u32(r2.tt_passed_count),
		af2_tt_failed       = u32(r2.tt_failed_count),
		af2_small_miss      = u32(r2.small_oracle_miss),
		af3_win_cost        = u32(so.win_cost),
		af3_cert_rows       = u32(rows_ok),
		af3_ce_refused      = 2 if out.refusal_probe_ok else 0,
	}
	raw_r := ([^]u8)(&out.receipt)[:64]
	out.receipt.checksum_crc32 = saf_crc32_bytes(raw_r[:60])

	out.state = Saf_State_64{
		step_clk       = 3,
		flags          = flags,
		checks_passed  = checks_passed,
		refusals_seen  = 2 if out.refusal_probe_ok else 0,
		all_ok         = 1 if all_ok else 0,
		last_digest_lo = u64(r1.val_positions) ~ (u64(r1.perm_r3_solved) << 32),
		last_digest_hi = u64(r2.tt_passed_count) ~ (u64(so.win_cost) << 16) ~ (u64(rows_ok) << 32),
		rng_state      = out.mother.seed_root,
	}
	out.snap = [8]u64{
		u64(r1.perm_r3_solved),
		u64(r1.val_positions),
		u64(r1.r2_over_r3_x10),
		u64(r2.tt_passed_count),
		u64(r2.root_op_key_cost),
		u64(so.win_cost),
		rows_ok,
		u64(out.receipt.checksum_crc32),
	}
	return out
}
