package aeon_forge

// ── Deliverable C · [Metamorphic Devouring · The Closed Hand] 7-Creature Crucible ──
// Includes:
//   1. Exact 1:1 canonical 7-creature crucible (AF1-G4)
//   2. Truly-cold unsupervised Inventor harvest from T1 (zero teacher targets!)
//   3. FL-08 economic macro rent suppression of all 8 legacy bloat macros (AF1-G5)
//   4. 16-seed robustness sweep across 1,024 fresh validation traces/target (AF1-G5)
//   5. Legal Hillclimb: algebraic pruning + resumable Closed-Hand BFS (logged honestly!)

TARGET_COUNT :: 6
CREATURE_COUNT :: 7
B_TASK :: 12000

Creature_Score :: struct {
	name:      string,
	solved:    int,
	tot_evals: int,
	ok:        [TARGET_COUNT]bool,
	evals:     [TARGET_COUNT]int,
	val_errs:  int,
}

Closed_Hand_Report :: struct {
	// AF1-G4: Canonical 7-creature crucible (1:1 parity with Luz/Pylara Python!)
	creatures: [CREATURE_COUNT]Creature_Score,
	// AF1-G5: Unsupervised Inventor harvest from T1 AST (zero teacher targets!)
	inv_t1_cold_ok:        bool,
	inv_t1_cold_evals:     int,
	inv_got_lag2:          bool,
	inv_got_eq:            bool,
	inv_lag2_digest:       u64,
	inv_eq_digest:         u64,
	// Truly-cold Seeker_Jingleton (starts with 0 macros at T1, harvests from T1!)
	cold_seeker_solved:    int,
	cold_seeker_evals:     int,
	// Hillclimb variants (strictly equal B_task=12,000, 0 false negatives, logged honestly!)
	hc_resumable_solved:   int,
	hc_resumable_evals:    int,
	hc_pruned_solved:      int,
	hc_pruned_evals:       int,
	hc_cold_comb_solved:   int,
	hc_cold_comb_evals:    int,
	hc_bloat_comb_solved:  int,
	hc_bloat_comb_evals:   int,
	// FL-08 macro suppression audit (tracks real per-macro uses, rent & dormancy!)
	fl08_bloat_suppressed: int,
	fl08_core_kept_active: int,
	fl08_core_uses_sum:    int,
	fl08_uses:             [10]u16,
	fl08_rent:             [10]i16,
	fl08_dormant:          [10]u8,
	// 16-seed robustness sweep (1,024 fresh traces/target/seed = 98,304 checks/creature!)
	robust_seeds:          int,
	robust_seeker_wins:    int, // seeds where Seeker solves 6/6
	robust_seeker_tot_ev:  int,
	robust_hoarder_tot_ev: int,
	robust_hoarder_solved: int,
	robust_bloat_wins:     int,
	robust_val_errs:       int,
	robust_val_checks:     int,
}

@(private)
compute_targets :: proc "contextless" (env: [ATOM_COUNT]u32) -> (tgts: [TARGET_COUNT]u32) {
	A, B, C := env[0], env[1], env[2]
	tgts[0] = (~((A << 2) ~ B)) & VALID_MASK          // T1_Temporal_Lag2EQ
	tgts[1] = (A ~ B ~ C) & VALID_MASK                // T2_Interact_3XOR
	tgts[2] = (A ~ (A << 1)) & VALID_MASK             // T3_Conserve_Diff
	tgts[3] = (A & (B << 1)) & VALID_MASK             // T4_Novelty_AndLag
	tgts[4] = (~(((A << 2) ~ B) ~ C)) & VALID_MASK    // T5_Composite_EqLag
	tgts[5] = (((A << 1) & B) ~ (C << 2)) & VALID_MASK // T6_Unwritten_XLag
	return tgts
}

@(private)
validate_ast_target :: proc "contextless" (
	ast: ^Frozen_AST,
	ti: int,
	bank: []Macro_Template_64,
	n_traces: int,
	seed_base: u64,
) -> int {
	errs := 0
	for k in 0..<n_traces {
		ev := af_make_env(seed_base + u64(ti) * 100_000 + u64(k))
		tgts := compute_targets(ev)
		pr := eval_expr_pool(ast.nodes[:ast.count], ast.root_idx, ev, bank) & VALID_MASK
		if pr != tgts[ti] do errs += 1
	}
	return errs
}

