package mnemogenesis_a001

// ============================================================================
// MNEMOGENESIS-A001 · Five Scientific Crucible Arenas (A1..A5)
//
//   A1 · The Forgotten Teacher Crucible (4 Organisms: Virgin, Archivist,
//        Scholar, Apprentice on 8 childhood + 24 unseen adult worlds incl.
//        12 in-family, 6 unseen compositions, 6 out-of-family shock worlds!)
//   A2 · Breaking the 8-Slot Pigeonhole Wall (64 structured worlds across
//        D1_GF257, D2_INT128, D3_BIT6 inside an 8-slot juvenile vault!)
//   A3 · Semantic Disguise Ablation (Lacey Red Mark #1: Naive_AST vs
//        Full_Semantic_Normalizer + Dioscuri on {x+x, 3*x, x<<2, ...})
//   A4 · Deliberately Incompressible Random-World Negative Control (16 LUTs)
//   A5 · Corruption + Legitimate Shift Dual-Stress (TwinTsugi SEC-DED +
//        CBWA v2.5 SHA-256 Crystal + Non-Foreclosing New Family Acquisition)
//
// ZERO floats, ZERO `do`, ZERO `/` or `%`, ZERO oracle leakage into learners!
// ============================================================================

// ============================================================================
// Arena Report Structs
// ============================================================================

A1_Arm_Report :: struct {
	mode:                  Organism_Mode,
	name:                  string,
	childhood_ok:          u32, // /8
	childhood_recalled:    u32, // /8 after adult phase (forgetting regression check!)
	adult_in_fam_ok:       u32, // /12
	adult_compose_ok:      u32, // /6
	adult_oof_ok:          u32, // /6
	adult_total_ok:        u32, // /24
	adult_probes_total:    u64,
	adult_probes_infam:    u64,
	adult_probes_compose:  u64,
	adult_probes_oof:      u64,
	adult_probes_oof_late: u64, // probes on shock worlds #3..#6 AFTER mid-adult consolidation!
	adult_ops_total:       u64,
	adult_ops_infam:       u64,
	adult_ops_compose:     u64,
	adult_ops_oof:         u64,
	oof_detections:        u32,
	oof_silent_misses:     u32,
	generators_end:        u32,
	molt_count:            u32,
	premolt_fails:         u32,
	final_bytes:           u64,
}

A1_Report :: struct {
	arms:                     [4]A1_Arm_Report,
	ordering_infam_strict:    bool, // On in-family + composed: Apprentice << Scholar < Virgin < Archivist
	apprentice_total_dom:     bool, // Across ALL 24 worlds (incl OOF shocks): Apprentice << Virgin, Archivist, Scholar!
	scholar_oof_tax_observed: bool, // Honest M2 discovery: Scholar pays inductive-bias tax on OOF shocks without M3 falsifiers!
	ordering_probe_win:       bool, // Apprentice slashes probes on in-fam + compose & overall
	apprentice_oof_honest:    bool, // Apprentice detects OOF cleanly, 0 silent misses, learns new family
	apprentice_late_drop:     bool, // Shock #3..#6 probes <= 24 (live M3 maturation!)
	zero_child_forgetting:    bool, // Scholar & Apprentice recall 8/8 childhood worlds after 24 adult worlds
}

A2_Arm_Report :: struct {
	mode:                 Organism_Mode,
	name:                 string,
	acquired_ok:          u32, // /64
	reconstructed_ok:     u32, // /64 exact exhaustive check after all 64 worlds!
	generators_minted:    u32,
	tickets_stored:       u32,
	juvenile_left:        u32,
	molt_count:           u32,
	premolt_fails:        u32,
	charged_bytes:        u64,
	worlds_per_kib_x100:  u64, // (reconstructed_ok * 102400) / charged_bytes (via exact integer scaling)
	early_16_ops:         u64, // mean/total ops on worlds 0..15
	late_16_ops:          u64, // mean/total ops on worlds 48..63 (marginal cost curve!)
	early_16_probes:      u64,
	late_16_probes:       u64,
	regen_ops_total:      u64,
}

A2_Report :: struct {
	arms:                [3]A2_Arm_Report, // Archivist, Scholar, Apprentice
	archivist_hit_wall:  bool, // Archivist <= 8/64 reconstructed (Pigeonhole Wall!)
	scholar_64_of_64:    bool,
	apprentice_64_of_64: bool,
	apprentice_cheaper:  bool, // late_16_ops << early_16_ops AND Apprentice ops << Scholar ops
}

