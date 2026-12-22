package aeon_forge

// ── Deliverables A & B · Subtraction Paradox, 720-Perm Audit & 8,192-Trace AST Transfer ──

Ladder_And_Transfer_Report :: struct {
	// AF1-G2: Canonical 3-rung cold search on (A[t-2] ^ B[t]) == C[t]
	r1_full_ok:         bool,
	r1_full_evals:      int,
	r2_nocomp_ok:       bool,
	r2_nocomp_evals:    int,
	r3_nod2_ok:         bool,
	r3_nod2_evals:      int,
	r2_over_r3_x10:     int, // floor(r2 * 10 / r3) — e.g. 152 == 15.2x!
	// All 720 (6!) atom permutations under B = 10,000
	perm_total:         int,
	perm_r2_solved:     int,
	perm_r3_solved:     int,
	// Hillclimb: commutative + idempotence pruning on exact same 3 rungs!
	hc_r2_evals:        int,
	hc_r3_evals:        int,
	hc_perm_r2_solved:  int,
	hc_perm_r3_solved:  int,
	// AF1-G3: Genuine mechanically abstracted AST macros + 8,192-trace transfer (245,760 positions!)
	dev_m_eq_ok:        bool,
	dev_m_lag2_ok:      bool,
	dev_r2_evals:       int, // ev_eq + ev_lag2 + ev_full (Rung 2: STEP1, DELAY2, M_LAG2, XOR, AND, M_EQ)
	dev_r3_evals:       int, // ev_eq + ev_lag2 + ev_full (Rung 3: STEP1, M_LAG2, XOR, AND, M_EQ)
	dev_r2_ok:          bool,
	dev_r3_ok:          bool,
	val_r2_traces:      int,
	val_r3_traces:      int,
	val_positions:      int,
	val_r2_errors:      int,
	val_r3_errors:      int,
	m_eq_digest:        u64,
	m_lag2_digest:      u64,
	r2_ast_digest:      u64,
	r3_ast_digest:      u64,
	// Preserved compiled macros for Cold-H test!
	compiled_eq:        Macro_Template_64,
	compiled_lag2:      Macro_Template_64,
	compiled_r3_ast:    Frozen_AST,
}

@(private)
next_perm_u16 :: proc "contextless" (p: []u16) -> bool {
	n := len(p)
	i := n - 2
	for i >= 0 && p[i] >= p[i + 1] do i -= 1
	if i < 0 do return false
	j := n - 1
	for p[j] <= p[i] do j -= 1
	p[i], p[j] = p[j], p[i]
	l, r := i + 1, n - 1
	for l < r {
		p[l], p[r] = p[r], p[l]
		l += 1; r -= 1
	}
	return true
}