@(private)
run_staged_closed_hand :: proc "contextless" (
	arena: ^Synth_Arena,
	tmask: u32,
	env: [ATOM_COUNT]u32,
	atoms: []u16,
	u_core, b_core: []Op_Entry,
	u_full, b_full: []Op_Entry,
	bank: []Macro_Template_64,
	b_task: int,
	use_prune: bool = false,
	resumable: bool = false,
) -> (res: Synth_Result, used_macros: u16, stage_hit: Hand_Posture, ast_out: Frozen_AST) {
	// Stage 1: Closed Hand (minimal core, d <= 3, cap 600)
	s1 := synth_ast_bfs(arena, tmask, env, atoms, u_core, b_core, bank, 3, 600, use_prune, 0)
	tot := s1.evals
	if s1.ok {
		ast_out = af_freeze_ast(arena.nodes[:arena.node_count], s1.root_idx)
		s1.evals = tot
		return s1, af_collect_used_macros(&ast_out), .Closed_Hand, ast_out
	}
	// If resumable, Stage 1 only runs depth <= 3; WAIT: if Stage 1 hit budget cap BEFORE finishing d==3,
	// we can't skip straight to d==4 without possibly losing a d==3 node!
	// Only resume at d==4 if Stage 1 actually exhausted d==3 (tot < 600).
	s1_exhausted_d3 := (tot < 600)

	// Stage 2: Borrowed Hand (core + macros, d <= 3, cap 1,800)
	// Note: when running resumable Stage 3, we must preserve Stage 1's arena if Stage 1 exhausted d==3 —
	// so ONLY call Stage 2 in a way that either succeeds OR restarts Stage 3 if arena was overwritten!
	// (If we don't save a copy of Stage 1's arena, Stage 2 overwrites it; check if we have spare budget.)
	// Actually, Stage 1 d<=3 with (STEP1, XOR, AND) produces only ~200 nodes — saving those indices isn't even needed
	// if we save Stage 1 cleanly? Let's just run Stage 2 only when macros are present, and for `resumable`
	// we save/restore Stage 1's tiny <=600 nodes + seen list on stack? Wait: Stage 1 cap=600 -> <=600 nodes max!
	// Let's snapshot Stage 1's nodes/vals (<= 600 entries, stack-safe in small heapless buffer? Wait: 600*20=12KB!).
	// Doing a clean snapshot makes Stage 3 resume DIRECTLY at depth=4 with ZERO re-evaluation!
	SNAP_CAP :: 640
	snap_n: int = 0
	snap_nodes: [SNAP_CAP]Expr_Node_16
	snap_vals:  [SNAP_CAP]u32
	snap_lo, snap_hi: [8]int
	if resumable && s1_exhausted_d3 && arena.node_count <= SNAP_CAP {
		snap_n = arena.node_count
		for i in 0..<snap_n {
			snap_nodes[i] = arena.nodes[i]
			snap_vals[i]  = arena.vals[i]
		}
		snap_lo = arena.layer_lo
		snap_hi = arena.layer_hi
	}

	if len(u_full) > len(u_core) || len(b_full) > len(b_core) {
		cap2 := min(1800, b_task - tot)
		if cap2 > 0 {
			s2 := synth_ast_bfs(arena, tmask, env, atoms, u_full, b_full, bank, 3, cap2, use_prune, 0)
			tot += s2.evals
			if s2.ok {
				ast_out = af_freeze_ast(arena.nodes[:arena.node_count], s2.root_idx)
				s2.evals = tot
				return s2, af_collect_used_macros(&ast_out), .Borrowed_Hand, ast_out
			}
		}
	}

	// Stage 3: CLOSE THE SPELLBOOK! Minimal core depth <= 4 (remaining budget!)
	rem := b_task - tot
	if rem > 0 {
		if resumable && snap_n > 0 {
			synth_arena_reset(arena)
			arena.node_count = snap_n
			arena.layer_lo   = snap_lo
			arena.layer_hi   = snap_hi
			for i in 0..<snap_n {
				arena.nodes[i] = snap_nodes[i]
				arena.vals[i]  = snap_vals[i]
				_ = synth_seen_insert(arena, snap_vals[i] & VALID_MASK)
			}
			s3 := synth_ast_bfs(arena, tmask, env, atoms, u_core, b_core, bank, 4, rem, use_prune, 3)
			tot += s3.evals
			if s3.ok {
				ast_out = af_freeze_ast(arena.nodes[:arena.node_count], s3.root_idx)
				s3.evals = tot
				return s3, af_collect_used_macros(&ast_out), .Empty_Hand, ast_out
			}
		} else {
			s3 := synth_ast_bfs(arena, tmask, env, atoms, u_core, b_core, bank, 4, rem, use_prune, 0)
			tot += s3.evals
			if s3.ok {
				ast_out = af_freeze_ast(arena.nodes[:arena.node_count], s3.root_idx)
				s3.evals = tot
				return s3, af_collect_used_macros(&ast_out), .Empty_Hand, ast_out
			}
		}
	}
	return Synth_Result{ok = false, evals = tot}, 0, .Closed_Hand, ast_out
}