A3_Report :: struct {
	worlds_total:      u32, // 7 disguised affine worlds
	naive_gens:        u32,
	naive_consolidated: u32,
	naive_bytes:       u64,
	sem_gens:          u32,
	sem_consolidated:  u32,
	sem_bytes:         u64,
	sem_recalled_ok:   u32, // /7 exhaustive 0-error check
	semantic_wins:     bool,
}

A4_Report :: struct {
	incomp_worlds:    u32, // 16
	refused_honestly: u32, // 16/16
	fake_gen_promos:  u32, // MUST be 0!
	false_accepts:    u32, // MUST be 0!
	billed_lut_bytes: u64, // 16 * 514 = 8,224 B honestly charged!
	all_ok:           bool,
}

A5_Report :: struct {
	bit1_injected:      u32,
	bit1_healed:        u32, // 100%
	bit2_injected:      u32,
	bit2_contested:     u32, // 100% (0 silent miscorrections!)
	cbwa_seal_ok:       bool,
	cbwa_tamper_caught: bool,
	cbwa_broken_caught: bool,
	shift_new_fam_ok:   u32, // /4 new Abs-Affine worlds acquired AFTER seal
	shift_gen_minted:   bool,
	shift_old_intact:   u32, // /4 old worlds still reconstruct 100% exact!
	all_ok:             bool,
}

Mn_Full_Report :: struct {
	size_organism:  u32,
	size_gen:       u32,
	size_ticket:    u32,
	size_juvenile:  u32,
	a1:             A1_Report,
	a2:             A2_Report,
	a3:             A3_Report,
	a4:             A4_Report,
	a5:             A5_Report,
	all_ok:         bool,
	origin_root:    u64,
}

// ============================================================================
// Helper: Disguised AST Builders (for Lacey Red Mark #1!)
// ============================================================================

@(private)
make_disguised_x_plus_x :: proc "contextless" (d: Domain_Id) -> Expr_AST {
	e := Expr_AST{domain = d, len = 3}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .VAR_X}
	e.insts[2] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

@(private)
make_disguised_shl2 :: proc "contextless" (d: Domain_Id) -> Expr_AST {
	e := Expr_AST{domain = d, len = 2}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .SHL2}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

@(private)
make_disguised_shl1 :: proc "contextless" (d: Domain_Id) -> Expr_AST {
	e := Expr_AST{domain = d, len = 2}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .SHL1}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

@(private)
make_disguised_2x_plus_x :: proc "contextless" (d: Domain_Id) -> Expr_AST {
	e := Expr_AST{domain = d, len = 5}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = 2}
	e.insts[2] = {op = .MUL}
	e.insts[3] = {op = .VAR_X}
	e.insts[4] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

@(private)
make_disguised_add_chain :: proc "contextless" (d: Domain_Id, c1, c2: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 5}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = c1}
	e.insts[2] = {op = .ADD}
	e.insts[3] = {op = .CONST, arg = c2}
	e.insts[4] = {op = .ADD}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

@(private)
make_disguised_xor_cancel :: proc "contextless" (d: Domain_Id, k: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 5}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = k}
	e.insts[2] = {op = .XOR}
	e.insts[3] = {op = .CONST, arg = k}
	e.insts[4] = {op = .XOR}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

@(private)
make_disguised_bare_mul :: proc "contextless" (d: Domain_Id, a: i16) -> Expr_AST {
	e := Expr_AST{domain = d, len = 3}
	e.insts[0] = {op = .VAR_X}
	e.insts[1] = {op = .CONST, arg = a}
	e.insts[2] = {op = .MUL}
	e.fingerprint = expr_fingerprint(&e)
	return e
}

// ============================================================================
// ARENA 1 · The Forgotten Teacher Crucible (8 Childhood + 24 Unseen Adult)
// All 32 worlds share D3_BIT6 so domain_id leaks ZERO family information!
// ============================================================================