run_af1_g2_g3_ladder :: proc(arena: ^Synth_Arena) -> (rep: Ladder_And_Transfer_Report) {
	env0 := af_make_env(20261220)
	A, B, C := env0[0], env0[1], env0[2]
	tgt_eq   := (~(A ~ B)) & VALID_MASK
	tgt_lag2 := (A << 2) & VALID_MASK
	tgt_full := (~(((A << 2) ~ B) ~ C)) & VALID_MASK

	atoms6 := [6]u16{0, 1, 2, 3, 4, 5}
	empty_bank: [0]Macro_Template_64

	// Rung 1 (Full: STEP1, D2, EQ, XOR, AND)
	u1 := [2]Op_Entry{{op = .Step1}, {op = .Delay2}}
	b1 := [3]Op_Entry{{op = .Eq}, {op = .Xor}, {op = .And}}
	res1 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u1[:], b1[:], empty_bank[:], 5, 80000)
	rep.r1_full_ok = res1.ok; rep.r1_full_evals = res1.evals

	// Rung 2 (-COMPARE: STEP1, D2, XOR, AND)
	b2 := [2]Op_Entry{{op = .Xor}, {op = .And}}
	res2 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u1[:], b2[:], empty_bank[:], 5, 80000)
	rep.r2_nocomp_ok = res2.ok; rep.r2_nocomp_evals = res2.evals

	// Rung 3 (-COMPARE -DELAY2: STEP1, XOR, AND)
	u3 := [1]Op_Entry{{op = .Step1}}
	res3 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u3[:], b2[:], empty_bank[:], 5, 80000)
	rep.r3_nod2_ok = res3.ok; rep.r3_nod2_evals = res3.evals
	if rep.r3_nod2_evals > 0 {
		rep.r2_over_r3_x10 = (rep.r2_nocomp_evals * 10) / rep.r3_nod2_evals
	}

	// Hillclimb on exact same Rung 2 & Rung 3 (commutative + idempotence pruning!)
	hcr2 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u1[:], b2[:], empty_bank[:], 5, 80000, true)
	hcr3 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u3[:], b2[:], empty_bank[:], 5, 80000, true)
	rep.hc_r2_evals = hcr2.evals
	rep.hc_r3_evals = hcr3.evals

	// All 720 (6!) starting-atom permutations under B = 10,000!
	perm := [6]u16{0, 1, 2, 3, 4, 5}
	for {
		rep.perm_total += 1
		pr2 := synth_ast_bfs(arena, tgt_full, env0, perm[:], u1[:], b2[:], empty_bank[:], 5, 10000)
		if pr2.ok do rep.perm_r2_solved += 1
		pr3 := synth_ast_bfs(arena, tgt_full, env0, perm[:], u3[:], b2[:], empty_bank[:], 5, 10000)
		if pr3.ok do rep.perm_r3_solved += 1
		// Also measure hillclimb on exact same 720 permutations!
		hpr2 := synth_ast_bfs(arena, tgt_full, env0, perm[:], u1[:], b2[:], empty_bank[:], 5, 10000, true)
		if hpr2.ok do rep.hc_perm_r2_solved += 1
		hpr3 := synth_ast_bfs(arena, tgt_full, env0, perm[:], u3[:], b2[:], empty_bank[:], 5, 10000, true)
		if hpr3.ok do rep.hc_perm_r3_solved += 1
		if !next_perm_u16(perm[:]) do break
	}

	// AF1-G3: Genuine mechanically abstracted AST macros on Rung 3 (and reused on Rung 2!)
	m1_res := synth_ast_bfs(arena, tgt_eq, env0, atoms6[:], u3[:], b2[:], empty_bank[:], 3, 5000)
	tpl_eq, ok_eq := af_abstract_ast_to_macro(arena.nodes[:arena.node_count], m1_res.root_idx, 2, ATOM_A, ATOM_B, u8(Hand_Posture.Borrowed_Hand))
	m2_res := synth_ast_bfs(arena, tgt_lag2, env0, atoms6[:], u3[:], b2[:], empty_bank[:], 3, 5000)
	tpl_lag2, ok_l2 := af_abstract_ast_to_macro(arena.nodes[:arena.node_count], m2_res.root_idx, 1, ATOM_A, 0, u8(Hand_Posture.Borrowed_Hand))
	rep.dev_m_eq_ok   = m1_res.ok && ok_eq
	rep.dev_m_lag2_ok = m2_res.ok && ok_l2
	rep.m_eq_digest   = tpl_eq.lineage_digest
	rep.m_lag2_digest = tpl_lag2.lineage_digest
	rep.compiled_eq   = tpl_eq
	rep.compiled_lag2 = tpl_lag2

	// Also synthesize intermediate eq on Rung 2 (for exact Rung 2 developmental bill!)
	m1_r2 := synth_ast_bfs(arena, tgt_eq, env0, atoms6[:], u1[:], b2[:], empty_bank[:], 3, 5000)
	tpl_eq_r2, _ := af_abstract_ast_to_macro(arena.nodes[:arena.node_count], m1_r2.root_idx, 2, ATOM_A, ATOM_B, u8(Hand_Posture.Borrowed_Hand))

	bank_r2 := [2]Macro_Template_64{tpl_lag2, tpl_eq_r2}
	bank_r3 := [2]Macro_Template_64{tpl_lag2, tpl_eq}

	// Rung 2 developmental (STEP1, D2 + XOR, AND, M_EQ_r2)
	b_dev := [3]Op_Entry{{op = .Xor}, {op = .And}, {op = .Macro_Binary, macro_id = 1}}
	dr2 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u1[:], b_dev[:], bank_r2[:], 4, 10000)
	ast_r2 := af_freeze_ast(arena.nodes[:arena.node_count], dr2.root_idx)
	rep.dev_r2_ok    = dr2.ok
	rep.dev_r2_evals = m1_r2.evals + dr2.evals
	rep.r2_ast_digest = af_ast_digest(&ast_r2)

	// Rung 3 developmental (STEP1, M_LAG2 + XOR, AND, M_EQ)
	u_dev := [2]Op_Entry{{op = .Step1}, {op = .Macro_Unary, macro_id = 0}}
	dr3 := synth_ast_bfs(arena, tgt_full, env0, atoms6[:], u_dev[:], b_dev[:], bank_r3[:], 4, 10000)
	ast_r3 := af_freeze_ast(arena.nodes[:arena.node_count], dr3.root_idx)
	rep.dev_r3_ok    = dr3.ok
	rep.dev_r3_evals = m1_res.evals + m2_res.evals + dr3.evals
	rep.r3_ast_digest = af_ast_digest(&ast_r3)
	rep.compiled_r3_ast = ast_r3

	// Independent 8,192-trace transfer validation (4,096 Rung 2 + 4,096 Rung 3 = 245,760 valid positions!)
	rep.val_r2_traces = 4096
	rep.val_r3_traces = 4096
	rep.val_positions = (4096 + 4096) * 30
	for t in u64(0)..<4096 {
		ev2 := af_make_env(99000 + t)
		tr2 := (~(((ev2[0] << 2) ~ ev2[1]) ~ ev2[2])) & VALID_MASK
		pr2 := eval_expr_pool(ast_r2.nodes[:ast_r2.count], ast_r2.root_idx, ev2, bank_r2[:]) & VALID_MASK
		if pr2 != tr2 do rep.val_r2_errors += 1

		ev3 := af_make_env(199000 + t)
		tr3 := (~(((ev3[0] << 2) ~ ev3[1]) ~ ev3[2])) & VALID_MASK
		pr3 := eval_expr_pool(ast_r3.nodes[:ast_r3.count], ast_r3.root_idx, ev3, bank_r3[:]) & VALID_MASK
		if pr3 != tr3 do rep.val_r3_errors += 1
	}
	return rep
}