run_af1_g4_g5_closed_hand :: proc(arena: ^Synth_Arena, tpl_lag2, tpl_eq: Macro_Template_64) -> (rep: Closed_Hand_Report) {
	env0 := af_make_env(20261220)
	tgts := compute_targets(env0)
	atoms := [6]u16{0, 1, 2, 3, 4, 5}
	bank := af_build_bloat_bank(tpl_lag2, tpl_eq)

	// Operator slices for all 7 creatures
	u_omni := [2]Op_Entry{{op = .Step1}, {op = .Delay2}}
	b_omni := [3]Op_Entry{{op = .Eq}, {op = .Xor}, {op = .And}}
	u_core := [1]Op_Entry{{op = .Step1}}
	b_core := [2]Op_Entry{{op = .Xor}, {op = .And}}
	u_dev  := [2]Op_Entry{{op = .Step1}, {op = .Macro_Unary, macro_id = MID_LAG2}}
	b_dev  := [3]Op_Entry{{op = .Xor}, {op = .And}, {op = .Macro_Binary, macro_id = MID_EQ}}
	u_bloat := [4]Op_Entry{
		{op = .Step1}, {op = .Macro_Unary, macro_id = MID_D3},
		{op = .Macro_Unary, macro_id = MID_D4}, {op = .Macro_Unary, macro_id = MID_LAG2},
	}
	b_bloat := [9]Op_Entry{
		{op = .Xor}, {op = .And},
		{op = .Macro_Binary, macro_id = MID_NAND}, {op = .Macro_Binary, macro_id = MID_OR},
		{op = .Macro_Binary, macro_id = MID_NOR},  {op = .Macro_Binary, macro_id = MID_IMP},
		{op = .Macro_Binary, macro_id = MID_L1X},  {op = .Macro_Binary, macro_id = MID_L1A},
		{op = .Macro_Binary, macro_id = MID_EQ},
	}

	names := [CREATURE_COUNT]string{
		"1_Omniscient_Artisan", "2_Ascetic_Minimal", "3_Hoarder_AllMacros",
		"4_Apprentice_Curric", "5_Inventor_NoCurric", "6_ClosedHand_Bloat", "7_Seeker_Jingleton",
	}

	// ── AF1-G4: Canonical 7-Creature Crucible (strict equal B_task=12,000, 1:1 parity!)
	for ci in 0..<CREATURE_COUNT {
		cs := &rep.creatures[ci]
		cs.name = names[ci]
		for ti in 0..<TARGET_COUNT {
			r: Synth_Result
			ast: Frozen_AST
			switch ci {
			case 0: // Omniscient_Artisan
				r = synth_ast_bfs(arena, tgts[ti], env0, atoms[:], u_omni[:], b_omni[:], bank[:], 4, B_TASK)
				if r.ok do ast = af_freeze_ast(arena.nodes[:arena.node_count], r.root_idx)
			case 1: // Ascetic_Minimal
				r = synth_ast_bfs(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], bank[:], 4, B_TASK)
				if r.ok do ast = af_freeze_ast(arena.nodes[:arena.node_count], r.root_idx)
			case 2: // Hoarder_AllMacros
				r = synth_ast_bfs(arena, tgts[ti], env0, atoms[:], u_bloat[:], b_bloat[:], bank[:], 4, B_TASK)
				if r.ok do ast = af_freeze_ast(arena.nodes[:arena.node_count], r.root_idx)
			case 3: // Apprentice_Curric
				r = synth_ast_bfs(arena, tgts[ti], env0, atoms[:], u_dev[:], b_dev[:], bank[:], 4, B_TASK)
				if r.ok do ast = af_freeze_ast(arena.nodes[:arena.node_count], r.root_idx)
			case 4: // Inventor_NoCurric (uses harvested macros flat)
				r = synth_ast_bfs(arena, tgts[ti], env0, atoms[:], u_dev[:], b_dev[:], bank[:], 4, B_TASK)
				if r.ok do ast = af_freeze_ast(arena.nodes[:arena.node_count], r.root_idx)
			case 5: // ClosedHand_Bloat (carries all 8 legacy bloat macros + Staged Closed Hand!)
				r, _, _, ast = run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_bloat[:], b_bloat[:], bank[:], B_TASK)
			case 6: // Seeker_Jingleton (harvested AST macros + Staged Closed Hand!)
				r, _, _, ast = run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_dev[:], b_dev[:], bank[:], B_TASK)
			}
			cs.ok[ti] = r.ok
			cs.evals[ti] = r.evals
			cs.tot_evals += r.evals
			if r.ok {
				cs.solved += 1
				cs.val_errs += validate_ast_target(&ast, ti, bank[:], 1024, 500_000 + u64(ci) * 1000)
			}
		}
	}

	// ── AF1-G5a: Genuine Unsupervised Inventor Harvest directly from T1 cold AST!
	t1_cold := synth_ast_bfs(arena, tgts[0], env0, atoms[:], u_core[:], b_core[:], bank[:], 4, B_TASK)
	rep.inv_t1_cold_ok = t1_cold.ok
	rep.inv_t1_cold_evals = t1_cold.evals
	if t1_cold.ok {
		hv := af_harvest_sub_asts(arena.nodes[:arena.node_count], t1_cold.root_idx)
		rep.inv_got_lag2    = hv.got_lag2
		rep.inv_got_eq      = hv.got_eq
		rep.inv_lag2_digest = hv.lag2_tpl.lineage_digest
		rep.inv_eq_digest   = hv.eq_tpl.lineage_digest

		// Truly-cold Seeker_Jingleton: 0 macros at T1, harvests from T1, uses them on T2..T6!
		inv_bank := af_build_bloat_bank(hv.lag2_tpl, hv.eq_tpl)
		rep.cold_seeker_solved = 1
		rep.cold_seeker_evals  = t1_cold.evals
		for ti in 1..<TARGET_COUNT {
			r, _, _, _ := run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_dev[:], b_dev[:], inv_bank[:], B_TASK)
			if r.ok do rep.cold_seeker_solved += 1
			rep.cold_seeker_evals += r.evals
		}

		// Hillclimb 3: Truly-cold Seeker_Jingleton WITH algebraic pruning + resumable Closed Hand!
		t1_hc := synth_ast_bfs(arena, tgts[0], env0, atoms[:], u_core[:], b_core[:], bank[:], 4, B_TASK, true, 0)
		rep.hc_cold_comb_solved = 1 if t1_hc.ok else 0
		rep.hc_cold_comb_evals  = t1_hc.evals
		hv_hc := af_harvest_sub_asts(arena.nodes[:arena.node_count], t1_hc.root_idx)
		hc_bank := af_build_bloat_bank(hv_hc.lag2_tpl, hv_hc.eq_tpl)
		for ti in 1..<TARGET_COUNT {
			r, _, _, _ := run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_dev[:], b_dev[:], hc_bank[:], B_TASK, true, true)
			if r.ok do rep.hc_cold_comb_solved += 1
			rep.hc_cold_comb_evals += r.evals
		}
	}

	// ── Hillclimb 1 & 2 on canonical Seeker_Jingleton + ClosedHand_Bloat
	for ti in 0..<TARGET_COUNT {
		rr, _, _, _ := run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_dev[:], b_dev[:], bank[:], B_TASK, false, true)
		if rr.ok do rep.hc_resumable_solved += 1
		rep.hc_resumable_evals += rr.evals

		rp, _, _, _ := run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_dev[:], b_dev[:], bank[:], B_TASK, true, false)
		if rp.ok do rep.hc_pruned_solved += 1
		rep.hc_pruned_evals += rp.evals

		rb, _, _, _ := run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], u_bloat[:], b_bloat[:], bank[:], B_TASK, true, true)
		if rb.ok do rep.hc_bloat_comb_solved += 1
		rep.hc_bloat_comb_evals += rb.evals
	}

	// ── AF1-G5b: Real FL-08 Economic Macro Rent Suppression across 2 passes of 6 targets!
	fl_bank := af_build_bloat_bank(tpl_lag2, tpl_eq)
	for pass in 0..<2 {
		_ = pass
		for ti in 0..<TARGET_COUNT {
			// Build active Borrowed-Hand operator list excluding dormant macros!
			ub_dyn: [4]Op_Entry; ub_len := 1; ub_dyn[0] = {op = .Step1}
			bb_dyn: [9]Op_Entry; bb_len := 2; bb_dyn[0] = {op = .Xor}; bb_dyn[1] = {op = .And}
			exposed: u16 = 0
			for m in u16(0)..<10 {
				if fl_bank[m].dormant_flag != 0 do continue
				exposed |= u16(1) << m
				if fl_bank[m].arity == 1 {
					ub_dyn[ub_len] = {op = .Macro_Unary, macro_id = m}; ub_len += 1
				} else {
					bb_dyn[bb_len] = {op = .Macro_Binary, macro_id = m}; bb_len += 1
				}
			}
			r, used, posture, _ := run_staged_closed_hand(arena, tgts[ti], env0, atoms[:], u_core[:], b_core[:], ub_dyn[:ub_len], bb_dyn[:bb_len], fl_bank[:], B_TASK, true, true)
			if posture == .Borrowed_Hand || !r.ok {
				for m in u16(0)..<10 {
					if (exposed & (u16(1) << m)) == 0 do continue
					if (used & (u16(1) << m)) != 0 {
						fl_bank[m].uses += 1
						fl_bank[m].rent_score += 2
					} else {
						fl_bank[m].rent_score -= 1
						if fl_bank[m].rent_score <= -2 {
							fl_bank[m].dormant_flag = 1 // FL-08 closes the spellbook on unprofitable macro!
						}
					}
				}
			}
		}
	}
	for m in 0..<10 {
		rep.fl08_uses[m]    = fl_bank[m].uses
		rep.fl08_rent[m]    = fl_bank[m].rent_score
		rep.fl08_dormant[m] = fl_bank[m].dormant_flag
	}
	for m in 2..<10 {
		if fl_bank[m].dormant_flag == 1 do rep.fl08_bloat_suppressed += 1
	}
	for m in 0..<2 {
		if fl_bank[m].dormant_flag == 0 && fl_bank[m].uses > 0 do rep.fl08_core_kept_active += 1
		rep.fl08_core_uses_sum += int(fl_bank[m].uses)
	}

	// ── AF1-G5c: 16-Seed Fresh-Trace Robustness Sweep (1,024 fresh val traces/target/seed!)
	rep.robust_seeds = 16
	for s in u64(0)..<16 {
		evs := af_make_env(7_000_000 + s * 9973)
		ts := compute_targets(evs)
		s_ok := 0; h_ok := 0; b_ok := 0
		for ti in 0..<TARGET_COUNT {
			rs, _, _, ast_s := run_staged_closed_hand(arena, ts[ti], evs, atoms[:], u_core[:], b_core[:], u_dev[:], b_dev[:], bank[:], B_TASK)
			rep.robust_seeker_tot_ev += rs.evals
			if rs.ok {
				s_ok += 1
				rep.robust_val_checks += 1024
				rep.robust_val_errs += validate_ast_target(&ast_s, ti, bank[:], 1024, 9_000_000 + s * 1000)
			}
			rb, _, _, _ := run_staged_closed_hand(arena, ts[ti], evs, atoms[:], u_core[:], b_core[:], u_bloat[:], b_bloat[:], bank[:], B_TASK)
			if rb.ok do b_ok += 1
			rh := synth_ast_bfs(arena, ts[ti], evs, atoms[:], u_bloat[:], b_bloat[:], bank[:], 4, B_TASK)
			rep.robust_hoarder_tot_ev += rh.evals
			if rh.ok do h_ok += 1
		}
		if s_ok == TARGET_COUNT do rep.robust_seeker_wins += 1
		if b_ok == TARGET_COUNT do rep.robust_bloat_wins += 1
		rep.robust_hoarder_solved += h_ok
	}
	return rep
}