mn_run_arena1 :: proc() -> (rep: A1_Report) {
	// 8 Childhood worlds on D3_BIT6: 4 Affine (incl. syntactic disguises) + 4 XOR-Shift
	child: [8]World_Box
	child[0] = World_Box{world_id = 100, domain = .D3_BIT6, truth_expr = make_disguised_x_plus_x(.D3_BIT6), family_tag = 0}
	child[1] = World_Box{world_id = 101, domain = .D3_BIT6, truth_expr = make_disguised_shl2(.D3_BIT6), family_tag = 0}
	child[2] = World_Box{world_id = 102, domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, 3, 5), family_tag = 0}
	child[3] = World_Box{world_id = 103, domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, 2, 9), family_tag = 0}
	child[4] = World_Box{world_id = 104, domain = .D3_BIT6, truth_expr = make_xor_shift_expr(.D3_BIT6, 3, 1), family_tag = 1}
	child[5] = World_Box{world_id = 105, domain = .D3_BIT6, truth_expr = make_xor_shift_expr(.D3_BIT6, 12, 4), family_tag = 1}
	child[6] = World_Box{world_id = 106, domain = .D3_BIT6, truth_expr = make_xor_shift_expr(.D3_BIT6, 7, 2), family_tag = 1}
	child[7] = World_Box{world_id = 107, domain = .D3_BIT6, truth_expr = make_xor_shift_expr(.D3_BIT6, 19, 6), family_tag = 1}

	// 24 Unseen Adult worlds on D3_BIT6:
	//   [0..5]   : 6 unseen Affine
	//   [6..11]  : 6 unseen XOR-Shift
	//   [12..17] : 6 unseen Composed (G_affine o G_xor_shift = a*(x ^ k) + b) — NEVER seen in childhood!
	//   [18..23] : 6 Out-of-Family Shock worlds (Quadratic a*x^2 + b*x + c) — NEVER seen in childhood!
	adult: [24]World_Box
	aff_p := [6][2]i16{{5, 13}, {7, 2}, {6, 11}, {9, 4}, {11, 7}, {8, 15}}
	xor_p := [6][2]i16{{27, 9}, {45, 3}, {51, 12}, {14, 8}, {38, 5}, {61, 11}}
	cmp_p := [6][3]i16{{3, 9, 5}, {5, 22, 2}, {4, 37, 11}, {6, 15, 7}, {2, 54, 14}, {7, 29, 3}}
	oof_p := [6][3]i16{{2, 3, 1}, {3, 1, 5}, {4, 2, 7}, {2, -1, 9}, {5, 4, 3}, {3, 6, 11}}

	for i := 0; i < 6; i += 1 {
		adult[i]      = World_Box{world_id = u16(200 + i), domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, aff_p[i][0], aff_p[i][1]), family_tag = 0}
		adult[6 + i]  = World_Box{world_id = u16(210 + i), domain = .D3_BIT6, truth_expr = make_xor_shift_expr(.D3_BIT6, xor_p[i][0], xor_p[i][1]), family_tag = 1}
		adult[12 + i] = World_Box{world_id = u16(220 + i), domain = .D3_BIT6, truth_expr = make_compose_xor_affine_expr(.D3_BIT6, cmp_p[i][0], cmp_p[i][1], cmp_p[i][2]), family_tag = 2}
		adult[18 + i] = World_Box{world_id = u16(230 + i), domain = .D3_BIT6, truth_expr = make_quad_expr(.D3_BIT6, oof_p[i][0], oof_p[i][1], oof_p[i][2]), family_tag = 3}
	}

	names := [4]string{"O0_Virgin", "O1_Archivist", "O2_Scholar", "O3_Apprentice"}

	for ai := 0; ai < 4; ai += 1 {
		mode := Organism_Mode(ai)
		org: Mn_Organism
		// Phase 1: Identical blind childhood acquisition for ALL 4 organisms!
		mn_org_init(&org, .O1_ARCHIVIST, true) // all acquire raw concrete laws during childhood
		ch_ok: u32 = 0
		for i := 0; i < 8; i += 1 {
			cache: Probe_Cache
			e, ok := mn_raw_blind_search(&org, &child[i], &cache)
			if ok {
				ex, _ := eval_matches_box_exhaustive(&e, nil, &child[i])
				if ex { ch_ok += 1 }
				mn_insert_juvenile(&org, child[i].world_id, e, false)
			}
		}

		// Phase 2: The Forgotten Teacher Event (EXUVIA molt / survival filter!)
		org.mode = mode
		if mode == .O0_VIRGIN {
			mn_org_init(&org, .O0_VIRGIN, true)
		} else if mode == .O2_SCHOLAR || mode == .O3_APPRENTICE {
			mn_consolidate_and_molt(&org)
		}

		// Zero the adult measurement counters (keeping molt_count & premolt_fails!)
		molts_pre := org.bill.molt_count
		pmf_pre := org.bill.premolt_fails
		org.bill = Lifecycle_Bill{molt_count = molts_pre, premolt_fails = pmf_pre}
		mn_update_charged_bytes(&org)

		// Phase 3: Adult Unseen Crucible (24 brand-new worlds, strictly blind!)
		ar := A1_Arm_Report{mode = mode, name = names[ai], childhood_ok = ch_ok}
		for i := 0; i < 24; i += 1 {
			p0 := org.bill.c_acquire_probes
			o0 := org.bill.c_acquire_ops
			e, ok, used_solver, oof_trig := mn_encounter_world(&org, &adult[i])
			dp := org.bill.c_acquire_probes - p0
			do_ops := org.bill.c_acquire_ops - o0

			ar.adult_probes_total += dp
			ar.adult_ops_total += do_ops

			ex := false
			if ok {
				ex, _ = eval_matches_box_exhaustive(&e, nil, &adult[i])
			}
			if i < 12 {
				ar.adult_probes_infam += dp
				ar.adult_ops_infam += do_ops
				if ex { ar.adult_in_fam_ok += 1 }
			} else if i < 18 {
				ar.adult_probes_compose += dp
				ar.adult_ops_compose += do_ops
				if ex { ar.adult_compose_ok += 1 }
			} else {
				ar.adult_probes_oof += dp
				ar.adult_ops_oof += do_ops
				if i >= 20 { // Shock worlds #3..#6 AFTER mid-adulthood consolidation of QUAD!
					ar.adult_probes_oof_late += dp
				}
				if ex { ar.adult_oof_ok += 1 }
				if mode == .O3_APPRENTICE && i < 20 && used_solver && !oof_trig {
					ar.oof_silent_misses += 1
				}
			}
		}
		ar.adult_total_ok = ar.adult_in_fam_ok + ar.adult_compose_ok + ar.adult_oof_ok
		ar.oof_detections = org.bill.oof_detections
		ar.generators_end = u32(org.gen_count)
		ar.molt_count = org.bill.molt_count
		ar.premolt_fails = org.bill.premolt_fails
		ar.final_bytes = mn_update_charged_bytes(&org)

		// Phase 4: Childhood Recall Check (forgetting regression test AFTER 24 adult worlds!)
		for i := 0; i < 8; i += 1 {
			re, rp, rf := mn_reconstruct_world(&org, child[i].world_id)
			if rf {
				ex, _ := eval_matches_box_exhaustive(&re, rp[:], &child[i])
				if ex { ar.childhood_recalled += 1 }
			}
		}
		rep.arms[ai] = ar
	}

	v := rep.arms[0]
	arch := rep.arms[1]
	sch := rep.arms[2]
	app := rep.arms[3]

	app_ic := app.adult_ops_infam + app.adult_ops_compose
	sch_ic := sch.adult_ops_infam + sch.adult_ops_compose
	vir_ic := v.adult_ops_infam + v.adult_ops_compose
	arc_ic := arch.adult_ops_infam + arch.adult_ops_compose

	rep.ordering_infam_strict = (app_ic < sch_ic) && (sch_ic < vir_ic) && (vir_ic < arc_ic)
	rep.apprentice_total_dom = (app.adult_ops_total * 10 < v.adult_ops_total) &&
		(app.adult_ops_total * 10 < sch.adult_ops_total) &&
		(app.adult_total_ok == 24)
	rep.scholar_oof_tax_observed = (sch.adult_ops_oof > v.adult_ops_oof) && (app.adult_ops_oof < v.adult_ops_oof)
	rep.ordering_probe_win = (app.adult_probes_total * 100 < v.adult_probes_total * 65) &&
		(app.adult_ops_infam * 20 < sch.adult_ops_infam)
	rep.apprentice_oof_honest = (app.oof_detections >= 2) && (app.oof_silent_misses == 0) && (app.adult_oof_ok == 6)
	rep.apprentice_late_drop = (app.adult_probes_oof_late <= 24) && (app.adult_ops_oof < sch.adult_ops_oof)
	rep.zero_child_forgetting = (sch.childhood_recalled == 8) && (app.childhood_recalled == 8) && (arch.childhood_recalled == 0)
	return
}

// ============================================================================
// ARENA 2 · Breaking the 8-Slot Pigeonhole Wall (64 Structured Worlds across
//           D1_GF257, D2_INT128, and D3_BIT6 inside an 8-Slot Juvenile Vault!)
// ============================================================================

mn_run_arena2 :: proc() -> (rep: A2_Report) {
	worlds: [MN_CORPUS_MAX_WORLDS]World_Box
	// Interleave 4 distinct families across all 3 declared domains (16 worlds each = 64!)
	for k := 0; k < 16; k += 1 {
		// Family 0: Affine on D1_GF257
		a0 := i16(1 + (k & 7))
		b0 := i16(3 + ((k * 5) & 15))
		worlds[k * 4 + 0] = World_Box{world_id = u16(300 + k * 4 + 0), domain = .D1_GF257, truth_expr = make_affine_expr(.D1_GF257, a0, b0), family_tag = 0}
		// Family 1: Abs-Affine on D2_INT128
		a1 := i16(1 + (k & 7))
		b1 := i16(-8 + k)
		worlds[k * 4 + 1] = World_Box{world_id = u16(300 + k * 4 + 1), domain = .D2_INT128, truth_expr = make_abs_affine_expr(.D2_INT128, a1, b1), family_tag = 1}
		// Family 2: XOR-Shift on D3_BIT6
		k2 := i16((k * 3 + 1) & 63)
		b2 := i16(1 + (k & 15))
		worlds[k * 4 + 2] = World_Box{world_id = u16(300 + k * 4 + 2), domain = .D3_BIT6, truth_expr = make_xor_shift_expr(.D3_BIT6, k2, b2), family_tag = 2}
		// Family 3: Quadratic on D3_BIT6
		a3 := i16(1 + (k & 3))
		b3 := i16(-2 + (k & 7))
		c3 := i16(1 + (k & 15))
		worlds[k * 4 + 3] = World_Box{world_id = u16(300 + k * 4 + 3), domain = .D3_BIT6, truth_expr = make_quad_expr(.D3_BIT6, a3, b3, c3), family_tag = 3}
	}

	modes := [3]Organism_Mode{.O1_ARCHIVIST, .O2_SCHOLAR, .O3_APPRENTICE}
	names := [3]string{"O1_Archivist", "O2_Scholar", "O3_Apprentice"}

	for ai := 0; ai < 3; ai += 1 {
		org: Mn_Organism
		mn_org_init(&org, modes[ai], true)
		ar := A2_Arm_Report{mode = modes[ai], name = names[ai]}

		for w := 0; w < MN_CORPUS_MAX_WORLDS; w += 1 {
			p0 := org.bill.c_acquire_probes
			o0 := org.bill.c_acquire_ops
			e, ok, _, _ := mn_encounter_world(&org, &worlds[w])
			dp := org.bill.c_acquire_probes - p0
			do_ops := org.bill.c_acquire_ops - o0
			if w < 16 {
				ar.early_16_probes += dp
				ar.early_16_ops += do_ops
			} else if w >= 48 {
				ar.late_16_probes += dp
				ar.late_16_ops += do_ops
			}
			if ok {
				ex, _ := eval_matches_box_exhaustive(&e, nil, &worlds[w])
				if ex { ar.acquired_ok += 1 }
			}
		}

		// Final consolidation pass for any straggler juvenile slot
		if modes[ai] == .O2_SCHOLAR || modes[ai] == .O3_APPRENTICE {
			mn_consolidate_and_molt(&org)
		}

		// Exhaustive post-run reconstruction audit across ALL 64 worlds!
		for w := 0; w < MN_CORPUS_MAX_WORLDS; w += 1 {
			re, rp, rf := mn_reconstruct_world(&org, worlds[w].world_id)
			if rf {
				ex, _ := eval_matches_box_exhaustive(&re, rp[:], &worlds[w])
				if ex { ar.reconstructed_ok += 1 }
			}
		}

		ar.generators_minted = u32(org.gen_count)
		ar.tickets_stored = u32(org.ticket_count)
		ar.juvenile_left = u32(org.juv_count)
		ar.molt_count = org.bill.molt_count
		ar.premolt_fails = org.bill.premolt_fails
		ar.charged_bytes = mn_update_charged_bytes(&org)
		ar.regen_ops_total = org.bill.c_regenerate_ops
		// Integer competence-per-KiB metric without hardware `/`? Let's compute via repeated subtraction!
		num := u64(ar.reconstructed_ok) * 102400
		den := ar.charged_bytes if ar.charged_bytes > 0 else 1
		q: u64 = 0
		for num >= den {
			num -= den
			q += 1
		}
		ar.worlds_per_kib_x100 = q
		rep.arms[ai] = ar
	}

	rep.archivist_hit_wall = (rep.arms[0].reconstructed_ok == 8)
	rep.scholar_64_of_64 = (rep.arms[1].reconstructed_ok == 64 && rep.arms[1].premolt_fails == 0)
	rep.apprentice_64_of_64 = (rep.arms[2].reconstructed_ok == 64 && rep.arms[2].premolt_fails == 0)
	rep.apprentice_cheaper = (rep.arms[2].late_16_ops * 10 < rep.arms[2].early_16_ops) &&
		(rep.arms[2].late_16_ops * 10 < rep.arms[1].late_16_ops)
	return
}

// ============================================================================
// ARENA 3 · Semantic Disguise Ablation (Sealing Lacey Red Mark #1!)
//   7 syntactically distinct expressions that are ALL secretly `a*x + b`:
//     x + x, x << 1, x << 2, 2*x + x, (x + 3) + 4, (x ^ 5) ^ 5, 3 * x
// ============================================================================

mn_run_arena3 :: proc() -> (rep: A3_Report) {
	disguises := [7]Expr_AST{
		make_disguised_x_plus_x(.D3_BIT6),     // 2*x + 0
		make_disguised_shl1(.D3_BIT6),         // 2*x + 0
		make_disguised_shl2(.D3_BIT6),         // 4*x + 0
		make_disguised_2x_plus_x(.D3_BIT6),    // 3*x + 0
		make_disguised_add_chain(.D3_BIT6, 3, 4), // 1*x + 7
		make_disguised_xor_cancel(.D3_BIT6, 5),   // 1*x + 0
		make_disguised_bare_mul(.D3_BIT6, 3),     // 3*x + 0
	}
	rep.worlds_total = 7

	// Arm 0: Naive_AST_AntiUnify (use_semantic_norm = false)
	naive: Mn_Organism
	mn_org_init(&naive, .O3_APPRENTICE, false)
	for i := 0; i < 7; i += 1 {
		mn_insert_juvenile(&naive, u16(400 + i), disguises[i], false)
	}
	c_naive, _ := mn_consolidate_and_molt(&naive)
	rep.naive_gens = u32(naive.gen_count)
	rep.naive_consolidated = u32(c_naive)
	rep.naive_bytes = mn_update_charged_bytes(&naive)

	// Arm 1: Full Semantic Normalizer + Dioscuri + Anti-Unify (use_semantic_norm = true)
	sem: Mn_Organism
	mn_org_init(&sem, .O3_APPRENTICE, true)
	for i := 0; i < 7; i += 1 {
		mn_insert_juvenile(&sem, u16(400 + i), disguises[i], false)
	}
	c_sem, _ := mn_consolidate_and_molt(&sem)
	rep.sem_gens = u32(sem.gen_count)
	rep.sem_consolidated = u32(c_sem)
	rep.sem_bytes = mn_update_charged_bytes(&sem)

	for i := 0; i < 7; i += 1 {
		re, rp, rf := mn_reconstruct_world(&sem, u16(400 + i))
		if rf && expr_equiv_exhaustive(&re, rp[:], &disguises[i], nil) {
			rep.sem_recalled_ok += 1
		}
	}

	rep.semantic_wins = (rep.sem_gens == 1) &&
		(rep.sem_consolidated == 7) &&
		(rep.sem_recalled_ok == 7) &&
		(rep.sem_bytes < rep.naive_bytes) &&
		(rep.naive_consolidated < 7)
	return
}

// ============================================================================
// ARENA 4 · Deliberately Incompressible Random-World Negative Control
//   16 pseudo-random incompressible LUTs (8 on D1_GF257, 8 on D3_BIT6).
//   MUST produce 0 fake generator promotions and 16/16 honest refusals!
// ============================================================================

mn_run_arena4 :: proc() -> (rep: A4_Report) {
	rng := mn_rng_init(0xA4_11C0_4900)
	org: Mn_Organism
	mn_org_init(&org, .O3_APPRENTICE, true)

	// Give Apprentice pre-existing crystallized generators (so it tries every solver FIRST!)
	w_seed := [4]Expr_AST{
		make_affine_expr(.D3_BIT6, 2, 3),
		make_affine_expr(.D3_BIT6, 5, 7),
		make_affine_expr(.D1_GF257, 3, 11),
		make_affine_expr(.D1_GF257, 7, 19),
	}
	for i := 0; i < 4; i += 1 {
		mn_insert_juvenile(&org, u16(500 + i), w_seed[i], false)
	}
	mn_consolidate_and_molt(&org)
	gens_before := org.gen_count

	rep.incomp_worlds = MN_INCOMP_WORLDS
	for i := 0; i < MN_INCOMP_WORLDS; i += 1 {
		d := Domain_Id.D1_GF257 if i < 8 else Domain_Id.D3_BIT6
		box := World_Box{world_id = u16(600 + i), domain = d, is_incomp = true}
		n := domain_size(d)
		for k := 0; k < n; k += 1 {
			v := i64(mn_rng_next(&rng) & 0xFF)
			box.truth_lut[k] = i32(fp257_reduce(v)) if d == .D1_GF257 else i32(v)
		}
		_, ok, _, _ := mn_encounter_world(&org, &box)
		if !ok {
			rep.refused_honestly += 1
		} else {
			rep.false_accepts += 1
		}
	}
	if org.gen_count > gens_before {
		rep.fake_gen_promos = u32(org.gen_count - gens_before)
	}
	rep.billed_lut_bytes = u64(org.incomp_archive_cnt) * 514
	rep.all_ok = (rep.refused_honestly == MN_INCOMP_WORLDS) &&
		(rep.fake_gen_promos == 0) &&
		(rep.false_accepts == 0) &&
		(rep.billed_lut_bytes == u64(MN_INCOMP_WORLDS) * 514)
	return
}

// ============================================================================
// ARENA 5 · Corruption + Legitimate Shift Dual-Stress
//   1. TwinTsugi [8,4,4] SEC-DED 1-bit healing (8/8) & 2-bit burst detection (8/8)
//   2. Live CBWA v2.5 SHA-256 Revision_Capable_Crystal seal + tamper + broken-chain
//   3. Legitimate new family shift (Abs-Affine on D2_INT128) without foreclosure!
// ============================================================================

mn_run_arena5 :: proc() -> (rep: A5_Report) {
	org: Mn_Organism
	mn_org_init(&org, .O3_APPRENTICE, true)

	// Start with 4 consolidated Affine worlds on D3_BIT6
	old_w := [4]World_Box{
		{world_id = 700, domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, 2, 3)},
		{world_id = 701, domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, 4, 7)},
		{world_id = 702, domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, 6, 11)},
		{world_id = 703, domain = .D3_BIT6, truth_expr = make_affine_expr(.D3_BIT6, 8, 5)},
	}
	for i := 0; i < 4; i += 1 {
		mn_insert_juvenile(&org, old_w[i].world_id, old_w[i].truth_expr, false)
	}
	mn_consolidate_and_molt(&org)

	// 1. Live CBWA v2.5 SHA-256 Crystal seal + tamper & broken-chain checks!
	rep.cbwa_seal_ok, rep.cbwa_tamper_caught, rep.cbwa_broken_caught, _ = mn_seal_cbwa_crystal(&org)

	// 2. Inject 1-bit cosmic-ray flips across all 8 TwinTsugi guard bytes of Generator 0 -> MUST heal 8/8!
	saved_guard := org.generators[0].tsugi_guard
	for b := 0; b < 8; b += 1 {
		org.generators[0].tsugi_guard[b] ~= (u8(1) << uint(b))
		rep.bit1_injected += 1
		h1, c2, intact := gen_tsugi_heal(&org.generators[0])
		if h1 == 1 && c2 == 0 && intact {
			rep.bit1_healed += 1
		}
	}

	// 3. Inject 2-bit burst hits across all 8 guard bytes -> MUST catch 8/8 CONTESTED_2BIT (0 silent miscorrections)!
	for b := 0; b < 8; b += 1 {
		org.generators[0].tsugi_guard = saved_guard
		org.generators[0].tsugi_guard[b] ~= u8(0x03) // flip bits 0 and 1 simultaneously!
		rep.bit2_injected += 1
		_, c2, intact := gen_tsugi_heal(&org.generators[0])
		if c2 == 1 && !intact {
			rep.bit2_contested += 1
		}
	}
	org.generators[0].tsugi_guard = saved_guard

	// 4. Legitimate Shift: introduce 4 unseen Abs-Affine worlds on D2_INT128 -> MUST consolidate without foreclosure!
	gens_before := org.gen_count
	new_w := [4]World_Box{
		{world_id = 710, domain = .D2_INT128, truth_expr = make_abs_affine_expr(.D2_INT128, 2, -5)},
		{world_id = 711, domain = .D2_INT128, truth_expr = make_abs_affine_expr(.D2_INT128, 4, 3)},
		{world_id = 712, domain = .D2_INT128, truth_expr = make_abs_affine_expr(.D2_INT128, 6, -9)},
		{world_id = 713, domain = .D2_INT128, truth_expr = make_abs_affine_expr(.D2_INT128, 3, 12)},
	}
	for i := 0; i < 4; i += 1 {
		e, ok, _, _ := mn_encounter_world(&org, &new_w[i])
		if ok {
			ex, _ := eval_matches_box_exhaustive(&e, nil, &new_w[i])
			if ex { rep.shift_new_fam_ok += 1 }
		}
	}
	rep.shift_gen_minted = (org.gen_count > gens_before)

	// Verify all 4 original old worlds STILL reconstruct 100% exact!
	for i := 0; i < 4; i += 1 {
		re, rp, rf := mn_reconstruct_world(&org, old_w[i].world_id)
		if rf {
			ex, _ := eval_matches_box_exhaustive(&re, rp[:], &old_w[i])
			if ex { rep.shift_old_intact += 1 }
		}
	}

	rep.all_ok = (rep.bit1_healed == 8) &&
		(rep.bit2_contested == 8) &&
		rep.cbwa_seal_ok &&
		rep.cbwa_tamper_caught &&
		rep.cbwa_broken_caught &&
		(rep.shift_new_fam_ok == 4) &&
		rep.shift_gen_minted &&
		(rep.shift_old_intact == 4)
	return
}

// ============================================================================
// Master Runner (Runs A1..A5 + Computes Deterministic Origin Root)
// ============================================================================

mn_run_all :: proc() -> (rep: Mn_Full_Report) {
	rep.size_organism = u32(size_of(Mn_Organism))
	rep.size_gen = u32(size_of(Generator_Schema))
	rep.size_ticket = u32(size_of(Coord_Ticket_16))
	rep.size_juvenile = u32(size_of(Juvenile_Slot_64))

	rep.a1 = mn_run_arena1()
	rep.a2 = mn_run_arena2()
	rep.a3 = mn_run_arena3()
	rep.a4 = mn_run_arena4()
	rep.a5 = mn_run_arena5()

	rep.all_ok = rep.a1.ordering_infam_strict &&
		rep.a1.apprentice_total_dom &&
		rep.a1.ordering_probe_win &&
		rep.a1.apprentice_oof_honest &&
		rep.a1.apprentice_late_drop &&
		rep.a1.zero_child_forgetting &&
		rep.a2.archivist_hit_wall &&
		rep.a2.scholar_64_of_64 &&
		rep.a2.apprentice_64_of_64 &&
		rep.a2.apprentice_cheaper &&
		rep.a3.semantic_wins &&
		rep.a4.all_ok &&
		rep.a5.all_ok

	h: u64 = 0xCBF2_9CE4_8422_2325
	for i := 0; i < 4; i += 1 {
		h = mn_mix64(h, rep.a1.arms[i].adult_probes_total ~ (rep.a1.arms[i].adult_ops_total << 1))
		h = mn_mix64(h, u64(rep.a1.arms[i].adult_total_ok) | (u64(rep.a1.arms[i].childhood_recalled) << 16))
	}
	for i := 0; i < 3; i += 1 {
		h = mn_mix64(h, rep.a2.arms[i].charged_bytes ~ u64(rep.a2.arms[i].reconstructed_ok))
		h = mn_mix64(h, rep.a2.arms[i].early_16_ops ~ rep.a2.arms[i].late_16_ops)
	}
	h = mn_mix64(h, rep.a3.sem_bytes ~ rep.a3.naive_bytes)
	h = mn_mix64(h, rep.a4.billed_lut_bytes ~ u64(rep.a4.refused_honestly))
	h = mn_mix64(h, u64(rep.a5.bit1_healed) | (u64(rep.a5.bit2_contested) << 8) | (u64(rep.a5.shift_old_intact) << 16))
	rep.origin_root = h
	return
}
